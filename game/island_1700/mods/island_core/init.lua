-- island_core：風險驗證骨架（L1）。
-- 只為驗證四件事：mapgen 管線、節點註冊、中文 nametag、mod 對主機的 HTTP。
-- 正式內容之後照 SPEC 分拆成各 mod。

-- HTTP 必須在主作用域取得（引擎規定），之後存在局部變數裡。
local http = core.request_http_api()
core.log("action", "[island_core] 載入；http_api=" .. (http and "OK" or "nil")
	.. "；modname=" .. tostring(core.get_current_modname())
	.. "；secure.http_mods=" .. tostring(core.settings:get("secure.http_mods"))
	.. "；enable_security=" .. tostring(core.settings:get_bool("secure.enable_security")))

-- ---------------------------------------------------------------- 節點
local function simple_node(name, desc, tex)
	core.register_node("island_core:" .. name, {
		description = desc,
		tiles = { "island_" .. tex .. ".png" },
		groups = { cracky = 3, crumbly = 3, oddly_breakable_by_hand = 3 },
	})
end
simple_node("stone", "石", "stone")
simple_node("dirt", "土", "dirt")
simple_node("grass", "草地", "grass")
simple_node("sand", "沙", "sand")

core.register_node("island_core:water_source", {
	description = "水",
	drawtype = "liquid",
	tiles = { "island_water.png" },
	paramtype = "light",
	liquidtype = "source",
	liquid_alternative_flowing = "island_core:water_flowing",
	liquid_alternative_source = "island_core:water_source",
	liquid_viscosity = 1,
	walkable = false,
	pointable = false,
	diggable = false,
	buildable_to = true,
	pointable = false,
	drowning = 1,
	post_effect_color = { a = 103, r = 30, g = 60, b = 90 },
	groups = { water = 3, liquid = 3 },
})
core.register_node("island_core:water_flowing", {
	description = "流水",
	drawtype = "flowingliquid",
	tiles = { "island_water.png" },
	special_tiles = { "island_water.png", "island_water.png" },
	paramtype = "light",
	paramtype2 = "flowingliquid",
	liquidtype = "flowing",
	liquid_alternative_flowing = "island_core:water_flowing",
	liquid_alternative_source = "island_core:water_source",
	liquid_viscosity = 1,
	walkable = false,
	pointable = false,
	diggable = false,
	buildable_to = true,
	drowning = 1,
	post_effect_color = { a = 103, r = 30, g = 60, b = 90 },
	groups = { water = 3, liquid = 3, not_in_creative_inventory = 1 },
})

-- ---------------------------------------------------------------- mapgen
-- 測試島：半徑 120m 的圓島（正式 5km 島在 island_mapgen 做）。
-- singlenode 模式下所有區塊預設是空氣，由這裡填。
local R = 120
local SEA = 0 -- 海平面 y

core.register_on_generated(function(minp, maxp, blockseed)
	local vm, emin, emax = core.get_mapgen_object("voxelmanip")
	local data = vm:get_data()
	local area = VoxelArea:new({ MinEdge = emin, MaxEdge = emax })
	local c_stone = core.get_content_id("island_core:stone")
	local c_dirt = core.get_content_id("island_core:dirt")
	local c_grass = core.get_content_id("island_core:grass")
	local c_sand = core.get_content_id("island_core:sand")
	local c_water = core.get_content_id("island_core:water_source")

	for z = minp.z, maxp.z do
		for x = minp.x, maxp.x do
			local d = math.sqrt(x * x + z * z)
			-- 島面高度：中央略拱起的圓丘，岸邊降到海平面
			local h
			if d < R then
				h = math.floor((R - d) / R * 12) + SEA + 1
			else
				h = SEA - 6 -- 海床
			end
			for y = math.max(minp.y, -32), math.min(maxp.y, 32) do
				local vi = area:index(x, y, z)
				if y < h - 3 then
					data[vi] = c_stone
				elseif y < h then
					data[vi] = c_dirt
				elseif y == h then
					if d > R - 8 and d < R + 2 and h <= SEA + 2 then
						data[vi] = c_sand
					elseif d < R then
						data[vi] = c_grass
					elseif y <= SEA then
						data[vi] = c_water
					end
				elseif y <= SEA and d >= R then
					data[vi] = c_water
				end
			end
		end
	end
	vm:set_data(data)
	vm:calc_lighting()
	vm:write_to_map()
end)

-- ---------------------------------------------------------------- 中文顯示測試
core.register_entity("island_core:marker", {
	initial_properties = {
		visual = "cube",
		visual_size = { x = 0.8, y = 1.6 },
		textures = {
			"island_marker.png", "island_marker.png", "island_marker.png",
			"island_marker.png", "island_marker.png", "island_marker.png",
		},
		physical = false,
		static_save = false,
		nametag = "中文顯示測試：林阿水說「今天天氣真好」",
		nametag_color = "#FFFFFF",
		nametag_bgcolor = "#00000080",
	},
})

-- ---------------------------------------------------------------- 玩家加入：驗證回報
local http_result = "HTTP 測試：尚未完成"

if http then
	core.after(2, function()
		http.fetch({
			url = "http://host.docker.internal:7777/ping",
			timeout = 10,
		}, function(res)
			if res.succeeded then
				http_result = "HTTP 測試：成功（主機回應 " .. (res.data or ""):sub(1, 40) .. "）"
			else
				http_result = "HTTP 測試：失敗（code=" .. tostring(res.code) .. "）"
			end
			core.log("action", "[island_core] " .. http_result)
		end)
	end)
else
	http_result = "HTTP 測試：request_http_api 不可用（檢查 secure.http_mods）"
end

core.register_on_joinplayer(function(player)
	local name = player:get_player_name()
	core.after(3, function()
		core.chat_send_player(name, "歡迎登島（風險驗證版）。")
		core.chat_send_player(name, http_result)
		-- 在玩家附近放中文測試實體
		local p = player:get_pos()
		core.add_entity({ x = p.x + 2, y = p.y + 1, z = p.z + 2 }, "island_core:marker")
	end)
end)
