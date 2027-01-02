-- 挖礦、敲石頭地（SPEC §3.5.4、§4.3 挖掘）。走 dig 這個動作（actions.lua）：target 寫礦點的編號，
-- 或 at 寫的那一格是礦或石頭地——那一格就照這裡的規則挖（mine_cell）。用什麼挖＝with 寫的那把鎬，不寫＝空手。
-- 哪個方塊挖得到什麼、要不要鎬、挖多久都寫在方塊定義的 _mine 上（island_nodes.MINABLE），這裡不認名字。

local MINE = {
	see_m = 20,    -- 【相容，待收尾移除】ore_named 找礦看多遠（公尺）；快照看礦點照「看到」欄的範圍
	up_m = 6,      -- 找的時候上下各看幾格
	reach_m = 3,   -- 【相容，待收尾移除】舊的挖法走到之後離那一格這麼近才挖（公尺）
	stand_m = 1.2, -- 【相容，待收尾移除】舊的挖法走過去時停在離那一格多遠的地方（公尺）
	eye_m = 1.5,   -- 眼睛離腳多高（公尺）
	ray_step_m = 0.5, -- 看得到看不到，沿視線每隔多遠查一格（公尺）
	look_max = 6,  -- 每一種只查最近的幾格有沒有被擋住（省計算）
}

-- 【相容，待收尾移除】ore_named 找礦看多遠：跟快照「看到」欄講礦點的範圍同一個函式（看樹的距離，SPEC §4.2），不超過 see_m
local function see_r()
	return math.min(MINE.see_m, island_actors.sight_r("tree"))
end

local by_key, by_node, entries = {}, {}, {}
for _, m in ipairs(island_nodes.MINABLE) do
	by_key[m.key], by_node[m.node] = m, m
	entries[#entries + 1] = { key = m.key, names = m.names }
end

-- 那一格挖得到東西嗎（回傳它的 _mine）
function island_actors.minable_at(p)
	return by_node[core.get_node(p).name]
end

-- 從 eye 看得到 target 嗎：中間有實心的東西（岩壁、土坡、樹幹、牆）就看不到；水、樹葉不擋
local function clear(eye, target)
	local d = vector.distance(eye, target)
	local dir = vector.direction(eye, target)
	for s = MINE.ray_step_m, d - MINE.ray_step_m, MINE.ray_step_m do
		local def = core.registered_nodes[core.get_node(vector.round(vector.add(eye, vector.multiply(dir, s)))).name]
		if def and def.walkable and (def.groups.leaves or 0) == 0 then
			return false
		end
	end
	return true
end

-- list（同一種方塊的位置）裡離 pos 最近、r 公尺內、看得到的那一格。
-- 看的是那一格上面的空處：礦都露在地表或洞底
local function nearest_in(pos, list, r)
	table.sort(list, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	local eye = vector.offset(pos, 0, MINE.eye_m, 0)
	for i = 1, math.min(MINE.look_max, #list) do
		local p = list[i]
		local d = vector.distance(pos, p)
		if d <= r and (d < island_actors.NEAR_M or clear(eye, vector.offset(p, 0, 1, 0))) then
			return p, d
		end
	end
end

local function box(pos, r)
	return vector.offset(pos, -r, -MINE.up_m, -r), vector.offset(pos, r, MINE.up_m, r)
end

-- r 公尺內每一種礦點方塊、噴氣孔看得到的最近那一格：方塊名 → { p, d }。認群組，一次找完
local SITE_GROUPS = { "group:ore", "group:fumarole" }
local function sites_near(pos, r)
	local minp, maxp = box(pos, r)
	local by = {}
	for _, p in ipairs(core.find_nodes_in_area(minp, maxp, SITE_GROUPS)) do
		local name = core.get_node(p).name
		by[name] = by[name] or {}
		table.insert(by[name], p)
	end
	local out = {}
	for name, list in pairs(by) do
		local p, d = nearest_in(pos, list, r)
		if p then
			out[name] = { p = p, d = d }
		end
	end
	return out
end

-- 石頭地：只算上面是空的那一格（埋在土底下的不算）
local function rock_near(pos, r)
	local minp, maxp = box(pos, r)
	return nearest_in(pos, core.find_nodes_in_area_under_air(minp, maxp, { island_nodes.ROCK.node }), r)
end

-- 快照用：r 公尺內看得到的礦點與噴氣孔，每一種講最近的一處（照礦表的順序，噴氣孔最後）。
-- 每一筆 { key＝通則的條目, zh＝叫法, seen＝「看到」欄的開頭, tail＝接在方位後面的話, pos, d }
function island_actors.ores_seen(pos, r)
	local near = sites_near(pos, r)
	local out = {}
	for _, m in ipairs(island_nodes.MINABLE) do
		local at = m.ore and near[m.node]
		if at then
			out[#out + 1] = { key = "ore:" .. m.key, zh = m.zh, seen = m.ore.seen, pos = at.p, d = at.d }
		end
	end
	local F = island_nodes.FUMAROLE
	if near[F.node] then
		out[#out + 1] = { key = "ore:" .. F.id, zh = F.zh, seen = F.seen, tail = F.seen_tail,
			pos = near[F.node].p, d = near[F.node].d }
	end
	return out
end

-- 【相容，待收尾移除】照叫法找看得到的最近那一格：只剩 actions.lua 舊的 do_dig（子任務 2）在叫；dig 改成編號之後刪。
-- 回傳 位置, 叫法, _mine（噴氣孔沒有 _mine）
function island_actors.ore_named(pos, text)
	text = text or ""
	local F = island_nodes.FUMAROLE
	-- 對象欄裡沒有寫出任何一種的完整叫法：不必找（「土」不算提到「硝土」）
	local any = text:find(F.zh, 1, true) ~= nil
	for _, f in pairs(island_actors.mentions(text, entries, island_actors.item_vocab())) do
		any = any or f.tier >= island_actors.FIT_IN
	end
	if not any then
		return nil
	end
	local r = see_r()
	local near = sites_near(pos, r)
	local present, at = {}, {}
	for _, m in ipairs(island_nodes.MINABLE) do
		local found = near[m.node]
		if m.open_only then
			local p, d = rock_near(pos, r)
			found = p and { p = p, d = d }
		end
		if found then
			present[#present + 1], at[m.key] = m.key, found
		end
	end
	table.sort(present, function(a, b)
		return at[a].d < at[b].d
	end)
	local i, named = island_actors.pick_named(text, entries, present, { strict = true, extra = island_actors.item_vocab() })
	if i then
		local m = by_key[present[i]]
		return at[m.key].p, m.zh, m
	end
	if not named and text:find(F.zh, 1, true) then
		if near[F.node] then
			return near[F.node].p, F.zh, nil
		end
		named = F.zh
	end
	return nil, named
end

-- 【相容，待收尾移除】身上等級最高的鎬：只給舊的 mine_cell(st, m, cell) 呼叫法用（世界替他挑鎬）。回傳那一筆、等級
function island_actors.best_pick(st)
	local best, blevel = nil, 0
	for _, it in ipairs(st.held) do
		local def = core.registered_items[it.name]
		local level = def and def.groups and def.groups.pick or 0
		if level > blevel then
			blevel = level
		end
	end
	if blevel > 0 then
		best = island_actors.held_entry(st, function(name)
			local def = core.registered_items[name]
			return (def and def.groups and def.groups.pick or 0) == blevel
		end)
	end
	return best, blevel
end

local function short(item)
	return (island_actors.item_zh(item):gsub("（.*）", ""))
end

-- 【相容，待收尾移除】D70 之前的挖法：身上最好的鎬、看得到就走到旁邊再挖。只給舊的呼叫法
-- （actions.lua 舊的 do_dig 經 mine_named／mine_cell(st, m, cell) 進來，子任務 2）用；dig 改成編號之後整段刪
local function legacy_mine_cell(st, m, cell)
	local pos = st.obj:get_pos()
	local pick, level = island_actors.best_pick(st)
	if m.level > level then
		-- 只講事實：它在哪、手上有沒有挖得動它的東西
		local d = vector.distance(pos, cell)
		local where = d < island_actors.NEAR_M and "就在旁邊"
			or ("在" .. island_actors.dir_word(cell.x - pos.x, cell.z - pos.z) .. island_actors.dist_word(d))
		st.wake = m.zh .. where .. (level == 0 and "；身上沒有鎬，空手敲不下來" or "；身上的鎬敲不動它")
		st.act = { kind = "idle" }
		return
	end
	local mins = island_nodes.mine_mins(m, level)
	local work = { kind = "busy", effort = island_actors.EFFORT.dig, left = mins * 60, hand = m.level > 0 and pick and pick.name or nil, done = function(st2)
		if core.get_node(cell).name ~= m.node then
			st2.wake = "挖到一半，那一處已經被別人挖走了"
			return
		end
		if m.spent then
			core.set_node(cell, { name = m.spent })
		else
			core.remove_node(cell)
		end
		local fit = math.min(m.n, island_actors.fits(st2, m.item))
		island_actors.add_to_held(st2, m.item, m.n)
		st2.wake = ("挖了%s，得到%s %d"):format(m.zh, short(m.item), m.n)
			.. (fit < m.n and fit > 0 and ("；身上只拿得動 " .. fit .. "，其餘的放在腳邊") or "")
		-- 鎬照做了多久磨損（SPEC §4.6）；這一格挖完了才壞也算挖到
		if m.level > 0 then
			island_actors.wear_tool(st2, (island_actors.best_pick(st2)), mins)
		end
		island_actors.log_event(st2, "挖了一格" .. m.zh)
		island_core.event("mine", { who = st2.name, what = m.key, x = cell.x, y = cell.y, z = cell.z })
	end }
	-- 到了才開工：走不到旁邊（岩壁擋著、在洞頂上）就不白挖
	local function start(st2)
		local p2 = st2.obj:get_pos()
		if vector.distance(p2, cell) > MINE.reach_m then
			st2.wake = "走不到" .. m.zh .. "旁邊，沒有挖"
			return
		end
		st2.act = work
	end
	if vector.distance(pos, cell) > MINE.reach_m then
		local dir = vector.direction(cell, { x = pos.x, y = cell.y, z = pos.z })
		island_actors.walk_to(st, { x = cell.x + dir.x * MINE.stand_m, y = cell.y + 1, z = cell.z + dir.z * MINE.stand_m },
			{ kind = "busy", effort = island_actors.EFFORT.dig, left = 0, done = start })
	else
		st.act = work
	end
end

-- 這一件鎬的等級（物品資料的 pick 群組；不是鎬＝0）
local function pick_level(entry)
	local def = entry and core.registered_items[entry.name]
	return def and def.groups and def.groups.pick or 0
end

-- 挖 pos 那一格（dig 的落地函式；分派與認對象在 actions.lua）。tool_entry＝with 寫的那把鎬（身上那一筆；nil＝空手）。
-- 搆不到＝照實回報，不走過去（D70）；鎬敲不動、空手敲不下來＝照實講，不換身上別的鎬
function island_actors.mine_cell(st, pos, tool_entry)
	-- 【相容，待收尾移除】舊的呼叫法 mine_cell(st, m＝那一格的 _mine, cell)：照舊的做法（身上最好的鎬、走到旁邊）
	if type(pos) == "table" and pos.node and type(tool_entry) == "table" and tool_entry.x then
		return legacy_mine_cell(st, pos, tool_entry)
	end
	local cell = pos
	local undone = island_refs.ACTIONS.dig.undone
	local here = st.obj:get_pos()
	local function stop(why)
		st.wake = why
		st.act = { kind = "idle" }
	end
	local m = by_node[core.get_node(cell).name]
	if not m then
		return stop(island_refs.xyz(cell) .. " 那一格不是礦，也不是石頭地，" .. undone)
	end
	if not island_refs.query(st, {}, "dig"):reach_at(cell) then
		return stop(island_refs.say.at_far(cell, here, undone))
	end
	local level = pick_level(tool_entry)
	if m.level > level then
		-- 只講事實：那一格是什麼、手上的東西敲不敲得動
		return stop(m.zh .. " " .. island_refs.xyz(cell)
			.. (tool_entry and ("；" .. short(tool_entry.name) .. "敲不動它") or "；空手敲不下來") .. "，" .. undone)
	end
	local pick = m.level > 0 and tool_entry and island_refs.one_of(st, tool_entry) or nil
	local mins = island_nodes.mine_mins(m, level)
	st.act = { kind = "busy", effort = island_actors.EFFORT.dig, left = mins * 60, hand = pick and pick.name or nil, done = function(st2)
		if core.get_node(cell).name ~= m.node then
			st2.wake = "挖到一半，那一處已經被別人挖走了"
			return
		end
		if pick and not island_refs.has_entry(st2, pick) then
			st2.wake = short(pick.name) .. "不在手上了，" .. undone
			return
		end
		if m.spent then
			core.set_node(cell, { name = m.spent })
		else
			core.remove_node(cell)
		end
		-- 拿不動的落在腳邊（add_to_held 的回報講落在哪一格、它的編號）
		island_actors.add_to_held(st2, m.item, m.n)
		st2.wake = ("挖了%s，得到%s %d"):format(m.zh, short(m.item), m.n)
		-- 鎬照做了多久磨損（SPEC §4.6）；這一格挖完了才壞也算挖到。磨的是他寫的那一把
		if pick then
			island_actors.wear_tool(st2, pick, mins)
		end
		island_actors.log_event(st2, "挖了一格" .. m.zh)
		island_core.event("mine", { who = st2.name, what = m.key, x = cell.x, y = cell.y, z = cell.z })
	end }
end

-- 【相容，待收尾移除】dig 的對象照叫法指名了礦或石頭地：挖看得到的最近那一格（舊的 do_dig 在叫）。
-- 回傳 true＝這裡處理掉了（挖了，或照實回報了）
function island_actors.mine_named(st, text)
	local pos = st.obj:get_pos()
	local cell, zh, m = island_actors.ore_named(pos, text)
	if cell and m then
		legacy_mine_cell(st, m, cell)
		return true
	elseif cell then
		local d = vector.distance(pos, cell)
		st.wake = zh .. (d < island_actors.NEAR_M and "就在旁邊" or ("在" .. island_actors.dir_word(cell.x - pos.x, cell.z - pos.z)
			.. island_actors.dist_word(d))) .. "，挖不動"
		st.act = { kind = "idle" }
		return true
	elseif zh then
		st.wake = "附近沒看到" .. zh
		st.act = { kind = "idle" }
		return true
	end
	return false
end
