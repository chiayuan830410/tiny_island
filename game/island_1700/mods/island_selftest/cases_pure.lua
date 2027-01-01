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
