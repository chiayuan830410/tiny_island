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
			island_animals.remove(le)
		end
	end
end

-- 兩個互相認識的人，隔 gap 公尺站在一塊大平地上（正午、晴天：認不認得出人跟著光線、雨變）
local function pair(cx, cz, gap)
	core.set_timeofday(0.5)
	T.fine_weather()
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

-- 機器忙的時候，鋪平台、等角色站穩可以花掉一分多鐘真實時間；測試跑五倍速（一天四分鐘），
-- 撥好的正午要是還照真實時間往前走，輪到檢查時已經是傍晚或夜裡，四十公尺外的熟人只看得出「一個人」
-- （2027-01-01 完整測試 people、vision、fight 三組一起這樣失敗）。這裡把日夜撥快、讓伺服器空轉兩秒
-- ＝準備場地花掉半天，確定案例撥好的時刻不會自己走掉
local HALF_DAY_REAL_S = 2 -- 日夜撥快到兩個真實秒走半天
case("測試的前提：準備場地慢到日夜走過半天，案例撥好的時刻不會跟著走，四十公尺外的熟人照樣認得出", function()
	local _, a, b = pair(230, -120, 40)
	core.settings:set("time_speed", tostring(86400 / 2 / HALF_DAY_REAL_S))
	T.sleep(HALF_DAY_REAL_S)
	T.speed() -- 日夜的速度回到測試的檔位
	local seen = txt(island_actors.snapshot(a)["看到"])
	T.check(seen:find("乙某（東", 1, true), "四十公尺外認得出是誰：" .. seen)
	T.check(math.abs(core.get_timeofday() - 0.5) < 0.01, "還是正午：" .. core.get_timeofday() * 24 .. " 點")
	T.remove(a)
	T.remove(b)
end)

case("看人：走路的人看得出往哪邊走；走出視線後記得他那時往哪走", function()
	local g, a, b = pair(230, -200, 10)
	T.speed("1/20") -- 要趁他還在走的時候看他：用最慢的檔位
	island_actors.apply_intent(b, { action = "walk", target = "東邊不遠處" })
	T.sleep(1)
	local snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("正往東走", 1, true), "看得出往東走：" .. txt(snap["看到"]))
	-- 他走遠了（直接搬到一百多公尺外）
	T.wait(function() return b.act.kind == "idle" end, 60, "乙走完")
	island_actors.snapshot(a)
	local far = T.ground(g.x + 150, g.z)
	b.obj:set_pos(far)
	-- 他是被直接搬過去的，不是甲看著走過去的：甲不會還認得出遠處那個人是他
	--（看著走遠的人認得出來是另一條規則，vision 組有案例）
	a.tracked = nil
	T.sleep(1)
	snap = island_actors.snapshot(a)
	T.check(not txt(snap["看到"]):find("乙某", 1, true), "走遠了認不出是他：" .. txt(snap["看到"]))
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
	-- 乙不見了，甲也不知道他在哪（直接搬走的：甲沒有看著他走遠）
	b.obj:set_pos(T.ground(g.x + 150, g.z))
	a.seen, a.tracked = nil, nil
	T.sleep(1)
	wake = T.intent(a, { action = "speak", say = "你在哪", to = "乙某" }, 60)
	T.eq(wake, "話說完了；乙某不在聽得到的地方", "指名的人聽不到")
	wake = T.intent(a, { action = "speak", say = "有人嗎" }, 60)
	T.eq(wake, "話說完了；附近沒有人聽到", "沒人聽到")
	T.remove(a)
	T.remove(b)
end)

case("就在旁邊的人（3 m 內）：說去找他＝已經在他身邊、給東西不用走；不在旁邊才走過去", function()
	local _, a, b = pair(60, -400, 2.6)
	a.held = { { name = "island_items:rice", count = 2 } }
	local p0 = a.obj:get_pos()
	T.check(vector.distance(p0, b.obj:get_pos()) < island_actors.NEAR_M, "兩人就在旁邊")
	T.check(txt(island_actors.snapshot(a)["看到"]):find("乙某（東，就在旁邊）", 1, true), "快照說乙就在旁邊")
	T.eq(T.intent(a, { action = "walk", target = "乙某" }, 30), "就在乙某身邊", "就在旁邊：不用走")
	T.check(vector.distance(a.obj:get_pos(), p0) < 0.3, "沒有動")
	T.eq(T.intent(a, { action = "give", target = "米 1", to = "乙某" }, 30), "把米（一斤裝） 1 個給了乙某", "就在旁邊直接給")
	T.check(vector.distance(a.obj:get_pos(), p0) < 0.3, "給的時候也沒有走")
	-- 不在旁邊（幾步外）：走過去，停在他前面一臂之外
	b.obj:set_pos(vector.offset(b.obj:get_pos(), 3, 0, 0))
	T.sleep(1)
	T.check(txt(island_actors.snapshot(a)["看到"]):find("乙某（東，幾步外）", 1, true), "快照說乙在幾步外")
	T.intent(a, { action = "walk", target = "乙某" }, 60)
	local d = vector.distance(a.obj:get_pos(), b.obj:get_pos())
	T.check(d < island_actors.NEAR_M, "走到他旁邊了（" .. d .. " m）")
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
	T.check(vector.distance(a.obj:get_pos(), b.obj:get_pos()) < island_actors.NEAR_M, "走到身邊（就在旁邊）才給")
	T.check(txt(b.memory):find("甲某給了我水囊（滿） 2 個", 1, true), "乙記得：" .. txt(b.memory))
	-- 沒寫幾個＝一個
	wake = T.intent(a, { action = "give", target = "水囊", to = "乙某" }, 60)
	T.eq(T.count(b, "island_items:waterskin_full"), 3, "沒寫幾個就給一個：" .. tostring(wake))
	-- 身上沒有、找不到人
	wake = T.intent(a, { action = "give", target = "水囊", to = "乙某" }, 60)
	T.eq(wake, "身上沒有水囊", "沒有東西可給：照實講沒有哪樣")
	a.held = { { name = "island_items:rice", count = 1 } }
	b.obj:set_pos(T.ground(g.x + 150, g.z))
	a.seen, a.tracked = nil, nil -- 直接搬走的：甲沒有看著他走遠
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
	-- 水囊放在離人 50 公尺的地方，不在人鎖住的那一圈裡：那一塊不在記憶體的話東西放不上去
	T.check(core.add_item(T.keep(vector.offset(g, 22, 0.5, 0)), "island_items:waterskin_full"), "水囊放得上去")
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
	-- 要在他走到一半的時候叫他：用最慢的檔位（5 倍速時兩百公尺一眨眼就走完了）
	T.speed("1/20")
	island_actors.apply_intent(a, { action = "walk", target = "東邊" })
	T.sleep(1)
	island_actors.do_speak(b, "今天天氣不錯", nil, nil)
	T.sleep(3)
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
	a.tracked = nil -- 直接搬走的：甲沒有看著他走遠
	T.sleep(1)
	snap = island_actors.snapshot(a)
	T.check(txt(snap["方位"]):find("那時他看起來很渴", 1, true), "記得他那時很渴：" .. txt(snap["方位"]))
	T.remove(a)
	T.remove(b)
end)

case("看過的動物走出視線後還記得在哪；竹竿能當柴生火", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	core.set_timeofday(0.5)
	local g = T.flat(140, -550)
	clear_animals(g)
	local st = T.actor(g, { { name = "island_items:flint_steel", count = 1 } })
	local pig = T.animal("pig", vector.offset(g, 5, 0.5, 0))
	T.sleep(1)
	local snap = island_actors.snapshot(st)
	T.check(txt(snap["看到"]):find("豬", 1, true), "看得到豬：" .. txt(snap["看到"]))
	T.check(not txt(snap["方位"]):find("最後看到豬", 1, true), "看得到的不列在方位欄")
	island_animals.remove(pig)
	T.sleep(1)
	snap = island_actors.snapshot(st)
	T.check(txt(snap["方位"]):find("最後看到豬是在", 1, true), "記得豬在哪：" .. txt(snap["方位"]))
	-- 一天之後就不講了
	st.seen_animals.pig.t = st.seen_animals.pig.t - 90000
	snap = island_actors.snapshot(st)
	T.check(not txt(snap["方位"]):find("最後看到豬", 1, true), "過了一天不再講")

	T.eq(T.intent(st, { action = "start_fire" }, 60), "手邊沒有柴（枝柴、枯枝、竹竿、斷掉的木柄或木炭）", "沒柴生不了火")
	st.held[#st.held + 1] = { name = "island_items:bamboo_pole", count = 2 }
	T.eq(T.intent(st, { action = "start_fire" }, 60), "火生起來了", "竹竿當柴")
	T.eq(T.count(st, "island_items:bamboo_pole"), 1, "燒掉一根竹竿")
	T.remove(st)
end)

-- ------------------------------------------------------------------
-- 遠處的火光與煙（SPEC §4.2）
-- ------------------------------------------------------------------
local FIRE = "island_nodes:campfire"

-- 東岸沙灘上的人、山坡上的一堆火（中間是緩坡，沒有山擋著）。回傳 人、火的位置。
-- 晴天：露天的火下雨會熄，雨、大風也看不到煙（SPEC §3.3、§4.2）；要看下雨的案例自己再撥
local function beach_and_hill_fire()
	T.fine_weather()
	local fire = T.ground(225, 0)
	core.set_node(fire, { name = FIRE })
	local at = T.ground(480, 0)
	local a = T.actor(at, {}, { name = "望火" })
	clear_animals(at)
	T.sleep(1)
	return a, fire
end

-- 把那堆火拿掉。火在山坡上、人在 255 公尺外的沙灘，火那一塊沒有人鎖著，案例跑到這裡多半已經被卸掉：
-- 不先讀回來，拿不掉（引擎對不在記憶體的格什麼都不做），火留在登記表裡，後面看遠處火光的案例就多看到一堆
local function remove_fire(fire)
	core.load_area(fire)
	core.remove_node(fire)
	T.check(core.get_node(fire).name ~= FIRE, "那堆火拿掉了")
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
	T.fine_weather()
	snap = look(a)
	T.check(txt(snap["看到"]):find("西很遠的地方有一道煙", 1, true), "白天看到的是煙：" .. txt(snap["看到"]))
	T.check(not txt(snap["看到"]):find("火光", 1, true), "白天遠處看不到火光：" .. txt(snap["看到"]))
	T.eq(a.sight.smoke, "煙", "煙算一種看到的東西")

	island_weather.force = { rate = 0, temp = 26, wind = island_weather.STRONG_WIND_MS }
	T.check(no_far_fire(look(a)), "風很大：煙散了")
	island_weather.force = { rate = 0.5, temp = 26, wind = 3 } -- 不到 1 mm/小時：火不會被澆熄
	T.check(no_far_fire(look(a)), "下雨：看不到煙")
	T.fine_weather()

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
	remove_fire(fire)
	T.remove(a)
end)

case("火光與煙：被山擋住看不到；火旁有牆，光透不出來、煙照樣看得到", function()
	local a, fire = beach_and_hill_fire()
	T.keep(fire) -- 後面要在這堆火旁邊築牆、再拆掉，人一直在 255 公尺外
	-- 島另一頭的火：中間隔著整座山
	local behind = T.ground(-225, 0)
	core.set_node(behind, { name = FIRE })
	remove_fire(fire)
	core.set_timeofday(0)
	T.check(no_far_fire(look(a)), "山另一邊的火光看不到：" .. txt(look(a)["看到"]))
	core.set_timeofday(0.5)
	T.fine_weather()
	local C = island_actors.FIRE_SIGHT
	local smoke_m = C.smoke_m
	C.smoke_m = 2000 -- 就算煙看得到那麼遠，也被山擋著
	local hidden = no_far_fire(look(a))
	C.smoke_m = smoke_m
	T.check(hidden, "山另一邊的煙看不到")
	remove_fire(behind)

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
	remove_fire(fire)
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
	remove_fire(fire)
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
	remove_fire(fire)
	T.remove(a)
	-- 近到看得出是一堆火：走到火邊停下，不踩進火裡（換一個人在平地上做）
	core.set_timeofday(0.5)
	T.fine_weather()
	local g = T.flat(300, 60, 30)
	local by = vector.offset(g, -14, 0, 0)
	core.set_node(by, { name = FIRE })
	-- 直接擺出來的火堆上面沒有柴，是「只剩餘燼」，白天十幾公尺內才認得出來（SPEC §4.2 火光與煙）；
	-- 這裡要的是一堆燒得正旺的火，照點火的程序添一根柴
	island_nodes.light_fire(by, core.registered_nodes[FIRE]._burn_s, 1)
	a = T.actor(vector.offset(g, 14, 0, 0), {}, { name = "近火" })
	T.sleep(1)
	-- 原本白天 20 公尺外就只看得到煙；照火焰的大小算，白天六十幾公尺內看得出是一堆火
	T.check(txt(look(a)["看到"]):find("有一堆火在西幾十步外", 1, true), "二十八公尺外白天看得出是一堆火：" .. txt(look(a)["看到"]))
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
	T.eq(listed(p).out, nil, "直接放下去、沒記燒到什麼時候的火：不知道什麼時候燒完")
	-- 火燒到什麼時候記在火自己身上（世界時鐘的時刻，island_nodes.light_fire），不是引擎的計時器
	island_nodes.light_fire(p, 1000)
	T.check(math.abs(listed(p).out - island_clock.now() - 1000) < 1, "燒完的時刻＝那堆火自己記的時刻（模擬秒）")
	island_nodes.light_fire(p, 1)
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

-- ------------------------------------------------------------------
-- 以下「遺體」的案例會把世界時鐘往後撥四十幾天，排在這一組最後
-- 遺體（SPEC §4.1 死後、§4.2 遺體）
-- ------------------------------------------------------------------
local function has(list, s)
	return txt(list):find(s, 1, true) ~= nil
end

case("遺體：人死了原地留下遺體和身上的東西；認識的人認得出、記住、不再當活人指路；不認識的只看得出性別年紀；東西拿得走；讀檔後還在", function()
	core.set_timeofday(0.5)
	local g = T.flat(340, -120, 70)
	clear_animals(g)
	local a = T.actor(vector.offset(g, -3, 0, 0), {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, 3, 0, 0), {
		{ name = "island_items:axe", count = 1 }, { name = "island_items:waterskin_empty", count = 2 } },
		{ name = "乙某" })
	local c = T.actor(vector.offset(g, 0, 0, -5), {}, { name = "丙某" })
	a.known[b.id] = b.name
	b.sex, b.age = "男", 32
	b.body.water_deficit = b.body.weight * 0.02 * 1.5 -- 渴到外表看得出來
	T.sleep(1)
	T.check(has(island_actors.snapshot(a)["看到"], "乙某（東"), "活著的時候看得到他")
	T.check(a.seen[b.id], "記了最後看到他的位置")
	local died_at = b.obj:get_pos()
	island_actors.die(b, "脫水")
	T.sleep(1)

	local rs = island_remains.near(g, 12)
	T.eq(#rs, 1, "原地有一具遺體")
	T.eq(rs[1].rec.id, b.id, "是他的")
	T.check(vector.distance(rs[1].pos, died_at) < 2, "就在他死的地方")
	local rpos = rs[1].pos

	-- 認識的人
	local snap = island_actors.snapshot(a)
	T.check(has(snap["看到"], "乙某的遺體（東，幾步外），嘴唇乾裂、眼窩凹陷"), "認得出是誰：" .. txt(snap["看到"]))
	T.check(has(snap["看到"], "地上有" .. island_actors.item_zh("island_items:axe")), "身上的東西在地上：" .. txt(snap["看到"]))
	T.check(has(snap["記得"], "看到了乙某的遺體"), "記住了：" .. txt(snap["記得"]))
	T.check(not has(snap["方位"], "最後看到乙某"), "不再當活人指路：" .. txt(snap["方位"]))
	T.eq(a.seen[b.id], nil, "最後看到的位置拿掉了")
	T.check(not core.write_json(snap):find("脫水", 1, true), "內部的死因字串不給角色")
	T.check(not has(snap["看到"], "乙某（"), "他不再是看得到的活人")

	-- 不認識的人
	snap = island_actors.snapshot(c)
	T.check(has(snap["看到"], "一具男人的遺體（"), "陌生人只看得出是什麼樣的人：" .. txt(snap["看到"]))
	T.check(has(snap["看到"], "年約 30 歲，嘴唇乾裂"), "看得出大概年紀與外觀：" .. txt(snap["看到"]))
	T.check(not core.write_json(snap):find("乙某", 1, true), "看不出名字")
	T.check(not has(c.memory, "遺體") and not c.dead_seen, "陌生人的遺體不進記得、方位")

	-- 別人拿得走他的東西（照原本的拿取與負重）
	local axe_zh = island_actors.item_zh("island_items:axe"):gsub("（.*）", "")
	T.intent(a, { action = "pick_up", target = axe_zh }, 60)
	T.eq(T.count(a, "island_items:axe"), 1, "斧頭拿走了")
	T.check(not has(island_actors.snapshot(c)["看到"], "地上有" .. island_actors.item_zh("island_items:axe")), "地上沒有斧頭了")

	-- 快照不含自己：編號跟自己一樣的遺體不列
	island_remains.place(vector.offset(g, 0, -0.5, 4), a, "測試")
	snap = island_actors.snapshot(a)
	T.check(not has(snap["看到"], "一具") and not has(snap["看到"], "甲某"), "看不到自己的遺體：" .. txt(snap["看到"]))
	core.remove_node(vector.offset(g, 0, 0, 4))

	-- 走遠了：方位欄講遺體在哪；說要去就走得回去
	a.obj:set_pos(vector.offset(g, -66, 0, 0))
	T.sleep(1)
	snap = island_actors.snapshot(a)
	T.check(not has(snap["看到"], "遺體"), "太遠看不到：" .. txt(snap["看到"]))
	T.check(has(snap["方位"], "乙某的遺體在東，幾十步外"), "方位欄：" .. txt(snap["方位"]))
	-- 稱呼裡有「水」字、身邊又有流水：還是走回遺體，不是走去水邊
	a.known[b.id] = "乙阿水"
	core.set_node(vector.offset(g, -66, -1, 6), { name = "island_nodes:water_source" })
	island_actors.apply_intent(a, { action = "walk", target = "乙阿水的遺體" })
	T.wait(function()
		return vector.distance(a.obj:get_pos(), rpos) < 3 and a.act.kind == "idle"
	end, 90, "走回遺體那裡")

	-- 讀檔接續：死者已經不在角色表裡，看的人照存檔放回來，看到的一樣
	island_actors.forget(b.id)
	local rec = core.deserialize(core.serialize(island_actors.record(a)))
	island_actors.despawn(a)
	local back = island_actors.restore(rec)
	T.check(back, "放回來")
	T.sleep(1)
	snap = island_actors.snapshot(back)
	T.check(has(snap["看到"], "乙阿水的遺體（"), "讀檔後還認得：" .. txt(snap["看到"]))
	T.check(back.dead_seen[b.id], "記得遺體在哪")
	local n = 0
	for _, m in ipairs(back.memory) do
		n = n + (m:find("遺體", 1, true) and 1 or 0)
	end
	T.eq(n, 1, "同一具遺體只記一次")
	T.remove(back)
	T.remove(c)
end)

case("遺體：隨時間從新鮮、腐爛到白骨；腐爛了熟人還認得、陌生人只分得出大人；成了白骨，沒看過的熟人認不出、看過的還知道是誰", function()
	core.set_timeofday(0.5)
	local g = T.flat(320, -300, 12)
	clear_animals(g)
	local function viewer(dx, dz, name, knows)
		local st = T.actor(vector.offset(g, dx, 0, dz), {}, { name = name })
		return st
	end
	local b = T.actor(g, {}, { name = "乙某" })
	b.sex, b.age = "女", 24
	local a, c, d, e = viewer(-4, 0, "甲某"), viewer(4, 0, "丙某"), viewer(0, 4, "丁某"), viewer(0, -4, "戊某")
	a.known[b.id], d.known[b.id], e.known[b.id] = b.name, b.name, b.name
	T.sleep(1)
	island_actors.die(b, "飢餓")
	T.sleep(1)
	local rpos = island_remains.near(g, 6)[1].pos
	local function node()
		return core.get_node(rpos).name
	end
	T.check(node():find("remains_fresh", 1, true), "一開始是新鮮的：" .. node())
	T.check(has(island_actors.snapshot(a)["看到"], "乙某的遺體（"), "甲認出來了")
	T.check(has(island_actors.snapshot(c)["看到"], "一具女人的遺體（"), "陌生人看得出是女人")

	-- 第 3 天：腐爛
	island_clock.advance(3 * 86400)
	local snap = island_actors.snapshot(a)
	T.check(has(snap["看到"], "乙某的遺體（東，幾步外），已經腐爛"), "看過的人：" .. txt(snap["看到"]))
	T.check(not has(snap["看到"], "面目認不出來"), "認得的人不講認不出來")
	snap = island_actors.snapshot(e)
	T.check(has(snap["看到"], "乙某的遺體（"), "腐爛了，第一次看到的熟人還認得：" .. txt(snap["看到"]))
	T.check(has(e.memory, "看到了乙某的遺體"), "也記住了")
	snap = island_actors.snapshot(c)
	T.check(has(snap["看到"], "一具大人的遺體（"), "陌生人只分得出大人：" .. txt(snap["看到"]))
	T.check(has(snap["看到"], "已經腐爛，面目認不出來"), "外觀：" .. txt(snap["看到"]))
	T.wait(function() return node():find("remains_decay", 1, true) end, 50, "畫面上的樣子換成腐爛")

	-- 第 43 天：白骨
	island_clock.advance(40 * 86400)
	T.check(has(island_actors.snapshot(a)["看到"], "乙某的骨骸（"), "看過的人還知道是誰")
	snap = island_actors.snapshot(d)
	T.check(has(snap["看到"], "一具大人的骨骸（"), "沒看過的熟人認不出：" .. txt(snap["看到"]))
	T.check(not has(snap["看到"], "乙某") and not has(d.memory, "乙某") and not d.dead_seen, "也就不會記成是她")
	T.check(has(island_actors.snapshot(c)["看到"], "一具大人的骨骸（"), "陌生人")
	T.wait(function() return node() == "island_actors:remains_bones" end, 50, "畫面上的樣子換成白骨")
	T.eq(island_remains.read(rpos).cause, "飢餓", "死因還在遺體的資料裡（給觀察者）")
	for _, st in ipairs({ a, c, d, e }) do
		T.remove(st)
	end
end)

case("遺體：掉進深水沉到水底，岸上看不到；淺水裡的看得到", function()
	core.set_timeofday(0.5)
	local g = T.flat(380, -230, 12)
	clear_animals(g)
	local a = T.actor(g, {}, { name = "甲某" })
	-- 東邊一個三格深的水坑、西邊一個一格深的
	for dy = -3, -1 do
		core.set_node(vector.offset(g, 4, dy, 0), { name = "island_nodes:water_source" })
	end
	core.set_node(vector.offset(g, -4, -1, 0), { name = "island_nodes:water_source" })
	local deep = island_remains.place(vector.offset(g, 4, -0.5, 0), { id = 90001, name = "丙", skin = "blue" }, "溺水")
	T.eq(deep.y, g.y - 3, "沉到水底")
	T.check(not has(island_actors.snapshot(a)["看到"], "遺體"), "水面下的看不到")
	local shallow = island_remains.place(vector.offset(g, -4, -0.5, 0), { id = 90002, name = "丁", skin = "blue" }, "溺水")
	T.eq(shallow.y, g.y - 1, "淺水裡")
	T.check(has(island_actors.snapshot(a)["看到"], "一具遺體（西，幾步外）"), "淺水裡的看得到："
		.. txt(island_actors.snapshot(a)["看到"]))
	T.remove(a)
end)

case("日數全專案一致：登島當天＝第 0 天，全島面板、/weather、遺體視窗講的是同一個數（SPEC §5）", function()
	T.set_day(0)
	T.eq(island_clock.day(), 0, "登島當天")
	local hud = island_observer.hud_text()
	T.check(hud:find("登島第 0 天", 1, true), "常駐摘要：" .. hud)
	local _, w = core.registered_chatcommands.weather.func("selftest", "")
	T.check(w:find("登島第 0 天", 1, true), "/weather：" .. w)
	local lines = island_remains.observer_lines({ id = 90010, name = "戊", t = island_clock.now(), cause = "飢餓" })
	T.check(lines[3]:find("死於登島後第 0 天", 1, true), "遺體視窗：" .. lines[3])
	T.set_day(3)
	T.check(island_observer.hud_text():find("登島第 3 天", 1, true), "第 3 天：" .. island_observer.hud_text())
end)

case("對死了的人說話、給東西：看過他遺體的人得到「已經死了」，不是對活人的講法；沒看過的照舊去找", function()
	core.set_timeofday(0.5)
	local g = T.flat(360, -160, 20)
	clear_animals(g)
	local a = T.actor(vector.offset(g, -3, 0, 0), { { name = "island_items:fruit", count = 1 } }, { name = "甲某" })
	local b = T.actor(vector.offset(g, 3, 0, 0), {}, { name = "乙某" })
	local c = T.actor(vector.offset(g, 0, 0, -15), { { name = "island_items:fruit", count = 1 } }, { name = "丙某" })
	a.known[b.id], c.known[b.id] = "乙某", "乙某"
	T.sleep(1)
	island_actors.die(b, "測試")
	T.sleep(1)
	island_actors.snapshot(a) -- 看到遺體、認出來
	T.check(a.dead_seen and a.dead_seen[b.id], "甲某認出了乙某的遺體")
	island_actors.apply_intent(a, { action = "speak", say = "乙某，醒醒", to = "乙某" })
	T.wait(function() return a.act.kind == "idle" end, 30, "話說完")
	T.eq(a.wake, "話說完了；乙某已經死了", "說話的回報")
	T.eq(T.intent(a, { action = "give", target = "野果", to = "乙某" }), "乙某已經死了，東西沒給出去", "給東西的回報")
	T.eq(T.count(a, "island_items:fruit"), 1, "東西還在身上")
	-- 重開機後死者不在角色表裡了：照看過的遺體認，講法一樣
	island_actors.forget(b.id)
	T.eq(T.intent(a, { action = "give", target = "野果", to = "乙某" }), "乙某已經死了，東西沒給出去", "重開機後也一樣")
	-- 丙某沒看過遺體、不知道他死了：世界不替他揭曉
	T.check(not (c.dead_seen and c.dead_seen[b.id]), "丙某沒看過遺體")
	local w = T.intent(c, { action = "give", target = "野果", to = "乙某" }, 60)
	T.check(not w:find("死", 1, true), "沒看過遺體的人不會從回報知道他死了：" .. w)
	T.remove(a)
	T.remove(c)
end)

case("觀察與休息各算各的連續次數：看了三次再歇，第一次歇還是 48 分鐘（SPEC §4.3）", function()
	local g = T.flat(160, -330)
	local st = T.actor(g, {})
	for _ = 1, 3 do
		island_actors.apply_intent(st, { action = "observe" })
		st.act = { kind = "idle" } -- 不必真的等它看完：這裡要的是連續次數
	end
	island_actors.apply_intent(st, { action = "rest" })
	T.eq(st.act.left, 48 * 60, "連續看過三次之後的第一次歇")
	st.act = { kind = "idle" }
	island_actors.apply_intent(st, { action = "rest" })
	T.eq(st.act.left, 72 * 60, "連續歇第二次多 24 分鐘")
	st.act = { kind = "idle" }
	island_actors.apply_intent(st, { action = "observe" })
	T.eq(st.act.left, 8, "歇過再看：第一次看一圈 8 秒")
	T.remove(st)
end)

case("最後看到的人：順路經過那個地方、人不在，那一句就拿掉，不必是專程去找（SPEC §4.2）", function()
	local g, a, b = pair(250, -200, 20)
	island_actors.snapshot(a)
	T.check(a.seen[b.id], "看到了乙某，記下位置")
	local last = vector.new(a.seen[b.id])
	-- 乙某走遠（看不到了）
	b.obj:set_pos(vector.offset(g, 0, 0, 200))
	T.sleep(1)
	T.check(txt(island_actors.snapshot(a)["方位"]):find("最後看到乙某", 1, true), "看不到了，方位欄記得")
	-- 甲某自己走到那附近（不是為了找乙某）：人不在那裡
	a.obj:set_pos(vector.offset(last, -3, 0, 0))
	T.sleep(1)
	local snap = island_actors.snapshot(a)
	T.check(not txt(snap["方位"]):find("最後看到乙某", 1, true), "到了那裡沒看到人，這句拿掉：" .. txt(snap["方位"]))
	T.eq(a.seen[b.id], nil, "不再記得他在那裡")
	-- 接著說要去找他：剛失去線索，回報的是走到了沒看到
	T.eq(T.intent(a, { action = "walk", target = "乙某" }, 30), "走到最後看到乙某的地方，沒看到他", "去找他")
	T.eq(T.intent(a, { action = "walk", target = "乙某" }, 30), "不知道乙某現在在哪裡，沒有動", "再找一次：不知道他在哪")
	T.remove(a)
	T.remove(b)
end)

-- ------------------------------------------------------------------
-- 快照講到的東西，走路都認得（SPEC §4.2「走路都認得」）。
-- 起因：2027-01-01 一局 32 次，快照寫著看得到火、月桃、竹子、竹牆，走路對象寫它卻回「看不到那個地方」。
-- 這條把快照「看到」「方位」欄實際出現的每一行都拿來走：快照加了新東西、忘了登記或忘了接走路，這裡就失敗
-- ------------------------------------------------------------------
case("走路認得快照裡講到的每一樣東西：看到欄、遠處欄、方位欄每一行的叫法和整行原文都走得過去", function()
	core.set_timeofday(0.5)
	T.fine_weather() -- 火要燒著、煙要看得到：固定成晴天
	local g = T.flat(-200, 230, 16)
	clear_animals(g)
	local function at(dx, dy, dz)
		return vector.offset(g, dx, dy, dz)
	end
	-- 場景：樹、竹、月桃、豬、地上的東西、貨箱、田、竹牆、流水、井、海水、火、認得的人、陌生人
	local tree = at(6, 0, 6)
	island_nodes.place_tree(vector.offset(tree, 0, -1, 0), "camphor", 4)
	for dy = 0, 2 do
		core.set_node(at(-6, dy, -6), { name = "island_nodes:bamboo" })
	end
	local bush = at(0, 0, -9)
	core.set_node(bush, { name = "island_nodes:bush_alpinia" })
	core.add_item(at(3, 0.5, -3), "island_items:log 1")
	island_crate.place(at(0, 0, 11), {})
	core.set_node(at(10, -1, -2), { name = "island_farm:field" })
	core.set_node(at(-10, 0, 0), { name = "island_nodes:bamboo_wall" })
	for dz = -1, 1 do
		core.set_node(at(5 + dz, -1, -12), { name = "island_nodes:water_source" })
	end
	core.set_node(at(-5, -1, 10), { name = "island_nodes:well" })
	core.set_node(at(13, -1, 13), { name = "island_nodes:sea_water_source" })
	local fire = at(-3, 0, 4)
	core.set_node(fire, { name = "island_nodes:campfire" })
	local st = T.actor(g, {}, { name = "丙某" })
	local mate = T.actor(at(-8, 0, -2), {}, { name = "丁某" })
	local stranger = T.actor(at(-8, 0, 6), {})
	st.known[mate.id] = "丁某"
	local pig = T.animal("pig", at(8, 0.5, -6))
	T.sleep(1)

	-- 下 walk 之後只看世界安排他往哪裡走（不等走完）：目的地在那樣東西旁邊、或比出發時近得多；
	-- 已經在旁邊的照實講。看完停下來、放回原地，每一行都從同一個地方出發
	local function goes_to(target, p, tag)
		local p0 = st.obj:get_pos()
		island_actors.apply_intent(st, { action = "walk", target = target })
		local a, wake = st.act, st.wake
		local ok
		if a.kind == "walk" then
			local d0 = math.sqrt((p.x - p0.x) ^ 2 + (p.z - p0.z) ^ 2)
			local d1 = math.sqrt((p.x - a.target.x) ^ 2 + (p.z - a.target.z) ^ 2)
			ok = d1 < 3 or d1 < d0 - 3
		else
			ok = wake and (wake:find("已經在", 1, true) or wake:find("就在", 1, true) or wake:find("腳邊", 1, true)) ~= nil
		end
		st.act, st.queue, st.wake, st.instant_key = { kind = "idle" }, nil, nil, nil -- 不累積「碰壁重試」
		st.obj:set_pos(p0)
		T.check(ok, tag .. "：對象「" .. target .. "」沒有往那裡走（" .. tostring(a.kind) .. "，剛剛：" .. tostring(wake) .. "；要去 " .. core.pos_to_string(vector.round(p))
			.. "，實際往 " .. (a.target and core.pos_to_string(vector.round(a.target)) or "（沒有目的地）") .. "）")
	end
	-- 快照每一欄的每一行都有登記它講的地方；登記的叫法就是那一行裡的字；叫法和整行原文都走得過去
	local function every_line(col, list, tag)
		local lines = island_actors.snapshot(st)[col] or {}
		local regs = list()
		for i, line in ipairs(lines) do
			local e = regs[i]
			T.check(e and e.line == line, tag .. col .. "欄第 " .. i .. " 行有登記：" .. line)
			T.check(e.place ~= nil, tag .. "這一行講的地方沒登記（快照加新東西要接上走路）：" .. line)
			if e.place then
				T.check(line:find(e.place.names[1], 1, true), tag .. "叫法「" .. e.place.names[1] .. "」是這一行裡的字：" .. line)
				-- 只寫叫法：同一欄有好幾個同樣叫法的（天然長的兩叢月桃），走向最近的那一個；整行照抄才是指定那一個
				local here = st.obj:get_pos()
				local nearest = e.place.pos
				for _, o in ipairs(regs) do
					if o.place and o.place.names[1] == e.place.names[1]
						and vector.distance(here, o.place.pos) < vector.distance(here, nearest) then
						nearest = o.place.pos
					end
				end
				goes_to(e.place.names[1], nearest, tag .. line)
				goes_to(line, e.place.pos, tag .. line)
			end
		end
		return lines
	end

	local seen = txt(every_line("看到", function() return st.sight_at end, "在場景中間："))
	-- 「遠處」欄（山、海、樹林；視覺函式加的）每一行也要登記、也走得過去
	every_line("遠處", function() return st.far_at end, "在場景中間：")
	for _, want in ipairs({ "一棵", "一叢竹子", "一叢月桃", "豬", "地上有原木", "一個貨箱", "整好的空田",
		"竹牆", "有流水", "一口井", "是大海", "有一堆火", "丁某", "一個陌生人" }) do
		T.check(seen:find(want, 1, true), "場景裡的東西看得到（" .. want .. "）：" .. seen)
	end

	-- 走到 45 m 外：看不到的東西換到「方位」欄（貨箱、流水、井、認得的人、豬、火）
	st.crate = at(0, 0, 11)
	core.remove_node(fire)
	island_animals.remove(pig)
	T.remove(mate)
	local far = T.flat(-155, 230, 8)
	st.obj:set_pos(far)
	T.sleep(1)
	local where = txt(every_line("方位", function() return st.recall_at end, "走遠了："))
	for _, want in ipairs({ "我們的貨箱在", "看過流水的地方在", "看過井的地方在", "最後看到丁某", "最後看到豬", "最後看到火" }) do
		T.check(where:find(want, 1, true), "方位欄記得（" .. want .. "）：" .. where)
	end
	every_line("看到", function() return st.sight_at end, "走遠了：")
	every_line("遠處", function() return st.far_at end, "走遠了：")
	island_weather.force = nil
	T.remove(stranger)
	T.remove(st)
end)

-- 上一案曾經偶發「場景裡的東西看得到（豬）」失敗（2027-01-02，限 0.2 顆 CPU 跑 5 次 1 次）：豬是直接放出來的，
-- 放出來之後案例只等一秒真實時間，測試的倍速下就是 360 模擬秒以上，機器一忙一步還更長，豬的前一兩次閒晃決定
-- （第一次擲在放出來後 0–360 模擬秒，之後每隔 360–1008）都落在裡面，往北走開二十公尺、走出平台掉到坡下，人就看不到了。
-- 這裡把「那一步裡已經往北走了兩段」排成必然：直接放出來的就看不到了；經 T.animal 放的，之後過多久都站在原地
local WANDER_TWO_LATEST_S = 360 + 1008 -- island_animals 的 WANDER_EVERY_S：放出來後第一次、第二次閒晃決定最晚在這時候（模擬秒）
case("測試的前提：直接放出來的豬在那一步裡自己往北走兩段、走出平台就看不到；經 T.animal 放的過多久都站在原地、看得到", function()
	core.set_timeofday(0.5)
	T.fine_weather()
	local g = T.flat(-200, 230, 16)
	clear_animals(g)
	local st = T.actor(g, {}, { name = "丙某" })
	local at = vector.offset(g, 8, 0.5, -6) -- 跟上一案同一個地方；北邊十公尺就是平台邊，外面的地低三公尺
	local function sees_pig()
		return txt(island_actors.snapshot(st)["看到"]):find("豬", 1, true) ~= nil
	end
	-- 舊的做法：直接放出來。牠在那一步裡決定了往北走、接連兩段（一段最長 14 模擬秒）
	local old = island_animals.spawn_at("pig", at, 1) -- 不經 T.animal：要重現的就是直接放出來的樣子
	old._timer, old._dir, old._bout = 1e9, { x = 0, y = 0, z = -1 }, 28
	T.sleep(1)
	local op = old.object:get_pos()
	T.check(op and op.z < g.z - 16, "直接放出來：走出了平台北邊（現在 " .. (op and core.pos_to_string(vector.round(vector.subtract(op, g))) or "不見了") .. "）")
	T.check(not sees_pig(), "直接放出來：走出平台之後快照裡就沒有豬了")
	island_animals.remove(old)
	-- 新的做法：經 T.animal。等的比兩次閒晃決定最晚的時候還久，牠一步都沒自己走
	local pig = T.animal("pig", at)
	local p0 = pig.object:get_pos()
	T.pass(WANDER_TWO_LATEST_S + 600)
	local p1 = pig.object:get_pos()
	T.check(p1 and math.sqrt((p1.x - p0.x) ^ 2 + (p1.z - p0.z) ^ 2) < 0.5,
		"經 T.animal 放的：站在原地（" .. (p1 and core.pos_to_string(vector.round(vector.subtract(p1, g))) or "不見了") .. "）")
	T.check(sees_pig(), "經 T.animal 放的：快照裡看得到豬")
	island_animals.remove(pig)
	island_weather.force = nil
	T.remove(st)
end)
