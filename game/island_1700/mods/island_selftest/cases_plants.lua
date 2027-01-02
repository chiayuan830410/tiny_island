-- 樹種、竹、灌叢（SPEC §3.5.3）：每一種有自己的方塊與樹形；每種樹結自己的果；哪裡長什麼、四個方向一模一樣。

local case, T = island_selftest.case, island_selftest.T

-- 一棵樹幹 4 格高、獨立的樹砍倒掉的原木與枝柴（改成分樹種之前的單一樹形：樹葉 50 格，量到的）
local DROP_LOG, DROP_BRANCHES = 3, 8

-- pos 附近地上各種東西各幾個
local function dropped(pos)
	local n = {}
	for _, o in ipairs(core.get_objects_inside_radius(pos, 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local name, count = island_items.parse_stack(le.itemstring)
			n[name] = (n[name] or 0) + count
			o:remove()
		end
	end
	return n
end

-- 登島後第幾天是 m 月（這個月的頭幾天）
local function day_in_month(m)
	for d = 1, 365 do
		if island_clock.month_of(d) == m then
			return d + 2
		end
	end
end
local function in_months(m, months)
	if months[1] <= months[2] then
		return m >= months[1] and m <= months[2]
	end
	return m >= months[1] or m <= months[2]
end
-- 這棵樹的樹葉現在是不是「有果」的樣子
local function looks_fruiting(base)
	for _, lp in ipairs(island_items.collect_tree(base).leaves) do
		if core.get_item_group(core.get_node(lp).name, "fruit") > 0 then
			return true
		end
	end
	return false
end

case("每種樹：立得起來、快照叫得出名字；結果的季節樹葉是有果的樣子、砍倒果跟著掉；原木枝柴跟分樹種之前一樣", function()
	local g = T.flat(-400, 200, 14)
	core.set_timeofday(0.5)
	local ground = vector.offset(g, 4, -1, 0)
	local base = vector.offset(ground, 0, 1, 0)
	local st = T.actor(g, {})
	for id, sp in pairs(island_items.TREE_SPECIES) do
		-- 兩個月份各試一次：結果的月份、不結果的月份（不結果的樹兩次都沒果）
		local on, off
		for m = 1, 12 do
			if sp.fruit and in_months(m, sp.fruit.months) then
				on = on or m
			else
				off = off or m
			end
		end
		for _, m in ipairs({ on or 4, off or 4 }) do
			local bears = sp.fruit and in_months(m, sp.fruit.months) or false
			T.set_day(day_in_month(m))
			core.set_timeofday(0.5)
			island_nodes.place_tree(ground, id, 4)
			local got_sp, got_id = island_items.tree_species(base)
			T.eq(got_id, id, "樹基那一格認得出是" .. sp.zh)
			T.check(got_sp == sp, "拿到的是這種樹的資料")
			island_actors.refresh_tree(base)
			T.eq(looks_fruiting(base), bears, ("%s %d 月樹葉有沒有果"):format(sp.zh, m))
			T.sleep(0.6)
			local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
			local text = "一棵" .. sp.zh .. (bears and ("，結著" .. island_actors.item_zh(sp.fruit.item):gsub("（.*）", "")) or "")
			T.check(seen:find(text .. "（", 1, true), ("%d 月看到欄寫「%s」：%s"):format(m, text, seen))
			local tree = island_items.collect_tree(base)
			T.eq(#tree.trunk, 4, sp.zh .. "樹幹 4 格")
			T.eq(#tree.leaves, island_nodes.CROWN_LEAVES, sp.zh .. "樹葉格數")
			island_items.fell_tree(tree)
			local d = dropped(base)
			T.eq(d["island_items:log"], DROP_LOG, sp.zh .. "原木")
			T.eq(d["island_items:branches"], DROP_BRANCHES, sp.zh .. "枝柴")
			d["island_items:log"], d["island_items:branches"] = nil, nil
			if bears then
				T.eq(d[sp.fruit.item], sp.fruit.n, sp.zh .. "砍倒，樹上的果跟著掉（跟摘一次一樣多）")
				d[sp.fruit.item] = nil
			end
			T.eq(next(d), nil, sp.zh .. "沒有掉別的東西")
			T.eq(#core.find_nodes_in_area(vector.offset(base, -3, -1, -3), vector.offset(base, 3, 9, 3),
				{ "group:tree", "group:leaves" }), 0, sp.zh .. "砍倒後一格不剩")
		end
	end
	T.set_day(1)
	core.set_timeofday(0.5)
	-- 竹：梢上帶枝葉的那幾格也是竹，整叢算一棵
	for i = 1, 6 do
		core.set_node(vector.offset(ground, 0, i, 0), { name = island_nodes.bamboo_at(i, 6) })
	end
	T.eq(core.get_node(vector.offset(ground, 0, 6, 0)).name, "island_nodes:bamboo_top", "最上面是竹梢")
	T.sleep(0.6)
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("一叢竹子", 1, true), "看到欄寫出竹子：" .. seen)
	local bamboo = island_items.collect_tree(base)
	T.check(bamboo.is_bamboo and #bamboo.trunk == 6, "整叢六格都算進去")
	island_items.fell_tree(bamboo)
	T.eq(dropped(base)["island_items:bamboo_pole"], 6, "六格竹掉六根竹竿")
	-- 灌叢：每一種有自己的方塊，叫不出名字的不進看到欄
	for id, sp in pairs(island_items.BUSH_SPECIES) do
		local p = vector.offset(g, -4, 0, 0)
		core.set_node(p, { name = "island_nodes:" .. island_nodes.BUSHES[id].node })
		local _, got = island_items.bush_species(p)
		T.eq(got, id, "認得出是" .. sp.zh)
		T.sleep(0.6)
		seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
		T.check(seen:find("一叢" .. sp.zh, 1, true), "看到欄寫出「一叢" .. sp.zh .. "」：" .. seen)
		core.set_node(p, { name = "island_nodes:bush" })
		T.eq(island_items.bush_species(p), nil, "一般的灌叢沒有種名")
		core.remove_node(p)
	end
	T.remove(st)
end)

case("摘果：摘苦楝子、採刺莓；摘過樹葉和灌叢換回沒果的樣子、要等才再有；不結果的樹沒東西可摘；吃苦楝子只嚐到苦", function()
	local g = T.flat(-400, 240, 14)
	local melia = island_items.TREE_SPECIES.melia
	T.set_day(day_in_month(melia.fruit.months[1]))
	core.set_timeofday(0.5)
	island_nodes.place_tree(vector.offset(g, 4, -1, 0), "melia", 4)
	island_nodes.place_tree(vector.offset(g, 0, -1, 7), "camphor", 4)
	local mbase, cbase = vector.offset(g, 4, 0, 0), vector.offset(g, 0, 0, 7)
	local bush = vector.offset(g, -4, 0, 0)
	core.set_node(bush, { name = "island_nodes:bush_rubus" })
	island_actors.refresh_tree(mbase)
	island_actors.refresh_tree(cbase)
	island_actors.refresh_bush(bush)
	T.check(looks_fruiting(mbase), "苦楝結果的月份，樹葉是有果的樣子")
	T.check(not looks_fruiting(cbase), "樟樹不掛果")
	T.eq(core.get_node(bush).name, "island_nodes:bush_rubus_fruit", "刺莓叢結著果")
	local st = T.actor(g, {})
	T.sleep(1)
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("一棵苦楝，結著苦楝子", 1, true) and seen:find("一叢刺莓，結著果", 1, true), "看到欄：" .. seen)
	T.check(seen:find("一棵樟樹（", 1, true), "樟樹只寫樹名：" .. seen)

	local rubus = island_items.BUSH_SPECIES.rubus
	local BUSH, FRUIT = T.method("gather:bush"), T.method("gather:fruit")
	-- 寫得不對：照實回報、什麼都不做（D70）——沒寫、寫名字、沒寫採哪一種、做法不是採集、不在手邊
	local at0 = vector.new(st.obj:get_pos())
	local function nothing_done(what)
		T.eq(T.count(st, "island_items:fruit"), 0, what .. "：沒採到東西")
		T.eq(core.get_node(bush).name, "island_nodes:bush_rubus_fruit", what .. "：刺莓叢還結著果")
		T.check(vector.distance(st.obj:get_pos(), at0) < 0.5, what .. "：人沒有走開")
	end
	T.eq(T.act(st, { action = "gather", with = BUSH }), "沒寫要採哪一樣，沒採", "R1 沒寫採哪一樣")
	nothing_done("R1")
	T.eq(T.intent(st, { action = "gather", target = "刺莓", with = BUSH }), "對象寫的是「刺莓」，沒有編號，沒採", "R2 寫名字")
	nothing_done("R2")
	T.eq(T.act(st, { action = "gather", target = { "刺莓", col = "看到" } }), "沒寫要採哪一種，沒採", "沒寫採哪一種")
	T.check(T.act(st, { action = "gather", target = { "刺莓", col = "看到" }, with = T.method("twine_fiber") }):find("不是採集的做法，沒採", 1, true),
		"做法編號不是採集的")
	local far = T.act(st, { action = "gather", target = { "刺莓", col = "看到" }, with = BUSH })
	T.check(far:find("伸手搆不到，沒採", 1, true) and far:find(island_refs.xyz(bush), 1, true), "R5 不在手邊：回報它在哪：" .. far)
	nothing_done("R5")

	T.go(st, "刺莓", "看到")
	local said = T.act(st, { action = "gather", target = { "刺莓", col = "看到" }, with = BUSH }, 200)
	T.check(said and said:find("刺莓", 1, true), "採刺莓：" .. tostring(said))
	T.eq(T.count(st, "island_items:fruit"), rubus.n, "得到刺莓")
	T.eq(core.get_node(bush).name, "island_nodes:bush_rubus", "採過的那一叢換回沒果的樣子")
	said = T.act(st, { action = "gather", target = { "刺莓", col = "看到" }, with = BUSH }, 60)
	T.check(said and said:find("上現在沒有採得到的東西，沒採", 1, true), "剛採過，沒得採：" .. tostring(said))

	T.go(st, "苦楝", "看到")
	said = T.act(st, { action = "gather", target = { "苦楝", col = "看到" }, with = FRUIT }, 200)
	T.check(said and said:find("摘了苦楝子", 1, true), "摘苦楝子：" .. tostring(said))
	T.eq(T.count(st, "island_items:melia_fruit"), melia.fruit.n, "得到苦楝子")
	T.check(not looks_fruiting(mbase), "摘過的樹換回沒果的樣子")
	T.go(st, "樟樹", "看到")
	said = T.act(st, { action = "gather", target = { "樟樹", col = "看到" }, with = FRUIT }, 60)
	T.check(said and said:find("樟樹上現在沒有採得到的果子，沒採", 1, true), "樟樹沒果可摘：" .. tostring(said))
	-- 同一棵樹採哪一種寫做法編號：樟樹下撿枯枝
	said = T.act(st, { action = "gather", target = { "樟樹", col = "看到" }, with = T.method("gather:deadwood") }, 200)
	T.check(said and said:find("在樹下撿了枯枝", 1, true), "同一棵樹換一個做法編號＝撿枯枝：" .. tostring(said))

	-- 吃：回報只有嘴裡嚐到的；毒進了肚子（之後怎麼發作在純計算案例驗）
	T.eq(T.act(st, { action = "eat", target = T.item(st, "island_items:melia_fruit") }, 60), "吃了一把苦楝子，很苦", "吃苦楝子")
	T.check(st.body.tox_gut > 0, "毒吃進肚子了")
	local guide = table.concat(island_actors.snapshot(st)["通則"] or {}, "｜")
	T.check(not guide:find("毒", 1, true), "通則沒有告訴他有毒：" .. guide)
	T.set_day(1)
	T.remove(st)
end)

case("採地上的：target 寫「地勢」欄那一塊地的編號、with 寫做法編號——割茅草、撿石塊、沙灘撿貝殼；那塊地沒有這一種＝照實回報", function()
	local g = T.flat(-440, 200, 10)
	island_weather.force = { rate = 0, temp = 26, wind = 2 }
	core.set_timeofday(0.5)
	-- 西邊一格碎石地；東邊兩格沙、再過去是海（浪打得到的沙灘）
	core.set_node(vector.offset(g, -1, -1, 0), { name = "island_nodes:gravel" })
	for dx = 1, 2 do
		core.set_node(vector.offset(g, dx, -1, 0), { name = "island_nodes:sand" })
	end
	for dx = 3, 5 do
		for dz = -1, 1 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = "island_nodes:sea_water_source" })
		end
	end
	local st = T.actor(g, {}, { weight = 120 })
	T.sleep(1)
	local said = T.act(st, { action = "gather", target = { "草地", col = "地勢" }, with = T.method("gather:thatch") }, 200)
	T.check(said:find("割了茅草", 1, true), "腳下的草地割茅草：" .. said)
	said = T.act(st, { action = "gather", target = { "碎石", col = "地勢" }, with = T.method("gather:stone") }, 200)
	T.eq(said, "撿了石塊 2 塊", "西邊那一格碎石地撿石塊")
	said = T.act(st, { action = "gather", target = { "沙", col = "地勢" }, with = T.method("gather:shell") }, 200)
	T.eq(said, "在沙灘上撿了貝殼 6 斤", "東邊浪打得到的沙灘撿貝殼")
	-- 那塊地上沒有這一種：照實講、不換一塊地
	local stones = T.count(st, "island_items:stone")
	said = T.act(st, { action = "gather", target = { "草地", col = "地勢" }, with = T.method("gather:stone") })
	T.check(said:find("草地上現在沒有採得到的石塊，沒採", 1, true), "草地上撿石塊：照實回報：" .. said)
	T.eq(T.count(st, "island_items:stone"), stones, "沒有替他改去碎石地撿")
	-- 不是採得到東西的（身上的東西）：R6
	said = T.act(st, { action = "gather", target = { "茅草", col = "身上" }, with = T.method("gather:thatch") })
	T.check(said:find("在身上，可是它不是", 1, true) and said:find("，沒採", 1, true), "身上的茅草不是採的對象：" .. said)
	island_weather.force = nil
	T.remove(st)
end)

-- 整座島照規則長出來的數量。釘住：以後不許無聲變動。
-- 這組數字是不開引擎、用重寫的雜訊算出來的（2027-01-01，當時不能跑引擎測試）；地形高度若跟引擎差一格，
-- 海邊會差幾棵——對不上的時候先看四向對稱那幾條過了沒，過了就照記錄檔印的「GOLDEN」那幾行更新這張表
local GOLDEN = {
	["bamboo@coast"] = 372,
	["bamboo@lowland"] = 432,
	["bamboo@slope"] = 2840,
	["bush:alpinia@coast"] = 1020,
	["bush:alpinia@lowland"] = 1088,
	["bush:alpinia@slope"] = 1288,
	["bush:generic@coast"] = 1456,
	["bush:generic@lowland"] = 732,
	["bush:generic@slope"] = 1040,
	["bush:rattan@lowland"] = 1088,
	["bush:rattan@slope"] = 1268,
	["bush:rubus@coast"] = 444,
	["bush:rubus@lowland"] = 272,
	["bush:rubus@slope"] = 256,
	["tree:acacia@lowland"] = 560,
	["tree:acacia@slope"] = 5476,
	["tree:camphor@lowland"] = 564,
	["tree:coconut@coast"] = 500,
	["tree:jiuqiong@slope"] = 5780, -- 2027-01-02 軸線的接縫接起來（island_mapgen），軸線附近地面高度變了，每個方向少一棵
	["tree:melia@lowland"] = 588,
	["tree:pandanus@coast"] = 564,
	["tree:terminalia@coast"] = 584,
}

local function plan_key(p)
	return (p.kind == "bamboo" and "bamboo" or (p.kind .. ":" .. p.species)) .. "@" .. island_mapgen.zone_at(p.x, p.z)
end
local function same(a, b)
	return a and b and a.kind == b.kind and a.species == b.species and a.ht == b.ht and a.h == b.h
end

case("哪裡長什麼：四個方向一模一樣（每一棵樹、每一叢竹、每一叢灌叢轉 90 度都有同樣的一棵）；數量跟釘住的一樣；七種樹都有、有高有低", function()
	local plan = island_mapgen.plan()
	local at, count, hts = {}, {}, {}
	for _, p in ipairs(plan) do
		at[p.x .. "," .. p.z] = p
		local k = plan_key(p)
		count[k] = (count[k] or 0) + 1
		if p.ht then
			hts[p.kind] = hts[p.kind] or {}
			hts[p.kind][p.ht] = (hts[p.kind][p.ht] or 0) + 1
		end
	end
	-- 轉 90 度：(x,z) → (-z,x)。種類、樹種、高度、地面高度都要一樣
	for _, p in ipairs(plan) do
		local q = at[(0 - p.z) .. "," .. p.x] -- 0 - z：z＝0 時不要變成「-0」
		T.check(same(p, q), ("(%d,%d) 的 %s %s 轉 90 度後在 (%d,%d) 沒有同樣的一棵"):format(
			p.x, p.z, p.kind, tostring(p.species), -p.z, p.x))
	end
	for k, n in pairs(count) do -- 先全部印出來（地形改了要重釘時照抄），再一個一個比
		core.log("action", ("[selftest] GOLDEN\t[%q] = %d,"):format(k, n))
	end
	for k, n in pairs(count) do
		T.eq(n % 4, 0, k .. " 的數量是四的倍數")
		T.eq(n, GOLDEN[k], k .. " 的數量")
	end
	for k in pairs(GOLDEN) do
		T.check(count[k], "少了 " .. k)
	end
	for id, sp in pairs(island_items.TREE_SPECIES) do
		local n = 0
		for _, zone in ipairs({ "coast", "lowland", "slope" }) do
			n = n + (count["tree:" .. id .. "@" .. zone] or 0)
		end
		T.check(n > 0, sp.zh .. "在島上一棵都沒有")
		core.log("action", ("[selftest] 　%s：全島 %d 棵，每個方向 %d 棵"):format(sp.zh, n, n / 4))
	end
	-- 高度有高有低：樹 4–6、竹 5–7，三種高度都有、差不多各三分之一
	for kind, lo in pairs({ tree = 4, bamboo = 5 }) do
		local total = 0
		for _, n in pairs(hts[kind]) do
			total = total + n
		end
		for ht = lo, lo + 2 do
			local n = hts[kind][ht] or 0
			T.check(n > total * 0.28 and n < total * 0.39, ("%s %d 格高的有 %d／%d，不到三分之一上下"):format(kind, ht, n, total))
		end
		T.eq(hts[kind][lo - 1], nil, kind .. " 沒有更矮的")
		T.eq(hts[kind][lo + 3], nil, kind .. " 沒有更高的")
	end
end)

-- 四重對稱的地形是把座標摺進同一個象限再取雜訊（island_mapgen 的 fold）。摺疊的接縫在東南西北四條軸線上：
-- 軸線兩側相鄰的兩柱取的是象限兩條邊上的雜訊，接不起來的話，每條軸線上就是一道從山腰拉到海邊的斷層——
-- 四個登陸點剛好都在軸線上。量法：離島心同樣遠的地方，跨過軸線的相鄰兩柱的高度差，
-- 跟緊貼軸線、不跨軸線的相鄰兩柱（離軸線 1–10 m）比；同一個距離上比，山坡陡、海邊緩各比各的
local AXIS_SLACK_M = 1 -- 跨軸線的落差最多比旁邊不跨軸線的多這麼多（公尺；高度取整數，差 1 是取整的誤差）
case("地形在東南西北四條軸線上是連續的：跨過軸線的相鄰兩柱，高度差不比旁邊不跨軸線的大", function()
	local R, height = island_mapgen.R, island_mapgen.height
	-- 四條軸線：往外的方向 d、橫著的方向 t（跨軸線＝沿 t 走一格）
	for _, ax in ipairs({ { "東", 1, 0 }, { "南", 0, 1 }, { "西", -1, 0 }, { "北", 0, -1 } }) do
		local dx, dz = ax[2], ax[3]
		local tx, tz = -dz, dx
		local worst, at_r, worst_across, worst_beside, big = -math.huge, nil, 0, 0, 0
		for s = 1, R - 1 do
			local px, pz = dx * s, dz * s
			local h = {}
			for k = -10, 10 do
				h[k] = height(px + k * tx, pz + k * tz)
			end
			-- 接縫只在軸線的一側（哪一側看是哪條軸線）：接不起來是「一側差很多、另一側不差」。
			-- 兩側一樣陡的是地形本來的樣子（火口缺口的邊緣就正好在離島心 43 m 切過軸線兩側）
			local dm, dp = math.abs(h[0] - h[-1]), math.abs(h[1] - h[0])
			local across, other = math.max(dm, dp), math.min(dm, dp)
			local beside = other
			for k = 2, 10 do
				beside = math.max(beside, math.abs(h[k] - h[k - 1]), math.abs(h[-k] - h[-k + 1]))
			end
			big = math.max(big, across)
			if across - beside > worst then
				worst, at_r, worst_across, worst_beside = across - beside, s, across, beside
			end
		end
		core.log("action", ("[selftest] 　%s邊的軸線：跨軸線的相鄰兩柱最多差 %d m；最突出的一處離島心 %d m，跨軸線差 %d m、旁邊不跨軸線的最多差 %d m")
			:format(ax[1], big, at_r, worst_across, worst_beside))
		T.check(worst <= AXIS_SLACK_M, ("%s邊的軸線上有斷層：離島心 %d m 的地方跨過軸線的相鄰兩柱差 %d m，旁邊不跨軸線的最多差 %d m")
			:format(ax[1], at_r, worst_across, worst_beside))
	end
end)

case("生成出來的地跟規則對得上：樹冠跨過區塊邊界也是完整的一棵；轉 90 度的那一塊地一格不差", function()
	-- 海邊到平地的一塊（跨兩個區塊的交界 x=-352、z=48）、山坡的一塊，各配上轉 90 度的那一塊。
	-- 挑別的案例不會去整地的地方：同一個世界裡別的案例鋪過平台的地上沒有樹
	local boxes = { { -392, -313, 20, 99 }, { -262, -203, 60, 119 } }
	local seen_kind = {}
	-- 樹冠、整棵樹會伸出那一塊地：四周多要一個區塊
	local MARGIN = 16
	local function wider(minp, maxp)
		return vector.offset(minp, -MARGIN, 0, -MARGIN), vector.offset(maxp, MARGIN, 0, MARGIN)
	end
	for _, b in ipairs(boxes) do
		local minp, maxp = { x = b[1], y = -32, z = b[3] }, { x = b[2], y = 127, z = b[4] }
		-- 轉 90 度：(x,z) → (-z,x)
		local rmin, rmax = { x = -b[4], y = -32, z = b[1] }, { x = -b[3], y = 127, z = b[2] }
		-- 兩塊地都要讀，而且要在同一步裡讀完：等第二塊生成的時候，第一塊沒有人鎖著，照樣會閒置期滿被卸掉
		-- （2027-01-02 機器很忙時「該是九芎，實際是 ignore」就是這樣；當時還直接用引擎的回報，SPEC §7）。
		-- 整段比對都在兩塊地同時讀得到的那一步裡做
		local diff = T.emerge_all({ { wider(minp, maxp) }, { wider(rmin, rmax) } }, function()
			local planned = 0
			for z = b[3], b[4] do
				for x = b[1], b[2] do
					local p = island_mapgen.plant_at(x, z)
					if p then
						local at = { x = x, y = p.h + 1, z = z }
						local rat = { x = -z, y = p.h + 1, z = x }
						local name = core.get_node(at).name
						local what = ("(%d,%d,%d) 該是 %s %s，實際是 %s"):format(at.x, at.y, at.z, p.kind, tostring(p.species), name)
						if p.kind == "bush" then
							T.eq(island_nodes.species_of(name) or "generic", p.species, what)
							T.check(core.get_item_group(name, "bush") > 0, what)
							seen_kind["bush:" .. p.species] = true
						else
							planned = planned + 1
							local tree, rtree = island_items.collect_tree(at), island_items.collect_tree(rat)
							T.check(tree and rtree, what)
							T.eq(#tree.trunk, p.ht, what .. "：高度")
							T.eq(#rtree.trunk, p.ht, what .. "：轉 90 度那一棵的高度")
							T.eq(#rtree.leaves, #tree.leaves, what .. "：轉 90 度那一棵，收得到的樹葉一樣多")
							if p.kind == "tree" then
								local _, id = island_items.tree_species(at)
								T.eq(id, p.species, what)
								T.eq(select(2, island_items.tree_species(rat)), p.species, what .. "：轉 90 度那一棵")
								-- 自己樹形上的每一格都長出來了（被地形或別棵樹佔住的除外），跨過區塊邊界也一樣
								local ground = vector.offset(at, 0, -1, 0)
								for _, c in ipairs(island_nodes.tree_cells(id, p.ht, p.turn)) do
									local cp = vector.offset(ground, c[1], c[2], c[3])
									T.check(core.get_node(cp).name ~= "air",
										("%s：樹形上的 (%d,%d,%d) 是空的"):format(what, cp.x, cp.y, cp.z))
								end
								seen_kind["tree:" .. id] = true
							else
								T.check(tree.is_bamboo and rtree.is_bamboo, what)
								seen_kind.bamboo = true
							end
						end
					end
				end
			end
			-- 反過來：地上每一棵樹、每一叢竹都是規則種的，沒有多出來的
			local bases = 0
			for _, p in ipairs(core.find_nodes_in_area(minp, maxp, island_nodes.TRUNK_GROUPS)) do
				if not island_items.is_trunk(core.get_node(vector.offset(p, 0, -1, 0)).name) then
					bases = bases + 1
				end
			end
			T.eq(bases, planned, "x=" .. b[1] .. " 這一塊的樹和竹的棵數")
			-- 樹葉、灌叢是不是「有果」的樣子跟著季節走，由 ABM 慢慢換（每 20 真實秒輪到六分之一，island_actors/gather.lua）：
			-- 剛生成的兩塊地換到哪裡看運氣，不是生成的事。兩塊都先照現在的規則換一次再比，比的才是生成本身
			-- （這一條以前時好時壞：差 32 格、138 格，差的全是「有果／沒果」的葉和刺莓叢）
			for _, box in ipairs({ { minp, maxp }, { rmin, rmax } }) do
				local a, b = vector.offset(box[1], -2, 0, -2), vector.offset(box[2], 2, 0, 2) -- 樹冠伸出樹幹 2 格
				for _, p in ipairs(core.find_nodes_in_area(a, b, island_nodes.TRUNK_GROUPS)) do
					if not island_items.is_trunk(core.get_node(vector.offset(p, 0, -1, 0)).name) then
						island_actors.refresh_tree(p)
					end
				end
				for _, p in ipairs(core.find_nodes_in_area(a, b, { "group:bush" })) do
					island_actors.refresh_bush(p)
				end
			end
			-- 整塊地一格一格比：轉過去的那一塊，每一格是同一種方塊
			local diff = 0
			for z = b[3], b[4], 1 do
				for x = b[1], b[2] do
					local h = island_mapgen.height(x, z)
					for y = h - 1, h + 10 do
						local a, r = core.get_node({ x = x, y = y, z = z }).name, core.get_node({ x = -z, y = y, z = x }).name
						if a ~= r then
							diff = diff + 1
							if diff <= 5 then
								core.log("action", ("[selftest] 　不一樣：(%d,%d,%d) %s ↔ (%d,%d,%d) %s"):format(x, y, z, a, -z, y, x, r))
							end
						end
					end
				end
			end
			return diff
		end)
		T.eq(diff, 0, "x=" .. b[1] .. " 這一塊跟轉 90 度那一塊不一樣的格數")
	end
	for id, sp in pairs(island_items.TREE_SPECIES) do
		T.check(seen_kind["tree:" .. id], "生成的地裡沒有" .. sp.zh)
	end
	for id, b in pairs(island_nodes.BUSHES) do
		T.check(seen_kind["bush:" .. id], "生成的地裡沒有" .. b.zh)
	end
	T.check(seen_kind.bamboo, "生成的地裡沒有竹")
end)
