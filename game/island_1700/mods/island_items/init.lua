-- island_items：世界上存在的「物」。每一件都能躺在地上被看見、被撿走
--（掉落物用引擎內建的 item entity）。品質/狀態欄位之後隨製作系統加。

island_items = {}

local function item(name, desc, tex, stackmax, groups)
	core.register_craftitem("island_items:" .. name, {
		description = desc,
		inventory_image = "island_item_" .. tex .. ".png",
		stack_max = stackmax or 1,
		groups = groups,
	})
end

-- 工具（不可疊）。groups.axe＝能當斧頭用（屬性用資料定義，不比名字）
item("axe", "斧頭", "axe", 1, { axe = 1 })
item("stone_axe", "石斧", "stone_axe", 1, { axe = 1 })
item("stone_pick", "石鎬", "stone_pick", 1, { pick = 1 })
item("stone_sword", "石劍", "stone_sword", 1, { weapon = 2 }) -- 群組值＝殺傷力
item("hoe", "鋤頭", "hoe")
item("iron_pot", "鐵鍋", "pot")
item("knife", "刀", "knife", 1, { weapon = 1 }) -- 短刃：能傷人獸，不如石劍
item("flint_steel", "火石", "flint")
item("waterskin_empty", "水囊（空）", "skin_empty")
item("waterskin_full", "水囊（滿）", "skin_full")
item("fishing_net", "漁網", "net")
item("god_statue", "神像", "statue")

-- 材料與糧（可疊；1 個＝1 份，份量定義見 SPEC）
item("rice", "米（一斤裝）", "rice", 99)
item("cooked_rice", "熟飯（一餐）", "cooked_rice", 20)
item("log", "原木", "log", 10)
item("branches", "枝柴", "branches", 30)
item("bamboo_pole", "竹竿", "bamboo", 20)
item("fruit", "野果", "fruit", 30)
item("salt", "鹽（一斤裝）", "salt", 99)
item("cloth", "布", "cloth", 20)
item("rope", "繩子", "rope", 20)

-- 加工產物（配方見 crafts.lua；品質欄位之後接 §4.6）
item("sharp_bamboo", "削尖的竹竿", "sharp_bamboo", 10)
item("handle", "木柄", "handle", 10)
item("sharp_stone", "尖石", "sharp_stone", 10)
item("venison_raw", "生鹿肉（一塊）", "venison_raw", 20)
item("venison_cooked", "熟鹿肉（一塊）", "venison_cooked", 20)
item("dirt_pile", "土堆", "dirt_pile", 30)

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

dofile(core.get_modpath("island_items") .. "/crafts.lua")
