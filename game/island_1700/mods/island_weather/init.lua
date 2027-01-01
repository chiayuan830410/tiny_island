-- island_weather：天氣是世界唯一的外部輸入（SPEC §3.3、D32）。
-- 每一天的天氣＝f(固定種子, 第幾天)：可重算、與存讀檔無關，所以田土水分、
-- 草的生長可以事後一口氣補算，不必每格每天都醒著。
-- 這裡只產生天氣與它的直接物理後果（澆熄露天的火、畫面上的雨）；
-- 淋濕與寒冷在 island_body，由 island_actors 把環境餵進去。

island_weather = {}

-- ------------------------------------------------------------------
-- 氣候資料：恆春站（467590）CWA 1991–2020 平均（SPEC 附錄 A）。索引＝月份。
-- ------------------------------------------------------------------
local CLIMATE = {
	rain_mm = { 21.8, 23.2, 16.0, 35.2, 146.6, 350.7, 391.3, 533.4, 320.3, 125.3, 58.3, 29.0 }, -- 月雨量 mm
	rain_days = { 5.1, 5.0, 3.2, 4.3, 9.4, 15.0, 15.8, 17.5, 13.5, 8.6, 4.7, 4.0 }, -- 月降雨日數（≥0.1mm）
	temp_c = { 21.1, 21.7, 23.3, 25.4, 27.3, 28.4, 28.7, 28.3, 27.8, 26.5, 24.7, 22.2 }, -- 月均溫 °C
	range_c = { 5.8, 6.5, 6.8, 6.9, 6.7, 6.0, 6.1, 6.2, 6.2, 5.6, 5.3, 5.1 }, -- 平均日較差 °C
	wind_ms = { 4.3, 3.9, 3.6, 3.1, 2.6, 2.4, 2.6, 2.4, 2.9, 4.2, 4.8, 5.0 }, -- 月均風速 m/s
	-- 參考蒸發散量 mm/日【假設：恆春逐月 ET0 查無文獻，附錄 A】
	et0_mm_day = { 3.0, 3.5, 4.5, 5.0, 5.5, 5.5, 6.0, 5.5, 5.0, 4.5, 3.5, 3.0 },
	-- 盛行風向：風「從」哪個方位吹來（度；0＝北、90＝東，順時針）。10–4 月東北季風（恆春的落山風），
	-- 6–8 月西南季風【假設：只照季風的盛行風向取值，逐月的測站風花圖沒有查；5、9 月是換季，取中間】
	wind_from_deg = { 40, 40, 45, 60, 120, 200, 220, 220, 70, 40, 40, 40 },
}
local WIND_SWING_DEG = 30 -- 每天的風向在盛行風向左右擺多少（度）【假設】
-- 燃料與草的乾濕（SPEC §3.3「乾濕」）：最近 MOIST_DAYS 天的雨量 ÷ 同一段的蒸發散量
local MOIST_DAYS = 30
local MOIST_MIN = 0.1      -- 再乾也算這麼多【假設】
local WET_RAIN_MM = 1      -- 一天下這麼多才算「下過雨」（mm；dry_days 用的同一條線）
local DRY_LOOKBACK_DAYS = 60 -- 往回找上一場雨最多找幾天
local TYPHOON = {
	per_year = 1.65,        -- 年均個數（侵台 3.3 × 影響本島比例 0.5【假設】）
	doy = { 182, 273 },     -- 7–9 月（一年的第幾天；颱風每一天都落在這段裡，含頭尾）
	days = { 2, 3 },        -- 每個持續天數
	rain_mm = { 120, 350 }, -- 每個的總雨量 mm【假設】
	wind_ms = { 25, 45 },   -- 風速 m/s【假設】
}
local RAIN_MM_PER_HOUR = 8 -- 下雨時的平均強度；一天的雨集中成一個時段【假設】
local HEAVY_MM_PER_HOUR = 12 -- 這以上叫「大雨」
island_weather.STRONG_WIND_MS = 8 -- 這以上叫「風很大」（m/s）；遠處的煙也是這以上就被吹散看不到（§4.2）
local SHELTER_SCAN = 12 -- 頭上幾格內有實心方塊算有遮蔽
local HEAVY_DAY_MM = 80 -- 一天下這麼多算「大雨日」（mm；中央氣象署「大雨」：24 小時累積 80 mm 以上）
island_weather.HEAVY_DAY_MM = HEAVY_DAY_MM -- 通則講牆捱得住幾個大雨天時印這個數
local WALL_CHECK_SEC = 60 -- 多久結算一次露天的泥牆（真實秒）
island_weather.CLIMATE = CLIMATE

local rand = island_clock.rand

-- 月雨量統計本來就含颱風雨；颱風另外產生，所以 7–9 月的「一般降雨」要先扣掉
-- 颱風的期望雨量，不然年雨量會重複計算（實測多 19%）
local TYPHOON_MONTHS = { [7] = true, [8] = true, [9] = true }
local base_scale
do
	local season = 0
	for m in pairs(TYPHOON_MONTHS) do
		season = season + CLIMATE.rain_mm[m]
	end
	local expected = TYPHOON.per_year * (TYPHOON.rain_mm[1] + TYPHOON.rain_mm[2]) / 2
	base_scale = math.max(0, (season - expected) / season)
end

-- 一年有哪幾個颱風（決定性）：{ {start_doy, days, rain_per_day, wind}, ... }
local year_cache = {}
local function typhoons_of(year)
	if year_cache[year] then
		return year_cache[year]
	end
	-- Poisson 反函數取樣
	local u, n, p = rand(year, 9001), 0, math.exp(-TYPHOON.per_year)
	local cdf = p
	while u > cdf and n < 7 do
		n = n + 1
		p = p * TYPHOON.per_year / n
		cdf = cdf + p
	end
	local list = {}
	for i = 1, n do
		local days = TYPHOON.days[1] + math.floor(rand(year * 16 + i, 9003) * (TYPHOON.days[2] - TYPHOON.days[1] + 1))
		local total = TYPHOON.rain_mm[1] + rand(year * 16 + i, 9004) * (TYPHOON.rain_mm[2] - TYPHOON.rain_mm[1])
		-- 起始日要讓最後一天也落在 7–9 月裡（SPEC §3.3），不然 9 月底起的颱風會拖進 10 月
		local last_start = TYPHOON.doy[2] - days + 1
		list[i] = {
			start = TYPHOON.doy[1] + math.floor(rand(year * 16 + i, 9002) * (last_start - TYPHOON.doy[1] + 1)),
			days = days,
			rain = total / days,
			wind = TYPHOON.wind_ms[1] + rand(year * 16 + i, 9005) * (TYPHOON.wind_ms[2] - TYPHOON.wind_ms[1]),
		}
	end
	year_cache[year] = list
	return list
end

-- 某一天的天氣（day＝登島後第幾天，可為任意整數）
local day_cache = {}
function island_weather.day_info(day)
	local c = day_cache[day]
	if c then
		return c
	end
	local m = island_clock.month_of(day)
	local doy = island_clock.doy_of(day)
	local info = { month = m, rain = 0, wind = CLIMATE.wind_ms[m], typhoon = false,
		temp = CLIMATE.temp_c[m], range = CLIMATE.range_c[m], et0 = CLIMATE.et0_mm_day[m],
		wind_from = (CLIMATE.wind_from_deg[m] + (rand(day, 5) * 2 - 1) * WIND_SWING_DEG) % 360 }
	-- 一般降雨：雨日機率＝月雨日/月天數；雨量取指數分布，平均＝月雨量/月雨日
	if rand(day, 1) < CLIMATE.rain_days[m] / island_clock.MONTH_DAYS[m] then
		local mean = CLIMATE.rain_mm[m] / CLIMATE.rain_days[m]
			* (TYPHOON_MONTHS[m] and base_scale or 1)
		info.rain = math.max(0.1, -mean * math.log(1 - rand(day, 2) * 0.9999))
	end
	for _, ty in ipairs(typhoons_of(island_clock.year_of(day))) do
		if doy >= ty.start and doy < ty.start + ty.days then
			info.typhoon = true
			info.rain = math.max(info.rain, ty.rain)
			info.wind = ty.wind
			info.wind_from = rand(day, 6) * 360 -- 颱風的風向看它從哪邊過，哪一邊都有可能
		end
	end
	-- 一天的雨集中成一個時段
	if info.rain > 0 then
		info.dur = math.min(24, math.max(0.5, info.rain / RAIN_MM_PER_HOUR))
		info.start = rand(day, 3) * (24 - info.dur)
		info.rate = info.rain / info.dur -- mm/小時
	end
	day_cache[day] = info
	return info
end

-- 自動測試用的覆寫：{ rate=mm/h, temp=°C, wind=m/s, dry_days=連續幾天沒雨, wind_from=度, dry_h=上一場雨停了幾小時, moist=乾濕 0..1 }
-- （nil＝照天氣產生器）
island_weather.force = nil

-- 某個時刻（世界時鐘的模擬秒；不給＝現在）是第幾天、幾點。
-- 天氣是時刻的函數，所以「那時候有沒有下雨、吹什麼風」事後也算得出來——
-- 延燒落後世界時鐘時，照火燒到那一格的時刻算，不照伺服器算到它的時刻（SPEC §3.5.4）
local function day_hour(t)
	t = t or island_clock.now()
	return math.floor(t / 86400), (t % 86400) / 3600
end

-- 降雨強度（mm/小時；0＝沒下雨）
function island_weather.rain_rate(t)
	if island_weather.force and island_weather.force.rate then
		return island_weather.force.rate
	end
	local day, h = day_hour(t)
	local info = island_weather.day_info(day)
	if info.rain > 0 and h >= info.start and h < info.start + info.dur then
		return info.rate
	end
	return 0
end

-- 現在的氣溫：月均溫 ± 日較差/2，下午兩點最高
function island_weather.temp()
	if island_weather.force and island_weather.force.temp then
		return island_weather.force.temp
	end
	local info = island_weather.day_info(island_clock.day())
	return info.temp + info.range / 2 * math.cos((island_clock.hour() - 14) / 24 * 2 * math.pi)
end

function island_weather.wind(t)
	if island_weather.force and island_weather.force.wind then
		return island_weather.force.wind
	end
	return island_weather.day_info((day_hour(t))).wind
end

-- 風往哪邊吹：回傳水平單位向量 (x, z)（x＝東、z＝北）與「從哪個方位吹來」的度數
function island_weather.wind_dir(t)
	local from = island_weather.force and island_weather.force.wind_from
		or island_weather.day_info((day_hour(t))).wind_from
	local r = math.rad(from)
	return -math.sin(r), -math.cos(r), from
end

-- 上一場雨停了幾小時（正在下＝0；很久沒下＝DRY_LOOKBACK_DAYS 天）
function island_weather.hours_since_rain(t)
	local f = island_weather.force
	if f and f.dry_h then
		return f.dry_h
	end
	if island_weather.rain_rate(t) > 0 then
		return 0
	end
	local day, h = day_hour(t)
	for back = 0, DRY_LOOKBACK_DAYS do
		local info = island_weather.day_info(day - back)
		if info.rain >= WET_RAIN_MM then
			local since = back * 24 + h - (info.start + info.dur)
			if since >= 0 then
				return since
			end
		end
	end
	return DRY_LOOKBACK_DAYS * 24
end

-- 某一天的乾濕（MOIST_MIN–1）：最近 30 天的雨 ÷ 最近 30 天的蒸發散量。
-- 草長得快不快（island_animals/grass.lua）、草枯黃了幾成、活的枝葉燒不燒得起來（island_fire）用同一個數
local moist_cache = {}
function island_weather.moist(day)
	if island_weather.force and island_weather.force.moist then
		return island_weather.force.moist
	end
	local m = moist_cache[day]
	if m then
		return m
	end
	local rain, et = 0, 0
	for d = day - MOIST_DAYS + 1, day do
		local info = island_weather.day_info(d)
		rain = rain + info.rain
		et = et + info.et0
	end
	m = math.max(MOIST_MIN, math.min(1, rain / et))
	moist_cache[day] = m
	return m
end

-- 已經連續幾天沒下雨（今天有雨＝0）
function island_weather.dry_days()
	if island_weather.force and island_weather.force.dry_days then
		return island_weather.force.dry_days
	end
	local d = island_clock.day()
	for back = 0, DRY_LOOKBACK_DAYS do
		if island_weather.day_info(d - back).rain >= WET_RAIN_MM then
			return back
		end
	end
	return DRY_LOOKBACK_DAYS
end

-- 頭上有沒有東西遮著（樹葉不算：久雨照樣淋透；柱子、籬笆、架子這類有縫的構件也不算，
-- 資料上是 rain_open 群組，SPEC §4.5「構件總表」的「遮雨」欄）
-- 頭上那一柱可能跨到上面一個區塊，而上面那一塊不一定在記憶體裡（人在下面一層、火在沒人的地方）：
-- 讀不到就先讀回來，不然有頂的火、燈、泥牆會被當成露天的，被雨澆熄、沖垮。
-- 還沒生成過的（讀回來還是沒有）：天然的地形上面不會憑空有頂，當成沒有遮
function island_weather.sheltered(pos)
	local p = vector.round(pos)
	for dy = 1, SHELTER_SCAN do
		local node = island_core.node_at({ x = p.x, y = p.y + dy, z = p.z })
		local def = node and core.registered_nodes[node.name]
		if def and def.walkable and (def.groups.leaves or 0) == 0 and (def.groups.rain_open or 0) == 0 then
			return true
		end
	end
	return false
end

-- 身邊四面有幾分之幾沒被擋住（1＝四面透風、0＝四面都有牆）。SPEC §3.3 擋風
local WALL_SCAN = 2 -- 牆在幾格內才算擋得到（格）
local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
function island_weather.open_sides(pos)
	local p = vector.round(pos)
	local open = 4
	for _, d in ipairs(SIDES) do
		local blocked = false
		for k = 1, WALL_SCAN do
			for dy = 0, 1 do -- 腳邊那一格或頭那一格，有一格實心就算
				local def = core.registered_nodes[core.get_node(
					{ x = p.x + d[1] * k, y = p.y + dy, z = p.z + d[2] * k }).name]
				blocked = blocked or (def and def.walkable and (def.groups.leaves or 0) == 0
					and (def.groups.porous or 0) == 0)
			end
		end
		if blocked then
			open = open - 1
		end
	end
	return open / 4
end

-- 給身體模型的環境（island_body.tick 的 env）
function island_weather.env_at(pos)
	local rate = island_weather.rain_rate()
	local sheltered = island_weather.sheltered(pos)
	return {
		temp = island_weather.temp(),
		rain = (rate > 0 and not sheltered) and rate or 0,
		wind = island_weather.wind() * island_weather.open_sides(pos),
		sheltered = sheltered,
		fire = core.find_node_near(pos, 3, { "group:fire" }) ~= nil,
	}
end

-- 感知快照的「天氣」欄：只有看得到、感覺得到的現象，沒有標籤與預報（SPEC §3.3）
function island_weather.describe(pos)
	local out = {}
	local rate = island_weather.rain_rate()
	if rate > 0 then
		out[#out + 1] = (rate >= HEAVY_MM_PER_HOUR and "下著大雨" or "下著雨")
			.. (island_weather.sheltered(pos) and "，頭上有東西遮著" or "，雨直接淋在身上")
	else
		out[#out + 1] = "沒有下雨"
		if island_weather.dry_days() >= 10 then
			out[#out + 1] = "已經很多天沒下過雨了"
		end
	end
	local w = island_weather.wind()
	if w >= 17 then
		out[#out + 1] = "狂風大作，人都站不穩"
	elseif w >= island_weather.STRONG_WIND_MS then
		out[#out + 1] = "風很大"
	end
	return out
end

-- ------------------------------------------------------------------
-- 火：露天的火（營火、灶裡的火）被雨澆熄（SPEC §3.5.1）。有頂遮著的火不受影響。
-- 哪些方塊是火看 fire 群組，不看名字
-- ------------------------------------------------------------------
-- 哪裡有火查登記表（island_core.fires）。沒人在附近的火所在的區塊不一定載著，
-- 先把那一柱讀進來再看有沒有遮蔽：遠處的人看得到那堆火（§4.2），它不能因為沒人在旁邊就淋不熄
local function douse_fires()
	for _, rec in ipairs(island_core.fires.list()) do
		local pos = vector.new(rec.x, rec.y, rec.z)
		core.load_area(pos, vector.offset(pos, 0, SHELTER_SCAN, 0))
		local name = core.get_node(pos).name
		-- _rain_proof＝火包在裡面的（窯，SPEC §4.5）：雨澆不到
		if island_core.fires.is_fire(name) and not core.registered_nodes[name]._rain_proof
			and not island_weather.sheltered(pos) then
			island_nodes.fire_out(pos, true) -- 沒燒完的柴留在原地；灶本身還在
			island_core.event("fire_doused", { x = pos.x, y = pos.y, z = pos.z })
		end
	end
end

-- ------------------------------------------------------------------
-- 牆：露天的泥牆被大雨沖壞（SPEC §4.5 牆的耐雨）。
-- 跟田一樣是「經過的每一天」的函數：天氣可重算，所以有人在旁邊（區塊醒著）時才結算，
-- 一口氣補算上次結算到今天之間過完的每一天。有沒有遮蔽以結算當下為準（近似）。
-- ------------------------------------------------------------------
-- 第 from 天到第 to 天之前（不含 to）有幾個大雨日
function island_weather.heavy_days(from, to)
	local n = 0
	for d = from, to - 1 do
		if island_weather.day_info(d).rain >= HEAVY_DAY_MM then
			n = n + 1
		end
	end
	return n
end

-- 這面牆已經捱了幾個大雨日（快照用：看得出被雨沖過）
function island_weather.wall_hits(pos)
	return core.get_meta(pos):get_int("rain_hits")
end

-- 結算一面牆；被沖垮了回傳 true
function island_weather.settle_wall(pos)
	local def = core.registered_nodes[core.get_node(pos).name]
	if not (def and def._rain_days) then
		return false
	end
	local meta = core.get_meta(pos)
	local today = island_clock.day()
	local since = tonumber(meta:get_string("rain_since"))
	meta:set_string("rain_since", tostring(today))
	if not since or today <= since then
		return false -- 剛砌好，或今天已經算過
	end
	local n = island_weather.heavy_days(since, today)
	if n == 0 or island_weather.sheltered(pos) then
		return false
	end
	local hits = meta:get_int("rain_hits") + n
	if hits < def._rain_days then
		meta:set_int("rain_hits", hits)
		return false
	end
	core.remove_node(pos)
	-- 沖垮落在牆腳的，跟拆下來得回的是同一份（SPEC §4.5「拆除得回」）：泥牆只有土，土不會被沖不見
	for _, g in ipairs(def._salvage or {}) do
		core.add_item(pos, g[1] .. " " .. g[2])
	end
	island_core.event("wall_washed", { x = pos.x, y = pos.y, z = pos.z, kind = def.description })
	return true
end

local soft_walls = {} -- 先收集名字再改定義：邊走訪註冊表邊改它不保險
for name, def in pairs(core.registered_nodes) do
	if def.groups and (def.groups.rain_soft or 0) > 0 then
		soft_walls[#soft_walls + 1] = name
	end
end
for _, name in ipairs(soft_walls) do
	core.override_item(name, {
		on_construct = function(pos) -- 從砌好那天起算
			core.get_meta(pos):set_string("rain_since", tostring(island_clock.day()))
		end,
	})
end
core.register_abm({
	label = "island_weather:rain_on_walls",
	nodenames = { "group:rain_soft" },
	interval = WALL_CHECK_SEC,
	chance = 1,
	action = function(pos)
		island_weather.settle_wall(pos)
	end,
})

-- ------------------------------------------------------------------
-- 畫面：觀察者看得到雨（只是畫面；世界後果不靠這個）
-- ------------------------------------------------------------------
local function rain_visual(rate)
	for _, player in ipairs(core.get_connected_players()) do
		local p = player:get_pos()
		core.add_particlespawner({
			amount = math.floor(math.min(900, 120 + rate * 40)),
			time = 2,
			minpos = vector.offset(p, -14, 8, -14),
			maxpos = vector.offset(p, 14, 14, 14),
			minvel = { x = 0, y = -20, z = 0 }, maxvel = { x = 0, y = -16, z = 0 },
			minexptime = 0.8, maxexptime = 1.2,
			minsize = 1.2, maxsize = 1.8,
			collisiondetection = true, collision_removal = true,
			vertical = true,
			texture = "island_rain.png",
			playername = player:get_player_name(),
		})
	end
end

local sky_wet = false
local function set_sky(wet)
	if wet == sky_wet then
		return
	end
	sky_wet = wet
	for _, player in ipairs(core.get_connected_players()) do
		player:set_clouds(wet and { density = 0.85, color = "#9aa0a8e8", thickness = 28 }
			or { density = 0.4, color = "#fff0f0e5", thickness = 16 })
	end
end

local t_fx, t_fire, last_day = 0, 0, nil
core.register_globalstep(function(dtime)
	t_fx = t_fx + dtime
	t_fire = t_fire + dtime
	local rate = island_weather.rain_rate()
	if t_fx >= 2 then
		t_fx = 0
		set_sky(rate > 0)
		if rate > 0 then
			rain_visual(rate)
		end
	end
	if t_fire >= 3 then
		t_fire = 0
		if rate >= 1 then
			douse_fires()
		end
		local d = island_clock.day()
		if d ~= last_day then
			last_day = d
			local info = island_weather.day_info(d)
			island_core.event("weather", { rain_mm = math.floor(info.rain * 10) / 10,
				wind = math.floor(info.wind * 10) / 10, typhoon = info.typhoon or nil })
		end
	end
end)

core.register_chatcommand("weather", {
	description = "今天的天氣（只給觀察者看；角色只有感覺，沒有數字）",
	func = function()
		local d = island_clock.day()
		local info = island_weather.day_info(d)
		local m, dom = island_clock.month_of(d)
		return true, ("登島第 %d 天（%d 月 %d 日）　今天雨量 %.1f mm%s　現在%s　氣溫 %.1f°C　風 %.1f m/s　已 %d 天沒雨")
			:format(d, m, dom, info.rain, info.typhoon and "（颱風）" or "",
				island_weather.rain_rate() > 0 and "正在下雨" or "沒下雨",
				island_weather.temp(), island_weather.wind(), island_weather.dry_days())
	end,
})
