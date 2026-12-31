import type { Meta, TreeStatic, ViewState } from '../types';

/** The sim only publishes a real state once it has stepped a day. */
export function isViewState(v: unknown): v is ViewState {
  return (
    typeof v === 'object' &&
    v !== null &&
    typeof (v as ViewState).clock_min === 'number' &&
    Array.isArray((v as ViewState).people)
  );
}

export async function fetchMeta(): Promise<Meta> {
  const r = await fetch('/api/meta');
  if (!r.ok) throw new Error(`/api/meta ${r.status}`);
  const m = (await r.json()) as Meta;
  if (!m || typeof m.n !== 'number' || !Array.isArray(m.elev)) {
    throw new Error('/api/meta 回傳格式不正確');
  }
  return m;
}

/**
 * The tree list, fetched once. Tens of thousands of entries, so it is parsed
 * straight into the array the scene instances from — no per-tree validation
 * beyond a shape check on the first element.
 */
export async function fetchTrees(): Promise<TreeStatic[]> {
  const r = await fetch('/api/trees');
  if (!r.ok) throw new Error(`/api/trees ${r.status}`);
  const t: unknown = await r.json();
  if (!Array.isArray(t)) throw new Error('/api/trees 回傳格式不正確');
  const first: unknown = t[0];
  if (first !== undefined && typeof (first as TreeStatic).x !== 'number') {
    throw new Error('/api/trees 回傳格式不正確');
  }
  return t as TreeStatic[];
}

export async function fetchState(): Promise<ViewState | null> {
  const r = await fetch('/api/state');
  if (!r.ok) throw new Error(`/api/state ${r.status}`);
  const v: unknown = await r.json();
  return isViewState(v) ? v : null;
}

/** Playback control. The server clamps mps itself; we clamp to the UI range. */
export async function sendControl(opts: { pause?: boolean; mps?: number }): Promise<void> {
  const q = new URLSearchParams();
  if (opts.pause !== undefined) q.set('pause', opts.pause ? '1' : '0');
  if (opts.mps !== undefined) q.set('mps', String(Math.round(opts.mps)));
  if ([...q].length === 0) return;
  await fetch(`/api/control?${q.toString()}`);
}

/** Sim minutes per real second. 1440 = one sim-day per second (the default). */
export const MPS_MIN = 6;
export const MPS_MAX = 100000;
export const MPS_DEFAULT = 1440;
const LOG_MIN = Math.log(MPS_MIN);
const LOG_SPAN = Math.log(MPS_MAX) - LOG_MIN;

/** Slider position 0..1 <-> minutes-per-second on a log scale. */
export function sliderToMps(t: number): number {
  return Math.round(Math.exp(LOG_MIN + LOG_SPAN * Math.min(1, Math.max(0, t))));
}

export function mpsToSlider(mps: number): number {
  const clamped = Math.min(MPS_MAX, Math.max(MPS_MIN, mps));
  return (Math.log(clamped) - LOG_MIN) / LOG_SPAN;
}

/** mps -> human-friendly "每秒 N 模擬日" / 時 / 分. */
export function mpsLabel(mps: number): string {
  if (mps < 60) return `每秒 ${Math.round(mps)} 模擬分`;
  if (mps < 1440) return `每秒 ${(mps / 60).toFixed(1)} 模擬時`;
  return `每秒 ${(mps / 1440).toFixed(1)} 模擬日`;
}
