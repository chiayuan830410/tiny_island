-- 不開遊戲引擎就把 mods 載進來：一個什麼都不做的假 core。
-- 共用：tools/puretest/run.lua（純計算的規則測試）、tools/walktime/run.lua（步行時間的量測）。

local M = {}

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

-- mods：照相依順序的 mod 名字；extra：要另外補上的 core 函式（例如量測用的 get_perlin）
function M.load(mods_dir, mods, extra)
	local current_mod
	local storage = { get_string = function() return "" end, set_string = function() end,
		get_int = function() return 0 end, set_int = function() end,
		get_float = function() return 0 end, set_float = function() end }
	-- 跟引擎同一條規矩：登記的名字要是「自己這個 mod:…」，替別的 mod 登記要在前面加「:」。
	-- 不照做引擎開不了機，純計算測試要先抓到（2027-01-01：island_items 替 island_nodes 登記曬架）
	local function own(name)
		if name:sub(1, 1) == ":" then
			return name:sub(2)
		end
		assert(not current_mod or name:sub(1, #current_mod + 1) == current_mod .. ":",
			("%s 在 %s 裡登記：名字要以「%s:」開頭，或前面加「:」"):format(name, tostring(current_mod), tostring(current_mod)))
		return name
	end
	-- 跟引擎同一條規矩（builtin/game/register.lua）：登記完的定義，直接往上面加新欄位會被悄悄丟掉
	--（改已經有的欄位可以）；要加得用 core.override_item。不照做的程式在這裡讀得到、到真引擎裡讀不到
	--（2027-01-01：石頭地的挖法直接寫在 core.registered_nodes[…]._mine 上）
	local function sealed(def)
		return setmetatable(def, { __newindex = function() end })
	end
	-- 開機時所有 mod 都載完才跑的那一批（register_on_mods_loaded）：假引擎也要跑，
	-- 不然只在那裡補上的資料（例如有陶碗才加的油燈配方）純計算測試看不到（2027-01-02：油燈第二條配方漏寫拆除工時，
	-- 純計算測試沒抓到、真引擎才抓到）
	local on_loaded = {}
	local real = {
		settings = {
			get = function() return nil end,
			get_bool = function(_, _, default) return default end,
			has = function() return false end, -- 設定檔裡什麼都沒寫
			set = function() end,
			remove = function() end,
		},
		registered_nodes = {}, registered_items = {}, registered_entities = {}, registered_craftitems = {},
		luaentities = {}, CONTENT_AIR = 126,
		get_modpath = function(name) return mods_dir .. name end,
		get_current_modname = function() return current_mod end,
		get_mod_storage = function() return storage end,
		get_worldpath = function() return "/tmp" end,
		get_us_time = function() return os.clock() * 1e6 end,
		get_timeofday = function() return 0.5 end,
		write_json = json,
		log = function(level, msg) if (msg or level):find("%[selftest%] 　") then print(msg or level) end end,
		register_node = function(name, def)
			if def.walkable == nil then
				def.walkable = true -- 引擎的預設：沒寫就是實心的
			end
			rawget(core, "registered_nodes")[own(name)] = sealed(def)
		end,
		register_craftitem = function(name, def) rawget(core, "registered_items")[own(name)] = sealed(def) end,
		-- 改寫已登記的定義（跟引擎一樣是把欄位蓋上去）：資料寫在 override 裡的屬性，純計算測試也要看得到
		override_item = function(name, fields)
			local def = rawget(core, "registered_nodes")[name] or rawget(core, "registered_items")[name]
			for k, v in pairs(def and fields or {}) do
				rawset(def, k, v)
			end
		end,
		-- 引擎在所有 mod 都載完之後才叫這些（「別的 mod 提供的東西存在才接上」都寫在這裡面）：
		-- 原本這裡不叫，那一段接出來的配方純計算測試看不到（2027-01-01：油燈的另一條配方）
		register_on_mods_loaded = function(fn) on_loaded[#on_loaded + 1] = fn end,
		-- 假世界是空的：找方塊、找身邊的東西一律什麼都沒有
		find_nodes_in_area = function() return {} end,
		find_nodes_in_area_under_air = function() return {} end,
		get_objects_inside_radius = function() return {} end,
	}
	for k, v in pairs(extra or {}) do
		real[k] = v
	end
	-- 其餘的 core.xxx 一律是「什麼都不做、回傳 nil」的函式
	core = setmetatable(real, { __index = function() return function() end end })
	minetest = core

	-- 引擎在別的檔裡補的數學函式（vector.round 用得到）
	math.round = math.round or function(x)
		return x >= 0 and math.floor(x + 0.5) or math.ceil(x - 0.5)
	end
	dofile("/builtin/vector.lua")
	dofile("/builtin/misc_helpers.lua")

	for _, name in ipairs(mods) do
		current_mod = name
		dofile(mods_dir .. name .. "/init.lua")
	end
	current_mod = nil -- 引擎也一樣：載完之後 get_current_modname() 是 nil
	for _, fn in ipairs(on_loaded) do
		fn()
	end
end

return M
