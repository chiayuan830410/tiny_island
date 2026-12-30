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
  Quaternion,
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
/** Centre of each body box along the figure's own up-axis. */
const LEG_Y = LEG_H / 2;
const TORSO_Y = LEG_H + TORSO_H / 2;
const HEAD_Y = LEG_H + TORSO_H + HEAD / 2;
/**
 * A sleeper is the same three boxes tipped a quarter turn about X, so the
 * figure's up-axis points north and the torso's 0.9 depth becomes its height.
 */
const SLEEP_H = 0.9;
const LYING = new Quaternion().setFromAxisAngle(new Vector3(1, 0, 0), -Math.PI / 2);
const UPRIGHT = new Quaternion();
const UNIT = new Vector3(1, 1, 1);
/** Camera distance that frames the whole island, as a multiple of the grid. */
const HOME_DISTANCE = 1.35;
const MIN_DISTANCE = 30;
const MAX_DISTANCE = 900;
/** Hide the floating action labels beyond this camera distance. */
const LABEL_DISTANCE = 230;
/** A pointer that travels further than this is a camera drag, not a click. */
const CLICK_SLOP_PX = 5;

export type ViewMode = 'orbit' | 'fly';

/**
 * Smoothing. The server pushes a state every ~90 ms, which is still slow
 * enough to read as stepping, so every actor tweens from where it was drawn
 * last to where the new state puts it, over roughly one push interval. The
 * tween therefore trails the data by one push — the standard trade: ~90 ms of
 * latency, which nobody can see, buys continuous motion, which everybody can.
 */
const MIN_TWEEN_MS = 40;
const MAX_TWEEN_MS = 1500;
/**
 * Fastest a person can walk (cells per sim-minute, from the sim's Tobler-ish
 * 300 cells/h plus the 1.2x hunting sprint, rounded up). A gap wider than this
 * is not walking — it is a respawn, an index shuffle in the deer list, or a
 * resumed save — so the actor is snapped instead of flown across the island.
 */
const MAX_CELLS_PER_MIN = 7;
/** Floor for that guard, so a paused or rewound clock still snaps sanely. */
const MIN_SNAP_CELLS = 2;

/** Where an actor was drawn last (`*0`) and where this state puts it (`*1`). */
interface Pose {
  x0: number;
  y0: number;
  z0: number;
  x1: number;
  y1: number;
  z1: number;
}

interface Actor extends Pose {
  p: Person;
  sleeping: boolean;
}

/** `Sleep` carries no payload today; tolerate one in case that changes. */
function isSleeping(p: Person): boolean {
  return p.goal === 'Sleep' || p.goal.startsWith('Sleep(');
}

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

  /** instanceId -> actor, so a raycast hit can be turned back into data. */
  private readonly actors: Actor[] = [];
  /** Last drawn world position per person id; pairs the next state up by id. */
  private readonly lastPos = new Map<number, { x: number; y: number; z: number }>();
  /** Deer carry no id on the wire, so their poses pair up by list index. */
  private readonly deerPose: Pose[] = [];
  private deerCount = 0;
  /** Tween window (performance.now) and the sim clock it came with. */
  private tweenFrom = 0;
  private tweenTo = 0;
  private lastRecv = 0;
  private lastClockMin = 0;
  /** True once the current tween has been drawn at alpha 1; stops re-writing. */
  private settled = false;
  /** Instance matrices moved, so the cached picking bounds are stale. */
  private boundsDirty = true;

  private readonly raycaster = new Raycaster();
  private readonly pointer = new Vector2();
  private readonly mat = new Matrix4();
  private readonly vec = new Vector3();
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
      this.tween(now);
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

    // People. Positions are continuous now, so a state is a tween target, not
    // a place to teleport to: hand each actor off from wherever it is being
    // drawn this instant (`alpha` below) to where this state puts it, and let
    // the rAF loop walk it over.
    //
    // Dummies still pile onto the same cell (everyone sleeps at camp, everyone
    // heads for the same ripe field), so 50 people would render as one box.
    // Spread co-located people on a golden-angle spiral — purely visual, and
    // grouped by the rounded cell now that the raw coordinates are fractional.
    const now = performance.now();
    const alpha = this.alphaAt(now);
    const simDelta = Math.max(0, v.clock_min - this.lastClockMin);
    this.lastClockMin = v.clock_min;
    const snapSq = Math.max(MIN_SNAP_CELLS, MAX_CELLS_PER_MIN * simDelta) ** 2;

    // Freeze the current frame as the next tween's starting point, by id.
    this.lastPos.clear();
    for (const it of this.actors) {
      this.lastPos.set(it.p.id, {
        x: it.x0 + (it.x1 - it.x0) * alpha,
        y: it.y0 + (it.y1 - it.y0) * alpha,
        z: it.z0 + (it.z1 - it.z0) * alpha,
      });
    }

    this.actors.length = 0;
    const occupancy = new Map<number, number>();
    for (const p of v.people) {
      if (this.actors.length >= PEOPLE_CAP) break;
      const gx = Math.round(p.x);
      const gz = Math.round(p.y);
      const onMap = gx >= 0 && gz >= 0 && gx < this.terrain.n && gz < this.terrain.n;
      const cell = gz * this.terrain.n + gx;
      const base = onMap ? this.standY(cell) : 0;
      const j = occupancy.get(cell) ?? 0;
      occupancy.set(cell, j + 1);
      const angle = j * 2.399963;
      const radius = j === 0 ? 0 : 0.55 * Math.sqrt(j);
      const x = p.x - this.terrain.offset + radius * Math.cos(angle);
      const z = p.y - this.terrain.offset + radius * Math.sin(angle);
      // Someone newly born, newly in range, or freshly teleported has no
      // believable previous position: start them at the target.
      const was = this.lastPos.get(p.id);
      const from = was && (was.x - x) ** 2 + (was.z - z) ** 2 <= snapSq ? was : null;
      const i = this.actors.length;
      this.actors.push({
        p,
        sleeping: isSleeping(p),
        x0: from ? from.x : x,
        y0: from ? from.y : base,
        z0: from ? from.z : z,
        x1: x,
        y1: base,
        z1: z,
      });
      this.people.setColorAt(i, this.colour.setHex(TRIBE_COLORS[p.tribe] ?? 0x888888));
      this.setLabel(i, p);
    }
    const count = this.actors.length;
    this.activeLabels = count;
    this.people.count = count;
    this.legs.count = count;
    this.heads.count = count;
    if (this.people.instanceColor) this.people.instanceColor.needsUpdate = true;

    // Deer are cell-bound and anonymous, so they pair up by list index. An
    // index shuffle (a deer dies mid-herd) reads as a huge jump and snaps.
    k = 0;
    for (const cell of v.deer) {
      if (k >= DEER_CAP) break;
      if (!inBounds(cell)) continue;
      const x = this.worldX(cell);
      const y = this.standY(cell) + 0.4;
      const z = this.worldZ(cell);
      let e = this.deerPose[k];
      if (e === undefined) {
        e = { x0: x, y0: y, z0: z, x1: x, y1: y, z1: z };
        this.deerPose[k] = e;
      }
      const jump = k >= this.deerCount || (e.x1 - x) ** 2 + (e.z1 - z) ** 2 > snapSq;
      e.x0 = jump ? x : e.x0 + (e.x1 - e.x0) * alpha;
      e.y0 = jump ? y : e.y0 + (e.y1 - e.y0) * alpha;
      e.z0 = jump ? z : e.z0 + (e.z1 - e.z0) * alpha;
      e.x1 = x;
      e.y1 = y;
      e.z1 = z;
      k++;
    }
    this.deerCount = k;
    this.deer.count = k;

    // Spread this step over however long the last one took to arrive, so the
    // tween self-tunes to the push rate (WebSocket ~90 ms, polling ~1 s).
    const gap = this.lastRecv === 0 ? 0 : now - this.lastRecv;
    this.lastRecv = now;
    this.tweenFrom = now;
    this.tweenTo = now + Math.min(MAX_TWEEN_MS, Math.max(MIN_TWEEN_MS, gap));
    this.settled = false;
    // Draw once immediately: counts just changed, and any instance that was
    // added by this state still holds a stale matrix.
    this.tween(now);
  }

  /** How far through the current tween wall-clock `now` sits, clamped 0..1. */
  private alphaAt(now: number): number {
    const span = this.tweenTo - this.tweenFrom;
    if (span <= 0) return 1;
    return Math.min(1, Math.max(0, (now - this.tweenFrom) / span));
  }

  /**
   * Writes every moving instance at its interpolated position. Called once per
   * animation frame; it is a no-op once the tween has run out.
   */
  private tween(now: number): void {
    const a = this.alphaAt(now);
    if (this.settled && a >= 1) return;
    this.settled = a >= 1;

    const selected = this.selectedId;
    let markerPlaced = false;
    let sickCount = 0;
    for (let i = 0; i < this.actors.length; i++) {
      const it = this.actors[i]!;
      const x = it.x0 + (it.x1 - it.x0) * a;
      const base = it.y0 + (it.y1 - it.y0) * a;
      const z = it.z0 + (it.z1 - it.z0) * a;
      // Everything that rides above a figure hangs off the top of its head,
      // which for a sleeper is 1.6 cells north of its feet instead of 4.2 up.
      let topY: number;
      let topZ: number;
      if (it.sleeping) {
        // Tipped a quarter turn: the body axis runs along -Z, centred on the
        // cell so a 4.2-long sleeper does not hang right off it.
        const y = base + SLEEP_H / 2;
        const feet = z + PERSON_H / 2;
        this.setBox(this.legs, i, x, y, feet - LEG_Y, true);
        this.setBox(this.people, i, x, y, feet - TORSO_Y, true);
        this.setBox(this.heads, i, x, y, feet - HEAD_Y, true);
        topY = base + SLEEP_H;
        topZ = feet - HEAD_Y;
      } else {
        this.setBox(this.legs, i, x, base + LEG_Y, z, false);
        this.setBox(this.people, i, x, base + TORSO_Y, z, false);
        this.setBox(this.heads, i, x, base + HEAD_Y, z, false);
        topY = base + PERSON_H;
        topZ = z;
      }
      if (it.p.sick) this.setBox(this.sick, sickCount++, x, topY + 0.5, topZ, false);
      const label = this.labels[i];
      if (label) label.obj.position.set(x, topY + 1.8, topZ);
      if (it.p.id === selected) {
        this.marker.position.set(x, topY + (it.p.sick ? 1.4 : 0.7), topZ);
        markerPlaced = true;
      }
    }
    this.marker.visible = markerPlaced;
    this.sick.count = sickCount;

    for (let k = 0; k < this.deerCount; k++) {
      const e = this.deerPose[k]!;
      this.setBox(
        this.deer,
        k,
        e.x0 + (e.x1 - e.x0) * a,
        e.y0 + (e.y1 - e.y0) * a,
        e.z0 + (e.z1 - e.z0) * a,
        false,
      );
    }

    this.legs.instanceMatrix.needsUpdate = true;
    this.people.instanceMatrix.needsUpdate = true;
    this.heads.instanceMatrix.needsUpdate = true;
    this.sick.instanceMatrix.needsUpdate = true;
    this.deer.instanceMatrix.needsUpdate = true;
    this.boundsDirty = true;
  }

  /** One instance matrix. `compose` because a sleeper carries a rotation. */
  private setBox(
    mesh: InstancedMesh,
    i: number,
    x: number,
    y: number,
    z: number,
    lying: boolean,
  ): void {
    this.vec.set(x, y, z);
    this.mat.compose(this.vec, lying ? LYING : UPRIGHT, UNIT);
    mesh.setMatrixAt(i, this.mat);
  }

  /** Floating "what am I doing" tag above each person (hidden when far). */
  private setLabel(i: number, p: Person): void {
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
    entry.obj.visible = true;
  }

  setSelected(id: number | null): void {
    this.selectedId = id;
    // The marker is placed inside the tween; make sure one more runs.
    this.settled = false;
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
    // Picking tests the cached instance bounding sphere first, so it has to be
    // recomputed after the crowd moves — lazily, not once per frame.
    if (this.boundsDirty) {
      this.people.computeBoundingSphere();
      this.heads.computeBoundingSphere();
      this.boundsDirty = false;
    }
    this.raycaster.setFromCamera(this.pointer, this.camera);
    const hits = this.raycaster.intersectObjects([this.people, this.heads], false);
    const id = hits[0]?.instanceId;
    this.onPick(id === undefined ? null : (this.actors[id]?.p ?? null));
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
