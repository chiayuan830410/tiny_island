import type { Meta, ViewState } from '../types';

/** The sim only publishes a real state once it has stepped a day. */
export function isViewState(v: unknown): v is ViewState {
  return (
    typeof v === 'object' &&
    v !== null &&
    typeof (v as ViewState).clock_h === 'number' &&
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

export async function fetchState(): Promise<ViewState | null> {
  const r = await fetch('/api/state');
  if (!r.ok) throw new Error(`/api/state ${r.status}`);
  const v: unknown = await r.json();
  return isViewState(v) ? v : null;
}

/** Playback control. The server clamps hps itself; we clamp to the UI range. */
export async function sendControl(opts: { pause?: boolean; hps?: number }): Promise<void> {
  const q = new URLSearchParams();
  if (opts.pause !== undefined) q.set('pause', opts.pause ? '1' : '0');
  if (opts.hps !== undefined) q.set('hps', String(Math.round(opts.hps)));
  if ([...q].length === 0) return;
  await fetch(`/api/control?${q.toString()}`);
}

export const HPS_MIN = 24;
export const HPS_MAX = 100000;
const LOG_MIN = Math.log(HPS_MIN);
const LOG_SPAN = Math.log(HPS_MAX) - LOG_MIN;

/** Slider position 0..1 <-> hours-per-second on a log scale. */
export function sliderToHps(t: number): number {
  return Math.round(Math.exp(LOG_MIN + LOG_SPAN * Math.min(1, Math.max(0, t))));
}

export function hpsToSlider(hps: number): number {
  const clamped = Math.min(HPS_MAX, Math.max(HPS_MIN, hps));
  return (Math.log(clamped) - LOG_MIN) / LOG_SPAN;
}

/** hps -> human-friendly "每秒 N 模擬日". */
export function hpsLabel(hps: number): string {
  const days = hps / 24;
  if (days >= 365) return `每秒 ${(days / 365).toFixed(days / 365 >= 10 ? 0 : 1)} 模擬年`;
  if (days >= 1) return `每秒 ${days.toFixed(days >= 10 ? 0 : 1)} 模擬日`;
  return `每秒 ${hps.toFixed(1)} 模擬時`;
}
