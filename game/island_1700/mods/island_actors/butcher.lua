-- 解體動物的屍體、把屍體扛走（SPEC §4.3 解體、§3.6 屍體）。
-- 屍體本身的資料與算數在 island_animals/carcass.lua；這裡只管「人對它做什麼」：
-- 一輪一輪解體（工記在屍體上，幾個人的加在一起，跟挖井同一個做法）、整具扛起來、放下。
-- 回報只講事實（SPEC §0）：取到了什麼、屍體現在怎樣、為什麼沒做成。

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

-- 【相容，待收尾移除】照名字認屍體：只剩 perceive.lua 的 pick_up 舊分支（子任務 1）在叫，那個動作改成編號之後刪掉。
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

-- 【相容，待收尾移除】對象欄講的是不是屍體（perceive.lua 的 pick_up／put_down 舊分支還在叫）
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

-- 快照登記的那一具屍體（thing）現在的資料：還在原地、還是同一具＝rec；不在了＝nil
local function rec_of(t)
	local rec = t.pos and island_carcass.read(t.pos)
	if rec and t.id and rec.id ~= t.id then
		return nil
	end
	return rec
end

-- 把一具屍體整具扛起來（SPEC §3.6：扛不扛得動照負重規則，一次一具）。pick_up 的落地函式（分派在 perceive.lua）。
-- t＝那一具的 thing（kind＝"carcass"）；搆不到＝照實回報，不走過去（D70）
function island_actors.do_lift_carcass(st, t)
	-- 【相容，待收尾移除】舊分派傳的是 carcass_named 找到的 { rec＝, pos＝ }：換成 thing（號照快照的發法查）
	if t.rec and not t.kind then
		local no = t.rec.id and island_refs.peek(island_refs.key.carcass(t.rec.id))
			or island_refs.peek("cc:" .. island_refs.xyz(t.pos)) or 0
		t = { no = no, kind = "carcass", id = t.rec.id, pos = t.pos, zh = name_of(t.rec) }
	end
	local q = island_refs.query(st, {}, "pick_up")
	local rec = rec_of(t)
	if not rec then
		q.err = island_refs.say.gone(t, island_refs.ACTIONS.pick_up.undone)
		return q:fail()
	end
	local name = name_of(rec)
	st.act = { kind = "idle" }
	if st.carcass then
		st.wake = "身上已經扛著" .. name_of(st.carcass) .. "，沒辦法再扛一具"
		return
	end
	if island_carcass.kg_now(rec) > island_actors.free_kg(st) + 1e-6 then
		st.wake = name .. "太重，扛不動"
		return
	end
	if not q:reach(t) then
		return q:fail()
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.pick_up, left = island_actors.PICKUP_S, done = function(st2)
		local rec2 = rec_of(t)
		-- 彎腰的這一下裡被別人扛走了、或被割得變重變輕了：照當下的算
		if not rec2 then
			st2.wake = island_refs.say.gone(t, island_refs.ACTIONS.pick_up.undone)
		elseif island_carcass.kg_now(rec2) > island_actors.free_kg(st2) + 1e-6 then
			st2.wake = name_of(rec2) .. "太重，扛不動"
		else
			st2.carcass = island_carcass.take(t.pos)
			island_actors.log_event(st2, "扛起" .. name_of(rec2))
			st2.wake = "把" .. name_of(rec2) .. "扛起來了"
		end
	end }
end

-- 解體 butcher（SPEC §4.3 解體，D70）：target＝那具屍體的編號（要伸手搆得到）；with＝身上利器那一行的編號
-- （3 公斤以下的小動物不寫＝徒手）。扛在身上的那一具：照實講動不了刀，世界不替他放下
local function is_edge(t)
	local def = t.name and core.registered_items[t.name]
	return def ~= nil and (def.groups and def.groups[CUT_GROUP] or 0) > 0
end

island_actors.ACT.butcher = function(st, intent)
	local q = island_refs.query(st, intent, "butcher")
	local undone = island_refs.ACTIONS.butcher.undone
	-- 扛在身上的那一具沒有座標（在身上），island_refs 會當它不在了：先認出來，照實講
	local nos = island_refs.parse_nos(intent.target or "")
	local carried = #nos == 1 and q.reg[nos[1]]
	if carried and carried.kind == "carcass" and carried.carried then
		if carried.carried == st.id and st.carcass then
			q.err = island_refs.name(carried) .. "扛在身上，動不了刀，" .. undone
		else
			q.err = island_refs.say.gone(carried, undone)
		end
		return q:fail()
	end
	local t = q:target()
	if not t then
		return q:fail()
	end
	if t.kind ~= "carcass" then
		return q:wrong(t)
	end
	local rec = rec_of(t)
	if not rec then
		q.err = island_refs.say.gone(t, undone)
		return q:fail()
	end
	local stage = island_carcass.stage_of(rec)
	local name = island_carcass.describe(rec, stage)
	local function stop(why)
		st.wake = why
		st.act = { kind = "idle" }
	end
	local got = q:with({ { id = "edge", zh = "利器", is = is_edge, optional = island_carcass.by_hand(rec) } })
	if not got then
		return q:fail() -- 沒寫利器＝R9：列出身上的利器（一件都沒有就只有前半句）
	end
	if got.edge and not q:on_me(got.edge) then
		return q:fail()
	end
	if not (stage.meat or stage.hide) then
		return stop(name .. stage.refuse)
	end
	if not island_carcass.anything_left(rec, stage) then
		return stop(name .. ((rec.meat_total == 0 and not rec.skinned) and "上割不出成塊的肉" or "上的肉和皮都已經取完了"))
	end
	if not q:reach(t) then
		return q:fail()
	end

	local cfg = island_carcass.CFG
	local cell = t.pos
	local todo = {}
	for i = 1, math.floor(cfg.round_min / cfg.tick_min) do
		todo[i] = { x = cell.x, z = cell.z }
	end
	local per = cfg.tick_min * 60
	local edge = got.edge and island_refs.one_of(st, island_refs.entry(st, got.edge))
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
			-- 他寫的那一件利器用壞了、給人了：停在這裡，不換身上另一件、不改徒手
			if edge and not island_refs.has_entry(st2, edge) then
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
					-- 拿不動的落在腳邊（add_to_held 的回報講落在哪一格、它的編號）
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
			if edge and island_actors.wear_tool(st2, edge, cfg.tick_min) then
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
