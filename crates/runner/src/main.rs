mod brain;
mod db;
mod serve;

use sim::config::Config;
use sim::world::World;
use std::path::Path;
use std::time::Instant;

fn load_cfg() -> Config {
    let dir = std::env::var("ISLAND_DATA").unwrap_or_else(|_| "data".into());
    Config::load(Path::new(&dir)).expect("load config")
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let cmd = args.first().map(String::as_str).unwrap_or("help");
    let get = |name: &str, default: u64| -> u64 {
        args.iter()
            .position(|a| a == name)
            .and_then(|p| args.get(p + 1))
            .and_then(|v| v.parse().ok())
            .unwrap_or(default)
    };
    match cmd {
        "terrain" => {
            let cfg = load_cfg();
            let w = World::new(cfg, get("--seed", 1));
            print_map(&w);
            terrain_stats(&w);
        }
        "run" | "resume" => {
            let cfg = load_cfg();
            let years = get("--years", 2);
            let db_path = args
                .iter()
                .position(|a| a == "--db")
                .and_then(|p| args.get(p + 1))
                .cloned();
            let mut w = if cmd == "resume" {
                let path = db_path.clone().expect("resume needs --db");
                let store = db::Db::open(&path);
                let blob = store.last_snapshot().expect("no snapshot in db");
                let snap = sim::save::Snapshot::from_bytes(&blob).expect("decode");
                println!("resuming from year {}", snap.clock_min / 60 / 8760);
                World::from_snapshot(cfg, snap)
            } else {
                World::new(cfg, get("--seed", 1))
            };
            let store = db_path.as_deref().map(db::Db::open);
            if let Some(s) = &store {
                s.put_meta("seed", &w.seed.to_string());
            }
            let mut logged_deaths = w.people.deaths.len();
            let mut logged_births = w.people.births_log.len();
            println!("year | rain(m3) ocean biota | lake(m3) | deer | pop births deaths | food(t) | consErr | ms");
            for _ in 0..years {
                let l0 = w.hydro.ledger.clone();
                let t0 = Instant::now();
                w.step_year();
                let l1 = &w.hydro.ledger;
                let cell = w.terrain.cell_m * w.terrain.cell_m;
                let (lake_vol, lake_depth) = lake_stats(&w);
                let food_t: f64 = w
                    .people
                    .tribes
                    .iter()
                    .map(|tr| {
                        tr.store.rice_kg
                            + tr.store.tuber_kg
                            + tr.store.fish_kg
                            + tr.store.meat_kg
                            + tr.store.wild_kg
                    })
                    .sum::<f64>()
                    / 1000.0;
                println!(
                    "{:4} | {:9.0} {:8.0} {:7.0} | {:8.0} | {:4} | {:4} {:5} {:6} | {:6.1} | {:8.2e} | {:5}",
                    w.sim_year(),
                    (l1.rain_in - l0.rain_in) * cell,
                    (l1.ocean_out - l0.ocean_out) * cell,
                    (l1.biota_out - l0.biota_out) * cell,
                    lake_vol,
                    w.eco.deer.len(),
                    w.people.alive_count(),
                    w.people.births,
                    w.people.deaths.len(),
                    food_t,
                    w.hydro.conservation_error(&w.terrain),
                    t0.elapsed().as_millis(),
                );
                let _ = (lake_depth, stream_cells(&w));
                if let Some(s) = &store {
                    for d in &w.people.deaths[logged_deaths..] {
                        s.add_event(
                            d.clock_h,
                            "death",
                            d.person as i64,
                            -1,
                            &format!("{{\"cause\":\"{}\",\"age\":{:.1}}}", d.cause, d.age_years),
                        );
                    }
                    logged_deaths = w.people.deaths.len();
                    for b in &w.people.births_log[logged_births..] {
                        s.add_event(
                            b.clock_h,
                            "birth",
                            b.person as i64,
                            b.tribe as i64,
                            &format!("{{\"mother\":{}}}", b.mother),
                        );
                    }
                    logged_births = w.people.births_log.len();
                    s.save_snapshot(w.sim_year(), w.clock_h(), &w.snapshot().to_bytes());
                }
            }
            // Death causes.
            let mut causes: Vec<(String, usize)> = Vec::new();
            for d in &w.people.deaths {
                match causes.iter_mut().find(|(c, _)| *c == d.cause) {
                    Some((_, n)) => *n += 1,
                    None => causes.push((d.cause.clone(), 1)),
                }
            }
            causes.sort_by(|a, b| b.1.cmp(&a.1));
            println!("deaths by cause: {causes:?}");
            print_map(&w);
        }
        "serve" => {
            let cfg = load_cfg();
            let db_path = args
                .iter()
                .position(|a| a == "--db")
                .and_then(|p| args.get(p + 1))
                .cloned();
            serve::run(
                cfg,
                get("--seed", 1),
                db_path,
                get("--port", 8080) as u16,
                get("--start-day", 0),
                get("--mps", 1440),
                false,
                None,
                0,
            );
        }
        "slice" => {
            let cfg = load_cfg();
            let get_s = |name: &str, default: &str| -> String {
                args.iter()
                    .position(|a| a == name)
                    .and_then(|p| args.get(p + 1))
                    .cloned()
                    .unwrap_or_else(|| default.to_string())
            };
            let model = get_s("--model", "claude-haiku-5-5");
            let b: Box<dyn brain::Brain + Send> = if args.iter().any(|a| a == "--script-brain") {
                Box::new(brain::ScriptBrain::new())
            } else {
                Box::new(brain::ClaudeBridgeBrain::new("bridge".into(), model))
            };
            serve::run(
                cfg,
                get("--seed", 42),
                None,
                get("--port", 8080) as u16,
                get("--start-day", 99),
                get("--mps", 30),
                true,
                Some(b),
                get("--max-calls", 400),
            );
        }
        "slice-test" => {
            let cfg = load_cfg();
            let mut w = World::new(cfg, get("--seed", 42));
            for _ in 0..get("--start-day", 99) * 24 {
                w.step_hour();
            }
            w.spawn_slice_actors();
            let mut b = brain::ScriptBrain::new();
            for _ in 0..get("--minutes", 720) {
                w.step_minute();
                for aid in w.actors.pending_wakes() {
                    let today = w.today;
                    let snap = w.actors.snapshot_json(
                        &w.cfg, &w.terrain, &w.hydro, &w.entities, aid, w.clock_min, &today,
                    );
                    let name = w.actors.list[aid as usize].name.clone();
                    let wake = w.actors.list[aid as usize].wake.clone().unwrap_or_default();
                    let r = brain::Brain::decide(
                        &mut b,
                        &name,
                        "",
                        &serde_json::to_string(&snap).unwrap(),
                    )
                    .unwrap();
                    println!(
                        "{:02}:{:02} {}（{}）→ {} {}",
                        w.clock_min / 60 % 24,
                        w.clock_min % 60,
                        name,
                        wake,
                        r.intent.action,
                        r.intent.target
                    );
                    w.actors.apply_intent(
                        &w.cfg, &w.terrain, &w.hydro, &w.entities, aid, &r.intent, w.clock_min,
                    );
                }
            }
            let felled = w.entities.trees.iter().filter(|t| !t.standing).count();
            println!(
                "摘要：倒樹 {}、地上物 {}、發言 {}、存活 {}/2",
                felled,
                w.entities.items.iter().filter(|i| matches!(i.place, sim::entity::ItemPlace::Ground{..})).count(),
                w.actors.speech_log.len(),
                w.actors.alive()
            );
        }
        "batch" => {
            let seeds = get("--seeds", 8);
            let years = get("--years", 40);
            let threads = get("--threads", 8) as usize;
            let random_packs = args.iter().any(|a| a == "--random-packs");
            batch(seeds, years, threads, random_packs);
        }
        "debug-people" => {
            let cfg = load_cfg();
            let mut w = World::new(cfg, get("--seed", 1));
            let start = get("--start-day", 100);
            let days = get("--days", 400);
            for _ in 0..start * 24 {
                w.step_hour();
            }
            for day in 0..days {
                for _ in 0..24 {
                    w.step_hour();
                }
                if day % 10 != 0 {
                    continue;
                }
                let alive: Vec<_> =
                    w.people.persons.iter().filter(|p| p.body.alive).collect();
                let n = alive.len().max(1) as f64;
                let avg_def: f64 = alive.iter().map(|p| p.body.water_deficit_l).sum::<f64>() / n;
                let max_def: f64 =
                    alive.iter().map(|p| p.body.water_deficit_l).fold(0.0, f64::max);
                let avg_res: f64 = alive.iter().map(|p| p.body.reserve_kcal).sum::<f64>() / n;
                let sick = alive.iter().filter(|p| p.body.pathogen > 1.0).count();
                let mut planted = 0;
                let mut ready = 0;
                let mut fallow = 0;
                for f in &w.people.fields {
                    match f.state {
                        sim::people::FieldState::Planted { .. } => planted += 1,
                        sim::people::FieldState::Ready { .. } => ready += 1,
                        sim::people::FieldState::Fallow => fallow += 1,
                        _ => {}
                    }
                }
                let food: f64 = w
                    .people
                    .tribes
                    .iter()
                    .map(|t| {
                        t.store.rice_kg
                            + t.store.tuber_kg
                            + t.store.fish_kg
                            + t.store.meat_kg
                            + t.store.wild_kg
                    })
                    .sum();
                println!(
                    "d{:4} pop {:3} | def {:3.1}/{:3.1} | kcal {:6.0} | sick {:2} | food {:6.0} | fld p{:3} r{:3} f{:3} | harv r{:6.0} t{:6.0} | deaths {}",
                    day,
                    alive.len(),
                    avg_def,
                    max_def,
                    avg_res,
                    sick,
                    food,
                    planted,
                    ready,
                    fallow,
                    w.people.harvest_rice_kg,
                    w.people.harvest_tuber_kg,
                    w.people.deaths.len()
                );
            }
            let mut causes: Vec<(String, usize)> = Vec::new();
            for d in &w.people.deaths {
                match causes.iter_mut().find(|(c, _)| *c == d.cause) {
                    Some((_, n)) => *n += 1,
                    None => causes.push((d.cause.clone(), 1)),
                }
            }
            println!("deaths: {causes:?}");
        }
        "debug-deer" => {
            let cfg = load_cfg();
            let mut w = World::new(cfg, get("--seed", 1));
            for day in 0..get("--days", 40) {
                for _ in 0..24 {
                    w.step_hour();
                }
                let n = w.eco.deer.len();
                let avg_c: f64 =
                    w.eco.deer.iter().map(|d| d.condition).sum::<f64>() / n.max(1) as f64;
                let max_thirst = w.eco.deer.iter().map(|d| d.thirst_days).max().unwrap_or(0);
                let thirsty = w.eco.deer.iter().filter(|d| d.thirst_days > 0).count();
                println!(
                    "day {:3} | deer {:3} | avgCond {:5.1} | thirsty {:3} maxThirst {:2}",
                    day, n, avg_c, thirsty, max_thirst
                );
            }
        }
        _ => {
            eprintln!("usage: runner terrain|run|debug-deer [--seed N] [--years N] [--days N]");
        }
    }
}

#[derive(serde::Serialize)]
struct RunStats {
    seed: u64,
    pop_by_year: Vec<usize>,
    tribe_pop_final: [usize; 4],
    tribe_pop_y10: [usize; 4],
    deer_by_year: Vec<usize>,
    births: u64,
    deaths_total: usize,
    deaths_by_cause: Vec<(String, usize)>,
    infant_deaths: usize,
    person_years: f64,
    extinct_year: Option<u64>,
    ms_per_sim_year: f64,
    packs: Option<[serde_json::Value; 4]>,
}

fn run_one(seed: u64, years: u64, random_packs: bool) -> RunStats {
    let cfg = load_cfg();
    let mut w = World::new(cfg, seed);
    let mut packs_json = None;
    if random_packs {
        let mut prng = sim::rng::Rng::new(seed.wrapping_mul(0x9E3779B97F4A7C15) ^ 0x5041434b);
        let packs = [
            w.cfg.goods.random_pack(&mut prng),
            w.cfg.goods.random_pack(&mut prng),
            w.cfg.goods.random_pack(&mut prng),
            w.cfg.goods.random_pack(&mut prng),
        ];
        packs_json = Some([
            serde_json::Value::Object(packs[0].clone()),
            serde_json::Value::Object(packs[1].clone()),
            serde_json::Value::Object(packs[2].clone()),
            serde_json::Value::Object(packs[3].clone()),
        ]);
        w.people.set_packs(packs);
    }
    let t0 = Instant::now();
    let mut pop_by_year = Vec::new();
    let mut deer_by_year = Vec::new();
    let mut tribe_pop_y10 = [0usize; 4];
    let mut person_years = 0.0;
    let mut extinct_year = None;
    for y in 1..=years {
        w.step_year();
        let pop = w.people.alive_count();
        pop_by_year.push(pop);
        deer_by_year.push(w.eco.deer.len());
        person_years += pop as f64;
        if y == 10 {
            tribe_pop_y10 = tribe_pops(&w);
        }
        if pop == 0 && extinct_year.is_none() && w.people.landed() {
            extinct_year = Some(y);
        }
    }
    let mut deaths_by_cause: Vec<(String, usize)> = Vec::new();
    for d in &w.people.deaths {
        match deaths_by_cause.iter_mut().find(|(c, _)| *c == d.cause) {
            Some((_, n)) => *n += 1,
            None => deaths_by_cause.push((d.cause.clone(), 1)),
        }
    }
    deaths_by_cause.sort_by(|a, b| b.1.cmp(&a.1));
    let infant_deaths = w.people.deaths.iter().filter(|d| d.age_years < 1.0).count();
    RunStats {
        seed,
        tribe_pop_final: tribe_pops(&w),
        tribe_pop_y10,
        pop_by_year,
        deer_by_year,
        births: w.people.births,
        deaths_total: w.people.deaths.len(),
        deaths_by_cause,
        infant_deaths,
        person_years,
        extinct_year,
        ms_per_sim_year: t0.elapsed().as_millis() as f64 / years as f64,
        packs: packs_json,
    }
}

fn tribe_pops(w: &World) -> [usize; 4] {
    let mut t = [0usize; 4];
    for p in &w.people.persons {
        if p.body.alive {
            t[p.tribe as usize] += 1;
        }
    }
    t
}

fn batch(seeds: u64, years: u64, threads: usize, random_packs: bool) {
    let all: Vec<u64> = (1..=seeds).collect();
    let results: Vec<RunStats> = std::thread::scope(|s| {
        let chunks: Vec<Vec<u64>> = all
            .chunks(all.len().div_ceil(threads))
            .map(|c| c.to_vec())
            .collect();
        let handles: Vec<_> = chunks
            .into_iter()
            .map(|chunk| {
                s.spawn(move || {
                    chunk
                        .into_iter()
                        .map(|sd| run_one(sd, years, random_packs))
                        .collect::<Vec<_>>()
                })
            })
            .collect();
        let mut out = Vec::new();
        for h in handles {
            out.extend(h.join().unwrap());
        }
        out
    });

    // Aggregate.
    let n = results.len() as f64;
    let extinct = results.iter().filter(|r| r.extinct_year.is_some()).count();
    let early_wipe = results
        .iter()
        .filter(|r| r.extinct_year.map(|y| y <= 5).unwrap_or(false))
        .count();
    let total_deaths: usize = results.iter().map(|r| r.deaths_total).sum();
    let total_py: f64 = results.iter().map(|r| r.person_years).sum();
    let total_births: u64 = results.iter().map(|r| r.births).sum();
    let total_infant: usize = results.iter().map(|r| r.infant_deaths).sum();
    let peak_pop: usize = results.iter().map(|r| *r.pop_by_year.iter().max().unwrap_or(&0)).max().unwrap_or(0);
    let mut tribe_mean = [0.0f64; 4];
    for r in &results {
        for k in 0..4 {
            tribe_mean[k] += r.tribe_pop_y10[k] as f64 / n;
        }
    }
    let avg_ms: f64 = results.iter().map(|r| r.ms_per_sim_year).sum::<f64>() / n;
    let mut causes: Vec<(String, usize)> = Vec::new();
    for r in &results {
        for (c, k) in &r.deaths_by_cause {
            match causes.iter_mut().find(|(cc, _)| cc == c) {
                Some((_, nn)) => *nn += k,
                None => causes.push((c.clone(), *k)),
            }
        }
    }
    causes.sort_by(|a, b| b.1.cmp(&a.1));

    println!("=== batch: {} seeds x {} years ===", seeds, years);
    println!("island extinction: {}/{} (early<=5y: {})", extinct, results.len(), early_wipe);
    println!(
        "crude death rate: {:.2}%/yr (target 3-4%) | infant mortality: {:.1}% of {} births (target ~15-19%)",
        total_deaths as f64 / total_py.max(1.0) * 100.0,
        total_infant as f64 / (total_births as f64).max(1.0) * 100.0,
        total_births
    );
    println!("peak population (any run): {peak_pop}");
    println!("tribe mean pop at y10 (N,E,S,W): {tribe_mean:?}");
    println!("deaths by cause: {causes:?}");
    println!("avg {:.0} ms per sim-year", avg_ms);

    // Random-pack probe: rank tribe outcomes against what they packed.
    if random_packs {
        let mut rows: Vec<(f64, f64, f64, usize, u64)> = Vec::new(); // rice, tools, animals, pop10, seed
        for r in &results {
            if let Some(packs) = &r.packs {
                for k in 0..4 {
                    let p = packs[k].as_object().unwrap();
                    let g = |id: &str| p.get(id).and_then(|v| v.as_f64()).unwrap_or(0.0);
                    let tools = g("axe") + g("hoe") + g("iron_pot") + g("knife") + g("fishing_net");
                    let animals = g("ox") + g("pig") + g("chicken") + g("dog");
                    rows.push((g("rice"), tools, animals, r.tribe_pop_y10[k], r.seed));
                }
            }
        }
        rows.sort_by(|a, b| b.3.cmp(&a.3));
        println!("-- random packs: top 5 by y10 pop (rice_kg, tools, animals, pop, seed) --");
        for r in rows.iter().take(5) {
            println!("  rice {:5.0} tools {:3.0} animals {:3.0} -> pop {:3} (seed {})", r.0, r.1, r.2, r.3, r.4);
        }
        println!("-- bottom 5 --");
        for r in rows.iter().rev().take(5) {
            println!("  rice {:5.0} tools {:3.0} animals {:3.0} -> pop {:3} (seed {})", r.0, r.1, r.2, r.3, r.4);
        }
    }

    std::fs::create_dir_all("runs").ok();
    let path = format!("runs/batch_{}x{}.json", seeds, years);
    std::fs::write(&path, serde_json::to_string_pretty(&results).unwrap()).ok();
    println!("per-run data: {path}");
}

/// Lake = surface water inside the crater region (top of the mountain).
fn lake_stats(w: &World) -> (f64, f64) {
    let t = &w.terrain;
    let cell = t.cell_m * t.cell_m;
    let mut vol = 0.0;
    let mut depth: f64 = 0.0;
    for &iu in &t.by_elev_desc {
        let i = iu as usize;
        if t.elev[i] >= 275.0 && w.hydro.surface[i] > 0.001 {
            vol += w.hydro.surface[i] * cell;
            depth = depth.max(w.hydro.surface[i]);
        }
    }
    (vol, depth)
}

/// Flowing-water cells outside the lake: shallow moving water on slopes.
fn stream_cells(w: &World) -> usize {
    let t = &w.terrain;
    t.by_elev_desc
        .iter()
        .filter(|&&iu| {
            let i = iu as usize;
            t.elev[i] < 275.0 && w.hydro.surface[i] > 0.002
        })
        .count()
}

fn print_map(w: &World) {
    let t = &w.terrain;
    let n = t.n;
    let step = 4;
    for by in (0..n).step_by(step) {
        let mut line = String::with_capacity(n / step);
        for bx in (0..n).step_by(step) {
            // Representative = max elevation in the block; water flag = any.
            let mut e = f64::NEG_INFINITY;
            let mut water: f64 = 0.0;
            for dy in 0..step {
                for dx in 0..step {
                    let (x, y) = (bx + dx, by + dy);
                    if x >= n || y >= n {
                        continue;
                    }
                    let i = y * n + x;
                    e = e.max(t.elev[i]);
                    if !t.ocean[i] {
                        water = water.max(w.hydro.surface[i]);
                    }
                }
            }
            let ch = if water > 0.05 {
                '#'
            } else if water > 0.002 {
                '~'
            } else if e <= 0.0 {
                '.'
            } else if e < 2.0 {
                '_'
            } else if e < 25.0 {
                ','
            } else if e < 60.0 {
                '-'
            } else if e < 150.0 {
                '^'
            } else if e < 260.0 {
                'A'
            } else {
                'M'
            };
            line.push(ch);
        }
        println!("{line}");
    }
}

fn terrain_stats(w: &World) {
    let t = &w.terrain;
    let land_km2 = t.land_count as f64 * t.cell_m * t.cell_m / 1e6;
    let mountain = t
        .by_elev_desc
        .iter()
        .filter(|&&i| t.elev[i as usize] > 60.0)
        .count() as f64
        / t.land_count as f64;
    let peak = t.elev[t.by_elev_desc[0] as usize];
    println!(
        "land {:.2} km2 | mountain(>60m) {:.0}% | peak {:.1} m",
        land_km2,
        mountain * 100.0,
        peak
    );
}
