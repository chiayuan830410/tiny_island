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
	says({ action = "attack", target = "月桃" }, "月桃在", "，可是它不是動物，沒動手", "打月桃")
	-- 旁邊剛好有動物也一樣：指名月桃不拿最近的動物來打（整合時偶發：附近有野生的椰子蟹就追過去了）
	local crab = island_animals.spawn_at("crab", vector.offset(st.obj:get_pos(), 3, 0.5, 0), 1)
	says({ action = "attack", target = "月桃" }, "月桃在", "，可是它不是動物，沒動手", "旁邊有動物時打月桃")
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
