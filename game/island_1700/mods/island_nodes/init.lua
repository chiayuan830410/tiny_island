-- island_nodes：世界的「元素週期表」。這裡沒註冊的東西，世界上就不存在。
-- 貼圖：16x16 像素（Minecraft 風）。建築與地面的方塊各有自己的一張，照實物畫，由 tools/textures.sh
-- 照 tools/textures/textures.json 產生；不拿別的貼圖染色湊（SPEC §10「方塊的樣子」）。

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
	tiles = { "island_post_top.png", "island_post_top.png", "island_post_side.png" }, -- 削掉樹皮的木頭，不是活樹幹
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.22, -0.5, -0.22, 0.22, 0.5, 0.22 } },
	paramtype = "light",
	groups = { choppy = 2, buildpart = 1, porous = 1 },
	_measure = "根",
})
-- 竹籬：一格半高（碰撞箱比方塊高半格），最多跨一格的動物過不去。
-- 樣子：東西、南北兩向各兩根直竿（間隔半格，跟隔壁的籬接起來一樣疏）綁在兩道橫竿上，
-- 竿子畫到一格半高，看起來跟擋得住的高度一樣。碰撞只看 collision_box，不看畫出來的竿子（透風、擋路照舊）
local FENCE_POLE, FENCE_RAIL = 0.05, 0.03 -- 直竿、橫竿的半徑（格）
local FENCE_RAILS_Y = { 0.05, 0.65 }      -- 兩道橫竿的高度（格，方塊中心為 0）
local fence_boxes = {}
for _, p in ipairs({ -0.25, 0.25 }) do
	fence_boxes[#fence_boxes + 1] = { p - FENCE_POLE, -0.5, -FENCE_POLE, p + FENCE_POLE, 1.0, FENCE_POLE }
	fence_boxes[#fence_boxes + 1] = { -FENCE_POLE, -0.5, p - FENCE_POLE, FENCE_POLE, 1.0, p + FENCE_POLE }
end
for _, y in ipairs(FENCE_RAILS_Y) do
	fence_boxes[#fence_boxes + 1] = { -0.5, y - FENCE_RAIL, -FENCE_RAIL, 0.5, y + FENCE_RAIL, FENCE_RAIL }
	fence_boxes[#fence_boxes + 1] = { -FENCE_RAIL, y - FENCE_RAIL, -0.5, FENCE_RAIL, y + FENCE_RAIL, 0.5 }
end
core.register_node("island_nodes:bamboo_fence", {
	description = "竹籬",
	tiles = { "island_bamboo_fence.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = fence_boxes },
	-- 準星點得到的範圍維持原本的十字（不隨稀疏的竿子變成難點中）
	selection_box = { type = "fixed", fixed = {
		{ -0.5, -0.5, -0.06, 0.5, 0.5, 0.06 }, { -0.06, -0.5, -0.5, 0.06, 0.5, 0.5 },
	} },
	collision_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 1.0, 0.5 } },
	paramtype = "light",
	groups = { choppy = 3, buildpart = 1, porous = 1 },
})
-- 竹門（SPEC §4.5 第二批）：《番俗六考》「織蓬為門」。
-- door 群組＝可開關（1 關著、2 開著）；_toggle＝開關之後變成哪個方塊。
-- tall 群組＝連上面那一格也占著：門有兩格高，門口要兩格高人才走得過
-- 形狀（node_box）不動：沒寫 collision_box 的 nodebox，引擎拿 node_box 當碰撞，改形狀就改了擋不擋路。
-- 開著、關著是同一扇門，用同一套貼圖（竹框＋茅草編的門板），差別在形狀
local DOOR_TILES = { "island_door_top.png", "island_door_top.png", "island_door.png" }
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
core.register_node("island_nodes:bamboo_wall", {
	description = "竹牆",
	tiles = { "island_bamboo_wall_top.png", "island_bamboo_wall_top.png", "island_bamboo_wall.png" },
	groups = { choppy = 3, buildpart = 1 },
})
core.register_node("island_nodes:thatch_roof", {
	description = "茅草頂",
	-- 上面一排排草束、底下（屋裡抬頭）是竹椽夾茅草、四邊是剪齊的簷口
	tiles = { "island_thatch_top.png", "island_thatch_under.png", "island_thatch_side.png" },
	groups = { snappy = 3, buildpart = 1 },
})
-- rain_soft＝露天淋大雨會被沖壞的牆（SPEC §4.5 牆的耐雨）。
-- 《赤嵌筆談》：草寮「用土塗附；傾盆疾雨，沙土漂流」。捱得住幾場是【假設】
core.register_node("island_nodes:earth_wall", {
	description = "土牆",
	tiles = { "island_earth_wall.png" }, -- 和了碎草的泥
	groups = { crumbly = 2, buildpart = 1, rain_soft = 1 },
	_rain_days = 3,
})
-- 夯土牆（版築）：土一層層夯實，比塗泥的牆耐雨得多【假設：10 倍】
core.register_node("island_nodes:rammed_earth_wall", {
	description = "夯土牆",
	tiles = { "island_rammed_earth_wall.png" }, -- 一層層的夯築紋
	groups = { crumbly = 1, buildpart = 1, rain_soft = 1 },
	_rain_days = 30,
})
-- 石砌牆：石塊乾砌（不用灰漿），不怕雨
core.register_node("island_nodes:stone_wall", {
	description = "石砌牆",
	tiles = { "island_stone_wall.png" }, -- 卵石乾砌、縫是黑的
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
	-- 四周和底下就是原本的土（井是挖在土裡的），只有頂面看得到坑
	tiles = { "island_well_pit_top.png", "island_dirt.png" },
	groups = { crumbly = 1, well_pit = 1 },
	_well = { depth_m = 5, hours_per_m = 40, round_min = 120, tick_min = 10, done = "island_nodes:well" },
})
core.register_node("island_nodes:well", {
	description = "井",
	tiles = { "island_well_top.png", "island_well_side.png" }, -- 石砌井欄圍著井水；四周是石襯的井壁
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
-- 形狀不動（理由同門：沒寫 collision_box，node_box 就是碰撞）。添柴的火口只開一面：
-- 沒有 facedir，固定朝北（−z，tiles 的第六面）；燒著的灶只有頂面和火口看得到火，側面跟沒火的同一張
local STOVE_BOX = { type = "fixed", fixed = { -0.45, -0.5, -0.45, 0.45, 0.1, 0.45 } }
local STOVE_SIDE = "island_stove_side.png"
core.register_node("island_nodes:stove", {
	description = "灶",
	tiles = { "island_stove_top.png", STOVE_SIDE, STOVE_SIDE, STOVE_SIDE, STOVE_SIDE, "island_stove_front.png" },
	drawtype = "nodebox",
	node_box = STOVE_BOX,
	paramtype = "light",
	groups = { cracky = 3, buildpart = 1, porous = 1, hearth = 1 },
	_measure = "口", _lit = "island_nodes:stove_lit",
})
core.register_node("island_nodes:stove_lit", {
	description = "灶",
	tiles = { "island_stove_lit_top.png", STOVE_SIDE, STOVE_SIDE, STOVE_SIDE, STOVE_SIDE, "island_stove_lit_front.png" },
	drawtype = "nodebox",
	node_box = STOVE_BOX,
	paramtype = "light",
	light_source = 10,
	groups = { cracky = 3, buildpart = 1, porous = 1, fire = 1, not_in_creative_inventory = 1 },
	_measure = "口", _state_zh = "燒著火", _unlit = "island_nodes:stove",
	_burn_s = 12 * 3600, _same_part = "island_nodes:stove",
	on_timer = fire_timer,
})

-- 確實該共用的貼圖（SPEC §10「方塊的樣子」）：不同的方塊原則上各用各的貼圖，例外只有這幾張，
-- 每張寫明哪幾個方塊用、為什麼。不在這張表裡的共用＝自動測試報錯（同一個方塊自己的各面不算共用）。
-- 植物（樹、竹、灌叢、作物）與遺體不在這條規則裡（植物另有分支處理；遺體照 §10 刻意用活人的貼圖上色）。
island_nodes.SHARED_TEXTURES = {
	["island_dirt.png"] = {
		nodes = { "island_nodes:dirt", "island_nodes:grass", "island_nodes:grass_dark", "island_nodes:well_pit",
			"island_farm:field", "island_farm:field_wet" },
		why = "草地、深草地的底面，田土、挖到一半的井的四周與底面，就是底下那層土本身",
	},
	["island_door.png"] = { nodes = { "island_nodes:door", "island_nodes:door_open" },
		why = "同一扇竹門，開著和關著只差形狀（門板收到一邊）" },
	["island_door_top.png"] = { nodes = { "island_nodes:door", "island_nodes:door_open" },
		why = "同一扇竹門的上緣" },
	["island_stove_side.png"] = { nodes = { "island_nodes:stove", "island_nodes:stove_lit" },
		why = "同一口灶；火在灶裡，從側面看不到，要從頂面和正面的火口才看得到" },
	["island_water.png"] = { nodes = { "island_nodes:water_source", "island_nodes:water_flowing" },
		why = "同一種淡水，引擎把靜水和流動的水分成兩個方塊" },
	["island_sea.png"] = { nodes = { "island_nodes:sea_water_source", "island_nodes:sea_water_flowing" },
		why = "同一種海水，引擎把靜水和流動的水分成兩個方塊" },
}

-- 消掉引擎對缺省 mapgen 別名的警告（singlenode 其實用不到，仍補齊）。
core.register_alias("mapgen_stone", "island_nodes:stone")
core.register_alias("mapgen_water_source", "island_nodes:sea_water_source")
core.register_alias("mapgen_river_water_source", "island_nodes:water_source")
