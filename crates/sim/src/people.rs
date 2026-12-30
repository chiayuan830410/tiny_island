//! People: bodies in the world, executing simple survival policies.
//!
//! The scripted "dummy brain" here exists ONLY to exercise world rules in
//! phase 2 (SPEC §13). It must never become real character behaviour; the
//! model-driven Brain interface replaces decide() in phase 3.

use crate::body::{Activity, Body};
use crate::config::{Config, CropCfg};
use crate::eco::Eco;
use crate::hydro::HydroState;
use crate::rng::Rng;
use crate::terrain::Terrain;
use crate::weather::DayWeather;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub enum Goal {
    Idle,
    Sleep,
    Drink,
    Meal,
    Till(u32),
    Plant(u32),
    Harvest(u32),
    Forage(u32),
    Fish(u32),
    Hunt,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub enum Crop {
    Rice,
    SweetPotato,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum FieldState {
    Fallow,
    Tilling { work_h_left: f64 },
    Tilled,
    Planted { crop: Crop, growth: f64, stress_days: f64 },
    Ready { crop: Crop, yield_kg: f64, days_standing: f64 },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Field {
    pub cell: u32,
    pub tribe: u8,
    pub state: FieldState,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Store {
    pub rice_kg: f64,
    pub tuber_kg: f64,
    pub fish_kg: f64,
    pub meat_kg: f64,
    pub wild_kg: f64,
    pub rice_seed_kg: f64,
    pub tuber_seed_kg: f64,
    pub salt_kg: f64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Tools {
    pub axes: u32,
    pub hoes: u32,
    pub pots: u32,
    pub knives: u32,
    pub nets: u32,
    pub ropes: u32,
    pub cloth: u32,
    pub statues: u32,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Livestock {
    pub oxen: u32,
    /// Each pig's live weight.
    pub pigs: Vec<f64>,
    pub chickens: u32,
    pub dogs: u32,
}

impl Store {
    pub fn food_kcal(&self, cfg: &Config) -> f64 {
        let d = &cfg.people.diet;
        self.rice_kg * d.kcal_rice
            + self.tuber_kg * d.kcal_tuber
            + self.fish_kg * d.kcal_fish
            + self.meat_kg * d.kcal_meat
            + self.wild_kg * d.kcal_wild
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Tribe {
    pub camp: u32,
    pub water_cell: u32,
    pub store: Store,
    pub tools: Tools,
    pub livestock: Livestock,
    pub alive: u32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Skills {
    pub farm: f64,
    pub fish: f64,
    pub wood: f64,
    pub smith: f64,
    pub herb: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Person {
    pub id: u32,
    pub tribe: u8,
    pub body: Body,
    /// Current cell (derived from the continuous position).
    pub pos: u32,
    /// Continuous position in cell units (D24): people visibly walk.
    pub fx: f64,
    pub fz: f64,
    pub partner: Option<u32>,
    pub mother: Option<u32>,
    pub skills: Skills,
    pub goal: Goal,
    /// What this person did today: (hour, goal) entries, appended whenever
    /// the goal changes. Cleared at midnight. Observer-facing.
    #[serde(default)]
    pub today: Vec<(u8, Goal)>,
}

impl Person {
    fn set_cell_from_f(&mut self, n: usize) {
        let x = self.fx.round().clamp(0.0, (n - 1) as f64) as usize;
        let z = self.fz.round().clamp(0.0, (n - 1) as f64) as usize;
        self.pos = (z * n + x) as u32;
    }

    fn teleport(&mut self, cell: u32, n: usize) {
        self.pos = cell;
        self.fx = (cell as usize % n) as f64;
        self.fz = (cell as usize / n) as f64;
    }

    /// Walk toward a cell centre; returns true when arrived (within 0.3).
    fn walk_toward(&mut self, cell: u32, n: usize, cells_per_min: f64) -> bool {
        let tx = (cell as usize % n) as f64;
        let tz = (cell as usize / n) as f64;
        let dx = tx - self.fx;
        let dz = tz - self.fz;
        let dist = (dx * dx + dz * dz).sqrt();
        if dist <= 0.3 {
            return true;
        }
        let step = cells_per_min.min(dist);
        self.fx += dx / dist * step;
        self.fz += dz / dist * step;
        self.set_cell_from_f(n);
        dist - step <= 0.3
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Death {
    pub clock_h: u64,
    pub person: u32,
    pub age_years: f64,
    pub cause: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Birth {
    pub clock_h: u64,
    pub person: u32,
    pub mother: u32,
    pub tribe: u8,
}

#[derive(Clone, Serialize, Deserialize)]
pub struct People {
    pub persons: Vec<Person>,
    pub tribes: Vec<Tribe>,
    pub fields: Vec<Field>,
    pub deaths: Vec<Death>,
    pub births: u64,
    pub births_log: Vec<Birth>,
    pub harvest_rice_kg: f64,
    pub harvest_tuber_kg: f64,
    pub packs_override: Option<[serde_json::Map<String, serde_json::Value>; 4]>,
    rng: Rng,
}


impl People {
    pub fn new(rng: Rng) -> Self {
        People {
            persons: Vec::new(),
            tribes: Vec::new(),
            fields: Vec::new(),
            deaths: Vec::new(),
            births: 0,
            births_log: Vec::new(),
            harvest_rice_kg: 0.0,
            harvest_tuber_kg: 0.0,
            packs_override: None,
            rng,
        }
    }

    /// Give each tribe its own boat load (fairness probes). Must be set
    /// before landing day.
    pub fn set_packs(&mut self, packs: [serde_json::Map<String, serde_json::Value>; 4]) {
        self.packs_override = Some(packs);
    }

    pub fn landed(&self) -> bool {
        !self.tribes.is_empty()
    }

    /// Four tribes land at the four cardinal coasts (M3 scripted composition;
    /// M4 replaces this with the pre-departure decision + packing).
    pub fn spawn_tribes(&mut self, cfg: &Config, t: &Terrain, hydro: &HydroState) {
        let n = t.n as i32;
        let c = n / 2;
        let r = ((n as f64 / 2.0) * 0.80) as i32;
        let camps = [
            (c, c - r), // north
            (c + r, c), // east
            (c, c + r), // south
            (c - r, c), // west
        ];
        for (tribe_idx, (cx, cy)) in camps.iter().enumerate() {
            let k = tribe_idx as u8;
            // Camp = nearest plain-ish land cell to the nominal point,
            // searched in the tribe-local frame so all four camps have
            // identical relative geometry on the symmetric island.
            let camp = nearest_matching_rot(t, (cy * n + cx) as u32, 40, k, |i| {
                !t.ocean[i] && matches!(t.zone[i], 1 | 2)
            })
            .expect("no camp site");
            let water_cell = nearest_matching_rot(t, camp, 120, k, |i| {
                !t.ocean[i] && hydro.surface[i] > 0.002
            })
            .unwrap_or(camp);
            // Unload the boat: the purchased pack becomes stores, tools and
            // livestock.
            let s = &cfg.people.spawn;
            let pack = match &self.packs_override {
                Some(p) => &p[tribe_idx],
                None => &cfg.goods.default_pack,
            };
            let q = |id: &str| crate::config::GoodsCfg::pack_qty(pack, id);
            self.tribes.push(Tribe {
                camp,
                water_cell,
                store: Store {
                    rice_kg: q("rice"),
                    tuber_kg: 0.0,
                    fish_kg: 0.0,
                    meat_kg: 0.0,
                    wild_kg: 0.0,
                    rice_seed_kg: q("rice_seed"),
                    tuber_seed_kg: q("tuber_seed"),
                    salt_kg: q("salt"),
                },
                tools: Tools {
                    axes: q("axe") as u32,
                    hoes: q("hoe") as u32,
                    pots: q("iron_pot") as u32,
                    knives: q("knife") as u32,
                    nets: q("fishing_net") as u32,
                    ropes: q("rope") as u32,
                    cloth: q("cloth") as u32,
                    statues: q("god_statue") as u32,
                },
                livestock: Livestock {
                    oxen: q("ox") as u32,
                    pigs: (0..q("pig") as u32).map(|_| 40.0).collect(),
                    chickens: q("chicken") as u32,
                    dogs: q("dog") as u32,
                },
                alive: 10,
            });

            // Fields: ring of plain cells near camp (tribe-local scan order).
            let mut picked = 0;
            let mut radius = 3i32;
            while picked < s.field_cells && radius < 40 {
                let (bx, by) = ((camp as i32) % n, (camp as i32) / n);
                for ldy in -radius..=radius {
                    for ldx in -radius..=radius {
                        if ldx.abs().max(ldy.abs()) != radius || picked >= s.field_cells {
                            continue;
                        }
                        let (dx, dy) = rot_k(ldx, ldy, k);
                        let (x, y) = (bx + dx, by + dy);
                        if x < 0 || y < 0 || x >= n || y >= n {
                            continue;
                        }
                        let i = (y * n + x) as usize;
                        if !t.ocean[i] && t.zone[i] == 2 {
                            self.fields.push(Field {
                                cell: i as u32,
                                tribe: tribe_idx as u8,
                                state: FieldState::Fallow,
                            });
                            picked += 1;
                        }
                    }
                }
                radius += 1;
            }

            // Ten adults: 5m/5f, fixed skill mix (D4), ages 18–35, 5 couples.
            let bcfg = &cfg.people.body;
            let skill_of = |k: usize| -> Skills {
                let mut s = Skills { farm: 1.0, fish: 1.0, wood: 1.0, smith: 1.0, herb: 1.0 };
                match k {
                    0..=5 => s.farm = 1.6,
                    6 => s.fish = 1.6,
                    7 => s.wood = 1.6,
                    8 => s.smith = 1.6,
                    _ => s.herb = 1.6,
                }
                s
            };
            let base_id = self.persons.len() as u32;
            for k in 0..10u32 {
                let female = k % 2 == 1;
                let age = 18.0 + self.rng.f64() * 17.0;
                let body = Body::new_adult(bcfg, female, age, &mut self.rng);
                self.persons.push(Person {
                    id: base_id + k,
                    tribe: tribe_idx as u8,
                    body,
                    pos: camp,
                    fx: (camp as usize % t.n) as f64,
                    fz: (camp as usize / t.n) as f64,
                    partner: if female { Some(base_id + k - 1) } else { Some(base_id + k + 1) },
                    mother: None,
                    skills: skill_of(k as usize),
                    goal: Goal::Idle,
                    today: Vec::new(),
                });
            }
        }
    }

    pub fn alive_count(&self) -> usize {
        self.persons.iter().filter(|p| p.body.alive).count()
    }

    /// One sim-minute for every person (D24). On the hour boundary it also
    /// runs physiology, interrupts and fresh decisions; at midnight, the
    /// daily pass.
    pub fn step_minute(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &mut HydroState,
        eco: &mut Eco,
        clock_min: u64,
        today: &DayWeather,
    ) {
        let clock_h = clock_min / 60;
        let hour = (clock_h % 24) as usize;
        if clock_min % 60 == 0 {
            if hour == 0 {
                self.daily(cfg, t, hydro, clock_h);
            }
            self.hourly(cfg, t, hydro, eco, clock_h, hour, today);
        }
        for idx in 0..self.persons.len() {
            if !self.persons[idx].body.alive {
                continue;
            }
            self.exec_minute(cfg, t, hydro, eco, idx, hour);
        }
    }

    /// Hour boundary: interrupts, decisions for the idle, child feeding,
    /// physiology (and deaths).
    fn hourly(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &mut HydroState,
        eco: &Eco,
        clock_h: u64,
        hour: usize,
        today: &DayWeather,
    ) {
        for idx in 0..self.persons.len() {
            if !self.persons[idx].body.alive {
                continue;
            }
            // Small children stay with the camp and get fed at meal times.
            if self.persons[idx].body.age_days < 4 * 365 {
                let camp = self.tribes[self.persons[idx].tribe as usize].camp;
                self.persons[idx].teleport(camp, t.n);
                self.persons[idx].goal = Goal::Idle;
                if matches!(hour, 7 | 12 | 18) {
                    self.feed_child(cfg, idx);
                }
            } else {
                // Felt interrupt: strong thirst overrides everything.
                if self.persons[idx].body.thirst_feel() > 1.2
                    && self.persons[idx].goal != Goal::Drink
                {
                    self.set_goal(idx, hour, Goal::Drink);
                }
                if self.persons[idx].goal == Goal::Idle {
                    let g = self.decide(cfg, hydro, t, eco, idx, hour);
                    self.set_goal(idx, hour, g);
                }
            }

            let act = activity_of(&self.persons[idx]);
            let p = &mut self.persons[idx];
            if let Some(d) = p.body.tick_hour(&cfg.people.body, act, today.temp_c, &mut self.rng)
            {
                let death = Death {
                    clock_h,
                    person: p.id,
                    age_years: p.body.age_years(),
                    cause: d.cause,
                };
                self.tribes[p.tribe as usize].alive =
                    self.tribes[p.tribe as usize].alive.saturating_sub(1);
                self.deaths.push(death);
            }
        }
    }

    /// Record a goal change in the person's visible day log.
    fn set_goal(&mut self, idx: usize, hour: usize, goal: Goal) {
        let p = &mut self.persons[idx];
        if p.goal != goal {
            p.goal = goal;
            if p.today.last().map(|(_, g)| *g != goal).unwrap_or(true) {
                p.today.push((hour as u8, goal));
            }
        }
    }

    /// Finish the current goal and immediately pick the next one.
    fn complete_and_decide(
        &mut self,
        cfg: &Config,
        hydro: &HydroState,
        t: &Terrain,
        eco: &Eco,
        idx: usize,
        hour: usize,
    ) {
        self.persons[idx].goal = Goal::Idle;
        if self.persons[idx].body.age_days >= 4 * 365 {
            let g = self.decide(cfg, hydro, t, eco, idx, hour);
            self.set_goal(idx, hour, g);
        }
    }

    /// Once a day: aging, field growth, spoilage, pregnancy and weaning.
    fn daily(&mut self, cfg: &Config, t: &Terrain, hydro: &mut HydroState, clock_h: u64) {
        // Fields grow on soil moisture; crops transpire (conserved).
        let cell_area = t.cell_m * t.cell_m;
        for f in &mut self.fields {
            let i = f.cell as usize;
            let moist = if t.soil_cap[i] > 0.0 { hydro.soil[i] / t.soil_cap[i] } else { 0.0 };
            if let FieldState::Planted { crop, growth, stress_days } = &mut f.state {
                let c = crop_cfg(cfg, *crop);
                // Rice is water-hungry; sweet potato shrugs off dry spells.
                let moist_f = match crop {
                    Crop::Rice => 0.15 + 0.85 * moist.min(1.0),
                    Crop::SweetPotato => 0.5 + 0.5 * moist.min(1.0),
                };
                let rate = (1.0 / c.days as f64) * moist_f;
                *growth += rate;
                if moist < 0.15 {
                    *stress_days += 1.0;
                }
                // Water drawn by the crop.
                let draw = (c.yield_kg_cell * rate * c.water_l_per_kg / 1000.0 / cell_area)
                    .min(hydro.soil[i]);
                hydro.soil[i] -= draw;
                hydro.ledger.biota_out += draw;
                if *growth >= 1.0 {
                    let penalty = (1.0 - *stress_days / c.days as f64).clamp(0.1, 1.0);
                    f.state = FieldState::Ready {
                        crop: *crop,
                        yield_kg: c.yield_kg_cell * penalty,
                        days_standing: 0.0,
                    };
                }
            } else if let FieldState::Ready { days_standing, yield_kg, .. } = &mut f.state {
                *days_standing += 1.0;
                *yield_kg *= 0.995; // standing crop losses
                if *days_standing > 45.0 {
                    f.state = FieldState::Fallow;
                }
            }
        }

        // Spoilage; salting (if there is salt) keeps fish and meat far longer.
        let d = &cfg.people.diet;
        for tr in &mut self.tribes {
            let perishable = tr.store.fish_kg + tr.store.meat_kg;
            let salt_need = perishable * 0.02;
            let (fish_rate, meat_rate) = if tr.store.salt_kg >= salt_need && perishable > 0.0 {
                tr.store.salt_kg -= salt_need;
                (d.fish_spoil_day * 0.25, d.meat_spoil_day * 0.25)
            } else {
                (d.fish_spoil_day, d.meat_spoil_day)
            };
            tr.store.fish_kg *= 1.0 - fish_rate;
            tr.store.meat_kg *= 1.0 - meat_rate;
            tr.store.tuber_kg *= 1.0 - d.tuber_spoil_day;
            tr.store.wild_kg *= 1.0 - d.fish_spoil_day;
            tr.store.rice_kg *= 1.0 - d.grain_spoil_day;

            // Livestock: hens lay, pigs fatten on scraps, one gets
            // slaughtered when the larder runs out of meat.
            tr.store.wild_kg += 0.04 * tr.livestock.chickens as f64;
            for w in tr.livestock.pigs.iter_mut() {
                *w = (*w + 0.25).min(120.0);
            }
            if tr.store.meat_kg < 20.0 {
                if let Some(i) = tr
                    .livestock
                    .pigs
                    .iter()
                    .position(|w| *w >= 60.0)
                {
                    let w = tr.livestock.pigs.remove(i);
                    tr.store.meat_kg += w * 0.6;
                }
            }
            if tr.livestock.chickens > 1
                && tr.livestock.chickens < 30
                && self.rng.chance(0.03)
            {
                tr.livestock.chickens += 1;
            }
        }

        // Aging, pregnancy, conception, nursing.
        let mut babies: Vec<(u8, u32, u32)> = Vec::new(); // tribe, mother idx, pos
        for idx in 0..self.persons.len() {
            if !self.persons[idx].body.alive {
                continue;
            }
            self.persons[idx].today.clear();
            self.persons[idx].body.age_days += 1;

            if let Some(pd) = self.persons[idx].body.pregnant_days {
                let pd = pd + 1;
                if pd >= 280 {
                    self.persons[idx].body.pregnant_days = None;
                    // Birth: blood loss, with a seeded chance of a bad labour
                    // scaled by the mother's state.
                    let mother = &mut self.persons[idx];
                    let frail = 1.0
                        - (mother.body.reserve_kcal / mother.body.reserve_cap(&cfg.people.body))
                            .clamp(0.0, 1.0);
                    let severe = self.rng.chance(0.03 + 0.07 * frail);
                    mother.body.blood_frac -= if severe { 0.44 } else { 0.12 };
                    mother.body.pathogen += if severe { 1.0 } else { 0.1 };
                    mother.body.nursing = true;
                    babies.push((mother.tribe, idx as u32, mother.pos));
                } else {
                    self.persons[idx].body.pregnant_days = Some(pd);
                }
            } else {
                // Conception (dummy pairing; closed-model rule D7 is trivially
                // satisfied here since all dummies share a "model").
                let p = &self.persons[idx];
                let age = p.body.age_years();
                if p.body.female
                    && (16.0..45.0).contains(&age)
                    && !p.body.nursing
                    && p.body.reserve_kcal > p.body.reserve_cap(&cfg.people.body) * 0.45
                {
                    if let Some(pid) = p.partner {
                        let partner_alive = self
                            .persons
                            .get(pid as usize)
                            .map(|q| q.body.alive)
                            .unwrap_or(false);
                        if partner_alive && self.rng.chance(0.0035) {
                            self.persons[idx].body.pregnant_days = Some(0);
                        }
                    }
                }
            }

            // Nursing ends when the youngest own child is ~1.5y (or dead).
            if self.persons[idx].body.nursing {
                let me = self.persons[idx].id;
                let still = self.persons.iter().any(|q| {
                    q.mother == Some(me) && q.body.alive && q.body.age_days < 550
                });
                self.persons[idx].body.nursing = still;
            }
        }
        for (tribe, mother_idx, pos) in babies {
            let female = self.rng.chance(0.5);
            let mut body = Body::newborn(&cfg.people.body, female);
            // Birth is not sterile in 1700: cord and birth environment carry
            // an initial microbial shock (assumption, calibration target:
            // infant mortality ~15-19%, SPEC appendix D).
            body.pathogen = 0.25 + self.rng.f64() * 0.5;
            let id = self.persons.len() as u32;
            let mother_id = self.persons[mother_idx as usize].id;
            self.persons.push(Person {
                id,
                tribe,
                body,
                pos,
                fx: (pos as usize % t.n) as f64,
                fz: (pos as usize / t.n) as f64,
                partner: None,
                mother: Some(mother_id),
                skills: Skills { farm: 1.0, fish: 1.0, wood: 1.0, smith: 1.0, herb: 1.0 },
                goal: Goal::Idle,
                today: Vec::new(),
            });
            self.tribes[tribe as usize].alive += 1;
            self.births += 1;
            self.births_log.push(Birth { clock_h, person: id, mother: mother_id, tribe });
        }
    }

    /// One minute of execution: continuous walking, per-minute work rates,
    /// completion → immediate next decision.
    fn exec_minute(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &mut HydroState,
        eco: &mut Eco,
        idx: usize,
        hour: usize,
    ) {
        let goal = self.persons[idx].goal;
        let tribe_idx = self.persons[idx].tribe as usize;
        let camp = self.tribes[tribe_idx].camp;
        let speed = move_speed_cells_h(&self.persons[idx], t) / 60.0;

        if self.persons[idx].body.age_days < 4 * 365 {
            return; // small children are handled in hourly()
        }

        match goal {
            Goal::Idle | Goal::Sleep => {
                self.persons[idx].walk_toward(camp, t.n, speed);
            }
            Goal::Drink => {
                let target = self.tribes[tribe_idx].water_cell;
                if self.persons[idx].walk_toward(target, t.n, speed) {
                    let i = target as usize;
                    let need_l = self.persons[idx].body.water_deficit_l.max(0.5).min(3.0);
                    let depth = need_l / 1000.0 / (t.cell_m * t.cell_m);
                    if hydro.surface[i] >= depth {
                        hydro.surface[i] -= depth;
                        hydro.ledger.biota_out += depth;
                        self.persons[idx]
                            .body
                            .drink(need_l, cfg.people.diet.water_pathogen_per_l, 0.0);
                        self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
                    } else {
                        // Dry: find new water and remember it for the tribe.
                        if let Some(w) = nearest_matching(t, target, 150, |i| {
                            !t.ocean[i] && hydro.surface[i] > 0.002
                        }) {
                            self.tribes[tribe_idx].water_cell = w;
                        }
                    }
                }
            }
            Goal::Meal => {
                if self.persons[idx].walk_toward(camp, t.n, speed) {
                    // Take only what the body can absorb — nothing vanishes.
                    let body = &self.persons[idx].body;
                    let room = (body.reserve_cap(&cfg.people.body) - body.reserve_kcal).max(0.0);
                    let want = cfg.people.diet.meal_kcal.min(room);
                    let got = take_kcal(&mut self.tribes[tribe_idx].store, cfg, want);
                    // Without an iron pot food can't be boiled properly.
                    let pathogen =
                        if self.tribes[tribe_idx].tools.pots > 0 { 0.005 } else { 0.015 };
                    self.persons[idx].body.eat(got, &cfg.people.body, pathogen);
                    self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
                }
            }
            Goal::Till(cell) | Goal::Plant(cell) | Goal::Harvest(cell) => {
                if self.persons[idx].walk_toward(cell, t.n, speed) {
                    self.do_farm(cfg, t, hydro, eco, idx, cell, goal, hour);
                }
            }
            Goal::Forage(target) => {
                if self.persons[idx].walk_toward(target, t.n, speed) {
                    let s = self.persons[idx].body.strength();
                    let take = (cfg.people.work.forage_kg_h * s / 60.0)
                        .min(eco.wild_food[target as usize]);
                    eco.wild_food[target as usize] -= take;
                    self.tribes[tribe_idx].store.wild_kg += take;
                    if eco.wild_food[target as usize] < 0.2 || hour >= 17 {
                        self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
                    }
                }
            }
            Goal::Fish(coast) => {
                if self.persons[idx].walk_toward(coast, t.n, speed) {
                    let q = quadrant_of(t, coast);
                    let stock = eco.fish_kg[q];
                    let k = cfg.eco.fish.k_kg_per_quadrant;
                    let net_f = if self.tribes[tribe_idx].tools.nets > 0 { 1.8 } else { 1.0 };
                    let catch = (cfg.people.work.fish_kg_h / 60.0)
                        * self.persons[idx].skills.fish
                        * net_f
                        * (stock / k).clamp(0.0, 1.0)
                        * self.persons[idx].body.strength();
                    let catch = catch.min(stock);
                    eco.fish_kg[q] -= catch;
                    self.tribes[tribe_idx].store.fish_kg += catch;
                    if hour >= 16 {
                        self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
                    }
                }
            }
            Goal::Hunt => {
                let p = &self.persons[idx];
                let mut best: Option<(usize, f64)> = None;
                for (di, d) in eco.deer.iter().enumerate() {
                    let dx = (d.pos as usize % t.n) as f64 - p.fx;
                    let dz = (d.pos as usize / t.n) as f64 - p.fz;
                    let dist = (dx * dx + dz * dz).sqrt();
                    if dist < cfg.people.work.hunt_range_cells
                        && best.map(|(_, bd)| dist < bd).unwrap_or(true)
                    {
                        best = Some((di, dist));
                    }
                }
                match best {
                    Some((di, dist)) if dist < 1.5 => {
                        let dog_f =
                            if self.tribes[tribe_idx].livestock.dogs > 0 { 1.5 } else { 1.0 };
                        // Per-minute kill chance (0.12/h equivalent).
                        let p_kill = 0.12 / 60.0 * dog_f * self.persons[idx].body.strength();
                        if self.rng.chance(p_kill) {
                            let deer = eco.deer.remove(di);
                            self.tribes[tribe_idx].store.meat_kg += deer.weight * 0.45;
                            self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
                        }
                    }
                    Some((di, _)) => {
                        let dp = eco.deer[di].pos;
                        self.persons[idx].walk_toward(dp, t.n, speed * 1.2);
                    }
                    None => {
                        self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
                    }
                }
                if hour >= 17 && self.persons[idx].goal == Goal::Hunt {
                    self.set_goal(idx, hour, Goal::Sleep);
                }
            }
        }
    }

    fn do_farm(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &HydroState,
        eco: &Eco,
        idx: usize,
        cell: u32,
        goal: Goal,
        hour: usize,
    ) {
        let tribe_idx = self.persons[idx].tribe as usize;
        // Iron tools and a draught ox make clearing ground far faster than
        // bare hands and digging sticks.
        let tr = &self.tribes[tribe_idx];
        let tool_f = if tr.tools.hoes > 0 { 1.0 } else { 0.35 };
        let ox_f = if tr.livestock.oxen > 0 { 2.0 } else { 1.0 };
        let strength =
            self.persons[idx].body.strength() * self.persons[idx].skills.farm * tool_f * ox_f;
        let Some(f) = self.fields.iter_mut().find(|f| f.cell == cell) else {
            self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
            return;
        };
        let mut done = false;
        match (&mut f.state, goal) {
            (FieldState::Fallow, Goal::Till(_)) => {
                f.state = FieldState::Tilling {
                    work_h_left: cfg.people.work.till_h_per_cell,
                };
            }
            (FieldState::Tilling { work_h_left }, Goal::Till(_)) => {
                *work_h_left -= strength / 60.0;
                if *work_h_left <= 0.0 {
                    f.state = FieldState::Tilled;
                    done = true;
                }
            }
            (FieldState::Tilled, Goal::Plant(_)) => {
                let store = &mut self.tribes[tribe_idx].store;
                // The farmer feels the soil: wet ground takes rice, half-dry
                // ground takes the hardier sweet potato.
                let i = cell as usize;
                let moist = if t.soil_cap[i] > 0.0 { hydro.soil[i] / t.soil_cap[i] } else { 0.0 };
                let want_rice = moist > 0.7;
                let rice_ok = store.rice_seed_kg >= cfg.crops.rice.seed_kg_cell;
                let tuber_ok = store.tuber_seed_kg >= cfg.crops.sweet_potato.seed_kg_cell;
                let crop = if want_rice && rice_ok {
                    Some((Crop::Rice, cfg.crops.rice.seed_kg_cell))
                } else if tuber_ok {
                    Some((Crop::SweetPotato, cfg.crops.sweet_potato.seed_kg_cell))
                } else if rice_ok {
                    Some((Crop::Rice, cfg.crops.rice.seed_kg_cell))
                } else {
                    None
                };
                if let Some((crop, seed)) = crop {
                    match crop {
                        Crop::Rice => self.tribes[tribe_idx].store.rice_seed_kg -= seed,
                        Crop::SweetPotato => self.tribes[tribe_idx].store.tuber_seed_kg -= seed,
                    }
                    f.state = FieldState::Planted { crop, growth: 0.0, stress_days: 0.0 };
                }
                done = true;
            }
            (FieldState::Ready { crop, yield_kg, .. }, Goal::Harvest(_)) => {
                let crop = *crop;
                let mut take = *yield_kg;
                f.state = FieldState::Fallow;
                let store = &mut self.tribes[tribe_idx].store;
                match crop {
                    Crop::Rice => {
                        // Keep seed for next season first.
                        let seed = (take * 0.12).min(60.0);
                        store.rice_seed_kg += seed;
                        take -= seed;
                        store.rice_kg += take;
                        self.harvest_rice_kg += take;
                    }
                    Crop::SweetPotato => {
                        let seed = (take * 0.08).min(40.0);
                        store.tuber_seed_kg += seed;
                        take -= seed;
                        store.tuber_kg += take;
                        self.harvest_tuber_kg += take;
                    }
                }
                done = true;
            }
            _ => {
                done = true;
            }
        }
        if done {
            self.complete_and_decide(cfg, hydro, t, eco, idx, hour);
        }
    }

    /// Clear a new plot: the nearest plain cell by the camp that is not
    /// already somebody's field. Returns its cell for tilling.
    fn claim_new_field(&mut self, t: &Terrain, tribe_idx: usize) -> Option<u32> {
        let camp = self.tribes[tribe_idx].camp;
        let cell = nearest_matching_rot(t, camp, 60, tribe_idx as u8, |i| {
            !t.ocean[i]
                && t.zone[i] == 2
                && !self.fields.iter().any(|f| f.cell == i as u32)
        })?;
        self.fields.push(Field {
            cell,
            tribe: tribe_idx as u8,
            state: FieldState::Fallow,
        });
        Some(cell)
    }

    fn feed_child(&mut self, cfg: &Config, idx: usize) {
        let infant = self.persons[idx].body.age_days < 550;
        // Water first: milk covers an infant; a weaned toddler is given camp
        // water, pathogens included.
        let mid = self.persons[idx].mother;
        let nursed = infant
            && mid
                .and_then(|m| self.persons.iter().find(|q| q.id == m))
                .map(|m| m.body.alive && m.body.nursing)
                .unwrap_or(false);
        if nursed {
            self.persons[idx].body.water_deficit_l = 0.0;
        } else if self.persons[idx].body.water_deficit_l > 0.2 {
            let l = self.persons[idx].body.water_deficit_l.min(1.2);
            self.persons[idx]
                .body
                .drink(l, cfg.people.diet.water_pathogen_per_l, 0.0);
        }
        let cap = self.persons[idx].body.reserve_cap(&cfg.people.body);
        let need = cap * 0.7 - self.persons[idx].body.reserve_kcal;
        if need <= 0.0 {
            return;
        }
        if nursed {
            // Energy from the mother (her burn already covers it).
            self.persons[idx].body.reserve_kcal += need.min(500.0);
            return;
        }
        let tribe_idx = self.persons[idx].tribe as usize;
        let got = take_kcal(&mut self.tribes[tribe_idx].store, cfg, need.min(900.0));
        // Weaning food carries camp water pathogens — this is where infant
        // and toddler mortality mostly comes from.
        let mut pathogen = if self.persons[idx].body.age_days < 4 * 365 { 0.03 } else { 0.01 };
        if self.tribes[tribe_idx].tools.pots == 0 {
            pathogen *= 3.0;
        }
        self.persons[idx].body.eat(got, &cfg.people.body, pathogen);
    }

    /// The scripted survival policy (NOT character behaviour — see module doc).
    fn forage_target(&self, t: &Terrain, eco: &Eco, idx: usize) -> Goal {
        let pos = self.persons[idx].pos;
        Goal::Forage(best_nearby(t, pos, 70, |i| eco.wild_food[i]))
    }

    fn fish_target(&self, t: &Terrain, tribe_idx: usize) -> Goal {
        let camp = self.tribes[tribe_idx].camp;
        Goal::Fish(
            nearest_matching_rot(t, camp, 60, tribe_idx as u8, |i| t.ocean[i]).unwrap_or(camp),
        )
    }

    fn decide(
        &mut self,
        cfg: &Config,
        hydro: &HydroState,
        t: &Terrain,
        eco: &Eco,
        idx: usize,
        hour: usize,
    ) -> Goal {
        let p = &self.persons[idx];
        let tribe_idx = p.tribe as usize;
        let night = !(6..19).contains(&hour);
        if p.body.thirst_feel() > 0.8 {
            return Goal::Drink;
        }
        // Feeling ill: lie down at camp (rest raises immune clearance).
        if p.body.pathogen > 1.2 {
            return Goal::Sleep;
        }
        if night || p.body.fatigue > 0.85 {
            return Goal::Sleep;
        }
        if p.body.hunger_feel(&cfg.people.body) > 0.35
            && self.tribes[tribe_idx].store.food_kcal(cfg) > 0.0
        {
            return Goal::Meal;
        }
        if p.body.is_child() {
            return Goal::Sleep; // children stay around camp
        }

        // Work: harvest > plant/till > food-getting by skill.
        let mut ready: Option<u32> = None;
        let mut tilled: Option<u32> = None;
        let mut fallow: Option<u32> = None;
        let mut tilling: Option<u32> = None;
        for f in &self.fields {
            if f.tribe as usize != tribe_idx {
                continue;
            }
            match f.state {
                FieldState::Ready { .. } if ready.is_none() => ready = Some(f.cell),
                FieldState::Tilled if tilled.is_none() => tilled = Some(f.cell),
                FieldState::Tilling { .. } if tilling.is_none() => tilling = Some(f.cell),
                FieldState::Fallow if fallow.is_none() => fallow = Some(f.cell),
                _ => {}
            }
        }
        if let Some(c) = ready {
            return Goal::Harvest(c);
        }
        let store = &self.tribes[tribe_idx].store;
        let days_of_food =
            store.food_kcal(cfg) / (2000.0 * self.tribes[tribe_idx].alive.max(1) as f64);
        let has_seed = store.rice_seed_kg >= cfg.crops.rice.seed_kg_cell
            || store.tuber_seed_kg >= cfg.crops.sweet_potato.seed_kg_cell;
        let meat_low = store.meat_kg < 80.0;
        // Skilled farmers always farm; when the granary thins, every able
        // hand joins the fields.
        if (p.skills.farm > 1.2 || days_of_food < 60.0) && has_seed {
            // Plant only into moist soil — a farmer can feel that the ground
            // is still dust; seeds sown into dust are wasted.
            if let Some(c) = tilled {
                let i = c as usize;
                let moist = if t.soil_cap[i] > 0.0 { hydro.soil[i] / t.soil_cap[i] } else { 0.0 };
                // Sweet potato tolerates half-dry ground; rice needs wet soil
                // (the choice itself happens at planting, do_farm).
                if moist > 0.2 {
                    return Goal::Plant(c);
                }
            }
            if let Some(c) = tilling {
                return Goal::Till(c);
            }
            if let Some(c) = fallow {
                return Goal::Till(c);
            }
            // All fields busy and the granary is thinning: clear new land.
            if days_of_food < 150.0 {
                if let Some(c) = self.claim_new_field(t, tribe_idx) {
                    return Goal::Till(c);
                }
            }
        }
        let fisher = self.persons[idx].skills.fish > 1.2;
        if days_of_food < 40.0 {
            if fisher {
                return self.fish_target(t, tribe_idx);
            }
            // Deep famine: everyone who can, fishes.
            if days_of_food < 15.0 && self.rng.chance(0.5) {
                return self.fish_target(t, tribe_idx);
            }
            if meat_low && self.rng.chance(0.25) {
                return Goal::Hunt;
            }
            return self.forage_target(t, eco, idx);
        }
        // Comfortable: light upkeep.
        if fisher {
            return self.fish_target(t, tribe_idx);
        }
        self.forage_target(t, eco, idx)
    }
}

fn activity_of(p: &Person) -> Activity {
    match p.goal {
        Goal::Sleep => Activity::Sleep,
        Goal::Idle => Activity::Rest,
        Goal::Meal | Goal::Drink => Activity::Light,
        Goal::Forage(_) | Goal::Fish(_) | Goal::Plant(_) | Goal::Harvest(_) => Activity::Work,
        Goal::Till(_) | Goal::Hunt => Activity::Heavy,
    }
}

/// Tobler-ish walking speed in cells/hour (10 m cells), off-path factor 0.6,
/// modified by age and condition.
fn move_speed_cells_h(p: &Person, _t: &Terrain) -> f64 {
    let base_kmh = 5.0 * 0.6;
    let s = p.body.strength().clamp(0.3, 1.0);
    base_kmh * 100.0 * (0.5 + 0.5 * s)
}

/// Draw `want` kcal from the store, perishables first, grain last.
fn take_kcal(store: &mut Store, cfg: &Config, want: f64) -> f64 {
    let d = &cfg.people.diet;
    let mut got = 0.0;
    let mut eat = |slot: &mut f64, kcal_per_kg: f64| {
        if got < want && kcal_per_kg > 0.0 {
            let take = ((want - got) / kcal_per_kg).min(*slot);
            *slot -= take;
            got += take * kcal_per_kg;
        }
    };
    eat(&mut store.fish_kg, d.kcal_fish);
    eat(&mut store.meat_kg, d.kcal_meat);
    eat(&mut store.wild_kg, d.kcal_wild);
    eat(&mut store.tuber_kg, d.kcal_tuber);
    eat(&mut store.rice_kg, d.kcal_rice);
    got
}

fn quadrant_of(t: &Terrain, cell: u32) -> usize {
    let n = t.n as i32;
    let (x, y) = ((cell as i32) % n - n / 2, (cell as i32) / n - n / 2);
    match (x + y >= 0, x - y >= 0) {
        (true, true) => 1,  // east
        (true, false) => 2, // south
        (false, false) => 3, // west
        (false, true) => 0, // north
    }
}

/// Rotate an offset k×90° counter-clockwise. Camp order N,E,S,W means tribe
/// k's surroundings are tribe 0's rotated by k — searching in the tribe's
/// local frame keeps the four starts geometrically identical (fairness).
fn rot_k(dx: i32, dy: i32, k: u8) -> (i32, i32) {
    match k % 4 {
        0 => (dx, dy),
        1 => (-dy, dx),
        2 => (-dx, -dy),
        _ => (dy, -dx),
    }
}

fn nearest_matching<F: Fn(usize) -> bool>(
    t: &Terrain,
    from: u32,
    max_r: i32,
    pred: F,
) -> Option<u32> {
    nearest_matching_rot(t, from, max_r, 0, pred)
}

/// Ring search in the tribe-local frame (see rot_k).
fn nearest_matching_rot<F: Fn(usize) -> bool>(
    t: &Terrain,
    from: u32,
    max_r: i32,
    k: u8,
    pred: F,
) -> Option<u32> {
    let n = t.n as i32;
    let (cx, cy) = ((from as i32) % n, (from as i32) / n);
    for r in 0..=max_r {
        for ldy in -r..=r {
            for ldx in -r..=r {
                if ldx.abs().max(ldy.abs()) != r {
                    continue;
                }
                let (dx, dy) = rot_k(ldx, ldy, k);
                let (x, y) = (cx + dx, cy + dy);
                if x < 0 || y < 0 || x >= n || y >= n {
                    continue;
                }
                let i = (y * n + x) as usize;
                if pred(i) {
                    return Some(i as u32);
                }
            }
        }
    }
    None
}

fn best_nearby<F: Fn(usize) -> f64>(t: &Terrain, from: u32, r: i32, score: F) -> u32 {
    let n = t.n as i32;
    let (cx, cy) = ((from as i32) % n, (from as i32) / n);
    let mut best = from;
    let mut best_s = f64::NEG_INFINITY;
    let step = 3;
    let mut dy = -r;
    while dy <= r {
        let mut dx = -r;
        while dx <= r {
            let (x, y) = (cx + dx, cy + dy);
            if x >= 0 && y >= 0 && x < n && y < n {
                let i = (y * n + x) as usize;
                if !t.ocean[i] {
                    let s = score(i);
                    if s > best_s {
                        best_s = s;
                        best = i as u32;
                    }
                }
            }
            dx += step;
        }
        dy += step;
    }
    best
}

fn crop_cfg(cfg: &Config, crop: Crop) -> &CropCfg {
    match crop {
        Crop::Rice => &cfg.crops.rice,
        Crop::SweetPotato => &cfg.crops.sweet_potato,
    }
}
