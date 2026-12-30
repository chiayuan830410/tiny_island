//! AI 角色：身體在世界裡、動作是逐分鐘的可見過程（D24/D25）。
//! 這裡只有「世界怎麼執行一個意圖」，沒有任何行為決策——決策來自大腦介面
//! （模型），世界只負責後果（第一原則）。

use crate::body::{Activity, Body};
use crate::config::Config;
use crate::entity::{Entities, Item, ItemKind, ItemPlace, TreeSpecies};
use crate::hydro::HydroState;
use crate::rng::Rng;
use crate::terrain::Terrain;
use crate::weather::DayWeather;
use serde::{Deserialize, Serialize};

/// 模型輸出的意圖（JSON）。欄位是字串是刻意的：模型用感知裡看到的
/// 代號（「樹#102」「陳石」）指認對象，世界負責解析與驗證。
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Intent {
    pub action: String,
    #[serde(default)]
    pub target: String,
    #[serde(default)]
    pub say: String,
    #[serde(default)]
    pub to: String,
    #[serde(default)]
    pub remember: String,
    #[serde(default)]
    pub reason: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum Act {
    Idle,
    Sleep,
    Rest { min_left: f64 },
    Observe { min_left: f64 },
    Walk { tx: f64, tz: f64, label: String },
    Chop { tree: u64 },
    PickUp { item: u64 },
    PutDown { item: u64 },
    Drink,
    FillSkin { item: u64 },
    Eat { item: u64 },
    Speak { to: Option<u32>, text: String, sec_left: f64 },
    StartFire { min_left: f64 },
    AddFuel { fire: u64, item: u64 },
    CookRice { fire: u64, min_left: f64 },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Actor {
    pub id: u32,
    pub name: String,
    pub body: Body,
    pub x: f64,
    pub z: f64,
    pub act: Act,
    /// 接續動作：走到之後要做的事（例如走到樹旁才開始砍）。
    pub then: Option<Box<Act>>,
    pub held: Vec<u64>,
    /// 程式寫入的經歷＋模型要求記住的事（中文，餵回感知）。
    pub memory: Vec<String>,
    /// 上次喚醒以來聽到的話。
    pub heard: Vec<String>,
    /// 需要喚醒大腦的原因（None＝繼續現在的事）。
    pub wake: Option<String>,
    /// 身體警報的遲滯旗標。
    thirst_alerted: bool,
    hunger_alerted: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SpeechEvent {
    pub clock_min: u64,
    pub speaker: String,
    pub text: String,
}

#[derive(Clone, Serialize, Deserialize)]
pub struct Actors {
    pub list: Vec<Actor>,
    pub speech_log: Vec<SpeechEvent>,
    pub deaths: Vec<(u64, String, String)>,
    rng: Rng,
}

fn dist(ax: f64, az: f64, bx: f64, bz: f64) -> f64 {
    ((ax - bx).powi(2) + (az - bz).powi(2)).sqrt()
}

/// 方位詞：以北為 -z（畫面上方）。
fn dir_word(dx: f64, dz: f64) -> &'static str {
    let ang = dz.atan2(dx).to_degrees(); // 0=東, 90=南(+z), -90=北
    match ang {
        a if (-22.5..22.5).contains(&a) => "東",
        a if (22.5..67.5).contains(&a) => "東南",
        a if (67.5..112.5).contains(&a) => "南",
        a if (112.5..157.5).contains(&a) => "西南",
        a if !(-157.5..157.5).contains(&a) => "西",
        a if (-157.5..-112.5).contains(&a) => "西北",
        a if (-112.5..-67.5).contains(&a) => "北",
        _ => "東北",
    }
}

fn dist_word(d: f64) -> &'static str {
    if d < 2.0 {
        "就在旁邊"
    } else if d < 6.0 {
        "幾步外"
    } else if d < 15.0 {
        "不遠處"
    } else {
        "遠處"
    }
}

fn tree_desc(sp: TreeSpecies, d_cm: f64) -> String {
    let size = if d_cm < 12.0 {
        "細"
    } else if d_cm < 30.0 {
        "中等粗"
    } else {
        "粗壯"
    };
    match sp {
        TreeSpecies::Bamboo => "一叢竹子".to_string(),
        TreeSpecies::Fruit => format!("{size}的樹，枝頭掛著果子"),
        TreeSpecies::Hardwood => format!("{size}的樹"),
    }
}

pub fn item_name(k: ItemKind) -> &'static str {
    match k {
        ItemKind::Log => "原木",
        ItemKind::Branches => "枝柴堆",
        ItemKind::Axe => "斧頭",
        ItemKind::Hoe => "鋤頭",
        ItemKind::IronPot => "鐵鍋",
        ItemKind::Knife => "刀",
        ItemKind::FishingNet => "漁網",
        ItemKind::Rope => "繩子",
        ItemKind::RiceBag => "米袋",
        ItemKind::CookedRice => "煮好的飯",
        ItemKind::FlintSteel => "火石",
        ItemKind::Waterskin => "水囊",
        ItemKind::Cloth => "布",
        ItemKind::SaltBag => "鹽袋",
        ItemKind::GodStatue => "神像",
    }
}

impl Actors {
    pub fn new(rng: Rng) -> Self {
        Actors { list: Vec::new(), speech_log: Vec::new(), deaths: Vec::new(), rng }
    }

    pub fn spawn(&mut self, cfg: &Config, name: &str, female: bool, age: f64, x: f64, z: f64) -> u32 {
        let id = self.list.len() as u32;
        let body = Body::new_adult(&cfg.people.body, female, age, &mut self.rng);
        self.list.push(Actor {
            id,
            name: name.to_string(),
            body,
            x,
            z,
            act: Act::Idle,
            then: None,
            held: Vec::new(),
            memory: vec!["我們坐船渡海，今天清晨在這座島的沙灘上岸。不知道島上有沒有別人。".into()],
            heard: Vec::new(),
            wake: Some("剛上岸".into()),
            thirst_alerted: false,
            hunger_alerted: false,
        });
        id
    }

    pub fn alive(&self) -> usize {
        self.list.iter().filter(|a| a.body.alive).count()
    }

    /// 需要問大腦的角色（時間會停住等回覆，SPEC §6）。
    pub fn pending_wakes(&self) -> Vec<u32> {
        self.list
            .iter()
            .filter(|a| a.body.alive && a.wake.is_some())
            .map(|a| a.id)
            .collect()
    }

    fn remember(&mut self, idx: usize, note: String) {
        let m = &mut self.list[idx].memory;
        m.push(note);
        if m.len() > 40 {
            m.remove(0);
        }
    }

    // ------------------------------------------------------------------
    // 意圖 → 動作（解析、驗證；做不到的事以「感覺/結果」形式回饋）
    // ------------------------------------------------------------------

    fn parse_ref(s: &str) -> Option<u64> {
        s.split('#').nth(1)?.trim().parse().ok()
    }

    pub fn apply_intent(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &HydroState,
        ents: &Entities,
        id: u32,
        intent: &Intent,
        clock_min: u64,
    ) {
        let idx = id as usize;
        if !self.list[idx].body.alive {
            return;
        }
        self.list[idx].wake = None;
        self.list[idx].heard.clear();
        if !intent.remember.trim().is_empty() {
            let note = intent.remember.trim().to_string();
            self.remember(idx, note);
        }

        let (ax, az) = (self.list[idx].x, self.list[idx].z);
        let fail = |this: &mut Self, idx: usize, why: &str| {
            this.remember(idx, format!("（{}）", why));
            this.list[idx].act = Act::Idle;
            this.list[idx].wake = Some(why.to_string());
        };

        let say = intent.say.trim();
        if !say.is_empty() || intent.action == "speak" {
            let to = self
                .list
                .iter()
                .find(|a| a.body.alive && a.id != id && (a.name == intent.to || a.name == intent.target))
                .map(|a| a.id);
            let text = if say.is_empty() { "……" } else { say };
            let sec = text.chars().count() as f64 * cfg.actors.speak_sec_per_char;
            self.list[idx].act = Act::Speak { to, text: text.to_string(), sec_left: sec.max(1.0) };
            self.broadcast_speech(cfg, idx, text, clock_min);
            return;
        }

        match intent.action.as_str() {
            "walk" => {
                let label = intent.target.trim().to_string();
                let dest = self.resolve_walk_target(cfg, t, hydro, ents, idx, &label);
                match dest {
                    Some((tx, tz)) => {
                        self.list[idx].act = Act::Walk { tx, tz, label };
                        self.list[idx].then = None;
                    }
                    None => fail(self, idx, "想不出那是哪裡，沒走成"),
                }
            }
            "chop_tree" => match Self::parse_ref(&intent.target)
                .and_then(|tid| ents.trees.iter().find(|t| t.id == tid && t.standing))
            {
                Some(tree) => {
                    let has_axe = self.holds_kind(ents, idx, ItemKind::Axe);
                    if !has_axe {
                        fail(self, idx, "手上沒有斧頭，砍不了樹");
                        return;
                    }
                    self.go_then(idx, tree.x, tree.z, Act::Chop { tree: tree.id });
                }
                None => fail(self, idx, "找不到那棵樹"),
            },
            "pick_up" => match Self::parse_ref(&intent.target)
                .and_then(|iid| ents.item(iid))
                .filter(|i| matches!(i.place, ItemPlace::Ground { .. }))
            {
                Some(item) => {
                    let (ix, iz) = match item.place {
                        ItemPlace::Ground { x, z } => (x, z),
                        _ => (ax, az),
                    };
                    self.go_then(idx, ix, iz, Act::PickUp { item: item.id });
                }
                None => fail(self, idx, "地上找不到那樣東西"),
            },
            "put_down" => match Self::parse_ref(&intent.target)
                .filter(|iid| self.list[idx].held.contains(iid))
            {
                Some(iid) => self.list[idx].act = Act::PutDown { item: iid },
                None => fail(self, idx, "身上沒有那樣東西"),
            },
            "drink" => {
                match self.nearest_water(t, hydro, ax, az, 60.0) {
                    Some((wx, wz)) => self.go_then(idx, wx, wz, Act::Drink),
                    None => fail(self, idx, "附近找不到水"),
                }
            }
            "fill_waterskin" => {
                let skin = self.held_of_kind(ents, idx, ItemKind::Waterskin);
                match (skin, self.nearest_water(t, hydro, ax, az, 60.0)) {
                    (Some(iid), Some((wx, wz))) => self.go_then(idx, wx, wz, Act::FillSkin { item: iid }),
                    (None, _) => fail(self, idx, "身上沒有水囊"),
                    (_, None) => fail(self, idx, "附近找不到水"),
                }
            }
            "eat" => {
                let target = Self::parse_ref(&intent.target)
                    .filter(|iid| self.list[idx].held.contains(iid))
                    .or_else(|| self.held_edible(ents, idx));
                match target {
                    Some(iid) => self.list[idx].act = Act::Eat { item: iid },
                    None => fail(self, idx, "身上沒有能直接吃的東西"),
                }
            }
            "start_fire" => {
                if !self.holds_kind(ents, idx, ItemKind::FlintSteel) {
                    fail(self, idx, "沒有火石，生不了火");
                } else if !self.holds_kind(ents, idx, ItemKind::Branches) {
                    fail(self, idx, "手邊沒有柴，先得有枝柴");
                } else {
                    self.list[idx].act = Act::StartFire { min_left: cfg.actors.firestart_min };
                }
            }
            "add_fuel" => {
                let fire = Self::parse_ref(&intent.target)
                    .and_then(|fid| ents.fires.iter().find(|f| f.id == fid))
                    .map(|f| (f.id, f.x, f.z));
                let fuel = self
                    .held_of_kind(ents, idx, ItemKind::Branches)
                    .or_else(|| self.held_of_kind(ents, idx, ItemKind::Log));
                match (fire, fuel) {
                    (Some((fid, fx, fz)), Some(iid)) => {
                        self.go_then(idx, fx, fz, Act::AddFuel { fire: fid, item: iid })
                    }
                    (None, _) => fail(self, idx, "找不到那個火堆"),
                    (_, None) => fail(self, idx, "身上沒有柴"),
                }
            }
            "cook_rice" => {
                let fire = ents
                    .fires
                    .iter()
                    .filter(|f| f.lit)
                    .map(|f| (f.id, f.x, f.z, dist(ax, az, f.x, f.z)))
                    .min_by(|a, b| a.3.total_cmp(&b.3));
                let has = self.holds_kind(ents, idx, ItemKind::IronPot)
                    && self.holds_kind(ents, idx, ItemKind::RiceBag);
                match (fire, has) {
                    (Some((fid, fx, fz, _)), true) => {
                        self.go_then(idx, fx, fz, Act::CookRice { fire: fid, min_left: cfg.actors.cook_min })
                    }
                    (None, _) => fail(self, idx, "沒有燒著的火，煮不了"),
                    (_, false) => fail(self, idx, "要有鍋和米才能煮飯"),
                }
            }
            "sleep" => self.list[idx].act = Act::Sleep,
            "rest" => self.list[idx].act = Act::Rest { min_left: 20.0 },
            "observe" => self.list[idx].act = Act::Observe { min_left: 5.0 },
            _ => fail(self, idx, "不知道怎麼做這件事"),
        }
    }

    fn go_then(&mut self, idx: usize, tx: f64, tz: f64, then: Act) {
        let a = &mut self.list[idx];
        if dist(a.x, a.z, tx, tz) <= 1.2 {
            a.act = then;
        } else {
            a.act = Act::Walk { tx, tz, label: String::new() };
            a.then = Some(Box::new(then));
        }
    }

    fn holds_kind(&self, ents: &Entities, idx: usize, k: ItemKind) -> bool {
        self.held_of_kind(ents, idx, k).is_some()
    }

    fn held_of_kind(&self, ents: &Entities, idx: usize, k: ItemKind) -> Option<u64> {
        self.list[idx]
            .held
            .iter()
            .copied()
            .find(|&iid| ents.item(iid).map(|i| i.kind == k).unwrap_or(false))
    }

    fn held_edible(&self, ents: &Entities, idx: usize) -> Option<u64> {
        self.list[idx].held.iter().copied().find(|&iid| {
            ents.item(iid)
                .map(|i| matches!(i.kind, ItemKind::CookedRice) && i.content_kg > 0.0)
                .unwrap_or(false)
        })
    }

    fn nearest_water(
        &self,
        t: &Terrain,
        hydro: &HydroState,
        x: f64,
        z: f64,
        max_r: f64,
    ) -> Option<(f64, f64)> {
        let n = t.n as i64;
        let (cx, cz) = (x.round() as i64, z.round() as i64);
        let r = max_r as i64;
        let mut best: Option<(f64, f64, f64)> = None;
        for dz in -r..=r {
            for dx in -r..=r {
                let (gx, gz) = (cx + dx, cz + dz);
                if gx < 0 || gz < 0 || gx >= n || gz >= n {
                    continue;
                }
                let i = (gz * n + gx) as usize;
                if !t.ocean[i] && hydro.surface[i] > 0.004 {
                    let d = ((dx * dx + dz * dz) as f64).sqrt();
                    if best.map(|(_, _, bd)| d < bd).unwrap_or(true) {
                        best = Some((gx as f64, gz as f64, d));
                    }
                }
            }
        }
        best.map(|(a, b, _)| (a, b))
    }

    fn resolve_walk_target(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &HydroState,
        ents: &Entities,
        idx: usize,
        label: &str,
    ) -> Option<(f64, f64)> {
        let (ax, az) = (self.list[idx].x, self.list[idx].z);
        if let Some(eid) = Self::parse_ref(label) {
            if let Some(tr) = ents.trees.iter().find(|t| t.id == eid) {
                return Some((tr.x, tr.z));
            }
            if let Some(it) = ents.item(eid) {
                if let ItemPlace::Ground { x, z } = it.place {
                    return Some((x, z));
                }
            }
            if let Some(f) = ents.fires.iter().find(|f| f.id == eid) {
                return Some((f.x, f.z));
            }
        }
        if let Some(other) = self
            .list
            .iter()
            .find(|a| a.body.alive && a.id != self.list[idx].id && label.contains(&a.name))
        {
            return Some((other.x, other.z));
        }
        if label.contains('溪') || label.contains('水') {
            return self.nearest_water(t, hydro, ax, az, 80.0);
        }
        if label.contains('海') || label.contains('岸') {
            // 朝最近的海的方向走到岸邊。
            let n = t.n as f64;
            let c = (n - 1.0) / 2.0;
            let (dx, dz) = (ax - c, az - c);
            let len = (dx * dx + dz * dz).sqrt().max(1.0);
            return Some((c + dx / len * (n * 0.40), c + dz / len * (n * 0.40)));
        }
        // 方位詞：往那個方向走一段。
        let dirs: [(&str, f64, f64); 8] = [
            ("北", 0.0, -1.0),
            ("南", 0.0, 1.0),
            ("東", 1.0, 0.0),
            ("西", -1.0, 0.0),
            ("東北", 0.7, -0.7),
            ("東南", 0.7, 0.7),
            ("西北", -0.7, -0.7),
            ("西南", -0.7, 0.7),
        ];
        for (w, dx, dz) in dirs {
            if label.contains(w) {
                let step = cfg.actors.vision_cells;
                return Some((ax + dx * step, az + dz * step));
            }
        }
        if label.contains("逛") || label.contains("附近") || label.contains("走走") {
            let dx = self.rng.range_f64(-15.0, 15.0);
            let dz = self.rng.range_f64(-15.0, 15.0);
            return Some((ax + dx, az + dz));
        }
        None
    }

    fn broadcast_speech(&mut self, cfg: &Config, idx: usize, text: &str, clock_min: u64) {
        let (sx, sz) = (self.list[idx].x, self.list[idx].z);
        let name = self.list[idx].name.clone();
        self.speech_log.push(SpeechEvent {
            clock_min,
            speaker: name.clone(),
            text: text.to_string(),
        });
        self.remember(idx, format!("我說：「{text}」"));
        for j in 0..self.list.len() {
            if j == idx || !self.list[j].body.alive {
                continue;
            }
            if dist(sx, sz, self.list[j].x, self.list[j].z) <= cfg.actors.earshot_cells {
                self.list[j].heard.push(format!("{name}說：「{text}」"));
                if self.list[j].wake.is_none() {
                    self.list[j].wake = Some("有人對我說話".into());
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // 逐分鐘執行
    // ------------------------------------------------------------------

    pub fn step_minute(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &mut HydroState,
        ents: &mut Entities,
        clock_min: u64,
        today: &DayWeather,
    ) {
        let hour = (clock_min / 60 % 24) as usize;
        if clock_min % 60 == 0 {
            self.hourly(cfg, clock_min, today);
        }
        for idx in 0..self.list.len() {
            if !self.list[idx].body.alive || self.list[idx].wake.is_some() {
                continue;
            }
            self.exec_one(cfg, t, hydro, ents, idx, hour);
        }
    }

    fn speed_cells_min(&self, cfg: &Config, ents: &Entities, idx: usize) -> f64 {
        let a = &self.list[idx];
        let load: f64 = a
            .held
            .iter()
            .filter_map(|&iid| ents.item(iid))
            .map(|i| i.weight_kg + i.content_kg)
            .sum();
        let cap = cfg.actors.carry_cap_kg * a.body.strength().max(0.3);
        let load_f = (1.0 - 0.5 * (load / cap).min(1.0)).max(0.4);
        // 平地無路 3 km/h ≈ 5 格/分，依力氣與負重縮放。
        5.0 * (0.5 + 0.5 * a.body.strength()) * load_f
    }

    fn exec_one(
        &mut self,
        cfg: &Config,
        t: &Terrain,
        hydro: &mut HydroState,
        ents: &mut Entities,
        idx: usize,
        hour: usize,
    ) {
        let speed = self.speed_cells_min(cfg, ents, idx);
        let act = self.list[idx].act.clone();
        match act {
            Act::Idle | Act::Sleep => {}
            Act::Rest { min_left } | Act::Observe { min_left } => {
                let left = min_left - 1.0;
                if left <= 0.0 {
                    self.done(idx, "歇過了");
                } else {
                    self.list[idx].act = match act {
                        Act::Rest { .. } => Act::Rest { min_left: left },
                        _ => Act::Observe { min_left: left },
                    };
                }
            }
            Act::Walk { tx, tz, label } => {
                let a = &mut self.list[idx];
                let d = dist(a.x, a.z, tx, tz);
                if d <= 1.0 {
                    if let Some(next) = self.list[idx].then.take() {
                        self.list[idx].act = *next;
                    } else {
                        let msg = if label.is_empty() { "到了".to_string() } else { format!("到了{label}") };
                        self.done(idx, &msg);
                    }
                } else {
                    let step = speed.min(d);
                    a.x += (tx - a.x) / d * step;
                    a.z += (tz - a.z) / d * step;
                    // 走出界就夾回陸地範圍。
                    let n = (t.n - 1) as f64;
                    a.x = a.x.clamp(0.0, n);
                    a.z = a.z.clamp(0.0, n);
                    self.list[idx].act = Act::Walk { tx, tz, label };
                }
            }
            Act::Chop { tree } => {
                let rate = {
                    let a = &self.list[idx];
                    a.body.strength() / cfg.actors.chop_min_per_cm
                };
                let mut felled = false;
                let mut gone = false;
                if let Some(tr) = ents.tree_mut(tree) {
                    if !tr.standing {
                        gone = true;
                    } else {
                        tr.chop += rate / tr.diameter_cm.max(1.0);
                        if tr.chop >= 1.0 {
                            felled = true;
                        }
                    }
                } else {
                    gone = true;
                }
                if felled {
                    let logs = ents.fell_tree(tree, &cfg.entities);
                    self.done(idx, &format!("樹倒了，地上多了{}根原木和一堆枝柴", logs.len().saturating_sub(1)));
                    self.remember(idx, "我砍倒了一棵樹".into());
                } else if gone {
                    self.done(idx, "那棵樹已經不在了");
                }
            }
            Act::PickUp { item } => {
                let cap = cfg.actors.carry_cap_kg * self.list[idx].body.strength().max(0.3);
                let load: f64 = self.list[idx]
                    .held
                    .iter()
                    .filter_map(|&iid| ents.item(iid))
                    .map(|i| i.weight_kg + i.content_kg)
                    .sum();
                let mut msg = String::new();
                if let Some(it) = ents.item_mut(item) {
                    let w = it.weight_kg + it.content_kg;
                    if load + w > cap {
                        msg = format!("{}太重了，背不動", item_name(it.kind));
                    } else {
                        it.place = ItemPlace::Held { actor: self.list[idx].id };
                        self.list[idx].held.push(item);
                        msg = format!("撿起了{}", item_name(it.kind));
                    }
                }
                self.done(idx, &msg);
            }
            Act::PutDown { item } => {
                let (x, z, id) = (self.list[idx].x, self.list[idx].z, self.list[idx].id);
                let _ = id;
                let mut msg = String::new();
                if let Some(it) = ents.item_mut(item) {
                    it.place = ItemPlace::Ground { x, z };
                    msg = format!("放下了{}", item_name(it.kind));
                }
                self.list[idx].held.retain(|&i| i != item);
                self.done(idx, &msg);
            }
            Act::Drink => {
                let (x, z) = (self.list[idx].x, self.list[idx].z);
                let n = t.n as i64;
                let (cx, cz) = (x.round() as i64, z.round() as i64);
                let mut drank = false;
                'outer: for dz in -1..=1i64 {
                    for dx in -1..=1i64 {
                        let (gx, gz) = (cx + dx, cz + dz);
                        if gx < 0 || gz < 0 || gx >= n || gz >= n {
                            continue;
                        }
                        let i = (gz * n + gx) as usize;
                        if !t.ocean[i] && hydro.surface[i] > 0.002 {
                            let need = self.list[idx].body.water_deficit_l.max(0.5).min(3.0);
                            let depth = need / 1000.0 / (t.cell_m * t.cell_m);
                            if hydro.surface[i] >= depth {
                                hydro.surface[i] -= depth;
                                hydro.ledger.biota_out += depth;
                                self.list[idx].body.drink(
                                    need,
                                    cfg.people.diet.water_pathogen_per_l,
                                    0.0,
                                );
                                drank = true;
                                break 'outer;
                            }
                        }
                    }
                }
                let msg = if drank { "喝了溪水，解渴了" } else { "這裡的水喝不到" };
                self.list[idx].thirst_alerted = false;
                self.done(idx, msg);
            }
            Act::FillSkin { item } => {
                if let Some(it) = ents.item_mut(item) {
                    it.content_kg = 2.0;
                }
                self.done(idx, "水囊裝滿了");
            }
            Act::Eat { item } => {
                let mut msg = "吃完了".to_string();
                if let Some(it) = ents.item_mut(item) {
                    let bite = it.content_kg.min(0.4);
                    it.content_kg -= bite;
                    let kcal = bite * 1300.0; // 熟飯熱量密度【假設】
                    self.list[idx].body.eat(kcal, &cfg.people.body, 0.003);
                    if it.content_kg <= 0.01 {
                        msg = "把飯吃完了，鍋空了".into();
                    } else {
                        msg = "吃了些飯".into();
                    }
                }
                self.list[idx].hunger_alerted = false;
                self.done(idx, &msg);
            }
            Act::Speak { text, sec_left, to } => {
                let left = sec_left - 60.0;
                if left <= 0.0 {
                    self.list[idx].act = Act::Idle;
                    self.list[idx].wake = Some("話說完了".into());
                } else {
                    self.list[idx].act = Act::Speak { text, sec_left: left, to };
                }
            }
            Act::StartFire { min_left } => {
                let raining = false; // 由呼叫端以 today 判斷的簡化：雨天在 world 層擋
                let _ = raining;
                let left = min_left - 1.0;
                if left <= 0.0 {
                    // 消耗手上的枝柴，生出火堆。
                    if let Some(iid) = self.held_of_kind(ents, idx, ItemKind::Branches) {
                        let kg = ents.item(iid).map(|i| i.weight_kg).unwrap_or(3.0);
                        self.list[idx].held.retain(|&i| i != iid);
                        ents.items.retain(|i| i.id != iid);
                        let fid = ents.next_id();
                        let (x, z) = (self.list[idx].x, self.list[idx].z);
                        ents.fires.push(crate::entity::Fire { id: fid, x, z, fuel_kg: kg, lit: true });
                        self.done(idx, "火生起來了");
                        self.remember(idx, "我生了一堆火".into());
                    } else {
                        self.done(idx, "柴不見了，火沒生成");
                    }
                } else {
                    self.list[idx].act = Act::StartFire { min_left: left };
                }
            }
            Act::AddFuel { fire, item } => {
                let kg = ents.item(item).map(|i| i.weight_kg).unwrap_or(0.0);
                if let Some(f) = ents.fire_mut(fire) {
                    f.fuel_kg += kg;
                    if !f.lit && f.fuel_kg > 0.5 {
                        f.lit = true;
                    }
                }
                self.list[idx].held.retain(|&i| i != item);
                ents.items.retain(|i| i.id != item);
                self.done(idx, "把柴添進了火裡");
            }
            Act::CookRice { fire, min_left } => {
                let fire_ok = ents.fires.iter().any(|f| f.id == fire && f.lit);
                if !fire_ok {
                    self.done(idx, "火熄了，飯沒煮成");
                    return;
                }
                let left = min_left - 1.0;
                if left <= 0.0 {
                    // 從米袋舀米煮成一鍋飯（含水，熟重約生米三倍的簡化）。
                    if let Some(bag) = self.held_of_kind(ents, idx, ItemKind::RiceBag) {
                        let take = {
                            let b = ents.item_mut(bag).unwrap();
                            let take = b.content_kg.min(0.6);
                            b.content_kg -= take;
                            take
                        };
                        if take > 0.0 {
                            let aid = self.list[idx].id;
                            let iid = ents.spawn_item(
                                ItemKind::CookedRice,
                                0.2,
                                take * 2.5,
                                ItemPlace::Held { actor: aid },
                            );
                            self.list[idx].held.push(iid);
                            self.done(idx, "飯煮好了");
                            self.remember(idx, "我煮了一鍋飯".into());
                        } else {
                            self.done(idx, "米袋空了");
                        }
                    } else {
                        self.done(idx, "米袋不在身上，飯沒煮成");
                    }
                } else {
                    self.list[idx].act = Act::CookRice { fire, min_left: left };
                }
            }
        }
    }

    fn done(&mut self, idx: usize, result: &str) {
        self.list[idx].act = Act::Idle;
        self.list[idx].then = None;
        self.list[idx].wake = Some(result.to_string());
    }

    /// 身體小時步＋身體警報（遲滯帶）。
    fn hourly(&mut self, cfg: &Config, clock_min: u64, today: &DayWeather) {
        for idx in 0..self.list.len() {
            if !self.list[idx].body.alive {
                continue;
            }
            if clock_min % (24 * 60) == 0 {
                self.list[idx].body.age_days += 1;
            }
            let activity = match self.list[idx].act {
                Act::Sleep => Activity::Sleep,
                Act::Idle | Act::Rest { .. } | Act::Observe { .. } => Activity::Rest,
                Act::Walk { .. } | Act::Speak { .. } => Activity::Light,
                Act::Chop { .. } => Activity::Heavy,
                _ => Activity::Work,
            };
            let name = self.list[idx].name.clone();
            if let Some(d) = self.list[idx].body.tick_hour(
                &cfg.people.body,
                activity,
                today.temp_c,
                &mut self.rng,
            ) {
                self.deaths.push((clock_min, name, d.cause));
                continue;
            }

            // 睡到天亮。
            let hour = (clock_min / 60 % 24) as usize;
            if self.list[idx].act == Act::Sleep && (6..20).contains(&hour) {
                self.done(idx, "天亮了，醒來");
            }

            // 身體警報（遲滯帶，D11）。
            let thirst = self.list[idx].body.thirst_feel();
            if thirst > 1.4 && !self.list[idx].thirst_alerted {
                self.list[idx].thirst_alerted = true;
                if self.list[idx].wake.is_none() {
                    self.list[idx].wake = Some("渴得受不了".into());
                }
            }
            let hunger = self.list[idx].body.hunger_feel(&cfg.people.body);
            if hunger > 0.55 && !self.list[idx].hunger_alerted {
                self.list[idx].hunger_alerted = true;
                if self.list[idx].wake.is_none() {
                    self.list[idx].wake = Some("肚子很餓".into());
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // 感知快照（全中文、實體級、無數值）
    // ------------------------------------------------------------------

    pub fn snapshot_json(
        &self,
        cfg: &Config,
        t: &Terrain,
        hydro: &HydroState,
        ents: &Entities,
        id: u32,
        clock_min: u64,
        today: &DayWeather,
    ) -> serde_json::Value {
        let a = &self.list[id as usize];
        let hour = (clock_min / 60 % 24) as usize;
        let minute = (clock_min % 60) as usize;
        let time_phrase = match hour {
            5..=6 => "天剛亮",
            7..=10 => "上午",
            11..=13 => "中午",
            14..=16 => "下午",
            17..=18 => "傍晚，天色漸暗",
            19..=20 => "入夜",
            _ => "深夜",
        };
        let weather = if today.typhoon {
            "狂風暴雨，站都站不穩"
        } else if today.rain_mm > 20.0 {
            "下著大雨"
        } else if today.rain_mm > 0.5 {
            "飄著雨"
        } else if today.wind_ms > 8.0 {
            "風很大"
        } else {
            "天氣還好"
        };

        let mut feelings = Vec::new();
        let th = a.body.thirst_feel();
        feelings.push(
            if th > 2.0 { "渴得頭昏" } else if th > 1.2 { "很渴" } else if th > 0.6 { "有點渴" } else { "不渴" },
        );
        let hu = a.body.hunger_feel(&cfg.people.body);
        feelings.push(if hu > 0.7 { "餓得發慌" } else if hu > 0.45 { "肚子餓了" } else { "不太餓" });
        if a.body.fatigue > 0.75 {
            feelings.push("非常疲倦");
        } else if a.body.fatigue > 0.5 {
            feelings.push("有些累");
        }
        if a.body.pathogen > 1.0 {
            feelings.push("身體發熱、肚子絞痛");
        }

        let held: Vec<String> = a
            .held
            .iter()
            .filter_map(|&iid| ents.item(iid))
            .map(|i| describe_item(i))
            .collect();

        // 視野內的實體（近的在前，截 25 條）。
        let mut seen: Vec<(f64, String)> = Vec::new();
        let vis = cfg.actors.vision_cells;
        for other in &self.list {
            if other.id == a.id || !other.body.alive {
                continue;
            }
            let d = dist(a.x, a.z, other.x, other.z);
            if d <= vis {
                let doing = act_phrase(&other.act);
                seen.push((
                    d,
                    format!("{}（{}，{}）{}", other.name, dir_word(other.x - a.x, other.z - a.z), dist_word(d), doing),
                ));
            }
        }
        for tr in &ents.trees {
            let d = dist(a.x, a.z, tr.x, tr.z);
            if d <= vis && d < 12.0 {
                let mut desc = if tr.standing {
                    tree_desc(tr.species, tr.diameter_cm)
                } else {
                    "一截樹樁".to_string()
                };
                if tr.standing && tr.chop > 0.05 {
                    desc.push_str("，樹幹上有砍過的缺口");
                }
                seen.push((d, format!("樹#{}：{}，在{}{}", tr.id, desc, dir_word(tr.x - a.x, tr.z - a.z), dist_word(d))));
            }
        }
        for b in &ents.bushes {
            let d = dist(a.x, a.z, b.x, b.z);
            if d <= 12.0 && b.fruit_kg > 0.3 {
                seen.push((d, format!("灌叢#{}：結著小果子，在{}{}", b.id, dir_word(b.x - a.x, b.z - a.z), dist_word(d))));
            }
        }
        for it in &ents.items {
            if let ItemPlace::Ground { x, z } = it.place {
                let d = dist(a.x, a.z, x, z);
                if d <= 15.0 {
                    seen.push((d, format!("地上有{}#{}（{}{}）", item_name(it.kind), it.id, dir_word(x - a.x, z - a.z), dist_word(d))));
                }
            }
        }
        for f in &ents.fires {
            let d = dist(a.x, a.z, f.x, f.z);
            if d <= vis {
                let s = if f.lit { "燒著的火堆" } else { "熄了的火堆" };
                seen.push((d, format!("火堆#{}：{}（{}{}）", f.id, s, dir_word(f.x - a.x, f.z - a.z), dist_word(d))));
            }
        }
        if let Some((wx, wz)) = self.nearest_water(t, hydro, a.x, a.z, 40.0) {
            let d = dist(a.x, a.z, wx, wz);
            seen.push((d, format!("{}{}有流水（溪或水窪）", dir_word(wx - a.x, wz - a.z), dist_word(d))));
        }
        seen.sort_by(|p, q| p.0.total_cmp(&q.0));
        let seen: Vec<String> = seen.into_iter().take(25).map(|(_, s)| s).collect();

        serde_json::json!({
            "時刻": format!("{time_phrase}（約{}點{}分）", hour, minute),
            "天氣": weather,
            "身體": feelings,
            "身上": held,
            "看到": seen,
            "聽到": a.heard,
            "記得": a.memory,
            "剛剛": a.wake.clone().unwrap_or_default(),
        })
    }
}

fn describe_item(i: &Item) -> String {
    let mut s = format!("{}#{}", item_name(i.kind), i.id);
    match i.kind {
        ItemKind::Waterskin => {
            s.push_str(if i.content_kg > 0.2 { "（有水）" } else { "（空的）" });
        }
        ItemKind::RiceBag => {
            s.push_str(if i.content_kg > 5.0 {
                "（還很沉）"
            } else if i.content_kg > 0.5 {
                "（剩不多）"
            } else {
                "（快空了）"
            });
        }
        ItemKind::CookedRice => {
            s.push_str(if i.content_kg > 0.1 { "（還有飯）" } else { "（空了）" });
        }
        _ => {}
    }
    s
}

pub fn act_phrase_pub(a: &Act) -> String {
    act_phrase(a)
}

fn act_phrase(a: &Act) -> String {
    match a {
        Act::Idle => "站著".into(),
        Act::Sleep => "躺著睡覺".into(),
        Act::Rest { .. } => "坐著休息".into(),
        Act::Observe { .. } => "在張望".into(),
        Act::Walk { .. } => "正在走路".into(),
        Act::Chop { .. } => "正在砍樹".into(),
        Act::PickUp { .. } | Act::PutDown { .. } => "在搬東西".into(),
        Act::Drink | Act::FillSkin { .. } => "在水邊".into(),
        Act::Eat { .. } => "在吃東西".into(),
        Act::Speak { text, .. } => format!("正在說話：「{text}」"),
        Act::StartFire { .. } => "蹲著打火".into(),
        Act::AddFuel { .. } => "在添柴".into(),
        Act::CookRice { .. } => "在煮飯".into(),
    }
}
