-- 生產鏈（SPEC §3.5 農耕、§4.3 捕魚／D33）。

local T = island_selftest.T

-- 這一組的案例一律從正午開始：看多遠照引擎的時刻算（SPEC §4.2），而引擎的時刻接著上一個案例走——
-- 不固定的話，幾公尺外的月桃、地上的竹竿看不看得到，就看前面的案例跑了多久（整組跑時天黑了、單獨跑時沒事）。
-- 要夜裡的案例自己再撥
local function case(name, fn)
	island_selftest.case(name, function(...)
		core.set_timeofday(0.5)
		return fn(...)
	end)
end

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

	-- 指名吃刺莓：不會先去拿排在前面的熟飯
	local before = st.body.reserve
	T.eq(T.intent(st, { action = "eat", target = "刺莓" }), "吃了一把刺莓", "吃指名的")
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
	-- 海邊那一帶：立一棵椰子樹（是哪一種樹看方塊，不看長在哪裡）。
	-- 平台要比採集看得到的範圍（20 公尺）大：這一帶天然就長椰子樹，平台外那幾棵還在視線裡的話，
	-- 摘完自己種的這棵、再說摘椰子，會走去摘天然的那一棵
	local g = T.flat(440, -60, 22)
	T.set_day(1)
	-- 看多遠照引擎的時刻算：傍晚、夜裡看不到九公尺外的月桃。不固定在正午的話，
	-- 這個案例過不過就看前面的案例跑了多久（構件工時調長後曾經這樣失敗一次）
	core.set_timeofday(0.5)
	local base = vector.offset(g, 5, 1, 2)
	island_nodes.place_tree(vector.offset(base, 0, -1, 0), "coconut", 4)
	local bush = vector.offset(g, -5, 1, -2)
	core.set_node(bush, { name = "island_nodes:bush_alpinia" })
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
	-- 椰子樹在遠一點、欖仁樹（登島的四月不結果）在近一點：指名砍椰子樹要去砍椰子樹，不是最近那棵
	island_nodes.place_tree(vector.offset(g, 7, 0, -8), "coconut", 4)
	island_nodes.place_tree(vector.offset(g, 0, 0, 3), "terminalia", 4)
	local bush = vector.offset(g, -6, 1, 7)
	core.set_node(bush, { name = "island_nodes:bush_alpinia" })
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
	T.eq(T.intent(st, { action = "fill_waterskin" }, 30), "身上沒有空的" .. island_items.water_container_names("、"), "沒指名：照原本的回報")
	st.held = kept
	-- 拿取：長著的灌叢不是擺著的東西；真的沒有的照舊講沒看到
	says({ action = "pick_up", target = "月桃" }, "月桃在", "，可是它不是擺在地上或貨箱裡的東西，沒拿到", "撿月桃")
	T.eq(T.intent(st, { action = "pick_up", target = "斧頭" }, 30), "這附近沒看到斧頭", "不在場：照原本的回報")
	-- 吃：身上的米不是能直接吃的；樹上結的椰子講它結在哪
	T.eq(T.intent(st, { action = "eat", target = "米" }, 30), "米（一斤裝）在身上，可是它不是能直接吃的東西，沒吃", "吃生米")
	says({ action = "eat", target = "椰子" }, "身上沒有椰子；椰子結在", "的椰子樹上", "吃還在樹上的椰子")
	-- 採集：不結果的季節、剛摘過，都承認樹在那裡；不是草木的東西照實講
	says({ action = "gather", target = "欖仁樹" }, "欖仁樹在", "，上面現在沒有採得到的東西", "四月的欖仁樹")
	T.eq(T.intent(st, { action = "gather", target = "鐵鍋" }, 30), "鐵鍋在身上，可是它不是" .. island_actors.ACTS_ON.gather.on .. "，沒有東西可採", "採身上的鍋")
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
	-- 是哪一種寫在方塊上（island_nodes/plants.lua），直接種一叢月桃、一棵樟樹
	local bush = vector.offset(g, -7, 1, 7)
	core.set_node(bush, { name = "island_nodes:bush_alpinia" })
	local tree = vector.offset(g, 5, 1, -3)
	island_nodes.place_tree(vector.offset(tree, 0, -1, 0), "camphor", 4)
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
		if core.get_item_group(core.get_node(tree).name, "tree") == 0 then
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
	refused("start_fire", "月桃", "月桃在", NOT .. island_actors.ACTS_ON.start_fire.on .. "，沒生火")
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
		island_nodes.place_tree(vector.offset(base, 0, -1, 0), "camphor", 3)
		return base
	end
	local t1, t2 = tree(vector.offset(g, 3, 0, 0)), tree(vector.offset(g, 5, 0, 3))
	local bushes = { vector.offset(g, -5, 0, -3), vector.offset(g, -3, 0, -3) }
	for _, p in ipairs(bushes) do
		core.set_node(p, { name = "island_nodes:bush_alpinia" })
	end
	core.set_node(vector.offset(g, 0, 0, 6), { name = "island_nodes:gravel" })
	island_weather.force = { rate = 0, temp = 25, wind = 2, dry_days = 5 } -- 連著幾天沒下雨
	-- 這條鏈做下來是大半天的工，做著做著天就黑了；看多遠照引擎的時刻算，天黑了幾公尺外的月桃、樹就看不到。
	-- 這裡量的是工序，不是天色：每一段要靠眼睛找東西之前，把時刻撥回正午
	local function noon()
		core.set_timeofday(0.5)
	end
	noon()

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
	noon()
	T.check(T.intent(st, { action = "gather", target = "月桃" }, 90):find("纖維 3", 1, true), "採月桃")
	T.check(T.intent(st, { action = "gather", target = "月桃" }, 90):find("纖維 3", 1, true), "另一叢月桃")
	T.eq(T.intent(st, { action = "start_fire" }), "手邊沒有柴（" .. island_items.fuel_names("、", "或") .. "）", "沒有柴")
	noon()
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
	-- 火生在人站的地方旁邊那一格；人這時在最後撿枯枝的那棵樹下，不在平台中心
	local here = st.obj:get_pos()
	T.check(core.find_node_near(here, 2, { "group:fire" }), "身邊有一堆燒著的火")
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
	T.eq(#core.find_nodes_in_area(vector.offset(here, -3, -1, -3), vector.offset(here, 3, 2, 3), { "group:fire" }), 2, "現在有兩堆火")
	-- 這條鏈做下來是大半天的工，中途沒吃沒喝；後面量的是工時，換一副不渴不累的身體，免得累了變慢
	st.body = island_body.new(60, 30)
	-- 8–10 搓繩、綁石斧
	T.eq(T.intent(st, { action = "craft", target = "搓繩" }, 120), "做好了：搓繩", "搓繩")
	T.eq(T.intent(st, { action = "craft", target = "石斧" }, 120), "做好了：石斧", "木柄、尖石、繩子綁成石斧")
	-- 11 砍樹：石斧砍得倒，時間是鐵斧的 WORK_X 倍
	local ax = island_items.work_x("island_items:stone_axe")
	noon()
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

-- ------------------------------------------------------------------
-- 解體與屍體（SPEC §4.3 解體、§3.6 屍體）。後兩個案例會把世界時鐘往後撥幾十天，排在這一組最後
-- ------------------------------------------------------------------
local function seen(st)
	return table.concat(island_actors.snapshot(st)["看到"] or {}, "｜")
end

-- 在平台上放一隻、讓牠死，回傳牠的屍體（{ pos, rec, stage }）和死前算好的（體重, 肉的物品, 幾塊）
local function dead_animal(g, sp, dx, dz, cause)
	local le = island_animals.spawn_at(sp, vector.offset(g, dx, 0.5, dz), 1)
	T.check(le, sp .. " 放得上去")
	local kg, item, meat = island_animals.carcass_of(le, island_animals.SPECIES[sp])
	local t = island_clock.now()
	local at = le.object:get_pos()
	island_animals.die(le, island_animals.SPECIES[sp], cause or "被獵殺")
	-- 同一種、同一刻死的可能不只一隻（兩隻山羌）：要的是牠倒下的那個地方最近的那一具
	local best, bd
	for _, c in ipairs(island_carcass.near(g, 14)) do
		local d = vector.distance(c.pos, at)
		if c.rec.sp == sp and c.rec.t >= t and (not bd or d < bd) then
			best, bd = c, d
		end
	end
	if best then
		return best, kg, item, meat
	end
	error(sp .. " 死了沒有留下屍體")
end

local function clear_wild(g)
	for _, o in ipairs(core.get_objects_inside_radius(g, 60)) do
		local le = o:get_luaentity()
		if le and le._sp then
			island_animals.remove(le)
		end
	end
end

case("解體：要利器（尖石、刀都行）、一輪一輪做、兩個人的工加在一起、肉的總量跟原本一樣、獸皮一張；沒解完剩多少記在屍體上", function()
	core.set_timeofday(0.5)
	local g = T.flat(-260, -120, 14)
	clear_wild(g)
	local cfg = island_carcass.CFG
	local c, kg, item, meat = dead_animal(g, "boar", 2, 0)
	T.eq(island_carcass.total_min(c.rec), kg * cfg.min_per_kg, "工時照體重")
	T.check(island_carcass.total_min(c.rec) > cfg.round_min, "一頭山豬一輪解不完")
	local HIDE = "island_items:hide_medium"

	local a = T.actor(vector.offset(g, -2, 0, 0), {}, { name = "甲某" })
	T.sleep(1)
	T.check(seen(a):find("一具山豬的屍體（東，幾步外），還新鮮", 1, true), "快照看得到是什麼動物、新不新鮮：" .. seen(a))
	T.check(table.concat(island_actors.snapshot(a)["通則"] or {}, "｜"):find("動物的屍體：", 1, true), "附上屍體那一條通則")
	T.eq(T.intent(a, { action = "butcher", target = "山豬" }, 30), "手上沒有割得開皮肉的利器，山豬的屍體解不開", "徒手解不開山豬")
	T.eq(T.intent(a, { action = "butcher", target = "梅花鹿" }, 30), "附近沒看到梅花鹿的屍體", "指名的那一種沒有")
	a.held = { { name = "island_items:hoe", count = 1 } }
	T.eq(T.intent(a, { action = "butcher" }, 30), "手上沒有割得開皮肉的利器，山豬的屍體解不開", "鋤頭不是利器")
	T.eq(island_carcass.read(c.pos).done_min, 0, "沒做成就沒有進度")

	-- 尖石：做一輪
	a.held = { { name = "island_items:sharp_stone", count = 1 } }
	island_actors.apply_intent(a, { action = "butcher", target = "山豬的屍體" })
	T.wait(function() return a.act.kind == "work" end, 30, "走到屍體旁邊動手")
	T.eq(a.act.zh, "在解體山豬的屍體", "別人看到的是在解體")
	T.wait(function() return a.act.kind == "idle" end, 120, "做完一輪")
	local w = a.wake
	T.check(w:find("^解體了一陣山豬的屍體，得到中張獸皮×1、生豬肉×%d+；還沒解體完$"), "一輪的回報：" .. tostring(w))
	local rec = island_carcass.read(c.pos)
	T.eq(rec.done_min, cfg.round_min, "一輪的工記在屍體上")
	T.check(rec.skinned and rec.hide == nil, "皮剝下來了")
	T.eq(T.count(a, HIDE), 1, "獸皮一張到手")
	local got_a = T.count(a, item)
	T.check(got_a > 0 and got_a < meat, "割了一部分（" .. got_a .. "／" .. meat .. " 塊）")
	T.eq(rec.meat_left, meat - got_a, "還剩多少肉記在屍體上")
	T.check(seen(a):find("還新鮮，皮已經剝掉，肉割走了一部分", 1, true), "看得出被解過：" .. seen(a))

	-- 另一個人拿刀接著做：工加在一起，做滿就解完
	local b = T.actor(vector.offset(g, 2, 0, -2), { { name = "island_items:knife", count = 1 } }, { name = "乙某" })
	T.sleep(1)
	w = T.intent(b, { action = "butcher" }, 120)
	T.check(w:find("^把山豬的屍體解體完了，得到生豬肉×%d+、獸骨×8、筋×2、脂肪×%d+$"), "解完的回報（骨、筋、脂肪整具解完才到手）：" .. tostring(w))
	rec = island_carcass.read(c.pos)
	T.eq(rec.done_min, island_carcass.total_min(rec), "兩個人的工加起來剛好是全部")
	T.eq(rec.meat_left, 0, "肉割完了")
	-- 肉的總量：兩個人手上的加上落在腳邊的
	local total = got_a + T.count(b, item)
	for _, o in ipairs(core.get_objects_inside_radius(g, 14)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			local iname, cnt = island_items.parse_stack(le.itemstring)
			total = total + (iname == item and cnt or 0)
		end
	end
	T.eq(total, meat, "肉一共 " .. meat .. " 塊，跟原本打倒就掉的一樣")
	T.eq(T.count(a, HIDE) + T.count(b, HIDE), 1, "獸皮一頭一張")
	T.check(island_items.wear_frac("island_items:knife", b.held[1].used) > 0, "刀照工時磨損")
	T.eq(T.intent(b, { action = "butcher" }, 30), "山豬的屍體上的肉和皮都已經取完了", "取完了再解")
	T.check(seen(b):find("皮已經剝掉，肉已經割光", 1, true), "解完的樣子：" .. seen(b))
	-- 對象在場、但不是屍體
	local crab = island_animals.spawn_at("crab", vector.offset(g, 0, 0.5, 5), 1)
	T.sleep(1)
	w = T.intent(b, { action = "butcher", target = "椰子蟹" }, 30)
	T.check(w:find("^椰子蟹在") and w:find("，可是牠不是動物的屍體，沒動手$"), "活的動物不能解體：" .. tostring(w))
	island_animals.remove(crab)
	T.check(island_guide.lookup("解體"):find("butcher", 1, true), "通則查得到解體")
	T.check(island_guide.lookup("中張獸皮"), "通則有獸皮")
	T.remove(a)
	T.remove(b)
end)

case("小動物與扛屍體：雞整隻扛得走、算負重、放得下、徒手解得開；鹿太重扛不動；存檔接續；扛著的人死了屍體落在原地", function()
	core.set_timeofday(0.5)
	local g = T.flat(-220, -160, 14)
	clear_wild(g)
	local hen, hen_kg, hen_item, hen_meat = dead_animal(g, "chicken", 3, 0, "老死")
	dead_animal(g, "deer", -4, 0)
	local st = T.actor(g, {}, { name = "甲某" })
	T.sleep(1)
	T.eq(T.intent(st, { action = "pick_up", target = "梅花鹿的屍體" }, 30), "梅花鹿的屍體太重，扛不動", "一頭鹿超過負重")
	T.eq(T.intent(st, { action = "pick_up", target = "雞的屍體" }, 60), "把雞的屍體扛起來了", "雞整隻扛得走")
	T.check(st.carcass and st.carcass.sp == "chicken", "扛在身上")
	T.eq(island_carcass.read(hen.pos), nil, "原地那一具不在了")
	T.check(math.abs(island_actors.carried_kg(st) - hen_kg) < 1e-6, "重量算在身上（" .. hen_kg .. " 公斤）")
	local held = table.concat(island_actors.snapshot(st)["身上"], "｜")
	T.check(held:find("扛著雞的屍體（還新鮮）", 1, true), "身上欄看得到：" .. held)
	T.eq(T.intent(st, { action = "pick_up", target = "梅花鹿的屍體" }, 30), "身上已經扛著雞的屍體，沒辦法再扛一具", "一次一具")

	-- 存檔接續：扛著的那一具跟著人
	local saved = core.deserialize(core.serialize(island_actors.record(st)))
	island_actors.despawn(st)
	local back = island_actors.restore(saved)
	T.check(back, "放回來")
	T.sleep(1)
	T.check(back.carcass and back.carcass.sp == "chicken" and back.carcass.t == hen.rec.t, "讀檔後還扛著同一具")

	-- 走開再放下：屍體在新的地方
	back.obj:set_pos(vector.offset(g, 0, 0, 6))
	T.sleep(1)
	T.eq(T.intent(back, { action = "put_down", target = "屍體" }, 30), "把雞的屍體放下了", "放下")
	T.eq(back.carcass, nil, "身上沒有了")
	local put = island_carcass.near(vector.offset(g, 0, 0, 6), 2)[1]
	T.check(put and put.rec.sp == "chicken" and put.rec.t == hen.rec.t, "同一具放在腳邊，什麼時候死的照舊")
	T.eq(island_actors.carried_kg(back), 0, "身上輕了")

	-- 徒手解得開，沒有皮
	local w = T.intent(back, { action = "butcher", target = "雞" }, 120)
	T.eq(w, "把雞的屍體解體完了，得到生雞肉×" .. hen_meat .. "、羽毛×1", "徒手解雞")
	T.eq(T.count(back, hen_item), hen_meat, "雞肉到手")
	for _, h in ipairs(island_items.HIDES) do
		T.eq(T.count(back, h.item), 0, "雞沒有皮")
	end

	-- 解過的還是扛得走，輕了；扛著屍體的人死了：屍體落在原地
	T.eq(T.intent(back, { action = "pick_up", target = "雞" }, 60), "把雞的屍體扛起來了", "只寫動物的名字也認")
	T.check(island_actors.carcass_kg(back) < hen_kg, "割走的肉不算在屍體的重量裡")
	back.obj:set_pos(vector.offset(g, 6, 0, -6))
	T.sleep(1)
	local at = back.obj:get_pos()
	island_actors.die(back, "測試")
	T.sleep(1)
	local fell
	for _, x in ipairs(island_carcass.near(at, 3)) do
		fell = fell or (x.rec.sp == "chicken" and x.rec.t == hen.rec.t)
	end
	T.check(fell, "扛著的那一具落在他死的地方")
end)

case("屍體會腐敗：過一天發臭（割下來的是發臭的肉，吃了生病）、過三天腐爛解不了、過四十幾天只剩骨骸；快照照實講", function()
	core.set_timeofday(0.5)
	local g = T.flat(-180, -200, 14)
	clear_wild(g)
	local c1, _, item = dead_animal(g, "muntjac", 2, 0)
	local c2 = dead_animal(g, "muntjac", -2, 7) -- 遠一點那一具留到腐爛
	local st = T.actor(vector.offset(g, -2, 0, 0), { { name = "island_items:knife", count = 1 } }, { name = "甲某" })
	T.sleep(1)
	T.check(seen(st):find("一具山羌的屍體（東，幾步外），還新鮮", 1, true), "剛死：" .. seen(st))
	T.check(core.get_node(c1.pos).name:find("carcass_muntjac_fresh", 1, true), "畫面上是新鮮的樣子")

	-- 過一天：發臭
	island_clock.advance(86400)
	T.check(seen(st):find("一具山羌的屍體（東，幾步外），已經發臭", 1, true), "過一天：" .. seen(st))
	local spoiled = island_items.SPOILED[item]
	local w = T.intent(st, { action = "butcher", target = "山羌的屍體" }, 120)
	T.check(w:find("^把山羌的屍體解體完了，得到小張獸皮×1、發臭的生山羌肉×%d+、獸骨×8、筋×2、脂肪×%d+"), "發臭的屍體割下來的是發臭的肉：" .. tostring(w))
	T.check(T.count(st, spoiled) > 0 and T.count(st, item) == 0, "到手的是發臭的那一樣")
	-- 吃腐肉：生病是擲骰的（SPEC §4.1：染上→潛伏期→發病），發臭的肉吃一塊染上的機會比新鮮的生肉高得多（§3.5.1）
	local p_fresh, p_spoiled
	for _, f in ipairs(island_items.FOOD) do
		p_fresh = f.name == item and f.ill_p or p_fresh
		p_spoiled = f.name == spoiled and f.ill_p or p_spoiled
	end
	T.check(p_spoiled > p_fresh and p_spoiled >= 0.5, "發臭的比新鮮的容易吃出病（" .. p_spoiled .. " 對 " .. p_fresh .. "）")
	-- 骰子是固定種子的，哪一塊染上看這個人的編號；割下來的這幾塊吃完一定有一塊染上（全部沒染上的機會 < 0.1^塊數）
	local pieces = T.count(st, spoiled)
	T.check(pieces >= 3, "割下來的夠吃幾塊（" .. pieces .. "）")
	for _ = 1, pieces do
		T.eq(T.intent(st, { action = "eat", target = "發臭的生山羌肉" }, 60), "吃了一塊發臭的生山羌肉，又酸又臭", "吃得下去")
		if st.body.incubate_h > 0 then
			break
		end
	end
	T.check(st.body.incubate_h >= island_body.CFG.incubate_h[1], "吃出病來了：染上、進了潛伏期（" .. st.body.incubate_h .. " 小時）")
	T.check(not island_body.sick(st.body), "潛伏期裡還沒發病")
	-- 潛伏期滿就發病：把剩下的潛伏期撥到只剩一點點，等世界走到
	st.body.incubate_h = 0.01
	T.wait(function() return island_body.sick(st.body) end, 30, "潛伏期滿，發病")
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("身體發熱", 1, true), "身體的感覺講得出來")
	st.body.pathogen, st.body.sick_h = 0, 0 -- 後面還要撥四十幾天，別讓他病死

	-- 過三天：腐爛，解不了
	island_clock.advance(2 * 86400)
	T.check(seen(st):find("已經腐爛", 1, true), "過三天：" .. seen(st))
	T.eq(T.intent(st, { action = "butcher" }, 30), "山羌的屍體已經腐爛，割不出能用的肉和皮", "腐爛的解不了")
	T.eq(island_carcass.read(c2.pos).meat_left, c2.rec.meat_total, "沒取到東西")
	T.wait(function() return core.get_node(c2.pos).name:find("carcass_muntjac_decay", 1, true) end, 50, "畫面上的樣子換成腐爛")

	-- 過四十幾天：只剩骨骸
	island_clock.advance(40 * 86400)
	T.check(seen(st):find("一具山羌的骨骸（", 1, true), "過四十幾天：" .. seen(st))
	T.eq(T.intent(st, { action = "butcher" }, 30), "山羌的骨骸上沒有肉和皮可取", "骨骸")
	T.wait(function() return core.get_node(c2.pos).name:find("carcass_muntjac_bones", 1, true) end, 50, "畫面上的樣子換成白骨")
	T.remove(st)
end)

case("皮骨角（SPEC §3.5.3）：獸皮刮成生皮、鞣成皮革要在火邊；皮革縫成水囊就是裝水的容器；骨頭磨針、錐、魚鉤；鹿角在鍋裡煎成膠", function()
	local p = T.flat(262, 150)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	-- 解體表的每一種動物都是真的物種
	for sp in pairs(island_items.ANIMAL_PARTS) do
		T.check(island_animals.SPECIES[sp], "解體表的動物是物種表裡的：" .. sp)
	end
	local st = T.actor(p, {
		{ name = "island_items:knife", count = 1 }, { name = "island_items:bone", count = 3 },
		{ name = "island_items:leather", count = 1 }, { name = "island_items:sinew", count = 1 },
		{ name = "island_items:fat", count = 2 },
	})
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "骨錐" }, 90), "做好了：骨錐", "刀削骨錐")
	T.eq(T.intent(st, { action = "craft", target = "骨針" }, 120), "做好了：骨針", "骨針")
	T.eq(T.count(st, "island_items:bone_needle"), 3, "一根骨頭磨三根針")
	T.eq(T.intent(st, { action = "craft", target = "魚鉤" }, 120), "做好了：骨魚鉤", "魚鉤")
	-- 皮囊：刀也扎得了孔，但身上有骨錐時拿哪一件照磨損的規則；縫好就是空水囊
	T.eq(T.intent(st, { action = "craft", target = "皮囊" }, 150), "做好了：皮囊", "皮革縫成水囊")
	T.eq(T.count(st, "island_items:leather"), 0, "皮革用掉了")
	T.eq(T.count(st, "island_items:waterskin_empty"), 1, "做出來的是空水囊（裝水的容器）")
	T.remove(st)

	-- 煎膠：要空鍋、要在火邊
	st = T.actor(p, { { name = "island_items:antler", count = 2 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "煎膠" }, 30), "沒有趁手的工具，做不了", "沒有鍋")
	st.held[#st.held + 1] = { name = "island_items:iron_pot", count = 1 }
	T.eq(T.intent(st, { action = "craft", target = "煎膠" }, 30), "這裡做不了——附近要有燒著的火", "沒有火")
	local fire = vector.offset(p, 1, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	T.eq(T.intent(st, { action = "craft", target = "煎膠" }, 200), "做好了：煎膠", "兩支鹿角煎成一塊膠")
	T.eq(T.count(st, "island_items:antler"), 0, "角用掉了")
	T.eq(T.count(st, "island_items:iron_pot"), 1, "鍋還在")
	T.remove(st)

	-- 刮皮、鞣皮：獸皮認的是小、中、大張（hide 群組）；中張刮得三張生皮
	st = T.actor(p, { { name = "island_items:hide_medium", count = 1 }, { name = "island_items:sharp_stone", count = 1 },
		{ name = "island_items:fat", count = 1 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "刮皮" }, 1200), "做好了：刮皮", "尖石刮皮")
	T.eq(T.count(st, "island_items:rawhide"), 3, "中張獸皮刮出三張生皮")
	T.eq(T.intent(st, { action = "craft", target = "鞣皮" }, 400), "做好了：鞣皮", "在火邊鞣皮、燻皮")
	T.eq(T.count(st, "island_items:leather"), 1, "一張生皮鞣成一張皮革")
	T.remove(st)
	core.remove_node(fire)
	island_weather.force = nil
end)

case("苧麻（SPEC §3.5.2）：種宿根、旱季不枯、割了從頭再長、分株得宿根；織布條要在織布機旁邊", function()
	-- 5 月下旬下種（雨季開始），近水的一格一定長得到
	T.set_day(45)
	local p = T.flat(300, 200)
	local st = T.actor(p, { { name = "island_items:hoe", count = 1 }, { name = "island_items:ramie_root", count = 3 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "till" }, 120), "把身邊這一塊地翻鬆、整成田了", "整地")
	T.eq(T.intent(st, { action = "sow", target = "苧麻宿根" }, 60), "把一把苧麻宿根種進田裡了", "種宿根")
	T.eq(T.count(st, "island_items:ramie_root"), 2, "用掉一把")
	local crops = core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:crop" })
	T.eq(#crops, island_farm.CROPS.ramie.m2_per_seed, "一把種 2 格")
	-- 旁邊放淡水：天天都長
	core.set_node(vector.offset(crops[1], 1, -1, 0), { name = "island_nodes:water_source" })
	island_clock.advance(70 * DAY)
	local ripe = island_farm.inspect(crops[1])
	T.eq(ripe.node, "island_farm:ramie_4", "近水 70 天：長到能割（生長 " .. ripe.growth .. " 天）")
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("基部轉成黃褐色", 1, true), "快照看得到長成的樣子：" .. snap)
	T.eq(T.intent(st, { action = "harvest", target = "苧麻" }, 60), "把身邊熟了的苧麻收下來了", "割苧麻")
	T.eq(core.get_node(crops[1]).name, "island_farm:ramie_1", "割過的那格根還在，從新芽再長")
	-- 一格 0.2 捆、0.1 把宿根：零頭累積成整份才入手
	T.check((st.harvest_frac["island_items:ramie_stem"] or 0) > 0, "割到苧麻莖的零頭")
	T.check((st.harvest_frac["island_items:ramie_root"] or 0) > 0, "分株得到宿根的零頭")
	-- 旱季：沒水的那一格不長、也不枯
	core.remove_node(vector.offset(crops[1], 1, -1, 0))
	T.set_day(235)
	island_clock.advance(90 * DAY)
	local dry = island_farm.inspect(crops[2])
	T.check(dry.node ~= "island_farm:crop_dead", "旱季 90 天沒水：苧麻沒有枯死（" .. dry.node .. "）")

	T.remove(st)

	-- 織布條：沒有織布機做不了；擺了織布機就織得成
	st = T.actor(T.flat(330, 220), { { name = "island_items:thread", count = 2 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "織布條" }, 30), "這裡做不了——附近要有織布機", "沒有織布機")
	st.held = { { name = "island_nodes:loom", count = 1 }, { name = "island_items:thread", count = 2 } }
	T.eq(T.intent(st, { action = "place", target = "織布機 北邊" }, 30), "把織布機安好了", "擺織布機")
	T.eq(T.intent(st, { action = "craft", target = "織布" }, 200), "做好了：織布條", "在織布機旁邊織一幅布條")
	T.eq(T.count(st, "island_items:cloth_strip"), 1, "布條在身上")
	T.eq(T.count(st, "island_items:thread"), 0, "用掉兩團線")
	T.remove(st)
end)

-- 地上 pos 附近 r 公尺內某一種掉落物有幾個
local function on_ground(pos, itemname, r)
	local n = 0
	for _, o in ipairs(core.get_objects_inside_radius(pos, r or 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring:match("^(%S+)") == itemname then
			n = n + (tonumber(le.itemstring:match("%s(%d+)$")) or 1)
		end
	end
	return n
end

case("鹽：海邊生火架空鍋煎海水得粗鹽；沒火、火邊沒海水煎不成；船上的鹽、粗鹽都能醃魚醃肉；鹹魚烤得熟", function()
	local SALT, CRUDE = "island_items:salt", "island_items:salt_crude"
	local g = T.flat(-320, 200, 8)
	island_weather.force = { rate = 0, temp = 25, wind = 2 }
	local st = T.actor(g, { { name = "island_items:iron_pot", count = 1 }, { name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:branches", count = 6 }, { name = "island_items:fish_raw", count = 4 },
		{ name = "island_items:venison_raw", count = 5 }, { name = SALT, count = 1 } }, { weight = 120 })
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "煎鹽" }, 40), "這裡做不了——附近要有燒著的火", "沒有火")
	T.eq(T.intent(st, { action = "start_fire" }, 40), "火生起來了", "生火")
	T.eq(T.intent(st, { action = "craft", target = "煎鹽" }, 40), "這裡做不了——身邊要有海水（火生在海邊，就地舀海水）",
		"火邊沒有海水：不替人去找海")
	-- 把身邊那一排換成海水（等於火生在海邊）
	local base = vector.round(st.obj:get_pos())
	for dz = -1, 1 do
		core.set_node(vector.offset(base, 2, -1, dz), { name = "island_nodes:sea_water_source" })
	end
	T.eq(T.intent(st, { action = "craft", target = "煮鹽" }, 700), "做好了：煎鹽", "在海邊火邊用鐵鍋煎鹽（平常的叫法也認）")
	T.eq(T.count(st, CRUDE), 1, "煎出一斤粗鹽")
	T.eq(T.count(st, "island_items:branches"), 6 - 1 - 3, "生火一根、煎鹽一路添三根柴")
	T.eq(T.count(st, "island_items:iron_pot"), 1, "鍋還在")
	local r = island_actors.craft_recipe("煎鹽")
	T.check(r.mins >= 14 * 60 and r.mins <= 15 * 60, "一斤要煎十四個多小時（約 17 公升海水）：" .. r.mins)
	-- 醃：船上的鹽先用，沒了用粗鹽
	T.eq(T.intent(st, { action = "craft", target = "醃魚" }, 60), "做好了：醃魚", "一斤鹽醃四斤魚")
	T.eq(T.count(st, "island_items:fish_salted"), 4, "四斤鹹魚")
	T.eq(T.count(st, "island_items:fish_raw"), 0, "生魚用掉了")
	T.eq(T.count(st, SALT), 0, "用的是船上的鹽")
	T.eq(T.intent(st, { action = "craft", target = "醃鹿肉" }, 60), "做好了：醃鹿肉", "粗鹽也能醃")
	T.eq(T.count(st, "island_items:venison_salted"), 5, "一斤鹽醃五塊鹿肉（鹽比肉約 1:4）")
	T.eq(T.count(st, CRUDE), 0, "粗鹽用掉了")
	-- 煎了十幾個小時，原來那堆火早燒完了：再生一堆烤鹹魚
	T.eq(T.intent(st, { action = "start_fire" }, 40), "火生起來了", "再生一堆火")
	T.eq(T.intent(st, { action = "craft", target = "烤鹹魚" }, 60), "做好了：烤鹹魚", "鹹魚烤得熟")
	T.eq(T.count(st, "island_items:fish_cooked"), 1, "烤好的是一條烤魚")
	island_weather.force = nil
	T.check(island_guide.lookup("粗鹽"):find("煎鹽", 1, true), "通則查得到粗鹽怎麼來")
	T.check(island_guide.lookup("煎鹽"):find("海水", 1, true), "通則講得出煎鹽要在海水邊")
	T.check(island_guide.lookup("鹹魚"):find("醃魚", 1, true), "通則查得到鹹魚怎麼醃")
	T.remove(st)
end)

case("石灰：沙灘撿貝殼、珊瑚石；跟柴堆起來點著就自己燒，燒完原地留下石灰；露天被雨澆熄留下原來的殼；石灰拌土夯三合土牆", function()
	local SHELL, CORAL, LIME = "island_items:shell", "island_items:coral_stone", "island_items:lime"
	local HEAP = "island_nodes:lime_heap"
	local g = T.flat(-200, 330, 10)
	island_weather.force = { rate = 0, temp = 25, wind = 2 }
	-- 東邊是浪打得到的沙灘，再過去是海
	for dz = -4, 4 do
		for dx = 3, 5 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = "island_nodes:sand" })
		end
		for dx = 6, 8 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = "island_nodes:sea_water_source" })
		end
	end
	local st = T.actor(g, { { name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 6 },
		{ name = "island_items:rammer", count = 1 } }, { weight = 120 })
	T.sleep(1)
	T.eq(T.intent(st, { action = "gather", target = "貝殼" }, 90), "在沙灘上撿了貝殼 6 斤", "沙灘上撿貝殼")
	T.eq(T.intent(st, { action = "gather", target = "蚵殼" }, 90), "在沙灘上撿了貝殼 6 斤", "叫蚵殼也認")
	T.eq(T.intent(st, { action = "gather", target = "珊瑚石" }, 90), "在沙灘上撿了珊瑚石 2 塊", "沙灘上撿珊瑚石")
	T.eq(T.intent(st, { action = "gather", target = "珊瑚石" }, 90), "在沙灘上撿了珊瑚石 2 塊", "再撿兩塊")
	T.eq(T.count(st, SHELL), 12, "十二斤貝殼")
	-- 回到草地上（沙灘離海太近，草地才好堆）
	T.intent(st, { action = "move", target = "西邊幾步" }, 30)
	local base = vector.round(st.obj:get_pos())
	local north, south = vector.offset(base, 0, 0, -1), vector.offset(base, 0, 0, 1)
	T.eq(T.intent(st, { action = "craft", target = "燒石灰" }, 40), "要說清楚擺哪邊（北、南、東、西，或上面）", "要講堆在哪")
	T.eq(T.intent(st, { action = "craft", target = "燒石灰 北邊" }, 90), "做好了：燒石灰，就立在那裡", "貝殼和柴堆起來點著")
	T.eq(core.get_node(north).name, HEAP, "北邊是燒著的石灰堆")
	T.eq(T.count(st, SHELL), 2, "用了十斤貝殼")
	T.eq(T.count(st, "island_items:branches"), 3, "用了三根柴")
	T.check(island_core.fires.is_fire(HEAP), "石灰堆是火（遠處看得到火光和煙、會被雨澆熄）")
	local txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("石灰堆", 1, true), "近看得出是石灰堆：" .. txt)
	T.check(core.get_meta(north):get_float("burn_s") == 30 * 3600, "要燒三十個小時")
	-- 燒完：原地留下石灰
	core.get_meta(north):set_float("out_at", island_clock.now()) -- 快轉到燒完的時刻
	T.wait(function() return core.get_node(north).name == "air" end, 10, "燒完石灰堆就沒了")
	T.eq(on_ground(north, LIME, 1.5), 7, "原地留下七斤石灰（六公斤殼燒成熟石灰約 4.2 公斤）")
	T.eq(on_ground(north, "island_items:charred_wood", 1.5), 0, "柴跟殼一起燒光，不剩殘柴")
	-- 貝殼不夠一堆：用珊瑚石；露天下雨澆熄，殼沒燒透
	T.eq(T.intent(st, { action = "craft", target = "燒石灰 南邊" }, 90), "做好了：燒石灰，就立在那裡", "珊瑚石也堆得成")
	T.eq(core.get_node(south).name, HEAP, "南邊是燒著的石灰堆")
	T.eq(T.count(st, CORAL), 1, "用了三塊珊瑚石")
	island_weather.force = { rate = 10, temp = 25, wind = 2 }
	T.wait(function() return core.get_node(south).name == "air" end, 15, "露天下雨，石灰堆被澆熄")
	T.eq(on_ground(south, CORAL, 1.5), 3, "殼沒燒透：留下原來的三塊珊瑚石")
	T.eq(on_ground(south, LIME, 1.5), 0, "沒有石灰")
	island_weather.force = { rate = 0, temp = 25, wind = 2 }
	-- 三合土牆：三擔土拌十斤石灰夯起來
	T.intent(st, { action = "pick_up", target = "石灰" }, 30)
	T.eq(T.count(st, LIME), 7, "撿起七斤石灰")
	-- 撿東西會走到東西旁邊：人現在不在原來那一格了，「西邊」從他現在站的地方算
	base = vector.round(st.obj:get_pos())
	core.add_item(base, "island_items:dirt_pile 3")
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "三合土牆 西邊" }, 60), "材料不夠，缺石灰", "石灰不夠十斤")
	island_actors.add_to_held(st, LIME, 3)
	T.eq(T.intent(st, { action = "craft", target = "三合土牆 西邊" }, 120), "做好了：三合土牆，就立在那裡", "夯三合土牆")
	T.eq(core.get_node(vector.offset(base, -1, 0, 0)).name, "island_nodes:lime_earth_wall", "西邊是三合土牆")
	T.eq(T.count(st, LIME), 0, "十斤石灰用掉了")
	island_weather.force = nil
	for _, name in ipairs({ "貝殼", "珊瑚石", "石灰", "三合土牆", "石灰堆" }) do
		T.check(island_guide.lookup(name), "通則查得到" .. name)
	end
	T.check(island_guide.lookup("石灰堆"):find("30 個小時", 1, true), "通則講得出要燒多久")
	T.remove(st)
end)

-- ------------------------------------------------------------------
-- 2027-01-01 清單定案的食物與作物（SPEC §3.5.2 新作物、§3.5.1「食物」「放著等的加工」）
-- ------------------------------------------------------------------

-- 在 p（T.flat 回傳的站立座標；田土是它下面那一格）四周整田、種下 crop，回傳種下的格子（作物那一格）。靠著水的田才不受雨量影響：這裡直接把水桶灌滿，
-- 用 keep_wet 每次補算前再灌（測的是溫度、抽薹、副產物，不是水）
local function plant(p, crop, n)
	local cells = {}
	for dx = -3, 3 do
		for dz = -3, 3 do
			local g = { x = p.x + dx, y = p.y - 1, z = p.z + dz }
			if #cells < n and island_farm.can_till(g) and island_farm.till(g) and island_farm.sow(g, crop) then
				cells[#cells + 1] = vector.offset(g, 0, 1, 0)
			end
		end
	end
	T.eq(#cells, n, "種下 " .. n .. " 格" .. crop)
	return cells
end
-- 一天一天推，天天把水補滿（補算是逐日的，水桶只有 60 mm，一次撥太多天中間會渴）
local function grow_wet(cells, days)
	for _ = 1, days do
		for _, c in ipairs(cells) do
			if core.get_item_group(core.get_node(c).name, "crop") > 0 then
				core.get_meta(c):set_float("bucket", 60)
			end
		end
		island_clock.advance(DAY)
		for _, c in ipairs(cells) do
			island_farm.update(c)
		end
	end
end

case("新作物：作物表每一種（九種吃的加苧麻）每一欄都齊；種子、收成、副產物都是真的物品；通則查得到", function()
	local n = 0
	for id, c in pairs(island_farm.CROPS) do
		n = n + 1
		for _, k in ipairs({ "zh", "seed", "product", "days", "yield_per_m2", "m2_per_seed", "kc",
			"harvest_min_per_m2", "stage_zh" }) do
			T.check(c[k] ~= nil, id .. " 有 " .. k)
		end
		-- 多年生的（苧麻）旱不死、熟了不收也不枯：這兩欄空著＝不會（SPEC §3.5.2）；其餘每一種都要有
		for _, k in ipairs({ "wilt_days", "overripe_days" }) do
			T.eq(c[k] ~= nil, not c.perennial, id .. " 的 " .. k .. "（多年生的空著，其餘要有）")
		end
		T.eq(#c.stage_zh, 4, id .. " 四個階段的樣子")
		T.check(core.registered_items[c.seed] and core.registered_items[c.product], id .. " 的種和收成是真的物品")
		T.check(not c.byproduct or core.registered_items[c.byproduct.item], id .. " 的副產物是真的物品")
		T.check(not c.bolt or (core.registered_items[c.bolt.item] and c.bolt.after_days < c.overripe_days),
			id .. " 抽薹結的子是真的物品，而且在整株枯掉之前")
		for stage = 1, 4 do
			T.check(core.registered_nodes["island_farm:" .. id .. "_" .. stage], id .. " 第 " .. stage .. " 階段的方塊")
		end
		T.check(island_guide.lookup(c.zh), "通則查得到 " .. c.zh)
	end
	T.eq(n, 10, "九種吃的作物，加上苧麻")
	-- 每一種的種子貨架上都買得到（船上帶來）
	local on_shelf = {}
	for _, g in ipairs(island_opening.GOODS) do
		on_shelf[g.item or ""] = true
	end
	for id, c in pairs(island_farm.CROPS) do
		T.check(on_shelf[c.seed], id .. " 的種在貨架上")
	end
end)

case("小麥怕熱：十一月種的隔年春天收得到；六月種的不長、熱死。收稻另外有稻草", function()
	-- 登島日＝一年第 100 天（4 月中）。第 215 天約 11 月中
	T.set_day(215)
	local p = T.flat(340, 80)
	local cells = plant(p, "wheat", 6)
	grow_wet(cells, 160)
	local info = island_farm.inspect(cells[1])
	T.eq(info.node, "island_farm:wheat_4", "冬天種的麥熟了（長了 " .. info.growth .. " 天、長不好 " .. info.stress .. " 天）")
	local st = T.actor(vector.offset(p, 0, 1, 0), {})
	T.sleep(1)
	T.eq(T.intent(st, { action = "harvest" }, 120), "把身邊熟了的小麥收下來了", "收麥")
	T.check(T.count(st, "island_items:wheat") >= 0, "麥入手（6 格 × 0.15 斤，不滿一斤的零頭記著）")
	T.check((st.harvest_frac["island_items:wheat"] or 0) + T.count(st, "island_items:wheat") > 0.5, "六格約 0.9 斤")

	-- 夏天種：天天超過 26 度，不長；連續三十天就熱死
	T.set_day(365 + 60) -- 6 月中
	local hot = plant(vector.offset(p, 10, 0, 0), "wheat", 4)
	grow_wet(hot, 20)
	local mid = island_farm.inspect(hot[1])
	T.eq(mid.growth, 0, "熱天一天都沒長")
	T.check(mid.stress >= 19, "每一天都算長不好的日子")
	grow_wet(hot, 15)
	T.eq(core.get_node(hot[1]).name, "island_farm:crop_dead", "連續熱超過三十天：死了")
	T.eq(core.get_meta(hot[1]):get_string("why"), "天太熱", "死因")

	-- 稻草：收稻另外得到
	T.set_day(365 + 45)
	local rice = plant(vector.offset(p, 0, 0, 10), "rice", 40)
	grow_wet(rice, 120)
	island_actors.body(st):set_pos(vector.offset(p, 0, 1, 10))
	T.sleep(1)
	T.eq(T.intent(st, { action = "harvest" }, 180), "把身邊熟了的稻子收下來了", "收稻")
	T.eq(T.count(st, "island_items:paddy"), 10, "四十格收十斤穀")
	T.eq(T.count(st, "island_items:rice_straw"), 2, "另外有兩捆稻草（一格 0.05 捆）")
	T.remove(st)
end)

case("蘿蔔留種：熟了拔得到蘿蔔；放著四十五天抽薹結莢，收到的是蘿蔔子；快照看得出來。種瓜、種蔗用的是瓜和蔗本身", function()
	T.set_day(365 + 220) -- 11 月下旬，蘿蔔長得動
	local p = T.flat(360, 100)
	local cells = plant(p, "radish", 10)
	grow_wet(cells, 72)
	T.eq(core.get_node(cells[1]).name, "island_farm:radish_4", "七十天熟")
	local st = T.actor(vector.offset(p, -5, 1, 0), { { name = "island_items:watermelon", count = 1 },
		{ name = "island_items:sugarcane", count = 1 } })
	T.sleep(1)
	-- 先拔掉五格（直接叫世界端的收成，留五格不動）
	local _, got = island_farm.harvest(cells[1])
	T.eq(got[1][1], "island_items:radish", "熟了拔到的是蘿蔔")
	T.eq(got[1][2], 3, "一格三斤")
	grow_wet(cells, 46)
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("結了一串串的莢", 1, true), "快照看得到抽薹結莢：" .. snap)
	_, got = island_farm.harvest(cells[2])
	T.eq(got[1][1], "island_items:radish_seed", "抽薹之後收到的是蘿蔔子")
	T.check(math.abs(got[1][2] - 0.2) < 1e-6, "一格 0.2 把")

	-- 瓜和蔗：種就是它本身，回報用它自己的單位
	local q = T.flat(380, 100)
	island_actors.body(st):set_pos(vector.offset(q, 0, 1, 0))
	st.held[#st.held + 1] = { name = "island_items:hoe", count = 1 }
	T.sleep(1)
	T.intent(st, { action = "till" }, 120)
	T.eq(T.intent(st, { action = "sow", target = "西瓜" }, 120), "把一顆西瓜種進田裡了", "種西瓜")
	T.eq(T.count(st, "island_items:watermelon"), 0, "用掉一顆")
	T.intent(st, { action = "till", target = "北邊" }, 120)
	T.eq(T.intent(st, { action = "sow", target = "甘蔗" }, 120), "把一根甘蔗種進田裡了", "種甘蔗")
	local cane = core.find_nodes_in_area(vector.offset(q, -9, -2, -9), vector.offset(q, 9, 3, 9), { "island_farm:sugarcane_1" })
	T.check(#cane >= 1 and #cane <= 6, "一根蔗最多插六格（" .. #cane .. "）")
	-- 收甘蔗另外有蔗梢
	grow_wet(cane, 545)
	local _, cgot = island_farm.harvest(cane[1])
	T.eq(cgot[1][1], "island_items:sugarcane", "收到甘蔗")
	T.eq(cgot[2][1], "island_items:cane_top", "另外有蔗梢")
	T.remove(st)
end)

case("食物加工：舂麥、烙麵餅、熬糖要鍋和木臼兩樣、蒸糕、煨雞蛋、煨金瓜、切西瓜；喝奶留下空竹筒", function()
	local p = T.flat(400, 120)
	local st = T.actor(p, {
		{ name = "island_items:wheat", count = 2 }, { name = "island_items:sugarcane", count = 10 },
		{ name = "island_items:egg", count = 5 }, { name = "island_items:pumpkin", count = 1 },
		{ name = "island_items:watermelon", count = 1 }, { name = "island_items:iron_pot", count = 1 },
		{ name = "island_items:bamboo_tube_goat_milk", count = 1 },
	}, { weight = 120 }) -- 十根蔗、兩顆瓜、鍋和木臼加起來三十幾公斤：60 公斤的人背不動，做出來的東西會落在腳邊
	T.sleep(1)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	core.set_node(vector.offset(p, 1, 0, 1), { name = "island_nodes:campfire" })
	T.eq(T.intent(st, { action = "craft", target = "切西瓜" }), "沒有趁手的工具，做不了", "沒有刀切不了")
	T.eq(T.intent(st, { action = "craft", target = "舂麥" }), "沒有趁手的工具，做不了", "沒有臼舂不了")
	T.eq(T.intent(st, { action = "craft", target = "熬糖" }), "沒有趁手的工具，做不了", "有鍋沒有木臼：熬不了糖")
	st.held[#st.held + 1] = { name = "island_items:mortar", count = 1 }
	st.held[#st.held + 1] = { name = "island_items:knife", count = 1 }
	T.eq(T.intent(st, { action = "craft", target = "舂麥" }, 120), "做好了：舂麥", "舂麥")
	T.eq(T.count(st, "island_items:flour"), 2, "兩斤麥兩斤粉")
	T.eq(T.intent(st, { action = "craft", target = "麵餅" }, 120), "做好了：烙麵餅", "烙餅（平常的叫法也認）")
	T.eq(T.count(st, "island_items:flatbread"), 4, "一斤粉四張")
	T.eq(T.intent(st, { action = "craft", target = "熬糖" }, 240), "做好了：熬糖", "熬糖")
	T.eq(T.count(st, "island_items:brown_sugar"), 6, "十根蔗六塊糖")
	local pot = island_actors.entry_by_name(st, "island_items:iron_pot")
	local mortar = island_actors.entry_by_name(st, "island_items:mortar")
	T.check((pot.used or 0) > 0 and (mortar.used or 0) > 0, "鍋和木臼兩樣都磨損")
	T.eq(T.intent(st, { action = "craft", target = "蒸糕" }, 120), "做好了：蒸糕", "蒸糕")
	T.eq(T.count(st, "island_items:steamed_cake"), 6, "一籠六塊")
	T.eq(T.count(st, "island_items:egg"), 1, "用掉四顆蛋")
	T.eq(T.intent(st, { action = "craft", target = "煨雞蛋" }), "做好了：煨雞蛋", "煨雞蛋")
	-- 生金瓜不是能直接吃的東西。要在煨之前試：身上有煨熟的金瓜時，寫「金瓜」吃的是煨熟的那一份
	--（對象只寫了名字的一部分＝能吃的裡面對得上的，SPEC §4.3「對象怎麼認」）
	local w = T.intent(st, { action = "eat", target = "金瓜" })
	T.check(not w:find("^吃了"), "生金瓜不能直接吃：" .. w)
	T.eq(T.count(st, "island_items:pumpkin"), 1, "金瓜還在")
	T.eq(T.intent(st, { action = "craft", target = "煨金瓜" }, 120), "做好了：煨金瓜", "煨金瓜")
	T.eq(T.count(st, "island_items:pumpkin_cooked"), 4, "一顆四份")
	T.eq(T.intent(st, { action = "craft", target = "切西瓜" }), "做好了：切西瓜", "切西瓜")
	T.eq(T.count(st, "island_items:watermelon_slice"), 8, "一顆八片")
	-- 喝奶：竹筒留著
	T.eq(T.intent(st, { action = "eat", target = "羊奶" }), "喝了一筒羊奶", "喝羊奶")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 1, "喝完手上多一個空竹筒")
	island_weather.force = nil
	core.remove_node(vector.offset(p, 1, 0, 1))
	T.remove(st)
end)

case("放著等的加工：嚼米釀酒放四天才成、沒成就收只拿回竹筒；曬架三個晴天成肉脯、下雨天不算", function()
	T.set_day(365 + 250) -- 旱季
	local p = T.flat(420, 140)
	local st = T.actor(p, {
		{ name = "island_items:rice", count = 2 }, { name = "island_items:bamboo_tube_empty", count = 4 },
		{ name = "island_items:pork_raw", count = 6 }, { name = "island_items:bamboo_pole", count = 3 },
	})
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "釀酒" }), "要說清楚擺哪邊（北、南、東、西，或上面）", "就地擺的要帶方位")
	local w = T.intent(st, { action = "craft", target = "釀酒 北邊" }, 180)
	T.check(w:find("做好了：釀酒", 1, true), "釀酒：" .. w)
	T.eq(T.count(st, "island_items:rice"), 1, "用掉一斤米")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 2, "用掉兩個竹筒")
	local at = core.find_node_near(p, 3, { "island_nodes:wine_tubes" })
	T.check(at, "那一格擺著釀著酒的竹筒")
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("釀著酒的竹筒", 1, true) and snap:find("還在發", 1, true), "快照看得到、還在發：" .. snap)
	-- 第二堆：還沒發好就收
	w = T.intent(st, { action = "craft", target = "釀酒 南邊" }, 180)
	w = T.intent(st, { action = "pick_up", target = "釀著酒的竹筒" }, 60)
	T.check(w:find("竹筒×2", 1, true) and w:find("收不回來", 1, true), "沒成就收：竹筒拿回來、米沒了：" .. w)
	T.eq(T.count(st, "island_items:bamboo_tube_wine"), 0, "沒有酒")
	T.eq(T.count(st, "island_items:rice"), 0, "米沒了")
	-- 南北兩堆一樣近，剛才收掉的不一定是哪一堆：留下來的那一堆才是要等的
	local left = core.find_nodes_in_area(vector.offset(p, -3, -1, -3), vector.offset(p, 3, 1, 3), { "island_nodes:wine_tubes" })
	T.eq(#left, 1, "收掉一堆、還留著一堆")
	at = left[1]
	island_clock.advance(3 * DAY)
	T.eq(island_nodes.ripen(at), "island_nodes:wine_tubes", "三天：還沒成")
	island_clock.advance(1.1 * DAY)
	T.eq(island_nodes.ripen(at), "island_nodes:wine_tubes_done", "四天：成了")
	w = T.intent(st, { action = "pick_up", target = "釀著酒的竹筒" }, 60)
	T.check(w:find("把發好的酒收了起來", 1, true), "收酒的回報：" .. w)
	T.eq(T.count(st, "island_items:bamboo_tube_wine"), 2, "兩筒酒")
	T.eq(T.intent(st, { action = "eat", target = "酒" }), "喝了一筒酒，又酸又甜，帶著酒氣", "喝酒")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 3, "喝完竹筒還在")

	-- 曬架
	w = T.intent(st, { action = "craft", target = "曬豬肉脯 東邊" }, 120)
	T.check(w:find("做好了", 1, true), "搭曬架：" .. w)
	local rack = core.find_node_near(p, 3, { "island_nodes:drying_pork_jerky" })
	T.check(rack, "曬架立著")
	local def = island_items.PROCESSES[2]
	local since = core.get_meta(rack):get_float("since")
	local days = 0
	while island_nodes.process_days_done(def, since, island_clock.now()) < def.days do
		island_clock.advance(DAY)
		days = days + 1
		T.check(days < 60, "六十天內總有三個晴天")
	end
	T.check(days >= 4, "至少要過完三個整天（實際 " .. days .. " 天）")
	w = T.intent(st, { action = "pick_up", target = "曬架" }, 60)
	T.check(w:find("豬肉脯", 1, true), "收肉脯：" .. w)
	T.eq(T.count(st, "island_items:pork_jerky"), 6, "六塊肉脯")
	T.eq(T.count(st, "island_items:bamboo_pole"), 3, "竹竿拿回來")
	T.remove(st)
end)
