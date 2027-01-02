-- 工具磨損（SPEC §4.6）：每一種耗損路徑、用壞、壞了留下什麼、換柄、同種兩件各自磨損、磨損跟著東西走、十分制。

local case, T = island_selftest.case, island_selftest.T

local W = island_items.WEAR
local RATE_MIN = island_clock.RATE / 60 -- 動作計時的一秒＝幾模擬分鐘

-- 身上某一種東西每一筆的 used（沒用過的那一疊記 0），由小到大
local function useds(st, name)
	local out = {}
	for _, it in ipairs(st.held) do
		if it.name == name then
			out[#out + 1] = it.used or 0
		end
	end
	table.sort(out)
	return out
end

local function near(got, want, tol, what)
	T.check(math.abs(got - want) <= tol, ("%s（得到 %s，應為 %s±%s）"):format(what, tostring(got), tostring(want), tostring(tol)))
end

local function just(st)
	return island_actors.snapshot(st)["剛剛"]
end

local function held_txt(st)
	return table.concat(island_actors.snapshot(st)["身上"], "｜")
end

-- 回報句裡的編號換成 [n]（號每次跑都不一樣；句子其餘照原樣比）
local function nos(text)
	return (tostring(text):gsub("%[%d+%]", "[n]"))
end

-- 在 base 立一棵 h 格高的樹（只有幹），回傳 st 的快照裡那棵樹的編號（chop_tree 的 target）
local function tree(st, base, h)
	for i = 0, h - 1 do
		core.set_node(vector.offset(base, 0, i, 0), { name = "island_nodes:trunk_camphor" })
	end
	island_actors.snapshot(st)
	for no, t in pairs(st.refs_seen or {}) do
		if t.kind == "tree" and vector.distance(t.pos, base) < 1.5 then
			return island_refs.tag(no)
		end
	end
	error("快照裡沒有那棵樹", 2)
end

-- 砍樹：target 寫那棵樹、with 寫那一把斧頭（D70：世界不替他從身上挑一把）
local function chop(st, ref, axe_no, timeout)
	island_actors.snapshot(st) -- 他照的是這一份
	return T.intent(st, { action = "chop_tree", target = ref, with = axe_no }, timeout or 60)
end

-- 快照裡 kind 那一類、物品是 name 的那一行的編號（地上那一堆、貨箱裡那一行）；要剛好一行
local function only(st, kind, name)
	island_actors.snapshot(st)
	local hits = {}
	for no, t in pairs(st.refs_seen or {}) do
		if t.kind == kind and t.name == name then
			hits[#hits + 1] = no
		end
	end
	if #hits ~= 1 then
		error(("%s的快照裡 %s 的 %s 有 %d 行（要剛好一行）"):format(st.name, kind, name, #hits), 2)
	end
	return island_refs.tag(hits[1])
end

-- 快照裡 kind 那一類離 pos 最近的那一樣的編號（水：那一格在快照裡是「流水」一類的一行，座標不一定剛好是那一格）
local function nearest(st, kind, pos)
	island_actors.snapshot(st)
	local best, bd
	for no, t in pairs(st.refs_seen or {}) do
		if t.kind == kind and t.pos then
			local d = vector.distance(t.pos, pos)
			if not bd or d < bd then
				best, bd = no, d
			end
		end
	end
	return best and island_refs.tag(best) or error(("%s的快照裡沒有 %s"):format(st.name, kind), 2)
end

-- 身上 name 那一種裡用得最舊的那一行的編號（有好幾行時他寫的是哪一把）
local function oldest(st, name)
	island_actors.snapshot(st)
	local best, best_used
	for no, t in pairs(st.refs_seen or {}) do
		local e = t.kind == "held" and t.owner == st.id and t.name == name and island_refs.entry(st, t)
		if e and (not best_used or (e.used or 0) > best_used) then
			best, best_used = no, e.used or 0
		end
	end
	return best and island_refs.tag(best) or error(st.name .. "身上沒有 " .. name, 2)
end

case("砍樹磨斧頭：照揮了多久磨損；同種的幾把各磨各的；砍到一半用壞了樹沒倒", function()
	local p = T.flat(300, 40)
	local axe = "island_items:axe"
	local worn = W[axe].life * 0.51 -- 鐵頭五成、柄剛換過不久（柄的壽命是鐵頭的四分之一）
	-- 一把用過的、兩把沒用過的：用的是舊的那一把，新的兩把原封不動
	local st = T.actor(p, { { name = axe, count = 2 }, { name = axe, count = 1, used = worn } })
	T.sleep(1)
	T.check(held_txt(st):find("斧頭×2", 1, true) and held_txt(st):find("斧頭（用舊了 5/10）", 1, true),
		"身上看得出哪一把用舊了：" .. held_txt(st))
	local h = 3
	-- 樹立在伸手搆得到的地方（2 m）：這一組量的是磨損，不是走路
	local ref = tree(st, vector.offset(p, 2, 0, 0), h)
	T.eq(chop(st, ref, oldest(st, axe)), "樹倒了，東西散落在地上", "砍倒")
	local u = useds(st, axe)
	T.eq(#u, 2, "還是兩筆：一疊新的、一把舊的")
	T.eq(u[1], 0, "新的沒動")
	T.eq(T.count(st, axe), 3, "三把都在")
	-- 一格幹高揮 12 秒（計時秒）；最後一步可能多揮一點
	near(u[2] - worn, h * 12 * RATE_MIN, 1.5, "舊的那把多磨了砍這棵樹的工時（分鐘）")
	T.remove(st)

	-- 快壞的石斧：砍到一半碎了，樹還在、石斧沒了、回報照實講
	local q = T.flat(300, 80)
	local sa = "island_items:stone_axe"
	local st2 = T.actor(q, { { name = sa, count = 1, used = W[sa].life - 10 } })
	T.sleep(1)
	T.check(held_txt(st2):find("石斧（快壞了 9/10）", 1, true), "看得出快壞了：" .. held_txt(st2))
	local base = vector.offset(q, 2, 0, 0)
	ref = tree(st2, base, 3)
	local sa_no = T.item(st2, sa)
	T.eq(chop(st2, ref, sa_no), "砍到一半停下了，樹還沒倒", "砍到一半")
	T.check(just(st2):find(W[sa].broken, 1, true), "剛剛講了石斧壞了：" .. just(st2))
	T.eq(T.count(st2, sa), 0, "石斧沒了")
	T.eq(T.count(st2, "island_items:handle"), 1, "石頭碎了，木柄還在")
	T.check(just(st2):find("剩下木柄", 1, true), "剛剛講了剩下木柄：" .. just(st2))
	T.eq(core.get_node(base).name, "island_nodes:trunk_camphor", "樹還站著")
	-- 石斧碎了，這一次的輸入裡就沒有它那一行：再寫原本那個號＝照實回報，樹還站著
	T.eq(chop(st2, ref, sa_no), "這一次的輸入裡沒有 " .. sa_no .. "，沒砍", "沒斧頭了")
	T.eq(core.get_node(base).name, "island_nodes:trunk_camphor", "樹還站著（碎了之後）")
	T.remove(st2)
end)

case("加工磨工具：刀、斧、木臼照工時磨損；夯具做到最後才壞，牆還是築起來了", function()
	local p = T.flat(300, 120)
	local function recipe_min(id)
		for _, r in ipairs(island_items.RECIPES) do
			if r.id == id then
				return r.mins
			end
		end
	end
	local st = T.actor(p, {
		{ name = "island_items:knife", count = 1 }, { name = "island_items:bamboo_pole", count = 1 },
	})
	T.sleep(1)
	T.eq(T.craft(st, "sharp_bamboo"), "做好了：削尖的竹竿", "削竹竿")
	near(useds(st, "island_items:knife")[1], recipe_min("sharp_bamboo"), 1e-6, "刀磨了削一根竹竿的工時")
	T.remove(st)

	st = T.actor(p, {
		{ name = "island_items:axe", count = 1 }, { name = "island_items:log", count = 1 },
	})
	T.sleep(1)
	T.eq(T.craft(st, "mortar"), "做好了：木臼", "做木臼")
	near(useds(st, "island_items:axe")[1], recipe_min("mortar"), 1e-6, "斧頭磨了做木臼的工時")
	T.eq(useds(st, "island_items:mortar")[1], 0, "做出來的木臼是新的")
	island_actors.take_from_held(st, "island_items:axe", 1) -- 騰出負重
	island_actors.add_to_held(st, "island_items:paddy", 5)
	T.eq(T.craft(st, "hull_rice"), "做好了：舂米", "舂米")
	near(useds(st, "island_items:mortar")[1], recipe_min("hull_rice"), 1e-6, "木臼磨了舂一次米的工時")
	T.remove(st)

	-- 只剩一分鐘的夯具：這面牆築完才壞，牆在、夯具沒了
	local ram = "island_items:rammer"
	st = T.actor(p, { { name = ram, count = 1, used = W[ram].life - 1 } })
	T.sleep(1)
	core.add_item(vector.offset(p, 1, 0.3, 0), "island_items:dirt_pile 3")
	local north = vector.offset(vector.round(p), 0, 0, -1) -- 第三個數越大越南
	T.eq(nos(T.craft(st, "rammed_earth_wall", { at = north, ground = true, timeout = 90 })),
		"做好了：夯土牆，立在 " .. T.at(north) .. "，是 [n]", "築夯土牆")
	T.eq(core.get_node(north).name, "island_nodes:rammed_earth_wall", "牆立起來了")
	T.eq(T.count(st, ram), 0, "夯具沒了")
	T.check(just(st):find("做好了：夯土牆", 1, true) and just(st):find(W[ram].broken, 1, true),
		"剛剛講了牆做好、夯具壞了：" .. just(st))
	local east = vector.offset(vector.round(p), 1, 0, 0)
	-- 夯具壞了、土也用完了：再築一面照實回報缺的東西，什麼也沒做
	T.eq(T.craft(st, "rammed_earth_wall", { at = east, ground = true }), "with 沒寫夯具，什麼也沒做", "夯具沒了照實回報")
	T.eq(core.get_node(east).name, "air", "東邊那一格沒有牆")
	T.remove(st)
end)

case("整地磨鋤頭：每整一格磨一格的工時；用壞了就停在那裡，整好的留著", function()
	local p = T.flat(300, 160)
	local hoe = "island_items:hoe"
	local per_cell = island_farm.TILL_MIN_PER_M2
	local st = T.actor(p, { { name = hoe, count = 1 } })
	T.sleep(1)
	local w = T.act(st, { action = "till", at = T.at(p), with = T.item(st, hoe) }, 120)
	local fields = #core.find_nodes_in_area(vector.offset(p, -5, -3, -5), vector.offset(p, 5, 3, 5), { "group:field" })
	T.eq(w, "用鋤頭把" .. T.at(p) .. " 一帶的地翻鬆、整成田了（" .. fields .. " 格）", "整地")
	near(useds(st, hoe)[1], fields * per_cell, 1e-6, "鋤頭磨了 " .. fields .. " 格的工時")
	T.remove(st)

	-- 只夠整三格的鋤頭
	local q = T.flat(300, 200)
	st = T.actor(q, { { name = hoe, count = 1, used = W[hoe].life - per_cell * 2.5 } })
	T.sleep(1)
	T.eq(T.act(st, { action = "till", at = T.at(q), with = T.item(st, hoe) }, 120),
		"把" .. T.at(q) .. " 一帶的地翻鬆了一部分（3 格），沒有整完", "整到一半")
	T.eq(#core.find_nodes_in_area(vector.offset(q, -5, -3, -5), vector.offset(q, 5, 3, 5), { "group:field" }), 3, "整好的三格留著")
	T.eq(T.count(st, hoe), 0, "鋤頭沒了")
	T.check(just(st):find(W[hoe].broken, 1, true), "剛剛講了鋤頭壞了：" .. just(st))
	T.remove(st)
end)

case("生火磨火石、煮飯磨鐵鍋、裝水磨水囊：用一次算一次；水囊滿的空的是同一件", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	local p = T.flat(300, 240)
	local flint, pot = "island_items:flint_steel", "island_items:iron_pot"
	local empty, full = "island_items:waterskin_empty", "island_items:waterskin_full"
	local BR = "island_items:branches"
	local fire_at = vector.offset(vector.round(p), 1, 0, 0) -- 生在身邊那一格
	local function light(st_)
		return T.act(st_, { action = "start_fire", with = T.items(st_, flint, BR), at = T.at(fire_at) })
	end
	local st = T.actor(p, {
		{ name = flint, count = 1 }, { name = BR, count = 1 },
		{ name = pot .. "_water_1", count = 1 }, { name = "island_items:rice", count = 1 }, -- 煮飯要鍋裡有水
	})
	T.sleep(1)
	T.eq(nos(light(st)), "火生起來了，在 " .. T.at(fire_at) .. "，是 [n]", "生火")
	T.eq(useds(st, flint)[1], 1, "火石用了一次")
	T.eq(T.act(st, { action = "cook_rice", target = T.cell(st, fire_at), with = T.items(st, pot .. "_water_1", "island_items:rice") }),
		"飯煮好了，鍋裡的水煮乾了", "煮飯")
	T.eq(useds(st, pot)[1], 1, "鐵鍋用了一次")
	core.remove_node(fire_at)
	T.remove(st)

	-- 最後一次：火生起來了，火石也沒了
	-- 枝柴三份：生火、添柴各用一份，留一份看「沒有取火的東西」是不是照實回報
	st = T.actor(p, { { name = flint, count = 1, used = W[flint].life - 1 }, { name = BR, count = 3 } })
	T.sleep(1)
	T.eq(nos(light(st)), "火生起來了，在 " .. T.at(fire_at) .. "，是 [n]", "最後一次還是生起來了")
	T.check(just(st):find(W[flint].broken, 1, true), "剛剛講了火石沒了：" .. just(st))
	-- 火石沒了，燒著的火照樣添得了柴（SPEC §3.5.1 添柴）
	T.eq(T.act(st, { action = "add_fuel", target = T.cell(st, fire_at), with = T.item(st, BR) }),
		"把枝柴添進了火裡，燒得正旺", "火石沒了，燒著的火照樣添得了柴")
	-- 把火拿掉：身上沒有取火的東西了（剩下的火鐮沒有石英配，敲不出火）
	core.remove_node(fire_at)
	T.check(T.act(st, { action = "start_fire", with = T.item(st, BR), at = T.at(fire_at) }):find("^with 沒寫取火的東西"),
		"沒火石了：" .. tostring(st.wake))
	T.eq(core.find_node_near(p, 3, { "group:fire" }), nil, "沒有生起火")
	T.remove(st)

	-- 水囊：裝一次算一次，喝空了還是那一件；另一個沒用過的不受影響
	local q = T.flat(300, 280)
	local wpos = vector.offset(vector.round(q), 1, -1, 0)
	core.set_node(wpos, { name = "island_nodes:water_source" })
	st = T.actor(q, { { name = empty, count = 2 } })
	T.sleep(1)
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, empty), with = nearest(st, "water", wpos) }), "水囊裝滿了", "裝水")
	T.eq(useds(st, full)[1], 1, "裝滿的那一個用了一次")
	T.eq(useds(st, empty)[1], 0, "另一個沒動")
	T.eq(T.count(st, empty), 1, "空的剩一個")
	core.set_node(wpos, { name = "island_nodes:dirt" })
	T.eq(T.act(st, { action = "drink", target = T.item(st, full) }), "喝光了水囊裡的水，口不渴了；水囊空了", "喝水囊")
	local u = useds(st, empty)
	T.check(#u == 2 and u[1] == 0 and u[2] == 1, "喝空了，那一次還記在它身上")
	T.remove(st)

	core.set_node(wpos, { name = "island_nodes:water_source" })
	st = T.actor(q, { { name = empty, count = 1, used = W[empty].life - 1 } })
	T.sleep(1)
	T.check(held_txt(st):find("水囊（空）（快壞了 9/10）", 1, true), "看得出快壞了：" .. held_txt(st))
	T.act(st, { action = "fill_waterskin", target = T.item(st, empty), with = nearest(st, "water", wpos) })
	T.check(just(st):find(W[empty].broken, 1, true), "裝到裂了：" .. just(st))
	T.eq(T.count(st, empty) + T.count(st, full), 0, "水囊沒了")
	core.set_node(wpos, { name = "island_nodes:dirt" })
	T.remove(st)
end)

case("捕魚磨漁網和尖竹竿：每出手一次磨一次的工時；用壞了這一輪就停", function()
	T.ground(515, 0)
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
	local stand = { x = sp.x, y = 0.5, z = sp.z }
	school._home = vector.new(sp)
	local seafish = island_animals.SPECIES.seafish
	local flee_dist = seafish.flee_dist
	seafish.flee_dist = 0 -- 測試跑五倍速，魚一躲就出了搆得到的範圍；這裡量的是工具

	-- 那一群魚在這個人快照裡的編號（fish 的 target）
	local function school_no(st_)
		island_actors.snapshot(st_)
		for no, t in pairs(st_.refs_seen or {}) do
			if t.kind == "animal" and island_refs.animal(t) == school then
				return island_refs.tag(no)
			end
		end
		error("快照裡沒有那一群魚", 2)
	end
	local net = "island_items:fishing_net"
	local st = T.actor(stand, { { name = net, count = 1 } })
	T.sleep(1)
	local w = T.act(st, { action = "fish", target = school_no(st), with = T.item(st, net) }, 120)
	local used = useds(st, net)[1]
	-- 一輪 6 次出手、每次 5 分鐘；魚游開的那幾次沒下網
	T.check(used > 0 and used <= 30 and used % 5 == 0, "漁網磨了出手幾次的工時（" .. used .. " 分鐘；" .. tostring(w) .. "）")
	T.remove(st)

	-- 一支快壞的、一支新的尖竹竿：他寫舊的那一支，第一次出手就裂了，這一輪到此為止，世界不替他換新的那一支
	local spear = "island_items:sharp_bamboo"
	st = T.actor(stand, { { name = spear, count = 1 }, { name = spear, count = 1, used = W[spear].life - 5 } })
	T.sleep(1)
	T.act(st, { action = "fish", target = school_no(st), with = oldest(st, spear) }, 120)
	seafish.flee_dist = flee_dist
	T.eq(T.count(st, spear), 1, "剩一支")
	T.eq(useds(st, spear)[1], 0, "剩下的是新的那一支")
	T.check(just(st):find(W[spear].broken, 1, true), "剛剛講了尖竹竿壞了：" .. just(st))
	T.remove(st)
end)

case("打獵磨兵器：每揮中一下磨一次；寫的那一把碎了就停手，世界不替他換另一把；再寫另一把的編號接著打", function()
	local p = T.flat(260, 40)
	local sword = "island_items:stone_sword"
	local st = T.actor(p, { { name = sword, count = 1 }, { name = sword, count = 1, used = W[sword].life - 2 } })
	T.sleep(1)
	local cow = T.animal("buffalo", vector.offset(p, 2, 0.5, 0))
	T.check(cow, "水牛放得上去")
	-- 身上兩把石劍各一行：他寫用得最舊的那一把（碎了之後只剩另一把）
	local function sword_row()
		return oldest(st, sword)
	end
	-- 幾下倒、幾下死由受傷模型算（打中哪裡是固定種子的亂數），從回報裡讀。
	-- 「打到倒下」打到牠倒了就停：倒了可能還沒死（SPEC §4.3 攻擊：「牠倒在地上不動了」），要不要再打是他的事，
	-- 所以這裡一輪一輪接著打到死，每一輪的下數加起來
	local hits, how, noted, broke_stop = 0, nil, "", false
	for _ = 1, 20 do
		local said = T.act(st, { action = "attack", target = { "水牛", col = "看到" }, with = sword_row(), times = "打到倒下" }, 90)
		local n
		for _, tail in ipairs({ "牠倒在地上不動了", "牠倒下了，屍體留在原地", "牠還站著；手上沒有石劍了，停手了",
			"牠搖搖晃晃；手上沒有石劍了，停手了" }) do
			local m = said:match("^用石劍打了水牛 (%d+) 下，打中.+，" .. tail .. "$")
			if m then
				n, how = m, tail
			end
		end
		T.check(n, "每一輪都講打了幾下、牠倒了還是死了、劍碎了停手：" .. tostring(said))
		hits = hits + tonumber(n)
		noted = noted .. just(st)
		broke_stop = broke_stop or how:find("手上沒有石劍了", 1, true) ~= nil
		if how == "牠倒下了，屍體留在原地" then
			break
		end
		T.check(cow.object:get_pos(), "倒著的牛還在原地，沒有變成屍體")
	end
	T.eq(how, "牠倒下了，屍體留在原地", "打死")
	T.check(hits > 2, "不只兩下（" .. hits .. "）")
	T.eq(T.count(st, sword), 1, "舊的那把碎了，剩一把")
	T.eq(useds(st, sword)[1], hits - 2, "另一把揮了剩下的幾下（寫了它才用它）")
	T.check(noted:find(W[sword].broken, 1, true), "剛剛講了石劍碎了：" .. noted)
	T.check(broke_stop or hits == 2, "寫的那一把碎了就停手，沒有自己換另一把")
	T.remove(st)
end)

case("磨損跟著那一件走：放下、撿起、進出貨箱、死後掉落、存檔讀檔；負重照件數算", function()
	local p = T.flat(260, 80)
	local axe = "island_items:axe"
	local worn = W[axe].life * 0.76 -- 鐵頭七成多、柄剛換過（柄的新舊見下一個案例）
	local st = T.actor(p, { { name = axe, count = 1, used = worn } })
	T.sleep(1)
	T.check(held_txt(st):find("斧頭（很舊了 7/10）", 1, true), "身上：" .. held_txt(st))

	-- 放到地上：看得出是舊的；撿回來還是那一把
	local OLD = "斧頭（很舊了 7/10）"
	T.eq((nos(T.act(st, { action = "put_down", target = { OLD, col = "身上" }, count = "1" })):gsub(" %(%-?%d+, %-?%d+, %-?%d+%)", "")),
		"放下了 [n] " .. OLD .. " 1 個，在，是 [n]", "放下")
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("地上有" .. OLD, 1, true), "地上的看得出舊：" .. seen)
	T.eq(nos(T.act(st, { action = "pick_up", target = only(st, "drop", axe), count = "1" })), "撿起了 [n] " .. OLD .. " 1 個", "撿回來")
	T.eq(useds(st, axe)[1], worn, "還是那一把")

	-- 放進有兩把新斧頭的貨箱：舊的另外一筆；新的、舊的各是貨箱裡的一行，拿哪一把寫哪一行
	local cpos = vector.offset(vector.round(p), 2, 0, 0) -- 伸手搆得到的地方
	island_crate.place(cpos, { { name = axe, count = 2 } })
	T.eq(nos(T.act(st, { action = "put_down", target = { OLD, col = "身上" }, count = "1", to = { "貨箱", col = "看到" } })),
		"把 [n] " .. OLD .. "放進了 [n] 貨箱", "放進貨箱")
	local inside = T.bare(island_actors.snapshot(st)["看到"])
	T.check(inside:find("裡面有：斧頭×2、" .. OLD .. "×1）", 1, true), "貨箱裡新的舊的分開列：" .. inside)
	T.eq(nos(T.act(st, { action = "pick_up", target = { "斧頭", col = "貨箱裡" }, count = "1" })), "從貨箱拿了 [n] 斧頭 1 個", "拿一把")
	T.eq(useds(st, axe)[1], 0, "拿到的是新的")
	-- 剩下的新的一把、舊的一把各拿各的
	T.eq(nos(T.act(st, { action = "pick_up", target = { "斧頭", col = "貨箱裡" }, count = "全部" })), "從貨箱拿了 [n] 斧頭 1 個", "拿剩下的新的")
	T.eq(nos(T.act(st, { action = "pick_up", target = { OLD, col = "貨箱裡" }, count = "1" })), "從貨箱拿了 [n] " .. OLD .. " 1 個", "拿舊的")
	local u = useds(st, axe)
	T.check(#u == 2 and u[1] == 0 and u[2] == worn, "兩把新的疊一筆、舊的一筆")
	T.eq(T.count(st, axe), 3, "共三把")
	near(island_actors.carried_kg(st), 3 * island_items.kg(axe), 1e-6, "負重照三把算")
	T.eq(#island_crate.contents(cpos), 0, "貨箱空了")
	core.remove_node(cpos)

	-- 存檔讀檔
	local rec = core.deserialize(core.serialize(island_actors.record(st)))
	island_actors.despawn(st)
	local back = island_actors.restore(rec)
	T.check(back, "放回去")
	u = useds(back, axe)
	T.check(#u == 2 and u[1] == 0 and u[2] == worn and T.count(back, axe) == 3, "讀檔後新舊照舊")

	-- 死後掉在地上的也還是那一把
	local at = back.obj:get_pos()
	island_actors.die(back, "測試")
	local found = {}
	for _, o in ipairs(core.get_objects_inside_radius(at, 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local name, count, used = island_items.parse_stack(le.itemstring)
			if name == axe then
				found[#found + 1] = { count, used or 0 }
			end
		end
	end
	table.sort(found, function(a, b) return a[2] < b[2] end)
	T.check(#found == 2 and found[1][1] == 2 and found[1][2] == 0 and found[2][1] == 1 and found[2][2] == worn,
		"地上一疊兩把新的、一把舊的")
	for _, o in ipairs(core.get_objects_inside_radius(at, 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			o:remove()
		end
	end
end)

case("柄斷了剩下鐵頭：砍到一半柄斷、樹沒倒；鐵頭帶著磨損、斷柄能當柴；換上木柄接著用，鐵頭的新舊不歸零", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	local p = T.flat(260, 120)
	local axe, head = "island_items:axe", "island_items:axe_head"
	local H = W[axe].handle.life
	-- 這把斧頭的鐵頭已經用了兩支柄又多，現在這支柄只剩 10 分鐘。
	-- 不用「一支柄又多」（斷在 2 支柄＝鐵頭五成）：那正好在十分制 4、5 的分界上，
	-- 柄斷時鐵頭可能差 handle_break_slack 以內沒到整數倍，後面的「5/10」就看最後一步落在哪
	local used0 = 3 * H - 10
	local st = T.actor(p, { { name = axe, count = 1, used = used0 }, { name = "island_items:knife", count = 1 } })
	T.sleep(1)
	T.check(held_txt(st):find("斧頭（柄快壞了 9/10）", 1, true), "看得出是柄快壞了：" .. held_txt(st))
	local base = vector.offset(p, 2, 0, 0) -- 伸手搆得到的地方
	local ref = tree(st, base, 3)
	T.eq(chop(st, ref, T.item(st, axe)), "砍到一半停下了，樹還沒倒", "柄斷了就停")
	T.check(just(st):find(W[axe].handle.broken .. "，剩下斧頭的鐵頭、斷掉的木柄", 1, true), "剛剛照實講：" .. just(st))
	T.eq(T.count(st, axe), 0, "手上沒有斧頭了")
	T.eq(T.count(st, head), 1, "剩下鐵頭")
	T.eq(T.count(st, island_items.BROKEN_HANDLE), 1, "剩下斷柄")
	local hu = useds(st, head)[1]
	-- 下限：柄差一點點用滿就算斷（island_items.HANDLE_BREAK_EPS），鐵頭可能停在整數倍底下一點點
	T.check(hu >= 3 * H - island_items.handle_break_slack(axe) and hu < 3 * H + 20, "鐵頭記著用掉多少（" .. hu .. "）")
	T.check(held_txt(st):find("斧頭的鐵頭（沒有柄）（", 1, true), "鐵頭看得出新舊：" .. held_txt(st))
	T.check(chop(st, ref, T.item(st, head)):find("不是這個動作用得上的東西，沒砍$"), "光有鐵頭砍不了樹：" .. tostring(st.wake))
	T.eq(core.get_node(base).name, "island_nodes:trunk_camphor", "樹還站著")

	-- 沒有木柄換不了
	T.eq(T.craft(st, "rehaft_axe"), "with 沒寫木柄，什麼也沒做", "缺木柄")
	-- 有木柄、有刀：換上，鐵頭的磨損跟著；刀磨了換柄的工時
	island_actors.add_to_held(st, "island_items:handle", 1)
	T.eq(T.craft(st, "rehaft_axe", { timeout = 90 }), "做好了：斧頭換柄", "換柄")
	T.eq(T.count(st, head), 0, "鐵頭裝回去了")
	T.eq(T.count(st, "island_items:handle"), 0, "木柄用掉了")
	T.eq(useds(st, axe)[1], hu, "換了柄的斧頭接著記鐵頭用掉多少")
	local kr
	for _, r in ipairs(island_items.RECIPES) do
		kr = kr or (r.keep_wear == head and r)
	end
	near(useds(st, "island_items:knife")[1], kr.mins, 1e-6, "刀磨了換柄的工時")
	T.check(held_txt(st):find("斧頭（很舊了 7/10）", 1, true), "新柄：講的是鐵頭的新舊：" .. held_txt(st))
	-- 換好了接著砍
	T.eq(chop(st, ref, T.item(st, axe)), "樹倒了，東西散落在地上", "換了柄砍得動")

	-- 斷柄能當柴生火（with 寫它）；生在身後那一格（樹倒在東邊）
	island_actors.add_to_held(st, "island_items:flint_steel", 1)
	local lit = vector.offset(vector.round(st.obj:get_pos()), -1, 0, 0)
	T.eq(nos(T.act(st, { action = "start_fire", with = T.items(st, "island_items:flint_steel", island_items.BROKEN_HANDLE), at = T.at(lit) })),
		"火生起來了，在 " .. T.at(lit) .. "，是 [n]", "斷柄生火")
	T.eq(T.count(st, island_items.BROKEN_HANDLE), 0, "斷柄燒掉了")
	T.check(core.get_item_group(core.get_node(lit).name, "fire") > 0, "那一格燒著火")
	core.remove_node(lit)
	T.remove(st)
end)

case("整件用到底留下的東西：鐵頭磨壞剩廢鐵和木柄、火石剩火鐮、鐵鍋剩裂鍋；漁網什麼都不剩", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	local p = T.flat(260, 160)
	local hoe = "island_items:hoe"
	local per_cell = island_farm.TILL_MIN_PER_M2
	local st = T.actor(p, { { name = hoe, count = 1, used = W[hoe].life - per_cell * 0.5 } })
	T.sleep(1)
	T.check(T.act(st, { action = "till", at = T.at(p), with = T.item(st, hoe) }, 120)
		:find("^把" .. T.at(p):gsub("%p", "%%%0") .. " 一帶的地翻鬆了一部分（%d+ 格），沒有整完$"), "整到鋤頭壞：" .. tostring(st.wake))
	T.eq(T.count(st, hoe), 0, "鋤頭沒了")
	T.eq(T.count(st, "island_items:scrap_iron"), W[hoe].left[1][2], "剩下廢鐵")
	T.eq(T.count(st, "island_items:handle"), 1, "剩下木柄")
	T.eq(T.count(st, "island_items:hoe_head"), 0, "不是柄斷，沒有鐵頭")
	T.check(just(st):find(W[hoe].broken .. "，剩下廢鐵×", 1, true), "剛剛照實講：" .. just(st))
	T.remove(st)

	local flint, pot = "island_items:flint_steel", "island_items:iron_pot"
	st = T.actor(p, {
		{ name = flint, count = 1, used = W[flint].life - 1 }, { name = "island_items:branches", count = 1 },
		-- 煮飯鍋裡要有水（一斤米 1 公升，SPEC §4.3 煮飯）：帶的是裝著 1 公升水的鍋，磨損記在同一口鍋上
		{ name = pot .. "_water_1", count = 1, used = W[pot].life - 1 }, { name = "island_items:rice", count = 1 },
	})
	T.sleep(1)
	local fire_at = vector.offset(vector.round(p), 1, 0, 0)
	T.eq(nos(T.act(st, { action = "start_fire", with = T.items(st, flint, "island_items:branches"), at = T.at(fire_at) })),
		"火生起來了，在 " .. T.at(fire_at) .. "，是 [n]", "最後一次生火")
	T.eq(T.count(st, "island_items:fire_steel"), 1, "火鐮還在")
	-- 燒著的火可以拿來引火（with 寫它）；這裡柴用完了（光有火鐮、沒有火可引的情形在上面「火石」那一段測）
	local second = vector.offset(vector.round(p), -1, 0, 0)
	T.eq(T.act(st, { action = "start_fire", with = T.cell(st, fire_at), at = T.at(second) }), "with 沒寫柴，沒生火", "柴用完了")
	T.eq(T.act(st, { action = "cook_rice", target = T.cell(st, fire_at), with = T.items(st, pot .. "_water_1", "island_items:rice") }, 240),
		"飯煮好了，鍋裡的水煮乾了", "最後一鍋")
	T.eq(T.count(st, pot), 0, "鐵鍋沒了")
	T.eq(T.count(st, "island_items:iron_pot_cracked"), 1, "剩下裂了的鐵鍋")
	core.remove_node(fire_at)
	T.remove(st)
end)

case("十分制：身上、地上都是「詞 n/10」；跟身體感覺同一個寫法", function()
	local p = T.flat(260, 200)
	local net = "island_items:fishing_net"
	local st = T.actor(p, { { name = net, count = 1, used = W[net].life * 0.45 } })
	T.sleep(1)
	T.check(held_txt(st):find("漁網（用舊了 4/10）", 1, true), "身上：" .. held_txt(st))
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("（0/10）", 1, true), "身體也是 n/10")
	T.check(T.act(st, { action = "put_down", target = T.item(st, net), count = "1" }):find("^放下了 %[%d+%] 漁網"), "放下：" .. tostring(st.wake))
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("地上有漁網（用舊了 4/10）", 1, true), "地上：" .. seen)
	T.remove(st)
	for _, o in ipairs(core.get_objects_inside_radius(p, 3)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			o:remove()
		end
	end
end)

case("柄還沒斷也能先換：裝最新的木柄、鐵頭的新舊照舊；拆下的舊柄帶著幾成，放下撿起、進出貨箱、存檔讀檔都跟著", function()
	local p = T.flat(260, 240)
	local axe, handle = "island_items:axe", island_items.HANDLE
	local H = W[axe].handle.life
	local head_used = W[axe].life * 0.55
	-- 一把鐵頭用了五成多、柄用了六成的斧頭；身上一支新木柄、一支四成舊的木柄、一把刀
	local st = T.actor(p, {
		{ name = axe, count = 1, used = head_used, hw = 0.6 }, { name = "island_items:knife", count = 1 },
		{ name = handle, count = 1 }, { name = handle, count = 1, hw = 0.4 },
	})
	T.sleep(1)
	T.check(held_txt(st):find("斧頭（柄很舊了 6/10）", 1, true) and held_txt(st):find("木柄（用舊了 4/10）", 1, true),
		"身上看得出柄和舊木柄的新舊：" .. held_txt(st))
	-- with 寫要換柄的那一把斧頭、新的那一支木柄、削柄的刀（兩支木柄裝哪一支由他寫，世界不挑）
	T.eq(T.act(st, { action = "craft", target = T.method("rehaft_axe_swap"),
		with = { { "斧頭（柄很舊了 6/10）", col = "身上" }, { "木柄", col = "身上" }, { "刀", col = "身上" } } }, 90),
		"做好了：斧頭換柄，拆下來的舊木柄留在身上", "柄沒斷也換")
	local a = island_actors.entry_by_name(st, axe)
	T.eq(a.used, head_used, "鐵頭的新舊不變")
	T.eq(a.hw, 0, "裝上的是新的那一支")
	T.check(held_txt(st):find("斧頭（用舊了 5/10）", 1, true), "換了新柄看的是鐵頭：" .. held_txt(st))
	local hws = {}
	for _, it in ipairs(st.held) do
		if it.name == handle then
			hws[#hws + 1] = it.hw or 0
		end
	end
	table.sort(hws)
	T.check(#hws == 2 and math.abs(hws[1] - 0.4) < 1e-9 and math.abs(hws[2] - 0.6) < 1e-9, "剩兩支舊柄：原本的四成、拆下來的六成")
	T.eq(T.count(st, "island_items:knife"), 1, "刀還在（削柄的是刀，不是要換柄的斧頭）")
	near(useds(st, "island_items:knife")[1], 30, 1e-6, "刀磨了換柄的工時")

	-- 舊柄放下、撿起：幾成跟著
	T.check(T.act(st, { action = "put_down", target = { "木柄（很舊了 6/10）", col = "身上" }, count = "1" })
		:find("^放下了 %[%d+%] 木柄（很舊了 6/10） 1 個"), "放下一支：" .. tostring(st.wake))
	local seen = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(seen:find("地上有木柄（很舊了 6/10）", 1, true), "放下的是寫的那一支，看得出新舊：" .. seen)
	T.check(T.act(st, { action = "pick_up", target = only(st, "drop", handle), count = "1" }):find("^撿起了 %[%d+%] 木柄"),
		"撿回來：" .. tostring(st.wake))
	-- 進出貨箱
	local cpos = vector.offset(vector.round(p), 2, 0, 0) -- 伸手搆得到的地方
	island_crate.place(cpos, {})
	T.check(T.act(st, { action = "put_down", target = T.item(st, axe), count = "1", to = { "貨箱", col = "看到" } })
		:find("^把 %[%d+%] 斧頭.*放進了 %[%d+%] 貨箱$"), "斧頭放進貨箱：" .. tostring(st.wake))
	T.check(T.act(st, { action = "pick_up", target = only(st, "stored", axe), count = "1" }):find("^從貨箱拿了 %[%d+%] 斧頭.* 1 個$"),
		"拿回來：" .. tostring(st.wake))
	a = island_actors.entry_by_name(st, axe)
	T.check(a.used == head_used and a.hw == 0, "進出貨箱，鐵頭和柄的新舊都跟著")
	core.remove_node(cpos)
	-- 存檔讀檔
	local rec = core.deserialize(core.serialize(island_actors.record(st)))
	island_actors.despawn(st)
	local back = island_actors.restore(rec)
	T.check(back, "放回去")
	hws = {}
	for _, it in ipairs(back.held) do
		if it.name == handle then
			hws[#hws + 1] = it.hw or 0
		end
	end
	table.sort(hws)
	T.check(#hws == 2 and math.abs(hws[2] - 0.6) < 1e-9, "讀檔後舊柄的幾成還在")
	-- 接著用：柄照 hw 加，不看鐵頭的倍數
	local ab = island_actors.entry_by_name(back, axe)
	island_actors.wear_tool(back, ab, H * 0.1)
	T.check(math.abs(ab.hw - 0.1) < 1e-9, "新柄用了一成")
	T.remove(back)
end)
