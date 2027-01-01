-- 止血（stop_bleeding，SPEC §4.3 止血、§4.1 受傷與失血「止血」）：按住在流血的傷口一陣子，
-- 自己的或別人的；手上有布就用布包起來（耗一塊布）。止不止得住由 island_body/injury.lua 算。
-- 這裡只有動作的執行與回報；要不要替誰止血，世界一概不替他們做（第一原則）。

local REACH_M = 2.5          -- 替別人按傷口要走到這麼近（公尺；跟遞東西一樣）
local LEAVE_M = 4            -- 按到一半兩個人離開這麼遠＝手鬆開了（公尺）
local RAND_SALT = 4900       -- 止不止得住的固定種子亂數用的鹽
-- 對象欄寫這些字（或不寫）＝自己
local SELF_WORDS = { "自己", "我", "傷口" }
-- with 欄寫這些字＝徒手按
local BARE_WORDS = { "徒手", "空手", "手" }
island_actors.AID = { reach_m = REACH_M, leave_m = LEAVE_M }

local function is_word(text, words)
	for _, w in ipairs(words) do
		if text == w then
			return true
		end
	end
	return false
end

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
end

local function who(st)
	return st.name .. "#" .. st.id
end

-- 按著的手還在不在（身體結算前核對，actions.lua）：按的人換了事做、倒下、死了、走開了＝鬆開
function island_actors.press_check(st)
	local pr = st.body and st.body.press
	if not pr then
		return
	end
	local h = island_actors.get(pr.by)
	local ok = h and not h.dead and h.act.press_id == st.id
	if ok and h ~= st then
		local hp, vp = island_actors.pos_of(h), island_actors.pos_of(st)
		ok = hp and vp and vector.distance(hp, vp) <= LEAVE_M
	end
	if not ok then
		st.body.press = nil
	end
end

local RESULT_ZH = {
	stopped = "血止住了",
	less = "血流得少了，還沒全止住",
	still = "血還是一直湧出來，止不住",
}

-- 按完了：結算止不止得住，回報看得到的結果
local function finish(st, victim, how, cloth, label)
	local b = victim.body
	local own = victim == st
	if victim.dead or not b then
		idle(st, label .. "死了，手鬆開了")
		return
	end
	if not b.press or b.press.by ~= st.id then
		idle(st, own and "手鬆開了，沒按住" or (label .. "走開了，沒按住"))
		return
	end
	b.press = nil
	if cloth and not island_actors.take_from_held(st, cloth, 1) then
		cloth, how = nil, "hand" -- 按到一半布不在身上了：當作徒手按的
	end
	st.aids = (st.aids or 0) + 1
	local result = island_body.press_done(b, how, island_clock.rand(st.id * 7919 + st.aids, RAND_SALT))
	local whose = own and "自己" or label
	local said = (cloth and ("用" .. island_actors.short_zh(cloth) .. "把" .. whose .. "的傷口包起來了，")
		or ("按著" .. whose .. "的傷口按了一陣子，")) .. RESULT_ZH[result]
	idle(st, said)
	island_actors.log_event(st, said)
	island_actors.fight_log("aid", { by = who(st), by_id = st.id, target = who(victim), with = cloth and "布" or "徒手",
		result = result, blood = island_body.blood_frac(b) })
	if not own and victim.act.kind ~= "down" and victim.act.kind ~= "sleep" then
		local text = (victim.known[st.id] or "一個陌生人") .. (cloth and "用布把我的傷口包起來了，" or "按著我的傷口按了一陣子，")
			.. RESULT_ZH[result]
		island_actors.remember(victim, text)
		victim.wake = victim.wake or text
	end
end

-- stop_bleeding 落地。target＝替誰（不寫＝自己）；with＝用身上的布包（不寫＝徒手按）
function island_actors.do_stop_bleeding(st, intent, pos)
	local target, with_txt = intent.target or "", intent.with or ""
	local cloth
	if with_txt ~= "" and not is_word(with_txt, BARE_WORDS) then
		local best, named = island_actors.pick_held(st, with_txt)
		if not best then
			idle(st, island_actors.report(st, "stop_bleeding_with", with_txt,
				(named and ("身上沒有" .. named) or island_actors.ACTS_ON.stop_bleeding_with.unknown) .. "，沒包"))
			return
		end
		if not island_items.DRESSING[best] then
			idle(st, island_actors.short_zh(best) .. "不是能拿來包傷口的東西，沒包")
			return
		end
		cloth = best
	end
	local victim, label = st, "自己"
	if target ~= "" and not is_word(target, SELF_WORDS) then
		local person = island_actors.find_person(st, target)
		if person then
			label = st.known[person.id]
			if st.dead_seen and st.dead_seen[person.id] then
				idle(st, label .. "已經死了，沒做什麼")
				return
			end
			local how = island_actors.approach(st, pos, person, intent, REACH_M)
			if how == "lost" then
				idle(st, "走到最後看到" .. label .. "的地方，沒看到他，沒做什麼")
			elseif how == "unknown" then
				idle(st, "不知道" .. label .. "現在在哪裡，沒做什麼")
			end
			if how ~= "here" then
				return
			end
			victim = person
		elseif target:find("陌生人", 1, true) then
			local near = island_actors.nearest_stranger(st, pos)
			if not near then
				idle(st, "附近沒看到陌生人，沒做什麼")
				return
			end
			local np = island_actors.pos_of(near)
			if vector.distance(pos, np) > REACH_M then
				-- 不認識的人沒有「最後看到的地方」可走：走到他現在的位置旁邊，到了再落地一次
				local again = table.copy(intent)
				again.remember = nil
				island_actors.walk_to(st, np, { now = true, done = function(st2)
					island_actors.apply_intent(st2, again)
				end })
				return
			end
			victim, label = near, "那個陌生人"
		else
			idle(st, island_actors.unresolved(st, "stop_bleeding", target, nil) or island_actors.ACTS_ON.stop_bleeding.unknown)
			return
		end
	end
	local b = victim.body
	if not b or island_body.bleeding(b) <= 0 then
		idle(st, (victim == st and "身上" or (label .. "身上")) .. "沒有在流血的傷口，沒做什麼")
		return
	end
	if b.press and b.press.by ~= st.id then
		idle(st, "已經有人按著" .. label .. "的傷口了，沒做什麼")
		return
	end
	local how = cloth and "cloth" or "hand"
	b.press = { by = st.id, how = how }
	st.act = { kind = "busy", effort = island_actors.EFFORT.stop_bleeding, left = island_body.INJURY.press[how].min * 60, hand = cloth, pose = "press",
		press_id = victim.id, press_label = victim ~= st and victim or nil, state = "stand",
		done = function(st2)
			finish(st2, victim, how, cloth, label)
		end }
	island_actors.log_event(st, (cloth and "用布包" or "按住") .. label .. "的傷口")
end
