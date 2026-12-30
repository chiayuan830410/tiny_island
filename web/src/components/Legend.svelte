<script lang="ts">
  import { FIELD_STATE_LABELS, tribeName } from '../lib/labels';
  import { hex, PALETTES, rgbCss } from '../render/palette';
  import { appState } from '../state.svelte';

  const pal = $derived(PALETTES[appState.style]);
</script>

<section class="card">
  <h2>圖例</h2>
  <div class="legend-swatches" style="margin-bottom: 0.3rem;">
    {#each pal.tribe as c, i (i)}
      <span><i style="background: {hex(c)}"></i>{tribeName(i)}</span>
    {/each}
    <span><i style="background: {hex(pal.deer)}"></i>鹿</span>
    <span><i style="background: {rgbCss(pal.water)}" class="sq"></i>地表水</span>
  </div>
  <div class="legend-swatches">
    {#each pal.field as c, i (i)}
      <span><i style="background: {rgbCss(c)}" class="sq"></i>{FIELD_STATE_LABELS[i]}</span>
    {/each}
  </div>
</section>
