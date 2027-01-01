-- 列出每一樣拿得起來的東西（island_items.carriable）和它現在用的縮圖，印成 JSON 給 icons.py 拼總覽圖。
-- 在 tiny-island-puretest 容器裡跑（不開遊戲）：假 core 共用 fakecore.lua，載哪些 mod 跟 puretest 同一串（run.lua 的 LOAD）。
local run = io.open("/tools/puretest/run.lua"):read("*a")
local mods = {}
for name in run:match("\nLOAD = (%b{})"):gmatch('"([%w_]+)"') do
	mods[#mods + 1] = name
end
dofile("/tools/puretest/fakecore.lua").load("/game/mods/", mods, {
	get_perlin = function() return { get_2d = function() return 0 end } end,
})
island_items.wire_icons() -- 遊戲裡是全部載完後自動跑
local rows = {}
for _, name in ipairs(island_items.carriable()) do
	local def = core.registered_items[name] or core.registered_nodes[name]
	-- 還在借圖的（island_items.ICON_PENDING）：借的那張照樣列出來，總覽圖上標紅字
	rows[#rows + 1] = { name = name, desc = def.description, image = def.inventory_image or "",
		pending = island_items.ICON_PENDING[name] or false }
end
print(core.write_json(rows))
