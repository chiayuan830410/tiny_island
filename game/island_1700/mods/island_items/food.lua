-- 食物與農牧的東西（SPEC §3.5.1「食物」、§3.5.2、§3.6；數字出處與【假設】見附錄 C「作物表」「食物表」）。
-- 一樣東西一列資料：物品、重量、怎麼吃、放得了幾天、怎麼做，全部從這個檔的幾張表產生，
-- 不在別處一樣一樣寫。init.lua 原本就有的食物（飯、肉、魚、地瓜……）留在原處，這裡只補它們的保存天數。

local JIN_KG = 0.6        -- 一斤幾公斤
local TUBE_L = 1.0        -- 一個竹筒裝幾公升（SPEC §3.5.1 容器表）
local TUBE_EMPTY = "island_items:bamboo_tube_empty"
local TUBE_EMPTY_KG = island_items.KG[TUBE_EMPTY]
local MEAT_RAW_KG = island_items.KG["island_items:venison_raw"] -- 一塊生肉（各種肉都一樣重）
local ILL_COOKED, ILL_RAW_PLANT = 0.005, 0.02 -- 吃一份病倒的機會，跟 init.lua 食物表同一組數：熟食、生的蔬果

-- ------------------------------------------------------------------
-- 新東西。欄位：
--   id／zh      物品 id（island_items:<id>）與中文名
--   kg          一個單位的重量（公斤）
--   stack       一疊最多幾個
--   tex         縮圖（還沒有自己的圖，先借哪一張；要畫的列在開發回報）
--   use         通則的一句用法（只講它是什麼、拿它做某個動作會怎樣）
--   eat         能直接吃才有：{ kcal＝一個單位的熱量, ill_p＝吃一份病倒的機會（SPEC §4.1）, water_l＝同時補多少水,
--               done＝吃完的回報, leaves＝吃完手上留下的東西（裝奶、裝酒的竹筒）,
--               order＝沒指名要吃什麼時排在哪："cooked" 熟食那一段｜沒寫＝排在生肉生魚前面 }
--   keep_days   室溫放得了幾天（見下面 KEEP_DAYS 的說明）
--   strike      拿來打的屬性（strike.lua 的 STRIKE 一筆；len＝長度公尺【假設】）；沒寫＝軟的，打不傷人
-- 熱量（kcal/100 g）：全麥麵粉 332、白蘿蔔 18、西瓜 30、南瓜 26、甘蔗汁 74、水牛奶 97、山羊奶 69（USDA FoodData Central）；
-- 烏糖 369（臺灣食品成分資料庫，轉引自 docs/research_plants_crafts.md）；雞蛋沿用 init.lua 的 46 大卡一顆。
-- ------------------------------------------------------------------
local WATERMELON_KG, WATERMELON_EDIBLE, WATERMELON_SLICES = 4, 0.6, 8 -- 一顆重、可食比例、切幾片【假設：查無】
local PUMPKIN_KG, PUMPKIN_EDIBLE, PUMPKIN_PARTS = 3, 0.75, 4          -- 《諸羅縣志》「圓者或至六、七斤」是大的；取 3 公斤【假設】
local CANE_KG, CANE_JUICE_FRAC = 1.0, 0.5 -- 一根蔗莖多重、嚼得出幾成的汁【假設：查無】
local SUGAR_LUMP_KG = 0.1                 -- 烏糖一塊
local FLATBREAD_PER_JIN = 4               -- 一斤麵粉烙幾張餅【假設】
local CAKE_PARTS = 6                      -- 一籠蒸糕切幾塊【假設】
local FLOUR_KCAL = math.floor(332 * JIN_KG * 10 + 0.5)          -- 一斤全麥麵粉
local SUGAR_KCAL = math.floor(369 * SUGAR_LUMP_KG * 10 + 0.5)   -- 一塊烏糖
local EGG_KCAL = 46
local CAKE_FLOUR, CAKE_SUGAR, CAKE_EGGS = 1, 2, 4               -- 一籠蒸糕的用料【假設：配比查無】
local WINE_RICE_KCAL = 2100 -- 一斤糙米（SPEC 附錄 E）
local WINE_TUBES = 2        -- 一斤米嚼了裝兩筒（米加水才裝得下）【假設】
local WINE_KEEP = 0.9       -- 發過之後還剩幾成熱量【假設：未蒸餾米酒的熱量查無】
local DRY_WEIGHT_FRAC = 1 / 3 -- 肉曬乾剩幾成重（現代瘦肉乾約三分之一，Wikipedia "Jerky"；傳統做法查無）
local ILL_DRIED = 0.05        -- 曬乾的生肉生魚，吃一份病倒的機會【假設：介於生與熟之間】

local function slice_kcal(kg, edible, parts, kcal100)
	return math.floor(kg * edible / parts * kcal100 * 10 + 0.5)
end

island_items.FOODSTUFF = {
	-- 田裡的
	{ id = "wheat", zh = "小麥（一斤裝）", kg = JIN_KG, stack = 99, tex = "paddy", keep_days = 365,
		use = "麥子的種子，撒在整好的田裡（sow）；舂成麵粉才能做成吃的" },
	{ id = "flour", zh = "麵粉（一斤裝）", kg = JIN_KG, stack = 99, tex = "rice", keep_days = 60,
		use = "小麥舂出來的粉；要做成麵餅、蒸糕才能吃" },
	{ id = "flatbread", zh = "麵餅", kg = 0.2, stack = 30, tex = "cooked_rice", keep_days = 3,
		eat = { kcal = math.floor(FLOUR_KCAL / FLATBREAD_PER_JIN + 0.5), ill_p = ILL_COOKED, order = "cooked",
			done = "吃了一張麵餅" } },
	{ id = "radish", zh = "蘿蔔（一斤裝）", kg = JIN_KG, stack = 99, tex = "sweet_potato", keep_days = 7,
		use = "田裡種出來的菜頭；生的就能吃，水多、不頂餓",
		eat = { kcal = math.floor(18 * JIN_KG * 10 + 0.5), ill_p = ILL_RAW_PLANT, water_l = 0.5,
			done = "啃了一斤生蘿蔔，水多、不頂餓" } },
	{ id = "radish_seed", zh = "蘿蔔子（一把）", kg = 0.05, stack = 99, tex = "paddy", keep_days = 365,
		use = "蘿蔔的種子，撒在整好的田裡（sow）；蘿蔔熟了不收、留在田裡等它開花結莢，才收得到子" },
	{ id = "watermelon", zh = "西瓜（一顆）", kg = WATERMELON_KG, stack = 10, tex = "fruit", keep_days = 14, strike = { len = 0.25 },
		use = "能種在整好的田裡（sow，剖一顆取子）；用刀或斧頭切成片才好吃" },
	{ id = "watermelon_slice", zh = "西瓜片", kg = WATERMELON_KG * WATERMELON_EDIBLE / WATERMELON_SLICES, stack = 30,
		tex = "fruit", keep_days = 1,
		eat = { kcal = slice_kcal(WATERMELON_KG, WATERMELON_EDIBLE, WATERMELON_SLICES, 30), ill_p = ILL_RAW_PLANT,
			water_l = 0.25, done = "吃了一片西瓜，很解渴" } },
	{ id = "pumpkin", zh = "金瓜（一顆）", kg = PUMPKIN_KG, stack = 10, tex = "fruit", keep_days = 90, strike = { len = 0.25 },
		use = "南瓜。能種在整好的田裡（sow，剖一顆取子）；生的不能吃，要在火邊煨熟" },
	{ id = "pumpkin_cooked", zh = "熟金瓜（一份）", kg = PUMPKIN_KG * PUMPKIN_EDIBLE / PUMPKIN_PARTS, stack = 30,
		tex = "sweet_potato_cooked", keep_days = 1,
		eat = { kcal = slice_kcal(PUMPKIN_KG, PUMPKIN_EDIBLE, PUMPKIN_PARTS, 26), ill_p = ILL_COOKED, order = "cooked",
			done = "吃了一份煨熟的金瓜" } },
	{ id = "sugarcane", zh = "甘蔗（一根）", kg = CANE_KG, stack = 60, tex = "bamboo_pole", keep_days = 14, strike = { len = 1.5 },
		use = "能種在整好的田裡（sow，截成幾段插下去）；可以直接嚼；熬了變成烏糖",
		eat = { kcal = math.floor(CANE_KG * CANE_JUICE_FRAC * 74 * 10 + 0.5), ill_p = ILL_RAW_PLANT,
			water_l = 0.4, done = "嚼了一根甘蔗，滿嘴甜汁" } },
	{ id = "brown_sugar", zh = "烏糖（一塊）", kg = SUGAR_LUMP_KG, stack = 99, tex = "salt", keep_days = 365,
		eat = { kcal = SUGAR_KCAL, ill_p = ILL_COOKED, done = "吃了一塊烏糖" } },
	{ id = "steamed_cake", zh = "蒸糕（一塊）", kg = 0.2, stack = 30, tex = "cooked_rice", keep_days = 2,
		eat = { kcal = math.floor((CAKE_FLOUR * FLOUR_KCAL + CAKE_SUGAR * SUGAR_KCAL + CAKE_EGGS * EGG_KCAL) / CAKE_PARTS + 0.5),
			ill_p = ILL_COOKED, order = "cooked", done = "吃了一塊蒸糕" } },
	{ id = "egg_cooked", zh = "熟雞蛋", kg = 0.04, stack = 60, tex = "fruit", keep_days = 2,
		eat = { kcal = EGG_KCAL, ill_p = ILL_COOKED, order = "cooked", done = "吃了一顆熟雞蛋" } },
	-- 收成時順帶得到的：草料
	{ id = "rice_straw", zh = "稻草（一捆）", kg = 3, stack = 30, tex = "branches",
		use = "收稻剩下的稈；放在牛羊身邊的地上，牠會吃" },
	{ id = "cane_top", zh = "蔗梢（一捆）", kg = 3, stack = 30, tex = "branches",
		use = "收甘蔗砍下來的蔗尾和葉；放在牛羊身邊的地上，牠會吃" },
	-- 裝在竹筒裡的：喝完竹筒還在
	{ id = "bamboo_tube_buffalo_milk", zh = "牛奶（一竹筒）", kg = TUBE_EMPTY_KG + TUBE_L * 1.03, stack = 10, tex = "bamboo_pole",
		keep_days = 0.5,
		eat = { kcal = math.floor(97 * TUBE_L * 1.03 * 10 + 0.5), ill_p = ILL_RAW_PLANT, water_l = 0.85,
			leaves = TUBE_EMPTY, done = "喝了一筒牛奶" } },
	{ id = "bamboo_tube_goat_milk", zh = "羊奶（一竹筒）", kg = TUBE_EMPTY_KG + TUBE_L * 1.03, stack = 10, tex = "bamboo_pole",
		keep_days = 0.5,
		eat = { kcal = math.floor(69 * TUBE_L * 1.03 * 10 + 0.5), ill_p = ILL_RAW_PLANT, water_l = 0.85,
			leaves = TUBE_EMPTY, done = "喝了一筒羊奶" } },
	{ id = "bamboo_tube_wine", zh = "酒（一竹筒）", kg = TUBE_EMPTY_KG + TUBE_L, stack = 10, tex = "bamboo_pole", keep_days = 7,
		eat = { kcal = math.floor(WINE_RICE_KCAL * WINE_KEEP / WINE_TUBES + 0.5), ill_p = ILL_COOKED, water_l = 0.6,
			leaves = TUBE_EMPTY, done = "喝了一筒酒，又酸又甜，帶著酒氣" } },
}

-- 曬得成乾的生肉生魚 → 曬好的那一樣。從肉的資料表產生，各種肉一樣的做法
local DRIED = { { raw = "island_items:fish_raw", id = "fish_dried", zh = "魚乾", meat_zh = "魚", kcal = 330 } }
do
	local meats = { { id = "venison", zh = "鹿肉", kcal = 550 } }
	for _, m in ipairs(island_items.MEATS) do
		meats[#meats + 1] = { id = m.id, zh = m.zh, kcal = math.floor(m.kcal100 * MEAT_RAW_KG * 10 + 0.5) }
	end
	for _, m in ipairs(meats) do
		DRIED[#DRIED + 1] = { raw = "island_items:" .. m.id .. "_raw", id = m.id .. "_jerky",
			zh = m.zh .. "脯（一塊）", meat_zh = m.zh, kcal = m.kcal }
	end
end
for _, d in ipairs(DRIED) do
	-- 曬乾只少了水：熱量跟那一塊生的一樣，重量剩三分之一
	island_items.FOODSTUFF[#island_items.FOODSTUFF + 1] = { id = d.id, zh = d.zh, stack = 60, tex = "venison_cooked",
		kg = island_items.KG[d.raw] * DRY_WEIGHT_FRAC, keep_days = 60,
		eat = { kcal = d.kcal, ill_p = ILL_DRIED, done = "嚼了一塊" .. d.zh:gsub("（.*）", "") .. "，又乾又硬" } }
end

-- 室溫放得了幾天（天）。**目前沒有任何規則讀這張表**：東西還不會壞（SPEC §3.5.1「腐壞還沒做」），
-- 這一欄先把資料備齊，等腐壞的機制來接。全部是【假設】：2027-01-01 查過，沒有查到熱帶室溫下各樣食物保存天數的文獻，
-- 數字只分得出「當天、幾天、幾週、幾個月」的量級。原本就有的食物也補在這裡，整張表才齊。
island_items.KEEP_DAYS = {
	["island_items:cooked_rice"] = 1, ["island_items:fish_raw"] = 1, ["island_items:fish_cooked"] = 1,
	["island_items:venison_raw"] = 1, ["island_items:venison_cooked"] = 2,
	["island_items:sweet_potato"] = 60, ["island_items:sweet_potato_cooked"] = 2,
	["island_items:taro"] = 30, ["island_items:taro_cooked"] = 2,
	["island_items:fruit"] = 5, ["island_items:coconut"] = 60, ["island_items:pandanus_fruit"] = 7,
	["island_items:terminalia_nut"] = 180, ["island_items:peanut"] = 180, ["island_items:egg"] = 14,
	["island_items:rice"] = 180, ["island_items:paddy"] = 365, ["island_items:salt"] = 3650,
}
-- 別處加的食物（粥、苦楝子、鹽醃的、發臭的）一起補齊，整張食物表才每一樣都有【一律假設】
local SALTED_KEEP_DAYS = 30 -- 鹽醃的魚肉【假設：查無熱帶室溫下的天數】
for _, f in ipairs(island_items.FOOD) do
	if f.spoiled then
		island_items.KEEP_DAYS[f.name] = 0 -- 已經壞了
	end
end
for _, sa in ipairs(island_items.SALTABLE) do
	island_items.KEEP_DAYS["island_items:" .. sa.id] = SALTED_KEEP_DAYS
end
for _, name in ipairs({ "island_items:congee", "island_items:congee_thick" }) do
	island_items.KEEP_DAYS[name] = 1 -- 同熟飯
end
island_items.KEEP_DAYS["island_items:melia_fruit"] = 5 -- 同刺莓
for _, m in ipairs(island_items.MEATS) do
	island_items.KEEP_DAYS["island_items:" .. m.id .. "_raw"] = 1
	island_items.KEEP_DAYS["island_items:" .. m.id .. "_cooked"] = 2
end

-- 食物表的先後：熟食排在最前面那一段；其餘排在「生吃容易鬧肚子」的東西（生肉生魚）前面
local RISKY_ILL_P = 0.1
local function add_food(f, order)
	local list = island_items.FOOD
	local at = #list + 1
	if order == "cooked" then
		at = 2
	else
		for i, e in ipairs(list) do
			if (e.ill_p or 0) >= RISKY_ILL_P then
				at = i
				break
			end
		end
	end
	table.insert(list, at, f)
end

for _, s in ipairs(island_items.FOODSTUFF) do
	local name = "island_items:" .. s.id
	island_items.item(s.id, s.zh, s.tex, s.stack)
	island_items.KG[name] = s.kg
	island_items.KEEP_DAYS[name] = s.keep_days
	island_items.USE[name] = s.use
	if s.strike then
		island_items.STRIKE[name] = s.strike
	else
		island_items.SOFT[name] = true
	end
	if s.eat then
		add_food({ name = name, kcal = s.eat.kcal, ill_p = s.eat.ill_p, water_l = s.eat.water_l,
			leaves = s.eat.leaves, done = s.eat.done }, s.eat.order)
	end
end

-- 牲口的奶（SPEC §3.6「擠奶」）：哪一種牲口的奶、用什麼裝、裝滿是哪一樣物品。
-- 牲口那一邊（一天擠得到多少、擠得了幾天）在 island_animals 的物種表
island_items.MILK = {
	buffalo = { zh = "牛奶", item = "island_items:bamboo_tube_buffalo_milk", vessel = TUBE_EMPTY, vessel_l = TUBE_L },
	goat = { zh = "羊奶", item = "island_items:bamboo_tube_goat_milk", vessel = TUBE_EMPTY, vessel_l = TUBE_L },
}
for _, m in pairs(island_items.MILK) do
	island_items.USE[m.item] = "從生過小的母畜身上擠來的（gather，對象寫「" .. m.zh .. "」，身上要有空竹筒）；喝完竹筒還在"
end
island_items.USE["island_items:bamboo_tube_wine"] = "米嚼過、裝在竹筒裡放幾天發成的；喝完竹筒還在"

-- 鍋（熬糖、蒸糕、烙餅用）＝容器表上放得上火的那幾種（鐵鍋、陶鍋；配方寫 tool_group = "on_fire"）

-- ------------------------------------------------------------------
-- 做法（配方表的一部分；crafts.lua 把這一份接到 island_items.RECIPES 後面）。
-- 火邊的一律寫 fire = true，下面統一補上場所條件。工時沒有文獻的都是【假設】。
-- ------------------------------------------------------------------
local SUGAR_CANES, SUGAR_LUMPS = 10, 6 -- 十根蔗（10 公斤）熬 6 塊（0.6 公斤）：製成率約 6%，由方志的每甲糖產量反推（SPEC 附錄 C）
island_items.FOOD_RECIPES = {
	-- 《臺灣府志》（蔣志）：小麥「可磨作麵粉者」。石磨要鐵鑿鑿石，島上還做不出來；先用舂的【假設：木臼舂麥成粉查無文獻】
	{ id = "mill_wheat", zh = "舂麥", also = { "磨麥", "磨麵粉", "舂麵粉", "磨粉" }, product = "island_items:flour", count = 2,
		ingredients = { ["island_items:wheat"] = 2 }, tool_group = "mortar", mins = 90 },
	{ id = "flatbread", zh = "烙麵餅", also = { "烙餅", "麵餅", "餅" }, product = "island_items:flatbread", count = FLATBREAD_PER_JIN,
		ingredients = { ["island_items:flour"] = 1 }, tool_group = "on_fire", mins = 40, fire = true },
	-- 《臺海使槎錄》卷三：蔗車「夾取其汁」、「煎成，置槽糟內，用木棍頻攪至冷，便為烏糖」。
	-- 島上沒有牛拉的石車：用木臼把蔗舂碎擠汁【假設】，鍋裡熬
	{ id = "boil_sugar", zh = "熬糖", also = { "煮糖", "煎糖", "熬烏糖", "製糖", "烏糖", "黑糖", "糖" },
		product = "island_items:brown_sugar", count = SUGAR_LUMPS,
		ingredients = { ["island_items:sugarcane"] = SUGAR_CANES }, tool_group = "on_fire", tools = { "mortar" },
		mins = 180, fire = true },
	-- 《諸羅縣志》卷十：「歲時糅粉為糰、粽、糕、粿之屬」
	{ id = "steamed_cake", zh = "蒸糕", also = { "雞蛋糕", "糕" }, product = "island_items:steamed_cake", count = CAKE_PARTS,
		ingredients = { ["island_items:flour"] = CAKE_FLOUR, ["island_items:brown_sugar"] = CAKE_SUGAR,
			["island_items:egg"] = CAKE_EGGS }, tool_group = "on_fire", mins = 60, fire = true },
	{ id = "roast_egg", zh = "煨雞蛋", also = { "烤雞蛋", "煮雞蛋", "烤蛋", "煮蛋", "熟蛋" }, product = "island_items:egg_cooked", count = 1,
		ingredients = { ["island_items:egg"] = 1 }, mins = 10, fire = true },
	-- 《臺海使槎錄》卷七：「土番日食薯芋、黍秫、金瓜」；做法比照芋薯「置芋灰中」煨熟
	{ id = "roast_pumpkin", zh = "煨金瓜", also = { "烤金瓜", "煮金瓜", "熟金瓜", "烤南瓜", "煮南瓜" },
		product = "island_items:pumpkin_cooked", count = PUMPKIN_PARTS,
		ingredients = { ["island_items:pumpkin"] = 1 }, mins = 60, fire = true },
	{ id = "slice_watermelon", zh = "切西瓜", also = { "剖西瓜", "西瓜片" }, product = "island_items:watermelon_slice",
		count = WATERMELON_SLICES, ingredients = { ["island_items:watermelon"] = 1 }, tool_group = "blade", mins = 5 },
}

-- ------------------------------------------------------------------
-- 放著等的加工（SPEC §3.5.1「放著等的加工」）：東西就地擺下去，放夠日子才成；方塊由 island_nodes 管。
-- 每一列＝一種擺法：配方（就地擺的那一刻用掉什麼）＋放幾天＋好了之後收下來得到什麼。
-- ------------------------------------------------------------------
local WINE_DAYS = 4      -- 《裨海紀遊》卷下：「數日成酒」→ 取 4 天【假設】
local DRY_DAYS = 3       -- 曬成乾要幾個沒下雨的日子【假設：傳統日曬天數查無】
local DRY_RAIN_MM = 5    -- 當天雨量超過這麼多，那一天不算數（毫米）【假設】
local RACK_PIECES, RACK_POLES = 6, 3 -- 一個曬架掛幾塊、用幾根竹竿【假設】
local TAKE_MIN = 30      -- 收下來、拆掉要多久（模擬分鐘）：跟其他構件拆一件同一個數（SPEC §4.5「拆除得回」）
local PROCESSES = {
	-- 《裨海紀遊》卷下：「其釀法，聚男女老幼共嚼米，納筒中，數日成酒，飲時入清泉和之。」
	{ id = "wine_tubes", zh = "釀著酒的竹筒", measure = "堆", days = WINE_DAYS,
		waiting_zh = "還在發", done_zh = "發好了，聞得到酒氣", take_zh = "把發好的酒收了起來",
		box = { -0.3, -0.5, -0.15, 0.3, -0.05, 0.15 }, tile = "island_bamboo_wall.png",
		yields = { { "island_items:bamboo_tube_wine", WINE_TUBES } },
		recipe = { id = "chew_wine", zh = "釀酒", also = { "嚼酒", "嚼米", "做酒", "米酒", "酒" },
			ingredients = { ["island_items:rice"] = 1, [TUBE_EMPTY] = WINE_TUBES }, mins = 90, dismantle_mins = TAKE_MIN,
			salvage = { [TUBE_EMPTY] = 1 } } }, -- 還沒發好就收：竹筒拿得回來，嚼過的米不算米了
}
for _, d in ipairs(DRIED) do
	local short = d.zh:gsub("（.*）", "")
	-- 《東番記》：「取其餘肉，離而腊之」；《臺海使槎錄》卷三：「漬肉為脯」
	PROCESSES[#PROCESSES + 1] = { id = "drying_" .. d.id, zh = "掛著" .. d.meat_zh .. "的曬架", measure = "座",
		days = DRY_DAYS, dry_mm = DRY_RAIN_MM,
		waiting_zh = "還沒乾", done_zh = "曬乾了", take_zh = "把曬好的" .. short .. "收了下來",
		box = { -0.5, -0.5, -0.1, 0.5, 0.5, 0.1 }, tile = "island_bamboo_wall.png^[opacity:170",
		yields = { { "island_items:" .. d.id, RACK_PIECES }, { "island_items:bamboo_pole", RACK_POLES } },
		recipe = { id = "dry_" .. d.id, zh = "曬" .. short, also = { short, d.meat_zh .. "乾", "曬" .. d.meat_zh },
			ingredients = { [d.raw] = RACK_PIECES, ["island_items:bamboo_pole"] = RACK_POLES }, mins = 60, dismantle_mins = TAKE_MIN,
			-- 還沒乾就拆：竹竿、肉都拿得回來（還是生的）
			salvage = { [d.raw] = 1, ["island_items:bamboo_pole"] = 1 } } }
end
island_items.PROCESSES = PROCESSES
for _, p in ipairs(PROCESSES) do
	island_nodes.register_process(p.id, p)
	local r = p.recipe
	r.product, r.count, r.in_place = "island_nodes:" .. p.id, 1, true
	island_items.FOOD_RECIPES[#island_items.FOOD_RECIPES + 1] = r
	island_items.KG[r.product] = 1 -- 就地擺的，拿不起來；這個數只給通則印
	local got = {}
	for _, y in ipairs(p.yields) do
		got[#got + 1] = (core.registered_items[y[1]].description:gsub("（.*）", "")) .. "×" .. y[2]
	end
	island_items.USE[r.product] = ("就地擺著等的東西：放滿 %d %s才成；成了之後拿（pick_up）得到%s；還沒成就拿，只拿得回一部分材料")
		:format(p.days, p.dry_mm and "個沒下雨的日子" or "天", table.concat(got, "、"))
end

for _, r in ipairs(island_items.FOOD_RECIPES) do
	r.known = true
	if r.fire then
		r.near_node, r.near_zh = "group:fire", "附近要有燒著的火"
	end
end
