<script lang="ts">
  import { fmtKg, tribeName } from '../lib/labels';
  import { hex, TRIBE_COLORS } from '../scene/colors';
  import { appState } from '../state.svelte';

  const tribes = $derived(appState.view?.tribes ?? []);
</script>

<!-- The object-level world has no tribes at all, so an empty list is the normal
     case now rather than a loading state: hide the card instead of parking a
     "no data" message in the sidebar forever. -->
{#if tribes.length > 0}
  <section class="card">
    <h2>四族狀態</h2>
    <div class="tribe-grid">
      {#each tribes as t, i (i)}
        <div class="tribe" style="border-left-color: {hex(TRIBE_COLORS[i] ?? 0x888888)}">
          <header>
            <span class="name" style="color: {hex(TRIBE_COLORS[i] ?? 0x888888)}"
              >{tribeName(i)}</span
            >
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
  </section>
{/if}
