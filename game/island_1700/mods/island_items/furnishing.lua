-- 建築構件第三批、家具、存放、照明、木牌用到的物品、重量、用法與做法
-- （SPEC §4.5「構件總表」、§3.5.1「存放」「照明」；方塊本身在 island_nodes/furnishing.lua）。
-- 另開一個檔的理由同那邊：少跟同時在改 init.lua、crafts.lua 的工作互相蓋掉。
-- 這個檔在磨損表、配方表之前載入；配方放在 island_items.FURNISHING_RECIPES，crafts.lua 在算「拆除得回」之前接進配方表。

local function item(name, desc, tex, stackmax, groups)
	core.register_craftitem("island_items:" .. name, {
		description = desc,
		inventory_image = "island_item_" .. tex .. ".png", -- 先借現有的圖；自己的縮圖另外畫
		stack_max = stackmax or 1,
		groups = groups,
	})
end
local KG, USE = island_items.KG, island_items.USE
local PLACE_AT = island_items.place_at()

-- ------------------------------------------------------------------
-- 物品
-- ------------------------------------------------------------------
-- 木板：原木順著木紋劈開、削平（沒有鋸）。一段原木 20 kg 劈成兩片、各約 6 kg，其餘是削掉的邊料【假設】
item("plank", "木板", "log", 20)
KG["island_items:plank"] = 6
USE["island_items:plank"] = "原木劈開削平的厚板"

-- 花生油：一份約 0.1 公升（一盞油燈添一次的量）。
-- 《諸羅縣志》「油取於麻、於菜子、於落花生」、蔣志「塗豆（一名落花生，可作油）」；一斤帶殼花生約七成是仁（0.42 kg）【假設】，
-- 用臼搗、加熱、擠出來的土法得油少【假設：約兩成，得 90 克上下；得油率沒有查到可用的數字】
item("peanut_oil", "花生油（一份）", "waterskin_full", 20)
KG["island_items:peanut_oil"] = 0.1
island_nodes.LAMP_OIL[#island_nodes.LAMP_OIL + 1] = "island_items:peanut_oil"
-- 別的工作加的獸脂、蠟：那樣物品存在才算燈油（id 是照共用命名的格式猜的，合併時對一次）
island_items.LAMP_OIL_MAYBE = { "island_items:tallow", "island_items:beeswax" }

-- 曬魚曬肉不在這裡：那是「放著等」的加工（island_items/food.lua 的 PROCESSES、island_nodes.register_process）

-- ------------------------------------------------------------------
-- 構件的重量（公斤；大約是用掉的材料）與用法。就地做的（木櫃）沒有人拿得動，重量只給通則印
-- ------------------------------------------------------------------
for name, kg in pairs({
	plank_wall = 18, ladder = 9, scaffold = 12, fence_gate = 6, plank_door = 18,
	straw_mat = 3, bamboo_bed = 18, table = 18, stool = 7, flag = 4.5,
	wooden_chest = 18, basket = 1.5, cloth_sack = 1.5, bamboo_shelf = 12, cabinet = 36,
	torch = 1, oil_lamp = 2, sign = 6,
}) do
	KG["island_nodes:" .. name] = kg
end
-- 開局的貨箱：空箱多重跟木箱同一個數【假設：待 Ken 確認——轉述 Ken「貨箱本身 18 公斤」】
KG[island_nodes.CARGO_CRATE] = KG["island_nodes:wooden_chest"]

-- lead＝開頭那一句（不給＝擺得出來的那一句；木櫃是就地做的、擺不了，開頭另外講）
local function store_line(name, lead)
	local def = core.registered_nodes[name]
	local s = def._store
	local where = s.on and "上面" or "裡面"
	-- 放得下多重照那一列資料；沒寫 kg（開局的貨箱）就不講上限
	return (lead or ("可以擺在地上" .. PLACE_AT)) .. ("；%s放得了東西%s：放（put_down，to 寫它的編號）、拿（pick_up，target 寫%s那一行的編號）；走近才看得到%s有什麼；誰都拿得到")
		:format(where, s.kg and ("，最多約 %d 公斤"):format(s.kg) or "", where, where)
		.. (def._portable and "；空的時候整個拿得起來（pick_up）" or "；拆掉的時候上面、裡面的東西落在地上")
end
USE["island_nodes:plank_wall"] = "可以搭起來當牆" .. PLACE_AT .. "；身邊哪一面有牆，那一面的風就吹不到"
USE["island_nodes:ladder"] = "可以立在陡坡、岩壁前面那一格" .. PLACE_AT .. "；一架接得上另一架的頂上；"
	.. "人從梯子那一格往前走，接了幾架就多爬得上幾格高；人走得過，不擋風、不遮雨"
USE["island_nodes:scaffold"] = "可以立在地上" .. PLACE_AT .. "；一座疊得上另一座的頂上；踩得上去、撐得住別的構件；不擋風、不遮雨"
USE["island_nodes:fence_gate"] = "可以立在籬笆的缺口" .. PLACE_AT .. "；一格半高，關著（close）跟竹籬一樣：山豬、豬、羊、牛、雞過不去，鹿跳得過，人翻得過；"
	.. "開著（open）人和牲口都走得過；不擋風"
USE["island_nodes:plank_door"] = "可以立在門口" .. PLACE_AT .. "；有兩格高，上面那一格要空著；關著（close）跟牆一樣，擋風，人和牲口都過不去；"
	.. "開著（open）人和牲口都走得過，不擋風"
USE["island_nodes:straw_mat"] = ("可以鋪在地上" .. PLACE_AT .. "；人走得過；躺在上面睡（sleep，target 寫它的編號）比直接睡在地上不容易冷；"
	.. "整張拿得起來（pick_up）")
USE["island_nodes:bamboo_bed"] = "可以擺在地上" .. PLACE_AT .. "；人走得過；躺在上面睡（sleep，target 寫它的編號），離了地，比睡草蓆更不容易冷"
USE["island_nodes:table"] = "可以擺在地上" .. PLACE_AT .. "；占一格，跟一格高的土石一樣要跨上去才過得去；不擋風、不遮雨"
USE["island_nodes:stool"] = "可以擺在地上" .. PLACE_AT .. "；占一格，跟一格高的土石一樣要跨上去才過得去"
USE["island_nodes:flag"] = "可以插在地上" .. PLACE_AT .. "；人走得過"
for _, name in ipairs({ "wooden_chest", "basket", "cloth_sack", "bamboo_shelf" }) do
	USE["island_nodes:" .. name] = store_line("island_nodes:" .. name)
end
USE["island_nodes:cabinet"] = store_line("island_nodes:cabinet", "就地做成的大櫃子")
-- 貨箱的用法跟別的箱籃同一句（同一個函式，數字照它那一列），前面只多講它是哪來的
USE[island_nodes.CARGO_CRATE] = "船上帶來的大木箱；" .. store_line(island_nodes.CARGO_CRATE)
do
	local torch, lamp = core.registered_nodes["island_nodes:torch"], core.registered_nodes["island_nodes:oil_lamp"]
	local how = "點的時候身邊要有燒著的火、點著的火把或油燈，不然要身上有取得了火的東西（跟生火一樣）"
	USE["island_nodes:torch"] = ("可以插在地上" .. PLACE_AT .. "；插好之後點著（start_fire，target 寫它的編號），%s；"
		.. "點著有光，約燒 %d 個小時，燒完整支就沒了；只有光，不能取暖、不能煮東西；露天淋到雨會熄；還沒點的整支拿得起來（pick_up）")
		:format(how, torch._burn_s / 3600)
	USE["island_nodes:oil_lamp"] = ("可以擺在地上" .. PLACE_AT .. "；擺好之後點著（start_fire，target 寫它的編號），%s，還要身上有一份燈油；"
		.. "點著有光，比火把暗，一份油約燒 %d 個小時，油燒完燈還在；只有光，不能取暖、不能煮東西；露天淋到雨會熄；沒點著的整盞拿得起來（pick_up）")
		:format(how, lamp._burn_s / 3600)
	USE["island_items:peanut_oil"] = "油燈的燈油：點油燈（start_fire）時用掉一份"
	local sg = island_nodes.SIGN
	USE["island_nodes:sign"] = ("可以立在地上" .. PLACE_AT .. "；立好之後用刀或斧頭在上面刻字（write，target 寫木牌的編號，text 寫要刻的字），"
		.. "一塊刻得下 %d 個字，刻一個字約 %d 分鐘，刻了就改不掉；走近的人看得到上面刻了什麼"):format(sg.max_chars, sg.mins_per_char)
end

-- ------------------------------------------------------------------
-- 做法。用料、工時除了註明出處的以外都是【假設】（研究文件與這次查的都是「查無」）；
-- 整張表與每一列的依據在 SPEC §4.5「構件總表」。salvage 的寫法同 crafts.lua
-- ------------------------------------------------------------------
local POLE, ROPE, PLANK, THATCH, RATTAN = "island_items:bamboo_pole", "island_items:rope", "island_items:plank",
	"island_items:thatch", "island_items:rattan"
island_items.FURNISHING_RECIPES = {
	{ id = "plank", zh = "木板", also = { "劈木板", "板子" }, product = PLANK, count = 2,
		ingredients = { ["island_items:log"] = 1 }, tool_group = "axe", mins = 90 },
	{ id = "plank_wall", zh = "木板牆", also = { "板牆" }, product = "island_nodes:plank_wall", count = 1,
		ingredients = { [PLANK] = 3, [ROPE] = 1 }, mins = 60,
		salvage = { [PLANK] = 1 } }, -- 綁的繩割斷了；木板拆下來還是木板
	{ id = "ladder", zh = "竹梯", also = { "梯子", "梯" }, product = "island_nodes:ladder", count = 1,
		ingredients = { [POLE] = 3, [ROPE] = 1 }, mins = 60,
		salvage = { [POLE] = 0.67 } }, -- 兩根邊竿還是竹竿；截成踏腳的那一根不算了
	{ id = "scaffold", zh = "竹鷹架", also = { "鷹架", "竹架子" }, product = "island_nodes:scaffold", count = 1,
		ingredients = { [POLE] = 4, [ROPE] = 2 }, mins = 60,
		salvage = { [POLE] = 1 } },
	{ id = "fence_gate", zh = "籬笆門", also = { "柵門", "柵欄門", "籬門" }, product = "island_nodes:fence_gate", count = 1,
		ingredients = { [POLE] = 2, [ROPE] = 1 }, mins = 45,
		salvage = { [POLE] = 1 } },
	{ id = "plank_door", zh = "木門", also = { "木板門" }, product = "island_nodes:plank_door", count = 1,
		ingredients = { [PLANK] = 3, [ROPE] = 1 }, mins = 90,
		salvage = { [PLANK] = 1 } },
	{ id = "straw_mat", zh = "草蓆", also = { "蓆子", "草席", "席子" }, product = "island_nodes:straw_mat", count = 1,
		ingredients = { [THATCH] = 3 }, mins = 120,
		salvage = {} }, -- 整張拿得起來，不拆
	{ id = "bamboo_bed", zh = "竹床", also = { "床", "床架" }, product = "island_nodes:bamboo_bed", count = 1,
		ingredients = { [POLE] = 6, [ROPE] = 2 }, mins = 120,
		salvage = { [POLE] = 1 } },
	{ id = "table", zh = "木桌", also = { "桌子", "桌", "木工檯", "工作檯", "檯子", "書案" }, product = "island_nodes:table", count = 1,
		ingredients = { [PLANK] = 3, [ROPE] = 1 }, mins = 90,
		salvage = { [PLANK] = 1 } },
	{ id = "stool", zh = "木凳", also = { "凳子", "椅子", "椅" }, product = "island_nodes:stool", count = 1,
		ingredients = { [PLANK] = 1, [POLE] = 1, [ROPE] = 1 }, mins = 45,
		salvage = { [PLANK] = 1 } }, -- 截成凳腳的竹竿不算了
	{ id = "flag", zh = "旗", also = { "旗子", "旗幟" }, product = "island_nodes:flag", count = 1,
		ingredients = { ["island_items:cloth"] = 1, [POLE] = 1 }, mins = 20,
		salvage = { ["island_items:cloth"] = 1, [POLE] = 1 } }, -- 布是綁上去的，解下來還是布
	{ id = "wooden_chest", zh = "木箱", product = "island_nodes:wooden_chest", count = 1,
		ingredients = { [PLANK] = 3, [RATTAN] = 2 }, mins = 180,
		salvage = {} }, -- 整個拿得起來，不拆
	{ id = "basket_rattan", zh = "竹籃", also = { "藤籃", "籃子", "竹簍", "背簍", "簍子" }, product = "island_nodes:basket", count = 1,
		ingredients = { [RATTAN] = 4 }, mins = 120, -- 《番俗六考》「男則採籐編籃」
		salvage = {} },
	{ id = "basket_bamboo", zh = "竹籃", product = "island_nodes:basket", count = 1,
		ingredients = { [POLE] = 1 }, tool_group = "blade", mins = 150, -- 竹竿劈成篾再編，多一道劈篾的工
		salvage = {} },
	{ id = "cloth_sack", zh = "布袋", also = { "袋子", "米袋" }, product = "island_nodes:cloth_sack", count = 1,
		ingredients = { ["island_items:cloth"] = 1, [ROPE] = 1 }, mins = 30,
		salvage = {} },
	{ id = "bamboo_shelf", zh = "竹架", also = { "置物架", "架子" }, product = "island_nodes:bamboo_shelf", count = 1,
		ingredients = { [POLE] = 4, [ROPE] = 2 }, mins = 60,
		salvage = { [POLE] = 1 } },
	{ id = "cabinet", zh = "木櫃", also = { "櫃子", "櫃", "書架" }, product = "island_nodes:cabinet", count = 1,
		ingredients = { [PLANK] = 6, [RATTAN] = 2 }, mins = 240, in_place = true, -- 36 公斤，沒有人拿得動：就地做
		salvage = { [PLANK] = 1 } },
	{ id = "torch", zh = "火把", product = "island_nodes:torch", count = 2,
		ingredients = { ["island_items:branches"] = 1, [THATCH] = 1 }, mins = 20,
		salvage = {} },
	-- 石燈：一塊石頭敲出盛油的淺窩、搓一根燈芯【假設：島上有陶碗之前的做法；敲多久查無】
	{ id = "oil_lamp", zh = "油燈", also = { "石燈", "燈" }, product = "island_nodes:oil_lamp", count = 1,
		ingredients = { ["island_items:stone"] = 2, ["island_items:fiber"] = 1 }, mins = 120,
		salvage = {} },
	-- 火藥包、火藥桶、爆竹（SPEC §3.5.1「火藥與鳥槍」；D68）：成品是構件，配方要趕在算拆除得回之前進表。
	-- 整個拿得起來，不拆；salvage 空的跟火把同一條。份數【遊戲簡化】，不寫怎麼裝、怎麼封
	{ id = "powder_pack", zh = "裝火藥包", also = { "火藥包" }, product = "island_nodes:powder_pack", count = 1,
		ingredients = { ["island_items:gunpowder"] = 2, ["island_items:bamboo_tube_empty"] = 1, ["island_items:matchcord"] = 1 },
		mins = 10, salvage = {} },
	{ id = "powder_barrel", zh = "裝火藥桶", also = { "火藥桶" }, product = "island_nodes:powder_barrel", count = 1,
		ingredients = { ["island_items:gunpowder"] = 4, ["island_items:clay_jar"] = 1, ["island_items:matchcord"] = 1 },
		mins = 10, salvage = {} },
	{ id = "firecracker", zh = "做爆竹", also = { "爆竹", "煙火" }, product = "island_nodes:firecracker", count = 1,
		ingredients = { ["island_items:gunpowder"] = 1, ["island_items:bamboo_tube_empty"] = 1, ["island_items:matchcord"] = 1 },
		mins = 10, salvage = {} },
	-- 花生炒過、在臼裡搗爛、加熱擠出油【假設：簡化成一步；現實是炒、搗、蒸、榨四道】
	{ id = "peanut_oil", zh = "花生油", also = { "榨油", "燈油", "榨花生油" }, product = "island_items:peanut_oil", count = 1,
		ingredients = { ["island_items:peanut"] = 1 }, tool_group = "mortar", mins = 120,
		near_node = "group:fire", near_zh = "附近要有燒著的火" },
	{ id = "sign", zh = "木牌", also = { "告示牌", "牌子", "告示" }, product = "island_nodes:sign", count = 1,
		ingredients = { [PLANK] = 1 }, tool_group = "blade", mins = 20,
		salvage = { [PLANK] = 1 } },
	-- 神像：樟「作器雕鏤必用之」（《諸羅縣志》引《漳舊志》）。一段原木用刀雕【假設：雕兩個工作天】
	{ id = "god_statue", zh = "神像", also = { "雕神像", "木雕神像" }, product = "island_items:god_statue", count = 1,
		ingredients = { ["island_items:log"] = 1 }, tool_group = "blade", mins = 960 },
	-- 木提桶：木板削成桶板、藤條箍緊、繩當提把。《裨海紀遊》郁永河在臺「規大小木桶」。
	-- 箍得住水要手藝【假設：人人箍得成、要半個工作天】
	{ id = "wooden_bucket", zh = "木提桶", also = { "木桶", "水桶", "提桶", "桶" }, product = "island_items:wooden_bucket", count = 1,
		ingredients = { [PLANK] = 2, [RATTAN] = 2, [ROPE] = 1 }, tool_group = "blade", mins = 240 },
}
local DISMANTLE_MIN = 30 -- 拆一件（模擬分鐘）：跟其他構件同一個數（SPEC §4.5「拆除得回」）；整個拿得起來的不拆，用不到
for _, r in ipairs(island_items.FURNISHING_RECIPES) do
	r.known = true
	if r.product:find("^island_nodes:") then
		r.dismantle_mins = DISMANTLE_MIN
	end
end

-- 別的工作提供的東西：存在才接上（開機時所有 mod 都載完了才看得準）
core.register_on_mods_loaded(function()
	for _, name in ipairs(island_items.LAMP_OIL_MAYBE) do
		if core.registered_items[name] then
			island_nodes.LAMP_OIL[#island_nodes.LAMP_OIL + 1] = name
			USE[name] = (USE[name] and (USE[name] .. "；") or "") .. "也能當油燈的燈油"
		end
	end
	-- 有陶碗之後，油燈不必敲石頭：陶碗盛油、放一根燈芯就是一盞（清單 K03「陶碟＋燈芯＋油」）
	if core.registered_items["island_items:clay_bowl"] then
		island_items.RECIPES[#island_items.RECIPES + 1] = { id = "oil_lamp_clay", zh = "油燈",
			product = "island_nodes:oil_lamp", count = 1,
			ingredients = { ["island_items:clay_bowl"] = 1, ["island_items:fiber"] = 1 }, mins = 10,
			salvage = {}, dismantle_mins = DISMANTLE_MIN, known = true }
	end
end)
