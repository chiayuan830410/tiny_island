import type { ConnStatus, Meta, Person, StyleName, ViewState } from './types';

/**
 * Single source of truth for the page. Runes make the sidebar components
 * reactive without any store plumbing; the Pixi renderer is driven imperatively
 * from one effect in MapView.
 */
class AppState {
  // Raw, not proxied: meta carries two 90k-element arrays and every ViewState
  // carries thousands of water cells. Deep reactivity would proxy each element
  // on read and tank the render loop; both are replaced wholesale anyway.
  meta = $state.raw<Meta | null>(null);
  view = $state.raw<ViewState | null>(null);
  status = $state<ConnStatus>('connecting');
  style = $state<StyleName>('pixel');
  selectedId = $state<number | null>(null);
  /** Fatal load error (meta unavailable); connection hiccups use `status`. */
  error = $state<string | null>(null);

  get selected(): Person | null {
    const id = this.selectedId;
    if (id === null) return null;
    return this.view?.people.find((p) => p.id === id) ?? null;
  }

  select(id: number | null): void {
    this.selectedId = id;
  }

  setStyle(s: StyleName): void {
    this.style = s;
  }
}

export const appState = new AppState();
