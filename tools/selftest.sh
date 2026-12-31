#!/bin/zsh
# 世界規則自動測試：在獨立容器裡跑 island_selftest（罐頭意圖，不呼叫模型，零 token）。
# 每次從全新的世界開始，跑完容器自己關機。結果看最後的「[selftest] 結果」那行。
# 用法：tools/selftest.sh [測試名稱過濾字串]
cd "$(dirname "$0")/.."
rm -rf server/testdata
mkdir -p server/testdata
print "island_selftest_filter = ${1:-}" > server/testdata/filter.conf
cat server/testconf/minetest.conf server/testdata/filter.conf > server/testdata/minetest.conf
docker compose -f docker-compose.test.yml run --rm -T \
  luanti-test --world /var/lib/minetest/world --gameid island_1700 \
  --config /var/lib/minetest/minetest.conf 2>&1 \
  | grep -E "\[selftest\]|ERROR|WARNING.*island|stack traceback|\.lua:" 
