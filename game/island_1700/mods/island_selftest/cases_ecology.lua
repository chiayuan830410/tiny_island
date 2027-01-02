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
	local back = island_animals.restore(rec) -- 不經 T.animal：要測的就是讀檔放回來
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
	local buck = T.animal("deer", vector.offset(mp, 2, 0.5, 0), { id = 90001,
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
	-- 過六十天之後還要在這塊地上放山豬、山羌；雞會走開，不能靠牠們鎖著這塊地
	local g = T.keep(T.flat(-300, 200, 16))
	T.set_day(1)
	-- 船貨裡的牲口：一母一公
	local hen = T.animal("chicken", vector.offset(g, 2, 0.5, 0))
	local cock = T.animal("chicken", vector.offset(g, -2, 0.5, 0), { k = 2 })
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
	local boar = T.animal("boar", vector.offset(g, 6, 0.5, 6))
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

	-- 山羌：成年母的、身體狀況滿，肉＝去內臟重 6.8 公斤 × 0.6 ÷ 0.45 ≈ 9 塊（SPEC 附錄 C）
	local mj = T.animal("muntjac", vector.offset(g, -6, 0.5, 6))
	T.check(mj, "山羌放得上去")
	local mdef = island_animals.SPECIES.muntjac
	mj._sex = "f"
	mj._born = island_clock.now() / 86400 - mdef.life.maturity_days - 1
	mj._cond = 1
	local mp = mj.object:get_pos()
	island_animals.die(mj, mdef, "被獵")
	T.sleep(1)
	-- 肉在屍體上，不掉在地上（SPEC §3.6 屍體；跟上面的山豬同一個看法）
	local mbody
	for _, c in ipairs(island_carcass.near(mp, 4)) do
		mbody = mbody or (c.rec.sp == "muntjac" and c)
	end
	T.check(mbody, "原地留下山羌的屍體")
	T.eq(mbody.rec.meat_item, "island_items:muntjac_meat_raw", "是山羌肉")
	T.eq(mbody.rec.meat_total, 9, "一頭成年母山羌的肉（塊）")

	-- 通則：每一種有一生的動物、每一種肉都查得到
	for id, sp in pairs(island_animals.SPECIES) do
		T.check(island_guide.lookup(sp.zh), "通則有：" .. sp.zh)
	end
	local pig = island_guide.lookup("豬")
	T.check(pig and pig:find("一胎", 1, true), "豬的條目講一胎幾隻：" .. tostring(pig))
	T.check(island_guide.lookup("烤豬肉"):find("生豬肉×1", 1, true), "查得到烤豬肉的做法")
	local st = T.actor(vector.offset(g, 0, 0, -4), { { name = "island_items:egg", count = 2 } })
	T.act(st, { action = "eat", target = T.item(st, "island_items:egg") }, 30)
	T.eq(T.count(st, "island_items:egg"), 1, "雞蛋能吃")
	T.remove(st)
	for _, a in ipairs({ hen, cock }) do
		if a.object:get_pos() then
			island_animals.remove(a)
		end
	end
end)

case("屍體：被打死、餓死、老死都在原地留下屍體，肉不掉在地上；老鼠也留；魚群不留；掉進深水沉底；資料跟著那一格存著", function()
	-- 整個案例沒有人站著；動物一隻一隻死，最後一隻死了就沒有誰鎖著這塊地，後面還要在這裡放魚、讀屍體的資料
	local g = T.keep(T.flat(-340, 140, 14))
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
	local goat = T.animal("goat", vector.offset(g, 4, 0.5, 0))
	local kg, item, meat = island_animals.carcass_of(goat, island_animals.SPECIES.goat)
	-- 受傷模型（SPEC §4.1）：拿斧頭一下一下砍到當場死為止（打中哪裡用固定的數輪著給）
	local AXE = island_items.strike_props("island_items:axe")
	local function strike_dead(le)
		for i = 1, 60 do
			if island_animals.hurt(le.object, AXE, (i * 0.37) % 1, (i * 0.61) % 1, (i * 0.13) % 1) then
				return true
			end
		end
		return false
	end
	local dead = strike_dead(goat)
	T.check(dead, "山羊被打倒了")
	local c = one("goat", "被獵殺")
	T.check(vector.distance(c.pos, vector.offset(g, 4, 0, 0)) < 3, "就在牠倒下的地方")
	T.eq(c.rec.meat_total, meat, "肉的塊數跟原本打倒就掉的算法一樣（" .. meat .. " 塊）")
	T.eq(c.rec.meat_item, item, "是羊肉")
	T.check(math.abs(c.rec.kg - kg) < 1e-6, "體重記著")
	T.eq(c.rec.hide, "island_items:hide_medium", "皮還在身上")
	-- 老死：真的走一生的結算
	local pig = T.animal("pig", vector.offset(g, -4, 0.5, 0))
	pig._born = island_clock.now() / 86400 - island_animals.SPECIES.pig.life.max_age_days - 1
	pig._life_h = island_clock.now() / 3600 - 1.01
	one("pig", "老死")
	-- 餓死
	local muntjac = T.animal("muntjac", vector.offset(g, 0, 0.5, 4))
	local mdef = island_animals.SPECIES.muntjac
	muntjac._cond = 1
	local _, _, fat = island_animals.carcass_of(muntjac, mdef)
	muntjac._cond = 1e-6
	local _, _, lean = island_animals.carcass_of(muntjac, mdef)
	island_grass.barren = true
	muntjac._life_h = island_clock.now() / 3600 - 1.01
	local starved = one("muntjac", "餓死")
	island_grass.barren = false
	T.eq(starved.rec.meat_total, lean, "餓死的山羌屍體上的肉照瘦的算（" .. lean .. " 塊）")
	T.check(lean < fat, "比壯的少（壯的 " .. fat .. " 塊）")
	-- 外觀級的小動物：一樣留下屍體，上面沒有成塊的肉
	local rat = T.animal("rat", vector.offset(g, 0, 0.5, -4))
	T.check(strike_dead(rat), "老鼠打死了")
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
	local school = T.animal("fish", vector.offset(g, 6, 0.5, 6))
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

case("動物的長相：每種都有自己的模型與貼圖、公母幼體照資料切換、換模型不動走路的規則", function()
	local SP, SIZES = island_animals.SPECIES, island_animals.MODEL_SIZES
	local mp = core.get_modpath("island_animals")
	local function exists(path)
		local f = io.open(path, "rb")
		if f then
			f:close()
		end
		return f ~= nil
	end
	-- 每一種：用到的每個模型都有 .glb、有貼圖、有實際大小，而且沒有別的物種在用
	local owner, kinds = {}, 0
	for sp, def in pairs(SP) do
		kinds = kinds + 1
		local models = island_animals.models_of(sp)
		T.check(#models >= 1, def.zh .. " 有模型")
		for _, model in ipairs(models) do
			T.check(not owner[model], ("%s 的模型 %s 沒有跟 %s 共用"):format(def.zh, model, tostring(owner[model])))
			owner[model] = def.zh
			T.check(exists(mp .. "/models/island_" .. model .. ".glb"), def.zh .. " 的模型檔在：" .. model)
			T.check(exists(mp .. "/textures/island_" .. model .. ".png"), def.zh .. " 的貼圖檔在：" .. model)
			local size = SIZES[model]
			T.check(size and size.height > 0 and size.length > 0 and size.width > 0, def.zh .. " 的模型有實際大小：" .. model)
		end
		local props = core.registered_entities["island_animals:" .. sp].initial_properties
		local first = def.look.all or def.look.f
		T.eq(props.mesh, "island_" .. first .. ".glb", def.zh .. " 登記的模型")
		T.eq(props.textures[1], "island_" .. first .. ".png", def.zh .. " 登記的貼圖")
		T.eq(props.physical, false, def.zh .. " 的位置不交給引擎的碰撞")
	end
	T.check(kinds >= 15, "物種都在（" .. kinds .. " 種）")

	-- 公母、幼體照資料切換
	local look = island_animals.look_of
	T.eq(look(SP.deer, "m", 3 * 365), "deer_stag", "成年公鹿有角")
	T.eq(look(SP.deer, "f", 3 * 365), "deer_doe", "母鹿沒有角")
	T.eq(look(SP.deer, "m", 200), "deer_doe", "沒成年的公鹿還沒有角")
	T.eq(look(SP.boar, "m", 30), "boar_piglet", "一個月大的山豬有條紋")
	T.eq(look(SP.boar, "m", 120), "boar_f", "條紋退了、還沒成年的公山豬沒有獠牙")
	T.eq(look(SP.boar, "m", 400), "boar_m", "成年公山豬有獠牙")
	T.eq(look(SP.chicken, "m", 200), "rooster", "公雞")
	T.eq(look(SP.chicken, "f", 200), "hen", "母雞")
	T.eq(look(SP.buffalo, "m", 100), "buffalo_calf", "小牛沒有角")
	T.eq(look(SP.bird, nil, 0), "bird", "不分公母的")

	-- 放進世界裡：初生的小、成年公的用公的模型、照原尺寸
	local g = T.flat(-300, 230, 12)
	T.set_day(5)
	local today = island_clock.now() / DAY
	local fawn = T.animal("deer", vector.offset(g, 2, 0.5, 0), { id = 90101, home = g,
		sex = "m", born = today - 1, cond = 0.8, life_h = today * 24 })
	local stag = T.animal("deer", vector.offset(g, -2, 0.5, 0), { id = 90102, home = g,
		sex = "m", born = today - 4 * 365, cond = 0.8, life_h = today * 24 })
	local doe = T.animal("deer", vector.offset(g, 0, 0.5, 3), { id = 90103, home = g,
		sex = "f", born = today - 4 * 365, cond = 0.8, life_h = today * 24 })
	T.check(fawn and stag and doe, "鹿放得上去")
	local fp, sp_, dp = fawn.object:get_properties(), stag.object:get_properties(), doe.object:get_properties()
	T.eq(fp.mesh, "island_deer_doe.glb", "小公鹿用沒有角的模型")
	T.eq(sp_.mesh, "island_deer_stag.glb", "成年公鹿用有角的模型")
	T.eq(sp_.textures[1], "island_deer_stag.png", "貼圖跟著模型換")
	T.eq(dp.mesh, "island_deer_doe.glb", "母鹿用沒有角的模型")
	T.check(math.abs(sp_.visual_size.y - 1) < 0.01, "成年公鹿照模型原尺寸（" .. sp_.visual_size.y .. "）")
	T.check(math.abs(dp.visual_size.y - 1) < 0.01, "成年母鹿照模型原尺寸（" .. dp.visual_size.y .. "）")
	T.check(fp.visual_size.y < 0.6, "初生的小鹿比成體小得多（" .. fp.visual_size.y .. "）")
	T.check(fp.collisionbox[5] < dp.collisionbox[5], "點選框跟著個體的大小")
	T.check(math.abs(sp_.collisionbox[5] - SIZES.deer_stag.height) < 0.01, "點選框的高＝模型的高")
	for _, le in ipairs({ fawn, stag, doe }) do
		island_animals.remove(le)
	end

	-- 停著與在動換姿勢（鳥、狐蝠）
	T.eq(SP.bird.look.rest, "bird_perch", "鳥有停棲的姿勢")
	T.eq(SP.bat.look.rest, "bat_roost", "狐蝠有倒掛的姿勢")
	local bird = T.animal("bird", vector.offset(g, 0, 6, 0))
	T.wait(function() return bird.object:get_properties().mesh == "island_bird_perch.glb" end, 20, "鳥停著的時候是收翅的樣子")
	island_animals.remove(bird)
end)

case("動物的動畫：在動的時候播、走得快擺得快、停下來就關掉；只是外觀，不動位置", function()
	local SP, SIZES = island_animals.SPECIES, island_animals.MODEL_SIZES
	local gait = island_animals.gait
	-- 每一種在動的那個模型都有動畫；同一種的模型動畫段一樣（長大、換公母時不用重播）
	for sp, def in pairs(SP) do
		local moving = {}
		for _, key in ipairs({ "all", "f", "m", "young" }) do
			if def.look[key] then
				moving[#moving + 1] = def.look[key]
			end
		end
		local first = SIZES[moving[1]].motion
		T.check(first and #first.tracks >= 1, def.zh .. " 在動的樣子有動畫")
		for _, model in ipairs(moving) do
			T.eq(table.concat(SIZES[model].motion.tracks, ","), table.concat(first.tracks, ","), def.zh .. " 的 " .. model .. " 動畫段跟同種的一樣")
		end
		if def.look.rest then
			T.eq(SIZES[def.look.rest].motion, nil, def.zh .. " 停著的姿勢不動")
		end
	end
	-- 用腳走的：閒晃是走、逃跑是跑，跑的時候一秒的步數比較多；幼獸（縮小）步子小、步數多
	local walk_t, walk_hz = gait("deer_doe", SP.deer.wander)
	local run_t, run_hz = gait("deer_doe", SP.deer.flee_speed)
	T.eq(walk_t, "walk", "梅花鹿閒晃用走的")
	T.eq(run_t, "run", "梅花鹿逃跑用跑的")
	T.check(run_hz > walk_hz, ("跑得快擺得快（%.2f > %.2f 步／秒）"):format(run_hz, walk_hz))
	local _, fawn_hz = gait("deer_doe", SP.deer.wander, 0.5)
	T.check(fawn_hz > walk_hz, "小鹿同樣的速度步子比較碎")
	T.eq(gait("deer_doe", 0), nil, "沒在動就沒有動畫")
	T.eq(gait("bird", SP.bird.wander), "fly", "鳥飛的時候拍翅")
	T.eq(gait("fish", SP.fish.wander), "swim", "魚游的時候擺尾")
	local _, slow = gait("snake", 0.2)
	local _, fast = gait("snake", 0.4)
	T.check(fast > slow, "蛇爬得快扭得快")
	for sp in pairs(SP) do
		local _, hz = gait(SP[sp].look.all or SP[sp].look.f, math.max(SP[sp].wander, SP[sp].flee_speed))
		T.check(hz and hz > 0 and hz <= 6, SP[sp].zh .. " 最快的時候一秒不超過 6 個週期（" .. tostring(hz) .. "）")
	end

	-- 放進世界：在動的時候動畫開著、停下來關掉，位置一點都沒被動到
	local g = T.flat(-300, 290, 8)
	T.set_day(5)
	local today = island_clock.now() / DAY
	local deer = T.animal("deer", vector.offset(g, 0, 0.5, 0), { id = 90201, home = g,
		sex = "f", born = today - 4 * 365, cond = 0.8, life_h = today * 24 })
	T.check(deer, "鹿放得上去")
	local before = deer.object:get_pos()
	deer._going, deer._pace = { x = 1, y = 0, z = 0 }, SP.deer.wander
	island_animals.show_motion(deer)
	local anims = deer.object:get_animations()
	T.check(anims.walk and anims.walk.speed > 0, "走動的時候播走路的那一段")
	deer._pace = SP.deer.flee_speed
	island_animals.show_motion(deer)
	anims = deer.object:get_animations()
	T.check(anims.run and not anims.walk, "逃跑的時候換成跑的那一段")
	deer._going = nil
	island_animals.show_motion(deer)
	T.eq(next(deer.object:get_animations()), nil, "停下來就關掉")
	T.check(vector.equals(deer.object:get_pos(), before), "開關動畫不動牠的位置")
	island_animals.remove(deer)

	-- 鳥：飛的時候換張翅的模型並拍翅，停下來先關掉動畫再換收翅的模型
	local bird = T.animal("bird", vector.offset(g, 0, 6, 0))
	bird._going, bird._pace = { x = 1, y = 0, z = 0 }, SP.bird.wander
	island_animals.show_motion(bird)
	T.eq(bird.object:get_properties().mesh, "island_bird.glb", "鳥飛的時候張翅")
	T.check(bird.object:get_animations().fly, "鳥飛的時候拍翅")
	bird._going = nil
	island_animals.show_motion(bird)
	T.eq(bird.object:get_properties().mesh, "island_bird_perch.glb", "停下來收翅")
	T.eq(next(bird.object:get_animations()), nil, "停著不拍翅")
	island_animals.remove(bird)
end)

case("動物走動時身體佔多高跟著模型：小動物爬得上高出水面一格的岸、貼著水面的東西擋不住蜥蜴與蛇", function()
	local SP, SIZES = island_animals.SPECIES, island_animals.MODEL_SIZES
	-- 身體佔多高＝成體模型的高度（公母不同取高的）；游水時八成在水面下
	local want = { deer = "deer_stag", boar = "boar_m", muntjac = "muntjac_buck", chicken = "rooster", pig = "pig",
		goat = "goat_billy", buffalo = "buffalo", bird = "bird", rat = "rat", lizard = "lizard", snake = "snake",
		crab = "crab", fish = "fish", seafish = "seafish", bat = "bat" }
	local rows = {}
	for sp, model in pairs(want) do
		local mv = island_animals.move_of(sp)
		T.eq(mv.height, SIZES[model].height, SP[sp].zh .. " 身體佔的高度＝模型 " .. model .. " 的高度")
		T.check(math.abs(mv.float - mv.height * 0.8) < 1e-9, SP[sp].zh .. " 游水時八成在水面下")
		T.eq(island_animals.climb_of(sp), sp == "deer" and 2.3 or 1.1, SP[sp].zh .. " 跨得過的高度")
		rows[sp] = mv.height > 1 and 2 or 1
	end
	-- 站在地上佔幾格高沒有變：鹿、水牛兩格，其餘一格（籬笆、屋簷下過不過得去照舊）
	for sp, n in pairs(rows) do
		T.eq(n, (sp == "deer" or sp == "buffalo") and 2 or 1, SP[sp].zh .. " 站著佔幾格高")
	end

	-- 一格深的水池，旁邊的岸高出水面一格
	local g = T.flat(-300, 260, 8)
	local pool = vector.offset(g, 3, -1, 0)
	core.set_node(pool, { name = "island_nodes:water_source" })
	core.set_node(vector.offset(g, 4, 0, 0), { name = "island_nodes:dirt" })
	local surf_top = pool.y + 0.5
	local function out_of_water(sp)
		local mv = island_animals.move_of(sp)
		local fy = island_move.stand(pool.x, pool.z, g.y, mv)
		T.check(fy, SP[sp].zh .. " 進得了水池")
		-- 浮著；吃水比池子深的（鹿、水牛）踩著池底站著
		T.check(math.abs(fy - math.max(surf_top - mv.float, surf_top - 1)) < 0.01, SP[sp].zh .. " 在水裡的高度（腳在 " .. fy .. "）")
		return island_move.stand(pool.x + 1, pool.z, fy, mv)
	end
	for _, sp in ipairs({ "rat", "lizard", "snake" }) do
		T.eq(out_of_water(sp), g.y + 0.5, SP[sp].zh .. " 身體小、浮得高：爬得上高出水面一格的岸")
	end
	for _, sp in ipairs({ "crab", "chicken", "muntjac", "goat", "pig", "boar", "buffalo" }) do
		T.eq(out_of_water(sp), nil, SP[sp].zh .. " 吃水深：爬不上高出水面一格的岸")
	end
	T.eq(out_of_water("deer"), g.y + 0.5, "梅花鹿跨得高，照樣上得去")

	-- 水面正上方貼著一塊實心的東西：蜥蜴與蛇幾乎整隻在水面下，鑽得過去；其他的頭會撞到
	local low = vector.offset(g, -3, -1, 0)
	core.set_node(low, { name = "island_nodes:water_source" })
	core.set_node(vector.offset(low, 0, 1, 0), { name = "island_nodes:dirt" })
	local function under(sp)
		local mv = island_animals.move_of(sp)
		local fy = island_move.stand(low.x, low.z, surf_top - mv.float, mv)
		return fy ~= nil and fy < surf_top -- 還在水裡＝從底下過；爬到那塊東西上面不算
	end
	for _, sp in ipairs({ "lizard", "snake" }) do
		T.check(under(sp), SP[sp].zh .. " 鑽得過貼著水面的東西底下")
	end
	for _, sp in ipairs({ "rat", "crab", "chicken", "pig" }) do
		T.eq(under(sp), false, SP[sp].zh .. " 鑽不過貼著水面的東西底下")
	end
end)

-- ------------------------------------------------------------------ 清單定案新增的物種（SPEC §3.6、附錄 C）
-- 【這一段寫了還沒在引擎裡跑過】

local function put(sp, pos, sex, age_days, extra)
	local today = island_clock.now() / DAY
	local rec = { home = pos, sex = sex, born = today - age_days, cond = 0.8, life_h = today * 24 }
	for k, v in pairs(extra or {}) do
		rec[k] = v
	end
	return T.animal(sp, vector.offset(pos, 0, 0.5, 0), rec)
end

case("新物種：資料齊全、叫法、模型、黑熊五個位置、洄游的季節外不在", function()
	local SP, SIZES = island_animals.SPECIES, island_animals.MODEL_SIZES
	local zh = { bear = "黑熊", leopardcat = "石虎", pangolin = "穿山甲", hare = "野兔", myna = "八哥", frog = "蛙",
		bee = "野蜂", shorecrab = "螃蟹", dog = "狗", cat = "貓", horse = "馬", cattle = "黃牛", turtle = "海龜",
		puffer = "河豚", squid = "鎖管", dolphin = "海豚", flyingfish = "飛魚", eel = "鰻", shrimp = "溪蝦" }
	for sp, name in pairs(zh) do
		T.check(SP[sp], "有這個物種：" .. sp)
		T.eq(SP[sp].zh, name, sp .. " 的叫法")
		T.eq(island_animals.zh_of("island_animals:" .. sp), name, sp .. " 的實體名認得")
		T.check(island_guide.lookup(name), "通則有：" .. name)
	end
	-- 有一生的八種：整張表的欄位都有
	for _, sp in ipairs({ "bear", "leopardcat", "pangolin", "hare", "dog", "cat", "horse", "cattle" }) do
		local life = SP[sp].life
		T.check(life and life.adult_kg.f > 0 and life.adult_kg.m > 0 and life.fawn_kg > 0 and life.maturity_days > 0
			and life.gestation_days > 0 and life.litter >= 1 and life.max_age_days > 0, sp .. " 的一生資料齊全")
	end
	for _, sp in ipairs({ "bear", "leopardcat", "pangolin", "dog", "cat" }) do
		T.eq(SP[sp].life.feed, "none", sp .. " 的食物還沒由世界結算")
	end
	T.eq(SP.pangolin.look.pose, "pangolin_ball", "穿山甲有蜷起來的模型")
	T.eq(SIZES.pangolin_ball.motion, nil, "蜷起來的不動")
	T.eq(SP.myna.look.rest, "myna_perch", "八哥有停棲的姿勢")
	T.eq(island_animals.look_of(SP.cattle, "m", 3 * 365), "cattle_bull", "成年公黃牛有肩峰")
	T.eq(island_animals.look_of(SP.cattle, "f", 3 * 365), "cattle_cow", "母黃牛")
	-- 黑熊：五隻，四隻四向對稱、離島心一樣遠，東西母、南北公；第五隻在火口緣
	local spots = SP.bear.spots
	T.eq(SP.bear.count, 5, "黑熊五隻")
	T.eq(#spots, 5, "五個固定的位置")
	local seen, sexes = {}, { ew = "", ns = "" }
	for k = 1, 4 do
		local s = spots[k]
		T.eq(math.abs(s.x) + math.abs(s.z), 110, "第 " .. k .. " 隻離島心 110 m")
		T.check(s.x == 0 or s.z == 0, "在正東西南北")
		seen[s.x .. "," .. s.z] = true
		local axis = s.x ~= 0 and "ew" or "ns"
		sexes[axis] = sexes[axis] .. s.sex
	end
	T.check(seen["110,0"] and seen["-110,0"] and seen["0,110"] and seen["0,-110"], "四個方向各一隻")
	T.eq(sexes.ew, "ff", "東西兩隻母的")
	T.eq(sexes.ns, "mm", "南北兩隻公的")
	T.check(math.sqrt(spots[5].x ^ 2 + spots[5].z ^ 2) < 80, "第五隻在島心旁")
	-- 開局放出來的熊真的在那裡
	T.ground(110, 0)
	T.wait(function()
		for _, le in pairs(island_animals.tracked()) do
			if le._sp == "bear" then
				return true
			end
		end
	end, 60, "東邊稜線上有熊")
	-- 洄游：飛魚只在 season_doy 那段日子在
	T.ground(520, 0)
	local w = SP.flyingfish.season_doy
	local function go_doy(doy) -- 往後撥到下一個「一年裡的第 doy 天」
		local ahead = (doy - island_clock.doy_of(island_clock.day())) % 365
		island_clock.advance((ahead == 0 and 365 or ahead) * DAY)
	end
	go_doy(w[1] + 10)
	local fish = T.animal("flyingfish", vector.new(520, 0, 0))
	T.wait(function() return island_animals.describe(fish) end, 20, "季節裡看得到飛魚")
	T.eq(island_animals.describe(fish):sub(1, #"一群飛魚"), "一群飛魚", "飛魚論群")
	go_doy(w[2] + 30)
	T.eq(island_animals.describe(fish), nil, "季節外快照不列")
	T.wait(function() return fish.object:get_properties().is_visible == false end, 20, "季節外看不到")
	island_animals.remove(fish)
end)

case("黑熊：平常避開人；人突然出現在身邊、母熊帶小熊、被打傷才撲人；一陣就走；被抓咬會流血", function()
	local at = island_animals.SPECIES.bear.attack
	local g = T.flat(-250, -230, 30)
	T.set_day(400)
	-- 隔 12 m：不撲（15 m 內有人是走開）
	local bear = put("bear", g, "m", 6 * 365)
	local st = T.actor(vector.offset(g, 12, 0, 0))
	T.sleep(3)
	T.eq(bear._fight, nil, "十幾公尺外的人不會被撲")
	T.eq(island_body.blood_frac(st.body), 0, "人沒事")
	T.eq(bear._calm_until, nil, "這段時間裡一次也沒撲過")
	T.remove(st)
	-- 一陣只有幾模擬秒（bout_s），測試平常的倍速下伺服器一步就過完了，等不到「正在撲」的那一刻：
	-- 要看過程的這幾段放慢到 1/20 倍速。人先放在熊不理會的遠處、再搬到牠身邊（「突然出現」），
	-- 不然等人站穩的那一兩秒裡牠已經撲完了
	local FAR_M = 24
	local function appear(animal, d, young)
		local who = T.actor(vector.offset(g, FAR_M, 0, 0))
		T.speed("1/20")
		-- 等人站穩的這段時間牠們照規則避開人走開了（放出來就站住，不閒晃；躲人照樣躲）：
		-- 搬回原位，量的才是寫好的那個距離
		for i, le in ipairs({ animal, young }) do
			le.object:set_pos(vector.offset(g, (i - 1) * 2, 0.5, (i - 1) * 2))
			le._home = vector.new(g)
			T.still(le)
		end
		local p = vector.offset(g, d, 0, 0)
		who.obj:set_pos(p)
		who.last_pos = p
		return who
	end
	-- 突然出現在 5 m 內：撲上來、一陣最多兩下
	st = appear(bear, at.surprise_m - 1.5)
	T.wait(function() return bear._fight end, 20, "人突然出現在身邊，熊撲過來")
	T.check(island_animals.describe(bear):find("正撲向人", 1, true), "快照只述事實：" .. island_animals.describe(bear))
	T.wait(function() return #(st.body.wounds or {}) > 0 end, 30, "被抓咬，身上有傷了")
	T.check(island_body.bleeding(st.body) > 0, "傷口在流血")
	T.check(st.wake and st.wake:find("被黑熊撲上來抓咬", 1, true), "第一下打斷手上的事：" .. tostring(st.wake))
	T.wait(function() return not bear._fight end, 60, "一陣就結束")
	T.check(#st.body.wounds <= math.ceil(at.bout_s / at.every_s), "一陣最多 " .. at.bout_s .. " 秒")
	T.eq(st.body.alive, true, "一陣不會死")
	local hits = #st.body.wounds
	T.sleep(3)
	T.check(#st.body.wounds <= hits, "打完一陣之後一段時間不再撲（人還在旁邊）")
	T.speed()
	T.remove(st)
	island_animals.remove(bear)
	-- 母熊帶小熊：10 m 內就撲；沒帶小熊的同樣距離不撲
	local sow = put("bear", g, "f", 6 * 365)
	local cub = put("bear", vector.offset(g, 2, 0, 2), "f", 100)
	st = appear(sow, at.cub_guard_m - 2, cub)
	T.wait(function() return sow._fight end, 20, "帶小熊的母熊被人走近會撲人")
	T.speed()
	T.remove(st)
	island_animals.remove(sow)
	island_animals.remove(cub)
	local lone = put("bear", g, "m", 6 * 365)
	st = appear(lone, at.cub_guard_m - 2)
	T.sleep(3)
	T.eq(lone._fight, nil, "沒帶小熊的熊，同樣距離不撲")
	T.eq(lone._calm_until, nil, "這段時間裡一次也沒撲過")
	T.eq(#(st.body.wounds or {}), 0, "人沒事")
	-- 被打傷：還手
	island_animals.hurt(lone.object, nil, 0.5, 0.5, 0.5)
	T.wait(function() return lone._fight end, 20, "被打傷的熊找最近的人還手")
	T.speed()
	T.remove(st)
	island_animals.remove(lone)
	-- 一直被抓咬：傷加起來撐不住就死（跟被人打同一套）
	st = T.actor(vector.offset(g, 0, 0, 8))
	for _ = 1, 20 do
		if not st.body.alive then
			break
		end
		island_actors.struck_by_animal(st, "黑熊", at, false)
	end
	T.eq(st.body.alive, false, "一直被抓咬會死")
end)

case("穿山甲蜷成一團、狗跟自家人與吠生人、貓抓老鼠、石虎抓雞、肉食的不會餓、生過之後隔一陣才再懷", function()
	local SP = island_animals.SPECIES
	local g = T.flat(250, -250, 30)
	T.set_day(800)
	-- 穿山甲
	local pg = put("pangolin", g, "f", 3 * 365)
	T.eq(pg.object:get_properties().mesh, "island_pangolin.glb", "平常是走路的樣子")
	local st = T.actor(vector.offset(g, SP.pangolin.curl.dist_m - 2, 0, 0))
	T.wait(function() return pg._curled end, 20, "人走近就蜷起來")
	T.eq(pg.object:get_properties().mesh, "island_pangolin_ball.glb", "換成蜷起來的模型")
	T.eq(island_animals.describe(pg), "一隻穿山甲，蜷成一團", "快照的講法")
	local at = pg.object:get_pos()
	T.sleep(3)
	T.check(vector.distance(at, pg.object:get_pos()) < 0.1, "蜷著不動、不逃")
	T.remove(st)
	island_clock.advance(SP.pangolin.curl.hold_s + 30)
	T.wait(function() return not pg._curled end, 20, "人離開一陣子之後鬆開")
	T.eq(pg.object:get_properties().mesh, "island_pangolin.glb", "換回來")
	island_animals.remove(pg)

	-- 狗：跟著自家那一船的人、別船的人走近就吠、附近的人聽得到
	local b = SP.dog.bond
	local mine = T.actor(vector.offset(g, 0, 0, 0))
	mine.ship = "east"
	local dog = T.animal("dog", vector.offset(g, 20, 0.5, 0), { owner = "east" })
	T.eq(dog._owner, "east", "記得是哪一船帶來的")
	T.wait(function() return vector.distance(dog.object:get_pos(), island_actors.pos_of(mine)) <= b.near_m + 1 end, 60,
		"狗靠到自家人身邊")
	T.eq(dog._bark, nil, "身邊只有自家人不吠")
	T.eq(island_animals.describe(dog), "一隻狗", "平常的講法")
	-- 生人放在離狗 12 公尺（吠的距離內 3 公尺）。狗放出來就站住（T.animal）：等人站穩的那一兩秒真實時間裡，
	-- 狗一段閒晃就能走開十幾公尺，之後又被自家人拉在身邊、可能一直離生人超過吠的距離（跟著自家人照樣跟）
	local other = T.actor(vector.offset(dog.object:get_pos(), b.stranger_m - 3, 0, 0))
	other.ship = "west"
	mine.heard = nil
	T.wait(function() return dog._bark end, 20, "別船的人走近，狗吠")
	T.eq(island_animals.describe(dog), "一隻狗，在吠叫", "快照的講法")
	T.check(mine.heard and table.concat(mine.heard, "｜"):find("附近有狗在吠叫", 1, true), "附近的人聽到")
	T.remove(other)
	T.wait(function() return not dog._bark end, 20, "生人走了就不吠")
	T.eq(island_animals.record_of(dog).owner, "east", "存檔記得是哪一船的")
	island_animals.remove(dog)
	T.remove(mine)

	-- 貓抓老鼠：吃掉、不留肉、吃飽了一陣子不再抓
	local cat = put("cat", g, "f", 2 * 365)
	local rat = T.animal("rat", vector.offset(g, 5, 0.5, 0))
	T.wait(function() return not rat.object:get_pos() end, 60, "貓抓到老鼠、吃掉")
	T.check((cat._full_until or 0) > island_clock.now() / DAY, "吃了一隻，抵一段時間的食量")
	local rat2 = T.animal("rat", vector.offset(cat.object:get_pos(), 3, 0, 0))
	T.sleep(3)
	T.check(rat2.object:get_pos(), "吃飽的貓不抓")
	island_animals.remove(rat2)
	island_animals.remove(cat)

	-- 石虎夜裡抓雞
	core.set_timeofday(0) -- 到夜裡（石虎夜裡才活動；看的是引擎的時辰，撥模擬時鐘不會天黑）
	local lc = put("leopardcat", g, "f", 3 * 365)
	local hen = put("chicken", vector.offset(g, 6, 0, 0), "f", 300)
	T.wait(function() return not hen.object:get_pos() end, 60, "石虎夜裡抓走雞")
	T.check(lc._full_until - island_clock.now() / DAY > 3, "一隻雞抵好幾天")
	-- 肉食的：沒有草也不會瘦
	local cond = lc._cond
	island_clock.advance(60 * DAY)
	T.sleep(3)
	T.check(lc.object:get_pos() and lc._cond >= cond - 1e-6, "石虎不會因為沒草吃變瘦、餓死")
	island_animals.remove(lc)

	-- 繁殖間隔：剛生過的（rest 還沒到）不會懷
	local today = island_clock.now() / DAY
	local dam = put("dog", g, "f", 3 * 365, { rest = today + 100 })
	local sire = put("dog", vector.offset(g, 2, 0, 0), "m", 3 * 365)
	island_clock.advance(60 * DAY)
	T.sleep(3)
	T.eq(dam._due, nil, "生過之後 " .. SP.dog.life.rest_days .. " 天內不再懷")
	island_animals.remove(dam)
	island_animals.remove(sire)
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

-- 測試用的站住（T.still）本身：牛車組偶發「水牛走開了，沒碰到牠」，是因為當時只把下次決定撥到很久以後，
-- 放出來那一步裡已經開始的一段路照樣走完（幾公尺，繫繩要的 4 公尺內就搆不到了）。這裡固定重現那個狀態
case("測試用的站住：走到一半的牲口也停下；只撥下次決定的時間擋不住已經開始的那一段", function()
	local g = T.flat(-320, 240, 12)
	-- 閒晃只在水平面上走；放出來那一下會照地面落到站得住的高度，高低不算走開
	local function walked(le, p)
		local q = le.object:get_pos()
		return math.sqrt((q.x - p.x) ^ 2 + (q.z - p.z) ^ 2)
	end
	local function mid_bout()
		local le = T.animal("buffalo", vector.offset(g, 0, 0.5, 0))
		-- 放出來那一步就決定了要走：朝東一段、走最長的那麼久
		le._timer, le._dir, le._bout = 0.001, { x = 1, y = 0, z = 0 }, 14
		return le, le.object:get_pos()
	end
	local old, p0 = mid_bout()
	old._timer = 1e9 -- 原本的做法
	T.sleep(1)
	local d0 = walked(old, p0)
	T.check(d0 > 3, ("只撥時間：那一段照樣走完（走了 %.1f 公尺）"):format(d0))
	island_animals.remove(old)
	local le, p1 = mid_bout()
	T.still(le)
	T.sleep(1)
	local d1 = walked(le, p1)
	T.check(d1 < 0.5, ("T.still：站在原地（走了 %.1f 公尺，高低差 %.1f）"):format(d1, le.object:get_pos().y - p1.y))
	island_animals.remove(le)
end)

case("餵牲口：草料表每一列都對得上物種的食性；沒草的時候地上有稻草的牛不會瘦、雞不吃稻草", function()
	for name, f in pairs(island_animals.FODDER) do
		T.check(f.dm_kg > 0 and f.kind, name .. " 有乾物量和類別")
	end
	local buffalo, chicken = island_animals.SPECIES.buffalo.life, island_animals.SPECIES.chicken.life
	T.check(buffalo.fodder.roughage and not chicken.fodder.roughage, "牛吃粗料、雞不吃")
	T.check(chicken.fodder.grain, "雞吃穀")

	local g = T.flat(-320, 240, 12)
	T.set_day(40)
	local cow = T.animal("buffalo", vector.offset(g, 0, 0.5, 0))
	local hen = T.animal("chicken", vector.offset(g, 8, 0.5, 8))
	cow._cond, hen._cond = 0.8, 0.8
	-- 拴著：走不開，測起來才知道牠吃的是哪一堆。繩長 3 m、草料要在 2 m 內才吃得到：
	-- 放出來就站在原地（T.animal），每天都搆得到那一堆
	island_animals.tether(cow, cow.object:get_pos())
	island_grass.barren = true
	-- 一天吃多少捆照資料算，不寫死（水牛的成體重後來照文獻改過）：體重 × 一天吃體重的幾成 ÷ 一捆稻草的乾物量。
	-- 五天吃掉五天份；肚子裡另外最多存一天份（一放下去就先吃進去的），所以是五到六天份
	local STRAW, DAYS, PUT = "island_items:rice_straw", 5, 40
	local per_day = buffalo.intake_frac * island_animals.weight_of(buffalo, cow, island_clock.now() / 86400)
		/ island_animals.FODDER[STRAW].dm_kg
	T.check(per_day * (DAYS + 1) + 1 < PUT, "放的稻草夠吃（一天 " .. per_day .. " 捆）")
	core.add_item(vector.offset(g, 1, 0.5, 0), STRAW .. " " .. PUT)
	core.add_item(vector.offset(g, 8, 0.5, 7), STRAW .. " 5")
	T.sleep(1)
	T.pass_days(DAYS)
	local left = ground_count(g, 3, STRAW)
	local ate = PUT - left
	T.check(ate >= math.floor(per_day * DAYS) and ate <= math.ceil(per_day * (DAYS + 1)) + 1,
		("五天吃掉五到六天份的稻草（吃了 %d 捆，一天 %.2f 捆）"):format(ate, per_day))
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
	-- 瘦多快照資料算（完全沒得吃 starve_days 天餓死、吃飽 recover_days 天養回來）：十天裡肚子裡還存著的那一段
	-- （最多一天份多一捆）照樣在養回來，其餘每一天都在瘦
	local STARVE_DAYS, before = 10, cow._cond
	T.pass_days(STARVE_DAYS)
	local drop = before - cow._cond
	local stored_days = 1 + 1 / per_day
	local least = (STARVE_DAYS - stored_days) / buffalo.starve_days - stored_days / buffalo.recover_days
	T.check(drop >= least - 0.005 and drop <= STARVE_DAYS / buffalo.starve_days + 1e-6,
		("沒得吃的牛照餓死的速度瘦下去（%.3f → %.3f，%d 天餓死）"):format(before, cow._cond, buffalo.starve_days))
	island_grass.barren = false
	island_animals.remove(cow)
	island_animals.remove(hen)
end)

case("牽、拴、放開（三個動作，D70）：要寫繩子的編號；牽著的跟著人走；拴在寫了編號的柱子上、走不遠、快照看得到；放開拿回繩子；野的牽不了；寫得不對照實回報", function()
	local g = T.flat(-340, 280, 16)
	T.set_day(41)
	local goat = T.animal("goat", vector.offset(g, 5, 0.5, 0))
	local st = T.actor(vector.offset(g, 0, 1, 0), {})
	T.sleep(1)
	local at0 = vector.new(st.obj:get_pos())
	-- 寫得不對：什麼都不做
	T.eq(T.act(st, { action = "lead" }), "沒寫要牽哪一隻，沒牽", "R1 沒寫")
	T.eq(T.intent(st, { action = "lead", target = "山羊" }), "對象寫的是「山羊」，沒有編號，沒牽", "R2 寫名字")
	T.eq(T.act(st, { action = "lead", target = "山羊" }), "with 沒寫繩子，沒牽", "沒有繩子：R9（身上一條都沒有）")
	st.held[#st.held + 1] = { name = "island_items:rope", count = 1 }
	T.check(T.act(st, { action = "lead", target = "山羊" }):find("^with 沒寫繩子；身上的繩子有 %[%d+%] 繩子，沒牽$"),
		"身上有繩子也要寫（Q3）")
	local far = T.act(st, { action = "lead", target = "山羊", with = { { "繩子", col = "身上" } } })
	T.check(far:find("伸手搆不到，沒牽", 1, true), "R5 不在手邊：" .. far)
	T.eq(island_animals.rope_state(goat), nil, "沒做成：羊身上沒有繩子")
	T.eq(T.count(st, "island_items:rope"), 1, "沒做成：繩子還在身上")
	T.check(vector.distance(st.obj:get_pos(), at0) < 0.5, "沒有走過去")
	T.go(st, "山羊", "看到")
	local w = T.act(st, { action = "lead", target = "山羊", with = { { "繩子", col = "身上" } } }, 60)
	T.eq(w, "用繩子繫住了山羊，牽在手上", "牽起來")
	T.eq(T.count(st, "island_items:rope"), 0, "繩子在羊身上")
	T.eq(island_animals.led_by(st.id), goat, "世界記著是誰牽著")
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("手上用繩子牽著一隻山羊", 1, true), "身體欄看得到")
	local twice = T.act(st, { action = "lead", target = "山羊" })
	T.check(twice:find("^手上已經牽著%[%d+%] 山羊了，沒牽$"), "一次只牽一隻：" .. twice)
	-- 走三十公尺：羊跟著
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 60)
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 60)
	T.sleep(2)
	local d = vector.distance(goat.object:get_pos(), st.obj:get_pos())
	T.check(d < 5, "羊跟在身邊（" .. d .. " 公尺）")
	-- 拴：to 要寫拴在哪；寫的不是立著的東西照實講；立一根木柱、寫它的編號
	T.eq(T.act(st, { action = "tether" }), "沒寫要拴哪一隻，沒拴", "R1 沒寫拴哪一隻")
	T.eq(T.intent(st, { action = "tether", target = "山羊" }), "對象寫的是「山羊」，沒有編號，沒拴", "R2 寫名字")
	T.eq(T.act(st, { action = "tether", target = "山羊" }), "沒寫要拴在哪裡，沒拴", "R8 沒寫拴在哪")
	T.check(T.act(st, { action = "tether", target = "山羊", to = { "草地", col = "地勢" } }):find("不是立著、拴得住牲口的東西，沒拴", 1, true),
		"拴在地上：R6")
	local sp = vector.round(st.obj:get_pos())
	core.set_node(vector.offset(sp, 1, 0, 0), { name = "island_nodes:wooden_post" })
	w = T.act(st, { action = "tether", target = "山羊", to = { "木柱", col = "看到" } }, 60)
	T.check(w:find("^把山羊拴在%[%d+%] 木柱上了$"), "拴住：" .. w)
	T.eq(island_animals.rope_state(goat), "tether", "拴著")
	T.eq(island_animals.led_by(st.id), nil, "手上沒有牽著了")
	T.check(T.act(st, { action = "tether", target = "山羊", to = { "木柱", col = "看到" } }):find("可是牠不是手上牽著的牲口，沒拴", 1, true),
		"拴著的不是手上牽著的：R6")
	local tied = goat.object:get_pos()
	T.roam(goat) -- 這一段要看的就是牠自己走動時走不出繩長
	T.pass(6 * 3600, 120)
	T.check(vector.distance(goat.object:get_pos(), tied) <= island_animals.TETHER_M + 1.5, "六小時後還在繩長以內")
	T.still(goat)
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("用繩子拴著", 1, true), "快照看得到拴著：" .. snap)
	-- 放開：繩子回到手上。寫得不對、不在手邊照實回報（拴著的羊在六小時裡走開了幾步也一樣：不走過去）
	T.eq(T.act(st, { action = "release" }), "沒寫要放開哪一隻，沒放開", "R1 沒寫放開哪一隻")
	T.eq(T.intent(st, { action = "release", target = "山羊" }), "對象寫的是「山羊」，沒有編號，沒放開", "R2 寫名字")
	local far_goat = vector.distance(goat.object:get_pos(), st.obj:get_pos())
	if far_goat >= island_refs.NEAR_M then
		T.check(T.act(st, { action = "release", target = "山羊" }):find("伸手搆不到，沒放開$"), "R5 不在手邊")
		T.eq(island_animals.rope_state(goat), "tether", "沒做成：還拴著")
	end
	T.go(st, "山羊", "看到")
	w = T.act(st, { action = "release", target = "山羊" }, 60)
	T.eq(w, "把山羊身上的繩子解下來，放開了", "放開")
	T.eq(T.count(st, "island_items:rope"), 1, "繩子拿回來了")
	T.eq(island_animals.rope_state(goat), nil, "羊身上沒有繩子")
	T.check(T.act(st, { action = "release", target = "山羊" }):find("山羊身上沒有繩子，沒放開$"), "沒有繩子的放不開")
	-- 野的牽不了
	local deer = T.animal("deer", vector.offset(sp, 2, 0.5, 1))
	w = T.act(st, { action = "lead", target = "梅花鹿", with = { { "繩子", col = "身上" } } })
	T.check(w:find("不是養著的牲口，沒牽", 1, true), "野生的牽不了：" .. w)
	-- 牲口死了，繩子掉在原地
	island_animals.lead(goat, st.id)
	local gp = goat.object:get_pos()
	island_animals.die(goat, island_animals.SPECIES.goat, "測試")
	T.sleep(1)
	T.eq(ground_count(gp, 3, "island_items:rope"), 1, "繩子掉在原地")
	island_animals.remove(deer)
	core.remove_node(vector.offset(sp, 1, 0, 0))
	T.remove(st)
end)

case("擠奶：生過小的母牛才有奶；要空竹筒；一天兩公升、擠過要等；抱窩的母雞不下蛋", function()
	local g = T.flat(-360, 320, 12)
	T.set_day(50)
	local cow = T.animal("buffalo", vector.offset(g, 2, 0.5, 0))
	local st = T.actor(vector.offset(g, 0, 1, 0), {})
	T.sleep(1)
	cow._cond = 1
	T.eq(island_animals.milk_ready(cow), 0, "沒生過的沒有奶")
	local MILK = T.method("gather:milk")
	local w = T.act(st, { action = "gather", target = "水牛", with = MILK })
	T.check(w:find("水牛身上現在沒有採得到的奶，沒採", 1, true), "沒有奶可擠：" .. w)
	-- 生了小的：從這一天起有奶
	local calf = island_animals.birth(cow, island_animals.SPECIES.buffalo)
	T.check(calf and cow._milk_until, "生了小牛，母牛開始有奶")
	if calf then
		T.still(calf)
	end
	T.pass_days(1)
	cow._cond = 1
	T.check(math.abs(island_animals.milk_ready(cow) - 2) < 0.2, "一天漲兩公升（" .. island_animals.milk_ready(cow) .. "）")
	-- 小牛也叫水牛：用母牛自己的號（拍一份快照，照牠的編號查）
	island_actors.snapshot(st)
	local cow_no = island_refs.tag(island_refs.peek(island_refs.key.animal(cow._id)))
	w = T.act(st, { action = "gather", target = cow_no, with = MILK }, 120)
	T.eq(w, "with 沒寫竹筒，沒採", "沒有竹筒：R9")
	st.held[#st.held + 1] = { name = "island_items:bamboo_tube_empty", count = 3 }
	T.check(T.act(st, { action = "gather", target = cow_no, with = MILK }, 120):find("^with 沒寫竹筒；身上的竹筒有"),
		"身上有竹筒也要寫（Q3）")
	w = T.act(st, { action = "gather", target = cow_no, with = { MILK, { "竹筒", col = "身上" } } }, 120)
	T.check(w:find("裝滿了 2 個竹筒", 1, true) or w:find("裝滿了 1 個竹筒", 1, true), "擠奶：" .. w)
	T.check(T.count(st, "island_items:bamboo_tube_buffalo_milk") >= 1, "牛奶入手")
	T.check(island_animals.milk_ready(cow) < 0.3, "剛擠過，乳房是空的")
	-- 泌乳期過了就沒有
	cow._milk_until = island_clock.now() / 86400 - 1
	T.eq(island_animals.milk_ready(cow), 0, "過了泌乳期沒有奶")

	-- 抱窩：懷著（孵蛋）的母雞不下蛋
	local hen = T.animal("chicken", vector.offset(g, -6, 0.5, -6))
	hen._cond = 1
	hen._due = island_clock.now() / 86400 + 400 -- 一直抱著
	local hp = hen.object:get_pos()
	T.pass_days(120)
	T.eq(ground_count(hp, 50, "island_items:egg"), 0, "抱窩的一百二十天一顆蛋都沒下")
	island_animals.remove(cow)
	island_animals.remove(hen)
	if calf.object:get_pos() then
		island_animals.remove(calf)
	end
	T.remove(st)
end)

-- 放一隻、讓牠死，回傳牠的屍體（{ pos, rec, stage }）
local function carcass_of(g, sp, dx, dz)
	local le = T.animal(sp, vector.offset(g, dx, 0.5, dz))
	T.check(le, sp .. " 放得上去")
	local t, at = island_clock.now(), le.object:get_pos()
	island_animals.die(le, island_animals.SPECIES[sp], "被獵殺")
	local best, bd
	for _, c in ipairs(island_carcass.near(g, 14)) do
		local d = vector.distance(c.pos, at)
		if c.rec.sp == sp and c.rec.t >= t and (not bd or d < bd) then
			best, bd = c, d
		end
	end
	T.check(best, sp .. " 死了留下屍體")
	return best
end

case("解體（D70）：target 寫那具屍體的編號、with 寫利器的編號；沒寫、寫名字、不在手邊、沒寫利器都照實回報不動手；扛在身上的動不了刀、不替他放下", function()
	core.set_timeofday(0.5)
	local g = T.flat(-300, 360, 14)
	for _, o in ipairs(core.get_objects_inside_radius(g, 40)) do
		local le = o:get_luaentity()
		if le and le._sp then
			island_animals.remove(le)
		end
	end
	local boar = carcass_of(g, "boar", 5, 0)
	local st = T.actor(g, { { name = "island_items:knife", count = 1 } })
	T.sleep(1)
	local at0 = vector.new(st.obj:get_pos())
	local function untouched(what)
		T.eq(island_carcass.read(boar.pos).done_min, 0, what .. "：屍體上沒有進度")
		T.check(vector.distance(st.obj:get_pos(), at0) < 0.5, what .. "：人沒有走過去")
	end
	T.eq(T.act(st, { action = "butcher" }), "沒寫要解體哪一具，沒動手", "R1 沒寫")
	untouched("R1")
	T.eq(T.intent(st, { action = "butcher", target = "山豬的屍體" }), "對象寫的是「山豬的屍體」，沒有編號，沒動手", "R2 寫名字")
	untouched("R2")
	local w = T.act(st, { action = "butcher", target = "山豬", with = { { "刀", col = "身上" } } })
	T.check(w:find("伸手搆不到，沒動手", 1, true) and w:find(island_refs.xyz(boar.pos), 1, true), "R5 不在手邊：" .. w)
	untouched("R5")
	T.go(st, "山豬", "看到")
	w = T.act(st, { action = "butcher", target = "山豬" })
	T.check(w:find("^with 沒寫利器；身上的利器有 %[%d+%] 刀，沒動手$"), "R9 身上有刀也要寫：" .. w)
	T.eq(island_carcass.read(boar.pos).done_min, 0, "R9：沒有進度")
	w = T.act(st, { action = "butcher", target = "山豬", with = { { "刀", col = "身上" } } }, 120)
	T.check(w:find("^解體了一陣山豬的屍體，得到"), "寫清楚了就動手：" .. w)
	T.check(island_carcass.read(boar.pos).done_min > 0, "工記在屍體上")
	T.check(island_items.wear_frac("island_items:knife", st.held[1].used) > 0, "磨的是寫的那一把刀")

	-- 扛在身上的雞：照實講，不替他放下
	local hen = carcass_of(g, "chicken", -3, 0)
	st.carcass = island_carcass.take(hen.pos)
	w = T.act(st, { action = "butcher", target = { "雞", col = "身上" } })
	T.check(w:find("扛在身上，動不了刀，沒動手$"), "扛著的動不了刀：" .. w)
	T.check(st.carcass ~= nil, "還扛在身上")
	-- 活的動物不是屍體：R6
	local crab = T.animal("crab", vector.offset(st.obj:get_pos(), 1, 0.5, 1))
	T.sleep(1)
	w = T.act(st, { action = "butcher", target = "椰子蟹", with = { { "刀", col = "身上" } } })
	T.check(w:find("可是牠不是動物的屍體，沒動手$"), "活的動物不能解體：" .. w)
	island_animals.remove(crab)
	st.carcass = nil
	T.remove(st)
end)

-- ------------------------------------------------------------------
-- 引擎收走實體的空窗（SPEC §7「世界怎麼擋」第 3 點）。
-- 平常要兩件事剛好碰在一起才會發生：腳下的區塊剛好閒置期滿、卸載之後的下一步剛好輪到引擎整理。
-- 這裡把兩件都排成必然：
-- 1. 閒置 GAP_IDLE_S 秒就卸載（island_core.idle_unload_s）：還沒啟用的區塊撐不過引擎第二次檢查；
-- 2. 每一步都拖過 GAP_STEP_S 秒：引擎的整理（每 2 秒）與卸載檢查（每 2.95 秒）每一步都輪到。
-- ------------------------------------------------------------------
local ENGINE_UNLOAD_S = 2.95 -- 引擎多久檢查一次卸載，每次把每個區塊的閒置時間加這麼多（Luanti 5.18.1 server.cpp）
-- 比 ENGINE_UNLOAD_S 大一點：啟用中的區塊每一步歸零，加一次不會超過，不會被卸（設成 0 的話連啟用中的都卸，
-- 那就不是這個世界會遇到的事了）；沒啟用的加到第二次就超過
local GAP_IDLE_S = 3
local GAP_STEP_S = 3.2 -- 把一步拖到多長（真實秒）；要比引擎兩個間隔都長
local step_dtime = 0   -- 伺服器現在這一步的長度（這個 globalstep 排在跑案例的那一個前面）
core.register_globalstep(function(dtime)
	step_dtime = dtime
end)

-- 佔住伺服器這一步；回來時已經是下一步，而且引擎看到的那一步拖了 GAP_STEP_S 秒
local function hold_step()
	local t0 = core.get_us_time()
	while core.get_us_time() - t0 < GAP_STEP_S * 1e6 do
	end
	coroutine.yield()
	T.check(step_dtime >= ENGINE_UNLOAD_S, "前提：這一步拖過了引擎的兩個間隔（" .. step_dtime .. " 秒）")
end

-- 先把 dest 那一塊弄成「在記憶體、沒啟用、引擎下一次檢查就會卸掉」，再跑 expose()——把一隻動物弄到那一塊上
-- （回傳牠站的位置）。回來的時候，引擎已經在那一步的最後檢查過卸載、又在下一步的開頭整理過一輪。
-- minp、maxp＝要保持讀得到的整塊地（走過去的路也在裡面）
local function through_the_gap(minp, maxp, dest, expose)
	local function in_memory_idle()
		return core.compare_block_status(dest, "loaded") and not core.compare_block_status(dest, "active")
	end
	hold_step()
	island_core.idle_unload_s(GAP_IDLE_S)
	core.load_area(minp, maxp)
	hold_step() -- 剛剛那一步的最後引擎檢查了一次：這一步才讀進來的閒置 2.95 秒（留著）；早就在的超過了（卸掉）
	if not in_memory_idle() then
		core.load_area(minp, maxp)
		hold_step()
	end
	T.check(in_memory_idle(), "前提：目的地在記憶體、沒啟用，已經閒置過一次檢查")
	core.load_area(minp, maxp) -- 路上其餘被卸掉的區塊讀回來（目的地已經在記憶體，不會因此重新起算）
	local pos = expose()
	T.check(not core.compare_block_status(pos, "active"), "前提：牠腳下的區塊還沒啟用")
	hold_step()
	island_core.idle_unload_s()
end

-- 外海半空搭一條東西向的走道：那裡沒有別的動物、角色鎖著區塊，啟用不啟用只看案例自己。
-- 整條在同一層區塊裡（y 240–255）；西端、東端各在一個區塊的中間，相隔三個區塊。
-- 回傳 整塊地的兩個角, 西端, 東端（站立座標）
local GAP_WALK_HALF = 24 -- 走道中點到兩端各多遠（公尺）
local function gap_walkway()
	local mid = { x = 800, y = 248, z = 808 }
	local minp, maxp = vector.offset(mid, -GAP_WALK_HALF - 4, -4, -4), vector.offset(mid, GAP_WALK_HALF + 4, 6, 4)
	T.emerge(minp, maxp, function()
		for x = mid.x - GAP_WALK_HALF - 2, mid.x + GAP_WALK_HALF + 2 do
			for z = mid.z - 2, mid.z + 2 do
				core.set_node({ x = x, y = mid.y - 1, z = z }, { name = "island_nodes:dirt" })
			end
		end
	end)
	return minp, maxp, vector.offset(mid, -GAP_WALK_HALF, 0, 0), vector.offset(mid, GAP_WALK_HALF, 0, 0)
end

case("引擎收不走剛放下的動物：腳下的區塊閒置期滿、下一步就輪到引擎整理也一樣", function()
	local minp, maxp, _, east = gap_walkway()
	local lost0 = island_animals.lost
	-- 放在沒有人鎖著的地方
	local newcomer
	through_the_gap(minp, maxp, east, function()
		newcomer = island_animals.spawn_at("deer", east, 1) -- 不經 T.animal：要測的就是遊戲自己放動物的那條路
		T.check(newcomer, "放下一頭鹿")
		T.still(newcomer)
		return east
	end)
	T.check(newcomer.object:get_pos(), "剛放下的鹿沒有被引擎收走")
	T.check(core.compare_block_status(east, "active"), "牠腳下的區塊在那一輪整理排進啟用中了")
	T.eq(island_animals.lost, lost0, "整段沒有任何動物的實體不見過")
	island_animals.remove(newcomer)
end)

case("引擎收不走一步走出鎖住那一圈的動物：走到的區塊閒置期滿、下一步就輪到引擎整理也一樣", function()
	local minp, maxp, west, east = gap_walkway()
	local lost0 = island_animals.lost
	-- 先在西端站穩（鎖住的那一圈啟用了；東端在三個區塊外，沒有人鎖），再用逃跑的速度一步走到東端
	local walker = T.animal("deer", west)
	T.wait(function()
		return core.compare_block_status(west, "active") and not core.compare_block_status(east, "active")
	end, 30, "西端啟用了、東端沒有人鎖著")
	local def = island_animals.SPECIES.deer
	local from, to
	through_the_gap(minp, maxp, east, function()
		from = walker.object:get_pos()
		T.check(island_animals.move(walker, def, from, { x = 1, y = 0, z = 0 }, def.flee_speed,
			(2 * GAP_WALK_HALF - 4) / def.flee_speed), "鹿往東走")
		to = walker.object:get_pos()
		return to
	end)
	T.check(to.x - from.x > 40, ("一步走了 %.1f 公尺，跨過三個區塊"):format(to.x - from.x))
	T.check(walker.object:get_pos(), "一步走出鎖住那一圈的鹿沒有被引擎收走")
	T.check(core.compare_block_status(to, "active"), "牠走到的區塊在那一輪整理排進啟用中了")
	T.eq(island_animals.lost, lost0, "整段沒有任何動物的實體不見過")
	island_animals.remove(walker)
end)

case("保險：動物的實體不見了就照紀錄放回來，剛放下、還沒清點過的也一樣", function()
	local g = T.keep(T.flat(-300, 200, 8))
	local le = T.animal("deer", g, { cond = 0.7, sex = "m" })
	local id, lost0 = le._id, island_animals.lost
	-- 放回去的那一隻不是 T.animal 放的、不會站住，等看到牠時可能已經閒晃走開了：放在哪裡看放回去的那一刻
	local restore, put_at = island_animals.restore, nil
	island_animals.restore = function(rec)
		if rec.id == id then
			put_at = rec.pos
		end
		return restore(rec)
	end
	-- 不經 island_animals.remove（那會從名冊除名）：對清點來說，這就是實體無故不見了
	le.object:remove()
	local ok, back = pcall(T.wait, function()
		local now = island_animals.tracked()[id]
		return now and now ~= le and now.object:get_pos() and now
	end, 30, "放回來")
	island_animals.restore = restore
	if not ok then
		error(back, 0)
	end
	T.eq(island_animals.lost, lost0 + 1, "算進放回的次數")
	T.eq(back._sex, "m", "性別照舊")
	T.check(math.abs(back._cond - 0.7) < 0.01, "身體狀況照舊（" .. back._cond .. "）")
	T.check(vector.distance(put_at, g) < 1, "放回原地（" .. core.pos_to_string(put_at) .. "）")
	island_animals.remove(back)
end)
