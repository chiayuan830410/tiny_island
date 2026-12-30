//! Snapshots: everything mutable, plus the seed. Terrain is regenerated
//! deterministically from the seed on restore (it is immutable until
//! terraforming lands, at which point it joins the snapshot).

use crate::actors::Actors;
use crate::eco::Eco;
use crate::entity::Entities;
use crate::hydro::HydroState;
use crate::people::People;
use crate::rng::Rng;
use crate::weather::DayWeather;
use serde::{Deserialize, Serialize};

#[derive(Clone, Serialize, Deserialize)]
pub struct Snapshot {
    pub seed: u64,
    pub clock_min: u64,
    pub hydro: HydroState,
    pub eco: Eco,
    pub people: People,
    pub entities: Entities,
    pub actors: Actors,
    pub weather_rng: Rng,
    pub day_rng: Rng,
    pub year: Vec<DayWeather>,
    pub rain_plan: [f64; 24],
    pub today: DayWeather,
}

impl Snapshot {
    pub fn to_bytes(&self) -> Vec<u8> {
        bincode::serialize(self).expect("snapshot encode")
    }

    pub fn from_bytes(b: &[u8]) -> Result<Self, String> {
        bincode::deserialize(b).map_err(|e| e.to_string())
    }
}
