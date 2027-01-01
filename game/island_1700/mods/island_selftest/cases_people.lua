-- 人找人：看人看多遠、記得最後看到誰在哪、走向人、說話有沒有人聽到（SPEC §4.2、§4.3）
local T = island_selftest.T
local case = island_selftest.case

local function txt(list)
	return table.concat(list or {}, "｜")
end

-- 兩個互相認識的人，隔 gap 公尺站在一塊大平地上
local function pair(cx, cz, gap)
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
	island_actors.apply_intent(b, { action = "walk", target = "東邊" })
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
	local g, a, b = pair(230, -440, 40)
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
