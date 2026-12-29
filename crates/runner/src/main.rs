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
            println!("year | rain(m3) evap ocean biota | lake(m3) lakeD(m) | streams | deer grass(t) tree(kt) | consErr | ms");
            for _ in 0..years {
                let l0 = w.hydro.ledger.clone();
                let t0 = Instant::now();
                w.step_year();
                let l1 = &w.hydro.ledger;
                let cell = w.terrain.cell_m * w.terrain.cell_m;
                let (lake_vol, lake_depth) = lake_stats(&w);
                println!(
                    "{:4} | {:9.0} {:8.0} {:8.0} {:7.0} | {:8.0} {:5.2} | {:6} | {:5} {:7.0} {:6.0} | {:8.2e} | {:5}",
                    w.sim_year(),
                    (l1.rain_in - l0.rain_in) * cell,
                    (l1.evap_out - l0.evap_out) * cell,
                    (l1.ocean_out - l0.ocean_out) * cell,
                    (l1.biota_out - l0.biota_out) * cell,
                    lake_vol,
                    lake_depth,
                    stream_cells(&w),
                    format!(
                        "{} (+{} -{}s -{}a)",
                        w.eco.deer.len(),
                        w.eco.deer_births,
                        w.eco.deer_deaths_starved,
                        w.eco.deer_deaths_age
                    ),
                    w.eco.grass_total_t(&w.terrain),
                    w.eco.tree_total_t(&w.terrain) / 1000.0,
                    w.hydro.conservation_error(&w.terrain),
                    t0.elapsed().as_millis(),
                );
            }
            print_map(&w);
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
