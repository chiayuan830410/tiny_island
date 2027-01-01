#!/bin/zsh
# 建築與地面方塊的貼圖：照 tools/textures/textures.json 產生，或畫總覽圖（都在 Docker 裡跑）。
#
#   tools/textures.sh gen                          重新產生資料表裡的每一張貼圖（寫進 game/island_1700/mods/*/textures/）
#   tools/textures.sh sheet 輸出.png [標題] [遊戲目錄]  畫總覽圖：每個非植物的 node 一張等角立體＋各面貼圖
#                                                  （遊戲目錄預設是這個 repo 的 game/island_1700；
#                                                    給舊版解出來的目錄就能畫「修改前」）
cd "$(dirname "$0")/.."
docker build -q -t tiny-island-textures tools/textures > /dev/null || exit 1
case "$1" in
  gen)
    docker run --rm -v "$PWD/game/island_1700:/game" -v "$PWD/tools:/tools:ro" tiny-island-textures \
      python /tools/textures/gen.py /game ;;
  sheet)
    out="${2:?要給輸出檔名}" title="${3:-建築與地面方塊的貼圖}" game="${4:-$PWD/game/island_1700}"
    outdir="${out:A:h}"
    # 砍樹的木屑粒子不是 node，從程式裡把它用的貼圖抓出來一起畫
    chip=$(grep -A14 "木屑粒子" "$game/mods/island_actors/init.lua" | sed -n 's/.*texture = "\([^"]*\)".*/\1/p' | head -1)
    print "[{\"zh\":\"砍樹噴出的木屑（粒子）\",\"texture\":\"$chip\"}]" > "$outdir/.sheet_extras.json"
    docker run --rm -v "$game:/game:ro" -v "$PWD/tools:/tools:ro" -v "$outdir:/out" tiny-island-textures \
      sh -c "luajit /tools/textures/dump.lua > /out/.sheet_nodes.json && \
             python /tools/textures/sheet.py /out/.sheet_nodes.json /game /out/${out:t} '$title' /out/.sheet_extras.json"
    rm -f "$outdir/.sheet_nodes.json" "$outdir/.sheet_extras.json" ;;
  *)
    print "用法：tools/textures.sh gen | sheet 輸出.png [標題] [遊戲目錄]"; exit 1 ;;
esac
