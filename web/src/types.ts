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
  people: Person[];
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
