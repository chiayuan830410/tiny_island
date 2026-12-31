-- 貨箱（SPEC §8.3）：上岸時一船一個，船上帶來的東西都裝在裡面。
-- 搬不動、挖不掉、沒有鎖：誰走到旁邊都拿得到、放得進去。
-- 內容存在節點的 meta（跟著世界存檔）；一樣一筆，照裝進去的順序。

island_crate = {}

local NODE = "island_items:crate"
island_crate.NODE = NODE

core.register_node(NODE, {
	description = "貨箱",
	tiles = { "island_crate.png" },
	groups = { crate = 1 }, -- 沒有任何可挖的群組：徒手、工具都挖不掉
	diggable = false,
	on_blast = function() end,
	-- 觀察者對箱子按右鍵：列出裡面的東西（只是看，拿不走）
	on_rightclick = function(pos, _, clicker)
		if not (clicker and clicker:is_player()) then
			return
		end
		local rows = {}
		for _, it in ipairs(core.deserialize(core.get_meta(pos):get_string("items")) or {}) do
			rows[#rows + 1] = core.formspec_escape((core.registered_items[it.name] or {}).description or it.name)
				.. "," .. it.count
		end
		core.show_formspec(clicker:get_player_name(), "island_crate:view",
			"formspec_version[6]size[7,8]label[0.4,0.5;貨箱裡的東西（" .. #rows .. " 種）]"
			.. "tablecolumns[text;text,align=right]"
			.. "table[0.4,0.9;6.2,6.7;items;" .. (#rows > 0 and table.concat(rows, ",") or "（空的）,") .. ";0]")
	end,
})

local function load(pos)
	return core.deserialize(core.get_meta(pos):get_string("items")) or {}
end

local function save(pos, items)
	local meta = core.get_meta(pos)
	meta:set_string("items", core.serialize(items))
	-- 觀察者把準星對著箱子看得到內容（角色看不到這行，他們走近才知道，SPEC §4.2）
	local parts = {}
	for i, it in ipairs(items) do
		parts[i] = (core.registered_items[it.name] or {}).description .. "×" .. it.count
	end
	meta:set_string("infotext", "貨箱：" .. (#parts > 0 and table.concat(parts, "、") or "空的"))
end

function island_crate.is_crate(pos)
	return core.get_node(pos).name == NODE
end

-- 在 pos 放一個貨箱，裝進 items（{ {name=, count=}, ... }）
function island_crate.place(pos, items)
	core.set_node(pos, { name = NODE })
	save(pos, items)
end

-- 裡面有什麼：{ {name=, count=}, ... }
function island_crate.contents(pos)
	return load(pos)
end

-- 拿出最多 n 個；回傳實際拿到幾個
function island_crate.take(pos, name, n)
	local items = load(pos)
	for i, it in ipairs(items) do
		if it.name == name then
			local got = math.min(n, it.count)
			it.count = it.count - got
			if it.count <= 0 then
				table.remove(items, i)
			end
			save(pos, items)
			return got
		end
	end
	return 0
end

function island_crate.put(pos, name, n)
	local items = load(pos)
	for _, it in ipairs(items) do
		if it.name == name then
			it.count = it.count + n
			save(pos, items)
			return
		end
	end
	items[#items + 1] = { name = name, count = n }
	save(pos, items)
end

-- r 公尺內最近的貨箱；可以給 want(pos) 只挑符合條件的
function island_crate.near(pos, r, want)
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area(
		vector.offset(pos, -r, -8, -r), vector.offset(pos, r, 8, r), { NODE })) do
		local d = vector.distance(pos, p)
		if (not bd or d < bd) and (not want or want(p)) then
			best, bd = p, d
		end
	end
	return best, bd
end
