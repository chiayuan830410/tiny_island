//! Vegetation and wild animals. Nature runs on rules, never on model calls
//! (SPEC §3.6). Animals run one loop only: find food and water → eat what
//! actually exists → grow/breed with surplus → thin → die. No population
//! caps, no boom/bust triggers.

use crate::config::{DeerCfg, EcoCfg};
use crate::hydro::HydroState;
use crate::rng::Rng;
use crate::terrain::Terrain;
use serde::{Deserialize, Serialize};

pub const BLOCK: usize = 10;

/// Move from `from` up to `max_cells` straight-line cells toward `to`.
fn step_toward(t: &Terrain, from: u32, to: u32, max_cells: i32) -> u32 {
    let n = t.n as i32;
    let (fx, fy) = ((from as i32) % n, (from as i32) / n);
    let (tx, ty) = ((to as i32) % n, (to as i32) / n);
    let (dx, dy) = (tx - fx, ty - fy);
    let dist = dx.abs().max(dy.abs());
    if dist == 0 {
        return from;
    }
    let step = dist.min(max_cells);
    let nx = fx + dx * step / dist;
    let ny = fy + dy * step / dist;
    (ny * n + nx) as u32
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Deer {
    pub id: u64,
    pub pos: u32,
    pub female: bool,
    pub age_days: u32,
    pub weight: f64,
    /// Fat reserve in kg; starvation and drought drain it, surplus refills it.
    pub condition: f64,
    pub pregnant_days: Option<u16>,
    pub thirst_days: u8,
}

#[derive(Clone, Serialize, Deserialize)]
pub struct Eco {
    pub grass: Vec<f64>,
    pub tree: Vec<f64>,
    /// Edible wild food (fruit, shoots) per cell, kg; replenished by trees.
    pub wild_food: Vec<f64>,
    /// Coastal fish stock per quadrant (N, E, S, W), kg.
    pub fish_kg: [f64; 4],
    pub deer: Vec<Deer>,
    next_deer_id: u64,
    rng: Rng,
    /// Coarse "is there drinkable surface water in this block" grid,
    /// rebuilt daily.
    water_block: Vec<bool>,
    blocks_per_side: usize,
    pub deer_births: u64,
    pub deer_deaths_starved: u64,
    pub deer_deaths_age: u64,
}

impl Eco {
    pub fn new(cfg: &EcoCfg, t: &Terrain, rng: Rng) -> Self {
        let n = t.n * t.n;
        let mut grass = vec![0.0; n];
        let mut tree = vec![0.0; n];
        for &iu in &t.by_elev_desc {
            let i = iu as usize;
            let z = t.zone[i] as usize;
            tree[i] = cfg.tree.k_by_zone[z] * cfg.tree.init_frac_by_zone[z];
            let canopy = if cfg.tree.k_by_zone[z] > 0.0 {
                tree[i] / cfg.tree.k_by_zone[z]
            } else {
                0.0
            };
            let k_eff = cfg.grass.k_by_zone[z] * (1.0 - cfg.tree.shade * canopy);
            grass[i] = k_eff * 0.7;
        }
        let blocks_per_side = t.n / BLOCK;
        let mut eco = Self {
            grass,
            tree,
            wild_food: vec![0.0; n],
            fish_kg: [cfg.fish.k_kg_per_quadrant; 4],
            deer: Vec::new(),
            next_deer_id: 1,
            rng,
            water_block: vec![false; blocks_per_side * blocks_per_side],
            blocks_per_side,
            deer_births: 0,
            deer_deaths_starved: 0,
            deer_deaths_age: 0,
        };
        eco.seed_deer(&cfg.deer, t);
        eco
    }

    fn seed_deer(&mut self, cfg: &DeerCfg, t: &Terrain) {
        // Initial herd on grassy land (zones plain/hill), half female.
        let candidates: Vec<u32> = t
            .by_elev_desc
            .iter()
            .copied()
            .filter(|&i| matches!(t.zone[i as usize], 2 | 3))
            .collect();
        for k in 0..cfg.initial_count {
            let pos = candidates[self.rng.below(candidates.len() as u64) as usize];
            let female = k % 2 == 0;
            let adult = if female { cfg.adult_female_kg } else { cfg.adult_male_kg };
            self.deer.push(Deer {
                id: self.next_deer_id,
                pos,
                female,
                age_days: 730 + self.rng.below(2000) as u32,
                weight: adult,
                condition: 8.0,
                pregnant_days: None,
                thirst_days: 0,
            });
            self.next_deer_id += 1;
        }
    }

    fn rebuild_water_blocks(&mut self, t: &Terrain, hydro: &HydroState) {
        let bps = self.blocks_per_side;
        self.water_block.iter_mut().for_each(|b| *b = false);
        for &iu in &t.by_elev_desc {
            let i = iu as usize;
            if hydro.surface[i] > 0.002 {
                let bx = (i % t.n) / BLOCK;
                let by = (i / t.n) / BLOCK;
                self.water_block[by * bps + bx] = true;
            }
        }
    }

    /// Centre cell of the nearest block that holds surface water, searching
    /// outward ring by ring. Animals know where water is in their home range.
    fn nearest_water_block(&self, t: &Terrain, pos: u32) -> Option<u32> {
        let bps = self.blocks_per_side as i32;
        let bx = ((pos as usize % t.n) / BLOCK) as i32;
        let by = ((pos as usize / t.n) / BLOCK) as i32;
        for r in 0..bps {
            let mut best: Option<(i32, i32)> = None;
            for dy in -r..=r {
                for dx in -r..=r {
                    if dx.abs().max(dy.abs()) != r {
                        continue;
                    }
                    let (x, y) = (bx + dx, by + dy);
                    if x >= 0
                        && y >= 0
                        && x < bps
                        && y < bps
                        && self.water_block[(y * bps + x) as usize]
                        && best.is_none()
                    {
                        best = Some((x, y));
                    }
                }
            }
            if let Some((x, y)) = best {
                let cx = x as usize * BLOCK + BLOCK / 2;
                let cy = y as usize * BLOCK + BLOCK / 2;
                return Some((cy * t.n + cx) as u32);
            }
        }
        None
    }

    fn water_near_block(&self, t: &Terrain, pos: u32) -> bool {
        let bps = self.blocks_per_side as i32;
        let bx = ((pos as usize % t.n) / BLOCK) as i32;
        let by = ((pos as usize / t.n) / BLOCK) as i32;
        for dy in -1..=1 {
            for dx in -1..=1 {
                let (x, y) = (bx + dx, by + dy);
                if x >= 0 && y >= 0 && x < bps && y < bps && self.water_block[(y * bps + x) as usize]
                {
                    return true;
                }
            }
        }
        false
    }

    /// Find an actual wet cell near pos and drink from it (conserved).
    fn drink(&self, t: &Terrain, hydro: &mut HydroState, pos: u32, litres: f64) -> bool {
        let n = t.n as i32;
        let cx = (pos as usize % t.n) as i32;
        let cy = (pos as usize / t.n) as i32;
        let r = BLOCK as i32;
        let depth_m = litres / 1000.0 / (t.cell_m * t.cell_m);
        for dy in -r..=r {
            for dx in -r..=r {
                let (x, y) = (cx + dx, cy + dy);
                if x < 0 || y < 0 || x >= n || y >= n {
                    continue;
                }
                let i = (y * n + x) as usize;
                if !t.ocean[i] && hydro.surface[i] > 0.002 {
                    let q = depth_m.min(hydro.surface[i]);
                    hydro.surface[i] -= q;
                    hydro.ledger.biota_out += q;
                    return true;
                }
            }
        }
        false
    }

    pub fn step_day(
        &mut self,
        cfg: &EcoCfg,
        t: &Terrain,
        hydro: &mut HydroState,
        temp_c: f64,
        doy: usize,
    ) {
        self.rebuild_water_blocks(t, hydro);
        self.grow_plants(cfg, t, hydro, temp_c);
        self.step_deer(cfg, t, hydro, doy);

        // Wild food from trees; fish stocks regrow logistically.
        for &iu in &t.by_elev_desc {
            let i = iu as usize;
            if self.tree[i] > 0.0 {
                self.wild_food[i] = (self.wild_food[i]
                    + self.tree[i] * cfg.wild.from_tree_day)
                    .min(cfg.wild.cap_kg);
            }
        }
        for s in self.fish_kg.iter_mut() {
            let k = cfg.fish.k_kg_per_quadrant;
            *s += cfg.fish.regen_day * *s * (1.0 - *s / k);
        }
    }

    fn grow_plants(&mut self, cfg: &EcoCfg, t: &Terrain, hydro: &mut HydroState, temp_c: f64) {
        let g = &cfg.grass;
        let tr = &cfg.tree;
        let temp_f = ((temp_c - g.temp_lo) / (g.temp_hi - g.temp_lo)).clamp(0.0, 1.0);
        let cell_area = t.cell_m * t.cell_m;
        for &iu in &t.by_elev_desc {
            let i = iu as usize;
            let z = t.zone[i] as usize;
            let cap = t.soil_cap[i];
            if cap <= 0.0 {
                continue;
            }
            let moist = (hydro.soil[i] / cap).clamp(0.0, 1.0);

            // Trees: slow logistic growth plus transpiration from soil.
            let kt = tr.k_by_zone[z];
            let canopy = if kt > 0.0 { self.tree[i] / kt } else { 0.0 };
            if kt > 0.0 && self.tree[i] > 0.0 {
                let dt = tr.growth_day * self.tree[i] * (1.0 - self.tree[i] / kt) * temp_f * moist;
                self.tree[i] += dt;
                let et = (tr.transp_m_day * canopy * moist).min(hydro.soil[i]);
                hydro.soil[i] -= et;
                hydro.ledger.biota_out += et;
            }

            // Grass: logistic growth, shaded by canopy, paying for growth in
            // soil water (≈350 L per kg dry matter).
            let k_eff = (g.k_by_zone[z] * (1.0 - tr.shade * canopy)).max(g.floor_kg);
            let gr = self.grass[i];
            let mut dg = g.growth_day * gr * (1.0 - gr / k_eff) * temp_f * (0.15 + 0.85 * moist);
            if dg > 0.0 {
                let need_m = dg * g.water_l_per_kg / 1000.0 / cell_area;
                let avail = hydro.soil[i];
                if need_m > avail {
                    dg *= avail / need_m;
                }
                let used = dg * g.water_l_per_kg / 1000.0 / cell_area;
                hydro.soil[i] -= used;
                hydro.ledger.biota_out += used;
            }
            self.grass[i] = (gr + dg).max(g.floor_kg.min(k_eff));
        }
    }

    fn step_deer(&mut self, cfg: &EcoCfg, t: &Terrain, hydro: &mut HydroState, doy: usize) {
        let d = &cfg.deer;
        let n = t.n as i32;
        let mut newborn: Vec<Deer> = Vec::new();
        let mut k = 0;
        while k < self.deer.len() {
            let mut deer = self.deer[k].clone();

            // Move: sample nearby cells. A thirsty deer puts water above
            // everything; otherwise it grazes, staying loosely near water.
            let thirsty = deer.thirst_days >= 1;
            let cx = (deer.pos as usize % t.n) as i32;
            let cy = (deer.pos as usize / t.n) as i32;
            let mut best = deer.pos;
            let mut best_score = f64::NEG_INFINITY;
            for _ in 0..24 {
                let dx = self.rng.below(71) as i32 - 35;
                let dy = self.rng.below(71) as i32 - 35;
                let (x, y) = (cx + dx, cy + dy);
                if x < 0 || y < 0 || x >= n || y >= n {
                    continue;
                }
                let i = (y * n + x) as usize;
                if t.ocean[i] {
                    continue;
                }
                let near_water = self.water_near_block(t, i as u32);
                let score = self.grass[i]
                    + if near_water {
                        if thirsty { 1000.0 } else { 3.0 }
                    } else {
                        0.0
                    };
                if score > best_score {
                    best_score = score;
                    best = i as u32;
                }
            }
            deer.pos = best;

            // Drink; if that fails, trek toward the nearest known water.
            let need_l = d.water_l_day * (deer.weight / 60.0);
            let mut drank = self.drink(t, hydro, deer.pos, need_l);
            if !drank {
                if let Some(target) = self.nearest_water_block(t, deer.pos) {
                    deer.pos = step_toward(t, deer.pos, target, 60);
                    drank = self.drink(t, hydro, deer.pos, need_l);
                }
            }
            if drank {
                deer.thirst_days = 0;
            } else {
                deer.thirst_days = deer.thirst_days.saturating_add(1);
            }

            // Eat what actually exists. A deer grazes on the move: if the
            // first patch is eaten out it walks on and keeps grazing.
            let demand = d.intake_frac * deer.weight;
            let floor = cfg.grass.floor_kg;
            let mut intake = self.graze_patch(t, deer.pos, demand, floor);
            let mut sittings = 0;
            while intake < demand * 0.95 && sittings < 3 {
                sittings += 1;
                let cx = (deer.pos as usize % t.n) as i32;
                let cy = (deer.pos as usize / t.n) as i32;
                let mut best = deer.pos;
                let mut best_g = f64::NEG_INFINITY;
                for _ in 0..12 {
                    let dx = self.rng.below(41) as i32 - 20;
                    let dy = self.rng.below(41) as i32 - 20;
                    let (x, y) = (cx + dx, cy + dy);
                    if x < 0 || y < 0 || x >= n || y >= n {
                        continue;
                    }
                    let i = (y * n + x) as usize;
                    if !t.ocean[i] && self.grass[i] > best_g {
                        best_g = self.grass[i];
                        best = i as u32;
                    }
                }
                deer.pos = best;
                intake += self.graze_patch(t, deer.pos, demand - intake, floor);
            }

            // Condition.
            let ratio = if demand > 0.0 { intake / demand } else { 1.0 };
            deer.condition += (ratio - 0.9) * 2.0;
            if deer.thirst_days >= 3 {
                deer.condition -= 2.0;
            }
            deer.condition = deer.condition.min(15.0);

            // Grow toward adult weight.
            deer.age_days += 1;
            let adult = if deer.female { d.adult_female_kg } else { d.adult_male_kg };
            if deer.age_days < d.maturity_days {
                deer.weight =
                    d.fawn_kg + (adult - d.fawn_kg) * deer.age_days as f64 / d.maturity_days as f64;
            } else {
                deer.weight = adult;
            }

            // Senescence: body upkeep fails with age.
            if deer.age_days > d.max_age_years * 365 {
                deer.condition -= 0.3;
            }

            // Reproduce: conception in the autumn rut, one fawn per year.
            let in_rut = doy >= d.mating_doy[0] as usize && doy <= d.mating_doy[1] as usize;
            if deer.female
                && deer.pregnant_days.is_none()
                && deer.age_days >= d.maturity_days
                && in_rut
                && deer.condition > 6.0
                && self.rng.chance(0.04)
            {
                deer.pregnant_days = Some(0);
            }
            if let Some(pd) = deer.pregnant_days {
                if pd as u32 + 1 >= d.gestation_days {
                    deer.pregnant_days = None;
                    newborn.push(Deer {
                        id: 0, // assigned below
                        pos: deer.pos,
                        female: self.rng.chance(0.5),
                        age_days: 0,
                        weight: d.fawn_kg,
                        condition: 6.0,
                        pregnant_days: None,
                        thirst_days: 0,
                    });
                    deer.condition -= 2.0;
                } else {
                    deer.pregnant_days = Some(pd + 1);
                }
            }

            if deer.condition <= 0.0 {
                if deer.age_days > d.max_age_years * 365 {
                    self.deer_deaths_age += 1;
                } else {
                    self.deer_deaths_starved += 1;
                }
                self.deer.remove(k);
                continue;
            }
            self.deer[k] = deer;
            k += 1;
        }
        for mut fawn in newborn {
            fawn.id = self.next_deer_id;
            self.next_deer_id += 1;
            self.deer_births += 1;
            self.deer.push(fawn);
        }
    }

    /// Eat up to `want` kg from a cell and its 8 neighbours, down to the
    /// ungrazeable floor. Returns what was actually taken.
    fn graze_patch(&mut self, t: &Terrain, pos: u32, want: f64, floor: f64) -> f64 {
        let mut taken = 0.0;
        let mut cells: Vec<usize> = vec![pos as usize];
        cells.extend(t.neighbours8(pos as usize));
        for i in cells {
            if taken >= want || t.ocean[i] {
                continue;
            }
            let avail = (self.grass[i] - floor).max(0.0);
            let take = avail.min(want - taken);
            self.grass[i] -= take;
            taken += take;
        }
        taken
    }

    pub fn grass_total_t(&self, t: &Terrain) -> f64 {
        t.by_elev_desc.iter().map(|&i| self.grass[i as usize]).sum::<f64>() / 1000.0
    }

    pub fn tree_total_t(&self, t: &Terrain) -> f64 {
        t.by_elev_desc.iter().map(|&i| self.tree[i as usize]).sum::<f64>() / 1000.0
    }
}
