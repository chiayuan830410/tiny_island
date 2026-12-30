//! 實體層（D25）：樹、灌叢、物品、火——世界裡每一件「可以指著做事」的東西。
//! 為什麼獨立成層：場層只放均勻鋪開的背景量，角色互動的對象必須可指認、
//! 有來歷、有狀態，觀戰畫面顯示的就是這一層本身。

use crate::config::EntitiesCfg;
use crate::rng::Rng;
use crate::terrain::Terrain;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeSpecies {
    /// 建材硬木（黃槿、台東龍眼一類的概括，附錄 C）
    Hardwood,
    /// 果樹（野果，外觀描述給角色，不給名字）
    Fruit,
    /// 竹（輕、直、快生）
    Bamboo,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Tree {
    pub id: u64,
    pub x: f64,
    pub z: f64,
    pub species: TreeSpecies,
    /// 胸徑（公分）：決定砍倒要多久、倒下得到幾根原木。
    pub diameter_cm: f64,
    /// 砍伐進度 0..1：半途而廢的缺口留在樹上，誰都看得到。
    pub chop: f64,
    /// 果樹當前果量（kg）。
    pub fruit_kg: f64,
    /// false＝已倒，原地是樹樁。
    pub standing: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Bush {
    pub id: u64,
    pub x: f64,
    pub z: f64,
    pub fruit_kg: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ItemKind {
    Log,
    Branches,
    Axe,
    Hoe,
    IronPot,
    Knife,
    FishingNet,
    Rope,
    RiceBag,
    CookedRice,
    FlintSteel,
    Waterskin,
    Cloth,
    SaltBag,
    GodStatue,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub enum ItemPlace {
    Ground { x: f64, z: f64 },
    Held { actor: u32 },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Item {
    pub id: u64,
    pub kind: ItemKind,
    /// 本體重量（kg），不含內容物。
    pub weight_kg: f64,
    /// 內容量（kg）：米袋裡的米、水囊裡的水、鹽袋裡的鹽。
    pub content_kg: f64,
    pub place: ItemPlace,
    pub maker: Option<u32>,
    pub wet: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Fire {
    pub id: u64,
    pub x: f64,
    pub z: f64,
    /// 剩餘燃料（kg 乾柴當量）。
    pub fuel_kg: f64,
    pub lit: bool,
}

#[derive(Clone, Serialize, Deserialize)]
pub struct Entities {
    pub trees: Vec<Tree>,
    pub bushes: Vec<Bush>,
    pub items: Vec<Item>,
    pub fires: Vec<Fire>,
    next_id: u64,
}

impl Entities {
    pub fn next_id(&mut self) -> u64 {
        self.next_id += 1;
        self.next_id
    }

    /// 依地形生成全島的樹與灌叢（固定種子，和場層的樹冠量一致）。
    pub fn generate(cfg: &EntitiesCfg, t: &Terrain, rng: &mut Rng) -> Self {
        let mut e = Entities {
            trees: Vec::new(),
            bushes: Vec::new(),
            items: Vec::new(),
            fires: Vec::new(),
            next_id: 0,
        };
        for &iu in &t.by_elev_desc {
            let i = iu as usize;
            let z_idx = t.zone[i] as usize;
            let density = cfg.tree_density_by_zone[z_idx];
            if density <= 0.0 {
                continue;
            }
            let cx = (i % t.n) as f64;
            let cz = (i / t.n) as f64;
            // 期望每格 density 棵：用一次隨機決定 0/1/2 棵。
            let mut count = density.floor() as u32;
            if rng.f64() < density - density.floor() {
                count += 1;
            }
            for _ in 0..count {
                let roll = rng.f64();
                let species = if roll < cfg.bamboo_frac {
                    TreeSpecies::Bamboo
                } else if roll < cfg.bamboo_frac + cfg.fruit_frac {
                    TreeSpecies::Fruit
                } else {
                    TreeSpecies::Hardwood
                };
                let diameter = match species {
                    TreeSpecies::Bamboo => rng.range_f64(5.0, 12.0),
                    _ => rng.range_f64(8.0, 55.0),
                };
                let fruit = if species == TreeSpecies::Fruit {
                    rng.range_f64(0.0, 8.0)
                } else {
                    0.0
                };
                let id = e.next_id();
                e.trees.push(Tree {
                    id,
                    x: cx + rng.range_f64(-0.45, 0.45),
                    z: cz + rng.range_f64(-0.45, 0.45),
                    species,
                    diameter_cm: diameter,
                    chop: 0.0,
                    fruit_kg: fruit,
                    standing: true,
                });
            }
            // 灌叢：林緣與平原零星。
            if rng.f64() < cfg.bush_density_by_zone[z_idx] {
                let id = e.next_id();
                e.bushes.push(Bush {
                    id,
                    x: cx + rng.range_f64(-0.45, 0.45),
                    z: cz + rng.range_f64(-0.45, 0.45),
                    fruit_kg: rng.range_f64(0.5, 3.0),
                });
            }
        }
        e
    }

    pub fn spawn_item(&mut self, kind: ItemKind, weight_kg: f64, content_kg: f64, place: ItemPlace) -> u64 {
        let id = self.next_id();
        self.items.push(Item {
            id,
            kind,
            weight_kg,
            content_kg,
            place,
            maker: None,
            wet: false,
        });
        id
    }

    pub fn item(&self, id: u64) -> Option<&Item> {
        self.items.iter().find(|i| i.id == id)
    }

    pub fn item_mut(&mut self, id: u64) -> Option<&mut Item> {
        self.items.iter_mut().find(|i| i.id == id)
    }

    pub fn tree_mut(&mut self, id: u64) -> Option<&mut Tree> {
        self.trees.iter_mut().find(|t| t.id == id)
    }

    pub fn fire_mut(&mut self, id: u64) -> Option<&mut Fire> {
        self.fires.iter_mut().find(|f| f.id == id)
    }

    /// 一棵樹倒下：樹變樹樁，原木與枝葉堆落在樹旁。
    /// 原木數量由胸徑決定（粗略體積換算，詳見 data/entities.json 註記）。
    pub fn fell_tree(&mut self, tree_id: u64, cfg: &EntitiesCfg) -> Vec<u64> {
        let Some(t) = self.trees.iter_mut().find(|t| t.id == tree_id) else {
            return Vec::new();
        };
        if !t.standing {
            return Vec::new();
        }
        t.standing = false;
        let (x, z, d, species) = (t.x, t.z, t.diameter_cm, t.species);
        let logs = match species {
            TreeSpecies::Bamboo => 2,
            _ => ((d / 15.0).round() as u32).clamp(1, 6),
        };
        let log_kg = match species {
            TreeSpecies::Bamboo => 6.0,
            _ => (d / 30.0) * cfg.log_kg_at_30cm,
        };
        let mut out = Vec::new();
        let mut delta = 0.3;
        for _ in 0..logs {
            out.push(self.spawn_item(
                ItemKind::Log,
                log_kg,
                0.0,
                ItemPlace::Ground { x: x + delta, z: z + delta * 0.6 },
            ));
            delta += 0.4;
        }
        // 樹冠變一堆枝柴。
        out.push(self.spawn_item(
            ItemKind::Branches,
            (d / 30.0) * 12.0,
            0.0,
            ItemPlace::Ground { x: x - 0.5, z: z + 0.4 },
        ));
        out
    }

    /// 火的每分鐘燃燒；回傳是否仍在燒。雨會澆熄。
    pub fn tick_fire_minute(&mut self, raining: bool) {
        for f in self.fires.iter_mut() {
            if !f.lit {
                continue;
            }
            f.fuel_kg -= 1.0 / 60.0; // 每小時約燒 1kg 乾柴【假設】
            if raining {
                f.fuel_kg -= 4.0 / 60.0; // 雨中急速劣化【假設】
            }
            if f.fuel_kg <= 0.0 {
                f.fuel_kg = 0.0;
                f.lit = false;
            }
        }
    }
}
