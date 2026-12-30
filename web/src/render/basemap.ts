import type { Meta } from '../types';
import type { Palette, RGB } from './palette';

/**
 * The base map is painted once per style into an n*n offscreen canvas, one
 * pixel per cell, and then uploaded as a texture that the stage scales up.
 * Painting per-cell in an ImageData buffer keeps 90k cells cheap, and letting
 * the GPU do the magnification is what gives `pixel` its hard edges (nearest)
 * and `antique` its soft wash (linear).
 */

function clamp01(v: number): number {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

function mix(a: RGB, b: RGB, t: number): RGB {
  return [
    a[0] + (b[0] - a[0]) * t,
    a[1] + (b[1] - a[1]) * t,
    a[2] + (b[2] - a[2]) * t,
  ];
}

export interface TerrainStats {
  maxElev: number;
  maxDepth: number;
}

export function terrainStats(meta: Meta): TerrainStats {
  let maxElev = 1;
  let maxDepth = 1;
  for (const e of meta.elev) {
    if (e > maxElev) maxElev = e;
    else if (-e > maxDepth) maxDepth = -e;
  }
  return { maxElev, maxDepth };
}

export function makeCanvas(w: number, h: number): HTMLCanvasElement {
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  return c;
}

/** Paint the static island for one palette. */
export function buildBaseCanvas(meta: Meta, pal: Palette, stats: TerrainStats): HTMLCanvasElement {
  const n = meta.n;
  const canvas = makeCanvas(n, n);
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('2D canvas 無法建立');
  const img = ctx.createImageData(n, n);
  const px = img.data;
  const { elev, zone } = meta;
  const { maxElev, maxDepth } = stats;
  const isSea = (i: number): boolean => elev[i]! <= 0;

  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      const i = y * n + x;
      const e = elev[i]!;
      let rgb: RGB;

      if (e <= 0) {
        // Depth ramp, shallow at the shore.
        const t = clamp01(-e / maxDepth);
        rgb = mix(pal.oceanShallow, pal.oceanDeep, Math.pow(t, 0.55));
        if (pal.ripple) {
          const r = pal.ripple;
          const wave = y + Math.sin((x / r.period) * Math.PI * 2) * r.amplitude;
          // Engraved lines parallel to nothing in particular — just enough to
          // read as "sea" on an old chart.
          const d = Math.abs(((wave % r.spacing) + r.spacing) % r.spacing);
          if (d < 1) rgb = mix(rgb, r.color, r.alpha * (1 - d));
        }
      } else {
        const base = pal.zone[zone[i]!] ?? pal.zone[2]!;
        let t = clamp01(e / maxElev);
        if (pal.shadeSteps > 0) {
          t = Math.floor(t * pal.shadeSteps) / Math.max(1, pal.shadeSteps - 1);
          t = clamp01(t);
        }
        // Relief: light from the north-west.
        const west = elev[x > 0 ? i - 1 : i]!;
        const north = elev[y > 0 ? i - n : i]!;
        const relief = clamp01(0.5 + (west - e + (north - e)) * 0.02);
        const shade =
          (pal.shadeLow + (pal.shadeHigh - pal.shadeLow) * t) * (0.86 + 0.28 * relief);
        rgb = [base[0] * shade, base[1] * shade, base[2] * shade];

        if (pal.contour) {
          const c = pal.contour;
          const band = Math.floor(e / c.stepM);
          const eastI = x + 1 < n ? i + 1 : i;
          const southI = y + 1 < n ? i + n : i;
          const crosses =
            (elev[eastI]! > 0 && Math.floor(elev[eastI]! / c.stepM) !== band) ||
            (elev[southI]! > 0 && Math.floor(elev[southI]! / c.stepM) !== band);
          if (crosses) rgb = mix(rgb, c.color, c.alpha);
        }

        if (pal.coast) {
          const shore =
            (x > 0 && isSea(i - 1)) ||
            (x + 1 < n && isSea(i + 1)) ||
            (y > 0 && isSea(i - n)) ||
            (y + 1 < n && isSea(i + n));
          if (shore) rgb = mix(rgb, pal.coast, 0.7);
        }
      }

      if (pal.grid && (x % pal.grid.step === 0 || y % pal.grid.step === 0)) {
        rgb = mix(rgb, pal.grid.color, pal.grid.alpha);
      }

      if (pal.posterize > 0) {
        const q = pal.posterize;
        rgb = [
          Math.round((rgb[0] / 255) * q) * (255 / q),
          Math.round((rgb[1] / 255) * q) * (255 / q),
          Math.round((rgb[2] / 255) * q) * (255 / q),
        ];
      }

      const o = i * 4;
      px[o] = rgb[0];
      px[o + 1] = rgb[1];
      px[o + 2] = rgb[2];
      px[o + 3] = 255;
    }
  }

  ctx.putImageData(img, 0, 0);
  return canvas;
}
