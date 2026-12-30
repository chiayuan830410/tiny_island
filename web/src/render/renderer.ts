import { Application, Container, Graphics, Sprite, Texture } from 'pixi.js';
import type { Meta, Person, StyleName, ViewState } from '../types';
import { buildBaseCanvas, makeCanvas, terrainStats, type TerrainStats } from './basemap';
import { PALETTES, type Palette } from './palette';

/**
 * One renderer, two art styles. The scene graph, the data plumbing and the
 * camera are identical; switching style only swaps the palette, re-bakes the
 * static base texture (cached per style) and re-draws the overlays. Nothing
 * reconnects and no state is lost.
 *
 * World units are cells: the island occupies [0, n) x [0, n), so a cell index
 * maps straight to a world rectangle and hit-testing is plain arithmetic.
 */

const MIN_ZOOM_FACTOR = 0.5;
const MAX_ZOOM = 40;
const DRAG_SLOP_PX = 5;

export interface RendererOptions {
  meta: Meta;
  style: StyleName;
  onPick: (person: Person | null) => void;
}

export class MapRenderer {
  private app = new Application();
  private readonly world = new Container();
  private readonly baseSprite = new Sprite();
  private readonly overlaySprite = new Sprite();
  private readonly dots = new Graphics();
  private readonly marker = new Graphics();

  private readonly meta: Meta;
  private readonly stats: TerrainStats;
  private readonly onPick: (p: Person | null) => void;

  private pal: Palette;
  private styleName: StyleName;
  private readonly baseCache = new Map<StyleName, Texture>();

  private overlayCanvas: HTMLCanvasElement;
  private overlayCtx: CanvasRenderingContext2D;
  private overlayImage: ImageData;
  private overlayTexture: Texture | null = null;

  private state: ViewState | null = null;
  private selectedId: number | null = null;
  private fitScale = 1;
  private detach: Array<() => void> = [];
  private destroyed = false;
  private initialized = false;

  constructor(opts: RendererOptions) {
    this.meta = opts.meta;
    this.stats = terrainStats(opts.meta);
    this.onPick = opts.onPick;
    this.styleName = opts.style;
    this.pal = PALETTES[opts.style];

    const n = opts.meta.n;
    this.overlayCanvas = makeCanvas(n, n);
    const ctx = this.overlayCanvas.getContext('2d');
    if (!ctx) throw new Error('2D canvas 無法建立');
    this.overlayCtx = ctx;
    this.overlayImage = ctx.createImageData(n, n);
  }

  async init(host: HTMLElement): Promise<void> {
    await this.app.init({
      resizeTo: host,
      background: this.pal.background,
      antialias: false,
      resolution: Math.min(2, window.devicePixelRatio || 1),
      autoDensity: true,
      preference: 'webgl',
    });
    // Unmounted while the GPU context was still coming up (common under HMR):
    // destroy() deferred the teardown to us because there was nothing to tear
    // down yet.
    if (this.destroyed) {
      this.app.destroy(true, { children: true });
      return;
    }
    this.initialized = true;
    host.appendChild(this.app.canvas);
    this.app.canvas.style.display = 'block';
    this.app.canvas.style.touchAction = 'none';

    this.world.addChild(this.baseSprite, this.overlaySprite, this.dots, this.marker);
    this.app.stage.addChild(this.world);

    this.applyStyle();
    this.fit();
    this.bindCamera();

    const onResize = (): void => this.clampCamera();
    this.app.renderer.on('resize', onResize);
    this.detach.push(() => this.app.renderer.off('resize', onResize));
  }

  destroy(): void {
    if (this.destroyed) return;
    this.destroyed = true;
    for (const off of this.detach) off();
    this.detach = [];
    // Tear the scene down before the textures it still references; if init()
    // has not resolved yet there is no app to destroy, and init() will do it.
    if (this.initialized) {
      this.initialized = false;
      this.app.destroy(true, { children: true });
    }
    for (const tex of this.baseCache.values()) tex.destroy(true);
    this.baseCache.clear();
    this.overlayTexture?.destroy(true);
    this.overlayTexture = null;
  }

  // --- data -------------------------------------------------------------

  setState(v: ViewState): void {
    this.state = v;
    this.drawOverlay();
    this.drawDots();
    // The selected person moves with every frame, so the ring has to follow.
    this.drawMarker();
  }

  setSelected(id: number | null): void {
    this.selectedId = id;
    this.drawMarker();
  }

  setStyle(name: StyleName): void {
    if (name === this.styleName) return;
    this.styleName = name;
    this.pal = PALETTES[name];
    this.applyStyle();
    this.drawOverlay();
    this.drawDots();
    this.drawMarker();
  }

  // --- camera -----------------------------------------------------------

  /** Scale so the island fills the shorter side, centred. */
  fit(): void {
    const { width, height } = this.app.renderer.screen;
    const n = this.meta.n;
    this.fitScale = Math.min(width / n, height / n);
    this.world.scale.set(this.fitScale);
    this.world.position.set((width - n * this.fitScale) / 2, (height - n * this.fitScale) / 2);
    this.redrawScaleDependent();
  }

  zoomBy(factor: number): void {
    const { width, height } = this.app.renderer.screen;
    this.zoomAt(width / 2, height / 2, factor);
  }

  private zoomAt(sx: number, sy: number, factor: number): void {
    const min = this.fitScale * MIN_ZOOM_FACTOR;
    const next = Math.min(MAX_ZOOM, Math.max(min, this.world.scale.x * factor));
    const applied = next / this.world.scale.x;
    this.world.position.set(
      sx - (sx - this.world.position.x) * applied,
      sy - (sy - this.world.position.y) * applied,
    );
    this.world.scale.set(next);
    this.clampCamera();
    this.redrawScaleDependent();
  }

  /** Keep at least a slice of the island on screen. */
  private clampCamera(): void {
    const { width, height } = this.app.renderer.screen;
    const span = this.meta.n * this.world.scale.x;
    const slack = Math.min(width, height) * 0.5;
    const x = Math.min(width - slack, Math.max(slack - span, this.world.position.x));
    const y = Math.min(height - slack, Math.max(slack - span, this.world.position.y));
    this.world.position.set(x, y);
  }

  private bindCamera(): void {
    const el = this.app.canvas;
    let dragging = false;
    let moved = 0;
    let lastX = 0;
    let lastY = 0;
    let pointerId: number | null = null;

    const onWheel = (ev: WheelEvent): void => {
      ev.preventDefault();
      const r = el.getBoundingClientRect();
      this.zoomAt(ev.clientX - r.left, ev.clientY - r.top, Math.exp(-ev.deltaY * 0.0015));
    };
    const onDown = (ev: PointerEvent): void => {
      if (pointerId !== null) return;
      pointerId = ev.pointerId;
      dragging = true;
      moved = 0;
      lastX = ev.clientX;
      lastY = ev.clientY;
      el.setPointerCapture(ev.pointerId);
    };
    const onMove = (ev: PointerEvent): void => {
      if (!dragging || ev.pointerId !== pointerId) return;
      const dx = ev.clientX - lastX;
      const dy = ev.clientY - lastY;
      moved += Math.abs(dx) + Math.abs(dy);
      lastX = ev.clientX;
      lastY = ev.clientY;
      this.world.position.set(this.world.position.x + dx, this.world.position.y + dy);
      this.clampCamera();
    };
    const onUp = (ev: PointerEvent): void => {
      if (ev.pointerId !== pointerId) return;
      dragging = false;
      pointerId = null;
      if (el.hasPointerCapture(ev.pointerId)) el.releasePointerCapture(ev.pointerId);
      if (moved <= DRAG_SLOP_PX) {
        const r = el.getBoundingClientRect();
        this.pickAt(ev.clientX - r.left, ev.clientY - r.top);
      }
    };

    el.addEventListener('wheel', onWheel, { passive: false });
    el.addEventListener('pointerdown', onDown);
    el.addEventListener('pointermove', onMove);
    el.addEventListener('pointerup', onUp);
    el.addEventListener('pointercancel', onUp);
    this.detach.push(() => {
      el.removeEventListener('wheel', onWheel);
      el.removeEventListener('pointerdown', onDown);
      el.removeEventListener('pointermove', onMove);
      el.removeEventListener('pointerup', onUp);
      el.removeEventListener('pointercancel', onUp);
    });
  }

  /** Nearest person to a screen point, within a forgiving radius. */
  private pickAt(sx: number, sy: number): void {
    const people = this.state?.people;
    if (!people || people.length === 0) {
      this.onPick(null);
      return;
    }
    const scale = this.world.scale.x;
    const cx = (sx - this.world.position.x) / scale;
    const cy = (sy - this.world.position.y) / scale;
    const reach = Math.max(2.5, 14 / scale);
    let best: Person | null = null;
    let bestD = reach * reach;
    for (const p of people) {
      const dx = p.x + 0.5 - cx;
      const dy = p.y + 0.5 - cy;
      const d = dx * dx + dy * dy;
      if (d <= bestD) {
        bestD = d;
        best = p;
      }
    }
    this.onPick(best);
  }

  // --- drawing ----------------------------------------------------------

  private applyStyle(): void {
    const n = this.meta.n;
    let tex = this.baseCache.get(this.styleName);
    if (!tex) {
      tex = Texture.from(buildBaseCanvas(this.meta, this.pal, this.stats));
      this.baseCache.set(this.styleName, tex);
    }
    tex.source.scaleMode = this.pal.scaleMode;
    this.baseSprite.texture = tex;
    this.baseSprite.setSize(n, n);

    if (!this.overlayTexture) {
      this.overlayTexture = Texture.from(this.overlayCanvas);
      this.overlaySprite.texture = this.overlayTexture;
    }
    // The overlay stays hard-edged in both styles; smoothing single-cell
    // fields into mush helps nobody.
    this.overlayTexture.source.scaleMode = 'nearest';
    this.overlaySprite.setSize(n, n);

    this.app.renderer.background.color = this.pal.background;
  }

  /** Water + fields, written as pixels into the overlay texture. */
  private drawOverlay(): void {
    const v = this.state;
    const n = this.meta.n;
    const px = this.overlayImage.data;
    px.fill(0);
    if (v) {
      const [wr, wg, wb] = this.pal.water;
      const aMin = this.pal.waterAlphaMin;
      const aSpan = this.pal.waterAlphaMax - aMin;
      for (const [cell, depth] of v.water) {
        if (cell < 0 || cell >= n * n) continue;
        const a = aMin + aSpan * Math.min(1, depth / 0.45);
        const o = cell * 4;
        px[o] = wr;
        px[o + 1] = wg;
        px[o + 2] = wb;
        px[o + 3] = Math.round(a * 255);
      }
      const fieldAlpha = Math.round(this.pal.fieldAlpha * 255);
      for (const [cell, st] of v.fields) {
        if (cell < 0 || cell >= n * n) continue;
        const c = this.pal.field[Math.min(4, Math.max(0, st)) as 0 | 1 | 2 | 3 | 4];
        const o = cell * 4;
        px[o] = c[0];
        px[o + 1] = c[1];
        px[o + 2] = c[2];
        px[o + 3] = fieldAlpha;
      }
    }
    this.overlayCtx.putImageData(this.overlayImage, 0, 0);
    this.overlayTexture?.source.update();
  }

  /** Deer and people, as vector dots that keep a usable size at any zoom. */
  private drawDots(): void {
    const g = this.dots;
    g.clear();
    const v = this.state;
    if (!v) return;
    const n = this.meta.n;
    const scale = Math.max(this.world.scale.x, 0.0001);
    const deerR = Math.max(0.8, 2.6 / scale);
    const personR = Math.max(1.1, 4 / scale);

    if (v.deer.length > 0) {
      for (const cell of v.deer) {
        if (cell < 0 || cell >= n * n) continue;
        g.circle((cell % n) + 0.5, Math.floor(cell / n) + 0.5, deerR);
      }
      g.fill({ color: this.pal.deer, alpha: 0.95 });
    }
    if (this.pal.deerStroke !== null && v.deer.length > 0) {
      for (const cell of v.deer) {
        if (cell < 0 || cell >= n * n) continue;
        g.circle((cell % n) + 0.5, Math.floor(cell / n) + 0.5, deerR);
      }
      g.stroke({ width: Math.max(0.12, 0.6 / scale), color: this.pal.deerStroke, alpha: 0.7 });
    }

    for (let t = 0; t < this.pal.tribe.length; t++) {
      let any = false;
      for (const p of v.people) {
        if (p.tribe !== t) continue;
        g.circle(p.x + 0.5, p.y + 0.5, personR);
        any = true;
      }
      if (any) g.fill(this.pal.tribe[t] ?? 0xffffff);
    }

    let sick = false;
    for (const p of v.people) {
      if (!p.sick) continue;
      g.circle(p.x + 0.5, p.y + 0.5, personR + Math.max(0.25, 1 / scale));
      sick = true;
    }
    if (sick) {
      g.stroke({ width: Math.max(0.25, 1.4 / scale), color: this.pal.sickRing, alpha: 0.95 });
    }
  }

  private drawMarker(): void {
    const g = this.marker;
    g.clear();
    if (this.selectedId === null) return;
    const p = this.state?.people.find((q) => q.id === this.selectedId);
    if (!p) return;
    const scale = Math.max(this.world.scale.x, 0.0001);
    const r = Math.max(2.6, 10 / scale);
    g.circle(p.x + 0.5, p.y + 0.5, r);
    g.stroke({ width: Math.max(0.4, 2 / scale), color: this.pal.selectRing, alpha: 0.95 });
  }

  private redrawScaleDependent(): void {
    this.drawDots();
    this.drawMarker();
  }
}
