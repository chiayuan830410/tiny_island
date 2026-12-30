import type { StyleName } from '../types';

export type RGB = [number, number, number];

export interface Palette {
  name: StyleName;
  /** Sidebar button caption. */
  label: string;
  /** Canvas clear colour (water beyond the island, page backdrop). */
  background: number;
  /** Deep / shallow ends of the ocean ramp. */
  oceanDeep: RGB;
  oceanShallow: RGB;
  /** Land zone base colours, indexed by the sim's zone id (1..5). */
  zone: Record<number, RGB>;
  /** Elevation shading: brightness multiplier at sea level .. at the summit. */
  shadeLow: number;
  shadeHigh: number;
  /** Quantise the shading into this many bands; 0 = smooth. */
  shadeSteps: number;
  /** Darker line traced along the land side of the shoreline. */
  coast: RGB | null;
  /** Antique-style elevation contours baked into the base texture. */
  contour: { stepM: number; color: RGB; alpha: number } | null;
  /** Antique-style engraved wave lines over the sea. */
  ripple: { color: RGB; alpha: number; spacing: number; amplitude: number; period: number } | null;
  /** Faint chart grid every `step` cells. */
  grid: { color: RGB; alpha: number; step: number } | null;
  /** Surface-water overlay. */
  water: RGB;
  waterAlphaMin: number;
  waterAlphaMax: number;
  /** Field overlay by state 0..4. */
  field: [RGB, RGB, RGB, RGB, RGB];
  fieldAlpha: number;
  /** Dots. */
  deer: number;
  deerStroke: number | null;
  /** Tribe 0..3 = N red, E blue, S green, W purple. */
  tribe: [number, number, number, number];
  /** Ring drawn around sick people. */
  sickRing: number;
  /** Ring drawn around the selected person. */
  selectRing: number;
  /** Texture filtering: hard pixels or smoothed. */
  scaleMode: 'nearest' | 'linear';
  /** Pixel style quantises the base map to this many levels per channel. */
  posterize: number;
  /** CSS colour behind the Pixi canvas (page chrome match). */
  cssBackdrop: string;
}

export const PIXEL: Palette = {
  name: 'pixel',
  label: '像素',
  background: 0x0a2140,
  oceanDeep: [8, 24, 64],
  oceanShallow: [38, 132, 214],
  zone: {
    1: [243, 222, 134], // sand
    2: [86, 184, 62], // plain
    3: [46, 128, 54], // hill
    4: [150, 150, 158], // rock
    5: [46, 120, 134], // crater lake basin
  },
  shadeLow: 0.72,
  shadeHigh: 1.3,
  shadeSteps: 5,
  coast: [36, 28, 20],
  contour: null,
  ripple: null,
  grid: null,
  water: [46, 150, 255],
  waterAlphaMin: 0.35,
  waterAlphaMax: 1,
  field: [
    [120, 86, 52], // fallow - brown
    [150, 108, 62], // tilling
    [176, 132, 70], // tilled
    [120, 196, 64], // planted - green
    [250, 212, 54], // ready - gold
  ],
  fieldAlpha: 1,
  deer: 0x8a5a2b,
  deerStroke: null,
  tribe: [0xff3b30, 0x2f7bff, 0x27c93f, 0xb44cff],
  sickRing: 0xffffff,
  selectRing: 0xffe600,
  scaleMode: 'nearest',
  posterize: 12,
  cssBackdrop: '#0a2140',
};

export const ANTIQUE: Palette = {
  name: 'antique',
  label: '古地圖',
  background: 0xd9c49a,
  oceanDeep: [186, 166, 130],
  oceanShallow: [214, 198, 162],
  zone: {
    1: [226, 208, 166], // sand
    2: [186, 190, 142], // plain
    3: [160, 170, 124], // hill
    4: [172, 158, 132], // rock
    5: [150, 166, 148], // crater lake basin
  },
  shadeLow: 0.86,
  shadeHigh: 1.1,
  shadeSteps: 0,
  coast: [92, 70, 44],
  contour: { stepM: 18, color: [120, 94, 58], alpha: 0.5 },
  ripple: { color: [138, 118, 82], alpha: 0.4, spacing: 7, amplitude: 2.4, period: 13 },
  grid: { color: [120, 96, 62], alpha: 0.14, step: 30 },
  water: [96, 122, 140],
  waterAlphaMin: 0.3,
  waterAlphaMax: 0.78,
  field: [
    [138, 112, 76],
    [154, 124, 80],
    [168, 142, 92],
    [142, 156, 96],
    [206, 176, 92],
  ],
  fieldAlpha: 0.85,
  deer: 0x6b4a28,
  deerStroke: 0x3d2a16,
  tribe: [0xa8322c, 0x33597f, 0x3f7a46, 0x6f4a86],
  sickRing: 0xf6ecd2,
  selectRing: 0x3a2a14,
  scaleMode: 'linear',
  posterize: 0,
  cssBackdrop: '#d9c49a',
};

export const PALETTES: Record<StyleName, Palette> = {
  pixel: PIXEL,
  antique: ANTIQUE,
};

export const STYLE_ORDER: StyleName[] = ['pixel', 'antique'];

/** 0xrrggbb -> "#rrggbb", for the HTML legend and chips. */
export function hex(c: number): string {
  return `#${c.toString(16).padStart(6, '0')}`;
}

export function rgbCss(c: RGB): string {
  return `rgb(${Math.round(c[0])} ${Math.round(c[1])} ${Math.round(c[2])})`;
}
