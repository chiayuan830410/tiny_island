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
		-- 照工時算的硬東西拿來打（attack）要寫揮中一下算多少
		if w.per == "min" and island_items.strike_props(name) then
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

case("柄差一點點用滿就算斷：鐵頭的用量可能停在一支柄整數倍底下一點點，不超過 handle_break_slack", function()
	-- wear 組「柄斷了剩下鐵頭」曾偶發得到 29999.999986473：砍樹照每一小步的模擬秒磨，
	-- 最後一步剛好落在柄的容差裡，柄斷了、鐵頭的 used 卻還差 1.35e-5 分鐘才到兩支柄
	local axe = "island_items:axe"
	local L = island_items.WEAR[axe].handle.life
	local eps = island_items.HANDLE_BREAK_EPS
	local used, part, left = island_items.wear_step(axe, 2 * L - 10, 10 - 0.9 * eps * L)
	T.eq(part, "handle", "差不到容差：柄斷了")
	T.check(left[1].used < 2 * L, "鐵頭的用量在整數倍底下（" .. left[1].used .. "）")
	T.check(left[1].used >= 2 * L - island_items.handle_break_slack(axe), "差不超過 handle_break_slack（" .. left[1].used .. "）")
	-- 差得比容差多：柄還沒斷
	used, part = island_items.wear_step(axe, 2 * L - 10, 10 - 1.1 * eps * L)
	T.eq(part, nil, "差超過容差：柄還在")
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
	T.eq(island_items.wear_cost("island_items:hoe"), W["island_items:hoe"].hit_min, "鋤頭拿來打，揮中一下也耗")
	T.eq(island_items.wear_cost("island_items:fishing_net"), 0, "漁網是軟的，沒有揮擊的耗損")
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
	-- 做成構件（方塊）的配方都寫了 salvage，也寫了拆一件多久：一律 30 模擬分鐘（SPEC §4.5「拆除得回」，Ken 定）。
	-- 牛車是方塊但不是構件（拆不了，SPEC §3.5.4），看群組不看名字
	for _, r in ipairs(island_items.RECIPES) do
		-- 堆燒的柴堆是方塊但不是構件（拆不了）
		local pdef = r.product and core.registered_nodes[r.product] -- 開爐、重打沒有固定的成品
		if pdef and (pdef.groups.buildpart or 0) > 0 then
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
	T.eq(island_items.water_container_names("、"), "水囊、竹筒、鐵鍋、陶鍋、陶罐、玻璃瓶、木提桶", "名字照表的順序")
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
		and island_items.USE[pot.full]:find("裡面的水可以倒進別的裝水的容器（fill_waterskin，target 寫要倒進去的那個容器，with 寫這一個）", 1, true), "滿鍋的用法講到端著走不灑、什麼時候灑、倒得進別的容器：" .. island_items.USE[pot.full])
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if not c.open_top then
			T.check(not island_items.USE[c.full]:find("灑", 1, true), "閉口的容器不會灑：" .. c.zh)
			T.check(island_items.USE[c.full]:find("裡面的水可以倒進別的裝水的容器（fill_waterskin，target 寫要倒進去的那個容器，with 寫這一個）", 1, true), "閉口的容器講到倒得進別的容器：" .. island_items.USE[c.full])
			-- 好幾格的（陶罐）一格一格倒
			T.eq(c.pour_l, math.ceil(c.step_l or c.water_l), "倒水的帳面單位＝整公升：" .. c.zh)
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
	T.eq(n_boil, 8, "鐵鍋、陶鍋裡 1–4 公升各一條")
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

case("生水每公升只擲一次骰，跟分幾口喝無關（SPEC §4.1、§4.3）：一口喝完、一秒一口、零碎的步長擲的次數都一樣；零頭記著接下去算；發病頻率不因為分口而變", function()
	-- 喝 litres 公升，每一口 step 公升（最後一口喝剩下的），回傳擲了幾次
	local function draws_of(litres, step, source)
		local b = island_body.new(60, 30, 1)
		local got = 0
		while got < litres do
			local l = math.min(step, litres - got)
			island_body.drink(b, l, source or "stream")
			got = got + l
		end
		return b.draws, b
	end
	for _, step in ipairs({ 1, 0.5, 0.01, 0.0096, 0.0037, 1 / 3 }) do
		T.eq((draws_of(1, step)), 1, ("一公升、每口 %.4f 公升：擲一次"):format(step))
		T.eq((draws_of(4, step)), 4, ("四公升、每口 %.4f 公升：擲四次"):format(step))
	end
	-- 零頭記著：捧一次溪水 1.2 公升擲一次，捧五次共 6 公升擲六次
	local b = island_body.new(60, 30, 2)
	island_body.drink(b, 1.2, "stream")
	T.eq(b.draws, 1, "1.2 公升擲一次")
	T.check(math.abs(b.raw_l - 0.2) < 1e-6, "零頭 0.2 公升記著（" .. b.raw_l .. "）")
	for _ = 1, 4 do
		island_body.drink(b, 1.2, "stream")
	end
	T.eq(b.draws, 6, "再捧四次，一共 6 公升擲六次")
	-- 燒開過的水、椰子水不算進那一公升
	island_body.drink(b, 3, "boiled")
	island_body.drink(b, 3, "nut")
	T.eq(b.draws, 6, "燒開過的水不擲、也不湊進生水的那一公升")
	-- 不到一公升不擲
	T.eq((draws_of(0.9, 0.01)), 0, "只喝了 0.9 公升：還沒擲")
	-- 舊存檔的身體沒有這兩個欄位，照樣算
	local old = island_body.new(60, 30, 3)
	old.raw_l, old.raw_p = nil, nil
	island_body.drink(old, 1, "stream")
	T.eq(old.draws, 1, "舊存檔的身體喝一公升也擲一次")
	-- 那一公升的機率照水源加權：半公升溪水加半公升井水＝兩個機率的平均；分口不改變機率
	local W = island_body.WATER
	local seen
	local real = island_body.expose
	island_body.expose = function(body, p)
		seen = p
		return real(body, p)
	end
	local ok, err = pcall(function()
		local m = island_body.new(60, 30, 4)
		island_body.drink(m, 0.5, "stream")
		island_body.drink(m, 0.5, "well")
		T.check(math.abs(seen - (W.stream.ill_per_l + W.well.ill_per_l) / 2) < 1e-9, "混著喝的那一公升：機率是加權平均（" .. tostring(seen) .. "）")
		seen = nil
		draws_of(1, 0.0096)
		T.check(math.abs(seen - W.stream.ill_per_l) < 1e-9, "一口一口喝的一公升溪水：機率還是 " .. W.stream.ill_per_l .. "（" .. tostring(seen) .. "）")
	end)
	island_body.expose = real
	assert(ok, err)
	-- 頻率：兩萬人各喝一公升，一秒一口，染上的比例還是對得上表上的數
	local N, hit = 20000, 0
	for i = 1, N do
		local body = island_body.new(60, 30, i)
		for _ = 1, 100 do
			island_body.drink(body, 0.01, "stream")
		end
		if body.incubate_h > 0 then
			hit = hit + 1
		end
	end
	T.check(math.abs(hit / N - W.stream.ill_per_l) < 0.0012, ("一口一口喝的發病頻率 %.4f ≈ %.4f"):format(hit / N, W.stream.ill_per_l))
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

-- D70：動作的對象一律寫快照上的編號。這裡替假角色發一份號（island_refs.begin／add，跟快照同一套）：
-- 身上每一行一個號（照現在身上的東西重發；穿著的另一行），extra＝身上以外的東西（水、火、地上那一格）照寫的登記。
-- 回傳 物品 id（或 extra 的 zh）→ "[n]"。身上的東西「在哪」＝這個人在哪，所以補上 id 與位置
local function held_refs(st, extra)
	local R = island_refs
	st.id, st.last_pos = st.id or 7, st.last_pos or vector.new(0, 1, 0)
	local reg, tag = R.begin(), {}
	for i, it in ipairs(st.held) do
		local t = R.add(reg, { no = 100 + i, kind = "held", owner = st.id, name = it.name, worn = it.worn,
			zh = island_actors.short_zh(it.name) })
		tag[it.name] = tag[it.name] or R.tag(t.no)
	end
	for _, t in ipairs(extra or {}) do
		R.add(reg, t)
		tag[t.zh] = R.tag(t.no)
	end
	st.refs = reg
	return tag
end

-- 要看方塊的案例（生火的落點、火堆、窯）：純計算的假 core 什麼方塊都沒有（get_node 回 nil），
-- 暫時換上照表回答的 get_node——nodes[「(x, y, z)」]＝方塊名，其餘高度 0 以下是石頭地、以上是空氣；做完換回去
local function on_ground(nodes, fn)
	local saved, air = rawget(core, "get_node"), core.registered_nodes.air
	rawset(core, "get_node", function(p)
		return { name = nodes[island_refs.xyz(p)] or (p.y < 0.5 and "island_nodes:stone" or "air") }
	end)
	core.registered_nodes.air = air or { walkable = false, groups = {}, description = "" }
	-- 假 core 也沒有查群組的函式：補上跟引擎一樣的查法（builtin：定義的 groups 裡那一項，沒有＝0）；引擎裡有的就不動
	local had_group = rawget(core, "get_item_group")
	if not had_group then
		rawset(core, "get_item_group", function(name, g)
			local def = core.registered_items[name] or core.registered_nodes[name]
			return def and def.groups and def.groups[g] or 0
		end)
	end
	local ok, err = xpcall(fn, debug.traceback)
	rawset(core, "get_node", saved)
	rawset(core, "get_item_group", had_group)
	core.registered_nodes.air = air
	if not ok then
		error(err, 0)
	end
end

case("倒水（SPEC §3.5.1）：target 寫倒進去的那一個、with 寫水從哪一個來；是哪一種容器照那一行的資料，寫名字照實回報", function()
	-- D70：原本驗「從字裡認容器」（完整的名字先認、「鐵鍋」裡的「鍋」不另算一口陶鍋、只寫「鍋」＝身上有的那一種）。
	-- 現在世界不從字裡認：兩口都叫「鍋」也各有一個號，倒的就是寫的那兩行；寫名字＝R2、什麼都不倒
	local function of(empty)
		for _, c in ipairs(island_items.WATER_CONTAINERS) do
			if c.empty == empty then
				return c
			end
		end
	end
	local IRON, CLAY = of("island_items:iron_pot"), of("island_items:clay_pot")
	local IRON_FULL = island_items.water_item(IRON, IRON.steps, false)
	local function pots()
		local st = fake({ { name = IRON_FULL, count = 1 }, { name = CLAY.empty, count = 1 }, { name = "island_items:rice", count = 1 } })
		return st, held_refs(st)
	end
	local has = island_actors.held_count
	local st, tag = pots()
	island_actors.ACT.fill_waterskin(st, { action = "fill_waterskin", target = tag[CLAY.empty], with = tag[IRON_FULL] })
	T.eq(has(st, IRON.empty), 1, "鐵鍋倒空了（寫在 with 的那一口）")
	T.eq(has(st, island_items.water_item(CLAY, CLAY.steps, false)), 1, "水進了陶鍋（寫在 target 的那一口）")
	T.check(st.wake and st.wake:find("鐵鍋", 1, true) and st.wake:find("陶鍋", 1, true), "兩口都叫鍋：回報講全名：" .. tostring(st.wake))
	-- 寫名字：一樣都不倒
	for field, text in pairs({ target = "陶鍋", with = "鍋" }) do
		st, tag = pots()
		local intent = { action = "fill_waterskin", target = tag[CLAY.empty], with = tag[IRON_FULL] }
		intent[field] = text
		island_actors.ACT.fill_waterskin(st, intent)
		T.eq(st.wake, island_refs.say.no_ref(field, text, "沒裝"), field .. " 寫「" .. text .. "」：R2")
		T.eq(has(st, IRON_FULL), 1, field .. " 寫名字：鐵鍋還是滿的")
		T.eq(has(st, CLAY.empty), 1, field .. " 寫名字：陶鍋還是空的")
	end
	-- 寫了不是容器的那一行（米）：照那一行的資料講它不是容器（R6）
	st, tag = pots()
	island_actors.ACT.fill_waterskin(st, { action = "fill_waterskin", target = tag["island_items:rice"], with = tag[IRON_FULL] })
	T.check(st.wake and st.wake:find(tag["island_items:rice"], 1, true) and st.wake:find("可是它不是", 1, true), "米不是容器：" .. tostring(st.wake))
	T.eq(has(st, IRON_FULL), 1, "寫了米：鐵鍋還是滿的")
	-- 同一口倒進自己：照實講
	st, tag = pots()
	island_actors.ACT.fill_waterskin(st, { action = "fill_waterskin", target = tag[IRON_FULL], with = tag[IRON_FULL] })
	T.eq(has(st, IRON_FULL), 1, "倒進自己：沒倒")
	T.check(st.wake and st.wake:find("另一個裝著水的容器", 1, true), "倒進自己照實講：" .. tostring(st.wake))
end)

case("對象指名：指名熟鹿肉、身上只有生的，不會生吞生鹿肉", function()
	-- D70：吃的就是 target 寫的那一行。身上只有生的：寫熟鹿肉這個名字＝R2、寫一個不在輸入裡的號＝R3，都不會吃到生的
	local RAW, COOKED = "island_items:venison_raw", "island_items:venison_cooked"
	local st = fake({ { name = RAW, count = 30 } })
	local tag = held_refs(st)
	island_actors.ACT.eat(st, { action = "eat", target = "熟鹿肉" })
	T.eq(st.act.kind, "idle", "沒有開始吃")
	T.eq(st.wake, "對象寫的是「熟鹿肉」，沒有編號，沒吃", "寫名字照實回報（R2）")
	island_actors.ACT.eat(st, { action = "eat", target = "[999]" })
	T.eq(st.wake, "這一次的輸入裡沒有 [999]，沒吃", "號不在輸入裡（R3）")
	T.eq(st.held[1].count, 30, "生鹿肉沒動")
	T.eq(st.act.kind, "idle", "還是沒有開始吃")
	-- 兩樣都有：寫熟的那一行就吃熟的
	st.held[2] = { name = COOKED, count = 1 }
	tag = held_refs(st)
	island_actors.ACT.eat(st, { action = "eat", target = tag[COOKED] })
	T.eq(st.act.hand, COOKED, "拿的是熟鹿肉")
	-- 寫生的那一行：吃生的（他寫的就是那一行）
	st.act = { kind = "idle" }
	island_actors.ACT.eat(st, { action = "eat", target = tag[RAW] })
	T.eq(st.act.hand, RAW, "拿的是生鹿肉")
end)

case("對象指名：指名吃刺莓、身上沒有，不會改成喝水囊", function()
	local st = fake({ { name = "island_items:waterskin_full", count = 1 } })
	local tag = held_refs(st)
	island_actors.ACT.eat(st, { action = "eat", target = "那叢上的刺莓" })
	T.eq(st.wake, "對象寫的是「那叢上的刺莓」，沒有編號，沒吃", "寫名字照實回報（R2）")
	T.eq(st.held[1].name, "island_items:waterskin_full", "水囊還是滿的")
	-- 寫了水囊那一行去吃：它不是能直接吃的東西（R6），不替他改成喝
	island_actors.ACT.eat(st, { action = "eat", target = tag["island_items:waterskin_full"] })
	T.eq(st.wake, tag["island_items:waterskin_full"] .. " 水囊在身上，可是它不是能直接吃的東西，沒吃", "R6")
	T.eq(st.act.kind, "idle", "沒有開始喝")
	T.eq(st.held[1].name, "island_items:waterskin_full", "水囊還是滿的（寫了水囊）")
end)

-- 2027-01-01 Ken 裁示：吃和喝是兩個動作。以前沒指名、身上沒吃的時，世界替他把水囊喝了
case("沒指名、身上只有一筒水：吃不會改成喝，水量不變，照實回報沒有吃的", function()
	local st = fake({ { name = "island_items:bamboo_tube_full", count = 1 } })
	st.body.water_deficit = 2
	local tag = held_refs(st)
	island_actors.ACT.eat(st, { action = "eat", target = "" })
	T.eq(st.act.kind, "idle", "沒有開始喝")
	T.eq(st.wake, "沒寫要吃哪一樣，沒吃", "沒寫照實回報（R1）")
	T.eq(st.held[1].name, "island_items:bamboo_tube_full", "竹筒還是滿的")
	T.eq(st.held[1].count, 1, "竹筒還是一筒")
	T.eq(st.body.water_deficit, 2, "身體的缺水沒變")
	-- 寫了裝著水的竹筒那一行也一樣：它不是能直接吃的東西（R6），不替他喝
	island_actors.ACT.eat(st, { action = "eat", target = tag["island_items:bamboo_tube_full"] })
	T.eq(st.wake, tag["island_items:bamboo_tube_full"] .. " 竹筒在身上，可是它不是能直接吃的東西，沒吃", "R6")
	T.eq(st.act.kind, "idle", "寫了竹筒也沒有開始喝")
	T.eq(st.held[1].name, "island_items:bamboo_tube_full", "竹筒還是滿的（指名）")
	T.eq(st.body.water_deficit, 2, "身體的缺水沒變（指名）")
end)

-- 喝水照喝的量算時間（SPEC §4.3 喝水、附錄 B「喝水的速度」）：不開引擎，用 step 同一份 busy_step 推
local function drink_fake(deficit)
	local st = fake({ { name = "island_items:waterskin_full", count = 1 } })
	st.body.water_deficit = deficit
	-- target 寫水囊那一行：喝的就是身上的水囊（不必開引擎）
	local tag = held_refs(st)
	island_actors.ACT.drink(st, { action = "drink", target = tag["island_items:waterskin_full"] })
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
	-- D70：craft 的 target 寫做法編號。玉石（礦裡挖的）沒有做法：寫名字（連著材料、說明）＝沒有做法編號，
	-- 什麼也沒做、材料一樣不動——不會把提到的材料當成品，也不替他試做
	local tag = held_refs(st)
	for _, t in ipairs({ "玉石：用布、繩子", "玉石：用身上的竹竿和繩子試做", "用身上的布和繩子做玉石", "玉石" }) do
		st.act = { kind = "idle" }
		st.wake = nil
		island_actors.ACT.craft(st, { action = "craft", target = t,
			with = tag["island_items:cloth"] .. " " .. tag["island_items:rope"] })
		T.eq(st.wake, "對象寫的是「" .. t .. "」，沒有做法編號，什麼也沒做", "「" .. t .. "」：R2（做法）")
		T.eq(st.act.kind, "idle", "「" .. t .. "」：沒有開始做")
	end
	T.eq(#st.held, 3, "身上的東西一樣不少")
	T.eq(st.held[1].count + st.held[2].count + st.held[3].count, 6, "材料沒有動")
	-- 配方以外的做法編號（挖井）不是加工的做法：照實講
	local well = island_refs.method_tag("dig:well")
	island_actors.ACT.craft(st, { action = "craft", target = well })
	T.check(st.wake and st.wake:find("不是加工的做法", 1, true), "寫挖井的號去加工：" .. tostring(st.wake))
	T.eq(st.act.kind, "idle", "挖井的號：沒有開始做")
end)

case("對象指名：加工的成品照最先出現的配方名稱認，材料段、說明文字不算", function()
	-- D70：世界不再從字裡認成品。做哪一條＝target 寫的做法編號指到的那一條（材料段、說明文字寫在別的欄也不影響）；
	-- 原本靠字認的每一條，現在寫它的做法編號就是它、寫原本那串字＝沒有做法編號（R2），一樣都不做
	local R = island_refs
	local st = fake({})
	held_refs(st)
	local function id(target)
		local q = R.query(st, { action = "craft", target = target }, "craft")
		local m = q:method()
		return m and m.recipe and m.recipe.id, q.err
	end
	local by_id = {}
	for _, r in ipairs(island_items.RECIPES) do
		by_id[r.id] = r
	end
	for text, rid in pairs({ ["石斧：綁上木柄"] = "stone_axe", ["把竹竿削尖"] = "sharp_bamboo", ["把稻穀舂成米"] = "hull_rice",
		["熟鹿肉（一塊）"] = "roast_venison", ["用纖維搓繩"] = "twine_fiber", ["竹牆片，放北邊"] = "bamboo_wall",
		["用竹竿和繩子做竹籬"] = "bamboo_fence", ["漁網"] = "fishing_net", ["織布"] = "weave_strip", ["布衣"] = "sew_clothes",
		["用苧麻纖維績麻"] = "spin_thread", ["水囊（空）：用皮革、筋"] = "leather_waterskin", ["用骨頭磨一根骨針"] = "bone_needle" }) do
		T.check(by_id[rid], "有這條配方：" .. rid)
		local tag = R.recipe_tag(by_id[rid])
		T.eq(id(tag), rid, tag .. " 就是 " .. rid)
		T.eq(id(tag .. " " .. text), rid, "做法編號後面多寫的字不影響：" .. rid)
		local got, err = id(text)
		T.eq(got, nil, "「" .. text .. "」不認成哪一條")
		T.eq(err, "對象寫的是「" .. text .. "」，沒有做法編號，什麼也沒做", "「" .. text .. "」：R2（做法）")
	end
	for _, text in ipairs({ "玉石", "繩子和布做玉石", "把石頭磨成鏡子" }) do
		T.eq(id(text), nil, "沒有做法的東西也一樣是 R2：" .. text)
	end
end)

case("對象指名：名字互相包住的兩樣各有各的號，寫哪一個就是哪一個；寫名字、寫錯樣都照實回報、什麼都不做", function()
	-- D70：原本這裡驗「從字裡挑對名字」（水囊（空）／水囊（滿）、山豬／豬、椰子／野果）。現在世界不從字裡認：
	-- 兩樣東西叫法互相包住也各有一個號，寫哪一個號就是哪一個；寫名字＝R2
	local R = island_refs
	local FULL, EMPTY, RAW = "island_items:waterskin_full", "island_items:waterskin_empty", "island_items:venison_raw"
	local function skins()
		local st = fake({ { name = FULL, count = 1 }, { name = EMPTY, count = 1 }, { name = RAW, count = 2 } })
		return st, held_refs(st)
	end
	local st, tag = skins()
	T.check(tag[FULL] ~= tag[EMPTY], "滿的、空的水囊各一個號")
	island_actors.ACT.drink(st, { action = "drink", target = tag[FULL] })
	T.eq(st.act.hand, FULL, "寫滿的那一行：喝的是滿的水囊")
	st, tag = skins()
	island_actors.ACT.drink(st, { action = "drink", target = tag[EMPTY] })
	T.eq(st.wake, tag[EMPTY] .. " " .. island_actors.short_zh(EMPTY) .. "在身上，可是它不是水或裝著水的容器，沒喝",
		"寫空的那一行：照實講它不是裝著水的（R6），不替他換成滿的")
	T.eq(st.held[1].name, FULL, "滿的水囊沒動")
	for _, text in ipairs({ "水囊（空）", "喝水囊裡的水", "水", "溪水", "拿那個東西" }) do
		island_actors.ACT.drink(st, { action = "drink", target = text })
		T.eq(st.wake, "對象寫的是「" .. text .. "」，沒有編號，沒喝", "「" .. text .. "」：R2")
		T.eq(st.act.kind, "idle", "「" .. text .. "」：沒有開始喝")
	end
	T.eq(st.held[1].name, FULL, "寫名字：滿的水囊還是滿的")
	-- 看得到的兩頭動物（山豬、豬）、兩棵樹（椰子樹、九芎）：號指到的就是那一個，不看叫法
	local reg = st.refs
	R.add(reg, { no = 301, kind = "animal", zh = "一頭豬", pos = { x = 2, y = 1, z = 0 } })
	R.add(reg, { no = 302, kind = "animal", zh = "一頭山豬", pos = { x = 3, y = 1, z = 0 } })
	-- 動物「還在不在」看世界裡的那一隻：純計算沒有實體，這裡擺兩個只回答位置的替身，做完拿掉
	for no, sp in pairs({ [301] = "pig", [302] = "boar" }) do
		local p = reg[no].pos
		core.luaentities["pure_stand_in_" .. no] = { _sp = sp, _ref_no = no, object = { get_pos = function() return p end } }
	end
	R.add(reg, { no = 303, kind = "tree", zh = "椰子樹", pos = { x = 0, y = 1, z = 2 } })
	R.add(reg, { no = 304, kind = "tree", zh = "九芎（結了野果）", pos = { x = 0, y = 1, z = 3 } })
	local ok, err = pcall(function()
		for no, action in pairs({ [301] = "attack", [302] = "attack", [303] = "gather", [304] = "gather" }) do
			local got = R.query(st, { target = R.tag(no) }, action):target()
			T.eq(got and got.no, no, action .. " 寫 " .. R.tag(no) .. "：就是那一個")
		end
		for text, action in pairs({ ["山豬"] = "attack", ["豬"] = "attack", ["摘野果"] = "gather", ["九芎上的野果"] = "gather" }) do
			local q = R.query(st, { target = text }, action)
			T.eq(q:target(), nil, "「" .. text .. "」不認成哪一個")
			T.check(q.err and q.err:find("對象寫的是「" .. text .. "」，沒有編號", 1, true), "「" .. text .. "」：R2（" .. tostring(q.err) .. "）")
		end
	end)
	core.luaentities.pure_stand_in_301, core.luaentities.pure_stand_in_302 = nil, nil
	assert(ok, err)
	-- 生火：with 寫的柴就是那一根。寫的那一行不在了＝照實講（R4），不改燒身上的枝柴
	local AT = "(1, 1, 0)"
	on_ground({}, function()
		local fs = fake({ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 1 },
			{ name = "island_items:bamboo_pole", count = 1 } })
		local ft = held_refs(fs)
		local with = ft["island_items:flint_steel"] .. " " .. ft["island_items:bamboo_pole"]
		island_actors.ACT.start_fire(fs, { action = "start_fire", at = AT, with = with })
		T.check(fs.act.kind == "busy", "with 寫了竹竿就用竹竿開始生火：" .. tostring(fs.wake))
		fs.held[3] = nil
		fs.act = { kind = "idle" }
		island_actors.ACT.start_fire(fs, { action = "start_fire", at = AT, with = with })
		T.eq(fs.wake, ft["island_items:bamboo_pole"] .. " 竹竿已經不在那裡了，沒生火", "寫的那根竹竿不在了：R4")
		T.eq(fs.act.kind, "idle", "沒有改燒枝柴")
		T.eq(fs.held[2].count, 1, "枝柴沒動")
		-- 原木點不著火（SPEC §3.5.1 添柴：只添得進燒得正旺的火）：with 寫了原木照實講；沒寫柴＝R9
		local lg = fake({ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:log", count = 1 } })
		local lt = held_refs(lg)
		island_actors.ACT.start_fire(lg, { action = "start_fire", at = AT,
			with = lt["island_items:flint_steel"] .. " " .. lt["island_items:log"] })
		T.eq(lg.wake, lt["island_items:log"] .. " 原木整根點不著火，沒生火", "原木生不了火")
		T.eq(lg.act.kind, "idle", "原木：沒開始生火")
		island_actors.ACT.start_fire(lg, { action = "start_fire", at = AT, with = lt["island_items:flint_steel"] })
		T.eq(lg.wake, "with 沒寫柴；身上的柴有 " .. lt["island_items:log"] .. " 原木，沒生火", "沒寫柴：R9，不替他挑")
		T.eq(lg.act.kind, "idle", "沒寫柴：沒開始生火")
	end)
	-- 吃：寫了米那一行，米不是能直接吃的東西（R6）
	local st2 = fake({ { name = "island_items:rice", count = 1 } })
	local t2 = held_refs(st2)
	island_actors.ACT.eat(st2, { action = "eat", target = t2["island_items:rice"] })
	T.eq(st2.wake, t2["island_items:rice"] .. " " .. island_actors.short_zh("island_items:rice") .. "在身上，可是它不是能直接吃的東西，沒吃",
		"身上有米，但米不是能直接吃的")
	T.eq(st2.held[1].count, 1, "米沒動")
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
-- 打與受傷（SPEC §3.5.1 拿來打、§4.1 受傷與失血；D43）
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
	-- 劍最利、砍人最強（Ken）：鐵劍 ＞ 銅劍 ＞ 石劍 ＞ 其他每一樣；木劍沒有刃口，是鈍的
	local iron_sword, copper_sword = dmg("iron_sword"), dmg("copper_sword")
	T.check(iron_sword > copper_sword and copper_sword > sword, ("鐵劍 %.2f ＞ 銅劍 %.2f ＞ 石劍 %.2f")
		:format(iron_sword, copper_sword, sword))
	T.eq(select(2, dmg("wooden_sword")), "blunt", "木劍是鈍的")
	for name, s in pairs(island_items.STRIKE) do
		if s.edge or s.point then
			T.check(s.sharp and s.sharp > 0 and s.sharp <= 1, name .. " 有刃或有尖，要填利度")
			T.check(island_body.strike_of(island_items.strike_props(name)) <= iron_sword, name .. " 不會比鐵劍傷得重")
		else
			T.eq(s.sharp, nil, name .. " 是鈍的，沒有利度")
		end
	end
	local S = island_items.STRIKE
	T.check(S["island_items:iron_sword"].sharp > S["island_items:copper_sword"].sharp
		and S["island_items:copper_sword"].sharp > S["island_items:stone_sword"].sharp, "利度：鐵劍、銅劍、石劍")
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
		"island_actors/init.lua", "island_actors/aid.lua", "island_actors/fight.lua", "island_actors/mine.lua", "island_actors/firing.lua", "island_actors/butcher.lua", "island_actors/husbandry.lua", "island_actors/cart.lua", "island_actors/family.lua", "island_actors/smelt.lua", "island_brain/init.lua" }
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

-- 看不看得到（SPEC §4.2）：island_sight 的算數、遮蔽、彙整；快照怎麼用它
-- ------------------------------------------------------------------
local Sg = island_sight
local function say(fmt, ...)
	core.log("action", "[selftest] 　" .. fmt:format(...))
end
local DAY = Sg.conditions(12, 0, 0)

local NIGHT_DARK = Sg.conditions(0, 22.1, 0) -- 登島後第 22 天半夜：月亮不在天上
local NIGHT_MOON = Sg.conditions(0, 7.36, 0) -- 滿月的半夜
local PERSON = { size = math.sqrt(island_actors.BODY.height * island_actors.BODY.width), detail = island_actors.BODY.face }
local function lvl(t, d, cond)
	return Sg.level(t, d, cond or DAY)
end

case("看不看得到：同一個東西越遠級數越低——認出、辨認、察覺、看不到；大的比小的看得遠", function()
	-- 人（高 1.7、寬 0.6、臉 0.2 公尺）白天：54 公尺內認得出是誰、434 內看得出是人、1736 內知道有東西
	T.eq(lvl(PERSON, 40), Sg.IDENTIFY, "四十公尺的人認得出是誰")
	T.eq(lvl(PERSON, 60), Sg.RECOGNIZE, "六十公尺的人只看得出是個人")
	T.eq(lvl(PERSON, 400), Sg.RECOGNIZE, "四百公尺還看得出是個人")
	T.eq(lvl(PERSON, 500), Sg.DETECT, "五百公尺只知道那裡有東西")
	T.eq(lvl(PERSON, 1800), Sg.NONE, "一千八百公尺看不到")
	say("人：白天認出 %.0f／辨認 %.0f／察覺 %.0f 公尺", Sg.range(PERSON, 3, DAY), Sg.range(PERSON, 2, DAY), Sg.range(PERSON, 1, DAY))
	-- 大小是資料：動物用碰撞箱、地上的東西用重量
	local deer = { size = Sg.size_of_box({ -0.5, 0, -0.5, 0.5, 1.2, 0.5 }) }
	local lizard = { size = Sg.size_of_box({ -0.12, 0, -0.12, 0.12, 0.15, 0.12 }) }
	T.check(Sg.range(deer, 3, DAY) > 250 and Sg.range(lizard, 3, DAY) < 60, "鹿比蜥蜴看得遠得多")
	local skin, pile = { size = Sg.size_of_kg(2.1) }, { size = Sg.size_of_kg(300) }
	T.check(math.abs(Sg.size_of_kg(500) - 1) < 1e-6, "五百公斤的一堆＝一公尺見方")
	T.check(Sg.range(skin, 3, DAY) < 50 and Sg.range(pile, 3, DAY) > 200, "成堆的貨比一個水囊看得遠："
		.. Sg.range(skin, 3, DAY) .. "／" .. Sg.range(pile, 3, DAY))
	-- 山那麼大的東西，整座島上任何地方都看得出來
	T.eq(lvl({ size = 300 }, 1000), Sg.IDENTIFY, "一公里外的山")
	-- 級數只會隨距離往下掉
	local last = Sg.IDENTIFY
	for d = 1, 2000, 7 do
		local l = lvl(PERSON, d)
		T.check(l <= last, "距離 " .. d .. " 級數變高了")
		last = l
	end
end)

case("看不看得到：日夜與月光、被火光照亮的人、自己發光的火", function()
	T.eq(DAY.regime, "day", "正午是白天")
	T.eq(Sg.conditions(18, 0, 0).regime, "twilight", "十八點是晨昏")
	T.eq(NIGHT_DARK.regime, "night", "半夜")
	T.check(NIGHT_DARK.moon == 0 and NIGHT_MOON.moon > 0.95, "月相：第 22 天半夜沒有月亮、第 7 天半夜滿月（"
		.. NIGHT_DARK.moon .. "／" .. NIGHT_MOON.moon .. "）")
	T.check(math.abs(NIGHT_DARK.acuity - Sg.C.acuity_starlight) < 0.01, "沒有月亮＝星光")
	T.check(math.abs(NIGHT_MOON.acuity - Sg.C.acuity_full_moon) < 0.3, "滿月")
	local twilight = Sg.conditions(18, 0, 0)
	local r_day, r_tw, r_moon, r_dark = Sg.range(PERSON, 2, DAY), Sg.range(PERSON, 2, twilight),
		Sg.range(PERSON, 2, NIGHT_MOON), Sg.range(PERSON, 2, NIGHT_DARK)
	say("看得出是個人：白天 %.0f、晨昏 %.0f、滿月 %.0f、無月 %.0f 公尺", r_day, r_tw, r_moon, r_dark)
	T.check(r_day > r_tw and r_tw > r_moon and r_moon > r_dark, "越暗看得越近")
	T.check(r_dark > 15 and r_dark < 30, "沒有月亮的夜裡二十公尺左右看得出是個人：" .. r_dark)
	-- 夜裡站在火邊（被照亮）的人照晨昏算
	local lit = { size = PERSON.size, detail = PERSON.detail, lit = true }
	T.eq(lvl(PERSON, 100, NIGHT_DARK), Sg.NONE, "夜裡一百公尺外的人看不到")
	T.eq(lvl(lit, 100, NIGHT_DARK), Sg.RECOGNIZE, "他站在火邊就看得出是個人")
	-- 火焰：夜裡不受光線影響，白天反而淡
	local flame = { size = 0.5, glow = true, day_contrast = 0.1 }
	T.check(Sg.range(flame, 2, NIGHT_DARK) > 200, "夜裡兩百公尺外看得出是一堆火")
	T.check(Sg.range(flame, 2, DAY) < 80, "白天要近得多：" .. Sg.range(flame, 2, DAY))
	T.eq(Sg.range(flame, 2, NIGHT_DARK), Sg.range(flame, 2, NIGHT_MOON), "有沒有月亮，火看起來一樣")
	-- 火焰多大照火的樣子（island_nodes.FIRE.flame_m）：每一種樣子都有大小，火越小看得出是一堆火的距離越近
	local F = island_nodes.FIRE
	local function fire_range(size, cond)
		return math.floor(Sg.range({ size = F.flame_m[size], glow = true,
			day_contrast = island_actors.FIRE_SIGHT.flame_day_contrast }, Sg.RECOGNIZE, cond))
	end
	for size in pairs(F.size_zh) do
		T.check(F.flame_m[size], "火的樣子「" .. size .. "」沒寫火焰多大")
	end
	say("看得出是一堆火（白天／夜裡，公尺）：燒得正旺 %d／%d、火小了 %d／%d、只剩餘燼 %d／%d",
		fire_range("lively", DAY), fire_range("lively", NIGHT_DARK), fire_range("low", DAY), fire_range("low", NIGHT_DARK),
		fire_range("embers", DAY), fire_range("embers", NIGHT_DARK))
	T.check(fire_range("lively", DAY) > fire_range("low", DAY) and fire_range("low", DAY) > fire_range("embers", DAY),
		"白天：火越小越要走近")
	T.check(fire_range("embers", NIGHT_DARK) < 50 and fire_range("embers", DAY) < 15, "餘燼夜裡四十幾公尺、白天十幾公尺內才看得出來")
end)

case("看不看得到：雨、草叢裡的小東西、在動的東西", function()
	T.eq(Sg.visibility_m(0), math.huge, "沒下雨能見度不設限")
	T.check(Sg.visibility_m(50) > 800 and Sg.visibility_m(50) < 1000, "一小時五十公釐的大雨能見度九百公尺上下：" .. Sg.visibility_m(50))
	local rain = Sg.conditions(12, 0, 50)
	T.check(Sg.range(PERSON, 2, rain) < Sg.range(PERSON, 2, DAY) * 0.7, "大雨裡看得出是人的距離短了三成以上："
		.. Sg.range(PERSON, 2, rain))
	T.eq(lvl({ size = 300 }, 1000, rain), Sg.NONE, "大雨裡一公里外的山看不到")
	T.eq(lvl({ size = 300 }, 400, rain), Sg.IDENTIFY, "四百公尺外的還在")
	-- 草叢裡的小東西（對比 0.1）要走近三倍多
	local open_, hidden = { size = Sg.size_of_kg(1.5) }, { size = Sg.size_of_kg(1.5), contrast = 0.1 }
	T.check(Sg.range(hidden, 3, DAY) < 14 and Sg.range(open_, 3, DAY) > 30, "草叢裡的斧頭十四公尺內才認得出來、沙地上三十公尺外就行："
		.. Sg.range(hidden, 3, DAY) .. "／" .. Sg.range(open_, 3, DAY))
	T.eq(lvl(hidden, 15), Sg.RECOGNIZE, "十五公尺外只看得出地上有東西")
	-- 動的比不動的容易察覺，而且不受草叢影響；辨認、認出不變
	local still = { size = 0.4, contrast = 0.1 }
	local moving = { size = 0.4, contrast = 0.1, moving = true }
	T.check(Sg.range(moving, 1, DAY) > Sg.range(still, 1, DAY) * 5, "動的察覺得遠：" .. Sg.range(moving, 1, DAY) .. "／" .. Sg.range(still, 1, DAY))
	T.eq(Sg.range(moving, 2, DAY), Sg.range(still, 2, DAY), "動不動不影響看不看得出是什麼")
end)

-- 遮蔽用的假世界：平地（高 0）；blocks＝哪幾格是什麼；hill＝遠處的天然地形
local function env_of(blocks, ground)
	return {
		near_m = 60,
		block = function(p)
			return blocks and blocks[math.floor(p.x + 0.5) .. "," .. math.floor(p.y + 0.5) .. "," .. math.floor(p.z + 0.5)]
		end,
		ground = ground or function() return 0 end,
	}
end

case("視線：牆和樹幹擋得住、枝葉擋人不擋火光、目標自己那一格不算、站得高看得過去", function()
	local eye, target = { x = 0, y = 2, z = 0 }, { x = 40, y = 2, z = 0 }
	T.check(Sg.clear(eye, target, env_of()), "空地上看得到")
	T.check(not Sg.clear(eye, target, env_of({ ["20,2,0"] = "solid" })), "中間有牆")
	T.check(not Sg.clear(eye, target, env_of({ ["20,2,0"] = "leaves" })), "中間有枝葉：擋住人")
	T.check(Sg.clear(eye, target, env_of({ ["20,2,0"] = "leaves" }), { leaves_ok = true }), "火光穿得過枝葉")
	T.check(Sg.clear(eye, target, env_of({ ["40,2,0"] = "solid", ["0,2,0"] = "solid" })), "兩端自己那一格不算擋住")
	T.check(Sg.clear(eye, target, env_of({ ["20,4,0"] = "solid" })), "頭上的東西不擋")
	-- 遠處的天然地形：兩百公尺外的人，中間一百公尺處有一道十公尺高的土丘
	local hill = function(x) return (x > 95 and x < 105) and 10 or 0 end
	local far = { x = 200, y = 2, z = 0 }
	T.check(not Sg.clear(eye, far, env_of(nil, hill)), "被土丘擋住")
	T.check(Sg.clear({ x = 0, y = 30, z = 0 }, far, env_of(nil, hill)), "站到三十公尺高的地方就看得過去")
	-- 沒載入的格子照天然地形判斷
	local unknown = env_of()
	unknown.block = function() return "unknown" end
	unknown.ground = function(x) return (x > 18 and x < 22) and 5 or 0 end
	T.check(not Sg.clear(eye, target, unknown), "沒載入的地方有土坡")
end)

case("視線：遠處的樹林看不穿，從樹冠上面看得過去；山那麼大的目標不被樹擋", function()
	-- 六十公尺外開始是密林（每公尺碰到樹幹的機率 1/18，樹冠在離地 3–8 公尺）
	local forest = function(x)
		if x > 60 then
			return 0, 1 / 18, 0.22, 3, 8
		end
		return 0
	end
	local eye = { x = 0, y = 2, z = 0 }
	T.check(Sg.clear(eye, { x = 70, y = 2, z = 0 }, env_of(nil, forest)), "林子邊上的人看得到")
	T.check(not Sg.clear(eye, { x = 120, y = 2, z = 0 }, env_of(nil, forest)), "林子裡六十公尺深的人看不到")
	T.check(Sg.clear({ x = 0, y = 40, z = 0 }, { x = 300, y = 40, z = 0 }, env_of(nil, forest)), "從樹冠上面看過去沒有東西擋")
	T.check(not Sg.clear({ x = 0, y = 6, z = 0 }, { x = 120, y = 6, z = 0 }, env_of(nil, forest)), "穿過樹冠那一層：枝葉擋住")
	T.check(Sg.clear({ x = 0, y = 6, z = 0 }, { x = 120, y = 6, z = 0 }, env_of(nil, forest), { leaves_ok = true, no_forest = true }),
		"火光、煙不算遠處的樹")
	T.check(Sg.clear(eye, { x = 300, y = 100, z = 0 }, env_of(nil, forest), { vast = true }), "山頂不被樹擋")
	T.check(not Sg.clear(eye, { x = 300, y = 100, z = 0 }, env_of({ ["3,3,0"] = "leaves" }, forest), { vast = true }),
		"可是人站在枝葉底下、屋頂底下就看不到山")
end)

-- 東岸沙灘上的一處：乾的（比海面高一格），南北各一兩百公尺內沒有比它高的地。
-- 地形是真的島（雜訊照引擎的種子算；puretest 與引擎測試同一座），不是基準剖面：原本取的 (480,0)
-- 在真的島上是一窪水深一公尺的潟湖，岸外還有一道沙洲——站在裡面看不到海，也看不到十公尺外高一公尺的地後面的人
local BEACH_X, BEACH_Z = 480, 80

-- 站在 (x,z) 的地上，白天看得到哪些地形大目標（沒載入的世界：全部照天然地形）
local function land_seen(x, z, cond)
	local eye = { x = x, y = island_mapgen.height(x, z) + 2, z = z }
	local env = { near_m = 60, block = function() return "unknown" end, ground = island_mapgen.ground }
	local seen = {}
	for _, lm in ipairs(island_mapgen.landmarks(x, z)) do
		if Sg.level({ size = lm.size }, vector.distance(eye, lm), cond or DAY) >= Sg.RECOGNIZE then
			local o = lm.vast and { vast = true } or nil
			local ok = Sg.clear(eye, lm, env, o)
			for _, p in ipairs(lm.also or {}) do
				ok = ok or Sg.clear(eye, p, env, o)
			end
			seen[lm.key] = ok or nil
		end
	end
	return seen
end

case("遠處的地形：不載入地圖，照 mapgen 的算式知道山、海、沙灘、樹林、溪、湖在哪，看不看得到照地形算", function()
	local beach = land_seen(BEACH_X, BEACH_Z)
	T.check(island_mapgen.height(BEACH_X, BEACH_Z) > 0, "取的那一點在水面上")
	T.check(beach.peak and beach.sea and beach.forest, "沙灘上：看得到山頂、海、樹林")
	T.check(not beach.lake and not beach.stream, "沙灘上：看不到山頂的湖、幾百公尺外的溪")
	local inland = land_seen(350, 0)
	T.check(inland.forest and inland.beach and not inland.sea, "平原裡一百五十公尺深：看得到樹林和沙灘，海被疏林擋住")
	local slope = land_seen(100, 10)
	T.check(slope.sea and not slope.lake, "山坡上：越過樹冠看得到海；湖在火口裡，看不到")
	local rim = land_seen(45, 0)
	T.check(rim.lake and rim.sea, "火口緣上：看得到湖，也看得到海")
	local valley = land_seen(250, 250)
	T.check(valley.stream, "站在溪谷裡看得到溪")
	-- 每一種最多一個：快照的「遠處」欄不會超過六句
	T.check(#island_mapgen.landmarks(350, 40) <= 6, "最多六個")
	-- 夜裡沒有月亮：山的輪廓還在，五公尺寬的溪要走近
	T.check(land_seen(BEACH_X, BEACH_Z, NIGHT_DARK).peak, "夜裡看得到山的輪廓")
	T.eq(Sg.level({ size = 5 }, 150, NIGHT_DARK), Sg.DETECT, "夜裡一百五十公尺外的溪看不出是溪")
end)

case("快照長度：遠處同方位同遠近的併成一句；整欄有上限，人優先、會動的其次，留下來的由近到遠", function()
	local far = {}
	for i = 1, 5 do
		far[i] = { d = 100 + i, noun = "人", unit = "個", where = "北，一兩百步外", pri = Sg.PRI_PERSON }
	end
	far[6] = { d = 90, noun = "人", unit = "個", where = "北，一兩百步外", tail = "正往東走", pri = Sg.PRI_PERSON }
	far[7] = { d = 300, noun = "有東西", where = "西，很遠的地方", tail = "在動", pri = Sg.PRI_MOVING }
	far[8] = { d = 310, noun = "有東西", where = "西，很遠的地方", tail = "在動", pri = Sg.PRI_MOVING }
	local g = Sg.group(far)
	T.eq(#g, 3, "八樣東西併成三句")
	T.eq(g[1][2], "5 個人（北，一兩百步外）", "五個人一句")
	T.eq(g[1][1], 101, "距離取最近的那一個")
	T.eq(g[2][2], "一個人（北，一兩百步外）正往東走", "樣子不同的另外一句")
	T.eq(g[3][2], "有東西（西，很遠的地方）在動", "只察覺到的不數幾個")
	-- 上限：三十句裡留六句
	local list = {}
	for i = 1, 30 do
		list[i] = { i, "樹" .. i }
	end
	list[#list + 1] = { 400, "遠處的人", Sg.PRI_PERSON }
	list[#list + 1] = { 500, "遠處在動的東西", Sg.PRI_MOVING }
	local kept, dropped = Sg.pick(list, 6)
	T.eq(#kept, 6, "留六句")
	T.eq(dropped, 26, "擠掉二十六句")
	T.eq(kept[5][2], "遠處的人", "人留著（排在後面是因為遠）")
	T.eq(kept[6][2], "遠處在動的東西", "會動的留著")
	T.eq(kept[1][2] .. kept[4][2], "樹1樹4", "其餘留最近的，由近到遠")
	T.eq(#Sg.pick(list, 100), 32, "沒超過上限就全留")
end)

-- 不開遊戲的假世界：地形照 mapgen 的算式（地面以下是石頭、以上是空的），沒有樹、沒有水、沒有任何實體；
-- 人是手工放的假角色。只驗「快照怎麼用 island_sight」這一段，引擎那一半在完整測試的 vision 組
local function in_fake_world(hour, fn)
	local fakes = {
		get_node = function(p)
			return { name = p.y <= island_mapgen.height(math.floor(p.x + 0.5), math.floor(p.z + 0.5))
				and "island_nodes:stone" or "air" }
		end,
		find_nodes_in_area = function() return {} end,
		find_nodes_in_area_under_air = function() return {} end,
		get_objects_inside_radius = function() return {} end,
		get_node_light = function() return 0 end,
		get_timeofday = function() return hour / 24 end,
	}
	local saved, air = {}, core.registered_nodes.air
	for k, f in pairs(fakes) do
		saved[k] = rawget(core, k)
		rawset(core, k, f)
	end
	core.registered_nodes.air = { walkable = false, groups = {}, description = "" }
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	local made = {}
	local function person(id, name, x, z)
		local pos = { x = x, y = island_mapgen.height(x, z) + 0.5, z = z }
		local st = { id = id, name = name, act = { kind = "idle" }, held = {}, known = {}, last_pos = pos,
			obj = { get_pos = function() return pos end } }
		island_actors.attach_body(st, 60, 30)
		island_actors.all()[id] = st
		made[#made + 1] = id
		return st, pos
	end
	local ok, err = xpcall(function() fn(person) end, debug.traceback)
	for _, id in ipairs(made) do
		island_actors.all()[id] = nil
	end
	island_weather.force = nil
	core.registered_nodes.air = air
	for k in pairs(fakes) do
		rawset(core, k, saved[k])
	end
	if not ok then
		error(err, 0)
	end
end
local function joined(list)
	return table.concat(list or {}, "｜")
end

case("快照：近的人認得出是誰、遠的只說有一個人、更遠的只說有東西在動、山另一邊的看不到；遠處欄講地形", function()
	in_fake_world(12, function(person)
		local me = person(9001, "看的人", BEACH_X, BEACH_Z)
		local near, near_pos = person(9002, "阿近", BEACH_X, BEACH_Z + 30)
		local far = person(9003, "阿遠", BEACH_X, BEACH_Z - 150)
		person(9005, "山後", -480, 0)
		me.known[9002], me.known[9003], me.known[9005] = "阿近", "阿遠", "山後"
		local snap = island_actors.snapshot(me)
		local seen = joined(snap["看到"])
		say("看到：%s", seen)
		say("遠處：%s", joined(snap["遠處"]))
		T.check(seen:find("阿近（南，幾十步外）站著", 1, true), "三十公尺外認得出是誰：" .. seen)
		T.check(seen:find("一個人（北，一兩百步外）", 1, true), "一百五十公尺外只看得出是個人：" .. seen)
		T.check(not seen:find("阿遠", 1, true), "認識的人遠了也叫不出名字")
		T.check(not seen:find("山後", 1, true) and not seen:find("西", 1, true), "山另一邊的人看不到")
		T.check(me.seen and me.seen[9002] and not me.seen[9003], "只記得認出來的人最後在哪")
		T.eq(me.sight["person_far"], "遠處的人", "遠處的人算一種看到的東西（一路走時會停）")
		local land = joined(snap["遠處"])
		T.check(land:find("山頂在西，很遠的地方", 1, true) and land:find("大海在東，不遠處", 1, true)
			and land:find("一片樹林在西，一兩百步外", 1, true), "遠處欄：" .. land)
		T.check(#snap["遠處"] <= 6, "遠處欄最多六句")
		T.eq(snap["時刻"], "中午", "白天的時刻不提月亮")
		-- 看著他走遠：認出來之後只要還看得出是個人，就還知道是誰
		near_pos.z = BEACH_Z + 150
		seen = joined(island_actors.snapshot(me)["看到"])
		T.check(seen:find("阿近（南", 1, true), "看著走遠的人還叫得出名字：" .. seen)
		-- 中間斷過（這一輪看不到），再出現就只是一個人
		near_pos.x, near_pos.z = -480, 0
		island_actors.snapshot(me)
		near_pos.x, near_pos.z = BEACH_X, BEACH_Z + 150
		seen = joined(island_actors.snapshot(me)["看到"])
		T.check(not seen:find("阿近", 1, true) and seen:find("一個人（南，一兩百步外）", 1, true), "斷過就認不出來：" .. seen)
		T.check(joined(island_actors.snapshot(me)["方位"]):find("最後看到阿近是在南", 1, true), "方位欄記得最後認出他的地方")
	end)
	-- 站在山上往下看：四百多公尺外沙灘上走動的人，只知道那裡有東西在動
	in_fake_world(12, function(person)
		local me = person(9001, "看的人", 70, 0)
		local mover, mp = person(9004, "阿動", 492, 0)
		local seen = joined(island_actors.snapshot(me)["看到"])
		say("山上看沙灘（不動）：%s", seen)
		T.check(seen:find("有東西（東，很遠的地方）", 1, true) and not seen:find("在動", 1, true), "站著不動的：只知道有東西：" .. seen)
		mover.act = { kind = "walk", target = { x = mp.x, y = mp.y, z = mp.z + 50 } }
		seen = joined(island_actors.snapshot(me)["看到"])
		T.check(seen:find("有東西（東，很遠的地方）在動", 1, true), "在走的：有東西在動：" .. seen)
		T.eq(me.sight["moving_far"], "遠處在動的東西", "遠處在動的東西算一種看到的東西")
	end)
end)

case("快照：夜裡沒有月亮，十五公尺外的人認不出來、一百五十公尺外的看不到；一大群遠處的人併成一兩句", function()
	local back = island_clock.now()
	island_clock.advance(22 * 86400 - back) -- 登島後第 22 天：半夜月亮不在天上
	in_fake_world(0, function(person)
		local me = person(9001, "看的人", BEACH_X, BEACH_Z)
		person(9002, "阿近", BEACH_X, BEACH_Z + 15)
		person(9003, "阿遠", BEACH_X, BEACH_Z - 150)
		local snap = island_actors.snapshot(me)
		local seen = joined(snap["看到"])
		T.check(seen:find("一個人（南，不遠處）", 1, true), "十五公尺外看得出是個人、認不出是誰：" .. seen)
		T.check(not seen:find("北", 1, true), "一百五十公尺外的看不到：" .. seen)
		T.eq(snap["時刻"], "深夜，沒有月光，很黑", "夜裡的時刻講有沒有月光")
	end)
	island_clock.advance(back - island_clock.now())
	in_fake_world(12, function(person)
		local me = person(9001, "看的人", BEACH_X, BEACH_Z)
		for i = 1, 30 do
			person(9100 + i, "遠" .. i, BEACH_X + (i % 3), BEACH_Z - 100 - i * 3)
		end
		local t0 = os.clock()
		local snap
		for _ = 1, 20 do
			me.land_cache = nil
			snap = island_actors.snapshot(me)
		end
		local seen = joined(snap["看到"])
		say("三十個遠處的人：%s（一輪 %.2f 毫秒；整份快照 %d 個字元）", seen, (os.clock() - t0) / 20 * 1000,
			#core.write_json(snap))
		T.check(#snap["看到"] <= 6, "三十個人併成幾句：" .. seen)
		T.check(seen:find("個人（北，一兩百步外）", 1, true), "講得出有幾個人：" .. seen)
	end)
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

-- 實局（2027-01-02，四艘船都有）：站在貨箱頂上的人走向幾步外的欖仁樹，腳比地面高一格，最低那層樹葉的頂面
-- 剛好在跨得上去的 2.3 m 內，一層一層踩上樹冠頂；站在上面撿枯枝＝「在下面，太低了，搆不到」。坡的上側走向樹也一樣
case("移動：樹葉撐不住人——跨得上去的高度內有樹葉也不踩上去（被東西擋住），從上面落下來穿過樹葉落到地面，樹冠底下照樣走得過", function()
	local BODY = island_actors.BODY
	-- 小世界：x ≤ 0 的地面高一格（頂面 y 11.5；貨箱頂、坡的上側），x ≥ 1 的地面頂面 y 10.5；
	-- 四格高的欖仁樹種在 (3, 3)（樹形拿 mapgen 用的同一份）：樹葉三層在 y 13、15、16，最低那層是 5×5、四個角上面沒有別的葉
	local cells = {}
	for _, c in ipairs(island_nodes.tree_cells("terminalia", 4)) do
		cells[(3 + c[1]) .. "," .. (10 + c[2]) .. "," .. (3 + c[3])] = c[4]
	end
	local function name_at(p)
		if p.y <= (p.x <= 0 and 11 or 10) then
			return "island_nodes:grass"
		end
		return cells[p.x .. "," .. p.y .. "," .. p.z] or "air"
	end
	local real_get, had_air = core.get_node, core.registered_nodes["air"]
	core.registered_nodes["air"] = had_air or { walkable = false }
	core.get_node = function(p)
		return { name = name_at(p) }
	end
	local ok, err = pcall(function()
		T.eq(core.registered_nodes[name_at({ x = 1, y = 13, z = 1 })].groups.leaves, 1, "前提：(1, 13, 1) 是樹冠最低那層的角")
		-- 高一格的地方斜著走向樹：樹冠的角擋在身前，頂面只高 2 m、上面是空的，也不踩上去
		local y, why = island_move.stand(1, 1, 11.5, BODY)
		T.check(y == nil and why == "obstacle", "樹葉不是踩得上去的頂面：" .. tostring(y) .. " " .. tostring(why))
		local np, _, status = island_move.advance({ x = 0, y = 11.5, z = 0 }, 2, 2, 1e9, BODY)
		T.eq(status, "obstacle", "被樹葉擋住，停在前面")
		near(np.y, 11.5, 1e-6, "人還在原來的高度，沒有上樹")
		-- 低的那一側：樹葉在頭上，從樹冠底下走到樹幹旁
		np, _, status = island_move.advance({ x = 8, y = 10.5, z = 3 }, 4, 3, 1e9, BODY)
		T.eq(status, "arrived", "樹冠底下走得過")
		near(np.y, 10.5, 1e-6, "腳踩在地面上")
		-- 從上面落下來（已經在樹冠上的人、腳下的東西沒了）：穿過樹葉落到地面
		near(island_move.stand(4, 3, 16.5, BODY), 10.5, 1e-6, "樹冠頂上的人落到地面")
		near(island_move.stand(1, 1, 13.5, BODY), 10.5, 1e-6, "最低那層樹葉上的人落到地面")
	end)
	core.get_node = real_get
	core.registered_nodes["air"] = had_air
	if not ok then
		error(err, 0)
	end
end)

-- SPEC §3.5.3「空手起步的鏈」、§3.5.1「取火」：不靠船貨也走得通，資料上逐項核對
case("空手起步：採集得到的東西出發，照配方表做得出石斧和火鑽；取火表、柴表、石器的倍數齊全", function()
	-- 徒手採得到的：枯枝、石塊、纖維、藤條、茅草（gather.lua 的來源；都不需要工具）
	local have = { [island_items.DEADWOOD.item] = true, ["island_items:stone"] = true, ["island_items:fiber"] = true,
		["island_items:rattan"] = true, ["island_items:thatch"] = true }
	local function tool_ok(r)
		if r.tool then
			return have[r.tool]
		end
		if not r.tool_group then
			return true
		end
		for name in pairs(have) do
			local def = core.registered_items[name] -- 構件是方塊，不是工具
			if def and (def.groups or {})[r.tool_group] then
				return true
			end
		end
		return false
	end
	-- 一輪一輪把做得出來的加進去，直到不再增加（不要火的配方才算：火是這條鏈的成果，不是前提）
	local grew = true
	while grew do
		grew = false
		for _, r in ipairs(island_items.RECIPES) do
			-- 沒有固定成品的做法（開爐、重打）不算在這條鏈裡
			local ok = r.product and not have[r.product] and not r.near_node and tool_ok(r)
			for iname in pairs(r.ingredients) do
				ok = ok and have[iname]
			end
			if ok then
				have[r.product], grew = true, true
			end
		end
	end
	for _, name in ipairs({ "island_items:sharp_stone", "island_items:rope", "island_items:handle",
		"island_items:fire_drill", "island_items:stone_axe" }) do
		T.check(have[name], "空手做得出來：" .. name)
	end
	T.check(not have["island_items:axe"] and not have["island_items:flint_steel"], "鐵斧、火石仍然只有船上有")

	-- 取火表：每一筆欄位齊全；至少有一種是空手做得出來的；要配的群組真的有物品
	local reachable = false
	for _, ig in ipairs(island_items.IGNITERS) do
		local label = ig.item or ig.zh
		T.check(ig.item or (ig.near_fire and ig.zh and ig.gone), "不是身上的東西就是身邊的火：" .. tostring(label))
		T.check(ig.mins > 0, "試一次多久：" .. label)
		for _, k in ipairs({ "dry", "damp", "rain" }) do
			T.check(ig.p[k] >= 0 and ig.p[k] <= 1 and (k == "dry" or ig.p[k] <= ig.p.dry), "機會在 0～1、越濕越難：" .. label)
		end
		if ig.p.dry < 1 then
			T.check(ig.fail and ig.fail_rain, "不一定成的要寫沒成的回報：" .. label)
		end
		if ig.with_group then
			T.check(ig.alone and island_items.group_names(ig.with_group) ~= "", "要配的那一類有東西：" .. label)
		end
		reachable = reachable or (ig.item and have[ig.item] and not ig.with_group) or false
	end
	T.check(reachable, "有一種取火的法子空手做得出來")
	for _, name in ipairs(island_items.TINDER) do
		T.check(core.registered_items[name] and have[name], "火絨是徒手採得到的：" .. name)
	end
	T.check((core.registered_items["island_items:knife"].groups.steel or 0) > 0
		and not (core.registered_items["island_items:sharp_stone"].groups or {}).steel, "鐵器才敲得出火星，石頭不算")

	-- 柴表：枯枝是另一種柴，燒得比枝柴短；說得出名字
	local frac = {}
	for _, f in ipairs(island_items.FUEL) do
		T.check(core.registered_items[f.name], "柴是真的物品：" .. f.name)
		frac[f.name] = f.frac
	end
	T.check(frac[island_items.DEADWOOD.item] < frac["island_items:branches"], "一把枯枝燒得比一根枝柴短")
	T.eq(island_items.fuel_names("、", "或"), "枝柴、枯枝、竹竿、斷掉的木柄或木炭", "柴的名字照表的順序（殘柴、點不著的原木不列；木炭在最後）")

	-- 石器比鐵器慢；鐵的和石的都在身上時拿鐵的
	T.eq(island_items.work_x("island_items:axe"), 1, "鐵斧是基準")
	T.check(island_items.work_x("island_items:stone_axe") > 1 and island_items.work_x("island_items:sharp_stone") > 1, "石斧、尖石比較慢")
	local st = fake({ { name = "island_items:stone_axe", count = 1, used = 300 }, { name = "island_items:axe", count = 1 },
		{ name = "island_items:sharp_stone", count = 1 } })
	T.eq(island_actors.entry_by_group(st, "axe").name, "island_items:axe", "鐵斧、石斧都有：用鐵斧（石斧比較舊也一樣）")
	T.eq(island_actors.entry_by_group(st, "carve").name, "island_items:sharp_stone", "沒有刀：尖石也算削得動的工具")
	st.held[#st.held + 1] = { name = "island_items:knife", count = 1 }
	T.eq(island_actors.entry_by_group(st, "carve").name, "island_items:knife", "刀和尖石都有：用刀")

	-- 生火的回報：沒寫取火的東西、沒寫火絨、沒寫柴各講各的；火石不必火絨（原本的規則）。
	-- D70：用的就是 with 寫的那幾樣（一律寫編號），世界不從身上替他挑；火生在 at 寫的那一格
	local AT = "(1, 1, 0)"
	local f
	on_ground({}, function()
		local bare = fake({ { name = "island_items:branches", count = 1 } })
		local bt = held_refs(bare)
		island_actors.ACT.start_fire(bare, { action = "start_fire", at = AT, with = bt["island_items:branches"] })
		T.eq(bare.wake, "with 沒寫取火的東西，沒生火", "沒有取火的東西（身上也沒有，不列）")
		local d = fake({ { name = "island_items:fire_drill", count = 1 }, { name = "island_items:deadwood", count = 1 } })
		local dt = held_refs(d)
		local dw = dt["island_items:fire_drill"] .. " " .. dt["island_items:deadwood"]
		island_actors.ACT.start_fire(d, { action = "start_fire", at = AT, with = dw })
		T.eq(d.wake, "with 沒寫火絨，沒生火", "火鑽要火絨")
		T.eq(d.act.kind, "idle", "沒火絨：沒開始鑽")
		d.held[#d.held + 1] = { name = "island_items:fiber", count = 1 }
		dt = held_refs(d)
		island_actors.ACT.start_fire(d, { action = "start_fire", at = AT, with = dw })
		T.eq(d.wake, "with 沒寫火絨；身上的火絨有 " .. dt["island_items:fiber"] .. " " .. island_actors.short_zh("island_items:fiber")
			.. "，沒生火", "身上有火絨、with 沒寫：照實列出來，不替他拿")
		island_actors.ACT.start_fire(d, { action = "start_fire", at = AT, with = dw .. " " .. dt["island_items:fiber"] })
		T.check(d.act.kind == "busy" and d.act.left == 24 * 60, "火鑽、火絨、柴都寫了：開始鑽，試一次 24 分鐘")
		f = fake({ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:fire_drill", count = 1 },
			{ name = "island_items:deadwood", count = 1 } })
		local ft = held_refs(f)
		island_actors.ACT.start_fire(f, { action = "start_fire", at = AT,
			with = ft["island_items:flint_steel"] .. " " .. ft["island_items:deadwood"] })
		T.check(f.act.kind == "busy" and f.act.hand == "island_items:flint_steel", "寫火石：用火石，不必火絨")
		f.act = { kind = "idle" }
		f.held[#f.held + 1] = { name = "island_items:thatch", count = 1 }
		ft = held_refs(f)
		island_actors.ACT.start_fire(f, { action = "start_fire", at = AT,
			with = ft["island_items:fire_drill"] .. " " .. ft["island_items:deadwood"] .. " " .. ft["island_items:thatch"] })
		T.eq(f.act.hand, "island_items:fire_drill", "with 寫了火鑽就用火鑽（身上有火石也一樣）")
		f.act = { kind = "idle" }
		island_actors.ACT.start_fire(f, { action = "start_fire", at = AT,
			with = ft["island_items:flint_steel"] .. " " .. ft["island_items:fire_drill"] .. " " .. ft["island_items:deadwood"] })
		T.eq(f.act.kind, "idle", "火石、火鑽都寫了：不替他挑一樣")
		T.check(f.wake and f.wake:find(ft["island_items:fire_drill"], 1, true), "照實講多寫的那一樣：" .. tostring(f.wake))
	end)

	-- 對外的判斷 can_kindle（炭坑、窯共用）：身邊的火排最前面、什麼都不用；要火絨的核過火絨；點不了講得出原因
	local K = island_items.can_kindle
	T.check(island_items.IGNITERS[1].near_fire, "身邊燒著的火排在表的最前面")
	T.eq(K({}, true), island_items.IGNITERS[1], "身邊有火：空手也點得了")
	T.eq(K(f.held, true), island_items.IGNITERS[1], "身邊有火：帶著火石、火鑽也先用火")
	T.eq(K(f.held, false).item, "island_items:flint_steel", "身邊沒火：火石")
	local ig0, why = K({}, false)
	T.check(ig0 == nil and why == "身上沒有取得了火的東西，生不了火", "空手、身邊沒火：點不了")
	ig0, why = K({ { name = "island_items:fire_drill", count = 1 } }, false)
	T.check(ig0 == nil and why == "手邊沒有火絨（茅草、纖維），生不了火", "火鑽沒有火絨：點不了")
	T.eq(K({ { name = "island_items:fire_drill", count = 1 }, { name = "island_items:fiber", count = 1 } }, false).item,
		"island_items:fire_drill", "火鑽加火絨：點得了")
	T.check(island_items.igniter_line(island_items.IGNITERS[1]):find("5 分鐘", 1, true), "引火講得成話")
	-- 打石 30 分鐘（Ken 指定）
	for _, r in ipairs(island_items.RECIPES) do
		if r.id == "knap" then
			T.eq(r.mins, 30, "打石的工時")
		end
	end

	-- 通則的用法與磨損表
	T.check(island_items.USE["island_items:deadwood"] and island_items.USE["island_items:fire_drill"], "枯枝、火鑽有用法")
	T.eq(island_items.WEAR["island_items:fire_drill"].per, "use", "火鑽照次數耗")
	T.check(island_items.igniter_line(island_items.IGNITERS[#island_items.IGNITERS]):find("十次大約成八次", 1, true),
		"取火表講得成話：" .. island_items.igniter_line(island_items.IGNITERS[#island_items.IGNITERS]))
end)

case("燒炭的數字（SPEC §3.5.3）：一坑裝多少、出多少照文獻；浮動固定種子、上下一成；燒不滿照比例；木炭當柴", function()
	local C = island_items.CHARCOAL
	local function load(id)
		local l = C.load_by_id(id)
		T.check(l, "有這種裝法：" .. id)
		return l
	end
	-- 原木 18 根＝360 公斤，6:1 出 60 公斤＝100 斤（Horne 1982：1–1.5 m³ 的坑出炭 60 kg）
	local log = load("log")
	T.eq(island_items.kg(log.item) * log.n, 360, "一坑原木 360 公斤")
	T.eq(math.floor(C.expected_jin(log) + 0.5), 100, "原木一坑約 100 斤")
	T.check(math.abs(log.yield - 1 / 6) < 1e-9, "原木出炭 6:1（FAO「較常見」）")
	T.check(math.abs(load("bamboo").yield - 0.185) < 1e-9, "竹 18.5%（土堆窯燒竹實測 18.48%）")
	T.check(load("branches").yield < log.yield, "枝柴出炭比原木差")
	-- 浮動：同一個種子每次一樣、落在 ±10% 內、不同種子會不一樣
	local lo, hi, seen = math.huge, -math.huge, {}
	for s = 1, 500 do
		local n = C.yield_jin(log, s * 7919, 1)
		T.eq(C.yield_jin(log, s * 7919, 1), n, "同一個種子算兩次一樣")
		lo, hi = math.min(lo, n), math.max(hi, n)
		seen[n] = true
	end
	T.check(lo >= 90 and hi <= 110, ("浮動在一成內：%d–%d 斤"):format(lo, hi))
	T.check(hi - lo >= 10, "真的有浮動：" .. lo .. "–" .. hi)
	-- 燒不滿：照燒成的比例；沒燒到＝沒有炭
	local full = C.yield_jin(log, 12345, 1)
	T.eq(C.yield_jin(log, 12345, 0), 0, "沒燒到就沒有炭")
	T.check(math.abs(C.yield_jin(log, 12345, 0.5) - full / 2) <= 1, "燒一半得一半")
	T.eq(C.yield_jin(log, 12345, 2), full, "燒超過時數不會多出炭")
	T.eq(C.burn_h, 48, "悶 48 小時（FAO 小坑兩天內可開）")
	-- 做法：一種木頭一條、同名燒炭、都要一擔土蓋坑、要點火
	local n = 0
	for _, r in ipairs(island_items.RECIPES) do
		if r.pit then
			n = n + 1
			T.eq(r.zh, "燒炭", "同名")
			T.eq(r.ingredients[C.cover], 1, "蓋坑用一擔土")
			T.check(r.kindle, "要點火")
			T.eq(r.ingredients[C.load_by_id(r.pit).item], C.load_by_id(r.pit).n, "木頭的數量照裝法")
		end
	end
	T.eq(n, #C.LOADS, "每一種裝法一條做法")
	-- 木炭當柴：一堆 3 斤、燒得比一根枝柴久（同樣重熱量兩倍）、燒成灰、排在柴表最後
	local f = island_items.fuel_def(C.item)
	T.check(f and f.ash and f.per_fire == 3, "木炭在柴表：一堆 3 斤、燒成灰")
	T.check(f.frac > 1, "一堆炭火燒得比一根枝柴久：" .. f.frac)
	T.check(math.abs(f.frac - 1.8) < 1e-9, "3 斤 × 0.6 × 熱量兩倍 ÷ 枝柴 2 公斤＝1.8")
	T.eq(island_items.FUEL[#island_items.FUEL].name, C.item, "沒指名時最後才拿木炭")
	T.eq(island_items.kg(C.item), 0.6, "木炭一個＝一斤")
	T.check(island_items.USE[C.item], "木炭有用法")
end)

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
-- 草不燒了（Ken 2027-01-02，SPEC §3.5.4）：世界裡沒有節點是「草」這一種燃料。下面的案例拿燃料表的「草」這一列
-- 當一片燒得開的假地圖，驗的是延燒的機制（風、坡、上限、等地圖、弄熄），不是「草會燒」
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

case("延燒的算式（拿燃料表的草那一列算）：枯黃才燒、雨後要等乾、下雨不燒、順風快逆風慢、上坡快下坡慢、速度有上限", function()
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
	-- 自然植被裡只有樹葉是燃料（Ken 2027-01-02）：草地、灌叢、竹、田裡的作物（黃熟的、枯死的也算）都不是
	local leaves, wild = 0, 0
	for name, def in pairs(core.registered_nodes) do
		local g = def.groups or {}
		if (g.leaves or 0) > 0 then
			leaves = leaves + 1
			T.eq(def._fuel, "leaves", name .. " 是樹葉：會燒")
		end
		if (g.bush or 0) > 0 or (g.bamboo or 0) > 0 or (g.crop or 0) > 0 or def._terrain == "grass" or def._terrain == "grass_dark" then
			wild = wild + 1
			T.check(not def._fuel and not def._surface_fuel, name .. " 不會燒")
		end
		T.check(not def._surface_fuel, name .. "：沒有哪一種地面上長著燃料")
	end
	T.check(leaves > 0 and wild >= 5, ("樹葉 %d 種、草地灌叢竹作物 %d 種"):format(leaves, wild))
	for _, name in ipairs({ "sand", "dirt", "stone", "gravel", "trunk_camphor", "earth_wall", "stone_wall", "stove", "scorched" }) do
		local def = core.registered_nodes["island_nodes:" .. name]
		T.check(def and not def._fuel and not def._surface_fuel, name .. " 不會燒")
	end
end)

case("火星的機制（假地圖）：旁邊沒有燃料永遠不延燒；旁邊是乾燃料會；濕的不會；隔一格搆不到", function()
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

case("開局的貨箱會燒：燃料數字跟木板做的東西同一列；自己做的箱籃架櫃照樣會燒；挖掉草皮露出來的土不會燒", function()
	local crate = core.registered_nodes["island_items:crate"]
	T.check(crate and crate.groups.crate and crate._fuel == "plank" and not crate._surface_fuel, "開局的貨箱是燃料")
	local P = FM.FUELS.plank
	T.check(P, "燃料表有木板這一列")
	T.check(not FM.FUELS.crate, "貨箱不另開一列燃料")
	T.eq(P.burn_s, 2700, "貨箱一格燒 2700 模擬秒")
	T.eq(P.ignite, 0.2, "貨箱引燃 0.2")
	T.eq(P.dry_h, 168, "貨箱雨停後 168 小時乾透")
	for _, name in ipairs({ "wooden_chest", "basket", "cloth_sack", "bamboo_shelf", "cabinet" }) do
		local def = core.registered_nodes["island_nodes:" .. name]
		T.check(def and def.groups.crate and FM.FUELS[def._fuel or ""], name .. " 放得了東西，也會燒")
	end
	local dirt = core.registered_nodes["island_nodes:dirt"]
	T.check(not dirt._fuel and not dirt._surface_fuel, "挖掉草皮露出來的是土：不會燒")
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

case("reburn：已經在燒的格子改燒竹構件，從這一刻起燒 900 秒；舊的草 OUT 不再熄掉這一格", function()
	local w, sim = fire_world(all_grass, { wind = 0, dry = 1 })
	sim:schedule(0, 1, 0, 0, 0)
	sim:run(0, 1e9)
	local h = island_fire.Sim.hash(0, 1, 0)
	local cell = sim.cells[h]
	T.check(cell, "草燒起來")
	local grass_out = cell.out
	-- 過幾秒再改燒，才分得出沿用草剩下的時間，還是竹構件從現在起算
	sim:run(5, 1e9)
	cell = sim.cells[h]
	T.check(cell, "五模擬秒後草還在燒")
	sim.now_hint = 5
	sim:reburn(cell, "bamboo_build", "island_nodes:firecracker")
	T.eq(cell.f, "bamboo_build", "燃料改成竹構件")
	T.eq(cell.was, "island_nodes:firecracker", "燒完要還原的是爆竹")
	T.eq(cell.t0, 5, "從改燒的那一刻起算")
	T.check(cell.out >= 5 + FM.FUELS.bamboo_build.burn_s, "燒完時刻至少是竹構件的 900 模擬秒")
	-- 草原本的 OUT（含 first_spread 拖長的）到了：這一格還在
	burn_until(sim, math.max(grass_out, 5 + FM.CFG.smoulder_max_s) + 1)
	T.check(sim.cells[h], "草該燒完時竹構件還在燒")
	T.eq(sim.cells[h].f, "bamboo_build", "還是竹構件")
	sim:run(5 + FM.FUELS.bamboo_build.burn_s * 0.4, 1e9)
	T.check(sim.cells[h], "還沒到一半，仍在燒")
	T.check(sim:douse(0, 1, 0), "提早弄熄")
	T.check(not sim.cells[h], "弄熄的是這一格")
end)

case("樹葉照樣延燒：一片乾透的樹葉點著一塊，火往外燒出去；草（世界裡不是燃料）一格都不燒", function()
	-- 一整層樹葉、久旱（好燒程度 1）、沒有風。樹葉一格引燃旁邊一格的機率只有 0.08：單獨一層（每格只有 8 個鄰居）
	-- 火接不久，所以點 5×5 一塊（往外約 70 條路），只驗「有往外燒出去」，不驗燒多大
	local w, sim = fire_world(function() return "leaves" end, { wind = 0, dry = 1 })
	for x = -2, 2 do
		for z = -2, 2 do
			sim:schedule(x, 1, z, 0, 0)
		end
	end
	burn_until(sim, 3600)
	T.check(w.n_burnt > 25, "樹葉從點著的 25 格往外燒出去了（燒掉 " .. w.n_burnt .. " 格）")
	-- 世界裡的草地：fuel_at 給不出燃料（節點資料上沒有 _surface_fuel，上面那一案驗過）＝火湊上去也不燒、火焰到那裡過不去
	local w2, sim2 = fire_world(function(x) return x < 0 and "leaves" or nil end, { wind = 6, from = 270, dry = 1 })
	for z = -2, 2 do
		sim2:schedule(-1, 1, z, 0, 0)
		sim2:schedule(0, 1, z, 0, 0)
	end
	burn_until(sim2, 3600)
	for k in pairs(w2.burnt) do
		T.check(math.floor(k / 4096 + 0.5) < 0, "不是燃料的那一半（草地）一格都沒燒")
	end
	T.check(w2.n_burnt >= 5, "樹葉那一半燒了")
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

case("燒傷（SPEC §4.1）：在火裡等滿模型最慢的一次回答還活著、傷得不輕，待滿二十分鐘才死；在火邊慢得多；離開後慢慢好；大片燒傷多失水；感覺與外表講得出來", function()
	local function body()
		local b = island_body.new(60, 30)
		return b
	end
	-- 模型回一次最慢約 10 現實秒，1 倍速（一現實秒＝RATE 模擬秒）下人在原地站這麼久；跟引擎同一拍（每 10 模擬秒）結算
	local think_s = 10 * island_clock.RATE
	local TICK_S = 10
	local flame = { temp = 27, rain = 0, wind = 0, heat = "flame" }
	local b = body()
	local cause
	local secs = 0
	while not cause and secs < think_s do
		cause = island_body.tick(b, "rest", TICK_S / 3600, flame)
		secs = secs + TICK_S
	end
	T.eq(cause, nil, "在火裡等滿一次最慢的回答（" .. think_s .. " 模擬秒）：還活著")
	T.check(b.burn > island_body.BURN_LEVELS[2][1] and b.burn < island_body.CFG.burn_death * 0.75,
		"這時候傷得不輕、離致死還有餘裕（" .. b.burn .. "）")
	T.check(table.concat(island_body.feelings(b), "｜"):find(island_body.BURN_LEVELS[2][2], 1, true), "感覺：燒傷了好幾片")
	while not cause and secs < 7200 do
		cause = island_body.tick(b, "rest", TICK_S / 3600, flame)
		secs = secs + TICK_S
	end
	T.eq(cause, "燒傷", "一直待在火裡：死因是燒傷")
	T.check(secs >= 1100 and secs <= 1300, "在火裡 " .. secs .. " 模擬秒（約二十分鐘）才死")
	-- 碰到火馬上受傷，不是等很久才開始算
	local first = body()
	island_body.tick(first, "rest", TICK_S / 3600, flame)
	T.check(first.burn > 0, "在火裡第一拍就有燒傷")
	local n = body()
	for _ = 1, think_s / TICK_S do
		island_body.tick(n, "rest", TICK_S / 3600, { temp = 27, rain = 0, wind = 0, heat = "near" })
	end
	T.check(n.burn > island_body.BURN_LEVELS[1][1] and n.burn < 0.02, "在火邊等滿一次回答：有燙傷、不致命（" .. n.burn .. "）")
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

case("樹種是資料：每一種有自己的樹幹、樹葉方塊與貼圖；樹冠都是同樣多格、不比以前低、不超出兩格；樹形各不相同", function()
	local tex_dir = core.get_modpath("island_nodes") .. "/textures/"
	local seen_tile, seen_shape, n_species = {}, {}, 0
	for id, sp in pairs(island_items.TREE_SPECIES) do
		n_species = n_species + 1
		T.check(sp.zh and sp.zh ~= "", id .. " 有名字")
		for _, name in ipairs({ "trunk_" .. id, "leaves_" .. id, "leaves_" .. id .. "_fruit" }) do
			local def = core.registered_nodes["island_nodes:" .. name]
			T.check(def, "有方塊 " .. name)
			T.eq(def._species, id, name .. " 寫著是哪一種樹")
			local side = def.tiles[#def.tiles]
			T.check(not seen_tile[side], name .. " 的貼圖沒有跟別的方塊共用：" .. side)
			seen_tile[side] = true
			for _, tile in ipairs(def.tiles) do
				local f = io.open(tex_dir .. tile, "rb")
				T.check(f, "貼圖檔在：" .. tile)
				f:close()
			end
		end
		T.eq(core.registered_nodes["island_nodes:trunk_" .. id].groups.tree, 1, id .. " 樹幹在 tree 群組")
		T.eq(core.registered_nodes["island_nodes:leaves_" .. id].groups.leaves, 1, id .. " 樹葉在 leaves 群組")
		T.eq(core.registered_nodes["island_nodes:leaves_" .. id .. "_fruit"].groups.fruit, 1, id .. " 掛果的樹葉在 fruit 群組")
		for ht = 4, 6 do
			local trunk, leaf, shape = 0, 0, {}
			for _, c in ipairs(island_nodes.tree_cells(id, ht)) do
				local def = T.check(core.registered_nodes[c[4]], "樹形用到的方塊有註冊：" .. c[4]) and core.registered_nodes[c[4]]
				T.eq(def._species, id, c[4] .. " 是這種樹的方塊")
				if c[5] then
					leaf = leaf + 1
					T.check(math.abs(c[1]) <= 2 and math.abs(c[3]) <= 2, id .. " 樹冠不超出樹幹兩格")
					T.check(c[2] >= ht + island_nodes.CROWN_LOWEST and c[2] <= ht + 3, id .. " 樹冠的高度在範圍內")
					shape[#shape + 1] = ("%d,%d,%d"):format(c[1], c[2] - ht, c[3])
				else
					trunk = trunk + 1
					T.check(c[1] == 0 and c[3] == 0 and (def.groups.tree or 0) > 0, id .. " 樹幹是直的一柱")
				end
			end
			T.eq(trunk, ht, id .. " 樹幹格數")
			T.eq(leaf, island_nodes.CROWN_LEAVES, id .. " 樹葉格數")
			if ht == 4 then
				table.sort(shape)
				local key = table.concat(shape, " ")
				T.check(not seen_shape[key], id .. " 的樹形跟 " .. tostring(seen_shape[key]) .. " 不一樣")
				seen_shape[key] = id
			end
		end
	end
	T.eq(n_species, 7, "七種樹")
	T.eq(island_nodes.CROWN_LEAVES, 50, "樹葉格數跟分樹種之前的單一樹形一樣（50 格；砍倒掉的枝柴照這個算）")
	for id, sp in pairs(island_items.BUSH_SPECIES) do
		local def = core.registered_nodes["island_nodes:" .. island_nodes.BUSHES[id].node]
		T.check(def and def._species == id and def.groups.bush == 1, sp.zh .. " 有自己的方塊、在 bush 群組")
		T.check(def.tiles[1] ~= core.registered_nodes["island_nodes:bush"].tiles[1], sp.zh .. " 的貼圖跟一般的灌叢不同")
	end
end)

case("苦楝子有毒（最小的一版）：小孩七顆致死、六顆不會；大人一把會噁心發麻、過幾天好；吃下去不是馬上發作；通則不講有毒", function()
	local CFG = island_body.CFG
	local food
	for _, f in ipairs(island_items.FOOD) do
		food = f.name == "island_items:melia_fruit" and f or food
	end
	T.check(food and food.toxin_units == 10, "苦楝子是食物表裡的一筆，一把十顆")
	T.check(not food.done:find("毒", 1, true), "吃下去的回報不講有毒：" .. food.done)
	-- 吃 units 顆之後過 hours 小時（十分鐘一步，邊走邊補水補熱量，只看毒）
	local function run(weight, units, hours, watch)
		local b = island_body.new(weight, 30)
		island_body.eat(b, 0, 0, units)
		local cause
		for i = 1, hours * 6 do
			b.water_deficit, b.reserve = 0, b.cap * 0.8
			cause = island_body.tick(b, "rest", 1 / 6) or cause
			if watch then
				watch(b, i / 6)
			end
			if not b.alive then
				break
			end
		end
		return b, cause
	end
	local _, cause = run(20, 7, 48)
	T.eq(cause, "中毒", "20 公斤的小孩吃 7 顆")
	local kid = run(20, 6, 48)
	T.check(kid.alive, "吃 6 顆沒死")
	-- 大人一把（10 顆）：剛吃下去沒感覺，幾小時內發作，先噁心、再加上發麻無力；沒死；幾天後好
	local onset, weak
	local man = run(60, food.toxin_units, 24 * 6, function(b, t)
		local feel = table.concat(island_body.feelings(b), "｜")
		if t <= 0.5 then
			T.check(not feel:find("噁心", 1, true), "半小時內還沒感覺：" .. feel)
		end
		onset = onset or (feel:find("噁心想吐", 1, true) and t)
		weak = weak or (feel:find("手腳發麻", 1, true) and t)
		if weak and not b._seen_weak then
			b._seen_weak = true
			T.check(island_body.stamina_factor(b) <= CFG.toxin_weak_stamina + 1e-6, "發麻無力時做事變慢")
			T.eq(island_body.looks(b), "生病了", "別人看得出他病了")
		end
	end)
	T.check(onset and onset > 0.5 and onset <= 6, "吃下去幾小時內發作（" .. tostring(onset) .. " 小時）")
	T.check(weak and weak > onset, "量夠多，後來手腳發麻（" .. tostring(weak) .. " 小時）")
	T.check(man.alive, "大人一把沒死")
	T.check(not table.concat(island_body.feelings(man), "｜"):find("噁心", 1, true), "六天後好了")
	local _, cause3 = run(60, 30, 48)
	T.eq(cause3, "中毒", "大人一次吃三把")
	-- 沒吃有毒的東西：身體照舊（舊存檔沒有這兩欄也不會壞）
	local old = island_body.new(60, 30)
	old.tox, old.tox_gut = nil, nil
	island_body.eat(old, 100, 0)
	T.eq(island_body.tick(old, "rest", 1), nil, "舊存檔的身體照常結算")
	-- 角色看得到的說明：講得出味苦，不講有毒（1700 年一般人知道它有毒的根據查無，SPEC 附錄 C）
	local use = island_items.USE["island_items:melia_fruit"]
	T.check(use and use:find("苦", 1, true) and not use:find("毒", 1, true), "用法只講是什麼、味道：" .. tostring(use))
end)

case("每種樹結自己的果：椰子樹、欖仁樹、林投、苦楝各有各的；樟樹、相思樹、九芎不結採得到的果；刺莓長在灌叢上", function()
	local want = { coconut = "island_items:coconut", terminalia = "island_items:terminalia_nut",
		pandanus = "island_items:pandanus_fruit", melia = "island_items:melia_fruit" }
	for id, sp in pairs(island_items.TREE_SPECIES) do
		T.eq(sp.fruit and sp.fruit.item, want[id], sp.zh .. "結的果")
		if sp.fruit then
			T.check(core.registered_items[sp.fruit.item], sp.zh .. "的果是真的物品")
		end
		local leaf = core.registered_nodes["island_nodes:leaves_" .. id]
		T.eq(leaf._look.bare, "island_nodes:leaves_" .. id, id .. " 沒果的樣子")
		T.check(core.registered_nodes[leaf._look.fruit].groups.fruit == 1, id .. " 有果的樣子")
	end
	for _, sp in pairs(island_items.TREE_SPECIES) do
		T.check(not (sp.fruit and sp.fruit.item == "island_items:fruit"), "刺莓不長在樹上")
	end
	local rubus = island_items.BUSH_SPECIES.rubus
	T.check(rubus and rubus.gives == "island_items:fruit" and rubus.fruiting, "刺莓長在刺莓叢上")
	local def = core.registered_nodes["island_nodes:bush_rubus"]
	T.check(def and def.groups.bush == 1 and def._species == "rubus", "刺莓叢有自己的方塊")
	T.check(core.registered_nodes[def._look.fruit].groups.fruit == 1, "結著果的樣子是另一個方塊")
end)

-- ------------------------------------------------------------------
-- 礦點（SPEC §3.1、§3.5.4）：位置是純幾何，不必生成地形就能核對
-- ------------------------------------------------------------------
-- 每一種礦全島幾格、總共挖得出幾份（SPEC §3.5.4 的儲量表；改了數量這裡要跟著改）
local ORE_GOLDEN = {
	iron_ore = { nodes = 120, units = 480 },
	copper_ore = { nodes = 16, units = 64 },
	quartz = { nodes = 16, units = 80 },
	jade = { nodes = 16, units = 16 },
	sulfur = { nodes = 32, units = 96 },
	niter_earth = { nodes = 24, units = 96 },
	gold_ore = { nodes = 64, units = 64 },
}
local IRON_TARGET_KG = { 150, 165 } -- 全島的褐鐵礦照礦表的比例煉得出的鐵料（公斤）：至少、至多
local LANDINGS = { { 450, 0 }, { 0, 450 }, { -450, 0 }, { 0, -450 } } -- 四個登陸點（island_opening 的 SHIPS）

case("礦點：每種礦的格數與儲量跟規格一樣；四個方向一模一樣；褐鐵礦夠煉出約 150 公斤鐵料", function()
	local res = island_mapgen.ore_reserves()
	for id, want in pairs(ORE_GOLDEN) do
		local r = T.check(res[id], "島上沒有 " .. id) and res[id]
		T.eq(r.nodes, want.nodes, id .. " 格數")
		T.eq(r.units, want.units, id .. " 總份數")
		for k = 0, 3 do
			T.eq(r.by_k[k], want.nodes / 4, id .. " 第 " .. k .. " 個方向的格數")
		end
	end
	for id in pairs(res) do
		T.check(ORE_GOLDEN[id], "多出一種沒釘住的礦：" .. id)
	end
	for _, o in ipairs(island_nodes.ORES) do
		T.check(res[o.id], o.zh .. "在島上一格都沒有")
	end
	local iron = island_nodes.ORE_BY_ID.iron_ore
	local kg = res.iron_ore.kg * iron.metal_frac
	core.log("action", ("[selftest] 　褐鐵礦 %d 公斤 × %.2f ＝ 鐵料 %.1f 公斤"):format(res.iron_ore.kg, iron.metal_frac, kg))
	T.check(kg >= IRON_TARGET_KG[1] and kg <= IRON_TARGET_KG[2], "鐵料 " .. kg .. " 公斤")
end)

case("礦點：整張圖轉 90 度跟自己重合；每個登陸點到各種礦的距離一模一樣", function()
	local plan = island_mapgen.ore_plan()
	local at = {}
	for _, p in ipairs(plan) do
		T.check(not at[p.x .. "," .. p.z], "同一格放了兩次：" .. p.x .. "," .. p.z)
		at[p.x .. "," .. p.z] = p.node
		T.check(p.x * p.x + p.z * p.z < island_mapgen.R ^ 2, "在島外：" .. p.x .. "," .. p.z)
		T.check(core.registered_nodes[p.node], "沒有這種方塊：" .. p.node)
	end
	for _, p in ipairs(plan) do
		T.eq(at[(-p.z) .. "," .. p.x], p.node, ("(%d,%d) 轉 90 度的那一格"):format(p.x, p.z))
	end
	-- 每個登陸點：到每一種方塊每一格的距離（排序後）四個點完全相同
	local function dists(lx, lz)
		local by = {}
		for _, p in ipairs(plan) do
			by[p.node] = by[p.node] or {}
			table.insert(by[p.node], (p.x - lx) ^ 2 + (p.z - lz) ^ 2)
		end
		local keys = {}
		for node, list in pairs(by) do
			table.sort(list)
			keys[#keys + 1] = node .. "=" .. table.concat(list, ",")
		end
		table.sort(keys)
		return table.concat(keys, ";")
	end
	local first = dists(LANDINGS[1][1], LANDINGS[1][2])
	for i = 2, 4 do
		T.check(dists(LANDINGS[i][1], LANDINGS[i][2]) == first, "第 " .. i .. " 個登陸點到各礦的距離跟第一個不一樣")
	end
	-- 四個噴氣孔
	local vents = 0
	for _, p in ipairs(plan) do
		vents = vents + (p.node == island_nodes.FUMAROLE.node and 1 or 0)
	end
	T.eq(vents, 4, "噴氣孔")
end)

case("礦點：砂金都在溪道裡、玉在溪道外；軸線上的礦點整個在軸線同一側（不跨地形雜訊的接縫）", function()
	local S = island_mapgen.ORE
	local HALF_CHANNEL = 2.5 -- 溪道半寬（公尺；island_mapgen 的 height：離對角線不到這麼遠是溪道）
	for _, L in ipairs(S.LAYOUT) do
		for _, c in ipairs(L.cells) do
			local off_diag = math.abs(c[1] - c[2]) / math.sqrt(2)
			if L.ore == "gold_ore" then
				T.check(off_diag < HALF_CHANNEL, ("砂金 (%d,%d) 不在溪道裡"):format(c[1], c[2]))
			elseif L.at == "diag" then
				T.check(off_diag >= HALF_CHANNEL, ("%s (%d,%d) 泡在溪道裡"):format(L.ore, c[1], c[2]))
			else
				T.check(c[1] > 0 and c[2] ~= 0 and (L.mirror or c[2] > 0),
					("%s (%d,%d) 壓在軸線上"):format(tostring(L.ore or L.node), c[1], c[2]))
			end
		end
	end
	-- 岩洞：硝土都在洞裡最深的地方；洞裡、洞口那幾格不長樹
	local in_cave = {}
	for _, cave in ipairs(S.caves()) do
		for _, c in ipairs(cave.cells) do
			in_cave[c.x .. "," .. c.z] = true
			T.check(S.footprint(c.x, c.z), "岩洞那一格不該長東西")
		end
		T.check(S.footprint(cave.mouth.x, cave.mouth.z), "洞口那一格不該長東西")
	end
	for _, p in ipairs(S.plan()) do
		T.check(S.footprint(p.x, p.z), "礦那一格不該長東西")
		if p.in_cave then
			T.check(in_cave[p.x .. "," .. p.z], ("硝土 (%d,%d) 不在岩洞裡"):format(p.x, p.z))
		end
	end
	T.check(not S.footprint(300, 7), "離礦點很遠的地方照常長")
end)

case("挖法：每一種礦挖得到的東西有名字有重量；石鎬是鎬、會用壞；鎬越好越快；空手挖得動的不看鎬", function()
	for _, m in ipairs(island_nodes.MINABLE) do
		T.check(core.registered_items[m.item], m.zh .. " 挖下來的東西沒有註冊：" .. m.item)
		T.check(island_items.KG[m.item], m.zh .. " 挖下來的東西沒有重量")
		T.check(core.registered_nodes[m.node]._mine == m, m.zh .. " 的挖法寫在方塊上")
		T.check(m.mins > 0 and m.n >= 1 and (m.level == 0 or m.level == 1), m.zh .. " 的數字")
		T.check(not m.spent or core.registered_nodes[m.spent], m.zh .. " 挖完變成的方塊")
	end
	T.eq(core.registered_items["island_items:stone_pick"].groups.pick, 1, "石鎬的等級")
	T.check(island_items.WEAR["island_items:stone_pick"], "石鎬會用壞")
	local iron = core.registered_nodes["island_nodes:ore_iron_ore"]._mine
	T.eq(island_nodes.mine_mins(iron, 1), iron.mins, "石鎬照表上的工時")
	T.check(island_nodes.mine_mins(iron, 3) < island_nodes.mine_mins(iron, 2)
		and island_nodes.mine_mins(iron, 2) < iron.mins, "銅鎬、鐵鎬依序更快")
	local sulfur = core.registered_nodes["island_nodes:ore_sulfur"]._mine
	T.eq(sulfur.level, 0, "硫磺空手挖得動")
	T.eq(island_nodes.mine_mins(sulfur, 0), island_nodes.mine_mins(sulfur, 3), "空手挖得動的，有沒有鎬一樣久")
	-- 石頭地也走同一套
	T.eq(core.registered_nodes["island_nodes:stone"]._mine.item, "island_items:stone", "石頭地敲下來是石塊")
end)

case("挖礦的對象：寫的是那一格的編號；寫礦的名字（連「土」、人名裡的字）一律 R2；是不是礦照那一格方塊的資料", function()
	-- D70：原本這裡驗「寫出完整叫法才算指名」（褐鐵礦、硝土；「土」不算、人名裡的「玉」不算）。
	-- 現在世界不從字裡認：寫名字＝R2、什麼都不挖；寫那一格的號＝照那一格的方塊資料（_mine）挖
	local R = island_refs
	local st = fake({})
	held_refs(st)
	for _, text in ipairs({ "褐鐵礦", "挖鐵礦石", "硫磺 北邊", "砂金", "石英", "玉礦", "硝土", "銅礦", "石頭", "土", "北邊",
		"阿玉旁邊的土", "石塊" }) do
		island_actors.ACT.dig(st, { action = "dig", target = text })
		T.eq(st.wake, "對象寫的是「" .. text .. "」，沒有編號，沒挖", "「" .. text .. "」：R2")
		T.eq(st.act.kind, "idle", "「" .. text .. "」：沒挖")
	end
	-- 寫了號：那一格是礦就照它自己的挖法（交給 mine_cell），不是礦＝R6。假世界裡換上一個記下呼叫的 mine_cell
	local ORE, KILN = "(1, 1, 0)", "(0, 1, 1)"
	local mined
	local real = island_actors.mine_cell
	island_actors.mine_cell = function(_, p) mined = R.xyz(p) end
	local ok, err = pcall(on_ground, { [ORE] = "island_nodes:ore_iron_ore", [KILN] = "island_nodes:kiln" }, function()
		R.add(st.refs, { no = 401, kind = "part", zh = "褐鐵礦", pos = { x = 1, y = 1, z = 0 } })
		R.add(st.refs, { no = 402, kind = "part", zh = "窯", pos = { x = 0, y = 1, z = 1 } })
		island_actors.ACT.dig(st, { action = "dig", target = "[401]" })
		T.eq(mined, ORE, "寫礦那一格的號：挖的就是那一格")
		mined = nil
		island_actors.ACT.dig(st, { action = "dig", target = "[402]" })
		T.eq(mined, nil, "窯不是礦：沒挖")
		T.eq(st.wake, "[402] 窯在南 1 公尺外 " .. KILN .. "，可是它不是礦點、挖到一半的井或悶著炭的炭坑，沒挖", "R6")
	end)
	island_actors.mine_cell = real
	assert(ok, err)
end)

case("取火：石英進了礦表之後，石英配鐵器那一列用得上（火鐮、刀都算鐵器；光有石英不行）", function()
	local Q, TINDER = "island_items:quartz", { name = "island_items:fiber", count = 1 }
	T.check(core.registered_items[Q], "石英是礦表註冊的物品，跟取火表寫的是同一個 id")
	local K = island_items.can_kindle
	local ig = K({ { name = Q, count = 1 }, { name = "island_items:fire_steel", count = 1 }, TINDER }, false)
	T.check(ig and ig.item == Q, "石英配火鐮加火絨：點得了")
	ig = K({ { name = Q, count = 1 }, { name = "island_items:knife", count = 1 }, TINDER }, false)
	T.check(ig and ig.item == Q, "石英配刀加火絨：點得了")
	local none, why = K({ { name = Q, count = 1 }, TINDER }, false)
	T.check(not none and why:find("沒有鐵器可敲", 1, true), "只有石英：" .. tostring(why))
end)

-- 黏土、陶與燒製（SPEC §4.5）：資料表彼此對得上
case("陶與燒製的資料：每種坯有濕、乾、燒成三樣與做法；重量照濕土算；擺東西的地方和方塊對得上；陶鍋是煮得了飯的鍋", function()
	local S, F = island_items.SITES, island_items.FIRE_OF
	local recipe_of = {}
	for _, r in ipairs(island_items.RECIPES) do
		if r.product then
			recipe_of[r.product] = recipe_of[r.product] or r
		end
	end
	for _, w in ipairs(island_items.WARES) do
		for _, name in ipairs({ w.raw, w.dry, w.fired }) do
			T.check(core.registered_items[name], "是物品：" .. name)
		end
		T.check(island_items.USE[w.raw] and island_items.USE[w.dry], "坯有用法（怎麼晾、怎麼燒）：" .. w.zh)
		local wet = w.clay / w.count
		T.check(math.abs(island_items.kg(w.raw) - wet) < 1e-9, "濕坯＝用掉的黏土：" .. w.zh)
		T.check(math.abs(island_items.kg(w.dry) - wet * 0.8) < 1e-9, "乾坯少兩成：" .. w.zh)
		T.check(math.abs(island_items.kg(w.fired) - wet * 0.7) < 1e-9, "燒成後剩七成（裝水的容器表上的重量也要一樣）：" .. w.zh)
		local r = recipe_of[w.raw]
		T.check(r and r.ingredients["island_items:clay"] == w.clay and r.count == w.count, "有成形的做法：" .. w.zh)
		T.check(not recipe_of[w.dry] and not recipe_of[w.fired], "乾坯、成品不是加工做出來的（要晾、要燒）：" .. w.zh)
		T.check(F[w.raw].to == w.fired and F[w.dry].to == w.fired, "坯燒成的是它自己那一種：" .. w.zh)
		T.check(island_items.WARE_ITEM[w.dry].dry and not island_items.WARE_ITEM[w.raw].dry, "分得出乾濕：" .. w.zh)
	end
	for name, f in pairs(F) do
		T.check(core.registered_items[f.to], "燒成的東西是物品：" .. name)
		T.check(not f.shard or core.registered_items[f.shard], "燒破剩的東西是物品：" .. name)
		for id in pairs(f.sites) do
			T.check(S[id] and S[id].fire_h, "燒得成的地方在表裡、寫了要燒多久：" .. id)
		end
	end
	T.eq(F["island_items:sand"].to, "island_items:glass", "沙燒成玻璃")
	T.check(F["island_items:sand"].sites.stove and F["island_items:sand"].sites.kiln and not F["island_items:sand"].sites.pile,
		"沙在灶或窯裡燒")
	-- 方塊寫的 _site 都在表裡；每一種地方至少有一個方塊
	local used = {}
	for name, def in pairs(core.registered_nodes) do
		if def._site then
			T.check(S[def._site], name .. " 的 _site 在表裡")
			T.check((def.groups.ware_site or 0) > 0, name .. " 是擺得了東西的地方（群組）")
			used[def._site] = true
			if (def.groups.fire or 0) > 0 then
				T.check(def._unlit, "燒著的地方寫了火熄了變成什麼：" .. name)
			end
		end
	end
	for id, site in pairs(S) do
		T.check(used[id], "表裡的每一種地方都有方塊：" .. id)
		T.check(site.cap_kg > 0, "寫了放得下多少：" .. id)
	end
	T.check(S.kiln.roofed and core.registered_nodes["island_nodes:kiln_lit"]._rain_proof, "窯有頂、火雨澆不熄")
	T.check(not core.registered_nodes["island_nodes:firing_pile_lit"]._rain_proof, "露天的柴堆會被雨澆熄")
	T.check(S.kiln.loss < S.pile.loss, "窯破得比露天少")
	-- 煮得了飯的鍋＝容器表上放得了火上的那幾種（不另立群組）
	local on_fire = {}
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		on_fire[c.empty] = c.on_fire or false
	end
	-- 煮飯（cook_rice）的 with 寫鍋那一行：認不認是鍋照容器表的 on_fire，不比名字。
	-- 原本驗煮飯認得的鍋名單裡有這兩種鍋；D70 沒有名單了，改成真的拿這兩種鍋（和陶罐）去煮
	local FIRE = "(1, 1, 0)"
	local function cook_with(pot_empty)
		local c
		for _, row in ipairs(island_items.WATER_CONTAINERS) do
			c = row.empty == pot_empty and row or c
		end
		local st = fake({ { name = island_items.water_item(c, c.steps, false), count = 1 }, { name = "island_items:rice", count = 1 } })
		local tag = held_refs(st, { { no = 501, kind = "fire", zh = "一堆火", pos = { x = 1, y = 1, z = 0 } } })
		on_ground({ [FIRE] = "island_nodes:campfire" }, function()
			island_actors.ACT.cook_rice(st, { action = "cook_rice", target = "[501]",
				with = tag[st.held[1].name] .. " " .. tag["island_items:rice"] })
		end)
		return st
	end
	for _, name in ipairs({ "island_items:iron_pot", "island_items:clay_pot" }) do
		T.check(on_fire[name], "是鍋：" .. name)
		local st = cook_with(name)
		T.check(st.act.kind == "busy" and st.act.hand == name, "煮飯認得：" .. name .. "（" .. tostring(st.wake) .. "）")
	end
	T.check(on_fire["island_items:clay_jar"] == false, "陶罐不是鍋")
	local jar = cook_with("island_items:clay_jar")
	T.eq(jar.act.kind, "idle", "陶罐裝著水也不拿來煮飯")
	T.check(jar.wake and jar.wake:find("不是這個動作用得上的東西", 1, true), "照實講陶罐用不上：" .. tostring(jar.wake))
	-- 擺東西的地方：原本從對象的字裡認「窯」「灶」「柴堆」。D70：to 寫那一座的編號，
	-- 是不是擺得了東西的地方照那一格方塊的資料（_site、貨箱群組），寫名字＝R2
	local ware = island_items.WARES[1].dry
	local st = fake({ { name = ware, count = 2 } })
	local tag = held_refs(st, { { no = 601, kind = "part", zh = "窯", pos = { x = 1, y = 1, z = 0 } },
		{ no = 602, kind = "part", zh = "灶", pos = { x = 0, y = 1, z = 1 } },
		{ no = 603, kind = "part", zh = "柴堆", pos = { x = -1, y = 1, z = 0 } },
		{ no = 604, kind = "part", zh = "石頭", pos = { x = 0, y = 1, z = -1 } } })
	local SITE_NODE = {}
	for name, def in pairs(core.registered_nodes) do
		if def._site and not def._unlit and (def.groups.fire or 0) == 0 then
			SITE_NODE[def._site] = SITE_NODE[def._site] or name
		end
	end
	T.check(SITE_NODE.kiln and SITE_NODE.stove and SITE_NODE.pile, "窯、灶、柴堆都有方塊")
	on_ground({ ["(1, 1, 0)"] = SITE_NODE.kiln, ["(0, 1, 1)"] = SITE_NODE.stove, ["(-1, 1, 0)"] = SITE_NODE.pile,
		["(0, 1, -1)"] = "island_nodes:stone" }, function()
		for _, no in ipairs({ 601, 602, 603 }) do
			-- 認得出是擺東西的地方：往下走到數量那一關（沒寫幾個＝R10），不是 R6
			island_actors.ACT.put_down(st, { action = "put_down", target = tag[ware], to = "[" .. no .. "]" })
			T.eq(st.wake, tag[ware] .. " " .. island_actors.short_zh(ware) .. "有 2 個，沒寫幾個，沒放下",
				"[" .. no .. "] " .. st.refs[no].zh .. " 照方塊資料認得是擺東西的地方")
		end
		island_actors.ACT.put_down(st, { action = "put_down", target = tag[ware], to = "[604]", count = "1" })
		T.eq(st.wake, "[604] 石頭在北 1 公尺外 (0, 1, -1)，可是它不是放得了東西的容器，沒放下", "石頭不是擺東西的地方（R6）")
		for _, text in ipairs({ "窯", "窯裡", "灶", "柴堆" }) do
			island_actors.ACT.put_down(st, { action = "put_down", target = tag[ware], to = text, count = "1" })
			T.eq(st.wake, "to寫的是「" .. text .. "」，沒有編號，沒放下", "to 寫「" .. text .. "」：R2")
		end
	end)
	T.eq(st.held[1].count, 2, "一個都沒放出去")
end)

case("黏土地的位置：四個方向一模一樣；只在溪岸那一帶；溪床上沒有", function()
	local C = island_mapgen.clay_at
	local n = 0
	for x = -460, 460, 3 do
		for z = -460, 460, 3 do
			local c = C(x, z)
			T.check(c == C(-z, x) and c == C(-x, -z) and c == C(z, -x), ("轉 90 度一樣（%d,%d）：%s %s %s %s"):format(x, z,
				tostring(c), tostring(C(-z, x)), tostring(C(-x, -z)), tostring(C(z, -x))))
			if c then
				n = n + 1
				local t = math.sqrt(x * x + z * z) / island_mapgen.R
				T.check(t >= 0.6 and t <= 0.88, ("在低地那一帶（%d,%d）"):format(x, z))
			end
		end
	end
	T.check(n > 100, "找得到黏土地（取樣到 " .. n .. " 格）")
	for d = 220, 300, 5 do
		T.check(not C(d, d) and not C(-d, d), "溪道中線上不是黏土：" .. d)
	end
end)

case("動物抓咬（SPEC §3.6、§4.1）：一下留一個會流血的割傷，跟被人砍同一套受傷模型；止血有效；死因講得出是哪種動物", function()
	local BLOOD_L = 0.3 -- 黑熊一下讓人流多少血（物種資料 attack.blood_l 的數）
	local b = island_body.new(58, 28)
	local props = { dmg = island_body.cut_dmg_for_blood(BLOOD_L), edge = true }
	-- r1=0.5 打在身上（倍率 1）、r3=0.9 沒傷到大血管
	local w, cause = island_body.hit(b, props, 0.5, 0.9, 0.9, { name = "黑熊" })
	T.eq(cause, nil, "一下不會死")
	T.eq(w.kind, "cut", "抓咬是割傷")
	T.eq(w.part, "torso", "打在身上")
	T.check(w.bleed and not w.major, "在流血、沒傷到大血管")
	T.check(island_body.looks(b):find("傷", 1, true), "別人看得出受了傷：" .. island_body.looks(b))
	-- 放著不管，流到自己凝住：總共約 0.3 公升
	local c = island_body.new(58, 28)
	island_body.hit(c, props, 0.5, 0.9, 0.9, { name = "黑熊" })
	for _ = 1, 9 do
		island_body.injury_step(c, 1 / 6)
	end
	T.check(math.abs(c.blood_lost - BLOOD_L) < 0.01, "放著不管約流 0.3 公升（" .. c.blood_lost .. "）")
	-- 止血對動物造成的傷一樣有效
	T.eq(island_body.press_done(b, "hand", 0.5), "stopped", "按住傷口血就止了")
	T.eq(island_body.bleeding(b), 0, "不流了")
	-- 死因：只有動物的傷＝被那種動物咬死／抓咬失血
	T.eq(island_actors.killed_cause({ body = c }, "失血"), "被黑熊抓咬，失血而死", "失血的死因")
	T.eq(island_actors.killed_cause({ body = c }, "傷重"), "被黑熊咬死", "傷重的死因")
end)

case("死因：火引爆的火藥只在這一炸致死時用；後來另一處傷才致死的，照那一處傷", function()
	local blast = { by_name = "火引爆的火藥" }
	local knife = { by_name = "陳石", by = 3, with = "刀" }
	T.eq(island_actors.killed_cause({ body = { wounds = { blast } } }, "傷重"),
		"被火引爆的火藥炸死", "只有這一炸、傷重")
	T.eq(island_actors.killed_cause({ body = { wounds = { blast, knife } } }, "傷重"),
		"被陳石#3用刀打死", "先炸後刀：死因照刀")
	T.eq(island_actors.killed_cause({ body = { wounds = { knife, blast } } }, "傷重"),
		"被火引爆的火藥炸死", "最後一處是這一炸")
	T.eq(island_actors.killed_cause({ body = { wounds = { blast, knife } } }, "失血"),
		"被陳石#3用刀打傷，失血而死", "失血若還有別的傷，不寫炸死")
end)

case("生火對象寫編號：寫了字沒有編號（「火」「枯枝，用火繩引火」「北邊的火藥包」…）＝照實回報、沒點、不改去生營火；target 寫身上那一行火繩才是點火繩，取火的東西寫在 with", function()
	local CORD = "island_items:matchcord"
	local st = fake({ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 1 },
		{ name = CORD, count = 1 }, { name = "island_items:deadwood", count = 1 } })
	st.obj = { get_pos = function() return vector.new(0, 1, 0) end }
	local tag = held_refs(st)
	local function fire(intent)
		st.act, st.wake = { kind = "idle" }, nil
		intent.action = "start_fire"
		island_actors.ACT.start_fire(st, intent)
		return st.wake
	end
	-- 對象是編號（D70）：字裡有沒有「火繩」「火藥包」世界都不去認，一律是「沒有編號」
	for _, text in ipairs({ "火", "枯枝，用火繩引火", "北邊的火藥包", "點火繩", "火藥包和火藥桶", "火繩", "火藥包、火藥桶" }) do
		T.eq(fire({ target = text }), "對象寫的是「" .. text .. "」，沒有編號，沒生火", "寫字沒有編號：" .. text)
		T.eq(st.act.kind, "idle", "沒點、也沒去生營火：" .. text)
	end
	T.check(tostring(fire({ target = tag[CORD] })):find("^with 沒寫取火的東西"), "沒寫取火的東西：" .. tostring(st.wake))
	T.eq(st.act.kind, "idle", "沒寫取火的東西：沒點")
	fire({ target = tag[CORD], with = tag["island_items:flint_steel"] })
	T.eq(st.act.kind, "busy", "target 寫火繩那一行才是點火繩：" .. tostring(st.wake))
	T.eq(island_actors.held_count(st, CORD), 1, "還在點：火繩還沒換成點著的")
end)

case("觀察者的傷勢行：動物抓咬的傷只寫是哪種動物（沒有角色編號、不寫徒手）；被人打的照舊寫誰#編號用什麼", function()
	local props = { dmg = island_body.cut_dmg_for_blood(0.3), edge = true }
	local b = island_body.new(58, 28)
	island_body.hit(b, props, 0.5, 0.9, 0.9, { name = "黑熊" })
	local ok, lines = pcall(island_body.injury_lines, b)
	T.check(ok, "動物抓咬的傷，傷勢行組得出來：" .. tostring(lines))
	T.check(lines[1]:find("←黑熊$"), "來源是那隻動物的叫法：" .. lines[1])
	T.check(not lines[1]:find("#", 1, true) and not lines[1]:find("徒手", 1, true), "不帶編號、不寫徒手：" .. lines[1])
	local c = island_body.new(58, 28)
	island_body.hit(c, props, 0.5, 0.9, 0.9, { id = 3, name = "陳石", with = "刀" })
	island_body.hit(c, nil, 0.5, 0.9, 0.9, { id = 4, name = "林水" })
	lines = island_body.injury_lines(c)
	T.check(lines[1]:find("←陳石#3用刀$"), "被人用東西打：" .. lines[1])
	T.check(lines[2]:find("←林水#4徒手$"), "被人徒手打：" .. lines[2])
end)

case("貨架上的新牲口（SPEC §8.2）：黃牛、馬、狗、貓買得到，有價錢與重量", function()
	local by = {}
	for _, g in ipairs(island_opening.GOODS) do
		if g.animal then
			by[g.animal] = g
		end
	end
	for _, sp in ipairs({ "cattle", "horse", "dog", "cat" }) do
		T.check(by[sp] and by[sp].price > 0 and by[sp].kg > 0, "貨架有 " .. sp)
	end
	T.eq(by.dog.unit, "隻", "狗論隻")
	T.eq(by.horse.unit, "匹", "馬論匹")
	T.check(by.horse.price > by.buffalo.price, "馬比牛貴（《裨海紀遊》：內地馬艱於渡海）")
end)

-- ------------------------------------------------------------------
-- 動物的屍體與解體（SPEC §3.6 屍體、§4.3 解體）：算數的部分
-- ------------------------------------------------------------------
local function carcass(sp, zh, kg, meat_item, meat, has_hide)
	return island_carcass.new(sp, zh, kg, meat_item, meat, has_hide, "測試", 0, 1)
end

case("屍體的時間線：半天起發臭、兩天起腐爛、四十天起只剩骨頭；腐爛與白骨的天數跟人的遺體是同一組", function()
	local function id(days)
		return island_carcass.stage_at(days).id
	end
	T.eq(id(0), "fresh", "剛死")
	T.eq(id(0.49), "fresh", "不到半天")
	T.eq(id(0.5), "stale", "半天起發臭")
	T.eq(id(1.9), "stale", "不到兩天")
	T.eq(id(2), "decay", "第二天起腐爛")
	T.eq(id(39.9), "decay", "四十天內")
	T.eq(id(40), "bones", "第四十天起")
	for _, days in ipairs({ 0, 1.9, 2, 39.9, 40, 400 }) do
		local human = island_remains.stage_at(days).id
		local animal = id(days)
		T.eq(animal == "stale" and "fresh" or animal, human, "第 " .. days .. " 天：人和動物在同一個階段")
	end
	local rec = carcass("deer", "梅花鹿", 50, "island_items:venison_raw", 50, true)
	local function d(stage_days)
		local name, note = island_carcass.describe(rec, island_carcass.stage_at(stage_days))
		return name .. "｜" .. tostring(note)
	end
	T.eq(d(0), "梅花鹿的屍體｜還新鮮", "新鮮")
	T.eq(d(1), "梅花鹿的屍體｜已經發臭", "發臭")
	T.eq(d(5), "梅花鹿的屍體｜已經腐爛", "腐爛")
	T.eq(d(50), "梅花鹿的骨骸｜nil", "白骨")
	T.check(not island_carcass.anything_left(rec, island_carcass.stage_at(5)), "腐爛了：肉和皮都取不了")
	T.check(not island_carcass.anything_left(rec, island_carcass.stage_at(50)), "白骨：沒有東西可取")
end)

case("解體的算數：工時照體重、先剝皮再割肉、肉的總量不多不少、幾個人的工加在一起、做到一半剩多少記著", function()
	local cfg = island_carcass.CFG
	local fresh = island_carcass.stage_at(0)
	local rec = carcass("deer", "梅花鹿", 50, "island_items:venison_raw", 50, true)
	T.eq(island_carcass.total_min(rec), 50 * cfg.min_per_kg, "一頭 50 公斤的鹿要 100 分鐘的工")
	T.check(not island_carcass.by_hand(rec), "鹿徒手解不開")
	T.eq(rec.hide, "island_items:hide_medium", "鹿皮是中張")
	-- 皮還沒剝下來之前割不到肉
	local meat, hides, ticks = 0, 0, 0
	local skin_ticks = math.ceil(island_carcass.total_min(rec) * cfg.skin_frac / cfg.tick_min)
	for _ = 1, skin_ticks - 1 do
		local out = island_carcass.work(rec, cfg.tick_min, fresh)
		T.check(not out.hide and out.meat == 0, "剝皮的工還沒做滿：什麼都還沒到手")
		ticks = ticks + 1
	end
	local out = island_carcass.work(rec, cfg.tick_min, fresh)
	ticks = ticks + 1
	T.eq(out.hide, "island_items:hide_medium", "剝皮的工做滿：皮整張下來")
	T.check(rec.skinned and rec.hide == nil, "屍體上記著皮已經剝掉")
	meat = meat + out.meat
	-- 做到一半停下來：剩多少記在屍體上
	for _ = 1, 4 do
		meat = meat + island_carcass.work(rec, cfg.tick_min, fresh).meat
		ticks = ticks + 1
	end
	T.check(meat > 0 and meat < 50, "割了一部分（" .. meat .. " 塊）")
	T.eq(rec.meat_left, 50 - meat, "還剩多少肉記著")
	local name, note = island_carcass.describe(rec, fresh)
	T.eq(note, "還新鮮，皮已經剝掉，肉割走了一部分", "外觀看得出來：" .. tostring(note))
	T.check(island_carcass.kg_now(rec) < 50, "割走的不算在屍體的重量裡")
	-- 換另一個人接著做：工是加在同一個數上
	while island_carcass.anything_left(rec, fresh) do
		local o = island_carcass.work(rec, cfg.tick_min, fresh)
		T.check(not o.hide, "皮只有一張")
		meat = meat + o.meat
		ticks = ticks + 1
		T.check(ticks <= 1000, "做得完")
	end
	T.eq(meat, 50, "肉的總量跟原本打倒就掉的一樣：50 塊")
	T.eq(ticks * cfg.tick_min, 100, "總共 100 分鐘的工，不管分幾次、幾個人")
	T.eq(select(2, island_carcass.describe(rec, fresh)), "還新鮮，皮已經剝掉，肉已經割光", "解完的樣子")
	T.eq(island_carcass.work(rec, cfg.tick_min, fresh).meat, 0, "解完了再做也沒有東西")
	-- 各種份量都不多不少
	for _, n in ipairs({ 1, 2, 10, 25, 60, 105, 257 }) do
		local r = carcass("x", "某獸", n * 0.9, "island_items:pork_raw", n, true)
		local sum, guard = 0, 0
		while island_carcass.anything_left(r, fresh) and guard < 5000 do
			sum = sum + island_carcass.work(r, cfg.tick_min, fresh).meat
			guard = guard + 1
		end
		T.eq(sum, n, n .. " 塊肉的屍體解完得到 " .. n .. " 塊")
	end
end)

case("小動物與獸皮的大小：雞徒手解得開、沒有皮；皮照體重分小中大張；發臭的屍體割下來的是發臭的肉", function()
	local cfg = island_carcass.CFG
	local fresh, stale = island_carcass.stage_at(0), island_carcass.stage_at(1)
	local hen = carcass("chicken", "雞", 1.5, "island_items:chicken_meat_raw", 2, false)
	T.check(island_carcass.by_hand(hen), "雞徒手解得開")
	T.eq(hen.hide, nil, "雞沒有皮可剝")
	T.eq(island_carcass.total_min(hen), cfg.min_floor, "再小也要最少的工")
	local sum = 0
	for _ = 1, cfg.min_floor / cfg.tick_min do
		local out = island_carcass.work(hen, cfg.tick_min, fresh)
		T.check(not out.hide, "沒有皮")
		sum = sum + out.meat
	end
	T.eq(sum, 2, "一隻雞兩塊肉")
	-- 皮的大小照死的時候多重
	T.eq(island_items.hide_for(0.9), nil, "剛出生的小豬剝不成一張")
	T.eq(island_items.hide_for(8).id, "hide_small", "山羌：小張")
	T.eq(island_items.hide_for(28).id, "hide_medium", "山羊：中張")
	T.eq(island_items.hide_for(95).id, "hide_medium", "豬：中張")
	T.eq(island_items.hide_for(350).id, "hide_large", "水牛：大張")
	for _, h in ipairs(island_items.HIDES) do
		T.check(core.registered_items[h.item], "有這樣物品：" .. h.item)
		T.eq(island_items.kg(h.item), h.kg, "重量寫在資料上")
		T.check(h.area_m2 > 0, "留了面積給以後鞣皮、做風箱用")
		T.check(island_items.USE[h.item], "有用法")
	end
	T.check(not carcass("deer", "梅花鹿", 50, "island_items:venison_raw", 50, false).hide, "物種沒有皮的資料就沒有皮")
	-- 老鼠那一類：沒有肉的資料，屍體上沒有東西可取
	local rat = carcass("rat", "老鼠", 0.2, nil, 0, false)
	T.check(not island_carcass.anything_left(rat, fresh), "老鼠的屍體上沒有成塊的肉")
	-- 發臭：肉換成發臭的那一樣，皮還剝得下來；每一種生肉都有發臭的那一樣
	local deer = carcass("deer", "梅花鹿", 50, "island_items:venison_raw", 50, true)
	local got_hide, item
	while island_carcass.anything_left(deer, stale) do
		local out = island_carcass.work(deer, cfg.tick_min, stale)
		got_hide = got_hide or out.hide
		item = item or out.meat_item
	end
	T.eq(item, "island_items:venison_spoiled", "發臭的屍體割下來的是發臭的生鹿肉")
	T.eq(got_hide, "island_items:hide_medium", "發臭了皮還剝得下來")
	local n = 0
	for raw, spoiled in pairs(island_items.SPOILED) do
		n = n + 1
		T.check(core.registered_items[raw] and core.registered_items[spoiled], raw .. " 和發臭的那一樣都是物品")
		T.eq(island_items.kg(spoiled), island_items.kg(raw), "一塊一樣重")
		T.check(island_items.USE[spoiled], "有用法")
	end
	T.eq(n, #island_items.MEATS + 1, "鹿肉加上肉表的每一種")
	-- 物種表裡每一種會掉肉的動物，肉都有發臭的那一樣
	for id, sp in pairs(island_animals.SPECIES) do
		for iname in pairs(sp.drops or {}) do
			T.check(island_items.SPOILED[iname], sp.zh .. "的肉有發臭的那一樣")
		end
		T.check(sp.school or sp.life or sp.kg, sp.zh .. "：留得下屍體的都有體重")
	end
end)

case("吃腐肉：一塊多半就染上病（跟生水生病同一套機率），新鮮的生肉少得多；利器是物品資料上的屬性", function()
	local function food(name)
		for _, f in ipairs(island_items.FOOD) do
			if f.name == name then
				return f
			end
		end
	end
	local raw, spoiled = food("island_items:venison_raw"), food("island_items:venison_spoiled")
	T.check(raw and spoiled, "兩樣都吃得下去")
	T.eq(spoiled.kcal, raw.kcal, "熱量一樣")
	-- 生病是機率（SPEC §4.1）：一人吃一塊，數多少人染上——發臭的十個有九個，新鮮的生肉約四個有一個
	local function rate(f)
		local hit = 0
		for i = 1, 2000 do
			local b = island_body.new(60, 30, i)
			island_body.eat(b, f.kcal, f.ill_p)
			hit = hit + (b.incubate_h > 0 and 1 or 0)
		end
		return hit / 2000
	end
	T.check(spoiled.spoiled and spoiled.ill_p > raw.ill_p, "發臭的比新鮮的生肉容易吃出病")
	T.check(math.abs(rate(spoiled) - spoiled.ill_p) < 0.03, ("吃一塊發臭的：染上的頻率 %.3f ≈ %.2f"):format(rate(spoiled), spoiled.ill_p))
	T.check(math.abs(rate(raw) - raw.ill_p) < 0.04, ("吃一塊新鮮的生鹿肉：%.3f ≈ %.2f"):format(rate(raw), raw.ill_p))
	-- 沒指名要吃什麼時，發臭的排在最後才拿
	local last_fresh, first_spoiled
	for i, f in ipairs(island_items.FOOD) do
		local is_spoiled = false
		for _, s in pairs(island_items.SPOILED) do
			is_spoiled = is_spoiled or s == f.name
		end
		if is_spoiled then
			first_spoiled = first_spoiled or i
		else
			last_fresh = i
		end
	end
	T.check(first_spoiled > last_fresh, "發臭的肉排在所有別的食物後面")
	-- 利器
	local function cuts(name)
		return ((core.registered_items[name].groups or {}).cut or 0) > 0
	end
	for _, name in ipairs({ "island_items:knife", "island_items:sharp_stone", "island_items:stone_sword",
		"island_items:axe", "island_items:stone_axe" }) do
		T.check(cuts(name), name .. " 割得開皮肉")
	end
	for _, name in ipairs({ "island_items:hoe", "island_items:sharp_bamboo", "island_items:stone", "island_items:handle" }) do
		T.check(not cuts(name), name .. " 不是利器")
	end
end)

case("皮骨角羽筋脂（SPEC §3.5.3）：解體表照性別、長成與肥瘦；配方用到的東西都是登記過的物品；鹿角膠照〈使槎錄〉的比例", function()
	local function got(sp, sex, adult, factor)
		local out = {}
		for _, g in ipairs(island_items.animal_parts(sp, sex, adult, factor)) do
			out[g[1]] = g[2]
		end
		return out
	end
	for sp, list in pairs(island_items.ANIMAL_PARTS) do
		for _, p in ipairs(list) do
			T.check(core.registered_items[p.item], sp .. " 出的 " .. p.item .. " 是物品")
			T.check(p.by == "fixed" or p.by == "weight", sp .. " 的 by")
			T.check(p.n >= 1, sp .. " 的個數")
		end
	end
	local stag, doe = got("deer", "m", true), got("deer", "f", true)
	T.eq(stag["island_items:antler"], 2, "成年公鹿兩支角")
	T.eq(doe["island_items:antler"], nil, "母鹿沒有角")
	T.eq(got("deer", "m", false)["island_items:antler"], nil, "沒長成的公鹿沒有角")
	T.eq(stag["island_items:bone"], 8, "骨頭不看大小")
	T.eq(got("deer", "f", true, 0.1)["island_items:fat"], 1, "瘦小的也至少一塊脂肪")
	T.check(got("pig", "f", true)["island_items:fat"] > got("deer", "f", true)["island_items:fat"], "家豬比鹿肥")
	T.eq(got("chicken", "f", true)["island_items:feather"], 1, "雞有羽毛")
	T.eq(#island_items.animal_parts("rat", "f", true), 0, "表裡沒有的動物什麼也不出")

	-- 配方用到的材料、成品、工具都得是登記過的物品或方塊（獸皮還沒註冊時，用到它的配方不上表）
	for _, r in ipairs(island_items.RECIPES) do
		T.check(not r.product or core.registered_items[r.product] or core.registered_nodes[r.product], r.zh .. " 的成品是物品：" .. tostring(r.product))
		for name in pairs(r.ingredients) do
			T.check(core.registered_items[name], r.zh .. " 的材料是物品：" .. name)
		end
		T.check(not r.tool or core.registered_items[r.tool], r.zh .. " 的工具是物品")
		if r.tool_group then
			local any = false
			for _, def in pairs(core.registered_items) do
				any = any or ((def.groups or {})[r.tool_group] or 0) > 0
			end
			T.check(any, r.zh .. " 的工具群組有東西：" .. r.tool_group)
		end
	end
	local by = {}
	for _, r in ipairs(island_items.RECIPES) do
		by[r.id] = r
	end
	-- 刮皮：獸皮三種大小各一條同名的做法，材料是帶 hide 群組的那一張；生皮的張數、工時照面積
	T.eq(core.registered_items["island_items:hide"], nil, "沒有單一的「獸皮」物品（只有小、中、大張）")
	for _, h in ipairs(island_items.HIDES) do
		local r = by["flesh_" .. h.id]
		T.check(r and r.zh == "刮皮" and r.ingredients[h.item] == 1, h.zh .. " 刮得成生皮")
		T.check(((core.registered_items[h.item].groups or {}).hide or 0) > 0, h.zh .. " 帶 hide 群組")
		T.eq(r.count, math.max(1, math.floor(h.area_m2 / island_items.RAWHIDE_M2 + 0.5)), h.zh .. " 刮出的張數照面積")
		T.check(r.count * island_items.kg(r.product) <= island_items.kg(h.item) + 1e-9, h.zh .. " 刮出來的生皮不比原來的皮重")
		T.eq(r.mins, 90 * r.count, h.zh .. " 的工時照張數")
	end
	T.eq(by.flesh_hide_small.count, 1, "小張一張")
	T.check(by.flesh_hide_large.count > by.flesh_hide_medium.count, "大張刮出來的比中張多")
	-- 〈使槎3〉「角百對，只可煎膠二十餘觔」：兩百支約 12 公斤 → 一支約 0.06 公斤
	local g = by.antler_glue
	T.check(math.abs(island_items.kg(g.product) * g.count / g.ingredients["island_items:antler"] - 0.06) < 1e-9, "一支角出 0.06 公斤膠")
	T.eq(g.near_node, "group:fire", "煎膠要在火邊")
	-- 皮囊做出來的是容器表裡的那一種（跟船上帶來的水囊同一樣東西）
	local skin = by.leather_waterskin
	local is_container = false
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		is_container = is_container or c.empty == skin.product
	end
	T.check(is_container, "皮囊是裝水的容器")
	T.eq(by.tan_leather.near_node, "group:fire", "鞣皮要燻：在火邊")
	-- 工具群組是資料：刀、尖石刮得了皮；骨錐、刀扎得了孔；鐵鍋熬得了膠
	local function has(name, grp)
		return ((core.registered_items[name].groups or {})[grp] or 0) > 0
	end
	T.check(has("island_items:knife", "scraper") and has("island_items:sharp_stone", "scraper"), "刮皮的刃")
	T.check(has("island_items:bone_awl", "awl") and has("island_items:knife", "awl"), "扎孔的尖")
	T.check(has("island_items:iron_pot", "on_fire") and has("island_items:clay_pot", "on_fire"), "熬膠的鍋：容器表上放得上火的")
	T.check(not has("island_items:clay_jar", "on_fire"), "陶罐放不上火")
	T.eq(by.antler_glue.tool_group, "on_fire", "煎膠認的是放得上火的鍋")
	-- 新物種：大的有骨、筋、脂肪；屍體整具解完副產物才到手
	T.check(#island_items.animal_parts("bear", "f", true) == 3 and #island_items.animal_parts("cat", "f", true) == 0, "黑熊有、貓沒有")
	local parts = island_items.animal_parts("deer", "m", true, 1)
	local rec = island_carcass.new("deer", "梅花鹿", 75, "island_items:venison_raw", 10, true, "test", 0, nil, parts)
	local fresh = island_carcass.stage_at(0)
	local total = island_carcass.total_min(rec)
	local out = island_carcass.work(rec, total - 5, fresh)
	T.check(out.hide and not out.parts and rec.parts, "還沒解完：皮下來了，副產物還在身上")
	T.check(island_carcass.anything_left(rec, fresh), "還有東西可取")
	out = island_carcass.work(rec, 5, fresh)
	T.check(out.parts == parts and rec.parts == nil and rec.meat_left == 0, "解完：骨、筋、脂肪、角一起到手")
	T.check(not island_carcass.anything_left(rec, fresh), "取完了")
end)

-- 生育、血統、成長（SPEC §4.7、D38、D39）：純計算的部分
-- ------------------------------------------------------------------
local function near(a, b)
	return math.abs(a - b) < 1e-9
end

case("血統：小孩的成分是父母成分的平均；Ken 的例子是 A 1/2、B 1/4、C 1/4", function()
	local L = island_lineage
	-- 祖父母 A、B，外祖父母 A、C（登島那一代：自己的模型 100%）
	local father = L.mix(L.founder("A"), L.founder("B"))
	local mother = L.mix(L.founder("A"), L.founder("C"))
	T.check(near(father.A, 0.5) and near(father.B, 0.5), "父親的成分 A、B 各半")
	-- 父親實際用的是 B、母親用的是 C：傳下去的是成分，不是抽到的模型
	local child = L.mix(father, mother)
	T.check(near(child.A, 0.5) and near(child.B, 0.25) and near(child.C, 0.25),
		"小孩成分 " .. L.text(child))
	local sum = 0
	for _, f in pairs(child) do
		sum = sum + f
	end
	T.check(near(sum, 1), "成分總和是 1")
	-- 照成分抽：u 落在哪一段就是哪個模型（照字母排：A 0–0.5、B 0.5–0.75、C 0.75–1）
	T.eq(L.draw(child, 0.0), "A", "u=0")
	T.eq(L.draw(child, 0.49), "A", "u=0.49")
	T.eq(L.draw(child, 0.5), "B", "u=0.5")
	T.eq(L.draw(child, 0.74), "B", "u=0.74")
	T.eq(L.draw(child, 0.75), "C", "u=0.75")
	T.eq(L.draw(child, 0.999), "C", "u=0.999")
	-- 抽很多次，比例對得上成分
	local n, count = 20000, { A = 0, B = 0, C = 0 }
	for i = 1, n do
		local m = L.draw(child, island_clock.rand(i, 5111))
		count[m] = count[m] + 1
	end
	T.check(math.abs(count.A / n - 0.5) < 0.02 and math.abs(count.B / n - 0.25) < 0.02
		and math.abs(count.C / n - 0.25) < 0.02,
		("抽 %d 次：A %d、B %d、C %d"):format(n, count.A, count.B, count.C))
	-- 同一個孩子（同一個種子）每次抽到的都一樣
	T.eq(L.draw(child, island_clock.rand(77, 5111)), L.draw(child, island_clock.rand(77, 5111)), "固定種子可重現")
end)

case("血統：一邊沒有成分就照另一邊；D21 擋掉的模型永遠抽不到", function()
	local L = island_lineage
	local one = L.mix(nil, L.founder("A"))
	T.check(near(one.A, 1), "只有母親有成分")
	T.check(L.mix(nil, nil) == nil, "兩邊都沒有＝沒有成分")
	T.check(L.draw(nil, 0.3) == nil and L.draw({}, 0.3) == nil, "沒有成分抽不出模型")
	T.check(L.model_allowed("claude-haiku-5-5") and not L.model_allowed("claude-fable-5-2")
		and not L.model_allowed("Claude-Mythos-5") and not L.model_allowed(""), "D21 名單")
	local mixed = { ["claude-fable-5-2"] = 0.5, ["claude-haiku-5-5"] = 0.25, ["claude-opus-5-6"] = 0.25 }
	for i = 0, 99 do
		local m = L.draw(mixed, i / 100)
		T.check(m == "claude-haiku-5-5" or m == "claude-opus-5-6", "抽到了不能用的模型 " .. tostring(m))
	end
	T.eq(L.draw(mixed, 0.49), "claude-haiku-5-5", "剩下的照比例放大（各半）")
	T.eq(L.draw(mixed, 0.51), "claude-opus-5-6", "剩下的照比例放大（各半）")
	T.check(L.draw({ ["claude-mythos-5-2"] = 1 }, 0.2) == nil, "只有不能用的模型＝抽不出來")
end)

case("受孕：只有排卵前五天到當天同房才可能懷上；年紀越大越難、五十歲以後不會", function()
	local F = island_family.CFG
	local p = island_family.p_cycle_day
	T.eq(p(F.ovulation_day - 6), 0, "可孕窗之前")
	T.eq(p(F.ovulation_day + 1), 0, "排卵之後")
	T.check(near(p(F.ovulation_day - 5), 0.10), "窗口第一天 0.10")
	T.check(near(p(F.ovulation_day), 0.33), "排卵當天 0.33")
	T.check(p(F.ovulation_day - 2) > p(F.ovulation_day - 4), "越接近排卵越高")
	local a = island_family.age_factor
	T.eq(a(17), 0, "十七歲")
	T.eq(a(25), 1.0, "二十五歲")
	T.check(a(18) < a(21) and a(21) < a(25), "剛成年的比較難")
	T.check(a(38) < a(30) and a(43) < a(38) and a(47) < a(43), "三十五歲以後一路下降")
	T.eq(a(50), 0, "五十歲")
	-- 一個週期同房再多次也只擲一次：每個女人每個週期的位置是固定的
	local d1, c1 = island_family.cycle_of(7, 100)
	local d2, c2 = island_family.cycle_of(7, 100 + F.cycle_days)
	T.eq(d1, d2, "隔一個週期是同一天")
	T.eq(c2, c1 + 1, "週期編號加一")
	-- 臨床流產：整段加起來就是那個年紀的比例
	for _, years in ipairs({ 22, 37, 46 }) do
		local alive = 1
		for d = F.early_loss_days + 1, F.loss_until_day do
			alive = alive * (1 - island_family.clinical_loss_per_day(years, d))
		end
		local want = island_repro.band(F.loss_by_age, years)
		T.check(math.abs((1 - alive) - want) < 0.002, ("%d 歲流產 %.3f，應為 %.3f"):format(years, 1 - alive, want))
	end
end)

case("成長：體重隨年紀增加、十八歲是大人的體重；孩子每公斤吃得多、喝得多、做事慢", function()
	local G = island_body.GROWTH
	for _, sex in ipairs({ "男", "女" }) do
		local last = 0
		for y = 0, 18, 0.5 do
			local w = G.weight(sex, y)
			T.check(w >= last, sex .. " " .. y .. " 歲體重沒有比前半年輕")
			last = w
		end
		T.check(near(G.weight(sex, 18), G.ADULT_KG[sex]) and near(G.weight(sex, 40), G.ADULT_KG[sex]), sex .. "十八歲以後是大人的體重")
		T.check(G.weight(sex, 0) > 2.5 and G.weight(sex, 0) < 3.5, sex .. "出生體重 " .. G.weight(sex, 0))
	end
	local b = island_body.new(3, 0)
	island_body.grow(b, "女", 0)
	T.check(b.ability == 0, "嬰兒不會走")
	T.check(b.kcal_factor > 2 and b.water_factor > 2, "嬰兒每公斤要的熱量和水是大人的兩倍以上")
	T.check(near(b.reserve / b.cap, 0.8), "儲備照比例跟著體重走")
	island_body.grow(b, "女", 5)
	T.check(b.ability > 0.3 and b.ability < 1 and b.weight > 14 and b.weight < 18, "五歲 " .. b.weight .. " 公斤")
	island_body.grow(b, "女", 18)
	T.check(b.ability == nil and b.kcal_factor == nil and b.water_factor == nil and b.fatigue_factor == nil, "長成了：係數拿掉")
	T.eq(b.weight, 50, "成年女性 50 公斤")
	-- 嬰兒一天的消耗：水比大人少，但照體重算多得多；懷孕多出來的消耗加得進去
	local baby, adult = island_body.new(3, 0), island_body.new(50, 30)
	island_body.grow(baby, "女", 0)
	island_body.tick(baby, "rest", 24)
	island_body.tick(adult, "rest", 24)
	T.check(baby.water_deficit < adult.water_deficit, "嬰兒一天喝的比大人少")
	T.check(baby.water_deficit / baby.weight > 2 * adult.water_deficit / adult.weight, "照體重算多一倍以上")
	local preg = island_body.new(50, 30)
	preg.extra_kcal_day, preg.extra_water_l_day = 475, 0.3
	island_body.tick(preg, "rest", 24)
	T.check(near((adult.reserve - preg.reserve), 475), "懷孕後期一天多燒 475 大卡")
	T.check(near(preg.water_deficit - adult.water_deficit, 0.3), "一天多要 0.3 公升水")
end)

case("共用的查表與每日機率：牲口和人用同一份", function()
	local R = island_repro
	T.eq(R.curve({ { 0, 5 }, { 730, 50 } }, 365), 27.5, "直線內插")
	T.eq(R.curve({ { 0, 5 }, { 730, 50 } }, 9999), 50, "超過就取最後的值")
	T.eq(R.band({ { 0, 1 }, { 10, 2 }, { 20, 3 } }, 15), 2, "分段表")
	T.check(R.band({ { 5, 1 } }, 2) == nil, "還沒到第一段")
	local total = 1 - (1 - R.per_day(0.22, 28)) ^ 28
	T.check(math.abs(total - 0.22) < 1e-9, "攤成每天之後加起來還是原來的機率")
	T.eq(R.chance(3, 10, 4711, 0.5), R.chance(3, 10, 4711, 0.5), "同一隻同一天問幾次都一樣")
	local hits = 0
	for id = 1, 4000 do
		hits = hits + (R.is_female(id, 5109, 100 / 205) and 1 or 0)
	end
	T.check(math.abs(hits / 4000 - 100 / 205) < 0.03, "女嬰約佔 100/205：" .. hits / 4000)
end)

-- 煉鐵與打鐵（SPEC §4.6.1）--------------------------------------------------

local function recipe_by_id(id)
	for _, r in ipairs(island_items.RECIPES) do
		if r.id == id then
			return r
		end
	end
end

case("煉鐵的資料：新東西都有名字、重量、用法；煉爐、鍛爐、石砧有配方和拆除得回；會用壞的工具都在磨損表", function()
	for _, id in ipairs({ "iron_bloom", "iron_bar", "scrap_iron", "slag", "iron_ore_roasted", "iron_ore_crushed",
		"copper_ore_crushed", "copper_ingot", "gold_ingot", "gold_coin", "bellows", "stone_hammer", "tongs",
		"iron_hammer", "iron_tongs", "iron_pick", "axe_head", "hoe_head", "knife_blade" }) do
		local name = "island_items:" .. id
		T.check(core.registered_items[name] and core.registered_items[name].description, id .. " 有中文名")
		T.check(island_items.KG[name] and island_items.KG[name] > 0, id .. " 有重量")
		T.check(island_items.USE[name], id .. " 有用法")
	end
	for _, id in ipairs({ "bellows", "stone_hammer", "tongs", "iron_hammer", "iron_tongs", "iron_pick" }) do
		T.check(island_items.WEAR["island_items:" .. id], id .. " 會用壞")
	end
	for _, id in ipairs({ "bloomery", "forge", "stone_anvil" }) do
		local r = recipe_by_id(id)
		T.check(r and r.in_place and r.salvage, id .. " 是就地砌的構件、寫了拆除得回")
		T.check(island_items.USE[r.product] and island_items.KG[r.product] > 0, id .. " 有通則條目的資料")
	end
	T.eq(core.registered_items["island_items:iron_pick"].groups.pick, 3, "鐵鎬是第三級的鎬（石 1、銅 2、鐵 3）")
	-- 鐵的取代石頭、木頭的：同一個群組
	T.eq(core.registered_items["island_items:stone_hammer"].groups.hammer, 1, "石鎚是鎚")
	T.eq(core.registered_items["island_items:iron_hammer"].groups.hammer, 2, "鐵鎚是鎚")
	T.check(island_items.METAL.blow_tick_min * 2 < island_items.METAL.stall_min, "鼓風結算的間隔比停風容忍短得多")
end)

case("煉鐵的換算：礦石、木炭、皮革照它們登記的重量換算一爐的料、焙燒與敲碎、鍛打用料；礦點的量夠煉約 150 公斤鐵料", function()
	island_items.metal_hookup() -- 相依的東西（木炭、礦石、皮革）都載入之後再接一次
	local I = "island_items:"
	local C = I .. "charcoal"
	local function jin(kg) -- 幾公斤木炭是幾個（一個一斤，進位）
		return math.ceil(kg / island_items.kg(C) - 1e-9)
	end
	T.check(recipe_by_id("open_furnace") and recipe_by_id("rehaft_axe"), "開爐在；裝柄走換柄那一條")
	T.check(not recipe_by_id("axe_haft"), "沒有另一條裝柄的配方")
	local iron = island_items.smelt("iron")
	T.eq(iron.charge[C], jin(85), "一爐 85 公斤木炭")
	T.eq(iron.charge[C], 142, "＝142 斤")
	T.eq(iron.charge[I .. "iron_ore_crushed"], 6, "25 公斤礦料＝6 份（一份 5 公斤的礦焙燒後剩 4.4 公斤）")
	T.check(math.abs(island_items.kg(I .. "iron_ore_crushed") - 4.4) < 1e-9, "礦料一份 4.4 公斤")
	local roast = recipe_by_id("roast_iron_ore")
	T.eq(roast.ingredients[I .. "iron_ore"], 6, "焙燒一次一爐的量")
	T.eq(roast.ingredients[I .. "log"], 2, "柴與礦約一比一：30 公斤礦用原木 2 根")
	T.eq(recipe_by_id("crush_iron_ore").count, 6, "敲碎不增不減")
	local copper = island_items.smelt("copper")
	T.eq(copper.charge[I .. "copper_ore_crushed"], 1, "銅礦料一份")
	T.eq(copper.charge[C], jin(4.5), "4.5 公斤木炭")
	-- 鍛打用料：成品含鐵 ÷ 0.7（鐵料，一塊 0.1 公斤）或 ÷ 0.9（廢鐵，一塊一兩 37.5 克），進位
	local want = { knife_blade = { 8, 15 }, axe_head = { 15, 30 }, hoe_head = { 22, 45 },
		iron_pick = { 22, 45 }, iron_hammer = { 15, 30 }, iron_tongs = { 15, 30 } }
	for id, n in pairs(want) do
		T.eq(recipe_by_id(id).ingredients[I .. "iron_bar"], n[1], id .. " 用鐵料")
		T.eq(recipe_by_id(id .. "_scrap").ingredients[I .. "scrap_iron"], n[2], id .. " 用廢鐵")
	end
	T.eq(recipe_by_id("iron_pick").ingredients[I .. "handle"], 1, "鐵鎬要木柄")
	-- 打鐵要的工具不只一件
	local tools = island_items.recipe_tools(recipe_by_id("axe_head"))
	T.eq(#tools, 3, "打鐵要鎚、夾、風箱")
	T.eq(tools[1].group .. tools[2].group .. tools[3].group, "hammertongsbellows", "三件都認群組")
	T.eq(recipe_by_id("axe_head").near_also, "group:anvil", "還要石砧")
	-- 風箱的皮：鞣過的皮革，張數照面積
	local bel = recipe_by_id("bellows")
	T.eq(bel.ingredients[I .. "leather"], math.ceil(island_items.METAL.bellows_m2 / island_items.RAWHIDE_M2 - 1e-9), "風箱的皮革照面積算")
	T.eq(bel.ingredients[I .. "leather"], 7, "2 平方公尺＝7 張皮革")
	for name in pairs(bel.ingredients) do
		T.check(((core.registered_items[name].groups or {}).hide or 0) == 0, "風箱不直接吃沒處理的獸皮")
	end
	-- 重打：磨掉多少補多少
	local life = island_items.WEAR[I .. "axe"].life
	T.eq(island_items.reforge_need(I .. "axe", life * 0.5)[I .. "iron_bar"], 2, "用掉一半的斧頭補 2 小塊")
	T.eq(island_items.reforge_need(I .. "axe", life * 0.99)[I .. "iron_bar"], 4, "快壞的斧頭補 4 小塊")
	T.eq(island_items.reforge_need(I .. "axe", life * 0.5)[C], jin(5), "重打用木炭 5 公斤")
	-- 重跑不會重複加
	local n = #island_items.RECIPES
	island_items.metal_hookup()
	T.eq(#island_items.RECIPES, n, "重跑 hookup 配方不變多")
	-- 礦點那張表的比例＝這條鏈實際的產率：一爐 6 塊礦石（30 公斤）平均得粗鐵 3.75 公斤、鍛實剩一半
	local bar = recipe_by_id("iron_bar")
	local bloom_kg = (iron.yield_kg[1] + iron.yield_kg[2]) / 2
	local bar_per_bloom = bar.count * island_items.kg(I .. "iron_bar") / (bar.ingredients[I .. "iron_bloom"] * island_items.kg(I .. "iron_bloom"))
	local frac = bloom_kg * bar_per_bloom / (roast.ingredients[I .. "iron_ore"] * island_items.kg(I .. "iron_ore"))
	T.check(math.abs(island_nodes.ORE_BY_ID.iron_ore.metal_frac - frac) < 1e-9,
		("礦表的礦石到鐵料比例 %.4f 對得上煉鐵這條鏈 %.4f"):format(island_nodes.ORE_BY_ID.iron_ore.metal_frac, frac))
end)

case("同一個成品有好幾種做法（SPEC §4.3.1）：每一條各有做法編號，寫哪一條就做哪一條；材料不齊照實回報，不換成湊得齊的另一條", function()
	-- D70（Q4）：原本寫「繩子」，世界挑身上材料湊得齊的那一條。現在世界不挑：寫的做法編號是哪一條就做哪一條
	local R = island_refs
	local by_id = {}
	for _, r in ipairs(island_items.RECIPES) do
		by_id[r.id] = r
	end
	local RATTAN, RAMIE = "island_items:rattan", "island_items:ramie_fiber"
	local rattan_tag, ramie_tag = R.recipe_tag(by_id.twine_rattan), R.recipe_tag(by_id.twine_ramie)
	T.check(rattan_tag ~= ramie_tag and rattan_tag ~= R.recipe_tag(by_id.twine_fiber), "搓繩子的幾條做法各是不同的號")
	local st = fake({ { name = RATTAN, count = 2 } })
	local tag = held_refs(st)
	island_actors.ACT.craft(st, { action = "craft", target = "繩子", with = tag[RATTAN] })
	T.eq(st.wake, "對象寫的是「繩子」，沒有做法編號，什麼也沒做", "寫成品的名字：R2，不替他挑一條")
	T.eq(st.act.kind, "idle", "寫名字：沒開始做")
	island_actors.ACT.craft(st, { action = "craft", target = rattan_tag, with = tag[RATTAN] })
	T.eq(st.act.kind, "busy", "寫藤繩那一條、with 寫藤條：搓得成")
	T.eq(st.act.hand, RATTAN, "用的是藤條")
	st = fake({ { name = RAMIE, count = 10 } })
	tag = held_refs(st)
	island_actors.ACT.craft(st, { action = "craft", target = ramie_tag, with = tag[RAMIE] })
	T.eq(st.act.hand, RAMIE, "寫苧麻繩那一條：用苧麻纖維搓")
	-- 寫了藤繩那一條、with 卻寫苧麻纖維：不替他換成苧麻繩那一條
	st = fake({ { name = RAMIE, count = 10 } })
	tag = held_refs(st)
	island_actors.ACT.craft(st, { action = "craft", target = rattan_tag, with = tag[RAMIE] })
	T.eq(st.act.kind, "idle", "材料是另一條做法的：不做")
	T.check(st.wake and st.wake:find(tag[RAMIE], 1, true), "照實講 with 寫的那一樣用不上：" .. tostring(st.wake))
	T.eq(st.held[1].count, 10, "苧麻纖維沒動")
	-- 寫的那一條材料不夠：照實回報，不做
	st = fake({ { name = RAMIE, count = 3 } })
	tag = held_refs(st)
	island_actors.ACT.craft(st, { action = "craft", target = ramie_tag, with = tag[RAMIE] })
	T.eq(st.act.kind, "idle", "湊不齊：不做")
	T.check(st.wake and st.wake:find("材料不夠", 1, true), "回報缺材料：" .. tostring(st.wake))
	T.eq(st.held[1].count, 3, "材料沒扣")
end)

case("苧麻、線、布（SPEC §3.5.3）：一條條配方接得起來，份量前後對得上", function()
	local R = {}
	for _, r in ipairs(island_items.RECIPES) do
		R[r.id] = r
	end
	for _, id in ipairs({ "ret_ramie", "spin_thread", "weave_strip", "bolt_cloth", "cut_cloth", "sew_clothes",
		"knot_net", "fishing_net", "twine_ramie", "loom" }) do
		T.check(R[id], "有這條配方：" .. id)
		T.check(R[id].known, "人人會：" .. id)
		T.check(R[id].mins <= 360, "一份做得完（不到 6 小時）：" .. id)
		T.check(island_items.KG[R[id].product], "成品有重量：" .. id)
		T.check(island_items.USE[R[id].product] or core.registered_nodes[R[id].product], "成品有用法：" .. id)
	end
	local kg = island_items.kg
	-- 一捆鮮莖 5 kg、纖維約 4% → 4 把
	T.check(math.abs(R.ret_ramie.count * kg("island_items:ramie_fiber") - 0.04 * kg("island_items:ramie_stem")) < 1e-9,
		"刮麻：纖維＝鮮莖的 4%")
	-- 績麻脫膠少 25%
	T.check(math.abs(kg("island_items:thread") - 0.75 * kg("island_items:ramie_fiber")) < 1e-9, "績麻：少 25%")
	-- 22 幅＝一匹，跟船上的布一樣重（±0.01 kg）
	T.eq(R.bolt_cloth.ingredients["island_items:cloth_strip"], 22, "22 幅疊成一匹")
	T.eq(R.cut_cloth.count, 22, "一匹裁回 22 幅")
	T.check(math.abs(22 * kg("island_items:cloth_strip") - kg("island_items:cloth")) < 0.01, "22 幅的重量＝一匹")
	-- 一幅用 2 團線，耗損約一成
	local lost = 1 - kg("island_items:cloth_strip") / (2 * kg("island_items:thread"))
	T.check(lost > 0.05 and lost < 0.15, "織布條耗損約一成（" .. lost .. "）")
	T.eq(R.weave_strip.near_node, "group:loom", "織布條要在織布機旁邊")
	T.check(core.registered_nodes["island_nodes:loom"].groups.loom == 1, "織布機方塊帶 loom 群組（認資料，不比名字）")
	-- 一匹布的總工時（SPEC §3.5.3 寫的 323 小時）：割 55 格、刮 11 捆、績 44 團、織 22 幅、疊一次
	local mins = 55 * 2 + 11 * R.ret_ramie.mins + 44 * R.spin_thread.mins + 22 * R.weave_strip.mins + R.bolt_cloth.mins
	T.eq(math.floor(mins / 60 + 0.5), 323, "一匹布約 323 小時")
	-- 島上結的漁網跟船上的差不多重
	local net = 8 * kg("island_items:net_panel") + 3 * kg("island_items:stone")
	T.check(math.abs(net - kg("island_items:fishing_net")) < 1, "漁網約 8 kg（" .. net .. "）")
end)

case("衣服的保暖（SPEC §4.1）：開局那身 0.67 clo＝乾的 24°C；布衣再低 1.5°C；濕透歸零；穿著的才算、各件相加", function()
	local C = island_body.CFG
	T.check(math.abs(island_body.lct_still(0, 0) - 24) < 0.05, "開局的衣服、乾：約 24°C（" .. island_body.lct_still(0, 0) .. "）")
	T.eq(island_body.lct_still(1, 0), C.lct_naked_c, "濕透：等同裸身 28°C")
	T.eq(island_body.lct_still(1, 0.25), C.lct_naked_c, "穿了布衣、濕透：一樣歸零")
	T.check(math.abs(island_body.lct_still(0, 0) - island_body.lct_still(0, 0.25) - 1.5) < 1e-9, "布衣：低 1.5°C")
	local two = { { name = "island_items:clothes", count = 2 }, { name = "island_items:cloth", count = 3 } }
	T.eq(island_items.extra_clo(two), 0, "帶在身上沒穿的布衣不保暖")
	two[#two + 1] = { name = "island_items:clothes", count = 1, worn = true }
	T.eq(island_items.extra_clo(two), 0.25, "穿著的那一件才算；一匹布不是衣服")
	T.eq(island_items.extra_clo({}), 0, "沒帶衣服＝0")
	-- 開局那身不是物品：什麼都沒帶的人就是 0.67 clo（開局的事實，不必穿）
	T.check(math.abs(island_body.lct_still(0, island_items.extra_clo({})) - 24) < 0.05, "開局：身上沒東西也有那身衣褲")
	-- 同樣 21°C 乾、沒風、坐著 8 小時：穿布衣的少燒熱量
	local b1, b2 = island_body.new(60, 30), island_body.new(60, 30)
	for _ = 1, 32 do
		island_body.tick(b1, "rest", 0.25, { temp = 21, rain = 0, wind = 0 })
		island_body.tick(b2, "rest", 0.25, { temp = 21, rain = 0, wind = 0, clo_extra = 0.25 })
	end
	T.check(b2.cold < b1.cold and b2.reserve > b1.reserve, "穿布衣比較不冷、少燒熱量")
end)

case("食物表：每一樣新食物都是真的物品、有重量；能吃的都有保存天數；裝在竹筒裡的喝完留下空竹筒", function()
	local food = {}
	for _, f in ipairs(island_items.FOOD) do
		food[f.name] = f
		T.check(core.registered_items[f.name], "食物是真的物品：" .. f.name)
		T.check(island_items.KEEP_DAYS[f.name], "食物有保存天數：" .. f.name)
	end
	for _, s in ipairs(island_items.FOODSTUFF) do
		local name = "island_items:" .. s.id
		T.check(core.registered_items[name], "物品註冊了：" .. name)
		T.check((island_items.KG[name] or 0) > 0, "有重量：" .. name)
		T.eq(food[name] ~= nil, s.eat ~= nil, "能不能直接吃照資料：" .. name)
		T.check(island_items.USE[name] or s.eat, "有用法或能吃（通則印得出東西）：" .. name)
	end
	for sp, m in pairs(island_items.MILK) do
		T.eq(food[m.item].leaves, m.vessel, sp .. " 的奶喝完留下裝它的容器")
		T.check(math.abs(island_items.KG[m.item] - island_items.KG[m.vessel] - m.vessel_l * 1.03) < 1e-6, "奶的重量＝容器＋奶")
	end
	T.eq(food["island_items:bamboo_tube_wine"].leaves, "island_items:bamboo_tube_empty", "酒喝完留下空竹筒")
	-- 不能直接吃的
	for _, id in ipairs({ "wheat", "flour", "watermelon", "pumpkin", "radish_seed", "rice_straw", "cane_top" }) do
		T.check(not food["island_items:" .. id], id .. " 不能直接吃")
	end
	-- 數字照 SPEC 附錄 E「食物表」
	T.eq(food["island_items:flatbread"].kcal, 498, "麵餅一張")
	T.eq(food["island_items:brown_sugar"].kcal, 369, "烏糖一塊")
	T.eq(food["island_items:steamed_cake"].kcal, 486, "蒸糕一塊")
	T.eq(food["island_items:watermelon_slice"].kcal, 90, "西瓜一片")
	T.eq(food["island_items:bamboo_tube_buffalo_milk"].kcal, 999, "牛奶一筒")
	-- 曬乾只少了水：熱量跟那一塊生的一樣
	T.eq(food["island_items:pork_jerky"].kcal, food["island_items:pork_raw"].kcal, "豬肉脯＝一塊生豬肉的熱量")
	T.eq(food["island_items:fish_dried"].kcal, food["island_items:fish_raw"].kcal, "魚乾＝一斤生魚的熱量")
	T.check(food["island_items:pork_jerky"].ill_p < food["island_items:pork_raw"].ill_p, "曬過的比生的乾淨")
end)

case("食物的做法是資料：材料、成品都是真的物品；火邊的都寫了場所；熬糖要鍋和木臼兩樣；鐵鍋算鍋", function()
	local by_id = {}
	for _, r in ipairs(island_items.RECIPES) do
		by_id[r.id] = r
	end
	for _, r in ipairs(island_items.FOOD_RECIPES) do
		T.eq(by_id[r.id], r, "併進配方表了：" .. r.id)
		T.check(core.registered_items[r.product] or core.registered_nodes[r.product], "成品存在：" .. r.product)
		for name, n in pairs(r.ingredients) do
			T.check(core.registered_items[name] and n >= 1, r.id .. " 的材料存在：" .. name)
		end
		T.check(r.mins > 0 and r.count >= 1, r.id .. " 有工時、份數")
		T.eq(r.near_node, r.fire and "group:fire" or nil, r.id .. " 的場所")
	end
	local sugar = by_id.boil_sugar
	T.eq(sugar.tool_group, "on_fire", "熬糖要鍋（放得上火的容器）")
	T.eq(sugar.tools[1], "mortar", "熬糖另外要木臼")
	T.check((core.registered_items["island_items:iron_pot"].groups.on_fire or 0) > 0
		and (core.registered_items["island_items:clay_pot"].groups.on_fire or 0) > 0, "鐵鍋、陶鍋都放得上火")
	T.check((core.registered_items["island_items:mortar"].groups.mortar or 0) > 0, "木臼有「木臼」這個屬性")
	-- 十根蔗（10 公斤）出 0.6 公斤糖：製成率 6%（SPEC 附錄 C）
	local cane_kg = sugar.ingredients["island_items:sugarcane"] * island_items.KG["island_items:sugarcane"]
	local sugar_kg = sugar.count * island_items.KG["island_items:brown_sugar"]
	T.check(math.abs(sugar_kg / cane_kg - 0.06) < 1e-6, "製成率 6%")
end)

case("放著等的加工：兩個樣子的方塊都在；日子照世界時鐘算；要曬的下雨天不算數", function()
	for _, p in ipairs(island_items.PROCESSES) do
		local waiting, done = core.registered_nodes["island_nodes:" .. p.id], core.registered_nodes["island_nodes:" .. p.id .. "_done"]
		T.check(waiting and done, p.id .. " 兩個樣子都註冊了")
		T.eq(waiting._state_zh, p.waiting_zh, "還在等的樣子")
		T.eq(done._state_zh, p.done_zh, "成了的樣子")
		T.eq(done._yields, p.yields, "成了得到什麼")
		T.check(p.recipe.in_place and p.recipe.salvage, p.id .. " 是就地擺的、寫了沒成就收得回什麼")
		for _, y in ipairs(p.yields) do
			T.check(core.registered_items[y[1]], "成品存在：" .. y[1])
		end
	end
	local DAY = 86400
	local wine = island_items.PROCESSES[1]
	T.check(not wine.dry_mm, "酒不看天氣")
	T.eq(island_nodes.process_days_done(wine, 10 * DAY, 13.5 * DAY), 3.5, "不看天氣的：過了幾天就是幾天")
	local rack = island_items.PROCESSES[2]
	T.check(rack.dry_mm, "曬架看天氣")
	-- 找一段有雨的日子：整天過完、雨量不超過門檻的才算
	local from = 400
	local want = 0
	for day = from + 1, from + 59 do
		if island_weather.day_info(day).rain <= rack.dry_mm then
			want = want + 1
		end
	end
	T.eq(island_nodes.process_days_done(rack, from * DAY + 100, (from + 60) * DAY + 100), want, "60 天裡沒下雨的日子")
	T.check(want < 59, "這段日子裡真的有下雨天（" .. want .. "/59）")
	T.eq(island_nodes.process_days_done(rack, from * DAY + 100, from * DAY + 50000), 0, "擺下去當天不算")
end)

-- 建造第三批（SPEC §4.5 構件總表、§3.5.1 存放／照明）：資料齊不齊、算得對不對
case("第三批構件：每一條做法的成品都是真的東西、有重量有用法；存放、照明的資料齊全", function()
	for _, r in ipairs(island_items.FURNISHING_RECIPES) do
		T.check(core.registered_items[r.product] or core.registered_nodes[r.product], "成品是真的東西：" .. r.id)
		T.check(island_items.KG[r.product], "有重量：" .. r.product)
		-- 神像是原本就有的物品，世界裡沒有規則用到它（通則照實寫「目前沒有派得上用場的地方」）
		T.check(island_items.USE[r.product] or r.product == "island_items:god_statue", "有用法：" .. r.product)
		for name in pairs(r.ingredients) do
			T.check(core.registered_items[name] or core.registered_nodes[name], r.id .. " 的材料是真的東西：" .. name)
		end
		-- 不是就地做的，做出來要背得動（體重 50 公斤的人背 25 公斤）
		T.check(r.in_place or island_items.kg(r.product) * r.count <= 25, "做出來背得動：" .. r.id)
	end
	local stores, lights = 0, 0
	for name, def in pairs(core.registered_nodes) do
		local g = def.groups or {}
		-- 牛車也放得了東西，但不是構件（拆不了，SPEC §3.5.4）。開局的貨箱不是特例：跟自己做的同一組欄位
		if (g.crate or 0) > 0 and (g.cart or 0) == 0 then
			stores = stores + 1
			-- 放得下多重沒寫＝不限：只有開局的貨箱（沿用原本的值）
			T.check(def._store and (name == island_crate.NODE and def._store.kg == nil or def._store.kg > 0), "放得下幾公斤寫在資料上：" .. name)
			T.check((g.buildpart or 0) > 0, "存放物是構件：" .. name)
			T.check(def._measure, "量詞寫在資料上：" .. name)
			T.check(not def._portable or island_items.kg(name) <= 25, "整個拿得起來的要背得動：" .. name)
		end
		if (g.lightable or 0) > 0 then
			lights = lights + 1
			local lit = core.registered_nodes[def._lit]
			T.check(lit and (lit.groups.lamp or 0) > 0 and (lit.groups.fire or 0) == 0, "點著的是 lamp、不是 fire：" .. name)
			T.check(lit.light_source and lit.light_source > 0 and lit.light_source < 12, "點著有光、比營火暗：" .. name)
			T.check(def._burn_s > 0 and lit._same_part == name, "燒多久、跟沒點的是同一件：" .. name)
		end
		if (g.bed or 0) > 0 then
			T.check(def._bed.warm_c > 0 and def.walkable == false, "床暖幾度寫在資料上、人走得上去：" .. name)
		end
	end
	T.eq(stores, 6, "貨箱、木箱、竹籃、布袋、竹架、木櫃")
	-- 貨箱沒有自己的規則（Ken 2027-01-02）：跟木箱的差別只在資料——放得下多重（沿用不限）、島上沒有做法
	local cargo, chest = core.registered_nodes[island_crate.NODE], core.registered_nodes["island_nodes:wooden_chest"]
	T.check(cargo._portable and chest._portable and cargo.diggable ~= false, "貨箱跟木箱一樣空的整個拿得起來、不是挖不掉的方塊")
	T.eq(island_items.kg(island_crate.NODE), island_items.kg("island_nodes:wooden_chest"), "空的貨箱跟木箱一樣重")
	T.check(island_items.USE[island_crate.NODE]:find("空的時候整個拿得起來（pick_up）", 1, true), "貨箱的用法講得出空的整個拿得起來")
	T.eq(island_guide.node_key(island_crate.NODE), island_crate.NODE, "貨箱在通則裡是它自己那一條（物品條目），跟木箱同一種")
	-- 曬魚曬肉只有一套（food.lua 的 PROCESSES）：存放的架子不會把東西曬乾，沒有另一組乾貨物品
	T.check(not core.registered_nodes["island_nodes:drying_rack"] and not island_items.DRY
		and not core.registered_items["island_items:venison_dried"], "沒有第二套曬架與乾貨")
	T.eq(lights, 2, "火把、油燈")
	T.check(#island_nodes.LAMP_OIL >= 1, "至少有一種燈油")
	for _, name in ipairs(island_nodes.LAMP_OIL) do
		T.check(core.registered_items[name], "燈油是真的物品：" .. name)
	end
	-- 木提桶：8 公升、一格 1 公升、閉口（不灑、不能當倒水的來源）、不能上火
	local bucket
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		bucket = bucket or (c.empty == "island_items:wooden_bucket" and c)
	end
	T.check(bucket and bucket.water_l == 8 and bucket.steps == 8 and not bucket.open_top and not bucket.on_fire, "木提桶的資料")
	T.eq(island_items.kg(bucket.full), 10, "滿的木提桶 10 公斤")
end)

case("睡在草蓆、床上比較不冷：只有睡著時算，暖幾度照方塊資料", function()
	local function cold(activity, bed_c)
		local b = island_body.new(60, 30)
		island_body.tick(b, activity, 0.01, { temp = 18, rain = 0, wind = 0, bed_c = bed_c })
		return b.cold
	end
	local mat = core.registered_nodes["island_nodes:straw_mat"]._bed.warm_c
	local bed = core.registered_nodes["island_nodes:bamboo_bed"]._bed.warm_c
	T.check(bed > mat, "床比草蓆暖")
	local ground = cold("sleep", 0)
	T.check(math.abs(cold("sleep", mat) - (ground - mat)) < 1e-9, "睡草蓆：冷的程度少了草蓆那幾度")
	T.check(math.abs(cold("sleep", bed) - (ground - bed)) < 1e-9, "睡竹床：少了竹床那幾度")
	T.eq(cold("rest", bed), cold("rest", 0), "坐著歇不算")
end)

case("對象指名：點火把、油燈要寫它的編號；只寫了落點就是一般的生火", function()
	-- D70：原本驗「沒寫火把、油燈的名字就不去找身邊的火把」。現在點燈要 target 寫那一盞的號；
	-- 沒寫 target、at 寫一格地＝在那一格生一堆火；target 寫「火把」這個名字＝R2，什麼都不做
	local st = fake({ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 1 } })
	local tag = held_refs(st)
	local with = tag["island_items:flint_steel"] .. " " .. tag["island_items:branches"]
	on_ground({}, function()
		for _, text in ipairs({ "火把", "油燈" }) do
			island_actors.ACT.start_fire(st, { action = "start_fire", target = text, with = with })
			T.eq(st.wake, "對象寫的是「" .. text .. "」，沒有編號，沒生火", "寫「" .. text .. "」：R2")
			T.eq(st.act.kind, "idle", "寫「" .. text .. "」：沒開始")
		end
		island_actors.ACT.start_fire(st, { action = "start_fire", with = with })
		T.eq(st.wake, "沒寫火生在哪裡，沒生火", "target、at 都沒寫：R1，不替他找地方")
		island_actors.ACT.start_fire(st, { action = "start_fire", at = "(1, 1, 0)", with = with })
		T.eq(st.act.kind, "busy", "一般的生火照原樣")
	end)
end)

case("牛車：載重、空車重量從資料算；牛拉不拉得動、走多快照體重、載重、坡度算（SPEC §3.5.4）", function()
	local C = island_cart.CART
	T.eq(C.capacity_kg, 420, "最多載 700 斤＝420 公斤")
	-- 空車＝兩個車輪＋車架＋四根竹竿＋一條繩
	T.eq(C.empty_kg, 2 * 60 + 55 + 4 * 3 + 5, "空車重量是組裝配方的材料加起來")
	T.eq(island_items.kg(island_cart.NODE), C.empty_kg, "通則印的牛車重量跟空車重量是同一個數")
	-- 一頭 400 公斤的牛：平地滿載拉得動、全速（文獻：一牛約運六七百斤；牛車時速 3–4 公里）
	local v = island_cart.pull(C.capacity_kg, 0, 400)
	T.check(v and math.abs(v - C.ox_mps) < 1e-6, "400 公斤的牛平地滿載全速：" .. tostring(v))
	T.check(C.ox_mps * 3.6 >= 3 and C.ox_mps * 3.6 <= 4, "平地時速在 3–4 公里")
	-- 牛小一點（350 公斤）滿載就慢一些，但還拉得動
	local v350 = island_cart.pull(C.capacity_kg, 0, 350)
	T.check(v350 and v350 < C.ox_mps and v350 > C.ox_mps * 0.8, "350 公斤的牛滿載慢一點：" .. tostring(v350))
	-- 上坡：滿載 16 公尺升一格（6.25%）上得去但慢；升兩格（12.5%）上不去；空車上得去
	local up1 = island_cart.pull(C.capacity_kg, 1 / 16, 400)
	T.check(up1 and up1 < C.ox_mps * 0.6, "滿載緩上坡慢很多：" .. tostring(up1))
	local up2, why = island_cart.pull(C.capacity_kg, 2 / 16, 400)
	T.check(up2 == nil and why == "up", "滿載 12.5% 的坡拉不上去")
	T.check(island_cart.pull(0, 2 / 16, 400), "空車 12.5% 的坡上得去")
	T.check(island_cart.pull(0, 0.5, 400) == nil, "空車也上不了 50% 的坡")
	-- 下坡：牛往後撐。滿載 12.5% 撐得住、25% 撐不住
	T.check(island_cart.pull(C.capacity_kg, -2 / 16, 400), "滿載 12.5% 的下坡撐得住")
	local dn, why2 = island_cart.pull(C.capacity_kg, -0.25, 400)
	T.check(dn == nil and why2 == "down", "滿載 25% 的下坡撐不住")
	-- 載得越重，上得去的坡越緩
	T.check(island_cart.max_grade(0, 400) > island_cart.max_grade(200, 400)
		and island_cart.max_grade(200, 400) > island_cart.max_grade(C.capacity_kg, 400), "越重越上不了坡")
	T.check(island_cart.max_grade(C.capacity_kg, 400) > 1 / 16 and island_cart.max_grade(C.capacity_kg, 400) < 2 / 16,
		"滿載上得去的坡在 6.25% 和 12.5% 之間")
end)

case("牛車：三條配方的材料對得上；車輪、車架的材料放腳邊也算；放東西跟箱籃架櫃同一套；牽牛套車都是 lead", function()
	local C = island_cart.CART
	local by = {}
	for _, r in ipairs(island_items.RECIPES) do
		by[r.id] = r
	end
	T.eq(by.cart_wheel.ingredients["island_items:log"], 4, "車輪用四根原木")
	T.check(by.cart_wheel.ground and by.cart_frame.ground, "車輪、車架的材料放腳邊也算（四根原木一個人拿不齊）")
	T.check(by.ox_cart.in_place and by.ox_cart.product == island_cart.NODE, "牛車就地組裝，做出來是牛車那個方塊")
	T.eq(by.ox_cart.ingredients["island_items:cart_wheel"], 2, "兩個車輪")
	-- 零件比一個人背得動的重（60 公斤的人最多背 30）
	T.check(island_items.kg("island_items:cart_wheel") > 30 and island_items.kg("island_items:cart_frame") > 30, "零件背不動")
	-- 車上放東西跟箱籃架櫃同一套（crate 群組＋_store）：載重上限就是 _store.kg，東西是放在車「上」
	local cdef = core.registered_nodes[island_cart.NODE]
	T.check((cdef.groups.crate or 0) > 0 and (cdef.groups.buildpart or 0) == 0, "牛車放得了東西、不是構件（拆不了）")
	T.eq(cdef._store.kg, C.capacity_kg, "載重上限寫在 _store.kg")
	T.check(cdef._store.on, "東西是放在車上")
	-- 只有役畜（物種資料 draught）套得上車；套車、卸車各是一個動作（D70：原本都是 lead，靠對象欄的字分）
	T.check(island_animals.SPECIES.buffalo.draught and island_animals.SPECIES.buffalo.tame, "水牛牽得了、套得上車")
	T.check(island_items.USE[island_cart.NODE]:find("套車（yoke，", 1, true)
		and island_items.USE[island_cart.NODE]:find("卸車（unyoke，", 1, true)
		and not island_items.USE[island_cart.NODE]:find("對象寫", 1, true), "通則講的是 yoke、unyoke")
end)

-- 方塊的樣子（SPEC §10）：建築與地面的方塊各用自己的貼圖、照實物畫，不拿別的貼圖染色湊
local TEXTURE_RULE_SKIP = { "tree", "leaves", "bamboo", "bush", "crop", "remains", "carcass" } -- 植物另有分支；遺體、動物屍體照 §10 刻意拿活著的貼圖上色
local TEXTURE_MODS = { "island_nodes", "island_items", "island_farm", "island_actors" } -- 貼圖可能放在哪些 mod

local function texture_names(def)
	local out = {}
	for _, t in ipairs(def.tiles or {}) do
		out[#out + 1] = type(t) == "table" and t.name or t
	end
	for _, t in ipairs(def.special_tiles or {}) do
		out[#out + 1] = type(t) == "table" and t.name or t
	end
	return out
end

case("方塊的貼圖：每個建築與地面的方塊有自己的貼圖檔，不染色湊，共用的只有資料裡寫明理由的", function()
	local users, checked, pending = {}, 0, {}
	for name, def in pairs(core.registered_nodes) do
		local skip = name == "air" or name == "ignore" or not (def.tiles and #def.tiles > 0)
		for _, g in ipairs(TEXTURE_RULE_SKIP) do
			skip = skip or (def.groups and (def.groups[g] or 0) > 0)
		end
		-- 還沒畫自己的貼圖的（island_nodes.TEXTURE_PENDING）先不管；但已經合規的不能還留在表上
		if not skip and island_nodes.TEXTURE_PENDING[name] then
			skip = true
			pending[name] = def
		end
		if not skip then
			checked = checked + 1
			for _, tex in ipairs(texture_names(def)) do
				T.check(not tex:find("^", 1, true), name .. " 的貼圖是拿別的貼圖加工湊的：" .. tex)
				local found = false
				for _, mod in ipairs(TEXTURE_MODS) do
					local f = io.open(core.get_modpath(mod) .. "/textures/" .. tex, "rb")
					if f then
						f:close()
						found = true
					end
				end
				T.check(found, name .. " 用的貼圖檔不存在：" .. tex)
				users[tex] = users[tex] or {}
				users[tex][name] = true
			end
		end
	end
	T.check(checked >= 25, "檢查到的方塊太少（" .. checked .. "），是不是沒載入")
	for name in pairs(island_nodes.TEXTURE_PENDING) do
		T.check(pending[name], "TEXTURE_PENDING 列了不存在（或不歸這條規則管）的方塊：" .. name)
	end
	-- 借＝加工別的貼圖，或那張貼圖別的方塊（含植物）也在用
	local used_by = {}
	for name, def in pairs(core.registered_nodes) do
		for _, tex in ipairs(texture_names(def)) do
			used_by[tex] = used_by[tex] or {}
			used_by[tex][name] = true
		end
	end
	for name, def in pairs(pending) do
		local borrowed = false
		for _, tex in ipairs(texture_names(def)) do
			local others = false
			for other in pairs(used_by[tex] or {}) do
				others = others or other ~= name
			end
			borrowed = borrowed or tex:find("^", 1, true) ~= nil or others
		end
		T.check(borrowed, name .. " 已經有自己的貼圖了，從 TEXTURE_PENDING 刪掉")
	end
	for tex, set in pairs(users) do
		local names = {}
		for n in pairs(set) do
			names[#names + 1] = n
		end
		if #names > 1 then
			local allow = island_nodes.SHARED_TEXTURES[tex]
			T.check(allow and allow.why ~= "", tex .. " 被好幾個方塊共用、資料裡沒寫理由：" .. table.concat(names, "、"))
			local listed = {}
			for _, n in ipairs(allow.nodes) do
				listed[n] = true
			end
			for _, n in ipairs(names) do
				T.check(listed[n], tex .. " 的共用理由沒列到 " .. n)
			end
		end
	end
	-- 以前湊出來或借來的，現在要各自一張（Ken 2027-01-01 點名的那幾個）
	local function tiles_of(n)
		return table.concat(texture_names(core.registered_nodes[n]), ",")
	end
	T.check(tiles_of("island_nodes:bamboo_fence") ~= tiles_of("island_nodes:bamboo_wall"), "竹籬和竹牆不同貼圖")
	T.check(not tiles_of("island_nodes:wooden_post"):find("island_tree", 1, true), "木柱不借活樹幹的貼圖")
	T.check(tiles_of("island_nodes:stove") ~= tiles_of("island_nodes:stove_lit"), "灶燒著火看得出來")
end)

-- 換了樣子不能改到規則（SPEC §4.5）：擋不擋路、過不過得去、幾格高照舊。
-- 沒寫 collision_box 的 nodebox 由引擎拿 node_box 當碰撞，所以門和灶的 node_box 也要釘住
case("方塊換了樣子，碰撞與高度照舊：竹籬一格半、門兩格、開著的門走得過、灶矮一座", function()
	local R = core.registered_nodes
	local function same(a, b)
		if type(a) ~= type(b) then return false end
		if type(a) ~= "table" then return math.abs(a - b) < 1e-9 end
		if #a ~= #b then return false end
		for i = 1, #a do
			if not same(a[i], b[i]) then return false end
		end
		return true
	end
	local function no_fixed_collision(def)
		return def.collision_box == nil or def.collision_box.type ~= "fixed"
	end
	local fence = R["island_nodes:bamboo_fence"]
	T.check(same(fence.collision_box.fixed, { -0.5, -0.5, -0.5, 0.5, 1.0, 0.5 }), "竹籬碰撞一格半高、占滿一格")
	T.eq(fence.walkable ~= false, true, "竹籬擋路")
	T.eq(fence.groups.porous, 1, "竹籬透風")
	for _, b in ipairs(fence.node_box.fixed) do
		T.check(b[5] <= 1.0 + 1e-9, "竹籬畫出來的竿子不高過擋得住的一格半")
	end
	local door, open = R["island_nodes:door"], R["island_nodes:door_open"]
	T.check(same(door.node_box.fixed, { -0.5, -0.5, -0.5, 0.5, 1.5, 0.5 }) and no_fixed_collision(door), "關著的門：兩格高的整塊")
	T.eq(door.walkable ~= false, true, "關著的門擋路")
	T.check(same(open.node_box.fixed, { -0.5, -0.5, -0.5, -0.38, 1.5, 0.5 }) and no_fixed_collision(open), "開著的門：門板收在一邊")
	T.eq(open.walkable, false, "開著的門走得過")
	T.eq(door.groups.tall, 1, "門連上面一格也占著")
	for _, n in ipairs({ "island_nodes:stove", "island_nodes:stove_lit" }) do
		local s = R[n]
		T.check(same(s.node_box.fixed, { -0.45, -0.5, -0.45, 0.45, 0.1, 0.45 }) and no_fixed_collision(s), n .. " 矮矮一座")
		T.eq(s.groups.porous, 1, n .. " 不擋風")
	end
	T.check(same(R["island_nodes:wooden_post"].node_box.fixed, { -0.22, -0.5, -0.22, 0.22, 0.5, 0.22 }), "木柱粗細照舊")
	for _, n in ipairs({ "bamboo_wall", "thatch_roof", "earth_wall", "rammed_earth_wall", "stone_wall", "bamboo_roof",
		"well", "well_pit" }) do
		local d = R["island_nodes:" .. n]
		T.check((d.drawtype or "normal") == "normal" and d.walkable ~= false and no_fixed_collision(d), n .. " 仍是整格實心方塊")
		T.eq(d.groups.porous, nil, n .. " 沒有變成透風")
	end
end)

case("物品縮圖：每一樣拿得起來的東西都有自己的圖，檔案在、不跟別的東西共用", function()
	-- SPEC §10 物品縮圖。起因：雞蛋、椰子、林投果共用野果的圖，地上的雞蛋看起來是一顆紅蘋果
	-- 還沒畫的（island_items.ICON_PENDING）先借圖：借的那張檔案要在；已經有自己的圖的不能還留在表上
	local owner = {}
	island_items.wire_icons() -- 遊戲裡是全部載完後自動跑；不開遊戲的測試自己叫一次（重複叫沒有影響）
	local names = island_items.carriable()
	T.check(#names > 60, "拿得起來的東西清單 " .. #names .. " 樣")
	for name in pairs(island_items.ICON_PENDING) do
		local def = core.registered_items[name] or core.registered_nodes[name]
		T.check(def, "ICON_PENDING 列了沒有的東西：" .. name)
		T.check(not island_items.own_icon(name), name .. " 已經有自己的縮圖了，從 ICON_PENDING 刪掉")
		local borrowed = (def.inventory_image or ""):match("^[^%^]*")
		if borrowed ~= "" then
			local f = io.open(core.get_modpath("island_items") .. "/textures/" .. borrowed, "rb")
			T.check(f, name .. " 借的圖檔 " .. borrowed .. " 存在")
			f:close()
		end
	end
	for _, name in ipairs(names) do
		if not island_items.ICON_PENDING[name] then
			local def = core.registered_items[name] or core.registered_nodes[name]
			local mod, id = name:match("^([%w_]+):([%w_]+)$")
			local img = def.inventory_image
			T.eq(img, "island_item_" .. id .. ".png", name .. " 的圖檔名對得上物品名")
			if core.registered_nodes[name] then
				T.eq(def.wield_image, img, name .. "（構件）手上和地上看到的也是這張")
		end
		local f = io.open(core.get_modpath(mod) .. "/textures/" .. img, "rb")
		T.check(f, name .. " 的圖檔 " .. mod .. "/textures/" .. img .. " 存在")
		f:close()
		T.check(not owner[img], img .. " 被 " .. tostring(owner[img]) .. " 和 " .. name .. " 共用")
		owner[img] = name
		end
	end
end)

-- ------------------------------------------------------------------
-- 弓箭、劍、護甲（SPEC §3.5.1「射的東西」「護甲」；island_items/arms.lua）
-- ------------------------------------------------------------------
case("弓箭的資料：弓、每一種箭都有名字、重量、用法、配方；箭的等級是利度；射中的傷走同一個受傷模型", function()
	local I = "island_items:"
	local R = island_items.RANGED[I .. "bow"]
	T.check(R and R.ammo == "arrow" and R.energy_j > 0 and R.range_m > 0 and R.draw_s > 0, "弓在射的東西那張表上")
	for name, r in pairs(island_items.RANGED) do
		T.check(core.registered_items[name] and island_items.KG[name] > 0 and island_items.USE[name], name .. " 是物品、有重量與用法")
		-- 擲的（鏢槍）出去的就是它自己、折了就沒了；其餘的（弓、弩）放一發磨損一次
		T.check(r.thrown and not r.ammo or island_items.WEAR[name] and r.ammo, name .. " 會用壞，或是擲出去的")
		T.check(r.hold_zh and r.verb and r.unit, name .. " 寫了回報用的字")
		T.check(r.break_hit >= 0 and r.break_hit <= 1 and r.break_miss >= 0 and r.break_miss <= 1, name .. " 的折損是機率")
		T.check(island_items.ranged_line(name):find("attack", 1, true), name .. " 的通則講得出怎麼射")
	end
	local made = {}
	for _, r in ipairs(island_items.RECIPES) do
		if r.product then
			made[r.product] = true
			for ing in pairs(r.ingredients) do
				T.check(core.registered_items[ing], r.id .. " 的材料 " .. ing .. " 是登記過的物品")
			end
		end
	end
	T.check(made[I .. "bow"], "弓有配方")
	local prev
	for _, a in ipairs(island_items.ARROWS) do
		local name = I .. a.id
		T.check(island_items.is_ammo(name, "arrow"), a.id .. " 是箭")
		T.check(island_items.KG[name] > 0 and island_items.USE[name] and made[name], a.id .. " 有重量、用法、配方")
		local s = island_items.STRIKE[name]
		T.check(s.point and s.sharp == a.sharp, a.id .. " 的利度就是它的等級")
		local d, kinds = island_body.strike_of(island_items.shot_props(I .. "bow", name))
		T.eq(table.concat(kinds, "+"), "stab", a.id .. " 射中是刺傷")
		T.check(d > 0, a.id .. " 射中有傷")
		prev = d
	end
	T.check(not island_items.is_ammo(I .. "knife", "arrow") and not island_items.is_ammo(I .. "bow", "arrow"), "刀、弓不是箭")
	-- 同一把弓：鏃越利傷越重；鐵鏃箭一箭約等於刀刺一下
	local function shot(id)
		return (island_body.strike_of(island_items.shot_props(I .. "bow", I .. id)))
	end
	T.check(shot("arrow_iron") > shot("arrow_stone") and shot("arrow_stone") > shot("arrow_bone"), "鐵鏃 ＞ 石鏃 ＞ 骨鏃")
	T.eq(shot("arrow_stone"), shot("arrow_bamboo"), "石鏃和削尖的竹一樣利（同尖石、削尖的竹竿）")
	local knife = (island_body.strike_of(island_items.strike_props(I .. "knife")))
	local iron_max = (island_body.strike_of(island_items.strike_props(I .. "iron_sword")))
	T.check(math.abs(shot("arrow_iron") - 1.1) < 0.1 and shot("arrow_iron") >= knife, "鐵鏃箭一箭約 1.1：" .. shot("arrow_iron"))
	core.log("action", ("[selftest] 　一箭的傷：鐵鏃 %.2f、石鏃 %.2f、骨鏃 %.2f、削尖的竹 %.2f")
		:format(shot("arrow_iron"), shot("arrow_stone"), shot("arrow_bone"), shot("arrow_bamboo")))
	-- 射中的箭跟揮的一樣進 island_body.hit：雞一箭倒，鹿要好幾箭
	local hen = { weight = 1.5 }
	local _, cause = island_body.hit(hen, island_items.shot_props(I .. "bow", I .. "arrow_iron"), 0.3, 0.9, 0.99)
	T.eq(cause, "傷重", "鐵鏃箭射中雞的身上，一箭就死")
	local deer = { weight = 50 }
	_, cause = island_body.hit(deer, island_items.shot_props(I .. "bow", I .. "arrow_iron"), 0.3, 0.9, 0.99)
	T.check(cause == nil and island_body.conscious(deer), "鹿挨一箭還站著")
	-- 弩、鏢槍是同一張表的另外兩列：同一支鐵鏃箭，弩射的比弓重；鏢槍擲出去的是它自己
	local function by(launcher, ammo)
		return (island_body.strike_of(island_items.shot_props(I .. launcher, I .. ammo)))
	end
	T.check(by("crossbow", "arrow_iron") > shot("arrow_iron"), "弩比弓有力")
	local J = island_items.RANGED[I .. "javelin"]
	T.check(J.thrown and not J.two_hands and island_items.RANGED[I .. "crossbow"].two_hands, "鏢槍一手擲；弓、弩兩手都佔著")
	local jd, jk = island_body.strike_of(island_items.shot_props(I .. "javelin", I .. "javelin"))
	T.check(jd > 0.9 and jd < iron_max and table.concat(jk, "+") == "stab", "鏢槍擲中是刺傷：" .. jd)
	T.check(island_items.ranged_line(I .. "javelin"):find("擲", 1, true) and not island_items.ranged_line(I .. "javelin"):find("箭", 1, true),
		"通則的鏢槍講擲、不講箭")
	T.check(made[I .. "crossbow"] and made[I .. "javelin"] and made[I .. "crossbow_trigger"] and made[I .. "javelin_head"],
		"弩、鏢槍、弩機、鐵鏢頭都有配方")
	core.log("action", ("[selftest] 　鐵鏃一發的傷：弓 %.2f、弩 %.2f；鏢槍 %.2f"):format(shot("arrow_iron"), by("crossbow", "arrow_iron"), jd))
	-- 拿在手上戳（with 寫箭）：照手的力道算，比射出去的輕
	T.check((island_body.strike_of(island_items.strike_props(I .. "arrow_iron"))) < shot("arrow_iron"), "手拿著箭戳比射的輕")
end)

case("射不射得中：越遠越難、目標越小越難；貼著射幾乎必中", function()
	local R = island_items.RANGED["island_items:bow"]
	local p = island_items.shot_hit_p
	T.check(p(R, 1, 60) > 0.99, "一公尺外射人幾乎必中：" .. p(R, 1, 60))
	local last = 1
	for _, d in ipairs({ 5, 10, 20, 30, 50 }) do
		local now = p(R, d, 60)
		T.check(now < last and now > 0, d .. " 公尺比近的難：" .. now)
		last = now
	end
	T.check(p(R, 20, 1.5) < p(R, 20, 50) and p(R, 20, 50) < p(R, 20, 350), "雞比鹿難射、鹿比水牛難射")
	core.log("action", ("[selftest] 　射人（60 公斤）命中率：5 公尺 %d%%、10 公尺 %d%%、20 公尺 %d%%、30 公尺 %d%%、50 公尺 %d%%；"
		.. "20 公尺射雞 %d%%、鹿 %d%%、水牛 %d%%"):format(p(R, 5, 60) * 100, p(R, 10, 60) * 100, p(R, 20, 60) * 100,
		p(R, 30, 60) * 100, p(R, 50, 60) * 100, p(R, 20, 1.5) * 100, p(R, 20, 50) * 100, p(R, 20, 350) * 100))
end)

case("護甲：護住的部位照資料減傷、流的血跟著減；沒護到的部位照舊；好幾件只算減得最多的；鐵的擋得比皮的多", function()
	local I = "island_items:"
	local knife = island_items.strike_props(I .. "knife")
	local function body()
		return { weight = 60 }
	end
	for name, a in pairs(island_items.ARMOR) do
		T.check(core.registered_items[name] and island_items.KG[name] > 0 and island_items.USE[name], name .. " 有名字、重量、用法")
		T.check(island_items.WEAR[name] and island_items.WEAR[name].per == "use", name .. " 擋一下磨損一次")
		T.check(#a.parts > 0, name .. " 寫了護哪裡")
		for _, part in ipairs(a.parts) do
			T.check(island_body.PART_ZH[part], name .. " 護的部位 " .. part .. " 是受傷模型裡的部位")
		end
		for _, k in ipairs({ "blunt", "cut", "stab" }) do
			T.check(a[k] and a[k] >= 0 and a[k] < 1, name .. " 的 " .. k .. " 減幾成")
		end
		local line = island_items.armor_line(name)
		T.check(line and not line:find("%d"), name .. " 的通則只講護哪裡、不講數字：" .. tostring(line))
		local how = island_items.WEARABLE[name].state
		T.check(how == "戴著" or how == "穿著" or how == "舉著", name .. " 寫了穿在身上的樣子")
		local has_recipe
		for _, r in ipairs(island_items.RECIPES) do
			has_recipe = has_recipe or r.product == name
		end
		T.check(has_recipe, name .. " 有配方")
	end
	-- 穿著的一筆（SPEC §3.5.1「穿戴」）
	local function W(id)
		return { name = I .. id, count = 1, worn = true }
	end
	for name in pairs(island_items.ARMOR) do
		local w = island_items.WEARABLE[name]
		T.check(w and w.slot and w.state and w.on and w.off, name .. " 在穿戴表上寫了哪一層、字眼")
	end
	T.eq(island_items.guard_of({ { name = I .. "knife" } }), nil, "沒有護甲＝nil")
	T.eq(island_items.guard_of({ { name = I .. "leather_armor", count = 1 }, { name = I .. "wooden_shield", count = 1 } }, true), nil,
		"帶在身上沒穿、沒舉的不算")
	-- r1=0.3 打在身上、r2=0.9 砍、r3=0.99 沒傷到大血管
	local bare = island_body.hit(body(), knife, 0.3, 0.9, 0.99)
	T.eq(island_body.hit(body(), knife, 0.3, 0.9, 0.99, nil, island_items.guard_of({ { name = I .. "leather_armor" } })).dmg, bare.dmg,
		"沒穿的皮甲不減傷")
	local g = island_items.guard_of({ W("leather_armor") })
	local w = island_body.hit(body(), knife, 0.3, 0.9, 0.99, nil, g)
	local cut = island_items.ARMOR[I .. "leather_armor"].cut
	T.check(math.abs(w.dmg - bare.dmg * (1 - cut)) < 1e-9, "皮甲護著身上：砍傷少 " .. cut * 100 .. "%")
	T.check(math.abs(w.bleed - bare.bleed * (1 - cut)) < 1e-9, "流的血跟著少")
	T.eq(#w.guard .. w.guard[1], "1" .. I .. "leather_armor", "傷口記著是哪一件擋的（磨損用）")
	-- 刺（r2 小）減得比砍少
	local stab_bare = island_body.hit(body(), knife, 0.3, 0.1, 0.99)
	local stab = island_body.hit(body(), knife, 0.3, 0.1, 0.99, nil, g)
	T.check(stab.dmg / stab_bare.dmg > w.dmg / bare.dmg, "皮甲擋刺不如擋砍")
	-- 打在頭上（r1 小）：皮甲護不到
	local head_bare = island_body.hit(body(), knife, 0.01, 0.9, 0.99)
	local head = island_body.hit(body(), knife, 0.01, 0.9, 0.99, nil, g)
	T.eq(head.dmg, head_bare.dmg, "皮甲護不到頭")
	T.eq(head.guard, nil, "沒擋到＝沒有哪一件磨損")
	-- 兩層穿著的護同一處（鎖子甲外面穿鐵甲）：一層一層減，兩件都記著（各磨損一次）
	g = island_items.guard_of({ W("chainmail"), W("iron_armor"), { name = I .. "leather_armor", count = 1 } })
	w = island_body.hit(body(), knife, 0.3, 0.9, 0.99, nil, g)
	local pass = (1 - island_items.ARMOR[I .. "chainmail"].cut) * (1 - island_items.ARMOR[I .. "iron_armor"].cut)
	T.check(math.abs(w.dmg - bare.dmg * pass) < 1e-9, "鎖子甲＋鐵甲：兩層相乘；沒穿的皮甲不算")
	T.eq(table.concat(w.guard, ","), I .. "chainmail," .. I .. "iron_armor", "擋到的是穿著的那兩件")
	T.check(island_items.WEARABLE[I .. "chainmail"].slot ~= island_items.WEARABLE[I .. "iron_armor"].slot, "鎖子甲跟甲不同層，疊得起來")
	T.eq(island_items.WEARABLE[I .. "leather_armor"].slot, island_items.WEARABLE[I .. "iron_armor"].slot, "皮甲跟鐵甲同一層")
	T.eq(island_items.worn_in_slot({ W("iron_armor") }, "vest").name, I .. "iron_armor", "查得到這一層穿著什麼")
	T.eq(island_items.worn_in_slot({ { name = I .. "iron_armor" } }, "vest"), nil, "沒穿的不佔那一層")
	-- 傷到大血管的機率跟著減：r3 剛好落在「沒護甲會傷到、有護甲不會」的那一段
	local p = island_body.INJURY.major_p.cut.torso
	T.check(island_body.hit(body(), knife, 0.3, 0.9, p * 0.9).major, "沒護甲：傷到大血管")
	T.check(not island_body.hit(body(), knife, 0.3, 0.9, p * 0.9, nil, g).major, "有鐵甲：沒傷到")
	-- 藤甲、藤盔不做（Ken：1700 年文獻查無）
	T.check(not core.registered_items[I .. "rattan_armor"] and not core.registered_items[I .. "rattan_helmet"], "沒有藤甲、藤盔")
	-- 腳是一個部位（從腿分出來的）：機率加起來還是 1、平均倍數不變；皮靴護腳、護臂護手臂
	local psum, avg = 0, 0
	for _, part in ipairs(island_body.INJURY.parts) do
		psum, avg = psum + part.p, avg + part.p * part.mult
	end
	T.check(math.abs(psum - 1) < 1e-9, "打中哪裡的機率加起來是 1")
	T.check(math.abs(avg - 0.95) < 1e-9, "平均倍數跟加腳之前一樣（0.95）：" .. avg)
	local foot_bare = island_body.hit(body(), knife, 0.99, 0.9, 0.99)
	T.eq(foot_bare.part, "foot", "r1 最大的那一段＝腳")
	T.eq(island_body.PART_ZH.foot, "腳", "腳有中文名")
	local foot = island_body.hit(body(), knife, 0.99, 0.9, 0.99, nil, island_items.guard_of({ W("leather_boots") }))
	T.check(foot.dmg < foot_bare.dmg and foot.guard[1] == I .. "leather_boots", "皮靴護腳")
	local arm_bare = island_body.hit(body(), knife, 0.7, 0.9, 0.99)
	T.eq(arm_bare.part, "arm", "r1=0.7＝手臂")
	local arm = island_body.hit(body(), knife, 0.7, 0.9, 0.99, nil, island_items.guard_of({ W("leather_bracers") }))
	T.check(arm.dmg < arm_bare.dmg, "護臂護手臂")
	T.check(island_body.hit(body(), knife, 0.7, 0.9, 0.99, nil, island_items.guard_of({ W("chainmail") })).dmg < arm.dmg,
		"鎖子甲也護手臂，擋砍比皮的多")
	-- 木盾舉著才擋，而且人要醒著；舉著佔一隻手
	local shield = { W("wooden_shield") }
	T.eq(island_items.guard_of(shield, false), nil, "睡著、倒地：舉著的木盾不算")
	g = island_items.guard_of(shield, true)
	T.check(g and g.torso and g.arm and not g.head, "舉著的木盾護身上和手臂")
	T.check(island_items.guard_of({ W("leather_cap") }, false).head, "穿在身上的不管醒不醒都算")
	T.check(island_items.armor_line(I .. "wooden_shield"):find("舉起來（put_on）才算數", 1, true), "通則講木盾要舉起來")
	T.check(island_items.armor_line(I .. "iron_helmet"):find("戴上（put_on）才算數", 1, true), "通則講鐵盔要戴上")
	T.eq(island_items.hands_busy(shield), 1, "舉著的木盾佔一隻手")
	T.eq(island_items.hands_busy({ { name = I .. "wooden_shield" }, W("iron_armor") }), 0, "沒舉的木盾、穿著的甲不佔手")
	-- 旁人看得出來：只列穿著的，照身上的順序、同一種只講一次；沒有＝nil
	local on = { W("iron_helmet"), { name = I .. "knife" }, W("leather_armor"), W("wooden_shield"),
		{ name = I .. "iron_helmet", count = 1 }, { name = I .. "leather_trousers", count = 1 }, W("clothes") }
	T.eq(island_items.worn_zh(on, true), "戴著鐵盔、穿著皮甲、舉著木盾", "看得出穿著什麼；沒穿的皮褲、布衣不列")
	T.eq(island_items.worn_zh(on, false), "戴著鐵盔、穿著皮甲", "睡著、倒地的人不算舉著盾")
	T.eq(island_items.worn_zh({ { name = I .. "iron_helmet" } }, true), nil, "帶著沒穿就沒得講")
	-- 「身上」欄：穿戴類的註明穿著沒有；不是穿戴類的、貨箱和地上的不加註
	T.eq(table.concat(island_items.list_zh(on, nil, true), "、"),
		"鐵盔〔戴著〕、刀、皮甲（護身的皮背心）〔穿著〕、木盾〔舉著〕、鐵盔〔沒戴〕、皮褲〔沒穿〕、布衣（長袖上衣）〔穿著〕", "身上欄的寫法")
	T.eq(table.concat(island_items.list_zh({ { name = I .. "iron_helmet", count = 2 } }), "、"), "鐵盔×2", "不是身上的不加註")
	-- 護甲算重量（負重照既有的重量表；穿著、帶著都算）、皮甲穿著算一件厚背心的保暖
	T.check(island_items.kg(I .. "iron_armor") > island_items.kg(I .. "leather_armor"), "鐵甲比皮甲重")
	T.eq(island_items.extra_clo({ { name = I .. "leather_armor" } }), 0, "沒穿的皮甲不保暖")
	T.eq(island_items.extra_clo({ W("leather_armor") }), 0.22, "穿著的皮甲保暖 0.22 clo")
	T.check(math.abs(island_items.extra_clo({ W("leather_armor"), W("clothes") }) - 0.47) < 1e-9, "跟穿著的布衣加在一起")
	T.eq(island_items.extra_clo({ W("iron_armor") }), 0, "鐵甲不保暖")
end)

case("穿上、脫下（SPEC §3.5.1「穿戴」）：穿上才算穿著；每種做不成的情況照實回報；重量不變；存檔讀得回來", function()
	local I = "island_items:"
	local D = island_items.DRESS
	local st = fake({ { name = I .. "leather_armor", count = 2 }, { name = I .. "iron_armor", count = 1 },
		{ name = I .. "clothes", count = 1 }, { name = I .. "wooden_shield", count = 1 }, { name = I .. "knife", count = 1 } })
	st.log, st.name = {}, "測試"
	-- D70：target 寫身上那一行的編號。每次照現在身上的東西發號（穿著的與沒穿的分兩行，跟快照一樣）；
	-- 這裡替角色寫下他會寫的那一行：穿上寫沒穿著的那一行、脫下寫穿著的那一行（沒有那一行就寫另一行）
	local tags = {}
	st.id, st.last_pos = st.id or 7, st.last_pos or vector.new(0, 0, 0) -- 身上的東西「在哪」＝這個人在哪
	local function run(action, target)
		local R = island_refs
		local reg = R.begin()
		local pick
		for i, it in ipairs(st.held) do
			local t = R.add(reg, { no = 100 + i, kind = "held", owner = st.id, name = it.name, worn = it.worn,
				zh = island_actors.short_zh(it.name) })
			if target ~= "" and t.zh == target then
				local want = action == "take_off"
				if not pick or (it.worn and true or false) == want then
					pick = t
				end
			end
		end
		st.refs = reg
		tags[target] = pick and R.tag(pick.no) or nil
		island_actors.ACT[action](st, { action = action, target = pick and R.tag(pick.no) or target })
		local secs = st.act.kind == "busy" and st.act.left or 0
		if secs > 0 then
			T.eq(st.act.effort, island_actors.EFFORT.dress, "穿脫有寫強度")
			island_actors.busy_step(st, secs)
		end
		return st.wake, secs
	end
	local kg0 = island_actors.carried_kg(st)
	T.eq(island_actors.guard_of(st), nil, "做出來、拿到的一律沒穿")
	T.eq(run("put_on", ""), "沒寫要穿戴哪一件，沒穿上", "沒寫哪一件：不替他挑")
	T.eq(run("take_off", ""), "沒寫要脫下哪一件，沒脫下", "沒寫脫哪一件")
	T.eq(run("put_on", "刀"), tags["刀"] .. " 刀在身上，可是它不是穿戴在身上的東西，沒穿上", "不是穿戴的東西")
	local said = run("take_off", "皮甲")
	T.eq(said, tags["皮甲"] .. " 皮甲帶在身上，沒有穿著，沒脫下", "沒穿著的脫不了")
	local secs
	said, secs = run("put_on", "皮甲")
	T.eq(said, "穿上了皮甲", "穿上")
	T.eq(secs, D.on_s, "穿上要 " .. D.on_s .. " 秒")
	T.check(island_actors.guard_of(st).torso, "穿著的皮甲擋得到")
	T.eq(island_actors.held_count(st, I .. "leather_armor"), 1, "另一件還是沒穿的（拿得走的只有它）")
	T.eq(run("put_on", "鐵甲"), "身上已經穿著皮甲，鐵甲沒穿上", "同一層已經穿了別的：不替他先脫再穿")
	T.eq(run("put_on", "皮甲"), "身上已經穿著皮甲，皮甲沒穿上", "同一種的第二件也穿不上")
	T.eq(run("put_on", "布衣"), "穿上了布衣", "不同層疊得起來")
	T.eq(island_items.extra_clo(st.held), 0.47, "皮甲＋布衣的保暖加起來")
	said = run("put_on", "布衣")
	T.eq(said, tags["布衣"] .. " 布衣已經穿著了，沒穿上", "已經穿著（寫的是穿著的那一行）")
	said, secs = run("put_on", "木盾")
	T.eq(said .. secs, "舉起了木盾" .. D.hand_on_s, "舉盾是同一個動作，快得多")
	T.eq(island_items.hands_busy(st.held), 1, "舉著佔一隻手")
	st.act = { kind = "sleep" }
	T.eq(island_actors.guard_of(st).arm, nil, "睡著：舉著的木盾不算（皮甲照算）")
	st.act = { kind = "idle" }
	T.check(math.abs(island_actors.carried_kg(st) - kg0) < 1e-9, "穿著、帶著一樣重")
	-- 穿著的不會被順手拿走
	T.eq(run("put_down", "布衣"), "布衣穿著，沒有脫下，沒放下", "放下：寫的是穿著的那一件，照實講")
	T.eq(island_actors.take_units(st, I .. "leather_armor", 2), nil, "兩件皮甲裡穿著的那一件拿不走")
	-- 存檔：穿著的狀態跟著那一筆走
	st.last_pos = vector.new(0, 0, 0)
	-- （真的寫成字串再讀回來在引擎案例裡驗：純計算的環境沒有 core.serialize）
	local rec = island_actors.record(st)
	T.eq(island_items.worn_zh(rec.held, true), island_items.worn_zh(st.held, true), "存檔讀回來穿著的還是那幾件")
	T.eq(island_items.extra_clo(rec.held), 0.47, "讀回來保暖一樣")
	-- 脫下：沒用過的併回沒穿的那一疊
	said, secs = run("take_off", "皮甲")
	T.eq(said .. secs, "脫下了皮甲" .. D.off_s, "脫下")
	T.eq(island_actors.held_count(st, I .. "leather_armor"), 2, "兩件都是沒穿的了")
	T.eq(island_actors.guard_of(st).torso.cut.items[1], I .. "wooden_shield", "身上只剩木盾擋")
	T.eq(run("take_off", "木盾"), "收起了木盾", "收盾")
	T.eq(island_actors.guard_of(st), nil, "都脫了：沒有東西擋")
	T.eq(run("put_on", "鐵甲"), "穿上了鐵甲", "那一層空出來了才穿得上")
end)

case("劍與鍛打：鐵劍、鐵箭鏃、鐵盔、鐵甲用鐵料或廢鐵在鍛爐打，銅劍用銅錠；會用壞、壞了留下金屬", function()
	local I = "island_items:"
	local function recipes(product)
		local out = {}
		for _, r in ipairs(island_items.RECIPES) do
			if r.product == product then
				out[#out + 1] = r
			end
		end
		return out
	end
	for _, id in ipairs({ "iron_sword", "arrowhead_iron", "iron_helmet", "iron_armor", "chainmail", "crossbow_trigger", "javelin_head" }) do
		local rs = recipes(I .. id)
		T.eq(#rs, 2, id .. " 有鐵料、廢鐵兩條配方")
		for _, r in ipairs(rs) do
			T.eq(r.near_node, "island_nodes:forge_lit", id .. " 要燒著的鍛爐")
			T.eq(r.tool_group, "hammer", id .. " 要鎚")
			T.check((r.ingredients[I .. "iron_bar"] or r.ingredients[I .. "scrap_iron"]) >= 1 and r.ingredients[I .. "charcoal"] >= 1,
				id .. " 要鐵和木炭")
		end
	end
	local sword = recipes(I .. "iron_sword")[1]
	-- 含鐵 1 公斤、新鐵十耗其三、一小塊 0.1 公斤 → 15 小塊；要一支木柄
	T.eq(sword.ingredients[I .. "iron_bar"], 15, "鐵劍用鐵料 15 小塊")
	T.eq(sword.ingredients[I .. "handle"], 1, "鐵劍要一支木柄")
	T.eq(recipes(I .. "arrowhead_iron")[1].count, 5, "鐵箭鏃一次打五個")
	T.eq(recipes(I .. "iron_armor")[1].ingredients[I .. "leather_thong"], 4, "鐵甲要皮條串")
	for _, id in ipairs({ "copper_helmet", "copper_armor" }) do
		local rs = recipes(I .. id)
		T.check(#rs == 1 and rs[1].ingredients[I .. "copper_ingot"] >= 10 and not rs[1].ingredients[I .. "iron_bar"], id .. " 用銅錠打")
	end
	local copper = recipes(I .. "copper_sword")
	T.eq(#copper, 1, "銅劍一條配方")
	T.check(copper[1].ingredients[I .. "copper_ingot"] >= 10 and not copper[1].ingredients[I .. "iron_bar"], "銅劍用銅錠")
	for _, id in ipairs({ "iron_sword", "copper_sword", "wooden_sword", "bow" }) do
		local w = island_items.WEAR[I .. id]
		T.check(w and w.per == "use" and w.life > 0 and w.broken, id .. " 會用壞")
		T.check(island_items.KG[I .. id] > 0 and island_items.USE[I .. id], id .. " 有重量與用法")
	end
	T.eq(island_items.WEAR[I .. "iron_sword"].left[1][1], I .. "scrap_iron", "鐵劍壞了留下廢鐵")
	T.check(#recipes(I .. "wooden_sword") == 1, "木劍有配方")
	-- 通則：弓講怎麼射、不講「拿來打」；劍照有刃有尖講
	island_guide.build()
	local bow = island_guide.lookup("竹弓")
	T.check(bow:find("拿來射", 1, true) and not bow:find("拿來打", 1, true), "通則的竹弓：" .. bow)
	T.check(island_guide.lookup("鐵劍"):find("有刃", 1, true), "通則的鐵劍講得出有刃")
	T.check(island_guide.lookup("皮甲"):find("穿上（put_on）才算數", 1, true), "通則的皮甲講得出怎麼穿")
end)

-- ------------------------------------------------------------------
-- 火藥與鳥槍（SPEC §3.5.1「火藥與鳥槍」；D66、D67、D68）
-- ------------------------------------------------------------------
case("火藥與鳥槍的資料：配方、槍在射的東西那張表、彈丸、淋雨與點不著、通則講槍不講箭", function()
	local I, N = "island_items:", "island_nodes:"
	local function recipes(product)
		local out = {}
		for _, r in ipairs(island_items.RECIPES) do
			if r.product == product then
				out[#out + 1] = r
			end
		end
		return out
	end
	-- 配方：材料是現成的物品 id，工具／場所照 SPEC
	local niter = recipes(I .. "niter")[1]
	T.check(niter and niter.ingredients[I .. "niter_earth"] == 4 and niter.tool_group == "on_fire"
		and niter.near_node == "group:fire", "熬硝：硝土×4、放得上火的鍋、火在旁邊")
	local powder = recipes(I .. "gunpowder")[1]
	T.check(powder and powder.ingredients[I .. "niter"] == 1 and powder.ingredients[I .. "sulfur"] == 1
		and powder.ingredients[I .. "charcoal"] == 1 and powder.tool_group == "mortar", "配火藥：三樣各一份、木臼")
	local cord = recipes(I .. "matchcord")[1]
	T.check(cord and cord.ingredients[I .. "thread"] == 1 and cord.ingredients[I .. "niter"] == 1, "做火繩")
	local stone = recipes(I .. "shot_stone")[1]
	T.check(stone and stone.ingredients[I .. "stone"] == 1 and stone.count == 5 and stone.tool_group == "hammer", "打石丸")
	local pack = recipes(N .. "powder_pack")[1]
	T.check(pack and pack.ingredients[I .. "gunpowder"] == 2 and pack.ingredients[I .. "bamboo_tube_empty"] == 1
		and pack.ingredients[I .. "matchcord"] == 1, "裝火藥包：空竹筒，不用木提桶")
	local barrel = recipes(N .. "powder_barrel")[1]
	T.check(barrel and barrel.ingredients[I .. "gunpowder"] == 4 and barrel.ingredients[I .. "clay_jar"] == 1
		and not barrel.ingredients[I .. "wooden_bucket"], "裝火藥桶：陶罐，不用木提桶")
	local cracker = recipes(N .. "firecracker")[1]
	T.check(cracker and cracker.ingredients[I .. "gunpowder"] == 1 and cracker.also
		and cracker.also[2] == "煙火", "做爆竹；煙火同一條")
	-- 槍和鐵丸走鍛爐；含鐵量 1.5 kg，攜帶重量 3 kg
	local guns = recipes(I .. "matchlock")
	T.check(#guns >= 1 and guns[1].ingredients[I .. "log"] == 1, "火繩槍用原木×1，不是木柄")
	T.eq(island_items.KG[I .. "matchlock"], 3, "火繩槍攜帶重量 3 kg")
	T.eq(island_items.KG[I .. "quartz_musket"], 3, "石英鳥槍攜帶重量 3 kg")
	local quartz = recipes(I .. "quartz_musket")
	T.check(#quartz >= 1 and quartz[1].ingredients[I .. "fire_steel"] == 1, "石英鳥槍多耗一支火鐮")
	local shot_iron = recipes(I .. "shot_iron")
	T.check(#shot_iron >= 1 and shot_iron[1].count == 5, "鐵丸一次五顆")
	-- RANGED 兩列：數字照 SPEC 表；彈丸是 shot 群組
	for _, id in ipairs({ "matchlock", "quartz_musket" }) do
		local r = island_items.RANGED[I .. id]
		T.check(r and r.gun and r.ammo == "shot" and r.energy_j == 130 and r.pierce == 2
			and r.spread_rad == 0.03 and r.range_m == 60 and r.draw_s == 20 and r.hear_m == 200
			and r.two_hands and r.break_hit == 0, id .. " 在射的東西那張表上")
		T.eq(island_items.WEAR[I .. id].life, 500, id .. " 放 500 發")
		local line = island_items.ranged_line(I .. id)
		T.check(line:find("attack", 1, true) and line:find("彈丸", 1, true) and not line:find("箭", 1, true),
			id .. " 的通則講彈丸、不講箭：" .. line)
	end
	T.check(island_items.is_ammo(I .. "shot_stone", "shot") and island_items.is_ammo(I .. "shot_iron", "shot"), "石丸、鐵丸是彈丸")
	T.check(not island_items.is_ammo(I .. "arrow_iron", "shot"), "箭不是彈丸")
	T.eq(island_items.STRIKE[I .. "shot_iron"].sharp, 0.85, "彈丸利度跟鐵鏃一樣")
	T.eq(island_items.KG[I .. "shot_iron"], 0.02, "彈丸一顆 0.02 kg")
	-- 射中走同一個受傷模型，是刺傷；槍比弓有力
	local gd, gk = island_body.strike_of(island_items.shot_props(I .. "matchlock", I .. "shot_iron"))
	T.check(gd > 0 and table.concat(gk, "+") == "stab", "槍射中是刺傷：" .. gd)
	local bow_d = island_body.strike_of(island_items.shot_props(I .. "bow", I .. "arrow_iron"))
	T.check(gd > bow_d, "槍比弓有力")
	-- shot_hit_p：槍的散布 0.03，同一距離比弓難一點；貼著放幾乎必中
	local G, B = island_items.RANGED[I .. "matchlock"], island_items.RANGED[I .. "bow"]
	T.check(island_items.shot_hit_p(G, 1, 60) > 0.99, "一公尺外放槍幾乎必中")
	T.check(island_items.shot_hit_p(G, 20, 60) < island_items.shot_hit_p(B, 20, 60), "槍的散布比弓大，二十公尺比較難中")
	T.check(island_items.shot_hit_p(G, 20, 1.5) < island_items.shot_hit_p(G, 20, 60), "槍打雞比打人難中")
	-- 淋雨與點不著：火繩槍淋雨不能放；石英乾天 0、淋雨 0.5
	T.eq(island_items.gun_misfire_p(G, false), 0, "火繩槍乾天不擲失敗")
	T.eq(island_items.gun_misfire_p(G, true), nil, "火繩槍淋雨不能放")
	local Q = island_items.RANGED[I .. "quartz_musket"]
	T.eq(island_items.gun_misfire_p(Q, false), 0, "石英鳥槍乾天點不著的機會是 0")
	T.eq(island_items.gun_misfire_p(Q, true), 0.5, "石英鳥槍淋雨沒遮蔽是 0.5")
	-- 點不著是第六個固定種子亂數，跟中不中（第四個）不是同一個：走真正的 rolls 路徑
	local roller = { id = 1, strikes = 0 }
	local _, _, _, r4, _, r6 = island_actors.fight_rolls(roller)
	T.eq(roller.strikes, 1, "擲一次算這輩子第幾下")
	T.check(r4 ~= r6 and r6 >= 0 and r6 < 1, "點不著和射中不中各擲一次")
	local _, _, _, r4b, _, r6b = island_actors.fight_rolls({ id = 1, strikes = 0 })
	T.eq(r4b, r4, "同一編號、同一下，射中不中一樣")
	T.eq(r6b, r6, "同一編號、同一下，點不著一樣")
	-- 炸：同一格加六個面鄰格；只給力道是鈍傷
	local cells = island_items.blast_cells({ x = 0, y = 1, z = 0 })
	T.eq(#cells, 7, "炸到七格")
	local bd, bk = island_body.strike_of(island_items.blast_props(80))
	T.check(bd > 0 and table.concat(bk, "+") == "blunt", "火藥包炸到是鈍傷：" .. bd)
	T.check(island_body.strike_of(island_items.blast_props(160)) > bd, "火藥桶比火藥包重")
	-- 通則：新東西查得到，槍講怎麼放
	island_guide.build()
	T.check(island_guide.lookup("火繩槍"):find("拿來放", 1, true), "通則的火繩槍：" .. island_guide.lookup("火繩槍"))
	T.check(island_guide.lookup("火繩槍"):find("打中", 1, true), "通則的火繩槍寫打中")
	T.check(not island_guide.lookup("火繩槍"):find("放中", 1, true), "通則的火繩槍不寫放中")
	T.check(island_guide.lookup("火繩槍"):find("淋著雨、頭上沒有遮蔽不能放", 1, true),
		"通則的火繩槍寫淋雨不能放：" .. island_guide.lookup("火繩槍"))
	T.check(island_guide.lookup("石英鳥槍"):find("淋著雨、頭上沒有遮蔽時有時點不著", 1, true),
		"通則的石英鳥槍寫淋雨有時點不著：" .. island_guide.lookup("石英鳥槍"))
	local powder_guide = island_guide.lookup("火藥")
	T.check(powder_guide and powder_guide:sub(1, #"【火藥】") == "【火藥】", "通則的火藥是這一條：" .. tostring(powder_guide))
	T.check(island_guide.lookup("火藥包"):find("擺在地上", 1, true), "通則的火藥包講得出先擺")
	T.check(island_guide.lookup("火藥包"):find("開局貨箱", 1, true), "通則的火藥包寫開局貨箱")
	T.check(island_guide.lookup("火藥桶"):find("力道比火藥包大", 1, true), "通則的火藥桶寫力道比火藥包大")
	T.check(island_guide.lookup("爆竹"):find("不傷人", 1, true), "通則的爆竹講得出不傷人")
	T.check(island_guide.lookup("爆竹"):find("留在地上", 1, true), "通則的爆竹寫腳下有東西就留在地上")
	-- 船上沒有槍、火藥、硝石、火繩（D19）：貨架與預設清單都沒有這些名字。
	-- 不能拿空的 people 去 validate：人數不合也會回錯，跟貨架上有沒有槍無關
	local on_shelf = {}
	for _, g in ipairs(island_opening.GOODS) do
		on_shelf[g.zh] = true
	end
	local plan = island_opening.default_plan("east")
	local in_cargo = {}
	for _, c in ipairs(plan.cargo) do
		in_cargo[c.item] = true
	end
	for _, zh in ipairs({ "火繩槍", "石英鳥槍", "鳥槍", "火藥", "硝石", "火繩", "石丸", "鐵丸", "彈丸" }) do
		T.check(not on_shelf[zh], "貨架上沒有" .. zh)
		T.check(not in_cargo[zh], "預設清單沒有" .. zh)
	end
	local p = island_opening.default_plan("east")
	p.cargo[1].item = "火繩槍"
	local ok, e = island_opening.validate(p)
	T.check(not ok and table.concat(e, "；"):find("貨架上沒有這樣東西", 1, true), "清單寫火繩槍不合")
end)

case("火繩槍淋雨：火繩還點著時，放槍那一步的檢查回報淋著雨，火繩點不著，沒放", function()
	local I = "island_items:"
	local GUN = island_items.RANGED[I .. "matchlock"]
	local st = { held = {
		{ name = I .. "matchlock", count = 1 },
		{ name = I .. "gunpowder", count = 1 },
		{ name = I .. "shot_iron", count = 1 },
		{ name = I .. "matchcord_lit", count = 1 },
	} }
	-- 純計算沒有可靠的地圖可問遮蔽；這一案只核對淋雨、頭上沒遮蔽、手上火繩還點著時的回報
	local prev_sheltered = island_weather.sheltered
	island_weather.sheltered = function()
		return false
	end
	island_weather.force = { rate = 5, temp = 20, wind = 0 }
	T.eq(island_actors.gun_lack(st, GUN, { x = 0, y = 10, z = 0 }, true),
		"淋著雨，火繩點不著，沒放", "火繩還點著時淋雨不能放")
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	T.eq(island_actors.gun_lack(st, GUN, { x = 0, y = 10, z = 0 }, true), nil, "乾天、火繩點著＝放得了")
	island_weather.force = nil
	island_weather.sheltered = prev_sheltered
end)

-- 實局裡 at 都被寫成地面那一格實心的地：擺構件怎麼寫那一句只有一份（island_items.place_at），每一條都要帶著
case("通則：能擺出來的東西（place）那一句只有一份、每一條都帶著「at 是它要佔的那一格，要是空的格子」；屋頂是「搭」；就地做的木櫃沒有這一句", function()
	T.eq(island_items.place_at(), "（place，at 寫擺在哪一格——它要佔的那一格，要是空的格子）", "擺")
	T.eq(island_items.place_at("搭"), "（place，at 寫搭在哪一格——它要佔的那一格，要是空的格子）", "搭（屋頂）")
	local n = 0
	for name, use in pairs(island_items.USE) do
		if use:find("（place，", 1, true) then
			n = n + 1
			T.check(use:find(island_items.place_at(), 1, true) or use:find(island_items.place_at("搭"), 1, true),
				name .. " 的通則講到 place，卻不是共用的那一句：" .. use)
		end
	end
	T.check(n >= 20, "講到 place 的通則有 " .. n .. " 條")
	for _, name in ipairs({ "island_nodes:bamboo_wall", "island_nodes:wooden_post", "island_nodes:door", "island_nodes:basket",
		"island_nodes:torch", "island_nodes:straw_mat", "island_items:dirt_pile", island_nodes.CARGO_CRATE }) do
		T.check(island_items.USE[name]:find(island_items.place_at(), 1, true), name .. " 帶著擺的那一句：" .. island_items.USE[name])
	end
	for _, name in ipairs({ "island_nodes:bamboo_roof", "island_nodes:thatch_roof", "island_nodes:tile_roof" }) do
		T.check(island_items.USE[name]:find(island_items.place_at("搭"), 1, true), name .. " 帶著搭的那一句：" .. island_items.USE[name])
	end
	local cabinet = island_items.USE["island_nodes:cabinet"]
	T.check(cabinet:find("^就地做成的大櫃子；") and not cabinet:find("place", 1, true), "木櫃是就地做的，沒有擺的那一句：" .. cabinet)
end)

-- 通則是全部載完才建的，建不起來整個伺服器開不了機（2027-01-01 整合時抓到：沒有成品的配方讓它拋錯）
case("通則建得起來：每一樣東西、每一條做法都講得成話（開爐、重打這類沒有成品的也是）", function()
	island_guide.build()
	T.check(#island_guide.entries() > 100, "通則的條數（" .. #island_guide.entries() .. "）")
	local text = island_guide.text()
	T.check(not text:find("nil", 1, true), "通則裡沒有印出 nil")
	for _, r in ipairs(island_items.RECIPES) do
		if not r.product then
			T.check(r.under and island_guide.lookup(r.zh) ~= "", r.zh .. " 沒有成品的做法掛在別的條目底下、查得到")
		end
	end
end)

-- 角色怎麼看到通則（SPEC 附錄 G「角色怎麼看到」，Ken 2027-01-01 裁示）：固定的那一份、每一份快照附的、查的
local function guide_items()
	local items, others = {}, {}
	for _, e in ipairs(island_guide.entries()) do
		table.insert(e.cat == "物品" and items or others, e)
	end
	return items, others
end

case("通則固定的那一份：物品只列名字、一樣不漏，其餘各類是全文；每次產生一字不差；給人看的那一份每一條都有全文", function()
	island_guide.build()
	local text, full = island_guide.text(), island_guide.full_text()
	local items, others = guide_items()
	T.check(#items > 100 and #others > 50, "物品 " .. #items .. " 條、其餘 " .. #others .. " 條")
	-- 名字那一行：「## 物品」那一節最後一個非空行
	local names, n_names = {}, 0
	local list = (text:match("## 物品\n\n[^\n]+\n\n([^\n]+)") or "") .. "｜"
	local at = 1
	while true do
		local a, b = list:find("｜", at, true)
		if not a then
			break
		end
		names[list:sub(at, a - 1)] = true
		n_names = n_names + 1
		at = b + 1
	end
	T.eq(n_names, #items, "清單上的名字數＝物品的條數（名字裡沒有分隔用的「｜」）")
	for _, e in ipairs(items) do
		local title = e.title or e.zh
		T.check(names[title], "物品的名字在清單裡：" .. title)
		T.check(not text:find("### " .. title .. "\n", 1, true), "固定的那一份沒有物品的條目：" .. title)
		T.check(not text:find(e.brief, 1, true), "固定的那一份沒有物品的內容：" .. title)
		T.check(full:find("### " .. title .. "\n\n- " .. e.brief, 1, true), "給人看的那一份有這一條：" .. title)
	end
	for _, e in ipairs(others) do
		local sec = "### " .. (e.title or e.zh) .. "\n\n- " .. e.brief
		T.check(text:find(sec, 1, true) and full:find(sec, 1, true), "物品以外的條目是全文：" .. e.zh)
		for _, m in ipairs(e.more) do
			T.check(text:find("- " .. m, 1, true), e.zh .. " 的每一句都在")
		end
	end
	T.check(#text < #full / 2, ("固定的那一份（%d 位元組）比全部的全文（%d）短得多"):format(#text, #full))
	T.eq(island_guide.text(), text, "固定的那一份每次產生都一樣（提示詞不變才吃得到快取）")
	-- 物品那一節開頭講的數字是設定的那幾個；只講條目在哪裡看得到，不講該不該查
	local C = island_guide.CFG
	local intro = text:match("## 物品\n\n([^\n]+)")
	T.check(intro:find("一次最多 " .. C.entry_max .. " 條", 1, true) and intro:find("接下來 " .. C.resend_turns .. " 次輸入不再附", 1, true)
		and intro:find("留最近查的 " .. C.consult_keep .. " 條", 1, true) and intro:find("（consult，", 1, true), intro)
	for _, word in ipairs({ "應該", "最好", "記得要", "建議", "先查" }) do
		T.check(not intro:find(word, 1, true), "不暗示行為：" .. word)
	end
	local md = island_guide.export_md()
	T.check(md:sub(1, 8) == "# 通則" and md:sub(-#full) == full, "GUIDE.md＝給人看的說明＋每一條的全文")
	T.check(not text:find("selftest", 1, true) and not text:find("自動產生", 1, true), "固定的那一份沒有給開發者看的話")
end)

case("快照的通則欄：身上的、眼前的物品附整條，材料都在場的做法做出來的成品也附（只一層）；身上的先、近的先；一次最多幾條、附過的隔一陣子才再附；物品以外的只附一句", function()
	island_guide.build()
	local C = island_guide.CFG
	local POLE, ROPE, WALL = "island_items:bamboo_pole", "island_items:rope", "island_nodes:bamboo_wall"
	local function line_of(key)
		local e = island_guide.entry(key)
		return e.zh .. "：" .. island_guide.full(e):gsub("^【.-】", "")
	end
	local function has(lines, want)
		for i, l in ipairs(lines or {}) do
			if l == want then
				return i
			end
		end
	end
	T.eq(island_guide.turn({}), nil, "什麼都沒有就沒有這一欄")
	-- 身上有竹竿：附竹竿的整條；竹牆片要竹竿和繩子，繩子不在場就不附
	local lines, keys = island_guide.turn({ POLE }, { held = { [POLE] = true } })
	T.eq(has(lines, line_of(POLE)), 1, "竹竿的整條排第一")
	T.check(line_of(POLE):find("可以拿來做", 1, true), "整條不只第一句：" .. line_of(POLE))
	T.check(not has(lines, line_of(WALL)), "材料沒到齊的做法不附（竹牆片還要繩子）")
	-- 每一條只要竹竿就做得出來的做法，成品都排進去了（超過上限的算在「還有幾條」裡）
	local solo = {}
	for _, r in ipairs(island_items.RECIPES) do
		local only = next(r.ingredients) ~= nil -- 沒有材料的做法（開爐）不算
		for name in pairs(r.ingredients) do
			only = only and name == POLE
		end
		if only then
			solo[r.product or r.under] = true
		end
	end
	local n_solo = 0
	for key in pairs(solo) do
		n_solo = n_solo + 1
		T.check(has(lines, line_of(key)) or n_solo + 1 > C.entry_max, "只要竹竿就做得出來的有附：" .. island_guide.entry(key).zh)
	end
	T.check(n_solo > 0, "竹竿自己就做得出東西")
	-- 繩子也在眼前（地上，3 公尺外）：竹牆片的整條附上了，裡面有做法
	lines, keys = island_guide.turn({ ROPE, POLE }, { held = { [POLE] = true }, dist = { [ROPE] = 3, [POLE] = 0 } })
	T.check(has(lines, line_of(POLE)) < has(lines, line_of(ROPE)), "身上的排在眼前的前面（不照看到的先後）")
	T.check(has(lines, line_of(WALL)) and line_of(WALL):find("竹竿×4、繩子×1", 1, true), "竹牆片的做法附上了")
	T.check(has(lines, line_of(ROPE)) < has(lines, line_of(WALL)), "成品排在身上的、眼前的後面")
	-- 只往外一層：要用竹牆片當材料的東西不附（竹牆片不在場）
	for _, r in ipairs(island_items.RECIPES) do
		if r.ingredients[WALL] then
			T.check(not has(lines, line_of(r.product or r.under)), "成品的成品不附：" .. r.zh)
		end
	end
	-- 近的先
	local AXE, KNIFE = "island_items:axe", "island_items:knife"
	lines = island_guide.turn({ AXE, KNIFE }, { dist = { [AXE] = 9, [KNIFE] = 2 } })
	T.check(has(lines, line_of(KNIFE)) < has(lines, line_of(AXE)), "眼前的東西近的先")
	-- 物品以外的（流水、梅花鹿）：全文在提示詞裡，這裡只附一句，而且不佔物品的名額
	lines = island_guide.turn({ "stream", "animal:deer", POLE })
	T.check(has(lines, island_guide.brief("stream")) and has(lines, island_guide.brief("animal:deer")), "物品以外的附一句")
	T.check(has(lines, line_of(POLE)) < has(lines, island_guide.brief("stream")), "物品的整條在前")
	-- 一次最多 entry_max 條，沒附上的講還有幾條；附過的記下來，下一份接著附還沒附過的
	local many = {}
	local items = guide_items()
	for i = 1, C.entry_max + 7 do
		many[i] = items[i].key
	end
	local first, sent_keys = island_guide.turn(many, { turn = 1 })
	T.eq(#sent_keys, C.entry_max, "一次最多附幾條")
	local tail = first[#first]
	T.check(tail:find("^還有 %d+ 條這一次沒附上$"), "沒附上的講還有幾條：" .. tail)
	local sent = {}
	for _, k in ipairs(sent_keys) do
		sent[k] = 1
	end
	local second, second_keys = island_guide.turn(many, { turn = 2, sent = sent })
	for _, k in ipairs(second_keys) do
		T.check(not sent[k], "附過的下一份不再附：" .. k)
	end
	T.check(has(second, line_of(many[C.entry_max + 1])), "下一份接著附上一次沒附上的")
	-- 隔了 resend_turns 份之後再附
	local again = island_guide.turn({ POLE }, { turn = 1 + C.resend_turns, sent = { [POLE] = 1 } })
	T.check(not has(again, line_of(POLE)), "還在期限內不附")
	again = island_guide.turn({ POLE }, { turn = 2 + C.resend_turns, sent = { [POLE] = 1 } })
	T.check(has(again, line_of(POLE)), "過了期限再附")
	-- 裝著水的鍋：條目不在名字清單裡，拿在手上時照樣附它自己那一條
	lines = island_guide.turn({ "island_items:iron_pot_water_2" }, { held = { ["island_items:iron_pot_water_2"] = true } })
	T.check(lines[1]:find("裡面有 2 公升淡水", 1, true), "手上的鍋講裡面有幾公升：" .. lines[1])
end)

case("查通則的一條：名字對上一條就給全文；沒有這個名字、對到好幾條都照實回報，不挑", function()
	island_guide.build()
	local e = island_guide.entry("island_items:bamboo_pole")
	local full, report = island_guide.consult("竹竿")
	T.eq(full, island_guide.full(e), "查到的是竹竿那一條的全文")
	T.eq(report, "查了通則的「竹竿」", "回報查了哪一條")
	-- 別的叫法對上唯一一條：回報講的是條目的名字
	local rice = island_guide.entry("island_items:rice")
	full, report = island_guide.consult("米")
	T.eq(full, island_guide.full(rice), "「米」查到米那一條")
	T.eq(report, "查了通則的「" .. rice.zh .. "」", "回報寫條目的名字")
	-- 物品以外的也查得到；名字中間有空白不影響
	T.check((island_guide.consult(" 梅花鹿 ")):find("【梅花鹿】", 1, true), "查得到梅花鹿")
	-- 沒有這個名字
	full, report = island_guide.consult("飛機")
	T.eq(full, nil, "沒有的東西查不到")
	T.eq(report, "通則裡沒有「飛機」這一條", "查不到照實講")
	-- 沒有這個名字，但有些條目的名字裡有這幾個字：列出來，不挑一條給他
	full, report = island_guide.consult("鹿")
	T.eq(full, nil, "「鹿」不是哪一條的名字")
	T.check(report:find("^通則裡沒有「鹿」這一條，名字裡有「鹿」的是：") and report:find("梅花鹿", 1, true), report)
	-- 一個名字對到好幾條（燒開水：鐵鍋、陶鍋各有做法）：講對到哪幾條，不挑
	full, report = island_guide.consult("燒開水")
	T.eq(full, nil, "對到好幾條不給全文")
	T.check(report:find("^通則裡叫「燒開水」的有 %d+ 條：") and report:find("鐵鍋", 1, true) and report:find("陶鍋", 1, true)
		and report:find("沒寫是哪一條，什麼也沒查", 1, true), report)
	full, report = island_guide.consult("")
	T.eq(full, nil, "沒寫對象")
	T.eq(report, "沒寫要查通則的哪一條，什麼也沒查", "沒寫對象的回報")
	-- 名字清單上的每一個名字都查得到它自己那一條（清單是拿來查的）
	for _, it in ipairs((guide_items())) do
		local title = it.title or it.zh
		local got = island_guide.consult(title)
		T.eq(got, island_guide.full(it), "清單上的名字查得到：" .. title)
	end
	-- 回報只講事實
	for _, word in ipairs({ "應該", "最好", "建議", "可以試" }) do
		T.check(not report:find(word, 1, true), "不暗示行為")
	end
end)

-- 自動測試的寫法本身（SPEC §12 世界規則自動測試）：案例裡放動物一律經 T.animal（放出來當場站住，不看閒晃的運氣）。
-- 一處一處記得補站住遲早會漏：2027-01-02 people 組的豬、之前牛車、竹籬圈、時鐘、打獵、視覺好幾組都是同一個原因偶發失敗。
-- 真的要繞過的（要測的就是讀檔放回來）在那一行寫明「不經 T.animal：」和理由
case("自動測試的案例放動物都經 T.animal：直接呼叫 spawn_at／restore／add_entity 放動物的，要在那一行寫明理由", function()
	local MP = core.get_modpath("island_selftest")
	-- 拆開寫：這一行自己也在掃的範圍裡
	local direct = { "island_animals" .. ".spawn_at(", "island_animals" .. ".restore(" }
	local scanned, bad = 0, {}
	for _, group in ipairs(dofile(MP .. "/groups.lua")) do
		local f = "cases_" .. group .. ".lua"
		local fh = assert(io.open(MP .. "/" .. f, "r"))
		local n = 0
		for line in fh:lines() do
			n = n + 1
			local hit = line:find("add_entity%(.-\"island_animals" .. ":") ~= nil
			for _, d in ipairs(direct) do
				hit = hit or line:find(d, 1, true) ~= nil
			end
			if hit and not line:find("不經 T.animal：", 1, true) then
				bad[#bad + 1] = f .. ":" .. n
			end
		end
		fh:close()
		scanned = scanned + 1
	end
	T.check(scanned >= 20, "掃過每一組的案例檔（" .. scanned .. " 個）")
	T.check(#bad == 0, "直接放動物、沒寫理由：" .. table.concat(bad, "、"))
end)

-- ------------------------------------------------------------------
-- 編號（SPEC §4.3「對象怎麼寫」「回報句型」，D70）：欄位怎麼解、寫得不對的每一種回報（R1–R13）。
-- 這裡只驗字串規則（island_refs.query 對一份手寫的登記表）；號怎麼發、東西還在不在是引擎案例（cases_refs.lua）
-- ------------------------------------------------------------------
local function refs_st()
	local R = island_refs
	local st = { id = 7, name = "甲某", last_pos = { x = 0, y = 5, z = 0 }, act = { kind = "idle" },
		held = { { name = "island_items:rice", count = 3 }, { name = "island_items:flint", count = 1 },
			{ name = "island_items:branches", count = 2 } } }
	local reg = R.begin()
	R.add(reg, { no = 1, kind = "self", zh = "自己", id = 7, pos = { x = 0, y = 5, z = 0 } })
	R.add(reg, { no = 10, kind = "water", zh = "流水", pos = { x = 0, y = 5, z = -14 } })
	R.add(reg, { no = 11, kind = "bush", zh = "月桃", pos = { x = -12, y = 5, z = 0 } })
	R.add(reg, { no = 12, kind = "water", zh = "流水", pos = { x = 1, y = 5, z = 1 } })
	R.add(reg, { no = 13, kind = "part", zh = "竹牆", pos = { x = 1, y = 9, z = 0 } })
	R.add(reg, { no = 20, kind = "held", zh = "米（一斤裝）", name = "island_items:rice", owner = 7 })
	R.add(reg, { no = 21, kind = "held", zh = "火石", name = "island_items:flint", owner = 7 })
	R.add(reg, { no = 22, kind = "held", zh = "枝柴", name = "island_items:branches", owner = 7 })
	st.refs = reg
	return st, R
end

case("編號：欄位的字怎麼解——編號（全形括號也認）、座標、數量、做法編號", function()
	local R = island_refs
	local nos, rest = R.parse_nos("[12]、［7］ 兩個")
	T.eq(#nos, 2, "兩個編號")
	T.eq(nos[1] * 100 + nos[2], 1207, "照寫的順序")
	T.eq(rest, "兩個", "編號以外的字留著")
	T.eq(#R.parse_nos("溪水"), 0, "沒有編號")
	local p = R.parse_at("(-4, 6, 446)")
	T.check(p and p.x == -4 and p.y == 6 and p.z == 446, "三個整數的座標")
	p = R.parse_at("（3，6，9）")
	T.check(p and p.x == 3 and p.z == 9, "全形的括號與逗號")
	T.eq(R.parse_at("北邊"), nil, "方位詞不是座標")
	T.eq(R.parse_at("(3, 9)"), nil, "兩個數不是落點")
	p = R.parse_at("(3, 9)", true)
	T.check(p and p.x == 3 and p.z == 9 and p.y == nil, "走路可以只寫兩個數（東西, 南北）")
	T.eq(R.parse_count("3"), 3, "數字")
	T.eq(R.parse_count("3 個"), 3, "數字後面有量詞")
	T.eq(R.parse_count("全部"), "all", "全部")
	T.eq(select(2, R.parse_count("")), "empty", "沒寫")
	T.eq(select(2, R.parse_count("很多")), "bad", "不是數字")
	T.eq(select(2, R.parse_count("0")), "bad", "零個不是數量")
	T.eq(R.parse_method("做#23"), 23, "做法編號")
	T.eq(R.parse_method("做＃23"), 23, "全形井號")
	T.eq(R.parse_method("繩子"), nil, "名字不是做法編號")
	T.eq(R.xyz({ x = -3.4, y = 6.5, z = 442.6 }), "(-3, 7, 443)", "座標印整數（四捨五入到那一格）")
end)

case("編號：做法編號——每一條做法一個號、不重複、查得回來；沒有的號照實回報（R13）", function()
	local R = island_refs
	local seen, n = {}, 0
	for _, r in ipairs(island_items.RECIPES) do
		local tag = R.recipe_tag(r)
		T.check(tag and tag:match("^做#%d+$"), "配方有做法編號：" .. tostring(r.id))
		T.check(not seen[tag], "做法編號不重複：" .. tostring(tag))
		seen[tag] = true
		local m = R.method_of(R.parse_method(tag))
		T.check(m and m.recipe == r and m.kind == "recipe", "編號查得回那一條配方：" .. tostring(r.id))
		n = n + 1
	end
	T.check(n > 100, "配方都核對過（" .. n .. " 條）")
	local m = R.method_of(R.method_no("dig:well"))
	T.check(m and m.kind == "dig" and m.what == "well", "配方以外的做法（挖井）也有號")
	local st = refs_st()
	local q = R.query(st, { action = "craft", target = "做#99999" }, "craft")
	T.eq(q:method(), nil, "沒有這個號")
	T.eq(q.err, "通則裡沒有「做#99999」這個做法，什麼也沒做", "R13")
	q = R.query(st, { action = "craft", target = "繩子" }, "craft")
	T.eq(q:method(), nil, "寫名字")
	T.eq(q.err, "對象寫的是「繩子」，沒有做法編號，什麼也沒做", "R2（做法）")
	q = R.query(st, { action = "craft", target = "" }, "craft")
	T.eq(q:method(), nil, "沒寫")
	T.eq(q.err, "沒寫要做哪一條做法，什麼也沒做", "R1（做法）")
end)

case("編號：寫得不對的每一種回報（R1–R13）——只講他寫了什麼、缺什麼、那樣東西在哪，什麼都不做", function()
	local st, R = refs_st()
	local function q_of(action, intent)
		return R.query(st, intent, action)
	end
	-- R1 對象欄空的
	local q = q_of("drink", { target = "" })
	T.eq(q:target(), nil, "R1")
	T.eq(q.err, "沒寫要喝哪一樣，沒喝", "R1")
	T.eq(q:target({ optional = true }), nil, "可省的欄位沒寫")
	T.eq(q.err, nil, "可省的欄位沒寫不算錯")
	-- R2 寫了字、沒有編號
	q = q_of("drink", { target = "溪水" })
	T.eq(q:target(), nil, "R2")
	T.eq(q.err, "對象寫的是「溪水」，沒有編號，沒喝", "R2")
	-- R3 編號不在這一次輸入裡
	q = q_of("pick_up", { target = "[88]" })
	T.eq(q:target(), nil, "R3")
	T.eq(q.err, "這一次的輸入裡沒有 [88]，沒拿", "R3")
	-- R4 東西已經不在（身上那一行用完了）
	st.held[3] = nil
	q = q_of("add_fuel", { with = "[22]" })
	T.eq(q:with_all(), nil, "R4")
	T.eq(q.err, "[22] 枝柴已經不在那裡了，沒添柴", "R4（身上的東西沒有座標）")
	st.held[3] = { name = "island_items:branches", count = 2 }
	-- R5 不在手邊：方位、整數公尺、座標
	q = q_of("drink", { target = "[10]" })
	local water = q:target()
	T.check(water and water.no == 10, "解得出來")
	T.eq(q:reach(water), false, "14 公尺外搆不到")
	T.eq(q.err, "[10] 流水在北 14 公尺外 (0, 5, -14)，伸手搆不到，沒喝", "R5")
	q = q_of("drink", { target = "[12]" })
	T.eq(q:reach(q:target()), true, "1.4 公尺：搆得到")
	T.eq(q.err, nil, "搆得到沒有回報")
	-- 說話：聽得到的距離不一樣
	q = q_of("speak", { to = "[11]" })
	T.eq(q:reach(q:to(), nil, "不在聽得到的地方"), true, "12 公尺在聽得到的 15 公尺內")
	-- R5' 高低差
	q = q_of("pick_up", { target = "[13]" })
	T.eq(q:reach(q:target()), false, "頭頂 4 公尺")
	T.eq(q.err, "[13] 竹牆在上面，太高了，搆不到，沒拿", "R5'")
	-- R6 不是這個動作作用的東西
	q = q_of("drink", { target = "[11]" })
	q:wrong(q:target())
	T.eq(st.wake, "[11] 月桃在西 12 公尺外 (-12, 5, 0)，可是它不是水或裝著水的容器，沒喝", "R6")
	T.eq(st.act.kind, "idle", "什麼都不做")
	q = q_of("eat", { target = "[21]" })
	q:wrong(q:target())
	T.eq(st.wake, "[21] 火石在身上，可是它不是能直接吃的東西，沒吃", "R6（身上的）")
	-- R7 要在身上的
	q = q_of("give", { target = "[10]" })
	T.eq(q:on_me(q:target()), false, "流水不在身上")
	T.eq(q.err, "[10] 流水在北 14 公尺外 (0, 5, -14)，不在身上，東西沒給出去", "R7")
	T.eq(q:on_me(R.query(st, { target = "[20]" }, "give"):target()), true, "米在身上")
	-- R8 缺第二個對象
	q = q_of("give", { target = "[20]", to = "" })
	T.eq(q:to(), nil, "R8")
	T.eq(q.err, "沒寫要給誰，東西沒給出去", "R8")
	-- R9 with 少了一種要用的東西：列出身上那一類的（事實，不替他挑）
	local roles = {
		{ id = "lighter", zh = "取火的東西", is = function(t) return t.name == "island_items:flint" end },
		{ id = "fuel", zh = "柴", is = function(t) return t.name == "island_items:branches" end },
	}
	q = q_of("start_fire", { with = "[21]" })
	T.eq(q:with(roles), nil, "R9")
	T.eq(q.err, "with 沒寫柴；身上的柴有 [22] 枝柴，沒生火", "R9")
	q = q_of("start_fire", { with = "[21] [22]" })
	local got = q:with(roles)
	T.check(got and got.lighter.no == 21 and got.fuel.no == 22, "每個編號分到它的角色")
	q = q_of("start_fire", { with = "[21] [22] [20]" })
	T.eq(q:with(roles), nil, "多寫了用不上的")
	T.eq(q.err, "with 寫的 [20] 米（一斤裝）不是這個動作用得上的東西，沒生火", "用不上的東西照實講")
	q = q_of("start_fire", { with = "" })
	T.eq(q:with(roles), nil, "with 空的")
	T.eq(q.err, "with 沒寫取火的東西；身上的取火的東西有 [21] 火石，沒生火", "R9（整欄沒寫：講第一種缺的）")
	-- R10 數量
	local rice = R.query(st, { target = "[20]" }, "give"):target()
	q = q_of("give", { target = "[20]" })
	T.eq(q:count(rice), nil, "沒寫幾個")
	T.eq(q.err, "[20] 米（一斤裝）有 3 個，沒寫幾個，東西沒給出去", "R10")
	q = q_of("give", { target = "[20]", count = "很多" })
	T.eq(q:count(rice), nil, "不是數字")
	T.eq(q.err, "count 寫的是「很多」，不是數字，東西沒給出去", "R10（不是數字）")
	q = q_of("give", { target = "[20]", count = "5" })
	T.eq(q:count(rice), nil, "比有的多")
	T.eq(q.err, "[20] 米（一斤裝）只有 3 個，count 寫的是 5，東西沒給出去", "R10（不夠）")
	T.eq(q_of("give", { count = "2" }):count(rice), 2, "寫了數字")
	T.eq(q_of("give", { count = "全部" }):count(rice), 3, "全部＝那一行有幾個")
	-- R11 at 寫的不是座標
	q = q_of("place", { at = "北邊" })
	T.eq(q:at(), nil, "R11")
	T.eq(q.err, "at 寫的是「北邊」，不是位置，沒擺", "R11")
	q = q_of("place", { at = "" })
	T.eq(q:at(), nil, "at 沒寫")
	T.eq(q.err, "沒寫擺在哪一格，沒擺", "R1（at）")
	-- R12 落點不在手邊、落點不是空的
	q = q_of("place", { at = "(7, 5, 0)" })
	local p = q:at()
	T.check(p and p.x == 7, "座標解得出來")
	T.eq(q:reach_at(p), false, "7 公尺外")
	T.eq(q.err, "(7, 5, 0) 離這裡 7 公尺，伸手搆不到，沒擺", "R12")
	q = q_of("start_fire", { at = "(1, 5, 0)" })
	T.eq(q:reach_at(q:at()), true, "1 公尺：搆得到")
	-- R12a–c：落點不是空的、沒有支撐、上面不夠高——把事實講全（那一格是什麼、它正上方／底下是什麼）
	local cell, up, down = { x = 1, y = 5, z = 0 }, { x = 1, y = 6, z = 0 }, { x = 1, y = 4, z = 0 }
	local need = R.ACTIONS.start_fire.empty_zh
	T.eq(R.say.at_not_empty(cell, "有一叢月桃", need, nil, "沒生火"),
		"(1, 5, 0) 那一格有一叢月桃，火要生在空的格子裡，沒生火", "R12a（不是實心的：只講那一格）")
	T.eq(R.say.at_not_empty(cell, "是實心的草地", need, { pos = up, state = "是空的" }, "沒生火"),
		"(1, 5, 0) 那一格是實心的草地，火要生在空的格子裡，它正上方 (1, 6, 0) 是空的，沒生火", "R12a（實心的：連正上方一起講）")
	T.eq(R.say.at_not_empty(cell, "是實心的草地", R.ACTIONS.place.empty_zh, { pos = up, state = "是實心的竹牆" }, "沒擺"),
		"(1, 5, 0) 那一格是實心的草地，要擺在空的格子裡，它正上方 (1, 6, 0) 是實心的竹牆，沒擺", "R12a（正上方也不是空的）")
	T.eq(R.say.at_unsupported(cell, { pos = down, state = "是空的" }, true, { pos = { x = 1, y = 3, z = 0 }, zh = "沙" }, "沒生火"),
		"(1, 5, 0) 那一格底下 (1, 4, 0) 是空的，前後左右也沒有搭起來的構件，沒有支撐，擺不住，往下第一個實心的是 (1, 3, 0) 的沙，沒生火",
		"R12b（往下第一個實心的搆得到）")
	T.eq(R.say.at_unsupported(cell, { pos = down, state = "有海水" }, false, nil, "沒放下"),
		"(1, 5, 0) 那一格底下 (1, 4, 0) 有海水，沒有支撐，擺不住，沒放下", "R12b（晾坯只看底下；往下第一個實心的搆不到＝不講）")
	T.eq(R.say.at_no_headroom(cell, { pos = up, state = "是實心的竹頂" }, "沒擺"),
		"(1, 5, 0) 那一格是空的，它正上方 (1, 6, 0) 是實心的竹頂，上面的空間不夠，立不起來，沒擺", "R12c")
	for _, act in ipairs({ "start_fire", "place", "craft", "put_down" }) do
		T.check(R.ACTIONS[act].empty_zh, act .. " 用 at 指一格來放東西：要有「要的是空的格子」那一句")
	end
	-- 一個欄位只能有一樣
	q = q_of("drink", { target = "[10] [12]" })
	T.eq(q:target(), nil, "寫了兩個")
	T.eq(q.err, "對象寫了 2 個編號（[10]、[12]），沒寫清楚是哪一個，沒喝", "一欄兩個編號")
	-- 換掉句尾的「沒做成」
	q = q_of("add_fuel", { target = "[88]" }):undone("柴沒添進去")
	q:target()
	T.eq(q.err, "這一次的輸入裡沒有 [88]，柴沒添進去", "undone 換句尾")
	-- 回報句不暗示行為：上面每一句都只有事實（這裡擋住以後有人往句型裡加建議）
	for _, text in ipairs({ R.say.empty("要喝哪一樣", "沒喝"), R.say.no_ref("target", "溪水", "沒喝"), R.say.absent(3, "沒喝"),
		R.say.gone(water, "沒喝"), R.say.far(water, st.last_pos, water.pos, "沒喝"), R.say.high(water, true, "沒喝"),
		R.say.wrong(water, "在身上", "柴", "沒喝"), R.say.not_on_me(water, "在貨箱裡", "沒喝"),
		R.say.role_missing("柴", { water }, "沒喝"), R.say.no_count(water, 3, "沒喝"), R.say.bad_count("多", "沒喝"),
		R.say.short(water, 1, 2, "沒喝"), R.say.bad_at("北", "沒喝"), R.say.at_far(water.pos, st.last_pos, "沒喝"),
		R.say.at_taken(water.pos, "一棵樹", "沒喝"), R.say.no_method("做#1", "沒喝"), R.say.no_method_ref("target", "繩", "沒喝"),
		R.say.many("target", { 1, 2 }, "沒喝"), R.say.role_unused(water, "沒喝") }) do
		for _, word in ipairs({ "應該", "最好", "建議", "可以", "要先", "試試", "請" }) do
			T.check(not text:find(word, 1, true), "回報句不暗示行為：" .. text)
		end
		T.check(text:find("，沒喝$"), "每一句最後講沒做成：" .. text)
	end
	-- 給人看的翻譯：編號後面補上叫法（不進模型）
	T.eq(R.describe(st, "[20] 給 [1]"), "[20] 米（一斤裝） 給 [1] 自己", "面板上把編號翻成名字")
end)

-- ------------------------------------------------------------------
-- 切中文（island_refs.before／strip）：Lua 的字元集 [...] 一個 byte 一個 byte 比，中文一個字是好幾個 byte，
-- 全形字放進字元集去切會把別的字切成半個（2027-01-02：「田裡的稻」的叫法被切壞、刻字結尾的「一」少一個 byte）
-- ------------------------------------------------------------------
case("切中文：照整個字比——切在全形標點前面、去掉頭尾的引號，不會把別的字切成半個", function()
	local R = island_refs
	local text = "田裡的稻：剛種下（還沒發芽）"
	T.eq(R.before(text, { "：", "（" }), "田裡的稻", "切在「：」前面，整個叫法留著")
	T.eq(R.before("田裡的稻（剛種下）", { "：", "（" }), "田裡的稻", "先出現的是「（」")
	T.eq(R.before("田裡的稻", { "：", "（" }), "田裡的稻", "一個都沒有＝整串")
	-- 舊寫法（字元集）在同一串上切壞了：「的」的第二個 byte 跟「：」的第三個 byte 一樣（拆開寫：這一行也在下面掃描的範圍裡）
	local old = text:match("^[^" .. "：（]+")
	T.check(old ~= "田裡的稻", "舊寫法會切壞（重現 bug）：" .. #old .. " 個 byte")
	local QUOTES = { "「", "」", "『", "』", "\"" }
	T.eq(R.strip("「一」", QUOTES), "一", "去掉引號，「一」整個字留著")
	T.eq(R.strip("  『「一」』 ", QUOTES), "一", "好幾層引號、頭尾空白")
	T.eq(R.strip("\"平安\"", QUOTES), "平安", "半形引號")
	T.eq(R.strip("一", QUOTES), "一", "沒有引號照原樣")
	local old2 = ("「一」"):gsub("^[" .. "「『\"]+", ""):gsub("[" .. "」』\"]+$", "")
	T.check(old2 ~= "一", "舊寫法會把「一」最後一個 byte 削掉（重現 bug）：" .. #old2 .. " 個 byte")
end)

case("切中文：mod 裡的 pattern 不把全形字放進字元集 [...]（放了就是一個 byte 一個 byte 比，會切壞中文）", function()
	-- 掃每個 mod 的 .lua：字串裡的字元集含非 ASCII 的 byte，而且後面接 + * - ?，或那一行是 gsub／match／find／gmatch 的 pattern。
	-- 明寫 byte 範圍的 UTF-8 寫法（[\1-\127\194-\244][\128-\191]*）原始碼裡是跳脫字，不含非 ASCII，不算
	local root = core.get_modpath("island_core"):match("^(.*)/[^/]+$")
	local files = {}
	local function walk(dir)
		for _, f in ipairs(core.get_dir_list(dir, false) or {}) do
			if f:match("%.lua$") then
				files[#files + 1] = dir .. "/" .. f
			end
		end
		for _, d in ipairs(core.get_dir_list(dir, true) or {}) do
			walk(dir .. "/" .. d)
		end
	end
	local top = core.get_dir_list(root, true)
	if type(top) == "table" then
		walk(root) -- 引擎裡
	else
		-- 假 core 沒有 get_dir_list：純計算測試直接問檔案系統
		local p = assert(io.popen("find '" .. root .. "' -name '*.lua'"), "列不出 mod 的檔案")
		for line in p:lines() do
			files[#files + 1] = line
		end
		p:close()
	end
	-- 一行程式碼（註解之前）裡的每一個字串常值
	local function strings_of(line)
		local out, i, n = {}, 1, #line
		while i <= n do
			local c = line:sub(i, i)
			if c == "-" and line:sub(i + 1, i + 1) == "-" then
				break
			elseif c == "\"" or c == "'" then
				local j, buf = i + 1, {}
				while j <= n and line:sub(j, j) ~= c do
					if line:sub(j, j) == "\\" then
						buf[#buf + 1] = line:sub(j, j + 1)
						j = j + 2
					else
						buf[#buf + 1] = line:sub(j, j)
						j = j + 1
					end
				end
				out[#out + 1] = table.concat(buf)
				i = j + 1
			else
				i = i + 1
			end
		end
		return out
	end
	-- 字串裡的字元集：回傳 { body＝[ ] 裡面的字, after＝緊接在後面的那個字 }
	local function classes_of(s)
		local out, i = {}, 1
		while true do
			local a = s:find("[", i, true)
			if not a then
				break
			end
			if a > 1 and s:sub(a - 1, a - 1) == "%" then
				i = a + 1
			else
				local j = a + 1
				if s:sub(j, j) == "^" then
					j = j + 1
				end
				j = j + 1 -- 字元集的第一個字可以是 ]
				while j <= #s and s:sub(j, j) ~= "]" do
					j = j + (s:sub(j, j) == "%" and 2 or 1)
				end
				if j > #s then
					break
				end
				out[#out + 1] = { body = s:sub(a + 1, j - 1), after = s:sub(j + 1, j + 1) }
				i = j + 1
			end
		end
		return out
	end
	local bad, scanned = {}, 0
	for _, f in ipairs(files) do
		local fh = assert(io.open(f, "r"))
		local n = 0
		for line in fh:lines() do
			n = n + 1
			local is_pattern = line:find(":g?sub%(") or line:find(":g?match%(") or line:find(":find%(")
				or line:find("string%.g?sub%(") or line:find("string%.g?match%(") or line:find("string%.find%(")
			for _, s in ipairs(strings_of(line)) do
				for _, cl in ipairs(classes_of(s)) do
					if cl.body:find("[\128-\255]") and (cl.after:find("^[%+%*%-%?]") or is_pattern) then
						bad[#bad + 1] = f:match("[^/]+/[^/]+$") .. ":" .. n .. " [" .. cl.body .. "]"
					end
				end
			end
		end
		fh:close()
		scanned = scanned + 1
	end
	T.check(scanned >= 50, "掃過每個 mod 的 .lua（" .. scanned .. " 個）")
	T.check(#bad == 0, "字元集裡放了全形字（改用 island_refs.before／strip）：" .. table.concat(bad, "、"))
end)

case("折行：每行不超過指定寬度、優先斷在停頓、標點不放行首、一個字都不少", function()
	T.check(math.abs(island_text.width("不渴（1/10）") - (2 + 1 + 4 * 0.6 + 1)) < 1e-9, "全形字算 1、英數算 0.6")
	local s = "不渴（1/10）、不太餓（2/10）、不累（3/10）、全身濕透、冷得手腳僵硬、牙齒打顫（7/10）"
	for _, max in ipairs({ 6, 10, 17.5, 40 }) do
		local lines = island_text.wrap(s, max)
		for _, l in ipairs(lines) do
			T.check(island_text.width(l) <= max + 1e-9, ("寬度 %s：「%s」超過了"):format(max, l))
			T.check(not l:find("^、"), "頓號不放行首：" .. l)
		end
		T.eq(table.concat(lines), s, "寬度 " .. max .. "：字一個不少")
	end
	T.eq(table.concat(island_text.wrap(s, 17.5), "|"),
		"不渴（1/10）、不太餓（2/10）、|不累（3/10）、全身濕透、|冷得手腳僵硬、牙齒打顫（7/10）", "斷在頓號後面")
	T.eq(#island_text.wrap("甲\n乙", 10), 2, "原本的換行照留")
	T.eq(table.concat(island_text.wrap("沒有停頓的一長串字就照寬度切", 5), "|"), "沒有停頓的|一長串字就|照寬度切", "沒有停頓就塞滿")
end)

case("名牌錯開：站得近的一個疊一個往上排（字尾補空行），離得遠的不動", function()
	local function at(x) return { x = x, y = 0, z = 0 } end
	local pads = island_actors.tag_pads({
		{ id = 3, pos = at(1), lines = 3 }, { id = 1, pos = at(0), lines = 1 }, { id = 2, pos = at(40), lines = 1 },
		{ id = 4, pos = at(2), lines = 1 },
	})
	T.eq(pads[1], 0, "編號最小的不動")
	T.eq(pads[2], 0, "離得遠的不動")
	-- 名牌整塊以頭頂為中心：補 p 行，字的下緣在中心下方 (行數−p)/2 行；要不高過下面那個的上緣（中心上方 (行數+p)/2 行）
	T.eq(pads[3], 3 + 1, "三行的疊在一行的上面")
	T.eq(pads[4], 1 + 3 + 4, "再上面一個")
	local function top(id, lines) return -(lines + pads[id]) / 2 end
	T.check(top(3, 3) + 3 <= top(1, 1), "3 號的字整個在 1 號上面")
	T.check(top(4, 1) + 1 <= top(3, 3), "4 號的字整個在 3 號上面")
end)
