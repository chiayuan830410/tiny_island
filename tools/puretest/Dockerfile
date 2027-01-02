# 不開遊戲就能跑的規則測試（tools/puretest.sh）：只要一個 LuaJIT。
# 向量等引擎內建的純 Lua 函式庫直接從 Luanti 的映像檔拿，版本才會一致。
FROM ghcr.io/luanti-org/luanti:5.18.1 AS engine
FROM alpine:3.20
RUN apk add --no-cache luajit
COPY --from=engine /usr/local/share/luanti/builtin/common/vector.lua /usr/local/share/luanti/builtin/common/misc_helpers.lua /builtin/
WORKDIR /game
ENTRYPOINT ["luajit", "/tools/puretest/run.lua"]
# 放最後：前面的層照舊吃 cache。重 build 後舊的 image 變成 dangling，make prune-images 靠這個 label 找到它
LABEL tiny-island=1
