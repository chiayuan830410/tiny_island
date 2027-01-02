# tiny_island 開發守則

以 `~/.claude/CLAUDE.md` 全域守則為基礎；這裡只放本專案特有的。

- **SPEC.md 是唯一規格來源**。任何改動先改 SPEC、放回所屬章節，再寫程式。
- **架構（D26）**：Luanti 引擎（跑 Docker）＋ `island_1700` 自製遊戲包與 mods（Lua）＋ 主機上的大腦服務（`claude -p` 編排；訂閱憑證在 macOS Keychain，容器拿不到，所以這個服務跑主機）。
- **世界內容 100% 出自 SPEC**：引擎生態的內容 mod 零採用（沒有殭屍一類怪物）；動物行為照 SPEC 附錄 C 的真實習性。工具 mod（如 worldedit）限開發期、用前先問 Ken。
- **角色提示詞不得暗示行為**（第一原則）；角色一律繁體中文（D23）；感知快照永不包含觀察者（D29）。
- **代理跑測試、開關服務、清理一律走 `make` 目標**（`make` 列出全部；SPEC §13「開關服務與清理」），不要自己拼 `docker compose`／`docker network rm` 指令；【人工】目標（要 `YES=1`）只有 Ken 交代才執行。
- **模擬角色絕不用 Fable 系列模型**（D21）；開發期用 `claude-haiku-5-5`。
- 舊自製 Rust 引擎、Three.js 觀戰頁、第二階段校準報告封存於 git tag **`archive-rust-engine`**（含當時的 data/、docs/、crates/、web/）。
- 對外公開伺服器前：改 API key 計費、費用上限、重查訂閱條款（SPEC §11）。
