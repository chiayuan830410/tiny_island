-- 晾坯、燒陶、燒玻璃（SPEC §4.5「黏土、陶與燒製」）。
-- 通用的一件事：「把某樣東西擺在某個地方，過一段時間變成另一樣」。
-- 哪些地方、要多久、會破幾成是資料（island_items.SITES／FIRE_OF／WARES），這裡只有一套帳：
-- 每個地方裡擺著什麼、各是什麼時候放進去的，記在登記表（跟著存檔）；
-- 「變了沒有」是世界時鐘的函數，有人看、有人拿、火熄的那一刻才結算（settle）——
-- 沒有人在旁邊的地方引擎不會跑，但時間照算，走回來看到的就是該有的樣子（比照 island_core/fires.lua）。
-- 火本身不另外做：窯、柴堆、灶的火就是 fire 群組的方塊，燒到什麼時候記在方塊上（island_nodes.light_fire）。

island_firing = {}
local M = island_firing

local SITES, FIRE_OF, WARE_ITEM = island_items.SITES, island_items.FIRE_OF, island_items.WARE_ITEM
local REACH_M = island_actors.NEAR_M -- 伸手搆得到（公尺）
local RAIN_MM_H = 1        -- 這麼大的雨就算淋到（mm/小時；跟澆熄露天的火同一條線）
local SAVE_EVERY_S = 5     -- 登記表多久存一次（真實秒）
local NO_STUB = 0.001      -- 窯和柴堆的柴燒成灰，熄了不留殘柴：記成「遠小於一截殘柴」的份量

local storage = core.get_mod_storage()
-- 位置雜湊 → { x, y, z, items = { { name, count, at＝放進去的時刻（世界時鐘，模擬秒） }, ... },
--              rain_at＝淋雨結算到什麼時候, cool_until＝燙到什麼時候 }
local recs = core.deserialize(storage:get_string("firing") or "") or {}
local dirty = false
local function save()
	if dirty then
		storage:set_string("firing", core.serialize(recs))
		dirty = false
	end
end
local save_t = 0
core.register_globalstep(function(dtime)
	save_t = save_t + dtime
	if save_t >= SAVE_EVERY_S then
		save_t = 0
		save()
	end
end)
core.register_on_shutdown(save)

local function def_at(pos)
	return core.registered_nodes[core.get_node(pos).name]
end
-- 這一格是哪一種擺東西的地方：回傳 SITES 的一列、它的 id、方塊定義
local function site_at(pos)
	local def = def_at(pos)
	local id = def and def._site
	return id and SITES[id], id, def
end
local function burning(def)
	return def ~= nil and (def.groups.fire or 0) > 0
end
local function rec_at(pos, create)
	local h = core.hash_node_position(pos)
	if not recs[h] and create then
		recs[h] = { x = pos.x, y = pos.y, z = pos.z, items = {}, rain_at = island_clock.now() }
		dirty = true
	end
	return recs[h]
end
local function kg_of(rec)
	local kg = 0
	for _, it in ipairs(rec.items) do
		kg = kg + island_items.kg(it.name) * it.count
	end
	return kg
end
local function put(rec, name, count, at)
	for _, it in ipairs(rec.items) do
		if it.name == name and it.at == at then
			it.count = it.count + count
			return
		end
	end
	rec.items[#rec.items + 1] = { name = name, count = count, at = at }
end

-- 第 t0 到 t1 模擬秒之間下過雨沒有（天氣是「第幾天」的函數，任何一段時間都重算得出來）
function M.rained(t0, t1)
	if not island_weather then
		return false
	end
	if island_weather.force then -- 自動測試的覆寫：現在的雨
		return (island_weather.force.rate or 0) >= RAIN_MM_H
	end
	for day = math.floor(t0 / 86400), math.floor(t1 / 86400) do
		local info = island_weather.day_info(day)
		if info.rain > 0 and info.rate >= RAIN_MM_H then
			local a = day * 86400 + info.start * 3600
			if a < t1 and a + info.dur * 3600 > t0 then
				return true
			end
		end
	end
	return false
end

-- 每一件各擲一次固定種子的骰子：同一個地方、同一輪火、同一件，重算幾次都一樣
local function broken_of(pos, lit_at, slot, count, p)
	local n = 0
	for k = 1, count do
		if island_clock.rand(core.hash_node_position(pos) % 1000003 + slot * 7919 + k, math.floor(lit_at)) < p then
			n = n + 1
		end
	end
	return n
end

-- 結算一個地方：淋雨、晾乾、燒成。ending＝火正要熄（方塊還是燒著的樣子）。回傳那一筆登記（沒有＝nil）
function M.settle(pos, ending)
	local rec = rec_at(pos)
	local site, id, def = site_at(pos)
	if not rec or not site then
		return rec
	end
	local now = island_clock.now()
	local lit = burning(def)
	local out_at, lit_at
	if lit then
		local meta = core.get_meta(pos)
		out_at = meta:get_float("out_at")
		lit_at = out_at - meta:get_float("burn_s")
	end
	-- 乾了沒有：看的是「點火那一刻」乾了沒有（燒著的時候才走過來看，也不會把濕坯當成乾的）
	local tref = lit and lit_at or now
	local out = {}
	local function keep(name, count, at)
		if count > 0 then
			put({ items = out }, name, count, at)
		end
	end
	-- 沒燒過的坯淋到雨化回黏土：頭上沒遮蔽、這段時間下過雨（有沒有遮蔽以結算當下為準，跟牆一樣是近似）
	local washed = false
	if not site.roofed and not lit and island_weather and not island_weather.sheltered(pos) then
		local from = rec.rain_at -- 每次放東西進來之前都先結算過，所以它不會比任何一件放進來的時刻晚
		washed = from ~= nil and #rec.items > 0 and M.rained(from, now)
	end
	rec.rain_at = now
	for slot, it in ipairs(rec.items) do
		local name, count = it.name, it.count
		local ware = WARE_ITEM[name]
		if ware and washed then
			-- 用了幾團還幾團；一次做兩個的（碗、磚、瓦）單數個時四捨五入
			keep("island_items:clay", math.floor(ware.ware.clay * count / ware.ware.count + 0.5), now)
			count = 0
		elseif ware and not ware.dry and tref - it.at >= island_items.DRY_DAYS * 86400 then
			name, ware = ware.ware.dry, WARE_ITEM[ware.ware.dry]
		end
		local f = FIRE_OF[name]
		if lit and count > 0 and f and f.sites[id] then
			local exposed = math.min(now, out_at) - math.max(it.at, lit_at) -- 在火裡待了多久（模擬秒）
			if ware and not ware.dry then
				if exposed > 0 then -- 坯裡的水變成蒸氣：炸裂
					keep(f.shard, count, now)
					count = 0
				end
			elseif exposed >= site.fire_h * 3600 - 1 then
				local broke = f.shard and broken_of(pos, lit_at, slot, count, site.loss) or 0
				keep(f.to, count - broke, now)
				keep(f.shard, broke, now)
				count = 0
			elseif ware and ending and now < out_at - 1 then -- 沒燒完火就熄了（被雨澆熄）：驟冷，多半裂掉
				local broke = broken_of(pos, lit_at, slot, count, site.douse_loss or 0)
				keep(f.shard, broke, now)
				count = count - broke
			end
		end
		keep(name, count, it.at)
	end
	rec.items = out
	if lit and (ending or now >= out_at) then
		rec.cool_until = math.min(now, out_at) + site.cool_h * 3600
	end
	dirty = true
	return rec
end

-- 還燙著（燒著，或火剛熄）：東西拿不出來、放不進去。灶例外：灶口是開的
local function hot(pos, rec)
	local site, _, def = site_at(pos)
	return site ~= nil and site.own_fire and (burning(def) or island_clock.now() < ((rec and rec.cool_until) or 0))
end

-- 東西拿空了：擺在地上的那一攤、燒過的灰堆就沒了
local function vanish_if_empty(pos)
	local rec = rec_at(pos)
	local site, _, def = site_at(pos)
	if site and (not rec or #rec.items == 0) and not burning(def)
		and (site.vanish or (site.vanish_after_fire and not def._lit)) then
		recs[core.hash_node_position(pos)] = nil
		dirty = true
		core.remove_node(pos)
	end
end

-- r 公尺內擺得了東西的地方，由近到遠；want(pos, site, id, def) 只挑符合的
local function sites_near(pos, r, want)
	local list = {}
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -r, -2, -r), vector.offset(pos, r, 3, r),
		{ "group:ware_site" })) do
		local site, id, def = site_at(p)
		if site and (not want or want(p, site, id, def)) then
			list[#list + 1] = p
		end
	end
	table.sort(list, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	return list
end

local function short_zh(name)
	return (island_actors.item_zh(name):gsub("（.*）", ""))
end

-- 搆不搆得到那個地方（R5）：搆不到＝照實回報、不走過去（D70）。t＝那個地方的 thing；action＝回報用哪一個動作的「沒做成」
local function reach(st, t, action)
	local q = island_refs.query(st, {}, action)
	if q:reach(t) then
		return true
	end
	q:fail()
	return false
end

-- ------------------------------------------------------------------
-- 放下（put_down 的落地函式；分派與認對象在 perceive.lua）：把身上那一筆的 n 個放進窯、柴堆、灶、地上那一攤晾著的坯，
-- 或在 at 那一格擺一攤晾著（沒燒過的坯）。有處理回傳 true；不歸這裡管（to 不是擺東西的地方）回傳 false
--   entry＝身上那一筆（island_refs.entry）；n＝幾個（分派照 count 欄解好）；t＝to 寫的那個地方的 thing；
--   at＝擺一攤晾的那一格（t 沒寫時；分派照 at 欄解好、量過搆得到；擺在哪一格是他寫的，世界不替他挑，Ken 2027-01-02 定）；
--   item＝他寫的那一行（回報照編號講）
-- ------------------------------------------------------------------
function M.put_down(st, entry, n, t, at, item)
	local iname = entry.name
	local undone = island_refs.ACTIONS.put_down.undone
	local p
	if t then
		p = island_refs.where(t)
		if not p or not site_at(p) then
			return false -- 不是擺東西的地方（貨箱、箱籃架櫃…）：歸一般的放進容器
		end
		if not reach(st, t, "put_down") then
			return true
		end
	else
		-- 那一格已經有一攤晾著的＝擺在一起；空的、底下站得住＝新擺一攤；其餘照實講那一格有什麼
		p = at
		if not site_at(p) then
			local below = def_at(vector.offset(p, 0, -1, 0))
			if core.get_node(p).name ~= "air" then
				st.wake = island_refs.say.at_taken(p, island_refs.cell_zh(p), undone)
				st.act = { kind = "idle" }
				return true
			elseif not (below and below.walkable) then
				st.wake = island_refs.say.at_fact(p, "底下是空的，擺不住", undone)
				st.act = { kind = "idle" }
				return true
			end
			core.set_node(p, { name = "island_nodes:ware_spot" })
		end
	end
	local site, id = site_at(p)
	local rec = M.settle(p) or rec_at(p, true)
	local f = FIRE_OF[iname]
	local name = t and island_refs.name(t) or site.zh
	local what = island_refs.name(item)
	local why -- 放不成的原因（不能直接看 st.wake：那裡可能還留著上一件事的回報）
	if hot(p, rec) then
		why = name .. "還燙著，東西放不進去，" .. undone
	elseif not (WARE_ITEM[iname] and id ~= "stove") and not (f and f.sites[id]) then
		why = what .. "在身上，可是它不是擺進" .. site.zh .. "裡燒的東西，" .. undone
	elseif kg_of(rec) + island_items.kg(iname) > site.cap_kg then
		why = name .. "放不下了，" .. undone
	end
	if why then
		st.wake = why
		st.act = { kind = "idle" }
		vanish_if_empty(p) -- 剛為了擺它才開的那一攤
		return true
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.hand_over, left = island_actors.HANDOVER_S, hand = iname, done = function(st2)
		local site2, id2 = site_at(p)
		local rec2 = site2 and id2 == id and (M.settle(p) or rec_at(p, true))
		if not rec2 or hot(p, rec2) then
			st2.wake = name .. "已經不是剛才那個樣子了，" .. undone
			return
		end
		-- 放的是他寫的那一筆（同一種的另一筆不動）
		local fit = math.floor((site.cap_kg - kg_of(rec2)) / island_items.kg(iname) + 1e-9)
		local count = island_refs.has_entry(st2, entry) and math.min(n, entry.count or 1, fit) or 0
		if count < 1 or not island_actors.take_n(st2, entry, count) then
			st2.wake = island_refs.has_entry(st2, entry) and (name .. "放不下了，" .. undone) or island_refs.say.gone(item, undone)
			vanish_if_empty(p)
			return
		end
		put(rec2, iname, count, island_clock.now())
		dirty = true
		st2.wake = id == "ground" and ("把 " .. what .. " " .. count .. " 個擺在地上晾" .. island_refs.say.now_at(p, island_refs.cell_no(p)))
			or ("把 " .. what .. " " .. count .. " 個放進了 " .. name) .. (count < n and ("，只放得下 " .. count .. " 個") or "")
		island_actors.log_event(st2, "擺了" .. island_actors.item_zh(iname) .. " " .. count)
	end }
	return true
end

-- ------------------------------------------------------------------
-- 拿取（pick_up 的落地函式）：窯裡、柴堆裡、灶裡、晾著的、灰堆裡的那一行。有處理回傳 true
--   t＝那一行的 thing（kind＝"stored"、site＝true，store＝那個地方的位置）；n＝幾個（分派照 count 欄解好）
-- ------------------------------------------------------------------
function M.pick_up(st, t, n)
	local pos = st.obj:get_pos()
	if not t.site then
		return false -- 貨箱、箱籃架櫃、牛車裡的：歸一般的拿取
	end
	local p, item = t.store, t.name
	local site = site_at(p)
	if not site then
		st.wake = island_refs.say.gone(t, island_refs.ACTIONS.pick_up.undone)
		st.act = { kind = "idle" }
		return true
	end
	if not reach(st, { no = t.no, kind = "site", pos = p, zh = t.store_zh or site.zh }, "pick_up") then
		return true
	end
	if hot(p, rec_at(p)) then
		st.wake = (t.store_zh or site.zh) .. "還燙著，裡面的東西拿不出來"
		st.act = { kind = "idle" }
		return true
	end
	if island_actors.fits(st, item) < 1 then
		st.wake = "身上的東西已經重得拿不動了"
		st.act = { kind = "idle" }
		return true
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.pick_up, left = island_actors.PICKUP_S, done = function(st2)
		local rec = site_at(p) and M.settle(p)
		local have = 0
		for _, it in ipairs(rec and rec.items or {}) do
			have = have + (it.name == item and it.count or 0)
		end
		local take = math.min(n, have, island_actors.fits(st2, item))
		if take < 1 or hot(p, rec) then
			st2.wake = island_refs.say.gone(t, island_refs.ACTIONS.pick_up.undone)
			return
		end
		local left = take
		for i = #rec.items, 1, -1 do
			local it = rec.items[i]
			if it.name == item and left > 0 then
				local got = math.min(left, it.count)
				it.count, left = it.count - got, left - got
				if it.count == 0 then
					table.remove(rec.items, i)
				end
			end
		end
		dirty = true
		island_actors.add_to_held(st2, item, take)
		st2.wake = ("從%s拿了 %s %d 個"):format((t.store_zh or site.zh) .. (t.on or "裡"), island_refs.name(t), take)
		island_actors.log_event(st2, "拿了" .. island_actors.item_zh(item) .. " " .. take)
		vanish_if_empty(p)
	end }
	return true
end

-- ------------------------------------------------------------------
-- 生火（start_fire 的落地函式）：target 寫的是窯、柴堆＝火生在那裡，一點就燒一整輪；煉爐、鍛爐＝爐裡生火（smelt.lua）。
--   t＝target 那個地方的 thing；got＝with 解出來的東西（q:with 的 { 角色 = thing } 或清單都收）。
--   有處理回傳 true（生了、或照實回報了）；不是這幾種地方（灶、火把、油燈、一格空地）回傳 false，照原本的生火
-- ------------------------------------------------------------------
function M.start_fire(st, t, got)
	local pos = st.obj and st.obj:get_pos()
	local p = pos and island_refs.where(t)
	if not p then
		return false
	end
	local ndef = def_at(p)
	if ndef and ndef._furnace then
		return island_actors.light_furnace(st, t, got)
	end
	local site, _, def = site_at(p)
	if not (site and site.own_fire and (def.groups.kiln_hearth or 0) > 0) then
		return false
	end
	local undone = island_refs.ACTIONS.start_fire.undone
	local name = island_refs.name(t)
	local function stop(why)
		st.wake = why
		st.act = { kind = "idle" }
		return true
	end
	if not reach(st, t, "start_fire") then
		return true
	end
	local rec = M.settle(p)
	if hot(p, rec) then
		return stop(name .. "還燙著，生不了新的火，" .. undone)
	end
	local things = island_refs.list_of(got)
	local need = site.fuel and { [site.fuel.item] = site.fuel.n } or {}
	local lack = island_refs.materials(st, things, need, undone)
	if lack then
		return stop(lack)
	end
	-- 點不點得著：只用 with 寫的取火的東西（island_actors.kindle_plan：跟生火、炭坑同一個判斷，SPEC §3.5.1「取火」）
	local q = island_refs.query(st, {}, "start_fire")
	local ig = island_actors.kindle_plan(q, got)
	if not ig then
		q:fail()
		return true
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item, done = function(st2)
		local site2, _, def2 = site_at(p)
		if site2 ~= site or not def2._lit or hot(p, M.settle(p)) then
			st2.wake = name .. "已經不是剛才那個樣子了，火沒生起來"
			return
		elseif island_refs.materials(st2, things, need, undone) then
			st2.wake = "柴不見了，火沒生起來"
			return
		end
		-- 試一次：器具照耗、成不成看天氣；沒點著柴還在
		local lit, why2 = island_actors.kindle(st2, got)
		if not lit then
			st2.wake = name .. "沒點著：" .. why2
		else
			island_refs.use_materials(st2, things, need)
			core.set_node(p, { name = def2._lit })
			island_nodes.light_fire(p, site.fire_h * 3600, NO_STUB)
			st2.wake = site.zh .. "的火生起來了"
			island_actors.remember(st2, "我把" .. site.zh .. "點著了")
			island_actors.log_event(st2, "點了" .. site.zh)
		end
	end }
	return true
end

-- ------------------------------------------------------------------
-- 看：裡面有什麼、還燙不燙（快照用；只講看得到的）
-- ------------------------------------------------------------------
-- fmt(items, pos, 叫法)（可省）＝裡面的東西怎麼列：快照傳進來替每一樣印編號（SPEC §4.2「編號」）
function M.state_zh(pos, fmt)
	local site, id = site_at(pos)
	local rec = site and M.settle(pos)
	if not site or (not rec and id == "stove") then
		return nil -- 沒擺過東西的灶：不多講
	end
	local parts = (fmt or island_items.list_zh)(rec and rec.items or {}, fmt and pos or true)
	local s = #parts > 0 and ("裡面有" .. table.concat(parts, "、")) or "裡面是空的"
	local _, _, def = site_at(pos)
	if site.own_fire and not burning(def) and island_clock.now() < ((rec and rec.cool_until) or 0) then
		s = s .. "，還燙著"
	end
	return s
end

-- r 公尺內不是構件的那幾種（擺在地上的坯、柴堆、灰堆）：{ d, pos, zh, state, keys＝通則要附的條目 }
function M.look(pos, r, fmt)
	local out = {}
	for _, p in ipairs(sites_near(pos, r, function(_, _, _, def)
		return (def.groups.buildpart or 0) == 0
	end)) do
		local rec = M.settle(p)
		vanish_if_empty(p) -- 燒完、裡面什麼都沒有的灰堆：風一吹就散了
		local site, id, def = site_at(p)
		local keys = {}
		for _, it in ipairs(rec and rec.items or {}) do
			keys[#keys + 1] = it.name
		end
		local parts = fmt and fmt(rec and rec.items or {}, p, def and def.description)
			or island_items.list_zh(rec and rec.items or {}, true)
		-- names＝這一行裡的叫法（walk 的對象寫它就走得到；perceive 的 saw 登記用）
		local e = { d = vector.distance(pos, p), pos = p, keys = keys, names = { "坯" } }
		if not site then
			e = nil
		elseif id == "ground" then
			e.zh = "地上擺著" .. (#parts > 0 and table.concat(parts, "、") or "晾著的坯")
		else
			keys[#keys + 1] = "island_nodes:firing_pile"
			e.zh = def.description
			e.names = { def.description, site.zh }
			e.state = (def._state_zh and (def._state_zh .. "，") or "") .. M.state_zh(p)
		end
		out[#out + 1] = e -- e＝nil（剛散掉的灰堆）就是不加
	end
	return out
end

-- 給自動測試和觀察者：那一格裡擺著什麼
function M.contents(pos)
	local rec = M.settle(pos)
	return rec and rec.items or {}
end
function M.count(pos, name)
	local n = 0
	for _, it in ipairs(M.contents(pos)) do
		n = n + (it.name == name and it.count or 0)
	end
	return n
end
-- 自動測試用：丟掉記憶體裡的表，從存檔重讀（等同重開伺服器）
function M.reload()
	save()
	recs = core.deserialize(storage:get_string("firing")) or {}
end

-- 火熄的那一刻結算（方塊一換掉，燒到什麼時候的紀錄就沒了）；
-- 整個地方被拆掉、挖掉：裡面的東西落在原地
core.register_on_mods_loaded(function()
	local names = {}
	for name, def in pairs(core.registered_nodes) do
		if def._site then
			names[#names + 1] = name
		end
	end
	for _, name in ipairs(names) do
		local def = core.registered_nodes[name]
		local destruct, after = def.on_destruct, def.after_destruct
		core.override_item(name, {
			on_destruct = function(pos)
				if burning(def) then
					M.settle(pos, true)
				end
				if destruct then
					destruct(pos)
				end
			end,
			after_destruct = function(pos, oldnode)
				local now_def = def_at(pos)
				if not (now_def and now_def._site == def._site) then
					local h = core.hash_node_position(pos)
					for _, it in ipairs(recs[h] and recs[h].items or {}) do
						island_items.drop(pos, it.name, it.count)
					end
					recs[h] = nil
					dirty = true
				end
				if after then
					after(pos, oldnode)
				end
			end,
		})
	end
end)
