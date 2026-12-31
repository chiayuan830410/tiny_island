//! Observer server: the world steps in its own thread; viewers get a JSON
//! view every sim-day over WebSocket (or by polling). Watch-only — there is
//! deliberately no endpoint that can touch the world (SPEC §10), only
//! playback speed and pause.

use crate::db::Db;
use axum::extract::ws::{Message, WebSocket};
use axum::extract::{Query, State, WebSocketUpgrade};
use axum::response::IntoResponse;
use axum::routing::get;
use axum::Router;
use serde::Serialize;
use sim::config::Config;
use sim::people::{FieldState, Goal};
use sim::world::World;
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use tower_http::services::ServeDir;

#[derive(Serialize, Clone)]
struct VPerson {
    id: u32,
    tribe: u8,
    x: f32,
    y: f32,
    age: f32,
    female: bool,
    goal: String,
    sick: bool,
    thirst: f32,
    hunger: f32,
    /// Today's activity log: (hour, goal).
    today: Vec<(u8, String)>,
}

#[derive(Serialize, Clone)]
struct VTribe {
    camp: u32,
    pop: u32,
    rice: f32,
    tuber: f32,
    fish: f32,
    meat: f32,
    wild: f32,
}

#[derive(Serialize, Clone)]
struct VEvent {
    t: u64,
    kind: String,
    person: u32,
    detail: String,
}

#[derive(Serialize, Clone)]
struct VActor {
    id: u32,
    name: String,
    x: f32,
    z: f32,
    act: String,
    say: String,
    sleeping: bool,
    sick: bool,
    held: Vec<String>,
}

#[derive(Serialize, Clone)]
struct ViewState {
    clock_h: u64,
    clock_min: u64,
    year: u64,
    doy: usize,
    rain_mm: f64,
    temp_c: f64,
    wind_ms: f64,
    typhoon: bool,
    water: Vec<(u32, f32)>,
    people: Vec<VPerson>,
    actors: Vec<VActor>,
    ground_items: Vec<(f32, f32, String, u64)>,
    fires: Vec<(f32, f32, bool, u64)>,
    tree_updates: Vec<(u64, bool, f32)>,
    speech_tail: Vec<(u64, String, String)>,
    deer: Vec<u32>,
    tribes: Vec<VTribe>,
    fields: Vec<(u32, u8)>,
    grass_t: f64,
    pop_curve: Vec<u32>,
    deer_curve: Vec<u32>,
    events_tail: Vec<VEvent>,
    paused: bool,
    mins_per_sec: u64,
}

struct Shared {
    latest: tokio::sync::watch::Sender<String>,
    meta_json: String,
    trees_json: String,
    paused: AtomicBool,
    mins_per_sec: AtomicU64,
}

fn goal_str(g: Goal) -> String {
    format!("{g:?}")
}

fn build_view(
    w: &World,
    pop_curve: &[u32],
    deer_curve: &[u32],
    paused: bool,
    mps: u64,
) -> ViewState {
        let mut water = Vec::new();
    for &iu in &w.terrain.by_elev_desc {
        let i = iu as usize;
        // Streams/lake only (>6 mm): rain-hour puddles would balloon the
        // payload to all 66k land cells and stall the viewer.
        if w.hydro.surface[i] > 0.006 {
            water.push((iu, w.hydro.surface[i] as f32));
        }
    }
    let people = w
        .people
        .persons
        .iter()
        .filter(|p| p.body.alive)
        .map(|p| VPerson {
            id: p.id,
            tribe: p.tribe,
            x: p.fx as f32,
            y: p.fz as f32,
            age: p.body.age_years() as f32,
            female: p.body.female,
            goal: goal_str(p.goal),
            sick: p.body.pathogen > 1.0,
            thirst: p.body.thirst_feel() as f32,
            hunger: p.body.hunger_feel(&w.cfg.people.body) as f32,
            today: p.today.iter().map(|(h, g)| (*h, goal_str(*g))).collect(),
        })
        .collect();
    let tribes = w
        .people
        .tribes
        .iter()
        .map(|t| VTribe {
            camp: t.camp,
            pop: t.alive,
            rice: t.store.rice_kg as f32,
            tuber: t.store.tuber_kg as f32,
            fish: t.store.fish_kg as f32,
            meat: t.store.meat_kg as f32,
            wild: t.store.wild_kg as f32,
        })
        .collect();
    let fields = w
        .people
        .fields
        .iter()
        .map(|f| {
            let s = match f.state {
                FieldState::Fallow => 0u8,
                FieldState::Tilling { .. } => 1,
                FieldState::Tilled => 2,
                FieldState::Planted { .. } => 3,
                FieldState::Ready { .. } => 4,
            };
            (f.cell, s)
        })
        .collect();
    let actors_v: Vec<VActor> = w
        .actors
        .list
        .iter()
        .filter(|a| a.body.alive)
        .map(|a| VActor {
            id: a.id,
            name: a.name.clone(),
            x: a.x as f32,
            z: a.z as f32,
            act: sim::actors::act_phrase_pub(&a.act),
            say: match &a.act {
                sim::actors::Act::Speak { text, .. } => text.clone(),
                _ => String::new(),
            },
            sleeping: matches!(a.act, sim::actors::Act::Sleep),
            sick: a.body.pathogen > 1.0,
            held: a
                .held
                .iter()
                .filter_map(|&iid| w.entities.item(iid))
                .map(|i| sim::actors::item_name(i.kind).to_string())
                .collect(),
        })
        .collect();
    let ground_items: Vec<(f32, f32, String, u64)> = w
        .entities
        .items
        .iter()
        .filter_map(|i| match i.place {
            sim::entity::ItemPlace::Ground { x, z } => {
                Some((x as f32, z as f32, sim::actors::item_name(i.kind).to_string(), i.id))
            }
            _ => None,
        })
        .collect();
    let fires_v: Vec<(f32, f32, bool, u64)> = w
        .entities
        .fires
        .iter()
        .map(|f| (f.x as f32, f.z as f32, f.lit, f.id))
        .collect();
    let tree_updates: Vec<(u64, bool, f32)> = w
        .entities
        .trees
        .iter()
        .filter(|t| !t.standing || t.chop > 0.001)
        .map(|t| (t.id, t.standing, t.chop.min(1.0) as f32))
        .collect();
    let speech_tail: Vec<(u64, String, String)> = w
        .actors
        .speech_log
        .iter()
        .rev()
        .take(12)
        .map(|e| (e.clock_min, e.speaker.clone(), e.text.clone()))
        .collect();

    let mut events_tail: Vec<VEvent> = Vec::new();
    for d in w.people.deaths.iter().rev().take(25) {
        events_tail.push(VEvent {
            t: d.clock_h,
            kind: "death".into(),
            person: d.person,
            detail: format!("{} ({:.0}y)", d.cause, d.age_years),
        });
    }
    for b in w.people.births_log.iter().rev().take(25) {
        events_tail.push(VEvent {
            t: b.clock_h,
            kind: "birth".into(),
            person: b.person,
            detail: format!("tribe {}", b.tribe),
        });
    }
    events_tail.sort_by(|a, b| b.t.cmp(&a.t));
    events_tail.truncate(30);

    ViewState {
        clock_h: w.clock_h(),
        clock_min: w.clock_min,
        year: w.sim_year(),
        doy: w.doy(),
        rain_mm: w.today.rain_mm,
        temp_c: w.today.temp_c,
        wind_ms: w.today.wind_ms,
        typhoon: w.today.typhoon,
        water,
        people,
        actors: actors_v,
        ground_items,
        fires: fires_v,
        tree_updates,
        speech_tail,
        deer: w.eco.deer.iter().map(|d| d.pos).collect(),
        tribes,
        fields,
        grass_t: w.eco.grass_total_t(&w.terrain),
        pop_curve: pop_curve.to_vec(),
        deer_curve: deer_curve.to_vec(),
        events_tail,
        paused,
        mins_per_sec: mps,
    }
}

pub fn run(
    cfg: Config,
    seed: u64,
    db_path: Option<String>,
    port: u16,
    start_day: u64,
    default_mps: u64,
    slice: bool,
    brain: Option<Box<dyn crate::brain::Brain + Send>>,
    max_calls: u64,
) {
    // Build or resume the world.
    let world = match &db_path {
        Some(p) if std::path::Path::new(p).exists() => {
            let store = Db::open(p);
            match store.last_snapshot() {
                Some(blob) => {
                    let snap = sim::save::Snapshot::from_bytes(&blob).expect("decode snapshot");
                    println!("resuming from sim-year {}", snap.clock_min / 60 / 8760);
                    World::from_snapshot(cfg, snap)
                }
                None => World::new(cfg, seed),
            }
        }
        _ => World::new(cfg, seed),
    };
    // Optionally fast-forward the empty pre-landing island so the viewer
    // starts right where the story does.
    let mut world = world;
    if world.clock_min == 0 && start_day > 0 {
        for _ in 0..start_day * 24 {
            world.step_hour();
        }
        println!("fast-forwarded to day {start_day}");
    }
    let mut world = world;
    if slice {
        world.spawn_slice_actors();
        // 上岸時刻＝清晨六點（記憶寫的是「今天清晨上岸」）。
        for _ in 0..6 * 60 {
            world.step_minute();
        }
        println!("切片模式：{} 位角色已上岸（清晨）", world.actors.list.len());
    }
    let world = world;

    #[derive(Serialize)]
    struct Meta<'a> {
        n: usize,
        cell_m: f64,
        elev: Vec<f32>,
        zone: &'a [u8],
    }
    let meta_json = serde_json::to_string(&Meta {
        n: world.terrain.n,
        cell_m: world.terrain.cell_m,
        elev: world.terrain.elev.iter().map(|&e| e as f32).collect(),
        zone: &world.terrain.zone,
    })
    .unwrap();

    #[derive(Serialize)]
    struct TreeStatic {
        id: u64,
        x: f32,
        z: f32,
        sp: u8,
        d: f32,
    }
    let trees_json = serde_json::to_string(
        &world
            .entities
            .trees
            .iter()
            .map(|t| TreeStatic {
                id: t.id,
                x: t.x as f32,
                z: t.z as f32,
                sp: match t.species {
                    sim::entity::TreeSpecies::Hardwood => 0,
                    sim::entity::TreeSpecies::Fruit => 1,
                    sim::entity::TreeSpecies::Bamboo => 2,
                },
                d: t.diameter_cm as f32,
            })
            .collect::<Vec<_>>(),
    )
    .unwrap();

    let (tx, _rx) = tokio::sync::watch::channel(String::from("{}"));
    let shared = Arc::new(Shared {
        latest: tx,
        meta_json,
        trees_json,
        paused: AtomicBool::new(false),
        mins_per_sec: AtomicU64::new(default_mps.clamp(1, 1_000_000)),
    });

    // Sim thread: owns the world exclusively.
    {
        let shared = Arc::clone(&shared);
        std::thread::spawn(move || sim_loop(world, shared, db_path, brain, max_calls));
    }

    // HTTP server.
    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async move {
        let app = Router::new()
            .route("/api/meta", get(meta))
            .route("/api/trees", get(trees))
            .route("/api/state", get(state_now))
            .route("/api/control", get(control))
            .route("/ws", get(ws_upgrade))
            .fallback_service(ServeDir::new("web/dist"))
            .with_state(shared);
        let addr = format!("0.0.0.0:{port}");
        println!("observer on http://localhost:{port}");
        let listener = tokio::net::TcpListener::bind(&addr).await.unwrap();
        axum::serve(listener, app).await.unwrap();
    });
}

fn sim_loop(
    mut world: World,
    shared: Arc<Shared>,
    db_path: Option<String>,
    mut brain: Option<Box<dyn crate::brain::Brain + Send>>,
    max_calls: u64,
) {
    let mut calls_made: u64 = 0;
    let system_template =
        std::fs::read_to_string("data/prompts/character_system.txt").unwrap_or_default();
    let store = db_path.map(|p| Db::open(&p));
    if let Some(s) = &store {
        s.put_meta("seed", &world.seed.to_string());
    }
    let mut pop_curve: Vec<u32> = Vec::new();
    let mut deer_curve: Vec<u32> = Vec::new();
    let mut logged_deaths = world.people.deaths.len();
    let mut logged_births = world.people.births_log.len();
    let mut last_push = std::time::Instant::now() - std::time::Duration::from_secs(1);
    loop {
        let paused = shared.paused.load(Ordering::Relaxed);
        let mps = shared.mins_per_sec.load(Ordering::Relaxed).clamp(1, 1_000_000);
        if paused {
            std::thread::sleep(std::time::Duration::from_millis(100));
            let view = build_view(&world, &pop_curve, &deer_curve, true, mps);
            shared.latest.send_replace(serde_json::to_string(&view).unwrap());
            continue;
        }
        // Step sim-minutes for ~one push interval, pacing to the requested
        // speed, then publish the current state (so slow playback shows
        // every walked step, and fast playback stays smooth).
        let t0 = std::time::Instant::now();
        let step_budget = ((mps as f64) * 0.09).ceil() as u64; // ~90 ms worth
        for _ in 0..step_budget.max(1) {
            world.step_minute();
            // 有人需要決定：世界時間凍結，等模型回覆（SPEC §6）。
            if let Some(b) = brain.as_mut() {
                let wakes = world.actors.pending_wakes();
                for aid in wakes {
                    if calls_made >= max_calls {
                        continue; // 上限到了：角色維持待決狀態，世界照走物理
                    }
                    let name = world.actors.list[aid as usize].name.clone();
                    let wake_reason = world.actors.list[aid as usize]
                        .wake
                        .clone()
                        .unwrap_or_default();
                    let snap = world.actors.snapshot_json(
                        &world.cfg,
                        &world.terrain,
                        &world.hydro,
                        &world.entities,
                        aid,
                        world.clock_min,
                        &world.today,
                    );
                    let snap_str = serde_json::to_string_pretty(&snap).unwrap();
                    let sys = system_template.replace("{NAME}", &name);
                    calls_made += 1;
                    let t_call = std::time::Instant::now();
                    match b.decide(&name, &sys, &snap_str) {
                        Ok(reply) => {
                            println!(
                                "[{}] {}（{}）→ {} {} ｜{}ms ${:.4}",
                                world.clock_min,
                                name,
                                wake_reason,
                                reply.intent.action,
                                reply.intent.target,
                                reply.duration_ms,
                                reply.cost_usd
                            );
                            log_call(&name, world.clock_min, &wake_reason, &snap_str, &reply);
                            world.actors.apply_intent(
                                &world.cfg,
                                &world.terrain,
                                &world.hydro,
                                &world.entities,
                                aid,
                                &reply.intent,
                                world.clock_min,
                            );
                        }
                        Err(e) => {
                            eprintln!(
                                "[{}] {} 腦呼叫失敗（{}ms）：{}",
                                world.clock_min,
                                name,
                                t_call.elapsed().as_millis(),
                                e
                            );
                            // 失敗不視為角色「沒反應」：保留待決，下一輪重試。
                            std::thread::sleep(std::time::Duration::from_secs(2));
                        }
                    }
                }
            }
            if world.clock_min % (sim::world::HOURS_PER_YEAR * 60) == 0 {
                pop_curve.push(world.people.alive_count() as u32);
                deer_curve.push(world.eco.deer.len() as u32);
                if let Some(s) = &store {
                    for d in &world.people.deaths[logged_deaths..] {
                        s.add_event(
                            d.clock_h,
                            "death",
                            d.person as i64,
                            -1,
                            &format!("{{\"cause\":\"{}\"}}", d.cause),
                        );
                    }
                    logged_deaths = world.people.deaths.len();
                    for b in &world.people.births_log[logged_births..] {
                        s.add_event(b.clock_h, "birth", b.person as i64, b.tribe as i64, "{}");
                    }
                    logged_births = world.people.births_log.len();
                    s.save_snapshot(
                        world.sim_year(),
                        world.clock_h(),
                        &world.snapshot().to_bytes(),
                    );
                }
            }
        }
        if last_push.elapsed().as_millis() >= 85 {
            let view = build_view(&world, &pop_curve, &deer_curve, false, mps);
            shared.latest.send_replace(serde_json::to_string(&view).unwrap());
            last_push = std::time::Instant::now();
        }
        let budget =
            std::time::Duration::from_secs_f64(step_budget.max(1) as f64 / mps as f64);
        if let Some(rest) = budget.checked_sub(t0.elapsed()) {
            std::thread::sleep(rest);
        }
    }
}

fn log_call(name: &str, clock_min: u64, wake: &str, snap: &str, reply: &crate::brain::BrainReply) {
    std::fs::create_dir_all("runs").ok();
    let rec = serde_json::json!({
        "clock_min": clock_min, "actor": name, "wake": wake,
        "action": reply.intent.action, "target": reply.intent.target,
        "say": reply.intent.say, "reason": reply.intent.reason,
        "remember": reply.intent.remember,
        "duration_ms": reply.duration_ms, "cost_usd": reply.cost_usd,
        "snapshot": snap,
    });
    use std::io::Write;
    if let Ok(mut f) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open("runs/slice_calls.jsonl")
    {
        writeln!(f, "{rec}").ok();
    }
}

async fn meta(State(s): State<Arc<Shared>>) -> impl IntoResponse {
    ([("content-type", "application/json")], s.meta_json.clone())
}

async fn trees(State(s): State<Arc<Shared>>) -> impl IntoResponse {
    ([("content-type", "application/json")], s.trees_json.clone())
}

async fn state_now(State(s): State<Arc<Shared>>) -> impl IntoResponse {
    let v = s.latest.borrow().clone();
    ([("content-type", "application/json")], v)
}

async fn control(
    State(s): State<Arc<Shared>>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    if let Some(p) = q.get("pause") {
        s.paused.store(p == "1", Ordering::Relaxed);
    }
    if let Some(m) = q.get("mps").and_then(|v| v.parse::<u64>().ok()) {
        s.mins_per_sec.store(m.clamp(1, 1_000_000), Ordering::Relaxed);
    }
    if let Some(h) = q.get("hps").and_then(|v| v.parse::<u64>().ok()) {
        s.mins_per_sec
            .store((h * 60).clamp(1, 1_000_000), Ordering::Relaxed);
    }
    "ok"
}

async fn ws_upgrade(ws: WebSocketUpgrade, State(s): State<Arc<Shared>>) -> impl IntoResponse {
    ws.on_upgrade(move |sock| ws_stream(sock, s))
}

async fn ws_stream(mut sock: WebSocket, s: Arc<Shared>) {
    let mut rx = s.latest.subscribe();
    loop {
        if rx.changed().await.is_err() {
            break;
        }
        let msg = rx.borrow_and_update().clone();
        if sock.send(Message::Text(msg)).await.is_err() {
            break;
        }
    }
}
