-- 套車、牽著牛車走（SPEC §3.5.4）。車本身的資料與算法在 island_items/cart.lua。
-- 牽牛是養牲口那一套（husbandry.lua 的 lead：繩子、island_animals.led_by），這裡不另做一種牽法。
-- 套車、卸車也是 lead：對象寫「牛車」＝把手上牽著的那頭長成的役牛套上身邊的牛車；
-- 對象寫「卸下牛車」這類字＝把牛從車上卸下來（牛還牽在手上，車停在原地）。
-- 套著哪一輛車記在 st.lead＝{ cart＝牛車那一格, trail＝剛走過的幾格 }；牛＝island_animals.led_by(st.id)。
-- 這一欄不存檔：重開機後車停在原地，牛身上的繩子還在，人要再牽、再套一次。

local CART = island_cart.CART
local BODY = island_actors.BODY

local CART_REACH_M = 16 -- 這麼近、看得到的牛車會自己走過去（公尺；跟貨箱、地上的東西同一個距離）
local STANDOFF_M = 1.5  -- 走到車旁邊時停在多遠（公尺）
local TRAIL_MAX = 3     -- 記著剛走過的幾格：牛跟在後一格、車跟在後兩格
local GRADE_SCAN = 10   -- 量坡度時上下各找幾格（再多就當成過不去的陡坡）
-- 對象欄裡講「卸車」的字（其餘＝套車）
local UNYOKE_WORDS = { "卸", "放開", "鬆開", "解開", "解下", "放下" }

-- 牽著車的人怎麼走（island_move 的參數）：牛上得去的坎才上得去、水不能比輪軸深、要兩格寬
local function cart_body(ox)
	local m = island_animals.move_of(ox._sp)
	return { climb = m.climb, height = BODY.height, float = BODY.float, wade = CART.wade_m, wide = true }
end

local function zh_of(le)
	return island_animals.SPECIES[le._sp].zh
end

-- 現在牽著牛車嗎：回傳 { ox＝拉車的牛, cart＝牛車那一格, trail }；沒套著車＝nil
--（牛脫手了、被放開了、死了，或車不在了，都不算——車留在原地）
function island_actors.leading(st)
	local l = st.lead
	if not l then
		return nil
	end
	local ox = not st.dead and island_animals.led_by(st.id)
	if not ox or not island_cart.is_cart(l.cart) then
		st.lead = nil
		return nil
	end
	l.ox = ox
	return l
end

-- 快照「身體」欄手上牽著什麼的後半句（SPEC §4.2）：套著車才有
function island_actors.cart_zh(st)
	return island_actors.leading(st) and "，牠套著牛車" or nil
end

-- 這輛牛車現在有沒有人牽著
function island_actors.cart_pulled(cpos)
	for _, other in pairs(island_actors.all()) do
		local l = island_actors.leading(other)
		if l and vector.equals(l.cart, cpos) then
			return other
		end
	end
	return nil
end

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
end

-- 走到 at 旁邊再做 then_act；已經在旁邊就直接做
local function go_then(st, pos, at, then_act)
	local dx, dz = pos.x - at.x, pos.z - at.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d <= STANDOFF_M + 0.5 then
		st.act = then_act
	else
		island_actors.walk_to(st, { x = at.x + dx / d * STANDOFF_M, y = pos.y, z = at.z + dz / d * STANDOFF_M }, then_act)
	end
end

local function says(text, words)
	for _, w in ipairs(words) do
		if text:find(w, 1, true) then
			return true
		end
	end
	return false
end

-- 人死了、被拿掉：手上的牲口放開（繩子留在牠身上），車停在原地
function island_actors.drop_lead(st)
	st.lead = nil
	local le = island_animals.led_by(st.id)
	if le then
		island_animals.release(le)
	end
end

-- lead 的對象講的是牛車：套車、卸車（SPEC §3.5.4）。不是在講牛車＝回傳 false（照牽牲口處理）
function island_actors.lead_cart(st, pos, target)
	if not (target or ""):find("牛車", 1, true) then
		return false
	end
	local l = island_actors.leading(st)
	-- 卸車：牛還牽在手上，車停在原地
	if says(target, UNYOKE_WORDS) then
		if not l then
			idle(st, "手上沒有牽著牛車")
			return true
		end
		local zh = zh_of(l.ox)
		st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = CART.unyoke_s, done = function(st2)
			if not island_actors.leading(st2) then
				st2.wake = "牛車已經不在手上了"
				return
			end
			st2.lead = nil
			st2.wake = "把" .. zh .. "從車上卸下來了，牛車停在這裡；" .. zh .. "還牽在手上"
			island_actors.log_event(st2, "卸下牛車")
		end }
		return true
	end
	-- 套車：手上要牽著一頭長成的役畜（物種資料 draught），身邊要有看得到、沒人牽著的牛車
	if l then
		idle(st, "手上已經牽著牛車了")
		return true
	end
	local cond = island_actors.sight_cond()
	local function seen(p)
		return island_actors.store_seen(pos, p, cond)
	end
	local cpos = island_cart.near(pos, CART_REACH_M, function(p)
		return seen(p) and not island_actors.cart_pulled(p)
	end)
	if not cpos then
		idle(st, island_cart.near(pos, CART_REACH_M, seen) and "那輛牛車已經有人牽著" or "這附近沒看到牛車")
		return true
	end
	local ox = island_animals.led_by(st.id)
	if not ox then
		idle(st, "手上沒有牽著牛，車套不了")
		return true
	end
	if not island_animals.SPECIES[ox._sp].draught then
		idle(st, zh_of(ox) .. "拉不了車")
		return true
	end
	if not island_animals.is_adult(ox) then
		idle(st, zh_of(ox) .. "還沒長成，拉不動車")
		return true
	end
	go_then(st, pos, cpos, { kind = "busy", effort = island_actors.EFFORT.lead, left = CART.yoke_s, done = function(st2)
		if not island_cart.is_cart(cpos) or island_actors.cart_pulled(cpos) then
			st2.wake = "牛車不在那裡了"
			return
		end
		local ox2 = island_animals.led_by(st2.id)
		if ox2 ~= ox then
			st2.wake = "牛已經不在手上了，車沒套成"
			return
		end
		st2.lead = { cart = cpos, trail = {} }
		st2.wake = "把" .. zh_of(ox) .. "套上了牛車，牽在手上"
		island_actors.log_event(st2, "把" .. zh_of(ox) .. "套上牛車")
	end })
	return true
end

-- (x,z) 這一柱的地面（或水面）有多高；從 near_y 上下找。沒載入＝nil；找不到＝±math.huge（高得或深得過不去）
local function surface_y(x, z, near_y)
	x, z, near_y = math.floor(x + 0.5), math.floor(z + 0.5), math.floor(near_y + 0.5)
	for y = near_y + GRADE_SCAN, near_y - GRADE_SCAN, -1 do
		local name = core.get_node({ x = x, y = y, z = z }).name
		if name == "ignore" then
			return nil
		end
		local def = core.registered_nodes[name]
		local g = def and def.groups or {}
		local liquid = def and def.liquidtype and def.liquidtype ~= "none"
		if def and (liquid or (def.walkable and not (g.tree or g.leaves or g.bamboo or g.bush or g.cart or g.buildpart))) then
			return y == near_y + GRADE_SCAN and math.huge or y
		end
	end
	return -math.huge
end

-- 往 (ux,uz) 方向的坡度（上坡為正）：腳下和前面 grade_window_m 公尺兩處實際地面的高低差 ÷ 水平距離。
-- 量的是現在的地（挖過、填過的都算），所以路是修得出來的
function island_actors.grade(pos, ux, uz)
	local w = CART.grade_window_m
	local h0 = surface_y(pos.x, pos.z, pos.y)
	local h1 = surface_y(pos.x + ux * w, pos.z + uz * w, pos.y)
	if not h0 or not h1 or h0 ~= h0 or math.abs(h0) == math.huge then
		return 0 -- 還沒載入、腳下量不出來：當平地（走到了再量）
	end
	return (h1 - h0) / w
end

-- 牽著牛車時這一段路怎麼走（只牽著牲口、沒套車不在這裡：不拖慢人，husbandry）。wp＝正要走向的那一點。
-- 回傳 速度上限（公尺／模擬秒）, island_move 的參數；走不了回傳 nil, nil, 原因（一句話）
function island_actors.lead_move(st, l, pos, wp)
	local dx, dz = wp.x - pos.x, wp.z - pos.z
	local d = math.sqrt(dx * dx + dz * dz)
	local grade = d > 0.5 and island_actors.grade(pos, dx / d, dz / d) or 0
	local load_kg = island_crate.kg(l.cart)
	local v, why = island_cart.pull(load_kg, grade, island_animals.kg_now(l.ox))
	if not v then
		local loaded = load_kg > 0 and "車上載著東西，" or ""
		return nil, nil, why == "up" and ("這段上坡太陡，" .. loaded .. "牛拉不上去")
			or ("這段下坡太陡，" .. loaded .. "牛撐不住車")
	end
	return v, cart_body(l.ox)
end

-- 人走了一步之後，把牛和車帶到他後面：牛在他剛走過的前一格、車再後一格。
-- 車只挪到人真的走過的格子，所以不會穿牆、不會上樹
local function cell_of(p)
	return { x = math.floor(p.x + 0.5), y = math.floor(p.y + 0.51), z = math.floor(p.z + 0.5) }
end
local function on_ground(c)
	local below = core.registered_nodes[core.get_node({ x = c.x, y = c.y - 1, z = c.z }).name]
	return below and below.walkable and (below.groups.cart or 0) == 0
end
function island_actors.drag(st, pos, yaw)
	local l = island_actors.leading(st)
	if not l then
		return
	end
	local trail = l.trail
	local c = cell_of(pos)
	local last = trail[#trail]
	if last and last.x == c.x and last.z == c.z then
		return
	end
	trail[#trail + 1] = c
	while #trail > TRAIL_MAX do
		table.remove(trail, 1)
	end
	local ox_c = trail[#trail - 1]
	if ox_c then
		local y = island_move.stand(ox_c.x, ox_c.z, ox_c.y - 0.5, island_animals.move_of(l.ox._sp))
		l.ox.object:move_to({ x = ox_c.x, y = y or (ox_c.y - 0.5), z = ox_c.z }, true)
		l.ox.object:set_yaw(yaw or 0)
	end
	local cart_c = trail[#trail - 2]
	if cart_c and on_ground(cart_c) and island_cart.move(l.cart, cart_c, yaw) then
		l.cart = cart_c
	end
end
