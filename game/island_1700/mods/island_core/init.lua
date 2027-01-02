-- island_core：跨切面的基礎設施（模擬時鐘、事件紀錄、HTTP 自檢、歡迎詞）。
-- 節點在 island_nodes、地形在 island_mapgen。

island_core = {}
local MP = core.get_modpath("island_core")
dofile(MP .. "/scale.lua")
dofile(MP .. "/text.lua")
dofile(MP .. "/clock.lua")
dofile(MP .. "/events.lua")
dofile(MP .. "/repro.lua")
dofile(MP .. "/loaded.lua")
dofile(MP .. "/move.lua")
dofile(MP .. "/pace.lua")
dofile(MP .. "/fires.lua")
dofile(MP .. "/structures.lua")
dofile(MP .. "/sight.lua")
dofile(MP .. "/corpse.lua")


local http = core.request_http_api()
core.log("action", "[island_core] 載入；http_api=" .. (http and "OK" or "nil"))

local http_result = "HTTP 自檢：尚未完成"
if http then
	core.after(2, function()
		http.fetch({ url = "http://host.docker.internal:17777/", timeout = 10 }, function(res)
			http_result = res.succeeded and "HTTP 自檢：成功" or ("HTTP 自檢：失敗 code=" .. tostring(res.code))
			core.log("action", "[island_core] " .. http_result)
		end)
	end)
else
	http_result = "HTTP 自檢：http_api 不可用"
end

-- 中文顯示測試實體（切片驗收後移除）
core.register_entity("island_core:marker", {
	initial_properties = {
		visual = "cube",
		visual_size = { x = 0.8, y = 1.6 },
		textures = {
			"island_sand.png", "island_sand.png", "island_sand.png",
			"island_sand.png", "island_sand.png", "island_sand.png",
		},
		physical = false,
		static_save = false,
		nametag = "中文顯示測試：林阿水說「今天天氣真好」",
		nametag_color = "#FFFFFF",
		nametag_bgcolor = "#00000080",
	},
})

core.register_on_joinplayer(function(player)
	local name = player:get_player_name()
	core.after(3, function()
		core.chat_send_player(name, "tiny_island：直徑 1 公里火山島。/grantme all 後按 K 飛行、J 加速。")
		core.chat_send_player(name, http_result)
	end)
end)
