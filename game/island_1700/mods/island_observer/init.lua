-- island_observer：觀察者（D29）專用工具。只影響觀察者，不影響世界。
-- 注意：目前不設權限（整台 server 只有 Ken）；對外開放前必須加管制。

-- 動作的中文叫法（/who、檢視面板、全島面板共用）。要放在所有用到它的指令前面：
-- 寫在 /who 後面時，/who 裡讀到的是不存在的全域變數，一執行整台伺服器就當掉（2027-01-01 11:48）
local ACT_ZH = {
	idle = "站著", walk = "走路", chop = "砍樹", pickup = "撿東西",
	busy = "做事", sleep = "睡覺", hunt = "追打", down = "倒地", work = "幹活",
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

local L = dofile(core.get_modpath("island_observer") .. "/layout.lua") -- 版面數字與檢查（單位都寫在那裡）
-- 狀態頁的版面（單位：formspec 座標的格，跟 layout.lua 同一套）
local INSPECT = {
	W = 14,        -- 頁面寬
	MARGIN = 0.4,  -- 邊緣留白
	SLOTS = 6,     -- 身上的東西一排幾格
	SLOT_W = 2.2,  -- 一格的寬（含右邊的空隙）
	ICON = 1,      -- 圖示的邊長
	TEXT_H = 9.6,  -- 下面那一大段字的高度（放不下會自己出捲軸）
	BTN_W = 3.2,   -- 下方按鈕的寬
}

-- 一段字：先照寬度折好，再放進「有範圍的 label」（label[x,y;w,h;字]，formspec 第 9 版起）。
-- 沒有範圍的 label 字多長畫多長、不折不裁，長的那一行會畫過欄界蓋到隔壁；
-- 有範圍的由引擎裁在範圍裡，就算玩家那邊的字比這裡估的寬也不會疊到別人。回傳用掉的高度（格）
local function text_block(fs, x, y, w, text)
	local lines = island_text.wrap(text, w / L.EM)
	local h = #lines * L.LINE_H
	fs[#fs + 1] = ("label[%g,%g;%g,%g;%s]"):format(x, y, w, h, core.formspec_escape(table.concat(lines, "\n")))
	return h
end

-- 一個人的狀態頁（名字、身體、身上、在想什麼、記憶、行動紀錄）。
-- 對著他按右鍵、全島面板上按「詳細」開的都是這一份（island_observer_show）
local FORM_INSPECT = "island_observer:inspect"
local function inspect_formspec(st)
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
	-- 身上的東西：一格一格帶圖示（觀察者看得到數量；角色自己看不到數字）。
	-- 名字放在圖示下面、照格子的寬度折行（「斧頭（柄很舊了 7/10） ×2」一行放不下，會蓋到右邊那一格）
	local fs = {}
	local y = INSPECT.MARGIN
	y = y + text_block(fs, INSPECT.MARGIN, y, INSPECT.W - 2 * INSPECT.MARGIN, "【" .. st.name .. "】身上的東西：") + L.PAD
	local held_n = #(st.held or {})
	for first = 1, held_n, INSPECT.SLOTS do
		local tallest = 0
		for i = first, math.min(first + INSPECT.SLOTS - 1, held_n) do
			local it = st.held[i]
			local x = INSPECT.MARGIN + (i - first) * INSPECT.SLOT_W
			fs[#fs + 1] = ("item_image[%g,%g;%g,%g;%s]"):format(x, y, INSPECT.ICON, INSPECT.ICON, it.name)
			tallest = math.max(tallest, text_block(fs, x, y + INSPECT.ICON + L.PAD, INSPECT.SLOT_W - L.COL_GAP,
				island_items.label(it.name, it.used, it.hw) .. ((it.count or 1) > 1 and (" ×" .. it.count) or "")))
		end
		y = y + INSPECT.ICON + L.PAD + tallest + L.ROW_GAP
	end
	fs[#fs + 1] = ("textarea[%g,%g;%g,%g;;;%s]"):format(INSPECT.MARGIN, y, INSPECT.W - 2 * INSPECT.MARGIN, INSPECT.TEXT_H,
		core.formspec_escape(text))
	y = y + INSPECT.TEXT_H + L.ROW_GAP
	local bx = (INSPECT.W - 2 * INSPECT.BTN_W - L.ROW_GAP) / 2
	fs[#fs + 1] = ("button[%g,%g;%g,%g;back;回全島狀態]"):format(bx, y, INSPECT.BTN_W, L.BTN_H)
	fs[#fs + 1] = ("button_exit[%g,%g;%g,%g;close;關閉]"):format(bx + INSPECT.BTN_W + L.ROW_GAP, y, INSPECT.BTN_W, L.BTN_H)
	-- 第 9 版：有範圍的 label（text_block）
	return "formspec_version[9]size[" .. INSPECT.W .. "," .. (y + L.BTN_H + INSPECT.MARGIN) .. "]" .. table.concat(fs)
end

function island_observer_show(player, st)
	core.show_formspec(player:get_player_name(), FORM_INSPECT, inspect_formspec(st))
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
-- 全島面板（按背包鍵）與畫面右下角的常駐摘要（SPEC §10）。
-- 只給觀察者看；這裡的任何東西都不會回到角色的感知快照。
-- ------------------------------------------------------------------
local REFRESH_SEC = 2      -- 面板與摘要多久更新一次（真實秒）
local HUD_MARGIN_PX = 48   -- 常駐摘要離螢幕右緣多遠（像素；太貼邊中文字會被切掉）
local HUD_BOTTOM_PX = 16   -- 常駐摘要離螢幕下緣多遠（像素）
local SCROLL_FACTOR = 0.1  -- 捲軸每走一步，面板捲幾格（引擎的預設值，寫明是為了算得出捲到哪）
local FORM_OVERVIEW = "island_observer:overview" -- 從狀態頁按「回全島狀態」開的那一份（背包畫面伺服器開不了）
local SCROLLBAR = "ov_scroll"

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

-- 一組（一艘船）排成一欄，左上角在 (x, y)；回傳這一欄的高度（格）
local function column(fs, g, x, y)
	local y0 = y
	local wet, asleep = 0, 0
	for _, st in ipairs(g.alive) do
		wet = wet + (st.in_water and 1 or 0)
		asleep = asleep + (st.act.kind == "sleep" and 1 or 0)
	end
	-- 欄頭：底色先畫，字的高度算出來才知道底色要多高，所以先佔一格、回頭補
	local box_i = #fs + 1
	fs[box_i] = ""
	local hh = text_block(fs, x + L.PAD, y + L.PAD, L.TEXT_W,
		("%s　活 %d　死 %d\n睡著 %d、泡在水裡 %d"):format(g.zh, #g.alive, #g.dead, asleep, wet))
	fs[box_i] = ("box[%g,%g;%g,%g;#00000066]"):format(x, y, L.COL_W - L.COL_GAP, hh + 2 * L.PAD)
	y = y + hh + 2 * L.PAD + L.ROW_GAP
	local name_w = L.TEXT_W - L.BTN_GAP - L.DETAIL_W
	for _, st in ipairs(g.alive) do
		fs[#fs + 1] = ("button[%g,%g;%g,%g;goto_%d;%s]"):format(x + L.PAD, y, name_w, L.BTN_H, st.id,
			core.formspec_escape(island_actors.label(st)))
		fs[#fs + 1] = ("button[%g,%g;%g,%g;detail_%d;詳細]"):format(x + L.PAD + name_w + L.BTN_GAP, y,
			L.DETAIL_W, L.BTN_H, st.id)
		y = y + L.BTN_H + L.PAD
		-- 性別年紀、在做什麼一行；身體狀況接在下面，照欄寬折成幾行
		local age = st.sex and island_actors.age_text(st)
		local who = (st.sex and (st.sex .. (age and ("　" .. age) or "") .. "｜") or "") .. (ACT_ZH[st.act.kind] or "？")
		local feel = feel_line(st)
		y = y + text_block(fs, x + L.PAD, y, L.TEXT_W, who .. (feel ~= "" and ("\n" .. feel) or "")) + L.ROW_GAP
	end
	-- 死者只列名字和死因：全島面板不知道遺體在哪裡，開不出遺體那一頁，所以沒有「詳細」
	for _, d in ipairs(g.dead) do
		y = y + text_block(fs, x + L.PAD, y, L.TEXT_W,
			("✝ %s #%d　第 %d 天　%s"):format(d.name, d.id, d.day, d.cause)) + L.ROW_GAP
	end
	return y - y0
end

-- scroll_pos＝捲軸現在的位置（玩家捲到哪；面板每隔幾秒整份重送，不帶著就每次跳回最上面）
local function overview_formspec(scroll_pos)
	local gs = groups()
	local w = L.FORM_W - 2 * L.MARGIN
	-- 上面固定不捲的幾行
	local head, top = {}, L.MARGIN
	for _, line in ipairs({ "【全島狀態】" .. clock_line(), weather_line(), brain_line(),
		"點名字飛到他旁邊｜點「詳細」看他的狀態頁（跟對著他按右鍵同一頁）" }) do
		if line ~= "" then
			top = top + text_block(head, L.MARGIN, top, w, line)
		end
	end
	top = top + L.ROW_GAP
	-- 下面會捲的：一排四欄，多的組別排到下一排；最後是動物
	local body, y = {}, 0
	for first = 1, #gs, L.COLS do
		local tallest = 0
		for ci = first, math.min(first + L.COLS - 1, #gs) do
			tallest = math.max(tallest, column(body, gs[ci], (ci - first) * L.COL_W, y))
		end
		y = y + tallest + L.ROW_GAP
	end
	-- 動物接成一段、照面板的寬度折行（二十幾種一種一行的話，光動物就要捲兩頁）
	y = y + text_block(body, 0, y, L.CONTENT_W, "【動物】" .. table.concat(animal_lines(), "｜"))
	local view_h = math.min(y + L.ROW_GAP, L.FORM_H_MAX - top - L.MARGIN)
	return table.concat({
		-- 第 9 版：有範圍的 label；捲動區照內容自動算捲軸範圍（第 8 版）
		"formspec_version[9]size[" .. L.FORM_W .. "," .. (top + view_h + L.MARGIN) .. "]",
		table.concat(head),
		("scroll_container[%g,%g;%g,%g;%s;vertical;%g;%g]"):format(L.MARGIN, top, L.CONTENT_W, view_h, SCROLLBAR,
			SCROLL_FACTOR, L.ROW_GAP),
		table.concat(body),
		"scroll_container_end[]",
		("scrollbar[%g,%g;%g,%g;vertical;%s;%d]"):format(L.MARGIN + L.CONTENT_W, top, L.SCROLLBAR_W, view_h, SCROLLBAR,
			scroll_pos or 0),
	})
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

local huds = {}   -- 玩家名 → hud id
local scroll = {} -- 玩家名 → 全島面板捲到哪（捲軸的值）
local sent        -- 上次送出的面板內容；沒變就不重送（重送會打斷正在拖的捲軸）
local viewing = {} -- 玩家名 → true：他開著「回全島狀態」那一份，要跟著更新
core.register_on_joinplayer(function(player)
	sent = nil -- 新進來的人還沒拿過面板：下一輪一定送
	-- 放右下角：聊天字幕在左上角、一行可以長到橫過整個畫面，摘要放右上角會被長句蓋過去；
	-- 引擎不讓伺服器限制聊天列的寬度，也不能替 HUD 的字加底色，只能讓開（右下角沒有別的東西）
	huds[player:get_player_name()] = player:hud_add({
		type = "text", position = { x = 1, y = 1 }, alignment = { x = -1, y = -1 },
		offset = { x = -HUD_MARGIN_PX, y = -HUD_BOTTOM_PX }, number = 0xFFFFFF, text = "", style = 0,
	})
end)
core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	huds[name], scroll[name], viewing[name] = nil, nil, nil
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
	local text, now = hud_text(), overview_formspec()
	local changed = now ~= sent
	sent = now
	for name, id in pairs(huds) do
		local player = core.get_player_by_name(name)
		if player then
			player:hud_change(id, "text", text)
			if changed then
				local fs = overview_formspec(scroll[name])
				player:set_inventory_formspec(fs)
				if viewing[name] then
					core.show_formspec(name, FORM_OVERVIEW, fs)
				end
			end
		end
	end
end)

-- 全島面板（背包畫面的 formname 是空字串；從狀態頁回來的是 FORM_OVERVIEW）和狀態頁上按了什麼
local function on_fields(player, formname, fields)
	local name = player:get_player_name()
	if formname == FORM_INSPECT then
		if fields.back then
			viewing[name] = true
			core.show_formspec(name, FORM_OVERVIEW, overview_formspec(scroll[name]))
			return true
		end
		return
	end
	if formname ~= "" and formname ~= FORM_OVERVIEW then
		return
	end
	if fields.quit then
		viewing[name] = nil
	end
	if fields[SCROLLBAR] then
		local ev = core.explode_scrollbar_event(fields[SCROLLBAR])
		if ev.type == "CHG" then
			scroll[name] = ev.value
		end
	end
	for key in pairs(fields) do
		local what, id = key:match("^(%a+)_(%d+)$")
		local st = id and island_actors.all()[tonumber(id)]
		local p = st and not st.dead and st.obj:get_pos()
		if p and what == "goto" then
			-- 點名字：飛過去
			player:set_pos({ x = p.x + 2, y = p.y + 1, z = p.z + 2 })
			viewing[name] = nil
			core.close_formspec(name, formname)
			return true
		elseif p and what == "detail" then
			viewing[name] = nil
			island_observer_show(player, st)
			return true
		end
	end
end
core.register_on_player_receive_fields(on_fields)

island_observer = { overview_formspec = overview_formspec, hud_text = hud_text, intent_text = intent_text,
	inspect_formspec = inspect_formspec, on_fields = on_fields, layout = L }
