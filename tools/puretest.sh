#!/bin/zsh
# 純計算的規則測試：不開遊戲伺服器，約一秒跑完（零 token）。
# 測的是 island_selftest/cases_pure.lua 那一組（天氣統計、氣溫、出發前清單的核對…）。
# 地形用引擎測試那份設定（server/testconf）的種子算：跟 tools/selftest.sh 裡是同一座島。
# 用法：tools/puretest.sh [案例名稱過濾字串]
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-puretest tools/puretest > /dev/null || exit 1
docker run --rm -v "$PWD/game/island_1700:/game:ro" -v "$PWD/tools:/tools:ro" \
  -v "$PWD/server/testconf:/conf:ro" tiny-island-puretest "$@"
