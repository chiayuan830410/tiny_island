-- 動物生態（SPEC §3.6／D34）：草、鹿的一生、存檔。

local case, T = island_selftest.case, island_selftest.T
local DAY = 86400

local function deer_list()
	local list = {}
	for _, le in pairs(island_animals.tracked()) do
		if le._sp == "deer" and le.object:get_pos() then
			list[#list + 1] = le
		end
	end
	table.sort(list, function(a, b) return a._id < b._id end)
	return list
end

case("草：吃多少少多少、雨季長回來、旱季幾乎不長、不超過容量", function()
	T.set_day(60) -- 6 月，雨季
	local p = T.flat(260, 100)
	local c = island_grass.cell(p.x, p.z, p.y)
	T.check(c and c.b > 0, "草地有草")
	local b0 = c.b
	T.eq(island_grass.eat(p.x, p.z, p.y, 10), 10, "想吃 10 公斤吃到 10 公斤")
	T.check(math.abs(c.b - (b0 - 10)) < 1e-9, "那一格少了 10 公斤")
	local got = island_grass.eat(p.x, p.z, p.y, 1e6)
	T.check(got < b0 and island_grass.frac(p.x, p.z, p.y) < 0.03, "啃到見底，只剩草根")
	T.eq(island_grass.eat(p.x, p.z, p.y, 5), 0, "見底之後吃不到")

	island_clock.advance(120 * DAY)
	local wet = island_grass.frac(p.x, p.z, p.y)
	T.check(wet > 0.4 and wet <= 1, "雨季四個月長回大半（" .. wet .. "）")

	T.set_day(235) -- 12 月，旱季
	local q = T.ground(p.x + 48, p.z)
	T.check(island_grass.cell(q.x, q.z, q.y).k > 0, "隔壁那格也是草地")
	island_grass.eat(q.x, q.z, q.y, 1e6)
	island_clock.advance(60 * DAY)
	local dry = island_grass.frac(q.x, q.z, q.y)
	T.check(dry < 0.1, "旱季兩個月幾乎沒長（" .. dry .. "）")
	local beach = T.ground(505, 0)
	T.eq(island_grass.cell(beach.x, beach.z, beach.y).k, 0, "沙灘那一格沒有草")
	T.eq(island_grass.eat(beach.x, beach.z, beach.y, 5), 0, "沙灘上吃不到草")
	T.eq(island_grass.eat(-300, -300, 5000, 5), 0, "還沒載入的地方先當作吃不到")
	core.log("action", ("[selftest] 　草：雨季 120 天 2%% → %.0f%%；旱季 60 天 2%% → %.1f%%"):format(wet * 100, dry * 100))
end)

case("動物存檔：鹿與魚群的狀態存得下來、放得回去", function()
	T.set_day(20)
	local deer = T.wait(function() return deer_list()[1] end, 60, "有鹿")
	deer._cond = 0.61
	deer._due = 123.5
	local rec = core.parse_json(core.write_json(island_animals.record_of(deer)))
	local id = deer._id
	island_animals.remove(deer)
	T.ground(rec.pos.x, rec.pos.z)
	local back = island_animals.restore(rec)
	T.check(back, "放回去")
	T.eq(back._id, id, "編號相同")
	T.eq(back._sex, rec.sex, "性別相同")
	T.eq(back._born, rec.born, "出生日相同")
	T.eq(back._cond, 0.61, "身體狀況相同")
	T.eq(back._due, 123.5, "預產期相同")
	back._due = nil

	local school
	for _, le in pairs(island_animals.tracked()) do
		if le._sp == "seafish" then
			school = le
			break
		end
	end
	T.check(school, "有魚群")
	school._kg = 777
	local srec = core.parse_json(core.write_json(island_animals.record_of(school)))
	T.eq(srec.kg, 777, "魚群現存量有存下來")
	school._kg = island_animals.SPECIES.seafish.school.k_kg
end)

case("鹿啃田：餓的鹿會吃掉腳邊的作物", function()
	T.set_day(30)
	T.wait(function() return deer_list()[1] end, 60, "有鹿")
	-- 鹿會到處走，站的地方不一定能整地（林下、陡坡）：挑四周能整的地最多的那一隻
	local deer, dp, most = nil, nil, -1
	for _, le in ipairs(deer_list()) do
		local p = vector.round(le.object:get_pos())
		T.ground(p.x, p.z)
		local can = 0
		for dx = -4, 4 do
			for dz = -4, 4 do
				for dy = 2, -3, -1 do
					if island_farm.can_till({ x = p.x + dx, y = p.y + dy, z = p.z + dz }) then
						can = can + 1
						break
					end
				end
			end
		end
		if can > most then
			deer, dp, most = le, p, can
		end
	end
	dp = vector.round(deer.object:get_pos()) -- 挑的這段時間牠又走了幾步，照現在的位置種
	local n = 0
	for dx = -4, 4 do
		for dz = -4, 4 do
			for dy = 2, -3, -1 do
				local g = { x = dp.x + dx, y = dp.y + dy, z = dp.z + dz }
				if island_farm.can_till(g) and island_farm.till(g) and island_farm.sow(g, "sweet_potato") then
					n = n + 1
					break
				end
			end
		end
	end
	T.check(n > 20, "鹿的四周種了一片地瓜（" .. n .. " 格）")
	deer._cond = 0.5
	deer._life_h = island_clock.now() / 3600
	local function crops()
		return #core.find_nodes_in_area(vector.offset(dp, -6, -5, -6), vector.offset(dp, 6, 5, 6), { "group:crop" })
	end
	T.eq(crops(), n, "一開始都在")
	T.pass_days(1)
	T.check(crops() < n, "作物被啃掉了")
	core.log("action", ("[selftest] 　一天後 %d 格地瓜剩 %d 格"):format(n, crops()))
end)

case("鹿的生育：交配季有公鹿就懷孕、懷滿 225 天生下小鹿、小鹿比較小", function()
	T.set_day(144) -- 一年的第 244 天＝9 月初，交配季開始
	local mother
	T.wait(function()
		for _, le in ipairs(deer_list()) do
			if le._sex == "f" then
				mother = le
				return true
			end
		end
	end, 60, "有母鹿")
	local now_day = island_clock.now() / DAY
	local mp = mother.object:get_pos()
	T.ground(math.floor(mp.x), math.floor(mp.z))
	mother._cond, mother._due, mother._life_h = 1, nil, now_day * 24
	mother._born = now_day - 4 * 365
	-- 放一頭成年公鹿在她旁邊
	local buck = island_animals.restore({ sp = "deer", id = 90001, pos = vector.offset(mp, 2, 0.5, 0),
		sex = "m", born = now_day - 5 * 365, cond = 0.9, life_h = now_day * 24 })
	T.check(buck, "公鹿就位")
	local before = #deer_list()

	-- 實體萬一被放回過，手上的參照就是舊的；一律用編號找現在這一隻
	local mid = mother._id
	local function mom()
		return island_animals.tracked()[mid]
	end
	T.pass_days(91) -- 走完整個交配季
	T.check(mom() and mom().object:get_pos(), "母鹿還活著")
	T.check(mom()._due, "懷上了")
	local due = mom()._due
	T.check(due - island_clock.now() / DAY < 225, "預產期在 225 天內")

	T.pass_days(math.ceil(due - island_clock.now() / DAY) + 1)
	T.check(not mom()._due, "臨盆了")
	mother = mom()
	local fawn
	for _, le in ipairs(deer_list()) do
		if island_clock.now() / DAY - le._born < 3 then
			fawn = le
		end
	end
	T.check(fawn, "多了一頭剛出生的小鹿")
	local life = island_animals.SPECIES.deer.life
	local fw = island_animals.weight_of(life, fawn, island_clock.now() / DAY)
	local mw = island_animals.weight_of(life, mother, island_clock.now() / DAY)
	T.check(fw < 8 and mw == 50, "小鹿 " .. fw .. " kg、母鹿 " .. mw .. " kg")
	-- 不到年紀的不會懷孕
	local fid = fawn._id
	T.pass_days(200) -- 跨過下一個交配季
	T.check(not island_animals.tracked()[fid]._due, "未成年不會懷孕")
	core.log("action", ("[selftest] 　鹿群 %d → %d 隻（歷時 %d 天）"):format(before, #deer_list(), 91 + 226 + 200))
	T.check(#deer_list() >= before, "一年半下來鹿群沒有因為吃不到草而減少")
	T.eq(island_animals.lost, 0, "開機到現在沒有任何動物的實體無故消失")
	T.eq(island_animals.deaths["餓死"], nil, "草正常的時候沒有鹿餓死")
end)

case("鹿的生死：沒草吃會變瘦、四十天餓死、留下的肉比壯的少", function()
	T.set_day(900)
	local deer = T.wait(function() return deer_list()[1] end, 60, "有鹿")
	local n0 = #deer_list()
	for _, le in ipairs(deer_list()) do
		le._cond, le._life_h = 1, island_clock.now() / 3600
	end
	island_grass.barren = true
	T.pass_days(20)
	T.check(deer.object:get_pos(), "二十天沒吃：還活著")
	T.check(deer._cond < 0.6 and deer._cond > 0.3, "瘦了一半（" .. deer._cond .. "）")
	T.pass_days(25)
	T.eq(#deer_list(), 0, "四十五天沒吃：全餓死")
	island_grass.barren = false
	core.log("action", ("[selftest] 　全島沒草 45 天：%d 隻鹿全數餓死"):format(n0))
end)

case("家畜與野獸：船上帶來的雞在貨箱旁、母雞下蛋、山豬打倒有豬肉、通則查得到", function()
	local g = T.flat(-300, 200, 16)
	T.set_day(1)
	-- 船貨裡的牲口：一母一公
	local hen = island_animals.spawn_at("chicken", vector.offset(g, 2, 0.5, 0), 1)
	local cock = island_animals.spawn_at("chicken", vector.offset(g, -2, 0.5, 0), 2)
	T.check(hen and cock, "雞放得上去")
	T.eq(hen._sex, "f", "第一隻是母的")
	T.eq(cock._sex, "m", "第二隻是公的")
	local def = island_animals.SPECIES.chicken
	T.check(island_clock.now() / 86400 - hen._born >= def.life.maturity_days, "上岸的是成年的")
	T.eq(def.flee_dist, 0, "家禽不怕人")
	-- 一年大約四十顆蛋：過六十天應該看得到蛋
	T.pass_days(60)
	T.sleep(2)
	local eggs = 0
	for _, o in ipairs(core.get_objects_inside_radius(g, 60)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring:find("island_items:egg", 1, true) then
			eggs = eggs + (tonumber(le.itemstring:match("%s(%d+)$")) or 1)
		end
	end
	T.check(eggs >= 1 and eggs <= 20, "六十天下了幾顆蛋（" .. eggs .. " 顆；一年四十顆的話約六七顆）")

	-- 山豬：打倒了掉豬肉，數量跟體重有關
	local boar = island_animals.spawn_at("boar", vector.offset(g, 6, 0.5, 6), 1)
	T.check(boar, "山豬放得上去")
	local bp = boar.object:get_pos()
	island_animals.die(boar, island_animals.SPECIES.boar, "被獵")
	T.sleep(1)
	local pork = 0
	for _, o in ipairs(core.get_objects_inside_radius(bp, 4)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring:find("pork_raw", 1, true) then
			pork = pork + (tonumber(le.itemstring:match("%s(%d+)$")) or 1)
		end
	end
	T.check(pork >= 20 and pork <= 70, "一頭山豬的肉（" .. pork .. " 塊，一塊約 0.45 公斤）")

	-- 通則：每一種有一生的動物、每一種肉都查得到
	for id, sp in pairs(island_animals.SPECIES) do
		T.check(island_guide.lookup(sp.zh), "通則有：" .. sp.zh)
	end
	local pig = island_guide.lookup("豬")
	T.check(pig and pig:find("一胎", 1, true), "豬的條目講一胎幾隻：" .. tostring(pig))
	T.check(island_guide.lookup("烤豬肉"):find("生豬肉×1", 1, true), "查得到烤豬肉的做法")
	local st = T.actor(vector.offset(g, 0, 0, -4), { { name = "island_items:egg", count = 2 } })
	T.intent(st, { action = "eat", target = "雞蛋" }, 30)
	T.eq(T.count(st, "island_items:egg"), 1, "雞蛋能吃")
	T.remove(st)
	for _, a in ipairs({ hen, cock }) do
		if a.object:get_pos() then
			island_animals.die(a, def, "測試結束")
		end
	end
end)

-- ------------------------------------------------------------------
-- 養牲口（SPEC §3.6「養牲口」：餵、牽與拴、擠奶、抱窩）
-- ------------------------------------------------------------------
local function ground_count(pos, r, itemname)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and ItemStack(le.itemstring):get_name() == itemname then
			n = n + ItemStack(le.itemstring):get_count()
		end
	end
	return n
end

case("餵牲口：草料表每一列都對得上物種的食性；沒草的時候地上有稻草的牛不會瘦、雞不吃稻草", function()
	for name, f in pairs(island_animals.FODDER) do
		T.check(f.dm_kg > 0 and f.kind, name .. " 有乾物量和類別")
	end
	local buffalo, chicken = island_animals.SPECIES.buffalo.life, island_animals.SPECIES.chicken.life
	T.check(buffalo.feed.roughage and not chicken.feed.roughage, "牛吃粗料、雞不吃")
	T.check(chicken.feed.grain, "雞吃穀")

	local g = T.flat(-320, 240, 12)
	T.set_day(40)
	local cow = island_animals.spawn_at("buffalo", vector.offset(g, 0, 0.5, 0), 1)
	local hen = island_animals.spawn_at("chicken", vector.offset(g, 8, 0.5, 8), 1)
	cow._cond, hen._cond = 0.8, 0.8
	island_animals.tether(cow, cow.object:get_pos()) -- 拴著：走不開，測起來才知道牠吃的是哪一堆
	island_grass.barren = true
	-- 一頭 350 公斤的牛一天吃體重 2%＝7 公斤乾物；一捆稻草 2.79 公斤 → 一天約 2.5 捆
	core.add_item(vector.offset(g, 1, 0.5, 0), "island_items:rice_straw 30")
	core.add_item(vector.offset(g, 8, 0.5, 7), "island_items:rice_straw 5")
	T.sleep(1)
	T.pass_days(5)
	local left = ground_count(g, 3, "island_items:rice_straw")
	T.check(left < 30 and left >= 10, "五天吃掉十幾捆稻草（剩 " .. left .. " 捆）")
	T.check(cow._cond >= 0.75, "有稻草吃的牛沒有瘦（" .. cow._cond .. "）")
	T.eq(ground_count(vector.offset(g, 8, 0, 7), 2, "island_items:rice_straw"), 5, "雞身邊的稻草沒有少")
	T.check(hen._cond < 0.8, "沒草、沒穀的雞瘦了")
	-- 稻草吃完之後：拴著、沒草、沒人餵 → 一直瘦下去
	for _, o in ipairs(core.get_objects_inside_radius(g, 4)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			o:remove()
		end
	end
	T.pass_days(10)
	T.check(cow._cond < 0.6, "沒得吃的牛瘦了（" .. cow._cond .. "）")
	island_grass.barren = false
	cow.object:remove()
	hen.object:remove()
end)

case("牽與拴：要繩子；牽著的跟著人走；拴著的走不遠、快照看得到；放開拿回繩子；野的牽不了", function()
	local g = T.flat(-340, 280, 16)
	T.set_day(41)
	local goat = island_animals.spawn_at("goat", vector.offset(g, 3, 0.5, 0), 1)
	local st = T.actor(vector.offset(g, 0, 1, 0), {})
	T.sleep(1)
	T.eq(T.intent(st, { action = "lead", target = "山羊" }), "身上沒有繩子", "沒有繩子牽不了")
	st.held[#st.held + 1] = { name = "island_items:rope", count = 1 }
	local w = T.intent(st, { action = "lead", target = "山羊" }, 60)
	T.eq(w, "用繩子繫住了山羊，牽在手上", "牽起來")
	T.eq(T.count(st, "island_items:rope"), 0, "繩子在羊身上")
	T.eq(island_animals.led_by(st.id), goat, "世界記著是誰牽著")
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("手上用繩子牽著一隻山羊", 1, true), "身體欄看得到")
	T.eq(T.intent(st, { action = "lead", target = "山羊" }), "手上已經牽著山羊了", "一次只牽一隻")
	-- 走三十公尺：羊跟著
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 60)
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 60)
	T.sleep(2)
	local d = vector.distance(goat.object:get_pos(), st.obj:get_pos())
	T.check(d < 5, "羊跟在身邊（" .. d .. " 公尺）")
	-- 拴：身邊沒有立著的東西拴不了；立一根木柱就行
	T.eq(T.intent(st, { action = "lead", target = "拴起來" }), "身邊沒有立著、拴得住的東西", "沒東西可拴")
	local sp = vector.round(st.obj:get_pos())
	core.set_node(vector.offset(sp, 1, 0, 0), { name = "island_nodes:wooden_post" })
	w = T.intent(st, { action = "lead", target = "把羊拴在柱子上" }, 60)
	T.eq(w, "把山羊拴在旁邊的木柱上了", "拴住")
	T.eq(island_animals.rope_state(goat), "tether", "拴著")
	T.eq(island_animals.led_by(st.id), nil, "手上沒有牽著了")
	local tied = goat.object:get_pos()
	T.pass(6 * 3600, 120)
	T.check(vector.distance(goat.object:get_pos(), tied) <= island_animals.TETHER_M + 1.5, "六小時後還在繩長以內")
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("用繩子拴著", 1, true), "快照看得到拴著：" .. snap)
	-- 放開：繩子回到手上
	w = T.intent(st, { action = "lead", target = "放開山羊" }, 60)
	T.eq(w, "把山羊身上的繩子解下來，放開了", "放開")
	T.eq(T.count(st, "island_items:rope"), 1, "繩子拿回來了")
	T.eq(island_animals.rope_state(goat), nil, "羊身上沒有繩子")
	-- 野的牽不了
	local deer = island_animals.spawn_at("deer", vector.offset(sp, 6, 0.5, 6), 1)
	w = T.intent(st, { action = "lead", target = "梅花鹿" })
	T.check(w:find("不是養著的牲口", 1, true), "野生的牽不了：" .. w)
	-- 牲口死了，繩子掉在原地
	island_animals.lead(goat, st.id)
	local gp = goat.object:get_pos()
	island_animals.die(goat, island_animals.SPECIES.goat, "測試")
	T.sleep(1)
	T.eq(ground_count(gp, 3, "island_items:rope"), 1, "繩子掉在原地")
	deer.object:remove()
	core.remove_node(vector.offset(sp, 1, 0, 0))
	T.remove(st)
end)

case("擠奶：生過小的母牛才有奶；要空竹筒；一天兩公升、擠過要等；抱窩的母雞不下蛋", function()
	local g = T.flat(-360, 320, 12)
	T.set_day(50)
	local cow = island_animals.spawn_at("buffalo", vector.offset(g, 2, 0.5, 0), 1)
	local st = T.actor(vector.offset(g, 0, 1, 0), {})
	T.sleep(1)
	cow._cond = 1
	T.eq(island_animals.milk_ready(cow), 0, "沒生過的沒有奶")
	local w = T.intent(st, { action = "gather", target = "牛奶" })
	T.check(w:find("沒有", 1, true), "沒有奶可擠：" .. w)
	-- 生了小的：從這一天起有奶
	local calf = island_animals.birth(cow, island_animals.SPECIES.buffalo)
	T.check(calf and cow._milk_until, "生了小牛，母牛開始有奶")
	T.pass_days(1)
	cow._cond = 1
	T.check(math.abs(island_animals.milk_ready(cow) - 2) < 0.2, "一天漲兩公升（" .. island_animals.milk_ready(cow) .. "）")
	w = T.intent(st, { action = "gather", target = "牛奶" }, 120)
	T.eq(w, "身上沒有空的竹筒可以裝奶，沒有擠", "沒有竹筒")
	st.held[#st.held + 1] = { name = "island_items:bamboo_tube_empty", count = 3 }
	w = T.intent(st, { action = "gather", target = "牛奶" }, 120)
	T.check(w:find("裝滿了 2 個竹筒", 1, true) or w:find("裝滿了 1 個竹筒", 1, true), "擠奶：" .. w)
	T.check(T.count(st, "island_items:bamboo_tube_buffalo_milk") >= 1, "牛奶入手")
	T.check(island_animals.milk_ready(cow) < 0.3, "剛擠過，乳房是空的")
	-- 泌乳期過了就沒有
	cow._milk_until = island_clock.now() / 86400 - 1
	T.eq(island_animals.milk_ready(cow), 0, "過了泌乳期沒有奶")

	-- 抱窩：懷著（孵蛋）的母雞不下蛋
	local hen = island_animals.spawn_at("chicken", vector.offset(g, -6, 0.5, -6), 1)
	hen._cond = 1
	hen._due = island_clock.now() / 86400 + 400 -- 一直抱著
	local hp = hen.object:get_pos()
	T.pass_days(120)
	T.eq(ground_count(hp, 50, "island_items:egg"), 0, "抱窩的一百二十天一顆蛋都沒下")
	cow.object:remove()
	hen.object:remove()
	if calf.object:get_pos() then
		calf.object:remove()
	end
	T.remove(st)
end)
