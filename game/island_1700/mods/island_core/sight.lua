-- 看不看得到（SPEC §4.2「看不看得到」）：全世界只有這一個函式回答「這樣大的東西、隔這麼遠、
-- 在這種光線和天氣下，人眼看得到什麼程度」。人、動物、物品、構件、植物、地形、火都問它，
-- 不各自寫一個距離。這個檔只有算數（不碰引擎），所以不開遊戲也測得到（tools/puretest.sh）。
--
-- 做法：看得到＝視線沒被擋住（S.clear）且 東西的大小 ÷ 距離（視角）夠大（S.level）。
-- 三級的門檻越來越高：察覺（那裡有東西）、辨認（看得出是哪一類）、認出（是哪一個、細節）。

island_sight = {}
local S = island_sight

S.NONE, S.DETECT, S.RECOGNIZE, S.IDENTIFY = 0, 1, 2, 3

local ARCMIN_PER_RAD = 3437.75 -- 一弧度＝幾角分

-- 所有門檻與修正項（出處與可信度見 SPEC §4.2 的表；【假設】＝查不到文獻）
S.C = {
	-- 正常視力（20/20）分得開的最小視角：1 角分（Snellen；一組明暗條紋＝2 角分）
	mar_arcmin = 1,
	-- Johnson 準則（Johnson 1958）：目標的關鍵尺寸上要分得出幾組條紋，才有五成機會做到
	detect_cycles = 1.0,    -- 察覺：那裡有東西
	recognize_cycles = 4.0, -- 辨認：哪一類（人、動物、箱子）
	identify_cycles = 6.4,  -- 認出：同類裡的哪一個（哪種動物、哪個人、什麼東西）
	-- 動的東西比較容易察覺：察覺的門檻乘這個數，而且不受背景雜亂影響
	--【假設：周邊視野對運動敏感是教科書內容，倍率沒有找到可直接用的數字】
	moving_detect = 0.5,
	-- 光線：同一個東西要看清楚，視角得放大幾倍（白天＝1）
	acuity_day = 1,
	acuity_twilight = 2,      -- 晨昏【假設：白天與月夜之間】
	acuity_lit = 2,           -- 夜裡被火光照亮的東西【假設：跟晨昏一樣】
	-- 滿月下：6 倍。Shlaer 1937 摘要：桿細胞與錐細胞交接處的視力是 0.16（約 6 角分）；
	-- 「滿月下的地面亮度剛好在交接處附近」是【假設】
	acuity_full_moon = 6,
	acuity_starlight = 20,    -- 沒有月亮的星光下【假設：約 20/400；沒查到原始數據】
	full_moon_lux = 0.25,     -- 滿月照度最高約 0.3 lux（Kyba, Mohar & Posch 2017）
	starlight_lux = 0.001,    -- 星光約 0.001 lux（二手資料）
	-- 月相：朔望月 29.53 天；月亮的亮度不跟亮面比例成正比（上下弦約滿月的 8%，二手資料），
	-- 用「亮面比例的 moon_gamma 次方」近似【假設：只對滿月＝1、弦月＝0.08 兩點】
	synodic_days = 29.53,
	moon_gamma = 3.6,
	moon_age_at_landing = 7.4, -- 登島那天的月齡（天）【假設：上弦月；沒有史料可對】
	-- 晨昏與白天的分界（一天裡的第幾小時；沿用原本 vision_factor 的分界【假設】）
	dawn_h = 5, day_h = 6.5, dusk_h = 17.5, night_h = 19.5,
	-- 天氣：能見度 V（公尺）＝ 3.912 ÷ 消光係數（Koschmieder；對比剩 2% 就看不到）。
	-- 雨的消光係數（每公里）＝ rain_a × 雨量（mm/小時）^ rain_b。Atlas 1953 給的範圍是
	-- a 0.25–0.32、b 0.55–0.70（二手引述），這裡取範圍內的一組
	koschmieder = 3.912,
	contrast_floor = 0.02,
	rain_a = 0.312, rain_b = 0.67,
	-- 對比：需要的視角 ∝ 1 ÷ √對比（Ricco 定律：門檻對比 × 面積＝定值；Blackwell 1946）。
	-- 【假設】Ricco 定律白天只到約 1 角分、暗處約 10 角分，這裡拿來外推到更大的目標
	-- 視線有沒有被擋（S.clear）
	terrain_step_m = 4,     -- 沿視線每隔這麼遠比一次地面高度（公尺）
	terrain_samples = 64,   -- 一條視線最多比幾次（視線長就把間隔拉大：效能上限）
	terrain_margin_m = 0.5, -- 視線離地不到這麼高算被地面擋住（公尺）
	ray_step_m = 0.5,       -- 照實際的方塊看遮蔽時，沿視線每隔多遠看一格（公尺）
	ray_start_m = 0.6,      -- 從眼睛前面這麼遠開始看（自己站的那一格不算）
	ray_end_gap_m = 0.8,    -- 看到離目標這麼近為止（目標自己那一格不算）
	vast_near_m = 12,       -- 山、林這種大目標：只有眼前這麼近的東西（屋頂、牆、頭上的枝葉）擋得住
	-- 沒載入的遠處的樹：照 mapgen 的樹密度算「視線穿過多少樹」，累計超過這個數就算看不穿
	--【假設：1＝平均碰到一棵樹；林內能見距離沒有查到台灣的數字】
	forest_tau_max = 1,
}
local C = S.C

-- ------------------------------------------------------------------
-- 大小（公尺）：東西的關鍵尺寸＝正面看過去的高 × 寬的幾何平均（NVESD 的做法：√面積）
-- ------------------------------------------------------------------
function S.size_of_box(box)
	return math.sqrt((box[5] - box[2]) * (box[4] - box[1]))
end

-- 地上的一堆東西有多大：照重量換成體積再開立方根。
-- 密度 500 kg/m³【假設：介於鬆鬆一堆的貨與水之間】→ 大小＝(公斤 ÷ 500)^(1/3)
S.ITEM_DENSITY = 500
function S.size_of_kg(kg)
	return (math.max(kg, 0.01) / S.ITEM_DENSITY) ^ (1 / 3)
end

-- ------------------------------------------------------------------
-- 光線與天氣
-- ------------------------------------------------------------------
-- 月亮：第 day 天（登島後，可帶小數）的亮度（0..1，滿月＝1）與這個時刻在不在天上。
-- 月出時刻每天晚約 49 分鐘：新月跟太陽同升同落、滿月日落時升起
function S.moon(day, hour)
	local age = (day + hour / 24 + C.moon_age_at_landing) % C.synodic_days
	local phase = age / C.synodic_days
	local lit = (1 - math.cos(2 * math.pi * phase)) / 2
	local rise = (6 + phase * 24) % 24
	local since = (hour - rise) % 24
	return lit ^ C.moon_gamma, since < 12
end

-- 夜裡照度（lux）→ 視角要放大幾倍。滿月與星光兩點之間照對數內插
local function night_acuity(lux)
	local slope = math.log(C.acuity_starlight / C.acuity_full_moon)
		/ math.log(C.full_moon_lux / C.starlight_lux)
	local a = C.acuity_full_moon * (lux / C.full_moon_lux) ^ -slope
	return math.max(C.acuity_full_moon, math.min(C.acuity_starlight, a))
end

-- 雨量（mm/小時）→ 能見度（公尺）；沒下雨＝無限遠
function S.visibility_m(rain_mm_h)
	if not rain_mm_h or rain_mm_h <= 0 then
		return math.huge
	end
	return C.koschmieder / (C.rain_a * rain_mm_h ^ C.rain_b) * 1000
end

-- 現在看東西的條件。hour＝一天裡的第幾小時（0–24），day＝登島後第幾天，rain＝雨量（mm/小時）
-- 回傳 { regime＝"day"/"twilight"/"night", acuity＝視角要放大幾倍, vis_m＝能見度, moon＝夜裡月亮多亮（0..1，不在天上＝0） }
function S.conditions(hour, day, rain)
	local cond = { vis_m = S.visibility_m(rain), moon = 0 }
	if hour > C.day_h and hour < C.dusk_h then
		cond.regime, cond.acuity = "day", C.acuity_day
	elseif hour > C.dawn_h and hour < C.night_h then
		cond.regime, cond.acuity = "twilight", C.acuity_twilight
	else
		local bright, up = S.moon(day or 0, hour)
		cond.moon = up and bright or 0
		cond.regime = "night"
		cond.acuity = night_acuity(C.starlight_lux + cond.moon * C.full_moon_lux)
	end
	return cond
end

-- ------------------------------------------------------------------
-- 看得到什麼程度
-- ------------------------------------------------------------------
-- t＝要看的東西：
--   size     關鍵尺寸（公尺）
--   detail   要「認出」得看清楚的那個細節有多大（公尺；人＝臉）。沒寫＝跟 size 一樣
--   contrast 跟背景的對比（0..1，沒寫＝1；草叢裡的小東西小於 1）
--   moving   在動
--   lit      被火光照亮（夜裡照晨昏算）
--   glow     自己會發光（火焰）：夜裡、晨昏不受光線影響；白天對比照 t.day_contrast
-- d＝距離（公尺），cond＝S.conditions() 的回傳值。回傳 0（看不到）／1 察覺／2 辨認／3 認出
function S.level(t, d, cond)
	d = math.max(d, 0.1)
	-- 空氣（雨）讓對比剩下幾成
	local through = cond.vis_m == math.huge and 1 or math.exp(-C.koschmieder * d / cond.vis_m)
	if through < C.contrast_floor then
		return S.NONE
	end
	local acuity, contrast = cond.acuity, t.contrast or 1
	if t.glow then
		acuity = C.acuity_day
		if cond.regime == "day" then
			contrast = contrast * (t.day_contrast or 1)
		end
	elseif t.lit then
		acuity = math.min(acuity, C.acuity_lit)
	end
	local per_cycle = 2 * C.mar_arcmin * acuity / math.sqrt(through) -- 一組條紋要幾角分
	local k = per_cycle / math.sqrt(contrast)
	local angle = t.size / d * ARCMIN_PER_RAD
	if (t.detail or t.size) / d * ARCMIN_PER_RAD >= C.identify_cycles * k and angle >= C.recognize_cycles * k then
		return S.IDENTIFY
	elseif angle >= C.recognize_cycles * k then
		return S.RECOGNIZE
	elseif angle >= C.detect_cycles * (t.moving and per_cycle * C.moving_detect or k) then
		return S.DETECT
	end
	return S.NONE
end

-- 這樣的東西最遠到幾公尺還有 level 這一級（掃描範圍用；二分法，準到 0.5 公尺）
local RANGE_MAX_M = 20000
function S.range(t, level, cond)
	if S.level(t, RANGE_MAX_M, cond) >= level then
		return RANGE_MAX_M
	end
	local lo, hi = 0, RANGE_MAX_M
	while hi - lo > 0.5 do
		local mid = (lo + hi) / 2
		if S.level(t, mid, cond) >= level then
			lo = mid
		else
			hi = mid
		end
	end
	return lo
end

-- ------------------------------------------------------------------
-- 視線有沒有被擋
-- ------------------------------------------------------------------
-- eye、target＝兩端的位置。env＝世界怎麼查（由呼叫端給，這裡不碰引擎）：
--   env.near_m        眼前這麼遠以內照實際的方塊看（那一帶載進來了）；再遠的照天然地形算
--   env.block(p)      p 那一格：nil＝空的、"solid"＝實心（土石、牆、樹幹）、"leaves"＝枝葉、
--                     "unknown"＝那一格沒載入（改用天然地形判斷）
--   env.ground(x, z)  天然地形：地面高度、每公尺視線碰到樹幹的機率、碰到枝葉的機率、
--                     樹冠底離地多高、樹冠頂離地多高（後四個沒有樹＝nil）
-- o（可省）：
--   leaves_ok  枝葉不算擋住（火光、煙：枝葉有縫）
--   no_forest  不算遠處的樹（火光、煙，見 SPEC §4.2 已知限制）
--   vast       山、海、林這種大目標：比樹大得多，只有眼前的東西和地形擋得住
--   end_gap    視線看到離目標多遠為止（公尺；沒寫＝ray_end_gap_m。一處房子看到它的邊上為止）
function S.clear(eye, target, env, o)
	o = o or {}
	local dx, dy, dz = target.x - eye.x, target.y - eye.y, target.z - eye.z
	local d = math.sqrt(dx * dx + dy * dy + dz * dz)
	if d < C.ray_start_m then
		return true
	end
	dx, dy, dz = dx / d, dy / d, dz / d
	local function natural_blocks(s)
		local x, y, z = eye.x + dx * s, eye.y + dy * s, eye.z + dz * s
		local h = env.ground(math.floor(x + 0.5), math.floor(z + 0.5))
		return h + C.terrain_margin_m >= y
	end
	-- 眼前：照實際的方塊
	local stop = d - (o.end_gap or C.ray_end_gap_m) -- 看到這裡為止
	local near = math.min(stop, o.vast and C.vast_near_m or env.near_m)
	for s = C.ray_start_m, near, C.ray_step_m do
		local b = env.block({ x = eye.x + dx * s, y = eye.y + dy * s, z = eye.z + dz * s })
		if b == "solid" or (b == "leaves" and not o.leaves_ok)
			or (b == "unknown" and natural_blocks(s)) then
			return false
		end
	end
	-- 再遠：天然地形，加上沿路的樹
	local far_from = o.vast and C.vast_near_m or env.near_m
	if stop <= far_from then
		return true
	end
	local step = math.max(C.terrain_step_m, (stop - far_from) / C.terrain_samples)
	local tau = 0
	for s = far_from + step / 2, stop, step do
		local x, y, z = eye.x + dx * s, eye.y + dy * s, eye.z + dz * s
		local h, trunk, canopy, lo, hi = env.ground(math.floor(x + 0.5), math.floor(z + 0.5))
		if h + C.terrain_margin_m >= y then
			return false
		end
		if trunk and not o.vast and not o.no_forest then
			local up = y - h
			if up < lo then
				tau = tau + trunk * step
			elseif up < hi and not o.leaves_ok then
				tau = tau + canopy * step
			end
			if tau > C.forest_tau_max then
				return false
			end
		end
	end
	return true
end

-- ------------------------------------------------------------------
-- 快照的長度：遠處的東西彙整、每一欄有上限
-- ------------------------------------------------------------------
-- 同一類、同一個方位與遠近、同一個樣子的併成一句。
-- entries＝{ { d＝距離, noun＝"人", unit＝"個"（可省）, where＝"北，一兩百步外", tail＝"正往東走"（可省）, pri＝優先（小的先） }, ... }
-- 回傳 { { d, 文字, pri }, ... }（d＝那一組裡最近的）
function S.group(entries)
	local groups, order = {}, {}
	for _, e in ipairs(entries) do
		local key = e.noun .. "|" .. e.where .. "|" .. (e.tail or "")
		local g = groups[key]
		if not g then
			g = { n = 0, d = e.d, e = e, place = e.place }
			groups[key] = g
			order[#order + 1] = g
		end
		g.n = g.n + 1
		if e.d < g.d then
			g.d, g.place = e.d, e.place -- 併起來的那一句講的地方＝最近的那一個（走路的對象用）
		end
	end
	local out = {}
	for i, g in ipairs(order) do
		local e = g.e
		-- 沒有量詞的（「有東西」）不數幾個
		local count = e.unit and ((g.n == 1 and "一" or (g.n .. " ")) .. e.unit) or ""
		out[i] = { g.d, count .. e.noun .. "（" .. e.where .. "）" .. (e.tail or ""), e.pri, g.place }
	end
	return out
end

-- 一欄最多 max 句：超過時先留優先的（pri 小的；一樣就近的），留下來的照由近到遠排。
-- list＝{ { d, 文字, pri（可省，預設 PRI_DEFAULT） }, ... }；回傳留下來的那幾筆、被擠掉幾句
S.PRI_PERSON, S.PRI_MOVING, S.PRI_DEFAULT, S.PRI_FAR = 1, 2, 3, 4
function S.pick(list, max)
	local idx = {}
	for i = 1, #list do
		idx[i] = i
	end
	local function pri(i)
		return list[i][3] or S.PRI_DEFAULT
	end
	if #list > max then
		table.sort(idx, function(a, b)
			if pri(a) ~= pri(b) then
				return pri(a) < pri(b)
			elseif list[a][1] ~= list[b][1] then
				return list[a][1] < list[b][1]
			end
			return a < b
		end)
		for i = #idx, max + 1, -1 do
			idx[i] = nil
		end
	end
	table.sort(idx, function(a, b)
		if list[a][1] ~= list[b][1] then
			return list[a][1] < list[b][1]
		end
		return a < b
	end)
	local out = {}
	for i, k in ipairs(idx) do
		out[i] = list[k]
	end
	return out, #list - #out
end
