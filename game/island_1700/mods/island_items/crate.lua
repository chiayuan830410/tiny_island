-- 貨箱（SPEC §8.3）：上岸時一船一個，船上帶來的東西都裝在裡面。
-- 搬不動、挖不掉、沒有鎖：誰走到旁邊都拿得到、放得進去。
-- 內容存在節點的 meta（跟著世界存檔）；照裝進去的順序。一筆＝{ name, count, used }：
-- 沒用過的同種疊成一筆，用過的工具一件一筆、記著用掉多少（island_items/wear.lua）。

island_crate = {}

local NODE = "island_items:crate"
island_crate.NODE = NODE

core.register_node(NODE, {
	description = "貨箱",
	tiles = { "island_crate.png" },
	groups = { crate = 1 }, -- 沒有任何可挖的群組：徒手、工具都挖不掉
	_fuel = "crate", -- 木箱會燒（SPEC §3.5.4）；燒掉時裡面燒不掉的東西留在原地
	diggable = false,
	on_blast = function() end,
	-- 觀察者對箱子按右鍵：列出裡面的東西（只是看，拿不走）
	on_rightclick = function(pos, _, clicker)
		if not (clicker and clicker:is_player()) then
			return
		end
		local rows = {}
		for _, it in ipairs(core.deserialize(core.get_meta(pos):get_string("items")) or {}) do
			rows[#rows + 1] = core.formspec_escape(island_items.label(it.name, it.used, it.hw)) .. "," .. it.count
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
	local parts = island_items.list_zh(items, true)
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

-- 拿出最多 n 個（同一種有好幾筆就照順序拿）；回傳拿到的每一批 { {count=, used=, hw=}, ... }
function island_crate.take(pos, name, n)
	local items, out = load(pos), {}
	local i = 1
	while items[i] and n > 0 do
		local it = items[i]
		if it.name == name then
			local got = math.min(n, it.count)
			out[#out + 1] = { count = got, used = it.used, hw = it.hw }
			it.count = it.count - got
			n = n - got
		end
		if it.count <= 0 then
			table.remove(items, i)
		else
			i = i + 1
		end
	end
	if #out > 0 then
		save(pos, items)
	end
	return out
end

-- 裡面某一種東西總共有幾個
function island_crate.count(pos, name)
	local n = 0
	for _, it in ipairs(load(pos)) do
		if it.name == name then
			n = n + it.count
		end
	end
	return n
end

-- 放進去。used＝那一件用掉多少、hw＝柄用掉幾成（用過的工具一件一筆，不跟別的疊）
function island_crate.put(pos, name, n, used, hw)
	local items = load(pos)
	if island_items.fresh(used, hw) then
		for _, it in ipairs(items) do
			if it.name == name and island_items.fresh(it.used, it.hw) then
				it.count = it.count + n
				save(pos, items)
				return
			end
		end
		used, hw = nil, nil
	end
	items[#items + 1] = { name = name, count = n, used = used, hw = hw }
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
