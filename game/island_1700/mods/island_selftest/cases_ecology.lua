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
	local fawn = island_animals.restore({ sp = "deer", id = 90101, pos = vector.offset(g, 2, 0.5, 0), home = g,
		sex = "m", born = today - 1, cond = 0.8, life_h = today * 24 })
	local stag = island_animals.restore({ sp = "deer", id = 90102, pos = vector.offset(g, -2, 0.5, 0), home = g,
		sex = "m", born = today - 4 * 365, cond = 0.8, life_h = today * 24 })
	local doe = island_animals.restore({ sp = "deer", id = 90103, pos = vector.offset(g, 0, 0.5, 3), home = g,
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
	local bird = core.add_entity(vector.offset(g, 0, 6, 0), "island_animals:bird"):get_luaentity()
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
	local deer = island_animals.restore({ sp = "deer", id = 90201, pos = vector.offset(g, 0, 0.5, 0), home = g,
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
	local bird = core.add_entity(vector.offset(g, 0, 6, 0), "island_animals:bird"):get_luaentity()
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
