# 小島觀測站 — 2D 觀戰前端

島嶼生存模擬的唯讀觀戰介面。左側是 PixiJS 繪製的全畫布地圖（可縮放、可拖曳、可點人），
右側是時間天氣、播放控制、四族狀態、人口／鹿群曲線、大事記與人物資訊卡。

技術選型：**Vite + Svelte 5（runes）+ TypeScript + PixiJS v8**。原始碼一律 TypeScript，
沒有任何 `.js` 原始檔（Svelte 的設定直接寫在 `vite.config.ts`，所以也沒有 `svelte.config.js`）。

---

## 所有指令都跑在容器裡

**不要在主機安裝 Node 或執行 npm。** 一律透過專案根目錄的 `docker compose`
（`node` 服務的 workdir 已設為 `/app/web`，`node_modules` 是 named volume）：

```bash
# 在專案根目錄 /Users/ken/tiny_island 執行

# 1) 安裝相依套件（第一次，或 package.json 變更後）
docker compose run --rm node npm install

# 2) 正式建置 → 產出 web/dist
docker compose run --rm node npm run build

# 3) 型別檢查（.svelte + .ts，應為 0 errors）
docker compose run --rm node npm run check

# 4) 只檢查純 TypeScript 模組
docker compose run --rm node npm run typecheck
```

## 開發模式（vite dev + proxy）

dev server 會把 `/api` 與 `/ws` 轉發到後端觀測伺服器，所以頁面在開發與正式環境
都只用同源路徑、不需要 CORS。

```bash
# 終端機 A：啟動 Rust 觀測伺服器（預設 --port 8080）
docker compose run --rm --use-aliases rust cargo run -p runner -- serve

# 終端機 B：啟動 vite dev server
docker compose run --rm --service-ports -e API_TARGET=http://rust:8080 node npm run dev
```

接著打開 <http://localhost:5173>。

> **為什麼需要 `API_TARGET`**：vite 跑在 `node` 容器裡，容器內的 `localhost`
> 指的是容器自己，不是你的機器，所以 proxy 目標不能寫死 `localhost:8080`。
>
> | 後端跑在哪 | `API_TARGET` |
> | --- | --- |
> | `rust` 服務容器（上面的指令，需加 `--use-aliases` 才有服務名別名） | `http://rust:8080` |
> | 主機上（Docker Desktop for Mac／Windows） | `http://host.docker.internal:8080` |
> | 不設 | 預設 `http://localhost:8080` |
>
> `node` 服務已宣告 `ports: 5173:5173`，但 `docker compose run` 預設不發佈
> 連接埠，所以要加 `--service-ports`；dev server 本身已設定 `host: 0.0.0.0`。
> 若要從主機直接打後端（例如用 curl 驗證 API），再加 `-p 8080:8080` 給 `rust`。

## 正式部署

`npm run build` 產生的 `web/dist` 由 Rust 伺服器自己 serve
（`crates/runner/src/serve.rs` 的 `fallback_service(ServeDir::new("web/dist"))`），
所以建置完直接開 <http://localhost:8080> 即可，不需要 vite。

---

## 後端介面

| 介面 | 說明 |
| --- | --- |
| `GET /api/meta` | 靜態島嶼：`n`、`cell_m`、`elev[n*n]`（公尺，`<= 0` 為海）、`zone[n*n]` |
| `GET /api/state` | 最新一筆 `ViewState`；模擬還沒跑完第一天時會回 `{}` |
| `WS /ws` | 每個模擬日推一筆 `ViewState` JSON 字串 |
| `GET /api/control?pause=0\|1&hps=<每真實秒模擬小時數>` | 播放控制 |

`zone` 代碼：`0` 海、`1` 沙、`2` 平原、`3` 丘、`4` 岩、`5` 火口湖區。
部族索引對應登陸方位：`0` 北、`1` 東、`2` 南、`3` 西。

### 連線策略

優先連 `ws(s)://<location.host>/ws`。斷線或連不上時自動降級為每秒輪詢
`/api/state`，同時每 3 秒重試 WebSocket；一旦 socket 接回來就停止輪詢。
右上角徽章顯示目前狀態（即時連線／輪詢模式／離線）。

---

## 兩種畫風

頂部按鈕切換，**不重連也不重載**：兩種畫風共用同一個 `MapRenderer` 與同一份資料，
切換時只換調色盤、重烘一次靜態底圖（每種畫風各快取一張材質）並重畫疊加層。

- **像素**：飽和色、硬邊色塊、材質 `scaleMode: nearest`、高度明暗量化成 5 階、
  整張底圖再 posterize，放大時是方正的像素格。
- **古地圖**：羊皮紙底色、柔和棕綠、`scaleMode: linear`、海面烘上波紋線、
  陸地每 18 公尺烘一條等高線、海岸描深褐邊、每 30 格一條淡海圖格線，
  連側欄的配色與襯線字體也一起換。

## 地圖圖層

| 圖層 | 作法 |
| --- | --- |
| 底圖 | `elev`/`zone` 畫進 n×n 離屏 canvas（一格一像素），上傳成材質後由 GPU 放大；每種畫風烘一次 |
| 水／田 | 另一張 n×n 動態材質，每筆 `ViewState` 重寫像素（水依深度調透明度、田依 state 褐／黃／綠／金） |
| 鹿／人 | 向量 `Graphics` 圓點，依縮放倍率維持最小可視尺寸；人依部族四色（北紅、東藍、南綠、西紫），生病加白邊 |
| 選取 | 被點選的人外加一圈高亮環 |

世界座標單位就是「格」，島嶼佔 `[0, n) × [0, n)`，所以 cell index
可直接換算成矩形，點擊命中也只是算距離。

操作：滾輪縮放（以游標為中心）、拖曳平移、點人顯示資訊卡、左下角有縮放與「全島」按鈕。

---

## 檔案結構

```
web/
├─ index.html
├─ vite.config.ts          # 含 dev proxy 與 Svelte 設定（取代 svelte.config.js）
├─ tsconfig.json           # svelte-check / vite 用（含 .svelte）
├─ tsconfig.ts.json        # tsc --noEmit 用（只含 .ts）
└─ src/
   ├─ main.ts              # mount
   ├─ app.css              # 兩套皮膚的 CSS 變數
   ├─ App.svelte           # 版面、meta 載入重試、連線生命週期
   ├─ state.svelte.ts      # runes 全域狀態（meta/view 用 $state.raw）
   ├─ types.ts             # 與 Rust serve.rs 對應的線上型別
   ├─ lib/
   │  ├─ api.ts            # fetch 包裝、hps log 刻度換算
   │  ├─ connection.ts     # WebSocket + 輪詢降級
   │  └─ labels.ts         # 英文 enum → 繁體中文
   ├─ render/
   │  ├─ palette.ts        # 兩種畫風的全部參數
   │  ├─ basemap.ts        # 靜態底圖烘焙
   │  └─ renderer.ts       # PixiJS 場景、相機、疊加層、命中測試
   └─ components/
      ├─ MapView.svelte    PlaybackControls.svelte  EventLog.svelte
      ├─ Sidebar.svelte    TribeCards.svelte        PersonCard.svelte
      ├─ WeatherBar.svelte Curves.svelte            Legend.svelte
      └─ StyleToggle.svelte
```

### 效能注意事項

`meta` 與 `view` 都用 `$state.raw`。`meta` 帶兩個 9 萬元素的陣列，每筆 `ViewState`
也帶上千個水格；若用一般 `$state`，Svelte 的深層代理會在讀取時逐一包裝元素而拖垮繪製。
兩者本來就是整包替換，不需要深層反應性。

同理，PixiJS 的 `Application` **不能**放進 `$state`——被代理過的 renderer 會壞掉。
`MapView.svelte` 用一個普通變數持有它，另外用 `ready` 這個 state 當作可用訊號。
