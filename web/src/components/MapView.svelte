<script lang="ts">
  import { onMount } from 'svelte';
  import { MapRenderer } from '../render/renderer';
  import { appState } from '../state.svelte';
  import type { Meta, Person } from '../types';

  const { meta }: { meta: Meta } = $props();

  let host: HTMLDivElement;
  // Deliberately not $state: a Pixi application must never be wrapped in a
  // reactive proxy. `ready` is the reactive signal that it exists.
  let renderer: MapRenderer | null = null;
  let ready = $state(false);

  onMount(() => {
    let alive = true;
    const r = new MapRenderer({
      meta,
      style: appState.style,
      onPick: (p: Person | null) => appState.select(p ? p.id : null),
    });
    void r.init(host).then(() => {
      if (!alive) return;
      renderer = r;
      ready = true;
      const v = appState.view;
      if (v) r.setState(v);
      r.setSelected(appState.selectedId);
    });
    return () => {
      alive = false;
      ready = false;
      renderer = null;
      r.destroy();
    };
  });

  $effect(() => {
    const v = appState.view;
    if (ready && renderer && v) renderer.setState(v);
  });

  $effect(() => {
    const s = appState.style;
    if (ready && renderer) renderer.setStyle(s);
  });

  $effect(() => {
    const id = appState.selectedId;
    if (ready && renderer) renderer.setSelected(id);
  });
</script>

<div class="map-host" bind:this={host}></div>

<div class="map-overlay">
  <button onclick={() => renderer?.zoomBy(1.4)} title="放大">＋</button>
  <button onclick={() => renderer?.zoomBy(1 / 1.4)} title="縮小">－</button>
  <button onclick={() => renderer?.fit()} title="回到全島">全島</button>
</div>
<div class="map-hint">滾輪縮放 · 拖曳平移 · 點人看資料</div>
