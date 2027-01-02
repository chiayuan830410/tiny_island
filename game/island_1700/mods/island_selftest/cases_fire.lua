-- 火的延燒（SPEC §3.5.4）在真的地圖上：營火的火星、風向、雨、屋頂、燒完的結果、撲滅、燒傷、
-- 沒有人在旁邊的火、重開機、每步的上限。規則本身的算數在 cases_pure.lua。

local case, T = island_selftest.case, island_selftest.T

local GRASS, SAND, FLAME = "island_nodes:grass", "island_nodes:sand", "island_nodes:flame"
local SCORCHED = "island_nodes:scorched"
local MOAT = 3 -- 場地外圍鋪幾格沙（風大時火焰搆得到隔一格，三格才保險）

-- 測試場地：一塊半徑 r 的平草地，外圍一圈沙——火燒不出去，不會把別的案例的地也燒了。
-- 回傳中心的站立座標（草地上方那一格）。
-- 草不燒了（Ken 2027-01-02，SPEC §3.5.4），世界裡沒有一片自己燒得開的地；火藥、燒傷、撲滅、屋頂那些案例
-- 要一片火當引子，場地裡的草地暫時當回燃料（island_fire.test_surface；cleanup 還原）。
-- 驗「草不燒」的案例開場後叫 real_rules() 關掉
local function arena(cx, cz, r)
	local g = T.flat(cx, cz, r)
	island_fire.test_surface(GRASS, "grass")
	for dx = -r, r do
		for dz = -r, r do
			if math.max(math.abs(dx), math.abs(dz)) > r - MOAT then
				core.set_node({ x = cx + dx, y = g.y - 1, z = cz + dz }, { name = SAND })
			end
		end
	end
	return g
end

-- 聽爆竹的人要活著：草會延燒到場邊，沙不燒。草緣離觀察者要超過燙傷距離，爆竹響仍在 200 m 內聽得到
local function arena_hear(cx, cz)
	local g = arena(cx, cz, 16)
	for dx = -16, 16 do
		for dz = -16, 16 do
			if math.max(math.abs(dx), math.abs(dz)) > 7 then
				core.set_node({ x = cx + dx, y = g.y - 1, z = cz + dz }, { name = SAND })
			end
		end
	end
	return g
end

local function hearer_on_sand(g)
	return T.actor(vector.offset(g, 12, 0, 0), {})
end

-- 乾季的天氣：很久沒下雨、草枯透了。from＝風從哪個方位來（度）
local function dry_weather(wind, from)
	island_weather.force = { rate = 0, temp = 24, wind = wind or 0, wind_from = from or 270, dry_h = 1000, moist = 0.1 }
end

-- 這一案照世界真正的規則跑：草地不是燃料
local function real_rules()
	island_fire.test_surface(GRASS, nil)
end

-- 收場：把還在燒的全弄熄、還排著的事清掉，天氣還原
local function cleanup()
	island_weather.force = nil
	real_rules()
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

case("營火的火星：生在沙地上、生在乾草地上都不延燒（草不燒，Ken 2027-01-02）", function()
	local g = kept_arena(330, 60, 10)
	real_rules()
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
	-- 乾透的草地上：一樣三百輪，旁邊的草點不著
	local on_grass = vector.offset(g, 3, 0, 0)
	core.set_node(on_grass, { name = "island_nodes:campfire" })
	for round = 1, 300 do
		T.check(island_fire.spark_from(on_grass, round), "營火會濺火星")
	end
	T.check(burnt_out(), "乾草地上的營火：三百輪（兩天）都沒點著旁邊的草")
	T.pass(30, 30)
	T.eq(island_fire.count(), 0, "沒有東西在燒")
	local grass = 0
	for dx = -6, 6 do
		for dz = -6, 6 do
			grass = grass + (name_at(vector.offset(g, dx, -1, dz)) == GRASS and 1 or 0)
		end
	end
	T.eq(grass, 13 * 13 - 9, "草地一格都沒少（沙地那九格除外）")
	T.eq(name_at(on_grass), "island_nodes:campfire", "營火自己還在燒")
	T.eq(#core.find_nodes_in_area(vector.offset(g, -12, 0, -12), vector.offset(g, 12, 3, 12), { FLAME }), 0,
		"沒有火焰方塊")
	core.remove_node(on_grass)
	cleanup()
end)

case("自然植被裡只有樹葉會燒：火湊上草、灌叢、竹都點不著；樹葉點得著，燒完沒了，底下的草地沒事", function()
	local g = kept_arena(330, 120, 8)
	real_rules()
	dry_weather(3)
	local bush, bamboo, leaf = vector.offset(g, -2, 0, 0), vector.offset(g, 2, 0, 0), vector.offset(g, 0, 0, 3)
	core.set_node(bush, { name = "island_nodes:bush" })
	core.set_node(bamboo, { name = "island_nodes:bamboo" })
	core.set_node(leaf, { name = "island_nodes:leaves_camphor" })
	-- 火直接湊上去（island_fire.ignite：那一格是燃料就燒起來）
	island_fire.ignite(g)
	island_fire.ignite(bush)
	island_fire.ignite(bamboo)
	island_fire.ignite(leaf)
	T.wait(function() return name_at(leaf) == FLAME end, 20, "樹葉燒起來")
	T.eq(island_fire.count(), 1, "在燒的只有樹葉那一格")
	T.eq(name_at(g), "air", "草地上方沒有火焰")
	T.eq(name_at(bush), "island_nodes:bush", "灌叢沒點著")
	T.eq(name_at(bamboo), "island_nodes:bamboo", "竹沒點著")
	T.wait(burnt_out, 240, "樹葉燒完")
	T.eq(name_at(leaf), "air", "樹葉燒掉了")
	T.eq(name_at(bush), "island_nodes:bush", "樹葉燒完，灌叢還在")
	T.eq(name_at(bamboo), "island_nodes:bamboo", "竹還在")
	T.eq(#core.find_nodes_in_area(vector.offset(g, -5, -1, -5), vector.offset(g, 5, -1, 5), { SCORCHED }), 0, "沒有焦地")
	T.eq(name_at(vector.offset(leaf, 0, -1, 0)), GRASS, "樹葉底下的草地沒事")
	core.remove_node(bush)
	core.remove_node(bamboo)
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

case("屋頂著火：地上的火（測試場地的引火草）燒上茅草頂和竹牆；土牆不燒；燒完的結果——灌叢、竹、樹幹還在，木柱剩殘柴、木箱裡燒不掉的留下", function()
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
	-- 自己做的木箱：一把斧頭（燒不掉）、枝柴（會燒）。開局的貨箱會燒，見後面那一個案例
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
	T.eq(name_at(bush), "island_nodes:bush", "灌叢不燒，還在")
	T.eq(name_at(bamboo), "island_nodes:bamboo", "竹不燒，還在")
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
	core.remove_node(bush)
	core.remove_node(bamboo)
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
	local pig = T.animal("pig", vector.offset(g, 2, 0.5, 2))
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
	T.eq(T.act(st, { action = "put_out", with = T.item(st, SKIN) }), "沒寫要撲哪一堆火，沒撲", "沒寫對象")
	T.eq(T.intent(st, { action = "put_out", target = "火", with = T.item(st, SKIN) }), "對象寫的是「火」，沒有編號，沒撲", "寫了名字")
	island_fire.ignite(vector.offset(g, 2, 0, 0))
	T.wait(burning_beside, 20, "草燒起來")
	-- 沒寫用什麼撲（R9）：列出身上潑得了的，不替他潑
	local lack = T.act(st, { action = "put_out", target = "一片火" })
	T.check(lack:find("^with 沒寫撲火的東西；身上的撲火的東西有 ") and lack:find("水囊（滿），沒撲$"), "沒寫用什麼撲：" .. lack)
	T.eq(T.count(st, SKIN), 1, "水還在")
	local wake = T.act(st, { action = "put_out", target = "一片火", with = T.item(st, SKIN) })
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
	wake = T.act(st, { action = "put_out", target = "一片火", with = T.item(st, "island_items:branches") })
	T.check(wake:find("^用枝柴拍熄了 %d+ 處火；伸手搆得到的地方"), "拍打：" .. wake)
	cleanup()

	-- 身上沒有撲得了火的東西：with 沒得寫，照實講（R9）；寫了用不上的東西也照實講
	dry_weather(0)
	st.held = { { name = "island_items:rice", count = 1 } }
	island_fire.ignite(vector.offset(g, 0, 0, 2))
	T.wait(burning_beside, 20, "草燒起來")
	T.eq(T.act(st, { action = "put_out", target = "一片火" }), "with 沒寫撲火的東西，沒撲", "空手")
	local rice = T.item(st, "island_items:rice")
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
	wake = T.act(st, { action = "put_out", target = T.node(st, "group:fire"), with = T.item(st, SKIN) })
	T.check(wake:find("在東 6 公尺外", 1, true) and wake:find("伸手搆不到，沒撲$"), "營火在六公尺外：" .. wake)
	T.eq(T.count(st, SKIN), 1, "水沒潑")
	st.obj:set_pos(g)
	T.sleep(1)
	wake = T.act(st, { action = "put_out", target = T.node(st, "group:fire"), with = T.item(st, SKIN) })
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

case("生火不替角色清地：挖掉四周草皮再生火、沒挖就生在乾草地上，火星都點不著地上（草不燒）", function()
	local g = kept_arena(290, 60, 10)
	real_rules()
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
				T.eq(T.intent(digger, { action = "dig", at = T.at(vector.offset(S, dx, -1, dz)) }, 40), "挖起了一堆土",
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
		return T.items(who, "island_items:flint_steel", "island_items:branches")
	end
	-- 沒寫火生在哪裡（R1）、沒寫用什麼生（R9）、那一格太遠（R5）、那一格有東西（R12）：都沒生、柴沒動
	T.eq(T.act(st, { action = "start_fire", with = kit(st) }, 60), "沒寫火生在哪裡，沒生火", "沒寫落點")
	T.check(T.act(st, { action = "start_fire", at = T.at(S) }, 60):find("^with 沒寫取火的東西；身上的取火的東西有 "),
		"沒寫用什麼生：" .. tostring(st.wake))
	T.check(T.act(st, { action = "start_fire", with = kit(st), at = T.at(vector.offset(S, 9, 0, 0)) }, 60)
		:find("離這裡 %d+ 公尺，伸手搆不到，沒生火$"), "落點太遠：" .. tostring(st.wake))
	local under = vector.offset(S, 0, -1, 0)
	local taken = T.act(st, { action = "start_fire", with = kit(st), at = T.at(under) }, 60)
	T.eq(taken, T.at(under) .. " 那一格是實心的" .. island_refs.cell_zh(under) .. "，火要生在空的格子裡，它正上方 " .. T.at(S) .. " 是空的，沒生火",
		"那一格是地：不換一格、不清地")
	T.eq(T.count(st, "island_items:branches"), 1, "柴沒動")
	T.eq(name_at(S), "air", "還沒有火")
	local lit = T.act(st, { action = "start_fire", with = kit(st), at = T.at(S) }, 60)
	T.check(lit:find("^火生起來了，在 " .. T.at(S):gsub("%p", "%%%0") .. "，是 %[%d+%]$"), "生火就只是生火：" .. lit)
	T.remove(st)
	T.eq(name_at(S), "island_nodes:campfire", "火生在 S")
	T.eq(name_at(vector.offset(S, 0, -1, 0)), GRASS, "火堆底下那一格沒動")
	for round = 1, 300 do
		T.check(island_fire.spark_from(S, round), "營火會濺火星")
	end
	T.check(burnt_out(), "四周草皮挖掉的營火：三百輪（兩天）都沒點著旁邊")
	core.remove_node(S)

	-- 沒挖：同一塊乾草地的另一頭，生火之後地還是草地（世界不替人清地），火星一樣點不著旁邊的草
	local st2 = T.actor(vector.offset(g, 3, 0, 0), flint())
	T.sleep(1)
	local camp = vector.offset(g, 4, 0, 0)
	T.check(T.act(st2, { action = "start_fire", with = T.items(st2, "island_items:flint_steel", "island_items:branches"),
		at = T.at(camp) }, 60):find("^火生起來了"), "生火：" .. tostring(st2.wake))
	T.remove(st2)
	T.eq(name_at(camp), "island_nodes:campfire", "火生在他寫的那一格")
	local grass_left = 0
	for dx = -1, 1 do
		for dz = -1, 1 do
			grass_left = grass_left + (name_at(vector.offset(camp, dx, -1, dz)) == GRASS and 1 or 0)
		end
	end
	T.eq(grass_left, 9, "生火沒動四周的草地（連火堆底下共九格都還是草）")
	for round = 1, 300 do
		T.check(island_fire.spark_from(camp, round), "營火會濺火星")
	end
	T.check(burnt_out(), "沒挖的乾草地：三百輪（兩天）都沒點著旁邊的草")
	core.remove_node(camp)
	cleanup()
end)

case("開局的貨箱會燒：點著之後燒完，燒不掉的東西留在原地", function()
	local g = kept_arena(290, 90, 8)
	dry_weather(0)
	local crate = vector.offset(g, 0, 0, 0)
	for dx = -2, 2 do
		for dz = -2, 2 do
			core.set_node(vector.offset(crate, dx, -1, dz), { name = SAND })
		end
	end
	island_crate.place(crate, { { name = "island_items:axe", count = 1 }, { name = "island_items:branches", count = 5 } })
	local st = T.actor(vector.offset(g, 4, 0, 0), {})
	island_fire.ignite(crate)
	T.wait(function() return name_at(crate) == FLAME end, 20, "貨箱燒起來")
	T.wait(function() return name_at(crate) ~= FLAME and name_at(crate) ~= "island_items:crate" end, 60, "貨箱燒完")
	T.eq(name_at(crate), "air", "貨箱燒掉了")
	local left = {}
	for _, o in ipairs(core.get_objects_inside_radius(g, 8)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			local stack = ItemStack(le.itemstring)
			left[stack:get_name()] = (left[stack:get_name()] or 0) + stack:get_count()
		end
	end
	T.eq(left["island_items:axe"], 1, "貨箱裡的斧頭留在原地")
	T.eq(left["island_items:branches"], nil, "貨箱裡的枝柴燒掉了")
	cleanup()
	T.remove(st)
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

-- ------------------------------------------------------------------
-- 火碰到火藥（SPEC §3.5.1「火藥與鳥槍」、§3.5.4）
-- ------------------------------------------------------------------
local PACK, BARREL, CRACKER = "island_nodes:powder_pack", "island_nodes:powder_barrel", "island_nodes:firecracker"
local POWDER, CORD, LIT, GUN = "island_items:gunpowder", "island_items:matchcord",
	"island_items:matchcord_lit", "island_items:matchlock"

local function clear_animals(g)
	for _, o in ipairs(core.get_objects_inside_radius(g, 40)) do
		local le = o:get_luaentity()
		if le and le._sp then
			island_animals.remove(le)
		end
	end
end

local function on_ground(g, itemname)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(g, 20)) do
		local le = o:get_luaentity()
		local stack = le and le.name == "__builtin:item" and ItemStack(le.itemstring)
		if stack and stack:get_name() == itemname then
			n = n + stack:get_count()
		end
	end
	return n
end

case("火碰到擺著的火藥包：立刻炸、那一格不變成火焰；旁邊的火藥包不跟著炸", function()
	local g = arena(360, 200, 10)
	clear_animals(g)
	dry_weather(0)
	local pack = vector.offset(g, 0, 0, 0)
	local other = vector.offset(g, 2, 0, 0)
	core.set_node(pack, { name = PACK })
	core.set_node(other, { name = PACK })
	local st = T.actor(vector.offset(g, 1, 0, 0), {})
	island_fire.ignite(pack)
	T.wait(function() return name_at(pack) == "air" end, 20, "火藥包炸了")
	T.check(name_at(pack) ~= FLAME, "炸了的那一格不是火焰")
	T.eq(name_at(other), PACK, "旁邊的火藥包還在，要等火燒到才炸")
	T.check(#(st.body.wounds or {}) >= 1, "旁邊的人被炸到")
	T.check((st.wake or ""):find("被火引爆的火藥炸中", 1, true), "火引爆不寫任何人：" .. tostring(st.wake))
	core.remove_node(other)
	cleanup()
	T.remove(st)
end)

case("旁邊已經有火焰時擺火藥包：立刻炸，回報不是安好了", function()
	local g = arena(360, 260, 8)
	clear_animals(g)
	dry_weather(0)
	-- 草只燒 15 模擬秒，擺一件拿得起來的東西要 60 模擬秒：火焰要靠燒得久的竹構件留著
	local pack = vector.offset(g, 0, 0, -1)
	local wall = vector.offset(g, 0, 0, -2)
	for _, p in ipairs({ g, pack, wall }) do
		core.set_node(vector.offset(p, 0, -1, 0), { name = SAND })
		core.set_node(p, { name = "air" })
	end
	core.set_node(wall, { name = "island_nodes:bamboo_wall" })
	-- 先讓人站穩再點火：站穩最多等 20 秒，免得火焰在擺之前就燒完
	local st = T.actor(g, { { name = PACK, count = 1 } })
	island_fire.ignite(wall)
	T.wait(function() return name_at(wall) == FLAME end, 20, "北邊鄰格火焰燒起來")
	-- 牆離人 2 m，火焰一燒起來就在燙人的 3 m 內：身體這一拍會打斷手上的事。
	-- 同一檔熱只打斷一次，所以先等到這一次已經響過，再擺，擺的 60 模擬秒才不會被同一句近火打斷
	T.wait(function()
		-- 火先熄了、人倒下或死了，都不能假裝已經警覺過還繼續擺
		T.check(name_at(wall) == FLAME, "人警覺之前牆還在燒")
		T.check(not st.dead and st.act.kind ~= "down", "人警覺之前還活著、還能做事：" .. tostring(st.wake))
		return st.heat_alerted == "near"
			or (st.wake or ""):find("火燒到身邊了，熱得皮膚發痛", 1, true)
	end, 40, "身邊的火讓人警覺")
	T.check(not st.dead and st.act.kind ~= "down", "警覺之後人還活著、還能做事：" .. tostring(st.wake))
	-- 炸可能把人打倒：T.intent 只等 idle／死，倒下會等到逾時，所以自己等做完
	T.start(st, { action = "place", target = T.item(st, PACK), at = T.at(pack) })
	-- 擺之前那一格本來就是空的：只看「不是火藥包」會把沒擺成就當成炸了
	local saw_pack = false
	T.wait(function()
		if name_at(pack) == PACK then
			saw_pack = true
		end
		local ended = st.dead or st.act.kind == "idle" or st.act.kind == "down"
		local wake = st.wake or ""
		-- 炸可能跟擺下去發生在同一步，格子來不及被讀成火藥包；那時要看到動作結束、回報有炸、格子是空的
		return ended and name_at(pack) == "air" and (saw_pack or wake:find("炸", 1, true))
	end, 40, "火藥包擺下去或立刻炸了")
	T.eq(name_at(pack), "air", "擺下去就炸，那一格沒了")
	local wake = st.wake or ""
	T.check(wake ~= "把火藥包安好了", "回報不是安好了：" .. wake)
	T.check(wake:find("炸", 1, true), "回報講炸了：" .. wake)
	core.remove_node(wall)
	cleanup()
	T.remove(st)
end)

case("火碰到擺著的爆竹：照竹搭的構件燒；提早弄熄爆竹還在、不響；燒完才響", function()
	local g = arena_hear(360, 230)
	clear_animals(g)
	dry_weather(0)
	local cracker = vector.offset(g, 0, 0, 0)
	core.set_node(cracker, { name = CRACKER })
	local st = hearer_on_sand(g)
	-- 慢檔：一半的燃燒時間拉得開，提早弄熄不跟燒完搶
	T.speed("1/20")
	island_fire.ignite(cracker)
	T.wait(function() return name_at(cracker) == FLAME end, 20, "爆竹燒起來")
	T.pass(60, 30)
	T.check(island_fire.put_out(cracker), "還沒燒到一半就弄熄")
	T.eq(name_at(cracker), CRACKER, "提早弄熄，爆竹還在")
	T.check(not (st.wake or ""):find("爆竹", 1, true), "提早弄熄不響：" .. tostring(st.wake))
	T.speed()
	island_fire.ignite(cracker)
	T.wait(function() return name_at(cracker) == "air" end, 20, "爆竹燒完")
	T.check(not st.dead, "聽的人還活著：" .. tostring(st.dead))
	T.check((st.heard and table.concat(st.heard, "｜"):find("爆竹", 1, true))
		or (st.wake or ""):find("爆竹", 1, true), "燒完才響：" .. tostring(st.wake) .. "／" .. tostring(st.heard))
	T.eq(#(st.body.wounds or {}), 0, "爆竹不傷人")
	cleanup()
	T.remove(st)
end)

case("火碰到掉在地上的火藥包：在那個位置炸，不是只把東西刪掉", function()
	local g = arena(390, 200, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	local at = vector.offset(g, 0, 0.5, 0)
	island_items.drop(at, PACK, 1)
	T.sleep(1)
	T.eq(on_ground(g, PACK), 1, "火藥包在地上")
	-- 放在火藥包同一格：水牛會走，晚一點就可能走出七格
	local ox = T.animal("buffalo", vector.offset(g, 0, 0.5, 0))
	T.check(ox, "水牛放得上去")
	T.wait(function()
		local p = ox.object and ox.object:get_pos()
		return p and math.floor(p.y + 0.51) == g.y
	end, 5, "水牛站穩")
	island_fire.ignite(g)
	T.wait(function() return on_ground(g, PACK) == 0 end, 20, "地上的火藥包沒了")
	local body = ox.object and island_animals.body_of(ox)
	T.check(body and body.wounds and #body.wounds >= 1, "炸到旁邊的動物，不是只刪掉東西")
	island_animals.remove(ox)
	cleanup()
	T.remove(st)
end)

case("一份火藥碰到火：燒掉，不炸", function()
	local g = arena(390, 230, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	island_items.drop(vector.offset(g, 0, 0.5, 0), POWDER, 1)
	T.sleep(1)
	T.eq(on_ground(g, POWDER), 1, "火藥在地上")
	island_fire.ignite(g)
	T.wait(function() return on_ground(g, POWDER) == 0 end, 20, "火藥燒掉了")
	T.eq(#(st.body.wounds or {}), 0, "一份火藥不炸")
	cleanup()
	T.remove(st)
end)

-- 地上某一種掉落物的實體；沒有＝nil
local function dropped_obj(g, itemname)
	for _, o in ipairs(core.get_objects_inside_radius(g, 20)) do
		local le = o:get_luaentity()
		local stack = le and le.name == "__builtin:item" and ItemStack(le.itemstring)
		if stack and stack:get_name() == itemname then
			return o
		end
	end
end

-- 地上某一種掉落物有幾件實體（疊在一起算一件）
local function dropped_n(g, itemname)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(g, 20)) do
		local le = o:get_luaentity()
		local stack = le and le.name == "__builtin:item" and ItemStack(le.itemstring)
		if stack and stack:get_name() == itemname then
			n = n + 1
		end
	end
	return n
end

-- 這一格還要燒幾模擬秒；已經不在燒＝0
local function burn_left(cell)
	local c = island_fire.sim.cells[island_fire.Sim.hash(cell.x, cell.y, cell.z)]
	return c and (c.out - island_clock.now()) or 0
end

-- 腳下那一格：跟走路、island_fire 同一格
local function foot_cell(pos)
	return { x = math.floor(pos.x + 0.5), y = math.floor(pos.y + 0.51), z = math.floor(pos.z + 0.5) }
end

case("火碰到掉在地上的爆竹：腳下那一格有東西＝留在地上，這一次不燒也不響", function()
	local g = arena_hear(420, 200)
	clear_animals(g)
	dry_weather(0)
	local st = hearer_on_sand(g)
	-- 油燈不擋路，掉落物落到草上；腳下那一格仍是油燈佔著。油燈不在燃料表裡，火點不著這一格
	core.set_node(g, { name = "island_nodes:oil_lamp" })
	-- 掉在格子靠東邊：火焰點在東鄰格才進得了 1 m。東西在格子正中、火焰在鄰格中心時約 1.12 m，on_ignite 看不到
	island_items.drop(vector.offset(g, 0.45, 0.5, 0), CRACKER, 1)
	T.sleep(1)
	T.eq(on_ground(g, CRACKER), 1, "爆竹在地上")
	local obj = dropped_obj(g, CRACKER)
	T.check(obj and obj:get_pos(), "找得到地上的爆竹")
	local ipos = obj:get_pos()
	-- 落地後定在靠東邊：火焰鄰格才在 1 m 內。東西若回到格子正中，鄰格火焰約 1.12 m，on_ignite 看不到
	obj:set_pos({ x = g.x + 0.45, y = ipos.y, z = g.z })
	ipos = obj:get_pos()
	local under = foot_cell(ipos)
	T.eq(name_at(under), "island_nodes:oil_lamp", "腳下那一格有東西")
	local flame = vector.offset(g, 1, 0, 0)
	local dist = vector.distance(ipos, flame)
	T.check(dist <= 1.0, ("火焰那一格離爆竹 %.2f m，要在 1 m 內"):format(dist))
	island_fire.ignite(flame)
	T.wait(function()
		return name_at(flame) == FLAME or island_fire.count() > 0
	end, 20, "火焰真的燒起來")
	T.check(name_at(flame) == FLAME or island_fire.count() > 0, "火焰真的燒起來")
	T.pass(30, 20)
	T.eq(on_ground(g, CRACKER), 1, "那一格有東西，爆竹留在地上")
	T.check(name_at(under) ~= CRACKER, "沒有擺回地上")
	T.check(not (st.wake or ""):find("爆竹", 1, true), "這一次不響：" .. tostring(st.wake))
	core.remove_node(g)
	cleanup()
	T.remove(st)
end)

case("火碰到擺著的火藥桶：立刻炸、那一格不變成火焰", function()
	local g = arena(420, 230, 10)
	clear_animals(g)
	dry_weather(0)
	local barrel = vector.offset(g, 0, 0, 0)
	core.set_node(barrel, { name = BARREL })
	local st = T.actor(vector.offset(g, 1, 0, 0), {})
	island_fire.ignite(barrel)
	T.wait(function() return name_at(barrel) == "air" end, 20, "火藥桶炸了")
	T.check(name_at(barrel) ~= FLAME, "炸了的那一格不是火焰")
	T.check(#(st.body.wounds or {}) >= 1, "旁邊的人被炸到")
	T.check((st.wake or ""):find("被火引爆的火藥炸中", 1, true), "火引爆不寫任何人：" .. tostring(st.wake))
	cleanup()
	T.remove(st)
end)

case("火碰到掉在地上的火藥桶：在那個位置炸，不是只把東西刪掉", function()
	local g = arena(450, 200, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	island_items.drop(vector.offset(g, 0, 0.5, 0), BARREL, 1)
	T.sleep(1)
	T.eq(on_ground(g, BARREL), 1, "火藥桶在地上")
	-- 放在火藥桶同一格：水牛會走，晚一點就可能走出七格
	local ox = T.animal("buffalo", vector.offset(g, 0, 0.5, 0))
	T.check(ox, "水牛放得上去")
	T.wait(function()
		local p = ox.object and ox.object:get_pos()
		return p and math.floor(p.y + 0.51) == g.y
	end, 5, "水牛站穩")
	island_fire.ignite(g)
	T.wait(function() return on_ground(g, BARREL) == 0 end, 20, "地上的火藥桶沒了")
	local body = ox.object and island_animals.body_of(ox)
	T.check(body and body.wounds and #body.wounds >= 1, "炸到旁邊的動物，不是只刪掉東西")
	island_animals.remove(ox)
	cleanup()
	T.remove(st)
end)

case("火碰到掉在地上的爆竹：腳下那一格是空的＝擺回地上當竹搭的構件燒", function()
	local g = arena_hear(450, 230)
	clear_animals(g)
	dry_weather(0)
	local st = hearer_on_sand(g)
	island_items.drop(vector.offset(g, 0, 0.5, 0), CRACKER, 1)
	T.sleep(1)
	T.eq(on_ground(g, CRACKER), 1, "爆竹在地上")
	local obj = dropped_obj(g, CRACKER)
	T.check(obj and obj:get_pos(), "找得到地上的爆竹")
	-- 落地後再記一次：東西可能還在沉，太早記的格子會跟火碰到時對不上
	local under = foot_cell(obj:get_pos())
	T.eq(name_at(under), "air", "腳下那一格是空的")
	-- 火焰點在爆竹所在的站立格：跟掉在地上的火藥包同一條，距離在 1 m 內
	island_fire.ignite(g)
	T.wait(function()
		return name_at(g) == FLAME or island_fire.count() > 0
	end, 20, "火焰真的燒起來")
	T.wait(function()
		return on_ground(g, CRACKER) == 0
	end, 20, "地上的爆竹被擺回腳下那一格")
	T.eq(on_ground(g, CRACKER), 0, "地上的爆竹離開了")
	T.check(name_at(under) == CRACKER or name_at(under) == FLAME,
		("擺回腳下那一格當構件燒（那一格現在是 %s）"):format(name_at(under)))
	-- 十五分鐘的燒引擎案例等不完，跟擺著的爆竹那一案同一套慢檔
	T.speed("1/20")
	T.wait(function() return name_at(under) == FLAME end, 20, "爆竹燒起來")
	T.pass(60, 30)
	T.check(island_fire.put_out(under), "還沒燒到一半就弄熄")
	T.eq(name_at(under), CRACKER, "提早弄熄，爆竹還在")
	T.check(not (st.wake or ""):find("爆竹", 1, true), "提早弄熄不響：" .. tostring(st.wake))
	T.speed()
	island_fire.ignite(under)
	T.wait(function() return name_at(under) == "air" end, 20, "爆竹燒完")
	T.check(not st.dead, "聽的人還活著：" .. tostring(st.dead))
	T.check((st.heard and table.concat(st.heard, "｜"):find("爆竹", 1, true))
		or (st.wake or ""):find("爆竹", 1, true), "燒完才響：" .. tostring(st.wake) .. "／" .. tostring(st.heard))
	T.eq(#(st.body.wounds or {}), 0, "爆竹不傷人")
	cleanup()
	T.remove(st)
end)

case("火碰到掉在地上的爆竹：腳下那一格已經在燒＝擺上去當竹搭的構件燒；草該燒完時還在燒；提早弄熄爆竹還在", function()
	-- 場地要在海平面以上：(510, 230) 的地面在海面下 6 m，鋪出來的是海裡的一個坑，海水十秒內灌滿；
	-- 這一條在慢檔要等 315 模擬秒，聽的人泡在水裡，水漫過頭就溺死，鎖住的區塊跟著放掉，場地讀出來是 ignore
	local g = arena_hear(330, 260)
	clear_animals(g)
	dry_weather(0)
	local st = hearer_on_sand(g)
	T.wait(function() return core.compare_block_status(g, "active") end, 20, "場地區塊啟用")
	-- 5 倍速時草焰可能在測試看到之前就燒完；先降速，丟爆竹時站立格才還在燒
	T.speed("1/20")
	-- 先讓站立格燒起來，再把爆竹丟上去：擺回去時走 reburn，不是剛點著那一格的 ignite
	island_fire.ignite(g)
	T.wait(function() return name_at(g) == FLAME end, 20, "站立格先燒起來")
	T.eq(name_at(g), FLAME, "丟下去之前腳下那一格已經在燒")
	-- 掉在格子靠東邊：鄰格火焰才進得了 1 m。東西在格子正中、火焰在鄰格中心時約 1.12 m，on_ignite 看不到
	island_items.drop(vector.offset(g, 0.45, 0.5, 0), CRACKER, 1)
	local function placed()
		local cell = island_fire.sim.cells[island_fire.Sim.hash(g.x, g.y, g.z)]
		return on_ground(g, CRACKER) == 0 and cell and cell.f == "bamboo_build"
	end
	-- 鄰格若已燒到，掉落當下就會被擺回去；還在地上才補點東鄰格，不靠延燒碰運氣
	T.wait(function()
		return on_ground(g, CRACKER) == 1 or placed()
	end, 20, "爆竹出現在地上，或已被擺回正在燒的那一格")
	local under = g
	if not placed() then
		local obj = dropped_obj(g, CRACKER)
		T.check(obj and obj:get_pos(), "找得到地上的爆竹")
		-- 火焰不擋路，東西該落在草面上；直接放到草面，腳下才是正在燒的站立格，不等物理落地
		obj:set_pos({ x = g.x + 0.45, y = g.y - 0.5, z = g.z })
		under = foot_cell(obj:get_pos())
		T.check(under.x == g.x and under.y == g.y and under.z == g.z, "腳下那一格是原本在燒的站立格")
		T.eq(name_at(under), FLAME, "腳下那一格已經在燒")
		local flame = vector.offset(g, 1, 0, 0)
		local dist = vector.distance(obj:get_pos(), flame)
		T.check(dist <= 1.0, ("火焰那一格離爆竹 %.2f m，要在 1 m 內"):format(dist))
		island_fire.ignite(flame)
		-- 碰到爆竹的必須是東鄰格這一格火焰；不等這一格燒起來，案例不能靠慢速把窗口拉寬而過
		T.wait(function() return name_at(flame) == FLAME end, 20, "東鄰格的火焰燒起來")
		T.eq(name_at(flame), FLAME, "碰到爆竹的是東鄰格那一格火焰")
		T.wait(placed, 20, "地上的爆竹被擺回正在燒的那一格")
	end
	T.eq(on_ground(g, CRACKER), 0, "地上的爆竹離開了")
	T.wait(function() return name_at(under) == FLAME end, 20, "爆竹燒起來")
	-- 慢檔：草最長拖到 smoulder_max_s 也等得完，又拉得開竹構件一半（450 秒），提早弄熄不跟燒完搶
	T.speed("1/20")
	-- 草一格 15 秒，first_spread 最長拖到 smoulder_max_s；過了這段草一定燒完，竹構件 900 秒還在燒
	local grass_done_s = island_fire.model.CFG.smoulder_max_s + island_fire.model.FUELS.grass.burn_s
	T.pass(grass_done_s, 120)
	T.wait(function() return island_fire.stats().lag_s == 0 end, 20, "火跟上時鐘")
	T.eq(name_at(under), FLAME, "草該燒完的時候，爆竹還在燒")
	local burning = island_fire.sim.cells[island_fire.Sim.hash(under.x, under.y, under.z)]
	T.check(burning and burning.f == "bamboo_build", "這一格照竹搭的構件在燒")
	T.check(island_fire.put_out(under), "還沒燒到一半就弄熄")
	T.eq(name_at(under), CRACKER, "提早弄熄，爆竹還在")
	T.check(not (st.wake or ""):find("爆竹", 1, true), "提早弄熄不響：" .. tostring(st.wake))
	T.speed()
	cleanup()
	T.remove(st)
end)

case("火繩、點著的火繩碰到火：燒掉，不炸", function()
	local g = arena(480, 200, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	island_items.drop(vector.offset(g, 0, 0.5, 0), CORD, 1)
	island_items.drop(vector.offset(g, 0.2, 0.5, 0), LIT, 1)
	T.sleep(1)
	T.eq(on_ground(g, CORD), 1, "火繩在地上")
	T.eq(on_ground(g, LIT), 1, "點著的火繩在地上")
	island_fire.ignite(g)
	T.wait(function()
		return on_ground(g, CORD) == 0 and on_ground(g, LIT) == 0
	end, 20, "火繩燒掉了")
	T.eq(#(st.body.wounds or {}), 0, "火繩不炸")
	cleanup()
	T.remove(st)
end)

case("槍碰到火：燒掉，不炸", function()
	local g = arena(480, 230, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	-- 兩把槍都在 FLAMMABLE 同一條，測一把就夠
	island_items.drop(vector.offset(g, 0, 0.5, 0), GUN, 1)
	T.sleep(1)
	T.eq(on_ground(g, GUN), 1, "槍在地上")
	island_fire.ignite(g)
	T.wait(function() return on_ground(g, GUN) == 0 end, 20, "槍燒掉了")
	T.eq(#(st.body.wounds or {}), 0, "槍不炸，旁邊的人沒受傷")
	cleanup()
	T.remove(st)
end)

-- 沙地讓火傳不到面鄰格：只查六面鄰格的實作過不了斜角這一案
local function sand_pad(g, r)
	for dx = -r, r do
		for dz = -r, r do
			core.set_node(vector.offset(g, dx, -1, dz), { name = SAND })
			core.set_node(vector.offset(g, dx, 0, dz), { name = "air" })
			core.set_node(vector.offset(g, dx, 1, dz), { name = "air" })
		end
	end
end

local FACE = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }

local function assert_diag_blast(cx, cz, dx, dy, dz, what)
	local g = arena(cx, cz, 8)
	clear_animals(g)
	dry_weather(0)
	sand_pad(g, 3)
	local pack = vector.offset(g, 0, 0, 0)
	core.set_node(pack, { name = PACK })
	local flame = vector.offset(g, dx, dy, dz)
	-- 斜角那一格放燒得久的竹牆：火焰只留在這一格，沙地傳不出去
	core.set_node(flame, { name = "island_nodes:bamboo_wall" })
	island_fire.ignite(flame)
	T.wait(function() return name_at(flame) == FLAME or name_at(pack) == "air" end, 20, what .. "燒起來或火藥包已炸")
	T.eq(name_at(pack), "air", what .. "引爆火藥包")
	T.check(name_at(pack) ~= FLAME, "炸了的那一格不是火焰")
	T.eq(name_at(flame), FLAME, what .. "那一格是火焰")
	for _, o in ipairs(FACE) do
		T.check(name_at(vector.offset(pack, o[1], o[2], o[3])) ~= FLAME,
			what .. "時面鄰格沒有火焰")
	end
	cleanup()
end

case("斜角鄰格的火焰引爆擺著的火藥包；隔兩格的火焰不炸", function()
	assert_diag_blast(540, 200, 1, 0, 1, "斜角鄰格")
	local g2 = arena(540, 230, 10)
	clear_animals(g2)
	dry_weather(0)
	local pack2 = vector.offset(g2, 0, 0, 0)
	core.set_node(pack2, { name = PACK })
	-- 隔兩格：中間隔一格沙，火傳不過去
	core.set_node(vector.offset(g2, 1, -1, 0), { name = SAND })
	local far = vector.offset(g2, 2, 0, 0)
	island_fire.ignite(far)
	T.wait(function() return name_at(far) == FLAME end, 20, "隔兩格的火焰燒起來")
	T.eq(name_at(far), FLAME, "隔兩格那一格是火焰")
	T.pass(30, 10)
	T.eq(name_at(pack2), PACK, "隔兩格的火焰不炸火藥包")
	core.remove_node(pack2)
	cleanup()
end)

case("斜上鄰格的火焰引爆擺著的火藥包", function()
	assert_diag_blast(420, 200, 1, 1, 0, "斜上鄰格")
end)

case("斜下鄰格的火焰引爆擺著的火藥包", function()
	assert_diag_blast(450, 230, 1, -1, 0, "斜下鄰格")
end)

case("木箱燒掉：裡面的火藥包掉在地上；旁邊還有火焰就照地上的規則炸", function()
	local g = kept_arena(300, 200, 8)
	clear_animals(g)
	dry_weather(0)
	local chest = vector.offset(g, 0, 0, 0)
	for dx = -2, 2 do
		for dz = -2, 2 do
			core.set_node(vector.offset(chest, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(chest, { name = "island_nodes:wooden_chest" })
	island_crate.put(chest, PACK, 1)
	island_crate.put(chest, "island_items:gunpowder", 1)
	island_crate.put(chest, "island_items:axe", 1)
	local st = T.actor(vector.offset(g, 4, 0, 0), {})
	-- 人先站在燙傷距離外：木箱要燒 2700 模擬秒，旁邊站完整段會燒死，炸傷就看不到了
	local victim_at = vector.offset(chest, -1, 0, 0)
	local victim = T.actor(vector.offset(g, 5, 0, 0), {})
	island_fire.ignite(chest)
	T.wait(function() return name_at(chest) == FLAME end, 20, "木箱燒起來")
	-- 木箱先燒：旁邊的木柱晚一點才點，木箱燒完時旁邊還在燒
	local post = vector.offset(chest, 1, 0, 0)
	core.set_node(vector.offset(post, 0, -1, 0), { name = SAND })
	core.set_node(post, { name = "island_nodes:wooden_post" })
	island_fire.ignite(post)
	T.wait(function()
		return name_at(chest) == "air" or burn_left(chest) <= 240
	end, 60, "木箱快燒完")
	T.check(name_at(chest) ~= "air", "人走進七格時木箱還沒燒完")
	local hold = { x = victim_at.x, y = victim.obj:get_pos().y, z = victim_at.z }
	victim.obj:set_pos(hold)
	T.wait(function()
		if victim.obj and victim.obj:get_pos() then
			victim.obj:set_pos(hold)
		end
		return name_at(chest) == "air"
	end, 20, "木箱燒完")
	T.eq(on_ground(g, PACK), 0, "掉下去時旁邊有火焰，火藥包照地上的規則炸了")
	T.eq(on_ground(g, "island_items:gunpowder"), 0, "一份火藥跟其他會燒的內容一起沒了")
	T.check(on_ground(g, "island_items:axe") >= 1, "斧頭掉在地上")
	-- 只看地上沒有火藥包，刪掉東西也會過：七格裡的人要有這一炸的傷口（燒傷不是傷口）
	T.check(#(victim.body.wounds or {}) >= 1, "七格裡的人被炸傷，火藥包是炸掉的")
	T.eq(victim.body.wounds[1].by_name, "火引爆的火藥", "傷是火引爆的：" .. tostring(victim.body.wounds[1].by_name))
	cleanup()
	T.remove(st)
	T.remove(victim)
end)

case("還在掉的爆竹不擺進半空：落地之後才用腳下那一格", function()
	local g = arena_hear(300, 260)
	clear_animals(g)
	dry_weather(0)
	local st = hearer_on_sand(g)
	-- 草焰一下子就燒完；旁邊竹牆燒得久，落地時火焰還在
	for dx = -1, 1 do
		for dz = -1, 1 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(g, { name = "air" })
	local wall = vector.offset(g, 1, 0, 0)
	core.set_node(vector.offset(wall, 0, -1, 0), { name = SAND })
	core.set_node(wall, { name = "island_nodes:bamboo_wall" })
	-- 掉在靠東邊：落地後跟東鄰格火焰在 1 m 內。半空時超過 1 m，要等掉進距離才算碰到
	island_items.drop(vector.offset(g, 0.45, 2.5, 0), CRACKER, 1)
	island_fire.ignite(wall)
	T.wait(function() return name_at(wall) == FLAME end, 20, "東鄰格火焰燒起來")
	T.eq(name_at(wall), FLAME, "碰到爆竹的是東鄰格那一格火焰")
	for dy = 1, 3 do
		T.check(name_at(vector.offset(g, 0, dy, 0)) ~= CRACKER, "半空第 " .. dy .. " 格沒有擺上爆竹")
	end
	T.wait(function()
		if on_ground(g, CRACKER) == 0 then
			return true
		end
		local obj = dropped_obj(g, CRACKER)
		local v = obj and obj.get_velocity and obj:get_velocity()
		return v and math.abs(v.y) <= 0.05
	end, 20, "爆竹落地")
	T.wait(function()
		return on_ground(g, CRACKER) == 0
	end, 20, "落地之後才擺回腳下那一格")
	T.check(name_at(vector.offset(g, 0, 1, 0)) ~= CRACKER, "落地後也沒有擺在半空")
	T.check(name_at(g) == CRACKER or name_at(g) == FLAME,
		("擺回腳下那一格（那一格現在是 %s）"):format(name_at(g)))
	cleanup()
	T.remove(st)
end)

case("兩包掉在地上的火藥包：看會不會疊成一件", function()
	local g = arena(330, 200, 8)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 4, 0, 0), {})
	island_items.drop(vector.offset(g, 0, 0.5, 0), PACK, 1)
	island_items.drop(vector.offset(g, 0.1, 0.5, 0), PACK, 1)
	T.sleep(1)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(g, 8)) do
		local le = o:get_luaentity()
		local stack = le and le.name == "__builtin:item" and ItemStack(le.itemstring)
		if stack and stack:get_name() == PACK then
			n = n + 1
		end
	end
	core.log("action", "[selftest] 兩包掉在地上的火藥包實體數＝" .. n .. "，地上個數＝" .. on_ground(g, PACK))
	T.eq(on_ground(g, PACK), 2, "地上有兩包")
	-- 一疊算一件：上次全跑實體數是 1、地上個數是 2
	T.eq(n, 1, "疊成一件：" .. n)
	cleanup()
	T.remove(st)
end)

case("木箱燒完：旁邊沒有火焰，掉出來的火藥包留在地上不炸", function()
	local g = kept_arena(360, 230, 8)
	clear_animals(g)
	dry_weather(0)
	local chest = vector.offset(g, 0, 0, 0)
	for dx = -2, 2 do
		for dz = -2, 2 do
			core.set_node(vector.offset(chest, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(chest, { name = "island_nodes:wooden_chest" })
	island_crate.put(chest, PACK, 1)
	local st = T.actor(vector.offset(g, 4, 0, 0), {})
	island_fire.ignite(chest)
	T.wait(function() return name_at(chest) == FLAME end, 20, "木箱燒起來")
	T.wait(function() return name_at(chest) == "air" end, 60, "木箱燒完")
	T.wait(function() return on_ground(g, PACK) == 1 end, 10, "火藥包掉在地上")
	T.pass(30, 10)
	T.eq(on_ground(g, PACK), 1, "旁邊沒有火焰，火藥包留在地上")
	T.eq(#(st.body.wounds or {}), 0, "沒有炸，旁邊的人沒受傷")
	cleanup()
	T.remove(st)
end)

case("木箱燒完：旁邊沒有火焰，掉出來的爆竹留在地上，不擺成方塊", function()
	local g = kept_arena(390, 90, 8)
	clear_animals(g)
	dry_weather(0)
	local chest = vector.offset(g, 0, 0, 0)
	for dx = -2, 2 do
		for dz = -2, 2 do
			core.set_node(vector.offset(chest, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(chest, { name = "island_nodes:wooden_chest" })
	island_crate.put(chest, CRACKER, 1)
	local st = T.actor(vector.offset(g, 4, 0, 0), {})
	island_fire.ignite(chest)
	T.wait(function() return name_at(chest) == FLAME end, 20, "木箱燒起來")
	T.wait(function() return name_at(chest) == "air" end, 60, "木箱燒完")
	T.wait(function() return on_ground(g, CRACKER) == 1 end, 10, "爆竹掉在地上")
	T.wait(function()
		local obj = dropped_obj(g, CRACKER)
		local v = obj and obj.get_velocity and obj:get_velocity()
		return obj and v and math.abs(v.y) <= 0.05
	end, 10, "爆竹落地")
	T.pass(30, 10)
	T.eq(on_ground(g, CRACKER), 1, "旁邊沒有火焰，爆竹留在地上")
	T.check(name_at(chest) ~= CRACKER, "沒有擺回木箱那一格")
	T.check(dropped_obj(g, CRACKER), "還是地上的掉落物，不是方塊")
	cleanup()
	T.remove(st)
end)

case("火已經在燒：後來掉進 1 m 內的火藥包會炸", function()
	local g = arena(420, 90, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	-- 竹牆燒得久：火先在，火藥包後來才掉進來
	for dx = -1, 1 do
		for dz = -1, 1 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = SAND })
		end
	end
	core.set_node(g, { name = "island_nodes:bamboo_wall" })
	island_fire.ignite(g)
	T.wait(function() return name_at(g) == FLAME end, 20, "火焰先燒起來")
	T.eq(name_at(g), FLAME, "掉下去之前火已經在燒")
	-- 水牛站在面鄰格：火焰那一格會燒到身上。火已經在燒，火藥包一掉進 1 m 就炸，晚放就炸不到
	-- 牠那一格的另外三面用兩格高的沙圍住（牠跨不過）：動物照規則躲火，測試的倍速下世界時鐘走一步牠就跑出八九公尺，
	-- 而每一步是動物先走、火才去看地上的火藥包、最後才輪到案例——每一步把牠搬回來也來不及，炸的那一刻牠已經不在七格內。
	-- 圍住之後牠照樣想躲、只是走不出這一格；這裡要驗的是後來掉進來的會炸、炸得到七格內的動物，不是躲火
	for _, d in ipairs({ { 1, -1 }, { 1, 1 }, { 2, -1 }, { 2, 0 }, { 2, 1 } }) do
		for dy = -1, 1 do
			core.set_node(vector.offset(g, d[1], dy, d[2]), { name = SAND })
		end
	end
	local ox = T.animal("buffalo", vector.offset(g, 1, 0.5, 0))
	T.check(ox, "水牛放得上去")
	local hold = ox.object:get_pos()
	T.wait(function()
		local now = ox.object and ox.object:get_pos()
		if now then
			ox._dir, ox._bout, ox._timer = nil, 0, 1e9
			-- 只按住東西、南北：牠是放在半格高的地方，高度要讓牠自己落到地上，每一步按回放下的高度就永遠站不穩
			ox.object:set_pos({ x = hold.x, y = now.y, z = hold.z })
		end
		local p = ox.object and ox.object:get_pos()
		return p and math.floor(p.y + 0.51) == g.y
	end, 5, "水牛站穩")
	hold = ox.object:get_pos()
	-- 丟在火焰那一格的中心，不丟在上面半格：火已經在燒，東西一出現就在 1 m 內、還在半空就炸，
	-- 炸的那一格照 floor(y + 0.51) 算。引擎讓剛出現的掉落物先往上彈約 0.2 m 才落下，
	-- 從中心丟，整段都還算火焰那一格，水牛在它的面鄰格；高半格丟會算成上面那一格，水牛就成了斜下方、不在七格裡
	local at = vector.offset(g, 0, 0, 0)
	T.check(vector.distance(at, g) <= 1.0, "掉落點在火焰 1 m 內")
	island_items.drop(at, PACK, 1)
	T.wait(function() return on_ground(g, PACK) == 0 end, 20, "後來掉進來的火藥包炸了")
	local body = ox.object and island_animals.body_of(ox)
	T.check(body and body.wounds and #body.wounds >= 1, "炸到旁邊的動物，不是只刪掉東西")
	island_animals.remove(ox)
	cleanup()
	T.remove(st)
end)

case("火已經在燒：掉在 1 m 外的火藥包不炸", function()
	local g = arena(450, 90, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	for dx = -1, 1 do
		for dz = -1, 1 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = SAND })
			core.set_node(vector.offset(g, dx, 0, dz), { name = "air" })
		end
	end
	core.set_node(g, { name = "island_nodes:bamboo_wall" })
	island_fire.ignite(g)
	T.wait(function() return name_at(g) == FLAME end, 20, "火焰先燒起來")
	-- 隔兩格：格子中心相距 2 m，掉落物那條仍是 1 m，不改成擺著的 26 格
	local far = vector.offset(g, 2, 0.5, 0)
	core.set_node(vector.offset(g, 2, -1, 0), { name = SAND })
	island_items.drop(far, PACK, 1)
	T.sleep(1)
	T.eq(on_ground(g, PACK), 1, "火藥包在地上")
	local obj = dropped_obj(g, PACK)
	T.check(obj and obj:get_pos(), "找得到地上的火藥包")
	local dist = vector.distance(obj:get_pos(), g)
	T.check(dist > 1.0, ("火藥包離火焰 %.2f m，要在 1 m 外"):format(dist))
	T.pass(30, 10)
	T.eq(on_ground(g, PACK), 1, "1 m 外的火藥包不炸")
	T.eq(#(st.body.wounds or {}), 0, "沒有炸")
	cleanup()
	T.remove(st)
end)

case("疊在一起的兩包火藥包：火碰到只炸一次", function()
	local g = arena(330, 90, 10)
	clear_animals(g)
	dry_weather(0)
	local st = T.actor(vector.offset(g, 6, 0, 0), {})
	island_items.drop(vector.offset(g, 0, 0.5, 0), PACK, 1)
	island_items.drop(vector.offset(g, 0.1, 0.5, 0), PACK, 1)
	T.sleep(1)
	T.eq(on_ground(g, PACK), 2, "地上有兩包")
	T.eq(dropped_n(g, PACK), 1, "疊成一件")
	local ox = T.animal("buffalo", vector.offset(g, 0, 0.5, 0))
	T.check(ox, "水牛放得上去")
	T.wait(function()
		local p = ox.object and ox.object:get_pos()
		return p and math.floor(p.y + 0.51) == g.y
	end, 5, "水牛站穩")
	island_fire.ignite(g)
	T.wait(function() return on_ground(g, PACK) == 0 end, 20, "地上的火藥包沒了")
	local body = ox.object and island_animals.body_of(ox)
	T.check(body and body.wounds, "炸到旁邊的動物")
	-- 一疊算一件：炸一次只留一處傷；炸兩次會是兩處
	T.eq(#body.wounds, 1, "只炸一次：" .. tostring(body.wounds and #body.wounds))
	island_animals.remove(ox)
	cleanup()
	T.remove(st)
end)

case("旁邊已經有火焰時擺火藥包：擺的人不在七格內，回報火藥包炸了", function()
	local g = arena(510, 200, 10)
	clear_animals(g)
	dry_weather(0)
	local pack = vector.offset(g, 0, 0, -1)
	local wall = vector.offset(g, 0, 0, -2)
	for _, p in ipairs({ g, pack, wall }) do
		core.set_node(vector.offset(p, 0, -1, 0), { name = SAND })
		core.set_node(p, { name = "air" })
	end
	core.set_node(wall, { name = "island_nodes:bamboo_wall" })
	local st = T.actor(g, { { name = PACK, count = 1 } })
	island_fire.ignite(wall)
	T.wait(function() return name_at(wall) == FLAME end, 20, "北邊鄰格火焰燒起來")
	T.wait(function()
		T.check(name_at(wall) == FLAME, "人警覺之前牆還在燒")
		T.check(not st.dead and st.act.kind ~= "down", "人警覺之前還活著、還能做事：" .. tostring(st.wake))
		return st.heat_alerted == "near"
			or (st.wake or ""):find("火燒到身邊了，熱得皮膚發痛", 1, true)
	end, 40, "身邊的火讓人警覺")
	T.check(not st.dead and st.act.kind ~= "down", "警覺之後人還活著、還能做事：" .. tostring(st.wake))
	T.start(st, { action = "place", target = T.item(st, PACK), at = T.at(pack) })
	-- 擺要 60 模擬秒：同一拍就把人移出七格，不靠炸之前剛好走開
	local away = vector.offset(g, 0, 0, 6)
	st.obj:set_pos({ x = away.x, y = st.obj:get_pos().y, z = away.z })
	local saw_pack = false
	T.wait(function()
		if name_at(pack) == PACK then
			saw_pack = true
		end
		local ended = st.dead or st.act.kind == "idle" or st.act.kind == "down"
		local wake = st.wake or ""
		return ended and name_at(pack) == "air" and (saw_pack or wake:find("炸", 1, true))
	end, 40, "火藥包擺下去或立刻炸了")
	T.eq(name_at(pack), "air", "擺下去就炸，那一格沒了")
	T.eq(st.wake, "火藥包炸了", "沒挨到的回報：" .. tostring(st.wake))
	T.check(st.wake ~= "把火藥包安好了", "回報不是安好了")
	T.check(not (st.wake or ""):find("炸中", 1, true), "沒挨到就不寫炸中：" .. tostring(st.wake))
	T.eq(#(st.body.wounds or {}), 0, "人在七格外，沒被炸到")
	core.remove_node(wall)
	cleanup()
	T.remove(st)
end)

-- 躺平時頭會朝 (dx, dz) 的那個朝向（問世界自己的算法）
local function yaw_head(dx, dz)
	for k = 0, 3 do
		local _, d = island_actors.lying_cells(vector.zero(), k * math.pi / 2, island_actors.LIE.len_m)
		if math.abs(d.x - dx) < 0.01 and math.abs(d.z - dz) < 0.01 then
			return k * math.pi / 2
		end
	end
	error("沒有這個朝向")
end

case("燒傷：身體佔著燒著的營火那一格就是人在火裡——躺著被火燒到的痛醒、站進去的一樣燒傷；有人佔著的那一格生不了火", function()
	local FIRE = "island_nodes:campfire"
	local g = arena(540, 60, 8)
	dry_weather(0)
	local st = T.actor(g, {})
	st.obj:set_yaw(yaw_head(0, -1))
	st.body.fatigue = 0.95
	island_actors.apply_intent(st, { action = "sleep" })
	T.eq(st.act.kind, "sleep", "睡著了（" .. tostring(st.wake) .. "）")
	local cells = island_actors.body_cells(st)
	local head = cells[#cells]
	T.check(#cells >= 2 and not vector.equals(head, vector.round(g)), "頭在另一格")
	-- 別人要在他頭那一格、在自己腳下生火：那一格有人，不生
	local other = T.actor(vector.offset(head, 1, 0, 0),
		{ { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 2 } })
	local function kit()
		return T.items(other, "island_items:flint_steel", "island_items:branches")
	end
	T.eq(T.act(other, { action = "start_fire", with = kit(), at = T.at(head) }, 60), T.at(head) .. " 那一格有人躺著，沒生火", "落點有人躺著")
	local own = vector.round(vector.offset(other.obj:get_pos(), 0, 0.5, 0))
	T.eq(T.act(other, { action = "start_fire", with = kit(), at = T.at(own) }, 60), T.at(own) .. " 那一格是自己站的地方，沒生火", "落點是自己腳下")
	T.eq(name_at(head), "air", "沒有火")
	T.eq(T.count(other, "island_items:branches"), 2, "柴沒動")
	T.eq(st.act.kind, "sleep", "躺著的人還在睡")
	T.eq(st.body.burn or 0, 0, "還沒燒傷")
	-- (c) 火到了他頭那一格（不管怎麼來的）：燒傷、痛醒、回報講得出是營火
	core.set_node(head, { name = FIRE })
	island_nodes.light_fire(head, 6 * 3600, 1)
	T.wait(function() return (st.body.burn or 0) > 0 end, 60, "躺著壓到營火：燒傷")
	T.eq(st.act.kind, "idle", "痛醒了")
	T.eq(st.wake, "身體碰到營火，火燒到身上了", "醒來的原因")
	-- 第一拍的傷還小（每模擬分鐘 2%）：過了「幾處燙傷」那條線，感覺才講得出來
	T.wait(function() return st.body.burn > island_body.BURN_LEVELS[1][1] end, 60, "燒傷過了講得出來的那條線")
	local snap = island_actors.snapshot(st)
	T.check(table.concat(snap["看到"], "｜"):find("火", 1, true), "快照看得到那堆火：" .. table.concat(snap["看到"], "｜"))
	T.check(table.concat(island_body.feelings(st.body), "｜"):find("燙傷", 1, true) or
		table.concat(island_body.feelings(st.body), "｜"):find("燒傷", 1, true), "身體的感覺講得出燒傷")
	T.remove(st)
	-- 走路不會把人帶進營火：目的地就是營火那一格＝走到旁邊；要去的地方在營火正對面＝繞過去，都沒燒傷
	local function foot(who)
		return vector.round(vector.offset(who.obj:get_pos(), 0, 0.5, 0))
	end
	other.obj:set_pos(vector.offset(head, 2, -0.5, 0))
	T.sleep(1)
	T.intent(other, { action = "walk", target = T.at(head) }, 60)
	T.check(not vector.equals(foot(other), head), "走到營火那一格：停在旁邊（剛剛：" .. tostring(other.wake) .. "）")
	T.check(vector.distance(other.obj:get_pos(), vector.offset(head, 0, -0.5, 0)) < 2, "就在營火旁邊")
	other.obj:set_pos(vector.offset(head, 2, -0.5, 0))
	T.sleep(1)
	local across = vector.offset(head, -3, 0, 0)
	island_actors.apply_intent(other, { action = "walk", target = T.at(across) })
	T.wait(function()
		T.check(not vector.equals(foot(other), head), "走路經過：沒有踩進營火")
		return other.act.kind == "idle"
	end, 120, "走到營火對面")
	T.check(vector.distance(other.obj:get_pos(), vector.offset(across, 0, -0.5, 0)) < 1.5, "繞過營火走到了對面（剛剛：" .. tostring(other.wake) .. "）")
	T.pass(25)
	T.eq(other.body.burn or 0, 0, "走路的人沒有燒傷")
	-- (d) 醒著的人站在營火那一格（火到了他腳下）：同樣燒傷、回報
	-- 放慢：預設倍速下伺服器一步就過好幾拍身體結算，第一拍之後的樣子看不到
	T.speed("1/20")
	other.obj:set_pos(vector.offset(head, 0, -0.5, 0))
	T.wait(function() return other.dead or (other.body.burn or 0) > 0 end, 60, "站在營火裡：燒傷")
	T.check(other.dead or other.wake == "身體碰到營火，火燒到身上了", "回報：" .. tostring(other.wake))
	T.check(not other.dead, "第一拍還活著（burn=" .. tostring(other.body.burn) .. "）")
	T.speed()
	core.remove_node(head)
	cleanup()
	T.remove(other)
end)

-- 正式局（1 倍速＝引擎 time_speed 72）一小時內 27 人燒死：火到身邊、世界回報之後現實 2 秒內人就死了，
-- 模型回一次要 3–10 現實秒，回答還沒到人已經死（2027-01-02）。這裡量的就是那段等回答的時間
local THINK_REAL_S = 10 -- 模型回一次最慢約幾現實秒（那一局量到的上限）
case("燒傷的節奏：火燒到身邊、等模型回答的那段時間（1 倍速 10 現實秒）人還活著帶著傷，走得開；一直待在火裡的才死", function()
	local FIRE = "island_nodes:campfire"
	local CFG = island_body.CFG
	local g = arena(510, 60, 10)
	dry_weather(0)
	T.speed("1")
	local think_s = THINK_REAL_S * island_clock.scale() -- 等回答的時間換成模擬秒
	T.eq(think_s, 720, "1 倍速 10 現實秒＝720 模擬秒")
	local function feels(st)
		return table.concat(island_body.feelings(st.body), "｜")
	end
	-- (a) 那一局的樣子：人在乾草地上歇著，旁邊的草燒起來，火到他腳下
	local st = T.actor(g, {})
	island_actors.apply_intent(st, { action = "rest" })
	island_fire.ignite(vector.offset(g, 1, 0, 0))
	T.wait(function() return st.dead or (st.wake or ""):find("火燒到", 1, true) end, 60, "火燒到身邊，世界回報")
	T.check(not st.dead, "回報的那一刻還活著")
	island_fire.ignite(g)
	T.pass(think_s)
	T.check(not st.dead, "等回答的這段時間沒有死（burn=" .. tostring(st.body.burn) .. "）")
	T.check((st.body.burn or 0) > 0, "身上有燒傷")
	cleanup()
	dry_weather(0)
	T.remove(st)
	-- (b) 火一直在（身體佔著一格燒著的營火）：兩個人都等滿一次回答；一個走開，一個不走
	local function into_fire(dx)
		local at = vector.offset(g, dx, 0, 0)
		local who = T.actor(vector.offset(at, 3, 0, 0), {})
		core.set_node(at, { name = FIRE })
		island_nodes.light_fire(at, 6 * 3600, 1)
		who.obj:set_pos(vector.offset(at, 0, -0.5, 0))
		return who, at
	end
	local leaver, fire1 = into_fire(-4)
	local stayer, fire2 = into_fire(4)
	T.wait(function()
		return (leaver.wake or ""):find("火燒到身上了", 1, true) and (stayer.wake or ""):find("火燒到身上了", 1, true)
	end, 60, "兩個人都被火燒到、世界回報")
	T.pass(think_s)
	T.check(not leaver.dead and not stayer.dead, "等回答的這段時間兩個人都沒有死")
	local burn = leaver.body.burn
	T.check(burn > island_body.BURN_LEVELS[2][1] and burn < CFG.burn_death,
		"等了一次回答：燒傷明顯、還不到致死（" .. burn .. "）")
	T.check(feels(leaver):find(island_body.BURN_LEVELS[2][2], 1, true), "身體的感覺講得出傷得不輕：" .. feels(leaver))
	-- 走開是他自己決定的（世界不替他走）：走得開，離開之後不再燒
	T.intent(leaver, { action = "walk", target = T.at(vector.offset(fire1, 0, 0, 5)) }, 60)
	T.check(not leaver.dead, "走開了，活著")
	T.check(vector.distance(leaver.obj:get_pos(), fire1) > 3, "離開那堆火了")
	T.pass(30)
	local after = leaver.body.burn
	T.pass(60)
	T.check(not leaver.dead and leaver.body.burn <= after, "離開之後不再多燒")
	T.check(feels(leaver):find("燒傷", 1, true) and not feels(leaver):find("人在火裡", 1, true), "帶著傷、人不在火裡：" .. feels(leaver))
	-- 不走的那一個：最後燒死
	T.wait(function() return stayer.dead end, 120, "一直待在火裡：死")
	T.check(stayer.body.burn >= CFG.burn_death, "死因是燒傷（burn=" .. tostring(stayer.body.burn) .. "）")
	T.speed()
	core.remove_node(fire1)
	core.remove_node(fire2)
	cleanup()
	T.remove(leaver)
	T.remove(stayer)
end)

-- 一局 83 次生火 0 次成功：at 都寫成快照「地勢」欄那一格實心的地，回報只有「那一格有草地」，看不出錯在哪
case("生火的 at 寫成地面那一格：回報講那一格是實心的什麼、它正上方那一格的座標與狀況，世界什麼都不做；寫正上方那一格才生得起來；懸空的一格講底下是什麼", function()
	-- 外圍鋪沙、收場把火弄熄：這一案只看落點的回報，火不要燒到別的案例去
	local p = arena(250, -120, 8)
	dry_weather(0)
	local st = T.actor(p, { { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 2 } })
	T.sleep(1)
	local function fire(at)
		return T.act(st, { action = "start_fire", with = T.items(st, "island_items:flint_steel", "island_items:branches"), at = T.at(at) }, 60)
	end
	-- 「自己」那一行的座標＝腳所在的那一格，「地勢」欄腳下那一句＝它正下方那一格實心的地（SPEC §4.2「座標指的是哪一格」）
	local feet = vector.round(st.obj:get_pos())
	local ground = vector.offset(feet, 0, -1, 0)
	local snap = island_actors.snapshot(st)
	T.check(snap["自己"][1]:find(T.at(feet), 1, true), "自己那一行是腳所在的那一格 " .. T.at(feet) .. "：" .. snap["自己"][1])
	T.eq(name_at(feet), "air", "腳所在的那一格是空的")
	T.check(table.concat(snap["地勢"], "｜"):find("腳下是草地 " .. T.at(ground), 1, true),
		"地勢欄腳下那一句是地面那一格 " .. T.at(ground) .. "：" .. table.concat(snap["地勢"], "｜"))
	-- 腳下那一格地：正上方是自己站的地方
	T.eq(fire(ground), T.at(ground) .. " 那一格是實心的草地，火要生在空的格子裡，它正上方 " .. T.at(feet) .. " 是自己站的地方，沒生火",
		"at 寫腳下那一格地")
	-- 東邊那一格地：正上方是空的。世界不替他換成上面那一格
	local east = vector.offset(feet, 1, 0, 0)
	local east_ground = vector.offset(east, 0, -1, 0)
	T.eq(fire(east_ground), T.at(east_ground) .. " 那一格是實心的草地，火要生在空的格子裡，它正上方 " .. T.at(east) .. " 是空的，沒生火",
		"at 寫東邊那一格地")
	T.eq(name_at(east), "air", "沒有替他生在上面那一格")
	T.eq(name_at(east_ground), "island_nodes:grass", "地沒動")
	T.eq(T.count(st, "island_items:branches"), 2, "柴沒動")
	-- 懸空的一格：講它底下是什麼、往下第一個實心的是哪一格（搆得到才講）
	local air = vector.offset(east, 0, 1, 0)
	T.eq(fire(air), T.at(air) .. " 那一格底下 " .. T.at(east) .. " 是空的，前後左右也沒有搭起來的構件，沒有支撐，擺不住，往下第一個實心的是 "
		.. T.at(east_ground) .. " 的草地，沒生火", "at 寫懸空的一格")
	T.eq(name_at(air), "air", "懸空那一格沒有火")
	-- 寫地面正上方那一格：生得起來
	local lit = fire(east)
	T.check(lit:find("^火生起來了，在 " .. T.at(east):gsub("%p", "%%%0") .. "，是 %[%d+%]$"), "at 寫地面正上方那一格：" .. lit)
	T.eq(name_at(east), "island_nodes:campfire", "火在寫的那一格")
	T.remove(st)
	core.remove_node(east)
	cleanup()
end)
