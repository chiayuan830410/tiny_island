import type { ConnStatus, Meta, Person, ViewState } from './types';

/**
 * Single source of truth for the page. Runes make the sidebar components
 * reactive without any store plumbing; the Three.js scene is driven
 * imperatively from a couple of effects in MapView.
 */
class AppState {
  // Raw, not proxied: meta carries two 90k-element arrays and every ViewState
  // carries thousands of water cells. Deep reactivity would proxy each element
  // on read and tank the render loop; both are replaced wholesale anyway.
  meta = $state.raw<Meta | null>(null);
  view = $state.raw<ViewState | null>(null);
  status = $state<ConnStatus>('connecting');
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
}

export const appState = new AppState();
