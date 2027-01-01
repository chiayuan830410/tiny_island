-- 角色的身體（實體）被引擎收走時，世界怎麼接回去（SPEC §7「沒有觀眾，世界照走」）
local T = island_selftest.T
local case = island_selftest.case

local function txt(list)
	return table.concat(list or {}, "｜")
end

local function idle(st)
	return function()
		return st.dead or st.act.kind == "idle"
	end
end

case("身體被收走：當場接回去，走到一半的路、後面排的事、睡姿都照舊", function()
	local g = T.flat(330, -120, 30)
	local st = T.actor(vector.offset(g, -20, 0, 0))
	T.sleep(1)
	local lost0 = island_actors.lost
	local goal = vector.offset(g, 20, 0, 0)
	-- 要趁走到一半把身體拿掉：用最慢的檔（預設的 5 倍檔一步就走完四十公尺，SPEC §5）
	T.speed("1/20")
	island_actors.walk_to(st, goal, { kind = "busy", left = 0.5, done_wake = "排的事做完了" })
	T.wait(function() return st.obj:get_pos().x > g.x - 10 end, 30, "走了一段")
	-- 從遊戲這邊看，自己把實體拿掉跟引擎收走是同一回事：手上的 ObjectRef 失效
	st.obj:remove()
	T.check(not st.obj:get_pos(), "實體不在了")
	coroutine.yield() -- 下一步：世界清點
	T.eq(island_actors.lost, lost0 + 1, "接回過一次")
	T.check(st.obj:get_pos(), "身體回來了")
	T.eq(st.act.kind, "walk", "還在走原來的路")
	T.wait(idle(st), 30, "走完、排的事做完")
	T.eq(st.wake, "排的事做完了", "後面排的事照做")
	T.check(vector.distance(st.obj:get_pos(), goal) < 1.5, "走到原來要去的地方")
	T.speed()

	-- 睡著的人接回來還是躺著
	-- 要真的睏：不睏的人身體下一次結算就醒了（5 倍檔時伺服器每一步都結算一次，SPEC §5）
	st.body.fatigue = 1
	st.act = { kind = "sleep" }
	island_actors.pose(st, true)
	coroutine.yield()
	st.obj:remove()
	coroutine.yield()
	T.check(st.obj:get_pos(), "睡著的人也接回來了")
	T.eq(st.act.kind, "sleep", "還在睡")
	T.check(st.lying and math.abs(st.obj:get_rotation().x + math.pi / 2) < 0.01, "還是躺著")
	T.remove(st)
end)

case("身體不在的那一刻：組快照、意圖落地、別人看他都照常，不會出錯", function()
	core.set_timeofday(0.5)
	local g = T.flat(330, -200, 30)
	local a = T.actor(vector.offset(g, -5, 0, 0), {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, 5, 0, 0), {}, { name = "乙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	T.sleep(1)
	-- 乙的實體剛被收走、世界還沒清點到：甲看他還是在原地
	b.obj:remove()
	local snap = island_actors.snapshot(a)
	T.check(txt(snap["看到"]):find("乙某（東", 1, true), "乙還是看得到：" .. txt(snap["看到"]))
	-- 甲自己的實體剛被收走：組快照之前先接回來
	a.obj:remove()
	snap = island_actors.snapshot(a)
	T.check(snap and snap["看到"], "快照照常組出來")
	T.check(a.obj:get_pos(), "組快照時身體已經接回")
	-- 意圖落地也一樣
	a.obj:remove()
	local wake = T.intent(a, { action = "observe" }, 30)
	T.check(wake, "觀察有結果：" .. tostring(wake))
	T.remove(a)
	T.remove(b)
end)

case("身體放不回去：快照回報暫時不在、意圖作廢、等動作的測試講明是身體不在；之後放得回去就照常", function()
	local g = T.flat(330, -280)
	local st = T.actor(g)
	T.sleep(0.5)
	st.wake = "原本的剛剛"
	-- 讓引擎不給放人（其他實體照常）
	local add = core.add_entity
	core.add_entity = function(pos, name, ...)
		if name == "island_actors:person" then
			return nil
		end
		return add(pos, name, ...)
	end
	st.obj:remove()
	local snap, why = island_actors.snapshot(st)
	local ok_apply = pcall(island_actors.apply_intent, st, { action = "observe" })
	local wake_after = st.wake
	local ok_wait, err_wait = pcall(T.intent, st, { action = "observe" }, 5)
	coroutine.yield() -- 每一步的清點也放不回去，不能出錯
	core.add_entity = add
	T.check(snap == nil and why == "身體暫時不在", "快照回報暫時不在：" .. tostring(why))
	T.check(ok_apply, "意圖落地不出錯")
	T.eq(wake_after, "原本的剛剛", "意圖作廢，「剛剛」沒被動到")
	T.check(not ok_wait and tostring(err_wait):find("身體不在世界裡", 1, true), "測試講明是身體不在：" .. tostring(err_wait))
	coroutine.yield()
	T.check(st.obj:get_pos(), "引擎肯放之後，下一步就接回來了")
	T.check(T.intent(st, { action = "observe" }, 30), "之後照常")
	T.remove(st)
end)

-- ------------------------------------------------------------------
-- 重現根因：區塊已經鎖了、還沒被引擎排進「啟用中」的那段空窗，剛好閒置期滿被卸掉。
-- 引擎的兩個節拍都是固定週期，先各量到一次，就能算出之後每一次發生在哪一步。
-- ------------------------------------------------------------------
-- 引擎的節拍（秒），對照 Luanti 5.18.1 原始碼
local UNLOAD_TICK = 2.95 -- 多久檢查一次哪些區塊閒置太久（server.cpp map_timer_and_unload_dtime）
local MGMT_TICK = tonumber(core.settings:get("active_block_mgmt_interval")) or 2 -- 多久整理一次啟用中的區塊
local CHUNK_M = 80       -- 地形一次生成 5×5×5 個區塊
local SKY_CHUNK_Y = 5    -- 在天上做（y=400 上下）：地面的動物鎖不到這裡，區塊閒不閒置不受牠們影響
local BATCHES = 3        -- 備幾塊地等著被卸（相鄰兩次檢查至少有一次避得開整理的節拍，多備一塊）
local BATCH_GAP = UNLOAD_TICK + 0.6 -- 各塊地隔多久生成（秒）：錯開到不同次的卸載檢查
local TRY_TICKS = 8      -- 量到節拍之後最多等幾次卸載檢查
local LEAD_STEPS = 2.5   -- 卸載檢查之前幾步把人放上去

-- 自己的時鐘：把每一步的 dtime 加起來（引擎的節拍是用同一串 dtime 算的）
local clock, prev_clock, last_dt = 0, 0, 0.1
core.register_globalstep(function(dtime)
	prev_clock, clock, last_dt = clock, clock + dtime, dtime
end)

-- 第 k 個生成單位正中央那個區塊的中心點（正中央：它和它周圍一圈都是同一次生成的）
local function sky_spot(k)
	return { x = CHUNK_M * k + 8, y = CHUNK_M * SKY_CHUNK_Y + 8, z = 8 }
end

local function emerge(p)
	local done = false
	core.emerge_area(p, p, function(_, _, remaining)
		if remaining == 0 then
			done = true
		end
	end)
	T.wait(function() return done end, 120, "天上的區塊生成")
end

local function in_memory(p)
	return core.compare_block_status(p, "loaded")
end

case("重現根因：人站的區塊在鎖定生效前被引擎卸掉，他手上的事不會斷；不交給引擎存的實體只在腳下區塊卸載時被刪", function()
	-- 量「卸載檢查」的節拍：一塊沒人鎖的地，放一個不交給引擎存的實體當探針
	local s0 = sky_spot(20)
	emerge(s0)
	local probe = core.add_entity(s0, "island_actors:held_item")
	T.check(probe, "放探針")
	-- 量「整理啟用中區塊」的節拍：鎖一塊地，看它哪一步變成啟用中（整理排在每一步的最前面）
	local m = sky_spot(22)
	emerge(m)
	core.forceload_block(m, true)
	T.wait(function() return core.compare_block_status(m, "active") end, 30, "鎖定生效")
	local mgmt_ref = clock
	core.forceload_free_block(m, true)
	-- 備幾塊地，錯開生成：之後會在不同次的卸載檢查被卸掉
	local spots = {}
	for i = 1, BATCHES do
		T.sleep(BATCH_GAP)
		local p = sky_spot(22 + 2 * i)
		emerge(p)
		for dx = -3, 6 do
			for dz = -2, 2 do
				core.set_node(vector.offset(p, dx, -4, dz), { name = "island_nodes:dirt" })
			end
		end
		spots[i] = p
	end
	-- 探針那塊地閒置期滿被卸掉的那一步＝卸載檢查的節拍（卸載排在每一步的最後面，下一步才看得到）
	local probe_alive
	T.wait(function()
		if in_memory(s0) then
			probe_alive = probe:get_pos() ~= nil
			return false
		end
		return true
	end, 90, "沒人鎖的區塊閒置期滿被卸掉")
	local unload_ref = prev_clock
	T.check(probe_alive, "區塊還在記憶體時，探針一直都在")
	-- 引擎下一次整理就把探針刪了
	local gone_by = clock + MGMT_TICK + 1
	T.wait(function() return not probe:get_pos() or clock > gone_by end, 30, "等引擎整理")
	T.check(not probe:get_pos(), "腳下區塊被卸掉之後，不交給引擎存的實體被引擎刪掉")

	-- 之後每一次卸載檢查之前，在還沒被卸的每塊地上各放一個人、讓他開始做事；
	-- 這次沒卸到他腳下就馬上收掉（趕在下一次整理之前，鎖定不會生效，那塊地的閒置時間照算）
	local hit, hit_spot
	for n = 1, TRY_TICKS do
		local tick = unload_ref + n * UNLOAD_TICK
		-- 節拍算得準到前後一步；提早 LEAD_STEPS 步放人
		local step = math.max(0.1, last_dt)
		local lead = LEAD_STEPS * step
		-- 從放人到卸載檢查這段時間裡不能有整理的節拍（有的話鎖定就生效了，那塊地不會被卸）
		local k = math.ceil((tick - lead - step - mgmt_ref) / MGMT_TICK)
		local clear = mgmt_ref + k * MGMT_TICK > tick + step
		if clear then
			T.wait(function() return clock >= tick - lead end, 30, "等到卸載檢查之前")
			local placed = {}
			for _, p in ipairs(spots) do
				if in_memory(p) then
					local st = T.actor(vector.offset(p, 0, -3, 0))
					-- 走三公尺，接著做一件 4 秒（真實時間）的事：跨過卸載和下一次整理
					island_actors.walk_to(st, vector.offset(p, 3, -3, 0),
						{ kind = "busy", left = 4 * island_speed.simmult(), done_wake = "排的事做完了" })
					placed[#placed + 1] = { st = st, p = p }
				end
			end
			if #placed == 0 then
				break -- 備的地都已經被卸掉了
			end
			T.wait(function()
				for _, e in ipairs(placed) do
					if not in_memory(e.p) then
						hit, hit_spot = hit or e.st, hit_spot or e.p
					end
				end
				return hit or clock >= tick + 2 * step
			end, 30, "等卸載檢查")
			for _, e in ipairs(placed) do
				if e.st ~= hit then
					T.remove(e.st)
				end
			end
			if hit then
				break
			end
		end
	end
	if not hit then
		-- 節拍被拖慢的步打亂時會排不到；這不是世界規則錯了，記一行就好
		core.log("action", "[selftest] 　這次沒排到「鎖定生效前被卸掉」的空窗，沒有重現到根因")
		return
	end

	-- 排到了：這一步他腳下的區塊不在記憶體。接下來每一步他的身體都要在，事情照做完
	local lost0 = island_actors.lost
	T.check(not in_memory(hit_spot), "人腳下的區塊在鎖定生效前被卸掉了")
	local until_clock = clock + MGMT_TICK + 1
	T.wait(function()
		T.check(hit.obj:get_pos(), "區塊被卸掉之後，人的身體還在")
		return clock > until_clock
	end, 30, "跨過引擎的下一次整理")
	T.check(in_memory(hit_spot), "腳下的區塊讀回來了")
	T.wait(idle(hit), 30, "事情做完")
	T.eq(hit.wake, "排的事做完了", "手上的事沒有斷")
	core.log("action", ("[selftest] 　重現到根因：人腳下的區塊在鎖定生效前被卸掉；%s")
		:format(island_actors.lost > lost0 and "實體被收走後當場接回" or "區塊當場讀回，實體沒被收走"))
	T.remove(hit)
end)

-- 勞動強度（SPEC §4.1「勞動強度」表）：2027-01-01 實局，歇著、張望的動作狀態是 busy，
-- 身體結算把 busy 一律當勞動算——歇了一會反而更累、更餓
case("歇一會：疲勞下降、燒的熱量照坐著算，不是勞動；張望照站著算", function()
	core.set_timeofday(0.5)
	island_weather.force = { rate = 0, temp = 27, wind = 0 } -- 不冷：不讓發抖混進熱量
	local g = T.flat(330, -360, 20)
	local st = T.actor(g)
	local b = st.body
	local E = island_body.EFFORT
	local bmr_h = island_body.CFG.bmr_kcal_per_kg * b.weight / 24
	-- 做了一陣活：疲勞 0.6，其中睡眠壓力 0.3
	b.fatigue, b.sleep_pressure = 0.6, 0.3
	local f0, r0, t0 = b.fatigue, b.reserve, island_clock.now()
	T.eq(T.intent(st, { action = "rest" }, 120), "歇了一會", "歇完了")
	local hours = (island_clock.now() - t0) / 3600
	local kcal_h = (r0 - b.reserve) / hours
	core.log("action", ("[selftest] 　歇了 %.2f 小時：疲勞 %.3f → %.3f，每小時燒 %.0f kcal")
		:format(hours, f0, b.fatigue, kcal_h))
	T.check(hours > 0.5, "歇了一段時間（" .. hours .. " 小時）")
	T.check(b.fatigue < f0, "歇完比歇之前不累（" .. f0 .. " → " .. b.fatigue .. "）")
	T.check(kcal_h < bmr_h * (E.rest.par + E.still.par) / 2 + 1,
		"燒的熱量照坐著歇算（每小時 " .. kcal_h .. "，勞動是 " .. bmr_h * E.moderate.par .. "）")
	-- 張望：站著，疲勞只漲睡眠壓力那一點
	b.fatigue, b.sleep_pressure = 0.6, 0.3
	f0, r0, t0 = b.fatigue, b.reserve, island_clock.now()
	T.intent(st, { action = "observe" }, 30)
	hours = (island_clock.now() - t0) / 3600
	T.check(b.fatigue - f0 <= E.still.fatigue_h * hours + 1e-6, "張望不比站著累（" .. f0 .. " → " .. b.fatigue .. "）")
	island_weather.force = nil
	T.remove(st)
end)
