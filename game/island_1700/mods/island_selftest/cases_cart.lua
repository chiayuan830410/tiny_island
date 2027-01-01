-- 牛車（SPEC §3.5.4）：做車、放上車、牽牛套車、牽著走的地形限制。
-- 純計算的部分（拉不拉得動、走多快）在 cases_pure.lua。

local case, T = island_selftest.case, island_selftest.T

local CART, LOG, WHEEL, FRAME = island_cart.NODE, "island_items:log", "island_items:cart_wheel", "island_items:cart_frame"
local RICE = "island_items:rice"

-- pos 附近 r 公尺內地上某一種東西共幾個
local function on_ground(pos, itemname, r)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(pos, r or 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local iname, cnt = island_items.parse_stack(le.itemstring)
			if iname == itemname then
				n = n + cnt
			end
		end
	end
	return n
end

-- 放一頭長成的水牛（k 偶數＝公的）；測試裡不讓牠自己閒晃
local function buffalo(pos, k)
	local le = island_animals.spawn_at("buffalo", vector.offset(pos, 0, 0.5, 0), k or 2)
	coroutine.yield()
	le._timer = 1e9
	return le
end

local function cleanup(st, ox, cart_pos)
	T.remove(st)
	if ox and ox.object:get_pos() then
		island_animals.remove(ox)
	end
	if cart_pos and island_cart.is_cart(cart_pos) then
		core.remove_node(cart_pos)
	end
end

case("牛車：車輪、車架的材料放腳邊就做得出來，零件背不動落在腳邊；就地組裝成一輛牛車", function()
	local g = T.flat(-190, -240, 8)
	local st = T.actor(g, { { name = "island_items:axe", count = 1 }, { name = "island_items:rope", count = 2 },
		{ name = "island_items:bamboo_pole", count = 4 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	-- 原木 11 根（一根 20 公斤，人一次只背得動一根）：全放在腳邊
	island_items.drop(base, LOG, 11)
	local lack = T.intent(st, { action = "craft", target = "牛車 北邊" }, 40)
	T.check(lack == "材料不夠，缺車輪" or lack == "材料不夠，缺車架", "沒有零件組不起來：" .. lack)
	T.eq(T.intent(st, { action = "craft", target = "車輪" }, 160), "做好了：車輪", "第一個車輪")
	T.eq(on_ground(base, WHEEL), 1, "車輪背不動，落在腳邊")
	T.eq(T.count(st, WHEEL), 0, "車輪不在身上")
	T.eq(T.intent(st, { action = "craft", target = "車輪" }, 160), "做好了：車輪", "第二個車輪")
	T.eq(on_ground(base, LOG), 3, "兩個車輪用掉八根原木")
	T.eq(T.intent(st, { action = "craft", target = "車架" }, 160), "做好了：車架", "車架")
	T.eq(on_ground(base, LOG), 0, "車架用掉三根原木")
	T.eq(T.count(st, "island_items:rope"), 1, "車架用掉一條繩")
	T.eq(T.intent(st, { action = "craft", target = "牛車" }, 40), "要說清楚擺哪邊（北、南、東、西，或上面）", "沒寫方位")
	T.eq(T.intent(st, { action = "craft", target = "牛車 北邊" }, 160), "做好了：牛車，就立在那裡", "組裝")
	local cpos = vector.offset(base, 0, 0, -1)
	T.check(island_cart.is_cart(cpos), "北邊那一格是牛車")
	T.eq(on_ground(base, WHEEL) + on_ground(base, FRAME), 0, "零件都用掉了")
	T.eq(T.count(st, "island_items:bamboo_pole"), 0, "編車籠的竹竿用掉了")
	-- 牛車不是構件：pick_up 不會把它拆掉（沒有牛，牽不起來）
	local said = T.intent(st, { action = "pick_up", target = "牛車" }, 40)
	T.check(said:find("可是附近沒有牛可以套", 1, true), "沒有牛：" .. said)
	T.check(island_cart.is_cart(cpos), "牛車還在")
	-- 通則查得到做法和載重
	local guide = island_guide.lookup("牛車")
	T.check(guide:find("車輪×2", 1, true) and guide:find("700 斤", 1, true), "通則講得出牛車怎麼做、載多少：" .. guide)
	T.check(island_guide.lookup("車輪"):find("材料放在腳邊的地上也算", 1, true), "通則講明車輪的材料放腳邊也算")
	cleanup(st, nil, cpos)
end)

case("牛車：東西放得上去、拿得下來；走近看得到車上有什麼；載滿了就放不上去；車上的東西跟著存在方塊上", function()
	local g = T.flat(-190, -240, 8)
	local cpos = vector.offset(g, 3, 0, 0)
	core.set_node(cpos, { name = CART })
	local st = T.actor(g, { { name = RICE, count = 10 }, { name = LOG, count = 1 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "put_down", target = "米 4 牛車" }, 40), "把米（一斤裝）放上了牛車", "放上車")
	T.eq(island_crate.count(cpos, RICE), 4, "車上四斤米")
	T.eq(T.count(st, RICE), 6, "身上剩六斤")
	local snap = island_actors.snapshot(st)
	T.check(table.concat(snap["看到"], "｜"):find("一輛牛車", 1, true), "看得到牛車：" .. table.concat(snap["看到"], "｜"))
	T.check(snap["牛車上"] and table.concat(snap["牛車上"], "、"):find("米", 1, true), "走近看得到車上的米")
	T.eq(T.intent(st, { action = "pick_up", target = "牛車上的米 2" }, 40), "從牛車拿了米（一斤裝） 2 個", "從車上拿")
	T.eq(island_crate.count(cpos, RICE), 2, "車上剩兩斤")
	-- 載重上限 420 公斤：車上已經有 400 公斤的原木＋2 斤米（1.2 公斤），再放一根原木（20 公斤）就超過
	island_crate.put(cpos, LOG, 20)
	T.eq(T.intent(st, { action = "put_down", target = "原木 牛車" }, 40), "牛車已經載滿了，原木放不上去", "載滿了")
	T.eq(T.count(st, LOG), 1, "原木還在身上")
	-- 放得上一部分：還剩 18.8 公斤的空，米放得上去
	T.eq(T.intent(st, { action = "put_down", target = "米 牛車" }, 40), "把米（一斤裝）放上了牛車", "輕的還放得上")
	T.check(island_crate.kg(cpos) <= island_cart.CART.capacity_kg, "車上不超過載重上限")
	-- 附近沒有牛車
	core.remove_node(cpos)
	T.eq(T.intent(st, { action = "put_down", target = "原木 牛車" }, 40), "這附近沒有牛車", "車不在了")
	cleanup(st)
end)

case("牛車：牽牛、套車、牽著走，牛和車跟在後面、車上的東西跟著走；走不快過牛；卸牛、放開，牛留在放開的地方", function()
	local g = T.flat(-190, -240, 22)
	core.set_timeofday(0.5)
	local start = vector.offset(g, -16, 0, 0)
	local st = T.actor(start)
	T.sleep(1)
	-- 沒有牛
	T.eq(T.intent(st, { action = "pick_up", target = "水牛" }, 40), "這附近沒看到牛", "沒有牛")
	local ox = buffalo(vector.offset(start, 4, 0, 2))
	T.eq(T.intent(st, { action = "pick_up", target = "水牛" }, 60), "牽起了水牛", "牽牛")
	T.eq(ox._led_by, st.id, "牛記著誰牽著牠")
	T.eq(T.intent(st, { action = "pick_up", target = "水牛" }, 40), "手上已經牽著水牛了", "不能牽兩頭")
	T.check(table.concat(island_actors.snapshot(st)["身上"], "｜"):find("手上牽著水牛", 1, true), "快照講得出手上牽著牛")
	-- 牽著牛走：牛跟在後面
	T.intent(st, { action = "walk", target = "南邊幾步" }, 60)
	T.check(vector.distance(st.obj:get_pos(), ox.object:get_pos()) < 3, "牛跟在身邊")
	-- 套車（車放在西邊：等一下往東走，車在身後）
	local here = st.obj:get_pos()
	local cpos = { x = math.floor(here.x + 0.5) - 3, y = g.y, z = math.floor(here.z + 0.5) }
	core.set_node(cpos, { name = CART })
	island_crate.put(cpos, RICE, 50)
	T.eq(T.intent(st, { action = "pick_up", target = "牛車" }, 90), "把水牛套上了牛車，牽在手上", "套車")
	T.check(table.concat(island_actors.snapshot(st)["身上"], "｜"):find("手上牽著牛車（套著水牛）", 1, true), "快照講得出牽著牛車")
	-- 牽著走 15 公尺：車離開原來那一格、跟在人後面，米還在車上
	local p0, t0 = st.obj:get_pos(), island_clock.now()
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 120)
	local p1 = st.obj:get_pos()
	local moved = vector.distance(p0, p1)
	T.check(moved > 12, ("往東走了 %.1f 公尺"):format(moved))
	T.check(not island_cart.is_cart(cpos), "車不在原來那一格了")
	local now_at = island_cart.near(p1, 4)
	T.check(now_at, "車跟在人後面")
	T.eq(island_crate.count(now_at, RICE), 50, "車上的米跟著走")
	T.eq(core.get_node(cpos).name, "air", "原來那一格空了")
	T.check(vector.distance(p1, ox.object:get_pos()) < 3, "牛也跟著")
	-- 走不快過牛拉車的速度（每模擬秒 1 公尺；人空手 2.6）
	local secs = island_clock.now() - t0
	T.check(moved / secs <= island_cart.CART.ox_mps * 1.1, ("牽著車每秒 %.2f 公尺"):format(moved / secs))
	-- 別人不能再牽這一輛
	local other = T.actor(vector.offset(p1, 0, 0, 3))
	local said = T.intent(other, { action = "pick_up", target = "牛車" }, 40)
	T.check(said:find("可是已經有人牽著", 1, true), "有人牽著的車：" .. said)
	T.remove(other)
	-- 卸牛：車停在原地，牛還在手上
	T.eq(T.intent(st, { action = "put_down", target = "牛車" }, 60), "把水牛從車上卸下來了，牛車停在這裡；水牛還牽在手上", "卸牛")
	T.intent(st, { action = "walk", target = "北邊幾步" }, 60)
	T.check(island_cart.is_cart(now_at), "卸了牛，車不再跟著走")
	T.eq(T.intent(st, { action = "put_down", target = "牛車" }, 40), "手上沒有牽著牛車", "已經卸了")
	-- 放開牛：牠的活動中心變成這裡
	T.eq(T.intent(st, { action = "put_down", target = "水牛" }, 40), "放開了水牛", "放開")
	T.eq(ox._led_by, nil, "牛沒有人牽了")
	T.check(vector.distance(ox._home, ox.object:get_pos()) < 2, "牛留在放開的地方")
	T.eq(T.intent(st, { action = "put_down", target = "水牛" }, 40), "手上沒有牽著牛", "已經放開了")
	-- 還沒長成的牛套不了車
	ox._born = island_clock.now() / 86400 - 30
	said = T.intent(st, { action = "pick_up", target = "牛車" }, 60)
	T.eq(said, "水牛還沒長成，拉不動車", "小牛拉不動")
	cleanup(st, ox, now_at)
end)

case("牛車的地形限制：兩格高的坎上不去；滿載上不了陡坡、空車上得去；水深兩格過不去、一格過得去", function()
	local g = T.flat(-190, -240, 22)
	core.set_timeofday(0.5)
	local start = vector.offset(g, -16, 0, 0)
	local st = T.actor(start)
	T.sleep(1)
	local ox = buffalo(vector.offset(start, 0, 0, 2))
	local cpos = vector.offset(start, 0, 0, -2)
	core.set_node(cpos, { name = CART })
	local function hitch()
		T.eq(T.intent(st, { action = "pick_up", target = "牛車" }, 90), "把水牛套上了牛車，牽在手上", "套車")
	end
	local function cart_now()
		return island_actors.leading(st).cart
	end
	-- 地形：往東 8 公尺起高一格、14 公尺起高兩格（都很寬）——從起點往前量 16 公尺升兩格＝12.5%
	local function raise(x0, x1, h)
		for x = x0, x1 do
			for z = -6, 6 do
				for y = 0, h - 1 do
					core.set_node({ x = start.x + x, y = g.y + y, z = start.z + z }, { name = "island_nodes:dirt" })
				end
			end
		end
	end
	raise(8, 13, 1)
	raise(14, 22, 2)
	-- 滿載：還沒動就知道拉不上去
	island_crate.put(cpos, LOG, 21)
	hitch()
	local said = T.intent(st, { action = "walk", target = "東邊不遠處" }, 60)
	T.eq(said, "這段上坡太陡，車上載著東西，牛拉不上去", "滿載上不了 12.5% 的坡")
	T.check(vector.distance(st.obj:get_pos(), start) < 2, "人沒有動")
	-- 空車：上得去（一格一格的坎牛跨得過）
	island_crate.take(cart_now(), LOG, 21)
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 120)
	local p = st.obj:get_pos()
	T.check(p.x - start.x > 12 and p.y > g.y + 0.5, ("空車上了坡（走到 x+%.1f、高 %.1f）"):format(p.x - start.x, p.y - g.y))
	T.check(cart_now().y > g.y, "車也上了坡")
	-- 兩格高的坎：牛車上不去
	local fp = st.obj:get_pos()
	local front = { x = math.floor(fp.x + 0.5), y = math.floor(fp.y + 0.51), z = math.floor(fp.z + 0.5) }
	for z = -6, 6 do
		for y = 0, 1 do
			core.set_node({ x = front.x + 3, y = front.y + y, z = start.z + z }, { name = "island_nodes:dirt" })
		end
	end
	said = T.intent(st, { action = "walk", target = "東邊幾步" }, 60)
	T.eq(said, "前面的坎太高，牛車上不去", "兩格高的坎")
	cleanup(st, ox, cart_now())

	-- 水：另鋪一塊平地。往東 6–8 公尺挖一條兩格深的水溝
	g = T.flat(-190, -240, 22)
	start = vector.offset(g, -16, 0, 0)
	st = T.actor(start)
	T.sleep(1)
	ox = buffalo(vector.offset(start, 0, 0, 2))
	cpos = vector.offset(start, 0, 0, -2)
	core.set_node(cpos, { name = CART })
	local function ditch(x0, x1, depth)
		for x = x0, x1 do
			for z = -8, 8 do
				for y = 1, depth do
					core.set_node({ x = start.x + x, y = g.y - y, z = start.z + z }, { name = "island_nodes:water_source" })
				end
			end
		end
	end
	ditch(6, 8, 2)
	hitch()
	said = T.intent(st, { action = "walk", target = "東邊不遠處" }, 120)
	T.check(st.obj:get_pos().x < start.x + 6, "兩格深的水過不去（" .. tostring(said) .. "）")
	T.check(said:find("水", 1, true), "回報講的是水：" .. tostring(said))
	-- 填成一格深：過得去，車經過的水還在
	for x = 6, 8 do
		for z = -8, 8 do
			core.set_node({ x = start.x + x, y = g.y - 2, z = start.z + z }, { name = "island_nodes:dirt" })
		end
	end
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 120)
	T.intent(st, { action = "walk", target = "東邊幾步" }, 120)
	T.check(st.obj:get_pos().x > start.x + 9, ("一格深的水過得去（走到 x+%.1f）"):format(st.obj:get_pos().x - start.x))
	T.check(cart_now().x > start.x + 8, "車也過了水")
	T.eq(core.get_node({ x = start.x + 7, y = g.y - 1, z = math.floor(st.obj:get_pos().z + 0.5) }).name,
		"island_nodes:water_source", "車走過的那一格水還在")
	cleanup(st, ox, cart_now())
end)
