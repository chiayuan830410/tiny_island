-- 套車、牽著牛車走（SPEC §3.5.4）。車本身的資料與算法在 island_items/cart.lua。
-- 牽牛是養牲口那一套（husbandry.lua 的 lead：繩子、island_animals.led_by），這裡不另做一種牽法。
-- 套車 yoke：target＝手上牽著的那頭役牛、to＝那輛牛車；卸車 unyoke：target＝那輛套著牛的牛車
-- （牛還牽在手上，車停在原地）。D70：原本都是 lead、靠對象裡的「牛車」「卸」這些字分，身邊最近的車自己走過去套。
-- 套著哪一輛車記在 st.lead＝{ cart＝牛車那一格, trail＝剛走過的幾格 }；牛＝island_animals.led_by(st.id)。
-- 這一欄不存檔：重開機後車停在原地，牛身上的繩子還在，人要再牽、再套一次。

local CART = island_cart.CART
local BODY = island_actors.BODY

local TRAIL_MAX = 3     -- 記著剛走過的幾格：牛跟在後一格、車跟在後兩格
local GRADE_SCAN = 10   -- 量坡度時上下各找幾格（再多就當成過不去的陡坡）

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

-- 人死了、被拿掉：手上的牲口放開（繩子留在牠身上），車停在原地
function island_actors.drop_lead(st)
	st.lead = nil
	local le = island_animals.led_by(st.id)
	if le then
		island_animals.release(le)
	end
end

-- 套車 yoke（SPEC §4.3 套車，D70）：target＝手上牽著的那頭役牛；to＝那輛牛車（要伸手搆得到、還沒套著牛）
island_actors.ACT.yoke = function(st, intent)
	local q = island_refs.query(st, intent, "yoke")
	local undone = island_refs.ACTIONS.yoke.undone
	local t = q:target()
	if not t then
		return q:fail()
	end
	local ox = island_animals.led_by(st.id)
	if not ox or t.kind ~= "animal" or island_refs.animal(t) ~= ox then
		return q:wrong(t)
	end
	if not island_animals.SPECIES[ox._sp].draught then
		q.err = island_refs.name(t) .. "拉不了車，" .. undone
		return q:fail()
	end
	if not island_animals.is_adult(ox) then
		q.err = island_refs.name(t) .. "還沒長成，拉不動車，" .. undone
		return q:fail()
	end
	if island_actors.leading(st) then
		q.err = "手上已經牽著牛車了，" .. undone
		return q:fail()
	end
	local cart = q:to()
	if not cart then
		return q:fail()
	end
	if cart.kind ~= "cart" then
		return q:wrong(cart, "牛車")
	end
	local cpos = island_refs.where(cart)
	if island_actors.cart_pulled(cpos) then
		q.err = island_refs.name(cart) .. "已經套著牛、有人牽著了，" .. undone
		return q:fail()
	end
	if not q:reach(cart) then
		return q:fail()
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = CART.yoke_s, done = function(st2)
		if not island_cart.is_cart(cpos) or island_actors.cart_pulled(cpos) then
			st2.wake = island_refs.say.gone(cart, undone)
			return
		end
		if island_animals.led_by(st2.id) ~= ox then
			st2.wake = island_refs.name(t) .. "已經不在手上了，" .. undone
			return
		end
		st2.lead = { cart = cpos, trail = {} }
		st2.wake = "把" .. zh_of(ox) .. "套上了牛車，牽在手上"
		island_actors.log_event(st2, "把" .. zh_of(ox) .. "套上牛車")
	end }
end

-- 卸車 unyoke（D70）：target＝那輛套著牛的牛車（要伸手搆得到）。牛還牽在手上，車停在原地
island_actors.ACT.unyoke = function(st, intent)
	local q = island_refs.query(st, intent, "unyoke")
	local undone = island_refs.ACTIONS.unyoke.undone
	local cart = q:target()
	if not cart then
		return q:fail()
	end
	if cart.kind ~= "cart" then
		return q:wrong(cart)
	end
	local cpos = island_refs.where(cart)
	local by = island_actors.cart_pulled(cpos)
	if not by then
		q.err = island_refs.name(cart) .. "沒有套牛，" .. undone
		return q:fail()
	elseif by ~= st then
		q.err = island_refs.name(cart) .. "套著的牛在別人手上，" .. undone
		return q:fail()
	end
	if not q:reach(cart) then
		return q:fail()
	end
	local zh = zh_of(island_actors.leading(st).ox)
	st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = CART.unyoke_s, done = function(st2)
		if not island_actors.leading(st2) then
			st2.wake = island_refs.name(cart) .. "已經不在手上了，" .. undone
			return
		end
		st2.lead = nil
		st2.wake = "把" .. zh .. "從車上卸下來了，牛車停在這裡；" .. zh .. "還牽在手上"
		island_actors.log_event(st2, "卸下牛車")
	end }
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
