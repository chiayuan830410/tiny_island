-- 貨箱（SPEC §8.3）：上岸時一船一個，船上帶來的東西都裝在裡面。
-- 搬不動、挖不掉、沒有鎖：誰走到旁邊都拿得到、放得進去。
-- 內容存在節點的 meta（跟著世界存檔）；照裝進去的順序。一筆＝{ name, count, used }：
-- 沒用過的同種疊成一筆，用過的工具一件一筆、記著用掉多少（island_items/wear.lua）。
--
-- 自己做的箱、籃、袋、架、櫃、曬架（island_nodes/furnishing.lua）走同一套：
-- 凡是 crate 群組的方塊都放得進、拿得出東西，規則只認這個群組和方塊上的 _store 資料，不比名字。
--   _store.kg   最多放多重（公斤）；沒寫＝不限（開局的貨箱）
--   _store.on   東西是擺在「上面」（架子）不是「裡面」
--   _store.dry  擺著會曬乾（曬架）：一筆多記一個 day＝哪一天放上去的，放滿天數就換成曬好的那一樣

island_crate = {}

local NODE = "island_items:crate"
island_crate.NODE = NODE

core.register_node(NODE, {
	description = "貨箱",
	tiles = { "island_crate.png" },
	groups = { crate = 1 }, -- 沒有任何可挖的群組：徒手、工具都挖不掉
	diggable = false,
	on_blast = function() end,
})

local function def_at(pos)
	return core.registered_nodes[core.get_node(pos).name]
end

-- 這一格放得了東西嗎（開局的貨箱、自己做的箱籃架櫃都算）
function island_crate.is_crate(pos)
	local def = def_at(pos)
	return def ~= nil and def.groups ~= nil and (def.groups.crate or 0) > 0
end

-- 是不是開局那一種貨箱（遠遠看得到、「我們的貨箱」指的是它）
function island_crate.is_ship(pos)
	return core.get_node(pos).name == NODE
end

-- 叫什麼、東西是在它「裡」還是「上」（回報與快照用）
function island_crate.zh(pos)
	local def = def_at(pos)
	return def and def.description or "貨箱"
end
function island_crate.inside_zh(pos)
	local def = def_at(pos)
	return (def and def._store and def._store.on) and "上" or "裡"
end

local save

-- 曬架：放上去的日子到今天之間，有幾個算數的日子（當天雨量不到門檻，或架子頭上有遮蔽——
-- 有沒有遮蔽以結算當下為準，跟牆的耐雨同一個近似，SPEC §4.5）。天氣可重算，所以有人看、有人拿的時候才補算
local function dry_days(pos, from, to)
	if not island_weather then
		return to - from
	end
	local covered = island_weather.sheltered(pos)
	local n = 0
	for d = from, to - 1 do
		if covered or island_weather.day_info(d).rain < island_items.DRY_CFG.rain_mm then
			n = n + 1
		end
	end
	return n
end

local function load(pos)
	local items = core.deserialize(core.get_meta(pos):get_string("items")) or {}
	local def = def_at(pos)
	if def and def._store and def._store.dry then
		local today, changed = island_clock.day(), false
		for _, it in ipairs(items) do
			local rule = it.day and island_items.DRY[it.name]
			if rule and dry_days(pos, it.day, today) >= rule.days then
				it.name, it.day, changed = rule.to, nil, true
			end
		end
		if changed then
			save(pos, items)
		end
	end
	return items
end

function save(pos, items)
	local meta = core.get_meta(pos)
	meta:set_string("items", core.serialize(items))
	-- 觀察者把準星對著箱子看得到內容（角色看不到這行，他們走近才知道，SPEC §4.2）
	local parts = island_items.list_zh(items, true)
	meta:set_string("infotext", island_crate.zh(pos) .. "：" .. (#parts > 0 and table.concat(parts, "、") or "空的"))
end

-- 觀察者對放東西的方塊按右鍵：列出裡面的東西（只是看，拿不走）。每一種 crate 群組的方塊都一樣
local stores = {} -- 先收集名字再改定義：邊走訪註冊表邊改它不保險
for name, def in pairs(core.registered_nodes) do
	if def.groups and (def.groups.crate or 0) > 0 then
		stores[#stores + 1] = name
	end
end
for _, name in ipairs(stores) do
	core.override_item(name, {
		on_rightclick = function(pos, _, clicker)
			if not (clicker and clicker:is_player()) then
				return
			end
			local rows = {}
			for _, it in ipairs(load(pos)) do
				rows[#rows + 1] = core.formspec_escape(island_items.label(it.name, it.used)) .. "," .. it.count
			end
			core.show_formspec(clicker:get_player_name(), "island_crate:view",
				"formspec_version[6]size[7,8]label[0.4,0.5;" .. island_crate.zh(pos) .. island_crate.inside_zh(pos)
				.. "的東西（" .. #rows .. " 種）]"
				.. "tablecolumns[text;text,align=right]"
				.. "table[0.4,0.9;6.2,6.7;items;" .. (#rows > 0 and table.concat(rows, ",") or "（空的）,") .. ";0]")
		end,
	})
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

-- 還放得下多重（公斤）；nil＝不限
function island_crate.room_kg(pos)
	local def = def_at(pos)
	local cap = def and def._store and def._store.kg
	if not cap then
		return nil
	end
	local used = 0
	for _, it in ipairs(load(pos)) do
		used = used + island_items.kg(it.name) * it.count
	end
	return math.max(0, cap - used)
end

-- 這樣東西還放得下幾個（不限＝math.huge）
function island_crate.fits(pos, name)
	local room = island_crate.room_kg(pos)
	if not room then
		return math.huge
	end
	return math.floor(room / island_items.kg(name) + 1e-9)
end

-- 放進去。used＝那一件用掉多少（用過的工具一件一筆，不跟別的疊）。放不放得下由呼叫的人先問 fits
function island_crate.put(pos, name, n, used)
	local items = load(pos)
	-- 曬架上會曬乾的東西記著哪一天放上去的；不同天放的不疊在一起（各算各的天數）
	local def = def_at(pos)
	local day = def and def._store and def._store.dry and island_items.DRY[name] and island_clock.day() or nil
	if (used or 0) <= 0 then
		for _, it in ipairs(items) do
			if it.name == name and (it.used or 0) <= 0 and it.day == day then
				it.count = it.count + n
				save(pos, items)
				return
			end
		end
		used = nil
	end
	items[#items + 1] = { name = name, count = n, used = used, day = day }
	save(pos, items)
end

-- 裡面的東西全部倒在地上（拆掉架子、櫃子的時候）
function island_crate.spill(pos)
	for _, it in ipairs(load(pos)) do
		island_items.drop(pos, it.name, it.count, it.used)
	end
	save(pos, {})
end

-- r 公尺內放得了東西的方塊，由近到遠；可以給 want(pos) 只挑符合條件的
function island_crate.all_near(pos, r, want)
	local list = {}
	for _, p in ipairs(core.find_nodes_in_area(
		vector.offset(pos, -r, -8, -r), vector.offset(pos, r, 8, r), { "group:crate" })) do
		if not want or want(p) then
			list[#list + 1] = p
		end
	end
	table.sort(list, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	return list
end

-- r 公尺內最近的那一個（貨箱、木箱、竹籃…都算）；可以給 want(pos) 只挑符合條件的
function island_crate.near(pos, r, want)
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area(
		vector.offset(pos, -r, -8, -r), vector.offset(pos, r, 8, r), { "group:crate" })) do
		local d = vector.distance(pos, p)
		if (not bd or d < bd) and (not want or want(p)) then
			best, bd = p, d
		end
	end
	return best, bd
end
