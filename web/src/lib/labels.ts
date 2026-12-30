/** Traditional-Chinese labels for the English enum strings the sim emits. */

export const HOURS_PER_DAY = 24;
export const YEAR_DAYS = 365;
export const HOURS_PER_YEAR = HOURS_PER_DAY * YEAR_DAYS;
export const MINS_PER_HOUR = 60;
export const MINS_PER_DAY = HOURS_PER_DAY * MINS_PER_HOUR;
export const MINS_PER_YEAR = HOURS_PER_YEAR * MINS_PER_HOUR;

export const TRIBE_NAMES = ['北族', '東族', '南族', '西族'] as const;
export const TRIBE_INITIALS = ['N', 'E', 'S', 'W'] as const;

export function tribeName(i: number): string {
  return TRIBE_NAMES[i] ?? `第 ${i + 1} 族`;
}

const GOAL_LABELS: Record<string, string> = {
  Idle: '閒著',
  Sleep: '睡覺',
  Drink: '喝水',
  Meal: '進食',
  Till: '翻土',
  Plant: '播種',
  Harvest: '收割',
  Forage: '採集',
  Fish: '捕魚',
  Hunt: '狩獵',
};

/** `Till(1234)` -> `翻土`, `Idle` -> `閒著`. */
export function goalLabel(goal: string): string {
  const head = goal.split('(')[0] ?? goal;
  return GOAL_LABELS[head] ?? head;
}

const CAUSE_LABELS: Record<string, string> = {
  dehydration: '脫水',
  starvation: '飢餓',
  'blood loss': '失血',
  infection: '感染',
  'infant infection': '幼兒感染',
  'infection in old age': '老年感染',
  'old age': '壽終',
};

/** Death detail arrives as `"<cause> (34y)"`; translate the cause, keep the age. */
export function eventDetail(kind: string, detail: string): string {
  if (kind === 'birth') {
    const m = /tribe (\d+)/.exec(detail);
    return m ? `${tribeName(Number(m[1]))}新生兒` : '新生兒';
  }
  const m = /^(.*?)\s*\((\d+)y\)$/.exec(detail);
  if (!m) return CAUSE_LABELS[detail] ?? detail;
  const cause = CAUSE_LABELS[m[1]!] ?? m[1]!;
  return `${cause} · ${m[2]} 歲`;
}

export const EVENT_KIND_LABELS: Record<string, string> = {
  death: '死亡',
  birth: '出生',
};

export const FIELD_STATE_LABELS = ['休耕', '翻土中', '已翻土', '已種', '可收'] as const;

/** Sim clock hours -> `第 3 年 第 128 天`. */
export function clockLabel(hours: number): string {
  const year = Math.floor(hours / HOURS_PER_YEAR);
  const doy = Math.floor((hours % HOURS_PER_YEAR) / HOURS_PER_DAY);
  return `第 ${year} 年 第 ${doy + 1} 天`;
}

const pad2 = (n: number): string => String(n).padStart(2, '0');

/** `HH:MM` for a time-of-day given in minutes (0..1439) or hours. */
export function hhmm(minOfDay: number): string {
  const m = ((Math.floor(minOfDay) % MINS_PER_DAY) + MINS_PER_DAY) % MINS_PER_DAY;
  return `${pad2(Math.floor(m / MINS_PER_HOUR))}:${pad2(m % MINS_PER_HOUR)}`;
}

/** Whole-hour label for the `today` timeline: `6` -> `06:00`. */
export function hourLabel(hour: number): string {
  return hhmm(Math.floor(hour) * MINS_PER_HOUR);
}

/** Sim clock minutes -> `第 3 年 第 128 天 06:45`. */
export function clockMinLabel(mins: number): string {
  const t = Math.max(0, Math.floor(mins));
  const year = Math.floor(t / MINS_PER_YEAR);
  const rest = t % MINS_PER_YEAR;
  const doy = Math.floor(rest / MINS_PER_DAY);
  return `第 ${year} 年 第 ${doy + 1} 天 ${hhmm(rest)}`;
}

export function fmtKg(kg: number): string {
  if (kg >= 10000) return `${(kg / 1000).toFixed(1)} t`;
  if (kg >= 100) return kg.toFixed(0);
  return kg.toFixed(1);
}
