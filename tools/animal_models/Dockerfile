# 動物模型產生器（tools/animal_models.sh）：Python＋numpy（算頂點、畫總覽圖）＋Pillow（存 PNG）。
# 中文字型只給總覽圖上的標籤用。
FROM alpine:3.20
RUN apk add --no-cache python3 py3-numpy py3-pillow font-noto-cjk
ENV PYTHONDONTWRITEBYTECODE=1
ENTRYPOINT ["python3", "/tools/animal_models/build.py"]
# 放最後：前面的層照舊吃 cache。重 build 後舊的 image 變成 dangling，make prune-images 靠這個 label 找到它
LABEL tiny-island=1
