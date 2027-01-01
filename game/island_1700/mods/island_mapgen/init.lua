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

-- 黏土地（SPEC §4.5「黏土、陶與燒製」）：溪岸的低地上一小片一小片。
-- 只看摺疊後的座標，所以四個方向一模一樣；不碰高度、不碰植被的生成。數字集中在這張表：
local CLAY = {
	t_min = 0.60, t_max = 0.88, -- 離島心多遠的一帶（佔半徑的比例）：山腳以下、海灘以上的低地
	bank_min = 3, bank_max = 10, -- 離溪道中線幾公尺之間（溪床本身是碎石）
	patch_m = 6,                 -- 一小片多大（公尺）
	patch_pct = 45,              -- 溪岸這一帶有幾成是黏土（百分比）【假設】
}
local function clay_at(x, z)
	local t = sqrt(x * x + z * z) / R
	if t < CLAY.t_min or t > CLAY.t_max then
		return false
	end
	local fx, fz = fold(x, z)
	local perp = abs(fx - fz) / 1.4142
	if perp < CLAY.bank_min or perp > CLAY.bank_max then
		return false
	end
	-- 一小片一小片：同一片裡的格子雜湊相同。只用 2^53 以內的整數乘法與取餘數——
	-- bit 函式庫遇到超過 2^51 的數，結果在 LuaJIT 的直譯與編譯兩種執行方式下會不一樣
	-- （自動測試抓到：同一格算兩次，一次是黏土、一次不是）
	local h = (floor(fx / CLAY.patch_m) * 73856093 + floor(fz / CLAY.patch_m) * 19349663) % 2147483647
	h = (h * 48271) % 2147483647
	h = (h * 48271) % 2147483647
	return h % 100 < CLAY.patch_pct
end

-- 給別的 mod 查天然地形用（遠處的火光有沒有被山擋住，SPEC §4.2）：不必把那一帶的區塊載進來
island_mapgen = { height = height, R = R, clay_at = clay_at }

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
	local c_clay = core.get_content_id("island_nodes:clay_ground")
	local c_water = core.get_content_id("island_nodes:water_source")
	local c_sea = core.get_content_id("island_nodes:sea_water_source")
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
					elseif clay_at(x, z) then
						id = c_clay -- 溪岸的黏土地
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
			if not channel and t < 0.93 and t > RIM_T and h > SEA + 1 and h < 190
				and h + 9 <= y1 and h + 1 >= y0 then
				local hv = hash(x, z)
				-- 密度：山坡密林（~1/18）、平原疏林（~1/90）
				local density = (t < 0.58) and 18 or 90
				if hv % density == 0 then
					local kind = hv % 10
					if kind < 2 then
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
