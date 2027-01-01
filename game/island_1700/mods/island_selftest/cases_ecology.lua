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

case("鹿的生死：沒草吃會變瘦、四十天餓死、每一頭都留下屍體、屍體上的肉比壯的少", function()
	T.set_day(900)
	local deer = T.wait(function() return deer_list()[1] end, 60, "有鹿")
	local n0 = #deer_list()
	-- 鹿散在全島，死的地方之後會卸載；在放屍體的那一刻記下來
	local placed, place = {}, island_carcass.place
	island_carcass.place = function(pos, rec)
		local at = place(pos, rec)
		if rec.sp == "deer" then -- 沒草的時候別種動物也在死，這裡只看鹿
			placed[#placed + 1] = { at = at, rec = rec }
		end
		return at
	end
	for _, le in ipairs(deer_list()) do
		le._cond, le._life_h = 1, island_clock.now() / 3600
	end
	island_grass.barren = true
	T.pass_days(20)
	T.check(deer.object:get_pos(), "二十天沒吃：還活著")
	T.check(deer._cond < 0.6 and deer._cond > 0.3, "瘦了一半（" .. deer._cond .. "）")
	T.pass_days(25)
	island_carcass.place = place
	T.eq(#deer_list(), 0, "四十五天沒吃：全餓死")
	island_grass.barren = false
	T.check(#placed >= n0, "死掉的每一頭鹿都留下屍體（" .. #placed .. " 具，開始時 " .. n0 .. " 隻）")
	for _, c in ipairs(placed) do
		T.check(c.at, "屍體放在世界裡了")
		T.check(c.rec.cause == "餓死" or c.rec.cause == "老死", "死因記在屍體上：" .. tostring(c.rec.cause))
		T.check(c.rec.meat_total >= 1 and c.rec.meat_total <= 38, "餓死的鹿肉少（" .. c.rec.meat_total .. " 塊；壯的母鹿 50 塊）")
		T.eq(c.rec.meat_left, c.rec.meat_total, "肉都還在屍體上")
	end
	core.log("action", ("[selftest] 　全島沒草 45 天：%d 隻鹿全數餓死"):format(n0))
end)

case("家畜與野獸：船上帶來的雞在貨箱旁、母雞下蛋、山豬死了肉在屍體上不掉在地上、通則查得到", function()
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

	-- 山豬：死了肉不會自己掉出來，都在屍體上；數量跟體重有關（跟原本打倒就掉的算法一樣）
	local boar = island_animals.spawn_at("boar", vector.offset(g, 6, 0.5, 6), 1)
	T.check(boar, "山豬放得上去")
	local bp = boar.object:get_pos()
	island_animals.die(boar, island_animals.SPECIES.boar, "被獵")
	T.sleep(1)
	for _, o in ipairs(core.get_objects_inside_radius(bp, 4)) do
		local le = o:get_luaentity()
		T.check(not (le and le.name == "__builtin:item" and le.itemstring:find("pork_raw", 1, true)), "地上沒有掉出來的豬肉")
	end
	local body = island_carcass.near(bp, 4)[1]
	T.check(body and body.rec.sp == "boar", "原地留下山豬的屍體")
	local pork = body.rec.meat_total
	T.check(pork >= 20 and pork <= 70, "一頭山豬的肉（" .. pork .. " 塊，一塊約 0.45 公斤）")
	T.eq(body.rec.meat_item, "island_items:pork_raw", "是豬肉")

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
			island_animals.remove(a)
		end
	end
end)

case("屍體：被打死、餓死、老死都在原地留下屍體，肉不掉在地上；老鼠也留；魚群不留；掉進深水沉底；資料跟著那一格存著", function()
	local g = T.flat(-340, 140, 14)
	T.set_day(30)
	local function bodies(sp)
		local list = {}
		for _, c in ipairs(island_carcass.near(g, 14)) do
			if c.rec.sp == sp then
				list[#list + 1] = c
			end
		end
		return list
	end
	local function one(sp, cause)
		local list = T.wait(function()
			local l = bodies(sp)
			return #l > 0 and l
		end, 30, sp .. " 的屍體")
		T.eq(#list, 1, sp .. "：一具")
		T.eq(list[1].rec.cause, cause, sp .. " 的死因記在屍體上")
		T.eq(list[1].stage.id, "fresh", "剛死是新鮮的")
		return list[1]
	end
	-- 被打死：真的走受擊那條路
	local goat = island_animals.spawn_at("goat", vector.offset(g, 4, 0.5, 0), 1)
	local kg, item, meat = island_animals.body_of(goat, island_animals.SPECIES.goat)
	local dead
	for _ = 1, 20 do
		dead = island_animals.hurt(goat.object, 1)
		if dead then
			break
		end
	end
	T.check(dead, "山羊被打倒了")
	local c = one("goat", "被獵殺")
	T.check(vector.distance(c.pos, vector.offset(g, 4, 0, 0)) < 3, "就在牠倒下的地方")
	T.eq(c.rec.meat_total, meat, "肉的塊數跟原本打倒就掉的算法一樣（" .. meat .. " 塊）")
	T.eq(c.rec.meat_item, item, "是羊肉")
	T.check(math.abs(c.rec.kg - kg) < 1e-6, "體重記著")
	T.eq(c.rec.hide, "island_items:hide_medium", "皮還在身上")
	-- 老死：真的走一生的結算
	local pig = island_animals.spawn_at("pig", vector.offset(g, -4, 0.5, 0), 1)
	pig._born = island_clock.now() / 86400 - island_animals.SPECIES.pig.life.max_age_days - 1
	pig._life_h = island_clock.now() / 3600 - 1.01
	one("pig", "老死")
	-- 餓死
	local muntjac = island_animals.spawn_at("muntjac", vector.offset(g, 0, 0.5, 4), 1)
	local mdef = island_animals.SPECIES.muntjac
	muntjac._cond = 1
	local _, _, fat = island_animals.body_of(muntjac, mdef)
	muntjac._cond = 1e-6
	local _, _, lean = island_animals.body_of(muntjac, mdef)
	island_grass.barren = true
	muntjac._life_h = island_clock.now() / 3600 - 1.01
	local starved = one("muntjac", "餓死")
	island_grass.barren = false
	T.eq(starved.rec.meat_total, lean, "餓死的山羌屍體上的肉照瘦的算（" .. lean .. " 塊）")
	T.check(lean < fat, "比壯的少（壯的 " .. fat .. " 塊）")
	-- 外觀級的小動物：一樣留下屍體，上面沒有成塊的肉
	local rat = island_animals.spawn_at("rat", vector.offset(g, 0, 0.5, -4), 1)
	T.check(island_animals.hurt(rat.object, 99), "老鼠打死了")
	local r = one("rat", "被獵殺")
	T.eq(r.rec.meat_total, 0, "老鼠沒有肉的資料")
	T.eq(r.rec.hide, nil, "也沒有皮")
	-- 地上沒有任何掉出來的肉
	T.sleep(1)
	for _, o in ipairs(core.get_objects_inside_radius(g, 14)) do
		local le = o:get_luaentity()
		T.check(not (le and le.name == "__builtin:item" and le.itemstring:find("_raw", 1, true)),
			"地上沒有掉出來的肉：" .. tostring(le and le.itemstring))
	end
	-- 魚群是一群，不是一具身體
	local school = island_animals.spawn_at("fish", vector.offset(g, 6, 0.5, 6), 1)
	island_animals.die(school, island_animals.SPECIES.fish, "測試")
	T.sleep(1)
	T.eq(#bodies("fish"), 0, "魚群不留屍體")
	-- 資料在那一格上（跟著世界存檔）：序列化再讀回來一樣
	local raw = core.get_meta(c.pos):get_string(island_carcass.GROUP)
	T.check(raw ~= "", "屍體的資料存在節點上")
	local back = core.deserialize(raw)
	T.check(back.sp == "goat" and back.meat_left == meat and back.t == c.rec.t, "讀回來是同一具")
	-- 掉進深水沉到水底，岸上看不到
	for dy = -3, -1 do
		core.set_node(vector.offset(g, -8, dy, -8), { name = "island_nodes:water_source" })
	end
	local sunk = island_carcass.place(vector.offset(g, -8, -0.5, -8),
		island_carcass.new("deer", "梅花鹿", 50, "island_items:venison_raw", 50, true, "測試", island_clock.now()))
	T.eq(sunk.y, g.y - 3, "沉到水底")
	T.check(island_carcass.under_water(sunk), "上面有水蓋著")
	for _, list in ipairs({ island_actors.carcasses_near(g, 14) }) do
		for _, x in ipairs(list) do
			T.check(x.rec.sp ~= "deer", "水面下的不算看得到的屍體")
		end
	end
end)
