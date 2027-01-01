#!/bin/zsh
# 產生每一種動物的模型與貼圖（方塊風），在容器裡跑、不動主機。
# 部件尺寸與顏色在 tools/animal_models/shapes.py 與 shapes_added.py；改了之後重跑這支，產生的檔案要一起提交：
#   game/island_1700/mods/island_animals/models/island_*.glb（glTF：帶骨頭與動畫）
#   game/island_1700/mods/island_animals/textures/island_*.png
#   game/island_1700/mods/island_animals/model_sizes.lua（每個模型的實際大小與動法，遊戲讀這份）
# 用法：tools/animal_models.sh [總覽圖要存到哪裡.png] [added]
#   給了路徑就另外畫一張給人看的總覽圖（每個模型一張側面＋一張斜角）；
#   第二個參數寫 added＝總覽圖只畫 shapes_added.py 那一批（清單定案新增的物種）。
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-animal-models tools/animal_models > /dev/null || exit 1
mounts=(-v "$PWD/tools:/tools:ro" -v "$PWD/game/island_1700/mods/island_animals:/mod")
extra=()
if [[ -n "$1" ]]; then
  sheet="${1:A}"
  mkdir -p "${sheet:h}"
  mounts+=(-v "${sheet:h}:/sheet")
  extra+=(--sheet "/sheet/${sheet:t}")
  [[ "$2" == "added" ]] && extra+=(--sheet-added)
fi
docker run --rm "${mounts[@]}" tiny-island-animal-models --mod /mod "${extra[@]}"
