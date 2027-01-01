#!/bin/zsh
# 礦點的貼圖、貼圖總覽圖、礦點俯視圖（SPEC §3.5.4）。全部在容器裡跑，不動主機。
#   tools/oregen.sh                 重新產生貼圖（寫進 island_nodes/textures）
#   tools/oregen.sh --sheet <路徑>  另外畫一張貼圖總覽（每種礦放大）
#   tools/oregen.sh --map <路徑>    另外畫一張礦點俯視圖（位置讀遊戲自己的 island_mapgen/ore_sites.lua）
# 顏色與花紋的參數在 tools/oregen/textures.json；固定亂數種子：同一份參數每次產生的圖一模一樣。
# 用的是植物貼圖那個映像檔（Python＋Pillow＋LuaJIT＋中文字型），不另外做一個。
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-plantgen tools/plantgen > /dev/null || exit 1
mounts=()
args=()
while [[ $# -ge 2 ]]; do
  mkdir -p "$(dirname "$2")"
  mounts+=(-v "$(cd "$(dirname "$2")" && pwd):/out$#")
  args+=("$1" "/out$#/$(basename "$2")")
  shift 2
done
docker run --rm -v "$PWD:/work" $mounts --entrypoint python tiny-island-plantgen /work/tools/oregen/oregen.py $args
