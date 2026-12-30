import {
  AmbientLight,
  BoxGeometry,
  Color,
  DirectionalLight,
  DoubleSide,
  InstancedMesh,
  Matrix4,
  Mesh,
  MeshLambertMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  Raycaster,
  Scene,
  Vector2,
  Vector3,
  WebGLRenderer,
} from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { PointerLockControls } from 'three/addons/controls/PointerLockControls.js';
import { CSS2DObject, CSS2DRenderer } from 'three/addons/renderers/CSS2DRenderer.js';
import { goalLabel, TRIBE_NAMES } from '../lib/labels';
import type { Meta, Person, ViewState } from '../types';
import {
  DEER_COLOR,
  FIELD_COLORS,
  SEA_SURFACE,
  SELECT_COLOR,
  SICK_COLOR,
  SKY,
  TRIBE_COLORS,
  WATER_COLOR,
} from './colors';
import { buildTerrain, type Terrain } from './terrain';

/**
 * The whole map view: one baked terrain mesh, one sea sheet, and a handful of
 * InstancedMeshes for everything that moves. Each `ViewState` only rewrites
 * instance matrices and colours; nothing is allocated or rebuilt per frame.
 */

/**
 * Instance caps. Water, people and deer follow the agreed budget; fields got
 * raised from 4000 because a live island already publishes ~14k tilled cells
 * and truncating two thirds of the farmland is exactly the kind of silent hole
 * this view exists to avoid. An instance costs ~76 bytes, so the headroom is
 * free.
 */
const WATER_CAP = 20000;
const FIELD_CAP = 20000;
const PEOPLE_CAP = 2000;
const DEER_CAP = 4000;

// A person is three stacked boxes (legs, torso, head) so it reads as a
// figure, not a brick. Deliberately out of scale (SPEC: icons are enlarged).
const LEG_H = 1.4;
const TORSO_H = 1.8;
const HEAD = 1.0;
const PERSON_H = LEG_H + TORSO_H + HEAD; // 4.2
const LEG_COLOR = 0x3a3028;
const SKIN_COLOR = 0xe8c49a;
/** Camera distance that frames the whole island, as a multiple of the grid. */
const HOME_DISTANCE = 1.35;
const MIN_DISTANCE = 30;
const MAX_DISTANCE = 900;
/** Hide the floating action labels beyond this camera distance. */
const LABEL_DISTANCE = 230;
/** A pointer that travels further than this is a camera drag, not a click. */
const CLICK_SLOP_PX = 5;

export type ViewMode = 'orbit' | 'fly';

export interface IslandSceneOptions {
  meta: Meta;
  onPick: (person: Person | null) => void;
  /** Fired when the view mode changes (e.g. Esc leaves first-person). */
  onMode: (mode: ViewMode) => void;
}

/** Fly-mode speeds, world units per second (1 unit = one 10 m cell). */
const FLY_SPEED = 28;
const FLY_VERTICAL = 20;
/** Fly camera keeps at least this far above the ground. */
const EYE_CLEARANCE = 3;
/** Fly-mode label culling distance. */
const FLY_LABEL_DISTANCE = 150;

export class IslandScene {
  private readonly meta: Meta;
  private readonly onPick: (p: Person | null) => void;
  private readonly terrain: Terrain;

  private readonly scene = new Scene();
  private readonly camera: PerspectiveCamera;
  private renderer: WebGLRenderer | null = null;
  private controls: OrbitControls | null = null;

  private readonly water: InstancedMesh;
  private readonly fields: InstancedMesh;
  private readonly people: InstancedMesh; // torso, tribe-coloured
  private readonly legs: InstancedMesh;
  private readonly heads: InstancedMesh;
  private readonly sick: InstancedMesh;
  private readonly deer: InstancedMesh;
  private readonly marker: Mesh;
  private readonly ground: Mesh;
  private labelRenderer: CSS2DRenderer | null = null;
  private readonly labels: { obj: CSS2DObject; el: HTMLDivElement }[] = [];

  /** instanceId -> person, so a raycast hit can be turned back into data. */
  private readonly peopleAt: Person[] = [];
  /** instanceId -> rendered world position (crowd-spread), for the marker. */
  private readonly peoplePos: { x: number; z: number }[] = [];

  private readonly raycaster = new Raycaster();
  private readonly pointer = new Vector2();
  private readonly mat = new Matrix4();
  private readonly colour = new Color();

  private selectedId: number | null = null;
  private host: HTMLElement | null = null;
  private resizeObserver: ResizeObserver | null = null;
  private frame = 0;
  private downAt: { x: number; y: number } | null = null;
  private disposed = false;

  private mode: ViewMode = 'orbit';
  private fly: PointerLockControls | null = null;
  private readonly keys = new Set<string>();
  private lastTick = 0;
  private activeLabels = 0;
  private readonly onMode: (m: ViewMode) => void;

  constructor(opts: IslandSceneOptions) {
    this.meta = opts.meta;
    this.onPick = opts.onPick;
    this.onMode = opts.onMode;
    this.terrain = buildTerrain(opts.meta);

    const n = opts.meta.n;
    this.scene.background = new Color(SKY);

    // --- static island ----------------------------------------------------
    this.ground = new Mesh(
      this.terrain.geometry,
      new MeshLambertMaterial({ vertexColors: true, flatShading: true }),
    );
    this.ground.frustumCulled = false;
    this.scene.add(this.ground);

    // One translucent sheet of sea over the full map extent at y = 0.
    const sea = new Mesh(
      new PlaneGeometry(n, n),
      new MeshLambertMaterial({
        color: SEA_SURFACE,
        transparent: true,
        opacity: 0.55,
        depthWrite: false,
        side: DoubleSide,
      }),
    );
    sea.rotation.x = -Math.PI / 2;
    sea.renderOrder = 1;
    this.scene.add(sea);

    // --- moving layers ----------------------------------------------------
    // Translucent, but it still writes depth: the slabs have to occlude their
    // own back faces, and the only transparent thing behind them is the sea
    // sheet, which is already drawn by then (lower renderOrder).
    this.water = this.instanced(new BoxGeometry(1, 0.5, 1), WATER_CAP, {
      color: WATER_COLOR,
      transparent: true,
      opacity: 0.78,
    });
    this.water.renderOrder = 2;

    this.fields = this.instanced(
      new BoxGeometry(1, 0.15, 1),
      FIELD_CAP,
      { flatShading: true },
      true,
    );
    this.people = this.instanced(
      new BoxGeometry(1.3, TORSO_H, 0.9),
      PEOPLE_CAP,
      { flatShading: true },
      true,
    );
    this.legs = this.instanced(new BoxGeometry(1.1, LEG_H, 0.8), PEOPLE_CAP, {
      color: LEG_COLOR,
      flatShading: true,
    });
    this.heads = this.instanced(new BoxGeometry(HEAD, HEAD, HEAD), PEOPLE_CAP, {
      color: SKIN_COLOR,
      flatShading: true,
    });
    this.sick = this.instanced(new BoxGeometry(0.6, 0.6, 0.6), PEOPLE_CAP, {
      color: SICK_COLOR,
      flatShading: true,
    });
    this.deer = this.instanced(new BoxGeometry(0.8, 0.8, 1.3), DEER_CAP, {
      color: DEER_COLOR,
      flatShading: true,
    });

    this.marker = new Mesh(
      new BoxGeometry(0.7, 0.7, 0.7),
      new MeshLambertMaterial({ color: SELECT_COLOR, flatShading: true }),
    );
    this.marker.visible = false;
    this.marker.frustumCulled = false;
    this.scene.add(this.marker);

    // --- light & camera ---------------------------------------------------
    // No shadow maps on purpose: flat shading already separates the faces and
    // a shadow pass over 100k+ quads would cost far more than it reads.
    //
    // Intensities look high because three's Lambert BRDF divides by PI: a top
    // face (N.L = 0.73 for this sun) ends up at (1.3 + 2.5 * 0.73) / PI ~= 1.0
    // of its own colour, sunlit walls at ~0.8 and shaded walls at ~0.41. That
    // spread is what gives the blocks their edges without any shadows.
    const sun = new DirectionalLight(0xffffff, 2.5);
    sun.position.set(n * 0.6, n * 0.9, n * 0.6);
    this.scene.add(sun);
    this.scene.add(new AmbientLight(0xffffff, 1.3));

    this.camera = new PerspectiveCamera(50, 1, 1, 4000);
    this.applyHomeView();
  }

  /**
   * `perInstanceColor` allocates `instanceColor`, which is all a per-instance
   * tint needs. Note it must NOT be paired with `vertexColors: true`: that
   * define makes the shader read a `color` attribute the box geometry does not
   * have, and an unbound attribute reads as black.
   */
  private instanced(
    geometry: BoxGeometry,
    cap: number,
    params: ConstructorParameters<typeof MeshLambertMaterial>[0],
    perInstanceColor = false,
  ): InstancedMesh {
    const mesh = new InstancedMesh(geometry, new MeshLambertMaterial(params), cap);
    mesh.count = 0;
    // The island is small enough to always be in view; skipping culling also
    // means we never have to recompute a bounding sphere for drawing.
    mesh.frustumCulled = false;
    // One write allocates the whole attribute (sized from instanceMatrix.count).
    if (perInstanceColor) mesh.setColorAt(0, this.colour.setHex(0xffffff));
    this.scene.add(mesh);
    return mesh;
  }

  // --- lifecycle ----------------------------------------------------------

  mount(host: HTMLElement): void {
    this.host = host;
    const renderer = new WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(2, window.devicePixelRatio || 1));
    host.appendChild(renderer.domElement);
    this.renderer = renderer;

    const controls = new OrbitControls(this.camera, renderer.domElement);
    controls.enableDamping = true;
    controls.dampingFactor = 0.08;
    controls.minDistance = MIN_DISTANCE;
    controls.maxDistance = MAX_DISTANCE;
    // Never let the camera dip under the island, look straight down the pole,
    // or flatten to a horizon view where users get lost.
    controls.minPolarAngle = 0.08;
    controls.maxPolarAngle = 1.15;
    controls.target.set(0, 0, 0);
    controls.update();
    this.controls = controls;

    renderer.domElement.addEventListener('pointerdown', this.onPointerDown);
    renderer.domElement.addEventListener('pointerup', this.onPointerUp);
    renderer.domElement.addEventListener('dblclick', this.onDoubleClick);

    // Action tags are DOM elements projected over the canvas.
    const labelRenderer = new CSS2DRenderer();
    labelRenderer.domElement.style.position = 'absolute';
    labelRenderer.domElement.style.inset = '0';
    labelRenderer.domElement.style.pointerEvents = 'none';
    host.appendChild(labelRenderer.domElement);
    this.labelRenderer = labelRenderer;

    this.resizeObserver = new ResizeObserver(() => this.resize());
    this.resizeObserver.observe(host);
    this.resize();

    document.addEventListener('keydown', this.onKeyDown);
    document.addEventListener('keyup', this.onKeyUp);

    const loop = (now: number): void => {
      if (this.disposed) return;
      this.frame = requestAnimationFrame(loop);
      const dt = Math.min(0.1, (now - this.lastTick) / 1000 || 0);
      this.lastTick = now;

      if (this.mode === 'fly') {
        this.stepFly(dt);
      } else {
        this.controls?.update();
      }
      this.renderer?.render(this.scene, this.camera);

      const lr = this.labelRenderer;
      if (lr) {
        const cull =
          this.mode === 'fly'
            ? FLY_LABEL_DISTANCE
            : this.controls &&
                this.camera.position.distanceTo(this.controls.target) < LABEL_DISTANCE
              ? LABEL_DISTANCE * 3
              : 0;
        let any = false;
        for (let i = 0; i < this.labels.length; i++) {
          const L = this.labels[i]!;
          const show =
            i < this.activeLabels &&
            cull > 0 &&
            L.obj.position.distanceTo(this.camera.position) < cull;
          L.obj.visible = show;
          any = any || show;
        }
        lr.domElement.style.display = any ? '' : 'none';
        if (any) lr.render(this.scene, this.camera);
      }
    };
    this.frame = requestAnimationFrame(loop);
  }

  // --- first-person (Minecraft-style creative flight) ---------------------

  getMode(): ViewMode {
    return this.mode;
  }

  /** Must be called from a user gesture (pointer lock requirement). */
  enterFly(): void {
    const canvas = this.renderer?.domElement;
    if (!canvas || this.mode === 'fly') return;
    if (!this.fly) {
      this.fly = new PointerLockControls(this.camera, canvas);
      this.fly.addEventListener('unlock', () => {
        if (this.mode === 'fly') this.setOrbit();
      });
    }
    // Drop in above where the orbit camera was looking.
    const t = this.controls?.target;
    if (t) {
      const ground = this.groundLevelAt(t.x, t.z);
      this.camera.position.set(t.x, ground + 10, t.z + 18);
      this.camera.lookAt(t.x, ground + 4, t.z);
    }
    if (this.controls) this.controls.enabled = false;
    this.mode = 'fly';
    this.keys.clear();
    this.fly.lock();
    this.onMode('fly');
  }

  private setOrbit(): void {
    this.mode = 'orbit';
    this.keys.clear();
    if (this.controls) {
      // Re-anchor the orbit target in front of wherever the fly camera ended.
      const dir = this.camera.getWorldDirection(new Vector3());
      this.controls.target.copy(this.camera.position).add(dir.multiplyScalar(60));
      this.controls.target.y = Math.max(0, this.controls.target.y - 20);
      this.controls.enabled = true;
      this.controls.update();
    }
    this.onMode('orbit');
  }

  private groundLevelAt(x: number, z: number): number {
    const cx = Math.round(x + this.terrain.offset);
    const cz = Math.round(z + this.terrain.offset);
    if (cx < 0 || cz < 0 || cx >= this.terrain.n || cz >= this.terrain.n) return 0;
    const l = this.terrain.level[cz * this.terrain.n + cx] ?? 0;
    return l < 0 ? 0 : l;
  }

  private stepFly(dt: number): void {
    const fly = this.fly;
    if (!fly || !fly.isLocked) return;
    const k = this.keys;
    const f = (k.has('KeyW') ? 1 : 0) - (k.has('KeyS') ? 1 : 0);
    const r = (k.has('KeyD') ? 1 : 0) - (k.has('KeyA') ? 1 : 0);
    const u =
      (k.has('Space') ? 1 : 0) -
      (k.has('ShiftLeft') || k.has('ShiftRight') || k.has('KeyC') ? 1 : 0);
    if (f !== 0) fly.moveForward(f * FLY_SPEED * dt);
    if (r !== 0) fly.moveRight(r * FLY_SPEED * dt);
    if (u !== 0) this.camera.position.y += u * FLY_VERTICAL * dt;
    const floor = this.groundLevelAt(this.camera.position.x, this.camera.position.z);
    if (this.camera.position.y < floor + EYE_CLEARANCE) {
      this.camera.position.y = floor + EYE_CLEARANCE;
    }
  }

  private readonly onKeyDown = (e: KeyboardEvent): void => {
    if (this.mode !== 'fly') return;
    this.keys.add(e.code);
    if (e.code === 'Space') e.preventDefault();
  };

  private readonly onKeyUp = (e: KeyboardEvent): void => {
    this.keys.delete(e.code);
  };

  dispose(): void {
    this.disposed = true;
    cancelAnimationFrame(this.frame);
    this.resizeObserver?.disconnect();
    this.resizeObserver = null;
    const canvas = this.renderer?.domElement;
    canvas?.removeEventListener('pointerdown', this.onPointerDown);
    canvas?.removeEventListener('pointerup', this.onPointerUp);
    canvas?.removeEventListener('dblclick', this.onDoubleClick);
    document.removeEventListener('keydown', this.onKeyDown);
    document.removeEventListener('keyup', this.onKeyUp);
    if (this.fly?.isLocked) this.fly.unlock();
    this.fly?.dispose();
    this.fly = null;
    const labelDom = this.labelRenderer?.domElement;
    if (labelDom && labelDom.parentNode) labelDom.parentNode.removeChild(labelDom);
    this.labelRenderer = null;
    this.controls?.dispose();
    this.controls = null;
    this.scene.traverse((o) => {
      if (o instanceof Mesh) {
        o.geometry.dispose();
        const m = o.material;
        if (Array.isArray(m)) m.forEach((x) => x.dispose());
        else m.dispose();
      }
    });
    this.renderer?.dispose();
    if (canvas && canvas.parentNode) canvas.parentNode.removeChild(canvas);
    this.renderer = null;
    this.host = null;
  }

  private resize(): void {
    const host = this.host;
    const renderer = this.renderer;
    if (!host || !renderer) return;
    const w = Math.max(1, host.clientWidth);
    const h = Math.max(1, host.clientHeight);
    renderer.setSize(w, h, false);
    this.labelRenderer?.setSize(w, h);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
  }

  // --- camera -------------------------------------------------------------

  /**
   * A high, map-like first view: steep pitch from the south-east so the whole
   * island reads at a glance. Users navigate down from here.
   */
  private applyHomeView(): void {
    const d = Math.min(MAX_DISTANCE, this.meta.n * HOME_DISTANCE);
    this.camera.position.set(d * 0.3, d * 0.92, d * 0.3);
    this.camera.lookAt(0, 0, 0);
  }

  resetView(): void {
    this.applyHomeView();
    if (this.controls) {
      this.controls.target.set(0, 0, 0);
      this.controls.update();
    }
  }

  zoomBy(factor: number): void {
    const controls = this.controls;
    if (!controls) return;
    const target = controls.target;
    const dir = this.camera.position.clone().sub(target);
    const len = Math.min(MAX_DISTANCE, Math.max(MIN_DISTANCE, dir.length() / factor));
    this.camera.position.copy(target).add(dir.setLength(len));
    controls.update();
  }

  // --- data ---------------------------------------------------------------

  /** World-space top of a cell; actors on sea cells stand on the water. */
  private standY(cell: number): number {
    const l = this.terrain.level[cell] ?? 0;
    return l < 0 ? 0 : l;
  }

  private worldX(cell: number): number {
    return (cell % this.terrain.n) - this.terrain.offset;
  }

  private worldZ(cell: number): number {
    return Math.floor(cell / this.terrain.n) - this.terrain.offset;
  }

  setState(v: ViewState): void {
    const cells = this.terrain.n * this.terrain.n;
    const inBounds = (c: number): boolean => Number.isInteger(c) && c >= 0 && c < cells;

    // Water: a thin translucent slab resting on the cell's top face.
    let k = 0;
    for (const [cell] of v.water) {
      if (k >= WATER_CAP) break;
      if (!inBounds(cell)) continue;
      this.mat.makeTranslation(this.worldX(cell), this.standY(cell) + 0.25, this.worldZ(cell));
      this.water.setMatrixAt(k++, this.mat);
    }
    this.water.count = k;
    this.water.instanceMatrix.needsUpdate = true;

    // Fields: a flat plate glued to the top face, coloured by state.
    k = 0;
    for (const [cell, fstate] of v.fields) {
      if (k >= FIELD_CAP) break;
      if (!inBounds(cell)) continue;
      this.mat.makeTranslation(this.worldX(cell), this.standY(cell) + 0.08, this.worldZ(cell));
      this.fields.setMatrixAt(k, this.mat);
      this.fields.setColorAt(k, this.colour.setHex(FIELD_COLORS[fstate] ?? FIELD_COLORS[0]!));
      k++;
    }
    this.fields.count = k;
    this.fields.instanceMatrix.needsUpdate = true;
    if (this.fields.instanceColor) this.fields.instanceColor.needsUpdate = true;

    // People: a chunky box standing on the ground, plus a white cube for the
    // sick. Instance order is the lookup table for click picking.
    // Dummies pile onto the same cell (everyone sleeps at camp, everyone
    // heads for the same ripe field), so 50 people would render as one box.
    // Spread co-located people on a golden-angle spiral — purely visual.
    this.peopleAt.length = 0;
    this.peoplePos.length = 0;
    const occupancy = new Map<number, number>();
    let sickCount = 0;
    for (const p of v.people) {
      if (this.peopleAt.length >= PEOPLE_CAP) break;
      const cell = p.y * this.terrain.n + p.x;
      const base = inBounds(cell) ? this.standY(cell) : 0;
      const j = occupancy.get(cell) ?? 0;
      occupancy.set(cell, j + 1);
      const angle = j * 2.399963;
      const radius = j === 0 ? 0 : 0.55 * Math.sqrt(j);
      const x = p.x - this.terrain.offset + radius * Math.cos(angle);
      const z = p.y - this.terrain.offset + radius * Math.sin(angle);
      const i = this.peopleAt.length;
      this.peoplePos.push({ x, z });
      this.mat.makeTranslation(x, base + LEG_H / 2, z);
      this.legs.setMatrixAt(i, this.mat);
      this.mat.makeTranslation(x, base + LEG_H + TORSO_H / 2, z);
      this.people.setMatrixAt(i, this.mat);
      this.people.setColorAt(i, this.colour.setHex(TRIBE_COLORS[p.tribe] ?? 0x888888));
      this.mat.makeTranslation(x, base + LEG_H + TORSO_H + HEAD / 2, z);
      this.heads.setMatrixAt(i, this.mat);
      this.peopleAt.push(p);
      if (p.sick) {
        this.mat.makeTranslation(x, base + PERSON_H + 0.5, z);
        this.sick.setMatrixAt(sickCount++, this.mat);
      }
      this.updateLabel(i, p, x, base, z);
    }
    const count = this.peopleAt.length;
    this.activeLabels = count;
    this.people.count = count;
    this.legs.count = count;
    this.heads.count = count;
    this.people.instanceMatrix.needsUpdate = true;
    this.legs.instanceMatrix.needsUpdate = true;
    this.heads.instanceMatrix.needsUpdate = true;
    if (this.people.instanceColor) this.people.instanceColor.needsUpdate = true;
    // Picking tests the instance bounding sphere first, and it is cached, so it
    // has to be invalidated whenever the crowd moves.
    this.people.computeBoundingSphere();
    this.heads.computeBoundingSphere();
    this.sick.count = sickCount;
    this.sick.instanceMatrix.needsUpdate = true;

    k = 0;
    for (const cell of v.deer) {
      if (k >= DEER_CAP) break;
      if (!inBounds(cell)) continue;
      this.mat.makeTranslation(this.worldX(cell), this.standY(cell) + 0.4, this.worldZ(cell));
      this.deer.setMatrixAt(k++, this.mat);
    }
    this.deer.count = k;
    this.deer.instanceMatrix.needsUpdate = true;

    this.placeMarker();
  }

  /** Floating "what am I doing" tag above each person (hidden when far). */
  private updateLabel(i: number, p: Person, x: number, base: number, z: number): void {
    let entry = this.labels[i];
    if (!entry) {
      const el = document.createElement('div');
      el.className = 'actor-label';
      const obj = new CSS2DObject(el);
      this.scene.add(obj);
      entry = { obj, el };
      this.labels.push(entry);
    }
    const hex = (TRIBE_COLORS[p.tribe] ?? 0x888888).toString(16).padStart(6, '0');
    entry.el.textContent = goalLabel(p.goal);
    entry.el.style.borderLeftColor = `#${hex}`;
    entry.el.title = `${TRIBE_NAMES[p.tribe] ?? ''} #${p.id}`;
    entry.obj.position.set(x, base + PERSON_H + 1.8, z);
    entry.obj.visible = true;
  }

  setSelected(id: number | null): void {
    this.selectedId = id;
    this.placeMarker();
  }

  /** The yellow cube rides on the selected person's head. */
  private placeMarker(): void {
    const id = this.selectedId;
    const idx = id === null ? -1 : this.peopleAt.findIndex((q) => q.id === id);
    const p = idx < 0 ? undefined : this.peopleAt[idx];
    const pos = idx < 0 ? undefined : this.peoplePos[idx];
    if (!p || !pos) {
      this.marker.visible = false;
      return;
    }
    const cell = p.y * this.terrain.n + p.x;
    const base = this.standY(cell);
    this.marker.position.set(pos.x, base + PERSON_H + (p.sick ? 1.4 : 0.7), pos.z);
    this.marker.visible = true;
  }

  // --- picking ------------------------------------------------------------

  private readonly onPointerDown = (e: PointerEvent): void => {
    this.downAt = { x: e.clientX, y: e.clientY };
  };

  private readonly onPointerUp = (e: PointerEvent): void => {
    const down = this.downAt;
    this.downAt = null;
    if (!down || e.button !== 0) return;

    const canvas = this.renderer?.domElement;
    if (!canvas || this.people.count === 0) {
      this.onPick(null);
      return;
    }
    if (this.mode === 'fly' && this.fly?.isLocked) {
      // Mouse is locked: pick through the crosshair at screen centre.
      this.pointer.set(0, 0);
    } else {
      if (Math.abs(e.clientX - down.x) > CLICK_SLOP_PX) return;
      if (Math.abs(e.clientY - down.y) > CLICK_SLOP_PX) return;
      const rect = canvas.getBoundingClientRect();
      this.pointer.set(
        ((e.clientX - rect.left) / rect.width) * 2 - 1,
        -((e.clientY - rect.top) / rect.height) * 2 + 1,
      );
    }
    this.raycaster.setFromCamera(this.pointer, this.camera);
    const hits = this.raycaster.intersectObjects([this.people, this.heads], false);
    const id = hits[0]?.instanceId;
    this.onPick(id === undefined ? null : (this.peopleAt[id] ?? null));
  };

  /** Double-click the ground: focus the camera there at a readable height. */
  private readonly onDoubleClick = (e: MouseEvent): void => {
    if (this.mode === 'fly') return;
    const canvas = this.renderer?.domElement;
    const controls = this.controls;
    if (!canvas || !controls) return;
    const rect = canvas.getBoundingClientRect();
    this.pointer.set(
      ((e.clientX - rect.left) / rect.width) * 2 - 1,
      -((e.clientY - rect.top) / rect.height) * 2 + 1,
    );
    this.raycaster.setFromCamera(this.pointer, this.camera);
    const hit = this.raycaster.intersectObject(this.ground, false)[0];
    if (!hit) return;
    const dir = this.camera.position.clone().sub(controls.target).normalize();
    controls.target.copy(hit.point);
    this.camera.position.copy(hit.point).add(dir.multiplyScalar(90));
    controls.update();
  };
}
