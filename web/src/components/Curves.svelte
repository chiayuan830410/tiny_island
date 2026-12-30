<script lang="ts">
  import { appState } from '../state.svelte';

  const POP_COLOR = '#35a7ff';
  const DEER_COLOR = '#c08a3e';

  let canvas: HTMLCanvasElement;

  const pop = $derived(appState.view?.pop_curve ?? []);
  const deer = $derived(appState.view?.deer_curve ?? []);
  const popMax = $derived(pop.length ? Math.max(...pop) : 0);
  const deerMax = $derived(deer.length ? Math.max(...deer) : 0);
  /** Chrome colours come from the active skin. */
  const antique = $derived(appState.style === 'antique');

  function line(
    ctx: CanvasRenderingContext2D,
    data: number[],
    max: number,
    w: number,
    h: number,
    pad: number,
    color: string,
  ): void {
    if (data.length === 0 || max <= 0) return;
    const span = Math.max(1, data.length - 1);
    const sx = (w - pad * 2) / span;
    const sy = (h - pad * 2) / max;
    ctx.beginPath();
    for (let i = 0; i < data.length; i++) {
      const x = pad + i * sx;
      const y = h - pad - (data[i] ?? 0) * sy;
      if (i === 0) ctx.moveTo(x, y);
      else ctx.lineTo(x, y);
    }
    // A single sample is a dot, not a line.
    if (data.length === 1) {
      ctx.lineTo(pad + 2, h - pad - (data[0] ?? 0) * sy);
    }
    ctx.strokeStyle = color;
    ctx.lineWidth = 1.5;
    ctx.lineJoin = 'round';
    ctx.stroke();
  }

  $effect(() => {
    // Read the reactive inputs so the effect re-runs when any of them change.
    const p = pop;
    const d = deer;
    const pm = popMax;
    const dm = deerMax;
    const old = antique;
    if (!canvas) return;

    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const cssW = canvas.clientWidth || 300;
    const cssH = canvas.clientHeight || 120;
    canvas.width = Math.round(cssW * dpr);
    canvas.height = Math.round(cssH * dpr);
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, cssW, cssH);

    const pad = 6;
    ctx.fillStyle = old ? 'rgba(120, 95, 60, 0.10)' : 'rgba(255, 255, 255, 0.04)';
    ctx.fillRect(0, 0, cssW, cssH);

    // Baseline and a mid gridline; both curves share the x axis (one point per
    // sim-year) but keep independent y scales, which the legend spells out.
    ctx.strokeStyle = old ? 'rgba(120, 95, 60, 0.35)' : 'rgba(255, 255, 255, 0.14)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(pad, cssH - pad);
    ctx.lineTo(cssW - pad, cssH - pad);
    ctx.moveTo(pad, cssH / 2);
    ctx.lineTo(cssW - pad, cssH / 2);
    ctx.stroke();

    line(ctx, p, pm, cssW, cssH, pad, POP_COLOR);
    line(ctx, d, dm, cssW, cssH, pad, DEER_COLOR);

    if (p.length === 0 && d.length === 0) {
      ctx.fillStyle = old ? 'rgba(122, 100, 66, 0.9)' : 'rgba(138, 160, 189, 0.9)';
      ctx.font = '12px sans-serif';
      ctx.fillText('尚無年度資料（每模擬年一點）', pad + 4, cssH / 2);
    }
  });
</script>

<section class="card">
  <h2>人口與鹿群（每年一點）</h2>
  <canvas class="chart" bind:this={canvas}></canvas>
  <div class="legend">
    <span><i style="background: {POP_COLOR}"></i>人口 · 峰值 {popMax}</span>
    <span><i style="background: {DEER_COLOR}"></i>鹿群 · 峰值 {deerMax}</span>
  </div>
</section>
