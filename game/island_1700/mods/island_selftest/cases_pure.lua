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
		-- 能當兵器的工時制工具要寫揮中一下算多少
		local g = core.registered_items[name].groups or {}
		if w.per == "min" and ((g.weapon or 0) > 0 or (g.axe or 0) > 0) then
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
	T.eq(island_items.wear_cost("island_items:hoe"), 0, "鋤頭不是兵器，沒有揮擊的耗損")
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
	-- 做成構件（方塊）的配方都寫了 salvage
	for _, r in ipairs(island_items.RECIPES) do
		if r.product:find("^island_nodes:") then
			T.check(r.salvage, r.zh .. " 的配方沒寫拆下來得回幾成")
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
	T.check(island_items.USE[pot.full]:find("拿著走動水就灑光", 1, true)
		and island_items.USE[pot.full]:find("倒進空的水囊、竹筒", 1, true), "滿鍋的用法講到會灑、倒得進水囊竹筒")
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if not c.open_top then
			T.check(not island_items.USE[c.full]:find("灑", 1, true), "閉口的容器不會灑：" .. c.zh)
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

case("生水的病原照水源分級（SPEC §4.1）：溪水每公升約 0.003 的發病機率、井水約十分之一、燒開過的與椰子水 0、海水只失水不染病", function()
	local W = island_body.WATER
	T.check(W.well.ill_per_l < W.stream.ill_per_l, "井水比溪水乾淨")
	-- 一人喝一公升，數多少人染上：頻率要對得上資料表裡的機率
	local function rate(source, n, litres)
		local hit = 0
		for i = 1, n do
			local b = island_body.new(60, 30, i)
			island_body.drink(b, litres or 1, source)
			if b.incubate_h > 0 then
				hit = hit + 1
			end
		end
		return hit / n
	end
	local N = 20000
	local stream = rate("stream", N)
	local well = rate("well", N)
	T.check(math.abs(stream - W.stream.ill_per_l) < 0.0012,
		("溪水一公升的發病頻率 %.4f ≈ %.4f"):format(stream, W.stream.ill_per_l))
	T.check(well < stream / 3, ("井水的發病頻率 %.4f 遠低於溪水 %.4f"):format(well, stream))
	T.eq(rate("boiled", 500, 4), 0, "燒開過的水：喝再多都不染病")
	T.eq(rate("nut", 500), 0, "椰子水：不染病")
	-- 海水：不染病，反而淨失水（SPEC 附錄 B）
	local sea = island_body.new(60, 30, 1)
	island_body.drink(sea, 1, "sea")
	T.eq(sea.incubate_h, 0, "海水不染病")
	T.eq(sea.water_deficit, 1.0, "一公升海水淨失水一公升")
end)

case("生水的病原不是陡門檻（SPEC §4.1）：連喝幾十次生溪水也不是一定病，頻率照每公升各自獨立算", function()
	local N, LITRES = 4000, 50
	local hit = 0
	for i = 1, N do
		local b = island_body.new(60, 30, i)
		for _ = 1, LITRES do
			island_body.drink(b, 1, "stream")
		end
		if b.incubate_h > 0 or island_body.sick(b) then
			hit = hit + 1
		end
	end
	local p = island_body.WATER.stream.ill_per_l
	local want = 1 - (1 - p) ^ LITRES
	T.check(math.abs(hit / N - want) < 0.03,
		("連喝 %d 公升溪水，染上的只有 %.3f（算出來是 %.3f），不是人人都病"):format(LITRES, hit / N, want))
end)

case("病程（SPEC §4.1）：喝下生水要兩天以上才發病；吃得飽的人幾天就好，餓到虛弱的人拖著好不了、會病死", function()
	-- 潛伏期：染上的當下不算發病，最短 2 天（附錄 B）
	local b = island_body.new(60, 30, 1)
	T.check(island_body.expose(b, 1.0), "必定染上")
	T.check(not island_body.sick(b), "剛喝下去不算生病")
	T.check(b.incubate_h >= island_body.CFG.incubate_h[1], "潛伏期至少兩天")
	-- 從發病那一刻起算，幾小時後退燒（載量掉回發病線以下）；回傳 天數 或 "死"
	local function course(reserve_frac)
		local body = island_body.new(60, 30, 1)
		island_body.expose(body, 1.0)
		local sick_h = 0
		for _ = 1, 60 * 24 do
			body.reserve, body.fatigue, body.water_deficit = body.cap * reserve_frac, 0, 0
			if island_body.tick(body, "rest", 1) == "感染" then
				return "死"
			end
			if island_body.sick(body) then
				sick_h = sick_h + 1
			elseif sick_h > 0 then
				return sick_h / 24
			end
		end
		return "拖過六十天"
	end
	-- 2027-01-01 之前的存檔讀回來的身體沒有腸胃病那幾個欄位：照樣推得動、喝得了水
	local old = island_body.new(60, 30, 3)
	old.incubate_h, old.sick_h, old.rid, old.draws = nil, nil, nil, nil
	island_body.drink(old, 1, "stream")
	T.eq(island_body.tick(old, "rest", 1), nil, "舊存檔的身體照樣活著")
	local fed = course(0.8)
	T.check(type(fed) == "number" and fed >= 1 and fed <= 7, "吃得飽：病 " .. tostring(fed) .. " 天就好")
	T.eq(course(0.1), "死", "餓到虛弱（免疫 0.2）：同一場病會要了他的命")
end)

case("只喝生水的人一個月病幾次（SPEC §4.1）：溪水一年約兩到五次、井水少一個數量級；病一場幾天、多失幾公升水", function()
	-- 吃得飽、有休息，一天 3 公升全是生水，跑一年；算發病幾次、病幾天、病中多失多少水
	local DAYS, PEOPLE = 360, 12
	local function year(source)
		local bouts, sick_h = 0, 0
		for i = 1, PEOPLE do
			local b = island_body.new(60, 30, i)
			local was = false
			for h = 0, DAYS * 24 - 1 do
				b.reserve, b.fatigue, b.water_deficit = b.cap * 0.8, 0, 0
				if h % 8 == 0 then
					island_body.drink(b, 1, source)
				end
				island_body.tick(b, "rest", 1)
				local now = island_body.sick(b)
				if now then
					sick_h = sick_h + 1
				end
				if now and not was then
					bouts = bouts + 1
				end
				was = now
			end
		end
		return bouts / PEOPLE, bouts > 0 and sick_h / bouts / 24 or 0
	end
	local stream, days = year("stream")
	local CFG = island_body.CFG
	-- 一場病的代價：病中每天多失的水 × 天數；發燒多燒的熱量＝基礎代謝 ×（發燒倍率 − 1）
	local lost = days * CFG.sick_water_l_day
	local extra_kcal = days * CFG.bmr_kcal_per_kg * 60 * 1.3 * (CFG.fever_burn - 1)
	local well = year("well")
	core.log("action", ("[selftest] 　一天 3 公升生水、吃得飽：溪水一年病 %.1f 次（每月 %.2f 次）、一場 %.1f 天、多失 %.1f 公升水、多燒 %.0f 大卡；井水一年 %.2f 次")
		:format(stream, stream / 12, days, lost, extra_kcal, well))
	T.check(stream >= 2 and stream <= 5, ("溪水一年發病 %.1f 次"):format(stream))
	T.check(well < stream / 3, ("井水一年發病 %.2f 次，遠少於溪水"):format(well))
	T.check(days >= 2 and days <= 7, ("一場病 %.1f 天（文獻 2–7 天）"):format(days))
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
	-- 沒指名：照舊，沒有吃的就喝水囊
	island_actors.do_eat(st, "")
	T.eq(st.wake, "喝光了水囊裡的水，口不渴了；水囊空了", "沒指名的預設行為保留")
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
