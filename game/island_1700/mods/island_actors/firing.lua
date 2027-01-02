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
local FIND_M = 16          -- 這麼近的窯、柴堆、晾著的坯，拿東西放東西會自己走過去（公尺；跟貨箱一樣）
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

-- 走到那個地方旁邊再做 act（已經搆得到就直接做）
local function beside_then(st, p, site, act)
	island_actors.go_beside(st, st.obj:get_pos(), p, { [core.get_node(p).name] = true }, site.zh, act)
end

local function short_zh(name)
	return (island_actors.item_zh(name):gsub("（.*）", ""))
end

-- ------------------------------------------------------------------
-- 放下（put_down 的對象提到窯、柴堆、灶＝放進去；沒燒過的坯放下＝擺在地上晾）。有處理回傳 true
-- ------------------------------------------------------------------
-- 對象裡有沒有提到哪一種擺東西的地方；回傳去掉那些字之後的對象、是哪一種
-- （「陶鍋坯 2 柴堆」→「陶鍋坯 2 」、"pile"；跟貨箱的 split_crate 同一個做法）
local SITE_WORDS = {}
for id, s in pairs(SITES) do
	for _, w in ipairs(s.names or {}) do
		SITE_WORDS[#SITE_WORDS + 1] = { w = w, id = id }
	end
end
table.sort(SITE_WORDS, function(a, b) return a.w < b.w end) -- pairs 的順序不固定，排過才每次一樣
function M.split_site(text)
	text = text or ""
	local named
	for _, e in ipairs(SITE_WORDS) do
		if text:find(e.w, 1, true) then
			named = named or e.id
			for _, pre in ipairs({ "放進", "放到", "裡的", "裡面", "裡" }) do
				text = text:gsub(pre .. e.w, e.w):gsub(e.w .. pre, e.w)
			end
			text = text:gsub(e.w, "")
		end
	end
	return text, named
end

function M.put_down(st, item, n, named)
	local pos = st.obj:get_pos()
	if not named and not WARE_ITEM[item] then
		return false
	end
	local p
	if named then
		p = sites_near(pos, FIND_M, function(_, _, id) return id == named end)[1]
		if not p then
			st.wake = "這附近沒有" .. SITES[named].zh
			st.act = { kind = "idle" }
			return true
		end
	else
		-- 擺在地上：身邊已經有一攤還放得下的就擺在一起，沒有就在身旁找一格空地
		p = sites_near(pos, REACH_M, function(q, s, id)
			return id == "ground" and kg_of(rec_at(q, true)) + island_items.kg(item) <= s.cap_kg
		end)[1]
		if not p then
			for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }) do
				for _, dy in ipairs({ 0.3, 1.3, -0.7 }) do
					local q = vector.round(vector.offset(pos, d[1], dy, d[2]))
					local below = def_at(vector.offset(q, 0, -1, 0))
					if not p and core.get_node(q).name == "air" and below and below.walkable then
						p = q
					end
				end
			end
			if not p then
				st.wake = "身邊沒有空地擺"
				st.act = { kind = "idle" }
				return true
			end
			core.set_node(p, { name = "island_nodes:ware_spot" })
		end
	end
	local site, id = site_at(p)
	local rec = M.settle(p) or rec_at(p, true)
	local f = FIRE_OF[item]
	local why -- 放不成的原因（不能直接看 st.wake：那裡可能還留著上一件事的回報）
	if hot(p, rec) then
		why = site.zh .. "還燙著，東西放不進去"
	elseif not (WARE_ITEM[item] and id ~= "stove") and not (f and f.sites[id]) then
		why = short_zh(item) .. "在身上，可是它不是擺進" .. site.zh .. "裡燒的東西，沒放"
	elseif kg_of(rec) + island_items.kg(item) > site.cap_kg then
		why = site.zh .. "放不下了"
	end
	if why then
		st.wake = why
		st.act = { kind = "idle" }
		vanish_if_empty(p) -- 剛為了擺它才開的那一攤
		return true
	end
	beside_then(st, p, site, { kind = "busy", effort = island_actors.EFFORT.hand_over, left = island_actors.HANDOVER_S, hand = item, done = function(st2)
		local site2, id2 = site_at(p)
		local rec2 = site2 and id2 == id and (M.settle(p) or rec_at(p, true))
		if not rec2 or hot(p, rec2) then
			st2.wake = site.zh .. "已經不是剛才那個樣子了，沒放"
			return
		end
		local fit = math.floor((site.cap_kg - kg_of(rec2)) / island_items.kg(item) + 1e-9)
		local count = math.min(n or island_actors.held_count(st2, item), island_actors.held_count(st2, item), fit)
		if count < 1 or not island_actors.take_from_held(st2, item, count) then
			st2.wake = site.zh .. "放不下了"
			vanish_if_empty(p)
			return
		end
		put(rec2, item, count, island_clock.now())
		dirty = true
		st2.wake = id == "ground" and ("把" .. island_actors.item_zh(item) .. "×" .. count .. "擺在地上了")
			or ("把" .. island_actors.item_zh(item) .. "×" .. count .. "放進" .. site.zh .. "裡了")
		island_actors.log_event(st2, "擺了" .. island_actors.item_zh(item) .. " " .. count)
	end })
	return true
end

-- ------------------------------------------------------------------
-- 拿取：地上、貨箱裡都沒有的東西，看附近晾著的、灰堆裡的、窯和灶裡的。有處理回傳 true
-- ------------------------------------------------------------------
function M.pick_up(st, want, n)
	if (want or "") == "" then
		return false
	end
	local pos = st.obj:get_pos()
	local p, item
	for _, q in ipairs(sites_near(pos, FIND_M)) do
		local rec = M.settle(q)
		local keys = {}
		for _, it in ipairs(rec and rec.items or {}) do
			keys[#keys + 1] = it.name
		end
		local i = island_actors.pick_named(want, island_actors.item_entries(), keys)
		if i then
			p, item = q, keys[i]
			break
		end
	end
	if not p then
		return false
	end
	local site = site_at(p)
	if hot(p, rec_at(p)) then
		st.wake = site.zh .. "還燙著，裡面的東西拿不出來"
		st.act = { kind = "idle" }
		return true
	end
	if island_actors.fits(st, item) < 1 then
		st.wake = "身上的東西已經重得拿不動了"
		st.act = { kind = "idle" }
		return true
	end
	beside_then(st, p, site, { kind = "busy", effort = island_actors.EFFORT.pick_up, left = island_actors.PICKUP_S, done = function(st2)
		local rec = site_at(p) and M.settle(p)
		local have = 0
		for _, it in ipairs(rec and rec.items or {}) do
			have = have + (it.name == item and it.count or 0)
		end
		local take = math.min(n or have, have, island_actors.fits(st2, item))
		if take < 1 or hot(p, rec) then
			st2.wake = "東西已經不在那裡了"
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
		st2.wake = "拿了" .. island_actors.item_zh(item) .. "×" .. take
		island_actors.log_event(st2, "拿了" .. island_actors.item_zh(item) .. " " .. take)
		vanish_if_empty(p)
	end })
	return true
end

-- ------------------------------------------------------------------
-- 生火：身邊有沒點著的柴堆、窯，火生在那裡，一點就燒一整輪。有處理回傳 true
-- ------------------------------------------------------------------
function M.start_fire(st, text)
	local pos = st.obj and st.obj:get_pos()
	if not pos then
		return false
	end
	-- 對象指名了窯或柴堆就是那一種；沒指名：裡面擺著東西的才算（空的窯旁邊照樣生得了一般的營火），
	-- 而且沒生火的灶比較近就照原本的生在灶裡
	local _, named = M.split_site(text)
	if named and not SITES[named].own_fire then
		return false
	end
	local p = sites_near(pos, REACH_M, function(q, site, id, def)
		return site.own_fire and (def.groups.kiln_hearth or 0) > 0
			and (named == id or (not named and #M.contents(q) > 0))
	end)[1]
	if not p then
		return false
	end
	local site = site_at(p)
	local stove = core.find_node_near(pos, REACH_M, { "group:hearth" })
	if stove and not named and vector.distance(pos, stove) < vector.distance(pos, p) then
		return false
	end
	local rec = M.settle(p)
	local fuel = site.fuel
	local why
	if hot(p, rec) then
		why = site.zh .. "還燙著，生不了新的火"
	elseif fuel and not island_actors.has_material(st, fuel.item, fuel.n, true) then
		why = ("柴不夠，%s燒一輪要%s×%d（放在腳邊的地上也算）"):format(site.zh, short_zh(fuel.item), fuel.n)
	end
	-- 點不點得著：取火表的任何一種法子（跟生火、炭坑同一個判斷，SPEC §3.5.1「取火」）
	local ig, no_fire = island_items.can_kindle(st.held, island_actors.fire_beside(st))
	if not why and not ig then
		why = site.zh .. "點不著：" .. no_fire
	end
	if why then
		st.wake = why
		st.act = { kind = "idle" }
		return true
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item, done = function(st2)
		local site2, _, def = site_at(p)
		if site2 ~= site or not def._lit or hot(p, M.settle(p)) then
			st2.wake = site.zh .. "已經不是剛才那個樣子了，火沒生起來"
			return
		elseif fuel and not island_actors.has_material(st2, fuel.item, fuel.n, true) then
			st2.wake = "柴不夠了，火沒生起來"
			return
		end
		-- 試一次：器具照耗、成不成看天氣；沒點著柴還在
		local lit, why2 = island_actors.kindle(st2)
		if not lit then
			st2.wake = site.zh .. "沒點著：" .. why2
		else
			if fuel then
				island_actors.use_material(st2, fuel.item, fuel.n, true)
			end
			core.set_node(p, { name = def._lit })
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
