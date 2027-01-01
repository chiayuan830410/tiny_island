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

-- ------------------------------------------------------------------
-- 2027-01-01 清單定案的食物與作物（SPEC §3.5.2 新作物、§3.5.1「食物」「放著等的加工」）
-- ------------------------------------------------------------------

-- 在 p 四周整田、種下 crop，回傳種下的格子（作物那一格）。靠著水的田才不受雨量影響：這裡直接把水桶灌滿，
-- 用 keep_wet 每次補算前再灌（測的是溫度、抽薹、副產物，不是水）
local function plant(p, crop, n)
	local cells = {}
	for dx = -3, 3 do
		for dz = -3, 3 do
			local g = { x = p.x + dx, y = p.y, z = p.z + dz }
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

case("新作物：作物表九種每一欄都齊；種子、收成、副產物都是真的物品；通則查得到", function()
	local n = 0
	for id, c in pairs(island_farm.CROPS) do
		n = n + 1
		for _, k in ipairs({ "zh", "seed", "product", "days", "yield_per_m2", "m2_per_seed", "kc", "wilt_days",
			"overripe_days", "harvest_min_per_m2", "stage_zh" }) do
			T.check(c[k] ~= nil, id .. " 有 " .. k)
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
	T.eq(n, 9, "一共九種")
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
	})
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
	T.eq(T.intent(st, { action = "craft", target = "煨金瓜" }, 120), "做好了：煨金瓜", "煨金瓜")
	T.eq(T.count(st, "island_items:pumpkin_cooked"), 4, "一顆四份")
	T.eq(T.intent(st, { action = "craft", target = "切西瓜" }), "做好了：切西瓜", "切西瓜")
	T.eq(T.count(st, "island_items:watermelon_slice"), 8, "一顆八片")
	-- 整顆西瓜、生金瓜不是能直接吃的東西
	st.held[#st.held + 1] = { name = "island_items:pumpkin", count = 1 }
	local w = T.intent(st, { action = "eat", target = "金瓜" })
	T.check(not w:find("^吃了"), "生金瓜不能直接吃：" .. w)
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
