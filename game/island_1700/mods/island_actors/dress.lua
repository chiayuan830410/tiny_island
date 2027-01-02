-- 穿上、脫下（put_on／take_off；SPEC §3.5.1「穿戴」、§4.3）。木盾的舉起、收起也是這兩個動作。
-- 「穿著」記在持有物那一筆的 worn 欄上（跟著存檔走）；哪一件穿在哪一層、字眼、佔不佔手：island_items.WEARABLE。
-- 世界不替他挑一件、不替他先脫再穿：每一種做不成的情況各有一句照實的回報。

local D = island_items.DRESS

local function idle(st, said)
	st.act = { kind = "idle" }
	st.wake = said
end

-- 現在穿不穿得上 target 寫的那一筆：穿得上＝nil；穿不上＝照實的一句（那一層已經穿著別的：世界不替他先脫）
local function slot_taken(st, entry, undone)
	local w, zh = island_items.WEARABLE[entry.name], island_actors.short_zh(entry.name)
	local other = island_items.worn_in_slot(st.held, w.slot)
	if other then
		-- 那一件的編號：用過的一件一號；沒用過的＝「這個人＋這種、穿著的」那一行的號（跟快照同一把鑰匙）
		local me = island_refs.peek(island_refs.key.person(st.id))
		local t = other.no or me and island_refs.peek(island_refs.key.held(me, other.name, true))
		return "身上已經" .. island_items.WEARABLE[other.name].state .. (t and (island_refs.tag(t) .. " ") or "")
			.. island_actors.short_zh(other.name) .. "，" .. zh .. "沒" .. w.on
	end
end

-- 把這一筆裡的一件變成穿著的：穿著的一件一筆，不跟沒穿的疊
local function mark_worn(st, entry)
	if (entry.count or 1) > 1 then
		entry.count = entry.count - 1
		entry = { name = entry.name, count = 1 }
		st.held[#st.held + 1] = entry
	end
	entry.worn = true
end

-- 脫下來：沒用過的併回沒穿的那一疊
local function mark_loose(st, entry)
	entry.worn = nil
	if island_items.fresh(entry.used, entry.hw) then
		island_actors.take_entry(st, entry)
		island_actors.add_raw(st, entry.name, 1)
	end
end

-- put_on／take_off 落地（D70）：target＝身上那一行的編號（穿上＝沒穿著的那一行、脫下＝穿著的那一行）。
-- 用的就是那一筆（好幾件疊在一起＝分一件出來穿），不從身上同一種裡另外挑
local function dress(st, intent, on)
	local act = on and "put_on" or "take_off"
	local undone = island_refs.ACTIONS[act].undone
	local q = island_refs.query(st, intent, act)
	local t = q:target()
	if not t then
		return q:fail()
	end
	local w = t.name and island_items.WEARABLE[t.name]
	if t.kind ~= "held" or not w then
		return q:wrong(t)
	end
	if not q:on_me(t) then
		return q:fail()
	end
	local entry = island_refs.entry(st, t)
	local zh = island_actors.short_zh(t.name)
	if on and entry.worn then
		return idle(st, island_refs.name(t) .. "已經" .. w.state .. "了，" .. undone)
	elseif not on and not entry.worn then
		return idle(st, island_refs.name(t) .. "帶在身上，沒有" .. w.state .. "，" .. undone)
	end
	if on then
		local why = slot_taken(st, entry, undone)
		if why then
			return idle(st, why)
		end
	end
	local secs = w.hands and (on and D.hand_on_s or D.hand_off_s) or (on and D.on_s or D.off_s)
	st.act = { kind = "busy", effort = island_actors.EFFORT.dress, left = secs, hand = t.name, done = function(st2)
		-- 做完的那一刻再看一次（這段時間裡那一件可能壞了、不在身上了、那一層被穿上了別的）
		if not island_refs.has_entry(st2, entry) or (entry.worn and true or false) == on then
			st2.wake = island_refs.name(t) .. "已經不在身上了，" .. undone
			return
		end
		if on then
			local why = slot_taken(st2, entry, undone)
			if why then
				st2.wake = why
				return
			end
			mark_worn(st2, entry)
			st2.wake = w.on .. "了" .. zh
		else
			mark_loose(st2, entry)
			st2.wake = w.off .. "了" .. zh
		end
		island_actors.log_event(st2, st2.wake)
	end }
end

island_actors.ACT.put_on = function(st, intent)
	return dress(st, intent, true)
end
island_actors.ACT.take_off = function(st, intent)
	return dress(st, intent, false)
end

-- 【相容，待收尾移除】舊的 do_dress(st, 對象的字, on)：perceive.lua 的 put_on／take_off 分支（子任務 1）還在叫；
-- 這兩個動作登記在 ACT 之後分派先走 ACT，走到這裡也照編號做
function island_actors.do_dress(st, target, on)
	return dress(st, { action = on and "put_on" or "take_off", target = target }, on)
end
