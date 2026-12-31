<script lang="ts">
  import { FIELD_STATE_LABELS } from '../lib/labels';
  import {
    actorColor,
    BAMBOO_COLOR,
    CROWN_COLORS,
    DEER_COLOR,
    FIELD_COLORS,
    FIRE_LIT,
    FIRE_OUT,
    hex,
    TRUNK_COLOR,
    WATER_COLOR,
  } from '../scene/colors';
  import { appState } from '../state.svelte';

  const actors = $derived(appState.view?.actors ?? []);
  const tribes = $derived(appState.view?.tribes ?? []);
</script>

<section class="card">
  <h2>圖例</h2>
  {#if actors.length > 0}
    <div class="legend-swatches" style="margin-bottom: 0.3rem;">
      {#each actors as a (a.id)}
        <span><i class="sq" style="background: {hex(actorColor(a.id))}"></i>{a.name}</span>
      {/each}
    </div>
  {/if}
  <div class="legend-swatches" style="margin-bottom: 0.3rem;">
    <span><i class="sq" style="background: {hex(CROWN_COLORS[0] ?? 0)}"></i>硬木</span>
    <span><i class="sq" style="background: {hex(CROWN_COLORS[1] ?? 0)}"></i>果樹</span>
    <span><i class="sq" style="background: {hex(BAMBOO_COLOR)}"></i>竹</span>
    <span><i class="sq" style="background: {hex(TRUNK_COLOR)}"></i>樹幹／樹樁</span>
  </div>
  <div class="legend-swatches" style="margin-bottom: 0.3rem;">
    <span><i class="sq" style="background: {hex(FIRE_LIT)}"></i>燒著的火</span>
    <span><i class="sq" style="background: {hex(FIRE_OUT)}"></i>熄掉的火</span>
    <span><i class="sq" style="background: {hex(WATER_COLOR)}"></i>溪湖</span>
    <span><i class="sq" style="background: #ffffff"></i>生病（頭頂白塊）</span>
    <span><i class="sq" style="background: #ffe14d"></i>選取中（頭頂黃塊）</span>
  </div>
  {#if tribes.length > 0}
    <div class="legend-swatches" style="margin-bottom: 0.3rem;">
      <span><i class="sq" style="background: {hex(DEER_COLOR)}"></i>鹿（棕方塊）</span>
    </div>
    <div class="legend-swatches">
      <span class="muted">田：</span>
      {#each FIELD_COLORS as c, i (i)}
        <span><i class="sq" style="background: {hex(c)}"></i>{FIELD_STATE_LABELS[i]}</span>
      {/each}
    </div>
  {/if}
</section>
