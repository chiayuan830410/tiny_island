#!/bin/zsh
# 量步行時間：四個登陸點到最近的淡水、到火口湖要走多久（改速度之前 vs 之後），以及各種條件下的速度。
# 不開遊戲伺服器（零 token）；用的是 island_mapgen 的地形函數與 island_pace 的速度函式（SPEC §3.1）。
# 調了 island_core/pace.lua 的數字之後跑這支看後果。用法：tools/walktime.sh
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-puretest tools/puretest > /dev/null || exit 1
docker run --rm -v "$PWD/game/island_1700:/game:ro" -v "$PWD/tools:/tools:ro" -v "$PWD/server/conf:/conf:ro" \
  --entrypoint luajit tiny-island-puretest /tools/walktime/run.lua
