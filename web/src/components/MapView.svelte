<script lang="ts">
  import { onMount } from 'svelte';
  import { IslandScene, type ViewMode } from '../scene/island';
  import { appState } from '../state.svelte';
  import type { Actor, Meta } from '../types';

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
      onPick: (a: Actor | null) => appState.select(a ? a.id : null),
      onMode: (m: ViewMode) => {
        mode = m;
      },
    });
    s.mount(host);
    scene = s;
    ready = true;
    const trees = appState.trees;
    if (trees) s.setTrees(trees);
    const v = appState.view;
    if (v) s.setState(v);
    s.setSelected(appState.selectedId);

    return () => {
      ready = false;
      scene = null;
      s.dispose();
    };
  });

  // The forest lands once, on its own endpoint, and may beat or trail the mount.
  $effect(() => {
    const trees = appState.trees;
    if (ready && scene && trees) scene.setTrees(trees);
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
    <button onclick={() => scene?.focusActors()} title="鏡頭對準兩位角色">找人</button>
    <button onclick={() => scene?.resetView()} title="回到全島視角">全島</button>
    <button onclick={() => scene?.enterFly()} title="走進島裡（Esc 離開）">第一人稱</button>
  {/if}
</div>
<div class="map-hint">
  {#if mode === 'fly'}
    WASD 移動 · Space 上升 · Shift 下降 · 滑鼠環顧 · 左鍵對準星點人 · Esc 離開
  {:else}
    左鍵拖曳旋轉 · 滾輪縮放 · 右鍵平移 · 雙擊地面聚焦 · 點角色看資料 · 指向地上物看名稱
  {/if}
</div>
