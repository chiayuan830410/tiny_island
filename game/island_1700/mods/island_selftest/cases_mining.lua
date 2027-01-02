-- 礦點與採礦（SPEC §3.1、§3.5.4、§4.3 挖掘）：生成出來的礦點跟規則對得上；挖礦要不要鎬、得到什麼、
-- 挖完那一格就沒有了；鎬會磨損；快照叫得出名字。

local case, T = island_selftest.case, island_selftest.T

local RATE_MIN = island_clock.RATE / 60 -- 動作計時的一秒＝幾模擬分鐘

local function mine_of(id)
	return core.registered_nodes["island_nodes:ore_" .. id]._mine
end

-- 等一個挖的動作做完要給幾真實秒（模擬分鐘 → 真實秒，外加走過去的時間）
local function secs(mins)
	return mins / RATE_MIN + 30
end

local function seen_txt(st)
	return table.concat(island_actors.snapshot(st)["看到"], "｜")
end

-- 看得到的、方塊是 node 的那一樣裡最近的那一格的編號（dig 的 target：礦點、石頭地；D70 寫編號）
local function ore_no(st, node)
	local no = T.node(st, node)
	if not no then
		error(("%s的快照裡沒有 %s"):format(st.name, node), 2)
	end
	return no
end

-- 挖 target 寫的那一格（with＝鎬那一行的編號，不寫＝空手）
local function dig(st, target, with, timeout)
	return T.act(st, { action = "dig", target = target, with = with }, timeout)
end

-- 生成出來的地要對照規則的案例：讀地圖都寫在 T.emerge／T.emerge_all 的 fn 裡（生成完、讀進記憶體的那一步）。
-- 以前這裡自己包一層引擎的 emerge_area、等它回報完成才讀：回報完成不代表讀得到（SPEC §7「等地形生成完再讀」）

case("生成出來的礦點跟規則對得上：東邊那一份每一格都是該有的方塊；南邊那一份的高度一模一樣；礦點上不長樹", function()
	-- 東邊軸線一帶（噴氣孔、硫磺地、褐鐵礦、銅礦、石英脈、岩洞）和它轉 90 度的南邊那一份
	local east = { { x = 40, y = 40, z = -48 }, { x = 112, y = 170, z = 48 } }
	local south = { { x = -48, y = 40, z = 40 }, { x = 48, y = 170, z = 112 } }
	local checked = {}
	T.emerge_all({ east, south }, function()
		for _, p in ipairs(island_mapgen.ore_plan()) do
			if p.at == "axis" and (p.k == 0 or p.k == 1) then
				local y = island_mapgen.ore_y(p)
				local at = { x = p.x, y = y, z = p.z }
				T.eq(core.get_node(at).name, p.node, ("(%d,%d,%d)"):format(p.x, y, p.z))
				checked[p.node] = (checked[p.node] or 0) + 1
				if p.k == 0 then
					-- 轉 90 度的那一格（南邊那一份）高度要一樣：四個方向的礦點地形相同
					local y2 = island_mapgen.ore_y({ x = -p.z, z = p.x, k = 1, in_cave = p.in_cave })
					T.eq(y2, y, ("(%d,%d) 轉 90 度後的高度"):format(p.x, p.z))
				end
				if not p.in_cave then
					local above = core.get_node(vector.offset(at, 0, 1, 0)).name
					-- 讀不到（ignore）沒有任何群組，會被當成「上面沒長東西」：先擋掉
					T.check(above ~= "ignore", ("(%d,%d) 礦上面那一格讀不到"):format(p.x, p.z))
					T.check(core.get_item_group(above, "tree") == 0 and core.get_item_group(above, "bamboo") == 0
						and core.get_item_group(above, "bush") == 0, ("(%d,%d) 礦上面長了東西：%s"):format(p.x, p.z, above))
				end
			end
		end
	end)
	for _, o in ipairs(island_nodes.ORES) do
		if o.id ~= "jade" and o.id ~= "gold_ore" then
			T.check((checked[o.node] or 0) > 0, "東、南兩份裡沒有" .. o.zh)
		end
	end
	T.eq(checked[island_nodes.FUMAROLE.node], 2, "東、南各一個噴氣孔")
end)

case("岩洞：洞口進得去、洞裡淨空兩格、硝土頭上有岩石遮著（淋不到雨）", function()
	local S = island_mapgen.ORE
	local cave = S.caves()[1]
	local floor = island_mapgen.height(cave.mouth.x, cave.mouth.z)
	T.emerge({ x = 80, y = 40, z = -16 }, { x = 112, y = 170, z = 16 }, function()
		for _, c in ipairs(cave.cells) do
			for dy = 1, S.CAVE.room do
				T.eq(core.get_node({ x = c.x, y = floor + dy, z = c.z }).name, "air", ("洞裡 (%d,%d) 上面第 %d 格"):format(c.x, c.z, dy))
			end
		end
		T.eq(core.get_node({ x = cave.mouth.x, y = floor + 1, z = cave.mouth.z }).name, "air", "洞口是空的")
		local niter = 0
		for _, p in ipairs(S.plan()) do
			if p.in_cave and p.k == 0 then
				niter = niter + 1
				T.eq(core.get_node({ x = p.x, y = floor, z = p.z }).name, "island_nodes:ore_niter_earth", "洞底的硝土")
				local roof = false
				for dy = S.CAVE.room + 1, 12 do -- 跟天氣的遮蔽同一個高度（SPEC §3.3：頭頂 12 格內有實心方塊）
					local def = core.registered_nodes[core.get_node({ x = p.x, y = floor + dy, z = p.z }).name]
					roof = roof or (def and def.walkable and (def.groups.leaves or 0) == 0)
				end
				T.check(roof, ("硝土 (%d,%d) 頭上沒有東西遮著"):format(p.x, p.z))
			end
		end
		T.eq(niter, 6, "一個岩洞六格硝土")
	end)
	-- 人站在洞口看得到洞裡的硝土，走得進去挖
	local st = T.actor({ x = cave.mouth.x, y = floor + 1, z = cave.mouth.z }, {})
	core.set_timeofday(0.5)
	T.sleep(0.6)
	local seen = seen_txt(st)
	T.check(seen:find("岩洞地上的一層硝土（", 1, true), "看到欄寫出洞裡的硝土：" .. seen)
	-- 走進洞裡到一格硝土旁邊（世界不替他走過去），再寫那一格的編號挖
	local NITER = "island_nodes:ore_niter_earth"
	T.go_node(st, NITER)
	local got = dig(st, ore_no(st, NITER), nil, secs(mine_of("niter_earth").mins) + 60)
	T.eq(got, "挖了岩洞裡的硝土，得到硝土 4", "走進洞裡挖到硝土")
	T.eq(T.count(st, "island_items:niter_earth"), 4, "硝土到手")
	T.remove(st)
end)

case("溪裡的砂金：生成在溪床上、上面是流水；空手淘得到，淘過的那一格變回普通的溪床", function()
	local cells = {}
	T.emerge({ x = 176, y = -20, z = 176 }, { x = 208, y = 80, z = 208 }, function()
		for _, p in ipairs(island_mapgen.ore_plan()) do
			if p.ore == "gold_ore" and p.k == 0 then
				local y = island_mapgen.ore_y(p)
				T.eq(core.get_node({ x = p.x, y = y, z = p.z }).name, "island_nodes:ore_gold_ore", "含金砂的溪床")
				T.eq(core.get_item_group(core.get_node({ x = p.x, y = y + 1, z = p.z }).name, "water"), 3, "上面是水")
				cells[#cells + 1] = { x = p.x, y = y, z = p.z }
			end
		end
	end)
	T.eq(#cells, 16, "一條溪十六格")
	local st = T.actor(vector.offset(cells[1], 0, 1, 0), {})
	core.set_timeofday(0.5)
	T.sleep(0.6)
	local seen = seen_txt(st)
	T.check(seen:find("一段含金砂的溪床", 1, true), "看到欄寫出含金砂的溪床：" .. seen)
	local m = mine_of("gold_ore")
	T.eq(dig(st, ore_no(st, "island_nodes:ore_gold_ore"), nil, secs(m.mins)), "挖了含金砂的溪床，得到金砂 1", "淘到金砂")
	T.eq(T.count(st, "island_items:gold_ore"), 1, "金砂到手")
	local left = #core.find_nodes_in_area(vector.offset(cells[1], -8, -4, -8), vector.offset(cells[1], 8, 4, 8),
		{ "island_nodes:ore_gold_ore" })
	T.eq(left, 15, "少了一格含金砂的溪床（沒有再生）")
	T.remove(st)
end)

case("挖礦：硫磺空手挖得動；褐鐵礦沒有鎬敲不下來，有石鎬才行；挖過的那一格沒有了；石鎬照工時磨損", function()
	local g = T.flat(-400, -200, 10)
	T.set_day(1)
	core.set_timeofday(0.5)
	local sulfur_at, iron_at = vector.offset(g, 3, -1, 0), vector.offset(g, -3, -1, 0)
	core.set_node(sulfur_at, { name = "island_nodes:ore_sulfur" })
	core.set_node(iron_at, { name = "island_nodes:ore_iron_ore" })
	local st = T.actor(g, {})
	T.sleep(0.6)
	local snap = island_actors.snapshot(st)
	local seen = table.concat(snap["看到"], "｜")
	T.check(seen:find("一片硫磺地（", 1, true), "看到欄寫出硫磺地：" .. seen)
	T.check(seen:find("一處褐鐵礦露頭（", 1, true), "看到欄寫出褐鐵礦露頭：" .. seen)
	local guide = table.concat(snap["通則"] or {}, "｜")
	T.check(guide:find("褐鐵礦露頭：", 1, true) and guide:find("硫磺地：", 1, true), "通則欄各附一句：" .. guide)

	local ms, mi = mine_of("sulfur"), mine_of("iron_ore")
	local SULFUR, IRON = "island_nodes:ore_sulfur", "island_nodes:ore_iron_ore"
	-- 礦點在三公尺外：照實回報它在哪，不走過去
	local sulfur = ore_no(st, SULFUR)
	T.check(dig(st, sulfur, nil, 20):find("伸手搆不到，沒挖$"), "R5 礦點不在手邊：" .. tostring(st.wake))
	T.eq(core.get_node(sulfur_at).name, SULFUR, "沒挖")
	T.go_node(st, SULFUR)
	T.eq(dig(st, sulfur, nil, secs(ms.mins)), "挖了硫磺地，得到硫磺 3", "空手挖硫磺")
	T.eq(T.count(st, "island_items:sulfur"), 3, "硫磺到手")
	T.eq(core.get_node(sulfur_at).name, "air", "挖過的那一格沒有了")
	-- 挖完就沒有、不會再生：新的輸入裡沒有那一格，寫原本的號＝照實回報
	T.eq(T.node(st, SULFUR), nil, "看不到硫磺地了")
	T.eq(dig(st, sulfur, nil, 20), "這一次的輸入裡沒有 " .. sulfur .. "，沒挖", "挖完就沒有，不會再生")

	T.go_node(st, IRON)
	local said = dig(st, ore_no(st, IRON), nil, 20)
	T.check(said:find("褐鐵礦露頭", 1, true) and said:find("空手敲不下來，沒挖", 1, true), "沒有鎬：" .. tostring(said))
	T.eq(core.get_node(iron_at).name, "island_nodes:ore_iron_ore", "沒有鎬，礦還在")

	st.held[#st.held + 1] = { name = "island_items:stone_pick", count = 1 }
	T.eq(dig(st, ore_no(st, IRON), T.item(st, "island_items:stone_pick"), secs(mi.mins)), "挖了褐鐵礦露頭，得到鐵礦石 4", "石鎬挖褐鐵礦")
	T.eq(T.count(st, "island_items:iron_ore"), 4, "鐵礦石到手")
	T.eq(core.get_node(iron_at).name, "air", "挖過的那一格沒有了")
	local pick = island_actors.entry_by_name(st, "island_items:stone_pick")
	T.check(pick and math.abs((pick.used or 0) - mi.mins) < 0.01, "石鎬用掉的工時＝挖一格的分鐘數：" .. tostring(pick and pick.used))
	T.remove(st)
end)

case("挖的落地函式（D70）：挖的是那一格、用的是 with 寫的那一把鎬；搆不到照實回報不走過去；空手、不是鎬的東西敲不下來就照實講，不換身上別的鎬", function()
	local g = T.flat(-400, -320, 10)
	T.set_day(1)
	core.set_timeofday(0.5)
	local near_at, far_at = vector.offset(g, 1, -1, 0), vector.offset(g, -5, -1, 0)
	core.set_node(near_at, { name = "island_nodes:ore_iron_ore" })
	core.set_node(far_at, { name = "island_nodes:ore_iron_ore" })
	local st = T.actor(g, { { name = "island_items:hoe", count = 1 }, { name = "island_items:stone_pick", count = 1 },
		{ name = "island_items:iron_pick", count = 1 } })
	local at0 = vector.new(st.obj:get_pos())
	local function entry(name)
		for _, it in ipairs(st.held) do
			if it.name == name then
				return it
			end
		end
	end
	island_actors.mine_cell(st, far_at, entry("island_items:iron_pick"))
	T.eq(st.wake, island_refs.xyz(far_at) .. " 離這裡 " .. math.floor(vector.distance(st.obj:get_pos(), far_at) + 0.5)
		.. " 公尺，伸手搆不到，沒挖", "R12 搆不到：回報那一格離多遠")
	T.eq(st.act.kind, "idle", "沒有開工")
	island_actors.mine_cell(st, near_at, nil)
	T.eq(st.wake, "褐鐵礦露頭 " .. island_refs.xyz(near_at) .. "；空手敲不下來，沒挖", "空手：照實講，不替他拿身上的鎬")
	island_actors.mine_cell(st, near_at, entry("island_items:hoe"))
	T.eq(st.wake, "褐鐵礦露頭 " .. island_refs.xyz(near_at) .. "；鋤頭敲不動它，沒挖", "寫的是鋤頭：照實講")
	T.check(vector.distance(st.obj:get_pos(), at0) < 0.5, "人沒有走開")
	local mi = mine_of("iron_ore")
	island_actors.mine_cell(st, near_at, entry("island_items:stone_pick"))
	T.wait(function() return st.act.kind == "idle" end, secs(mi.mins), "挖完")
	T.eq(st.wake, "挖了褐鐵礦露頭，得到鐵礦石 4", "寫了石鎬就用石鎬挖")
	T.check((entry("island_items:stone_pick").used or 0) > 0, "磨的是石鎬")
	T.eq(entry("island_items:iron_pick").used, nil, "鐵鎬沒動（比較好的鎬也不替他換）")
	T.eq(core.get_node(far_at).name, "island_nodes:ore_iron_ore", "遠的那一格還在")
	T.remove(st)
end)

case("挖礦：石鎬用到底就壞，這一格照樣挖到；at 寫的那一格是礦也照礦的挖法", function()
	local g = T.flat(-400, -240, 10)
	T.set_day(1)
	local W = island_items.WEAR["island_items:stone_pick"]
	local m = mine_of("copper_ore")
	local ore_at = vector.offset(g, 1, -1, 0) -- 東邊腳邊那一格
	core.set_node(ore_at, { name = "island_nodes:ore_copper_ore" })
	local st = T.actor(g, { { name = "island_items:stone_pick", count = 1, used = W.life - 1 } })
	local said = T.act(st, { action = "dig", at = T.at(ore_at), with = T.item(st, "island_items:stone_pick") }, secs(m.mins))
	T.check(said:find("挖了銅礦露頭，得到銅礦石 4", 1, true), "at 寫那一格也挖到礦：" .. tostring(said))
	T.eq(T.count(st, "island_items:stone_pick"), 0, "石鎬用壞了，少一件")
	T.check(island_actors.snapshot(st)["剛剛"]:find(W.broken, 1, true), "照實講石鎬壞了")
	T.eq(core.get_node(ore_at).name, "air", "這一格照樣挖到")
	T.remove(st)
end)

case("石頭地：有鎬敲得下石塊、那一格留下一個坑；沒有鎬敲不動；埋在土底下的石頭不算", function()
	local g = T.flat(-400, -280, 10)
	T.set_day(1)
	local st = T.actor(g, {})
	-- 平台底下是土，附近沒有露出來的石頭：地勢欄沒有石頭地那一行可寫（露出來的石頭地在地勢欄叫「石」）
	local STONE = "island_nodes:stone"
	local function ground_txt()
		return T.bare(island_actors.snapshot(st)["地勢"])
	end
	T.check(not ground_txt():find("石", 1, true), "沒有露出來的石頭：" .. ground_txt())
	local rock_at = vector.offset(g, 2, -1, 0)
	core.set_node(rock_at, { name = STONE })
	local rock = T.no(st, "石", "地勢")
	local said = dig(st, rock, nil, 20)
	T.check(said:find("石頭地", 1, true) and said:find("空手敲不下來，沒挖", 1, true), "沒有鎬：" .. tostring(said))
	T.eq(core.get_node(rock_at).name, STONE, "沒有鎬，石頭還在")
	st.held[#st.held + 1] = { name = "island_items:stone_pick", count = 1 }
	local m = core.registered_nodes[STONE]._mine
	T.eq(dig(st, rock, T.item(st, "island_items:stone_pick"), secs(m.mins)), "挖了石頭地，得到石塊 4", "敲石頭地")
	T.eq(T.count(st, "island_items:stone"), 4, "石塊到手")
	T.eq(core.get_node(rock_at).name, "air", "那一格留下一個坑")
	-- 原本的挖土不受影響：at 寫北邊那一格土（第三個數越大越南）
	T.eq(T.act(st, { action = "dig", at = T.at(vector.offset(vector.round(st.obj:get_pos()), 0, -1, -1)) }, 40), "挖起了一堆土", "挖土照舊")
	T.remove(st)
end)

case("噴氣孔：看得到、叫得出名字、挖不動；走得到它旁邊", function()
	local g = T.flat(-400, -320, 10)
	core.set_timeofday(0.5)
	local vent = vector.offset(g, 5, -1, 0)
	core.set_node(vent, { name = island_nodes.FUMAROLE.node })
	local st = T.actor(g, { { name = "island_items:stone_pick", count = 1 } })
	T.sleep(0.6)
	local seen = seen_txt(st)
	T.check(seen:find("一個噴氣孔（", 1, true) and seen:find("冒著白氣", 1, true), "看到欄寫出噴氣孔：" .. seen)
	T.go(st, "噴氣孔", "看到", 30)
	T.check(vector.distance(st.obj:get_pos(), vent) < 3, "走到噴氣孔旁邊")
	local said = dig(st, ore_no(st, island_nodes.FUMAROLE.node), T.item(st, "island_items:stone_pick"), 20)
	T.check(said:find("噴氣孔", 1, true) and said:find("沒挖$"), "挖不動：" .. tostring(said))
	T.eq(core.get_node(vent).name, island_nodes.FUMAROLE.node, "噴氣孔還在")
	T.remove(st)
end)

case("通則：每一種礦、石頭地、噴氣孔各有一條；礦石各有一條", function()
	for _, m in ipairs(island_nodes.MINABLE) do
		local full = island_guide.lookup(m.zh)
		T.check(full and full:find("【" .. m.zh .. "】", 1, true), m.zh .. " 查得到：" .. tostring(full))
		T.check(full:find("dig", 1, true), m.zh .. " 的條目講得出怎麼挖")
		T.check(island_guide.brief("ore:" .. m.key), m.zh .. " 有一句話")
	end
	for _, o in ipairs(island_nodes.ORES) do
		T.check(island_guide.brief(o.item), o.item_zh .. " 有一句話")
	end
	T.check(island_guide.lookup("噴氣孔"):find("挖不動", 1, true), "噴氣孔")
	T.check(island_guide.lookup("石鎬"):find("dig", 1, true), "石鎬的用法")
end)

-- ------------------------------------------------------------------
-- 煉爐（SPEC §4.6.1、§4.3 生火與鼓風；D70）：爐是寫了編號的那一座，料、取火的東西、風箱、鎚都是 with 寫的那幾樣。
-- 生火走 start_fire 的分派（target＝那一座爐，with＝料＋取火的東西）；開爐直接叫落地函式（CRAFT_SPECIAL），只看「給了哪一座就開哪一座」
-- ------------------------------------------------------------------
case("煉爐（D70）：生火、鼓風、開爐都是寫了編號的那一座，料和工具只用 with 寫的；寫得不對、不在手邊照實回報，不找最近的", function()
	local g = T.flat(-400, -360, 12)
	T.set_day(1)
	core.set_timeofday(0.5)
	T.fine_weather()
	-- 一爐的料最少的那一種冶煉（料湊得齊的；銅礦沒登記就是煉鐵）
	local sm
	for _, s in ipairs(island_items.SMELTS) do
		local n = 0
		for _, c in pairs(s.charge or {}) do
			n = n + c
		end
		if s.charge and (not sm or n < sm.n) then
			sm = { s = s, n = n }
		end
	end
	sm = sm.s
	local C = "island_items:charcoal"
	local ore
	for iname in pairs(sm.charge) do
		if iname ~= C then
			ore = iname
		end
	end
	local near_at, far_at = vector.offset(g, 2, 0, 0), vector.offset(g, -7, 0, 0)
	for _, p in ipairs({ near_at, far_at }) do
		core.set_node(p, { name = "island_nodes:bloomery" })
		core.get_meta(p):set_float("built_at", island_clock.now() - 30 * 86400) -- 早就乾透了
	end
	local st = T.actor(g, { { name = ore, count = sm.charge[ore] }, { name = C, count = sm.charge[C] },
		{ name = "island_items:flint_steel", count = 1 }, { name = "island_items:bellows", count = 1 } })
	T.sleep(0.6)
	-- 那一格的那一行（兩座煉爐名字一樣，用位置分）
	local function no_at(p)
		island_actors.snapshot(st)
		for no, t in pairs(st.refs_seen or {}) do
			if t.pos and vector.equals(t.pos, p) then
				return island_refs.tag(no), t
			end
		end
		error("快照裡沒有 " .. island_refs.xyz(p) .. " 那一格")
	end
	local function mine_of(...)
		local out = {}
		for i, name in ipairs({ ... }) do
			out[i] = T.no(st, island_actors.short_zh(name), "身上")
		end
		return table.concat(out, " ")
	end
	local function light(site_no, with)
		return T.act(st, { action = "start_fire", target = site_no, with = with }, 20)
	end
	local p0 = vector.new(st.obj:get_pos())
	-- 鼓風：寫得不對照實回報
	T.eq(T.act(st, { action = "bellows" }, 20), "沒寫要鼓哪一座爐，沒鼓風", "鼓風 R1")
	island_actors.snapshot(st) -- 他照的是這一份
	T.eq(T.intent(st, { action = "bellows", target = "煉爐" }, 20), "對象寫的是「煉爐」，沒有編號，沒鼓風", "鼓風 R2")
	local near_no = no_at(near_at)
	T.check(T.intent(st, { action = "bellows", target = near_no }, 20):find("^with 沒寫風箱；身上的風箱有 %[%d+%] 皮囊風箱，沒鼓風$"),
		"鼓風 R9：身上有也要寫")
	local bellows_no = mine_of("island_items:bellows")
	T.check(T.intent(st, { action = "bellows", target = bellows_no }, 20):find("可是它不是煉爐，沒鼓風$"), "鼓風 R6")
	T.check(T.intent(st, { action = "bellows", target = near_no, with = bellows_no }, 20):find("煉爐沒有燒著，沒鼓風$"),
		"還沒點火的爐鼓不了")
	-- 生火：沒寫礦、爐不在手邊、沒寫取火的東西，都照實回報、什麼都沒動
	T.check(light(near_no, mine_of(C, "island_items:flint_steel")):find("^with 沒寫要煉的礦；身上的要煉的礦有 %[%d+%] "),
		"生火 R9 沒寫礦：" .. st.wake)
	local far_no = no_at(far_at)
	T.check(light(far_no, mine_of(ore, C, "island_items:flint_steel")):find("伸手搆不到，沒生火$"), "生火 R5：遠的那一座不走過去：" .. st.wake)
	T.check(light(near_no, mine_of(ore, C)):find("^with 沒寫取火的東西；身上的取火的東西有 %[%d+%] 火石"),
		"沒寫取火的東西：不從身上拿火石：" .. st.wake)
	T.eq(T.count(st, ore), sm.charge[ore], "料都還在")
	T.eq(core.get_node(near_at).name, "island_nodes:bloomery", "近的那一座沒點")
	T.eq(core.get_node(far_at).name, "island_nodes:bloomery", "遠的那一座沒點")
	-- 寫齊了：點的是寫的那一座
	T.start(st, { action = "start_fire", target = near_no, with = mine_of(ore, C, "island_items:flint_steel") })
	T.eq(st.act.kind, "busy", "開始裝爐點火")
	T.wait(function() return st.act.kind == "idle" end, island_items.METAL.light_min / RATE_MIN + 30, "點完")
	T.eq(st.wake, "料裝進煉爐，火生起來了", "點著了")
	T.eq(core.get_node(near_at).name, "island_nodes:bloomery_lit", "寫的那一座燒起來了")
	T.eq(T.count(st, ore), 0, "料裝進去了")
	-- 開爐：燒著的開不得；遠的那一座不走過去
	local open = island_actors.CRAFT_SPECIAL.open_furnace
	local recipe
	for _, r in ipairs(island_items.RECIPES) do
		recipe = recipe or (r.special == "open_furnace" and r)
	end
	local _, near_t = no_at(near_at)
	open(st, recipe, { near_t })
	T.check(st.wake:find("^%[%d+%] .*還燒著，開不得，什麼也沒做$"), "燒著的開不得：" .. st.wake)
	local _, far_t = no_at(far_at)
	open(st, recipe, { far_t })
	T.check(st.wake:find("伸手搆不到，什麼也沒做$"), "開爐 R5：" .. st.wake)
	-- 鼓風：寫齊了就鼓那一座，用的是寫的那一個風箱
	T.start(st, { action = "bellows", target = near_no, with = bellows_no })
	T.eq(st.act.kind, "work", "鼓起風來了")
	T.eq(st.act.hand, "island_items:bellows", "手上拿的是風箱")
	st.act = { kind = "idle" }
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.5, "從頭到尾沒有走動")
	for _, p in ipairs({ near_at, far_at }) do
		core.remove_node(p)
	end
	T.remove(st)
end)
