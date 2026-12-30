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
        "run" => {
            let cfg = load_cfg();
            let years = get("--years", 2);
            let mut w = World::new(cfg, get("--seed", 1));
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
