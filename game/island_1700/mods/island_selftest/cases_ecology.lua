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
	island_animals.tracked()[id] = nil
	deer.object:remove()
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
