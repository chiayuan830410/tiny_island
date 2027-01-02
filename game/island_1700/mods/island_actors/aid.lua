-- 止血（stop_bleeding，SPEC §4.3 止血、§4.1 受傷與失血「止血」）：按住在流血的傷口一陣子，
-- 自己的或別人的；手上有布就用布包起來（耗一塊布）。止不止得住由 island_body/injury.lua 算。
-- 這裡只有動作的執行與回報；要不要替誰止血，世界一概不替他們做（第一原則）。

local REACH_M = island_refs.ACTIONS.stop_bleeding.reach_m -- 替別人按傷口要這麼近（公尺；伸手搆得到，refs.lua）
local LEAVE_M = 4            -- 按到一半兩個人離開這麼遠＝手鬆開了（公尺）【假設】
local RAND_SALT = 4900       -- 止不止得住的固定種子亂數用的鹽
island_actors.AID = { reach_m = REACH_M, leave_m = LEAVE_M }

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

-- stop_bleeding 落地（D70）：target＝替誰（自己也要寫自己的編號）；with＝用身上哪一塊布包（不寫＝徒手按）。
-- 替別人按要伸手搆得到：不在手邊照實回報，不走過去
island_actors.ACT.stop_bleeding = function(st, intent)
	local Rf = island_refs
	local undone = Rf.ACTIONS.stop_bleeding.undone
	local q = Rf.query(st, intent, "stop_bleeding")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local victim = (t.kind == "self" or t.kind == "person") and Rf.person(t) or nil
	if t.kind == "self" or t.kind == "person" and t.id == st.id then
		victim = st
	end
	if not victim then
		return q:wrong(t)
	end
	local own = victim == st
	local label = own and "自己" or (st.known[victim.id] or "那個陌生人")
	if not own and (victim.dead or st.dead_seen and st.dead_seen[victim.id]) then
		return idle(st, Rf.name(t) .. "已經死了，" .. undone)
	end
	-- with：身上哪一塊布（不寫＝徒手按）。寫了不在身上＝R7；在身上卻不是包得了傷口的＝R6，都不改成徒手按
	local got = q:with({ { id = "cloth", zh = "布", optional = true, is = function()
		return true
	end } })
	if not got then
		return q:fail()
	end
	if got.cloth and not q:on_me(got.cloth) then
		return q:fail()
	end
	if got.cloth and not island_items.DRESSING[got.cloth.name] then
		return q:wrong(got.cloth, "能拿來包傷口的東西")
	end
	if not own and not q:reach(t) then
		return q:fail()
	end
	local cloth = got.cloth and got.cloth.name
	local b = victim.body
	if not b or island_body.bleeding(b) <= 0 then
		return idle(st, (own and "身上" or (Rf.name(t) .. "身上")) .. "沒有在流血的傷口，" .. undone)
	end
	if b.press and b.press.by ~= st.id then
		return idle(st, "已經有人按著" .. (own and "自己" or Rf.name(t)) .. "的傷口了，" .. undone)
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

-- 【相容，待收尾移除】舊的 do_stop_bleeding(st, intent, pos)：perceive.lua 的 stop_bleeding 分支（子任務 1）還在叫；
-- 這個動作登記在 ACT 之後分派先走 ACT，走到這裡也照編號做
function island_actors.do_stop_bleeding(st, intent)
	return island_actors.ACT.stop_bleeding(st, intent)
end
