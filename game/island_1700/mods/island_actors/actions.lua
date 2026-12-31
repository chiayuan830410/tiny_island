-- 動作集（SPEC §4.3）：每個動作是可見過程，後果由世界計算。
-- 身體掛在每個角色上，照 island_body 逐秒推進（模擬倍速見 island_body.SIM_RATE）。

local SIM_RATE = island_body.SIM_RATE

-- 物品中文名（顯示與 target 解析用）
local ITEM_ZH = {}
core.register_on_mods_loaded(function()
	for name, def in pairs(core.registered_craftitems) do
		if name:find("^island_items:") then
			ITEM_ZH[name] = def.description
		end
	end
end)
island_actors.item_zh = function(name)
	if ITEM_ZH[name] then
		return ITEM_ZH[name]
	end
	local ndef = core.registered_nodes[name]
	return (ndef and ndef.description ~= "" and ndef.description) or name
end

function island_actors.attach_body(st, weight, age)
	st.body = island_body.new(weight or 58, age or 28)
	st.memory = st.memory or {}
	st.heard = st.heard or {}
	st.known = st.known or {}
	st.idle_streak = 0
	st.wake_after = 0
end

local function now_us()
	return core.get_us_time()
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
function island_actors.remember(st, text)
	st.memory[#st.memory + 1] = utf8_trunc(text, 80)
	if #st.memory > 40 then
		table.remove(st.memory, 1)
	end
end

-- 死亡：東西掉落原地、實體移除、記錄（SPEC §4.1）
local function die(st, cause)
	island_actors.log_event(st, "死了（" .. cause .. "）")
	core.chat_send_all("※ " .. st.name .. " 死了（" .. cause .. "）")
	local pos = st.obj:get_pos()
	for _, it in ipairs(st.held) do
		core.add_item(pos, it.name .. " " .. (it.count or 1))
	end
	island_actors.release_loaded(st)
	if st.hand_ent and st.hand_ent:get_pos() then
		st.hand_ent:remove()
	end
	st.obj:remove()
	st.dead = cause
end
island_actors.die = die -- init.lua 的水物理（溺水）也要用

-- 把角色從世界拿掉但不算死亡（自動測試收場用；東西不掉落）
function island_actors.despawn(st)
	island_actors.release_loaded(st)
	if st.hand_ent and st.hand_ent:get_pos() then
		st.hand_ent:remove()
	end
	if st.obj:get_pos() then
		st.obj:remove()
	end
	st.dead = "（移除）"
	island_actors.forget(st.id)
end

-- 身體時鐘：每真實秒推 SIM_RATE 模擬秒
local acc = 0
core.register_globalstep(function(dtime)
	acc = acc + dtime
	if acc < 1.0 then
		return
	end
	local step = acc
	acc = 0
	for id, st in pairs(island_actors.all()) do
		if st.body and not st.dead and st.obj:get_pos() then
			local k = st.act.kind
			local activity = (k == "sleep") and "sleep"
				or (k == "idle" or k == "rest" or k == "observe") and "rest"
				or (k == "chop" or k == "hunt") and "heavy"
				or (k == "walk" and st.in_water) and "heavy" -- 游泳比走路累得多
				or (k == "walk") and "light" or "work"
			local env
			if island_weather then
				env = island_weather.env_at(st.obj:get_pos())
				env.in_water = st.in_water
			end
			local cause = island_body.tick(st.body, activity,
				step * SIM_RATE * island_speed.simmult() / 3600, env)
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
				if st.body.fatigue > 0.8 and not st.sleep_alerted then
					st.sleep_alerted = true
					st.wake = st.wake or "累得眼皮直打架，很想睡"
				elseif st.body.fatigue < 0.5 then
					st.sleep_alerted = false
				end
				-- 寒冷警報（遲滯帶）
				if st.body.cold > 8 and not st.cold_alerted then
					st.cold_alerted = true
					st.wake = st.wake or "冷得直發抖"
				elseif st.body.cold < 4 then
					st.cold_alerted = false
				end
				-- 露天睡覺被雨淋醒（SPEC §4.3 休息/睡：露天睡受天氣影響）
				if k == "sleep" and env and env.rain > 0 then
					st.act = { kind = "idle" }
					st.obj:set_properties({ nametag = st.name })
					st.wake = "被雨淋醒了"
					k = "idle"
				end
				-- 睡到天亮
				if k == "sleep" then
					local tod = core.get_timeofday()
					if tod > 0.22 and tod < 0.75 then
						st.act = { kind = "idle" }
						st.obj:set_properties({ nametag = st.name })
						st.wake = "天亮了，醒來"
					end
				end
			end
		end
	end
end)

-- ------------------------------------------------------------------
-- 持有物操作
-- ------------------------------------------------------------------
function island_actors.take_from_held(st, itemname, count)
	for i, it in ipairs(st.held) do
		if it.name == itemname and (it.count or 1) >= count then
			it.count = (it.count or 1) - count
			if it.count <= 0 then
				table.remove(st.held, i)
			end
			return true
		end
	end
	return false
end

function island_actors.add_to_held(st, itemname, count)
	for _, it in ipairs(st.held) do
		if it.name == itemname then
			it.count = (it.count or 1) + count
			return
		end
	end
	st.held[#st.held + 1] = { name = itemname, count = count }
end

-- ------------------------------------------------------------------
-- 新動作（與 init.lua 的 step 狀態機銜接）
-- ------------------------------------------------------------------
local FRESH = { ["island_nodes:water_source"] = true, ["island_nodes:water_flowing"] = true }
local SEAW = { ["island_nodes:sea_water_source"] = true, ["island_nodes:sea_water_flowing"] = true }

local function water_near(pos, radius, kinds)
	local list = {}
	for name in pairs(kinds) do
		list[#list + 1] = name
	end
	local found = core.find_nodes_in_area(
		vector.offset(pos, -radius, -3, -radius), vector.offset(pos, radius, 3, radius), list)
	table.sort(found, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	return found[1]
end
island_actors.water_near = water_near
island_actors.FRESH = FRESH
island_actors.SEAW = SEAW

-- 喝水。回饋必須講明來源（溪水／水囊／海水），不然角色會把帳記錯
-- （陳石事件：在海邊喝到海水，誤以為水囊是鹹的，抱著滿水囊渴死）。
function island_actors.do_drink(st)
	local pos = st.obj:get_pos()
	local fw = water_near(pos, 2.5, FRESH)
	local sw = water_near(pos, 2.5, SEAW)
	if fw then
		island_body.drink(st.body, 1.2, false)
		st.wake = "捧起溪水喝了，口不渴了"
	elseif island_actors.holds(st, "island_items:waterskin_full") then
		-- 附近沒淡水：喝水囊裡的水
		island_actors.take_from_held(st, "island_items:waterskin_full", 1)
		island_actors.add_to_held(st, "island_items:waterskin_empty", 1)
		island_body.drink(st.body, 1.8, false)
		st.wake = "喝光了水囊裡的水，口不渴了；水囊空了"
	elseif sw then
		island_body.drink(st.body, 1.0, true)
		st.wake = "捧起海水喝了幾口，又鹹又苦，更渴了"
		island_actors.remember(st, "海水又鹹又苦，喝了更渴")
	else
		st.wake = "身邊沒有水，身上也沒有水"
	end
	st.act = { kind = "idle" }
end

function island_actors.do_fill_skin(st)
	local pos = st.obj:get_pos()
	if not island_actors.holds(st, "island_items:waterskin_empty") then
		st.wake = "沒有空水囊"
	elseif water_near(pos, 2.5, FRESH) then
		island_actors.take_from_held(st, "island_items:waterskin_empty", 1)
		island_actors.add_to_held(st, "island_items:waterskin_full", 1)
		st.wake = "水囊裝滿了"
	elseif water_near(pos, 2.5, SEAW) then
		st.wake = "這水又鹹又苦，沒裝"
	else
		st.wake = "身邊沒有水"
	end
	st.act = { kind = "idle" }
end

function island_actors.do_eat(st)
	-- 吃是看得見的過程（約 5 秒），手上拿著正在吃的東西
	local menu = {
		{ "island_items:cooked_rice", 650, 0.005, "吃了一餐飯" },
		{ "island_items:venison_cooked", 600, 0.005, "吃了一塊烤鹿肉" },
		{ "island_items:fruit", 150, 0.02, "吃了一顆野果" },
		{ "island_items:venison_raw", 550, 0.25, "生吞了一塊生鹿肉，腥味很重" }, -- 病原風險高
	}
	for _, m in ipairs(menu) do
		if island_actors.holds(st, m[1]) then
			st.act = { kind = "busy", left = 5, hand = m[1], done = function(st2)
				if island_actors.take_from_held(st2, m[1], 1) then
					island_body.eat(st2.body, m[2], m[3])
					st2.wake = m[4]
				end
			end }
			return
		end
	end
	if island_actors.holds(st, "island_items:waterskin_full") then
		island_actors.take_from_held(st, "island_items:waterskin_full", 1)
		island_actors.add_to_held(st, "island_items:waterskin_empty", 1)
		island_body.drink(st.body, 1.8, false)
		st.wake = "喝光了水囊裡的水"
	else
		st.wake = "身上沒有能直接吃的東西"
	end
	st.act = { kind = "idle" }
end

-- 說話。claimed＝這句話裡自報的稱呼（可以不報；報什麼世界不驗證——
-- 聽的人記住的就是那串字，真名假名是他們之間的事，SPEC §4.2）。
function island_actors.do_speak(st, text, to_name, claimed)
	local pos = st.obj:get_pos()
	island_actors.say(st, text)
	island_actors.remember(st, "我說：「" .. text .. "」")
	core.chat_send_all(st.name .. "：「" .. text .. "」") -- 觀察者字幕（單向，顯示真名）
	for _, other in pairs(island_actors.all()) do
		if other.id ~= st.id and not other.dead and other.obj:get_pos() then
			if vector.distance(pos, other.obj:get_pos()) <= 15
				and other.act.kind ~= "sleep" then -- 睡著的人聽不到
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
	st.act = { kind = "busy", left = math.max(1.5, #text * 0.05), done_wake = "話說完了" }
end

function island_actors.do_start_fire(st)
	if not island_actors.holds(st, "island_items:flint_steel") then
		st.wake = "沒有火石，生不了火"
		st.act = { kind = "idle" }
		return
	end
	if not island_actors.holds(st, "island_items:branches") then
		st.wake = "手邊沒有柴"
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "busy", left = 12, hand = "island_items:flint_steel", done = function(st2)
		local pos = st2.obj:get_pos()
		local at = vector.round(vector.offset(pos, 1, 0, 0))
		if core.get_node(at).name ~= "air" then
			at = vector.round(vector.offset(pos, 0, 0, 1))
		end
		if core.get_node(at).name == "air" then
			island_actors.take_from_held(st2, "island_items:branches", 1)
			core.set_node(at, { name = "island_nodes:campfire" })
			core.get_node_timer(at):start(300 / island_speed.simmult()) -- 約 6 模擬小時【假設】
			st2.wake = "火生起來了"
			island_actors.remember(st2, "我生了一堆火")
		else
			st2.wake = "這裡沒地方生火"
		end
	end }
end

function island_actors.do_cook(st)
	local pos = st.obj:get_pos()
	local fire = core.find_node_near(pos, 3, { "island_nodes:campfire" })
	if not fire then
		st.wake = "附近沒有燒著的火"
		st.act = { kind = "idle" }
		return
	end
	if not island_actors.holds(st, "island_items:iron_pot") then
		st.wake = "沒有鍋"
		st.act = { kind = "idle" }
		return
	end
	if not island_actors.holds(st, "island_items:rice") then
		st.wake = "沒有米"
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "busy", left = 25, hand = "island_items:iron_pot", done = function(st2)
		island_actors.take_from_held(st2, "island_items:rice", 1)
		island_actors.add_to_held(st2, "island_items:cooked_rice", 2)
		st2.wake = "飯煮好了"
		island_actors.remember(st2, "我煮了一鍋飯")
	end }
end

-- 加工（SPEC §4.3.1 試做制）：查封閉配方表；對不上＝試做，花時間、外觀級失敗。
local function holds_count(st, itemname, count)
	for _, it in ipairs(st.held) do
		if it.name == itemname and (it.count or 1) >= count then
			return true
		end
	end
	return false
end

function island_actors.do_craft(st, text)
	text = text or ""
	-- 指名產物：取「最先出現」的配方名（「石斧：綁上木柄」要對到石斧，不是木柄）
	local recipe, best_pos
	for _, r in ipairs(island_items.RECIPES) do
		local p = text:find(r.zh, 1, true)
		if p and (not best_pos or p < best_pos) then
			recipe, best_pos = r, p
		end
	end
	if not recipe then
		for _, r in ipairs(island_items.RECIPES) do -- 或指出了全部材料
			local all = true
			for iname in pairs(r.ingredients) do
				local zh = island_actors.item_zh(iname):gsub("（.*）", "")
				if not text:find(zh, 1, true) then
					all = false
					break
				end
			end
			if all then
				recipe = r
				break
			end
		end
	end
	if not recipe then
		-- 試做：世界不解釋，只給外觀級結果（探索的成本是時間）
		st.act = { kind = "busy", left = 20, done_wake = "弄了半天，不成個樣子" }
		return
	end
	for iname, cnt in pairs(recipe.ingredients) do
		if not holds_count(st, iname, cnt) then
			st.wake = "材料不夠，缺" .. island_actors.item_zh(iname):gsub("（.*）", "")
			st.act = { kind = "idle" }
			return
		end
	end
	if recipe.tool and not island_actors.holds(st, recipe.tool) then
		st.wake = "沒有趁手的工具，做不了"
		st.act = { kind = "idle" }
		return
	end
	if recipe.tool_group and not island_actors.holds_group(st, recipe.tool_group) then
		st.wake = "沒有趁手的工具，做不了"
		st.act = { kind = "idle" }
		return
	end
	if recipe.near_node
		and not core.find_node_near(st.obj:get_pos(), 3, { recipe.near_node }) then
		st.wake = "這裡做不了——" .. (recipe.near_zh or "少了合適的場所")
		st.act = { kind = "idle" }
		return
	end
	st.act = { kind = "busy", left = recipe.secs,
		hand = recipe.tool or next(recipe.ingredients), done = function(st2)
		for iname, cnt in pairs(recipe.ingredients) do
			island_actors.take_from_held(st2, iname, cnt)
		end
		island_actors.add_to_held(st2, recipe.product, recipe.count)
		st2.wake = "做好了：" .. recipe.zh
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

local function has_support(target)
	local below = core.registered_nodes[core.get_node(vector.offset(target, 0, -1, 0)).name]
	if below and below.walkable then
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

function island_actors.do_place(st, target_text, reason_text)
	local part = pick(target_text, reason_text, function(text)
		for _, it in ipairs(st.held) do
			local zh = island_actors.item_zh(it.name):gsub("（.*）", "")
			if text:find(zh, 1, true)
				and (core.registered_nodes[it.name] or it.name == "island_items:dirt_pile") then
				return it.name
			end
		end
	end)
	local up = pick(target_text, reason_text, function(text)
		if text:find("上面", 1, true) or text:find("頭頂", 1, true) then
			return true
		end
		if island_actors.dir_of(text) then
			return false
		end
	end)
	if not part then
		st.wake = "手上沒有能擺出來的那樣東西"
		st.act = { kind = "idle" }
		return
	end
	local pos = vector.round(st.obj:get_pos())
	local target
	if up then
		target = vector.offset(pos, 0, 2, 0)
	else
		local d = pick(target_text, reason_text, island_actors.dir_of)
		if not d then
			st.wake = "要說清楚擺哪邊（北、南、東、西，或上面）"
			st.act = { kind = "idle" }
			return
		end
		target = { x = pos.x + d[1], y = pos.y, z = pos.z + d[2] }
		for _ = 1, 5 do -- 該格有東西就往上疊
			local def = core.registered_nodes[core.get_node(target).name]
			if not (def and def.walkable) then
				break
			end
			target = vector.offset(target, 0, 1, 0)
		end
	end
	if core.get_node(target).name ~= "air" then
		st.wake = "那裡已經有東西了，擺不下"
		st.act = { kind = "idle" }
		return
	end
	if not has_support(target) then
		st.wake = "那裡沒有支撐，擺不住"
		st.act = { kind = "idle" }
		return
	end
	local node_name = (part == "island_items:dirt_pile") and "island_nodes:dirt" or part
	local zh = island_actors.item_zh(part)
	st.act = { kind = "busy", left = 15, hand = part, done = function(st2)
		if core.get_node(target).name ~= "air" then
			st2.wake = "那裡已經有東西了，擺不下"
			return
		end
		if island_actors.take_from_held(st2, part, 1) then
			core.set_node(target, { name = node_name })
			st2.wake = "把" .. zh .. "安好了"
			island_actors.log_event(st2, "放了" .. zh)
		else
			st2.wake = "手上沒有那樣東西了"
		end
	end }
end

-- 可挖的地表 → 挖起來變什麼（土方守恆）
local DIGGABLE = {
	["island_nodes:dirt"] = "island_items:dirt_pile",
	["island_nodes:grass"] = "island_items:dirt_pile",
	["island_nodes:grass_dark"] = "island_items:dirt_pile",
	["island_nodes:sand"] = "island_items:dirt_pile",
	["island_nodes:gravel"] = "island_items:dirt_pile",
}

function island_actors.do_dig(st, target_text, reason_text)
	local pos = vector.round(st.obj:get_pos())
	local cand = {}
	local v = pick(target_text, reason_text, island_actors.dir_of)
	if v then
		cand[#cand + 1] = { x = pos.x + v[1], y = pos.y, z = pos.z + v[2] }
		cand[#cand + 1] = { x = pos.x + v[1], y = pos.y - 1, z = pos.z + v[2] }
	end
	cand[#cand + 1] = vector.offset(pos, 0, -1, 0) -- 腳邊
	for _, tp in ipairs(cand) do
		if DIGGABLE[core.get_node(tp).name] then
			st.act = { kind = "busy", left = 10, done = function(st2)
				local got = DIGGABLE[core.get_node(tp).name]
				if got then
					core.remove_node(tp)
					island_actors.add_to_held(st2, got, 1)
					st2.wake = "挖起了一堆土"
					island_actors.log_event(st2, "挖了一格土")
				end
			end }
			return
		end
	end
	st.wake = "這附近沒有好挖的土"
	st.act = { kind = "idle" }
end

function island_actors.do_put_down(st, itemname)
	for i, it in ipairs(st.held) do
		if it.name == itemname then
			core.add_item(st.obj:get_pos(), it.name .. " " .. (it.count or 1))
			table.remove(st.held, i)
			st.wake = "放下了" .. (ITEM_ZH[itemname] or itemname)
			st.act = { kind = "idle" }
			return
		end
	end
	st.wake = "身上沒有那樣東西"
	st.act = { kind = "idle" }
end

function island_actors.do_sleep(st)
	st.act = { kind = "sleep" }
	st.obj:set_properties({ nametag = st.name .. "（睡著）" })
	-- 躺平（臉朝上）；醒來由 step() 恢復站姿
	st.obj:set_rotation({ x = -math.pi / 2, y = st.obj:get_yaw() or 0, z = 0 })
	st.lying = true
end
