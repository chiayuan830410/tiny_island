-- 把 mod 載一次（不開遊戲），印出每個 node 實際的貼圖與形狀（JSON），給 sheet.py 畫總覽圖。
-- 總覽圖照真正註冊的定義畫，不另外抄一份表（抄的會跟程式對不上）。
-- 載哪些 mod 跟 puretest 同一串（tools/puretest/run.lua 的 LOAD）；假 core 共用 fakecore.lua
local run = io.open("/tools/puretest/run.lua"):read("*a")
local mods = {}
for name in run:match("\nLOAD = (%b{})"):gmatch('"([%w_]+)"') do
	mods[#mods + 1] = name
end
dofile("/tools/puretest/fakecore.lua").load("/game/mods/", mods, {
	get_perlin = function() return { get_2d = function() return 0 end } end,
})
local out = {}
for name, def in pairs(core.registered_nodes) do
	out[#out + 1] = {
		name = name, description = def.description or "", drawtype = def.drawtype or "normal",
		tiles = def.tiles or {}, node_box = def.node_box or false, groups = def.groups or {},
		state = def._state_zh or "",
	}
end
table.sort(out, function(a, b) return a.name < b.name end)
print(core.write_json(out))
