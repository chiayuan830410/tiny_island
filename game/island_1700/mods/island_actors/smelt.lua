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

-- 身邊最近的一座爐（kind＝"bloomery"／"forge"）：位置, 方塊定義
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

-- 點不點得著：跟生火、炭坑、窯同一個判斷（取火表 island_items.can_kindle；SPEC §3.5.1「對外的判斷」）。
-- 點得了＝那一筆取火的法子；點不了＝nil, 照實講的原因
local function can_light(st)
	return island_items.can_kindle(st.held, island_actors.fire_beside(st))
end

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
	return true
end

local function bare(itemname)
	return island_actors.short_zh(itemname)
end

-- 這一爐的料（charge：物品 → 個數）缺哪一樣；手上的、腳邊地上的都算。不缺＝nil
local function missing(st, charge)
	local names = {}
	for iname in pairs(charge) do
		names[#names + 1] = iname
	end
	table.sort(names)
	for _, iname in ipairs(names) do
		if not island_actors.has_material(st, iname, charge[iname], true) then
			return iname
		end
	end
end

-- 對象指的是哪一種冶煉：寫了哪一種的叫法就是那一種；沒寫＝料湊得齊的第一種；都湊不齊＝表上第一種（拿來回報缺什麼）
local function pick_smelt(st, text)
	local ready, first
	for _, sm in ipairs(island_items.SMELTS) do
		if sm.charge then -- 礦石還沒登記的那幾種沒有 charge（island_items.metal_hookup）
			for _, n in ipairs(sm.names) do
				if (text or ""):find(n, 1, true) then
					return sm
				end
			end
			first = first or sm
			ready = ready or (not missing(st, sm.charge) and sm)
		end
	end
	return ready or first
end

local function light_bloomery(st, target)
	local pos = st.obj:get_pos()
	local at = furnace_near(pos, "bloomery")
	if not at then
		return idle(st, "身邊沒有煉爐")
	end
	if update(at) then
		return idle(st, "煉爐已經燒著了")
	elseif core.get_node(at).name == "island_nodes:bloomery_cold" then
		return idle(st, "煉爐裡上一爐的東西還沒敲出來")
	end
	local sm = pick_smelt(st, target)
	if not sm then
		return idle(st, "沒有能放進煉爐煉的東西")
	end
	local lack = missing(st, sm.charge)
	if lack then
		return idle(st, "材料不夠，缺" .. bare(lack))
	end
	local ig = can_light(st)
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = M.light_min * MIN, hand = ig.item, done = function(st2)
		local lit, no_fire
		if core.get_node(at).name ~= "island_nodes:bloomery" then
			st2.wake = "煉爐已經不是剛才那個樣子了"
			return
		elseif missing(st2, sm.charge) then
			st2.wake = "材料不見了，沒裝成爐"
			return
		end
		-- 試一次：器具照耗、成不成看天氣；沒點著料還在
		lit, no_fire = island_actors.kindle(st2)
		if not lit then
			st2.wake = "煉爐沒點著：" .. no_fire
		elseif not dry(at) then
			-- 泥裡的水一受熱就把爐壁撐裂：爐子毀了，料還沒燒到，留在原地
			local def = node_def(at)
			core.remove_node(at)
			for _, g in ipairs(def._salvage or {}) do
				island_items.drop(at, g[1], g[2])
			end
			st2.wake = "火一燒起來，還沒乾透的爐壁就裂開、垮了"
			island_actors.log_event(st2, "煉爐沒乾透就點火，裂了")
			island_core.event("furnace_cracked", { who = st2.name, x = at.x, y = at.y, z = at.z })
		else
			for iname, cnt in pairs(sm.charge) do
				island_actors.use_material(st2, iname, cnt, true)
			end
			local meta = core.get_meta(at)
			meta:set_string("smelt", sm.id)
			meta:set_float("blown_s", 0)
			meta:set_float("last_blow", now())
			meta:set_float("lit_at", now())
			meta:set_float("blow_seen", 0)
			meta:set_int("dead", 0)
			become(at, "island_nodes:bloomery_lit")
			core.get_node_timer(at):start(M.timer_s)
			st2.wake = "料裝進煉爐，火生起來了"
			island_actors.remember(st2, "我把煉爐點著了")
			island_actors.log_event(st2, "點著了煉爐（" .. sm.zh .. "）")
			island_core.event("furnace_lit", { who = st2.name, smelt = sm.id, x = at.x, y = at.y, z = at.z })
		end
	end }
	return true
end

local function light_forge(st)
	local pos = st.obj:get_pos()
	local at = furnace_near(pos, "forge")
	if not at then
		return idle(st, "身邊沒有鍛爐")
	end
	if core.get_node(at).name ~= "island_nodes:forge" then
		return idle(st, "鍛爐已經燒著了")
	end
	local fuel = island_items.forge_fuel()
	if not fuel then
		return idle(st, "沒有能在鍛爐裡燒的炭")
	end
	if missing(st, fuel) then
		return idle(st, "材料不夠，缺" .. bare(next(fuel)))
	end
	local ig = can_light(st)
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = M.forge.light_min * MIN, hand = ig.item, done = function(st2)
		local lit, no_fire
		if core.get_node(at).name ~= "island_nodes:forge" then
			st2.wake = "鍛爐已經不是剛才那個樣子了"
			return
		elseif missing(st2, fuel) then
			st2.wake = "材料不見了，沒生成火"
			return
		end
		lit, no_fire = island_actors.kindle(st2)
		if not lit then
			st2.wake = "鍛爐沒點著：" .. no_fire
		else
			for iname, cnt in pairs(fuel) do
				island_actors.use_material(st2, iname, cnt, true)
			end
			become(at, "island_nodes:forge_lit")
			-- 燒的是木炭記在火上（island_nodes.fire_fuel）
			island_nodes.light_fire(at, M.forge.burn_h * 3600, 1, next(fuel))
			st2.wake = "鍛爐裡的炭火生起來了"
			island_actors.remember(st2, "我在鍛爐裡生了火")
			island_actors.log_event(st2, "點著了鍛爐")
		end
	end }
	return true
end

-- 生火（start_fire）的對象寫了煉爐、鍛爐（或哪一種冶煉的叫法）：在那座爐裡生火。
-- 回傳 true＝這裡處理了；false＝對象講的不是爐子，照原本的生火
function island_actors.light_furnace(st, target)
	target = target or ""
	local which = target:find("鍛爐", 1, true) and "forge" or target:find("煉爐", 1, true) and "bloomery" or nil
	if not which then
		for _, sm in ipairs(island_items.SMELTS) do
			for _, n in ipairs(sm.names) do
				which = which or (target:find(n, 1, true) and "bloomery")
			end
		end
	end
	if not which then
		return false
	end
	local _, no_fire = can_light(st)
	if no_fire then
		return idle(st, (which == "forge" and "鍛爐" or "煉爐") .. "點不著：" .. no_fire)
	end
	if which == "forge" then
		return light_forge(st)
	end
	return light_bloomery(st, target)
end

-- 鼓風 ------------------------------------------------------------------

-- 對著身邊燒著的煉爐鼓風：一直鼓到這一爐燒完、爐子熄了、風箱壞了，或身體有事、有人叫他。
-- 爐子只有在有人鼓風的時候才算數；兩個人對同一座爐鼓風不會比較快，但換手不必停
function island_actors.do_bellows(st)
	local pos = st.obj:get_pos()
	if not island_actors.entry_by_group(st, "bellows") then
		return idle(st, "手上沒有風箱")
	end
	local at = furnace_near(pos, "bloomery")
	if not at or core.get_node(at).name == "island_nodes:bloomery" then
		return idle(st, "身邊沒有燒著的煉爐")
	end
	if not update(at) then
		return idle(st, "煉爐的火已經熄了")
	end
	local sm = smelt_of(at)
	local meta = core.get_meta(at)
	meta:set_float("last_blow", now()) -- 接上手了：從這一刻起算
	meta:set_float("blow_seen", now())
	local tick_s = M.blow_tick_min * MIN
	local todo = {}
	for i = 1, math.ceil((need_s(sm) - meta:get_float("blown_s")) / tick_s) + 1 do
		todo[i] = { x = at.x, z = at.z }
	end
	local bellows = island_actors.entry_by_group(st, "bellows")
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
			local tool = island_actors.entry_by_group(st2, "bellows")
			if not tool then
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
			if island_actors.wear_tool(st2, tool, M.blow_tick_min) then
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
	return true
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

island_actors.CRAFT_SPECIAL.open_furnace = function(st, recipe)
	if not island_actors.recipe_tool_entries(st, recipe) then
		return idle(st, "沒有趁手的工具，做不了")
	end
	local at = furnace_near(st.obj:get_pos(), "bloomery")
	if not at then
		return idle(st, "這裡做不了——身邊沒有煉爐")
	end
	if update(at) then
		return idle(st, "煉爐還燒著，開不得")
	elseif core.get_node(at).name ~= "island_nodes:bloomery_cold" then
		return idle(st, "煉爐裡沒有燒過的東西")
	end
	st.act = { kind = "busy", effort = recipe.effort or island_actors.EFFORT.craft, left = recipe.mins * MIN, hand = recipe.hand, done = function(st2)
		local tools = island_actors.recipe_tool_entries(st2, recipe)
		if not tools then
			st2.wake = "工具不在手上了，沒做成"
			return
		elseif core.get_node(at).name ~= "island_nodes:bloomery_cold" then
			st2.wake = "煉爐已經被人敲開了"
			return
		end
		local meta = core.get_meta(at)
		local sm = smelt_of(at)
		local frac = math.min(1, meta:get_float("blown_s") / need_s(sm))
		local ok = meta:get_int("dead") ~= 1 and frac >= 1
		local got = {}
		if ok then
			local kg = sm.yield_kg[1] + (sm.yield_kg[2] - sm.yield_kg[1]) * luck(at, meta)
			got[1] = { sm.product, math.max(1, math.floor(kg / island_items.kg(sm.product) + 0.5)) }
		else
			-- 廢了的一爐：燒掉的料成了一團渣；還沒燒到的料照比例留著
			got[1] = { M.slag, 1 }
			local names = {}
			for iname in pairs(sm.charge) do
				names[#names + 1] = iname
			end
			table.sort(names)
			for _, iname in ipairs(names) do
				local n = math.floor(sm.charge[iname] * (1 - frac) + 1e-9)
				if n > 0 then
					got[#got + 1] = { iname, n }
				end
			end
		end
		-- 敲下來的那一團拿在手上；沒燒到的料留在爐邊的地上
		island_actors.add_to_held(st2, got[1][1], got[1][2])
		for i = 2, #got do
			island_items.drop(vector.offset(at, 0, 1, 0), got[i][1], got[i][2])
		end
		for _, tool in ipairs(tools) do
			island_actors.wear_tool(st2, tool, recipe.mins)
		end
		-- 爐子燒過一爐；燒滿它撐得住的爐數，爐壁就燒穿了
		local uses = meta:get_int("uses") + 1
		local def = node_def(at)
		local said = (ok and "敲開煉爐，得到" or "敲開煉爐，裡面沒有結成塊，只有") .. list_zh({ got[1] })
		if #got > 1 then
			table.remove(got, 1)
			said = said .. "；沒燒到的" .. list_zh(got) .. "留在爐邊"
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
-- 對象寫「重打 斧頭」；沒寫哪一件＝身上磨得最厲害的那一件
island_actors.CRAFT_SPECIAL.reforge = function(st, recipe, target)
	local R = island_items.REFORGE
	local keys = {}
	for _, it in ipairs(st.held) do
		if R.kg[it.name] and (it.used or 0) > 0 then
			keys[#keys + 1] = it.name
		end
	end
	local i, named = island_actors.pick_named(target or "", island_actors.item_entries(), keys)
	-- 指名了哪一種就是那一種裡磨得最厲害的一件；沒指名＝全部裡磨得最厲害的一件
	local entry, worst = nil, 0
	for _, it in ipairs(st.held) do
		local frac = R.kg[it.name] and island_items.wear_frac(it.name, it.used) or 0
		if frac > worst and ((i and it.name == keys[i]) or (not i and not named)) then
			entry, worst = it, frac
		end
	end
	if not entry then
		return idle(st, named and ("身上沒有用舊了的" .. named) or "身上沒有用舊了的鐵器")
	end
	local need = island_items.reforge_need(entry.name, entry.used)
	for _, iname in ipairs(R.order) do
		if need[iname] and not island_actors.has_material(st, iname, need[iname], false) then
			return idle(st, "材料不夠，缺" .. bare(iname))
		end
	end
	if not island_actors.recipe_tool_entries(st, recipe) then
		return idle(st, "沒有趁手的工具，做不了")
	end
	local pos = st.obj:get_pos()
	if not island_actors.at_hand(pos, { [recipe.near_node] = true }) then
		return idle(st, "這裡做不了——" .. recipe.near_zh)
	elseif not island_actors.at_hand(pos, { [recipe.near_also] = true }) then
		return idle(st, "這裡做不了——" .. recipe.near_also_zh)
	end
	local zh = bare(entry.name)
	st.act = { kind = "busy", effort = recipe.effort or island_actors.EFFORT.craft, left = recipe.mins * MIN, hand = entry.name, done = function(st2)
		local tools = island_actors.recipe_tool_entries(st2, recipe)
		local still
		for _, it in ipairs(st2.held) do
			still = still or it == entry
		end
		if not tools then
			st2.wake = "工具不在手上了，沒做成"
			return
		elseif not still then
			st2.wake = zh .. "不在手上了，沒做成"
			return
		end
		for _, iname in ipairs(R.order) do
			if need[iname] and not island_actors.has_material(st2, iname, need[iname], false) then
				st2.wake = "材料不見了，沒做成"
				return
			end
		end
		for iname, cnt in pairs(need) do
			island_actors.use_material(st2, iname, cnt, false)
		end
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
