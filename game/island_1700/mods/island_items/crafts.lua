-- 配方表（SPEC §4.3.1、D30）：封閉表、查表裁定、模型不參與。
-- 配方＝無序材料組合＋工具（＋之後的工作場所）。內容取自史實工藝，
-- 絕不借用任何現成遊戲的配方。known=true＝時代工藝，開局人人會。
-- mins＝做一個要多久（模擬分鐘；SPEC §5 世界只有一個時鐘）。
-- 哪些工時有文獻、哪些是【假設】：SPEC §4.5「構件工時」表。
-- in_place=true＝就地砌的東西：對象要帶方位，做完直接立在那一格（不經過手上），
-- 腳邊地上的材料也算數（SPEC §4.3.1）。
-- salvage＝構件拆下來每種材料得回幾成（0～1，單位：比例；沒寫的材料＝0，收不回來）。
-- 得回個數＝用量 × 比例，無條件捨去。每一種構件都必須寫；出處在 SPEC §4.5「拆除得回」表。
-- 常用的兩種理由：綁的繩拆的時候割斷（收不回來）；竹竿、石塊、沒燒過的土拆了還能再用。

island_items.RECIPES = {
	{
		id = "sharp_bamboo",
		zh = "削尖的竹竿",
		product = "island_items:sharp_bamboo", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 1 },
		tool = "island_items:knife",
		mins = 36, -- 要做多久（模擬分鐘）
		known = true,
	},
	{
		-- 竹筒（SPEC §3.5.1、附錄 C）：在竹節下方砍斷、留竹節當底。竹竿 1 m、節間約 30 cm → 三節三個；
		-- 一個約 10 分鐘【假設：工時查無】
		id = "bamboo_tube",
		zh = "竹筒",
		also = { "竹水筒" },
		product = "island_items:bamboo_tube_empty", count = 3,
		ingredients = { ["island_items:bamboo_pole"] = 1 },
		tool_group = "blade", -- 刀、鐵斧、石斧都行
		mins = 36,
		known = true,
	},
	{
		id = "handle",
		zh = "木柄",
		product = "island_items:handle", count = 1,
		ingredients = { ["island_items:branches"] = 2 },
		tool = "island_items:knife",
		mins = 30,
		known = true,
	},
	{
		id = "stone_axe",
		zh = "石斧",
		product = "island_items:stone_axe", count = 1,
		-- 石斧＝尖石綁上木柄（繩綁紮，消耗）
		ingredients = { ["island_items:handle"] = 1, ["island_items:sharp_stone"] = 1,
			["island_items:rope"] = 1 },
		mins = 48,
		known = true,
	},
	{
		id = "stone_pick",
		zh = "石鎬",
		product = "island_items:stone_pick", count = 1,
		ingredients = { ["island_items:handle"] = 1, ["island_items:sharp_stone"] = 1,
			["island_items:rope"] = 1 },
		mins = 48,
		known = true,
	},
	{
		id = "stone_sword",
		zh = "石劍",
		product = "island_items:stone_sword", count = 1,
		ingredients = { ["island_items:handle"] = 1, ["island_items:sharp_stone"] = 2,
			["island_items:rope"] = 1 },
		mins = 54,
		known = true,
	},
	{
		id = "wooden_post",
		zh = "木柱",
		product = "island_nodes:wooden_post", count = 1,
		ingredients = { ["island_items:log"] = 1 },
		tool_group = "axe", -- 鐵斧、石斧都行
		mins = 42,
		-- 木柱就是一段削過的原木，拆下來還是一段木料（削的工夫不算回來）
		salvage = { ["island_items:log"] = 1 },
		known = true,
	},
	{
		id = "bamboo_wall",
		zh = "竹牆片",
		also = { "竹牆" },
		product = "island_nodes:bamboo_wall", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 4, ["island_items:rope"] = 1 },
		mins = 54,
		salvage = { ["island_items:bamboo_pole"] = 1 }, -- 繩割斷了
		known = true,
	},
	{
		id = "bamboo_roof",
		zh = "竹頂片",
		also = { "竹頂", "屋頂" },
		product = "island_nodes:bamboo_roof", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 3, ["island_items:rope"] = 1 },
		mins = 48,
		salvage = { ["island_items:bamboo_pole"] = 1 }, -- 繩割斷了
		known = true,
	},
	{
		id = "mortar",
		zh = "木臼",
		product = "island_items:mortar", count = 1,
		-- 一段原木鑿出凹槽，連同一根杵
		ingredients = { ["island_items:log"] = 1 },
		tool_group = "axe",
		mins = 60,
		known = true,
	},
	{
		id = "rammer",
		zh = "夯具",
		also = { "夯杵", "模板" },
		product = "island_items:rammer", count = 1,
		-- 一段原木劈成夾土的模板和一根杵【假設：用料、工時查無】
		ingredients = { ["island_items:log"] = 1 },
		tool_group = "axe",
		mins = 60,
		known = true,
	},
	{
		id = "hull_rice",
		zh = "舂米",
		also = { "去殼", "脫殼", "碾米", "舂成米" },
		product = "island_items:rice", count = 4,
		-- 稻穀舂去殼得糙米，重量約剩八成【假設：碾糙率查無定值，附錄 E】
		ingredients = { ["island_items:paddy"] = 5 },
		tool_group = "mortar",
		mins = 48,
		known = true,
	},
	{
		id = "roast_sweet_potato",
		zh = "烤地瓜",
		product = "island_items:sweet_potato_cooked", count = 1,
		ingredients = { ["island_items:sweet_potato"] = 1 },
		mins = 30,
		known = true,
		near_node = "group:fire",
		near_zh = "附近要有燒著的火",
	},
	{
		id = "roast_fish",
		zh = "烤魚",
		product = "island_items:fish_cooked", count = 1,
		ingredients = { ["island_items:fish_raw"] = 1 },
		mins = 24,
		known = true,
		near_node = "group:fire",
		near_zh = "附近要有燒著的火",
	},
	{
		id = "roast_venison",
		zh = "烤鹿肉",
		also = { "熟鹿肉" },
		product = "island_items:venison_cooked", count = 1,
		ingredients = { ["island_items:venison_raw"] = 1 },
		mins = 24,
		known = true,
		near_node = "group:fire", -- 場所條件：要在火邊
		near_zh = "附近要有燒著的火",
	},
}

for _, r in ipairs({
	{ id = "twine_fiber", zh = "搓繩", also = { "繩子", "搓繩子" }, product = "island_items:rope", count = 1,
		ingredients = { ["island_items:fiber"] = 3 }, mins = 72 }, -- 三束纖維搓一捆【假設：搓繩速度查無】
	{ id = "twine_rattan", zh = "藤繩", product = "island_items:rope", count = 1,
		ingredients = { ["island_items:rattan"] = 2 }, mins = 36 },
	{ id = "knap", zh = "打石", also = { "尖石", "敲石", "打製石器" }, product = "island_items:sharp_stone", count = 1,
		ingredients = { ["island_items:stone"] = 2 }, mins = 108 }, -- 一塊當錘、一塊敲出刃【假設：1–2 小時/件】
	-- 茅草頂、土牆的工時照研究文件的建議值 0.5 人日/m²（一人日 8 小時【假設】→ 一格 240 模擬分鐘）。
	-- 這個數本身也是【假設】：文獻查不到台灣的工時，茅草頂只有英國造價反推的 0.6–1.75 人日/m²（可信度低）
	{ id = "thatch_roof", zh = "茅草頂", product = "island_nodes:thatch_roof", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 2, ["island_items:thatch"] = 4, ["island_items:rope"] = 1 }, mins = 240,
		salvage = { ["island_items:bamboo_pole"] = 1 } }, -- 鋪過的茅草拆下來就散了、繩割斷了
	{ id = "bamboo_fence", zh = "竹籬", also = { "籬笆", "圍籬", "竹籬笆" }, product = "island_nodes:bamboo_fence", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 2 }, mins = 36, -- 【假設：工時查無】
		salvage = { ["island_items:bamboo_pole"] = 1 } }, -- 插在地上的竹竿拔起來還是竹竿
	-- 竹框編上茅草的門（「織蓬為門」）【假設：用料、工時查無】
	{ id = "door", zh = "竹門", also = { "門", "草門", "門板" }, product = "island_nodes:door", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 2, ["island_items:thatch"] = 2, ["island_items:rope"] = 1 }, mins = 54,
		salvage = { ["island_items:bamboo_pole"] = 1 } }, -- 編進去的茅草拆了就散、繩割斷了
	-- 三塊石支鍋、縫用泥糊（「泥以上或用石甃」）【假設：工時查無】
	{ id = "stove", zh = "灶", also = { "爐灶", "石灶", "土灶", "爐子" }, product = "island_nodes:stove", count = 1,
		ingredients = { ["island_items:stone"] = 3, ["island_items:dirt_pile"] = 1 }, mins = 72, in_place = true,
		salvage = { ["island_items:stone"] = 1 } }, -- 糊縫的泥被火燒過變質、碎了跟灰混在一起，不算一擔土
	{ id = "earth_wall", zh = "土牆", also = { "土埆", "夾泥牆" }, product = "island_nodes:earth_wall", count = 1,
		ingredients = { ["island_items:dirt_pile"] = 2, ["island_items:thatch"] = 1 }, mins = 240, in_place = true,
		salvage = { ["island_items:dirt_pile"] = 1 } }, -- 泥敲碎了能再和；和進去的草挑不回成捆的茅草
	-- 夯土：手工 4 人組一天 12–15 m² 牆面（約 3.5 m²/人日）；一人日算 8 小時【假設】→ 一格約 137 模擬分鐘。
	-- 用土比土牆多：鬆土夯實後體積縮小【假設：3 擔】
	{ id = "rammed_earth_wall", zh = "夯土牆", also = { "版築", "夯土" }, product = "island_nodes:rammed_earth_wall", count = 1,
		ingredients = { ["island_items:dirt_pile"] = 3 }, tool_group = "rammer", mins = 137, in_place = true,
		salvage = { ["island_items:dirt_pile"] = 1 } }, -- 沒加石灰的夯土拆了土可以再用
	-- 石塊乾砌：工時查無，用 0.5 人日/m²【假設】→ 一格 240 模擬分鐘；用幾塊石也是【假設】
	{ id = "stone_wall", zh = "石砌牆", also = { "石牆", "石垣", "砌石" }, product = "island_nodes:stone_wall", count = 1,
		ingredients = { ["island_items:stone"] = 8 }, mins = 240, in_place = true,
		salvage = { ["island_items:stone"] = 1 } }, -- 乾砌沒有灰漿，石頭拆不壞
	{ id = "roast_taro", zh = "烤芋頭", also = { "熟芋頭" }, product = "island_items:taro_cooked", count = 1,
		ingredients = { ["island_items:taro"] = 1 }, mins = 36,
		near_node = "group:fire", near_zh = "附近要有燒著的火" },
}) do
	r.known = true
	island_items.RECIPES[#island_items.RECIPES + 1] = r
end

-- 各種肉在火邊烤熟（一種肉一條，從肉的資料表產生）
for _, m in ipairs(island_items.MEATS) do
	island_items.RECIPES[#island_items.RECIPES + 1] = {
		id = "roast_" .. m.id,
		zh = "烤" .. m.zh,
		also = { "熟" .. m.zh },
		product = "island_items:" .. m.id .. "_cooked", count = 1,
		ingredients = { ["island_items:" .. m.id .. "_raw"] = 1 },
		mins = 24,
		known = true,
		near_node = "group:fire",
		near_zh = "附近要有燒著的火",
	}
end

-- 燒開水（SPEC §3.5.1、附錄 E）：放得上火的容器，裡面有幾格生水就各一條（同名，do_craft 挑身上湊得齊的那一條）。
-- 三石灶燒開 5 L 約 27–38 分鐘 → 每公升約 6 模擬分鐘（配方的 mins 跟其他配方一樣是模擬分鐘）
local BOIL_MIN_PER_L = 6
for _, c in ipairs(island_items.WATER_CONTAINERS) do
	if c.on_fire then
		for n = 1, c.steps do
			local l = island_items.WATER_ITEM[c.raw[n]].l
			island_items.RECIPES[#island_items.RECIPES + 1] = {
				id = c.empty:gsub("^island_items:", "") .. "_boil_" .. n,
				zh = "燒開水",
				also = { "燒開", "燒水", "煮開水", "煮水", "煮沸" },
				product = c.boiled[n], count = 1,
				ingredients = { [c.raw[n]] = 1 },
				mins = BOIL_MIN_PER_L * l,
				known = true,
				near_node = "group:fire", -- 營火、灶裡的火都行（跟其他火邊配方一樣）
				near_zh = "附近要有燒著的火",
			}
		end
	end
end

-- ------------------------------------------------------------------
-- 煎鹽（SPEC §3.4、附錄 B）：在海邊架鍋、生火，一鍋一鍋舀海水煎到乾，結出連苦滷一起的粗鹽。
-- 鍋裡的海水拿著走就灑（§3.5.1 開口的容器），所以火要生在海邊、就地舀、就地煎。
-- 要煎幾公升、多久、多少柴，全部從下面這幾個數算，不另外寫死：
-- ------------------------------------------------------------------
local SEAWATER_SALT_G_PER_L = 35  -- 一公升海水煎乾得幾克（鹽度 35 g/kg，附錄 B；連苦滷全部結出來）
local WATER_HEAT_KJ_PER_L = 306   -- 一公升水從約 27 °C 燒到滾（4.19 kJ/kg·K × 73 K）
local WATER_EVAP_KJ_PER_L = 2257  -- 一公升水在 100 °C 煮乾（汽化熱）
-- 火給鍋的有效熱：跟燒開水同一個數（每公升 BOIL_MIN_PER_L 分鐘燒到滾）→ 約 0.85 kW
local FIRE_KJ_PER_MIN = WATER_HEAT_KJ_PER_L / BOIL_MIN_PER_L
local SALT_MIN_PER_L = (WATER_HEAT_KJ_PER_L + WATER_EVAP_KJ_PER_L) / FIRE_KJ_PER_MIN -- 約 50 分鐘
local salt_kg = island_items.kg("island_items:salt_crude")
local sea_l = salt_kg * 1000 / SEAWATER_SALT_G_PER_L -- 一斤粗鹽要煎幾公升海水（約 17 L）
local salt_mins = math.floor(sea_l * SALT_MIN_PER_L + 0.5)
-- 要添幾根柴：火一直燒著，照營火一根柴燒多久算（§3.5.1；營火一根 6 小時）
local campfire_burn_min = core.registered_nodes["island_nodes:campfire"]._burn_s / 60
island_items.RECIPES[#island_items.RECIPES + 1] = {
	id = "boil_salt",
	zh = "煎鹽",
	also = { "煮鹽", "煮海水", "煎海水", "熬鹽", "製鹽" },
	product = "island_items:salt_crude", count = 1,
	ingredients = { ["island_items:branches"] = math.ceil(salt_mins / campfire_burn_min) },
	tool_group = "boil_pot", -- 空的鐵鍋；陶鍋有了就接上（下面）
	mins = salt_mins,
	known = true,
	near_node = "group:fire", near_zh = "附近要有燒著的火",
	also_near = { node = "group:sea", zh = "身邊要有海水（火生在海邊，就地舀海水）" },
	sea_l = sea_l, -- 通則講「一斤要煎約幾公升海水」用
}

-- ------------------------------------------------------------------
-- 醃魚、醃肉（SPEC §3.5.1）：鹽比魚肉約 1:4（ICAR 乾醃：中大型魚 1:3～1:4，取 1:4）。
-- 船上的鹽、島上煎的粗鹽都能醃；一種生的東西一條，從 SALTABLE 產生。烤鹹魚肉＝烤熟，跟烤生的得到同一樣東西
-- ------------------------------------------------------------------
local SALT_PER_FOOD_KG = 1 / 4 -- 一公斤魚肉抹多少公斤鹽
local SALTING_MIN = 30         -- 抹鹽、一層層疊進去要多久（模擬分鐘）【假設】；醃透要一兩天，沒算
for _, salt in ipairs({ "island_items:salt", "island_items:salt_crude" }) do
	for _, s in ipairs(island_items.SALTABLE) do
		local n = math.floor(island_items.kg(salt) / SALT_PER_FOOD_KG / island_items.kg(s.raw) + 1e-9)
		island_items.RECIPES[#island_items.RECIPES + 1] = {
			id = "salt_" .. s.id .. (salt == "island_items:salt" and "" or "_crude"),
			zh = "醃" .. s.zh:gsub("^鹹", ""),
			also = { s.zh },
			product = s.name, count = n,
			ingredients = { [salt] = 1, [s.raw] = n },
			mins = SALTING_MIN,
			known = true,
		}
	end
end
do
	local cooked = {}
	for _, r in ipairs(island_items.RECIPES) do
		if r.near_node == "group:fire" and r.id:find("^roast_") then
			cooked[next(r.ingredients)] = r
		end
	end
	for _, s in ipairs(island_items.SALTABLE) do
		local r = cooked[s.raw]
		if r then
			island_items.RECIPES[#island_items.RECIPES + 1] = {
				id = "roast_" .. s.id, zh = "烤" .. s.zh, product = r.product, count = 1,
				ingredients = { [s.name] = 1 }, mins = r.mins, known = true,
				near_node = "group:fire", near_zh = "附近要有燒著的火",
			}
		end
	end
end

-- ------------------------------------------------------------------
-- 燒石灰（SPEC §3.5.1、附錄 B）：貝殼或珊瑚石壓在柴堆上，就地堆成一堆、用火石點著，露天燒。
-- 堆好就走得開：火堆自己燒（island_nodes:lime_heap），燒完原地留下石灰；露天被雨澆熄留下原來的殼。
-- ------------------------------------------------------------------
island_items.LIME = {
	heap_kg = 6,          -- 一堆燒多少公斤殼【假設：一個人一次堆得起來的量】
	wood_per_kg = 1,      -- 每公斤殼要幾公斤柴。窯：斯里蘭卡珊瑚窯 0.75–1.5 t 柴燒 1.5–3 t 珊瑚（0.5）；
	                      -- 露天堆燒散熱多【假設：取窯的兩倍】
	caco3 = 0.95,         -- 殼裡碳酸鈣的比例（蚵殼 98% 以上，珊瑚約 97%；取 0.95 扣泥沙）
	slaked_per_caco3 = 74 / 100, -- 碳酸鈣 100 → 生石灰 56 → 灑水化開成熟石灰 74（分子量比）
	burn_h = 30,          -- 要燒多久（模擬小時）：蚵殼要約 30 小時高溫才燒透（Old House Journal，轉述）
	build_min = 60,       -- 堆一堆要多久（模擬分鐘）【假設】
}
local L = island_items.LIME
local lime_n = math.floor(L.heap_kg * L.caco3 * L.slaked_per_caco3 / island_items.kg("island_items:lime") + 1e-9)
local wood_n = math.ceil(L.heap_kg * L.wood_per_kg / island_items.kg("island_items:branches") - 1e-9)
for _, stock in ipairs({ "island_items:shell", "island_items:coral_stone" }) do
	local n = math.ceil(L.heap_kg / island_items.kg(stock) - 1e-9)
	island_items.RECIPES[#island_items.RECIPES + 1] = {
		id = "lime_heap_" .. stock:gsub("^island_items:", ""),
		zh = "燒石灰",
		also = { "石灰堆", "燒蚵殼灰", "燒蚵灰", "燒灰" }, -- 不收「石灰」：那是燒成的東西，通則查「石灰」要查到石灰本身
		product = "island_nodes:lime_heap", count = 1,
		ingredients = { [stock] = n, ["island_items:branches"] = wood_n },
		tool = "island_items:flint_steel", -- 點火
		mins = L.build_min,
		in_place = true,
		known = true,
		-- 堆好就點著：燒多久、燒完留下什麼、被雨澆熄留下什麼
		on_built = function(pos)
			island_nodes.light_heap(pos, L.burn_h * 3600, { "island_items:lime " .. lime_n }, { stock .. " " .. n })
		end,
		burn_h = L.burn_h, yields = { "island_items:lime", lime_n }, -- 通則用
	}
	island_items.KG["island_nodes:lime_heap"] = L.heap_kg + wood_n * island_items.kg("island_items:branches")
end

-- 三合土牆（SPEC §4.5）：土裡拌石灰夯實。石灰占一成重量【假設：現代石灰改良土 3–8%，三合土比例查無定值】
local LIME_WALL_FRAC = 0.1
local wall_dirt = 3 -- 跟夯土牆一樣三擔土
local wall_lime = math.ceil(wall_dirt * island_items.kg("island_items:dirt_pile") * LIME_WALL_FRAC
	/ island_items.kg("island_items:lime") - 1e-9)
island_items.RECIPES[#island_items.RECIPES + 1] = {
	id = "lime_earth_wall", zh = "三合土牆", also = { "三合土", "灰土牆" },
	product = "island_nodes:lime_earth_wall", count = 1,
	ingredients = { ["island_items:dirt_pile"] = wall_dirt, ["island_items:lime"] = wall_lime },
	tool_group = "rammer", mins = 137, in_place = true, known = true, -- 工時跟夯土牆一樣【假設】
	-- 三合土硬結了，敲下來多是碎塊，三擔只有一擔還能當土再用【假設：比例查無】；石灰已經跟土黏成一體，收不回來
	salvage = { ["island_items:dirt_pile"] = 1 / 3 },
}
island_items.KG["island_nodes:lime_earth_wall"] = wall_dirt * island_items.kg("island_items:dirt_pile")
	+ wall_lime * island_items.kg("island_items:lime")

-- 通則裡講的數字跟上面的資料是同一份
island_items.USE["island_nodes:lime_heap"] = ("貝殼或珊瑚石壓在柴堆上點著的火堆，堆好就自己燒，約燒 %d 個小時；"
	.. "燒完原地留下石灰 %d 斤；露天被雨澆熄的話，殼還沒燒透，留下的是原來的殼，柴燒掉了；燒著的時候跟營火一樣是火")
	:format(L.burn_h, lime_n)
island_items.USE["island_items:salt_crude"] = ("海邊架鍋把海水煎乾結出來的鹽，連苦滷一起，發苦、容易受潮；一斤要煎約 %d 公升海水；"
	.. "抹在生魚、生肉上可以醃起來（craft）"):format(math.floor(sea_l + 0.5))

-- ------------------------------------------------------------------
-- 拆除得回（SPEC §4.5「拆除得回」）：照配方的 salvage 比例算好，填進每個構件方塊的 _salvage、_salvage_lost。
-- 拆（island_actors）和被雨沖垮（island_weather）都讀這兩個欄位，同一份資料。
-- ------------------------------------------------------------------
local function by_product(name)
	for _, r in ipairs(island_items.RECIPES) do
		if r.product == name then
			return r
		end
	end
end

-- 一條配方拆下來得回什麼：got＝{ { 物品, 幾個 }, ... }；lost＝{ { 物品, 用了幾個, 剩幾個 }, ... }（照物品名排序，結果固定）
function island_items.salvage_of(r)
	local names = {}
	for name in pairs(r.ingredients) do
		names[#names + 1] = name
	end
	table.sort(names)
	local got, lost = {}, {}
	for _, name in ipairs(names) do
		local used = r.ingredients[name]
		local back = math.floor(used * (r.salvage[name] or 0) + 1e-9) -- 無條件捨去（1e-9 只擋浮點誤差）
		if back > 0 then
			got[#got + 1] = { name, back }
		end
		if back < used then
			lost[#lost + 1] = { name, used, back }
		end
	end
	return got, lost
end

local parts = {}
for name, def in pairs(core.registered_nodes) do
	if def.groups and (def.groups.buildpart or 0) > 0 then
		parts[#parts + 1] = name
	end
end
table.sort(parts)
for _, name in ipairs(parts) do
	local def = core.registered_nodes[name]
	local r = by_product(def._same_part or name)
	assert(r, "構件 " .. name .. " 沒有配方，算不出拆下來得回什麼")
	assert(r.salvage, "構件 " .. name .. " 的配方沒寫 salvage（拆下來每種材料得回幾成）")
	for item, rate in pairs(r.salvage) do
		assert(r.ingredients[item] and rate >= 0 and rate <= 1, "構件 " .. name .. " 的 salvage 寫錯：" .. item)
	end
	local got, lost = island_items.salvage_of(r)
	core.override_item(name, { _salvage = got, _salvage_lost = lost })
end

-- 講成一句話：「竹竿×4；繩子收不回來」（拆除的回報、通則共用）
local function zh(name)
	local d = core.registered_items[name]
	return ((d and d.description or name):gsub("（.*）", ""))
end
function island_items.salvage_zh(node_name)
	local def = core.registered_nodes[node_name]
	local got = {}
	for _, g in ipairs(def._salvage or {}) do
		got[#got + 1] = zh(g[1]) .. "×" .. g[2]
	end
	local s = #got > 0 and table.concat(got, "、") or "什麼都沒有"
	local gone, part = {}, {}
	for _, l in ipairs(def._salvage_lost or {}) do
		if l[3] == 0 then
			gone[#gone + 1] = zh(l[1])
		else
			part[#part + 1] = zh(l[1]) .. "只剩 " .. l[3] .. " 個能用"
		end
	end
	if #gone > 0 then
		s = s .. "；" .. table.concat(gone, "、") .. "收不回來"
	end
	if #part > 0 then
		s = s .. "；" .. table.concat(part, "、")
	end
	return s
end

-- 陶鍋（黏土與陶的任務）有了就能煎鹽：等全部 mod 載完再看，它註冊在哪個檔都接得上
core.register_on_mods_loaded(function()
	local pot = core.registered_items["island_items:clay_pot"]
	if pot then
		local groups = table.copy(pot.groups or {})
		groups.boil_pot = 1
		core.override_item("island_items:clay_pot", { groups = groups })
	end
end)
