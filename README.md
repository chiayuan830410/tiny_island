# tiny_island

四個 AI 模型各扮演十個 1700 年代渡海移民，在一座對稱火山島上生存。規格見 `SPEC.md`（唯一規格來源）。

## 啟動

```sh
make up          # Luanti 世界伺服器（UDP 30000；只能在主資料夾）
make brain-up    # 主機側大腦服務（包 claude -p；重開機後要重跑這條）
make down        # 停伺服器（容器與 log 留著，playreport 要讀）
make status      # 現在開著什麼、哪些東西在變大
make             # 列出全部目標：測試、報告、清理（SPEC §13「開關服務與清理」）
```

brain server 是唯一跑在主機上的元件：`claude -p` 的訂閱憑證在 macOS Keychain，容器拿不到（SPEC §12）。對外公開前改走 API key 並整個進 Docker。

## 觀看

Luanti 客戶端連 `127.0.0.1:30000`，名字 `ken`。

- `/who` 角色清單（#編號）；`/goto 1` 瞬移到角色旁
- 右鍵點角色＝狀態面板（身上物品、身體感覺、在想什麼、記憶）
- `/speed 1/20|1/10|1/5|1|2|5` 模擬倍速（開機是 1 倍；最快 5 倍）
- `/deer` 鹿的位置；`/grantme all` 拿 fly/noclip（K 飛行、J 快速）

## 結構

- `game/island_1700/` — 自製遊戲內容（mapgen、節點、物品、角色、動物、大腦橋、切片、觀察者工具）
- `server/` — Luanti 設定與世界資料（volume）
- `brain/` — 主機側大腦服務（提示詞、schema、呼叫紀錄 calls.jsonl）
