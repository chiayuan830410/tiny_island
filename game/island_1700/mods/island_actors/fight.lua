-- 打（attack，SPEC §4.3 攻擊、§4.1 受傷與失血；D40）：追上去一下一下打，對象是人或動物。
-- 這裡只有動作的執行與後果：誰被打中哪裡、傷成怎樣由 island_body/injury.lua 算；
-- 被打的人要怎麼反應、旁邊的人要不要管，世界一概不替他們做（第一原則）。

local HUNT_GIVE_UP_S = 90    -- 追這麼久還追不上就放棄（模擬秒）
local HUNT_LOST_M = 50       -- 對方跑到這麼遠就追丟了（公尺）
local STRIKE_REACH_M = 1.9   -- 這麼近才打得到（公尺）
local STRIKE_EVERY_S = 1.2   -- 揮一下要多久（模擬秒）
local ANIMAL_M = 40          -- 這麼近的動物才下得了手（公尺）
local RAND_SALT = 4800       -- 打中哪裡、傷成怎樣的固定種子亂數用的鹽
-- 動物的統稱：寫這些字＝在場最近的一隻動物（只會是動物，不會落到人身上）
local GENERIC_ANIMAL = { "獵物", "動物", "野獸" }
-- with 欄寫這些字＝徒手
local BARE_WORDS = { "徒手", "空手", "拳", "手", "腳" }
local STRANGER = "陌生人"
-- times 欄（打幾下）：寫這些字＝一直打到對方倒下
local UNTIL_DOWN_WORDS = { "倒下", "到倒", "不停", "一直" }
local NUM_ZH = { ["一"] = 1, ["二"] = 2, ["兩"] = 2, ["三"] = 3, ["四"] = 4, ["五"] = 5,
	["六"] = 6, ["七"] = 7, ["八"] = 8, ["九"] = 9, ["十"] = 10 }
local DEFAULT_TIMES = 1      -- times 沒寫：打一下就停、回報（最保守；要不要再打由他決定）
island_actors.FIGHT = { reach_m = STRIKE_REACH_M, every_s = STRIKE_EVERY_S, give_up_s = HUNT_GIVE_UP_S }

-- 每件事一行（SPEC §7）：伺服器日誌的 [fight] 與世界資料夾的 events.jsonl，給事後找因果用，角色看不到
local function flog(ev, f)
	f.ev = ev
	f.sim = math.floor(island_clock.now())
	core.log("action", "[fight] " .. core.write_json(f))
	island_core.event("fight", f)
end
island_actors.fight_log = flog

local function who(st)
	return st.name .. "#" .. st.id
end

local function is_bare(text)
	for _, w in ipairs(BARE_WORDS) do
		if text == w or (#w > 3 and text:find(w, 1, true)) then
			return true
		end
	end
	return false
end

-- 死因（只給觀察者與紀錄）：被誰、用什麼打的，從傷口上記的資料組出來
function island_actors.killed_cause(st, how)
	local seen, parts = {}, {}
	local beasts, people = {}, 0
	for _, w in ipairs(st.body and st.body.wounds or {}) do
		if w.by_name and not w.by then
			-- 動物抓咬的傷（沒有「誰的編號」）
			if not seen[w.by_name] then
				seen[w.by_name] = true
				beasts[#beasts + 1] = w.by_name
			end
		elseif w.by_name then
			people = people + 1
			local key = w.by_name .. "#" .. w.by .. (w.with and ("用" .. w.with) or "徒手")
			if not seen[key] then
				seen[key] = true
				parts[#parts + 1] = key
			end
		end
	end
	if people == 0 and #beasts > 0 then
		local by = table.concat(beasts, "、")
		return how == "失血" and ("被" .. by .. "抓咬，失血而死") or ("被" .. by .. "咬死")
	end
	if #parts == 0 then
		return how
	end
	local by = table.concat(parts, "、")
	return how == "失血" and ("被" .. by .. "打傷，失血而死") or ("被" .. by .. "打死")
end

-- 倒在地上不省人事／醒過來（身體結算與挨打的當下都會叫）
function island_actors.go_down(st)
	if st.dead or st.act.kind == "down" then
		return
	end
	island_actors.act_end(st, "倒下了")
	st.act = { kind = "down" }
	st.queue = nil
	if st.obj and st.obj:get_pos() then
		st.obj:set_properties({ nametag = island_actors.label(st) .. "（倒地）" })
		island_actors.pose(st, true)
	end
	island_actors.log_event(st, "倒在地上，不省人事")
	flog("down", { who = who(st), id = st.id, hurt = island_body.hurt_level(st.body), blood = island_body.blood_frac(st.body) })
end

function island_actors.get_up(st)
	st.act = { kind = "idle" }
	st.wake = "醒過來了，人倒在地上"
	if st.obj and st.obj:get_pos() then
		st.obj:set_properties({ nametag = island_actors.label(st) })
	end
	island_actors.log_event(st, "醒過來了")
	flog("up", { who = who(st), id = st.id })
end

-- 別人怎麼稱呼 other（認識＝他記得的稱呼；不認識＝一個陌生人）
local function label_for(viewer, other)
	return viewer.known[other.id] or "一個陌生人"
end

local function how_zh(with_zh)
	return with_zh and ("用" .. with_zh) or "徒手"
end

local stop

-- 被打中的人知道什麼（SPEC §4.1 被打的人）：醒著、看得到對方＝知道是誰、用什麼、打中哪裡；
-- 睡著＝被痛醒，只知道哪裡痛；不省人事＝什麼都不知道。每挨一下都打斷他手上的事，讓他重新想
local function struck(victim, st, w, with_zh)
	local k = victim.act.kind
	if k == "down" then
		return
	end
	local part = island_body.PART_ZH[w.part]
	local text
	if k == "sleep" then
		text = "睡到一半被打醒了，" .. part .. "很痛"
		island_actors.remember(victim, "睡著的時候被人打了")
		victim.obj:set_properties({ nametag = island_actors.label(victim) })
	else
		local vp, ap = island_actors.pos_of(victim), island_actors.pos_of(st)
		local sees = vp and ap and island_actors.sees_person(victim, vp, st, ap, island_actors.sight_cond())
		text = "被" .. (sees and (label_for(victim, st) .. how_zh(with_zh)) or "看不到的人")
			.. island_body.WOUND_VERB[w.kind] .. "中" .. part
		island_actors.remember(victim, text)
	end
	-- 他正在等模型回覆、而且那一問已經是挨打之後才問的：不再作廢（不然一直挨打的人永遠回不了話），
	-- 這一下只進「記得」。island_brain 問的時候把 hit_fresh 收進 act.knows_hit
	if victim.act.thinking and victim.act.knows_hit then
		if k ~= "sleep" then
			return
		end
	end
	victim.hit_fresh = true
	victim.queue = nil
	if k == "hunt" then
		-- 他自己正在打人：一樣停下來，「剛剛」＝他打到哪裡了，接上挨的這一下
		stop(victim, victim.act, text)
		return
	end
	victim.act = { kind = "idle" }
	victim.wake = text
end

-- 旁邊的人（SPEC §4.1 旁人）：看得到的記住看到了什麼；看不到、在說話聽得到的距離內的聽到聲音（一場只講一次）
local function witnesses(st, victim, with_zh, a)
	local vp, ap = island_actors.pos_of(victim), island_actors.pos_of(st)
	if not vp or not ap then
		return
	end
	local cond = island_actors.sight_cond()
	a.heard_by = a.heard_by or {}
	for _, other in pairs(island_actors.all()) do
		local op = other ~= st and other ~= victim and island_actors.pos_of(other)
		local k = op and other.act.kind
		if op and other.body and k ~= "sleep" and k ~= "down" then
			if island_actors.sees_person(other, op, victim, vp, cond) or island_actors.sees_person(other, op, st, ap, cond) then
				local text = "看到" .. label_for(other, st) .. how_zh(with_zh) .. "打" .. label_for(other, victim)
				island_actors.remember(other, text)
				other.wake = other.wake or text
			elseif vector.distance(op, vp) <= island_actors.HEAR_M and not a.heard_by[other.id] then
				a.heard_by[other.id] = true
				other.heard = other.heard or {}
				other.heard[#other.heard + 1] = island_actors.dir_word(vp.x - op.x, vp.z - op.z)
					.. island_actors.dist_word(vector.distance(op, vp)) .. "傳來打鬥的聲音"
				other.wake = other.wake or "聽到打鬥的聲音"
			end
		end
	end
end

-- 打的人的回報開頭：用什麼、打了幾下、打中哪裡（照打中的先後，同一處只講一次）
local function summary(a)
	return how_zh(a.with_zh) .. "打了" .. a.label .. " " .. a.n .. " 下，打中" .. table.concat(a.parts, "、")
end

function stop(st, a, tail)
	st.act = { kind = "idle" }
	st.wake = (a.n > 0 and (summary(a) .. "，") or "") .. tail
	flog("attack_end", { by = who(st), by_id = st.id, target = a.target_log, hits = a.n, result = tail })
end

-- 對方現在看起來怎樣（只有打的人看得到的：站著、搖搖晃晃、倒著）
local function standing(a, body)
	return a.pron .. (body and island_body.staggering(body) and "搖搖晃晃" or "還站著")
end

-- 每一小步：追、夠近就揮一下
function island_actors.fight_step(st, a, dt, pos)
	local obj = st.obj
	local tp
	if a.victim then
		tp = island_actors.pos_of(a.victim)
	else
		tp = a.prey:get_pos()
	end
	if not tp then
		stop(st, a, a.label .. "不見了")
		return
	end
	a.t = (a.t or 0) + dt
	local d = vector.distance(pos, tp)
	if a.t > HUNT_GIVE_UP_S then
		stop(st, a, "追了半天追不上，讓" .. a.pron .. "跑了")
		return
	end
	if d > HUNT_LOST_M then
		stop(st, a, a.label .. "跑遠了，追丟了")
		return
	end
	obj:set_yaw(core.dir_to_yaw(vector.direction(pos, { x = tp.x, y = pos.y, z = tp.z })))
	a.cool = (a.cool or 0) - dt
	if d >= STRIKE_REACH_M then
		-- 用跑的；體力差、受了傷跑不快。只追到打得到的距離，不衝過頭
		-- 速度問 island_pace（SPEC §3.1）：全力跑撐不了多久，力氣用完只剩小跑
		local hd = math.sqrt((tp.x - pos.x) ^ 2 + (tp.z - pos.z) ^ 2)
		local go = math.min(hd, d - STRIKE_REACH_M * 0.8)
		if go > 0 then
			local k = go / hd
			local np = island_move.advance(pos, pos.x + (tp.x - pos.x) * k, pos.z + (tp.z - pos.z) * k,
				dt, island_actors.BODY, island_actors.pace_of(st, pos, true))
			obj:move_to(np, true)
			st.last_pos = np
		end
		st.wind = math.max(0, (st.wind or island_pace.CFG.run_wind_s) - dt)
		return
	end
	if a.cool > 0 then
		return
	end
	a.cool = STRIKE_EVERY_S
	-- 手上那一樣還在不在（壞了、不見了就停手：世界不替他換一樣）
	local entry = a.with and island_actors.entry_by_name(st, a.with)
	if a.with and not entry then
		stop(st, a, "手上沒有" .. a.with_zh .. "了，停手了")
		return
	end
	local props = a.with and island_items.strike_props(a.with)
	st.strikes = (st.strikes or 0) + 1
	local seed = st.id * 7919 + st.strikes
	local r1, r2, r3 = island_clock.rand(seed, RAND_SALT), island_clock.rand(seed, RAND_SALT + 1),
		island_clock.rand(seed, RAND_SALT + 2)
	local by = { id = st.id, name = st.name, with = a.with_zh }
	local w, dead
	if a.victim then
		local cause
		w, cause = island_body.hit(a.victim.body, props, r1, r2, r3, by)
		dead = cause ~= nil
	else
		local _
		dead, _, w = island_animals.hurt(a.prey, props, r1, r2, r3, by)
	end
	a.n = a.n + 1
	local part_zh = island_body.PART_ZH[w.part]
	if not a.part_seen[part_zh] then
		a.part_seen[part_zh] = true
		a.parts[#a.parts + 1] = part_zh
	end
	flog("hit", { by = who(st), by_id = st.id, target = a.target_log, with = a.with_zh or "徒手",
		part = w.part, kind = w.kind, dmg = math.floor(w.dmg0 * 100 + 0.5) / 100, major = w.major, dead = dead or nil })
	-- 手上的東西每揮中一下磨損一次（SPEC §4.6）；軟的東西打中的是手，不算用它
	local broke = entry and props and island_actors.wear_tool(st, entry)
	if a.victim then
		local victim = a.victim
		witnesses(st, victim, a.with_zh, a)
		if dead then
			island_actors.log_event(st, "打死了" .. victim.name)
			island_actors.die(victim, island_actors.killed_cause(victim, "傷重"))
			stop(st, a, "他倒下，死了")
			return
		end
		struck(victim, st, w, a.with_zh)
		if not island_body.conscious(victim.body) then
			island_actors.go_down(victim)
			stop(st, a, "他倒在地上不動了")
			return
		end
	elseif dead then
		island_actors.log_event(st, "獵倒了一隻" .. a.label)
		stop(st, a, "牠倒下了，東西散落在地上")
		return
	end
	-- 被打的人剛剛可能把他也打停了（兩邊互打）：那就已經回報過了
	if st.act ~= a then
		return
	end
	local body = a.victim and a.victim.body or island_animals.body_of(a.prey:get_luaentity())
	if not a.victim and body and not island_body.conscious(body) then
		stop(st, a, "牠倒在地上不動了")
		return
	end
	if broke and not island_actors.entry_by_name(st, a.with) then
		stop(st, a, standing(a, body) .. "；手上沒有" .. a.with_zh .. "了，停手了")
		return
	end
	-- 打完他寫的那幾下就停：把看得到的結果告訴他，要不要再打由他下一輪決定
	if a.n >= a.times then
		stop(st, a, standing(a, body))
	end
end

local function begin(st, a)
	a.kind, a.n, a.parts, a.part_seen = "hunt", 0, {}, {}
	st.act = a
	island_actors.log_event(st, "開始追打" .. a.label .. "（" .. how_zh(a.with_zh) .. "）")
	flog("attack_start", { by = who(st), by_id = st.id, target = a.target_log, with = a.with_zh or "徒手",
		times = a.times < math.huge and a.times or "打到倒下" })
end

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
end

-- 看得到的、不認識的人裡最近的那位（「陌生人」這個寫法指的人；止血也用）
function island_actors.nearest_stranger(st, pos)
	local cond = island_actors.sight_cond()
	local near, nd
	for _, other in pairs(island_actors.all()) do
		local op = other.id ~= st.id and not st.known[other.id] and island_actors.pos_of(other)
		if op and island_actors.sees_person(st, pos, other, op, cond) and (not nd or vector.distance(pos, op) < nd) then
			near, nd = other, vector.distance(pos, op)
		end
	end
	return near
end

-- times 欄寫的是幾下：數字、國字數字；「打到倒下」＝math.huge；沒寫＝一下；看不出來＝nil
local function parse_times(text)
	text = tostring(text or "")
	if text == "" then
		return DEFAULT_TIMES
	end
	for _, w in ipairs(UNTIL_DOWN_WORDS) do
		if text:find(w, 1, true) then
			return math.huge
		end
	end
	local n = tonumber(text:match("%d+"))
	if not n then
		for zh, v in pairs(NUM_ZH) do
			if text:find(zh, 1, true) and (not n or v > n) then
				n = v
			end
		end
	end
	return n and n >= 1 and math.floor(n) or nil
end
island_actors.parse_times = parse_times

-- attack 落地。target＝打誰、打什麼（一定要寫）；with＝用身上哪一樣（不寫＝徒手）；times＝打幾下（不寫＝一下）
function island_actors.do_attack(st, intent, pos)
	local target, with_txt = intent.target or "", intent.with or ""
	-- 用什麼打：指名了卻不在身上＝照實講，不改成徒手、不換別的
	local weapon
	if with_txt ~= "" and not is_bare(with_txt) then
		local named
		weapon, named = island_actors.pick_held(st, with_txt)
		if not weapon then
			idle(st, island_actors.report(st, "attack_with", with_txt,
				(named and ("身上沒有" .. named) or island_actors.ACTS_ON.attack_with.unknown) .. "，沒動手"))
			return
		end
	end
	local a = { with = weapon, with_zh = weapon and island_actors.short_zh(weapon) or nil,
		times = parse_times(intent.times) }
	if target == "" then
		idle(st, "沒寫要打誰、打什麼，沒動手")
		return
	end
	if not a.times then
		idle(st, "看不出要打幾下，沒動手")
		return
	end
	local cond = island_actors.sight_cond()
	-- 認得的人：寫他的稱呼。看得到＝追上去；看不到＝走到最後看到他的地方（跟走向人、給東西同一套）
	local person = island_actors.find_person(st, target)
	if person then
		local label = st.known[person.id]
		if st.dead_seen and st.dead_seen[person.id] then
			idle(st, label .. "已經死了，沒動手")
			return
		end
		local op = island_actors.pos_of(person)
		if op and island_actors.sees_person(st, pos, person, op, cond) then
			a.victim, a.label, a.pron, a.target_log = person, label, "他", who(person)
			begin(st, a)
			return
		end
		local how = island_actors.approach(st, pos, person, intent, STRIKE_REACH_M)
		if how == "lost" then
			idle(st, "走到最後看到" .. label .. "的地方，沒看到他，沒動手")
		elseif how == "unknown" then
			idle(st, "不知道" .. label .. "現在在哪裡，沒動手")
		end
		return
	end
	-- 不認識的人：寫「陌生人」＝看得到的裡面最近那位
	if target:find(STRANGER, 1, true) then
		local near = island_actors.nearest_stranger(st, pos)
		if not near then
			idle(st, "附近沒看到陌生人，沒動手")
			return
		end
		a.victim, a.label, a.pron, a.target_log = near, "那個陌生人", "他", who(near)
		begin(st, a)
		return
	end
	-- 動物：指名的那一種裡最近的；寫統稱＝最近的一隻。魚群不是一隻一隻打的（那是 fish）
	local near = {}
	for _, ent in pairs(core.luaentities) do
		local id = (ent.name or ""):match("^island_animals:(%w+)$")
		local sp = id and island_animals.SPECIES[id]
		local op = sp and not sp.school and ent.object:get_pos()
		local d = op and vector.distance(pos, op)
		-- 只追看得到、認得出是哪一種的（跟「看到」欄同一個函式，SPEC §4.2 認出級、§4.3「自動走過去」）
		if d and d <= ANIMAL_M and island_actors.animal_seen(pos, ent, cond) then
			near[#near + 1] = { obj = ent.object, id = id, d = d }
		end
	end
	table.sort(near, function(x, y) return x.d < y.d end)
	local ids = {}
	for i, n in ipairs(near) do
		ids[i] = n.id
	end
	local i, named = island_actors.pick_named(target, island_actors.animal_entries(), ids,
		{ extra = island_actors.item_vocab() })
	if named then
		idle(st, "附近沒看到" .. named)
		return
	end
	if not i then
		if next(island_actors.mentions(target, { { key = 1, names = GENERIC_ANIMAL } }, island_actors.item_vocab())) then
			i = 1
			if not near[1] then
				idle(st, "附近沒看到能下手的獵物")
				return
			end
		else
			-- 寫了、卻不是認得的人也不是哪一種動物：在場的別的東西照實講它在哪，認不出的字也照實講
			idle(st, island_actors.unresolved(st, "attack", target, nil) or island_actors.ACTS_ON.attack.unknown)
			return
		end
	end
	local hit = near[i]
	a.prey, a.label, a.pron = hit.obj, island_animals.SPECIES[hit.id].zh, "牠"
	a.target_log = a.label
	begin(st, a)
end
