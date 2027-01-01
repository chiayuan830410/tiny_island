#!/bin/sh
# 容器裡跑：開虛擬螢幕與客戶端；worldmod 每擺好一個場景就寫 ready 檔，這裡拍一張、回 ack，直到 done。
WAIT_S=${WAIT_S:-420}   # 最多等幾秒（軟體繪圖開機慢）
Xvfb :9 -screen 0 1600x900x24 >/dev/null 2>&1 &
export DISPLAY=:9 LIBGL_ALWAYS_SOFTWARE=1
sleep 2
luanti --go --gameid island_1700 --world /v/world --config /v/client.conf --name viewer > /v/client.log 2>&1 &
t=0
while [ $t -lt $WAIT_S ]; do
  sleep 1; t=$((t + 1))
  [ -f /v/world/modelshot_done ] && break
  for f in /v/world/modelshot_ready_*; do
    [ -f "$f" ] || continue
    tag=${f#/v/world/modelshot_ready_}
    import -window root "/out/ingame_$tag.png" && echo "拍了 ingame_$tag.png"
    mv "$f" "/v/world/modelshot_ack_$tag"
  done
done
pkill luanti; sleep 1
[ -f /v/world/modelshot_done ] || { echo "沒有拍完（看 client.log）"; exit 1; }
