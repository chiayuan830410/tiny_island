-- 穿上、脫下（put_on／take_off；SPEC §3.5.1「穿戴」、§4.3）。木盾的舉起、收起也是這兩個動作。
-- 「穿著」記在持有物那一筆的 worn 欄上（跟著存檔走）；哪一件穿在哪一層、字眼、佔不佔手：island_items.WEARABLE。
-- 世界不替他挑一件、不替他先脫再穿：每一種做不成的情況各有一句照實的回報。

local D = island_items.DRESS

local function idle(st, said)
	st.act = { kind = "idle" }
	st.wake = said
end

-- 身上這一種裡沒穿著的那一筆（好幾件＝用掉最多的那一件，跟用工具同一個順序）
local function loose_entry(st, itemname)
	return island_actors.held_entry(st, function(name)
		return name == itemname
	end, true)
end

-- 現在穿不穿得上這一件：穿得上＝那一筆；穿不上＝nil 與照實的一句
local function can_put_on(st, name)
	local w, zh = island_items.WEARABLE[name], island_actors.short_zh(name)
	local entry = loose_entry(st, name)
	if not entry then
		return nil, island_actors.worn_entry(st, name) and ("已經" .. w.state .. zh .. "了") or ("身上沒有" .. zh)
	end
	local other = island_items.worn_in_slot(st.held, w.slot)
	if other then
		return nil, "身上已經" .. island_items.WEARABLE[other.name].state .. island_actors.short_zh(other.name)
			.. "，" .. zh .. "沒" .. w.on
	end
	return entry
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

function island_actors.do_dress(st, target, on)
	local act = on and "put_on" or "take_off"
	local none = island_actors.ACTS_ON[act].none
	local want = (target or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if want == "" then
		idle(st, on and "沒寫要穿戴哪一件，沒穿上" or "沒寫要脫下哪一件，沒脫下")
		return
	end
	local name, named = island_actors.pick_held(st, want)
	if not name then
		idle(st, island_actors.report(st, act, want,
			named and ("身上沒有" .. named) or island_actors.ACTS_ON[act].unknown))
		return
	end
	local w, zh = island_items.WEARABLE[name], island_actors.short_zh(name)
	if not w then
		idle(st, zh .. "不是穿戴在身上的東西，" .. none)
		return
	end
	if on then
		local _, why = can_put_on(st, name)
		if why then
			idle(st, why)
			return
		end
	elseif not island_actors.worn_entry(st, name) then
		idle(st, zh .. "帶在身上，沒有" .. w.state)
		return
	end
	local secs = w.hands and (on and D.hand_on_s or D.hand_off_s) or (on and D.on_s or D.off_s)
	st.act = { kind = "busy", effort = island_actors.EFFORT.dress, left = secs, hand = name, done = function(st2)
		-- 做完的那一刻再看一次（這段時間裡東西可能壞了、不在身上了）
		if on then
			local entry, why = can_put_on(st2, name)
			if not entry then
				st2.wake = why
				return
			end
			mark_worn(st2, entry)
			st2.wake = w.on .. "了" .. zh
		else
			local entry = island_actors.worn_entry(st2, name)
			if not entry then
				st2.wake = zh .. "已經不在身上了，" .. none
				return
			end
			mark_loose(st2, entry)
			st2.wake = w.off .. "了" .. zh
		end
		island_actors.log_event(st2, st2.wake)
	end }
end
