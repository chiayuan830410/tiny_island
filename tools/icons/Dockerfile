# 物品縮圖產生器（tools/icons.sh）：Python＋Pillow 畫像素圖，Noto CJK 給總覽圖標中文名。
FROM python:3.12-alpine
RUN apk add --no-cache font-noto-cjk && pip install --no-cache-dir pillow==11.1.0
WORKDIR /work
# 放最後：前面的層照舊吃 cache。重 build 後舊的 image 變成 dangling，make prune-images 靠這個 label 找到它
LABEL tiny-island=1
