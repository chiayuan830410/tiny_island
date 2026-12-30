//! Human physiology. No hit points, no scripted death rates (SPEC §4.1):
//! each quantity drifts by causes, and death happens when a physiological
//! limit is crossed. Parameters live in data/people.json.

use crate::config::BodyCfg;
use crate::rng::Rng;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Activity {
    Sleep,
    Rest,
    Light,
    Work,
    Heavy,
}

impl Activity {
    fn kcal_mult(self) -> f64 {
        match self {
            Activity::Sleep => 1.0,
            Activity::Rest => 1.3,
            Activity::Light => 1.7,
            Activity::Work => 2.3,
            Activity::Heavy => 2.9,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Body {
    pub weight_kg: f64,
    pub age_days: u32,
    pub female: bool,
    /// Litres of body water missing. 0 = hydrated.
    pub water_deficit_l: f64,
    /// Energy reserve (fat + glycogen), kcal.
    pub reserve_kcal: f64,
    /// 1.0 = full blood volume.
    pub blood_frac: f64,
    /// Gut/systemic pathogen load; ~1 feels sick, growth beyond clearing
    /// capacity ends in septic collapse.
    pub pathogen: f64,
    /// 0 fresh .. 1 exhausted.
    pub fatigue: f64,
    pub pregnant_days: Option<u16>,
    /// Still nursing an infant (raises needs).
    pub nursing: bool,
    pub alive: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DeathRecord {
    pub cause: String,
}

impl Body {
    pub fn new_adult(cfg: &BodyCfg, female: bool, age_years: f64, rng: &mut Rng) -> Self {
        let base = if female { cfg.adult_female_kg } else { cfg.adult_male_kg };
        let weight_kg = base * rng.range_f64(0.92, 1.08);
        Body {
            weight_kg,
            age_days: (age_years * 365.0) as u32,
            female,
            water_deficit_l: 0.0,
            reserve_kcal: cfg.reserve_max_kcal * (weight_kg / 60.0) * 0.8,
            blood_frac: 1.0,
            pathogen: 0.0,
            fatigue: 0.3,
            pregnant_days: None,
            nursing: false,
            alive: true,
        }
    }

    pub fn newborn(cfg: &BodyCfg, female: bool) -> Self {
        Body {
            weight_kg: 3.0,
            age_days: 0,
            female,
            water_deficit_l: 0.0,
            reserve_kcal: cfg.reserve_max_kcal * 0.05,
            blood_frac: 1.0,
            pathogen: 0.0,
            fatigue: 0.0,
            pregnant_days: None,
            nursing: false,
            alive: true,
        }
    }

    pub fn age_years(&self) -> f64 {
        self.age_days as f64 / 365.0
    }

    /// Energy storage capacity scales with body size.
    pub fn reserve_cap(&self, cfg: &BodyCfg) -> f64 {
        cfg.reserve_max_kcal * (self.weight_kg / 60.0)
    }

    pub fn is_child(&self) -> bool {
        self.age_days < 14 * 365
    }

    /// Strength and work capacity relative to a prime adult male.
    pub fn strength(&self) -> f64 {
        let age = self.age_years();
        let age_f = if age < 16.0 {
            (age / 16.0).powf(1.5)
        } else if age < 50.0 {
            1.0
        } else {
            (1.0 - (age - 50.0) / 45.0).max(0.25)
        };
        let sex_f = if self.female { 0.8 } else { 1.0 };
        let hunger_f = (self.reserve_kcal / (self.weight_kg * 330.0)).clamp(0.3, 1.0);
        let sick_f = if self.pathogen > 1.0 { 0.5 } else { 1.0 };
        let tired_f = 1.0 - 0.5 * self.fatigue;
        age_f * sex_f * hunger_f * sick_f * tired_f
    }

    /// Immune clearing capacity (per day). Collapses with malnutrition,
    /// exhaustion, infancy and old age — this is where "elderly die of a
    /// common flux" and infant mortality come from.
    fn immunity(&self, cfg: &BodyCfg) -> f64 {
        let age = self.age_years();
        let age_f = if age < 0.5 {
            0.32
        } else if age < 2.0 {
            0.44
        } else if age < 6.0 {
            0.75
        } else if age < 55.0 {
            1.0
        } else {
            (1.0 - (age - 55.0) / 35.0).max(0.1)
        };
        let food_f = (self.reserve_kcal / (self.reserve_cap(cfg) * 0.5)).clamp(0.2, 1.0);
        let rest_f = 1.0 - 0.4 * self.fatigue;
        let preg_f = if self.pregnant_days.is_some() { 0.85 } else { 1.0 };
        age_f * food_f * rest_f * preg_f
    }

    pub fn thirst_feel(&self) -> f64 {
        (self.water_deficit_l / (self.weight_kg * 0.02)).clamp(0.0, 5.0)
    }

    pub fn hunger_feel(&self, cfg: &BodyCfg) -> f64 {
        (1.0 - self.reserve_kcal / self.reserve_cap(cfg)).clamp(0.0, 1.0)
    }

    /// Drink `litres`; `pathogen_per_l` describes how foul the source is.
    /// Salinity (fraction of seawater) costs net body water (SPEC 附錄 B).
    pub fn drink(&mut self, litres: f64, pathogen_per_l: f64, sea_frac: f64) {
        let net = litres * (1.0 - 2.0 * sea_frac);
        self.water_deficit_l = (self.water_deficit_l - net).max(0.0);
        self.pathogen += litres * pathogen_per_l;
        if sea_frac > 0.2 {
            // Magnesium/sulfate purge.
            self.pathogen += litres * 0.1;
        }
    }

    pub fn eat(&mut self, kcal: f64, cfg: &BodyCfg, pathogen: f64) {
        self.reserve_kcal = (self.reserve_kcal + kcal).min(self.reserve_cap(cfg));
        self.pathogen += pathogen;
    }

    /// One hour of life. Returns Some(cause) at the moment of death.
    pub fn tick_hour(
        &mut self,
        cfg: &BodyCfg,
        act: Activity,
        temp_c: f64,
        rng: &mut Rng,
    ) -> Option<DeathRecord> {
        if !self.alive {
            return None;
        }
        let h = 1.0 / 24.0;

        // Water: base need plus heat, exertion and sickness (diarrhoea).
        // Every term scales with body size.
        let size = self.weight_kg / 60.0;
        let mut need_l = cfg.water_l_day * size;
        if temp_c > 25.0 {
            need_l += 0.12 * (temp_c - 25.0) * size;
        }
        if matches!(act, Activity::Work | Activity::Heavy) {
            need_l += 1.0 * size;
        }
        if self.pathogen > 1.0 {
            need_l += 2.0 * size; // fluid loss while sick
        }
        if self.nursing {
            need_l += 0.7;
        }
        self.water_deficit_l += need_l * h;

        // Energy.
        let bmr = cfg.bmr_kcal_per_kg * self.weight_kg;
        let mut burn = bmr * act.kcal_mult();
        if self.pathogen > 1.0 {
            burn *= 1.15; // fever
        }
        if let Some(d) = self.pregnant_days {
            if d > 90 {
                burn += 300.0;
            }
        }
        if self.nursing {
            burn += 500.0;
        }
        self.reserve_kcal -= burn * h;

        // Growth (aging itself advances in the daily people pass).
        if self.age_days < 16 * 365 {
            let target = 3.0
                + (if self.female { cfg.adult_female_kg } else { cfg.adult_male_kg } - 3.0)
                    * (self.age_days as f64 / (16.0 * 365.0));
            if self.weight_kg < target && self.reserve_kcal > cfg.reserve_max_kcal * 0.3 {
                self.weight_kg += 0.012 * h * 24.0;
            }
        }

        // Pathogens: exponential growth vs saturating immune clearance
        // (Michaelis–Menten). Healthy bodies hold small loads at a low
        // equilibrium; weak immunity (infants, elderly, starving) lets the
        // same exposure run away.
        if self.pathogen > 0.0 {
            let grow = cfg.pathogen_grow_day * self.pathogen;
            let clear = cfg.pathogen_clear_day * self.immunity(cfg) * self.pathogen
                / (0.3 + self.pathogen);
            self.pathogen = (self.pathogen + (grow - clear) * h).max(0.0);
        }

        // Blood regeneration.
        self.blood_frac = (self.blood_frac + 0.015 * h).min(1.0);

        // Fatigue.
        self.fatigue = match act {
            Activity::Sleep => (self.fatigue - 0.09).max(0.0),
            Activity::Rest => (self.fatigue - 0.02).max(0.0),
            Activity::Light => (self.fatigue + 0.015).min(1.0),
            Activity::Work => (self.fatigue + 0.035).min(1.0),
            Activity::Heavy => (self.fatigue + 0.06).min(1.0),
        };

        // Physiological limits.
        if self.water_deficit_l > self.weight_kg * cfg.dehydration_death_frac {
            self.alive = false;
            return Some(DeathRecord { cause: "dehydration".into() });
        }
        if self.reserve_kcal <= 0.0 {
            self.alive = false;
            return Some(DeathRecord { cause: "starvation".into() });
        }
        if self.blood_frac < 0.55 {
            self.alive = false;
            return Some(DeathRecord { cause: "blood loss".into() });
        }
        if self.pathogen > cfg.pathogen_death_load {
            self.alive = false;
            let age = self.age_years();
            let cause = if age < 5.0 {
                "infant infection"
            } else if age > 55.0 {
                "infection in old age"
            } else {
                "infection"
            };
            return Some(DeathRecord { cause: cause.into() });
        }
        // Senile collapse: past the frailty age the body keeps less reserve
        // and immunity fades; a final failure point still needs a seed of
        // randomness (SPEC allows a small seeded luck component).
        if self.age_years() > cfg.frailty_age_years {
            let over = self.age_years() - cfg.frailty_age_years;
            let p_day = (over / 25.0).powi(2) * 0.01;
            if rng.chance(p_day * h) {
                self.alive = false;
                return Some(DeathRecord { cause: "old age".into() });
            }
        }
        None
    }
}
