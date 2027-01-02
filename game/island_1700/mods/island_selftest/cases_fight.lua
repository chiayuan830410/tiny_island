-- 打與受傷（SPEC §4.3 攻擊、§4.1 受傷與失血、§4.2 旁人看得出來的樣子；D43）。
-- 傷害怎麼算、失血的時間線是純計算（cases_pure.lua）；這裡測的是在世界裡：寫編號（D70）、追打、被打的人、
-- 旁邊的人、倒下與醒來、死因與遺體、磨損、存檔。打誰寫他在「看到」欄的編號；用什麼寫身上那一行的編號（沒寫＝徒手）。
local T = island_selftest.T
local case = island_selftest.case

local KNIFE, AXE = "island_items:knife", "island_items:axe"

local function txt(list)
	return table.concat(list or {}, "｜")
end

local function clear_animals(g)
	for _, o in ipairs(core.get_objects_inside_radius(g, 120)) do
		local le = o:get_luaentity()
		if le and le._sp then
			island_animals.remove(le)
		end
	end
end

-- 兩個互相認識的人，隔 gap 公尺站在一塊大平地上（正午、晴天、附近沒有野生動物：
-- 指名打人要認得出對方，認不認得出跟著光線、雨變）
local function pair(cx, cz, gap, a_held, b_held)
	core.set_timeofday(0.5)
	T.fine_weather()
	local g = T.flat(cx, cz, 30)
	clear_animals(g)
	local a = T.actor(vector.offset(g, -gap / 2, 0, 0), a_held or {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, gap / 2, 0, 0), b_held or {}, { name = "乙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	T.sleep(1)
	return g, a, b
end

local function idle(st)
	return function()
		return st.dead or st.act.kind == "idle"
	end
end

local function wounds(st)
	return st.body.wounds or {}
end

-- 「看到」欄的那一個、「身上」欄的那幾樣（T.act／T.start 換成編號）
local function eye(name)
	return { name, col = "看到" }
end
local function mine(...)
	local out = {}
	for i, name in ipairs({ ... }) do
		out[i] = { name, col = "身上" }
	end
	return out
end
local B = eye("乙某")

-- 擺一個構件（place）：target＝身上那一行、at＝那一格。回報帶它在哪、幾號（「把火藥包安好了，在 (x, y, z)，是 [n]」）
local function put(st, item, pos)
	return T.act(st, { action = "place", target = T.item(st, item), at = T.at(pos) }, 40)
end
local function put_ok(w, zh, pos)
	local want = ("把" .. zh .. "安好了，在 " .. T.at(pos) .. "，是 "):gsub("%p", "%%%0")
	return tostring(w):find("^" .. want .. "%[%d+%]$") ~= nil
end
-- 人站的那一格的北邊一格（第三個數越大越南）
local function north_of(st)
	return vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
end
-- 點引信（start_fire）：target＝擺著的那一個、with＝身上那一行火繩
local function fuse(st, pos, cord)
	return { action = "start_fire", target = T.cell(st, pos), with = T.item(st, cord) }
end

case("打人：寫他的編號就追上去打；被打的人知道是誰、用什麼、打中哪裡，手上的事停下來；寫了打到倒下就打到倒下，過一陣子醒來", function()
	local g, a, b = pair(230, -120, 8)
	-- 用最慢的檔：要看得到「挨了第一下」的那一刻
	T.speed("1/20")
	island_actors.apply_intent(b, { action = "rest" })
	T.start(a, { action = "attack", target = B, times = "打到倒下" })
	T.eq(a.act.kind, "hunt", "追上去了")
	T.wait(function() return #wounds(b) > 0 end, 60, "打中第一下")
	T.eq(b.act.kind, "idle", "被打的人手上的事停了")
	local part = island_body.PART_ZH[wounds(b)[1].part]
	T.eq(b.wake, "被甲某徒手打中" .. part, "剛剛：誰、用什麼、打中哪裡")
	T.check(txt(b.memory):find("被甲某徒手打中" .. part, 1, true), "也記住了：" .. txt(b.memory))
	T.eq(wounds(b)[1].kind, "blunt", "徒手是鈍傷")
	local snap = island_actors.snapshot(b)
	T.check(txt(snap["看到"]):find("甲某（", 1, true) and txt(snap["看到"]):find("正在追打我", 1, true),
		"被打的人看得到對方正在打他：" .. txt(snap["看到"]))
	T.check(txt(snap["身體"]):find("痛（", 1, true), "身體感覺有痛：" .. txt(snap["身體"]))
	T.check(not txt(snap["看到"]):find("乙某", 1, true), "快照不含自己")
	T.speed()
	T.wait(idle(a), 120, "打到對方倒下")
	T.check(a.wake:find("^徒手打了乙某 %d+ 下，打中.+，他倒在地上不動了$"), "打的人的回報：" .. tostring(a.wake))
	T.eq(b.act.kind, "down", "被打的人倒在地上")
	T.check(not b.dead, "還沒死")
	-- 倒下的人什麼都做不了
	island_actors.apply_intent(b, { action = "walk", target = "東邊" })
	T.eq(b.act.kind, "down", "倒著的人下不了動作")
	snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("乙某（", 1, true) and txt(snap["看到"]):find("倒在地上不動，看起來受了傷", 1, true),
		"旁人看得出他倒地、受傷：" .. txt(snap["看到"]))
	-- 十分鐘後醒來（傷還在，走得慢）
	T.wait(function() return b.act.kind == "idle" end, 120, "醒過來")
	T.eq(b.wake, "醒過來了，人倒在地上", "醒來的剛剛")
	T.check(island_body.stamina_factor(b.body) < 0.7, "傷得重，做事走路都慢")
	T.remove(a)
	T.remove(b)
end)

case("打：寫得不對照實回報、不動手（R1／R2／R3／R6）；寫了雞的編號只打那隻雞；打死了再寫牠的號不會改打人；看不到的人不走過去找；陌生人也寫編號", function()
	local g, a, b = pair(230, -200, 4)
	local hen = T.animal("chicken", vector.offset(g, 0, 0.5, 8))
	T.check(hen, "雞放得上去")
	T.still(hen)
	T.sleep(1)
	local p0 = island_actors.pos_of(a)
	T.eq(T.act(a, { action = "attack", target = "" }, 30), "沒寫要打誰、打什麼，沒動手", "R1 沒寫對象")
	T.eq(T.intent(a, { action = "attack", target = "", with = "徒手" }, 30), "沒寫要打誰、打什麼，沒動手", "R1 只寫用什麼")
	T.eq(T.intent(a, { action = "attack", target = "乙某" }, 30), "對象寫的是「乙某」，沒有編號，沒動手", "R2 寫名字")
	T.eq(T.act(a, { action = "attack", target = "[999999]" }, 30), "這一次的輸入裡沒有 [999999]，沒動手", "R3 號不在輸入裡")
	local said = T.act(a, { action = "attack", target = { "自己", col = "自己" } }, 30)
	T.check(said:find("可是他不是打得到的人或動物，沒動手$"), "R6 打自己：" .. said)
	T.eq(#wounds(b), 0, "旁邊的人沒事")
	T.check(hen.object:get_pos(), "旁邊的雞沒事")
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "寫得不對：人沒動")
	-- 寫雞的編號：人比雞近，打的還是雞。
	-- 「打到倒下」打到牠倒了就停：倒了可能還沒死（「牠倒在地上不動了」），死了才是「屍體留在原地」（SPEC §4.3 攻擊）；
	-- 哪一下死由受傷模型算，這裡接著打到死
	local hen_no = T.no(a, "雞", "看到")
	for _ = 1, 20 do
		said = T.act(a, { action = "attack", target = hen_no, times = "打到倒下" }, 90)
		if not said:find("^徒手打了雞 %d+ 下，打中.+，牠倒在地上不動了$") then
			break
		end
		T.check(hen.object:get_pos(), "倒著的雞還在原地，沒有變成屍體")
	end
	T.check(said:find("^徒手打了雞 %d+ 下，打中.+，牠倒下了，屍體留在原地$"), "打死了雞：" .. tostring(said))
	T.eq(#wounds(b), 0, "寫雞的號不會打到人")
	T.check(not hen.object:get_pos(), "雞倒了")
	said = T.act(a, { action = "attack", target = hen_no }, 30)
	T.check(said:find("沒動手$"), "雞沒了：照實回報：" .. said)
	T.eq(#wounds(b), 0, "沒有動物了，也不會改打人")
	-- 認識、看過、後來走遠了：寫他的號不會走到最後看到的地方
	local c = T.actor(vector.offset(g, 0, 0, -6), {}, { name = "丙某" })
	a.known[c.id] = c.name
	local c_no = T.no(a, "丙某", "看到")
	c.obj:set_pos(T.ground(g.x + 150, g.z))
	c.last_pos = c.obj:get_pos()
	T.sleep(1)
	p0 = island_actors.pos_of(a)
	said = T.act(a, { action = "attack", target = c_no }, 30)
	T.check(said:find("沒動手$") and (said:find("不在看得到的地方", 1, true) or said:find("輸入裡沒有", 1, true)
		or said:find("看不到", 1, true)), "走遠了：照實回報：" .. said)
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "沒有走過去找")
	T.remove(c)
	-- 陌生人：不認識的人也寫他那一行的編號；被打的人不知道對方叫什麼
	a.known[b.id], b.known[a.id] = nil, nil
	T.speed("1/20")
	T.start(a, { action = "attack", target = eye("陌生人"), times = "打到倒下" })
	T.wait(function() return #wounds(b) > 0 end, 60, "打中陌生人")
	T.check(b.wake:find("^被一個陌生人徒手打中"), "被陌生人打：" .. tostring(b.wake))
	T.speed()
	T.wait(idle(a), 120, "打完")
	T.check(a.wake:find("^徒手打了那個陌生人 %d+ 下，"), "打陌生人的回報：" .. tostring(a.wake))
	T.remove(a)
	T.remove(b)
end)

case("用什麼打：with 寫身上那一行的編號；寫了字沒編號、寫了地上的都照實講、不改成徒手；刀是砍或刺、會流血、刀會磨損；軟的東西跟徒手一樣、不磨損", function()
	local g, a, b = pair(300, -120, 3, { { name = KNIFE, count = 1 }, { name = "island_items:cloth", count = 1 } })
	T.eq(T.intent(a, { action = "attack", target = T.no(a, "乙某", "看到"), with = "斧頭" }, 30), "with寫的是「斧頭」，沒有編號，沒動手", "R2 with 寫名字")
	core.add_item(vector.offset(g, 0, 0.3, 4), AXE)
	T.sleep(1)
	local said = T.act(a, { action = "attack", target = B, with = { eye("斧頭") } }, 30)
	T.check(said:find("斧頭", 1, true) and said:find("不在身上，沒動手$"), "R7 寫了地上的斧頭：講它在哪：" .. tostring(said))
	T.eq(#wounds(b), 0, "都沒動手")
	-- 布：軟的，打中的是手
	T.speed("1/20")
	T.start(a, { action = "attack", target = B, with = mine("布") })
	T.wait(function() return #wounds(b) > 0 end, 60, "用布打中")
	T.eq(wounds(b)[1].kind, "blunt", "布打出來的是鈍傷")
	T.check(b.wake:find("^被甲某用布打中"), "被打的人知道是用布：" .. tostring(b.wake))
	local bare = island_body.strike_of(nil)
	local mult = { head = 2, torso = 1, arm = 0.5, leg = 0.5, foot = 0.5 }
	T.check(math.abs(wounds(b)[1].dmg0 - bare * mult[wounds(b)[1].part]) < 1e-6, "力道跟徒手一樣")
	a.act = { kind = "idle" }
	b.body.wounds, b.body.out_until = {}, nil
	-- 刀
	T.start(a, { action = "attack", target = B, with = mine("刀"), times = "打到倒下" })
	T.wait(function() return #wounds(b) > 0 end, 60, "用刀打中")
	local w = wounds(b)[1]
	T.check(w.kind == "cut" or w.kind == "stab", "刀是砍或刺：" .. w.kind)
	T.check(w.bleed and w.bleed > 0, "在流血")
	T.eq(w.with, "刀", "傷口上記著是刀")
	local verb = island_body.WOUND_VERB[w.kind]
	T.check(b.wake:find("被甲某用刀" .. verb .. "中", 1, true), "被打的人知道是刀：" .. tostring(b.wake))
	T.check(txt(island_actors.snapshot(b)["身體"]):find("流血", 1, true) or w.major, "身體感覺有流血")
	T.speed()
	T.wait(idle(a), 120, "打完")
	local hits = tonumber(a.wake:match("^用刀打了乙某 (%d+) 下"))
	T.check(hits, "回報講了用刀、幾下：" .. tostring(a.wake))
	local used = 0
	for _, it in ipairs(a.held) do
		if it.name == KNIFE then
			used = it.used or 0
		end
	end
	T.check(math.abs(used - hits * island_items.WEAR[KNIFE].hit_min) < 1e-6, "刀每揮中一下磨一次：" .. used)
	T.remove(a)
	T.remove(b)
end)

case("旁邊的人：看得到的知道誰用什麼打誰、看得出誰受傷流血倒地；看不到但聽得到的聽到打鬥聲；睡著的人被打醒", function()
	local g, a, b = pair(300, -200, 3, { { name = KNIFE, count = 1 } })
	local c = T.actor(vector.offset(g, 0, 0, 8), {}, { name = "丙某" })
	c.known[a.id], c.known[b.id] = a.name, b.name
	-- 丁在一道高土牆後面：看不到，十五公尺內聽得到
	for x = -4, 4 do
		for y = 0, 3 do
			core.set_node(vector.offset(g, x, y, -6), { name = "island_nodes:dirt" })
		end
	end
	local d = T.actor(vector.offset(g, 0, 0, -9), {}, { name = "丁某" })
	T.sleep(1)
	-- 乙睡著了
	b.body.fatigue = 1
	b.act = { kind = "sleep" }
	island_actors.pose(b, true)
	T.speed("1/20")
	T.start(a, { action = "attack", target = B, with = mine("刀"), times = "打到倒下" })
	T.wait(function() return #wounds(b) > 0 end, 60, "打中睡著的人")
	T.eq(b.act.kind, "idle", "被打醒了")
	T.check(b.wake:find("^睡到一半被打醒了，") and b.wake:find("很痛", 1, true), "醒來的剛剛：" .. tostring(b.wake))
	T.check(txt(b.memory):find("睡著的時候被人打了", 1, true), "記得睡著時被打：" .. txt(b.memory))
	T.check(not b.wake:find("甲某", 1, true), "睡著時挨的那一下不知道是誰打的")
	T.check(txt(c.memory):find("看到甲某用刀打乙某", 1, true), "看得到的人記住了：" .. txt(c.memory))
	local snap = island_actors.snapshot(c)
	T.check(txt(snap["看到"]):find("正在追打乙某，手上拿著刀", 1, true) or a.act.kind ~= "hunt",
		"看得出誰在打誰、拿著什麼：" .. txt(snap["看到"]))
	T.check(txt(d.heard):find("傳來打鬥的聲音", 1, true), "牆後面的人聽到了：" .. txt(d.heard))
	T.check(not txt(d.memory):find("看到", 1, true), "牆後面的人沒看到")
	T.speed()
	T.wait(idle(a), 120, "打完")
	local n = 0
	for _ in txt(d.heard):gmatch("打鬥") do
		n = n + 1
	end
	T.eq(n, 1, "一場只聽到一次")
	snap = island_actors.snapshot(c)
	T.check(txt(snap["看到"]):find("受了傷", 1, true), "看得出乙受了傷：" .. txt(snap["看到"]))
	for x = -4, 4 do
		for y = 0, 3 do
			core.remove_node(vector.offset(g, x, y, -6))
		end
	end
	T.remove(a)
	T.remove(b)
	T.remove(c)
	T.remove(d)
end)

case("打死人：死因記被誰用什麼打死；留下遺體與遺物，遺體看得出是利器傷；對倒地的人一次只補一下", function()
	local g, a, b = pair(230, 60, 3, { { name = AXE, count = 1 } }, { { name = "island_items:rice", count = 2 } })
	local said
	for round = 1, 40 do
		said = T.act(a, { action = "attack", target = B, with = mine("斧頭"), times = "打到倒下" }, 120)
		if b.dead then
			break
		end
		T.check(said:find("他倒在地上不動了", 1, true), "還沒死就是倒著：" .. tostring(said))
		T.check(round == 1 or said:find("^用斧頭打了乙某 1 下，"), "對倒地的人一次一下：" .. tostring(said))
	end
	T.check(b.dead, "打死了")
	T.eq(b.dead, ("被甲某#%d用斧頭打死"):format(a.id), "死因")
	T.check(said:find("他倒下，死了", 1, true), "打的人的回報：" .. tostring(said))
	T.sleep(1)
	local snap = island_actors.snapshot(a)
	local seen = txt(snap["看到"])
	T.check(seen:find("乙某的遺體（", 1, true) and seen:find("身上有利器砍的傷口", 1, true), "遺體看得出外傷：" .. seen)
	T.check(seen:find("地上有米", 1, true), "遺物在地上：" .. seen)
	said = T.act(a, { action = "attack", target = eye("乙某的遺體") }, 30)
	T.check(said:find("可是它不是打得到的人或動物，沒動手$"), "遺體不是打得到的人：" .. said)
	T.remove(a)
end)

case("失血而死：傷到大血管的人先頭暈、昏倒、再死；死因記是誰用什麼打傷的", function()
	local g, a, b = pair(230, 140, 3)
	local w = island_body.hit(b.body, island_items.strike_props(KNIFE), 0.3, 0.9, 0, { id = a.id, name = a.name, with = "刀" })
	T.check(w.major, "傷到大血管")
	T.check(txt(island_actors.snapshot(b)["身體"]):find("血一直湧出來，止不住", 1, true), "感覺得到血止不住")
	T.wait(function() return b.act.kind == "down" or b.dead end, 120, "失血到昏倒")
	T.check(b.dead or island_body.blood_frac(b.body) >= island_body.INJURY.faint_frac, "昏倒時失血四成以上")
	T.wait(function() return b.dead end, 120, "失血而死")
	T.eq(b.dead, ("被甲某#%d用刀打傷，失血而死"):format(a.id), "死因")
	T.sleep(1)
	local seen = txt(island_actors.snapshot(a)["看到"])
	T.check(seen:find("流了很多血", 1, true), "遺體看得出流了很多血：" .. seen)
	T.remove(a)
end)

case("傷跟著存檔走：人讀檔回來傷還在；受傷的動物的紀錄帶著傷，失血過多會死", function()
	local g, a, b = pair(300, 60, 3)
	island_body.hit(b.body, island_items.strike_props(KNIFE), 0.7, 0.9, 0.99, { id = a.id, name = a.name, with = "刀" })
	b.body.blood_lost = 1.0
	local rec = core.deserialize(core.serialize(island_actors.record(b)))
	local id = b.id
	island_actors.despawn(b)
	local back = island_actors.restore(rec)
	T.check(back and back.id == id, "讀檔放回來")
	T.eq(#wounds(back), 1, "傷還在")
	T.eq(wounds(back)[1].by_name, "甲某", "還記著是誰打的")
	T.check(math.abs(back.body.blood_lost - 1.0) < 0.05, "失血的量還在")
	T.check(txt(island_body.feelings(back.body)):find("手臂", 1, true), "感覺還在：" .. txt(island_body.feelings(back.body)))
	T.check(#island_body.injury_lines(back.body) >= 2, "觀察者看得到傷勢")
	-- 動物
	local goat = T.animal("goat", vector.offset(g, 0, 0.5, 6))
	T.check(goat, "山羊放得上去")
	local dead = island_animals.hurt(goat.object, island_items.strike_props(KNIFE), 0.3, 0.9, 0, { id = a.id, name = a.name, with = "刀" })
	T.check(not dead, "一刀沒當場死")
	local arec = island_animals.record_of(goat)
	T.check(arec.inj and #arec.inj.wounds == 1 and arec.inj.wounds[1].major, "紀錄帶著傷")
	T.wait(function() return not goat.object:get_pos() end, 120, "山羊失血而死")
	T.sleep(1)
	T.check(txt(island_actors.snapshot(a)["看到"]):find("一具山羊的屍體", 1, true), "留下了屍體：" .. txt(island_actors.snapshot(a)["看到"]))
	T.remove(a)
	T.remove(back)
end)

case("被動物抓咬傷的人：觀察者看他的傷勢（/who、檢視面板）不出錯，傷口的來源是那隻動物的叫法、不帶角色編號", function()
	core.set_timeofday(0.5)
	local g = T.flat(300, -60, 30)
	clear_animals(g)
	local bear = T.animal("bear", vector.offset(g, 2, 0.5, 0))
	T.check(bear, "黑熊放得上去")
	-- 下面直接叫牠抓一下：不因為人突然出現在 5 m 內自己撲上來（那樣抓幾下看運氣）
	bear._calm_until = math.huge
	local st = T.actor(g, {}, { name = "丙某" })
	local def = island_animals.SPECIES.bear
	island_animals.strike_person(bear, def, st, true)
	T.eq(#wounds(st), 1, "抓咬留下一個傷口")
	local lines = island_body.injury_lines(st.body)
	T.check(lines[1]:find("←" .. def.zh .. "$"), "來源是那隻動物的叫法：" .. lines[1])
	T.check(not lines[1]:find("#", 1, true), "不帶角色編號：" .. lines[1])
	local ok, _, who = pcall(core.registered_chatcommands.who.func, "x", "")
	T.check(ok and who:find("丙某", 1, true), "/who 列得出他：" .. tostring(_) .. tostring(who))
	local shown, err = pcall(island_observer_show, { get_player_name = function() return "不在線上的人" end }, st)
	T.check(shown, "檢視面板組得出來：" .. tostring(err))
	T.remove(st)
	island_animals.remove(bear)
end)

case("打幾下由他決定：沒寫＝一下就停、回報打中哪裡與對方看起來怎樣；寫幾下打幾下；看不出幾下不動手；打獵同一套", function()
	local g, a, b = pair(300, 140, 3)
	T.eq(T.act(a, { action = "attack", target = B, times = "用力" }, 30), "看不出要打幾下，沒動手", "times 看不懂")
	T.eq(#wounds(b), 0, "沒動手")
	-- 沒寫：一下
	local said = T.act(a, { action = "attack", target = B }, 60)
	T.eq(#wounds(b), 1, "只打了一下")
	local part = island_body.PART_ZH[wounds(b)[1].part]
	T.eq(said, "徒手打了乙某 1 下，打中" .. part .. "，他還站著", "回報：打中哪裡、對方看起來怎樣")
	T.eq(a.act.kind, "idle", "打完就停，等他決定")
	T.eq(b.act.kind, "idle", "被打的人手上的事停了")
	-- 寫三下：打三下（對方沒倒的話）
	b.body.wounds = {}
	said = T.act(a, { action = "attack", target = B, times = "3" }, 60)
	T.check(#wounds(b) <= 3 and #wounds(b) >= 1, "最多三下：" .. #wounds(b))
	T.check(said:find("^徒手打了乙某 " .. #wounds(b) .. " 下，打中"), "回報幾下：" .. tostring(said))
	T.check(#wounds(b) < 3 or said:find("他還站著$") or said:find("他搖搖晃晃$") or said:find("他倒在地上不動了$"),
		"打完三下講對方的樣子：" .. tostring(said))
	-- 傷得重、還站著：搖搖晃晃
	b.body.wounds, b.body.out_until = {}, nil
	b.body.blood_lost = island_body.INJURY.weak_frac * island_body.INJURY.blood_l_per_kg * b.body.weight
	T.check(island_body.staggering(b.body) and island_body.conscious(b.body), "失血三成：站著但搖搖晃晃")
	said = T.act(a, { action = "attack", target = B }, 60)
	T.check(said:find("，他搖搖晃晃$") or said:find("他倒在地上不動了$"), "看得出搖搖晃晃：" .. tostring(said))
	b.body.blood_lost = 0
	-- 兩邊互打：正在打人的人挨了一下也停下來，「剛剛」接上挨的那一下
	b.body.wounds, b.body.out_until, a.body.wounds = {}, nil, {}
	T.speed("1/20")
	-- 兩個人站在互相打得到的距離、同一刻動手：誰先揮到是世界那一步先輪到誰，規則不保證，案例也不假設。
	-- 不管誰先：先挨打的那個還沒出手就停了，所以兩個人裡只有一個人身上有傷
	-- 兩個人先各拍好快照、寫好編號，再同一刻下（不能一個拍完動手了另一個才拍）
	local b_at = { action = "attack", target = T.no(b, "甲某", "看到"), times = "3" }
	local a_at = { action = "attack", target = T.no(a, "乙某", "看到"), times = "3" }
	island_actors.apply_intent(b, b_at)
	island_actors.apply_intent(a, a_at)
	T.wait(function() return a.act.kind == "idle" and b.act.kind == "idle" end, 60, "兩邊都停手")
	local first, hurt = a, b -- first＝先揮到的；hurt＝先挨打的
	if #wounds(a) > 0 then
		first, hurt = b, a
	end
	T.check(#wounds(hurt) >= 1 and #wounds(hurt) <= 3, "先挨打的挨了對方寫的那幾下以內：" .. #wounds(hurt))
	T.eq(#wounds(first), 0, "正在打人的人挨了一下就停了，一下也沒打出去")
	T.check(hurt.wake:find("被" .. first.name .. "徒手打中", 1, true), "他的剛剛有挨的那一下：" .. tostring(hurt.wake))
	T.check(not hurt.wake:find("^徒手打了"), "他自己一下都沒打中，剛剛不講打了幾下：" .. tostring(hurt.wake))
	a.body.wounds, b.body.wounds, a.body.out_until, b.body.out_until = {}, {}, nil, nil
	T.speed()
	-- 想到一半挨打：挨打之前問的那一問作廢；挨打之後才問的不再作廢
	b.act = { kind = "busy", left = 999, thinking = true }
	T.act(a, { action = "attack", target = B }, 60)
	T.check(not b.act.thinking, "挨打之前問的：作廢")
	T.check(b.hit_fresh, "下一問會帶著「挨過打」")
	b.act = { kind = "busy", left = 999, thinking = true, knows_hit = true }
	b.hit_fresh = nil
	local before = #b.memory
	T.act(a, { action = "attack", target = B }, 60)
	T.check(b.act.thinking, "挨打之後才問的：不作廢")
	T.check(#b.memory > before or txt(b.memory):find("被甲某徒手打中", 1, true), "這一下還是記住了")
	b.act = { kind = "idle" }
	-- 打獵同一套：一下就停，雞還活著
	local hen = T.animal("buffalo", vector.offset(g, 0, 0.5, 6))
	T.sleep(1)
	T.still(hen)
	said = T.act(a, { action = "attack", target = eye("水牛") }, 90)
	T.check(said:find("^徒手打了水牛 1 下，打中.+，牠還站著$"), "打獵一下就停：" .. tostring(said))
	T.check(hen.object:get_pos(), "水牛還活著")
	island_animals.remove(hen)
	T.remove(a)
	T.remove(b)
end)

case("止血：按住自己或別人的傷口一陣子（自己也寫自己的編號）；用布包用掉一塊、看得出包著布；寫得不對、不在手邊、沒在流血、手鬆開各有各的回報", function()
	local CLOTH = "island_items:cloth"
	local g, a, b = pair(300, 220, 2, { { name = CLOTH, count = 2 }, { name = KNIFE, count = 1 } })
	local props = island_items.strike_props(KNIFE)
	local ME = { "自己", col = "自己" }
	T.eq(T.act(a, { action = "stop_bleeding" }, 30), "沒寫要替誰止血，沒做什麼", "R1 沒寫替誰（不當成自己）")
	T.eq(T.intent(a, { action = "stop_bleeding", target = "自己" }, 30), "對象寫的是「自己」，沒有編號，沒做什麼", "R2 寫字")
	T.eq(T.act(a, { action = "stop_bleeding", target = ME }, 30), "身上沒有在流血的傷口，沒做什麼", "自己沒傷")
	T.check(T.act(a, { action = "stop_bleeding", target = B }, 30):find("乙某身上沒有在流血的傷口，沒做什麼$"), "對方沒傷")
	-- 自己手臂上一刀（沒傷到大血管）：徒手按十分鐘，血止了
	island_body.hit(a.body, props, 0.7, 0.9, 0.99)
	T.start(a, { action = "stop_bleeding", target = ME })
	T.eq(a.act.kind, "busy", "按著")
	T.check(a.body.press and a.body.press.by == a.id, "傷口有人按著")
	T.check(txt(island_actors.snapshot(b)["看到"]):find("正按著自己的傷口", 1, true), "旁人看得出他按著自己的傷口")
	T.wait(idle(a), 120, "按完")
	T.eq(a.wake, "按著自己的傷口按了一陣子，血止住了", "回報")
	T.eq(island_body.bleeding(a.body), 0, "不流了")
	T.eq(T.count(a, CLOTH), 2, "徒手按不用布")
	-- 替別人：with 寫錯東西、寫了字沒編號，都不改成徒手按
	island_body.hit(b.body, props, 0.7, 0.9, 0.99)
	T.check(T.act(a, { action = "stop_bleeding", target = B, with = mine("刀") }, 30):find("刀在身上，可是它不是能拿來包傷口的東西，沒做什麼$"),
		"刀不能包：R6，不改成徒手按")
	T.eq(T.intent(a, { action = "stop_bleeding", target = T.no(a, "乙某", "看到"), with = "繩子" }, 30), "with寫的是「繩子」，沒有編號，沒做什麼", "R2 with 寫字")
	-- 不在手邊：照實回報，不走過去
	local bp = b.obj:get_pos()
	b.obj:set_pos(vector.offset(bp, 5, 0, 0))
	T.sleep(0.5)
	local p0 = island_actors.pos_of(a)
	T.check(T.act(a, { action = "stop_bleeding", target = B, with = mine("布") }, 30):find("伸手搆不到，沒做什麼$"), "R5 不在手邊")
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "沒有走過去")
	T.eq(T.count(a, CLOTH), 2, "布沒用掉")
	b.obj:set_pos(bp)
	T.sleep(0.5)
	T.check(island_body.bleeding(b.body) > 0, "還在流")
	-- 用布包：用掉一塊、看得出包著布、被包的人知道
	T.start(a, { action = "stop_bleeding", target = B, with = mine("布") })
	T.check(txt(island_actors.snapshot(b)["看到"]):find("正按著我的傷口", 1, true), "被按的人看得出來")
	T.wait(idle(a), 120, "包完")
	T.eq(a.wake, "用布把乙某的傷口包起來了，血止住了", "回報")
	T.eq(T.count(a, CLOTH), 1, "用掉一塊布")
	T.check(txt(b.memory):find("甲某用布把我的傷口包起來了，血止住了", 1, true), "被包的人記得：" .. txt(b.memory))
	T.check(txt(island_actors.snapshot(a)["看到"]):find("傷口包著布", 1, true), "看得出包著布")
	-- 身上的大血管：壓不住
	b.body.wounds = {}
	T.check(island_body.hit(b.body, props, 0.3, 0.9, 0).major, "傷到身上的大血管")
	T.eq(T.act(a, { action = "stop_bleeding", target = B, with = mine("布") }, 120),
		"用布把乙某的傷口包起來了，血還是一直湧出來，止不住", "壓不住")
	T.eq(T.count(a, CLOTH), 0, "布還是用掉了")
	-- 按到一半去做別的事：手鬆開，這次不算
	b.body.wounds, b.body.blood_lost = {}, 0
	island_body.hit(b.body, props, 0.7, 0.9, 0.99)
	T.start(a, { action = "stop_bleeding", target = B })
	T.sleep(1)
	island_actors.apply_intent(a, { action = "observe" })
	T.wait(function() return not b.body.press end, 30, "手鬆開了")
	T.check(island_body.bleeding(b.body) > 0, "沒按完，還在流")
	T.remove(a)
	T.remove(b)
end)

-- ------------------------------------------------------------------
-- 弓箭、護甲（SPEC §3.5.1「射的東西」「護甲」、§4.3 攻擊「射」）
-- ------------------------------------------------------------------
local BOW, ARROW = "island_items:bow", "island_items:arrow_iron"

-- 附近地上某一種東西共幾個
local function on_ground(g, itemname)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(g, 40)) do
		local le = o:get_luaentity()
		local stack = le and le.name == "__builtin:item" and ItemStack(le.itemstring)
		if stack and stack:get_name() == itemname then
			n = n + stack:get_count()
		end
	end
	return n
end

case("射人：with 寫弓和箭＝站在原地放箭、不追；沒寫箭（R9）、太遠都不放；射中的是刺傷，被射的人知道是誰用弓射的；旁人看得到；箭折了或落在地上", function()
	local g, a, b = pair(230, 140, 3, { { name = BOW, count = 1 } })
	local c = T.actor(vector.offset(g, 0, 0, 6), {}, { name = "丙某" })
	c.known[a.id], c.known[b.id] = a.name, b.name
	T.eq(T.act(a, { action = "attack", target = B, with = mine("竹弓") }, 30), "with 沒寫箭，沒動手", "R9 有弓沒箭")
	a.held[#a.held + 1] = { name = ARROW, count = 5 }
	T.check(T.act(a, { action = "attack", target = B, with = mine("竹弓") }, 30):find("^with 沒寫箭；身上的箭有 %[%d+%] 鐵鏃箭，沒動手$"),
		"R9 身上有箭也要寫：世界不替他挑一種箭")
	local BOW_ARROW = mine("竹弓", "鐵鏃箭")
	-- 太遠：不放、也不走過去（把射程暫時改短來測，不用鋪一大片地）
	local R = island_items.RANGED[BOW]
	local keep = R.range_m
	R.range_m = 2
	T.eq(T.act(a, { action = "attack", target = B, with = BOW_ARROW }, 30), "乙某離得太遠，射不到，沒放箭", "超過射程")
	R.range_m = keep
	T.eq(T.count(a, ARROW), 5, "沒放箭")
	T.eq(#wounds(b), 0, "沒人受傷")
	-- 三公尺外放兩箭（這麼近幾乎必中）
	local p0 = island_actors.pos_of(a)
	local t0 = island_clock.now()
	local said = T.act(a, { action = "attack", target = B, with = BOW_ARROW, times = "2" }, 90)
	T.check(said:find("^用竹弓射了乙某 2 箭，射中.+，他"), "放箭的人的回報：" .. tostring(said))
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "站在原地放，沒有追上去")
	T.check(island_clock.now() - t0 >= R.draw_s * 2 - 1, "一箭要搭、拉、瞄、放的時間")
	T.eq(T.count(a, ARROW), 3, "用掉兩支箭")
	T.check(#wounds(b) >= 1, "射中了")
	for _, w in ipairs(wounds(b)) do
		T.eq(w.kind, "stab", "箭傷是刺傷")
	end
	T.check(txt(b.memory):find("被甲某用竹弓射中", 1, true), "被射的人知道是誰、用什麼：" .. txt(b.memory))
	T.check(txt(c.memory):find("看到甲某用竹弓射乙某", 1, true), "旁人看到了：" .. txt(c.memory))
	T.check(not c.heard or not txt(c.heard):find("打鬥", 1, true), "放箭沒有打鬥的聲音")
	-- 射出去的兩支：折了的沒了，沒折的在地上，數得回來
	local broken = tonumber(said:match("折了 (%d+) 支") or 0)
	local fallen = tonumber(said:match("(%d+) 支落在他那邊的地上") or 0)
	T.eq(broken + fallen, 2, "兩支都有下落：" .. said)
	T.eq(on_ground(g, ARROW), fallen, "沒折的落在地上")
	T.eq(island_actors.entry_by_name(a, BOW).used, 2, "弓用了兩次")
	-- with 寫箭、沒寫弓＝拿箭在手上戳（追上去），不是射
	b.body.wounds = {}
	said = T.act(a, { action = "attack", target = B, with = mine("鐵鏃箭") }, 60)
	T.check(said:find("^用鐵鏃箭打了乙某 1 下，打中"), "拿箭戳：" .. tostring(said))
	T.eq(T.count(a, ARROW), 3, "戳的不耗箭")
	T.remove(a)
	T.remove(b)
	T.remove(c)
end)

case("射獵物：動物走同一個受傷模型；射死了留下屍體；看不到的人不放箭", function()
	local g, a, b = pair(300, 20, 40, { { name = BOW, count = 1 }, { name = ARROW, count = 15 } })
	clear_animals(g)
	-- 下面的前提是離得近（3 公尺）：T.animal 放出來就站住，等的這一秒裡不會自己閒晃開好幾公尺
	local ox = T.animal("buffalo", vector.offset(island_actors.pos_of(a), 0, 0.5, 3))
	T.sleep(1)
	-- 放三箭（中不中是擲出來的；水牛個頭大、離得近，三箭全落空的機會微乎其微）。三箭射不倒一頭水牛
	local BOW_ARROW = mine("竹弓", "鐵鏃箭")
	local said = T.act(a, { action = "attack", target = eye("水牛"), with = BOW_ARROW, times = "3" }, 90)
	T.check(said:find("^用竹弓射了水牛 3 箭，射中.+，牠還站著；") or said:find("^用竹弓射了水牛 3 箭，射中.+，牠搖搖晃晃；"),
		"放完三箭就停、回報：" .. tostring(said))
	T.eq(T.count(a, ARROW), 12, "用掉三支箭")
	local body = island_animals.body_of(ox)
	T.check(#body.wounds >= 1 and #body.wounds <= 3, "射中幾箭就幾個傷口：" .. #body.wounds)
	for _, w in ipairs(body.wounds) do
		T.eq(w.kind, "stab", "刺傷")
	end
	island_animals.remove(ox)
	-- 只差一點就死的水牛：再中一箭就倒，屍體留在原地
	ox = T.animal("buffalo", vector.offset(island_actors.pos_of(a), 0, 0.5, 3))
	T.sleep(1)
	body = island_animals.body_of(ox)
	body.wounds = { { part = "torso", kind = "blunt", dmg = island_body.capacity(body) - 0.05, dmg0 = 1 } }
	local at = ox.object:get_pos()
	said = T.act(a, { action = "attack", target = eye("水牛"), with = BOW_ARROW, times = "打到倒下" }, 120)
	T.check(said:find("^用竹弓射了水牛 %d 箭，射中.+，牠倒下了，屍體留在原地"), "射死了：" .. tostring(said))
	T.check(#island_carcass.near(at, 6) >= 1, "留下屍體（之後照既有的解體）")
	-- 看不到的人：不放、不走過去。看得到的時候寫下的編號，落地前中間立起一道土牆（他照的是牆立起來之前那一份快照）。
	-- 不用夜裡：四十公尺外夜裡認不認得出人跟著月相變，案例不靠那個
	local p0 = island_actors.pos_of(a)
	island_actors.apply_intent(b, { action = "rest" })
	local before = { action = "attack", target = T.no(a, "乙某", "看到"), with = T.no(a, "竹弓", "身上") .. " " .. T.no(a, "鐵鏃箭", "身上") }
	local wall = vector.round(vector.offset(p0, 3, 0, 0)) -- 乙某在甲某東邊四十公尺
	for dz = -4, 4 do
		for dy = 0, 4 do
			core.set_node(vector.offset(wall, 0, dy, dz), { name = "island_nodes:dirt" })
		end
	end
	T.sleep(1)
	said = T.intent(a, before, 30)
	T.check(said:find("^看不到 %[%d+%] 乙某了，沒動手$"), "看不到就不放：" .. said)
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "沒有走過去")
	for dz = -4, 4 do
		for dy = 0, 4 do
			core.remove_node(vector.offset(wall, 0, dy, dz))
		end
	end
	T.remove(a)
	T.remove(b)
end)

case("護甲：穿上才擋（帶著沒穿不算）；護住的部位傷得輕、擋的那一件磨損一次；沒護到的部位照舊；被動物抓咬也擋；舉盾、收盾", function()
	local I = "island_items:"
	local armor = { { name = I .. "iron_helmet", count = 1 }, { name = I .. "iron_armor", count = 1 },
		{ name = I .. "leather_trousers", count = 1 } }
	local g, a, b = pair(230, 20, 3, { { name = KNIFE, count = 1 } }, armor)
	local knife = island_body.strike_of(island_items.strike_props(KNIFE))
	local mult = { head = 2, torso = 1, arm = 0.5, leg = 0.5, foot = 0.5 }
	-- 帶在身上沒穿：不擋、旁人看不出來（SPEC §3.5.1「穿戴」）
	T.eq(island_actors.guard_of(b), nil, "沒穿的護甲不算")
	T.check(not txt(island_actors.snapshot(a)["看到"]):find("鐵盔", 1, true), "沒穿的旁人看不出來")
	T.check(txt(island_actors.snapshot(b)["身上"]):find("鐵盔〔沒戴〕", 1, true), "身上欄：沒戴：" .. txt(island_actors.snapshot(b)["身上"]))
	local function wear(action, name, timeout)
		return T.act(b, { action = action, target = { name, col = "身上" } }, timeout)
	end
	T.eq(T.act(b, { action = "put_on" }, 30), "沒寫要穿戴哪一件，沒穿上", "R1 沒寫哪一件：不替他挑")
	T.eq(T.intent(b, { action = "put_on", target = "皮帽" }, 30), "對象寫的是「皮帽」，沒有編號，沒穿上", "R2 寫名字")
	T.check(T.act(b, { action = "put_on", target = eye("甲某") }, 30):find("可是他不是穿戴在身上的東西，沒穿上$"), "R6 寫了人")
	T.eq(wear("put_on", "鐵盔", 300), "戴上了鐵盔", "戴上鐵盔")
	T.eq(wear("put_on", "鐵甲", 300), "穿上了鐵甲", "穿上鐵甲")
	T.eq(wear("put_on", "皮褲", 300), "穿上了皮褲", "穿上皮褲")
	T.check(wear("put_on", "鐵盔", 30):find("^%[%d+%] 鐵盔已經戴著了，沒穿上$"), "已經穿著")
	T.check(txt(island_actors.snapshot(b)["身上"]):find("鐵盔〔戴著〕", 1, true), "身上欄：戴著：" .. txt(island_actors.snapshot(b)["身上"]))
	T.eq(T.act(b, { action = "put_down", target = { "鐵盔", col = "身上" }, count = "1" }, 30), "鐵盔戴著，沒有脫下，沒放下",
		"穿著的不會被順手放下")
	T.check(txt(island_actors.snapshot(b)["身上"]):find("鐵盔〔戴著〕", 1, true), "鐵盔還戴著")
	local guard = island_actors.guard_of(b)
	local blocked = 0
	for _ = 1, 6 do
		b.body.wounds, b.body.out_until, b.body.blood_lost = {}, nil, 0
		T.act(a, { action = "attack", target = B, with = mine("刀") }, 60)
		local w = wounds(b)[1]
		T.check(w, "打中了")
		local gd = guard[w.part] and guard[w.part][w.kind]
		local want = knife * mult[w.part] * (1 - (gd and gd.frac or 0))
		T.check(math.abs(w.dmg0 - want) < 1e-6, ("打中%s（%s）：傷 %.3f，應為 %.3f"):format(w.part, w.kind, w.dmg0, want))
		T.eq(w.guard, nil, "傷口上不留傳話用的欄位")
		blocked = blocked + (gd and 1 or 0)
	end
	local used = 0
	for _, it in ipairs(b.held) do
		used = used + (it.used or 0)
	end
	T.eq(used, blocked, "擋了幾下，護甲就磨損幾次")
	-- 被動物抓咬：同一套
	b.body.wounds, b.body.out_until, b.body.blood_lost = {}, nil, 0
	local bite = { blood_l = 0.3 }
	island_actors.struck_by_animal(b, "山豬", bite, true)
	local w = wounds(b)[1]
	local gd = guard[w.part] and guard[w.part].cut
	local raw = island_body.cut_dmg_for_blood(bite.blood_l) * mult[w.part]
	T.check(math.abs(w.dmg0 - raw * (1 - (gd and gd.frac or 0))) < 1e-6, "抓咬也照護甲減：" .. w.part)
	-- 旁人看得出他穿戴著什麼（看得出是誰的距離內）
	local snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("戴著鐵盔、穿著鐵甲、穿著皮褲", 1, true), "看到欄講得出穿戴：" .. txt(snap["看到"]))
	T.check(not txt(island_actors.snapshot(b)["看到"]):find("戴著", 1, true), "沒穿護甲的人沒有這一段")
	-- 脫下：不擋了，東西還在身上
	T.eq(wear("take_off", "鐵甲", 300), "脫下了鐵甲", "脫下鐵甲")
	T.eq(island_actors.guard_of(b).torso, nil, "脫下的鐵甲不擋")
	T.eq(T.count(b, I .. "iron_armor"), 1, "脫下的還在身上")
	-- 木盾：舉起來才擋，醒著才擋；舉著時兩手的弓放不了；存檔讀回來還舉著
	b.held = { { name = I .. "wooden_shield", count = 1 }, { name = I .. "bow", count = 1 }, { name = I .. "arrow_bamboo", count = 3 } }
	T.eq(island_actors.guard_of(b), nil, "帶著沒舉：木盾不算")
	T.eq(wear("put_on", "木盾", 60), "舉起了木盾", "舉盾")
	T.check(island_actors.guard_of(b).torso, "舉著、醒著：木盾擋")
	T.check(txt(island_actors.snapshot(a)["看到"]):find("舉著木盾", 1, true), "旁人看得到舉著盾：" .. txt(island_actors.snapshot(a)["看到"]))
	b.act = { kind = "sleep" }
	T.eq(island_actors.guard_of(b), nil, "睡著：木盾不算")
	b.act = { kind = "idle" }
	T.eq(T.act(b, { action = "attack", target = eye("甲某"), with = mine("竹弓", "竹箭") }, 30), "舉著木盾，空不出兩手，沒放箭", "舉著盾拉不了弓")
	T.eq(T.count(b, I .. "arrow_bamboo"), 3, "箭沒少")
	local rec = core.deserialize(core.serialize(island_actors.record(b)))
	T.eq(island_items.worn_zh(rec.held, true), "舉著木盾", "存檔寫出去再讀回來，還舉著")
	T.eq(wear("take_off", "木盾", 60), "收起了木盾", "收盾")
	T.eq(island_actors.guard_of(b), nil, "收起來就不擋")
	-- 快照的「通則」查得到護甲怎麼用
	T.check(island_guide.lookup("鐵盔"):find("頭", 1, true), "通則：鐵盔護頭")
	T.remove(a)
	T.remove(b)
end)

case("鏢槍：with 寫鏢槍＝站在原地擲出去，擲一支少一支；擲中是刺傷；沒折的落在地上撿得回來；擲完了照實講", function()
	local JAV = "island_items:javelin"
	local g, a, b = pair(160, 20, 3, { { name = JAV, count = 2 } })
	local p0 = island_actors.pos_of(a)
	local said = T.act(a, { action = "attack", target = B, with = mine("鏢槍"), times = "3" }, 90)
	-- 只有兩支：擲完兩支就停，照實講沒有了
	T.check(said:find("^用鏢槍擲了乙某 2 支，擲中.+，身上沒有鏢槍了，停手了") or said:find("^用鏢槍擲了乙某 %d 支，擲中.+，他倒"),
		"擲的人的回報：" .. tostring(said))
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "站在原地擲")
	T.eq(T.count(a, JAV), 0, "擲一支少一支")
	T.check(#wounds(b) >= 1 and wounds(b)[1].kind == "stab", "擲中是刺傷")
	T.check(txt(b.memory):find("被甲某用鏢槍擲中", 1, true), "被擲的人知道是誰、用什麼：" .. txt(b.memory))
	local broken = tonumber(said:match("折了 (%d+) 支") or 0)
	T.eq(on_ground(g, JAV), 2 - broken, "沒折的落在地上")
	-- 身上沒有了：寫地上那一支的編號＝照實講它在地上、不在身上（世界不替他撿）
	island_actors.snapshot(a)
	local lying
	for no, t in pairs(a.refs_seen or {}) do
		if t.kind == "drop" and t.name == JAV then
			lying = island_refs.tag(no)
		end
	end
	if lying then
		said = T.intent(a, { action = "attack", target = T.no(a, "乙某", "看到"), with = lying }, 30)
		T.check(said:find("鏢槍", 1, true) and said:find("不在身上，沒動手$"), "寫了地上的鏢槍：" .. tostring(said))
	end
	T.remove(a)
	T.remove(b)
end)

-- ------------------------------------------------------------------
-- 火藥與鳥槍（SPEC §3.5.1「火藥與鳥槍」；D66、D67、D68）
-- ------------------------------------------------------------------
case("放槍：with 寫火繩槍＝站在原地放、不追；缺火藥、火繩沒點著都不放；射中是刺傷；彈丸不掉在地上；淋雨不能放", function()
	local GUN, POWDER, SHOT, CORD, LIT = "island_items:matchlock", "island_items:gunpowder",
		"island_items:shot_iron", "island_items:matchcord", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	-- 一公尺外放槍幾乎必中，這一案不靠運氣。乙某穿鐵甲鐵盔，打中也不先死，記得才核對得了
	local I = "island_items:"
	local g, a, b = pair(230, 200, 1, { { name = GUN, count = 1 } },
		{ { name = I .. "iron_helmet", count = 1 }, { name = I .. "iron_armor", count = 1 } })
	T.eq(T.act(b, { action = "put_on", target = T.item(b, I .. "iron_helmet") }, 300), "戴上了鐵盔", "乙某戴上鐵盔")
	T.eq(T.act(b, { action = "put_on", target = T.item(b, I .. "iron_armor") }, 300), "穿上了鐵甲", "乙某穿上鐵甲")
	-- 槍和彈丸兩個編號都要寫（D70，跟弓和箭同一條）：只寫槍＝R9，世界不從身上挑一種彈丸
	T.eq(T.act(a, { action = "attack", target = B, with = mine("火繩槍") }, 30), "with 沒寫彈丸，沒動手", "R9 有槍沒彈丸")
	a.held[#a.held + 1] = { name = SHOT, count = 3 }
	T.check(T.act(a, { action = "attack", target = B, with = mine("火繩槍") }, 30):find("^with 沒寫彈丸；身上的彈丸有 %[%d+%] 鐵丸，沒動手$"),
		"R9 身上有彈丸也要寫：世界不替他挑：" .. tostring(a.wake))
	T.eq(T.intent(a, { action = "attack", target = T.no(a, "乙某", "看到"), with = "火繩槍" }, 30),
		"with寫的是「火繩槍」，沒有編號，沒動手", "R2 with 寫名字")
	T.eq(T.count(a, SHOT), 3, "寫得不對：彈丸沒動")
	local GUN_SHOT = mine("火繩槍", "鐵丸")
	T.eq(T.act(a, { action = "attack", target = B, with = GUN_SHOT }, 30), "身上沒有火藥，沒放", "沒有火藥")
	a.held[#a.held + 1] = { name = POWDER, count = 3 }
	a.held[#a.held + 1] = { name = CORD, count = 1 }
	T.eq(T.act(a, { action = "attack", target = B, with = GUN_SHOT }, 30), "火繩沒點著，沒放", "火繩沒點著")
	a.held[#a.held] = { name = LIT, count = 1 }
	-- 淋雨、火繩還點著：attack 裝填要 20 秒，會跟熄滅那一步搶，所以直接叫放槍用的同一條檢查
	island_weather.force = { rate = 5, temp = 20, wind = 0 }
	T.eq(T.count(a, LIT), 1, "淋雨當下火繩還點著")
	T.eq(island_actors.gun_lack(a, island_items.RANGED[GUN], island_actors.pos_of(a), true),
		"淋著雨，火繩點不著，沒放", "火繩還點著時淋雨不能放")
	T.eq(T.count(a, POWDER), 3, "淋雨沒扣火藥")
	T.eq(T.count(a, SHOT), 3, "淋雨沒扣彈丸")
	-- 淋雨：先讓手上的火繩照平常的順序滅掉，再放；不跟熄滅那一步搶
	T.wait(function()
		return T.count(a, LIT) == 0 and T.count(a, CORD) == 1
	end, 10, "淋雨後手上的火繩滅了")
	T.eq(T.act(a, { action = "attack", target = B, with = GUN_SHOT }, 30), "火繩沒點著，沒放", "淋雨後火繩已滅，不能放")
	T.eq(T.count(a, POWDER), 3, "淋雨沒扣火藥")
	T.eq(T.count(a, SHOT), 3, "淋雨沒扣彈丸")
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	a.held[#a.held] = { name = LIT, count = 1 }
	local p0 = island_actors.pos_of(a)
	local said = T.act(a, { action = "attack", target = B, with = GUN_SHOT }, 90)
	T.check(said:find("^用火繩槍放了乙某 1 發，打中"), "放槍的人的回報要打中：" .. tostring(said))
	T.check(not said:find("放中", 1, true), "不寫放中：" .. tostring(said))
	T.check(vector.distance(p0, island_actors.pos_of(a)) < 0.5, "站在原地放，沒有追上去")
	T.eq(T.count(a, POWDER), 2, "用掉一份火藥")
	T.eq(T.count(a, SHOT), 2, "用掉一顆彈丸")
	T.eq(T.count(a, LIT), 1, "點著的火繩還在")
	T.eq(on_ground(g, SHOT), 0, "彈丸不掉在地上")
	T.check(#wounds(b) >= 1 and wounds(b)[1].kind == "stab", "打中是刺傷")
	-- 記得裡要有被誰用火繩槍打中；沒寫這一條這一案就失敗，不因為人死了就跳過
	T.check(not b.dead, "這一槍要留下記得，人不能先死：" .. tostring(b.dead))
	T.check(txt(b.memory):find("被甲某用火繩槍打中", 1, true), "被打的人知道是誰、用什麼：" .. txt(b.memory))
	T.eq(island_actors.entry_by_name(a, GUN).used, 1, "槍用了一次")
	island_weather.force = nil
	T.remove(a)
	T.remove(b)
end)

case("兩把槍都在身上：with 寫火繩槍的編號＝用的就是火繩槍，另一把不動", function()
	local GUN, QUARTZ, POWDER, SHOT, LIT, QZ = "island_items:matchlock", "island_items:quartz_musket",
		"island_items:gunpowder", "island_items:shot_iron", "island_items:matchcord_lit", "island_items:quartz"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g, a, b = pair(250, 200, 1, {
		{ name = GUN, count = 1 }, { name = QUARTZ, count = 1 }, { name = POWDER, count = 2 },
		{ name = SHOT, count = 2 }, { name = LIT, count = 1 }, { name = QZ, count = 1 },
	})
	local said = T.act(a, { action = "attack", target = B, with = mine("火繩槍", "鐵丸") }, 90)
	T.check(said:find("^用火繩槍放了乙某 1 發，打中"), "寫火繩槍的編號用的是火繩槍：" .. tostring(said))
	T.eq(island_actors.entry_by_name(a, GUN).used, 1, "用的是火繩槍")
	T.check(not island_actors.entry_by_name(a, QUARTZ).used, "石英鳥槍沒動")
	T.remove(a)
	T.remove(b)
	island_weather.force = nil
end)

case("石英鳥槍：乾天要石英才放得出去；一公尺外打中是刺傷", function()
	local QUARTZ, POWDER, SHOT, QZ = "island_items:quartz_musket", "island_items:gunpowder",
		"island_items:shot_iron", "island_items:quartz"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g, a, b = pair(270, 200, 1, { { name = QUARTZ, count = 1 }, { name = POWDER, count = 2 },
		{ name = SHOT, count = 2 } })
	T.eq(T.act(a, { action = "attack", target = B, with = mine("石英鳥槍", "鐵丸") }, 30), "身上沒有石英，沒放", "沒有石英")
	a.held[#a.held + 1] = { name = QZ, count = 1 }
	local said = T.act(a, { action = "attack", target = B, with = mine("石英鳥槍", "鐵丸") }, 90)
	T.check(said:find("^用石英鳥槍放了乙某 1 發，打中"), "石英鳥槍的回報：" .. tostring(said))
	T.check(#wounds(b) >= 1 and wounds(b)[1].kind == "stab", "打中是刺傷")
	T.eq(T.count(a, QZ), 1, "石英不扣")
	T.remove(a)
	T.remove(b)
	island_weather.force = nil
end)

case("點火繩：target 寫身上那一行火繩、with 寫身邊的火＝把火繩點著；沒寫取火的、寫名字都不點；target 寫火繩槍不會去點火繩", function()
	local CORD, LIT, GUN = "island_items:matchcord", "island_items:matchcord_lit", "island_items:matchlock"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(160, 220, 8)
	clear_animals(g)
	local st = T.actor(g, { { name = CORD, count = 1 }, { name = GUN, count = 1 } })
	core.set_node(vector.offset(g, 1, 0, 0), { name = "island_nodes:campfire" })
	T.sleep(1)
	local fire = vector.offset(g, 1, 0, 0)
	T.eq(T.intent(st, { action = "start_fire", target = "火繩", with = T.cell(st, fire) }, 40),
		"對象寫的是「火繩」，沒有編號，沒生火", "R2 寫名字")
	T.eq(T.act(st, { action = "start_fire", target = T.item(st, CORD) }, 40), "with 沒寫取火的東西，沒生火",
		"R9 沒寫取火的東西：身邊有火也不替他拿來引")
	T.eq(T.count(st, CORD), 1, "寫得不對：火繩還是沒點著的")
	T.eq(T.count(st, LIT), 0, "寫得不對：沒有點著的火繩")
	T.eq(T.act(st, { action = "start_fire", target = T.item(st, CORD), with = T.cell(st, fire) }, 120), "把火繩點著了", "點火繩")
	T.eq(T.count(st, LIT), 1, "火繩點著了")
	T.eq(T.count(st, CORD), 0, "沒點著的火繩換成點著的")
	-- 火繩槍不是點火繩的對象
	st.held = { { name = CORD, count = 1 }, { name = GUN, count = 1 } }
	local said = T.act(st, { action = "start_fire", target = T.item(st, GUN), with = T.cell(st, fire) }, 40)
	T.check(said:find("可是它不是.+，沒生火$"), "R6 火繩槍不是生火的對象：" .. tostring(said))
	T.check(said ~= "把火繩點著了", "寫火繩槍不會點火繩：" .. tostring(said))
	T.eq(T.count(st, CORD), 1, "火繩還是沒點著的")
	T.eq(T.count(st, LIT), 0, "沒有點著的火繩")
	core.remove_node(vector.offset(g, 1, 0, 0))
	island_weather.force = nil
	T.remove(st)
end)

case("淋雨：拿在手上、掉在地上的點著的火繩都會滅", function()
	local CORD, LIT = "island_items:matchcord", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(180, 220, 8)
	clear_animals(g)
	local st = T.actor(g, { { name = LIT, count = 1 } })
	island_weather.force = { rate = 5, temp = 20, wind = 0 }
	T.wait(function()
		return T.count(st, LIT) == 0 and T.count(st, CORD) == 1
	end, 10, "手上的點著的火繩淋雨滅了")
	island_items.drop(vector.offset(g, 1, 0.5, 0), LIT, 1)
	T.wait(function()
		return on_ground(g, LIT) == 0 and on_ground(g, CORD) >= 1
	end, 10, "掉在地上的點著的火繩淋雨滅了")
	island_weather.force = nil
	T.remove(st)
end)

case("槍響：看得到放槍的人＝知道是誰；看不到的人在聽得到的距離內只聽到方向", function()
	local GUN, POWDER, SHOT, LIT = "island_items:matchlock", "island_items:gunpowder",
		"island_items:shot_iron", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	core.set_timeofday(0.5)
	local g = T.flat(200, 240, 50)
	clear_animals(g)
	local a = T.actor(g, { { name = GUN, count = 1 }, { name = POWDER, count = 2 },
		{ name = SHOT, count = 2 }, { name = LIT, count = 1 } }, { name = "甲某" })
	local b = T.actor(vector.offset(g, 1, 0, 0), {}, { name = "乙某" })
	local seer = T.actor(vector.offset(g, 0, 0, 6), {}, { name = "丙某" })
	-- 隔牆：聽得到、看不到
	local wall_z = 20
	for dx = -2, 2 do
		core.set_node(vector.offset(g, dx, 0, wall_z), { name = "island_nodes:plank_wall" })
		core.set_node(vector.offset(g, dx, 1, wall_z), { name = "island_nodes:plank_wall" })
	end
	local hearer = T.actor(vector.offset(g, 0, 0, 40), {}, { name = "丁某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	seer.known[a.id], seer.known[b.id] = a.name, b.name
	hearer.known[a.id] = a.name
	T.sleep(1)
	T.check(island_actors.sees_person(seer, island_actors.pos_of(seer), a, island_actors.pos_of(a),
		island_actors.sight_cond()), "丙某看得到甲某")
	T.check(not island_actors.sees_person(hearer, island_actors.pos_of(hearer), a, island_actors.pos_of(a),
		island_actors.sight_cond()), "丁某隔牆看不到甲某")
	local said = T.act(a, { action = "attack", target = B, with = mine("火繩槍", "鐵丸") }, 90)
	T.check(said:find("^用火繩槍放了乙某 1 發，打中"), "放槍：" .. tostring(said))
	T.check(txt(seer.memory):find("看到甲某用火繩槍放乙某", 1, true),
		"看得到的人知道是誰：" .. txt(seer.memory))
	T.check(hearer.heard and txt(hearer.heard):find("一聲槍響", 1, true), "看不到的人聽到槍響：" .. txt(hearer.heard))
	T.check(not txt(hearer.memory):find("甲某", 1, true), "聽的人不知道是誰：" .. txt(hearer.memory))
	T.check(vector.distance(island_actors.pos_of(hearer), island_actors.pos_of(a)) < 200, "聽的人在 200 m 內")
	T.remove(a)
	T.remove(b)
	T.remove(seer)
	T.remove(hearer)
	island_weather.force = nil
end)

case("火藥桶：點引信炸了是鈍傷；穿著的護甲照常擋", function()
	local BARREL, LIT = "island_nodes:powder_barrel", "island_items:matchcord_lit"
	local I = "island_items:"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(180, 240, 8)
	clear_animals(g)
	-- 五處都穿上，炸到哪裡都不靠運氣
	local st = T.actor(g, { { name = BARREL, count = 1 }, { name = LIT, count = 1 },
		{ name = I .. "iron_helmet", count = 1 }, { name = I .. "iron_armor", count = 1 },
		{ name = I .. "leather_bracers", count = 1 }, { name = I .. "leather_trousers", count = 1 },
		{ name = I .. "leather_boots", count = 1 } })
	local function wear(id)
		return T.act(st, { action = "put_on", target = T.item(st, I .. id) }, 300)
	end
	T.eq(wear("iron_helmet"), "戴上了鐵盔", "戴上鐵盔")
	T.eq(wear("iron_armor"), "穿上了鐵甲", "穿上鐵甲")
	T.eq(wear("leather_bracers"), "戴上了護臂", "戴上護臂")
	T.eq(wear("leather_trousers"), "穿上了皮褲", "穿上皮褲")
	T.eq(wear("leather_boots"), "穿上了皮靴", "穿上皮靴")
	local ppos = north_of(st)
	T.check(put_ok(put(st, BARREL, ppos), "火藥桶", ppos), "火藥桶擺在北邊：" .. tostring(st.wake))
	T.eq(T.act(st, fuse(st, ppos, LIT), 120), "火藥桶炸了", "點火藥桶")
	T.eq(core.get_node(ppos).name, "air", "炸了就沒了")
	T.check(#wounds(st) >= 1 and wounds(st)[1].kind == "blunt", "炸到是鈍傷")
	local worn = 0
	for _, it in ipairs(st.held) do
		if island_items.WEARABLE[it.name] and (it.used or 0) > 0 then
			worn = worn + 1
		end
	end
	T.check(worn >= 1, "護住的那一件磨損了")
	island_weather.force = nil
	T.remove(st)
end)

case("火藥包炸到動物：走同一個受傷模型", function()
	local PACK, LIT = "island_nodes:powder_pack", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(200, 260, 8)
	clear_animals(g)
	local st = T.actor(g, { { name = PACK, count = 1 }, { name = LIT, count = 1 } })
	local ppos = north_of(st)
	T.check(put_ok(put(st, PACK, ppos), "火藥包", ppos), "擺火藥包：" .. tostring(st.wake))
	-- 先點引信：水牛早放的話，三百模擬秒會走出七格；炸的規則不改
	T.start(st, fuse(st, ppos, LIT))
	T.check(st.act.kind ~= "idle", "開始點火藥包：" .. tostring(st.wake))
	-- 引信一開始就放：三百模擬秒裡水牛會走開。凍住不讓牠走，炸的規則不改
	local ox = T.animal("buffalo", vector.offset(ppos, 0, 0.5, 0))
	T.check(ox, "水牛放得上去")
	T.wait(function()
		local p = ox.object and ox.object:get_pos()
		local me = island_actors.pos_of(st)
		return p and me and math.floor(p.y + 0.51) == math.floor(me.y + 0.51)
	end, 5, "水牛站穩")
	local hold = ox.object:get_pos()
	local me = island_actors.pos_of(st)
	T.eq(math.floor(hold.y + 0.51), math.floor(me.y + 0.51),
		("人和動物腳下同一層（人 y=%s 動物 y=%s）"):format(tostring(me.y), tostring(hold.y)))
	T.wait(function()
		-- 每一步再按一次：遊蕩計時到了仍不讓牠走出七格
		if ox.object and ox.object:get_pos() then
			ox._dir, ox._bout, ox._timer = nil, 0, 1e9
			ox.object:set_pos(hold)
		end
		T.body(st, "點火藥包做到一半")
		return st.dead or st.act.kind == "idle"
	end, 120, "點火藥包做完")
	T.eq(st.wake, "火藥包炸了", "點火藥包")
	local body = ox.object and island_animals.body_of(ox)
	T.check(body and body.wounds and #body.wounds >= 1, "旁邊的動物炸到了")
	T.eq(body.wounds[1].kind, "blunt", "動物也是鈍傷")
	island_animals.remove(ox)
	island_weather.force = nil
	T.remove(st)
end)

case("火藥包、爆竹：先擺在地上，再用點著的火繩點（target 寫擺著的那一個、with 寫火繩）；沒寫火繩、寫名字、不在手邊、火繩沒點著都什麼也不做；爆竹不傷人；火藥包炸到是鈍傷", function()
	local PACK, CRACKER = "island_nodes:powder_pack", "island_nodes:firecracker"
	local LIT, CORD = "island_items:matchcord_lit", "island_items:matchcord"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(160, 200, 8)
	clear_animals(g)
	local st = T.actor(g, { { name = PACK, count = 1 }, { name = CRACKER, count = 1 }, { name = CORD, count = 1 } })
	T.sleep(1)
	local me = vector.round(st.obj:get_pos())
	local ppos = vector.offset(me, 0, 0, -1)
	T.check(put_ok(put(st, PACK, ppos), "火藥包", ppos), "火藥包擺在北邊：" .. tostring(st.wake))
	T.eq(core.get_node(ppos).name, PACK, "那一格是火藥包")
	T.eq(T.act(st, fuse(st, ppos, CORD), 20), "火繩沒點著", "火繩沒點著")
	T.eq(core.get_node(ppos).name, PACK, "沒點著：火藥包還在")
	st.held = { { name = LIT, count = 1 }, { name = CRACKER, count = 1 } }
	-- 寫得不對：照實回報、什麼也不做（世界不挑最近的一包、不從身上拿火繩、不走過去）
	T.check(T.act(st, { action = "start_fire", target = T.cell(st, ppos) }, 20):find("^with 沒寫火繩；身上的火繩有 %[%d+%] 火繩（點著），沒生火$"),
		"R9 沒寫火繩：" .. tostring(st.wake))
	T.eq(T.intent(st, { action = "start_fire", target = "火藥包", with = T.item(st, LIT) }, 20),
		"對象寫的是「火藥包」，沒有編號，沒生火", "R2 寫名字")
	local far = vector.offset(me, 0, 0, -6)
	core.set_node(far, { name = PACK })
	local p0 = island_actors.pos_of(st)
	T.check(T.act(st, fuse(st, far, LIT), 20):find("伸手搆不到，沒生火$"), "R5 不在手邊：回報它在哪：" .. tostring(st.wake))
	T.check(vector.distance(p0, island_actors.pos_of(st)) < 0.5, "不在手邊：人沒走過去")
	T.eq(core.get_node(far).name, PACK, "不在手邊：那一包還在")
	T.eq(core.get_node(ppos).name, PACK, "寫得不對：身邊這一包也還在")
	core.remove_node(far)
	T.eq(T.act(st, fuse(st, ppos, LIT), 120), "火藥包炸了", "點著的火繩點火藥包")
	T.eq(core.get_node(ppos).name, "air", "炸了就沒了")
	T.eq(T.count(st, LIT), 1, "點著的火繩不扣")
	T.check(#wounds(st) >= 1 and wounds(st)[1].kind == "blunt", "點的人在旁邊，炸到是鈍傷")
	-- 爆竹：同一條路，響一聲、不傷人
	st.body.wounds = {}
	local cpos = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)
	T.check(put_ok(put(st, CRACKER, cpos), "爆竹", cpos), "爆竹擺在東邊：" .. tostring(st.wake))
	T.eq(T.act(st, fuse(st, cpos, LIT), 120), "爆竹響了一聲", "點爆竹")
	T.eq(core.get_node(cpos).name, "air", "響了就沒了")
	T.eq(#wounds(st), 0, "爆竹不傷人")
	T.eq(T.count(st, LIT), 1, "點爆竹也不扣火繩")
	island_weather.force = nil
	T.remove(st)
end)

case("放槍打動物：看得到放槍的人＝知道是誰", function()
	local GUN, POWDER, SHOT, LIT = "island_items:matchlock", "island_items:gunpowder",
		"island_items:shot_iron", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	core.set_timeofday(0.5)
	local g = T.flat(230, 280, 12)
	clear_animals(g)
	local a = T.actor(g, { { name = GUN, count = 1 }, { name = POWDER, count = 2 },
		{ name = SHOT, count = 2 }, { name = LIT, count = 1 } }, { name = "甲某" })
	local ox = T.animal("buffalo", vector.offset(g, 1, 0.5, 0))
	T.check(ox, "水牛放得上去")
	local seer = T.actor(vector.offset(g, 0, 0, 6), {}, { name = "丙某" })
	seer.known[a.id] = a.name
	T.sleep(1)
	T.check(island_actors.sees_person(seer, island_actors.pos_of(seer), a, island_actors.pos_of(a),
		island_actors.sight_cond()), "丙某看得到甲某")
	-- see_did 只在打動物時叫；一公尺外放槍幾乎必中，這一案不靠運氣
	local said = T.act(a, { action = "attack", target = eye("水牛"), with = mine("火繩槍", "鐵丸") }, 90)
	T.check(said:find("^用火繩槍放了水牛 1 發，"), "放槍打動物：" .. tostring(said))
	T.check(txt(seer.memory):find("看到甲某用火繩槍放水牛", 1, true),
		"看得到的人知道是誰：" .. txt(seer.memory))
	if ox.object:get_pos() then
		island_animals.remove(ox)
	end
	T.remove(a)
	T.remove(seer)
	island_weather.force = nil
end)

case("點爆竹：看得到點的人＝知道是誰", function()
	local CRACKER, LIT = "island_nodes:firecracker", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	core.set_timeofday(0.5)
	local g = T.flat(250, 280, 12)
	clear_animals(g)
	local a = T.actor(g, { { name = CRACKER, count = 1 }, { name = LIT, count = 1 } }, { name = "甲某" })
	local seer = T.actor(vector.offset(g, 0, 0, 6), {}, { name = "丙某" })
	seer.known[a.id] = a.name
	T.sleep(1)
	T.check(island_actors.sees_person(seer, island_actors.pos_of(seer), a, island_actors.pos_of(a),
		island_actors.sight_cond()), "丙某看得到甲某")
	local cpos = north_of(a)
	T.check(put_ok(put(a, CRACKER, cpos), "爆竹", cpos), "爆竹擺在北邊：" .. tostring(a.wake))
	T.eq(T.act(a, fuse(a, cpos, LIT), 120), "爆竹響了一聲", "點爆竹")
	T.check(txt(seer.memory):find("看到甲某點了爆竹", 1, true),
		"看得到的人知道是誰：" .. txt(seer.memory))
	T.remove(a)
	T.remove(seer)
	island_weather.force = nil
end)

case("人死了掉在地上的點著的火繩：淋雨沒遮蔽就滅", function()
	local CORD, LIT = "island_items:matchcord", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(180, 280, 8)
	clear_animals(g)
	-- 地上的東西要有人在附近才在；旁邊站一個人，死的是另一個
	local watcher = T.actor(vector.offset(g, 3, 0, 0), {})
	local st = T.actor(g, { { name = LIT, count = 1 } })
	T.sleep(1)
	island_actors.die(st, "測試")
	T.wait(function()
		return on_ground(g, LIT) >= 1
	end, 10, "人死了，點著的火繩掉在地上")
	island_weather.force = { rate = 5, temp = 20, wind = 0 }
	T.wait(function()
		return on_ground(g, LIT) == 0 and on_ground(g, CORD) >= 1
	end, 10, "死了掉在地上的點著的火繩淋雨滅了")
	island_weather.force = nil
	T.remove(watcher)
end)

case("放在容器裡的點著的火繩：淋雨不算淋到", function()
	local CORD, LIT = "island_items:matchcord", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(200, 300, 8)
	clear_animals(g)
	local st = T.actor(vector.offset(g, 3, 0, 0), {})
	local crate = vector.offset(g, 0, 0, 0)
	-- 這一案只核對容器裡的東西不算地上的掉落物，不點火
	island_crate.place(crate, { { name = LIT, count = 1 } })
	T.eq(island_crate.count(crate, LIT), 1, "點著的火繩在貨箱裡")
	-- 地上另丟一條：雨真的有下、地上的會滅，貨箱裡的才算對得上
	island_items.drop(vector.offset(g, 1, 0.5, 0), LIT, 1)
	T.sleep(1)
	T.eq(on_ground(g, LIT), 1, "地上另有一條點著的火繩")
	island_weather.force = { rate = 5, temp = 20, wind = 0 }
	T.wait(function()
		return on_ground(g, LIT) == 0 and on_ground(g, CORD) >= 1
	end, 10, "地上的點著的火繩淋雨滅了")
	T.eq(island_crate.count(crate, LIT), 1, "貨箱裡的點著的火繩還在")
	T.eq(island_crate.count(crate, CORD), 0, "貨箱裡沒有被換成沒點著的火繩")
	core.remove_node(crate)
	island_weather.force = nil
	T.remove(st)
end)

case("平常的生火不會點到身上的火繩；對象寫字沒有編號（「枯枝，用火繩引火」）：沒生火、火繩不點、也不另生營火", function()
	local CORD, LIT = "island_items:matchcord", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(180, 260, 8)
	clear_animals(g)
	local st = T.actor(g, { { name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:branches", count = 2 }, { name = "island_items:deadwood", count = 1 },
		{ name = CORD, count = 1 } })
	T.sleep(1)
	local camp = vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
	local said = T.act(st, { action = "start_fire", with = T.items(st, "island_items:flint_steel", "island_items:branches"),
		at = T.at(camp) }, 60)
	local want = ("火生起來了，在 " .. T.at(camp) .. "，是 "):gsub("%p", "%%%0")
	T.check(said:find("^" .. want .. "%[%d+%]$"), "平常的生火：" .. tostring(said))
	T.eq(T.count(st, CORD), 1, "火繩沒被點著")
	T.eq(T.count(st, LIT), 0, "沒有點著的火繩")
	local fires = #core.find_nodes_in_area(vector.offset(g, -4, -1, -4), vector.offset(g, 4, 2, 4),
		{ "island_nodes:campfire" })
	said = T.intent(st, { action = "start_fire", target = "枯枝，用火繩引火" }, 60)
	T.eq(said, "對象寫的是「枯枝，用火繩引火」，沒有編號，沒生火", "R2 枯枝用火繩引火：" .. tostring(said))
	T.eq(T.count(st, CORD), 1, "火繩仍沒點著")
	T.eq(T.count(st, LIT), 0, "沒有點著的火繩")
	T.eq(#core.find_nodes_in_area(vector.offset(g, -4, -1, -4), vector.offset(g, 4, 2, 4),
		{ "island_nodes:campfire" }), fires, "沒有另生一堆營火")
	island_weather.force = nil
	T.remove(st)
end)

case("點火藥包的人自己在範圍內：記得裡不寫被一個陌生人用火藥炸中", function()
	local PACK, LIT = "island_nodes:powder_pack", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local g = T.flat(200, 300, 8)
	clear_animals(g)
	local st = T.actor(g, { { name = PACK, count = 1 }, { name = LIT, count = 1 } }, { name = "甲某" })
	local ppos = north_of(st)
	T.check(put_ok(put(st, PACK, ppos), "火藥包", ppos), "擺火藥包：" .. tostring(st.wake))
	T.eq(T.act(st, fuse(st, ppos, LIT), 120), "火藥包炸了", "點火藥包")
	T.check(#wounds(st) >= 1, "點的人在範圍內，傷照算")
	T.check(not txt(st.memory):find("被一個陌生人用火藥炸中", 1, true),
		"點的人記得裡不寫陌生人：" .. txt(st.memory))
	T.check(not txt(st.memory):find("用火藥炸中", 1, true),
		"點的人記得裡不寫自己炸中自己：" .. txt(st.memory))
	island_weather.force = nil
	T.remove(st)
end)

case("人點火藥包，炸到另一個人：被炸的人記得裡有用火藥炸中", function()
	local PACK, LIT = "island_nodes:powder_pack", "island_items:matchcord_lit"
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	core.set_timeofday(0.5)
	local g = T.flat(230, 320, 10)
	clear_animals(g)
	local a = T.actor(g, { { name = PACK, count = 1 }, { name = LIT, count = 1 } }, { name = "甲某" })
	local ppos = north_of(a)
	T.check(put_ok(put(a, PACK, ppos), "火藥包", ppos), "擺火藥包：" .. tostring(a.wake))
	-- 乙某等一下就站在火藥包那一格：先記下火藥包的編號，免得那一格查到的是人
	local light = fuse(a, ppos, LIT)
	local b = T.actor(ppos, {}, { name = "乙某" })
	local c = T.actor(vector.offset(ppos, 1, 0, 0), {}, { name = "丙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	a.known[c.id], c.known[a.id] = c.name, a.name
	T.sleep(1)
	-- 炸的當下乙某要正在做事，不能已經閒著：歇一會夠長，點引信那五分鐘打斷得了
	island_actors.apply_intent(b, { action = "rest" })
	T.eq(b.act.kind, "busy", "乙某正在歇：" .. tostring(b.act.kind))
	c.body.fatigue = 1
	island_actors.apply_intent(c, { action = "sleep" })
	T.eq(c.act.kind, "sleep", "丙某睡著：" .. tostring(c.act.kind) .. "／" .. tostring(c.wake))
	T.eq(T.act(a, light, 120), "火藥包炸了", "點火藥包")
	T.check(not b.dead, "乙某要留下記得，不能先死：" .. tostring(b.dead))
	T.check(not c.dead, "丙某要留下記得，不能先死：" .. tostring(c.dead))
	T.check(txt(b.memory):find("用火藥炸中", 1, true), "被炸的人記得用火藥炸中：" .. txt(b.memory))
	T.check((b.wake or ""):find("^被") and (b.wake or ""):find("炸中", 1, true),
		"醒著的人剛剛：" .. tostring(b.wake))
	T.eq(b.act.kind, "idle", "乙某手上的事被打斷：" .. tostring(b.act.kind))
	local part = island_body.PART_ZH[wounds(c)[1] and wounds(c)[1].part]
	T.eq(c.wake, "睡到一半被打醒了，" .. tostring(part) .. "很痛", "睡著的人被打醒：" .. tostring(c.wake))
	T.check(c.act.kind ~= "sleep", "丙某醒了：" .. tostring(c.act.kind))
	island_weather.force = nil
	T.remove(a)
	T.remove(b)
	T.remove(c)
end)
