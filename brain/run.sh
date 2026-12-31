#!/bin/zsh
# 啟動主機側大腦服務（包 claude -p，走 macOS Keychain 裡的訂閱憑證，所以不能進 Docker——SPEC §12）。
# 用法：brain/run.sh        啟動（已在跑就先停掉舊的）
#       brain/run.sh stop   停止
cd "$(dirname "$0")"
old=$(lsof -ti :17777)
if [ -n "$old" ]; then
  kill $old 2>/dev/null
  echo "停掉舊的 brain server (pid $old)"
fi
if [ "$1" = "stop" ]; then
  exit 0
fi
nohup python3 server.py > server.log 2>&1 &
sleep 1
if curl -sf http://127.0.0.1:17777/ > /dev/null; then
  echo "brain server 已啟動 :17777（log 在 brain/server.log）"
else
  echo "啟動失敗，看 brain/server.log"
  exit 1
fi
