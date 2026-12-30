<script lang="ts">
  import { FIELD_STATE_LABELS, tribeName } from '../lib/labels';
  import { DEER_COLOR, FIELD_COLORS, hex, TRIBE_COLORS, WATER_COLOR } from '../scene/colors';
</script>

<section class="card">
  <h2>圖例</h2>
  <div class="legend-swatches" style="margin-bottom: 0.3rem;">
    {#each TRIBE_COLORS as c, i (i)}
      <span><i class="sq" style="background: {hex(c)}"></i>{tribeName(i)}小人</span>
    {/each}
  </div>
  <div class="legend-swatches" style="margin-bottom: 0.3rem;">
    <span><i class="sq" style="background: {hex(DEER_COLOR)}"></i>鹿（棕方塊）</span>
    <span><i class="sq" style="background: {hex(WATER_COLOR)}"></i>溪湖（亮藍扁塊）</span>
    <span><i class="sq" style="background: #ffffff"></i>生病（頭頂白塊）</span>
    <span><i class="sq" style="background: #ffe14d"></i>選取中（頭頂黃塊）</span>
  </div>
  <div class="legend-swatches">
    <span class="muted">田：</span>
    {#each FIELD_COLORS as c, i (i)}
      <span><i class="sq" style="background: {hex(c)}"></i>{FIELD_STATE_LABELS[i]}</span>
    {/each}
  </div>
</section>
