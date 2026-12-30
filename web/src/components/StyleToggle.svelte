<script lang="ts">
  import { PALETTES, STYLE_ORDER } from '../render/palette';
  import { appState } from '../state.svelte';
</script>

<div class="row" role="group" aria-label="畫風">
  {#each STYLE_ORDER as name (name)}
    <button
      class={{ active: appState.style === name }}
      onclick={() => appState.setStyle(name)}
      aria-pressed={appState.style === name}
    >
      {PALETTES[name].label}
    </button>
  {/each}
</div>
