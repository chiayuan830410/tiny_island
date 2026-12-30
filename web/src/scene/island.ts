import {
  AmbientLight,
  BoxGeometry,
  Color,
  DirectionalLight,
  DoubleSide,
  InstancedMesh,
  Matrix4,
  Mesh,
  MeshLambertMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  Raycaster,
  Scene,
  Vector2,
  WebGLRenderer,
} from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import type { Meta, Person, ViewState } from '../types';
import {
  DEER_COLOR,
  FIELD_COLORS,
  SEA_SURFACE,
  SELECT_COLOR,
  SICK_COLOR,
  SKY,
  TRIBE_COLORS,
  WATER_COLOR,
} from './colors';
import { buildTerrain, type Terrain } from './terrain';

/**
 * The whole map view: one baked terrain mesh, one sea sheet, and a handful of
 * InstancedMeshes for everything that moves. Each `ViewState` only rewrites
 * instance matrices and colours; nothing is allocated or rebuilt per frame.
 */

/**
 * Instance caps. Water, people and deer follow the agreed budget; fields got
 * raised from 4000 because a live island already publishes ~14k tilled cells
 * and truncating two thirds of the farmland is exactly the kind of silent hole
 * this view exists to avoid. An instance costs ~76 bytes, so the headroom is
 * free.
 */
const WATER_CAP = 20000;
const FIELD_CAP = 20000;
const PEOPLE_CAP = 2000;
const DEER_CAP = 4000;

const PERSON_H = 2.4;
/** Camera distance that frames the whole island, as a multiple of the grid. */
const HOME_DISTANCE = 1.15;
const MIN_DISTANCE = 30;
const MAX_DISTANCE = 600;
/** A pointer that travels further than this is a camera drag, not a click. */
const CLICK_SLOP_PX = 5;

export interface IslandSceneOptions {
  meta: Meta;
  onPick: (person: Person | null) => void;
}

export class IslandScene {
  private readonly meta: Meta;
  private readonly onPick: (p: Person | null) => void;
  private readonly terrain: Terrain;

  private readonly scene = new Scene();
  private readonly camera: PerspectiveCamera;
  private renderer: WebGLRenderer | null = null;
  private controls: OrbitControls | null = null;

  private readonly water: InstancedMesh;
  private readonly fields: InstancedMesh;
  private readonly people: InstancedMesh;
  private readonly sick: InstancedMesh;
  private readonly deer: InstancedMesh;
  private readonly marker: Mesh;

  /** instanceId -> person, so a raycast hit can be turned back into data. */
  private readonly peopleAt: Person[] = [];

  private readonly raycaster = new Raycaster();
  private readonly pointer = new Vector2();
  private readonly mat = new Matrix4();
  private readonly colour = new Color();

  private state: ViewState | null = null;
  private selectedId: number | null = null;
  private host: HTMLElement | null = null;
  private resizeObserver: ResizeObserver | null = null;
  private frame = 0;
  private downAt: { x: number; y: number } | null = null;
  private disposed = false;

  constructor(opts: IslandSceneOptions) {
    this.meta = opts.meta;
    this.onPick = opts.onPick;
    this.terrain = buildTerrain(opts.meta);

    const n = opts.meta.n;
    this.scene.background = new Color(SKY);

    // --- static island ----------------------------------------------------
    const ground = new Mesh(
      this.terrain.geometry,
      new MeshLambertMaterial({ vertexColors: true, flatShading: true }),
    );
    ground.frustumCulled = false;
    this.scene.add(ground);

    // One translucent sheet of sea over the full map extent at y = 0.
    const sea = new Mesh(
      new PlaneGeometry(n, n),
      new MeshLambertMaterial({
        color: SEA_SURFACE,
        transparent: true,
        opacity: 0.55,
        depthWrite: false,
        side: DoubleSide,
      }),
    );
    sea.rotation.x = -Math.PI / 2;
    sea.renderOrder = 1;
    this.scene.add(sea);

    // --- moving layers ----------------------------------------------------
    // Translucent, but it still writes depth: the slabs have to occlude their
    // own back faces, and the only transparent thing behind them is the sea
    // sheet, which is already drawn by then (lower renderOrder).
    this.water = this.instanced(new BoxGeometry(1, 0.5, 1), WATER_CAP, {
      color: WATER_COLOR,
      transparent: true,
      opacity: 0.78,
    });
    this.water.renderOrder = 2;

    this.fields = this.instanced(
      new BoxGeometry(1, 0.15, 1),
      FIELD_CAP,
      { flatShading: true },
      true,
    );
    this.people = this.instanced(
      new BoxGeometry(0.9, PERSON_H, 0.9),
      PEOPLE_CAP,
      { flatShading: true },
      true,
    );
    this.sick = this.instanced(new BoxGeometry(0.5, 0.5, 0.5), PEOPLE_CAP, {
      color: SICK_COLOR,
      flatShading: true,
    });
    this.deer = this.instanced(new BoxGeometry(0.8, 0.8, 1.3), DEER_CAP, {
      color: DEER_COLOR,
      flatShading: true,
    });

    this.marker = new Mesh(
      new BoxGeometry(0.7, 0.7, 0.7),
      new MeshLambertMaterial({ color: SELECT_COLOR, flatShading: true }),
    );
    this.marker.visible = false;
    this.marker.frustumCulled = false;
    this.scene.add(this.marker);

    // --- light & camera ---------------------------------------------------
    // No shadow maps on purpose: flat shading already separates the faces and
    // a shadow pass over 100k+ quads would cost far more than it reads.
    //
    // Intensities look high because three's Lambert BRDF divides by PI: a top
    // face (N.L = 0.73 for this sun) ends up at (1.3 + 2.5 * 0.73) / PI ~= 1.0
    // of its own colour, sunlit walls at ~0.8 and shaded walls at ~0.41. That
    // spread is what gives the blocks their edges without any shadows.
    const sun = new DirectionalLight(0xffffff, 2.5);
    sun.position.set(n * 0.6, n * 0.9, n * 0.6);
    this.scene.add(sun);
    this.scene.add(new AmbientLight(0xffffff, 1.3));

    this.camera = new PerspectiveCamera(50, 1, 1, 4000);
    this.applyHomeView();
  }

  /**
   * `perInstanceColor` allocates `instanceColor`, which is all a per-instance
   * tint needs. Note it must NOT be paired with `vertexColors: true`: that
   * define makes the shader read a `color` attribute the box geometry does not
   * have, and an unbound attribute reads as black.
   */
  private instanced(
    geometry: BoxGeometry,
    cap: number,
    params: ConstructorParameters<typeof MeshLambertMaterial>[0],
    perInstanceColor = false,
  ): InstancedMesh {
    const mesh = new InstancedMesh(geometry, new MeshLambertMaterial(params), cap);
    mesh.count = 0;
    // The island is small enough to always be in view; skipping culling also
    // means we never have to recompute a bounding sphere for drawing.
    mesh.frustumCulled = false;
    // One write allocates the whole attribute (sized from instanceMatrix.count).
    if (perInstanceColor) mesh.setColorAt(0, this.colour.setHex(0xffffff));
    this.scene.add(mesh);
    return mesh;
  }

  // --- lifecycle ----------------------------------------------------------

  mount(host: HTMLElement): void {
    this.host = host;
    const renderer = new WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(2, window.devicePixelRatio || 1));
    host.appendChild(renderer.domElement);
    this.renderer = renderer;

    const controls = new OrbitControls(this.camera, renderer.domElement);
    controls.enableDamping = true;
    controls.dampingFactor = 0.08;
    controls.minDistance = MIN_DISTANCE;
    controls.maxDistance = MAX_DISTANCE;
    // Never let the camera dip under the island or look straight down the pole.
    controls.minPolarAngle = 0.08;
    controls.maxPolarAngle = Math.PI / 2 - 0.05;
    controls.target.set(0, 0, 0);
    controls.update();
    this.controls = controls;

    renderer.domElement.addEventListener('pointerdown', this.onPointerDown);
    renderer.domElement.addEventListener('pointerup', this.onPointerUp);

    this.resizeObserver = new ResizeObserver(() => this.resize());
    this.resizeObserver.observe(host);
    this.resize();

    const loop = (): void => {
      if (this.disposed) return;
      this.frame = requestAnimationFrame(loop);
      this.controls?.update();
      this.renderer?.render(this.scene, this.camera);
    };
    this.frame = requestAnimationFrame(loop);
  }

  dispose(): void {
    this.disposed = true;
    cancelAnimationFrame(this.frame);
    this.resizeObserver?.disconnect();
    this.resizeObserver = null;
    const canvas = this.renderer?.domElement;
    canvas?.removeEventListener('pointerdown', this.onPointerDown);
    canvas?.removeEventListener('pointerup', this.onPointerUp);
    this.controls?.dispose();
    this.controls = null;
    this.scene.traverse((o) => {
      if (o instanceof Mesh) {
        o.geometry.dispose();
        const m = o.material;
        if (Array.isArray(m)) m.forEach((x) => x.dispose());
        else m.dispose();
      }
    });
    this.renderer?.dispose();
    if (canvas && canvas.parentNode) canvas.parentNode.removeChild(canvas);
    this.renderer = null;
    this.host = null;
  }

  private resize(): void {
    const host = this.host;
    const renderer = this.renderer;
    if (!host || !renderer) return;
    const w = Math.max(1, host.clientWidth);
    const h = Math.max(1, host.clientHeight);
    renderer.setSize(w, h, false);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
  }

  // --- camera -------------------------------------------------------------

  /**
   * Looking down at the island centre from above the south-east at 45°:
   * a unit vector 45° up is (0.5, sin45, 0.5) once the horizontal half is
   * split evenly between east (+x) and south (+z).
   */
  private applyHomeView(): void {
    const d = Math.min(MAX_DISTANCE, this.meta.n * HOME_DISTANCE);
    this.camera.position.set(d * 0.5, d * Math.SQRT1_2, d * 0.5);
    this.camera.lookAt(0, 0, 0);
  }

  resetView(): void {
    this.applyHomeView();
    if (this.controls) {
      this.controls.target.set(0, 0, 0);
      this.controls.update();
    }
  }

  zoomBy(factor: number): void {
    const controls = this.controls;
    if (!controls) return;
    const target = controls.target;
    const dir = this.camera.position.clone().sub(target);
    const len = Math.min(MAX_DISTANCE, Math.max(MIN_DISTANCE, dir.length() / factor));
    this.camera.position.copy(target).add(dir.setLength(len));
    controls.update();
  }

  // --- data ---------------------------------------------------------------

  /** World-space top of a cell; actors on sea cells stand on the water. */
  private standY(cell: number): number {
    const l = this.terrain.level[cell] ?? 0;
    return l < 0 ? 0 : l;
  }

  private worldX(cell: number): number {
    return (cell % this.terrain.n) - this.terrain.offset;
  }

  private worldZ(cell: number): number {
    return Math.floor(cell / this.terrain.n) - this.terrain.offset;
  }

  setState(v: ViewState): void {
    this.state = v;
    const cells = this.terrain.n * this.terrain.n;
    const inBounds = (c: number): boolean => Number.isInteger(c) && c >= 0 && c < cells;

    // Water: a thin translucent slab resting on the cell's top face.
    let k = 0;
    for (const [cell] of v.water) {
      if (k >= WATER_CAP) break;
      if (!inBounds(cell)) continue;
      this.mat.makeTranslation(this.worldX(cell), this.standY(cell) + 0.25, this.worldZ(cell));
      this.water.setMatrixAt(k++, this.mat);
    }
    this.water.count = k;
    this.water.instanceMatrix.needsUpdate = true;

    // Fields: a flat plate glued to the top face, coloured by state.
    k = 0;
    for (const [cell, fstate] of v.fields) {
      if (k >= FIELD_CAP) break;
      if (!inBounds(cell)) continue;
      this.mat.makeTranslation(this.worldX(cell), this.standY(cell) + 0.08, this.worldZ(cell));
      this.fields.setMatrixAt(k, this.mat);
      this.fields.setColorAt(k, this.colour.setHex(FIELD_COLORS[fstate] ?? FIELD_COLORS[0]!));
      k++;
    }
    this.fields.count = k;
    this.fields.instanceMatrix.needsUpdate = true;
    if (this.fields.instanceColor) this.fields.instanceColor.needsUpdate = true;

    // People: a chunky box standing on the ground, plus a white cube for the
    // sick. Instance order is the lookup table for click picking.
    this.peopleAt.length = 0;
    let sickCount = 0;
    for (const p of v.people) {
      if (this.peopleAt.length >= PEOPLE_CAP) break;
      const cell = p.y * this.terrain.n + p.x;
      const base = inBounds(cell) ? this.standY(cell) : 0;
      const x = p.x - this.terrain.offset;
      const z = p.y - this.terrain.offset;
      const i = this.peopleAt.length;
      this.mat.makeTranslation(x, base + PERSON_H / 2, z);
      this.people.setMatrixAt(i, this.mat);
      this.people.setColorAt(i, this.colour.setHex(TRIBE_COLORS[p.tribe] ?? 0x888888));
      this.peopleAt.push(p);
      if (p.sick) {
        this.mat.makeTranslation(x, base + PERSON_H + 0.35, z);
        this.sick.setMatrixAt(sickCount++, this.mat);
      }
    }
    this.people.count = this.peopleAt.length;
    this.people.instanceMatrix.needsUpdate = true;
    if (this.people.instanceColor) this.people.instanceColor.needsUpdate = true;
    // Picking tests the instance bounding sphere first, and it is cached, so it
    // has to be invalidated whenever the crowd moves.
    this.people.computeBoundingSphere();
    this.sick.count = sickCount;
    this.sick.instanceMatrix.needsUpdate = true;

    k = 0;
    for (const cell of v.deer) {
      if (k >= DEER_CAP) break;
      if (!inBounds(cell)) continue;
      this.mat.makeTranslation(this.worldX(cell), this.standY(cell) + 0.4, this.worldZ(cell));
      this.deer.setMatrixAt(k++, this.mat);
    }
    this.deer.count = k;
    this.deer.instanceMatrix.needsUpdate = true;

    this.placeMarker();
  }

  setSelected(id: number | null): void {
    this.selectedId = id;
    this.placeMarker();
  }

  /** The yellow cube rides on the selected person's head. */
  private placeMarker(): void {
    const id = this.selectedId;
    const p = id === null ? undefined : this.state?.people.find((q) => q.id === id);
    if (!p) {
      this.marker.visible = false;
      return;
    }
    const cell = p.y * this.terrain.n + p.x;
    const base = this.standY(cell);
    this.marker.position.set(
      p.x - this.terrain.offset,
      base + PERSON_H + (p.sick ? 1.1 : 0.45),
      p.y - this.terrain.offset,
    );
    this.marker.visible = true;
  }

  // --- picking ------------------------------------------------------------

  private readonly onPointerDown = (e: PointerEvent): void => {
    this.downAt = { x: e.clientX, y: e.clientY };
  };

  private readonly onPointerUp = (e: PointerEvent): void => {
    const down = this.downAt;
    this.downAt = null;
    if (!down || e.button !== 0) return;
    if (Math.abs(e.clientX - down.x) > CLICK_SLOP_PX) return;
    if (Math.abs(e.clientY - down.y) > CLICK_SLOP_PX) return;

    const canvas = this.renderer?.domElement;
    if (!canvas || this.people.count === 0) {
      this.onPick(null);
      return;
    }
    const rect = canvas.getBoundingClientRect();
    this.pointer.set(
      ((e.clientX - rect.left) / rect.width) * 2 - 1,
      -((e.clientY - rect.top) / rect.height) * 2 + 1,
    );
    this.raycaster.setFromCamera(this.pointer, this.camera);
    const hits = this.raycaster.intersectObject(this.people, false);
    const id = hits[0]?.instanceId;
    this.onPick(id === undefined ? null : (this.peopleAt[id] ?? null));
  };
}
