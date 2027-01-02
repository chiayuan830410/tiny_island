-- island_nodes：世界的「元素週期表」。這裡沒註冊的東西，世界上就不存在。
-- 貼圖：16x16 像素（Minecraft 風）。建築與地面的方塊各有自己的一張，照實物畫，由 tools/textures.sh
-- 照 tools/textures/textures.json 產生；不拿別的貼圖染色湊（SPEC §10「方塊的樣子」）。

island_nodes = {}

-- 柴會燒掉（SPEC §3.5.1 火堆）。一根完好的枝柴燒到火熄，剩下一截燒不旺的殘柴；
-- 殘柴還能再生一次火，只燒得了一小段時間，燒完什麼都不剩。數字集中在這裡（柴的份量單位＝一根完好的柴）：
island_nodes.FIRE = {
	whole_item = "island_items:branches",     -- 完好的一根柴
	stub_item = "island_items:charred_wood",  -- 殘柴
	stub_frac = 0.1, -- 一截殘柴還能燒多久：一根完好的柴燒到熄那段時間的幾分之幾【假設】
	-- 添柴（SPEC §3.5.1 添柴）：火上還沒燒掉的柴已經有這麼多（根完好的柴）就放不下【假設：查不到；取一晚加一個白天】。
	-- 看的是添之前：最後一根（或一根原木）可以讓它超過
	max_fuel = 3,
	-- 快照講火的樣子：還沒燒掉的柴超過這麼多（根）＝燒得正旺；不到 stub_frac＝餘燼【假設】
	lively_fuel = 0.5,
	size_zh = { lively = "燒得正旺", low = "火小了", embers = "快熄了，只剩餘燼" },
	-- 每一種樣子的火焰（會發光的那一團）有多大（公尺）：遠處看不看得出是一堆火，拿這個大小去問 island_sight
	--（SPEC §4.2 火光與煙）。【假設，沒有文獻：燒得正旺＝一根柴的營火，火焰約半公尺；火小了取一半；
	-- 餘燼沒有火焰，只剩一小堆發紅的炭】
	flame_m = { lively = 0.5, low = 0.25, embers = 0.1 },
}
local FIRE_CHECK_EVERY = 1 -- 每隔多久看一次火燒完了沒（真實秒；只是查看的間隔，燒多久看的是世界時鐘）
local EPS = 1e-6

-- 這種柴燒完會不會剩一截殘柴（完好的會、殘柴本身不會、燒成灰的木炭不會）；frac＝island_items.FUEL 的份量，
-- ash＝柴表上記著「燒到熄什麼都不剩」
local function leaves_stub(frac, ash)
	return not ash and frac > island_nodes.FIRE.stub_frac + EPS
end
-- 柴表的一筆（island_items 比這個 mod 晚載入，用到的時候才查）
local function fuel_def(name)
	return name and name ~= "" and island_items and island_items.fuel_def(name) or nil
end

-- 一根完好的柴在這堆火裡燒多久（模擬秒）：寫在火的方塊定義上（灶比營火久）
local function burn_per_whole(pos)
	local def = core.registered_nodes[core.get_node(pos).name]
	return def and def._burn_s
end

-- 點起一堆火，燒 burn_s 個模擬秒。燒到什麼時候記在節點上（世界時鐘的時刻），
-- 不用引擎的計時器倒數：那是真實秒，中途換倍速就不準了。
-- fuel_frac＝用的那種柴是「一根完好的柴」的幾分之幾（island_items.FUEL）；
-- wholes＝火上添過幾根完好的柴（每一根燒到熄都剩一截殘柴），熄的時候才算得出剩多少；
-- fuel_item＝生火用的是哪一種柴（幾乎沒燒到就熄、又沒添過柴，留下的是原來那一份；沒給＝枝柴）。
-- 木炭燒完不剩殘柴，熄的時候要知道；以後的鍛爐、煉爐也要認火是不是炭火（fire_fuel）
function island_nodes.light_fire(pos, burn_s, fuel_frac, fuel_item)
	local meta = core.get_meta(pos)
	meta:set_string("fuel_item", fuel_item or "")
	meta:set_float("out_at", island_clock.now() + burn_s)
	meta:set_float("burn_s", burn_s)
	meta:set_float("fuel_frac", fuel_frac or 1)
	local fdef = fuel_def(fuel_item)
	meta:set_int("wholes", leaves_stub(fuel_frac or 1, fdef and fdef.ash) and 1 or 0)
	core.get_node_timer(pos):start(FIRE_CHECK_EVERY)
end

-- 這堆火上還沒燒掉的柴（單位＝一根完好的柴）
function island_nodes.fuel_left(pos)
	local meta = core.get_meta(pos)
	local per = burn_per_whole(pos)
	local left_s = math.max(0, meta:get_float("out_at") - island_clock.now())
	if not per then
		-- 方塊上沒寫一根柴燒多久的火：照點火時記的那一根算
		local total = meta:get_float("burn_s")
		return total > 0 and (meta:get_float("fuel_frac") or 1) * left_s / total or 0
	end
	return left_s / per
end

-- 這堆火燒的是哪一樣東西（""＝沒記：舊存檔裡的火，或添過柴、不只一種混著燒）
function island_nodes.fire_fuel(pos)
	return core.get_meta(pos):get_string("fuel_item")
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

-- 火現在是哪一種樣子（SPEC §3.5.1 添柴）：FIRE.size_zh、FIRE.flame_m 的鍵（lively／low／embers）
function island_nodes.fire_size(pos)
	local F = island_nodes.FIRE
	if not burn_per_whole(pos) then
		return "lively" -- 自己帶柴、點了就燒一整輪的火（窯、堆燒的柴堆）：燒著就是旺的
	end
	local left = island_nodes.fuel_left(pos)
	if left > F.lively_fuel + EPS then
		return "lively"
	elseif left > F.stub_frac + EPS then
		return "low"
	end
	return "embers"
end

-- 快照講的火的樣子（SPEC §3.5.1 添柴、§4.2）：燒得正旺／火小了／快熄了，只剩餘燼
function island_nodes.fire_size_zh(pos)
	return island_nodes.FIRE.size_zh[island_nodes.fire_size(pos)]
end

-- 這堆火的火焰現在多大（公尺；SPEC §4.2 火光與煙）
function island_nodes.flame_m(pos)
	return island_nodes.FIRE.flame_m[island_nodes.fire_size(pos)]
end

-- 這根柴（island_items.FUEL 的一筆）添不添得進這堆火：nil＝添得進；
-- "full"＝火上的柴已經堆滿；"small"＝火不夠大（那種柴要火燒到 min_fire 以上才燒得起來，例如原木）
function island_nodes.cannot_add(pos, fuel)
	local left = island_nodes.fuel_left(pos)
	if left >= island_nodes.FIRE.max_fuel - EPS then
		return "full"
	end
	if fuel.min_fire and left <= fuel.min_fire + EPS then
		return "small"
	end
end

-- 添柴（SPEC §3.5.1 添柴）：把一根柴（island_items.FUEL 的一筆）加進燒著的火，火多燒那根柴在這種火裡燒得了的時間。
-- 不用火石——餘燼也還是燒著的火。回傳 nil＝添進去了；添不進去回傳 cannot_add 的原因、什麼都不變
function island_nodes.add_fuel(pos, fuel)
	local why = island_nodes.cannot_add(pos, fuel)
	if why then
		return why
	end
	local frac = fuel.frac
	local left = island_nodes.fuel_left(pos)
	local meta = core.get_meta(pos)
	local per = burn_per_whole(pos) or (meta:get_float("burn_s") / math.max(EPS, meta:get_float("fuel_frac")))
	meta:set_float("out_at", island_clock.now() + (left + frac) * per)
	-- 沒記根數的舊火：照點火時那一根算
	local wholes = meta:contains("wholes") and meta:get_int("wholes")
		or (leaves_stub(meta:get_float("fuel_frac") > 0 and meta:get_float("fuel_frac") or 1) and 1 or 0)
	meta:set_int("wholes", wholes + (leaves_stub(frac, fuel.ash) and 1 or 0))
	meta:set_string("fuel_item", "") -- 添過柴＝不只一種柴混著燒：熄了不再還回「原來那一份」
	core.get_node_timer(pos):start(FIRE_CHECK_EVERY)
end

-- 火熄了（燒完、被雨澆熄）：灶還在，變回沒火的灶（定義裡的 _unlit）；營火是整堆沒了。
-- 原地留下的柴照「還剩多少沒燒」算：每 stub_frac 一截殘柴，再加添進去的每一根完好的柴本來就會剩的一截；
-- 湊滿一根完好的柴沒燒到的份量就還回完好的一根（最多還回添進去的根數）。doused＝被雨澆熄（還沒燒到熄）
function island_nodes.fire_out(pos, doused)
	local F = island_nodes.FIRE
	local def = core.registered_nodes[core.get_node(pos).name]
	-- 不是燒柴的火（煉爐、鍛爐燒的是木炭，爐子的狀態還要留著）：照它自己的規則熄
	if def and def._fire_out then
		return def._fire_out(pos, doused)
	end
	local meta = core.get_meta(pos)
	local wholes
	if meta:contains("wholes") then
		wholes = meta:get_int("wholes")
	else -- 舊存檔裡的火：照點火時記的那一根算（沒記＝完好的一根）
		local frac = meta:get_float("fuel_frac")
		wholes = leaves_stub(frac > 0 and frac or 1) and 1 or 0
	end
	local left = doused and island_nodes.fuel_left(pos) or 0
	local stubs = math.floor(left / F.stub_frac + 0.5) + wholes
	local per_whole = math.floor(1 / F.stub_frac + 0.5) + 1 -- 一根完好的柴幾乎沒燒到＝這麼多截
	local back = math.min(wholes, math.floor(stubs / per_whole))
	stubs = stubs - back * per_whole
	-- 只用一份柴生的、沒添過的火幾乎沒燒到：還是原來那一份（枯枝一把、竹竿一根；份量不同，門檻照那種柴的份量算）
	local fuel_item = meta:get_string("fuel_item")
	local frac = meta:get_float("fuel_frac")
	local same = 0
	if fuel_item ~= "" and fuel_item ~= F.whole_item and leaves_stub(frac)
		and stubs >= math.floor(frac / F.stub_frac + 0.5) + 1 then
		same, stubs = 1, 0
	end
	local unlit = def and def._unlit
	-- 只燒木炭、沒添過別的柴的火：燒到熄什麼都不剩，不會有殘柴；被澆熄時還沒燒掉的照比例還原成木炭。
	-- （木炭跟柴混著燒的火：沒燒掉的份量一律照殘柴算【簡化】）
	local fuel = fuel_def(fuel_item)
	if fuel and fuel.ash then
		local back = doused and math.floor(island_nodes.fire_left(pos) * (fuel.per_fire or 1) + 1e-9) or 0
		if unlit then
			core.set_node(pos, { name = unlit })
		else
			core.remove_node(pos)
		end
		if back > 0 then
			core.add_item(unlit and vector.offset(pos, 0, 0.6, 0) or pos, fuel.name .. " " .. back)
		end
		return
	end
	if unlit then
		core.set_node(pos, { name = unlit })
	else
		core.remove_node(pos)
	end
	local drop_at = unlit and vector.offset(pos, 0, 0.6, 0) or pos
	-- 添過原木的火，沒燒完的可能比一疊還多：分成幾疊放
	local function drop(item, n)
		local max = (core.registered_items[item] or {}).stack_max or 99
		while n > 0 do
			local k = math.min(n, max)
			core.add_item(drop_at, item .. " " .. k)
			n = n - k
		end
	end
	drop(F.whole_item, back)
	drop(fuel_item, same)
	drop(F.stub_item, stubs)
end

-- 火的計時器：還沒到熄的時刻就繼續燒
local function fire_timer(pos)
	if island_clock.now() < core.get_meta(pos):get_float("out_at") then
		return true -- 還在燒，下次再看
	end
	island_nodes.fire_out(pos, false)
	return false
end

-- terrain＝人踩在上面是哪一種地表（island_pace.TERRAIN 的 key，SPEC §3.1 走路速度）。
-- 節點定義的 `_terrain` 欄；沒寫的實心節點一律當硬地（firm）
local function solid(name, desc, tex, groups, terrain)
	core.register_node("island_nodes:" .. name, {
		description = desc,
		tiles = { "island_" .. tex .. ".png" },
		groups = groups or { cracky = 3 },
		_terrain = terrain,
	})
end

solid("stone", "石", "stone", { cracky = 2 }, "rock")
solid("dirt", "土", "dirt", { crumbly = 3 }, "firm")
solid("sand", "沙", "sand", { crumbly = 3 }, "sand")
solid("gravel", "碎石", "gravel", { crumbly = 2 }, "gravel")

-- 會不會燒是節點資料上的屬性（SPEC §3.5.4；燃料表在 island_fire/model.lua 的 FUELS）：
--   _fuel          這一格本身是哪一種燃料（樹葉、茅草頂、竹牆…）
--   _surface_fuel  這一格地面上長著哪一種燃料：火燒在它上面那一格。Ken 2027-01-02 定草不燒之後，沒有節點寫這一欄
--   _burnt         地面上那一層燒完，這一格變成什麼（舊存檔裡還在燒的草燒完時要用）
--   _burnt         上面的草燒完，這一格變成什麼
--   _was           焦地原本是哪一種草地（草長回來就變回去）
-- 沒寫的（沙、土、石、水、樹幹、土牆、石牆…）不會燒，火到這裡就過不去
core.register_node("island_nodes:grass", {
	description = "草地",
	tiles = { "island_grass.png", "island_dirt.png", "island_grass_side.png" },
	groups = { crumbly = 3 },
	-- _cover_m＝這種地面上長的草有多高（公尺）；比它矮的東西埋在草裡，要走近才看得到（SPEC §4.2 對比與背景）
	_cover_m = 0.3, -- 【假設：短草，沒有量過】
	_terrain = "grass",
	_burnt = "island_nodes:scorched",
})
core.register_node("island_nodes:grass_dark", {
	description = "深草地",
	tiles = { "island_grass_dark.png", "island_dirt.png", "island_grass_dark_side.png" },
	groups = { crumbly = 3 },
	_cover_m = 0.5, -- 【假設：山坡的草比平地高】
	_terrain = "grass_dark",
	_burnt = "island_nodes:scorched_dark",
})
-- 焦地：草被火燒光的地。土還在（一樣能挖、能整成田），草根也還在——草量長回來就變回草地
for name, was in pairs({ scorched = "island_nodes:grass", scorched_dark = "island_nodes:grass_dark" }) do
	core.register_node("island_nodes:" .. name, {
		description = "燒過的焦地",
		tiles = { "island_dirt.png^[colorize:#101010:170", "island_dirt.png", "island_dirt.png^[colorize:#101010:90" },
		groups = { crumbly = 3, scorched = 1, not_in_creative_inventory = 1 },
		_was = was,
	})
end

-- 樹、竹、灌叢：每一種有自己的方塊、貼圖與樹形（SPEC §3.5.3），定義在 plants.lua
dofile(core.get_modpath("island_nodes") .. "/plants.lua")

-- 礦點、噴氣孔、石頭地的挖法（SPEC §3.5.4），定義在 ores.lua
dofile(core.get_modpath("island_nodes") .. "/ores.lua")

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
--   _dismantle_s 拆一件要多久（模擬秒）：一樣不在這裡寫，island_items 照配方的 dismantle_mins 換算填進來
--   _rain_days 露天捱得住幾個大雨日（rain_soft 群組的牆才有；island_weather 結算）
-- 不只構件，任何方塊都可以寫：
--   _guide     這個方塊在通則的哪一條（條目的 key；false＝不列，旁邊寫理由）。沒寫的照群組對應（island_guide.node_key）
-- 結構規則也是資料（SPEC §4.5「構件總表」的三欄，規則只認這些、不比名字）：
--   擋風＝實心（walkable）而且沒有 porous 群組；遮雨＝實心而且沒有 rain_open 群組（柱子、籬笆這類有縫的不算頂）；
--   通行＝實心的過不去，碰撞箱比一格高的連最多跨一格的牲口也過不去，walkable=false 的走得過
-- 做好之後會先拿在手上的構件（配方不是 in_place）另有自己的縮圖（背包裡、手上和掉在地上看到的）：
-- 檔名 island_item_<代號>.png 放在這個 mod 的 textures/，全部載完後由 island_items.wire_icons 接上，這裡不必寫。
-- 就地砌的（灶、土牆…）從來不在手上，不需要（SPEC §10 物品縮圖）
core.register_node("island_nodes:wooden_post", {
	description = "木柱",
	tiles = { "island_post_top.png", "island_post_top.png", "island_post_side.png" }, -- 削掉樹皮的木頭，不是活樹幹
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.22, -0.5, -0.22, 0.22, 0.5, 0.22 } },
	paramtype = "light",
	groups = { choppy = 2, buildpart = 1, porous = 1, rain_open = 1 },
	_measure = "根", _fuel = "post",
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
	groups = { choppy = 3, buildpart = 1, porous = 1, rain_open = 1 },
	_fuel = "bamboo_build",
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
	_measure = "扇", _state_zh = "關著", _toggle = "island_nodes:door_open", _fuel = "bamboo_build",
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
	_fuel = "bamboo_build",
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
			_fuel = "bamboo_build", -- 竹竿搭的架子、竹筒：火燒得到（SPEC §3.5.4）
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
	-- 前面的「:」：別的 mod（island_items 的食物表）也用這個函式登記 island_nodes: 開頭的方塊，引擎要這樣才收
	core.register_node(":" .. name, waiting)
	core.register_node(":" .. name .. "_done", node(def.done_zh, { _yields = def.yields, _take_zh = def.take_zh, _made_from = name }))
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
	tiles = { "island_bamboo_wall_top.png", "island_bamboo_wall_top.png", "island_bamboo_wall.png" },
	groups = { choppy = 3, buildpart = 1 },
	_fuel = "bamboo_build",
})
core.register_node("island_nodes:thatch_roof", {
	description = "茅草頂",
	-- 上面一排排草束、底下（屋裡抬頭）是竹椽夾茅草、四邊是剪齊的簷口
	tiles = { "island_thatch_top.png", "island_thatch_under.png", "island_thatch_side.png" },
	groups = { snappy = 3, buildpart = 1 },
	_fuel = "thatch",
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
-- 三合土牆：土裡拌石灰夯實（SPEC §4.5）。石灰吸了空氣裡的二氧化碳慢慢變回石灰石，把土粒黏住，
-- 比夯土牆耐雨得多【假設：夯土牆的 10 倍；文獻只有「耐久」，沒有次數】
core.register_node("island_nodes:lime_earth_wall", {
	description = "三合土牆",
	tiles = { "island_dirt.png^[colorize:#d8ccb0:140" },
	groups = { cracky = 2, buildpart = 1, rain_soft = 1 },
	_rain_days = 300,
})
-- 石砌牆：石塊乾砌（不用灰漿），不怕雨
core.register_node("island_nodes:stone_wall", {
	description = "石砌牆",
	tiles = { "island_stone_wall.png" }, -- 卵石乾砌、縫是黑的
	groups = { cracky = 2, buildpart = 1 },
})
-- 織布機（SPEC §3.5.3）：〈使槎5〉「番婦用圓木挖空為機……橫竹木桿於機內，卷舒其經」——
-- 水平背帶織機，沒有機台，地上只擺著那個挖空的木槽（矮矮一截）。loom 群組＝織布條要在它旁邊（配方的場所）。
-- 擋不了風：porous
core.register_node("island_nodes:loom", {
	description = "織布機",
	tiles = { "island_tree_top.png", "island_tree_top.png", "island_tree.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.45, -0.5, -0.2, 0.45, -0.15, 0.2 } },
	paramtype = "light",
	groups = { choppy = 2, buildpart = 1, porous = 1, loom = 1 },
	_measure = "架",
})
core.register_node("island_nodes:bamboo_roof", {
	description = "竹頂",
	tiles = { "island_bamboo_roof.png" },
	groups = { choppy = 3, buildpart = 1 },
	_fuel = "bamboo_build",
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

-- 炭坑（SPEC §3.5.3 燒炭）：在地面挖下去的一個坑，木頭堆進去、點火、蓋上土悶燒，時候到了扒開取炭。
-- charcoal_pit 群組：1＝挖好的空坑、2＝蓋著土在悶燒的坑。悶燒的坑不是「火」（沒有 fire 群組）：
-- 火焰悶在土底下，不能拿來煮東西取暖，也不是雨一下就澆熄的明火。
-- 燒了多久不靠計時器：點火的時刻（世界時鐘）記在方塊上，誰來看、誰來開都拿現在的時刻去算，
-- 所以沒人在附近、區塊沒在跑的時候，時間照樣算進去（數字與算法在 island_items.CHARCOAL）
core.register_node("island_nodes:charcoal_pit", {
	description = "炭坑",
	tiles = { "island_dirt.png^[colorize:#000000:120", "island_dirt.png" },
	groups = { crumbly = 1, charcoal_pit = 1 },
})
core.register_node("island_nodes:charcoal_pit_lit", {
	description = "炭坑",
	tiles = { "island_dirt.png^[colorize:#3a2a1a:140", "island_dirt.png" },
	groups = { crumbly = 1, charcoal_pit = 2, not_in_creative_inventory = 1 },
})

-- 火。fire 群組＝燒著的火：取暖、烤東西、煮飯、被雨澆熄（island_weather）都認這個群組，不認名字。
-- _burn_s＝一根完好的柴燒到熄要多久（模擬秒；營火 6 小時【假設】）
-- _spark＝火星會濺到旁邊（SPEC §3.5.4「火源」）：p＝每十模擬分鐘、旁邊每一格可燃的東西被引燃的機率再乘多少；
--         up＝往上搆得到幾格。露天的營火 1%；灶的火圍在石和泥裡，取十分之一【兩個都是假設，沒有文獻】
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
	_spark = { p = 0.01, up = 2 },
	on_timer = fire_timer,
})

-- 延燒中的火焰（SPEC §3.5.4）：一格正在燒的草、灌叢、屋頂…。什麼時候燒起來、什麼時候燒完由 island_fire 的
-- 登記表管，這個方塊只是它在地圖上的樣子。flame 群組＝延燒的火焰；不在 fire 群組裡：
-- 那是「一堆顧著的火」（煮飯、烤東西、遠處看到的一堆火），野火不是拿來煮飯的
core.register_node("island_nodes:flame", {
	description = "火焰",
	tiles = { {
		name = "island_campfire.png",
		animation = { type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = 0.6 },
	} },
	drawtype = "firelike",
	paramtype = "light",
	light_source = 13,
	walkable = false,
	pointable = false,
	buildable_to = true,
	drop = "",
	groups = { flame = 1, not_in_creative_inventory = 1 },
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
	groups = { cracky = 3, buildpart = 1, porous = 1, rain_open = 1, hearth = 1 },
	_measure = "口", _lit = "island_nodes:stove_lit",
})
core.register_node("island_nodes:stove_lit", {
	description = "灶",
	tiles = { "island_stove_lit_top.png", STOVE_SIDE, STOVE_SIDE, STOVE_SIDE, STOVE_SIDE, "island_stove_lit_front.png" },
	drawtype = "nodebox",
	node_box = STOVE_BOX,
	paramtype = "light",
	light_source = 10,
	groups = { cracky = 3, buildpart = 1, porous = 1, rain_open = 1, fire = 1, not_in_creative_inventory = 1 },
	_measure = "口", _state_zh = "燒著火", _unlit = "island_nodes:stove",
	_burn_s = 12 * 3600, _same_part = "island_nodes:stove",
	_spark = { p = 0.001, up = 1 },
	on_timer = fire_timer,
})

-- ------------------------------------------------------------------
-- 黏土、陶與燒製（SPEC §4.5「黏土、陶與燒製」）。
-- 哪一種「擺東西的地方」（_site）的數字（放得下多少、燒多久、柴、破損）在 island_items.SITES；
-- 裡面擺著什麼、什麼時候放的，記在 island_actors/firing.lua 的登記表（跟著存檔）。
--   ware_site 群組＝裡面擺得了東西的地方；kiln_hearth 群組＝自己帶柴、點了就燒一整輪的（窯、柴堆）
--   _state_fn(pos)  快照裡「現在的樣子」後面再接的一句（裡面有什麼、還燙不燙）
--   _rain_proof     火包在裡面，雨澆不熄（island_weather）
-- ------------------------------------------------------------------
-- fmt（可省）＝裡面的東西怎麼列（快照要替每一樣印編號，SPEC §4.2）
local function site_state(pos, fmt)
	return island_firing and island_firing.state_zh(pos, fmt) or nil
end
-- 黏土地：溪岸低地（island_mapgen 的 CLAY 表）。挖起來是黏土（island_actors 的 DIGGABLE）
solid("clay_ground", "黏土地", "dirt", { crumbly = 2 })
core.override_item("island_nodes:clay_ground", { tiles = { "island_dirt.png^[colorize:#8a8f96:130" } })
-- 擺在地上晾的坯：矮矮一攤，人跨得過去、不擋風
core.register_node("island_nodes:ware_spot", {
	description = "擺在地上的坯",
	tiles = { "island_dirt.png^[colorize:#8a8f96:170" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.4, -0.5, -0.4, 0.4, -0.2, 0.4 } },
	paramtype = "light",
	walkable = false,
	groups = { crumbly = 3, ware_site = 1 },
	_site = "ground",
	_guide = false, -- 通則不列：這一格就是地上，擺著的坯各有自己的條目（island_guide.node_key）
})
-- 露天堆燒的柴堆：柴本身就是燃料，點了燒一輪就剩一堆灰（裡面是燒好的東西），拿空了灰堆就沒了
local PILE_BOX = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 0.1, 0.5 } }
core.register_node("island_nodes:firing_pile", {
	description = "柴堆",
	tiles = { "island_tree.png" },
	drawtype = "nodebox", node_box = PILE_BOX, paramtype = "light",
	walkable = false,
	groups = { choppy = 3, ware_site = 1, kiln_hearth = 1 },
	_site = "pile", _lit = "island_nodes:firing_pile_lit",
})
core.register_node("island_nodes:firing_pile_lit", {
	description = "柴堆",
	tiles = { "island_tree.png^[colorize:#ff6a00:170" },
	drawtype = "nodebox", node_box = PILE_BOX, paramtype = "light",
	light_source = 13,
	walkable = false,
	groups = { choppy = 3, ware_site = 1, fire = 1, not_in_creative_inventory = 1 },
	_site = "pile", _state_zh = "燒著火", _unlit = "island_nodes:firing_pile_ash",
	_guide = "island_nodes:firing_pile", -- 通則歸柴堆那一條（點著、燒完都在那一條裡講）
	on_timer = fire_timer,
})
core.register_node("island_nodes:firing_pile_ash", {
	description = "燒過的灰堆",
	tiles = { "island_gravel.png^[colorize:#3a3a3a:170" },
	drawtype = "nodebox", node_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, -0.3, 0.5 } },
	paramtype = "light",
	walkable = false,
	groups = { crumbly = 3, ware_site = 1, not_in_creative_inventory = 1 },
	_site = "pile",
	_guide = "island_nodes:firing_pile",
})
-- 窯：黏土和石塊就地砌的小窯，有火膛、有頂。火包在裡面，雨澆不熄；熄了窯還在
local KILN_TILE = "island_dirt.png^[colorize:#a0522d:140"
core.register_node("island_nodes:kiln", {
	description = "窯",
	tiles = { KILN_TILE },
	groups = { cracky = 3, buildpart = 1, ware_site = 1, kiln_hearth = 1 },
	_measure = "座", _site = "kiln", _lit = "island_nodes:kiln_lit", _state_fn = site_state,
})
core.register_node("island_nodes:kiln_lit", {
	description = "窯",
	tiles = { KILN_TILE, KILN_TILE, KILN_TILE .. "^[colorize:#ff6a00:90" },
	light_source = 8,
	groups = { cracky = 3, buildpart = 1, ware_site = 1, fire = 1, not_in_creative_inventory = 1 },
	_measure = "座", _state_zh = "燒著火", _site = "kiln", _unlit = "island_nodes:kiln",
	_same_part = "island_nodes:kiln", _rain_proof = true, _state_fn = site_state,
	on_timer = fire_timer,
})
-- 灶也擺得了東西燒（沙→玻璃）：火照原本生在灶裡的那一套，這裡只補上「裡面有什麼」
for _, name in ipairs({ "island_nodes:stove", "island_nodes:stove_lit" }) do
	local groups = table.copy(core.registered_nodes[name].groups)
	groups.ware_site = 1
	core.override_item(name, { groups = groups, _site = "stove", _state_fn = site_state })
end
-- 磚牆、瓦頂：燒過的磚瓦不怕雨
core.register_node("island_nodes:brick_wall", {
	description = "磚牆",
	tiles = { "island_stone.png^[colorize:#a0432d:150" },
	groups = { cracky = 2, buildpart = 1 },
})
core.register_node("island_nodes:tile_roof", {
	description = "瓦頂",
	tiles = { "island_stone.png^[colorize:#7a3a2a:170" },
	groups = { cracky = 3, buildpart = 1 },
})
dofile(core.get_modpath("island_nodes") .. "/furnace.lua")
-- 石灰堆（SPEC §3.5.1 火堆、附錄 B 石灰）：貝殼或珊瑚石跟柴一層層堆起來點火，露天燒。
-- 跟營火是同一種「火」（fire 群組）：遠處看得到火光和煙、露天下雨會被澆熄、火邊一樣能取暖烤東西。
-- 差別在燒完：留下燒成的石灰；被雨澆熄＝還沒燒透，留下原來的殼（柴燒掉了）【假設：全有或全無】。
-- _fire_out＝火熄的時候照自己的規則留東西（跟煉爐同一個掛點）；_fire_zh＝近看是什麼樣子（快照用）
core.register_node("island_nodes:lime_heap", {
	description = "燒著的石灰堆",
	tiles = { "island_gravel.png^[colorize:#e8e0c8:120^[colorize:#ff6a00:60" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 0.2, 0.5 } },
	paramtype = "light",
	light_source = 10,
	walkable = false,
	groups = { fire = 1, not_in_creative_inventory = 1 },
	-- 燒成什麼、沒燒成留下什麼，堆的時候記在方塊上（light_heap）
	_fire_out = function(pos, doused)
		local drop = core.get_meta(pos):get_string(doused and "heap_raw" or "heap_done")
		core.remove_node(pos)
		for stack in drop:gmatch("[^;]+") do
			core.add_item(pos, stack)
		end
	end,
	_fire_zh = "一堆燒著的石灰堆（貝殼、石塊壓在燒著的柴上）",
	on_timer = fire_timer,
})

-- 點起一座燒東西的火堆：燒 burn_s 個模擬秒；done＝燒完留下什麼、raw＝被雨澆熄留下什麼（物品字串的陣列）
function island_nodes.light_heap(pos, burn_s, done, raw)
	local meta = core.get_meta(pos)
	meta:set_string("heap_done", table.concat(done, ";"))
	meta:set_string("heap_raw", table.concat(raw, ";"))
	island_nodes.light_fire(pos, burn_s, 1)
end
-- 第三批構件、家具、存放、照明、木牌
dofile(core.get_modpath("island_nodes") .. "/furnishing.lua")
-- 牛車（SPEC §3.5.4）：板輪牛車，世界裡看得到的一輛車。裝得了東西（內容存在方塊的 meta，跟貨箱同一套：
-- island_items/crate.lua）、挖不掉、不是構件（拆不了）。套上牛、被人牽著走的時候，這個方塊一格一格跟著挪
--（island_items/cart.lua 的 island_cart.move）。外觀先用方塊拼的：兩片板輪、車斗、前伸的轅。
core.register_node("island_nodes:ox_cart", {
	description = "牛車",
	tiles = { "island_bamboo_wall.png", "island_tree.png", "island_tree.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = {
		{ -0.5, -0.5, -0.4, -0.38, 0.5, 0.4 },   -- 左輪（整片木板，沒有輻）
		{ 0.38, -0.5, -0.4, 0.5, 0.5, 0.4 },     -- 右輪
		{ -0.38, -0.06, -0.06, 0.38, 0.06, 0.06 }, -- 軸
		{ -0.36, 0.06, -0.5, 0.36, 0.14, 0.5 },  -- 車底
		{ -0.36, 0.14, -0.5, -0.3, 0.5, 0.5 },   -- 車籠（編竹）
		{ 0.3, 0.14, -0.5, 0.36, 0.5, 0.5 },
		{ -0.36, 0.14, 0.44, 0.36, 0.5, 0.5 },
	} },
	selection_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 0.5, 0.5 } },
	-- 碰撞箱比一格高一點：牛和牽著車的人（最多跨一格）不會踩上別的車；空手的人翻得過去
	collision_box = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 0.7, 0.5 } },
	paramtype = "light",
	paramtype2 = "facedir",
	-- crate＝放得了東西（跟箱籃架櫃同一套，island_items/crate.lua；載重上限 _store 由 island_items/cart.lua 照資料填）。
	-- 沒有任何可挖的群組：徒手、工具都挖不掉
	groups = { cart = 1, crate = 1 },
	diggable = false,
	on_blast = function() end,
	_measure = "輛",
})
-- 延燒的燃料種類（SPEC §3.5.4 燃料表）：2027-01-01 新增的構件與家具照材質歸類——竹編竹搭的、木板做的、草蓆和布。
-- 土、石、磚、瓦、陶、爐子不會燒，不列。曬架、釀酒的竹筒在 register_process 那裡給
for fuel, names in pairs({
	bamboo_build = { "ladder", "scaffold", "fence_gate", "fence_gate_open", "bamboo_bed", "basket", "bamboo_shelf" },
	plank = { "plank_wall", "plank_door", "plank_door_open", "table", "stool", "sign", "wooden_chest", "cabinet",
		"loom", "ox_cart", island_nodes.CARGO_CRATE },
	woven = { "straw_mat", "cloth_sack", "flag" },
}) do
	for _, name in ipairs(names) do
		-- 名字裡已經有「:」＝照寫的名字（開局的貨箱，跟 furnishing.lua 的 part() 同一個慣例）
		local node = name:find(":", 1, true) and name or ("island_nodes:" .. name)
		assert(core.registered_nodes[node], "延燒燃料表列了不存在的構件：" .. name)
		core.override_item(node, { _fuel = fuel })
	end
end
dofile(core.get_modpath("island_nodes") .. "/texture_pending.lua")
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
