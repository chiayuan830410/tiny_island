-- 延燒的規則本身（SPEC §3.5.4）：純計算，不碰地圖。
-- 一格燒起來之後，旁邊每一格可燃的東西「會不會被引燃、多久之後燒到」都由這裡算；
-- 地圖上怎麼讀、怎麼改在 init.lua，事件怎麼排在 sim.lua。
-- 所有可調的數字集中在這個檔（FUELS、CFG），單位寫在欄位旁。出處見 SPEC 附錄 B「火的延燒」。

local M = {}

-- ------------------------------------------------------------------
-- 燃料種類。節點資料上寫它是哪一種（_fuel＝整格是燃料；_surface_fuel＝長在這格地面上的那一層），不比名字。
--   zh        快照、回報裡怎麼叫
--   surface   true＝地面上薄薄一層（草）：火燒在地面上方那一格，燒完地面變焦地
--   k_wind    順風火頭的速度＝ros0 + k_wind × 風速（m/s ÷ m/s，無單位）
--   ros0      沒有風時往外燒的速度（m/s）
--   burn_s    一格從著火燒到熄要多久（模擬秒）
--   ignite    旁邊有一格在燒時，這一格被引燃的機率（全乾、枯透的時候）
--   dry_h     雨停之後幾小時才乾到原本那麼好燒（小時；細的快、粗的慢）
--   season    "cured"＝看草枯黃幾成；"live"＝活的枝葉，久旱才燒得起來；nil＝死的乾料，不看季節
--   built     true＝人搭的構件：頭上有頂遮著就不算淋過雨
--   beat      true＝拍得熄（貼地的矮火）
--   after     燒完那一格變成什麼節點（nil＝什麼都不剩）
--   clear     true＝生營火時順手清得掉（貼地的草、矮灌叢；SPEC §3.5.4「火源」）。草地清完變成什麼看節點資料 _cleared
--   drop      燒完留下什麼物品 { 名稱, 個數 }
-- ------------------------------------------------------------------
M.FUELS = {
	-- 草：Cruz 等 2022 的草地火經驗法則「火頭速度≈開闊地風速的兩成」是枯草含水量 5% 上下的極端乾燥條件；
	-- 恆春冬天相對濕度七成多，枯草含水量約 13%，照 Cheney 1998 的含水量係數約剩四成三 → 0.2 × 0.43
	grass = { zh = "草", surface = true, k_wind = 0.086, ros0 = 0.02, burn_s = 15, ignite = 1.0, dry_h = 24,
		season = "cured", beat = true, clear = true },
	-- 田裡黃熟、枯死的作物：跟枯草同一套，本來就是乾的所以不看季節
	crop = { zh = "田裡的作物", k_wind = 0.086, ros0 = 0.02, burn_s = 15, ignite = 1.0, dry_h = 24, beat = true },
	-- 灌叢、竹、樹葉是活的：森林與灌叢的經驗法則是風速的一成（Cruz & Alexander 2019），同樣打四成三
	shrub = { zh = "灌叢", k_wind = 0.043, ros0 = 0.01, burn_s = 90, ignite = 0.5, dry_h = 24, season = "live",
		clear = true },
	bamboo = { zh = "竹子", k_wind = 0.043, ros0 = 0.01, burn_s = 180, ignite = 0.3, dry_h = 48, season = "live" },
	leaves = { zh = "樹葉", k_wind = 0.043, ros0 = 0.01, burn_s = 40, ignite = 0.08, dry_h = 24, season = "live" },
	-- 人搭的東西（死的乾料）
	thatch = { zh = "茅草頂", k_wind = 0.02, ros0 = 0.02, burn_s = 300, ignite = 1.0, dry_h = 24, built = true },
	bamboo_build = { zh = "竹搭的構件", k_wind = 0.01, ros0 = 0.005, burn_s = 900, ignite = 0.5, dry_h = 72,
		built = true },
	post = { zh = "木柱", k_wind = 0.005, ros0 = 0.002, burn_s = 2700, ignite = 0.2, dry_h = 168, built = true,
		drop = { "island_items:charred_wood", 1 } },
	-- 開局的貨箱：Ken 2027-01-01 定「先不燒」，方塊上暫時不寫 _fuel；等實局看過火的行為再開，數字留在這裡
	crate = { zh = "貨箱", k_wind = 0.005, ros0 = 0.002, burn_s = 2700, ignite = 0.2, dry_h = 168, built = true },
	-- 2027-01-01 整合時補：同一天新增的構件與家具照材質歸類。木板做的比照貨箱（本來就是木箱）、
	-- 草蓆和布比照茅草頂【假設：都沒有各自的數字】
	plank = { zh = "木板做的東西", k_wind = 0.005, ros0 = 0.002, burn_s = 2700, ignite = 0.2, dry_h = 168, built = true },
	woven = { zh = "草蓆和布", k_wind = 0.02, ros0 = 0.02, burn_s = 300, ignite = 1.0, dry_h = 24, built = true },
}

M.CFG = {
	-- 效能與失控的上限（SPEC §3.5.4「上限」）
	ros_max = 2.0,          -- 火頭速度的上限（m/s；約 7 km/h）
	events_per_step = 300,  -- 伺服器一步最多處理幾件（一格著火、一格燒完各算一件）
	ms_per_step = 6,        -- 伺服器一步最多花多少毫秒在延燒上
	-- 形狀與坡度
	lb_max = 8,             -- 火場長寬比的上限
	slope_per_deg = 0.069,  -- 上坡每一度火快多少（exp 的係數＝每 10° 加倍，McArthur 的經驗法則）
	slope_max_deg = 20,     -- 上坡加速只算到 20°，更陡照 20° 算【假設：經驗法則的適用範圍沒查到原文】
	-- 下坡：每 10° 的倍數 k＝2^(θ/10)，火速×k/(2k−1)——越陡越慢，但不會慢過平地的一半（CSIRO）
	-- 乾濕
	wet_power = 2,          -- 雨後還沒乾透時，好燒的程度＝（乾了幾成）的幾次方【假設】
	live_dry = 0.6,         -- 活的枝葉：乾濕指數高於這個就燒不起來【假設】
	live_full = 0.2,        -- 低於這個就跟乾料一樣好燒【假設】
	load_full = 0.3,        -- 草量剩容量的幾成以上算「夠密、火接得下去」；更少照比例打折【假設】
	-- 風把火焰壓向下風：風速到這個數，下風那一邊隔一格也引得燃（m/s）【假設】
	lean_wind_ms = 5,
	lean_cos = 0.7,         -- 「下風那一邊」＝跟風向夾角的 cos 大於這個
	-- 拍得熄的火：火線強度約 390 kW/m 以下（火焰長約 1.2 m，手工具的上限，NWCG）。
	-- 換成燒過來的速度：強度＝熱值 18,000 kJ/kg × 草量 0.34 kg/m² × 速度（Byram）→ 約 0.063 m/s
	beat_ros_max = 0.063,
	-- 燒很久的東西（柱子、竹牆、營火、灶）每隔多久再試著引燃旁邊一次（模擬秒）
	respark_s = 600,
	-- 一格最久燒多久才傳到下一格（模擬秒）：慢慢往回燒的火線，火焰留在這一格直到下一格著火
	smoulder_max_s = 300,
}

-- 草枯黃幾成時火跑多快（Cheney, Gould & Catchpole 1998 的 curing 係數；C＝枯黃百分比）
function M.cure_factor(cured_pct)
	return math.min(1, 1.12 / (1 + 59.2 * math.exp(-0.124 * (cured_pct - 50))))
end

-- 這一格現在有多好燒（0＝燒不起來、1＝全乾）。
-- w＝{ raining＝正下著雨而且淋得到, since_rain_h＝雨停了幾小時, sheltered＝頭上有頂,
--      moist＝最近一個月的乾濕 0.1–1（island_weather.moist）, load＝草量剩容量的幾成（只有草看） }
function M.dryness(F, w)
	local C = M.CFG
	local d = 1
	if not (F.built and w.sheltered) then
		if w.raining then
			return 0
		end
		d = math.min(1, (w.since_rain_h or 1e9) / F.dry_h) ^ C.wet_power
	end
	if F.season == "cured" then
		d = d * M.cure_factor(100 * (1 - (w.moist or 0)))
	elseif F.season == "live" then
		d = d * math.max(0, math.min(1, (C.live_dry - (w.moist or 0)) / (C.live_dry - C.live_full)))
	end
	if F.surface and w.load then
		d = d * math.min(1, w.load / C.load_full)
	end
	return d
end

-- 平地上順風火頭的速度（m/s）
function M.head_ros(F, wind, dryness)
	return math.min(M.CFG.ros_max, (F.ros0 + F.k_wind * wind) * dryness)
end

-- 火場的長寬比（1.1 × U^0.464，U＝km/h【假設：記得是 Alexander 1985 的草地式，沒查到原文】）
local function length_to_breadth(wind)
	local kmh = wind * 3.6
	return kmh >= 1 and math.min(M.CFG.lb_max, math.max(1, 1.1 * kmh ^ 0.464)) or 1
end

-- 從燒著的一格到旁邊 (dx,dy,dz) 那一格：被引燃的機率、多久之後燒到（模擬秒）、火燒過去的速度（m/s）。
-- F＝那一格的燃料；wx,wz＝風往哪邊吹（單位向量）；wind＝風速 m/s；dryness＝那一格有多好燒
function M.link(F, dx, dy, dz, wx, wz, wind, dryness)
	local C = M.CFG
	local p = F.ignite * dryness
	if p <= 0 then
		return 0
	end
	local h = math.sqrt(dx * dx + dz * dz)
	-- 橢圓火形的三個速度：順風的火頭、逆風的火尾＝火頭 ×(1−e)/(1+e)、兩側的側翼＝(火頭＋火尾)÷(2×長寬比)。
	-- 中間的方向照跟風向夾角的 cos² 在側翼與火頭（或火尾）之間內插【內插的形狀是假設】
	local head = M.head_ros(F, wind, dryness)
	local lb = length_to_breadth(wind)
	local e = math.sqrt(1 - 1 / (lb * lb))
	local back = head * (1 - e) / (1 + e)
	local flank = (head + back) / (2 * lb)
	local cos = h > 0 and (dx * wx + dz * wz) / h or 0
	local ros = flank + ((cos >= 0 and head or back) - flank) * cos * cos
	-- 哪個方向都不會比沒有風時更慢
	ros = math.max(ros, F.ros0 * dryness)
	-- 坡度：上坡快、下坡慢
	local deg = math.deg(math.atan2(dy, h))
	if deg >= 0 then
		ros = ros * math.exp(C.slope_per_deg * math.min(C.slope_max_deg, deg))
	else
		local k = 2 ^ (-deg / 10)
		ros = ros * k / (2 * k - 1)
	end
	ros = math.min(C.ros_max, ros)
	return math.min(1, p), math.sqrt(h * h + dy * dy) / ros, ros
end

-- 旁邊哪些格引得燃：水平一格、上下兩格（火往上竄、餘燼往下滾）。
-- far＝風大時下風那一邊多出來的一圈（隔一格）
M.NEAR, M.FAR = {}, {}
for dx = -2, 2 do
	for dz = -2, 2 do
		for dy = -2, 2 do
			local ring = math.max(math.abs(dx), math.abs(dz))
			if ring == 2 and math.abs(dy) <= 1 then
				M.FAR[#M.FAR + 1] = { dx, dy, dz }
			elseif ring <= 1 and not (dx == 0 and dy == 0 and dz == 0) then
				M.NEAR[#M.NEAR + 1] = { dx, dy, dz }
			end
		end
	end
end

return M
