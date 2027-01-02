-- 編號（SPEC §4.2「編號與座標」、§4.3「對象怎麼寫」，D70）：快照每一行有號有座標、號固定不重用、
-- 只認這一次輸入裡的號、寫得不對照實回報。純字串的規則（欄位怎麼解、每一種回報句）在 cases_pure.lua。
local T = island_selftest.T
local case = island_selftest.case
local R = island_refs

local function txt(list)
	return table.concat(list or {}, "｜")
end

-- 把這一帶的野生動物清掉：快照裡多一隻路過的山豬，行數和號就跟著變
local function clear_animals(g)
	for _, o in ipairs(core.get_objects_inside_radius(g, 120)) do
		local le = o:get_luaentity()
		if le and le._sp then
			island_animals.remove(le)
		end
	end
end

-- 一塊平地上：一個人（身上有東西）、3 公尺外一個貨箱（裡面有東西）、地上一堆枝柴、一面竹牆、一個認得的人
local function scene(cx, cz)
	core.set_timeofday(0.5)
	local g = T.flat(cx, cz, 16)
	T.keep(g)
	clear_animals(g)
	local function at(dx, dy, dz)
		return vector.offset(g, dx, dy, dz)
	end
	island_crate.place(at(4, 0, 0), { { name = "island_items:rice", count = 5 }, { name = "island_items:axe", count = 1 } })
	core.add_item(at(0, 0.5, 4), "island_items:branches 3")
	core.set_node(at(-4, 0, 0), { name = "island_nodes:bamboo_wall" })
	local a = T.actor(g, { { name = "island_items:flint_steel", count = 1 }, { name = "island_items:waterskin_full", count = 2 } },
		{ name = "甲某" })
	local b = T.actor(at(0, 0, -5), {}, { name = "乙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	T.sleep(1)
	return g, a, b, at
end

local COORD = "%(%-?%d+, %-?%d+, %-?%d+%)$"

case("快照每一行都有編號與座標：看到（含同一行裡接著講的貨箱內容）、身上、方位、遠處、自己、地勢；印出來的號都登記了、登記的號都印出來了", function()
	local g, a, b, at = scene(-300, -120)
	local snap = island_actors.snapshot(a)
	local printed = {}
	local function numbered(col, need_coord)
		for _, line in ipairs(snap[col] or {}) do
			local no = line:match("^%[(%d+)%] ")
			-- 不是一樣東西的行：沒有東西、其餘併成一句的構件、只講方向的坡
			local bare = line == "（無）" or line == "（空的）" or line:find("附近還有另外", 1, true)
			T.check(no or bare, col .. "欄這一行沒有編號：" .. line)
			if no then
				-- 同一行裡接著講的容器內容（「裡面有：[301] 米×5、…」）每一樣也是印出來的號
				for inner in line:gmatch("%[(%d+)%] ") do
					printed[tonumber(inner)] = line
					T.check(a.refs_seen[tonumber(inner)], col .. "欄印出來的號有登記：[" .. inner .. "] " .. line)
				end
				if need_coord then
					T.check(line:find(COORD), col .. "欄這一行最後要有座標：" .. line)
				end
			end
		end
	end
	numbered("看到", true)
	numbered("方位", true)
	numbered("遠處", true)
	numbered("身上", false)
	T.check(#snap["看到"] >= 4, "貨箱、枝柴、竹牆、乙某都看得到：" .. txt(snap["看到"]))
	T.eq(snap["貨箱裡"], nil, "沒有另外的「貨箱裡」一欄：貨箱跟別的箱籃架櫃一樣，裡面的東西接在看到欄那一行")
	local crate_line
	for _, line in ipairs(snap["看到"]) do
		if line:find("一個貨箱（", 1, true) then
			crate_line = line
		end
	end
	T.check(crate_line and select(2, crate_line:gsub("%[%d+%] ", "")) == 3 and crate_line:find("裡面有：", 1, true),
		"貨箱那一行：它自己的號＋裡面兩樣各一個號：" .. tostring(crate_line))
	T.check(#snap["身上"] == 2, "身上兩行：" .. txt(snap["身上"]))
	-- 自己欄第一行：自己的號＋腳下那一格
	local me = snap["自己"][1]
	T.check(me:match("^%[%d+%] ") and me:find(COORD), "自己欄第一行有號有座標：" .. me)
	local p = vector.round(a.obj:get_pos())
	T.check(me:find(("(%d, %d, %d)"):format(p.x, p.y, p.z), 1, true), "座標就是世界的座標（東西, 高度, 南北）：" .. me)
	printed[tonumber(me:match("^%[(%d+)%]"))] = me
	-- 地勢欄：腳下那一句有號、座標是腳下那一格地面
	local foot = snap["地勢"][1]
	T.check(foot:match("^%[%d+%] 腳下是") and foot:find(("(%d, %d, %d)"):format(p.x, p.y - 1, p.z), 1, true),
		"地勢欄腳下那一句：" .. foot)
	for _, line in ipairs(snap["地勢"]) do
		local no = line:match("^%[(%d+)%] ")
		if no then
			printed[tonumber(no)] = line
			T.check(line:find(COORD), "地勢欄有號的行要有座標：" .. line)
		end
	end
	-- 登記的每一個號都印在某一行上（沒有「指得到卻看不到」的號）
	for no, thing in pairs(a.refs_seen) do
		T.check(printed[no], ("登記了 [%d]（%s）卻沒印出來"):format(no, tostring(thing.zh)))
	end
	-- 方位詞與遠近詞照舊；座標的方向：乙某在北（第三個數比較小）
	local line_b = printed[tonumber(T.no(a, "乙某", "看到"):match("%d+"))]
	T.check(line_b:find("乙某（北，幾步外）", 1, true), "方位詞、遠近詞保留：" .. line_b)
	local bp = vector.round(b.obj:get_pos())
	T.check(bp.z < p.z and line_b:find(("(%d, %d, %d)"):format(bp.x, bp.y, bp.z), 1, true), "北邊＝第三個數比較小：" .. line_b)
	T.remove(a)
	T.remove(b)
end)

case("同一樣東西的號固定：拍兩份快照一樣、換一個人看也一樣（全世界共用）；別人眼裡我的號就是我自己欄的號", function()
	local g, a, b = scene(-300, -60)
	local names = { { "貨箱", "看到" }, { "枝柴", "看到" }, { "竹牆", "看到" }, { "米（一斤裝）", "貨箱裡" } }
	local first = {}
	for i, n in ipairs(names) do
		first[i] = T.no(a, n[1], n[2])
	end
	T.pass(60)
	for i, n in ipairs(names) do
		T.eq(T.no(a, n[1], n[2]), first[i], "過一陣子再看，" .. n[1] .. "的號不變")
	end
	-- 乙某走到甲某旁邊看同一批東西
	b.obj:set_pos(vector.offset(g, 1, 0, 1))
	T.sleep(1)
	for i, n in ipairs(names) do
		T.eq(T.no(b, n[1], n[2]), first[i], "乙某看到的" .. n[1] .. "是同一個號")
	end
	T.eq(T.no(b, "甲某", "看到"), T.no(a, "自己", "自己"), "乙某眼裡甲某的號＝甲某自己欄的號")
	-- 身上的東西：各人各一行，號不一樣
	b.held = { { name = "island_items:flint_steel", count = 1 } }
	T.check(T.no(b, "火石", "身上") ~= T.no(a, "火石", "身上"), "兩個人身上的火石是兩個號")
	T.remove(a)
	T.remove(b)
end)

case("東西沒了號不重用：撿光的那一堆、拆掉的構件、換了一類東西的那一格，再出現都是新的號", function()
	local g, a, b, at = scene(-300, 0)
	T.remove(b)
	-- 地上的枝柴：走過去撿光，再在同一格放一堆
	local old = T.no(a, "枝柴", "看到")
	a.obj:set_pos(at(0, 0, 2))
	T.sleep(1)
	T.act(a, { action = "pick_up", target = "枝柴", count = "3" })
	T.eq(T.count(a, "island_items:branches"), 3, "撿起來了")
	core.add_item(at(0, 0.5, 4), "island_items:branches 2")
	T.sleep(1)
	local new = T.no(a, "枝柴", "看到")
	T.check(new ~= old, "同一格再放一堆枝柴是新的號（舊 " .. old .. "、新 " .. new .. "）")
	T.check(tonumber(new:match("%d+")) > tonumber(old:match("%d+")), "新的號比舊的大（號只往上發）")
	-- 舊的號不在新的輸入裡
	island_actors.snapshot(a)
	T.eq(T.intent(a, { action = "pick_up", target = old, count = "1" }), "這一次的輸入裡沒有 " .. old .. "，沒拿", "舊號指不到東西")
	-- 構件：拆掉（號作廢）再搭一面
	a.obj:set_pos(g)
	T.sleep(1)
	local wall = T.no(a, "竹牆", "看到")
	core.remove_node(at(-4, 0, 0)) -- 沒有人在中間拍快照：拆掉那一刻號就作廢了
	core.set_node(at(-4, 0, 0), { name = "island_nodes:bamboo_wall" })
	T.check(T.no(a, "竹牆", "看到") ~= wall, "拆掉重搭的竹牆是新的號")
	-- 同一格換了一類東西（牆→竹子）：不必有人叫作廢，也是新的號
	local wall2 = T.no(a, "竹牆", "看到")
	core.set_node(at(-4, 0, 0), { name = "island_nodes:bamboo" })
	T.check(T.no(a, "竹子", "看到") ~= wall2, "同一格換成竹子是新的號")
	T.remove(a)
end)

case("存檔重開號不變：把記憶體裡的對照丟掉、從存檔讀回來，每一樣還是原來的號；用過的工具的號跟著那一件走", function()
	local g, a, b, at = scene(-300, 60)
	T.remove(b)
	a.held[#a.held + 1] = { name = "island_items:axe", count = 1, used = 0.3 }
	local names = { { "貨箱", "看到" }, { "枝柴", "看到" }, { "竹牆", "看到" }, { "米（一斤裝）", "貨箱裡" },
		{ "火石", "身上" }, { "自己", "自己" }, { "斧頭", "身上" } }
	local first = {}
	for i, n in ipairs(names) do
		first[i] = T.no(a, n[1], n[2])
	end
	-- 「重開機」：對照表只剩存檔裡的那一份；人照存檔放回來（island_actors.record／restore）
	R.reload()
	local rec = core.deserialize(core.serialize(island_actors.record(a)))
	island_actors.despawn(a)
	a = island_actors.restore(rec)
	T.wait(function() return island_actors.body(a) end, 20, "人放回來")
	T.sleep(1)
	for i, n in ipairs(names) do
		T.eq(T.no(a, n[1], n[2]), first[i], "重開之後" .. n[1] .. "的號不變")
	end
	local next_before = R.fresh()
	T.check(next_before > tonumber(first[1]:match("%d+")), "重開之後發的新號接在後面，不從頭來")
	-- 用過的斧頭：放到地上、撿回來、放進貨箱，都是同一個號
	local axe = first[7]
	a.obj:set_pos(at(2, 0, 0))
	T.sleep(1)
	T.act(a, { action = "put_down", target = { "斧頭", col = "身上" }, count = "1" })
	T.eq(T.no(a, "斧頭（", "看到"), axe, "放到地上還是那個號")
	T.act(a, { action = "pick_up", target = { "斧頭（", col = "看到" }, count = "1" })
	T.eq(T.no(a, "斧頭", "身上"), axe, "撿回來還是那個號")
	T.act(a, { action = "put_down", target = { "斧頭", col = "身上" }, to = "貨箱", count = "1" })
	local in_crate = {}
	for _, line in ipairs(island_actors.snapshot(a)["看到"]) do
		if line:find("一個貨箱（", 1, true) then
			in_crate[#in_crate + 1] = line
		end
	end
	T.check(txt(in_crate):find(axe .. " 斧頭（", 1, true), "放進貨箱還是那個號，跟箱裡沒用過的斧頭分開列：" .. txt(in_crate))
	T.remove(a)
end)

case("只認這一次輸入裡的號：沒有的號、別人那裡的號、已經不在的東西，都照實回報、什麼都不做", function()
	local g, a, b, at = scene(-300, 120)
	-- 從來沒有的號
	island_actors.snapshot(a)
	T.eq(T.intent(a, { action = "pick_up", target = "[99999999]", count = "1" }), "這一次的輸入裡沒有 [99999999]，沒拿", "沒有的號")
	-- 世界上有、但不在他這一次輸入裡的號：乙某身上的東西
	b.held = { { name = "island_items:knife", count = 1 } }
	local knife = T.no(b, "刀", "身上")
	island_actors.snapshot(a)
	T.eq(T.intent(a, { action = "give", target = knife, to = T.no(a, "乙某"), count = "1" }),
		"這一次的輸入裡沒有 " .. knife .. "，東西沒給出去", "別人身上的號")
	T.eq(T.count(b, "island_items:knife"), 1, "刀還在乙某身上")
	-- 輸入裡有、落地時東西已經不在（R4）
	local heap = T.no(a, "枝柴", "看到")
	for _, o in ipairs(core.get_objects_inside_radius(at(0, 0.5, 4), 1)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			o:remove()
		end
	end
	local p = a.refs_seen[tonumber(heap:match("%d+"))].pos -- 快照那一行印的座標
	T.eq(T.intent(a, { action = "pick_up", target = heap, count = "3" }),
		("%s 枝柴已經不在 (%d, %d, %d) 了，沒拿"):format(heap, p.x, p.y, p.z), "東西不在了")
	-- 走路也一樣
	T.eq(T.intent(a, { action = "walk", target = "[99999999]" }), "這一次的輸入裡沒有 [99999999]，沒有動", "走向沒有的號")
	T.remove(a)
	T.remove(b)
end)

case("走路的目的地：寫編號走到那樣東西旁邊、寫座標走到那一格、方位詞只認方位字；沒寫、寫名字＝不動；拿、給用編號指的就是那一樣", function()
	local g, a, b, at = scene(-300, 180)
	a.obj:set_pos(at(-2, 0, 6)) -- 離貨箱 8.5 m：構件一個一個列的範圍（10 m）裡
	T.sleep(1)
	T.go(a, "貨箱")
	T.check(vector.distance(a.obj:get_pos(), at(4, 0, 0)) < island_actors.NEAR_M, "走到貨箱旁邊（伸手搆得到）")
	-- 座標：三個數，走到那一格
	local p = vector.round(at(-6, 0, -6))
	T.intent(a, { action = "walk", target = ("(%d, %d, %d)"):format(p.x, p.y, p.z) }, 120)
	T.check(vector.distance(a.obj:get_pos(), p) < 2, "走到座標那一格：" .. core.pos_to_string(a.obj:get_pos()))
	-- 不是編號、座標、方位詞：不動（世界不從字裡認目的地，也不從名字裡挑出一個方向）
	local here = a.obj:get_pos()
	T.eq(T.intent(a, { action = "walk" }), "沒寫要走去哪裡，沒有動", "沒寫")
	T.eq(T.intent(a, { action = "walk", target = "貨箱" }), "對象寫的是「貨箱」，沒有編號，沒有動", "寫名字")
	T.eq(T.intent(a, { action = "walk", target = "東邊的貨箱" }), "對象寫的是「東邊的貨箱」，沒有編號，沒有動", "方位詞裡夾了別的字")
	T.eq(T.intent(a, { action = "walk", target = "游" }), "沒寫要走去哪裡，沒有動", "只寫了游")
	T.check(vector.distance(a.obj:get_pos(), here) < 0.3, "都沒有動")
	-- 已經在旁邊的＝照實講、不動
	T.go(a, "貨箱")
	here = a.obj:get_pos()
	local crate = T.no(a, "貨箱", "看到")
	T.eq(T.intent(a, { action = "walk", target = crate }), crate .. " 貨箱就在旁邊", "已經在旁邊")
	T.check(vector.distance(a.obj:get_pos(), here) < 0.3, "沒有動")
	-- 方位詞：朝那邊走
	T.intent(a, { action = "walk", target = "西邊幾步" }, 60)
	T.check(a.obj:get_pos().x < here.x - 3, "往西走了幾步")
	-- 走向人：寫他的號
	T.go(a, "乙某")
	T.check(vector.distance(a.obj:get_pos(), b.obj:get_pos()) < island_actors.NEAR_M, "走到乙某身邊")
	-- 動作寫編號（新欄位 count）：從貨箱拿 2 個米、給乙某 1 個
	T.go(a, "貨箱")
	-- 成功的回報帶他寫的那一行的編號（SPEC §4.3 拿取/放下、給）
	local in_box = T.no(a, "米（一斤裝）", "貨箱裡")
	T.eq(T.act(a, { action = "pick_up", target = in_box, count = "2" }), "從貨箱拿了 " .. in_box .. " 米（一斤裝） 2 個", "從貨箱拿：回報帶編號")
	T.eq(T.count(a, "island_items:rice"), 2, "從貨箱拿了 2 個米")
	T.go(a, "乙某")
	local on_me, who = T.no(a, "米（一斤裝）", "身上"), T.no(a, "乙某")
	T.eq(T.act(a, { action = "give", target = on_me, to = who, count = "1" }), "把 " .. on_me .. " 米（一斤裝） 1 個給了 " .. who .. " 乙某",
		"給：回報帶編號")
	T.eq(T.count(b, "island_items:rice"), 1, "給了乙某 1 個")
	-- 放進容器：to 寫容器的編號。容器不在手邊＝回報它在哪，不走過去；to 不是容器＝不放
	local mine = { "米（一斤裝）", col = "身上" }
	local wake = T.act(a, { action = "put_down", target = mine, to = "貨箱", count = "1" })
	T.check(wake:find("^%[%d+%] 貨箱在.+，伸手搆不到，沒放下$"), "貨箱不在手邊：" .. wake)
	wake = T.act(a, { action = "put_down", target = mine, to = "乙某", count = "1" })
	T.check(wake:find("，可是他不是放得了東西的容器，沒放下$"), "to 寫的不是容器：" .. wake)
	T.eq(T.count(a, "island_items:rice"), 1, "米還在身上")
	T.go(a, "貨箱")
	local rice_no, box = T.no(a, mine[1], mine.col), T.no(a, "貨箱", "看到")
	T.eq(T.act(a, { action = "put_down", target = rice_no, to = box, count = "1" }), "把 " .. rice_no .. " 米（一斤裝）放進了 " .. box .. " 貨箱",
		"放進容器：回報帶編號")
	T.eq(T.count(a, "island_items:rice"), 0, "放進去了")
	T.eq(island_crate.count(at(4, 0, 0), "island_items:rice"), 4, "貨箱裡多了一個（5 − 2 ＋ 1）")
	T.remove(a)
	T.remove(b)
end)

-- 距離取在 60 公尺內、整段都在整平的地上：遮蔽照實際的方塊算，不跟著平台外的天然地形變（同 cases_vision.lua）
case("遠處認不出是誰的人：印的是暫時的號，不是他本人的號；一直看著號不變；走近認出來之後才是本人的號", function()
	core.set_timeofday(0.5)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	local g = T.flat(-300, 260, 37)
	T.keep(g)
	clear_animals(g)
	local a = T.actor(vector.offset(g, -29, 0, 0), {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, 29, 0, 0), {}, { name = "乙某" })
	a.known[b.id] = b.name
	T.sleep(1)
	local own = T.no(b, "自己", "自己")
	local temp = T.no(a, "一個人（東", "看到") -- 五十八公尺：只看得出是個人
	T.check(temp ~= own, "遠處的「一個人」不能掛本人的號（暫時 " .. temp .. "、本人 " .. own .. "）")
	T.eq(a.refs_seen[tonumber(temp:match("%d+"))].id, nil, "登記裡也不記他是誰")
	T.eq(T.no(a, "一個人（東", "看到"), temp, "一直看著，暫時號不變")
	-- 寫暫時號走過去：朝那裡走
	island_actors.apply_intent(a, { action = "walk", target = temp })
	T.eq(a.act.kind, "walk", "暫時號走得過去：" .. tostring(a.wake))
	T.check(a.act.target.x > a.obj:get_pos().x + 10, "朝東走")
	a.act = { kind = "idle" }
	b.obj:set_pos(vector.offset(g, -20, 0, 0))
	T.sleep(1)
	T.eq(T.no(a, "乙某", "看到"), own, "走近認出來：本人的號")
	island_weather.force = nil
	T.remove(a)
	T.remove(b)
end)

case("搆不搆得到照同一把尺（island_refs.query）：就在旁邊做得成；遠的回報方位、整數公尺、座標；在頭頂上的講太高", function()
	local g, a, b, at = scene(-300, 320)
	T.remove(b)
	local crate = T.no(a, "貨箱", "看到")
	R.adopt(a) -- 他照的是剛剛那一份快照
	local q = R.query(a, { target = crate }, "pick_up")
	local c = q:target()
	T.check(c and c.kind == "part" and c.zh == "貨箱", "target 解成貨箱（跟別的箱籃架櫃一樣是構件）")
	T.check(not q:reach(c), "貨箱在 4 公尺外：搆不到")
	local cp = vector.round(at(4, 0, 0))
	T.eq(q.err, ("%s 貨箱在東 4 公尺外 (%d, %d, %d)，伸手搆不到，沒拿"):format(crate, cp.x, cp.y, cp.z), "R5")
	a.obj:set_pos(at(2, 0, 0))
	T.sleep(1)
	island_actors.snapshot(a)
	R.adopt(a)
	q = R.query(a, { target = crate }, "pick_up")
	T.check(q:reach(q:target()), "走到 2 公尺：搆得到")
	-- 身上的東西一律搆得到；不是身上的＝R7
	local flint_no = T.no(a, "火石", "身上")
	R.adopt(a)
	q = R.query(a, { target = flint_no }, "give")
	local flint = q:target()
	T.check(q:reach(flint) and q:on_me(flint), "身上的火石")
	local rice = T.no(a, "米（一斤裝）", "貨箱裡")
	R.adopt(a)
	q = R.query(a, { target = rice }, "give")
	T.check(not q:on_me(q:target()), "貨箱裡的米不在身上")
	T.eq(q.err, rice .. " 米（一斤裝）在貨箱裡，不在身上，東西沒給出去", "R7")
	-- 頭頂上的構件：水平很近、高低差大
	core.set_node(at(2, 4, 0), { name = "island_nodes:bamboo_wall" })
	local top = T.no(a, "高過頭頂", "看到")
	R.adopt(a)
	q = R.query(a, { target = top }, "pick_up")
	T.check(not q:reach(q:target()), "頭頂 4 公尺的竹牆搆不到")
	T.eq(q.err, top .. " 竹牆在上面，太高了，搆不到，沒拿", "R5'")
	T.remove(a)
end)

-- 那棵樹在他這一份快照裡的編號（樹的叫法在平台外的天然林裡會重複，照位置認）
-- 字串當 pattern 用時把標點跳脫（編號的方括號、座標的括號）
local function esc(text)
	return (text:gsub("%p", "%%%0"))
end

local function tree_no(st, base)
	island_actors.snapshot(st)
	for no, t in pairs(st.refs_seen) do
		if t.kind == "tree" and vector.distance(t.pos, base) < 1.5 then
			return R.tag(no)
		end
	end
	error("快照裡沒有那棵樹", 2)
end

case("砍樹：target 寫那棵樹的編號、with 寫身上那把斧頭的編號；沒寫、寫名字、不在手邊、不是樹、沒寫斧頭＝照實回報，樹還在、人沒有動", function()
	core.set_timeofday(0.5)
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	local g = T.flat(-300, 380, 16)
	T.keep(g)
	clear_animals(g)
	local base = vector.offset(g, 6, 0, 0)
	island_nodes.place_tree(vector.offset(base, 0, -1, 0), "camphor", 4)
	local a = T.actor(g, { { name = "island_items:axe", count = 2 }, { name = "island_items:knife", count = 1 } }, { name = "甲某" })
	T.sleep(1)
	local tree = tree_no(a, base)
	local axe, knife = T.no(a, "斧頭", "身上"), T.no(a, "刀", "身上")
	local from = a.obj:get_pos()
	local function refused(intent, want, why)
		island_actors.snapshot(a) -- 他照的是這一份
		local wake = tostring(T.intent(a, intent, 30))
		T.check(wake:find(want), why .. "：" .. wake)
		T.check(island_items.collect_tree(base) and a.act.kind == "idle", why .. "：樹還在、沒有在砍")
		T.check(vector.distance(a.obj:get_pos(), from) < 0.3, why .. "：人沒有動")
	end
	refused({ action = "chop_tree", with = axe }, "^沒寫要砍哪一棵，沒砍$", "沒寫哪一棵")
	refused({ action = "chop_tree", target = "樟樹", with = axe }, "^對象寫的是「樟樹」，沒有編號，沒砍$", "寫名字")
	refused({ action = "chop_tree", target = "[99999999]", with = axe }, "^這一次的輸入裡沒有 %[99999999%]，沒砍$", "沒有的號")
	refused({ action = "chop_tree", target = tree, with = axe }, "在東 6 公尺外 %(.+%)，伸手搆不到，沒砍$", "六公尺外的樹")
	-- 走到樹旁（另一個動作）
	T.intent(a, { action = "walk", target = tree }, 60)
	from = a.obj:get_pos()
	T.check(vector.distance(from, base) < island_actors.NEAR_M, "走到樹旁")
	refused({ action = "chop_tree", target = tree }, "^with 沒寫斧頭；身上的斧頭有 %[%d+%] 斧頭.*，沒砍$", "沒寫斧頭：世界不替他從身上找")
	refused({ action = "chop_tree", target = tree, with = knife }, "^with 寫的 %[%d+%] 刀不是這個動作用得上的東西，沒砍$", "with 寫的是刀")
	refused({ action = "chop_tree", target = axe, with = axe }, "，可是它不是樹或竹子，沒砍$", "對象不是樹")
	T.eq(#a.held, 2, "斧頭那一疊沒有被分開、也沒有磨")
	-- 寫對了：砍倒；磨的是寫的那一把（一疊裡分出一件來用，另一件還是新的）
	island_actors.snapshot(a)
	local wake = T.intent(a, { action = "chop_tree", target = tree, with = axe }, 300)
	T.check(not island_items.collect_tree(base), "樹砍倒了：" .. tostring(wake))
	T.eq(T.count(a, "island_items:axe"), 2, "兩把斧頭都還在")
	local used = 0
	for _, it in ipairs(a.held) do
		used = used + ((it.name == "island_items:axe" and (it.used or 0) > 0) and 1 or 0)
	end
	T.eq(used, 1, "只有一把磨到")
	island_weather.force = nil
	T.remove(a)
end)

case("拿與放照編號指到的那一樣落地：構件＝拆、屍體＝整具扛起再放下、沒燒過的坯不寫 to＝擺著晾、to 寫窯＝放進窯、窯裡那一行拿得出來", function()
	local g, a, b, at = scene(-300, 440)
	T.remove(b)
	island_weather.force = { rate = 0, temp = 26, wind = 3 } -- 露天晾著的坯淋到雨會化
	-- 搭起來的構件：拆（不在手邊＝回報它在哪）
	local wake = T.act(a, { action = "pick_up", target = { "竹牆", col = "看到" } })
	T.check(wake:find("^%[%d+%] 竹牆在西 4 公尺外 %(.+%)，伸手搆不到，沒拿$"), "竹牆在四公尺外：" .. wake)
	T.go(a, "竹牆", "看到")
	local wall = T.no(a, "竹牆", "看到")
	wake = tostring(T.act(a, { action = "pick_up", target = wall }, 300))
	T.check(wake:find("^把 " .. esc(wall) .. " 竹牆拆了下來，得回"), "拆下來了：回報帶編號：" .. wake)
	T.check(core.get_node(at(-4, 0, 0)).name ~= "island_nodes:bamboo_wall", "竹牆不在了")
	-- 動物的屍體：整具扛起來、放下
	T.check(island_carcass.place(at(-4, 0, 4), island_carcass.new("deer", "梅花鹿", 10, "island_items:venison_raw", 10, true,
		"測試", island_clock.now())), "屍體放得上去")
	T.sleep(1)
	T.go(a, "梅花鹿", "看到")
	local deer = T.no(a, "梅花鹿", "看到")
	wake = tostring(T.act(a, { action = "pick_up", target = deer }, 60))
	T.check(a.carcass and #island_carcass.near(a.obj:get_pos(), 6) == 0, "扛起來了：" .. wake)
	T.eq(wake, "把 " .. deer .. " 梅花鹿的屍體扛起來了", "扛起來：回報帶編號")
	wake = tostring(T.act(a, { action = "pick_up", target = { "梅花鹿", col = "身上" } }, 30))
	T.check(wake:find("已經扛在身上了，沒拿$"), "已經扛著的：" .. wake)
	wake = tostring(T.act(a, { action = "put_down", target = { "梅花鹿", col = "身上" } }, 30))
	T.check(not a.carcass and #island_carcass.near(a.obj:get_pos(), 3) == 1, "放下了：" .. wake)
	-- 沒燒過的坯：不寫 to＝擺在腳邊的地上晾；to 寫窯＝放進窯
	local DRY = "island_items:pot_clay_dry"
	a.held[#a.held + 1] = { name = DRY, count = 2 }
	local ware = { "陶鍋坯（乾）", col = "身上" }
	-- 不寫 to 也沒寫 at＝照實回報、沒放下（世界不替他挑一格）
	T.eq(T.act(a, { action = "put_down", target = ware, count = "1" }, 30), "沒寫沒燒過的坯要擺在哪一格晾，沒放下", "不寫 to、不寫 at")
	T.eq(T.count(a, DRY), 2, "坯還在身上")
	local here = vector.round(a.obj:get_pos())
	local dry_at = { x = here.x + 1, y = g.y, z = here.z + 1 } -- 腳邊旁邊那一格（地面上的那一格，不是地面本身）
	local ware_no = T.no(a, ware[1], ware.col)
	wake = T.act(a, { action = "put_down", target = ware_no, count = "1", at = T.at(dry_at) }, 30)
	T.check(wake:find("^把 " .. esc(ware_no) .. " 陶鍋坯（乾） 1 個擺在地上晾，在 " .. esc(T.at(dry_at)) .. "，是 %[%d+%]$"),
		"不寫 to、寫 at＝擺著晾：" .. wake)
	local kiln = vector.round(vector.offset(a.obj:get_pos(), 2, 0, -2))
	core.set_node(kiln, { name = "island_nodes:kiln" })
	T.sleep(1)
	local kiln_no = T.no(a, "窯", "看到")
	ware_no = T.no(a, ware[1], ware.col)
	T.eq(T.act(a, { action = "put_down", target = ware_no, to = kiln_no, count = "1" }, 30),
		"把 " .. ware_no .. " 陶鍋坯（乾） 1 個放進了 " .. kiln_no .. " 窯", "to 寫窯")
	T.eq(island_firing.count(kiln, DRY), 1, "在窯裡")
	T.eq(T.count(a, DRY), 0, "身上沒有了")
	local in_kiln = T.no(a, "陶鍋坯（乾）", "窯裡")
	wake = tostring(T.act(a, { action = "pick_up", target = in_kiln, count = "1" }, 30))
	T.eq(T.count(a, DRY), 1, "從窯裡那一行拿出來：" .. wake)
	T.eq(wake, "從窯裡拿了 " .. in_kiln .. " 陶鍋坯（乾） 1 個", "從窯拿：回報帶編號")
	core.remove_node(kiln)
	island_weather.force = nil
	T.remove(a)
end)

-- 實局 116 次：站在貨箱上、爬到樹上的人拿到「腳下是草地」，座標比自己低兩格到七格（找地面時跳過貨箱、樹、竹、牛車）
case("地勢欄的腳下＝腳真正踩著的那一格：站在貨箱上講貨箱（它自己的號、它那一格），站在樹幹上講樹幹，樹葉撐不住人、落到它底下那一格；一律比自己那一行低一格；站在地上照舊", function()
	local g, a, b, at = scene(-340, -120)
	local function foot(st)
		local snap = island_actors.snapshot(st)
		return snap["地勢"][1], snap["自己"][1]
	end
	-- 站在地上：腳下是地面那一格，比自己低一格
	local line, me = foot(a)
	T.check(line:find("腳下是草地 " .. T.at(at(0, -1, 0)), 1, true), "站在地上：" .. line)
	T.check(me:find(T.at(at(0, 0, 0)), 1, true), "自己那一行是腳所在的那一格：" .. me)
	-- 站到貨箱頂上
	local crate = at(4, 0, 0)
	a.obj:set_pos(vector.offset(crate, 0, 0.5, 0))
	T.sleep(1)
	line, me = foot(a)
	T.check(me:find(T.at(vector.offset(crate, 0, 1, 0)), 1, true), "站在貨箱上，自己那一行是貨箱正上方那一格：" .. me)
	local crate_no = T.no(a, "貨箱", "看到")
	T.eq(line, crate_no .. " 腳下是貨箱 " .. T.at(crate), "站在貨箱上：講貨箱、印它自己的號與它那一格")
	local seen = a.refs_seen[tonumber(crate_no:match("%d+"))]
	T.check(seen and seen.kind ~= "ground", "那個號在這一份輸入裡仍是貨箱那一筆（沒被蓋成一塊地）：" .. tostring(seen and seen.kind))
	T.check(txt(island_actors.snapshot(a)["地勢"]):find("草地在", 1, true), "貨箱底下那種地照別種地面列：" .. txt(island_actors.snapshot(a)["地勢"]))
	-- 站到樹幹頂上（一格樹幹）
	local sp = next(island_nodes.TREES)
	local trunk = at(-6, 0, 3)
	core.set_node(trunk, { name = "island_nodes:trunk_" .. sp })
	a.obj:set_pos(vector.offset(trunk, 0, 0.5, 0))
	T.sleep(1)
	line, me = foot(a)
	local trunk_zh = core.registered_nodes["island_nodes:trunk_" .. sp].description
	local want = "^%[%d+%] 腳下是" .. trunk_zh .. " " .. T.at(trunk):gsub("%p", "%%%0") .. "$"
	T.check(line:find(want), "站在樹幹上：" .. line)
	T.check(me:find(T.at(vector.offset(trunk, 0, 1, 0)), 1, true), "自己那一行是樹幹正上方那一格：" .. me)
	-- 樹葉撐不住人（SPEC §5「移動的做法」）：放到樹幹上面那一格葉的頂上，落回樹幹頂，腳下講的還是樹幹
	local leaf = vector.offset(trunk, 0, 1, 0)
	core.set_node(leaf, { name = "island_nodes:leaves_" .. sp })
	a.obj:set_pos(vector.offset(leaf, 0, 0.5, 0))
	T.sleep(1)
	line, me = foot(a)
	T.check(line:find(want), "放到樹葉頂上的人落到樹幹頂：" .. line)
	core.remove_node(leaf)
	core.remove_node(trunk)
	T.remove(a)
	T.remove(b)
end)
