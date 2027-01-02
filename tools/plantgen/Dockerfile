# 植物貼圖與樹種總覽圖的產生器（tools/plantgen.sh）：Python＋Pillow 畫圖；
# LuaJIT 用來讀遊戲自己的樹形資料（island_nodes/plants.lua），總覽圖畫的才是遊戲裡真的那一份；
# 中文字型只給總覽圖上的標籤用。
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends luajit fonts-wqy-microhei \
	&& rm -rf /var/lib/apt/lists/* && pip install --no-cache-dir pillow==10.4.0
WORKDIR /work
ENTRYPOINT ["python", "/work/tools/plantgen/plantgen.py"]
# 放最後：前面的層照舊吃 cache。重 build 後舊的 image 變成 dangling，make prune-images 靠這個 label 找到它
LABEL tiny-island=1
