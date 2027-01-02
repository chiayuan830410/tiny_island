-- 牛車（SPEC §3.5.4）：做車、放上車、牽牛（lead，要寫繩子的編號）、套車（yoke）、卸車（unyoke）、牽著走的地形限制。
-- 純計算的部分（拉不拉得動、走多快）在 cases_pure.lua。

local case, T = island_selftest.case, island_selftest.T

local CART, LOG, WHEEL, FRAME = island_cart.NODE, "island_items:log", "island_items:cart_wheel", "island_items:cart_frame"
local RICE, ROPE = "island_items:rice", "island_items:rope"

-- 回報句裡的編號換成 [n]（號每次跑都不一樣；句子其餘照原樣比）
local function nos(text)
	return (tostring(text):gsub("%[%d+%]", "[n]"))
end

local function body_text(st)
	return table.concat(island_actors.snapshot(st)["身體"], "｜")
end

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

-- 放一頭長成的水牛（k 偶數＝公的）；測試裡不讓牠自己閒晃（T.animal 放出來就站住）
local function buffalo(pos, k)
	local le = T.animal("buffalo", vector.offset(pos, 0, 0.5, 0), { k = k or 2 })
	coroutine.yield()
	return le
end

-- 牽牛、套車、卸車、放開（D70：對象寫編號；牽牛的繩子寫在 with）
local ROPE_W = { { "繩子", col = "身上" } }
local OX, THE_CART = { "水牛", col = "看到" }, { "牛車", col = "看到" }
local function lead_ox(st, with_rope)
	return T.act(st, { action = "lead", target = OX, with = with_rope ~= false and ROPE_W or nil }, 60)
end
local function yoke(st)
	return T.act(st, { action = "yoke", target = OX, to = THE_CART }, 90)
end
local function unyoke(st)
	return T.act(st, { action = "unyoke", target = THE_CART }, 60)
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
	-- 材料在腳邊的地上也算：with 寫地上那幾堆（T.craft 的 ground）；組裝寫 at（北邊那一格，第三個數越大越南）
	local north = vector.offset(base, 0, 0, -1)
	local lack = T.craft(st, "ox_cart", { at = north, ground = true, timeout = 40 })
	T.check((lack:find("車輪", 1, true) or lack:find("車架", 1, true)) and lack:find("什麼也沒做$"), "沒有零件組不起來：" .. lack)
	T.eq(T.craft(st, "cart_wheel", { ground = true, timeout = 160 }), "做好了：車輪", "第一個車輪")
	T.eq(on_ground(base, WHEEL), 1, "車輪背不動，落在腳邊")
	T.eq(T.count(st, WHEEL), 0, "車輪不在身上")
	T.eq(T.craft(st, "cart_wheel", { ground = true, timeout = 160 }), "做好了：車輪", "第二個車輪")
	T.eq(on_ground(base, LOG), 3, "兩個車輪用掉八根原木")
	T.eq(T.craft(st, "cart_frame", { ground = true, timeout = 160 }), "做好了：車架", "車架")
	T.eq(on_ground(base, LOG), 0, "車架用掉三根原木")
	T.eq(T.count(st, "island_items:rope"), 1, "車架用掉一條繩")
	T.eq(T.craft(st, "ox_cart", { ground = true, timeout = 40 }), "沒寫做在哪一格，什麼也沒做", "沒寫 at")
	local made = T.craft(st, "ox_cart", { at = north, ground = true, timeout = 160 })
	T.eq(made, "做好了：牛車，立在 " .. T.at(north) .. "，是 " .. T.no(st, "牛車", "看到"), "組裝")
	local cpos = north
	T.check(island_cart.is_cart(cpos), "北邊那一格是牛車")
	T.eq(on_ground(base, WHEEL) + on_ground(base, FRAME), 0, "零件都用掉了")
	T.eq(T.count(st, "island_items:bamboo_pole"), 0, "編車籠的竹竿用掉了")
	-- 牛車不是構件、也不是拿得起來的東西：pick_up 拿不走；沒寫套哪一頭牛，yoke 套不了
	local cart_no = T.no(st, THE_CART[1], THE_CART.col)
	T.eq(T.act(st, { action = "pick_up", target = cart_no }, 40), cart_no .. " 牛車太重，搬不動，沒拿", "搬不動")
	T.eq(T.act(st, { action = "yoke", to = THE_CART }, 40), "沒寫要套哪一頭牛，沒套車", "R1 沒寫牛")
	T.check(island_cart.is_cart(cpos), "牛車還在")
	-- 通則查得到做法和載重
	local guide = island_guide.lookup("牛車")
	T.check(guide:find("車輪×2", 1, true) and guide:find("700 斤", 1, true), "通則講得出牛車怎麼做、載多少：" .. guide)
	T.check(island_guide.lookup("車輪"):find("材料放在腳邊的地上也算", 1, true), "通則講明車輪的材料放腳邊也算")
	cleanup(st, nil, cpos)
end)

case("牛車：東西放得上去、拿得下來；走近看得到車上有什麼；載滿了就放不上去；車上的東西跟著存在方塊上", function()
	local g = T.flat(-190, -240, 8)
	core.set_timeofday(0.5)
	-- 車放在伸手搆得到的地方（2 m；3 m 上下看站的位置差一點就搆不到）
	local cpos = vector.offset(g, 2, 0, 0)
	core.set_node(cpos, { name = CART })
	local st = T.actor(g, { { name = RICE, count = 10 }, { name = LOG, count = 1 } })
	T.sleep(1)
	local MY_RICE, MY_LOG = { "米（一斤裝）", col = "身上" }, { "原木", col = "身上" }
	T.eq(nos(T.act(st, { action = "put_down", target = MY_RICE, count = "4", to = THE_CART }, 40)), "把 [n] 米（一斤裝）放到了 [n] 牛車上",
		"放上車")
	T.eq(island_crate.count(cpos, RICE), 4, "車上四斤米")
	T.eq(T.count(st, RICE), 6, "身上剩六斤")
	-- 牛車在「看到」欄是一行，走近了同一行接著講車上有什麼（跟箱籃架櫃一樣不另開一欄）
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("一輛牛車", 1, true) and seen:find("沒有套牛", 1, true), "看得到牛車：" .. seen)
	T.check(seen:find("車上有", 1, true) and seen:find("米", 1, true), "走近看得到車上的米：" .. seen)
	local took = T.act(st, { action = "pick_up", target = { "米（一斤裝）", col = "牛車上" }, count = "2" }, 40)
	T.eq(nos(took), "從牛車上拿了 [n] 米（一斤裝） 2 個", "從車上拿")
	T.eq(T.count(st, RICE), 8, "拿回兩斤")
	T.eq(island_crate.count(cpos, RICE), 2, "車上剩兩斤")
	-- 載重上限 420 公斤：車上已經有 400 公斤的原木＋2 斤米（1.2 公斤），再放一根原木（20 公斤）就超過
	island_crate.put(cpos, LOG, 20)
	T.eq(T.act(st, { action = "put_down", target = MY_LOG, count = "1", to = THE_CART }, 40), "牛車上擺不下了", "載滿了")
	T.eq(T.count(st, LOG), 1, "原木還在身上")
	-- 放得上一部分：還剩 18.8 公斤的空，米放得上去
	T.eq(nos(T.act(st, { action = "put_down", target = MY_RICE, count = "全部", to = THE_CART }, 40)),
		"把 [n] 米（一斤裝）放到了 [n] 牛車上", "輕的還放得上")
	T.check(island_crate.kg(cpos) <= island_cart.CART.capacity_kg, "車上不超過載重上限")
	-- 車不在了：他照的那一份快照裡還有那輛車（號先查好，再拿掉車）
	local log_no, cart_no = T.no(st, MY_LOG[1], "身上"), T.no(st, THE_CART[1], "看到")
	core.remove_node(cpos)
	T.eq(T.intent(st, { action = "put_down", target = log_no, count = "1", to = cart_no }, 40),
		cart_no .. " 牛車已經不在 " .. T.at(cpos) .. " 了，沒放下", "車不在了：R4")
	T.eq(T.count(st, LOG), 1, "原木還在身上")
	cleanup(st)
end)

case("牛車：用繩子牽牛、套車、牽著走，牛和車跟在後面、車上的東西跟著走；走不快過牛；卸車、放開", function()
	local g = T.flat(-190, -240, 22)
	core.set_timeofday(0.5)
	local start = vector.offset(g, -16, 0, 0)
	local st = T.actor(start, { { name = ROPE, count = 1 } })
	T.sleep(1)
	local ox = buffalo(vector.offset(start, 4, 0, 2))
	-- 牽牛是養牲口那一套（lead，要寫繩子）；寫得不對照實回報、不走過去
	T.eq(T.act(st, { action = "unyoke" }, 40), "沒寫要卸哪一輛車，沒卸車", "R1 沒寫卸哪一輛")
	T.eq(T.intent(st, { action = "yoke", target = "水牛", to = "牛車" }, 40), "對象寫的是「水牛」，沒有編號，沒套車", "R2 寫名字")
	T.check(lead_ox(st):find("伸手搆不到，沒牽", 1, true), "R5 牛不在手邊")
	T.eq(island_animals.led_by(st.id), nil, "沒牽成")
	T.go(st, "水牛", "看到")
	T.eq(lead_ox(st), "用繩子繫住了水牛，牽在手上", "牽牛")
	T.eq(island_animals.led_by(st.id), ox, "牛記著誰牽著牠")
	T.check(not body_text(st):find("牛車", 1, true), "只牽著牛：" .. body_text(st))
	-- 牽著牛走：牛跟在後面
	T.intent(st, { action = "walk", target = "南邊幾步" }, 60)
	T.check(vector.distance(st.obj:get_pos(), ox.object:get_pos()) < 4, "牛跟在身邊")
	-- 套車（車放在西邊：等一下往東走，車在身後）
	local here = st.obj:get_pos()
	local cpos = { x = math.floor(here.x + 0.5) - 5, y = g.y, z = math.floor(here.z + 0.5) }
	core.set_node(cpos, { name = CART })
	island_crate.put(cpos, RICE, 50)
	T.eq(T.act(st, { action = "yoke", target = OX }, 40), "沒寫要套哪一輛車，沒套車", "R8 沒寫套哪一輛車")
	T.check(yoke(st):find("伸手搆不到，沒套車", 1, true), "R5 車不在手邊：回報、不走過去")
	T.eq(island_actors.leading(st), nil, "沒套成")
	T.go(st, "牛車", "看到")
	T.eq(yoke(st), "把水牛套上了牛車，牽在手上", "套車")
	T.check(body_text(st):find("手上用繩子牽著一隻水牛，牠套著牛車", 1, true), "快照講得出牛套著車：" .. body_text(st))
	T.eq(yoke(st), "手上已經牽著牛車了，沒套車", "不能套兩輛")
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
	-- 走不快過牛拉車的速度（每模擬秒 1 公尺）
	local secs = island_clock.now() - t0
	T.check(moved / secs <= island_cart.CART.ox_mps * 1.1, ("牽著車每秒 %.2f 公尺"):format(moved / secs))
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("套著牛，牽在我手上", 1, true), "自己牽著的車：" .. seen)
	-- 別人卸不了這一輛
	local other = T.actor(vector.offset(p1, 0, 0, 1.5))
	T.sleep(1)
	T.check(unyoke(other):find("套著的牛在別人手上，沒卸車$"), "別人牽著的車")
	T.remove(other)
	-- 卸車：車停在原地，牛還在手上。寫的不是牛車照實回報
	T.check(T.act(st, { action = "unyoke", target = OX }, 40):find("可是牠不是套著牛的牛車，沒卸車$"), "R6 寫了牛")
	T.eq(unyoke(st), "把水牛從車上卸下來了，牛車停在這裡；水牛還牽在手上", "卸車")
	T.eq(island_animals.led_by(st.id), ox, "牛還牽在手上")
	T.intent(st, { action = "walk", target = "北邊幾步" }, 60)
	T.check(island_cart.is_cart(now_at), "卸了車，車不再跟著走")
	T.check(unyoke(st):find("牛車沒有套牛，沒卸車$"), "已經卸了")
	-- 套著車的時候把牛放開：車留在原地，不算牽著了
	T.go(st, "牛車", "看到")
	T.eq(yoke(st), "把水牛套上了牛車，牽在手上", "再套一次")
	T.eq(T.act(st, { action = "release", target = OX }, 60), "把水牛身上的繩子解下來，放開了", "放開")
	T.eq(island_animals.led_by(st.id), nil, "牛沒有人牽了")
	T.eq(island_actors.leading(st), nil, "放開了牛就不算套著車")
	T.check(island_cart.is_cart(now_at), "車留在原地")
	-- 還沒長成的牛套不了車
	T.eq(lead_ox(st), "用繩子繫住了水牛，牽在手上", "再牽起來")
	ox._born = island_clock.now() / 86400 - 30
	T.check(yoke(st):find("水牛還沒長成，拉不動車，沒套車$"), "小牛拉不動")
	cleanup(st, ox, now_at)
end)

case("牛車的地形限制：兩格高的坎上不去；滿載上不了陡坡、空車上得去；水深兩格過不去、一格過得去", function()
	local g = T.flat(-190, -240, 22)
	core.set_timeofday(0.5)
	local start = vector.offset(g, -16, 0, 0)
	local st = T.actor(start, { { name = ROPE, count = 1 } })
	T.sleep(1)
	-- 母牛（k 奇數）：拉不拉得動照牛的體重算，公牛比較重、上得去的坡比較陡。下面那道坡是照母牛鋪的，
	-- 所以先用資料確認前提（體重改了、這裡對不上就會先在這一行講明，不會變成看不懂的「人沒有動」）
	local ox = buffalo(vector.offset(start, 0, 0, 2), 1)
	local FULL_KG, SLOPE = 21 * island_items.kg(LOG), 1 / island_cart.CART.grade_window_m
	local ox_kg = island_animals.kg_now(ox)
	T.check(island_cart.max_grade(FULL_KG, ox_kg) < SLOPE and island_cart.max_grade(0, ox_kg) > 2 * SLOPE,
		("這頭牛（%d 公斤）滿載上不了 %.1f%% 的坡、空車上得了兩倍陡的"):format(ox_kg, SLOPE * 100))
	local cpos = vector.offset(start, 0, 0, -2)
	core.set_node(cpos, { name = CART })
	-- 先用繩子牽牛（lead），再套車（yoke）：牛、車都在兩公尺內
	local function hitch()
		T.eq(lead_ox(st), "用繩子繫住了水牛，牽在手上", "牽牛")
		T.eq(yoke(st), "把水牛套上了牛車，牽在手上", "套車")
	end
	local function cart_now()
		return island_actors.leading(st).cart
	end
	-- 地形：往東 8 公尺起高一格、14 公尺起高兩格（都很寬）——從起點往前量 8 公尺（grade_window_m）升一格＝12.5%（SLOPE）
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
	st = T.actor(start, { { name = ROPE, count = 1 } })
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

case("牛車重開機：車停在原地、車上的東西還在；套著哪一輛不存，牛身上的繩子還在，再牽、再套一次就能走", function()
	local g = T.flat(-190, -240, 22)
	core.set_timeofday(0.5)
	local start = vector.offset(g, -10, 0, 0)
	local st = T.actor(start, { { name = ROPE, count = 1 } })
	T.sleep(1)
	local ox = buffalo(vector.offset(start, 0, 0, 2))
	local cpos = vector.offset(start, -3, 0, 0)
	core.set_node(cpos, { name = CART })
	island_crate.put(cpos, RICE, 30)
	T.eq(lead_ox(st), "用繩子繫住了水牛，牽在手上", "牽牛")
	T.go(st, "牛車", "看到")
	T.eq(yoke(st), "把水牛套上了牛車，牽在手上", "套車")
	T.intent(st, { action = "walk", target = "東邊幾步" }, 60)
	local cart_at = island_actors.leading(st).cart
	T.check(not vector.equals(cart_at, cpos), "車跟著走了幾步")
	-- 重開機：人和牛照存檔紀錄放回去（跟伺服器存檔、讀檔同一份紀錄）；方塊本來就跟著世界存
	local st_rec = core.deserialize(core.serialize(island_actors.record(st)))
	local ox_rec = core.parse_json(core.write_json(island_animals.record_of(ox)))
	T.eq(st_rec.lead, nil, "套著哪一輛車不存")
	island_animals.remove(ox)
	island_actors.despawn(st)
	st = island_actors.restore(st_rec)
	ox = island_animals.restore(ox_rec) -- 不經 T.animal：要測的就是讀檔放回來
	T.still(ox) -- 讀回來的是新的一隻，閒晃的時間重新擲過
	T.wait(function() return island_actors.body(st) end, 20, "人放回來了")
	T.check(island_cart.is_cart(cart_at), "車停在原地")
	T.eq(island_crate.count(cart_at, RICE), 30, "車上的米還在")
	T.eq(island_actors.leading(st), nil, "重開機後不算套著車")
	T.eq(island_animals.led_by(st.id), nil, "手上沒有牽著牛")
	T.eq(island_animals.rope_state(ox), "loose", "繩子還在牛身上，沒人拿著")
	T.eq(T.count(st, ROPE), 0, "繩子不在人身上")
	T.check(not body_text(st):find("牽著", 1, true), "身體欄沒有牽著什麼：" .. body_text(st))
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("一輛牛車", 1, true) and seen:find("沒有套牛", 1, true), "看到的是沒套牛的車：" .. seen)
	-- 再牽（拿起牠身上那一條繩子，不用另外一條）、再套、接著走
	T.check(yoke(st):find("可是牠不是手上牽著的役牛，沒套車$"), "手上沒牽著牛：R6")
	T.go(st, "水牛", "看到")
	T.eq(lead_ox(st, false), "拿起水牛身上的繩子，牽在手上", "再牽（牠身上有繩子，with 不用寫）")
	T.go(st, "牛車", "看到")
	T.eq(yoke(st), "把水牛套上了牛車，牽在手上", "再套")
	local p0 = st.obj:get_pos()
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 120)
	T.check(vector.distance(p0, st.obj:get_pos()) > 8, "接著牽著走")
	local now_at = island_actors.leading(st).cart
	T.check(not vector.equals(now_at, cart_at), "車又跟著走了")
	T.eq(island_crate.count(now_at, RICE), 30, "米跟著車")
	cleanup(st, ox, now_at)
end)
