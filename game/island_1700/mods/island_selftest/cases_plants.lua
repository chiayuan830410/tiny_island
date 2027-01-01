-- 樹種、竹、灌叢（SPEC §3.5.3）：每一種有自己的方塊與樹形；哪裡長什麼、長幾棵。

local case, T = island_selftest.case, island_selftest.T

-- 改成「每種樹各自的方塊」之前，一棵樹幹 4 格高、獨立的樹砍倒掉的東西（單一樹形：樹葉 50 格）
local OLD_DROP = { ["island_items:log"] = 3, ["island_items:branches"] = 8, ["island_items:fruit"] = 12 }

-- pos 附近地上各種東西各幾個
local function dropped(pos)
	local n = {}
	for _, o in ipairs(core.get_objects_inside_radius(pos, 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local name, count = island_items.parse_stack(le.itemstring)
			n[name] = (n[name] or 0) + count
			o:remove()
		end
	end
	return n
end

case("每種樹：立得起來、快照叫得出名字、砍倒掉的東西跟分樹種之前一樣", function()
	local g = T.flat(-400, 200, 14)
	T.set_day(1)
	core.set_timeofday(0.5)
	local ground = vector.offset(g, 4, -1, 0)
	local base = vector.offset(ground, 0, 1, 0)
	local st = T.actor(g, {})
	for id, sp in pairs(island_items.TREE_SPECIES) do
		for _, fruit in ipairs({ false, true }) do
			island_nodes.place_tree(ground, id, 4, fruit)
			local got_sp, got_id = island_items.tree_species(base)
			T.eq(got_id, id, "樹基那一格認得出是" .. sp.zh)
			T.check(got_sp == sp, "拿到的是這種樹的資料")
			if not fruit then
				T.sleep(0.6)
				local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
				T.check(seen:find("一棵" .. sp.zh, 1, true), "看到欄寫出「一棵" .. sp.zh .. "」：" .. seen)
			end
			local tree = island_items.collect_tree(base)
			T.eq(#tree.trunk, 4, sp.zh .. "樹幹 4 格")
			T.eq(#tree.leaves, island_nodes.CROWN_LEAVES, sp.zh .. "樹葉格數")
			island_items.fell_tree(tree)
			local d = dropped(base)
			T.eq(d["island_items:log"], OLD_DROP["island_items:log"], sp.zh .. "原木")
			T.eq(d["island_items:branches"], OLD_DROP["island_items:branches"], sp.zh .. "枝柴")
			T.eq(d["island_items:fruit"], fruit and OLD_DROP["island_items:fruit"] or nil, sp.zh .. "野果")
			T.eq(#core.find_nodes_in_area(vector.offset(base, -3, -1, -3), vector.offset(base, 3, 9, 3),
				{ "group:tree", "group:leaves" }), 0, sp.zh .. "砍倒後一格不剩")
		end
	end
	-- 竹：梢上帶枝葉的那幾格也是竹，整叢算一棵
	for i = 1, 6 do
		core.set_node(vector.offset(ground, 0, i, 0), { name = island_nodes.bamboo_at(i, 6) })
	end
	T.eq(core.get_node(vector.offset(ground, 0, 6, 0)).name, "island_nodes:bamboo_top", "最上面是竹梢")
	T.sleep(0.6)
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("一叢竹子", 1, true), "看到欄寫出竹子：" .. seen)
	local bamboo = island_items.collect_tree(base)
	T.check(bamboo.is_bamboo and #bamboo.trunk == 6, "整叢六格都算進去")
	island_items.fell_tree(bamboo)
	T.eq(dropped(base)["island_items:bamboo_pole"], 6, "六格竹掉六根竹竿")
	-- 灌叢：月桃、黃藤各有自己的方塊，叫不出名字的不進看到欄
	for id, sp in pairs(island_items.BUSH_SPECIES) do
		local p = vector.offset(g, -4, 0, 0)
		core.set_node(p, { name = "island_nodes:" .. island_nodes.BUSHES[id].node })
		local _, got = island_items.bush_species(p)
		T.eq(got, id, "認得出是" .. sp.zh)
		T.sleep(0.6)
		seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
		T.check(seen:find("一叢" .. sp.zh, 1, true), "看到欄寫出「一叢" .. sp.zh .. "」：" .. seen)
		core.set_node(p, { name = "island_nodes:bush" })
		T.eq(island_items.bush_species(p), nil, "一般的灌叢沒有種名")
		core.remove_node(p)
	end
	T.remove(st)
end)

-- 整座島照規則長出來的數量（東／北／南／西四個方向各幾棵；方向＝離哪一條軸近）。
-- slope（山坡密林）、灌叢三帶：改成分樹種「之前」把整座島生成出來數到的，改完要一模一樣。
-- lowland／coast 的樹與竹：同一次修正之後的數量（之前那兩帶每一棵都是竹，見 SPEC §3.5.3），釘住以後不許無聲變動。
local GOLDEN = {
	["tree:acacia@slope"] = { E = 1128, N = 1180, S = 1190, W = 1149 },
	["tree:jiuqiong@slope"] = { E = 1113, N = 1112, S = 1126, W = 1120 },
	["bamboo@slope"] = { E = 527, N = 577, S = 545, W = 562 },
	["bush:alpinia@coast"] = { E = 225, N = 202, S = 227, W = 243 },
	["bush:alpinia@lowland"] = { E = 212, N = 257, S = 244, W = 221 },
	["bush:alpinia@slope"] = { E = 257, N = 254, S = 290, W = 246 },
	["bush:generic@coast"] = { E = 447, N = 449, S = 466, W = 441 },
	["bush:generic@lowland"] = { E = 229, N = 242, S = 211, W = 224 },
	["bush:generic@slope"] = { E = 275, N = 260, S = 273, W = 268 },
	["bush:rattan@lowland"] = { E = 243, N = 240, S = 258, W = 238 },
	["bush:rattan@slope"] = { E = 290, N = 260, S = 273, W = 246 },
	["tree:acacia@lowland"] = { E = 121, N = 129, S = 126, W = 114 },
	["tree:camphor@lowland"] = { E = 127, N = 127, S = 108, W = 137 },
	["tree:melia@lowland"] = { E = 125, N = 125, S = 116, W = 105 },
	["tree:coconut@coast"] = { E = 126, N = 129, S = 124, W = 145 },
	["tree:terminalia@coast"] = { E = 120, N = 115, S = 134, W = 106 },
	["tree:pandanus@coast"] = { E = 129, N = 140, S = 129, W = 111 },
	["bamboo@lowland"] = { E = 88, N = 98, S = 96, W = 89 },
	["bamboo@coast"] = { E = 107, N = 83, S = 95, W = 96 },
}
-- 改之前平原和海邊的竹（那時每一棵都是竹）：現在同樣那些位置上是「竹＋樹」，總數要對得上
local OLD_PLAIN_BAMBOO = { lowland = 1831, coast = 1889 }
local SECTOR_SPREAD = 0.15 -- 四個方向裡最多和最少的，離平均不超過這個比例

local function sector(x, z)
	if math.abs(x) >= math.abs(z) then
		return x >= 0 and "E" or "W"
	end
	return z >= 0 and "N" or "S"
end
local function plan_key(p)
	return (p.kind == "bamboo" and "bamboo" or (p.kind .. ":" .. p.species)) .. "@" .. island_mapgen.zone_at(p.x, p.z)
end

case("哪裡長什麼：整座島每種樹、竹、灌叢的數量與四個方向的分布，跟釘住的數字一樣；七種樹都有", function()
	local count = {}
	for _, p in ipairs(island_mapgen.plan()) do
		local k = plan_key(p)
		count[k] = count[k] or { E = 0, N = 0, S = 0, W = 0 }
		local s = sector(p.x, p.z)
		count[k][s] = count[k][s] + 1
	end
	local function total(k)
		local c = count[k] or {}
		return (c.E or 0) + (c.N or 0) + (c.S or 0) + (c.W or 0)
	end
	for k, want in pairs(GOLDEN) do
		for _, s in ipairs({ "E", "N", "S", "W" }) do
			T.eq(count[k] and count[k][s], want[s], k .. " " .. s)
		end
	end
	for k in pairs(count) do
		T.check(GOLDEN[k], "多出一種沒釘住的：" .. k)
	end
	-- 平原、海邊：原本是竹的那些位置，現在竹加樹的總數不變（沒有多種、也沒有少種）
	for zone, old in pairs(OLD_PLAIN_BAMBOO) do
		local n = total("bamboo@" .. zone)
		for _, id in ipairs(island_mapgen.ZONES[zone]) do
			n = n + total("tree:" .. id .. "@" .. zone)
		end
		T.eq(n, old, zone .. " 種的位置總數")
	end
	-- 每一種樹都長得出來，四個方向差不多（SPEC §3.1 四個登陸方向資源相當）
	local by_species = {}
	for k, c in pairs(count) do
		local id = k:match("^tree:(%w+)@")
		if id then
			by_species[id] = by_species[id] or { E = 0, N = 0, S = 0, W = 0 }
			for s, n in pairs(c) do
				by_species[id][s] = by_species[id][s] + n
			end
		end
	end
	for id, sp in pairs(island_items.TREE_SPECIES) do
		local c = T.check(by_species[id], sp.zh .. "在島上一棵都沒有") and by_species[id]
		local mean = (c.E + c.N + c.S + c.W) / 4
		for s, n in pairs(c) do
			T.check(math.abs(n - mean) <= mean * SECTOR_SPREAD,
				("%s 在 %s 方向 %d 棵，離四向平均 %.0f 太遠"):format(sp.zh, s, n, mean))
		end
		core.log("action", ("[selftest] 　%s：東 %d、北 %d、南 %d、西 %d"):format(sp.zh, c.E, c.N, c.S, c.W))
	end
end)

case("生成出來的地跟規則對得上：海邊、平地、山坡各生成一塊，七種樹、竹、三種灌叢都真的長在該長的位置", function()
	-- 三塊各一個完整的區塊寬（跟引擎切的一樣），高度涵蓋兩層區塊。
	-- 挑島的西邊、別的案例不會去整地的地方：同一個世界裡別的案例鋪過平台的地上沒有樹
	local boxes = { { -432, -353 }, { -352, -273 }, { -272, -193 } }
	local Z0, Z1 = 48, 127
	local seen_kind = {}
	local plan = island_mapgen.plan()
	for _, bx in ipairs(boxes) do
		local minp, maxp = { x = bx[1], y = -32, z = Z0 }, { x = bx[2], y = 127, z = Z1 }
		local done = false
		core.emerge_area(minp, maxp, function(_, _, remaining)
			done = done or remaining == 0
		end)
		T.wait(function() return done end, 120, "生成 x=" .. bx[1])
		local planned = 0
		for _, p in ipairs(plan) do
			if p.x >= minp.x and p.x <= maxp.x and p.z >= minp.z and p.z <= maxp.z then
				local at = { x = p.x, y = p.h + 1, z = p.z }
				local name = core.get_node(at).name
				local what = ("(%d,%d,%d) 該是 %s %s，實際是 %s"):format(at.x, at.y, at.z, p.kind, tostring(p.species), name)
				if p.kind == "tree" then
					planned = planned + 1
					local _, id = island_items.tree_species(at)
					T.eq(id, p.species, what)
					local tree = island_items.collect_tree(at)
					T.eq(#tree.trunk, p.ht, what .. "：樹幹高度")
					T.check(#tree.leaves >= island_nodes.CROWN_LEAVES - 8, what .. "：樹冠有長出來（" .. #tree.leaves .. " 格）")
					seen_kind["tree:" .. id] = true
				elseif p.kind == "bamboo" then
					planned = planned + 1
					T.check(core.get_item_group(name, "bamboo") > 0, what)
					T.eq(#island_items.collect_tree(at).trunk, p.ht, what .. "：竹的高度")
					seen_kind.bamboo = true
				else
					T.eq(name, "island_nodes:" .. island_nodes.BUSHES[p.species].node, what)
					seen_kind["bush:" .. p.species] = true
				end
			end
		end
		-- 反過來：地上每一棵樹、每一叢竹都是規則種的，沒有多出來的
		local bases = 0
		for _, p in ipairs(core.find_nodes_in_area(minp, maxp, island_nodes.TRUNK_GROUPS)) do
			if not island_items.is_trunk(core.get_node(vector.offset(p, 0, -1, 0)).name) then
				bases = bases + 1
			end
		end
		T.eq(bases, planned, "x=" .. bx[1] .. " 這一塊的樹和竹的棵數")
	end
	for id, sp in pairs(island_items.TREE_SPECIES) do
		T.check(seen_kind["tree:" .. id], "生成的三塊地裡沒有" .. sp.zh)
	end
	for id, b in pairs(island_nodes.BUSHES) do
		T.check(seen_kind["bush:" .. id], "生成的三塊地裡沒有" .. b.zh)
	end
	T.check(seen_kind.bamboo, "生成的三塊地裡沒有竹")
end)
