-- 動物的一生（SPEC §3.6）：找食物 → 吃掉實際存在的草或作物 → 有餘力就長大、生育 →
-- 吃不夠就變瘦 → 撐不住就死。沒有數量上限，沒有暴增／崩潰的判斷。
-- 只有物種表裡帶 life 欄位的動物跑這個循環（梅花鹿、山豬、山羌、黑熊、石虎、穿山甲、野兔與船上帶來的家畜家禽、狗、貓）；其餘是外觀級（SPEC §0.2）。

local LIFE_STEP_H = 1       -- 每幾個模擬小時結算一次
-- 一次最多補算幾步。鹿一直是載入狀態，正常不會落後；落後太多（自動測試把時鐘
-- 一次撥快幾百天）就不補了——補算時鹿不會走動，會站在原地把同一格草吃光餓死，那不是世界的因果
local CATCH_UP_STEPS = 48
local CROP_BITE_KG = 0.3    -- 啃掉一格作物抵多少乾物【假設】
local FEED_REACH_M = 2      -- 放在地上的草料、糧，離牠這麼近牠才吃得到（公尺）【假設】
local FED_MAX_DAYS = 1      -- 肚子裡最多存幾天份：一次吃不下更多，多的留在地上【假設】

-- 餵牲口（SPEC §3.6「餵」）：放在地上、牠吃得下的東西。一個單位抵多少公斤乾物＝單位重 × 乾物率。
-- kind：哪一類（物種表的 life.fodder 寫牠吃哪幾類）。乾物率出處：Feedipedia（SPEC 附錄 C「草料」）。
-- 物品由 island_items 註冊；這裡只認名字對得上的掉落物，那樣物品不存在就永遠用不到
local JIN_KG, BUNDLE_KG = 0.6, 3
island_animals.FODDER = {
	-- 茅草一捆＝割的時候從草地扣掉的 3 公斤乾物（同一份草，不重算乾物率）
	["island_items:thatch"] = { kind = "roughage", dm_kg = BUNDLE_KG },
	["island_items:rice_straw"] = { kind = "roughage", dm_kg = BUNDLE_KG * 0.93 },   -- 稻草 92.8%
	["island_items:cane_top"] = { kind = "roughage", dm_kg = BUNDLE_KG * 0.27 },     -- 鮮蔗梢 26.8%
	["island_items:sweet_potato"] = { kind = "tuber", dm_kg = JIN_KG * 0.30 },       -- 鮮甘藷塊根 30.0%
	["island_items:taro"] = { kind = "tuber", dm_kg = JIN_KG * 0.30 },               -- 查無，比照甘藷【假設】
	["island_items:paddy"] = { kind = "grain", dm_kg = JIN_KG * 0.88 },              -- 穀粒約 88%【假設：未逐項查】
	["island_items:rice"] = { kind = "grain", dm_kg = JIN_KG * 0.88 },
	["island_items:wheat"] = { kind = "grain", dm_kg = JIN_KG * 0.88 },
	["island_items:peanut"] = { kind = "grain", dm_kg = JIN_KG * 0.88 },
}

-- 吃身邊地上的草料：吃到肚子裡存著（self._fed，公斤乾物），之後每一步從這裡扣。
-- 一個單位一個單位吃；肚子裡存滿了就不再吃，剩下的留在地上
local function eat_fodder(self, life, pos, per_day)
	local room = per_day * FED_MAX_DAYS - (self._fed or 0)
	if room <= 0 or not life.fodder then
		return
	end
	for _, o in ipairs(core.get_objects_inside_radius(pos, FEED_REACH_M)) do
		local ent = o:get_luaentity()
		if ent and ent.name == "__builtin:item" and ent.itemstring ~= "" then
			local stack = ItemStack(ent.itemstring)
			local f = island_animals.FODDER[stack:get_name()]
			if f and life.fodder[f.kind] then
				local n = math.min(stack:get_count(), math.ceil(room / f.dm_kg))
				self._fed = (self._fed or 0) + n * f.dm_kg
				room = room - n * f.dm_kg
				island_core.event("fodder_eaten", { by = self._sp, item = stack:get_name(), n = n })
				if n >= stack:get_count() then
					o:remove()
				else
					stack:take_item(n)
					ent:set_item(stack:to_string())
				end
				if room <= 0 then
					return
				end
			end
		end
	end
end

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

	-- 吃：人放在身邊的草料先吃（吃進肚子存著），再來腳邊的作物（比草好吃），不夠的吃草。
	-- feed = "none" 的物種（熊、石虎、穿山甲、狗、貓）：牠真正吃的東西世界裡還沒有，
	-- 不拿草頂替（熊住的近山頂是石坡，沒有草，會一路被「找草」帶下山）——先當作吃得到【假設，SPEC §3.6】
	local grazes = life.feed ~= "none"
	eat_fodder(self, life, pos, life.intake_frac * w)
	local got = grazes and math.min(need, self._fed or 0) or need
	self._fed = math.max(0, (self._fed or 0) - got)
	local crop = grazes and got < need and core.find_node_near(pos, 1, { "group:forage" }, true)
	if crop and self._cond < 1 then
		core.remove_node(crop)
		got = got + CROP_BITE_KG
		island_core.event("crop_eaten", { by = def.zh, x = crop.x, z = crop.z })
	end
	if got < need then
		-- 一小時裡牠走得到身邊這九格（48 公尺見方），挑草最多的那格吃；
		-- 拴著、被牽著的走不開，只吃得到腳下那一格
		local reach = (self._tether or self._led_by) and 0 or 1
		local best, bkg, bf = pos, -1, 0
		for dx = -reach, reach do
			for dz = -reach, reach do
				local nx, nz = pos.x + dx * island_grass.CELL, pos.z + dz * island_grass.CELL
				local kg = island_grass.kg(nx, nz, pos.y)
				if kg > bkg then
					best, bkg, bf = { x = nx, y = pos.y, z = nz }, kg, island_grass.frac(nx, nz, pos.y)
				end
			end
		end
		got = got + island_grass.eat(best.x, best.z, pos.y, need - got)
		-- 連最好的那格都快啃光了：活動圈往那邊移，慢慢離開這一帶
		if bf < life.move_below_frac and reach > 0 then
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

	-- 下蛋：成年的母雞、身體夠好，蛋掉在腳邊（一年 eggs_per_year 顆，攤到每一步去擲）。
	-- 抱窩孵蛋的那段日子（self._due）不下蛋：就巢的母雞停止產蛋（SPEC 附錄 C）
	if life.eggs_per_year and self._sex == "f" and not self._due and now_day - self._born >= life.maturity_days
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
