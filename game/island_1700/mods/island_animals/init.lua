-- island_animals：動物屬於自然，用規則模擬（SPEC §3.6）。
-- 先行版梅花鹿：遊蕩、警戒逃離（警戒距離 10m【附錄C 近似】）。
-- 吃草→生育→餓死的完整循環接在身體系統統一倍速後補【假設期】。

island_animals = {}
local deers = {}

core.register_entity("island_animals:deer", {
	initial_properties = {
		visual = "upright_sprite",
		visual_size = { x = 1.6, y = 1.0 },
		textures = { "island_deer.png", "island_deer.png" },
		physical = true,
		collisionbox = { -0.5, 0.0, -0.5, 0.5, 1.0, 0.5 },
		stepheight = 2.3, -- 鹿跳得過溪溝
		static_save = false,
		nametag = "",
	},
	on_activate = function(self)
		self.object:set_acceleration({ x = 0, y = -9.8, z = 0 })
		self._timer = 0
		self._flee = 0
	end,
	on_step = function(self, dtime)
		local obj = self.object
		local pos = obj:get_pos()
		if not pos then
			return
		end
		self._timer = self._timer - dtime
		self._flee = math.max(0, self._flee - dtime)

		-- 警戒：人（角色）靠近就逃（觀察者玩家也算——鹿分不出誰是誰）
		local threat
		for _, o in ipairs(core.get_objects_inside_radius(pos, 10)) do
			if o:is_player() then
				threat = o:get_pos()
				break
			end
			local le = o:get_luaentity()
			if le and le.name == "island_actors:person" then
				threat = o:get_pos()
				break
			end
		end
		local v = obj:get_velocity()
		if threat then
			local away = vector.direction(threat, pos)
			obj:set_velocity({ x = away.x * 4.2, y = v.y, z = away.z * 4.2 })
			self._flee = 2.5
			return
		end
		if self._flee > 0 then
			return -- 繼續跑一小段
		end
		if self._timer <= 0 then
			self._timer = 6 + math.random() * 10
			if math.random() < 0.6 then
				local ang = math.random() * 2 * math.pi
				self._dir = { x = math.cos(ang), z = math.sin(ang) }
			else
				self._dir = nil
			end
		end
		if self._dir then
			obj:set_velocity({ x = self._dir.x * 1.3, y = v.y, z = self._dir.z * 1.3 })
			-- 卡住就小跳
			if vector.length({ x = v.x, y = 0, z = v.z }) < 0.15 then
				obj:set_velocity({ x = self._dir.x * 1.3, y = 5.0, z = self._dir.z * 1.3 })
			end
		else
			obj:set_velocity({ x = 0, y = v.y, z = 0 })
		end
	end,
})

-- 開局鹿群：固定位置（由常數座標生成，與地圖種子一致地落在草地），forceload 常駐。
local SPOTS = {
	{ 260, 60 }, { -240, 120 }, { -180, -260 }, { 200, -220 },
	{ 330, -40 }, { -330, 40 }, { 60, 330 }, { -60, -330 }, { 150, 260 }, { -260, -150 },
}

core.after(15, function()
	for _, s in ipairs(SPOTS) do
		local origin = { x = s[1], y = 60, z = s[2] }
		core.emerge_area(vector.offset(origin, -16, -60, -16), vector.offset(origin, 16, 60, 16),
			function(bpos, action, remaining)
				if remaining == 0 then
					for y = 120, 1, -1 do
						local n = core.get_node({ x = origin.x, y = y, z = origin.z }).name
						if n ~= "air" and n ~= "ignore" then
							if n == "island_nodes:grass" or n == "island_nodes:grass_dark" then
								local p = { x = origin.x, y = y + 1, z = origin.z }
								core.forceload_block(p, true)
								local obj = core.add_entity(p, "island_animals:deer")
								if obj then
									deers[#deers + 1] = obj
								end
							end
							break
						end
					end
				end
			end)
	end
	core.after(10, function()
		core.log("action", "[island_animals] 鹿群就位：" .. #deers .. " 隻")
	end)
end)
