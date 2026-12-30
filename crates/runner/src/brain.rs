//! 大腦介面：給它感知快照，它回一個意圖。世界不知道背後是模型、腳本
//! 還是（將來的）真人（SPEC §6）。
//!
//! ClaudeBridgeBrain 走「檔案橋」：模擬在容器裡，訂閱憑證在主機的
//! Keychain，容器拿不到；所以把請求寫進 bind-mount 的 bridge/ 目錄，
//! 主機上的 tools/claude_bridge.sh 用已登入的 claude CLI 執行後回寫。

use serde::{Deserialize, Serialize};
use sim::actors::Intent;
use std::path::PathBuf;
use std::time::{Duration, Instant};

pub trait Brain {
    fn decide(&mut self, actor_name: &str, system_prompt: &str, snapshot_json: &str)
        -> Result<BrainReply, String>;
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BrainReply {
    pub intent: Intent,
    pub duration_ms: u64,
    pub cost_usd: f64,
    pub raw_len: usize,
}

// ---------------------------------------------------------------------
// 檔案橋
// ---------------------------------------------------------------------

#[derive(Serialize)]
struct BridgeRequest<'a> {
    id: &'a str,
    model: &'a str,
    system: &'a str,
    input: &'a str,
}

pub struct ClaudeBridgeBrain {
    pub dir: PathBuf,
    pub model: String,
    pub timeout: Duration,
    counter: u64,
}

impl ClaudeBridgeBrain {
    pub fn new(dir: PathBuf, model: String) -> Self {
        std::fs::create_dir_all(dir.join("requests")).ok();
        std::fs::create_dir_all(dir.join("responses")).ok();
        Self { dir, model, timeout: Duration::from_secs(180), counter: 0 }
    }
}

impl Brain for ClaudeBridgeBrain {
    fn decide(
        &mut self,
        actor_name: &str,
        system_prompt: &str,
        snapshot_json: &str,
    ) -> Result<BrainReply, String> {
        self.counter += 1;
        let id = format!("{}-{}", actor_name_safe(actor_name), self.counter);
        let req = BridgeRequest {
            id: &id,
            model: &self.model,
            system: system_prompt,
            input: snapshot_json,
        };
        let tmp = self.dir.join(format!("requests/.{id}.tmp"));
        let fin = self.dir.join(format!("requests/{id}.json"));
        std::fs::write(&tmp, serde_json::to_vec(&req).unwrap()).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, &fin).map_err(|e| e.to_string())?;

        let resp_path = self.dir.join(format!("responses/{id}.json"));
        let t0 = Instant::now();
        loop {
            if resp_path.exists() {
                // 等 50ms 確保寫完（主機側是先寫 tmp 再 rename，保險再等一拍）。
                std::thread::sleep(Duration::from_millis(50));
                let raw = std::fs::read_to_string(&resp_path).map_err(|e| e.to_string())?;
                std::fs::remove_file(&resp_path).ok();
                return parse_bridge_response(&raw, t0.elapsed().as_millis() as u64);
            }
            if t0.elapsed() > self.timeout {
                std::fs::remove_file(&fin).ok();
                return Err("橋接逾時：主機的 claude_bridge.sh 有在跑嗎？".into());
            }
            std::thread::sleep(Duration::from_millis(100));
        }
    }
}

fn actor_name_safe(n: &str) -> String {
    n.chars().filter(|c| c.is_ascii_alphanumeric()).collect::<String>()
        + &format!("{:x}", n.chars().map(|c| c as u64).sum::<u64>())
}

fn parse_bridge_response(raw: &str, wall_ms: u64) -> Result<BrainReply, String> {
    let v: serde_json::Value =
        serde_json::from_str(raw).map_err(|e| format!("橋回應不是 JSON：{e}"))?;
    if v.get("bridge_error").is_some() {
        return Err(format!("橋錯誤：{}", v["bridge_error"]));
    }
    let out: serde_json::Value = serde_json::from_str(v["claude_output"].as_str().unwrap_or("{}"))
        .map_err(|e| format!("claude 輸出不是 JSON：{e}"))?;
    if out["is_error"].as_bool().unwrap_or(false) {
        return Err(format!("claude 回報錯誤：{}", out["result"]));
    }
    // --json-schema 之下 result 是結構化輸出（可能是字串化的 JSON，也可能直接是物件）。
    let intent: Intent = match &out["result"] {
        serde_json::Value::String(s) => serde_json::from_str(s)
            .map_err(|e| format!("意圖不是合法 JSON：{e}；原文：{s}"))?,
        other => serde_json::from_value(other.clone())
            .map_err(|e| format!("意圖格式不符：{e}"))?,
    };
    Ok(BrainReply {
        intent,
        duration_ms: v["duration_ms"].as_u64().unwrap_or(wall_ms),
        cost_usd: out["total_cost_usd"].as_f64().unwrap_or(0.0),
        raw_len: raw.len(),
    })
}

// ---------------------------------------------------------------------
// 腳本腦：只給自動化測試用（不燒額度、完全確定）。不是角色行為。
// ---------------------------------------------------------------------

pub struct ScriptBrain {
    step: usize,
}

impl ScriptBrain {
    pub fn new() -> Self {
        Self { step: 0 }
    }
}

impl Brain for ScriptBrain {
    fn decide(&mut self, _n: &str, _sys: &str, snapshot_json: &str) -> Result<BrainReply, String> {
        let snap: serde_json::Value = serde_json::from_str(snapshot_json).unwrap_or_default();
        let body = snap["身體"].to_string();
        let seen = snap["看到"].to_string();
        self.step += 1;
        let intent = if body.contains("渴") && !body.contains("不渴") {
            Intent { action: "drink".into(), ..Default::default() }
        } else if let Some(pos) = seen.find("樹#") {
            let id: String = seen[pos + "樹#".len()..].chars().take_while(|c| c.is_ascii_digit()).collect();
            if self.step % 3 == 0 {
                Intent { action: "speak".into(), say: "這裡的樹夠直，能用。".into(), ..Default::default() }
            } else {
                Intent { action: "chop_tree".into(), target: format!("樹#{id}"), ..Default::default() }
            }
        } else {
            Intent { action: "walk".into(), target: "北邊".into(), ..Default::default() }
        };
        Ok(BrainReply { intent, duration_ms: 0, cost_usd: 0.0, raw_len: 0 })
    }
}
