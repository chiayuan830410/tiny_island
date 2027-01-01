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

case("舂米與煮飯：五斤稻穀舂成四斤米；一斤米煮三餐；吃指名的東西", function()
	local p = T.flat(300, 120)
	local st = T.actor(p, {
		{ name = "island_items:paddy", count = 5 }, { name = "island_items:axe", count = 1 },
		{ name = "island_items:log", count = 1 }, { name = "island_items:iron_pot", count = 1 },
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
	T.eq(T.intent(st, { action = "cook_rice" }), "飯煮好了", "煮飯")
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

case("煮飯、烤東西：看得到火在幾步外，會先走到火邊；看不到火才說沒有", function()
	local p = T.flat(260, 170)
	island_weather.force = { rate = 0, temp = 26, wind = 3 } -- 要的是火：固定成晴天
	local fire = vector.offset(p, 6, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	local st = T.actor(p, {
		{ name = "island_items:iron_pot", count = 1 }, { name = "island_items:rice", count = 2 },
		{ name = "island_items:sweet_potato", count = 2 },
	})
	T.sleep(1)
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("有一堆火在東幾步外", 1, true), "快照說火在幾步外：" .. seen)
	-- 以前這裡回「附近沒有燒著的火」，跟看到欄對不起來
	T.eq(T.intent(st, { action = "cook_rice" }, 90), "飯煮好了", "走到火邊煮好了")
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FIRE), "人在火邊")
	T.check(core.get_node(st.obj:get_pos()).name ~= "island_nodes:campfire", "沒有踩進火裡")
	st.obj:set_pos(p)
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "烤地瓜" }, 90), "做好了：烤地瓜", "烤東西也先走到火邊")
	-- 看不到火：照實講（不白走）
	core.remove_node(fire)
	st.obj:set_pos(p)
	T.sleep(1)
	T.eq(T.intent(st, { action = "cook_rice" }, 20), "附近沒有燒著的火", "沒有火就說沒有")
	T.eq(T.intent(st, { action = "craft", target = "烤地瓜" }, 20), "這裡做不了——附近要有燒著的火", "烤不了")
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
	T.eq(T.intent(st, { action = "harvest", target = "黃藤" }, 30), "附近沒有能收的作物", "指名的東西不在場：照原本的回報")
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
	says({ action = "attack", target = "月桃" }, "月桃在", "，可是它不是活的動物，沒動手", "打月桃")
	-- 旁邊剛好有動物也一樣：指名月桃不拿最近的動物來打（整合時偶發：附近有野生的椰子蟹就追過去了）
	local crab = island_animals.spawn_at("crab", vector.offset(st.obj:get_pos(), 3, 0.5, 0), 1)
	says({ action = "attack", target = "月桃" }, "月桃在", "，可是它不是活的動物，沒動手", "旁邊有動物時打月桃")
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
	local kg, item, meat = island_animals.body_of(le, island_animals.SPECIES[sp])
	local t = island_clock.now()
	island_animals.die(le, island_animals.SPECIES[sp], cause or "被獵殺")
	for _, c in ipairs(island_carcass.near(g, 14)) do
		if c.rec.sp == sp and c.rec.t >= t then
			return c, kg, item, meat
		end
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
	T.check(w:find("^把山豬的屍體解體完了，得到生豬肉×%d+$"), "解完的回報：" .. tostring(w))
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
	T.eq(w, "把雞的屍體解體完了，得到生雞肉×" .. hen_meat, "徒手解雞")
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
	T.check(w:find("^把山羌的屍體解體完了，得到小張獸皮×1、發臭的生山羌肉×%d+$"), "發臭的屍體割下來的是發臭的肉：" .. tostring(w))
	T.check(T.count(st, spoiled) > 0 and T.count(st, item) == 0, "到手的是發臭的那一樣")
	-- 吃腐肉：接到原本的病原
	T.eq(T.intent(st, { action = "eat", target = "發臭的生山羌肉" }, 60), "吃了一塊發臭的生山羌肉，又酸又臭", "吃得下去")
	T.check(st.body.pathogen > 1.0, "吃了就病（病原 " .. st.body.pathogen .. "）")
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("身體發熱", 1, true), "身體的感覺講得出來")
	st.body.pathogen = 0 -- 後面還要撥四十幾天，別讓他病死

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
