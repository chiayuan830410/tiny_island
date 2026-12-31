-- 開局機制（SPEC §8、§9、§3.5.1、§4.2／D35）。全程不呼叫模型：出發前決定用假的回覆。

local case, T = island_selftest.case, island_selftest.T
-- 全島生成要好幾分鐘；平常的測試關掉它（只生成四個沙灘），要量時間時把測試設定打開
local PREGEN_WAIT = core.settings:get_bool("island_opening_pregen", true) and 1800 or 120

local function ground_items(pos, r)
	local out = {}
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local name = le.itemstring:match("^(%S+)")
			out[name] = (out[name] or 0) + (tonumber(le.itemstring:match("%s(%d+)$")) or 1)
		end
	end
	return out
end

case("出發前的清單：核對人數、男女、本行、年紀、名字、載重、白銀", function()
	local v = island_opening.validate
	local function base()
		return island_opening.default_plan("east")
	end
	local plan, errs = v(base())
	T.check(plan and not errs, "預設清單合格")
	T.eq(#plan.people, 10, "十個人")
	local kg, silver = island_opening.totals(plan.cargo)
	T.check(kg <= 3000 and silver <= 40, ("預設清單 %.1f 公斤、%.2f 兩"):format(kg, silver))
	core.log("action", ("[selftest] 　預設清單：%.1f 公斤、%.2f 兩"):format(kg, silver))

	local function bad(mutate, expect)
		local p = base()
		mutate(p)
		local ok, e = v(p)
		T.check(not ok, "應該不合：" .. expect)
		T.check(table.concat(e, "；"):find(expect, 1, true), "原因要講清楚「" .. expect .. "」：" .. table.concat(e, "；"))
	end
	bad(function(p) table.remove(p.people) end, "要 10 個人")
	bad(function(p) p.people[2].sex = "男" end, "女要 5 人")
	bad(function(p) p.people[1].skill = "打魚" end, "種田要 6 人")
	bad(function(p) p.people[1].skill = "獵人" end, "本行不在名單上")
	bad(function(p) p.people[3].age = 12 end, "年紀要是 16 到 50 的整數")
	bad(function(p) p.people[3].age = 20.5 end, "年紀要是 16 到 50 的整數")
	bad(function(p) p.people[4].name = p.people[5].name end, "名字重複")
	bad(function(p) p.people[4].name = "" end, "沒有名字")
	bad(function(p) p.cargo[1].count = 6000 end, "超過船的載重")
	bad(function(p) p.cargo = { { item = "神像", count = 41 } } end, "超過手上的白銀")
	bad(function(p) p.cargo[1].item = "火槍" end, "貨架上沒有這樣東西")
	bad(function(p) p.cargo[1].count = -5 end, "不小於零的整數")
	bad(function(p) p.cargo[2].item = p.cargo[1].item end, "重複列了兩次")
	T.check(not v({ people = "x" }), "格式整個不對也不會炸")
	T.check(not v(nil), "空的也不會炸")

	-- 給模型的輸入：只有名額、上限、貨架；沒有任何島上的事
	local input = core.write_json(island_opening.prepare_input({ "東西總重超過" }))
	T.check(input:find("貨架", 1, true) and input:find("3000", 1, true) and input:find("東西總重超過", 1, true), "輸入有貨架、上限、上次不合的原因")
	for _, word in ipairs({ "鹿", "溪", "雨", "颱風", "別的船", "四艘" }) do
		T.check(not input:find(word, 1, true), "輸入不該提到「" .. word .. "」")
	end
end)

case("試跑人數：每船三個人時不核對男女與本行名額，其餘照舊", function()
	island_opening.set_people(3)
	local ok, err = pcall(function()
		local plan, errs = island_opening.validate(island_opening.default_plan("west"))
		T.check(plan and not errs, "三人的預設清單合格")
		T.eq(#plan.people, 3, "三個人")
		local three = { people = {
			{ name = "甲", sex = "男", age = 30, skill = "打鐵", relation = "" },
			{ name = "乙", sex = "男", age = 22, skill = "打鐵", relation = "甲的弟弟" },
			{ name = "丙", sex = "男", age = 41, skill = "草藥", relation = "" },
		}, cargo = { { item = "米", count = 300 } } }
		T.check(island_opening.validate(three), "三個都是男的、兩個打鐵的也合格")
		three.people[3].age = 70
		T.check(not island_opening.validate(three), "年紀照樣要核對")
		three.people[3].age = 41
		three.cargo[1].count = 99999
		T.check(not island_opening.validate(three), "載重照樣要核對")
		three.cargo[1].count = 300
		three.people[4] = { name = "丁", sex = "女", age = 20, skill = "種田", relation = "" }
		local _, e = island_opening.validate(three)
		T.check(e and table.concat(e):find("要 3 個人", 1, true), "人數要對")
		local input = core.write_json(island_opening.prepare_input())
		T.check(input:find("不限", 1, true) and not input:find("本行名額", 1, true), "輸入不提名額：" .. input)
	end)
	island_opening.set_people(10)
	T.check(ok, tostring(err))
	T.check(not island_opening.validate({ people = {}, cargo = {} }), "改回十人後照十人核對")
end)

case("負重：拿得動多少拿多少、指名與數量、多的落在腳邊、放下指定數量", function()
	local p = T.flat(300, 160)
	local st = T.actor(p, {}, { weight = 58 }) -- 上限 29 公斤
	T.sleep(1)
	core.add_item(vector.offset(p, 2, 0.3, 0), "island_items:rice 1800")
	core.add_item(vector.offset(p, 0, 0.3, 2), "island_items:axe 4")
	core.add_item(vector.offset(p, -2, 0.3, 0), "island_items:log 3")
	T.sleep(1.5)
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("米（一斤裝）×1800", 1, true), "看得到一堆米和數量：" .. snap)

	T.eq(T.intent(st, { action = "pick_up", target = "斧頭 1" }), "撿起了地上的東西", "指名拿一把斧頭")
	T.eq(T.count(st, "island_items:axe"), 1, "只拿一把")
	T.eq(ground_items(p, 6)["island_items:axe"], 3, "地上還有三把")
	T.eq(T.count(st, "island_items:rice"), 0, "沒指名的米沒被順手拿走")

	T.eq(T.intent(st, { action = "pick_up", target = "米 10" }), "撿起了地上的東西", "拿十斤米")
	T.eq(T.count(st, "island_items:rice"), 10, "十斤")
	-- 現在身上 1.5＋6＝7.5 公斤；再拿米：拿得動 (29−7.5)/0.6＝35 斤
	T.eq(T.intent(st, { action = "pick_up", target = "米" }), "拿了拿得動的份量，其餘的還在地上", "拿到拿不動為止")
	T.eq(T.count(st, "island_items:rice"), 45, "共 45 斤")
	T.eq(ground_items(p, 6)["island_items:rice"], 1755, "地上的米一斤都沒憑空消失")
	T.check(island_actors.carried_kg(st) <= 29, "沒有超過體重的一半")
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("身上背的東西很重", 1, true), "身體覺得重")
	T.eq(T.intent(st, { action = "pick_up", target = "原木" }), "身上的東西已經重得拿不動了", "原木二十公斤，拿不動")

	T.eq(T.intent(st, { action = "put_down", target = "米 40" }), "放下了米（一斤裝）", "放下四十斤")
	T.eq(T.count(st, "island_items:rice"), 5, "身上剩五斤")
	T.eq(T.intent(st, { action = "pick_up", target = "原木" }), "拿了拿得動的份量，其餘的還在地上", "現在拿得動一根原木")
	T.eq(T.count(st, "island_items:log"), 1, "只拿得動一根")
	T.eq(ground_items(p, 6)["island_items:log"], 2, "另外兩根還在地上")

	-- 收成、砍樹這類直接入手的：超過的落在腳邊
	local before = ground_items(p, 6)["island_items:paddy"] or 0
	island_actors.add_to_held(st, "island_items:paddy", 100)
	local held = T.count(st, "island_items:paddy")
	T.check(held > 0 and held < 100, "只留下拿得動的（" .. held .. " 斤）")
	T.sleep(0.5)
	T.eq((ground_items(p, 6)["island_items:paddy"] or 0) - before, 100 - held, "多的落在腳邊，一斤不少")
	T.check(island_actors.snapshot(st)["剛剛"]:find("落在腳邊", 1, true), "他知道東西掉了")
	T.remove(st)
end)

case("上岸：十個人站在沙灘、船貨成堆、知道自己是誰和同船的人、不認得別船的人", function()
	local ship, other = island_opening.SHIPS[1], island_opening.SHIPS[4]
	T.ground(ship.x, ship.z)
	T.ground(other.x, other.z)
	local plan = island_opening.validate(island_opening.default_plan(ship.id))
	plan.people[1].relation = "陳石的哥哥"
	local landed, err = island_opening.land(ship, plan, nil)
	T.check(landed, "上岸：" .. tostring(err))
	T.eq(#landed, 10, "十個人")
	T.sleep(2)
	local me = landed[1]
	local pos = me.obj:get_pos()
	T.check(pos.y > 0.5 and not me.in_water, "站在岸上，不在水裡")
	T.eq(#me.held, 0, "身上什麼都沒有")
	T.eq(me.body.weight, 58, "男 58 公斤")
	T.eq(landed[2].body.weight, 50, "女 50 公斤")
	T.check(not me.brain, "自動測試不接大腦")

	local piles = ground_items(pos, 20)
	for _, c in ipairs(plan.cargo) do
		T.eq(piles[c.good.item], c.count, "沙灘上有 " .. c.good.zh .. "×" .. c.count)
	end

	-- 前面的案例已經把時鐘撥過好幾年；年紀＝上船時的 27 歲＋登島後過了幾年
	local age = 27 + island_clock.years_since_landing()
	local snap = island_actors.snapshot(me)
	local self_txt = table.concat(snap["自己"], "｜")
	T.check(self_txt:find("林阿水，男，" .. age .. " 歲，種田的", 1, true), "自己：" .. self_txt)
	T.check(self_txt:find("陳石的哥哥", 1, true), "出發前的關係原文照給")
	T.check(self_txt:find("同船來的人：陳石（種田的）", 1, true), "同船的人和本行：" .. self_txt)
	T.check(self_txt:find("鄭火（打鐵的）", 1, true) and not self_txt:find("林阿水（", 1, true), "名單不含自己")
	T.eq(snap["剛剛"], "船靠了岸，剛踏上這座島的沙灘；船上的東西都卸在身邊的沙灘上", "第一句剛剛")
	local seen = table.concat(snap["看到"], "｜")
	T.check(seen:find("陳石（", 1, true), "認得同船的人：" .. seen)
	for _, word in ipairs({ "東船", "east", "族", "隊" }) do
		T.check(not core.write_json(snap):find(word, 1, true), "快照不該有船或族的標籤「" .. word .. "」")
	end

	-- 另一艘船的人走到面前：是陌生人
	local stranger = island_opening.land(other, island_opening.validate(island_opening.default_plan(other.id)), nil)[1]
	stranger.obj:set_pos(vector.offset(pos, 3, 0.5, 0))
	T.sleep(1)
	seen = table.concat(island_actors.snapshot(me)["看到"], "｜")
	T.check(seen:find("一個陌生人", 1, true) and not seen:find(stranger.name, 1, true), "別船的人是陌生人：" .. seen)

	-- 第一年過完，年紀長一歲
	island_clock.advance(365 * 86400)
	T.check(table.concat(island_actors.snapshot(me)["自己"], "｜"):find((age + 1) .. " 歲", 1, true), "過了一年長一歲")
	island_opening._test_landed = landed
end)

case("存檔接續：人的身體、身上的東西、記憶、認識的人原樣放回；做到一半的事不保留", function()
	local st = island_opening._test_landed[3]
	st.held = { { name = "island_items:rice", count = 7 }, { name = "island_items:axe", count = 1 } }
	island_actors.remember(st, "溪在西邊")
	st.body.water_deficit = 1.25
	st.wake = "剛喝了水"
	island_actors.apply_intent(st, { action = "rest" })
	local rec = core.deserialize(core.serialize(island_actors.record(st)))
	T.check(rec and not rec.act and not rec.obj, "進行中的動作與實體不進存檔")
	local id, pos = st.id, vector.round(st.obj:get_pos())
	island_actors.despawn(st)
	island_actors.forget(id)

	local back = island_actors.restore(rec)
	T.check(back, "放回去")
	T.eq(back.id, id, "編號不變（別人是用編號記得他的）")
	T.eq(back.name, st.name, "名字")
	T.check(vector.distance(back.obj:get_pos(), pos) < 1.5, "原地")
	T.eq(T.count(back, "island_items:rice"), 7, "米還在")
	T.eq(back.body.water_deficit, 1.25, "身體狀態")
	T.eq(back.memory[#back.memory], "溪在西邊", "記憶")
	T.eq(back.sex, st.sex, "性別")
	T.eq(back.skill, st.skill, "本行")
	T.eq(back.ship, st.ship, "哪艘船")
	T.eq(back.act.kind, "idle", "站著，等重新想")
	local mate = island_opening._test_landed[1]
	T.eq(back.known[mate.id], mate.name, "還認得同船的人")
	T.eq(mate.known[back.id], back.name, "同船的人也還認得他")
	T.check(table.concat(island_actors.snapshot(back)["自己"], "｜"):find(back.name, 1, true), "自己欄還在")

	-- 死人不進存檔
	island_actors.die(back, "測試")
	T.eq(island_actors.record(back), nil, "死了的人不存")
end)

case("世界暫停：時間、身體、動作全部停住；恢復後接著走", function()
	local p = T.flat(300, 200)
	local st = T.actor(p, {})
	T.sleep(1)
	island_actors.apply_intent(st, { action = "rest" })
	island_speed.pause("測試", "test")
	local t0, thirst0, left0 = island_clock.now(), st.body.water_deficit, st.act.left
	T.sleep(3)
	T.eq(island_clock.now(), t0, "模擬時鐘沒走")
	T.eq(st.body.water_deficit, thirst0, "身體沒有變渴")
	T.eq(st.act.left, left0, "手上的事沒有進展")
	T.eq(core.settings:get("time_speed"), "0", "日夜停住")
	island_speed.resume()
	T.sleep(2)
	T.check(island_clock.now() > t0, "恢復後時鐘繼續走")
	T.check(st.body.water_deficit > thirst0, "身體繼續變渴")
	T.check(tonumber(core.settings:get("time_speed")) > 0, "日夜恢復")
	T.remove(st)
end)

case("大腦回應的分類：成了／那個人稍後再問／整個世界暫停；禁用模型", function()
	local c = island_brain.classify
	local function kind(res)
		return (c(res))
	end
	T.eq(kind({ succeeded = true, code = 200, data = '{"intent":{"action":"rest"}}' }), "ok", "200")
	T.eq(kind({ succeeded = true, code = 422, data = '{"error":"x","kind":"bad_output"}' }), "retry", "格式不對只重問")
	T.eq(kind({ succeeded = true, code = 429, data = '{"error":"到每日上限","kind":"daily_cap"}' }), "pause", "上限")
	T.eq(kind({ succeeded = true, code = 503, data = '{"error":"rate limit","kind":"model_error"}' }), "pause", "限流")
	T.eq(kind({ succeeded = false, code = 0, data = "" }), "pause", "連不上")
	local _, why = c({ succeeded = true, code = 429, data = '{"error":"到每日上限"}' })
	T.eq(why, "到每日上限", "暫停的原因照服務說的")
	T.check(island_brain.model_allowed("claude-haiku-5-5"), "haiku 可以")
	T.check(not island_brain.model_allowed("claude-fable-5-2"), "fable 不行")
	T.check(not island_brain.model_allowed("Claude-Mythos-5"), "mythos 不行")
	local dummy = { }
	T.check(not island_brain.enable(dummy, "claude-fable-5-2") and not dummy.brain, "不會把禁用模型接到角色上")
end)

case("開局流程：四族各問一次、不合重問、再不合用預設、叫不到模型就中止不上岸", function()
	local real = island_brain.prepare
	local asked, mode = {}, "down"
	island_brain.prepare = function(model, ship, input, cb)
		asked[ship] = (asked[ship] or 0) + 1
		local again = input["上一次的清單哪裡不合"]
		core.after(0.2, function()
			if mode == "down" then
				return cb(nil, "今天已經到每日上限")
			end
			local plan = island_opening.default_plan(ship)
			if ship == "west" then
				plan.cargo[1].count = 99999 -- 兩次都超重
			elseif ship == "south" and not again then
				plan.people[1].age = 99 -- 第一次不合，第二次改好
			elseif ship == "north" then
				plan.cargo = { { item = "米", count = 500 }, { item = "斧頭", count = 10 } }
			end
			cb(plan)
		end)
	end
	-- 清掉前面案例放在沙灘上的人
	for _, st in pairs(island_actors.all()) do
		if st.ship and not st.dead then
			island_actors.despawn(st)
			island_actors.forget(st.id)
		end
	end

	-- 前面的案例在東灘、北灘留了貨；下面只看這次開局多出來的
	local NORTH, WEST = { x = 0, y = 2, z = 445 }, { x = -445, y = 2, z = 0 }
	T.ground(NORTH.x, NORTH.z)
	T.ground(WEST.x, WEST.z)
	local north0, west0 = ground_items(NORTH, 25), ground_items(WEST, 25)
	local function added(now, before, item)
		return (now[item] or 0) - (before[item] or 0)
	end

	local ok, msg = island_opening.start()
	T.check(ok, "開始：" .. tostring(msg))
	T.wait(function() return island_opening.state() == "" end, PREGEN_WAIT, "叫不到模型：開局中止")
	local n = 0
	for _, st in pairs(island_actors.all()) do
		n = n + ((st.ship and not st.dead) and 1 or 0)
	end
	T.eq(n, 0, "中止時沒有任何人上岸")

	mode, asked = "up", {}
	T.check(island_opening.start(), "排除後可以再開")
	T.wait(function() return island_opening.state() == "done" end, PREGEN_WAIT, "開局完成")
	T.eq(asked.east, 1, "東船問一次")
	T.eq(asked.west, 2, "西船問兩次")
	T.eq(asked.south, 2, "南船問兩次")
	T.eq(asked.north, 1, "北船問一次")
	local by_ship = {}
	for _, st in pairs(island_actors.all()) do
		if st.ship and not st.dead then
			by_ship[st.ship] = (by_ship[st.ship] or 0) + 1
			T.eq(st.brain, "claude-haiku-5-5", "接上預設模型")
			st.brain = nil -- 測試不真的呼叫
		end
	end
	for _, ship in ipairs(island_opening.SHIPS) do
		T.eq(by_ship[ship.id], island_opening.PEOPLE, ship.zh .. " 的人都上岸了")
	end
	T.sleep(2)
	local north, west = ground_items(NORTH, 25), ground_items(WEST, 25)
	T.eq(added(north, north0, "island_items:rice"), 500, "北船照自己的清單：米 500")
	T.eq(added(north, north0, "island_items:axe"), 10, "北船：斧頭 10")
	T.eq(added(north, north0, "island_items:hoe"), 0, "北船沒帶鋤頭就是沒有")
	T.eq(added(west, west0, "island_items:rice"), 1800, "西船兩次不合：用預設清單")
	T.eq(island_clock.day(), 0, "登島是第 0 天")
	T.check(math.abs(island_clock.hour() - 0.24 * 24) < 1, "清晨")
	local again, why = island_opening.start()
	T.check(not again and why:find("已經開過局", 1, true), "一個世界只能開一次")
	island_brain.prepare = real
end)
