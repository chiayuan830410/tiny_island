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

/**
 * The two named characters, by `id % 2`: blue and orange, chosen because they
 * stay apart from every terrain green and from each other for the common
 * colour-blindness types.
 */
export const ACTOR_COLORS: readonly number[] = [0x2d6fe3, 0xef8321];

/** Trunks: hardwood/fruit are soil brown, bamboo is its own pale green cane. */
export const TRUNK_COLOR = 0x6b4a2a;
export const BAMBOO_COLOR = 0x8fc25a;
/** A part-chopped trunk is tinted towards this, so the notch reads from afar. */
export const TRUNK_CHOPPED = 0xd8b183;

/**
 * Crowns by species. Fruit is a warm olive — the hardwood green mixed ~28%
 * towards fruit red, which is as close as a one-colour-per-instance crown gets
 * to "green foliage with red fruit in it" without a third instanced mesh.
 * Bamboo has no crown; its entry is unused.
 */
export const CROWN_COLORS: readonly number[] = [0x1f5c21, 0x576a30, 0x8fc25a];

/** Ground items: hashed into this ramp by their (Chinese) name. */
export const ITEM_COLORS: readonly number[] = [
  0xd9a441, // warm sand
  0xcf6b4a, // terracotta
  0x7f9ec4, // steel blue
  0xb07bc4, // mauve
  0x4fb3a4, // teal
  0xc9c05a, // straw
  0x9a7b5a, // timber
  0xe08aa8, // rose
];

/** Fires: lit is an unlit-by-the-sun orange (MeshBasic), out is cold ash. */
export const FIRE_LIT = 0xff8a2b;
export const FIRE_OUT = 0x3b3b3b;

/** The cube over a sick person's head. */
export const SICK_COLOR = 0xffffff;

/** The cube over the selected person's head. */
export const SELECT_COLOR = 0xffe14d;

/** 0xrrggbb -> "#rrggbb", for the HTML legend and sidebar chips. */
export function hex(c: number): string {
  return `#${c.toString(16).padStart(6, '0')}`;
}

/** Characters are told apart by colour, cycled off their id. */
export function actorColor(id: number): number {
  const n = ACTOR_COLORS.length;
  return ACTOR_COLORS[((id % n) + n) % n] ?? 0x888888;
}

/**
 * A stable colour per item kind, hashed (FNV-1a) from its Chinese name. The
 * sim puts names, not kind ids, on the wire, so there is nothing else to key
 * off — and a hash at least guarantees every 原木 is the same colour.
 */
export function itemColor(name: string): number {
  let h = 2166136261;
  for (let i = 0; i < name.length; i++) {
    h ^= name.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return ITEM_COLORS[(h >>> 0) % ITEM_COLORS.length] ?? ITEM_COLORS[0]!;
}
