-- 火的登記表（SPEC §3.5.1）：現在哪裡有燒著的火。
-- 為什麼要有：遠處的火光、煙看得到（§4.2），但每一輪感知不能為了找火掃整張地圖；
-- 而且沒人在附近的區塊不會跑（火的計時器停著），光看地圖上的方塊會以為它還在燒。
-- 「是不是火」看節點的 fire 群組，不看名字：營火、灶……只要資料上是火就會登記。

island_core.fires = {}
local M = island_core.fires

local SWEEP_S = 5 -- 每幾秒核對一次登記表（真實秒）

local storage = core.get_mod_storage()
-- 位置雜湊 → { x, y, z, out = 燒完的時刻（世界時鐘的模擬秒，island_clock.now()；nil＝不知道，沒記燒到什麼時候的火） }
local fires = {}
local dirty = false

local function load()
	fires = core.deserialize(storage:get_string("fires")) or {}
	dirty = false
end
load()

local function save()
	if dirty then
		storage:set_string("fires", core.serialize(fires))
		dirty = false
	end
end

function M.is_fire(nodename)
	local def = core.registered_nodes[nodename]
	return def ~= nil and (def.groups.fire or 0) > 0
end

local function add(pos)
	local h = core.hash_node_position(pos)
	if not fires[h] then
		fires[h] = { x = pos.x, y = pos.y, z = pos.z }
		dirty = true
	end
end

local function remove(pos)
	local h = core.hash_node_position(pos)
	if fires[h] then
		fires[h] = nil
		dirty = true
	end
end

-- 拿地圖核對一筆：
-- 區塊載著、那一格已經不是火＝拿掉（不經 on_destruct 的改動，例如整塊地被重寫）；
-- 區塊載著＝照那堆火自己記的時刻（節點 meta 的 out_at，世界時鐘，island_nodes.light_fire 寫的）記下什麼時候燒完；
-- 區塊沒在跑、燒完的時刻已過＝算熄了（方塊要等有人走近、引擎補跑計時器才會真的消失）。
local function check(h, rec, now)
	local node = core.get_node_or_nil(rec)
	if node and not M.is_fire(node.name) then
		fires[h] = nil
		dirty = true
		return false
	end
	if node then
		local at = core.get_meta(rec):get_float("out_at")
		local out = at > 0 and at or nil
		if out ~= rec.out then
			rec.out = out
			dirty = true
		end
	end
	-- 區塊在跑的火由它自己的計時器熄（熄的時候經 on_destruct 除名）；這裡只管沒在跑的
	if rec.out and now >= rec.out and not (node and core.compare_block_status(rec, "active")) then
		fires[h] = nil
		dirty = true
		return false
	end
	return true
end

-- 現在燒著的每一堆火的位置（每筆都先拿地圖核對過）
function M.list()
	local now = island_clock.now()
	local out = {}
	for h, rec in pairs(fires) do
		if check(h, rec, now) then
			out[#out + 1] = rec
		end
	end
	return out
end

-- 自動測試用：丟掉記憶體裡的表，從存檔重讀（等同重開伺服器後的狀態）
function M.reload()
	save()
	load()
end

-- 所有「是火」的節點：放下去就登記、拿掉就除名。等全部 mod 載完才掛，
-- 這樣別的 mod 之後才註冊的火（或它們自己的 on_construct）也包得到
core.register_on_mods_loaded(function()
	for name, def in pairs(core.registered_nodes) do
		if (def.groups.fire or 0) > 0 then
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
	local n = 0
	for _ in pairs(fires) do
		n = n + 1
	end
	core.log("action", "[island_core] 火的登記表：讀到 " .. n .. " 堆火")
end)

-- 補登：這張表出現之前就在燒的火、不經 on_construct 放下去的火
core.register_lbm({
	name = "island_core:track_fires",
	nodenames = { "group:fire" },
	run_at_every_load = true,
	action = function(pos)
		add(pos)
	end,
})

local t = 0
core.register_globalstep(function(dtime)
	t = t + dtime
	if t >= SWEEP_S then
		t = 0
		M.list()
		save()
	end
end)
core.register_on_shutdown(save)
