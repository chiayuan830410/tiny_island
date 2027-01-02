#!/bin/zsh
# 大腦服務的自動測試（零 token：claude 換成假的指令）＋一局報告工具（tools/playreport）的純邏輯測試。
# 在容器裡跑，不動主機。
cd "$(dirname "$0")/.."
docker run --rm -v "$PWD/brain":/brain:ro -v "$PWD/tools/playreport":/playreport:ro -e PYTHONDONTWRITEBYTECODE=1 \
  python:3.12-alpine sh -c 'python /brain/test_server.py && python /brain/test_gloss.py && python /playreport/test_playreport.py'
