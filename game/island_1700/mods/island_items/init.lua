-- island_items：世界上存在的「物」。每一件都能躺在地上被看見、被撿走
--（掉落物用引擎內建的 item entity）。工具用了會磨損：wear.lua。

island_items = {}

local function item(name, desc, tex, stackmax, groups)
	core.register_craftitem("island_items:" .. name, {
		description = desc,
		inventory_image = "island_item_" .. tex .. ".png",
		stack_max = stackmax or 1,
		groups = groups,
	})
end

-- 工具（不可疊）。groups.axe＝能當斧頭用（屬性用資料定義，不比名字）；
-- groups.blade＝有刃、砍得斷一根竹（刀和斧都行，配方寫 tool_group = "blade"）；
-- groups.carve＝削得動木頭和竹（刀、尖石；木柄、削尖的竹竿、火鑽）；
-- groups.steel＝鐵器，敲石英迸得出點得著火絨的火星（取火表 IGNITERS 的 with_group）
item("axe", "斧頭", "axe", 1, { axe = 1, blade = 1, steel = 1 })
item("stone_axe", "石斧", "stone_axe", 1, { axe = 1, blade = 1 })
item("stone_pick", "石鎬", "stone_pick", 1, { pick = 1 })
item("stone_sword", "石劍", "stone_sword", 1, { weapon = 2 }) -- 群組值＝殺傷力
item("hoe", "鋤頭", "hoe", 1, { hoe = 1 })
item("iron_pot", "鐵鍋", "pot")
item("knife", "刀", "knife", 1, { weapon = 1, blade = 1, carve = 1, steel = 1 }) -- 短刃：能傷人獸，不如石劍
item("flint_steel", "火石", "flint")
item("waterskin_empty", "水囊（空）", "skin_empty")
item("waterskin_full", "水囊（滿）", "skin_full")
item("fishing_net", "漁網", "net", 1, { net = 1 })
item("god_statue", "神像", "statue")

-- 材料與糧（可疊；1 個＝1 份，份量定義見 SPEC）
item("rice", "米（一斤裝）", "rice", 99)
item("cooked_rice", "熟飯（一餐）", "cooked_rice", 20)
item("log", "原木", "log", 10)
item("branches", "枝柴", "branches", 30)
item("charred_wood", "殘柴（燒剩的一截）", "branches", 60)
-- 能當柴燒的東西（SPEC §3.5.1 火堆）。frac＝燒得了「一根完好枝柴燒到熄」的幾分之幾；
-- 順序＝生火沒指名用哪一種時先拿哪一種。
-- 竹竿：能燒（SPEC §3.5.1，2027-01-01 加）；燒多久沒有文獻，暫與枝柴相同【假設】
-- 枯枝：樹下撿的一把細枝，重量是枝柴的一半，燒一半的時間【假設：細枝其實燒得更快，沒有數字】
island_items.FUEL = {
	{ name = island_nodes.FIRE.whole_item, frac = 1 },
	{ name = "island_items:deadwood", frac = 0.5 },
	{ name = "island_items:bamboo_pole", frac = 1 },
	{ name = island_nodes.FIRE.stub_item, frac = island_nodes.FIRE.stub_frac },
}
item("bamboo_pole", "竹竿", "bamboo", 20)
item("fruit", "野果", "fruit", 30)
item("salt", "鹽（一斤裝）", "salt", 99)
item("cloth", "布", "cloth", 20)
item("rope", "繩子", "rope", 20)

-- 加工產物（配方見 crafts.lua；品質欄位之後接 §4.6）
item("sharp_bamboo", "削尖的竹竿", "sharp_bamboo", 10, { spear = 1 }) -- 能當魚叉
item("bamboo_tube_empty", "竹筒（空）", "bamboo", 10)
item("bamboo_tube_full", "竹筒（滿）", "bamboo", 10)
item("handle", "木柄", "handle", 10)
item("sharp_stone", "尖石", "sharp_stone", 10, { carve = 1 })
item("venison_raw", "生鹿肉（一塊）", "venison_raw", 60)
item("venison_cooked", "熟鹿肉（一塊）", "venison_cooked", 60)
item("dirt_pile", "土堆", "dirt_pile", 30)

-- 生產鏈（SPEC §3.5 農耕、§4.3 捕魚）。稻穀、地瓜既是收成也是種：拿去種或拿去吃是同一袋
item("paddy", "稻穀（一斤裝）", "paddy", 99)
item("sweet_potato", "地瓜（一斤裝）", "sweet_potato", 99)
item("sweet_potato_cooked", "烤地瓜", "sweet_potato_cooked", 30)
item("fish_raw", "生魚（一斤）", "fish_raw", 30)
item("fish_cooked", "烤魚", "fish_cooked", 30)
item("mortar", "木臼", "mortar", 1, { mortar = 1 }) -- 木臼和杵：舂米去殼用
item("rammer", "夯具（杵和模板）", "handle", 1, { rammer = 1 }) -- 版築用：木板夾成模、杵把土夯實

-- 空手起步（SPEC §3.5.3「空手起步的鏈」、§3.5.1「取火」）：不靠船貨也取得到的柴與取火的器具
item("deadwood", "枯枝（一把）", "branches", 30)
item("fire_drill", "火鑽（鑽桿和底板）", "handle")

-- ------------------------------------------------------------------
-- 物品屬性資料（集中一處；單位寫在欄位名上）
-- ------------------------------------------------------------------
-- 樹下的枯枝（SPEC §3.5.3）：一棵樹一次撿得到幾把、撿過幾天後再有【假設：枯枝落量這次查無，取一棵樹一年幾公斤的量級】
island_items.DEADWOOD = { item = "island_items:deadwood", n = 4, regrow_days = 365 }

-- 石器比鐵器慢多少（SPEC §4.6）：用這件工具做同一件事要幾倍的時間（沒寫＝1，鐵器）。砍樹、加工都乘這個數。
-- 3.6＝石斧對鋼斧砍倒同樣的樹的時間比（Saraydar & Shimada 1971，轉引；綜述 2–4 倍）；
-- 尖石削木對鐵刀的倍數查無，沿用同一個數【假設】
local STONE_WORK_X = 3.6
island_items.WORK_X = {
	["island_items:stone_axe"] = STONE_WORK_X,
	["island_items:sharp_stone"] = STONE_WORK_X,
}
function island_items.work_x(name)
	return island_items.WORK_X[name] or 1
end

-- 取火的法子（SPEC §3.5.1「取火」）。一種一筆，順序＝用得上的有好幾種時先用哪一種：
--   near_fire  不靠身上的東西：身邊有燒著的火就用它引火（zh＝它的叫法；gone＝做到一半那堆火熄了的回報）
--   item       身上要有的那樣東西
--   with_group 還要身上有這個群組的任何一件（石英要配鐵器）；alone＝只有 item、沒有配的那一件時照實講的話
--   tinder     要不要火絨（生起來的那一次用掉一份 TINDER）
--   mins       試一次多久（模擬分鐘）
--   p          生得起來的機會（0～1）：dry＝乾、damp＝潮（當天有雨，或下著雨但頭上有遮蔽）、rain＝淋著雨
--   fail／fail_rain  沒生起來時照實講的話
-- 耗損在磨損表（wear.lua）。數字的出處與哪些是【假設】：SPEC §3.5.1「取火」表
island_items.IGNITERS = {
	-- 引火：抽一根著火的柴去點另一堆。時間查無【假設：5 分鐘】；不耗任何器具
	{ near_fire = true, zh = "身邊燒著的火", mins = 5, p = { dry = 1, damp = 1, rain = 1 },
		gone = "身邊的火熄了，沒引著火" },
	{ item = "island_items:flint_steel", mins = 14.4, p = { dry = 1, damp = 1, rain = 1 } },
	{ item = "island_items:quartz", with_group = "steel", tinder = true, mins = 14.4,
		p = { dry = 1, damp = 1, rain = 1 },
		alone = "可是沒有鐵器可敲；石英敲石英迸出來的光點不著火" },
	{ item = "island_items:fire_drill", tinder = true, mins = 24,
		p = { dry = 0.8, damp = 0.3, rain = 0 },
		fail = "鑽了好一陣，木頭冒了煙，沒有鑽出火",
		fail_rain = "鑽木和火絨都被雨打濕了，鑽不出火" },
}
-- 火絨：點得著的乾草、纖維（順序＝先用哪一種）。乾濕沒做【假設：拿在手上的都算乾的】
island_items.TINDER = { "island_items:thatch", "island_items:fiber" }

-- 誰點得了火（start_fire、炭坑、窯、煉爐共用這一個判斷；SPEC §3.5.1「對外的判斷」）。
-- held＝身上的東西 { {name=, count=}, ... }；near_fire＝身邊有沒有燒著的火。
local function holds(held, pred)
	for _, it in ipairs(held or {}) do
		if (it.count or 1) > 0 and pred(it.name) then
			return it.name
		end
	end
end
local function plain_zh(name)
	local d = core.registered_items[name]
	return ((d and d.description or name):gsub("（.*）", ""))
end
-- 用得上的取火法子（照表的順序）, 缺了配件的那一筆（只有石英、沒有鐵器）
function island_items.igniters_for(held, near_fire)
	local ready, lacking = {}, nil
	for _, ig in ipairs(island_items.IGNITERS) do
		if ig.near_fire then
			if near_fire then
				ready[#ready + 1] = ig
			end
		elseif core.registered_items[ig.item] and holds(held, function(n) return n == ig.item end) then
			local partner = not ig.with_group or holds(held, function(n)
				local def = core.registered_items[n]
				return def and def.groups and (def.groups[ig.with_group] or 0) > 0
			end)
			if partner then
				ready[#ready + 1] = ig
			else
				lacking = lacking or ig
			end
		end
	end
	return ready, lacking
end
-- 身上的火絨（沒有＝nil）
function island_items.tinder_held(held)
	for _, name in ipairs(island_items.TINDER) do
		if holds(held, function(n) return n == name end) then
			return name
		end
	end
end
-- 用 ig 這個法子現在缺什麼（不缺＝nil）；ig＝nil＝一種法子都用不上（lacking＝igniters_for 的第二個回傳）
function island_items.kindle_lack(held, ig, lacking)
	if not ig then
		return lacking and ("身上有" .. plain_zh(lacking.item) .. "，" .. lacking.alone .. "，沒生火")
			or "身上沒有取得了火的東西，生不了火"
	end
	if ig.tinder and not island_items.tinder_held(held) then
		local names = {}
		for i, name in ipairs(island_items.TINDER) do
			names[i] = plain_zh(name)
		end
		return "手邊沒有火絨（" .. table.concat(names, "、") .. "），生不了火"
	end
end
-- 點得了＝回傳那一筆取火法子（照表的順序第一個用得上、火絨也齊的）；點不了＝nil, 照實講的原因
function island_items.can_kindle(held, near_fire)
	local ready, lacking = island_items.igniters_for(held, near_fire)
	local why
	for _, ig in ipairs(ready) do
		local lack = island_items.kindle_lack(held, ig)
		if not lack then
			return ig
		end
		why = why or lack
	end
	return nil, why or island_items.kindle_lack(held, nil, lacking)
end

-- 能吃的東西。順序＝沒指名要吃什麼時先拿哪一樣（熟的先）。
-- kcal：一份的熱量；pathogen：吃下去的病原量（生食高）。
-- 熱量出處見 SPEC 附錄 E：糙米 354、甘藷 86、魚可食部 100 kcal/100g、魚可食率 55%
island_items.FOOD = {
	{ name = "island_items:cooked_rice", kcal = 700, pathogen = 0.005, done = "吃了一餐飯" },
	{ name = "island_items:venison_cooked", kcal = 600, pathogen = 0.005, done = "吃了一塊烤鹿肉" },
	{ name = "island_items:fish_cooked", kcal = 330, pathogen = 0.005, done = "吃了一條烤魚" },
	{ name = "island_items:sweet_potato_cooked", kcal = 516, pathogen = 0.005, done = "吃了一份烤地瓜" },
	{ name = "island_items:fruit", kcal = 150, pathogen = 0.02, done = "吃了一顆野果" },
	{ name = "island_items:sweet_potato", kcal = 516, pathogen = 0.02, done = "啃了一份生地瓜，又硬又澀" },
	{ name = "island_items:fish_raw", kcal = 330, pathogen = 0.2, done = "生吃了一條魚，腥味很重" },
	{ name = "island_items:venison_raw", kcal = 550, pathogen = 0.25, done = "生吞了一塊生鹿肉，腥味很重" },
}

-- 一個單位的重量（公斤）。出處：SPEC 附錄 E 船貨表；沒有史料的是合理估計【假設】
island_items.KG = {
	["island_items:axe"] = 1.5, ["island_items:stone_axe"] = 1.2, ["island_items:stone_pick"] = 1.5,
	["island_items:stone_sword"] = 1.0, ["island_items:hoe"] = 2.0, ["island_items:iron_pot"] = 5.0,
	["island_items:knife"] = 0.5, ["island_items:flint_steel"] = 0.2,
	-- 裝水的容器滿的那一樣，重量由下面的 WATER_CONTAINERS 算（空的＋水）
	["island_items:fishing_net"] = 8.0, ["island_items:god_statue"] = 8.0,
	["island_items:rice"] = 0.6, ["island_items:cooked_rice"] = 0.5, ["island_items:log"] = 20,
	["island_items:branches"] = 2, ["island_items:bamboo_pole"] = 3, ["island_items:fruit"] = 0.2,
	["island_items:salt"] = 0.6, ["island_items:cloth"] = 1.5, ["island_items:rope"] = 5,
	["island_items:sharp_bamboo"] = 3, ["island_items:handle"] = 0.5, ["island_items:sharp_stone"] = 0.5,
	["island_items:venison_raw"] = 0.45, ["island_items:venison_cooked"] = 0.35,
	["island_items:dirt_pile"] = 20, -- 一擔土；不照一立方公尺的真實重量【假設】
	["island_items:paddy"] = 0.6, ["island_items:sweet_potato"] = 0.6,
	["island_items:sweet_potato_cooked"] = 0.5, ["island_items:fish_raw"] = 0.6,
	["island_items:fish_cooked"] = 0.45, ["island_items:mortar"] = 15,
	["island_nodes:wooden_post"] = 20, ["island_nodes:bamboo_wall"] = 13, ["island_nodes:bamboo_roof"] = 10,
}
-- 採集得到的東西、新作物（SPEC §3.5.3；出處見附錄 B「島上的植物」）
item("fiber", "纖維（一束）", "rope", 60)          -- 月桃葉鞘、林投葉撕下來的
item("rattan", "藤條", "rope", 30)                 -- 黃藤
item("thatch", "茅草（一捆）", "branches", 30)     -- 白茅
item("stone", "石塊", "sharp_stone", 20)           -- 溪床、碎石地撿的卵石
item("coconut", "椰子", "fruit", 20)
item("terminalia_nut", "欖仁果（一把）", "fruit", 60)
item("pandanus_fruit", "林投果", "fruit", 30)
item("taro", "芋頭（一斤裝）", "sweet_potato", 99)
item("taro_cooked", "烤芋頭", "sweet_potato_cooked", 30)
item("peanut", "花生（一斤裝）", "paddy", 99)
for name, kg in pairs({ fiber = 0.5, rattan = 1, thatch = 3, stone = 2, coconut = 1.5, terminalia_nut = 0.1,
	pandanus_fruit = 1, taro = 0.6, taro_cooked = 0.5, peanut = 0.6,
	deadwood = 1, fire_drill = 0.5 }) do -- 枯枝一把、火鑽一副的重量【假設】
	island_items.KG["island_items:" .. name] = kg
end
-- 裝得了淡水的容器（SPEC §3.5.1）。一種容器一筆，順序＝沒指名時先用哪一種：
--   water_l   裝滿時裡面的水（公升）；empty_kg 空的重量（公斤），裝著水＝空的＋水（1 公升 1 公斤）
--   step_l    一格幾公升（一次喝一格；沒寫＝整個容器一格）
--   open_top  開口的容器：拿著走動水會灑光、倒得進別的容器
--   on_fire   放在火上燒得開
--   short     回報裡的簡稱（沒寫＝zh）
--   raw[n] / boiled[n]  裝著 n 格生水／燒開過的水的那一樣物品（n＝格數，最大一格就是滿的）
-- 水囊沿用 L3 的數字【假設】；竹筒取刺竹中段一節（附錄 C：徑 10、壁 1.5、節間 30 cm → 約 1.1 L，取 1.0）；
-- 鐵鍋 5 kg 對應現代口徑約 36 cm 的生鐵鍋、標示 4–5.8 L，燒水不裝到滿口取 4 L【假設，附錄 E】
local WATER_KG_PER_L = 1
island_items.WATER_CONTAINERS = {
	{ zh = "水囊", empty = "island_items:waterskin_empty", full = "island_items:waterskin_full",
		boiled_one = "island_items:waterskin_boiled", tex = "skin_full",
		water_l = 1.8, empty_kg = 0.3 },
	{ zh = "竹筒", empty = "island_items:bamboo_tube_empty", full = "island_items:bamboo_tube_full",
		boiled_one = "island_items:bamboo_tube_boiled", tex = "bamboo", stack = 10,
		water_l = 1.0, empty_kg = 0.9 }, -- 30 cm 一截，竹竿 1 m 3 kg 的三成【假設】
	{ zh = "鐵鍋", short = "鍋", empty = "island_items:iron_pot", tex = "pot", -- short：回報裡的講法（「鍋裡還有 3 公升」）
		water_l = 4, step_l = 1, empty_kg = 5.0, open_top = true, on_fire = true },
}
-- 每一樣裝著水的物品 → { c＝哪一種容器, n＝幾格, l＝幾公升, boiled＝燒開過沒有 }
island_items.WATER_ITEM = {}
local function fmt_l(l)
	return (string.format("%.1f", l):gsub("%.0$", ""))
end
island_items.fmt_l = fmt_l
for _, c in ipairs(island_items.WATER_CONTAINERS) do
	local steps = c.step_l and math.floor(c.water_l / c.step_l + 1e-9) or 1
	c.steps = steps
	c.raw, c.boiled = {}, {}
	for n = 1, steps do
		local l = c.step_l and n * c.step_l or c.water_l
		if steps == 1 then
			c.raw[1], c.boiled[1] = c.full, c.boiled_one
		else
			c.raw[n] = c.empty .. "_water_" .. n
			c.boiled[n] = c.empty .. "_boiled_" .. n
		end
		local names = {
			[c.raw[n]] = steps == 1 and (c.zh .. "（滿）") or ("%s（裝著 %s 公升水）"):format(c.zh, fmt_l(l)),
			[c.boiled[n]] = steps == 1 and (c.zh .. "（滿，燒開過的水）")
				or ("%s（裝著 %s 公升燒開過的水）"):format(c.zh, fmt_l(l)),
		}
		for name, desc in pairs(names) do
			if not core.registered_items[name] then
				item((name:gsub("^island_items:", "")), desc, c.tex, c.stack)
			end
			island_items.KG[name] = c.empty_kg + l * WATER_KG_PER_L
		end
		island_items.WATER_ITEM[c.raw[n]] = { c = c, n = n, l = l, boiled = false }
		island_items.WATER_ITEM[c.boiled[n]] = { c = c, n = n, l = l, boiled = true }
	end
	c.full = c.raw[steps]
	island_items.KG[c.empty] = c.empty_kg
end
-- 容器的第 n 格（0＝空的）
function island_items.water_item(c, n, boiled)
	if n <= 0 then
		return c.empty
	end
	return (boiled and c.boiled or c.raw)[n]
end
-- 裝水容器的名字連成一串（「水囊、竹筒、鐵鍋」）：回報與通則用，容器多了一種這裡自動跟著變。
-- keep＝只留哪些（例如倒得進去的＝不是開口的）
function island_items.water_container_names(sep, keep)
	local out = {}
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if not keep or keep(c) then
			out[#out + 1] = c.zh
		end
	end
	return table.concat(out, sep or "、")
end
island_items.KG["island_nodes:thatch_roof"] = 12
island_items.KG["island_nodes:earth_wall"] = 40
island_items.KG["island_nodes:bamboo_fence"] = 6
island_items.KG["island_items:charred_wood"] = 0.2 -- 【假設】
island_items.KG["island_nodes:stove"] = 26
island_items.KG["island_nodes:door"] = 17
-- 就地砌的牆：重量＝用掉的材料（沒有人拿得動，這個數只給通則印）
island_items.KG["island_nodes:rammed_earth_wall"] = 60
island_items.KG["island_nodes:stone_wall"] = 16
island_items.KG["island_items:rammer"] = 10 -- 【假設】
-- 熱量：芋 123、花生仁 544（一斤帶殼約七成是仁）、椰肉 354（一顆約 300 克肉）、欖仁種仁 549（一把約 30 克仁）kcal/100 g；
-- 林投果可食部分少【假設：一顆 300 大卡】。water_l＝吃下去同時補多少水（椰子水）
table.insert(island_items.FOOD, 2, { name = "island_items:taro_cooked", kcal = 738, pathogen = 0.005, done = "吃了一份烤芋頭" })
for _, f in ipairs({
	{ name = "island_items:coconut", kcal = 1060, pathogen = 0.005, water_l = 0.3, done = "剖開椰子，喝了椰子水、吃了椰肉" },
	{ name = "island_items:peanut", kcal = 2285, pathogen = 0.01, done = "剝了一斤花生吃" },
	{ name = "island_items:terminalia_nut", kcal = 165, pathogen = 0.01, done = "敲開欖仁果吃了裡面的仁" },
	{ name = "island_items:pandanus_fruit", kcal = 300, pathogen = 0.02, done = "啃了一顆林投果，纖維很粗" },
}) do
	island_items.FOOD[#island_items.FOOD + 1] = f
end

-- 樹種（SPEC §3.5.3）：地圖上的樹是同一種方塊，是哪一種由位置決定（海邊、平地、山坡各有幾種）。
-- fruit：結的果（item、一次摘幾個 n、月份 months、摘過幾天後再有 regrow_days）；fiber：葉子能撕成纖維
island_items.TREE_SPECIES = {
	coconut = { zh = "椰子樹", fruit = { item = "island_items:coconut", n = 4, months = { 1, 12 }, regrow_days = 90 } },
	terminalia = { zh = "欖仁樹", fruit = { item = "island_items:terminalia_nut", n = 8, months = { 7, 10 }, regrow_days = 300 } },
	pandanus = { zh = "林投", fiber = true,
		fruit = { item = "island_items:pandanus_fruit", n = 2, months = { 5, 6 }, regrow_days = 300 } },
	camphor = { zh = "樟樹" },
	melia = { zh = "苦楝" },
	acacia = { zh = "相思樹" },
	jiuqiong = { zh = "九芎" },
}
-- 離島心多遠算哪一帶（公尺）；每一帶輪著長的樹種
local ZONE_COAST_M, ZONE_SLOPE_M = 380, 290 -- 樹長到離島心約 465 公尺；290 以內是山坡密林
local ZONES = {
	coast = { "coconut", "terminalia", "pandanus" },
	lowland = { "camphor", "melia", "acacia" },
	slope = { "acacia", "jiuqiong" },
}
function island_items.tree_species(pos)
	local r = math.sqrt(pos.x * pos.x + pos.z * pos.z)
	local list = r >= ZONE_COAST_M and ZONES.coast or r >= ZONE_SLOPE_M and ZONES.lowland or ZONES.slope
	local id = list[(pos.x * 7 + pos.z * 13) % #list + 1]
	return island_items.TREE_SPECIES[id], id
end
-- 灌叢也分種：月桃（葉鞘撕成纖維）、黃藤（藤條；林子裡才有）、其餘是一般的灌叢
island_items.BUSH_SPECIES = {
	alpinia = { zh = "月桃", gives = "island_items:fiber", n = 3, regrow_days = 120 },
	rattan = { zh = "黃藤", gives = "island_items:rattan", n = 2, regrow_days = 180, loose = { "藤" } }, -- loose：對象裡的統稱
}
function island_items.bush_species(pos)
	local k = (pos.x * 11 + pos.z * 5) % 3
	local id = k == 0 and "alpinia" or (k == 1 and math.sqrt(pos.x * pos.x + pos.z * pos.z) < ZONE_COAST_M and "rattan") or nil
	return id and island_items.BUSH_SPECIES[id], id
end

-- 各種肉（SPEC 附錄 C「肉與蛋」）：一塊＝生 0.45 公斤、烤過 0.35 公斤。
-- kcal100：生肉每 100 克的熱量；生的、熟的、火邊烤的做法都由這張表產生（鹿肉沿用上面的舊定義）
local MEAT_RAW_KG, MEAT_COOKED_KG = 0.45, 0.35
local MEAT_COOK_GAIN = 600 / 550 -- 烤過好消化一些：跟鹿肉同一個比例
island_items.MEATS = {
	{ id = "pork", zh = "豬肉", kcal100 = 200, from = "豬、山豬" },      -- 食藥署資料庫 123–212，取 200
	{ id = "goat_meat", zh = "羊肉", kcal100 = 140, from = "山羊" },    -- 109–170
	{ id = "beef", zh = "牛肉", kcal100 = 99, from = "水牛" },          -- 水牛肉 99（USDA）
	{ id = "chicken_meat", zh = "雞肉", kcal100 = 196, from = "雞" },   -- 土雞 196
	{ id = "muntjac_meat", zh = "山羌肉", kcal100 = 120, from = "山羌" }, -- 查無，用鹿肉 120 代【假設】
}
for _, m in ipairs(island_items.MEATS) do
	local raw, cooked = "island_items:" .. m.id .. "_raw", "island_items:" .. m.id .. "_cooked"
	item(m.id .. "_raw", "生" .. m.zh .. "（一塊）", "venison_raw", 60)
	item(m.id .. "_cooked", "熟" .. m.zh .. "（一塊）", "venison_cooked", 60)
	island_items.KG[raw], island_items.KG[cooked] = MEAT_RAW_KG, MEAT_COOKED_KG
	local kcal = math.floor(m.kcal100 * MEAT_RAW_KG * 10 + 0.5)
	table.insert(island_items.FOOD, 2, { name = cooked, kcal = math.floor(kcal * MEAT_COOK_GAIN + 0.5),
		pathogen = 0.005, done = "吃了一塊烤" .. m.zh })
	island_items.FOOD[#island_items.FOOD + 1] = { name = raw, kcal = kcal, pathogen = 0.25,
		done = "生吞了一塊生" .. m.zh .. "，腥味很重" }
end
-- 雞蛋：母雞下的。一顆 40 克、約 46 大卡（土雞蛋 129 kcal/100 g，扣殼）
item("egg", "雞蛋", "fruit", 60)
island_items.KG["island_items:egg"] = 0.04
table.insert(island_items.FOOD, 2, { name = "island_items:egg", kcal = 46, pathogen = 0.02, done = "吃了一顆雞蛋" })

-- 每樣東西的用法（SPEC §0 常識、附錄 G 通則）：只講它是什麼、拿它做某個動作會怎樣。
-- 做法（配方）、重量、能不能吃、構件拆下來得回什麼由 island_guide 從資料自動補，這裡不重寫。
island_items.USE = {
	["island_items:axe"] = "砍樹用（chop_tree）",
	["island_items:stone_axe"] = ("砍樹用（chop_tree）；砍同一棵樹要花鐵斧 %s 倍的時間"):format(STONE_WORK_X),
	["island_items:stone_sword"] = "兵器，比刀更能傷人和野獸（attack）",
	["island_items:hoe"] = "整地用（till）；沒有它也能整地，慢四倍",
	["island_items:iron_pot"] = "煮飯用（cook_rice），要在火邊、要有米",
	["island_items:knife"] = "削竹竿、削木柄、削火鑽的工具；也能傷人和野獸（attack）",
	["island_items:flint_steel"] = "生火用（start_fire），每次用掉一份柴",
	["island_items:fishing_net"] = "在有魚的水邊捕魚用（fish），比徒手捕得多",
	["island_items:sharp_bamboo"] = "在有魚的水邊刺魚用（fish），比徒手捕得多",
	["island_items:rice"] = "要煮過才能吃（cook_rice）：一斤米煮成三餐飯",
	["island_items:paddy"] = "稻子的種子，撒在整好的田裡（sow）；舂過變成米",
	["island_items:sweet_potato"] = "能種在整好的田裡（sow）；生吃又硬又澀",
	["island_items:log"] = "砍倒樹得到的木料",
	["island_items:branches"] = "生火的柴（start_fire）；砍倒樹會有（砍竹子沒有枝柴，竹竿本身能當柴）；一根燒到火熄，剩下一截殘柴",
	["island_items:deadwood"] = "樹下撿來的（gather），不必有工具；能當柴生火（start_fire）；也能削成木柄、火鑽",
	["island_items:charred_wood"] = ("燒過的柴剩下的一截；還能當柴生火（start_fire，對象寫「殘柴」），只燒得了一根完好枝柴的 %d 分之一那麼久，燒完什麼都不剩")
		:format(math.floor(1 / island_nodes.FIRE.stub_frac + 0.5)),
	["island_items:bamboo_pole"] = "砍倒竹子得到；也能當柴生火",
	["island_items:fruit"] = "有的樹砍倒了會掉",
	["island_items:rope"] = "綁東西用，用一次少一條",
	["island_items:mortar"] = "舂米的工具",
	["island_items:dirt_pile"] = "挖地得到（dig）；放下去變成一格土（place）",
	["island_items:fish_raw"] = "捕魚得到（fish）",
	["island_items:venison_raw"] = "打倒梅花鹿得到",
	["island_items:fiber"] = "從月桃、林投採來（gather）；搓成繩子；能當火絨",
	["island_items:rattan"] = "從黃藤採來（gather）；可以當繩子用",
	["island_items:thatch"] = "在草地上割來（gather）；蓋茅草頂、和土做牆；能當火絨",
	["island_items:stone"] = "在碎石地、溪床撿來（gather）；敲成尖石",
	["island_items:sharp_stone"] = ("石塊敲出來的；能削木頭和竹，要花刀 %s 倍的時間；綁上木柄就是石斧、石劍"):format(STONE_WORK_X),
	["island_items:coconut"] = "從椰子樹摘來（gather）；吃的時候連椰子水一起喝，解一點渴",
	["island_items:terminalia_nut"] = "夏秋從欖仁樹摘來（gather）",
	["island_items:pandanus_fruit"] = "五六月從林投摘來（gather）",
	["island_items:taro"] = "能種在整好的田裡（sow）；生的不能吃，要在火邊烤過",
	["island_items:peanut"] = "能種在整好的田裡（sow）；剝了殼就能吃",
	["island_nodes:thatch_roof"] = "可以搭在頭上當屋頂（place，寫「上面」）；旁邊要先有柱子或牆撐著；頭上有它就淋不到雨",
	["island_nodes:earth_wall"] = "和了茅草的泥就地砌成的牆；身邊哪一面有牆，那一面的風就吹不到；頭上沒有東西遮著的話，淋過幾場大雨泥就被沖掉、牆就垮了",
	["island_nodes:rammed_earth_wall"] = "土一層層夯實、就地築成的牆；身邊哪一面有牆，那一面的風就吹不到；露天淋大雨也會壞，但比土牆捱得久得多",
	["island_nodes:stone_wall"] = "石塊就地一塊塊疊成的牆，不用泥；身邊哪一面有牆，那一面的風就吹不到；不怕雨",
	["island_items:rammer"] = "築夯土牆的工具",
	["island_nodes:bamboo_fence"] = "可以立起來當籬笆（place，要寫方位）；一格半高，山豬、豬、羊、牛、雞過不去，鹿跳得過，人翻得過；不擋風",
	["island_nodes:door"] = "可以立在門口（place，要寫方位）；有兩格高，上面那一格要空著；關著（close）跟牆一樣，擋風，人和牲口都過不去；開著（open）人和牲口都走得過，不擋風",
	["island_nodes:stove"] = "石塊和泥就地砌成的爐；身邊有沒生火的灶時生火（start_fire），火會生在灶裡，一根柴燒得比露天的火堆久一倍；灶裡的火一樣可以煮飯、烤東西、取暖，露天的話一樣會被雨澆熄；火熄了灶還在，可以再生火；不擋風",
	["island_items:egg"] = "母雞下的，在母雞附近的地上撿得到",
	["island_nodes:wooden_post"] = "可以立在地上（place，要寫方位），同一個方位再放一根會往上疊",
	["island_nodes:bamboo_wall"] = "可以搭起來當牆（place，要寫方位）；身邊哪一面有牆，那一面的風就吹不到",
	["island_nodes:bamboo_roof"] = "可以搭在頭上當屋頂（place，寫「上面」）；旁邊要先有立好的柱子或牆撐著，不然擺不住；頭上有它就淋不到雨",
}

-- 裝水的容器：用法從容器表產生，每一種講法一樣、數字照表；每一句都對得上 §3.5.1 的規則
local function closed(c)
	return not c.open_top
end
island_items.closed_container = closed
for _, c in ipairs(island_items.WATER_CONTAINERS) do
	local cap = fmt_l(c.water_l)
	local fill = "站在淡水邊可以裝滿（fill_waterskin），裝得下 " .. cap .. " 公升"
	if c.on_fire then
		fill = fill .. "；裝了水、在燒著的火邊可以把水燒開（craft，對象寫「燒開水」）"
	end
	island_items.USE[c.empty] = island_items.USE[c.empty] and (island_items.USE[c.empty] .. "；" .. fill) or fill
	for n = 1, c.steps do
		for _, boiled in ipairs({ false, true }) do
			local name = island_items.water_item(c, n, boiled)
			local w = island_items.WATER_ITEM[name]
			local s = "裡面有 " .. fmt_l(w.l) .. " 公升" .. (boiled and "燒開過的淡水" or "淡水") .. "，可以喝（drink），"
			if c.steps == 1 then
				s = s .. "一次喝完，喝完變成空" .. c.zh
			else
				s = s .. "一次喝 " .. fmt_l(c.step_l) .. " 公升"
			end
			if c.open_top then
				s = s .. "；可以倒進空的" .. island_items.water_container_names("、", closed) .. "（fill_waterskin，對象寫要裝的那一樣）"
					.. "；" .. (c.short or c.zh) .. "口是開的，拿著走動水就灑光"
			end
			if c.on_fire and not boiled then
				s = s .. "；在燒著的火邊可以燒開（craft，對象寫「燒開水」）"
			end
			island_items.USE[name] = s
		end
	end
end

for _, m in ipairs(island_items.MEATS) do
	island_items.USE["island_items:" .. m.id .. "_raw"] = "打倒" .. m.from .. "得到（attack）"
end

function island_items.kg(name)
	return island_items.KG[name] or 1
end

-- 取火表講成話（通則與用法共用；數字照表）
local function zh_short(name)
	local d = core.registered_items[name]
	return ((d and d.description or name):gsub("（.*）", ""))
end
-- 有這個群組的東西的名字（「刀、斧頭」），照名字排序，結果固定
local function group_names(group)
	local out = {}
	for name, d in pairs(core.registered_items) do
		if name:find("^island_items:") and d.groups and (d.groups[group] or 0) > 0 then
			out[#out + 1] = zh_short(name)
		end
	end
	table.sort(out)
	return table.concat(out, "、")
end
island_items.group_names = group_names
function island_items.tinder_names()
	local out = {}
	for i, name in ipairs(island_items.TINDER) do
		out[i] = zh_short(name)
	end
	return table.concat(out, "、")
end
function island_items.fuel_names(sep, last)
	local out = {}
	for _, f in ipairs(island_items.FUEL) do
		if f.name ~= island_nodes.FIRE.stub_item then
			out[#out + 1] = zh_short(f.name)
		end
	end
	return table.concat(out, sep or "、", 1, #out - 1) .. (last or sep or "、") .. out[#out]
end
-- 十次大約成幾次（0.8 → 「十次大約成八次」）
local TEN_ZH = { "一", "二", "三", "四", "五", "六", "七", "八", "九" }
local function odds_zh(p)
	if p >= 1 then
		return "都生得起來"
	elseif p <= 0 then
		return "生不起來"
	end
	return "十次大約成" .. TEN_ZH[math.max(1, math.min(9, math.floor(p * 10 + 0.5)))] .. "次"
end
-- 一種取火的法子一句（還沒有那樣物品的不講：石英由別的任務加）
function island_items.igniter_line(ig)
	if ig.near_fire then
		return ig.zh .. "：用它引火，另生一堆新的火；不用取火的器具、不用火絨，只用掉新那堆火的柴；約 "
			.. math.floor(ig.mins + 0.5) .. " 分鐘"
	end
	if not core.registered_items[ig.item] then
		return nil
	end
	local s = zh_short(ig.item)
	if ig.with_group then
		s = s .. "配鐵器（" .. group_names(ig.with_group) .. "）敲"
	end
	s = s .. "：" .. (ig.tinder and ("要火絨（" .. island_items.tinder_names() .. "），生起來的那一次用掉一份；") or "")
		.. "試一次約 " .. math.floor(ig.mins + 0.5) .. " 分鐘"
	if ig.p.dry >= 1 and ig.p.damp >= 1 and ig.p.rain >= 1 then
		return s
	end
	return s .. "；不一定生得起來：天乾的時候" .. odds_zh(ig.p.dry) .. "，當天下過雨或下著雨躲在遮蔽下"
		.. odds_zh(ig.p.damp) .. "，淋著雨" .. odds_zh(ig.p.rain) .. "；沒生起來柴和火絨都還在"
end
function island_items.igniter_lines()
	local out = {}
	for _, ig in ipairs(island_items.IGNITERS) do
		out[#out + 1] = island_items.igniter_line(ig)
	end
	return out
end
-- 柴：燒多久照柴表講（枝柴是一根完好的柴，其餘講成它的幾成）
for _, f in ipairs(island_items.FUEL) do
	if f.name == island_items.DEADWOOD.item then
		island_items.USE[f.name] = island_items.USE[f.name]
			.. ("；一把燒的時間大約是一根枝柴的 %d 成，燒到火熄一樣剩下一截殘柴"):format(f.frac * 10 + 0.5)
	end
end
for _, ig in ipairs(island_items.IGNITERS) do
	if ig.item == "island_items:fire_drill" then
		island_items.USE[ig.item] = "鑽木取火的器具：兩手搓鑽桿，抵著底板的凹孔鑽出火種；生火用（start_fire），每次用掉一份柴；"
			.. island_items.igniter_line(ig):gsub("^.-：", "")
	end
end

-- ------------------------------------------------------------------
-- 整棵樹的結構辨識與砍倒：從被砍的樹幹基部往上收集同株幹/葉，
-- 倒下＝節點消失、掉落物落地（SPEC §4.3 砍伐）。
-- ------------------------------------------------------------------
local TRUNKS = { ["island_nodes:tree"] = true, ["island_nodes:bamboo"] = true }
local LEAVES = { ["island_nodes:leaves"] = true, ["island_nodes:leaves_fruit"] = true }

-- 回傳這棵樹的所有節點（幹向上延伸，葉在幹頂周圍 2 格內）
function island_items.collect_tree(base_pos)
	local trunk, leaves = {}, {}
	local p = vector.new(base_pos)
	local trunk_name = core.get_node(p).name
	if not TRUNKS[trunk_name] then
		return nil
	end
	-- 往下找到幹的最底（避免從半腰砍的計算誤差）
	while TRUNKS[core.get_node(vector.offset(p, 0, -1, 0)).name] do
		p = vector.offset(p, 0, -1, 0)
	end
	local base = vector.new(p)
	while TRUNKS[core.get_node(p).name] do
		trunk[#trunk + 1] = vector.new(p)
		p = vector.offset(p, 0, 1, 0)
	end
	local top = vector.offset(p, 0, -1, 0)
	local minp = vector.offset(top, -2, -2, -2)
	local maxp = vector.offset(top, 2, 3, 2)
	for _, lp in ipairs(core.find_nodes_in_area(minp, maxp, {
		"island_nodes:leaves", "island_nodes:leaves_fruit",
	})) do
		leaves[#leaves + 1] = lp
	end
	return {
		base = base,
		trunk = trunk,
		leaves = leaves,
		is_bamboo = trunk_name == "island_nodes:bamboo",
	}
end

-- 砍倒：移除節點、在基部掉落原木/竹竿與枝柴（引擎 item entity，看得到撿得走）
function island_items.fell_tree(tree)
	local fruit = 0
	for _, lp in ipairs(tree.leaves) do
		if core.get_node(lp).name == "island_nodes:leaves_fruit" then
			fruit = fruit + 1
		end
		core.remove_node(lp)
	end
	for _, tp in ipairs(tree.trunk) do
		core.remove_node(tp)
	end
	local drop_at = vector.offset(tree.base, 0.5, 0.5, 0.5)
	local function drop(stack, dx, dz)
		core.add_item(vector.offset(drop_at, dx, 0, dz), stack)
	end
	local n = #tree.trunk
	if tree.is_bamboo then
		drop("island_items:bamboo_pole " .. math.max(1, n), 0.6, 0.2)
	else
		drop("island_items:log " .. math.max(1, math.floor(n * 0.8)), 0.7, 0.3)
		drop("island_items:branches " .. math.max(1, math.floor(#tree.leaves / 6)), -0.6, 0.5)
		if fruit > 0 then
			drop("island_items:fruit " .. math.min(fruit, 12), 0.2, -0.7)
		end
	end
end

-- 地上的東西：觀察者按右鍵看是什麼、幾個、多重；左鍵不會撿走（觀察者不碰世界，SPEC §10）
local ent = core.registered_entities["__builtin:item"]
if ent then -- 純計算測試的環境沒有引擎內建的實體
	ent.on_rightclick = function(self, clicker)
		if not (clicker and clicker:is_player()) then
			return
		end
		local name, count, used = island_items.parse_stack(self.itemstring)
		core.chat_send_player(clicker:get_player_name(), ("地上的東西：%s ×%d（共約 %.1f 公斤）%s"):format(
			island_items.label(name, used), count, island_items.kg(name) * count,
			island_items.WEAR[name] and ("　還剩 %d%%"):format((1 - island_items.wear_frac(name, used)) * 100 + 0.5) or ""))
	end
	ent.on_punch = function() end
end

dofile(core.get_modpath("island_items") .. "/wear.lua")
dofile(core.get_modpath("island_items") .. "/crafts.lua")
dofile(core.get_modpath("island_items") .. "/crate.lua")
