-- 建造第三批（SPEC §4.5 構件總表；§3.5.1 存放、曬乾、照明；§4.1 床；§4.3 刻字）

local case, T = island_selftest.case, island_selftest.T

local function seen(st)
	return table.concat(island_actors.snapshot(st)["看到"], "｜")
end
local function north_of(st)
	return vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
end

case("存放：竹籃擺出來放得進、拿得出東西；走近看得到裡面；放得下多重有限；空的整個拿得起來", function()
	local BASKET = "island_nodes:basket"
	local g = T.flat(-250, -350, 8)
	local st = T.actor(g, { { name = BASKET, count = 1 }, { name = "island_items:rice", count = 5 },
		{ name = "island_items:log", count = 2 } }, { weight = 200 })
	T.sleep(1)
	T.eq(T.intent(st, { action = "place", target = "竹籃 北邊" }, 40), "把竹籃安好了", "竹籃擺在北邊")
	local bpos = north_of(st)
	T.eq(core.get_node(bpos).name, BASKET, "那一格是竹籃")
	T.check(seen(st):find("一個竹籃（北就在旁邊，裡面是空的）", 1, true), "看得到空的竹籃：" .. seen(st))
	T.eq(T.intent(st, { action = "put_down", target = "米 3 竹籃" }, 20), "把米（一斤裝）放進了竹籃", "米放進竹籃")
	T.eq(T.count(st, "island_items:rice"), 2, "身上剩兩斤")
	T.eq(island_crate.count(bpos, "island_items:rice"), 3, "籃裡三斤")
	T.check(seen(st):find("裡面有：米（一斤裝）×3", 1, true), "看得到籃裡的米：" .. seen(st))
	T.eq(T.intent(st, { action = "pick_up", target = "竹籃裡的米 1" }, 20), "從竹籃拿了米（一斤裝） 1 個", "從竹籃拿一斤")
	-- 竹籃放得下 20 公斤：裡面有 2 斤米（1.2 公斤），一段原木 20 公斤放不下
	T.eq(T.intent(st, { action = "put_down", target = "原木 竹籃" }, 20), "竹籃裝不下了", "超過放得下的重量")
	T.eq(T.count(st, "island_items:log"), 2, "原木還在身上")
	-- 裡面有東西：整個拿不起來；拿空了才拿得起來
	T.eq(T.intent(st, { action = "pick_up", target = "竹籃" }, 20), "竹籃裡面還有東西，整個拿不起來", "有東西的籃子拿不起來")
	T.eq(T.intent(st, { action = "pick_up", target = "竹籃裡的米 2" }, 20), "從竹籃拿了米（一斤裝） 2 個", "拿空")
	T.eq(T.intent(st, { action = "pick_up", target = "竹籃" }, 20), "把竹籃拿了起來", "空的籃子整個拿起來")
	T.eq(core.get_node(bpos).name, "air", "籃子不在地上了")
	T.eq(T.count(st, BASKET), 1, "籃子回到身上（是它自己，不是材料）")
	-- 手上拿著籃子、對象只寫「竹籃」：放下的是籃子本身
	T.check(T.intent(st, { action = "put_down", target = "竹籃" }, 20):find("竹籃", 1, true), "把籃子放下")
	T.eq(T.count(st, BASKET), 0, "籃子放下了")
	T.remove(st)
end)

case("存放：竹架的東西在「上面」；拆掉架子東西落在地上；木櫃就地做", function()
	local g = T.flat(-250, -320, 8)
	local st = T.actor(g, { { name = "island_nodes:bamboo_shelf", count = 1 }, { name = "island_items:rice", count = 2 },
		{ name = "island_items:plank", count = 6 }, { name = "island_items:rattan", count = 2 } }, { weight = 200 })
	T.sleep(1)
	T.eq(T.intent(st, { action = "place", target = "竹架 北邊" }, 40), "把竹架安好了", "竹架擺在北邊")
	T.eq(T.intent(st, { action = "put_down", target = "米 竹架" }, 20), "把米（一斤裝）放到了竹架上", "架子是放在上面")
	T.check(seen(st):find("一座竹架（北就在旁邊，上面有：米（一斤裝）×2）", 1, true), "看得到架上的米：" .. seen(st))
	T.eq(T.intent(st, { action = "pick_up", target = "竹架上的米 1" }, 20), "從竹架上拿了米（一斤裝） 1 個", "從架上拿")
	T.eq(T.intent(st, { action = "pick_up", target = "竹架" }, 40), "把竹架拆了下來，得回竹竿×4；繩子收不回來", "拆架子")
	T.intent(st, { action = "pick_up", target = "米" }, 20)
	T.eq(T.count(st, "island_items:rice"), 2, "架上那一斤落在地上、撿得回來")
	-- 木櫃：36 公斤背不動，就地做在指定那一邊
	T.eq(T.intent(st, { action = "craft", target = "木櫃 東邊" }, 120), "做好了：木櫃，就立在那裡", "木櫃就地做")
	T.eq(core.get_node(vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)).name, "island_nodes:cabinet", "東邊那一格是木櫃")
	T.remove(st)
end)

case("曬架：生魚放上去，過三個沒淋到雨的日子變魚乾；不同天放的各算各的", function()
	local RACK = "island_nodes:drying_rack"
	local g = T.flat(-250, -290, 8)
	T.set_day(230) -- 旱季
	local rack = vector.offset(g, 0, 0, -1)
	core.set_node(rack, { name = RACK })
	core.set_node(vector.offset(rack, 0, 3, 0), { name = "island_nodes:thatch_roof" }) -- 有頂：每一天都算數，不靠那幾天剛好沒下雨
	local st = T.actor(g, { { name = "island_items:fish_raw", count = 3 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "put_down", target = "生魚 2 曬架" }, 20), "把生魚（一斤）放到了曬架上", "魚掛上曬架")
	T.pass_days(2)
	T.eq(island_crate.count(rack, "island_items:fish_raw"), 2, "兩天還沒乾")
	T.eq(T.intent(st, { action = "put_down", target = "生魚 曬架" }, 20), "把生魚（一斤）放到了曬架上", "第三天再掛一條")
	T.pass_days(1)
	T.eq(island_crate.count(rack, "island_items:fish_dried"), 2, "先掛的兩條滿三天，乾了")
	T.eq(island_crate.count(rack, "island_items:fish_raw"), 1, "後掛的那條還沒")
	T.check(seen(st):find("上面有：", 1, true) and seen(st):find("魚乾×2", 1, true), "快照看得到魚乾：" .. seen(st))
	T.eq(T.intent(st, { action = "pick_up", target = "魚乾 2" }, 20), "從曬架上拿了魚乾 2 個", "拿魚乾")
	T.check(T.intent(st, { action = "eat", target = "魚乾" }, 60):find("吃了一份魚乾", 1, true), "魚乾能吃")
	T.remove(st)
end)

case("籬笆門：關著跟竹籬一樣擋得住豬、開著走得過；回報叫它籬笆門；不擋風", function()
	local GATE, OPEN = "island_nodes:fence_gate", "island_nodes:fence_gate_open"
	local g = T.flat(-250, -260, 10)
	local st = T.actor(g, { { name = GATE, count = 1 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "place", target = "籬笆門 北邊" }, 40), "把籬笆門安好了", "籬笆門立在北邊")
	local gate = north_of(st)
	T.check(seen(st):find("一扇籬笆門（北就在旁邊，關著）", 1, true), "看得到關著：" .. seen(st))
	island_weather.force = { rate = 0, temp = 20, wind = 8 }
	T.eq(island_weather.env_at(vector.round(st.obj:get_pos())).wind, 8, "籬笆門不擋風")
	island_weather.force = nil
	T.eq(T.intent(st, { action = "open" }, 20), "把籬笆門打開了", "開")
	T.eq(core.get_node(gate).name, OPEN, "開著")
	T.eq(T.intent(st, { action = "open" }, 20), "籬笆門本來就開著", "再開一次")
	T.eq(T.intent(st, { action = "close" }, 20), "把籬笆門關上了", "關")
	T.eq(core.get_node(gate).name, GATE, "關著")
	-- 走路的規則：關著的籬笆門一格半高，最多跨一格的牲口站不上去；開著走得過
	local pig = { climb = island_animals.climb_of("pig"), height = 0.8, float = 0.4 }
	local feet = st.obj:get_pos().y
	T.check(not island_move.stand(gate.x, gate.z, feet, pig), "豬過不了關著的籬笆門")
	T.check(island_move.stand(gate.x, gate.z, feet, island_actors.BODY), "人翻得過")
	core.set_node(gate, { name = OPEN })
	T.check(island_move.stand(gate.x, gate.z, feet, pig), "開著豬走得過")
	T.remove(st)
end)

case("竹梯：立在牆前面那一格、往上接；人站在梯子那一格就爬得上更高的牆，沒有梯子爬不上", function()
	local LADDER, WALL = "island_nodes:ladder", "island_nodes:stone_wall"
	local g = T.flat(-250, -220, 20)
	local st = T.actor(g, { { name = LADDER, count = 2 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	-- 北邊第二格起一道四格高的長牆（人一步跨得上 2.3 公尺，四格爬不上）
	for dx = -18, 18 do
		for dy = 0, 3 do
			core.set_node(vector.offset(base, dx, dy, -2), { name = WALL })
		end
	end
	T.intent(st, { action = "walk", target = "北邊幾步" }, 120)
	T.check(st.obj:get_pos().y < base.y + 1, "沒有梯子上不了牆（y=" .. st.obj:get_pos().y .. "）")
	T.intent(st, { action = "walk", target = ("樹#%d,%d"):format(base.x, base.z) }, 60)
	T.eq(T.intent(st, { action = "place", target = "竹梯 北邊" }, 40), "把竹梯安好了", "第一架")
	T.eq(T.intent(st, { action = "place", target = "竹梯 北邊" }, 40), "把竹梯安好了", "第二架接在上面")
	T.eq(core.get_node(vector.offset(base, 0, 0, -1)).name, LADDER, "牆前面那一格是梯子")
	T.eq(core.get_node(vector.offset(base, 0, 1, -1)).name, LADDER, "上面接了一架")
	T.check(seen(st):find("一架竹梯", 1, true), "看得到梯子：" .. seen(st))
	-- 走過牆頭會從另一邊下去，所以記一路上到過多高
	local top = -math.huge
	island_actors.apply_intent(st, { action = "walk", target = "北邊幾步" })
	T.wait(function()
		top = math.max(top, st.obj:get_pos().y)
		return st.act.kind == "idle"
	end, 120, "走完")
	T.check(top > base.y + 3, "踩著兩架梯子上了四格高的牆（最高 y=" .. top .. "）")
	T.remove(st)
end)

case("遮雨與擋風照構件資料：木板牆擋風、在頭上遮雨；柱子、竹架、竹鷹架在頭上不遮雨；木門跟竹門一樣", function()
	local g = T.flat(-250, -180, 8)
	island_weather.force = { rate = 10, temp = 20, wind = 8 }
	for _, name in ipairs({ "island_nodes:wooden_post", "island_nodes:bamboo_fence", "island_nodes:bamboo_shelf",
		"island_nodes:scaffold", "island_nodes:table", "island_nodes:stove" }) do
		core.set_node(vector.offset(g, 0, 3, 0), { name = name })
		T.check(island_weather.env_at(g).rain > 0, "頭上是" .. core.registered_nodes[name].description .. "：照樣淋雨")
	end
	core.set_node(vector.offset(g, 0, 3, 0), { name = "island_nodes:plank_wall" })
	T.eq(island_weather.env_at(g).rain, 0, "頭上是木板牆：不淋雨")
	core.set_node(vector.offset(g, 0, 0, -1), { name = "island_nodes:plank_wall" })
	T.eq(island_weather.env_at(g).wind, 6, "北面一片木板牆：擋住一面")
	core.set_node(vector.offset(g, 1, 0, 0), { name = "island_nodes:plank_door" })
	T.eq(island_weather.env_at(g).wind, 4, "東面關著的木門：再擋一面")
	core.set_node(vector.offset(g, 1, 0, 0), { name = "island_nodes:plank_door_open" })
	T.eq(island_weather.env_at(g).wind, 6, "開著的木門不擋風")
	for _, name in ipairs({ "island_nodes:cabinet", "island_nodes:wooden_chest", "island_nodes:table", "island_nodes:scaffold" }) do
		core.set_node(vector.offset(g, -1, 0, 0), { name = name })
		T.eq(island_weather.env_at(g).wind, 6, core.registered_nodes[name].description .. "不擋風")
	end
	island_weather.force = nil
end)

case("草蓆、竹床：躺下睡時身邊有空的就睡到上面去，身體算到它暖的那幾度；草蓆整張拿得起來", function()
	local MAT = "island_nodes:straw_mat"
	local g = T.flat(-250, -150, 8)
	local st = T.actor(g, { { name = MAT, count = 1 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "place", target = "草蓆 東邊" }, 40), "把草蓆安好了", "草蓆鋪在東邊")
	local mat = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)
	T.eq(island_actors.bed_warm_at(st.obj:get_pos()), 0, "還沒躺上去")
	st.body.fatigue = 0.9
	island_actors.apply_intent(st, { action = "sleep" })
	T.wait(function()
		return st.act.kind == "sleep"
	end, 30, "躺下睡著")
	local p = st.obj:get_pos()
	T.check(math.abs(p.x - mat.x) < 0.6 and math.abs(p.z - mat.z) < 0.6, "睡在草蓆那一格（" .. core.pos_to_string(vector.round(p)) .. "）")
	T.eq(island_actors.bed_warm_at(p), core.registered_nodes[MAT]._bed.warm_c, "人躺的那一格暖幾度＝草蓆的資料")
	-- 第二個人：草蓆上有人了，原地躺下
	local other = T.actor(vector.offset(g, 0, 0, 2), {})
	other.body.fatigue = 0.9
	local op = other.obj:get_pos()
	island_actors.apply_intent(other, { action = "sleep" })
	T.wait(function()
		return other.act.kind == "sleep"
	end, 30, "第二個人睡著")
	T.check(vector.distance(other.obj:get_pos(), op) < 0.5, "草蓆有人：原地睡")
	T.remove(other)
	-- 叫醒、拿起草蓆
	st.act = { kind = "idle" }
	T.intent(st, { action = "walk", target = "西邊旁邊" }, 30)
	T.eq(T.intent(st, { action = "pick_up", target = "草蓆" }, 20), "把草蓆拿了起來", "草蓆整張拿起來")
	T.eq(T.count(st, MAT), 1, "草蓆回到身上")
	T.remove(st)
end)

case("火把、油燈：擺好再點；要火石或身邊有火；油燈要燈油；點著有光、不算火；燒完火把沒了、油燈還在；點著的拿不起來", function()
	local TORCH, LIT, LAMP, LAMP_LIT = "island_nodes:torch", "island_nodes:torch_lit", "island_nodes:oil_lamp", "island_nodes:oil_lamp_lit"
	local g = T.flat(-250, -110, 8)
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	local st = T.actor(g, { { name = TORCH, count = 1 }, { name = LAMP, count = 1 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "place", target = "火把 北邊" }, 40), "把火把安好了", "火把插在北邊")
	T.eq(T.intent(st, { action = "place", target = "油燈 東邊" }, 40), "把油燈安好了", "油燈擺在東邊")
	local me = vector.round(st.obj:get_pos())
	local tpos, lpos = vector.offset(me, 0, 0, -1), vector.offset(me, 1, 0, 0)
	T.eq(T.intent(st, { action = "start_fire", target = "火把" }, 20), "沒有火石，身邊也沒有燒著的火，點不了火把", "沒有火種")
	island_actors.add_to_held(st, "island_items:flint_steel", 1)
	T.eq(T.intent(st, { action = "start_fire", target = "火把" }, 60), "把火把點著了", "用火石點火把")
	T.eq(core.get_node(tpos).name, LIT, "火把燒著")
	T.check(core.registered_nodes[LIT].light_source > 0 and (core.registered_nodes[LIT].groups.fire or 0) == 0, "有光、不是火")
	T.check(seen(st):find("一支火把（北就在旁邊，燒著）", 1, true), "看得到火把燒著：" .. seen(st))
	T.eq(T.intent(st, { action = "pick_up", target = "火把" }, 20), "火把還燒著，拿不起來", "燒著的拿不起來")
	-- 油燈：沒有油點不了；有油、身邊有燒著的火把＝引火，不用火石
	st.held = {}
	T.eq(T.intent(st, { action = "start_fire", target = "油燈" }, 20), "油燈裡沒有油，身上也沒有燈油", "沒有燈油")
	island_actors.add_to_held(st, "island_items:peanut_oil", 1)
	T.eq(T.intent(st, { action = "start_fire", target = "油燈" }, 30), "把油燈點著了", "從火把引火點油燈")
	T.eq(core.get_node(lpos).name, LAMP_LIT, "油燈點著")
	T.eq(T.count(st, "island_items:peanut_oil"), 0, "用掉一份油")
	-- 火把燒一個小時就沒了；油燈一份油燒得久，還點著
	island_clock.advance(core.registered_nodes[TORCH]._burn_s + 60)
	T.wait(function()
		return core.get_node(tpos).name == "air"
	end, 20, "火把燒完")
	T.eq(core.get_node(lpos).name, LAMP_LIT, "油燈還點著")
	-- 露天下雨：油燈熄了、燈還在，裡面剩的油留著，再點不必添油
	island_weather.force = { rate = 5, temp = 20, wind = 0 }
	T.wait(function()
		return core.get_node(lpos).name == LAMP
	end, 20, "油燈被雨澆熄")
	island_weather.force = { rate = 0, temp = 20, wind = 0 }
	T.check(island_nodes.lamp_has_fuel(lpos), "燈裡還有油")
	island_actors.add_to_held(st, "island_items:flint_steel", 1)
	T.eq(T.intent(st, { action = "start_fire", target = "油燈" }, 60), "把油燈點著了", "不添油再點一次")
	-- 油燒完：變回沒點的燈，拿得起來
	island_clock.advance(core.registered_nodes[LAMP]._burn_s + 60)
	T.wait(function()
		return core.get_node(lpos).name == LAMP
	end, 20, "油燒完")
	T.check(not island_nodes.lamp_has_fuel(lpos), "燈裡沒油了")
	T.eq(T.intent(st, { action = "pick_up", target = "油燈" }, 20), "把油燈拿了起來", "沒點的油燈拿得起來")
	island_weather.force = nil
	T.remove(st)
end)

case("木牌：用刀刻字，刻了改不掉；走近看得到刻了什麼；沒刀、太長、沒寫字都照實講", function()
	local SIGN = "island_nodes:sign"
	local g = T.flat(-250, -70, 8)
	local st = T.actor(g, { { name = SIGN, count = 1 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "write", target = "水" }, 20), "身邊沒有立著的木牌", "還沒立")
	T.eq(T.intent(st, { action = "place", target = "木牌 北邊" }, 40), "把木牌安好了", "立木牌")
	T.check(seen(st):find("一塊木牌（北就在旁邊，上面沒有字）", 1, true), "看得到空白的木牌：" .. seen(st))
	T.eq(T.intent(st, { action = "write", target = "溪水要燒開" }, 20), "手上沒有刀或斧頭，刻不了字", "沒刀")
	island_actors.add_to_held(st, "island_items:knife", 1)
	T.eq(T.intent(st, { action = "write", target = "" }, 20), "沒說要刻什麼字", "沒寫字")
	T.eq(T.intent(st, { action = "write", target = ("字"):rep(21) }, 20), "一塊木牌刻不下這麼多字（最多 20 個字，這句有 21 個）", "太長")
	T.eq(T.intent(st, { action = "write", target = "溪水要燒開" }, 60), "在木牌上刻了「溪水要燒開」", "刻上去")
	T.check(seen(st):find("一塊木牌（北就在旁邊，上面刻著「溪水要燒開」）", 1, true), "看得到刻的字：" .. seen(st))
	T.eq(T.intent(st, { action = "write", target = "改" }, 20), "身邊的木牌已經刻了字，刻了就改不掉", "改不掉")
	-- 別人走近也看得到（字在世界裡，不在刻的人腦子裡）
	local other = T.actor(vector.offset(g, 1, 0, 1), {})
	T.sleep(1)
	T.check(seen(other):find("上面刻著「溪水要燒開」", 1, true), "別人也讀得到：" .. seen(other))
	T.remove(other)
	T.remove(st)
end)

case("木板與木作、木提桶：原木劈木板要斧頭；木板牆先做再放；木提桶裝 8 公升、提著走不灑；通則查得到", function()
	local g = T.flat(-250, -30, 8)
	local st = T.actor(g, { { name = "island_items:log", count = 2 }, { name = "island_items:rope", count = 2 },
		{ name = "island_items:rattan", count = 2 } }, { weight = 200 })
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "木板" }, 20), "沒有趁手的工具，做不了", "沒斧頭")
	island_actors.add_to_held(st, "island_items:axe", 1)
	T.eq(T.intent(st, { action = "craft", target = "木板" }, 120), "做好了：木板", "劈木板")
	T.eq(T.count(st, "island_items:plank"), 2, "一段原木兩片")
	T.eq(T.intent(st, { action = "craft", target = "木板" }, 120), "做好了：木板", "再劈一段")
	T.eq(T.intent(st, { action = "craft", target = "木提桶" }, 240), "做好了：木提桶", "木提桶")
	T.eq(T.count(st, "island_items:plank"), 2, "用掉兩片")
	T.eq(T.intent(st, { action = "craft", target = "木牌" }, 60), "做好了：木牌", "木牌")
	for _, zh in ipairs({ "木板牆", "竹梯", "竹鷹架", "籬笆門", "木門", "草蓆", "竹床", "木桌", "木凳", "旗", "木箱", "竹籃",
		"布袋", "竹架", "木櫃", "曬架", "火把", "油燈", "木牌", "木板", "木提桶", "花生油", "魚乾" }) do
		local txt = island_guide.lookup(zh)
		T.check(txt and txt:find(zh, 1, true), "通則查得到：" .. zh)
	end
	T.check(island_guide.lookup("竹籃"):find("整個拿得起來", 1, true), "通則講得出竹籃整個拿得起來")
	T.check(not island_guide.lookup("竹籃"):find("拆掉（pick_up）得回", 1, true), "整個拿得起來的不講拆")
	T.check(island_guide.lookup("木板牆"):find("拆掉（pick_up）得回木板×3；繩子收不回來", 1, true), "木板牆拆了得回什麼")
	T.remove(st)
end)
