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
	T.eq(st.wake, "喝光了水囊裡的水", "沒指名的預設行為保留")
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
