-- 冶煉與打鐵的動作（SPEC §4.6.1）：裝爐點火、鼓風、開爐、重打。
-- 數字全在 island_items.METAL／island_items.SMELTS（island_items/metal.lua），這裡只有規則。
-- 爐子的狀態記在方塊的 meta 上：
--   built_at  砌好的時刻（世界時鐘，模擬秒）——泥乾了沒有看它
--   uses      這座爐燒過幾爐
--   smelt     這一爐煉的是什麼（SMELTS 的 id）
--   blown_s   這一爐已經鼓了多久的風（模擬秒）：只有有人在鼓風的時間才算
--   last_blow 最後一次有人鼓風的時刻（剛點火＝點火那一刻）；離現在超過容忍時間＝爐裡的渣凍住，這一爐廢了
--   blow_seen 最後一次真的有人鼓風的時刻（快照講「有沒有人在鼓風」用）
--   dead      1＝這一爐已經廢了（停風太久、被雨澆熄）
-- 一爐成不成只看這幾樣物理條件；沒有運氣、沒有熟練度（Ken 2027-01-01）。

local M = island_items.METAL
local MIN = 60 -- 一分鐘幾秒

local function now()
	return island_clock.now()
end

local function node_def(pos)
	return core.registered_nodes[core.get_node(pos).name]
end

-- 同一座爐換個樣子（點著、熄了）：方塊換掉、身上記的東西留著。
-- 用 set_node 不用 swap_node：火的登記表靠 on_construct／on_destruct 知道哪裡多了、少了一堆火
local function become(pos, name)
	local saved = core.get_meta(pos):to_table()
	core.set_node(pos, { name = name })
	core.get_meta(pos):from_table(saved)
end

-- 【相容，待收尾移除】伸手搆得到的最近一座爐（kind＝"bloomery"／"forge"）：位置, 方塊定義。只給舊的呼叫法（legacy_light）用
local furnace_names = {}
local function furnace_near(pos, kind)
	if not furnace_names[kind] then
		furnace_names[kind] = {}
		for name, def in pairs(core.registered_nodes) do
			if def._furnace == kind then
				table.insert(furnace_names[kind], name)
			end
		end
	end
	local r = M.reach_m
	local found = core.find_nodes_in_area(vector.offset(pos, -r, -r, -r), vector.offset(pos, r, r, r), furnace_names[kind])
	table.sort(found, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	for _, p in ipairs(found) do
		if vector.distance(pos, p) <= r then
			return p, node_def(p)
		end
	end
end

local function smelt_of(pos)
	return island_items.smelt(core.get_meta(pos):get_string("smelt"))
end

-- 這一爐總共要鼓多久的風（模擬秒）
local function need_s(sm)
	return (sm.preheat_min + sm.blow_min) * MIN
end

local function lit(pos)
	return core.get_node(pos).name == "island_nodes:bloomery_lit"
end

-- 照世界時鐘補算一座燒著的煉爐：停風太久＝廢了；燒完或廢了＝火熄。回傳還燒著沒有
local function update(pos)
	if not lit(pos) then
		return false
	end
	local meta = core.get_meta(pos)
	local sm = smelt_of(pos)
	local done = sm and meta:get_float("blown_s") >= need_s(sm)
	if not done and now() - meta:get_float("last_blow") > M.stall_min * MIN then
		meta:set_int("dead", 1)
	end
	if done or not sm or meta:get_int("dead") == 1 then
		become(pos, "island_nodes:bloomery_cold")
		return false
	end
	return true
end

-- 泥乾透了沒有
local function dry(pos)
	return now() - core.get_meta(pos):get_float("built_at") >= M.dry_days * 86400
end

-- 掛回 island_nodes/furnace.lua 的三個函式 --------------------------------

-- 快照裡「現在的樣子」
island_nodes.furnace_hooks.state = function(pos)
	local name = core.get_node(pos).name
	if name == "island_nodes:bloomery" then
		return dry(pos) and "泥乾透了" or "泥還是濕的"
	elseif name == "island_nodes:bloomery_lit" then
		if not update(pos) then
			return "火熄了，還沒敲開"
		end
		local seen = core.get_meta(pos):get_float("blow_seen") -- 最後一次真的有人鼓風的時刻（剛點火時沒有）
		local blowing = seen > 0 and now() - seen <= M.blow_tick_min * MIN * 1.5
		return blowing and "燒著，有人在鼓風" or "燒著，沒有人在鼓風"
	elseif name == "island_nodes:bloomery_cold" then
		return "火熄了，還沒敲開"
	end
end

-- 火熄了（鍛爐的炭燒完、露天被雨澆熄）
island_nodes.furnace_hooks.fire_out = function(pos, doused)
	local def = node_def(pos)
	if def._furnace == "forge" then
		become(pos, "island_nodes:forge")
	elseif lit(pos) then
		local sm = smelt_of(pos)
		if doused and not (sm and core.get_meta(pos):get_float("blown_s") >= need_s(sm)) then
			core.get_meta(pos):set_int("dead", 1)
		end
		become(pos, "island_nodes:bloomery_cold")
	end
end

-- 方塊的計時器（只是隔一會看一次；過了多久看的是世界時鐘）。回傳 true＝還燒著，下次再看
island_nodes.furnace_hooks.timer = function(pos)
	local def = node_def(pos)
	if def._furnace == "forge" then
		if now() < core.get_meta(pos):get_float("out_at") then
			return true
		end
		island_nodes.fire_out(pos, false)
		return false
	end
	return update(pos)
end

-- 生火 ------------------------------------------------------------------
-- D70：爐是 target 寫的那一座、料和取火的東西是 with 寫的那幾樣；世界不找最近的爐、不從身上另外挑料

local Rf = island_refs

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
	return true
end

local function bare(itemname)
	return island_actors.short_zh(itemname)
end

-- 這一格是哪一種爐（方塊資料的 _furnace：bloomery／forge；不是爐＝nil）
local function furnace_kind(p)
	local def = p and node_def(p)
	return def and def._furnace
end

-- 一種冶煉的礦（一爐的料裡，不是每一種冶煉都要的那一樣＝分得出是哪一種冶煉的那一樣）
local function ore_of(sm)
	for iname in pairs(sm.charge) do
		local shared = true
		for _, other in ipairs(island_items.SMELTS) do
			shared = shared and (other.charge or {})[iname] ~= nil
		end
		if not shared then
			return iname
		end
	end
end

-- with 寫的東西裡有哪一種冶煉的礦：那就是這一爐煉的（資料決定；沒寫礦＝nil）
local function smelt_by_ore(things)
	for _, sm in ipairs(island_items.SMELTS) do
		local ore = sm.charge and ore_of(sm)
		for _, t in ipairs(things) do
			if ore and t.name == ore then
				return sm
			end
		end
	end
end

-- 點爐共用：搆得到（R5）→ 料夠（R9／不夠）→ 取火的東西點得了；過了＝busy，done 裡試一次點火
local function light_at(st, t, things, need, spec)
	local undone = Rf.ACTIONS.start_fire.undone
	local q = Rf.query(st, {}, "start_fire")
	if not q:reach(t) then
		return q:fail() or true
	end
	local lack = Rf.materials(st, things, need, undone)
	if lack then
		return idle(st, lack)
	end
	local entries, near_fire = island_actors.kindle_parts(st, things)
	local ig, no_fire = island_items.can_kindle(entries, near_fire)
	if not ig then
		return idle(st, Rf.name(t) .. "點不著：" .. no_fire)
	end
	local at = Rf.where(t)
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = spec.mins * MIN, hand = ig.item, done = function(st2)
		if core.get_node(at).name ~= spec.node then
			st2.wake = Rf.name(t) .. "已經不是剛才那個樣子了，" .. undone
			return
		elseif Rf.materials(st2, things, need, undone) then
			st2.wake = "料不見了，" .. undone
			return
		end
		-- 試一次：器具照耗、成不成看天氣；沒點著料還在
		local lit, why = island_actors.kindle_with(st2, Rf.entries_of(st2, things), near_fire)
		if not lit then
			st2.wake = Rf.name(t) .. "沒點著：" .. why
			return
		end
		spec.lit(st2, at)
	end }
	return true
end

local function light_bloomery(st, t, things)
	local at = Rf.where(t)
	if update(at) then
		return idle(st, Rf.name(t) .. "已經燒著了，" .. Rf.ACTIONS.start_fire.undone)
	elseif core.get_node(at).name == "island_nodes:bloomery_cold" then
		return idle(st, Rf.name(t) .. "裡上一爐的東西還沒敲出來，" .. Rf.ACTIONS.start_fire.undone)
	end
	local sm = smelt_by_ore(things)
	if not sm then
		-- R9：with 沒寫礦（列出身上有的、煉得了的礦）
		local mine = {}
		for _, h in pairs(st.refs or {}) do
			for _, s2 in ipairs(island_items.SMELTS) do
				if h.kind == "held" and h.owner == st.id and s2.charge and h.name == ore_of(s2) then
					mine[#mine + 1] = h
				end
			end
		end
		table.sort(mine, function(x, y) return x.no < y.no end)
		return idle(st, Rf.say.role_missing("要煉的礦", mine, Rf.ACTIONS.start_fire.undone))
	end
	return light_at(st, t, things, sm.charge, { mins = M.light_min, node = "island_nodes:bloomery", lit = function(st2, p)
		if not dry(p) then
			-- 泥裡的水一受熱就把爐壁撐裂：爐子毀了，料還沒燒到，留在原地
			local def = node_def(p)
			core.remove_node(p)
			for _, g in ipairs(def._salvage or {}) do
				island_items.drop(p, g[1], g[2])
			end
			st2.wake = "火一燒起來，還沒乾透的爐壁就裂開、垮了"
			island_actors.log_event(st2, "煉爐沒乾透就點火，裂了")
			island_core.event("furnace_cracked", { who = st2.name, x = p.x, y = p.y, z = p.z })
			return
		end
		Rf.use_materials(st2, things, sm.charge)
		local meta = core.get_meta(p)
		meta:set_string("smelt", sm.id)
		meta:set_float("blown_s", 0)
		meta:set_float("last_blow", now())
		meta:set_float("lit_at", now())
		meta:set_float("blow_seen", 0)
		meta:set_int("dead", 0)
		become(p, "island_nodes:bloomery_lit")
		core.get_node_timer(p):start(M.timer_s)
		st2.wake = "料裝進煉爐，火生起來了"
		island_actors.remember(st2, "我把煉爐點著了")
		island_actors.log_event(st2, "點著了煉爐（" .. sm.zh .. "）")
		island_core.event("furnace_lit", { who = st2.name, smelt = sm.id, x = p.x, y = p.y, z = p.z })
	end })
end

local function light_forge(st, t, things)
	local at = Rf.where(t)
	if core.get_node(at).name ~= "island_nodes:forge" then
		return idle(st, Rf.name(t) .. "已經燒著了，" .. Rf.ACTIONS.start_fire.undone)
	end
	local fuel = island_items.forge_fuel()
	if not fuel then
		return idle(st, "沒有能在鍛爐裡燒的炭，" .. Rf.ACTIONS.start_fire.undone)
	end
	return light_at(st, t, things, fuel, { mins = M.forge.light_min, node = "island_nodes:forge", lit = function(st2, p)
		Rf.use_materials(st2, things, fuel)
		become(p, "island_nodes:forge_lit")
		-- 燒的是木炭記在火上（island_nodes.fire_fuel）
		island_nodes.light_fire(p, M.forge.burn_h * 3600, 1, next(fuel))
		st2.wake = "鍛爐裡的炭火生起來了"
		island_actors.remember(st2, "我在鍛爐裡生了火")
		island_actors.log_event(st2, "點著了鍛爐")
	end })
end

-- 【相容，待收尾移除】舊的呼叫法 light_furnace(st, 對象的字)：perceive.lua 的 start_fire 分支（子任務 1）還在這樣叫。
-- 照名字認是哪一種爐、伸手搆得到的那一座（不走過去），料和取火的東西照舊從身上挑（世界替他挑，D70 之前的做法）
local function legacy_light(st, target)
	target = target or ""
	local which = target:find("鍛爐", 1, true) and "forge" or target:find("煉爐", 1, true) and "bloomery" or nil
	local sm_named
	for _, sm in ipairs(island_items.SMELTS) do
		for _, n in ipairs(sm.names) do
			if not which and target:find(n, 1, true) then
				which, sm_named = "bloomery", sm
			end
		end
	end
	if not which then
		return false
	end
	local at = furnace_near(st.obj:get_pos(), which)
	if not at then
		return idle(st, "身邊沒有" .. (which == "forge" and "鍛爐" or "煉爐"))
	end
	local t = { no = Rf.cell_no(at, Rf.class_at(at) or "node"), kind = "part", pos = at,
		zh = which == "forge" and "鍛爐" or "煉爐" }
	-- 身上的每一樣都當成寫了；煉什麼：指名了就是那一種，沒指名＝身上有礦的第一種
	local things = {}
	for _, it in ipairs(st.held) do
		things[#things + 1] = { no = it.no or 0, tool = it.no ~= nil, kind = "held", owner = st.id, name = it.name,
			zh = bare(it.name), _entry = it }
	end
	if sm_named then
		local ore = ore_of(sm_named)
		local keep = {}
		for _, x in ipairs(things) do
			local other_ore = false
			for _, s2 in ipairs(island_items.SMELTS) do
				other_ore = other_ore or (s2 ~= sm_named and s2.charge and x.name == ore_of(s2))
			end
			if not other_ore or x.name == ore then
				keep[#keep + 1] = x
			end
		end
		things = keep
	end
	return which == "forge" and light_forge(st, t, things) or light_bloomery(st, t, things)
end

-- 在 target 寫的那一座爐裡生火（start_fire 的落地函式，island_firing.start_fire 轉過來）。
--   t＝那一座爐的 thing；got＝with 解出來的東西（{ 角色 = thing } 或清單）：一爐的料、取火的東西。
-- 回傳 true＝這裡處理了；false＝那一格不是爐
function island_actors.light_furnace(st, t, got)
	if type(t) ~= "table" then
		return legacy_light(st, t)
	end
	local p = Rf.where(t)
	local which = furnace_kind(p)
	if not which then
		return false
	end
	local things = Rf.list_of(got)
	if which == "forge" then
		return light_forge(st, t, things)
	end
	return light_bloomery(st, t, things)
end

-- 鼓風 ------------------------------------------------------------------

-- 鼓 target 寫的那一座燒著的煉爐，用 with 寫的那一個風箱：一直鼓到這一爐燒完、爐子熄了、風箱壞了，或身體有事、有人叫他。
-- 爐子只有在有人鼓風的時候才算數；兩個人對同一座爐鼓風不會比較快，但換手不必停。
-- 風箱壞了、不在手上了就停（不換身上另一個，D70）
island_actors.ACT.bellows = function(st, intent)
	local q = Rf.query(st, intent, "bellows")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local at = Rf.where(t)
	if furnace_kind(at) ~= "bloomery" then
		return q:wrong(t, "煉爐")
	end
	local got = q:with({ { id = "bellows", zh = "風箱", is = function(w)
		local def = w.name and core.registered_items[w.name]
		return def and def.groups and (def.groups.bellows or 0) > 0
	end } })
	if not got then
		return q:fail()
	end
	if not q:on_me(got.bellows) then
		return q:fail()
	end
	if not q:reach(t) then
		return q:fail()
	end
	if core.get_node(at).name == "island_nodes:bloomery" then
		return idle(st, Rf.name(t) .. "沒有燒著，" .. Rf.ACTIONS.bellows.undone)
	end
	if not update(at) then
		return idle(st, Rf.name(t) .. "的火已經熄了，" .. Rf.ACTIONS.bellows.undone)
	end
	local bellows = Rf.one_of(st, Rf.entry(st, got.bellows))
	local sm = smelt_of(at)
	local meta = core.get_meta(at)
	meta:set_float("last_blow", now()) -- 接上手了：從這一刻起算
	meta:set_float("blow_seen", now())
	local tick_s = M.blow_tick_min * MIN
	local todo = {}
	for i = 1, math.ceil((need_s(sm) - meta:get_float("blown_s")) / tick_s) + 1 do
		todo[i] = { x = at.x, z = at.z }
	end
	st.act = {
		kind = "work", effort = island_actors.EFFORT.bellows, zh = "在煉爐邊鼓風", todo = todo, i = 1, per = tick_s, left = tick_s, hand = bellows.name,
		each = function(st2, _, a)
			local function stop(why)
				a.why, a.i = why, #a.todo
			end
			-- 這個人從上一次結算鼓到現在沒停過：這一段不拿「停風多久」來判（累的人一下一下鼓得慢，
			-- 兩次結算隔得久，不等於停風）。爐子被別的事弄熄了（雨、別人先鼓滿）才停
			if not lit(at) then
				return stop(core.get_meta(at):get_int("dead") == 1 and "dead" or "done")
			end
			if not Rf.has_entry(st2, bellows) then
				return stop("notool")
			end
			local m = core.get_meta(at)
			-- 這一段算多少：最多一個 tick，而且不跟別人同時鼓的那一段重複算
			local credit = math.min(tick_s, now() - m:get_float("last_blow"))
			m:set_float("blown_s", m:get_float("blown_s") + credit)
			m:set_float("last_blow", now())
			m:set_float("blow_seen", now())
			a.blown = (a.blown or 0) + credit
			if not update(at) then
				return stop("done")
			end
			if island_actors.wear_tool(st2, bellows, M.blow_tick_min) then
				return stop("broke")
			end
			-- 身體的警報、有人對他說話（這一輪新出現的「剛剛」）：停手回神
			if st2.wake then
				a.interrupt = st2.wake
				return stop("interrupt")
			end
		end,
		finish = function(st2, a)
			local mins = math.floor((a.blown or 0) / MIN + 0.5)
			island_actors.log_event(st2, ("鼓風 %d 分鐘（%s）"):format(mins, a.why or "?"))
			island_core.event("bellows", { who = st2.name, min = mins, why = a.why })
			if a.why == "done" then
				return "爐裡的炭燒完了，火落下去了"
			elseif a.why == "dead" then
				return "爐裡的火熄了，風鼓不進去了"
			elseif a.why == "broke" or a.why == "notool" then
				return "風箱不能用了，鼓風停下來了"
			elseif a.why == "interrupt" then
				return "鼓風停下來了；" .. a.interrupt
			end
			return "鼓了一陣風，爐子還在燒"
		end,
	}
end

-- 【相容，待收尾移除】舊的 do_bellows(st)：perceive.lua 的 bellows 分支（子任務 1）還在叫；bellows 登記在 ACT 之後分派先走 ACT，
-- 走到這裡＝沒有 intent 可看：照「什麼都沒寫」回報（R1），不替他找爐、拿風箱
function island_actors.do_bellows(st)
	return island_actors.ACT.bellows(st, { action = "bellows" })
end

-- 開爐 ------------------------------------------------------------------

-- 同一座爐、同一爐永遠得到同一個 0..1 的數（固定種子，SPEC 第二原則）
local function luck(pos, meta)
	return island_clock.rand(pos.x * 31 + pos.y * 7 + pos.z * 17, math.floor(meta:get_float("lit_at")) + meta:get_int("uses"))
end

-- 個數講成一串：「粗鐵×31、渣×1」
local function list_zh(got)
	local out = {}
	for _, g in ipairs(got) do
		out[#out + 1] = bare(g[1]) .. "×" .. g[2]
	end
	return table.concat(out, "、")
end

-- ---- 開爐、重打的共用（D70：爐、砧、工具、要重打的那一件都是 with 寫的那幾樣；世界不找最近的、不從身上挑）

local CRAFT_UNDONE = Rf.ACTIONS.craft.undone

-- 這一格是不是 node 那一種方塊（"group:anvil" 這種寫法照群組看）
local function is_node(p, node)
	local name = p and core.get_node(p).name
	if not name then
		return false
	end
	if node:sub(1, 6) == "group:" then
		local def = core.registered_nodes[name]
		return def ~= nil and (def.groups[node:sub(7)] or 0) > 0
	end
	return name == node
end

-- with 寫的東西裡，是 want(p) 那一種地方的那一個（爐、砧）
local function place_in(things, want)
	for _, t in ipairs(things) do
		if t.kind ~= "held" and want(Rf.where(t)) then
			return t
		end
	end
end

-- 配方要的工具，一樣一樣對 with 寫的那幾件（skip＝不拿來當工具的那一件：要重打的那一件）。
-- 齊＝那幾筆（身上的 table）；缺＝nil, R9 回報句（列出身上那一類有哪幾件）
local function tools_in(st, recipe, things, skip)
	local out, used = {}, {}
	for _, need in ipairs(island_items.recipe_tools(recipe)) do
		local function fits(name)
			local def = name and core.registered_items[name]
			return need.item and name == need.item or need.group and def and def.groups and (def.groups[need.group] or 0) > 0
		end
		local hit
		for _, t in ipairs(things) do
			if not hit and t ~= skip and not used[t] and t.kind == "held" and fits(t.name) then
				hit = t
			end
		end
		if not hit then
			local zh = need.item and bare(need.item) or (island_items.GROUP_ZH and island_items.GROUP_ZH[need.group]) or need.group
			local mine = {}
			for _, h in pairs(st.refs or {}) do
				if h.kind == "held" and h.owner == st.id and fits(h.name) then
					mine[#mine + 1] = h
				end
			end
			table.sort(mine, function(x, y) return x.no < y.no end)
			return nil, Rf.say.role_missing(zh, mine, CRAFT_UNDONE)
		end
		used[hit] = true
		local e = hit._entry or Rf.entry(st, hit)
		if not e then
			return nil, Rf.say.not_on_me(hit, Rf.where_zh(st, st.obj:get_pos(), hit), CRAFT_UNDONE)
		end
		out[#out + 1] = e
	end
	return out
end

-- 那幾件還在身上嗎（壞了、給人了＝不在；不換同一種的另一件）
local function all_held(st, entries)
	for _, e in ipairs(entries) do
		if not Rf.has_entry(st, e) then
			return false
		end
	end
	return true
end

-- 搆不搆得到那個地方（R5，不走過去）
local function in_reach(st, t)
	local q = Rf.query(st, {}, "craft")
	if q:reach(t) then
		return true
	end
	q:fail()
	return false
end

-- 【相容，待收尾移除】舊的呼叫法 CRAFT_SPECIAL[…](st, recipe, target, reason)：actions.lua 舊的 do_craft（子任務 2）還在這樣叫。
-- 身上每一樣都當成寫了、伸手搆得到的爐和砧也當成寫了（世界替他挑：D70 之前的做法）
local function legacy_things(st)
	local things = {}
	for _, it in ipairs(st.held) do
		things[#things + 1] = { no = it.no or 0, tool = it.no ~= nil, kind = "held", owner = st.id, name = it.name,
			zh = bare(it.name), _entry = it }
	end
	local pos = st.obj:get_pos()
	for _, names in ipairs({ { "island_nodes:bloomery_cold", "island_nodes:bloomery", "island_nodes:bloomery_lit" },
		{ "island_nodes:forge_lit" }, { "group:anvil" } }) do
		local p = core.find_node_near(pos, M.reach_m, names)
		if p then
			things[#things + 1] = { no = Rf.cell_no(p, Rf.class_at(p) or "node"), kind = "part", pos = p,
				zh = node_def(p).description }
		end
	end
	return things
end

-- 開爐：with 寫火熄了的那一座煉爐和敲爐的鎚。敲下來的那一團拿在手上；沒燒到的料落在爐邊，回報講那一堆的格子與編號
island_actors.CRAFT_SPECIAL.open_furnace = function(st, recipe, got)
	local things = type(got) == "table" and Rf.list_of(got) or legacy_things(st)
	local t = place_in(things, function(p) return furnace_kind(p) == "bloomery" end)
	if not t then
		return idle(st, Rf.say.role_missing("煉爐", {}, CRAFT_UNDONE))
	end
	if not in_reach(st, t) then
		return true
	end
	local at = Rf.where(t)
	if update(at) then
		return idle(st, Rf.name(t) .. "還燒著，開不得，" .. CRAFT_UNDONE)
	elseif core.get_node(at).name ~= "island_nodes:bloomery_cold" then
		return idle(st, Rf.name(t) .. "裡沒有燒過的東西，" .. CRAFT_UNDONE)
	end
	local tools, lack = tools_in(st, recipe, things)
	if not tools then
		return idle(st, lack)
	end
	st.act = { kind = "busy", effort = recipe.effort or island_actors.EFFORT.craft, left = recipe.mins * MIN, hand = recipe.hand, done = function(st2)
		if not all_held(st2, tools) then
			st2.wake = "工具不在手上了，沒做成"
			return
		elseif core.get_node(at).name ~= "island_nodes:bloomery_cold" then
			st2.wake = Rf.name(t) .. "已經被人敲開了"
			return
		end
		local meta = core.get_meta(at)
		local sm = smelt_of(at)
		local frac = math.min(1, meta:get_float("blown_s") / need_s(sm))
		local ok = meta:get_int("dead") ~= 1 and frac >= 1
		local out = {}
		if ok then
			local kg = sm.yield_kg[1] + (sm.yield_kg[2] - sm.yield_kg[1]) * luck(at, meta)
			out[1] = { sm.product, math.max(1, math.floor(kg / island_items.kg(sm.product) + 0.5)) }
		else
			-- 廢了的一爐：燒掉的料成了一團渣；還沒燒到的料照比例留著
			out[1] = { M.slag, 1 }
			local names = {}
			for iname in pairs(sm.charge) do
				names[#names + 1] = iname
			end
			table.sort(names)
			for _, iname in ipairs(names) do
				local n = math.floor(sm.charge[iname] * (1 - frac) + 1e-9)
				if n > 0 then
					out[#out + 1] = { iname, n }
				end
			end
		end
		-- 敲下來的那一團拿在手上（拿不動的落在腳邊，add_to_held 照實講）；沒燒到的料留在爐邊的地上
		island_actors.add_to_held(st2, out[1][1], out[1][2])
		local left = {}
		for i = 2, #out do
			local obj = island_items.drop(vector.offset(at, 0, 1, 0), out[i][1], out[i][2])
			local h = Rf.heap_ref(obj, out[i][1])
			left[#left + 1] = (h and (Rf.tag(h.no) .. " ") or "") .. list_zh({ out[i] }) .. (h and (" " .. Rf.xyz(h.pos)) or "")
		end
		for _, tool in ipairs(tools) do
			island_actors.wear_tool(st2, tool, recipe.mins)
		end
		-- 爐子燒過一爐；燒滿它撐得住的爐數，爐壁就燒穿了
		local uses = meta:get_int("uses") + 1
		local def = node_def(at)
		local said = (ok and "敲開煉爐，得到" or "敲開煉爐，裡面沒有結成塊，只有") .. list_zh({ out[1] })
		if #left > 0 then
			said = said .. "；沒燒到的" .. table.concat(left, "、") .. "留在爐邊"
		end
		if uses >= M.bloomery_smelts then
			core.remove_node(at)
			for _, g in ipairs(def._salvage or {}) do
				island_items.drop(at, g[1], g[2])
			end
			said = said .. "；爐壁燒穿了，煉爐垮成一堆土"
		else
			meta:set_int("uses", uses)
			become(at, "island_nodes:bloomery")
		end
		st2.wake = said
		island_actors.remember(st2, ok and ("我開了一爐，得到" .. bare(sm.product)) or "我開了一爐，沒有煉成")
		island_actors.log_event(st2, "開爐：" .. said)
		island_core.event("furnace_opened", { who = st2.name, smelt = sm.id, ok = ok })
	end }
	return true
end

-- 重打 ------------------------------------------------------------------

-- 把磨耗了的鐵器在鍛爐裡補上鐵重打：用掉多少就補多少，打完那一件跟新的一樣。
-- 要重打的那一件＝got.target（分派把 target 寫的那一件放在這裡）；沒放＝with 裡唯一一件用舊了、又不是拿來當工具的鐵器。
-- with 還要寫：燒著的鍛爐、石砧、鎚、夾、風箱、補的鐵料（照那一件磨掉多少）
island_actors.CRAFT_SPECIAL.reforge = function(st, recipe, got)
	local RF = island_items.REFORGE
	local legacy = type(got) ~= "table"
	local things = legacy and legacy_things(st) or Rf.list_of(got)
	local function worn(t)
		local e = t and t.kind == "held" and (t._entry or Rf.entry(st, t))
		return e and RF.kg[e.name] and (e.used or 0) > 0 and e or nil
	end
	local item = not legacy and got.target or nil
	if item and not worn(item) then
		return idle(st, Rf.say.wrong(item, Rf.where_zh(st, st.obj:get_pos(), item), "用舊了的鐵器", CRAFT_UNDONE))
	end
	if not item then
		-- 【相容，待收尾移除】舊的呼叫法：對象的字裡指名了哪一種、就是那一種裡磨得最厲害的一件；沒指名＝全部裡磨得最厲害的
		local cands = {}
		for _, t in ipairs(things) do
			if worn(t) and (not legacy or tools_in(st, recipe, things, t)) then
				cands[#cands + 1] = t
			end
		end
		if legacy then
			local keys = {}
			for _, t in ipairs(cands) do
				keys[#keys + 1] = t.name
			end
			local i, named = island_actors.pick_named(got or "", island_actors.item_entries(), keys)
			local worst = 0
			for _, t in ipairs(cands) do
				local e = worn(t)
				local f = island_items.wear_frac(e.name, e.used)
				if f > worst and ((i and t.name == keys[i]) or (not i and not named)) then
					item, worst = t, f
				end
			end
			if not item then
				return idle(st, named and ("身上沒有用舊了的" .. named) or "身上沒有用舊了的鐵器")
			end
		elseif #cands == 0 then
			return idle(st, Rf.say.empty("要重打哪一件", CRAFT_UNDONE))
		elseif #cands > 1 then
			local list = {}
			for k, t in ipairs(cands) do
				list[k] = Rf.name(t)
			end
			return idle(st, "with 寫了" .. #cands .. " 件用舊的鐵器（" .. table.concat(list, "、") .. "），重打一次打一件，" .. CRAFT_UNDONE)
		else
			item = cands[1]
		end
	end
	local entry = worn(item)
	local forge = place_in(things, function(p) return is_node(p, recipe.near_node) end)
	if not forge then
		return idle(st, Rf.say.role_missing("燒著的鍛爐", {}, CRAFT_UNDONE))
	end
	local anvil = place_in(things, function(p) return is_node(p, recipe.near_also) end)
	if not anvil then
		return idle(st, Rf.say.role_missing("石砧", {}, CRAFT_UNDONE))
	end
	if not in_reach(st, forge) or not in_reach(st, anvil) then
		return true
	end
	local need = island_items.reforge_need(entry.name, entry.used)
	local mats = {}
	for _, t in ipairs(things) do
		if t ~= item and t.kind == "held" then
			mats[#mats + 1] = t
		end
	end
	local lack = Rf.materials(st, mats, need, CRAFT_UNDONE)
	if lack then
		return idle(st, lack)
	end
	local tools, no_tool = tools_in(st, recipe, things, item)
	if not tools then
		return idle(st, no_tool)
	end
	local zh = bare(entry.name)
	local fp, ap = Rf.where(forge), Rf.where(anvil)
	st.act = { kind = "busy", effort = recipe.effort or island_actors.EFFORT.craft, left = recipe.mins * MIN, hand = entry.name, done = function(st2)
		if not all_held(st2, tools) then
			st2.wake = "工具不在手上了，沒做成"
			return
		elseif not Rf.has_entry(st2, entry) then
			st2.wake = zh .. "不在手上了，沒做成"
			return
		elseif not is_node(fp, recipe.near_node) or not is_node(ap, recipe.near_also) then
			st2.wake = Rf.name(forge) .. "的火熄了，沒做成"
			return
		elseif Rf.materials(st2, mats, need, CRAFT_UNDONE) then
			st2.wake = "材料不見了，沒做成"
			return
		end
		Rf.use_materials(st2, mats, need)
		entry.used = nil
		for _, tool in ipairs(tools) do
			island_actors.wear_tool(st2, tool, recipe.mins)
		end
		st2.wake = "把" .. zh .. "重打好了"
		island_actors.remember(st2, "我把" .. zh .. "重打過了")
		island_actors.log_event(st2, "重打了" .. zh)
	end }
	return true
end
