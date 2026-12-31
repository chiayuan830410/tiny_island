<script lang="ts">
  import { actorColor, hex } from '../scene/colors';
  import { appState } from '../state.svelte';

  const a = $derived(appState.selected);
  const gone = $derived(appState.selectedId !== null && a === null);
  const held = $derived(a?.held ?? []);
</script>

<section class="card">
  <div class="row" style="justify-content: space-between; align-items: baseline;">
    <h2 style="margin: 0 0 0.45rem;">人物資訊</h2>
    {#if appState.selectedId !== null}
      <button
        style="padding: 0.1rem 0.4rem; font-size: 0.75rem;"
        onclick={() => appState.select(null)}>取消選取</button
      >
    {/if}
  </div>

  {#if a}
    <div class="row" style="margin-bottom: 0.4rem;">
      <span class="person-dot" style="background: {hex(actorColor(a.id))}"></span>
      <strong>{a.name}</strong>
      <span class="muted">#{a.id}</span>
      {#if a.sick}<span class="badge err">生病</span>{/if}
      {#if a.sleeping}<span class="badge">睡著</span>{/if}
    </div>
    <dl class="kv">
      <dt>目前行動</dt>
      <dd>{a.act}</dd>
      <dt>位置</dt>
      <dd>({a.x.toFixed(1)}, {a.z.toFixed(1)})</dd>
      <dt>健康</dt>
      <dd>{a.sick ? '生病' : '正常'}</dd>
    </dl>
    {#if a.say}
      <div class="said">「{a.say}」</div>
    {/if}
    <div style="margin-top: 0.5rem;">
      <div class="muted" style="font-size: 0.75rem; margin-bottom: 0.2rem;">手上物品</div>
      {#if held.length === 0}
        <div class="muted" style="font-size: 0.78rem;">兩手空空</div>
      {:else}
        <div class="held">
          {#each held as item, i (i)}
            <span>{item}</span>
          {/each}
        </div>
      {/if}
    </div>
    <!-- The object-level sim publishes no per-day activity log for actors yet,
         so the old 今日行程 timeline has nothing to show; it stays a dash rather
         than quietly vanishing, so it is obvious the data is missing, not empty. -->
    <div style="margin-top: 0.5rem;">
      <div class="muted" style="font-size: 0.75rem;">今日行程</div>
      <div class="muted" style="font-size: 0.78rem;">——</div>
    </div>
  {:else if gone}
    <div class="muted">#{appState.selectedId} 已不在觀測資料中</div>
  {:else}
    <div class="muted">在地圖上點一個角色來查看</div>
  {/if}
</section>
