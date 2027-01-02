-- 打（attack，SPEC §4.3 攻擊、§4.1 受傷與失血；D43）：追上去一下一下打，對象是人或動物。
-- 這裡只有動作的執行與後果：誰被打中哪裡、傷成怎樣由 island_body/injury.lua 算；
-- 被打的人要怎麼反應、旁邊的人要不要管，世界一概不替他們做（第一原則）。
-- with 寫的是射的東西（弓；island_items.RANGED）＝站在原地一箭一箭放，不追；射中了走的是同一個受傷模型。
-- 火繩槍、石英鳥槍是同一張表的另外兩列：一樣站在原地放，另外要火藥、彈丸、點火（SPEC §3.5.1「火藥與鳥槍」）。
-- 挨打的人身上的護甲（island_items.ARMOR）是 island_body.hit 的一個輸入。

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

-- 火引爆的傷：沒有角色編號，wound_source 會把它當成動物的叫法，所以死因要先認出來
local function fire_blast_wound(w)
	return w.by_name == "火引爆的火藥"
end

-- 死因（只給觀察者與紀錄）：被誰、用什麼打的，從傷口上記的資料組出來
function island_actors.killed_cause(st, how)
	local wounds = st.body and st.body.wounds or {}
	-- 只在這一炸是致死原因時用這個死因；後來另一處傷才致死的，照那一處傷（SPEC §4.1）
	if how == "傷重" then
		local last = wounds[#wounds]
		if last and fire_blast_wound(last) then
			return "被火引爆的火藥炸死"
		end
	elseif how == "失血" then
		local blast_bleed, other_bleed = false, false
		for _, w in ipairs(wounds) do
			if (w.bleed or 0) > 0 or w.major then
				if fire_blast_wound(w) then
					blast_bleed = true
				else
					other_bleed = true
				end
			end
		end
		if blast_bleed and not other_bleed then
			return "被火引爆的火藥炸死"
		end
	end
	local seen, parts = {}, {}
	local beasts, people = {}, 0
	for _, w in ipairs(wounds) do
		if fire_blast_wound(w) then
			-- 沒有致死就不寫進死因；也不算人、不算動物
		elseif w.by_name and not w.by then
			-- 動物抓咬的傷（沒有「誰的編號」）
			if not seen[w.by_name] then
				seen[w.by_name] = true
				beasts[#beasts + 1] = w.by_name
			end
		elseif w.by_name then
			people = people + 1
			local key = island_body.wound_source(w)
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

-- 這個人醒著嗎（舉著的木盾醒著才擋得了、旁人才看得到舉著；SPEC §3.5.1 護甲）
function island_actors.awake(st)
	local k = st.act and st.act.kind
	return k ~= "sleep" and k ~= "down"
end

-- 這個人穿著的護甲護住了什麼（給 island_body.hit；什麼都沒穿＝nil）
function island_actors.guard_of(st)
	return island_items.guard_of(st.held, island_actors.awake(st))
end

-- 護甲擋了這一下：擋到的每一件各磨損一次（SPEC §3.5.1 護甲），壞了照工具壞掉的規矩回報給穿的人
function island_actors.guard_worn(victim, w)
	local names = w.guard
	w.guard = nil -- 只是這一下傳話用的，不留在傷口上
	for _, name in ipairs(names or {}) do
		local entry = island_actors.worn_entry(victim, name)
		if entry then
			island_actors.wear_tool(victim, entry)
		end
	end
end

local stop, shoot

-- 被打中的人知道什麼（SPEC §4.1 被打的人）：醒著、看得到對方＝知道是誰、用什麼、打中哪裡；
-- 睡著＝被痛醒，只知道哪裡痛；不省人事＝什麼都不知道。每挨一下都打斷他手上的事，讓他重新想
local function struck(victim, st, w, with_zh, verb)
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
			.. (verb or island_body.WOUND_VERB[w.kind]) .. "中" .. part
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

-- 旁邊的人（SPEC §4.1 旁人）：看得到的記住看到了什麼；看不到、在說話聽得到的距離內的聽到聲音（一場只講一次）。
-- 放箭沒有打鬥的聲音：只有看得到的人知道
local function witnesses(st, victim, with_zh, a)
	local verb = a.ranged and a.ranged.verb or "打"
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
				local text = "看到" .. label_for(other, st) .. how_zh(with_zh) .. verb .. label_for(other, victim)
				island_actors.remember(other, text)
				other.wake = other.wake or text
			elseif not a.ranged and vector.distance(op, vp) <= island_actors.HEAR_M and not a.heard_by[other.id] then
				a.heard_by[other.id] = true
				other.heard = other.heard or {}
				other.heard[#other.heard + 1] = island_actors.dir_word(vp.x - op.x, vp.z - op.z)
					.. island_actors.dist_word(vector.distance(op, vp)) .. "傳來打鬥的聲音"
				other.wake = other.wake or "聽到打鬥的聲音"
			end
		end
	end
end

-- 打的人的回報開頭：用什麼、打了幾下、打中哪裡（照打中的先後，同一處只講一次）。
-- 射的：放了幾箭、射中哪裡（一箭都沒中照實講）
local function summary(a)
	local R = a.ranged
	if not R then
		return how_zh(a.with_zh) .. "打了" .. a.label .. " " .. a.n .. " 下，打中" .. table.concat(a.parts, "、")
	end
	-- 槍：動作的字仍是「放」，打中／沒打中寫「打」（SPEC §3.5.1 回報）
	local hitv = R.gun and "打" or R.verb
	return how_zh(a.with_zh) .. R.verb .. "了" .. a.label .. " " .. a.n .. " " .. R.unit .. "，"
		.. (#a.parts > 0 and (hitv .. "中" .. table.concat(a.parts, "、")) or ((a.n > 1 and "都" or "") .. "沒" .. hitv .. "中"))
end

-- 射出去的那幾發後來怎樣（放的人看得到）：折了幾支、幾支落在對方那邊的地上
local function spent(a)
	local out = {}
	if (a.broken or 0) > 0 then
		out[#out + 1] = "折了 " .. a.broken .. " 支"
	end
	if (a.fallen or 0) > 0 then
		out[#out + 1] = "有 " .. a.fallen .. " 支落在" .. a.pron .. "那邊的地上"
	end
	return #out > 0 and ("；" .. a.ranged.verb .. "出去的" .. a.ammo_zh .. table.concat(out, "、")) or ""
end

function stop(st, a, tail)
	st.act = { kind = "idle" }
	st.wake = (a.n > 0 and (summary(a) .. "，") or "") .. tail .. (a.ranged and spent(a) or "")
	flog("attack_end", { by = who(st), by_id = st.id, target = a.target_log, hits = a.n, result = tail })
end

-- 對方現在看起來怎樣（只有打的人看得到的：站著、搖搖晃晃、倒著）
local function standing(a, body)
	return a.pron .. (body and island_body.staggering(body) and "搖搖晃晃" or "還站著")
end

-- 這一下用的三個固定種子亂數（打中哪裡、是砍是刺、有沒有傷到大血管）；第四、五個給射的用（中不中、箭折不折）；
-- 第六個給槍的點不著（跟中不中各擲一次，SPEC D66）。弓、弩、鏢槍不看第六個，前五個的種子不變
local function rolls(st)
	st.strikes = (st.strikes or 0) + 1
	local seed = st.id * 7919 + st.strikes
	local r = {}
	for i = 1, 6 do
		r[i] = island_clock.rand(seed, RAND_SALT + i - 1)
	end
	return r[1], r[2], r[3], r[4], r[5], r[6]
end
island_actors.fight_rolls = rolls

-- 正在下雨、頭上沒有遮蔽（SPEC §3.5.1 淋雨；雨量跟油燈、露天的火同一條線）
local function raining_unsheltered(pos)
	local mm = island_nodes.LAMP and island_nodes.LAMP.douse_mm_h
	return island_weather and mm and island_weather.rain_rate() >= mm and pos and not island_weather.sheltered(pos)
end

-- 放槍缺什麼、淋雨能不能放。回傳照實講的話；齊了＝nil
-- hold＝還沒開始放（「沒放」）；否則是放到一半（「停手了」）
local function gun_lack(st, R, pos, hold)
	local tail = hold and R.hold_zh or "停手了"
	if island_actors.held_count(st, "island_items:gunpowder") < 1 then
		return "身上沒有火藥，" .. tail
	end
	if R.ignite == "matchcord" and not island_actors.holds(st, "island_items:matchcord_lit") then
		return "火繩沒點著，" .. tail
	end
	if R.ignite == "quartz" and not island_actors.holds(st, "island_items:quartz") then
		return "身上沒有石英，" .. tail
	end
	if island_items.gun_misfire_p(R, raining_unsheltered(pos)) == nil then
		return "淋著雨，火繩點不著，" .. tail
	end
end
-- 測試要在火繩還點著時核對淋雨回報：attack 裝填要 20 秒，會跟熄滅那一步搶
island_actors.gun_lack = gun_lack

-- 看不到這一響、但在聽得到的距離內、醒著的人只聽到方向（SPEC §3.5.1 聲音）。
-- 方向、遠近用既有的 dir_word／dist_word，不另造「南邊」這種講法
function island_actors.hear_bang(at, hear_m, sound_zh, skip)
	if not at or not hear_m then
		return
	end
	local cond = island_actors.sight_cond()
	local skip_pos = skip and island_actors.pos_of(skip)
	for _, other in pairs(island_actors.all()) do
		local op = other ~= skip and island_actors.pos_of(other)
		local k = op and other.act.kind
		if op and other.body and k ~= "sleep" and k ~= "down" then
			local d = vector.distance(op, at)
			local sees = skip_pos and island_actors.sees_person(other, op, skip, skip_pos, cond)
			if d <= hear_m and not sees then
				other.heard = other.heard or {}
				other.heard[#other.heard + 1] = island_actors.dir_word(at.x - op.x, at.z - op.z)
					.. island_actors.dist_word(d) .. "傳來" .. sound_zh
				other.wake = other.wake or ("聽到" .. sound_zh)
			end
		end
	end
end

-- 腳下那一格：跟走路同一格，不用 vector.round（SPEC §3.5.1）
local function foot_cell(pos)
	return { x = math.floor(pos.x + 0.5), y = math.floor(pos.y + 0.51), z = math.floor(pos.z + 0.5) }
end

-- 火引爆時沒有點的人：亂數從位置與時刻來，同一炸同一結果
local function fire_rolls(at, n)
	local seed = math.floor(at.x + 0.5) * 73856093 + math.floor(at.y + 0.5) * 19349663
		+ math.floor(at.z + 0.5) * 83492791 + math.floor(island_clock.now()) + n * 97
	return island_clock.rand(seed, RAND_SALT), island_clock.rand(seed, RAND_SALT + 1),
		island_clock.rand(seed, RAND_SALT + 2)
end

-- 看得到做事的人＝記得是誰（放槍打動物、點爆竹；SPEC §3.5.1 聲音與旁人）
-- 稱呼用旁人自己記得的，跟看到別人打人同一條
function island_actors.see_did(st, with_zh, verb, target_zh)
	local ap = st and island_actors.pos_of(st)
	if not ap then
		return
	end
	local cond = island_actors.sight_cond()
	for _, other in pairs(island_actors.all()) do
		local op = other ~= st and island_actors.pos_of(other)
		local k = op and other.act.kind
		if op and other.body and k ~= "sleep" and k ~= "down"
			and island_actors.sees_person(other, op, st, ap, cond) then
			local text = "看到" .. label_for(other, st) .. how_zh(with_zh) .. verb .. (target_zh or "")
			island_actors.remember(other, text)
			other.wake = other.wake or text
		end
	end
end

-- 點爆竹：看得到點的人＝知道是誰（SPEC §3.5.1）
function island_actors.see_lit(st, zh)
	local ap = st and island_actors.pos_of(st)
	if not ap then
		return
	end
	local cond = island_actors.sight_cond()
	for _, other in pairs(island_actors.all()) do
		local op = other ~= st and island_actors.pos_of(other)
		local k = op and other.act.kind
		if op and other.body and k ~= "sleep" and k ~= "down"
			and island_actors.sees_person(other, op, st, ap, cond) then
			local text = "看到" .. label_for(other, st) .. "點了" .. zh
			island_actors.remember(other, text)
			other.wake = other.wake or text
		end
	end
end

-- 火引爆：醒著、睡著的字跟挨打同一條打斷，但不寫任何人（SPEC §4.1）
local function fire_blast_struck(victim, w)
	local k = victim.act.kind
	if k == "down" then
		return
	end
	local part = island_body.PART_ZH[w.part]
	local text = k == "sleep" and "睡到一半被炸醒了" or ("被火引爆的火藥炸中" .. part)
	if k == "sleep" then
		island_actors.remember(victim, text)
		victim.obj:set_properties({ nametag = island_actors.label(victim) })
	else
		island_actors.remember(victim, text)
	end
	if victim.act.thinking and victim.act.knows_hit then
		if k ~= "sleep" then
			return
		end
	end
	victim.hit_fresh = true
	victim.queue = nil
	if k == "hunt" then
		stop(victim, victim.act, text)
		return
	end
	victim.act = { kind = "idle" }
	victim.wake = text
end

-- 火藥包、火藥桶炸了：同一格與六個面鄰格裡的人、動物走同一個 island_body.hit（SPEC §3.5.1）
-- st＝點的人；火引爆＝nil，不算任何人
function island_actors.detonate(st, at, energy_j)
	local origin = foot_cell(at)
	local cells, hit = {}, island_items.blast_cells(origin)
	for _, c in ipairs(hit) do
		cells[c.x .. "," .. c.y .. "," .. c.z] = true
	end
	local function in_blast(pos)
		local p = pos and foot_cell(pos)
		return p and cells[p.x .. "," .. p.y .. "," .. p.z]
	end
	local props = island_items.blast_props(energy_j)
	local by = st and { id = st.id, name = st.name, with = "火藥" } or { name = "火引爆的火藥" }
	local n = 0
	for _, other in pairs(island_actors.all()) do
		local op = island_actors.pos_of(other)
		if op and other.body and not other.dead and in_blast(op) then
			n = n + 1
			local r1, r2, r3
			if st then
				r1, r2, r3 = rolls(st)
			else
				r1, r2, r3 = fire_rolls(origin, n)
			end
			local w, cause = island_body.hit(other.body, props, r1, r2, r3, by, island_actors.guard_of(other))
			if w then
				island_actors.guard_worn(other, w)
				flog("hit", { by = st and who(st) or "火", by_id = st and st.id, target = who(other),
					with = "火藥", part = w.part, kind = w.kind, dmg = math.floor(w.dmg0 * 100 + 0.5) / 100,
					major = w.major, dead = cause and true or nil,
					guard = w.guard and table.concat(w.guard, "、") or nil })
				island_actors.log_event(other, st and ("被" .. st.name .. "用火藥炸中") or "被火引爆的火藥炸中")
				if cause then
					island_actors.die(other, island_actors.killed_cause(other, "傷重"))
				elseif other.act.kind ~= "down" then
					if st and other == st then
						-- 點的人自己挨炸：傷照算，記得裡不寫「被一個陌生人用火藥炸中」（SPEC §4.1）
					elseif st then
						struck(other, st, w, "火藥", "炸")
					else
						fire_blast_struck(other, w)
					end
					if not island_body.conscious(other.body) then
						island_actors.go_down(other)
					end
				end
			end
		end
	end
	for _, obj in ipairs(core.get_objects_inside_radius(at, 3)) do
		local le = obj:get_luaentity()
		local sp = le and le._sp and island_animals.SPECIES[le._sp]
		-- 魚群不算（跟打獵同一條）
		if le and le._sp and not (sp and sp.school) and in_blast(obj:get_pos()) then
			n = n + 1
			local r1, r2, r3
			if st then
				r1, r2, r3 = rolls(st)
			else
				r1, r2, r3 = fire_rolls(origin, n)
			end
			island_animals.hurt(obj, props, r1, r2, r3, by)
		end
	end
	flog("blast", { by = st and who(st) or "火", by_id = st and st.id, energy_j = energy_j,
		x = origin.x, y = origin.y, z = origin.z })
end

-- 這一下落在對方身上：人和動物同一個受傷模型（人身上的護甲算進去）。回傳傷口、死了沒
local function land(st, a, props, r1, r2, r3)
	local by = { id = st.id, name = st.name, with = a.with_zh }
	if a.victim then
		local w, cause = island_body.hit(a.victim.body, props, r1, r2, r3, by, island_actors.guard_of(a.victim))
		return w, cause ~= nil
	end
	local dead, _, w = island_animals.hurt(a.prey, props, r1, r2, r3, by)
	return w, dead
end

-- 槍和弓射出去之後同一條：用 shot_hit_p 看中不中，中了走 land（SPEC §4.3 攻擊「射」）
local function land_shot(st, a, d, r1, r2, r3, r4)
	local body = a.victim and a.victim.body or island_animals.body_of(a.prey:get_luaentity())
	local p = island_items.shot_hit_p(a.ranged, d, body and body.weight)
	local hit = r4 < p
	local w, dead
	if hit then
		w, dead = land(st, a, island_items.shot_props(a.with, a.ammo), r1, r2, r3)
	end
	return w, dead, hit, p
end

-- 沒射中的那一發，被瞄的人醒著、看得到放箭的人＝知道有人朝他射（只留一句，不打斷手上的事；跟看到別人打人一樣）
local function shot_at(victim, st, a)
	local k = victim.act.kind
	local vp, ap = island_actors.pos_of(victim), island_actors.pos_of(st)
	if k == "down" or k == "sleep" or not (vp and ap)
		or not island_actors.sees_person(victim, vp, st, ap, island_actors.sight_cond()) then
		return
	end
	local hitv = a.ranged.gun and "打" or a.ranged.verb
	local text = label_for(victim, st) .. how_zh(a.with_zh) .. "朝我" .. a.ranged.verb .. "了一" .. a.ranged.unit
		.. "，沒" .. hitv .. "中"
	island_actors.remember(victim, text)
	victim.wake = victim.wake or text
end

-- 放一發（SPEC §4.3 攻擊「射」）：站在原地，搭、拉、瞄、放要 draw_s；要看得到、在射程內、弓和箭都還在。
-- 回傳 went＝這一發放出去了沒（false＝還在拉弓，或已經停手回報過了），以及射中時的傷口、死了沒、弓壞了沒
function shoot(st, a, dt, pos, tp, d)
	local R = a.ranged
	a.cool = a.cool - dt
	if a.cool > 0 then
		return false
	end
	a.cool = R.draw_s
	local cond = island_actors.sight_cond()
	local seen
	if a.victim then
		seen = island_actors.sees_person(st, pos, a.victim, tp, cond)
	else
		seen = island_actors.animal_seen(pos, a.prey:get_luaentity(), cond)
	end
	if not seen then
		stop(st, a, "看不到" .. a.label .. "了，停手了")
		return false
	end
	if d > R.range_m then
		stop(st, a, a.label .. "離得太遠，" .. R.verb .. "不到了，停手了")
		return false
	end
	-- 槍：裝填完才檢查火藥、彈丸、點火、淋雨；點不著不扣火藥和彈丸（SPEC §3.5.1）
	if R.gun then
		local gun = island_actors.entry_by_name(st, a.with)
		if not gun then
			stop(st, a, "手上沒有" .. a.with_zh .. "了，停手了")
			return false
		end
		local lack = gun_lack(st, R, pos, false)
		if lack then
			stop(st, a, lack)
			return false
		end
		local ammo = island_actors.entry_by_name(st, a.ammo)
		if not ammo then
			stop(st, a, "身上沒有" .. (a.ammo_zh or "彈丸") .. "了，停手了")
			return false
		end
		local wet = raining_unsheltered(pos)
		local miss_p = island_items.gun_misfire_p(R, wet)
		local r1, r2, r3, r4, r5, r6 = rolls(st)
		-- 乾天石英點不著的機會是 0：不擲失敗（SPEC【假設】）。淋雨沒遮蔽才擲
		if miss_p and miss_p > 0 and r6 < miss_p then
			stop(st, a, "沒打著火，沒射出")
			return false
		end
		-- 射出去之後才扣火藥×1、彈丸×1；彈丸不掉在地上
		island_actors.take_from_held(st, "island_items:gunpowder", 1)
		island_actors.take_entry(st, ammo)
		local w, dead, hit, p = land_shot(st, a, d, r1, r2, r3, r4)
		flog("shot", { by = who(st), by_id = st.id, target = a.target_log, with = a.with_zh, ammo = a.ammo_zh,
			dist = math.floor(d + 0.5), p = math.floor(p * 100 + 0.5) / 100, hit = hit })
		island_actors.hear_bang(pos, R.hear_m, "一聲槍響", st)
		if not a.victim then
			island_actors.see_did(st, a.with_zh, R.verb, a.label)
		end
		return true, w, dead, island_actors.wear_tool(st, gun)
	end
	-- 擲的（鏢槍）：出去的就是它自己，沒有另一件「弓」
	local bow = not R.thrown and island_actors.entry_by_name(st, a.with)
	if not R.thrown and not bow then
		stop(st, a, "手上沒有" .. a.with_zh .. "了，停手了")
		return false
	end
	local ammo = island_actors.entry_by_name(st, a.ammo)
	if not ammo then
		stop(st, a, "身上沒有" .. a.ammo_zh .. "了，停手了")
		return false
	end
	island_actors.take_entry(st, ammo)
	local r1, r2, r3, r4, r5 = rolls(st)
	local w, dead, hit, p = land_shot(st, a, d, r1, r2, r3, r4)
	-- 這一發後來怎樣：折了，或落在地上（射中的落在對方當時站的地方，沒中的飛過頭落在後面）
	local lands
	if r5 < (hit and R.break_hit or R.break_miss) then
		a.broken = (a.broken or 0) + 1
	else
		a.fallen = (a.fallen or 0) + 1
		lands = hit and tp or vector.add(tp, vector.multiply(
			vector.direction({ x = pos.x, y = 0, z = pos.z }, { x = tp.x, y = 0, z = tp.z }), R.miss_past_m))
		island_items.drop(vector.offset(lands, 0, 0.5, 0), a.ammo, 1)
	end
	flog("shot", { by = who(st), by_id = st.id, target = a.target_log, with = a.with_zh, ammo = a.ammo_zh,
		dist = math.floor(d + 0.5), p = math.floor(p * 100 + 0.5) / 100, hit = hit, broken = lands == nil or nil })
	return true, w, dead, bow and island_actors.wear_tool(st, bow) or false
end

-- 每一小步：追、夠近就揮一下；射的不追，站在原地放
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
	local d = vector.distance(pos, tp)
	obj:set_yaw(core.dir_to_yaw(vector.direction(pos, { x = tp.x, y = pos.y, z = tp.z })))
	local w, dead, broke
	if a.ranged then
		local went
		went, w, dead, broke = shoot(st, a, dt, pos, tp, d)
		if not went then
			return
		end
	else
		a.t = (a.t or 0) + dt
		if a.t > HUNT_GIVE_UP_S then
			stop(st, a, "追了半天追不上，讓" .. a.pron .. "跑了")
			return
		end
		if d > HUNT_LOST_M then
			stop(st, a, a.label .. "跑遠了，追丟了")
			return
		end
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
		local r1, r2, r3 = rolls(st)
		w, dead = land(st, a, props, r1, r2, r3)
		-- 手上的東西每揮中一下磨損一次（SPEC §4.6）；軟的東西打中的是手，不算用它
		broke = entry and props and island_actors.wear_tool(st, entry)
	end
	a.n = a.n + 1
	if w then
		local part_zh = island_body.PART_ZH[w.part]
		if not a.part_seen[part_zh] then
			a.part_seen[part_zh] = true
			a.parts[#a.parts + 1] = part_zh
		end
		flog("hit", { by = who(st), by_id = st.id, target = a.target_log, with = a.with_zh or "徒手",
			part = w.part, kind = w.kind, dmg = math.floor(w.dmg0 * 100 + 0.5) / 100, major = w.major, dead = dead or nil,
			guard = w.guard and table.concat(w.guard, "、") or nil })
	end
	if a.victim then
		local victim = a.victim
		witnesses(st, victim, a.with_zh, a)
		if not w then
			shot_at(victim, st, a)
		else
			island_actors.guard_worn(victim, w)
			if dead then
				island_actors.log_event(st, "打死了" .. victim.name)
				island_actors.die(victim, island_actors.killed_cause(victim, "傷重"))
				stop(st, a, "他倒下，死了")
				return
			end
			struck(victim, st, w, a.with_zh, a.ranged and (a.ranged.gun and "打" or a.ranged.verb))
			if not island_body.conscious(victim.body) then
				island_actors.go_down(victim)
				stop(st, a, "他倒在地上不動了")
				return
			end
		end
	elseif dead then
		island_actors.log_event(st, "獵倒了一隻" .. a.label)
		stop(st, a, "牠倒下了，屍體留在原地")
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

local function idle(st, wake)
	st.wake = wake
	st.act = { kind = "idle" }
end

-- pos＝打的人現在的位置、tp＝對方的位置（射的要先看夠不夠近：太遠就不放，世界不替他走過去）
local function begin(st, a, pos, tp)
	local R = a.ranged
	if R and vector.distance(pos, tp) > R.range_m then
		idle(st, a.label .. "離得太遠，" .. R.verb .. "不到，" .. R.hold_zh)
		return
	end
	a.kind, a.n, a.parts, a.part_seen = "hunt", 0, {}, {}
	a.cool = R and R.draw_s or nil
	st.act = a
	island_actors.log_event(st, (R and ("開始" .. how_zh(a.with_zh) .. R.verb .. a.label)
		or ("開始追打" .. a.label .. "（" .. how_zh(a.with_zh) .. "）")))
	flog("attack_start", { by = who(st), by_id = st.id, target = a.target_log, with = a.with_zh or "徒手",
		ammo = a.ammo_zh, times = a.times < math.huge and a.times or "打到倒下" })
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
	local weapon, ranged, ammo
	if with_txt ~= "" and not is_bare(with_txt) then
		local named
		-- 射的東西先認：with 裡同時寫了弓和箭（「竹弓、鐵鏃箭」）指的是拿弓射，不是拿箭戳
		weapon = island_actors.pick_held(st, with_txt, function(name)
			return island_items.RANGED[name] ~= nil
		end)
		ranged = weapon and island_items.RANGED[weapon]
		if not weapon then
			weapon, named = island_actors.pick_held(st, with_txt)
		end
		if not weapon then
			idle(st, island_actors.report(st, "attack_with", with_txt,
				(named and ("身上沒有" .. named) or island_actors.ACTS_ON.attack_with.unknown) .. "，沒動手"))
			return
		end
	end
	-- 要兩手的（弓、弩）：舉著木盾空不出手，世界不替他收盾（SPEC §3.5.1 護甲）
	local busy, by = island_items.hands_busy(st.held)
	if ranged and ranged.two_hands and busy > 0 then
		idle(st, island_items.WEARABLE[by].state .. island_actors.short_zh(by) .. "，空不出兩手，" .. ranged.hold_zh)
		return
	end
	if ranged and ranged.thrown then
		ammo = weapon -- 擲的：出去的就是它自己
	elseif ranged then
		-- 用哪一種箭：with 裡寫了就用那一種；沒寫＝身上排在最前面的那一種（世界不挑好壞）
		local function is_ammo(name)
			return island_items.is_ammo(name, ranged.ammo)
		end
		ammo = island_actors.pick_held(st, with_txt, is_ammo)
		for _, it in ipairs(st.held) do
			if not ammo and is_ammo(it.name) then
				ammo = it.name
			end
		end
		if not ammo then
			idle(st, "身上沒有" .. (ranged.ammo_lack or ranged.unit) .. "，" .. ranged.hold_zh)
			return
		end
		if ranged.gun then
			local lack = gun_lack(st, ranged, pos, true)
			if lack then
				idle(st, lack)
				return
			end
		end
	end
	local a = { with = weapon, with_zh = weapon and island_actors.short_zh(weapon) or nil,
		ranged = ranged, ammo = ammo, ammo_zh = ammo and island_actors.short_zh(ammo) or nil,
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
			begin(st, a, pos, op)
			return
		end
		if ranged then
			-- 射的不追：看不到就不放（要不要走過去找，由他自己決定）
			idle(st, "看不到" .. label .. "，" .. ranged.hold_zh)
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
		begin(st, a, pos, island_actors.pos_of(near))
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
	begin(st, a, pos, hit.obj:get_pos())
end
