-- island_farm：田與作物（SPEC §3.5 農耕、D33）。
-- 這裡只有因果：土裡有沒有水、作物長了幾天、渴了幾天。沒有「豐收」「歉收」事件。
-- 作物的狀態是「經過的每一天」的函數（天氣可重算），所以不必每格每天都醒著——
-- 有人看、有人收、區塊載入時才把這段日子補算完。

island_farm = {}

-- ------------------------------------------------------------------
-- 可調數字（出處見 SPEC 附錄 E「作物」；【假設】＝查無文獻）
-- ------------------------------------------------------------------
-- 一格＝1 平方公尺。產量與種子的單位＝那樣物品的一個單位（多半是一斤裝 0.6 kg；瓜是一顆、甘蔗是一根）。
-- 每一種作物都要寫齊的欄位（整張表見 SPEC 附錄 C「作物表」）：
--   seed／product  種什麼、收什麼（物品）；seed_unit／unit＝一個單位怎麼講（沒寫＝「斤」）
--   days           播種到熟（天；只算長得動的日子）
--   yield_per_m2   一格收幾個單位；m2_per_seed 一個單位的種能種幾格
--   kc             作物係數（每天要喝「當月參考蒸發散量 × kc」）
--   wilt_days      連續缺水幾天枯死；overripe_days 熟了不收幾天後全沒了
--   harvest_min_per_m2 收一格幾分鐘
-- 有的作物才有的欄位：
--   heat = { above_c, die_days }  怕熱：當天均溫高過 above_c 就不長、記一天熱害；連續 die_days 天就熱死
--   byproduct = { item, per_m2 }  收成時另外得到的東西（稻草、蔗梢、苧麻分株的宿根），一格幾個單位
--   bolt = { after_days, item, per_m2, zh }  熟了不收、再放 after_days 天就抽薹開花結莢：這時收到的是種子不是作物
--   perennial＝多年生（苧麻）：收成只割地上的部分，那格回到第一階段從頭再長；
--     wilt_days、overripe_days 空著＝旱不死、熟了不收也不枯（用欄位講，不看作物名）
-- 副產物一格幾捆（一捆 3 公斤）
local RICE_STRAW_PER_M2 = 0.05 -- 稻草：稈重約等於穀重（Wikipedia "Straw"：稈約占穀類收成重量的一半）→ 一格 0.15 公斤
local CANE_TOP_PER_M2 = 0.33   -- 蔗梢：約蔗莖重的一成半到兩成【假設：比例查無】→ 一格約 1 公斤
-- 怕熱的門檻（°C，當天均溫）。麥、蘿蔔耐熱上限查無【假設】：取 26——
-- 島上月均溫 11 月到隔年 4 月在這以下，正好是方志寫的麥「十月種、二三月收」那一季（農曆）
local COOL_CROP_MAX_C = 26
local HEAT_DIE_DAYS = 30       -- 連續熱幾天熱死【假設】
island_farm.CROPS = {
	rice = {
		zh = "稻子", also = { "稻" }, -- also：對象裡平常的叫法（SPEC §4.3「對象怎麼認」）
		seed = "island_items:paddy", product = "island_items:paddy",
		days = 115,           -- 播種到黃熟（天）【假設：傳統在來稻天數查無】
		yield_per_m2 = 0.25,  -- 斤/格＝1,500 kg/公頃（日治初期約 1,650）
		m2_per_seed = 80,     -- 一斤種能撒幾格＝75 kg/公頃（撒播 50–80）
		kc = 1.2,             -- 作物係數（FAO-56 表 12 水稻中期）
		wilt_days = 10,       -- 連續缺水幾天枯死【假設】
		overripe_days = 30,   -- 熟了不收，幾天後倒伏落粒全沒了【假設】
		harvest_min_per_m2 = 1, -- 割一格幾分鐘＝60 m²/小時（FAO 80–160 人時/公頃）
		burns_ripe = true,    -- 黃熟的稻稈是乾的，會燒；地瓜、芋頭、花生熟了葉子還是濕軟的，不算【假設】
		byproduct = { item = "island_items:rice_straw", per_m2 = RICE_STRAW_PER_M2 },
		stage_zh = { "剛冒出青苗", "抽高了，一片青綠", "結了穗，還是青的", "穗子黃熟、垂了下來" },
	},
	sweet_potato = {
		zh = "地瓜",
		seed = "island_items:sweet_potato", product = "island_items:sweet_potato",
		days = 150,           -- 天（FAO-56 表 11：125–150）
		yield_per_m2 = 1.0,   -- 斤/格＝6,000 kg/公頃【假設：傳統產量查無】
		m2_per_seed = 20,     -- 一斤種藷能種幾格＝300 kg/公頃【假設】
		kc = 1.15,            -- FAO-56 表 12 甘藷中期
		wilt_days = 30,       -- 耐旱【假設】
		overripe_days = 90,   -- 留在土裡可以放比較久【假設】
		harvest_min_per_m2 = 3, -- 要用挖的【假設】
		stage_zh = { "剛冒出幾片小葉", "藤蔓爬開了", "葉子長得很茂密", "葉子開始轉黃，底下的塊根該是長成了" },
	},
	-- 2027-01-01 加：芋、花生（康熙年間台灣都有：番俗六考「斫樹燔根以種芋」、諸羅縣志「落花生」）
	taro = {
		zh = "芋頭", also = { "芋" },
		seed = "island_items:taro", product = "island_items:taro",
		days = 210,           -- 旱芋約 180 天成熟；全期 180–270【假設取 210】
		yield_per_m2 = 1.0,   -- 斤/格＝6,000 kg/公頃【假設：傳統產量查無，世界平均 6,900】
		m2_per_seed = 3,      -- 每公頃 45,000 株、一顆種芋約 50 克 → 一斤種約 3 格
		kc = 1.15,            -- 轉引自 Fares 2008
		wilt_days = 15,       -- 喜濕、不耐旱【假設】
		overripe_days = 60,   -- 【假設】
		harvest_min_per_m2 = 3,
		stage_zh = { "剛冒出一兩片小葉", "葉子撐開像小傘", "葉子又大又密", "葉子開始垂下轉黃，底下的芋頭該是長成了" },
	},
	peanut = {
		zh = "花生",
		seed = "island_items:peanut", product = "island_items:peanut",
		days = 135,           -- 130–140
		yield_per_m2 = 0.13,  -- 斤/格＝莢果 800 kg/公頃【假設】
		m2_per_seed = 10,     -- 種仁約 60 kg/公頃（現代建議值）＝一斤帶殼約 10 格
		kc = 1.15,            -- FAO-56 表 12
		wilt_days = 20,       -- 【假設】
		overripe_days = 30,   -- 【假設】
		harvest_min_per_m2 = 2,
		stage_zh = { "剛冒出幾片小圓葉", "一叢一叢貼著地長", "開過小黃花，枝葉很密", "葉子轉黃，土裡的莢該是飽了" },
	},
	-- 2027-01-01 加：苧麻（SPEC §3.5.2）。船上帶宿根來種；〈諸羅10〉紵「宿根在地，入春自生」
	ramie = {
		zh = "苧麻", also = { "苧", "紵" }, tex = "rice",
		seed = "island_items:ramie_root", product = "island_items:ramie_stem",
		seed_unit = "把", unit = "捆",
		days = 60,            -- 沒缺水的日子長到能割（天）：臺灣一年割 3–4 次、韓國 3 次【推算】
		yield_per_m2 = 0.2,   -- 捆/格（一捆 5 kg 鮮莖）＝乾纖維 0.04 kg/格/割：1,600 kg/公頃/年 ÷ 4 割
		m2_per_seed = 2,      -- 一把宿根 0.4 kg 種 2 格＝2,000 kg/公頃【假設：種苗量查無】
		kc = 1.0,             -- FAO-56 沒有苧麻【假設】
		-- wilt_days、overripe_days 不寫：宿根旱不死，莖放著不割也不會沒了
		perennial = true,
		byproduct = { item = "island_items:ramie_root", per_m2 = 0.1 }, -- 割莖時順手分株【假設】
		harvest_min_per_m2 = 2, -- 割莖、打掉葉子【假設】
		stage_zh = { "剛冒出新芽", "莖長到膝蓋高", "莖長到一人高，葉背灰白", "莖長到兩公尺高，基部轉成黃褐色" },
	},
	-- 2027-01-01 加（清單定案）：小麥、蘿蔔、西瓜、金瓜、甘蔗。方志出處見 SPEC 附錄 C「作物表」
	wheat = {
		zh = "小麥", also = { "麥", "麥子" }, tex = "rice",
		seed = "island_items:wheat", product = "island_items:wheat",
		days = 150,           -- 《臺海使槎錄》卷三「十月、十一月間種……二月收，遠處者三月收」→ 約 4–5 個月
		yield_per_m2 = 0.15,  -- 斤/格＝900 kg/公頃【假設：清代臺灣麥產量查無】
		m2_per_seed = 6,      -- 一斤種能撒幾格＝100 kg/公頃【假設：播種量查無】
		kc = 1.15,            -- FAO-56 表 12 小麥中期
		wilt_days = 15,       -- 【假設】
		overripe_days = 20,   -- 【假設】
		harvest_min_per_m2 = 1, -- 比照割稻
		heat = { above_c = COOL_CROP_MAX_C, die_days = HEAT_DIE_DAYS },
		stage_zh = { "剛冒出細細的青苗", "抽高了，一片青綠", "抽了穗，麥芒直直的，還是青的", "麥穗黃熟了" },
	},
	radish = {
		zh = "蘿蔔", also = { "菜頭" }, tex = "sweet_potato",
		seed = "island_items:radish_seed", product = "island_items:radish", seed_unit = "把",
		days = 70,            -- 【假設：大根種天數查無；FAO-56 表 11 的 35–40 天是小蘿蔔】
		yield_per_m2 = 3,     -- 斤/格＝18,000 kg/公頃【假設：產量查無】
		m2_per_seed = 50,     -- 一把種子撒幾格【假設】
		kc = 0.9,             -- FAO-56 表 12 蘿蔔中期
		wilt_days = 10,       -- 【假設】
		overripe_days = 120,  -- 結完莢之後整株枯掉【假設】
		harvest_min_per_m2 = 2, -- 用拔的【假設】
		heat = { above_c = COOL_CROP_MAX_C, die_days = HEAT_DIE_DAYS },
		-- 留種：熟了不拔，抽薹、開花、結莢，這時根已經空心，收到的是種子【天數、種子量都是假設】
		bolt = { after_days = 45, item = "island_items:radish_seed", per_m2 = 0.2,
			zh = "抽了長長的薹、開過花，結了一串串的莢，莢已經乾了" },
		stage_zh = { "剛冒出兩片小圓葉", "葉子一叢一叢張開了", "葉子又長又密，土面露出一點白白的根頭", "根頭粗粗地頂出土面，該是長成了" },
	},
	watermelon = {
		zh = "西瓜", tex = "sweet_potato",
		seed = "island_items:watermelon", product = "island_items:watermelon", seed_unit = "顆", unit = "顆",
		days = 100,           -- 《臺海使槎錄》卷三「民間西瓜熟（正月種）」記在四月條；FAO-56 表 11：80–110 天
		yield_per_m2 = 0.5,   -- 顆/格＝一顆 4 公斤 → 20,000 kg/公頃【假設：粗放產量查無】
		m2_per_seed = 100,    -- 一顆瓜的子能種幾格【假設：一顆幾百粒子、一株占兩三格】
		kc = 1.0,             -- FAO-56 表 12 西瓜中期
		wilt_days = 15,       -- 【假設】
		overripe_days = 20,   -- 熟了爛在藤上【假設】
		harvest_min_per_m2 = 1, -- 【假設】
		stage_zh = { "剛冒出兩片小葉", "藤蔓貼著地爬開了", "藤上開著小黃花，結了幾顆拳頭大的小瓜", "瓜長得又圓又大，瓜蒂旁的捲鬚乾了" },
	},
	pumpkin = {
		zh = "金瓜", also = { "南瓜" }, tex = "sweet_potato",
		seed = "island_items:pumpkin", product = "island_items:pumpkin", seed_unit = "顆", unit = "顆",
		days = 100,           -- FAO-56 表 11：100–120 天（臺灣的天數查無）
		yield_per_m2 = 0.3,   -- 顆/格＝一顆 3 公斤 → 9,000 kg/公頃【假設：粗放產量查無】
		m2_per_seed = 100,    -- 【假設】
		kc = 1.0,             -- FAO-56 表 12 南瓜中期
		wilt_days = 15,       -- 【假設】
		overripe_days = 60,   -- 老瓜皮硬，留在藤上放得比較久【假設】
		harvest_min_per_m2 = 1, -- 【假設】
		stage_zh = { "剛冒出兩片厚厚的小葉", "藤蔓帶著大葉子爬開了", "開著大黃花，結了青色的小瓜", "瓜皮轉黃變硬，稜一條一條的" },
	},
	sugarcane = {
		zh = "甘蔗", also = { "蔗" }, tex = "rice",
		seed = "island_items:sugarcane", product = "island_items:sugarcane", seed_unit = "根", unit = "根",
		days = 540,           -- 《臺海使槎錄》卷三「蔗苗種於五、六月……惟兩年者為上……兩年者熟於本年十二月」→ 約 18 個月
		-- 根/格（一根 1 公斤）＝60,000 kg/公頃【假設：蔗莖產量查無】。由糖產量反推：同卷「上園每甲可煎烏糖六、七十擔」
		-- （約 3.7–4.3 公噸/公頃），熬糖配方十根出 0.6 公斤（製成率 6%【假設】）→ 6 根/格 ≈ 3.6 公噸糖/公頃
		yield_per_m2 = 6,
		m2_per_seed = 6,      -- 一根截成幾段插幾格。同卷「每甲栽蔗，上園六、七千」→ 約 0.65 株/格；一根截 4 段【假設】
		kc = 1.25,            -- FAO-56 表 12 甘蔗中期
		wilt_days = 30,       -- 【假設】
		overripe_days = 180,  -- 同卷「三年又嫌其老」：放著不砍還能放半年【假設】
		harvest_min_per_m2 = 5, -- 砍、削葉【假設】
		byproduct = { item = "island_items:cane_top", per_m2 = CANE_TOP_PER_M2 },
		stage_zh = { "剛冒出幾支尖尖的青芽", "長到膝蓋高，葉子細長", "比人還高，莖一節一節的，還是青的", "莖又粗又硬，下面的葉子乾了" },
	},
}
local SOIL_CAP_MM = 60      -- 根層能存多少水（壤土約 150 mm/m × 根深 0.4 m）
local SOIL_CAP_SAND_MM = 15 -- 沙地留不住水【假設】
local WATER_REACH = 2       -- 離淡水幾格以內，土一直是濕的（滲水／引水）
local TILL_MIN_PER_M2 = 2   -- 鋤頭整一格幾分鐘＝約 30 m²/小時（印尼人力整地 39 人日/公頃）
local TILL_NO_HOE_FACTOR = 4 -- 沒有鋤頭、用手和樹枝翻土慢幾倍【假設】
local SOW_MIN_PER_M2 = 0.5  -- 撒一格幾分鐘【假設】
island_farm.WATER_REACH = WATER_REACH -- 通則照這個數講「離淡水、離海幾步內」（附錄 G：數字從資料印）
island_farm.TILL_MIN_PER_M2 = TILL_MIN_PER_M2
island_farm.TILL_NO_HOE_FACTOR = TILL_NO_HOE_FACTOR
island_farm.SOW_MIN_PER_M2 = SOW_MIN_PER_M2
island_farm.WATER_REACH = WATER_REACH -- 通則講「離溪水幾步內」「離海幾步內」時印這個數

-- 能整成田的地表 → 土的保水量
local TILLABLE = {
	["island_nodes:grass"] = SOIL_CAP_MM, ["island_nodes:grass_dark"] = SOIL_CAP_MM,
	["island_nodes:dirt"] = SOIL_CAP_MM, ["island_nodes:sand"] = SOIL_CAP_SAND_MM,
	-- 燒過的焦地：土還是原來的土
	["island_nodes:scorched"] = SOIL_CAP_MM, ["island_nodes:scorched_dark"] = SOIL_CAP_MM,
}
local FIELD, FIELD_WET, DEAD = "island_farm:field", "island_farm:field_wet", "island_farm:crop_dead"

-- ------------------------------------------------------------------
-- 節點
-- ------------------------------------------------------------------
for _, v in ipairs({ { FIELD, "island_field.png", "整過的田土" }, { FIELD_WET, "island_field_wet.png", "濕潤的田土" } }) do
	core.register_node(v[1], {
		description = v[3],
		tiles = { v[2], "island_dirt.png", "island_dirt.png" },
		groups = { crumbly = 3, field = 1 },
		_terrain = "field", -- 翻鬆的土不好走（SPEC §3.1）
	})
end

local function crop_node(name, tex, crop, stage)
	core.register_node(name, {
		description = crop and island_farm.CROPS[crop].zh or "枯死的作物",
		drawtype = "plantlike",
		tiles = { tex },
		paramtype = "light",
		sunlight_propagates = true,
		walkable = false,
		buildable_to = false,
		selection_box = { type = "fixed", fixed = { -0.4, -0.5, -0.4, 0.4, 0.3, 0.4 } },
		-- forage：草食動物吃得下去（鹿會來啃田，SPEC §3.6「與人共用同一份資源」）
		groups = { snappy = 3, crop = 1, forage = crop and 1 or 0 },
		drop = "",
		_crop = crop,
		_stage = stage,
		-- 枯死的作物、黃熟後整株乾掉的作物（作物表的 burns_ripe）會燒（SPEC §3.5.4）；還青著的不會
		_fuel = (not crop or (stage == 4 and island_farm.CROPS[crop].burns_ripe)) and "crop" or nil,
	})
end
for crop in pairs(island_farm.CROPS) do
	for stage = 1, 4 do
		crop_node("island_farm:" .. crop .. "_" .. stage, "island_" .. crop .. "_" .. stage .. ".png", crop, stage)
	end
end
crop_node(DEAD, "island_crop_dead.png", nil, 0)

local function is_field(name)
	return name == FIELD or name == FIELD_WET
end
island_farm.is_field = is_field

-- ------------------------------------------------------------------
-- 生長：把「上次算到的那天」到「今天」一天一天補算
-- ------------------------------------------------------------------
local FRESH = { "island_nodes:water_source", "island_nodes:water_flowing" }
local SEA = { "group:sea" }

local function water_within(field_pos, nodes)
	return core.find_node_near(field_pos, WATER_REACH, nodes) ~= nil
end

local function die(pos, why)
	core.swap_node(pos, { name = DEAD })
	core.get_meta(pos):set_string("why", why)
end

-- 補算到現在；回傳目前的節點名
function island_farm.update(pos)
	local node = core.get_node(pos)
	local def = core.registered_nodes[node.name]
	local crop = def and def._crop and island_farm.CROPS[def._crop]
	if not crop then
		return node.name
	end
	local meta = core.get_meta(pos)
	local field_pos = vector.offset(pos, 0, -1, 0)
	local today = math.floor(island_clock.now() / 86400)
	local last = meta:get_int("last")
	if last >= today then
		return node.name
	end
	if water_within(field_pos, SEA) then
		die(pos, "海水的鹽") -- 鹹水滲進根裡（SPEC §3.4）
		return DEAD
	end
	local cap = meta:get_float("cap")
	local bucket = meta:get_float("bucket")
	local growth, stress = meta:get_int("growth"), meta:get_int("stress")
	local dry_run, ripe_days = meta:get_int("dry_run"), meta:get_int("ripe_days")
	local hot_run = meta:get_int("hot_run")
	-- 近水的田一直是濕的（用現在有沒有水，代表這整段日子；改道引水後才看得出差別）
	local irrigated = water_within(field_pos, FRESH)
	local dead_why
	for day = last, today - 1 do
		local info = island_weather.day_info(day)
		bucket = irrigated and cap or math.min(cap, bucket + info.rain)
		local need = info.et0 * crop.kc
		-- 熟了以後是日曆天在算（SPEC §3.5.2「熟了不收，稻 30 天後全沒了」）：
		-- 倒伏落粒跟土裡有沒有水無關，所以缺水的日子也照算
		if growth >= crop.days then
			ripe_days = ripe_days + 1
		end
		-- 怕熱的作物（麥、蘿蔔）：天太熱的日子照樣喝水，可是不長（還沒熟的才算；熟了的只是放著）
		local hot = crop.heat and growth < crop.days and info.temp > crop.heat.above_c
		hot_run = hot and hot_run + 1 or 0
		if bucket >= need then
			bucket = bucket - need
			dry_run = 0
			if hot then
				stress = stress + 1
			elseif growth < crop.days then
				growth = growth + 1
			end
		else
			bucket = 0
			stress = stress + 1
			dry_run = dry_run + 1
		end
		dead_why = (crop.wilt_days and dry_run > crop.wilt_days and "缺水")
			or (crop.overripe_days and ripe_days > crop.overripe_days and "熟過頭")
			or (crop.heat and hot_run > crop.heat.die_days and "天太熱")
		if dead_why then
			break
		end
	end
	-- 死掉的那一格也把算到死那天的數字記下來：不記的話，事後看（island_farm.inspect、觀察者）
	-- 看到的是上一次補算的舊數字，最後那段渴了幾天、熟了幾天都不見了
	meta:set_int("last", today)
	meta:set_float("bucket", bucket)
	meta:set_int("growth", growth)
	meta:set_int("stress", stress)
	meta:set_int("dry_run", dry_run)
	meta:set_int("ripe_days", ripe_days)
	meta:set_int("hot_run", hot_run)
	if dead_why then
		die(pos, dead_why)
		return DEAD
	end
	local frac = growth / crop.days
	local stage = frac >= 1 and 4 or (1 + math.floor(frac * 3))
	local want = "island_farm:" .. def._crop .. "_" .. stage
	if want ~= node.name then
		core.swap_node(pos, { name = want })
	end
	-- 田土的顏色跟著含水量（看得出哪塊田是濕的）
	local fwant = (bucket > cap * 0.5) and FIELD_WET or FIELD
	if core.get_node(field_pos).name ~= fwant and is_field(core.get_node(field_pos).name) then
		core.swap_node(field_pos, { name = fwant })
	end
	return want
end

-- 載入的區塊裡，作物定期補算（畫面上看得到它長）；沒載入的等載入時補
core.register_abm({
	label = "island_farm crop growth",
	nodenames = { "group:crop" },
	interval = 20,
	chance = 1,
	catch_up = false,
	action = function(pos)
		island_farm.update(pos)
	end,
})
core.register_lbm({
	name = "island_farm:catch_up",
	nodenames = { "group:crop" },
	run_at_every_load = true,
	action = function(pos)
		island_farm.update(pos)
	end,
})

-- ------------------------------------------------------------------
-- 世界端的三個操作（誰來做、做多久由 island_actors 決定）
-- ------------------------------------------------------------------

-- 這一格能不能整成田（地表、上面是空的）
function island_farm.can_till(pos)
	return TILLABLE[core.get_node(pos).name] ~= nil
		and core.get_node(vector.offset(pos, 0, 1, 0)).name == "air"
end

function island_farm.till(pos)
	local cap = TILLABLE[core.get_node(pos).name]
	if not cap or core.get_node(vector.offset(pos, 0, 1, 0)).name ~= "air" then
		return false
	end
	core.set_node(pos, { name = FIELD })
	core.get_meta(pos):set_float("cap", cap)
	return true
end

-- 空田（或上面是枯掉的作物）才能種
function island_farm.can_sow(field_pos)
	if not is_field(core.get_node(field_pos).name) then
		return false
	end
	local above = core.get_node(vector.offset(field_pos, 0, 1, 0)).name
	return above == "air" or above == DEAD
end

function island_farm.sow(field_pos, crop_id)
	if not island_farm.CROPS[crop_id] or not island_farm.can_sow(field_pos) then
		return false
	end
	local cap = core.get_meta(field_pos):get_float("cap")
	local pos = vector.offset(field_pos, 0, 1, 0)
	core.set_node(pos, { name = "island_farm:" .. crop_id .. "_1" })
	local meta = core.get_meta(pos)
	meta:set_int("last", math.floor(island_clock.now() / 86400))
	meta:set_float("cap", cap > 0 and cap or SOIL_CAP_MM)
	meta:set_float("bucket", 0)
	return true
end

-- 這一格是不是已經抽薹結子了（熟了沒收、放得夠久；只有表上寫了 bolt 的作物會）
local function bolted(pos, crop)
	return crop.bolt ~= nil and core.get_meta(pos):get_int("ripe_days") >= crop.bolt.after_days
end

-- 收一格：熟了才有東西。回傳 作物id, 收到的東西 { { 物品, 幾個單位（小數） }, ... }；沒熟回傳 nil。
-- 第一樣是主要的收成（作物本身；抽薹結子的是種子），後面是副產物（稻草、蔗梢）
function island_farm.harvest(pos)
	local name = island_farm.update(pos)
	local def = core.registered_nodes[name]
	if name == DEAD then
		core.remove_node(pos)
		return nil
	end
	if not (def and def._crop and def._stage == 4) then
		return nil
	end
	local crop = island_farm.CROPS[def._crop]
	local meta = core.get_meta(pos)
	-- 渴過、熱過的日子長不好：產量按「長得動的日子」比例打折
	local good = 1 - math.min(1, meta:get_int("stress") / crop.days)
	local got = { { crop.product, crop.yield_per_m2 * good } }
	if bolted(pos, crop) then
		got[1] = { crop.bolt.item, crop.bolt.per_m2 * good } -- 根已經空心老掉，收到的是莢裡的子
	end
	if crop.byproduct then
		got[#got + 1] = { crop.byproduct.item, crop.byproduct.per_m2 * good }
	end
	if crop.perennial then
		-- 根留在土裡：回到第一階段從頭長，土裡的水照舊
		core.swap_node(pos, { name = "island_farm:" .. def._crop .. "_1" })
		for _, k in ipairs({ "growth", "stress", "dry_run", "ripe_days", "hot_run" }) do
			meta:set_int(k, 0)
		end
		return def._crop, got
	end
	core.remove_node(pos)
	return def._crop, got
end

-- 給感知快照：附近的田長什麼樣。回傳 { {距離, 位置, 文字}, ... }
function island_farm.look(pos, r)
	local groups = {}
	local function add(key, text, p)
		local g = groups[key]
		local d = vector.distance(pos, p)
		if not g then
			groups[key] = { n = 1, d = d, p = p, text = text }
		else
			g.n = g.n + 1
			if d < g.d then
				g.d, g.p = d, p
			end
		end
	end
	local minp, maxp = vector.offset(pos, -r, -4, -r), vector.offset(pos, r, 4, r)
	for _, p in ipairs(core.find_nodes_in_area(minp, maxp, { "group:crop" })) do
		local name = island_farm.update(p)
		local def = core.registered_nodes[name]
		if name == DEAD then
			add("dead", "枯死的作物", p)
		elseif def and def._crop then
			local crop = island_farm.CROPS[def._crop]
			if bolted(p, crop) then
				add(name .. ":bolt", "田裡的" .. crop.zh .. "：" .. crop.bolt.zh, p)
			else
				add(name, "田裡的" .. crop.zh .. "：" .. crop.stage_zh[def._stage], p)
			end
		end
	end
	for _, p in ipairs(core.find_nodes_in_area(minp, maxp, { "group:field" })) do
		if core.get_node(vector.offset(p, 0, 1, 0)).name == "air" then
			add("empty", "整好的空田", p)
		end
	end
	local out = {}
	for _, g in pairs(groups) do
		-- 多少用詞，不給數字（SPEC §4.2）
		local amount = g.n < 6 and "一小塊" or g.n < 40 and "一塊" or "一大片"
		out[#out + 1] = { g.d, g.p, g.text .. "（" .. amount }
	end
	return out
end

-- 給自動測試與觀察者：這一格作物的內部狀態
function island_farm.inspect(pos)
	island_farm.update(pos)
	local meta = core.get_meta(pos)
	return {
		node = core.get_node(pos).name,
		growth = meta:get_int("growth"), stress = meta:get_int("stress"), ripe_days = meta:get_int("ripe_days"),
		bucket = meta:get_float("bucket"), why = meta:get_string("why"),
	}
end
