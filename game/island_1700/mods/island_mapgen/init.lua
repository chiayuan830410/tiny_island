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

-- 起伏：大起伏、細起伏兩層雜訊，在摺疊座標 (u,v) 上取樣（乘上各處的強度在 height 裡）。
-- 摺疊的接縫：象限的兩條邊（v＝0 的 u 軸、u＝0 的 v 軸）在世界裡是同一條軸線（轉 90° 疊在一起），
-- 軸線兩側相鄰的兩柱一邊取 (a,0)、一邊取 (0,a) 的雜訊，原本各取各的，軸線上就是一道斷層
-- （自動測試量到山腰差十幾公尺；四個登陸點都在軸線上）。接法：兩條邊上都換成兩邊雜訊的平均，
-- 離邊越遠越回到原本的雜訊；離軸線 SEAM_W 以外一個位元都不動。四個方向仍然一模一樣：只看摺疊後的座標
local SEAM_W = 40 -- 接縫兩側多寬的一帶慢慢接起來（公尺）
local function seam_blend(d)
	local w = 1 - d / SEAM_W -- 在邊上＝1，離邊 SEAM_W＝0
	return w * w * (3 - 2 * w) -- smoothstep
end
local function seamless(noise, u, v)
	local n = noise:get_2d({ x = u, y = v })
	if v < SEAM_W then
		local a, b = noise:get_2d({ x = u, y = 0 }), noise:get_2d({ x = 0, y = u })
		n = n + seam_blend(v) * ((a + b) / 2 - a)
	end
	if u < SEAM_W then
		local a, b = noise:get_2d({ x = v, y = 0 }), noise:get_2d({ x = 0, y = v })
		n = n + seam_blend(u) * ((a + b) / 2 - b)
	end
	return n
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
		local fx, fz = fold(x, z)
		-- 雜訊強度：平原小、山坡大、火口內零
		local amp
		if t < RIM_T then
			amp = 0
		else
			local w = min(1, max(0, (0.62 - t) / 0.35))
			amp = 2 + 9 * w
		end
		if amp > 0 then
			local nh, nd = get_noises()
			h = h + seamless(nh, fx, fz) * amp + seamless(nd, fx, fz) * (amp * 0.25)
		end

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

-- 這一柱最上面那一格是什麼（節點名去掉 island_nodes: 的部分）。h, channel, t＝height() 的回傳；
-- x, z＝那一柱的座標（黏土地看座標；沒給就不算黏土）
local function surface(h, channel, t, x, z)
	if t >= 1.0 then
		return (h <= SEA - 4) and "gravel" or "sand" -- 淺水鋪沙
	elseif channel then
		return "gravel" -- 溪床
	elseif h <= SEA + 2 and t > BEACH_T then
		return "sand" -- 海灘帶
	elseif t < RIM_T then
		return "gravel" -- 火口內
	elseif x and clay_at(x, z) then
		return "clay_ground" -- 溪岸的黏土地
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
island_mapgen = { height = height, surface = surface, water = water, R = R, clay_at = clay_at }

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
	local cid = setmetatable({}, { __index = function(tbl, name)
		tbl[name] = core.get_content_id("island_nodes:" .. name)
		return tbl[name]
	end })

	local y0 = max(minp.y, -48)
	local y1 = min(maxp.y, PEAK + 12)

	-- 第一輪：柱狀地形
	for z = minp.z, maxp.z do
		for x = minp.x, maxp.x do
			local h, channel, t = height(x, z)
			local top = cid[surface(h, channel, t, x, z)]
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
	-- 礦點、噴氣孔、岩洞那幾格不種（off_ores）
	local plants = island_mapgen.off_ores(plants_in(minp.x - VEG.reach, maxp.x + VEG.reach, minp.z - VEG.reach, maxp.z + VEG.reach))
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
