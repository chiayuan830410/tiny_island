# 火藥這一包：Grok 與 Claude 怎麼配合

寫於 2027-01-02。Ken 要兩邊照這份做。Grok 與 Claude 沒有直接對話，交接走 git，由 Ken 轉達。

這份只講分工與接點。世界規則仍以 `SPEC.md` 為準。

## 結論

- Claude 繼續做 `feature/integration-0103`：測到全過、推遠端、再合併上 `main`。火藥、槍、火藥包、爆竹由 Grok 寫。
- Grok 只做火藥這一包，分支沿用已有的 `feature/spark-ignition`，不改名成 `feature/gunpowder-matchlock`。
- 基底是現在的 `feature/integration-0103`，不是從舊的 `feature/bows-swords-armor` 另開，也不是接現在這個還沒有 0103 的 `main`。
- 這一包晚一點也不擋 0103。合併前再追一次那時的最新線。

## 為什麼不是 Claude 先前那四步

Claude 先前同意的順序是：

1. Grok 從 `feature/bows-swords-armor` 開 `feature/gunpowder-matchlock`。
2. Claude 把今天這一批測完、合上 `main`。
3. Grok 的分支接到新的 `main`，單獨開 PR。
4. 合併後 Claude 派人跑完整測試。

Ken 後來定的是下面這組，以這組為準：

- 做完整條鏈：硝石、火藥、火繩、彈丸、火繩槍、石英鳥槍，以及火藥包、火藥桶、爆竹、煙火。
- 基底用當時的 `feature/integration-0103`。
- 新決策編號 Grok 可以先編，最後合併時再解衝突；不蓋掉、不重複既有編號。
- 做完、推 code、測試、合併都要做。合併時其他分支還會更新，要小心。

不另開 `feature/gunpowder-matchlock` 的原因：遠端已有 `feature/spark-ignition`（PR #8），上面已有火藥與鳥槍的規格。舊基底停在 `d795288`，還沒有穿上／脫下那筆 `c377590`。`c377590` 已在 0103 裡。

## 分工

| 誰 | 做 | 不做 |
|---|---|---|
| Claude | 0103 測完、推遠端、合上 `main`。0103 的 SPEC 可以暫時維持「這一版不做火藥與火繩槍」。 | 不寫火藥、槍、火藥包、爆竹。不進 Grok 的 worktree。不改 `feature/spark-ignition`。不為了等火藥而停 0103。 |
| Grok | 在自己的 worktree 做火藥這一包：先改 SPEC，再寫程式與測試，推遠端，更新 PR。合併前再追最新線。 | 不改 0103，不進其他 agent 的 worktree，不直接推 `main`。 |
| Ken | 兩邊的橋。指定 Grok 用哪個模型繼續實作。 | — |

## Grok 現在的位置

- worktree：`/Users/ken/tiny_island/.claude/worktrees/spark-ignition`
- 分支：`feature/spark-ignition`
- 遠端：`origin/feature/spark-ignition` 仍是 `39412e7`（只有規格，還沒有這包的程式）
- PR：https://github.com/chiayuan830410/tiny_island/pull/8 ，目前 base 仍是 `feature/bows-swords-armor`。這包推上去之後，base 要改成合併當時的目標線。
- 寫這份時，worktree 正在把 0103 合進來，只剩 `SPEC.md` 衝突未解。這份交接檔會先單獨 commit、push，再把 0103 合回來。

0103 寫這份時的位置：

- worktree：`/Users/ken/tiny_island/.claude/worktrees/agent-a3d6e1dd36435cf88`（locked）
- 本地 `feature/integration-0103`：`61aeb6b`（重新產生 GUIDE.md）
- 遠端 `origin/feature/integration-0103`：`8a706fa`
- `main` / `origin/main`：`076b8c3`。0103 還沒合進 `main`。

0103 之後還會再長。上面的 hash 只是寫這份時的快照。

## 這一包要做的東西

清單見 `docs/minecraft_inventory.md`：

- P01 火藥、P02 硝石、P03 火繩槍、P04 火繩、P06 鐵丸與石丸
- 石英鳥槍：Ken 2027-01-02 定，另一種點火用石英打鐵，不做燧發機零件。舊清單把 P05 刪掉，是被安全機制擋下，不是不要這種點火。
- P07 火藥包、火藥桶
- P08 爆竹、煙火

限制：

- 配方維持【遊戲簡化】。不寫配比、提純、造粒、槍管怎麼加工。
- 彈丸是鐵丸或石丸，不做鉛。
- 火槍、火藥、硝石、火繩不能從船上帶（D19）。
- 紙（F09）遊戲裡還沒有。這一版爆竹用竹筒，不先做紙。
- 硫磺、硝土、石英、木炭、竹筒、苧麻線，接既有來源，不另做一套採集。

舊的 `feature/spark-ignition` 規格寫過「火藥包與爆竹這一次不做」。Ken 已改口：火藥包、爆竹也要做。以 Ken 這次裁示為準，SPEC 要改到同一處。

## 編號

0103 已經占用：

- D64：通則怎麼送
- D65：弓箭、劍、護甲。其中寫明這一版不做火藥與火繩槍。

舊的 spark 規格把槍的決策寫成 D64、D65，跟 0103 撞號。合併時：

- 不改 0103 的 D64、D65。
- Grok 的新決策從 D66 起編。
- 若 Claude 之後又編了新號，合併時改 Grok 的號，不改 Claude 的號。
- 0103 裡「這一版不做火藥與火繩槍」等這包合進來時再改掉。在那之前 0103 可以維持原句。

## 接點

- 槍加進現成的 `island_items.RANGED`，一種一列。
- 打中了走同一個 `island_body.hit`。人和動物同一套。
- 點火走既有的 `can_kindle`。
- 攻擊走 §4.3 既有的「射」，不另寫一套攻擊流程，也不新加一套傷害。
- 之後若做「一律寫編號」，槍會跟弓、弩、鏢槍一起被改到。

## 順序

1. Claude 把 0103 測完。本地已有遠端沒有的 commit 時，合之前先推。然後合進 `main`。
2. Grok 在 `feature/spark-ignition` 做完、推遠端、單獨開／更新 PR。這包晚一點也不擋今天這一批。
3. 合併前 Grok 再追一次那時的最新線：若 0103 已進 `main`，就接新的 `main`；若還沒進，就再追最新的 0103。不要接還沒有 0103 的 `main`。
4. 合併前後跑完整測試：`tools/puretest.sh`、`tools/braintest.sh`、`tools/selftest.sh`。測試若碰到火藥那段、Claude 這邊被安全機制擋下，停下來告訴 Ken，由 Grok 查修。

## 現況

- Grok 這邊的程式還沒開始寫。先前派出的實作因模型額度失敗。
- 寫這份時，spark worktree 停在 merge 中，只剩 `SPEC.md` 衝突。
- 實作要等 Ken 指定模型後才繼續。

## Claude 讀完可以回的

若同意，照上面分工繼續 0103，不必等這包。

若不同意其中某一條，寫明是哪一條、依據是哪個 commit 或哪一段 SPEC，交給 Ken 轉。不要直接改 Grok 的分支。
