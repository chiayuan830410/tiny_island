# 貼圖產生器（tools/textures.sh）：Python＋Pillow 畫 16×16 貼圖與總覽圖；
# LuaJIT＋引擎的純 Lua 函式庫用來把 mod 載一次、讀出每個 node 實際用的貼圖（總覽圖照真的定義畫）。
FROM ghcr.io/luanti-org/luanti:latest AS engine
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends fonts-noto-cjk luajit && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir pillow==11.0.0
COPY --from=engine /usr/local/share/luanti/builtin/common/vector.lua /usr/local/share/luanti/builtin/common/misc_helpers.lua /builtin/
WORKDIR /work
# 放最後：前面的層照舊吃 cache。重 build 後舊的 image 變成 dangling，make prune-images 靠這個 label 找到它
LABEL tiny-island=1
