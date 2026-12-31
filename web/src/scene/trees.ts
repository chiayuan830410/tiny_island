import { BoxGeometry, Color, InstancedMesh, Matrix4, MeshLambertMaterial, type Scene } from 'three';
import { TREE_BAMBOO, type TreeStatic, type ViewState } from '../types';
import { BAMBOO_COLOR, CROWN_COLORS, TRUNK_CHOPPED, TRUNK_COLOR } from './colors';
import type { Terrain } from './terrain';

/**
 * The island's forest: 20k-40k trees in exactly two InstancedMeshes (trunks and
 * crowns).
 *
 * Trees never move, so every matrix is written once at load and then left
 * alone. The per-frame `tree_updates` list only ever touches the handful of
 * trees someone is chopping, and even then the buffers are only re-uploaded on
 * the frames where something actually changed — otherwise a 40k-instance,
 * 2.5 MB matrix buffer would be pushed to the GPU ten times a second to animate
 * one tree.
 */

/** Absurd-list guard; the real island publishes ~20k-40k. */
const TREE_CAP = 200000;

/** Trunk height in cells, interpolated across the diameter range below. */
const TRUNK_H_MIN = 3;
const TRUNK_H_MAX = 7;
/** Diameters (cm) that map to those two heights. */
const DBH_MIN = 8;
const DBH_MAX = 55;
/** Bamboo is a cane: taller than a hardwood of the same girth, and thin. */
const BAMBOO_H_MIN = 4.5;
const BAMBOO_H_MAX = 8;
const BAMBOO_W = 0.22;
/** A felled tree leaves this much trunk standing. */
const STUMP_H = 0.4;

/** What we last wrote for an instance, so unchanged frames upload nothing. */
const PRISTINE = 0;
const CHOPPING = 1;
const FELLED = 2;

export class TreeLayer {
  readonly trunks: InstancedMesh;
  readonly crowns: InstancedMesh;

  private readonly count: number;
  /** treeId -> instance index; the wire sends ids, not indices. */
  private readonly index = new Map<number, number>();

  // Baseline geometry per instance, so an update can restore a tree exactly.
  private readonly gx: Float32Array;
  private readonly gy: Float32Array;
  private readonly gz: Float32Array;
  private readonly trunkW: Float32Array;
  private readonly trunkH: Float32Array;
  private readonly crownW: Float32Array;
  private readonly crownH: Float32Array;
  private readonly crownY: Float32Array;
  private readonly species: Uint8Array;

  /** Last state written per instance (`PRISTINE` / `CHOPPING` / `FELLED`). */
  private readonly drawn: Uint8Array;
  /** Chop fraction quantised to 1/16, so a tint only rewrites when it moves. */
  private readonly chopStep: Uint8Array;
  /** Instances currently away from `PRISTINE`, so they can be restored. */
  private readonly touched = new Set<number>();

  private readonly mat = new Matrix4();
  private readonly colour = new Color();
  private readonly base = new Color();
  private readonly cut = new Color(TRUNK_CHOPPED);

  constructor(trees: readonly TreeStatic[], terrain: Terrain, scene: Scene) {
    const list = trees.length > TREE_CAP ? trees.slice(0, TREE_CAP) : trees;
    const n = list.length;
    this.count = n;

    this.gx = new Float32Array(n);
    this.gy = new Float32Array(n);
    this.gz = new Float32Array(n);
    this.trunkW = new Float32Array(n);
    this.trunkH = new Float32Array(n);
    this.crownW = new Float32Array(n);
    this.crownH = new Float32Array(n);
    this.crownY = new Float32Array(n);
    this.species = new Uint8Array(n);
    this.drawn = new Uint8Array(n);
    this.chopStep = new Uint8Array(n);

    // Both boxes are unit cubes with their origin on the bottom face, so a
    // per-instance scale of (w, h, w) grows them upwards out of the ground.
    this.trunks = makeMesh(n, scene);
    this.crowns = makeMesh(n, scene);

    for (let i = 0; i < n; i++) {
      const t = list[i]!;
      const bamboo = t.sp === TREE_BAMBOO;
      // 0..1 across the diameter range; drives height, girth and crown size.
      const f = Math.min(1, Math.max(0, ((t.d ?? DBH_MIN) - DBH_MIN) / (DBH_MAX - DBH_MIN)));
      const h = bamboo
        ? BAMBOO_H_MIN + (BAMBOO_H_MAX - BAMBOO_H_MIN) * f
        : TRUNK_H_MIN + (TRUNK_H_MAX - TRUNK_H_MIN) * f;

      this.gx[i] = t.x - terrain.offset;
      this.gz[i] = t.z - terrain.offset;
      this.gy[i] = groundY(terrain, t.x, t.z);
      this.trunkW[i] = bamboo ? BAMBOO_W : 0.3 + 0.8 * f;
      this.trunkH[i] = h;
      // Bamboo carries no crown: a zero scale is the cheapest possible hide.
      this.crownW[i] = bamboo ? 0 : 1.9 + 2.1 * f;
      this.crownH[i] = bamboo ? 0 : 1.6 + 1.6 * f;
      // The crown sinks into the top of the trunk so no gap shows through.
      this.crownY[i] = h * 0.72;
      this.species[i] = t.sp;
      this.index.set(t.id, i);

      this.writeTrunk(i, this.trunkH[i]!);
      this.writeCrown(i, true);
      this.trunks.setColorAt(i, this.colour.setHex(bamboo ? BAMBOO_COLOR : TRUNK_COLOR));
      this.crowns.setColorAt(i, this.colour.setHex(CROWN_COLORS[t.sp] ?? CROWN_COLORS[0]!));
    }

    this.trunks.count = n;
    this.crowns.count = n;
    this.flush(true, true);
  }

  /** Trees drawn, for the console when tuning. */
  get size(): number {
    return this.count;
  }

  /**
   * Apply one frame's `tree_updates`. The list is sparse — it only carries
   * trees that are felled or part-chopped — so anything that dropped out of it
   * since last frame is restored to a pristine standing tree.
   */
  setUpdates(v: ViewState): void {
    let matrixDirty = false;
    let colourDirty = false;
    const seen = new Set<number>();

    for (const [id, standing, chop] of v.tree_updates) {
      const i = this.index.get(id);
      if (i === undefined) continue;
      seen.add(i);
      const want = standing ? (chop > 0.001 ? CHOPPING : PRISTINE) : FELLED;
      // Quantise the tint so a chop creeping up by 0.4% does not re-upload the
      // whole buffer; 1/16 is well below what the eye can pick out.
      const step = want === CHOPPING ? Math.min(15, Math.max(1, Math.round(chop * 16))) : 0;
      if (this.drawn[i] === want && this.chopStep[i] === step) {
        if (want !== PRISTINE) this.touched.add(i);
        continue;
      }

      if (want === FELLED) {
        this.writeTrunk(i, STUMP_H);
        this.writeCrown(i, false);
        this.trunks.setColorAt(i, this.cut);
        matrixDirty = true;
      } else if (want === CHOPPING) {
        if (this.drawn[i] === FELLED) {
          // A felled tree standing again (a rewind or a resumed save).
          this.writeTrunk(i, this.trunkH[i]!);
          this.writeCrown(i, true);
          matrixDirty = true;
        }
        this.trunks.setColorAt(i, this.trunkTint(i, step / 16));
      } else {
        this.restore(i);
        matrixDirty = true;
      }
      colourDirty = true;
      this.drawn[i] = want;
      this.chopStep[i] = step;
      if (want === PRISTINE) this.touched.delete(i);
      else this.touched.add(i);
    }

    // Anything we had marked and the server no longer reports is pristine again.
    for (const i of [...this.touched]) {
      if (seen.has(i)) continue;
      this.restore(i);
      this.drawn[i] = PRISTINE;
      this.chopStep[i] = 0;
      this.touched.delete(i);
      matrixDirty = true;
      colourDirty = true;
    }

    this.flush(matrixDirty, colourDirty);
  }

  /** Detaches first, so the scene-wide sweep in `IslandScene` cannot double up. */
  dispose(): void {
    for (const mesh of [this.trunks, this.crowns]) {
      mesh.removeFromParent();
      mesh.dispose();
      mesh.geometry.dispose();
      (mesh.material as MeshLambertMaterial).dispose();
    }
  }

  // --- internals ----------------------------------------------------------

  private restore(i: number): void {
    this.writeTrunk(i, this.trunkH[i]!);
    this.writeCrown(i, true);
    const bamboo = this.species[i] === TREE_BAMBOO;
    this.trunks.setColorAt(i, this.colour.setHex(bamboo ? BAMBOO_COLOR : TRUNK_COLOR));
  }

  /** Trunk colour at `t` of the way from fresh wood to a pale cut face. */
  private trunkTint(i: number, t: number): Color {
    const bamboo = this.species[i] === TREE_BAMBOO;
    this.base.setHex(bamboo ? BAMBOO_COLOR : TRUNK_COLOR);
    return this.colour.copy(this.base).lerp(this.cut, Math.min(1, Math.max(0, t)) * 0.75);
  }

  private writeTrunk(i: number, height: number): void {
    const w = this.trunkW[i]!;
    this.mat.makeScale(w, height, w);
    this.mat.setPosition(this.gx[i]!, this.gy[i]!, this.gz[i]!);
    this.trunks.setMatrixAt(i, this.mat);
  }

  private writeCrown(i: number, visible: boolean): void {
    if (visible) {
      this.mat.makeScale(this.crownW[i]!, this.crownH[i]!, this.crownW[i]!);
      this.mat.setPosition(this.gx[i]!, this.gy[i]! + this.crownY[i]!, this.gz[i]!);
    } else {
      // Scale 0 is how an instance hides: no branch in the draw, no reorder.
      this.mat.makeScale(0, 0, 0);
      this.mat.setPosition(this.gx[i]!, this.gy[i]!, this.gz[i]!);
    }
    this.crowns.setMatrixAt(i, this.mat);
  }

  private flush(matrix: boolean, colour: boolean): void {
    if (matrix) {
      this.trunks.instanceMatrix.needsUpdate = true;
      this.crowns.instanceMatrix.needsUpdate = true;
    }
    if (colour) {
      if (this.trunks.instanceColor) this.trunks.instanceColor.needsUpdate = true;
      if (this.crowns.instanceColor) this.crowns.instanceColor.needsUpdate = true;
    }
  }
}

function makeMesh(cap: number, scene: Scene): InstancedMesh {
  const geometry = new BoxGeometry(1, 1, 1).translate(0, 0.5, 0);
  const mesh = new InstancedMesh(
    geometry,
    new MeshLambertMaterial({ flatShading: true }),
    Math.max(1, cap),
  );
  mesh.count = 0;
  // One whole-island bounding sphere would never cull anyway, and trees are
  // never raycast, so skip the bookkeeping entirely.
  mesh.frustumCulled = false;
  // Allocates `instanceColor` for the whole buffer (see IslandScene.instanced).
  mesh.setColorAt(0, new Color(0xffffff));
  scene.add(mesh);
  return mesh;
}

/** Top of the terrain column a tree stands on; off-map trees sit at sea level. */
function groundY(terrain: Terrain, gridX: number, gridZ: number): number {
  const cx = Math.round(gridX);
  const cz = Math.round(gridZ);
  if (cx < 0 || cz < 0 || cx >= terrain.n || cz >= terrain.n) return 0;
  const l = terrain.level[cz * terrain.n + cx] ?? 0;
  return l < 0 ? 0 : l;
}
