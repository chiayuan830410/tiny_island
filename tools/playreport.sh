#!/bin/zsh
# 一局跑得順不順（SPEC §12）：讀 brain/calls.jsonl 與遊戲容器的 log，出一份繁中 Markdown 報告。
# 只讀：不動遊戲、不重啟容器或服務、不呼叫模型（零 token）。在容器裡跑，不動主機。
#
#   tools/playreport.sh                               最近一次開局到現在，印在畫面上
#   tools/playreport.sh --out runs/局1.md             另存報告，旁邊同名 .json 是資料檔
#   tools/playreport.sh --from "2027-01-01 11:08:40" --to "2027-01-01 13:08"   指定範圍（主機時間）
#   tools/playreport.sh --out runs/局2.md --compare runs/局1.json              總表加一欄對照局
#   --calls 路徑   改讀別的 calls.jsonl（預設 brain/calls.jsonl）
#   --container 名字   遊戲容器（預設 tiny_island-luanti-1）
#
# 四項指標的算法、對照表與門檻：tools/playreport/rules.json、playreport.py。
cd "$(dirname "$0")/.."

calls=brain/calls.jsonl out="" cmp="" container=tiny_island-luanti-1 args=()
while (( $# )); do
  case "$1" in
    --calls) calls="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --compare) cmp="$2"; shift 2 ;;
    --container) container="$2"; shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
[[ -f "$calls" ]] || { echo "找不到 $calls（用 --calls 指定）" >&2; exit 1 }

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
# docker logs 在主機上讀（唯讀），存成檔案交給容器；讀不到就只用 calls.jsonl
if ! docker logs "$container" > "$tmp/luanti.log" 2>&1; then
  echo "（讀不到容器 $container 的 log：死亡、上岸、停機時間會缺）" >&2
  : > "$tmp/luanti.log"
fi

mounts=(-v "$PWD/tools/playreport:/app:ro" -v "${calls:A}:/data/calls.jsonl:ro" -v "$tmp/luanti.log:/data/luanti.log:ro")
extra=()
if [[ -n "$out" ]]; then
  mkdir -p "${out:A:h}"
  mounts+=(-v "${out:A:h}:/out")
  extra+=(--out "/out/${out:t}")
fi
if [[ -n "$cmp" ]]; then
  [[ -f "$cmp" ]] || { echo "找不到 $cmp" >&2; exit 1 }
  mounts+=(-v "${cmp:A}:/data/compare.json:ro")
  extra+=(--compare /data/compare.json)
fi

docker run --rm "${mounts[@]}" -e PYTHONDONTWRITEBYTECODE=1 -e HOST_TZ_OFFSET="$(date +%z)" \
  python:3.12-alpine python -I /app/playreport.py --calls /data/calls.jsonl --log /data/luanti.log \
  "${extra[@]}" "${args[@]}" || exit 1
[[ -n "$out" ]] && echo "報告：$out　資料檔：${out%.md}.json"
