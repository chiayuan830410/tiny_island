-- 建造（SPEC §4.5／D31）與意圖落地的共通規則。

local case, T = island_selftest.case, island_selftest.T

-- 找一塊平地：腳下與四鄰同高、四鄰與頭上都是空的
function T.flat(cx, cz)
	T.ground(cx, cz)
	for r = 0, 20 do
		for dx = -r, r do
			for dz = -r, r do
				local x, z = cx + dx, cz + dz
				local p
				for y = 160, 1, -1 do
					local n = core.get_node({ x = x, y = y, z = z }).name
					if n ~= "air" then
						local def = core.registered_nodes[n]
						if def and def.walkable and (n == "island_nodes:grass"
							or n == "island_nodes:grass_dark") then
							p = { x = x, y = y + 1, z = z }
						end
						break
					end
				end
				if p then
					local ok = true
					for ax = -2, 2 do
						for az = -2, 2 do
							for ay = 0, 3 do
								if core.get_node({ x = x + ax, y = p.y + ay, z = z + az }).name ~= "air" then
									ok = false
								end
							end
							local g = core.get_node({ x = x + ax, y = p.y - 1, z = z + az }).name
							if g ~= "island_nodes:grass" and g ~= "island_nodes:grass_dark" then
								ok = false
							end
						end
					end
					if ok then
						return p
					end
				end
			end
		end
	end
	error("找不到平地 " .. cx .. "," .. cz)
end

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
