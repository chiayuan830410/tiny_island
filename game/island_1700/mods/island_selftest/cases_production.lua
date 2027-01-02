-- 生產鏈（SPEC §3.5 農耕、§4.3 捕魚／D33）。

local T = island_selftest.T

local case = island_selftest.case
local Rf = island_refs

local DAY = 86400

-- 配方表的一筆（island_items.RECIPES，照 id）
local function recipe(id)
	for _, r in ipairs(island_items.RECIPES) do
		if r.id == id then
			return r
		end
	end
	error("沒有「" .. tostring(id) .. "」這條配方", 2)
end

-- 成品是 product、材料裡有 ingredient 的那一條配方的 id：鹽醃、曬架、刮皮這些配方是照資料表展開的，
-- id 由表組出來；同名的做法有好幾條（醃魚用鹽、用粗鹽各一條），案例寫的是確切的那一條
local function rid(product, ingredient)
	for _, r in ipairs(island_items.RECIPES) do
		if r.product == product and (not ingredient or r.ingredients[ingredient]) then
			return r.id
		end
	end
	error(("沒有成品是 %s、用 %s 的配方"):format(product, tostring(ingredient)), 2)
end

-- 人站的那一格
local function feet(st)
	return vector.round(st.obj:get_pos())
end

-- 人身邊一格空著、底下有實地的格子：生火、就地砌的落點由案例自己寫（世界不替他挑一格）
local function spot(st)
	local b = feet(st)
	for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local c = vector.offset(b, d[1], 0, d[2])
		if core.get_node(c).name == "air" and core.get_node(vector.offset(c, 0, -1, 0)).name ~= "air" then
			return c
		end
	end
	error(st.name .. "身邊沒有空著的格子", 2)
end

-- 那一隻動物（魚群）在這個人的快照裡的編號
local function animal_no(st, le)
	island_actors.snapshot(st)
	for no, t in pairs(st.refs_seen or {}) do
		if Rf.animal(t) == le then
			return Rf.tag(no)
		end
	end
	error(st.name .. "的快照裡沒有那一隻動物", 2)
end

-- 那一個人在這個人的快照裡的編號（測試角色沒自報過名字，快照上不一定印得出叫法，用角色本身對）
local function person_no(st, other)
	island_actors.snapshot(st)
	for no, t in pairs(st.refs_seen or {}) do
		if t.kind == "person" and Rf.person(t) == other then
			return Rf.tag(no)
		end
	end
	error(st.name .. "的快照裡沒有" .. other.name, 2)
end

-- 那一格的屍體在這個人的快照裡的編號（同一種的屍體可能不只一具，用位置對）
local function carcass_at(st, pos)
	island_actors.snapshot(st)
	local p = vector.round(pos)
	for no, t in pairs(st.refs_seen or {}) do
		if t.kind == "carcass" and t.pos and vector.equals(vector.round(t.pos), p) then
			return Rf.tag(no)
		end
	end
	error(("%s的快照裡沒有 %s 那一具屍體"):format(st.name, Rf.xyz(p)), 2)
end

-- 走到編號或座標那裡並等走到（D70：世界不替他走過去，案例自己先走）
local function walk(st, target)
	return T.intent(st, { action = "walk", target = target }, 120)
end

-- 身上、田裡都沒動的樣子：幾樣東西各幾個
local function counts(st, names)
	local out = {}
	for i, name in ipairs(names) do
		out[i] = T.count(st, name)
	end
	return table.concat(out, ",")
end

case("農耕：整地→播種→（雨季）生長→收成；鋤頭比徒手快；沒寫、寫名字、不在手邊的都不做", function()
	-- 登島日是 4 月中、雨季前夕。第 45 天＝5 月下旬，雨季開始才下種
	T.set_day(45)
	local p = T.flat(300, 80)
	local st = T.actor(p, { { name = "island_items:hoe", count = 1 }, { name = "island_items:paddy", count = 2 } })
	T.sleep(1)
	local function field_cells()
		return core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:field" })
	end
	local function crop_cells()
		return core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:crop" })
	end
	local hoe = T.item(st, "island_items:hoe")
	-- 整地：沒寫哪一格（R1）、at 寫方位詞（R11）、那一格太遠（R12）、with 寫名字（R2）——都沒整，世界不替他挑一塊地
	T.eq(T.act(st, { action = "till", with = hoe }, 30), "沒寫要整哪一格，沒整地", "整地沒寫 at")
	T.eq(T.act(st, { action = "till", at = "北邊", with = hoe }, 30), "at 寫的是「北邊」，不是位置，沒整地", "at 寫方位詞")
	local far_cell = vector.offset(p, 8, 0, 0)
	T.eq(T.act(st, { action = "till", at = T.at(far_cell), with = hoe }, 30),
		T.at(far_cell) .. " 離這裡 8 公尺，伸手搆不到，沒整地", "那一格太遠：不替他走過去")
	T.eq(T.intent(st, { action = "till", at = T.at(p), with = "鋤頭" }, 30), "with寫的是「鋤頭」，沒有編號，沒整地", "with 寫名字")
	T.eq(#field_cells(), 0, "都沒整出田")
	T.check(vector.distance(st.obj:get_pos(), p) < 1, "人沒有走開")

	local w = T.act(st, { action = "till", at = T.at(p), with = hoe }, 120)
	local fields = field_cells()
	T.eq(w, "用鋤頭把" .. T.at(p) .. " 一帶的地翻鬆、整成田了（" .. #fields .. " 格）", "整地")
	T.check(#fields >= 20, "整出一塊田（" .. #fields .. " 格）")

	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("整好的空田", 1, true), "快照看得到空田：" .. snap)

	-- 播種：沒寫種哪一樣（R1）、寫名字（R2）、沒寫種到哪一塊田、田不在手邊（R5）——都沒種，種子沒少
	local seed, empty = T.item(st, "island_items:paddy"), T.no(st, "整好的空田")
	T.eq(T.act(st, { action = "sow", to = empty }, 30), "沒寫要種哪一樣，沒種", "播種沒寫對象")
	T.eq(T.intent(st, { action = "sow", target = "稻穀", to = empty }, 30), "對象寫的是「稻穀」，沒有編號，沒種", "播種寫名字")
	T.eq(T.act(st, { action = "sow", target = seed }, 30), "沒寫要種到哪一塊田，沒種", "播種沒寫 to")
	T.eq(T.intent(st, { action = "sow", target = seed, to = "田" }, 30), "to寫的是「田」，沒有編號，沒種", "to 寫名字")
	local away = vector.offset(p, 9, 0, 0)
	st.obj:set_pos(away)
	T.sleep(1)
	w = T.act(st, { action = "sow", target = T.item(st, "island_items:paddy"), to = "整好的空田" }, 30)
	T.check(w:find("整好的空田在西 %d+ 公尺外 ") and w:find("，伸手搆不到，沒種$"), "田不在手邊：" .. w)
	T.check(vector.distance(st.obj:get_pos(), away) < 1, "不替他走到田邊")
	T.eq(T.count(st, "island_items:paddy"), 2, "種子沒少")
	T.eq(#crop_cells(), 0, "田裡什麼都沒種下")
	st.obj:set_pos(p)
	T.sleep(1)

	w = T.act(st, { action = "sow", target = T.item(st, "island_items:paddy"), to = "整好的空田" }, 120)
	T.eq(w, "把一斤稻穀種進田裡了", "播種")
	T.eq(T.count(st, "island_items:paddy"), 1, "用掉一斤種")
	local crops = crop_cells()
	T.eq(#crops, #fields, "每格田都種下了")
	T.eq(core.get_node(crops[1]).name, "island_farm:rice_1", "剛種下是青苗")

	-- 收成：沒寫收哪一塊（R1）、寫名字（R2）、還沒熟——都沒收
	local rice_no = T.no(st, "田裡的稻子")
	T.eq(T.intent(st, { action = "harvest" }, 30), "沒寫要收哪一塊田，沒收", "收成沒寫對象")
	T.eq(T.intent(st, { action = "harvest", target = "稻子" }, 30), "對象寫的是「稻子」，沒有編號，沒收", "收成寫名字")
	T.eq(T.act(st, { action = "harvest", target = rice_no }, 30), rice_no .. " 田裡的稻子還沒熟，收不得，沒收", "沒熟不能收")

	island_clock.advance(60 * DAY)
	local mid = island_farm.inspect(crops[1])
	T.check(mid.growth > 20 and mid.growth < 115, "60 天：長到一半（" .. mid.growth .. " 天）")
	island_clock.advance(75 * DAY)
	local ripe = island_farm.inspect(crops[1])
	T.eq(ripe.node, "island_farm:rice_4", "135 天：黃熟（生長 " .. ripe.growth .. "、缺水 " .. ripe.stress .. " 天）")
	snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("穗子黃熟", 1, true), "快照看得到黃熟：" .. snap)

	-- 熟了，可是田不在手邊（R5）：沒收，不替他走過去
	st.obj:set_pos(away)
	T.sleep(1)
	w = T.act(st, { action = "harvest", target = "田裡的稻子" }, 30)
	T.check(w:find("田裡的稻子在西 %d+ 公尺外 ") and w:find("，伸手搆不到，沒收$"), "熟了的田不在手邊：" .. w)
	T.check(vector.distance(st.obj:get_pos(), away) < 1, "不替他走到田邊")
	T.eq(T.count(st, "island_items:paddy"), 1, "沒收到東西")
	T.eq(#crop_cells(), #fields, "田裡的稻子都還在")
	st.obj:set_pos(p)
	T.sleep(1)

	w = T.act(st, { action = "harvest", target = "田裡的稻子" }, 120)
	T.eq(w, "把身邊熟了的稻子收下來了", "收成")
	local got = T.count(st, "island_items:paddy") - 1
	-- 每格 0.25 斤，缺水的日子打折：28 格上下應收 3–7 斤
	T.check(got >= 3 and got <= #fields * 0.25 + 1, "收到 " .. got .. " 斤（" .. #fields .. " 格）")
	T.eq(#crop_cells(), 0, "田收空了")
	core.log("action", ("[selftest] 　一斤稻種 → %d 格 → 收 %d 斤（缺水 %d 天）"):format(#fields, got, ripe.stress))

	-- 徒手整地慢得多（with 不寫＝空手）
	local q = T.flat(320, 100)
	local bare = T.actor(q, {})
	T.sleep(1)
	island_actors.snapshot(bare)
	island_actors.apply_intent(bare, { action = "till", at = T.at(q) })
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

case("舂米與煮飯：五斤稻穀舂成四斤米；一斤米煮三餐；吃的是寫了編號的那一樣", function()
	local p = T.flat(300, 120)
	local st = T.actor(p, {
		{ name = "island_items:paddy", count = 5 }, { name = "island_items:axe", count = 1 },
		{ name = "island_items:log", count = 1 }, { name = "island_items:iron_pot_water_1", count = 1 },
		{ name = "island_items:sweet_potato", count = 2 }, { name = "island_items:fruit", count = 1 },
	})
	T.sleep(1)
	-- 加工：沒寫做哪一條（R1）、寫做法的名字（R2）、做法編號不存在——都沒做
	T.eq(T.intent(st, { action = "craft" }), "沒寫要做哪一條做法，什麼也沒做", "加工沒寫對象")
	T.eq(T.intent(st, { action = "craft", target = "舂米" }), "對象寫的是「舂米」，沒有做法編號，什麼也沒做", "加工寫做法的名字")
	T.eq(T.intent(st, { action = "craft", target = "做#99999" }), "通則裡沒有「做#99999」這個做法，什麼也沒做", "沒有這個做法編號")
	T.eq(T.craft(st, "hull_rice"), "with 沒寫木臼，什麼也沒做", "沒有臼舂不了")
	T.eq(T.count(st, "island_items:paddy"), 5, "稻穀沒動")
	T.eq(T.craft(st, "mortar"), "做好了：木臼", "做木臼")
	-- with 寫材料的名字（R2）：沒做
	T.eq(T.intent(st, { action = "craft", target = T.method("hull_rice"), with = "稻穀 木臼" }),
		"with寫的是「稻穀 木臼」，沒有編號，什麼也沒做", "with 寫名字")
	T.eq(T.count(st, "island_items:paddy"), 5, "稻穀還是沒動")
	T.eq(T.craft(st, "hull_rice"), "做好了：舂米", "舂米")
	T.eq(T.count(st, "island_items:rice"), 4, "得四斤米")
	T.eq(T.count(st, "island_items:paddy"), 0, "稻穀用完")

	-- 案例進行中模擬時間照走，哪一天下雨會跟著執行快慢變；這裡要的是火，固定成晴天
	T.fine_weather()
	core.set_node(vector.offset(p, 1, 0, 1), { name = "island_nodes:campfire" })
	T.eq(T.act(st, { action = "cook_rice", target = T.node(st, "group:fire"),
		with = T.items(st, "island_items:iron_pot_water_1", "island_items:rice") }, 240), "飯煮好了，鍋裡的水煮乾了", "煮飯")
	T.eq(T.count(st, "island_items:cooked_rice"), 3, "一斤米三餐")
	T.eq(T.craft(st, "roast_sweet_potato"), "做好了：烤地瓜", "烤地瓜")

	-- 寫了刺莓的編號：吃的是刺莓，排在前面的熟飯沒動
	local before = st.body.reserve
	T.eq(T.act(st, { action = "eat", target = T.item(st, "island_items:fruit") }), "吃了一把刺莓", "吃寫了編號的那一樣")
	T.eq(T.count(st, "island_items:cooked_rice"), 3, "飯沒動")
	T.check(st.body.reserve > before, "吃了有熱量")
	T.eq(T.act(st, { action = "eat", target = T.item(st, "island_items:cooked_rice") }), "吃了一餐飯", "寫了熟飯的編號就吃熟飯")
	island_weather.force = nil
	core.remove_node(vector.offset(p, 1, 0, 1))
	T.remove(st)
end)

case("煮飯、烤東西：火在幾步外搆不到就照實講、不替他走到火邊；自己走到了才做得成；火熄了寫舊的編號也不走", function()
	local p = T.flat(260, 170)
	T.fine_weather() -- 要的是火：固定成晴天
	local fire = vector.offset(p, 6, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	local POT, RICE, SP = "island_items:iron_pot_water_1", "island_items:rice", "island_items:sweet_potato"
	local st = T.actor(p, { { name = POT, count = 1 }, { name = RICE, count = 2 }, { name = SP, count = 2 } })
	T.sleep(1)
	local seen = T.bare(island_actors.snapshot(st)["看到"])
	T.check(seen:find("有一堆火在東幾步外", 1, true), "快照說火在幾步外：" .. seen)
	local function cook()
		return T.act(st, { action = "cook_rice", target = T.node(st, "group:fire"), with = T.items(st, POT, RICE) }, 240)
	end
	-- 火在六公尺外（R5）：沒煮、沒烤，人沒走、東西沒少
	local fire_no = T.node(st, "group:fire")
	local w = cook()
	T.check(w:sub(1, #fire_no) == fire_no and w:find("在東 6 公尺外 " .. T.at(fire) .. "，伸手搆不到，沒煮", 1, true), "火搆不到，沒煮：" .. w)
	w = T.craft(st, "roast_sweet_potato")
	T.check(w:sub(1, #fire_no) == fire_no and w:find("，伸手搆不到，什麼也沒做", 1, true), "火搆不到，沒烤：" .. w)
	T.check(vector.distance(st.obj:get_pos(), p) < 1, "不替他走到火邊")
	T.eq(counts(st, { POT, RICE, SP, "island_items:cooked_rice" }), "1,2,2,0", "米、水、地瓜都沒動")
	-- 自己走到火邊：煮得成、烤得成
	T.go_node(st, "group:fire")
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FIRE), "人在火邊")
	T.check(core.get_node(st.obj:get_pos()).name ~= "island_nodes:campfire", "沒有踩進火裡")
	T.eq(cook(), "飯煮好了，鍋裡的水煮乾了", "走到火邊煮好了")
	T.eq(T.craft(st, "roast_sweet_potato"), "做好了：烤地瓜", "在火邊烤好了")
	-- 火熄了：寫的還是剛才那堆火的編號——這一次的輸入裡已經沒有它，沒煮、沒烤，也不替他走回去看
	core.remove_node(fire)
	st.obj:set_pos(p)
	T.sleep(1)
	st.held[#st.held + 1] = { name = POT, count = 1 } -- 上一鍋把水煮乾了，換一鍋有水的
	w = T.act(st, { action = "cook_rice", target = fire_no, with = T.items(st, POT, RICE) }, 30)
	core.log("action", "[selftest] 　火熄了還寫舊編號煮飯 → " .. tostring(w))
	T.check(w:find("，沒煮$"), "火熄了，沒煮：" .. w)
	w = T.act(st, { action = "craft", target = T.method("roast_sweet_potato"), with = T.item(st, SP) .. " " .. fire_no }, 30)
	core.log("action", "[selftest] 　火熄了還寫舊編號烤地瓜 → " .. tostring(w))
	T.check(w:find("，什麼也沒做$"), "火熄了，沒烤：" .. w)
	T.check(vector.distance(st.obj:get_pos(), p) < 1, "沒有走")
	T.eq(counts(st, { RICE, SP }), "1,1", "米和地瓜沒再少")
	island_weather.force = nil
	T.remove(st)
end)

case("捕魚：網比尖竹竿多；沒寫、寫名字、魚群太遠、人不在水邊都不捕；魚群越捕越少、會慢慢長回來", function()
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
	-- 沒寫捕哪一群（R1）、寫名字（R2）、with 寫名字：都沒捕，魚群沒少
	local school_no, net_no = animal_no(net, school), T.item(net, "island_items:fishing_net")
	T.eq(T.act(net, { action = "fish", with = net_no }, 30), "沒寫要捕哪一群魚，沒捕", "捕魚沒寫對象")
	T.eq(T.intent(net, { action = "fish", target = "魚群", with = net_no }, 30), "對象寫的是「魚群」，沒有編號，沒捕", "捕魚寫名字")
	T.eq(T.intent(net, { action = "fish", target = school_no, with = "漁網" }, 30), "with寫的是「漁網」，沒有編號，沒捕", "with 寫名字")
	T.check(math.abs(school._kg - full) < 1e-3, "魚群沒少")
	T.eq(T.count(net, "island_items:fish_raw"), 0, "手上沒有魚")
	local w = T.act(net, { action = "fish", target = school_no, with = net_no }, 120)
	seafish.flee_dist = flee_dist
	T.check(w:find("^用漁網忙了半天，"), "回報講用的是漁網：" .. tostring(w))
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

	-- 魚群在漁網撒不到的地方（R5）：沒捕，不替他走過去。魚先釘住不游（T.still），距離才是固定的
	T.still(school)
	seafish.flee_dist = 0
	local at = school.object:get_pos()
	local kg0 = school._kg
	local off = T.actor({ x = at.x + 14, y = 0.5, z = at.z }, { { name = "island_items:fishing_net", count = 1 } })
	T.sleep(1)
	local stood = off.obj:get_pos()
	w = T.act(off, { action = "fish", target = animal_no(off, school), with = T.item(off, "island_items:fishing_net") }, 30)
	T.check(w:find("公尺外 ", 1, true) and w:find("，伸手搆不到，沒捕$"), "魚群太遠：" .. tostring(w))
	T.check(vector.distance(off.obj:get_pos(), stood) < 1, "不替他走過去")
	T.eq(T.count(off, "island_items:fish_raw"), 0, "沒捕到")
	T.check(math.abs(school._kg - kg0) < 1e-3, "魚群沒少")
	T.remove(off)

	-- 魚群搆得到、人卻不在水邊（站在水面上方 5 公尺的石台上，3 公尺內沒有水）：照實講、不捕
	local top = vector.round({ x = at.x + 4, y = 5, z = at.z })
	local slab = {}
	for dx = -1, 1 do
		for dz = -1, 1 do
			slab[#slab + 1] = vector.offset(top, dx, 0, dz)
		end
	end
	for _, p in ipairs(slab) do
		core.set_node(p, { name = "island_nodes:stone" })
	end
	-- 編號先在水裡看好（石台上往下看不到水裡的魚群），人再站上石台；T.intent 不重拍快照，號還是那一份
	local high = T.actor({ x = at.x + 2, y = 0.5, z = at.z }, { { name = "island_items:fishing_net", count = 1 } })
	T.sleep(1)
	local seen_no, gear_no = animal_no(high, school), T.item(high, "island_items:fishing_net")
	high.obj:set_pos(vector.offset(top, 0, 0.5, 0))
	T.sleep(1)
	local kg1 = school._kg -- 魚群自己會慢慢長回來：只核對沒有變少
	w = T.intent(high, { action = "fish", target = seen_no, with = gear_no }, 30)
	T.eq(w, "身邊 3 公尺內沒有水，沒捕", "不在水邊")
	T.eq(T.count(high, "island_items:fish_raw"), 0, "沒捕到")
	T.check(school._kg >= kg1 - 1e-9, "魚群沒少")
	T.remove(high)
	for _, p in ipairs(slab) do
		core.remove_node(p)
	end
	seafish.flee_dist = flee_dist
	T.roam(school)
	core.log("action", ("[selftest] 　一群 %.0f kg：網半小時 %.2f kg、尖竹竿 %.2f kg（結果：%s）"):format(full, net_frac, spear_frac, tostring(w)))
end)

case("採集與新做法：摘椰子、採月桃搓繩、撿石塊打尖石做石斧、割茅草蓋茅草頂、種芋頭", function()
	-- 海邊那一帶：立一棵椰子樹（是哪一種樹看方塊，不看長在哪裡）。
	-- 平台要比看得到的範圍（20 公尺）大：這一帶天然就長椰子樹，快照「看到」欄只留案例自己種的這幾樣
	local g = T.flat(440, -60, 22)
	T.set_day(1)
	-- 看多遠照引擎的時刻算：傍晚、夜裡看不到九公尺外的月桃（構件工時調長後曾經因為做到傍晚失敗一次）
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

	-- 採集（D70）：target 寫那棵樹、那一叢、「地勢」欄那塊地的編號，with 寫採哪一種的做法編號；
	-- 要伸手搆得到，世界不替他走過去、不替他挑一棵
	local palm, FRUIT = T.cell(st, base), T.method("gather:fruit")
	local stood = st.obj:get_pos()
	T.eq(T.act(st, { action = "gather", with = FRUIT }, 30), "沒寫要採哪一樣，沒採", "採集沒寫對象")
	T.eq(T.intent(st, { action = "gather", target = "椰子", with = FRUIT }, 30), "對象寫的是「椰子」，沒有編號，沒採", "採集寫名字")
	local w = T.act(st, { action = "gather", target = palm, with = FRUIT }, 30)
	T.check(w:find(palm .. " 椰子樹在", 1, true) == 1 and w:find("，伸手搆不到，沒採$"), "樹在幾步外：照實講它在哪：" .. w)
	T.check(vector.distance(st.obj:get_pos(), stood) < 1, "不替他走到樹下")
	T.eq(T.count(st, "island_items:coconut"), 0, "沒摘到椰子")
	w = T.act(st, { action = "gather", target = palm, with = T.method("twine_fiber") }, 30)
	T.check(w:find("不是採集的做法，沒採$"), "with 寫的不是採集的做法：" .. w)

	walk(st, palm)
	T.eq(T.act(st, { action = "gather", target = palm, with = FRUIT }, 90), "摘了椰子 4 個", "走到樹下摘椰子")
	T.eq(T.count(st, "island_items:coconut"), 4, "椰子在身上")
	local again = T.act(st, { action = "gather", target = palm, with = FRUIT }, 90)
	T.eq(again, palm .. " 椰子樹上現在沒有採得到的果子，沒採", "剛摘過的樹不會馬上再有，回報承認樹就在那裡")
	st.body.water_deficit = 1.0
	T.act(st, { action = "eat", target = T.item(st, "island_items:coconut") }, 30)
	T.check(st.body.water_deficit < 1.0, "吃椰子也解一點渴")

	local bush_no = T.cell(st, bush)
	walk(st, bush_no)
	T.check(T.act(st, { action = "gather", target = bush_no, with = T.method("gather:bush") }, 90):find("纖維 3", 1, true), "採月桃得到纖維")
	T.eq(T.craft(st, "twine_fiber"), "做好了：搓繩", "三束纖維搓一捆繩子")
	T.eq(T.count(st, "island_items:rope"), 1, "繩子在身上")

	-- 碎石地：走到那一格上，target 寫「地勢」欄那塊地的編號
	walk(st, T.at(vector.offset(g, 0, 0, 6)))
	T.eq(T.act(st, { action = "gather", target = { "碎石", col = "地勢" }, with = T.method("gather:stone") }, 90),
		"撿了石塊 2 塊", "到碎石地撿石塊")
	T.eq(T.craft(st, "knap", { timeout = 150 }), "做好了：打石", "兩塊石頭敲出尖石")
	T.eq(T.count(st, "island_items:sharp_stone"), 1, "尖石在身上")
	T.remove(st)

	-- 茅草與茅草頂：草地上割、蓋在柱子旁
	local g2 = T.flat(300, -160, 10)
	local st2 = T.actor(g2, {
		{ name = "island_items:bamboo_pole", count = 2 }, { name = "island_items:rope", count = 1 },
		{ name = "island_items:taro", count = 2 }, { name = "island_items:hoe", count = 1 },
	})
	T.sleep(1)
	local said = T.act(st2, { action = "gather", target = { "草地", col = "地勢" }, with = T.method("gather:thatch") }, 90)
	T.check(said and said:find("割了茅草", 1, true), "割茅草：" .. tostring(said))
	T.check(T.count(st2, "island_items:thatch") >= 1, "茅草在身上")
	if T.count(st2, "island_items:thatch") < 4 then
		island_actors.add_to_held(st2, "island_items:thatch", 4 - T.count(st2, "island_items:thatch"))
	end
	T.eq(T.craft(st2, "thatch_roof"), "做好了：茅草頂", "做茅草頂")
	T.check(island_guide.lookup("茅草頂"):find("茅草×4", 1, true), "通則查得到茅草頂的做法")
	T.check(island_guide.lookup("椰子樹"):find("gather", 1, true), "通則查得到椰子樹")
	T.check(island_guide.lookup("芋頭"), "通則查得到芋頭")

	-- 芋頭種得下去
	local tilled = T.act(st2, { action = "till", at = T.at(feet(st2)), with = T.item(st2, "island_items:hoe") }, 200)
	T.check(tilled:find("^用鋤頭把"), "整地：" .. tostring(tilled))
	local said2 = T.act(st2, { action = "sow", target = T.item(st2, "island_items:taro"), to = "整好的空田" }, 200)
	T.check(said2 and said2:find("^把一.-芋頭種進田裡了$"), "芋頭種得下去：" .. tostring(said2))
	T.remove(st2)
end)

case("對象在場、但不是這個動作作用的東西：回報承認它在、講它在哪、講它不是這一類；寫名字的照實講沒有編號", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	local g = T.flat(440, -60, 14)
	T.set_day(1)
	-- 椰子樹在遠一點、欖仁樹（登島的四月不結果）在近一點：寫椰子樹的編號砍的是椰子樹，不是最近那棵
	island_nodes.place_tree(vector.offset(g, 7, 0, -8), "coconut", 4)
	island_nodes.place_tree(vector.offset(g, 0, 0, 3), "terminalia", 4)
	local bush = vector.offset(g, -6, 1, 7)
	core.set_node(bush, { name = "island_nodes:bush_alpinia" })
	local st = T.actor(g, {
		{ name = "island_items:iron_pot", count = 1 }, { name = "island_items:rice", count = 1 },
		{ name = "island_items:cloth", count = 1 }, { name = "island_items:flint_steel", count = 1 },
	})
	T.sleep(1)
	-- 寫編號的動作：回報開頭是那樣東西的編號和叫法（「[502] 月桃在…」），結尾講它不是哪一類、沒做成
	local function wrong(intent, no, zh, tail, what)
		local w = T.act(st, intent, 60)
		local head = no .. " " .. zh .. "在"
		core.log("action", "[selftest] 　" .. intent.action .. " → " .. tostring(w))
		T.check(w and w:sub(1, #head) == head and w:sub(-#tail) == tail, what .. "：" .. tostring(w))
		return w
	end
	local bush_no = T.cell(st, bush)
	local cloth, pot, rice = T.item(st, "island_items:cloth"), T.item(st, "island_items:iron_pot"), T.item(st, "island_items:rice")

	-- 收成：月桃在身邊（今天實局：連收六次都是「附近沒有能收的作物」）
	wrong({ action = "harvest", target = bush_no }, bush_no, "月桃", "，可是它不是田裡種的作物，沒收", "收成對著月桃")
	T.eq(T.intent(st, { action = "harvest", target = "黃藤" }, 30), "對象寫的是「黃藤」，沒有編號，沒收", "寫名字：沒有編號")
	-- 裝水：拿不是容器的東西裝（當時的實局是拿鐵鍋裝、回「沒有空水囊」；鐵鍋後來成了裝水的容器，這裡改拿布）
	wrong({ action = "fill_waterskin", target = cloth, with = bush_no }, cloth, "布", "，可是它不是裝水的容器，沒裝", "拿布裝水")
	-- 拿取：長著的灌叢不是擺著的東西；寫名字的照實講沒有編號
	wrong({ action = "pick_up", target = bush_no }, bush_no, "月桃", "，可是它不是擺在地上、容器裡的東西或搭起來的構件，沒拿", "撿月桃")
	T.eq(T.intent(st, { action = "pick_up", target = "斧頭" }, 30), "對象寫的是「斧頭」，沒有編號，沒拿", "拿取寫名字")
	-- 吃：身上的米不是能直接吃的；樹上結的椰子講它結在哪
	T.eq(T.act(st, { action = "eat", target = rice }, 30), rice .. " 米（一斤裝）在身上，可是它不是能直接吃的東西，沒吃", "吃生米")
	local palm = T.no(st, "椰子樹")
	local ate = T.act(st, { action = "eat", target = palm }, 30)
	T.check(ate:sub(1, #palm) == palm and ate:find("，可是它不是能直接吃的東西，沒吃$"), "吃還在樹上的椰子：" .. ate)
	-- 採集：不結果的季節、剛摘過，都承認樹在那裡；不是草木的東西照實講
	local FRUIT = T.method("gather:fruit")
	local terminalia = T.cell(st, vector.offset(g, 0, 1, 3))
	walk(st, terminalia)
	T.eq(T.act(st, { action = "gather", target = terminalia, with = FRUIT }, 60),
		terminalia .. " 欖仁樹上現在沒有採得到的果子，沒採", "四月的欖仁樹")
	walk(st, T.at(g))
	wrong({ action = "gather", target = pot, with = FRUIT }, pot, "鐵鍋",
		"，可是它不是" .. Rf.ACTIONS.gather.kind_zh .. "，沒採", "採身上的鍋")
	T.eq(T.intent(st, { action = "gather", target = "沒這種東西", with = FRUIT }, 30), "對象寫的是「沒這種東西」，沒有編號，沒採", "採集寫名字")
	-- 砍樹：寫月桃的編號不拿最近的樹來砍；寫椰子樹的編號，砍的是那一棵，不是最近的欖仁樹
	wrong({ action = "chop_tree", target = bush_no }, bush_no, "月桃", "，可是它不是樹或竹子，沒砍", "砍月桃")
	island_actors.add_raw(st, "island_items:axe", 1)
	local axe = T.item(st, "island_items:axe")
	local stood = st.obj:get_pos()
	local w = T.act(st, { action = "chop_tree", target = palm, with = axe }, 30)
	T.check(w:find(palm .. " 椰子樹在", 1, true) == 1 and w:find("，伸手搆不到，沒砍$"), "椰子樹在幾步外：照實講它在哪：" .. w)
	T.check(vector.distance(st.obj:get_pos(), stood) < 1, "不替他走去砍樹")
	walk(st, palm)
	island_actors.snapshot(st)
	island_actors.apply_intent(st, { action = "chop_tree", target = palm, with = axe })
	T.eq(st.act.kind, "chop", "走到了就砍：" .. tostring(st.wake))
	local _, chosen = island_items.tree_species(st.act.base)
	T.eq(chosen, "coconut", "砍的是椰子樹，不是最近的欖仁樹")
	st.act, st.queue = { kind = "idle" }, nil
	island_actors.take_from_held(st, "island_items:axe", 1)
	walk(st, T.at(g))
	-- 攻擊、放構件、放下、播種
	wrong({ action = "attack", target = bush_no }, bush_no, "月桃", "，可是它不是打得到的人或動物，沒動手", "打月桃")
	-- 旁邊剛好有動物也一樣：寫月桃的編號不拿最近的動物來打（整合時偶發：附近有野生的椰子蟹就追過去了）
	local crab = T.animal("crab", vector.offset(st.obj:get_pos(), 3, 0.5, 0))
	wrong({ action = "attack", target = bush_no }, bush_no, "月桃", "，可是它不是打得到的人或動物，沒動手", "旁邊有動物時打月桃")
	T.eq(st.act.kind, "idle", "沒有追過去打椰子蟹")
	island_animals.remove(crab)
	T.eq(T.act(st, { action = "place", target = cloth, at = T.at(vector.offset(feet(st), 0, 0, -1)) }, 30),
		cloth .. " 布在身上，可是它不是能搭起來的構件或土堆，沒擺", "拿布當構件擺")
	-- 放下：月桃長在地上，不在身上
	wrong({ action = "put_down", target = bush_no, count = "1" }, bush_no, "月桃", "，不在身上，沒放下", "放下月桃")
	bush_no = T.cell(st, bush)
	wrong({ action = "sow", target = bush_no }, bush_no, "月桃", "，可是它不是能種進田裡的種子，沒種", "種月桃")
	-- 生火：拿地上的枝柴當柴（with 寫它的編號），柴不在身上——講它在哪、沒生火
	core.add_item(vector.offset(st.obj:get_pos(), 5, 0.3, 0), "island_items:branches 2")
	T.sleep(1)
	local twigs = Rf.tag(T.drops(st, "island_items:branches")[1].no)
	local lit = T.act(st, { action = "start_fire", with = T.item(st, "island_items:flint_steel") .. " " .. twigs, at = T.at(spot(st)) }, 30)
	T.check(lit:sub(1, #twigs) == twigs and lit:find("，不在身上，沒生火$"), "柴在地上不在身上：" .. lit)
	T.eq(#T.drops(st, "island_items:branches"), 1, "地上的枝柴沒動")
	-- 喝水：空鍋子不是裝著水的容器
	T.eq(T.act(st, { action = "drink", target = pot }, 30), pot .. " 鐵鍋在身上，可是它不是水或裝著水的容器，沒喝", "喝空鍋子")
	-- 煮飯：身上只有地瓜——with 寫的地瓜不是煮飯用得上的東西
	st.held = { { name = "island_items:iron_pot", count = 1 }, { name = "island_items:sweet_potato", count = 1 } }
	core.set_node(vector.round(vector.offset(st.obj:get_pos(), -2, 0, 0)), { name = "island_nodes:campfire" })
	T.sleep(1)
	local yam = T.item(st, "island_items:sweet_potato")
	T.eq(T.act(st, { action = "cook_rice", target = T.node(st, "group:fire"), with = T.item(st, "island_items:iron_pot") .. " " .. yam }, 30),
		"with 寫的 " .. yam .. " 地瓜（一斤裝）不是這個動作用得上的東西，沒煮", "拿地瓜煮飯")
	T.eq(T.count(st, "island_items:sweet_potato"), 1, "地瓜沒動")
	-- 給：target 寫月桃＝它不在身上；寫名字＝沒有編號；對方在幾步外＝照實講他在哪、不走過去。東西都沒給出去
	local other = T.actor(vector.offset(g, 0, 0, -8), {})
	T.sleep(1)
	local who = person_no(st, other)
	local given = T.act(st, { action = "give", target = bush_no, to = who, count = "1" }, 30)
	T.check(given:find(bush_no .. " 月桃在", 1, true) == 1 and given:find("，不在身上，東西沒給出去$"), "給月桃：" .. given)
	T.eq(T.intent(st, { action = "give", target = "布", to = who, count = "1" }, 30), "對象寫的是「布」，沒有編號，東西沒給出去", "給：寫名字")
	local pot_now = T.item(st, "island_items:iron_pot")
	given = T.act(st, { action = "give", target = pot_now, to = who, count = "1" }, 30)
	T.check(given:find(who, 1, true) == 1 and given:find("，伸手搆不到，東西沒給出去$"), "對方在幾步外：" .. given)
	T.eq(T.count(st, "island_items:iron_pot"), 1, "鍋還在身上")
	T.eq(T.count(other, "island_items:iron_pot"), 0, "對方沒拿到")
	T.remove(other)
	T.remove(st)
end)

case("對象欄寫了在場但不是這一類的東西、寫了名字、或沒寫：照實回報、什麼都不做，不拿身上別的東西頂替", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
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
	local crab = T.animal("crab", vector.offset(g, 4, 0.5, 4))
	T.sleep(1)
	local start = st.obj:get_pos()

	-- 每一條都記下來最後一起報，修之前才看得出是哪幾個動作都有這個問題
	local bad = {}
	-- intent＝整個意圖（寫編號的動作用）；不給＝只有對象欄（別的動作照舊）
	local function refused(action, target, head, tail, intent)
		local w = T.intent(st, intent or { action = action, target = target }, 60)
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
	-- 編號跟著東西走，案例中途不會變：先查好
	local bush_no = T.cell(st, bush)
	local fire_no, ripe_no = T.node(st, "group:fire"), T.no(st, "田裡的稻子")
	local flint, twigs = T.item(st, "island_items:flint_steel"), T.item(st, "island_items:branches")
	local pot, rice, tube = T.item(st, "island_items:iron_pot"), T.item(st, "island_items:rice"), T.item(st, "island_items:bamboo_tube_empty")
	local seed = T.item(st, "island_items:paddy")
	local here = T.at(vector.offset(vector.round(start), 1, 0, 0))
	local BUSH = bush_no .. " 月桃在"
	-- ③ 在場、但不是這一類（寫的是月桃的編號）
	refused("eat", "月桃", BUSH, NOT .. "能直接吃的東西，沒吃", { action = "eat", target = bush_no })
	refused("sow", "月桃", BUSH, NOT .. "能種進田裡的種子，沒種", { action = "sow", target = bush_no, to = ripe_no })
	refused("drink", "月桃", BUSH, NOT .. "水或裝著水的容器，沒喝", { action = "drink", target = bush_no })
	refused("fill_waterskin", "月桃", BUSH, NOT .. "裝水的容器，沒裝", { action = "fill_waterskin", target = bush_no, with = bush_no })
	refused("cook_rice", "月桃", BUSH, NOT .. "燒著的火，沒煮", { action = "cook_rice", target = bush_no, with = pot .. " " .. rice })
	refused("harvest", "月桃", BUSH, NOT .. "田裡種的作物，沒收", { action = "harvest", target = bush_no })
	-- 月桃寫在 with：不是這個動作用得上的東西
	refused("start_fire", "with 月桃", "with 寫的 " .. bush_no .. " 月桃不是這個動作用得上的東西，沒生火", "",
		{ action = "start_fire", with = flint .. " " .. bush_no, at = here })
	refused("cook_rice", "with 月桃", "with 寫的 " .. bush_no .. " 月桃不是這個動作用得上的東西，沒煮", "",
		{ action = "cook_rice", target = fire_no, with = pot .. " " .. bush_no })
	-- 種子種到不是空田的地方（熟了的稻子那一行）
	refused("sow", "to 田裡的稻子", ripe_no .. " 田裡的稻子在", NOT .. "整好的空田，沒種", { action = "sow", target = seed, to = ripe_no })
	refused("pick_up", "月桃", BUSH, NOT .. "擺在地上、容器裡的東西或搭起來的構件，沒拿", { action = "pick_up", target = bush_no, count = "1" })
	refused("chop_tree", "月桃", BUSH, NOT .. "樹或竹子，沒砍", { action = "chop_tree", target = bush_no, with = T.item(st, "island_items:axe") })
	refused("attack", "月桃", BUSH, NOT .. "打得到的人或動物，沒動手", { action = "attack", target = bush_no })
	refused("butcher", "月桃", BUSH, NOT .. "動物的屍體，沒動手", { action = "butcher", target = bush_no })
	refused("put_down", "月桃", BUSH, "，不在身上，沒放下", { action = "put_down", target = bush_no, count = "1" })
	refused("give", "月桃", BUSH, "，不在身上，東西沒給出去", { action = "give", target = bush_no, to = bush_no, count = "1" })
	-- ④ 寫的是名字（R2）：沒有編號，世界不認名字
	local NO_REF = "對象寫的是「早餐」，沒有編號，"
	refused("eat", "早餐", NO_REF .. "沒吃", "")
	refused("start_fire", "早餐", NO_REF .. "沒生火", "", { action = "start_fire", target = "早餐", with = flint .. " " .. twigs })
	refused("sow", "早餐", NO_REF .. "沒種", "", { action = "sow", target = "早餐", to = ripe_no })
	refused("drink", "早餐", NO_REF .. "沒喝", "")
	refused("fill_waterskin", "早餐", NO_REF .. "沒裝", "", { action = "fill_waterskin", target = "早餐", with = tube })
	refused("cook_rice", "早餐", NO_REF .. "沒煮", "", { action = "cook_rice", target = "早餐", with = pot .. " " .. rice })
	refused("harvest", "早餐", NO_REF .. "沒收", "")
	local axe = T.item(st, "island_items:axe")
	refused("chop_tree", "早餐", NO_REF .. "沒砍", "", { action = "chop_tree", target = "早餐", with = axe })
	refused("attack", "早餐", NO_REF .. "沒動手", "")
	refused("pick_up", "早餐", NO_REF .. "沒拿", "", { action = "pick_up", target = "早餐", count = "1" })
	refused("put_down", "早餐", NO_REF .. "沒放下", "", { action = "put_down", target = "早餐", count = "1" })
	refused("give", "早餐", NO_REF .. "東西沒給出去", "", { action = "give", target = "早餐", to = bush_no, count = "1" })
	refused("gather", "早餐", NO_REF .. "沒採", "", { action = "gather", target = "早餐", with = T.method("gather:fruit") })
	refused("butcher", "早餐", NO_REF .. "沒動手", "")
	-- ① 沒寫（R1）：身上有熟飯、有種子、身邊有熟了的稻子，世界都不替他挑一樣
	refused("eat", "", "沒寫要吃哪一樣，沒吃", "", { action = "eat", target = "" })
	refused("sow", "", "沒寫要種哪一樣，沒種", "", { action = "sow", to = ripe_no })
	refused("harvest", "", "沒寫要收哪一塊田，沒收", "", { action = "harvest" })
	refused("drink", "", "沒寫要喝哪一樣，沒喝", "", { action = "drink" })
	refused("fill_waterskin", "", "沒寫要裝哪一個容器，沒裝", "", { action = "fill_waterskin" })
	refused("cook_rice", "", "沒寫要在哪一堆火上煮，沒煮", "", { action = "cook_rice", with = pot .. " " .. rice })
	refused("start_fire", "", "沒寫火生在哪裡，沒生火", "", { action = "start_fire", with = flint .. " " .. twigs })
	-- 身邊有樹、有螃蟹、身上有斧頭：沒寫對象，世界不替他挑一棵、一隻、一樣
	refused("chop_tree", "", "沒寫要砍哪一棵，沒砍", "", { action = "chop_tree", with = axe })
	refused("attack", "", "沒寫要打誰、打什麼，沒動手", "", { action = "attack" })
	refused("pick_up", "", "沒寫要拿哪一樣，沒拿", "", { action = "pick_up" })
	refused("put_down", "", "沒寫要放下哪一樣，沒放下", "", { action = "put_down" })
	refused("give", "", "沒寫要給哪一樣；沒寫要給誰，東西沒給出去", "", { action = "give" })
	refused("gather", "", "沒寫要採哪一樣，沒採", "", { action = "gather", with = T.method("gather:fruit") })
	refused("butcher", "", "沒寫要解體哪一具，沒動手", "", { action = "butcher" })
	T.check(#bad == 0, table.concat(bad, "｜"))
	T.remove(st)
	island_animals.remove(crab)
	core.remove_node(ripe)
	core.remove_node(fire)
end)

-- 實局（2027-01-02，四艘船都有）：走到貨箱的座標＝站上貨箱頂；從那裡走向幾步外的欖仁樹，腳比地面高一格，
-- 最低那層樹葉的頂面剛好在跨得上去的 2.3 m 內，人一層一層踩上樹冠頂，撿枯枝回「在下面，太低了，搆不到」，沒人生得了火
case("走到樹那裡不會踩上樹冠：站在貨箱頂上的人走向幾步外的欖仁樹，到的是樹下的地面、撿得到枯枝；已經在樹冠頂上的人落回地面", function()
	T.fine_weather()
	core.set_timeofday(0.5)
	local g = T.flat(-300, 340, 12)
	local ground_y = g.y - 0.5 -- 站在地面上時腳的高度
	-- 跟實局同一個擺法：貨箱在 (0, 0)，四格高的欖仁樹在東 3、南 3
	island_crate.place(g, {})
	local tree = vector.offset(g, 3, 0, 3)
	island_nodes.place_tree(vector.offset(tree, 0, -1, 0), "terminalia", 4)
	local st = T.actor(vector.offset(g, -6, 0, 0), {})
	T.sleep(1)
	-- 前提：目的地寫貨箱那一格的座標＝走上貨箱頂（SPEC §4.3 移動「座標＝走到那一格」）
	T.eq(walk(st, T.at(g)), "到了", "走到貨箱那一格")
	T.check(math.abs(st.obj:get_pos().y - (ground_y + 1)) < 0.01, "前提：人站在貨箱頂上（腳高 " .. st.obj:get_pos().y .. "）")
	local tree_no = T.cell(st, tree)
	local said = walk(st, tree_no)
	local pos = st.obj:get_pos()
	core.log("action", ("[selftest] 　從貨箱頂走向欖仁樹 → %s，人在 %s"):format(tostring(said), core.pos_to_string(pos, 1)))
	T.check(math.abs(pos.y - ground_y) < 0.01, "人在樹下的地面，不在樹葉上（腳高 " .. pos.y .. "，地面 " .. ground_y .. "）：" .. tostring(said))
	T.eq(said, "到了", "走到樹旁")
	said = T.act(st, { action = "gather", target = tree_no, with = T.method("gather:deadwood") }, 90)
	T.check(said and said:find("^在樹下撿了枯枝"), "樹下撿得到枯枝：" .. tostring(said))
	-- 已經在樹冠頂上的人（改版前走上去的）：樹葉撐不住，落回地面
	st.obj:set_pos(vector.offset(tree, 1, 5.5, 0))
	T.wait(function()
		return math.abs(st.obj:get_pos().y - ground_y) < 0.01
	end, 10, "樹冠頂上的人落回地面（腳高 " .. st.obj:get_pos().y .. "）")
	T.remove(st)
	core.remove_node(g)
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
	-- 這條鏈做下來是大半天的工；看多遠照引擎的時刻算，天黑了幾公尺外的月桃、樹就看不到。
	-- 這裡量的是工序，不是天色：整個案例固定在正午
	core.set_timeofday(0.5)

	local st = T.actor(g, {})
	T.sleep(1)
	local DW, DRILL = island_items.DEADWOOD.item, "island_items:fire_drill"
	-- 生火的落點、用哪幾樣都由他寫；這個輔助函式只是把「身上這幾樣＋身邊一格空地」組成意圖
	local function fire_intent(...)
		local with = {}
		for i, name in ipairs({ ... }) do
			with[i] = T.item(st, name)
		end
		return { action = "start_fire", with = table.concat(with, " "), at = T.at(spot(st)) }
	end
	T.eq(T.act(st, fire_intent()), "with 沒寫取火的東西，沒生火", "空手生不了火")
	-- 走到第一棵樹下（世界不替他走過去）
	local t1_no, DEAD = T.cell(st, t1), T.method("gather:deadwood")
	walk(st, t1_no)
	T.eq(T.act(st, { action = "chop_tree", target = t1_no }), "with 沒寫斧頭，沒砍", "空手砍不了樹")

	-- 1 撿枯枝：不必有工具；同一棵樹撿過就沒有了
	T.eq(T.act(st, { action = "gather", target = t1_no, with = DEAD }, 90), "在樹下撿了枯枝 4 把", "樹下撿枯枝")
	T.eq(T.count(st, DW), 4, "枯枝在身上")
	T.eq(T.act(st, { action = "gather", target = t1_no, with = DEAD }, 90), t1_no .. " 樟樹上現在沒有採得到的枯枝，沒採", "同一棵樹撿過就沒有了")
	-- 2、3 撿石塊、敲出尖石
	walk(st, T.at(vector.offset(g, 0, 0, 6)))
	T.eq(T.act(st, { action = "gather", target = { "碎石", col = "地勢" }, with = T.method("gather:stone") }, 90), "撿了石塊 2 塊", "撿石塊")
	-- 站在碎石上（比四周高一格）身邊沒有生火的空地：走回平台中間
	walk(st, T.at(g))
	T.eq(T.craft(st, "knap", { timeout = 150 }), "做好了：打石", "敲出尖石")
	-- 4 用尖石削木柄：枯枝×2；尖石削要花刀的 WORK_X 倍
	local x = island_items.work_x("island_items:sharp_stone")
	T.check(x > 1, "尖石比刀慢")
	-- 木柄有兩條做法（枝柴、枯枝）：寫的是用枯枝的那一條，世界不替他挑湊得齊的
	local handle_with = T.with(st, "handle_deadwood")
	island_actors.apply_intent(st, { action = "craft", target = T.method("handle_deadwood"), with = handle_with })
	T.eq(st.act.kind, "busy", "沒有刀，尖石也削得了木柄：" .. tostring(st.wake))
	T.check(math.abs(st.act.left - 30 * x * 60) < 30, "削木柄的時間＝刀的 " .. x .. " 倍（" .. st.act.left .. " 秒）")
	T.wait(function() return st.act.kind == "idle" end, 200, "削木柄")
	T.eq(st.wake, "做好了：木柄", "木柄削好了")
	T.eq(T.count(st, DW), 2, "用掉兩把枯枝")
	-- 5 削火鑽：枯枝×2
	T.eq(T.craft(st, "fire_drill", { timeout = 150 }), "做好了：火鑽", "火鑽削好了")
	T.eq(T.count(st, DRILL), 1, "火鑽在身上")
	T.eq(T.count(st, DW), 0, "枯枝用完了")

	-- 沒有柴、沒有火絨：with 少了哪一類就照實講哪一類
	T.eq(T.act(st, fire_intent(DRILL)), "with 沒寫柴，沒生火", "沒有柴")
	local BUSH_WAY = T.method("gather:bush")
	for i, what in ipairs({ "採月桃", "另一叢月桃" }) do
		local no = T.cell(st, bushes[i])
		walk(st, no)
		T.check(T.act(st, { action = "gather", target = no, with = BUSH_WAY }, 90):find("纖維 3", 1, true), what)
	end
	local t2_no = T.cell(st, t2)
	walk(st, t2_no)
	T.eq(T.act(st, { action = "gather", target = t2_no, with = DEAD }, 90), "在樹下撿了枯枝 4 把", "到另一棵樹下再撿")
	-- 火鑽要火絨：with 沒寫火絨，世界不替他從身上拿纖維（回報列出身上的火絨）
	T.eq(T.act(st, fire_intent(DRILL, DW)), "with 沒寫火絨；身上的火絨有 " .. T.item(st, "island_items:fiber") .. " 纖維（一束），沒生火", "沒寫火絨")
	T.eq(T.count(st, "island_items:fiber"), 6, "纖維沒動")

	-- 淋著雨：鑽不出火，火鑽照耗一次，柴和火絨還在
	local ig
	for _, i in ipairs(island_items.IGNITERS) do
		ig = i.item == DRILL and i or ig
	end
	island_weather.force.rate = 10
	T.eq(T.act(st, fire_intent(DRILL, DW, "island_items:fiber"), 90), ig.fail_rain, "淋著雨鑽不出火")
	T.eq(T.count(st, DW), 4, "柴還在")
	T.eq(T.count(st, "island_items:fiber"), 6, "火絨還在")
	island_weather.force.rate = 0
	-- 7 鑽木取火：天乾時不一定一次就成（固定種子的亂數），試到成為止
	local tries, said = 1, nil
	for _ = 1, 15 do
		said = T.act(st, fire_intent(DRILL, DW, "island_items:fiber"), 90)
		tries = tries + 1
		if said:find("^火生起來了，在 ") then
			break
		end
		T.eq(said, ig.fail, "沒鑽出火的回報")
	end
	T.check(said:find("^火生起來了，在 %(.-%)，是 %[%d+%]$"), "鑽木取火生起來了（試了 " .. (tries - 1) .. " 次）：" .. said)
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
	-- with 寫的取火的東西是身邊那堆火的編號（引火）
	local second = spot(st)
	island_actors.apply_intent(st, { action = "start_fire", with = T.node(st, "group:fire") .. " " .. T.item(st, DW), at = T.at(second) })
	T.check(st.act.kind == "busy" and st.act.left == 5 * 60, "用身邊的火引火：5 分鐘（" .. tostring(st.wake) .. "）")
	T.wait(function() return st.act.kind == "idle" end, 60, "引火")
	T.check(st.wake:find("火生起來了，在 " .. T.at(second) .. "，是 [", 1, true) == 1, "從燒著的火引出另一堆：" .. st.wake)
	T.check(core.get_item_group(core.get_node(second).name, "fire") > 0, "火生在他寫的那一格")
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
	T.eq(T.craft(st, "twine_fiber"), "做好了：搓繩", "搓繩")
	T.eq(T.craft(st, "stone_axe"), "做好了：石斧", "木柄、尖石、繩子綁成石斧")
	-- 11 砍樹：石斧砍得倒，時間是鐵斧的 WORK_X 倍
	local ax = island_items.work_x("island_items:stone_axe")
	walk(st, t1_no)
	island_actors.snapshot(st)
	island_actors.apply_intent(st, { action = "chop_tree", target = t1_no, with = T.item(st, "island_items:stone_axe") })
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
	local le = T.animal(sp, vector.offset(g, dx, 0.5, dz))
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
	-- 沒寫（R1）、寫名字（R2）、山豬沒寫利器（R9）、鋤頭不是利器、屍體在幾步外（R5）：都沒動手、沒有進度
	local boar = carcass_at(a, c.pos)
	T.eq(T.act(a, { action = "butcher" }, 30), "沒寫要解體哪一具，沒動手", "解體沒寫對象")
	T.eq(T.intent(a, { action = "butcher", target = "山豬" }, 30), "對象寫的是「山豬」，沒有編號，沒動手", "解體寫名字")
	T.eq(T.act(a, { action = "butcher", target = boar }, 30), "with 沒寫利器，沒動手", "徒手解不開山豬")
	a.held = { { name = "island_items:hoe", count = 1 } }
	local hoe = T.item(a, "island_items:hoe")
	T.eq(T.act(a, { action = "butcher", target = boar, with = hoe }, 30),
		"with 寫的 " .. hoe .. " 鋤頭不是這個動作用得上的東西，沒動手", "鋤頭不是利器")
	a.held = { { name = "island_items:sharp_stone", count = 1 } }
	local stone = T.item(a, "island_items:sharp_stone")
	local stood = a.obj:get_pos()
	local w = T.act(a, { action = "butcher", target = boar, with = stone }, 30)
	T.check(w:find(boar .. " 山豬的屍體在", 1, true) == 1 and w:find("，伸手搆不到，沒動手$"), "屍體在幾步外：" .. w)
	T.check(vector.distance(a.obj:get_pos(), stood) < 1, "不替他走到屍體旁邊")
	T.eq(island_carcass.read(c.pos).done_min, 0, "沒做成就沒有進度")

	-- 尖石：走到屍體旁邊，做一輪
	walk(a, boar)
	island_actors.snapshot(a)
	island_actors.apply_intent(a, { action = "butcher", target = boar, with = stone })
	T.wait(function() return a.act.kind == "work" end, 30, "在屍體旁邊動手")
	T.eq(a.act.zh, "在解體山豬的屍體", "別人看到的是在解體")
	T.wait(function() return a.act.kind == "idle" end, 120, "做完一輪")
	w = a.wake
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
	w = T.act(b, { action = "butcher", target = carcass_at(b, c.pos), with = T.item(b, "island_items:knife") }, 120)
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
	T.eq(T.act(b, { action = "butcher", target = carcass_at(b, c.pos), with = T.item(b, "island_items:knife") }, 30),
		"山豬的屍體上的肉和皮都已經取完了", "取完了再解")
	T.check(seen(b):find("皮已經剝掉，肉已經割光", 1, true), "解完的樣子：" .. seen(b))
	-- 對象在場、但不是屍體
	local crab = T.animal("crab", vector.offset(g, 0, 0.5, 5))
	T.sleep(1)
	local crab_no = animal_no(b, crab)
	w = T.act(b, { action = "butcher", target = crab_no, with = T.item(b, "island_items:knife") }, 30)
	T.check(w:find(crab_no .. " 椰子蟹在", 1, true) == 1 and w:find("，可是牠不是動物的屍體，沒動手$"), "活的動物不能解體：" .. tostring(w))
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
	local deer = dead_animal(g, "deer", -4, 0)
	local st = T.actor(g, {}, { name = "甲某" })
	T.sleep(1)
	-- 屍體在幾步外（R5）：照實講它在哪，不替他走過去
	local deer_no, hen_no = carcass_at(st, deer.pos), carcass_at(st, hen.pos)
	local stood = st.obj:get_pos()
	local w = T.act(st, { action = "pick_up", target = deer_no }, 30)
	T.check(w:find(deer_no .. " 梅花鹿的屍體在", 1, true) == 1 and w:find("，伸手搆不到，沒拿$"), "鹿的屍體在幾步外：" .. w)
	T.check(vector.distance(st.obj:get_pos(), stood) < 1, "不替他走到屍體旁邊")
	T.eq(T.intent(st, { action = "pick_up", target = "雞的屍體" }, 30), "對象寫的是「雞的屍體」，沒有編號，沒拿", "拿取寫名字")
	walk(st, deer_no)
	T.eq(T.act(st, { action = "pick_up", target = deer_no }, 30), "梅花鹿的屍體太重，扛不動", "一頭鹿超過負重")
	walk(st, hen_no)
	T.eq(T.act(st, { action = "pick_up", target = hen_no }, 60), "把 " .. hen_no .. " 雞的屍體扛起來了", "雞整隻扛得走")
	T.check(st.carcass and st.carcass.sp == "chicken", "扛在身上")
	T.eq(island_carcass.read(hen.pos), nil, "原地那一具不在了")
	T.check(math.abs(island_actors.carried_kg(st) - hen_kg) < 1e-6, "重量算在身上（" .. hen_kg .. " 公斤）")
	local held = table.concat(island_actors.snapshot(st)["身上"], "｜")
	T.check(held:find("扛著雞的屍體（還新鮮）", 1, true), "身上欄看得到：" .. held)
	walk(st, deer_no)
	T.eq(T.act(st, { action = "pick_up", target = deer_no }, 30), "身上已經扛著雞的屍體，沒辦法再扛一具", "一次一具")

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
	T.eq(T.act(back, { action = "put_down", target = { "雞的屍體", col = "身上" } }, 30), "把雞的屍體放下了", "放下")
	T.eq(back.carcass, nil, "身上沒有了")
	local put = island_carcass.near(vector.offset(g, 0, 0, 6), 2)[1]
	T.check(put and put.rec.sp == "chicken" and put.rec.t == hen.rec.t, "同一具放在腳邊，什麼時候死的照舊")
	T.eq(island_actors.carried_kg(back), 0, "身上輕了")

	-- 徒手解得開，沒有皮
	-- 3 公斤以下的小動物：with 不寫＝徒手
	w = T.act(back, { action = "butcher", target = carcass_at(back, put.pos) }, 120)
	T.eq(w, "把雞的屍體解體完了，得到生雞肉×" .. hen_meat .. "、羽毛×1", "徒手解雞")
	T.eq(T.count(back, hen_item), hen_meat, "雞肉到手")
	for _, h in ipairs(island_items.HIDES) do
		T.eq(T.count(back, h.item), 0, "雞沒有皮")
	end

	-- 解過的還是扛得走，輕了；扛著屍體的人死了：屍體落在原地
	local bones = carcass_at(back, put.pos)
	T.eq(T.act(back, { action = "pick_up", target = bones }, 60), "把 " .. bones .. " 雞的屍體扛起來了", "解過的還扛得走")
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
	local c1_no = carcass_at(st, c1.pos)
	walk(st, c1_no)
	local w = T.act(st, { action = "butcher", target = c1_no, with = T.item(st, "island_items:knife") }, 120)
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
		T.eq(T.act(st, { action = "eat", target = T.item(st, spoiled) }, 60), "吃了一塊發臭的生山羌肉，又酸又臭", "吃得下去")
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
	-- 腐爛、只剩骨骸照實講，搆不搆得到都一樣（那一具在幾步外，世界不替他走過去）
	T.eq(T.act(st, { action = "butcher", target = carcass_at(st, c2.pos), with = T.item(st, "island_items:knife") }, 30),
		"山羌的屍體已經腐爛，割不出能用的肉和皮", "腐爛的解不了")
	T.eq(island_carcass.read(c2.pos).meat_left, c2.rec.meat_total, "沒取到東西")
	T.wait(function() return core.get_node(c2.pos).name:find("carcass_muntjac_decay", 1, true) end, 50, "畫面上的樣子換成腐爛")

	-- 過四十幾天：只剩骨骸
	island_clock.advance(40 * 86400)
	T.check(seen(st):find("一具山羌的骨骸（", 1, true), "過四十幾天：" .. seen(st))
	T.eq(T.act(st, { action = "butcher", target = carcass_at(st, c2.pos), with = T.item(st, "island_items:knife") }, 30),
		"山羌的骨骸上沒有肉和皮可取", "骨骸")
	T.wait(function() return core.get_node(c2.pos).name:find("carcass_muntjac_bones", 1, true) end, 50, "畫面上的樣子換成白骨")
	T.remove(st)
end)

case("皮骨角（SPEC §3.5.3）：獸皮刮成生皮、鞣成皮革要在火邊；皮革縫成水囊就是裝水的容器；骨頭磨針、錐、魚鉤；鹿角在鍋裡煎成膠", function()
	local p = T.flat(262, 150)
	T.fine_weather()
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
	T.eq(T.craft(st, "bone_awl"), "做好了：骨錐", "刀削骨錐")
	T.eq(T.craft(st, "bone_needle"), "做好了：骨針", "骨針")
	T.eq(T.count(st, "island_items:bone_needle"), 3, "一根骨頭磨三根針")
	T.eq(T.craft(st, "bone_hook"), "做好了：骨魚鉤", "魚鉤")
	-- 皮囊：刀、骨錐都扎得了孔，用哪一件是 with 寫的那一件；縫好就是空水囊
	T.eq(T.craft(st, "leather_waterskin", { timeout = 150 }), "做好了：皮囊", "皮革縫成水囊")
	T.eq(T.count(st, "island_items:leather"), 0, "皮革用掉了")
	T.eq(T.count(st, "island_items:waterskin_empty"), 1, "做出來的是空水囊（裝水的容器）")
	T.remove(st)

	-- 煎膠：要空鍋、要在火邊。with 少了哪一類就講哪一類；火在幾步外搆不到也照實講，不替他走過去
	local ANTLER = "island_items:antler"
	st = T.actor(p, { { name = ANTLER, count = 2 } })
	T.sleep(1)
	T.eq(T.craft(st, "antler_glue"), "with 沒寫燒著的火，什麼也沒做", "沒有火")
	local fire = vector.offset(p, 6, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	T.sleep(1)
	local w = T.craft(st, "antler_glue")
	T.check(w:find("^with 沒寫") and not w:find("燒著的火", 1, true) and w:find("，什麼也沒做$"), "沒有鍋：" .. w)
	st.held[#st.held + 1] = { name = "island_items:iron_pot", count = 1 }
	T.sleep(1)
	local fire_no = T.node(st, "group:fire")
	w = T.craft(st, "antler_glue")
	T.check(w:sub(1, #fire_no) == fire_no and w:find("在東 6 公尺外 " .. T.at(fire) .. "，伸手搆不到，什麼也沒做", 1, true), "火搆不到（R5）：" .. w)
	T.check(vector.distance(st.obj:get_pos(), p) < 1, "不替他走到火邊")
	T.eq(T.count(st, ANTLER), 2, "角沒動")
	T.go_node(st, "group:fire")
	T.eq(T.craft(st, "antler_glue", { timeout = 200 }), "做好了：煎膠", "兩支鹿角煎成一塊膠")
	T.eq(T.count(st, ANTLER), 0, "角用掉了")
	T.eq(T.count(st, "island_items:iron_pot"), 1, "鍋還在")
	T.remove(st)

	-- 刮皮、鞣皮：獸皮認的是小、中、大張（hide 群組）；中張刮得三張生皮
	st = T.actor(vector.offset(fire, -1, 0, 0), { { name = "island_items:hide_medium", count = 1 }, { name = "island_items:sharp_stone", count = 1 },
		{ name = "island_items:fat", count = 1 } })
	T.sleep(1)
	T.eq(T.craft(st, rid("island_items:rawhide", "island_items:hide_medium"), { timeout = 1200 }), "做好了：刮皮", "尖石刮皮")
	T.eq(T.count(st, "island_items:rawhide"), 3, "中張獸皮刮出三張生皮")
	T.eq(T.craft(st, "tan_leather", { timeout = 400 }), "做好了：鞣皮", "在火邊鞣皮、燻皮")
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
	T.check(T.act(st, { action = "till", at = T.at(p), with = T.item(st, "island_items:hoe") }, 120):find("^用鋤頭把"), "整地：" .. tostring(st.wake))
	T.eq(T.act(st, { action = "sow", target = T.item(st, "island_items:ramie_root"), to = "整好的空田" }, 60), "把一把苧麻宿根種進田裡了", "種宿根")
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
	T.eq(T.act(st, { action = "harvest", target = "田裡的苧麻" }, 60), "把身邊熟了的苧麻收下來了", "割苧麻")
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
	T.eq(T.craft(st, "weave_strip"), "with 沒寫織布機，什麼也沒做", "沒有織布機")
	T.eq(T.count(st, "island_items:thread"), 2, "線沒動")
	st.held = { { name = "island_nodes:loom", count = 1 }, { name = "island_items:thread", count = 2 } }
	T.sleep(1)
	local loom_at = vector.offset(feet(st), 0, 0, -1)
	local placed = T.act(st, { action = "place", target = T.item(st, "island_nodes:loom"), at = T.at(loom_at) }, 30)
	T.check(placed:find("^把織布機安好了，在 " .. T.at(loom_at):gsub("%p", "%%%0") .. "，是 %[%d+%]$"), "擺織布機：" .. placed)
	T.eq(T.craft(st, "weave_strip", { timeout = 200 }), "做好了：織布條", "在織布機旁邊織一幅布條")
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
	local function light()
		return T.act(st, { action = "start_fire", with = T.items(st, "island_items:flint_steel", "island_items:branches"),
			at = T.at(spot(st)) }, 40)
	end
	T.eq(T.craft(st, "boil_salt", { timeout = 40 }), "with 沒寫燒著的火，什麼也沒做", "沒有火")
	T.check(light():find("^火生起來了，在 "), "生火：" .. tostring(st.wake))
	T.eq(T.craft(st, "boil_salt", { timeout = 40 }), "with 沒寫海水，什麼也沒做", "火邊沒有海水：不替人去找海")
	T.eq(T.count(st, "island_items:branches"), 5, "柴只用了生火的那一根")
	-- 把身邊那一排換成海水（等於火生在海邊）
	local base = vector.round(st.obj:get_pos())
	for dz = -1, 1 do
		core.set_node(vector.offset(base, 2, -1, dz), { name = "island_nodes:sea_water_source" })
	end
	T.sleep(1)
	T.eq(T.craft(st, "boil_salt", { timeout = 700 }), "做好了：煎鹽", "在海邊火邊用鐵鍋煎鹽")
	T.eq(T.count(st, CRUDE), 1, "煎出一斤粗鹽")
	T.eq(T.count(st, "island_items:branches"), 6 - 1 - 3, "生火一根、煎鹽一路添三根柴")
	T.eq(T.count(st, "island_items:iron_pot"), 1, "鍋還在")
	local r = recipe("boil_salt")
	T.check(r.mins >= 14 * 60 and r.mins <= 15 * 60, "一斤要煎十四個多小時（約 17 公升海水）：" .. r.mins)
	-- 醃：用鹽、用粗鹽各是一條做法，寫哪一條就用哪一種鹽
	T.eq(T.craft(st, rid("island_items:fish_salted", SALT), { timeout = 60 }), "做好了：醃魚", "一斤鹽醃四斤魚")
	T.eq(T.count(st, "island_items:fish_salted"), 4, "四斤鹹魚")
	T.eq(T.count(st, "island_items:fish_raw"), 0, "生魚用掉了")
	T.eq(T.count(st, SALT), 0, "用的是船上的鹽")
	T.eq(T.craft(st, rid("island_items:venison_salted", CRUDE), { timeout = 60 }), "做好了：醃鹿肉", "粗鹽也能醃")
	T.eq(T.count(st, "island_items:venison_salted"), 5, "一斤鹽醃五塊鹿肉（鹽比肉約 1:4）")
	T.eq(T.count(st, CRUDE), 0, "粗鹽用掉了")
	-- 煎了十幾個小時，原來那堆火早燒完了：再生一堆烤鹹魚
	T.check(light():find("^火生起來了，在 "), "再生一堆火：" .. tostring(st.wake))
	T.eq(T.craft(st, rid("island_items:fish_cooked", "island_items:fish_salted"), { timeout = 60 }), "做好了：烤鹹魚", "鹹魚烤得熟")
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
	-- 走到挨著海的那一排沙上（浪打得到的才撿得到），target 寫「地勢」欄腳下那塊沙地的編號
	walk(st, T.at(vector.offset(g, 5, 0, 0)))
	local SAND = { "沙", col = "地勢" }
	local SHELL_WAY, CORAL_WAY = T.method("gather:shell"), T.method("gather:coral_stone")
	T.eq(T.act(st, { action = "gather", target = SAND, with = SHELL_WAY }, 90), "在沙灘上撿了貝殼 6 斤", "沙灘上撿貝殼")
	T.eq(T.intent(st, { action = "gather", target = "蚵殼", with = SHELL_WAY }, 30), "對象寫的是「蚵殼」，沒有編號，沒採", "寫名字不認")
	T.eq(T.act(st, { action = "gather", target = SAND, with = SHELL_WAY }, 90), "在沙灘上撿了貝殼 6 斤", "再撿一次貝殼")
	T.eq(T.act(st, { action = "gather", target = SAND, with = CORAL_WAY }, 90), "在沙灘上撿了珊瑚石 2 塊", "沙灘上撿珊瑚石")
	T.eq(T.act(st, { action = "gather", target = SAND, with = CORAL_WAY }, 90), "在沙灘上撿了珊瑚石 2 塊", "再撿兩塊")
	T.eq(T.count(st, SHELL), 12, "十二斤貝殼")
	-- 回到草地上（沙灘離海太近，草地才好堆）
	walk(st, T.at(vector.offset(g, -2, 0, 0)))
	local base = vector.round(st.obj:get_pos())
	local north, south = vector.offset(base, 0, 0, -1), vector.offset(base, 0, 0, 1)
	local function heap(id, at)
		return T.craft(st, id, { at = at, extra = T.item(st, "island_items:flint_steel"), timeout = 90 })
	end
	local function built(w, zh, at)
		return w:find("^做好了：" .. zh .. "，立在 " .. T.at(at):gsub("%p", "%%%0") .. "，是 %[%d+%]$") ~= nil
	end
	T.eq(heap("lime_heap_shell"), "沒寫做在哪一格，什麼也沒做", "要講堆在哪一格")
	local unlit = T.craft(st, "lime_heap_shell", { at = north })
	T.check(unlit:find("with 沒寫取火的東西；身上的取火的東西有 " .. T.item(st, "island_items:flint_steel"), 1, true) == 1
		and unlit:find("，什麼也沒做$"), "堆好就要點：with 沒寫取火的東西：" .. unlit)
	T.eq(T.count(st, SHELL), 12, "貝殼沒動")
	T.eq(core.get_node(north).name, "air", "北邊還是空的")
	T.check(built(heap("lime_heap_shell", north), "燒石灰", north), "貝殼和柴堆起來點著：" .. tostring(st.wake))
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
	T.check(built(heap("lime_heap_coral_stone", south), "燒石灰", south), "珊瑚石也堆得成：" .. tostring(st.wake))
	T.eq(core.get_node(south).name, HEAP, "南邊是燒著的石灰堆")
	T.eq(T.count(st, CORAL), 1, "用了三塊珊瑚石")
	island_weather.force = { rate = 10, temp = 25, wind = 2 }
	T.wait(function() return core.get_node(south).name == "air" end, 15, "露天下雨，石灰堆被澆熄")
	T.eq(on_ground(south, CORAL, 1.5), 3, "殼沒燒透：留下原來的三塊珊瑚石")
	T.eq(on_ground(south, LIME, 1.5), 0, "沒有石灰")
	island_weather.force = { rate = 0, temp = 25, wind = 2 }
	-- 三合土牆：三擔土拌十斤石灰夯起來
	for _, d in ipairs(T.drops(st, LIME)) do
		local got = T.act(st, { action = "pick_up", target = Rf.tag(d.no), count = "全部" }, 30)
		T.check(got:find("^撿起了 %[%d+%] 石灰"), "撿石灰：" .. got)
	end
	T.eq(T.count(st, LIME), 7, "撿起七斤石灰")
	-- 土堆在幾步外的地上（R5）：材料搆不到，沒做；不替他走過去、不替他搬
	local pile = vector.offset(vector.round(st.obj:get_pos()), 0, 0, 6)
	core.add_item(pile, "island_items:dirt_pile 3")
	T.sleep(1)
	local stood = st.obj:get_pos()
	local dirt = Rf.tag(T.drops(st, "island_items:dirt_pile")[1].no)
	local wall_at = vector.offset(feet(st), -1, 0, 0)
	local w = T.craft(st, "lime_earth_wall", { ground = true, at = wall_at, timeout = 60 })
	T.check(w:sub(1, #dirt) == dirt and w:find("，伸手搆不到，什麼也沒做$"), "地上的土堆搆不到：" .. w)
	T.check(vector.distance(st.obj:get_pos(), stood) < 1, "人沒有走過去")
	T.eq(T.count(st, LIME), 7, "石灰沒動")
	T.eq(core.get_node(wall_at).name, "air", "牆沒砌")
	-- 自己走到土堆旁邊；落點是他現在站的地方西邊那一格
	T.intent(st, { action = "walk", target = dirt }, 60)
	base = feet(st)
	-- 落點由他寫：挑他身邊離土堆最遠的那一格（不壓在土堆上）
	wall_at = nil
	for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local c = vector.offset(base, d[1], 0, d[2])
		if not wall_at or vector.distance(c, pile) > vector.distance(wall_at, pile) then
			wall_at = c
		end
	end
	T.eq(T.craft(st, "lime_earth_wall", { ground = true, at = wall_at, timeout = 60 }), "材料不夠，缺石灰，什麼也沒做", "石灰不夠十斤")
	island_actors.add_to_held(st, LIME, 3)
	T.check(built(T.craft(st, "lime_earth_wall", { ground = true, at = wall_at, timeout = 200 }), "三合土牆", wall_at),
		"夯三合土牆：" .. tostring(st.wake))
	T.eq(core.get_node(wall_at).name, "island_nodes:lime_earth_wall", "他寫的那一格是三合土牆")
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
	-- 站在麥田旁邊（六格麥是一排）：收成要伸手搆得到那塊田
	local st = T.actor(vector.offset(cells[3], 1, 0, 0), {})
	T.sleep(1)
	T.eq(T.act(st, { action = "harvest", target = "田裡的小麥" }, 120), "把身邊熟了的小麥收下來了", "收麥")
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
	T.eq(T.act(st, { action = "harvest", target = "田裡的稻子" }, 180), "把身邊熟了的稻子收下來了", "收稻")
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
	local hoe = T.item(st, "island_items:hoe")
	T.check(T.act(st, { action = "till", at = T.at(feet(st)), with = hoe }, 120):find("^用鋤頭把"), "整地：" .. tostring(st.wake))
	T.eq(T.act(st, { action = "sow", target = T.item(st, "island_items:watermelon"), to = "整好的空田" }, 120), "把一顆西瓜種進田裡了", "種西瓜")
	T.eq(T.count(st, "island_items:watermelon"), 0, "用掉一顆")
	-- 北邊兩格再整一塊：at 寫的是他挑的那一格
	T.check(T.act(st, { action = "till", at = T.at(vector.offset(feet(st), 0, 0, -2)), with = T.item(st, "island_items:hoe") }, 120)
		:find("^用鋤頭把"), "再整一塊：" .. tostring(st.wake))
	-- 新整的那一塊在三公尺外：種之前自己走到田邊（世界不替他走）
	T.go(st, "整好的空田")
	T.eq(T.act(st, { action = "sow", target = T.item(st, "island_items:sugarcane"), to = "整好的空田" }, 120), "把一根甘蔗種進田裡了", "種甘蔗")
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
	T.fine_weather()
	core.set_node(vector.offset(p, 1, 0, 1), { name = "island_nodes:campfire" })
	T.sleep(1)
	local w = T.craft(st, "slice_watermelon")
	T.check(w:find("^with 沒寫") and w:find("，什麼也沒做$"), "沒有刀切不了：" .. w)
	T.eq(T.craft(st, "mill_wheat"), "with 沒寫木臼，什麼也沒做", "沒有臼舂不了")
	T.eq(T.craft(st, "boil_sugar"), "with 沒寫木臼，什麼也沒做", "有鍋沒有木臼：熬不了糖")
	T.eq(counts(st, { "island_items:watermelon", "island_items:wheat", "island_items:sugarcane" }), "1,2,10", "材料都沒動")
	st.held[#st.held + 1] = { name = "island_items:mortar", count = 1 }
	st.held[#st.held + 1] = { name = "island_items:knife", count = 1 }
	T.sleep(1)
	T.eq(T.craft(st, "mill_wheat"), "做好了：舂麥", "舂麥")
	T.eq(T.count(st, "island_items:flour"), 2, "兩斤麥兩斤粉")
	T.eq(T.craft(st, "flatbread"), "做好了：烙麵餅", "烙餅")
	T.eq(T.count(st, "island_items:flatbread"), 4, "一斤粉四張")
	T.eq(T.craft(st, "boil_sugar", { timeout = 240 }), "做好了：熬糖", "熬糖")
	T.eq(T.count(st, "island_items:brown_sugar"), 6, "十根蔗六塊糖")
	local pot = island_actors.entry_by_name(st, "island_items:iron_pot")
	local mortar = island_actors.entry_by_name(st, "island_items:mortar")
	T.check((pot.used or 0) > 0 and (mortar.used or 0) > 0, "鍋和木臼兩樣都磨損")
	T.eq(T.craft(st, "steamed_cake"), "做好了：蒸糕", "蒸糕")
	T.eq(T.count(st, "island_items:steamed_cake"), 6, "一籠六塊")
	T.eq(T.count(st, "island_items:egg"), 1, "用掉四顆蛋")
	T.eq(T.craft(st, "roast_egg"), "做好了：煨雞蛋", "煨雞蛋")
	-- 生金瓜不是能直接吃的東西
	local raw = T.item(st, "island_items:pumpkin")
	w = T.act(st, { action = "eat", target = raw })
	T.check(w:sub(1, #raw) == raw and w:find("在身上，可是它不是能直接吃的東西，沒吃$"), "生金瓜不能直接吃：" .. w)
	T.eq(T.count(st, "island_items:pumpkin"), 1, "金瓜還在")
	T.eq(T.craft(st, "roast_pumpkin"), "做好了：煨金瓜", "煨金瓜")
	T.eq(T.count(st, "island_items:pumpkin_cooked"), 4, "一顆四份")
	T.eq(T.craft(st, "slice_watermelon"), "做好了：切西瓜", "切西瓜")
	T.eq(T.count(st, "island_items:watermelon_slice"), 8, "一顆八片")
	-- 喝奶：竹筒留著
	T.eq(T.act(st, { action = "eat", target = T.item(st, "island_items:bamboo_tube_goat_milk") }), "喝了一筒羊奶", "喝羊奶")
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
	local north, south, east = vector.offset(p, 0, 0, -1), vector.offset(p, 0, 0, 1), vector.offset(p, 1, 0, 0)
	T.eq(T.craft(st, "chew_wine"), "沒寫做在哪一格，什麼也沒做", "就地擺的要寫擺在哪一格")
	local far_at = vector.offset(p, 7, 0, 0)
	T.eq(T.craft(st, "chew_wine", { at = far_at }), T.at(far_at) .. " 離這裡 7 公尺，伸手搆不到，什麼也沒做", "那一格太遠：不替他走過去")
	T.eq(counts(st, { "island_items:rice", "island_items:bamboo_tube_empty" }), "2,4", "米和竹筒沒動")
	local w = T.craft(st, "chew_wine", { at = north, timeout = 180 })
	T.check(w:find("做好了：釀酒，立在 " .. T.at(north), 1, true) == 1, "釀酒：" .. w)
	T.eq(T.count(st, "island_items:rice"), 1, "用掉一斤米")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 2, "用掉兩個竹筒")
	local at = core.find_node_near(p, 3, { "island_nodes:wine_tubes" })
	T.check(at, "那一格擺著釀著酒的竹筒")
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("釀著酒的竹筒", 1, true) and snap:find("還在發", 1, true), "快照看得到、還在發：" .. snap)
	-- 第二堆：還沒發好就收
	w = T.craft(st, "chew_wine", { at = south, timeout = 180 })
	w = T.act(st, { action = "pick_up", target = T.cell(st, south) }, 60)
	T.check(w:find("竹筒×2", 1, true) and w:find("收不回來", 1, true), "沒成就收：竹筒拿回來、米沒了：" .. w)
	T.eq(T.count(st, "island_items:bamboo_tube_wine"), 0, "沒有酒")
	T.eq(T.count(st, "island_items:rice"), 0, "米沒了")
	-- 收的是寫了編號的南邊那一堆，北邊那一堆留著等
	local left = core.find_nodes_in_area(vector.offset(p, -3, -1, -3), vector.offset(p, 3, 1, 3), { "island_nodes:wine_tubes" })
	T.eq(#left, 1, "收掉一堆、還留著一堆")
	T.check(vector.equals(left[1], north), "留著的是北邊那一堆")
	at = left[1]
	island_clock.advance(3 * DAY)
	T.eq(island_nodes.ripen(at), "island_nodes:wine_tubes", "三天：還沒成")
	island_clock.advance(1.1 * DAY)
	T.eq(island_nodes.ripen(at), "island_nodes:wine_tubes_done", "四天：成了")
	w = T.act(st, { action = "pick_up", target = T.cell(st, at) }, 60)
	T.check(w:find("把發好的酒收了起來", 1, true), "收酒的回報：" .. w)
	T.eq(T.count(st, "island_items:bamboo_tube_wine"), 2, "兩筒酒")
	T.eq(T.act(st, { action = "eat", target = T.item(st, "island_items:bamboo_tube_wine") }), "喝了一筒酒，又酸又甜，帶著酒氣", "喝酒")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 3, "喝完竹筒還在")

	-- 曬架
	w = T.craft(st, rid("island_nodes:drying_pork_jerky"), { at = east })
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
	w = T.act(st, { action = "pick_up", target = T.cell(st, rack) }, 60)
	T.check(w:find("豬肉脯", 1, true), "收肉脯：" .. w)
	T.eq(T.count(st, "island_items:pork_jerky"), 6, "六塊肉脯")
	T.eq(T.count(st, "island_items:bamboo_pole"), 3, "竹竿拿回來")
	T.remove(st)
end)
