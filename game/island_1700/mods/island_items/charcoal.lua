-- 燒炭（SPEC §3.5.3「燒炭」）：挖坑 → 堆木頭、點火、蓋土 → 悶燒 → 扒開取炭。
-- 數字全部集中在這裡（單位寫在名字上），出處寫在 SPEC 同一節。
-- 悶燒的坑不用計時器、也不用登記表：點火的時刻記在坑上（世界時鐘），誰來看、誰來開，
-- 都拿「現在」去算燒了多久、其間有沒有碰上大雨日。沒人在附近的區塊因此照樣在「燒」，讀檔也接得上。

local C = {}
island_items.CHARCOAL = C

C.item = "island_items:charcoal"
C.pit = "island_nodes:charcoal_pit"          -- 挖好的空坑
C.pit_lit = "island_nodes:charcoal_pit_lit"  -- 蓋著土在悶燒的坑
C.cover = "island_items:dirt_pile"           -- 蓋坑的土：就是挖坑挖出來的那一擔，開坑時拿回來
C.JIN_KG = 0.6           -- 一斤幾公斤（臺斤）；木炭一個＝一斤
C.burn_h = 48            -- 蓋上土之後到可以開坑（模擬小時）：FAO 41 Ch.5 小坑「two days or less」
C.load_min = 120         -- 堆木頭、點火、蓋土（模擬分鐘）【推算：FAO 41 Ch.5 蓋沙 1 人日/26 m³，裝窯照比例取約 2 小時】
C.open_min = 36          -- 扒開土、把炭取出來（模擬分鐘）【推算：FAO 41 Ch.5 蓋沙 1＋出炭 1 人日/26 m³ → 約 37 分鐘/m³】
C.spread = 0.1           -- 出炭量的上下浮動（比例，±10%）【假設】
C.reach_m = 2            -- 炭坑在身邊這麼近才算「在炭坑旁邊」（公尺）
C.fire_reach_m = 3       -- 沒有火石時，身邊這麼近有燒著的火也點得著（公尺）
C.heat_per_kg = 2        -- 同樣重的木炭燒出的熱是風乾木頭的幾倍：FAO 41 Ch.10（約 30 對 15 MJ/kg）
C.fire_jin = 3           -- 生一堆火用幾斤木炭：一根枝柴 2 公斤，拿差不多同樣重的一把炭（3 斤＝1.8 公斤）

-- 一坑裝什麼（坑約一立方公尺；一種木頭一條做法，同名「燒炭」）。
-- n＝裝幾個；yield＝出炭重量÷木頭重量
C.LOADS = {
	-- 18 根原木＝360 公斤：Horne 1982「1–1.5 m³ 的坑出炭 60 kg」，照 FAO「6:1 較常見」反推
	{ id = "log", item = "island_items:log", n = 18, yield = 1 / 6 },
	-- 刺竹中空，同一個坑裝得下的重量少：外徑 10、壁厚 1.5 cm 的竹竿堆一立方公尺約 80 根【推算】；
	-- 出炭 18.5%（剛果的土堆窯燒竹實測 18.48%；People in Need 竹炭報告轉引）
	{ id = "bamboo", item = "island_items:bamboo_pole", n = 80, yield = 0.185 },
	-- 枝柴細、堆起來空隙多：一坑約 120 公斤【假設】；細枝碎成粉、坑底的細枝常燒不透（FAO 41 Ch.5、
	-- 徐貴榮〈燒火炭〉的「炭頭」），出炭取 10%【假設：文獻只有「比較差」，沒有數字】
	{ id = "branches", item = "island_items:branches", n = 60, yield = 0.10 },
}

-- 這一坑照常燒完，出炭的期望值（斤）
function C.expected_jin(load)
	return island_items.kg(load.item) * load.n * load.yield / C.JIN_KG
end

-- 固定種子的浮動（-1～1）：Park–Miller，同一坑同一次點火每次算都一樣
function C.jitter(seed)
	local m = 2147483647
	local s = math.floor(math.abs(seed)) % (m - 1) + 1
	for _ = 1, 3 do
		s = (s * 16807) % m
	end
	return s / m * 2 - 1
end

-- 出多少斤炭：期望值 × 浮動 × 燒成了幾成（progress：0～1）
function C.yield_jin(load, seed, progress)
	local kg = C.expected_jin(load) * C.JIN_KG * (1 + C.spread * C.jitter(seed)) * math.max(0, math.min(1, progress))
	return math.floor(kg / C.JIN_KG + 1e-9)
end

-- 一個點火的時刻與位置 → 種子
function C.seed_of(pos, start_s)
	return pos.x * 73856093 % 1000003 + pos.z * 19349663 % 1000003 + pos.y * 83492791 % 1000003 + math.floor(start_s)
end

function C.load_by_id(id)
	for _, l in ipairs(C.LOADS) do
		if l.id == id then
			return l
		end
	end
end

-- 悶燒的坑現在怎樣了（誰看、誰開都用這一份）：
--   progress  燒成了幾成（0～1）；burned＝已經燒滿時數；washed＝中途碰上大雨日、頭上沒遮，蓋的土被沖開
-- 大雨日的判斷跟泥牆同一套（island_weather.heavy_days，當天 ≥ 80 mm）；有沒有遮以現在為準（近似，跟牆一樣）
function C.state(pos)
	local meta = core.get_meta(pos)
	local start = meta:get_float("start_s")
	local burn_s = C.burn_h * 3600
	local now = island_clock.now()
	local until_s = math.min(now, start + burn_s)
	local washed_at
	if island_weather and not island_weather.sheltered(pos) then
		for d = math.floor(start / 86400), math.floor(until_s / 86400) do
			if d * 86400 <= until_s and island_weather.heavy_days(d, d + 1) > 0 then
				washed_at = math.max(start, d * 86400)
				break
			end
		end
	end
	local t = washed_at or until_s
	return {
		progress = math.max(0, math.min(1, (t - start) / burn_s)),
		burned = not washed_at and now >= start + burn_s,
		washed = washed_at ~= nil,
		load = C.load_by_id(meta:get_string("load")),
		seed = meta:get_int("seed"),
	}
end

-- 快照的一句：「一個蓋著土的炭坑（…，冒著煙）」
function C.describe(pos)
	local name = core.get_node(pos).name
	if name == C.pit then
		return "一個挖好的炭坑"
	end
	local s = C.state(pos)
	if s.washed then
		return "一個炭坑", "蓋的土被雨沖開了"
	end
	-- 悶燒時坑口冒煙；燒透了煙就停了（FAO 1987：煙由白轉藍、轉清）
	return "一個蓋著土的炭坑", s.burned and "不冒煙了" or "冒著煙"
end

-- 燃料：生一堆火用 fire_jin 斤；燒得久是因為同樣重的炭熱量是柴的兩倍。燒成灰，不剩殘柴。
-- 排在柴表最後：沒指名用哪一種柴時不會先拿炭
island_items.FUEL[#island_items.FUEL + 1] = {
	name = C.item, per_fire = C.fire_jin, unit = "斤", ash = true,
	frac = C.fire_jin * C.JIN_KG * C.heat_per_kg / island_items.kg(island_nodes.FIRE.whole_item),
}

-- 做法：同名「燒炭」，一種木頭一條。product/count 是照常燒完大約得到的炭（通則要印），
-- 但做完那一刻不會拿到炭——坑要悶燒 burn_h 小時，之後 dig 炭坑才取得出來（island_actors）
for _, load in ipairs(C.LOADS) do
	island_items.RECIPES[#island_items.RECIPES + 1] = {
		id = "charcoal_" .. load.id,
		zh = "燒炭",
		also = { "燒木炭", "悶炭", "裝炭坑" },
		product = C.item, count = math.floor(C.expected_jin(load) + 0.5),
		ingredients = { [load.item] = load.n, [C.cover] = 1 },
		mins = C.load_min,
		pit = load.id,   -- 在挖好的炭坑旁邊做；材料放在腳邊地上也算
		kindle = true,   -- 要點得著：取火表的任何一種法子（island_items.can_kindle）
		known = true,
	}
end

core.register_craftitem(C.item, {
	description = "木炭（一斤）",
	inventory_image = "island_item_branches.png^[colorize:#151515:220",
	stack_max = 200,
})
island_items.KG[C.item] = C.JIN_KG
island_items.USE[C.item] = ("炭坑裡悶燒出來的；能當柴生火（start_fire，對象寫「木炭」），一堆火用 %d 斤，"
	.. "同樣重的炭比柴熱一倍，燒得比一根枝柴久，燒完只剩灰，不剩殘柴"):format(C.fire_jin)
