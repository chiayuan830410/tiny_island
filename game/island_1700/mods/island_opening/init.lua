-- island_opening：開局（SPEC §8）。四族各由自己的模型決定十個人與船貨，
-- 世界端逐項核對，四族同時到四個沙灘外：貨箱與牲口卸在沙灘上，人站在岸外及腰的海水裡。
-- 這裡只有初始條件——之後每一步（包括走不走上岸）都由模型決定（第一原則）。

island_opening = {}
local storage = core.get_mod_storage()

-- ------------------------------------------------------------------
-- 資料（SPEC §8.1、§8.2；【假設】的出處寫在 SPEC）
-- ------------------------------------------------------------------
local LIMIT_KG = 3000      -- 船的載重（公斤）
local LIMIT_SILVER = 40    -- 白銀（兩）
local FULL_PEOPLE = 10      -- 正式局每船人數（D3）
-- 試跑可以少放幾個人（island_opening_people，例如 3）。人數不是十個時，
-- 男女名額不核對（名額是照十個人訂的；D4 廢除後沒有本行），其餘規則完全相同
local PEOPLE, QUOTAS
function island_opening.set_people(n)
	PEOPLE = math.max(1, math.min(FULL_PEOPLE, math.floor(tonumber(n) or FULL_PEOPLE)))
	QUOTAS = PEOPLE == FULL_PEOPLE
	island_opening.PEOPLE = PEOPLE
end
island_opening.set_people(core.settings:get("island_opening_people"))
local SEX_QUOTA = { ["男"] = 5, ["女"] = 5 }
local AGE_MIN, AGE_MAX = 16, 50
local BODY_KG = { ["男"] = 58, ["女"] = 50 } -- 體重（公斤），不由模型決定
-- 貨架：價＝銀兩／單位；重量取自物品本身（island_items.KG，單一來源）
local GOODS = {
	{ zh = "米", unit = "斤", item = "island_items:rice", price = 0.0049 },
	{ zh = "稻穀", unit = "斤", item = "island_items:paddy", price = 0.0072 },
	{ zh = "地瓜", unit = "斤", item = "island_items:sweet_potato", price = 0.0024 },
	{ zh = "芋頭", unit = "斤", item = "island_items:taro", price = 0.003 },   -- 價錢查無【假設】
	{ zh = "花生", unit = "斤", item = "island_items:peanut", price = 0.01 },  -- 價錢查無【假設】
	-- 2027-01-01 加：清單定案的作物種（價錢全部查無【假設】）
	{ zh = "小麥", unit = "斤", item = "island_items:wheat", price = 0.008 },
	{ zh = "蘿蔔子", unit = "把", item = "island_items:radish_seed", price = 0.005 },
	{ zh = "西瓜", unit = "顆", item = "island_items:watermelon", price = 0.01 },
	{ zh = "金瓜", unit = "顆", item = "island_items:pumpkin", price = 0.008 },
	{ zh = "甘蔗", unit = "根", item = "island_items:sugarcane", price = 0.002 },
	{ zh = "鹽", unit = "斤", item = "island_items:salt", price = 0.009 },
	{ zh = "斧頭", unit = "把", item = "island_items:axe", price = 0.07 },
	{ zh = "鋤頭", unit = "把", item = "island_items:hoe", price = 0.09 },
	{ zh = "刀", unit = "把", item = "island_items:knife", price = 0.07 },
	{ zh = "鐵鍋", unit = "口", item = "island_items:iron_pot", price = 0.2 },
	{ zh = "漁網", unit = "張", item = "island_items:fishing_net", price = 0.5 },
	{ zh = "火石", unit = "副", item = "island_items:flint_steel", price = 0.02 },
	{ zh = "水囊", unit = "個", item = "island_items:waterskin_full", price = 0.03 },
	{ zh = "繩子", unit = "捆", item = "island_items:rope", price = 0.1 },
	{ zh = "布", unit = "匹", item = "island_items:cloth", price = 0.2 },
	{ zh = "苧麻宿根", unit = "把", item = "island_items:ramie_root", price = 0.005 }, -- 種苧麻用（SPEC §3.5.2）；價錢查無【假設】
	{ zh = "神像", unit = "尊", item = "island_items:god_statue", price = 1.0 },
	-- 活的牲口（animal＝物種；卸在貨箱旁，不進貨箱）。價錢、上船時的重量查無【假設】
	{ zh = "雞", unit = "隻", animal = "chicken", price = 0.05, kg = 2 },
	{ zh = "豬", unit = "頭", animal = "pig", price = 1.5, kg = 95 },
	{ zh = "山羊", unit = "頭", animal = "goat", price = 0.8, kg = 28 },
	{ zh = "水牛", unit = "頭", animal = "buffalo", price = 8, kg = 512 },
	{ zh = "黃牛", unit = "頭", animal = "cattle", price = 6, kg = 280 },
	{ zh = "馬", unit = "匹", animal = "horse", price = 15, kg = 250 },
	{ zh = "狗", unit = "隻", animal = "dog", price = 0.2, kg = 14 },
	{ zh = "貓", unit = "隻", animal = "cat", price = 0.1, kg = 4 },
}
local GOODS_BY_ZH = {}
for _, g in ipairs(GOODS) do
	g.kg = g.kg or island_items.kg(g.item)
	GOODS_BY_ZH[g.zh] = g
end
-- 模型兩次都不合時用的清單（也是自動測試用的）
local DEFAULT_CARGO = {
	["米"] = 1800, ["稻穀"] = 250, ["地瓜"] = 330, ["鹽"] = 100, ["斧頭"] = 4, ["鋤頭"] = 8,
	["刀"] = 4, ["鐵鍋"] = 2, ["漁網"] = 2, ["火石"] = 4, ["水囊"] = 10, ["繩子"] = 4, ["布"] = 6, ["神像"] = 1,
}
local DEFAULT_NAMES = {
	east = { "林阿水", "陳石", "黃金蓮", "吳阿招", "張大木", "李春", "蔡番薯", "許罔市", "鄭火", "王阿綢" },
	west = { "郭田", "謝阿滿", "洪海", "邱阿玉", "廖土", "賴阿梅", "徐樹", "周阿好", "葉鐵", "莊阿枝" },
	south = { "蘇旺", "江阿菊", "呂潮", "何阿桃", "高山", "羅阿蘭", "蕭木", "潘阿秀", "簡石頭", "朱阿花" },
	north = { "鍾福", "游阿杏", "詹河", "胡阿錦", "施坡", "沈阿鳳", "余林", "盧阿雲", "梁錘", "趙阿月" },
}
-- 四艘船：登陸點（公尺）、衣服顏色（只給觀眾分辨；角色看不到任何船的標籤）
local SHIPS = {
	{ id = "east", zh = "東船", x = 450, z = 0, skin = "blue" },
	{ id = "west", zh = "西船", x = -450, z = 0, skin = "orange" },
	-- 這個世界的「北」是 −z（角色看到的方位詞就是這樣定的）
	{ id = "south", zh = "南船", x = 0, z = 450, skin = "green" },
	{ id = "north", zh = "北船", x = 0, z = -450, skin = "purple" },
}
local SHIP_ZH = {}
for _, ship in ipairs(SHIPS) do
	SHIP_ZH[ship.id] = ship.zh
end
island_actors.ship_label = function(id)
	return SHIP_ZH[id]
end
local DEFAULT_MODEL = "claude-haiku-5-5"
local LANDING_TIMEOFDAY = 0.24 -- 天剛亮
-- 第一句「剛剛」只講那一刻的事實：人在哪、貨在哪（SPEC §8.3）；貨箱的座標另外是一筆記憶
local WAKE = "剛下了船，站在及腰的海水裡；船上帶來的東西都裝在貨箱裡，卸在岸上"
local CRATE_MEMORY = "船上帶來的東西裝在貨箱裡，卸在岸上，貨箱在 %s" -- %s＝卸下那時的座標
local CRATE_INWARD_M = 5 -- 貨箱放在登陸點往島內幾公尺的地方（浪打不到）
local WADE_SEARCH_M = 96 -- 從登陸點往海找及腰的水，最遠找幾公尺（岸外的坡約 12%，沙灘帶 40–50 m）
local WADE_HALF_M = 4    -- 一排往海岸兩邊各排幾公尺（一排五個人，跟原本沙灘上的排法一樣寬）
local WADE_GAP_M = 2     -- 人跟人隔幾公尺（一人一格、不重疊）
local ISLAND_RADIUS = 560      -- 預先生成的範圍（公尺），含近岸淺水
local ISLAND_Y = { -32, 176 }

island_opening.SHIPS, island_opening.GOODS = SHIPS, GOODS
island_opening.LIMIT_KG, island_opening.LIMIT_SILVER = LIMIT_KG, LIMIT_SILVER

-- 四艘船各用哪個模型：設定檔一行四個，順序東、西、南、北
local function ship_models()
	local list = {}
	for m in (core.settings:get("island_tribe_models") or ""):gmatch("[^,%s]+") do
		list[#list + 1] = m
	end
	local out = {}
	for i, ship in ipairs(SHIPS) do
		out[ship.id] = list[i] or list[1] or DEFAULT_MODEL
	end
	return out
end
island_opening.ship_models = ship_models

-- ------------------------------------------------------------------
-- 給模型的輸入（唯一來源：上面的資料表）
-- ------------------------------------------------------------------
function island_opening.prepare_input(errors)
	local shelf = {}
	for i, g in ipairs(GOODS) do
		shelf[i] = { ["品項"] = g.zh, ["單位"] = g.unit, ["每單位價（兩）"] = g.price, ["每單位重（公斤）"] = g.kg }
	end
	return {
		["人數"] = PEOPLE,
		["男女"] = QUOTAS and ("男 " .. SEX_QUOTA["男"] .. " 人、女 " .. SEX_QUOTA["女"] .. " 人") or "不限",
		["年紀"] = AGE_MIN .. " 到 " .. AGE_MAX .. " 歲",
		["船的載重（公斤）"] = LIMIT_KG,
		["手上的白銀（兩）"] = LIMIT_SILVER,
		["貨架"] = shelf,
		["上一次的清單哪裡不合"] = errors,
	}
end

-- ------------------------------------------------------------------
-- 核對（模型不能宣告狀態：每一項都由這裡算）
-- 回傳 整理過的清單（合格時）, 不合的地方（一串中文）
-- ------------------------------------------------------------------
local function is_int(v)
	return type(v) == "number" and v == math.floor(v)
end

function island_opening.totals(cargo)
	local kg, silver = 0, 0
	for _, c in ipairs(cargo) do
		kg = kg + c.good.kg * c.count
		silver = silver + c.good.price * c.count
	end
	return kg, silver
end

function island_opening.validate(plan)
	local errs = {}
	local people, cargo = {}, {}
	if type(plan) ~= "table" or type(plan.people) ~= "table" or type(plan.cargo) ~= "table" then
		return nil, { "清單要有 people 和 cargo 兩個欄位" }
	end

	if #plan.people ~= PEOPLE then
		errs[#errs + 1] = ("要 %d 個人，清單裡有 %d 個"):format(PEOPLE, #plan.people)
	end
	local names, sexes = {}, {}
	for i, p in ipairs(plan.people) do
		local name = type(p.name) == "string" and p.name:gsub("%s", "") or ""
		if name == "" then
			errs[#errs + 1] = ("第 %d 個人沒有名字"):format(i)
		elseif names[name] then
			errs[#errs + 1] = "名字重複：" .. name
		elseif #name > 30 then
			errs[#errs + 1] = "名字太長：" .. name
		end
		names[name] = true
		if not SEX_QUOTA[p.sex] then
			errs[#errs + 1] = name .. " 的 sex 要寫「男」或「女」"
		else
			sexes[p.sex] = (sexes[p.sex] or 0) + 1
		end
		if not is_int(p.age) or p.age < AGE_MIN or p.age > AGE_MAX then
			errs[#errs + 1] = ("%s 的年紀要是 %d 到 %d 的整數"):format(name, AGE_MIN, AGE_MAX)
		end
		people[i] = { name = name, sex = p.sex, age = p.age,
			relation = type(p.relation) == "string" and p.relation or "" }
	end
	for sex, want in pairs(SEX_QUOTA) do
		if QUOTAS and (sexes[sex] or 0) ~= want then
			errs[#errs + 1] = ("%s要 %d 人，清單裡有 %d 人"):format(sex, want, sexes[sex] or 0)
		end
	end

	local seen = {}
	for _, c in ipairs(plan.cargo) do
		local good = GOODS_BY_ZH[c.item]
		if not good then
			errs[#errs + 1] = "貨架上沒有這樣東西：" .. tostring(c.item)
		elseif not is_int(c.count) or c.count < 0 then
			errs[#errs + 1] = c.item .. " 的數量要是不小於零的整數"
		elseif seen[c.item] then
			errs[#errs + 1] = c.item .. " 重複列了兩次"
		elseif c.count > 0 then
			seen[c.item] = true
			cargo[#cargo + 1] = { good = good, count = c.count }
		end
	end
	local kg, silver = island_opening.totals(cargo)
	if kg > LIMIT_KG + 1e-6 then
		errs[#errs + 1] = ("東西總重 %.1f 公斤，超過船的載重 %d 公斤"):format(kg, LIMIT_KG)
	end
	if silver > LIMIT_SILVER + 1e-6 then
		errs[#errs + 1] = ("東西總價 %.2f 兩，超過手上的白銀 %d 兩"):format(silver, LIMIT_SILVER)
	end
	if #errs > 0 then
		return nil, errs
	end
	return { people = people, cargo = cargo }, nil
end

-- 預設清單（寫成模型會回的樣子，走同一條核對）
function island_opening.default_plan(ship_id)
	local plan = { people = {}, cargo = {} }
	for i = 1, PEOPLE do
		local name = DEFAULT_NAMES[ship_id][i]
		plan.people[i] = { name = name, sex = i % 2 == 1 and "男" or "女", age = 20 + (i * 7) % 25,
			relation = "" }
	end
	for _, g in ipairs(GOODS) do
		if DEFAULT_CARGO[g.zh] then
			plan.cargo[#plan.cargo + 1] = { item = g.zh, count = DEFAULT_CARGO[g.zh] }
		end
	end
	return plan
end

-- ------------------------------------------------------------------
-- 卸貨、下船
-- ------------------------------------------------------------------
local BEACH_LOAD_M = 32        -- 放人放貨前把登陸點四周這麼大的範圍讀進記憶體（公尺）
local BEACH_Y = { -16, 60 }    -- 沙灘要讀的高度範圍（公尺）；找地面只在這裡面找
local GROUND_SCAN_Y = { 60, -4 } -- 找地面從多高找到多低（公尺）

local function beach_box(ship)
	return { x = ship.x - BEACH_LOAD_M, y = BEACH_Y[1], z = ship.z - BEACH_LOAD_M },
		{ x = ship.x + BEACH_LOAD_M, y = BEACH_Y[2], z = ship.z + BEACH_LOAD_M }
end

-- 沙灘的座標系：往島內的單位向量、沿著海岸的單位向量
local function shore_axes(ship)
	local len = math.sqrt(ship.x * ship.x + ship.z * ship.z)
	local inx, inz = -ship.x / len, -ship.z / len
	return inx, inz, -inz, inx
end

-- 登陸點往海那一條（人站的及腰的水在這裡面找）
local function sea_box(ship)
	local inx, inz, alx, alz = shore_axes(ship)
	local far_x, far_z = ship.x - inx * WADE_SEARCH_M, ship.z - inz * WADE_SEARCH_M
	local wx, wz = math.abs(alx) * (WADE_HALF_M + 1), math.abs(alz) * (WADE_HALF_M + 1)
	return { x = math.floor(math.min(ship.x, far_x) - wx), y = BEACH_Y[1], z = math.floor(math.min(ship.z, far_z) - wz) },
		{ x = math.ceil(math.max(ship.x, far_x) + wx), y = BEACH_Y[2], z = math.ceil(math.max(ship.z, far_z) + wz) }
end

-- 一艘船要讀的地：沙灘（貨箱、牲口）和往海那一條（人）
local function ship_boxes(ship)
	return { { beach_box(ship) }, { sea_box(ship) } }
end
island_opening.ship_boxes = ship_boxes

-- 把一個登陸點四周已經生成過的地同步讀回記憶體。沒人在的區塊閒置 29 秒就被卸掉（SPEC §7）：
-- 生成完到真的放人之間隔著問四族的那幾分鐘，所以每次要讀之前都先讀回來，不靠「剛剛才生成過」
local function load_beach(ship)
	for _, box in ipairs(ship_boxes(ship)) do
		core.load_area(box[1], box[2])
	end
end

-- (x,z) 這一柱的地面上方那一格的 y。
-- 第二個回傳值 true＝這一柱有還沒讀進記憶體的格（ignore）：那是「讀不到」，不是「這裡沒有地」，兩件事不能混
local function ground_y(x, z)
	for y = GROUND_SCAN_Y[1], GROUND_SCAN_Y[2], -1 do
		local name = core.get_node({ x = x, y = y, z = z }).name
		if name == "ignore" then
			return nil, true
		end
		local def = core.registered_nodes[name]
		-- 貨箱不算地面：同一個沙灘再放一次時，新箱子要取代舊的，不是疊在上面
		if def and def.walkable and not (def.groups.leaves or def.groups.tree or def.groups.crate) then
			return y + 1
		end
	end
end

-- 一艘船的擺法：貨箱那一格的 (x,z)（沙灘上，照舊）、每個人站的位置（第 i 個人＝people[i]）。
-- 人站在登陸點往海、最靠岸的及腰的水裡（island_actors.waist_deep：站得住、水及腰、頭上露天）：
-- 從岸邊一排一排往海找，每排從正中往兩邊，人跟人隔 WADE_GAP_M，找滿 n 個就停。
-- 那一帶要已經讀進記憶體。找不滿＝people 是 nil；第三個回傳值＝讀不到的那一格（沒有＝nil）。
-- 放人（land）、放人前的檢查（beach_ready）和自動測試共用這一份
function island_opening.layout(ship, n)
	n = n or PEOPLE
	local inx, inz, alx, alz = shore_axes(ship)
	local function at(inward, along)
		return { x = math.floor(ship.x + inx * inward + alx * along + 0.5),
			z = math.floor(ship.z + inz * inward + alz * along + 0.5) }
	end
	local crate = at(CRATE_INWARD_M, 0)
	local people, unread = {}, nil
	for out = 1, WADE_SEARCH_M do
		for k = 0, 2 * WADE_HALF_M do
			-- 0, +1, −1, +2, −2 …：從正中往兩邊
			local c = at(-out, (k % 2 == 1 and 1 or -1) * math.floor((k + 1) / 2))
			local clear = true
			for _, p in ipairs(people) do
				clear = clear and math.max(math.abs(p.x - c.x), math.abs(p.z - c.z)) >= WADE_GAP_M
			end
			if clear then
				-- 從讀進來的範圍頂上往下找：中間有樹冠、有別的東西就不是這種格子
				local pos, ignore = island_actors.waist_deep(c.x, c.z,
					BEACH_Y[2] - island_actors.BODY.height - 1, BEACH_Y[2])
				unread = unread or (ignore and c) or nil
				people[#people + 1] = pos
				if #people == n then
					return crate, people
				end
			end
		end
	end
	return crate, nil, unread
end
island_opening.ground_y = ground_y

-- 把一船的貨放上沙灘、人放進岸外及腰的海水裡。plan＝核對過的清單；model＝nil 就不接大腦（自動測試）。
-- 那塊沙灘和往海那一條要已經生成過（開局流程用 island_core.emerge 等過）；讀進記憶體這裡自己做。
-- 放不上去＝回傳 nil 與原因，而且一個人、一件貨都還沒放（先把每一格都找好才開始放）
function island_opening.land(ship, plan, model)
	load_beach(ship)
	local crate_at, people_pos, unread = island_opening.layout(ship, #plan.people)
	local function spot(c)
		local y, ignore = ground_y(c.x, c.z)
		unread = unread or (ignore and c)
		return y and { x = c.x, y = y, z = c.z }
	end
	local function fail(what)
		if unread then
			-- 讀不到不是沙灘的問題，是程式沒等地形：記成錯誤，訊息講明是哪一格
			local p = { x = unread.x, y = 0, z = unread.z }
			core.log("error", ("[island_opening] %s 的沙灘讀不到：(%d,%d) 那一柱沒有讀進記憶體（區塊 loaded=%s）")
				:format(ship.zh, unread.x, unread.z, tostring(core.compare_block_status(p, "loaded"))))
			return nil, ship.zh .. " 的沙灘讀不到（那塊地還沒生成，或讀不進記憶體）"
		end
		return nil, ship.zh .. " 的" .. what .. "放不上沙灘"
	end

	-- 貨箱：船上帶來的東西全部裝在裡面（SPEC §8.3）
	local crate_pos = spot(crate_at)
	if not crate_pos then
		return fail("貨箱")
	end
	if not people_pos then
		if unread then
			return fail("人")
		end
		return nil, ("%s 岸外找不到 %d 格及腰深、站得住、頭上露天的海水，人放不下去"):format(ship.zh, #plan.people)
	end
	-- 貨物和活的牲口分開記：牲口不在箱子裡（SPEC §8.3）
	local items, known, stock = {}, {}, {}
	for i, c in ipairs(plan.cargo) do
		if c.good.animal then
			-- 活的牲口放在貨箱旁（一母一公輪流），之後牠們自己過日子
			for k = 1, c.count do
				local ang = (i * 7 + k) * 2.399963
				island_animals.spawn_at(c.good.animal,
					vector.offset(crate_pos, math.cos(ang) * 3, 0.5, math.sin(ang) * 3), k, ship.id)
			end
			stock[#stock + 1] = c.good.zh .. "×" .. c.count
		else
			items[#items + 1] = { name = c.good.item, count = c.count }
			-- 講東西的全名（「水囊（滿）」不是「水囊」：有人以為帶的是空的）
			known[#known + 1] = island_actors.item_zh(c.good.item) .. "×" .. c.count
		end
	end
	island_crate.place(crate_pos, items)

	local landed = {}
	for i, p in ipairs(plan.people) do
		local pos = people_pos[i]
		local st = island_actors.spawn(p.name, pos, ship.skin)
		if not st then
			return fail(" " .. p.name .. " ")
		end
		island_actors.attach_body(st, BODY_KG[p.sex], p.age)
		st.sex, st.age, st.relation, st.ship = p.sex, p.age, p.relation, ship.id
		st.wake = WAKE
		-- 還沒上過岸，「上岸的地方」現在沒有；第一次走到不泡水的地方才記（island_actors，SPEC §4.2「方位」欄）
		st.at_sea = true
		-- 貨是跟著他們來的，卸在哪他們知道：記成他自己的一筆記憶（「記得」欄，跟他自己寫的同一種：
		-- 寫的是卸下那時的座標，貨箱之後被搬走這一筆不會跟著變，也會跟別的記憶一樣被擠掉；SPEC §8.3）
		island_actors.remember(st, CRATE_MEMORY:format(island_refs.xyz(crate_pos)))
		-- 東西是他們自己裝上船的：知道出發時帶了什麼（SPEC §8.3）
		st.cargo_known = table.concat(known, "、")
		st.stock_known = #stock > 0 and table.concat(stock, "、") or nil
		landed[i] = st
	end
	-- 同船的人彼此認識：名字、性別、年紀、關係（初始事實，不是行為；SPEC §8.3）
	for _, a in ipairs(landed) do
		a.mates = {}
		for _, b in ipairs(landed) do
			if a.id ~= b.id then
				a.known[b.id] = b.name
				a.mates[#a.mates + 1] = { name = b.name, sex = b.sex, age = b.age, relation = b.relation }
			end
		end
	end
	if model then
		for _, st in ipairs(landed) do
			island_brain.enable(st, model)
		end
	end
	local kg, silver = island_opening.totals(plan.cargo)
	local cargo_log = {}
	for i, c in ipairs(plan.cargo) do
		cargo_log[i] = c.good.zh .. "×" .. c.count
	end
	island_core.event("landing", { ship = ship.id, model = model, people = plan.people,
		cargo = cargo_log, kg = kg, silver = silver, by_default = plan.by_default })
	core.log("action", ("[island_opening] %s 上岸：%d 人、船貨 %.0f 公斤／%.2f 兩%s"):format(
		ship.zh, #landed, kg, silver, plan.by_default and "（用預設清單）" or ""))
	return landed
end

-- ------------------------------------------------------------------
-- 開局流程：生成全島 → 問四族 → 四族同時卸貨下船
-- ------------------------------------------------------------------
local state = storage:get_string("state") -- ""｜"running"｜"done"
if state == "running" then
	state = "" -- 上次開到一半就關機：還沒有人下船，可以重開
end

local function announce(text)
	core.log("action", "[island_opening] " .. text)
	core.chat_send_all("※ " .. text)
end

-- 問一族；不合就附上原因重問一次，再不合用預設（SPEC §8.1）
local function ask_ship(ship, model, done)
	local function attempt(n, errors)
		island_brain.prepare(model, ship.id, island_opening.prepare_input(errors), function(raw, err)
			if not raw then
				-- 叫不到模型（上限、限流、服務沒開）：不是清單的問題，整個開局停下來
				return done(nil, err or "叫不到模型")
			end
			local plan, errs = island_opening.validate(raw)
			if plan then
				return done(plan)
			end
			core.log("warning", ("[island_opening] %s 第 %d 次清單不合：%s"):format(
				ship.zh, n, table.concat(errs, "；")))
			if n == 1 then
				return attempt(2, errs)
			end
			local fallback = island_opening.validate(island_opening.default_plan(ship.id))
			fallback.by_default = true
			island_core.event("prepare_fallback", { ship = ship.id, errors = errs })
			announce(ship.zh .. " 的清單兩次都不合，改用預設清單")
			done(fallback)
		end)
	end
	attempt(1, nil)
end

-- 這艘船的貨要放的沙灘現在讀不讀得到、岸外及腰的水裡站不站得下這一船人。
-- 生成全島之後沒人在的區塊會被卸掉，所以先同步讀回來再看
function island_opening.beach_ready(ship)
	load_beach(ship)
	local len = math.sqrt(ship.x * ship.x + ship.z * ship.z)
	for inward = 0, 12, 2 do
		for along = -4, 4, 2 do
			if not ground_y(math.floor(ship.x - ship.x / len * inward + ship.z / len * along + 0.5),
				math.floor(ship.z - ship.z / len * inward - ship.x / len * along + 0.5)) then
				return false
			end
		end
	end
	-- 岸外及腰的水裡站不站得下這一船人
	local _, people = island_opening.layout(ship)
	return people ~= nil
end

local function land_all(plans, models)
	-- 四艘船要嘛都放、要嘛都不放：先確認四個沙灘放得上貨、岸外站得下人，才開始放
	for _, ship in ipairs(SHIPS) do
		if not island_opening.beach_ready(ship) then
			state = ""
			storage:set_string("state", "")
			return announce("開局中止（還沒有人下船，可以再下 /opening start）——" .. ship.zh .. " 的沙灘讀不到，或岸外及腰的水裡站不下這一船人")
		end
	end
	core.set_timeofday(LANDING_TIMEOFDAY)
	island_clock.reset(LANDING_TIMEOFDAY)
	for _, ship in ipairs(SHIPS) do
		local landed, err = island_opening.land(ship, plans[ship.id], models[ship.id])
		if not landed then
			state = ""
			storage:set_string("state", "")
			return announce("開局失敗：" .. err)
		end
	end
	state = "done"
	storage:set_string("state", "done")
	island_actors.save()
	announce(("四艘船同時到了岸外，貨卸在沙灘上；每船 %d 人、共 %d 人站在及腰的海水裡"):format(PEOPLE, PEOPLE * #SHIPS))
end

function island_opening.start()
	if state == "done" then
		return false, "這個世界已經開過局了"
	end
	if state == "running" then
		return false, "正在開局，請稍等"
	end
	local models = ship_models()
	for _, ship in ipairs(SHIPS) do
		if not island_brain.model_allowed(models[ship.id]) then
			return false, ship.zh .. " 設定的模型 " .. models[ship.id] .. " 不能用來扮演角色（D21）"
		end
	end
	state = "running"
	storage:set_string("state", "running")

	local function ask_all()
		announce("開局第二步：四族各自決定帶誰、帶什麼")
		local plans, waiting, failed = {}, #SHIPS, nil
		for _, ship in ipairs(SHIPS) do
			ask_ship(ship, models[ship.id], function(plan, err)
				plans[ship.id] = plan
				failed = failed or (not plan and (ship.zh .. "：" .. tostring(err)))
				waiting = waiting - 1
				if waiting > 0 then
					return
				end
				if failed then
					state = ""
					storage:set_string("state", "")
					return announce("開局中止（還沒有人下船，排除後可以再下 /opening start）——" .. failed)
				end
				land_all(plans, models)
			end)
		end
	end

	-- 四個沙灘一定要真的生成完才往下走：引擎回報「全部完成」時，被別的要求搶先生成的區塊
	-- 可能還是空的（SPEC §7「等地形生成完再讀」）；沙灘是空的，放人前的檢查就會把整個開局中止
	local function beaches_then_ask()
		local boxes = {}
		for _, ship in ipairs(SHIPS) do
			for _, box in ipairs(ship_boxes(ship)) do
				boxes[#boxes + 1] = box
			end
		end
		local pending = #boxes
		for _, box in ipairs(boxes) do
			island_core.emerge(box[1], box[2], function()
				pending = pending - 1
				if pending == 0 then
					ask_all()
				end
			end)
		end
	end

	-- 角色看不到還沒生成的地方，所以先把整座島生成好（SPEC §8.3）。
	-- island_opening_pregen = false 時只生成四個沙灘（自動測試用，省時間）
	if not core.settings:get_bool("island_opening_pregen", true) then
		beaches_then_ask()
		return true, "開局開始"
	end
	announce("開局第一步：生成全島")
	-- 全島只生成、不讀，直接用引擎的回報（整座島一次同步讀回記憶體太大）；要讀的沙灘接著另外等
	local total, last_pct = nil, 0
	core.emerge_area({ x = -ISLAND_RADIUS, y = ISLAND_Y[1], z = -ISLAND_RADIUS },
		{ x = ISLAND_RADIUS, y = ISLAND_Y[2], z = ISLAND_RADIUS }, function(_, _, remaining)
			total = total or (remaining + 1)
			local pct = math.floor((1 - remaining / total) * 10) * 10
			if pct > last_pct and remaining > 0 then
				last_pct = pct
				announce("生成全島 " .. pct .. "%")
			end
			if remaining == 0 then
				beaches_then_ask()
			end
		end)
	return true, "開局開始"
end

function island_opening.state()
	return state
end

-- 名冊：誰死了、怎麼死的（重開機後死人不在世界裡了，面板要靠這份）
local deaths = core.deserialize(storage:get_string("deaths")) or {}
table.insert(island_actors.death_hooks, function(st, cause)
	if st.ship then
		deaths[#deaths + 1] = { ship = st.ship, name = st.name, id = st.id, cause = cause, day = island_clock.day() }
		storage:set_string("deaths", core.serialize(deaths))
	end
end)
function island_opening.deaths()
	return deaths
end

-- 2027-01-01 以前開的局把南北標反了（z=−450 的那艘叫 south）。已經上岸的人換回來，只做一次
local SHIP_IDS_VERSION = "2"
if storage:get_string("ship_ids") ~= SHIP_IDS_VERSION then
	if state == "done" then
		core.after(15, function()
			local swap = { south = "north", north = "south" }
			for _, st in pairs(island_actors.all()) do
				st.ship = swap[st.ship] or st.ship
			end
			storage:set_string("ship_ids", SHIP_IDS_VERSION)
			island_actors.save()
			core.log("action", "[island_opening] 已更正南北船的標示")
		end)
	else
		storage:set_string("ship_ids", SHIP_IDS_VERSION)
	end
end

core.register_chatcommand("opening", {
	params = "start|status",
	description = "開局：生成全島、四族各自決定人與船貨、四艘船同時到岸外（貨卸在沙灘、人在及腰的海水裡；一個世界只能開一次）",
	privs = { server = true },
	func = function(_, param)
		if param == "start" then
			return island_opening.start()
		end
		local models = ship_models()
		local lines = { "開局狀態：" .. (state == "done" and "已開局" or state == "running" and "進行中" or "還沒開局") }
		for _, ship in ipairs(SHIPS) do
			local alive = 0
			for _, st in pairs(island_actors.all()) do
				if st.ship == ship.id and not st.dead then
					alive = alive + 1
				end
			end
			lines[#lines + 1] = ("%s（%d, %d）模型 %s，活著 %d 人"):format(ship.zh, ship.x, ship.z, models[ship.id], alive)
		end
		return true, table.concat(lines, "\n")
	end,
})

-- 無人值守時可設 island_opening_auto = true：開機自動開局（預設關，免得一開機就燒用量）
core.after(30, function()
	if core.settings:get_bool("island_opening_auto", false) and state == "" then
		local _, msg = island_opening.start()
		core.log("action", "[island_opening] 自動開局：" .. msg)
	end
end)
