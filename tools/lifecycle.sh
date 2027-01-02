#!/bin/zsh
# 開關服務與清理的實際做法（Makefile 的目標都叫這裡；SPEC §13「開關服務與清理」）。
# 邏輯放在 shell 腳本而不是 Makefile：make 3.81 的 recipe 一行一個 shell，寫迴圈與判斷很難讀。
#
#   tools/lifecycle.sh <子命令>
#   自動、安全：require-main、tidy（DRY=1 只列）、status（唯讀）
#   人工（要 YES=1 才真的做，沒給就只列出會做什麼）：
#     prune-worktrees、prune-images（FULL=1）、prune-cache、archive-calls、rm-world（W=）、
#     clean-legacy-networks、server-reset
#
# 原則：白名單挑出「確定是本專案測試留下、沒人在用」的東西逐個刪；
# 絕不用 docker 的 prune 類指令（會掃到別的專案：infra、nginx、invoice、5mstop……）。
# prune-cache 是唯一例外，因為 build cache 沒有專案之分，而且它是人工、要 YES=1。
emulate -L zsh
setopt pipefail
cd "$(dirname "$0")/.." || exit 1
source tools/names.env

# 舊版 selftest 用 worktree 資料夾名當 compose project（agent-<17 位 hex>），
# 留下的 <名字>_default 網路 0 容器、沒人會再用
LEGACY_AGENT_RE='^agent-[0-9a-f]{17}$'
# 代理在 scratchpad 的 repo 複本裡跑測試留下的網路：名字太通用，不能用規則比，只能逐一列名、人工刪
LEGACY_NAMED_NETWORKS=(base_default basewt_default oldcode_default)

root=$PWD
self=${root:t}
main=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || { print -u2 "不在 git repo 裡"; exit 1 }
main=${main:h}
wtdir=$main/$WORKTREES_DIR

say() { print -r -- "$@" }
die() { print -u2 -r -- "✗ $*"; exit 1 }
yes_given() { [[ "$YES" == 1 ]] }
need_yes() {  # 沒給 YES=1：提醒怎麼真的做，然後照常結束（只列不刪不算失敗）
  say ""
  say "（以上只是列出。確認要做：make $1 YES=1${2:+ $2}）"
}

# 本專案的測試 compose project：新的 tit-<資料夾>，或舊的 agent-<17 位 hex>
is_test_project() { [[ "$1" == ${TEST_PROJECT_PREFIX}* || "$1" =~ $LEGACY_AGENT_RE ]] }
folder_of() { [[ "$1" == ${TEST_PROJECT_PREFIX}* ]] && say "${1#$TEST_PROJECT_PREFIX}" || say "$1" }
# 那個資料夾還在用嗎：主資料夾永遠在；worktree 看資料夾在不在。
# 自己這個資料夾算「不在用」——tidy 就是在這裡跑的，自己留下、已經停了的東西可以收
folder_alive() {
  [[ "$1" == "$self" ]] && return 1
  [[ "$1" == "${main:t}" ]] && return 0
  [[ -d "$wtdir/$1" ]]
}
containers_on() { docker ps -aq --filter "network=$1" }

cmd_require_main() {
  [[ "$root" == "$main" ]] || die "這個目標只能在主資料夾（$main）執行；現在在 $root。正式伺服器只有一個，worktree 裡開會另起一份、搶 30000 port"
}

cmd_tidy() {
  local dry=0; [[ "$DRY" == 1 ]] && dry=1
  local n_c=0 n_n=0 id name proj
  say "== tidy$( ((dry)) && print '（DRY=1：只列不刪）')"
  # 1. 已經停了的測試容器（正常是 --rm 自己刪；被中斷時會留下 Exited／Created）
  docker ps -a --filter status=exited --filter status=created --filter label=com.docker.compose.project \
    --format '{{.ID}} {{.Names}} {{.Label "com.docker.compose.project"}}' | while read -r id name proj; do
    [[ "$proj" == "$PROD_PROJECT" || "$name" == "$PROD_CONTAINER" ]] && continue
    is_test_project "$proj" || continue
    folder_alive "$(folder_of "$proj")" && continue
    say "  容器 $name（project $proj）"
    ((dry)) || docker rm "$id" > /dev/null || continue
    n_c=$((n_c + 1))
  done
  # 2. 測試 project 的網路：上面 0 個容器（停著的也算有）、對應的 worktree 已經不在
  docker network ls --filter label=com.docker.compose.project \
    --format '{{.Name}} {{.Label "com.docker.compose.project"}}' | while read -r name proj; do
    [[ "$name" == "$PROD_NETWORK" || "$proj" == "$PROD_PROJECT" ]] && continue
    is_test_project "$proj" || continue
    folder_alive "$(folder_of "$proj")" && continue
    [[ -n "$(containers_on "$name")" ]] && continue
    say "  網路 $name（project $proj）"
    ((dry)) || docker network rm "$name" > /dev/null || continue
    n_n=$((n_n + 1))
  done
  # 3. 資料夾已經刪掉的 worktree 留在 .git 裡的紀錄
  local wt; wt=$(git worktree prune -n -v 2>&1)
  [[ -n "$wt" ]] && say "$wt" | sed 's/^/  worktree 紀錄：/'
  ((dry)) || git worktree prune
  say "  $( ((dry)) && print 會刪 || print 刪了) 容器 $n_c 個、網路 $n_n 個$( [[ -n "$wt" ]] && print '、worktree 紀錄如上')"
}

size_of() { [[ -e "$1" ]] && du -sh "$1" 2>/dev/null | cut -f1 || print "（沒有）" }

cmd_status() {
  local proj
  say "== 本專案的容器（正式 $PROD_PROJECT、測試 ${TEST_PROJECT_PREFIX}*／agent-*）"
  docker ps -a --filter label=com.docker.compose.project \
    --format '{{.Label "com.docker.compose.project"}}\t{{.Names}}\t{{.Status}}' | while IFS=$'\t' read -r proj rest; do
    [[ "$proj" == "$PROD_PROJECT" ]] || is_test_project "$proj" || continue
    say "  $proj  $rest"
  done
  say "== 本專案的網路（容器數）"
  docker network ls --filter label=com.docker.compose.project \
    --format '{{.Name}} {{.Label "com.docker.compose.project"}}' | while read -r name proj; do
    [[ "$proj" == "$PROD_PROJECT" ]] || is_test_project "$proj" || continue
    say "  $name（$(containers_on "$name" | wc -l | tr -d " ") 個容器$( [[ "$proj" != "$PROD_PROJECT" ]] && ! folder_alive "$(folder_of "$proj")" && print '；worktree 已不在，tidy 會收')）"
  done
  for name in $LEGACY_NAMED_NETWORKS; do
    docker network inspect "$name" > /dev/null 2>&1 && say "  $name（舊的 scratchpad 複本留下；make clean-legacy-networks）"
  done
  say "== 大腦 :$BRAIN_PORT"
  local pid; pid=$(lsof -nP -tiTCP:$BRAIN_PORT -sTCP:LISTEN 2>/dev/null)
  [[ -n "$pid" ]] && say "  有人在聽（pid ${pid//$'\n'/ }）" || say "  沒有人在聽"
  say "== worktree"
  git worktree list | sed 's/^/  /'
  say "== 會一直長大的東西"
  say "  $main/$CALLS_FILE：$(size_of "$main/$CALLS_FILE")"
  say "  $main/$SERVER_DATA/.minetest/debug.txt：$(size_of "$main/$SERVER_DATA/.minetest/debug.txt")（＋.1：$(size_of "$main/$SERVER_DATA/.minetest/debug.txt.1")）"
  local w worlds=()
  for w in "$main/$SERVER_DATA"/*/world.mt(N); do worlds+=(${w:h:t}); done
  say "  $main/$SERVER_DATA 的世界 ${#worlds} 個：${(j:、:)worlds}"
  say "  $main/$RUNS_DIR：$(size_of "$main/$RUNS_DIR")"
  local d
  for d in "$main" "$wtdir"/*(N/); do
    [[ -d "$d/$TEST_DATA" ]] && say "  ${d#$main/}/$TEST_DATA：$(size_of "$d/$TEST_DATA")"
  done
  say "  image ${IMAGE_PREFIX}*："
  docker images --format '{{.Repository}}:{{.Tag}}\t{{.Size}}' | grep "^$IMAGE_PREFIX" | sed 's/^/    /'
  say "    dangling 帶 label $IMAGE_LABEL 的：$(docker images -q -f dangling=true -f label=$IMAGE_LABEL | wc -l | tr -d ' ') 個"
  say "  build cache（全機共用）：$(docker system df --format '{{.Type}} {{.Size}}' | grep -i 'build cache' | sed 's/^Build Cache //')"
}

# ---------- 人工目標 ----------

cmd_prune_worktrees() {
  git fetch -q origin 2>/dev/null || say "（git fetch 失敗，用本地現有的 origin/main 比）"
  local -a cand=() br=()
  local wpath="" branch="" locked=0 prunable=0 line
  flush() {
    [[ -z "$wpath" ]] && return
    local why=""
    if [[ "$wpath" == "$main" ]]; then why="主資料夾"
    elif [[ "$wpath" == "$root" ]]; then why="就是現在這個"
    elif ((locked)); then why="locked（有代理在用）"
    elif ((prunable)); then why="資料夾已不在（tidy 會收）"
    elif [[ -z "$branch" ]]; then why="detached HEAD"
    elif [[ -n "$(git --no-optional-locks -C "$wpath" status --porcelain 2>/dev/null)" ]]; then why="工作區不乾淨"
    elif ! git merge-base --is-ancestor "refs/heads/$branch" origin/main 2>/dev/null; then why="分支 $branch 還沒併進 origin/main"
    fi
    if [[ -n "$why" ]]; then say "  留著  ${wpath#$main/}：$why"
    else say "  可刪  ${wpath#$main/}（分支 $branch）"; cand+=("$wpath"); br+=("$branch"); fi
    wpath="" branch="" locked=0 prunable=0
  }
  say "== worktree（沒有 lock、工作區乾淨、分支已併入 origin/main 的才刪）"
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) flush; wpath=${line#worktree } ;;
      "branch refs/heads/"*) branch=${line#branch refs/heads/} ;;
      locked*) locked=1 ;;
      prunable*) prunable=1 ;;
    esac
  done < <(git worktree list --porcelain)
  flush
  (( ${#cand} )) || { say "  沒有可刪的"; return 0 }
  yes_given || { need_yes prune-worktrees; return 0 }
  local i
  for i in {1..${#cand}}; do
    git worktree remove "${cand[$i]}" && git branch -d "${br[$i]}"
  done
}

cmd_prune_images() {
  say "== image（只刪本專案的；docker rmi 不加 -f，有容器在用的會被拒絕）"
  local -a ids=()
  local id size created
  docker images -f dangling=true -f "label=$IMAGE_LABEL" --format '{{.ID}} {{.Size}} {{.CreatedSince}}' | while read -r id size created; do
    say "  dangling $id（$size，$created）"; ids+=("$id")
  done
  if [[ "$FULL" == 1 ]]; then
    local ref
    docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | grep "^$IMAGE_PREFIX" | while read -r ref size; do
      say "  有 tag  $ref（$size；下次跑對應的 tools/*.sh 會重 build）"; ids+=("$ref")
    done
  else
    say "  （有 tag 的 ${IMAGE_PREFIX}* 不動；要連它們一起刪加 FULL=1）"
  fi
  (( ${#ids} )) || { say "  沒有可刪的"; return 0 }
  yes_given || { need_yes prune-images "$( [[ "$FULL" == 1 ]] && print FULL=1)"; return 0 }
  docker rmi $ids
}

cmd_prune_cache() {
  say "== docker build cache"
  say "  ⚠ build cache 是整台機器共用的，不分專案：清掉之後別的專案（infra、invoice、5mstop……）下次 build 也要從頭來、變慢。"
  say "  現在的大小：$(docker system df --format '{{.Type}} {{.Size}}' | grep -i 'build cache' | sed 's/^Build Cache //')"
  yes_given || { need_yes prune-cache; return 0 }
  docker builder prune -f
}

brain_pid() { lsof -nP -tiTCP:$BRAIN_PORT -sTCP:LISTEN 2>/dev/null }

cmd_archive_calls() {
  local f="$root/$CALLS_FILE" stamp=$(date +%Y%m%d-%H%M%S)
  local dest="$root/$RUNS_DIR/calls-$stamp.jsonl"
  say "== 封存 $CALLS_FILE"
  [[ -s "$f" ]] || { say "  $f 不存在或是空的，沒東西可封存"; return 0 }
  [[ -n "$(brain_pid)" ]] && die "大腦還在跑（:$BRAIN_PORT 有人在聽），它正在寫這個檔。先 make brain-down"
  say "  $f（$(size_of "$f")）→ ${dest}.gz，原地留一個空檔"
  say "  之後要替封存前的局出報告：gunzip 後用 make report ARGS='--calls <解開的檔>'"
  yes_given || { need_yes archive-calls; return 0 }
  mkdir -p "$root/$RUNS_DIR" && mv "$f" "$dest" && : > "$f" && gzip "$dest" && say "  完成：${dest}.gz"
}

current_world() {  # 跟 docker-compose.yml 的 ${ISLAND_WORLD:-world} 同一個預設
  local w=""
  [[ -f "$root/.env" ]] && w=$(sed -n 's/^ISLAND_WORLD=//p' "$root/.env" | tail -1)
  say "${w:-world}"
}
prod_running() { [[ "$(docker inspect -f '{{.State.Running}}' "$PROD_CONTAINER" 2>/dev/null)" == true ]] }

cmd_rm_world() {
  local cur=$(current_world) d="$root/$SERVER_DATA/$W"
  say "== 刪世界 W=$W（現用的世界：$cur）"
  [[ -n "$W" ]] || die "要給 W=世界名字。現有的：$(for x in "$root/$SERVER_DATA"/*/world.mt(N); do print -n "${x:h:t} "; done)"
  [[ "$W" == */* || "$W" == .* ]] && die "W 只能是 $SERVER_DATA 底下一層的世界名字"
  [[ "$W" == "$cur" ]] && die "$W 是 .env 現在用的世界，不能刪"
  [[ -f "$d/world.mt" ]] || die "$d 不是世界資料夾（沒有 world.mt）"
  prod_running && die "伺服器還在跑，先 make down"
  say "  會刪 $d（$(size_of "$d")）"
  yes_given || { need_yes rm-world "W=$W"; return 0 }
  rm -rf -- "$d" && say "  完成"
}

cmd_clean_legacy_networks() {
  say "== 舊的測試網路（0 個容器才列；不管對應的 worktree 還在不在——現在的測試不開網路，不會再用到它們）"
  local -a nets=()
  local name proj
  for name in $LEGACY_NAMED_NETWORKS; do
    docker network inspect "$name" > /dev/null 2>&1 || continue
    [[ -n "$(containers_on "$name")" ]] && { say "  留著 $name：上面有容器"; continue }
    say "  $name（scratchpad 的 repo 複本跑測試留下）"; nets+=("$name")
  done
  docker network ls --filter label=com.docker.compose.project \
    --format '{{.Name}} {{.Label "com.docker.compose.project"}}' | while read -r name proj; do
    [[ "$name" == "$PROD_NETWORK" || "$proj" == "$PROD_PROJECT" ]] && continue
    is_test_project "$proj" || continue
    [[ -n "$(containers_on "$name")" ]] && { say "  留著 $name：上面有容器"; continue }
    say "  $name（project $proj）"; nets+=("$name")
  done
  (( ${#nets} )) || { say "  沒有可刪的"; return 0 }
  yes_given || { need_yes clean-legacy-networks; return 0 }
  for name in $nets; do docker network rm "$name" > /dev/null && say "  刪了 $name"; done
}

cmd_server_reset() {
  cmd_require_main
  local log="$root/$RUNS_DIR/$(date +%Y%m%d-%H%M%S)-luanti.log"
  say "== server-reset：先把 $PROD_CONTAINER 的 log 存到 $log，再 docker compose down（容器與網路刪掉，世界資料夾不動）"
  yes_given || { need_yes server-reset; return 0 }
  mkdir -p "$root/$RUNS_DIR"
  if docker inspect "$PROD_CONTAINER" > /dev/null 2>&1; then
    docker logs "$PROD_CONTAINER" > "$log" 2>&1 || die "存 log 失敗，不往下 down（log 刪了就找不回來）"
    say "  log 存好了（$(size_of "$log")）"
  else
    say "  沒有 $PROD_CONTAINER 這個容器，沒有 log 可存"
  fi
  docker compose down
}

case "$1" in
  require-main) cmd_require_main ;;
  tidy) cmd_tidy ;;
  status) cmd_status ;;
  prune-worktrees) cmd_prune_worktrees ;;
  prune-images) cmd_prune_images ;;
  prune-cache) cmd_prune_cache ;;
  archive-calls) cmd_archive_calls ;;
  rm-world) cmd_rm_world ;;
  clean-legacy-networks) cmd_clean_legacy_networks ;;
  server-reset) cmd_server_reset ;;
  *) die "不認得的子命令：$1（看 make help）" ;;
esac
