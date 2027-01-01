-- 人的徒步速度（SPEC §3.1「走路與跑的速度」；數字的出處與可信度在附錄 H）。
-- 純計算：輸入坡度、地表、有沒有路、負重、亮度、水深、年齡、體力，輸出公尺／模擬秒。
-- 世界裡所有「人走多快、跑多快、游多快」都問這裡，別的地方不另外寫速度。
-- 動物的速度不在這裡（物種表 island_animals.SPECIES）。

island_pace = {}

-- 可調的數字全部在這張表（單位寫在每一行）。【假設】＝查無文獻；【推導】＝由文獻的式子算出來的
local C = {
	-- Tobler 徒步函式（Tobler 1993）：W = max × exp(−k × |坡度 + shift|)，坡度＝升高／水平距離
	tobler_max_kmh = 6,   -- 最快（約 5% 下坡時）（km/h）
	tobler_k = 3.5,       -- 坡度每多 1，速度掉 e^3.5 倍
	tobler_shift = 0.05,  -- 最快的坡度是 −0.05（微下坡）
	off_path = 0.6,       -- 沒有路的地方乘這個（Tobler 1993 原文：off-path travel multiply by 3/5；基準是步道）
	slope_span_m = 10,    -- 坡度看多長一段路的平均（公尺）【假設：地形一格一公尺、高度是整數，
	--                       一格一格看全是「平地」和「一公尺的台階」；Tobler 的資料是地圖尺度的坡度】
	slope_max = 1.5,      -- 坡度算到多陡為止（再陡的一步也當這麼陡，免得速度變成零）【假設】

	-- 地表：能量係數 η（Soule & Goldman 1972）。同樣的出力下速度 ∝ 1/√η【推導：Pandolf 式平地項】；
	-- 沒有路的基準（off_path）當作 η_ref 這種地【假設】
	eta_ref = 1.2,        -- light brush：一般草地、疏灌叢

	-- 涉水（站在水裡走）：速度係數隨水深直線下降；浮起來之後（island_move：腳在水面下 1 m 還踩不到底）是游。
	-- 【假設】涉水的自選速度查無；Halsey et al. 2014 只量到「水深及膝到大腿、約 0.35 m/s 以下時耗氧跟陸上差不多」
	wade_knee_m = 0.5,    -- 水深到膝（公尺）
	wade_knee = 0.6,      -- 水深到膝時剩幾成【假設】
	wade_waist_m = 1.0,   -- 水深到腰（公尺）
	wade_waist = 0.35,    -- 水深到腰時剩幾成【假設】
	swim_mps = 0.5,       -- 游（穿著衣服、沒練過的人）（公尺／秒）【假設，這次沒查到文獻】

	-- 負重（Pandolf, Givoni & Goldman 1977）：同樣的出力下背得越重走得越慢【推導】
	pandolf_ref_mps = 1.4, -- 用哪個不背東西的速度當「同樣的出力」（公尺／秒；Tobler 平地有路）

	-- 夜間（美軍 FM 21-18 的行軍計畫速率：越野白天 2.4 km/h、夜間 1.6 km/h，比值 0.67；是準則不是量測）。
	-- 亮度 0＝全黑、1＝白天露天；中間直線內插【假設】
	dark = 0.67,          -- 全黑時剩幾成

	-- 年齡：{ 歲, 相對壯年剩幾成 }，中間直線內插，兩頭沿用最近的一列。
	-- 大人＝Bohannon & Andrews 2011 各年齡層的舒適步速（男女平均）÷ 30–59 歲；
	-- 小孩＝Voss et al. 2020 各年齡層的自選步速 ÷ 22–30 歲。5 歲以下查無，沿用 5–6 歲的值
	age = { { 5.5, 0.82 }, { 7.5, 0.88 }, { 9.5, 0.92 }, { 12, 0.99 }, { 14, 1.0 },
		{ 55, 1.0 }, { 65, 0.93 }, { 75, 0.86 }, { 85, 0.69 } },

	-- 跑（追獵物）：critical speed 模型——跑得比「臨界速度」快，就在吃一筆固定的「可以多跑的距離」D′，
	-- 吃完只剩臨界速度。跟動物的力竭規則同一個形狀（衝刺體力用完只剩小跑、沒在跑的時候慢慢回）。
	-- 文獻只有有在練的人：休閒馬拉松跑者臨界速度 3.69 m/s、D′ 136 m（Smyth & Muniz-Pumares 2020）
	run_mps = 4.5,        -- 平地有路全力追（公尺／秒）【假設：活躍大學生 4 秒衝刺的峰值男 5.7、女 4.6，取低】
	run_spent_mps = 3.0,  -- 臨界速度：力氣用完後的小跑（公尺／秒，平地有路）【假設：沒練過的人查無，取比跑者低】
	run_dprime_m = 136,   -- D′（公尺）
	run_back_s = 900,     -- 完全沒力之後，不跑多久回滿（秒）【假設】

	min_mps = 0.03,       -- 再慢也有這個速度（公尺／秒）：擋住除以零，不是生理數字
}
C.run_wind_s = C.run_dprime_m / (C.run_mps - C.run_spent_mps) -- 全力追得了多久（秒）
C.run_wind_back = C.run_wind_s / C.run_back_s                  -- 沒在跑的時候，每秒回多少秒的力氣
island_pace.CFG = C

-- 地表種類：節點定義裡寫 `_terrain = "sand"`（資料屬性，不比節點名字）。沒寫的實心節點＝firm。
-- eta＝Soule & Goldman 1972 的地形係數；zh 只給文件與量測工具用，角色看不到
island_pace.TERRAIN = {
	firm = { eta = 1.1, zh = "硬地（土、夯實的地、搭起來的東西）" }, -- dirt road 1.1
	grass = { eta = 1.2, zh = "草地" },            -- light brush 1.2
	grass_dark = { eta = 1.5, zh = "山坡的深草地" }, -- heavy brush 1.5【假設：把山坡林下的深草地當成密灌叢】
	sand = { eta = 2.1, zh = "鬆沙" },             -- sand 2.1（Lejeune 1998 另量到沙上走的能耗是硬地的 2.1–2.7 倍）
	-- 碎石、岩石地的係數查無（Richmond et al. 2015 明寫 rough terrain unknown）。
	-- 【假設】用「不平的地面走路淨代謝多 28%」（Voloshina et al. 2013）代
	gravel = { eta = 1.3, zh = "碎石、溪床" },
	rock = { eta = 1.3, zh = "裸岩坡" },
	field = { eta = 1.5, zh = "翻過的田土" },      -- 【假設，沒查到出處】鬆土，取草地與沙之間
}
island_pace.DEFAULT_TERRAIN = "firm"

-- Tobler：這個坡度走多快（km/h，有路）
function island_pace.tobler_kmh(slope)
	slope = math.max(-C.slope_max, math.min(C.slope_max, slope or 0))
	return C.tobler_max_kmh * math.exp(-C.tobler_k * math.abs(slope + C.tobler_shift))
end

-- 坡度對速度的影響，相對平地（跑的時候也用這個比例【假設】）
local function slope_factor(slope)
	return island_pace.tobler_kmh(slope) / island_pace.tobler_kmh(0)
end

function island_pace.terrain_factor(key)
	local t = island_pace.TERRAIN[key or island_pace.DEFAULT_TERRAIN] or island_pace.TERRAIN[island_pace.DEFAULT_TERRAIN]
	return math.sqrt(C.eta_ref / t.eta)
end

-- 負重比＝身上的東西／體重。Pandolf：M = 1.5W + 2.0(W+L)(L/W)² + η(W+L)(1.5V² + 0.35VG)
-- 平地、同一個 M 解 V：V² = (1.5·V0² − 2(1+r)r²) ÷ (1.5(1+r))；兩邊同除體重，所以只看比例 r
function island_pace.load_factor(r)
	r = math.max(0, r or 0)
	local v0 = C.pandolf_ref_mps
	local v2 = (1.5 * v0 * v0 - 2 * (1 + r) * r * r) / (1.5 * (1 + r))
	return v2 > 0 and math.sqrt(v2) / v0 or 0
end

-- 亮度 0..1（引擎的光級 ÷ 15，人站的那一格）
function island_pace.dark_factor(light)
	light = math.max(0, math.min(1, light or 1))
	return C.dark + (1 - C.dark) * light
end

-- 水深（公尺，水面到腳底）。0＝沒踩水
function island_pace.wade_factor(depth)
	depth = depth or 0
	if depth <= 0 then
		return 1
	elseif depth <= C.wade_knee_m then
		return 1 + (C.wade_knee - 1) * depth / C.wade_knee_m
	end
	local u = math.min(1, (depth - C.wade_knee_m) / (C.wade_waist_m - C.wade_knee_m))
	return C.wade_knee + (C.wade_waist - C.wade_knee) * u
end

function island_pace.age_factor(age)
	if not age then
		return 1
	end
	local pa, pf = C.age[1][1], C.age[1][2]
	for _, row in ipairs(C.age) do
		if age <= row[1] then
			return row[1] == pa and row[2] or pf + (row[2] - pf) * (age - pa) / (row[1] - pa)
		end
		pa, pf = row[1], row[2]
	end
	return pf
end

-- 除了「平地有路的速度」以外的所有折減。inp：
--   slope   坡度（升高／水平距離；下坡是負的）
--   terrain 地表種類（TERRAIN 的 key；節點的 _terrain）
--   path    腳下是不是路（人踩出來的路還沒做，SPEC §14；現在沒有人會傳 true）
--   load    負重比（身上的東西／體重）
--   light   亮度 0..1
--   wade    水深（公尺）
--   age     年齡（歲）
--   stamina 體力係數 0..1（island_body.stamina_factor：睏了變慢）
local function factors(inp)
	return slope_factor(inp.slope)
		* (inp.path and 1 or C.off_path * island_pace.terrain_factor(inp.terrain))
		* island_pace.wade_factor(inp.wade)
		* island_pace.load_factor(inp.load)
		* island_pace.dark_factor(inp.light)
		* island_pace.age_factor(inp.age)
		* (inp.stamina or 1)
end

-- 走路（公尺／秒）
function island_pace.walk(inp)
	return math.max(C.min_mps, island_pace.tobler_kmh(0) / 3.6 * factors(inp))
end

-- 跑（公尺／秒）。inp 同上，另加 spent＝衝刺體力用完了
function island_pace.run(inp)
	return math.max(C.min_mps, (inp.spent and C.run_spent_mps or C.run_mps) * factors(inp))
end

-- 游（公尺／秒）：只看年齡與體力（負重、亮度對游泳的影響沒有文獻，不算）
function island_pace.swim(inp)
	return math.max(C.min_mps, C.swim_mps * island_pace.age_factor(inp.age) * (inp.stamina or 1))
end

-- 走過一小段之後，「這一帶的坡度」變成多少：近 slope_span_m 公尺的平均（指數加權）。
-- slope＝原本的坡度、dy＝這一小段升高幾公尺、run＝這一小段的水平距離（公尺）
function island_pace.slope_after(slope, dy, run)
	if run <= 0 then
		return slope
	end
	local grade = math.max(-C.slope_max, math.min(C.slope_max, dy / run))
	return slope + (grade - slope) * (1 - math.exp(-run / C.slope_span_m))
end
