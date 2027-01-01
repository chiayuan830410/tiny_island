-- 樹、竹、灌叢的方塊（SPEC §3.5.3）。是哪一種寫在方塊上（_species），不看名字、也不看長在哪裡。
-- 別的 mod 認東西一律認群組：tree＝樹幹、leaves＝樹葉（fruit＝掛著果子）、bamboo＝竹、bush＝灌叢。
-- 長相的資料（樹形、樹幹粗細）在 plant_data.lua；貼圖由 tools/plantgen.sh 產生。

local P = dofile(core.get_modpath("island_nodes") .. "/plant_data.lua")
island_nodes.TREES = P.TREES
island_nodes.BUSHES = P.BUSHES
island_nodes.BAMBOO = P.BAMBOO
island_nodes.CROWN_LEAVES = P.CROWN_LEAVES
island_nodes.CROWN_LOWEST = P.CROWN_LOWEST
-- 找樹幹用（樹和竹都算一棵「樹」：砍伐、快照的「樹#」都認這兩個群組）
island_nodes.TRUNK_GROUPS = { "group:tree", "group:bamboo" }

-- 碰撞一律是一整格：樹幹畫得比一格細，但擋不擋路、擋不擋風跟以前一樣
local FULL_BOX = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 0.5, 0.5 } }

-- 三片互相垂直的薄片（椰子、林投的葉）：一片平的、兩片直的
local PLATES = { type = "fixed", fixed = {
	{ -0.5, -0.01, -0.5, 0.5, 0.01, 0.5 }, { -0.5, -0.5, -0.01, 0.5, 0.5, 0.01 }, { -0.01, -0.5, -0.5, 0.01, 0.5, 0.5 },
} }

local function trunk_name(id, part)
	return "island_nodes:trunk_" .. id .. ((part and part ~= "") and ("_" .. part) or "")
end

for id, sp in pairs(P.TREES) do
	local function trunk(part, box, own_tex)
		-- 有自己貼圖的段（掛椰子的那一格）另外一張；其餘共用這種樹的樹皮
		local tex = "island_trunk_" .. id .. (own_tex and ("_" .. part) or "")
		core.register_node(trunk_name(id, part), {
			description = sp.zh .. "的樹幹",
			tiles = { tex .. "_top.png", tex .. "_top.png", tex .. ".png" },
			drawtype = box and "nodebox" or nil,
			node_box = box and { type = "fixed", fixed = box } or nil,
			collision_box = box and FULL_BOX or nil,
			selection_box = box and FULL_BOX or nil,
			paramtype = box and "light" or nil,
			groups = { choppy = 2, tree = 1, not_in_creative_inventory = (part ~= "") and 1 or nil },
			_species = id,
		})
	end
	trunk("", sp.trunk.box)
	for part, def in pairs(sp.trunk.parts or {}) do
		trunk(part, def.box, def.own_tex)
	end
	for _, fruit in ipairs({ false, true }) do
		core.register_node("island_nodes:leaves_" .. id .. (fruit and "_fruit" or ""), {
			description = fruit and ("掛著果子的" .. sp.zh .. "葉") or (sp.zh .. "的葉"),
			tiles = { "island_leaves_" .. id .. (fruit and "_fruit" or "") .. ".png" },
			drawtype = sp.leaf_plates and "nodebox" or "allfaces_optional",
			node_box = sp.leaf_plates and PLATES or nil,
			collision_box = sp.leaf_plates and FULL_BOX or nil,
			selection_box = sp.leaf_plates and FULL_BOX or nil,
			use_texture_alpha = sp.leaf_plates and "clip" or nil,
			paramtype = "light",
			groups = { snappy = 3, leaves = 1, fruit = fruit and 1 or nil },
			_fuel = "leaves", -- 延燒的燃料種類（island_fire；樹幹不燒）
			_species = id,
			-- 同一片葉「樹上有果／沒果」的兩個樣子（island_actors 照季節與採摘換，SPEC §3.5.3）
			_look = { bare = "island_nodes:leaves_" .. id, fruit = "island_nodes:leaves_" .. id .. "_fruit" },
		})
	end
end

-- 這棵樹由下往上第 i 格（共 ht 格）用哪一個樹幹方塊
local function trunk_at(id, i, ht)
	local t = P.TREES[id].trunk
	if i == 1 and t.bottom then
		return trunk_name(id, t.bottom)
	elseif i == ht - 1 and t.below_top then
		return trunk_name(id, t.below_top)
	elseif t.cycle then
		return trunk_name(id, t.cycle[(i - 1) % #t.cycle + 1])
	end
	return trunk_name(id)
end

-- 一棵樹佔哪些格：{ { x, y, z, name, leaf }, ... }，座標相對樹基（最底一格樹幹＝0,1,0 之前的地面＝y 0）。
-- 樹幹在前、樹葉在後；樹葉只長在空的地方（leaf＝true 的由呼叫的人檢查）。
-- mapgen 和測試都從這裡拿，樹形只有一份。
-- turn＝整棵繞樹幹轉幾個 90°（0–3，沒給＝0）：島的四個方向要一模一樣，轉過去的那一棵連樹冠也要跟著轉。
-- 樹葉一律是「沒果」的樣子；有沒有果照季節和採摘換（island_actors/gather.lua）
function island_nodes.tree_cells(id, ht, turn)
	local sp = assert(P.TREES[id], "沒有這種樹：" .. tostring(id))
	local cells = {}
	for i = 1, ht do
		cells[#cells + 1] = { 0, i, 0, trunk_at(id, i, ht) }
	end
	local leaf = "island_nodes:leaves_" .. id
	for _, layer in ipairs(sp.crown) do
		for r, row in ipairs(layer.rows) do
			for c = 1, #row do
				local dx, dz = c - 3, r - 3
				-- 幹頂以下的正中間是樹幹
				if row:sub(c, c) == "L" and not (dx == 0 and dz == 0 and layer.e <= 0) then
					for _ = 1, turn or 0 do
						dx, dz = dz, -dx
					end
					cells[#cells + 1] = { dx, ht + layer.e, dz, leaf, true }
				end
			end
		end
	end
	return cells
end

-- 在 ground（地面那一格）上種一棵（測試與工具用；mapgen 直接寫進區塊資料）
function island_nodes.place_tree(ground, id, ht, turn)
	for _, c in ipairs(island_nodes.tree_cells(id, ht, turn)) do
		local p = vector.offset(ground, c[1], c[2], c[3])
		if not c[5] or core.get_node(p).name == "air" then
			core.set_node(p, { name = c[4] })
		end
	end
end

-- 這個方塊是哪一種樹／哪一種灌叢（不是就 nil）
function island_nodes.species_of(name)
	local def = core.registered_nodes[name]
	return def and def._species
end

-- 竹：細竹稈，不是整格方塊；最上面幾格帶枝葉。porous＝透風，不算擋風的牆
local BAMBOO_BOX = { type = "fixed", fixed = { -0.16, -0.5, -0.16, 0.16, 0.5, 0.16 } }
core.register_node("island_nodes:bamboo", {
	description = P.BAMBOO.zh,
	tiles = { "island_bamboo.png" },
	drawtype = "nodebox",
	node_box = BAMBOO_BOX,
	paramtype = "light",
	groups = { choppy = 3, bamboo = 1, porous = 1 },
	_fuel = "bamboo",
})
-- 竹梢：同一根稈，多了往四面伸的枝葉（兩片交叉的薄片）；碰撞仍只有稈
core.register_node("island_nodes:bamboo_top", {
	description = P.BAMBOO.zh,
	tiles = { "island_bamboo.png", "island_bamboo.png", "island_bamboo_top.png" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = {
		BAMBOO_BOX.fixed, { -0.5, -0.5, -0.01, 0.5, 0.5, 0.01 }, { -0.01, -0.5, -0.5, 0.01, 0.5, 0.5 },
	} },
	collision_box = BAMBOO_BOX,
	selection_box = BAMBOO_BOX,
	use_texture_alpha = "clip",
	paramtype = "light",
	groups = { choppy = 3, bamboo = 1, porous = 1, not_in_creative_inventory = 1 },
	_fuel = "bamboo",
})
-- 一叢竹由下往上第 i 格（共 ht 格）用哪一個方塊
function island_nodes.bamboo_at(i, ht)
	return i > ht - P.BAMBOO.top_n and "island_nodes:bamboo_top" or "island_nodes:bamboo"
end

-- 灌叢：叫不出名字的是一團枝葉；月桃、黃藤是一叢草本（交叉的兩片），佔的還是一整格
for id, b in pairs(P.BUSHES) do
	local look = b.fruit_node and { bare = "island_nodes:" .. b.node, fruit = "island_nodes:" .. b.fruit_node } or nil
	for _, node in ipairs({ b.node, b.fruit_node }) do
		core.register_node("island_nodes:" .. node, {
			description = b.zh,
			tiles = { "island_" .. node .. ".png" },
			drawtype = b.plant and "plantlike" or "allfaces_optional",
			visual_scale = b.plant,
			collision_box = FULL_BOX,
			selection_box = FULL_BOX,
			paramtype = "light",
			groups = { snappy = 3, bush = 1, fruit = node == b.fruit_node and 1 or nil,
				not_in_creative_inventory = node == b.fruit_node and 1 or nil },
			_species = id ~= "generic" and id or nil,
			_look = look,
			_fuel = "shrub",
		})
	end
end
