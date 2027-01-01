-- island_nodes：世界的「元素週期表」。這裡沒註冊的東西，世界上就不存在。
-- 貼圖：16x16 像素雜訊（固定種子產生，Minecraft 風）。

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

-- 建造構件（SPEC §4.5 第一期，D31）：由加工產出、放置消耗、可拆回。
-- buildpart 群組＝支撐檢查認的「構件」。
core.register_node("island_nodes:wooden_post", {
	description = "木柱",
	tiles = { "island_tree_top.png", "island_tree_top.png", "island_tree.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.22, -0.5, -0.22, 0.22, 0.5, 0.22 } },
	paramtype = "light",
	groups = { choppy = 2, buildpart = 1, porous = 1 },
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
core.register_node("island_nodes:earth_wall", {
	description = "土牆",
	tiles = { "island_dirt.png^[colorize:#9a7a50:90" },
	groups = { crumbly = 2, buildpart = 1 },
})
core.register_node("island_nodes:bamboo_roof", {
	description = "竹頂",
	tiles = { "island_bamboo_roof.png" },
	groups = { choppy = 3, buildpart = 1 },
})

island_nodes = {}
local FIRE_CHECK_EVERY = 1 -- 每隔多久看一次火燒完了沒（真實秒；只是查看的間隔，燒多久看的是世界時鐘）

-- 點起一堆火，燒 burn_s 個模擬秒。燒到什麼時候記在節點上（世界時鐘的時刻），
-- 不用引擎的計時器倒數：那是真實秒，中途換倍速就不準了
function island_nodes.light_fire(pos, burn_s)
	core.get_meta(pos):set_float("out_at", island_clock.now() + burn_s)
	core.get_node_timer(pos):start(FIRE_CHECK_EVERY)
end

-- 營火：有光、會燒完。被雨澆熄在 island_weather。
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
	on_timer = function(pos)
		if island_clock.now() < core.get_meta(pos):get_float("out_at") then
			return true -- 還在燒，下次再看
		end
		core.remove_node(pos)
		core.add_item(pos, "island_items:branches 1") -- 殘柴
		return false
	end,
})

-- 消掉引擎對缺省 mapgen 別名的警告（singlenode 其實用不到，仍補齊）。
core.register_alias("mapgen_stone", "island_nodes:stone")
core.register_alias("mapgen_water_source", "island_nodes:sea_water_source")
core.register_alias("mapgen_river_water_source", "island_nodes:water_source")
