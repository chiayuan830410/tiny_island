-- 養牲口（SPEC §3.6「牽與拴」「擠奶」、§4.3 牽 lead）：用繩子牽、拴、放開；擠奶。
-- 餵不在這裡：把草料、糧放在牲口身邊的地上（put_down），牠自己會吃（island_animals/life.lua）。
-- 這裡只有人這一邊的過程；牲口那一邊的狀態（繩子、奶）在 island_animals。

local LEAD_SEE_M = 20     -- 最遠找到這麼遠的牲口（公尺）；還要看得到（island_sight，夜裡、被擋住的不算）才會自己走過去
local LEAD_REACH_M = 4    -- 走到之後，牲口還在這麼近以內才繫得上、解得下（公尺）
local HITCH_REACH_M = 3   -- 能拴的東西（樹、柱子、籬笆）要在這麼近以內（公尺；＝繩長）
local TIE_S = 120         -- 繫繩、解繩、拴一次花多久（模擬秒；2 分鐘）【假設】
local ROPE = "island_items:rope"
-- 能拴牲口的東西：立在地上、拉不動的（認群組與方塊，不比名字）
local HITCH = { "group:tree", "group:bamboo", "island_nodes:wooden_post", "island_nodes:bamboo_fence" }
-- 對象欄裡講「放開」「拴」的字（其餘＝牽）
local RELEASE_WORDS = { "放開", "鬆開", "解開", "解下", "放了", "放走", "鬆手", "放手" }
local TETHER_WORDS = { "拴", "栓", "綁在", "繫在", "綁住", "繫住" }

local function says(text, words)
	for _, w in ipairs(words) do
		if text:find(w, 1, true) then
			return true
		end
	end
	return false
end

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
end

-- 身邊 r 公尺內看得到的動物，由近到遠：{ le, sp（物種資料）, id, pos, d }；keep(le, sp)＝只留哪些。
-- 看不看得到跟快照同一套（SPEC §4.2）；手上牽著的那一隻不靠這裡找
local function animals_near(pos, r, keep)
	local out = {}
	local cond = island_actors.sight_cond()
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		local sp = le and le._sp and island_animals.SPECIES[le._sp]
		local op = sp and o:get_pos()
		if op and island_actors.animal_seen(pos, le, cond) and (not keep or keep(le, sp)) then
			out[#out + 1] = { le = le, sp = sp, id = le._sp, pos = op, d = vector.distance(pos, op) }
		end
	end
	table.sort(out, function(a, b) return a.d < b.d end)
	return out
end

-- 對象欄指名的那一種裡最近的；沒指名＝最近的。
-- 回傳 那一隻, named（指名了卻不在 list 裡的名字）, picked（對象裡確實寫了牠的名字）
local function pick_animal(target, list)
	local ids = {}
	for i, a in ipairs(list) do
		ids[i] = a.id
	end
	local i, named = island_actors.pick_named(target, island_actors.animal_entries(), ids,
		{ extra = island_actors.item_vocab() })
	if named then
		return nil, named
	end
	return list[i or 1], nil, i ~= nil
end

-- 走到牠旁邊、花一點時間，然後 fn(st, a)；到了牠已經走遠＝照實講
local function go_tie(st, pos, a, fn)
	local act = { kind = "busy", effort = island_actors.EFFORT.lead, left = TIE_S, hand = ROPE, done = function(st2)
		local ap, p2 = a.le.object:get_pos(), st2.obj:get_pos()
		if not ap or vector.distance(ap, p2) > LEAD_REACH_M then
			st2.wake = a.sp.zh .. "走開了，沒碰到牠"
			return
		end
		fn(st2, a)
	end }
	if a.d > 2 then
		local dir = vector.direction(a.pos, { x = pos.x, y = a.pos.y, z = pos.z })
		island_actors.walk_to(st, { x = a.pos.x + dir.x * 1.5, y = pos.y, z = a.pos.z + dir.z * 1.5 }, act)
	else
		st.act = act
	end
end

function island_actors.do_lead(st, target)
	target = target or ""
	local pos = st.obj:get_pos()
	-- 對象講的是牛車：套車、卸車（cart.lua；SPEC §3.5.4）
	if island_actors.lead_cart(st, pos, target) then
		return
	end
	local mine = island_animals.led_by(st.id)

	-- 拴：把手上牽著的那一隻拴在身邊立著的東西上
	if says(target, TETHER_WORDS) then
		if not mine then
			return idle(st, island_actors.report(st, "lead", target, "手上沒有牽著牲口"))
		end
		local at = core.find_node_near(pos, HITCH_REACH_M, HITCH)
		if not at then
			return idle(st, "身邊沒有立著、拴得住的東西")
		end
		local post = core.registered_nodes[core.get_node(at).name].description
		local zh = island_animals.SPECIES[mine._sp].zh
		st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = TIE_S, hand = ROPE, done = function(st2)
			if island_animals.led_by(st2.id) ~= mine then
				st2.wake = zh .. "已經不在手上了，沒拴成"
				return
			end
			island_animals.tether(mine, mine.object:get_pos())
			st2.wake = "把" .. zh .. "拴在旁邊的" .. post .. "上了"
			island_actors.remember(st2, "我把" .. zh .. "拴起來了")
			island_actors.log_event(st2, "拴住" .. zh)
		end }
		return
	end

	-- 放開：手上牽著的那一隻；手上沒有，就是身邊身上有繩子的（拴著的、繫著沒人拿的）。繩子解下來回到手上
	if says(target, RELEASE_WORDS) then
		local a
		if mine then
			local mp = mine.object:get_pos()
			a = { le = mine, sp = island_animals.SPECIES[mine._sp], id = mine._sp, pos = mp, d = vector.distance(pos, mp) }
		else
			local named
			a, named = pick_animal(target, animals_near(pos, LEAD_SEE_M, function(le)
				local rs = island_animals.rope_state(le)
				return rs == "tether" or rs == "loose"
			end))
			if not a then
				return idle(st, island_actors.report(st, "lead", target,
					named and ("附近沒看到繫著繩子的" .. named) or "手上沒有牽著牲口，附近也沒有繫著繩子的牲口"))
			end
		end
		go_tie(st, pos, a, function(st2)
			if not island_animals.rope_state(a.le) then
				st2.wake = a.sp.zh .. "身上已經沒有繩子了"
				return
			end
			island_animals.release(a.le, true)
			island_actors.add_to_held(st2, ROPE, 1)
			st2.wake = "把" .. a.sp.zh .. "身上的繩子解下來，放開了"
			island_actors.log_event(st2, "放開" .. a.sp.zh)
		end)
		return
	end

	-- 牽：養著的牲口才牽得了；要一條繩子（牠身上已經有繩子就拿那一條）
	if mine then
		return idle(st, "手上已經牽著" .. island_animals.SPECIES[mine._sp].zh .. "了")
	end
	local a, named, picked = pick_animal(target, animals_near(pos, LEAD_SEE_M, function(_, sp) return sp.tame end))
	-- 對象欄寫了、卻認不出是哪一種動物（在場的別的東西、認不出的字）：照實講，不拿最近的那一隻頂替
	-- （SPEC §4.3 對象怎麼認）。要先用自己的認法找過才問：指名而且找到的那一隻，
	-- unresolved 分不出「用得上」和「一樣也認不出」，先問會把在場的牲口講成沒看到
	if not picked and not named and island_actors.refused(st, "lead", target) then
		return
	end
	if not a then
		return idle(st, island_actors.report(st, "lead", target,
			named and ("附近沒看到" .. named) or "附近沒看到養著的牲口"))
	end
	local rs = island_animals.rope_state(a.le)
	if rs == "led" then
		return idle(st, a.sp.zh .. "已經有人牽著了")
	end
	if not rs and not island_actors.holds(st, ROPE) then
		return idle(st, island_actors.report(st, "lead", "繩子", "身上沒有繩子"))
	end
	go_tie(st, pos, a, function(st2)
		local now = island_animals.rope_state(a.le)
		if now == "led" then
			st2.wake = a.sp.zh .. "已經有人牽著了"
			return
		end
		if not now and not island_actors.take_from_held(st2, ROPE, 1) then
			st2.wake = "繩子不在手上了，沒牽成"
			return
		end
		island_animals.lead(a.le, st2.id)
		st2.wake = (now and "拿起" .. a.sp.zh .. "身上的繩子" or "用繩子繫住了" .. a.sp.zh) .. "，牽在手上"
		island_actors.log_event(st2, "牽起" .. a.sp.zh)
	end)
end

-- 快照「身體」欄：手上牽著什麼（沒有＝nil）
function island_actors.leading_text(st)
	local le = island_animals and island_animals.led_by and island_animals.led_by(st.id)
	return le and ("手上用繩子牽著一隻" .. island_animals.SPECIES[le._sp].zh .. (island_actors.cart_zh(st) or "")) or nil
end

-- ------------------------------------------------------------------
-- 擠奶：走採集（gather）這個動作。身邊擠得出奶的母畜各是一個「採得到的東西」。
-- 奶要有東西裝：island_items.MILK 寫每一種牲口的奶裝在哪一種容器裡、裝滿是哪一樣物品。
-- 一次擠不滿一個容器的零頭記在人身上，下次接著算（跟收成的零頭同一個做法）。
-- ------------------------------------------------------------------
local MILK_MIN_L = 0.05 -- 乳房裡不到這麼多就當作擠不出來（公升）

function island_actors.milk_cands(pos, r)
	local cands = {}
	for _, a in ipairs(animals_near(pos, r, function(le)
		return island_items.MILK[le._sp] and island_animals.milk_ready(le) >= MILK_MIN_L
	end)) do
		local m = island_items.MILK[a.id]
		cands[#cands + 1] = { names = { m.zh, a.sp.zh .. "奶", "擠奶" }, loose = { "奶" }, at = a.pos, run = function(st2)
			local ap, p2 = a.le.object:get_pos(), st2.obj:get_pos()
			if not ap or vector.distance(ap, p2) > LEAD_REACH_M then
				st2.wake = a.sp.zh .. "走開了，沒擠到奶"
				return
			end
			local empty = island_actors.held_count(st2, m.vessel)
			if empty < 1 then
				st2.wake = "身上沒有空的" .. island_actors.short_zh(m.vessel) .. "可以裝奶，沒有擠"
				return
			end
			st2.milk_frac = st2.milk_frac or {}
			local l = (st2.milk_frac[m.item] or 0) + island_animals.take_milk(a.le)
			local n = math.min(empty, math.floor(l / m.vessel_l + 1e-9))
			st2.milk_frac[m.item] = l - n * m.vessel_l
			if n > 0 then
				island_actors.take_from_held(st2, m.vessel, n)
				island_actors.add_to_held(st2, m.item, n)
				st2.wake = ("擠了%s的奶，裝滿了 %d 個%s"):format(a.sp.zh, n, island_actors.short_zh(m.vessel))
			else
				st2.wake = "擠了" .. a.sp.zh .. "的奶，還裝不滿一個" .. island_actors.short_zh(m.vessel)
			end
			island_actors.log_event(st2, "擠" .. a.sp.zh .. "奶")
		end }
	end
	return cands
end
