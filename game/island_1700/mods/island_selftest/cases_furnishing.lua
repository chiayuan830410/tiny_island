-- 建造第三批（SPEC §4.5 構件總表；§3.5.1 存放、照明；§4.1 床；§4.3 刻字）

local case, T = island_selftest.case, island_selftest.T
local H = dofile(core.get_modpath("island_selftest") .. "/helpers_actions.lua") -- 用物品 id、那一格查編號，照配方寫 with

local function seen(st)
	return T.bare(island_actors.snapshot(st)["看到"]) -- 只看講了什麼，不看編號與座標
end
local function north_of(st)
	return vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
end
-- 安一個構件（D70）：target＝身上那個構件那一行、at＝擺在哪一格
local function put(st, item, pos, timeout)
	return T.act(st, { action = "place", target = H.no(st, item), at = H.at(pos) }, timeout or 40)
end
-- 「把竹籃安好了，在 (x, y, z)，是 [n]」
local function placed(w, zh, pos)
	return w == "把" .. zh .. "安好了，在 " .. H.at(pos) .. "，是 " .. (w:match("%[%d+%]$") or "?")
end

case("存放：竹籃擺出來放得進、拿得出東西；走近看得到裡面；放得下多重有限；空的整個拿得起來", function()
	local BASKET = "island_nodes:basket"
	local g = T.flat(-250, -350, 8)
	local st = T.actor(g, { { name = BASKET, count = 1 }, { name = "island_items:rice", count = 5 },
		{ name = "island_items:log", count = 2 } }, { weight = 200 })
	T.sleep(1)
	local bpos = north_of(st)
	T.check(placed(put(st, BASKET, bpos), "竹籃", bpos), "竹籃擺在北邊：" .. tostring(st.wake))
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
	T.check(placed(put(st, "island_nodes:bamboo_shelf", north_of(st)), "竹架", north_of(st)), "竹架擺在北邊：" .. tostring(st.wake))
	T.eq(T.intent(st, { action = "put_down", target = "米 竹架" }, 20), "把米（一斤裝）放到了竹架上", "架子是放在上面")
	T.check(seen(st):find("一座竹架（北就在旁邊，上面有：米（一斤裝）×2）", 1, true), "看得到架上的米：" .. seen(st))
	T.eq(T.intent(st, { action = "pick_up", target = "竹架上的米 1" }, 20), "從竹架上拿了米（一斤裝） 1 個", "從架上拿")
	T.eq(T.intent(st, { action = "pick_up", target = "竹架" }, 40), "把竹架拆了下來，得回竹竿×4；繩子收不回來", "拆架子")
	T.intent(st, { action = "pick_up", target = "米" }, 20)
	T.eq(T.count(st, "island_items:rice"), 2, "架上那一斤落在地上、撿得回來")
	-- 木櫃：36 公斤背不動，就地做在 at 寫的那一格；沒寫哪一格（R1）、那一格太遠（R5）、那一格有東西（R12）都不做、材料不扣
	local east = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)
	T.eq(H.craft(st, "cabinet"), "沒寫做在哪一格，什麼也沒做", "沒寫 at")
	T.check(H.craft(st, "cabinet", { at = vector.offset(east, 8, 0, 0) }):find("伸手搆不到，什麼也沒做$"), "那一格太遠：" .. tostring(st.wake))
	local ground = vector.offset(east, 0, -1, 0)
	T.check(H.craft(st, "cabinet", { at = ground }):find("^" .. H.at(ground):gsub("%p", "%%%0") .. " 那一格有.+，什麼也沒做$"),
		"那一格有東西：不換一格、不往上疊：" .. tostring(st.wake))
	T.eq(T.count(st, "island_items:plank"), 6, "三次都沒做，木板沒動")
	local made = H.craft(st, "cabinet", { at = east })
	T.check(made:find("^做好了：木櫃，立在 " .. H.at(east):gsub("%p", "%%%0") .. "，是 %[%d+%]$"), "木櫃就地做：" .. made)
	T.eq(core.get_node(east).name, "island_nodes:cabinet", "東邊那一格是木櫃")
	T.remove(st)
end)

-- 曬魚曬肉：只有食物那一套（cases_production「放著等的加工」），這裡原本的「放到曬架上曬」案例在整合時拿掉

case("籬笆門：關著跟竹籬一樣擋得住豬、開著走得過；回報叫它籬笆門；不擋風", function()
	local GATE, OPEN = "island_nodes:fence_gate", "island_nodes:fence_gate_open"
	local g = T.flat(-250, -260, 10)
	local st = T.actor(g, { { name = GATE, count = 1 } })
	T.sleep(1)
	local gate = north_of(st)
	T.check(placed(put(st, GATE, gate), "籬笆門", gate), "籬笆門立在北邊：" .. tostring(st.wake))
	T.check(seen(st):find("一扇籬笆門（北就在旁邊，關著）", 1, true), "看得到關著：" .. seen(st))
	island_weather.force = { rate = 0, temp = 20, wind = 8 }
	T.eq(island_weather.env_at(vector.round(st.obj:get_pos())).wind, 8, "籬笆門不擋風")
	island_weather.force = nil
	T.eq(T.act(st, { action = "open", target = H.cell(st, gate) }, 20), "把籬笆門打開了", "開")
	T.eq(core.get_node(gate).name, OPEN, "開著")
	T.eq(T.act(st, { action = "open", target = H.cell(st, gate) }, 20), H.cell(st, gate) .. " 籬笆門本來就開著", "再開一次")
	T.eq(T.act(st, { action = "close", target = H.cell(st, gate) }, 20), "把籬笆門關上了", "關")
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
	-- 走路的規則本身（island_move）：朝北直走，沒有梯子在牆前就被擋住
	local feet = st.obj:get_pos()
	local beyond = vector.offset(base, 0, 0, -6)
	local _, _, status = island_move.advance(feet, beyond.x, beyond.z, 50, island_actors.BODY)
	T.check(status ~= "arrived", "沒有梯子上不了牆（直走的結果：" .. tostring(status) .. "）")
	local low, high = vector.offset(base, 0, 0, -1), vector.offset(base, 0, 1, -1)
	T.check(placed(put(st, LADDER, low), "竹梯", low), "第一架：" .. tostring(st.wake))
	-- 同一格再擺一次：那一格有東西＝照實講，世界不替他往上疊（R12）
	T.eq(put(st, LADDER, low), H.at(low) .. " 那一格有竹梯，沒擺", "同一格不往上疊")
	T.eq(T.count(st, LADDER), 1, "第二架還在身上")
	T.check(placed(put(st, LADDER, high), "竹梯", high), "第二架寫上面那一格：" .. tostring(st.wake))
	T.eq(core.get_node(vector.offset(base, 0, 0, -1)).name, LADDER, "牆前面那一格是梯子")
	T.eq(core.get_node(vector.offset(base, 0, 1, -1)).name, LADDER, "上面接了一架")
	T.check(seen(st):find("一架竹梯", 1, true), "看得到梯子：" .. seen(st))
	-- 有了梯子：直走過得去，一路上最大的一步往上是四格牆的高度
	local _, _, status2, _, up = island_move.advance(feet, beyond.x, beyond.z, 50, island_actors.BODY)
	T.eq(status2, "arrived", "踩著兩架梯子直走過得了四格高的牆")
	T.check(up > 3.5, ("爬上牆頭的那一步往上 %.1f 公尺"):format(up))
	-- 角色說「北邊幾步」真的從梯子爬過牆頭，不是繞到牆的盡頭（牆往兩邊各伸 18 m）。
	-- 不拿「一路上到過多高」來量：1 倍速一個伺服器步就走完這 6 m，取樣只看得到走完的那一點
	island_actors.apply_intent(st, { action = "walk", target = "北邊幾步" })
	T.eq(#st.path, 1, "直線走過去，沒有繞路")
	T.wait(function() return st.act.kind == "idle" end, 120, "走完")
	local endp = st.obj:get_pos()
	T.check(endp.z < base.z - 2.5 and math.abs(endp.x - base.x) < 1,
		("翻過牆到了牆的另一邊（停在 %s）"):format(core.pos_to_string(vector.round(endp))))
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

case("草蓆、竹床：睡覺寫了那張空著的草蓆就睡到上面去，身體算到它暖的那幾度；有人躺著、不在手邊照實講；沒寫＝原地睡；草蓆整張拿得起來", function()
	local MAT = "island_nodes:straw_mat"
	local g = T.flat(-250, -150, 8)
	local st = T.actor(g, { { name = MAT, count = 1 } })
	T.sleep(1)
	local mat = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)
	T.check(placed(put(st, MAT, mat), "草蓆", mat), "草蓆鋪在東邊：" .. tostring(st.wake))
	T.eq(island_actors.bed_warm_at(st.obj:get_pos()), 0, "還沒躺上去")
	st.body.fatigue = 0.9
	-- 寫了名字（R2）：沒躺下
	T.eq(T.intent(st, { action = "sleep", target = "草蓆" }, 20), "對象寫的是「草蓆」，沒有編號，沒躺下", "寫了名字")
	T.eq(st.act.kind, "idle", "沒睡")
	island_actors.apply_intent(st, { action = "sleep", target = H.cell(st, mat) })
	T.wait(function()
		return st.act.kind == "sleep"
	end, 30, "躺下睡著")
	local p = st.obj:get_pos()
	T.check(math.abs(p.x - mat.x) < 0.6 and math.abs(p.z - mat.z) < 0.6, "睡在草蓆那一格（" .. core.pos_to_string(vector.round(p)) .. "）")
	T.eq(island_actors.bed_warm_at(p), core.registered_nodes[MAT]._bed.warm_c, "人躺的那一格暖幾度＝草蓆的資料")
	-- 第二個人：草蓆在幾步外＝回報它在哪、不走過去（R5）；走近了，草蓆上有人＝照實講；沒寫對象＝原地躺下（世界不替他找床）
	local other = T.actor(vector.offset(g, -4, 0, 0), {})
	other.body.fatigue = 0.9
	local far = T.act(other, { action = "sleep", target = H.cell(other, mat) }, 20)
	T.check(far:find("草蓆在東 5 公尺外", 1, true) and far:find("伸手搆不到，沒躺下$"), "草蓆不在手邊：" .. far)
	other.obj:set_pos(vector.offset(g, 0, 0, 2))
	T.sleep(1)
	T.eq(T.act(other, { action = "sleep", target = H.cell(other, mat) }, 20), H.cell(other, mat) .. " 草蓆上已經有人躺著，沒躺下", "草蓆有人")
	T.eq(other.act.kind, "idle", "沒睡")
	local op = other.obj:get_pos()
	island_actors.apply_intent(other, { action = "sleep" })
	T.wait(function()
		return other.act.kind == "sleep"
	end, 30, "第二個人睡著")
	T.check(vector.distance(other.obj:get_pos(), op) < 0.5, "沒寫對象：原地睡")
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
	local me = vector.round(st.obj:get_pos())
	local tpos, lpos = vector.offset(me, 0, 0, -1), vector.offset(me, 1, 0, 0)
	T.check(placed(put(st, TORCH, tpos), "火把", tpos), "火把插在北邊：" .. tostring(st.wake))
	T.check(placed(put(st, LAMP, lpos), "油燈", lpos), "油燈擺在東邊：" .. tostring(st.wake))
	-- 點燈（D70）：target＝那支火把、那盞燈的編號，with＝取火的東西（燈裡沒油再加燈油）
	local FLINT, OIL = "island_items:flint_steel", "island_items:peanut_oil"
	T.eq(T.act(st, { action = "start_fire", target = H.cell(st, tpos) }, 20), "with 沒寫取火的東西，沒生火", "沒有火種")
	island_actors.add_to_held(st, FLINT, 1)
	T.eq(T.intent(st, { action = "start_fire", target = "火把", with = H.no(st, FLINT) }, 20),
		"對象寫的是「火把」，沒有編號，沒生火", "寫了名字（R2）")
	T.check(T.act(st, { action = "start_fire", target = H.cell(st, tpos) }, 20):find("^with 沒寫取火的東西；身上的取火的東西有 %[%d+%] 火石"),
		"沒寫用什麼點：列出身上的，不替他用（R9）：" .. tostring(st.wake))
	T.eq(core.get_node(tpos).name, TORCH, "火把還沒點")
	T.eq(T.act(st, { action = "start_fire", target = H.cell(st, tpos), with = H.no(st, FLINT) }, 60), "把火把點著了", "用火石點火把")
	T.eq(core.get_node(tpos).name, LIT, "火把燒著")
	T.check(core.registered_nodes[LIT].light_source > 0 and (core.registered_nodes[LIT].groups.fire or 0) == 0, "有光、不是火")
	T.check(seen(st):find("一支火把（北就在旁邊，燒著）", 1, true), "看得到火把燒著：" .. seen(st))
	T.eq(T.intent(st, { action = "pick_up", target = "火把" }, 20), "火把還燒著，拿不起來", "燒著的拿不起來")
	-- 油燈：沒有油點不了；有油、身邊有燒著的火把＝引火，不用火石
	st.held = {}
	T.eq(T.act(st, { action = "start_fire", target = H.cell(st, lpos), with = H.cell(st, tpos) }, 20), "with 沒寫燈油，沒生火", "沒有燈油")
	island_actors.add_to_held(st, OIL, 1)
	-- 身上有燈油、沒寫：列出來，不替他添（R9）
	T.check(T.act(st, { action = "start_fire", target = H.cell(st, lpos), with = H.cell(st, tpos) }, 20)
		:find("^with 沒寫燈油；身上的燈油有 %[%d+%] "), "燈油沒寫：" .. tostring(st.wake))
	T.eq(T.count(st, OIL), 1, "油沒動")
	T.eq(T.act(st, { action = "start_fire", target = H.cell(st, lpos), with = H.cell(st, tpos) .. " " .. H.no(st, OIL) }, 30),
		"把油燈點著了", "從火把引火點油燈")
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
	island_actors.add_to_held(st, FLINT, 1)
	T.eq(T.act(st, { action = "start_fire", target = H.cell(st, lpos), with = H.no(st, FLINT) }, 60), "把油燈點著了", "不添油再點一次")
	T.eq(T.act(st, { action = "start_fire", target = H.cell(st, lpos), with = H.no(st, FLINT) }, 60),
		H.cell(st, lpos) .. " 油燈已經點著了，沒生火", "點著的再點：照實講")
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

case("木牌：寫哪一塊木牌、用哪一把刀、刻什麼字；刻了改不掉；走近看得到刻了什麼；沒寫木牌、沒寫刀、太長、沒寫字、不在手邊都照實講", function()
	local SIGN = "island_nodes:sign"
	local g = T.flat(-250, -70, 8)
	local st = T.actor(g, { { name = SIGN, count = 1 } })
	T.sleep(1)
	-- 刻字（D70）：target＝那塊木牌、with＝刀或斧頭那一行、text＝要刻的字
	local KNIFE = "island_items:knife"
	local spos = north_of(st)
	T.eq(T.intent(st, { action = "write", text = "水" }, 20), "沒寫要刻哪一塊木牌，沒刻", "沒寫木牌（R1）")
	T.eq(T.intent(st, { action = "write", target = "木牌", text = "水" }, 20), "對象寫的是「木牌」，沒有編號，沒刻", "寫了名字（R2）")
	T.check(placed(put(st, SIGN, spos), "木牌", spos), "立木牌：" .. tostring(st.wake))
	T.check(seen(st):find("一塊木牌（北就在旁邊，上面沒有字）", 1, true), "看得到空白的木牌：" .. seen(st))
	local function write(text, with)
		return T.act(st, { action = "write", target = H.cell(st, spos), with = with, text = text }, 60)
	end
	local sign = H.cell(st, spos)
	T.eq(write("溪水要燒開"), "with 沒寫刀或斧頭，沒刻", "沒刀")
	island_actors.add_to_held(st, KNIFE, 1)
	local knife = H.no(st, KNIFE)
	T.eq(write("溪水要燒開"), "with 沒寫刀或斧頭；身上的刀或斧頭有 " .. knife .. " 刀，沒刻", "沒寫刀：列出身上的，不替他用（R9）")
	T.eq(write("", knife), "沒寫要刻什麼字，沒刻", "沒寫字")
	T.eq(write(("字"):rep(21), knife), sign .. " 木牌刻不下這麼多字（最多 20 個字，這句有 21 個），沒刻", "太長")
	-- 木牌不在手邊（R5）：回報它在哪，不走過去
	local here = st.obj:get_pos()
	st.obj:set_pos(vector.offset(here, 0, 0, 5))
	T.sleep(1)
	T.check(write("溪水要燒開", knife):find("木牌在北 6 公尺外", 1, true) and st.wake:find("伸手搆不到，沒刻$"), "木牌在幾步外：" .. tostring(st.wake))
	T.eq(core.get_meta(spos):get_string("text"), "", "一個字都沒刻")
	st.obj:set_pos(here)
	T.sleep(1)
	T.eq(write("溪水要燒開", knife), "在木牌上刻了「溪水要燒開」", "刻上去")
	T.check(seen(st):find("一塊木牌（北就在旁邊，上面刻著「溪水要燒開」）", 1, true), "看得到刻的字：" .. seen(st))
	T.check(write("改", H.no(st, KNIFE)):find("木牌已經刻了字，刻了就改不掉，沒刻$"), "改不掉：" .. tostring(st.wake))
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
	T.check(H.craft(st, "plank"):find("^with 沒寫斧") and st.wake:find("，什麼也沒做$"), "沒斧頭：with 少了工具（R9）：" .. tostring(st.wake))
	T.eq(T.count(st, "island_items:log"), 2, "原木沒動")
	island_actors.add_to_held(st, "island_items:axe", 1)
	-- 沒寫做哪一條（R1）、寫了名字（R2）、做法編號不存在（R13）：什麼也沒做
	T.eq(T.intent(st, { action = "craft" }, 20), "沒寫要做哪一條做法，什麼也沒做", "沒寫做法")
	T.eq(T.intent(st, { action = "craft", target = "木板" }, 20), "對象寫的是「木板」，沒有做法編號，什麼也沒做", "寫了名字")
	T.eq(T.intent(st, { action = "craft", target = "做#99999" }, 20), "通則裡沒有「做#99999」這個做法，什麼也沒做", "沒有這個號")
	T.eq(T.count(st, "island_items:log"), 2, "原木沒動")
	T.eq(H.craft(st, "plank"), "做好了：木板", "劈木板")
	T.eq(T.count(st, "island_items:plank"), 2, "一段原木兩片")
	T.eq(H.craft(st, "plank"), "做好了：木板", "再劈一段")
	T.eq(H.craft(st, "wooden_bucket", { timeout = 240 }), "做好了：木提桶", "木提桶")
	T.eq(T.count(st, "island_items:plank"), 2, "用掉兩片")
	T.eq(H.craft(st, "sign"), "做好了：木牌", "木牌")
	for _, zh in ipairs({ "木板牆", "竹梯", "竹鷹架", "籬笆門", "木門", "草蓆", "竹床", "木桌", "木凳", "旗", "木箱", "竹籃",
		"布袋", "竹架", "木櫃", "火把", "油燈", "木牌", "木板", "木提桶", "花生油" }) do
		local txt = island_guide.lookup(zh)
		T.check(txt and txt:find(zh, 1, true), "通則查得到：" .. zh)
	end
	T.check(island_guide.lookup("竹籃"):find("整個拿得起來", 1, true), "通則講得出竹籃整個拿得起來")
	-- 通則的拆除句子講拆多久、得回什麼（SPEC §4.5「拆除得回」：D62 之後一律帶工時，跟 cases_building 的竹牆同一句型）
	T.check(not island_guide.lookup("竹籃"):find("拆掉（pick_up）", 1, true), "整個拿得起來的不講拆")
	T.check(island_guide.lookup("木板牆"):find("拆掉（pick_up）約要 30 分鐘，得回木板×3；繩子收不回來", 1, true), "木板牆拆了得回什麼")
	T.remove(st)
end)
