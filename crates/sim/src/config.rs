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
pub struct FishCfg {
    pub k_kg_per_quadrant: f64,
    pub regen_day: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WildFoodCfg {
    /// Daily edible yield (fruit, shoots) per kg of tree biomass.
    pub from_tree_day: f64,
    pub cap_kg: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EcoCfg {
    pub grass: GrassCfg,
    pub tree: TreeCfg,
    pub deer: DeerCfg,
    pub fish: FishCfg,
    pub wild: WildFoodCfg,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BodyCfg {
    pub adult_female_kg: f64,
    pub adult_male_kg: f64,
    pub water_l_day: f64,
    pub bmr_kcal_per_kg: f64,
    pub reserve_max_kcal: f64,
    pub dehydration_death_frac: f64,
    pub pathogen_grow_day: f64,
    pub pathogen_clear_day: f64,
    pub pathogen_death_load: f64,
    pub frailty_age_years: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DietCfg {
    pub kcal_rice: f64,
    pub kcal_tuber: f64,
    pub kcal_fish: f64,
    pub kcal_meat: f64,
    pub kcal_wild: f64,
    pub meal_kcal: f64,
    pub water_pathogen_per_l: f64,
    pub fish_spoil_day: f64,
    pub meat_spoil_day: f64,
    pub tuber_spoil_day: f64,
    pub grain_spoil_day: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorkCfg {
    pub till_h_per_cell: f64,
    pub forage_kg_h: f64,
    pub fish_kg_h: f64,
    pub hunt_range_cells: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SpawnCfg {
    /// Day-of-year the boats land (year 0).
    pub landing_doy: u32,
    pub field_cells: u32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PeopleCfg {
    pub body: BodyCfg,
    pub diet: DietCfg,
    pub work: WorkCfg,
    pub spawn: SpawnCfg,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CropCfg {
    pub days: u32,
    pub yield_kg_cell: f64,
    pub seed_kg_cell: f64,
    pub water_l_per_kg: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CropsCfg {
    pub rice: CropCfg,
    pub sweet_potato: CropCfg,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Good {
    pub id: String,
    pub price_tael_per_unit: f64,
    pub weight_kg: f64,
    #[serde(default)]
    pub note: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GoodsCfg {
    pub weight_limit_kg: f64,
    pub silver_tael: f64,
    pub goods: Vec<Good>,
    pub default_pack: serde_json::Map<String, serde_json::Value>,
}

impl GoodsCfg {
    pub fn good(&self, id: &str) -> Option<&Good> {
        self.goods.iter().find(|g| g.id == id)
    }

    /// Quantity of `id` in a pack map (ignores underscore-prefixed keys).
    pub fn pack_qty(pack: &serde_json::Map<String, serde_json::Value>, id: &str) -> f64 {
        pack.get(id).and_then(|v| v.as_f64()).unwrap_or(0.0)
    }

    /// A random pack that respects both limits: buy random lots in random
    /// order until nothing more fits. Used to probe for dominant packings
    /// (SPEC phase 2); a pack with no food is a legitimate (bad) choice.
    pub fn random_pack(&self, rng: &mut crate::rng::Rng) -> serde_json::Map<String, serde_json::Value> {
        let mut pack = serde_json::Map::new();
        let mut cost = 0.0;
        let mut weight = 0.0;
        for _ in 0..80 {
            let g = &self.goods[rng.below(self.goods.len() as u64) as usize];
            let qty = if g.weight_kg >= 20.0 || g.price_tael_per_unit >= 1.0 {
                1.0
            } else if g.weight_kg >= 1.0 && g.price_tael_per_unit < 0.02 {
                (rng.below(6) as f64 + 1.0) * 100.0 // bulk: rice, seed, salt
            } else {
                rng.below(4) as f64 + 1.0
            };
            if cost + g.price_tael_per_unit * qty <= self.silver_tael
                && weight + g.weight_kg * qty <= self.weight_limit_kg
            {
                cost += g.price_tael_per_unit * qty;
                weight += g.weight_kg * qty;
                let cur = Self::pack_qty(&pack, &g.id);
                pack.insert(g.id.clone(), serde_json::json!(cur + qty));
            }
        }
        pack
    }

    /// Validate cost and weight of a pack; Err describes the violation.
    pub fn validate_pack(
        &self,
        pack: &serde_json::Map<String, serde_json::Value>,
    ) -> Result<(f64, f64), String> {
        let mut cost = 0.0;
        let mut weight = 0.0;
        for (k, v) in pack {
            if k.starts_with('_') {
                continue;
            }
            let qty = v.as_f64().ok_or_else(|| format!("bad qty for {k}"))?;
            let g = self.good(k).ok_or_else(|| format!("unknown good {k}"))?;
            cost += g.price_tael_per_unit * qty;
            weight += g.weight_kg * qty;
        }
        if cost > self.silver_tael + 1e-9 {
            return Err(format!("cost {cost:.2} > budget {}", self.silver_tael));
        }
        if weight > self.weight_limit_kg + 1e-9 {
            return Err(format!("weight {weight:.1} > limit {}", self.weight_limit_kg));
        }
        Ok((cost, weight))
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EntitiesCfg {
    /// 每格期望幾棵樹，依 zone（0海 1沙 2平原 3丘 4岩 5火口）。
    pub tree_density_by_zone: [f64; 6],
    pub bush_density_by_zone: [f64; 6],
    pub bamboo_frac: f64,
    pub fruit_frac: f64,
    /// 30cm 胸徑硬木一根原木的重量（kg）。
    pub log_kg_at_30cm: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ActorsCfg {
    /// 視野半徑（格）。
    pub vision_cells: f64,
    /// 聽力半徑（格）。
    pub earshot_cells: f64,
    /// 攜帶上限（kg，壯年男性基準，依力氣縮放）。
    pub carry_cap_kg: f64,
    /// 砍樹速率：每公分胸徑要幾分鐘（有斧、壯年）。
    pub chop_min_per_cm: f64,
    /// 說話速度：每字幾秒。
    pub speak_sec_per_char: f64,
    /// 生火要幾分鐘（乾柴、有火石）。
    pub firestart_min: f64,
    /// 煮一鍋飯要幾分鐘。
    pub cook_min: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Config {
    pub climate: ClimateCfg,
    pub terrain: TerrainCfg,
    pub hydro: HydroCfg,
    pub eco: EcoCfg,
    pub people: PeopleCfg,
    pub crops: CropsCfg,
    pub goods: GoodsCfg,
    pub entities: EntitiesCfg,
    pub actors: ActorsCfg,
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
        let people: PeopleCfg = serde_json::from_str(&read("people.json")?)
            .map_err(|e| format!("parse people.json: {e}"))?;
        let crops: CropsCfg = serde_json::from_str(&read("crops.json")?)
            .map_err(|e| format!("parse crops.json: {e}"))?;
        let goods: GoodsCfg = serde_json::from_str(&read("goods.json")?)
            .map_err(|e| format!("parse goods.json: {e}"))?;
        goods
            .validate_pack(&goods.default_pack)
            .map_err(|e| format!("default_pack invalid: {e}"))?;
        let entities: EntitiesCfg = serde_json::from_str(&read("entities.json")?)
            .map_err(|e| format!("parse entities.json: {e}"))?;
        let actors: ActorsCfg = serde_json::from_str(&read("actors.json")?)
            .map_err(|e| format!("parse actors.json: {e}"))?;
        Ok(Config { climate, terrain, hydro, eco, people, crops, goods, entities, actors })
    }
}
