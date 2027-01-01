-- 構件的登記表（SPEC §4.2 遠處搭起來的東西）：現在哪裡有人搭起來的構件。
-- 為什麼要有：屋子遠遠就看得到，但每一輪感知不能為了找屋子掃整張地圖，
-- 沒人在附近的區塊也不在記憶體裡。做法跟火的登記表（fires.lua）一樣：
-- 「是不是構件」看節點的 buildpart 群組，不看名字；放下去就登記、拿掉就除名。
-- 遠處看到的不是一個一個構件，是「一處」：照 CELL_M 見方的格子彙整。

island_core.structures = {}
local M = island_core.structures

local CELL_M = 16  -- 多大一塊算「一處」（公尺）
M.CELL_M = CELL_M
local SAVE_S = 5   -- 每幾秒存一次（真實秒）

local storage = core.get_mod_storage()
local parts = {}   -- 位置雜湊 → true
local dirty = false
local sites        -- 彙整好的「一處一處」；parts 一變就丟掉重算

local function load()
	parts = core.deserialize(storage:get_string("structures")) or {}
	dirty, sites = false, nil
end
load()

local function save()
	if dirty then
		storage:set_string("structures", core.serialize(parts))
		dirty = false
	end
end

function M.is_part(nodename)
	local def = core.registered_nodes[nodename]
	return def ~= nil and (def.groups.buildpart or 0) > 0
end

local function add(pos)
	local h = core.hash_node_position(pos)
	if not parts[h] then
		parts[h] = true
		dirty, sites = true, nil
	end
end

local function remove(pos)
	local h = core.hash_node_position(pos)
	if parts[h] then
		parts[h] = nil
		dirty, sites = true, nil
	end
end

-- 每一處搭起來的東西：{ x, y, z＝那一處構件的中心, n＝幾個構件 }
function M.sites()
	if sites then
		return sites
	end
	local cells = {}
	for h in pairs(parts) do
		local p = core.get_position_from_hash(h)
		local key = math.floor(p.x / CELL_M) .. "," .. math.floor(p.z / CELL_M)
		local c = cells[key]
		if not c then
			c = { x = 0, y = 0, z = 0, n = 0 }
			cells[key] = c
		end
		c.x, c.y, c.z, c.n = c.x + p.x, c.y + p.y, c.z + p.z, c.n + 1
	end
	sites = {}
	for _, c in pairs(cells) do
		sites[#sites + 1] = { x = c.x / c.n, y = c.y / c.n, z = c.z / c.n, n = c.n }
	end
	-- 順序固定：同一個世界狀態要組出同一份快照（SPEC §7），不能跟著雜湊表的走訪順序變
	table.sort(sites, function(a, b)
		if a.x ~= b.x then
			return a.x < b.x
		end
		return a.z < b.z
	end)
	return sites
end

-- 自動測試用：丟掉記憶體裡的表，從存檔重讀（等同重開伺服器後的狀態）
function M.reload()
	save()
	load()
end

core.register_on_mods_loaded(function()
	for name, def in pairs(core.registered_nodes) do
		if (def.groups.buildpart or 0) > 0 then
			local construct, destruct = def.on_construct, def.on_destruct
			core.override_item(name, {
				on_construct = function(pos)
					add(pos)
					if construct then
						construct(pos)
					end
				end,
				on_destruct = function(pos)
					remove(pos)
					if destruct then
						destruct(pos)
					end
				end,
			})
		end
	end
end)

-- 補登：這張表出現之前就搭好的構件、不經 on_construct 放下去的構件
core.register_lbm({
	name = "island_core:track_structures",
	nodenames = { "group:buildpart" },
	run_at_every_load = true,
	action = function(pos)
		add(pos)
	end,
})

-- 核對：區塊載著、那一格已經不是構件＝拿掉（不經 on_destruct 的改動，例如整塊地被重寫）。
-- 不為了這張表把區塊載進來：沒載著的那幾筆留著不動
local function check()
	local gone = {}
	for h in pairs(parts) do
		local node = core.get_node_or_nil(core.get_position_from_hash(h))
		if node and not M.is_part(node.name) then
			gone[#gone + 1] = h
		end
	end
	for _, h in ipairs(gone) do
		parts[h] = nil
		dirty, sites = true, nil
	end
end

local t = 0
core.register_globalstep(function(dtime)
	t = t + dtime
	if t >= SAVE_S then
		t = 0
		check()
		save()
	end
end)
core.register_on_shutdown(save)
