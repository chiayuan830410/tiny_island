-- island_selftest：世界規則的自動測試。每條規則一個案例，用罐頭意圖驅動角色，
-- 全程不呼叫模型（零 token）。跑法：tools/selftest.sh
-- 案例寫成協程：T.wait(條件, 逾時秒) 讓出控制權，等世界真的跑到那個狀態。

if not core.settings:get_bool("island_selftest_run", false) then
	return
end

island_selftest = { cases = {} }
local T = {}
island_selftest.T = T

local FILTER = core.settings:get("island_selftest_filter") or ""
local results = { pass = 0, fail = 0, failed = {} }
local current

function island_selftest.case(name, fn)
	island_selftest.cases[#island_selftest.cases + 1] = { name = name, fn = fn }
end

function T.check(cond, what)
	if cond then
		return true
	end
	error("檢查失敗：" .. tostring(what), 2)
end

function T.eq(got, want, what)
	if got ~= want then
		error(("檢查失敗：%s（得到 %s，應為 %s）"):format(what, tostring(got), tostring(want)), 2)
	end
end

-- 等到 cond() 為真；逾時（真實秒）就失敗
function T.wait(cond, timeout, what)
	local t0 = core.get_us_time()
	while true do
		local v = cond()
		if v then
			return v
		end
		if (core.get_us_time() - t0) / 1e6 > (timeout or 30) then
			error("等待逾時：" .. tostring(what), 2)
		end
		coroutine.yield()
	end
end

-- 把模擬時鐘撥到登島後第 day 天的清晨（案例之間互不影響季節）
function T.set_day(day)
	island_clock.advance(day * 86400 + 6 * 3600 - island_clock.now())
end

-- 一天一天往前推（會走動、要吃東西的動物用這個；一次撥太多牠們來不及活）
function T.pass_days(n)
	for _ = 1, n do
		island_clock.advance(86400)
		T.sleep(0.12)
	end
end

function T.sleep(secs)
	local t0 = core.get_us_time()
	T.wait(function()
		return (core.get_us_time() - t0) / 1e6 >= secs
	end, secs + 5, "sleep")
end

-- 載入一塊地並回傳 (x,z) 的地表上方座標
function T.ground(x, z)
	local done = false
	core.emerge_area({ x = x - 24, y = -20, z = z - 24 }, { x = x + 24, y = 170, z = z + 24 },
		function(_, _, remaining)
			if remaining == 0 then
				done = true
			end
		end)
	T.wait(function() return done end, 60, "emerge")
	for y = 168, -10, -1 do
		local n = core.get_node({ x = x, y = y, z = z }).name
		local def = core.registered_nodes[n]
		if def and def.walkable and not (def.groups.leaves or def.groups.tree) then
			return { x = x, y = y + 1, z = z }
		end
	end
	error("找不到地面 " .. x .. "," .. z)
end

local serial = 0
-- 測試角色：有身體、沒有大腦
function T.actor(pos, held, opts)
	serial = serial + 1
	opts = opts or {}
	local st = island_actors.spawn(opts.name or ("測" .. serial), pos, "blue")
	T.check(st, "spawn 角色")
	island_actors.attach_body(st, opts.weight or 60, opts.age or 30)
	st.held = held or {}
	st.skill = opts.skill
	return st
end

-- 下一個意圖並等它做完（回到 idle）；回傳做完後的「剛剛」
function T.intent(st, intent, timeout)
	island_actors.apply_intent(st, intent)
	T.wait(function()
		return st.dead or st.act.kind == "idle"
	end, timeout or 60, "動作 " .. intent.action .. " 做完")
	return st.wake
end

function T.count(st, itemname)
	for _, it in ipairs(st.held) do
		if it.name == itemname then
			return it.count or 1
		end
	end
	return 0
end

function T.remove(st)
	if st and not st.dead then
		island_actors.despawn(st)
	end
end

local MP = core.get_modpath("island_selftest")
for _, f in ipairs({ "building", "weather", "production", "ecology", "opening" }) do
	local p = MP .. "/cases_" .. f .. ".lua"
	local fh = io.open(p, "r")
	if fh then
		fh:close()
		dofile(p)
	end
end

local function finish()
	core.log("action", ("[selftest] 結果：%d 通過／%d 失敗"):format(results.pass, results.fail))
	for _, n in ipairs(results.failed) do
		core.log("action", "[selftest] 失敗清單：" .. n)
	end
	core.request_shutdown("selftest done", false, 1)
end

local queue, co

-- 全新的世界剛開機時，全島的動物同時要引擎生成牠們身邊的地形，載入佇列是塞住的；
-- 這時候測試剛用過的區塊被卸載了會排不回來（讀到 ignore）。等動物身邊都載好再開始。
local SETTLE_AFTER = 30   -- 動物在開機 15 秒後放、再 12 秒清點
local SETTLE_TIMEOUT = 300
local function settled()
	for _, le in pairs(core.luaentities) do
		local pos = le.name:find("^island_animals:") and le.object:get_pos()
		if pos then
			for dx = -16, 16, 16 do
				for dy = -16, 16, 16 do
					for dz = -16, 16, 16 do
						if not core.compare_block_status(vector.offset(pos, dx, dy, dz), "loaded") then
							return false
						end
					end
				end
			end
		end
	end
	return true
end

local function begin(waited)
	queue = {}
	for _, c in ipairs(island_selftest.cases) do
		if FILTER == "" or c.name:find(FILTER, 1, true) then
			queue[#queue + 1] = c
		end
	end
	core.log("action", ("[selftest] 開始：%d 個案例（等地形載好 %d 秒）"):format(#queue, waited))
	island_speed.set(5) -- 動作時長、身體時鐘都跑 5 倍，測試快一點
end

local function wait_settled(waited)
	if settled() or waited >= SETTLE_TIMEOUT then
		if waited >= SETTLE_TIMEOUT then
			core.log("warning", "[selftest] 地形等了 " .. waited .. " 秒還沒載完，照樣開始")
		end
		return begin(waited)
	end
	core.after(2, wait_settled, waited + 2)
end
core.after(SETTLE_AFTER, wait_settled, SETTLE_AFTER)

core.register_globalstep(function()
	if not queue then
		return
	end
	if not co then
		current = table.remove(queue, 1)
		if not current then
			queue = nil
			finish()
			return
		end
		co = coroutine.create(current.fn)
	end
	local ok, err = coroutine.resume(co, T)
	if not ok then
		results.fail = results.fail + 1
		results.failed[#results.failed + 1] = current.name
		core.log("action", "[selftest] ✗ " .. current.name .. "：" .. tostring(err))
		co = nil
	elseif coroutine.status(co) == "dead" then
		results.pass = results.pass + 1
		core.log("action", "[selftest] ✓ " .. current.name)
		co = nil
	end
end)
