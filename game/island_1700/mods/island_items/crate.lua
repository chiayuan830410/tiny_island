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
	_store_zh = "貨箱", -- 裝得了東西的方塊都有這一欄（貨箱、牛車）：回報裡怎麼叫它
	diggable = false,
	on_blast = function() end,
	-- 觀察者對箱子按右鍵：列出裡面的東西（只是看，拿不走）
	on_rightclick = function(pos, _, clicker)
		island_crate.show(pos, clicker)
	end,
})

-- 這一格是什麼裝東西的方塊（「貨箱」「牛車」）；不是＝nil。看方塊資料，不比名字
function island_crate.zh(pos)
	local def = core.registered_nodes[core.get_node(pos).name]
	return def and def._store_zh
end

-- 觀察者看裡面的東西（貨箱、牛車共用）
function island_crate.show(pos, clicker)
	if not (clicker and clicker:is_player()) then
		return
	end
	local rows = {}
	for _, it in ipairs(core.deserialize(core.get_meta(pos):get_string("items")) or {}) do
		rows[#rows + 1] = core.formspec_escape(island_items.label(it.name, it.used)) .. "," .. it.count
	end
	core.show_formspec(clicker:get_player_name(), "island_crate:view",
		"formspec_version[6]size[7,8]label[0.4,0.5;" .. (island_crate.zh(pos) or "貨箱") .. "裡的東西（" .. #rows .. " 種）]"
		.. "tablecolumns[text;text,align=right]"
		.. "table[0.4,0.9;6.2,6.7;items;" .. (#rows > 0 and table.concat(rows, ",") or "（空的）,") .. ";0]")
end

local function load(pos)
	return core.deserialize(core.get_meta(pos):get_string("items")) or {}
end

local function save(pos, items)
	local meta = core.get_meta(pos)
	meta:set_string("items", core.serialize(items))
	-- 觀察者把準星對著箱子看得到內容（角色看不到這行，他們走近才知道，SPEC §4.2）
	local parts = island_items.list_zh(items, true)
	meta:set_string("infotext", (island_crate.zh(pos) or "貨箱") .. "：" .. (#parts > 0 and table.concat(parts, "、") or "空的"))
end

function island_crate.is_crate(pos)
	return core.get_node(pos).name == NODE
end

-- 這一格裝不裝得了東西（貨箱或牛車）：拿、放走同一套
function island_crate.is_store(pos)
	return island_crate.zh(pos) ~= nil
end

-- 裡面的東西共幾公斤
function island_crate.kg(pos)
	local kg = 0
	for _, it in ipairs(load(pos)) do
		kg = kg + island_items.kg(it.name) * it.count
	end
	return kg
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

-- 拿出最多 n 個（同一種有好幾筆就照順序拿）；回傳拿到的每一批 { {count=, used=}, ... }
function island_crate.take(pos, name, n)
	local items, out = load(pos), {}
	local i = 1
	while items[i] and n > 0 do
		local it = items[i]
		if it.name == name then
			local got = math.min(n, it.count)
			out[#out + 1] = { count = got, used = it.used }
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

-- 放進去。used＝那一件用掉多少（用過的工具一件一筆，不跟別的疊）
function island_crate.put(pos, name, n, used)
	local items = load(pos)
	if (used or 0) <= 0 then
		for _, it in ipairs(items) do
			if it.name == name and (it.used or 0) <= 0 then
				it.count = it.count + n
				save(pos, items)
				return
			end
		end
		used = nil
	end
	items[#items + 1] = { name = name, count = n, used = used }
	save(pos, items)
end

-- r 公尺內最近的貨箱；可以給 want(pos) 只挑符合條件的。node＝找哪一種方塊（沒寫＝貨箱；牛車用 island_cart.near）
function island_crate.near(pos, r, want, node)
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area(
		vector.offset(pos, -r, -8, -r), vector.offset(pos, r, 8, r), { node or NODE })) do
		local d = vector.distance(pos, p)
		if (not bd or d < bd) and (not want or want(p)) then
			best, bd = p, d
		end
	end
	return best, bd
end
