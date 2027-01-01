-- 幾種動物特有的行為（SPEC §3.6「會傷人的、跟著人的、會抓別的動物的、蜷起來的、洄游的」）。
-- 每一種行為都由物種資料的一個欄位開關（attack／bond／hunt／curl／season_doy，說明在 species_added.lua），
-- 這裡不寫任何物種的名字。animal_step 每一小步先問這裡；回傳 true＝這一小步已經用掉了。

local SPECIES = island_animals.SPECIES
local move = island_animals.move
local HEARD_MAX = 10 -- 一個人一次最多記幾句聽到的（跟說話同一個上限，island_actors.do_speak）

-- 最近的活人（只算角色；觀察者不算）。want(st)＝要不要算這個人。回傳 角色, 位置, 距離
local function nearest_person(pos, range, want)
	local best, bp, bd
	for _, st in pairs(island_actors and island_actors.all() or {}) do
		local p = island_actors.pos_of(st)
		local d = p and vector.distance(pos, p)
		if d and d <= range and (not bd or d < bd) and (not want or want(st)) then
			best, bp, bd = st, p, d
		end
	end
	return best, bp, bd
end

-- pos 附近 range 公尺內、合乎 want(luaentity, 物種資料) 的最近一隻動物
local function nearest_animal(self, pos, range, want)
	local best, bd
	for _, o in ipairs(core.get_objects_inside_radius(pos, range)) do
		local le = o:get_luaentity()
		local def = le and le ~= self and SPECIES[le._sp or ""]
		if def and want(le, def) then
			local d = vector.distance(pos, o:get_pos())
			if not bd or d < bd then
				best, bd = le, d
			end
		end
	end
	return best, bd
end

local function flat_dir(from, to)
	local d = vector.direction(from, to)
	d.y = 0
	return vector.normalize(d)
end

-- ------------------------------------------------------------------ 洄游：不在季節裡就不在
local function in_season(def)
	local w = def.season_doy
	if not w then
		return true
	end
	local doy = island_clock.doy_of(island_clock.day())
	return doy >= w[1] and doy <= w[2]
end
island_animals.in_season = in_season

local function season_step(self, def)
	local here = in_season(def)
	if here ~= (self._here ~= false) then
		self._here = here
		self.object:set_properties({ is_visible = here })
	end
	return not here
end

-- ------------------------------------------------------------------ 會傷人的（黑熊）
-- 亞洲黑熊平常避開人；傷人多半是近距離突然遭遇、帶著幼熊的母熊、或被打傷（出處見 SPEC 附錄 C）。
-- 打的是一陣：撲上來抓咬幾下就走，不是追到人死為止。
function island_animals.strike_person(self, def, st, first)
	local p = self.object:get_pos()
	island_core.event("animal_attack", { sp = self._sp, who = st.name, id = st.id, x = math.floor(p.x), z = math.floor(p.z) })
	-- 人這一邊（傷口、流血、被打斷手上的事）在 island_actors，跟被人打同一套受傷模型
	if island_actors.struck_by_animal then
		island_actors.struck_by_animal(st, def.zh, def.attack, first)
	end
end

local function has_young_near(self, def)
	local today = island_clock.now() / 86400
	return nearest_animal(self, self.object:get_pos(), def.attack.cub_guard_m * 2, function(le)
		return le._sp == self._sp and le._born and today - le._born < def.attack.cub_days
	end) ~= nil
end

local function attack_step(self, def, pos, dt)
	local at = def.attack
	local now = island_clock.now()
	local fight = self._fight
	if fight then
		local st = island_actors.get(fight.id)
		local tp = st and island_actors.pos_of(st)
		local d = tp and vector.distance(pos, tp)
		if not d or d > at.break_m or now >= fight.until_t then
			self._fight = nil
			self._calm_until = now + at.leave_s
			return false
		end
		fight.cool = fight.cool - dt
		if d <= at.reach_m then
			self.object:set_yaw(core.dir_to_yaw(flat_dir(pos, tp)))
			if fight.cool <= 0 then
				fight.cool = at.every_s
				island_animals.strike_person(self, def, st, not fight.struck)
				fight.struck = true
			end
		else
			move(self, def, pos, flat_dir(pos, tp), math.min(at.speed, (d - at.reach_m * 0.8) / dt), dt)
		end
		return true
	end
	local st
	if self._provoked then
		-- 被打傷：找最近的人還手（分不出是誰打的）
		self._provoked = nil
		st = nearest_person(pos, at.break_m)
	elseif now >= (self._calm_until or 0) then
		local _, _, d
		st, _, d = nearest_person(pos, math.max(at.surprise_m, at.cub_guard_m))
		if st and d > at.surprise_m
			and not (self._sex == "f" and d <= at.cub_guard_m and has_young_near(self, def)) then
			st = nil
		end
	end
	if not st then
		return false
	end
	self._fight = { id = st.id, until_t = now + at.bout_s, cool = 0 }
	return true
end

-- ------------------------------------------------------------------ 受驚就蜷起來（穿山甲）
local function curl_step(self, def, pos)
	local c = def.curl
	local now = island_clock.now()
	if island_animals.threat_near(pos, c.dist_m) then
		self._curl_until = now + c.hold_s
	end
	local curled = now < (self._curl_until or 0)
	if curled ~= (self._curled or false) then
		self._curled = curled or nil
		self._pose = curled and def.look.pose or nil
		island_animals.apply_look(self, def, now / 86400)
	end
	return curled
end

-- ------------------------------------------------------------------ 跟著帶牠來的那一船的人（狗）
local function bond_step(self, def, pos, dt)
	local b = def.bond
	if not self._owner then
		return false
	end
	-- 看守：別船的人、會傷人的野獸走近就吠；剛開始吠的那一刻，附近的人聽得到
	local stranger = nearest_person(pos, b.stranger_m, function(st) return st.ship ~= self._owner end)
		or nearest_animal(self, pos, b.stranger_m, function(_, d) return d.attack ~= nil end)
	if stranger and not self._bark then
		for _, st in pairs(island_actors.all()) do
			local p = island_actors.pos_of(st)
			if p and vector.distance(pos, p) <= b.hear_m then
				st.heard = st.heard or {}
				st.heard[#st.heard + 1] = "附近有" .. def.zh .. "在吠叫"
				if #st.heard > HEARD_MAX then
					table.remove(st.heard, 1)
				end
			end
		end
	end
	self._bark = stranger and true or nil
	-- 跟隨：附近有自家人就以那個人為活動圈的中心；離遠了就靠過去
	local _, tp, d = nearest_person(pos, b.see_m, function(st) return st.ship == self._owner end)
	if not tp then
		return false
	end
	self._home = vector.round(tp)
	if d > b.near_m then
		move(self, def, pos, flat_dir(pos, tp), math.min(b.speed, (d - b.near_m * 0.8) / dt), dt)
		return true
	end
	return false
end

-- ------------------------------------------------------------------ 抓別的動物吃（貓、石虎）
-- 抓到一隻，抵牠幾天的食量（獵物的公斤數 ÷ 自己一天的食量），這幾天不再抓
local function hunt_step(self, def, pos, dt)
	local h = def.hunt
	local today = island_clock.now() / 86400
	if today < (self._full_until or 0) then
		return false
	end
	local prey, d = nearest_animal(self, pos, h.see_m, function(le) return h.prey[le._sp] ~= nil end)
	if not prey then
		return false
	end
	local pp = prey.object:get_pos()
	if d > h.reach_m then
		move(self, def, pos, flat_dir(pos, pp), math.min(h.speed, (d - h.reach_m * 0.8) / dt), dt)
		return true
	end
	local need = def.life.intake_frac * island_animals.weight_of(def.life, self, today)
	self._full_until = today + h.prey[prey._sp] / need
	island_core.event("predation", { by = def.zh, prey = SPECIES[prey._sp].zh, x = math.floor(pp.x), z = math.floor(pp.z) })
	island_animals.taken(prey, "被" .. def.zh .. "吃掉")
	return true
end

-- animal_step 每一小步叫一次。active＝現在是不是牠的活動時段
function island_animals.behave(self, def, pos, dt, active)
	if def.season_doy and season_step(self, def) then
		return true
	end
	-- 會傷人的：睡著的時候被人走到身邊也會驚醒撲上來，所以不看活動時段
	if def.attack and attack_step(self, def, pos, dt) then
		return true
	end
	if def.curl and curl_step(self, def, pos) then
		return true
	end
	if def.bond and bond_step(self, def, pos, dt) then
		return true
	end
	if def.hunt and active and hunt_step(self, def, pos, dt) then
		return true
	end
	return false
end

-- 快照裡「一隻某某」後面接的狀態（只述事實；字在物種資料的 state_zh）
function island_animals.state_text(le, def)
	local words = def.state_zh
	if not words then
		return ""
	end
	return (le._fight and words.fight or "") .. (le._curled and words.curled or "") .. (le._bark and words.bark or "")
end
