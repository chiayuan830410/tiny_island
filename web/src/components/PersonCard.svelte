<script lang="ts">
  import { goalLabel, tribeName } from '../lib/labels';
  import { hex, PALETTES } from '../render/palette';
  import { appState } from '../state.svelte';

  const p = $derived(appState.selected);
  const pal = $derived(PALETTES[appState.style]);
  const gone = $derived(appState.selectedId !== null && p === null);

  const pct = (v: number): string => `${Math.round(Math.min(1, Math.max(0, v)) * 100)}%`;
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

  {#if p}
    <div class="row" style="margin-bottom: 0.4rem;">
      <span class="person-dot" style="background: {hex(pal.tribe[p.tribe] ?? 0x888888)}"></span>
      <strong>#{p.id}</strong>
      <span class="muted">{tribeName(p.tribe)}</span>
      {#if p.sick}<span class="badge err">生病</span>{/if}
    </div>
    <dl class="kv">
      <dt>年齡</dt>
      <dd>{p.age.toFixed(1)} 歲</dd>
      <dt>性別</dt>
      <dd>{p.female ? '女' : '男'}</dd>
      <dt>目前行動</dt>
      <dd>{goalLabel(p.goal)}</dd>
      <dt>位置</dt>
      <dd>({p.x}, {p.y})</dd>
      <dt>健康</dt>
      <dd>{p.sick ? '生病' : '正常'}</dd>
    </dl>
    <div style="margin-top: 0.4rem;">
      <div class="row" style="justify-content: space-between; font-size: 0.75rem;">
        <span class="muted">口渴</span><span class="num">{pct(p.thirst)}</span>
      </div>
      <div class="meter thirst"><span style="width: {pct(p.thirst)}"></span></div>
      <div
        class="row"
        style="justify-content: space-between; font-size: 0.75rem; margin-top: 0.25rem;"
      >
        <span class="muted">飢餓</span><span class="num">{pct(p.hunger)}</span>
      </div>
      <div class="meter hunger"><span style="width: {pct(p.hunger)}"></span></div>
    </div>
  {:else if gone}
    <div class="muted">#{appState.selectedId} 已不在觀測資料中（可能已死亡）</div>
  {:else}
    <div class="muted">在地圖上點一個人來查看</div>
  {/if}
</section>
