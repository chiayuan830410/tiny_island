#!/bin/zsh
# 物品縮圖（SPEC §10）：照 tools/icons/pixels.py 的像素資料產生每一樣東西的 PNG，再拼一張總覽圖給人看。
# 在容器裡跑，不動主機、不開遊戲。
#
#   tools/icons.sh                    產生全部 PNG（寫進各 mod 的 textures/）
#   tools/icons.sh --sheet 輸出.png    另外拼總覽圖：每一樣放大 8 倍、旁邊標中文名
#
# 每一樣都有自己的圖、檔案都在、沒有共用：island_selftest「物品縮圖」案例檢查（tools/puretest.sh 物品縮圖）。
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-icons tools/icons > /dev/null || exit 1
docker run --rm -v "$PWD/game/island_1700:/game" -v "$PWD/tools:/tools:ro" -w /tools/icons \
  tiny-island-icons python icons.py build /game || exit 1
if [[ "$1" == "--sheet" && -n "$2" ]]; then
  out="${2:A}"
  docker build -q -t tiny-island-puretest tools/puretest > /dev/null || exit 1
  docker run --rm --entrypoint luajit -v "$PWD/game/island_1700:/game:ro" -v "$PWD/tools:/tools:ro" \
    tiny-island-puretest /tools/icons/list_items.lua > "${out:r}.items.json" || exit 1
  docker run --rm -v "$PWD/game/island_1700:/game:ro" -v "$PWD/tools:/tools:ro" -v "${out:h}:/out" -w /tools/icons \
    tiny-island-icons python icons.py sheet "/out/${out:r:t}.items.json" /game "/out/${out:t}" || exit 1
  rm -f "${out:r}.items.json"
  print "總覽圖：$out"
fi
