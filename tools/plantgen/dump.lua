-- 把遊戲裡植物方塊的定義與樹形印成 JSON（給 plantgen.py 畫總覽圖）。
-- 做法跟 tools/puretest 一樣：給一個假的 core，直接載入 island_nodes/plants.lua，
-- 所以總覽圖上的樹形、方塊形狀、用哪張貼圖，都是遊戲自己的那一份，不另外抄。
local MOD = arg[1] -- island_nodes 的路徑
local HT = tonumber(arg[2]) or 5 -- 總覽圖上每棵樹畫幾格高的樹幹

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

local nodes = {}
core = setmetatable({
	registered_nodes = nodes,
	get_modpath = function() return MOD end,
	register_node = function(name, def) nodes[name] = def end,
}, { __index = function() return function() end end })
island_nodes = {}
dofile(MOD .. "/plants.lua")

local out = { nodes = {}, trees = {}, bushes = {}, bamboo = {}, crown_leaves = island_nodes.CROWN_LEAVES }
for name, def in pairs(nodes) do
	out.nodes[name] = {
		zh = def.description, tiles = def.tiles, drawtype = def.drawtype or "normal",
		boxes = def.node_box and (type(def.node_box.fixed[1]) == "table" and def.node_box.fixed or { def.node_box.fixed }) or nil,
		scale = def.visual_scale,
	}
end
for id, sp in pairs(island_nodes.TREES) do
	out.trees[id] = { zh = sp.zh, cells = island_nodes.tree_cells(id, HT, false),
		fruit_leaf = "island_nodes:leaves_" .. id .. "_fruit", leaf = "island_nodes:leaves_" .. id,
		trunk = "island_nodes:trunk_" .. id }
end
for id, b in pairs(island_nodes.BUSHES) do
	out.bushes[id] = { zh = b.zh, node = "island_nodes:" .. (b.fruit_node or b.node) } -- 有果的樣子比較認得出來
end
local BAMBOO_HT = 6
for i = 1, BAMBOO_HT do
	out.bamboo[i] = { 0, i, 0, island_nodes.bamboo_at(i, BAMBOO_HT) }
end
print(json(out))
