//! Weather input: daily values generated from monthly statistics (data from
//! SPEC appendix A). Weather only says how much rain and wind arrive; every
//! consequence is computed by the world.

use crate::config::ClimateCfg;
use crate::rng::Rng;
use serde::{Deserialize, Serialize};

pub const MONTH_DAYS: [u32; 12] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
pub const YEAR_DAYS: usize = 365;

#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize)]
pub struct DayWeather {
    pub rain_mm: f64,
    pub temp_c: f64,
    pub rh: f64,
    pub wind_ms: f64,
    pub typhoon: bool,
}

pub fn month_of_day(doy: usize) -> usize {
    let mut d = doy as u32;
    for (m, &len) in MONTH_DAYS.iter().enumerate() {
        if d < len {
            return m;
        }
        d -= len;
    }
    11
}

pub struct WeatherGen {
    cfg: ClimateCfg,
    rng: Rng,
}

impl WeatherGen {
    pub fn new(cfg: ClimateCfg, rng: Rng) -> Self {
        Self { cfg, rng }
    }

    pub fn gen_year(&mut self) -> Vec<DayWeather> {
        let c = &self.cfg;
        let mut days = vec![DayWeather::default(); YEAR_DAYS];

        for (doy, day) in days.iter_mut().enumerate() {
            let m = month_of_day(doy);
            let p_wet = (c.monthly_rain_days[m] / MONTH_DAYS[m] as f64).min(1.0);
            if self.rng.chance(p_wet) {
                let mean = c.monthly_rain_mm[m] / c.monthly_rain_days[m].max(0.5);
                let u = self.rng.f64();
                day.rain_mm = (-(1.0 - u).ln() * mean).clamp(0.2, mean * 6.0);
            }
            day.temp_c = c.monthly_temp_c[m] + self.rng.range_f64(-1.5, 1.5);
            day.rh = (c.monthly_rh[m] + self.rng.range_f64(-5.0, 5.0)).clamp(40.0, 100.0);
            day.wind_ms = c.monthly_wind_ms[m] * self.rng.range_f64(0.6, 1.4);
        }

        // Typhoons affecting this island (appendix A: Taiwan mean 3.3/yr,
        // island hit ratio assumed 0.5 -> cfg mean).
        let count = self.rng.poisson(self.cfg.typhoon_per_year_mean);
        for _ in 0..count {
            let jul1 = 181usize; // day-of-year of July 1 (non-leap)
            let sep30 = 272usize;
            let start = jul1 + self.rng.below((sep30 - jul1) as u64) as usize;
            let dur = self.cfg.typhoon_days[0]
                + self.rng.below((self.cfg.typhoon_days[1] - self.cfg.typhoon_days[0] + 1) as u64)
                    as u32;
            let total_rain =
                self.rng.range_f64(self.cfg.typhoon_rain_mm[0], self.cfg.typhoon_rain_mm[1]);
            let wind = self.rng.range_f64(self.cfg.typhoon_wind_ms[0], self.cfg.typhoon_wind_ms[1]);
            for d in 0..dur as usize {
                if start + d >= YEAR_DAYS {
                    break;
                }
                let day = &mut days[start + d];
                day.typhoon = true;
                day.rain_mm += total_rain / dur as f64;
                day.wind_ms = day.wind_ms.max(wind);
                day.rh = day.rh.max(90.0);
            }
        }
        days
    }

    pub fn pet_mm_day(&self, doy: usize) -> f64 {
        self.cfg.monthly_pet_mm_day[month_of_day(doy)]
    }

    /// For snapshots: the generator is cfg + rng, so the rng is its state.
    pub fn rng_state(&self) -> Rng {
        self.rng.clone()
    }
}
