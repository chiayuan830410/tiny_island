<script lang="ts">
  import { hhmm } from '../lib/labels';
  import { appState } from '../state.svelte';

  // The server already sends newest first (it reverses the sim's speech log),
  // and the lines are Chinese as written — nothing here translates anything.
  const lines = $derived(appState.view?.speech_tail ?? []);
</script>

<section class="card">
  <h2>對話</h2>
  {#if lines.length === 0}
    <div class="muted">還沒有人開口</div>
  {:else}
    <ul class="speech">
      {#each lines as [min, who, text], i (`${min}:${who}:${i}`)}
        <li>
          <span class="when">{hhmm(min)}</span>
          <span class="who">{who}</span>
          <span class="what">{text}</span>
        </li>
      {/each}
    </ul>
  {/if}
</section>
