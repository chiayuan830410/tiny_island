/**
 * Every colour the 3D island uses, in one place.
 *
 * Readability first: one flat colour per thing, no gradients and no textures.
 * Values are plain sRGB hex so the HTML legend in the sidebar can reuse them
 * verbatim (see `hex`).
 */

/** Canvas clear colour — plain sky blue. */
export const SKY = 0x8ec9e8;

/** The translucent sheet of sea at y = 0. */
export const SEA_SURFACE = 0x2f86d8;

/** Seabed top faces, shaded between these two by depth. */
export const SEABED_SHALLOW = 0x1c5c96;
export const SEABED_DEEP = 0x0a2046;

/** Exposed column walls are always the same soil brown. */
export const SIDE_SOIL = 0x7a5a3a;

/** Land top faces by the sim's zone id (1..5); 0 is sea and never used here. */
export const ZONE_TOP: Record<number, number> = {
  1: 0xe8d98f, // sand - pale yellow
  2: 0x6fb03f, // plain - grass green
  3: 0x35702c, // hill - deep green
  4: 0x9a9aa0, // rock - grey
  5: 0x8b7a63, // crater - grey brown
};

/** Tribe 0..3 = N red, E blue, S green, W purple. */
export const TRIBE_COLORS: readonly number[] = [0xe3372d, 0x2d6fe3, 0x2da14e, 0x8e44ad];

export const DEER_COLOR = 0x8a5a2b;

/** Streams and lakes sitting on top of the terrain. */
export const WATER_COLOR = 0x3fa9f5;

/** Field slabs by state 0..4. */
export const FIELD_COLORS: readonly number[] = [
  0x8a6a44, // fallow - soil brown
  0x5f4228, // tilling - dark brown
  0xb0703c, // tilled - orange brown
  0x8fd44f, // planted - young green
  0xf2c230, // ready - gold
];

/** The cube over a sick person's head. */
export const SICK_COLOR = 0xffffff;

/** The cube over the selected person's head. */
export const SELECT_COLOR = 0xffe14d;

/** 0xrrggbb -> "#rrggbb", for the HTML legend and sidebar chips. */
export function hex(c: number): string {
  return `#${c.toString(16).padStart(6, '0')}`;
}
