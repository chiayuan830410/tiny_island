//! The world clock: fields tick hourly (D10); agents will join as events in
//! a later milestone.

use crate::config::Config;
use crate::eco::Eco;
use crate::hydro::HydroState;
use crate::people::People;
use crate::rng::Rng;
use crate::terrain::{self, Terrain};
use crate::weather::{month_of_day, DayWeather, WeatherGen, YEAR_DAYS};

pub const HOURS_PER_DAY: u64 = 24;
pub const HOURS_PER_YEAR: u64 = HOURS_PER_DAY * YEAR_DAYS as u64;
pub const MIN_PER_HOUR: u64 = 60;

pub struct World {
    pub cfg: Config,
    pub seed: u64,
    pub terrain: Terrain,
    pub hydro: HydroState,
    pub eco: Eco,
    pub people: People,
    weather: WeatherGen,
    day_rng: Rng,
    /// Simulation clock in minutes (D24). Hours/days derive from it.
    pub clock_min: u64,
    pub year: Vec<DayWeather>,
    /// Rain planned for each hour of the current day, metres.
    rain_plan: [f64; 24],
    pub today: DayWeather,
}

impl World {
    pub fn new(cfg: Config, seed: u64) -> Self {
        let mut root = Rng::new(seed);
        let mut terrain_rng = root.fork(1);
        let weather_rng = root.fork(2);
        let day_rng = root.fork(3);
        let eco_rng = root.fork(4);
        let terrain = terrain::generate(&cfg.terrain, &mut terrain_rng);
        let mut hydro = HydroState::new(&terrain);
        let mut weather = WeatherGen::new(cfg.climate.clone(), weather_rng);

        // Hydrology spin-up: run one weather year so groundwater, streams and
        // the lake are in a realistic state before any life appears. The
        // ledger is reset afterwards; conservation audits start from here.
        let mut warm_rng = root.fork(5);
        let warm_year = weather.gen_year();
        for (doy, day) in warm_year.iter().enumerate() {
            let mut plan = [0.0f64; 24];
            if day.rain_mm > 0.0 {
                let hours = if day.typhoon { 18 } else { 2 + warm_rng.below(6) as usize };
                let start = warm_rng.below((24 - hours) as u64 + 1) as usize;
                for h in start..start + hours {
                    plan[h] = day.rain_mm / 1000.0 / hours as f64;
                }
            }
            let pet_m_h = weather.pet_mm_day(doy) / 1000.0 / 12.0;
            for (h, rain) in plan.iter().enumerate() {
                hydro.step_hour(&terrain, &cfg.hydro, *rain, pet_m_h, (6..18).contains(&h));
            }
        }
        hydro.reset_ledger(&terrain);

        let eco = Eco::new(&cfg.eco, &terrain, eco_rng);
        let people = People::new(root.fork(6));
        let year = weather.gen_year();
        let mut w = World {
            cfg,
            seed,
            terrain,
            hydro,
            eco,
            people,
            weather,
            day_rng,
            clock_min: 0,
            year,
            rain_plan: [0.0; 24],
            today: DayWeather::default(),
        };
        w.plan_day();
        w
    }

    pub fn clock_h(&self) -> u64 {
        self.clock_min / MIN_PER_HOUR
    }

    pub fn doy(&self) -> usize {
        ((self.clock_h() / HOURS_PER_DAY) % YEAR_DAYS as u64) as usize
    }

    pub fn sim_year(&self) -> u64 {
        self.clock_h() / HOURS_PER_YEAR
    }

    fn plan_day(&mut self) {
        self.today = self.year[self.doy()];
        self.rain_plan = [0.0; 24];
        if self.today.rain_mm > 0.0 {
            // Spread today's rain over a contiguous block of hours; typhoon
            // rain falls most of the day.
            let hours = if self.today.typhoon {
                18
            } else {
                2 + self.day_rng.below(6) as usize
            };
            let start = self.day_rng.below((24 - hours) as u64 + 1) as usize;
            let per = self.today.rain_mm / 1000.0 / hours as f64;
            for h in start..start + hours {
                self.rain_plan[h] = per;
            }
        }
    }

    /// One simulation minute. Fields tick on the hour boundary; people tick
    /// every minute (D24).
    pub fn step_minute(&mut self) {
        if self.clock_min % MIN_PER_HOUR == 0 {
            let hour = (self.clock_h() % HOURS_PER_DAY) as usize;
            if hour == 0 {
                if self.doy() == 0 && self.clock_min > 0 {
                    self.year = self.weather.gen_year();
                }
                self.plan_day();
                let doy = self.doy();
                let temp = self.today.temp_c;
                self.eco
                    .step_day(&self.cfg.eco, &self.terrain, &mut self.hydro, temp, doy);
                if !self.people.landed() && doy as u32 == self.cfg.people.spawn.landing_doy {
                    self.people
                        .spawn_tribes(&self.cfg, &self.terrain, &self.hydro);
                }
            }
            let pet_m_h = self.weather.pet_mm_day(self.doy()) / 1000.0 / 12.0;
            let daylight = (6..18).contains(&hour);
            self.hydro.step_hour(
                &self.terrain,
                &self.cfg.hydro,
                self.rain_plan[hour],
                pet_m_h,
                daylight,
            );
        }
        let today = self.today;
        self.people.step_minute(
            &self.cfg,
            &self.terrain,
            &mut self.hydro,
            &mut self.eco,
            self.clock_min,
            &today,
        );
        self.clock_min += 1;
    }

    pub fn step_hour(&mut self) {
        for _ in 0..MIN_PER_HOUR {
            self.step_minute();
        }
    }

    pub fn step_year(&mut self) {
        for _ in 0..HOURS_PER_YEAR {
            self.step_hour();
        }
    }

    pub fn month(&self) -> usize {
        month_of_day(self.doy())
    }

    pub fn snapshot(&self) -> crate::save::Snapshot {
        crate::save::Snapshot {
            seed: self.seed,
            clock_min: self.clock_min,
            hydro: self.hydro.clone(),
            eco: self.eco.clone(),
            people: self.people.clone(),
            weather_rng: self.weather.rng_state(),
            day_rng: self.day_rng.clone(),
            year: self.year.clone(),
            rain_plan: self.rain_plan,
            today: self.today,
        }
    }

    /// Rebuild a world from a snapshot: terrain is regenerated from the seed
    /// (bit-identical), everything mutable comes from the snapshot. No
    /// spin-up, no extra rng draws.
    pub fn from_snapshot(cfg: Config, s: crate::save::Snapshot) -> Self {
        let mut root = Rng::new(s.seed);
        let mut terrain_rng = root.fork(1);
        let terrain = terrain::generate(&cfg.terrain, &mut terrain_rng);
        let weather = WeatherGen::new(cfg.climate.clone(), s.weather_rng);
        World {
            seed: s.seed,
            terrain,
            hydro: s.hydro,
            eco: s.eco,
            people: s.people,
            weather,
            day_rng: s.day_rng,
            clock_min: s.clock_min,
            year: s.year,
            rain_plan: s.rain_plan,
            today: s.today,
            cfg,
        }
    }
}
