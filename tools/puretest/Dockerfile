# 不開遊戲就能跑的規則測試（tools/puretest.sh）：只要一個 LuaJIT。
# 向量等引擎內建的純 Lua 函式庫直接從 Luanti 的映像檔拿，版本才會一致。
FROM ghcr.io/luanti-org/luanti:latest AS engine
FROM alpine:3.20
RUN apk add --no-cache luajit
COPY --from=engine /usr/local/share/luanti/builtin/common/vector.lua /usr/local/share/luanti/builtin/common/misc_helpers.lua /builtin/
WORKDIR /game
ENTRYPOINT ["luajit", "/tools/puretest/run.lua"]
