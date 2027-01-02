-- island_fire：火的延燒（SPEC §3.5.4）。
-- 規則在 model.lua（純計算）、推進在 sim.lua（登記表＋照時刻排的事）；這個檔把它們接到真的地圖：
-- 哪一格是什麼燃料、著火時放火焰、燒完換成焦地或拿掉、雨澆熄、營火與灶的火星、存檔。
-- 對人的後果（燙傷）在 island_body，由 island_actors 把「身邊有沒有火焰」餵進去；動物逃火在 island_animals。

island_fire = {}
local MP = core.get_modpath("island_fire")
island_fire.model = dofile(MP .. "/model.lua")
island_fire.Sim = dofile(MP .. "/sim.lua")

local model = island_fire.model
local FUELS, CFG = model.FUELS, model.CFG

local FLAME = "island_nodes:flame"
local DOUSE_MM_H = 1        -- 雨下到這麼大，淋得到的火就熄（mm/小時；跟營火同一條線，SPEC §3.3）
local RAIN_SWEEP_S = 3      -- 每幾秒看一次雨有沒有澆熄火（真實秒；只是查看的間隔）
local RAIN_SWEEP_MAX = 2000 -- 一次最多澆熄幾格（其餘下一次）
local RETRY_S = 2           -- 等地圖載入的事每幾秒重試一次（真實秒）
local WAIT_GIVE_UP_S = 60   -- 同一批事等地圖等了這麼久還沒好就放棄（真實秒）：那幾格當作沒東西可燒
local SAVE_S = 30           -- 登記表每幾秒存檔一次（真實秒）
local BLOCK_M = 16
local ITEM_BURN_M = 1.0     -- 火焰旁邊這麼近、地上會燒的東西一起燒掉（公尺）
local PARTIAL_FRAC = 0.5    -- 還沒燒到這個比例就被弄熄的構件、樹叢：東西還在；超過就算燒掉了【假設】
island_fire.HEAT_NEAR_M = 3    -- 離火焰這麼近，熱得會燙傷（公尺）【假設】
island_fire.HEAT_FLAME_M = 0.9 -- 這麼近＝人在火裡（公尺；同一格，或緊貼著隔壁那一格的火）

-- 節點 → 燃料種類（節點資料上的 _fuel／_surface_fuel；不比名字）
local fuel_of, surface_of = {}, {}
core.register_on_mods_loaded(function()
	for name, def in pairs(core.registered_nodes) do
		for field, map in pairs({ _fuel = fuel_of, _surface_fuel = surface_of }) do
			if def[field] then
				assert(FUELS[def[field]], name .. " 的 " .. field .. " 不在燃料表裡：" .. tostring(def[field]))
				map[name] = def[field]
			end
		end
	end
end)

-- ------------------------------------------------------------------
-- 地圖：火燒到沒有載入的地方，就把那一塊讀進來（已經生成過的當場讀；還沒生成的請引擎生成，
-- 那件事先等著，生成好了照原本的時刻接著算）。只讀火碰到的區塊，不預先載入整片
-- ------------------------------------------------------------------
local emerging = {}
local need_retry = false
local function node_at(p)
	local n = island_core.node_at(p)
	if n then
		return n
	end
	local b = { x = math.floor(p.x / BLOCK_M), y = math.floor(p.y / BLOCK_M), z = math.floor(p.z / BLOCK_M) }
	local h = core.hash_node_position(b)
	if not emerging[h] then
		emerging[h] = true
		local minp = vector.multiply(b, BLOCK_M)
		core.emerge_area(minp, vector.add(minp, BLOCK_M - 1), function(_, _, remaining)
			if remaining == 0 then
				emerging[h] = nil
				need_retry = true
			end
		end)
	end
	return nil
end

-- 某個時刻的天氣（同一個十分鐘只算一次；測試覆寫天氣時不記）
local wx_cache, wx_n = {}, 0
local function weather(t)
	local k = math.floor(t / 600)
	local w = not island_weather.force and wx_cache[k]
	if not w then
		local wx, wz = island_weather.wind_dir(t)
		w = { raining = island_weather.rain_rate(t) >= DOUSE_MM_H, since = island_weather.hours_since_rain(t),
			moist = island_weather.moist(math.floor(t / 86400)), wind = island_weather.wind(t), wx = wx, wz = wz }
		if not island_weather.force then
			if wx_n > 2000 then
				wx_cache, wx_n = {}, 0
			end
			wx_cache[k], wx_n = w, wx_n + 1
		end
	end
	return w
end

local world = {}

function world.fuel_at(x, y, z)
	local p = { x = x, y = y, z = z }
	local n = node_at(p)
	if not n then
		return "wait"
	end
	local f = fuel_of[n.name]
	if f or n.name ~= "air" then
		return f
	end
	p.y = y - 1
	local b = node_at(p)
	if not b then
		return "wait"
	end
	return surface_of[b.name]
end

local grass = rawget(_G, "island_grass")
function world.dryness(x, y, z, F, t)
	local w = weather(t)
	local p = { x = x, y = y, z = z }
	local load
	if F.surface and grass then
		local c = grass.cell(x, z, y)
		load = c and c.k > 0 and c.b / c.k or nil -- 那一帶的草量還不知道（地圖沒載全）＝不打折
	end
	return model.dryness(F, { raining = w.raining, since_rain_h = w.since, moist = w.moist, load = load,
		sheltered = F.built and island_weather.sheltered(p) })
end

function world.wind(t)
	local w = weather(t)
	return w.wind, w.wx, w.wz
end

world.rand = island_clock.rand

local dirty = false
local crate = rawget(_G, "island_crate")
local items = rawget(_G, "island_items")

-- 這樣東西（物品或構件）會不會燒：物品看 island_items.FLAMMABLE，構件看它的節點是不是燃料
local function flammable(name)
	return (items and items.FLAMMABLE and items.FLAMMABLE[name]) or fuel_of[name] ~= nil
end

-- 腳下那一格：跟走路同一格（island_move 用 floor(y+0.51)、floor(x+0.5)）
local function foot_cell(pos)
	return { x = math.floor(pos.x + 0.5), y = math.floor(pos.y + 0.51), z = math.floor(pos.z + 0.5) }
end

local function actors()
	return rawget(_G, "island_actors")
end

-- 還在掉的爆竹：等落地再擺，不擺進半空（SPEC §3.5.1）
local pending_crackers = {}
local FALL_V = 0.05 -- 速度小過這個就當落地了（公尺／真實秒）【假設：只為了分辨還在掉】

local function item_falling(obj)
	local v = obj.get_velocity and obj:get_velocity()
	if not v then
		return false
	end
	return math.abs(v.y) > FALL_V or (v.x * v.x + v.z * v.z) > FALL_V * FALL_V
end

local function is_flame_at(pos)
	local n = core.get_node(pos)
	if n.name == FLAME then
		return true
	end
	local def = core.registered_nodes[n.name]
	return def and def.groups and (def.groups.flame or 0) > 0
end

-- 周圍 26 格（Chebyshev 距離 1，含斜上、斜下）有沒有火焰
local function flame_in_26(cell)
	for dx = -1, 1 do
		for dy = -1, 1 do
			for dz = -1, 1 do
				if dx ~= 0 or dy ~= 0 or dz ~= 0 then
					if is_flame_at({ x = cell.x + dx, y = cell.y + dy, z = cell.z + dz }) then
						return true
					end
				end
			end
		end
	end
	return false
end

-- 擺著的火藥包、火藥桶：拿掉那一格、在原地炸，不把那一格變成火焰
local function detonate_placed(cell)
	local def = core.registered_nodes[core.get_node(cell).name]
	if not (def and def._blast_j) then
		return false
	end
	core.remove_node(cell)
	local A = actors()
	if A and A.detonate then
		A.detonate(nil, cell, def._blast_j)
	end
	dirty = true
	return true
end

-- 這一格剛變成火焰：周圍擺著的火藥包、火藥桶立刻炸，不等那一格自己被點著
local function blast_placed_around(flame_cell)
	for dx = -1, 1 do
		for dy = -1, 1 do
			for dz = -1, 1 do
				if dx ~= 0 or dy ~= 0 or dz ~= 0 then
					detonate_placed({ x = flame_cell.x + dx, y = flame_cell.y + dy, z = flame_cell.z + dz })
				end
			end
		end
	end
end

function island_fire.maybe_blast_placed(cell)
	if flame_in_26(cell) then
		return detonate_placed(cell)
	end
	return false
end

-- 掉在地上的爆竹落地之後：擺回腳下那一格再燒；那一格有別的東西就留在地上
local function place_landed_cracker(obj, name, ipos)
	local under = foot_cell(ipos)
	local under_name = core.get_node(under).name
	-- 空氣、火焰以外才算佔著；當成有東西的話，已經在燒的格子永遠擺不回去
	if under_name ~= "air" and under_name ~= FLAME then
		return true
	end
	core.set_node(under, { name = name })
	obj:remove()
	local sim = island_fire.sim
	local burning = sim and sim.cells[island_fire.Sim.hash(under.x, under.y, under.z)]
	if burning then
		-- 這一格已經在燒：改成竹構件從現在燒起，不能再 ignite（登記表裡已有這一格）
		sim:reburn(burning, "bamboo_build", name)
		core.set_node(under, { name = FLAME })
	else
		island_fire.ignite(under)
	end
	return true
end

-- 火碰到掉在地上的火藥包、火藥桶、爆竹（SPEC §3.5.1）。回傳 true＝這件已經處理過，不要再當一般燒掉
local function touch_dropped(obj, name, ipos)
	local items = rawget(_G, "island_items")
	if not items then
		return false
	end
	if items.POWDER_BLAST_IDS and items.POWDER_BLAST_IDS[name] then
		-- 掉在地上的：在那個位置立刻炸，不是只把東西刪掉。距離仍是 1 m，不改成 26 格
		local def = core.registered_nodes[name] or core.registered_items[name]
		obj:remove()
		local A = actors()
		if A and A.detonate and def and def._blast_j then
			A.detonate(nil, ipos, def._blast_j)
		end
		return true
	end
	if items.POWDER_BANG_IDS and items.POWDER_BANG_IDS[name] then
		if item_falling(obj) then
			pending_crackers[obj] = name
			return true
		end
		return place_landed_cracker(obj, name, ipos)
	end
	return false
end

-- 容器燒掉、東西掉到地上之後：地上那條火焰條件若已成立，立刻套用
local function apply_ground_after_drop(obj, name, pos)
	if not obj or not obj:get_pos() then
		return
	end
	local items = rawget(_G, "island_items")
	if not items then
		return
	end
	local ipos = obj:get_pos() or pos
	if items.POWDER_BLAST_IDS and items.POWDER_BLAST_IDS[name] then
		if island_fire.near(ipos, ITEM_BURN_M)[1] then
			touch_dropped(obj, name, ipos)
		end
		return
	end
	if items.POWDER_BANG_IDS and items.POWDER_BANG_IDS[name] then
		-- 地上那條火焰條件成立才套；沒有火焰就留在地上
		if island_fire.near(ipos, ITEM_BURN_M)[1] then
			touch_dropped(obj, name, ipos)
		end
	end
end

local function retry_pending_crackers()
	for obj, name in pairs(pending_crackers) do
		local ipos = obj.get_pos and obj:get_pos()
		if not ipos then
			pending_crackers[obj] = nil
		elseif not item_falling(obj) then
			pending_crackers[obj] = nil
			place_landed_cracker(obj, name, ipos)
		end
	end
end

-- 掉在地上的火藥包、火藥桶、爆竹：只在這些東西還在的時候看它們，不掃每一格火焰、也不掃地圖。
-- 火已經在燒、東西後來才進到 1 m 內：火藥包／火藥桶炸；爆竹仍等落地（SPEC §3.5.1）
local dropped_powder = {}

local function powder_drop_name(obj)
	local le = obj.get_luaentity and obj:get_luaentity()
	if not (le and le.name == "__builtin:item" and le.itemstring) then
		return nil
	end
	return ItemStack(le.itemstring):get_name()
end

local function note_dropped_powder(obj)
	local bag = rawget(_G, "island_items")
	local name = obj and powder_drop_name(obj)
	if bag and name and ((bag.POWDER_BLAST_IDS and bag.POWDER_BLAST_IDS[name])
		or (bag.POWDER_BANG_IDS and bag.POWDER_BANG_IDS[name])) then
		dropped_powder[obj] = true
	end
end

-- 這裡還看不到底下的 local sim（宣告在後面），所以走 island_fire.near
local function catch_dropped_powder()
	if next(dropped_powder) == nil then
		return
	end
	local bag = rawget(_G, "island_items")
	if not bag then
		return
	end
	for obj in pairs(dropped_powder) do
		local ipos = obj.get_pos and obj:get_pos()
		local name = ipos and powder_drop_name(obj)
		if not ipos or not name then
			dropped_powder[obj] = nil
		elseif (bag.POWDER_BLAST_IDS and bag.POWDER_BLAST_IDS[name])
			or (bag.POWDER_BANG_IDS and bag.POWDER_BANG_IDS[name]) then
			-- 距離仍是掉落物那條 1 m，不改成擺著的 26 格
			if island_fire.near(ipos, ITEM_BURN_M)[1] then
				if bag.POWDER_BANG_IDS and bag.POWDER_BANG_IDS[name] then
					if item_falling(obj) then
						pending_crackers[obj] = name
					elseif not pending_crackers[obj] then
						touch_dropped(obj, name, ipos)
						dropped_powder[obj] = nil
					end
				else
					touch_dropped(obj, name, ipos)
					dropped_powder[obj] = nil
				end
			end
		else
			dropped_powder[obj] = nil
		end
	end
end

-- 掉落物一出現就登記：之後每步只看這張表，費用跟著地上的火藥件數走
core.register_on_mods_loaded(function()
	local ent = core.registered_entities["__builtin:item"]
	if not ent then
		return -- 純計算測試沒有引擎內建的掉落物實體
	end
	local old = ent.on_activate
	ent.on_activate = function(self, staticdata, dtime_s)
		if old then
			old(self, staticdata, dtime_s)
		end
		note_dropped_powder(self.object)
	end
	-- 剛丟到地上的（core.add_item）是先生出實體、之後才 set_item：on_activate 那一刻還沒有物品，
	-- 認不出是不是火藥包、爆竹，所以 set_item 之後再登記一次（讀檔回來的在 on_activate 就有物品）
	local old_set = ent.set_item
	ent.set_item = function(self, ...)
		old_set(self, ...)
		note_dropped_powder(self.object)
	end
end)

function world.on_ignite(cell)
	local node = core.get_node(cell)
	if node.name ~= "air" and node.name ~= FLAME then
		cell.was, cell.p2 = node.name, node.param2
		if crate and crate.is_crate(cell) then
			cell.items = crate.contents(cell)
		end
	end
	local def = core.registered_nodes[node.name]
	-- 擺著的火藥包、火藥桶：這一格自己被點著也炸、拿掉，不把那一格變成火焰
	if def and def._blast_j then
		core.remove_node(cell)
		cell.spent = true
		local A = actors()
		if A and A.detonate then
			A.detonate(nil, cell, def._blast_j)
		end
		dirty = true
		return
	end
	core.set_node(cell, { name = FLAME })
	-- 周圍 26 格裡擺著的火藥包、火藥桶：火焰一到就炸，不等那一格自己被點著
	blast_placed_around(cell)
	-- 火焰旁邊地上會燒的東西（柴、竹竿、茅草…）一起燒掉。地上的東西只有在有人在附近的區塊才存在
	for _, obj in ipairs(core.get_objects_inside_radius(cell, ITEM_BURN_M)) do
		local le = obj:get_luaentity()
		local ipos = obj:get_pos()
		local name = le and le.name == "__builtin:item" and ItemStack(le.itemstring):get_name()
		if name and ipos and touch_dropped(obj, name, ipos) then
			-- 火藥包、火藥桶、爆竹走上面那一條
		elseif name and flammable(name) then
			obj:remove()
		end
	end
	dirty = true
end

function world.on_out(cell, how)
	dirty = true
	local F = FUELS[cell.f]
	if not node_at(cell) then
		return -- 那一塊讀不進來：火焰方塊留在地圖上，等那一塊載入時收掉（下面的 LBM）
	end
	local here = core.get_node(cell).name == FLAME
	if F.surface then
		if here then
			core.remove_node(cell)
		end
		local below = { x = cell.x, y = cell.y - 1, z = cell.z }
		local bname = core.get_node(below).name
		local burnt = core.registered_nodes[bname] and core.registered_nodes[bname]._burnt
		if burnt then
			core.swap_node(below, { name = burnt })
			if grass then
				grass.burn(cell.x, cell.z, cell.y, bname)
			end
		end
		return
	end
	if not here then
		return -- 那一格已經被換成別的東西
	end
	local burned = (island_clock.now() - cell.t0) / F.burn_s
	if how == "doused" and burned < PARTIAL_FRAC and cell.was then
		-- 才剛燒起來就熄了：東西還在
		if cell.items and crate then
			crate.place(cell, cell.items, { name = cell.was, param2 = cell.p2 }) -- 放回原本那一種箱籃架櫃，不是開局的貨箱
		else
			core.set_node(cell, { name = cell.was, param2 = cell.p2 })
		end
		return
	end
	if F.after then
		core.set_node(cell, { name = F.after })
	else
		core.remove_node(cell)
	end
	if F.drop then
		core.add_item(cell, F.drop[1] .. " " .. F.drop[2])
	end
	-- 貨箱燒掉：火藥包、火藥桶、爆竹掉在地上再照地上的規則；燒不掉的東西留在原地；其餘會燒的一起沒了
	for _, it in ipairs(cell.items or {}) do
		local powder = items and ((items.POWDER_BLAST_IDS and items.POWDER_BLAST_IDS[it.name])
			or (items.POWDER_BANG_IDS and items.POWDER_BANG_IDS[it.name]))
		if powder then
			local obj = items.drop(cell, it.name, it.count or 1, it.used, it.hw, it.no)
			apply_ground_after_drop(obj, it.name, cell)
		elseif not flammable(it.name) then
			items.drop(cell, it.name, it.count or 1, it.used, it.hw, it.no)
		end
	end
	-- 爆竹燒完才響；提早弄熄東西還在，不響（SPEC §3.5.1）
	local was = cell.was and core.registered_nodes[cell.was]
	if how == "burnt" and was and was._bang then
		local A = actors()
		local hear = island_items and island_items.RANGED["island_items:matchlock"]
		if A and A.hear_bang and hear then
			A.hear_bang(cell, hear.hear_m, "一聲爆竹響")
		end
	end
end

local sim = island_fire.Sim.new(world)
island_fire.sim = sim

-- ------------------------------------------------------------------
-- 存檔：正在燒的格子、預定著火的格子。重開機照時刻接著燒
-- ------------------------------------------------------------------
local storage = core.get_mod_storage()
local function save()
	if not dirty then
		return
	end
	dirty = false
	local cells, pending = {}, {}
	for _, c in pairs(sim.cells) do
		cells[#cells + 1] = c
	end
	for _, e in ipairs(sim.heap) do
		if e.k == 1 and sim.pending[island_fire.Sim.hash(e.x, e.y, e.z)] == e.t then
			pending[#pending + 1] = { x = e.x, y = e.y, z = e.z, t = e.t, ros = e.ros }
		end
	end
	for _, e in ipairs(sim.waiting) do
		-- 等著「引燃旁邊」的那種不存：重開機後不補（只在當機那一瞬間、火線碰到還沒生成的地才會少算）
		if e.k == 1 then
			pending[#pending + 1] = { x = e.x, y = e.y, z = e.z, t = e.t, ros = e.ros }
		end
	end
	storage:set_string("state", core.serialize({ cells = cells, pending = pending }))
end
local function load()
	local st = core.deserialize(storage:get_string("state")) or {}
	sim.now_hint = island_clock.now()
	for _, c in ipairs(st.cells or {}) do
		sim:restore(c)
	end
	for _, e in ipairs(st.pending or {}) do
		sim:schedule(e.x, e.y, e.z, e.t, e.ros)
	end
end
load()
core.register_on_shutdown(function()
	dirty = dirty or sim.count > 0 or sim.heap[1] ~= nil
	save()
end)

-- 自動測試用：存檔、丟掉記憶體裡的狀態、從存檔重讀（等同重開伺服器）
function island_fire.reload()
	dirty = true
	save()
	sim = island_fire.Sim.new(world)
	island_fire.sim = sim
	load()
end

-- 登記表裡沒有的火焰方塊（存檔前當機留下的、那一塊讀不進來時沒收掉的）：載入時收掉，底下的草地算燒過
core.register_lbm({
	name = "island_fire:stale_flames",
	nodenames = { "group:flame" },
	run_at_every_load = true,
	action = function(pos)
		if not sim.cells[island_fire.Sim.hash(pos.x, pos.y, pos.z)] then
			core.remove_node(pos)
			local below = vector.offset(pos, 0, -1, 0)
			local def = core.registered_nodes[core.get_node(below).name]
			if def and def._burnt then
				core.swap_node(below, { name = def._burnt })
			end
		end
	end,
})

-- 焦地上的草長回來（SPEC §3.5.4；草量照草場的生長算，island_animals/grass.lua）
local REGROW_CHECK_S = 120 -- 每幾秒看一次（真實秒；長不長得回來看的是世界時鐘的天數與草量）
if grass then
	core.register_abm({
		label = "island_fire:regrow",
		nodenames = { "group:scorched" },
		interval = REGROW_CHECK_S,
		chance = 4,
		action = function(pos, node)
			local def = core.registered_nodes[node.name]
			if def._was and grass.regrown(pos.x, pos.z, pos.y) then
				core.swap_node(pos, { name = def._was })
			end
		end,
	})
end

-- ------------------------------------------------------------------
-- 對外
-- ------------------------------------------------------------------
-- 讓 pos 那一格現在燒起來（那一格要是燃料，不然什麼都不會發生）。自動測試、觀察者指令用
function island_fire.ignite(pos)
	local p = vector.round(pos)
	sim:schedule(p.x, p.y, p.z, island_clock.now(), 0)
end

function island_fire.count()
	return sim.count
end

-- pos 周圍 r 公尺內在燒的格子 { { cell＝{x,y,z,f,ros,…}, d＝距離 }, … }，近的在前
function island_fire.near(pos, r)
	return sim:near(pos, r)
end

function island_fire.blazes()
	return sim:blazes()
end

-- 人站在 pos（腳的位置）：身邊的火焰有多近。"flame"＝人在火裡、"near"＝熱得會燙傷、nil＝沒事
function island_fire.heat_at(pos)
	local hit = sim:near(vector.offset(pos, 0, 0.8, 0), island_fire.HEAT_NEAR_M)[1]
	if hit then
		return hit.d <= island_fire.HEAT_FLAME_M and "flame" or "near"
	end
end

-- 把一格弄熄（潑水、拍打）。回傳 true＝那一格本來在燒
function island_fire.put_out(cell)
	return sim:douse(cell.x, cell.y, cell.z) ~= nil
end

-- 營火、灶這類圍著的火把火星濺到旁邊（SPEC §3.5.4「火源」）：看節點資料上的 _spark
--   p＝每一輪、旁邊每一格被引燃的機率再乘多少；up＝往上搆得到幾格
-- round＝第幾輪（同一輪同一堆火的結果固定）。回傳 false＝那不是會濺火星的火
-- 火星搆得到的格子：身邊一圈、往下一格、往上 up 格（同一個 up 只算一次）
local spark_offsets = {}
local function spark_cells(up)
	local offs = spark_offsets[up]
	if not offs then
		offs = {}
		for _, o in ipairs(model.NEAR) do
			if o[2] >= -1 and o[2] <= up then
				offs[#offs + 1] = o
			end
		end
		spark_offsets[up] = offs
	end
	return offs
end

function island_fire.spark_from(pos, round, t)
	local node = node_at(pos)
	local sp = node and core.registered_nodes[node.name] and core.registered_nodes[node.name]._spark
	if not sp then
		return false
	end
	sim:spread({ x = pos.x, y = pos.y, z = pos.z, n = round, strength = sp.p, offsets = spark_cells(sp.up) },
		t or island_clock.now())
	return true
end

-- 自動測試用：把某一種地面暫時當成上面長著某一種燃料（fuel＝nil 還原）。Ken 2027-01-02 定草不燒之後，
-- 世界裡沒有「一片自己燒得開的地」；火藥、燒傷、撲滅、動物躲火那些案例要一片火當引子，就拿草地暫時當回燃料。
-- 正式環境沒有人叫這個
function island_fire.test_surface(name, fuel)
	assert(fuel == nil or FUELS[fuel], "不在燃料表裡：" .. tostring(fuel))
	surface_of[name] = fuel
end

-- 自動測試用：false＝營火、灶不自己濺火星（別組的案例在草地上生營火，不該有一搭沒一搭地把測試場地燒掉；
-- 火的案例自己叫 spark_from）。正式環境一律是 true
island_fire.sparks = true

-- 給觀察者與量測看的數字
local perf = { max_ms = 0, max_lag_s = 0, max_events = 0 }
function island_fire.stats()
	return { burning = sim.count, queued = #sim.heap, waiting = #sim.waiting, lag_s = sim:lag(island_clock.now()),
		ignited = sim.stats.ignited, burnt = sim.stats.burnt, doused = sim.stats.doused,
		max_ms = perf.max_ms, max_lag_s = perf.max_lag_s, max_events = perf.max_events }
end

-- ------------------------------------------------------------------
-- 每一步：處理時刻到了的事（有上限）、雨、火星、存檔
-- ------------------------------------------------------------------
local t_rain, t_retry, t_save, spark_round = 0, 0, 0, nil
local t_wait, stuck_t = 0, nil -- 等地圖等了多久、卡在哪個時刻
local was_burning = false
core.register_globalstep(function(dtime)
	catch_dropped_powder()
	retry_pending_crackers()
	local now = island_clock.now()
	if sim.heap[1] and sim.heap[1].t <= math.min(now, sim.wait_t or now) then
		local t0 = core.get_us_time()
		local budget = CFG.ms_per_step * 1000
		local n = sim:run(now, CFG.events_per_step, function()
			return core.get_us_time() - t0 > budget
		end)
		perf.max_ms = math.max(perf.max_ms, (core.get_us_time() - t0) / 1000)
		perf.max_events = math.max(perf.max_events, n)
		perf.max_lag_s = math.max(perf.max_lag_s, sim:lag(now))
	end
	-- 事件紀錄（只給觀察者）：一場火開始、結束各記一筆
	local burning = sim.count > 0
	if burning ~= was_burning then
		was_burning = burning
		island_core.event(burning and "wildfire_start" or "wildfire_end",
			{ ignited = sim.stats.ignited, doused = sim.stats.doused })
	end
	if #sim.waiting > 0 then
		t_retry, t_wait = t_retry + dtime, t_wait + dtime
		if t_wait >= WAIT_GIVE_UP_S and sim.wait_t == stuck_t then
			core.log("warning", "[island_fire] 地圖一直載不進來，放棄 " .. sim:drop_waiting() .. " 件等著的事")
		elseif need_retry or t_retry >= RETRY_S then
			t_retry, need_retry = 0, false
			if sim.wait_t ~= stuck_t then
				stuck_t, t_wait = sim.wait_t, 0
			end
			sim:retry_waiting()
		end
	else
		t_wait, stuck_t = 0, nil
	end
	-- 雨：淋得到的火焰熄掉（頭上有頂的不受影響）
	t_rain = t_rain + dtime
	if t_rain >= RAIN_SWEEP_S then
		t_rain = 0
		if burning and island_weather.rain_rate() >= DOUSE_MM_H then
			local n = 0
			for _, cell in pairs(sim.cells) do
				if n >= RAIN_SWEEP_MAX then
					break
				end
				if not island_weather.sheltered(cell) then
					sim:douse(cell.x, cell.y, cell.z)
					n = n + 1
				end
			end
		end
	end
	-- 火星：每過 respark_s 模擬秒，每一堆營火、灶裡的火試一輪
	local round = math.floor(now / CFG.respark_s)
	if round ~= spark_round and island_fire.sparks then
		spark_round = round
		for _, rec in ipairs(island_core.fires.list()) do
			island_fire.spark_from({ x = rec.x, y = rec.y, z = rec.z }, round, now)
		end
	end
	t_save = t_save + dtime
	if t_save >= SAVE_S then
		t_save = 0
		save()
	end
end)

core.register_chatcommand("fire", {
	description = "延燒的狀況（只給觀察者看）；/fire here＝在腳下點火（開發期測試用）",
	privs = { server = true },
	func = function(name, param)
		if param == "here" then
			local player = core.get_player_by_name(name)
			if player then
				island_fire.ignite(player:get_pos())
			end
		end
		local s = island_fire.stats()
		return true, ("正在燒 %d 格、排著 %d 件、等地圖 %d 件、落後 %.0f 模擬秒；累計燒起 %d、燒完 %d、弄熄 %d；"
			.. "單步最久 %.1f ms、最多 %d 件、最多落後 %.0f 模擬秒"):format(s.burning, s.queued, s.waiting, s.lag_s,
			s.ignited, s.burnt, s.doused, s.max_ms, s.max_events, s.max_lag_s)
	end,
})
