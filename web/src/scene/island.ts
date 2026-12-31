import {
  AmbientLight,
  BoxGeometry,
  Color,
  DirectionalLight,
  DoubleSide,
  InstancedMesh,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  MeshLambertMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  PointLight,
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
import type { Actor, Meta, TreeStatic, ViewState } from '../types';
import {
  actorColor,
  DEER_COLOR,
  FIELD_COLORS,
  FIRE_LIT,
  FIRE_OUT,
  itemColor,
  SEA_SURFACE,
  SELECT_COLOR,
  SICK_COLOR,
  SKY,
  WATER_COLOR,
} from './colors';
import { buildTerrain, type Terrain } from './terrain';
import { TreeLayer } from './trees';

/**
 * The whole map view: one baked terrain mesh, one sea sheet, two instanced
 * meshes for the forest, and a handful more for everything that moves. Each
 * `ViewState` only rewrites instance matrices and colours; nothing is allocated
 * or rebuilt per frame.
 */

/**
 * Instance caps. Water and deer follow the agreed budget; fields got raised
 * from 4000 because a live island already publishes ~14k tilled cells and
 * truncating two thirds of the farmland is exactly the kind of silent hole this
 * view exists to avoid. An instance costs ~76 bytes, so the headroom is free.
 */
const WATER_CAP = 20000;
const FIELD_CAP = 20000;
/** The object-level world runs a couple of named characters, not a population. */
const ACTOR_CAP = 256;
const DEER_CAP = 4000;
/** Agreed budget for loose items; the sim can strew more than is readable. */
const ITEM_CAP = 500;
const FIRE_CAP = 256;
/** Fires past this many are drawn as boxes but cast no light (uniform budget). */
const FIRE_LIGHTS = 8;
/**
 * Candela for a lit fire. Three's Lambert BRDF divides by PI and the light
 * decays as 1/d^1.6, so 40 puts the ground two cells away at roughly three
 * times full sun (a blown-out hot spot, which is what a fire should look like)
 * and fades to a readable warm tint by eight cells out.
 */
const FIRE_INTENSITY = 40;
/** Beyond this many cells a fire contributes nothing and is cut off. */
const FIRE_RANGE = 26;
const FIRE_DECAY = 1.6;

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
const X_AXIS = new Vector3(1, 0, 0);
/** A chopping figure rocks this far forward and back, at this rate. */
const CHOP_TILT = (15 * Math.PI) / 180;
const CHOP_HZ = 0.5;
/** Radians of phase per millisecond, for the chop rock. */
const CHOP_OMEGA = 2 * Math.PI * CHOP_HZ * 0.001;
/** The sim writes `act` in Chinese already; this is the chopping phrase. */
const CHOP_MARK = '砍';
/** Camera distance that frames the whole island, as a multiple of the grid. */
const HOME_DISTANCE = 1.35;
/** Camera distance used when framing the characters instead of the island. */
const ACTOR_DISTANCE = 120;
const MIN_DISTANCE = 30;
const MAX_DISTANCE = 900;
/** Hide the floating item labels beyond this camera distance. */
const LABEL_DISTANCE = 230;
/**
 * Ground-item names only appear this close, and only this many at once. The
 * range comfortably covers `ACTOR_DISTANCE`, so the pile of logs the two have
 * just cut is named from the opening shot rather than only after a zoom.
 */
const ITEM_LABEL_DISTANCE = 140;
const ITEM_LABEL_MAX = 24;
/** Re-pick which items are labelled at most this often (ms). */
const ITEM_LABEL_INTERVAL = 160;
/** A pointer that travels further than this is a camera drag, not a click. */
const CLICK_SLOP_PX = 5;
/** Throttle for the hover raycast over loose items (ms). */
const HOVER_INTERVAL = 80;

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

/** One drawn character: the wire record plus its tween endpoints. */
interface Figure extends Pose {
  a: Actor;
  sleeping: boolean;
  chopping: boolean;
}

/** The DOM bits of one character's floating tag. */
interface ActorTag {
  obj: CSS2DObject;
  name: HTMLDivElement;
  act: HTMLDivElement;
  bubble: HTMLDivElement;
}

export interface IslandSceneOptions {
  meta: Meta;
  onPick: (actor: Actor | null) => void;
  /** Fired when the view mode changes (e.g. Esc leaves first-person). */
  onMode: (mode: ViewMode) => void;
}

/** Fly-mode speeds, world units per second (1 unit = one 10 m cell). */
const FLY_SPEED = 28;
const FLY_VERTICAL = 20;
/** Fly camera keeps at least this far above the ground. */
const EYE_CLEARANCE = 3;

export class IslandScene {
  private readonly meta: Meta;
  private readonly onPick: (a: Actor | null) => void;
  private readonly terrain: Terrain;

  private readonly scene = new Scene();
  private readonly camera: PerspectiveCamera;
  private renderer: WebGLRenderer | null = null;
  private controls: OrbitControls | null = null;

  private readonly water: InstancedMesh;
  private readonly fields: InstancedMesh;
  private readonly torsos: InstancedMesh; // actor-coloured
  private readonly legs: InstancedMesh;
  private readonly heads: InstancedMesh;
  private readonly sick: InstancedMesh;
  private readonly deer: InstancedMesh;
  private readonly items: InstancedMesh;
  private readonly fires: InstancedMesh;
  private readonly fireLights: PointLight[] = [];
  private readonly marker: Mesh;
  private readonly ground: Mesh;
  /** Built once `/api/trees` lands; the island is drawable without it. */
  private trees: TreeLayer | null = null;
  private labelRenderer: CSS2DRenderer | null = null;
  private readonly tags: ActorTag[] = [];
  private readonly itemLabels: { obj: CSS2DObject; el: HTMLDivElement }[] = [];

  /** instanceId -> figure, so a raycast hit can be turned back into data. */
  private readonly figures: Figure[] = [];
  /** Last drawn world position per actor id; pairs the next state up by id. */
  private readonly lastPos = new Map<number, { x: number; y: number; z: number }>();
  /** Deer carry no id on the wire, so their poses pair up by list index. */
  private readonly deerPose: Pose[] = [];
  private deerCount = 0;
  /** Loose items, flattened so the label picker can scan them cheaply. */
  private readonly itemX = new Float32Array(ITEM_CAP);
  private readonly itemY = new Float32Array(ITEM_CAP);
  private readonly itemZ = new Float32Array(ITEM_CAP);
  private readonly itemName: string[] = [];
  private itemCount = 0;
  /** Item index under the pointer, or -1; always labelled while hovered. */
  private hoverItem = -1;
  private lastHoverAt = 0;
  private lastItemLabelAt = 0;
  /** Tween window (performance.now) and the sim clock it came with. */
  private tweenFrom = 0;
  private tweenTo = 0;
  private lastRecv = 0;
  private lastClockMin = 0;
  /** True once the current tween has been drawn at alpha 1; stops re-writing. */
  private settled = false;
  /** Figure matrices moved, so the cached picking bounds are stale. */
  private boundsDirty = true;
  /** The item list was rewritten, so its hover bounds are stale. */
  private itemBoundsDirty = true;
  /** The opening camera move has been made (or the user pre-empted it). */
  private homed = false;
  /** True while at least one figure is mid-chop, so the rock keeps animating. */
  private anyChopping = false;

  private readonly raycaster = new Raycaster();
  private readonly pointer = new Vector2();
  private readonly hoverPointer = new Vector2();
  private hoverPending = false;
  private readonly mat = new Matrix4();
  private readonly vec = new Vector3();
  private readonly off = new Vector3();
  private readonly tilt = new Quaternion();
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
  private activeTags = 0;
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
    this.torsos = this.instanced(
      new BoxGeometry(1.3, TORSO_H, 0.9),
      ACTOR_CAP,
      { flatShading: true },
      true,
    );
    this.legs = this.instanced(new BoxGeometry(1.1, LEG_H, 0.8), ACTOR_CAP, {
      color: LEG_COLOR,
      flatShading: true,
    });
    this.heads = this.instanced(new BoxGeometry(HEAD, HEAD, HEAD), ACTOR_CAP, {
      color: SKIN_COLOR,
      flatShading: true,
    });
    this.sick = this.instanced(new BoxGeometry(0.6, 0.6, 0.6), ACTOR_CAP, {
      color: SICK_COLOR,
      flatShading: true,
    });
    this.deer = this.instanced(new BoxGeometry(0.8, 0.8, 1.3), DEER_CAP, {
      color: DEER_COLOR,
      flatShading: true,
    });
    this.items = this.instanced(
      new BoxGeometry(0.75, 0.5, 0.75),
      ITEM_CAP,
      { flatShading: true },
      true,
    );

    // Fires are unlit on purpose: a flame is a light source, so shading it by
    // the sun would make the one thing that glows read as a dull brown box.
    this.fires = new InstancedMesh(
      new BoxGeometry(1, 1, 1),
      new MeshBasicMaterial({}),
      FIRE_CAP,
    );
    this.fires.count = 0;
    this.fires.frustumCulled = false;
    this.fires.setColorAt(0, this.colour.setHex(FIRE_LIT));
    this.scene.add(this.fires);
    for (let i = 0; i < FIRE_LIGHTS; i++) {
      const light = new PointLight(FIRE_LIT, 0, FIRE_RANGE, FIRE_DECAY);
      light.visible = false;
      this.fireLights.push(light);
      this.scene.add(light);
    }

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
    renderer.domElement.addEventListener('pointermove', this.onPointerMove);
    renderer.domElement.addEventListener('pointerleave', this.onPointerLeave);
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
      if (this.hoverPending) this.resolveHover();
      this.renderer?.render(this.scene, this.camera);

      const lr = this.labelRenderer;
      if (lr) {
        // Names ride along permanently — there are two of them. Only the item
        // tags get culled, since 500 of them would paper over the island; they
        // are off entirely while the camera is still up at map height.
        const nearEnough =
          this.mode === 'fly' ||
          (this.controls !== null &&
            this.camera.position.distanceTo(this.controls.target) < LABEL_DISTANCE);
        let any = false;
        for (let i = 0; i < this.tags.length; i++) {
          const show = i < this.activeTags;
          this.tags[i]!.obj.visible = show;
          any = any || show;
        }
        if (now - this.lastItemLabelAt > ITEM_LABEL_INTERVAL) {
          this.lastItemLabelAt = now;
          this.placeItemLabels(nearEnough);
        }
        for (const L of this.itemLabels) any = any || L.obj.visible;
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
    canvas?.removeEventListener('pointermove', this.onPointerMove);
    canvas?.removeEventListener('pointerleave', this.onPointerLeave);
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
    this.trees?.dispose();
    this.trees = null;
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

  /**
   * Frame the characters: with two agents on a 1000-cell island the whole-island
   * view shows nothing, so this is the opening shot once a state arrives, and
   * stays available as a button afterwards.
   */
  focusActors(): boolean {
    if (this.figures.length === 0) return false;
    let x = 0;
    let y = 0;
    let z = 0;
    for (const f of this.figures) {
      x += f.x1;
      y += f.y1;
      z += f.z1;
    }
    const k = this.figures.length;
    this.frameOn(x / k, y / k, z / k, ACTOR_DISTANCE);
    return true;
  }

  /** Point the orbit camera at a spot, from the same south-easterly pitch. */
  private frameOn(x: number, y: number, z: number, distance: number): void {
    const d = Math.min(MAX_DISTANCE, Math.max(MIN_DISTANCE, distance));
    this.camera.position.set(x + d * 0.45, y + d * 0.72, z + d * 0.45);
    if (this.controls) {
      this.controls.target.set(x, y, z);
      this.controls.update();
    } else {
      this.camera.lookAt(x, y, z);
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

  /** Top of the terrain under a continuous grid position. */
  private standYAt(gridX: number, gridZ: number): number {
    const cx = Math.round(gridX);
    const cz = Math.round(gridZ);
    if (cx < 0 || cz < 0 || cx >= this.terrain.n || cz >= this.terrain.n) return 0;
    return this.standY(cz * this.terrain.n + cx);
  }

  /**
   * The forest, handed over once `/api/trees` resolves. Safe to call late: the
   * island renders without it and the trees simply pop in.
   */
  setTrees(trees: readonly TreeStatic[]): void {
    if (this.disposed || this.trees) return;
    this.trees = new TreeLayer(trees, this.terrain, this.scene);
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

    // Characters. Positions are continuous, so a state is a tween target, not
    // a place to teleport to: hand each figure off from wherever it is being
    // drawn this instant (`alpha` below) to where this state puts it, and let
    // the rAF loop walk it over.
    //
    // Two agents still manage to stand on the same cell (both at the fire, both
    // at the same tree), so co-located figures get spread on a golden-angle
    // spiral — purely visual, and grouped by the rounded cell now that the raw
    // coordinates are fractional.
    const now = performance.now();
    const alpha = this.alphaAt(now);
    const simDelta = Math.max(0, v.clock_min - this.lastClockMin);
    this.lastClockMin = v.clock_min;
    const snapSq = Math.max(MIN_SNAP_CELLS, MAX_CELLS_PER_MIN * simDelta) ** 2;

    // Freeze the current frame as the next tween's starting point, by id.
    this.lastPos.clear();
    for (const it of this.figures) {
      this.lastPos.set(it.a.id, {
        x: it.x0 + (it.x1 - it.x0) * alpha,
        y: it.y0 + (it.y1 - it.y0) * alpha,
        z: it.z0 + (it.z1 - it.z0) * alpha,
      });
    }

    this.figures.length = 0;
    this.anyChopping = false;
    const occupancy = new Map<number, number>();
    for (const a of v.actors) {
      if (this.figures.length >= ACTOR_CAP) break;
      const gx = Math.round(a.x);
      const gz = Math.round(a.z);
      const onMap = gx >= 0 && gz >= 0 && gx < this.terrain.n && gz < this.terrain.n;
      const cell = gz * this.terrain.n + gx;
      const base = onMap ? this.standY(cell) : 0;
      const j = occupancy.get(cell) ?? 0;
      occupancy.set(cell, j + 1);
      const angle = j * 2.399963;
      const radius = j === 0 ? 0 : 0.55 * Math.sqrt(j);
      const x = a.x - this.terrain.offset + radius * Math.cos(angle);
      const z = a.z - this.terrain.offset + radius * Math.sin(angle);
      // Someone newly landed, newly in range, or freshly teleported has no
      // believable previous position: start them at the target.
      const was = this.lastPos.get(a.id);
      const from = was && (was.x - x) ** 2 + (was.z - z) ** 2 <= snapSq ? was : null;
      const i = this.figures.length;
      const chopping = a.act.includes(CHOP_MARK);
      this.anyChopping = this.anyChopping || chopping;
      this.figures.push({
        a,
        sleeping: a.sleeping,
        chopping,
        x0: from ? from.x : x,
        y0: from ? from.y : base,
        z0: from ? from.z : z,
        x1: x,
        y1: base,
        z1: z,
      });
      this.torsos.setColorAt(i, this.colour.setHex(actorColor(a.id)));
      this.setTag(i, a);
    }
    const count = this.figures.length;
    this.activeTags = count;
    this.torsos.count = count;
    this.legs.count = count;
    this.heads.count = count;
    if (this.torsos.instanceColor) this.torsos.instanceColor.needsUpdate = true;

    // Loose items. Nothing on the ground moves, so these are plain matrices
    // written once per state; the name tags are picked separately by distance.
    k = 0;
    this.itemName.length = 0;
    for (const [ix, iz, name] of v.ground_items) {
      if (k >= ITEM_CAP) break;
      if (!Number.isFinite(ix) || !Number.isFinite(iz)) continue;
      const x = ix - this.terrain.offset;
      const z = iz - this.terrain.offset;
      const y = this.standYAt(ix, iz) + 0.25;
      this.mat.makeTranslation(x, y, z);
      this.items.setMatrixAt(k, this.mat);
      this.items.setColorAt(k, this.colour.setHex(itemColor(name)));
      this.itemX[k] = x;
      this.itemY[k] = y;
      this.itemZ[k] = z;
      this.itemName.push(name);
      k++;
    }
    this.itemCount = k;
    this.items.count = k;
    this.items.instanceMatrix.needsUpdate = true;
    if (this.items.instanceColor) this.items.instanceColor.needsUpdate = true;
    this.itemBoundsDirty = true;
    if (this.hoverItem >= k) this.hoverItem = -1;

    // Fires: a glowing box, plus a real point light for the first few.
    k = 0;
    let litLights = 0;
    for (const [fx, fz, lit] of v.fires) {
      if (k >= FIRE_CAP) break;
      if (!Number.isFinite(fx) || !Number.isFinite(fz)) continue;
      const x = fx - this.terrain.offset;
      const z = fz - this.terrain.offset;
      const y = this.standYAt(fx, fz) + 0.5;
      this.mat.makeTranslation(x, y, z);
      this.fires.setMatrixAt(k, this.mat);
      this.fires.setColorAt(k, this.colour.setHex(lit ? FIRE_LIT : FIRE_OUT));
      k++;
      const light = this.fireLights[litLights];
      if (lit && light) {
        light.position.set(x, y + 1.4, z);
        light.intensity = FIRE_INTENSITY;
        light.visible = true;
        litLights++;
      }
    }
    this.fires.count = k;
    this.fires.instanceMatrix.needsUpdate = true;
    if (this.fires.instanceColor) this.fires.instanceColor.needsUpdate = true;
    for (let i = litLights; i < this.fireLights.length; i++) {
      const light = this.fireLights[i]!;
      light.visible = false;
      light.intensity = 0;
    }

    // Felled and part-chopped trees.
    this.trees?.setUpdates(v);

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

    // Opening shot: two characters on a 1000-cell island are invisible from the
    // whole-island view, so the first state that carries any gets framed.
    if (!this.homed && count > 0 && this.mode === 'orbit') {
      this.homed = true;
      this.focusActors();
    }
  }

  /** How far through the current tween wall-clock `now` sits, clamped 0..1. */
  private alphaAt(now: number): number {
    const span = this.tweenTo - this.tweenFrom;
    if (span <= 0) return 1;
    return Math.min(1, Math.max(0, (now - this.tweenFrom) / span));
  }

  /**
   * Writes every moving instance at its interpolated position. Called once per
   * animation frame; it is a no-op once the tween has run out and nothing is
   * mid-swing.
   */
  private tween(now: number): void {
    const a = this.alphaAt(now);
    if (this.settled && a >= 1 && !this.anyChopping) return;
    this.settled = a >= 1;

    // One shared swing phase: both agents chopping in sync is cheaper and reads
    // no worse than giving each its own offset.
    const swing = this.anyChopping ? Math.sin(now * CHOP_OMEGA) * CHOP_TILT : 0;

    const selected = this.selectedId;
    let markerPlaced = false;
    let sickCount = 0;
    for (let i = 0; i < this.figures.length; i++) {
      const it = this.figures[i]!;
      const x = it.x0 + (it.x1 - it.x0) * a;
      const base = it.y0 + (it.y1 - it.y0) * a;
      const z = it.z0 + (it.z1 - it.z0) * a;
      // Everything that rides above a figure hangs off the top of its head,
      // which for a sleeper is 1.6 cells north of its feet instead of 4.2 up.
      let topY: number;
      let topZ: number;
      if (it.sleeping) {
        // Tipped a quarter turn: the body axis runs along -Z, centred on the
        // cell so a 4.2-long sleeper does not hang right off it, and lifted by
        // half its own thickness so it rests on the ground.
        const y = base + SLEEP_H / 2;
        const feet = z + PERSON_H / 2;
        this.setBody(i, x, y, feet, LYING);
        topY = base + SLEEP_H;
        topZ = feet - HEAD_Y;
      } else {
        // A chopping figure rocks about its feet; everyone else stands still.
        const q = it.chopping ? this.tilt.setFromAxisAngle(X_AXIS, swing) : UPRIGHT;
        this.setBody(i, x, base, z, q);
        this.off.set(0, PERSON_H, 0).applyQuaternion(q);
        topY = base + this.off.y;
        topZ = z + this.off.z;
      }
      if (it.a.sick) this.setBox(this.sick, sickCount++, x, topY + 0.5, topZ);
      const tag = this.tags[i];
      if (tag) tag.obj.position.set(x, topY + 1.9, topZ);
      if (it.a.id === selected) {
        this.marker.position.set(x, topY + (it.a.sick ? 1.4 : 0.7), topZ);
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
      );
    }

    this.legs.instanceMatrix.needsUpdate = true;
    this.torsos.instanceMatrix.needsUpdate = true;
    this.heads.instanceMatrix.needsUpdate = true;
    this.sick.instanceMatrix.needsUpdate = true;
    this.deer.instanceMatrix.needsUpdate = true;
    this.boundsDirty = true;
  }

  /**
   * The three body boxes of figure `i`, as a rigid body rotated by `q` about
   * the point `(fx, fy, fz)` — the feet for a stander, the shoulder-height
   * centre line for a sleeper.
   */
  private setBody(i: number, fx: number, fy: number, fz: number, q: Quaternion): void {
    this.placeBox(this.legs, i, fx, fy, fz, LEG_Y, q);
    this.placeBox(this.torsos, i, fx, fy, fz, TORSO_Y, q);
    this.placeBox(this.heads, i, fx, fy, fz, HEAD_Y, q);
  }

  /** One body box, `up` units along the figure's own up-axis from the pivot. */
  private placeBox(
    mesh: InstancedMesh,
    i: number,
    fx: number,
    fy: number,
    fz: number,
    up: number,
    q: Quaternion,
  ): void {
    this.off.set(0, up, 0).applyQuaternion(q);
    this.vec.set(fx + this.off.x, fy + this.off.y, fz + this.off.z);
    this.mat.compose(this.vec, q, UNIT);
    mesh.setMatrixAt(i, this.mat);
  }

  /** One axis-aligned instance matrix. */
  private setBox(mesh: InstancedMesh, i: number, x: number, y: number, z: number): void {
    this.mat.makeTranslation(x, y, z);
    mesh.setMatrixAt(i, this.mat);
  }

  // --- labels --------------------------------------------------------------

  /**
   * Each character carries one floating tag: the name always, plus either the
   * line it is speaking (a bubble) or what it is doing. The bubble wins — a
   * sentence is the whole point of these two, and `act` repeats it anyway.
   */
  private setTag(i: number, a: Actor): void {
    let tag = this.tags[i];
    if (!tag) {
      const el = document.createElement('div');
      el.className = 'actor-tag';
      const name = document.createElement('div');
      name.className = 'actor-name';
      const bubble = document.createElement('div');
      bubble.className = 'actor-bubble';
      const act = document.createElement('div');
      act.className = 'actor-label';
      el.append(bubble, name, act);
      const obj = new CSS2DObject(el);
      this.scene.add(obj);
      tag = { obj, name, act, bubble };
      this.tags.push(tag);
    }
    const hex = `#${actorColor(a.id).toString(16).padStart(6, '0')}`;
    if (tag.name.textContent !== a.name) tag.name.textContent = a.name;
    tag.name.style.color = hex;
    const say = a.say.trim();
    if (say) {
      if (tag.bubble.textContent !== say) tag.bubble.textContent = say;
      tag.bubble.style.display = '';
      tag.act.style.display = 'none';
    } else {
      tag.bubble.style.display = 'none';
      tag.act.style.display = '';
      if (tag.act.textContent !== a.act) tag.act.textContent = a.act;
      tag.act.style.borderLeftColor = hex;
    }
    tag.obj.visible = true;
  }

  /**
   * Name the loose items worth naming: whatever the pointer is over, plus the
   * nearest few within reach of the camera. Runs a few times a second, not per
   * frame — it rewrites DOM text.
   */
  private placeItemLabels(enabled: boolean): void {
    const pool = this.itemLabels;
    let used = 0;
    if (enabled && this.itemCount > 0) {
      const cam = this.camera.position;
      const maxSq = ITEM_LABEL_DISTANCE * ITEM_LABEL_DISTANCE;
      // Collect (distance, index) for everything in range, nearest first. The
      // cap is small, so an insertion sort beats sorting the whole island.
      const near: { d: number; i: number }[] = [];
      for (let i = 0; i < this.itemCount; i++) {
        const dx = this.itemX[i]! - cam.x;
        const dy = this.itemY[i]! - cam.y;
        const dz = this.itemZ[i]! - cam.z;
        const d = dx * dx + dy * dy + dz * dz;
        if (d > maxSq && i !== this.hoverItem) continue;
        near.push({ d: i === this.hoverItem ? -1 : d, i });
      }
      near.sort((p, q) => p.d - q.d);
      for (const { i } of near) {
        if (used >= ITEM_LABEL_MAX) break;
        const name = this.itemName[i];
        if (name === undefined) continue;
        let L = pool[used];
        if (!L) {
          const el = document.createElement('div');
          el.className = 'item-label';
          const obj = new CSS2DObject(el);
          this.scene.add(obj);
          L = { obj, el };
          pool.push(L);
        }
        if (L.el.textContent !== name) L.el.textContent = name;
        L.obj.position.set(this.itemX[i]!, this.itemY[i]! + 0.6, this.itemZ[i]!);
        L.obj.visible = true;
        used++;
      }
    }
    for (let i = used; i < pool.length; i++) pool[i]!.obj.visible = false;
  }

  setSelected(id: number | null): void {
    this.selectedId = id;
    // The marker is placed inside the tween; make sure one more runs.
    this.settled = false;
  }

  // --- picking ------------------------------------------------------------

  private readonly onPointerDown = (e: PointerEvent): void => {
    this.downAt = { x: e.clientX, y: e.clientY };
    // The user is driving now; do not yank the camera when the first state
    // lands (the opening shot only gets to fire if it beats them to it).
    this.homed = true;
  };

  private readonly onPointerUp = (e: PointerEvent): void => {
    const down = this.downAt;
    this.downAt = null;
    if (!down || e.button !== 0) return;

    const canvas = this.renderer?.domElement;
    if (!canvas || this.torsos.count === 0) {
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
      this.torsos.computeBoundingSphere();
      this.heads.computeBoundingSphere();
      this.boundsDirty = false;
    }
    this.raycaster.setFromCamera(this.pointer, this.camera);
    const hits = this.raycaster.intersectObjects([this.torsos, this.heads], false);
    const id = hits[0]?.instanceId;
    this.onPick(id === undefined ? null : (this.figures[id]?.a ?? null));
  };

  /** Remember where the pointer is; the raycast happens in the rAF loop. */
  private readonly onPointerMove = (e: PointerEvent): void => {
    const canvas = this.renderer?.domElement;
    if (!canvas || this.mode === 'fly') return;
    const now = performance.now();
    if (now - this.lastHoverAt < HOVER_INTERVAL) return;
    this.lastHoverAt = now;
    const rect = canvas.getBoundingClientRect();
    this.hoverPointer.set(
      ((e.clientX - rect.left) / rect.width) * 2 - 1,
      -((e.clientY - rect.top) / rect.height) * 2 + 1,
    );
    this.hoverPending = true;
  };

  private readonly onPointerLeave = (): void => {
    this.hoverPending = false;
    this.hoverItem = -1;
  };

  /** Which loose item, if any, is under the pointer. */
  private resolveHover(): void {
    this.hoverPending = false;
    if (this.items.count === 0) {
      this.hoverItem = -1;
      return;
    }
    // Items never move within a state, but the whole list is rewritten every
    // push, so the cached sphere the raycast tests first goes stale with it.
    if (this.itemBoundsDirty) {
      this.items.computeBoundingSphere();
      this.itemBoundsDirty = false;
    }
    this.raycaster.setFromCamera(this.hoverPointer, this.camera);
    const hit = this.raycaster.intersectObject(this.items, false)[0];
    const next = hit?.instanceId ?? -1;
    if (next !== this.hoverItem) {
      this.hoverItem = next;
      // Make the new name appear on the next pass rather than up to 160 ms later.
      this.lastItemLabelAt = 0;
    }
  }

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
