-- 解體動物的屍體、把屍體扛走（SPEC §4.3 解體、§3.6 屍體）。
-- 屍體本身的資料與算數在 island_animals/carcass.lua；這裡只管「人對它做什麼」：
-- 一輪一輪解體（工記在屍體上，幾個人的加在一起，跟挖井同一個做法）、整具扛起來、放下。
-- 回報只講事實（SPEC §0）：取到了什麼、屍體現在怎樣、為什麼沒做成。

local NEAR_M = island_actors.NEAR_M -- 伸手搆得到（公尺；SPEC §4.2「就在旁邊」）
local STANDOFF_M = 1.3 -- 走過去時停在離屍體那一格多遠（公尺；跟走到水邊、火邊一樣）
local AT_ONCE = 0 -- 走到之後接著做，不另外花時間（模擬秒）
local CUT_GROUP = "cut" -- 割得開皮肉的利器（物品的資料屬性，island_items）
island_actors.CUT_GROUP = CUT_GROUP

-- pos 周圍看得到的屍體，由近到遠：露在水面上、認得出是哪一種動物的屍體（island_actors.carcass_seen，
-- 跟快照同一個判斷，SPEC §4.2）。r＝最遠找到哪裡（公尺；沒給＝快照的掃描範圍）
function island_actors.carcasses_near(pos, r, cond)
	r = r or island_actors.CARCASS_SCAN_M
	local list = {}
	for _, c in ipairs(island_carcass and island_carcass.near(pos, r) or {}) do
		c.d = vector.distance(pos, c.pos)
		if c.d <= r and not island_carcass.under_water(c.pos) and island_actors.carcass_seen(pos, c, cond) then
			list[#list + 1] = c
		end
	end
	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	return list
end

-- 對象欄指的是附近哪一具屍體：指名了哪一種動物就找那一種的（SPEC §4.3「對象怎麼認」），沒指名＝最近的。
-- 回傳 hit, named, picked：hit＝那一具；named＝指名了卻沒有那一種的屍體；picked＝對象裡確實寫了牠的名字
function island_actors.carcass_named(pos, text, r)
	local list = island_actors.carcasses_near(pos, r)
	local ids = {}
	for i, c in ipairs(list) do
		ids[i] = c.rec.sp
	end
	local i, named = island_actors.pick_named(text or "", island_actors.animal_entries(), ids,
		{ extra = island_actors.item_vocab() })
	if named then
		return nil, named
	end
	return list[i or 1], nil, i ~= nil
end

-- 對象欄講的是不是屍體（「屍體」「骨骸」）
function island_actors.says_carcass(text)
	return (text or ""):find("屍體", 1, true) ~= nil or (text or ""):find("骨骸", 1, true) ~= nil
end

local function name_of(rec)
	return (island_carcass.describe(rec, island_carcass.stage_of(rec)))
end

-- 身上扛著的那一具：叫法（給「身上」欄）；沒有＝nil
function island_actors.carried_carcass_zh(st)
	if not st.carcass then
		return nil
	end
	local name, note = island_carcass.describe(st.carcass, island_carcass.stage_of(st.carcass))
	return "扛著" .. name .. (note and ("（" .. note .. "）") or "")
end

-- 扛著的屍體多重（公斤；算進負重，SPEC §3.5.1）
function island_actors.carcass_kg(st)
	return st.carcass and island_carcass and island_carcass.kg_now(st.carcass) or 0
end

-- 把扛著的那一具放在腳邊。回傳做完的回報
function island_actors.drop_carcass(st)
	local rec = st.carcass
	if not rec then
		return "身上沒有扛著屍體"
	end
	local at = island_carcass.place(st.obj:get_pos(), rec)
	if not at then
		return "腳邊沒有地方放" .. name_of(rec)
	end
	st.carcass = nil
	island_actors.log_event(st, "放下" .. name_of(rec))
	return "把" .. name_of(rec) .. "放下了"
end

-- 把一具屍體整具扛起來（SPEC §3.6：扛不扛得動照負重規則，一次一具）
function island_actors.do_lift_carcass(st, hit, arrived)
	local pos = st.obj:get_pos()
	local name = name_of(hit.rec)
	st.act = { kind = "idle" }
	if st.carcass then
		st.wake = "身上已經扛著" .. name_of(st.carcass) .. "，沒辦法再扛一具"
		return
	end
	if island_carcass.kg_now(hit.rec) > island_actors.free_kg(st) + 1e-6 then
		st.wake = name .. "太重，扛不動"
		return
	end
	if vector.distance(pos, hit.pos) > NEAR_M then
		if arrived then
			st.wake = "走不到" .. name .. "旁邊"
			return
		end
		island_actors.walk_to(st, island_actors.side_of(pos, hit.pos, STANDOFF_M),
			{ kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done = function(st2)
				island_actors.do_lift_carcass(st2, hit, true)
			end })
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.pick_up, left = island_actors.PICKUP_S, done = function(st2)
		local rec = island_carcass.read(hit.pos)
		-- 彎腰的這一下裡被別人扛走了、或被割得變重變輕了：照當下的算
		if not rec then
			st2.wake = "那具屍體不在了"
		elseif island_carcass.kg_now(rec) > island_actors.free_kg(st2) + 1e-6 then
			st2.wake = name_of(rec) .. "太重，扛不動"
		else
			st2.carcass = island_carcass.take(hit.pos)
			island_actors.log_event(st2, "扛起" .. name_of(rec))
			st2.wake = "把" .. name_of(rec) .. "扛起來了"
		end
	end }
end

-- 解體（butcher）：對象＝哪一種動物的屍體；不寫＝最近的那一具
function island_actors.do_butcher(st, target, arrived)
	local pos = st.obj:get_pos()
	local function stop(why)
		st.wake = why
		st.act = { kind = "idle" }
	end
	if not island_carcass then
		return stop("附近沒看到動物的屍體")
	end
	-- 扛在身上的動不了刀：先放在腳邊
	if st.carcass then
		local said = island_actors.drop_carcass(st)
		if st.carcass then
			return stop(said)
		end
	end
	local hit, named, picked = island_actors.carcass_named(pos, target)
	-- 對象欄寫了、卻不是哪一種動物的屍體（在場的別的東西、認不出的字）：照實講，不拿最近的那一具頂替（SPEC §4.3 對象怎麼認）
	if hit and not picked and island_actors.refused(st, "butcher", target) then
		return
	end
	if not hit then
		-- 指名的東西在場、但不是屍體（活的動物、樹、身上的東西）＝照實講（identify.lua）
		return stop(island_actors.report(st, "butcher", target,
			named and ("附近沒看到" .. named .. "的屍體") or "附近沒看到動物的屍體"))
	end
	local rec, stage = hit.rec, hit.stage
	local name = island_carcass.describe(rec, stage)
	if not (stage.meat or stage.hide) then
		return stop(name .. stage.refuse)
	end
	if not island_carcass.anything_left(rec, stage) then
		return stop(name .. ((rec.meat_total == 0 and not rec.skinned) and "上割不出成塊的肉" or "上的肉和皮都已經取完了"))
	end
	if not island_actors.entry_by_group(st, CUT_GROUP) and not island_carcass.by_hand(rec) then
		return stop("手上沒有割得開皮肉的利器，" .. name .. "解不開")
	end
	if vector.distance(pos, hit.pos) > NEAR_M then
		if arrived then
			return stop("走不到" .. name .. "旁邊")
		end
		island_actors.walk_to(st, island_actors.side_of(pos, hit.pos, STANDOFF_M),
			{ kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done = function(st2)
				island_actors.do_butcher(st2, target, true)
			end })
		return
	end

	local cfg = island_carcass.CFG
	local cell = hit.pos
	local todo = {}
	for i = 1, math.floor(cfg.round_min / cfg.tick_min) do
		todo[i] = { x = cell.x, z = cell.z }
	end
	local per = cfg.tick_min * 60
	local edge = island_actors.entry_by_group(st, CUT_GROUP)
	st.act = {
		kind = "work", effort = island_actors.EFFORT.butcher, zh = "在解體" .. name, todo = todo, i = 1, per = per, left = per,
		hand = edge and edge.name or nil, got = {}, order = {},
		each = function(st2, _, a)
			local function halt(flag)
				a[flag], a.i = true, #a.todo
			end
			local rec2 = island_carcass.read(cell)
			-- 別人扛走了、那一格被改掉了；或做到一半換了一具
			if not rec2 or rec2.t ~= rec.t or rec2.sp ~= rec.sp then
				return halt("gone")
			end
			local stage2 = island_carcass.stage_of(rec2)
			if not island_carcass.anything_left(rec2, stage2) then
				return halt((stage2.meat or stage2.hide) and "finished" or "rotten")
			end
			-- 利器用壞了、給人了：大的解不下去；小的改用手
			local tool = island_actors.entry_by_group(st2, CUT_GROUP)
			if not tool and not island_carcass.by_hand(rec2) then
				return halt("no_tool")
			end
			local out = island_carcass.work(rec2, cfg.tick_min, stage2)
			island_carcass.write(cell, rec2)
			local gains = { { out.hide, out.hide and 1 or 0 }, { out.meat_item, out.meat } }
			for _, g in ipairs(out.parts or {}) do
				gains[#gains + 1] = g
			end
			a.meat = (a.meat or 0) + out.meat
			for _, g in ipairs(gains) do
				if g[1] and g[2] > 0 then
					island_actors.add_to_held(st2, g[1], g[2])
					if not a.got[g[1]] then
						a.order[#a.order + 1] = g[1]
					end
					a.got[g[1]] = (a.got[g[1]] or 0) + g[2]
				end
			end
			if not island_carcass.anything_left(rec2, stage2) then
				halt("finished")
			end
			if tool and island_actors.wear_tool(st2, tool, cfg.tick_min) then
				a.i = #a.todo -- 用壞了就停在這裡，取下來的留著（壞了那句由磨損自己講）
			end
		end,
		finish = function(st2, a)
			local parts, meat, hide = {}, 0, false
			for _, iname in ipairs(a.order) do
				parts[#parts + 1] = island_actors.short_zh(iname) .. "×" .. a.got[iname]
				if core.registered_items[iname] and (core.registered_items[iname].groups or {}).hide then
					hide = true
				end
			end
			meat = a.meat or 0 -- 骨、筋、脂肪這些副產物不算肉
			local gain = #parts > 0 and ("，得到" .. table.concat(parts, "、")) or "，還沒取下東西"
			island_actors.log_event(st2, "解體" .. name .. gain)
			island_core.event("butcher", { who = st2.name, sp = rec.sp, meat = meat, hide = hide, finished = a.finished or false })
			if a.finished then
				return "把" .. name .. "解體完了" .. gain
			end
			return "解體了一陣" .. name .. gain .. "；"
				.. (a.gone and "那具屍體不在原地了"
					or a.rotten and (name .. "已經腐爛，割不出能用的肉和皮了")
					or a.no_tool and "手上沒有利器了，解不下去"
					or "還沒解體完")
		end,
	}
end
