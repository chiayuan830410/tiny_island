# 小島觀測站 — 3D 方塊風觀戰前端

島嶼生存模擬的唯讀觀戰介面。左側是 Three.js 繪製的 3D 方塊地形（Minecraft 風，可旋轉、
可縮放、可點小人），右側是時間天氣、播放控制、四族狀態、人口／鹿群曲線、大事記與人物資訊卡。

技術選型：**Vite + Svelte 5（runes）+ TypeScript + Three.js r188**。原始碼一律 TypeScript，
沒有任何 `.js` 原始檔（Svelte 的設定直接寫在 `vite.config.ts`，所以也沒有 `svelte.config.js`）。

> 外觀刻意從簡：單色方塊、無貼圖、無陰影、無後製。**可讀性第一**——
> 一眼看得出地形起伏、誰站在哪、田是什麼狀態。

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

## 3D 場景

### 座標與尺度

| 項目 | 規則 |
| --- | --- |
| 水平 | 1 格 = 1 世界單位（實際是 10 公尺）；X 軸向東、Z 軸向南 |
| 原點 | 島嶼正中央（格 `(n/2, n/2)`），海平面是 `y = 0` |
| 高度 | **1 方塊 = 4 公尺**，`level = round(elev / 4)`，一個方塊就是 1 個世界單位高 |

高度等於 `elev/4` 個世界單位，等於把垂直方向放大 2.5 倍（格寬 10 公尺 vs 方塊高 4 公尺）。
這是刻意的：300 公尺的山在 300 格寬的島上若按真實比例只有 30 單位高，根本看不出起伏；
放大後是 76 個方塊高，山、丘、海岸階地一眼可辨。

陸地至少 1 方塊高、海底至少 -1 方塊，所以海岸線永遠不會和海平面平面 Z-fighting。

### 圖層

| 圖層 | 作法 |
| --- | --- |
| 地形 | **一次**烘成單一 `BufferGeometry`（頂點色 + `MeshLambertMaterial` + `flatShading`） |
| 海平面 | 整張地圖大小的半透明藍色平面，固定在 `y = 0`（`depthWrite: false`） |
| 水（溪／湖） | `InstancedMesh`，半透明亮藍扁方塊 `1 × 0.5 × 1`，上限 20000 |
| 田 | `InstancedMesh`，扁平板 `1 × 0.15 × 1`，依狀態五色，上限 20000 |
| 人 | `InstancedMesh`，方塊小人 `0.9 × 2.4 × 0.9`，族色，上限 2000 |
| 生病 | 另一個 `InstancedMesh`，頭頂 `0.5` 白方塊，上限 2000 |
| 鹿 | `InstancedMesh`，棕色箱子 `0.8 × 0.8 × 1.3`，上限 4000 |
| 選取標記 | 單一黃方塊 `Mesh`，跟著被選中的人移動 |

地形的每個陸地格產生一個頂面 quad；四個側面**只在鄰格較低（或是海、或出界）時**才產生，
並一路補到鄰格高度（上限 8 方塊，再深也在水面下看不到了）。實測 300×300 的島：
66020 個陸地格 → 116900 個 quad、701400 個頂點、約 24 MB 的屬性陣列，烘焙約 50 ms。

頂面顏色依 `zone`（沙＝淺黃、平原＝草綠、丘＝深綠、岩＝灰、火口＝灰褐），再依高度分成
6 階微調明暗（高處略亮）；側面一律土棕色。海底頂面依深度在深藍／淺藍之間漸層，
透過半透明海面隱約可見。

### 相機與操作

`OrbitControls`。初始位置在島中心東南方上空 45°（距離 `n × 1.15 = 345`，剛好框住全島），
縮放限制 `[30, 600]`，極角限制在 `0.08 ~ 90° - 0.05` 之間，所以永遠不會轉到地底下。

- 左鍵拖曳：旋轉
- 滾輪：縮放
- 右鍵拖曳：平移
- 左鍵點小人：raycast 打人的 `InstancedMesh`，用 `instanceId` 反查 `Person` 餵給人物資訊卡；
  被選中的人頭頂會出現黃方塊
- 左下角：＋／－／「全島」按鈕

### 光

一盞 `DirectionalLight`（東南上方）＋ 一盞 `AmbientLight`，**不開陰影**——flat shading
本身就把每個面分得很清楚，而對 10 萬個 quad 跑 shadow pass 的代價遠大於它帶來的可讀性。

---

## 效能注意事項

**地形只建一次。** `buildTerrain()` 兩趟處理：第一趟數出總 quad 數，第二趟才配置
剛好大小的 `Float32Array` 並填滿。沒有可變長度陣列、沒有重新配置。

**每筆 `ViewState` 只寫 instance 的 matrix／color，不重建任何東西。** 實測 14500 個
instance 約 8 ms，而且一個模擬日才發生一次。`requestAnimationFrame` 迴圈裡只有
`controls.update()` 和 `renderer.render()`。

**`meta` 與 `view` 都用 `$state.raw`。** `meta` 帶兩個 9 萬元素的陣列，每筆 `ViewState`
也帶上千個水格與上萬個田格；若用一般 `$state`，Svelte 的深層代理會在讀取時逐一包裝元素
而拖垮繪製。兩者本來就是整包替換，不需要深層反應性。

同理，Three.js 的場景物件 **不能** 放進 `$state`——被代理過的 renderer／camera 會壞掉。
`MapView.svelte` 用一個普通變數持有它，另外用 `ready` 這個 state 當作可用訊號。

### 兩個會咬人的 Three.js 細節

1. **`instanceColor` 不要配 `vertexColors: true`。** 只要 `setColorAt()` 配置了
   `instanceColor`，three 就會在 fragment shader 定義 `USE_COLOR`；但如果材質同時開了
   `vertexColors`，vertex shader 會去讀 `BoxGeometry` 根本沒有的 `color` 屬性，
   未綁定的屬性讀起來是 `(0,0,0)` ⇒ **整批方塊變全黑**。

2. **光的強度要乘上 π。** three 的 Lambert BRDF 有 `1/PI`，所以
   `(ambient + directional × N·L) / π` 才是最後乘在顏色上的係數。目前
   `directional = 2.5`、`ambient = 1.3`，頂面約 1.0、向陽側面約 0.8、背陽側面約 0.41。
   頂點色是**直接寫進 BufferAttribute 的**，three 不會幫它做色彩空間轉換，
   所以 `terrain.ts` 自己把 sRGB 轉成 linear（`Color.setHex()` 走的 instance 色則會自動轉）。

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
   ├─ app.css              # 單一深色皮膚的 CSS 變數
   ├─ App.svelte           # 版面、meta 載入重試、連線生命週期
   ├─ state.svelte.ts      # runes 全域狀態（meta/view 用 $state.raw）
   ├─ types.ts             # 與 Rust serve.rs 對應的線上型別
   ├─ lib/
   │  ├─ api.ts            # fetch 包裝、hps log 刻度換算
   │  ├─ connection.ts     # WebSocket + 輪詢降級
   │  └─ labels.ts         # 英文 enum → 繁體中文
   ├─ scene/
   │  ├─ colors.ts         # 全部顏色（側欄圖例也共用同一份）
   │  ├─ terrain.ts        # 方塊地形烘焙（單一 BufferGeometry）
   │  └─ island.ts         # Three.js 場景、相機、疊加層、點擊命中
   └─ components/
      ├─ MapView.svelte    PlaybackControls.svelte  EventLog.svelte
      ├─ Sidebar.svelte    TribeCards.svelte        PersonCard.svelte
      └─ WeatherBar.svelte Curves.svelte            Legend.svelte
```
