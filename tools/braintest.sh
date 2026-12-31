#!/bin/zsh
# 大腦服務的自動測試（零 token：claude 換成假的指令）。在容器裡跑，不動主機。
cd "$(dirname "$0")/.."
docker run --rm -v "$PWD/brain":/brain:ro -e PYTHONDONTWRITEBYTECODE=1 python:3.12-alpine python /brain/test_server.py
