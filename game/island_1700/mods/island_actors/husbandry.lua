-- 養牲口（SPEC §3.6「牽與拴」、§4.3 牽 lead／拴 tether／放開 release）：用繩子牽、拴、放開。
-- 擠奶是採集（gather.lua 的「擠奶」做法）；套車、卸車在 cart.lua。
-- 餵不在這裡：把草料、糧放在牲口身邊的地上（put_down），牠自己會吃（island_animals/life.lua）。
-- 這裡只有人這一邊的過程；牲口那一邊的狀態（繩子、奶）在 island_animals。
-- D70：對象一律寫編號；不挑最近的、不走過去、不靠對象裡的字分牽／拴／放開（拆成三個動作）。

local LEAVE_M = 4         -- 繫到一半牲口離開這麼遠＝走開了（公尺；牲口站著也會挪步，比伸手搆得到寬一點）
local TIE_S = 120         -- 繫繩、解繩、拴一次花多久（模擬秒；2 分鐘）【假設】
local ROPE = "island_items:rope"
-- 能拴牲口的東西：立在地上、拉不動的（認群組與方塊，不比名字）
local HITCH = { "group:tree", "group:bamboo", "island_nodes:wooden_post", "island_nodes:bamboo_fence" }

local function sp_zh(le)
	return island_animals.SPECIES[le._sp].zh
end

-- 回報裡那一隻的叫法帶編號（「[470] 水牛」）：快照發的號（有一生的照牠的編號；其餘記在實體上）
local function tag_of(le)
	local no = le._id and island_refs.peek(island_refs.key.animal(le._id)) or le._ref_no
	return (no and (island_refs.tag(no) .. " ") or "") .. sp_zh(le)
end
island_actors.animal_tag = tag_of

-- 那一格立著的是拴得住牲口的東西嗎
local function is_hitch(p)
	local name = core.get_node(p).name
	for _, h in ipairs(HITCH) do
		if h == name or (h:sub(1, 6) == "group:" and core.get_item_group(name, h:sub(7)) > 0) then
			return true
		end
	end
	return false
end

-- 做到最後那一刻牲口還在手邊嗎（走開了＝照實講）
local function still_near(st, le)
	local ap, p = le.object:get_pos(), st.obj:get_pos()
	return ap ~= nil and vector.distance(ap, p) <= LEAVE_M
end

-- 牽 lead：target＝那隻養著的牲口；with＝身上那條繩子（牠身上已經繫著繩子就不用寫）
island_actors.ACT.lead = function(st, intent)
	local q = island_refs.query(st, intent, "lead")
	local undone = island_refs.ACTIONS.lead.undone
	local t = q:target()
	if not t then
		return q:fail()
	end
	local le = t.kind == "animal" and island_refs.animal(t)
	local sp = le and island_animals.SPECIES[le._sp]
	if not sp or not sp.tame then
		return q:wrong(t)
	end
	local mine = island_animals.led_by(st.id)
	if mine then
		q.err = "手上已經牽著" .. tag_of(mine) .. "了，" .. undone
		return q:fail()
	end
	local rs = island_animals.rope_state(le)
	if rs == "led" then
		q.err = island_refs.name(t) .. "已經有人牽著了，" .. undone
		return q:fail()
	end
	-- 繩子：牠身上已經繫著就拿那一條（with 不用寫）；沒有＝with 要寫身上那一條
	local got = q:with({ { id = "rope", zh = "繩子", is = function(w) return w.name == ROPE end, optional = rs ~= nil } })
	if not got then
		return q:fail()
	end
	if got.rope and not q:on_me(got.rope) then
		return q:fail()
	end
	if not q:reach(t) then
		return q:fail()
	end
	local rope = not rs and got.rope
	st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = TIE_S, hand = ROPE, done = function(st2)
		if not still_near(st2, le) then
			st2.wake = island_refs.name(t) .. "走開了，沒碰到牠"
			return
		end
		local now = island_animals.rope_state(le)
		if now == "led" then
			st2.wake = island_refs.name(t) .. "已經有人牽著了，" .. undone
			return
		end
		if not now then
			local entry = rope and island_refs.entry(st2, rope)
			if not entry then
				st2.wake = island_refs.name(rope or t) .. "不在身上了，" .. undone
				return
			end
			island_actors.take_entry(st2, entry)
		end
		island_animals.lead(le, st2.id)
		st2.wake = (now and "拿起" .. sp.zh .. "身上的繩子" or "用繩子繫住了" .. sp.zh) .. "，牽在手上"
		island_actors.log_event(st2, "牽起" .. sp.zh)
	end }
end

-- 拴 tether：target＝手上牽著的那一隻；to＝拴在哪（樹、竹、木柱、竹籬，要伸手搆得到）
island_actors.ACT.tether = function(st, intent)
	local q = island_refs.query(st, intent, "tether")
	local undone = island_refs.ACTIONS.tether.undone
	local t = q:target()
	if not t then
		return q:fail()
	end
	local mine = island_animals.led_by(st.id)
	if not mine or t.kind ~= "animal" or island_refs.animal(t) ~= mine then
		return q:wrong(t)
	end
	local post = q:to()
	if not post then
		return q:fail()
	end
	if not ((post.kind == "tree" or post.kind == "part") and is_hitch(post.pos)) then
		return q:wrong(post, "立著、拴得住牲口的東西")
	end
	if not q:reach(post) then
		return q:fail()
	end
	local zh = sp_zh(mine)
	st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = TIE_S, hand = ROPE, done = function(st2)
		if island_animals.led_by(st2.id) ~= mine then
			st2.wake = island_refs.name(t) .. "已經不在手上了，" .. undone
			return
		end
		island_animals.tether(mine, mine.object:get_pos())
		st2.wake = "把" .. zh .. "拴在" .. island_refs.name(post) .. "上了"
		island_actors.remember(st2, "我把" .. zh .. "拴起來了")
		island_actors.log_event(st2, "拴住" .. zh)
	end }
end

-- 放開 release：target＝繫著繩子的那一隻（手上牽著的、拴著的）；繩子解下來回到身上
island_actors.ACT.release = function(st, intent)
	local q = island_refs.query(st, intent, "release")
	local undone = island_refs.ACTIONS.release.undone
	local t = q:target()
	if not t then
		return q:fail()
	end
	local le = t.kind == "animal" and island_refs.animal(t)
	if not le then
		return q:wrong(t)
	end
	local none = island_refs.name(t) .. "身上沒有繩子，" .. undone
	if not island_animals.rope_state(le) then
		q.err = none
		return q:fail()
	end
	if not q:reach(t) then
		return q:fail()
	end
	local zh = sp_zh(le)
	st.act = { kind = "busy", effort = island_actors.EFFORT.lead, left = TIE_S, hand = ROPE, done = function(st2)
		if not still_near(st2, le) then
			st2.wake = island_refs.name(t) .. "走開了，沒碰到牠"
			return
		end
		if not island_animals.rope_state(le) then
			st2.wake = none
			return
		end
		island_animals.release(le, true)
		-- 拿不動的落在腳邊（add_to_held 的回報講落在哪一格、它的編號）
		island_actors.add_to_held(st2, ROPE, 1)
		st2.wake = "把" .. zh .. "身上的繩子解下來，放開了"
		island_actors.log_event(st2, "放開" .. zh)
	end }
end

-- 快照「身體」欄：手上牽著什麼（沒有＝nil）
function island_actors.leading_text(st)
	local le = island_animals and island_animals.led_by and island_animals.led_by(st.id)
	return le and ("手上用繩子牽著一隻" .. sp_zh(le) .. (island_actors.cart_zh(st) or "")) or nil
end
