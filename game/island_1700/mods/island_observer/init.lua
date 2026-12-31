-- island_observer：觀察者（D29）專用工具。只影響觀察者，不影響世界。
-- 注意：目前不設權限（整台 server 只有 Ken）；對外開放前必須加管制。

core.register_chatcommand("who", {
	description = "列出所有活著的角色與位置",
	func = function()
		local lines = {}
		for _, st in pairs(island_actors.all()) do
			if not st.dead and st.obj:get_pos() then
				local p = st.obj:get_pos()
				lines[#lines + 1] = ("%s　(%d, %d, %d)　%s"):format(
					st.name, p.x, p.y, p.z, st.act.kind)
			end
		end
		if #lines == 0 then
			return true, "島上現在沒有角色"
		end
		return true, table.concat(lines, "\n")
	end,
})

core.register_chatcommand("speed", {
	params = "1|2|5|10|20",
	description = "調模擬倍速（1=一天 20 分鐘；移動最多只放大 5 倍）",
	func = function(_, param)
		local n = tonumber(param)
		local allowed = { [1] = true, [2] = true, [5] = true, [10] = true, [20] = true }
		if not n or not allowed[n] then
			return false, "用法：/speed 1|2|5|10|20（目前 " .. island_speed.mult .. " 倍）"
		end
		island_speed.set(n)
		local note = n > island_speed.move_cap
			and "（注意：移動只放大 " .. island_speed.move_cap .. " 倍，走路佔比會失真）" or ""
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
	params = "<角色名>",
	description = "瞬移到角色旁邊（名字留空＝第一個角色）",
	func = function(pname, param)
		local player = core.get_player_by_name(pname)
		if not player then
			return false, "只有線上玩家能用"
		end
		local target
		for _, st in pairs(island_actors.all()) do
			if not st.dead and st.obj:get_pos() then
				if param == "" or st.name == param or st.name:find(param, 1, true) then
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
