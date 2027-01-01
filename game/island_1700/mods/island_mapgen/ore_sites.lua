-- 礦點放在哪裡（SPEC §3.1、§3.5.4）：純幾何，沒有任何引擎呼叫，也不看地形雜訊。
-- 每一筆只寫「東邊那一份」的格子，轉四次（每次 90°）就是全島的；有 mirror 的再對軸線或對角線鏡射一次。
-- 所以四個登陸點（東南西北軸線上，離島心 450 公尺）看到的礦點位置、數量完全一樣。
-- 遊戲（island_mapgen 生成）、自動測試和畫俯視圖的工具（tools/oregen）讀同一份。
-- 座標：x 往東、z 往南（這個世界的北是 −z）；單位公尺＝格。
-- 「軸線上」的礦點實際放在軸線旁邊 3–5 格（OFF）：地形的雜訊是把座標轉進同一個象限再取樣的，
-- 軸線正好是象限的邊，邊的兩側取到的是不同地方的雜訊（高度接不起來）；整個礦點放在邊的同一側，
-- 四份的地形才會一模一樣。

local S = {}

-- 岩洞（硝土在最裡面）：從山腰的洞口沿軸線往島心水平挖進去。單位都是格
S.CAVE = {
	mouth_r = 100, -- 洞口離島心多遠（洞口那一格的地面高度＝洞底的高度）
	off = 4,       -- 洞的中線離軸線幾格
	inner_r = 90,  -- 挖到離島心多遠為止
	half_w = 1,    -- 洞寬的一半（1＝三格寬）
	room = 2,      -- 洞底上面淨空幾格（人站得進去）
	apron = 2,     -- 洞口外面幾格不長樹（走得進去）
}

local function block(x0, x1, z0, z1)
	local out = {}
	for x = x0, x1 do
		for z = z0, z1 do
			out[#out + 1] = { x, z }
		end
	end
	return out
end

-- 中間空一格的一圈（噴氣孔周圍的硫磺地）
local function ring(cx, cz)
	local out = {}
	for _, c in ipairs(block(cx - 1, cx + 1, cz - 1, cz + 1)) do
		if c[1] ~= cx or c[2] ~= cz then
			out[#out + 1] = c
		end
	end
	return out
end

-- 哪一種東西、放在哪幾格。ore＝礦（island_nodes.ORES 的 id）；node＝不是礦的方塊（噴氣孔）。
-- site＝同一處地方的代號（同一處可以有兩種：噴氣孔＋硫磺地、銅礦＋石英脈）；
-- at＝"axis" 在東南西北軸線一帶、"diag" 在對角線（溪谷）一帶；in_cave＝在岩洞裡（高度照洞底）
-- 位置的理由（都是【假設】，見 SPEC 附錄 B）：
--   噴氣孔、硫磺地：火口緣外側（火口裡是湖）；褐鐵礦：緊鄰噴氣帶外側（熱液換質帶的鐵帽）；
--   銅礦＋石英脈：再往外的山腰（熱液礦脈的氧化帶露頭）；岩洞：山腰岩坡（高處的地表是岩石）；
--   玉：溪上游兩岸；砂金：溪中游、坡度變緩的地方
local OFF = S.CAVE.off -- 軸線上的礦點中線離軸線幾格
S.LAYOUT = {
	{ site = "fumarole", at = "axis", node = "island_nodes:fumarole", cells = { { 52, OFF } } },
	{ site = "fumarole", at = "axis", ore = "sulfur", cells = ring(52, OFF) },
	{ site = "iron", at = "axis", ore = "iron_ore", cells = block(67, 69, OFF - 1, OFF + 1) },
	{ site = "vein", at = "axis", ore = "copper_ore", cells = block(88, 89, 36, 36), mirror = "axis" },
	{ site = "vein", at = "axis", ore = "quartz", cells = block(88, 89, 37, 37), mirror = "axis" },
	{ site = "cave", at = "axis", ore = "niter_earth", cells = block(S.CAVE.inner_r, S.CAVE.inner_r + 1, OFF - S.CAVE.half_w, OFF + S.CAVE.half_w), in_cave = true },
	{ site = "jade", at = "diag", ore = "jade", cells = { { 97, 101 }, { 98, 102 } }, mirror = "diag" },
	{ site = "placer", at = "diag", ore = "gold_ore", cells = block(190, 193, 190, 193) },
}
S.SITE_ZH = { fumarole = "噴氣孔與硫磺地", iron = "褐鐵礦露頭", vein = "銅礦露頭與石英脈", cave = "岩洞（硝土）",
	jade = "玉礦露頭", placer = "含金砂的溪床" }

-- 轉 90°：東 → 南 → 西 → 北（z 往南）
local function rot(x, z, k)
	for _ = 1, k do
		x, z = -z, x
	end
	return x, z
end
S.rot = rot
S.AXIS_ZH = { [0] = "東", "南", "西", "北" }     -- 軸線上的，轉 k 次在哪一邊
S.DIAG_ZH = { [0] = "東南", "西南", "西北", "東北" } -- 對角線上的

local function key(x, z)
	return x .. "," .. z
end
S.key = key

-- 全島每一格礦：{ x, z, node＝方塊, ore＝礦的 id（噴氣孔沒有）, site, k＝轉了幾次, at, in_cave }。
-- 順序固定（照 LAYOUT、k、格子）；同一格不會出現兩次
local plan
function S.plan()
	if plan then
		return plan
	end
	plan = {}
	local seen = {}
	for _, L in ipairs(S.LAYOUT) do
		local cells = {}
		for _, c in ipairs(L.cells) do
			cells[#cells + 1] = c
			if L.mirror == "axis" then
				cells[#cells + 1] = { c[1], -c[2] }
			elseif L.mirror == "diag" then
				cells[#cells + 1] = { c[2], c[1] }
			end
		end
		for k = 0, 3 do
			for _, c in ipairs(cells) do
				local x, z = rot(c[1], c[2], k)
				assert(not seen[key(x, z)], "兩種礦疊在同一格：" .. key(x, z))
				seen[key(x, z)] = true
				plan[#plan + 1] = { x = x, z = z, node = L.node or ("island_nodes:ore_" .. L.ore), ore = L.ore,
					site = L.site, k = k, at = L.at, in_cave = L.in_cave }
			end
		end
	end
	return plan
end

-- 四個岩洞：{ k, mouth＝洞口那一格 {x,z}, cells＝洞裡每一格 {x,z}, apron＝洞口外面那幾格 }
local caves
function S.caves()
	if caves then
		return caves
	end
	caves = {}
	local C = S.CAVE
	for k = 0, 3 do
		local cave = { k = k, cells = {}, apron = {} }
		local mx, mz = rot(C.mouth_r, C.off, k)
		cave.mouth = { x = mx, z = mz }
		for a = C.inner_r, C.mouth_r + C.apron do
			for b = C.off - C.half_w, C.off + C.half_w do
				local x, z = rot(a, b, k)
				local list = a < C.mouth_r and cave.cells or cave.apron
				list[#list + 1] = { x = x, z = z }
			end
		end
		caves[#caves + 1] = cave
	end
	return caves
end

-- 這一格是不是礦點的範圍（礦、噴氣孔、岩洞和洞口）：這些格子上不長樹和灌叢
local footprint
function S.footprint(x, z)
	if not footprint then
		footprint = {}
		for _, p in ipairs(S.plan()) do
			footprint[key(p.x, p.z)] = true
		end
		for _, cave in ipairs(S.caves()) do
			for _, list in ipairs({ cave.cells, cave.apron }) do
				for _, c in ipairs(list) do
					footprint[key(c.x, c.z)] = true
				end
			end
		end
	end
	return footprint[key(x, z)] or false
end

return S
