-- 把 mod 載一次（不開遊戲），印出每個 node 實際的貼圖與形狀（JSON），給 sheet.py 畫總覽圖。
-- 總覽圖照真正註冊的定義畫，不另外抄一份表（抄的會跟程式對不上）。
dofile("/tools/puretest/load.lua")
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
