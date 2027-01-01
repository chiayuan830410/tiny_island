-- 量「人在這座島上走一趟要多久」（SPEC §3.1 走路速度）：不開引擎，用 island_mapgen 的地形函數
-- 和 island_pace 的速度函式，算四個登陸點到最近的淡水、到火口湖的最短步行時間。
-- 調了速度的數字（island_core/pace.lua）之後跑這支看後果。用法：tools/walktime.sh
--
-- 量的是什麼、沒量什麼：
--   - 地形＝天然地形（高度、地表、海／湖／溪）。樹、竹、灌叢不算（真的走要繞，會再慢一點）。
--   - 路線＝最省時間的路線（Dijkstra，八個方向）。角色實際上是照大腦說的方向一段一段直線走，只會更久。
--   - 坡度＝前後各半個 slope_span_m 的平均，跟遊戲裡「近一段路的平均」同一個尺度，不是同一個算法。

local MODS = "/game/mods/"
local function conf_seed(path)
	for line in io.lines(path) do
		local v = line:match("^%s*fixed_map_seed%s*=%s*(%d+)")
		if v then
			return tonumber(v)
		end
	end
	error("設定檔裡沒有 fixed_map_seed：" .. path)
end
dofile("/tools/puretest/fakecore.lua").load(MODS,
	{ "island_core", "island_nodes", "island_items", "island_body", "island_weather", "island_actors",
		"island_brain", "island_opening", "island_mapgen" },
	{ get_perlin = dofile("/tools/walktime/noise.lua")(conf_seed("/conf/minetest.conf")) })

-- 雜訊重做得對不對：引擎實際生成的兩處（伺服器日誌 2027-01-01 的 [streamprobe]、[shoreprobe]）
assert(island_mapgen.height(106, 106) == 39, "雜訊跟引擎對不上（106,106）")
assert(island_mapgen.height(495, 0) == -1 and island_mapgen.height(505, 0) == 0, "雜訊跟引擎對不上（東岸）")

local BODY, P, C = island_actors.BODY, island_pace, island_pace.CFG
local EXT = 560 -- 量到離島心多遠（公尺）；含岸外的淺海
local N = 2 * EXT + 1
local function idx(x, z)
	return (z + EXT) * N + (x + EXT) + 1
end

-- 每一柱：腳站多高、地表種類、水深、是不是浮著、是不是淡水
local foot, terr, wade, float, fresh = {}, {}, {}, {}, {}
for z = -EXT, EXT do
	for x = -EXT, EXT do
		local h, channel, t = island_mapgen.height(x, z)
		local i = idx(x, z)
		local def = core.registered_nodes["island_nodes:" .. island_mapgen.surface(h, channel, t, x, z)]
		local wtop, wname = island_mapgen.water(h, channel, t)
		local depth = wtop and (wtop - h) or 0
		foot[i], terr[i], wade[i] = h + 0.5, def._terrain, depth
		if depth > BODY.float then
			float[i], foot[i] = true, wtop + 0.5 - BODY.float
		end
		fresh[i] = wtop and not core.registered_nodes["island_nodes:" .. wname].groups.sea or false
	end
end

local DIRS = {}
for dz = -1, 1 do
	for dx = -1, 1 do
		if dx ~= 0 or dz ~= 0 then
			DIRS[#DIRS + 1] = { dx = dx, dz = dz, len = math.sqrt(dx * dx + dz * dz) }
		end
	end
end

-- 速度模型：fn(i, slope) → 這一柱走多快（公尺／秒）
local function after(person)
	return function(i, slope)
		if float[i] then
			return P.swim(person)
		end
		person.slope, person.terrain, person.wade = slope, terr[i], wade[i]
		return P.walk(person)
	end
end
-- 改之前：不看坡度、地表、負重、亮度；泡到腰以上（水深超過 0.6 m）五成
local function before(i)
	return 2.6 * (wade[i] > 0.6 and 0.5 or 1)
end

local function clamp(v)
	return math.max(-EXT, math.min(EXT, v))
end

-- 從 (sx,sz) 出發，到每一柱最少幾秒（Dijkstra）；回傳 秒數表、路程表（公尺）
local function spread(sx, sz, speed)
	local time, dist, done = {}, {}, {}
	local heap, hn = {}, 0
	local function push(t, i)
		hn = hn + 1
		local k = hn
		while k > 1 do
			local p = math.floor(k / 2)
			if heap[p][1] <= t then
				break
			end
			heap[k] = heap[p]
			k = p
		end
		heap[k] = { t, i }
	end
	local function pop()
		local top, last = heap[1], heap[hn]
		heap[hn] = nil
		hn = hn - 1
		local k = 1
		while hn > 0 do
			local c = 2 * k
			if c > hn then
				break
			end
			if c < hn and heap[c + 1][1] < heap[c][1] then
				c = c + 1
			end
			if heap[c][1] >= last[1] then
				break
			end
			heap[k] = heap[c]
			k = c
		end
		if hn > 0 then
			heap[k] = last
		end
		return top[1], top[2]
	end
	local s = idx(sx, sz)
	time[s], dist[s] = 0, 0
	push(0, s)
	local half = math.floor(C.slope_span_m / 2)
	while hn > 0 do
		local t, i = pop()
		if not done[i] then
			done[i] = true
			local x, z = (i - 1) % N - EXT, math.floor((i - 1) / N) - EXT
			for _, d in ipairs(DIRS) do
				local nx, nz = x + d.dx, z + d.dz
				if math.abs(nx) <= EXT and math.abs(nz) <= EXT then
					local j = idx(nx, nz)
					-- 跨得上去才走得過去（人 2.3 m）；浮著的不算坡
					if not done[j] and foot[j] - foot[i] <= BODY.climb + 0.01 then
						local a = idx(clamp(nx - d.dx * half), clamp(nz - d.dz * half))
						local b = idx(clamp(nx + d.dx * half), clamp(nz + d.dz * half))
						local slope = float[j] and 0 or (foot[b] - foot[a]) / (2 * half * d.len)
						local nt = t + d.len / speed(j, slope)
						if not time[j] or nt < time[j] then
							time[j], dist[j] = nt, dist[i] + d.len
							push(nt, j)
						end
					end
				end
			end
		end
	end
	return time, dist
end

-- 一張時間表裡，符合 want(i) 的柱子中最早到的那一個
local function first(time, dist, want)
	local bt, bi
	for i, t in pairs(time) do
		if want(i) and (not bt or t < bt) then
			bt, bi = t, i
		end
	end
	return bt, dist[bi], (bi - 1) % N - EXT, math.floor((bi - 1) / N) - EXT
end

local function mmss(s)
	return ("%d 分 %02d 秒"):format(math.floor(s / 60), math.floor(s % 60))
end

local R = island_mapgen.R
local function is_lake(i)
	local x, z = (i - 1) % N - EXT, math.floor((i - 1) / N) - EXT
	return fresh[i] and float[i] and x * x + z * z < (R * 0.1) ^ 2
end

-- 量哪幾種人
local PEOPLE = {
	{ "改之前（一律 2.6 m/s）", before },
	{ "改之後：大人、空手、白天", after({ load = 0, light = 1, age = 30 }) },
	{ "改之後：大人、背體重四分之一、白天", after({ load = 0.25, light = 1, age = 30 }) },
	{ "改之後：大人、背到上限（體重一半）、白天", after({ load = 0.5, light = 1, age = 30 }) },
	{ "改之後：大人、空手、全黑的夜裡", after({ load = 0, light = 0, age = 30 }) },
	{ "改之後：8 歲小孩、空手、白天", after({ load = 0, light = 1, age = 8 }) },
}

print("# 步行時間（模擬時間；1 倍速時畫面上的真實時間＝÷72）")
print()
for _, row in ipairs(PEOPLE) do
	print("## " .. row[1])
	for _, ship in ipairs(island_opening.SHIPS) do
		local time, dist = spread(ship.x, ship.z, row[2])
		local wt, wd, wx, wz = first(time, dist, function(i) return fresh[i] end)
		local lt, ld = first(time, dist, is_lake)
		print(("%s（%d,%d）→ 最近的淡水（%d,%d）：%s，路程 %d m｜→ 火口湖：%s，路程 %d m"):format(
			ship.zh, ship.x, ship.z, wx, wz, mmss(wt), wd, mmss(lt), ld))
	end
	print()
end

-- 不繞路、從登陸點筆直走向島心（角色說「往西邊走」就是這樣走），用遊戲裡同一個坡度算法
print("# 筆直走向島心（大人、空手、白天；不繞路）")
do
	local ship = island_opening.SHIPS[1]
	local len = math.sqrt(ship.x ^ 2 + ship.z ^ 2)
	local ux, uz = -ship.x / len, -ship.z / len
	local slope, t, prev, lake_at, blocked = 0, 0, nil, nil, nil
	local marks = {}
	for m = 0, len do
		local i = idx(math.floor(ship.x + ux * m + 0.5), math.floor(ship.z + uz * m + 0.5))
		if prev and foot[i] - foot[prev] > BODY.climb + 0.01 then
			blocked = m
			break
		end
		if is_lake(i) then
			lake_at = m
			break
		end
		if prev then
			slope = P.slope_after(slope, float[i] and 0 or foot[i] - foot[prev], 1)
			t = t + 1 / (float[i] and P.swim({ age = 30 })
				or P.walk({ slope = slope, terrain = terr[i], wade = wade[i], age = 30, light = 1, load = 0 }))
		end
		prev = i
		if m > 0 and m % 100 == 0 then
			marks[#marks + 1] = ("%d m：%s（腳下高 %d m）"):format(m, mmss(t), foot[i])
		end
	end
	print(ship.zh .. " " .. table.concat(marks, "｜"))
	print(blocked and ("走了 %d m、%s 之後被爬不上去的陡坡擋住"):format(blocked, mmss(t))
		or lake_at and ("走到火口湖邊：%d m、%s（改之前 %s）"):format(lake_at, mmss(t), mmss(lake_at / 2.6)))
end
print()

print("# 各種條件下的速度（公尺／秒｜km/h）")
local function show(label, inp)
	local v = P.walk(inp)
	print(("%-44s %.2f｜%.1f"):format(label, v, v * 3.6))
end
for key, t in pairs(P.TERRAIN) do
	show("平地・" .. t.zh, { terrain = key })
end
for _, s in ipairs({ -0.3, -0.1, 0.1, 0.2, 0.3, 0.5, 0.9 }) do
	show(("草地・坡度 %+d%%"):format(s * 100), { terrain = "grass", slope = s })
end
for _, r in ipairs({ 0.1, 0.25, 0.4, 0.5 }) do
	show(("草地・平地・背體重的 %d%%"):format(r * 100), { terrain = "grass", load = r })
end
show("草地・平地・全黑", { terrain = "grass", light = 0 })
show("沙地・水深到膝", { terrain = "sand", wade = C.wade_knee_m })
show("碎石溪床・水深到腰", { terrain = "gravel", wade = C.wade_waist_m })
show("有路的平地（還沒有路，列出來對照）", { path = true })
print(("%-44s %.2f｜%.1f"):format("游", P.swim({}), P.swim({}) * 3.6))
print(("%-44s %.2f｜%.1f"):format("草地・平地・全力跑", P.run({ terrain = "grass" }), P.run({ terrain = "grass" }) * 3.6))
print(("%-44s %.2f｜%.1f"):format("草地・平地・力氣用完後的小跑",
	P.run({ terrain = "grass", spent = true }), P.run({ terrain = "grass", spent = true }) * 3.6))
print()
local v = P.walk({ terrain = "grass" })
print("# 一個模擬日（1 倍速＝真實 20 分鐘）在平的草地上、空手、白天，能走多遠")
for _, h in ipairs({ 1, 4, 8, 12 }) do
	print(("走 %2d 小時：改之前 %5.1f km｜改之後 %5.1f km"):format(h, 2.6 * 3.6 * h, v * 3.6 * h))
end
