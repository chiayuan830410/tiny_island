-- island_observer：觀察者（D29）專用工具。只影響觀察者，不影響世界。
-- 注意：目前不設權限（整台 server 只有 Ken）；對外開放前必須加管制。

core.register_chatcommand("who", {
	description = "列出所有活著的角色（#編號 給 /goto 用；角色自己看不到編號）",
	func = function()
		local lines = {}
		for _, st in pairs(island_actors.all()) do
			if not st.dead and st.obj:get_pos() then
				local p = st.obj:get_pos()
				lines[#lines + 1] = ("#%d　%s　%s(%d, %d, %d)　%s"):format(
					st.id, st.name, st.ship and (st.ship .. "　") or "", p.x, p.y, p.z, st.act.kind)
			end
		end
		if #lines == 0 then
			return true, "島上現在沒有角色"
		end
		return true, table.concat(lines, "\n")
	end,
})

-- 右鍵點角色 → 狀態面板（名字、身體、身上、在想什麼、記憶、行動紀錄）
function island_observer_show(player, st)
	local function join(list, sep)
		return (list and #list > 0) and table.concat(list, sep or "、") or "（無）"
	end
	local held = {}
	for _, it in ipairs(st.held or {}) do
		held[#held + 1] = island_actors.item_zh(it.name)
			.. ((it.count or 1) > 1 and ("×" .. it.count) or "")
	end
	local feel = st.body and island_body.feelings(st.body) or {}
	if st.head_under then
		feel[#feel + 1] = "整個人沒進水裡"
	elseif st.in_water then
		feel[#feel + 1] = "泡在水裡"
	end
	local ACT_ZH = {
		idle = "站著", walk = "走路", chop = "砍樹", pickup = "撿東西",
		busy = "做事", sleep = "睡覺", drinkarrive = "去喝水", hunt = "追獵", work = "幹活",
	}
	local li = st.last_intent or {}
	local lines = {
		"【" .. st.name .. "】　現在：" .. (ACT_ZH[st.act and st.act.kind] or "？")
			.. (st.act and st.act.thinking and "（想事情）" or ""),
		st.sex and ("　" .. st.sex .. "，" .. (st.age + island_clock.years_since_landing()) .. " 歲，"
			.. (island_actors.SKILL_ZH[st.skill] or "") .. "｜" .. (st.ship or "") .. " 船｜模型 "
			.. (st.brain or "（沒接）")
			.. ((st.relation or "") ~= "" and ("｜" .. st.relation) or "")) or "",
		"■ 身體：" .. join(feel),
		"■ 身上：" .. join(held) .. ("（約 %.0f 公斤）"):format(island_actors.carried_kg(st)),
		"",
		"■ 最後的打算：" .. (li.action or "（還沒想過）")
			.. (li.target and li.target ~= "" and (" → " .. li.target) or ""),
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
				core.formspec_escape(island_actors.item_zh(it.name)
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

core.register_chatcommand("speed", {
	params = "1|2|5|10|20",
	description = "調模擬倍速（1=一天 20 分鐘；人與動物的世界上限 5 倍，10/20 只加速日夜）",
	func = function(_, param)
		local n = tonumber(param)
		local allowed = { [1] = true, [2] = true, [5] = true, [10] = true, [20] = true }
		if not n or not allowed[n] then
			return false, "用法：/speed 1|2|5|10|20（目前 " .. island_speed.mult .. " 倍）"
		end
		island_speed.set(n)
		local note = n > island_speed.sim_cap
			and "（人與動物上限 " .. island_speed.sim_cap .. " 倍，10/20 只加速日夜）" or ""
		core.chat_send_all("※ 模擬倍速切到 " .. n .. " 倍" .. note)
		return true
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
		local p = target.obj:get_pos()
		-- 站到角色側後方兩格、高一點，落地看得到他
		player:set_pos({ x = p.x + 2, y = p.y + 1, z = p.z + 2 })
		return true, "到了 " .. target.name .. " 旁邊"
	end,
})
