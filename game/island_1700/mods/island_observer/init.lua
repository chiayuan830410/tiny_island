-- island_observer：觀察者（D29）專用工具。只影響觀察者，不影響世界。
-- 注意：目前不設權限（整台 server 只有 Ken）；對外開放前必須加管制。

-- 動作的中文叫法（/who、檢視面板、全島面板共用）。要放在所有用到它的指令前面：
-- 寫在 /who 後面時，/who 裡讀到的是不存在的全域變數，一執行整台伺服器就當掉（2027-01-01 11:48）
local ACT_ZH = {
	idle = "站著", walk = "走路", chop = "砍樹", pickup = "撿東西",
	busy = "做事", sleep = "睡覺", drinkarrive = "去喝水", hunt = "追打", down = "倒地", work = "幹活",
}

core.register_chatcommand("who", {
	description = "列出所有活著的角色（#編號 給 /goto 用；角色自己看不到編號）",
	func = function()
		local lines = {}
		for _, st in pairs(island_actors.all()) do
			if not st.dead and st.obj:get_pos() then
				local p = st.obj:get_pos()
				local inj = st.body and island_body.injury_lines(st.body) or {}
				local fam = island_family.status(st) -- 懷孕、抱著誰、誰生的、血統（角色看不到）
				lines[#lines + 1] = ("#%d　%s　%s%s(%d, %d, %d)　%s%s%s"):format(
					st.id, st.name, st.ship and ((island_actors.ship_label(st.ship) or st.ship) .. "　") or "",
					st.sex and (st.sex .. " " .. island_actors.age_text(st) .. "　") or "",
					p.x, p.y, p.z, ACT_ZH[st.act.kind] or st.act.kind, inj[1] and ("　" .. inj[#inj]) or "",
					fam and ("　" .. fam) or "")
			end
		end
		if #lines == 0 then
			return true, "島上現在沒有角色"
		end
		return true, table.concat(lines, "\n")
	end,
})

-- 動作寫的是編號（[301]、做#18），只給人看的地方要補上名字（D70）。
-- gloss＝決定回來時照「他那一次的輸入」翻好的 { target, to, with }（island_brain 存在 st.last_gloss）；
-- 沒有（舊存檔、沒翻到）就照原樣。at、count、text 不是編號，照原樣。
local INTENT_FIELDS = { { "target", " → " }, { "to", "｜對 " }, { "with", "｜用 " }, { "at", "｜在 " },
	{ "count", "｜數量 " }, { "text", "｜刻「" } }
local function intent_text(li, gloss)
	li = li or {}
	gloss = gloss or {}
	local out = li.action or "（還沒想過）"
	for _, f in ipairs(INTENT_FIELDS) do
		local v = gloss[f[1]] or li[f[1]]
		if v and v ~= "" then
			out = out .. f[2] .. v .. (f[1] == "text" and "」" or "")
		end
	end
	return out
end

-- 右鍵點角色 → 狀態面板（名字、身體、身上、在想什麼、記憶、行動紀錄）
function island_observer_show(player, st)
	local function join(list, sep)
		return (list and #list > 0) and table.concat(list, sep or "、") or "（無）"
	end
	-- 工具的新舊跟角色快照同一個寫法（十分制，SPEC §4.6）
	local held = {}
	for _, it in ipairs(st.held or {}) do
		held[#held + 1] = island_items.label(it.name, it.used, it.hw) .. ((it.count or 1) > 1 and ("×" .. it.count) or "")
	end
	local feel = st.body and island_body.feelings(st.body) or {}
	if st.head_under then
		feel[#feel + 1] = "整個人沒進水裡"
	elseif st.in_water then
		feel[#feel + 1] = "泡在水裡"
	end
	local li = st.last_intent or {}
	local lines = {
		"【" .. st.name .. "】　現在：" .. (ACT_ZH[st.act and st.act.kind] or "？")
			.. (st.act and st.act.thinking and "（想事情）" or ""),
		st.sex and ("　" .. st.sex .. "，" .. island_actors.age_text(st) .. "，"
			.. "#" .. st.id .. "｜"
			.. (island_actors.ship_label(st.ship or "") or "沒有船") .. "｜模型 "
			.. (st.brain or "（沒接）")
			.. ((st.relation or "") ~= "" and ("｜" .. st.relation) or "")) or "",
		"■ 身體：" .. join(feel),
		"■ 傷勢：" .. join(st.body and island_body.injury_lines(st.body) or {}),
		"■ 生育（角色看不到）：" .. (island_family.status(st) or "（無）"),
		"■ 身上：" .. join(held) .. ("（約 %.0f 公斤）"):format(island_actors.carried_kg(st)),
		"",
		"■ 最後的打算：" .. intent_text(li, st.last_gloss),
		"■ 為什麼：" .. (li.reason or "（無）"),
	}
	if li.say and li.say ~= "" then
		lines[#lines + 1] = "■ 說了：「" .. li.say .. "」"
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "■ 記得的事："
	local out = {}
	for _, l in ipairs(lines) do
		out[#out + 1] = l
	end
	local mem = st.memory or {}
	for i = math.max(1, #mem - 11), #mem do
		out[#out + 1] = "　" .. i .. ". " .. mem[i]
	end
	out[#out + 1] = ""
	out[#out + 1] = "■ 最近的行動："
	local lg = st.log or {}
	for i = math.max(1, #lg - 7), #lg do
		out[#out + 1] = "　- " .. lg[i]
	end
	local text = table.concat(out, "\n")
	-- 身上的東西：一格一格帶圖示（觀察者看得到數量；角色自己看不到數字）
	local slots = ""
	for i, it in ipairs(st.held or {}) do
		local x = 0.4 + ((i - 1) % 6) * 2.25
		local y = 1.2 + math.floor((i - 1) / 6) * 1.6
		slots = slots
			.. ("item_image[%g,%g;1,1;%s]"):format(x, y, it.name)
			.. ("label[%g,%g;%s]"):format(x, y + 1.25,
				core.formspec_escape(island_items.label(it.name, it.used, it.hw)
					.. ((it.count or 1) > 1 and (" ×" .. it.count) or "")))
	end
	local rows = math.max(1, math.ceil(#(st.held or {}) / 6))
	local grid_h = 1.0 + rows * 1.5
	core.show_formspec(player:get_player_name(), "island_observer:inspect",
		"formspec_version[4]size[14," .. (11.2 + grid_h) .. "]"
		.. "label[0.4,0.6;" .. core.formspec_escape("【" .. st.name .. "】身上的東西：") .. "]"
		.. slots
		.. "textarea[0.4," .. (0.8 + grid_h) .. ";13.2,9.6;;;" .. core.formspec_escape(text) .. "]"
		.. "button_exit[5.5," .. (10.6 + grid_h) .. ";3,0.6;close;關閉]")
end

-- 檔位表在 island_speed.TIERS（island_core/clock.lua）；這裡只把它列給人看、照打的字去找
local function speed_keys()
	local keys = {}
	for i, t in ipairs(island_speed.TIERS) do
		keys[i] = t.key
	end
	return table.concat(keys, "|")
end
core.register_chatcommand("speed", {
	params = speed_keys(),
	description = "調模擬倍速（1＝一天 20 分鐘；1/20、1/10、1/5 是慢速；最快 "
		.. island_speed.TIERS[#island_speed.TIERS].key .. " 倍）",
	func = function(_, param)
		local tier = island_speed.tier((param or ""):gsub("%s", ""))
		if not tier then
			return false, "用法：/speed " .. speed_keys() .. "（目前 " .. island_speed.label() .. " 倍）"
		end
		island_speed.set(tier.mult)
		core.chat_send_all("※ 模擬倍速切到 " .. tier.key .. " 倍")
		return true
	end,
})

-- 生育的全島現況（SPEC §4.7、§10）：誰懷孕、島上出生的孩子、每個模型還有幾個人在用／血統裡還有它
core.register_chatcommand("family", {
	description = "生育現況：懷孕的人、島上出生的孩子、各模型的使用人數與血統",
	func = function()
		local lines = {}
		for _, st in pairs(island_actors.all()) do
			if not st.dead and st.preg then
				local f = island_actors.get(st.preg.father)
				lines[#lines + 1] = ("#%d　%s　%s %s　%s｜孩子的父親 %s#%d"):format(st.id, st.name, st.sex or "？",
					island_actors.age_text(st) or "？", island_family.status(st) or "",
					f and f.name or (island_family.people[st.preg.father] or {}).name or "？", st.preg.father)
			end
		end
		table.sort(lines)
		lines[#lines + 1] = "【島上出生】（死了的也列）"
		for _, l in ipairs(island_family.parent_lines()) do
			lines[#lines + 1] = "　" .. l
		end
		lines[#lines + 1] = "【模型】使用中＝由它扮演的活人；帶著＝血統成分裡有它的活人（含還沒接模型的孩子）"
		for _, r in ipairs(island_family.census()) do
			lines[#lines + 1] = ("　%s　使用中 %d 人｜帶著 %d 人｜佔全島血統 %.1f%%"):format(r.model, r.users, r.carriers, r.share * 100)
		end
		return true, table.concat(lines, "\n")
	end,
})

core.register_chatcommand("deer", {
	description = "列出所有鹿的即時位置",
	func = function()
		local lines = {}
		for _, ent in pairs(core.luaentities) do
			if ent.name == "island_animals:deer" and ent.object:get_pos() then
				local p = ent.object:get_pos()
				lines[#lines + 1] = ("鹿　(%d, %d, %d)"):format(p.x, p.y, p.z)
			end
		end
		if #lines == 0 then
			return true, "現在沒有鹿"
		end
		return true, table.concat(lines, "\n")
	end,
})

core.register_chatcommand("goto", {
	params = "<編號或角色名>",
	description = "瞬移到角色旁邊（/goto 1 或 /goto 林阿水；留空＝第一個）",
	func = function(pname, param)
		local player = core.get_player_by_name(pname)
		if not player then
			return false, "只有線上玩家能用"
		end
		param = param:gsub("^#", "")
		local want_id = tonumber(param)
		local target
		for _, st in pairs(island_actors.all()) do
			if not st.dead and st.obj:get_pos() then
				if param == "" or st.id == want_id
					or st.name == param or st.name:find(param, 1, true) then
					target = st
					break
				end
			end
		end
		if not target then
			return false, "找不到角色「" .. param .. "」，用 /who 看名單"
		end
		local p = island_actors.pos_of(target)
		if not p then
			return false, target.name .. " 已經不在世界裡了"
		end
		-- 站到角色側後方兩格、高一點，落地看得到他
		player:set_pos({ x = p.x + 2, y = p.y + 1, z = p.z + 2 })
		return true, "到了 " .. target.name .. " 旁邊"
	end,
})

-- ------------------------------------------------------------------
-- 全島面板（按背包鍵）與畫面右上角的常駐摘要（SPEC §10）。
-- 只給觀察者看；這裡的任何東西都不會回到角色的感知快照。
-- ------------------------------------------------------------------
local REFRESH_SEC = 2      -- 面板與摘要多久更新一次（真實秒）
local COL_W = 6.4          -- 面板上每艘船一欄的寬度
local ROW_H = 1.3          -- 每個人一列的高度（名字一行、身體狀況一行）
local HUD_MARGIN_PX = 48   -- 右上角摘要離螢幕右緣多遠（像素；太貼邊中文字會被切掉）

-- 把活人依船分組；沒有船的（測試、切片放的）歸在最後一組
local function groups()
	local list, by = {}, {}
	for _, ship in ipairs(island_opening and island_opening.SHIPS or {}) do
		by[ship.id] = { zh = ship.zh, alive = {}, dead = {} }
		list[#list + 1] = by[ship.id]
	end
	local other = { zh = "沒有船的", alive = {}, dead = {} }
	local born = { zh = "島上出生", alive = {}, dead = {} }
	for _, st in pairs(island_actors.all()) do
		if not st.dead and st.obj:get_pos() then
			local g = st.born_day and born or by[st.ship or ""] or other
			g.alive[#g.alive + 1] = st
		end
	end
	for _, d in ipairs(island_opening and island_opening.deaths() or {}) do
		local g = by[d.ship]
		if g then
			g.dead[#g.dead + 1] = d
		end
	end
	if #born.alive > 0 then
		list[#list + 1] = born
	end
	if #other.alive > 0 then
		list[#list + 1] = other
	end
	for _, g in ipairs(list) do
		table.sort(g.alive, function(a, b) return a.id < b.id end)
	end
	return list
end

local function clock_line()
	-- 日數跟全專案同一套：登島當天＝第 0 天（SPEC §5），不加一
	local line = ("登島第 %d 天 %d 時｜%s 倍速"):format(island_clock.day(), island_clock.hour(), island_speed.label())
	if island_speed.paused then
		line = line .. "｜暫停中（" .. island_speed.paused .. "）"
	end
	return line
end

local function weather_line()
	if not island_weather then
		return ""
	end
	local info = island_weather.day_info(island_clock.day())
	return ("今天雨量 %.1f 公釐｜現在氣溫 %.0f 度%s"):format(
		info.rain, island_weather.temp(), info.typhoon and "｜颱風" or "")
end

local function animal_lines()
	local lines = {}
	for _, r in ipairs(island_animals and island_animals.census() or {}) do
		local t = r.zh .. " " .. r.n .. " " .. r.unit
		if r.cap_kg then
			t = t .. ("（還剩 %d%%，約 %d 公斤）"):format(r.kg / r.cap_kg * 100 + 0.5, r.kg)
		elseif r.female then
			t = t .. ("（母 %d、未成年 %d、懷孕 %d）"):format(r.female, r.young, r.pregnant)
		end
		if not r.whole_island then
			t = t .. "〔只算有人在的區域〕"
		end
		lines[#lines + 1] = t
	end
	return lines
end

local function brain_line()
	local t = island_brain and island_brain.today
	if not t then
		return "模型：連不上大腦服務"
	end
	return ("今天模型呼叫 %d 次｜等值 %.2f 美元%s"):format(t.calls_today or 0, t.cost_today or 0,
		t.ok == false and ("｜已停止：" .. tostring(t.reason)) or "")
end

-- 一個人現在的樣子：一行身體感覺
local function feel_line(st)
	local feel = st.body and island_body.feelings(st.body) or {}
	if st.head_under then
		table.insert(feel, 1, "頭在水裡")
	elseif st.in_water then
		table.insert(feel, 1, "泡在水裡")
	end
	-- 傷勢給觀察者看數字（最後一句：傷幾成、失血幾成）
	local inj = st.body and island_body.injury_lines(st.body) or {}
	if #inj > 0 then
		feel[#feel + 1] = inj[#inj]
	end
	return table.concat(feel, "、")
end

local function overview_formspec()
	local gs = groups()
	local most = 1
	for _, g in ipairs(gs) do
		most = math.max(most, #g.alive + math.ceil(#g.dead / 2))
	end
	local esc = core.formspec_escape
	local animals = animal_lines()
	local top = 2.3
	local h = top + 0.8 + most * ROW_H + 0.5 + #animals * 0.45 + 0.6
	local w = math.max(#gs, 2) * COL_W + 0.6
	local fs = { "formspec_version[4]size[" .. w .. "," .. h .. "]",
		"label[0.4,0.5;" .. esc("【全島狀態】" .. clock_line()) .. "]",
		"label[0.4,1.0;" .. esc(weather_line()) .. "]",
		"label[0.4,1.5;" .. esc(brain_line()) .. "]",
		"label[" .. (w - 6.2) .. ",0.5;" .. esc("點名字飛到他旁邊｜右鍵點人看細節") .. "]" }
	for ci, g in ipairs(gs) do
		local x = 0.4 + (ci - 1) * COL_W
		local wet, asleep = 0, 0
		for _, st in ipairs(g.alive) do
			wet = wet + (st.in_water and 1 or 0)
			asleep = asleep + (st.act.kind == "sleep" and 1 or 0)
		end
		fs[#fs + 1] = "box[" .. x .. "," .. (top - 0.3) .. ";" .. (COL_W - 0.2) .. ",0.75;#00000066]"
		fs[#fs + 1] = "label[" .. (x + 0.15) .. "," .. (top + 0.08) .. ";" .. esc(
			("%s　活 %d　死 %d｜睡著 %d、泡在水裡 %d"):format(g.zh, #g.alive, #g.dead, asleep, wet)) .. "]"
		local y = top + 0.7
		for _, st in ipairs(g.alive) do
			fs[#fs + 1] = ("button[%g,%g;2.3,0.5;goto_%d;%s]"):format(x, y, st.id, esc(island_actors.label(st)))
			fs[#fs + 1] = ("label[%g,%g;%s]"):format(x + 2.45, y + 0.12, esc(
				(st.sex and (st.sex .. island_actors.age_text(st):gsub(" ", "") .. " ") or "")
				.. (ACT_ZH[st.act.kind] or "？")))
			-- 身體狀況另起一行、從欄的最左邊開始：接在名字右邊會壓到隔壁那一欄
			fs[#fs + 1] = ("label[%g,%g;%s]"):format(x + 0.1, y + 0.78, esc(feel_line(st)))
			y = y + ROW_H
		end
		for _, d in ipairs(g.dead) do
			fs[#fs + 1] = ("label[%g,%g;%s]"):format(x + 0.1, y + 0.1, esc(
				("✝ %s #%d　第 %d 天　%s"):format(d.name, d.id, d.day, d.cause)))
			y = y + ROW_H / 2
		end
	end
	local y = top + 0.8 + most * ROW_H + 0.3
	fs[#fs + 1] = "label[0.4," .. y .. ";" .. esc("【動物】") .. "]"
	for i, t in ipairs(animals) do
		fs[#fs + 1] = "label[1.8," .. (y + (i - 1) * 0.45) .. ";" .. esc(t) .. "]"
	end
	return table.concat(fs)
end

local function hud_text()
	local parts = {}
	for _, g in ipairs(groups()) do
		parts[#parts + 1] = g.zh:gsub("船", "") .. " " .. #g.alive
	end
	local deer = ""
	for _, r in ipairs(island_animals and island_animals.census() or {}) do
		if r.female then
			deer = "｜" .. r.zh .. " " .. r.n
		end
	end
	return clock_line() .. "\n活著：" .. table.concat(parts, "　") .. (deer ~= "" and ("\n" .. deer:sub(4)) or "")
		.. "\n" .. brain_line()
		.. "\n（按背包鍵看全島狀態）"
end

island_observer = { overview_formspec = overview_formspec, hud_text = hud_text, intent_text = intent_text }

local huds = {} -- 玩家名 → hud id
core.register_on_joinplayer(function(player)
	huds[player:get_player_name()] = player:hud_add({
		type = "text", position = { x = 1, y = 0 }, alignment = { x = -1, y = 1 },
		offset = { x = -HUD_MARGIN_PX, y = 12 }, number = 0xFFFFFF, text = "", style = 0,
	})
end)
core.register_on_leaveplayer(function(player)
	huds[player:get_player_name()] = nil
end)

local refresh_t = REFRESH_SEC
core.register_globalstep(function(dtime)
	refresh_t = refresh_t + dtime
	if refresh_t < REFRESH_SEC then
		return
	end
	refresh_t = 0
	if not next(huds) then
		return
	end
	local fs, text = overview_formspec(), hud_text()
	for name, id in pairs(huds) do
		local player = core.get_player_by_name(name)
		if player then
			player:hud_change(id, "text", text)
			player:set_inventory_formspec(fs)
		end
	end
end)

-- 背包畫面（formname 是空字串）上點了人名：飛過去
core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= "" then
		return
	end
	for key in pairs(fields) do
		local id = tonumber(key:match("^goto_(%d+)$"))
		local st = id and island_actors.all()[id]
		local p = st and not st.dead and st.obj:get_pos()
		if p then
			player:set_pos({ x = p.x + 2, y = p.y + 1, z = p.z + 2 })
			core.close_formspec(player:get_player_name(), "")
			return true
		end
	end
end)
