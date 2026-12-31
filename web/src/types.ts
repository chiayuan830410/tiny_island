/** Wire types shared with the Rust observer (crates/runner/src/serve.rs). */

/** `GET /api/meta` — the static island, sent once per page load. */
export interface Meta {
  /** Cells per side; the grid is n*n. */
  n: number;
  /** Metres per cell side. */
  cell_m: number;
  /** n*n elevations in metres; <= 0 is ocean. */
  elev: number[];
  /** n*n soil zones: 0 sea, 1 sand, 2 plain, 3 hill, 4 rock, 5 crater lake. */
  zone: number[];
}

export interface Person {
  id: number;
  tribe: number;
  /** Continuous cell-space position (fractional): people walk, not teleport. */
  x: number;
  y: number;
  age: number;
  female: boolean;
  /** Rust `Debug` of the Goal enum, e.g. "Idle" or "Till(1234)". */
  goal: string;
  sick: boolean;
  thirst: number;
  hunger: number;
  /**
   * Today's activity log as `[hour, goal]`, oldest first, cleared at midnight.
   * `goal` has the same shape as `goal` above (`"Sleep"`, `"Till(123)"`, ...).
   */
  today: [number, string][];
}

/** Tree species ids as sent by `/api/trees`: 0 hardwood, 1 fruit, 2 bamboo. */
export const TREE_BAMBOO = 2;

/**
 * `GET /api/trees` — every tree on the island, sent once per page load.
 * There are 20k-40k of them and they never move, so they ride their own
 * endpoint instead of bloating each `ViewState`; only the handful that get
 * chopped come back per-frame in `tree_updates`.
 */
export interface TreeStatic {
  id: number;
  /** Grid coordinates, same grid as `Meta`. */
  x: number;
  z: number;
  /** Species: 0 hardwood, 1 fruit, 2 bamboo. */
  sp: 0 | 1 | 2;
  /** Diameter at breast height, in centimetres. */
  d: number;
}

/**
 * One of the named AI characters. Replaces `Person` as the thing the viewer
 * draws: the object-level world runs a couple of agents, not four tribes.
 */
export interface Actor {
  id: number;
  name: string;
  /** Continuous grid coordinates (`z`, not `y` — these are world-space pairs). */
  x: number;
  z: number;
  /** Already-Chinese phrase from the sim, e.g. `正在砍樹`. */
  act: string;
  /** Non-empty only while the actor is speaking; the line goes in a bubble. */
  say: string;
  sleeping: boolean;
  sick: boolean;
  /** Chinese item names currently in hand, e.g. `["原木", "斧頭"]`. */
  held: string[];
}

export interface Tribe {
  camp: number;
  pop: number;
  rice: number;
  tuber: number;
  fish: number;
  meat: number;
  wild: number;
}

export interface SimEvent {
  /** Sim clock in hours. */
  t: number;
  kind: string;
  person: number;
  detail: string;
}

/** `GET /api/state` and every `WS /ws` frame. */
export interface ViewState {
  /** Sim clock in whole hours (events use the same unit). */
  clock_h: number;
  /** Sim clock in minutes — the authoritative, minute-resolution clock. */
  clock_min: number;
  year: number;
  doy: number;
  rain_mm: number;
  temp_c: number;
  wind_ms: number;
  typhoon: boolean;
  /** [cellIndex, depth_m]; cellIndex = y*n + x. */
  water: [number, number][];
  /** Legacy tribe population. Always empty in the object-level world. */
  people: Person[];
  actors: Actor[];
  /** `[x, z, 中文名, itemId]` — items lying on the ground. */
  ground_items: [number, number, string, number][];
  /** `[x, z, lit, fireId]`. */
  fires: [number, number, boolean, number][];
  /**
   * `[treeId, standing, chop]` for every tree that is either felled or part-way
   * chopped (`chop` runs 0..1). Sparse: a tree absent from this list is an
   * untouched, standing tree.
   */
  tree_updates: [number, boolean, number][];
  /** `[clock_min, speaker, line]`, newest first, last ~12 lines. */
  speech_tail: [number, string, string][];
  /** Cell indices. */
  deer: number[];
  tribes: Tribe[];
  /** [cellIndex, state]; state 0 fallow, 1 tilling, 2 tilled, 3 planted, 4 ready. */
  fields: [number, number][];
  grass_t: number;
  /** One sample per sim-year. */
  pop_curve: number[];
  deer_curve: number[];
  events_tail: SimEvent[];
  paused: boolean;
  /** Playback speed: sim minutes per real second. */
  mins_per_sec: number;
}

/** Connection health shown in the sidebar header. */
export type ConnStatus = 'connecting' | 'ws' | 'poll' | 'down';
