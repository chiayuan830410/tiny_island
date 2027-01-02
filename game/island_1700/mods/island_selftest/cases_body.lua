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
	T.emerge(p, p)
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

-- ------------------------------------------------------------------
-- emerge 回報「全部完成」不等於那塊地讀得到（SPEC §7「等地形生成完再讀」）
-- ------------------------------------------------------------------
-- 2027-01-01 整合時「找不到地面 380,40」偶發的根因：要地面的那一柱早就在記憶體裡，
-- emerge 先回報它「已在記憶體」（不會重新起算閒置時間），其餘區塊還沒回報完它就閒置期滿被卸掉。
-- 這裡把它排成必然（引擎設定不動）：那一柱先放到快要閒置期滿，再排在一大片要現場生成的海的前面。
local SEA_X, SEA_Z = 3208, 8  -- 遠離島的海上（沒有動物會鎖到）、生成單位的正中央（隔壁生成時不會順手把這一柱讀回來）
local SEA_STEP = 4000         -- 每試一次換一片沒生成過的海（公尺）
local SEA_FLOOR_Y = 100       -- 海上沒有地面：自己放一塊石頭當地面
local SEA_AGE_S = 24          -- 那一柱先閒置多久（秒，從要它的那一刻算）：期限 29 秒、每 2.95 秒檢查一次，再過一到兩次檢查就被卸
-- 那一大片海只要比那一柱剩下的壽命（約 5～8 秒）生成得久就夠，但不能久過等地形的期限（T.emerge 的 120 秒）。
-- 要多久跟機器多忙成正比（實測邊長 960：機器平常 19 秒、限 0.3 顆 CPU 79 秒、限 0.2 顆 CPU 超過 120 秒逾時；2027-01-02 同時跑三四組完整測試時也是這樣逾時），
-- 所以邊長不寫死：先用小的試，太快（那一柱還沒被卸就全部回報完）就照這一次量到的生成速度，挑預計生成 SEA_TARGET_S 秒的邊長再試
local SEA_FIRST_W = 480       -- 第一次的邊長（公尺）：實測平常 6 秒、限 0.2 顆 CPU 39 秒、限 0.15 顆 64 秒
local SEA_MAX_W = 1440        -- 邊長上限（公尺）
local SEA_GROW_MIN = 1.5      -- 再試時邊長至少放大幾倍（量到的時間含固定開銷、偏長，單靠估的可能一直挑太小）
local SEA_TARGET_S = 30       -- 再試時挑預計生成多久的（秒）：約為 8 秒與 120 秒的幾何平均，兩邊各留約四倍的餘裕
local SEA_TRIES = 4           -- 最多試幾次；到了上限還是太快就放棄（報錯，不是當成通過）
local COLUMN_Y = { -20, 170 } -- T.ground 要的高度範圍

case("重現根因：emerge 先回報「已在記憶體」的區塊，其餘還沒生成完就閒置期滿被卸掉；找地面照樣找得到", function()
	local real_emerge_area = core.emerge_area
	local w, tried = SEA_FIRST_W, {}
	for i = 1, SEA_TRIES do
		local x, z = SEA_X + (i - 1) * SEA_STEP, SEA_Z
		local col_min, col_max = { x = x, y = COLUMN_Y[1], z = z }, { x = x, y = COLUMN_Y[2], z = z }
		local function column_in_memory()
			for y = COLUMN_Y[1], COLUMN_Y[2], 16 do
				if not in_memory({ x = x, y = y, z = z }) then
					return false
				end
			end
			return true
		end
		-- 閒置時間從那一柱生成的那一刻起算，不是從回報完起算：機器忙時那一柱要好幾秒才全部生成完，
		-- 從回報完再睡滿 SEA_AGE_S，先生成的那幾塊已經過了 29 秒被卸掉。所以從要它的那一刻算
		local t_req = core.get_us_time()
		T.emerge(col_min, col_max, function()
			core.set_node({ x = x, y = SEA_FLOOR_Y, z = z }, { name = "island_nodes:stone" })
		end)
		T.sleep(math.max(0, SEA_AGE_S - (core.get_us_time() - t_req) / 1e6))
		T.check(column_in_memory(), "那一柱閒置期滿之前還在記憶體裡")

		-- 以下到 T.ground 為止在同一步裡排進佇列：先一小塊墊檔（生成線程各拿一塊就卡在等這一步結束，
		-- 後面排的不會被提早拿走）、再來那一柱、再來一大片要生成的海；T.ground 要的那一柱接在已經排著的那一份上，
		-- 它其餘的區塊排在那片海的後面
		local far = x + 800
		real_emerge_area({ x = far, y = 0, z = -600 }, { x = far + 63, y = 63, z = -600 + 63 })
		real_emerge_area(col_min, col_max)
		real_emerge_area({ x = far, y = COLUMN_Y[1], z = 0 }, { x = far + w, y = COLUMN_Y[2], z = w })
		-- 偷看 T.ground 要的那一次（只看緊接著的這一次呼叫）：回報「剩 0 塊」的當下，那一柱還在不在記憶體
		local gone_at_done
		core.emerge_area = function(minp, maxp, cb, param)
			core.emerge_area = real_emerge_area
			return real_emerge_area(minp, maxp, function(bp, action, remaining, p)
				if remaining == 0 then
					gone_at_done = not column_in_memory()
				end
				return cb(bp, action, remaining, p)
			end, param)
		end
		local t0 = core.get_us_time()
		local ok, g = pcall(T.ground, x, z, 16)
		core.emerge_area = real_emerge_area
		if not ok then
			error(g, 0)
		end
		if gone_at_done then
			T.eq(g.y, SEA_FLOOR_Y + 1, "那一柱被卸掉之後，地面還是找得到")
			core.log("action", ("[selftest] 　重現到根因：emerge 回報全部完成時（邊長 %d 的海，%.1f 秒後）那一柱已經被卸掉")
				:format(w, (core.get_us_time() - t0) / 1e6))
			return
		end
		local secs = (core.get_us_time() - t0) / 1e6
		tried[#tried + 1] = ("邊長 %d：%.1f 秒"):format(w, secs)
		core.log("action", ("[selftest] 　邊長 %d 的海 %.1f 秒就生成完，那一柱還沒被卸；加大再試"):format(w, secs))
		if w >= SEA_MAX_W then
			break
		end
		-- 生成的量跟面積成正比：照這一次的速度，挑預計要 SEA_TARGET_S 秒的邊長
		local want = w * math.sqrt(SEA_TARGET_S / math.max(secs, 0.1))
		w = math.floor(math.min(SEA_MAX_W, math.max(want, w * SEA_GROW_MIN)))
	end
	error("沒有排到「回報完成時那一柱已被卸掉」，沒有重現到根因（" .. table.concat(tried, "、") .. "）", 0)
end)

-- 第二個洞：兩個要求落在同一個生成單位，慢一步的那個被引擎回報「取消」、照樣算完成，
-- 當下那一塊還是空的。island_core.emerge 要等到真的生成完才叫 fn
local CANCEL_TRIES = 40 -- 試幾個生成單位（引擎原本的回報實測 40 次裡 9～20 次讀到空的）
case("重現根因：別的要求正在生成同一個生成單位時，引擎回報「取消」當完成；等地形的做法照樣等到真的生成完", function()
	local raw_empty, empty = 0, 0
	for i = 1, CANCEL_TRIES do
		local a = sky_spot(40 + i)
		local b, c = vector.offset(a, 16, 0, 16), vector.offset(a, -16, 0, -16)
		local done_b, done_c = false, false
		core.emerge_area(a, a) -- 別的要求：先開始生成這個生成單位
		-- 對照：引擎原本的回報（只看「剩 0 塊」）
		core.emerge_area(c, c, function()
			if core.get_node(c).name == "ignore" then
				raw_empty = raw_empty + 1
			end
			done_c = true
		end)
		island_core.emerge(b, b, function()
			if core.get_node(b).name == "ignore" then
				empty = empty + 1
			end
			done_b = true
		end)
		T.wait(function() return done_b and done_c end, 60, "兩邊都回報")
	end
	core.log("action", ("[selftest] 　%d 個生成單位：引擎原本的回報有 %d 次當下讀到空的；等地形的做法 %d 次")
		:format(CANCEL_TRIES, raw_empty, empty))
	T.eq(empty, 0, "叫 fn 的當下讀到空的次數")
end)

-- 2027-01-01 完整測試偶發「張望不比站著累（0.6 → 0.60024…）」：案例照時鐘量窗口，
-- 身體卻是每 10 模擬秒才結算一次（SPEC §5），撥數字那一刻還沒結算的幾秒落進了窗口。
-- 5 倍速一步就三十幾秒、撥的那一刻離上一拍多遠是碰運氣；這裡用 1/20 倍（一步 0.3 秒）
-- 刻意在快要結算前撥，每次都排得到
case("重現根因：身體每 10 模擬秒結算一次，照時鐘量一段時間累了多少會多算上一拍沒結算的那幾秒", function()
	T.speed("1/20")
	local st = T.actor(T.flat(330, -330, 20))
	local b = st.body
	local rate = island_body.EFFORT.still.fatigue_h
	T.wait(function()
		return st.act.kind == "idle" and island_clock.now() - island_actors.body_settled_at >= 9
	end, 30, "快要結算")
	b.fatigue, b.sleep_pressure = 0.6, 0.3
	local t_clock, t_settled = island_clock.now(), island_actors.body_settled_at
	T.wait(function() return island_actors.body_settled_at > t_settled end, 30, "下一次結算")
	local clock_h = (island_clock.now() - t_clock) / 3600
	local settled_h = (island_actors.body_settled_at - t_settled) / 3600
	local rise = b.fatigue - 0.6
	core.log("action", ("[selftest] 　時鐘量 %.1f 秒、兩次結算之間 %.1f 秒；疲勞漲了 %.6f")
		:format(clock_h * 3600, settled_h * 3600, rise))
	T.check(rise > rate * clock_h + 1e-6, "照時鐘量：站著看起來比站著累（重現到了）")
	T.check(math.abs(rise - rate * settled_h) < 1e-9, "照兩次結算之間量：剛好是站著的速率")
	T.remove(st)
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
	-- 量的時間是兩次身體結算之間（SPEC §5）：撥回 0.6 的當下，上一拍之後的幾秒還沒結算，
	-- 會在下一拍一起算進來；照時鐘量，張望那 30 幾秒的窗口偶爾就多出幾秒的疲勞（偶發失敗的根因）
	local f0, r0, t0 = b.fatigue, b.reserve, island_actors.body_settled_at
	T.eq(T.intent(st, { action = "rest" }, 120), "歇了一會", "歇完了")
	local hours = (island_actors.body_settled_at - t0) / 3600
	local kcal_h = (r0 - b.reserve) / hours
	core.log("action", ("[selftest] 　歇了 %.2f 小時：疲勞 %.3f → %.3f，每小時燒 %.0f kcal")
		:format(hours, f0, b.fatigue, kcal_h))
	T.check(hours > 0.5, "歇了一段時間（" .. hours .. " 小時）")
	T.check(b.fatigue < f0, "歇完比歇之前不累（" .. f0 .. " → " .. b.fatigue .. "）")
	T.check(kcal_h < bmr_h * (E.rest.par + E.still.par) / 2 + 1,
		"燒的熱量照坐著歇算（每小時 " .. kcal_h .. "，勞動是 " .. bmr_h * E.moderate.par .. "）")
	-- 張望：站著，疲勞只漲睡眠壓力那一點
	b.fatigue, b.sleep_pressure = 0.6, 0.3
	f0, r0, t0 = b.fatigue, b.reserve, island_actors.body_settled_at
	local c0 = island_clock.now()
	T.intent(st, { action = "observe" }, 30)
	hours = (island_actors.body_settled_at - t0) / 3600
	core.log("action", ("[selftest] 　張望：時鐘量 %.1f 秒、兩次結算之間 %.1f 秒；疲勞 %.6f → %.6f")
		:format(island_clock.now() - c0, hours * 3600, f0, b.fatigue))
	T.check(b.fatigue - f0 <= E.still.fatigue_h * hours + 1e-6, "張望不比站著累（" .. f0 .. " → " .. b.fatigue .. "）")
	island_weather.force = nil
	T.remove(st)
end)
