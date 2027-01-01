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
-- 植被（生成與「遠處看不看得穿」共用這幾個數，SPEC §4.2 遮蔽）
local TREE_OUTER_T = 0.93   -- 離島心這個相對半徑以外沒有樹（海灘帶）
local DENSE_T = 0.58        -- 以內是山坡密林，以外是平原疏林
local TREE_EVERY_DENSE = 18 -- 密林：每幾格一棵
local TREE_EVERY_SPARSE = 90 -- 疏林：每幾格一棵
local TRUNK_W_M = 1         -- 樹幹多寬（公尺）
local CANOPY_W_M = 5        -- 樹冠多寬（公尺）
local CANOPY_LO_M = 3       -- 樹冠底離地多高（公尺；幹高 4–6、葉從幹頂下一格起）
local CANOPY_HI_M = 8       -- 樹冠頂離地多高（公尺）
local BAMBOO_FRAC = 0.2     -- 十棵裡兩棵是竹（沒有樹冠）
local STREAM_END_T = 0.985  -- 溪流到離島心這個相對半徑為止（再外面是海）
local BEACH_T = 0.90        -- 以外、而且夠低的地是沙灘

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
			if perp < 2.5 and t < STREAM_END_T then
				h = h - 2
				channel = true
			end
		end
	end
	return floor(h), channel, t
end

-- 這一柱最上面那一格是什麼（節點名去掉 island_nodes: 的部分）。h, channel, t＝height() 的回傳
local function surface(h, channel, t)
	if t >= 1.0 then
		return (h <= SEA - 4) and "gravel" or "sand" -- 淺水鋪沙
	elseif channel then
		return "gravel" -- 溪床
	elseif h <= SEA + 2 and t > BEACH_T then
		return "sand" -- 海灘帶
	elseif t < RIM_T then
		return "gravel" -- 火口內
	elseif h > 90 then
		return "stone" -- 高處岩坡
	elseif t < 0.55 then
		return "grass_dark" -- 山坡深綠
	end
	return "grass"
end

-- 這一柱的水面在哪一格（y）、是哪種水；沒有水回傳 nil。
-- 海：岸外到海平面；火口湖：蓄到缺口高度；溪：貼河床單層
local function water(h, channel, t)
	if t >= 1.0 then
		return h < SEA and SEA or nil, "sea_water_source"
	elseif t < RIM_T and h < NOTCH then
		return NOTCH, "water_source"
	elseif channel then
		return h + 1, "water_source" -- 火口緣內側比缺口高的溪道也算
	end
	return nil
end

-- 給別的 mod 查天然地形用（遠處的東西有沒有被山、被樹擋住，SPEC §4.2；步行時間的量測 tools/walktime.sh）：
-- 不必把那一帶的區塊載進來
island_mapgen = { height = height, surface = surface, water = water, R = R }

-- 視線遮蔽用（island_sight.clear 的 env.ground）：(x,z) 的地面高度，以及那裡的樹有多密——
-- 視線貼地走一公尺碰到樹幹的機率、穿過樹冠那一層走一公尺碰到枝葉的機率、樹冠底與頂離地多高。
-- 沒有樹的地方只回傳高度。照的是生成時的天然樣子：之後砍掉、種下的樹不算
function island_mapgen.ground(x, z)
	local h, channel, t = height(x, z)
	if channel or t >= TREE_OUTER_T or t <= RIM_T or h <= SEA + 1 then
		return h
	end
	local per_m2 = 1 / (t < DENSE_T and TREE_EVERY_DENSE or TREE_EVERY_SPARSE)
	return h, per_m2 * TRUNK_W_M, per_m2 * (1 - BAMBOO_FRAC) * CANOPY_W_M, CANOPY_LO_M, CANOPY_HI_M
end

-- 站在 (x,z) 有可能看到的地形大目標（SPEC §4.2 遠處的地形）：每一種最近的那一個。
-- 只給「它在哪、多大」，看不看得到由 island_sight 決定。每筆：
--   key＝哪一種, x,y,z＝看的那一點, size＝關鍵尺寸（公尺）, vast＝比樹大得多（只有地形和眼前的東西擋得住）,
--   dist＝到它最近的邊有多遠（公尺；沒有＝到看的那一點）
local SEA_LOOK_M = 60    -- 看海看的是岸外這麼遠的海面（公尺）
local LOOK_UP_M = 1      -- 平躺在地上的目標（水面、沙灘）看的是它上方這麼高的一點：貼著地面的視線會被算成擋住（公尺）
local PEAK_ALSO_T = { 0.15, 0.22 } -- 山肩：離島心這兩個相對半徑的地方（高約 129、90 m）
local LANDMARK_SIZE = {  -- 各種大目標的關鍵尺寸（公尺）：量地圖得來
	peak = 300,   -- 山體（相對半徑 0.30 以內、高 55 m 以上的那一段）約 300 m 寬
	lake = 80,    -- 火口湖直徑約 85 m
	sea = 200,    -- 眼前一段海面【假設：取 200 m 寬的一段】
	beach = 40,   -- 沙灘帶寬約 40–50 m
	forest = 100, -- 密林的邊緣【假設：取 100 m 寬的一段】
	stream = 5,   -- 溪寬 5 m
}
function island_mapgen.landmarks(x, z)
	local r = sqrt(x * x + z * z)
	local out = {}
	if r < 1 then
		return out
	end
	local ux, uz = x / r, z / r -- 從島心指向這個人
	local t = r / R
	-- dist＝快照講的遠近（到它最近的邊；沒給＝到看的那一點）
	local function add(key, px, py, pz, vast, dist)
		out[#out + 1] = { key = key, x = px, y = py, z = pz, size = LANDMARK_SIZE[key], vast = vast, dist = dist }
	end
	local function on_ray(key, rr, up, vast, dist)
		local px, pz = ux * rr, uz * rr
		add(key, px, height(floor(px + 0.5), floor(pz + 0.5)) + up, pz, vast, dist)
	end
	if t > RIM_T then
		-- 山頂：火口緣朝這邊的那一點。山頂是圓的，從山下看不到最高那一點，
		-- 所以山頂下面一點的山肩（PEAK_ALSO_T）看得到也算看得到山頂
		on_ray("peak", RIM_T * R, 0, true)
		local peak = out[#out]
		peak.also = {}
		for i, at in ipairs(PEAK_ALSO_T) do
			if t > at then
				local px, pz = ux * at * R, uz * at * R
				peak.also[i] = { x = px, y = height(floor(px + 0.5), floor(pz + 0.5)), z = pz }
			end
		end
	end
	add("lake", 0, NOTCH + LOOK_UP_M, 0, true, max(0, r - RIM_T * R))
	if t < 1 then
		add("sea", ux * (R + SEA_LOOK_M), SEA + LOOK_UP_M, uz * (R + SEA_LOOK_M), false, R - r)
	end
	if t < TREE_OUTER_T then
		on_ray("beach", (1 + TREE_OUTER_T) / 2 * R, LOOK_UP_M, false, TREE_OUTER_T * R - r)
	end
	if t > DENSE_T then
		on_ray("forest", (DENSE_T - 0.03) * R, CANOPY_HI_M, true, r - DENSE_T * R)
	end
	-- 最近的溪：四條溪在四條對角線上，取這個人所在象限的那一條、離他最近的那一點
	local sx, sz = x >= 0 and 1 or -1, z >= 0 and 1 or -1
	local along = (x * sx + z * sz) / 1.4142
	along = max(RIM_T * R, min(STREAM_END_T * R - 5, along))
	local px, pz = floor(sx * along / 1.4142 + 0.5), floor(sz * along / 1.4142 + 0.5)
	local h, channel = height(px, pz)
	if channel then
		add("stream", px, h + 1 + LOOK_UP_M, pz, false)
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
	local cid = setmetatable({}, { __index = function(tbl, name)
		tbl[name] = core.get_content_id("island_nodes:" .. name)
		return tbl[name]
	end })
	local c_tree = core.get_content_id("island_nodes:tree")
	local c_leaves = core.get_content_id("island_nodes:leaves")
	local c_leavesf = core.get_content_id("island_nodes:leaves_fruit")
	local c_bamboo = core.get_content_id("island_nodes:bamboo")
	local c_bush = core.get_content_id("island_nodes:bush")

	local y0 = max(minp.y, -48)
	local y1 = min(maxp.y, PEAK + 12)

	-- 第一輪：柱狀地形
	for z = minp.z, maxp.z do
		for x = minp.x, maxp.x do
			local h, channel, t = height(x, z)
			local top = cid[surface(h, channel, t)]
			local wtop, wname = water(h, channel, t)
			local wid = wtop and cid[wname]
			for y = y0, y1 do
				local vi = area:index(x, y, z)
				local id
				if y <= h - 4 then
					id = c_stone
				elseif y <= h - 1 then
					id = (t < 1.0) and c_dirt or c_stone
				elseif y == h then
					id = top
				elseif wid and y <= wtop then
					id = wid -- 空中：水的歸屬
				end
				if id then
					data[vi] = id
				end
			end
		end
	end

	-- 第二輪：植被（決定性雜湊；只在本 chunk 內完整放得下才放）
	local seed = core.get_mapgen_setting("seed") or 0
	-- 混淆雜湊：避免線性雜湊的斜紋相關（竹子排柵欄 bug）
	local function hash(x, z)
		local h = bit.bxor(x * 73856093, z * 19349663)
		h = bit.bxor(h, bit.rshift(h, 13))
		h = bit.tobit(h * 1274126177)
		h = bit.bxor(h, bit.rshift(h, 16))
		return bit.band(h, 0x7fffffff)
	end
	for z = minp.z + 2, maxp.z - 2 do
		for x = minp.x + 2, maxp.x - 2 do
			local h, channel, t = height(x, z)
			if not channel and t < TREE_OUTER_T and t > RIM_T and h > SEA + 1 and h < 190
				and h + 9 <= y1 and h + 1 >= y0 then
				local hv = hash(x, z)
				-- 密度：山坡密林（~1/18）、平原疏林（~1/90）
				local density = (t < DENSE_T) and TREE_EVERY_DENSE or TREE_EVERY_SPARSE
				if hv % density == 0 then
					local kind = hv % 10
					if kind < BAMBOO_FRAC * 10 then
						-- 竹：細高一柱
						local ht = 5 + hv % 3
						for dy = 1, ht do
							data[area:index(x, h + dy, z)] = c_bamboo
						end
					else
						-- 樹：幹＋葉冠（果樹 15%）
						local ht = 4 + hv % 3
						for dy = 1, ht do
							data[area:index(x, h + dy, z)] = c_tree
						end
						local leaf = (hv % 20 < 3) and c_leavesf or c_leaves
						for dz = -2, 2 do
							for dx = -2, 2 do
								for dy = ht - 1, ht + 2 do
									if abs(dx) + abs(dz) + abs(dy - ht) <= 3 then
										local vi = area:index(x + dx, h + dy, z + dz)
										if data[vi] == core.CONTENT_AIR then
											data[vi] = leaf
										end
									end
								end
							end
						end
					end
				elseif hv % 61 == 0 then
					data[area:index(x, h + 1, z)] = c_bush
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
