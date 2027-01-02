-- 建造（SPEC §4.5／D31）與意圖落地的共通規則。

local case, T = island_selftest.case, island_selftest.T

local WALL, ROOF = "island_nodes:bamboo_wall", "island_nodes:bamboo_roof"
local FLINT, BRANCH = "island_items:flint_steel", "island_items:branches"

-- 回報句尾帶位置與新編號的：「〔head〕，在 (x, y, z)，是 [n]」
local function at_tail(w, head, pos)
	local want = (head .. "，在 " .. T.at(pos) .. "，是 "):gsub("%p", "%%%0")
	return tostring(w):find("^" .. want .. "%[%d+%]$") ~= nil
end
-- 安一個構件（D70）：target＝身上那個構件那一行、at＝擺在哪一格
local function put(st, item, pos, timeout)
	return T.act(st, { action = "place", target = T.item(st, item), at = T.at(pos) }, timeout or 40)
end
local function placed(w, zh, pos)
	return at_tail(w, "把" .. zh .. "安好了", pos)
end
-- 就地砌：「做好了：土牆，立在 (x, y, z)，是 [n]」
local function built(w, zh, pos)
	local want = ("做好了：" .. zh .. "，立在 " .. T.at(pos) .. "，是 "):gsub("%p", "%%%0")
	return tostring(w):find("^" .. want .. "%[%d+%]$") ~= nil
end
-- 拆構件（D70）：target＝那一格構件的編號；回報帶他寫的那個號（「把 [412] 竹牆拆了下來，得回…」）。回傳 回報, 期望的開頭
local function dismantle(st, pos, zh, timeout)
	local no = T.cell(st, pos)
	return T.act(st, { action = "pick_up", target = no }, timeout or 40), "把 " .. no .. " " .. zh .. "拆了下來，"
end
-- 撿地上的（D70）：target＝near 附近那一堆的編號、count＝那一堆有幾個。附近沒有、或不只一堆＝案例失敗（測試不許模糊）
local function pick_drop(st, itemname, near, timeout)
	local hit
	for _, t in ipairs(T.drops(st, itemname)) do
		if vector.distance(t.pos, near) < 2 then
			T.check(not hit, itemname .. " 在 " .. T.at(near) .. " 附近不只一堆")
			hit = t
		end
	end
	T.check(hit, itemname .. " 在 " .. T.at(near) .. " 附近沒有一堆")
	return T.act(st, { action = "pick_up", target = island_refs.tag(hit.no), count = tostring(hit.count) }, timeout or 40)
end
-- 生火（D70）：with＝取火的東西＋柴；營火寫 at、灶寫 target
local function fire_at_cell(st, fuel, pos, timeout)
	return T.act(st, { action = "start_fire", with = T.items(st, FLINT, fuel), at = T.at(pos) }, timeout or 40)
end
local function fire_in(st, fuel, stove, timeout)
	return T.act(st, { action = "start_fire", target = T.cell(st, stove), with = T.items(st, FLINT, fuel) }, timeout or 40)
end

case("建造：寫哪一格就擺哪一格、那一格有東西不往上疊、沒支撐擺不住、沒寫或寫名字或太遠都不擺、拆下來得回材料", function()
	local p = T.flat(330, 40)
	local st = T.actor(p, { { name = WALL, count = 3 }, { name = ROOF, count = 1 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local north = { x = base.x, y = base.y, z = base.z - 1 }
	local east = { x = base.x + 1, y = base.y, z = base.z }

	local up = vector.offset(base, 0, 2, 0)
	-- 沒寫哪一個構件（R1）、寫了名字（R2）、沒寫哪一格（R1）、at 寫方位詞（R11）、那一格太遠（R5）：都沒擺
	T.eq(T.intent(st, { action = "place", at = T.at(north) }), "沒寫要擺哪一個構件，沒擺", "沒寫構件")
	T.eq(T.intent(st, { action = "place", target = "竹牆", at = T.at(north) }), "對象寫的是「竹牆」，沒有編號，沒擺", "寫了名字")
	T.eq(T.intent(st, { action = "place", target = "竹牆 北邊" }), "對象寫的是「竹牆 北邊」，沒有編號，沒擺", "舊寫法（名字＋方位）")
	T.eq(T.act(st, { action = "place", target = T.item(st, WALL) }), "沒寫擺在哪一格，沒擺", "沒寫哪一格")
	T.eq(T.act(st, { action = "place", target = T.item(st, WALL), at = "北邊" }), "at 寫的是「北邊」，不是位置，沒擺", "at 寫方位詞")
	local w = put(st, WALL, vector.offset(north, 0, 0, -6))
	T.check(w:find("伸手搆不到，沒擺$"), "那一格太遠，不走過去擺：" .. w)
	T.eq(T.count(st, WALL), 3, "三面牆都還在身上")
	T.eq(core.get_node(north).name, "air", "北邊還是空的")
	-- 理由欄提到別的方位，不能把牆帶到那邊去
	w = T.act(st, { action = "place", target = T.item(st, WALL), at = T.at(north), reason = "東邊和西邊等一下再放" })
	T.check(placed(w, "竹牆", north), "第一面牆：" .. w)
	T.eq(core.get_node(north).name, WALL, "北邊那格是竹牆")
	T.eq(core.get_node(east).name, "air", "東邊那格還是空的")

	-- 同一格再擺一面：那一格有東西＝照實講，世界不替他往上疊（R12）；往上疊要自己寫上面那一格
	T.eq(put(st, WALL, north), T.at(north) .. " 那一格是實心的竹牆，要擺在空的格子裡，它正上方 " .. T.at(vector.offset(north, 0, 1, 0)) .. " 是空的，沒擺",
		"同一格不往上疊")
	T.eq(T.count(st, WALL), 2, "牆沒用掉")
	T.eq(core.get_node(vector.offset(north, 0, 1, 0)).name, "air", "上面那一格還是空的")
	T.check(placed(put(st, WALL, vector.offset(north, 0, 1, 0)), "竹牆", vector.offset(north, 0, 1, 0)), "第二面牆寫上面那一格：" .. tostring(st.wake))

	-- 頭頂那格旁邊沒有同高的構件：沒有支撐
	w = put(st, ROOF, up)
	T.eq(w, T.at(up) .. " 那一格底下 " .. T.at(vector.offset(base, 0, 1, 0)) .. " 是空的，前後左右也沒有搭起來的構件，沒有支撐，擺不住，往下第一個實心的是 "
		.. T.at(vector.offset(base, 0, -1, 0)) .. " 的草地，沒擺", "懸空的頂擺不住")
	T.eq(T.count(st, ROOF), 1, "竹頂還在手上")

	T.check(placed(put(st, WALL, vector.offset(north, 0, 2, 0)), "竹牆", vector.offset(north, 0, 2, 0)), "第三面牆：" .. tostring(st.wake))
	w = put(st, ROOF, up)
	T.check(placed(w, "竹頂", up), "旁邊有牆撐著就擺得住：" .. w)
	T.eq(core.get_node(vector.offset(base, 0, 2, 0)).name, ROOF, "頭頂是竹頂")

	-- 感知：看得到構件，而且最近的排前面
	local snap = island_actors.snapshot(st)
	local txt = table.concat(snap["看到"], "｜")
	T.check(txt:find("竹牆", 1, true) and txt:find("竹頂", 1, true), "快照看得到牆和頂：" .. txt)

	-- 拆：得回的是竹竿，不是一整片竹頂；綁的繩收不回來
	local w2, head = dismantle(st, up, "竹頂")
	T.eq(w2, head .. "得回竹竿×3；繩子收不回來", "拆竹頂")
	T.eq(T.count(st, ROOF), 0, "拿回來的不是整片竹頂")
	T.eq(T.count(st, "island_items:bamboo_pole"), 3, "得回三根竹竿")
	T.eq(core.get_node(vector.offset(base, 0, 2, 0)).name, "air", "頭頂空了")
	T.remove(st)
end)

case("意圖：同一件立刻失敗的事連做第三次起要多花時間", function()
	local p = T.flat(330, 60)
	local st = T.actor(p, {})
	T.sleep(1)
	local north = T.at(vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1))
	island_actors.apply_intent(st, { action = "place", at = north })
	T.eq(st.act.kind, "idle", "第一次：立刻知道做不成")
	island_actors.apply_intent(st, { action = "place", at = north })
	T.eq(st.act.kind, "idle", "第二次：立刻知道做不成")
	island_actors.apply_intent(st, { action = "place", at = north })
	T.eq(st.act.kind, "busy", "第三次：要耗一段時間")
	T.wait(function() return st.act.kind == "idle" end, 30, "耗完")
	T.eq(st.wake, "沒寫要擺哪一個構件，沒擺", "耗完之後仍然知道為什麼做不成")
	-- 換一件事就不罰
	island_actors.apply_intent(st, { action = "dig", at = T.at(vector.offset(vector.round(st.obj:get_pos()), 0, -1, 0)) })
	T.eq(st.act.kind, "busy", "換成挖土：正常開始做")
	T.remove(st)
end)

case("水裡：看得到岸在哪；寫岸那一行的編號游得回去，寫「岸邊」（名字）不動", function()
	T.ground(500, 0)
	T.ground(528, 0)
	local st = T.actor({ x = 528, y = 0.2, z = 0 }, {})
	T.wait(function() return st.in_water end, 10, "人在水裡")
	local snap = island_actors.snapshot(st)
	local txt = table.concat(snap["看到"], "｜")
	T.check(txt:find("露出水面的岸在西", 1, true), "快照講出岸的方向：" .. txt)
	-- 走路（D70）：目的地寫編號、座標或方位詞；「岸邊」是名字＝R2，人不動
	local p0 = st.obj:get_pos()
	T.eq(T.intent(st, { action = "walk", target = "岸邊" }, 20), "對象寫的是「岸邊」，沒有編號，沒有動", "寫名字不走")
	T.check(vector.distance(st.obj:get_pos(), p0) < 1, "人沒有朝岸游")
	T.act(st, { action = "walk", target = "露出水面的岸" }, 90)
	T.check(not st.dead, "沒有淹死")
	T.check(not st.in_water, "上岸了（剛剛：" .. tostring(st.wake) .. "）")
	T.remove(st)
end)

-- 以 g 往北 5 公尺為中心圍一圈 5×5 的竹籬，回傳圈中心的站立座標
local function fence_ring(g)
	local c = vector.offset(g, 0, 0, 5)
	for dx = -2, 2 do
		for dz = -2, 2 do
			if math.abs(dx) == 2 or math.abs(dz) == 2 then
				core.set_node(vector.offset(c, dx, 0, dz), { name = "island_nodes:bamboo_fence" })
			end
		end
	end
	return c
end

local FENCE_OUT_M = 2.5 -- 東邊的籬笆在圈中心往東 2 公尺那一格（涵蓋 1.5–2.5）：過了 2.5 公尺＝到了籬笆外
local DEER_BOUT_S = 4   -- 叫鹿朝東走多久（模擬秒，五公尺多）：再久會走到測試平台的邊上被擋住、掉頭走回來

-- 鹿放在圈裡中心偏西一格，叫牠朝東走一段，回傳牠最東到過哪（離圈中心的 x 差，公尺）。
-- prep(鹿)：放出來之後、讓出控制權之前對牠做的事（放出來到叫牠走之間隔一個伺服器步）
local function deer_east(c, prep)
	local deer = T.animal("deer", vector.offset(c, -1, 0.5, 0))
	if prep then
		prep(deer)
	end
	coroutine.yield()
	deer._dir, deer._bout, deer._timer = { x = 1, y = 0, z = 0 }, DEER_BOUT_S, 1e9
	local far_x = -math.huge
	T.wait(function()
		local dp = deer.object:get_pos()
		far_x = math.max(far_x, dp and dp.x - c.x or far_x)
		return deer._bout <= 0
	end, 30, "鹿走完一段")
	island_animals.remove(deer)
	return far_x
end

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
	T.eq(T.craft(st, "bamboo_fence"), "做好了：竹籬", "兩根竹竿做一段竹籬")
	local fpos = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 0)
	T.check(placed(put(st, "island_nodes:bamboo_fence", fpos), "竹籬", fpos), "竹籬立在東邊：" .. tostring(st.wake))
	T.eq(core.get_node(fpos).name, "island_nodes:bamboo_fence", "那一格是竹籬")
	T.remove(st)
	-- 圍一圈（5×5 的框），豬放在裡面：過一陣子還在圈裡；鹿跨得過的高度比籬笆高
	local c = fence_ring(g2)
	core.set_timeofday(0.5) -- 豬和鹿白天才動
	local pig = T.animal("pig", vector.offset(c, 0, 0.5, 0)) -- 從圈中央出發、只走下面叫牠走的那幾段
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
	T.check(island_animals.climb_of("deer") > 1.5, "鹿跨得過的高度比籬笆高")
	local far_x = deer_east(c)
	T.check(far_x > FENCE_OUT_M, "鹿跳過了籬笆（最遠到 x 差 " .. far_x .. "）")
	island_animals.remove(pig) -- 收場用 remove：die 會在平台上留下屍體
end)

-- 上一案的鹿曾經偶發「最遠到 x 差 -8.6」：放出來到叫牠朝東走之間隔了一個伺服器步，測試的倍速下那一步就是
-- 三十幾模擬秒，牠的第一次閒晃決定（放出來時擲在 0–360 模擬秒內）剛好落在裡面就朝別處走掉了，
-- 之後那 4 模擬秒走不回籬笆邊。這裡把「那一步裡已經決定朝西走一段」排成必然：
-- 舊的做法（不先站住）跳不出圈；放出來當場 T.still 就跟牠自己沒決定過一樣。
-- （deer_east 現在經 T.animal 放、本來就會站住；這裡的「朝西走」是放出來之後才硬排上去的，重現的是沒站住時那一步裡的決定）
case("測試的前提：鹿放出來那一步裡自己朝西走開了，之後才叫牠朝東走就跳不出圈；放出來當場站住就跳得出去", function()
	local c = fence_ring(T.flat(-150, -320, 10))
	core.set_timeofday(0.5)
	local WEST_BOUT_S = 6 -- 朝西走 6 模擬秒（約 8 公尺，還在平台上）；伺服器一步在這個倍速下遠比它長，一定走完
	local function walked_west(deer)
		deer._timer, deer._dir, deer._bout = 1e9, { x = -1, y = 0, z = 0 }, WEST_BOUT_S
	end
	local old = deer_east(c, walked_west)
	T.check(old <= FENCE_OUT_M, ("不先站住：朝東走的那一段還沒走回籬笆就結束了（最遠到 x 差 %.1f）"):format(old))
	local new = deer_east(c, function(deer)
		walked_west(deer)
		T.still(deer)
	end)
	T.check(new > FENCE_OUT_M, ("放出來當場站住：跳過了籬笆（最遠到 x 差 %.1f）"):format(new))
end)

-- 地上某一種東西一共幾個（半徑 r 公尺內）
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

case("土牆：土背不動就落在腳邊，就地砌在 at 寫的那一格；腳邊那一堆要自己寫進 with；挖土沒寫哪一格、寫方位詞都不挖；拆掉得回土", function()
	local DIRT, EARTH = "island_items:dirt_pile", "island_nodes:earth_wall"
	local g = T.flat(-150, -280, 8)
	local st = T.actor(g, { { name = "island_items:thatch", count = 2 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	-- 一擔土 20 公斤、60 公斤的人最多背 30：第二擔背不動，落在腳邊
	local north = vector.offset(base, 0, 0, -1)
	local south_ground, east_ground = vector.offset(base, 0, -1, 1), vector.offset(base, 1, -1, 0)
	-- 挖土（D70）：at＝要挖的那一格地。沒寫（R1）、寫方位詞（R11）、太遠（R5）都不挖
	T.eq(T.intent(st, { action = "dig" }, 20), "沒寫要挖哪一格，沒挖", "沒寫哪一格")
	T.eq(T.intent(st, { action = "dig", at = "南邊" }, 20), "at 寫的是「南邊」，不是位置，沒挖", "at 寫方位詞")
	T.eq(T.intent(st, { action = "dig", target = "南邊" }, 20), "對象寫的是「南邊」，沒有編號，沒挖", "舊寫法（對象寫方位）")
	local far = T.intent(st, { action = "dig", at = T.at(vector.offset(south_ground, 0, 0, 6)) }, 20)
	T.check(far:find("伸手搆不到，沒挖$"), "那一格太遠，不走過去挖：" .. far)
	T.eq(T.count(st, DIRT), 0, "一擔土都沒挖")
	T.eq(T.intent(st, { action = "dig", at = T.at(south_ground) }, 40), "挖起了一堆土", "挖第一擔")
	T.eq(core.get_node(south_ground).name, "air", "南邊那一格地挖掉了")
	T.intent(st, { action = "dig", at = T.at(east_ground) }, 40)
	T.eq(T.count(st, DIRT), 1, "手上只背得動一擔")
	T.eq(on_ground(base, DIRT), 1, "另一擔在腳邊")
	-- 沒寫砌在哪一格（R1）：材料不動
	T.eq(T.craft(st, "earth_wall", { ground = true }), "沒寫做在哪一格，什麼也沒做", "沒寫 at")
	T.eq(T.count(st, DIRT), 1, "材料還在")
	-- 只寫身上那一擔：世界不替他把腳邊那一堆算進去
	T.eq(T.craft(st, "earth_wall", { at = north }), "材料不夠，缺土堆，什麼也沒做", "腳邊那一堆沒寫進 with")
	T.eq(on_ground(base, DIRT), 1, "腳邊那一擔沒動")
	-- 寫了哪一格、兩擔都寫進 with：手上一擔＋腳邊一擔，就地砌在北邊
	local made = T.craft(st, "earth_wall", { at = north, ground = true })
	T.check(built(made, "土牆", north), "砌土牆：" .. made)
	T.eq(core.get_node(north).name, EARTH, "北邊那格是土牆")
	T.eq(T.count(st, DIRT) + on_ground(base, DIRT), 0, "兩擔土都用掉了")
	T.eq(T.count(st, "island_items:thatch"), 1, "茅草用掉一捆")
	T.eq(T.count(st, EARTH), 0, "土牆不在手上")
	-- 土不夠：講缺什麼
	T.eq(T.craft(st, "earth_wall", { at = vector.offset(north, 0, 1, 0), ground = true }), "with 沒寫土堆，什麼也沒做", "沒有土了")
	-- 拆掉：得回兩擔土（茅草收不回來）
	local w, head = dismantle(st, north, "土牆")
	T.eq(w, head .. "得回土堆×2；茅草收不回來", "拆土牆")
	T.eq(core.get_node(vector.offset(base, 0, 0, -1)).name, "air", "北邊空了")
	T.eq(T.count(st, DIRT) + on_ground(base, DIRT), 2, "得回兩擔土")
	T.eq(T.count(st, "island_items:thatch") + on_ground(base, "island_items:thatch"), 1, "和進泥裡的茅草沒回來")
	-- 通則查得到做法，而且講明是就地砌、at 寫砌在哪一格（D70：不再用方位詞）
	local guide = island_guide.lookup("土牆")
	T.check(guide:find("就地砌：at 寫砌在哪一格", 1, true) and guide:find("土堆×2", 1, true), "通則講得出土牆怎麼做：" .. guide)
	T.check(guide:find("約要 4 個小時", 1, true), "通則講得出土牆要做多久：" .. guide)
	T.remove(st)
end)

case("夯土牆、石砌牆：就地築起來；夯土要夯具；拆掉得回土和石", function()
	local DIRT, STONE = "island_items:dirt_pile", "island_items:stone"
	local g = T.flat(-150, -250, 8)
	local st = T.actor(g, { { name = STONE, count = 8 }, { name = "island_items:log", count = 1 },
		{ name = "island_items:axe", count = 1 } }, { weight = 120 })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	core.add_item(base, DIRT .. " 3") -- 三擔土在腳邊
	T.sleep(1)
	local north = vector.offset(base, 0, 0, -1)
	local above = vector.offset(north, 0, 1, 0)
	-- 腳邊那幾堆土的編號（上一案拆土牆留下的土在 30 公尺外也看得到：只寫伸手搆得到的）
	local function dirt_here()
		local nos = {}
		for _, t in ipairs(T.drops(st, DIRT)) do
			if vector.distance(t.pos, st.obj:get_pos()) < island_actors.NEAR_M then
				nos[#nos + 1] = island_refs.tag(t.no)
			end
		end
		return table.concat(nos, " ")
	end
	T.eq(T.craft(st, "rammed_earth_wall", { at = north, extra = dirt_here() }), "with 沒寫夯具，什麼也沒做", "沒有夯具")
	T.eq(T.craft(st, "rammer"), "做好了：夯具", "原木劈成夯具")
	local made = T.craft(st, "rammed_earth_wall", { at = north, extra = dirt_here() })
	T.check(built(made, "夯土牆", north), "築夯土牆：" .. made)
	T.eq(core.get_node(north).name, "island_nodes:rammed_earth_wall", "北邊是夯土牆")
	T.eq(on_ground(base, DIRT), 0, "三擔土用掉了")
	T.eq(T.count(st, "island_items:rammer"), 1, "夯具還在")
	-- 同一格再砌：那一格有東西＝照實講，不往上疊（R12）；太遠的一格（R5）也不砌；石塊都沒動
	T.eq(T.craft(st, "stone_wall", { at = north }),
		T.at(north) .. " 那一格是實心的夯土牆，要做在空的格子裡，它正上方 " .. T.at(vector.offset(north, 0, 1, 0)) .. " 是空的，什麼也沒做", "同一格不往上疊")
	local far = T.craft(st, "stone_wall", { at = vector.offset(north, 0, 0, -6) })
	T.check(far:find("伸手搆不到，什麼也沒做$"), "那一格太遠：" .. far)
	T.eq(T.count(st, STONE), 8, "八塊石都還在")
	made = T.craft(st, "stone_wall", { at = above })
	T.check(built(made, "石砌牆", above), "疊石砌牆（寫上面那一格）：" .. made)
	T.eq(core.get_node(above).name, "island_nodes:stone_wall", "石砌牆疊在夯土牆上面")
	T.eq(T.count(st, STONE), 0, "八塊石用掉了")
	-- 兩種牆都擋風
	island_weather.force = { rate = 0, temp = 20, wind = 8 }
	T.eq(island_weather.env_at(base).wind, 6, "北面有牆：風剩四分之三")
	island_weather.force = nil
	-- 拆：寫哪一格的編號拆哪一格
	local w, head = dismantle(st, above, "石砌牆")
	T.eq(w, head .. "得回石塊×8", "拆石砌牆")
	T.eq(T.count(st, STONE), 8, "得回八塊石")
	w, head = dismantle(st, north, "夯土牆")
	T.eq(w, head .. "得回土堆×3", "拆夯土牆")
	T.eq(T.count(st, DIRT) + on_ground(base, DIRT), 3, "得回三擔土")
	for _, name in ipairs({ "夯土牆", "石砌牆", "夯具" }) do
		T.check(island_guide.lookup(name):find("做法", 1, true), "通則查得到" .. name .. "怎麼做")
	end
	T.remove(st)
end)

case("牆的耐雨：露天的土牆捱不過三個大雨日、夯土牆捱三十個、三合土牆比夯土牆久、石砌牆不怕；有頂遮著就沒事", function()
	local EARTH, RAMMED, STONEW = "island_nodes:earth_wall", "island_nodes:rammed_earth_wall", "island_nodes:stone_wall"
	local LIMEW = "island_nodes:lime_earth_wall"
	local g = T.flat(-150, -220, 8)
	local t_saved = island_clock.now()
	local day0 = island_clock.day()
	local open_earth, roofed_earth = vector.offset(g, 2, 0, 0), vector.offset(g, -2, 0, 0)
	local rammed, stone = vector.offset(g, 0, 0, 2), vector.offset(g, 0, 0, -2)
	core.set_node(open_earth, { name = EARTH })
	core.set_node(roofed_earth, { name = EARTH })
	core.set_node(vector.offset(roofed_earth, 0, 2, 0), { name = "island_nodes:thatch_roof" })
	core.set_node(rammed, { name = RAMMED })
	core.set_node(stone, { name = STONEW })
	local limew = vector.offset(g, 0, 0, 4)
	core.set_node(limew, { name = LIMEW })
	-- 從今天起第 n 個大雨日的隔天
	local function after_heavy(n)
		local d, seen = day0, 0
		while seen < n do
			if island_weather.heavy_days(d, d + 1) == 1 then
				seen = seen + 1
			end
			d = d + 1
			T.check(d - day0 < 365 * 40, "四十年內等不到 " .. n .. " 個大雨日")
		end
		return d
	end
	local function go(day)
		island_clock.advance(day * 86400 + 6 * 3600 - island_clock.now())
		for _, p in ipairs({ open_earth, roofed_earth, rammed, stone, limew }) do
			island_weather.settle_wall(p)
		end
	end
	-- 中途失敗也要把時鐘撥回去，不然同一組後面的案例全在幾年後
	local ok, err = pcall(function()
	local d2, d3, d30 = after_heavy(2), after_heavy(3), after_heavy(30)
	core.log("action", ("[selftest] 　從第 %d 天起：第 3 個大雨日在 %d 天後、第 30 個在 %d 天後"):format(day0, d3 - day0, d30 - day0))
	go(d2)
	T.eq(core.get_node(open_earth).name, EARTH, "兩個大雨日：露天的土牆還在")
	local st = T.actor(g, {})
	T.sleep(1)
	local txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("土牆（東就在旁邊，被雨沖得坑坑洞洞）", 1, true), "快照看得出土牆被雨沖過：" .. txt)
	T.check(txt:find("土牆（西就在旁邊）", 1, true), "有頂的那面沒事：" .. txt)
	T.remove(st)
	go(d3)
	T.eq(core.get_node(open_earth).name, "air", "三個大雨日：露天的土牆被沖垮")
	T.eq(on_ground(open_earth, "island_items:dirt_pile", 2), 2, "土堆在牆腳（跟拆下來得回的一樣兩擔）")
	T.eq(on_ground(open_earth, "island_items:thatch", 2), 0, "和在泥裡的茅草沒有留下來")
	T.eq(core.get_node(roofed_earth).name, EARTH, "有頂遮著的土牆沒事")
	T.eq(core.get_node(rammed).name, RAMMED, "夯土牆還在")
	go(d30 - 1)
	T.eq(core.get_node(rammed).name, RAMMED, "第三十個大雨日之前：夯土牆還在")
	go(d30)
	T.eq(core.get_node(rammed).name, "air", "三十個大雨日：露天的夯土牆也垮了")
	T.eq(on_ground(rammed, "island_items:dirt_pile", 2), 3, "夯土牆的三擔土在牆腳（跟拆下來得回的一樣）")
	T.eq(core.get_node(roofed_earth).name, EARTH, "有頂遮著的土牆還是沒事")
	T.eq(core.get_node(stone).name, STONEW, "石砌牆不怕雨")
	T.eq(core.get_node(limew).name, LIMEW, "三十個大雨日：露天的三合土牆還在（捱三百個）")
	T.check(island_weather.wall_hits(limew) >= 30, "三合土牆也記著淋過幾個大雨日")
	end)
	island_clock.advance(t_saved - island_clock.now())
	if not ok then
		error(err, 0)
	end
end)

case("竹門：開關寫那扇門的編號；關著擋風擋路、開著走得過；門口有人關不上；要兩格高的門口；沒寫、寫名字、不是門都照實講", function()
	local DOOR, OPEN = "island_nodes:door", "island_nodes:door_open"
	local g = T.flat(-100, -250, 20)
	local st = T.actor(g, { { name = "island_items:bamboo_pole", count = 2 }, { name = "island_items:thatch", count = 2 },
		{ name = "island_items:rope", count = 1 }, { name = WALL, count = 1 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local here = T.at(base) -- 走回原位用（walk 的目的地寫座標）
	local north = vector.offset(base, 0, 0, -1)
	-- 一道東西向的長牆（五格高，人爬不過、繞不過），只在正北留一個兩格高的門口
	for dx = -18, 18 do
		for dy = 0, 4 do
			if not (dx == 0 and dy < 2) then
				core.set_node(vector.offset(north, dx, dy, 0), { name = WALL })
			end
		end
	end
	T.eq(T.craft(st, "door"), "做好了：竹門", "竹竿、茅草、繩做一扇門")
	T.check(placed(put(st, DOOR, north), "竹門", north), "門立在門口：" .. tostring(st.wake))
	T.eq(core.get_node(north).name, DOOR, "門口那格是關著的門")
	local txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一扇竹門（北就在旁邊，關著）", 1, true), "快照看得到門關著：" .. txt)
	-- 門占兩格：門的上半截那一格擺不了東西（R12：那一格有竹門），世界不替他疊到別處
	T.eq(put(st, WALL, vector.offset(north, 0, 1, 0)), T.at(vector.offset(north, 0, 1, 0)) .. " 那一格是實心的竹門，要擺在空的格子裡，它正上方 "
		.. T.at(vector.offset(north, 0, 2, 0)) .. " 是實心的竹牆，沒擺", "門的上半截擺不了")
	T.eq(core.get_node(vector.offset(north, 0, 1, 0)).name, "air", "門的上半截沒有被塞東西")
	T.eq(T.count(st, WALL), 1, "牆還在身上")
	island_weather.force = { rate = 0, temp = 20, wind = 8 }
	T.eq(island_weather.env_at(base).wind, 6, "關著的門擋風")
	-- 關著：走不過去
	local w = T.intent(st, { action = "walk", target = "北邊幾步" }, 180)
	T.check(st.obj:get_pos().z > north.z + 0.4, "關著的門走不過去（停在 z=" .. st.obj:get_pos().z .. "）")
	T.eq(w, "被搭起來的東西擋著，繞了幾次都過不去", "講得出是被什麼擋住")
	T.intent(st, { action = "walk", target = here }, 60)
	-- 打開：風吹得進來、人走得過
	-- 開門（D70）：target＝那扇門的編號。沒寫（R1）、寫名字（R2）、寫的不是門（R6）：門都沒動
	local function door_no()
		return T.cell(st, north)
	end
	T.eq(T.intent(st, { action = "open" }, 20), "沒寫要開哪一扇門，沒開", "沒寫哪一扇")
	T.eq(T.intent(st, { action = "open", target = "竹門" }, 20), "對象寫的是「竹門」，沒有編號，沒開", "寫了名字")
	local not_door = T.act(st, { action = "open", target = T.cell(st, vector.offset(north, 1, 0, 0)) }, 20)
	T.check(not_door:find("可是它不是門，沒開$"), "寫的是旁邊那片牆：" .. not_door)
	T.eq(core.get_node(north).name, DOOR, "門還關著")
	T.eq(T.act(st, { action = "open", target = door_no() }, 20), "把門打開了", "開門")
	T.eq(core.get_node(north).name, OPEN, "門開著")
	T.eq(T.act(st, { action = "open", target = door_no() }, 20), door_no() .. " 竹門本來就開著", "再開一次")
	T.eq(island_weather.env_at(base).wind, 8, "開著的門不擋風")
	island_weather.force = nil
	txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一扇竹門（北就在旁邊，開著）", 1, true), "快照看得到門開著：" .. txt)
	T.intent(st, { action = "walk", target = "北邊幾步" }, 60)
	T.check(st.obj:get_pos().z < north.z - 1, "開著的門走得過去（到了 z=" .. st.obj:get_pos().z .. "）")
	T.intent(st, { action = "walk", target = here }, 60)
	-- 門口站著人：關不上
	local other = T.actor(north, {})
	T.sleep(1)
	T.eq(T.act(st, { action = "close", target = door_no() }, 20), "門口有東西擋著，關不上", "門口有人")
	T.eq(core.get_node(north).name, OPEN, "門還開著")
	T.remove(other)
	T.sleep(1)
	T.eq(T.intent(st, { action = "close" }, 20), "沒寫要關哪一扇門，沒關", "關門沒寫哪一扇")
	T.eq(T.intent(st, { action = "close", target = "竹門" }, 20), "對象寫的是「竹門」，沒有編號，沒關", "關門寫了名字")
	T.eq(core.get_node(north).name, OPEN, "門還開著")
	T.eq(T.act(st, { action = "close", target = door_no() }, 20), "把門關上了", "關門")
	T.eq(core.get_node(north).name, DOOR, "門關著")
	T.eq(T.act(st, { action = "close", target = door_no() }, 20), door_no() .. " 竹門本來就關著", "再關一次")
	-- 關著的門關得住牲口：三面兩格高的牆、一面關著的門，豬放在裡面，過一陣子還在
	local pen = vector.offset(base, 8, 0, 8)
	for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 } }) do
		for dy = 0, 1 do
			core.set_node(vector.offset(pen, d[1], dy, d[2]), { name = WALL })
		end
	end
	core.set_node(vector.offset(pen, 0, 0, -1), { name = DOOR })
	-- 叫牠朝門硬闖一段（20 模擬秒，夠牠撞到門好幾次）：等牠自己閒晃的話，走不走、往哪走看運氣，
	-- 沒走到門邊也算「還關著」
	local pig = T.animal("pig", vector.offset(pen, 0, 0.5, 0))
	coroutine.yield()
	pig._dir, pig._bout = { x = 0, y = 0, z = -1 }, 20
	T.wait(function() return pig._bout <= 0 end, 30, "豬朝門走完一段")
	local pp = pig.object:get_pos()
	T.check(pp and math.abs(pp.x - pen.x) < 0.8 and math.abs(pp.z - pen.z) < 0.8,
		"豬還關在門裡（" .. (pp and core.pos_to_string(vector.round(pp)) or "不見了") .. "）")
	island_animals.remove(pig)
	-- 開著的時候拆下來：得回竹竿，編進去的茅草、綁的繩收不回來
	local old_no = door_no()
	T.act(st, { action = "open", target = old_no }, 20)
	local w2, head = dismantle(st, north, "竹門")
	T.eq(w2, head .. "得回竹竿×2；繩子、茅草收不回來", "拆門")
	T.eq(T.count(st, DOOR), 0, "拿回來的不是一扇門")
	T.eq(T.count(st, "island_items:bamboo_pole"), 2, "得回兩根竹竿")
	T.eq(core.get_node(north).name, "air", "門口空了")
	-- 門拆掉了還寫它的舊編號：照實講，沒開
	island_actors.snapshot(st)
	local gone = T.intent(st, { action = "open", target = old_no }, 20)
	T.check(gone:find("沒開$"), "沒有門可開：" .. gone)
	-- 上面只有一格高的地方立不起來（拆下來的是竹竿，另外給一扇做好的門）
	island_actors.add_raw(st, DOOR, 1)
	core.set_node(vector.offset(base, 1, 1, 0), { name = WALL })
	local east = vector.offset(base, 1, 0, 0)
	T.eq(put(st, DOOR, east), T.at(east) .. " 那一格是空的，它正上方 " .. T.at(vector.offset(east, 0, 1, 0)) .. " 是實心的竹牆，上面的空間不夠，立不起來，沒擺", "門口不夠高")
	T.eq(T.count(st, DOOR), 1, "門還在身上")
	T.check(island_guide.lookup("門"):find("做法", 1, true), "通則查得到門怎麼做")
	T.remove(st)
end)

case("灶：就地砌、對象寫灶的編號火就生在灶裡、燒得久一倍、能烤東西取暖；燒著的灶再生火照實講；沒寫、寫名字、不在手邊都不生；露天照樣被雨澆熄，灶還在", function()
	local STOVE, LIT, FIRE, STONE = "island_nodes:stove", "island_nodes:stove_lit", "island_nodes:campfire", "island_items:stone"
	local g = T.flat(-100, -320, 8)
	local st = T.actor(g, { { name = STONE, count = 3 }, { name = "island_items:dirt_pile", count = 1 },
		{ name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 4 },
		{ name = "island_items:sweet_potato", count = 1 } }, { weight = 120 })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local north = vector.offset(base, 0, 0, -1)
	local made = T.craft(st, "stove", { at = north })
	T.check(built(made, "灶", north), "三塊石一擔土砌一口灶：" .. made)
	T.eq(core.get_node(north).name, STOVE, "北邊是灶")
	island_weather.force = { rate = 0, temp = 20, wind = 8 }
	T.eq(island_weather.env_at(base).wind, 8, "灶矮，不擋風")
	T.check(not island_weather.env_at(base).fire, "還沒生火：不算在火邊")
	T.eq(T.craft(st, "roast_sweet_potato"), "with 沒寫燒著的火，什麼也沒做", "沒火烤不了")
	-- 生火（D70）：沒寫生在哪裡（R1）、對象寫名字（R2）、灶不在手邊（R5）＝沒生火，世界不替他挑灶、不走過去
	local kit = T.items(st, FLINT, BRANCH)
	T.eq(T.intent(st, { action = "start_fire", with = kit }, 20), "沒寫火生在哪裡，沒生火", "沒寫生在哪裡：身邊有灶也不替他生在灶裡")
	T.eq(T.intent(st, { action = "start_fire", target = "灶", with = kit }, 20), "對象寫的是「灶」，沒有編號，沒生火", "寫了名字")
	local here = st.obj:get_pos()
	st.obj:set_pos(vector.offset(here, 0, 0, 5))
	T.sleep(1)
	local far = fire_in(st, BRANCH, north, 20)
	T.check(far:find("伸手搆不到，沒生火$"), "灶在幾步外：" .. far)
	T.check(vector.distance(st.obj:get_pos(), vector.offset(here, 0, 0, 5)) < 0.5, "人沒有走過去")
	st.obj:set_pos(here)
	T.sleep(1)
	T.eq(core.get_node(north).name, STOVE, "灶還沒生火")
	T.eq(T.count(st, BRANCH), 4, "柴沒動")
	-- 對象寫灶的編號：火生在灶裡
	T.check(at_tail(fire_in(st, BRANCH, north), "灶裡的火生起來了", north), "在灶裡生火：" .. tostring(st.wake))
	T.eq(core.get_node(north).name, LIT, "灶燒著")
	local stove_secs = core.get_meta(north):get_float("burn_s") -- 燒多久記在火上（模擬秒，世界時鐘）
	local txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一口灶（北就在旁邊，燒著火，燒得正旺）", 1, true), "快照看得到灶燒著火、火的樣子：" .. txt)
	T.check(island_weather.env_at(base).fire, "灶邊算在火邊（取暖、烘乾）")
	T.eq(T.craft(st, "roast_sweet_potato"), "做好了：烤地瓜", "灶上烤東西")
	-- 灶已經燒著：對象寫它＝照實講已經燒著，不另生（SPEC §4.5 灶）
	local again = fire_in(st, BRANCH, north)
	T.check(again:find("已經燒著火了，沒生火$"), "寫燒著的灶：" .. again)
	T.eq(T.count(st, "island_items:branches"), 3, "柴沒用掉")
	-- 寫一格地：在那裡另生一堆營火；同一根柴，灶裡燒得久一倍
	local camp = vector.offset(base, 1, 0, 0)
	T.check(at_tail(fire_at_cell(st, BRANCH, camp), "火生起來了", camp), "另生一堆營火：" .. tostring(st.wake))
	T.eq(core.get_node(camp).name, FIRE, "東邊那一格是營火")
	T.eq(stove_secs, 2 * core.get_meta(camp):get_float("burn_s"), "灶裡的火燒得比營火久一倍")
	-- 露天下雨：兩個都熄，灶還在
	island_weather.force = { rate = 10, temp = 20, wind = 3 }
	T.wait(function() return core.get_node(north).name == STOVE end, 15, "露天的灶火被雨澆熄，灶還在")
	T.wait(function() return core.get_node(camp).name ~= FIRE end, 15, "營火也熄了")
	-- 有頂遮著：灶火不怕雨
	core.set_node(vector.offset(north, 0, 3, 0), { name = "island_nodes:thatch_roof" })
	T.check(at_tail(fire_in(st, BRANCH, north), "灶裡的火生起來了", north), "熄了的灶可以再生火：" .. tostring(st.wake))
	T.sleep(8)
	T.eq(core.get_node(north).name, LIT, "有頂的灶火沒被澆熄")
	island_weather.force = nil
	-- 燒完：灶還在
	core.get_meta(north):set_float("out_at", island_clock.now()) -- 快轉到燒完的時刻
	T.wait(function() return core.get_node(north).name == STOVE end, 10, "柴燒完，灶還在")
	-- 拆：得回石塊，糊縫的泥收不回來
	local w, head = dismantle(st, north, "灶")
	T.eq(w, head .. "得回石塊×3；土堆收不回來", "拆灶")
	T.eq(T.count(st, STONE), 3, "得回三塊石")
	T.eq(T.count(st, "island_items:dirt_pile"), 0, "沒有得回土")
	T.check(island_guide.lookup("灶"):find("做法", 1, true), "通則查得到灶怎麼做")
	T.remove(st)
end)

-- 拆除得回（SPEC §4.5「拆除得回」表）：每一種構件各拆一次，數得回來的材料。
-- 期望值照規格的表抄，不從資料算——資料寫錯了這裡才抓得到
local SALVAGE = {
	{ "island_nodes:wooden_post", "木柱", { ["island_items:log"] = 1 }, "得回原木×1" },
	{ "island_nodes:bamboo_wall", "竹牆", { ["island_items:bamboo_pole"] = 4 }, "得回竹竿×4；繩子收不回來" },
	{ "island_nodes:bamboo_roof", "竹頂", { ["island_items:bamboo_pole"] = 3 }, "得回竹竿×3；繩子收不回來" },
	{ "island_nodes:thatch_roof", "茅草頂", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2；繩子、茅草收不回來" },
	{ "island_nodes:bamboo_fence", "竹籬", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2" },
	{ "island_nodes:door", "竹門", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2；繩子、茅草收不回來" },
	{ "island_nodes:door_open", "竹門", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2；繩子、茅草收不回來" },
	{ "island_nodes:earth_wall", "土牆", { ["island_items:dirt_pile"] = 2 }, "得回土堆×2；茅草收不回來" },
	{ "island_nodes:rammed_earth_wall", "夯土牆", { ["island_items:dirt_pile"] = 3 }, "得回土堆×3" },
	{ "island_nodes:stone_wall", "石砌牆", { ["island_items:stone"] = 8 }, "得回石塊×8" },
	{ "island_nodes:lime_earth_wall", "三合土牆", { ["island_items:dirt_pile"] = 1 }, "得回土堆×1；石灰收不回來；土堆只剩 1 個能用" },
	{ "island_nodes:stove", "灶", { ["island_items:stone"] = 3 }, "得回石塊×3；土堆收不回來" },
	{ "island_nodes:stove_lit", "灶", { ["island_items:stone"] = 3 }, "得回石塊×3；土堆收不回來" },
	-- 第三批（SPEC §4.5「拆除得回」表）
	{ "island_nodes:plank_wall", "木板牆", { ["island_items:plank"] = 3 }, "得回木板×3；繩子收不回來" },
	{ "island_nodes:ladder", "竹梯", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2；繩子收不回來；竹竿只剩 2 個能用" },
	{ "island_nodes:scaffold", "竹鷹架", { ["island_items:bamboo_pole"] = 4 }, "得回竹竿×4；繩子收不回來" },
	{ "island_nodes:fence_gate", "籬笆門", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2；繩子收不回來" },
	{ "island_nodes:fence_gate_open", "籬笆門", { ["island_items:bamboo_pole"] = 2 }, "得回竹竿×2；繩子收不回來" },
	{ "island_nodes:plank_door", "木門", { ["island_items:plank"] = 3 }, "得回木板×3；繩子收不回來" },
	{ "island_nodes:plank_door_open", "木門", { ["island_items:plank"] = 3 }, "得回木板×3；繩子收不回來" },
	{ "island_nodes:bamboo_bed", "竹床", { ["island_items:bamboo_pole"] = 6 }, "得回竹竿×6；繩子收不回來" },
	{ "island_nodes:table", "木桌", { ["island_items:plank"] = 3 }, "得回木板×3；繩子收不回來" },
	{ "island_nodes:stool", "木凳", { ["island_items:plank"] = 1 }, "得回木板×1；竹竿、繩子收不回來" },
	{ "island_nodes:flag", "旗", { ["island_items:bamboo_pole"] = 1, ["island_items:cloth"] = 1 }, "得回竹竿×1、布×1" },
	{ "island_nodes:bamboo_shelf", "竹架", { ["island_items:bamboo_pole"] = 4 }, "得回竹竿×4；繩子收不回來" },
	{ "island_nodes:cabinet", "木櫃", { ["island_items:plank"] = 6 }, "得回木板×6；藤條收不回來" },
	{ "island_nodes:sign", "木牌", { ["island_items:plank"] = 1 }, "得回木板×1" },
	-- 陶、磚瓦、煉鐵打鐵、織布（SPEC §4.5「拆除得回」表的後半段）
	{ "island_nodes:kiln", "窯", { ["island_items:stone"] = 8 }, "得回石塊×8；黏土收不回來" },
	{ "island_nodes:kiln_lit", "窯", { ["island_items:stone"] = 8 }, "得回石塊×8；黏土收不回來" },
	{ "island_nodes:brick_wall", "磚牆", { ["island_items:brick"] = 8 }, "得回磚×8；土堆收不回來" },
	{ "island_nodes:tile_roof", "瓦頂", { ["island_items:bamboo_pole"] = 2, ["island_items:roof_tile"] = 8 }, "得回竹竿×2、瓦×8" },
	{ "island_nodes:bloomery", "煉爐", { ["island_items:dirt_pile"] = 3 }, "得回土堆×3；茅草收不回來；土堆只剩 3 個能用" },
	{ "island_nodes:bloomery_lit", "煉爐", { ["island_items:dirt_pile"] = 3 }, "得回土堆×3；茅草收不回來；土堆只剩 3 個能用" },
	{ "island_nodes:bloomery_cold", "煉爐", { ["island_items:dirt_pile"] = 3 }, "得回土堆×3；茅草收不回來；土堆只剩 3 個能用" },
	{ "island_nodes:forge", "鍛爐", { ["island_items:stone"] = 4 }, "得回石塊×4；土堆收不回來" },
	{ "island_nodes:forge_lit", "鍛爐", { ["island_items:stone"] = 4 }, "得回石塊×4；土堆收不回來" },
	{ "island_nodes:stone_anvil", "石砧", { ["island_items:stone"] = 6 }, "得回石塊×6" },
	{ "island_nodes:loom", "織布機", { ["island_items:bamboo_pole"] = 1 }, "得回竹竿×1；原木、繩子收不回來；竹竿只剩 1 個能用" },
}
-- 整個拿得起來的（_portable）不拆：拿回來的是它自己（cases_furnishing 另外測）；點著的火把、油燈拿不起來
local WHOLE = {
	["island_nodes:straw_mat"] = true, ["island_nodes:wooden_chest"] = true, ["island_nodes:basket"] = true,
	["island_nodes:cloth_sack"] = true, ["island_nodes:torch"] = true, ["island_nodes:oil_lamp"] = true,
	["island_nodes:torch_lit"] = true, ["island_nodes:oil_lamp_lit"] = true,
	["island_nodes:powder_pack"] = true, ["island_nodes:powder_barrel"] = true,
	["island_nodes:firecracker"] = true,
	[island_crate.NODE] = true, -- 開局的貨箱：跟木箱一樣整個拿起來，不拆
}

case("拆除得回：每一種構件拆下來得回的是材料、有損耗；數量照規格的表", function()
	-- 每一種構件都在表裡（新加構件忘了寫期望值，這裡就會抓到）
	local listed = {}
	for _, c in ipairs(SALVAGE) do
		listed[c[1]] = true
	end
	for name, def in pairs(core.registered_nodes) do
		if def.groups and (def.groups.buildpart or 0) > 0 then
			-- 放著等的加工（釀酒、曬架）收下來的是材料或成品，不在「拆除得回」表裡（SPEC §3.5.1「放著等的加工」），
			-- cases_production 另外測；認的是它的群組與欄位，不是名字
			local process = (def.groups.waiting or 0) > 0 or def._made_from ~= nil
			T.check(listed[name] or WHOLE[name] or process, "構件 " .. name .. " 沒有拆除得回的測試")
			-- 兩張表要跟資料對得上：整個拿得起來的（或它點著的樣子）才能列在 WHOLE
			local base = core.registered_nodes[def._same_part or name]
			T.eq(WHOLE[name] == true, base._portable == true, name .. " 是不是整個拿得起來")
		end
	end
	local g = T.flat(-50, -300, 8)
	local st = T.actor(g, {}, { weight = 200 }) -- 背得動 100 公斤：得回的全在手上，不必數地上
	T.sleep(1)
	local north = vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
	for _, c in ipairs(SALVAGE) do
		local node, zh, want, said = c[1], c[2], c[3], c[4]
		st.held = {}
		core.set_node(north, { name = node })
		local w, head = dismantle(st, north, zh)
		T.eq(w, head .. said, zh .. "（" .. node .. "）的回報")
		T.eq(core.get_node(north).name, "air", zh .. "拆掉了")
		local n_items = 0
		for _, it in ipairs(st.held) do
			n_items = n_items + 1
			T.eq(it.count, want[it.name] or 0, zh .. "拆下來得回的 " .. it.name)
		end
		local n_want = 0
		for _ in pairs(want) do
			n_want = n_want + 1
		end
		T.eq(n_items, n_want, zh .. "得回的材料種數")
		T.eq(T.count(st, node), 0, zh .. "拿回來的不是完好的構件")
	end
	-- 通則講得出拆一件多久、拆下來得回什麼（跟回報同一句）
	local guide = island_guide.lookup("竹牆")
	T.check(guide:find("拆掉（pick_up）約要 30 分鐘，得回竹竿×4；繩子收不回來", 1, true), "通則講得出竹牆拆多久、得回什麼：" .. guide)
	T.remove(st)
end)

case("拆一件 30 模擬分鐘：工時是構件資料裡的數，每一種構件都一樣", function()
	local g = T.flat(-50, -330, 8)
	local st = T.actor(g, {}, { weight = 200 })
	T.sleep(1)
	local north = vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
	for _, c in ipairs(SALVAGE) do
		local node, zh = c[1], c[2]
		T.eq(core.registered_nodes[node]._dismantle_s, 30 * 60, zh .. "（" .. node .. "）的資料：拆一件 30 模擬分鐘")
		core.set_node(north, { name = node })
		island_actors.apply_intent(st, { action = "pick_up", target = T.cell(st, north) })
		T.eq(st.act.kind == "busy" and st.act.left, 30 * 60, zh .. "：動手拆就是 30 模擬分鐘")
		st.act = { kind = "idle" } -- 不等拆完，下一件
		core.set_node(north, { name = "air" })
	end
	T.remove(st)
end)

case("就在旁邊同一把尺（構件）：快照說幾步外的門寫了編號也開不到、拆不到，都不走過去；沒寫、寫名字都不拆；自己走到了才拆得成", function()
	local DOOR = "island_nodes:door"
	local g = T.flat(-200, -330, 12)
	local st = T.actor(g, {}, { weight = 200 })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	-- 東北斜角、直線 3 m 多（以前是方方的一塊範圍，角落 4 m 多也開得到、拆得到）
	local door = vector.offset(base, 3, 0, -2)
	core.set_node(door, { name = DOOR })
	local d0 = vector.distance(st.obj:get_pos(), door)
	T.check(d0 >= island_actors.NEAR_M, "門不在伸手搆得到的距離（" .. d0 .. " m）")
	local txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	local dw = island_actors.dir_word(door.x - st.obj:get_pos().x, door.z - st.obj:get_pos().z)
	T.check(txt:find("一扇竹門（" .. dw .. "幾步外，關著）", 1, true), "快照說門在幾步外：" .. txt)
	local p0 = st.obj:get_pos()
	local w = T.act(st, { action = "open", target = T.cell(st, door) }, 20)
	T.check(w:find("竹門在" .. dw, 1, true) and w:find("伸手搆不到，沒開$"), "幾步外的門開不到（R5）：" .. w)
	T.eq(core.get_node(door).name, DOOR, "門還關著")
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.1, "人沒有走過去")
	-- 拆（D70）：沒寫（R1）、寫名字（R2）、寫了編號但在幾步外（R5）＝照實講，門不動、人不走
	T.eq(T.intent(st, { action = "pick_up" }, 20), "沒寫要拿哪一樣，沒拿", "沒寫拆哪一件")
	T.eq(T.intent(st, { action = "pick_up", target = "竹門" }, 20), "對象寫的是「竹門」，沒有編號，沒拿", "寫了名字")
	local door_no = T.cell(st, door)
	w = T.act(st, { action = "pick_up", target = door_no }, 20)
	T.check(w:find("竹門在" .. dw, 1, true) and w:find("伸手搆不到，沒拿$"), "幾步外的門拆不到（R5）：" .. w)
	T.eq(core.get_node(door).name, DOOR, "三次都沒拆")
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.1, "人沒有走過去拆")
	-- 自己走到門邊，再寫它的編號：拆得下來
	T.intent(st, { action = "walk", target = door_no }, 60)
	T.eq(T.act(st, { action = "pick_up", target = door_no }, 60), "把 " .. door_no .. " 竹門拆了下來，得回竹竿×2；繩子、茅草收不回來",
		"走到門邊拆下來")
	T.eq(core.get_node(door).name, "air", "門拆掉了")
	-- 走到旁邊的門：快照說就在旁邊，開得到
	local pos = st.obj:get_pos()
	local near = vector.round(vector.offset(pos, 1, 0, 0))
	core.set_node(near, { name = DOOR })
	T.check(vector.distance(pos, near) < island_actors.NEAR_M, "這扇門伸手搆得到")
	txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一扇竹門（" .. island_actors.dir_word(near.x - pos.x, near.z - pos.z) .. "就在旁邊，關著）", 1, true),
		"快照說門就在旁邊：" .. txt)
	T.eq(T.act(st, { action = "open", target = T.cell(st, near) }, 20), "把門打開了", "就在旁邊的門開得到")
	T.remove(st)
end)

case("井：開井寫做法編號＋哪一格，一輪一輪往下挖；別人寫那口井的編號接著挖算同一口；沒寫哪一格、寫名字、不在手邊都不挖；挖到深度出淡水，喝得到、裝得滿水囊", function()
	local PIT, WELLN, DIRT = "island_nodes:well_pit", "island_nodes:well", "island_items:dirt_pile"
	local cfg = core.registered_nodes[PIT]._well
	local g = T.flat(-100, -360, 8)
	local st = T.actor(g, { { name = "island_items:waterskin_empty", count = 1 } }, { weight = 120 })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local cell = vector.offset(base, 0, -1, -1)
	-- 開井（D70）：target＝挖井的做法編號、at＝開在哪一格。沒寫哪一格（R1）、對象寫名字（R2）、at 寫方位詞（R11）、太遠（R5）都不挖
	local WELL_M = T.method("dig:well")
	local north = vector.offset(base, 0, 0, -1)
	T.eq(T.intent(st, { action = "dig", target = WELL_M }, 20), "沒寫要挖哪一格，沒挖", "沒寫挖哪一格")
	T.eq(T.intent(st, { action = "dig", target = "井", at = T.at(north) }, 20), "對象寫的是「井」，沒有編號，沒挖", "寫了名字")
	T.eq(T.intent(st, { action = "dig", target = WELL_M, at = "北邊" }, 20), "at 寫的是「北邊」，不是位置，沒挖", "at 寫方位詞")
	local toofar = T.intent(st, { action = "dig", target = WELL_M, at = T.at(vector.offset(north, 0, 0, -6)) }, 20)
	T.check(toofar:find("伸手搆不到，沒挖$"), "那一格太遠，不走過去挖：" .. toofar)
	T.eq(core.get_node(cell).name ~= PIT, true, "北邊還沒開挖")
	core.set_node(vector.offset(base, 1, -1, 0), { name = "island_nodes:stone" })
	local stone = T.intent(st, { action = "dig", target = WELL_M, at = T.at(vector.offset(base, 1, 0, 0)) }, 20)
	T.check(stone:find("不是好挖的土，挖不了井，沒挖$"), "石頭地：" .. stone)
	-- 挖一輪：地上多了一口挖到一半的井，進度記在那一格上
	T.check(at_tail(T.intent(st, { action = "dig", target = WELL_M, at = T.at(north) }, 120), "往下挖了一陣，還沒見到水", cell),
		"挖一輪：" .. tostring(st.wake))
	T.eq(core.get_node(cell).name, PIT, "北邊地上是挖到一半的井")
	local meta = core.get_meta(cell)
	T.eq(meta:get_float("dug_min"), cfg.round_min, "一輪的工都記上了")
	T.eq(T.count(st, DIRT), 0, "還沒挖滿一公尺，沒有土")
	local txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一口挖到一半的井（北就在旁邊，才剛開挖）", 1, true), "快照看得到挖到一半的井：" .. txt)
	local dry = T.act(st, { action = "fill_waterskin", target = T.item(st, "island_items:waterskin_empty"), with = T.cell(st, cell) }, 20)
	T.check(dry:find("沒裝$"), "還沒出水，裝不了：" .. dry)
	T.eq(T.count(st, "island_items:waterskin_empty"), 1, "水囊還是空的")
	-- 挖了三公尺多：快照講得出多深
	local per_m = cfg.hours_per_m * 60
	meta:set_float("dug_min", per_m * 3.4)
	txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一口挖到一半的井（北就在旁邊，約2 個人深）", 1, true), "快照講得出挖多深了：" .. txt)
	-- 只差半輪就見水；換一個人接著挖：target 寫那口挖到一半的井的編號。幾步外的人寫了編號也挖不到（R5），不走過去
	meta:set_float("dug_min", cfg.depth_m * per_m - cfg.round_min / 2)
	local far = T.actor(vector.offset(base, 0, 0, 6), {})
	T.sleep(1)
	local fp = far.obj:get_pos()
	local out = T.act(far, { action = "dig", target = T.cell(far, cell) }, 20)
	T.check(out:find("在北", 1, true) and out:find("伸手搆不到，沒挖$"), "幾步外的井挖不到：" .. out)
	T.check(vector.distance(far.obj:get_pos(), fp) < 0.1, "人沒有走過去")
	T.eq(core.get_node(cell).name, PIT, "井還是挖到一半")
	local st2 = T.actor(vector.offset(base, -1, 0, 0), {}, { weight = 120 })
	T.sleep(1)
	T.check(at_tail(T.act(st2, { action = "dig", target = T.cell(st2, cell) }, 120), "挖到水了，井底滲出清水", cell),
		"別人接著挖到見水：" .. tostring(st2.wake))
	T.eq(core.get_node(cell).name, WELLN, "成了一口井")
	T.eq(T.count(st2, DIRT), 1, "挖完最後一公尺，得到一擔土")
	T.remove(st2)
	local done = T.intent(st, { action = "dig", target = WELL_M, at = T.at(north) }, 20)
	T.check(done:find("已經是一口出水的井了，沒挖$"), "出水的井不用再挖：" .. done)
	-- 井水是淡水
	st.body.water_deficit = 1.6
	T.eq(T.act(st, { action = "drink", target = T.cell(st, cell) }, 20), "打起井水喝了，口不渴了", "喝井水")
	T.check(st.body.water_deficit < 1.0, "喝了真的解渴")
	T.eq(T.act(st, { action = "fill_waterskin", target = T.item(st, "island_items:waterskin_empty"), with = T.cell(st, cell) }, 20),
		"水囊裝滿了", "井邊裝水囊")
	T.eq(T.count(st, "island_items:waterskin_full"), 1, "水囊滿了")
	txt = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(txt:find("一口井（北就在旁邊）", 1, true), "快照看得到井：" .. txt)
	T.check(not txt:find("流水", 1, true), "井不是流水：" .. txt)
	-- 幾步外口渴的人：寫了井的編號也喝不到、世界不替他走；自己走到井邊再喝
	far.body.water_deficit = 1.6
	local thirsty = T.act(far, { action = "drink", target = T.cell(far, cell) }, 40)
	T.check(thirsty:find("伸手搆不到", 1, true), "幾步外喝不到：" .. thirsty)
	T.check(vector.distance(far.obj:get_pos(), fp) < 0.1 and far.body.water_deficit > 1.5, "沒走過去、沒喝到")
	T.intent(far, { action = "walk", target = T.cell(far, cell) }, 60)
	T.eq(T.act(far, { action = "drink", target = T.cell(far, cell) }, 40), "打起井水喝了，口不渴了", "自己走到井邊喝")
	T.remove(far)
	local guide = island_guide.lookup("井")
	T.check(guide:find("dig", 1, true) and guide:find(cfg.depth_m .. " 公尺", 1, true), "通則查得到井怎麼挖：" .. guide)
	-- 井水比溪水乾淨（SPEC §4.1）：數字在身體模型的水源表，通則照它印
	local W = island_body.WATER
	T.check(W.well.ill_per_l > 0 and W.well.ill_per_l * 3 < W.stream.ill_per_l, "井水的發病機率遠低於溪水，但不是零")
	T.check(guide:find(("約 1/%d"):format(math.floor(W.stream.ill_per_l / W.well.ill_per_l + 0.5)), 1, true),
		"通則講得出井水比溪水乾淨多少：" .. guide)
	T.remove(st)
end)

case("柴會燒掉：一根燒到熄剩一截殘柴；殘柴只燒十分之一久、燒完什麼都不剩；沒燒完就熄的照剩下的算", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	local F = island_nodes.FIRE
	local FIRE, BR, STUB = "island_nodes:campfire", F.whole_item, F.stub_item
	local g = T.flat(-100, -400, 8)
	local st = T.actor(g, { { name = "island_items:flint_steel", count = 1 }, { name = BR, count = 2 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local function fire_at()
		local at = core.find_node_near(base, 2, { FIRE })
		T.check(at, "旁邊有一堆火")
		return at
	end
	-- 上一段留在地上的柴清掉，下一段才數得準
	local function clear_ground()
		for _, o in ipairs(core.get_objects_inside_radius(base, 4)) do
			local le = o:get_luaentity()
			if le and le.name == "__builtin:item" then
				o:remove()
			end
		end
	end
	-- 把火快轉到燒完的時刻（熄滅的時刻記在世界時鐘上，不是引擎的計時器）
	local function burn_out(at)
		core.get_meta(at):set_float("out_at", island_clock.now())
		T.wait(function() return core.get_node(at).name ~= FIRE end, 10, "火燒到熄")
		T.sleep(1)
	end
	local function left_at(at, item)
		return on_ground(at, item, 2)
	end
	-- 生火（D70）：with＝火石＋哪一樣柴、at＝生在哪一格；四堆火各生在一格
	local E, W, SO, SE = vector.offset(base, 1, 0, 0), vector.offset(base, -1, 0, 0), vector.offset(base, 0, 0, 1), vector.offset(base, 1, 0, 1)
	local function lit(fuel, pos, what)
		local w = fire_at_cell(st, fuel, pos)
		T.check(at_tail(w, "火生起來了", pos), what .. "：" .. tostring(w))
	end
	-- 完好的一根：燒到熄，剩一截殘柴，不是一根完好的柴
	lit(BR, E, "用一根枝柴生火")
	T.eq(T.count(st, BR), 1, "用掉一根")
	local at = fire_at()
	local full_secs = core.get_meta(at):get_float("burn_s")
	burn_out(at)
	T.eq(left_at(at, STUB), 1, "燒到熄剩一截殘柴")
	T.eq(left_at(at, BR), 0, "沒有完好的柴留下")
	-- 殘柴：撿得起來、通則講得出它是什麼、指名用它生火只燒十分之一久、燒完什麼都不剩
	pick_drop(st, STUB, at)
	T.eq(T.count(st, STUB), 1, "撿起殘柴")
	local briefs = table.concat(island_actors.snapshot(st)["通則"] or {}, "｜")
	T.check(briefs:find("殘柴", 1, true) and briefs:find("燒完什麼都不剩", 1, true), "快照的通則欄講得出殘柴是什麼：" .. briefs)
	lit(STUB, W, "用殘柴生火")
	T.eq(T.count(st, STUB), 0, "殘柴用掉了")
	T.eq(T.count(st, BR), 1, "完好的那根沒動")
	at = fire_at()
	T.check(math.abs(core.get_meta(at):get_float("burn_s") - full_secs * F.stub_frac) < 0.01,
		"殘柴的火只燒 " .. F.stub_frac .. " 倍久（" .. core.get_meta(at):get_float("burn_s") .. " 對 " .. full_secs .. "）")
	burn_out(at)
	T.eq(left_at(at, STUB) + left_at(at, BR), 0, "殘柴燒完什麼都不剩")
	-- 完好的一根燒到一半熄掉（雨澆熄走的是同一條路）：剩五成＝五截，加上本來會剩的一截
	lit(BR, SO, "再生一堆")
	T.eq(T.count(st, BR), 0, "用的是完好的枝柴")
	at = fire_at()
	core.get_meta(at):set_float("out_at", island_clock.now() + full_secs * 0.5)
	island_nodes.fire_out(at, true)
	T.sleep(1)
	T.eq(left_at(at, STUB), 6, "燒到一半熄掉：剩六截殘柴")
	T.eq(left_at(at, BR), 0, "不是完好的柴")
	-- 手上沒柴了
	T.eq(T.act(st, { action = "start_fire", with = T.item(st, FLINT), at = T.at(SE) }, 40), "with 沒寫柴，沒生火", "沒有柴：地上的殘柴不替他撿")
	-- 剛生起來就熄：還是完好的一根
	clear_ground()
	island_actors.add_raw(st, BR, 1)
	lit(BR, SE, "再生一堆")
	at = fire_at()
	core.get_meta(at):set_float("out_at", island_clock.now() + full_secs)
	island_nodes.fire_out(at, true)
	T.sleep(1)
	T.eq(left_at(at, BR), 1, "還沒燒到：完好的一根")
	T.eq(left_at(at, STUB), 0, "沒有變成殘柴")
	clear_ground()
	-- 灶：殘柴在灶裡一樣只燒十分之一，灶的倍率照舊
	local stove = vector.offset(base, 0, 0, -1)
	core.set_node(stove, { name = "island_nodes:stove" })
	island_actors.add_raw(st, STUB, 1)
	T.sleep(1)
	T.check(at_tail(fire_in(st, STUB, stove), "灶裡的火生起來了", stove), "殘柴生在灶裡：" .. tostring(st.wake))
	local ratio = core.registered_nodes["island_nodes:stove_lit"]._burn_s / core.registered_nodes[FIRE]._burn_s
	T.check(math.abs(core.get_meta(stove):get_float("burn_s") - full_secs * ratio * F.stub_frac) < 0.01, "灶裡的殘柴：灶的倍率 × 十分之一")
	core.get_meta(stove):set_float("out_at", island_clock.now())
	T.wait(function() return core.get_node(stove).name == "island_nodes:stove" end, 10, "灶裡的殘柴燒完")
	T.sleep(1)
	T.eq(on_ground(stove, STUB, 2) + on_ground(stove, BR, 2), 0, "灶裡的殘柴燒完也什麼都不剩")
	T.check(island_guide.lookup("殘柴"):find("10 分之一", 1, true), "通則查得到殘柴：" .. island_guide.lookup("殘柴"))
	T.remove(st)
end)

-- 添柴（SPEC §3.5.1 添柴）：燒著的火（營火、灶裡的火、餘燼）添柴不用火石；有上限；熄的時候照添進去的算剩多少
case("添柴（add_fuel）：寫哪一堆火、哪一樣柴；延長、不耗火石、生火永遠另生一堆、上限、原木要火旺、餘燼也添得起來、兩堆火寫哪堆添哪堆、不在手邊不走過去；沒寫、寫名字都不添；下雨照堆著的柴留下；灶裡一樣", function()
	local F = island_nodes.FIRE
	local FIRE, BR, STUB, POLE, LOG, FLINT = "island_nodes:campfire", F.whole_item, F.stub_item,
		"island_items:bamboo_pole", "island_items:log", "island_items:flint_steel"
	local g = T.flat(-100, -480, 8)
	local st = T.actor(g, { { name = FLINT, count = 1 }, { name = BR, count = 8 }, { name = POLE, count = 1 },
		{ name = LOG, count = 1 } }, { weight = 120 })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	base.y = g.y -- 站的那一格（腳的高度剛好在兩格交界，四捨五入會落到地面那一格）
	local per = core.registered_nodes[FIRE]._burn_s -- 一根完好的柴在營火裡燒多久（模擬秒）
	local log_frac = island_items.KG[LOG] / island_items.KG[BR] -- 原木照重量算（SPEC §3.5.1 添柴）
	local function flint_used()
		local e = island_actors.entry_by_name(st, FLINT)
		return e and (e.used or 0)
	end
	local function seen_txt()
		return table.concat(island_actors.snapshot(st)["看到"], "｜")
	end
	local function set_left(at, units) -- 把火快轉到「還剩 units 根完好的柴沒燒」
		core.get_meta(at):set_float("out_at", island_clock.now() + units * core.registered_nodes[core.get_node(at).name]._burn_s)
	end
	local function fires_near()
		return core.find_nodes_in_area(vector.offset(base, -3, -2, -3), vector.offset(base, 3, 2, 3), { "group:fire" })
	end
	local function clear_ground()
		for _, o in ipairs(core.get_objects_inside_radius(base, 5)) do
			local le = o:get_luaentity()
			if le and le.name == "__builtin:item" then o:remove() end
		end
	end
	-- 添柴（D70）：target＝那堆火的編號、with＝身上哪一樣柴
	local function add(fire, fuel, want, what)
		T.eq(T.act(st, { action = "add_fuel", target = T.cell(st, fire), with = T.item(st, fuel) }, 60), want, what)
	end
	local at = vector.offset(base, 1, 0, 0)
	T.check(at_tail(fire_at_cell(st, BR, at), "火生起來了", at), "先生一堆火：" .. tostring(st.wake))
	T.eq(core.get_node(at).name, FIRE, "東邊那一格是火")
	T.eq(flint_used(), 1, "生火用了一次火石")
	T.check(seen_txt():find("燒得正旺", 1, true), "剛生的火燒得正旺：" .. seen_txt())
	-- 生火永遠是生一堆新的火：身邊有火也一樣（Ken：可能就是想生好幾堆火）；身邊有火＝拿它引火，不耗火石（SPEC §3.5.1 取火）
	local second = vector.offset(base, -1, 0, 0)
	T.check(at_tail(T.act(st, { action = "start_fire", with = T.cell(st, at) .. " " .. T.item(st, BR), at = T.at(second) }, 40),
		"火生起來了", second), "身邊有火，生火還是另生一堆（with 寫那堆火＝引火）：" .. tostring(st.wake))
	T.eq(#fires_near(), 2, "兩堆火")
	T.eq(flint_used(), 1, "引火不耗火石")
	for _, p in ipairs(fires_near()) do
		if not vector.equals(p, at) then core.remove_node(p) end
	end
	-- 添柴：火多燒一根柴的時間，不用火石，不另生一堆
	local out0 = core.get_meta(at):get_float("out_at")
	-- 沒寫哪一堆火（R1）、對象寫名字（R2）、沒寫用哪一樣柴（R9：列出身上的，不替他挑）：都沒添
	T.eq(T.act(st, { action = "add_fuel", with = T.item(st, BR) }, 20), "沒寫要添哪一堆火，沒添柴", "沒寫哪一堆火：身邊只有一堆也不替他挑")
	T.eq(T.intent(st, { action = "add_fuel", target = "火", with = T.item(st, BR) }, 20), "對象寫的是「火」，沒有編號，沒添柴", "寫了名字")
	local nofuel = T.act(st, { action = "add_fuel", target = T.cell(st, at) }, 20)
	T.check(nofuel:find("^with 沒寫柴；身上的柴有 ") and nofuel:find("沒添柴$"), "沒寫用哪一樣柴：" .. nofuel)
	T.eq(core.get_meta(at):get_float("out_at"), out0, "火沒有多燒")
	T.eq(T.count(st, BR), 6, "柴沒動")
	add(at, BR, "把枝柴添進了火裡，燒得正旺", "添一根枝柴")
	T.check(math.abs(core.get_meta(at):get_float("out_at") - out0 - per) < 1, "燒完的時刻往後延一根柴的時間（模擬秒）")
	T.eq(flint_used(), 1, "添柴不耗火石")
	T.eq(T.count(st, BR), 5, "用掉一根枝柴")
	T.eq(#fires_near(), 1, "還是只有一堆火")
	-- 登記表照火記的時刻算燒完
	local rec
	for _, r in ipairs(island_core.fires.list()) do
		if vector.equals(r, at) then rec = r end
	end
	T.check(rec and math.abs(rec.out - core.get_meta(at):get_float("out_at")) < 1, "火的登記表記的是延後的時刻")
	-- 身上沒有火石也添得了；指名竹竿就添竹竿
	island_actors.take_from_held(st, FLINT, 1)
	add(at, POLE, "把竹竿添進了火裡，燒得正旺", "沒火石也添得了柴")
	T.eq(T.count(st, POLE), 0, "竹竿添進去了")
	-- 上限：看的是添之前——還不到三根就添得進去（添完可以超過），已經三根以上＝放不下、柴還在身上
	T.check(island_nodes.fuel_left(at) < F.max_fuel, "火上還不到三根：" .. island_nodes.fuel_left(at))
	add(at, BR, "把枝柴添進了火裡，燒得正旺", "還不到上限：添得進去")
	T.check(island_nodes.fuel_left(at) > F.max_fuel, "添完超過三根：" .. island_nodes.fuel_left(at))
	add(at, BR, "火上的柴已經堆滿了，放不下這根枝柴，柴沒添進去", "堆滿了")
	T.eq(T.count(st, BR), 4, "柴沒用掉")
	-- 原木：火小了添不進去；燒得正旺才添得進去，照重量多燒
	set_left(at, 0.3)
	T.check(seen_txt():find("火小了", 1, true), "柴快燒完：火小了：" .. seen_txt())
	add(at, LOG, "火不夠大，整根原木燒不起來，柴沒添進去", "火小了，原木添不進去")
	T.eq(T.count(st, LOG), 1, "原木還在身上")
	set_left(at, 1)
	add(at, LOG, "把原木添進了火裡，燒得正旺", "火旺，原木添得進去")
	T.eq(T.count(st, LOG), 0, "原木添進去了")
	T.check(math.abs(island_nodes.fuel_left(at) - 1 - log_frac) < 0.02,
		("原木燒得了 %.0f 根枝柴那麼久：火上 %.2f 根"):format(log_frac, island_nodes.fuel_left(at)))
	-- 餘燼：快熄了，添柴就燒起來，不用火石（身上已經沒火石）
	set_left(at, F.stub_frac * 0.5)
	T.check(seen_txt():find("快熄了，只剩餘燼", 1, true), "只剩餘燼：" .. seen_txt())
	add(at, BR, "把枝柴添進了火裡，燒得正旺", "餘燼添柴燒起來")
	T.eq(core.get_node(at).name, FIRE, "火還在")
	-- 身邊兩堆火：寫哪一堆的編號就添哪一堆
	local opp = vector.subtract(vector.multiply(base, 2), at) -- 人的另一邊
	core.set_node(opp, { name = FIRE })
	island_nodes.light_fire(opp, per * 0.3, 1)
	local dx, dz = opp.x - base.x, opp.z - base.z
	local word = dz < 0 and "北" or dz > 0 and "南" or dx > 0 and "東" or "西"
	local before, before_at = island_nodes.fuel_left(opp), island_nodes.fuel_left(at)
	add(opp, BR, "把枝柴添進了火裡，燒得正旺", "寫了" .. word .. "邊那一堆的編號就添那一堆")
	T.check(island_nodes.fuel_left(opp) > before + 0.9, "添進的是" .. word .. "邊那一堆")
	T.check(island_nodes.fuel_left(at) <= before_at, "另一堆沒有多柴")
	core.remove_node(opp)
	-- 下雨澆熄：照堆著還沒燒的柴留下。添過 6 根完好的柴（生火、枝柴×3、竹竿、原木各算一根），還剩 2.5 根沒燒：
	-- 25 截＋每根本來會剩的 6 截＝31 截 → 湊滿 11 截還回完好的一根：兩根、剩 9 截殘柴
	set_left(at, 2.5)
	-- 火還燒著的時候照的那一份輸入：柴、火各是哪個號（下面火熄了之後不再照新的，寫的是這一份的號）
	local br_no = T.item(st, BR)
	local fire_no = T.cell(st, at)
	island_weather.force = { rate = 10, temp = 26, wind = 3 }
	T.wait(function() return core.get_node(at).name ~= FIRE end, 15, "露天的火被雨澆熄")
	island_weather.force = nil
	T.sleep(1)
	T.eq(on_ground(at, BR, 2), 2, "還回兩根完好的柴")
	local stubs = on_ground(at, STUB, 2)
	T.check(stubs >= 8 and stubs <= 9, "剩八、九截殘柴（等雨的那幾秒也在燒）：" .. stubs)
	clear_ground()
	-- 火熄了：添柴照實講、不替他生火；生火要取火的東西
	local out = T.intent(st, { action = "add_fuel", target = fire_no, with = br_no }, 20)
	T.eq(out, fire_no .. " 火已經熄了，沒添柴", "火熄了還寫它的舊編號：照實講它熄了，添柴不替他生火")
	-- 每個動作同一句：煮飯的對象、加工的 with 寫了那堆熄了的火也一樣（不講成「不是燒著的火」「用不上的東西」）
	out = T.intent(st, { action = "cook_rice", target = fire_no, with = br_no }, 20)
	T.check(out:find("^" .. fire_no:gsub("%p", "%%%0") .. " 火已經熄了，"), "煮飯寫熄了的火：" .. out)
	out = T.intent(st, { action = "craft", target = T.method("iron_pot_boil_1"), with = fire_no .. " " .. br_no }, 20)
	T.check(out:find("^" .. fire_no:gsub("%p", "%%%0") .. " 火已經熄了，"), "加工的 with 寫熄了的火：" .. out)
	T.eq(T.count(st, BR), 2, "柴沒用掉")
	T.eq(#fires_near(), 0, "沒有火")
	T.eq(T.act(st, { action = "start_fire", with = T.item(st, BR), at = T.at(vector.offset(base, 0, 0, 1)) }, 40), "with 沒寫取火的東西，沒生火", "火熄了、沒火石＝沒東西可點")
	-- 灶：添柴延長的是灶的時間（一根 12 小時），燒完照添進去的根數剩殘柴
	local stove = vector.offset(base, 0, 0, -1)
	core.set_node(stove, { name = "island_nodes:stove" })
	island_actors.add_raw(st, FLINT, 1)
	island_actors.add_raw(st, BR, 1)
	T.sleep(1)
	T.check(at_tail(fire_in(st, BR, stove), "灶裡的火生起來了", stove), "灶裡生火：" .. tostring(st.wake))
	local sper = core.registered_nodes["island_nodes:stove_lit"]._burn_s
	local sout = core.get_meta(stove):get_float("out_at")
	add(stove, BR, "把枝柴添進了灶裡的火，燒得正旺", "往灶裡添柴")
	T.check(math.abs(core.get_meta(stove):get_float("out_at") - sout - sper) < 1, "灶裡添一根多燒 12 小時")
	T.eq(flint_used(), 1, "灶裡添柴也不耗火石")
	core.get_meta(stove):set_float("out_at", island_clock.now())
	T.wait(function() return core.get_node(stove).name == "island_nodes:stove" end, 10, "灶裡的柴燒完，灶還在")
	T.sleep(1)
	T.eq(on_ground(stove, STUB, 2), 2, "兩根完好的柴燒完剩兩截殘柴")
	-- 看得到火、不在身邊（R5）：回報它在哪、不替他走過去；自己走到再添
	local far = vector.offset(base, 8, 0, 0)
	core.set_node(far, { name = FIRE })
	island_nodes.light_fire(far, per * 0.3, 1)
	T.sleep(1)
	local p0, far_left = st.obj:get_pos(), island_nodes.fuel_left(far)
	local toofar = T.act(st, { action = "add_fuel", target = T.cell(st, far), with = T.item(st, BR) }, 20)
	T.check(toofar:find("在東 8 公尺外", 1, true) and toofar:find("伸手搆不到，柴沒添進去$"), "幾步外的火添不到：" .. toofar)
	T.check(vector.distance(st.obj:get_pos(), p0) < 0.1, "人沒有走過去")
	T.eq(T.count(st, BR), 1, "柴還在身上")
	T.check(island_nodes.fuel_left(far) <= far_left, "那堆火沒有多柴")
	T.intent(st, { action = "walk", target = T.cell(st, far) }, 60)
	add(far, BR, "把枝柴添進了火裡，燒得正旺", "自己走到火邊再添")
	T.check(vector.distance(st.obj:get_pos(), far) < island_actors.NEAR_M, "人走到了火邊")
	core.remove_node(far)
	T.check(island_guide.lookup("火"):find("add_fuel", 1, true), "通則講得出添柴：" .. island_guide.lookup("火"))
	T.remove(st)
end)

case("炭坑燒炭：挖坑寫做法編號＋哪一格、燒炭的 with 寫炭坑與取火的東西、開坑寫炭坑的編號；悶滿時數扒開取炭；太早扒開、被大雨沖開只剩燒成的部分；木炭當柴燒得久、燒成灰", function()
	local C = island_items.CHARCOAL
	local LOG, DIRT, FLINT, COAL = "island_items:log", C.cover, "island_items:flint_steel", C.item
	local g = T.flat(-50, -420, 8)
	local st = T.actor(g, { { name = FLINT, count = 1 } }, { weight = 300 }) -- 背得動 150 公斤：三坑的炭加一擔土都在手上，不必數地上
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local pit = vector.offset(base, 0, -1, -1)
	local roof = vector.offset(pit, 0, 4, 0)
	local t_saved = island_clock.now()
	local function logs_at_feet()
		core.add_item(base, LOG .. " 10")
		core.add_item(base, LOG .. " 8")
		T.sleep(1)
	end
	local function seen()
		return table.concat(island_actors.snapshot(st)["看到"], "｜")
	end
	-- 把悶燒的起點往前撥 hours 小時（點火的時刻記在坑上、拿世界時鐘算，不必真的等）
	local function burned_for(hours)
		core.get_meta(pit):set_float("start_s", island_clock.now() - hours * 3600)
	end
	local PIT_M = T.method("dig:charcoal_pit")
	local north = vector.offset(base, 0, 0, -1)
	local E, W, SO = vector.offset(base, 1, 0, 0), vector.offset(base, -1, 0, 0), vector.offset(base, 0, 0, 1)
	-- 燒炭（D70）：with＝那個炭坑、取火的東西、腳邊的原木每一堆、手上蓋坑的土
	local function burn(with_flint)
		return T.craft(st, "charcoal_log", { ground = true,
			extra = T.cell(st, pit) .. (with_flint and (" " .. T.item(st, FLINT)) or "") })
	end
	-- 開坑（D70）：target＝那個炭坑的編號
	local function open()
		return T.act(st, { action = "dig", target = T.cell(st, pit) }, 60)
	end
	local ok, err = pcall(function()
	-- 挖坑：target＝挖炭坑的做法編號、at＝挖在哪一格。沒寫哪一格（R1）、寫名字（R2）、太遠（R5）都不挖；挖出來的一擔土到手上
	T.eq(T.intent(st, { action = "dig", target = PIT_M }, 20), "沒寫要挖哪一格，沒挖", "沒寫挖哪一格")
	T.eq(T.intent(st, { action = "dig", target = "炭坑", at = T.at(north) }, 20), "對象寫的是「炭坑」，沒有編號，沒挖", "寫了名字")
	local toofar = T.intent(st, { action = "dig", target = PIT_M, at = T.at(vector.offset(north, 0, 0, -6)) }, 20)
	T.check(toofar:find("伸手搆不到，沒挖$"), "那一格太遠，不走過去挖：" .. toofar)
	T.eq(T.count(st, DIRT), 0, "還沒挖")
	T.check(at_tail(T.intent(st, { action = "dig", target = PIT_M, at = T.at(north) }, 40), "挖好了一個炭坑", pit), "挖炭坑：" .. tostring(st.wake))
	T.eq(core.get_node(pit).name, C.pit, "北邊地上是一個空的炭坑")
	T.eq(T.count(st, DIRT), 1, "挖出來的一擔土在手上")
	T.check(seen():find("一個挖好的炭坑（北就在旁邊）", 1, true), "快照看得到空的炭坑：" .. seen())
	local dug = T.intent(st, { action = "dig", target = PIT_M, at = T.at(north) }, 20)
	T.check(dug:find("已經是一個炭坑了，沒挖$"), "已經有坑：" .. dug)
	-- 空的炭坑沒東西可扒：對象寫它的編號＝照實講它不是挖得了的東西
	local empty = open()
	T.check(empty:find("沒挖$"), "空坑扒不出東西：" .. empty)
	-- 木頭不夠：照實講缺什麼
	T.eq(burn(true), "with 沒寫原木，什麼也沒做", "沒有原木")
	-- with 沒寫取火的東西：點不著，材料不動
	logs_at_feet()
	T.check(burn(false):find("^with 沒寫取火的東西；身上的取火的東西有 %[%d+%] 火石"), "身上有火石、沒寫：列出來，不替他用（R9）：" .. tostring(st.wake))
	st.held = { { name = DIRT, count = 1 } }
	T.eq(burn(false), "with 沒寫取火的東西，什麼也沒做", "沒有火種")
	T.eq(on_ground(base, LOG), 18, "原木還在腳邊")
	island_actors.add_raw(st, FLINT, 1)
	-- with 沒寫炭坑：世界不替他找身邊的坑
	local nopit = T.craft(st, "charcoal_log", { ground = true, extra = T.item(st, FLINT) })
	T.eq(nopit, "with 沒寫炭坑，什麼也沒做", "沒寫哪一個炭坑")
	T.eq(core.get_node(pit).name, C.pit, "坑還是空的")
	-- 有頂遮著（這一段不受天氣影響）：原木 18 根在腳邊＋手上一擔土，堆進坑、點火、蓋土
	core.set_node(roof, { name = "island_nodes:thatch_roof" })
	T.eq(burn(true), "木頭堆進炭坑、點著了火，蓋上了土", "燒炭")
	T.eq(core.get_node(pit).name, C.pit_lit, "坑蓋上土在悶燒")
	T.eq(on_ground(base, LOG), 0, "18 根原木都用掉了")
	T.eq(T.count(st, DIRT), 0, "那擔土蓋在坑上")
	T.check(seen():find("一個蓋著土的炭坑（北就在旁邊，冒著煙）", 1, true), "快照：悶燒的坑冒著煙：" .. seen())
	logs_at_feet() -- 下一坑的原木先放在腳邊（悶燒的坑不收，這 18 根留到下面「再燒一坑」）
	island_actors.add_raw(st, DIRT, 1)
	local busy = burn(true)
	T.check(busy:find("已經蓋上土在悶燒了，什麼也沒做$"), "悶燒的坑不能再裝：" .. busy)
	T.eq(on_ground(base, LOG), 18, "原木沒動")
	island_actors.take_from_held(st, DIRT, 1)
	-- 悶滿 48 小時：不冒煙了；扒開得整坑的炭（期望 100 斤、上下一成），土拿回來，坑還在
	burned_for(C.burn_h + 1)
	T.check(seen():find("一個蓋著土的炭坑（北就在旁邊，不冒煙了）", 1, true), "快照：燒透了不冒煙：" .. seen())
	local want = C.yield_jin(C.load_by_id("log"), core.get_meta(pit):get_int("seed"), 1)
	T.check(want >= 90 and want <= 110, "一坑原木出炭 " .. want .. " 斤")
	T.eq(open(), "扒開了炭坑，取出了木炭 " .. want .. " 斤", "開坑取炭")
	T.eq(T.count(st, COAL), want, "炭在手上")
	T.eq(T.count(st, DIRT), 1, "蓋坑的土拿回來了")
	T.eq(core.get_node(pit).name, C.pit, "坑還在，可以再燒")
	-- 太早扒開：燒一天（一半）就扒開，一見風沒燒成的燒成灰，只剩一半左右
	local coal_before = T.count(st, COAL)
	T.eq(burn(true), "木頭堆進炭坑、點著了火，蓋上了土", "再燒一坑")
	burned_for(C.burn_h / 2)
	local w = open()
	T.check(w:find("扒開了炭坑，裡面還沒燒透", 1, true), "太早扒開：" .. w)
	local early = T.count(st, COAL) - coal_before
	T.check(early >= 40 and early <= 62, "燒一半只得約一半：" .. early .. " 斤")
	-- 悶燒時碰上大雨日、頭上沒遮：蓋的土被沖開，只剩沖開之前燒成的
	core.remove_node(roof)
	T.set_day(400)
	local heavy
	for d = island_clock.day() - 3, 1, -1 do
		if island_weather.heavy_days(d, d + 1) == 1 then
			heavy = d
			break
		end
	end
	T.check(heavy, "四百天內找得到一個大雨日")
	coal_before = T.count(st, COAL)
	logs_at_feet()
	T.eq(burn(true), "木頭堆進炭坑、點著了火，蓋上了土", "露天燒一坑")
	-- 點火的時刻撥到那個大雨日的前一個小時：燒了一小時就被沖開
	core.get_meta(pit):set_float("start_s", heavy * 86400 - 3600)
	T.check(seen():find("一個炭坑（北就在旁邊，蓋的土被雨沖開了）", 1, true), "快照：被雨沖開：" .. seen())
	w = open()
	T.check(w:find("蓋的土被雨沖開過", 1, true), "被雨沖開過：" .. w)
	T.check(T.count(st, COAL) - coal_before <= 5, "只剩一點點炭：" .. (T.count(st, COAL) - coal_before))
	-- 木炭當柴：with 寫木炭，一堆用 3 斤，燒得比一根枝柴久 1.8 倍；燒到熄只剩灰（撥過日子，天氣固定成不下雨）
	island_weather.force = { rate = 0, temp = 20, wind = 2 }
	coal_before = T.count(st, COAL)
	T.check(at_tail(fire_at_cell(st, COAL, E), "火生起來了", E), "用木炭生火：" .. tostring(st.wake))
	T.eq(coal_before - T.count(st, COAL), 3, "一堆用掉 3 斤")
	local fire = core.find_node_near(base, 2, { "island_nodes:campfire" })
	T.check(fire, "旁邊有一堆火")
	T.eq(island_nodes.fire_fuel(fire), COAL, "火上記著燒的是木炭")
	T.check(math.abs(core.get_meta(fire):get_float("burn_s")
		- core.registered_nodes["island_nodes:campfire"]._burn_s * 1.8) < 0.01, "炭火燒一根枝柴的 1.8 倍久")
	-- 被澆熄在一半：還沒燒掉的一斤多變回木炭（3 斤 × 剩五成＝1 斤，捨去）
	core.get_meta(fire):set_float("out_at", island_clock.now() + core.get_meta(fire):get_float("burn_s") * 0.5)
	island_nodes.fire_out(fire, true)
	T.sleep(1)
	T.eq(on_ground(fire, COAL, 2), 1, "澆熄在一半：剩下的變回 1 斤木炭")
	T.eq(on_ground(fire, island_nodes.FIRE.stub_item, 2), 0, "木炭不留殘柴")
	pick_drop(st, COAL, fire)
	T.check(at_tail(fire_at_cell(st, COAL, W), "火生起來了", W), "再生一堆炭火：" .. tostring(st.wake))
	fire = core.find_node_near(base, 2, { "island_nodes:campfire" })
	core.get_meta(fire):set_float("out_at", island_clock.now())
	T.wait(function() return core.get_node(fire).name ~= "island_nodes:campfire" end, 10, "炭火燒到熄")
	T.sleep(1)
	T.eq(on_ground(fire, COAL, 2) + on_ground(fire, island_nodes.FIRE.stub_item, 2), 0, "炭火燒完什麼都不剩")
	-- 不夠一堆：照實講
	st.held = { { name = FLINT, count = 1 }, { name = COAL, count = 2 } }
	local few = fire_at_cell(st, COAL, SO, 20)
	T.check(few:find("不夠生一堆火（一堆要 3 個），沒生火$"), "兩斤不夠：" .. few)
	-- with 寫枝柴就燒枝柴，木炭留著（世界不替他換一樣柴）
	island_actors.add_raw(st, "island_items:branches", 1)
	island_actors.add_raw(st, COAL, 5)
	T.check(at_tail(fire_at_cell(st, BRANCH, SO), "火生起來了", SO), "寫枝柴：" .. tostring(st.wake))
	T.eq(T.count(st, "island_items:branches"), 0, "用的是枝柴")
	T.eq(T.count(st, COAL), 7, "木炭沒動")
	-- 通則
	local guide = island_guide.lookup("炭坑")
	T.check(guide:find("dig", 1, true) and guide:find(C.burn_h .. " 個小時", 1, true), "通則查得到炭坑：" .. guide)
	guide = island_guide.lookup("木炭")
	T.check(guide:find("燒炭", 1, true) and guide:find("原木×18", 1, true) and guide:find("約得木炭 100 斤", 1, true),
		"通則查得到木炭怎麼燒：" .. guide)
	end)
	island_weather.force = nil
	island_clock.advance(t_saved - island_clock.now())
	T.remove(st)
	if not ok then
		error(err, 0)
	end
end)

-- 同一件事的另外兩個動作（生火那一條在 cases_fire.lua）：at 寫成「地勢」欄那一格實心的地
case("擺構件、就地砌的 at 寫成地面那一格：回報講那一格是實心的什麼、它正上方那一格的座標與狀況，世界什麼都不做；寫正上方那一格才擺得下、砌得起來", function()
	local p = T.flat(-260, 170, 6)
	local st = T.actor(p, { { name = WALL, count = 1 }, { name = "island_items:dirt_pile", count = 2 }, { name = "island_items:thatch", count = 1 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	local north, east = vector.offset(base, 0, 0, -1), vector.offset(base, 1, 0, 0)
	local north_ground, east_ground = vector.offset(north, 0, -1, 0), vector.offset(east, 0, -1, 0)
	-- 擺構件
	T.eq(put(st, WALL, north_ground), T.at(north_ground) .. " 那一格是實心的草地，要擺在空的格子裡，它正上方 " .. T.at(north) .. " 是空的，沒擺",
		"place 的 at 寫地面那一格")
	T.eq(core.get_node(north).name, "air", "沒有替他擺到上面那一格")
	T.eq(core.get_node(north_ground).name, "island_nodes:grass", "地沒動")
	T.eq(T.count(st, WALL), 1, "牆還在身上")
	T.check(placed(put(st, WALL, north), "竹牆", north), "place 的 at 寫地面正上方那一格：" .. tostring(st.wake))
	-- 就地砌
	T.eq(T.craft(st, "earth_wall", { at = east_ground }),
		T.at(east_ground) .. " 那一格是實心的草地，要做在空的格子裡，它正上方 " .. T.at(east) .. " 是空的，什麼也沒做", "craft 就地砌的 at 寫地面那一格")
	T.eq(core.get_node(east).name, "air", "沒有替他砌到上面那一格")
	T.eq(core.get_node(east_ground).name, "island_nodes:grass", "地沒動")
	T.eq(T.count(st, "island_items:dirt_pile"), 2, "土沒動")
	local made = T.craft(st, "earth_wall", { at = east })
	T.check(built(made, "土牆", east), "craft 就地砌的 at 寫地面正上方那一格：" .. made)
	T.remove(st)
	core.remove_node(north)
	core.remove_node(east)
end)
