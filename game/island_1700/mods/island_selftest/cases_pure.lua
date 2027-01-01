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

-- 人的速度（SPEC §3.1 走路與跑的速度；island_core/pace.lua）
local function near(got, want, tol, what)
	T.check(math.abs(got - want) <= tol, ("%s（得到 %.3f，應為 %.3f±%.3f）"):format(what, got, want, tol))
end

case("走路速度：Tobler——平地有路約 5 km/h、微下坡最快、上坡比同樣陡的下坡慢、沒有路六成", function()
	local P, C = island_pace, island_pace.CFG
	near(P.tobler_kmh(0), 5.04, 0.01, "平地有路（km/h）")
	near(P.tobler_kmh(-0.05), 6, 1e-9, "5% 下坡最快（km/h）")
	near(P.tobler_kmh(0.3), 1.76, 0.01, "30% 上坡（km/h）")
	T.check(P.tobler_kmh(0.2) < P.tobler_kmh(-0.2), "上坡比同樣陡的下坡慢")
	T.check(P.tobler_kmh(-0.3) < P.tobler_kmh(0), "陡下坡比平地慢")
	near(P.walk({ path = true }), 5.04 / 3.6, 0.005, "平地有路（m/s）")
	-- 沒有路：六成；地表是基準的那一種（eta_ref）時不再折
	local ref
	for key, t in pairs(P.TERRAIN) do
		if t.eta == C.eta_ref then
			ref = key
		end
	end
	T.check(ref, "地表表裡有一種是沒有路的基準")
	near(P.walk({ terrain = ref }), 5.04 / 3.6 * 0.6, 0.005, "沒有路的平地（m/s）")
	-- 每一項都只會讓人變慢或不變，不會比平地有路快（下坡除外）
	T.check(P.walk({ terrain = ref }) <= P.walk({ path = true }), "沒有路不會比有路快")
	T.check(P.walk({ terrain = ref, slope = 5 }) > 0, "再陡也不會是零（不會除以零）")
	T.check(P.walk({ terrain = "沒有這種地表" }) == P.walk({ terrain = P.DEFAULT_TERRAIN }), "不認得的地表當成預設的硬地")
end)

case("走路速度：地表——沙最慢、硬地最快；實心節點寫的地表種類都在表裡", function()
	local P = island_pace
	local function v(key)
		return P.walk({ terrain = key })
	end
	T.check(v("sand") < v("gravel") and v("gravel") < v("grass") and v("grass") < v("firm"), "沙 < 碎石 < 草地 < 硬地")
	near(v("sand") / v("grass"), math.sqrt(1.2 / 2.1), 0.001, "沙相對草地＝√(η草 ÷ η沙)")
	local tagged = 0
	for name, def in pairs(core.registered_nodes) do
		if def._terrain then
			tagged = tagged + 1
			T.check(P.TERRAIN[def._terrain], name .. " 的地表種類「" .. tostring(def._terrain) .. "」在表裡")
		end
	end
	T.check(tagged >= 6, "沙、碎石、石、土、草地、深草地都標了地表種類（" .. tagged .. "）")
	for _, n in ipairs({ "sand", "gravel", "stone", "dirt", "grass", "grass_dark" }) do
		T.check(core.registered_nodes["island_nodes:" .. n]._terrain, n .. " 有標地表種類")
	end
end)

case("走路速度：背越重越慢（Pandolf，同樣的出力）；越暗越慢；涉水越深越慢；老人小孩慢", function()
	local P, C = island_pace, island_pace.CFG
	near(P.load_factor(0), 1, 1e-9, "空手不折")
	near(P.load_factor(0.25), 0.87, 0.01, "背體重四分之一")
	near(P.load_factor(0.5), 0.70, 0.01, "背體重一半（負重上限）")
	T.check(P.load_factor(0.1) > P.load_factor(0.25) and P.load_factor(0.25) > P.load_factor(0.5), "越重越慢")
	T.check(P.load_factor(3) >= 0, "重到離譜也不會出錯")
	near(P.dark_factor(1), 1, 1e-9, "白天不折")
	near(P.dark_factor(0), C.dark, 1e-9, "全黑")
	T.check(P.dark_factor(0.3) > P.dark_factor(0) and P.dark_factor(0.3) < 1, "半亮在中間")
	near(P.wade_factor(0), 1, 1e-9, "沒踩水不折")
	near(P.wade_factor(C.wade_knee_m), C.wade_knee, 1e-9, "水到膝")
	near(P.wade_factor(C.wade_waist_m), C.wade_waist, 1e-9, "水到腰")
	T.check(P.wade_factor(0.25) < 1 and P.wade_factor(0.25) > C.wade_knee, "到小腿在中間")
	near(P.age_factor(30), 1, 1e-9, "壯年不折")
	T.check(P.age_factor(8) < 1 and P.age_factor(3) < P.age_factor(8), "小孩慢、越小越慢")
	T.check(P.age_factor(75) < 1 and P.age_factor(85) < P.age_factor(75), "老人慢、越老越慢")
	near(P.age_factor(nil), 1, 1e-9, "沒有身體的測試假人不折")
	-- 各項相乘
	local base = P.walk({ terrain = "grass" })
	near(P.walk({ terrain = "grass", load = 0.5, light = 0, stamina = 0.5 }),
		base * P.load_factor(0.5) * C.dark * 0.5, 1e-6, "負重、黑、累相乘")
end)

case("跑與游：跑比走快、力氣用完只剩小跑、地不好一樣跑不快；游比走慢", function()
	local P, C = island_pace, island_pace.CFG
	local inp = { terrain = "grass" }
	T.check(P.run(inp) > P.walk(inp) * 2, "全力跑比走快一倍以上")
	local spent = P.run({ terrain = "grass", spent = true })
	T.check(spent < P.run(inp) and spent > P.walk(inp), "力氣用完後的小跑：比全力跑慢、比走快")
	T.check(P.run({ terrain = "sand" }) < P.run(inp), "沙地上跑得比草地慢")
	T.check(P.run({ terrain = "grass", load = 0.5 }) < P.run(inp), "背著東西跑得慢")
	near(P.run({ path = true }), C.run_mps, 1e-9, "平地有路全力跑")
	T.check(P.swim({}) < P.walk(inp), "游比在草地上走慢")
	T.check(P.swim({ age = 8 }) < P.swim({ age = 30 }), "小孩游得慢")
end)

case("坡度看的是近一段路的平均：一格台階不算陡坡、連續爬才算", function()
	local P, C = island_pace, island_pace.CFG
	-- 三成的坡在一格一公尺的地形上長這樣：走十公尺、其中三步各升一公尺
	local slope = 0
	for _ = 1, 20 do -- 兩百公尺
		for m = 1, 10 do
			slope = P.slope_after(slope, (m == 3 or m == 6 or m == 9) and 1 or 0, 1)
		end
	end
	near(slope, 0.3, 0.06, "三成的階梯坡走久了，坡度接近三成")
	-- 平地上跨一格高的台階：坡度只動一點，走一段就忘了
	local one = P.slope_after(0, 1, 1)
	T.check(one < 0.15, "一格台階不會被當成 100% 的陡坡（" .. one .. "）")
	local back = one
	for _ = 1, 3 * C.slope_span_m do
		back = P.slope_after(back, 0, 1)
	end
	T.check(back < 0.01, "走了三十公尺平地就回到平地")
	near(P.slope_after(0.2, 5, 0), 0.2, 1e-9, "沒有往前走就不更新")
	T.check(P.slope_after(0, 50, 1) <= C.slope_max, "再高的一步也只算到上限")
end)

-- 拿一個寫在記憶體裡的小世界來走（不等引擎載地形）：column(x, z) → 地面那一格的 y、節點名、水面那一格的 y（沒水＝nil）
local function with_world(column, fn)
	local real_get, had_air = core.get_node, core.registered_nodes["air"]
	core.registered_nodes["air"] = had_air or { walkable = false } -- 不開引擎跑的時候沒有內建的空氣
	core.get_node = function(p)
		local top, name, wtop = column(p.x, p.z)
		if p.y <= top then
			return { name = p.y == top and name or "island_nodes:dirt" }
		end
		return { name = (wtop and p.y <= wtop) and "island_nodes:water_source" or "air" }
	end
	local ok, err = pcall(fn)
	core.get_node = real_get
	core.registered_nodes["air"] = had_air
	if not ok then
		error(err, 0)
	end
end

case("移動：走多久看每一柱的地表、水深與坡度；沒給速度函式的（動物）照舊算公尺", function()
	local P, BODY = island_pace, island_actors.BODY
	-- 每一柱走多快：跟 island_actors 用的同一個速度函式，這裡不帶人的條件
	local function pace_fn(seen)
		local slope = 0
		return function(ground, depth, floating, dy, run)
			slope = P.slope_after(slope, floating and 0 or dy, run)
			seen[#seen + 1] = { terrain = ground and ground._terrain, depth = depth, floating = floating }
			if floating then
				return P.swim({})
			end
			return P.walk({ slope = slope, terrain = ground and ground._terrain, wade = depth })
		end
	end
	local start = { x = 0, y = 10.5, z = 0 }
	-- 平的草地 30 公尺
	with_world(function() return 10, "island_nodes:grass" end, function()
		local seen = {}
		local np, moved, status, used = island_move.advance(start, 30, 0, 1e9, BODY, pace_fn(seen))
		T.eq(status, "arrived", "走到了")
		near(moved, 30, 1e-6, "走了 30 公尺")
		near(used, 30 / P.walk({ terrain = "grass" }), 0.01, "平的草地 30 公尺花的秒數")
		near(np.y, 10.5, 1e-6, "腳踩在地面上")
		-- 時間不夠：只走得了「速度 × 時間」那麼遠
		np, moved, status, used = island_move.advance(start, 30, 0, 10, BODY, pace_fn({}))
		T.eq(status, nil, "時間用完了還沒到")
		near(moved, 10 * P.walk({ terrain = "grass" }), 0.01, "10 秒走的距離")
		near(used, 10, 1e-6, "用掉 10 秒")
		-- 動物：沒給速度函式，budget 是公尺
		np, moved, status = island_move.advance(start, 30, 0, 12, BODY)
		near(moved, 12, 1e-6, "沒給速度函式時走 budget 公尺")
		near(np.x, 12, 1e-6, "停在 12 公尺的地方")
	end)
	-- 前半草地、後半沙地：後半慢
	with_world(function(x) return 10, x <= 15 and "island_nodes:grass" or "island_nodes:sand" end, function()
		local _, _, _, used = island_move.advance(start, 30, 0, 1e9, BODY, pace_fn({}))
		local want = 15.5 / P.walk({ terrain = "grass" }) + 14.5 / P.walk({ terrain = "sand" })
		near(used, want, 0.5, "一半草地一半沙地花的秒數")
	end)
	-- 中間一條一格深的溪（水到腰）：踩著溪床涉水，慢很多
	with_world(function(x)
		if x >= 10 and x <= 14 then
			return 9, "island_nodes:gravel", 10
		end
		return 10, "island_nodes:grass"
	end, function()
		local seen = {}
		local _, moved, status, used = island_move.advance(start, 30, 0, 1e9, BODY, pace_fn(seen))
		T.eq(status, "arrived", "涉水過去了")
		local wet = 0
		for _, c in ipairs(seen) do
			if c.depth > 0 then
				wet = wet + 1
				T.check(not c.floating and c.terrain == "gravel", "踩著溪床，不是浮著")
				near(c.depth, 1.0, 1e-6, "水深一公尺")
			end
		end
		T.eq(wet, 5, "五柱是水")
		T.check(used > 25 / P.walk({ terrain = "grass" }) + 5 / P.walk({ terrain = "gravel", wade = 1.0 }) - 1,
			"涉水那五公尺照涉水的速度算（" .. used .. " 秒）")
	end)
	-- 深水：浮著，用游的速度
	with_world(function(x)
		if x >= 5 then
			return 4, "island_nodes:sand", 10
		end
		return 10, "island_nodes:grass"
	end, function()
		local seen = {}
		local np, _, status, used = island_move.advance(start, 25, 0, 1e9, BODY, pace_fn(seen))
		T.eq(status, "arrived", "游到了")
		T.check(seen[#seen].floating and seen[#seen].terrain == nil, "在深水裡是浮著的")
		near(np.y, 10.5 - BODY.float, 1e-6, "頭露在水面上")
		near(used, 4.5 / P.walk({ terrain = "grass" }) + 20.5 / P.swim({}), 1, "游 20 公尺花的秒數")
	end)
	-- 一路三成的上坡（每十公尺升三格）比平地慢得多，但不是把每一階都當成 100% 的陡坡
	with_world(function(x)
		return 10 + math.floor(math.max(0, x) * 0.3), "island_nodes:grass"
	end, function()
		local _, moved, status, used = island_move.advance(start, 100, 0, 1e9, BODY, pace_fn({}))
		T.eq(status, "arrived", "爬上去了")
		local flat = 100 / P.walk({ terrain = "grass" })
		local steady = 100 / P.walk({ terrain = "grass", slope = 0.3 })
		T.check(used > flat * 2 and used < steady * 1.3,
			("三成的坡 100 公尺花 %.0f 秒（平地 %.0f、穩定三成坡 %.0f）"):format(used, flat, steady))
	end)
end)
