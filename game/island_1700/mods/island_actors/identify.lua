-- 對象欄指的是什麼（SPEC §4.3「指名的對象在場、但不是這個動作作用的那一類」）。
-- 每個動作做不成的時候都用這一份判斷：對象欄提到的東西在不在場、在哪、是哪一類。
-- 類別來自資料（身上／地上／貨箱裡的物品、樹種表、灌叢表、動物表、作物表），
-- 名字只用來認「對象欄寫的是哪一個」，跟快照「看到」欄是同一份叫法。
-- 回報只講事實：它在哪、它不是這個動作作用的東西；不講該改做什麼（SPEC §0）。

local SEE_M = 20  -- 樹、灌叢、動物、水、火這麼近算在場（公尺；跟採集會自己走過去的距離一樣）
local ITEM_M = 16 -- 地上的東西、貨箱這麼近算在場（公尺；跟拿取會自己走過去的距離一樣）
local FIELD_M = 14 -- 田這麼近算在場（公尺；跟快照看田的距離一樣）

local FRESH_NAMES = { "溪水", "流水", "淡水", "溪" } -- 對象欄怎麼叫流水、大海（也是喝水、裝水「不算指名」的字）
local SEA_NAMES = { "海水", "大海", "海" }
local RANK = { held = 1, ground = 2, crate = 3 } -- 同一個名字對到好幾樣：身上的先，其次地上、貨箱，再來才是長在地上的

local function bare(itemname)
	return (island_actors.item_zh(itemname):gsub("（.*）", ""))
end

local function place_of(pos, p)
	local d = vector.distance(pos, p)
	if d < island_actors.NEAR_M then -- 跟快照的「就在旁邊」同一把尺（SPEC §4.2）
		return "旁邊"
	end
	return island_actors.dir_word(p.x - pos.x, p.z - pos.z) .. island_actors.dist_word(d)
end

local function at(pos, p)
	local w = place_of(pos, p)
	return w == "旁邊" and "就在旁邊" or ("在" .. w)
end

-- 對象欄裡提到了哪些在場的東西，照「對象欄裡先寫到的」排（同一處先寫到的取名字長的：
-- 「椰子樹」是樹不是椰子），同名的身上先、近的先。
-- 每一樣：{ kind, label, where, pron, item＝物品 id（物品才有）, fruit＝樹上現在結的果, fruit_where }
function island_actors.identify(st, text)
	text = text or ""
	local pos = st.obj and st.obj:get_pos() -- 沒有身體（還沒放回世界、不開遊戲的純計算測試）＝什麼都不在場
	local out = {}
	if text == "" or not pos then
		return out
	end
	local function add(names, t, p)
		local bp, bl
		for _, n in ipairs(names) do
			local i = n ~= "" and text:find(n, 1, true)
			if i and (not bp or i < bp or (i == bp and #n > bl)) then
				bp, bl = i, #n
			end
		end
		if bp then
			t.tp, t.tl, t.pos, t.d = bp, bl, p, p and vector.distance(pos, p) or 0
			t.pron = t.pron or "它"
			out[#out + 1] = t
		end
	end

	for _, it in ipairs(st.held) do
		add({ bare(it.name), island_actors.item_zh(it.name) },
			{ kind = "held", item = it.name, label = island_actors.item_zh(it.name), where = "在身上" })
	end
	for _, o in ipairs(core.get_objects_inside_radius(pos, ITEM_M)) do
		local le = o:get_luaentity()
		local iname = le and le.name == "__builtin:item" and le.itemstring ~= "" and island_items.parse_stack(le.itemstring)
		local op = iname and o:get_pos()
		if op then
			local w = place_of(pos, op)
			add({ bare(iname), island_actors.item_zh(iname) }, { kind = "ground", item = iname,
				label = island_actors.item_zh(iname), where = w == "旁邊" and "就在旁邊的地上" or ("在" .. w .. "的地上") }, op)
		end
	end
	local cpos = island_crate.near(pos, ITEM_M)
	if cpos then
		for _, it in ipairs(island_crate.contents(cpos)) do
			add({ bare(it.name), island_actors.item_zh(it.name) },
				{ kind = "crate", item = it.name, label = island_actors.item_zh(it.name), where = "在貨箱裡" }, cpos)
		end
	end
	local rx, rz, ref = island_actors.tree_ref(text) -- 樹的代號只看座標（「树#…」也認）
	for _, base in ipairs(island_actors.tree_bases_near(pos, SEE_M)) do
		local code = (rx == base.x and rz == base.z) and ref or ""
		if core.get_node(base).name == "island_nodes:bamboo" then
			add({ code, "竹子", "竹叢" }, { kind = "bamboo", label = "竹子", where = at(pos, base) }, base)
		else
			local sp = island_items.tree_species(base)
			local names = { code, sp and sp.zh or "" }
			if sp and sp.fruit then
				names[#names + 1] = bare(sp.fruit.item) -- 「椰子」指的也是椰子樹（摘過了也還是那棵樹）
			end
			local f = island_actors.fruit_of(base)
			if f then
				names[#names + 1] = bare(f.item)
			end
			local label = sp and sp.zh or "樹"
			local w = place_of(pos, base)
			add(names, { kind = "tree", label = label, where = at(pos, base), fruit = f and f.item,
				fruit_where = "結在" .. (w == "旁邊" and "旁邊" or w) .. "的" .. label .. "上" }, base)
		end
	end
	for _, b in ipairs(island_actors.named_bushes(pos, SEE_M)) do
		add({ b.zh, bare(b.sp.gives) }, { kind = "bush", label = b.zh, where = at(pos, b.pos) }, b.pos)
	end
	for _, o in ipairs(core.get_objects_inside_radius(pos, SEE_M)) do
		local le = o:get_luaentity()
		local sp = le and le._sp and island_animals and island_animals.SPECIES[le._sp]
		local op = sp and o:get_pos()
		if op then
			add({ sp.zh }, { kind = "animal", label = sp.zh, where = at(pos, op), pron = "牠" }, op)
		end
	end
	if island_farm then
		local near = {}
		local minp, maxp = vector.offset(pos, -FIELD_M, -4, -FIELD_M), vector.offset(pos, FIELD_M, 4, FIELD_M)
		for _, p in ipairs(core.find_nodes_in_area(minp, maxp, { "group:crop" })) do
			local crop = core.registered_nodes[core.get_node(p).name]._crop or "dead"
			if not near[crop] or vector.distance(pos, p) < vector.distance(pos, near[crop]) then
				near[crop] = p
			end
		end
		for crop, p in pairs(near) do
			local c = island_farm.CROPS[crop]
			add(c and { c.zh, "作物" } or { "作物" },
				{ kind = "crop", label = c and ("田裡的" .. c.zh) or "枯死的作物", where = at(pos, p) }, p)
		end
		local fields = core.find_nodes_in_area_under_air(minp, maxp, { "group:field" })
		if fields[1] then
			add({ "空田", "田" }, { kind = "field", label = "整好的空田", where = at(pos, fields[1]) }, fields[1])
		end
	end
	local fw = island_actors.water_near(pos, SEE_M, island_actors.FRESH)
	if fw then
		add(FRESH_NAMES, { kind = "water", label = "流水", where = at(pos, fw) }, fw)
	end
	local sw = island_actors.water_near(pos, SEE_M, island_actors.SEAW)
	if sw then
		add(SEA_NAMES, { kind = "sea", label = "大海", where = at(pos, sw) }, sw)
	end
	local fire = core.find_node_near(pos, SEE_M, { "group:fire" }) -- 營火、灶裡的火
	if fire then
		-- 不收單一個「火」字：「火石」裡也有
		add({ "火堆", "營火" }, { kind = "fire", label = "火堆", where = at(pos, fire) }, fire)
	end

	table.sort(out, function(a, b)
		if a.tp ~= b.tp then
			return a.tp < b.tp
		end
		if a.tl ~= b.tl then
			return a.tl > b.tl
		end
		local ra, rb = RANK[a.kind] or 4, RANK[b.kind] or 4
		if ra ~= rb then
			return ra < rb
		end
		return a.d < b.d
	end)
	return out
end

-- ------------------------------------------------------------------
-- 每個動作作用在哪一類東西（SPEC §4.3 的對照表；改這裡要一起改 SPEC）
--   on＝它作用的那一類（回報裡「可是它不是……」的那一段）
--   none＝沒做成的結果
--   fits(t)＝這樣東西是不是這個動作用得上的：
--     回傳物品 id＝用得上、要在身上（不在身上就講它在哪）；回傳 true＝用得上（在場就好）；
--     回傳 "ctx"＝對象欄順帶講到的場所（裝水的溪、下種的田、煮飯的火），不算對象本身
--   empty＝用得上的東西在場、可是這個動作照樣沒有結果時，講它現在的樣子（只有採集）
--   skip＝這幾類不拿來講（拿取：身上已經有的，照原本的回報；砍樹：物品）
--   also＝講完之後，原本那句回報也照講
--   absent＝對象欄寫了、可是在場的東西一樣也對不上時的回報（SPEC §4.3 表「不在場、認不出時」）：
--     %s＝對象欄裡認得的名字，一個也認不出＝他寫的字加「」；unknown＝一個也認不出時改用這一句（放構件）
--   plain＝不算指名的字（順帶講到的場所、工具、這個動作的統稱；表「不算指名」）：只有這些字＝當成沒寫；
--     plain_items＝物品的名字也不算指名（砍樹）
-- ------------------------------------------------------------------
local function item_of(t)
	return (t.kind == "held" or t.kind == "ground" or t.kind == "crate") and t.item or nil
end
local function is_food(itemname)
	for _, f in ipairs(island_items.FOOD) do
		if f.name == itemname then
			return true
		end
	end
	return false
end
local function one_of(list, itemname)
	for _, n in ipairs(list) do
		if n == itemname then
			return itemname
		end
	end
end
local function is_seed(itemname)
	for _, c in pairs(island_farm and island_farm.CROPS or {}) do
		if c.seed == itemname then
			return true
		end
	end
	return false
end
local function is_fuel(itemname)
	for _, f in ipairs(island_items.FUEL) do
		if f.name == itemname then
			return true
		end
	end
	return false
end
-- 裝水的容器（空的、裝著水的都是那個容器）
local function is_container(itemname)
	if island_items.WATER_ITEM[itemname] then
		return true
	end
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if c.empty == itemname then
			return true
		end
	end
	return false
end
local PLANT = { tree = true, bamboo = true, bush = true }
local HELD_NONE, SEEN_NONE = "身上沒有%s", "附近沒看到%s"
local WATER_PLAIN = { "水", "井水", "井" }
for _, n in ipairs(FRESH_NAMES) do
	WATER_PLAIN[#WATER_PLAIN + 1] = n
end
for _, n in ipairs(SEA_NAMES) do
	WATER_PLAIN[#WATER_PLAIN + 1] = n
end
local FIRE_PLAIN = { "火", "火堆", "營火", "灶" }
local function with(list, more)
	local out = table.copy(list)
	for _, n in ipairs(more) do
		out[#out + 1] = n
	end
	return out
end
local FLINT = "island_items:flint_steel" -- 生火用的工具：對象欄寫到它是講用什麼生火，不是拿它當柴
local COOKED_RICE = "island_items:cooked_rice" -- 煮飯煮出來的東西：對象欄寫到它是講要煮什麼
island_actors.COOK_USES = { "island_items:rice", "island_items:iron_pot" } -- 煮飯用得上的（SPEC §4.3 表）

island_actors.ACTS_ON = {
	harvest = { on = "田裡種的作物", none = "沒有東西可收", absent = SEEN_NONE, plain = { "田", "作物" },
		fits = function(t) return t.kind == "crop" or (t.kind == "field" and "ctx") end },
	gather = { on = "長著的草木或碎石地", none = "沒有東西可採", empty = "上面現在沒有採得到的東西",
		absent = "這附近沒有採得到的%s",
		fits = function(t) return PLANT[t.kind] or false end },
	-- 砍樹的對象欄常順帶講到身上的東西（「砍樹生火要枝柴」），物品不拿來講
	chop_tree = { on = "樹或竹子", none = "沒砍", skip = { held = true, ground = true, crate = true },
		absent = SEEN_NONE, plain_items = true,
		fits = function(t) return t.kind == "tree" or t.kind == "bamboo" end },
	-- 統稱（「獵物」「那隻動物」）＝沒寫是哪一種，打最近的動物
	attack = { on = "動物", none = "沒動手", absent = SEEN_NONE, plain = { "獵物", "動物" },
		fits = function(t) return t.kind == "animal" end },
	pick_up = { on = "擺在地上或貨箱裡的東西", none = "沒拿到", skip = { held = true }, absent = "這附近沒看到%s",
		fits = function(t) return item_of(t) end },
	eat = { on = "能直接吃的東西", none = "沒吃", absent = HELD_NONE,
		fits = function(t)
			local it = item_of(t) or t.fruit
			return it and is_food(it) and it or nil
		end },
	-- 裝水的容器認容器表（SPEC §3.5.1），不比名字
	drink = { on = "水或裝著水的容器", none = "沒喝到", also = true, absent = "身上和附近都沒有%s",
		plain = WATER_PLAIN,
		fits = function(t)
			return t.kind == "water" or t.kind == "sea" or (item_of(t) and island_items.WATER_ITEM[t.item] and t.item)
		end },
	fill_waterskin = { on = "裝水的容器", none = "沒裝水", absent = HELD_NONE, plain = WATER_PLAIN,
		fits = function(t)
			return ((t.kind == "water" or t.kind == "sea") and "ctx") or (item_of(t) and is_container(t.item) and t.item)
		end },
	start_fire = { on = "柴（枝柴或竹竿）", none = "沒生火", absent = HELD_NONE, plain = with(FIRE_PLAIN, { "火石" }),
		fits = function(t)
			return (item_of(t) == FLINT and "ctx") or (item_of(t) and is_fuel(t.item) and t.item)
		end },
	cook_rice = { on = "米", none = "沒煮", absent = HELD_NONE, plain = with(FIRE_PLAIN, { "飯", "熟飯" }),
		fits = function(t)
			if t.kind == "fire" or item_of(t) == COOKED_RICE then
				return "ctx"
			end
			return item_of(t) and one_of(island_actors.COOK_USES, t.item)
		end },
	sow = { on = "能種進田裡的種子", none = "沒種", absent = HELD_NONE, plain = { "田", "空田", "地" },
		fits = function(t) return (t.kind == "field" and "ctx") or (item_of(t) and is_seed(t.item) and t.item) end },
	place = { on = "能搭起來的構件或土堆", none = "沒擺", absent = "手上沒有%s", unknown = "手上沒有能擺出來的那樣東西",
		fits = function(t) return item_of(t) and island_actors.placeable(t.item) and t.item end },
	give = { on = "身上帶著的東西", none = "東西沒給出去", absent = HELD_NONE,
		fits = function(t) return item_of(t) end },
	put_down = { on = "身上帶著的東西", none = "沒放下", absent = HELD_NONE,
		fits = function(t) return item_of(t) end },
}

-- 動作做不成時的回報。對象欄沒提到在場的東西＝照原本那句（fallback）；
-- 提到的東西在場、這個動作用得上但不在身上＝講它在哪；在場、但不是這個動作作用的那一類＝照實講
function island_actors.report(st, act, text, fallback)
	local spec = island_actors.ACTS_ON[act]
	if not spec or not text or text == "" then
		return fallback
	end
	local first
	for _, t in ipairs(island_actors.identify(st, text)) do
		if not (spec.skip and spec.skip[t.kind]) then
			local fit = spec.fits(t)
			if fit == "ctx" then
				-- 順帶講到的場所：不是對象本身，往下看
			elseif type(fit) == "string" then
				if t.kind == "held" then
					return fallback
				end
				local zh = island_actors.item_zh(fit)
				return "身上沒有" .. zh .. "；" .. zh .. (t.item == fit and t.where or t.fruit_where)
			elseif fit then
				return spec.empty and (t.label .. t.where .. "，" .. spec.empty) or fallback
			else
				first = first or t
			end
		end
	end
	if not first then
		return fallback
	end
	local said = first.label .. first.where .. "，可是" .. first.pron .. "不是" .. spec.on .. "，" .. spec.none
	if spec.also and fallback then
		said = said .. "；" .. fallback
	end
	return said
end

-- 對象欄寫了、這個動作卻認不出要用哪一樣時（SPEC §4.3「只有沒寫才走預設」）：回傳要回報的那句；
-- nil＝當成沒寫，照預設做（對象欄空白，或只有不算指名的字）。
-- 在場、但不是這一類＝report 那句；指名了卻哪裡都沒有＝fallback；其餘＝absent 那句。
-- 呼叫的地方先用自己的認法找過（認得、用得上的已經拿去做了），到這裡的都不拿別的東西頂替
function island_actors.unresolved(st, act, text, fallback)
	text = text or ""
	if text == "" then
		return nil
	end
	local spec = island_actors.ACTS_ON[act]
	local said = island_actors.report(st, act, text, fallback)
	if said then
		return said
	end
	local vocab = island_actors.item_vocab()
	if spec.plain and next(island_actors.mentions(text, { { key = 1, names = spec.plain } }, vocab)) then
		return nil
	end
	if spec.plain_items and next(island_actors.mentions(text, island_actors.item_entries())) then
		return nil
	end
	return island_actors.absent(act, text)
end

-- 對象欄寫的東西不在場、也不是這一類時的那句（SPEC §4.3 表「不在場、認不出時」）
function island_actors.absent(act, text)
	local spec = island_actors.ACTS_ON[act]
	local name = island_actors.name_in(text)
	if (text or "") == "" then
		name = "那樣東西" -- 沒寫卻走到這裡（身上什麼都沒有時放下）：沒有字可以帶回去
	end
	if not name and spec.unknown then
		return spec.unknown
	end
	return spec.absent:format(name or ("「" .. text .. "」"))
end
