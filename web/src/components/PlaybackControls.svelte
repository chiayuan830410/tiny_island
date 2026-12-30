<script lang="ts">
  import { HPS_MAX, HPS_MIN, hpsLabel, hpsToSlider, sendControl, sliderToHps } from '../lib/api';
  import { appState } from '../state.svelte';

  const STEPS = 1000;
  const DEBOUNCE_MS = 90;

  const v = $derived(appState.view);
  const paused = $derived(v?.paused ?? false);

  let dragging = $state(false);
  let pos = $state(hpsToSlider(2400));
  let timer: ReturnType<typeof setTimeout> | null = null;

  // Follow the server's speed except while the user is holding the slider.
  $effect(() => {
    const hps = appState.view?.hours_per_sec;
    if (!dragging && typeof hps === 'number') pos = hpsToSlider(hps);
  });

  const hps = $derived(sliderToHps(pos));

  function push(next: number): void {
    if (timer !== null) clearTimeout(timer);
    timer = setTimeout(() => {
      timer = null;
      void sendControl({ hps: next });
    }, DEBOUNCE_MS);
  }

  function onInput(ev: Event): void {
    const el = ev.currentTarget as HTMLInputElement;
    dragging = true;
    pos = Number(el.value) / STEPS;
    push(sliderToHps(pos));
  }

  function onCommit(): void {
    dragging = false;
  }
</script>

<section class="card">
  <h2>播放控制</h2>
  <div class="row" style="margin-bottom: 0.45rem;">
    <button class={{ active: paused }} onclick={() => void sendControl({ pause: !paused })}>
      {paused ? '▶ 繼續' : '⏸ 暫停'}
    </button>
    <span class="muted num">{hpsLabel(hps)}</span>
  </div>
  <input
    type="range"
    min="0"
    max={STEPS}
    step="1"
    value={Math.round(pos * STEPS)}
    oninput={onInput}
    onchange={onCommit}
    onpointerup={onCommit}
    aria-label="模擬速度"
  />
  <div class="row" style="justify-content: space-between;">
    <span class="muted" style="font-size: 0.72rem;">{HPS_MIN} 時/秒</span>
    <span class="muted num" style="font-size: 0.72rem;">hps = {hps}</span>
    <span class="muted" style="font-size: 0.72rem;">{HPS_MAX} 時/秒</span>
  </div>
</section>
