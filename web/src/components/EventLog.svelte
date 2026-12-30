<script lang="ts">
  import { clockLabel, EVENT_KIND_LABELS, eventDetail } from '../lib/labels';
  import { appState } from '../state.svelte';

  // The server already sends newest-first, but it costs nothing to be sure.
  const events = $derived([...(appState.view?.events_tail ?? [])].sort((a, b) => b.t - a.t));
</script>

<section class="card">
  <h2>大事記</h2>
  {#if events.length === 0}
    <div class="muted">目前風平浪靜</div>
  {:else}
    <ul class="events">
      {#each events as e (e.kind + ':' + e.person + ':' + e.t)}
        <li class={e.kind}>
          <span class="when">{clockLabel(e.t)}</span>
          <span class="what">
            #{e.person}
            {EVENT_KIND_LABELS[e.kind] ?? e.kind} · {eventDetail(e.kind, e.detail)}
          </span>
        </li>
      {/each}
    </ul>
  {/if}
</section>
