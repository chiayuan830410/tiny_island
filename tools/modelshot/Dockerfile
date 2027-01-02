# 遊戲內實拍（tools/modelshot.sh）：在容器裡開一個真的 Luanti 客戶端（軟體繪圖、虛擬螢幕）拍照。
# 伺服器的映像檔沒有客戶端，所以另外用 Alpine edge 套件庫裡的 luanti（版本要跟伺服器同一個小版）。
FROM alpine:edge
RUN apk add --no-cache luanti xvfb mesa-dri-gallium mesa-gl imagemagick font-noto-cjk
# 放最後：前面的層照舊吃 cache。重 build 後舊的 image 變成 dangling，make prune-images 靠這個 label 找到它
LABEL tiny-island=1
