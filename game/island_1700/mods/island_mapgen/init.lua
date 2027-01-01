-- island_mapgen：島的形狀完全由這裡的因果函數決定（SPEC D1/D27 拓撲）。
-- 固定種子（minetest.conf 的 fixed_map_seed）＋四重對稱雜訊 ⇒ 四個登陸向公平。
-- 湖與溪不是「畫上去」的任意線條：湖＝火口窪地蓄水到缺口高度，
-- 溪＝從四個缺口沿著被侵蝕的谷線往海走（D28 之後為近似水文）。

local R = 500 -- 島半徑（公尺＝node，D27：直徑 1 km）
local SEA = 0 -- 海平面
local PEAK = 150
local RIM_T = 0.085 -- 火口緣相對半徑
local CRATER_FLOOR = 138
local NOTCH = 144 -- 四個缺口高度（湖的溢流線）
local VALLEY_DEPTH = 15
local VALLEY_W = 45

local abs, sqrt, floor, exp, max, min = math.abs, math.sqrt, math.floor, math.exp, math.max, math.min

-- 四重對稱摺疊：把 (x,z) 旋轉進第一象限（0°..90°），雜訊在摺疊座標上取樣，
-- 四個方向就天生一模一樣。
local function fold(x, z)
	for _ = 1, 3 do
		if x >= 0 and z >= 0 then
			return x, z
		end
		x, z = -z, x -- 旋轉 90°
	end
	return x, z
end

local noise_hill, noise_detail
local function get_noises()
	if not noise_hill then
		noise_hill = core.get_perlin({
			offset = 0, scale = 1, seed = 7001, octaves = 3, persist = 0.55,
			spread = { x = 260, y = 260, z = 260 },
		})
		noise_detail = core.get_perlin({
			offset = 0, scale = 1, seed = 7002, octaves = 2, persist = 0.5,
			spread = { x = 48, y = 48, z = 48 },
		})
	end
	return noise_hill, noise_detail
end

-- 基準剖面：火口緣＝峰頂，往外經山坡、丘陵緩降到海岸。
local function base_profile(t)
	if t >= 1.0 then
		-- 岸外緩坡沙灘（約 12% 坡）：人走進海裡還走得回來，不是懸崖
		return max(SEA - 48, 1 - (t - 1.0) * 60)
	end
	if t < RIM_T then
		local u = t / RIM_T
		return CRATER_FLOOR + (PEAK - CRATER_FLOOR) * u * u * u
	end
	local anchors = {
		{ RIM_T, PEAK }, { 0.30, 55 }, { 0.58, 12 }, { 1.0, 1 },
	}
	for i = 1, #anchors - 1 do
		local t0, h0 = anchors[i][1], anchors[i][2]
		local t1, h1 = anchors[i + 1][1], anchors[i + 1][2]
		if t <= t1 then
			local u = (t - t0) / (t1 - t0)
			u = u * u * (3 - 2 * u) -- smoothstep
			return h0 + (h1 - h0) * u
		end
	end
	return 1
end

-- 地表高度（整數 y）。回傳 h 以及「是否在溪谷中線」(供放水)。
local function height(x, z)
	local r = sqrt(x * x + z * z)
	local t = r / R
	local h = base_profile(t)
	local channel = false

	if t < 1.0 then
		local nh, nd = get_noises()
		local fx, fz = fold(x, z)
		-- 雜訊強度：平原小、山坡大、火口內零
		local amp
		if t < RIM_T then
			amp = 0
		else
			local w = min(1, max(0, (0.62 - t) / 0.35))
			amp = 2 + 9 * w
		end
		h = h + nh:get_2d({ x = fx, y = fz }) * amp
			+ nd:get_2d({ x = fx, y = fz }) * (amp * 0.25)

		-- 對角線溪谷（摺疊座標中只剩一條 a=b 的對角線）
		if t > RIM_T * 0.8 then
			local perp = abs(fx - fz) / 1.4142
			local fade = min(1, (t - RIM_T) / RIM_T) * (1.15 - t)
			local carve = VALLEY_DEPTH * exp(-(perp / VALLEY_W) ^ 2) * max(0, fade)
			h = h - carve
			-- 火口缺口：把緣切到 NOTCH，往外下降
			if t < RIM_T * 2.4 and perp < 30 then
				h = min(h, NOTCH - (t - RIM_T) * 250)
			end
			-- 溪道：谷底中線再往下切一條淺溝
			if perp < 2.5 and t < 0.985 then
				h = h - 2
				channel = true
			end
		end
	end
	return floor(h), channel, t
end

-- 給別的 mod 查天然地形用（遠處的火光有沒有被山擋住，SPEC §4.2）：不必把那一帶的區塊載進來
island_mapgen = { height = height, R = R }

-- ------------------------------------------------------------------
-- 植被（SPEC §3.5.3）：哪裡長什麼，全部由座標算出來（決定性雜湊）。
-- 數字集中在這裡：
-- ------------------------------------------------------------------
local VEG = {
	t_max = 0.93,          -- 離島心超過這個比例（×R）就不長樹（海灘）
	forest_t = 0.58,       -- 這個比例以內是山坡密林，以外是平原疏林
	forest_every = 18,     -- 密林：每幾格有一棵
	plain_every = 90,      -- 疏林：每幾格有一棵
	bamboo_in_10 = 2,      -- 十棵裡幾棵是竹
	fruit_in_20 = 3,       -- 二十棵樹裡幾棵樹冠掛著野果
	tree_ht = { 4, 3 },    -- 樹幹幾格高：最矮、有幾種高度
	bamboo_ht = { 5, 3 },  -- 竹
	bush_every = 61,       -- 沒長樹的地方，每幾格有一叢灌叢
	margin = 2,            -- 樹冠伸出去幾格：離區塊邊緣這麼近的不種（放不完整）
	room_up = 9,           -- 一棵樹從地面往上最多佔幾格
}
-- 離島心多遠算哪一帶（公尺）；每一帶輪著長的樹種
local ZONE_COAST_M, ZONE_SLOPE_M = 380, 290 -- 樹長到離島心約 465 公尺；290 以內是山坡密林
local ZONES = {
	coast = { "coconut", "terminalia", "pandanus" },
	lowland = { "camphor", "melia", "acacia" },
	slope = { "acacia", "jiuqiong" },
}
for _, list in pairs(ZONES) do
	for _, id in ipairs(list) do
		assert(island_nodes.TREES[id], "island_nodes.TREES 沒有這種樹：" .. id)
	end
end
-- (x,z) 屬於哪一帶
local function zone_at(x, z)
	local r = sqrt(x * x + z * z)
	return r >= ZONE_COAST_M and "coast" or r >= ZONE_SLOPE_M and "lowland" or "slope"
end
local function tree_species_at(x, z)
	local list = ZONES[zone_at(x, z)]
	return list[(x * 7 + z * 13) % #list + 1]
end
-- 三叢裡一叢月桃、一叢黃藤（海邊那一帶沒有黃藤），其餘是叫不出名字的灌叢
local function bush_species_at(x, z)
	local k = (x * 11 + z * 5) % 3
	return k == 0 and "alpinia" or (k == 1 and zone_at(x, z) ~= "coast" and "rattan") or "generic"
end

-- 混淆雜湊：避免線性雜湊的斜紋相關（竹子排柵欄 bug）
local function hash(x, z)
	local h = bit.bxor(x * 73856093, z * 19349663)
	h = bit.bxor(h, bit.rshift(h, 13))
	h = bit.tobit(h * 1274126177)
	h = bit.bxor(h, bit.rshift(h, 16))
	return bit.band(h, 0x7fffffff)
end

-- (x,z) 這一柱長什麼：nil＝沒有；否則 { x, z, h＝地面高度, kind＝"tree"／"bamboo"／"bush", species, ht, fruit }。
-- y0..y1＝這個區塊寫得到的高度：整棵放不進去的不種。
local function plant_at(x, z, y0, y1)
	local h, channel, t = height(x, z)
	if channel or t >= VEG.t_max or t <= RIM_T or h <= SEA + 1 or h >= 190
		or h + VEG.room_up > y1 or h + 1 < y0 then
		return nil
	end
	local hv = hash(x, z)
	local forest = t < VEG.forest_t
	local every = forest and VEG.forest_every or VEG.plain_every
	if hv % every == 0 then
		-- 是竹還是樹、多高、掛不掛果，各抽一次。
		-- 密林照原本的抽法（三樣都直接拿 hv 來除）：hv 已經是 18 的倍數，所以其實抽不開——
		-- 樹一律 4 格高、竹一律 5 格高；這是既有世界的樣子，先不動（SPEC §3.5.3「已知的偏差」）。
		-- 疏林不能照抄：hv 是 90 的倍數，尾數一定是 0，每一棵都會抽到竹，平原和海邊就一棵樹都沒有
		-- （改成分樹種時量到的：椰子樹、欖仁樹、林投、樟樹、苦楝在世界上一棵都不存在）。
		-- 疏林改用 hv ÷ 90 之後的商來抽，三樣各用不同的位數，彼此才不相干。
		local q = forest and hv or floor(hv / every)
		local a, b, c = q, forest and q or floor(q / 10), forest and q or floor(q / 30)
		if a % 10 < VEG.bamboo_in_10 then
			return { x = x, z = z, h = h, kind = "bamboo", ht = VEG.bamboo_ht[1] + b % VEG.bamboo_ht[2] }
		end
		return { x = x, z = z, h = h, kind = "tree", species = tree_species_at(x, z),
			ht = VEG.tree_ht[1] + b % VEG.tree_ht[2], fruit = c % 20 < VEG.fruit_in_20 }
	elseif hv % VEG.bush_every == 0 then
		return { x = x, z = z, h = h, kind = "bush", species = bush_species_at(x, z) }
	end
end

-- 一個區塊（minp..maxp）裡長的東西，照種下去的順序
local function plants_in(minp, maxp)
	local out = {}
	if minp.y > PEAK + 20 or maxp.y < -60 then
		return out
	end
	local y0, y1 = max(minp.y, -48), min(maxp.y, PEAK + 12)
	for z = minp.z + VEG.margin, maxp.z - VEG.margin do
		for x = minp.x + VEG.margin, maxp.x - VEG.margin do
			out[#out + 1] = plant_at(x, z, y0, y1)
		end
	end
	return out
end

-- 整座島照規則會長出的東西（不必真的生成地形；測試拿來數每一種有幾棵、跟生成出來的對不對得上）。
-- 區塊怎麼切跟引擎一樣：一個區塊 chunksize×16 格，第 0 個區塊以原點為中心。
function island_mapgen.plan()
	local side = (tonumber(core.get_mapgen_setting("chunksize")) or 5) * 16
	local off = -floor(side / 16 / 2) * 16
	local k0, k1 = floor((-R - off) / side), floor((R - off) / side)
	local out = {}
	for ky = floor((-60 - off) / side), floor((PEAK + 20 - off) / side) do
		for kz = k0, k1 do
			for kx = k0, k1 do
				local minp = { x = off + side * kx, y = off + side * ky, z = off + side * kz }
				for _, p in ipairs(plants_in(minp, vector.offset(minp, side - 1, side - 1, side - 1))) do
					out[#out + 1] = p
				end
			end
		end
	end
	return out
end
island_mapgen.zone_at = zone_at
island_mapgen.ZONES = ZONES

-- ------------------------------------------------------------------
-- 礦點與岩洞（SPEC §3.1、§3.5.4）：位置是純幾何（ore_sites.lua），這裡只負責把它們放進地形。
-- 每一格礦就是一份儲量：挖掉就沒有了，跟著地圖存檔，不另外記帳。
-- ------------------------------------------------------------------
local ORE = dofile(core.get_modpath("island_mapgen") .. "/ore_sites.lua")
island_mapgen.ORE = ORE
island_mapgen.ore_plan = ORE.plan

-- 那一格礦放在哪個高度：地表那一格；岩洞裡的照洞底（＝洞口那一格的地面高度）
function island_mapgen.ore_y(p)
	if p.in_cave then
		local cave = ORE.caves()[p.k + 1]
		return (height(cave.mouth.x, cave.mouth.z))
	end
	return (height(p.x, p.z))
end

-- 礦點、噴氣孔、岩洞和洞口那幾格不長樹和灌叢。只在生成時略過：
-- plan() 照舊列出這幾棵（全島最多幾棵），釘住的植被數量不因為加了礦點而變（SPEC §3.5.3 已知的偏差④）
function island_mapgen.off_ores(plants)
	local out = {}
	for _, p in ipairs(plants) do
		if not ORE.footprint(p.x, p.z) then
			out[#out + 1] = p
		end
	end
	return out
end

-- 各種礦全島共幾格、東南西北各幾格（軸線上的照軸、對角線上的照對角）、總共挖得出多少
function island_mapgen.ore_reserves()
	local out = {}
	for _, p in ipairs(ORE.plan()) do
		local o = p.ore and island_nodes.ORE_BY_ID[p.ore]
		if o then
			local r = out[o.id] or { nodes = 0, by_k = { [0] = 0, 0, 0, 0 }, units = 0, kg = 0 }
			r.nodes, r.units, r.kg = r.nodes + 1, r.units + o.n, r.kg + o.n * o.item_kg
			r.by_k[p.k] = r.by_k[p.k] + 1
			out[o.id] = r
		end
	end
	return out
end

core.register_on_generated(function(minp, maxp, blockseed)
	if minp.y > PEAK + 20 or maxp.y < -60 then
		return
	end
	local vm, emin, emax = core.get_mapgen_object("voxelmanip")
	local data = vm:get_data()
	local area = VoxelArea:new({ MinEdge = emin, MaxEdge = emax })

	local c_stone = core.get_content_id("island_nodes:stone")
	local c_dirt = core.get_content_id("island_nodes:dirt")
	local c_grass = core.get_content_id("island_nodes:grass")
	local c_grassd = core.get_content_id("island_nodes:grass_dark")
	local c_sand = core.get_content_id("island_nodes:sand")
	local c_gravel = core.get_content_id("island_nodes:gravel")
	local c_water = core.get_content_id("island_nodes:water_source")
	local c_sea = core.get_content_id("island_nodes:sea_water_source")
	local y0 = max(minp.y, -48)
	local y1 = min(maxp.y, PEAK + 12)

	-- 第一輪：柱狀地形
	for z = minp.z, maxp.z do
		for x = minp.x, maxp.x do
			local h, channel, t = height(x, z)
			for y = y0, y1 do
				local vi = area:index(x, y, z)
				local id
				if y <= h - 4 then
					id = c_stone
				elseif y <= h - 1 then
					id = (t < 1.0) and c_dirt or c_stone
				elseif y == h then
					if t >= 1.0 then
						id = (y <= SEA - 4) and c_gravel or c_sand -- 淺水鋪沙
					elseif channel then
						id = c_gravel -- 溪床
					elseif h <= SEA + 2 and t > 0.90 then
						id = c_sand -- 海灘帶
					elseif t < RIM_T then
						id = c_gravel -- 火口內
					elseif h > 90 then
						id = c_stone -- 高處岩坡
					elseif t < 0.55 then
						id = c_grassd -- 山坡深綠
					else
						id = c_grass
					end
				else
					-- 空中：水的歸屬
					if y <= SEA and t >= 1.0 then
						id = c_sea -- 海
					elseif t < RIM_T and y <= NOTCH and y > h then
						id = c_water -- 火口湖：蓄到缺口高度
					elseif channel and y == h + 1 then
						id = c_water -- 溪水貼河床（單層）
					end
				end
				if id then
					data[vi] = id
				end
			end
		end
	end

	-- 第二輪：植被。樹幹、竹、灌叢直接種下去；樹葉只長在空的地方
	local cid = setmetatable({}, { __index = function(t, name)
		t[name] = core.get_content_id(name)
		return t[name]
	end })
	for _, p in ipairs(island_mapgen.off_ores(plants_in(minp, maxp))) do
		if p.kind == "bamboo" then
			for dy = 1, p.ht do
				data[area:index(p.x, p.h + dy, p.z)] = cid[island_nodes.bamboo_at(dy, p.ht)]
			end
		elseif p.kind == "tree" then
			for _, c in ipairs(island_nodes.tree_cells(p.species, p.ht, p.fruit)) do
				local vi = area:index(p.x + c[1], p.h + c[2], p.z + c[3])
				if not c[5] or data[vi] == core.CONTENT_AIR then
					data[vi] = cid[c[4]]
				end
			end
		else
			data[area:index(p.x, p.h + 1, p.z)] = cid["island_nodes:" .. island_nodes.BUSHES[p.species].node]
		end
	end

	-- 第三輪：岩洞與礦點（位置見 ore_sites.lua）。只寫這個區塊自己的格子；
	-- 每一格在哪、多高都只由座標決定，所以跨區塊的岩洞兩邊接得起來
	local function mine_here(x, z)
		return x >= minp.x and x <= maxp.x and z >= minp.z and z <= maxp.z
	end
	for _, cave in ipairs(ORE.caves()) do
		local floor = height(cave.mouth.x, cave.mouth.z)
		for _, c in ipairs(cave.cells) do
			if mine_here(c.x, c.z) then
				for y = max(floor + 1, minp.y), min(floor + ORE.CAVE.room, maxp.y) do
					data[area:index(c.x, y, c.z)] = core.CONTENT_AIR
				end
			end
		end
	end
	for _, p in ipairs(ORE.plan()) do
		if mine_here(p.x, p.z) then
			local y = island_mapgen.ore_y(p)
			if y >= minp.y and y <= maxp.y then
				data[area:index(p.x, y, p.z)] = cid[p.node]
			end
		end
	end

	vm:set_data(data)
	vm:calc_lighting()
	vm:write_to_map()
end)


-- 暫時的除錯探針（驗收後移除）：回報腳下計算高度與實際節點。
core.register_chatcommand("probe", {
	description = "地形探針",
	func = function(name)
		local pl = core.get_player_by_name(name)
		if not pl then return false end
		local p = pl:get_pos()
		local x, z = math.floor(p.x), math.floor(p.z)
		local h, ch, t = height(x, z)
		local out = string.format("x=%d z=%d | h=%d channel=%s t=%.4f NOTCH=%d | ", x, z, h, tostring(ch), t, NOTCH)
		for dy = 0, 9 do
			local n = core.get_node({ x = x, y = h + dy, z = z })
			out = out .. dy .. "=" .. n.name:gsub("island_nodes:", "") .. " "
		end
		return true, out
	end,
})


-- 伺服器端湖探針（驗收後移除）：主動 emerge 火口中心並記錄節點。
core.after(8, function()
	core.emerge_area({ x = 10, y = 100, z = 0 }, { x = 40, y = 170, z = 30 },
		function(bpos, action, remaining, param)
			if remaining == 0 then
				local out = "[lakeprobe] "
				for dy = 134, 146 do
					out = out .. dy .. "=" ..
						core.get_node({ x = 23, y = dy, z = 10 }).name:gsub("island_nodes:", "") .. " "
				end
			core.log("action", out)
			end
		end)
	-- 岸坡自檢：東岸往外每 10m 的海床高度（應緩降，不是斷崖）
	core.emerge_area({ x = 490, y = -60, z = -8 }, { x = 580, y = 40, z = 8 },
		function(bpos, action, remaining)
			if remaining == 0 then
				local out = "[shoreprobe] "
				for x = 495, 575, 10 do
					for y = 20, -50, -1 do
						local n = core.get_node({ x = x, y = y, z = 0 }).name
						if n ~= "air" and n ~= "ignore"
							and n ~= "island_nodes:sea_water_source"
							and n ~= "island_nodes:sea_water_flowing" then
							out = out .. x .. "→" .. y .. " "
							break
						end
					end
				end
				core.log("action", out)
			end
		end)
	-- 溪道自檢：對角線中段一點
	core.emerge_area({ x = 92, y = 10, z = 92 }, { x = 122, y = 120, z = 122 },
		function(bpos, action, remaining, param)
			if remaining == 0 then
				local x, z = 106, 106
				local h, ch, t = height(x, z)
				local out = string.format("[streamprobe] h=%d ch=%s t=%.3f | ", h, tostring(ch), t)
				for dy = -1, 6 do
					out = out .. (h + dy) .. "=" ..
						core.get_node({ x = x, y = h + dy, z = z }).name:gsub("island_nodes:", "") .. " "
				end
				core.log("action", out)
			end
		end)
end)
