//! All tunable world parameters live in data/*.json so calibration touches
//! data, not code (SPEC §12).

use serde::{Deserialize, Serialize};
use std::path::Path;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ClimateCfg {
    pub monthly_rain_mm: [f64; 12],
    pub monthly_rain_days: [f64; 12],
    pub monthly_temp_c: [f64; 12],
    pub monthly_rh: [f64; 12],
    pub monthly_wind_ms: [f64; 12],
    pub monthly_pet_mm_day: [f64; 12],
    pub typhoon_per_year_mean: f64,
    pub typhoon_rain_mm: [f64; 2],
    pub typhoon_wind_ms: [f64; 2],
    pub typhoon_days: [u32; 2],
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SoilZoneCfg {
    /// Water the root zone can hold, in metres.
    pub soil_cap_m: f64,
    /// Max infiltration from surface into soil, metres per hour.
    pub infil_m_h: f64,
    /// Groundwater storage capacity, metres.
    pub gw_cap_m: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TerrainCfg {
    pub grid: usize,
    pub cell_m: f64,
    /// Island radius as a fraction of half the grid width.
    pub island_r_frac: f64,
    pub peak_m: f64,
    pub crater_floor_m: f64,
    pub crater_rim_frac: f64,
    pub notch_m: f64,
    pub valley_depth_m: f64,
    pub noise_amp_plain_m: f64,
    pub noise_amp_slope_m: f64,
    pub sand: SoilZoneCfg,
    pub plain: SoilZoneCfg,
    pub hill: SoilZoneCfg,
    pub rock: SoilZoneCfg,
    pub crater: SoilZoneCfg,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HydroCfg {
    /// Soil -> groundwater percolation rate at saturation, metres per hour.
    pub perc_m_h: f64,
    /// Fraction of groundwater moved downhill per hour.
    pub gw_flow_per_h: f64,
    /// Fraction of surface head difference moved per routing pass.
    pub route_frac: f64,
    /// Surface routing passes per hour.
    pub route_passes: u32,
    /// Soil evaporation as a fraction of PET at full saturation.
    pub soil_evap_frac: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GrassCfg {
    /// Standing-crop capacity (kg dry matter per 100 m² cell) by zone index.
    pub k_by_zone: [f64; 6],
    pub growth_day: f64,
    /// Water cost of growth, litres per kg dry matter.
    pub water_l_per_kg: f64,
    /// Roots/seed bank that grazing cannot remove, kg.
    pub floor_kg: f64,
    pub temp_lo: f64,
    pub temp_hi: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TreeCfg {
    pub k_by_zone: [f64; 6],
    pub init_frac_by_zone: [f64; 6],
    pub growth_day: f64,
    /// How much full canopy suppresses grass capacity (0..1).
    pub shade: f64,
    /// Transpiration at full canopy and wet soil, metres per day.
    pub transp_m_day: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DeerCfg {
    pub initial_count: u32,
    pub adult_female_kg: f64,
    pub adult_male_kg: f64,
    /// Daily dry-matter intake as a fraction of body weight.
    pub intake_frac: f64,
    pub water_l_day: f64,
    pub gestation_days: u32,
    /// Day-of-year window of the rut.
    pub mating_doy: [u32; 2],
    pub maturity_days: u32,
    pub max_age_years: u32,
    pub fawn_kg: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EcoCfg {
    pub grass: GrassCfg,
    pub tree: TreeCfg,
    pub deer: DeerCfg,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Config {
    pub climate: ClimateCfg,
    pub terrain: TerrainCfg,
    pub hydro: HydroCfg,
    pub eco: EcoCfg,
}

impl Config {
    pub fn load(data_dir: &Path) -> Result<Self, String> {
        let read = |name: &str| -> Result<String, String> {
            std::fs::read_to_string(data_dir.join(name))
                .map_err(|e| format!("read {name}: {e}"))
        };
        let climate: ClimateCfg = serde_json::from_str(&read("climate.json")?)
            .map_err(|e| format!("parse climate.json: {e}"))?;
        let terrain: TerrainCfg = serde_json::from_str(&read("terrain.json")?)
            .map_err(|e| format!("parse terrain.json: {e}"))?;
        let hydro: HydroCfg = serde_json::from_str(&read("hydro.json")?)
            .map_err(|e| format!("parse hydro.json: {e}"))?;
        let eco: EcoCfg = serde_json::from_str(&read("ecology.json")?)
            .map_err(|e| format!("parse ecology.json: {e}"))?;
        Ok(Config { climate, terrain, hydro, eco })
    }
}
