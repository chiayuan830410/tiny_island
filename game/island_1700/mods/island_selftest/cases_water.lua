-- 人與水邊（SPEC §4.1／§4.3）：不會不知不覺走進深水、泡進去爬得出來；
-- 以及觀察者才看得到的標示（SPEC §10）。

local case, T = island_selftest.case, island_selftest.T

-- 在平地挖一個直壁的深水池（5×5、深 3 格，水面比岸低一格）；回傳池心與岸的高度
local function pool(cx, cz, water)
	local g = T.flat(cx, cz)
	for dx = -6, 6 do
		for dz = -6, 6 do
			local inside = math.abs(dx) <= 2 and math.abs(dz) <= 2
			for y = g.y - 5, g.y + 3 do
				local name = "air"
				if y < g.y then
					name = "island_nodes:dirt"
					if inside and y >= g.y - 4 then
						name = y <= g.y - 2 and water or "air"
					end
				end
				core.set_node({ x = g.x + dx, y = y, z = g.z + dz }, { name = name })
			end
		end
	end
	return g
end

case("水邊：泡在深水裡，一格高的直岸爬得上去", function()
	local g = pool(300, 40, "island_nodes:water_source")
	local st = T.actor({ x = g.x, y = g.y - 3, z = g.z }, {})
	T.wait(function() return st.in_water end, 10, "人在水裡")
	-- 人在水面載浮載沉，剛好浮出水面的那一瞬間不算在水裡：等幾秒內講到就算（單看一瞬間偶爾會落空）
	local feel
	T.wait(function()
		feel = table.concat(island_actors.snapshot(st)["身體"], "｜")
		return feel:find("踩不到底", 1, true) or feel:find("頭浸在水裡", 1, true)
	end, 6, "深水講的是踩不到底")
	-- 上岸寫岸上那一格的座標（D70：目的地寫編號、座標或方位詞；「岸邊」這種名字世界不認）
	T.intent(st, { action = "walk", target = T.at(vector.offset(g, 4, 0, 0)) }, 60)
	T.check(not st.dead, "沒有淹死")
	T.check(not st.in_water, "上岸了（剛剛：" .. tostring(st.wake) .. "）")
	T.remove(st)
end)

case("水邊：說要去溪邊，停在岸上不走進水裡", function()
	local g = pool(300, 80, "island_nodes:water_source")
	local st = T.actor({ x = g.x + 5.5, y = g.y, z = g.z }, {})
	T.go(st, "流水", nil, 60) -- walk 寫水那一行的編號
	T.check(not st.in_water, "人沒有泡進水裡（剛剛：" .. tostring(st.wake) .. "）")
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FRESH), "伸手搆得到水")
	T.check(st.obj:get_pos().x > g.x + 2.8, "整個人站在岸上、沒踩到水那一格（x 差 " .. (st.obj:get_pos().x - g.x) .. "）")
	T.act(st, { action = "drink", target = "流水" }, 60)
	T.check(not st.in_water, "喝水也沒有掉進去")
	T.remove(st)
end)

case("喝水的回報照喝完當下的身體講：很渴的人捧一次溪水還是渴；喝海水講明喝了多少", function()
	local g = pool(420, 80, "island_nodes:water_source")
	local st = T.actor({ x = g.x + 5.5, y = g.y, z = g.z }, {})
	T.go(st, "流水", nil, 60)
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FRESH), "在溪邊")
	-- 缺水到體重的 4%（很渴）：捧一次 1.2 公升補不回「不渴」那條線
	st.body.water_deficit = st.body.weight * 0.04
	T.eq(T.act(st, { action = "drink", target = "流水" }, 30), "捧起溪水喝了，還是渴", "很渴的人喝一次還是渴")
	st.body.water_deficit = 0
	T.eq(T.act(st, { action = "drink", target = "流水" }, 30), "捧起溪水喝了，口不渴了", "本來就不太渴的人")
	-- 沒寫要喝哪一樣（R1）、寫了名字（R2）：照實回報、一口也沒喝（D70：世界不替他挑水源）
	st.body.water_deficit = 1
	T.eq(T.intent(st, { action = "drink" }, 30), "沒寫要喝哪一樣，沒喝", "沒寫對象")
	T.eq(T.intent(st, { action = "drink", target = "溪水" }, 30), "對象寫的是「溪水」，沒有編號，沒喝", "寫了名字")
	T.check(st.body.water_deficit >= 1, "兩次都一口沒喝（缺水 " .. st.body.water_deficit .. "）")
	T.remove(st)

	local s = pool(420, 120, "island_nodes:sea_water_source")
	local sea = T.actor({ x = s.x + 5.5, y = s.y, z = s.z }, {})
	T.go(sea, "大海", nil, 60)
	local before = sea.body.water_deficit
	local w = T.act(sea, { action = "drink", target = "大海" }, 30)
	T.eq(w, "捧起海水喝了約 1 公升，又鹹又苦，更渴了", "講明喝了多少")
	T.check(math.abs(sea.body.water_deficit - before - 1.0) < 0.05, "身體算的也是 1 公升（缺水多了 " .. (sea.body.water_deficit - before) .. "）")
	T.remove(sea)
end)

case("水邊：朝著深水的方向走，會停在水邊", function()
	local g = pool(300, 120, "island_nodes:sea_water_source")
	local st = T.actor({ x = g.x - 6, y = g.y, z = g.z }, {})
	local wake = T.intent(st, { action = "walk", target = "東邊" }, 60)
	T.check(not st.in_water, "沒有走進水裡")
	T.check(tostring(wake):find("水", 1, true), "回報講到水：" .. tostring(wake))
	T.check(st.obj:get_pos().x < g.x - 3, "停在池子這一側、離水一步以上（x 差 " .. (st.obj:get_pos().x - g.x) .. "）")
	-- 緊貼著水再往前：一步都不走
	wake = T.intent(st, { action = "walk", target = "東邊" }, 60)
	T.check(tostring(wake):find("沒有往前走", 1, true), "貼著水就不走：" .. tostring(wake))
	T.remove(st)
end)

case("走路：說不清楚要去哪裡就不動", function()
	local g = T.flat(300, 160)
	local st = T.actor(g, {})
	-- 不是編號、座標、方位詞：照實講他寫了什麼（R2），不從字裡猜目的地（D70）；什麼都沒寫＝R1
	local wake = T.intent(st, { action = "walk", target = "那個地方" }, 30)
	T.eq(wake, "對象寫的是「那個地方」，沒有編號，沒有動", "寫了名字")
	T.eq(T.intent(st, { action = "walk" }, 30), "沒寫要走去哪裡，沒有動", "沒寫目的地")
	T.check(vector.distance(st.obj:get_pos(), g) < 1.5, "人沒有動")
	T.remove(st)
end)

case("觀察者：編號和船名只在名牌與字幕上，快照裡沒有", function()
	local g = T.flat(300, 200)
	local a = T.actor(g, {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, 2, 0, 0), {}, { name = "乙某" })
	a.ship, b.ship = "south", "south"
	T.check(a.obj:get_properties().nametag:find("#" .. a.id, 1, true), "名牌有編號")
	T.check(island_actors.tag(b):find("乙某#" .. b.id, 1, true), "字幕有編號")
	island_actors.do_speak(b, "有人在嗎", nil, "乙某")
	T.wait(function() return b.act.kind == "idle" end, 30, "話說完")
	local txt = core.write_json(island_actors.snapshot(a))
	T.check(txt:find("乙某", 1, true), "快照裡有他自報的名字")
	txt = txt:gsub("樹#[-%d]+,[-%d]+", "樹") -- 樹的代號是座標，跟人的編號無關
	T.check(not txt:find("#" .. b.id, 1, true) and not txt:find("#" .. a.id, 1, true), "快照裡沒有編號：" .. txt)
	T.check(not txt:find("south", 1, true) and not txt:find("船）", 1, true), "快照裡沒有船名")
	T.remove(a)
	T.remove(b)
end)

case("觀察者：全島面板與常駐摘要組得出來", function()
	local g = T.flat(300, 240)
	local a = T.actor(g, {}, { name = "丙某" })
	a.ship = "east"
	local fs = island_observer.overview_formspec()
	T.check(fs:find("東船", 1, true) and fs:find("北船", 1, true), "四艘船都有一欄")
	T.check(fs:find("goto_" .. a.id, 1, true), "人名是可以點的")
	T.check(fs:find("【動物】", 1, true), "有動物清點")
	T.check(island_observer.hud_text():find("東 1", 1, true), "摘要有各船人數：" .. island_observer.hud_text())
	T.remove(a)
end)

-- 不在這裡叫的指令（會真的改動世界）：指令名 → 為什麼
local COMMANDS_NOT_CALLED = { slice = "會真的放兩個人上島" }

case("觀察者：每個指令都叫得動，不會讓伺服器當掉", function()
	local g = T.flat(300, 260)
	local a = T.actor(g, {}, { name = "丁某" })
	a.ship = "east"
	local tier = island_speed.label()
	local called = 0
	for name, def in pairs(core.registered_chatcommands) do
		if (def.mod_origin or ""):find("^island_") and not COMMANDS_NOT_CALLED[name] then
			-- 沒帶參數、帶一個對不上的參數、指名這個角色：三種都不能炸（下指令的人不在線上也一樣）
			for _, param in ipairs({ "", "沒有這個", "丁某", tostring(a.id) }) do
				local ok, err = pcall(def.func, "不在線上的人", param)
				T.check(ok, "/" .. name .. " " .. param .. " 炸了：" .. tostring(err))
			end
			called = called + 1
		end
	end
	T.check(called >= 8, "叫到的指令數：" .. called)
	island_speed.set(island_speed.tier(tier).mult) -- /speed 換過檔，換回來
	local ok, list = core.registered_chatcommands["who"].func("不在線上的人", "")
	T.check(ok and list:find("#" .. a.id .. "　丁某", 1, true) and list:find("站著", 1, true), "/who 列得出人和他在做什麼：" .. tostring(list))
	T.remove(a)
end)

case("走路：被崖壁擋住，回報講的是地勢太陡不是樹", function()
	local g = T.flat(300, 280)
	for dz = -12, 12 do
		for y = g.y, g.y + 6 do
			for dx = 3, 4 do
				core.set_node({ x = g.x + dx, y = y, z = g.z + dz }, { name = "island_nodes:stone" })
			end
		end
	end
	local st = T.actor(g, {})
	local txt = table.concat(island_actors.snapshot(st)["地勢"], "｜")
	T.check(txt:find("東：就在旁邊，地勢陡升", 1, true) or txt:find("東：幾步外，地勢陡升", 1, true), "快照講出東邊的崖：" .. txt)
	T.check(txt:find("爬不上去", 1, true) and not txt:find("西：", 1, true), "西邊是平地、不列：" .. txt)
	local t0 = core.get_us_time()
	local wake = T.intent(st, { action = "walk", target = "東邊" }, 60)
	T.check(tostring(wake):find("太陡", 1, true), "回報：" .. tostring(wake))
	T.check((core.get_us_time() - t0) / 1e6 < 8, "立刻停下，不左右亂試")
	T.remove(st)
end)

-- 南北向的溪溝：寬 3 格、水深 depth 格，水面比岸低一格；回傳溝心的岸面高度
local function channel(cx, cz, depth, tree)
	local g = T.flat(cx, cz)
	for dx = -6, 6 do
		for dz = -6, 6 do
			for y = g.y - 5, g.y + 4 do
				local name = "air"
				if y < g.y then
					name = "island_nodes:dirt"
					if math.abs(dx) <= 1 and y >= g.y - 1 - depth then
						name = y <= g.y - 2 and "island_nodes:water_source" or "air"
					end
				end
				core.set_node({ x = g.x + dx, y = y, z = g.z + dz }, { name = name })
			end
		end
	end
	if tree then -- 岸邊正前方長一棵樹
		for y = g.y, g.y + 3 do
			core.set_node({ x = g.x + 2, y = y, z = g.z }, { name = "island_nodes:trunk_camphor" })
		end
	end
	return g
end

for _, v in ipairs({ { 1, false }, { 2, false }, { 1, true }, { 2, true } }) do
	local depth, tree = v[1], v[2]
	case(("淺水：站在 %d 格深的溪裡%s，朝岸的方向走得上去"):format(depth, tree and "、岸邊有樹" or ""), function()
		local g = channel(340 + depth * 40, tree and 120 or 40, depth, tree)
		local st = T.actor({ x = g.x, y = g.y - 1 - depth, z = g.z }, {})
		T.sleep(1)
		local p0 = st.obj:get_pos()
		if depth == 1 then
			local feel = table.concat(island_actors.snapshot(st)["身體"], "｜")
			T.check(feel:find("站在水裡", 1, true) and not feel:find("踩不到底", 1, true), "淺水講的是站在水裡：" .. feel)
		end
		local wake = T.intent(st, { action = "walk", target = "東邊" }, 240)
		local p = st.obj:get_pos()
		T.check(p.x > g.x + 2, ("上了東岸（起點 y %.1f 泡水=%s；終點 x 差 %.1f y 差 %.1f；剛剛：%s）"):format(
			p0.y - g.y, tostring(st.in_water), p.x - g.x, p.y - g.y, tostring(wake)))
		T.remove(st)
	end)
end

case("地勢：平地只講一句；水邊講得出深水在哪邊", function()
	local g = pool(300, 320, "island_nodes:water_source")
	local st = T.actor({ x = g.x - 6, y = g.y, z = g.z }, {})
	local txt = table.concat(island_actors.snapshot(st)["地勢"], "｜")
	T.check(txt:find("東：幾步外是深水", 1, true), "講出東邊的深水：" .. txt)
	T.remove(st)
end)

-- 讀不到不是空的（SPEC §7）：找地面往下看 40 公尺，比人鎖住的那一圈（往下 16–32 公尺）和感知前讀回來的
-- 範圍（上下 24 公尺）都遠。站在高處邊上時，崖下的地面那一塊不在記憶體，讀出來是 ignore，以前被當成「找不到地面」
-- 而講成平地。這裡把它排成必然（引擎設定不動）：遠海上空鋪一層地當崖下、立一根柱子，人站在柱頂，
-- 崖下那一層放在人鎖不到、感知也讀不到的那個區塊裡，等它被卸掉再看地勢
local CLIFF_SPOT = { x = 2400, z = -400 } -- 離島夠遠的海上：沒有動物會鎖到
local CLIFF_FLOOR_Y = 31                   -- 崖下的地面：區塊（16–31）的最上面一層
local CLIFF_TOP_Y = 55                     -- 柱頂那一格；人站在 56（區塊 48–63，鎖 32–79；感知讀回 32 以上）
local CLIFF_FLOOR_R = 27                   -- 崖下鋪多大（公尺）：比地勢看的 25 公尺大
local CLIFF_UNLOAD_WAIT_S = 90             -- 等卸載最多等多久（秒）：期限 29 秒、每 2.95 秒檢查一次
case("地勢：站在高處邊上，崖下的地面那一塊不在記憶體，照樣講得出地面陡降，不講成平地", function()
	core.set_timeofday(0.5)
	local cx, cz = CLIFF_SPOT.x, CLIFF_SPOT.z
	T.emerge({ x = cx - CLIFF_FLOOR_R, y = CLIFF_FLOOR_Y - 8, z = cz - CLIFF_FLOOR_R },
		{ x = cx + CLIFF_FLOOR_R, y = CLIFF_TOP_Y + 8, z = cz + CLIFF_FLOOR_R }, function()
			for x = cx - CLIFF_FLOOR_R, cx + CLIFF_FLOOR_R do
				for z = cz - CLIFF_FLOOR_R, cz + CLIFF_FLOOR_R do
					core.set_node({ x = x, y = CLIFF_FLOOR_Y, z = z }, { name = "island_nodes:stone" })
				end
			end
			for y = CLIFF_FLOOR_Y + 1, CLIFF_TOP_Y do
				core.set_node({ x = cx, y = y, z = cz }, { name = "island_nodes:stone" })
			end
		end)
	local st = T.actor({ x = cx, y = CLIFF_TOP_Y + 1, z = cz }, {})
	local floor = { x = cx + 2, y = CLIFF_FLOOR_Y, z = cz }
	T.wait(function() return not core.compare_block_status(floor, "loaded") end, CLIFF_UNLOAD_WAIT_S,
		"崖下那一塊閒置被卸掉（人鎖不到它）")
	T.eq(core.get_node(floor).name, "ignore", "崖下那一塊不在記憶體，直接讀是 ignore")
	local txt = table.concat(island_actors.snapshot(st)["地勢"], "｜")
	T.check(txt:find("東：就在旁邊，地面陡降", 1, true), "講出東邊的陡降：" .. txt)
	T.check(not txt:find("平地", 1, true), "沒有一個方向講成平地：" .. txt)
	T.remove(st)
end)

case("方位：認得上岸的地方在哪，walk 寫那一行的編號就走得回去；寫名字（上岸的地方、海邊、沙灘）照實回報、不動", function()
	local g = T.flat(160, 220, 70) -- 要連走三段，平台鋪大一點
	local st = T.actor(g, {})
	T.check(island_actors.snapshot(st)["方位"] == nil, "沒上過岸的人沒有這一欄")
	st.origin = { x = g.x + 60, y = g.y, z = g.z }
	local txt = island_actors.snapshot(st)["方位"][1]
	T.check(T.bare(txt) == "上岸的地方在東幾十步外", "快照講出方向和遠近：" .. txt)
	local op = st.origin
	T.check(txt:match("^%[%d+%] ") and txt:find(("(%d, %d, %d)"):format(op.x, op.y, op.z), 1, true),
		"這一句有編號，座標是記得的那個位置：" .. txt)
	-- 寫名字：世界不從字裡認是哪個地方（D70），照實回報、人不動
	for _, word in ipairs({ "上岸的地方", "海邊", "沙灘" }) do
		T.eq(T.intent(st, { action = "walk", target = word }, 30), "對象寫的是「" .. word .. "」，沒有編號，沒有動", "寫了名字：" .. word)
		T.check(vector.distance(st.obj:get_pos(), g) < 1.5, "寫「" .. word .. "」人沒有動")
	end
	-- 認得的地方寫一次編號就一路走到（以前每 25 公尺要回頭問一次）
	local wake = T.go(st, "上岸的地方", "方位", 240)
	local d1 = vector.distance(st.obj:get_pos(), st.origin)
	T.check(d1 < 3, "寫一次就走到上岸的地方（還差 " .. d1 .. "，剛剛：" .. tostring(wake) .. "）")
	T.remove(st)
end)

case("看到：成堆的大東西遠遠看得到，零散的要走近；腳下是什麼地看得出來", function()
	local g = T.flat(300, 240, 24)
	T.fine_weather()
	T.set_day(1)
	island_clock.advance(6 * 3600) -- 正午：視野是白天的距離
	local st = T.actor(g, {})
	-- 15 公尺：比零散東西的視距（14）遠，又在角色鎖住的區塊裡（再遠的區塊沒有人在就不存在實體）
	T.check(core.add_item(vector.offset(g, 15, 0.5, 0), "island_items:rice 500"), "米放得下去")
	T.check(core.add_item(vector.offset(g, 0, 0.5, 15), "island_items:axe 1"), "斧頭放得下去")
	T.sleep(2)
	local snap = island_actors.snapshot(st)
	local txt = table.concat(snap["看到"], "｜")
	T.check(txt:find("米", 1, true), "十五公尺外的一堆米看得到：" .. txt)
	T.check(not txt:find("斧頭", 1, true), "十五公尺外的一把斧頭看不到")
	local ground = snap["地勢"][1]
	T.check(ground:find("腳下是", 1, true), "講出腳下是什麼：" .. ground)
	island_weather.force = nil
	T.remove(st)
end)

case("貨箱：走近才看得到裡面、從箱裡拿、放回箱裡、別人也開得了、走遠了知道箱子在哪；寫得不對照實講、什麼都不動", function()
	local g = T.flat(300, 360, 80)
	T.set_day(1)
	island_clock.advance(6 * 3600) -- 正午
	local cpos = vector.offset(g, 0, 0, 0)
	island_crate.place(cpos, { { name = "island_items:waterskin_full", count = 4 }, { name = "island_items:rice", count = 300 } })
	local st = T.actor(vector.offset(g, 12, 0, 0), {}, { weight = 58 }) -- 背得動 29 公斤
	st.crate = cpos
	local snap = island_actors.snapshot(st)
	T.check(table.concat(snap["看到"], "｜"):find("一個貨箱（西", 1, true), "十二公尺外看得到貨箱：" .. table.concat(snap["看到"], "｜"))
	T.eq(snap["貨箱裡"], nil, "離遠了看不到裡面")
	T.eq(T.bare(snap["方位"][1]), "我們的貨箱在西，不遠處", "方位欄講得出貨箱在哪")

	-- 離遠了看不到箱裡有什麼，也就寫不出裡面那一行的編號：自己先走到箱邊（D70：世界不替他走過去）
	T.go(st, "貨箱", "看到", 60)
	T.check(vector.distance(st.obj:get_pos(), cpos) < 3, "人走到箱邊了")
	-- 沒寫拿哪一樣（R1）、寫了名字（R2）：照實回報，一個也沒拿
	T.eq(T.intent(st, { action = "pick_up", count = "1" }, 20), "沒寫要拿哪一樣，沒拿", "沒寫對象")
	T.eq(T.intent(st, { action = "pick_up", target = "水囊", count = "1" }, 20), "對象寫的是「水囊」，沒有編號，沒拿", "寫了名字")
	T.eq(T.count(st, "island_items:waterskin_full"), 0, "兩次都沒拿")
	local wake = T.act(st, { action = "pick_up", target = { "水囊（滿）", col = "貨箱裡" }, count = "1" }, 60)
	T.check(T.bare(wake) == "從貨箱拿了 水囊（滿） 1 個" and wake:find("^從貨箱拿了 %[%d+%] "), "回報帶他寫的那一行的編號：" .. tostring(wake))
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "從箱裡拿到一個水囊（剛剛：" .. tostring(wake) .. "）")
	snap = island_actors.snapshot(st)
	local inside = table.concat(snap["貨箱裡"], "｜")
	T.check(inside:find("水囊（滿）×3", 1, true) and inside:find("×300", 1, true), "走近看得到裡面還剩什麼：" .. inside)
	T.eq(T.bare(snap["方位"][1]), "我們的貨箱就在旁邊", "在箱邊不給方向")

	-- 拿得動多少拿多少：米一斤 0.6 公斤，背不動三百斤
	T.act(st, { action = "pick_up", target = { "米（一斤裝）", col = "貨箱裡" }, count = "300" }, 60)
	local rice = T.count(st, "island_items:rice")
	T.check(rice > 20 and rice < 60, "米只拿了背得動的（" .. rice .. " 斤）")
	local function left_in_crate()
		local n = 0
		for _, it in ipairs(island_crate.contents(cpos)) do
			if it.name == "island_items:rice" then
				n = it.count
			end
		end
		return n
	end
	-- 沒寫放下哪一樣（R1）、寫了名字（R2）：照實回報，箱裡、身上都不變
	T.eq(T.intent(st, { action = "put_down", count = "10", to = T.no(st, "貨箱", "看到") }, 20), "沒寫要放下哪一樣，沒放下", "放下：沒寫對象")
	T.eq(T.intent(st, { action = "put_down", target = "米", count = "10", to = T.no(st, "貨箱", "看到") }, 20),
		"對象寫的是「米」，沒有編號，沒放下", "放下：寫了名字")
	T.eq(T.count(st, "island_items:rice"), rice, "兩次都沒放")
	wake = T.act(st, { action = "put_down", target = { "米（一斤裝）", col = "身上" }, count = "10", to = { "貨箱", col = "看到" } }, 60)
	T.eq(T.bare(wake), "把 米（一斤裝）放進了 貨箱", "放進貨箱的回報帶編號：" .. tostring(wake))
	T.eq(T.count(st, "island_items:rice"), rice - 10, "放了十斤回箱裡（剛剛：" .. tostring(st.wake) .. "）")
	local left = left_in_crate()
	T.eq(left, 300 - rice + 10, "箱裡的米一斤不多一斤不少")
	T.act(st, { action = "put_down", target = { "米（一斤裝）", col = "身上" }, count = "5" }, 60)
	T.eq(T.count(st, "island_items:rice"), rice - 15, "放下了五斤（剛剛：" .. tostring(st.wake) .. "）")
	T.eq(left_in_crate(), left, "沒寫貨箱就是放在腳邊，箱裡不變")

	-- 沒有鎖：不是這一船的人也拿得到
	local skin_row = T.no(st, "水囊（滿）", "貨箱裡") -- 他看到箱裡還有水囊的那一份輸入
	local other = T.actor(vector.offset(g, -8, 0, 0), {})
	T.go(other, "貨箱", "看到", 60)
	T.act(other, { action = "pick_up", target = { "水囊（滿）", col = "貨箱裡" }, count = "3" }, 60)
	T.eq(T.count(other, "island_items:waterskin_full"), 3, "別人把剩下的水囊全拿走了")
	-- 照那一份輸入寫箱裡水囊那一行：東西已經不在了（R4），照實講
	wake = T.intent(st, { action = "pick_up", target = skin_row, count = "1" }, 60)
	T.check(wake:find(skin_row, 1, true) == 1 and wake:find("已經不在", 1, true), "箱裡沒有了照實講：" .. tostring(wake))
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "箱裡沒有了就拿不到（剛剛：" .. tostring(wake) .. "）")
	T.check(not table.concat(island_actors.snapshot(st)["貨箱裡"], "｜"):find("水囊", 1, true), "看得出箱裡沒有水囊了")

	-- 走遠了還是知道箱子在哪，說「貨箱」就走得回來
	st.obj:set_pos(vector.offset(g, 35, 0.5, 0))
	T.sleep(1)
	T.eq(T.bare(island_actors.snapshot(st)["方位"][1]), "我們的貨箱在西，幾十步外", "走遠了方位欄還是講得出來")
	-- 放進幾十步外的貨箱：回報箱子在哪（R5），不替他走回去，身上的米不動
	local rice_now = T.count(st, "island_items:rice")
	local far = T.act(st, { action = "put_down", target = { "米（一斤裝）", col = "身上" }, count = "1", to = { "貨箱", col = "方位" } }, 20)
	T.check(far:find("伸手搆不到，沒放下$"), "貨箱不在手邊：" .. far)
	T.eq(T.count(st, "island_items:rice"), rice_now, "米沒放")
	T.check(vector.distance(st.obj:get_pos(), vector.offset(g, 35, 0, 0)) < 1.5, "人沒有走回去")
	T.go(st, "貨箱", "方位", 120)
	T.check(vector.distance(st.obj:get_pos(), cpos) < 3, "走回箱邊（還差 " .. vector.distance(st.obj:get_pos(), cpos) .. "）")
	-- 認得的地方一路走到：七十公尺外寫一次方位欄貨箱那一行的編號就走回來，不必一段一段問
	st.obj:set_pos(vector.offset(g, -70, 0.5, 0))
	T.sleep(1)
	T.go(st, "貨箱", "方位", 240)
	T.check(vector.distance(st.obj:get_pos(), cpos) < 3, "寫一次就走到箱邊（還差 "
		.. vector.distance(st.obj:get_pos(), cpos) .. "，剛剛：" .. tostring(st.wake) .. "）")
	-- 寫名字：世界不替他在箱裡、地上找（D70），照實講
	T.eq(T.intent(st, { action = "pick_up", target = "神像", count = "1" }, 30), "對象寫的是「神像」，沒有編號，沒拿", "寫了名字")
	T.remove(st)
	T.remove(other)
end)

case("貨箱：「看到」欄和「方位」欄對同一個貨箱講的遠近一樣（就在旁邊＝3 m）；就在旁邊寫去貨箱不用走", function()
	local g = T.flat(380, -230, 14)
	core.set_timeofday(0.5) -- 正午：看得清楚
	local cpos = vector.offset(g, 0, 0, 0)
	island_crate.place(cpos, { { name = "island_items:rice", count = 1 } })
	local st = T.actor(vector.offset(g, 9, 0, 0), {})
	st.crate = cpos
	-- 以前方位欄 10 m 內都講就在旁邊，「看到」欄 3 m 外就講幾步外：同一份快照兩種說法
	for _, dx in ipairs({ 1.5, 2.6, 3.4, 5, 9 }) do
		st.obj:set_pos(vector.offset(g, dx, 0.5, 0))
		T.sleep(1)
		local pos = st.obj:get_pos()
		local d = vector.distance(pos, cpos)
		local w = island_actors.dist_word(d)
		local snap = island_actors.snapshot(st)
		local entry
		for _, s in ipairs(snap["看到"]) do
			if T.bare(s):find("一個貨箱（", 1, true) == 1 then
				entry = T.bare(s)
			end
		end
		local tag = ("（離貨箱 %.1f m）"):format(d)
		T.eq(entry, "一個貨箱（西，" .. w .. "）", "看到欄" .. tag)
		T.eq(T.bare(snap["方位"][1]), d < island_actors.NEAR_M and "我們的貨箱就在旁邊" or ("我們的貨箱在西，" .. w), "方位欄" .. tag)
		T.eq(entry:find("就在旁邊", 1, true) ~= nil, snap["方位"][1]:find("就在旁邊", 1, true) ~= nil, "兩欄說法一致" .. tag)
		if dx == 5 then
			T.eq(T.bare(snap["方位"][1]), "我們的貨箱在西，幾步外", "5 m 是幾步外，不是就在旁邊")
		end
		if d < island_actors.NEAR_M then
			T.eq(T.bare(T.go(st, "貨箱", "看到", 20)), "貨箱就在旁邊", "就在旁邊寫去貨箱" .. tag)
		end
	end
	T.remove(st)
end)

case("走路：方向帶遠近、寫地上東西的編號、邊說邊走；拿不到時照實講", function()
	local g = T.flat(160, 300, 40)
	T.set_day(1)
	island_clock.advance(6 * 3600) -- 正午
	local st = T.actor(g, {})
	local function moved(from)
		local p = st.obj:get_pos()
		return math.sqrt((p.x - from.x) ^ 2 + (p.z - from.z) ^ 2), p
	end
	local d, p = moved(g)
	T.intent(st, { action = "walk", target = "北邊幾步" }, 60)
	d, p = moved(g)
	T.check(d > 4.5 and d < 7.5 and p.z < g.z - 4, "「北邊幾步」走六公尺左右（走了 " .. d .. "）")
	local from = p
	T.intent(st, { action = "walk", target = "東邊不遠處" }, 90)
	d, p = moved(from)
	T.check(d > 13 and d < 17 and p.x > from.x + 12, "「東邊不遠處」走十五公尺左右（走了 " .. d .. "）")

	-- 邊說邊走：話說完接著走，動作不能被丟掉
	from = p
	local wake = T.intent(st, { action = "walk", target = "南邊幾步", say = "我過去看看。" }, 90)
	d, p = moved(from)
	T.check(d > 4.5 and p.z > from.z + 4, "說完話接著走了（走了 " .. d .. "，剛剛：" .. tostring(wake) .. "）")
	T.check(wake ~= "話說完了", "回報的是走路的結果，不是只有「話說完了」")

	-- 指地上的東西（walk 寫它的編號）：走到它旁邊，不會走過頭
	local item = vector.offset(p, -8, 0.5, 3)
	core.add_item(item, "island_items:waterskin_full")
	T.sleep(1)
	-- 還在幾步外就撿：回報它在哪（R5），不替他走過去
	local at0 = st.obj:get_pos()
	wake = T.act(st, { action = "pick_up", target = { "水囊（滿）", col = "看到" }, count = "1" }, 30)
	T.check(wake:find("伸手搆不到，沒拿$") and wake:find("公尺外", 1, true), "不在手邊：回報它在哪：" .. wake)
	T.eq(T.count(st, "island_items:waterskin_full"), 0, "沒撿")
	T.check(vector.distance(st.obj:get_pos(), at0) < 0.5, "人沒有走過去")
	T.go(st, "水囊（滿）", "看到", 90)
	d = vector.distance(st.obj:get_pos(), item)
	T.check(d < 2.5, "走到水囊旁邊（還差 " .. d .. "）")
	wake = T.act(st, { action = "pick_up", target = { "水囊（滿）", col = "看到" }, count = "1" }, 60)
	T.check(T.bare(wake) == "撿起了 水囊（滿） 1 個" and wake:find("^撿起了 %[%d+%] "), "撿起來的回報帶編號：" .. wake)
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "到了就撿得到")

	-- 拿不到：寫名字＝照實講他寫了什麼（R2）；世界不替他找、也不替他想貨箱在哪（D70）
	local here = st.obj:get_pos()
	st.crate = { x = here.x, y = here.y, z = here.z - 90 }
	wake = T.intent(st, { action = "pick_up", target = "斧頭", count = "1" }, 30)
	T.eq(wake, "對象寫的是「斧頭」，沒有編號，沒拿", "寫了名字：不多講貨箱在哪")
	T.remove(st)
end)

case("睡覺：越暗越好睡，不看時鐘；傍晚躺下不會被叫醒；渴醒", function()
	local g = T.flat(240, 300, 20)
	T.set_day(1)
	core.set_timeofday(0.5) -- 正午（天亮天黑看的是引擎的時刻）
	local st = T.actor(g, {})
	T.sleep(1)
	local noon = island_actors.light_at(st.obj:get_pos())
	T.check(noon > 0.9, "正午露天是全亮（" .. noon .. "）")

	-- 身體公式：同樣睡一小時，亮的地方睏意消得慢
	local env = island_weather.env_at(st.obj:get_pos())
	local dark, bright = table.copy(st.body), table.copy(st.body)
	dark.fatigue, bright.fatigue = 0.9, 0.9
	env.light = 0
	island_body.tick(dark, "sleep", 1, env)
	env.light = 1
	island_body.tick(bright, "sleep", 1, env)
	T.check(math.abs(dark.fatigue - 0.80) < 0.001 and math.abs(bright.fatigue - 0.83) < 0.001,
		"全黑一小時消 0.10、全亮消 0.07（" .. dark.fatigue .. "、" .. bright.fatigue .. "）")

	st.body.fatigue = 0.3
	T.eq(T.intent(st, { action = "sleep" }, 10), "不夠睏，躺下也睡不著", "大白天不夠睏就睡不著")
	st.body.fatigue = 0.9
	island_actors.apply_intent(st, { action = "sleep" })
	T.sleep(3)
	T.eq(st.act.kind, "sleep", "大白天夠睏就睡得著，不會馬上被叫醒")
	st.body.fatigue = 0.45
	T.wait(function() return st.act.kind == "idle" end, 20, "睏意剩一半就醒")
	-- 測試跑五倍速，醒來時可能已經過了中午，只認白天的講法
	T.check(st.wake == "四周亮了，醒過來，還沒睡飽，現在是中午"
		or st.wake == "四周亮了，醒過來，還沒睡飽，現在是下午", "醒來照實講：" .. tostring(st.wake))

	-- 傍晚（17 點）：以前這時候躺下會立刻收到「天亮了，醒來」
	core.set_timeofday(17 / 24)
	st.body.fatigue = 0.9
	island_actors.apply_intent(st, { action = "sleep" })
	T.sleep(3)
	T.eq(st.act.kind, "sleep", "傍晚躺下睡得著")

	-- 半夜：暗，睡到飽才醒
	core.set_timeofday(0)
	T.sleep(1)
	local night = island_actors.light_at(st.obj:get_pos())
	T.check(night < 0.4, "半夜露天是暗的（" .. night .. "）")
	st.body.fatigue = 0.25
	T.sleep(3)
	T.eq(st.act.kind, "sleep", "半夜睏意剩四分之一還在睡")
	st.body.fatigue = 0
	T.wait(function() return st.act.kind == "idle" end, 20, "睡飽了就醒")
	T.eq(st.wake, "睡飽了，醒來，現在是深夜", "睡飽的講法")

	-- 睡到一半渴得受不了會醒
	st.body.fatigue = 0.9
	island_actors.apply_intent(st, { action = "sleep" })
	T.sleep(2)
	T.eq(st.act.kind, "sleep", "又睡著了")
	st.thirst_alerted = false
	st.body.water_deficit = 2 -- 公升；六十公斤的人缺 1.56 公升以上就是「渴得受不了」
	T.wait(function() return st.act.kind == "idle" end, 20, "渴醒")
	T.eq(st.wake, "睡到一半醒了：渴得受不了", "渴醒的講法")
	T.remove(st)
end)

case("通則：身上的、眼前的物品附整條，附過的隔一陣子才再附；其餘的要查（consult），查不到、對到好幾條照實講；查過的留最近三條", function()
	local g = T.flat(240, 360, 20)
	T.set_day(1)
	core.set_timeofday(0.5)
	local C = island_guide.CFG
	local st = T.actor(g, { { name = "island_items:waterskin_empty", count = 1 } })
	core.add_item(vector.offset(g, 3, 0.5, 0), "island_items:bamboo_pole 4")
	T.sleep(1)
	local function column(who)
		return table.concat(island_actors.snapshot(who or st)["通則"] or {}, "｜")
	end
	local snap = island_actors.snapshot(st)
	local txt = table.concat(snap["通則"], "｜")
	T.check(txt:find("水囊（空）：裝水（fill_waterskin，with 寫水從哪裡來）一次裝滿", 1, true) and txt:find("一個約 ", 1, true), "身上的物品附整條：" .. txt)
	T.check(txt:find("竹竿：", 1, true) and txt:find("可以拿來做：", 1, true), "看到的物品也附整條：" .. txt)
	T.check(txt:find("水囊（空）：", 1, true) < txt:find("竹竿：", 1, true), "身上的排在眼前的前面")
	local wall = island_guide.entry("island_nodes:bamboo_wall")
	T.check(not txt:find(wall.zh .. "：", 1, true), "竹牆片還要繩子，繩子不在場，不附：" .. txt)
	T.eq(snap["查到的通則"], nil, "沒查就沒有「查到的通則」欄")
	-- 拿快照不算送出去：再拿一次，附的一樣（觀察者、走路途中都會拿快照）
	T.eq(column(), txt, "只拿快照不會讓條目變成附過了")
	-- 這一份送到大腦了：接下來不再附；過了期限再附
	island_actors.guide_delivered(st, st.guide_pending)
	T.check(not column():find("水囊（空）：", 1, true) and not column():find("竹竿：", 1, true), "附過的下一份不再附：" .. column())
	for _ = 1, C.resend_turns - 1 do
		island_actors.guide_delivered(st, st.guide_pending)
	end
	T.check(not column():find("水囊（空）：", 1, true), "期限內都不附")
	island_actors.guide_delivered(st, st.guide_pending)
	T.check(column():find("水囊（空）：裝水（fill_waterskin，with 寫水從哪裡來）一次裝滿", 1, true), "過了期限再附：" .. column())

	-- 查通則的一條：全文出現在「查到的通則」欄
	local function consulted()
		return table.concat(island_actors.snapshot(st)["查到的通則"] or {}, "｜")
	end
	T.eq(T.intent(st, { action = "consult", target = "竹牆" }, 20), "查了通則的「" .. wall.zh .. "」", "查竹牆")
	T.check(consulted():find("【" .. wall.zh .. "】", 1, true) and consulted():find("竹竿×4、繩子×1", 1, true), "查得到竹牆怎麼做：" .. consulted())
	-- 沒有這個名字、一個名字對到好幾條：照實回報，欄裡不多東西
	T.eq(T.intent(st, { action = "consult", target = "飛機" }, 20), "通則裡沒有「飛機」這一條", "查不到會講")
	local many = T.intent(st, { action = "consult", target = "燒開水" }, 20)
	T.check(many:find("^通則裡叫「燒開水」的有 %d+ 條：") and many:find("沒寫是哪一條，什麼也沒查", 1, true), "對到好幾條不挑：" .. many)
	T.eq(#island_actors.snapshot(st)["查到的通則"], 1, "沒查到的不佔位子")
	T.check(consulted():find("【" .. wall.zh .. "】", 1, true), "查過的還在：" .. consulted())
	-- 留最近三條；重查同一條不佔新位子
	T.intent(st, { action = "consult", target = "火" }, 20)
	T.check(consulted():find("【火】", 1, true), "物品以外的也查得到：" .. consulted())
	T.intent(st, { action = "consult", target = "竹竿" }, 20)
	T.intent(st, { action = "consult", target = "火" }, 20)
	T.eq(#island_actors.snapshot(st)["查到的通則"], C.consult_keep, "重查同一條不佔新位子")
	T.intent(st, { action = "consult", target = "枝柴" }, 20)
	T.check(not consulted():find("【" .. wall.zh .. "】", 1, true) and #island_actors.snapshot(st)["查到的通則"] == C.consult_keep,
		"只留最近三條：" .. consulted())
	-- 沒有的動作：照實講沒有這個動作，不會出事
	T.eq(T.intent(st, { action = "fly", target = "山頂" }, 20), "沒有「fly」這個動作，什麼也沒做", "清單以外的動作")

	-- 每一條配方都找得到條目
	for _, r in ipairs(island_items.RECIPES) do
		T.check(island_guide.lookup(r.zh), "查得到：" .. r.zh)
	end
	-- 接在角色提示詞最後的那一份：物品以外每一條都在，物品只有名字；沒有給開發者看的話；兩次產生一模一樣
	local text, full = island_guide.text(), island_guide.full_text()
	T.check(text:find("## 物品", 1, true) and text:find("## 動物", 1, true) and text:find("## 作物", 1, true)
		and text:find("### 梅花鹿", 1, true) and text:find("### 稻子", 1, true), "固定的那一份有分類和條目")
	for _, e in ipairs(island_guide.entries()) do
		local sec = "### " .. (e.title or e.zh) .. "\n\n- " .. e.brief
		T.check(full:find(sec, 1, true), "給人看的全文有這一條：" .. e.zh)
		if e.cat == "物品" then
			T.check(not text:find(sec, 1, true) and text:find(e.title or e.zh, 1, true), "固定的那一份只有它的名字：" .. e.zh)
		else
			T.check(text:find(sec, 1, true), "固定的那一份有這一條：" .. e.zh)
		end
	end
	-- 裝著水的容器一種一條：不照水量各列一條
	T.check(not full:find("### [^\n]*（裝著") and not full:find("### [^\n]*（滿") and not text:find("（裝著", 1, true),
		"沒有照水量分開的條目、名字")
	T.check(island_guide.entry("island_items:iron_pot_water_2").brief:find("裡面有 2 公升淡水", 1, true),
		"手上那一樣的一句話還是講裡面有幾公升")
	T.check(not text:find("selftest", 1, true) and not text:find("自動產生", 1, true), "固定的那一份沒有給開發者看的話")
	T.check(text == island_guide.text(), "固定的那一份每次產生都一樣")
	local md = island_guide.export_md()
	T.check(md:sub(1, 8) == "# 通則" and md:sub(-#full) == full, "GUIDE.md＝給人看的說明＋每一條的全文")
	-- 做法寫做法編號、材料一樣一樣寫在 with（D70）
	local maker = T.actor(vector.offset(g, -4, 0, 0),
		{ { name = "island_items:bamboo_pole", count = 4 }, { name = "island_items:rope", count = 1 } })
	T.check(column(maker):find(wall.zh .. "：", 1, true) and column(maker):find("竹竿×4、繩子×1", 1, true),
		"材料都在身上，成品的條目附上了：" .. column(maker))
	T.craft(maker, "bamboo_wall")
	T.eq(T.count(maker, "island_nodes:bamboo_wall"), 1, "照做法編號做得出竹牆（剛剛：" .. tostring(maker.wake) .. "）")
	T.remove(st)
	T.remove(maker)
end)

case("碰壁兩次會記得：對象寫法不同也算同一件事，第三次起越試越久", function()
	local g = T.flat(-200, -300, 8)
	local st = T.actor(g, {})
	T.sleep(1)
	local before = #st.memory
	-- 三次都沒寫要拿哪一樣（R1），其他欄寫得不一樣（count、reason）：回報同一句就是同一件事
	T.intent(st, { action = "pick_up" }, 10)
	T.eq(#st.memory, before, "第一次碰壁還不記")
	local said = T.intent(st, { action = "pick_up", count = "1" }, 10)
	T.eq(said, "沒寫要拿哪一樣，沒拿", "照實講沒寫對象")
	T.eq(st.memory[#st.memory], "試過了：" .. said, "第二次同一句結果就寫進記得")
	local n = #st.memory
	island_actors.apply_intent(st, { action = "pick_up", count = "全部", reason = "口渴" })
	T.eq(st.act.kind, "busy", "第三次起要多花時間才知道結果")
	T.eq(#st.memory, n, "不重複記")
	T.remove(st)
end)

case("看過流水的地方認得路：走遠了 walk 寫方位欄那一行的編號，一路走回去停在水邊", function()
	-- 選一塊附近沒有天然溪流的地（東南那條溪在對角線上，離這裡很遠）
	T.far_land(false) -- 這一條只管身邊挖的那段水：遠遠看得到的天然溪流另有案例（vision 組）
	local g = T.flat(-330, -200, 8)
	T.check(not island_actors.water_near(g, 45, island_actors.FRESH), "這一帶本來沒有流水")
	-- 挖一小段流水
	for dz = -1, 1 do
		core.set_node(vector.offset(g, 3, -1, dz), { name = "island_nodes:water_source" })
	end
	local st = T.actor(g, {})
	T.sleep(1)
	local snap = island_actors.snapshot(st)
	T.check(table.concat(snap["看到"], "｜"):find("有流水", 1, true), "看得到流水")
	T.check(st.stream, "記下了流水的位置")
	T.check(not table.concat(snap["方位"] or {}, "｜"):find("流水", 1, true), "還看得到的時候方位欄不重複講")
	-- 走到 60 公尺外（看不到了）
	local far = T.flat(-330, -260, 6)
	T.check(not island_actors.water_near(far, 45, island_actors.FRESH), "走遠的地方也沒有流水")
	st.obj:set_pos(far)
	T.sleep(1)
	snap = island_actors.snapshot(st)
	T.check(not table.concat(snap["看到"], "｜"):find("有流水", 1, true), "走遠了看不到流水：" .. table.concat(snap["看到"], "｜"))
	local where = table.concat(snap["方位"] or {}, "｜")
	T.check(where:find("看過流水的地方在南", 1, true), "方位欄講得出流水在哪一邊：" .. where)
	local said = T.go(st, "看過流水的地方", "方位", 120)
	local p = st.obj:get_pos()
	T.check(island_actors.water_near(p, 4, island_actors.FRESH), "一路走回到水邊（" .. tostring(said) .. "，" .. core.pos_to_string(vector.round(p)) .. "）")
	T.eq(T.act(st, { action = "drink", target = "流水" }, 30), "捧起溪水喝了，口不渴了", "到了就喝得到")
	-- 沒看過流水的人：快照裡沒有水的號；寫名字＝照實回報，世界不替他找路（D70）
	local st2 = T.actor(far, {})
	T.sleep(1)
	local where2 = table.concat(island_actors.snapshot(st2)["方位"] or {}, "｜")
	T.check(not where2:find("流水", 1, true), "沒看過的人方位欄沒有流水：" .. where2)
	T.eq(T.intent(st2, { action = "walk", target = "溪邊" }, 20), "對象寫的是「溪邊」，沒有編號，沒有動", "沒看過的人不知道路")
	T.check(vector.distance(st2.obj:get_pos(), far) < 1.5, "沒看過的人沒有動")
	T.remove(st)
	T.remove(st2)
end)

case("貨箱在幾十步外：箱裡有什麼看不到、寫不出編號，世界不替他走回去；自己走到箱邊才拿得到", function()
	local g = T.flat(-330, -120, 6)
	local far = T.flat(-330, -150, 6) -- 30 公尺外
	island_crate.place(g, { { name = "island_items:waterskin_full", count = 2 } })
	local st = T.actor(far, {})
	st.crate = g
	T.sleep(1)
	T.eq(island_actors.snapshot(st)["貨箱裡"], nil, "幾十步外看不到箱裡有什麼")
	-- 寫名字：照實回報，不替他走回去找（D70）
	T.eq(T.intent(st, { action = "pick_up", target = "水囊（滿）", count = "1" }, 20), "對象寫的是「水囊（滿）」，沒有編號，沒拿", "寫了名字")
	T.check(vector.distance(st.obj:get_pos(), far) < 1.5, "人沒有走回去")
	-- 自己走回箱邊（walk 寫方位欄貨箱那一行的編號），看到裡面了再拿
	T.go(st, "貨箱", "方位", 120)
	local said = T.act(st, { action = "pick_up", target = { "水囊（滿）", col = "貨箱裡" }, count = "1" }, 20)
	T.eq(T.bare(said), "從貨箱拿了 水囊（滿） 1 個", "走回貨箱拿到了")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "水囊在身上")
	T.check(vector.distance(st.obj:get_pos(), g) < 4, "人在貨箱邊")
	T.remove(st)
	core.remove_node(g)
end)

case("竹筒：砍竹→做竹筒→溪邊裝滿→喝→變空→再裝；比水囊裝得少；缺工具、缺材料照實回報；快照和通則看得到", function()
	local g = T.flat(-250, 120, 14)
	T.set_day(1)
	for dy = 0, 2 do -- 一叢三節高的竹子
		core.set_node(vector.offset(g, -4, dy, 0), { name = "island_nodes:bamboo" })
	end
	local spring = vector.offset(g, 8, 0, 0) -- 站在這裡搆得到東邊兩步的流水
	for dz = -1, 1 do
		core.set_node(vector.offset(spring, 2, -1, dz), { name = "island_nodes:water_source" })
	end
	T.check(not island_actors.water_near(g, 3, island_actors.FRESH), "竹子這邊搆不到水")
	T.check(island_actors.water_near(spring, 2.5, island_actors.FRESH), "溪邊搆得到水")

	-- 砍竹（斧頭）→ 撿竹竿 → 做竹筒（斧頭也有刃，不必另外有刀）
	local st = T.actor(g, { { name = "island_items:axe", count = 1 } })
	T.sleep(1)
	local axe = T.item(st, "island_items:axe")
	local bamboo = T.node(st, "island_nodes:bamboo")
	T.check(bamboo, "看得到那叢竹子")
	-- 沒寫砍哪一叢（R1）、寫了名字（R2）、竹子在四步外（R5）：照實講，竹子還在、人沒動
	T.eq(T.intent(st, { action = "chop_tree", with = axe }, 20), "沒寫要砍哪一棵，沒砍", "砍：沒寫對象")
	T.eq(T.intent(st, { action = "chop_tree", target = "竹子", with = axe }, 20), "對象寫的是「竹子」，沒有編號，沒砍", "砍：寫了名字")
	local p_chop = st.obj:get_pos()
	local far_chop = T.intent(st, { action = "chop_tree", target = bamboo, with = axe }, 20)
	T.check(far_chop:find("伸手搆不到，沒砍$"), "竹子不在手邊：" .. far_chop)
	T.check(vector.distance(st.obj:get_pos(), p_chop) < 0.5, "人沒有走過去")
	T.eq(core.get_node(vector.offset(g, -4, 0, 0)).name, "island_nodes:bamboo", "竹子還在")
	T.intent(st, { action = "walk", target = bamboo }, 60)
	T.eq(T.act(st, { action = "chop_tree", target = bamboo, with = axe }, 60), "樹倒了，東西散落在地上", "竹子砍倒了")
	-- 散落的竹竿一堆一堆撿（每一堆寫它的編號）
	for _, heap in ipairs(T.drops(st, "island_items:bamboo_pole")) do
		T.act(st, { action = "pick_up", target = island_refs.tag(heap.no), count = "全部" }, 60)
	end
	T.eq(T.count(st, "island_items:bamboo_pole"), 3, "三節竹得三根竹竿（剛剛：" .. tostring(st.wake) .. "）")
	T.eq(T.craft(st, "bamboo_tube"), "做好了：竹筒", "用斧頭做得出竹筒")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 3, "一根竹竿做出三個竹筒")
	T.eq(T.count(st, "island_items:bamboo_pole"), 2, "用掉一根竹竿")
	local txt = table.concat(island_actors.snapshot(st)["通則"], "｜")
	T.check(txt:find("竹筒（空）：裝水（fill_waterskin，with 寫水從哪裡來）一次裝滿，裝得下 1 公升", 1, true), "身上的竹筒有一句：" .. txt)

	-- 水不在手邊裝不了：回報水在哪，不替他走過去（R5）；到溪邊一次裝滿一個
	local TUBE_E, TUBE_F = "island_items:bamboo_tube_empty", "island_items:bamboo_tube_full"
	local p0 = st.obj:get_pos()
	local far = T.act(st, { action = "fill_waterskin", target = T.item(st, TUBE_E), with = "流水" }, 20)
	T.check(far:find("流水在東", 1, true) and far:find("伸手搆不到，沒裝", 1, true), "竹子這邊搆不到水：" .. far)
	T.eq(T.count(st, TUBE_F), 0, "沒裝")
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.5, "人沒有走過去")
	st.obj:set_pos(spring)
	T.sleep(1)
	txt = table.concat(island_actors.snapshot(st)["通則"], "｜")
	T.check(txt:find("流水：", 1, true) and txt:find(island_items.water_container_names("、") .. "裝滿", 1, true), "流水那一句講得到竹筒：" .. txt)
	-- 沒寫水從哪裡來（R8）、沒寫要裝哪一個（R1）、寫了名字（R2）：什麼都沒裝
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, TUBE_E) }, 20), "沒寫水從哪裡來，沒裝", "沒寫 with")
	T.eq(T.act(st, { action = "fill_waterskin", with = "流水" }, 20), "沒寫要裝哪一個容器，沒裝", "沒寫對象")
	T.eq(T.intent(st, { action = "fill_waterskin", target = "竹筒", with = T.no(st, "流水") }, 20),
		"對象寫的是「竹筒」，沒有編號，沒裝", "寫了名字")
	T.eq(T.count(st, TUBE_F), 0, "三次都沒裝")
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, TUBE_E), with = "流水" }, 20), "竹筒裝滿了", "裝滿了")
	T.eq(T.count(st, "island_items:bamboo_tube_full"), 1, "一個滿的")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 2, "兩個空的")
	txt = table.concat(island_actors.snapshot(st)["通則"], "｜")
	T.check(txt:find("竹筒（滿）：裡面有 1 公升淡水，可以喝（drink）", 1, true), "滿的竹筒有一句：" .. txt)

	-- 走開再喝：喝光一筒補 1 公升；很渴的人喝一筒還是渴（喝要 100 模擬秒，這段時間身體照樣失水，所以比對留一點餘裕）
	st.obj:set_pos(g)
	T.sleep(1)
	st.body.water_deficit = 3
	T.eq(T.act(st, { action = "drink", target = T.item(st, TUBE_F) }, 20), "喝光了竹筒裡的水，還是渴；竹筒空了", "喝竹筒")
	T.check(math.abs(st.body.water_deficit - 2) < 0.05, "補了 1 公升（剩 " .. st.body.water_deficit .. "）")
	T.eq(T.count(st, "island_items:bamboo_tube_full"), 0, "竹筒喝空了")
	T.eq(T.count(st, "island_items:bamboo_tube_empty"), 3, "變回空的")
	-- 空的竹筒喝不了（R6）；水在幾步外：回報水在哪，不替他走過去（R5）
	local no_e = T.item(st, TUBE_E)
	T.eq(T.act(st, { action = "drink", target = no_e }, 20), no_e .. " 竹筒（空）在身上，可是它不是水或裝著水的容器，沒喝", "空的竹筒")
	p0 = st.obj:get_pos()
	far = T.act(st, { action = "drink", target = "流水" }, 20)
	T.check(far:find("流水在東", 1, true) and far:find("伸手搆不到，沒喝", 1, true), "水在幾步外不走過去：" .. far)
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.5, "人沒動")
	-- 渴不渴照喝完當下的身體講（SPEC §4.3 喝水）：還缺約 2 公升的人捧一次 1.2 公升不夠，再捧一次才不渴
	st.obj:set_pos(spring)
	T.sleep(1)
	T.eq(T.act(st, { action = "drink", target = "流水" }, 60), "捧起溪水喝了，還是渴", "到溪邊捧水喝")
	T.eq(T.act(st, { action = "drink", target = "流水" }, 60), "捧起溪水喝了，口不渴了", "再捧一次就不渴了")

	-- 再裝一次
	st.obj:set_pos(spring)
	T.sleep(1)
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, TUBE_E), with = "流水" }, 20), "竹筒裝滿了", "再裝滿")
	T.eq(T.count(st, "island_items:bamboo_tube_full"), 1, "又有一個滿的")

	-- 跟水囊比：水囊一次補 1.8 公升；兩樣都有時，對象寫哪一樣就喝哪一樣
	st.obj:set_pos(g)
	T.sleep(1)
	st.held[#st.held + 1] = { name = "island_items:waterskin_full", count = 2 }
	st.body.water_deficit = 3
	T.eq(T.act(st, { action = "drink", target = "水囊（滿）" }, 20), "喝光了水囊裡的水，還是渴；水囊空了", "寫了水囊就喝水囊")
	T.check(math.abs(st.body.water_deficit - 1.2) < 0.05, "水囊補 1.8 公升（剩 " .. st.body.water_deficit .. "）")
	st.body.water_deficit = 0.9
	T.eq(T.act(st, { action = "drink", target = T.item(st, TUBE_F) }, 20), "喝光了竹筒裡的水，口不渴了；竹筒空了", "寫了竹筒就喝竹筒")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "水囊沒動")
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		T.check(math.abs(island_items.kg(c.full) - island_items.kg(c.empty) - c.water_l) < 1e-9, "滿的＝空的＋水：" .. c.zh)
	end
	T.check(math.abs(island_items.kg("island_items:waterskin_full") - 2.1) < 1e-9, "水囊滿的還是 2.1 公斤")
	-- 沒東西吃時，吃不會改成喝身上的水（2027-01-01 Ken 裁示）：水囊還是滿的
	st.body.water_deficit = 0
	T.eq(T.intent(st, { action = "eat" }, 20), "沒寫要吃哪一樣，沒吃", "沒寫照實講，不替他喝水囊")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "水囊沒動（吃）")
	T.eq(T.intent(st, { action = "eat", target = "水囊" }, 20), "對象寫的是「水囊」，沒有編號，沒吃", "寫了名字")
	local skin = T.no(st, "水囊（滿）")
	T.eq(T.act(st, { action = "eat", target = skin }, 20), skin .. " 水囊（滿）在身上，可是它不是能直接吃的東西，沒吃",
		"寫了水囊的編號也不替他喝")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "水囊沒動（吃 水囊）")

	-- 缺材料、缺工具、沒有空容器
	local a = T.actor(vector.offset(g, 0, 0, 4), { { name = "island_items:knife", count = 1 } })
	local knife = T.item(a, "island_items:knife")
	T.eq(T.craft(a, "bamboo_tube"), "with 沒寫竹竿，什麼也沒做", "沒有竹竿：with 少了材料（R9）")
	a.held[#a.held + 1] = { name = "island_items:bamboo_pole", count = 1 }
	-- 材料寫了、工具沒寫：列出身上有的那一件，不替他拿來用（R9）
	local lack = T.act(a, { action = "craft", target = T.method("bamboo_tube"), with = T.item(a, "island_items:bamboo_pole") }, 20)
	T.check(lack:find("^with 沒寫") and lack:find("有 " .. knife .. " 刀，什麼也沒做", 1, true), "工具沒寫：列出身上的那一把：" .. lack)
	T.eq(T.count(a, "island_items:bamboo_tube_empty"), 0, "沒做")
	T.eq(T.craft(a, "bamboo_tube"), "做好了：竹筒", "用刀也做得出來")
	local b = T.actor(vector.offset(g, 0, 0, -4), { { name = "island_items:bamboo_pole", count = 1 } })
	T.check(T.craft(b, "bamboo_tube"):find("^with 沒寫") and b.wake:find("，什麼也沒做$"), "沒有刀斧做不了：" .. tostring(b.wake))
	T.eq(T.count(b, "island_items:bamboo_pole"), 1, "竹竿沒動")

	-- 通則查得到做法；竹竿那一條寫得出能做竹筒
	local full = island_guide.lookup("竹筒") or ""
	T.check(full:find("做法 " .. T.method("bamboo_tube") .. " 竹筒（craft）：竹竿×1；工具：斧頭、刀、石斧（哪一樣都行）", 1, true)
		and full:find("一次做出 3 個", 1, true), "查竹筒查得到做法：" .. full)
	T.check((island_guide.lookup("竹竿") or ""):find("竹筒", 1, true), "竹竿那一條寫得出能做竹筒")
	T.remove(st)
	T.remove(a)
	T.remove(b)
end)

case("喝水要花時間：捧溪水喝 2 分鐘，喝到一半被打斷，喝下去的算數；裝水還是立刻好", function()
	local g = T.flat(-250, 220, 10)
	for dz = -1, 1 do
		core.set_node(vector.offset(g, 2, -1, dz), { name = "island_nodes:water_source" })
	end
	local st = T.actor(g, { { name = "island_items:waterskin_empty", count = 1 } })
	T.sleep(1)
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FRESH), "伸手搆得到溪水")
	-- 裝水：照 Ken 的決定簡化，瞬間完成
	island_actors.apply_intent(st, { action = "fill_waterskin", target = T.no(st, "水囊（空）"), with = T.no(st, "流水") })
	T.eq(st.act.kind, "idle", "裝水當場就好")
	T.eq(st.wake, "水囊裝滿了", "裝滿了")
	st.held = {}

	-- 慢檔看得清楚一小步一小步：1/5 倍一步才 1 模擬秒多
	T.speed("1/5")
	st.body.water_deficit = 3
	local stream = T.no(st, "流水")
	local t0 = island_clock.now()
	island_actors.apply_intent(st, { action = "drink", target = stream })
	T.eq(st.act.kind, "busy", "開始喝，不是立刻好")
	T.eq(st.wake, nil, "還沒喝完，沒有回報")
	T.pass(60, 30)
	local e = island_clock.now() - t0
	T.eq(st.act.kind, "busy", "過了 " .. e .. " 模擬秒還在喝（1.2 L 要 120 秒）")
	T.eq(island_actors.body_state(st), "work", "動作紀錄的 state 是 work（跟吃一樣）")
	-- 水一口一口進身體：喝下去的量跟過了幾秒成比例（身體這段時間照樣失水，留一點餘裕）
	T.check(math.abs(st.body.water_deficit - (3 - island_actors.DRINK_L_PER_S * e)) < 0.05,
		("%.1f 秒喝下 %.2f L（缺水剩 %.3f）"):format(e, island_actors.DRINK_L_PER_S * e, st.body.water_deficit))
	-- 被打斷：跟「頭浸在水裡」那條一樣，手上的動作被換掉
	st.act = { kind = "idle" }
	local after = st.body.water_deficit
	T.pass(120, 30)
	T.check(st.body.water_deficit >= after - 1e-9, "打斷後沒有再多喝（缺水 " .. after .. " → " .. st.body.water_deficit .. "）")
	T.check(after < 3 - 0.3, "打斷前喝下去的算數（缺水剩 " .. after .. "）")

	-- 完整喝完：2 模擬分鐘，回報在喝完才給
	T.speed()
	st.body.water_deficit = 1
	T.eq(T.act(st, { action = "drink", target = "流水" }, 20), "捧起溪水喝了，口不渴了", "喝完了")
	T.check(st.last_act and math.abs(st.last_act.sim_s - 120) <= 1.5,
		"捧溪水 1.2 L 花了 " .. tostring(st.last_act and st.last_act.sim_s) .. " 模擬秒（應為 120）")
	T.remove(st)
end)

case("鐵鍋：溪邊裝水→端著走動灑光→再裝→火邊燒開→喝開水不帶病原→倒進水囊、竹筒還是開水；鍋裡不夠、沒有空容器、沒火、鍋裡有水煮飯都照實講", function()
	local g = T.flat(-250, 170, 14)
	T.set_day(1)
	T.fine_weather() -- 要的是火：固定成晴天
	local spring = vector.offset(g, 6, 0, 0) -- 站在這裡搆得到東邊兩步的流水
	for dz = -1, 1 do
		core.set_node(vector.offset(spring, 2, -1, dz), { name = "island_nodes:water_source" })
	end
	local dry = vector.offset(g, -6, 0, 0)
	T.check(not island_actors.water_near(dry, 3, island_actors.FRESH), "這一邊搆不到水")
	local st = T.actor(spring, { { name = "island_items:iron_pot", count = 1 }, { name = "island_items:rice", count = 1 } })
	local function teleport(p)
		st.obj:set_pos(p)
		T.sleep(1)
	end
	T.sleep(1)

	-- 裝：溪邊把空鍋裝滿 4 公升
	T.eq(T.act(st, { action = "fill_waterskin", target = "鐵鍋", with = "流水" }, 20), "鐵鍋裝滿了", "鍋也裝得了水")
	T.eq(T.count(st, "island_items:iron_pot_water_4"), 1, "鍋裡 4 公升生水")
	T.eq(T.count(st, "island_items:iron_pot"), 0, "空鍋換成裝水的鍋")
	local txt = table.concat(island_actors.snapshot(st)["通則"], "｜")
	T.check(txt:find("鐵鍋（裝著 4 公升水）：裡面有 4 公升淡水", 1, true) and txt:find("兩手端著慢慢走，水不會灑", 1, true),
		"身上的鍋有一句：" .. txt)

	-- 帶著走：端著慢慢走，水不會灑（原本「離開 1 m 就全灑」的規則拿掉了）
	T.intent(st, { action = "walk", target = "西邊幾步" }, 60)
	T.eq(st.note, "端著裝了水的鍋，走得慢", "回報帶一句為什麼慢")
	T.eq(T.count(st, "island_items:iron_pot_water_4"), 1, "水還在")
	teleport(spring)
	T.eq(T.craft(st, "iron_pot_boil_4"), "with 沒寫燒著的火，什麼也沒做", "沒寫火燒不開（R9）")
	local fire = vector.offset(spring, 0, 0, 2)
	core.set_node(fire, { name = "island_nodes:campfire" })
	T.eq(T.craft(st, "iron_pot_boil_4"), "做好了：燒開水", "火邊燒開了")
	T.eq(T.count(st, "island_items:iron_pot_boiled_4"), 1, "鍋裡 4 公升燒開過的水")
	local boiled = T.item(st, "island_items:iron_pot_boiled_4")
	T.eq(T.act(st, { action = "craft", target = T.method("iron_pot_boil_4"), with = boiled .. " " .. T.node(st, "group:fire") }, 20),
		"with 寫的 " .. boiled .. " 鐵鍋（裝著 4 公升燒開過的水）不是這個動作用得上的東西，什麼也沒做", "燒開過的不是這條做法的材料")

	-- 喝：離開水邊（搬過去），一次喝 1 公升燒開過的水，不帶病原
	teleport(dry)
	st.body.water_deficit, st.body.pathogen, st.body.draws = 3, 0, 0
	T.eq(T.act(st, { action = "drink", target = T.item(st, "island_items:iron_pot_boiled_4") }, 20),
		"喝了鍋裡 1 公升燒開過的水，還是渴；鍋裡還有 3 公升", "從鍋裡喝")
	T.check(math.abs(st.body.water_deficit - 2) < 0.05, "補了 1 公升（剩 " .. st.body.water_deficit .. "）")
	T.eq(st.body.pathogen, 0, "燒開過的水不帶病原")
	T.eq(st.body.draws, 0, "燒開過的水連骰都不必擲（機率 0，SPEC §4.1）")
	T.eq(T.count(st, "island_items:iron_pot_boiled_3"), 1, "鍋裡剩 3 公升")

	-- 倒：target＝倒進哪一個、with＝從哪一個倒出來；倒滿水囊用 2 公升（灑一點）、竹筒 1 公升；倒出來還是燒開過的
	st.held[#st.held + 1] = { name = "island_items:waterskin_empty", count = 1 }
	st.held[#st.held + 1] = { name = "island_items:bamboo_tube_empty", count = 1 }
	T.eq(T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = T.item(st, "island_items:iron_pot_boiled_3") }, 20),
		"把鍋裡的燒開過的水倒進水囊，水囊裝滿了，倒的時候灑了一點；鍋裡還有 1 公升", "倒進水囊")
	T.eq(T.count(st, "island_items:waterskin_boiled"), 1, "水囊裡是燒開過的水")
	T.eq(T.count(st, "island_items:iron_pot_boiled_1"), 1, "鍋裡剩 1 公升")
	T.eq(T.act(st, { action = "fill_waterskin", target = "竹筒（空）", with = T.item(st, "island_items:iron_pot_boiled_1") }, 20),
		"把鍋裡的燒開過的水倒進竹筒，竹筒裝滿了；鍋空了", "倒進竹筒")
	T.eq(T.count(st, "island_items:bamboo_tube_boiled"), 1, "竹筒裡是燒開過的水")
	T.eq(T.count(st, "island_items:iron_pot"), 1, "鍋空了")
	txt = table.concat(island_actors.snapshot(st)["通則"], "｜")
	T.check(txt:find("水囊（滿，燒開過的水）：裡面有 1.8 公升燒開過的淡水", 1, true), "燒開過的水囊有一句：" .. txt)
	st.body.water_deficit = 3
	T.eq(T.act(st, { action = "drink", target = T.item(st, "island_items:waterskin_boiled") }, 20),
		"喝光了水囊裡燒開過的水，還是渴；水囊空了", "喝燒開過的水囊")
	T.eq(st.body.pathogen, 0, "倒出來的燒開過的水也不帶病原")
	T.eq(st.body.draws, 0, "倒出來的燒開過的水也不必擲骰")
	T.check(not st.note or not st.note:find("灑", 1, true), "閉口的水囊、竹筒不會灑")

	-- 生水：鍋裡的生水喝了要擲一次骰（發病機率照水源，SPEC §4.1）；鍋裡不夠倒滿一個水囊；沒有空的能倒
	st.held = { { name = "island_items:iron_pot_water_1", count = 1 }, { name = "island_items:waterskin_empty", count = 1 } }
	T.eq(T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = T.item(st, "island_items:iron_pot_water_1") }, 20),
		"鍋裡的水不夠倒滿一個水囊，沒倒", "鍋裡只剩 1 公升")
	T.eq(T.count(st, "island_items:iron_pot_water_1"), 1, "鍋裡的水沒動")
	-- 缺水量重設：前面喝水囊後只剩 1.2 公升，再喝 1 公升就不渴了，測不到「還是渴」這條路
	st.body.water_deficit, st.body.pathogen, st.body.draws = 3, 0, 0
	T.eq(T.act(st, { action = "drink", target = T.item(st, "island_items:iron_pot_water_1") }, 20), "喝了鍋裡 1 公升水，還是渴；鍋空了", "喝鍋裡的生水")
	T.check(math.abs(st.body.water_deficit - 2) < 0.05, "生水也補 1 公升（剩 " .. st.body.water_deficit .. "）")
	T.eq(st.body.draws, 1, "一公升生水擲一次骰（大多數時候沒事，偶爾染上）")
	-- 倒進去的和倒出來的寫同一個：照實講（R6）
	st.held = { { name = "island_items:iron_pot_water_2", count = 1 } }
	local pot2 = T.item(st, "island_items:iron_pot_water_2")
	T.eq(T.act(st, { action = "fill_waterskin", target = pot2, with = pot2 }, 20),
		pot2 .. " 鐵鍋（裝著 2 公升水）在身上，可是它不是另一個裝著水的容器，沒裝", "自己倒給自己")
	st.held = { { name = "island_items:iron_pot", count = 1 } }
	teleport(spring)
	local empty = T.item(st, "island_items:iron_pot")
	T.eq(T.act(st, { action = "craft", target = T.method("iron_pot_boil_4"), with = empty .. " " .. T.node(st, "group:fire") }, 20),
		"with 寫的 " .. empty .. " 鐵鍋不是這個動作用得上的東西，什麼也沒做", "空鍋燒不了開水")

	-- 鍋裡剩一點燒開過的水，在溪邊加滿＝整鍋算生水
	st.held = { { name = "island_items:iron_pot_boiled_1", count = 1 } }
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, "island_items:iron_pot_boiled_1"), with = "流水" }, 20), "鐵鍋裝滿了", "剩一點的鍋加得滿")
	T.eq(T.count(st, "island_items:iron_pot_water_4"), 1, "加的是生水，整鍋算生水")

	-- 通則查得到燒開水的做法；流水那一條講得到生水的後果
	local full = island_guide.lookup("燒開水") or ""
	T.check(full:find("做法 燒開水（craft）：附近要有燒著的火；裡面的水有幾公升各是一條：" .. T.method("iron_pot_boil_1")
		.. " 1 公升約要 6 分鐘、" .. T.method("iron_pot_boil_2") .. " 2 公升約要 12 分鐘", 1, true),
		"查燒開水查得到做法（在鍋那一條、工時照實）：" .. full)
	T.check((island_guide.lookup("溪水") or ""):find("燒開過的水不會", 1, true), "流水那一條講到燒開")
	island_weather.force = nil
	core.remove_node(fire)
	T.remove(st)
end)
-- 以下三個案例重現 2027-01-01 實局：看得到流水在幾步外的人下「裝水」只得到「身邊沒有水」（3 次）、
-- 站在海裡說去溪邊連得六次「已經在水邊了」（溪在不遠處）、快照說「幾步外」卻伸手就裝得到（2 次）
local function seen_text(st)
	return table.concat(island_actors.snapshot(st)["看到"], "｜")
end

case("裝水、喝水：看得到流水在幾步外，回報水在哪、不走過去；走到了才裝得到、喝得到", function()
	-- 跟「看過流水的地方」同一塊地：那個案例查過 45 m 內沒有天然的溪（它挖的那段水這裡會被鋪平）
	local g = T.flat(-330, -200, 12)
	T.check(not island_actors.water_near(g, 45, island_actors.FRESH), "這一帶本來沒有流水")
	for dz = -1, 1 do
		core.set_node(vector.offset(g, 6, -1, dz), { name = "island_nodes:water_source" })
	end
	local st = T.actor(g, { { name = "island_items:waterskin_empty", count = 1 } })
	T.sleep(1)
	T.check(seen_text(st):find("東幾步外有流水", 1, true), "快照說流水在幾步外：" .. seen_text(st))
	local stream = T.no(st, "流水")
	local p0 = st.obj:get_pos()
	local far = T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = stream }, 60)
	T.check(far:find(stream .. " 流水在東 ", 1, true) and far:find("公尺外", 1, true) and far:find("，伸手搆不到，沒裝$"),
		"回報水在哪（方位、公尺、座標）：" .. far)
	T.eq(T.count(st, "island_items:waterskin_full"), 0, "沒裝")
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.5, "人沒有走過去")
	far = T.act(st, { action = "drink", target = stream }, 60)
	T.check(far:find("，伸手搆不到，沒喝$"), "喝水也一樣不走過去：" .. far)
	-- 自己走過去（walk 寫那個編號）再裝、再喝
	T.go(st, "流水")
	T.eq(T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = "流水" }, 60), "水囊裝滿了", "走到了裝得滿")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "身上有滿水囊")
	T.check(not st.in_water, "沒有踩進水裡")
	T.check(seen_text(st):find("就在旁邊有流水", 1, true), "裝得到的地方，快照也說就在旁邊：" .. seen_text(st))
	T.eq(T.act(st, { action = "drink", target = "流水" }, 60), "捧起溪水喝了，口不渴了", "走到了喝得到")
	-- 水沒了：他照的那一份輸入裡的號還在，東西不在了＝照實講（R4）
	stream = T.no(st, "流水")
	island_actors.snapshot(st)
	for dz = -1, 1 do
		core.set_node(vector.offset(g, 6, -1, dz), { name = "island_nodes:grass" })
	end
	st.held = { { name = "island_items:waterskin_empty", count = 1 } }
	local gone = T.intent(st, { action = "drink", target = stream }, 20)
	T.check(gone:find("^" .. stream:gsub("%p", "%%%0") .. " 流水已經不在") and gone:find("了，沒喝$"), "水不在了照實說：" .. gone)
	T.remove(st)
end)

case("快照說流水就在旁邊，裝水就裝得到；說幾步外，裝水回報搆不到——兩邊同一把尺", function()
	local g = T.flat(-330, -260, 10) -- 同上，查過 45 m 內沒有天然的溪
	T.check(not island_actors.water_near(g, 45, island_actors.FRESH), "這一帶本來沒有流水")
	-- 一格水放在不同的位置（東西、南北、上下）；(2,-1,2) 是斜角：以前快照說幾步外、裝水卻伸手就搆得到
	for _, o in ipairs({ { 1, -1, 0 }, { 2, -1, 0 }, { 2, -1, 2 }, { 1, -3, 1 }, { 3, -1, 0 }, { 0, -1, 4 } }) do
		local w = vector.offset(g, o[1], o[2], o[3])
		core.set_node(w, { name = "island_nodes:water_source" })
		local st = T.actor(g, { { name = "island_items:waterskin_empty", count = 1 } })
		T.sleep(1)
		local p0 = st.obj:get_pos()
		local near = seen_text(st):find("就在旁邊有流水", 1, true) ~= nil
		local tag = core.pos_to_string(vector.subtract(w, g)) .. "：" .. seen_text(st)
		T.eq(island_actors.at_hand(p0, island_actors.FRESH) ~= nil, near, "快照的就在旁邊＝伸手搆得到 " .. tag)
		local said = T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = "流水" }, 60)
		T.eq(said == "水囊裝滿了", near, (near and "就在旁邊裝得到 " or "不在旁邊裝不到 ") .. tag .. "（剛剛：" .. said .. "）")
		T.check(near or said:find("搆不到，沒裝$"), "不在旁邊：回報搆不到 " .. said)
		T.check(vector.distance(p0, st.obj:get_pos()) < 0.5, "哪一種都不替他走 " .. tag)
		T.remove(st)
		core.set_node(w, { name = w.y < g.y - 1 and "island_nodes:dirt" or "island_nodes:grass" })
	end
end)

case("站在海裡 walk 寫溪那一行的編號：走到溪邊，不是回「已經在水邊了」；寫「溪邊」照實回報、不動", function()
	local g = T.flat(-250, -230, 18)
	-- 平台鋪平了 18 m：十二步外挖的那段溪一定是最近的淡水
	T.check(not island_actors.water_near(g, 16, island_actors.FRESH), "平台上本來沒有流水")
	-- 腳下一片一格深的海水（站得到底）；東邊十幾步外一段溪
	for dx = -3, 3 do
		for dz = -3, 3 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = "island_nodes:sea_water_source" })
		end
	end
	for dz = -1, 1 do
		core.set_node(vector.offset(g, 12, -1, dz), { name = "island_nodes:water_source" })
	end
	local st = T.actor(g, {})
	T.wait(function() return st.in_water end, 10, "人站在海裡")
	T.check(seen_text(st):find("有流水", 1, true) and not seen_text(st):find("就在旁邊有流水", 1, true),
		"看得到溪、不在旁邊：" .. seen_text(st))
	local p_sea = st.obj:get_pos()
	T.eq(T.intent(st, { action = "walk", target = "溪邊" }, 20), "對象寫的是「溪邊」，沒有編號，沒有動", "寫名字：世界不替他認是哪一處水")
	T.check(vector.distance(st.obj:get_pos(), p_sea) < 1, "寫名字人沒有動")
	local said = T.go(st, "流水", nil, 60)
	T.check(said ~= "已經在水邊了", "泡在海裡不算已經在溪邊：" .. tostring(said))
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FRESH), "走到了溪邊（剛剛：" .. tostring(said) .. "）")
	T.eq(T.act(st, { action = "drink", target = "流水" }, 30), "捧起溪水喝了，口不渴了", "喝到的是溪水")
	-- 已經在溪邊再寫一次：原地回報
	T.eq(T.go(st, "流水", nil, 30), "已經在水邊了", "搆得到水就是已經在水邊")
	T.remove(st)
end)

case("走到水邊卻搆不到（水在坑底、坑口圍著石頭到不了邊）：照實講差在哪，不說成沒有水", function()
	local g = T.flat(-250, -300, 10)
	-- 東邊六步一口窄井似的坑：水面在地面下兩格（看得到，D70 要寫得出它的號），
	-- 坑口圍一圈三格高的石頭（爬不上去），人到不了坑邊、伸手搆不到
	local w = vector.offset(g, 6, -3, 0)
	for dx = -1, 1 do
		for dz = -1, 1 do
			for dy = 0, 2 do
				if dx ~= 0 or dz ~= 0 then
					core.set_node(vector.offset(g, 6 + dx, dy, dz), { name = "island_nodes:stone" })
				end
			end
		end
	end
	core.set_node(vector.offset(g, 6, -1, 0), { name = "air" })
	core.set_node(vector.offset(g, 6, -2, 0), { name = "air" })
	core.set_node(w, { name = "island_nodes:water_source" })
	local st = T.actor(g, {})
	T.sleep(1)
	T.check(seen_text(st):find("有流水", 1, true), "看得到坑裡的水：" .. seen_text(st))
	-- walk 寫那一處水的編號（D70）
	local said = tostring(T.go(st, "流水", nil, 30))
	-- 停的地方離那一格水平一步上下：落在一步以內講「在下面」，再遠一點講方向和遠近，兩種都是照實講
	T.check(said == "走到了，可是水在下面，太低了，搆不到" or said == "走到了，可是水在東幾步外，還搆不到",
		"到了照實講：" .. said)
	T.remove(st)
	core.set_node(w, { name = "island_nodes:dirt" })
end)

-- ---------- 端著水走、什麼時候灑、容器之間倒水、煮飯要水（SPEC §3.5.1、§4.3） ----------
local POT = "island_items:iron_pot"
local function pot_water(n, boiled)
	return ("island_items:iron_pot_%s_%d"):format(boiled and "boiled" or "water", n)
end
local function sunny()
	T.fine_weather() -- 要的是火：固定成晴天
end

case("端水：溪邊裝鍋→端著走到十公尺外的火邊→水還在→燒開；火不在手邊不替他走；端著走得慢，回報和身體欄照實講", function()
	local g = T.flat(-200, 20, 14)
	T.set_day(1)
	sunny()
	local spring = vector.offset(g, -6, 0, 0)
	for dz = -1, 1 do
		core.set_node(vector.offset(spring, -2, -1, dz), { name = "island_nodes:water_source" })
	end
	local fire = vector.offset(g, 5, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	local st = T.actor(spring, { { name = POT, count = 1 } })
	T.sleep(1)
	T.check(vector.distance(st.obj:get_pos(), fire) >= 10, "火在十公尺外")
	T.eq(T.act(st, { action = "fill_waterskin", target = "鐵鍋", with = "流水" }, 20), "鐵鍋裝滿了", "溪邊裝鍋")
	local feel = table.concat(island_actors.snapshot(st)["身體"], "｜")
	T.check(feel:find("兩手端著裝了水的鍋，走不快", 1, true), "身體欄講到端著水：" .. feel)
	-- 火在十公尺外：回報火在哪，世界不替他走過去（R5）；他自己端著走到火邊再燒
	local far = T.craft(st, "iron_pot_boil_4")
	T.check(far:find("在東 ", 1, true) and far:find("伸手搆不到，什麼也沒做$"), "火不在手邊：" .. far)
	T.check(vector.distance(st.obj:get_pos(), fire) >= 10, "人沒有走過去")
	T.go_node(st, "group:fire")
	T.eq(st.note, "端著裝了水的鍋，走得慢", "走路的回報帶一句為什麼慢、沒有灑")
	T.eq(T.craft(st, "iron_pot_boil_4", { timeout = 240 }), "做好了：燒開水", "走到火邊燒開了")
	T.check(island_actors.at_hand(st.obj:get_pos(), island_actors.FIRE), "人在火邊")
	T.eq(T.count(st, pot_water(4, true)), 1, "4 公升一滴沒少，燒開了")

	-- 同一模擬秒走多遠：端著水是空鍋的五成（island_items.CARRY.walk_factor）。
	-- 直接推一步來量（不靠時鐘取樣：伺服器忙的時候一步就走完整段路）
	local function walk_1s(held)
		st.held = held
		local from = vector.offset(spring, 0, 0, 4) -- 往東的路上沒有東西擋（火在三公尺外）
		st.obj:set_pos(from)
		T.sleep(1)
		island_actors.walk_to(st, vector.offset(from, 12, 0, 0), nil)
		local p0 = st.obj:get_pos()
		island_actors.step(st, 1, 0.2, false)
		local d = st.last_pos.x - p0.x
		st.act, st.queue = { kind = "idle" }, nil
		return d
	end
	-- 走多快照 §3.1 的速度函式（平的草地空手約 0.84 m/s，不是以前的 2.6）；鍋裡的 2 公升水本身也是負重，
	-- 所以兩者的比＝端水的五成 × 負重那一項的比（同一個函式算），不是剛好五成
	local function load_f(held)
		st.held = held
		return island_pace.load_factor(island_actors.carried_kg(st) / st.body.weight)
	end
	local wet, dry = { { name = pot_water(2), count = 1 } }, { { name = POT, count = 1 } }
	local want = island_items.CARRY.walk_factor * load_f(wet) / load_f(dry)
	local slow, fast = walk_1s(wet), walk_1s(dry)
	T.check(fast > 0.3 and math.abs(slow / fast - want) < 0.01,
		("一模擬秒：端著水走 %.3f 公尺、空鍋 %.3f 公尺（%.3f 倍，應為 %.3f）"):format(slow, fast, slow / fast, want))
	st.note = nil
	feel = table.concat(island_actors.snapshot(st)["身體"], "｜")
	T.check(not feel:find("端著", 1, true), "空鍋身體欄沒有那一句：" .. feel)
	island_weather.force = nil
	core.remove_node(fire)
	T.remove(st)
end)

case("端水：灑不灑查表——表上每一筆照表走；等重試、等大腦、走過去的那一段不算在做那個動作", function()
	local g = T.flat(-200, 70)
	local st = T.actor(g, {})
	T.sleep(1)
	for _, list in ipairs({ island_items.CARRY.moves, island_items.CARRY.actions }) do
		for _, e in ipairs(list) do
			st.held = { { name = pot_water(3), count = 1 }, { name = "island_items:waterskin_full", count = 1 },
				{ name = "island_items:bamboo_tube_full", count = 1 } }
			st.note = nil
			T.eq(island_actors.carry_check(st, e.id), e.spill, "表上寫的：" .. e.id)
			T.eq(T.count(st, POT), e.spill and 1 or 0, e.id .. "：鍋" .. (e.spill and "空了" or "沒事"))
			T.eq(T.count(st, "island_items:waterskin_full") + T.count(st, "island_items:bamboo_tube_full"), 2,
				e.id .. "：閉口的水囊、竹筒不會灑")
			if e.spill then
				T.eq(st.note, e.zh .. "，鍋裡的水灑光了", "照實回報為什麼灑")
			end
		end
	end
	-- 這一刻算哪一筆
	st.doing = "chop_tree"
	T.eq(island_actors.carry_mode(st, { kind = "walk" }), "walk", "走向樹的那一段算走路")
	T.eq(island_actors.carry_mode(st, { kind = "chop" }), "chop_tree", "砍起來才算砍樹")
	T.eq(island_actors.carry_mode(st, { kind = "busy", left = 30, wait = true }), nil, "等重試不算")
	T.eq(island_actors.carry_mode(st, { kind = "busy", left = 30, thinking = true }), nil, "等大腦不算")
	T.eq(island_actors.carry_mode(st, { kind = "busy", left = 0 }), nil, "不花時間的銜接不算")
	T.eq(island_actors.carry_mode(st, { kind = "busy", left = 30, carry = "dismantle" }), "dismantle", "拆構件另外一筆")
	T.eq(island_actors.carry_mode(st, { kind = "sleep" }), "sleep", "睡著")
	T.eq(island_actors.carry_mode(st, { kind = "hunt" }), "attack", "追獵")
	T.remove(st)
end)

case("端水：整地、睡覺會灑，照實回報；撿東西、放下、遞給人不灑，放下的鍋水還在", function()
	local g = T.flat(-200, 120)
	T.set_day(1)
	local st = T.actor(g, { { name = pot_water(4), count = 1 }, { name = "island_items:hoe", count = 1 } })
	T.sleep(1)
	-- 整地：兩手揮鋤
	local wake = T.act(st, { action = "till", with = T.item(st, "island_items:hoe"), at = T.at(vector.offset(g, 1, 0, 0)) }, 120)
	T.eq(T.count(st, POT), 1, "整地：鍋空了")
	T.check(island_actors.snapshot(st)["剛剛"] == wake .. "；翻土整地，鍋裡的水灑光了",
		"剛剛那句講到灑了：" .. tostring(island_actors.snapshot(st)["剛剛"]))
	-- 睡覺：躺下時鍋還在身上
	st.held = { { name = pot_water(2, true), count = 1 } }
	st.body.fatigue = 0.9
	island_actors.apply_intent(st, { action = "sleep" })
	T.wait(function() return T.count(st, POT) == 1 end, 20, "睡著後鍋空了")
	T.check((st.note or ""):find("躺下睡著，鍋裡的水灑光了", 1, true), "回報：" .. tostring(st.note))
	st.act = { kind = "idle" }
	T.sleep(1)
	-- 不夠睏沒睡成：沒躺下，水還在
	st.held = { { name = pot_water(2), count = 1 } }
	st.body.fatigue = 0
	T.intent(st, { action = "sleep" }, 20)
	T.eq(T.count(st, pot_water(2)), 1, "沒睡成，水還在")
	-- 撿東西不灑
	core.add_item(vector.offset(st.obj:get_pos(), 1, 0.5, 0), "island_items:branches 1")
	T.sleep(1)
	T.act(st, { action = "pick_up", target = { "枝柴", col = "看到" }, count = "1" }, 30)
	T.eq(T.count(st, "island_items:branches"), 1, "撿到了（剛剛：" .. tostring(st.wake) .. "）")
	T.eq(T.count(st, pot_water(2)), 1, "撿東西：水還在")
	-- 遞給身邊的人不灑
	local other = T.actor(vector.offset(st.obj:get_pos(), 1, 0, 1), {}, { name = "接鍋的" })
	st.known[other.id] = "接鍋的"
	local far_one = T.actor(vector.offset(st.obj:get_pos(), -8, 0, 0), {}, { name = "遠的" })
	st.known[far_one.id] = "遠的"
	T.sleep(1)
	local pot_no = T.item(st, pot_water(2))
	-- 兩欄都沒寫（R1＋R8）、寫了名字（R2）、給的人在八步外（R5）：照實講，鍋還在身上
	T.eq(T.intent(st, { action = "give", count = "1" }, 20), "沒寫要給哪一樣；沒寫要給誰，東西沒給出去", "給：兩欄都沒寫")
	T.eq(T.intent(st, { action = "give", target = pot_no, to = "接鍋的", count = "1" }, 20),
		"to寫的是「接鍋的」，沒有編號，東西沒給出去", "給：寫了名字")
	local far_give = T.act(st, { action = "give", target = pot_no, to = "遠的", count = "1" }, 20)
	T.check(far_give:find("伸手搆不到，東西沒給出去$"), "給的人不在手邊：" .. far_give)
	T.eq(T.count(st, pot_water(2)), 1, "三次都沒給出去")
	local gave = T.act(st, { action = "give", target = pot_no, to = "接鍋的", count = "1" }, 30)
	T.check(T.bare(gave) == "把 鐵鍋（裝著 2 公升水） 1 個給了 接鍋的" and gave:find("^把 %[%d+%] "), "給的回報帶編號：" .. tostring(gave))
	T.eq(T.count(other, pot_water(2)), 1, "遞過去水還在（剛剛：" .. tostring(st.wake) .. "）")
	-- 放在地上不灑
	local put = T.act(other, { action = "put_down", target = T.item(other, pot_water(2)), count = "1" }, 30)
	T.check(T.bare(put):find("^放下了 鐵鍋（裝著 2 公升水） 1 個，在") and put:find("，是 %[%d+%]$"), "放下的回報帶編號和落點：" .. tostring(put))
	T.sleep(1)
	local heaps = T.drops(st, pot_water(2))
	T.eq(#heaps, 1, "地上那一口鍋看得到")
	T.act(st, { action = "pick_up", target = island_refs.tag(heaps[1].no), count = "1" }, 30)
	T.eq(T.count(st, pot_water(2)), 1, "放下再拿起來水還在（剛剛：" .. tostring(st.wake) .. "）")
	T.remove(st)
	T.remove(other)
	T.remove(far_one)
end)

case("端水：涉過踩得到底的水不灑；下到踩不到底的水裡灑光", function()
	-- 岸邊一格就下得去、水淹到腰的淺溪（寬 3 格）：踩得到底
	local g = T.flat(-200, 170)
	for dx = -1, 1 do
		for dz = -8, 8 do
			core.set_node({ x = g.x + dx, y = g.y - 1, z = g.z + dz }, { name = "island_nodes:water_source" })
		end
	end
	-- 從西岸走下水，走到溪心
	local st = T.actor(vector.offset(g, -4, 0, 0), { { name = pot_water(4), count = 1 } })
	T.sleep(1)
	island_actors.walk_to(st, vector.offset(g, 0, -1, 0), nil)
	T.wait(function() return st.act.kind == "idle" end, 120, "走到溪心")
	T.wait(function() return st.in_water and st.on_bottom end, 10, "站在水裡、踩得到底")
	T.eq(island_actors.carry_mode(st, { kind = "walk" }), "wade", "這樣走算涉水")
	T.eq(T.count(st, pot_water(4)), 1, "走下水，水還在")
	-- 再走上東岸
	island_actors.walk_to(st, vector.offset(g, 4, 0, 0), nil)
	T.wait(function() return st.act.kind == "idle" end, 120, "上東岸")
	T.check(st.obj:get_pos().x > g.x + 2 and not st.in_water, "過了溪（剛剛：" .. tostring(st.wake) .. "）")
	T.eq(T.count(st, pot_water(4)), 1, "涉水過溪，水還在")
	T.remove(st)
	-- 深水池：踩不到底
	local pg = pool(-140, 170, "island_nodes:water_source")
	local sw = T.actor({ x = pg.x, y = pg.y - 3, z = pg.z }, { { name = pot_water(4), count = 1 } })
	T.wait(function() return T.count(sw, POT) == 1 end, 20, "泡進深水，鍋空了")
	T.check((sw.note or ""):find("下到踩不到底的水裡，鍋裡的水灑光了", 1, true), "回報：" .. tostring(sw.note))
	T.remove(sw)
end)

case("端水：一格的坡照走不灑；兩格高的坎手腳並用爬上去、跳下來都會灑", function()
	local g = T.flat(-140, 120)
	-- 東邊：一格高的台階；再往東兩格高的坎
	for dz = -3, 3 do
		for dx = 3, 9 do
			core.set_node({ x = g.x + dx, y = g.y, z = g.z + dz }, { name = "island_nodes:dirt" })
			if dx >= 6 then
				core.set_node({ x = g.x + dx, y = g.y + 1, z = g.z + dz }, { name = "island_nodes:dirt" })
				core.set_node({ x = g.x + dx, y = g.y + 2, z = g.z + dz }, { name = "island_nodes:dirt" })
			end
		end
	end
	local st = T.actor(g, { { name = pot_water(4), count = 1 } })
	T.sleep(1)
	island_actors.walk_to(st, vector.offset(g, 4, 1, 0), nil)
	T.wait(function() return st.act.kind == "idle" end, 60, "走上一格的台階")
	T.check(st.obj:get_pos().y > g.y + 0.4, "上了台階")
	T.eq(T.count(st, pot_water(4)), 1, "一格的坡：水還在")
	island_actors.walk_to(st, vector.offset(g, 7, 3, 0), nil)
	T.wait(function() return st.act.kind == "idle" end, 60, "爬上兩格高的坎")
	T.check(st.obj:get_pos().y > g.y + 2.4, "爬上去了（y 差 " .. (st.obj:get_pos().y - g.y) .. "）")
	T.eq(T.count(st, POT), 1, "爬高：鍋空了")
	T.check((st.note or ""):find("手腳並用往上爬，鍋裡的水灑光了", 1, true), "回報：" .. tostring(st.note))
	-- 從坎上跳回台階（落差兩格）
	st.held = { { name = pot_water(1, true), count = 1 } }
	st.note = nil
	island_actors.walk_to(st, vector.offset(g, 4, 1, 0), nil)
	T.wait(function() return st.act.kind == "idle" end, 60, "跳下來")
	T.check(st.obj:get_pos().y < g.y + 1, "下來了")
	T.eq(T.count(st, POT), 1, "落下：鍋空了")
	T.check((st.note or ""):find("從高處落下，鍋裡的水灑光了", 1, true), "回報：" .. tostring(st.note))
	T.remove(st)
end)

case("倒水：水囊、竹筒的水倒進鍋；兩筒竹筒倒滿一個水囊、一個水囊倒滿兩個竹筒；生水混開水算生水；裝不下、不夠、空的都照實講", function()
	local g = T.flat(-140, 70)
	local st = T.actor(g, {})
	T.sleep(1)
	local SKIN, SKIN_B, SKIN_E = "island_items:waterskin_full", "island_items:waterskin_boiled", "island_items:waterskin_empty"
	local TUBE, TUBE_B, TUBE_E = "island_items:bamboo_tube_full", "island_items:bamboo_tube_boiled", "island_items:bamboo_tube_empty"
	-- 倒水（D70）：target＝倒進哪一個、with＝從哪一個倒出來；就是這一個倒進那一個，世界不替他湊整數個
	local function pour(held, from, into)
		st.held = held
		return T.act(st, { action = "fill_waterskin", target = T.item(st, into), with = T.item(st, from) }, 20)
	end
	-- 水囊 → 鍋：1.8 公升記 2 公升
	T.eq(pour({ { name = SKIN, count = 1 }, { name = POT, count = 1 } }, SKIN, POT),
		"把水囊裡的水倒進鍋，倒了 2 公升，鍋裡現在有 2 公升水；水囊空了", "水囊倒進空鍋")
	T.eq(T.count(st, pot_water(2)), 1, "鍋裡 2 公升生水")
	T.eq(T.count(st, SKIN_E), 1, "水囊空了")
	-- 竹筒 → 鍋：1 公升；身上有兩筒，一次倒一筒
	T.eq(pour({ { name = TUBE_B, count = 2 }, { name = POT, count = 1 } }, TUBE_B, POT),
		"把竹筒裡的燒開過的水倒進鍋，倒了 1 公升，鍋裡現在有 1 公升燒開過的水；竹筒空了", "竹筒倒進空鍋，還是燒開過的")
	T.eq(T.count(st, pot_water(1, true)), 1, "鍋裡 1 公升燒開過的水")
	T.eq(T.count(st, TUBE_B), 1, "一次倒一筒")
	-- 混：燒開過的倒進生水、生水倒進燒開過的，都算生水
	T.eq(pour({ { name = TUBE_B, count = 1 }, { name = pot_water(1), count = 1 } }, TUBE_B, pot_water(1)),
		"把竹筒裡的燒開過的水倒進鍋，倒了 1 公升，鍋裡現在有 2 公升水（生水和燒開過的水混在一起，算生水）；竹筒空了", "開水倒進生水")
	T.eq(T.count(st, pot_water(2)), 1, "整鍋算生水")
	pour({ { name = SKIN, count = 1 }, { name = pot_water(1, true), count = 1 } }, SKIN, pot_water(1, true))
	T.eq(T.count(st, pot_water(3)), 1, "生水倒進開水：整鍋算生水")
	pour({ { name = SKIN_B, count = 1 }, { name = pot_water(2, true), count = 1 } }, SKIN_B, pot_water(2, true))
	T.eq(T.count(st, pot_water(4, true)), 1, "開水倒進開水：還是開水")
	-- 鍋裡裝不下一整個水囊：不倒
	T.eq(pour({ { name = SKIN, count = 1 }, { name = pot_water(3), count = 1 } }, SKIN, pot_water(3)),
		"鍋裡只裝得下 1 公升，一個水囊的水倒不完，沒倒", "裝不下")
	T.eq(T.count(st, SKIN), 1, "水囊沒動")
	st.held = { { name = SKIN, count = 1 }, { name = pot_water(4), count = 1 } }
	local full_pot = T.item(st, pot_water(4))
	T.eq(pour(st.held, SKIN, pot_water(4)), full_pot .. " 鐵鍋（裝著 4 公升水）已經是滿的，倒不進去，沒倒", "鍋滿了")
	st.held = { { name = SKIN_E, count = 1 }, { name = POT, count = 1 } }
	local dry_skin = T.item(st, SKIN_E)
	T.eq(pour(st.held, SKIN_E, POT), dry_skin .. " 水囊（空）是空的，沒有水可以倒，沒倒", "空的水囊")
	-- 鍋 → 水囊：倒滿一個水囊用 2 公升（灑一點）
	T.eq(pour({ { name = pot_water(3, true), count = 1 }, { name = SKIN_E, count = 1 } }, pot_water(3, true), SKIN_E),
		"把鍋裡的燒開過的水倒進水囊，水囊裝滿了，倒的時候灑了一點；鍋裡還有 1 公升", "鍋倒進水囊")
	-- 鍋 → 鍋：倒到滿或倒完為止，回報實際倒了多少
	st.held = { { name = pot_water(3), count = 1 }, { name = "island_items:clay_pot_water_2", count = 1 } }
	T.eq(pour(st.held, pot_water(3), "island_items:clay_pot_water_2"),
		"把鐵鍋裡的水倒進陶鍋，倒了 2 公升，陶鍋裡現在有 4 公升水；鐵鍋裡還有 1 公升", "鍋倒進鍋：倒到滿為止")
	T.eq(T.count(st, pot_water(1)), 1, "倒出來的那一口剩 1 公升")
	T.eq(T.count(st, "island_items:clay_pot_water_4"), 1, "倒進去的那一口滿了")
	-- 竹筒 ↔ 水囊：一個倒進一個，容量不一樣（1 公升、1.8 公升），容器記不了零頭＝沒倒；世界不替他湊兩筒
	T.eq(pour({ { name = TUBE, count = 2 }, { name = SKIN_E, count = 1 } }, TUBE, SKIN_E),
		"一個竹筒的水倒不滿水囊，沒倒", "竹筒倒水囊：不替他湊兩筒")
	T.eq(T.count(st, TUBE), 2, "兩筒都沒動")
	T.eq(T.count(st, SKIN_E), 1, "水囊還是空的")
	T.eq(pour({ { name = SKIN_B, count = 1 }, { name = TUBE_E, count = 2 } }, SKIN_B, TUBE_E),
		"一個竹筒裝不下一個水囊的水，沒倒", "水囊倒竹筒：不替他分兩筒")
	T.eq(T.count(st, SKIN_B), 1, "水囊沒動")
	-- 倒進去的不是容器（R6）、倒出來的那一個沒寫（R8）
	st.held = { { name = pot_water(3), count = 1 }, { name = TUBE_E, count = 1 }, { name = "island_items:rice", count = 1 } }
	local rice = T.item(st, "island_items:rice")
	T.eq(T.act(st, { action = "fill_waterskin", target = rice, with = T.item(st, pot_water(3)) }, 20),
		rice .. " 米（一斤裝）在身上，可是它不是裝水的容器，沒裝", "米不是容器")
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, TUBE_E) }, 20), "沒寫水從哪裡來，沒裝",
		"沒寫從哪裡倒：不替他從鍋裡倒")
	T.eq(T.count(st, pot_water(3)), 1, "鍋裡的水沒動")
	T.remove(st)
end)

case("倒水：站在淡水邊，with 寫容器就是倒水、寫流水就是在水邊裝；大海裝不了", function()
	local g = T.flat(-140, 20)
	local spring = vector.offset(g, 0, 0, 0)
	for dz = -1, 1 do
		core.set_node(vector.offset(spring, 2, -1, dz), { name = "island_nodes:water_source" })
	end
	local st = T.actor(spring, { { name = "island_items:waterskin_full", count = 1 }, { name = POT, count = 1 } })
	T.sleep(1)
	T.eq(T.act(st, { action = "fill_waterskin", target = "鐵鍋", with = "水囊（滿）" }, 20),
		"把水囊裡的水倒進鍋，倒了 2 公升，鍋裡現在有 2 公升水；水囊空了", "with 寫水囊：倒")
	T.eq(T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = "流水" }, 20), "水囊裝滿了", "with 寫流水：在水邊裝")
	-- 已經滿的：照實講
	local skin = T.no(st, "水囊（滿）")
	local full = T.act(st, { action = "fill_waterskin", target = skin, with = "流水" }, 20)
	T.check(full:find(skin .. " 水囊（滿）", 1, true) and full:find("已經是滿的，沒裝$"), "滿的不必再裝：" .. full)
	T.remove(st)
	-- 大海：容器裡的水記不了是淡水還是海水，裝不了（R6；裁定 9）
	local s = pool(-140, 40, "island_nodes:sea_water_source")
	local sea = T.actor({ x = s.x + 3.5, y = s.y, z = s.z }, { { name = "island_items:waterskin_empty", count = 1 } })
	T.sleep(1)
	local said = T.act(sea, { action = "fill_waterskin", target = "水囊（空）", with = "大海" }, 20)
	T.check(said:find("大海在", 1, true) and said:find("可是它不是流水、井或裝著水的容器，沒裝$"), "大海不是裝得了的水源：" .. said)
	T.eq(T.count(sea, "island_items:waterskin_empty"), 1, "水囊還是空的")
	T.remove(sea)
end)

case("煮飯要水：鍋裡沒水照實講；火不在手邊不替他走；1–2 公升煮成飯、3 公升稠粥、4 公升粥，煮完鍋空了；粥補得到水、不帶生水的病原", function()
	local g = T.flat(-80, 70)
	sunny()
	local fire = vector.offset(g, 6, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	local st = T.actor(g, { { name = POT, count = 1 }, { name = "island_items:rice", count = 3 } })
	T.sleep(1)
	-- 煮飯（D70）：target＝那堆火、with＝鍋和米那兩行
	local RICE = "island_items:rice"
	local function cook_with(pot)
		return T.act(st, { action = "cook_rice", target = T.node(st, "group:fire"), with = T.items(st, pot, RICE) }, 240)
	end
	-- 火在六公尺外：回報火在哪，不替他走過去（R5）
	st.held = { { name = pot_water(2), count = 1 }, { name = RICE, count = 3 } }
	local far = cook_with(pot_water(2))
	T.check(far:find("在東 6 公尺外", 1, true) and far:find("伸手搆不到，沒煮$"), "火不在手邊：" .. far)
	T.check(vector.distance(st.obj:get_pos(), g) < 1, "沒有替他走到火邊")
	T.eq(T.count(st, RICE), 3, "米沒動")
	T.go_node(st, "group:fire")
	local fire_no = T.node(st, "group:fire")
	-- 沒寫火（R1）、寫了名字（R2）、with 少了米或鍋（R9）：什麼都沒煮
	T.eq(T.act(st, { action = "cook_rice", with = T.items(st, pot_water(2), RICE) }, 20), "沒寫要在哪一堆火上煮，沒煮", "沒寫火")
	T.eq(T.intent(st, { action = "cook_rice", target = "營火", with = T.items(st, pot_water(2), RICE) }, 20),
		"對象寫的是「營火」，沒有編號，沒煮", "寫了名字")
	local rice = T.item(st, RICE)
	T.eq(T.act(st, { action = "cook_rice", target = fire_no, with = T.item(st, pot_water(2)) }, 20),
		"with 沒寫米；身上的米有 " .. rice .. " 米（一斤裝），沒煮", "沒寫米：列出身上的米，不替他拿")
	local pot_no = T.item(st, pot_water(2))
	T.eq(T.act(st, { action = "cook_rice", target = fire_no, with = rice }, 20),
		"with 沒寫鍋；身上的鍋有 " .. pot_no .. " 鐵鍋（裝著 2 公升水），沒煮", "沒寫鍋")
	T.eq(T.count(st, RICE), 3, "米沒動")
	-- 空鍋
	st.held = { { name = POT, count = 1 }, { name = RICE, count = 3 } }
	T.eq(cook_with(POT), T.item(st, POT) .. " 鐵鍋裡沒有水，沒煮", "空鍋")
	T.eq(T.count(st, RICE), 3, "米沒動")
	T.eq(island_items.COOK_WATER_L, 1, "一斤米要 1 公升水")
	-- 鍋裡 2 公升生水：煮完鍋空了
	st.held = { { name = pot_water(2), count = 1 }, { name = RICE, count = 3 } }
	T.eq(cook_with(pot_water(2)), "飯煮好了，鍋裡的水煮乾了", "有水煮得成")
	T.eq(T.count(st, "island_items:cooked_rice"), 3, "一斤米三餐")
	T.eq(T.count(st, RICE), 2, "用掉一斤米")
	T.eq(T.count(st, POT), 1, "鍋空了")
	T.check(cook_with(POT):find("裡沒有水，沒煮", 1, true) and st.wake:find(" 鐵鍋", 1, true), "煮完沒水不能接著煮：" .. tostring(st.wake))
	-- 燒開過的水一樣能煮
	st.held = { { name = pot_water(1, true), count = 1 }, { name = RICE, count = 1 } }
	T.eq(cook_with(pot_water(1, true)), "飯煮好了，鍋裡的水煮乾了", "燒開過的水也能煮")
	-- 2 公升還是飯；3 公升是稠粥 6 碗、4 公升是粥 8 碗：米一樣多，總熱量不變
	local function cook(n_l, boiled)
		st.held = { { name = pot_water(n_l, boiled), count = 1 }, { name = RICE, count = 1 } }
		return cook_with(pot_water(n_l, boiled))
	end
	T.eq(cook(3), "鍋裡的水多，煮出來是稠粥：6 碗；鍋空了", "3 公升：稠粥")
	T.eq(T.count(st, "island_items:congee_thick"), 6, "六碗")
	T.eq(T.count(st, POT), 1, "鍋空了")
	T.eq(cook(4, true), "鍋裡的水多，煮出來是粥：8 碗；鍋空了", "4 公升：粥")
	T.eq(T.count(st, "island_items:congee"), 8, "八碗")
	-- 喝一碗粥：有熱量、補到水、不帶生水的病原（用生水煮的也一樣，煮開了）
	cook(4)
	st.body.water_deficit, st.body.pathogen, st.body.draws, st.body.raw_l = 2, 0, 0, 0
	local before = st.body.reserve
	T.eq(T.act(st, { action = "eat", target = T.item(st, "island_items:congee") }, 60), "喝了一碗粥", "吃粥")
	T.check(st.body.reserve > before, "有熱量")
	T.check(math.abs(st.body.water_deficit - (2 - 0.375)) < 0.05, "一碗補 0.375 公升水（剩 " .. st.body.water_deficit .. "）")
	-- 發病是機率模型（SPEC §4.1）：熟食一份擲一次骰；粥裡的水煮開過，不擲、也不算進「喝了多少生水」
	T.eq(st.body.draws, 1, "只有熟食那一次骰，粥裡的水不擲")
	T.eq(st.body.raw_l, 0, "粥裡的水不算生水")
	-- 身上沒鍋、沒米：with 少了那一類（R9；身上沒有就不列）
	st.held = { { name = RICE, count = 1 } }
	T.eq(T.act(st, { action = "cook_rice", target = fire_no, with = T.item(st, RICE) }, 20), "with 沒寫鍋，沒煮", "沒鍋")
	st.held = { { name = pot_water(4), count = 1 } }
	T.eq(T.act(st, { action = "cook_rice", target = fire_no, with = T.item(st, pot_water(4)) }, 20), "with 沒寫米，沒煮", "沒米")
	-- 通則講得到
	T.check(island_items.USE[POT]:find("鍋裡要有水", 1, true), "空鍋那一條講到要水")
	T.check(island_items.USE["island_items:rice"]:find("加 1 公升水", 1, true)
		and island_items.USE["island_items:rice"]:find("4 公升煮成八碗粥", 1, true), "米那一條講到水量、水多是粥")
	island_weather.force = nil
	core.remove_node(fire)
end)

-- 自動走過去只走向看得到、記得的水（SPEC §4.3「自動走過去」、§4.2「記得的水」）。
-- 起因：原本喝水、裝水會自己走到 40 m 內的溪，不管看不看得到，等於憑空知道水在哪。
-- 看不看得到照視角函式（SPEC §4.2）：一格水白天、沒有月亮的半夜都看得到約 20 m（身邊的水只掃到這麼遠），
-- 所以「看不到」用距離做（23 m），不是用天黑做——這一條原本假設半夜只看得到 6 m，那是改成視角函式之前的數
case("看不到的溪寫不出編號（白天、半夜都一樣）；看過的記得、方位欄有它的號、走得回去；記得的地方沒有水了照實講", function()
	T.far_land(false) -- 只管身邊挖的那段水（同「看過流水的地方」）
	local g = T.flat(-330, -200, 14) -- 同「看過流水的地方」：查過 45 m 內沒有天然的溪
	T.check(not island_actors.water_near(g, 45, island_actors.FRESH), "這一帶本來沒有流水")
	local w = vector.offset(g, 10, -1, 0)
	for dz = -1, 1 do
		core.set_node(vector.offset(w, 0, 0, dz), { name = "island_nodes:water_source" })
	end
	local out = vector.offset(g, -13, 0, 0) -- 離水 23 m：比身邊的水掃得到的範圍遠一點
	local st = T.actor(out, { { name = "island_items:waterskin_empty", count = 1 } })
	for _, tod in ipairs({ 0.5, 0 }) do
		core.set_timeofday(tod)
		T.sleep(1)
		local tag = tod == 0 and "半夜" or "白天"
		T.check(vector.distance(st.obj:get_pos(), w) > island_actors.sight_r("water"), tag .. "：水在看得到的範圍外")
		T.check(not seen_text(st):find("流水", 1, true), tag .. "看不到二十幾公尺外的流水：" .. seen_text(st))
	end
	-- 動作只在半夜試一輪（同一句碰壁的回報連著來會被記成「試過了」、越試越久，那是另一條規則）
	-- 看不到也不記得：快照裡沒有水的號，寫名字＝照實回報（R2），世界不替他找
	T.eq(T.intent(st, { action = "drink", target = "溪水" }, 20), "對象寫的是「溪水」，沒有編號，沒喝", "喝水：世界不替他找水")
	T.eq(T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = "" }, 20), "沒寫水從哪裡來，沒裝", "裝水也是")
	T.eq(T.intent(st, { action = "walk", target = "溪邊" }, 20), "對象寫的是「溪邊」，沒有編號，沒有動", "走路也不替他找")
	T.check(vector.distance(st.obj:get_pos(), out) < 1, "人沒有動")
	-- 走近看過一次（半夜十步外也看得到）：記得在哪
	st.obj:set_pos(g)
	T.sleep(1)
	T.check(seen_text(st):find("東不遠處有流水", 1, true) or seen_text(st):find("東幾步外有流水", 1, true),
		"走近了看得到：" .. seen_text(st))
	st.obj:set_pos(out)
	T.sleep(1)
	T.check(not seen_text(st):find("流水", 1, true), "走遠了又看不到：" .. seen_text(st))
	local where = table.concat(island_actors.snapshot(st)["方位"] or {}, "｜")
	T.check(where:find("看過流水的地方在東", 1, true), "看不到了、方位欄記得：" .. where)
	-- 記得的溪有號：裝水寫它＝照它那一行的座標算距離，搆不到（R5），不替他走回去
	local far = T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = "看過流水的地方" }, 20)
	T.check(far:find("看過流水的地方在東 ", 1, true) and far:find("伸手搆不到，沒裝$"), "記得的溪在遠處：" .. far)
	T.check(vector.distance(st.obj:get_pos(), out) < 1, "人沒有動")
	-- 半夜自己走回去（walk 寫那個號），到了再裝
	T.go(st, "看過流水的地方")
	T.eq(T.act(st, { action = "fill_waterskin", target = "水囊（空）", with = "流水" }, 120), "水囊裝滿了", "走回記得的溪裝得到")
	T.check(not st.in_water, "沒有踩進水裡")
	core.set_timeofday(0.5)
	T.remove(st)
end)
