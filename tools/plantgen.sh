#!/bin/zsh
# 植物的貼圖與樹種總覽圖（SPEC §3.5.3、附錄 C「植物的外觀」）。全部在容器裡跑，不動主機。
#   tools/plantgen.sh                 重新產生貼圖（寫進 island_nodes/textures）
#   tools/plantgen.sh --sheet <路徑>  另外畫一張總覽圖：每種樹的樹形＋樹幹、樹葉貼圖放大
# 顏色與花紋的參數在 tools/plantgen/textures.json；樹形在 island_nodes/plant_data.lua。
# 固定亂數種子：同一份參數每次產生的圖一模一樣。
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-plantgen tools/plantgen > /dev/null || exit 1
sheet_mount=()
args=()
if [[ "$1" == "--sheet" && -n "$2" ]]; then
  mkdir -p "$(dirname "$2")"
  sheet_mount=(-v "$(dirname "$2"):/sheet")
  args=(--sheet "/sheet/$(basename "$2")")
fi
docker run --rm -v "$PWD:/work" $sheet_mount tiny-island-plantgen $args
