-- 動物的一生（SPEC §3.6）：找食物 → 吃掉實際存在的草或作物 → 有餘力就長大、生育 →
-- 吃不夠就變瘦 → 撐不住就死。沒有數量上限，沒有暴增／崩潰的判斷。
-- 只有物種表裡帶 life 欄位的動物跑這個循環（梅花鹿、山豬、山羌、黑熊、石虎、穿山甲、野兔與船上帶來的家畜家禽、狗、貓）；其餘是外觀級（SPEC §0.2）。

local LIFE_STEP_H = 1       -- 每幾個模擬小時結算一次
-- 一次最多補算幾步。鹿一直是載入狀態，正常不會落後；落後太多（自動測試把時鐘
-- 一次撥快幾百天）就不補了——補算時鹿不會走動，會站在原地把同一格草吃光餓死，那不是世界的因果
local CATCH_UP_STEPS = 48
local CROP_BITE_KG = 0.3    -- 啃掉一格作物抵多少乾物【假設】

local function weight_of(life, self, now_day)
	-- 初生重直線長到成體重（查表內插跟人的成長共用一份，island_core/repro.lua）
	return island_repro.curve({ { 0, life.fawn_kg }, { life.maturity_days, life.adult_kg[self._sex] } },
		now_day - self._born)
end
island_animals.weight_of = weight_of

local function in_window(doy, w)
	return doy >= w[1] and doy <= w[2]
end

-- 附近有沒有成年的公的
local function male_near(self, life, now_day)
	local pos = self.object:get_pos()
	for _, o in ipairs(core.get_objects_inside_radius(pos, life.mate_range)) do
		local le = o:get_luaentity()
		if le and le ~= self and le._sp == self._sp and le._sex == "m"
			and now_day - le._born >= life.maturity_days then
			return true
		end
	end
	return false
end

-- 結算一步（step_h 小時）。回傳死因或 nil
local function life_step(self, def, hour)
	local life = def.life
	local now_day = hour / 24
	local pos = self.object:get_pos()
	local w = weight_of(life, self, now_day)
	local need = life.intake_frac * w * LIFE_STEP_H / 24

	-- 吃：腳邊有作物先啃作物（比草好吃），不夠的吃腳下那格的草。
	-- feed = "none" 的物種（熊、石虎、穿山甲、狗、貓）：牠真正吃的東西世界裡還沒有，
	-- 不拿草頂替（熊住的近山頂是石坡，沒有草，會一路被「找草」帶下山）——先當作吃得到【假設，SPEC §3.6】
	local grazes = life.feed ~= "none"
	local got = grazes and 0 or need
	local crop = grazes and core.find_node_near(pos, 1, { "group:forage" }, true)
	if crop and self._cond < 1 then
		core.remove_node(crop)
		got = got + CROP_BITE_KG
		island_core.event("crop_eaten", { by = def.zh, x = crop.x, z = crop.z })
	end
	if got < need then
		-- 一小時裡牠走得到身邊這九格（48 公尺見方），挑草最多的那格吃
		local best, bkg, bf = pos, -1, 0
		for dx = -1, 1 do
			for dz = -1, 1 do
				local nx, nz = pos.x + dx * island_grass.CELL, pos.z + dz * island_grass.CELL
				local kg = island_grass.kg(nx, nz, pos.y)
				if kg > bkg then
					best, bkg, bf = { x = nx, y = pos.y, z = nz }, kg, island_grass.frac(nx, nz, pos.y)
				end
			end
		end
		got = got + island_grass.eat(best.x, best.z, pos.y, need - got)
		-- 連最好的那格都快啃光了：活動圈往那邊移，慢慢離開這一帶
		if bf < life.move_below_frac then
			self._home = best
		end
	end

	-- 身體狀況：吃不夠就瘦，吃飽慢慢養回來
	if got < need then
		self._cond = self._cond - (1 - got / need) * LIFE_STEP_H / (life.starve_days * 24)
	else
		self._cond = math.min(1, self._cond + LIFE_STEP_H / (life.recover_days * 24))
	end
	if self._cond <= 0 then
		return "餓死"
	end
	if now_day - self._born > life.max_age_days then
		return "老死"
	end

	-- 下蛋：成年的母雞、身體夠好，蛋掉在腳邊（一年 eggs_per_year 顆，攤到每一步去擲）
	if life.eggs_per_year and self._sex == "f" and now_day - self._born >= life.maturity_days
		and self._cond > life.mate_min_cond
		and island_clock.rand(self._id * 100003 + math.floor(hour), 4713)
			< life.eggs_per_year / 365 / 24 * LIFE_STEP_H then
		core.add_item(pos, "island_items:egg")
	end

	-- 生育：成年的母的、身體夠好、在交配季、附近有成年的公的
	if self._sex == "f" then
		local day = math.floor(now_day)
		if self._due and now_day >= self._due then
			self._due = nil
			self._rest = life.rest_days and now_day + life.rest_days or nil -- 帶幼獸的期間不再懷
			if self._cond > life.birth_min_cond then
				for _ = 1, life.litter or 1 do
					island_animals.birth(self, def)
				end
			end
		elseif not self._due and now_day - self._born >= life.maturity_days
			and now_day >= (self._rest or 0)
			and self._cond > life.mate_min_cond
			and in_window(island_clock.doy_of(day), life.mating_doy)
			and island_repro.chance(self._id, day, 4711, life.conceive_per_day)
			and (hour % 24) < LIFE_STEP_H -- 一天只擲一次
			and male_near(self, life, now_day) then
			self._due = now_day + life.gestation_days
		end
	end
	return nil
end

-- 由 animal_step 每個 tick 呼叫：把生命時鐘補到現在
function island_animals.life_tick(self, def)
	local now_h = island_clock.now() / 3600
	self._life_h = self._life_h or now_h
	local steps = 0
	while self._life_h + LIFE_STEP_H <= now_h and steps < CATCH_UP_STEPS do
		self._life_h = self._life_h + LIFE_STEP_H
		steps = steps + 1
		local cause = life_step(self, def, self._life_h)
		if cause then
			island_animals.die(self, def, cause)
			return false
		end
	end
	if self._life_h + LIFE_STEP_H <= now_h then
		self._life_h = now_h
	end
	if steps > 0 then
		-- 體型跟著體重、長相跟著年紀（小鹿看得出是小鹿；公鹿成年才有角）
		island_animals.apply_look(self, def, now_h / 24)
	end
	return true
end
