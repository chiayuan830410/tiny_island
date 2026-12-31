#!/bin/zsh
# 世界規則自動測試：在獨立容器裡跑 island_selftest（罐頭意圖，不呼叫模型，零 token）。
# 每次從全新的世界開始，跑完容器自己關機。結果看最後的「[selftest] 結果」那行；
# 完整日誌在 server/testdata/last.log。
# 用法：tools/selftest.sh [測試名稱過濾字串]
cd "$(dirname "$0")/.."
mkdir -p server/testdata/.minetest
# 每次用新的世界資料夾名稱：刪掉舊世界後馬上在同一路徑重建，
# Docker Desktop 的檔案共享偶爾跟不上（sqlite 開檔失敗）
rm -rf server/testdata/world-*(N)
world="world-$(date +%s)"
mkdir -p "server/testdata/$world"
print "gameid = island_1700\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3" > "server/testdata/$world/world.mt"
{ cat server/testconf/minetest.conf; print "island_selftest_filter = ${1:-}" } > server/testdata/minetest.conf
docker compose -f docker-compose.test.yml run --rm -T \
  luanti-test --world "/var/lib/minetest/$world" --gameid island_1700 \
  --config /var/lib/minetest/minetest.conf > server/testdata/last.log 2>&1
grep -E "\[selftest\]|ERROR|stack traceback|\.lua:[0-9]+:|what\(\)" server/testdata/last.log
