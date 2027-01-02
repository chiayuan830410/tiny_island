-- 煉鐵與打鐵（SPEC §4.6.1）：物品、配方、所有可調的數字。規則在 island_actors/smelt.lua。
-- 每個數字的出處與哪些是【假設】：SPEC §4.6.1 與 docs/research_iron.md。
-- 這個檔只有資料和算數，不碰世界（純計算測試也載得進來）。
--
-- 礦石、木炭、皮革、黏土、陶碗由別的檔登記（island_items:iron_ore／copper_ore／gold_ore／
-- charcoal／leather／clay／clay_bowl）；廢鐵、斧頭鋤頭的鐵頭、刀身在 init.lua（工具壞了留下的就是它們）：用得到它們的配方在 island_items.metal_hookup() 裡，
-- 那樣東西登記了才接上；個數照它登記的重量換算，所以一份幾公斤由登記的那一邊決定。

local I = "island_items:"
-- 縮圖：檔名照物品代號（island_item_<代號>.png），有就用；還沒畫的先借 BORROW 寫的那一樣的圖（SPEC §10 物品縮圖）
local BORROW = { slag = "stone", iron_ore_roasted = "iron_ore", iron_ore_crushed = "iron_ore", copper_ore_crushed = "copper_ore",
	iron_hammer = "stone_hammer", iron_tongs = "tongs", iron_pick = "stone_pick" }
local function item(name, desc, stackmax, groups)
	core.register_craftitem(I .. name, {
		description = desc,
		inventory_image = "island_item_" .. (island_items.own_icon(I .. name) and name or BORROW[name] or name) .. ".png",
		stack_max = stackmax or 99,
		groups = groups,
	})
end

-- 物品 ------------------------------------------------------------------
item("iron_bloom", "粗鐵", 60)
item("iron_bar", "鐵料", 99)
item("slag", "爐渣", 20)
item("iron_ore_roasted", "焙燒過的鐵礦", 30)
item("iron_ore_crushed", "鐵礦料", 30)
item("copper_ore_crushed", "銅礦料", 30)
item("copper_ingot", "銅錠", 99)
item("gold_ingot", "金錠", 99)
item("gold_coin", "金幣", 999)
-- 群組值＝同一類工具裡的等級（鐵的取代石頭、木頭的；配方只認群組）
item("bellows", "皮囊風箱", 1, { bellows = 1 })
item("stone_hammer", "石鎚", 1, { hammer = 1 })
item("tongs", "木夾", 1, { tongs = 1 })
item("iron_hammer", "鐵鎚", 1, { hammer = 2 })
item("iron_tongs", "鐵鉗", 1, { tongs = 2 })
item("iron_pick", "鐵鎬", 1, { pick = 3 }) -- 鎬的等級：石 1、銅 2、鐵 3（SPEC §3.5.4）

local IRON_PIECE_KG = 0.1 -- 鐵料、銅錠一小塊（公斤）：對得上一把刀 0.5 kg。廢鐵一塊多重在 init.lua（一兩）
local GOLD_TAEL_KG = 0.0373 -- 庫平一兩（公斤）
local KG = {
	iron_bloom = 0.5, iron_bar = IRON_PIECE_KG, copper_ingot = IRON_PIECE_KG,
	slag = 5,                     -- 一團渣【假設】
	gold_ingot = GOLD_TAEL_KG,    -- 一兩一錠
	gold_coin = GOLD_TAEL_KG / 10, -- 一錢一枚【假設：清代沒有流通的金幣，重量無史料】
	bellows = 3,                  -- 一對皮囊連風管【假設】
	stone_hammer = 13.6,          -- Jenks 1905（Bontoc）：約 30 磅
	tongs = 0.5, iron_hammer = 1.5, iron_tongs = 1.0, iron_pick = 2.0,
	-- 礦料一份多重跟著礦石走（metal_hookup 會照礦石登記的重量改）；這裡是礦石一份 5 公斤、銅礦一份 1 公斤時的值
	iron_ore_roasted = 4.4, iron_ore_crushed = 4.4, copper_ore_crushed = 1,
}
for name, kg in pairs(KG) do
	island_items.KG[I .. name] = kg
end

local USE = {
	iron_bloom = "煉爐裡結出來的海綿狀鐵團，夾著渣；在鍛爐燒打緊實成鐵料才能用",
	iron_bar = "打鐵器的材料",
	scrap_iron = "壞掉的鐵器留下的鐵；可以代替鐵料在鍛爐打成器物，損耗比較少",
	slag = "煉爐裡沒結成鐵的渣；沒有用途",
	iron_ore_roasted = "在柴火上燒過的鐵礦，變紅、變脆；敲碎成鐵礦料",
	iron_ore_crushed = "敲到豆子大的鐵礦，裝進煉爐煉的料",
	copper_ore_crushed = "敲到豆子大的銅礦，裝進煉爐煉的料",
	copper_ingot = "煉爐煉出來的銅",
	gold_ingot = "熔成塊的金；一兩一錠",
	gold_coin = "金打成的小圓片；一錢一枚",
	bellows = "往煉爐、鍛爐裡送風（bellows）；打鐵也要它",
	stone_hammer = "敲礦、開爐、打鐵用的鎚",
	tongs = "打鐵時夾燒紅的鐵",
	iron_hammer = "敲礦、開爐、打鐵用的鎚",
	iron_tongs = "打鐵時夾燒紅的鐵",
	iron_pick = "採礦用",
}
for name, use in pairs(USE) do
	island_items.USE[I .. name] = use
end

-- 磨損（SPEC §4.6 工具磨損表）。石鎚、木夾、風箱的壽命查無，全部【假設】
-- hit_min＝拿來打（attack）揮中一下算多少工時【假設：鐵的比照斧頭 0.1；石鎚、木夾比照鐵的】
local H = 60
for name, w in pairs({
	bellows = { per = "min", life = 300 * H, broken = "風箱的皮裂了，鼓不出風了" },
	stone_hammer = { per = "min", life = 100 * H, hit_min = 0.1, broken = "石鎚的石頭裂成兩半，不能用了" },
	tongs = { per = "min", life = 10 * H, hit_min = 0.1, broken = "木夾的夾口燒焦、斷了，不能用了" },
	iron_hammer = { per = "min", life = 1000 * H, hit_min = 0.1, broken = "鐵鎚的鎚頭裂了，不能用了" },
	iron_tongs = { per = "min", life = 1000 * H, hit_min = 0.1, broken = "鐵鉗的夾口斷了，不能用了" },
	iron_pick = { per = "min", life = 1000 * H, hit_min = 0.1, broken = "鐵鎬的尖磨禿、裂了，不能用了" },
}) do
	island_items.WEAR[I .. name] = w
end

-- 可調的數字 ------------------------------------------------------------
island_items.METAL = {
	reach_m = 3,          -- 爐子要在身邊這麼近（公尺；同「伸手搆得到」）
	dry_days = 3,         -- 煉爐砌好要風乾幾天才能點火（天）【假設：文獻只說必須乾透，一例隔一週】
	bloomery_smelts = 3,  -- 一座煉爐燒得了幾爐（Markewitz 個案 2、3、5 爐取中）
	light_min = 15,       -- 裝爐點火的工時（模擬分鐘）【假設】
	stall_min = 15,       -- 沒有人鼓風連續超過這麼久，渣凍住、這一爐廢了（模擬分鐘）。
	                      -- 文獻 3–5 分鐘；放寬是因為角色想事情的真實秒數在 1 倍速下就是十來個模擬分鐘【假設】
	blow_tick_min = 5,    -- 鼓風每幾分鐘結算一次（模擬分鐘；要比 stall_min 短得多）
	timer_s = 30,         -- 燒著的煉爐每幾個真實秒自己看一次（只是看的頻率；過了多久照世界時鐘）
	slag = I .. "slag",
	forge = {
		light_min = 10,   -- 鍛爐生火的工時（模擬分鐘）【假設】
		burn_h = 8,       -- 生一次火燒多久（模擬小時）【假設】
		fuel_kg = 5,      -- 生一次火用多少木炭（公斤）【假設】
	},
	loss_new = 0.7,       -- 鐵料打成器物剩幾成（《天工開物》〈治鐵〉：新熟鐵「十耗其三」）
	loss_scrap = 0.9,     -- 廢鐵打成器物剩幾成（同上：廢器「十止耗去其一」）
	loss_copper = 0.9,    -- 銅錠打成器物剩幾成【假設：查無，比照廢鐵重鍛】
	reforge_frac = 0.3,   -- 一件鐵器用到報廢，磨掉、崩掉的鐵佔原重幾成【假設】
	bellows_m2 = 2.0,     -- 一對皮囊要多少皮（平方公尺）【假設：兩張山羊大小的皮，各約 1 m²（中張獸皮）】
	roast_loss = 0.12,    -- 褐鐵礦焙燒失重（針鐵礦脫水理論 10.13%、沼鐵礦化驗含水 12.63%）
}
local M = island_items.METAL

-- 哪幾種東西能放進煉爐煉。charge_kg＝一爐的料（公斤），登記了才換算成個數（charge）
--   names        生火時對象裡寫了哪個叫法就是煉這一種
--   preheat_min／blow_min 要鼓多久的風（模擬分鐘）
--   yield_kg     得到多少（公斤，下限～上限；落在哪裡由固定種子決定）
island_items.SMELTS = {
	{
		id = "iron", zh = "煉鐵", names = { "煉鐵", "鐵礦", "粗鐵" },
		-- Markewitz 2012：礦 20–30 kg、30 kg 礦用 100 kg 木炭、預熱 60–90 分；Penn Museum：投料 5 小時＋燒落 1 小時
		charge_kg = { [I .. "iron_ore_crushed"] = 25, [I .. "charcoal"] = 85 },
		preheat_min = 75, blow_min = 360,
		-- 人力鼓風的產率 10–20%（WIRG 10%、Markewitz 人力 15%、Wareham 18–27%）× 25 kg
		yield_kg = { 2.5, 5.0 }, product = I .. "iron_bloom",
	},
	{
		id = "copper", zh = "煉銅", names = { "煉銅", "銅礦", "銅錠" },
		-- Krismer & Tropper 2010：同一類豎爐＋皮囊風箱，孔雀石 1 kg、木炭約 4.5 kg、2 小時 36 分、得銅 425 g；
		-- Ševčík 等 2026 十次合計對礦重 33.7%
		charge_kg = { [I .. "copper_ore_crushed"] = 1, [I .. "charcoal"] = 4.5 },
		preheat_min = 0, blow_min = 156,
		yield_kg = { 0.34, 0.43 }, product = I .. "copper_ingot",
	},
}
function island_items.smelt(id)
	for _, sm in ipairs(island_items.SMELTS) do
		if sm.id == id then
			return sm
		end
	end
end

-- 幾公斤要幾個（進位）；那樣東西還沒登記＝nil
local function n_of(name, kg)
	if not core.registered_items[name] then
		return nil
	end
	return math.max(1, math.ceil(kg / island_items.kg(name) - 1e-9))
end
island_items.metal_n_of = n_of

-- 鍛爐生一次火要的炭（物品 → 個數）；木炭還沒登記＝nil
function island_items.forge_fuel()
	local n = n_of(I .. "charcoal", M.forge.fuel_kg)
	return n and { [I .. "charcoal"] = n }
end

-- 要幾塊 item（鐵料或廢鐵；一塊多重照它登記的）：成品含鐵 kg 公斤，材料剩 keep 成
local function pieces(kg, keep, item)
	return math.ceil(kg / keep / island_items.kg(item or (I .. "iron_bar")) - 1e-9)
end

-- 重打：哪些鐵器能重打、各含多少鐵（公斤）
island_items.REFORGE = {
	kg = {
		[I .. "axe"] = 1.0, [I .. "hoe"] = 1.5, [I .. "knife"] = 0.5,
		[I .. "iron_pick"] = 1.5, [I .. "iron_hammer"] = 1.0, [I .. "iron_tongs"] = 1.0,
	},
	order = { I .. "iron_bar", I .. "charcoal" }, -- 缺料時先講哪一樣
	charcoal_kg = 5, -- 【假設】
	mins = 60,       -- 【假設】
}
-- 重打一件用掉 used 的鐵器要補什麼（物品 → 個數）：磨掉多少補多少，補的鐵照廢器重鍛的損耗算
function island_items.reforge_need(name, used)
	local frac = island_items.wear_frac(name, used)
	local need = { [I .. "iron_bar"] = math.max(1, pieces(island_items.REFORGE.kg[name] * M.reforge_frac * frac, M.loss_scrap)) }
	local c = n_of(I .. "charcoal", island_items.REFORGE.charcoal_kg)
	if c then
		need[I .. "charcoal"] = c
	end
	return need
end

-- 配方 ------------------------------------------------------------------
local R = island_items.RECIPES
local in_hookup = false
local function add(r)
	r.known = true
	r.hooked = in_hookup or nil -- 靠別的檔登記的東西才有的配方：重跑 hookup 時先全部拿掉再照現況加
	R[#R + 1] = r
end

-- 不靠別的檔的東西：現在就加（煉爐、鍛爐、石砧的配方要趕上 crafts.lua 的「拆除得回」核對）
-- 煉爐：Markewitz：內徑 25–30 cm、高 65–75 cm、壁厚 5–10 cm（爐壁約 110 kg），黏土與切碎的草約 1:1，築爐 6 小時
add({ id = "bloomery", zh = "煉爐", also = { "煉鐵爐", "土爐" }, product = "island_nodes:bloomery", count = 1,
	ingredients = { [I .. "dirt_pile"] = 6, [I .. "thatch"] = 3 }, mins = 360, dismantle_mins = 30, in_place = true,
	salvage = { [I .. "dirt_pile"] = 0.5 } }) -- 燒過的爐壁一半成了磚渣
-- 鍛爐：淺爐床、側面進風（Sauder & Williams）；用料與工時查無【假設】
add({ id = "forge", zh = "鍛爐", also = { "打鐵爐" }, product = "island_nodes:forge", count = 1,
	ingredients = { [I .. "stone"] = 4, [I .. "dirt_pile"] = 2 }, mins = 90, dismantle_mins = 30, in_place = true,
	salvage = { [I .. "stone"] = 1 } })
-- 石砧：Jenks 1905「large rocks set solidly in the earth」；幾塊石、多久【假設】
add({ id = "stone_anvil", zh = "石砧", also = { "砧", "鐵砧" }, product = "island_nodes:stone_anvil", count = 1,
	ingredients = { [I .. "stone"] = 6 }, mins = 60, dismantle_mins = 30, in_place = true,
	salvage = { [I .. "stone"] = 1 } })
-- 石鎚：Jenks 1905：石鎚雙木柄用藤條綁；工時【假設】
add({ id = "stone_hammer", zh = "石鎚", also = { "石槌", "鎚" }, product = I .. "stone_hammer", count = 1,
	ingredients = { [I .. "stone"] = 1, [I .. "handle"] = 2, [I .. "rattan"] = 1 }, mins = 60 })
-- 木夾：沒有文獻【假設】
add({ id = "tongs", zh = "木夾", also = { "夾子" }, product = I .. "tongs", count = 1,
	ingredients = { [I .. "branches"] = 2, [I .. "rattan"] = 1 }, tool_group = "blade", mins = 30 })
-- 裝柄：打出來的斧刃、鋤刃、刀身就是工具壞了留下的那種鐵頭，裝柄走同一條「換柄」配方（crafts.lua）
-- 開爐：結果看爐子（smelt.lua）；工時【假設】
add({ id = "open_furnace", zh = "開爐", also = { "敲開煉爐", "取鐵", "粗鐵", "銅錠" }, special = "open_furnace",
	under = I .. "iron_bloom", ingredients = {}, tool_group = "hammer", mins = 30,
	near_zh = "身邊要有火熄了的煉爐", note = "得到什麼看那一爐：煉成了是粗鐵或銅錠，沒煉成是爐渣和沒燒到的料" })

-- 打鐵的那一套：燒著的鍛爐、石砧、風箱、鎚、夾
local function smith(r)
	r.tool_group = "hammer"
	r.tools = { "tongs", "bellows" }
	r.near_node, r.near_zh = "island_nodes:forge_lit", "身邊要有燒著的鍛爐"
	r.near_also, r.near_also_zh = "group:anvil", "身邊要有石砧"
	return r
end

-- 打成的器物。kg＝成品含鐵（公斤）；工時與耗炭查無，全部【假設】。
-- count＝一次打出幾個（沒寫＝1）；handle＝要幾支木柄；extra＝另外要的材料（物品 → 個數；那樣東西登記了才接上）；
-- metal＝用哪一種金屬打（沒寫＝鐵：鐵料、廢鐵各一條配方）。別的檔可以往這張表加列（arms.lua：劍、箭鏃、盔甲）
local WARES = {
	{ id = "knife_blade", zh = "刀身", kg = 0.5, charcoal_kg = 5, mins = 120 },
	{ id = "axe_head", zh = "斧刃", also = { "斧身" }, kg = 1.0, charcoal_kg = 10, mins = 240 },
	{ id = "hoe_head", zh = "鋤刃", also = { "鋤身" }, kg = 1.5, charcoal_kg = 10, mins = 240 },
	{ id = "iron_pick", zh = "鐵鎬", also = { "鎬" }, kg = 1.5, charcoal_kg = 10, mins = 240, handle = 1 },
	{ id = "iron_hammer", zh = "鐵鎚", kg = 1.0, charcoal_kg = 5, mins = 180, handle = 1 },
	{ id = "iron_tongs", zh = "鐵鉗", kg = 1.0, charcoal_kg = 5, mins = 180 },
}
island_items.METAL_WARES = WARES

-- 用得到別的檔登記的東西的配方：那樣東西在了才接上。可以重跑（同一條換掉，不重複）
function island_items.metal_hookup()
	for i = #R, 1, -1 do
		if R[i].hooked then
			table.remove(R, i)
		end
	end
	in_hookup = true
	local has = function(name)
		return core.registered_items[I .. name] ~= nil
	end
	local C = I .. "charcoal"

	-- 一爐的料換算成個數
	for _, sm in ipairs(island_items.SMELTS) do
		local charge, ok = {}, true
		for name, kg in pairs(sm.charge_kg) do
			charge[name] = n_of(name, kg)
			ok = ok and charge[name] ~= nil
		end
		sm.charge = ok and charge or nil
	end

	if has("iron_ore") then
		-- 礦料跟著礦石一份的重量走：焙燒少掉水分，敲碎不增不減
		local ore_kg = island_items.kg(I .. "iron_ore")
		island_items.KG[I .. "iron_ore_roasted"] = ore_kg * (1 - M.roast_loss)
		island_items.KG[I .. "iron_ore_crushed"] = ore_kg * (1 - M.roast_loss)
		local iron = island_items.smelt("iron")
		iron.charge = nil
		local n = n_of(I .. "iron_ore_crushed", iron.charge_kg[I .. "iron_ore_crushed"])
		if has("charcoal") then
			iron.charge = { [I .. "iron_ore_crushed"] = n, [C] = n_of(C, iron.charge_kg[C]) }
		end
		-- 焙燒：一次一爐的量。柴火上燒 3 小時（Vahlberg）到 10 小時（Thiele），取 6 小時；
		-- 柴與礦約 1:1【假設：只有兩筆弱數字 0.8:1、1:1】
		add({ id = "roast_iron_ore", zh = "焙燒鐵礦", also = { "焙燒", "燒礦" }, product = I .. "iron_ore_roasted", count = n,
			ingredients = { [I .. "iron_ore"] = n, [I .. "log"] = math.ceil(n * ore_kg / island_items.kg(I .. "log") - 1e-9) },
			mins = 360, near_node = "group:fire", near_zh = "附近要有燒著的火", ground = true })
		-- 敲碎：焙燒後敲到約 10 mm（WIRG、Cleere、Thiele、Sauder）；工時【假設：每公斤約 5 分鐘】
		add({ id = "crush_iron_ore", zh = "鐵礦料", also = { "敲碎鐵礦", "敲礦" }, product = I .. "iron_ore_crushed", count = n,
			ingredients = { [I .. "iron_ore_roasted"] = n }, tool_group = "hammer", mins = 120, ground = true })
	end

	if has("copper_ore") then
		-- 氧化銅礦不用焙燒，敲碎就能入爐（Krismer & Tropper 2010）；工時【假設：每公斤約 5 分鐘】
		island_items.KG[I .. "copper_ore_crushed"] = island_items.kg(I .. "copper_ore")
		local copper = island_items.smelt("copper")
		copper.charge = nil
		if has("charcoal") then
			copper.charge = { [I .. "copper_ore_crushed"] = n_of(I .. "copper_ore_crushed", copper.charge_kg[I .. "copper_ore_crushed"]),
				[C] = n_of(C, copper.charge_kg[C]) }
		end
		add({ id = "crush_copper_ore", zh = "銅礦料", also = { "敲碎銅礦" }, product = I .. "copper_ore_crushed", count = 1,
			ingredients = { [I .. "copper_ore"] = 1 }, tool_group = "hammer",
			mins = math.max(5, math.floor(island_items.kg(I .. "copper_ore") * 5 + 0.5)) })
	end

	if has("leather") then
		-- Harries & Heer 1993：整張皮筒狀剝下、一個腿孔接風管、開口縫兩根木條當活門，成對使用；工時【假設】
		-- 皮要鞣過的皮革，張數照面積算（M.bellows_m2 ÷ 一張皮革的面積）
		add({ id = "bellows", zh = "皮囊風箱", also = { "風箱" }, product = I .. "bellows", count = 1,
			ingredients = { [I .. "leather"] = math.ceil(M.bellows_m2 / island_items.RAWHIDE_M2 - 1e-9),
				[I .. "bamboo_pole"] = 1, [I .. "branches"] = 2, [I .. "rope"] = 1 },
			tool_group = "blade", mins = 240 })
	end

	if has("clay") then
		-- 有黏土就用黏土砌（爐壁約 110 kg；結果跟土堆砌的一樣【假設】）
		add({ id = "bloomery_clay", zh = "煉爐", product = "island_nodes:bloomery", count = 1,
			ingredients = { [I .. "clay"] = n_of(I .. "clay", 110), [I .. "thatch"] = 3 }, mins = 360, dismantle_mins = 30, in_place = true,
			salvage = {} })
	end

	if has("charcoal") then
		-- 這條路的材料（焙燒、敲碎、鍛實、打器物）放在腳邊的地上也算（SPEC §4.6.1 步驟表）：
		-- 一件要十公斤上下的木炭，加上十幾公斤的石鎚，全揹在身上會超過拿得動的上限
		-- 鍛實：Crew 1991 鐵條約為粗鐵團的 50%；Sauder & Williams 2002 約 9.5 kg 炭／kg 粗鐵、鍛打 9.76 人時／kg 鐵條
		add(smith({ id = "iron_bar", zh = "鐵料", also = { "鍛實" }, product = I .. "iron_bar", count = 5,
			ingredients = { [I .. "iron_bloom"] = 2, [C] = n_of(C, 10) }, mins = 300, ground = true }))
		local SOURCES = {
			iron = { { "iron_bar", M.loss_new, "" }, { "scrap_iron", M.loss_scrap, "_scrap" } },
			copper = { { "copper_ingot", M.loss_copper, "" } },
		}
		for _, w in ipairs(WARES) do
			local ready = has(w.id)
			for name in pairs(w.extra or {}) do
				ready = ready and core.registered_items[name] ~= nil
			end
			for _, src in ipairs(ready and SOURCES[w.metal or "iron"] or {}) do
				local ing = { [I .. src[1]] = pieces(w.kg, src[2], I .. src[1]), [C] = n_of(C, w.charcoal_kg) }
				if w.handle then
					ing[I .. "handle"] = w.handle
				end
				for name, n in pairs(w.extra or {}) do
					ing[name] = n
				end
				add(smith({ id = w.id .. src[3], zh = w.zh, also = w.also, product = I .. w.id, count = w.count or 1,
					ingredients = ing, mins = w.mins, ground = true }))
			end
		end
		-- 重打：要補多少鐵看那一件磨掉多少（island_items.reforge_need）
		add(smith({ id = "reforge", zh = "重打", also = { "修鐵器", "回爐" }, special = "reforge",
			under = I .. "iron_bar", ingredients = {}, mins = island_items.REFORGE.mins,
			note = "把磨耗了的鐵器（斧頭、鋤頭、刀、鐵鎬、鐵鎚、鐵鉗）補上鐵重打，打完跟新的一樣；要重打的那一件也寫在 with；"
				.. "要鐵料（用得越舊補越多，快壞的斧頭補 4 小塊）和木炭" }))
		-- 熔金：《天工開物》〈黃金〉砂金「先淘洗後冶煉而成顆塊」、熔後無折耗；坩堝以陶碗頂替、工時與耗炭【假設】
		if has("gold_ore") and has("clay_bowl") then
			local r = smith({ id = "gold_ingot", zh = "金錠", also = { "熔金" }, product = I .. "gold_ingot", count = 1,
				ingredients = { [I .. "gold_ore"] = n_of(I .. "gold_ore", GOLD_TAEL_KG), [C] = n_of(C, 5) }, mins = 60 })
			r.tool_group, r.tools, r.tool = nil, { "tongs", "bellows" }, I .. "clay_bowl"
			r.near_also, r.near_also_zh = nil, nil
			add(r)
		end
	end
	-- 金幣：一兩打成十枚一錢的【假設】
	add({ id = "gold_coin", zh = "金幣", product = I .. "gold_coin", count = 10,
		ingredients = { [I .. "gold_ingot"] = 1 }, tool_group = "hammer", mins = 60,
		near_node = "group:anvil", near_zh = "身邊要有石砧" })

	-- 通則裡爐子那幾條：全部從上面的數字印，不另外寫一份
	local function hours(min)
		return (string.format("%.1f", min / 60):gsub("%.0$", "")) .. " 個小時"
	end
	local function short(name)
		return (core.registered_items[name].description:gsub("（.*）", ""))
	end
	local lines = {}
	for _, sm in ipairs(island_items.SMELTS) do
		if sm.charge then
			local names, parts = {}, {}
			for name in pairs(sm.charge) do
				names[#names + 1] = name
			end
			table.sort(names)
			for _, name in ipairs(names) do
				parts[#parts + 1] = short(name) .. "×" .. sm.charge[name]
			end
			local unit = island_items.kg(sm.product)
			lines[#lines + 1] = ("%s一爐的料是%s，共要鼓風 %s，敲開得%s %d 到 %d 個"):format(sm.zh, table.concat(parts, "＋"),
				hours(sm.preheat_min + sm.blow_min), short(sm.product),
				math.floor(sm.yield_kg[1] / unit + 0.5), math.floor(sm.yield_kg[2] / unit + 0.5))
		end
	end
	island_items.USE["island_nodes:bloomery"] = ("把礦煉成金屬的爐子。砌好要風乾 %d 天，泥沒乾透就生火，爐壁會裂、爐子就毀了"
		.. "；生火（start_fire，target 寫煉爐的編號）的時候一爐的料要在手上或腳邊的地上，會一次裝進爐裡"
		.. "%s；火生起來以後要拿皮囊風箱對著它鼓風（bellows），只有有人在鼓風的時間才算數"
		.. "；沒有人鼓風連續超過 %d 分鐘，爐裡的渣就凍住，這一爐廢了；露天遇到雨會被澆熄，也是廢了"
		.. "；風鼓夠了火會自己落下去，再拿鎚敲開（craft，做法「開爐」）；廢了的一爐敲開只有爐渣和沒燒到的料"
		.. "；一座煉爐燒 %d 爐，爐壁就燒穿了"):format(M.dry_days,
		#lines > 0 and ("；" .. table.concat(lines, "；")) or "", M.stall_min, M.bloomery_smelts)
	local fuel = island_items.forge_fuel()
	island_items.USE["island_nodes:forge"] = "打鐵的爐子"
		.. (fuel and ("。生火（start_fire，target 寫鍛爐的編號）用木炭×" .. fuel[C] .. "，燒 " .. hours(M.forge.burn_h * 60) .. "；露天遇到雨會被澆熄") or "")
		.. "；打鐵要它燒著，身邊還要有石砧，手上要有鎚、夾、皮囊風箱"
	island_items.USE["island_nodes:stone_anvil"] = "打鐵的時候墊在底下的大石頭"
	-- 構件的重量＝砌它用掉的材料
	for _, id in ipairs({ "bloomery", "forge", "stone_anvil" }) do
		for _, r in ipairs(R) do
			if r.id == id then
				local kg = 0
				for name, n in pairs(r.ingredients) do
					kg = kg + island_items.kg(name) * n
				end
				island_items.KG[r.product] = kg
			end
		end
	end
	in_hookup = false
	for _, fn in ipairs(island_items.on_recipes_changed) do
		fn()
	end
end
island_items.metal_hookup()
core.register_on_mods_loaded(island_items.metal_hookup)
