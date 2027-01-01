-- 不開遊戲跑「純計算」的規則案例（island_selftest/cases_pure.lua）。
-- 做法：給一個什麼都不做的假 core，把需要的 mod 照相依順序載進來，再跑案例。
-- 這裡的案例在完整測試（tools/selftest.sh）裡也會在真的引擎裡再跑一次；
-- 這支只是為了改這類規則時一秒內知道結果，不用等伺服器開機。

local MODS_DIR = "/game/mods/"
-- 案例用得到的 mod，照相依順序
local LOAD = { "island_core", "island_nodes", "island_mapgen", "island_items", "island_body", "island_weather",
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
	-- 改寫已登記的定義（跟引擎一樣是把欄位蓋上去）：資料寫在 override 裡的屬性，純計算測試也要看得到
	override_item = function(name, fields)
		local def = rawget(core, "registered_nodes")[name] or rawget(core, "registered_items")[name]
		for k, v in pairs(def and fields or {}) do
			def[k] = v
		end
	end,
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

-- 跟遊戲裡同一套 T.check／T.eq；純計算的案例不能等世界（沒有 T.wait）
local cases, T = {}, {}
island_selftest = { T = T, case = function(name, fn) cases[#cases + 1] = { name = name, fn = fn } end }
function T.check(cond, what)
	if not cond then error("檢查失敗：" .. tostring(what), 2) end
	return true
end
function T.eq(got, want, what)
	if got ~= want then
		error(("檢查失敗：%s（得到 %s，應為 %s）"):format(what, tostring(got), tostring(want)), 2)
	end
end
dofile(MODS_DIR .. "island_selftest/cases_pure.lua")

local filter, pass, fail = arg[1] or "", 0, 0
for _, c in ipairs(cases) do
	if filter == "" or c.name:find(filter, 1, true) then
		local ok, err = xpcall(c.fn, debug.traceback)
		print((ok and "✓ " or "✗ ") .. c.name .. (ok and "" or ("：" .. tostring(err))))
		pass, fail = pass + (ok and 1 or 0), fail + (ok and 0 or 1)
	end
end
print(("結果：%d 通過／%d 失敗"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
