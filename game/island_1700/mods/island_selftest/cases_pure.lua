-- 純計算的規則：不需要地形、實體、時間流逝，只是算數和核對。
-- 這一組另外可以不開遊戲直接跑（tools/puretest.sh，約一秒）；完整測試裡也照跑一次。
-- 放進這裡的案例不能用 T.wait／T.actor／T.ground 這類要等世界的東西。

local case, T = island_selftest.case, island_selftest.T

case("天氣產生器：決定性、年雨量與雨日數貼近恆春統計、雨季占大半", function()
	local a, b = island_weather.day_info(1234), island_weather.day_info(1234)
	T.eq(a.rain, b.rain, "同一天問兩次雨量相同")
	local years = 30
	local total, wet_days, wet_season, typhoon_days = 0, 0, 0, 0
	for d = 0, 365 * years - 1 do
		local info = island_weather.day_info(d + 400000) -- 遠離快取，確認任意日都算得出
		total = total + info.rain
		if info.rain >= 0.1 then
			wet_days = wet_days + 1
		end
		if info.month >= 5 and info.month <= 10 then
			wet_season = wet_season + info.rain
		end
		if info.typhoon then
			typhoon_days = typhoon_days + 1
		end
	end
	local yearly = total / years
	core.log("action", ("[selftest] 　30 年平均：年雨量 %.0f mm、雨日 %.0f 天、雨季占 %.0f%%、颱風日 %.1f 天/年")
		:format(yearly, wet_days / years, wet_season / total * 100, typhoon_days / years))
	T.check(yearly > 1850 and yearly < 2250, "年雨量 " .. yearly)
	T.check(wet_days / years > 90 and wet_days / years < 125, "年雨日 " .. wet_days / years)
	T.check(wet_season / total > 0.85, "雨季（5–10 月）占比 " .. wet_season / total)
	T.check(typhoon_days / years > 2 and typhoon_days / years < 7, "颱風日數/年 " .. typhoon_days / years)
end)

case("固定種子亂數：第一個參數不論大小、正負、有沒有小數，擲出來都落在 [0,1) 且均勻", function()
	-- 動物用 編號×100003＋小時 當參數，編號上千就到 10^8；曾因乘積超過 2^53 平均只剩 0.34
	local N = 40000
	local bases = { small = 0, ["1e6"] = 1e6, ["1e9"] = 1e9, ["1e12"] = 1e12, ["-1e9"] = -1e9, ["負的小數"] = -123.37,
		["正的小數"] = 1e6 + 0.5, ["動物下蛋"] = 5000 * 100003 }
	for label, base in pairs(bases) do
		local sum, buckets, lo, hi = 0, {}, 1, 0
		for k = 0, 9 do buckets[k] = 0 end
		for i = 0, N - 1 do
			local u = island_clock.rand(base + i, 4713)
			sum = sum + u
			lo, hi = math.min(lo, u), math.max(hi, u)
			local k = math.floor(u * 10)
			buckets[k] = (buckets[k] or 0) + 1
		end
		local mean = sum / N
		T.check(lo >= 0 and hi < 1, label .. "：落在 [0,1)（最小 " .. lo .. "、最大 " .. hi .. "）")
		T.check(math.abs(mean - 0.5) < 0.01, label .. "：平均 " .. mean)
		for k = 0, 9 do
			-- 每桶期望 N/10＝4000，標準差約 60；±300 是五個標準差
			T.check(math.abs(buckets[k] - N / 10) < 300, label .. "：第 " .. k .. " 桶 " .. tostring(buckets[k]))
		end
	end
	-- 第二個參數同樣不怕大
	local sum = 0
	for i = 0, N - 1 do sum = sum + island_clock.rand(7, 1e12 + i) end
	T.check(math.abs(sum / N - 0.5) < 0.01, "第二個參數很大時平均 " .. sum / N)
	-- 小參數的輸出不變（天氣、性別等既有測試釘住的數字靠這個）；數值是修正前的程式算出來的
	local pinned = {
		{ 0, 0, 0.27282851003110409 }, { 1, 4712, 0.09589981846511364 }, { 2, 4712, 0.026156160049140453 },
		{ 1234, 1, 0.4107411652803421 }, { 1234, 2, 0.19825744908303022 }, { -5, 3, 0.22125388775020838 },
		{ 2027, 9001, 0.85440280800685287 }, { 32435, 9004, 0.73349799448624253 },
		{ 30000907, 4713, 0.12283188942819834 }, { 20000150, 4711, 0.6598117696121335 },
	}
	for _, p in ipairs(pinned) do
		T.eq(island_clock.rand(p[1], p[2]), p[3], ("rand(%s, %s)"):format(p[1], p[2]))
	end
end)

case("颱風只落在 7–9 月：9 月底起的颱風不會拖進 10 月（SPEC §3.3）", function()
	local outside = {}
	for d = 0, 365 * 200 - 1 do
		local info = island_weather.day_info(d + 800000)
		if info.typhoon and (info.month < 7 or info.month > 9) then
			outside[#outside + 1] = ("第 %d 天（%d 月）"):format(d + 800000, info.month)
		end
	end
	T.eq(#outside, 0, "200 年裡落在 7–9 月以外的颱風日：" .. table.concat(outside, "、", 1, math.min(5, #outside)))
end)

case("氣溫：一月比七月冷、清晨比午後冷", function()
	-- 登島日是一年第 100 天；往後 270 天約 1 月、90 天約 7 月
	local jan = island_weather.day_info(275)
	local jul = island_weather.day_info(95)
	T.eq(jan.month, 1, "第 275 天是一月")
	T.eq(jul.month, 7, "第 95 天是七月")
	T.check(jan.temp < jul.temp - 5, "一月均溫比七月低")
end)

case("出發前的清單：核對人數、男女、年紀、名字、載重、白銀", function()
	local v = island_opening.validate
	local function base()
		return island_opening.default_plan("east")
	end
	local plan, errs = v(base())
	T.check(plan and not errs, "預設清單合格")
	T.eq(#plan.people, 10, "十個人")
	local kg, silver = island_opening.totals(plan.cargo)
	T.check(kg <= 3000 and silver <= 40, ("預設清單 %.1f 公斤、%.2f 兩"):format(kg, silver))
	core.log("action", ("[selftest] 　預設清單：%.1f 公斤、%.2f 兩"):format(kg, silver))

	local function bad(mutate, expect)
		local p = base()
		mutate(p)
		local ok, e = v(p)
		T.check(not ok, "應該不合：" .. expect)
		T.check(table.concat(e, "；"):find(expect, 1, true), "原因要講清楚「" .. expect .. "」：" .. table.concat(e, "；"))
	end
	bad(function(p) table.remove(p.people) end, "要 10 個人")
	bad(function(p) p.people[2].sex = "男" end, "女要 5 人")
	bad(function(p) p.people[3].age = 12 end, "年紀要是 16 到 50 的整數")
	bad(function(p) p.people[3].age = 20.5 end, "年紀要是 16 到 50 的整數")
	bad(function(p) p.people[4].name = p.people[5].name end, "名字重複")
	bad(function(p) p.people[4].name = "" end, "沒有名字")
	bad(function(p) p.cargo[1].count = 6000 end, "超過船的載重")
	bad(function(p) p.cargo = { { item = "神像", count = 41 } } end, "超過手上的白銀")
	bad(function(p) p.cargo[1].item = "火槍" end, "貨架上沒有這樣東西")
	bad(function(p) p.cargo[1].count = -5 end, "不小於零的整數")
	bad(function(p) p.cargo[2].item = p.cargo[1].item end, "重複列了兩次")
	T.check(not v({ people = "x" }), "格式整個不對也不會炸")
	T.check(not v(nil), "空的也不會炸")

	-- 給模型的輸入：只有名額、上限、貨架；沒有任何島上的事
	local input = core.write_json(island_opening.prepare_input({ "東西總重超過" }))
	T.check(input:find("貨架", 1, true) and input:find("3000", 1, true) and input:find("東西總重超過", 1, true), "輸入有貨架、上限、上次不合的原因")
	for _, word in ipairs({ "鹿", "溪", "雨", "颱風", "別的船", "四艘" }) do
		T.check(not input:find(word, 1, true), "輸入不該提到「" .. word .. "」")
	end
end)

case("試跑人數：每船三個人時不核對男女名額，其餘照舊", function()
	island_opening.set_people(3)
	local ok, err = pcall(function()
		local plan, errs = island_opening.validate(island_opening.default_plan("west"))
		T.check(plan and not errs, "三人的預設清單合格")
		T.eq(#plan.people, 3, "三個人")
		local three = { people = {
			{ name = "甲", sex = "男", age = 30, relation = "" },
			{ name = "乙", sex = "男", age = 22, relation = "甲的弟弟" },
			{ name = "丙", sex = "男", age = 41, relation = "" },
		}, cargo = { { item = "米", count = 300 } } }
		T.check(island_opening.validate(three), "三個都是男的、兩個打鐵的也合格")
		three.people[3].age = 70
		T.check(not island_opening.validate(three), "年紀照樣要核對")
		three.people[3].age = 41
		three.cargo[1].count = 99999
		T.check(not island_opening.validate(three), "載重照樣要核對")
		three.cargo[1].count = 300
		three.people[4] = { name = "丁", sex = "女", age = 20, relation = "" }
		local _, e = island_opening.validate(three)
		T.check(e and table.concat(e):find("要 3 個人", 1, true), "人數要對")
		local input = core.write_json(island_opening.prepare_input())
		T.check(input:find("不限", 1, true) and not input:find("本行", 1, true), "輸入不提名額、沒有本行：" .. input)
	end)
	island_opening.set_people(10)
	T.check(ok, tostring(err))
	T.check(not island_opening.validate({ people = {}, cargo = {} }), "改回十人後照十人核對")
end)

case("大雨日：一年只有幾天（露天的泥牆靠這個數算壽命）", function()
	local years = 30
	local n = island_weather.heavy_days(400000, 400000 + 365 * years)
	core.log("action", ("[selftest] 　30 年平均：大雨日 %.1f 天/年"):format(n / years))
	T.check(n / years > 1 and n / years < 10, "大雨日/年 " .. n / years)
	T.eq(island_weather.heavy_days(100, 100), 0, "空的區間沒有大雨日")
end)

case("構件工時：土牆、茅草頂一格半個人日，夯土牆照文獻比土牆快", function()
	local mins = {}
	for _, r in ipairs(island_items.RECIPES) do
		mins[r.id] = r.mins -- 模擬分鐘
	end
	local DAY_MIN = 8 * 60 -- 一人日算 8 小時【假設】
	T.eq(mins.earth_wall, 0.5 * DAY_MIN, "土牆 0.5 人日/m²")
	T.eq(mins.thatch_roof, 0.5 * DAY_MIN, "茅草頂 0.5 人日/m²")
	T.eq(mins.stone_wall, 0.5 * DAY_MIN, "石砌牆 0.5 人日/m²")
	-- 夯土：手工 3–4 m²/人日
	T.check(mins.rammed_earth_wall >= DAY_MIN / 4 and mins.rammed_earth_wall <= DAY_MIN / 3,
		"夯土牆一格 " .. mins.rammed_earth_wall .. " 分鐘，要落在 120–160")
	T.check(mins.rammed_earth_wall < mins.earth_wall, "夯土牆比塗泥的土牆快")
end)

case("工具磨損表：每一列都是真的物品、單位和數字齊全；看得出來的樣子照用掉幾成分級", function()
	local n = 0
	for name, w in pairs(island_items.WEAR) do
		n = n + 1
		T.check(core.registered_items[name], name .. " 是登記過的物品")
		T.check(w.per == "min" or w.per == "use", name .. " 的單位")
		T.check(type(w.life) == "number" and w.life > 0, name .. " 的耐用度")
		T.check(type(w.broken) == "string" and w.broken ~= "", name .. " 壞掉時的回報")
		T.check(island_items.wear_line(name), name .. " 在通則裡有一句")
		-- 照工時算的硬東西拿來打（attack）要寫揮中一下算多少
		if w.per == "min" and island_items.strike_props(name) then
			T.check((w.hit_min or 0) > 0, name .. " 揮中一下算多少工時")
		end
	end
	T.check(n >= 12, "表裡有 " .. n .. " 種")
	T.eq(island_items.WEAR["island_items:waterskin_full"], island_items.WEAR["island_items:waterskin_empty"],
		"水囊滿的空的是同一列")

	local axe = "island_items:axe"
	local life = island_items.WEAR[axe].life
	T.eq(island_items.wear_grade(axe, nil), nil, "沒用過：不加註")
	T.eq(island_items.wear_grade(axe, life * 0.3), nil, "用掉三成：不加註")
	T.eq(island_items.wear_grade(axe, life * 0.34), "用舊了", "用掉三分之一以上")
	T.eq(island_items.wear_grade(axe, life * 0.67), "很舊了", "用掉三分之二以上")
	T.eq(island_items.wear_grade(axe, life * 0.9), "快壞了", "用掉九成以上")
	T.eq(island_items.wear_grade("island_items:rice", 999), nil, "不會磨損的東西沒有這回事")
	T.eq(island_items.label(axe, life * 0.5), "斧頭（用舊了）", "名字後面加註")
end)

case("磨損怎麼算：照工時的耗工時、照次數的一次耗一、揮中一下另有定數；持有物併成一列", function()
	local W = island_items.WEAR
	T.eq(island_items.wear_cost("island_items:axe", 43.2), 43.2, "斧頭砍 43.2 分鐘耗 43.2")
	T.eq(island_items.wear_cost("island_items:axe"), W["island_items:axe"].hit_min, "斧頭揮中一下")
	T.eq(island_items.wear_cost("island_items:flint_steel", 14.4), 1, "火石不看工時，一次耗一")
	T.eq(island_items.wear_cost("island_items:stone_sword"), 1, "石劍揮中一下耗一")
	T.eq(island_items.wear_cost("island_items:hoe"), W["island_items:hoe"].hit_min, "鋤頭拿來打，揮中一下也耗")
	T.eq(island_items.wear_cost("island_items:fishing_net"), 0, "漁網是軟的，沒有揮擊的耗損")
	T.eq(island_items.wear_cost("island_items:rice", 10), 0, "不會磨損的東西不耗")
	-- 石斧的石刃跟石劍是同一種：揮到碎的下數一樣
	local sa = W["island_items:stone_axe"]
	T.check(math.abs(sa.life / sa.hit_min - W["island_items:stone_sword"].life) < 1e-6, "石斧、石劍揮到碎的下數相同")

	local axe = "island_items:axe"
	local life = W[axe].life
	local list = island_items.list_zh({
		{ name = axe, count = 2 }, { name = "island_items:rice", count = 7 },
		{ name = axe, count = 1, used = life * 0.5 }, { name = axe, count = 1, used = life * 0.4 },
		{ name = axe, count = 1, used = life * 0.95 }, { name = "island_items:knife", count = 1 },
	})
	T.eq(table.concat(list, "｜"), "斧頭×2｜米（一斤裝）×7｜斧頭（用舊了）×2｜斧頭（快壞了）｜刀", "同一種同一個樣子的併一筆")
	T.eq(island_items.list_zh({ { name = axe, count = 1 } }, true)[1], "斧頭×1", "貨箱的寫法一個也寫數量")
end)

case("拆除得回的取整：用量 × 比例無條件捨去；每一種構件的配方都寫了得回比例", function()
	local got, lost = island_items.salvage_of({ ingredients = { ["island_items:thatch"] = 3, ["island_items:stone"] = 5 },
		salvage = { ["island_items:thatch"] = 0.5, ["island_items:stone"] = 0.99 } })
	T.eq(#got, 2, "兩種都收回一些")
	T.eq(got[1][1] .. "×" .. got[1][2], "island_items:stone×4", "5 × 0.99 捨去成 4")
	T.eq(got[2][1] .. "×" .. got[2][2], "island_items:thatch×1", "3 × 0.5 捨去成 1")
	T.eq(#lost, 2, "兩種都有損耗")
	T.eq(lost[2][3], 1, "茅草剩 1 個能用")
	-- 比例剛好整除時不因浮點誤差少一個（3 × 1 ＝ 3）
	got = island_items.salvage_of({ ingredients = { ["island_items:dirt_pile"] = 3 }, salvage = { ["island_items:dirt_pile"] = 1 } })
	T.eq(got[1][2], 3, "三擔土全回")
	-- 做成構件（方塊）的配方都寫了 salvage，也寫了拆一件多久：一律 30 模擬分鐘（SPEC §4.5「拆除得回」，Ken 定）
	for _, r in ipairs(island_items.RECIPES) do
		if r.product:find("^island_nodes:") then
			T.check(r.salvage, r.zh .. " 的配方沒寫拆下來得回幾成")
			T.eq(r.dismantle_mins, 30, r.zh .. " 拆一件的工時（模擬分鐘）")
		end
	end
end)

case("裝水的容器是資料：每一種都有空的、滿的、用法，滿的＝空的＋水；竹筒用刀或斧都做得出來", function()
	T.check(#island_items.WATER_CONTAINERS >= 2, "至少有水囊和竹筒")
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		T.check(core.registered_items[c.empty] and core.registered_items[c.full], "空的、滿的都是物品：" .. c.zh)
		T.check(island_items.USE[c.empty] and island_items.USE[c.full], "空的、滿的都有用法：" .. c.zh)
		T.check(c.water_l > 0, "裝得了水：" .. c.zh)
		T.check(math.abs(island_items.kg(c.full) - island_items.kg(c.empty) - c.water_l) < 1e-9, "滿的＝空的＋水：" .. c.zh)
	end
	T.eq(island_items.water_container_names("、"), "水囊、竹筒、鐵鍋", "名字照表的順序")
	local tube
	for _, r in ipairs(island_items.RECIPES) do
		if r.product == "island_items:bamboo_tube_empty" then
			tube = r
		end
	end
	T.check(tube and tube.ingredients["island_items:bamboo_pole"] == 1 and tube.count == 3, "竹竿一根做三個竹筒")
	for _, tool in ipairs({ "island_items:knife", "island_items:axe", "island_items:stone_axe" }) do
		T.check((core.registered_items[tool].groups[tube.tool_group] or 0) > 0, "這樣工具做得了竹筒：" .. tool)
	end
end)

case("鐵鍋也是裝水的容器：4 公升、一格 1 公升、開口、放得上火；每一格生水、燒開過的水都是物品、有用法、重量＝鍋＋水；每一格都有燒開水的配方", function()
	local pot
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if c.empty == "island_items:iron_pot" then
			pot = c
		end
		-- 每一種容器、每一格，生水和燒開過的水各是一樣物品
		for n = 1, c.steps do
			for _, boiled in ipairs({ false, true }) do
				local name = island_items.water_item(c, n, boiled)
				local w = island_items.WATER_ITEM[name]
				T.check(core.registered_items[name] and island_items.USE[name], "是物品、有用法：" .. tostring(name))
				T.check(w and w.c == c and w.n == n and w.boiled == boiled, "查得回是哪一種容器第幾格：" .. tostring(name))
				T.check(math.abs(island_items.kg(name) - c.empty_kg - w.l) < 1e-9, "重量＝空的＋水：" .. tostring(name))
				T.check(island_items.USE[name]:find(boiled and "燒開過的淡水" or "公升淡水", 1, true), "用法講得出是不是燒開過：" .. island_items.USE[name])
			end
		end
	end
	T.check(pot, "鐵鍋在容器表裡（認資料，不比名字）")
	T.eq(pot.water_l, 4, "鐵鍋裝 4 公升")
	T.eq(pot.steps, 4, "一格 1 公升，共 4 格")
	T.check(pot.open_top and pot.on_fire, "鐵鍋開口、放得上火")
	T.eq(pot.full, "island_items:iron_pot_water_4", "滿的＝4 格生水")
	T.eq(island_items.kg(pot.full), 9, "滿的鍋 9 公斤")
	T.eq(core.registered_items["island_items:iron_pot_boiled_3"].description, "鐵鍋（裝著 3 公升燒開過的水）", "名字講得出幾公升、燒開過")
	T.check(island_items.USE["island_items:iron_pot"]:find("煮飯用（cook_rice）", 1, true)
		and island_items.USE["island_items:iron_pot"]:find("裝得下 4 公升", 1, true), "空鍋的用法：煮飯＋裝水都講到")
	T.check(island_items.USE[pot.full]:find("兩手端著慢慢走，水不會灑", 1, true)
		and island_items.USE[pot.full]:find("掄斧頭砍樹", 1, true) and island_items.USE[pot.full]:find("水會灑光", 1, true)
		and island_items.USE[pot.full]:find("鍋的水倒進水囊", 1, true), "滿鍋的用法講到端著走不灑、什麼時候灑、倒得進別的容器：" .. island_items.USE[pot.full])
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if not c.open_top then
			T.check(not island_items.USE[c.full]:find("灑", 1, true), "閉口的容器不會灑：" .. c.zh)
			T.check(island_items.USE[c.full]:find(c.zh .. "的水倒進鍋", 1, true), "閉口的容器講到倒得進鍋：" .. island_items.USE[c.full])
			T.eq(c.pour_l, math.ceil(c.water_l), "倒水的帳面單位＝整公升：" .. c.zh)
		end
	end
	-- 燒開水：每一格一條，火邊、時間跟水量成正比、生水變燒開過的同一格
	local n_boil = 0
	for _, r in ipairs(island_items.RECIPES) do
		if r.zh == "燒開水" then
			n_boil = n_boil + 1
			local raw = next(r.ingredients)
			local w = island_items.WATER_ITEM[raw]
			T.check(w and not w.boiled and w.c.on_fire, "材料是放得上火的容器裡的生水")
			T.eq(r.product, island_items.water_item(w.c, w.n, true), "做出來＝同一格燒開過的水")
			T.eq(r.near_node, "group:fire", "要在火邊（營火、灶裡的火都算）")
			T.eq(r.mins, 6 * w.l, "每公升 6 模擬分鐘")
		end
	end
	T.eq(n_boil, 4, "鍋裡 1–4 公升各一條")
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if not c.on_fire then
			for _, r in ipairs(island_items.RECIPES) do
				T.check(not r.ingredients[c.full], "放不上火的容器沒有燒開水的配方：" .. c.zh)
			end
		end
	end
end)

case("生水與燒開過的水（SPEC §4.1）：燒開過的不帶病原；吃得飽的人光喝生水不會病；餓到虛弱的人光喝生水會病倒，喝燒開過的不會", function()
	local b = island_body.new(60, 30)
	island_body.drink(b, 1, false)
	T.check(math.abs(b.pathogen - 0.02) < 1e-12, "生水一公升帶 0.02")
	island_body.drink(b, 1, false, true)
	T.check(math.abs(b.pathogen - 0.02) < 1e-12, "燒開過的不帶")
	-- 60 天，每 8 小時喝 1 公升；吃的與睏意固定在某個程度（免疫＝吃飽程度 × 休息程度）
	local function run(reserve_frac, boiled)
		local body = island_body.new(60, 30)
		local top = 0
		for h = 0, 60 * 24 - 1 do
			body.reserve, body.fatigue, body.water_deficit = body.cap * reserve_frac, 0, 0
			if h % 8 == 0 then
				island_body.drink(body, 1, false, boiled)
			end
			if island_body.tick(body, "rest", 1) then
				return body.pathogen, true
			end
			top = math.max(top, body.pathogen)
		end
		return top, false
	end
	local fed = run(0.8, false)
	T.check(fed < 0.1, "吃得飽：光喝生水，病原一直很低（最高 " .. fed .. "）")
	local weak, died = run(0.1, false)
	T.check(weak > 1 and died, "餓到虛弱（免疫 0.2）：光喝生水會病倒、病死（" .. weak .. "）")
	local weak_boiled = run(0.1, true)
	T.eq(weak_boiled, 0, "同樣虛弱、喝燒開過的水：不會病")
end)

-- 對象指名（SPEC §4.3「對象怎麼認」）：2027-01-01 實局抓到的三個錯認
local function fake(held)
	return { held = held, act = { kind = "idle" }, body = island_body.new(58, 28), memory = {}, known = {} }
end

case("對象指名：指名熟鹿肉、身上只有生的，不會生吞生鹿肉", function()
	local st = fake({ { name = "island_items:venison_raw", count = 30 } })
	island_actors.do_eat(st, "熟鹿肉")
	T.eq(st.act.kind, "idle", "沒有開始吃")
	T.eq(st.wake, "身上沒有熟鹿肉", "照實回報沒有")
	T.eq(st.held[1].count, 30, "生鹿肉沒動")
	-- 兩樣都有：吃熟的
	st.held[2] = { name = "island_items:venison_cooked", count = 1 }
	island_actors.do_eat(st, "熟鹿肉")
	T.eq(st.act.hand, "island_items:venison_cooked", "拿的是熟鹿肉")
	-- 指名生的：吃生的（「生鹿肉」不會因為也有「鹿肉」兩字被認成熟的）
	st.act = { kind = "idle" }
	island_actors.do_eat(st, "生鹿肉（一塊）")
	T.eq(st.act.hand, "island_items:venison_raw", "拿的是生鹿肉")
end)

case("對象指名：指名吃野果、身上沒有，不會改成喝水囊", function()
	local st = fake({ { name = "island_items:waterskin_full", count = 1 } })
	island_actors.do_eat(st, "九芎上的野果")
	T.eq(st.wake, "身上沒有野果", "照實回報沒有")
	T.eq(st.held[1].name, "island_items:waterskin_full", "水囊還是滿的")
	-- 沒指名：照舊，沒有吃的就喝水囊（喝要花時間，喝完才有回報）
	island_actors.do_eat(st, "")
	island_actors.busy_step(st, st.act.left)
	T.eq(st.wake, "喝光了水囊裡的水，口不渴了；水囊空了", "沒指名的預設行為保留")
end)

-- 喝水照喝的量算時間（SPEC §4.3 喝水、附錄 B「喝水的速度」）：不開引擎，用 step 同一份 busy_step 推
local function drink_fake(deficit)
	local st = fake({ { name = "island_items:waterskin_full", count = 1 } })
	st.body.water_deficit = deficit
	island_actors.do_eat(st, "") -- 身上沒吃的：喝水囊，跟 drink 走同一條喝的路
	return st
end
-- 照 dt 一小步一小步推到做完（或推滿 max 秒）
local function run_busy(st, dt, max)
	local t = 0
	while st.act.kind == "busy" and t < (max or math.huge) - 1e-9 do
		local used = math.min(dt, (max or math.huge) - t)
		island_actors.busy_step(st, used)
		t = t + used
	end
	return t
end

case("喝水要花時間：秒數跟喝的量成比例，喝完才有回報", function()
	local rate = island_actors.DRINK_L_PER_S
	T.eq(rate, 0.01, "每模擬秒 10 mL")
	local st = drink_fake(3)
	T.eq(st.act.kind, "busy", "開始喝，不是立刻好")
	T.check(math.abs(st.act.left - 1.8 / rate) < 1e-6, "水囊 1.8 L 要 180 模擬秒（" .. st.act.left .. "）")
	T.eq(st.act.hand, "island_items:waterskin_full", "手上拿著水囊")
	T.eq(st.held[1].name, "island_items:waterskin_empty", "那一格一開始就從水囊倒出來")
	T.eq(st.wake, nil, "還沒喝完，沒有回報")
	run_busy(st, 1)
	T.eq(st.act.kind, "idle", "喝完了")
	T.check(math.abs(st.body.water_deficit - 1.2) < 1e-9, "整囊 1.8 L 都進了身體（缺水剩 " .. st.body.water_deficit .. "）")
	T.eq(st.wake, "喝光了水囊裡的水，還是渴；水囊空了", "渴不渴照喝完時的身體講")
end)

case("喝水被打斷：已經喝下去的算數，沒喝到的沒有", function()
	local st = drink_fake(3)
	run_busy(st, 1, 60) -- 喝了 60 模擬秒
	T.eq(st.act.kind, "busy", "還在喝")
	T.check(math.abs(st.body.water_deficit - 2.4) < 1e-9, "60 秒喝下 0.6 L（缺水剩 " .. st.body.water_deficit .. "）")
	st.act = { kind = "idle" } -- 被打斷（頭浸到水裡、換了別的事）：動作被換掉，之後不再推它
	run_busy(st, 1)
	T.check(math.abs(st.body.water_deficit - 2.4) < 1e-9, "打斷後不再多喝")
	T.eq(st.wake, nil, "沒有喝完的回報")
	T.eq(st.held[1].name, "island_items:waterskin_empty", "水囊已經倒空（沒喝完的算灑了）")
end)

case("喝水在各倍速：一步多長都喝一樣多、花一樣久", function()
	-- 慢檔一小步不到 1 模擬秒；快檔切成每步最多 1 秒（QUANTUM_S）；伺服器卡頓時每步會拉長（MAX_SUBSTEPS）
	for _, dt in ipairs({ 0.18, 1, 3.6, 7, 50 }) do
		local st = drink_fake(3)
		local t = run_busy(st, dt)
		T.check(t >= 180 - 1e-9 and t < 180 + dt, ("一步 %s 秒：180 秒喝完（推了 %s 秒）"):format(dt, t))
		T.check(math.abs(st.body.water_deficit - 1.2) < 1e-9, ("一步 %s 秒：喝下 1.8 L（缺水剩 %s）"):format(dt, st.body.water_deficit))
		T.eq(st.wake, "喝光了水囊裡的水，還是渴；水囊空了", "一步 " .. dt .. " 秒的回報")
		-- 推到一半：喝下去的量只看過了幾秒，不看一步多長
		local half = drink_fake(3)
		run_busy(half, dt, 90)
		T.check(math.abs(half.body.water_deficit - 2.1) < 1e-9, ("一步 %s 秒：90 秒喝下 0.9 L（缺水剩 %s）"):format(dt, half.body.water_deficit))
	end
end)

case("對象指名：要做的東西沒有做法，不會把提到的材料當成品", function()
	local st = fake({ { name = "island_items:cloth", count = 1 }, { name = "island_items:rope", count = 1 },
		{ name = "island_items:bamboo_pole", count = 4 } })
	for _, t in ipairs({ "水囊（空）：用布、繩子", "水囊（空）：用身上的竹竿和繩子試做", "用身上的布和繩子做水囊", "水囊（空）" }) do
		st.act = { kind = "idle" }
		st.wake = nil
		island_actors.do_craft(st, t)
		T.eq(st.act.done_wake, "弄了半天，不成個樣子", "「" .. t .. "」是試做（得到 " .. tostring(st.wake) .. "）")
	end
end)

case("對象指名：加工的成品照最先出現的配方名稱認，材料段、說明文字不算", function()
	local function id(t)
		local r = island_actors.craft_recipe(t)
		return r and r.id or r
	end
	T.eq(id("石斧：綁上木柄"), "stone_axe", "石斧：綁上木柄＝石斧")
	T.eq(id("把竹竿削尖"), "sharp_bamboo", "只點到材料＝那一條")
	T.eq(id("把稻穀舂成米"), "hull_rice", "舂成米")
	T.eq(id("熟鹿肉（一塊）"), "roast_venison", "成品的全名也認")
	T.eq(id("用纖維搓繩"), "twine_fiber", "材料段之後的是成品")
	T.eq(id("竹牆片，放北邊"), "bamboo_wall", "竹牆片")
	T.eq(id("用竹竿和繩子做竹籬"), "bamboo_fence", "「做」後面寫的是成品")
	T.eq(id("漁網"), false, "沒有做法的東西＝試做")
	T.eq(id("繩子和布做水囊"), false, "「做」後面的水囊沒有做法")
	T.eq(id("把石頭磨成鏡子"), nil, "一樣也認不出來")
end)

case("對象指名：名字互相包住時挑對的、指名了卻沒有就說沒有", function()
	local held = fake({ { name = "island_items:waterskin_full", count = 1 }, { name = "island_items:waterskin_empty", count = 1 },
		{ name = "island_items:venison_raw", count = 2 } })
	T.eq(island_actors.pick_held(held, "水囊（空）"), "island_items:waterskin_empty", "水囊（空）")
	T.eq(island_actors.pick_held(held, "水囊（滿）"), "island_items:waterskin_full", "水囊（滿）")
	T.eq(island_actors.pick_held(held, "水囊"), "island_items:waterskin_full", "只寫水囊：照身上的先後")
	T.eq(island_actors.pick_held(held, "鹿肉"), "island_items:venison_raw", "只寫一部分")
	local got, named = island_actors.pick_held(held, "熟鹿肉")
	T.check(got == nil and named == "熟鹿肉", "熟鹿肉不會認成生鹿肉：" .. tostring(got))
	got, named = island_actors.pick_held(held, "拿那個東西")
	T.check(got == nil and named == nil, "一樣也認不出來")
	-- 統稱只在沒有正式叫法對得上時才算；被更長的名字包住的不算
	local trees = { { key = "coconut", names = { "椰子", "椰子樹" }, loose = { "果" } },
		{ key = "wild", names = { "野果", "九芎" }, loose = { "果" } } }
	local i, n = island_actors.pick_named("摘野果", trees, { "coconut" })
	T.check(i == nil and n == "野果", "附近只有椰子樹時「野果」不會摘到椰子")
	T.eq(island_actors.pick_named("摘果子", trees, { "coconut", "wild" }), 1, "統稱：最近的")
	T.eq(island_actors.pick_named("九芎上的野果", trees, { "coconut", "wild" }), 2, "說明文字裡的樹名")
	local beasts = { { key = "pig", names = { "豬" } }, { key = "boar", names = { "山豬" }, loose = { "豬" } } }
	i, n = island_actors.pick_named("山豬", beasts, { "pig" })
	T.check(i == nil and n == "山豬", "指名山豬不會打到豬")
	T.eq(island_actors.pick_named("豬", beasts, { "boar", "pig" }), 2, "豬＝豬")
	-- 喝：要寫出「水囊」才算指名水囊（喝水的「水」不算）
	local skins = { "island_items:waterskin_full", "island_items:waterskin_empty" }
	local function names_skin(t)
		return island_actors.pick_named(t, island_actors.entries_of(skins), skins,
			{ strict = true, extra = island_actors.item_vocab() }) ~= nil
	end
	T.check(names_skin("喝水囊裡的水"), "喝水囊裡的水＝水囊")
	T.check(not names_skin("水"), "喝水不算指名水囊")
	T.check(not names_skin("溪水"), "溪水不算指名水囊")
	-- 生火：指名的柴
	local st = fake({ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 1 },
		{ name = "island_items:bamboo_pole", count = 1 } })
	island_actors.do_start_fire(st, "竹竿")
	T.check(st.act.kind == "busy", "有竹竿就開始生火")
	st.held[3] = nil
	st.act = { kind = "idle" }
	island_actors.do_start_fire(st, "竹竿")
	T.eq(st.wake, "身上沒有竹竿", "沒有指名的柴就照實說，不改燒枝柴")
	-- 吃：身上的東西不能吃
	local st2 = fake({ { name = "island_items:rice", count = 1 } })
	island_actors.do_eat(st2, "米")
	T.eq(st2.wake, "米不能直接吃", "身上有米，但米不是能直接吃的")
end)

case("遺體：階段照死後天數；叫法照認不認識與階段；身體的樣子只有新鮮時看得出來", function()
	local function id(days)
		return island_remains.stage_at(days).id
	end
	T.eq(id(0), "fresh", "剛死")
	T.eq(id(1.9), "fresh", "不到兩天")
	T.eq(id(2), "decay", "第二天起")
	T.eq(id(39.9), "decay", "四十天內")
	T.eq(id(40), "bones", "第四十天起")
	T.eq(id(4000), "bones", "之後一直是白骨")
	local fresh, decay, bones = island_remains.stage_at(0), island_remains.stage_at(5), island_remains.stage_at(50)
	local rec = { sex = "男", age = 27, looks = "瘦得皮包骨" }
	local function d(...)
		local name, note, recognized = island_remains.describe(...)
		return name .. "｜" .. tostring(note) .. "｜" .. tostring(recognized)
	end
	T.eq(d(rec, fresh, "陳石", false), "陳石的遺體｜瘦得皮包骨｜true", "新鮮、認識")
	T.eq(d(rec, fresh, nil, false), "一具男人的遺體｜年約 30 歲，瘦得皮包骨｜false", "新鮮、不認識")
	T.eq(d(rec, decay, "陳石", false), "陳石的遺體｜已經腐爛｜true", "腐爛、認識")
	T.eq(d(rec, decay, nil, false), "一具大人的遺體｜已經腐爛，面目認不出來｜false", "腐爛、不認識")
	T.eq(d(rec, bones, "陳石", false), "一具大人的骨骸｜nil｜false", "白骨、認識但沒看過")
	T.eq(d(rec, bones, "陳石", true), "陳石的骨骸｜nil｜true", "白骨、之前認出來過")
	T.eq(d({ sex = "女", age = 9 }, fresh, nil, false), "一具女孩的遺體｜nil｜false", "孩子")
	T.eq(d({ sex = "女", age = 9 }, bones, nil, false), "一具孩子的骨骸｜nil｜false", "孩子的骨骸")
	T.eq(d({}, fresh, nil, false), "一具遺體｜nil｜false", "什麼都不知道的")
	-- 身體的樣子：活人與遺體用同一組門檻，講法不同
	local b = island_body.new(60, 30)
	T.eq(island_body.looks(b, true), nil, "沒事的身體看不出什麼")
	b.water_deficit = 60 * 0.02 * 1.5
	b.reserve = b.cap * 0.1
	b.fatigue = 0.9
	T.eq(island_body.looks(b), "很渴、餓得沒力、很疲倦", "活人")
	T.eq(island_body.looks(b, true), "嘴唇乾裂、眼窩凹陷、瘦得皮包骨", "遺體")
end)

-- ------------------------------------------------------------------
-- 打與受傷（SPEC §3.5.1 拿來打、§4.1 受傷與失血；D40）
-- ------------------------------------------------------------------
case("拿來打：每樣拿得起來的東西都有屬性（硬的有長度、軟的列在軟的那張表），傷害由屬性算", function()
	local n = 0
	for name in pairs(island_items.KG) do
		local props, known = island_items.strike_props(name)
		T.check(known, name .. " 沒有填拿來打的屬性（STRIKE 或 SOFT）")
		if props then
			n = n + 1
			T.check(props.len and props.len >= 0 and props.kg > 0, name .. " 的長度與重量")
		end
	end
	T.check(n >= 20, "硬的東西有 " .. n .. " 種")
	local function dmg(name)
		local d, kinds = island_body.strike_of(name and island_items.strike_props("island_items:" .. name))
		return d, table.concat(kinds, "+")
	end
	local bare, bk = dmg(nil)
	local knife, kk = dmg("knife")
	local axe, ak = dmg("axe")
	local sword, sk = dmg("stone_sword")
	local spear, pk = dmg("sharp_bamboo")
	local log, lk = dmg("log")
	core.log("action", ("[selftest] 　一下的傷：徒手 %.2f、刀 %.2f、斧頭 %.2f、石劍 %.2f、削尖的竹竿 %.2f、原木 %.2f、石塊 %.2f")
		:format(bare, knife, axe, sword, spear, log, (dmg("stone"))))
	T.eq(bk, "blunt", "徒手是鈍傷")
	T.eq(kk, "cut+stab", "刀有刃有尖")
	T.eq(ak, "cut", "斧頭是砍")
	T.eq(pk, "stab", "削尖的竹竿是刺")
	T.eq(lk, "blunt", "原木是鈍的")
	T.eq(sk, "cut+stab", "石劍有刃有尖")
	-- 對上原本打動物的數字：徒手 0.4、刀 1.0
	T.check(math.abs(bare - 0.4) < 0.03, "徒手約 0.4：" .. bare)
	T.check(math.abs(knife - 1.0) < 0.05, "刀約 1.0：" .. knife)
	T.check(log > bare and log < axe, "原木比徒手重、比不上有刃的")
	-- 利度（Ken：「重點不是重不重，是劍利」）：劍 ＞ 斧 ＞ 農具；同一種東西鐵的比石的利
	local stone_axe, hoe = dmg("stone_axe"), dmg("hoe")
	T.check(sword > axe and axe > stone_axe and stone_axe > hoe, ("劍 %.2f ＞ 斧 %.2f ＞ 石斧 %.2f ＞ 鋤頭 %.2f")
		:format(sword, axe, stone_axe, hoe))
	for name, s in pairs(island_items.STRIKE) do
		if s.edge or s.point then
			T.check(s.sharp and s.sharp > 0 and s.sharp <= 1, name .. " 有刃或有尖，要填利度")
			T.check(island_body.strike_of(island_items.strike_props(name)) <= sword, name .. " 不會比劍傷得重")
		else
			T.eq(s.sharp, nil, name .. " 是鈍的，沒有利度")
		end
	end
	local S = island_items.STRIKE
	T.check(S["island_items:stone_sword"].sharp > S["island_items:knife"].sharp
		and S["island_items:knife"].sharp > S["island_items:axe"].sharp
		and S["island_items:axe"].sharp > S["island_items:stone_axe"].sharp
		and S["island_items:stone_axe"].sharp > S["island_items:hoe"].sharp, "利度：劍、刀、斧、石斧、鋤頭")
	-- 打幾下（times 欄）
	T.eq(island_actors.parse_times(nil), 1, "沒寫＝一下")
	T.eq(island_actors.parse_times(""), 1, "空的＝一下")
	T.eq(island_actors.parse_times("3"), 3, "數字")
	T.eq(island_actors.parse_times("三下"), 3, "國字")
	T.eq(island_actors.parse_times("打到倒下"), math.huge, "打到倒下")
	T.eq(island_actors.parse_times("用力"), nil, "看不出幾下")
	T.eq(island_actors.parse_times("0"), nil, "零下不算")
	-- 軟的東西跟徒手一樣
	T.eq(island_items.strike_props("island_items:cloth"), nil, "布是軟的")
	T.check(island_items.strike_line("island_items:axe"):find("有刃", 1, true), "通則講得出斧頭有刃")
	-- 通則不給武器排行：只講類別，不講力道
	for name in pairs(island_items.KG) do
		local line = island_items.strike_line(name)
		T.check(not line or not (line:find("倍", 1, true) or line:find("力道", 1, true)), name .. " 的通則不講力道：" .. tostring(line))
	end
	T.eq(island_items.strike_line("island_items:cloth"), nil, "軟的東西通則不講")
end)

case("受傷：打中哪裡、傷幾成由固定的亂數決定；傷到六成倒下、到頂死；受得了多少照體重算", function()
	local function body(kg)
		return { weight = kg }
	end
	-- 受得了多少：對上原本每種動物幾下倒的數字
	for _, c in ipairs({ { 1.5, 1 }, { 50, 5 }, { 350, 12 } }) do
		local cap = island_body.capacity(body(c[1]))
		T.check(math.abs(cap - c[2]) / c[2] < 0.1, c[1] .. " 公斤受得了 " .. cap)
	end
	local b = body(60)
	local knife = island_items.strike_props("island_items:knife")
	-- r1=0.3＝打中身上；r2=0.9＝砍；r3=0.99＝沒傷到大血管
	local w = island_body.hit(b, knife, 0.3, 0.9, 0.99, { id = 7, name = "甲", with = "刀" })
	T.eq(w.part, "torso", "打中身上")
	T.eq(w.kind, "cut", "砍傷")
	T.check(w.bleed and w.bleed > 0 and not w.major, "在流血、不是大血管")
	T.eq(island_body.hit(body(60), knife, 0.01, 0.1, 0.99).kind, "stab", "r2 小＝刺")
	T.eq(island_body.hit(body(60), knife, 0.01, 0.1, 0.99).part, "head", "r1 小＝打中頭")
	local head = island_body.hit(body(60), nil, 0.01, 0.5, 0.5)
	local arm = island_body.hit(body(60), nil, 0.7, 0.5, 0.5)
	T.eq(head.kind, "blunt", "徒手是鈍傷")
	T.eq(head.bleed, nil, "鈍傷不流血")
	T.check(head.dmg > arm.dmg * 3.9, "打在頭上是打在手臂上的四倍")
	T.check(island_body.conscious(b), "一刀還站著")
	-- 一刀一刀砍在身上：先倒下、再死
	local n, down_at, cause = 1, nil, nil
	while not cause do
		n = n + 1
		_, cause = island_body.hit(b, knife, 0.3, 0.9, 0.99)
		if not down_at and not island_body.conscious(b) then
			down_at = n
		end
	end
	T.eq(cause, "傷重", "傷到頂：死因")
	T.check(down_at and down_at < n, ("第 %d 刀倒下、第 %d 刀死"):format(down_at or -1, n))
	T.eq(n, math.ceil(island_body.capacity(body(60)) / w.dmg0), "幾刀死＝受得了的除以一刀的傷")
end)

case("失血：淺的傷口血自己止；傷到大血管約一刻鐘昏倒、接著死；流掉的血慢慢補回來、補的時候缺水", function()
	local I = island_body.INJURY
	local knife = island_items.strike_props("island_items:knife")
	local STEP_H = 10 / 3600
	-- 一刀、沒傷到大血管：流一陣子就止住，失血不到兩成
	local b = { weight = 60, water_deficit = 0 }
	island_body.hit(b, knife, 0.3, 0.9, 0.99)
	local mins = 0
	while island_body.bleeding(b) > 0 do
		T.eq(island_body.injury_step(b, STEP_H), nil, "沒死")
		mins = mins + 1 / 6
	end
	local frac = island_body.blood_frac(b)
	core.log("action", ("[selftest] 　一刀（沒傷到大血管）：流了 %.0f 分鐘止住，失血 %.0f%%"):format(mins, frac * 100))
	T.check(frac > 0.03 and frac < I.dizzy_frac, "失血 " .. frac)
	T.check(mins > 20 and mins < 180, "流了 " .. mins .. " 分鐘")
	-- 血補回來：補的是水
	local lost = b.blood_lost + b.water_deficit -- 血止住的那一步已經開始補了
	for _ = 1, 6 * 24 do
		island_body.injury_step(b, 1 / 6)
	end
	T.check(b.blood_lost < lost, "一天後血補回來一些")
	T.check(b.water_deficit > 0.3 and math.abs(b.water_deficit - (lost - b.blood_lost)) < 1e-6, "補多少血就多缺多少水")
	for _ = 1, 24 * (I.heal_days + 1) do
		island_body.injury_step(b, 1)
	end
	T.eq(#b.wounds, 0, "三個星期後傷好了")
	T.eq(island_body.injury_factor(b), 1, "好了就不再慢")

	-- 傷到大血管（r3=0）：止不住
	b = { weight = 60 }
	local w = island_body.hit(b, knife, 0.3, 0.9, 0)
	T.check(w.major, "傷到大血管")
	local t, dizzy, weak, faint, cause = 0, nil, nil, nil, nil
	while not cause do
		cause = island_body.injury_step(b, STEP_H)
		t = t + 1 / 6
		local f = island_body.blood_frac(b)
		dizzy = dizzy or (f >= I.dizzy_frac and t)
		weak = weak or (f >= I.weak_frac and t)
		faint = faint or (not island_body.conscious(b) and t)
		T.check(t < 120, "兩個小時內會死")
	end
	core.log("action", ("[selftest] 　傷到大血管（60 公斤）：%.0f 分鐘頭暈、%.0f 分鐘站不穩、%.0f 分鐘昏倒、%.0f 分鐘死")
		:format(dizzy, weak, faint, t))
	T.eq(cause, "失血", "死因")
	T.check(dizzy < weak and weak < faint and faint < t, "先頭暈、再站不穩、再昏倒、再死")
	T.check(faint > 8 and faint < 20 and t > 10 and t < 25, "時間線：昏倒 " .. faint .. "、死 " .. t)
	-- 感覺與外表
	b = island_body.new(60, 30)
	island_body.hit(b, knife, 0.7, 0.9, 0.99)
	local feel = table.concat(island_body.feelings(b), "｜")
	T.check(feel:find("手臂有點痛（", 1, true) and feel:find("傷口在流血", 1, true), "感覺：" .. feel)
	T.eq(island_body.looks(b), "受了傷、在流血", "看得出受了傷、在流血")
	island_body.hit(b, knife, 0.3, 0.9, 0.99)
	T.check(island_body.stamina_factor(b) < 0.95, "痛讓人變慢")
	T.eq(island_body.looks(b, true), "身上有利器砍的傷口", "遺體上看得出是利器砍的")
	b.blood_lost = 0.2 * 0.07 * 60
	T.check(island_body.looks(b, true):find("流了很多血", 1, true), "遺體上看得出流了很多血")
	feel = table.concat(island_body.feelings(b), "｜")
	T.check(feel:find("頭暈、心跳得很快（", 1, true), "失血兩成的感覺：" .. feel)
end)

case("止血：按住一陣子，一般的傷口血就止了；手腳的大血管徒手按一成、用布五成止得住；頭和身上的壓不住；按著的時候流得少", function()
	local I = island_body.INJURY
	local knife = island_items.strike_props("island_items:knife")
	local function looks(x)
		return table.concat(island_body.injury_looks(x), "、")
	end
	-- 一般的傷口：按完就止
	local b = { weight = 60 }
	island_body.hit(b, knife, 0.7, 0.9, 0.99)
	T.check(island_body.bleeding(b) > 0, "在流血")
	T.eq(island_body.press_done(b, "hand", 0.5), "stopped", "徒手按：止住了")
	T.eq(island_body.bleeding(b), 0, "不流了")
	T.eq(looks(b), "受了傷", "徒手按的看不出包了布")
	T.eq(island_body.press_done(b, "hand", 0.5), nil, "沒在流血：沒有東西可按")
	-- 手臂的大血管（r1=0.7＝手臂、r3=0＝大血管）
	local function limb()
		local x = { weight = 60 }
		T.check(island_body.hit(x, knife, 0.7, 0.9, 0).major, "傷到大血管")
		return x
	end
	local function tally(how)
		local ok, n = 0, 200
		for i = 1, n do
			local x = limb()
			if island_body.press_done(x, how, (i - 0.5) / n) == "less" then
				ok = ok + 1
				T.check(not x.wounds[1].major and x.wounds[1].bleed < I.major_l_min, "止住的變成會自己止的")
			else
				T.check(x.wounds[1].major, "沒止住的還是大血管")
			end
		end
		return ok / n
	end
	local hand, cloth = tally("hand"), tally("cloth")
	core.log("action", ("[selftest] 　手腳大血管止得住的比例：徒手 %.0f%%、用布 %.0f%%"):format(hand * 100, cloth * 100))
	T.check(math.abs(hand - I.press.hand.limb_p) < 0.02, "徒手：" .. hand)
	T.check(math.abs(cloth - I.press.cloth.limb_p) < 0.02, "用布：" .. cloth)
	-- 止住之後：血自己慢慢止，人活下來
	b = limb()
	T.eq(island_body.press_done(b, "cloth", 0.5), "less", "用布包：大血管的止住了，還在慢慢流")
	T.check(looks(b):find("傷口包著布", 1, true), "看得出包著布：" .. looks(b))
	for _ = 1, 6 * 24 do
		T.eq(island_body.injury_step(b, 1 / 6), nil, "沒死")
	end
	T.eq(island_body.bleeding(b), 0, "一天後血止了")
	T.check(island_body.blood_frac(b) < I.dizzy_frac, "失血不到頭暈那條線：" .. island_body.blood_frac(b))
	-- 身上的大血管（r1=0.3＝身上）：壓不住
	for _, how in ipairs({ "hand", "cloth" }) do
		b = { weight = 60 }
		island_body.hit(b, knife, 0.3, 0.9, 0)
		T.eq(island_body.press_done(b, how, 0.0), "still", how .. "：身上的大血管壓不住")
		T.eq(island_body.bleeding(b), I.major_l_min, "照舊在流")
	end
	-- 按著的那段時間流得少
	local free, held = limb(), limb()
	held.press = { by = 1, how = "cloth" }
	island_body.injury_step(free, 1 / 6)
	island_body.injury_step(held, 1 / 6)
	T.check(math.abs(held.blood_lost - free.blood_lost * I.press.cloth.flow) < 1e-9, "用布按著：流掉的是沒按的三成")
	-- 每一種能包傷口的東西都是拿得起來的軟東西
	for name in pairs(island_items.DRESSING) do
		T.check(island_items.KG[name] and island_items.SOFT[name], name .. " 是拿得起來的軟東西")
	end
end)

case("端水：灑不灑的表蓋住每一個動作和每一種移動方式；端著走的速度、爬高落下的門檻是表上的數字", function()
	local C = island_items.CARRY
	-- 大腦能下的每一個動作（brain/action_schema.json 的 action 列舉）都要有一筆
	for _, act in ipairs({ "walk", "chop_tree", "pick_up", "put_down", "drink", "fill_waterskin", "eat", "start_fire",
		"cook_rice", "attack", "dig", "place", "open", "close", "till", "sow", "harvest", "fish", "craft", "speak",
		"sleep", "rest", "observe", "gather", "give" }) do
		local e = C.by[act]
		T.check(e and type(e.spill) == "boolean" and e.zh and e.zh ~= "", "表上有這個動作：" .. act)
	end
	for _, id in ipairs({ "walk", "wade", "swim", "climb", "fall", "dismantle" }) do
		T.check(C.by[id], "表上有這一筆：" .. id)
	end
	T.eq(C.by.walk.spill, false, "走路不灑")
	T.eq(C.by.craft.spill, false, "加工（燒開水）不灑")
	T.eq(C.by.cook_rice.spill, false, "煮飯不灑")
	for _, id in ipairs({ "swim", "climb", "fall", "attack", "chop_tree", "sleep" }) do
		T.eq(C.by[id].spill, true, "會灑：" .. id)
	end
	T.eq(C.walk_factor, 0.5, "端著走是平常的五成（Santhiranayagam 等 2015）")
	T.eq(C.step_m, 1.5, "一步高低差超過 1.5 m 算爬高、落下")
end)

case("飯與粥：一斤米照鍋裡的水量煮成飯、稠粥、粥；總熱量都是 2,100 大卡，粥每碗多出來的水加起來＝多放的水", function()
	local function r(l)
		local x = island_items.cook_result(l)
		return x and (x.zh .. x.n)
	end
	T.eq(r(0.5), nil, "不到 1 公升煮不了")
	T.eq(r(1), "飯3", "1 公升：飯")
	T.eq(r(2), "飯3", "2 公升（體積比 1：2.8，靠飯這一邊）：還是飯")
	T.eq(r(3), "稠粥6", "3 公升：稠粥")
	T.eq(r(4), "粥8", "4 公升：粥")
	local food = {}
	for _, f in ipairs(island_items.FOOD) do
		food[f.name] = f
	end
	T.eq(island_items.FOOD[1].name, "island_items:cooked_rice", "沒指名還是先吃飯")
	for _, x in ipairs(island_items.COOK_RICE) do
		local f = food[x.product]
		T.check(f and core.registered_items[x.product], "是能吃的物品：" .. x.product)
		T.check(math.abs(f.kcal * x.n - 2100) < 1e-6, "總熱量不變：" .. x.zh)
		T.check(math.abs((f.water_l or 0) * x.n - (x.min_l - island_items.COOK_WATER_L)) < 1e-6, "多放的水都在碗裡：" .. x.zh)
		T.check(not f.water_l or f.water_boiled, "粥裡的水是煮開過的：" .. x.zh)
		T.check(island_items.USE[x.product] or x.product == "island_items:cooked_rice", "有用法：" .. x.product)
	end
	T.check(math.abs(island_items.kg("island_items:congee_thick") - 0.6) < 1e-9, "稠粥一碗 0.6 公斤")
	T.check(math.abs(island_items.kg("island_items:congee") - 0.575) < 1e-9, "粥一碗 0.575 公斤")
end)

-- 勞動強度（SPEC §4.1「勞動強度」表、§4.3 動作表「強度」欄）。
-- 2027-01-01 實局：歇著、張望、等大腦回覆都被當成勞動算（動作狀態是 busy 就一律算「勞動」），
-- 倖存者一直「肚子餓、非常疲倦」
case("勞動強度：歇著恢復疲勞、比睡覺慢；站著等、張望不算勞動；每一級燒的熱量照代謝倍數", function()
	local E = island_body.EFFORT
	local function hour(level, fatigue, pressure)
		local b = island_body.new(60, 30)
		b.fatigue, b.sleep_pressure = fatigue, pressure
		local r0 = b.reserve
		island_body.tick(b, level, 1)
		return r0 - b.reserve, b.fatigue - fatigue, b
	end
	local bmr_h = island_body.CFG.bmr_kcal_per_kg * 60 / 24
	for level, e in pairs(E) do
		local kcal = hour(level, 0.5, 0.3)
		T.check(math.abs(kcal - bmr_h * e.par) < 1e-6, level .. "：一小時燒基礎代謝 × " .. e.par .. "（" .. kcal .. "）")
	end
	T.check(E.sleep.par < E.rest.par and E.rest.par < E.still.par and E.still.par < E.light.par
		and E.light.par < E.moderate.par and E.moderate.par < E.heavy.par, "代謝倍數照級別由低到高")
	-- 做了一陣活（疲勞 0.6，其中睡眠壓力 0.3）之後歇一小時：疲勞下降，但比睡一小時降得少
	local _, d_rest = hour("rest", 0.6, 0.3)
	local _, d_sleep = hour("sleep", 0.6, 0.3)
	local _, d_still = hour("still", 0.6, 0.3)
	local _, d_work = hour("moderate", 0.6, 0.3)
	T.check(d_rest < 0, "歇著疲勞下降（" .. d_rest .. "）")
	T.check(d_sleep < d_rest, "睡覺降得比歇著多（睡 " .. d_sleep .. "、歇 " .. d_rest .. "）")
	T.check(d_still > 0 and d_still < d_work, "站著不做事只漲睡眠壓力，比勞動少（" .. d_still .. "、" .. d_work .. "）")
	-- 歇著降到睡眠壓力為止，不會更低；只剩睡眠壓力的人歇著跟站著一樣慢慢漲
	local _, _, b = hour("rest", 0.32, 0.3)
	T.check(math.abs(b.fatigue - b.sleep_pressure) < 1e-9 and b.fatigue > 0.3, "歇著降不到睡眠壓力以下（" .. b.fatigue .. "）")
	local _, d_floor = hour("rest", 0.3, 0.3)
	T.check(math.abs(d_floor - d_still) < 1e-9, "只剩睡眠壓力：歇著跟站著漲得一樣（" .. d_floor .. "）")
end)

case("勞動強度：只歇著不睡，照樣越來越睏（每個人都需要睡）；睡一覺才消得掉", function()
	local b = island_body.new(60, 30)
	for _ = 1, 48 do
		island_body.tick(b, "rest", 1)
		b.water_deficit, b.reserve = 0, b.cap * 0.8
	end
	T.check(b.fatigue > 0.9, "兩天只歇不睡：睏得快睜不開眼（" .. b.fatigue .. "）")
	for _ = 1, 10 do
		island_body.tick(b, "sleep", 1)
	end
	T.check(b.fatigue < 0.1 and b.sleep_pressure <= b.fatigue, "睡十小時全黑：睡飽了（" .. b.fatigue .. "）")
	-- 這一欄之前的存檔沒有睡眠壓力：照樣算得下去
	local old = island_body.new(60, 30)
	old.sleep_pressure = nil
	island_body.tick(old, "rest", 1)
	T.check(old.sleep_pressure and old.fatigue >= old.sleep_pressure, "舊存檔沒有睡眠壓力也算得下去")
end)

case("勞動強度：每個動作都寫了強度；歇著、張望、等大腦回覆不是勞動", function()
	local E = island_actors.EFFORT
	for act, level in pairs(E) do
		T.check(island_body.EFFORT[level], "動作 " .. act .. " 的強度 " .. tostring(level) .. " 是身體認得的級別")
	end
	T.eq(E.rest, "rest", "歇一會＝坐著歇")
	T.eq(E.observe, "still", "張望＝站著")
	T.eq(E.think, "still", "等大腦回覆＝站著想事情")
	T.eq(E.speak, "still", "說話＝站著")
	T.eq(E.sleep, "sleep", "睡覺")
	for _, r in ipairs(island_items.RECIPES) do
		T.check(r.effort == nil or island_body.EFFORT[r.effort], "配方 " .. r.id .. " 的強度是身體認得的級別")
	end
	-- 沒在動作上寫強度的狀態照狀態本身；在水裡走＝划水
	local function of(act, in_water)
		return island_actors.effort_of({ act = act, in_water = in_water })
	end
	T.eq(of({ kind = "idle" }), "still", "手上的事剛做完、等下一步：站著")
	T.eq(of({ kind = "walk" }), E.walk, "走路")
	T.eq(of({ kind = "walk" }, true), E.swim, "在水裡走＝划水")
	T.eq(of({ kind = "work", effort = E.sow }, true), E.sow, "站在水裡做的活照那件活，不當成划水")
	T.eq(of({ kind = "chop" }), E.chop_tree, "砍樹")
	T.eq(of({ kind = "hunt" }), E.hunt, "追獵")
	T.eq(of({ kind = "sleep" }), "sleep", "睡著")
	T.eq(of({ kind = "busy", effort = E.rest }), "rest", "寫在動作上的強度優先")
	-- 原始碼裡每一個「做一段時間」的動作（busy、work）都要寫強度：漏寫的會被照站著算，
	-- 以前就是這樣把歇著、等大腦回覆全算成勞動
	local files = { "island_actors/actions.lua", "island_actors/perceive.lua", "island_actors/gather.lua",
		"island_actors/init.lua", "island_actors/aid.lua", "island_actors/fight.lua", "island_brain/init.lua" }
	local found, marks = 0, {}
	for _, f in ipairs(files) do
		local mod, rel = f:match("^([^/]+)/(.+)$")
		local fh = assert(io.open(core.get_modpath(mod) .. "/" .. rel, "r"))
		local n = 0
		for line in fh:lines() do
			n = n + 1
			if line:find('kind = "busy"', 1, true) or line:find('kind = "work"', 1, true) then
				found = found + 1
				T.check(line:find("effort = ", 1, true), f .. ":" .. n .. " 做一段時間的動作沒寫強度")
			end
			for key in line:gmatch("EFFORT%.([%w_]+)") do
				marks[key] = true
			end
		end
		fh:close()
	end
	T.check(found >= 30, "找得到這些動作（" .. found .. " 處）")
	for _, key in ipairs({ "rest", "observe", "think", "speak", "eat", "wait" }) do
		T.check(marks[key], "有動作用到 EFFORT." .. key)
	end
end)

case("不認識的人看得出什麼：性別與大概年紀，孩子不講歲數；活人與遺體同一套（SPEC §4.2）", function()
	local k, a = island_actors.looks_of("男", 31)
	T.eq(k, "男人", "成年男的")
	T.eq(a, "年約 30 歲", "年紀四捨五入到十歲")
	k, a = island_actors.looks_of("女", 8)
	T.eq(k, "女孩", "孩子")
	T.eq(a, nil, "孩子不講歲數")
	k, a = island_actors.looks_of(nil, 40)
	T.eq(k, "大人", "臉看不出來：只分大人孩子")
	T.eq(a, nil, "也看不出年紀")
	local name, note = island_remains.describe({ sex = "女", age = 46 }, island_remains.STAGES[1], nil, false)
	T.eq(name, "一具女人的遺體", "遺體用同一套叫法")
	T.eq(note, "年約 50 歲", "遺體的年紀同一套算法")
end)

case("藤條的用法講的是真的做法：兩條做成一條繩子（原本寫「可以當繩子用」，配方卻不收藤條）", function()
	local use = island_items.USE["island_items:rattan"]
	T.check(use and not use:find("可以當繩子用", 1, true), "不說可以直接當繩子：" .. tostring(use))
	local found
	for _, r in ipairs(island_items.RECIPES) do
		if r.product == "island_items:rope" and r.ingredients["island_items:rattan"] then
			found = r
		end
	end
	T.check(found and found.ingredients["island_items:rattan"] == 2, "藤條兩條做一條繩子（SPEC §3.5.3）")
end)
