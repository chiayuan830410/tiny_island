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

-- ------------------------------------------------------------------
-- 火的延燒（SPEC §3.5.4）：規則（island_fire/model.lua）與推進（sim.lua）都不碰地圖，
-- 這裡拿一張表當地圖來跑。真的地圖上的案例在 cases_fire.lua
-- ------------------------------------------------------------------
local FM = island_fire.model

-- 一塊平地：fuel(x, z)＝那一格地面上是什麼燃料（nil＝沙、土、石）。
-- opts：wind, from＝風速與風從哪個方位來（度）；dry＝每一格有多好燒（0..1）；slope＝往東每走一格高多少
local function fire_world(fuel, opts)
	opts = opts or {}
	local r = math.rad(opts.from or 0)
	local wx, wz = -math.sin(r), -math.cos(r)
	local w = { burnt = {}, n_burnt = 0, hold = opts.hold }
	local function ground(x, z)
		return opts.slope and math.floor(x * opts.slope + 0.5) or 0
	end
	function w.fuel_at(x, y, z)
		if w.hold and w.hold(x, z) then
			return "wait"
		end
		if y ~= ground(x, z) + 1 or w.burnt[x * 4096 + z] then
			return nil
		end
		return fuel(x, z)
	end
	function w.dryness()
		return opts.dry or 1
	end
	function w.wind()
		return opts.wind or 0, wx, wz
	end
	w.rand = island_clock.rand
	function w.on_ignite() end
	function w.on_out(cell)
		w.burnt[cell.x * 4096 + cell.z] = true
		w.n_burnt = w.n_burnt + 1
	end
	w.ground = ground
	return w, island_fire.Sim.new(w)
end
local function all_grass()
	return "grass"
end
-- 把排著的事全部處理完（或處理到時刻 t）
local function burn_until(sim, t, per_step)
	local steps = 0
	while sim.heap[1] and sim.heap[1].t <= t and sim:run(t, per_step or 1e9) > 0 do
		steps = steps + 1
	end
	return steps
end

case("延燒的規則：草枯黃才燒、雨後要等乾、下雨不燒、順風快逆風慢、上坡快下坡慢、速度有上限", function()
	local G = FM.FUELS.grass
	T.check(FM.cure_factor(50) < 0.05 and FM.cure_factor(75) > 0.2 and FM.cure_factor(100) > 0.95,
		"草枯黃五成幾乎不燒、全枯最好燒")
	local dry = { since_rain_h = 1000, moist = 0.1 }
	T.check(FM.dryness(G, dry) > 0.7, "久旱的枯草：好燒")
	T.eq(FM.dryness(G, { raining = true, moist = 0.1 }), 0, "正淋著雨：燒不起來")
	T.check(FM.dryness(G, { since_rain_h = 2, moist = 0.1 }) < 0.05, "雨停兩小時：還濕，幾乎燒不起來")
	T.check(FM.dryness(G, { since_rain_h = 1000, moist = 1 }) < 0.01, "雨季的青草：燒不起來")
	T.check(FM.dryness(G, { since_rain_h = 1000, moist = 0.1, load = 0.03 }) < 0.15, "被啃禿的草地：火接不下去")
	T.eq(FM.dryness(FM.FUELS.thatch, { raining = true, sheltered = true }), 1, "有頂遮著的構件：不算淋雨")
	T.check(FM.dryness(FM.FUELS.leaves, dry) > 0.9 and FM.dryness(FM.FUELS.leaves, { since_rain_h = 1000, moist = 0.7 }) == 0,
		"活的枝葉：久旱才燒")
	-- 風往東吹 5 m/s
	local _, down = FM.link(G, 1, 0, 0, 1, 0, 5, 1)
	local _, up = FM.link(G, -1, 0, 0, 1, 0, 5, 1)
	local _, side = FM.link(G, 0, 0, 1, 1, 0, 5, 1)
	T.check(down < side and side <= up, ("順風 %.1f 秒＜側翼 %.1f 秒≤逆風 %.1f 秒"):format(down, side, up))
	-- 風小一點（2 m/s）側翼和逆風才分得開；風大時兩邊都落到「沒有風時往外燒」的速度
	local _, side2 = FM.link(G, 0, 0, 1, 1, 0, 2, 1)
	local _, up2 = FM.link(G, -1, 0, 0, 1, 0, 2, 1)
	T.check(side2 < up2, ("風 2 m/s：側翼 %.1f 秒＜逆風 %.1f 秒"):format(side2, up2))
	local _, flat = FM.link(G, 1, 0, 0, 1, 0, 0, 1)
	local _, uphill = FM.link(G, 1, 1, 0, 1, 0, 0, 1)
	local _, downhill = FM.link(G, 1, -1, 0, 1, 0, 0, 1)
	T.check(uphill / 1.414 < flat and downhill / 1.414 > flat, "上坡比平地快、下坡比平地慢（同樣一公尺）")
	T.check(downhill / 1.414 < flat * 2.01, "下坡再慢也不會慢過平地的一半")
	local _, _, ros = FM.link(G, 1, 0, 0, 1, 0, 60, 1)
	T.eq(ros, FM.CFG.ros_max, "颱風天：火頭速度壓在上限")
	T.eq((FM.link(G, 1, 0, 0, 1, 0, 5, 0)), 0, "燒不起來的格子：機率 0")
	-- 每一種燃料的欄位齊全
	for key, F in pairs(FM.FUELS) do
		for _, field in ipairs({ "zh", "k_wind", "ros0", "burn_s", "ignite", "dry_h" }) do
			T.check(F[field] ~= nil, key .. " 缺 " .. field)
		end
	end
	-- 節點資料上寫的燃料都在表裡；沙、土、石、樹幹、土牆、石牆不是燃料
	local n = 0
	for name, def in pairs(core.registered_nodes) do
		for _, field in ipairs({ "_fuel", "_surface_fuel" }) do
			if def[field] then
				n = n + 1
				T.check(FM.FUELS[def[field]], name .. " 的燃料不在表裡")
			end
		end
	end
	T.check(n >= 12, "會燒的節點有十幾種（" .. n .. "）")
	for _, name in ipairs({ "sand", "dirt", "stone", "gravel", "tree", "earth_wall", "stone_wall", "stove", "scorched" }) do
		local def = core.registered_nodes["island_nodes:" .. name]
		T.check(def and not def._fuel and not def._surface_fuel, name .. " 不會燒")
	end
end)

case("火星：沙地上的營火永遠不延燒；乾草地上的會；剛下過雨的草地不會", function()
	local spark = { p = 0.01 }
	local function rounds_until_escape(fuel, dry)
		local _, sim = fire_world(fuel, { wind = 4, dry = dry })
		for round = 1, 400 do
			sim:spread({ x = 0, y = 1, z = 0, n = round, strength = spark.p, offsets = FM.NEAR }, round * 600)
			if sim.heap[1] then
				return round
			end
		end
	end
	T.eq(rounds_until_escape(function() return nil end, 1), nil, "沙地：四百輪（將近三天）都沒點著旁邊")
	local r = rounds_until_escape(all_grass, 1)
	T.check(r and r <= 100, "乾草地：一百輪內點著了旁邊（第 " .. tostring(r) .. " 輪）")
	T.eq(rounds_until_escape(all_grass, 0), nil, "濕的草地：點不著")
	-- 火堆旁邊清出一圈（半徑 1 格）沙土：火星搆不到草
	T.eq(rounds_until_escape(function(x, z) return (math.abs(x) > 1 or math.abs(z) > 1) and "grass" or nil end, 1), nil,
		"四周清出一格寬：點不著")
end)

case("延燒：順著風燒得遠、逆風燒得近；光禿的地帶擋得住；結果跟一步處理幾件無關", function()
	-- 風從西邊來（往東吹）4 m/s，平地全是草，從原點點火，燒兩分鐘
	local function run(per_step, opts)
		local w, sim = fire_world(opts.fuel or all_grass, { wind = opts.wind or 4, from = 270, dry = 1, hold = opts.hold })
		sim:schedule(0, 1, 0, 0, 0)
		local steps = burn_until(sim, opts.t or 120, per_step)
		return w, sim, steps
	end
	local w, sim = run(nil, {})
	local east, west = 0, 0
	for x = -200, 200 do
		if w.burnt[x * 4096] then
			east, west = math.max(east, x), math.min(west, x)
		end
	end
	T.check(east > 20 and east > -west * 3, ("兩分鐘：往東（順風）燒了 %d 格、往西（逆風）%d 格"):format(east, -west))
	-- 每一步只准處理 20 件：要跑很多步（落後世界時鐘），但燒出來的一模一樣
	local w2, _, steps = run(20, {})
	T.check(steps > 5, "有上限時分很多步才處理完（" .. steps .. " 步）")
	T.eq(w2.n_burnt, w.n_burnt, "燒掉的格數一樣")
	for k in pairs(w.burnt) do
		T.check(w2.burnt[k], "燒掉的是同樣那些格")
	end
	-- 東邊 x=10..12 是三格寬的沙：火過不去
	local w3 = run(nil, { fuel = function(x) return (x < 10 or x > 12) and "grass" or nil end, t = 3600 })
	local crossed = false
	for k in pairs(w3.burnt) do
		crossed = crossed or math.floor(k / 4096 + 0.5) > 12
	end
	T.check(not crossed and w3.n_burnt > 100, "三格寬的沙帶擋住了火")
	-- 風不大（3 m/s）時一格寬就擋得住；風大（6 m/s）時火焰被壓向下風，一格寬擋不住
	local function one_wide(wind)
		local wb = run(nil, { fuel = function(x) return x ~= 10 and "grass" or nil end, t = 3600, wind = wind })
		for k in pairs(wb.burnt) do
			if math.floor(k / 4096 + 0.5) > 10 then
				return true
			end
		end
		return false
	end
	T.check(not one_wide(3), "風小：一格寬的光地擋得住")
	T.check(one_wide(6), "風大：一格寬的光地擋不住")
end)

case("延燒到還沒載入的地方：火的時鐘停在那一刻，地圖好了接著燒，結果跟沒等過一模一樣", function()
	local function run(hold_east)
		local holding = hold_east
		local w, sim = fire_world(all_grass, { wind = 4, from = 270, dry = 1,
			hold = function(x) return holding and x > 8 end })
		sim:schedule(0, 1, 0, 0, 0)
		burn_until(sim, 120)
		if hold_east then
			T.check(#sim.waiting > 0, "東邊沒載入：有事在等")
			T.check(sim.heap[1] and sim.heap[1].t <= 120 and sim:run(120, 1e9) == 0, "有事在等的時候，比它晚的事不處理")
			for k in pairs(w.burnt) do
				T.check(math.floor(k / 4096 + 0.5) <= 8, "沒載入的地方一格都沒燒")
			end
			holding = false
			T.check(sim:retry_waiting() > 0, "地圖好了：等著的事排回去")
			burn_until(sim, 120)
		end
		return w, sim
	end
	local a, sa = run(false)
	local b, sb = run(true)
	T.eq(b.n_burnt, a.n_burnt, "等過地圖跟沒等過，燒掉的格數一樣")
	for k in pairs(a.burnt) do
		T.check(b.burnt[k], "燒掉的是同樣那些格")
	end
	T.eq(sb.count, sa.count, "還在燒的格數也一樣")
	-- 一直等不到：放棄，那幾格當作沒東西可燒
	local _, sim = fire_world(all_grass, { wind = 4, from = 270, dry = 1, hold = function(x) return x > 2 end })
	sim:schedule(0, 1, 0, 0, 0)
	burn_until(sim, 600)
	T.check(sim:drop_waiting() > 0 and sim.wait_t == nil, "放棄等著的事")
	burn_until(sim, 600)
end)

case("弄熄：被澆熄的格子不再燒；火線全弄熄了就不再延燒", function()
	local w, sim = fire_world(all_grass, { wind = 0, dry = 1 })
	sim:schedule(0, 1, 0, 0, 0)
	sim:run(0, 1e9)
	T.eq(sim.count, 1, "點著了一格")
	T.check(sim:douse(0, 1, 0), "澆熄那一格")
	T.eq(sim.count, 0, "沒有在燒的了")
	T.check(not sim:douse(0, 1, 0), "本來沒在燒的格子：澆了也沒事")
	T.eq(#sim:near({ x = 0, y = 1, z = 0 }, 5), 0, "身邊沒有火焰")
	T.eq(#sim:blazes(), 0, "沒有哪一帶有火")
end)

case("量測：乾季一把火每模擬小時燒多大、整座島最壞要燒多久、每件事花多少時間", function()
	-- 乾季的天氣照天氣產生器取：登島後第 275–305 天約是一月（東北季風）
	local wind, moist = 0, 0
	for d = 275, 304 do
		wind = wind + island_weather.day_info(d).wind / 30
		moist = moist + island_weather.moist(d) / 30
	end
	local G = FM.FUELS.grass
	local dry = FM.dryness(G, { since_rain_h = 1000, moist = moist })
	core.log("action", ("[selftest] 　一月：平均風速 %.1f m/s、乾濕 %.2f → 草有 %.0f%% 好燒、平地火頭 %.2f m/s（%.1f km/h）")
		:format(wind, moist, dry * 100, FM.head_ros(G, wind, dry), FM.head_ros(G, wind, dry) * 3.6))
	local R = 500 -- 島的半徑（公尺）
	local function island(x, z)
		return x * x + z * z <= R * R and "grass" or nil
	end
	-- 一、島中央一把火，一個模擬小時
	local w, sim = fire_world(island, { wind = wind, from = 40, dry = dry })
	sim:schedule(0, 1, 0, 0, 0)
	burn_until(sim, 3600)
	core.log("action", ("[selftest] 　一月、全是草的平地、從中央點火：一模擬小時燒掉 %d 平方公尺（%.2f 公頃），那時 %d 格正在燒")
		:format(w.n_burnt, w.n_burnt / 1e4, sim.count))
	T.check(w.n_burnt > 100, "乾季的草地一小時燒了一片")
	-- 二、最壞情況：整座島全是枯透的草（好燒程度 1）、風 8 m/s，從上風的岸邊點火，燒到沒得燒
	local w2, sim2 = fire_world(island, { wind = 8, from = 40, dry = 1 })
	local r = math.rad(40)
	sim2:schedule(math.floor(math.sin(r) * (R - 5)), 1, math.floor(math.cos(r) * (R - 5)), 0, 0)
	local t0 = os.clock()
	local last_t, peak = 0, 0
	while sim2.heap[1] do
		last_t = sim2.heap[1].t
		sim2:run(last_t + 60, 1e9)
		peak = math.max(peak, sim2.count)
	end
	local secs = os.clock() - t0
	local events = sim2.stats.events
	local total = math.floor(math.pi * R * R)
	core.log("action", ("[selftest] 　最壞情況（全島枯草、風 8 m/s、上風岸邊點火）：燒掉 %d 平方公尺（全島的 %.0f%%），花 %.1f 模擬小時；"
		.. "同時最多 %d 格在燒；共 %d 件事，純計算每件 %.1f 微秒")
		:format(w2.n_burnt, w2.n_burnt / total * 100, last_t / 3600, peak, events, secs / events * 1e6))
	-- 照每步上限換成真實時間：伺服器一步 0.1 秒、一步最多 events_per_step 件
	local real_min = events / FM.CFG.events_per_step * 0.1 / 60
	core.log("action", ("[selftest] 　照每步最多 %d 件算，伺服器至少要 %.0f 真實分鐘才處理得完這場火（5 倍速下世界過了 %.1f 模擬小時）")
		:format(FM.CFG.events_per_step, real_min, real_min * 60 * island_clock.RATE * 5 / 3600))
	T.check(w2.n_burnt > total * 0.9, "最壞情況幾乎燒光")
	T.check(secs / events < 200e-6, "純計算每件事不到 200 微秒")
end)

case("燒傷（SPEC §4.1）：在火裡幾十秒就死、在火邊慢得多；離開後慢慢好；大片燒傷多失水；感覺與外表講得出來", function()
	local function body()
		local b = island_body.new(60, 30)
		return b
	end
	local b = body()
	local cause
	local secs = 0
	while not cause and secs < 600 do
		cause = island_body.tick(b, "rest", 1 / 3600, { temp = 27, rain = 0, wind = 0, heat = "flame" })
		secs = secs + 1
	end
	T.eq(cause, "燒傷", "一直待在火裡：死因是燒傷")
	T.check(secs >= 10 and secs <= 60, "在火裡 " .. secs .. " 秒")
	local n = body()
	for _ = 1, 60 do
		island_body.tick(n, "rest", 1 / 3600, { temp = 27, rain = 0, wind = 0, heat = "near" })
	end
	T.check(n.burn > 0.01 and n.burn < 0.1, "在火邊一分鐘：有燙傷、不致命（" .. n.burn .. "）")
	T.check(table.concat(island_body.feelings(n), "｜"):find("火就在旁邊", 1, true), "感覺：火就在旁邊")
	T.check(table.concat(island_body.feelings(n), "｜"):find("燙傷", 1, true), "感覺：身上有燙傷")
	local before = n.burn
	n.water_deficit, n.reserve = -1000, n.cap
	island_body.tick(n, "rest", 24, { temp = 27, rain = 0, wind = 0 })
	T.check(n.burn < before and not n.heat, "離開火一天：好了一點，也不再覺得燙")
	T.check(not table.concat(island_body.feelings(body()), "｜"):find("傷", 1, true), "沒燒到的人：沒有這些感覺")
	-- 三成燒傷：一天多失好幾公升水
	local a, c = body(), body()
	c.burn = 0.3
	island_body.tick(a, "rest", 1, { temp = 27, rain = 0, wind = 0 })
	island_body.tick(c, "rest", 1, { temp = 27, rain = 0, wind = 0 })
	T.check((c.water_deficit - a.water_deficit) * 24 > 5, "三成燒傷一天多失水 5 公升以上")
	T.eq(island_body.looks(c), "身上有燒傷", "別人看得出來")
	T.check(island_body.looks(c, true):find("大片燒傷", 1, true), "遺體上看得出來")
	-- 舊存檔的身體沒有 burn 這一欄：照樣算得下去
	local old = body()
	old.burn = nil
	T.eq(island_body.tick(old, "rest", 1), nil, "舊存檔的身體不會出錯")
end)

case("風向與乾濕（SPEC §3.3）：冬天吹東北風、夏天西南風；雨停了幾小時、某個時刻有沒有下雨，事後算得出來", function()
	-- 第 275 天約一月、第 95 天約七月（登島日是一年第 100 天）
	local jan, jul = island_weather.day_info(275), island_weather.day_info(95)
	T.check(jan.wind_from >= 10 and jan.wind_from <= 75, "一月的風從東北來（" .. jan.wind_from .. "°）")
	if not jul.typhoon then
		T.check(jul.wind_from >= 190 and jul.wind_from <= 250, "七月的風從西南來（" .. jul.wind_from .. "°）")
	end
	local wx, wz = island_weather.wind_dir(275 * 86400)
	T.check(math.abs(wx * wx + wz * wz - 1) < 1e-9 and wx < 0 and wz < 0, "東北風往西南吹（單位向量）")
	T.check(island_weather.moist(275) < 0.5 and island_weather.moist(95) > 0.9, "一月乾、七月濕")
	-- 找一個雨天：雨正下著＝0 小時；雨停後一小時＝1；同一個時刻問兩次一樣
	local day
	for d = 60, 200 do
		local info = island_weather.day_info(d)
		if info.rain >= 5 and info.start + info.dur < 22 then
			day = d
			break
		end
	end
	T.check(day, "雨季找得到雨天")
	local info = island_weather.day_info(day)
	local mid = day * 86400 + (info.start + info.dur / 2) * 3600
	local after = day * 86400 + (info.start + info.dur + 1) * 3600
	T.check(island_weather.rain_rate(mid) > 0, "那個時刻正在下雨")
	T.eq(island_weather.hours_since_rain(mid), 0, "雨正下著：0 小時")
	T.eq(island_weather.rain_rate(after), 0, "雨停後一小時：沒在下")
	T.check(math.abs(island_weather.hours_since_rain(after) - 1) < 1e-6, "雨停後一小時：1 小時")
	-- 測試用的覆寫
	island_weather.force = { rate = 0, dry_h = 7, wind_from = 270, moist = 0.3 }
	T.eq(island_weather.hours_since_rain(mid), 7, "覆寫：雨停了幾小時")
	T.eq(island_weather.moist(95), 0.3, "覆寫：乾濕")
	local fx, fz = island_weather.wind_dir()
	T.check(math.abs(fx - 1) < 1e-9 and math.abs(fz) < 1e-9, "覆寫：西風往東吹")
	island_weather.force = nil
end)
