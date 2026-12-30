#!/bin/bash
# 主機側橋：容器裡的模擬把請求寫進 bridge/requests/，這支腳本用這台機器
# 已登入的 claude CLI（訂閱額度）執行，把結果寫回 bridge/responses/。
# 為什麼要有它：訂閱憑證存在 macOS Keychain，容器拿不到（SPEC §12 D22 註記）。
# 主機上不安裝任何東西：只用 bash、python3、已存在的 claude。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/bridge"
SCHEMA_FILE="$ROOT/tools/action_schema.json"
EMPTY_DIR="/tmp/island-empty"
mkdir -p "$DIR/requests" "$DIR/responses" "$DIR/work" "$EMPTY_DIR"
echo "claude 橋啟動：監看 $DIR/requests（Ctrl-C 結束）"

now_ms() { python3 -c 'import time;print(int(time.time()*1000))'; }

while true; do
  for f in "$DIR"/requests/*.json; do
    [ -e "$f" ] || continue
    id="$(basename "$f" .json)"
    wf="$DIR/work/$id.json"
    mv "$f" "$wf" 2>/dev/null || continue
    sysf="$DIR/work/$id.system.txt"
    inpf="$DIR/work/$id.input.txt"
    model="$(python3 - "$wf" "$sysf" "$inpf" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
open(sys.argv[2], "w").write(d["system"])
open(sys.argv[3], "w").write(d["input"])
print(d["model"])
PY
)"
    t0="$(now_ms)"
    set +e
    out="$(cd "$EMPTY_DIR" && env -u ANTHROPIC_API_KEY \
      CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 \
      CLAUDE_CODE_DISABLE_CLAUDE_MDS=1 \
      claude -p \
        --model "$model" \
        --system-prompt-file "$sysf" \
        --tools "" --disallowedTools "mcp__*" --strict-mcp-config \
        --setting-sources "" --disable-slash-commands \
        --no-session-persistence \
        --output-format json --json-schema "$(cat "$SCHEMA_FILE")" \
        < "$inpf" 2>"$DIR/work/$id.err")"
    rc=$?
    set -e 2>/dev/null || true
    t1="$(now_ms)"
    OUT_TEXT="$out" RC="$rc" T0="$t0" T1="$t1" ERRF="$DIR/work/$id.err" \
      python3 - "$DIR/work/$id.resp.tmp" <<'PY'
import json, os, sys
resp = {
    "duration_ms": int(os.environ["T1"]) - int(os.environ["T0"]),
    "exit_code": int(os.environ["RC"]),
    "claude_output": os.environ["OUT_TEXT"],
}
if int(os.environ["RC"]) != 0:
    err = open(os.environ["ERRF"]).read()[-2000:]
    resp["bridge_error"] = f"claude 離開碼 {os.environ['RC']}: {err}"
json.dump(resp, open(sys.argv[1], "w"), ensure_ascii=False)
PY
    mv "$DIR/work/$id.resp.tmp" "$DIR/responses/$id.json"
    rm -f "$wf" "$sysf" "$inpf" "$DIR/work/$id.err"
    echo "[$(date +%H:%M:%S)] $id → $( [ "$rc" = 0 ] && echo ok || echo "錯誤($rc)" ) $((t1 - t0))ms"
  done
  sleep 0.2
done
