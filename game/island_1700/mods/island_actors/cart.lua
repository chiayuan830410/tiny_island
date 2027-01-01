-- 牽牛、套車、牽著牛車走（SPEC §3.5.4）。車本身的資料與算法在 island_items/cart.lua。
-- 沒有新動作：牽起＝pick_up（對象「水牛」「牛車」）、放開＝put_down；牽著的時候照常 walk，牛和車跟在後面。
-- 誰牽著什麼記在 st.lead＝{ ox＝牛的實體, cart＝牛車那一格（沒套車＝nil）, trail＝剛走過的幾格 }；
-- 這一欄不存檔：重開機後車停在原地、牛自己過日子，人要再牽一次。

local CART = island_cart.CART
local BODY = island_actors.BODY

local OX_SEE_M = 20     -- 這麼近的牛算「在場」（公尺；跟 SPEC §4.3「在場」的動物同一個距離）
local CART_REACH_M = 16 -- 這麼近的牛車會自己走過去（公尺；跟貨箱、地上的東西同一個距離）
local STANDOFF_M = 1.5  -- 走到牛、車旁邊時停在多遠（公尺）
local TRAIL_MAX = 3     -- 記著剛走過的幾格：牛跟在後一格、車跟在後兩格
local GRADE_SCAN = 10   -- 量坡度時上下各找幾格（再多就當成過不去的陡坡）
local SLIP_M = 12       -- 人離牽著的牛這麼遠，繩子就算脫手了（公尺；追獵物、游泳時牛沒跟上）

-- 牽著車的人怎麼走（island_move 的參數）：牛上得去的坎才上得去、水不能比輪軸深、要兩格寬
local function cart_body(ox)
	local m = island_animals.move_of(ox._sp)
	return { climb = m.climb, height = BODY.height, float = BODY.float, wade = CART.wade_m, wide = true }
end
-- 只牽著牛：牛上得去的坎才上得去（牛會游水，不限水深）
local function ox_body(ox)
	local m = island_animals.move_of(ox._sp)
	return { climb = m.climb, height = BODY.height, float = BODY.float }
end

local function zh_of(le)
	return island_animals.SPECIES[le._sp].zh
end

local free_ox

-- 現在牽著什麼（牛死了、被收走了、車不在了就不算）。沒牽著＝nil
function island_actors.leading(st)
	local l = st.lead
	if not l then
		return nil
	end
	local ox = l.ox
	local op = ox and ox.object and ox.object:get_pos()
	if st.dead or not (op and ox._led_by == st.id) then
		st.lead = nil
		return nil
	end
	local pos = st.obj and st.obj:get_pos()
	if pos and vector.distance(pos, op) > SLIP_M then
		free_ox(st)
		island_actors.add_note(st, "牽著的" .. zh_of(ox) .. "沒跟上，繩子脫手了")
		return nil
	end
	if l.cart and not island_cart.is_cart(l.cart) then
		l.cart = nil
	end
	return l
end

-- 快照「身上」欄多的一句（SPEC §4.2）
function island_actors.lead_zh(st)
	local l = island_actors.leading(st)
	if not l then
		return nil
	end
	return l.cart and ("手上牽著牛車（套著" .. zh_of(l.ox) .. "）") or ("手上牽著" .. zh_of(l.ox))
end

-- 這輛牛車現在有沒有人牽著
function island_actors.cart_pulled(cpos)
	for _, other in pairs(island_actors.all()) do
		local l = island_actors.leading(other)
		if l and l.cart and vector.equals(l.cart, cpos) then
			return other
		end
	end
	return nil
end

-- r 公尺內最近的役畜（物種資料上 draught＝true）。want(le)＝只挑符合條件的
local function draught_near(pos, r, want)
	local best, bd
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		local sp = le and le._sp and island_animals.SPECIES[le._sp]
		if sp and sp.draught and (not want or want(le)) then
			local d = vector.distance(pos, o:get_pos())
			if not bd or d < bd then
				best, bd = le, d
			end
		end
	end
	return best, bd
end
local function is_free(le)
	return le._led_by == nil
end

-- 對象裡有沒有提到牛車；回傳去掉那些字之後的對象（「原木 2 牛車」→「原木 2」、「牛車上的米」→「米」）。
-- 只認「牛車」「車上」「車裡」這幾種寫法：「車輪」「車架」是東西的名字，不是在講車
local CART_WORDS = { "放到", "放上", "放進", "牛車上的", "牛車裡的", "牛車上", "牛車裡", "車上的", "車裡的", "車上", "車裡", "牛車" }
function island_actors.split_cart(text)
	text = text or ""
	if not (text:find("牛車", 1, true) or text:find("車上", 1, true) or text:find("車裡", 1, true)) then
		return text, false
	end
	for _, w in ipairs(CART_WORDS) do
		text = text:gsub(w, "")
	end
	return text, true
end

-- 對象講的是不是一頭役畜（「水牛」「牛」「那頭牛」）。整串字就是牠的叫法才算：「牛肉」不是牛
local OX_FILLER = { "牽", "一頭", "那頭", "這頭", "起", "%s", "%d+" }
local function ox_word(text)
	for _, w in ipairs(OX_FILLER) do
		text = text:gsub(w, "")
	end
	if text == "牛" then
		return true
	end
	for _, sp in pairs(island_animals.SPECIES) do
		if sp.draught and text == sp.zh then
			return true
		end
	end
	return false
end
local function nothing_else(text)
	return (text:gsub("[%s%d]", ""):gsub("牽", ""):gsub("起", "")) == ""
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

local function where_zh(pos, at)
	return island_actors.dir_word(at.x - pos.x, at.z - pos.z) .. island_actors.dist_word(vector.distance(pos, at))
end

-- 牽起一頭牛
local function lead_ox(st, pos)
	local l = island_actors.leading(st)
	if l then
		return idle(st, "手上已經牽著" .. zh_of(l.ox) .. "了")
	end
	local ox = draught_near(pos, OX_SEE_M, is_free)
	if not ox then
		local taken = draught_near(pos, OX_SEE_M)
		return idle(st, taken and (zh_of(taken) .. "在" .. where_zh(pos, taken.object:get_pos()) .. "，可是已經有人牽著")
			or "這附近沒看到牛")
	end
	go_then(st, pos, ox.object:get_pos(), { kind = "busy", left = CART.halter_s, done = function(st2)
		local op, p2 = ox.object:get_pos(), st2.obj:get_pos()
		if not op or ox._led_by or vector.distance(op, p2) > STANDOFF_M + 2.5 then
			st2.wake = "牛走開了，沒牽到"
			return
		end
		ox._led_by = st2.id
		st2.lead = { ox = ox, trail = {} }
		st2.wake = "牽起了" .. zh_of(ox)
		island_actors.log_event(st2, "牽起" .. zh_of(ox))
	end })
end

-- 把牛套上牛車、牽起來
local function lead_cart(st, pos)
	local l = island_actors.leading(st)
	if l and l.cart then
		return idle(st, "手上已經牽著牛車了")
	end
	local cpos = island_cart.near(pos, CART_REACH_M, function(p)
		return not island_actors.cart_pulled(p)
	end)
	if not cpos then
		local any = island_cart.near(pos, CART_REACH_M)
		return idle(st, any and ("牛車在" .. where_zh(pos, any) .. "，可是已經有人牽著") or "這附近沒看到牛車")
	end
	-- 牛：手上牽著的那一頭；沒有就找車附近沒人牽的（套車的工夫裡含把牠牽過來）
	local ox = l and l.ox or draught_near(cpos, OX_SEE_M, is_free)
	if not ox then
		return idle(st, "牛車在" .. where_zh(pos, cpos) .. "，可是附近沒有牛可以套")
	end
	if not island_animals.is_adult(ox) then
		return idle(st, zh_of(ox) .. "還沒長成，拉不動車")
	end
	go_then(st, pos, cpos, { kind = "busy", left = CART.yoke_s, done = function(st2)
		if not island_cart.is_cart(cpos) or island_actors.cart_pulled(cpos) then
			st2.wake = "牛車不在那裡了"
			return
		end
		if not ox.object:get_pos() or (ox._led_by and ox._led_by ~= st2.id) then
			st2.wake = "牛不在了，車沒套成"
			return
		end
		ox._led_by = st2.id
		ox.object:move_to(st2.obj:get_pos(), true) -- 牛牽到車邊（套車的工夫裡含這一段）
		st2.lead = { ox = ox, cart = cpos, trail = {} }
		st2.wake = "把" .. zh_of(ox) .. "套上了牛車，牽在手上"
		island_actors.log_event(st2, "把" .. zh_of(ox) .. "套上牛車")
	end })
end

-- 放開牛：牠留在這一帶自己過日子（活動的中心改成放開的地方，不會走回原來那裡）
function free_ox(st)
	local l = st.lead
	st.lead = nil
	local ox = l and l.ox
	local op = ox and ox.object and ox.object:get_pos()
	if op and ox._led_by == st.id then
		ox._led_by = nil
		ox._home = vector.round(op)
	end
end
-- 人死了、被拿掉：手上的牛放開，車停在原地
function island_actors.drop_lead(st)
	if st.lead then
		free_ox(st)
	end
end

-- pick_up 的對象是牛或牛車：牽起來。不是＝回傳 false（照原本的拿取處理）
function island_actors.try_lead(st, pos, target)
	local plain, cart_named = island_actors.split_cart(target)
	if cart_named and nothing_else(plain) then
		lead_cart(st, pos)
		return true
	end
	if not cart_named and ox_word(target or "") then
		lead_ox(st, pos)
		return true
	end
	return false
end

-- put_down 的對象是牛或牛車：卸牛、放開。不是＝回傳 false
function island_actors.try_release(st, target)
	local plain, cart_named = island_actors.split_cart(target)
	local is_cart = cart_named and nothing_else(plain)
	local is_ox = not cart_named and ox_word(target or "")
	if not (is_cart or is_ox) then
		return false
	end
	local l = island_actors.leading(st)
	if not l or (is_cart and not l.cart) then
		idle(st, is_cart and "手上沒有牽著牛車" or "手上沒有牽著牛")
		return true
	end
	local zh = zh_of(l.ox)
	if not l.cart then
		free_ox(st)
		idle(st, "放開了" .. zh)
		return true
	end
	st.act = { kind = "busy", left = CART.unyoke_s, done = function(st2)
		local l2 = island_actors.leading(st2)
		if not l2 then
			st2.wake = "牛已經不在手上了"
			return
		end
		l2.cart = nil
		if is_ox then
			free_ox(st2)
			st2.wake = "把" .. zh .. "從車上卸下來、放開了；牛車停在這裡"
		else
			st2.wake = "把" .. zh .. "從車上卸下來了，牛車停在這裡；" .. zh .. "還牽在手上"
		end
		island_actors.log_event(st2, "卸下牛車")
	end }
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

-- 牽著東西時這一段路怎麼走。wp＝正要走向的那一點。
-- 回傳 速度上限（公尺／模擬秒）, island_move 的參數；走不了回傳 nil, nil, 原因（一句話）
function island_actors.lead_move(st, l, pos, wp)
	if not l.cart then
		return CART.ox_mps, ox_body(l.ox)
	end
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
	local cart_c = l.cart and trail[#trail - 2]
	if cart_c and on_ground(cart_c) and island_cart.move(l.cart, cart_c, yaw) then
		l.cart = cart_c
	end
end
