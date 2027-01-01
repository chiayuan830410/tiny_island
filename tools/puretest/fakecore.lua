-- 假的 core＋把 mod 照相依順序載進來：run.lua（純計算測試）與 tools/icons/list_items.lua（列物品給縮圖產生器）共用。
-- 什麼都不做的 core，只夠讓資料表與規則函式載得起來。回傳 mod 資料夾的路徑。

local MODS_DIR = "/game/mods/"
-- 案例用得到的 mod，照相依順序
local LOAD = { "island_core", "island_nodes", "island_items", "island_body", "island_weather",
	"island_actors", "island_brain", "island_opening" }

local function json(v)
	local t = type(v)
	if t == "table" then
		local out = {}
		if #v > 0 or next(v) == nil then
			for i, x in ipairs(v) do out[i] = json(x) end
			return "[" .. table.concat(out, ",") .. "]"
		end
		for k, x in pairs(v) do out[#out + 1] = json(tostring(k)) .. ":" .. json(x) end
		return "{" .. table.concat(out, ",") .. "}"
	elseif t == "string" then
		return '"' .. v:gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"'
	end
	return tostring(v)
end

local current_mod
local storage = { get_string = function() return "" end, set_string = function() end,
	get_int = function() return 0 end, set_int = function() end,
	get_float = function() return 0 end, set_float = function() end }
local real = {
	settings = {
		get = function() return nil end,
		get_bool = function(_, _, default) return default end,
	},
	registered_nodes = {}, registered_items = {}, registered_entities = {}, registered_craftitems = {},
	luaentities = {}, CONTENT_AIR = 126,
	get_modpath = function(name) return MODS_DIR .. name end,
	get_current_modname = function() return current_mod end,
	get_mod_storage = function() return storage end,
	get_worldpath = function() return "/tmp" end,
	get_us_time = function() return os.clock() * 1e6 end,
	get_timeofday = function() return 0.5 end,
	write_json = json,
	log = function(level, msg) if (msg or level):find("%[selftest%] 　") then print(msg or level) end end,
	register_node = function(name, def) rawget(core, "registered_nodes")[name] = def end,
	register_craftitem = function(name, def) rawget(core, "registered_items")[name] = def end,
}
-- 其餘的 core.xxx 一律是「什麼都不做、回傳 nil」的函式
core = setmetatable(real, { __index = function() return function() end end })
minetest = core

dofile("/builtin/vector.lua")
dofile("/builtin/misc_helpers.lua")

for _, name in ipairs(LOAD) do
	current_mod = name
	dofile(MODS_DIR .. name .. "/init.lua")
end


return MODS_DIR
