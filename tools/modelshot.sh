#!/bin/zsh
# 遊戲內實拍：在容器裡開真的 Luanti 客戶端（軟體繪圖），把每個動物模型排在半空中拍照。
# 改了動物外觀（tools/animal_models.sh）之後用這支確認引擎裡真的畫得出來、貼圖對得上。
# 不碰主伺服器、不接大腦；世界是暫時的（server/testdata/modelshot-*，每次重建）。
# 用法：tools/modelshot.sh <輸出資料夾>   → 輸出 ingame_01.png、ingame_02.png…（大的動物在前幾張，不動的）、
#   ingame_01_p1.png…p4（動畫停在週期的四個時刻）與 client.log
cd "$(dirname "$0")/.."
[[ -n "$1" ]] || { print "用法：tools/modelshot.sh <輸出資料夾>"; exit 1 }
out="${1:A}"
mkdir -p "$out"
docker build -q -t tiny-island-modelshot tools/modelshot > /dev/null || exit 1
rm -rf server/testdata/modelshot-*(N)
work="$PWD/server/testdata/modelshot-$(date +%s)"
mkdir -p "$work/world/worldmods"
cp -R tools/modelshot/worldmod "$work/world/worldmods/zz_modelshot"
print "gameid = island_1700\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3" > "$work/world/world.mt"
# 遊戲設定沿用自動測試那一份（不接大腦、不自動開局），拿掉只有伺服器用得到的
{ grep -v "selftest\|server_name\|static_spawnpoint\|mg_name" server/testconf/minetest.conf; cat tools/modelshot/client.conf } > "$work/client.conf"
docker run --rm -v "$work:/v" -v "$out:/out" -v "$PWD/tools/modelshot/run.sh:/run.sh:ro" \
  -v "$PWD/game/island_1700:/usr/share/luanti/games/island_1700:ro" tiny-island-modelshot /run.sh
rc=$?
cp "$work/client.log" "$out/client.log"
# 模型、貼圖載入有問題會在這裡（音效裝置在容器裡本來就沒有，不算）
grep -iE "ERROR|WARNING" "$out/client.log" | grep -viE "audio|alsa|locale|CurlFetch|active block modifiers" | cut -c1-300
exit $rc
