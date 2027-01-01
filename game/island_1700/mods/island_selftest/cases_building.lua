-- 建造（SPEC §4.5／D31）與意圖落地的共通規則。

local case, T = island_selftest.case, island_selftest.T

local WALL, ROOF = "island_nodes:bamboo_wall", "island_nodes:bamboo_roof"

case("建造：方位以對象欄為準、往上疊、沒支撐擺不住、可拆回", function()
	local p = T.flat(330, 40)
	local st = T.actor(p, { { name = WALL, count = 3 }, { name = ROOF, count = 1 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local north = { x = base.x, y = base.y, z = base.z - 1 }
	local east = { x = base.x + 1, y = base.y, z = base.z }

	-- 理由欄提到別的方位，不能把牆帶到那邊去
	local w = T.intent(st, { action = "place", target = "竹牆 北邊", reason = "東邊和西邊等一下再放" })
	T.eq(w, "把竹牆安好了", "第一面牆")
	T.eq(core.get_node(north).name, WALL, "北邊那格是竹牆")
	T.eq(core.get_node(east).name, "air", "東邊那格還是空的")

	T.intent(st, { action = "place", target = "竹牆 北邊" })
	T.eq(core.get_node(vector.offset(north, 0, 1, 0)).name, WALL, "第二面牆疊在上面")

	-- 頭頂那格旁邊沒有同高的構件：沒有支撐
	w = T.intent(st, { action = "place", target = "竹頂 上面" })
	T.eq(w, "那裡沒有支撐，擺不住", "懸空的頂擺不住")
	T.eq(T.count(st, ROOF), 1, "竹頂還在手上")

	T.intent(st, { action = "place", target = "竹牆 北邊" })
	w = T.intent(st, { action = "place", target = "竹頂 上面" })
	T.eq(w, "把竹頂安好了", "旁邊有牆撐著就擺得住")
	T.eq(core.get_node(vector.offset(base, 0, 2, 0)).name, ROOF, "頭頂是竹頂")

	-- 感知：看得到構件，而且最近的排前面
	local snap = island_actors.snapshot(st)
	local txt = table.concat(snap["看到"], "｜")
	T.check(txt:find("竹牆", 1, true) and txt:find("竹頂", 1, true), "快照看得到牆和頂：" .. txt)

	-- 拆回
	T.intent(st, { action = "pick_up", target = "竹頂" })
	T.eq(T.count(st, ROOF), 1, "竹頂拆回手上")
	T.eq(core.get_node(vector.offset(base, 0, 2, 0)).name, "air", "頭頂空了")
	T.remove(st)
end)

case("意圖：同一件立刻失敗的事連做第三次起要多花時間", function()
	local p = T.flat(330, 60)
	local st = T.actor(p, {})
	T.sleep(1)
	island_actors.apply_intent(st, { action = "place", target = "竹牆 北邊" })
	T.eq(st.act.kind, "idle", "第一次：立刻知道做不成")
	island_actors.apply_intent(st, { action = "place", target = "竹牆 北邊" })
	T.eq(st.act.kind, "idle", "第二次：立刻知道做不成")
	island_actors.apply_intent(st, { action = "place", target = "竹牆 北邊" })
	T.eq(st.act.kind, "busy", "第三次：要耗一段時間")
	T.wait(function() return st.act.kind == "idle" end, 30, "耗完")
	T.eq(st.wake, "手上沒有能擺出來的那樣東西", "耗完之後仍然知道為什麼做不成")
	-- 換一件事就不罰
	island_actors.apply_intent(st, { action = "dig", target = "腳邊" })
	T.eq(st.act.kind, "busy", "換成挖土：正常開始做")
	T.remove(st)
end)

case("水裡：看得到岸在哪、說『岸邊』游得回去", function()
	T.ground(500, 0)
	T.ground(528, 0)
	local st = T.actor({ x = 528, y = 0.2, z = 0 }, {})
	T.wait(function() return st.in_water end, 10, "人在水裡")
	local snap = island_actors.snapshot(st)
	local txt = table.concat(snap["看到"], "｜")
	T.check(txt:find("露出水面的岸在西", 1, true), "快照講出岸的方向：" .. txt)
	T.intent(st, { action = "walk", target = "岸邊" }, 90)
	T.check(not st.dead, "沒有淹死")
	T.check(not st.in_water, "上岸了（剛剛：" .. tostring(st.wake) .. "）")
	T.remove(st)
end)

case("牆擋風、頂擋雨；竹籬擋得住豬、擋不住人", function()
	local g = T.flat(-150, -350, 10)
	island_weather.force = { rate = 10, temp = 20, wind = 8 }
	local feet = g -- T.flat 回的是站的那一格（地面上第一格空氣）
	local env = island_weather.env_at(feet)
	T.eq(env.wind, 8, "四面空曠：風全吹在身上")
	T.check(env.rain > 0, "露天：淋雨")
	-- 只有頂：不淋雨，風照吹
	core.set_node(vector.offset(g, 0, 3, 0), { name = "island_nodes:thatch_roof" })
	env = island_weather.env_at(feet)
	T.eq(env.rain, 0, "茅草頂擋雨")
	T.eq(env.wind, 8, "只有頂擋不了風")
	-- 北面砌在腳邊那一格、西面砌在頭那麼高：都算擋住一面，風剩一半
	core.set_node(vector.offset(g, 0, 0, -1), { name = "island_nodes:earth_wall" })
	core.set_node(vector.offset(g, -1, 1, 0), { name = "island_nodes:bamboo_wall" })
	T.eq(island_weather.env_at(feet).wind, 4, "兩面有牆：風剩一半")
	-- 籬笆、柱子透風
	core.set_node(vector.offset(g, 1, 0, 0), { name = "island_nodes:bamboo_fence" })
	core.set_node(vector.offset(g, 0, 0, 1), { name = "island_nodes:wooden_post" })
	T.eq(island_weather.env_at(feet).wind, 4, "籬笆和柱子不擋風")
	core.set_node(vector.offset(g, 1, 0, 0), { name = "island_nodes:earth_wall" })
	core.set_node(vector.offset(g, 0, 0, 1), { name = "island_nodes:earth_wall" })
	T.eq(island_weather.env_at(feet).wind, 0, "四面有牆：沒有風")
	island_weather.force = nil

	-- 竹籬：做得出來、放得下去
	local g2 = T.flat(-150, -320, 10)
	local st = T.actor(g2, { { name = "island_items:bamboo_pole", count = 2 } })
	T.sleep(1)
	T.eq(T.intent(st, { action = "craft", target = "籬笆" }, 60), "做好了：竹籬", "兩根竹竿做一段竹籬")
	T.eq(T.intent(st, { action = "place", target = "竹籬 東邊" }, 40), "把竹籬安好了", "竹籬立在東邊")
	local fpos = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)
	T.eq(core.get_node(fpos).name, "island_nodes:bamboo_fence", "那一格是竹籬")
	T.remove(st)
	-- 圍一圈（5×5 的框），豬放在裡面：過一陣子還在圈裡；鹿跨得過的高度比籬笆高
	local c = vector.offset(g2, 0, 0, 5)
	for dx = -2, 2 do
		for dz = -2, 2 do
			if math.abs(dx) == 2 or math.abs(dz) == 2 then
				core.set_node(vector.offset(c, dx, 0, dz), { name = "island_nodes:bamboo_fence" })
			end
		end
	end
	core.set_timeofday(0.5) -- 豬和鹿白天才動
	local pig = island_animals.spawn_at("pig", vector.offset(c, 0, 0.5, 0), 1)
	coroutine.yield()
	-- 叫牠朝四個方向各硬闖一段（一段 20 模擬秒，夠牠走到籬笆邊好幾次）
	for _, dir in ipairs({ { x = 1, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }, { x = -1, y = 0, z = 0 }, { x = 0, y = 0, z = -1 } }) do
		pig._dir, pig._bout, pig._timer = dir, 20, 1e9
		T.wait(function() return pig._bout <= 0 end, 30, "豬走完一段")
	end
	local pp = pig.object:get_pos()
	T.check(pp and math.abs(pp.x - c.x) < 2 and math.abs(pp.z - c.z) < 2,
		"豬還在籬笆圈裡（" .. (pp and core.pos_to_string(vector.round(pp)) or "不見了") .. "）")
	T.check(island_animals.climb_of("pig") < 1.5, "豬跨不過一格半")
	-- 鹿放在同一個圈裡，朝東走：跳得出去
	local deer = island_animals.spawn_at("deer", vector.offset(c, -1, 0.5, 0), 1)
	T.check(island_animals.climb_of("deer") > 1.5, "鹿跨得過的高度比籬笆高")
	coroutine.yield()
	-- 只走 4 模擬秒（五公尺多）：再久會走到測試平台的邊上被擋住、掉頭走回來
	deer._dir, deer._bout, deer._timer = { x = 1, y = 0, z = 0 }, 4, 1e9
	local far_x = -math.huge
	T.wait(function()
		local dp = deer.object:get_pos()
		far_x = math.max(far_x, dp and dp.x - c.x or far_x)
		return deer._bout <= 0
	end, 30, "鹿走完一段")
	T.check(far_x > 2.5, "鹿跳過了籬笆（最遠到 x 差 " .. far_x .. "）")
	island_animals.die(pig, island_animals.SPECIES.pig, "測試結束")
	island_animals.die(deer, island_animals.SPECIES.deer, "測試結束")
end)
