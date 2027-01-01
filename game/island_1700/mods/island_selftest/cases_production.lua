-- 生產鏈（SPEC §3.5 農耕、§4.3 捕魚／D33）。

local case, T = island_selftest.case, island_selftest.T

local DAY = 86400

case("農耕：整地→播種→（雨季）生長→收成；鋤頭比徒手快", function()
	-- 登島日是 4 月中、雨季前夕。第 45 天＝5 月下旬，雨季開始才下種
	T.set_day(45)
	local p = T.flat(300, 80)
	local st = T.actor(p, { { name = "island_items:hoe", count = 1 }, { name = "island_items:paddy", count = 2 } })
	T.sleep(1)
	local w = T.intent(st, { action = "till" }, 120)
	T.eq(w, "把身邊這一塊地翻鬆、整成田了", "整地")
	local fields = core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:field" })
	T.check(#fields >= 20, "整出一塊田（" .. #fields .. " 格）")

	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("整好的空田", 1, true), "快照看得到空田：" .. snap)

	w = T.intent(st, { action = "sow", target = "稻穀" }, 120)
	T.eq(w, "把一斤稻穀種進田裡了", "播種")
	T.eq(T.count(st, "island_items:paddy"), 1, "用掉一斤種")
	local crops = core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:crop" })
	T.eq(#crops, #fields, "每格田都種下了")
	T.eq(core.get_node(crops[1]).name, "island_farm:rice_1", "剛種下是青苗")

	-- 還沒熟：收不得
	T.eq(T.intent(st, { action = "harvest" }), "田裡的還沒熟，收不得", "沒熟不能收")

	island_clock.advance(60 * DAY)
	local mid = island_farm.inspect(crops[1])
	T.check(mid.growth > 20 and mid.growth < 115, "60 天：長到一半（" .. mid.growth .. " 天）")
	island_clock.advance(75 * DAY)
	local ripe = island_farm.inspect(crops[1])
	T.eq(ripe.node, "island_farm:rice_4", "135 天：黃熟（生長 " .. ripe.growth .. "、缺水 " .. ripe.stress .. " 天）")
	snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("穗子黃熟", 1, true), "快照看得到黃熟：" .. snap)

	w = T.intent(st, { action = "harvest" }, 120)
	T.eq(w, "把身邊熟了的稻子收下來了", "收成")
	local got = T.count(st, "island_items:paddy") - 1
	-- 每格 0.25 斤，缺水的日子打折：28 格上下應收 3–7 斤
	T.check(got >= 3 and got <= #fields * 0.25 + 1, "收到 " .. got .. " 斤（" .. #fields .. " 格）")
	T.eq(#core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:crop" }), 0, "田收空了")
	core.log("action", ("[selftest] 　一斤稻種 → %d 格 → 收 %d 斤（缺水 %d 天）"):format(#fields, got, ripe.stress))

	-- 徒手整地慢得多
	local q = T.flat(320, 100)
	local bare = T.actor(q, {})
	T.sleep(1)
	island_actors.apply_intent(bare, { action = "till" })
	T.eq(bare.act.kind, "work", "徒手也能整")
	local hoe_per = 2 * 60 / 72
	T.check(bare.act.per > hoe_per * 3.5, "徒手每格耗時是有鋤頭的四倍左右")
	T.remove(st)
	T.remove(bare)
end)

case("作物：旱季沒水會枯死、靠著淡水的不會、靠海水的被鹽害死", function()
	-- 登島第 235 天＝12 月初，旱季
	T.set_day(235)
	local today = island_clock.day()
	local m = island_clock.month_of(today)
	local p = T.flat(280, 60)
	local function plant(at, crop)
		core.set_node(vector.offset(at, 0, -1, 0), { name = "island_nodes:dirt" })
		T.check(island_farm.till(vector.offset(at, 0, -1, 0)), "整地")
		T.check(island_farm.sow(vector.offset(at, 0, -1, 0), crop), "播種")
		return at
	end
	local dry = plant(vector.offset(p, 2, 0, 0), "rice")
	local wet = plant(vector.offset(p, -2, 0, 0), "rice")
	core.set_node(vector.offset(wet, -1, -1, 0), { name = "island_nodes:water_source" })
	local salty = plant(vector.offset(p, 0, 0, 2), "rice")
	core.set_node(vector.offset(salty, 0, -1, 1), { name = "island_nodes:sea_water_source" })
	local tuber = plant(vector.offset(p, 0, 0, -2), "sweet_potato")

	-- 找一段真的連續沒雨的日子（旱季幾乎都是）
	island_clock.advance(40 * DAY)
	local d = island_farm.inspect(dry)
	local w = island_farm.inspect(wet)
	local s = island_farm.inspect(salty)
	local t = island_farm.inspect(tuber)
	core.log("action", ("[selftest] 　%d 月起 40 天：旱田=%s(%s) 水邊=%s 生長%d 海邊=%s(%s) 地瓜=%s 缺水%d")
		:format(m, d.node, d.why, w.node, w.growth, s.node, s.why, t.node, t.stress))
	T.eq(d.node, "island_farm:crop_dead", "旱季沒水的稻子枯死")
	T.eq(d.why, "缺水", "死因")
	T.check(w.node ~= "island_farm:crop_dead" and w.growth >= 39, "靠著淡水的稻子天天在長")
	T.eq(s.node, "island_farm:crop_dead", "靠著海水的稻子死了")
	T.eq(s.why, "海水的鹽", "死因")
	T.check(t.node ~= "island_farm:crop_dead", "地瓜耐旱，40 天還活著")
	core.remove_node(vector.offset(wet, -1, -1, 0))
	core.remove_node(vector.offset(salty, 0, -1, 1))
end)

case("作物：4 月中登島就直接種稻、沒有引水，旱死（SPEC §3.5.2「自動測試實測」那一句）", function()
	T.set_day(3) -- 登島是一年第 100 天（4 月 10 日），第 3 天＝4 月中
	local p = T.flat(270, 60)
	local field = vector.offset(p, 0, -1, 0)
	core.set_node(field, { name = "island_nodes:dirt" })
	T.check(island_farm.till(field), "整地")
	T.check(island_farm.sow(field, "rice"), "播種")
	T.check(not core.find_node_near(field, 2, { "island_nodes:water_source", "island_nodes:water_flowing" }), "旁邊沒有淡水")
	island_clock.advance(60 * DAY)
	local r = island_farm.inspect(p)
	core.log("action", ("[selftest] 　4 月中種稻、不引水，60 天後：%s（%s；生長 %d、缺水 %d 天）")
		:format(r.node, r.why, r.growth, r.stress))
	T.eq(r.node, "island_farm:crop_dead", "旱死")
	T.eq(r.why, "缺水", "死因")
end)

case("作物：熟過頭照日曆天算，缺水的日子也算（SPEC §3.5.2）", function()
	-- 找旱季裡一個沒下雨的日子：那天作物渴著，舊寫法不會把它算進熟過頭的天數
	local start
	for d = 235, 330 do
		if island_weather.day_info(d).rain == 0 then
			start = d
			break
		end
	end
	T.check(start, "旱季找得到沒雨的一天")
	T.set_day(start)
	local p = T.flat(290, 60)
	local field = vector.offset(p, 0, -1, 0)
	core.set_node(field, { name = "island_nodes:dirt" })
	T.check(island_farm.till(field), "整地")
	T.check(island_farm.sow(field, "rice"), "播種")
	-- 直接把它設成「已經熟了、再多一天就熟過頭」：last 沿用播種時記的今天
	local rice = island_farm.CROPS.rice
	local meta = core.get_meta(p)
	meta:set_int("growth", rice.days)
	meta:set_int("ripe_days", rice.overripe_days)
	island_clock.advance(DAY)
	local r = island_farm.inspect(p)
	T.eq(r.stress, 1, "那一天是缺水的")
	T.eq(r.node, "island_farm:crop_dead", "熟了 " .. (rice.overripe_days + 1) .. " 天，不管那天有沒有水都沒了")
	T.eq(r.why, "熟過頭", "死因")
end)

case("通則講田離水、離海幾步，數字跟著作物的常數走（附錄 G）", function()
	local steps = island_farm.WATER_REACH .. " 步內"
	for _, name in ipairs({ "流水", "大海", "稻子" }) do
		local e = island_guide.lookup(name)
		T.check(e and e:find(steps, 1, true), name .. " 的條目講「" .. steps .. "」：" .. tostring(e))
		T.check(not e:find("兩步", 1, true), name .. " 的條目沒有手寫的「兩步」")
	end
end)

case("舂米與煮飯：五斤稻穀舂成四斤米；一斤米煮三餐；吃指名的東西", function()
	local p = T.flat(300, 120)
	local st = T.actor(p, {
		{ name = "island_items:paddy", count = 5 }, { name = "island_items:axe", count = 1 },
		{ name = "island_items:log", count = 1 }, { name = "island_items:iron_pot_water_1", count = 1 },
		{ name = "island_items:sweet_potato", count = 2 }, { name = "island_items:fruit", count = 1 },
	})
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "舂米" }), "沒有趁手的工具，做不了", "沒有臼舂不了")
	T.eq(T.intent(st, { action = "craft", target = "木臼" }), "做好了：木臼", "做木臼")
	T.eq(T.intent(st, { action = "craft", target = "把稻穀舂成米" }), "做好了：舂米", "舂米")
	T.eq(T.count(st, "island_items:rice"), 4, "得四斤米")
	T.eq(T.count(st, "island_items:paddy"), 0, "稻穀用完")

	-- 案例進行中模擬時間照走，哪一天下雨會跟著執行快慢變；這裡要的是火，固定成晴天
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	core.set_node(vector.offset(p, 1, 0, 1), { name = "island_nodes:campfire" })
	T.eq(T.intent(st, { action = "cook_rice" }), "飯煮好了，鍋裡的水煮乾了", "煮飯")
	T.eq(T.count(st, "island_items:cooked_rice"), 3, "一斤米三餐")
	T.eq(T.intent(st, { action = "craft", target = "烤地瓜" }), "做好了：烤地瓜", "烤地瓜")

	-- 指名吃野果：不會先去拿排在前面的熟飯
	local before = st.body.reserve
	T.eq(T.intent(st, { action = "eat", target = "野果" }), "吃了一顆野果", "吃指名的")
	T.eq(T.count(st, "island_items:cooked_rice"), 3, "飯沒動")
	T.check(st.body.reserve > before, "吃了有熱量")
	T.eq(T.intent(st, { action = "eat" }), "吃了一餐飯", "沒指名先吃熟飯")
	island_weather.force = nil
	core.remove_node(vector.offset(p, 1, 0, 1))
	T.remove(st)
end)

local FIRE_FORGET_M = island_actors.FIRE_SIGHT.forget_m
case("煮飯、烤東西：看得到火在幾步外，會先走到火邊；記得的火先走過去看；看不到也不記得才說沒有", function()
	local p = T.flat(260, 170)
	island_weather.force = { rate = 0, temp = 26, wind = 3 } -- 要的是火：固定成晴天
	local fire = vector.offset(p, 6, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	local st = T.actor(p, {
		{ name = "island_items:iron_pot_water_1", count = 1 }, { name = "island_items:rice", count = 2 },
		{ name = "island_items:sweet_potato", count = 2 },
	})
	T.sleep(1)
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("有一堆火在東幾步外", 1, true), "快照說火在幾步外：" .. seen)
	-- 以前這裡回「附近沒有燒著的火」，跟看到欄對不起來
	T.eq(T.intent(st, { action = "cook_rice" }, 90), "飯煮好了，鍋裡的水煮乾了", "走到火邊煮好了")
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FIRE), "人在火邊")
	T.check(core.get_node(st.obj:get_pos()).name ~= "island_nodes:campfire", "沒有踩進火裡")
	st.obj:set_pos(p)
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "烤地瓜" }, 90), "做好了：烤地瓜", "烤東西也先走到火邊")
	-- 火熄了：他記得那裡有火（SPEC §4.2 最後看到的火），先走過去；走到了沒有火才照實講，之後不再記得（§4.3「自動走過去」）
	core.remove_node(fire)
	st.obj:set_pos(p)
	T.sleep(1)
	st.held[#st.held + 1] = { name = "island_items:iron_pot_water_1", count = 1 } -- 上一鍋把水煮乾了，換一鍋有水的
	T.eq(T.intent(st, { action = "cook_rice" }, 60), "附近沒有燒著的火", "走到記得的地方沒有火")
	T.check(vector.distance(st.obj:get_pos(), fire) < FIRE_FORGET_M, "是走到那裡才知道的")
	T.check(not st.fire_seen, "不再記得那裡有火")
	T.eq(T.intent(st, { action = "craft", target = "烤地瓜" }, 20), "這裡做不了——附近要有燒著的火", "烤不了")
	-- 從來沒看過火：不走
	st.obj:set_pos(p)
	T.sleep(1)
	T.eq(T.intent(st, { action = "cook_rice" }, 20), "附近沒有燒著的火", "沒有火就說沒有")
	T.check(vector.distance(st.obj:get_pos(), p) < 1, "看不到也不記得：沒有走")
	-- 沒鍋先講，不為了煮飯白走到火邊
	core.set_node(fire, { name = "island_nodes:campfire" })
	st.held = { { name = "island_items:rice", count = 1 } }
	T.eq(T.intent(st, { action = "cook_rice" }, 20), "沒有鍋", "沒鍋先講")
	T.check(vector.distance(st.obj:get_pos(), p) < 1, "沒有走過去")
	island_weather.force = nil
	core.remove_node(fire)
	T.remove(st)
end)

case("捕魚：網比尖竹竿多、沒魚沒水捕不了、魚群越捕越少、會慢慢長回來", function()
	T.ground(515, 0)
	-- 等近岸魚群就位（開機 15 秒後才放動物）
	T.set_day(10)
	local school = T.wait(function()
		for _, le in pairs(core.luaentities) do
			if le.name == "island_animals:seafish" and le.object:get_pos() then
				return le
			end
		end
	end, 60, "近岸有魚群")
	local sp = school.object:get_pos()
	T.ground(math.floor(sp.x), math.floor(sp.z))
	-- 人就泡在魚群正中間的水裡，魚群的活動圈也釘在這裡（牠最多游開 8 公尺，
	-- 捕得到的距離是 10 公尺）——不然魚游開了這一輪就落空，測試時過時不過
	local stand = { x = sp.x, y = 0.5, z = sp.z }
	school._home = vector.new(sp)
	-- 魚會躲人；測試跑五倍速，一秒就能游出十公尺外。這一段要量的是撈多少，先讓牠不躲
	local seafish = island_animals.SPECIES.seafish
	local flee_dist = seafish.flee_dist
	seafish.flee_dist = 0
	local full = school._kg

	-- 動作層：站在魚群旁撒網半小時，魚群少了、少掉的量對得上手上的魚＋零頭
	local net = T.actor(stand, { { name = "island_items:fishing_net", count = 1 } })
	T.sleep(1)
	local w = T.intent(net, { action = "fish" }, 120)
	seafish.flee_dist = flee_dist
	local taken = full - school._kg
	T.check(taken > 0, "網撈走了魚（" .. taken .. " kg；" .. tostring(w) .. "）")
	local in_hand = T.count(net, "island_items:fish_raw") * 0.6 + net.fish_frac
	-- 這半小時裡魚群自己也長回一點點，所以容許千分之一公斤的差
	T.check(math.abs(in_hand - taken) < 1e-3, "守恆：手上的魚＋零頭＝魚群少掉的（" .. in_hand .. " vs " .. taken .. "）")
	T.remove(net)

	-- 世界端：同一群魚、同樣半小時，網＞尖竹竿＞徒手（魚會游動，動作層的量會浮動，這裡直接驗函數）
	local b0 = school._kg
	local net_kg = island_animals.fish(school, "net", 0.5, 1)
	school._kg = b0
	local spear_kg = island_animals.fish(school, "spear", 0.5)
	school._kg = b0
	local hand_kg = island_animals.fish(school, "hand", 0.5)
	school._kg = b0
	T.check(net_kg > spear_kg and spear_kg > hand_kg and hand_kg > 0, "網＞尖竹竿＞徒手")
	local net_frac, spear_frac = net_kg, spear_kg

	-- 長回來：一年後比現在多，但不超過容量
	local low = school._kg
	school._kg = low * 0.5
	local half = school._kg
	island_clock.advance(365 * DAY)
	local later = T.wait(function()
		return island_animals.school_near(school.object:get_pos(), 3)
	end, 10, "魚群還在")._kg
	T.check(later > half and later <= full + 1e-6, "一年後長回一些（" .. half .. " → " .. later .. "）")

	-- 岸上遠離水：捕不了
	local land = T.actor(T.flat(330, 40), { { name = "island_items:fishing_net", count = 1 } })
	T.sleep(1)
	T.eq(T.intent(land, { action = "fish" }), "這裡沒有水，捕不了魚", "沒水")
	T.remove(land)
	core.log("action", ("[selftest] 　一群 %.0f kg：網半小時 %.2f kg、尖竹竿 %.2f kg（結果：%s）"):format(full, net_frac, spear_frac, tostring(w)))
end)

case("採集與新做法：摘椰子、採月桃搓繩、撿石塊打尖石做石斧、割茅草蓋茅草頂、種芋頭", function()
	-- 海邊那一帶（離島心 430 公尺以上）：找一個位置算出來是椰子樹的地方立一棵樹
	local g = T.flat(440, -60, 14)
	T.set_day(1)
	-- 看多遠照引擎的時刻算：傍晚、夜裡看不到九公尺外的月桃。不固定在正午的話，
	-- 這個案例過不過就看前面的案例跑了多久（構件工時調長後曾經這樣失敗一次）
	core.set_timeofday(0.5)
	local base
	for dx = 3, 9 do
		local p = vector.offset(g, dx, 1, 2)
		local _, id = island_items.tree_species(p)
		if id == "coconut" then
			base = p
			break
		end
	end
	T.check(base, "附近有位置算出來是椰子樹")
	for dy = 0, 3 do
		core.set_node(vector.offset(base, 0, dy, 0), { name = "island_nodes:tree" })
	end
	core.set_node(vector.offset(base, 0, 4, 0), { name = "island_nodes:leaves" })
	-- 月桃：找一格算出來是月桃的地方放灌叢
	local bush
	for dx = -9, -3 do
		local p = vector.offset(g, dx, 1, -2)
		local _, id = island_items.bush_species(p)
		if id == "alpinia" then
			bush = p
			break
		end
	end
	T.check(bush, "附近有位置算出來是月桃")
	core.set_node(bush, { name = "island_nodes:bush" })
	core.set_node(vector.offset(g, 0, 0, 6), { name = "island_nodes:gravel" })

	local st = T.actor(g, {})
	T.sleep(1)
	local snap = island_actors.snapshot(st)
	local seen = table.concat(snap["看到"], "｜")
	T.check(seen:find("椰子樹，結著椰子", 1, true), "看到欄寫出樹名和結的果：" .. seen)
	T.check(seen:find("一叢月桃", 1, true), "看到欄寫出月桃：" .. seen)
	T.check(table.concat(snap["通則"] or {}, "｜"):find("椰子樹", 1, true), "看到椰子樹就附上椰子樹那一條通則")

	T.eq(T.intent(st, { action = "gather", target = "椰子" }, 90), "摘了椰子 4 個", "摘椰子")
	T.eq(T.count(st, "island_items:coconut"), 4, "椰子在身上")
	local again = T.intent(st, { action = "gather", target = "椰子" }, 90)
	T.check(again:find("^椰子樹") and again:find("，上面現在沒有採得到的東西$"),
		"剛摘過的樹不會馬上再有，回報承認樹就在那裡：" .. again)
	st.body.water_deficit = 1.0
	T.intent(st, { action = "eat", target = "椰子" }, 30)
	T.check(st.body.water_deficit < 1.0, "吃椰子也解一點渴")

	T.check(T.intent(st, { action = "gather", target = "月桃" }, 90):find("纖維 3", 1, true), "採月桃得到纖維")
	T.eq(T.intent(st, { action = "craft", target = "搓繩" }, 120), "做好了：搓繩", "三束纖維搓一捆繩子")
	T.eq(T.count(st, "island_items:rope"), 1, "繩子在身上")

	T.eq(T.intent(st, { action = "gather", target = "石塊" }, 90), "撿了石塊 2 塊", "到碎石地撿石塊")
	T.eq(T.intent(st, { action = "craft", target = "尖石" }, 150), "做好了：打石", "兩塊石頭敲出尖石")
	T.eq(T.count(st, "island_items:sharp_stone"), 1, "尖石在身上")

	T.eq(T.intent(st, { action = "gather", target = "沒這種東西" }, 30), "這附近沒有採得到的沒這種東西", "採不到的回報")
	T.remove(st)

	-- 茅草與茅草頂：草地上割、蓋在柱子旁
	local g2 = T.flat(300, -160, 10)
	local st2 = T.actor(g2, {
		{ name = "island_items:bamboo_pole", count = 2 }, { name = "island_items:rope", count = 1 },
		{ name = "island_items:taro", count = 2 }, { name = "island_items:hoe", count = 1 },
	})
	T.sleep(1)
	local said = T.intent(st2, { action = "gather", target = "茅草" }, 90)
	T.check(said and said:find("割了茅草", 1, true), "割茅草：" .. tostring(said))
	T.check(T.count(st2, "island_items:thatch") >= 1, "茅草在身上")
	if T.count(st2, "island_items:thatch") < 4 then
		island_actors.add_to_held(st2, "island_items:thatch", 4 - T.count(st2, "island_items:thatch"))
	end
	T.eq(T.intent(st2, { action = "craft", target = "茅草頂" }, 100), "做好了：茅草頂", "做茅草頂")
	T.check(island_guide.lookup("茅草頂"):find("茅草×4", 1, true), "通則查得到茅草頂的做法")
	T.check(island_guide.lookup("椰子樹"):find("gather", 1, true), "通則查得到椰子樹")
	T.check(island_guide.lookup("芋頭"), "通則查得到芋頭")

	-- 芋頭種得下去
	T.intent(st2, { action = "till" }, 200)
	local said2 = T.intent(st2, { action = "sow", target = "芋頭" }, 200)
	T.check(said2 and said2:find("種", 1, true) and not said2:find("沒有", 1, true), "芋頭種得下去：" .. tostring(said2))
	T.remove(st2)
end)

case("對象在場、但不是這個動作作用的東西：回報承認它在、講它在哪、講它不是這一類；不在場照原本的回報", function()
	local g = T.flat(440, -60, 14)
	T.set_day(1)
	local function tree_at(row, want, dxs)
		for _, dx in ipairs(dxs) do
			local p = vector.offset(g, dx, 1, row)
			local _, id = island_items.tree_species(p)
			if id == want then
				for dy = 0, 3 do
					core.set_node(vector.offset(p, 0, dy, 0), { name = "island_nodes:tree" })
				end
				core.set_node(vector.offset(p, 0, 4, 0), { name = "island_nodes:leaves" })
				return p
			end
		end
	end
	-- 椰子樹在遠一點、欖仁樹（登島的四月不結果）在近一點：指名砍椰子樹要去砍椰子樹，不是最近那棵
	local coconut = tree_at(-8, "coconut", { 6, 7, 8, 9, 10, 11, 5, 4 })
	local terminalia = tree_at(3, "terminalia", { -1, 0, 1, 2, -2, 3, -3 })
	T.check(coconut and terminalia, "附近有位置算出來是椰子樹、欖仁樹")
	local bush
	for dx = -11, -3 do
		local p = vector.offset(g, dx, 1, 7)
		local _, id = island_items.bush_species(p)
		if id == "alpinia" then
			bush = p
			break
		end
	end
	T.check(bush, "附近有位置算出來是月桃")
	core.set_node(bush, { name = "island_nodes:bush" })
	local st = T.actor(g, {
		{ name = "island_items:iron_pot", count = 1 }, { name = "island_items:rice", count = 1 },
		{ name = "island_items:cloth", count = 1 }, { name = "island_items:flint_steel", count = 1 },
	})
	T.sleep(1)
	local function says(intent, head, tail, what)
		local w = T.intent(st, intent, 60)
		core.log("action", "[selftest] 　" .. intent.action .. "「" .. intent.target .. "」→ " .. tostring(w))
		T.check(w and w:sub(1, #head) == head and (tail == "" or w:sub(-#tail) == tail), what .. "：" .. tostring(w))
		return w
	end

	-- 收成：月桃在身邊（今天實局：連收六次都是「附近沒有能收的作物」）
	says({ action = "harvest", target = "月桃" }, "月桃在", "，可是它不是田裡種的作物，沒有東西可收", "收成對著月桃")
	T.eq(T.intent(st, { action = "harvest" }, 30), "附近沒有能收的作物", "沒指名、附近也沒有作物：照原本的回報")
	-- 寫了、在場的東西一樣也對不上＝認不出時那句（2027-01-01 改：原本當成沒寫，身邊有熟的作物就全收了）
	T.eq(T.intent(st, { action = "harvest", target = "黃藤" }, 30), "附近沒看到那樣東西", "指名的東西不在場：認不出")
	-- 裝水：拿不是容器的東西裝（當時的實局是拿鐵鍋裝、回「沒有空水囊」；鐵鍋後來成了裝水的容器，這裡改拿布）
	local kept = st.held
	st.held = { { name = "island_items:cloth", count = 1 } }
	T.eq(T.intent(st, { action = "fill_waterskin", target = "布" }, 30), "布在身上，可是它不是裝水的容器，沒裝水", "拿布裝水")
	T.eq(T.intent(st, { action = "fill_waterskin" }, 30), "身上沒有空的水囊、竹筒、鐵鍋", "沒指名：照原本的回報")
	st.held = kept
	-- 拿取：長著的灌叢不是擺著的東西；真的沒有的照舊講沒看到
	says({ action = "pick_up", target = "月桃" }, "月桃在", "，可是它不是擺在地上或貨箱裡的東西，沒拿到", "撿月桃")
	T.eq(T.intent(st, { action = "pick_up", target = "斧頭" }, 30), "這附近沒看到斧頭", "不在場：照原本的回報")
	-- 吃：身上的米不是能直接吃的；樹上結的椰子講它結在哪
	T.eq(T.intent(st, { action = "eat", target = "米" }, 30), "米（一斤裝）在身上，可是它不是能直接吃的東西，沒吃", "吃生米")
	says({ action = "eat", target = "椰子" }, "身上沒有椰子；椰子結在", "的椰子樹上", "吃還在樹上的椰子")
	-- 採集：不結果的季節、剛摘過，都承認樹在那裡；不是草木的東西照實講
	says({ action = "gather", target = "欖仁樹" }, "欖仁樹在", "，上面現在沒有採得到的東西", "四月的欖仁樹")
	T.eq(T.intent(st, { action = "gather", target = "鐵鍋" }, 30), "鐵鍋在身上，可是它不是長著的草木或碎石地，沒有東西可採", "採身上的鍋")
	T.eq(T.intent(st, { action = "gather", target = "沒這種東西" }, 30), "這附近沒有採得到的沒這種東西", "不在場：照原本的回報")
	-- 砍樹：指名月桃不拿最近的樹來砍；寫樹名砍的是那一種
	says({ action = "chop_tree", target = "月桃" }, "月桃在", "，可是它不是樹或竹子，沒砍", "砍月桃")
	island_actors.add_raw(st, "island_items:axe", 1)
	island_actors.apply_intent(st, { action = "chop_tree", target = "椰子樹" })
	local chop = st.queue
	T.check(st.act.kind == "walk" and chop and chop.kind == "chop", "寫樹名：走去砍樹")
	local _, chosen = island_items.tree_species(chop.base)
	T.eq(chosen, "coconut", "砍的是椰子樹，不是最近的欖仁樹")
	st.act, st.queue = { kind = "idle" }, nil
	island_actors.take_from_held(st, "island_items:axe", 1)
	-- 攻擊、放構件、放下、播種
	says({ action = "attack", target = "月桃" }, "月桃在", "，可是它不是打得到的人或動物，沒動手", "打月桃")
	-- 旁邊剛好有動物也一樣：指名月桃不拿最近的動物來打（整合時偶發：附近有野生的椰子蟹就追過去了）
	local crab = island_animals.spawn_at("crab", vector.offset(st.obj:get_pos(), 3, 0.5, 0), 1)
	says({ action = "attack", target = "月桃" }, "月桃在", "，可是它不是打得到的人或動物，沒動手", "旁邊有動物時打月桃")
	island_animals.remove(crab)
	T.eq(T.intent(st, { action = "place", target = "布 北邊" }, 30), "布在身上，可是它不是能搭起來的構件或土堆，沒擺", "拿布當構件擺")
	says({ action = "put_down", target = "月桃" }, "月桃在", "，可是它不是身上帶著的東西，沒放下", "放下月桃")
	says({ action = "sow", target = "月桃" }, "月桃在", "，可是它不是能種進田裡的種子，沒種", "種月桃")
	-- 生火：竹竿在地上不在身上，講它在哪
	core.add_item(vector.offset(st.obj:get_pos(), 5, 0.3, 0), "island_items:bamboo_pole 2")
	T.sleep(1)
	says({ action = "start_fire", target = "竹竿" }, "身上沒有竹竿；竹竿在", "的地上", "竹竿在地上")
	-- 煮飯：身上只有地瓜
	st.held = { { name = "island_items:iron_pot", count = 1 }, { name = "island_items:sweet_potato", count = 1 } }
	core.set_node(vector.round(vector.offset(st.obj:get_pos(), -2, 0, 0)), { name = "island_nodes:campfire" })
	T.eq(T.intent(st, { action = "cook_rice", target = "地瓜" }, 30), "地瓜（一斤裝）在身上，可是它不是米，沒煮", "拿地瓜煮飯")
	-- 喝水、給：判斷是同一份；這裡海水就在旁邊喝得到，直接看回報怎麼寫
	T.eq(island_actors.report(st, "drink", "鐵鍋", "附近找不到水，身上也沒有水"),
		"鐵鍋在身上，可是它不是水或裝著水的容器，沒喝到；附近找不到水，身上也沒有水", "喝空鍋子：接上原本那句")
	T.eq(island_actors.report(st, "give", "月桃", "身上沒有那樣東西"):match("，可是它不是身上帶著的東西，東西沒給出去$"),
		"，可是它不是身上帶著的東西，東西沒給出去", "給月桃")
	T.eq(island_actors.report(st, "give", "布", "身上沒有那樣東西"), "身上沒有那樣東西", "指名的東西不在場：照原本的回報")
	T.remove(st)
end)

case("對象欄寫了在場但不是這一類、或認不出的東西：照實回報、什麼都不做，不拿身上別的東西頂替；沒寫才照預設", function()
	-- 2027-01-01 決定：吃、生火、播種…比照砍樹和攻擊。原本認不出對象就當成沒指名：
	-- 身上有熟飯時「吃 月桃」吃掉熟飯、有枝柴時「用月桃生火」燒掉枝柴、有種子時「種月桃」照種
	local g = T.flat(440, -60, 14)
	T.set_day(1)
	local bush
	for dx = -11, -3 do
		local p = vector.offset(g, dx, 1, 7)
		local _, id = island_items.bush_species(p)
		if id == "alpinia" then
			bush = p
			break
		end
	end
	T.check(bush, "附近有位置算出來是月桃")
	core.set_node(bush, { name = "island_nodes:bush" })
	local tree
	for dx = 2, 8 do
		local p = vector.offset(g, dx, 1, -3)
		if island_items.tree_species(p) then
			for dy = 0, 3 do
				core.set_node(vector.offset(p, 0, dy, 0), { name = "island_nodes:tree" })
			end
			core.set_node(vector.offset(p, 0, 4, 0), { name = "island_nodes:leaves" })
			tree = p
			break
		end
	end
	T.check(tree, "附近有一棵樹")
	-- 身邊一格熟了的稻子（今天已經結算過，不會再變）
	local ripe = vector.round(vector.offset(g, 1, 0, 1))
	core.set_node(vector.offset(ripe, 0, -1, 0), { name = "island_farm:field" })
	core.set_node(ripe, { name = "island_farm:rice_4" })
	core.get_meta(ripe):set_int("last", math.floor(island_clock.now() / 86400))
	local fire = vector.round(vector.offset(g, -1, 0, -1))
	core.set_node(fire, { name = "island_nodes:campfire" })
	local held = {
		{ name = "island_items:cooked_rice", count = 1 }, { name = "island_items:branches", count = 1 },
		{ name = "island_items:flint_steel", count = 1 }, { name = "island_items:paddy", count = 1 },
		{ name = "island_items:waterskin_full", count = 1 }, { name = "island_items:bamboo_tube_empty", count = 1 },
		{ name = "island_items:iron_pot", count = 1 }, { name = "island_items:rice", count = 1 },
		{ name = "island_items:axe", count = 1 },
	}
	local st = T.actor(g, table.copy(held))
	local crab = island_animals.spawn_at("crab", vector.offset(g, 4, 0.5, 4), 1)
	T.sleep(1)
	local start = st.obj:get_pos()
	-- 貨箱在三十步外：拿取認不出的東西不先走回貨箱
	st.crate = vector.offset(g, 0, 0, 30)

	-- 每一條都記下來最後一起報，修之前才看得出是哪幾個動作都有這個問題
	local bad = {}
	local function refused(action, target, head, tail)
		local w = T.intent(st, { action = action, target = target }, 60)
		core.log("action", "[selftest] 　" .. action .. "「" .. target .. "」→ " .. tostring(w))
		local what = action .. "「" .. target .. "」"
		if not (w and w:sub(1, #head) == head and (tail == "" or w:sub(-#tail) == tail)) then
			bad[#bad + 1] = what .. "回報：" .. tostring(w)
		end
		for _, it in ipairs(held) do
			if T.count(st, it.name) ~= it.count then
				bad[#bad + 1] = what .. "動了身上的" .. island_actors.item_zh(it.name)
			end
		end
		if core.get_node(ripe).name ~= "island_farm:rice_4" then
			bad[#bad + 1] = what .. "收了田裡的稻子"
			core.set_node(ripe, { name = "island_farm:rice_4" })
			core.get_meta(ripe):set_int("last", math.floor(island_clock.now() / 86400))
		end
		if core.get_node(tree).name ~= "island_nodes:tree" then
			bad[#bad + 1] = what .. "砍了樹"
		end
		if vector.distance(st.obj:get_pos(), start) > 1 then
			bad[#bad + 1] = what .. "走開了"
		end
		-- 下一條從同一個樣子開始
		st.act, st.queue, st.held = { kind = "idle" }, nil, table.copy(held)
		st.obj:set_pos(start)
	end
	local NOT = "，可是它不是"
	-- ③ 在場、但不是這一類
	refused("eat", "月桃", "月桃在", NOT .. "能直接吃的東西，沒吃")
	refused("start_fire", "月桃", "月桃在", NOT .. "柴（枝柴或竹竿），沒生火")
	refused("sow", "月桃", "月桃在", NOT .. "能種進田裡的種子，沒種")
	refused("drink", "月桃", "月桃在", NOT .. "水或裝著水的容器，沒喝到")
	refused("fill_waterskin", "月桃", "月桃在", NOT .. "裝水的容器，沒裝水")
	refused("cook_rice", "月桃", "月桃在", NOT .. "米，沒煮")
	refused("harvest", "月桃", "月桃在", NOT .. "田裡種的作物，沒有東西可收")
	refused("pick_up", "月桃", "月桃在", NOT .. "擺在地上或貨箱裡的東西，沒拿到")
	-- ④ 一樣叫得出名字的東西也沒有
	refused("eat", "早餐", "身上沒有那樣東西", "")
	refused("start_fire", "早餐", "身上沒有那樣東西", "")
	refused("sow", "早餐", "身上沒有那樣東西", "")
	refused("drink", "早餐", "身上和附近都沒有那樣東西", "")
	refused("fill_waterskin", "早餐", "身上沒有那樣東西", "")
	refused("cook_rice", "早餐", "身上沒有那樣東西", "")
	refused("harvest", "早餐", "附近沒看到那樣東西", "")
	refused("chop_tree", "早餐", "附近沒看到那樣東西", "")
	refused("attack", "早餐", "認不出要打的是誰、是什麼，沒動手", "")
	refused("pick_up", "早餐", "這附近沒看到早餐", "")
	T.check(#bad == 0, table.concat(bad, "｜"))

	-- ① 沒寫、或只寫了順帶的場所（「流水」「田」）、喝水的「水」：照預設
	st.crate = nil
	T.eq(T.intent(st, { action = "eat", target = "" }, 60), "吃了一餐飯", "沒寫：熟的先")
	T.check(T.intent(st, { action = "drink", target = "水" }, 30):find("喝", 1, true), "喝水的「水」不算指名")
	T.check(T.intent(st, { action = "fill_waterskin", target = "流水" }, 30) ~= "身上沒有那樣東西", "裝水寫「流水」＝順帶講到的場所")
	T.remove(st)
	island_animals.remove(crab)
	core.remove_node(ripe)
	core.remove_node(fire)
end)

-- SPEC §3.5.3「空手起步的鏈」：不靠船上的鐵器與火石，也有柴、有石器、有火
case("空手起步：什麼都沒有的人撿枯枝、打石、削木柄、削火鑽、鑽木取火、綁石斧、砍倒一棵樹", function()
	local g = T.flat(380, -300, 12)
	-- 兩棵樹（各三格高）、兩叢月桃、一格碎石地
	local function tree(base)
		for dy = 0, 2 do
			core.set_node(vector.offset(base, 0, dy, 0), { name = "island_nodes:tree" })
		end
		core.set_node(vector.offset(base, 0, 3, 0), { name = "island_nodes:leaves" })
		return base
	end
	local t1, t2 = tree(vector.offset(g, 3, 0, 0)), tree(vector.offset(g, 5, 0, 3))
	local bushes = {}
	for dx = -10, -2 do
		for dz = -4, -2 do
			local p = vector.offset(g, dx, 0, dz)
			local _, id = island_items.bush_species(p)
			if id == "alpinia" and #bushes < 2 then
				bushes[#bushes + 1] = p
				core.set_node(p, { name = "island_nodes:bush" })
			end
		end
	end
	T.eq(#bushes, 2, "附近有兩格算出來是月桃")
	core.set_node(vector.offset(g, 0, 0, 6), { name = "island_nodes:gravel" })
	island_weather.force = { rate = 0, temp = 25, wind = 2, dry_days = 5 } -- 連著幾天沒下雨

	local st = T.actor(g, {})
	T.sleep(1)
	local DW, DRILL = island_items.DEADWOOD.item, "island_items:fire_drill"
	T.eq(T.intent(st, { action = "start_fire" }), "身上沒有取得了火的東西，生不了火", "空手生不了火")
	T.eq(T.intent(st, { action = "chop_tree" }), "手上沒有斧頭，砍不了樹", "空手砍不了樹")

	-- 1 撿枯枝：不必有工具；同一棵樹撿過就沒有了
	T.eq(T.intent(st, { action = "gather", target = "枯枝" }, 90), "在樹下撿了枯枝 4 把", "樹下撿枯枝")
	T.eq(T.count(st, DW), 4, "枯枝在身上")
	-- 2、3 撿石塊、敲出尖石
	T.eq(T.intent(st, { action = "gather", target = "石塊" }, 90), "撿了石塊 2 塊", "撿石塊")
	T.eq(T.intent(st, { action = "craft", target = "尖石" }, 150), "做好了：打石", "敲出尖石")
	-- 4 用尖石削木柄：枯枝×2；尖石削要花刀的 WORK_X 倍
	local x = island_items.work_x("island_items:sharp_stone")
	T.check(x > 1, "尖石比刀慢")
	island_actors.apply_intent(st, { action = "craft", target = "木柄" })
	T.eq(st.act.kind, "busy", "沒有刀，尖石也削得了木柄：" .. tostring(st.wake))
	T.check(math.abs(st.act.left - 30 * x * 60) < 30, "削木柄的時間＝刀的 " .. x .. " 倍（" .. st.act.left .. " 秒）")
	T.wait(function() return st.act.kind == "idle" end, 200, "削木柄")
	T.eq(st.wake, "做好了：木柄", "木柄削好了")
	T.eq(T.count(st, DW), 2, "用掉兩把枯枝")
	-- 5 削火鑽：枯枝×2
	T.eq(T.intent(st, { action = "craft", target = "火鑽" }, 150), "做好了：火鑽", "火鑽削好了")
	T.eq(T.count(st, DRILL), 1, "火鑽在身上")
	T.eq(T.count(st, DW), 0, "枯枝用完了")

	-- 沒有火絨、沒有柴：各自照實講
	T.eq(T.intent(st, { action = "start_fire" }), "手邊沒有火絨（" .. island_items.tinder_names() .. "），生不了火", "沒有火絨")
	T.check(T.intent(st, { action = "gather", target = "月桃" }, 90):find("纖維 3", 1, true), "採月桃")
	T.check(T.intent(st, { action = "gather", target = "月桃" }, 90):find("纖維 3", 1, true), "另一叢月桃")
	T.eq(T.intent(st, { action = "start_fire" }), "手邊沒有柴（" .. island_items.fuel_names("、", "或") .. "）", "沒有柴")
	T.eq(T.intent(st, { action = "gather", target = "枯枝" }, 90), "在樹下撿了枯枝 4 把", "到另一棵樹下再撿")

	-- 淋著雨：鑽不出火，火鑽照耗一次，柴和火絨還在
	local ig
	for _, i in ipairs(island_items.IGNITERS) do
		ig = i.item == DRILL and i or ig
	end
	island_weather.force.rate = 10
	T.eq(T.intent(st, { action = "start_fire" }, 90), ig.fail_rain, "淋著雨鑽不出火")
	T.eq(T.count(st, DW), 4, "柴還在")
	T.eq(T.count(st, "island_items:fiber"), 6, "火絨還在")
	island_weather.force.rate = 0
	-- 7 鑽木取火：天乾時不一定一次就成（固定種子的亂數），試到成為止
	local tries, said = 1, nil
	for _ = 1, 15 do
		said = T.intent(st, { action = "start_fire" }, 90)
		tries = tries + 1
		if said == "火生起來了" then
			break
		end
		T.eq(said, ig.fail, "沒鑽出火的回報")
	end
	T.eq(said, "火生起來了", "鑽木取火生起來了（試了 " .. (tries - 1) .. " 次）")
	T.check(core.find_node_near(g, 4, { "group:fire" }), "身邊有一堆燒著的火")
	T.eq(T.count(st, DW), 3, "用掉一把枯枝")
	T.eq(T.count(st, "island_items:fiber"), 5, "用掉一份火絨")
	for _, it in ipairs(st.held) do
		if it.name == DRILL then
			T.eq(it.used, tries, "火鑽試一次耗一次，沒鑽出火的也算")
		end
	end

	-- 引火：身邊有燒著的火，再生一堆不耗火鑽、不用火絨，只用掉柴；火沒了就又要火鑽
	island_actors.apply_intent(st, { action = "start_fire" })
	T.check(st.act.kind == "busy" and st.act.left == 5 * 60, "用身邊的火引火：5 分鐘（" .. tostring(st.wake) .. "）")
	T.wait(function() return st.act.kind == "idle" end, 60, "引火")
	T.eq(st.wake, "火生起來了", "從燒著的火引出另一堆")
	T.eq(T.count(st, DW), 2, "只用掉一把枯枝")
	T.eq(T.count(st, "island_items:fiber"), 5, "火絨沒動")
	for _, it in ipairs(st.held) do
		if it.name == DRILL then
			T.eq(it.used, tries, "火鑽沒有多耗")
		end
	end
	T.eq(#core.find_nodes_in_area(vector.offset(g, -4, -1, -4), vector.offset(g, 4, 2, 4), { "group:fire" }), 2, "現在有兩堆火")
	-- 這條鏈做下來是大半天的工，中途沒吃沒喝；後面量的是工時，換一副不渴不累的身體，免得累了變慢
	st.body = island_body.new(60, 30)
	-- 8–10 搓繩、綁石斧
	T.eq(T.intent(st, { action = "craft", target = "搓繩" }, 120), "做好了：搓繩", "搓繩")
	T.eq(T.intent(st, { action = "craft", target = "石斧" }, 120), "做好了：石斧", "木柄、尖石、繩子綁成石斧")
	-- 11 砍樹：石斧砍得倒，時間是鐵斧的 WORK_X 倍
	local ax = island_items.work_x("island_items:stone_axe")
	island_actors.apply_intent(st, { action = "chop_tree", target = ("樹#%d,%d"):format(t1.x, t1.z) })
	T.wait(function() return st.act.kind == "chop" or st.act.kind == "idle" end, 30, "走到樹旁")
	T.eq(st.act.kind, "chop", "開始砍：" .. tostring(st.wake))
	T.check(math.abs(st.act.total - 3 * 864 * ax) < 1, "石斧砍三格高的樹＝鐵斧的 " .. ax .. " 倍時間（" .. st.act.total .. " 秒）")
	T.wait(function() return st.act.kind == "idle" end, 400, "砍樹")
	T.eq(st.wake, "樹倒了，東西散落在地上", "石斧把樹砍倒了")
	T.eq(core.get_node(t1).name, "air", "樹不在了")
	T.check(t2, "另一棵還在")
	core.log("action", ("[selftest] 　空手起步：鑽木取火試了 %d 次（含淋雨那一次）"):format(tries))

	island_weather.force = nil
	T.remove(st)
end)
