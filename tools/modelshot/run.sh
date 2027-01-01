#!/bin/sh
# 容器裡跑：開虛擬螢幕與客戶端；worldmod 每擺好一個場景就寫 ready 檔，這裡拍一張、回 ack，直到 done。
WAIT_S=${WAIT_S:-900}   # 最多等幾秒（軟體繪圖開機慢；每個場景要拍不動的加四個動畫時刻）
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

# 每種動物的幾格合成一張（frames.png）：一排一個模型，左邊名字，右邊動畫停在四個時刻的樣子（側面＋斜角）。
# 一個模型在畫面上的位置只看它在場景裡第幾排第幾欄（鏡頭距離跟著場景大小，所以換場景位置不變）
CELL_W=400; CELL_H=215; ROW_Y0=165; ROW_Y1=385   # 一格多大、兩排各從哪裡切（像素，畫面 1600x900）
FONT=/usr/share/fonts/noto/NotoSansCJK-Regular.ttc
if [ -f /v/world/modelshot_manifest.txt ]; then
  mkdir -p /tmp/fr
  sort -u /v/world/modelshot_manifest.txt | while read scene row col model; do
    y=$ROW_Y0; [ "$row" = 1 ] && y=$ROW_Y1
    set --
    for p in 1 2 3 4; do
      magick "/out/ingame_${scene}_p$p.png" -crop ${CELL_W}x${CELL_H}+$((col * CELL_W))+$y +repage -resize 60% "/tmp/fr/${model}_$p.png"
      set -- "$@" "/tmp/fr/${model}_$p.png"
    done
    magick -size 150x129 -gravity center -font $FONT -pointsize 18 label:"$model" "/tmp/fr/${model}_0.png"
    magick "/tmp/fr/${model}_0.png" "$@" +append "/tmp/fr/row_${scene}${row}${col}_$model.png"
  done
  montage -label "" /tmp/fr/row_*.png -tile 2x -geometry +6+4 -background white /out/frames.png && echo "合成了 frames.png"
fi
