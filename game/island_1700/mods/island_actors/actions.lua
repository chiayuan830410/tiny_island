-- 動作集（SPEC §4.3）：每個動作是可見過程，後果由世界計算。
-- 身體掛在每個角色上，跟著世界時鐘推進（island_clock.on_tick）。
-- 這個檔裡所有耗時的單位都是模擬秒（SPEC §5：世界只有一個時鐘）。

local BODY_TICK_S = 10      -- 身體每隔多久結算一次（模擬秒）；固定間隔，任何倍速算出來都一樣
local EAT_S = 360           -- 吃一份東西（模擬秒；6 分鐘）【假設】
-- 喝水的速度（公升／模擬秒）：正常成人放開喝每秒至少 10 mL（計時喝水測試的異常切點，SPEC 附錄 B）【假設：取下限、不分人】
island_actors.DRINK_L_PER_S = 0.01
local SPEAK_S_PER_CHAR = 0.4 -- 說話每個字多久（模擬秒；SPEC §5 對話：0.3–0.5）【假設】
local SPEAK_MIN_S = 1.5     -- 再短的話也要這麼久（模擬秒）
local ADD_FUEL_S = 60       -- 添柴：把一根柴放進燒著的火（模擬秒；1 分鐘）【假設】
local COOK_S = 1800         -- 煮一鍋飯（模擬秒；30 分鐘）【假設】
local CRAFT_FAIL_S = 1440   -- 對不上配方、白忙一場（模擬秒；24 分鐘）【假設】
local PLACE_S = 1080        -- 安一個構件（模擬秒；18 分鐘；SPEC §4.3 安一件 18 分鐘）【假設】
local PLACE_S = 1080        -- 安一個構件（模擬秒；18 分鐘；SPEC §4.3 每件數十分鐘）【假設】
local PLACE_LOOSE_S = 60     -- 擺一件整個拿得起來的東西（草蓆、籃子、火把…，方塊資料 _portable；模擬秒）【假設】：放下而已，不是安裝
local DIG_S = 720           -- 挖一格土（模擬秒；12 分鐘）【假設】
island_actors.HANDOVER_S = 1.5  -- 遞東西、放進箱子（模擬秒）

local short_zh = island_actors.short_zh
local FIT_IN = island_actors.FIT_IN

function island_actors.attach_body(st, weight, age)
	-- 編號當亂數身分：同一個人每次擲骰各自獨立，不同人不共用一條亂數（SPEC §7）
	st.body = island_body.new(weight or 58, age or 28, st.id)
	st.memory = st.memory or {}
	st.heard = st.heard or {}
	st.known = st.known or {}
	st.observe_streak, st.rest_streak = 0, 0
	st.wake_after = 0
end

local function now_us()
	return core.get_us_time()
end

-- 幾個「字」（UTF-8；中文一字一算）
local function utf8_len(s)
	local _, n = s:gsub("[\1-\127\194-\244][\128-\191]*", "")
	return n
end

-- 截到 n 個「字」（UTF-8 安全；中文一字一算）
local function utf8_trunc(s, n)
	local count, bytes = 0, 0
	for ch in s:gmatch("[\1-\127\194-\244][\128-\191]*") do
		count = count + 1
		bytes = bytes + #ch
		if count >= n then
			break
		end
	end
	return (#s > bytes) and (s:sub(1, bytes) .. "…") or s
end

-- 記憶有限（SPEC §4.2）：最多 40 條、單條 80 字，先進先出。
-- 重要的事角色自己會複誦重寫，自然記得牢；沒再想的自然淡出。
local MEMORY_DEDUP = 8 -- 跟最近這幾條一模一樣的就不重記（同一句話喊了五遍，記一遍就夠）
function island_actors.remember(st, text)
	text = utf8_trunc(text, 80)
	for i = math.max(1, #st.memory - MEMORY_DEDUP + 1), #st.memory do
		if st.memory[i] == text then
			return
		end
	end
	st.memory[#st.memory + 1] = text
	if #st.memory > 40 then
		table.remove(st.memory, 1)
	end
end

-- 死亡：原地留下遺體、身上的東西散落在旁邊的地上、實體移除、記錄（SPEC §4.1 死後）
local function die(st, cause)
	-- 失血而死：把是誰、用什麼打傷的接上去（傷口上記著；fight.lua）
	if cause == "失血" then
		cause = island_actors.killed_cause(st, cause)
	end
	island_actors.log_event(st, "死了（" .. cause .. "）")
	island_actors.act_end(st, "死了（" .. cause .. "）")
	island_actors.act_log(st, "death", { cause = cause })
	island_core.event("death", { who = st.name, cause = cause, ship = st.ship, id = st.id,
		age = island_actors.age_years(st) })
	core.chat_send_all("※ " .. island_actors.tag(st) .. " 死了（" .. cause .. "）")
	for _, fn in ipairs(island_actors.death_hooks) do
		fn(st, cause)
	end
	local pos = st.obj:get_pos()
	for _, it in ipairs(st.held) do
		island_items.drop(pos, it.name, it.count or 1, it.used, it.hw)
	end
	if st.carcass then -- 扛著的屍體落在原地（SPEC §3.6）
		island_carcass.place(pos, st.carcass)
		st.carcass = nil
	end
	island_actors.drop_lead(st) -- 手上牽著的牛放開，車停在原地（SPEC §3.5.4）
	island_remains.place(pos, st, cause)
	island_actors.release_loaded(st)
	if st.hand_ent and st.hand_ent:get_pos() then
		st.hand_ent:remove()
	end
	st.obj:remove()
	st.dead = cause
end
island_actors.die = die -- init.lua 的水物理（溺水）也要用

-- 被動物抓咬了一下（island_animals/behavior.lua 的攻擊打到人）。attack＝那種動物的攻擊資料；
-- first＝這一陣的第一下：打斷手上的事，讓大腦立刻反應（之後幾下不再打斷，人可能正在還手或逃）。
-- 跟被人打是同一套受傷模型（SPEC §4.1「受傷與失血」）：一下留一個割傷，部位、有沒有傷到大血管照同一張表擲，
-- 流血、凝血、止血、倒下、死都走 island_body/injury.lua。物種資料的 blood_l（一下流多少血）換成傷的大小
local ANIMAL_RAND_SALT = 0x51ab -- 動物抓咬用的亂數鹽（跟人打人的分開）
function island_actors.struck_by_animal(st, zh, attack, first)
	if st.dead or not st.body then
		return
	end
	st.mauled = (st.mauled or 0) + 1
	local seed = st.id * 7919 + st.mauled
	local props = { dmg = island_body.cut_dmg_for_blood(attack.blood_l), edge = true }
	local w, cause = island_body.hit(st.body, props, island_clock.rand(seed, ANIMAL_RAND_SALT),
		island_clock.rand(seed, ANIMAL_RAND_SALT + 1), island_clock.rand(seed, ANIMAL_RAND_SALT + 2), { name = zh },
		island_actors.guard_of(st)) -- 身上的護甲一樣擋（SPEC §3.5.1 護甲）
	island_actors.guard_worn(st, w)
	local part = island_body.PART_ZH[w.part]
	island_actors.log_event(st, "被" .. zh .. "抓咬，傷在" .. part)
	if cause then
		die(st, island_actors.killed_cause(st, cause))
		return
	end
	local k = st.act.kind
	if k == "down" then
		return
	end
	local text = "被" .. zh .. "撲上來抓咬，" .. part .. "受了傷" .. (w.bleed and "、在流血" or "")
	island_actors.remember(st, "被" .. zh .. "抓咬了")
	if not island_body.conscious(st.body) then
		island_actors.go_down(st)
		return
	end
	st.wake = text
	if first then
		if k == "sleep" and st.obj and st.obj:get_pos() then
			st.obj:set_properties({ nametag = island_actors.label(st) }) -- 被咬醒了
		end
		st.hit_fresh = true
		st.queue = nil
		st.act = { kind = "idle" }
	end
end

-- 把角色從世界拿掉但不算死亡（自動測試收場用；東西不掉落）
function island_actors.despawn(st)
	island_actors.drop_lead(st)
	island_actors.release_loaded(st)
	island_actors.far_release(st)
	if st.hand_ent and st.hand_ent:get_pos() then
		st.hand_ent:remove()
	end
	if st.obj:get_pos() then
		st.obj:remove()
	end
	st.dead = "（移除）"
	island_actors.forget(st.id)
end

-- 每個動作的勞動強度（SPEC §4.3 動作表「強度」欄）。值是 island_body.EFFORT 的級別，
-- 每一級燒多少、累多少、出處都在那邊（SPEC §4.1「勞動強度」表）。
-- 動作開始時把級別寫進 st.act.effort；身體結算只看這個，不看動作叫什麼。
local EFFORT = {
	think = "still",      -- 等大腦回覆：站在原地想事情（SPEC §5 模型回覆為非同步）
	wait = "still",       -- 站著等：手上的事剛做完、重複嘗試多耗的時間、等引擎載好身邊的地、等大腦服務重試
	observe = "still",
	consult = "still",    -- 查通則的一條：站著想一下自己本來就知道的事
	speak = "still",
	eat = "still",        -- FAO 2004 表 5.1「吃飯」1.4–1.5，跟站著同一級
	drink = "still",
	rest = "rest",
	sleep = "sleep",
	walk = "moderate",
	swim = "heavy",       -- 慢慢划水（陸上半速）；Vaz 2005 正常游速蛙式 9.2、仰式 9.6，重活 6.0 是偏低的取法【假設】
	pick_up = "light",
	hand_over = "light",  -- 給、放下、放進貨箱
	lie_with = "rest",    -- 同房：強度查無出處，照躺著歇算【假設】（SPEC §4.3）
	door = "light",
	start_fire = "light",
	add_fuel = "light",
	write = "light", -- 刻木牌【假設：比照一般手工】
	dress = "light", -- 穿上、脫下、舉盾、收盾【假設：查無】
	lead = "light", -- 繫繩、解繩、拴【假設】
	stop_bleeding = "light", -- 站著或蹲著按住傷口【假設】
	put_out = "moderate",    -- 潑水、拿枝柴或布拍火【假設：查無；取跟採集、搭建同一級】
	bellows = "heavy",       -- 一下一下壓皮囊鼓風，連續幾個小時【假設：查無；比照舂米、挖掘這類持續出力的活】
	cook_rice = "light",
	craft = "light",      -- 配方表可以各自寫 effort（island_items/crafts.lua），沒寫的是這一級
	place = "moderate",
	dismantle = "moderate",
	gather = "moderate",
	sow = "moderate",
	harvest = "moderate",
	fish = "moderate",    -- Vaz 2005 釣線 1.8、持矛刺魚 2.3、徒手抓魚 3.9，撒網查無；取中等是偏高的取法【假設】
	butcher = "moderate", -- 剝皮、割肉的代謝當量查無；比照加工以上、砍伐以下【假設】
	chop_tree = "heavy",
	hunt = "heavy",       -- 追逐獵物是用跑的
	dig = "heavy",
	till = "heavy",
	well = "heavy",
}
island_actors.EFFORT = EFFORT
-- 動作上沒寫 effort 的狀態（狀態本身就說明了在做什麼）
local KIND_EFFORT = {
	idle = EFFORT.wait, sleep = EFFORT.sleep, walk = EFFORT.walk, chop = EFFORT.chop_tree,
	hunt = EFFORT.hunt, pickup = EFFORT.pick_up, drinkarrive = EFFORT.drink,
	down = EFFORT.rest, -- 倒在地上不省人事（受傷分支）：照躺著歇算
}
-- 泡在水裡時換成這一級的狀態：在水裡「走」＝划水
local KIND_EFFORT_IN_WATER = { walk = EFFORT.swim }

-- 此刻這個人的勞動強度（island_body.EFFORT 的級別）
function island_actors.effort_of(st)
	local a = st.act
	local level = a.effort or (st.in_water and KIND_EFFORT_IN_WATER[a.kind]) or KIND_EFFORT[a.kind]
	if not level then
		-- 新的 busy／work 動作忘了寫 effort（純計算測試會逐一檢查原始碼抓這個）；
		-- 不能讓身體時鐘炸掉整個伺服器，記下來、先照站著算
		core.log("error", "[island_actors] 動作沒有寫勞動強度：" .. tostring(a.kind))
		level = EFFORT.wait
	end
	return level
end

-- 身體時鐘：世界每過 BODY_TICK_S 模擬秒結算一次
-- 最近一次結算到哪一刻（模擬秒）。身體的數字只在結算時動，上一拍之後的時間還沒算進去；
-- 量「這段時間累了多少、燒了多少」要用兩次結算之間的時間，照時鐘量會差到一拍（SPEC §5）
island_actors.body_settled_at = island_clock.now()
local acc = 0
island_clock.on_tick(function(dt)
	acc = acc + dt
	if acc < BODY_TICK_S then
		return
	end
	local step = acc
	acc = 0
	island_actors.body_settled_at = island_clock.now()
	for id, st in pairs(island_actors.all()) do
		if st.body and not st.dead and st.obj:get_pos() then
			local k = st.act.kind
			local activity = island_actors.effort_of(st)
			local env
			if island_weather then
				env = island_weather.env_at(st.obj:get_pos())
				env.in_water = st.in_water
				env.light = island_actors.light_at(st.obj:get_pos())
				-- 延燒的火焰有多近（SPEC §4.1 燒傷）
				env.heat = island_fire and island_fire.heat_at(st.obj:get_pos()) or nil
				env.clo_extra = island_items.extra_clo(st.held) -- 身上帶著的衣服（SPEC §4.1）
				env.bed_c = island_actors.bed_warm_at(st.obj:get_pos())
			end
			local woke_before = st.wake
			local cause = island_body.tick(st.body, activity, step / 3600, env)
			if cause then
				die(st, cause)
			else
				-- 身體警報（遲滯帶）
				local th = island_body.thirst_level(st.body)
				if th > 1.3 and not st.thirst_alerted then
					st.thirst_alerted = true
					st.wake = st.wake or "渴得受不了"
				elseif th < 0.5 then
					st.thirst_alerted = false
				end
				local hu = island_body.hunger_level(st.body)
				if hu > 0.55 and not st.hunger_alerted then
					st.hunger_alerted = true
					st.wake = st.wake or "肚子很餓"
				elseif hu < 0.35 then
					st.hunger_alerted = false
				end
				-- 睏意警報（遲滯帶）
				-- 已經睡著的人不必再被「很想睡」叫起來
				if st.body.fatigue > 0.8 and not st.sleep_alerted and k ~= "sleep" then
					st.sleep_alerted = true
					st.wake = st.wake or "累得眼皮直打架，很想睡"
				elseif st.body.fatigue < 0.5 then
					st.sleep_alerted = false
				end
				island_actors.press_check(st)
				-- 失血的警報（遲滯帶）：頭暈心悸那條線（SPEC §4.1 受傷與失血）
				local bf = island_body.blood_frac(st.body)
				if bf >= island_body.INJURY.dizzy_frac and not st.blood_alerted then
					st.blood_alerted = true
					st.wake = st.wake or "頭暈，心跳得很快"
				elseif bf < island_body.INJURY.dizzy_frac * 0.6 then
					st.blood_alerted = false
				end
				-- 昏過去、失血太多＝倒在地上不省人事；緩過來就醒
				local out = not island_body.conscious(st.body)
				if out and k ~= "down" then
					island_actors.go_down(st)
					k = "down"
				elseif not out and k == "down" then
					island_actors.get_up(st)
					k = "idle"
				end
				-- 寒冷警報（遲滯帶）
				if st.body.cold > 8 and not st.cold_alerted then
					st.cold_alerted = true
					st.wake = st.wake or "冷得直發抖"
				elseif st.body.cold < 4 then
					st.cold_alerted = false
				end
				-- 火燒到身邊（SPEC §4.1 燒傷）：手上的事停下來（被火燙到的人不會照樣把地鋤完），睡著的也醒；
				-- 從「在旁邊」變成「燒到身上」再響一次
				-- 正在撲火（put_out）的人本來就站在火邊（搆得到的火＝就在旁邊 3 m＝燙人的距離）：火在旁邊不打斷他，
				-- 不然撲火做不做得完看身體這一拍輪到哪裡；火燒到身上照樣打斷（SPEC §4.1 燒傷）
				local heat = st.body.heat
				if heat == "near" and st.act.fights_fire and st.heat_alerted ~= heat then
					st.heat_alerted = heat
				elseif heat and st.heat_alerted ~= heat then
					st.heat_alerted = heat
					st.wake = heat == "flame" and "火燒到身上了" or "火燒到身邊了，熱得皮膚發痛"
					if k ~= "idle" then
						st.act = { kind = "idle" }
						st.obj:set_properties({ nametag = island_actors.label(st) })
						island_actors.act_end(st, st.wake)
						k = "idle"
					end
				elseif not heat then
					st.heat_alerted = nil
				end
				-- 露天睡覺被雨淋醒（SPEC §4.3 休息/睡：露天睡受天氣影響）
				local function wake_up(why)
					st.act = { kind = "idle" }
					st.obj:set_properties({ nametag = island_actors.label(st) })
					st.wake = why
					k = "idle"
				end
				if k == "sleep" and env and env.rain > 0 then
					wake_up("被雨淋醒了")
				end
				-- 這一輪剛響的身體警報（渴、餓、冷）會把人弄醒
				if k == "sleep" and st.wake and st.wake ~= woke_before then
					wake_up("睡到一半醒了：" .. st.wake)
				end
				-- 越暗越好睡（SPEC §4.1）：睏意降到這個亮度的那條線以下就醒，不看時鐘
				if k == "sleep" and st.body.fatigue <= island_body.sleep_wake_at(env and env.light or 0) then
					wake_up((st.body.fatigue <= island_actors.RESTED and "睡飽了，醒來" or "四周亮了，醒過來，還沒睡飽")
						.. "，現在是" .. island_actors.time_phrase())
				end
			end
		end
	end
end)

-- ------------------------------------------------------------------
-- 持有物操作
-- ------------------------------------------------------------------
island_actors.RESTED = 0.15 -- 睏意低於這個，醒來算「睡飽了」（身體感覺的「不累」）

-- 人所在那一格的亮度 0..1（引擎光級 0–15；太陽、火光、頭上有沒有遮都算在內）
function island_actors.light_at(pos)
	return (core.get_node_light(vector.round(vector.offset(pos, 0, 0.5, 0))) or 0) / 15
end

-- 人所在那一格是不是草蓆、床（bed 群組）：它讓躺著的人暖幾度（方塊資料 _bed.warm_c，SPEC §4.1）；不是＝0
function island_actors.bed_warm_at(pos)
	local def = core.registered_nodes[core.get_node(vector.round(vector.offset(pos, 0, 0.5, 0))).name]
	return def and def._bed and def._bed.warm_c or 0
end

-- 一筆持有物＝{ name, count, used, hw, worn }（island_items/wear.lua）：沒用過的同種疊成一筆，
-- 用過的工具一件一筆；穿著的（worn，SPEC §3.5.1「穿戴」）一件一筆。下面這幾個函式是唯一會動 st.held 的地方。

-- 拿得走的有幾個：穿著的那一件不算（放下、給人、當材料都不會順手把穿著的拿走，世界不替他先脫）
local function held_count(st, itemname)
	local n = 0
	for _, it in ipairs(st.held) do
		if it.name == itemname and not it.worn then
			n = n + (it.count or 1)
		end
	end
	return n
end
island_actors.held_count = held_count

-- 身上穿著的這一種的那一筆（沒有＝nil）
function island_actors.worn_entry(st, itemname)
	for _, it in ipairs(st.held) do
		if it.worn and it.name == itemname then
			return it
		end
	end
end

-- 要拿走的東西只剩穿著的那一件：照實講（none＝這個動作沒做成的那一句，例如「沒放下」）；不是這種情況＝nil
function island_actors.worn_refusal(st, itemname, none)
	local it = island_actors.worn_entry(st, itemname)
	if not it then
		return nil
	end
	local w = island_items.WEARABLE[itemname]
	return island_actors.short_zh(itemname) .. w.state .. "，沒有" .. w.off .. "，" .. none
end

-- 身上符合 match(name) 的那一筆。符合的有好幾件時拿磨損最多的（先把舊的用完【假設】），
-- 一樣舊就拿排在前面的。用、放下、給出去都是這個順序
-- loose＝只看沒穿著的（拿走用）
function island_actors.held_entry(st, match, loose)
	local best, bfrac
	for _, it in ipairs(st.held) do
		if match(it.name) and not (loose and it.worn) then
			local frac = island_items.wear_frac(it.name, it.used, it.hw)
			if not best or frac > bfrac then
				best, bfrac = it, frac
			end
		end
	end
	return best
end

function island_actors.entry_by_name(st, itemname)
	return island_actors.held_entry(st, function(name)
		return name == itemname
	end)
end

-- 身上這個群組的工具。鐵的、石的都有時先拿做得快的那一種（island_items.WORK_X；SPEC §4.6），
-- 同一種裡照 held_entry 的順序（最舊的先）
function island_actors.entry_by_group(st, group)
	local function in_group(name)
		local def = core.registered_items[name]
		return def and def.groups and (def.groups[group] or 0) > 0
	end
	local fastest
	for _, it in ipairs(st.held) do
		if in_group(it.name) then
			fastest = math.min(fastest or math.huge, island_items.work_x(it.name))
		end
	end
	return island_actors.held_entry(st, function(name)
		return in_group(name) and island_items.work_x(name) == fastest
	end)
end

local function drop_entry(st, entry)
	for i, it in ipairs(st.held) do
		if it == entry then
			table.remove(st.held, i)
			return
		end
	end
end

-- 從身上拿走 count 個。不夠＝一個都不拿，回傳 nil；拿到＝每一批 { {count=, used=, hw=}, ... }
function island_actors.take_units(st, itemname, count)
	if held_count(st, itemname) < count then
		return nil
	end
	local out = {}
	while count > 0 do
		local it = island_actors.held_entry(st, function(name)
			return name == itemname
		end, true)
		local n = math.min(count, it.count or 1)
		out[#out + 1] = { count = n, used = it.used, hw = it.hw }
		it.count = (it.count or 1) - n
		if it.count <= 0 then
			drop_entry(st, it)
		end
		count = count - n
	end
	return out
end

-- 身上某一種東西裡最新的那一件（換柄要裝最新的木柄，不然拆下來的舊柄又被裝回去）
function island_actors.freshest(st, itemname)
	local best, bfrac
	for _, it in ipairs(st.held) do
		if it.name == itemname then
			local frac = island_items.wear_frac(it.name, it.used, it.hw)
			if not best or frac < bfrac then
				best, bfrac = it, frac
			end
		end
	end
	return best
end

-- 從指定的那一筆拿走一個
function island_actors.take_entry(st, entry)
	entry.count = (entry.count or 1) - 1
	if entry.count <= 0 then
		drop_entry(st, entry)
	end
end

function island_actors.take_from_held(st, itemname, count)
	return island_actors.take_units(st, itemname, count) ~= nil
end

-- 負重（SPEC §3.5.1）：身上的東西加起來最多是體重的一半
local CARRY_FRAC = 0.5   -- 附錄 D：行軍負重約體重 45%
local HEAVY_FRAC = 0.8   -- 超過上限的幾成，身體會覺得重

function island_actors.carried_kg(st)
	local kg = 0
	for _, it in ipairs(st.held) do
		kg = kg + island_items.kg(it.name) * (it.count or 1)
	end
	-- 扛著的屍體（SPEC §3.6）、抱著的孩子（SPEC §4.7）也是重量
	return kg + island_actors.carcass_kg(st) + island_family.carried_kg(st)
end

-- 還拿得動幾公斤（沒有身體的測試假人不限）
function island_actors.free_kg(st)
	if not st.body then
		return math.huge
	end
	return st.body.weight * CARRY_FRAC - island_actors.carried_kg(st)
end

function island_actors.is_heavy(st)
	return st.body and island_actors.carried_kg(st) >= st.body.weight * CARRY_FRAC * HEAVY_FRAC
end

-- 還拿得動幾個這種東西
function island_actors.fits(st, itemname)
	return math.max(0, math.floor(island_actors.free_kg(st) / island_items.kg(itemname) + 1e-6))
end

-- used＝那一件用掉多少、hw＝柄用掉幾成（用過的工具一件一筆，不跟別的疊）
local function add_raw(st, itemname, count, used, hw)
	if island_items.fresh(used, hw) then
		for _, it in ipairs(st.held) do
			if it.name == itemname and island_items.fresh(it.used, it.hw) and not it.worn then
				it.count = (it.count or 1) + count
				return
			end
		end
		used, hw = nil, nil
	end
	st.held[#st.held + 1] = { name = itemname, count = count, used = used, hw = hw }
end
island_actors.add_raw = add_raw

-- 「剛剛」後面補一句（拿不動落在腳邊、工具壞了……）；一個動作裡可以有好幾句
function island_actors.add_note(st, text)
	st.note = st.note and (st.note .. "；" .. text) or text
end

-- 東西入手。拿不動的部分落在腳邊（東西不會憑空消失，也不會憑空背得動）
function island_actors.add_to_held(st, itemname, count, used, hw)
	local fit = math.min(count, island_actors.fits(st, itemname))
	if fit > 0 then
		add_raw(st, itemname, fit, used, hw)
	end
	if fit < count then
		local pos = st.obj and st.obj:get_pos()
		if pos then
			island_items.drop(pos, itemname, count - fit, used, hw)
		end
		island_actors.add_note(st, "身上拿不動了，多的" .. island_actors.item_zh(itemname):gsub("（.*）", "") .. "落在腳邊")
	end
end

-- 同一件東西換個樣子（水囊滿↔空）：還是那一件，磨損跟著走
local function swap_held(st, from, to)
	local got = island_actors.take_units(st, from, 1)
	if got then
		island_actors.add_to_held(st, to, 1, got[1].used, got[1].hw)
	end
end

-- ------------------------------------------------------------------
-- 工具磨損（SPEC §4.6）。每種工具用得了多久、怎麼算：island_items.WEAR
-- ------------------------------------------------------------------
-- 用了 entry 這一件：minutes＝這次做了幾模擬分鐘的工（照次數算的工具不看它；沒給＝揮擊一下）。
-- 柄斷了或整件用到底：那一件從身上拿掉、換成表上寫的剩下的東西（island_items.wear_step），「剛剛」照實講。
-- 回傳這件工具還能不能接著用（false＝還能用；true＝柄斷了或壞了，手上已經不是這件工具）
function island_actors.wear_tool(st, entry, minutes)
	local w = entry and island_items.WEAR[entry.name]
	if not w then
		return false
	end
	if (entry.count or 1) > 1 then -- 一疊沒用過的：分出一件來用，其餘還是新的
		entry.count = entry.count - 1
		entry = { name = entry.name, count = 1 }
		st.held[#st.held + 1] = entry
	end
	local used, part, left, hw = island_items.wear_step(entry.name, entry.used, island_items.wear_cost(entry.name, minutes), entry.hw)
	entry.used, entry.hw = used, hw
	if not part then
		return false
	end
	drop_entry(st, entry)
	for _, l in ipairs(left) do
		island_actors.add_to_held(st, l.name, l.count, l.used, l.hw)
	end
	island_actors.add_note(st, island_items.broken_zh(entry.name, part, left))
	island_actors.log_event(st, island_actors.item_zh(entry.name) .. (part == "handle" and "的柄斷了" or "用壞了"))
	island_core.event("tool_broken", { who = st.name, item = entry.name, part = part })
	return true
end

-- 動作計時用的模擬秒 → 模擬分鐘（磨損表的單位）
local function secs_to_min(secs)
	return secs / 60
end
island_actors.secs_to_min = secs_to_min

-- ------------------------------------------------------------------
-- 新動作（與 init.lua 的 step 狀態機銜接）
-- ------------------------------------------------------------------
local FRESH = { ["island_nodes:water_source"] = true, ["island_nodes:water_flowing"] = true }
local SEAW = { ["island_nodes:sea_water_source"] = true, ["island_nodes:sea_water_flowing"] = true }

local FIRE = { ["group:fire"] = true } -- 燒著的火：營火、灶裡的火（認群組，不比名字）
local NEAR_M = island_actors.NEAR_M

-- kinds（名稱 → true）裡離 pos 最近的一格；水平 radius、上下 dy（預設 3）公尺的範圍內找
local function water_near(pos, radius, kinds, dy)
	dy = dy or 3
	local list = {}
	for name in pairs(kinds) do
		list[#list + 1] = name
	end
	local found = core.find_nodes_in_area(
		vector.offset(pos, -radius, -dy, -radius), vector.offset(pos, radius, dy, radius), list)
	table.sort(found, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	return found[1]
end
-- 井水也是淡水，但不是「流水」：不養魚、不灌田，所以另外一組
local WELL = { ["island_nodes:well"] = true }
island_actors.water_near = water_near
island_actors.FRESH = FRESH
island_actors.SEAW = SEAW
island_actors.WELL = WELL
island_actors.FIRE = FIRE

-- 伸手搆得到的那一格：kinds 裡離 pos 最近、直線距離不到 NEAR_M 的（沒有＝nil）。
-- 快照的「就在旁邊」是同一把尺（最近的那一格、同一個距離），快照這樣講，這裡就一定找得到
-- all_at_hand＝全部（由近到遠）：要在其中挑一個的時候用（例如還沒開著的那扇門）
local function all_at_hand(pos, kinds)
	local list = {}
	for name in pairs(kinds) do
		list[#list + 1] = name
	end
	local out = {}
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -NEAR_M, -NEAR_M),
			vector.offset(pos, NEAR_M, NEAR_M, NEAR_M), list)) do
		if vector.distance(pos, p) < NEAR_M then
			out[#out + 1] = p
		end
	end
	table.sort(out, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	return out
end
island_actors.all_at_hand = all_at_hand
local function at_hand(pos, kinds)
	return all_at_hand(pos, kinds)[1]
end
island_actors.at_hand = at_hand

-- 身上的裝水容器（SPEC §3.5.1，認容器表、不比名字）。
-- held_water：身上裝著水的（生水、燒開過的都算）；held_fillable：還裝得下的（空的，或鍋裡沒滿）。
-- 對象裡寫了哪一種就用那一種，沒寫照容器表的順序。keep(c)＝只看哪些容器。
-- 回傳 容器, 那一樣物品的名字
local function held_pick(st, target, match, keep)
	local first_c, first_name
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if not keep or keep(c) then
			for _, it in ipairs(st.held) do
				if match(c, it.name) then
					if target and target ~= "" and (target:find(c.zh, 1, true)
						or (c.short and target:find(c.short, 1, true))) then
						return c, it.name
					end
					first_c, first_name = first_c or c, first_name or it.name
				end
			end
		end
	end
	return first_c, first_name
end

-- 對象指名了哪一種裝水的容器（認法同 names.lua；要寫出完整的名字才算——「喝水」的「水」不算指名水囊）。
-- 回傳那一種容器（容器表的一列）或 nil
function island_actors.container_named(text)
	local keys, of = {}, {}
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		keys[#keys + 1], of[c.empty] = c.empty, c
	end
	local i = island_actors.pick_named(text or "", island_actors.entries_of(keys), keys,
		{ strict = true, extra = island_actors.item_vocab() })
	return i and of[keys[i]]
end

-- 對象欄講到了哪一種裝水的容器：完整的名字，或回報裡的簡稱（「鍋」，容器表的 short）
function island_actors.container_mentioned(text)
	if island_actors.container_named(text) then
		return true
	end
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if c.short and next(island_actors.mentions(text or "", { { key = 1, names = { c.short } } }, island_actors.item_vocab())) then
			return true
		end
	end
	return false
end

function island_actors.held_water(st, target, keep)
	return held_pick(st, target, function(c, name)
		local w = island_items.WATER_ITEM[name]
		return w and w.c == c
	end, keep)
end

function island_actors.held_fillable(st, target, keep)
	return held_pick(st, target, function(c, name)
		local w = island_items.WATER_ITEM[name]
		return name == c.empty or (w and w.c == c and w.n < c.steps)
	end, keep)
end

-- 把一個容器裡的東西換成另一樣（空的、第幾格、生的或燒開過的）：還是同一件，磨損跟著走（SPEC §4.6）
local swap = swap_held

local HAND_DRINK_L = 1.2 -- 蹲在溪邊、井邊捧水喝，一次喝多少（公升）
local SEA_DRINK_L = 1.0  -- 捧海水喝，一次喝多少（公升）；回報照這個數講

-- 喝完當下還渴不渴：感覺欄和喝水的回報用同一條線（island_body.NOT_THIRSTY）。
-- 很渴的人捧一次溪水不夠，不能一律講「口不渴了」
local function thirst_after(st)
	return island_body.thirst_level(st.body) <= island_body.NOT_THIRSTY and "口不渴了" or "還是渴"
end
island_actors.thirst_after = thirst_after

-- 喝 litres 公升：照喝的量花時間（SPEC §4.3 喝水），水一口一口進身體——中途被打斷，喝下去的算數。
-- 喝完的那一刻 wake_of(st) 給回報（渴不渴要照喝完時的身體講）。hand＝手上拿著的容器（捧溪水＝nil）。
-- source＝哪一種水（island_body.WATER 的鍵：stream／well／sea／boiled…），生不生病照水源算（SPEC §4.1）
local function drink_timed(st, litres, source, hand, wake_of)
	local got = 0
	local function sip(st2, l)
		l = math.min(litres - got, l)
		if l > 0 then
			got = got + l
			island_body.drink(st2.body, l, source)
		end
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.drink, left = litres / island_actors.DRINK_L_PER_S, hand = hand,
		tick = function(st2, secs) sip(st2, secs * island_actors.DRINK_L_PER_S) end,
		done = function(st2)
			sip(st2, litres) -- 浮點零頭：喝完就是整份
			st2.wake = wake_of(st2)
		end }
end

-- 喝掉一格：回報講明喝的是哪一樣、燒開過沒有、喝完還渴不渴、還剩多少（一筒竹筒不夠很渴的人喝）。
-- 那一格一開始就從容器倒出來（容器一格一格記，記不了半囊；被打斷沒喝完的算灑了，SPEC §4.3）
local function drink_container(st, c, name)
	local w = island_items.WATER_ITEM[name]
	local left = w.n - 1
	swap(st, name, island_items.water_item(c, left, w.boiled))
	local l = c.step_l or c.water_l
	local kind = w.boiled and "燒開過的水" or "水"
	local short = (c.short or c.zh) -- 「鐵鍋」講成「鍋」
	-- 容器裡的生水一律算地表水等級（井水裝進容器也一樣，SPEC §4.1 簡化）
	drink_timed(st, l, w.boiled and "boiled" or "stream", name, function(st2)
		local feel = thirst_after(st2)
		if c.steps == 1 then
			return ("喝光了%s裡%s，%s；%s空了"):format(c.zh, w.boiled and "燒開過的水" or "的水", feel, c.zh)
		end
		return ("喝了%s裡 %s 公升%s，%s；%s"):format(short, island_items.fmt_l(l), kind, feel,
			left > 0 and (short .. "裡還有 " .. island_items.fmt_l(left * c.step_l) .. " 公升") or (short .. "空了"))
	end)
end

-- 用掉身上某個容器裡的一格水（拿去餵孩子；SPEC §4.7）。回傳 容器, 幾公升, 燒開過沒有
function island_actors.use_water(st, name)
	local w = island_items.WATER_ITEM[name]
	local c = w.c
	swap(st, name, island_items.water_item(c, w.n - 1, w.boiled))
	return c, c.step_l or c.water_l, w.boiled
end

-- 喝水。回饋必須講明來源（溪水／水囊、竹筒、鍋／海水），不然角色會把帳記錯
-- （陳石事件：在海邊喝到海水，誤以為水囊是鹹的，抱著滿水囊渴死）。
function island_actors.do_drink(st, target)
	local pos = st.obj:get_pos()
	st.act = { kind = "idle" } -- 喝得到的分支會換成「正在喝」（SPEC §4.3 喝水照量算時間）
	-- 對象指名了哪一種容器（要寫出完整的名字）：就喝那個容器裡的，不因為旁邊有溪水就改喝溪水（SPEC §4.3「對象怎麼認」）
	local only = island_actors.container_named(target)
	local fw = not only and at_hand(pos, FRESH)
	local well = not only and at_hand(pos, WELL)
	local sw = not only and at_hand(pos, SEAW)
	local c, name = island_actors.held_water(st, target, only and function(x) return x == only end)
	if fw then
		drink_timed(st, HAND_DRINK_L, "stream", nil, function(st2) return "捧起溪水喝了，" .. thirst_after(st2) end)
	elseif well then
		drink_timed(st, HAND_DRINK_L, "well", nil, function(st2) return "打起井水喝了，" .. thirst_after(st2) end)
	elseif c then
		-- 附近沒淡水：喝身上容器裡的水
		drink_container(st, c, name)
	elseif sw then
		drink_timed(st, SEA_DRINK_L, "sea", nil, function()
			return ("捧起海水喝了約 %s 公升，又鹹又苦，更渴了"):format(island_items.fmt_l(SEA_DRINK_L))
		end)
		island_actors.remember(st, "海水又鹹又苦，喝了更渴")
	elseif only then
		st.wake = island_actors.held_fillable(st, nil, function(x) return x == only end)
			and (only.zh .. "是空的") or ("身上沒有" .. only.zh)
	else
		st.wake = "身邊沒有水，身上也沒有水"
	end
end

-- 倒水（SPEC §3.5.1「倒水」）：把 src 這種容器裡的水倒進 dst 這種容器。帳面以整公升記（容器表的 pour_l）：
-- 一格的容器（水囊、竹筒）整個倒空、整個倒滿；鍋一公升一公升算。兩邊對不齊就湊整數個
-- （兩筒竹筒倒滿一個水囊、一個水囊倒滿兩個竹筒）。dst＝nil：照 target 挑一個空的閉口容器（從鍋裡倒的舊寫法）
local function gcd(a, b)
	while b > 0 do
		a, b = b, a % b
	end
	return a
end
local function pour(st, src, dst, target)
	local function only(c)
		return function(x) return x == c end
	end
	local sshort = src.short or src.zh
	local _, src_name = island_actors.held_water(st, nil, only(src))
	if not src_name then
		return island_actors.held_fillable(st, nil, only(src)) and (sshort .. "是空的，沒有水可以倒")
			or ("身上沒有" .. src.zh)
	end
	local w = island_items.WATER_ITEM[src_name]
	local dst_name
	if dst then
		local want = dst
		dst, dst_name = island_actors.held_fillable(st, nil, only(want))
		if not dst then
			return island_actors.held_water(st, nil, only(want)) and (want.zh .. "已經是滿的，倒不進去")
				or ("身上沒有" .. want.zh)
		end
	else
		dst, dst_name = island_actors.held_fillable(st, target, function(c)
			return c ~= src and not c.open_top
		end)
		if not dst then
			return "身上沒有空的" .. island_items.water_container_names("、", island_items.closed_container)
		end
	end
	local dshort = dst.short or dst.zh
	local dw = island_items.WATER_ITEM[dst_name] -- 目的容器裡原有的水（一格的容器一定是空的＝nil）
	-- 來源有幾公升（帳面）、目的還裝得下幾公升；一格的容器幾個一起算
	local have = src.steps > 1 and w.n * src.pour_l or held_count(st, src_name) * src.pour_l
	local room = dst.steps > 1 and (dst.steps - (dw and dw.n or 0)) * dst.pour_l
		or held_count(st, dst.empty) * dst.pour_l
	-- 這一次倒幾公升：兩邊都是整數個的最小量；鍋倒鍋＝倒得下多少倒多少
	local l = src.pour_l * dst.pour_l / gcd(src.pour_l, dst.pour_l)
	if src.steps > 1 and dst.steps > 1 then
		l = math.min(have, room)
	end
	local n_src, n_dst = l / src.pour_l, l / dst.pour_l
	if have < l then
		return src.steps > 1 and (sshort .. "裡的水不夠倒滿一個" .. dst.zh)
			or ("一個%s的水倒不滿%s，要 %d 個裝著水的%s"):format(src.zh, dst.zh, n_src, src.zh)
	end
	if room < l then
		return dst.steps > 1
			and ("%s裡只裝得下 %s 公升，一個%s的水倒不完，沒倒"):format(dshort, island_items.fmt_l(room), src.zh)
			or ("一個%s的水要 %d 個空的%s才裝得完，身上空的不夠，沒倒"):format(src.zh, n_dst, dst.zh)
	end
	-- 生水和燒開過的水混在一起算生水；倒進空容器跟著來源
	local boiled = w.boiled and (not dw or dw.boiled)
	local mixed = dw and dw.boiled ~= w.boiled
	if src.steps > 1 then
		swap(st, src_name, island_items.water_item(src, w.n - n_src, w.boiled))
	else
		for _ = 1, n_src do
			swap(st, src_name, src.empty)
		end
	end
	local said = ("把%s裡的%s倒進%s"):format(sshort, w.boiled and "燒開過的水" or "水", dshort)
	if dst.steps > 1 then
		local n = (dw and dw.n or 0) + n_dst
		swap(st, dst_name, island_items.water_item(dst, n, boiled))
		said = said .. ("，%s裡現在有 %s 公升%s"):format(dshort, island_items.fmt_l(n * dst.step_l),
			mixed and "水（生水和燒開過的水混在一起，算生水）" or boiled and "燒開過的水" or "水")
	else
		for _ = 1, n_dst do
			swap(st, dst.empty, island_items.water_item(dst, 1, boiled))
		end
		-- 實際倒出來的比裝進去的多（鍋 2 公升倒滿 1.8 公升的水囊）：多的灑了
		local out_l = src.steps > 1 and l or n_src * src.water_l
		said = said .. (n_dst > 1 and ("，%d 個%s都裝滿了"):format(n_dst, dst.zh) or ("，" .. dst.zh .. "裝滿了"))
			.. (out_l > n_dst * dst.water_l + 1e-9 and "，倒的時候灑了一點" or "")
	end
	local left = src.steps > 1 and w.n - n_src or 0
	return said .. "；" .. (left > 0 and (sshort .. "裡還有 " .. island_items.fmt_l(left * src.step_l) .. " 公升")
		or n_src > 1 and ("%d 個%s都空了"):format(n_src, src.zh) or (sshort .. "空了"))
end

-- 對象裡寫到的容器，照出現的先後（「水囊的水倒進鍋」→ 水囊、鐵鍋）。回傳 { { c＝容器, at＝位置, stop＝名字結束的位置 } }
local function containers_in(text, st)
	local out, full = {}, {}
	-- 完整的名字先認
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		local at, stop = text:find(c.zh, 1, true)
		if at then
			out[#out + 1] = { c = c, at = at, stop = stop }
			full[c] = true
		end
	end
	-- 簡稱（「鍋」）：鐵鍋、陶鍋共用一個簡稱，而且簡稱就是完整名字的一部分——
	-- 「鐵鍋」裡的「鍋」不是另外講了一口陶鍋（以前「倒進鐵鍋，用竹筒的水」被讀成鐵鍋倒進陶鍋）。
	-- 只認沒被完整名字包住的那個字；一個簡稱只算一樣：身上有的那一種先，不然照容器表的順序
	local function inside_full(at, stop)
		for _, e in ipairs(out) do
			if full[e.c] and at >= e.at and stop <= e.stop then
				return true
			end
		end
	end
	local function holds(c)
		for _, it in ipairs(st and st.held or {}) do
			local w = island_items.WATER_ITEM[it.name]
			if it.name == c.empty or (w and w.c == c) then
				return true
			end
		end
	end
	local done = {}
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if c.short and not done[c.short] then
			done[c.short] = true
			local at, stop = text:find(c.short, 1, true)
			while at and inside_full(at, stop) do
				at, stop = text:find(c.short, stop + 1, true)
			end
			local pick
			for _, c2 in ipairs(at and island_items.WATER_CONTAINERS or {}) do
				if c2.short == c.short and not full[c2] then
					pick = pick or c2
					if holds(c2) then
						pick = c2
						break
					end
				end
			end
			if pick then
				out[#out + 1] = { c = pick, at = at, stop = stop }
			end
		end
	end
	table.sort(out, function(x, y) return x.at < y.at end)
	return out
end
-- 寫了兩樣容器：哪一樣倒進哪一樣。名字前面緊接著「進、入、到、給、滿」的是倒進去的那一樣，
-- 緊接著「從、用」的是倒出來的那一樣；都沒寫＝先寫的倒進後寫的。回傳 來源, 目的
local POUR_INTO = { "進", "入", "到", "給", "滿" }
local POUR_FROM = { "從", "用" }
local function pour_direction(text, a, b)
	local function before(x, words)
		for _, wd in ipairs(words) do
			if x.at > #wd and text:sub(x.at - #wd, x.at - 1) == wd then
				return true
			end
		end
	end
	if before(a, POUR_INTO) or before(b, POUR_FROM) then
		return b.c, a.c
	end
	return a.c, b.c
end

-- 裝水（動作名沿用 fill_waterskin）：在淡水邊把一個容器裝滿；對象寫了兩樣容器＝把一樣的水倒進另一樣；
-- 身邊沒淡水、身上有裝著水的鍋＝從鍋裡倒滿一個空的水囊或竹筒
function island_actors.do_fill_skin(st, target)
	local pos = st.obj:get_pos()
	local fresh = at_hand(pos, FRESH) or at_hand(pos, WELL) -- 井水也裝得（SPEC §4.5 井）
	local named = containers_in(target or "", st)
	-- 站在淡水邊寫了兩樣容器：有寫「倒」才是倒水，沒寫照原本的在水邊裝（「水囊和竹筒」不是要互倒）
	if #named >= 2 and (not fresh or target:find("倒", 1, true)) then
		st.wake = pour(st, pour_direction(target, named[1], named[2]))
		st.act = { kind = "idle" }
		return
	end
	local src = not fresh and island_actors.held_water(st, target, function(c) return c.open_top end)
	if src then
		st.wake = pour(st, src, nil, target)
		st.act = { kind = "idle" }
		return
	end
	local c, name = island_actors.held_fillable(st, target)
	if not c then
		st.wake = island_actors.report(st, "fill_waterskin", target,
			"身上沒有空的" .. island_items.water_container_names("、"))
	elseif fresh then
		-- 裝一次水算用一次（磨損表上寫了 fill 的容器才算，SPEC §4.6）；裝到裂了就是沒裝成
		local w = island_items.WEAR[name]
		if not (w and w.fill and island_actors.wear_tool(st, island_actors.entry_by_name(st, name))) then
			swap(st, name, c.full)
			st.wake = c.zh .. "裝滿了"
		end
	elseif at_hand(pos, SEAW) then
		st.wake = "這水又鹹又苦，沒裝"
	else
		st.wake = "身邊沒有水"
	end
	st.act = { kind = "idle" }
end
island_actors.containers_in = containers_in

-- 身上裝著水的開口容器（鍋）：回傳那一種容器（容器表的一列），沒有＝nil
function island_actors.open_water_held(st)
	for _, it in ipairs(st.held) do
		local w = island_items.WATER_ITEM[it.name]
		if w and w.c.open_top then
			return w.c
		end
	end
end

-- 這一刻算哪一種移動方式、哪一個動作（island_items.CARRY 的鍵）。
-- 走過去的那一段算走路；動作真的做起來（砍、挖、睡……）才算那個動作。
-- 等大腦、等重試、走到之後不花時間的銜接都不算在做事
local KIND_ACTION = { chop = "chop_tree", hunt = "attack", sleep = "sleep", pickup = "pick_up" }
function island_actors.carry_mode(st, a)
	if st.in_water and not st.on_bottom then
		return "swim"
	elseif a.kind == "walk" then
		return st.in_water and "wade" or "walk"
	elseif KIND_ACTION[a.kind] then
		return KIND_ACTION[a.kind]
	elseif a.kind == "work"
		or (a.kind == "busy" and not a.thinking and not a.real and not a.wait and (a.left or 0) > 0) then
		return a.carry or st.doing
	end
end

-- 開口的容器裝著水帶在身上，碰上 mode 這種移動方式／動作：表上寫會灑的，水灑光、容器變空的，照實回報。
-- 回傳灑了沒
function island_actors.carry_check(st, mode)
	local e = mode and island_items.CARRY.by[mode]
	if not e or not e.spill or not island_actors.open_water_held(st) then
		return false
	end
	local names, seen = {}, {}
	for _, it in ipairs(st.held) do
		local w = island_items.WATER_ITEM[it.name]
		if w and w.c.open_top and not seen[it.name] then
			names[#names + 1], seen[it.name] = it.name, true
		end
	end
	for _, name in ipairs(names) do
		local c = island_items.WATER_ITEM[name].c
		-- 水灑了，容器還是那一件：磨損跟著走（SPEC §4.6）
		for _, u in ipairs(island_actors.take_units(st, name, held_count(st, name)) or {}) do
			island_actors.add_raw(st, c.empty, u.count, u.used, u.hw)
		end
		island_actors.add_note(st, e.zh .. "，" .. (c.short or c.zh) .. "裡的水灑光了")
		island_actors.log_event(st, c.zh .. "裡的水灑光了（" .. e.zh .. "）")
	end
	return true
end

-- 對象欄寫了、認不出要用哪一樣：照實講、什麼都不做（identify.lua 的 unresolved）。回傳 true＝已經講了
local function refused(st, act, target, fallback)
	local said = island_actors.unresolved(st, act, target, fallback)
	if said then
		st.wake = said
		st.act = { kind = "idle" }
	end
	return said ~= nil
end
island_actors.refused = refused

function island_actors.do_eat(st, target)
	-- 吃是看得見的過程，手上拿著正在吃的東西。
	-- 指名了就吃指名的；指名的身上沒有、或認不出是哪一樣，就照實說，不拿別的頂替。
	-- 沒寫照食物表的順序拿。身上沒有能直接吃的就照實說，不替他喝身上容器裡的水（「吃 水囊」也一樣）：
	-- 吃和喝是兩個動作，要不要喝由他自己決定（SPEC §4.3「吃東西可以指名」，2027-01-01 Ken 裁示）
	local food_of, can = {}, {}
	for _, f in ipairs(island_items.FOOD) do
		if island_actors.holds(st, f.name) then
			food_of[f.name] = f
			can[#can + 1] = f.name
		end
	end
	local pick = can[1]
	local i, named = island_actors.pick_named(target or "", island_actors.item_entries(), can)
	if i then
		pick = can[i]
	elseif named then
		local held = island_actors.pick_held(st, target)
		-- 指名的東西在場（在身上但不能吃、還結在樹上、在地上）：講它在哪、是不是能吃的（identify.lua）；哪裡都沒有＝身上沒有
		st.wake = island_actors.report(st, "eat", target, held and (short_zh(held) .. "不能直接吃") or ("身上沒有" .. named))
		st.act = { kind = "idle" }
		return
	elseif refused(st, "eat", target) then
		return
	end
	local f = pick and food_of[pick]
	if f then
		st.act = { kind = "busy", effort = island_actors.EFFORT.eat, left = EAT_S, hand = f.name, done = function(st2)
			if island_actors.take_from_held(st2, f.name, 1) then
				island_body.eat(st2.body, f.kcal, f.ill_p, f.toxin_units)
				if f.water_l then
					-- 粥裡的水是煮開過的；椰子水封在果殼裡
					island_body.drink(st2.body, f.water_l, f.water_boiled and "boiled" or "nut")
				end
				if f.leaves then -- 裝奶、裝酒的竹筒：喝完容器還在
					island_actors.add_to_held(st2, f.leaves, 1)
				end
				st2.wake = f.done
			end
		end }
		return
	end
	st.wake = island_actors.report(st, "eat", target, "身上沒有能直接吃的東西")
	st.act = { kind = "idle" }
end

-- 說話。claimed＝這句話裡自報的稱呼（可以不報；報什麼世界不驗證——
-- 聽的人記住的就是那串字，真名假名是他們之間的事，SPEC §4.2）。
-- 回傳：聽到的人數、聽到的人（id → true）
island_actors.HEAR_M = 15 -- 說話聽得到多遠（公尺）
function island_actors.do_speak(st, text, to_name, claimed)
	local pos = st.obj:get_pos()
	local n, who = 0, {}
	-- 被叫到的是誰：跟走向人、給東西同一套認法（稱呼互相包含時取最長的）
	local callee = to_name and island_actors.find_person(st, to_name)
	island_actors.say(st, text)
	island_actors.remember(st, "我說：「" .. text .. "」")
	core.chat_send_all(island_actors.tag(st) .. "：「" .. text .. "」") -- 觀察者字幕（單向，顯示真名與編號）
	for _, other in pairs(island_actors.all()) do
		local op = other.id ~= st.id and island_actors.pos_of(other)
		if op then
			if vector.distance(pos, op) <= island_actors.HEAR_M
				and other.act.kind ~= "sleep" then -- 睡著的人聽不到
				n = n + 1
				who[other.id] = true
				-- 被指名叫到的人，一路走下去的路上會停下來（SPEC §4.3 移動）
				if callee == other then
					other.called = true
				end
				if claimed and claimed ~= "" then
					other.known[st.id] = claimed -- 記住的是他自報的稱呼
				end
				local label = other.known[st.id] or "一個陌生人"
				other.heard = other.heard or {}
				other.heard[#other.heard + 1] = label .. "說：「" .. text .. "」"
				if #other.heard > 10 then -- 一次最多記 10 句，舊話被新話擠掉
					table.remove(other.heard, 1)
				end
				other.wake = other.wake or "有人對我說話"
			end
		end
	end
	-- 說話本身花時間（D12）：依字數
	st.act = { kind = "busy", effort = island_actors.EFFORT.speak, left = math.max(SPEAK_MIN_S, utf8_len(text) * SPEAK_S_PER_CHAR), done_wake = "話說完了",
		state = "stand" }
	return n, who
end

-- 把東西遞給身邊的人（SPEC §4.3 給）。對方拿得動多少給多少
function island_actors.do_give(st, other, itemname, count)
	st.act = { kind = "idle" }
	local label = st.known[other.id] or "那個人"
	local zh = island_actors.item_zh(itemname)
	local pos, op = st.obj:get_pos(), island_actors.pos_of(other)
	-- 遞的這一下對方已經不在身邊（不是「就在旁邊」了）＝走開了（SPEC §4.3 給）
	if not op or vector.distance(pos, op) >= NEAR_M then
		st.wake = label .. "走開了，東西沒給出去"
		return
	end
	if other.act.kind == "sleep" then
		st.wake = label .. "睡著了，東西沒給出去"
		return
	end
	local have = held_count(st, itemname)
	local n = math.min(count, have, island_actors.fits(other, itemname))
	if n < 1 then
		st.wake = have < 1 and (island_actors.worn_refusal(st, itemname, "東西沒給出去") or "身上沒有那樣東西")
			or (label .. "身上的東西已經重得拿不動了，東西沒給出去")
		return
	end
	-- 用過的工具換手，磨損跟著那一件走（SPEC §4.6）
	for _, u in ipairs(island_actors.take_units(st, itemname, n) or {}) do
		island_actors.add_raw(other, itemname, u.count, u.used, u.hw)
	end
	st.wake = ("把%s %d 個給了%s"):format(zh, n, label)
	-- 收到的人知道誰給了什麼
	local from = other.known[st.id] or "一個陌生人"
	island_actors.remember(other, ("%s給了我%s %d 個"):format(from, zh, n))
	island_actors.log_event(st, ("給 %s：%s %d"):format(other.name, zh, n))
end

local HEARTH = { ["group:hearth"] = true } -- 還沒生火的灶（認群組，不比名字）

-- 點火把、油燈（SPEC §3.5.1 照明）。對象裡寫了身邊哪一樣點得著的東西（lightable 群組）的名字才走這裡。
-- 點得了點不了照取火表：身邊有燒著的火、點著的火把或油燈就引火，不然用身上取得了火的東西
local function lamp_def(p)
	return core.registered_nodes[core.get_node(p).name]
end
local lightable_zh -- 點得著的東西叫什麼（照方塊資料列，不寫死名字）
local function lightable_named(st, target)
	if not lightable_zh then
		lightable_zh = {}
		for _, def in pairs(core.registered_nodes) do
			if def.groups and (def.groups.lightable or 0) > 0 then
				lightable_zh[#lightable_zh + 1] = def.description
			end
		end
	end
	-- 對象沒提到任何一種：是一般的生火，不必去找身邊有沒有火把
	local named = false
	for _, zh in ipairs(lightable_zh) do
		named = named or (target or ""):find(zh, 1, true) ~= nil
	end
	if not named then
		return nil
	end
	local pos = st.obj:get_pos()
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -2, -NEAR_M),
		vector.offset(pos, NEAR_M, 2, NEAR_M), { "group:lightable" })) do
		local d = vector.distance(pos, p)
		if (target or ""):find(core.registered_nodes[core.get_node(p).name].description, 1, true) and (not bd or d < bd) then
			best, bd = p, d
		end
	end
	return best
end
-- 身邊有沒有現成的火苗可以引：燒著的火，或點著的火把、油燈（lamp 群組）
local function flame_beside(st)
	return island_actors.fire_beside(st)
		or core.find_node_near(st.obj:get_pos(), NEAR_M, { "group:lamp" }) ~= nil
end
local function light_lamp(st, at)
	local def = lamp_def(at)
	local zh = def.description
	-- 點得了點不了、要多久：取火表（SPEC §3.5.1「取火」，跟生火同一個判斷）
	local ig, no_fire = island_items.can_kindle(st.held, flame_beside(st))
	if not ig then
		st.wake = zh .. "點不著：" .. no_fire
		st.act = { kind = "idle" }
		return
	end
	-- 要添油的（油燈）：燈裡沒有上次剩的油，就要身上有一份燈油
	local function oil_held(st2)
		for _, name in ipairs(def._oil or {}) do
			if island_actors.holds(st2, name) then
				return name
			end
		end
	end
	local needs_oil = def._oil and not island_nodes.lamp_has_fuel(at)
	if needs_oil and not oil_held(st) then
		st.wake = zh .. "裡沒有油，身上也沒有燈油"
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item, done = function(st2)
			local now = lamp_def(at)
			if not (now and (now.groups.lightable or 0) > 0) then
				st2.wake = zh .. "不在那裡了"
				return
			end
			if now._oil and not island_nodes.lamp_has_fuel(at) and not oil_held(st2) then
				st2.wake = "身上沒有燈油了"
				return
			end
			-- 身邊還有現成的火苗就是引火；沒有才用身上的東西試一次（器具照耗、成不成看天氣）
			if not flame_beside(st2) then
				local lit, why = island_actors.kindle(st2)
				if not lit then
					st2.wake = zh .. "沒點著：" .. why
					return
				end
			end
			if now._oil and not island_nodes.lamp_has_fuel(at) then
				island_actors.take_from_held(st2, oil_held(st2), 1)
			end
			island_nodes.light_lamp(at)
			st2.wake = "把" .. zh .. "點著了"
		end }
end

-- 身上的柴裡挑一根（SPEC §4.3 對象怎麼認）：指名了哪一種就用那一種（指名的身上沒有、或認不出是哪一種，就照實說，不拿別的頂替）；
-- 沒指名照柴表的順序。ok(f)＝這個動作用得上的那幾種（生火不認點不著的原木）。
-- 一次要用掉幾個照柴表的 per_fire（木炭一次放一把）；不夠一份的不算有。
-- 回傳 柴表的一筆；或 nil, 回報的話
local function pick_fuel(st, act, target, ok)
	local have, fuel_of, kinds, short = {}, {}, {}, {}
	for _, f in ipairs(island_items.FUEL) do
		kinds[#kinds + 1] = f.name
		local n = held_count(st, f.name)
		if n >= (f.per_fire or 1) then
			have[#have + 1], fuel_of[f.name] = f.name, f
		elseif n > 0 then
			short[#short + 1] = f
		end
	end
	local i, named = island_actors.pick_named(target or "", island_actors.entries_of(kinds), have,
		{ extra = island_actors.item_vocab() })
	if i then
		return fuel_of[have[i]]
	elseif named then
		local fit = island_actors.mentions(target or "", island_actors.entries_of(kinds), island_actors.item_vocab())
		for _, f in ipairs(short) do
			if fit[f.name] and fit[f.name].tier >= FIT_IN then
				return nil, (act == "add_fuel" and "身上的%s不夠添一次（一次要 %d 個）" or "身上的%s不夠生一堆火（一堆要 %d 個）")
					:format(short_zh(f.name), f.per_fire)
			end
		end
		return nil, island_actors.report(st, act, target, "身上沒有" .. named)
	end
	-- 對象欄寫了、卻不是柴（在場但不是這一類、或認不出的字）：照實講，不拿身上的柴頂替（SPEC §4.3 對象怎麼認）
	local said = island_actors.unresolved(st, act, target)
	if said then
		return nil, said
	end
	for _, name in ipairs(have) do
		if ok(fuel_of[name]) then
			return fuel_of[name]
		end
	end
	return nil, island_actors.report(st, act, target, "手邊沒有柴（" .. island_items.fuel_names("、", "或") .. "）")
end

-- 生火的地方現在有多濕（取火表 IGNITERS 的 p 用的三種天氣；SPEC §3.5.1「取火」）：
-- rain＝淋著雨；damp＝下著雨但頭上有遮蔽，或當天有雨；dry＝其餘
local function fire_weather(pos)
	if not island_weather then -- 天氣是選配的相依：沒有天氣的世界一律算乾
		return "dry"
	end
	local raining = island_weather.rain_rate() > 0
	if raining and not island_weather.sheltered(pos) then
		return "rain"
	end
	return (raining or island_weather.dry_days() == 0) and "damp" or "dry"
end

-- 這個人的固定數字（同一刻好幾個人各擲各的；亂數的種子用）
local function who_salt(st)
	local n = 0
	for _, b in ipairs({ tostring(st.id or st.name or ""):byte(1, -1) }) do
		n = (n * 31 + b) % 1000003
	end
	return n
end

-- 身邊有沒有燒著的火（引火用；「就在旁邊」，跟煮飯、烤東西同一個距離）
local function fire_beside(st)
	local pos = st.obj and st.obj:get_pos()
	return pos and at_hand(pos, FIRE) ~= nil or false
end

-- 點一次火（炭坑、窯、爐這些「要點得著」的地方共用；SPEC §3.5.1「對外的判斷」）：照取火表當下用得上的
-- 第一種法子試一次，跟 start_fire 同一套——器具試一次耗一次、成不成看天氣、火絨生著了才用掉。
-- 回傳 true；點不著回傳 false, 照實講的話
function island_actors.kindle(st)
	local ig, why = island_items.can_kindle(st.held, fire_beside(st))
	if not ig then
		return false, why
	end
	local wet = fire_weather(st.obj:get_pos())
	local lit = island_clock.rand(math.floor(island_clock.now()), who_salt(st)) < ig.p[wet]
	island_actors.wear_tool(st, ig.item and island_actors.entry_by_name(st, ig.item))
	if not lit then
		return false, wet == "rain" and ig.fail_rain or ig.fail
	end
	if ig.tinder then
		island_actors.take_from_held(st, island_items.tinder_held(st.held), 1)
	end
	return true
end

island_actors.fire_beside = fire_beside

-- 點身上的火繩，或點身邊擺著的火藥包、火藥桶、爆竹（SPEC §3.5.1「火藥與鳥槍」）。
-- 對象沒寫這些＝不是這條路，回傳 false，讓原本的生火接著做。
-- 認 island_items.POWDER_FIRE 那張表，不拿名字的一段去套
-- 火繩的物品 id 讀 POWDER_FIRE，不在這裡另寫一份名字
local MATCHCORD, MATCHCORD_LIT = island_items.POWDER_FIRE[1].items[1], island_items.POWDER_FIRE[1].items[2]

-- 點引信花的時間跟身邊有火時引火同一條：讀取火表，不另抄一份
local function fuse_mins()
	for _, ig in ipairs(island_items.IGNITERS) do
		if ig.near_fire then
			return ig.mins
		end
	end
end

-- 對象寫了 POWDER_FIRE 裡的哪幾列。寫了好幾樣＝回傳 nil, true（不隨便挑）
-- 認出叫法之後還剩字＝回傳 nil, false, true：沒點，也不改去生營火
-- 只認對象寫出那一樣的叫法：FIT_PART 會把「火」認成「火繩」裡的一段字，不能用
local function powder_named(target)
	target = target or ""
	if target == "" then
		return nil
	end
	local entries = {}
	for i, row in ipairs(island_items.POWDER_FIRE) do
		entries[i] = { key = i, names = row.names }
	end
	local fit = island_actors.mentions(target, entries, island_actors.item_vocab())
	local hits = {}
	for i, row in ipairs(island_items.POWDER_FIRE) do
		local f = fit[i]
		if f and f.tier >= island_actors.FIT_IN then
			hits[#hits + 1] = { row = row, name = f.name }
		end
	end
	if #hits == 0 then
		return nil
	end
	-- 叫法夾在另一句話裡（「枯枝，用火繩引火」「北邊的火藥包」）＝對象沒寫清楚，不能當成沒寫火藥
	local rest = target
	table.sort(hits, function(a, b)
		return #a.name > #b.name
	end)
	for _, h in ipairs(hits) do
		rest = rest:gsub(h.name:gsub("(%W)", "%%%1"), "")
	end
	rest = rest:gsub("[%s，,、。．；;：:]", "")
	if rest ~= "" then
		return nil, false, true
	end
	if #hits > 1 then
		return nil, true
	end
	return hits[1].row
end

function island_actors.try_powder_fire(st, target)
	local row, many, unclear = powder_named(target)
	if unclear then
		st.wake = "對象沒寫清楚，沒點"
		st.act = { kind = "idle" }
		return true
	end
	if many then
		st.wake = "對象寫了好幾樣，沒點"
		st.act = { kind = "idle" }
		return true
	end
	if not row then
		return false
	end
	local lighting_cord = row.kind == "cord"
	local blast_zh, blast_node = row.zh, row.node
	if lighting_cord then
		if island_actors.holds(st, MATCHCORD_LIT) and not island_actors.holds(st, MATCHCORD) then
			st.wake = "火繩已經點著了"
			st.act = { kind = "idle" }
			return true
		end
		if not island_actors.holds(st, MATCHCORD) then
			st.wake = "身上沒有火繩"
			st.act = { kind = "idle" }
			return true
		end
		-- 成不成走取火表（跟點火把同一套）
		local ig, no_fire = island_items.can_kindle(st.held, flame_beside(st))
		if not ig then
			st.wake = "火繩點不著：" .. no_fire
			st.act = { kind = "idle" }
			return true
		end
		st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item,
			done = function(st2)
				if not island_actors.holds(st2, MATCHCORD) then
					st2.wake = "身上沒有火繩了"
					return
				end
				if not flame_beside(st2) then
					local lit, why = island_actors.kindle(st2)
					if not lit then
						st2.wake = "火繩沒點著：" .. why
						return
					end
				end
				swap_held(st2, MATCHCORD, MATCHCORD_LIT)
				st2.wake = "把火繩點著了"
			end }
		return true
	end
	-- 點擺著的火藥包、火藥桶、爆竹：要身上有點著的火繩；沒點著＝照實講，什麼也不做
	if not island_actors.holds(st, MATCHCORD_LIT) then
		st.wake = "火繩沒點著"
		st.act = { kind = "idle" }
		return true
	end
	local pos = st.obj:get_pos()
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -2, -NEAR_M),
		vector.offset(pos, NEAR_M, 2, NEAR_M), { blast_node })) do
		local d = vector.distance(pos, p)
		if not bd or d < bd then
			best, bd = p, d
		end
	end
	if not best then
		st.wake = "身邊沒有" .. blast_zh
		st.act = { kind = "idle" }
		return true
	end
	local at, node = best, blast_node
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = fuse_mins() * 60, done = function(st2)
		if core.get_node(at).name ~= node then
			st2.wake = blast_zh .. "不在那裡了"
			return
		end
		-- 點著的火繩不扣。這一版 start_fire 做完＝引信燒完，沒有另外的倒數
		if not island_actors.holds(st2, MATCHCORD_LIT) then
			st2.wake = "火繩沒點著"
			return
		end
		local def = core.registered_nodes[node]
		core.remove_node(at)
		if def._bang then
			island_actors.see_lit(st2, blast_zh)
			island_actors.hear_bang(at, island_items.RANGED["island_items:matchlock"].hear_m, "一聲爆竹響", st2)
			if st2.act.kind ~= "down" and not st2.dead then
				st2.wake = "爆竹響了一聲"
			end
			return
		end
		island_actors.detonate(st2, at, def._blast_j)
		if st2.act.kind ~= "down" and not st2.dead then
			st2.wake = blast_zh .. "炸了"
		end
	end }
	return true
end

-- 點著的火繩淋到雨、頭上沒有遮蔽就滅，跟火把一樣（SPEC §3.5.1）。這一期不計它自己燒完
function island_actors.douse_held_matchcord(st, pos)
	if not island_weather or not island_nodes.LAMP then
		return
	end
	if island_weather.rain_rate() < island_nodes.LAMP.douse_mm_h or island_weather.sheltered(pos) then
		return
	end
	while island_actors.holds(st, MATCHCORD_LIT) do
		swap_held(st, MATCHCORD_LIT, MATCHCORD)
	end
end

-- 掉在地上、人死了掉在地上的點著的火繩：淋雨沒遮蔽就滅。放在容器裡的不是地上的東西，不算淋到
function island_actors.douse_dropped_matchcord()
	if not island_weather or not island_nodes.LAMP then
		return
	end
	if island_weather.rain_rate() < island_nodes.LAMP.douse_mm_h then
		return
	end
	for _, ent in pairs(core.luaentities) do
		if ent.name == "__builtin:item" and ent.itemstring and ent.itemstring ~= "" then
			local name, count, used, hw = island_items.parse_stack(ent.itemstring)
			local pos = name == MATCHCORD_LIT and ent.object:get_pos()
			if pos and not island_weather.sheltered(pos) then
				ent.object:remove()
				island_items.drop(pos, MATCHCORD, count or 1, used, hw)
			end
		end
	end
end

-- 生火（SPEC §4.3 生火/煮食）：永遠是生一堆新的火；身邊有燒著的火＝拿它引火，沒有就要身上有取火的東西。
-- 往燒著的火裡加柴是另一個動作（do_add_fuel）。誰點得了火、缺什麼：island_items 的取火表與
-- igniters_for／kindle_lack（炭坑、窯共用同一套，SPEC §3.5.1「對外的判斷」）
function island_actors.do_start_fire(st, target)
	-- 身邊有堆好的柴堆、窯：火生在那裡，燒的是它自己的柴（SPEC §4.5「黏土、陶與燒製」）
	if island_firing.start_fire(st, target) then
		return
	end
	-- 對象寫了身邊擺著的火把、油燈：點的是它（SPEC §3.5.1 照明）
	local lamp = lightable_named(st, target)
	if lamp then
		light_lamp(st, lamp)
		return
	end
	-- 對象寫「火繩」＝點身上的火繩；寫「火藥包」「火藥桶」「爆竹」「煙火」＝點身邊擺著的那一樣
	-- （SPEC §3.5.1「火藥與鳥槍」）。要趕在挑柴之前，不然會被當成不是柴
	if island_actors.try_powder_fire(st, target) then
		return
	end
	local ready, lacking = island_items.igniters_for(st.held, fire_beside(st))
	-- 對象寫了哪一種取火的東西就用那一種；沒寫（或寫的那一種用不上）照表的順序
	local ig = ready[1]
	do
		local items, of = {}, {}
		for _, r in ipairs(ready) do
			if r.item then
				items[#items + 1], of[r.item] = r.item, r
			end
		end
		local i = island_actors.pick_named(target or "", island_actors.entries_of(items), items,
			{ extra = island_actors.item_vocab() })
		ig = i and of[items[i]] or ig
	end
	local lack = island_items.kindle_lack(st.held, ig, lacking)
	if lack then
		st.wake = lack
		st.act = { kind = "idle" }
		return
	end
	local pos = st.obj and st.obj:get_pos()
	-- 對象寫了灶、身邊的灶卻都已經燒著：照實講，不另生一堆（灶的叫法看方塊資料的 description）
	-- 「身邊」＝就在旁邊（NEAR_M，跟火生在灶裡的判斷同一把尺）
	if pos and not at_hand(pos, HEARTH) then
		for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -NEAR_M, -NEAR_M),
			vector.offset(pos, NEAR_M, NEAR_M, NEAR_M), { "group:fire" }) or {}) do
			local ldef = core.registered_nodes[core.get_node(p).name]
			if vector.distance(pos, p) < NEAR_M and ldef and ldef._unlit and (target or ""):find(ldef.description, 1, true) then
				st.wake = ("這%s%s已經燒著火了"):format(ldef._measure or "個", ldef.description)
				st.act = { kind = "idle" }
				return
			end
		end
	end
	local fuel, why = pick_fuel(st, "start_fire", target, function(f) return f.kindle ~= false end)
	if fuel and fuel.kindle == false then
		why = "整根" .. short_zh(fuel.name) .. "點不著火"
		fuel = nil
	end
	if not fuel then
		st.wake = why
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item, done = function(st2)
		local pos = st2.obj:get_pos()
		-- 身邊（就在旁邊）有還沒生火的灶：火生在灶裡；沒有才在旁邊的空地上生一堆
		local at = at_hand(pos, HEARTH)
		local fire = at and core.registered_nodes[core.get_node(at).name]._lit
		if not at then
			-- 身邊四格裡找一格「空的、底下有地」的放火堆。腳的高度常常剛好落在兩格交界，
			-- 只看四捨五入的那一格會時有時無（平地上也回報「沒地方生火」）
			for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }) do
				for _, dy in ipairs({ 0.3, 1.3, -0.7 }) do
					local p = vector.round(vector.offset(pos, d[1], dy, d[2]))
					local below = core.registered_nodes[core.get_node(vector.offset(p, 0, -1, 0)).name]
					if not at and core.get_node(p).name == "air" and below and below.walkable then
						at = p
					end
				end
			end
			at = at or vector.round(pos)
			fire = core.get_node(at).name == "air" and "island_nodes:campfire" or nil
		end
		local tool = ig.item and island_actors.entry_by_name(st2, ig.item)
		local tinder = ig.tinder and island_items.tinder_held(st2.held)
		-- 做的這段時間裡東西可能被放下、火可能熄了：做完那一刻這個法子還用不用得上
		local still = false
		for _, r in ipairs(island_items.igniters_for(st2.held, fire_beside(st2))) do
			still = still or r == ig
		end
		-- 成不成：看當下的天氣，擲一次固定種子的亂數（世界時鐘的秒數＋這個人；不做個人熟練度）
		local wet = fire_weather(pos)
		local lit = island_clock.rand(math.floor(island_clock.now()), who_salt(st2)) < ig.p[wet]
		if fire and not still then
			st2.wake = ig.gone or (short_zh(ig.item) .. "不在手上了，生不了火")
		elseif fire and ig.tinder and not tinder then
			st2.wake = "手邊沒有火絨了"
		elseif fire and held_count(st2, fuel.name) < (fuel.per_fire or 1) then
			st2.wake = "手邊沒有柴了"
		elseif fire and not lit then
			-- 沒生起來：工夫照花、取火的器具照耗，柴和火絨還在
			st2.wake = wet == "rain" and ig.fail_rain or ig.fail
			island_actors.wear_tool(st2, tool)
		elseif fire then
			island_actors.take_from_held(st2, fuel.name, fuel.per_fire or 1)
			if tinder then
				island_actors.take_from_held(st2, tinder, 1)
			end
			island_actors.wear_tool(st2, tool) -- 試一次算用一次；這一次生著了才壞也算生起來
			core.set_node(at, { name = fire })
			-- 燒多久＝那種火燒一根完好的柴的時間（灶比露天的火堆久）× 這根柴還剩幾成；
			-- 用的是哪種柴記在火上，熄的時候才算得出還剩多少、留下什麼
			island_nodes.light_fire(at, core.registered_nodes[fire]._burn_s * fuel.frac, fuel.frac, fuel.name)
			local in_stove = fire ~= "island_nodes:campfire"
			st2.wake = in_stove and "灶裡的火生起來了" or "火生起來了"
			island_actors.remember(st2, in_stove and "我在灶裡生了火" or "我生了一堆火")
		else
			st2.wake = "這裡沒地方生火"
		end
	end }
end

-- ------------------------------------------------------------------
-- 撲滅（SPEC §4.3）：身上有水就潑水，沒有水就拿枝柴或布拍打。數字的單位寫在旁邊
-- ------------------------------------------------------------------
local PUT_OUT = {
	reach_m = NEAR_M,  -- 搆得到多遠的火（公尺；跟「就在旁邊」同一把尺）
	splash_s = 5,      -- 潑一次水多久（模擬秒）【假設】
	cells_per_l = 1,   -- 一公升水澆熄幾格延燒的火（一格＝一平方公尺）【假設】
	campfire_l = 1,    -- 澆熄一堆營火、灶裡的火至少要幾公升【假設】
	beat_s = 10,       -- 拍熄一格多久（模擬秒）【假設】
	beat_max = 6,      -- 一次最多拍幾格（約一分鐘），之後停下來重新看【假設】
}
island_actors.PUT_OUT = PUT_OUT

local function flames_at_hand(pos)
	return island_fire and island_fire.near(vector.offset(pos, 0, 0.8, 0), PUT_OUT.reach_m) or {}
end

local function fire_left(pos)
	return (#flames_at_hand(pos) > 0 or at_hand(pos, FIRE)) and "旁邊還有火在燒" or "身邊的火都熄了"
end

function island_actors.do_put_out(st, target)
	local pos = st.obj:get_pos()
	local flames = flames_at_hand(pos)
	if #flames == 0 and not at_hand(pos, FIRE) then
		st.wake = "身邊沒有燒著的火"
		st.act = { kind = "idle" }
		return
	end
	-- 對象欄寫了、卻不是裝水的容器或拍火的東西：照實講，不拿別的頂替（SPEC §4.3 對象怎麼認）
	if refused(st, "put_out", target) then
		return
	end
	if island_actors.held_water(st, target) then
		st.act = { kind = "busy", effort = island_actors.EFFORT.put_out, fights_fire = true, left = PUT_OUT.splash_s, done = function(st2)
			local c, name = island_actors.held_water(st2, target)
			if not c then
				st2.wake = "身上沒有水了"
				return
			end
			local w = island_items.WATER_ITEM[name]
			local l = c.step_l or c.water_l
			swap_held(st2, name, island_items.water_item(c, w.n - 1, w.boiled))
			local p2 = st2.obj:get_pos()
			local n, want = 0, math.max(1, math.floor(l * PUT_OUT.cells_per_l + 0.5))
			for _, hit in ipairs(flames_at_hand(p2)) do
				if n < want and island_fire.put_out(hit.cell) then
					n = n + 1
				end
			end
			local short = c.short or c.zh
			local rest = w.n - 1 > 0 and (short .. "裡還有 " .. island_items.fmt_l((w.n - 1) * c.step_l) .. " 公升")
				or (short .. "空了")
			local camp = n == 0 and at_hand(p2, FIRE)
			if camp and l >= PUT_OUT.campfire_l then
				-- 一堆顧著的火（營火、灶裡的火）：跟被雨澆熄一樣，沒燒完的柴留在原地
				island_nodes.fire_out(camp, true)
				st2.wake = ("把%s裡的水潑在火上，火熄了；%s；%s"):format(short, fire_left(p2), rest)
			elseif n > 0 then
				st2.wake = ("把%s裡的水潑在火上，澆熄了 %d 處；%s；%s"):format(short, n, fire_left(p2), rest)
			else
				st2.wake = ("把%s裡的水潑了出去，沒潑到火；%s"):format(short, rest)
			end
		end }
		return
	end
	local tool = island_actors.entry_by_group(st, "beater")
	if not tool then
		st.wake = "身上沒有水，也沒有能拿來拍火的東西（枝柴、布）"
		st.act = { kind = "idle" }
		return
	end
	if #flames == 0 then
		st.wake = "身上沒有水；一堆燒著的柴拍不熄"
		st.act = { kind = "idle" }
		return
	end
	local rounds = math.min(PUT_OUT.beat_max, #flames)
	st.act = { kind = "busy", effort = island_actors.EFFORT.put_out, fights_fire = true, left = PUT_OUT.beat_s * rounds, hand = tool.name, done = function(st2)
		local p2 = st2.obj:get_pos()
		local F, ros_max = island_fire.model.FUELS, island_fire.model.CFG.beat_ros_max
		local n, fierce, other = 0, 0, nil
		for _, hit in ipairs(flames_at_hand(p2)) do
			local f = F[hit.cell.f]
			if not f.beat then
				other = other or f.zh
			elseif hit.cell.ros > ros_max then
				fierce = fierce + 1
			elseif n < rounds and island_fire.put_out(hit.cell) then
				n = n + 1
			end
		end
		local tool_zh = island_actors.item_zh(tool.name)
		if n > 0 then
			st2.wake = ("用%s拍熄了 %d 處火；%s"):format(tool_zh, n, fire_left(p2))
		elseif fierce > 0 then
			st2.wake = "火燒得太猛，火焰比人高，用" .. tool_zh .. "拍不熄"
		elseif other then
			st2.wake = "燒著的是" .. other .. "，用" .. tool_zh .. "拍不熄"
		else
			st2.wake = "身邊的火已經熄了"
		end
	end }
end

-- 火不在身邊：看得到、記得的火就先走過去，到了火邊再做 redo（SPEC §4.3 生火/添柴、「自動走過去」）。
-- 記得的、遠處的火光和煙：走一段就再 redo 一次（近了看得出是一堆火才走到火邊）。看不到也不記得回傳 false
local function go_to_fire(st, pos, redo)
	local where = island_actors.known_spot(st, pos, "fire")
	if not where then
		return false
	end
	island_actors.go_known(st, pos, where, FIRE, "火", { kind = "busy", effort = island_actors.EFFORT.wait, left = 0, done = redo }, redo)
	return true
end

-- 添柴（SPEC §3.5.1 添柴、§4.3 添柴）：把身上的一根柴添進身邊燒著的火，不用火石。
-- 對象寫了方位＝那一邊最近的那一堆；沒寫＝最近的那一堆。火不在身邊、看得到＝先走過去；看不到＝照實講，不替他生火
function island_actors.do_add_fuel(st, target)
	local fuel, why = pick_fuel(st, "add_fuel", target, function() return true end)
	if not fuel then
		st.wake = why
		st.act = { kind = "idle" }
		return
	end
	local pos = st.obj:get_pos()
	local dir = island_actors.dir_of(target)
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -NEAR_M, -NEAR_M),
		vector.offset(pos, NEAR_M, NEAR_M, NEAR_M), { "group:fire" })) do
		local d = vector.distance(pos, p)
		local side = not dir or ((p.x - pos.x) * dir[1] + (p.z - pos.z) * dir[2] > 0)
		-- 自己帶柴、點了就燒一整輪的火（窯、堆燒的柴堆：方塊上沒寫一根柴燒多久）添不了柴
		local addable = core.registered_nodes[core.get_node(p).name]._burn_s
		if addable and d < NEAR_M and side and (not bd or d < bd) then
			best, bd = p, d
		end
	end
	if not best then
		if dir and at_hand(pos, FIRE) then
			st.wake = "那一邊沒有燒著的火"
			st.act = { kind = "idle" }
		elseif not go_to_fire(st, pos, function(st2) island_actors.do_add_fuel(st2, target) end) then
			st.wake = "附近沒有燒著的火"
			st.act = { kind = "idle" }
		end
		return
	end
	local at = best
	local function refused(why2, f)
		return why2 == "full" and ("火上的柴已經堆滿了，放不下這根" .. short_zh(f.name))
			or ("火不夠大，整根" .. short_zh(f.name) .. "燒不起來")
	end
	local no = island_nodes.cannot_add(at, fuel)
	if no then
		st.wake = refused(no, fuel)
		st.act = { kind = "idle" }
		return
	end
	-- 熄了會變回爐子的（_unlit，灶）＝生在爐裡的火；不比名字
	local where = core.registered_nodes[core.get_node(at).name]._unlit and "灶裡的火" or "火裡"
	st.act = { kind = "busy", effort = island_actors.EFFORT.add_fuel, left = ADD_FUEL_S, hand = fuel.name, done = function(st2)
		if not island_core.fires.is_fire(core.get_node(at).name) then
			st2.wake = "火已經熄了，柴沒添進去"
		elseif held_count(st2, fuel.name) < (fuel.per_fire or 1) then
			st2.wake = "手邊沒有柴了"
		else
			local no2 = island_nodes.add_fuel(at, fuel)
			if no2 then
				st2.wake = refused(no2, fuel)
			else
				island_actors.take_from_held(st2, fuel.name, fuel.per_fire or 1)
				st2.wake = ("把%s添進了%s，%s"):format(short_zh(fuel.name), where, island_nodes.fire_size_zh(at))
				island_actors.remember(st2, "我往火裡添了柴")
			end
		end
	end }
end

-- 煮飯：鍋（容器表上 on_fire 的那一種）裡要有水，一斤米要 COOK_WATER_L 公升（SPEC §4.3 煮飯）
function island_actors.do_cook(st, target)
	local pos = st.obj:get_pos()
	-- 對象欄寫了、卻不是米或鍋：照實講，不拿身上的米來煮
	if not next(island_actors.mentions(target or "", island_actors.entries_of(island_actors.COOK_USES), island_actors.item_vocab()))
		and refused(st, "cook_rice", target) then
		return
	end
	local function is_pot(c)
		return c.on_fire
	end
	-- 沒鍋、沒米、鍋裡沒水先講：不白走一趟火邊
	local pot, pot_name = island_actors.held_water(st, nil, is_pot)
	local empty_pot = island_actors.held_fillable(st, nil, is_pot)
	local said
	if not pot and not empty_pot then
		said = island_actors.report(st, "cook_rice", target, "沒有鍋")
	elseif not island_actors.holds(st, "island_items:rice") then
		said = island_actors.report(st, "cook_rice", target, "沒有米")
	elseif not pot then
		said = "鍋裡沒有水，沒煮"
	elseif island_items.WATER_ITEM[pot_name].l < island_items.COOK_WATER_L - 1e-9 then
		said = ("鍋裡的水不夠煮一斤米（要 %s 公升），沒煮"):format(island_items.fmt_l(island_items.COOK_WATER_L))
	end
	if said then
		st.wake = said
		st.act = { kind = "idle" }
		return
	end
	if not at_hand(pos, FIRE) then
		if not go_to_fire(st, pos, function(st2) island_actors.do_cook(st2, target) end) then
			st.wake = "附近沒有燒著的火"
			st.act = { kind = "idle" }
		end
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.cook_rice, left = COOK_S, hand = pot.empty, done = function(st2)
		-- 煮的這段時間裡鍋可能被放下、水可能灑了：做完那一刻再看一次
		local _, now_name = island_actors.held_water(st2, nil, is_pot)
		local w = now_name and island_items.WATER_ITEM[now_name]
		if not w or w.l < island_items.COOK_WATER_L - 1e-9 then
			st2.wake = island_actors.held_fillable(st2, nil, is_pot) and "鍋裡的水沒了，沒煮成" or "鍋不在手上了，沒煮成"
			return
		end
		if not island_actors.take_from_held(st2, "island_items:rice", 1) then
			st2.wake = "米不在手上了，沒煮成"
			return
		end
		-- 煮一鍋算用一次；這一鍋煮好了才壞。水煮進飯裡、煮乾了：鍋空了（還是那一口鍋，磨損跟著走）
		if not island_actors.wear_tool(st2, island_actors.entry_by_name(st2, now_name)) then
			swap(st2, now_name, w.c.empty)
		end
		-- 水少是飯、水多是粥（island_items.COOK_RICE）；一斤糙米約 2,100 大卡，煮成什麼總熱量都一樣
		local r = island_items.cook_result(w.l)
		island_actors.add_to_held(st2, r.product, r.n)
		if r.min_l > island_items.COOK_WATER_L then
			st2.wake = ("鍋裡的水多，煮出來是%s：%d %s；鍋空了"):format(r.zh, r.n, r.unit)
		else
			st2.wake = "飯煮好了，鍋裡的水煮乾了"
		end
		island_actors.remember(st2, "我煮了一鍋" .. r.zh)
	end }
end

-- 加工（SPEC §4.3.1、D30）：查封閉配方表（做法全部公開在通則）；對不上配方＝白忙一場，花時間、什麼也沒做出來。
-- 就地砌的東西（配方 in_place）：腳邊（就在旁邊，NEAR_M）地上的材料也算數。
-- 一擔土 20 公斤、人最多背體重的一半：兩擔以上的土不可能全拿在手上

-- 腳邊地上的某一種東西：總數、每一堆 { 實體, 個數 }
local function ground_stacks(pos, itemname)
	local total, stacks = 0, {}
	for _, o in ipairs(island_actors.objects_at_hand(pos)) do
		local le = o:get_luaentity()
		local iname, cnt = nil, nil
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			iname, cnt = island_items.parse_stack(le.itemstring)
		end
		if iname == itemname then
			total = total + cnt
			stacks[#stacks + 1] = { le, cnt }
		end
	end
	return total, stacks
end

-- 材料夠不夠（with_ground＝腳邊地上的也算）
local function has_material(st, itemname, count, with_ground)
	local n = held_count(st, itemname)
	if n < count and with_ground then
		n = n + ground_stacks(st.obj:get_pos(), itemname)
	end
	return n >= count
end

-- 用掉材料：先用手上的，不夠再用腳邊地上的
local function use_material(st, itemname, count, with_ground)
	local from_hand = math.min(count, held_count(st, itemname))
	if from_hand > 0 then
		island_actors.take_from_held(st, itemname, from_hand)
	end
	local need = count - from_hand
	if need > 0 and with_ground then
		local _, stacks = ground_stacks(st.obj:get_pos(), itemname)
		for _, s in ipairs(stacks) do
			local take = math.min(need, s[2])
			if take >= s[2] then
				s[1].object:remove()
			else
				s[1]:set_item(itemname .. " " .. (s[2] - take))
			end
			need = need - take
			if need <= 0 then
				break
			end
		end
	end
end

island_actors.has_material, island_actors.use_material = has_material, use_material

local place_cell -- 定義在下面「建造」一節；就地砌的配方也用同一套落點規則

-- 認成品（SPEC §4.3.1「成品和材料分開認」）
local UTF8_CHAR = "[\1-\127\194-\244][\128-\191]*"
local CRAFT_USING = { ["用"] = true, ["拿"] = true } -- 後面接的是材料
local CRAFT_VERBS = {} -- 材料那一段到這些字為止（「用纖維搓繩」＝材料是纖維、要做的是繩）
for _, ch in ipairs({ "做", "製", "編", "搓", "削", "打", "綁", "烤", "舂", "磨", "蓋", "紮", "成", "砍", "鑿", "敲", "搭", "燒", "悶",
	"：", ":", "，", ",", "；", ";", "。" }) do
	CRAFT_VERBS[ch] = true
end
local CRAFT_MAKE = { "做", "製" } -- 這兩個字後面寫的東西＝要做的東西

local function without_materials(text)
	local out, skipping = {}, false
	for ch in text:gmatch(UTF8_CHAR) do
		if CRAFT_USING[ch] then
			skipping = true
		elseif not skipping or CRAFT_VERBS[ch] then
			skipping = false
			out[#out + 1] = ch
		end
	end
	return table.concat(out)
end

-- 配方的叫法＝配方名稱、平常的叫法、成品的名字
local recipe_entry_list, recipe_related
table.insert(island_items.on_recipes_changed, function()
	recipe_entry_list = nil
end)
local function recipe_entries()
	if recipe_entry_list then
		return recipe_entry_list, recipe_related
	end
	recipe_entry_list, recipe_related = {}, {}
	local tool_groups = {}
	for i, r in ipairs(island_items.RECIPES) do
		-- 沒有固定成品的做法（開爐、重打）只有配方自己的叫法
		local names = r.product and { r.zh, island_actors.item_zh(r.product), short_zh(r.product) } or { r.zh }
		for _, a in ipairs(r.also or {}) do
			names[#names + 1] = a
		end
		recipe_entry_list[i] = { key = i, names = names }
		if r.product then
			recipe_related[r.product] = true
		end
		for iname in pairs(r.ingredients) do
			recipe_related[iname] = true
		end
		for _, t in ipairs(island_items.recipe_tools(r)) do
			if t.item then
				recipe_related[t.item] = true
			else
				tool_groups[t.group] = true
			end
		end
	end
	for name, def in pairs(core.registered_items) do
		for g in pairs(tool_groups) do
			if def.groups and (def.groups[g] or 0) > 0 then
				recipe_related[name] = true
			end
		end
	end
	return recipe_entry_list, recipe_related
end

-- 對象文字指的是哪一條配方：配方｜false＝寫了要做的東西但沒有做法（試做）｜nil＝一樣東西都認不出來
local function craft_recipe(text)
	local entries, related = recipe_entries()
	local items = island_actors.item_entries()
	local plain = without_materials(text)
	local part = plain
	for _, w in ipairs(CRAFT_MAKE) do
		local p, last = 0, nil
		while true do
			p = plain:find(w, p + 1, true)
			if not p then
				break
			end
			last = p
		end
		local rest = last and plain:sub(last + #w)
		if rest and rest ~= "" and (next(island_actors.mentions(rest, entries, island_actors.item_vocab()))
			or next(island_actors.mentions(rest, items))) then
			part = rest
		end
	end
	-- 最先出現的配方名稱（「石斧：綁上木柄」＝石斧，不是木柄）；同一個位置取長的
	local fit = island_actors.mentions(part, entries, island_actors.item_vocab())
	local best, bf
	for i, r in ipairs(island_items.RECIPES) do
		local f = fit[i]
		if f and f.tier >= FIT_IN and (not bf or f.tier > bf.tier
			or (f.tier == bf.tier and (f.pos < bf.pos or (f.pos == bf.pos and f.len > bf.len)))) then
			best, bf = r, f
		end
	end
	if best then
		return best
	end
	-- 寫的是跟任何配方都無關的東西（不是哪條配方的成品、材料、工具）＝要做的東西沒有做法
	for key, f in pairs(island_actors.mentions(part, items)) do
		if f.tier >= FIT_IN and not related[key] then
			return false
		end
	end
	-- 成品沒寫，但把某一條配方的材料全部點到了（「把竹竿削尖」）
	local named = island_actors.mentions(text, items)
	for _, r in ipairs(island_items.RECIPES) do
		local all = next(r.ingredients) ~= nil -- 不用材料的做法（開爐）不能這樣認：什麼都沒點到也算「全部點到」
		for iname in pairs(r.ingredients) do
			if not (named[iname] and named[iname].tier >= FIT_IN) then
				all = false
				break
			end
		end
		if all then
			return r
		end
	end
	if next(named) then
		return false
	end
	return nil
end

island_actors.craft_recipe = craft_recipe

-- 這條配方要的每一件工具在 who 身上的那一筆（照配方寫的順序）；少任何一件＝nil
function island_actors.recipe_tool_entries(who, recipe)
	local out = {}
	for _, t in ipairs(island_items.recipe_tools(recipe)) do
		-- 換柄：要換柄的那一件不能同時拿來削柄（keep_wear）
		local e = t.item and island_actors.entry_by_name(who, t.item) or (t.group and island_actors.held_entry(who, function(name)
			local def = core.registered_craftitems[name]
			return name ~= recipe.keep_wear and def and def.groups and (def.groups[t.group] or 0) > 0
		end))
		if not e then
			return nil
		end
		out[#out + 1] = e
	end
	return out
end

island_actors.CRAFT_SPECIAL = {} -- 配方的 special 欄 → fn(st, recipe, target, reason)（smelt.lua 填）

function island_actors.do_craft(st, target, reason)
	-- 對象欄一樣東西都認不出來才看理由欄
	local recipe = craft_recipe(target or "")
	if recipe == nil then
		recipe = craft_recipe(reason or "")
	end
	if not recipe then
		-- 試做：世界不解釋，只給外觀級結果（探索的成本是時間）
		st.act = { kind = "busy", effort = island_actors.EFFORT.craft, left = CRAFT_FAIL_S, done_wake = "弄了半天，不成個樣子" }
		return
	end
	-- 結果不是「材料換成固定的成品」的做法（開爐、重打）：各有自己的規則（smelt.lua）
	if recipe.special then
		return island_actors.CRAFT_SPECIAL[recipe.special](st, recipe, target, reason)
	end
	-- 燒炭：一種木頭一條、同名。對象或理由寫了用哪一種木頭（「用竹竿燒炭」）就用那一條
	local picked -- 指名了用哪一種木頭：材料不夠就照實講缺什麼，不換成別種木頭
	if recipe.pit then
		local named = island_actors.mentions((target or "") .. " " .. (reason or ""), island_actors.item_entries())
		for _, r in ipairs(island_items.RECIPES) do
			local wood = r.pit and r.zh == recipe.zh and island_items.CHARCOAL.load_by_id(r.pit).item
			if wood and named[wood] and named[wood].tier >= FIT_IN then
				recipe, picked = r, true
				break
			end
		end
	end
	-- 同名的配方（燒開水：鍋裡有幾公升各一條）：挑身上材料湊得齊的那一條
	local function has_all(r)
		for iname, cnt in pairs(r.ingredients) do
			if not has_material(st, iname, cnt, r.in_place or r.pit or r.ground) then
				return false
			end
		end
		return true
	end
	if not picked and not has_all(recipe) then
		for _, r in ipairs(island_items.RECIPES) do
			if (r.zh == recipe.zh or (r.product and r.product == recipe.product)) and has_all(r) then
				recipe = r
				break
			end
		end
	end
	-- 燒炭要在挖好的空炭坑旁邊：先看身邊的坑，再看材料——坑已經蓋上土在悶燒，
	-- 材料自然早就堆進去了，講「缺原木」「缺土堆」是答非所問（SPEC §3.5.3「燒炭」第 2 步）
	local pit
	if recipe.pit then
		local pos = st.obj:get_pos()
		local PIT = island_items.CHARCOAL
		pit = core.find_node_near(pos, PIT.reach_m, { PIT.pit })
		if not pit then
			st.wake = core.find_node_near(pos, PIT.reach_m, { PIT.pit_lit }) and "身邊的炭坑已經蓋上土在悶燒了"
				or "身邊沒有挖好的炭坑"
			st.act = { kind = "idle" }
			return
		end
	end
	for iname, cnt in pairs(recipe.ingredients) do
		if not has_material(st, iname, cnt, recipe.in_place or recipe.pit or recipe.ground) then
			-- 材料是「裝著水的容器」時講清楚缺的是水，不然身上明明有空鍋卻說缺鐵鍋
			local w = island_items.WATER_ITEM[iname]
			st.wake = "材料不夠，缺" .. (w and ("裝著水的" .. w.c.zh) or island_actors.item_zh(iname):gsub("（.*）", ""))
			for _, bn in ipairs(w and w.boiled == false and w.c.boiled or {}) do
				if island_actors.holds(st, bn) then
					st.wake = w.c.zh .. "裡的水已經燒開過了"
				end
			end
			st.act = { kind = "idle" }
			return
		end
	end
	-- 配方要的工具（可以不只一件：打鐵要鎚、夾、風箱）現在是不是都在手上
	-- （做完那一刻再找一次：做的這段時間裡可能被用壞、被放下）。少一件＝nil
	local start_tools = island_actors.recipe_tool_entries(st, recipe)
	if not start_tools then
		st.wake = "沒有趁手的工具，做不了"
		st.act = { kind = "idle" }
		return
	end
	-- 第一個場所先看（SPEC §4.3.1「兩個場所條件」：沒有火講的是火，走到火邊才輪到第二個）
	if recipe.near_node and not at_hand(st.obj:get_pos(), { [recipe.near_node] = true }) then
		-- 場所是火邊、看得到火：材料工具都齊了，先走到火邊再做（SPEC §4.3.1）
		local walking = FIRE[recipe.near_node]
			and go_to_fire(st, st.obj:get_pos(), function(st2)
				island_actors.do_craft(st2, target, reason)
			end)
		if not walking then
			st.wake = "這裡做不了——" .. (recipe.near_zh or "少了合適的場所")
			st.act = { kind = "idle" }
		end
		return
	end
	-- 第二個場所（打鐵：鍛爐之外還要石砧；煎鹽：火邊之外身邊還要有海水）。
	-- 不自己走過去：兩個場所都要在身邊，世界不替人挑地方
	if recipe.near_also and not at_hand(st.obj:get_pos(), { [recipe.near_also] = true }) then
		st.wake = "這裡做不了——" .. (recipe.near_also_zh or "少了合適的場所")
		st.act = { kind = "idle" }
		return
	end
	-- 就地砌的（土牆、夯土牆、石砌牆、灶）：做完直接立在那一格，不經過手上
	local cell
	if recipe.in_place then
		local why
		cell, why = place_cell(st, target, reason, recipe.product)
		if not cell then
			st.wake = why
			st.act = { kind = "idle" }
			return
		end
	end
	-- 燒炭：要點得著火（取火表的任何一種法子，SPEC §3.5.1「取火」）；坑在上面材料之前就找好了
	local C = island_items.CHARCOAL
	if pit then
		local _, no_fire = island_items.can_kindle(st.held, fire_beside(st))
		if no_fire then
			st.wake = "炭坑點不著：" .. no_fire
			st.act = { kind = "idle" }
			return
		end
	end
	-- 堆好就點著的（石灰堆）：要點得著火，跟炭坑同一個判斷；kindle_zh＝回報裡怎麼叫它
	if recipe.kindle_zh then
		local _, no_fire = island_items.can_kindle(st.held, fire_beside(st))
		if no_fire then
			st.wake = recipe.kindle_zh .. "點不著：" .. no_fire
			st.act = { kind = "idle" }
			return
		end
	end
	-- 用石器做要幾倍的時間（SPEC §4.6）；照開工那一刻手上的工具算
	local first_tool = start_tools[1]
	local mins = recipe.mins * (first_tool and island_items.work_x(first_tool.name) or 1)
	st.act = { kind = "busy", effort = recipe.effort or island_actors.EFFORT.craft, left = mins * 60,
		hand = recipe.tool or (first_tool and first_tool.name) or next(recipe.ingredients), done = function(st2)
		if pit then
			-- 做的這段時間裡坑被占了、材料被人拿走了、火石不見了：沒做成，材料不扣
			if core.get_node(pit).name ~= C.pit then
				st2.wake = "那個炭坑已經不是空的了"
				return
			end
			for iname, cnt in pairs(recipe.ingredients) do
				if not has_material(st2, iname, cnt, true) then
					st2.wake = "材料不見了，沒做成"
					return
				end
			end
			-- 沒點著：木頭和土都還在，取火的器具照耗
			local lit, no_fire = island_actors.kindle(st2)
			if not lit then
				st2.wake = "炭坑沒點著：" .. no_fire
				return
			end
			for iname, cnt in pairs(recipe.ingredients) do
				use_material(st2, iname, cnt, true)
			end
			-- 點火的時刻、裝的是哪一種木頭、這一坑的種子記在坑上；之後誰來看、誰來開都照這幾個數算
			local now = island_clock.now()
			core.set_node(pit, { name = C.pit_lit })
			local meta = core.get_meta(pit)
			meta:set_float("start_s", now)
			meta:set_string("load", recipe.pit)
			meta:set_int("seed", C.seed_of(pit, now))
			st2.wake = "木頭堆進炭坑、點著了火，蓋上了土"
			island_actors.remember(st2, "我在炭坑裡燒炭")
			island_actors.log_event(st2, "燒炭（" .. recipe.pit .. "）")
			return
		end
		if cell and core.get_node(cell).name ~= "air" then
			-- 做的這段時間裡，那一格被占了：沒做成，材料不扣
			st2.wake = "那裡已經有東西了，擺不下"
			return
		end
		if cell or recipe.ground then
			-- 地上的材料這段時間裡可能被人拿走：沒做成，材料不扣
			for iname, cnt in pairs(recipe.ingredients) do
				if not has_material(st2, iname, cnt, true) then
					st2.wake = "材料不見了，沒做成"
					return
				end
			end
		end
		local tools = island_actors.recipe_tool_entries(st2, recipe)
		if not tools then
			st2.wake = "工具不在手上了，沒做成"
			return
		end
		-- 沒點著：材料都還在，取火的器具照耗（island_actors.kindle）
		if recipe.kindle_zh then
			local lit, no_fire = island_actors.kindle(st2)
			if not lit then
				st2.wake = recipe.kindle_zh .. "沒點著：" .. no_fire
				return
			end
		end
		-- 燒開水這類「同一個容器換個樣子」的配方：還是那一件，磨損跟著走（SPEC §4.6），不當成用掉一件、新做一件
		local wp, same = island_items.WATER_ITEM[recipe.product], nil
		for iname in pairs(recipe.ingredients) do
			local wi = island_items.WATER_ITEM[iname]
			same = same or (wp and wi and wi.c == wp.c and iname)
		end
		-- 換柄（keep_wear＝鐵頭或還裝著柄的那件工具）：成品接著記那一件用掉多少，鐵頭的新舊不歸零；
		-- 柄的新舊＝裝上去的那支木柄（身上最新的那一支）；拆下來的舊柄帶著它的幾成留在身上（SPEC §4.6 換柄）
		local kept, new_hw, old_handle
		if not same and recipe.keep_wear then
			local got = island_actors.take_units(st2, recipe.keep_wear, 1)[1]
			kept = got.used
			if island_items.WEAR[recipe.keep_wear] then
				old_handle = island_items.handle_wear(recipe.keep_wear, got.used, got.hw)
			end
			local h = island_actors.freshest(st2, island_items.HANDLE)
			new_hw = h.hw or 0
			island_actors.take_entry(st2, h)
		end
		if not same then
			for iname, cnt in pairs(recipe.ingredients) do
				if iname ~= recipe.keep_wear and not (recipe.keep_wear and iname == island_items.HANDLE) then
					use_material(st2, iname, cnt, recipe.in_place or recipe.ground)
				end
			end
		end
		-- 工具照這件東西的工時磨損；做到最後才壞的，東西還是做出來了
		for _, tool in ipairs(tools) do
			island_actors.wear_tool(st2, tool, mins)
		end
		if same then
			swap_held(st2, same, recipe.product)
			st2.wake = "做好了：" .. recipe.zh
		elseif cell then
			core.set_node(cell, { name = recipe.product })
			if recipe.on_built then
				recipe.on_built(cell) -- 石灰堆：堆好就點著
			end
			st2.wake = "做好了：" .. recipe.zh .. "，就立在那裡"
		else
			island_actors.add_to_held(st2, recipe.product, recipe.count, kept, new_hw)
			if old_handle then
				island_actors.add_to_held(st2, island_items.HANDLE, 1, nil, old_handle)
			end
			st2.wake = "做好了：" .. recipe.zh .. (old_handle and "，拆下來的舊木柄留在身上" or "")
		end
		island_actors.remember(st2, "我做了" .. recipe.zh)
		island_actors.log_event(st2, "做了" .. recipe.zh)
	end }
end

-- ------------------------------------------------------------------
-- 建造第一期（SPEC §4.5、D31）：放構件、挖土。支撐不足就擺不住。
-- ------------------------------------------------------------------
local PLACE_DIRS = {
	["北"] = { 0, -1 }, ["南"] = { 0, 1 }, ["東"] = { 1, 0 }, ["西"] = { -1, 0 },
}

-- 文字裡「最先出現」的那個方位字（「東邊，因為北邊放過了」＝東）。
-- 不能用 pairs 逐字找：順序不固定，會把牆擺到理由裡提到的另一邊。
function island_actors.dir_of(text)
	local best, bp
	for w, v in pairs(PLACE_DIRS) do
		local p = (text or ""):find(w, 1, true)
		if p and (not bp or p < bp) then
			best, bp = v, p
		end
	end
	return best
end

-- 走路用：可以是斜向（「東南邊」＝東＋南）
function island_actors.dir_vec(text)
	local dx, dz = 0, 0
	for w, v in pairs(PLACE_DIRS) do
		if (text or ""):find(w, 1, true) then
			dx, dz = dx + v[1], dz + v[2]
		end
	end
	if dx ~= 0 or dz ~= 0 then
		return dx, dz
	end
end

-- 對象欄優先；對象欄沒講清楚才退回去看理由欄
local function pick(target, reason, fn)
	local r = fn(target or "")
	if r ~= nil then
		return r
	end
	return fn(reason or "")
end
island_actors.pick_from = pick

local function def_at(pos)
	return core.registered_nodes[core.get_node(pos).name]
end
-- tall 群組的構件（門）連它上面那一格也占著：回傳下面那個構件的定義
local function tall_below(pos)
	local def = def_at(vector.offset(pos, 0, -1, 0))
	return def and (def.groups.tall or 0) > 0 and def or nil
end
-- 這一格是不是實心的（撐得住東西、東西要往上疊）
-- 梯子人走得過（不是實心），但一架接一架往上疊、也撐得住上面那一架，所以這裡算數
local function solid_at(pos)
	local def = def_at(pos)
	if def and (def.walkable or (def.groups.ladder or 0) > 0) then
		return true
	end
	local tall = tall_below(pos)
	return tall ~= nil and tall.walkable
end
-- 這一格是不是空的、擺得下東西
local function free_at(pos)
	return core.get_node(pos).name == "air" and not tall_below(pos)
end

local function has_support(target)
	if solid_at(vector.offset(target, 0, -1, 0)) then
		return true
	end
	for _, v in pairs(PLACE_DIRS) do
		local nd = core.registered_nodes[core.get_node(
			{ x = target.x + v[1], y = target.y, z = target.z + v[2] }).name]
		if nd and nd.groups and (nd.groups.buildpart or 0) > 0 then
			return true
		end
	end
	return false
end

-- 能擺出來的東西：構件（本身就是方塊）和土堆
function island_actors.placeable(itemname)
	return core.registered_nodes[itemname] ~= nil or itemname == "island_items:dirt_pile"
end

-- 構件要落在哪一格（放置和就地砌共用）：對象欄的方位＝身旁那格，那格有東西就往上疊；
-- 「上面」＝頭頂上方。講不清楚、擺不下、沒支撐：回傳 nil 和原因。part＝要擺的是哪一種方塊
function place_cell(st, target_text, reason_text, part)
	local up = pick(target_text, reason_text, function(text)
		if text:find("上面", 1, true) or text:find("頭頂", 1, true) then
			return true
		end
		if island_actors.dir_of(text) then
			return false
		end
	end)
	local pos = vector.round(st.obj:get_pos())
	local target
	if up then
		target = vector.offset(pos, 0, 2, 0)
	else
		local d = pick(target_text, reason_text, island_actors.dir_of)
		if not d then
			return nil, "要說清楚擺哪邊（北、南、東、西，或上面）"
		end
		target = { x = pos.x + d[1], y = pos.y, z = pos.z + d[2] }
		for _ = 1, 5 do -- 該格有東西就往上疊
			if not solid_at(target) then
				break
			end
			target = vector.offset(target, 0, 1, 0)
		end
	end
	if not free_at(target) then
		return nil, "那裡已經有東西了，擺不下"
	end
	local pdef = part and core.registered_nodes[part]
	if pdef and (pdef.groups.tall or 0) > 0 and not free_at(vector.offset(target, 0, 1, 0)) then
		return nil, "上面的空間不夠，立不起來"
	end
	if not has_support(target) then
		return nil, "那裡沒有支撐，擺不住"
	end
	return target
end

function island_actors.do_place(st, target_text, reason_text)
	-- 對象欄指名了就只看對象欄（理由欄常提到別的構件）；對象欄沒提到任何東西才看理由欄
	local part, named = island_actors.pick_held(st, target_text or "", island_actors.placeable)
	if not part and not named then
		part = island_actors.pick_held(st, reason_text or "", island_actors.placeable)
	end
	if not part and named and not island_actors.pick_held(st, target_text) then
		st.wake = island_actors.report(st, "place", target_text, "手上沒有" .. named)
		st.act = { kind = "idle" }
		return
	end
	if not part then
		st.wake = island_actors.report(st, "place", target_text, island_actors.ACTS_ON.place.unknown)
		st.act = { kind = "idle" }
		return
	end
	local target, why = place_cell(st, target_text, reason_text, part)
	if not target then
		st.wake = why
		st.act = { kind = "idle" }
		return
	end
	local node_name = (part == "island_items:dirt_pile") and "island_nodes:dirt" or part
	local zh = island_actors.item_zh(part)
	local pdef = core.registered_nodes[part]
	st.act = { kind = "busy", effort = island_actors.EFFORT.place, left = (pdef and pdef._portable) and PLACE_LOOSE_S or PLACE_S, hand = part, done = function(st2)
		if core.get_node(target).name ~= "air" then
			st2.wake = "那裡已經有東西了，擺不下"
			return
		end
		if island_actors.take_from_held(st2, part, 1) then
			core.set_node(target, { name = node_name })
			-- 擺下去的當下周圍已有火焰：火藥包、火藥桶立刻炸（SPEC §3.5.1）
			local placed = core.registered_nodes[node_name]
			local blasted = false
			if placed and placed._blast_j and island_fire and island_fire.maybe_blast_placed then
				blasted = island_fire.maybe_blast_placed(target)
			end
			if blasted then
				-- 回報只講發生的事：東西已經炸了，不能再說安好了。倒下或死了時，這一炸留下的句子不要蓋掉
				if not st2.dead and st2.act.kind ~= "down" then
					if not (st2.wake or ""):find("炸", 1, true) then
						st2.wake = zh .. "炸了"
					end
				end
				island_actors.log_event(st2, zh .. "炸了")
			else
				st2.wake = "把" .. zh .. "安好了"
				island_actors.log_event(st2, "放了" .. zh)
			end
		else
			st2.wake = "手上沒有那樣東西了"
		end
	end }
end

-- 開門、關門（SPEC §4.3）：身邊（就在旁邊）最近的、還不是那個樣子的一扇門
local DOORS = { ["group:door"] = true }
local DOOR_S = 3       -- 開、關一次花多久（模擬秒；SPEC §4.3「幾秒」）

-- 門口有沒有人或牲口站著（掉在地上的東西不算；觀察者沒有實體，不會擋）
local function doorway_blocked(p)
	for _, o in ipairs(core.get_objects_in_area(vector.offset(p, -0.5, -0.5, -0.5), vector.offset(p, 0.5, 1.5, 0.5))) do
		local le = o:get_luaentity()
		-- 人（_st）或動物（_sp）。不能看引擎的 physical：世界只有一個時鐘之後，人和動物的實體
		-- 都不交給引擎碰撞（physical=false，SPEC §5「移動的做法」）
		if le and (le._st or le._sp) then
			return true
		end
	end
	return false
end

function island_actors.do_door(st, want_open)
	local pos = st.obj:get_pos()
	local doors = island_actors.all_at_hand(pos, DOORS)
	if #doors == 0 then
		st.wake = "身邊沒有門"
		st.act = { kind = "idle" }
		return
	end
	local from = want_open and 1 or 2 -- door 群組的值：1 關著、2 開著
	local door
	for _, p in ipairs(doors) do
		if def_at(p).groups.door == from then
			door = p
			break
		end
	end
	if not door then
		st.wake = (def_at(doors[1])._door_zh or "門") .. (want_open and "本來就開著" or "本來就關著")
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.door, left = DOOR_S, done = function(st2)
		local def = def_at(door)
		if not (def and def.groups.door == from) then
			st2.wake = "門已經不是剛才那個樣子了"
		elseif not want_open and doorway_blocked(door) then
			st2.wake = "門口有東西擋著，關不上"
		else
			core.swap_node(door, { name = def._toggle })
			-- 叫法照方塊資料（籬笆門）；沒寫的就是「門」
			st2.wake = "把" .. (def._door_zh or "門") .. (want_open and "打開了" or "關上了")
			island_actors.log_event(st2, want_open and "開了門" or "關了門")
		end
	end }
end

-- 可挖的地表 → 挖起來變什麼（土方守恆）
-- { 物品, 幾個, 回報 }。一格挖起來都是 20 公斤上下【假設：一擔，不照一立方公尺的真實重量】；
-- 黏土地、沙地挖起來是黏土、沙（SPEC §4.5「黏土、陶與燒製」），拿不動的落在腳邊
local DIRT = { "island_items:dirt_pile", 1, "挖起了一堆土" }
local DIGGABLE = {
	["island_nodes:dirt"] = DIRT,
	["island_nodes:grass"] = DIRT,
	["island_nodes:grass_dark"] = DIRT,
	["island_nodes:scorched"] = DIRT,
	["island_nodes:scorched_dark"] = DIRT,
	["island_nodes:gravel"] = DIRT,
	["island_nodes:sand"] = { "island_items:sand", 10, "挖起了一堆沙" },
	["island_nodes:clay_ground"] = { "island_items:clay", 20, "挖起了一堆黏土" },
}

-- dig 的對象寫了這些字＝挖炭坑／開炭坑（SPEC §3.5.3 燒炭）
local PIT_WORDS = { "炭坑", "炭窯", "木炭", "燒炭" }

function island_actors.do_dig(st, target_text, reason_text)
	if (target_text or ""):find("井", 1, true) then
		return island_actors.do_dig_well(st, target_text, reason_text)
	end
	for _, w in ipairs(PIT_WORDS) do
		if (target_text or ""):find(w, 1, true) then
			return island_actors.do_dig_pit(st, target_text, reason_text)
		end
	end
	-- 對象寫了礦或石頭地的叫法：挖看得到的最近那一格（SPEC §3.5.4；mine.lua）
	if island_actors.mine_named(st, target_text) then
		return
	end
	local pos = vector.round(st.obj:get_pos())
	local cand = {}
	local v = pick(target_text, reason_text, island_actors.dir_of)
	if v then
		cand[#cand + 1] = { x = pos.x + v[1], y = pos.y, z = pos.z + v[2] }
		cand[#cand + 1] = { x = pos.x + v[1], y = pos.y - 1, z = pos.z + v[2] }
	end
	cand[#cand + 1] = vector.offset(pos, 0, -1, 0) -- 腳邊
	for _, tp in ipairs(cand) do
		-- 那一格是礦或石頭地：照它自己的挖法（要不要鎬、挖多久、得到什麼）
		local m = island_actors.minable_at(tp)
		if m then
			island_actors.mine_cell(st, m, tp)
			return
		end
		if DIGGABLE[core.get_node(tp).name] then
			st.act = { kind = "busy", effort = island_actors.EFFORT.dig, left = DIG_S, done = function(st2)
				local got = DIGGABLE[core.get_node(tp).name]
				if got then
					core.remove_node(tp)
					island_actors.add_to_held(st2, got[1], got[2])
					st2.wake = got[3]
					island_actors.log_event(st2, "挖了一格土")
				end
			end }
			return
		end
	end
	st.wake = "這附近沒有好挖的土"
	st.act = { kind = "idle" }
end

-- 把身上的東西放進貨箱（人已經站在箱邊）
-- 牛車也走這裡（SPEC §3.5.4）：多一條載重上限，放得上多少放多少
function island_actors.do_put_in_crate(st, crate_pos, itemname, count)
	if not island_crate.is_crate(crate_pos) then
		st.wake = "貨箱不在那裡了"
		return
	end
	local have = held_count(st, itemname)
	if have == 0 then
		st.wake = island_actors.worn_refusal(st, itemname, "沒放進去") or "身上沒有那樣東西"
		return
	end
	-- 自己做的箱籃架櫃、牛車放得下多重是有限的（方塊資料 _store.kg，SPEC §3.5.1 存放、§3.5.4 牛車）；開局的貨箱不限
	local zh = island_crate.zh(crate_pos)
	local want = math.min(count or have, have)
	local n = math.min(want, island_crate.fits(crate_pos, itemname))
	if n < 1 then
		st.wake = zh .. (island_crate.inside_zh(crate_pos) == "上" and "上擺不下了" or "裝不下了")
		return
	end
	for _, c in ipairs(island_actors.take_units(st, itemname, n)) do
		island_crate.put(crate_pos, itemname, c.count, c.used, c.hw)
	end
	st.wake = "把" .. island_actors.item_zh(itemname)
		.. (island_crate.inside_zh(crate_pos) == "上" and ("放到了" .. zh .. "上") or ("放進了" .. zh))
		.. (n < want and ("，只放得下 " .. n .. " 個") or "")
end

function island_actors.do_put_down(st, itemname, count)
	local have = held_count(st, itemname)
	st.act = { kind = "idle" }
	if have == 0 then
		st.wake = island_actors.worn_refusal(st, itemname, "沒放下") or "身上沒有那樣東西"
		return
	end
	for _, c in ipairs(island_actors.take_units(st, itemname, math.min(count or have, have))) do
		island_items.drop(st.obj:get_pos(), itemname, c.count, c.used, c.hw)
	end
	st.wake = "放下了" .. island_actors.item_zh(itemname)
end

-- 身邊空著的草蓆、床（bed 群組）裡最近的一張；自己已經在上面、或身邊沒有＝nil
local BED_SPOT_M = 0.7 -- 別人離床心這麼近就算那張床有人（公尺）
local function free_bed_near(st)
	local pos = st.obj:get_pos()
	if island_actors.bed_warm_at(pos) > 0 then
		return nil
	end
	local beds = core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -1, -NEAR_M), vector.offset(pos, NEAR_M, 1, NEAR_M),
		{ "group:bed" })
	table.sort(beds, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	for _, b in ipairs(beds) do
		local taken = false
		for _, other in pairs(island_actors.all()) do
			local op = other.id ~= st.id and not other.dead and island_actors.pos_of(other)
			taken = taken or (op and math.abs(op.x - b.x) < BED_SPOT_M and math.abs(op.z - b.z) < BED_SPOT_M
				and math.abs(op.y - b.y) < 1.5)
		end
		if not taken and vector.distance(pos, b) < NEAR_M then
			return b
		end
	end
end

-- on_bed＝已經走到床邊了（只走這一趟，不再找床）
function island_actors.do_sleep(st, on_bed)
	if st.body and st.body.fatigue <= island_body.sleep_wake_at(island_actors.light_at(st.obj:get_pos())) then
		st.wake = "不夠睏，躺下也睡不著"
		st.act = { kind = "idle" }
		return
	end
	-- 身邊有空著的草蓆、床：躺到上面去睡（SPEC §4.3 休息/睡）
	local bed = not on_bed and free_bed_near(st)
	if bed then
		island_actors.walk_to(st, { x = bed.x, y = st.obj:get_pos().y, z = bed.z },
			{ kind = "busy", effort = island_actors.EFFORT.rest, left = 0, done = function(st2)
				island_actors.do_sleep(st2, true)
			end })
		return
	end
	st.act = { kind = "sleep" }
	-- 人躺平了，點選範圍也要跟著躺平，不然觀察者點不到睡著的人
	st.obj:set_properties({ nametag = island_actors.label(st) .. "（睡著）" })
	island_actors.pose(st, true) -- 躺平（臉朝上）；醒來由 step() 恢復站姿
end

-- ------------------------------------------------------------------
-- 生產鏈（SPEC §4.3：整地／播種／收成／捕魚）。都是一格一格、看得見的活。
-- ------------------------------------------------------------------


-- 模擬分鐘 → 模擬秒
local function sim_min(m)
	return m * 60
end

local REACH_TILL = 3  -- 站著不動，鋤頭構得到的半徑（格）
local REACH_FIELD = 5 -- 撒種、收割時顧得到的半徑（格）
local HARVEST_MAX = 60 -- 一口氣最多收幾格，之後停下來重新想
local TILL_MAX = 28

-- 身邊半徑 r 內、符合 test(pos) 的地表格，由近到遠
local function cells_around(center, r, test, max)
	local list = {}
	for dx = -r, r do
		for dz = -r, r do
			if dx * dx + dz * dz <= r * r then
				for dy = 1, -3, -1 do
					local p = { x = center.x + dx, y = center.y + dy, z = center.z + dz }
					if test(p) then
						list[#list + 1] = p
						break
					end
				end
			end
		end
	end
	table.sort(list, function(a, b)
		return vector.distance(center, a) < vector.distance(center, b)
	end)
	while max and #list > max do
		list[#list] = nil
	end
	return list
end

function island_actors.do_till(st, target_text, reason_text)
	local pos = vector.round(st.obj:get_pos())
	-- 指了方位就往那邊挪一個鋤頭的距離（不用走過去也能把田往外擴）
	local d = pick(target_text, reason_text, island_actors.dir_of)
	local center = d and { x = pos.x + d[1] * REACH_TILL, y = pos.y, z = pos.z + d[2] * REACH_TILL } or pos
	local todo = cells_around(center, REACH_TILL, island_farm.can_till, TILL_MAX)
	if #todo == 0 then
		st.wake = "這附近沒有能整成田的地"
		st.act = { kind = "idle" }
		return
	end
	local has_hoe = island_actors.holds_group(st, "hoe")
	local per = sim_min(island_farm.TILL_MIN_PER_M2) * (has_hoe and 1 or island_farm.TILL_NO_HOE_FACTOR)
	local cell_min = has_hoe and island_farm.TILL_MIN_PER_M2 -- 鋤頭每整一格磨損這麼多分鐘的工
	st.act = {
		kind = "work", effort = island_actors.EFFORT.till, zh = "在翻土整地", todo = todo, i = 1, per = per, left = per, n = 0,
		hand = has_hoe and "island_items:hoe" or nil,
		each = function(st2, p, a)
			if island_farm.till(p) then
				a.n = a.n + 1
				-- 鋤頭用壞了（或不在手上了）就停在這裡，整好的留著
				local hoe = has_hoe and island_actors.entry_by_group(st2, "hoe")
				if has_hoe and (not hoe or island_actors.wear_tool(st2, hoe, cell_min)) then
					a.stopped, a.i = true, #a.todo
				end
			end
		end,
		finish = function(st2, a)
			island_actors.log_event(st2, "整了 " .. a.n .. " 格地")
			island_core.event("till", { who = st2.name, n = a.n })
			return a.stopped and "把身邊的地翻鬆了一部分，沒有整完"
				or has_hoe and "把身邊這一塊地翻鬆、整成田了"
				or "沒有鋤頭，用手和樹枝把身邊這一塊地勉強翻鬆了，費了很大的勁"
		end,
	}
end

function island_actors.do_sow(st, target_text, reason_text)
	-- 種什麼：對象欄指名的；對象欄寫了、卻認不出是哪一種種子＝照實講，不拿身上的種子來種；
	-- 沒寫（或只寫了「田」這類不算指名的字）才看理由欄，再沒有就看身上帶著哪一種種子
	-- （以前拿作物名的第一個字也算，「這塊地」的「地」被認成地瓜）
	local crop_id = island_actors.crop_named(target_text or "")
	if not crop_id then
		if refused(st, "sow", target_text) then
			return
		end
		crop_id = island_actors.crop_named(reason_text or "")
	end
	if not crop_id then
		for _, e in ipairs(island_actors.crop_entries()) do
			if island_actors.holds(st, island_farm.CROPS[e.key].seed) then
				crop_id = e.key
				break
			end
		end
	end
	local crop = crop_id and island_farm.CROPS[crop_id]
	if crop and not island_actors.holds(st, crop.seed) then
		st.wake = island_actors.report(st, "sow", target_text, "身上沒有" .. short_zh(crop.seed))
		st.act = { kind = "idle" }
		return
	end
	if not crop then
		st.wake = island_actors.report(st, "sow", target_text, "身上沒有能拿來種的東西")
		st.act = { kind = "idle" }
		return
	end
	local pos = vector.round(st.obj:get_pos())
	local todo = cells_around(pos, REACH_FIELD, island_farm.can_sow, crop.m2_per_seed)
	if #todo == 0 then
		st.wake = "附近沒有整好的空田"
		st.act = { kind = "idle" }
		return
	end
	-- 一斤種子撒這一片；地不夠大就是撒得密，不會多收
	island_actors.take_from_held(st, crop.seed, 1)
	local per = sim_min(island_farm.SOW_MIN_PER_M2)
	st.act = {
		kind = "work", effort = island_actors.EFFORT.sow, zh = "在田裡下種", todo = todo, i = 1, per = per, left = per, n = 0,
		hand = crop.seed,
		each = function(_, p, a)
			if island_farm.sow(p, crop_id) then
				a.n = a.n + 1
			end
		end,
		finish = function(st2, a)
			island_actors.log_event(st2, "種下" .. crop.zh .. " " .. a.n .. " 格")
			island_core.event("sow", { who = st2.name, crop = crop_id, n = a.n })
			island_actors.remember(st2, "我在田裡種下了" .. crop.zh)
			return "把一" .. (crop.seed_unit or "斤") .. island_actors.item_zh(crop.seed):gsub("（.*）", "") .. "種進田裡了"
		end,
	}
end

function island_actors.do_harvest(st, target)
	local pos = vector.round(st.obj:get_pos())
	local unripe = false
	-- 指名了哪一種就只收那一種（SPEC §4.3「對象怎麼認」）；寫了、卻認不出是哪一種作物＝照實講，
	-- 不把身邊熟了的收下來；沒寫＝身邊熟了的全收
	local want = island_actors.crop_named(target)
	if not want and refused(st, "harvest", target) then
		return
	end
	local todo = cells_around(pos, REACH_FIELD, function(p)
		local name = core.get_node(p).name
		local def = core.registered_nodes[name]
		if not (def and def.groups and (def.groups.crop or 0) > 0) then
			return false
		end
		name = island_farm.update(p)
		def = core.registered_nodes[name]
		if want and def._crop ~= want then
			return false
		end
		if def._stage == 4 or def._stage == 0 then -- 熟了的要收，枯了的要拔
			return true
		end
		unripe = true
		return false
	end, HARVEST_MAX)
	if #todo == 0 then
		local zh = want and island_farm.CROPS[want].zh
		st.wake = unripe and ("田裡的" .. (zh or "") .. "還沒熟，收不得")
			or island_actors.report(st, "harvest", target, zh and ("附近沒有能收的" .. zh) or "附近沒有能收的作物")
		st.act = { kind = "idle" }
		return
	end
	local first = core.registered_nodes[core.get_node(todo[1]).name]
	local crop = first._crop and island_farm.CROPS[first._crop]
	local per = sim_min(crop and crop.harvest_min_per_m2 or 1)
	st.harvest_frac = st.harvest_frac or {}
	st.act = {
		kind = "work", effort = island_actors.EFFORT.harvest, zh = "在田裡收成", todo = todo, i = 1, per = per, left = per, n = 0, got = 0,
		each = function(st2, p, a)
			local id, got = island_farm.harvest(p)
			if id then
				a.n = a.n + 1
				a.crop = a.crop or id
				-- 零頭累積成整個單位才入手（照物品記，副產物的稻草、蔗梢也一樣）；中途被打斷，已經割下的還是你的
				for i, g in ipairs(got) do
					local f = (st2.harvest_frac[g[1]] or 0) + g[2]
					local whole = math.floor(f)
					st2.harvest_frac[g[1]] = f - whole
					if whole > 0 then
						island_actors.add_to_held(st2, g[1], whole)
						if i == 1 then
							a.got = a.got + whole
							a.got_item = g[1]
						end
					end
				end
			end
		end,
		finish = function(st2, a)
			if a.n == 0 then
				return "把枯掉的都拔乾淨了，什麼也沒收到"
			end
			local c = island_farm.CROPS[a.crop or first._crop]
			local zh = c.zh
			island_actors.log_event(st2, ("收了%s %d 格，得%s %d %s"):format(zh, a.n,
				a.got_item and short_zh(a.got_item) or "", a.got, c.unit or "斤"))
			island_core.event("harvest", { who = st2.name, crop = a.crop, cells = a.n, jin = a.got })
			island_actors.remember(st2, "我收成了" .. zh)
			return "把身邊熟了的" .. zh .. "收下來了"
		end,
	}
end

-- 捕魚：站在水邊或淺水裡，對著看得到的魚群下手。撈到多少看那群魚還有多少、
-- 用什麼傢伙、做了多久（SPEC §4.3「漁獲量連動近岸魚群」）
local FISH_CAST_MIN = 5   -- 一次下網／出手幾分鐘
local FISH_CASTS = 6      -- 一輪幾次（共半小時），之後停下來重新想
local FISH_REACH = 10     -- 魚群要在幾公尺內
local FISH_KG_EACH = 0.6  -- 一條（一斤）

function island_actors.do_fish(st)
	local pos = st.obj:get_pos()
	if not (water_near(pos, 3, FRESH) or water_near(pos, 3, SEAW)) then
		st.wake = "這裡沒有水，捕不了魚"
		st.act = { kind = "idle" }
		return
	end
	if not island_animals.school_near(pos, FISH_REACH) then
		st.wake = island_animals.school_near(pos, FISH_REACH * 3) and "魚群離岸太遠，搆不到" or "水裡沒看到魚"
		st.act = { kind = "idle" }
		return
	end
	local method, hand, tool_group = "hand", nil, nil
	if island_actors.holds_group(st, "net") then
		method, hand, tool_group = "net", "island_items:fishing_net", "net"
	elseif island_actors.holds_group(st, "spear") then
		method, hand, tool_group = "spear", "island_items:sharp_bamboo", "spear"
	end
	local todo = {}
	for i = 1, FISH_CASTS do
		todo[i] = {}
	end
	local per = sim_min(FISH_CAST_MIN)
	st.fish_frac = st.fish_frac or 0
	st.act = {
		kind = "work", effort = island_actors.EFFORT.fish, todo = todo, i = 1, per = per, left = per, got = 0, hand = hand,
		zh = method == "net" and "在水邊撒網" or method == "spear" and "拿著尖竹竿在水邊刺魚" or "在水裡徒手摸魚",
		each = function(st2, _, a)
			local school = island_animals.school_near(st2.obj:get_pos(), FISH_REACH)
			if not school then
				return
			end
			-- 網、尖竹竿每出手一次磨損一次的工時；用壞了（或不在手上了）這一輪就到這裡
			local gear = tool_group and island_actors.entry_by_group(st2, tool_group)
			if tool_group and not gear then
				a.i = #a.todo
				return
			end
			st2.fish_frac = st2.fish_frac + island_animals.fish(school, method,
				FISH_CAST_MIN / 60)
			local n = math.floor(st2.fish_frac / FISH_KG_EACH + 1e-9)
			if n > 0 then
				st2.fish_frac = st2.fish_frac - n * FISH_KG_EACH
				island_actors.add_to_held(st2, "island_items:fish_raw", n)
				a.got = a.got + n
			end
			if island_actors.wear_tool(st2, gear, FISH_CAST_MIN) then
				a.i = #a.todo
			end
		end,
		finish = function(st2, a)
			island_core.event("fish", { who = st2.name, method = method, n = a.got })
			if a.got > 0 then
				island_actors.log_event(st2, "捕到魚 " .. a.got .. " 條")
				return "忙了半天，捕到了魚"
			end
			return "忙了半天，一條也沒捕到"
		end,
	}
end

-- ------------------------------------------------------------------
-- 挖井（SPEC §4.5 第二批）：一輪一輪往下挖，進度記在那一格上；挖到見水的深度就是一口井。
-- 深度、工時、一輪多久都在 island_nodes:well_pit 的 _well 裡
-- ------------------------------------------------------------------
local WELL_PIT = { ["group:well_pit"] = true } -- 身邊（就在旁邊）有挖到一半的井，就接著挖那一口

function island_actors.do_dig_well(st, target_text, reason_text)
	local fpos = st.obj:get_pos()
	local cell = at_hand(fpos, WELL_PIT)
	if not cell then
		local d = pick(target_text, reason_text, island_actors.dir_of)
		if not d then
			st.wake = "要說清楚井挖在哪邊（北、南、東、西）"
			st.act = { kind = "idle" }
			return
		end
		local pos = vector.round(fpos)
		cell = { x = pos.x + d[1], y = pos.y - 1, z = pos.z + d[2] }
		local name = core.get_node(cell).name
		if WELL[name] then
			st.wake = "那裡已經是一口出水的井了"
			st.act = { kind = "idle" }
			return
		end
		if not DIGGABLE[name] or solid_at(vector.offset(cell, 0, 1, 0)) then
			st.wake = "那裡不是好挖的土，挖不了井"
			st.act = { kind = "idle" }
			return
		end
	end
	local cfg = core.registered_nodes["island_nodes:well_pit"]._well
	local per_m_min = cfg.hours_per_m * 60
	local total_min = cfg.depth_m * per_m_min
	local todo = {}
	for i = 1, math.floor(cfg.round_min / cfg.tick_min) do
		todo[i] = { x = cell.x, z = cell.z }
	end
	local per = sim_min(cfg.tick_min)
	st.act = {
		kind = "work", effort = island_actors.EFFORT.well, zh = "在挖井", todo = todo, i = 1, per = per, left = per,
		each = function(st2, _, a)
			local name = core.get_node(cell).name
			if DIGGABLE[name] then
				core.set_node(cell, { name = "island_nodes:well_pit" }) -- 開挖
			elseif (core.registered_nodes[name].groups.well_pit or 0) == 0 then
				a.gone, a.i = not WELL[name], #a.todo -- 別人先挖到水了，或那一格被改掉了
				a.water = WELL[name]
				return
			end
			local meta = core.get_meta(cell)
			local before = meta:get_float("dug_min")
			local dug = before + cfg.tick_min
			meta:set_float("dug_min", dug)
			-- 每往下挖完一公尺，挖出來的一擔土到手（土方守恆）
			local piles = math.floor(dug / per_m_min + 1e-6) - math.floor(before / per_m_min + 1e-6)
			if piles > 0 then
				island_actors.add_to_held(st2, "island_items:dirt_pile", piles)
			end
			if dug >= total_min then
				core.set_node(cell, { name = cfg.done })
				a.water, a.i = true, #a.todo
				island_core.event("well", { who = st2.name, x = cell.x, y = cell.y, z = cell.z })
				island_actors.remember(st2, "井挖到水了")
			end
		end,
		finish = function(st2, a)
			island_actors.log_event(st2, a.water and "井挖到水了" or "挖了一陣井")
			return a.water and "挖到水了，井底滲出清水"
				or a.gone and "那口挖到一半的井不在了"
				or "往下挖了一陣，還沒見到水"
		end,
	}
end

-- ------------------------------------------------------------------
-- 炭坑（SPEC §3.5.3 燒炭）：dig 的對象寫「炭坑」。
--   身邊有蓋著土的炭坑＝扒開取炭（燒滿時數、沒被雨沖開＝整坑的炭；太早開、被雨沖開過＝只剩燒成的那幾成）
--   否則＝在身旁那一格挖一個炭坑（要寫方位；挖出來的一擔土到手上，蓋坑就用它）
-- 數字都在 island_items.CHARCOAL
-- ------------------------------------------------------------------
function island_actors.do_dig_pit(st, target_text, reason_text)
	local C = island_items.CHARCOAL
	local fpos = st.obj:get_pos()
	local lit = core.find_node_near(fpos, C.reach_m, { C.pit_lit })
	if lit then
		st.act = { kind = "busy", effort = island_actors.EFFORT.dig, left = sim_min(C.open_min), done = function(st2)
			if core.get_node(lit).name ~= C.pit_lit then
				st2.wake = "那個炭坑已經被人扒開了"
				return
			end
			local s = C.state(lit)
			local n = s.load and C.yield_jin(s.load, s.seed, s.progress) or 0
			core.set_node(lit, { name = C.pit }) -- 坑還在，可以再燒
			island_actors.add_to_held(st2, C.cover, 1) -- 蓋坑的土扒回來（土方守恆）
			if n > 0 then
				island_actors.add_to_held(st2, C.item, n)
			end
			local got = n > 0 and ("取出了木炭 " .. n .. " 斤") or "一點炭也沒有，只剩灰"
			if s.washed then
				-- 蓋的土被雨沖開、空氣跑進去：還沒燒成炭的、已經燒成的一部分都燒成了灰（FAO 41 Ch.5：進氣太多燒成灰）
				st2.wake = "扒開了炭坑，蓋的土被雨沖開過，裡面大半燒成了灰，" .. got
			elseif not s.burned then
				-- 還沒燒透就扒開：一見風，沒燒成炭的木頭整個燒起來（FAO 41 Ch.5：開小坑可能要潑水才不會起火）
				st2.wake = "扒開了炭坑，裡面還沒燒透，一見風就燒起來，燒成了灰，" .. got
			else
				st2.wake = "扒開了炭坑，" .. got
			end
			island_actors.remember(st2, "我扒開炭坑，" .. got)
			island_actors.log_event(st2, "開炭坑：木炭 " .. n .. " 斤")
			island_core.event("charcoal", { who = st2.name, jin = n, burned = s.burned, washed = s.washed })
		end }
		return
	end
	local d = pick(target_text, reason_text, island_actors.dir_of)
	if not d then
		st.wake = core.find_node_near(fpos, C.reach_m, { C.pit }) and "身邊已經有一個挖好的炭坑了"
			or "要說清楚炭坑挖在哪邊（北、南、東、西）"
		st.act = { kind = "idle" }
		return
	end
	local pos = vector.round(fpos)
	local cell = { x = pos.x + d[1], y = pos.y - 1, z = pos.z + d[2] }
	if not DIGGABLE[core.get_node(cell).name] or solid_at(vector.offset(cell, 0, 1, 0)) then
		st.wake = "那裡不是好挖的土，挖不了炭坑"
		st.act = { kind = "idle" }
		return
	end
	-- 一立方公尺的坑跟挖一格土一樣算工
	st.act = { kind = "busy", effort = island_actors.EFFORT.dig, left = DIG_S, done = function(st2)
		local got = DIGGABLE[core.get_node(cell).name]
		if not got then
			st2.wake = "那裡已經挖不了了"
			return
		end
		core.set_node(cell, { name = C.pit })
		-- 挖坑挖出來的是蓋坑用的那一擔土（不管那一格原本是沙還是黏土：SPEC §3.5.3 燒炭）
		island_actors.add_to_held(st2, C.cover, 1)
		st2.wake = "挖好了一個炭坑"
		island_actors.log_event(st2, "挖了炭坑")
	end }
end

-- ------------------------------------------------------------------
-- 刻字（write，SPEC §4.3）：用刀或斧頭在身邊的木牌上刻字。刻什麼由角色決定（D23），世界只照刻、照實回報
-- ------------------------------------------------------------------
function island_actors.do_write(st, text)
	local SG = island_nodes.SIGN
	st.act = { kind = "idle" }
	-- 前後的空白、引號不算字
	text = (text or ""):gsub("^[%s「『\"]+", ""):gsub("[%s」』\"]+$", "")
	local pos = st.obj:get_pos()
	local signs = core.find_nodes_in_area(vector.offset(pos, -NEAR_M, -2, -NEAR_M), vector.offset(pos, NEAR_M, 2, NEAR_M),
		{ "group:sign" })
	table.sort(signs, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	if #signs == 0 then
		st.wake = "身邊沒有立著的木牌"
		return
	end
	-- 刻過的改不掉：找最近一塊還沒刻字的
	local at
	for _, p in ipairs(signs) do
		at = at or (core.get_meta(p):get_string("text") == "" and p)
	end
	if not at then
		st.wake = "身邊的木牌已經刻了字，刻了就改不掉"
		return
	end
	if text == "" then
		st.wake = "沒說要刻什麼字"
		return
	end
	local tool = island_actors.entry_by_group(st, "blade")
	if not tool then
		st.wake = "手上沒有刀或斧頭，刻不了字"
		return
	end
	local n = utf8_len(text)
	if n > SG.max_chars then
		st.wake = ("一塊木牌刻不下這麼多字（最多 %d 個字，這句有 %d 個）"):format(SG.max_chars, n)
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.write, left = n * SG.mins_per_char * 60, hand = tool.name, done = function(st2)
		local def = def_at(at)
		local blade = island_actors.entry_by_group(st2, "blade")
		if not (def and (def.groups.sign or 0) > 0) then
			st2.wake = "木牌不在那裡了"
		elseif core.get_meta(at):get_string("text") ~= "" then
			st2.wake = "木牌已經被人刻了字"
		elseif not blade then
			st2.wake = "刀不在手上了，字沒刻成"
		else
			island_actors.wear_tool(st2, blade)
			local meta = core.get_meta(at)
			meta:set_string("text", text)
			meta:set_string("infotext", "木牌：" .. text) -- 觀察者把準星對著看得到
			st2.wake = "在木牌上刻了「" .. text .. "」"
			island_actors.log_event(st2, "在木牌上刻了「" .. text .. "」")
		end
	end }
end
