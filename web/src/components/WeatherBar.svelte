<script lang="ts">
  import { clockMinLabel } from '../lib/labels';
  import { appState } from '../state.svelte';

  const v = $derived(appState.view);
</script>

<section class="card">
  <h2>時間與天氣</h2>
  {#if v}
    <div class="row" style="justify-content: space-between; margin-bottom: 0.35rem;">
      <strong class="num">{clockMinLabel(v.clock_min)}</strong>
      {#if v.typhoon}
        <span class="typhoon">🌀 颱風警報</span>
      {/if}
    </div>
    <dl class="kv">
      <dt>雨量</dt>
      <dd>{v.rain_mm.toFixed(1)} mm</dd>
      <dt>氣溫</dt>
      <dd>{v.temp_c.toFixed(1)} °C</dd>
      <dt>風速</dt>
      <dd>{v.wind_ms.toFixed(1)} m/s</dd>
      <dt>草料總量</dt>
      <dd>{v.grass_t.toFixed(1)} t</dd>
      <dt>總人口</dt>
      <dd>{v.people.length}</dd>
      <dt>鹿群</dt>
      <dd>{v.deer.length}</dd>
    </dl>
  {:else}
    <div class="muted">等待第一筆觀測資料…</div>
  {/if}
</section>
