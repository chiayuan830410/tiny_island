<script lang="ts">
  import { fmtKg, tribeName } from '../lib/labels';
  import { hex, PALETTES } from '../render/palette';
  import { appState } from '../state.svelte';

  const tribes = $derived(appState.view?.tribes ?? []);
  const pal = $derived(PALETTES[appState.style]);
</script>

<section class="card">
  <h2>四族狀態</h2>
  {#if tribes.length === 0}
    <div class="muted">尚無部族資料</div>
  {:else}
    <div class="tribe-grid">
      {#each tribes as t, i (i)}
        <div class="tribe" style="border-left-color: {hex(pal.tribe[i] ?? 0x888888)}">
          <header>
            <span class="name" style="color: {hex(pal.tribe[i] ?? 0x888888)}">{tribeName(i)}</span>
            <span class="pop">{t.pop} 人</span>
          </header>
          <div class="stores">
            <span>米</span><span>{fmtKg(t.rice)}</span>
            <span>薯</span><span>{fmtKg(t.tuber)}</span>
            <span>魚</span><span>{fmtKg(t.fish)}</span>
            <span>肉</span><span>{fmtKg(t.meat)}</span>
            <span>野採</span><span>{fmtKg(t.wild)}</span>
          </div>
        </div>
      {/each}
    </div>
  {/if}
</section>
