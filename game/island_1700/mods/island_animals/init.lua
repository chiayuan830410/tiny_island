-- island_animals：動物屬於自然，用規則模擬，不呼叫模型（SPEC §3.6、附錄 C）。
-- 物種屬性全部用資料定義（SPECIES 表）；行為只有三種介質（地面／空中／水中）的通用迴圈。
-- 先行版範圍：外觀、移動、警戒、活動時段、浮力。吃→生育→餓死的完整循環
-- 接在身體倍速統一後補【假設期】。

island_animals = {}

-- 單位：速度 m/s、警戒距離 m。active：day／night／always。
-- band：出生距島心的半徑範圍（m）；ground：可站立的地表節點。
local SPECIES = {
	deer = { zh = "梅花鹿", medium = "ground", active = "day",
		cbox = { -0.5, 0, -0.5, 0.5, 1.2, 0.5 },
		wander = 1.3, flee_dist = 10, flee_speed = 4.2,
		hp = 5, sprint = 6, -- 衝刺體力（秒）：鹿快但沒耐力，人可以把牠追垮（持續狩獵）
		drops = { ["island_items:venison_raw"] = 4 },
		count = 9, band = { 200, 380 }, ground = { grass = true, grass_dark = true } },
	bird = { zh = "鳥", medium = "air", active = "day",
		cbox = { -0.2, 0, -0.2, 0.2, 0.4, 0.2 },
		wander = 3.0, flee_dist = 6, flee_speed = 5.0,
		count = 12, band = { 120, 420 }, ground = { grass = true, grass_dark = true, sand = true } },
	rat = { zh = "老鼠", medium = "ground", active = "always",
		cbox = { -0.15, 0, -0.15, 0.15, 0.25, 0.15 },
		wander = 1.0, flee_dist = 4, flee_speed = 2.4,
		count = 8, band = { 150, 430 }, ground = { grass = true, grass_dark = true, sand = true } },
	lizard = { zh = "蜥蜴", medium = "ground", active = "day",
		cbox = { -0.12, 0, -0.12, 0.12, 0.15, 0.12 },
		wander = 0.8, flee_dist = 3, flee_speed = 2.0,
		count = 8, band = { 140, 420 }, ground = { grass = true, grass_dark = true, gravel = true } },
	snake = { zh = "蛇", medium = "ground", active = "day",
		cbox = { -0.15, 0, -0.15, 0.15, 0.15, 0.15 },
		wander = 0.5, flee_dist = 0, flee_speed = 0, -- 青竹絲不逃，人自己要閃
		count = 4, band = { 180, 350 }, ground = { grass_dark = true } },
	crab = { zh = "椰子蟹", medium = "ground", active = "night",
		cbox = { -0.3, 0, -0.3, 0.3, 0.3, 0.3 },
		wander = 0.7, flee_dist = 2, flee_speed = 1.2,
		count = 6, band = { 430, 470 }, ground = { sand = true, gravel = true } },
	-- 魚以「群」為單位（SPEC §3.6：小動物以群為單位）：一個實體＝一群，帶著現存量（公斤）。
	-- school.k_kg：這群的環境容量；r_year：族群內稟成長率（logistic）；
	-- q：每小時能撈走現存量的比例（網／魚叉／徒手）。出處與【假設】見 SPEC 附錄 C。
	fish = { zh = "溪魚", unit = "群", medium = "water", active = "always",
		cbox = { -0.12, 0, -0.12, 0.12, 0.25, 0.12 },
		wander = 1.2, flee_dist = 2, flee_speed = 2.2,
		count = 8, diag = true, -- 出生在對角線溪流的水裡
		school = { k_kg = 5, r_year = 0.2, q = { net = 0.5, spear = 0.15, hand = 0.03 } } },
	seafish = { zh = "魚", unit = "群", medium = "water", active = "always",
		mesh = "fish", size = 1.6,
		cbox = { -0.2, 0, -0.2, 0.2, 0.4, 0.2 },
		wander = 1.2, flee_dist = 2, flee_speed = 2.2,
		count = 24, band = { 508, 525 }, water = "island_nodes:sea_water_source", -- 近岸淺水一圈
		-- 全島近岸約 32 公噸（未開發礁區約 1,000 kg/公頃 × 約 32 公頃）÷ 24 群
		school = { k_kg = 1333, r_year = 0.2, q = { net = 0.0009, spear = 0.0003, hand = 0.00003 } } },
	bat = { zh = "狐蝠", medium = "air", active = "night",
		cbox = { -0.2, 0, -0.2, 0.2, 0.4, 0.2 },
		wander = 3.5, flee_dist = 0, flee_speed = 0,
		count = 6, band = { 150, 350 }, ground = { grass_dark = true, grass = true } },
}

function island_animals.zh_of(entname)
	local sp = SPECIES[entname:match("^island_animals:(%w+)$") or ""]
	return sp and sp.zh
end

-- 魚群現在有多少（公斤）：照 logistic 把上次到現在這段時間補算
local function school_kg(le)
	local sc = SPECIES[le._sp].school
	local now = island_clock.now() / 86400
	local dt = now - (le._kg_day or now)
	if dt > 0 and le._kg > 0 then
		local k = sc.k_kg
		le._kg = k / (1 + (k / le._kg - 1) * math.exp(-sc.r_year / 365 * dt))
	end
	le._kg_day = now
	return le._kg
end

-- 外觀描述（感知快照用）：「一隻梅花鹿」「一群魚，密密麻麻」
function island_animals.describe(le)
	local sp = SPECIES[le._sp or ""]
	if not sp then
		return nil
	end
	local text = "一" .. (sp.unit or "隻") .. sp.zh
	if sp.school then
		local frac = school_kg(le) / sp.school.k_kg
		text = text .. (frac > 0.6 and "，密密麻麻" or frac < 0.25 and "，稀稀落落" or "")
	end
	return text
end

-- 離 pos 最近、還有魚的魚群（r 公尺內）
function island_animals.school_near(pos, r)
	local best, bd
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		local sp = le and SPECIES[le._sp or ""]
		if sp and sp.school and school_kg(le) > 0.01 then
			local d = vector.distance(pos, o:get_pos())
			if not bd or d < bd then
				best, bd = le, d
			end
		end
	end
	return best
end

-- 捕魚的世界端：用某種方法撈 hours 小時，回傳撈到幾公斤（從這群扣掉）
function island_animals.fish(le, method, hours, skill)
	local sc = SPECIES[le._sp].school
	local kg = math.min(school_kg(le), le._kg * (sc.q[method] or sc.q.hand) * hours * (skill or 1))
	le._kg = le._kg - kg
	return kg
end

-- 受擊（狩獵／攻擊的世界端）：扣血、必逃；倒下＝屍體化為肉等掉落物
function island_animals.hurt(objref, dmg)
	local le = objref and objref:get_luaentity()
	local def = le and SPECIES[le._sp or ""]
	if not def then
		return false
	end
	le._hp = (le._hp or def.hp or 1.5) - dmg
	le._flee = 3.0
	if le._hp <= 0 then
		local p = objref:get_pos()
		for iname, cnt in pairs(def.drops or {}) do
			core.add_item(p, iname .. " " .. cnt)
		end
		if le._blk then
			core.forceload_free_block(vector.multiply(le._blk, 16), true)
		end
		objref:remove()
		return true, def.zh
	end
	return false, def.zh
end

local function is_liquid_at(p)
	local def = core.registered_nodes[core.get_node(p).name]
	return def and def.liquidtype and def.liquidtype ~= "none"
end

local function is_day()
	local tod = core.get_timeofday()
	return tod > 0.23 and tod < 0.77
end

-- 介質通用行為
local function animal_step(self, dtime)
	local def = SPECIES[self._sp]
	local obj = self.object
	local pos = obj:get_pos()
	if not pos then
		return
	end
	-- 跨 mapblock 換 forceload（動物不靠玩家也要活著）
	local blk = vector.apply(vector.divide(pos, 16), math.floor)
	if not vector.equals(blk, self._blk) then
		core.forceload_free_block(vector.multiply(self._blk, 16), true)
		core.forceload_block(pos, true)
		self._blk = blk
	end
	self._timer = (self._timer or 0) - dtime * island_speed.simmult()
	self._flee = math.max(0, (self._flee or 0) - dtime * island_speed.simmult())
	local mv = island_speed.movemult() -- 移動倍率（有上限）
	local v = obj:get_velocity()

	-- 介質物理
	if def.medium == "ground" then
		if is_liquid_at(vector.offset(pos, 0, 0.3, 0)) then
			obj:set_acceleration({ x = 0, y = 3.0, z = 0 }) -- 浮力：會游泳
		else
			obj:set_acceleration({ x = 0, y = -9.8, z = 0 })
		end
	elseif def.medium == "water" then
		obj:set_acceleration({ x = 0, y = 0, z = 0 })
		if not is_liquid_at(pos) then -- 離水：掉回去
			obj:set_acceleration({ x = 0, y = -9.8, z = 0 })
		end
	end

	-- 非活動時段：歸於靜止（空中的回到棲點附近才停）
	local active = def.active == "always"
		or (def.active == "day" and is_day()) or (def.active == "night" and not is_day())
	if not active then
		if def.medium == "air" then
			local home = self._home
			if vector.distance(pos, home) > 2 then
				local dir = vector.direction(pos, home)
				obj:set_yaw(core.dir_to_yaw(dir))
				obj:set_velocity(vector.multiply(dir, def.wander))
			else
				obj:set_velocity({ x = 0, y = 0, z = 0 })
			end
		else
			obj:set_velocity({ x = 0, y = v.y, z = 0 })
		end
		return
	end

	-- 警戒：人與玩家都算（動物分不出誰是誰）
	if def.flee_dist > 0 then
		local threat
		for _, o in ipairs(core.get_objects_inside_radius(pos, def.flee_dist)) do
			local le = o:get_luaentity()
			if o:is_player() or (le and le.name == "island_actors:person") then
				threat = o:get_pos()
				break
			end
		end
		if threat then
			local away = vector.direction(threat, pos)
			away.y = (def.medium == "air") and 0.5 or 0
			obj:set_yaw(core.dir_to_yaw(away))
			-- 衝刺體力：用完只能小跑（被追垮的那一刻）
			self._wind = math.max(0, (self._wind or def.sprint or 6)
				- dtime * island_speed.simmult())
			local spd = (self._wind > 0 and def.flee_speed or def.flee_speed * 0.4) * mv
			local vel = vector.multiply(vector.normalize(away), spd)
			if def.medium == "ground" then
				vel.y = v.y
			end
			obj:set_velocity(vel)
			self._flee = 2.5
			return
		end
	end
	-- 沒在逃就回氣
	self._wind = math.min(def.sprint or 6,
		(self._wind or def.sprint or 6) + 0.3 * dtime * island_speed.simmult())
	if self._flee > 0 then
		return
	end

	-- 遊蕩（依介質）
	if self._timer <= 0 then
		self._timer = 5 + math.random() * 9
		if math.random() < 0.55 then
			local ang = math.random() * 2 * math.pi
			self._dir = { x = math.cos(ang), y = 0, z = math.sin(ang) }
			if def.medium == "air" then
				self._dir.y = (math.random() - 0.45) * 0.5
			end
			-- 離家太遠就往回（魚困在自己那段溪、其他動物有活動圈）
			local leash = def.medium == "water" and 8 or 40
			if vector.distance(pos, self._home) > leash then
				self._dir = vector.direction(pos, self._home)
			end
		else
			self._dir = nil
		end
	end
	if self._dir then
		if def.medium == "water"
			and not is_liquid_at(vector.add(pos, vector.multiply(self._dir, 0.7))) then
			self._dir = vector.multiply(self._dir, -1) -- 碰到岸就折返
		end
		obj:set_yaw(core.dir_to_yaw(self._dir))
		local vel = vector.multiply(self._dir, def.wander * mv)
		if def.medium == "ground" then
			vel.y = v.y
			-- 卡住就小跳
			if vector.length({ x = v.x, y = 0, z = v.z }) < 0.1 then
				vel.y = 4.5
			end
		end
		obj:set_velocity(vel)
	else
		if def.medium == "ground" then
			obj:set_velocity({ x = 0, y = v.y, z = 0 })
		else
			obj:set_velocity({ x = 0, y = 0, z = 0 })
		end
	end
end

for name, def in pairs(SPECIES) do
	core.register_entity("island_animals:" .. name, {
		initial_properties = {
			visual = "mesh",
			mesh = "island_" .. (def.mesh or name) .. ".obj",
			visual_size = { x = def.size or 1, y = def.size or 1, z = def.size or 1 },
			textures = { "island_" .. (def.mesh or name) .. ".png" },
			physical = true,
			collisionbox = def.cbox,
			stepheight = def.medium == "ground" and 2.3 or 0,
			static_save = false,
			nametag = "",
		},
		on_activate = function(self)
			self._sp = name
			self._kg = def.school and def.school.k_kg or nil -- 沒人捕過的水域：滿載
			self._timer = 0
			self._flee = 0
			local p = self.object:get_pos()
			self._home = p
			self._blk = vector.apply(vector.divide(p, 16), math.floor)
			if def.medium == "ground" then
				self.object:set_acceleration({ x = 0, y = -9.8, z = 0 })
			end
		end,
		on_step = animal_step,
	})
end

-- ------------------------------------------------------------------
-- 出生：固定亂數點位（黃金角散佈，與地圖種子無關但每次開機相同），
-- 逐點 emerge 後找合適的落點。
-- ------------------------------------------------------------------
local placed = {}

-- 植被層：往下找地面時穿過去，不算地表
local CANOPY = {
	["island_nodes:leaves"] = true, ["island_nodes:leaves_fruit"] = true,
	["island_nodes:tree"] = true, ["island_nodes:bamboo"] = true,
	["island_nodes:bush"] = true,
}

local function try_column(name, def, cx, cz, relaxed)
	for y = 120, -2, -1 do -- 海面在 y=0，要掃到海平面以下
		local n = core.get_node({ x = cx, y = y, z = cz }).name
		if def.medium == "water" then
			if n == (def.water or "island_nodes:water_source") then
				local p = { x = cx, y = y, z = cz }
				core.forceload_block(p, true)
				if core.add_entity(p, "island_animals:" .. name) then
					placed[name] = (placed[name] or 0) + 1
				end
				return true
			elseif n ~= "air" and n ~= "ignore" and not CANOPY[n] then
				return false -- 這柱沒水
			end
		elseif n ~= "air" and n ~= "ignore" and not CANOPY[n] then
			local suffix = n:match("^island_nodes:(%w+)$")
			local ok = suffix and def.ground and def.ground[suffix]
			if not ok and relaxed then
				-- 放寬：任何非水地面都行（寧可棲地略失真，不要動物缺席）
				local ndef = core.registered_nodes[n]
				ok = ndef and ndef.walkable and not (ndef.liquidtype and ndef.liquidtype ~= "none")
			end
			if ok then
				local p = { x = cx, y = y + 1 + (def.medium == "air" and 4 or 0), z = cz }
				core.forceload_block(p, true)
				if core.add_entity(p, "island_animals:" .. name) then
					placed[name] = (placed[name] or 0) + 1
				end
				return true
			end
			return false -- 地表不合這物種
		end
	end
	return false
end

local function spawn_one(name, def, x, z)
	local origin = { x = math.floor(x), y = 60, z = math.floor(z) }
	core.emerge_area(vector.offset(origin, -10, -60, -10), vector.offset(origin, 10, 60, 10),
		function(bpos, action, remaining)
			if remaining > 0 then
				return
			end
			-- 原點不合就在附近多試幾柱；全不合再放寬棲地重試一輪
			local offs = { { 0, 0 }, { 4, 0 }, { -4, 0 }, { 0, 4 }, { 0, -4 },
				{ 6, 6 }, { -6, 6 }, { 6, -6 }, { -6, -6 } }
			for _, off in ipairs(offs) do
				if try_column(name, def, origin.x + off[1], origin.z + off[2]) then
					return
				end
			end
			for _, off in ipairs(offs) do
				if try_column(name, def, origin.x + off[1], origin.z + off[2], true) then
					return
				end
			end
		end)
end

core.after(15, function()
	for name, def in pairs(SPECIES) do
		for k = 1, def.count do
			if def.diag then
				-- 對角線溪流上的點：四條溪輪流、距離交錯
				local d = 110 + (k * 37) % 120
				local sx = (k % 4 < 2) and 1 or -1
				local sz = (k % 2 == 0) and 1 or -1
				spawn_one(name, def, sx * d, sz * d)
			else
				local ang = k * 2.399963 + (#name) * 1.7 -- 黃金角＋物種相位
				local r = def.band[1] + (k * 53) % (def.band[2] - def.band[1])
				spawn_one(name, def, math.cos(ang) * r, math.sin(ang) * r)
			end
		end
	end
	core.after(12, function()
		local parts = {}
		for name, def in pairs(SPECIES) do
			parts[#parts + 1] = def.zh .. (placed[name] or 0) .. "/" .. def.count
		end
		core.log("action", "[island_animals] 就位：" .. table.concat(parts, "、"))
	end)
end)
