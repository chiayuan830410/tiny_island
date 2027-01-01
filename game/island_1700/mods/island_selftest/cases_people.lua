-- 人找人：看人看多遠、記得最後看到誰在哪、走向人、說話有沒有人聽到（SPEC §4.2、§4.3）
local T = island_selftest.T
local case = island_selftest.case

local function txt(list)
	return table.concat(list or {}, "｜")
end

-- 把這一帶的野生動物清掉：走路的案例不能因為剛好有山豬路過而提早停
local function clear_animals(g)
	for _, o in ipairs(core.get_objects_inside_radius(g, 120)) do
		local le = o:get_luaentity()
		if le and le._sp then
			o:remove()
		end
	end
end

-- 兩個互相認識的人，隔 gap 公尺站在一塊大平地上
local function pair(cx, cz, gap)
	core.set_timeofday(0.5) -- 正午：別的案例會把時刻撥到夜裡，夜裡看不遠
	local g = T.flat(cx, cz, 30)
	local a = T.actor(vector.offset(g, -gap / 2, 0, 0), {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, gap / 2, 0, 0), {}, { name = "乙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	T.sleep(1)
	return g, a, b
end

case("看人：四十公尺外的熟人看得到，中間有土牆擋著就看不到，還記得最後看到他在哪", function()
	local g, a, b = pair(230, -120, 40)
	local snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("乙某（東", 1, true), "四十公尺外看得到：" .. txt(snap["看到"]))
	T.check(not txt(snap["方位"]):find("最後看到", 1, true), "看得到的人不列在方位欄")
	-- 中間築一道比人高的土牆
	for z = -6, 6 do
		for y = 0, 3 do
			core.set_node(vector.offset(g, 0, y, z), { name = "island_nodes:dirt" })
		end
	end
	snap = island_actors.snapshot(a)
	T.check(not txt(snap["看到"]):find("乙某", 1, true), "被牆擋住看不到：" .. txt(snap["看到"]))
	T.check(txt(snap["方位"]):find("最後看到乙某是在東，幾十步外", 1, true), "記得最後看到他在哪：" .. txt(snap["方位"]))
	T.remove(a)
	T.remove(b)
end)

case("看人：走路的人看得出往哪邊走；走出視線後記得他那時往哪走", function()
	local g, a, b = pair(230, -200, 10)
	island_actors.apply_intent(b, { action = "walk", target = "東邊不遠處" })
	T.sleep(1)
	local snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("正往東走", 1, true), "看得出往東走：" .. txt(snap["看到"]))
	-- 他走遠了（直接搬到一百多公尺外）
	T.wait(function() return b.act.kind == "idle" end, 60, "乙走完")
	island_actors.snapshot(a)
	local far = T.ground(g.x + 150, g.z)
	b.obj:set_pos(far)
	T.sleep(1)
	snap = island_actors.snapshot(a)
	T.check(not txt(snap["看到"]):find("乙某", 1, true), "走遠了看不到")
	T.check(txt(snap["方位"]):find("最後看到乙某是在東", 1, true), "方位欄：" .. txt(snap["方位"]))
	-- 去找他：走到最後看到他的地方，沒看到人；之後就不知道他在哪了
	local wake = T.intent(a, { action = "walk", target = "乙某" }, 120)
	T.eq(wake, "走到最後看到乙某的地方，沒看到他", "走到了沒看到人")
	T.check(a.obj:get_pos().x > g.x + 10, "真的走過去了")
	snap = island_actors.snapshot(a)
	T.check(not txt(snap["方位"]):find("最後看到乙某", 1, true), "那句拿掉了：" .. txt(snap["方位"]))
	wake = T.intent(a, { action = "walk", target = "乙某" }, 30)
	T.eq(wake, "不知道乙某現在在哪裡，沒有動", "不知道他在哪")
	T.remove(a)
	T.remove(b)
end)

case("走向人：看得到的熟人在幾十步外，說要去找他就一路走到他身邊", function()
	local _, a, b = pair(230, -280, 44)
	island_actors.snapshot(a)
	local wake = T.intent(a, { action = "walk", target = "乙某" }, 120)
	T.check(vector.distance(a.obj:get_pos(), b.obj:get_pos()) < 3, "走到他身邊：" .. tostring(wake))
	T.remove(a)
	T.remove(b)
end)

case("說話：指名的人在幾十步外會先走近才開口；不知道他在哪就照說並回報他聽不到；沒人聽到也照實講", function()
	local g, a, b = pair(230, -360, 40)
	island_actors.snapshot(a)
	local wake = T.intent(a, { action = "speak", say = "分我一口水", to = "乙某" }, 120)
	T.eq(wake, "話說完了", "他聽到了")
	T.check(vector.distance(a.obj:get_pos(), b.obj:get_pos()) <= island_actors.HEAR_M, "走到聽得到的距離才說")
	T.check(txt(b.heard):find("分我一口水", 1, true), "乙聽到了：" .. txt(b.heard))
	-- 乙不見了，甲也不知道他在哪
	b.obj:set_pos(T.ground(g.x + 150, g.z))
	a.seen = nil
	T.sleep(1)
	wake = T.intent(a, { action = "speak", say = "你在哪", to = "乙某" }, 60)
	T.eq(wake, "話說完了；乙某不在聽得到的地方", "指名的人聽不到")
	wake = T.intent(a, { action = "speak", say = "有人嗎" }, 60)
	T.eq(wake, "話說完了；附近沒有人聽到", "沒人聽到")
	T.remove(a)
	T.remove(b)
end)

case("給東西：對方在幾十步外會先走過去再給，收到的人記得誰給的；找不到人東西還在身上", function()
	local g, a, b = pair(140, -390, 40)
	a.held = { { name = "island_items:waterskin_full", count = 3 } }
	island_actors.snapshot(a)
	local wake = T.intent(a, { action = "give", target = "水囊 2", to = "乙某" }, 120)
	T.eq(wake, "把水囊（滿） 2 個給了乙某", "給出去了")
	T.eq(T.count(a, "island_items:waterskin_full"), 1, "甲剩一個")
	T.eq(T.count(b, "island_items:waterskin_full"), 2, "乙有兩個")
	T.check(vector.distance(a.obj:get_pos(), b.obj:get_pos()) < 4, "走到身邊才給")
	T.check(txt(b.memory):find("甲某給了我水囊（滿） 2 個", 1, true), "乙記得：" .. txt(b.memory))
	-- 沒寫幾個＝一個
	wake = T.intent(a, { action = "give", target = "水囊", to = "乙某" }, 60)
	T.eq(T.count(b, "island_items:waterskin_full"), 3, "沒寫幾個就給一個：" .. tostring(wake))
	-- 身上沒有、找不到人
	wake = T.intent(a, { action = "give", target = "水囊", to = "乙某" }, 60)
	T.eq(wake, "身上沒有那樣東西", "沒有東西可給")
	a.held = { { name = "island_items:rice", count = 1 } }
	b.obj:set_pos(T.ground(g.x + 150, g.z))
	a.seen = nil
	T.sleep(1)
	wake = T.intent(a, { action = "give", target = "米", to = "乙某" }, 60)
	T.eq(wake, "不知道乙某現在在哪裡，東西沒給出去", "找不到人")
	T.eq(T.count(a, "island_items:rice"), 1, "米還在身上")
	T.remove(a)
	T.remove(b)
end)

case("一路走下去：只說方向不會每二十五公尺停一次，看到新的東西才停並講看到什麼", function()
	core.set_timeofday(0.5)
	local g = T.flat(230, -280, 30)
	clear_animals(g)
	local st = T.actor(vector.offset(g, -28, 0, 0), {})
	island_actors.load_sight(vector.offset(g, 30, 0, 0))
	T.sleep(2)
	clear_animals(g)
	core.add_item(vector.offset(g, 22, 0.5, 0), "island_items:waterskin_full")
	T.sleep(1)
	local from = st.obj:get_pos()
	local wake = T.intent(st, { action = "walk", target = "東邊" }, 180)
	local moved = st.obj:get_pos().x - from.x
	T.check(moved > 30 and moved < 60, "走了不只一段、看到東西就停（走了 " .. moved .. "，" .. tostring(wake) .. "）")
	T.check(tostring(wake):find("走了一段，看到了", 1, true) and tostring(wake):find("地上的水囊（滿）", 1, true),
		"講得出看到什麼：" .. tostring(wake))
	T.remove(st)
end)

case("一路走下去：有人指名叫他就停下來；別人隨口說話不會讓他停", function()
	core.set_timeofday(0.5)
	local g = T.flat(140, -230, 30)
	clear_animals(g)
	local a = T.actor(vector.offset(g, -28, 0, 0), {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, -26, 0, 2), {}, { name = "乙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	island_actors.load_sight(vector.offset(g, 30, 0, 0))
	T.sleep(2)
	clear_animals(g)
	island_actors.apply_intent(a, { action = "walk", target = "東邊" })
	T.sleep(1)
	island_actors.do_speak(b, "今天天氣不錯", nil, nil)
	T.sleep(12)
	T.check(a.act.kind == "walk", "別人隨口說話，他照走：" .. tostring(a.wake))
	b.obj:set_pos(vector.offset(a.obj:get_pos(), 0, 0, 3))
	T.sleep(0.5)
	island_actors.do_speak(b, "等我一下", "甲某", nil)
	T.wait(function() return a.act.kind == "idle" end, 30, "甲停下來")
	T.eq(a.wake, "走到一半，聽到有人叫我，停下來了", "被叫住了")
	T.remove(a)
	T.remove(b)
end)

case("觀察只停一下；從貨箱拿東西沒寫幾個就拿一個", function()
	local g = T.flat(140, -310)
	local st = T.actor(g, {})
	local t0 = core.get_us_time()
	local wake = T.intent(st, { action = "observe" }, 60)
	T.eq(wake, "四周看了一圈", "觀察的回報")
	T.check((core.get_us_time() - t0) / 1e6 < 14, "觀察不到十四秒")
	local cpos = vector.offset(g, 3, 0, 0)
	island_crate.place(cpos, { { name = "island_items:waterskin_full", count = 4 } })
	wake = T.intent(st, { action = "pick_up", target = "水囊" }, 60)
	T.eq(wake, "從貨箱拿了水囊（滿） 1 個", "回報寫明拿了幾個")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "只拿一個")
	wake = T.intent(st, { action = "pick_up", target = "水囊 2" }, 60)
	T.eq(T.count(st, "island_items:waterskin_full"), 3, "寫了兩個就拿兩個：" .. tostring(wake))
	core.remove_node(cpos)
	T.remove(st)
end)

case("身體感覺附十分制；別人很渴看得出來，走開後還記得他那時的樣子", function()
	local g, a, b = pair(140, -470, 6)
	local feel = txt(island_actors.snapshot(a)["身體"])
	T.check(feel:find("不渴（0/10）", 1, true) and feel:find("/10）", 1, true), "身體欄有十分制：" .. feel)
	b.body.water_deficit = b.body.weight * 0.02 * 1.5
	T.check(txt(island_actors.snapshot(b)["身體"]):find("很渴（6/10）", 1, true),
		"很渴是六分：" .. txt(island_actors.snapshot(b)["身體"]))
	local snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("看起來很渴", 1, true), "看得出他很渴：" .. txt(snap["看到"]))
	b.obj:set_pos(T.ground(g.x + 150, g.z))
	T.sleep(1)
	snap = island_actors.snapshot(a)
	T.check(txt(snap["方位"]):find("那時他看起來很渴", 1, true), "記得他那時很渴：" .. txt(snap["方位"]))
	T.remove(a)
	T.remove(b)
end)

case("看過的動物走出視線後還記得在哪；竹竿能當柴生火", function()
	core.set_timeofday(0.5)
	local g = T.flat(140, -550)
	clear_animals(g)
	local st = T.actor(g, { { name = "island_items:flint_steel", count = 1 } })
	local pig = island_animals.spawn_at("pig", vector.offset(g, 5, 0.5, 0), 1)
	T.sleep(1)
	local snap = island_actors.snapshot(st)
	T.check(txt(snap["看到"]):find("豬", 1, true), "看得到豬：" .. txt(snap["看到"]))
	T.check(not txt(snap["方位"]):find("最後看到豬", 1, true), "看得到的不列在方位欄")
	pig.object:remove()
	T.sleep(1)
	snap = island_actors.snapshot(st)
	T.check(txt(snap["方位"]):find("最後看到豬是在", 1, true), "記得豬在哪：" .. txt(snap["方位"]))
	-- 一天之後就不講了
	st.seen_animals.pig.t = st.seen_animals.pig.t - 90000
	snap = island_actors.snapshot(st)
	T.check(not txt(snap["方位"]):find("最後看到豬", 1, true), "過了一天不再講")

	T.eq(T.intent(st, { action = "start_fire" }, 60), "手邊沒有柴（枝柴或竹竿）", "沒柴生不了火")
	st.held[#st.held + 1] = { name = "island_items:bamboo_pole", count = 2 }
	T.eq(T.intent(st, { action = "start_fire" }, 60), "火生起來了", "竹竿當柴")
	T.eq(T.count(st, "island_items:bamboo_pole"), 1, "燒掉一根竹竿")
	T.remove(st)
end)

-- ------------------------------------------------------------------
-- 遠處的火光與煙（SPEC §4.2）
-- ------------------------------------------------------------------
local FIRE = "island_nodes:campfire"

-- 東岸沙灘上的人、山坡上的一堆火（中間是緩坡，沒有山擋著）。回傳 人、火的位置
local function beach_and_hill_fire()
	local fire = T.ground(225, 0)
	core.set_node(fire, { name = FIRE })
	local at = T.ground(480, 0)
	local a = T.actor(at, {}, { name = "望火" })
	clear_animals(at)
	T.sleep(1)
	return a, fire
end

-- 看一眼。剛放到新地方的人，實體偶爾會被引擎收走再放回（幾秒內）；等他站穩再看
local function look(st)
	T.wait(function() return st.obj and st.obj:get_pos() end, 15, "角色站穩")
	return island_actors.snapshot(st)
end

local function no_far_fire(snap)
	local s = txt(snap["看到"])
	return not s:find("火光", 1, true) and not s:find("一道煙", 1, true)
end

case("火光與煙：夜裡遠處看得到火光，白天看到的是煙，下雨、風大、太遠看不到煙", function()
	local a, fire = beach_and_hill_fire()
	core.set_timeofday(0)
	local snap = look(a)
	T.check(txt(snap["看到"]):find("西很遠的地方有火光", 1, true), "夜裡看得到火光：" .. txt(snap["看到"]))
	T.check(not txt(snap["看到"]):find("一堆火", 1, true), "遠處的不講成一堆火：" .. txt(snap["看到"]))
	T.eq(a.sight.glow, "火光", "火光算一種看到的東西（一路走時看到新的會停）")
	T.check(txt(snap["通則"]):find("火：", 1, true), "附火的通則：" .. txt(snap["通則"]))

	core.set_timeofday(0.5)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	snap = look(a)
	T.check(txt(snap["看到"]):find("西很遠的地方有一道煙", 1, true), "白天看到的是煙：" .. txt(snap["看到"]))
	T.check(not txt(snap["看到"]):find("火光", 1, true), "白天遠處看不到火光：" .. txt(snap["看到"]))
	T.eq(a.sight.smoke, "煙", "煙算一種看到的東西")

	island_weather.force = { rate = 0, temp = 26, wind = island_weather.STRONG_WIND_MS }
	T.check(no_far_fire(look(a)), "風很大：煙散了")
	island_weather.force = { rate = 0.5, temp = 26, wind = 3 } -- 不到 1 mm/小時：火不會被澆熄
	T.check(no_far_fire(look(a)), "下雨：看不到煙")
	island_weather.force = { rate = 0, temp = 26, wind = 3 }

	-- 超過距離：把「白天的煙看多遠」調到比這堆火近
	local C = island_actors.FIRE_SIGHT
	local smoke_m, glow_m = C.smoke_m, C.glow_night_m
	C.smoke_m = 200
	local day_far = no_far_fire(look(a))
	C.smoke_m = smoke_m
	core.set_timeofday(0)
	C.glow_night_m = 200
	local night_far = no_far_fire(look(a))
	C.glow_night_m = glow_m
	T.check(day_far, "超過煙看得到的距離：看不到")
	T.check(night_far, "超過火光看得到的距離：看不到")

	island_weather.force = nil
	core.set_timeofday(0.5)
	core.remove_node(fire)
	T.remove(a)
end)

case("火光與煙：被山擋住看不到；火旁有牆，光透不出來、煙照樣看得到", function()
	local a, fire = beach_and_hill_fire()
	-- 島另一頭的火：中間隔著整座山
	local behind = T.ground(-225, 0)
	core.set_node(behind, { name = FIRE })
	core.remove_node(fire)
	core.set_timeofday(0)
	T.check(no_far_fire(look(a)), "山另一邊的火光看不到：" .. txt(look(a)["看到"]))
	core.set_timeofday(0.5)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	local C = island_actors.FIRE_SIGHT
	local smoke_m = C.smoke_m
	C.smoke_m = 2000 -- 就算煙看得到那麼遠，也被山擋著
	local hidden = no_far_fire(look(a))
	C.smoke_m = smoke_m
	T.check(hidden, "山另一邊的煙看不到")
	core.remove_node(behind)

	-- 這一邊的火，朝人的那一面築一道牆
	core.set_node(fire, { name = FIRE })
	for z = -2, 2 do
		for y = 0, 3 do
			core.set_node(vector.offset(fire, 3, y, z), { name = "island_nodes:earth_wall" })
		end
	end
	core.set_timeofday(0)
	T.check(no_far_fire(look(a)), "牆後的火光看不到")
	core.set_timeofday(0.5)
	T.check(txt(look(a)["看到"]):find("有一道煙", 1, true), "牆後的火，煙看得到")

	island_weather.force = nil
	core.remove_node(fire)
	for z = -2, 2 do
		for y = 0, 3 do
			core.remove_node(vector.offset(fire, 3, y, z))
		end
	end
	T.remove(a)
end)

case("火光與煙：火熄了就看不到、方位欄記得最後看到的地方；重讀存檔後登記表還在；火邊的人不重複看到火光", function()
	local a, fire = beach_and_hill_fire()
	core.set_timeofday(0)
	-- 火邊的人：只有「一堆火」，沒有「火光」
	local b = T.actor(vector.offset(fire, 2, 0, 0), {}, { name = "顧火" })
	T.sleep(1)
	local near = txt(look(b)["看到"])
	T.check(near:find("有一堆火在", 1, true), "火邊的人看到一堆火：" .. near)
	T.check(not near:find("火光", 1, true) and not near:find("一道煙", 1, true), "不重複講成火光：" .. near)
	T.remove(b)

	-- 從存檔重讀登記表（等同伺服器重開後）
	local n = #island_core.fires.list()
	island_core.fires.reload()
	T.eq(#island_core.fires.list(), n, "重讀後火的數目不變")
	local snap = look(a)
	T.check(txt(snap["看到"]):find("有火光", 1, true), "重讀後還看得到火光：" .. txt(snap["看到"]))
	T.check(not txt(snap["方位"]):find("最後看到火光", 1, true), "看得到的火不列在方位欄")

	-- 火熄了
	core.remove_node(fire)
	snap = look(a)
	T.check(no_far_fire(snap), "火熄了就看不到：" .. txt(snap["看到"]))
	T.check(txt(snap["方位"]):find("最後看到火光是在西，很遠，要走好一陣子", 1, true), "記得最後看到的地方：" .. txt(snap["方位"]))
	island_core.fires.reload()
	T.check(no_far_fire(look(a)), "重讀後熄掉的火沒有回來")

	-- 走到那裡卻沒有火：照實回報，不再記得
	a.obj:set_pos(vector.offset(fire, 3, 0, 0))
	T.sleep(1)
	T.eq(T.intent(a, { action = "walk", target = "火光" }), "走到最後看到火光的地方，沒看到火", "到了沒有火")
	T.check(not txt(look(a)["方位"]):find("最後看到火光", 1, true), "那句記憶拿掉了")
	core.set_timeofday(0.5)
	T.remove(a)
end)

case("火光與煙：對象寫火光，朝看得到的火光走；近了走到火邊", function()
	local a, fire = beach_and_hill_fire()
	core.set_timeofday(0)
	look(a)
	local d0 = vector.distance(a.obj:get_pos(), fire)
	island_actors.apply_intent(a, { action = "walk", target = "火光" })
	T.wait(function()
		return a.act.kind == "idle" or vector.distance(a.obj:get_pos(), fire) < d0 - 30
	end, 90, "朝火光走")
	T.check(vector.distance(a.obj:get_pos(), fire) < d0 - 20, "朝火光靠近了：" .. tostring(a.wake))
	core.remove_node(fire)
	T.remove(a)
	-- 近到看得出是一堆火：走到火邊停下，不踩進火裡（換一個人在平地上做；從看得到煙的距離走起）
	core.set_timeofday(0.5)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	local g = T.flat(300, 60, 30)
	local by = vector.offset(g, -14, 0, 0)
	core.set_node(by, { name = FIRE })
	a = T.actor(vector.offset(g, 14, 0, 0), {}, { name = "近火" })
	T.sleep(1)
	T.check(txt(look(a)["看到"]):find("有一道煙", 1, true), "二十八公尺外白天看到的是煙")
	T.intent(a, { action = "walk", target = "火" }, 60)
	local d = vector.distance(a.obj:get_pos(), by)
	T.check(d < 3.5 and d > 0.8, "停在火邊：離火 " .. d)
	island_weather.force = nil
	core.remove_node(by)
	T.remove(a)
end)

case("火的登記表：放下去就登記、記得什麼時候燒完、燒完就除名；沒人在旁邊的火也會被雨澆熄", function()
	local g = T.flat(300, 60)
	local a = T.actor(g, {}) -- 有人在，這一帶才會跑（計時器會走）
	local function listed(p)
		for _, rec in ipairs(island_core.fires.list()) do
			if vector.equals(rec, p) then
				return rec
			end
		end
	end
	local p = vector.offset(g, 3, 0, 0)
	core.set_node(p, { name = FIRE })
	T.check(listed(p), "放下去就登記")
	T.eq(listed(p).out, nil, "沒有計時器的火：不知道什麼時候燒完")
	core.get_node_timer(p):start(1000)
	T.wait(function() return listed(p).out end, 15, "記下燒完的時刻")
	T.check(math.abs(listed(p).out - core.get_gametime() - 1000) < 20, "燒完的時刻＝計時器剩下的時間")
	core.get_node_timer(p):start(1)
	T.wait(function() return not listed(p) end, 15, "燒完就除名")
	T.check(core.get_node(p).name ~= FIRE, "火堆燒完了")
	-- 不經 on_destruct 消失的火（整塊地被重寫）：核對時除名
	core.set_node(p, { name = FIRE })
	T.flat(300, 60)
	T.check(not listed(p), "地圖上已經不是火：除名")
	T.remove(a)

	-- 沒人在旁邊的火：下雨一樣澆熄
	local far = T.ground(225, 0)
	core.set_node(far, { name = FIRE })
	T.sleep(1)
	island_weather.force = { rate = 10, temp = 26, wind = 3 }
	T.wait(function() return not listed(far) end, 15, "遠處沒人顧的火被雨澆熄")
	island_weather.force = nil
	core.load_area(far, far)
	T.check(core.get_node(far).name ~= FIRE, "火堆不在了")
end)
