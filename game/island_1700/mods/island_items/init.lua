-- island_items：世界上存在的「物」。每一件都能躺在地上被看見、被撿走
--（掉落物用引擎內建的 item entity）。工具用了會磨損：wear.lua。

island_items = {}

-- 縮圖（SPEC §10 物品縮圖）：一樣東西一張自己的圖、照實物畫，不跟別的東西共用（生熟、滿空也分開）。
-- 檔名一律 island_item_<物品代號>.png，放在註冊它的那個 mod 的 textures/，由 tools/icons.sh 從 tools/icons/pixels.py 產生。
-- 有這個檔就用它——物品定義不必寫檔名；還沒畫的先借別樣的圖（borrow），並列在 icon_pending.lua。
local function own_icon(name)
	local mod, id = name:match("^([%w_]+):([%w_]+)$")
	local path = mod and core.get_modpath(mod)
	local file = "island_item_" .. tostring(id) .. ".png"
	local f = path and io.open(path .. "/textures/" .. file, "rb")
	if f then
		f:close()
		return file
	end
end
island_items.own_icon = own_icon
-- borrow：還沒有自己的圖時借誰的（短鍵「axe」＝island_item_axe.png；也可以寫完整檔名）
local function item(name, desc, borrow, stackmax, groups)
	local image = own_icon("island_items:" .. name)
		or (borrow and (borrow:find("%.png") and borrow or ("island_item_" .. borrow .. ".png")))
	core.register_craftitem("island_items:" .. name, {
		description = desc,
		inventory_image = image,
		stack_max = stackmax or 1,
		groups = groups,
	})
end
island_items.item = item -- food.lua 的食物表也用這一個註冊

-- 工具（不可疊）。groups.axe＝能當斧頭用（屬性用資料定義，不比名字）；
-- groups.blade＝有刃、砍得斷一根竹（刀和斧都行，配方寫 tool_group = "blade"）；
-- groups.carve＝削得動木頭和竹（刀、尖石；木柄、削尖的竹竿、火鑽）；
-- groups.steel＝鐵器，敲石英迸得出點得著火絨的火星（取火表 IGNITERS 的 with_group）；
-- groups.cut＝有割得開皮肉的刃口，能拿來解體動物的屍體（butcher；SPEC §4.3 解體）
item("axe", "斧頭", "axe", 1, { axe = 1, blade = 1, steel = 1, cut = 1 })
item("stone_axe", "石斧", "stone_axe", 1, { axe = 1, blade = 1, cut = 1 })
item("stone_pick", "石鎬", "stone_pick", 1, { pick = 1 })
item("stone_sword", "石劍", "stone_sword", 1, { cut = 1 }) -- 打起來怎樣由屬性算（strike.lua）
item("hoe", "鋤頭", "hoe", 1, { hoe = 1 })
item("iron_pot", "鐵鍋", "iron_pot")
-- 島上自己燒的陶器、玻璃瓶（SPEC §4.5「黏土、陶與燒製」；怎麼來的在 firing.lua）。裝水、能不能放火上煮的屬性在下面的容器表
item("clay_pot", "陶鍋", "iron_pot")
item("clay_jar", "陶罐", "iron_pot")
item("glass_bottle", "玻璃瓶", "waterskin_empty", 10)
-- scraper＝刮得了皮、削得了骨的刃；awl＝扎得穿皮的尖（SPEC §4.3.1 工具群組）
item("knife", "刀", "knife", 1, { blade = 1, carve = 1, steel = 1, cut = 1, scraper = 1, awl = 1 })
item("flint_steel", "火石", "flint_steel")
item("waterskin_empty", "水囊（空）", "waterskin_empty")
item("waterskin_full", "水囊（滿）", "waterskin_full")
item("fishing_net", "漁網", "fishing_net", 1, { net = 1 })
item("god_statue", "神像", "god_statue")
-- 工具壞了留下的東西（SPEC §4.6「壞了留下什麼」；哪一種工具留下什麼寫在 wear.lua 的 left、handle.head）。
-- 鐵頭沒有刃的用途（groups 空的）：裝上木柄才又是斧頭、鋤頭、刀。
-- 鐵頭三樣的縮圖（island_item_<id>.png）在縮圖的分支；其餘三樣暫借相近的縮圖
item("axe_head", "斧頭的鐵頭（沒有柄）", "axe_head")
item("hoe_head", "鋤頭的鐵頭（沒有柄）", "hoe_head")
item("knife_blade", "刀身（沒有柄）", "knife_blade")
item("broken_handle", "斷掉的木柄", "handle", 10)
item("scrap_iron", "廢鐵（一兩）", "sharp_stone", 99) -- 一兩＝37.5 克（清代衡制，附錄 E）
item("fire_steel", "火鐮（沒有火石）", "flint_steel", 1, { steel = 1 }) -- 敲火用的鋼片：配石英一樣敲得出火
item("iron_pot_cracked", "裂了的鐵鍋", "iron_pot")

-- 材料與糧（可疊；1 個＝1 份，份量定義見 SPEC）
item("rice", "米（一斤裝）", "rice", 99)
item("cooked_rice", "熟飯（一餐）", "cooked_rice", 20)
item("log", "原木", "log", 10)
-- beater 群組＝拿在手上拍得了貼地的火（SPEC §4.3 撲滅）：帶葉的枝條、布
item("branches", "枝柴", "branches", 30, { beater = 1 })
item("charred_wood", "殘柴（燒剩的一截）", "branches", 60)
-- 能當柴燒的東西（SPEC §3.5.1 火堆、添柴）。順序＝生火、添柴沒指名用哪一種時先拿哪一種。
--   frac＝燒得了「一根完好枝柴燒到熄」的幾倍；
--   kindle＝能不能拿來生火（nil＝能）；
--   min_fire＝火上還沒燒的柴要超過這麼多（根完好的柴）才添得進去（nil＝任何燒著的火）
-- 竹竿：能燒（SPEC §3.5.1，2027-01-01 加）；燒多久沒有文獻，暫與枝柴相同【假設】
local BROKEN_HANDLE_FRAC = 0.25 -- 比例（一根完好枝柴燒到熄的幾分之幾）
-- 枯枝：樹下撿的一把細枝，重量是枝柴的一半，燒一半的時間【假設：細枝其實燒得更快，沒有數字】
-- 原木排最後、照重量算的 frac 等 KG 表定了才補（見下面）
-- per_fire＝生一堆火、添一次柴用掉幾個（沒寫＝1），unit＝那幾個的單位；ash＝燒到熄什麼都不剩（沒有殘柴）。木炭那一筆在 charcoal.lua 補上
island_items.FUEL = {
	{ name = island_nodes.FIRE.whole_item, frac = 1 },
	{ name = "island_items:deadwood", frac = 0.5 },
	{ name = "island_items:bamboo_pole", frac = 1 },
	-- 斷掉的木柄：照重量算，0.5 公斤 ÷ 一根枝柴 2 公斤【假設】
	{ name = "island_items:broken_handle", frac = BROKEN_HANDLE_FRAC },
	{ name = island_nodes.FIRE.stub_item, frac = island_nodes.FIRE.stub_frac },
}
-- 能當柴的東西講成一串：「一根枝柴、一根竹竿、一截斷掉的木柄或一截殘柴」（用法、通則共用，柴表多一種這裡自動跟著變）
local FUEL_UNIT = { ["island_items:deadwood"] = "把", ["island_items:broken_handle"] = "截", [island_nodes.FIRE.stub_item] = "截" }
function island_items.fuel_zh()
	local out = {}
	for _, f in ipairs(island_items.FUEL) do
		local def = core.registered_items[f.name]
		if f.kindle ~= false then -- 點不著的（整根原木）不算生火用的柴
			-- 一次用好幾個的（木炭）講數量和它的單位，其餘講「一根、一把、一截」
			out[#out + 1] = (f.per_fire and (f.per_fire .. " " .. (f.unit or "個")) or ("一" .. (FUEL_UNIT[f.name] or "根")))
				.. ((def and def.description or f.name):gsub("（.*）", ""))
		end
	end
	return table.concat(out, "、", 1, #out - 1) .. "或" .. out[#out]
end
function island_items.fuel_def(name)
	for _, f in ipairs(island_items.FUEL) do
		if f.name == name then
			return f
		end
	end
end
item("bamboo_pole", "竹竿", "bamboo_pole", 20)
item("fruit", "刺莓（一把）", "fruit", 30) -- 物品代號沿用 fruit（原本是泛稱的「野果」，SPEC §3.5.3）
item("salt", "鹽（一斤裝）", "salt", 99)
item("cloth", "布", "cloth", 20, { beater = 1 })
item("rope", "繩子", "rope", 20)

-- 加工產物（配方見 crafts.lua；品質欄位之後接 §4.6）
item("sharp_bamboo", "削尖的竹竿", "sharp_bamboo", 10, { spear = 1 }) -- 能當魚叉
item("bamboo_tube_empty", "竹筒（空）", "bamboo_pole", 10)
item("bamboo_tube_full", "竹筒（滿）", "bamboo_pole", 10)
item("handle", "木柄", "handle", 10)
item("sharp_stone", "尖石", "sharp_stone", 10, { carve = 1, cut = 1, scraper = 1 }) -- 打出來的石刃：削得動木頭、割得開皮肉、刮得了皮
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
-- 牛車的零件（SPEC §3.5.4）：都比一個人背得動的重，做好就落在腳邊，在原地組裝
item("cart_wheel", "車輪（板輪）", "log", 4)   -- 整片木板拼的實心輪，沒有輻
item("cart_frame", "車架（軸、轅和軛）", "handle", 2)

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
-- kcal：一份的熱量；ill_p：吃一份讓人發病（腸胃病）的機率，生食高
-- 【假設：沿用舊表的數字，改讀成每份的機率；食物的發病率沒有逐項查文獻】。
-- 熱量出處見 SPEC 附錄 E：糙米 354、甘藷 86、魚可食部 100 kcal/100g、魚可食率 55%
island_items.FOOD = {
	{ name = "island_items:cooked_rice", kcal = 700, ill_p = 0.005, done = "吃了一餐飯" },
	{ name = "island_items:venison_cooked", kcal = 600, ill_p = 0.005, done = "吃了一塊烤鹿肉" },
	{ name = "island_items:fish_cooked", kcal = 330, ill_p = 0.005, done = "吃了一條烤魚" },
	{ name = "island_items:sweet_potato_cooked", kcal = 516, ill_p = 0.005, done = "吃了一份烤地瓜" },
	-- 刺莓：覆盆子類 52 kcal/100 g（USDA）；一把約 100 克【假設】
	{ name = "island_items:fruit", kcal = 52, ill_p = 0.02, done = "吃了一把刺莓" },
	{ name = "island_items:sweet_potato", kcal = 516, ill_p = 0.02, done = "啃了一份生地瓜，又硬又澀" },
	{ name = "island_items:fish_raw", kcal = 330, ill_p = 0.2, done = "生吃了一條魚，腥味很重" },
	{ name = "island_items:venison_raw", kcal = 550, ill_p = 0.25, done = "生吞了一塊生鹿肉，腥味很重" },
}

-- 一個單位的重量（公斤）。出處：SPEC 附錄 E 船貨表；沒有史料的是合理估計【假設】
island_items.KG = {
	["island_items:axe"] = 1.5, ["island_items:stone_axe"] = 1.2, ["island_items:stone_pick"] = 1.5,
	["island_items:stone_sword"] = 1.0, ["island_items:hoe"] = 2.0, ["island_items:iron_pot"] = 5.0,
	["island_items:knife"] = 0.5, ["island_items:flint_steel"] = 0.2,
	-- 裝水的容器滿的那一樣，重量由下面的 WATER_CONTAINERS 算（空的＋水）
	["island_items:fishing_net"] = 8.0, ["island_items:god_statue"] = 8.0,
	["island_items:rice"] = 0.6, ["island_items:cooked_rice"] = 0.5, ["island_items:log"] = 20,
	["island_items:branches"] = 2, ["island_items:bamboo_pole"] = 3, ["island_items:fruit"] = 0.1, ["island_items:melia_fruit"] = 0.1,
	["island_items:salt"] = 0.6, ["island_items:cloth"] = 1.5, ["island_items:rope"] = 5,
	["island_items:sharp_bamboo"] = 3, ["island_items:handle"] = 0.5, ["island_items:sharp_stone"] = 0.5,
	["island_items:venison_raw"] = 0.45, ["island_items:venison_cooked"] = 0.35,
	["island_items:dirt_pile"] = 20, -- 一擔土；不照一立方公尺的真實重量【假設】
	["island_items:paddy"] = 0.6, ["island_items:sweet_potato"] = 0.6,
	["island_items:sweet_potato_cooked"] = 0.5, ["island_items:fish_raw"] = 0.6,
	["island_items:fish_cooked"] = 0.45, ["island_items:mortar"] = 15,
	["island_nodes:wooden_post"] = 20, ["island_nodes:bamboo_wall"] = 13, ["island_nodes:bamboo_roof"] = 10,
	-- 牛車零件【假設：實物重量查無】：車輪＝原木×4（80 公斤）削去四分之一；車架＝原木×3＋繩（65 公斤）削去一些
	["island_items:cart_wheel"] = 60, ["island_items:cart_frame"] = 55,
}
-- 採集得到的東西、新作物（SPEC §3.5.3；出處見附錄 B「島上的植物」）
item("fiber", "纖維（一束）", "rope", 60)          -- 月桃葉鞘、林投葉撕下來的
item("rattan", "藤條", "rope", 30)                 -- 黃藤
item("thatch", "茅草（一捆）", "branches", 30)     -- 白茅
item("stone", "石塊", "sharp_stone", 20)           -- 溪床、碎石地撿的卵石
item("coconut", "椰子", "fruit", 20)
item("terminalia_nut", "欖仁果（一把）", "fruit", 60)
item("pandanus_fruit", "林投果", "fruit", 30)
item("melia_fruit", "苦楝子（一把）", "fruit", 60)
item("taro", "芋頭（一斤裝）", "sweet_potato", 99)
item("taro_cooked", "烤芋頭", "sweet_potato_cooked", 30)
item("peanut", "花生（一斤裝）", "paddy", 99)
for name, kg in pairs({ fiber = 0.5, rattan = 1, thatch = 3, stone = 2, coconut = 1.5, terminalia_nut = 0.1,
	pandanus_fruit = 1, taro = 0.6, taro_cooked = 0.5, peanut = 0.6,
	deadwood = 1, fire_drill = 0.5 }) do -- 枯枝一把、火鑽一副的重量【假設】
	island_items.KG["island_items:" .. name] = kg
end
-- 會燒的東西（SPEC §3.5.4）：掉在地上、裝在貨箱裡時，火燒到就沒了。木、竹、草、纖維、布、穀子；
-- 沒列的（鐵器、石器、鍋、鹽、生的肉和塊根…）燒不掉【簡化：不做烤焦、燒裂】。
-- 搭起來的構件會不會燒看它的節點資料（_fuel），不在這張表
island_items.FLAMMABLE = {}
for _, name in ipairs({ "log", "branches", "charred_wood", "bamboo_pole", "sharp_bamboo", "bamboo_tube_empty",
	"handle", "mortar", "rammer", "thatch", "fiber", "rattan", "rope", "cloth", "fishing_net",
	"rice", "paddy", "peanut" }) do
	island_items.FLAMMABLE["island_items:" .. name] = true
end
-- 礦石（SPEC §3.5.4）：每一種礦挖下來的東西。名字、一份多重都照 island_nodes 的礦表，不另外寫一份
for _, o in ipairs(island_nodes.ORES) do
	item(o.id, o.item_zh, o.base == "stone" and "sharp_stone" or "salt", o.stack)
	island_items.KG[o.item] = o.item_kg
end
-- 苧麻、線、布（SPEC §3.5.2、§3.5.3）。一份的重量照那一步的實際份量定，鏈上前後對得起來：
-- 一捆鮮莖 5 kg 含纖維約 4% → 刮出 4 把（0.05 kg）；一把績成一團線，脫膠少約 25% → 0.0375 kg；
-- 兩團線織一幅布條（耗損約一成）→ 0.068 kg，22 幅＝一匹 1.5 kg（跟船上的布一樣重）
item("ramie_root", "苧麻宿根（一把）", "sweet_potato", 99)   -- 船上帶來種的地下莖
item("ramie_stem", "苧麻莖（一捆）", "bamboo_pole", 20)           -- 割下來的鮮莖
item("ramie_fiber", "苧麻纖維（一把）", "rope", 99)
item("thread", "苧麻線（一團）", "rope", 99)
item("cloth_strip", "布條（一幅）", "cloth", 99)              -- 背帶織機織的窄幅布
item("clothes", "布衣（長袖上衣）", "cloth", 1)
item("net_panel", "網片", "fishing_net", 20)
for name, kg in pairs({ ramie_root = 0.4, ramie_stem = 5, ramie_fiber = 0.05, thread = 0.0375,
	cloth_strip = 0.068, clothes = 0.38, net_panel = 0.19 }) do
	island_items.KG["island_items:" .. name] = kg
end
island_items.KG["island_nodes:loom"] = 12 -- 挖空的一段圓木＋幾根竹木桿【假設】

-- 穿在身上的衣服有多保暖（SPEC §4.1）。clo＝ASHRAE 55 表 5.2.2.2B 的單件保暖值；
-- 開局身上那身單薄衣褲不是物品，寫在 island_body 的資料裡。穿上才算（SPEC §3.5.1「穿戴」）
island_items.WARMTH = {
	["island_items:clothes"] = { clo = 0.25 }, -- 薄長袖襯衫、薄長袖毛衣都是 0.25
}

-- 穿戴（SPEC §3.5.1「穿戴」）：衣物、護甲要穿上才算數；「穿著」記在持有物那一筆的 worn 欄上。一件一列：
--   slot   穿在哪一層：同一層同時只穿得了一件，不同層可以疊
--   state  穿著時的樣子（快照「身上」欄、旁人「看到」欄用）
--   on／off  穿上、脫下的字眼（回報用）
--   hands  穿著（舉著）時佔幾隻手：要兩手的射的東西（RANGED 的 two_hands）就放不了
-- 護甲的列在 arms.lua 加
island_items.WEARABLE = {
	["island_items:clothes"] = { slot = "shirt", state = "穿著", on = "穿上", off = "脫下" },
}
-- 穿、脫要多久（模擬秒）【全是假設：查無量測】。hand_＝拿在手上的那一類（木盾）舉起、收起
island_items.DRESS = { on_s = 60, off_s = 30, hand_on_s = 2, hand_off_s = 2 }

-- 這一層現在穿著的是哪一筆（沒有＝nil）
function island_items.worn_in_slot(held, slot)
	for _, it in ipairs(held or {}) do
		local w = it.worn and island_items.WEARABLE[it.name]
		if w and w.slot == slot then
			return it
		end
	end
end

-- 身上穿著的東西佔了幾隻手（舉著的木盾）
function island_items.hands_busy(held)
	local n, by = 0, nil
	for _, it in ipairs(held or {}) do
		local w = it.worn and island_items.WEARABLE[it.name]
		if w and w.hands then
			n, by = n + w.hands, by or it.name
		end
	end
	return n, by
end

-- 穿戴類的東西在「身上」欄後面的註記：「穿著」／「沒穿」（不是穿戴類＝nil）
function island_items.worn_note(it)
	local w = island_items.WEARABLE[it.name]
	if not w then
		return nil
	end
	return it.worn and w.state or ("沒" .. (w.state:gsub("著", "")))
end

-- 身上穿著的衣服比開局那身多出幾 clo（held＝身上的東西清單）：穿著的每一件加起來
--（ASHRAE 55：整套衣服的保暖值＝各件相加；同一層只穿得了一件）
function island_items.extra_clo(held)
	local sum = 0
	for _, it in ipairs(held or {}) do
		local w = it.worn and island_items.WARMTH[it.name]
		if w then
			sum = sum + w.clo
		end
	end
	return sum
end
-- 裝得了淡水的容器（SPEC §3.5.1）。一種容器一筆，順序＝沒指名時先用哪一種：
--   water_l   裝滿時裡面的水（公升）；empty_kg 空的重量（公斤），裝著水＝空的＋水（1 公升 1 公斤）
--   step_l    一格幾公升（一次喝一格；沒寫＝整個容器一格）
--   open_top  開口的容器：裝著水帶在身上，要端著慢慢走；什麼時候會灑看下面的 CARRY 表
--   on_fire   放在火上燒得開
--   short     回報裡的簡稱（沒寫＝zh）
--   raw[n] / boiled[n]  裝著 n 格生水／燒開過的水的那一樣物品（n＝格數，最大一格就是滿的）
--   raw_image[n] / boiled_image[n]  那一樣物品的縮圖檔名（一格一張：看得出裝了多少、燒開過沒有）；
--   tex  還沒畫的容器借誰的圖（短鍵；畫好了檔名對得上就自動換成自己的，見 item()）
-- 水囊沿用 L3 的數字【假設】；竹筒取刺竹中段一節（附錄 C：徑 10、壁 1.5、節間 30 cm → 約 1.1 L，取 1.0）；
-- 鐵鍋 5 kg 對應現代口徑約 36 cm 的生鐵鍋、標示 4–5.8 L，燒水不裝到滿口取 4 L【假設，附錄 E】
-- 木提桶（自己做，配方在 furnishing.lua）：口小、有提把，提著走不灑；放不上火。
-- 8 公升、空桶 2 公斤【假設：一手提得動的小桶；文獻只有「規大小木桶」，沒有尺寸】
item("wooden_bucket", "木提桶（空）", "mortar", 1)
local WATER_KG_PER_L = 1
island_items.WATER_CONTAINERS = {
	{ zh = "水囊", empty = "island_items:waterskin_empty", full = "island_items:waterskin_full",
		boiled_one = "island_items:waterskin_boiled",
		raw_image = { "island_item_waterskin_full.png" }, boiled_image = { "island_item_waterskin_boiled.png" },
		water_l = 1.8, empty_kg = 0.3 },
	{ zh = "竹筒", empty = "island_items:bamboo_tube_empty", full = "island_items:bamboo_tube_full",
		boiled_one = "island_items:bamboo_tube_boiled", stack = 10,
		raw_image = { "island_item_bamboo_tube_full.png" }, boiled_image = { "island_item_bamboo_tube_boiled.png" },
		water_l = 1.0, empty_kg = 0.9 }, -- 30 cm 一截，竹竿 1 m 3 kg 的三成【假設】
	{ zh = "鐵鍋", short = "鍋", empty = "island_items:iron_pot", -- short：回報裡的講法（「鍋裡還有 3 公升」）
		raw_image = { "island_item_iron_pot_water_1.png", "island_item_iron_pot_water_2.png",
			"island_item_iron_pot_water_3.png", "island_item_iron_pot_water_4.png" },
		boiled_image = { "island_item_iron_pot_boiled_1.png", "island_item_iron_pot_boiled_2.png",
			"island_item_iron_pot_boiled_3.png", "island_item_iron_pot_boiled_4.png" },
		water_l = 4, step_l = 1, empty_kg = 5.0, open_top = true, on_fire = true },
	-- 陶鍋：《番俗六考》「木扣，陶土為之，圓底縮口」。容量比照鐵鍋取 4 L【假設】；
	-- 重量＝3 公斤濕土燒成後的重量（firing.lua 的 WARES，算法見 SPEC 附錄 E）
	{ zh = "陶鍋", short = "鍋", empty = "island_items:clay_pot", tex = "iron_pot",
		water_l = 4, step_l = 1, empty_kg = 2.1, open_top = true, on_fire = true },
	-- 陶罐：縮口，背著走不會灑；10 L【假設】、6 公斤濕土。一次喝 2 L（格數少一點，物品才不會多到幾十樣）
	{ zh = "陶罐", empty = "island_items:clay_jar", tex = "iron_pot",
		water_l = 10, step_l = 2, empty_kg = 4.2 },
	-- 玻璃瓶：0.8 L、0.7 公斤【假設：十七、十八世紀的酒瓶約這個大小，憑印象、未查證】
	{ zh = "玻璃瓶", empty = "island_items:glass_bottle", full = "island_items:glass_bottle_full",
		boiled_one = "island_items:glass_bottle_boiled", tex = "waterskin_full", stack = 10,
		water_l = 0.8, empty_kg = 0.7 },
	{ zh = "木提桶", empty = "island_items:wooden_bucket", tex = "mortar",
		water_l = 8, step_l = 1, empty_kg = 2.0 },
}
-- 放得上火的鍋（on_fire）：空的那一樣帶 on_fire 群組，配方的工具欄寫這一類就認得（熬膠）。
-- 群組從上面這張表來，不另外手寫一份名單
for _, c in ipairs(island_items.WATER_CONTAINERS) do
	if c.on_fire then
		local groups = table.copy(core.registered_items[c.empty].groups or {})
		groups.on_fire = 1
		core.override_item(c.empty, { groups = groups })
	end
end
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
			[c.raw[n]] = { steps == 1 and (c.zh .. "（滿）") or ("%s（裝著 %s 公升水）"):format(c.zh, fmt_l(l)),
				c.raw_image and c.raw_image[n] or c.tex },
			[c.boiled[n]] = { steps == 1 and (c.zh .. "（滿，燒開過的水）")
				or ("%s（裝著 %s 公升燒開過的水）"):format(c.zh, fmt_l(l)), c.boiled_image and c.boiled_image[n] or c.tex },
		}
		for name, v in pairs(names) do
			if not core.registered_items[name] then
				item((name:gsub("^island_items:", "")), v[1], v[2], c.stack)
			end
			island_items.KG[name] = c.empty_kg + l * WATER_KG_PER_L
		end
		island_items.WATER_ITEM[c.raw[n]] = { c = c, n = n, l = l, boiled = false }
		island_items.WATER_ITEM[c.boiled[n]] = { c = c, n = n, l = l, boiled = true }
	end
	c.full = c.raw[steps]
	island_items.KG[c.empty] = c.empty_kg
end
-- 倒水的帳面單位（公升）：容器之間倒水以整公升記（SPEC §3.5.1「倒水」）。
-- 水囊 1.8 公升記 2 公升、竹筒 1、鍋一格 1——不做零頭【假設】
local POUR_UNIT_L = 1
for _, c in ipairs(island_items.WATER_CONTAINERS) do
	c.pour_l = math.ceil((c.step_l or c.water_l) / POUR_UNIT_L - 1e-9) * POUR_UNIT_L
end

-- 煮飯（cook_rice）一斤米要鍋裡有多少水（公升）。糙米煮飯米比水約 1：1.3–1.8（體積），取 1.5；
-- 一斤 600 g 糙米約 0.7 公升 → 水約 1.1 公升，取鍋的一格 1 公升（SPEC 附錄 E）
island_items.COOK_WATER_L = 1
-- 一斤米、鍋裡有幾公升水，煮出來是什麼（SPEC §3.5.1「煮飯要水：飯與粥」）。由多到少排，取第一筆水量夠的。
--   min_l  鍋裡至少這麼多水（公升）；n＝煮出幾份；zh＝回報怎麼叫；unit＝一份的量詞
-- 分界：一斤米約 0.7 公升。飯的米水體積比約 1：1.5、全粥 1：5（東京都西多摩保健所），取中點 1：3.25——
-- 2 公升（1：2.8）靠飯這一邊，算飯（偏軟）；3 公升（1：4.2）、4 公升（1：5.6）算粥。
-- 同一斤米熱量不變，粥分成比較多碗、每碗比較稀；幾碗【假設】：一碗連湯約 0.6 公斤
local RICE_KCAL_PER_JIN = 2100 -- 一斤糙米的熱量（大卡）；三餐飯各 700
island_items.COOK_RICE = {
	{ min_l = 4, product = "island_items:congee", n = 8, zh = "粥", unit = "碗" },
	{ min_l = 3, product = "island_items:congee_thick", n = 6, zh = "稠粥", unit = "碗" },
	{ min_l = island_items.COOK_WATER_L, product = "island_items:cooked_rice", n = 3, zh = "飯", unit = "餐" },
}
item("congee_thick", "稠粥（一碗）", "cooked_rice", 20) -- 縮圖暫用熟飯的（要另外畫，見回報）
item("congee", "粥（一碗）", "cooked_rice", 20)
for _, r in ipairs(island_items.COOK_RICE) do
	if r.product ~= "island_items:cooked_rice" then
		-- 一碗的重量＝（米 0.6 公斤＋水）÷ 碗數，不算煮掉的水氣【假設】；
		-- water_l＝一碗比一餐飯多出來的水（飯本身吸的那 1 公升，飯和粥都沒另外算）；煮過了，照燒開過的水算
		island_items.KG[r.product] = (island_items.KG["island_items:rice"] + r.min_l) / r.n
		table.insert(island_items.FOOD, 2, {
			name = r.product, kcal = RICE_KCAL_PER_JIN / r.n, ill_p = 0.005,
			water_l = (r.min_l - island_items.COOK_WATER_L) / r.n, water_boiled = true,
			done = "喝了一碗" .. r.zh,
		})
	end
end
-- 鍋裡有 l 公升水時，一斤米煮出什麼（COOK_RICE 的一筆；水不夠＝nil）
function island_items.cook_result(l)
	for _, r in ipairs(island_items.COOK_RICE) do
		if l >= r.min_l - 1e-9 then
			return r
		end
	end
end

-- 開口的容器（鍋）裝著水帶在身上：怎麼走、什麼時候灑（SPEC §3.5.1「端著水走」）。
-- 每一種移動方式、每一個動作一筆——灑不灑是它們的屬性，判定只查這張表（island_actors.carry_check）。
--   spill  true＝一開始做，開口容器裡的水就灑光；false＝不灑
--   zh     灑的時候回報怎麼講（接在「……，鍋裡的水灑光了」前面）；通則也用這句
--   why    為什麼這樣定（給人看，不進遊戲）
-- 動作的鍵＝意圖的 action 名（拆構件是 pick_up 的一種，另外一筆）；移動方式的鍵由 island_actors.step 算。
-- 灑不灑都是【假設】：文獻只有「端著水走會自己放慢」（walk_factor 的出處），沒有逐項動作的資料
island_items.CARRY = {
	-- 端著水走，速度是平常走路的幾成：成年人端一杯水、被要求不能灑時，自己選的舒適步速
	-- 從 1.06 降到 0.53 m/s（Santhiranayagam 等 2015，J NeuroEng Rehabil 12:58，表 1 年輕組）
	walk_factor = 0.5,
	-- 一步的高低差超過這麼多（公尺）＝手腳並用爬上去、跳下去或跌下去；一格（1 m）以內是平常的坡【假設】
	step_m = 1.5,
	slow_zh = "端著裝了水的%s，走得慢", -- 走路回報後面帶的一句
	feel_zh = "兩手端著裝了水的%s，走不快", -- 快照「身體」欄
	moves = {
		{ id = "walk", spill = false, zh = "在地上走（上下坡一格以內）", why = "自動放慢成小心端著走" },
		{ id = "wade", spill = false, zh = "涉過踩得到底的水", why = "水到腰，鍋端在胸前" },
		{ id = "swim", spill = true, zh = "下到踩不到底的水裡", why = "兩手要划水，鍋泡進水裡" },
		{ id = "climb", spill = true, zh = "手腳並用往上爬", why = "一步高過 step_m，兩手要攀" },
		{ id = "fall", spill = true, zh = "從高處落下", why = "一步落差超過 step_m" },
	},
	actions = {
		{ id = "attack", spill = true, zh = "追著獵物跑、動手打", why = "跑＋揮擊（人只有追獵物時會跑）" },
		{ id = "chop_tree", spill = true, zh = "掄斧頭砍樹", why = "兩手掄斧" },
		{ id = "till", spill = true, zh = "翻土整地", why = "兩手揮鋤" },
		{ id = "dig", spill = true, zh = "挖土", why = "兩手使力" },
		{ id = "sow", spill = true, zh = "彎腰下種", why = "一格一格彎腰" },
		{ id = "harvest", spill = true, zh = "彎腰收成", why = "一格一格彎腰割、拔" },
		{ id = "fish", spill = true, zh = "下手捕魚", why = "撒網、刺魚、徒手摸魚" },
		{ id = "gather", spill = true, zh = "伸手採集", why = "攀樹摘果、割草、拔藤" },
		{ id = "place", spill = true, zh = "搬構件搭起來", why = "兩手搬十幾公斤的構件" },
		{ id = "dismantle", spill = true, zh = "拆構件", why = "pick_up 指名裝好的構件時，兩手使力拆" },
		{ id = "sleep", spill = true, zh = "躺下睡著", why = "人躺平，鍋還在身上" },
		{ id = "craft", spill = false, zh = "加工（含燒開水）", why = "坐著做的手工，鍋擱在腿邊；燒開水用的就是這口鍋" },
		{ id = "cook_rice", spill = false, zh = "煮飯", why = "用的就是這口鍋" },
		{ id = "start_fire", spill = false, zh = "生火", why = "蹲著打火石，鍋擱在腿邊" },
		{ id = "fill_waterskin", spill = false, zh = "裝水、倒水", why = "" },
		{ id = "drink", spill = false, zh = "喝水", why = "" },
		{ id = "eat", spill = false, zh = "吃東西", why = "" },
		{ id = "pick_up", spill = false, zh = "撿東西、從貨箱拿", why = "一手扶鍋一手拿" },
		{ id = "put_down", spill = false, zh = "放下東西（含把鍋放在地上、放進貨箱）", why = "放下的鍋水還在" },
		{ id = "give", spill = false, zh = "把東西遞給人（含把鍋遞過去）", why = "" },
		{ id = "open", spill = false, zh = "開門", why = "" },
		{ id = "close", spill = false, zh = "關門", why = "" },
		{ id = "speak", spill = false, zh = "說話", why = "" },
		{ id = "observe", spill = false, zh = "看一圈", why = "" },
		{ id = "rest", spill = false, zh = "坐著歇", why = "" },
	},
}
island_items.CARRY.by = {}
for _, list in ipairs({ island_items.CARRY.moves, island_items.CARRY.actions }) do
	for _, e in ipairs(list) do
		island_items.CARRY.by[e.id] = e
	end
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
-- 工具壞了留下的東西【假設】：鐵頭＝整把減掉一支木柄（0.5）；火鐮的鋼片約 50 克；裂了的鍋重量不變
island_items.KG["island_items:axe_head"] = 1.0
island_items.KG["island_items:hoe_head"] = 1.5
island_items.KG["island_items:knife_blade"] = 0.35 -- 刀柄約 0.15 公斤；換上的木柄會削小，成品照刀的 0.5 算
island_items.KG["island_items:broken_handle"] = 0.5
island_items.KG["island_items:scrap_iron"] = 0.0375
island_items.KG["island_items:fire_steel"] = 0.05
island_items.KG["island_items:iron_pot_cracked"] = 5.0
-- 原木當柴（SPEC §3.5.1 添柴）：燒多久照重量比枝柴【假設：跟重量成正比】；
-- 整根沒劈開的點不著火，只添得進燒得正旺的火【假設：主代理對 Ken「火大就行」的讀法，待確認】
island_items.FUEL[#island_items.FUEL + 1] = {
	name = "island_items:log",
	frac = island_items.KG["island_items:log"] / island_items.KG[island_nodes.FIRE.whole_item],
	kindle = false,
	min_fire = island_nodes.FIRE.lively_fuel,
}
island_items.KG["island_nodes:stove"] = 26
island_items.KG["island_nodes:door"] = 17
-- 就地砌的牆：重量＝用掉的材料（沒有人拿得動，這個數只給通則印）
island_items.KG["island_nodes:rammed_earth_wall"] = 60
island_items.KG["island_nodes:stone_wall"] = 16
island_items.KG["island_items:rammer"] = 10 -- 【假設】
-- 熱量：芋 123、花生仁 544（一斤帶殼約七成是仁）、椰肉 354（一顆約 300 克肉）、欖仁種仁 549（一把約 30 克仁）kcal/100 g；
-- 林投果可食部分少【假設：一顆 300 大卡】。water_l＝吃下去同時補多少水（椰子水）
table.insert(island_items.FOOD, 2, { name = "island_items:taro_cooked", kcal = 738, ill_p = 0.005, done = "吃了一份烤芋頭" })
for _, f in ipairs({
	{ name = "island_items:coconut", kcal = 1060, ill_p = 0.005, water_l = 0.3, done = "剖開椰子，喝了椰子水、吃了椰肉" },
	{ name = "island_items:peanut", kcal = 2285, ill_p = 0.01, done = "剝了一斤花生吃" },
	{ name = "island_items:terminalia_nut", kcal = 165, ill_p = 0.01, done = "敲開欖仁果吃了裡面的仁" },
	{ name = "island_items:pandanus_fruit", kcal = 300, ill_p = 0.02, done = "啃了一顆林投果，纖維很粗" },
	-- 苦楝子有毒（SPEC §4.1 中毒、附錄 C）：toxin_units＝這一份是幾顆（一把 10 顆【假設】）。
	-- 吃下去的回報只講嘴裡嚐到的（《諸羅縣志》「實如小鈴，味苦」）；熱量查無【假設：幾乎沒有】
	{ name = "island_items:melia_fruit", kcal = 10, ill_p = 0.01, toxin_units = 10, done = "吃了一把苦楝子，很苦" },
}) do
	island_items.FOOD[#island_items.FOOD + 1] = f
end

-- 樹種（SPEC §3.5.3）：每一種樹有自己的樹幹、樹葉方塊（island_nodes.TREES：名字、樹形），
-- 是哪一種寫在方塊上；哪一帶長哪幾種由 island_mapgen 決定。這裡只管「拿得到什麼」：
-- fruit：結的果（item、一次摘幾個 n、月份 months、摘過幾天後再有 regrow_days）；
-- fiber：葉子能撕成纖維（一次撕幾束 n、撕過幾天後再有 regrow_days）
island_items.TREE_SPECIES = {
	coconut = { fruit = { item = "island_items:coconut", n = 4, months = { 1, 12 }, regrow_days = 90 } },
	terminalia = { fruit = { item = "island_items:terminalia_nut", n = 8, months = { 7, 10 }, regrow_days = 300 } },
	pandanus = { fiber = { n = 3, regrow_days = 120 }, -- 林投葉【假設】
		fruit = { item = "island_items:pandanus_fruit", n = 2, months = { 5, 6 }, regrow_days = 300 } },
	camphor = {},
	-- 苦楝：核果秋冬熟、整個冬天掛在枝上；臺灣確切月份查無【假設：十月到隔年二月】。一次摘幾把【假設】
	melia = { fruit = { item = "island_items:melia_fruit", n = 6, months = { 10, 2 }, regrow_days = 300 } },
	acacia = {},
	jiuqiong = {},
}
-- 灌叢也分種：月桃（葉鞘撕成纖維）、黃藤（藤條；林子裡才有）、其餘是叫不出名字的灌叢（沒有東西可採，不列在這裡）
-- months：哪幾個月才有（沒寫＝整年；{ 10, 2 }＝十月到隔年二月）
island_items.BUSH_SPECIES = {
	-- fruiting：採的是結的果（快照在結果的時候多寫一句「結著果」）
	-- 刺莓：四季開花結果（文獻）；一叢一次採幾把、隔多久再有查無【假設】
	rubus = { gives = "island_items:fruit", n = 4, regrow_days = 120, fruiting = true },
	alpinia = { gives = "island_items:fiber", n = 3, regrow_days = 120 },
	rattan = { gives = "island_items:rattan", n = 2, regrow_days = 180, loose = { "藤" } }, -- loose：對象裡的統稱
}
-- 名字只寫一次（在方塊那邊）；兩邊的種類要對得上，少一邊開機就報錯
for id, sp in pairs(island_items.TREE_SPECIES) do
	sp.zh = assert(island_nodes.TREES[id], "island_nodes.TREES 沒有這種樹：" .. id).zh
end
for id in pairs(island_nodes.TREES) do
	assert(island_items.TREE_SPECIES[id], "island_items.TREE_SPECIES 沒有這種樹：" .. id)
end
for id, sp in pairs(island_items.BUSH_SPECIES) do
	sp.zh = assert(island_nodes.BUSHES[id], "island_nodes.BUSHES 沒有這種灌叢：" .. id).zh
end
-- pos 那個方塊是哪一種樹／哪一種叫得出名字的灌叢：回傳資料與代號；不是就 nil
function island_items.tree_species(pos)
	local id = island_nodes.species_of(core.get_node(pos).name)
	return island_items.TREE_SPECIES[id or ""], island_items.TREE_SPECIES[id or ""] and id or nil
end
function island_items.bush_species(pos)
	local id = island_nodes.species_of(core.get_node(pos).name)
	return island_items.BUSH_SPECIES[id or ""], island_items.BUSH_SPECIES[id or ""] and id or nil
end

-- 各種肉（SPEC 附錄 C「肉與蛋」）：一塊＝生 0.45 公斤、烤過 0.35 公斤。
-- kcal100：生肉每 100 克的熱量；生的、熟的、火邊烤的做法都由這張表產生（鹿肉沿用上面的舊定義）
-- 生的、熟的各一張縮圖（每種肉形狀不同：五花、牛排、羊排、雞腿…，熟的是褐色）：檔名照物品代號，item() 自己找
local MEAT_RAW_KG, MEAT_COOKED_KG = 0.45, 0.35
local MEAT_COOK_GAIN = 600 / 550 -- 烤過好消化一些：跟鹿肉同一個比例
island_items.MEATS = {
	{ id = "pork", zh = "豬肉", kcal100 = 200 },      -- 食藥署資料庫 123–212，取 200
	{ id = "goat_meat", zh = "羊肉", kcal100 = 140 },    -- 109–170
	{ id = "beef", zh = "牛肉", kcal100 = 99 },          -- 水牛肉 99（USDA）；黃牛肉沒有另外分
	{ id = "chicken_meat", zh = "雞肉", kcal100 = 196 },   -- 土雞 196
	{ id = "muntjac_meat", zh = "山羌肉", kcal100 = 120 }, -- 查無，用鹿肉 120 代【假設】
	{ id = "bear_meat", zh = "熊肉", kcal100 = 161 },      -- 熊肉（生）161（USDA）
	{ id = "hare_meat", zh = "兔肉", kcal100 = 114 },      -- 野兔肉（生）114（USDA）
	{ id = "horse_meat", zh = "馬肉", kcal100 = 133 },     -- 馬肉（生）133（USDA）
}
for _, m in ipairs(island_items.MEATS) do
	local raw, cooked = "island_items:" .. m.id .. "_raw", "island_items:" .. m.id .. "_cooked"
	item(m.id .. "_raw", "生" .. m.zh .. "（一塊）", "venison_raw", 60) -- 還沒畫的肉先借鹿肉的圖
	item(m.id .. "_cooked", "熟" .. m.zh .. "（一塊）", "venison_cooked", 60)
	island_items.KG[raw], island_items.KG[cooked] = MEAT_RAW_KG, MEAT_COOKED_KG
	local kcal = math.floor(m.kcal100 * MEAT_RAW_KG * 10 + 0.5)
	table.insert(island_items.FOOD, 2, { name = cooked, kcal = math.floor(kcal * MEAT_COOK_GAIN + 0.5),
		ill_p = 0.005, done = "吃了一塊烤" .. m.zh })
	island_items.FOOD[#island_items.FOOD + 1] = { name = raw, kcal = kcal, ill_p = 0.25,
		done = "生吞了一塊生" .. m.zh .. "，腥味很重" }
end
-- 放到發臭的生肉（SPEC §3.6 屍體：死後過了半天才割下來的肉）。一種生肉一樣，熱量跟那種生肉一樣；
-- 吃一塊發病的機率＝SPOILED_ILL_P【假設：發臭的肉十次有九次吃出病；原本照病原量算「一塊就病、三塊致死」，
-- 生病改成機率之後（SPEC §4.1）一次病就是一次病，沒有「多吃幾塊更重」】。
-- island_items.SPOILED[生肉的物品名]＝發臭的那一樣；食物表上記 spoiled＝已經壞了（通則照這一欄講）
local SPOILED_ILL_P = 0.9
island_items.SPOILED = {}
do
	local raws = { { item = "island_items:venison_raw", id = "venison", zh = "鹿肉" } }
	for _, m in ipairs(island_items.MEATS) do
		raws[#raws + 1] = { item = "island_items:" .. m.id .. "_raw", id = m.id, zh = m.zh }
	end
	for _, r in ipairs(raws) do
		local name = "island_items:" .. r.id .. "_spoiled"
		local kcal
		for _, f in ipairs(island_items.FOOD) do
			kcal = f.name == r.item and f.kcal or kcal
		end
		item(r.id .. "_spoiled", "發臭的生" .. r.zh .. "（一塊）", "venison_raw", 60)
		island_items.KG[name] = island_items.KG[r.item]
		island_items.SPOILED[r.item] = name
		island_items.FOOD[#island_items.FOOD + 1] = { name = name, kcal = kcal, ill_p = SPOILED_ILL_P, spoiled = true,
			done = "吃了一塊發臭的生" .. r.zh .. "，又酸又臭" }
	end
end

-- 獸皮（SPEC §3.6 屍體）：解體時整張剝下來的生皮，一頭一張，大小照那頭動物死的時候多重分三級。
-- 名字不用括號寫大小：回報裡括號會被當成份量去掉（「生鹿肉（一塊）」→「生鹿肉」），大小要留著。
--   from_body_kg 體重到這個數以上算這一級（公斤）；比最小那一級還輕的（雞、剛出生的小豬）剝不成一張
--   kg           這一級一張算多重（公斤；皮約佔活體重 7%，取這一級裡常見體重的數）
--   area_m2      一張大約多大（平方公尺）【假設】——留給以後鞣皮、做風箱時算用料，現在沒有規則用到
-- 出處見 SPEC 附錄 C「屍體、解體與獸皮」
island_items.HIDES = {
	{ id = "hide_small", zh = "小張獸皮", from_body_kg = 3, kg = 0.6, area_m2 = 0.3 },
	{ id = "hide_medium", zh = "中張獸皮", from_body_kg = 20, kg = 4, area_m2 = 1.0 },
	{ id = "hide_large", zh = "大張獸皮", from_body_kg = 150, kg = 25, area_m2 = 4.0 },
}
for _, h in ipairs(island_items.HIDES) do
	h.item = "island_items:" .. h.id
	item(h.id, h.zh, "cloth", 10, { hide = 1 })
	island_items.KG[h.item] = h.kg
end
-- 體重 body_kg 的動物剝得下哪一級的皮（太小＝nil）
function island_items.hide_for(body_kg)
	local best
	for _, h in ipairs(island_items.HIDES) do
		if body_kg >= h.from_body_kg then
			best = h
		end
	end
	return best
end

-- 雞蛋：母雞下的。一顆 40 克、約 46 大卡（土雞蛋 129 kcal/100 g，扣殼）
item("egg", "雞蛋", "island_item_egg.png", 60)
island_items.KG["island_items:egg"] = 0.04
table.insert(island_items.FOOD, 2, { name = "island_items:egg", kcal = 46, ill_p = 0.02, done = "吃了一顆雞蛋" })

-- 通則裡「擺構件怎麼寫」那一句，每一條能擺出來的東西共用這一份（SPEC 附錄 G「講到欄位怎麼寫的句子」）。
-- 只述事實：at 指的是東西自己佔的那一格——實局裡 at 都被寫成地面那一格實心的地。verb＝「擺」（不給）或「搭」（屋頂）
function island_items.place_at(verb)
	return ("（place，at 寫%s在哪一格——它要佔的那一格，要是空的格子）"):format(verb or "擺")
end
local PLACE_AT, ROOF_AT = island_items.place_at(), island_items.place_at("搭")

-- 兩種屋頂同一套規則（place 的支撐檢查：at 寫的那一格的前後左右要有構件）
local ROOF_USE = "可以搭在高處當屋頂" .. ROOF_AT .. "；那一格的旁邊要先有搭好的構件撐著"
	.. "（柱子、牆疊到那麼高，或另一片屋頂），不然擺不住；頭上有它就淋不到雨，底下的火也不會被雨澆熄"

-- 鹽與石灰（SPEC §3.4、§3.5.1、附錄 B）。
-- 粗鹽：島上把海水整鍋煎乾得到的，連苦滷一起結出來（苦、易受潮）；船上帶來的是「鹽」。兩種都能醃東西。
item("salt_crude", "粗鹽（一斤，海水煎乾的）", "salt", 99)
-- 海邊撿的：貝殼（牡蠣、蚶、螺的殼）、珊瑚石（打上岸的死珊瑚、礁岩碎塊）。成分九成五以上是碳酸鈣（附錄 B）
item("shell", "貝殼（一斤）", "sharp_stone", 99)
item("coral_stone", "珊瑚石（一塊）", "sharp_stone", 20)
-- 石灰：殼燒成生石灰、再灑水化開的熟石灰（蚵殼灰）
item("lime", "石灰（一斤，蚵殼灰）", "salt", 99)
for name, kg in pairs({ salt_crude = 0.6, shell = 0.6, coral_stone = 2, lime = 0.6 }) do
	island_items.KG["island_items:" .. name] = kg
end
-- 醃過的魚肉（SPEC §3.5.1）：生的東西抹鹽醃起來。熱量、生吃會不會鬧肚子跟生的一樣（鹽醃殺不完寄生蟲【假設】），
-- 重量照生的算（醃了出水會變輕，沒算【假設】）。能醃什麼＝所有生魚、生肉，從肉的資料表產生
island_items.SALTABLE = { { raw = "island_items:fish_raw", id = "fish_salted", zh = "鹹魚", unit = "一斤" },
	{ raw = "island_items:venison_raw", id = "venison_salted", zh = "鹹鹿肉", unit = "一塊" } }
for _, m in ipairs(island_items.MEATS) do
	island_items.SALTABLE[#island_items.SALTABLE + 1] = { raw = "island_items:" .. m.id .. "_raw",
		id = m.id .. "_salted", zh = "鹹" .. m.zh, unit = "一塊" }
end
do
	local raw_food = {}
	for _, f in ipairs(island_items.FOOD) do
		raw_food[f.name] = f
	end
	for _, s in ipairs(island_items.SALTABLE) do
		s.name = "island_items:" .. s.id
		item(s.id, s.zh .. "（" .. s.unit .. "）", s.raw == "island_items:fish_raw" and "fish_raw" or "venison_raw", 60)
		island_items.KG[s.name] = island_items.KG[s.raw]
		local f = raw_food[s.raw]
		-- 排在發臭的肉前面：沒指名吃什麼時，發臭的永遠最後才輪到（食物表的順序）
		local at = #island_items.FOOD + 1
		for i, fd in ipairs(island_items.FOOD) do
			if fd.spoiled then
				at = i
				break
			end
		end
		table.insert(island_items.FOOD, at, { name = s.name, kcal = f.kcal, ill_p = f.ill_p,
			done = "生吃了一塊" .. s.zh .. "，又鹹又腥" })
	end
end

-- 每樣東西的用法（SPEC §0 常識、附錄 G 通則）：只講它是什麼、拿它做某個動作會怎樣。
-- 做法（配方）、重量、能不能吃、構件拆下來得回什麼由 island_guide 從資料自動補，這裡不重寫。
island_items.USE = {
	["island_items:axe"] = "砍樹用（chop_tree）",
	["island_items:stone_axe"] = ("砍樹用（chop_tree）；砍同一棵樹要花鐵斧 %s 倍的時間"):format(STONE_WORK_X),
	["island_items:stone_sword"] = "石頭打出來的長刃，有刃有尖",
	["island_items:hoe"] = "整地用（till）；沒有它也能整地，慢四倍",
	["island_items:iron_pot"] = "煮飯用（cook_rice），要在火邊、要有米、鍋裡要有水（水少煮成飯，水多煮成粥）；熬糖、蒸糕、烙餅也用它（craft）",
	["island_items:clay_pot"] = "煮飯用（cook_rice），要在火邊、要有米、鍋裡要有水，跟鐵鍋一樣用；熬糖、蒸糕、烙餅也用它（craft）",
	["island_items:knife"] = "削竹竿、削木柄、削火鑽的工具；割得開皮肉（butcher）",
	["island_items:flint_steel"] = "生火用（start_fire），每次用掉" .. island_items.fuel_zh() .. "；往燒著的火裡添柴（add_fuel）不用它",
	["island_items:axe_head"] = "斧頭沒裝柄的鐵頭（木柄斷了剩下的，或鍛爐打出來的斧刃）；裝上木柄又是一把斧頭",
	["island_items:hoe_head"] = "鋤頭沒裝柄的鐵頭（木柄斷了剩下的，或鍛爐打出來的鋤刃）；裝上木柄又是一把鋤頭",
	["island_items:knife_blade"] = "沒裝柄的刀身（刀柄壞了剩下的，或鍛爐打出來的）；裝上木柄又是一把刀",
	["island_items:broken_handle"] = ("能當柴生火（start_fire），只燒得了一根完好枝柴的 %d 分之一那麼久，燒到火熄剩下一截殘柴")
		:format(math.floor(1 / BROKEN_HANDLE_FRAC + 0.5)),
	["island_items:fishing_net"] = "在有魚的水邊捕魚用（fish），比徒手捕得多",
	["island_items:sharp_bamboo"] = "在有魚的水邊刺魚用（fish），比徒手捕得多",
	["island_items:rice"] = "要煮過才能吃（cook_rice）：一斤米加 " .. fmt_l(island_items.COOK_WATER_L)
		.. " 公升水煮成三餐飯；鍋裡的水有 3 公升煮成六碗稠粥，4 公升煮成八碗粥，米一樣多、粥比較稀",
	["island_items:congee_thick"] = "米加很多水煮的（cook_rice，一斤米、鍋裡 3 公升水）；一碗的米是一餐飯的一半，喝下去也補到水",
	["island_items:congee"] = "米加很多水煮的（cook_rice，一斤米、鍋裡 4 公升水）；比稠粥稀，一碗的米不到一餐飯的四成，喝下去也補到水",
	["island_items:cooked_rice"] = "用鐵鍋在火邊把米煮熟得到（cook_rice）",
	["island_items:paddy"] = "稻子的種子，撒在整好的田裡（sow）；舂過變成米",
	["island_items:sweet_potato"] = "能種在整好的田裡（sow）；生吃又硬又澀",
	["island_items:log"] = ("砍倒樹得到的木料；整根點不著火（生不了火），火燒得正旺時可以添進去（add_fuel），燒得了一根枝柴的 %d 倍久")
		:format(math.floor(island_items.KG["island_items:log"] / island_items.KG[island_nodes.FIRE.whole_item] + 0.5)),
	["island_items:branches"] = "生火的柴（start_fire），也能添進燒著的火（add_fuel）；砍倒樹會有（砍竹子沒有枝柴，竹竿本身能當柴）；一根燒到火熄，剩下一截殘柴",
	["island_items:deadwood"] = "樹下撿來的（gather），不必有工具；能當柴生火（start_fire）或添進燒著的火（add_fuel）；也能削成木柄、火鑽",
	["island_items:charred_wood"] = ("燒過的柴剩下的一截；還能當柴生火（start_fire）或添進燒著的火（add_fuel）；只燒得了一根完好枝柴的 %d 分之一那麼久，燒完什麼都不剩")
		:format(math.floor(1 / island_nodes.FIRE.stub_frac + 0.5)),
	["island_items:bamboo_pole"] = "砍倒竹子得到（chop_tree）；也能當柴生火（start_fire）、添進燒著的火（add_fuel），燒得跟一根枝柴一樣久",
	["island_items:fruit"] = "刺莓叢上結的紅色小果（gather）",
	["island_items:melia_fruit"] = "苦楝樹上結的黃色小果（gather）；味道很苦",
	["island_items:handle"] = "枝柴削成的木柄",
	["island_items:rope"] = "綁東西用，用一次少一條；也能拿來牽牲口（lead）、拴牲口（tether），解下來（release）還是一條繩子",
	["island_items:cloth"] = "一匹布，能裁成布條（craft，做法「裁布條」）",
	["island_items:ramie_root"] = "苧麻的地下莖，種在整好的田裡（sow）；種一次年年割得到莖，旱的時候不長但不會死",
	["island_items:ramie_stem"] = "在田裡割苧麻得到（harvest）；刮掉外皮剩下的是苧麻纖維",
	["island_items:ramie_fiber"] = "苧麻莖刮出來的；績成苧麻線，也能搓成繩子",
	["island_items:thread"] = "苧麻纖維一根根接起來、捻成的線；在織布機旁邊能織成布條，也能結成網片、縫衣服",
	["island_items:cloth_strip"] = "背帶織機織出來的窄幅布，22 幅疊起來就是一匹布的份量；能縫成布衣",
	["island_items:clothes"] = "穿上（put_on）才算數，帶在身上沒穿的不保暖；穿著、身上是乾的時候比只穿自己原本那身單薄衣褲暖一些，濕透了就不保暖；脫下用 take_off",
	["island_items:net_panel"] = "苧麻線結成的一片網；八片加上石塊當網墜就是一張漁網",
	["island_nodes:loom"] = "背帶織布機：挖空的圓木槽加竹木桿；可以擺在地上" .. PLACE_AT .. "；人坐在它旁邊才能把苧麻線織成布條",
	["island_items:mortar"] = "舂米的工具",
	["island_items:dirt_pile"] = "挖地得到（dig；土、草地、沙地、碎石地都挖得起來）；放下去變成一格土" .. PLACE_AT,
	["island_items:fish_raw"] = "捕魚得到（fish）",
	["island_items:fiber"] = "從月桃、林投採來（gather）；搓成繩子；能當火絨",
	["island_items:rattan"] = "從黃藤採來（gather）；兩條做得成一條繩子（藤繩）",
	["island_items:thatch"] = "在草地上割來（gather）；蓋茅草頂、和土做牆；能當火絨",
	["island_items:stone"] = "在碎石地、溪床撿來（gather），或用鎬從石頭地敲下來（dig）；敲成尖石",
	["island_items:stone_pick"] = "敲礦、敲石頭地用（dig）",
	["island_items:sharp_stone"] = ("石塊敲出來、有刃口的石片；能削木頭和竹，要花刀 %s 倍的時間；割得開皮肉（butcher）"):format(STONE_WORK_X),
	["island_items:coconut"] = "從椰子樹摘來（gather）；吃的時候連椰子水一起喝，解一點渴",
	["island_items:terminalia_nut"] = "夏秋從欖仁樹摘來（gather）",
	["island_items:pandanus_fruit"] = "五六月從林投摘來（gather）",
	["island_items:taro"] = "能種在整好的田裡（sow）；生的不能吃，要在火邊烤過",
	["island_items:peanut"] = "能種在整好的田裡（sow）；剝了殼就能吃",
	["island_nodes:thatch_roof"] = ROOF_USE,
	-- 露天淋大雨會垮（_rain_days）的牆：捱得住幾個大雨天由 island_guide 從方塊定義印，這裡不寫數字
	["island_nodes:earth_wall"] = "和了茅草的泥就地砌成的牆；身邊哪一面有牆，那一面的風就吹不到",
	["island_nodes:rammed_earth_wall"] = "土一層層夯實、就地築成的牆；身邊哪一面有牆，那一面的風就吹不到",
	["island_nodes:stone_wall"] = "石塊就地一塊塊疊成的牆，不用泥；身邊哪一面有牆，那一面的風就吹不到；不怕雨",
	["island_items:rammer"] = "築夯土牆的工具",
	["island_nodes:bamboo_fence"] = "可以立起來當籬笆" .. PLACE_AT .. "；一格半高，山豬、豬、羊、牛、雞過不去，鹿跳得過，人翻得過；不擋風",
	["island_nodes:door"] = "可以立在門口" .. PLACE_AT .. "；有兩格高，上面那一格要空著；關著（close）跟牆一樣，擋風，人和牲口都過不去；開著（open）人和牲口都走得過，不擋風",
	["island_nodes:stove"] = ("石塊和泥就地砌成的爐；在沒生火的灶裡生火（start_fire，target 寫灶的編號），一根柴燒得了 %d 個小時，"
		.. "是露天火堆的 %d 倍久；灶裡燒著火時可以往裡面添柴（add_fuel）；灶裡的火一樣可以煮飯、烤東西、取暖，露天的話一樣會被雨澆熄；火熄了灶還在，可以再生火；不擋風")
		:format(core.registered_nodes["island_nodes:stove_lit"]._burn_s / 3600,
			core.registered_nodes["island_nodes:stove_lit"]._burn_s / core.registered_nodes["island_nodes:campfire"]._burn_s),
	["island_items:egg"] = "母雞下的，在母雞附近的地上撿得到；可以生吃，也可以在火邊煨熟",
	["island_nodes:wooden_post"] = "可以立在地上" .. PLACE_AT .. "；一根疊得上另一根的頂上",
	["island_nodes:bamboo_wall"] = "可以搭起來當牆" .. PLACE_AT .. "；一片疊得上另一片的頂上；身邊哪一面有牆，那一面的風就吹不到",
	["island_nodes:bamboo_roof"] = ROOF_USE,
}

-- 礦石：從哪裡來照礦表講（拿它能做什麼由配方自動補）
for _, o in ipairs(island_nodes.ORES) do
	island_items.USE[o.item] = "從" .. o.site_zh .. "挖來（dig）"
end
-- 鹽與石灰（SPEC §3.4、§3.5.1）
for name, use in pairs({
	["island_items:salt"] = "船上帶來的鹽；抹在生魚、生肉上可以醃起來（craft）",
	["island_items:shell"] = "海邊的沙灘上撿來（gather）；牡蠣、蚶、螺的殼，跟柴堆在一起燒得成石灰",
	["island_items:coral_stone"] = "海邊的沙灘上撿來（gather）；打上岸的死珊瑚、礁岩碎塊，跟柴堆在一起燒得成石灰",
	["island_items:lime"] = "貝殼或珊瑚石燒過、灑水化開的白色粉末；拌進土裡夯成三合土牆",
	["island_nodes:lime_earth_wall"] = "土拌石灰、就地一層層夯實的牆；身邊哪一面有牆，那一面的風就吹不到；露天淋大雨也會壞，但比夯土牆捱得久得多",
}) do
	island_items.USE[name] = use
end
-- 三合土牆、石灰堆的重量照配方的材料算（crafts.lua）
for _, s in ipairs(island_items.SALTABLE) do
	local plain = s.zh:gsub("^鹹", "")
	island_items.USE[s.name] = "用鹽醃過的生" .. plain .. "；生吃跟沒醃的一樣容易鬧肚子；可以在火邊烤熟"
end

-- 裝水的容器：用法從容器表產生，每一種講法一樣、數字照表；每一句都對得上 §3.5.1 的規則
local function closed(c)
	return not c.open_top
end
island_items.closed_container = closed
island_items.WATER_USE = {} -- 空容器 → 裝著水的時候怎麼用（不分水量的一句，通則用）
for _, c in ipairs(island_items.WATER_CONTAINERS) do
	local cap = fmt_l(c.water_l)
	-- 裝水的規則（SPEC §4.3 裝水，D70）：水從哪裡來寫在 with；溪水、井水要伸手搆得到，世界不帶他走過去
	local fill = "裝水（fill_waterskin，with 寫水從哪裡來）一次裝滿，裝得下 " .. cap .. " 公升；溪水、井水就在旁邊才裝得到"
	if c.on_fire then
		fill = fill .. "；裝了水、在燒著的火邊可以把水燒開（craft，做法「燒開水」）"
	end
	island_items.USE[c.empty] = island_items.USE[c.empty] and (island_items.USE[c.empty] .. "；" .. fill) or fill
	-- 倒水：裝水的容器之間都能倒（SPEC §4.3 裝水：target＝倒進去的、with＝倒出來的）
	local pour_use = "裡面的水可以倒進別的裝水的容器（fill_waterskin，target 寫要倒進去的那個容器，with 寫這一個）"
	-- 裝著水的這個容器怎麼用。head＝開頭那半句：一樣物品一句時講裡面有幾公升；
	-- 通則把同一種容器併成一條（SPEC 附錄 G），那一條用不分水量的講法
	local function held_use(head, boiled)
		local s = head .. "可以喝（drink），"
		if c.steps == 1 then
			s = s .. "一次喝完，喝完變成空" .. c.zh
		else
			s = s .. "一次喝 " .. fmt_l(c.step_l) .. " 公升"
		end
		if c.open_top then
			local sp = {}
			for _, e in ipairs(island_items.CARRY.moves) do
				sp[#sp + 1] = e.spill and e.zh or nil
			end
			for _, e in ipairs(island_items.CARRY.actions) do
				sp[#sp + 1] = e.spill and e.zh or nil
			end
			s = s .. "；" .. (c.short or c.zh) .. "口是開的，帶在身上走路是兩手端著慢慢走，水不會灑；"
				.. table.concat(sp, "、") .. "，水會灑光；放在地上、放進貨箱、遞給人不會灑"
		end
		if c.on_fire then
			s = s .. "；火邊可以拿它煮飯（cook_rice，一斤米要 " .. fmt_l(island_items.COOK_WATER_L) .. " 公升水；鍋裡有 3 公升以上煮出來是粥）"
		end
		s = s .. "；" .. pour_use
		if c.on_fire and not boiled then
			s = s .. "；在燒著的火邊可以燒開（craft，做法「燒開水」）"
		end
		return s
	end
	for n = 1, c.steps do
		for _, boiled in ipairs({ false, true }) do
			local name = island_items.water_item(c, n, boiled)
			local w = island_items.WATER_ITEM[name]
			island_items.USE[name] = held_use("裡面有 " .. fmt_l(w.l) .. " 公升" .. (boiled and "燒開過的淡水" or "淡水") .. "，", boiled)
		end
	end
	island_items.WATER_USE[c.empty] = held_use("裝著水的時候（看得出裝了幾公升、燒開過沒有）：", true)
end

for _, spoiled in pairs(island_items.SPOILED) do
	island_items.USE[spoiled] = "從已經發臭的屍體上割下來的肉（butcher）"
end
for _, h in ipairs(island_items.HIDES) do
	island_items.USE[h.item] = "解體動物的屍體時整張剝下來的皮（butcher）；還沒有處理過，刮掉肉和油、晾乾了是生皮（craft 刮皮）"
end

-- 拿得起來的東西（會在背包、手上、地上出現的）：所有 craftitem，加上做好先拿在手上的構件
-- （配方的產物是方塊、又不是就地砌的）。每一樣都要有自己的縮圖（SPEC §10），selftest 照這份清單查
function island_items.carriable()
	local set = {}
	for name in pairs(core.registered_items) do
		if name:find("^island_") and not core.registered_nodes[name] then
			set[name] = true
		end
	end
	for _, r in ipairs(island_items.RECIPES) do
		if r.product and core.registered_nodes[r.product] and not r.in_place then -- 開爐、重打沒有固定的成品
			set[r.product] = true
		end
	end
	local out = {}
	for name in pairs(set) do
		out[#out + 1] = name
	end
	table.sort(out)
	return out
end

-- 別處註冊的東西（木炭、陶器、鐵器、食物表、做好先拿在手上的構件…）不經過上面的 item()：
-- 全部載完後走一遍，有自己的縮圖檔的一律換成那一張（構件連手上、地上看到的一起換）。
-- 沒寫 wield_image 的構件，引擎會拿方塊貼圖拼一顆小方塊，茅草頂、竹門都成了一塊色塊
function island_items.wire_icons()
	for _, name in ipairs(island_items.carriable()) do
		local def = core.registered_items[name] or core.registered_nodes[name]
		local own = own_icon(name)
		local is_node = core.registered_nodes[name] ~= nil
		if own and (def.inventory_image ~= own or (is_node and def.wield_image ~= own)) then
			core.override_item(name, { inventory_image = own, wield_image = is_node and own or nil })
		end
	end
end
core.register_on_mods_loaded(island_items.wire_icons)
dofile(core.get_modpath("island_items") .. "/icon_pending.lua")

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
		-- 點不著的（整根原木）不算生火用的柴；殘柴是燒剩的，不列
		if f.name ~= island_nodes.FIRE.stub_item and f.kindle ~= false then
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
-- 認群組，不認名字：樹幹（tree）和竹（bamboo）都是「幹」
local function is_trunk(name)
	return core.get_item_group(name, "tree") > 0 or core.get_item_group(name, "bamboo") > 0
end
island_items.is_trunk = is_trunk

-- 回傳這棵樹的所有節點（幹向上延伸，葉在幹頂周圍 2 格內）
function island_items.collect_tree(base_pos)
	local trunk, leaves = {}, {}
	local p = vector.new(base_pos)
	local trunk_name = core.get_node(p).name
	if not is_trunk(trunk_name) then
		return nil
	end
	-- 往下找到幹的最底（避免從半腰砍的計算誤差）
	while is_trunk(core.get_node(vector.offset(p, 0, -1, 0)).name) do
		p = vector.offset(p, 0, -1, 0)
	end
	local base = vector.new(p)
	while is_trunk(core.get_node(p).name) do
		trunk[#trunk + 1] = vector.new(p)
		p = vector.offset(p, 0, 1, 0)
	end
	local top = vector.offset(p, 0, -1, 0)
	local minp = vector.offset(top, -2, -2, -2)
	local maxp = vector.offset(top, 2, 3, 2)
	for _, lp in ipairs(core.find_nodes_in_area(minp, maxp, { "group:leaves" })) do
		leaves[#leaves + 1] = lp
	end
	return {
		base = base,
		trunk = trunk,
		leaves = leaves,
		is_bamboo = core.get_item_group(trunk_name, "bamboo") > 0,
	}
end

-- 砍倒：移除節點、在基部掉落原木/竹竿與枝柴（引擎 item entity，看得到撿得走）
function island_items.fell_tree(tree)
	-- 樹上掛著果（自己這一種的樹葉是「有果」的樣子）：砍倒了果跟著掉下來，數量跟摘一次一樣
	local sp, id = island_items.tree_species(tree.base)
	local fruit = false
	for _, lp in ipairs(tree.leaves) do
		local name = core.get_node(lp).name
		fruit = fruit or (core.get_item_group(name, "fruit") > 0 and island_nodes.species_of(name) == id)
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
		if fruit and sp and sp.fruit then
			drop(sp.fruit.item .. " " .. sp.fruit.n, 0.2, -0.7)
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
		local name, count, used, hw = island_items.parse_stack(self.itemstring)
		-- 新舊跟角色看到的是同一個寫法（十分制，SPEC §4.6）
		core.chat_send_player(clicker:get_player_name(), ("地上的東西：%s ×%d（共約 %.1f 公斤）"):format(
			island_items.label(name, used, hw), count, island_items.kg(name) * count))
	end
	ent.on_punch = function() end
end

dofile(core.get_modpath("island_items") .. "/furnishing.lua")
dofile(core.get_modpath("island_items") .. "/wear.lua")
dofile(core.get_modpath("island_items") .. "/strike.lua")
dofile(core.get_modpath("island_items") .. "/firing.lua")
dofile(core.get_modpath("island_items") .. "/food.lua")
dofile(core.get_modpath("island_items") .. "/crafts.lua")
dofile(core.get_modpath("island_items") .. "/animal_parts.lua") -- 要接在配方表之後
dofile(core.get_modpath("island_items") .. "/crate.lua")
dofile(core.get_modpath("island_items") .. "/charcoal.lua")
dofile(core.get_modpath("island_items") .. "/cart.lua")
dofile(core.get_modpath("island_items") .. "/method_no.lua") -- 做法編號（SPEC §4.3；D70）
dofile(core.get_modpath("island_items") .. "/arms.lua") -- 要接在磨損、拿來打、配方、皮骨角、煉鐵的表之後

-- 會燒的東西（SPEC §3.5.4；上面 FLAMMABLE 那張表的後半）：2027-01-01 同一天新增的物品裡，木、竹、草、纖維、布、
-- 羽毛、穀子做的。放在最後是因為這些物品散在各個檔裡註冊，要等全部載完才核得到有沒有這樣東西
for _, name in ipairs({ "broken_handle", "deadwood", "fire_drill", "charcoal", "plank", "rice_straw", "cane_top",
	"ramie_stem", "ramie_fiber", "thread", "cloth_strip", "clothes", "net_panel", "cart_wheel", "cart_frame",
	"tongs", "wooden_bucket", "wheat", "feather" }) do
	assert(core.registered_items["island_items:" .. name], "會燒的東西表列了不存在的物品：" .. name)
	island_items.FLAMMABLE["island_items:" .. name] = true
end
