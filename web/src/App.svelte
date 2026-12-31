<script lang="ts">
  import { onMount } from 'svelte';
  import MapView from './components/MapView.svelte';
  import Sidebar from './components/Sidebar.svelte';
  import { fetchMeta, fetchTrees } from './lib/api';
  import { Connection } from './lib/connection';
  import { appState } from './state.svelte';
  import type { ConnStatus, ViewState } from './types';

  const STATUS_TEXT: Record<ConnStatus, string> = {
    connecting: '連線中',
    ws: '即時連線',
    poll: '輪詢模式',
    down: '離線',
  };
  const STATUS_CLASS: Record<ConnStatus, string> = {
    connecting: 'warn',
    ws: 'live',
    poll: 'warn',
    down: 'err',
  };

  onMount(() => {
    let stopped = false;
    const conn = new Connection({
      onState: (v: ViewState) => {
        appState.view = v;
      },
      onStatus: (s: ConnStatus) => {
        appState.status = s;
      },
    });

    // The island never changes, but the server may not be up yet when the page
    // loads, so keep asking until /api/meta answers. The forest is fetched
    // alongside it but is not a blocker: a tree list that fails to arrive costs
    // the trees, not the map.
    const bootstrap = async (): Promise<void> => {
      while (!stopped) {
        try {
          appState.meta = await fetchMeta();
          appState.error = null;
          conn.start();
          void fetchTrees().then(
            (t) => {
              if (!stopped) appState.trees = t;
            },
            () => {
              /* no forest is a cosmetic loss; the island still runs */
            },
          );
          return;
        } catch (e) {
          appState.error = e instanceof Error ? e.message : String(e);
          appState.status = 'down';
          await new Promise((r) => setTimeout(r, 3000));
        }
      }
    };
    void bootstrap();

    return () => {
      stopped = true;
      conn.stop();
    };
  });

  const meta = $derived(appState.meta);
  const status = $derived(appState.status);
</script>

<div class="shell">
  <header class="topbar">
    <h1>小島觀測站</h1>
    <span class="spacer"></span>
    <span class="badge {STATUS_CLASS[status]}">{STATUS_TEXT[status]}</span>
  </header>

  <div class="map-area">
    {#if meta}
      <MapView {meta} />
    {:else}
      <div class="loading">
        <div>正在載入島嶼資料…</div>
        {#if appState.error}
          <div class="muted">{appState.error}</div>
        {/if}
      </div>
    {/if}
  </div>

  <Sidebar />
</div>
