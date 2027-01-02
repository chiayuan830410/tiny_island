#!/bin/zsh
# 世界規則自動測試：在獨立容器裡跑 island_selftest（罐頭意圖，不呼叫模型，零 token）。
# 每次從全新的世界開始，跑完容器自己關機。
#
#   tools/selftest.sh                 全部：每一組一個容器，同時跑（上線前跑這個）
#   tools/selftest.sh -g water        只跑一組（改哪裡跑哪組；可用逗號給多組）
#   tools/selftest.sh -g water 淺水   一組裡名稱含這串字的案例
#   tools/selftest.sh 淺水            所有組裡名稱含這串字的案例（一個容器）
#   tools/selftest.sh --guide …     同上，跑完另外把這次開機產生的通則抄到專案根目錄的 GUIDE.md
#                                   （--guide 放最前面；不加就不動 GUIDE.md——平常跑測試不該弄髒工作區）
#
# 完整日誌在 server/testdata/last-<組名>.log（單一容器時是 last-all.log）。
# 同一個資料夾同時只能跑一份（server/testdata/.lock）；第二份會直接結束、回傳 2。
# 平常用 make test（G=組 F=過濾）跑，開頭會先收掉中斷過的測試留下的容器。
cd "$(dirname "$0")/.."

# 案例分組＝island_selftest/cases_<組名>.lua；新增一組要同時加進那個 mod 的 groups.lua
GROUPS=(pure building furnishing weather production ecology opening water people body clock wear fight guide vision fire plants mining pottery family metal cart refs observer)

write_guide=0
if [[ "$1" == "--guide" ]]; then write_guide=1; shift; fi

groups="" filter=""
if [[ "$1" == "-g" ]]; then
  groups="$2"; filter="${3:-}"
else
  filter="${1:-}"
fi

source tools/names.env
# compose project＝固定前綴＋資料夾名，跟正式伺服器（主資料夾的 project tiny_island）分開：
# 同名時在主資料夾對其中一邊 down --remove-orphans 會連另一邊的容器一起收掉（SPEC §13）
project="${TEST_PROJECT_PREFIX}${${PWD:t}:l}"
project=${project//[^a-z0-9_-]/-}

mkdir -p server/testdata
# 同一個資料夾同時只能跑一份：後開的那份開頭會把前一份正在用的世界刪掉。
# mkdir 是原子的，拿得到才算搶到；上一份被 kill -9 留下的鎖，看裡面記的 pid 已經不在就接手
lock=server/testdata/.lock
if ! mkdir "$lock" 2>/dev/null; then
  holder=$(<"$lock/pid" 2>/dev/null)
  if [[ -n "$holder" ]] && kill -0 "$holder" 2>/dev/null; then
    print -u2 "這個資料夾已經有一份 selftest 在跑（pid $holder），等它跑完再開"; exit 2
  fi
  print -u2 "（接手上一份沒收掉的鎖：pid ${holder:-不明} 已經不在）"
fi
print $$ > "$lock/pid"
trap 'rm -rf "$lock"' EXIT
trap 'exit 130' INT TERM

# 每次用新的世界資料夾名稱：刪掉舊世界後馬上在同一路徑重建，
# Docker Desktop 的檔案共享偶爾跟不上（sqlite 開檔失敗）。
# 引擎的 debug.txt 是接著寫的，開機時超過 50 MB 才換成 debug.txt.1（引擎 debug_log_size_max 的預設）；
# 24 組同時寫同一個檔，測試又用不到舊的，每次清掉
rm -rf server/testdata/world-*(N) server/testdata/last-*.log(N) server/testdata/minetest-*.conf(N) \
  server/testdata/.minetest/debug.txt(N) server/testdata/.minetest/debug.txt.1(N)
stamp=$(date +%s)

# run_one <標籤> <組（逗號分隔，空＝全部）> <過濾字串>
run_one() {
  local label="$1" world="world-$stamp-$1"
  mkdir -p "server/testdata/$world"
  print "gameid = island_1700\nbackend = sqlite3\nmod_storage_backend = sqlite3\nauth_backend = sqlite3\nplayer_backend = sqlite3" > "server/testdata/$world/world.mt"
  { cat server/testconf/minetest.conf
    print "island_selftest_groups = $2"
    print "island_selftest_filter = $3" } > "server/testdata/minetest-$label.conf"
  docker compose -p "$project" -f docker-compose.test.yml run --rm -T \
    luanti-test --world "/var/lib/minetest/$world" --gameid island_1700 \
    --config "/var/lib/minetest/minetest-$label.conf" > "server/testdata/last-$label.log" 2>&1
}

t0=$(date +%s)
if [[ -z "$groups" && -z "$filter" ]]; then
  labels=($GROUPS)
  for g in $GROUPS; do run_one "$g" "$g" "" & done
  wait
else
  labels=(all)
  run_one all "$groups" "$filter"
fi

# 彙整：失敗的案例、錯誤訊息、每組一行結果、總計
pass=0 fail=0 missing=0
for l in $labels; do
  log="server/testdata/last-$l.log"
  grep -E "\[selftest\] (✗|　)|ERROR\[Main\]|stack traceback|what\(\)" "$log" | grep -v "CurlFetch" | cut -c1-400
  line=$(grep -E "\[selftest\] 結果" "$log" | tail -1)
  if [[ -z "$line" ]]; then
    print "[$l] 沒有跑完（看 $log）"; missing=$((missing + 1)); continue
  fi
  p=${${line##*結果：}%% 通過*}; f=${${line##*／}%% 失敗*}
  pass=$((pass + p)); fail=$((fail + f))
  print "[$l] $p 通過／$f 失敗"
done
# 通則是遊戲開機時從資料產生的；要求了（--guide）才抄一份到專案根目錄給人看（SPEC 附錄 G）
if (( write_guide )); then
  for g in server/testdata/world-*/GUIDE.md(N[1]); do cp "$g" GUIDE.md; print "GUIDE.md 已重新產生"; done
fi
print "總計：$pass 通過／$fail 失敗，花了 $(( $(date +%s) - t0 )) 秒"
(( fail == 0 && missing == 0 ))
