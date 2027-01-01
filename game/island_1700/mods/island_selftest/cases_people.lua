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
	T.eq(wake, "身上沒有水囊", "沒有東西可給：照實講沒有哪樣")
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
	island_animals.remove(pig)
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
