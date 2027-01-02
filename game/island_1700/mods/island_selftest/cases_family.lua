-- 生育、懷孕、生產、孩子（SPEC §4.7、D38、D39）。每條規則一個案例；全程不呼叫模型。
local T = island_selftest.T
local case = island_selftest.case
local F = island_family.CFG
local DAY = 86400

local function txt(list)
	return table.concat(list or {}, "｜")
end

-- 一個有性別、年紀的人
local function person(pos, name, sex, age)
	local st = T.actor(pos, {}, { name = name, weight = sex == "男" and 58 or 50, age = age })
	st.sex, st.age = sex, age
	return st
end

-- 一男一女，互相認識，站在一塊平地上
local function couple(cx, cz, ages)
	core.set_timeofday(0.5)
	local g = T.flat(cx, cz, 16)
	local w = person(vector.offset(g, -1, 0, 0), "阿珠", "女", ages and ages[1] or 25)
	local m = person(vector.offset(g, 1, 0, 0), "阿石", "男", ages and ages[2] or 28)
	w.known[m.id], m.known[w.id] = m.name, w.name
	T.sleep(1)
	return g, w, m
end

-- 暫時改幾個數字跑一段（案例失敗也要改回來，不然後面的案例都受影響）
local function with_cfg(over, fn)
	local old = {}
	for k, v in pairs(over) do
		old[k], F[k] = F[k], v
	end
	local ok, err = pcall(fn)
	for k in pairs(over) do
		F[k] = old[k]
	end
	if not ok then
		error(err, 0)
	end
end

-- 不會出事的設定：案例要看的那件事以外，流產、死產、難產都關掉
local SAFE = { early_loss = 0, loss_by_age = { { 0, 0 } }, stillbirth = 0, maternal_death = 0 }

-- 讓這幾個人過 hours 個模擬小時（十分鐘一步，自己推身體與生育的規則，不等伺服器）
local function live(hours, list)
	for _ = 1, math.floor(hours * 6 + 0.5) do
		island_clock.advance(600)
		for _, st in ipairs(list) do
			if not st.dead then
				local cause = island_body.tick(st.body, st.act.kind == "sleep" and "sleep" or "rest", 1 / 6)
				if cause then
					island_actors.die(st, cause)
				else
					island_family.person_step(st)
				end
			end
		end
	end
end

-- 只過日子、不算身體（看幾十天、幾百天的規則用；不然人先渴死了）
local function days(n, list)
	for _ = 1, n do
		island_clock.advance(DAY)
		for _, st in ipairs(list) do
			if not st.dead then
				island_family.person_step(st)
			end
		end
	end
end

-- 找這個女人懷得上的那一天（排卵當天、那個週期的亂數也過）
local function fertile_day(w, from)
	for day = from, from + 28 * 60 do
		local cday = island_family.cycle_of(w.id, day)
		if cday == F.ovulation_day and island_family.would_conceive(w, day) then
			return day
		end
	end
	error("找不到懷得上的日子")
end

-- 直接讓她懷著孕（已經懷了 days 天）
local function make_pregnant(w, m, days)
	w.preg = { day0 = island_clock.now() / DAY - days, father = m.id, due = island_clock.now() / DAY - days + 267 }
	w.fam_day = math.floor(island_clock.now() / DAY)
	island_family.enroll(w)
	island_family.enroll(m)
end

-- 讓她現在就生：回傳孩子（死產＝nil）
local function deliver(w, m)
	make_pregnant(w, m, 267)
	w.preg.due = island_clock.now() / DAY
	island_family.person_step(w)
	T.check(w.preg and w.preg.labor_end, "到了日子開始陣痛")
	island_clock.advance((w.preg.labor_end - island_clock.now() / DAY) * DAY + 60)
	island_family.person_step(w)
	for _, c in pairs(island_actors.all()) do
		if c.mother == w.id and not c.dead and c.born_day and island_clock.now() / DAY - c.born_day < 0.01 then
			return c
		end
	end
end

local function cleanup(...)
	for _, st in ipairs({ ... }) do
		T.remove(st)
	end
	for _, c in pairs(island_actors.all()) do
		if c.born_day then
			T.remove(c)
		end
	end
end

case("同房：一方表示不算數，對方也表示了才成立；過了時限要重來", function()
	T.set_day(3)
	local _, w, m = couple(140, 60)
	local wake = T.act(m, { action = "lie_with", to = "阿珠" })
	T.eq(wake, "向阿珠表示了想同房；他還沒有同樣表示", "一方表示")
	T.check(txt(w.heard):find("阿石向我表示想同房", 1, true), "對方聽到了：" .. txt(w.heard))
	T.check(m.act.kind == "idle" and w.act.kind == "idle", "沒有成立：兩個人都還站著")
	-- 過了時限才回應：不算
	island_clock.advance(F.consent_s + 60)
	wake = T.act(w, { action = "lie_with", to = "阿石" })
	T.eq(wake, "向阿石表示了想同房；他還沒有同樣表示", "過了時限，變成她單方面表示")
	-- 時限內回應：成立，兩個人都花那段時間
	island_actors.apply_intent(m, { action = "lie_with", to = T.no(m, "阿珠") })
	T.check(m.act.kind == "busy" and w.act.kind == "busy", "成立了：兩個人都在忙")
	T.wait(function() return m.act.kind == "idle" and w.act.kind == "idle" end, 30, "同房結束")
	T.eq(m.wake, "跟阿珠同房了", "男方的回報")
	T.eq(w.wake, "跟阿石同房了", "女方的回報")
	-- 回報裡沒有任何關於懷孕的字
	for _, st in ipairs({ w, m }) do
		local snap = core.write_json(island_actors.snapshot(st))
		T.check(not snap:find("懷", 1, true) and not snap:find("孕", 1, true), "快照不講懷孕")
	end
	cleanup(w, m)
end)

case("同房：沒寫跟誰、寫得不對、對方不在手邊、對方睡著、有一方未成年，都不成立", function()
	T.set_day(4)
	local g, w, m = couple(140, 100, { 17, 28 })
	T.eq(T.intent(m, { action = "lie_with" }), "沒寫要跟誰，沒有表示", "沒寫對象")
	island_actors.snapshot(m)
	T.eq(T.intent(m, { action = "lie_with", to = "阿珠" }), "to寫的是「阿珠」，沒有編號，沒有表示", "寫名字不認")
	T.eq(T.intent(m, { action = "lie_with", to = "[99999999]" }), "這一次的輸入裡沒有 [99999999]，沒有表示", "沒有的號")
	local wake = T.act(m, { action = "lie_with", to = { "自己", col = "自己" } })
	T.check(wake:find("^%[%d+%] 是自己，沒有表示$"), "寫自己：" .. wake)
	T.check(not m.consent and #(w.heard or {}) == 0, "寫得不對：沒有留下表示，對方什麼都沒聽到")
	T.eq(T.act(m, { action = "lie_with", to = "阿珠" }), "阿珠年紀還小，沒有成立", "對方十七歲")
	T.eq(T.act(w, { action = "lie_with", to = "阿石" }), "年紀還小，沒有成立", "自己十七歲")
	T.check(not m.consent and not w.consent, "沒有留下任何表示")
	w.age = 25
	-- 不在手邊：回報他在哪，不走過去，對方沒有聽到任何表示
	local home, stood = w.obj:get_pos(), m.obj:get_pos()
	w.obj:set_pos(vector.offset(g, -8, 0, 0))
	T.sleep(1)
	w.heard = {}
	wake = T.act(m, { action = "lie_with", to = "阿珠" })
	T.check(wake:find("^%[%d+%] 阿珠在西 %d+ 公尺外 %(") and wake:find("，伸手搆不到，沒有表示$"), "不在手邊：" .. wake)
	T.check(not m.consent and #w.heard == 0, "沒有表示出去")
	T.check(vector.distance(m.obj:get_pos(), stood) < 0.3, "沒有走過去")
	w.obj:set_pos(home)
	T.sleep(1)
	w.act = { kind = "sleep" }
	T.eq(T.act(m, { action = "lie_with", to = "阿珠" }), "阿珠睡著了，沒有表示", "對方睡著")
	cleanup(w, m)
end)

case("受孕：排卵那幾天同房才懷得上；懷上了誰都沒被告知；同一天重來結果一樣", function()
	local _, w, m = couple(140, 140)
	local day = fertile_day(w, 10)
	-- 排卵過後一天同房：懷不上
	T.set_day(day + 1)
	T.check(not island_family.try_conceive(w, m) and not w.preg, "排卵後一天懷不上")
	-- 排卵當天，走完整的動作
	T.set_day(day)
	T.check(island_family.would_conceive(w, day) and island_family.would_conceive(w, day), "同一天問幾次都一樣")
	T.act(m, { action = "lie_with", to = "阿珠" })
	island_actors.apply_intent(w, { action = "lie_with", to = T.no(w, "阿石") })
	T.wait(function() return m.act.kind == "idle" and w.act.kind == "idle" end, 30, "同房結束")
	T.check(w.preg and w.preg.father == m.id, "懷上了，父親記的是他")
	local days = w.preg.due - w.preg.day0
	T.check(days >= F.gestation_min and days <= F.gestation_max, "孕期 " .. days .. " 天")
	T.eq(w.wake, "跟阿石同房了", "她得到的回報跟沒懷上時一樣")
	for _, st in ipairs({ w, m }) do
		local snap = core.write_json(island_actors.snapshot(st))
		T.check(not snap:find("懷", 1, true) and not snap:find("孕", 1, true), "快照不講懷孕")
	end
	-- 名冊：兩個人都記下來了（血統要往上查）
	T.check(island_family.people[w.id] and island_family.people[m.id], "父母進了名冊")
	-- 已經懷著的人不會再懷
	T.check(not island_family.try_conceive(w, m), "懷著的時候懷不上")
	cleanup(w, m)
end)

case("受孕：餓得虛弱、五十歲、產後還沒恢復的女人懷不上", function()
	local _, w, m = couple(140, 180)
	local day = fertile_day(w, 40)
	T.set_day(day)
	w.body.reserve = w.body.cap * (F.ovulate_min_reserve - 0.05)
	T.check(not island_family.try_conceive(w, m), "熱量儲備太低懷不上")
	w.body.reserve = w.body.cap * 0.8
	w.anov = true
	T.check(not island_family.try_conceive(w, m), "產後還沒恢復排卵懷不上")
	w.anov = nil
	w.age = 50
	T.check(not island_family.try_conceive(w, m), "五十歲懷不上")
	w.age = 25
	T.check(island_family.try_conceive(w, m), "身體沒事就懷得上")
	cleanup(w, m)
end)

case("懷孕：只有身體的感覺，沒有診斷；肚子大了別人才看得出來；多吃多喝", function()
	T.set_day(60)
	local _, w, m = couple(180, 60)
	with_cfg(SAFE, function()
		local function at(days)
			make_pregnant(w, m, days)
			island_family.person_step(w)
			return txt(island_actors.snapshot(w)["身體"]), txt(island_actors.snapshot(m)["看到"])
		end
		local me, seen = at(5)
		T.check(not me:find("月事", 1, true), "剛懷上沒有感覺：" .. me)
		me, seen = at(40)
		T.check(me:find("月事遲了", 1, true) and me:find("反胃", 1, true), "一個多月：" .. me)
		T.check(not seen:find("肚子", 1, true), "別人看不出來：" .. seen)
		T.eq(w.body.extra_kcal_day, 85, "頭三個月每天多 85 大卡")
		me, seen = at(120)
		T.check(me:find("肚子隆起來了", 1, true) and me:find("有東西在動", 1, true) and not me:find("反胃", 1, true), "四個月：" .. me)
		T.check(not seen:find("肚子", 1, true), "別人還看不出來：" .. seen)
		T.eq(w.body.extra_kcal_day, 285, "中間三個月 285 大卡")
		me, seen = at(150)
		T.check(seen:find("阿珠（", 1, true) and seen:find("肚子隆起", 1, true), "五個月別人看得出來：" .. seen)
		me, seen = at(220)
		T.check(me:find("肚子很大", 1, true), "後期：" .. me)
		T.check(seen:find("肚子很大", 1, true), "別人看到：" .. seen)
		T.eq(w.body.extra_kcal_day, 475, "後三個月 475 大卡")
		T.eq(w.body.extra_water_l_day, F.extra_water_l_day, "每天多要的水")
		local all = core.write_json(island_actors.snapshot(w)) .. core.write_json(island_actors.snapshot(m))
		T.check(not all:find("懷孕", 1, true) and not all:find("懷了", 1, true), "從頭到尾沒有「懷孕」兩個字")
	end)
	cleanup(w, m)
end)

case("流產：早期的本人不知道；之後的有身體的感覺，多出來的消耗跟著沒了", function()
	T.set_day(70)
	local _, w, m = couple(180, 100)
	with_cfg({ early_loss = 0.999999 }, function()
		make_pregnant(w, m, 0)
		w.wake = nil
		days(F.early_loss_days, { w })
		T.check(not w.preg, "早期流掉了")
		T.check(w.wake == nil or not w.wake:find("肚子", 1, true), "本人沒有感覺：" .. tostring(w.wake))
	end)
	with_cfg({ early_loss = 0, loss_by_age = { { 0, 0.999999 } } }, function()
		make_pregnant(w, m, F.early_loss_days + 2)
		island_family.person_step(w)
		T.check(w.body.extra_kcal_day > 0, "懷著的時候有多出來的消耗")
		w.wake = nil
		days(30, { w })
		T.check(not w.preg, "流產了")
		T.eq(w.wake, "肚子一陣絞痛，下面流了很多血", "只講身體的感覺")
		T.eq(w.body.extra_kcal_day, 0, "多出來的消耗沒了")
	end)
	cleanup(w, m)
end)

case("生產：到了日子陣痛、生下來的孩子在母親懷裡；孩子的血統是父母的平均", function()
	T.set_day(300)
	local _, w, m = couple(180, 140)
	w.blood, m.blood = { ["claude-haiku-5-5"] = 1 }, { ["claude-sonnet-5-6"] = 1 }
	with_cfg(SAFE, function()
		make_pregnant(w, m, 267)
		w.preg.due = island_clock.now() / DAY
		w.wake = nil
		island_family.person_step(w)
		T.eq(w.wake, "肚子一陣一陣地痛起來，越來越密", "陣痛開始")
		T.check(txt(island_actors.snapshot(w)["身體"]):find("一陣一陣地劇痛", 1, true), "身體欄有陣痛")
		island_clock.advance(F.labor_hours.first * 3600 - 600)
		island_family.person_step(w)
		T.check(w.preg, "陣痛還沒結束，孩子還沒生")
		island_clock.advance(1200)
		island_family.person_step(w)
		T.check(not w.preg and w.births == 1, "生了")
		local child
		for _, c in pairs(island_actors.all()) do
			if c.mother == w.id then
				child = c
			end
		end
		T.check(child, "孩子是世界裡的人")
		T.check(w.wake:find("孩子生下來了，是個", 1, true), "母親的回報：" .. w.wake)
		T.eq(child.carried_by, w.id, "在母親懷裡")
		T.eq(child.father, m.id, "記著父親")
		T.check(child.sex == "男" or child.sex == "女", "有性別")
		T.check(child.body.weight > 2.5 and child.body.weight < 3.5, "出生體重 " .. child.body.weight)
		T.check(math.abs(child.blood["claude-haiku-5-5"] - 0.5) < 1e-9
			and math.abs(child.blood["claude-sonnet-5-6"] - 0.5) < 1e-9, "血統各半：" .. island_lineage.text(child.blood))
		T.check(not child.brain, "還不會說話，沒有接模型")
		T.eq(child.named, false, "還沒有名字")
		T.check(island_family.people[child.id].mother == w.id, "名冊記著誰生的")
		T.check(w.anov and island_family.has_milk(w), "產後：還沒恢復排卵、有奶")
		T.check(w.body.fatigue >= F.after_birth_fatigue, "剛生完很累")
		-- 母親自己看到的、別人看到的
		local snap = island_actors.snapshot(w)
		T.check(txt(snap["身上"]):find("抱著我的孩子", 1, true), "身上：" .. txt(snap["身上"]))
		T.check(txt(snap["自己"]):find("你生的孩子：還沒取名", 1, true), "自己欄：" .. txt(snap["自己"]))
		T.check(txt(snap["通則"]):find("孩子（還不會說話的）", 1, true), "附上孩子那條通則")
		local seen = txt(island_actors.snapshot(m)["看到"])
		-- 別人抱著的孩子那一行也印孩子的號（Ken 2027-01-02 定）：旁人才指得到他
		local kid_no = seen:match("抱著 (%[%d+%]) 一個嬰兒")
		T.check(kid_no, "別人看到她抱著一個嬰兒，印著孩子的號：" .. seen)
		T.eq(m.refs_seen[island_refs.parse_nos(kid_no)[1]].id, island_family.carried(w)[1].id, "那個號指的是那個孩子")
		T.check(not seen:find("一個嬰兒（", 1, true), "抱著的孩子不另外列一行")
		-- 第二胎的陣痛比較短
		make_pregnant(w, m, 267)
		w.preg.due = island_clock.now() / DAY
		island_family.person_step(w)
		T.check(math.abs((w.preg.labor_end - island_clock.now() / DAY) * 24 - F.labor_hours.later) < 0.01, "第二胎陣痛時數")
	end)
	cleanup(w, m)
end)

case("生產：死產沒有孩子；產婦死亡時孩子留在她倒下的地方", function()
	T.set_day(310)
	local g, w, m = couple(180, 180)
	local merged = {}
	for k, v in pairs(SAFE) do
		merged[k] = v
	end
	merged.stillbirth = 0.999999
	with_cfg(merged, function()
		local child = deliver(w, m)
		T.check(not child, "死產：沒有孩子")
		T.eq(w.wake, "孩子生下來了，沒有氣息，也沒有哭", "母親的回報")
		T.check(not island_family.has_milk(w), "沒有孩子吃奶")
	end)
	merged.stillbirth, merged.maternal_death = 0, 0.999999
	with_cfg(merged, function()
		local child = deliver(w, m)
		T.eq(w.dead, "難產", "產婦死了，死因記難產")
		T.check(child and not child.dead and not child.carried_by, "孩子活著，沒有人抱")
		T.check(vector.distance(island_actors.pos_of(child), g) < 4, "孩子在母親倒下的地方")
		local seen = txt(island_actors.snapshot(m)["看到"])
		T.check(seen:find("一個嬰兒（", 1, true), "別人看到地上有一個嬰兒：" .. seen)
		T.check(seen:find("阿珠的遺體", 1, true), "也看到她的遺體：" .. seen)
	end)
	cleanup(w, m)
end)

case("新生兒沒有另外擲的死亡：有奶吃的嬰兒過了頭二十八天還活著（死活只靠身體規則）", function()
	T.set_day(320)
	local _, w, m = couple(220, 60)
	with_cfg(SAFE, function()
		T.check(F.neonatal_death == nil and F.neonatal_days == nil, "沒有新生兒死亡率這個數字")
		for n = 1, 12 do
			local child = deliver(w, m)
			days(40, { w, child }) -- 只過日子：不餓不渴的前提下，四十天裡沒有任何一天會擲死亡
			T.check(not child.dead, "第 " .. n .. " 個孩子還活著")
			island_family.set_down(child)
			T.remove(child)
		end
	end)
	cleanup(w, m)
end)

-- 紀錄裡最後一筆某一種事
local function last(kind)
	for i = #island_family.history, 1, -1 do
		if island_family.history[i].k == kind then
			return island_family.history[i]
		end
	end
end

case("紀錄：同房、懷上、陣痛、出生、取名、接模型、孩子死亡都留得下來，找得回父親是誰", function()
	local _, w, m = couple(220, 20)
	w.blood, m.blood = { ["claude-haiku-5-5"] = 1 }, { ["claude-sonnet-5-6"] = 1 }
	with_cfg(SAFE, function()
		-- 排卵後一天同房：沒懷上，紀錄裡寫得出為什麼
		local day = fertile_day(w, 2000)
		T.set_day(day + 1)
		T.act(m, { action = "lie_with", to = "阿珠" })
		island_actors.apply_intent(w, { action = "lie_with", to = T.no(w, "阿石") })
		T.wait(function() return m.act.kind == "idle" and w.act.kind == "idle" end, 30, "同房結束")
		local e = last("lie_with")
		T.check(e and (e.a.id == m.id or e.a.id == w.id) and (e.b.id == m.id or e.b.id == w.id) and e.a.id ~= e.b.id,
			"同房：雙方編號")
		T.check(e.a.name and e.b.name and e.pos and e.day, "同房：名字、地點、日期")
		T.check(e.roll and e.roll.conceived == false and e.roll.p == 0 and e.roll.u and e.roll.cycle_day == F.ovulation_day + 1,
			"沒懷上的算法也記：" .. core.write_json(e.roll))
		-- 排卵當天：懷上
		T.set_day(day + F.cycle_days)
		local d2 = fertile_day(w, day + 2)
		T.set_day(d2)
		T.act(m, { action = "lie_with", to = "阿珠" })
		island_actors.apply_intent(w, { action = "lie_with", to = T.no(w, "阿石") })
		T.wait(function() return m.act.kind == "idle" and w.act.kind == "idle" end, 30, "同房結束")
		e = last("conception")
		T.check(e and e.mother.id == w.id and e.father.id == m.id and e.father.name == "阿石", "懷上：母、父")
		T.check(e.roll.conceived and e.roll.u < e.roll.p and e.roll.cycle and e.gestation_days >= F.gestation_min,
			"懷上：抽到的數與機率 " .. core.write_json(e.roll))
		T.check(last("lie_with").roll.conceived, "那一次同房的紀錄也帶著結果")
		-- 陣痛、出生
		w.preg.due = island_clock.now() / DAY
		island_family.person_step(w)
		e = last("labor")
		T.check(e and e.mother.id == w.id and e.father.id == m.id and e.nth == 1, "陣痛")
		island_clock.advance(F.labor_hours.first * 3600 + 60)
		island_family.person_step(w)
		e = last("birth")
		T.check(e and e.mother.id == w.id and e.father.id == m.id and e.child.id and e.sex, "出生：母、父、孩子")
		T.check(math.abs(e.blood["claude-haiku-5-5"] - 0.5) < 1e-9, "出生：血統成分")
		local child = island_actors.get(e.child.id)
		-- 取名
		T.act(w, { action = "speak", say = "叫你阿明", to = { "孩子", col = "身上" }, name_child = "阿明" })
		e = last("child_named")
		T.check(e and e.child.id == child.id and e.name == "阿明" and e.by.id == w.id and e.own == true, "取名")
		-- 接上模型
		child.born_day = island_clock.now() / DAY - 365 * 3 - 1
		island_family.person_step(child)
		e = last("child_brain")
		T.check(e and e.child.id == child.id and e.model == child.brain and e.u and e.seed.id == child.id and e.blood,
			"接模型：血統、模型、抽的數、種子")
		T.eq(island_lineage.draw(e.blood, e.u), e.model, "照紀錄重算得到同一個模型")
		-- /family 查得到生父、生母、血統；角色的快照裡沒有生父
		local _, fam = core.registered_chatcommands.family.func("x", "")
		T.check(fam:find("阿明#" .. child.id, 1, true) and fam:find("生母 阿珠#" .. w.id, 1, true)
			and fam:find("生父 阿石#" .. m.id, 1, true) and fam:find("血統 ", 1, true)
			and fam:find("模型 " .. child.brain, 1, true), "/family：" .. fam)
		local snap = core.write_json(island_actors.snapshot(child))
		T.check(not snap:find("生父", 1, true) and not snap:find("父親", 1, true), "孩子的快照不講父親")
		-- 孩子死了
		island_actors.die(child, "測試")
		e = last("child_death")
		T.check(e and e.child.id == child.id and e.cause == "測試" and e.mother.id == w.id and e.father.id == m.id
			and e.age_years > 3, "孩子的死亡：死因、幾歲、父母")
		_, fam = core.registered_chatcommands.family.func("x", "")
		T.check(fam:find("阿明#" .. child.id, 1, true) and fam:find("（測試）", 1, true)
			and fam:find("生父 阿石#" .. m.id, 1, true), "死了的孩子 /family 還查得到生父：" .. fam)
		-- 存檔裡有同一份
		local saved = core.deserialize(island_family.saved_history())
		T.eq(#saved, #island_family.history, "生育紀錄存進存檔")
		T.eq(saved[#saved].k, "child_death", "最後一筆")
	end)
	-- 流產、死產、產婦死亡
	with_cfg({ early_loss = 0, loss_by_age = { { 0, 0.999999 } } }, function()
		make_pregnant(w, m, F.early_loss_days + 2)
		days(30, { w })
		local e = last("miscarriage")
		T.check(e and e.mother.id == w.id and e.father.id == m.id and e.day_of and e.p, "流產")
	end)
	with_cfg({ stillbirth = 0.999999, maternal_death = 0.999999 }, function()
		deliver(w, m)
		local e = last("stillbirth")
		T.check(e and e.mother.id == w.id and e.father.id == m.id, "死產")
		e = last("maternal_death")
		T.check(e and e.mother.id == w.id, "產婦死亡")
	end)
	cleanup(w, m)
end)

case("吃奶：抱在有奶的女人身上的嬰兒不餓不渴；奶是從母親身上出的", function()
	T.set_day(330)
	local g, w, m = couple(220, 100)
	local other = person(vector.offset(g, 0, 0, 3), "阿好", "女", 25)
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		other.body.fatigue = w.body.fatigue
		other.body.reserve, other.body.water_deficit = w.body.reserve, w.body.water_deficit
		live(48, { w, child, other })
		T.check(not child.dead, "孩子活著")
		T.check(island_body.thirst_level(child.body) < 1.2 and island_body.hunger_level(child.body) < 0.45,
			("孩子不渴不餓：渴 %.2f、餓 %.2f"):format(island_body.thirst_level(child.body), island_body.hunger_level(child.body)))
		T.check(not child.crying, "沒有哭")
		T.check(w.body.reserve < other.body.reserve - 100, ("餵奶的人多燒熱量：%.0f 對 %.0f"):format(w.body.reserve, other.body.reserve))
		T.check(w.body.water_deficit > other.body.water_deficit + 0.2, "餵奶的人多缺水")
		T.check(w.milk_kcal <= F.milk_kcal_day + 1e-6, "一天的奶有上限")
		T.check(txt(island_actors.snapshot(w)["身體"]):find("有奶", 1, true), "她感覺得到有奶")
		-- 沒有孩子吃，奶過一陣子就退了；產後沒餵奶的人恢復排卵
		island_family.set_down(child)
		T.remove(child)
		days(F.milk_dry_days + 2, {})
		T.check(not island_family.has_milk(w), "奶退了")
	end)
	cleanup(w, m, other)
end)

case("沒有人照顧的嬰兒：會哭，附近的人聽得到；一直沒人餵就渴死，留下遺體", function()
	T.set_day(340)
	local g, w, m = couple(220, 140)
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		T.act(w, { action = "put_down", target = { "孩子", col = "身上" } })
		T.eq(w.wake, "把我的孩子放在腳邊的地上", "放下孩子")
		T.check(not child.carried_by and #island_family.carried(w) == 0, "孩子不在她身上了")
		m.heard = {}
		m.act = { kind = "sleep" }
		live(12, { child })
		T.check(child.crying, "餓了渴了會哭")
		T.check(txt(m.heard):find("一個嬰兒在哭", 1, true), "不認識他的人聽到的是一個嬰兒在哭：" .. txt(m.heard))
		T.check(txt(w.heard):find("我的孩子在哭", 1, true), "母親聽到的：" .. txt(w.heard))
		T.eq(m.act.kind, "idle", "睡著的人被吵醒")
		T.eq(m.wake, "被孩子的哭聲吵醒了", "吵醒的回報")
		T.check(txt(island_actors.snapshot(m)["看到"]):find("一個嬰兒（", 1, true)
			and txt(island_actors.snapshot(m)["看到"]):find("在哭", 1, true), "看得到他在哭")
		live(72, { child })
		T.eq(child.dead, "脫水", "沒人餵的嬰兒渴死")
		T.check(#island_remains.near(g, 6) >= 1, "留下遺體")
		local seen = txt(island_actors.snapshot(m)["看到"])
		T.check(seen:find("一具嬰兒的", 1, true), "不認識的人看到的是嬰兒的遺體：" .. seen)
	end)
	cleanup(w, m)
end)

case("抱孩子：抱起、算重量、跟著走、交給別人、抱的人死了孩子落地", function()
	T.set_day(350)
	local g, w, m = couple(220, 180)
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		-- 身上沒有抱著的、不是孩子的：放不了、抱不了（都沒有動到誰）
		local wake = T.act(m, { action = "pick_up", target = "阿珠" })
		T.check(wake:find("，可是他不是") and wake:find("，沒拿$"), "大人抱不起來：" .. wake)
		T.act(w, { action = "put_down", target = { "我的孩子", col = "身上" } })
		T.check(not child.carried_by, "放下了")
		local kid = T.no(w, "我的孩子", "看到")
		-- 父親不知道這孩子怎麼叫：他的快照裡是「一個嬰兒」那一行
		T.eq(T.act(m, { action = "pick_up", target = { "嬰兒", col = "看到" } }), "把一個嬰兒抱了起來", "抱起來")
		T.eq(child.carried_by, m.id, "在他身上")
		T.check(math.abs(island_actors.carried_kg(m) - child.body.weight) < 1e-6, "孩子的體重算進負重")
		T.check(txt(island_actors.snapshot(m)["身上"]):find("抱著一個嬰兒", 1, true), "身上欄")
		-- 別人抱著的孩子跟抱他的人寫在同一行、印著他的號（SPEC §4.2）：指得到，可是搶不過來
		island_actors.snapshot(w)
		T.eq(T.intent(w, { action = "pick_up", target = kid }), "我的孩子在別人身上抱著，沒有抱過來", "搶不走別人抱著的")
		T.eq(child.carried_by, m.id, "還在他身上")
		-- 抱著走：孩子跟著
		T.intent(m, { action = "walk", target = "東邊幾步" }, 60)
		T.sleep(0.3)
		T.check(vector.distance(island_actors.pos_of(child), island_actors.pos_of(m)) < 1.5, "孩子跟著抱他的人走")
		-- 交給母親：她要伸手搆得到；幾步外＝回報她在哪，孩子還在自己身上
		local baby = { "嬰兒", col = "身上" }
		wake = T.act(m, { action = "give", target = baby, to = "阿珠" }, 60)
		T.check(wake:find("^%[%d+%] 阿珠在西 %d+ 公尺外 %(") and wake:find("，伸手搆不到，孩子還在自己身上$"), "不在手邊：" .. wake)
		T.eq(child.carried_by, m.id, "孩子還在他身上")
		wake = T.act(m, { action = "give", target = baby }, 60)
		T.eq(wake, "沒寫要給誰，東西沒給出去", "沒寫交給誰")
		T.go(m, "阿珠", "看到", 60)
		T.eq(T.act(m, { action = "give", target = baby, to = "阿珠" }, 60), "把一個嬰兒交給了阿珠", "交給別人")
		T.eq(child.carried_by, w.id, "到了母親身上")
		T.check(txt(w.memory):find("把我的孩子交給我抱", 1, true), "收到的人記得：" .. txt(w.memory))
		-- 身上太重抱不動
		T.act(w, { action = "put_down", target = { "孩子", col = "身上" } })
		m.held = { { name = "island_items:log", count = 1 } }
		local free = island_actors.free_kg(m)
		T.check(free < 10, "先背到快滿")
		m.held = { { name = "island_items:rice", count = math.floor((58 * 0.5 - 1) / 0.6) } }
		T.eq(T.act(m, { action = "pick_up", target = { "嬰兒", col = "看到" } }), "身上的東西已經重得拿不動了，抱不起一個嬰兒", "太重抱不起來")
		m.held = {}
		-- 不在手邊：抱不到，回報他在哪
		local near = m.obj:get_pos()
		m.obj:set_pos(vector.offset(near, 6, 0, 0))
		T.sleep(1)
		wake = T.act(m, { action = "pick_up", target = { "嬰兒", col = "看到" } })
		T.check(wake:find("，伸手搆不到，沒拿$") and not child.carried_by, "不在手邊抱不到：" .. wake)
		m.obj:set_pos(near)
		T.sleep(1)
		-- 抱的人死了：孩子落在他腳邊，還活著
		T.act(m, { action = "pick_up", target = { "嬰兒", col = "看到" } })
		T.eq(child.carried_by, m.id, "抱起來了")
		island_actors.die(m, "測試")
		T.check(not child.dead and not child.carried_by, "孩子落地、還活著")
		T.check(vector.distance(island_actors.pos_of(child), island_actors.pos_of(w)) < 12, "就在原地")
	end)
	cleanup(w, m)
end)

case("餵孩子：太小只會吃奶；大一點餵得進吃食和水，東西從大人身上少掉", function()
	T.set_day(360)
	local _, w, m = couple(260, 60)
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		T.act(w, { action = "put_down", target = { "孩子", col = "身上" } })
		m.held = { { name = "island_items:cooked_rice", count = 2 }, { name = "island_items:waterskin_full", count = 1 } }
		local rice, skin, baby = { "熟飯", col = "身上" }, { "水囊", col = "身上" }, { "嬰兒", col = "看到" }
		T.eq(T.act(m, { action = "give", target = rice, to = baby, count = "1" }), "一個嬰兒還太小，只會吃奶，餵不進去", "新生兒吃不下飯")
		T.eq(T.count(m, "island_items:cooked_rice"), 2, "飯沒少")
		-- 半歲了
		child.born_day = island_clock.now() / DAY - 200
		island_body.grow(child.body, child.sex, 200 / 365)
		child.body.reserve = child.body.cap * 0.3
		child.body.water_deficit = 0.3
		local before = child.body.reserve
		local wake = T.act(m, { action = "give", target = rice, to = baby })
		T.check(wake:find("有 2 個，沒寫幾個，東西沒給出去$"), "沒寫幾個：" .. wake)
		T.eq(T.count(m, "island_items:cooked_rice"), 2, "沒寫幾個：飯沒少")
		T.eq(T.act(m, { action = "give", target = rice, to = baby, count = "1" }), "餵一個嬰兒吃了熟飯", "半歲吃得下")
		T.eq(T.count(m, "island_items:cooked_rice"), 1, "飯少了一份")
		T.check(child.body.reserve > before, "孩子吃進去了")
		T.eq(T.act(m, { action = "give", target = skin, to = baby, count = "1" }), "餵一個嬰兒喝了水囊裡的水", "餵水")
		T.check(child.body.water_deficit < 0.01, "孩子不渴了")
		T.eq(T.count(m, "island_items:waterskin_empty"), 1, "水囊還在大人手上，空了")
		T.eq(T.act(m, { action = "give", target = skin, to = baby, count = "1" }), "一個嬰兒還太小，拿不住東西，沒有給", "不是吃的喝的給不了")
		-- 孩子在別人懷裡：抱著他的人那一行印著孩子的號，旁人寫那個號照樣餵得到（Ken 2027-01-02 定）
		T.act(w, { action = "pick_up", target = { "孩子", col = "看到" } })
		T.eq(child.carried_by, w.id, "母親抱起來了")
		child.body.reserve = child.body.cap * 0.3
		local held_baby = { "一個嬰兒", col = "看到" }
		T.eq(T.act(m, { action = "give", target = rice, to = held_baby, count = "1" }), "餵一個嬰兒吃了熟飯", "別人抱著的孩子也餵得到")
		T.eq(T.count(m, "island_items:cooked_rice"), 0, "飯又少了一份")
	end)
	cleanup(w, m)
end)

case("取名：生他的人取的才是他自己的名字；聽到的人從此這樣叫他", function()
	T.set_day(370)
	local g, w, m = couple(260, 100)
	local far = person(vector.offset(g, 0, 0, 14), "阿遠", "男", 40)
	far.known[w.id], w.known[far.id] = w.name, far.name
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		child.father = nil -- 這一段看的是「不是生他的人」取名
		-- 別人抱著的孩子沒有自己的號（跟抱他的人寫在同一行，SPEC §4.2）：先放下來，別人才指得到他
		T.act(w, { action = "put_down", target = { "孩子", col = "身上" } })
		-- 別人先叫了一個名字：只是他自己的叫法
		T.act(far, { action = "speak", say = "這孩子就叫阿狗吧", to = { "嬰兒", col = "看到" }, name_child = "阿狗" })
		T.eq(child.named, false, "不是生他的人取的，不算他的名字")
		T.eq(far.known[child.id], "阿狗", "取的人自己這樣叫他")
		T.eq(w.known[child.id], "阿狗", "聽到的人也這樣叫他")
		-- 母親取名
		-- to 寫的不是還不會說話的孩子：話照說，名字沒有取成
		T.act(w, { action = "speak", say = "叫你阿明", to = "阿石", name_child = "阿明" })
		T.check(island_actors.snapshot(w)["剛剛"]:find("不是還不會說話的孩子，名字沒有取成", 1, true),
			"對大人取不了名：" .. island_actors.snapshot(w)["剛剛"])
		T.eq(child.named, false, "孩子還沒有名字")
		T.act(w, { action = "speak", say = "就叫你阿明", to = { "阿狗", col = "看到" }, name_child = "阿明" })
		T.eq(child.name, "阿明", "母親取的是他的名字")
		T.eq(child.named, true, "有名字了")
		T.eq(far.known[child.id], "阿明", "聽到的人改口")
		T.check(txt(island_actors.snapshot(w)["自己"]):find("你生的孩子：阿明（", 1, true), "自己欄用名字")
		T.eq(T.act(w, { action = "pick_up", target = { "阿明", col = "看到" } }), "把阿明抱了起來", "再抱起來")
		T.check(txt(island_actors.snapshot(far)["看到"]):find("抱著 %[%d+%] 阿明"), "別人看到的用名字")
		-- 沒有孩子在旁邊：取不成
		T.remove(child)
		T.intent(w, { action = "speak", say = "叫阿土", name_child = "阿土" })
		T.check(island_actors.snapshot(w)["剛剛"]:find("沒寫要替哪個孩子取名，名字沒有取成", 1, true),
			"沒寫是哪個孩子：" .. island_actors.snapshot(w)["剛剛"])
	end)
	cleanup(w, m, far)
end)

case("會走的孩子跟著大人；長大了體重與快慢跟著變", function()
	T.set_day(400)
	local g, w, m = couple(260, 140)
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		T.act(w, { action = "put_down", target = { "孩子", col = "身上" } })
		-- 還不會走：大人走遠了也不動
		w.obj:set_pos(vector.offset(g, 10, 0, 0))
		T.sleep(0.5)
		island_family.person_step(child)
		T.check(child.act.kind ~= "walk", "嬰兒不會跟")
		-- 一歲半：會跟上去
		child.born_day = island_clock.now() / DAY - 550
		island_family.person_step(child)
		island_body.grow(child.body, child.sex, 550 / 365)
		child.body.fatigue = 0
		T.check(child.body.ability > 0 and child.body.weight > 8, "一歲半：" .. child.body.weight .. " 公斤")
		island_family.person_step(child)
		T.eq(child.act.kind, "walk", "跟著走")
		T.wait(function() return child.act.kind ~= "walk" end, 60, "孩子走到")
		T.check(vector.distance(island_actors.pos_of(child), island_actors.pos_of(w)) < 5, "走到大人身邊")
		-- 十歲：體重照表、做事比大人慢
		child.born_day = island_clock.now() / DAY - 3650
		child.fam_day = nil
		island_body.grow(child.body, child.sex, 10)
		local want = island_body.GROWTH.weight(child.sex, 10)
		T.check(math.abs(child.body.weight - want) < 0.01 and want > 24 and want < 30, "十歲 " .. child.body.weight .. " 公斤")
		T.check(island_body.stamina_factor(child.body) < island_body.stamina_factor(m.body), "比大人慢")
		T.check(island_actors.free_kg(child) < island_actors.free_kg(m), "背得動的也比大人少")
	end)
	cleanup(w, m)
end)

case("會說話了才接模型：照血統抽、固定種子、D21 擋得住；認得生他的人和從小在身邊的人", function()
	T.set_day(1500)
	local g, w, m = couple(260, 180)
	local stranger = person(vector.offset(g, 0, 0, 40), "阿生", "男", 30)
	w.blood = { ["claude-haiku-5-5"] = 0.5, ["claude-fable-5-2"] = 0.5 }
	m.blood = { ["claude-sonnet-5-6"] = 1 }
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		island_family.name_child(w, child, "阿明", {})
		-- 兩歲多：還沒接
		child.born_day = island_clock.now() / DAY - 365 * 2.9
		child.familiar = { [w.id] = 900, [m.id] = 400, [stranger.id] = 3 }
		island_family.person_step(child)
		T.check(not child.brain and child.carried_by == w.id, "兩歲多還沒接模型")
		-- 滿三歲
		child.born_day = island_clock.now() / DAY - 365 * 3 - 1
		island_family.person_step(child)
		T.check(child.brain, "三歲接上模型")
		T.check(child.brain == "claude-haiku-5-5" or child.brain == "claude-sonnet-5-6", "抽到的不是被擋的模型：" .. child.brain)
		T.eq(island_family.people[child.id].model, child.brain, "名冊記下實際用的模型")
		T.check(math.abs(child.blood["claude-fable-5-2"] - 0.25) < 1e-9, "血統成分照舊（傳下去的是成分）")
		T.check(not child.carried_by, "會說話的孩子不再被抱著")
		T.eq(child.known[w.id], "阿珠", "認得生他的人")
		T.eq(child.known[m.id], "阿石", "認得從小在身邊的人")
		T.check(not child.known[stranger.id], "只見過幾天的人不認得")
		local snap = island_actors.snapshot(child)
		local me = txt(snap["自己"])
		T.check(me:find("阿明，" .. child.sex .. "，3 歲", 1, true), "自己欄：" .. me)
		T.check(me:find("在這座島上出生；生你的人是阿珠", 1, true), "知道誰生的：" .. me)
		T.check(me:find("從小就在你身邊的人：阿石", 1, true), "從小在身邊的人：" .. me)
		T.check(not me:find("同船", 1, true) and not me:find("父", 1, true), "沒有同船的人、世界不宣告父親是誰")
		T.eq(txt(snap["記得"]), "（無）", "沒有記憶")
		T.eq(island_actors.self_name(child), "阿明", "送給大腦的名字")
		-- 同一個孩子再抽一次是同一個模型
		local again = island_lineage.draw(child.blood, island_clock.rand(child.id, 5111))
		T.eq(again, child.brain, "固定種子")
		-- 血統裡只有被擋的模型：接不上，不會硬接
		local c2 = deliver(w, m)
		c2.blood = { ["claude-mythos-5-2"] = 1 }
		c2.born_day = island_clock.now() / DAY - 365 * 3 - 1
		island_family.person_step(c2)
		T.check(not c2.brain, "D21：沒有可用的模型就不接")
	end)
	cleanup(w, m, stranger)
end)

case("產後：餵著奶半年內不排卵；沒餵奶的不到兩個月就恢復", function()
	T.set_day(1600)
	local _, w, m = couple(300, 60)
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		island_family.set_down(child)
		T.remove(child)
		days(F.no_nursing_back_days - 5, { w })
		T.check(w.anov, "沒餵奶，還不到日子：還沒恢復")
		days(10, { w })
		T.check(w.anov == nil, "沒餵奶，過了日子：恢復排卵")
		w.anov, w.last_birth_day = true, island_clock.now() / DAY
		for _ = 1, F.nursing_block_days - 5 do
			w.nursed_day = island_clock.now() / DAY -- 當作一直有孩子在吃奶
			days(1, { w })
		end
		T.check(w.anov, "餵著奶不到半年：還沒恢復")
		with_cfg({ nursing_back_per_cycle = 0.999999 }, function()
			for _ = 1, 40 do
				w.nursed_day = island_clock.now() / DAY
				days(1, { w })
			end
		end)
		T.check(w.anov == nil, "半年以後還餵著奶：照機率恢復")
	end)
	cleanup(w, m)
end)

case("存檔接續：懷孕、抱著的孩子、誰生的、血統、名冊都存得回來", function()
	T.set_day(1700)
	local _, w, m = couple(300, 100)
	w.blood, m.blood = { A = 1 }, { B = 1 }
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		make_pregnant(w, m, 100)
		local wrec, crec = island_actors.record(w), island_actors.record(child)
		wrec, crec = core.deserialize(core.serialize(wrec)), core.deserialize(core.serialize(crec))
		local wid, cid = w.id, child.id
		T.remove(w)
		T.remove(child)
		local w2, c2 = island_actors.restore(wrec), island_actors.restore(crec)
		T.check(w2 and c2, "放得回來")
		T.eq(w2.id, wid, "編號不變")
		T.check(w2.preg and math.abs(w2.preg.day0 - wrec.preg.day0) < 1e-9 and w2.preg.father == m.id, "懷孕接續")
		T.eq(w2.births, 1, "生過幾胎")
		T.eq(c2.carried_by, wid, "孩子還在她懷裡")
		T.eq(#island_family.carried(w2), 1, "她還抱著孩子")
		T.check(c2.mother == wid and c2.father == m.id and c2.born_day == crec.born_day, "誰生的、哪天生的")
		T.check(math.abs(c2.blood.A - 0.5) < 1e-9, "血統")
		T.check(c2.body.weight < 4 and c2.body.kcal_factor > 1, "孩子的身體")
		-- 名冊存在世界資料夾（死了的祖先也查得到）
		local saved = core.deserialize(island_family.saved_people())
		T.check(saved[cid] and saved[cid].mother == wid and saved[m.id], "名冊存檔")
		T.sleep(0.5)
		T.check(vector.distance(island_actors.pos_of(c2), island_actors.pos_of(w2)) < 1.5, "讀檔後孩子跟著母親")
		cleanup(w2, c2)
	end)
	cleanup(w, m)
end)

case("觀察者指令：/who 與 /family 看得到懷孕、孩子、血統；角色的快照裡沒有這些", function()
	T.set_day(1800)
	local _, w, m = couple(300, 140)
	w.blood, m.blood = { ["claude-haiku-5-5"] = 1 }, { ["claude-haiku-5-5"] = 1 }
	w.brain, m.brain = "claude-haiku-5-5", "claude-haiku-5-5"
	with_cfg(SAFE, function()
		local child = deliver(w, m)
		make_pregnant(w, m, 50)
		local ok, who = core.registered_chatcommands.who.func("x", "")
		T.check(ok and who:find("懷孕第 50 天", 1, true) and who:find("島上出生", 1, true), "/who：" .. who)
		local ok2, fam = core.registered_chatcommands.family.func("x", "")
		T.check(ok2 and fam:find("claude-haiku-5-5　使用中 2 人｜帶著 3 人", 1, true), "/family：" .. fam)
		T.check(island_observer.overview_formspec():find("島上出生", 1, true), "全島面板有島上出生那一欄")
		local snap = core.write_json(island_actors.snapshot(w)) .. core.write_json(island_actors.snapshot(m))
		for _, word in ipairs({ "懷孕", "血統", "claude", "模型", "#" .. child.id }) do
			T.check(not snap:find(word, 1, true), "快照不該有「" .. word .. "」")
		end
		w.brain, m.brain = nil, nil
	end)
	cleanup(w, m)
end)

case("通則：有同房與孩子兩條，數字從資料印", function()
	local lie, kid = island_guide.lookup("同房"), island_guide.lookup("嬰兒")
	T.check(lie and lie:find("lie_with", 1, true) and lie:find(F.gestation_mean .. " 天", 1, true), "同房：" .. tostring(lie))
	T.check(kid and kid:find("pick_up", 1, true) and kid:find("約 3 歲會說話", 1, true)
		and kid:find("約 12 個月大會自己走", 1, true), "孩子：" .. tostring(kid))
end)
