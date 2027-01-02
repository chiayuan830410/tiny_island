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
local PLACE_S = 1080        -- 安一個構件（模擬秒；18 分鐘；SPEC §4.3 安一件 18 分鐘）【假設】
local PLACE_LOOSE_S = 60     -- 擺一件整個拿得起來的東西（草蓆、籃子、火把…，方塊資料 _portable；模擬秒）【假設】：放下而已，不是安裝
local DIG_S = 720           -- 挖一格土（模擬秒；12 分鐘）【假設】
island_actors.HANDOVER_S = 1.5  -- 遞東西、放進箱子（模擬秒）

local short_zh = island_actors.short_zh
local Rf = island_refs -- 編號與回報句（SPEC §4.2、§4.3，D70）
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
		island_items.drop(pos, it.name, it.count or 1, it.used, it.hw, it.no)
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
		out[#out + 1] = { count = n, used = it.used, hw = it.hw, no = it.no }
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
-- no＝用過的工具那一件的編號（SPEC §4.2「編號」，D70）：換手、撿起來都帶著
local function add_raw(st, itemname, count, used, hw, no)
	if island_items.fresh(used, hw) then
		for _, it in ipairs(st.held) do
			if it.name == itemname and island_items.fresh(it.used, it.hw) and not it.worn then
				it.count = (it.count or 1) + count
				return
			end
		end
		used, hw, no = nil, nil, nil
	end
	st.held[#st.held + 1] = { name = itemname, count = count, used = used, hw = hw, no = no }
end
island_actors.add_raw = add_raw

-- 「剛剛」後面補一句（拿不動落在腳邊、工具壞了……）；一個動作裡可以有好幾句
function island_actors.add_note(st, text)
	st.note = st.note and (st.note .. "；" .. text) or text
end

-- 東西入手。拿不動的部分落在腳邊（東西不會憑空消失，也不會憑空背得動）；
-- 回報只述事實：落下的是什麼、幾個、落在哪一格、那一堆的編號（SPEC §3.5.1 負重，D70）。
-- 一個動作裡同一堆落了好幾次（收成一格一格入手）：合成一句、個數加起來
function island_actors.add_to_held(st, itemname, count, used, hw, no)
	local fit = math.min(count, island_actors.fits(st, itemname))
	if fit > 0 then
		add_raw(st, itemname, fit, used, hw, no)
	end
	if fit < count then
		local pos = st.obj and st.obj:get_pos()
		local zh = island_actors.item_zh(itemname):gsub("（.*）", "")
		if not pos then
			island_actors.add_note(st, "身上拿不動了，多的" .. zh .. "落在腳邊")
			return
		end
		local obj = island_items.drop(pos, itemname, count - fit, used, hw, no)
		local pile_no = Rf.dropped_no(obj, pos, itemname, not island_items.fresh(used, hw) and no or nil)
		local key = itemname .. "@" .. Rf.xyz(pos) .. "#" .. tostring(pile_no)
		local was = st.fell and st.fell[key]
		local at = was and st.note and st.note:find(was.text, 1, true)
		local n = (at and was.n or 0) + (count - fit)
		local text = Rf.say.heavy(zh, n, pos, pile_no)
		if at then
			st.note = st.note:sub(1, at - 1) .. text .. st.note:sub(at + #was.text)
		else
			island_actors.add_note(st, text)
		end
		st.fell = st.fell or {}
		st.fell[key] = { n = n, text = text }
	end
end

-- 同一件東西換個樣子（水囊滿↔空）：還是那一件，磨損跟著走
local function swap_held(st, from, to)
	local got = island_actors.take_units(st, from, 1)
	if got then
		island_actors.add_to_held(st, to, 1, got[1].used, got[1].hw, got[1].no)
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

-- ------------------------------------------------------------------
-- 編號（SPEC §4.2「編號與座標」、§4.3「對象怎麼寫」，D70）：這個檔的每個動作都是
-- 「用 island_refs.query 把欄位解成東西 → 量搆不搆得到 → 做，或照 island_refs.say 回報」。
-- 世界不挑對象、不補步驟、不走過去、不換來源；回報句只在 refs.lua 組。下面是幾個動作共用的小工具
-- ------------------------------------------------------------------

-- 身上、容器裡、地上的一行是哪一種物品（不是物品的東西＝nil）
local function item_of(thing)
	return (thing.kind == "held" or thing.kind == "stored" or thing.kind == "drop") and thing.name or nil
end
local function in_group(name, group)
	local def = name and core.registered_items[name]
	return def ~= nil and def.groups ~= nil and (def.groups[group] or 0) > 0
end
-- 那樣東西現在那一格的方塊：位置, 方塊名, 方塊定義（不在了＝nil）
local function node_of(thing)
	local p = Rf.where(thing)
	if not p or item_of(thing) then
		return nil
	end
	local name = core.get_node(p).name
	return p, name, core.registered_nodes[name]
end
-- 方塊符不符合 spec（"group:fire" 或方塊名；配方的場所欄就是這樣寫的）
local function node_is(name, spec)
	local g = spec:match("^group:(.+)$")
	if g then
		return core.get_item_group(name, g) > 0
	end
	return name == spec
end

-- 從指定的那一筆拿走 n 個（那一筆不夠＝nil）。回傳 { count=, used=, hw=, no= }
local function take_n(st, entry, n)
	if not entry or (entry.count or 1) < n or entry.worn then
		return nil
	end
	local out = { count = n, used = entry.used, hw = entry.hw, no = entry.no }
	entry.count = (entry.count or 1) - n
	if entry.count <= 0 then
		drop_entry(st, entry)
	end
	return out
end
island_actors.take_n = take_n

-- 指定的那一筆換個樣子（水囊滿↔空）：還是那一件，磨損與編號跟著走
local function swap_entry(st, entry, to)
	local got = take_n(st, entry, 1)
	if got then
		island_actors.add_to_held(st, to, 1, got.used, got.hw, got.no)
	end
end

-- with 欄照角色分（同 q:with；多一樣：many＝這個角色可以寫好幾行，例如同一種材料身上一行、地上一堆）。
-- roles＝{ { id=, zh=, is=function(thing), optional=, many= }, … }；每個編號給第一個對得上、還沒滿的角色。
-- 回傳 { id = thing 或 { thing, … } }；寫了用不上的、少了必要的一類＝nil（q.err 是回報句）
local function with_roles(q, roles)
	local list = q:with_all()
	if not list then
		return nil
	end
	local got = {}
	for _, thing in ipairs(list) do
		local placed = false
		for _, role in ipairs(roles) do
			if (role.many or not got[role.id]) and role.is(thing) then
				if role.many then
					got[role.id] = got[role.id] or {}
					table.insert(got[role.id], thing)
				else
					got[role.id] = thing
				end
				placed = true
				break
			end
		end
		if not placed then
			return q:unused(thing)
		end
	end
	for _, role in ipairs(roles) do
		if not got[role.id] and not role.optional then
			return q:lacks(role.zh, role.is)
		end
	end
	return got
end

-- with 只寫一樣的動作（柴、撲火的東西、刻字的刀）：沒寫＝R9（列出身上那一類，不替他挑）；
-- 寫的不是那一類＝R6。回傳那一樣；不成＝nil（q.err 是回報句）
local function with_one(q, role_zh, is, kind_zh)
	if not tostring(q.intent.with or ""):match("%S") then
		return q:lacks(role_zh, is)
	end
	local t = q:one("with")
	if t and not is(t) then
		q:wrong(t, kind_zh or role_zh)
		return nil
	end
	return t
end

-- ------------------------------------------------------------------
-- 水：喝、裝、倒（SPEC §4.3 喝水／裝水、§3.5.1 倒水）
-- ------------------------------------------------------------------
-- 這一樣物品是哪一種裝水的容器：容器表的一列, 裡面的水（{ n, l, boiled }；空的＝nil）。不是容器＝nil
local function container_of(name)
	local w = island_items.WATER_ITEM[name]
	if w then
		return w.c, w
	end
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if c.empty == name then
			return c, nil
		end
	end
end
island_actors.container_of = container_of

-- 水那一行（流水、大海、井）現在是哪一種水："fresh"／"sea"／"well"；那一格已經不是水＝nil
local function water_kind(thing)
	local p = Rf.where(thing)
	local name = p and core.get_node(p).name
	if not name then
		return nil
	end
	return FRESH[name] and "fresh" or SEAW[name] and "sea" or WELL[name] and "well" or nil
end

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

-- 喝掉 entry 那一筆容器裡的一格：回報講明喝的是哪一樣、燒開過沒有、喝完還渴不渴、還剩多少（一筒竹筒不夠很渴的人喝）。
-- 那一格一開始就從容器倒出來（容器一格一格記，記不了半囊；被打斷沒喝完的算灑了，SPEC §4.3）
local function drink_container(st, entry)
	local name = entry.name
	local w = island_items.WATER_ITEM[name]
	local c = w.c
	local left = w.n - 1
	swap_entry(st, entry, island_items.water_item(c, left, w.boiled))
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
	swap_held(st, name, island_items.water_item(c, w.n - 1, w.boiled))
	return c, c.step_l or c.water_l, w.boiled
end

-- 喝水：喝的就是 target 寫的那一樣（SPEC §4.3 喝水，D70）。回饋必須講明來源（溪水／水囊、竹筒、鍋／海水），
-- 不然角色會把帳記錯（陳石事件：在海邊喝到海水，誤以為水囊是鹹的，抱著滿水囊渴死）。
island_actors.ACT.drink = function(st, intent)
	local q = Rf.query(st, intent, "drink")
	local src = q:target()
	if not src then
		return q:fail()
	end
	if item_of(src) then
		if not container_of(src.name) then
			return q:wrong(src)
		end
		if not q:on_me(src) then
			return q:fail()
		end
		local entry = Rf.entry(st, src)
		if not island_items.WATER_ITEM[entry.name] then
			return q:wrong(src) -- 空的容器：不是裝著水的容器
		end
		drink_container(st, entry)
		return
	end
	if src.kind ~= "water" and src.kind ~= "well" then
		return q:wrong(src)
	end
	if not q:reach(src) then
		return q:fail()
	end
	local kind = water_kind(src)
	if src.kind == "well" and not kind then
		return q:wrong(src) -- 還沒挖到水的井
	elseif not kind then
		q.err = Rf.say.gone(src, q:undone_zh())
		return q:fail()
	end
	if kind == "sea" then
		drink_timed(st, SEA_DRINK_L, "sea", nil, function()
			return ("捧起海水喝了約 %s 公升，又鹹又苦，更渴了"):format(island_items.fmt_l(SEA_DRINK_L))
		end)
		island_actors.remember(st, "海水又鹹又苦，喝了更渴")
	elseif kind == "well" then
		drink_timed(st, HAND_DRINK_L, "well", nil, function(st2) return "打起井水喝了，" .. thirst_after(st2) end)
	else
		drink_timed(st, HAND_DRINK_L, "stream", nil, function(st2) return "捧起溪水喝了，" .. thirst_after(st2) end)
	end
end

-- 倒水（SPEC §3.5.1「倒水」）：把 src 那一筆容器裡的水倒進 dst 那一筆容器——就是這一個倒進那一個，
-- 倒到滿或倒完為止，世界不替他湊整數個。帳面以整公升記（容器表的 pour_l）；
-- 一格的容器（水囊、竹筒）只有滿和空：倒不滿、倒不完的＝照實講、沒倒（容器記不了零頭，SPEC §3.5.1）
local function pour(st, q, src_t, dst_t)
	q:undone("沒倒")
	local se, de = Rf.entry(st, src_t), Rf.entry(st, dst_t)
	local src, w = container_of(se.name)
	local dst, dw = container_of(de.name)
	if not w then
		return q:fact(src_t, "是空的，沒有水可以倒")
	end
	local room = dst.steps > 1 and (dst.steps - (dw and dw.n or 0)) * dst.pour_l or (dw and 0 or dst.pour_l)
	if room <= 0 then
		return q:fact(dst_t, "已經是滿的，倒不進去")
	end
	local sshort, dshort = src.short or src.zh, dst.short or dst.zh
	if sshort == dshort then
		-- 兩口都叫「鍋」：講全名才分得出哪一口（鐵鍋、陶鍋）；同一種的兩口，倒進去的那一口叫「另一口」
		sshort, dshort = src.zh, dst.zh == src.zh and ("另一口" .. dst.zh) or dst.zh
	end
	local have = src.steps > 1 and w.n * src.pour_l or src.pour_l
	-- 這一次倒幾公升：倒到滿或倒完為止，而且兩邊都要是整格（帳面整公升，容器記不了零頭）；
	-- 一格的容器（水囊、竹筒、玻璃瓶）只能整個倒空、整個倒滿
	local unit = src.pour_l
	while unit % dst.pour_l ~= 0 do
		unit = unit + src.pour_l -- 兩邊一格的公升數的最小公倍數
	end
	local l = math.floor(math.min(have, room) / unit + 1e-9) * unit
	if dst.steps == 1 and l ~= dst.pour_l then
		return q:plain(src.steps > 1 and have < dst.pour_l and (sshort .. "裡的水不夠倒滿一個" .. dst.zh)
			or src.pour_l > dst.pour_l and (src.steps > 1
				and ("一個%s裝不下%s的一格水（一格 %s 公升）"):format(dst.zh, sshort, island_items.fmt_l(src.pour_l))
				or ("一個%s裝不下一個%s的水"):format(dst.zh, src.zh))
			or ("一個%s的水倒不滿%s"):format(src.zh, dst.zh))
	end
	if src.steps == 1 and l ~= src.pour_l then
		return q:plain(room < src.pour_l
			and ("%s裡只裝得下 %s 公升，一個%s的水倒不完"):format(dshort, island_items.fmt_l(room), src.zh)
			or ("一個%s的水湊不滿%s的一格（一格 %s 公升）"):format(src.zh, dshort, island_items.fmt_l(dst.pour_l)))
	end
	if l <= 0 then
		return q:plain(("%s一格 %s 公升、%s一格 %s 公升，湊不成整格"):format(sshort, island_items.fmt_l(src.pour_l),
			dshort, island_items.fmt_l(dst.pour_l)))
	end
	local n_src, n_dst = l / src.pour_l, l / dst.pour_l
	-- 生水和燒開過的水混在一起算生水；倒進空容器跟著來源
	local boiled = w.boiled and (not dw or dw.boiled)
	local mixed = dw and dw.boiled ~= w.boiled
	local left = src.steps > 1 and w.n - n_src or 0
	swap_entry(st, se, src.steps > 1 and island_items.water_item(src, left, w.boiled) or src.empty)
	-- 來源那一筆換過樣子之後，目的那一筆重新找（同一行只剩一個時那一筆已經換了位置）
	de = Rf.entry(st, dst_t)
	local said = ("把%s裡的%s倒進%s"):format(sshort, w.boiled and "燒開過的水" or "水", dshort)
	if dst.steps > 1 then
		local n = (dw and dw.n or 0) + n_dst
		swap_entry(st, de, island_items.water_item(dst, n, boiled))
		said = said .. ("，倒了 %s 公升，%s裡現在有 %s 公升%s"):format(island_items.fmt_l(l), dshort,
			island_items.fmt_l(n * dst.step_l),
			mixed and "水（生水和燒開過的水混在一起，算生水）" or boiled and "燒開過的水" or "水")
	else
		swap_entry(st, de, island_items.water_item(dst, 1, boiled))
		-- 實際倒出來的比裝進去的多（鍋 2 公升倒滿 1.8 公升的水囊）：多的灑了
		local out_l = src.steps > 1 and l or src.water_l
		said = said .. "，" .. dst.zh .. "裝滿了" .. (out_l > dst.water_l + 1e-9 and "，倒的時候灑了一點" or "")
	end
	st.wake = said .. "；" .. (left > 0 and (sshort .. "裡還有 " .. island_items.fmt_l(left * src.step_l) .. " 公升")
		or (sshort .. "空了"))
	st.act = { kind = "idle" }
end

-- 裝水（動作名沿用 fill_waterskin）：target＝要裝的那個容器，with＝水從哪裡來（流水、井，或身上另一個裝著水的容器＝倒水）。
-- 沒寫 with 不替他改成從鍋裡倒、不替他走到水邊（SPEC §4.3 裝水，D70）
island_actors.ACT.fill_waterskin = function(st, intent)
	local q = Rf.query(st, intent, "fill_waterskin")
	local dst = q:target()
	if not dst then
		return q:fail()
	end
	if not (item_of(dst) and container_of(dst.name)) then
		return q:wrong(dst)
	end
	if not q:on_me(dst) then
		return q:fail()
	end
	local src = q:one("with")
	if not src then
		return q:fail()
	end
	local WATER_ZH = "流水、井或裝著水的容器"
	if item_of(src) then
		if not container_of(src.name) then
			return q:wrong(src, WATER_ZH)
		end
		if not q:on_me(src) then
			return q:fail()
		end
		if src.no == dst.no then
			return q:wrong(src, "另一個裝著水的容器")
		end
		return pour(st, q, src, dst)
	end
	if src.kind ~= "water" and src.kind ~= "well" then
		return q:wrong(src, WATER_ZH)
	end
	if not q:reach(src) then
		return q:fail()
	end
	local kind = water_kind(src)
	if kind == "sea" or (src.kind == "well" and not kind) then
		-- 大海：容器裡的水現在記不了是淡水還是海水（物品只有生水、燒開過兩種），裝不成；照 R6 回報【假設：待 Ken 過目】
		return q:wrong(src, WATER_ZH)
	elseif not kind then
		q.err = Rf.say.gone(src, q:undone_zh())
		return q:fail()
	end
	local entry = Rf.entry(st, dst)
	local c, w = container_of(entry.name)
	if w and w.n >= c.steps then
		return q:fact(dst, "已經是滿的")
	end
	st.act = { kind = "idle" }
	-- 裝一次水算用一次（磨損表上寫了 fill 的容器才算，SPEC §4.6）；裝到裂了就是沒裝成
	local wear = island_items.WEAR[entry.name]
	if wear and wear.fill then
		if (entry.count or 1) > 1 then
			-- 一疊沒用過的：先分出這一個來裝（磨損記在這一個上）
			entry.count = entry.count - 1
			entry = { name = entry.name, count = 1 }
			st.held[#st.held + 1] = entry
		end
		if island_actors.wear_tool(st, entry) then
			return
		end
	end
	swap_entry(st, entry, c.full)
	st.wake = c.zh .. "裝滿了"
end

-- 【相容，待收尾移除】cases_pure.lua「容器認法」那一條還在叫這個舊函式（從對象欄的字認容器；動作已經不用）
local function containers_in(text, st)
	local out, full = {}, {}
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		local at, stop = text:find(c.zh, 1, true)
		if at then
			out[#out + 1] = { c = c, at = at, stop = stop }
			full[c] = true
		end
	end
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
			island_actors.add_raw(st, c.empty, u.count, u.used, u.hw, u.no)
		end
		island_actors.add_note(st, e.zh .. "，" .. (c.short or c.zh) .. "裡的水灑光了")
		island_actors.log_event(st, c.zh .. "裡的水灑光了（" .. e.zh .. "）")
	end
	return true
end

-- 【相容，待收尾移除】butcher.lua、husbandry.lua（子任務 3）還在叫：對象欄寫了、認不出要用哪一樣＝照實講（identify.lua 的 unresolved）
local function refused(st, act, target, fallback)
	local said = island_actors.unresolved(st, act, target, fallback)
	if said then
		st.wake = said
		st.act = { kind = "idle" }
	end
	return said ~= nil
end
island_actors.refused = refused

-- 吃：吃的就是 target 寫的那一行、一份（SPEC §4.3「吃就是吃，不替他喝」）。吃是看得見的過程，手上拿著正在吃的東西
local FOOD_OF
local function food_of(name)
	if not FOOD_OF then
		FOOD_OF = {}
		for _, f in ipairs(island_items.FOOD) do
			FOOD_OF[f.name] = f
		end
	end
	return FOOD_OF[name]
end
island_actors.ACT.eat = function(st, intent)
	local q = Rf.query(st, intent, "eat")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local f = item_of(t) and food_of(t.name)
	if not f then
		return q:wrong(t)
	end
	if not q:on_me(t) then
		return q:fail()
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.eat, left = EAT_S, hand = f.name, done = function(st2)
		if take_n(st2, Rf.entry(st2, t), 1) then
			island_body.eat(st2.body, f.kcal, f.ill_p, f.toxin_units)
			if f.water_l then
				-- 粥裡的水是煮開過的；椰子水封在果殼裡
				island_body.drink(st2.body, f.water_l, f.water_boiled and "boiled" or "nut")
			end
			if f.leaves then -- 裝奶、裝酒的竹筒：喝完容器還在
				island_actors.add_to_held(st2, f.leaves, 1)
			end
			st2.wake = f.done
		else
			st2.wake = Rf.say.gone(t, q:undone_zh())
		end
	end }
end

-- 說話。listener＝被指名的那個人（分派已經照 to 欄的編號解好；沒有指名＝nil）；
-- claimed＝這句話裡自報的稱呼（可以不報；報什麼世界不驗證——
-- 聽的人記住的就是那串字，真名假名是他們之間的事，SPEC §4.2）。
-- 回傳：聽到的人數、聽到的人（id → true）
island_actors.HEAR_M = 15 -- 說話聽得到多遠（公尺）
function island_actors.do_speak(st, text, listener, claimed)
	local pos = st.obj:get_pos()
	local n, who = 0, {}
	local callee = listener
	if type(listener) == "string" then
		-- 【相容，待收尾移除】perceive.lua（子任務 1）的呼叫點還是傳 to 欄的字：照舊用稱呼認人
		callee = island_actors.find_person(st, listener)
	end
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

-- 把 entry 那一筆裡的 n 個遞給身邊的 other（SPEC §4.3 給）。哪一筆、幾個、給誰，分派都已經解好；
-- 對方拿得動多少給多少
function island_actors.do_give(st, entry, n, other)
	if type(n) == "string" then
		-- 【相容，待收尾移除】perceive.lua（子任務 1）的呼叫點還是舊的 (st, 對方, 物品名, 個數)：轉成新的
		local itemname, count, person = n, other, entry
		entry = island_actors.held_entry(st, function(name) return name == itemname end, true)
		if not entry then
			st.act = { kind = "idle" }
			st.wake = island_actors.worn_refusal(st, itemname, "東西沒給出去") or "身上沒有那樣東西"
			return
		end
		n, other = math.min(count or 1, entry.count or 1), person
	end
	st.act = { kind = "idle" }
	local itemname = entry.name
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
	if entry.worn then
		st.wake = island_actors.worn_refusal(st, itemname, "東西沒給出去")
		return
	end
	local fit = math.min(n, entry.count or 1, island_actors.fits(other, itemname))
	if fit < 1 then
		st.wake = label .. "身上的東西已經重得拿不動了，東西沒給出去"
		return
	end
	-- 用過的工具換手，磨損與編號跟著那一件走（SPEC §4.6）
	local u = take_n(st, entry, fit)
	island_actors.add_raw(other, itemname, u.count, u.used, u.hw, u.no)
	st.wake = ("把%s %d 個給了%s"):format(zh, fit, label)
	-- 收到的人知道誰給了什麼
	local from = other.known[st.id] or "一個陌生人"
	island_actors.remember(other, ("%s給了我%s %d 個"):format(from, zh, fit))
	island_actors.log_event(st, ("給 %s：%s %d"):format(other.name, zh, fit))
end

-- ------------------------------------------------------------------
-- 火：取火、生火、點燈、添柴、撲滅、煮飯（SPEC §4.3 生火/煮食、§3.5.1 取火）
-- ------------------------------------------------------------------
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
island_actors.fire_beside = fire_beside -- 【相容，待收尾移除】firing.lua、smelt.lua（子任務 3）舊的點火判斷還在問「身邊有沒有火」

-- 取火的東西寫在 with（D70：一律寫編號）。取火表（island_items.IGNITERS）不動：把 with 寫的那幾筆組成 held 清單
-- 傳給 island_items.igniters_for，它就只會在那幾樣裡判斷。角色（資料，不比名字）：
--   igniter＝取火表上的器具（火石、石英、火鑽），或一堆燒著的火、點著的火把或油燈（拿它引火）
--   steel  ＝石英要配的鐵器（取火表的 with_group）
--   tinder ＝火絨（island_items.TINDER）
local IGNITER_ITEM, PARTNER_GROUP, TINDER_ITEM = {}, {}, {}
for _, ig in ipairs(island_items.IGNITERS) do
	if ig.item then
		IGNITER_ITEM[ig.item] = true
	end
	if ig.with_group then
		PARTNER_GROUP[ig.with_group] = true
	end
end
for _, name in ipairs(island_items.TINDER) do
	TINDER_ITEM[name] = true
end
-- 燒著的火（營火、灶裡的火、延燒的火）、點著的火把或油燈
local function is_flame(thing)
	if item_of(thing) then
		return false
	end
	if thing.kind == "fire" then
		return true
	end
	local _, name = node_of(thing)
	return name ~= nil and (core.get_item_group(name, "fire") > 0 or core.get_item_group(name, "lamp") > 0)
end
local function is_partner(thing)
	for g in pairs(PARTNER_GROUP) do
		if in_group(item_of(thing), g) then
			return true
		end
	end
	return false
end
local function is_tinder(thing)
	return TINDER_ITEM[item_of(thing) or ""] == true
end
local function is_fuel(thing)
	return island_items.fuel_def(item_of(thing) or "") ~= nil
end
local KINDLE_ROLES = {
	{ id = "igniter", zh = "取火的東西", is = function(t) return IGNITER_ITEM[item_of(t) or ""] == true or is_flame(t) end },
	{ id = "tinder", zh = "火絨", is = is_tinder, optional = true },
	{ id = "steel", zh = "配著敲的鐵器", is = is_partner, optional = true },
}
-- 別的檔（窯、爐：子任務 3）生火時拿同一組角色去分 with
island_actors.KINDLE_ROLES = KINDLE_ROLES

-- with 寫的那幾樣現在湊不湊得成一種取火的法子。回傳
--   取火表的一筆, 器具那一筆（引火＝nil）, 火絨那一筆；湊不成＝nil, 缺哪一類（"gone"／"steel"／"tinder"）
local function kindle_kit(st, got)
	local held, near = {}, false
	local tool, tinder
	if is_flame(got.igniter) then
		local p = Rf.where(got.igniter)
		near = p ~= nil and vector.distance(st.obj:get_pos(), p) < NEAR_M
	else
		tool = Rf.entry(st, got.igniter)
		held[#held + 1] = tool
	end
	held[#held + 1] = got.steel and Rf.entry(st, got.steel) or nil
	tinder = got.tinder and Rf.entry(st, got.tinder) or nil
	held[#held + 1] = tinder
	local ready, lacking = island_items.igniters_for(held, near)
	local ig = ready[1]
	if not ig then
		return nil, lacking and "steel" or "gone"
	end
	if ig.tinder and not tinder then
		return nil, "tinder"
	end
	return ig, tool, tinder
end

-- 開工前：with 的取火那幾樣在不在身上（火＝搆不搆得到）、湊不湊得成一種法子。
-- 回傳取火表的那一筆；不成＝nil（q.err 是回報句：R5／R7／R9）
local function kindle_plan(q, got)
	local ign = got.igniter
	if is_flame(ign) then
		if not q:reach(ign) then
			return nil
		end
	elseif not q:on_me(ign) then
		return nil
	end
	for _, id in ipairs({ "steel", "tinder" }) do
		if got[id] and not q:on_me(got[id]) then
			return nil
		end
	end
	local ig, why = kindle_kit(q.st, got)
	if ig then
		return ig
	elseif why == "steel" then
		return q:lacks("配著敲的鐵器", is_partner)
	elseif why == "tinder" then
		return q:lacks("火絨", is_tinder)
	end
	q.err = Rf.say.gone(ign, q:undone_zh())
	return nil
end
island_actors.kindle_plan = kindle_plan

-- 點一次火（生火、點燈、炭坑、石灰堆、窯、爐共用；SPEC §3.5.1「對外的判斷」）：用 with 寫的那幾樣試一次——
-- 器具試一次耗一次、成不成看天氣、火絨生著了才用掉。got＝with 分好角色的那幾樣（KINDLE_ROLES）。
-- 回傳 true；點不著回傳 false, 照實講的話
function island_actors.kindle(st, got)
	if not got then
		-- 【相容，待收尾移除】firing.lua、smelt.lua（子任務 3）還沒把 with 傳進來：照舊從身上找取火表第一種用得上的法子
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
	local ig, tool, tinder = kindle_kit(st, got)
	if not ig then
		local why = tool -- kindle_kit 的第二個回傳
		return false, why == "tinder" and "手邊沒有火絨了"
			or is_flame(got.igniter) and "身邊的火熄了，沒引著火"
			or (short_zh(got.igniter.name) .. "不在手上了，生不了火")
	end
	-- 成不成：看當下的天氣，擲一次固定種子的亂數（世界時鐘的秒數＋這個人；不做個人熟練度）
	local wet = fire_weather(st.obj:get_pos())
	local lit = island_clock.rand(math.floor(island_clock.now()), who_salt(st)) < ig.p[wet]
	island_actors.wear_tool(st, tool) -- 試一次算用一次；引火沒有器具
	if not lit then
		return false, wet == "rain" and ig.fail_rain or ig.fail
	end
	if ig.tinder then
		take_n(st, Rf.entry(st, got.tinder), 1)
	end
	return true
end

-- 【相容，待收尾移除】子任務 3 的接點在這個分支上還是舊簽名（吃對象欄的字、自己找最近的）：
-- 新簽名定案是 island_firing.start_fire(st, site_thing, got)、island_actors.light_furnace(st, site_thing, got)、
-- CRAFT_SPECIAL[…](st, recipe, got)、mine_cell(st, pos, tool_entry)。合併時把 PEER_OLD 改成 false（或整段拿掉、直接呼叫）。
local PEER_OLD = island_actors.PEER_NUMBERED ~= true
local peer = {}
function peer.firing_start_fire(st, site_thing, got)
	if PEER_OLD then
		-- 舊的認的是對象欄裡「窯」「柴堆」這些字（firing.lua 的 split_site）：交那一種場所的叫法
		local _, _, def = node_of(site_thing)
		local site = def and island_items.SITES[def._site]
		return island_firing.start_fire(st, site and site.zh or site_thing.zh)
	end
	return island_firing.start_fire(st, site_thing, got)
end
function peer.light_furnace(st, site_thing, got)
	if PEER_OLD then
		-- 舊的認的是對象欄裡「煉爐」「鍛爐」和哪一種冶煉的叫法（smelt.lua 的 light_furnace、pick_smelt）：
		-- 爐是哪一種照方塊資料；煉哪一種照 with 寫的料對得上哪一種冶煉的料表最多樣
		local _, _, def = node_of(site_thing)
		local text = def and def._furnace == "forge" and "鍛爐" or "煉爐"
		local best, most = nil, 0
		for _, sm in ipairs(island_items.SMELTS) do
			local n = 0
			for _, t in ipairs(got.load or {}) do
				n = n + (sm.charge and sm.charge[item_of(t)] and 1 or 0)
			end
			if n > most then
				best, most = sm, n
			end
		end
		return island_actors.light_furnace(st, text .. (best and (" " .. best.names[1]) or ""))
	end
	return island_actors.light_furnace(st, site_thing, got)
end
function peer.craft_special(st, recipe, got)
	if PEER_OLD then
		-- 舊的從對象欄的字認要重打哪一件（smelt.lua 的 reforge）：交 with 寫的那幾樣物品的叫法
		local names = {}
		for _, t in ipairs(got.load or {}) do
			names[#names + 1] = island_actors.item_zh(item_of(t))
		end
		local ok = island_actors.CRAFT_SPECIAL[recipe.special](st, recipe, table.concat(names, " "))
		-- 舊的重打把「用掉多少」歸零，卻留著那一件用過才有的號（entry.no）：跟新的一樣的東西不該有號，
		-- 不然下一份快照印的那一行認不回這一件（Rf.entry）。做完那一刻替它補上
		local done = st.act and st.act.done
		if done then
			st.act.done = function(st2, ...)
				done(st2, ...)
				for _, it in ipairs(st2.held) do
					if it.no and island_items.fresh(it.used, it.hw) then
						it.no = nil
					end
				end
			end
		end
		return ok
	end
	return island_actors.CRAFT_SPECIAL[recipe.special](st, recipe, got)
end
function peer.mine_cell(st, pos, tool_entry)
	if PEER_OLD then
		return island_actors.mine_cell(st, island_actors.minable_at(pos), pos)
	end
	return island_actors.mine_cell(st, pos, tool_entry)
end

-- 窯、爐、開爐、重打這些「料由那邊的規則算」的動作：with 裡取火、工具、場所以外的每一樣物品
-- （身上的一行、地上的一堆）都收進 got.load，原樣交給那邊
local LOAD_ROLE = { id = "load", zh = "料", many = true, optional = true, is = function(t) return item_of(t) ~= nil end }
-- 那幾樣料在不在手邊：身上的要在身上（R7），地上的要伸手搆得到（R5）
local function load_at_hand(q, load)
	for _, t in ipairs(load or {}) do
		if t.kind == "drop" then
			if not q:reach(t) then
				return false
			end
		elseif not q:on_me(t) then
			return false
		end
	end
	return true
end

-- 點火把、油燈（SPEC §3.5.1 照明）：target 寫那一樣的編號；with 寫取火的東西，燈裡沒有油的再加一份燈油
local function light_lamp(st, q, lamp_t, at)
	local def = core.registered_nodes[core.get_node(at).name]
	local function is_oil(t)
		for _, name in ipairs(def._oil or {}) do
			if item_of(t) == name then
				return true
			end
		end
		return false
	end
	local roles = { KINDLE_ROLES[1], KINDLE_ROLES[2], KINDLE_ROLES[3],
		{ id = "oil", zh = "燈油", is = is_oil, optional = true } }
	local got = with_roles(q, roles)
	if not got then
		return q:fail()
	end
	local ig = kindle_plan(q, got)
	if not ig then
		return q:fail()
	end
	-- 要添油的（油燈）：燈裡沒有上次剩的油，就要 with 寫一份燈油
	local needs_oil = def._oil and not island_nodes.lamp_has_fuel(at)
	if needs_oil then
		if not got.oil then
			q:lacks("燈油", is_oil)
			return q:fail()
		elseif not q:on_me(got.oil) then
			return q:fail()
		end
	end
	local zh = def.description
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item, done = function(st2)
		local now = core.registered_nodes[core.get_node(at).name]
		if not (now and (now.groups.lightable or 0) > 0) then
			st2.wake = Rf.say.gone(lamp_t, q:undone_zh())
			return
		end
		local oil = now._oil and not island_nodes.lamp_has_fuel(at) and (got.oil and Rf.entry(st2, got.oil))
		if now._oil and not island_nodes.lamp_has_fuel(at) and not oil then
			st2.wake = "身上沒有燈油了"
			return
		end
		local lit, why = island_actors.kindle(st2, got)
		if not lit then
			st2.wake = zh .. "沒點著：" .. why
			return
		end
		if oil then
			take_n(st2, oil, 1)
		end
		island_nodes.light_lamp(at)
		st2.wake = "把" .. zh .. "點著了"
	end }
end

-- 一格地擺不擺得下東西、撐不撐得住（放置、就地砌、生營火共用；SPEC §4.5）。part＝要擺的是哪一種方塊（可省）。
-- 不行＝false（q.err 是回報句：那一格有什麼、上面不夠高、沒有支撐）
local cell_ok -- 定義在下面「建造」一節

-- 生火（SPEC §4.3 生火/煮食）：永遠是生一堆新的火。with＝取火的東西＋柴（＋火絨）；
-- 落點＝at 寫一格地（營火），或 target 寫灶、窯、柴堆、爐、火把、油燈的編號。那一格有東西＝回報那一格有什麼，
-- 世界不換一格、不清地（D70 Q12）。往燒著的火裡加柴是另一個動作（add_fuel）
island_actors.ACT.start_fire = function(st, intent)
	local q = Rf.query(st, intent, "start_fire")
	local site = q:target({ optional = true })
	if not site and q.err then
		return q:fail()
	end
	local at, hearth
	if site then
		local p, name, def = node_of(site)
		if not p then
			return q:wrong(site) -- 拿在身上的火把、不是一格東西的
		end
		if not q:reach(site) then
			return q:fail()
		end
		if core.get_item_group(name, "lamp") > 0 then
			return q:fact(site, "已經點著了")
		elseif core.get_item_group(name, "fire") > 0 then
			return q:fact(site, "已經燒著火了")
		elseif core.get_item_group(name, "kiln_hearth") > 0 or def._furnace then
			-- 窯、堆好的柴堆：火生在那裡，燒的是它自己的柴（firing.lua）；煉爐、鍛爐：爐裡生火（smelt.lua）。
			-- with 除了取火的東西，還寫這一輪要的柴、礦、木炭（got.load；要哪些、夠不夠由那邊的規則算，SPEC §4.6.1）
			local got = with_roles(q, { KINDLE_ROLES[1], KINDLE_ROLES[2], KINDLE_ROLES[3], LOAD_ROLE })
			if not got or not kindle_plan(q, got) or not load_at_hand(q, got.load) then
				return q:fail()
			end
			local lit = def._furnace and peer.light_furnace or peer.firing_start_fire
			if not lit(st, site, got) then
				return q:wrong(site)
			end
			return
		elseif core.get_item_group(name, "lightable") > 0 then
			return light_lamp(st, q, site, p)
		elseif core.get_item_group(name, "hearth") == 0 then
			return q:wrong(site)
		end
		at, hearth = p, true
	else
		at = q:at()
		if not at or not q:reach_at(at) or not cell_ok(q, at) then
			return q:fail()
		end
	end
	local roles = { KINDLE_ROLES[1], { id = "fuel", zh = "柴", is = is_fuel }, KINDLE_ROLES[2], KINDLE_ROLES[3] }
	local got = with_roles(q, roles)
	if not got then
		return q:fail()
	end
	local ig = kindle_plan(q, got)
	if not ig or not q:on_me(got.fuel) then
		return q:fail()
	end
	local fuel = island_items.fuel_def(got.fuel.name)
	local per = fuel.per_fire or 1
	if fuel.kindle == false then
		return q:fact(got.fuel, "整根點不著火")
	elseif Rf.have(st, got.fuel) < per then
		return q:fact(got.fuel, ("不夠生一堆火（一堆要 %d 個）"):format(per))
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.start_fire, left = ig.mins * 60, hand = ig.item, done = function(st2)
		-- 做的這段時間裡那一格可能被占了、灶可能被別人生了火
		local name = core.get_node(at).name
		local fire
		if hearth then
			fire = core.get_item_group(name, "hearth") > 0 and core.registered_nodes[name]._lit or nil
		else
			fire = name == "air" and "island_nodes:campfire" or nil
		end
		if not fire then
			st2.wake = hearth and Rf.say.fact(site, "已經不是剛才那個樣子了", q:undone_zh())
				or Rf.say.at_taken(at, Rf.cell_zh(at), q:undone_zh())
			return
		end
		local fuel_e = Rf.entry(st2, got.fuel)
		if not fuel_e or (fuel_e.count or 1) < per then
			st2.wake = "手邊沒有柴了"
			return
		end
		-- 沒生起來：工夫照花、取火的器具照耗，柴和火絨還在（island_actors.kindle）
		local lit, why = island_actors.kindle(st2, got)
		if not lit then
			st2.wake = why
			return
		end
		take_n(st2, Rf.entry(st2, got.fuel), per)
		core.set_node(at, { name = fire })
		-- 燒多久＝那種火燒一根完好的柴的時間（灶比露天的火堆久）× 這根柴還剩幾成；
		-- 用的是哪種柴記在火上，熄的時候才算得出還剩多少、留下什麼
		island_nodes.light_fire(at, core.registered_nodes[fire]._burn_s * fuel.frac, fuel.frac, fuel.name)
		st2.wake = (hearth and "灶裡的火生起來了" or "火生起來了") .. Rf.say.now_at(at, Rf.cell_no(at))
		island_actors.remember(st2, hearth and "我在灶裡生了火" or "我生了一堆火")
	end }
end

-- ------------------------------------------------------------------
-- 撲滅（SPEC §4.3）：target＝那堆火；with＝裝著水的容器（潑水）或枝柴、布（拍）。做哪一種看 with 那樣東西的資料，
-- 世界不替他換。數字的單位寫在旁邊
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

-- 延燒的那一片火還剩多少在燒（裁定 3：回報撲了幾格、那一片還剩多少）：只講搆得到的範圍裡看得到的
local function fire_left(pos)
	local n = #flames_at_hand(pos)
	return n > 0 and ("伸手搆得到的地方還有 " .. n .. " 處在燒") or "伸手搆得到的地方沒有火在燒了"
end

island_actors.ACT.put_out = function(st, intent)
	local q = Rf.query(st, intent, "put_out")
	local fire = q:target()
	if not fire then
		return q:fail()
	end
	-- 延燒的一片火（一帶一個號，不是一格方塊）／一堆顧著的火（營火、灶裡的火：fire 群組的方塊）
	local wild = fire.kind == "fire" and not fire.cls and not fire.far_fire and not fire.recalled
	local camp_at
	if not wild then
		local p, name = node_of(fire)
		if not p or core.get_item_group(name, "fire") == 0 then
			return q:wrong(fire)
		end
		camp_at = p
	end
	local pos = st.obj:get_pos()
	if wild and #flames_at_hand(pos) == 0 then
		-- 那一片裡沒有一格搆得到：照登記的那一格講它在哪
		if not q:reach(fire) then
			return q:fail()
		end
		q.err = Rf.say.gone(fire, q:undone_zh())
		return q:fail()
	elseif not wild and not q:reach(fire) then
		return q:fail()
	end
	local function is_water(t)
		return island_items.WATER_ITEM[item_of(t) or ""] ~= nil
	end
	local function is_beater(t)
		return in_group(item_of(t), "beater")
	end
	-- 沒寫用什麼撲＝R9（列出身上潑得了、拍得了的）；寫的不是那一類＝R6
	local tool = with_one(q, "撲火的東西", function(t) return is_water(t) or is_beater(t) end, "裝著水的容器、枝柴或布")
	if not tool or not q:on_me(tool) then
		return q:fail()
	end
	if is_water(tool) then
		st.act = { kind = "busy", effort = island_actors.EFFORT.put_out, fights_fire = true, left = PUT_OUT.splash_s, done = function(st2)
			local entry = Rf.entry(st2, tool)
			if not entry then
				st2.wake = "身上沒有水了"
				return
			end
			local w = island_items.WATER_ITEM[entry.name]
			local c = w.c
			local l = c.step_l or c.water_l
			swap_entry(st2, entry, island_items.water_item(c, w.n - 1, w.boiled))
			local p2 = st2.obj:get_pos()
			local short = c.short or c.zh
			local rest = w.n - 1 > 0 and (short .. "裡還有 " .. island_items.fmt_l((w.n - 1) * c.step_l) .. " 公升")
				or (short .. "空了")
			if wild then
				-- 搆得到的那幾格，離他最近的先（裁定 3）
				local n, want = 0, math.max(1, math.floor(l * PUT_OUT.cells_per_l + 0.5))
				for _, hit in ipairs(flames_at_hand(p2)) do
					if n < want and island_fire.put_out(hit.cell) then
						n = n + 1
					end
				end
				st2.wake = n > 0 and ("把%s裡的水潑在火上，澆熄了 %d 處；%s；%s"):format(short, n, fire_left(p2), rest)
					or ("把%s裡的水潑了出去，沒潑到火；%s"):format(short, rest)
			elseif core.get_item_group(core.get_node(camp_at).name, "fire") == 0 then
				st2.wake = ("把%s裡的水潑了出去，那堆火已經熄了；%s"):format(short, rest)
			elseif l >= PUT_OUT.campfire_l then
				-- 一堆顧著的火（營火、灶裡的火）：跟被雨澆熄一樣，沒燒完的柴留在原地
				island_nodes.fire_out(camp_at, true)
				st2.wake = ("把%s裡的水潑在火上，火熄了；%s"):format(short, rest)
			else
				st2.wake = ("把%s裡的水潑在火上，水太少，火沒熄；%s"):format(short, rest)
			end
		end }
		return
	end
	if not wild then
		return q:fact(fire, "是一堆燒著的柴，用" .. tool.zh .. "拍不熄")
	end
	local rounds = math.min(PUT_OUT.beat_max, #flames_at_hand(pos))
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
			st2.wake = "伸手搆得到的地方沒有火在燒了"
		end
	end }
end

-- 添柴（SPEC §3.5.1 添柴、§4.3 添柴）：target＝那堆燒著的火，with＝身上那一行柴（一次一根、一份）。
-- 火不在手邊＝回報它在哪，不走過去；不替他生火
island_actors.ACT.add_fuel = function(st, intent)
	local q = Rf.query(st, intent, "add_fuel")
	local fire = q:target()
	if not fire then
		return q:fail()
	end
	local got = { fuel = with_one(q, "柴", is_fuel) }
	if not got.fuel then
		return q:fail()
	end
	local fuel = island_items.fuel_def(got.fuel.name)
	local per = fuel.per_fire or 1
	local fzh = short_zh(fuel.name)
	q:undone("柴沒添進去")
	local at, name, def = node_of(fire)
	-- 自己帶柴、點了就燒一整輪的火（窯、堆燒的柴堆：方塊上沒寫一根柴燒多久）添不了柴
	if not at or core.get_item_group(name, "fire") == 0 or not def._burn_s then
		if fire.kind == "fire" and not at then
			q.err = Rf.say.gone(fire, q:undone_zh())
			return q:fail()
		end
		return q:wrong(fire, fire.kind == "fire" and "添得了柴的火" or nil)
	end
	if not q:reach(fire) or not q:on_me(got.fuel) then
		return q:fail()
	end
	if Rf.have(st, got.fuel) < per then
		return q:fact(got.fuel, ("不夠添一次（一次要 %d 個）"):format(per))
	end
	local function no_room(why)
		return why == "full" and ("火上的柴已經堆滿了，放不下這根" .. fzh)
			or ("火不夠大，整根" .. fzh .. "燒不起來")
	end
	local no = island_nodes.cannot_add(at, fuel)
	if no then
		return q:plain(no_room(no))
	end
	-- 熄了會變回爐子的（_unlit，灶）＝生在爐裡的火；不比名字
	local where = def._unlit and "灶裡的火" or "火裡"
	st.act = { kind = "busy", effort = island_actors.EFFORT.add_fuel, left = ADD_FUEL_S, hand = fuel.name, done = function(st2)
		local entry = Rf.entry(st2, got.fuel)
		if not island_core.fires.is_fire(core.get_node(at).name) then
			st2.wake = "火已經熄了，柴沒添進去"
		elseif not entry or (entry.count or 1) < per then
			st2.wake = "手邊沒有柴了"
		else
			local no2 = island_nodes.add_fuel(at, fuel)
			if no2 then
				st2.wake = no_room(no2)
			else
				take_n(st2, entry, per)
				st2.wake = ("把%s添進了%s，%s"):format(fzh, where, island_nodes.fire_size_zh(at))
				island_actors.remember(st2, "我往火裡添了柴")
			end
		end
	end }
end

-- 煮飯（SPEC §4.3 煮飯）：target＝那堆燒著的火，with＝鍋（容器表上 on_fire 的那一種）和米那兩行。
-- 鍋裡要有水，一斤米要 COOK_WATER_L 公升；一次煮一斤（動作的定義，不是數量預設）
local RICE = "island_items:rice" -- 煮得成飯的那一樣（物品 id；食譜只有這一種，island_items.COOK_RICE 照水量分飯與粥）
island_actors.ACT.cook_rice = function(st, intent)
	local q = Rf.query(st, intent, "cook_rice")
	local fire = q:target()
	if not fire then
		return q:fail()
	end
	local got = with_roles(q, {
		{ id = "pot", zh = "鍋", is = function(t)
			local c = item_of(t) and container_of(t.name)
			return c ~= nil and c.on_fire == true
		end },
		{ id = "rice", zh = "米", is = function(t) return item_of(t) == RICE end },
	})
	if not got then
		return q:fail()
	end
	local at, name = node_of(fire)
	if not at or core.get_item_group(name, "fire") == 0 then
		if fire.kind == "fire" and not at then
			q.err = Rf.say.gone(fire, q:undone_zh())
			return q:fail()
		end
		return q:wrong(fire)
	end
	if not q:on_me(got.pot) or not q:on_me(got.rice) or not q:reach(fire) then
		return q:fail()
	end
	local w = island_items.WATER_ITEM[Rf.entry(st, got.pot).name]
	if not w then
		return q:fact(got.pot, "裡沒有水")
	elseif w.l < island_items.COOK_WATER_L - 1e-9 then
		return q:fact(got.pot, ("裡的水不夠煮一斤米（要 %s 公升）"):format(island_items.fmt_l(island_items.COOK_WATER_L)))
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.cook_rice, left = COOK_S, hand = w.c.empty, done = function(st2)
		-- 煮的這段時間裡鍋可能被放下、水可能灑了：做完那一刻再看一次
		local pot = Rf.entry(st2, got.pot)
		local w2 = pot and island_items.WATER_ITEM[pot.name]
		if not w2 or w2.l < island_items.COOK_WATER_L - 1e-9 then
			st2.wake = "鍋不在手上了，或鍋裡的水沒了，沒煮成"
			return
		end
		if not take_n(st2, Rf.entry(st2, got.rice), 1) then
			st2.wake = "米不在手上了，沒煮成"
			return
		end
		-- 煮一鍋算用一次；這一鍋煮好了才壞。水煮進飯裡、煮乾了：鍋空了（還是那一口鍋，磨損跟著走）
		if not island_actors.wear_tool(st2, pot) then
			swap_entry(st2, pot, w2.c.empty)
		end
		-- 水少是飯、水多是粥（island_items.COOK_RICE）；一斤糙米約 2,100 大卡，煮成什麼總熱量都一樣
		local r = island_items.cook_result(w2.l)
		island_actors.add_to_held(st2, r.product, r.n)
		if r.min_l > island_items.COOK_WATER_L then
			st2.wake = ("鍋裡的水多，煮出來是%s：%d %s；鍋空了"):format(r.zh, r.n, r.unit)
		else
			st2.wake = "飯煮好了，鍋裡的水煮乾了"
		end
		island_actors.remember(st2, "我煮了一鍋" .. r.zh)
	end }
end

-- ------------------------------------------------------------------
-- 加工（SPEC §4.3.1、D30、D70）：target＝做法編號（做#n），with＝這一次用到的每一樣材料、每一件工具
-- （身上的；就地砌、標 ground 的做法也可以是腳邊地上那一堆），火邊、爐邊、機旁的做法再加那堆火、那樣東西；
-- 就地砌的 at＝砌在哪一格。用的就是寫的那幾行；世界不從身上替他找、不替他挑湊得齊的另一條、不走到火邊。
-- 一擔土 20 公斤、人最多背體重的一半：兩擔以上的土不可能全拿在手上，所以地上的也算
-- ------------------------------------------------------------------

-- 【相容，待收尾移除】firing.lua、smelt.lua（子任務 3）還在用「身上＋腳邊地上有沒有這種東西」的舊判斷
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

-- 【相容，待收尾移除】cases_pure.lua「認成品」那一條還在叫 craft_recipe（從對象欄的字認配方；動作已經不用）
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

-- 【相容，待收尾移除】smelt.lua（子任務 3）還在用：這條配方要的每一件工具在 who 身上的那一筆（世界從身上找，舊的先）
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

island_actors.CRAFT_SPECIAL = {} -- 配方的 special 欄 → fn(st, recipe, got)（smelt.lua 填；got＝with 欄解出來的每一樣）

-- 工具群組在回報裡怎麼叫（R9）：從物品的群組資料列（「刀或尖石」），不手寫名單
local group_zh_cache = {}
local function group_zh(g)
	if not group_zh_cache[g] then
		local names = {}
		for name, def in pairs(core.registered_items) do
			if def.groups and (def.groups[g] or 0) > 0 then
				names[#names + 1] = short_zh(name)
			end
		end
		table.sort(names)
		group_zh_cache[g] = #names > 0 and table.concat(names, "或") or g
	end
	return group_zh_cache[g]
end
-- 場所在回報裡怎麼叫（R9）：配方的場所欄寫的是群組或方塊名
local PLACE_ZH = { ["group:fire"] = "燒著的火", ["group:loom"] = "織布機", ["group:anvil"] = "石砧", ["group:sea"] = "海水" }
local function place_zh(spec)
	local def = core.registered_nodes[spec]
	return PLACE_ZH[spec] or (def and def.description) or "做這個的場所"
end
-- 材料在回報裡怎麼叫：裝著水的容器講清楚要的是裝著水的（不然身上明明有空鍋卻說缺鐵鍋）
local function material_zh(iname)
	local w = island_items.WATER_ITEM[iname]
	return w and ("裝著水的" .. w.c.zh) or short_zh(iname)
end

-- 那幾行（身上的、地上的）現在共有幾個
local function rows_have(st, rows)
	local n = 0
	for _, t in ipairs(rows or {}) do
		n = n + Rf.have(st, t)
	end
	return n
end
-- 從那幾行用掉 n 個（照他寫的先後；身上的從那一筆扣，地上的從那一堆扣）
local function rows_take(st, rows, n)
	for _, t in ipairs(rows) do
		if n <= 0 then
			break
		end
		if t.kind == "held" then
			local e = Rf.entry(st, t)
			local take = math.min(n, e and (e.count or 1) or 0)
			if take > 0 then
				take_n(st, e, take)
				n = n - take
			end
		else
			for _, le in ipairs(Rf.heap(t)) do
				local name, cnt, used, hw, no = island_items.parse_stack(le.itemstring)
				local take = math.min(n, cnt)
				if take >= cnt then
					le.object:remove()
				else
					le:set_item(island_items.make_stack(name, cnt - take, used, hw, no))
				end
				n = n - take
				if n <= 0 then
					break
				end
			end
		end
	end
end

-- 配方表沒寫場所、可是要對著一座爐做的做法（special 欄）：with 要寫哪一種爐（方塊資料的 _furnace）
local SPECIAL_SITE = { open_furnace = { zh = "煉爐", furnace = "bloomery" } }

island_actors.ACT.craft = function(st, intent)
	local q = Rf.query(st, intent, "craft")
	local m = q:method()
	if not m then
		return q:fail()
	end
	local recipe = m.recipe
	if not recipe then
		return q:plain(("做#%d %s不是加工的做法"):format(m.no, m.zh))
	end
	local C = island_items.CHARCOAL
	local ground_ok = recipe.in_place or recipe.pit or recipe.ground
	-- with 的角色：場所（火、爐、砧、機、海）、炭坑、取火的東西、工具、材料
	local roles, places, tool_ids, mats = {}, {}, {}, {}
	for _, spec in ipairs({ recipe.near_node or false, recipe.near_also or false }) do
		if spec then
			local id = "place:" .. spec
			places[#places + 1] = id
			roles[#roles + 1] = { id = id, zh = place_zh(spec), is = function(t)
				local _, name = node_of(t)
				return name ~= nil and node_is(name, spec)
			end }
		end
	end
	if recipe.pit then
		roles[#roles + 1] = { id = "pit", zh = "炭坑", is = function(t)
			local _, name = node_of(t)
			return name == C.pit or name == C.pit_lit
		end }
	end
	local kindles = recipe.pit ~= nil or recipe.kindle_zh ~= nil
	for i, tl in ipairs(island_items.recipe_tools(recipe)) do
		local id = "tool:" .. i
		tool_ids[#tool_ids + 1] = id
		-- 換柄：要換柄的那一件不能同時拿來削柄（keep_wear）
		roles[#roles + 1] = { id = id, zh = tl.item and short_zh(tl.item) or group_zh(tl.group), is = function(t)
			local n = item_of(t)
			return n ~= nil and n ~= recipe.keep_wear and (n == tl.item or (tl.group ~= nil and in_group(n, tl.group)))
		end }
	end
	-- 結果不是「材料換成固定的成品」的做法（開爐、重打）：各有自己的規則（smelt.lua）。
	-- 這裡只管場所寫了沒、搆不搆得到，工具寫了沒、在不在身上；其餘寫的物品（got.load）原樣交過去
	if recipe.special then
		local site = SPECIAL_SITE[recipe.special]
		if site then
			places[#places + 1] = "site"
			roles[#roles + 1] = { id = "site", zh = site.zh, is = function(t)
				local _, _, def = node_of(t)
				return def ~= nil and def._furnace == site.furnace
			end }
		end
		roles[#roles + 1] = LOAD_ROLE
		local got = with_roles(q, roles)
		if not got then
			return q:fail()
		end
		for _, id in ipairs(places) do
			if not q:reach(got[id]) then
				return q:fail()
			end
		end
		for _, id in ipairs(tool_ids) do
			if not q:on_me(got[id]) then
				return q:fail()
			end
		end
		if not load_at_hand(q, got.load) then
			return q:fail()
		end
		return peer.craft_special(st, recipe, got)
	end
	for iname in pairs(recipe.ingredients) do
		mats[#mats + 1] = iname
	end
	table.sort(mats)
	for _, iname in ipairs(mats) do
		-- 同一種材料可以寫好幾行（身上一行、地上一堆）；要換柄的那一件只能是一件
		roles[#roles + 1] = { id = "mat:" .. iname, zh = material_zh(iname), many = iname ~= recipe.keep_wear,
			is = function(t) return item_of(t) == iname end }
	end
	-- 取火的東西排在工具、材料後面：同一樣東西既是材料又能當火絨時，算材料
	if kindles then
		for _, role in ipairs(KINDLE_ROLES) do
			roles[#roles + 1] = role
		end
	end
	local got = with_roles(q, roles)
	if not got then
		return q:fail()
	end
	-- 場所：要伸手搆得到，不走過去
	for _, id in ipairs(places) do
		if not q:reach(got[id]) then
			return q:fail()
		end
	end
	local pit
	if recipe.pit then
		if not q:reach(got.pit) then
			return q:fail()
		end
		pit = Rf.where(got.pit)
		if core.get_node(pit).name ~= C.pit then
			return q:fact(got.pit, "已經蓋上土在悶燒了")
		end
	end
	-- 工具：要在身上
	local tools = {}
	for i, id in ipairs(tool_ids) do
		if not q:on_me(got[id]) then
			return q:fail()
		end
		tools[i] = got[id]
	end
	-- 材料：身上的；就地砌、標 ground 的做法，腳邊地上的那一堆也算（要搆得到）
	for _, iname in ipairs(mats) do
		local rows = got["mat:" .. iname]
		if rows.no then
			rows = { rows } -- 不是 many 的角色是單一樣
			got["mat:" .. iname] = rows
		end
		for _, t in ipairs(rows) do
			if t.kind == "drop" and ground_ok then
				if not q:reach(t) then
					return q:fail()
				end
			elseif not q:on_me(t) then
				return q:fail()
			end
		end
		if rows_have(st, rows) < recipe.ingredients[iname] then
			return q:plain("材料不夠，缺" .. material_zh(iname))
		end
	end
	-- 就地砌的（土牆、夯土牆、石砌牆、灶）：做完直接立在 at 那一格，不經過手上
	local cell
	if recipe.in_place then
		cell = q:at()
		if not cell or not q:reach_at(cell) or not cell_ok(q, cell, recipe.product) then
			return q:fail()
		end
	end
	-- 燒炭、石灰堆：要點得著火，用 with 寫的那幾樣
	if kindles and not kindle_plan(q, got) then
		return q:fail()
	end
	-- 用石器做要幾倍的時間（SPEC §4.6）；照 with 寫的那件工具算
	local first_tool = tools[1]
	local mins = recipe.mins * (first_tool and island_items.work_x(first_tool.name) or 1)
	st.act = { kind = "busy", effort = recipe.effort or island_actors.EFFORT.craft, left = mins * 60,
		hand = recipe.tool or (first_tool and first_tool.name) or next(recipe.ingredients), done = function(st2)
		-- 做的這段時間裡材料可能被拿走、工具可能被放下、那一格可能被占了：沒做成，材料不扣
		if pit and core.get_node(pit).name ~= C.pit then
			st2.wake = "那個炭坑已經不是空的了"
			return
		end
		if cell and core.get_node(cell).name ~= "air" then
			st2.wake = Rf.say.at_taken(cell, Rf.cell_zh(cell), q:undone_zh())
			return
		end
		for _, iname in ipairs(mats) do
			if rows_have(st2, got["mat:" .. iname]) < recipe.ingredients[iname] then
				st2.wake = "材料不見了，沒做成"
				return
			end
		end
		local tool_entries = {}
		for i, t in ipairs(tools) do
			tool_entries[i] = Rf.entry(st2, t)
			if not tool_entries[i] then
				st2.wake = "工具不在手上了，沒做成"
				return
			end
		end
		-- 沒點著：材料都還在，取火的器具照耗（island_actors.kindle）
		if kindles then
			local lit, no_fire = island_actors.kindle(st2, got)
			if not lit then
				st2.wake = (recipe.kindle_zh or "炭坑") .. "沒點著：" .. no_fire
				return
			end
		end
		if pit then
			for _, iname in ipairs(mats) do
				rows_take(st2, got["mat:" .. iname], recipe.ingredients[iname])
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
		-- 燒開水這類「同一個容器換個樣子」的配方：還是那一件，磨損跟著走（SPEC §4.6），不當成用掉一件、新做一件
		local wp, same = island_items.WATER_ITEM[recipe.product], nil
		for _, iname in ipairs(mats) do
			local wi = island_items.WATER_ITEM[iname]
			same = same or (wp and wi and wi.c == wp.c and iname)
		end
		-- 換柄（keep_wear＝鐵頭或還裝著柄的那件工具）：成品接著記那一件用掉多少，鐵頭的新舊不歸零；
		-- 柄的新舊＝裝上去的那支木柄（with 寫的那一支）；拆下來的舊柄帶著它的幾成留在身上（SPEC §4.6 換柄）
		local kept, new_hw, old_handle
		if not same and recipe.keep_wear then
			local old = take_n(st2, Rf.entry(st2, got["mat:" .. recipe.keep_wear][1]), 1)
			kept = old.used
			if island_items.WEAR[recipe.keep_wear] then
				old_handle = island_items.handle_wear(recipe.keep_wear, old.used, old.hw)
			end
			local h = take_n(st2, Rf.entry(st2, got["mat:" .. island_items.HANDLE][1]), 1)
			new_hw = h.hw or 0
		end
		if not same then
			for _, iname in ipairs(mats) do
				if iname ~= recipe.keep_wear and not (recipe.keep_wear and iname == island_items.HANDLE) then
					rows_take(st2, got["mat:" .. iname], recipe.ingredients[iname])
				end
			end
		end
		-- 工具照這件東西的工時磨損；做到最後才壞的，東西還是做出來了
		for _, entry in ipairs(tool_entries) do
			island_actors.wear_tool(st2, entry, mins)
		end
		if same then
			swap_entry(st2, Rf.entry(st2, got["mat:" .. same][1]), recipe.product)
			st2.wake = "做好了：" .. recipe.zh
		elseif cell then
			core.set_node(cell, { name = recipe.product })
			if recipe.on_built then
				recipe.on_built(cell) -- 石灰堆：堆好就點著
			end
			st2.wake = "做好了：" .. recipe.zh .. "，立" .. Rf.say.now_at(cell, Rf.cell_no(cell)):sub(#"，" + 1)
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

-- 走路用：方位詞可以是斜向（「東南邊」＝東＋南）。擺、挖、整地的落點一律寫 at 座標，不認方位詞（D70）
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

-- 構件要落的那一格（放置、就地砌、生營火共用）：要是空的、擺得下、撐得住。
-- 那一格有東西＝回報那一格有什麼（R12）；世界不往上疊、不換一格（D70）。part＝要擺的是哪一種方塊（可省）
cell_ok = function(q, at, part)
	if not free_at(at) then
		q.err = Rf.say.at_taken(at, Rf.cell_zh(at), q:undone_zh())
		return false
	end
	local pdef = part and core.registered_nodes[part]
	if pdef and (pdef.groups.tall or 0) > 0 and not free_at(vector.offset(at, 0, 1, 0)) then
		q.err = Rf.say.at_fact(at, "上面的空間不夠，立不起來", q:undone_zh())
		return false
	end
	if not has_support(at) then
		q.err = Rf.say.at_fact(at, "沒有支撐，擺不住", q:undone_zh())
		return false
	end
	return true
end

-- 安一個構件（SPEC §4.3 建造）：target＝身上那個構件（或土堆）那一行，at＝擺在哪一格。一次安一件
island_actors.ACT.place = function(st, intent)
	local q = Rf.query(st, intent, "place")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local part = item_of(t)
	if not (part and island_actors.placeable(part)) then
		return q:wrong(t)
	end
	if not q:on_me(t) then
		return q:fail()
	end
	local at = q:at()
	if not at or not q:reach_at(at) or not cell_ok(q, at, part) then
		return q:fail()
	end
	local node_name = (part == "island_items:dirt_pile") and "island_nodes:dirt" or part
	local zh = island_actors.item_zh(part)
	local pdef = core.registered_nodes[part]
	st.act = { kind = "busy", effort = island_actors.EFFORT.place, left = (pdef and pdef._portable) and PLACE_LOOSE_S or PLACE_S, hand = part, done = function(st2)
		if core.get_node(at).name ~= "air" then
			st2.wake = Rf.say.at_taken(at, Rf.cell_zh(at), q:undone_zh())
			return
		end
		if take_n(st2, Rf.entry(st2, t), 1) then
			core.set_node(at, { name = node_name })
			st2.wake = "把" .. zh .. "安好了" .. Rf.say.now_at(at, Rf.cell_no(at))
			island_actors.log_event(st2, "放了" .. zh)
		else
			st2.wake = Rf.say.gone(t, q:undone_zh())
		end
	end }
end

-- 開門、關門（SPEC §4.3）：target＝那扇門的編號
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

local function door_act(want_open)
	local from = want_open and 1 or 2 -- door 群組的值：1 關著、2 開著
	return function(st, intent)
		local q = Rf.query(st, intent, want_open and "open" or "close")
		local t = q:target()
		if not t then
			return q:fail()
		end
		local door, name, def = node_of(t)
		if not door or core.get_item_group(name, "door") == 0 then
			return q:wrong(t)
		end
		if not q:reach(t) then
			return q:fail()
		end
		if def.groups.door ~= from then
			return q:fact(t, want_open and "本來就開著" or "本來就關著", true)
		end
		st.act = { kind = "busy", effort = island_actors.EFFORT.door, left = DOOR_S, done = function(st2)
			local now = def_at(door)
			if not (now and now.groups.door == from) then
				st2.wake = Rf.say.fact(t, "已經不是剛才那個樣子了", q:undone_zh())
			elseif not want_open and doorway_blocked(door) then
				st2.wake = "門口有東西擋著，關不上"
			else
				core.swap_node(door, { name = now._toggle })
				-- 叫法照方塊資料（籬笆門）；沒寫的就是「門」
				st2.wake = "把" .. (now._door_zh or "門") .. (want_open and "打開了" or "關上了")
				island_actors.log_event(st2, want_open and "開了門" or "關了門")
			end
		end }
	end
end
island_actors.ACT.open = door_act(true)
island_actors.ACT.close = door_act(false)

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

-- 挖（SPEC §4.3 挖掘）：
--   at＝要挖的那一格（土、沙、黏土；那一格是礦或石頭地就照礦的挖法）
--   target＝礦點的編號（挖那一格）、挖到一半的井的編號（接著挖）、蓋著土的炭坑的編號（扒開取炭）
--   target＝開井、挖炭坑的做法編號（做#n）＋at＝開在哪一格
--   with＝用什麼挖（鎬）；不寫＝空手（他寫的，不是世界挑的；回報照實講是空手）
local dig_well, dig_pit, open_pit -- 定義在檔尾「挖井」「炭坑」兩節

local function is_pick(t)
	return in_group(item_of(t), "pick")
end

-- at 寫的那一格是空的（人站的那一層）＝指的是它正下方那一格地：人自己那一行的座標是腳下那一格空氣，
-- 地面在它下面一格；兩種寫法講的是同一塊地（挖、整地、開井、開炭坑共用）
local function ground_of(at)
	if core.get_node(at).name == "air" then
		return vector.offset(at, 0, -1, 0)
	end
	return at
end

island_actors.ACT.dig = function(st, intent)
	local q = Rf.query(st, intent, "dig")
	local got = with_roles(q, { { id = "pick", zh = "鎬", is = is_pick, optional = true } })
	if not got or (got.pick and not q:on_me(got.pick)) then
		return q:fail()
	end
	local pick = got.pick and Rf.entry(st, got.pick) or nil
	-- target 寫做法編號：開井、挖炭坑（還不存在的東西沒有編號可寫，Q4）
	local m = q:method({ optional = true })
	if not m and q.err then
		return q:fail()
	end
	if m then
		if m.id ~= "dig:well" and m.id ~= "dig:charcoal_pit" then
			return q:plain(("做#%d %s不是開在一格地上的做法"):format(m.no, m.zh))
		end
		local at = q:at()
		if not at or not q:reach_at(at) then
			return q:fail()
		end
		return (m.id == "dig:well" and dig_well or dig_pit)(st, q, at, nil)
	end
	local t = q:target({ optional = true })
	if not t and q.err then
		return q:fail()
	end
	if t then
		local p, name = node_of(t)
		if not p then
			return q:wrong(t, "礦點、挖到一半的井或悶著炭的炭坑")
		end
		if not q:reach(t) then
			return q:fail()
		end
		if core.get_item_group(name, "well_pit") > 0 then
			return dig_well(st, q, p, t)
		elseif name == island_items.CHARCOAL.pit_lit then
			return open_pit(st, q, p, t)
		elseif name == island_items.CHARCOAL.pit then
			return q:fact(t, "是空的，裡面沒有炭")
		elseif island_actors.minable_at(p) then
			return peer.mine_cell(st, p, pick)
		end
		return q:wrong(t, "礦點、挖到一半的井或悶著炭的炭坑")
	end
	local at = q:at()
	if not at or not q:reach_at(at) then
		return q:fail()
	end
	at = ground_of(at)
	-- 那一格是礦或石頭地：照它自己的挖法（要不要鎬、挖多久、得到什麼；mine.lua）
	if island_actors.minable_at(at) then
		return peer.mine_cell(st, at, pick)
	end
	if not DIGGABLE[core.get_node(at).name] then
		return q:at_fact(at, "是" .. Rf.cell_zh(at) .. "，不是挖得動的土")
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.dig, left = DIG_S, done = function(st2)
		local dug = DIGGABLE[core.get_node(at).name]
		if dug then
			core.remove_node(at)
			island_actors.add_to_held(st2, dug[1], dug[2])
			st2.wake = dug[3]
			island_actors.log_event(st2, "挖了一格土")
		else
			st2.wake = Rf.say.at_fact(at, "已經不是剛才的土了", q:undone_zh())
		end
	end }
end

-- 把 entry 那一筆裡的 n 個放進 store 那個容器（貨箱、箱籃架櫃、牛車；人已經在旁邊）。
-- 哪一筆、幾個、哪個容器，分派都已經解好。牛車多一條載重上限，放得下多少放多少
function island_actors.do_put_in_crate(st, entry, n, store)
	local crate_pos
	if type(n) == "string" then
		-- 【相容，待收尾移除】perceive.lua（子任務 1）的呼叫點還是舊的 (st, 容器位置, 物品名, 個數)：轉成新的
		local itemname, count
		crate_pos, itemname, count = entry, n, store
		entry = island_actors.held_entry(st, function(name) return name == itemname end, true)
		if not entry then
			st.wake = island_actors.worn_refusal(st, itemname, "沒放進去") or "身上沒有那樣東西"
			return
		end
		n = math.min(count or held_count(st, itemname), entry.count or 1)
	else
		crate_pos = Rf.where(store)
	end
	if not crate_pos or not island_crate.is_crate(crate_pos) then
		st.wake = "貨箱不在那裡了"
		return
	end
	local itemname = entry.name
	if entry.worn then
		st.wake = island_actors.worn_refusal(st, itemname, "沒放進去")
		return
	end
	-- 自己做的箱籃架櫃、牛車放得下多重是有限的（方塊資料 _store.kg，SPEC §3.5.1 存放、§3.5.4 牛車）；開局的貨箱不限
	local zh = island_crate.zh(crate_pos)
	local want = math.min(n, entry.count or 1)
	local fit = math.min(want, island_crate.fits(crate_pos, itemname))
	if fit < 1 then
		st.wake = zh .. (island_crate.inside_zh(crate_pos) == "上" and "上擺不下了" or "裝不下了")
		return
	end
	local c = take_n(st, entry, fit)
	island_crate.put(crate_pos, itemname, c.count, c.used, c.hw, c.no)
	st.wake = "把" .. island_actors.item_zh(itemname)
		.. (island_crate.inside_zh(crate_pos) == "上" and ("放到了" .. zh .. "上") or ("放進了" .. zh))
		.. (fit < want and ("，只放得下 " .. fit .. " 個") or "")
end

-- 把 entry 那一筆裡的 n 個放在腳邊。回報講幾個、落在哪一格、地上那一堆的編號
function island_actors.do_put_down(st, entry, n)
	st.act = { kind = "idle" }
	local old_call = type(entry) == "string"
	if old_call then
		-- 【相容，待收尾移除】perceive.lua（子任務 1）的呼叫點還是舊的 (st, 物品名, 個數)：轉成新的；回報也照舊的講
		local itemname = entry
		entry = island_actors.held_entry(st, function(name) return name == itemname end, true)
		if not entry then
			st.wake = island_actors.worn_refusal(st, itemname, "沒放下") or "身上沒有那樣東西"
			return
		end
		n = math.min(n or held_count(st, itemname), entry.count or 1)
	end
	local itemname = entry.name
	if entry.worn then
		st.wake = island_actors.worn_refusal(st, itemname, "沒放下")
		return
	end
	local c = take_n(st, entry, math.min(n, entry.count or 1))
	local pos = st.obj:get_pos()
	local obj = island_items.drop(pos, itemname, c.count, c.used, c.hw, c.no)
	st.wake = "放下了" .. island_actors.item_zh(itemname)
	if not old_call then
		st.wake = st.wake .. " " .. c.count .. " 個" .. Rf.say.now_at(pos, Rf.dropped_no(obj, pos, itemname, c.no))
	end
end

-- 睡（SPEC §4.3 休息/睡）：原地躺下。什麼時候都可以躺，不夠睏就睡不著
function island_actors.do_sleep(st)
	if st.body and st.body.fatigue <= island_body.sleep_wake_at(island_actors.light_at(st.obj:get_pos())) then
		st.wake = "不夠睏，躺下也睡不著"
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "sleep" }
	-- 人躺平了，點選範圍也要跟著躺平，不然觀察者點不到睡著的人
	st.obj:set_properties({ nametag = island_actors.label(st) .. "（睡著）" })
	island_actors.pose(st, true) -- 躺平（臉朝上）；醒來由 step() 恢復站姿
end

-- target 寫了空著的草蓆、床（bed 群組）＝躺到上面去睡；沒寫＝原地躺下。世界不替他找床（D70）
local BED_SPOT_M = 0.7 -- 別人離床心這麼近就算那張床有人（公尺）
island_actors.ACT.sleep = function(st, intent)
	local q = Rf.query(st, intent, "sleep")
	local t = q:target({ optional = true })
	if not t then
		if q.err then
			return q:fail()
		end
		return island_actors.do_sleep(st)
	end
	local b, name = node_of(t)
	if not b or core.get_item_group(name, "bed") == 0 then
		return q:wrong(t)
	end
	if not q:reach(t) then
		return q:fail()
	end
	for _, other in pairs(island_actors.all()) do
		local op = other.id ~= st.id and not other.dead and island_actors.pos_of(other)
		if op and math.abs(op.x - b.x) < BED_SPOT_M and math.abs(op.z - b.z) < BED_SPOT_M and math.abs(op.y - b.y) < 1.5 then
			return q:fact(t, "上已經有人躺著")
		end
	end
	if st.body and st.body.fatigue <= island_body.sleep_wake_at(island_actors.light_at(st.obj:get_pos())) then
		return q:plain("不夠睏，躺下也睡不著")
	end
	-- 躺到那一張上面：伸手搆得到的那一兩步是這個動作本身
	island_actors.walk_to(st, { x = b.x, y = st.obj:get_pos().y, z = b.z },
		{ kind = "busy", effort = island_actors.EFFORT.rest, left = 0, done = island_actors.do_sleep })
end

-- ------------------------------------------------------------------
-- 農事、捕魚（SPEC §4.3、§3.5.2）
-- ------------------------------------------------------------------
-- 模擬分鐘 → 模擬秒
local function sim_min(m)
	return m * 60
end

-- 一個動作分好幾步用同一件工具（整地一格一格、捕魚一網一網）：沒用過的工具用了第一步就成了「用過的那一件」，
-- 再拿快照那一行（沒用過的那一疊）去找就找不到了。所以第一步用那一行找，之後認動作上記的那一筆（還在身上才算）
local function tool_now(st, a, thing)
	if a.tool_e == nil then
		return Rf.entry(st, thing)
	end
	for _, it in ipairs(st.held) do
		if it == a.tool_e then
			return it
		end
	end
	return nil
end
-- 磨損一步並記下用的是哪一筆（從一疊裡分出來用的那一件是 wear_tool 新加在身上最後的那一筆）。回傳 true＝用壞了
local function tool_wear(st, a, entry, minutes)
	local stack = (entry.count or 1) > 1
	local broke = island_actors.wear_tool(st, entry, minutes)
	a.tool_e = stack and st.held[#st.held] or entry
	return broke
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


-- 整地（SPEC §4.3 耕作）：at＝從哪一格整起（要伸手搆得到），由近到遠整鋤頭搆得到的那一塊；
-- with＝鋤頭那一行；不寫＝空手（他寫的，不是世界挑的——身上有鋤頭也不替他用；回報照實講是空手）
island_actors.ACT.till = function(st, intent)
	local q = Rf.query(st, intent, "till")
	local got = with_roles(q, { { id = "hoe", zh = "鋤頭", is = function(t) return in_group(item_of(t), "hoe") end, optional = true } })
	if not got or (got.hoe and not q:on_me(got.hoe)) then
		return q:fail()
	end
	local at = q:at()
	if not at or not q:reach_at(at) then
		return q:fail()
	end
	local center = ground_of(at)
	local todo = cells_around(center, REACH_TILL, island_farm.can_till, TILL_MAX)
	if #todo == 0 then
		return q:at_fact(at, "一帶沒有能整成田的地")
	end
	local hoe = got.hoe
	local per = sim_min(island_farm.TILL_MIN_PER_M2) * (hoe and 1 or island_farm.TILL_NO_HOE_FACTOR)
	local cell_min = hoe and island_farm.TILL_MIN_PER_M2 -- 鋤頭每整一格磨損這麼多分鐘的工
	st.act = {
		kind = "work", effort = island_actors.EFFORT.till, zh = "在翻土整地", todo = todo, i = 1, per = per, left = per, n = 0,
		hand = hoe and hoe.name or nil,
		each = function(st2, p, a)
			if island_farm.till(p) then
				a.n = a.n + 1
				-- 鋤頭用壞了（或不在手上了）就停在這裡，整好的留著
				local entry = hoe and tool_now(st2, a, hoe)
				if hoe and (not entry or tool_wear(st2, a, entry, cell_min)) then
					a.stopped, a.i = true, #a.todo
				end
			end
		end,
		finish = function(st2, a)
			island_actors.log_event(st2, "整了 " .. a.n .. " 格地")
			island_core.event("till", { who = st2.name, n = a.n })
			local where = Rf.xyz(at) .. " 一帶"
			return a.stopped and ("把" .. where .. "的地翻鬆了一部分（" .. a.n .. " 格），沒有整完")
				or hoe and ("用鋤頭把" .. where .. "的地翻鬆、整成田了（" .. a.n .. " 格）")
				or ("空手把" .. where .. "的地翻鬆、整成田了（" .. a.n .. " 格），費了很大的勁")
		end,
	}
end

-- 種子那一樣物品 → 種的是哪一種作物（island_farm.CROPS 的 seed 欄）
local CROP_OF_SEED
local function crop_of_seed(name)
	if not CROP_OF_SEED then
		CROP_OF_SEED = {}
		for id, crop in pairs(island_farm.CROPS) do
			CROP_OF_SEED[crop.seed] = id
		end
	end
	return CROP_OF_SEED[name]
end

-- 種（SPEC §4.3 耕作）：target＝身上那一行種子（一份），to＝整好的空田那一行（要伸手搆得到）。
-- 世界不從身上替他挑一種來種
island_actors.ACT.sow = function(st, intent)
	local q = Rf.query(st, intent, "sow")
	local seed = q:target()
	if not seed then
		return q:fail()
	end
	local crop_id = item_of(seed) and crop_of_seed(seed.name)
	if not crop_id then
		return q:wrong(seed)
	end
	if not q:on_me(seed) then
		return q:fail()
	end
	local crop = island_farm.CROPS[crop_id]
	local field = q:to()
	if not field then
		if not q.err or not tostring(intent.to or ""):match("%S") then
			q:empty("to")
		end
		return q:fail()
	end
	local fp = field.kind == "field" and Rf.where(field)
	if not fp or not island_farm.can_sow(fp) then
		return q:wrong(field, "整好的空田")
	end
	if not q:reach(field) then
		return q:fail()
	end
	local todo = cells_around(fp, REACH_FIELD, island_farm.can_sow, crop.m2_per_seed)
	local per = sim_min(island_farm.SOW_MIN_PER_M2)
	-- 一份種子撒這一片；地不夠大就是撒得密，不會多收
	take_n(st, Rf.entry(st, seed), 1)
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

-- 收成（SPEC §4.3 耕作）：target＝田裡的作物那一行（要伸手搆得到）；收的就是那一行的那一種
-- （枯死的作物那一行＝拔掉枯的），世界不把身邊別種熟了的一起收
island_actors.ACT.harvest = function(st, intent)
	local q = Rf.query(st, intent, "harvest")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local fp = t.kind == "field" and Rf.where(t)
	local first = fp and core.registered_nodes[island_farm.update(fp)]
	if not (first and (first.groups.crop or 0) > 0) then
		return q:wrong(t)
	end
	if not q:reach(t) then
		return q:fail()
	end
	local want = first._crop -- 枯死的作物沒有 _crop
	local unripe = false
	local todo = cells_around(fp, REACH_FIELD, function(p)
		local def = core.registered_nodes[core.get_node(p).name]
		if not (def and def.groups and (def.groups.crop or 0) > 0) then
			return false
		end
		def = core.registered_nodes[island_farm.update(p)]
		if def._crop ~= want then
			return false
		end
		if def._stage == 4 or def._stage == 0 then -- 熟了的要收，枯了的要拔
			return true
		end
		unripe = true
		return false
	end, HARVEST_MAX)
	if #todo == 0 then
		return q:fact(t, unripe and "還沒熟，收不得" or "沒有能收的")
	end
	local crop = want and island_farm.CROPS[want]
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
			local c = island_farm.CROPS[a.crop or want]
			local zh = c.zh
			island_actors.log_event(st2, ("收了%s %d 格，得%s %d %s"):format(zh, a.n,
				a.got_item and short_zh(a.got_item) or "", a.got, c.unit or "斤"))
			island_core.event("harvest", { who = st2.name, crop = a.crop, cells = a.n, jin = a.got })
			island_actors.remember(st2, "我收成了" .. zh)
			return "把身邊熟了的" .. zh .. "收下來了"
		end,
	}
end

-- 捕魚（SPEC §4.3）：target＝看得到的那一群魚（10 m 內，island_refs 的數）；with＝漁網或尖竹竿那一行，不寫＝徒手
-- （他寫的，不是世界挑的）。撈到多少看那群魚還有多少、用什麼傢伙、做了多久（「漁獲量連動近岸魚群」）
local FISH_CAST_MIN = 5   -- 一次下網／出手幾分鐘
local FISH_CASTS = 6      -- 一輪幾次（共半小時），之後停下來重新想
local FISH_KG_EACH = 0.6  -- 一條（一斤）
local FISH_WATER_M = 3    -- 人離水幾格內才下得了手（公尺；魚群搆得到、人卻站在離水遠的岸上＝下不了網）
local FISH_GONE_KG = 0.01 -- 那一群剩不到這麼多＝撈光了（公斤；跟 island_animals.school_near 同一條線）
-- 那一隻是不是魚群（物種資料的 school 欄）
local function is_school(le)
	local sp = island_animals.SPECIES[le._sp or ""]
	return sp ~= nil and sp.school ~= nil
end
-- 傢伙的群組 → 算漁獲用哪一種方法（island_animals 的 school.q 的鍵）、做的時候觀察者看到什麼
local FISH_GEAR = {
	{ group = "net", method = "net", zh = "在水邊撒網" },
	{ group = "spear", method = "spear", zh = "拿著尖竹竿在水邊刺魚" },
}

island_actors.ACT.fish = function(st, intent)
	local q = Rf.query(st, intent, "fish")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local school = Rf.animal(t)
	if not (school and is_school(school)) then
		return q:wrong(t)
	end
	local got = with_roles(q, { { id = "gear", zh = "漁網或尖竹竿", optional = true, is = function(th)
		for _, g in ipairs(FISH_GEAR) do
			if in_group(item_of(th), g.group) then
				return true
			end
		end
		return false
	end } })
	if not got or (got.gear and not q:on_me(got.gear)) or not q:reach(t) then
		return q:fail()
	end
	local here = st.obj:get_pos()
	if not (water_near(here, FISH_WATER_M, FRESH) or water_near(here, FISH_WATER_M, SEAW)) then
		return q:plain(("身邊 %d 公尺內沒有水"):format(FISH_WATER_M))
	end
	local gear = got.gear
	local how = { method = "hand", zh = "在水裡徒手摸魚" }
	for _, g in ipairs(FISH_GEAR) do
		if gear and in_group(gear.name, g.group) then
			how = g
			break
		end
	end
	local todo = {}
	for i = 1, FISH_CASTS do
		todo[i] = {}
	end
	local per = sim_min(FISH_CAST_MIN)
	local reach_m = q.A.reach_m
	st.fish_frac = st.fish_frac or 0
	st.act = {
		kind = "work", effort = island_actors.EFFORT.fish, todo = todo, i = 1, per = per, left = per, got = 0,
		hand = gear and gear.name or nil, zh = how.zh,
		each = function(st2, _, a)
			-- 只撈寫的那一群：游遠了、撈光了，這一輪就到這裡（不換另一群）
			local le = Rf.animal(t)
			local sp = le and le.object:get_pos()
			if not sp or vector.distance(st2.obj:get_pos(), sp) >= reach_m or (le._kg or 0) <= FISH_GONE_KG then
				a.away, a.i = true, #a.todo
				return
			end
			-- 網、尖竹竿每出手一次磨損一次的工時；用壞了（或不在手上了）這一輪就到這裡
			local entry = gear and tool_now(st2, a, gear)
			if gear and not entry then
				a.i = #a.todo
				return
			end
			st2.fish_frac = st2.fish_frac + island_animals.fish(le, how.method, FISH_CAST_MIN / 60)
			local n = math.floor(st2.fish_frac / FISH_KG_EACH + 1e-9)
			if n > 0 then
				st2.fish_frac = st2.fish_frac - n * FISH_KG_EACH
				island_actors.add_to_held(st2, "island_items:fish_raw", n)
				a.got = a.got + n
			end
			if entry and tool_wear(st2, a, entry, FISH_CAST_MIN) then
				a.i = #a.todo
			end
		end,
		finish = function(st2, a)
			island_core.event("fish", { who = st2.name, method = how.method, n = a.got })
			local by = gear and ("用" .. short_zh(gear.name)) or "空手"
			local away = a.away and "，那群魚游遠了" or ""
			if a.got > 0 then
				island_actors.log_event(st2, "捕到魚 " .. a.got .. " 條")
				return by .. "忙了半天，捕到了魚 " .. a.got .. " 條" .. away
			end
			return by .. "忙了半天，一條也沒捕到" .. away
		end,
	}
end

-- ------------------------------------------------------------------
-- 挖井（SPEC §4.5 第二批）：一輪一輪往下挖，進度記在那一格上；挖到見水的深度就是一口井。
-- 深度、工時、一輪多久都在 island_nodes:well_pit 的 _well 裡。
-- dig 的 target 寫開井的做法編號＋at＝在那一格的地面開挖；target 寫挖到一半的井的編號＝接著挖那一口
-- ------------------------------------------------------------------
dig_well = function(st, q, at, pit_t)
	local cell = at
	if not pit_t then
		cell = ground_of(at)
		local name = core.get_node(cell).name
		if WELL[name] then
			return q:at_fact(at, "已經是一口出水的井了")
		elseif core.get_item_group(name, "well_pit") == 0
			and (not DIGGABLE[name] or solid_at(vector.offset(cell, 0, 1, 0))) then
			return q:at_fact(at, "不是好挖的土，挖不了井")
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
			local tail = Rf.say.now_at(cell, Rf.cell_no(cell))
			return a.water and ("挖到水了，井底滲出清水" .. tail)
				or a.gone and "那口挖到一半的井不在了"
				or ("往下挖了一陣，還沒見到水" .. tail)
		end,
	}
end

-- ------------------------------------------------------------------
-- 炭坑（SPEC §3.5.3 燒炭）。數字都在 island_items.CHARCOAL
--   dig 的 target 寫挖炭坑的做法編號＋at＝在那一格的地面挖一個炭坑（挖出來的一擔土到手上，蓋坑就用它）
--   dig 的 target 寫蓋著土的炭坑的編號＝扒開取炭（燒滿時數、沒被雨沖開＝整坑的炭；太早開、被雨沖開過＝只剩燒成的那幾成）
-- ------------------------------------------------------------------
dig_pit = function(st, q, at)
	local C = island_items.CHARCOAL
	local cell = ground_of(at)
	local name = core.get_node(cell).name
	if name == C.pit or name == C.pit_lit then
		return q:at_fact(at, "已經是一個炭坑了")
	elseif not DIGGABLE[name] or solid_at(vector.offset(cell, 0, 1, 0)) then
		return q:at_fact(at, "不是好挖的土，挖不了炭坑")
	end
	-- 一立方公尺的坑跟挖一格土一樣算工
	st.act = { kind = "busy", effort = island_actors.EFFORT.dig, left = DIG_S, done = function(st2)
		if not DIGGABLE[core.get_node(cell).name] then
			st2.wake = Rf.say.at_fact(at, "已經挖不了了", q:undone_zh())
			return
		end
		core.set_node(cell, { name = C.pit })
		-- 挖坑挖出來的是蓋坑用的那一擔土（不管那一格原本是沙還是黏土：SPEC §3.5.3 燒炭）
		island_actors.add_to_held(st2, C.cover, 1)
		st2.wake = "挖好了一個炭坑" .. Rf.say.now_at(cell, Rf.cell_no(cell))
		island_actors.log_event(st2, "挖了炭坑")
	end }
end

open_pit = function(st, _, lit)
	local C = island_items.CHARCOAL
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
end

-- ------------------------------------------------------------------
-- 刻字（write，SPEC §4.3）：target＝那塊木牌的編號，with＝刀或斧頭那一行，text＝要刻的字。
-- 刻什麼由角色決定（D23），世界只照刻、照實回報；世界不替他找另一塊空白的木牌
-- ------------------------------------------------------------------
island_actors.ACT.write = function(st, intent)
	local SG = island_nodes.SIGN
	local q = Rf.query(st, intent, "write")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local at, name = node_of(t)
	if not at or core.get_item_group(name, "sign") == 0 then
		return q:wrong(t)
	end
	local got = { blade = with_one(q, "刀或斧頭", function(th) return in_group(item_of(th), "blade") end) }
	if not got.blade or not q:on_me(got.blade) or not q:reach(t) then
		return q:fail()
	end
	-- 前後的空白、引號不算字
	local text = tostring(intent.text or ""):gsub("^[%s「『\"]+", ""):gsub("[%s」』\"]+$", "")
	if text == "" then
		q:empty("text")
		return q:fail()
	end
	if core.get_meta(at):get_string("text") ~= "" then
		return q:fact(t, "已經刻了字，刻了就改不掉")
	end
	local n = utf8_len(text)
	if n > SG.max_chars then
		return q:fact(t, ("刻不下這麼多字（最多 %d 個字，這句有 %d 個）"):format(SG.max_chars, n))
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.write, left = n * SG.mins_per_char * 60, hand = got.blade.name, done = function(st2)
		local def = def_at(at)
		local blade = Rf.entry(st2, got.blade)
		if not (def and (def.groups.sign or 0) > 0) then
			st2.wake = Rf.say.gone(t, q:undone_zh())
		elseif core.get_meta(at):get_string("text") ~= "" then
			st2.wake = Rf.say.fact(t, "已經被人刻了字", q:undone_zh())
		elseif not blade then
			st2.wake = Rf.say.gone(got.blade, q:undone_zh())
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
