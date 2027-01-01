-- 列出每一樣拿得起來的東西（island_items.carriable）和它現在用的縮圖，印成 JSON 給 icons.py 拼總覽圖。
-- 在 tiny-island-puretest 容器裡跑（不開遊戲），跟純計算測試用同一個假 core。
dofile("/tools/puretest/fakecore.lua")
local rows = {}
for _, name in ipairs(island_items.carriable()) do
	local def = core.registered_items[name] or core.registered_nodes[name]
	rows[#rows + 1] = { name = name, desc = def.description, image = def.inventory_image }
end
print(core.write_json(rows))
