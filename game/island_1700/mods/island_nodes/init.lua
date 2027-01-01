-- island_nodes：世界的「元素週期表」。這裡沒註冊的東西，世界上就不存在。
-- 貼圖：16x16 像素雜訊（固定種子產生，Minecraft 風）。

island_nodes = {}

-- 柴會燒掉（SPEC §3.5.1 火堆）。一根完好的枝柴燒到火熄，剩下一截燒不旺的殘柴；
-- 殘柴還能再生一次火，只燒得了一小段時間，燒完什麼都不剩。數字集中在這裡：
island_nodes.FIRE = {
	whole_item = "island_items:branches",     -- 完好的一根柴
	stub_item = "island_items:charred_wood",  -- 殘柴
	stub_frac = 0.1, -- 一截殘柴還能燒多久：一根完好的柴燒到熄那段時間的幾分之幾【假設】
}
local FIRE_CHECK_EVERY = 1 -- 每隔多久看一次火燒完了沒（真實秒；只是查看的間隔，燒多久看的是世界時鐘）

-- 點起一堆火，燒 burn_s 個模擬秒。燒到什麼時候記在節點上（世界時鐘的時刻），
-- 不用引擎的計時器倒數：那是真實秒，中途換倍速就不準了。
-- fuel_frac＝用的那種柴是「一根完好的柴」的幾分之幾（island_items.FUEL）；熄的時候才算得出還剩多少
function island_nodes.light_fire(pos, burn_s, fuel_frac)
	local meta = core.get_meta(pos)
	meta:set_float("out_at", island_clock.now() + burn_s)
	meta:set_float("burn_s", burn_s)
	meta:set_float("fuel_frac", fuel_frac or 1)
	core.get_node_timer(pos):start(FIRE_CHECK_EVERY)
end

-- 這堆火還剩幾成沒燒（1＝剛點著、0＝該熄了）
function island_nodes.fire_left(pos)
	local meta = core.get_meta(pos)
	local total = meta:get_float("burn_s")
	if total <= 0 then
		return 1 -- 沒記（舊存檔裡的火）
	end
	return math.max(0, math.min(1, (meta:get_float("out_at") - island_clock.now()) / total))
end

-- 火熄了（燒完、被雨澆熄）：灶還在，變回沒火的灶（定義裡的 _unlit）；營火是整堆沒了。
-- 原地留下的柴照「還剩多少可燒的時間」算：這堆火是用哪種柴生的記在方塊上（fuel_frac），
-- 還剩幾成沒燒看世界時鐘。doused＝被雨澆熄（還沒燒到熄）
function island_nodes.fire_out(pos, doused)
	local F = island_nodes.FIRE
	local def = core.registered_nodes[core.get_node(pos).name]
	local frac = core.get_meta(pos):get_float("fuel_frac")
	if frac <= 0 then
		frac = 1 -- 沒記＝完好的一根（舊存檔裡的火）
	end
	-- 還沒燒掉的份量（一根完好的柴燒到熄＝1）
	local left = doused and frac * island_nodes.fire_left(pos) or 0
	-- 換成幾截殘柴；完好的柴就算燒到熄也還剩一截，殘柴燒完就沒了
	local stubs = math.floor(left / F.stub_frac + 0.5) + (frac > F.stub_frac + 1e-6 and 1 or 0)
	local whole = math.floor(1 / F.stub_frac + 0.5) + 1 -- 幾乎沒燒到：還是完好的一根
	local unlit = def and def._unlit
	if unlit then
		core.set_node(pos, { name = unlit })
	else
		core.remove_node(pos)
	end
	if stubs > 0 then
		core.add_item(unlit and vector.offset(pos, 0, 0.6, 0) or pos,
			stubs >= whole and (F.whole_item .. " 1") or (F.stub_item .. " " .. stubs))
	end
end

-- 火的計時器：還沒到熄的時刻就繼續燒
local function fire_timer(pos)
	if island_clock.now() < core.get_meta(pos):get_float("out_at") then
		return true -- 還在燒，下次再看
	end
	island_nodes.fire_out(pos, false)
	return false
end

local function solid(name, desc, tex, groups)
	core.register_node("island_nodes:" .. name, {
		description = desc,
		tiles = { "island_" .. tex .. ".png" },
		groups = groups or { cracky = 3 },
	})
end

solid("stone", "石", "stone", { cracky = 2 })
solid("dirt", "土", "dirt", { crumbly = 3 })
solid("sand", "沙", "sand", { crumbly = 3 })
solid("gravel", "碎石", "gravel", { crumbly = 2 })

core.register_node("island_nodes:grass", {
	description = "草地",
	tiles = { "island_grass.png", "island_dirt.png", "island_grass_side.png" },
	groups = { crumbly = 3 },
})
core.register_node("island_nodes:grass_dark", {
	description = "深草地",
	tiles = { "island_grass_dark.png", "island_dirt.png", "island_grass_dark_side.png" },
	groups = { crumbly = 3 },
})

-- 樹：砍伐規則之後在 island_actors 做（AI 的動作），這裡先定義材質。
core.register_node("island_nodes:tree", {
	description = "樹幹",
	tiles = { "island_tree_top.png", "island_tree_top.png", "island_tree.png" },
	groups = { choppy = 2, tree = 1 },
})
core.register_node("island_nodes:leaves", {
	description = "樹葉",
	tiles = { "island_leaves.png" },
	drawtype = "allfaces_optional",
	paramtype = "light",
	groups = { snappy = 3, leaves = 1 },
})
core.register_node("island_nodes:leaves_fruit", {
	description = "掛著果子的樹葉",
	tiles = { "island_leaves_fruit.png" },
	drawtype = "allfaces_optional",
	paramtype = "light",
	groups = { snappy = 3, leaves = 1, fruit = 1 },
})
core.register_node("island_nodes:bamboo", {
	description = "竹",
	tiles = { "island_bamboo.png" },
	drawtype = "nodebox", -- 細竹竿，不是整格方塊
	node_box = { type = "fixed", fixed = { -0.16, -0.5, -0.16, 0.16, 0.5, 0.16 } },
	paramtype = "light",
	groups = { choppy = 3, bamboo = 1, porous = 1 }, -- porous＝透風，不算擋風的牆
})
core.register_node("island_nodes:bush", {
	description = "灌叢",
	tiles = { "island_bush.png" },
	drawtype = "allfaces_optional",
	paramtype = "light",
	groups = { snappy = 3, bush = 1 },
})

core.register_node("island_nodes:water_source", {
	description = "水",
	drawtype = "liquid",
	tiles = { { name = "island_water.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } } },
	paramtype = "light",
	liquidtype = "source",
	liquid_alternative_flowing = "island_nodes:water_flowing",
	liquid_alternative_source = "island_nodes:water_source",
	liquid_viscosity = 1,
	liquid_range = 2,
	walkable = false,
	pointable = false,
	diggable = false,
	buildable_to = true,
	drowning = 1,
	post_effect_color = { a = 103, r = 30, g = 60, b = 90 },
	groups = { water = 3, liquid = 3 },
})
core.register_node("island_nodes:water_flowing", {
	description = "流水",
	drawtype = "flowingliquid",
	tiles = { { name = "island_water.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } } },
	special_tiles = { { name = "island_water.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } }, { name = "island_water.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } } },
	paramtype = "light",
	paramtype2 = "flowingliquid",
	liquidtype = "flowing",
	liquid_alternative_flowing = "island_nodes:water_flowing",
	liquid_alternative_source = "island_nodes:water_source",
	liquid_viscosity = 1,
	liquid_range = 2,
	walkable = false,
	pointable = false,
	diggable = false,
	buildable_to = true,
	drowning = 1,
	post_effect_color = { a = 103, r = 30, g = 60, b = 90 },
	groups = { water = 3, liquid = 3, not_in_creative_inventory = 1 },
})

core.register_node("island_nodes:sea_water_source", {
	description = "海水",
	drawtype = "liquid",
	tiles = { { name = "island_sea.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } } },
	paramtype = "light",
	liquidtype = "source",
	liquid_alternative_flowing = "island_nodes:sea_water_flowing",
	liquid_alternative_source = "island_nodes:sea_water_source",
	liquid_viscosity = 1,
	liquid_range = 2,
	walkable = false,
	pointable = false,
	diggable = false,
	buildable_to = true,
	drowning = 1,
	post_effect_color = { a = 103, r = 30, g = 60, b = 90 },
	groups = { water = 3, sea = 1, liquid = 3 },
})
core.register_node("island_nodes:sea_water_flowing", {
	description = "流動海水",
	drawtype = "flowingliquid",
	tiles = { { name = "island_sea.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } } },
	special_tiles = { { name = "island_sea.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } }, { name = "island_sea.png", animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 1.6 } } },
	paramtype = "light",
	paramtype2 = "flowingliquid",
	liquidtype = "flowing",
	liquid_alternative_flowing = "island_nodes:sea_water_flowing",
	liquid_alternative_source = "island_nodes:sea_water_source",
	liquid_viscosity = 1,
	liquid_range = 2,
	walkable = false,
	pointable = false,
	diggable = false,
	buildable_to = true,
	drowning = 1,
	post_effect_color = { a = 103, r = 30, g = 60, b = 90 },
	groups = { water = 3, sea = 1, liquid = 3, not_in_creative_inventory = 1 },
})

-- 建造構件（SPEC §4.5，D31）：由加工產出、放置消耗（或就地砌）、可拆（得回材料，有損耗）。
-- buildpart 群組＝支撐檢查認的「構件」。每個構件自己的屬性寫在定義裡：
--   _measure   快照裡的量詞（沒寫＝「面」）
--   _state_zh  現在的樣子（「開著」「燒著火」），快照會附在後面
--   _same_part 開著的門、燒著的灶這類「同一個構件換個樣子」：拆除得回照哪一個構件的配方算
--   _salvage   拆下來得回什麼 { { 物品, 幾個 }, ... }：不在這裡寫，island_items 照配方的 salvage 比例算好填進來
--              （SPEC §4.5「拆除得回」）
--   _rain_days 露天捱得住幾個大雨日（rain_soft 群組的牆才有；island_weather 結算）
core.register_node("island_nodes:wooden_post", {
	description = "木柱",
	tiles = { "island_tree_top.png", "island_tree_top.png", "island_tree.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.22, -0.5, -0.22, 0.22, 0.5, 0.22 } },
	paramtype = "light",
	groups = { choppy = 2, buildpart = 1, porous = 1 },
	_measure = "根",
})
-- 竹籬：一格半高（碰撞箱比方塊高半格），最多跨一格的動物過不去
core.register_node("island_nodes:bamboo_fence", {
	description = "竹籬",
	tiles = { "island_bamboo_wall.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = {
		{ -0.5, -0.5, -0.06, 0.5, 0.5, 0.06 }, { -0.06, -0.5, -0.5, 0.06, 0.5, 0.5 },
	} },
	collision_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 1.0, 0.5 } },
	paramtype = "light",
	groups = { choppy = 3, buildpart = 1, porous = 1 },
})
-- 竹門（SPEC §4.5 第二批）：《番俗六考》「織蓬為門」。
-- door 群組＝可開關（1 關著、2 開著）；_toggle＝開關之後變成哪個方塊。
-- tall 群組＝連上面那一格也占著：門有兩格高，門口要兩格高人才走得過
local DOOR_TILES = { "island_bamboo_wall.png^[colorize:#b89a4a:110" }
core.register_node("island_nodes:door", {
	description = "竹門",
	tiles = DOOR_TILES,
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 1.5, 0.5 } },
	paramtype = "light",
	groups = { choppy = 3, buildpart = 1, door = 1, tall = 1 },
	_measure = "扇", _state_zh = "關著", _toggle = "island_nodes:door_open",
})
core.register_node("island_nodes:door_open", {
	description = "竹門",
	tiles = DOOR_TILES,
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, -0.38, 1.5, 0.5 } }, -- 門板收在一邊
	paramtype = "light",
	walkable = false, -- 開著：人和牲口都走得過、風也吹得過
	groups = { choppy = 3, buildpart = 1, door = 2, tall = 1, not_in_creative_inventory = 1 },
	_measure = "扇", _state_zh = "開著", _toggle = "island_nodes:door", _same_part = "island_nodes:door",
})
-- ------------------------------------------------------------------
-- 放著等的加工（SPEC §3.5.1「放著等的加工」）：東西就地擺下去，放夠日子才成（釀酒、曬肉乾）。
-- 每一種兩個方塊：還在等的（island_nodes:<id>）、成了的（island_nodes:<id>_done）。都是構件：
-- 拿（pick_up）就是收下來——還在等的照配方的 salvage 得回材料，成了的得到 _yields。
-- 資料由 island_items 的食物表給（def：zh, measure, days, dry_mm, waiting_zh, done_zh, take_zh, box, tile, yields）。
-- 不用計時器：擺下去時記下是哪一天，之後由「現在是第幾天」算（伺服器關著、區塊沒載入的日子照算）。
-- ------------------------------------------------------------------
local DAY_S = 86400
local RIPEN_CHECK_S = 60 -- 每隔多久（真實秒）看一次身邊載入的有沒有成了的
local processes = {}     -- 還在等的方塊名 → def

function island_nodes.register_process(id, def)
	local name = "island_nodes:" .. id
	local function node(state_zh, extra)
		local d = {
			description = def.zh,
			tiles = { def.tile },
			drawtype = "nodebox",
			node_box = { type = "fixed", fixed = def.box },
			paramtype = "light",
			walkable = false,
			groups = { snappy = 3, buildpart = 1, porous = 1, not_in_creative_inventory = 1 },
			_measure = def.measure, _state_zh = state_zh,
		}
		for k, v in pairs(extra) do
			d[k] = v
		end
		return d
	end
	local waiting = node(def.waiting_zh, {
		on_construct = function(pos)
			core.get_meta(pos):set_float("since", island_clock.now())
		end,
	})
	waiting.groups.waiting = 1
	core.register_node(name, waiting)
	core.register_node(name .. "_done", node(def.done_zh, { _yields = def.yields, _take_zh = def.take_zh }))
	processes[name] = def
end

-- 算數的日子：從擺下去到現在過了幾天。dry_mm 有寫＝要曬的：那一天雨量超過它就不算數
--（只算整天過完的；擺下去那天剩下的半天、今天還沒過完的不算）
local function days_done(def, since_s, now_s)
	if not def.dry_mm or not island_weather then
		return (now_s - since_s) / DAY_S
	end
	local n = 0
	for day = math.floor(since_s / DAY_S) + 1, math.floor(now_s / DAY_S) - 1 do
		if island_weather.day_info(day).rain <= def.dry_mm then
			n = n + 1
		end
	end
	return n
end
island_nodes.process_days_done = days_done

-- 這一格如果是放著等的東西、日子夠了，就變成「成了」的樣子。回傳這一格現在的方塊名
function island_nodes.ripen(pos)
	local name = core.get_node(pos).name
	local def = processes[name]
	if def and days_done(def, core.get_meta(pos):get_float("since"), island_clock.now()) >= def.days then
		name = name .. "_done"
		core.swap_node(pos, { name = name })
	end
	return name
end

-- 還在等的那一種帶 waiting 群組；成了的不帶（不必再看）
core.register_abm({ label = "放著等的加工", nodenames = { "group:waiting" }, interval = RIPEN_CHECK_S, chance = 1,
	action = function(pos)
		island_nodes.ripen(pos)
	end })

core.register_node("island_nodes:bamboo_wall", {
	description = "竹牆",
	tiles = { "island_bamboo_wall.png" },
	groups = { choppy = 3, buildpart = 1 },
})
core.register_node("island_nodes:thatch_roof", {
	description = "茅草頂",
	tiles = { "island_grass_dark.png^[colorize:#b89a4a:150" },
	groups = { snappy = 3, buildpart = 1 },
})
-- rain_soft＝露天淋大雨會被沖壞的牆（SPEC §4.5 牆的耐雨）。
-- 《赤嵌筆談》：草寮「用土塗附；傾盆疾雨，沙土漂流」。捱得住幾場是【假設】
core.register_node("island_nodes:earth_wall", {
	description = "土牆",
	tiles = { "island_dirt.png^[colorize:#9a7a50:90" },
	groups = { crumbly = 2, buildpart = 1, rain_soft = 1 },
	_rain_days = 3,
})
-- 夯土牆（版築）：土一層層夯實，比塗泥的牆耐雨得多【假設：10 倍】
core.register_node("island_nodes:rammed_earth_wall", {
	description = "夯土牆",
	tiles = { "island_dirt.png^[colorize:#6e5638:120" },
	groups = { crumbly = 1, buildpart = 1, rain_soft = 1 },
	_rain_days = 30,
})
-- 石砌牆：石塊乾砌（不用灰漿），不怕雨
core.register_node("island_nodes:stone_wall", {
	description = "石砌牆",
	tiles = { "island_gravel.png^[colorize:#6a6a6a:90" },
	groups = { cracky = 2, buildpart = 1 },
})
core.register_node("island_nodes:bamboo_roof", {
	description = "竹頂",
	tiles = { "island_bamboo_roof.png" },
	groups = { choppy = 3, buildpart = 1 },
})

-- 井（SPEC §4.5 第二批）。挖井是一輪一輪的長活，挖了多少記在「挖到一半的井」這個方塊上，
-- 誰來接著挖都算同一口。井身在地面以下，不另外挖出一格一格的洞（人掉不進去）。
-- 數字全在 _well（單位寫在欄位名上）：
--   depth_m      挖多深見水。文獻只說手掘井常見 5–20 m；島上的地下水位沒有資料【假設：取最淺的 5 m】
--   hours_per_m  每往下一公尺要幾個人時。文獻：五個人在鬆而不塌的土裡一天約 1 m（含襯砌）；
--                一人日算 8 小時【假設】→ 40 人時
--   round_min    一輪挖多久（模擬分鐘），之後停下來重新想【假設】
--   tick_min     每這麼久記一次進度（模擬分鐘）；被打斷時挖好的留著
core.register_node("island_nodes:well_pit", {
	description = "挖到一半的井",
	tiles = { "island_dirt.png^[colorize:#000000:150", "island_dirt.png" },
	groups = { crumbly = 1, well_pit = 1 },
	_well = { depth_m = 5, hours_per_m = 40, round_min = 120, tick_min = 10, done = "island_nodes:well" },
})
core.register_node("island_nodes:well", {
	description = "井",
	tiles = { "island_water.png^[verticalframe:4:0", "island_stone.png" },
	groups = { cracky = 1, well_water = 1 },
})

-- 火。fire 群組＝燒著的火：取暖、烤東西、煮飯、被雨澆熄（island_weather）都認這個群組，不認名字。
-- _burn_s＝一根完好的柴燒到熄要多久（模擬秒；營火 6 小時【假設】）
-- 營火：有光、會燒完（熄滅的時刻記在世界時鐘，island_nodes.light_fire）。被雨澆熄在 island_weather。
core.register_node("island_nodes:campfire", {
	description = "營火",
	tiles = { {
		name = "island_campfire.png",
		animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 0.9 },
	} },
	drawtype = "firelike", -- 火焰造型，不是一顆方塊
	paramtype = "light",
	light_source = 12,
	walkable = false,
	groups = { fire = 1 },
	_burn_s = 6 * 3600,
	on_timer = fire_timer,
})

-- 灶（SPEC §4.5 第二批）：石塊圍起來、用泥糊住縫的爐（《番俗六考》「灶支三木，泥以上或用石甃」）。
-- hearth 群組＝可以在裡面生火的爐；_lit／_unlit＝點著、熄掉之後變成哪個方塊。
-- 火圍在石和泥裡，同一根柴燒得比露天的火堆久【假設：兩倍；文獻沒有數字】。矮矮一座，不擋風（porous）
local STOVE_BOX = { type = "fixed", fixed = { -0.45, -0.5, -0.45, 0.45, 0.1, 0.45 } }
local STOVE_TILE = "island_gravel.png^[colorize:#7a5a3a:110"
core.register_node("island_nodes:stove", {
	description = "灶",
	tiles = { STOVE_TILE },
	drawtype = "nodebox",
	node_box = STOVE_BOX,
	paramtype = "light",
	groups = { cracky = 3, buildpart = 1, porous = 1, hearth = 1 },
	_measure = "口", _lit = "island_nodes:stove_lit",
})
core.register_node("island_nodes:stove_lit", {
	description = "灶",
	tiles = { "island_gravel.png^[colorize:#ff6a00:170", STOVE_TILE },
	drawtype = "nodebox",
	node_box = STOVE_BOX,
	paramtype = "light",
	light_source = 10,
	groups = { cracky = 3, buildpart = 1, porous = 1, fire = 1, not_in_creative_inventory = 1 },
	_measure = "口", _state_zh = "燒著火", _unlit = "island_nodes:stove",
	_burn_s = 12 * 3600, _same_part = "island_nodes:stove",
	on_timer = fire_timer,
})

-- 消掉引擎對缺省 mapgen 別名的警告（singlenode 其實用不到，仍補齊）。
core.register_alias("mapgen_stone", "island_nodes:stone")
core.register_alias("mapgen_water_source", "island_nodes:sea_water_source")
core.register_alias("mapgen_river_water_source", "island_nodes:water_source")
