-- 火的延燒（SPEC §3.5.4）在真的地圖上：營火的火星、風向、雨、屋頂、燒完的結果、撲滅、燒傷、
-- 沒有人在旁邊的火、重開機、每步的上限。規則本身的算數在 cases_pure.lua。

local case, T = island_selftest.case, island_selftest.T
local H = dofile(core.get_modpath("island_selftest") .. "/helpers_actions.lua") -- 用物品 id 查編號

local GRASS, SAND, FLAME = "island_nodes:grass", "island_nodes:sand", "island_nodes:flame"
local SCORCHED = "island_nodes:scorched"
local MOAT = 3 -- 場地外圍鋪幾格沙（風大時火焰搆得到隔一格，三格才保險）

-- 測試場地：一塊半徑 r 的平草地，外圍一圈沙——火燒不出去，不會把別的案例的地也燒了。
-- 回傳中心的站立座標（草地上方那一格）
local function arena(cx, cz, r)
	local g = T.flat(cx, cz, r)
	for dx = -r, r do
		for dz = -r, r do
			if math.max(math.abs(dx), math.abs(dz)) > r - MOAT then
				core.set_node({ x = cx + dx, y = g.y - 1, z = cz + dz }, { name = SAND })
			end
		end
	end
	return g
end

-- 乾季的天氣：很久沒下雨、草枯透了。from＝風從哪個方位來（度）
local function dry_weather(wind, from)
	island_weather.force = { rate = 0, temp = 24, wind = wind or 0, wind_from = from or 270, dry_h = 1000, moist = 0.1 }
end

-- 收場：把還在燒的全弄熄、還排著的事清掉，天氣還原
local function cleanup()
	island_weather.force = nil
	for _, cell in pairs(island_fire.sim.cells) do
		island_fire.put_out(cell)
	end
	island_fire.sim.heap, island_fire.sim.pending = {}, {}
	island_fire.sim:drop_waiting()
end

local function name_at(p)
	return core.get_node(p).name
end

-- 場地上沒有人、要等火燒完才回頭讀地上的案例用：把場地鎖在記憶體裡（T.keep 的說明），
-- 不然等的那一兩分鐘裡場地閒置被卸掉，讀出來是 ignore（草「不是草」、貨箱「不見了」）
local function kept_arena(cx, cz, r)
	return T.keep(arena(cx, cz, r))
end

-- 火燒完（沒有在燒的、也沒有排著要燒的）
local function burnt_out()
	return island_fire.count() == 0 and not island_fire.sim.heap[1] and #island_fire.sim.waiting == 0
end

case("營火的火星：生在沙地上不延燒；生在乾草地上會，草燒完變焦地", function()
	local g = kept_arena(330, 60, 10)
	dry_weather(3)
	-- 沙地上：營火四周一圈（含腳下）都是沙
	local on_sand = vector.offset(g, -4, 0, 0)
	for dx = -1, 1 do
		for dz = -1, 1 do
			core.set_node(vector.offset(on_sand, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(on_sand, { name = "island_nodes:campfire" })
	for round = 1, 300 do
		T.check(island_fire.spark_from(on_sand, round), "營火會濺火星")
	end
	T.check(burnt_out(), "沙地上的營火：三百輪（兩天）都沒點著什麼")
	core.remove_node(on_sand)
	-- 草地上
	local on_grass = vector.offset(g, 3, 0, 0)
	core.set_node(on_grass, { name = "island_nodes:campfire" })
	local round = 0
	while not island_fire.sim.heap[1] and round < 300 do
		round = round + 1
		island_fire.spark_from(on_grass, round)
	end
	T.check(round < 300, "草地上的營火：火星點著了旁邊的草（第 " .. round .. " 輪）")
	T.wait(function() return island_fire.count() > 0 end, 20, "草燒起來")
	T.wait(burnt_out, 120, "燒到沒得燒")
	local scorched, grass = 0, 0
	for dx = -6, 6 do
		for dz = -6, 6 do
			local n = name_at(vector.offset(g, dx, -1, dz))
			scorched = scorched + (n == SCORCHED and 1 or 0)
			grass = grass + (n == GRASS and 1 or 0)
		end
	end
	T.check(scorched > 100, "草地燒成了焦地（" .. scorched .. " 格；還是草的 " .. grass .. " 格）")
	T.eq(name_at(on_grass), "island_nodes:campfire", "營火自己還在燒")
	T.eq(name_at(vector.offset(g, 10, -1, 0)), SAND, "外圍的沙沒事")
	T.eq(#core.find_nodes_in_area(vector.offset(g, -12, 0, -12), vector.offset(g, 12, 3, 12), { FLAME }), 0,
		"火焰方塊都收掉了")
	core.remove_node(on_grass)
	cleanup()
end)

case("風向：順風那一邊燒得遠；雨季的青草、剛下過雨的草燒不起來；下雨把火澆熄", function()
	local g = kept_arena(360, 60, 12)
	dry_weather(4, 270) -- 風從西邊來
	island_fire.ignite(g)
	local t0 = island_clock.now()
	T.wait(function() return island_clock.now() - t0 >= 40 and island_fire.stats().lag_s == 0 end, 30, "燒四十模擬秒")
	local east, west = 0, 0
	for dx = -9, 9 do
		local n = name_at(vector.offset(g, dx, -1, 0))
		if n == SCORCHED or name_at(vector.offset(g, dx, 0, 0)) == FLAME then
			east, west = math.max(east, dx), math.min(west, dx)
		end
	end
	T.check(east >= 4 and east > -west, ("往東（順風）%d 格、往西（逆風）%d 格"):format(east, -west))
	-- 下雨：火全熄
	T.check(island_fire.count() > 0, "還在燒")
	island_weather.force.rate = 10
	T.wait(function() return island_fire.count() == 0 end, 20, "雨把火澆熄")
	T.wait(burnt_out, 20, "雨裡不再延燒")
	cleanup()

	-- 剛下過雨（兩小時前）：點不著
	g = kept_arena(360, 90, 8)
	dry_weather(4, 270)
	island_weather.force.dry_h = 2
	-- island_fire.ignite 是把火直接湊上那一格：只要那一格「有多好燒」不是 0 就點得著（SPEC §3.5.4；雨停兩小時的草
	-- 是 (2/24)² 約 0.7%，不是 0），所以被點的那一格本身會燒掉。「燒不起來」量的是火傳不出去：旁邊一格都沒燒到
	local function spread_beyond(center)
		local n = 0
		for dx = -2, 2 do -- 場地是半徑 5 的草地（外圍是沙），兩個點各看自己四周兩格
			for dz = -2, 2 do
				if (dx ~= 0 or dz ~= 0) and name_at(vector.offset(center, dx, -1, dz)) ~= GRASS then
					n = n + 1
				end
			end
		end
		return n
	end
	island_fire.ignite(g)
	T.pass(30)
	T.check(burnt_out(), "雨停兩小時的草地：沒燒起來")
	T.eq(spread_beyond(g), 0, "雨停兩小時：點的那一格以外，旁邊的草都還是草")
	-- 雨季的青草：點不著（換一格點，旁邊一樣都是還沒燒過的草）
	local g2 = vector.offset(g, 0, 0, 3)
	dry_weather(4, 270)
	island_weather.force.moist = 1
	island_fire.ignite(g2)
	T.pass(30)
	T.check(burnt_out(), "雨季的青草：沒燒起來")
	T.eq(spread_beyond(g2), 0, "雨季的青草：點的那一格以外，旁邊的草都還是草")
	cleanup()
end)

case("屋頂著火：草火燒上茅草頂和竹牆；土牆不燒；燒完的結果——灌叢和竹沒了、樹幹還在、木柱剩殘柴、木箱裡燒不掉的留下", function()
	local g = arena(390, 60, 10)
	-- 場地旁邊沒有人：地上的東西（燒剩的殘柴、貨箱裡掉出來的斧頭）只在區塊啟用時才在（SPEC §3.5.4 已知限制），
	-- 數之前區塊可能已經閒置、收起來了，數到的是 nil。把這一塊鎖住、跟有人站在旁邊一樣
	local hold = {}
	island_core.keep_loaded(hold, g)
	dry_weather(2, 270)
	-- 一間小屋：東邊一面竹牆、一面土牆，上面茅草頂（離地兩格）
	local bamboo_wall, earth_wall = vector.offset(g, 3, 0, 0), vector.offset(g, 3, 0, 1)
	local roof = vector.offset(g, 2, 1, 0)
	core.set_node(bamboo_wall, { name = "island_nodes:bamboo_wall" })
	core.set_node(earth_wall, { name = "island_nodes:earth_wall" })
	core.set_node(roof, { name = "island_nodes:thatch_roof" })
	local post = vector.offset(g, 2, 0, 2)
	core.set_node(post, { name = "island_nodes:wooden_post" })
	-- 草地上：灌叢、一根竹、一棵只有樹幹的樹
	local bush, bamboo, trunk = vector.offset(g, -2, 0, 0), vector.offset(g, -2, 0, 2), vector.offset(g, 0, 0, -3)
	core.set_node(bush, { name = "island_nodes:bush" })
	core.set_node(bamboo, { name = "island_nodes:bamboo" })
	core.set_node(trunk, { name = "island_nodes:trunk_camphor" })
	-- 自己做的木箱：一把斧頭（燒不掉）、枝柴（會燒）。開局的貨箱暫時不燒（Ken 2027-01-01），見「生火清地」那一個案例
	local crate = vector.offset(g, 0, 0, 3)
	core.set_node(crate, { name = "island_nodes:wooden_chest" })
	island_crate.put(crate, "island_items:axe", 1)
	island_crate.put(crate, "island_items:branches", 5)
	-- 地上一捆茅草
	local loose = core.add_item(vector.offset(g, 1, 0, -1), "island_items:thatch 1")
	island_fire.ignite(g)
	T.wait(function() return name_at(roof) == FLAME end, 60, "茅草頂燒起來")
	T.wait(burnt_out, 240, "燒到沒得燒")
	T.eq(name_at(roof), "air", "茅草頂燒掉了")
	T.eq(name_at(bamboo_wall), "air", "竹牆燒掉了")
	T.eq(name_at(earth_wall), "island_nodes:earth_wall", "土牆還在")
	T.eq(name_at(bush), "air", "灌叢燒掉了")
	T.eq(name_at(bamboo), "air", "竹燒掉了")
	T.eq(name_at(trunk), "island_nodes:trunk_camphor", "樹幹還在")
	T.eq(name_at(post), "air", "木柱燒掉了")
	T.eq(name_at(crate), "air", "木箱燒掉了")
	T.check(not loose:get_pos(), "地上的茅草燒掉了")
	local left = {}
	for _, o in ipairs(core.get_objects_inside_radius(g, 8)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			local st = ItemStack(le.itemstring)
			left[st:get_name()] = (left[st:get_name()] or 0) + st:get_count()
			o:remove()
		end
	end
	T.eq(left["island_items:axe"], 1, "木箱裡的斧頭留在原地")
	T.eq(left["island_items:branches"], nil, "木箱裡的枝柴燒掉了")
	T.eq(left["island_items:charred_wood"], 1, "木柱剩一截殘柴")
	-- 草量：這一帶的草被燒掉了；過了雨季才長回來
	if island_grass then
		local c = island_grass.cell(g.x, g.z, g.y)
		T.check(c and c.b < c.k * 0.7, "這一格的草量少了")
		T.check(not island_grass.regrown(g.x, g.z, g.y), "剛燒完：草還沒長回來")
	end
	core.remove_node(earth_wall)
	core.remove_node(trunk)
	cleanup()
	island_core.release_loaded(hold)
end)

case("人與動物：火燒到身邊會燙傷、手上的事停下來、快照講得出火在哪；動物躲開火", function()
	local g = arena(420, 60, 10)
	dry_weather(0)
	T.speed("1/20")
	local st = T.actor(vector.offset(g, -3, 0, 0), {})
	core.set_timeofday(0.5) -- 豬白天才動
	local fire_at = vector.offset(g, -1, 0, 0)
	local pig = island_animals.spawn_at("pig", vector.offset(g, 2, 0.5, 2), 1)
	local pig_d0 = vector.distance(pig.object:get_pos(), fire_at)
	island_actors.apply_intent(st, { action = "rest" })
	island_fire.ignite(fire_at)
	T.wait(function() return island_fire.count() > 0 end, 20, "草燒起來")
	local snap = island_actors.snapshot(st)
	local seen = table.concat(snap["看到"], "｜")
	T.check(seen:find("有一片火在燒，燒的是草", 1, true), "快照：看到一片火、燒的是草（" .. seen .. "）")
	T.wait(function() return (st.body.burn or 0) > 0 end, 120, "火燒到身邊：燙傷")
	T.check((st.wake or ""):find("火燒到", 1, true), "醒來的原因：" .. tostring(st.wake))
	T.check(table.concat(island_body.feelings(st.body), "｜"):find("火", 1, true), "身體的感覺講得出火")
	-- 豬是一看到火就往反方向走，跟人什麼時候被燙到無關（人離火 2 m，身體每 10 模擬秒結算一次，
	-- 燙到的那一刻豬才走了幾秒看運氣）：等牠走開，不在燙到的那一刻量
	local pp
	T.wait(function()
		pp = pig.object:get_pos()
		return not pp or vector.distance(pp, fire_at) > pig_d0 + 2
	end, 60, "豬走開")
	T.check(pp and vector.distance(pp, fire_at) > pig_d0 + 2,
		("豬離火遠了（原本 %.1f 公尺，現在 %s）"):format(pig_d0, pp and ("%.1f"):format(vector.distance(pp, fire_at)) or "不見了"))
	T.speed()
	T.wait(burnt_out, 120, "燒完")
	if pig.object:get_pos() then
		island_animals.remove(pig)
	end
	T.remove(st)
	cleanup()
end)

case("撲滅：寫哪一堆火、用什麼撲——水囊的水潑上去澆熄搆得到的那幾格；枝柴拍熄貼地的火；沒寫照實講；營火也潑得熄", function()
	local g = arena(450, 60, 10)
	dry_weather(0)
	T.speed("1/20")
	local st = T.actor(g, { { name = "island_items:waterskin_full", count = 1 } })
	-- 火真的在身邊燒著才動手：機器忙的時候火的事件晚一點才處理（SPEC §3.5.4 每步上限），
	-- 只看「登記表裡有火」的話，可能剛登記就已經過了它燒完的時刻
	local function burning_beside()
		return island_fire.stats().lag_s == 0 and island_fire.near(vector.offset(st.obj:get_pos(), 0, 0.8, 0), 3)[1] ~= nil
	end
	local SKIN = "island_items:waterskin_full"
	-- 沒寫要撲哪一堆（R1）、寫了名字（R2）：水沒動
	T.eq(T.act(st, { action = "put_out", with = H.no(st, SKIN) }), "沒寫要撲哪一堆火，沒撲", "沒寫對象")
	T.eq(T.intent(st, { action = "put_out", target = "火", with = H.no(st, SKIN) }), "對象寫的是「火」，沒有編號，沒撲", "寫了名字")
	island_fire.ignite(vector.offset(g, 2, 0, 0))
	T.wait(burning_beside, 20, "草燒起來")
	-- 沒寫用什麼撲（R9）：列出身上潑得了的，不替他潑
	local lack = T.act(st, { action = "put_out", target = "一片火" })
	T.check(lack:find("^with 沒寫撲火的東西；身上的撲火的東西有 ") and lack:find("水囊（滿），沒撲$"), "沒寫用什麼撲：" .. lack)
	T.eq(T.count(st, SKIN), 1, "水還在")
	local wake = T.act(st, { action = "put_out", target = "一片火", with = H.no(st, SKIN) })
	T.check(wake:find("^把水囊裡的水潑在火上，澆熄了 %d+ 處；伸手搆得到的地方") and wake:find("；水囊空了$"),
		"潑水：撲了幾格、那一片還剩多少（裁定 3）：" .. wake)
	T.eq(T.count(st, "island_items:waterskin_empty"), 1, "水囊空了")
	cleanup()
	T.eq(name_at(vector.offset(g, 2, -1, 0)), SCORCHED, "被澆熄的那一格：草已經燒掉了")

	-- 拍打：沒有風，火是慢慢往外燒的矮火
	dry_weather(0)
	st.held = { { name = "island_items:branches", count = 1 } }
	island_fire.ignite(vector.offset(g, -2, 0, 0))
	T.wait(burning_beside, 20, "草燒起來")
	wake = T.act(st, { action = "put_out", target = "一片火", with = H.no(st, "island_items:branches") })
	T.check(wake:find("^用枝柴拍熄了 %d+ 處火；伸手搆得到的地方"), "拍打：" .. wake)
	cleanup()

	-- 身上沒有撲得了火的東西：with 沒得寫，照實講（R9）；寫了用不上的東西也照實講
	dry_weather(0)
	st.held = { { name = "island_items:rice", count = 1 } }
	island_fire.ignite(vector.offset(g, 0, 0, 2))
	T.wait(burning_beside, 20, "草燒起來")
	T.eq(T.act(st, { action = "put_out", target = "一片火" }), "with 沒寫撲火的東西，沒撲", "空手")
	local rice = H.no(st, "island_items:rice")
	T.eq(T.act(st, { action = "put_out", target = "一片火", with = rice }),
		rice .. " 米（一斤裝）在身上，可是它不是裝著水的容器、枝柴或布，沒撲", "米撲不了火（R6）")
	cleanup()

	-- 營火：一格水潑熄，沒燒完的柴留在原地
	island_weather.force = { rate = 0, temp = 24, wind = 0, dry_h = 0, moist = 1 } -- 草是濕的，不會延燒
	local camp = vector.offset(g, 1, 0, 0)
	core.set_node(camp, { name = "island_nodes:campfire" })
	island_nodes.light_fire(camp, 6 * 3600, 1)
	-- 火不在手邊（R5）：回報它在哪，不走過去
	st.held = { { name = "island_items:waterskin_full", count = 1 } }
	st.obj:set_pos(vector.offset(g, -5, 0, 0))
	T.sleep(1)
	wake = T.act(st, { action = "put_out", target = H.node(st, "group:fire"), with = H.no(st, SKIN) })
	T.check(wake:find("在東 6 公尺外", 1, true) and wake:find("伸手搆不到，沒撲$"), "營火在六公尺外：" .. wake)
	T.eq(T.count(st, SKIN), 1, "水沒潑")
	st.obj:set_pos(g)
	T.sleep(1)
	wake = T.act(st, { action = "put_out", target = H.node(st, "group:fire"), with = H.no(st, SKIN) })
	T.check(wake:find("潑在火上，火熄了", 1, true), "潑熄營火：" .. wake)
	T.eq(name_at(camp), "air", "營火沒了")
	T.speed()
	T.remove(st)
	cleanup()
end)

case("沒有人在旁邊的火照樣燒；重開機接著燒；每一步處理的件數不超過上限", function()
	local g = arena(480, 60, 14)
	dry_weather(5, 270)
	-- 附近沒有任何角色、動物：延燒只靠登記表和世界時鐘
	island_fire.ignite(vector.offset(g, -8, 0, 0))
	T.wait(function() return island_fire.count() > 3 end, 20, "燒起來")
	local before = island_fire.stats()
	-- 存檔、丟掉記憶體、重讀（等同重開伺服器）
	island_fire.reload()
	T.check(island_fire.count() > 0, "重讀之後還在燒（" .. before.burning .. " → " .. island_fire.count() .. "）")
	T.wait(burnt_out, 240, "燒到沒得燒")
	core.load_area(vector.offset(g, -14, -1, -14), vector.offset(g, 14, 1, 14))
	local scorched = #core.find_nodes_in_area(vector.offset(g, -14, -1, -14), vector.offset(g, 14, -1, 14), { SCORCHED })
	T.check(scorched > 300, "整片草地燒成焦地（" .. scorched .. " 格）")
	T.eq(name_at(vector.offset(g, 13, -1, 0)), SAND, "沙帶外面沒燒到")
	local s = island_fire.stats()
	T.check(s.max_events <= island_fire.model.CFG.events_per_step, "單步件數沒超過上限（" .. s.max_events .. "）")
	core.log("action", ("[selftest] 　延燒量測（真的地圖）：累計燒起 %d 格；單步最久 %.1f ms、最多 %d 件、最多落後 %.0f 模擬秒")
		:format(s.ignited, s.max_ms, s.max_events, s.max_lag_s))
	cleanup()
end)

case("擋火的光地：角色自己先挖掉火堆四周的草皮再生火，火星點不著地上；沒挖就生在乾草地上會延燒（生火不替角色清地）", function()
	local g = kept_arena(290, 60, 10)
	dry_weather(3)
	local function flint() -- 每個人一份（身上的東西是同一張表，共用會被前一個人用掉）
		return { { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 1 } }
	end
	-- 火要生在 S；它四周八格的草皮一格一格挖掉（dig，at 寫那一格）。挖的人站在那一格再往外一格，
	-- 自己腳下不是要挖的那一圈
	local S = vector.offset(g, -3, 0, 0)
	for dx = -1, 1 do
		for dz = -1, 1 do
			if dx ~= 0 or dz ~= 0 then
				local stand
				if dx ~= 0 then
					stand = vector.offset(S, dx * 2, 0, dz)
				else
					stand = vector.offset(S, 0, 0, dz * 2)
				end
				local digger = T.actor(stand, {})
				T.eq(T.intent(digger, { action = "dig", at = H.at(vector.offset(S, dx, -1, dz)) }, 40), "挖起了一堆土",
					("挖掉 (%d,%d) 的草皮"):format(dx, dz))
				T.remove(digger)
				T.eq(name_at(vector.offset(S, dx, -1, dz)), "air", ("(%d,%d) 的草皮挖走了"):format(dx, dz))
			end
		end
	end
	-- 生火的人站在 S 西邊挖好的坑裡；火生在哪一格由他寫（at＝S）
	local st = T.actor(vector.offset(S, -1, -1, 0), flint())
	T.sleep(1)
	local function kit(who)
		return H.nos(who, "island_items:flint_steel", "island_items:branches")
	end
	-- 沒寫火生在哪裡（R1）、沒寫用什麼生（R9）、那一格太遠（R5）、那一格有東西（R12）：都沒生、柴沒動
	T.eq(T.act(st, { action = "start_fire", with = kit(st) }, 60), "沒寫火生在哪裡，沒生火", "沒寫落點")
	T.check(T.act(st, { action = "start_fire", at = H.at(S) }, 60):find("^with 沒寫取火的東西；身上的取火的東西有 "),
		"沒寫用什麼生：" .. tostring(st.wake))
	T.check(T.act(st, { action = "start_fire", with = kit(st), at = H.at(vector.offset(S, 9, 0, 0)) }, 60)
		:find("離這裡 %d+ 公尺，伸手搆不到，沒生火$"), "落點太遠：" .. tostring(st.wake))
	local taken = T.act(st, { action = "start_fire", with = kit(st), at = H.at(vector.offset(S, 0, -1, 0)) }, 60)
	T.check(taken:find(H.at(vector.offset(S, 0, -1, 0)) .. " 那一格有", 1, true) and taken:find("，沒生火$"),
		"那一格有東西：不換一格、不清地：" .. taken)
	T.eq(T.count(st, "island_items:branches"), 1, "柴沒動")
	T.eq(name_at(S), "air", "還沒有火")
	local lit = T.act(st, { action = "start_fire", with = kit(st), at = H.at(S) }, 60)
	T.check(lit:find("^火生起來了，在 " .. H.at(S):gsub("%p", "%%%0") .. "，是 %[%d+%]$"), "生火就只是生火：" .. lit)
	T.remove(st)
	T.eq(name_at(S), "island_nodes:campfire", "火生在 S")
	T.eq(name_at(vector.offset(S, 0, -1, 0)), GRASS, "火堆底下那一格沒動")
	for round = 1, 300 do
		T.check(island_fire.spark_from(S, round), "營火會濺火星")
	end
	T.check(burnt_out(), "四周草皮挖掉的營火：三百輪（兩天）都沒點著旁邊")
	core.remove_node(S)

	-- 沒挖：同一塊乾草地的另一頭，生火之後地還是草地（世界不替人清地），火星遲早點著旁邊的草
	local st2 = T.actor(vector.offset(g, 3, 0, 0), flint())
	T.sleep(1)
	local camp = vector.offset(g, 4, 0, 0)
	T.check(T.act(st2, { action = "start_fire", with = H.nos(st2, "island_items:flint_steel", "island_items:branches"),
		at = H.at(camp) }, 60):find("^火生起來了"), "生火：" .. tostring(st2.wake))
	T.remove(st2)
	T.eq(name_at(camp), "island_nodes:campfire", "火生在他寫的那一格")
	local grass_left = 0
	for dx = -1, 1 do
		for dz = -1, 1 do
			grass_left = grass_left + (name_at(vector.offset(camp, dx, -1, dz)) == GRASS and 1 or 0)
		end
	end
	T.eq(grass_left, 9, "生火沒動四周的草地（連火堆底下共九格都還是草）")
	local round = 0
	while not island_fire.sim.heap[1] and round < 300 do
		round = round + 1
		island_fire.spark_from(camp, round)
	end
	T.check(round < 300, "沒挖的乾草地：火星點著了旁邊的草（第 " .. round .. " 輪）")
	T.wait(burnt_out, 120, "燒到沒得燒")
	core.remove_node(camp)
	cleanup()
end)

case("開局的貨箱貼著草火不燒，裡面的東西都在（Ken 2027-01-01：暫時不燒）", function()
	local g = kept_arena(290, 90, 8)
	dry_weather(3)
	local crate = vector.offset(g, -2, 0, -2)
	island_crate.place(crate, { { name = "island_items:axe", count = 1 }, { name = "island_items:branches", count = 5 } })
	island_fire.ignite(vector.offset(crate, 1, 0, 0))
	T.wait(function() return island_fire.count() > 0 end, 20, "貨箱旁邊的草燒起來")
	T.wait(burnt_out, 240, "燒到沒得燒")
	T.eq(name_at(vector.offset(crate, 1, -1, 0)), SCORCHED, "貨箱旁邊的草燒掉了")
	T.eq(name_at(crate), "island_items:crate", "貨箱還在")
	T.eq(island_crate.count(crate, "island_items:branches"), 5, "貨箱裡的枝柴沒燒掉")
	T.eq(island_crate.count(crate, "island_items:axe"), 1, "貨箱裡的斧頭還在")
	core.remove_node(crate)
	cleanup()
end)

case("剛燒起來就澆熄的木箱還是木箱，裡面的東西都在（不會變成開局的貨箱）", function()
	local g = kept_arena(260, 60, 6)
	dry_weather(0)
	-- 木箱擺在一塊沙地中間：只燒點著的那一格
	local chest = vector.offset(g, 0, 0, 0)
	for dx = -2, 2 do
		for dz = -2, 2 do
			core.set_node(vector.offset(chest, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(chest, { name = "island_nodes:wooden_chest", param2 = 2 })
	island_crate.put(chest, "island_items:branches", 5)
	island_crate.put(chest, "island_items:axe", 1)
	island_fire.ignite(chest)
	T.wait(function() return name_at(chest) == FLAME end, 20, "木箱燒起來")
	T.check(island_fire.put_out(chest), "澆熄")
	T.eq(name_at(chest), "island_nodes:wooden_chest", "還是木箱")
	T.eq(core.get_node(chest).param2, 2, "朝向也一樣")
	T.eq(island_crate.count(chest, "island_items:branches"), 5, "裡面的枝柴還在")
	T.eq(island_crate.count(chest, "island_items:axe"), 1, "裡面的斧頭還在")
	core.remove_node(chest)
	cleanup()
end)
