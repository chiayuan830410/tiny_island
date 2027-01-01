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

case("工具磨損表：每一列都是真的物品、單位和數字齊全；看得出來的樣子照十分制分級", function()
	local n = 0
	for name, w in pairs(island_items.WEAR) do
		n = n + 1
		T.check(core.registered_items[name], name .. " 是登記過的物品")
		T.check(w.per == "min" or w.per == "use", name .. " 的單位")
		T.check(type(w.life) == "number" and w.life > 0, name .. " 的耐用度")
		T.check(type(w.broken) == "string" and w.broken ~= "", name .. " 壞掉時的回報")
		T.check(island_items.wear_line(name), name .. " 在通則裡有一句")
		-- 壞了留下的東西都是登記過的物品、個數是正整數
		for _, l in ipairs(w.left or {}) do
			T.check(core.registered_items[l[1]] and l[2] >= 1 and l[2] % 1 == 0, name .. " 壞了留下的 " .. tostring(l[1]))
		end
		-- 有柄這一層的：柄比鐵頭先壞、鐵頭是登記過的物品、有換柄的配方
		if w.handle then
			T.check(w.handle.life < w.life, name .. " 的柄比鐵頭先壞")
			T.check(core.registered_items[w.handle.head], name .. " 的鐵頭是物品")
			T.eq(island_items.HEAD_OF[w.handle.head], name, name .. " 的鐵頭認得回原本的工具")
			local r
			for _, x in ipairs(island_items.RECIPES) do
				if x.keep_wear == w.handle.head then
					r = x
				end
			end
			T.check(r and r.product == name and r.ingredients["island_items:handle"] == 1, name .. " 有換柄的配方")
		end
		-- 能當兵器的工時制工具要寫揮中一下算多少
		local g = core.registered_items[name].groups or {}
		if w.per == "min" and ((g.weapon or 0) > 0 or (g.axe or 0) > 0) then
			T.check((w.hit_min or 0) > 0, name .. " 揮中一下算多少工時")
		end
	end
	T.check(n >= 12, "表裡有 " .. n .. " 種")
	T.eq(island_items.WEAR["island_items:waterskin_full"], island_items.WEAR["island_items:waterskin_empty"],
		"水囊滿的空的是同一列")

	-- 沒有柄這一層的（漁網）：十分制 0–9，詞跟著數字走
	local net = "island_items:fishing_net"
	local life = island_items.WEAR[net].life
	T.eq(island_items.wear_grade(net, nil), nil, "沒用過：不加註")
	T.eq(island_items.label(net, nil), "漁網", "沒用過的就是名字")
	T.eq(island_items.label(net, life * 0.05), "漁網（還新 0/10）", "用過一點：還新 0/10")
	T.eq(island_items.label(net, life * 0.29), "漁網（還新 2/10）", "不到三成：還新")
	T.eq(island_items.label(net, life * 0.3), "漁網（用舊了 3/10）", "三成以上：用舊了")
	T.eq(island_items.label(net, life * 0.6), "漁網（很舊了 6/10）", "六成以上：很舊了")
	T.eq(island_items.label(net, life * 0.9), "漁網（快壞了 9/10）", "九成以上：快壞了")
	T.eq(island_items.label(net, life * 0.999), "漁網（快壞了 9/10）", "還沒壞就不到 10")
	T.eq(island_items.wear_grade("island_items:rice", 999), nil, "不會磨損的東西沒有這回事")
	T.eq(island_items.label("island_items:rice", 999), "米（一斤裝）", "不會磨損的東西不加註")
	-- 十分制跟身體感覺是同一個寫法
	T.eq(island_core.of_ten(3), "3/10", "十分制的寫法")
	T.eq(island_core.of_ten(12), "10/10", "十分制不超過 10")

	-- 有柄的（斧頭）：看壞得比較多的那一部分；柄比較舊就講柄
	local axe = "island_items:axe"
	local aw = island_items.WEAR[axe]
	local H = aw.handle.life
	T.eq(island_items.label(axe, H * 0.7), "斧頭（柄很舊了 7/10）", "柄用了七成、鐵頭還新：講柄")
	-- 換過三次柄、鐵頭用了 3.2 支柄的量：新柄 0.2、鐵頭 3.2×H/life
	local u = H * 3.2
	local head_n = math.floor(u / aw.life * 10)
	T.eq(island_items.label(axe, u), ("斧頭（%s %d/10）"):format(island_items.wear_grade(axe, u), head_n), "新柄、舊鐵頭：講鐵頭")
	-- 柄斷了剩下的鐵頭：照鐵頭算
	T.eq(island_items.label("island_items:axe_head", u), ("斧頭的鐵頭（沒有柄）（%s %d/10）"):format(island_items.wear_grade(axe, u), head_n),
		"鐵頭看得出用了多少")
end)

case("工具壞了留下什麼：柄先斷剩下鐵頭和斷柄；鐵頭用到底剩廢鐵；石器剩木柄；火石剩火鐮；沒有東西留下的照實", function()
	local W = island_items.WEAR
	local axe, hoe = "island_items:axe", "island_items:hoe"
	local H = W[axe].handle.life
	-- 還沒跨過柄的壽命：沒壞
	local used, part, left = island_items.wear_step(axe, H - 10, 5)
	T.eq(part, nil, "柄還沒到")
	T.eq(used, H - 5, "照工時加上去")
	-- 跨過：柄斷了，鐵頭帶著磨損留下、另外一支斷柄
	used, part, left = island_items.wear_step(axe, H - 10, 20)
	T.eq(part, "handle", "柄斷了")
	T.eq(#left, 2, "留下兩樣")
	T.eq(left[1].name, "island_items:axe_head", "斧頭的鐵頭")
	T.eq(left[1].used, H + 10, "鐵頭記著用掉多少")
	T.eq(left[2].name, island_items.BROKEN_HANDLE, "斷掉的木柄")
	T.eq(island_items.broken_zh(axe, part, left), "斧頭的木柄斷了，剩下斧頭的鐵頭、斷掉的木柄", "回報")
	-- 舊存檔沒記柄的幾成（hw＝nil）：照前一版從 used 推——下一支柄在下一個倍數斷
	used, part = island_items.wear_step(axe, H + 10, H - 20)
	T.eq(part, nil, "新柄還沒到")
	used, part = island_items.wear_step(axe, used, 20)
	T.eq(part, "handle", "新柄用滿一支柄的量也斷")
	-- 鐵頭用到底：整件壞了，剩廢鐵和木柄（不是柄斷）
	used, part, left = island_items.wear_step(axe, W[axe].life - 1, 5)
	T.eq(part, "whole", "鐵頭磨壞了")
	T.eq(island_items.broken_zh(axe, part, left), "斧頭的刃崩裂了，不能用了，剩下廢鐵×24、木柄", "回報")
	-- 鋤頭一樣分兩層
	used, part, left = island_items.wear_step(hoe, W[hoe].handle.life - 1, 2)
	T.eq(part .. left[1].name, "handleisland_items:hoe_head", "鋤頭柄斷剩鐵頭")
	-- 刀：柄比斧頭耐用，裂了只剩刀身（刀柄碎了不留斷柄）；刀身用到底剩一點廢鐵
	local KH = W["island_items:knife"].handle.life
	used, part, left = island_items.wear_step("island_items:knife", H - 1, 2)
	T.eq(part, nil, "刀柄比斧頭柄耐用")
	used, part, left = island_items.wear_step("island_items:knife", KH - 1, 2)
	T.eq(part .. island_items.left_zh(left), "handle刀身", "刀柄壞了只剩刀身")
	T.eq(island_items.broken_zh("island_items:knife", part, left), "刀柄裂開、鬆脫了，剩下刀身", "回報")
	used, part, left = island_items.wear_step("island_items:knife", W["island_items:knife"].life - 1, 2)
	T.eq(part .. island_items.left_zh(left), "whole廢鐵×3", "刀磨壞了剩一點廢鐵")
	-- 石器：石頭碎了、綁繩斷了，柄還在
	for _, name in ipairs({ "island_items:stone_axe", "island_items:stone_sword" }) do
		used, part, left = island_items.wear_step(name, W[name].life - 1, 1)
		T.eq(part .. island_items.left_zh(left), "whole木柄", name .. " 剩木柄")
	end
	-- 火石：火石用完了，火鐮還在
	used, part, left = island_items.wear_step("island_items:flint_steel", W["island_items:flint_steel"].life - 1, 1)
	T.eq(island_items.left_zh(left), "火鐮", "火石剩火鐮")
	T.eq(island_items.broken_zh("island_items:flint_steel", part, left), W["island_items:flint_steel"].broken .. "，剩下火鐮", "回報")
	-- 鐵鍋：剩裂了的鍋
	used, part, left = island_items.wear_step("island_items:iron_pot", 3599, 1)
	T.eq(island_items.left_zh(left), "裂了的鐵鍋", "鐵鍋剩裂鍋")
	-- 爛掉、裂開就沒了的：回報照原本那句
	for _, name in ipairs({ "island_items:fishing_net", "island_items:sharp_bamboo", "island_items:mortar",
		"island_items:rammer", "island_items:waterskin_empty" }) do
		used, part, left = island_items.wear_step(name, W[name].life - 1, W[name].per == "use" and 1 or 5)
		T.eq(#left, 0, name .. " 什麼都不剩")
		T.eq(island_items.broken_zh(name, part, left), W[name].broken, name .. " 的回報")
	end
	-- 重量：柄斷了剩下的（鐵頭＋斷柄）＝原本那一把
	T.check(math.abs(island_items.kg("island_items:axe_head") + island_items.kg(island_items.BROKEN_HANDLE) - island_items.kg(axe)) < 1e-9,
		"斧頭的鐵頭＋斷柄＝一把斧頭的重量")
	T.check(math.abs(island_items.kg("island_items:hoe_head") + island_items.kg(island_items.BROKEN_HANDLE) - island_items.kg(hoe)) < 1e-9,
		"鋤頭的鐵頭＋斷柄＝一把鋤頭的重量")
	-- 記著柄的幾成（hw）：柄照自己的幾成加，跟鐵頭用了多少無關
	local hw
	used, part, left, hw = island_items.wear_step(axe, H * 0.5, H * 0.2, 0.7)
	T.eq(part, nil, "柄 0.7＋0.2 還沒斷")
	T.check(math.abs(hw - 0.9) < 1e-9, "柄加了這次工時 ÷ 一支柄（" .. hw .. "）")
	used, part, left, hw = island_items.wear_step(axe, used, H * 0.1, hw)
	T.eq(part, "handle", "柄到 1 就斷，不看鐵頭用到哪個倍數")
	T.eq(left[1].used, H * 0.8, "鐵頭照樣記著")
	-- 舊存檔推出來的幾成跟前一版一樣
	T.check(math.abs(island_items.handle_wear(axe, H * 2.3, nil) - 0.3) < 1e-9, "沒記 hw：照 used 的餘數推")
	T.eq(island_items.handle_wear(axe, H * 2.3, 0.05), 0.05, "有記就照記的")
	T.eq(island_items.handle_wear("island_items:stone_axe", 100, nil), nil, "沒有柄這一層的沒有這回事")
	-- 鐵頭磨壞時拔下來的木柄帶著它的幾成
	used, part, left = island_items.wear_step(axe, W[axe].life - 1, 5, 0.2)
	T.eq(left[2].name, "island_items:handle", "剩木柄")
	T.check(left[2].hw and left[2].hw > 0.2, "木柄帶著它用掉的幾成")
	-- 拆下來的舊木柄看得出新舊；新的不加註；新柄裝在舊鐵頭上講鐵頭
	T.eq(island_items.label("island_items:handle", nil, 0.45), "木柄（用舊了 4/10）", "舊木柄")
	T.eq(island_items.label("island_items:handle", nil, nil), "木柄", "新木柄")
	T.check(island_items.fresh(nil, nil) and island_items.fresh(0, 0) and not island_items.fresh(nil, 0.1) and not island_items.fresh(5, 0),
		"沒用過＝用量和柄都是 0")
	T.eq(island_items.label(axe, W[axe].life * 0.55, 0), "斧頭（用舊了 5/10）", "換了新柄：講鐵頭")
	T.eq(island_items.label(axe, W[axe].life * 0.1, 0.75), "斧頭（柄很舊了 7/10）", "柄舊：講柄")
	-- 換柄兩條同名：裝鐵頭的在前、換還裝著的柄在後，後者講明舊柄留著
	local rs = {}
	for _, r in ipairs(island_items.RECIPES) do
		if r.zh == "斧頭換柄" then
			rs[#rs + 1] = r
		end
	end
	T.eq(#rs, 2, "斧頭換柄兩條")
	T.eq(rs[1].keep_wear, "island_items:axe_head", "先裝鐵頭")
	T.eq(rs[2].keep_wear, axe, "再來換還裝著的柄")
	T.check(rs[2].ingredients[axe] == 1 and rs[2].ingredients["island_items:handle"] == 1 and rs[2].note, "材料：斧頭＋木柄；講明舊柄留著")
	-- 斷柄能當柴
	local fuel
	for _, f in ipairs(island_items.FUEL) do
		fuel = fuel or (f.name == island_items.BROKEN_HANDLE and f)
	end
	T.check(fuel and fuel.frac > 0 and fuel.frac < 1, "斷掉的木柄在柴表裡")
	T.check(island_items.fuel_zh():find("斷掉的木柄", 1, true), "生火的用法講到斷柄：" .. island_items.fuel_zh())
	-- 通則講得出柄會斷、怎麼換柄、鐵頭壞了剩什麼
	local line = island_items.wear_line(axe)
	T.check(line:find("木柄累計大約用得了 250 個小時就會壞，剩下斧頭的鐵頭、斷掉的木柄", 1, true) and line:find("斧頭換柄", 1, true)
		and line:find("剩下廢鐵×24、木柄", 1, true) and line:find("柄還沒斷也能先換", 1, true) and line:find("0/10", 1, true), "通則：" .. line)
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
	-- 十分制相同的併一筆（鐵頭 0.51、0.55 都是 5/10，柄都是 0.04–0.2）
	local list = island_items.list_zh({
		{ name = axe, count = 2 }, { name = "island_items:rice", count = 7 },
		{ name = axe, count = 1, used = life * 0.51 }, { name = axe, count = 1, used = life * 0.55 },
		{ name = axe, count = 1, used = life * 0.95 }, { name = "island_items:knife", count = 1 },
	})
	T.eq(table.concat(list, "｜"), "斧頭×2｜米（一斤裝）×7｜斧頭（用舊了 5/10）×2｜斧頭（快壞了 9/10）｜刀", "同一種同一個樣子的併一筆")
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
