<script lang="ts">
  import { onMount } from 'svelte';
  import { IslandScene, type ViewMode } from '../scene/island';
  import { appState } from '../state.svelte';
  import type { Meta, Person } from '../types';

  const { meta }: { meta: Meta } = $props();

  let host: HTMLDivElement;
  // Deliberately not $state: a Three.js scene must never be wrapped in a
  // reactive proxy. `ready` is the reactive signal that it exists.
  let scene: IslandScene | null = null;
  let ready = $state(false);
  let mode = $state<ViewMode>('orbit');

  onMount(() => {
    const s = new IslandScene({
      meta,
      onPick: (p: Person | null) => appState.select(p ? p.id : null),
      onMode: (m: ViewMode) => {
        mode = m;
      },
    });
    s.mount(host);
    scene = s;
    ready = true;
    const v = appState.view;
    if (v) s.setState(v);
    s.setSelected(appState.selectedId);

    return () => {
      ready = false;
      scene = null;
      s.dispose();
    };
  });

  $effect(() => {
    const v = appState.view;
    if (ready && scene && v) scene.setState(v);
  });

  $effect(() => {
    const id = appState.selectedId;
    if (ready && scene) scene.setSelected(id);
  });
</script>

<div class="map-host" bind:this={host}></div>

{#if mode === 'fly'}
  <div class="crosshair">＋</div>
{/if}

<div class="map-overlay">
  {#if mode === 'orbit'}
    <button onclick={() => scene?.zoomBy(1.4)} title="拉近">＋</button>
    <button onclick={() => scene?.zoomBy(1 / 1.4)} title="拉遠">－</button>
    <button onclick={() => scene?.resetView()} title="回到全島視角">全島</button>
    <button onclick={() => scene?.enterFly()} title="走進島裡（Esc 離開）">第一人稱</button>
  {/if}
</div>
<div class="map-hint">
  {#if mode === 'fly'}
    WASD 移動 · Space 上升 · Shift 下降 · 滑鼠環顧 · 左鍵對準星點人 · Esc 離開
  {:else}
    左鍵拖曳旋轉 · 滾輪縮放 · 右鍵平移 · 雙擊地面聚焦 · 點小人看資料 · 「第一人稱」走進島裡
  {/if}
</div>
