-- 世界只有一個時鐘（SPEC §5）：走路、動作、身體、動物、火都用同一個「模擬秒／真實秒」比例；
-- 換倍速檔，世界裡發生的事不變。以及動作紀錄（SPEC §7）。

local case, T = island_selftest.case, island_selftest.T

-- 這個人現在在平的草地上走多快（公尺／模擬秒；SPEC §3.1）：照他身上的條件問同一個速度函式。
-- T.flat 鋪的是草地；亮度看他站的地方（案例不一定在白天跑）
local function walk_mps(st)
	return island_pace.walk({
		terrain = "grass",
		load = island_actors.carried_kg(st) / st.body.weight,
		light = island_actors.light_at(st.obj:get_pos()),
		age = st.body.age,
		stamina = island_body.stamina_factor(st.body),
	})
end

-- 沿著 points 一段接一段走完，回傳花了幾個模擬秒、身體多缺了多少水。
-- 時間在世界的小步裡量（走完那一刻），不是等測試這邊輪到才看——那會差到伺服器的一整步
local function walk_route(st, points)
	local t0, w0 = island_clock.now(), st.body.water_deficit
	local t1, w1
	local i = 0
	local function next_leg(st2)
		i = i + 1
		if not points[i] then
			t1, w1 = island_clock.now(), st2.body.water_deficit
			return
		end
		island_actors.walk_to(st2, points[i], { now = true, done = next_leg })
	end
	next_leg(st)
	T.wait(function() return t1 end, 120, "走完全程")
	return t1 - t0, w1 - w0
end

case("時鐘：同一段路在不同倍速檔，花的模擬時間和身體的消耗都一樣", function()
	core.set_timeofday(0.5) -- 整個案例都在白天：天色一變走路的速度也變（SPEC §3.1）
	local g = T.flat(200, 100, 36)
	-- 四趟共 240 公尺，約 290 模擬秒（走路照現實降速之前是十趟 600 公尺、230 模擬秒；
	-- 照舊走 600 公尺的話 1/5 倍這一檔要等五十個真實秒）
	local legs, len = 4, 60
	local first_water
	-- 三個檔位差 25 倍；1/20 這一檔另外用短的路測（整段要走一分多鐘真實時間）
	for _, key in ipairs({ "1/5", "1", "5" }) do
		T.speed(key)
		local st = T.actor(vector.offset(g, -30, 0, 0), {})
		local points = {}
		for k = 1, legs do
			points[k] = vector.offset(g, k % 2 == 1 and 30 or -30, 0, 0)
		end
		local want = legs * len / walk_mps(st)
		local secs, water = walk_route(st, points)
		T.check(math.abs(secs - want) < 3, ("%s 倍：%d 公尺走了 %.1f 模擬秒（應為 %.1f）"):format(key, legs * len, secs, want))
		first_water = first_water or water
		T.check(water > 0 and math.abs(water - first_water) / first_water < 0.1,
			("%s 倍：多缺的水 %.5f 公升，跟第一檔的 %.5f 差不到一成"):format(key, water, first_water))
		T.check(math.abs(st.obj:get_pos().x - (g.x + (legs % 2 == 1 and 30 or -30))) < 0.1, "停在最後一個點上")
		T.remove(st)
	end
	T.speed("1/20")
	local st = T.actor(vector.offset(g, -10, 0, 0), {})
	local want = 20 / walk_mps(st)
	local secs = walk_route(st, { vector.offset(g, 10, 0, 0) })
	T.check(math.abs(secs - want) < 1, ("1/20 倍：20 公尺走了 %.2f 模擬秒（應為 %.2f）"):format(secs, want))
	T.remove(st)
end)

case("走路速度：沙地比草地慢、背得重比空手慢、天黑比白天慢；坡度看一段路的平均", function()
	T.speed("5")
	core.set_timeofday(0.5)
	local g = T.flat(120, 100, 36)
	local from, to = vector.offset(g, -30, 0, 0), vector.offset(g, 30, 0, 0)
	-- 草地、空手、白天：就是速度函式說的那個數（約 0.84 公尺／秒，時速 3 公里）
	local st = T.actor(from, {})
	local base = walk_route(st, { to })
	T.check(math.abs(base - 60 / walk_mps(st)) < 2, ("草地 60 公尺走了 %.1f 模擬秒"):format(base))
	T.check(base > 60 and base < 90, ("平的草地上時速約 3 公里（60 公尺走 %.1f 秒）"):format(base))
	T.remove(st)
	-- 背到負重上限（體重一半）：約七成速度
	st = T.actor(from, {})
	local kg1 = island_items.kg("island_items:log")
	st.held = { { name = "island_items:log", count = math.floor(st.body.weight * 0.5 / kg1) } }
	local ratio = island_actors.carried_kg(st) / st.body.weight
	local loaded = walk_route(st, { to })
	T.check(math.abs(loaded - base / island_pace.load_factor(ratio)) < 3,
		("背體重的 %.0f%%：60 公尺走了 %.1f 模擬秒（空手 %.1f）"):format(ratio * 100, loaded, base))
	T.check(loaded > base * 1.15, "背得重明顯比較慢")
	T.remove(st)
	-- 天黑：同一段路比較久（照他站的地方有多亮）
	core.set_timeofday(0)
	st = T.actor(from, {})
	T.sleep(1)
	local light = island_actors.light_at(st.obj:get_pos())
	local night = walk_route(st, { to })
	T.check(light < 0.5, "半夜露天是暗的（亮度 " .. light .. "）")
	T.check(math.abs(night - base / island_pace.dark_factor(light)) < 3,
		("夜裡 60 公尺走了 %.1f 模擬秒（白天 %.1f、亮度 %.2f）"):format(night, base, light))
	T.remove(st)
	core.set_timeofday(0.5)
	-- 沙地：把東半邊換成沙
	for dx = 0, 34 do
		for dz = -2, 2 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = "island_nodes:sand" })
		end
	end
	st = T.actor(vector.offset(g, 0.5, 0, 0), {})
	local sand = walk_route(st, { to })
	local want = 29.5 / island_pace.walk({ terrain = "sand", light = 1, age = st.body.age })
	T.check(math.abs(sand - want) < 2, ("沙地 29.5 公尺走了 %.1f 模擬秒（應為 %.1f）"):format(sand, want))
	T.remove(st)
	-- 一段三成的坡（每十公尺升三格）：比平地慢得多，但不是把每一階當成陡坡
	g = T.flat(120, 180, 36)
	for dx = 1, 30 do
		local rise = math.floor(dx * 0.3)
		for dz = -2, 2 do
			for dy = 0, rise - 1 do
				core.set_node(vector.offset(g, dx, dy, dz), { name = "island_nodes:dirt" })
			end
		end
	end
	st = T.actor(vector.offset(g, -5, 0, 0), {})
	local flat5 = 5 / walk_mps(st)
	local up = walk_route(st, { vector.offset(g, 30, 9, 0) }) - flat5
	local steady = 30 / island_pace.walk({ terrain = "firm", slope = 0.3, light = 1, age = st.body.age })
	-- 坡度是近十公尺的平均：剛上坡的頭幾步還不算陡，所以比「一路都是三成坡」快一些
	T.check(up > 30 / walk_mps(st) * 1.5 and up < steady * 1.3,
		("三成的坡 30 公尺走了 %.0f 模擬秒（穩定的三成坡 %.0f）"):format(up, steady))
	T.check(st.obj:get_pos().y > g.y + 8, "爬上去了")
	T.remove(st)
end)

case("追獵物用跑的：全力跑撐不久，力氣用完只剩小跑，停下來慢慢回", function()
	T.speed("1/5") -- 要看追到一半的樣子
	core.set_timeofday(0.5)
	local C = island_pace.CFG
	local g = T.flat(120, 260, 36)
	local st = T.actor(vector.offset(g, -30, 0, 0), {})
	-- 一頭不會被追上的獵物：每一步都把牠搬到人前面 20 公尺（要量的是人怎麼跑，不是鹿怎麼逃）
	local prey = island_animals.spawn_at("deer", vector.offset(g, -10, 0, 0), 1)
	T.check(prey, "放得出鹿")
	coroutine.yield()
	-- 回傳人到現在一共往東跑了幾公尺（搬回起點的那幾段補回去）
	local shifted = 0
	local function keep_ahead()
		local p = st.obj:get_pos()
		if p.x > g.x + 20 then -- 快跑出平台了：把人搬回起點
			local back = { x = g.x - 30, y = p.y, z = p.z }
			shifted = shifted + p.x - back.x
			st.obj:set_pos(back)
			p = back
		end
		prey.object:set_pos({ x = p.x + 12, y = p.y + 0.5, z = p.z })
		return p.x + shifted
	end
	island_actors.apply_intent(st, { action = "attack", target = "梅花鹿" })
	T.eq(st.act.kind, "hunt", "開始追了")
	local t0, x0 = island_clock.now(), keep_ahead()
	T.wait(function()
		keep_ahead()
		return island_clock.now() - t0 >= 20 or st.act.kind ~= "hunt"
	end, 30, "追二十秒")
	T.eq(st.act.kind, "hunt", "還在追")
	local fast = (keep_ahead() - x0) / (island_clock.now() - t0)
	local full = island_pace.run({ terrain = "grass", light = 1, age = st.body.age })
	T.check(math.abs(fast - full) < full * 0.15, ("一開始全力跑：每秒 %.2f 公尺（應為 %.2f）"):format(fast, full))
	T.check(st.wind and st.wind < C.run_wind_s, "跑的力氣在消耗")
	-- 追到放棄為止（HUNT_GIVE_UP_S）：力氣有一個下限，不會是負的
	T.wait(function()
		keep_ahead()
		return st.act.kind ~= "hunt"
	end, 60, "追到放棄")
	T.eq(st.wake, "追了半天追不上，讓牠跑了", "追不上就放棄")
	T.check(st.wind >= 0 and st.wind < C.run_wind_s * 0.2, "力氣快用完了（剩 " .. st.wind .. " 秒）")
	-- 沒歇就再追：力氣用完了，只剩小跑
	st.wind = 0
	island_actors.apply_intent(st, { action = "attack", target = "梅花鹿" })
	T.eq(st.act.kind, "hunt", "又追了")
	t0, x0 = island_clock.now(), keep_ahead()
	T.wait(function()
		keep_ahead()
		return island_clock.now() - t0 >= 20 or st.act.kind ~= "hunt"
	end, 30, "再追二十秒")
	local slow = (keep_ahead() - x0) / (island_clock.now() - t0)
	local spent = island_pace.run({ terrain = "grass", light = 1, age = st.body.age, spent = true })
	T.check(math.abs(slow - spent) < spent * 0.15, ("力氣用完後的小跑：每秒 %.2f 公尺（應為 %.2f）"):format(slow, spent))
	island_animals.remove(prey)
	island_actors.apply_intent(st, { action = "rest" })
	-- 停下來：慢慢回，回滿要 run_back_s 那麼久
	local w0 = st.wind
	T.speed("5")
	T.pass(C.run_back_s / 3)
	T.check(st.wind and st.wind > w0 + C.run_wind_s * 0.25 and st.wind < C.run_wind_s, "歇了一陣回了一些（" .. tostring(st.wind) .. "）")
	T.pass(C.run_back_s)
	T.check(st.wind == nil, "歇夠了就回滿")
	T.remove(st)
end)

case("時鐘：最高倍速走路不穿牆、不掉進水裡、停在目的地", function()
	T.speed("5")
	local g = T.flat(200, 200, 36)
	-- 目的地：80 公尺外的一個點，停得準
	local st = T.actor(vector.offset(g, -30, 0, -20), {})
	local goal = vector.offset(g, 30, 0, 22)
	walk_route(st, { goal })
	local p = st.obj:get_pos()
	T.check(math.abs(p.x - goal.x) < 0.05 and math.abs(p.z - goal.z) < 0.05,
		("停在目的地（差 %.2f, %.2f）"):format(p.x - goal.x, p.z - goal.z))
	T.remove(st)
	-- 四面三格高的石牆圍成一圈，人在裡面、要去的地方在外面
	local function ring(c, inside)
		for dx = -9, 9 do
			for dz = -9, 9 do
				if inside(dx, dz) then
					for y = c.y, c.y + 2 do
						core.set_node({ x = c.x + dx, y = y, z = c.z + dz }, { name = "island_nodes:stone" })
					end
				end
			end
		end
	end
	ring(g, function(dx, dz) return math.max(math.abs(dx), math.abs(dz)) == 6 end)
	st = T.actor(g, {})
	island_actors.walk_to(st, vector.offset(g, 25, 0, 3), nil)
	T.wait(function() return st.act.kind == "idle" end, 30, "走到走不動")
	p = st.obj:get_pos()
	T.check(math.max(math.abs(p.x - g.x), math.abs(p.z - g.z)) < 5.6, ("沒有穿過牆（%.1f, %.1f）"):format(p.x - g.x, p.z - g.z))
	T.check(tostring(st.wake):find("太陡", 1, true), "回報是爬不上去：" .. tostring(st.wake))
	T.remove(st)
	-- 斜著排的一圈柱子（每根只跟下一根碰到角）：牆角不是縫，斜著也鑽不過去
	g = T.flat(200, 290, 30)
	ring(g, function(dx, dz) return math.abs(dx) + math.abs(dz) == 8 end)
	st = T.actor(g, {})
	island_actors.walk_to(st, vector.offset(g, 20, 0, 20), nil)
	T.wait(function() return st.act.kind == "idle" end, 30, "走到走不動")
	p = st.obj:get_pos()
	T.check(math.abs(p.x - g.x) + math.abs(p.z - g.z) < 8, ("沒有從牆角鑽過去（%.1f, %.1f）"):format(p.x - g.x, p.z - g.z))
	T.remove(st)
	-- 深水：朝水走，停在岸上
	g = T.flat(200, 370, 20)
	for dx = 4, 12 do
		for dz = -12, 12 do
			for y = g.y - 4, g.y - 1 do
				core.set_node({ x = g.x + dx, y = y, z = g.z + dz }, { name = "island_nodes:water_source" })
			end
		end
	end
	st = T.actor(vector.offset(g, -15, 0, 0), {})
	local wake = T.intent(st, { action = "walk", target = "東邊" }, 30)
	T.check(not st.in_water and st.obj:get_pos().x < g.x + 3.5, "停在岸上（x 差 " .. (st.obj:get_pos().x - g.x) .. "）")
	T.check(tostring(wake):find("水", 1, true), "回報講到水：" .. tostring(wake))
	-- 明講要游：下了水是浮著的，頭在水面上
	T.intent(st, { action = "walk", target = "往東邊游幾步" }, 30)
	T.pass(5)
	T.check(st.in_water and not st.head_under and not st.on_bottom, "下水後浮著、頭在水面上")
	T.remove(st)
end)

case("時鐘：每一類動作的耗時是模擬秒，換檔位不變", function()
	local g = T.flat(200, 450, 14)
	-- { 意圖, 該花幾個模擬秒, 身上要帶什麼 }；數字出自 SPEC §4.3 動作表
	local rows = {
		{ { action = "observe" }, 8 },
		{ { action = "speak", say = "一二三四五六七八九十" }, 4 },
		{ { action = "eat" }, 360, { { name = "island_items:cooked_rice", count = 1 } } },
		{ { action = "dig" }, 720 },
		{ { action = "start_fire" }, 864, { { name = "island_items:flint_steel", count = 1 },
			{ name = "island_items:branches", count = 1 } } },
		{ { action = "rest" }, 2880 },
		{ { action = "craft", target = "把石頭磨成鏡子" }, 1440 },
		{ { action = "gather", target = "茅草" }, 1800 },
	}
	for _, key in ipairs({ "1", "5" }) do
		T.speed(key)
		for _, row in ipairs(rows) do
			local st = T.actor(g, table.copy(row[3] or {})) -- 每次一份新的：吃掉的不能算在下一檔頭上
			T.intent(st, row[1], 120)
			local rec = st.last_act
			T.check(rec and rec.action == row[1].action, "有這個動作的紀錄")
			T.check(math.abs(rec.sim_s - row[2]) <= 1.5,
				("%s 倍 %s：花了 %.1f 模擬秒（應為 %d；結果：%s）"):format(key, row[1].action, rec.sim_s, row[2], tostring(rec.result)))
			T.remove(st)
			-- 生火留下的火、挖出來的坑：鋪回去
			g = T.flat(200, 450, 14)
		end
	end
end)

case("時鐘：/speed 認得 1/20、1/10、1/5；世界上限 5 倍；開機是 1 倍", function()
	local speed = core.registered_chatcommands["speed"].func
	for key, mult in pairs({ ["1/20"] = 0.05, ["1/10"] = 0.1, ["1/5"] = 0.2, ["1"] = 1, ["2"] = 2, ["5"] = 5 }) do
		T.check(speed("測試", key), "/speed " .. key .. " 可以設")
		T.check(math.abs(island_speed.mult - mult) < 1e-9, key .. " 的倍率是 " .. mult)
		T.check(math.abs(island_clock.scale() - island_clock.RATE * mult) < 1e-6, key .. "：一個真實秒＝" .. island_clock.RATE * mult .. " 模擬秒")
		T.eq(island_speed.label(), key, "顯示的檔位")
	end
	T.check(speed("測試", " 1/20 "), "前後有空白也認得")
	for _, key in ipairs({ "10", "20" }) do
		T.check(speed("測試", key), "/speed " .. key .. " 可以設")
		T.eq(island_speed.simmult(), island_speed.sim_cap, key .. " 倍：世界仍是上限 " .. island_speed.sim_cap .. " 倍")
	end
	for _, bad in ipairs({ "3", "0", "1/3", "", "快" }) do
		local ok, msg = speed("測試", bad)
		T.check(ok == false and tostring(msg):find("1/20", 1, true), "不認得的「" .. bad .. "」會列出可用的檔位")
	end
	T.eq(island_speed.DEFAULT_TIER, "1", "開機的檔位")
	T.check(island_speed.tier(island_speed.DEFAULT_TIER), "開機的檔位在檔位表裡")
	-- 暫停：比例是 0
	island_speed.pause("測試", "test")
	T.eq(island_clock.scale(), 0, "暫停時世界不走")
	island_speed.resume()
end)

case("時鐘：動物的速度與計時是模擬秒，換檔位走的距離一樣", function()
	local g = T.flat(200, 530, 36)
	core.set_timeofday(0.5) -- 鹿白天才動
	for _, key in ipairs({ "1/5", "5" }) do
		T.speed(key)
		local le = island_animals.spawn_at("deer", vector.offset(g, -15, 0, 0), 1)
		T.check(le, "放得出鹿")
		coroutine.yield()
		-- 叫牠朝東走一段 10 模擬秒的路（閒晃的一段）；下次決定排到很久以後
		le._dir, le._bout, le._timer = { x = 1, y = 0, z = 0 }, 10, 1e9
		T.wait(function() return le._bout <= 0 end, 60, "這一段走完")
		local moved = le.object:get_pos().x - (g.x - 15)
		local want = island_animals.SPECIES.deer.wander * 10
		T.check(math.abs(moved - want) < 1.5, ("%s 倍：鹿走了 %.1f 公尺（應為 %.1f）"):format(key, moved, want))
		T.check(math.abs(le.object:get_pos().y - (g.y - 0.5)) < 0.05, "腳踩在地上")
		le.object:remove()
	end
end)

case("時鐘：火燒多久看的是世界時鐘", function()
	T.speed("5")
	local g = T.flat(240, 300, 8)
	local at = vector.offset(g, 2, 0, 0)
	core.set_node(vector.offset(at, 0, 3, 0), { name = "island_nodes:stone" }) -- 頭上遮著，下雨也澆不熄
	core.set_node(at, { name = "island_nodes:campfire" })
	-- 旁邊要有人：引擎只在有人的區塊才跑火的計時（沒人的地方，等有人走近時照時鐘補算）
	local keeper = T.actor(g, {})
	T.sleep(3)
	local t0 = island_clock.now()
	island_nodes.light_fire(at, 2400)
	T.pass(1200)
	T.eq(core.get_node(at).name, "island_nodes:campfire", "燒到一半還在")
	T.wait(function() return core.get_node(at).name ~= "island_nodes:campfire" end, 60, "火燒完")
	local burned = island_clock.now() - t0
	-- 多久看一次是真實 1 秒（5 倍速＝360 模擬秒），加上測試輪到的誤差
	T.check(burned >= 2400 and burned < 2400 + 800, ("燒了 %.0f 模擬秒（應為 2400 起）"):format(burned))
	T.remove(keeper)
end)

case("動作紀錄：開始與結束各一行，帶船、編號、身體在做什麼、倍速檔", function()
	T.speed("1")
	local g = T.flat(160, 300, 20)
	local st = T.actor(g, {}, { name = "同名" })
	st.ship = "south"
	local mps = walk_mps(st)
	local lines = {}
	local real_log = island_actors.act_log
	island_actors.act_log = function(st2, ev, fields)
		real_log(st2, ev, fields)
		lines[#lines + 1] = fields
	end
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 30)
	T.intent(st, { action = "walk", target = "那個地方" }, 30) -- 立刻就有結果的
	st.body.water_deficit = 100
	T.wait(function() return st.dead end, 30, "渴死")
	island_actors.act_log = real_log
	T.eq(#lines, 5, "走路兩行、沒動的兩行、死亡一行")
	local a, b = lines[1], lines[2]
	T.check(a.ev == "start" and a.action == "walk" and a.target == "東邊不遠處" and a.state == "walk", "開始：" .. core.write_json(a))
	T.check(a.ship == "south" and a.id == st.id and a.name == "同名" and a.speed == "1", "帶船、編號、名字、倍速檔：" .. core.write_json(a))
	T.check(b.ev == "end" and b.ship == "south" and b.id == st.id and b.result == "到了", "結束：" .. core.write_json(b))
	T.check(math.abs(b.sim_s - 15 / mps) < 1.1 and math.abs(b.states.walk - b.sim_s) < 1.1,
		("15 公尺走了 %.1f 模擬秒（應為 %.1f），都在走"):format(b.sim_s, 15 / mps))
	T.check(lines[3].ev == "start" and lines[3].state == "stand" and lines[4].ev == "end" and lines[4].sim_s == 0
		and lines[4].result:find("不知道往哪邊走", 1, true), "沒動的那次：" .. core.write_json(lines[4]))
	T.check(lines[5].ev == "death" and lines[5].cause == "脫水" and lines[5].ship == "south" and lines[5].id == st.id,
		"死亡：" .. core.write_json(lines[5]))
end)
