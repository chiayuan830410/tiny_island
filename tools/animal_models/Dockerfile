# 動物模型產生器（tools/animal_models.sh）：Python＋numpy（算頂點、畫總覽圖）＋Pillow（存 PNG）。
# 中文字型只給總覽圖上的標籤用。
FROM alpine:3.20
RUN apk add --no-cache python3 py3-numpy py3-pillow font-noto-cjk
ENV PYTHONDONTWRITEBYTECODE=1
ENTRYPOINT ["python3", "/tools/animal_models/build.py"]
