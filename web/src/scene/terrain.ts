import { BufferAttribute, BufferGeometry } from 'three';
import type { Meta } from '../types';
import { SEABED_DEEP, SEABED_SHALLOW, SIDE_SOIL, ZONE_TOP } from './colors';

/**
 * The static island, baked once into a single BufferGeometry.
 *
 * World units are cells: one cell is 1 x 1 on the XZ plane, X runs east and Z
 * runs south, and the origin sits at the centre of the island. Height is
 * quantised to blocks of 4 metres so the terrain reads like stacked cubes;
 * one block is one world unit tall, which exaggerates relief 2.5x against the
 * 10 m cells and is exactly what makes the hills legible.
 *
 * Geometry is non-indexed (6 vertices per quad) with explicit face normals and
 * per-vertex colours, drawn with `flatShading`. Every quad therefore gets one
 * crisp colour and one crisp shade, which is the whole Minecraft look.
 */

/** Metres of elevation per block of height. */
export const METRES_PER_BLOCK = 4;

/**
 * Column walls stop this many blocks below their top face. Anything deeper is
 * under the sea surface and invisible anyway, so the cap just keeps the
 * geometry bounded where the shelf drops away fast.
 */
const MAX_WALL_DROP = 8;

/** Number of brightness bands used for the height shading. */
const SHADE_BANDS = 6;
const SHADE_LOW = 0.78;
const SHADE_HIGH = 1.16;

export interface Terrain {
  n: number;
  /** Quantised block level per cell = the y of its top face. */
  level: Int16Array;
  /** 1 where `elev > 0`. */
  land: Uint8Array;
  /** Highest land level, for camera framing. */
  maxLevel: number;
  /** Subtract from a grid coordinate to get a world coordinate. */
  offset: number;
  geometry: BufferGeometry;
  /** Quads emitted; handy for the console when tuning. */
  quads: number;
}

/** sRGB 0..1 -> linear 0..1; three expects vertex colours in linear space. */
function toLinear(v: number): number {
  return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
}

function splitHex(c: number): [number, number, number] {
  return [((c >> 16) & 0xff) / 255, ((c >> 8) & 0xff) / 255, (c & 0xff) / 255];
}

function mix(a: [number, number, number], b: [number, number, number], t: number): [number, number, number] {
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
}

/** Writer for one quad of the terrain mesh. */
class QuadWriter {
  private i = 0;
  readonly pos: Float32Array;
  readonly nrm: Float32Array;
  readonly col: Float32Array;

  constructor(quads: number) {
    this.pos = new Float32Array(quads * 6 * 3);
    this.nrm = new Float32Array(quads * 6 * 3);
    this.col = new Float32Array(quads * 6 * 3);
  }

  /** Corners must wind counter-clockwise as seen from the normal's side. */
  push(
    corners: readonly [number, number, number][],
    nx: number,
    ny: number,
    nz: number,
    rgb: readonly [number, number, number],
  ): void {
    const order = [0, 1, 2, 0, 2, 3];
    const r = toLinear(rgb[0]);
    const g = toLinear(rgb[1]);
    const b = toLinear(rgb[2]);
    for (const o of order) {
      const c = corners[o]!;
      const k = this.i * 3;
      this.pos[k] = c[0];
      this.pos[k + 1] = c[1];
      this.pos[k + 2] = c[2];
      this.nrm[k] = nx;
      this.nrm[k + 1] = ny;
      this.nrm[k + 2] = nz;
      this.col[k] = r;
      this.col[k + 1] = g;
      this.col[k + 2] = b;
      this.i++;
    }
  }
}

export function buildTerrain(meta: Meta): Terrain {
  const n = meta.n;
  const cells = n * n;
  const level = new Int16Array(cells);
  const land = new Uint8Array(cells);
  let maxLevel = 1;
  let maxDepthLevel = -1;

  for (let i = 0; i < cells; i++) {
    const e = meta.elev[i] ?? 0;
    if (e > 0) {
      land[i] = 1;
      // Land is always at least one block proud of the sea surface, so the
      // coastline never z-fights with the water sheet.
      const l = Math.max(1, Math.round(e / METRES_PER_BLOCK));
      level[i] = l;
      if (l > maxLevel) maxLevel = l;
    } else {
      // Likewise the seabed is always at least one block below the surface.
      const l = Math.min(-1, Math.floor(e / METRES_PER_BLOCK));
      level[i] = l;
      if (l < maxDepthLevel) maxDepthLevel = l;
    }
  }

  // Pass 1: count quads so the typed arrays can be allocated exactly once.
  // Every cell gets a top face; land cells also get a wall per lower neighbour.
  let quads = cells;
  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      const i = y * n + x;
      if (!land[i]) continue;
      const l = level[i]!;
      if (neighbourLevel(level, n, x, y - 1) < l) quads++;
      if (neighbourLevel(level, n, x, y + 1) < l) quads++;
      if (neighbourLevel(level, n, x - 1, y) < l) quads++;
      if (neighbourLevel(level, n, x + 1, y) < l) quads++;
    }
  }

  // Pass 2: emit.
  const w = new QuadWriter(quads);
  const side = splitHex(SIDE_SOIL);
  const bedShallow = splitHex(SEABED_SHALLOW);
  const bedDeep = splitHex(SEABED_DEEP);
  const offset = n / 2;
  const depthSpan = Math.max(1, -maxDepthLevel);

  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      const i = y * n + x;
      const l = level[i]!;
      const x0 = x - offset;
      const x1 = x0 + 1;
      const z0 = y - offset;
      const z1 = z0 + 1;

      // Top face.
      const top: [number, number, number] = land[i]
        ? shade(zoneColor(meta.zone[i] ?? 2), l, maxLevel)
        : mix(bedShallow, bedDeep, Math.min(1, -l / depthSpan));
      w.push(
        [
          [x0, l, z0],
          [x0, l, z1],
          [x1, l, z1],
          [x1, l, z0],
        ],
        0,
        1,
        0,
        top,
      );

      if (!land[i]) continue;

      // Walls, one per neighbour that sits lower (or is off the map).
      const north = neighbourLevel(level, n, x, y - 1);
      if (north < l) {
        const b = wallBottom(l, north);
        w.push(
          [
            [x1, b, z0],
            [x0, b, z0],
            [x0, l, z0],
            [x1, l, z0],
          ],
          0,
          0,
          -1,
          side,
        );
      }
      const south = neighbourLevel(level, n, x, y + 1);
      if (south < l) {
        const b = wallBottom(l, south);
        w.push(
          [
            [x0, b, z1],
            [x1, b, z1],
            [x1, l, z1],
            [x0, l, z1],
          ],
          0,
          0,
          1,
          side,
        );
      }
      const west = neighbourLevel(level, n, x - 1, y);
      if (west < l) {
        const b = wallBottom(l, west);
        w.push(
          [
            [x0, b, z0],
            [x0, b, z1],
            [x0, l, z1],
            [x0, l, z0],
          ],
          -1,
          0,
          0,
          side,
        );
      }
      const east = neighbourLevel(level, n, x + 1, y);
      if (east < l) {
        const b = wallBottom(l, east);
        w.push(
          [
            [x1, b, z1],
            [x1, b, z0],
            [x1, l, z0],
            [x1, l, z1],
          ],
          1,
          0,
          0,
          side,
        );
      }
    }
  }

  const geometry = new BufferGeometry();
  geometry.setAttribute('position', new BufferAttribute(w.pos, 3));
  geometry.setAttribute('normal', new BufferAttribute(w.nrm, 3));
  geometry.setAttribute('color', new BufferAttribute(w.col, 3));
  geometry.computeBoundingSphere();

  return { n, level, land, maxLevel, offset: offset - 0.5, geometry, quads };
}

/** Off-map counts as open sea one block down. */
function neighbourLevel(level: Int16Array, n: number, x: number, y: number): number {
  if (x < 0 || y < 0 || x >= n || y >= n) return -1;
  return level[y * n + x]!;
}

function wallBottom(l: number, neighbour: number): number {
  return Math.max(neighbour, l - MAX_WALL_DROP);
}

function zoneColor(zone: number): [number, number, number] {
  return splitHex(ZONE_TOP[zone] ?? ZONE_TOP[2]!);
}

/** Higher ground reads a little brighter, in `SHADE_BANDS` discrete steps. */
function shade(rgb: [number, number, number], l: number, maxLevel: number): [number, number, number] {
  const band = Math.min(SHADE_BANDS - 1, Math.floor((l / (maxLevel + 1)) * SHADE_BANDS));
  const f = SHADE_LOW + (SHADE_HIGH - SHADE_LOW) * (band / (SHADE_BANDS - 1));
  return [Math.min(1, rgb[0] * f), Math.min(1, rgb[1] * f), Math.min(1, rgb[2] * f)];
}
