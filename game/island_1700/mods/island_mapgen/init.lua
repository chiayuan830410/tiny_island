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
-- 第一象限只含 +x 軸、不含 +z 軸（x > 0 且 z >= 0）：兩條軸都算進來的話，+x 軸和 +z 軸上的點
-- 明明是同一個點轉 90°，卻各取各的雜訊——東、北兩個方向正中那一排就不一樣了。
-- 第三個回傳值＝轉了幾個 90°（樹冠要照這個數轉回去，見 tree_cells 的 turn）。
local function fold(x, z)
	for turn = 0, 2 do
		if x > 0 and z >= 0 then
			return x, z, turn
		end
		x, z = -z, x -- 旋轉 90°
	end
	return x, z, 3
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
	tree_ht = { 4, 3 },    -- 樹幹幾格高：最矮、有幾種高度
	bamboo_ht = { 5, 3 },  -- 竹
	bush_every = 61,       -- 沒長樹的地方，每幾格有一叢灌叢
	berry_in_4 = 1,        -- 叫不出名字的灌叢那一份裡，四叢有幾叢是刺莓【假設】
	reach = 2,             -- 樹冠伸出樹幹幾格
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

-- 混淆雜湊：避免線性雜湊的斜紋相關（竹子排柵欄 bug）
local function hash(x, z)
	local h = bit.bxor(x * 73856093, z * 19349663)
	h = bit.bxor(h, bit.rshift(h, 13))
	-- 乘出來超過 2^53，直接丟給 bit.tobit 是「未定義」：x86 取低 32 位元，ARM 會變成同一個數（整座島長滿竹）。
	-- 先對 2^32 取餘數（浮點取餘是精確的）再轉，哪一種機器都得到跟 x86 一樣的值
	h = bit.tobit((h * 1274126177) % 4294967296)
	h = bit.bxor(h, bit.rshift(h, 16))
	return bit.band(h, 0x7fffffff)
end

-- (x,z) 這一柱長什麼：nil＝沒有；否則
--   { x, z, h＝地面高度, kind＝"tree"／"bamboo"／"bush", species, ht, rank＝兩棵樹的葉搶同一格時誰先（小的先） }。
-- 只看座標，跟區塊怎麼切無關；雜湊、樹種都用摺疊後的座標算，所以四個方向轉 90° 完全一樣（SPEC §3.1）。
local function plant_at(x, z)
	local h, channel, t = height(x, z)
	if channel or t >= VEG.t_max or t <= RIM_T or h <= SEA + 1 or h + VEG.room_up > PEAK + 12 then
		return nil
	end
	local fx, fz, turn = fold(x, z)
	local hv = hash(fx, fz)
	local every = t < VEG.forest_t and VEG.forest_every or VEG.plain_every
	if hv % every == 0 then
		-- 「要不要長」用掉了 hv 除以 every 的餘數；是竹還是樹、多高，改用商的不同位數來抽，彼此才不相干。
		-- （原本三樣都直接拿 hv 來除：hv 既然是 18 或 90 的倍數，尾數、除以 3 的餘數就被綁死——
		--   平原每一棵都抽到竹、全島的樹一律 4 格高。SPEC §3.5.3）
		local q = floor(hv / every)
		if q % 10 < VEG.bamboo_in_10 then
			return { x = x, z = z, h = h, kind = "bamboo", rank = hv,
				ht = VEG.bamboo_ht[1] + floor(q / 10) % VEG.bamboo_ht[2] }
		end
		local list = ZONES[zone_at(x, z)]
		return { x = x, z = z, h = h, kind = "tree", rank = hv, turn = turn, species = list[(fx * 7 + fz * 13) % #list + 1],
			ht = VEG.tree_ht[1] + floor(q / 10) % VEG.tree_ht[2] }
	elseif hv % VEG.bush_every == 0 then
		-- 三叢裡一叢月桃、一叢黃藤（海邊那一帶沒有黃藤）；其餘的裡面四叢一叢是刺莓，剩下叫不出名字
		local k = (fx * 11 + fz * 5) % 3
		local species = k == 0 and "alpinia" or (k == 1 and zone_at(x, z) ~= "coast" and "rattan")
			or (floor(hv / VEG.bush_every) % 4 < VEG.berry_in_4 and "rubus") or "generic"
		return { x = x, z = z, h = h, kind = "bush", rank = hv, species = species }
	end
end

-- 一塊地（x0..x1, z0..z1）裡長的東西
local function plants_in(x0, x1, z0, z1)
	local out = {}
	for z = z0, z1 do
		for x = x0, x1 do
			out[#out + 1] = plant_at(x, z)
		end
	end
	return out
end

-- 整座島照規則會長出的東西（不必真的生成地形；測試拿來數每一種有幾棵、跟生成出來的對不對得上）
function island_mapgen.plan()
	return plants_in(-R, R, -R, R)
end
island_mapgen.plant_at = plant_at
island_mapgen.zone_at = zone_at
island_mapgen.ZONES = ZONES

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

	-- 第二輪：植被。每個區塊只寫自己範圍裡的格子；樹冠跨到隔壁區塊的那一半，由隔壁區塊自己寫
	-- （兩邊算的是同一份規則，拼起來就是完整的一棵）。所以種在哪裡跟區塊怎麼切無關。
	local cid = setmetatable({}, { __index = function(t, name)
		t[name] = core.get_content_id(name)
		return t[name]
	end })
	local function put(x, y, z, name, only_air)
		if x < minp.x or x > maxp.x or z < minp.z or z > maxp.z or y < y0 or y > y1 then
			return
		end
		local vi = area:index(x, y, z)
		if not only_air or data[vi] == core.CONTENT_AIR then
			data[vi] = cid[name]
		end
	end
	local plants = plants_in(minp.x - VEG.reach, maxp.x + VEG.reach, minp.z - VEG.reach, maxp.z + VEG.reach)
	-- 先種樹幹、竹、灌叢（一柱一個位置，不會互搶）
	for _, p in ipairs(plants) do
		if p.kind == "bamboo" then
			for dy = 1, p.ht do
				put(p.x, p.h + dy, p.z, island_nodes.bamboo_at(dy, p.ht))
			end
		elseif p.kind == "tree" then
			for _, c in ipairs(island_nodes.tree_cells(p.species, p.ht, p.turn)) do
				if not c[5] then
					put(p.x + c[1], p.h + c[2], p.z + c[3], c[4])
				end
			end
		else
			put(p.x, p.h + 1, p.z, "island_nodes:" .. island_nodes.BUSHES[p.species].node)
		end
	end
	-- 再長樹葉：只長在空的地方；兩棵樹搶同一格，rank 小的先。
	-- rank 是摺疊座標的雜湊，四個方向一樣，所以搶的結果四個方向也一樣（不能照掃描順序，那個轉 90° 就變了）
	table.sort(plants, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		elseif a.x ~= b.x then
			return a.x < b.x
		end
		return a.z < b.z
	end)
	for _, p in ipairs(plants) do
		if p.kind == "tree" then
			for _, c in ipairs(island_nodes.tree_cells(p.species, p.ht, p.turn)) do
				if c[5] then
					put(p.x + c[1], p.h + c[2], p.z + c[3], c[4], true)
				end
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
