//! Water, conserved. Per cell: surface water, root-zone soil water,
//! groundwater (all metres of depth over the 10 m × 10 m cell). Streams and
//! the crater lake are emergent: rain → infiltration → percolation →
//! groundwater creep → spring overflow → downhill surface routing.

use crate::config::HydroCfg;
use crate::terrain::{Terrain, NO_FLOW};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Ledger {
    pub rain_in: f64,
    pub evap_out: f64,
    pub ocean_out: f64,
    /// Water taken by living things (none yet; wired for later milestones).
    pub biota_out: f64,
}

#[derive(Clone, Serialize, Deserialize)]
pub struct HydroState {
    pub surface: Vec<f64>,
    pub soil: Vec<f64>,
    pub gw: Vec<f64>,
    pub ledger: Ledger,
    pub initial_store: f64,
}

const WET_EPS: f64 = 1e-7;

impl HydroState {
    pub fn new(t: &Terrain) -> Self {
        let n = t.n * t.n;
        // Start with soil at 40% capacity and groundwater at 30%: a plausible
        // dry-season antecedent state. Counted in initial_store, so the
        // conservation audit holds from hour zero.
        let mut soil = vec![0.0; n];
        let mut gw = vec![0.0; n];
        for &i in &t.by_elev_desc {
            let i = i as usize;
            soil[i] = t.soil_cap[i] * 0.4;
            gw[i] = t.gw_cap[i] * 0.3;
        }
        let mut s = Self {
            surface: vec![0.0; n],
            soil,
            gw,
            ledger: Ledger::default(),
            initial_store: 0.0,
        };
        s.initial_store = s.stored(t);
        s
    }

    /// Forget all flows so far and re-baseline the audit on current stores.
    /// Used once after spin-up, never during a run.
    pub fn reset_ledger(&mut self, t: &Terrain) {
        self.ledger = Ledger::default();
        self.initial_store = self.stored(t);
    }

    pub fn stored(&self, t: &Terrain) -> f64 {
        let mut sum = 0.0;
        for &i in &t.by_elev_desc {
            let i = i as usize;
            sum += self.surface[i] + self.soil[i] + self.gw[i];
        }
        sum
    }

    /// |in - out - Δstored| relative to throughput. Should stay ~1e-12.
    pub fn conservation_error(&self, t: &Terrain) -> f64 {
        let l = &self.ledger;
        let lhs = self.initial_store + l.rain_in;
        let rhs = self.stored(t) + l.evap_out + l.ocean_out + l.biota_out;
        (lhs - rhs).abs() / lhs.max(1.0)
    }

    pub fn step_hour(
        &mut self,
        t: &Terrain,
        cfg: &HydroCfg,
        rain_m: f64,
        pet_m_h: f64,
        daylight: bool,
    ) {
        // 1. Rain falls on land. (Rain on ocean never enters the ledger.)
        if rain_m > 0.0 {
            for &i in &t.by_elev_desc {
                self.surface[i as usize] += rain_m;
            }
            self.ledger.rain_in += rain_m * t.land_count as f64;
        }

        // 2.–4. Vertical column + groundwater creep, high to low so pushed
        // groundwater is handled by lower cells within the same hour.
        for &iu in &t.by_elev_desc {
            let i = iu as usize;

            // Infiltration: surface -> soil.
            let f = self.surface[i]
                .min(t.infil[i])
                .min(t.soil_cap[i] - self.soil[i]);
            if f > 0.0 {
                self.surface[i] -= f;
                self.soil[i] += f;
            }

            // Percolation: soil -> groundwater, faster when soil is wet.
            if t.soil_cap[i] > 0.0 {
                let frac = self.soil[i] / t.soil_cap[i];
                let p = (cfg.perc_m_h * frac * frac)
                    .min(self.soil[i])
                    .min(t.gw_cap[i] - self.gw[i]);
                if p > 0.0 {
                    self.soil[i] -= p;
                    self.gw[i] += p;
                }
            }

            // Groundwater creep downhill along the static descent target.
            let target = t.flow_to[i];
            if target != NO_FLOW {
                let q = self.gw[i] * cfg.gw_flow_per_h;
                if q > 0.0 {
                    self.gw[i] -= q;
                    let j = target as usize;
                    if t.ocean[j] {
                        self.ledger.ocean_out += q;
                    } else {
                        self.gw[j] += q;
                    }
                }
            }

            // Springs: groundwater above capacity surfaces here.
            let over = self.gw[i] - t.gw_cap[i];
            if over > 0.0 {
                self.gw[i] = t.gw_cap[i];
                self.surface[i] += over;
            }
        }

        // 5. Evaporation during daylight: open water first, then soil.
        if daylight && pet_m_h > 0.0 {
            for &iu in &t.by_elev_desc {
                let i = iu as usize;
                let es = self.surface[i].min(pet_m_h);
                self.surface[i] -= es;
                let mut e = es;
                if t.soil_cap[i] > 0.0 && es < pet_m_h {
                    let frac = self.soil[i] / t.soil_cap[i];
                    let esoil = ((pet_m_h - es) * cfg.soil_evap_frac * frac).min(self.soil[i]);
                    self.soil[i] -= esoil;
                    e += esoil;
                }
                self.ledger.evap_out += e;
            }
        }

        // 6. Surface routing: move water toward the lowest-head neighbour.
        // Head = elevation + surface depth, so a filling lake spreads out and
        // eventually spills over the lowest point of its rim (the notches).
        for _ in 0..cfg.route_passes {
            let mut moved = false;
            for &iu in &t.by_elev_desc {
                let i = iu as usize;
                let s = self.surface[i];
                if s <= WET_EPS {
                    continue;
                }
                let head = t.elev[i] + s;
                let mut best = usize::MAX;
                let mut best_head = head;
                for j in t.neighbours8(i) {
                    let h = t.elev[j] + if t.ocean[j] { 0.0 } else { self.surface[j] };
                    if h < best_head {
                        best_head = h;
                        best = j;
                    }
                }
                if best == usize::MAX {
                    continue;
                }
                let q = (cfg.route_frac * (head - best_head)).min(s);
                if q <= 0.0 {
                    continue;
                }
                self.surface[i] -= q;
                if t.ocean[best] {
                    self.ledger.ocean_out += q;
                } else {
                    self.surface[best] += q;
                }
                moved = true;
            }
            if !moved {
                break;
            }
        }
    }
}
