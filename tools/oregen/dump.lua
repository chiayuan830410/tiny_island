-- 把遊戲自己的礦表（island_nodes/ore_data.lua）與礦點位置（island_mapgen/ore_sites.lua）印成 JSON，
-- 給 oregen.py 畫圖：圖上的位置、數量就是遊戲裡真的那一份，不另外抄。兩個檔都是純資料，不需要假的 core。
local MODS = arg[1]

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

local D = dofile(MODS .. "/island_nodes/ore_data.lua")
local S = dofile(MODS .. "/island_mapgen/ore_sites.lua")
local caves = {}
for i, c in ipairs(S.caves()) do
	caves[i] = { mouth = c.mouth, cells = c.cells }
end
print(json({ ores = D.ORES, fumarole = D.FUMAROLE, plan = S.plan(), caves = caves, site_zh = S.SITE_ZH }))
