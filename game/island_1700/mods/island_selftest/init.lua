-- island_selftest：世界規則的自動測試。每條規則一個案例，用罐頭意圖驅動角色，
-- 全程不呼叫模型（零 token）。跑法：tools/selftest.sh
-- 案例寫成協程：T.wait(條件, 逾時秒) 讓出控制權，等世界真的跑到那個狀態。

if not core.settings:get_bool("island_selftest_run", false) then
	return
end

island_selftest = { cases = {}, TIER = island_speed.tier("5") }
local T = {}
island_selftest.T = T

local FILTER = core.settings:get("island_selftest_filter") or ""
local results = { pass = 0, fail = 0, failed = {} }
local current

function island_selftest.case(name, fn)
	island_selftest.cases[#island_selftest.cases + 1] = { name = name, fn = fn }
end

-- 每個案例都從早上開始，而且時刻固定住，到案例結束為止（下面跑案例的地方撥）。引擎的時辰照真實時間一直往前走
-- （測試的倍速下四分鐘一天；island_clock 撥的模擬時鐘不會動到它），只撥一次的話，檢查的那一刻是白天還是夜裡，
-- 要看撥完之後鋪平台、等角色站穩花了多久——機器忙的時候一分多鐘就過了傍晚，看得到多遠、認不認得出人、
-- 動物醒不醒著都跟著變，同一份程式這次過、下次不過（people、vision、fight 三組曾經一起這樣失敗）。
-- 所以案例裡的時刻只在有人撥的時候變（案例自己、或世界的程式叫 core.set_timeofday，例如開局上岸撥到天剛亮），
-- 不照真實時間走：伺服器每一步都撥回最後撥的那個時刻
local MORNING = 0.3 -- 早上七點多
local held_tod
local engine_set_timeofday = core.set_timeofday
function core.set_timeofday(tod)
	held_tod = tod
	return engine_set_timeofday(tod)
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

-- 一天一天往前推（會走動、要吃東西的動物用這個；一次撥太多牠們來不及活）。
-- 每推一天讓伺服器走 PASS_DAY_STEPS 步：動物每一步結算一次、最多補算兩天，所以一天一步就夠。
-- （伺服器的步長跟正式環境一樣是預設值；調小會讓水面浮沉等物理行為跟正式的不一樣）
local PASS_DAY_STEPS = 1
function T.pass_days(n)
	for _ = 1, n do
		island_clock.advance(86400)
		for _ = 1, PASS_DAY_STEPS do
			coroutine.yield()
		end
	end
end

-- 讓一隻動物站著不閒晃／恢復閒晃。養著的牲口白天會自己走動：繫繩、擠奶要花一兩分鐘，牠剛好走開就是
-- 「走開了，沒碰到牠」（SPEC §4.3 牽；實際一局裡是會發生的事），測別的規則時不讓這件事攪進來。
-- 三個欄位都要清：只把下次決定撥到很久以後（_timer），擋不住已經決定、正走到一半的那一段（_dir、_bout）——
-- 放出來的那一步裡就可能已經決定了（初次決定落在 0–360 模擬秒內，測試的倍速下伺服器一步就是幾十模擬秒）。
-- 放出來之後在讓出控制權之前就叫，中間不要隔一步。只管閒晃：怕人、躲火、被牽著照樣照規則走
function T.still(le)
	le._timer, le._bout, le._dir = 1e9, 0, nil
end
function T.roam(le)
	le._timer = 0
end

-- 案例裡放動物一律用這個：放出來當場站住（T.still），要看牠自己閒晃的那一段才叫 T.roam。
-- 為什麼預設站住：放出來到案例量位置、拍快照之間，伺服器一步在測試的倍速下就是幾十到幾百模擬秒，
-- 機器一忙，一步裡就能落下一兩次閒晃的決定、走開十幾二十公尺（people 組「走路認得快照裡講到的每一樣東西」
-- 的豬曾經這樣走出平台、掉到坡下，快照裡就沒有豬）。一處一處記得補 T.still 遲早會漏，所以放在這一個入口。
-- 這是測試的做法，不是世界的規則：閒晃的規則（island_animals）照舊；怕人、躲火、跟人、撲人、蜷起來照樣照規則動。
-- rec＝存檔紀錄的其他欄位（k＝第幾隻：奇數母、偶數公；owner、sex、born、cond、life_h、id…），跟讀檔同一份格式
function T.animal(sp, pos, rec)
	local r = { sp = sp, pos = pos, home = pos, k = 1 }
	for key, v in pairs(rec or {}) do
		r[key] = v
	end
	local le = island_animals.SPECIES[sp] and island_animals.restore(r)
	if le then
		T.still(le)
	end
	return le
end

-- 晴天、不冷不熱、微風（island_weather.force）：看得到多遠、火燒不燒得起來、煙看不看得到都不跟著當天的天氣變。
-- 每個案例開始時天氣回到照常（不固定），上一個案例中途失敗、沒來得及放開的也一樣
function T.fine_weather()
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
end

-- 換倍速檔（key＝/speed 後面打的字）；不給＝回到測試的預設檔
function T.speed(key)
	island_speed.set((key and island_speed.tier(key) or island_selftest.TIER).mult)
end

-- 讓世界過 sim_s 個模擬秒（等真的跑到，不是撥時鐘）
function T.pass(sim_s, timeout)
	local t1 = island_clock.now() + sim_s
	T.wait(function()
		return island_clock.now() >= t1
	end, timeout or 60, "過 " .. sim_s .. " 模擬秒")
end

-- 遠處的地形大目標（山、海、溪…，SPEC §4.2）關掉／打開。只管身邊挖出來的水、只管走路停不停的案例
-- 用這個把天然的溪和海拿掉，結果才不會跟著選的座標變；每個案例開始時自動打開
local real_landmarks
function T.far_land(on)
	real_landmarks = real_landmarks or island_mapgen.landmarks
	island_mapgen.landmarks = on and real_landmarks or function() return {} end
end

function T.sleep(secs)
	local t0 = core.get_us_time()
	T.wait(function()
		return (core.get_us_time() - t0) / 1e6 >= secs
	end, secs + 5, "sleep")
end

-- 等一塊地生成完、讀進記憶體，在同一步裡叫 fn（要讀地圖就在 fn 裡讀），回傳 fn 的結果。
-- 不直接用 core.emerge_area：它回報「全部完成」時，先回報的區塊可能已經被卸掉、
-- 被別的要求搶先生成的區塊可能還是空的（island_core.emerge 開頭的說明，SPEC §7）
-- fn 是在引擎的回報裡跑的，不在案例的協程裡：fn 裡的檢查失敗先接住，回到案例裡再報
-- （直接讓它在引擎的回報裡丟出去，整個伺服器會停下來，後面的案例全部沒跑）
function T.emerge(minp, maxp, fn)
	local done, ok, res = false, true, nil
	island_core.emerge(minp, maxp, function()
		if fn then
			ok, res = pcall(fn)
		end
		done = true
	end)
	T.wait(function() return done end, 120, "地形生成")
	if not ok then
		error(res, 0)
	end
	return res
end

-- 好幾塊地要一起讀（例如一塊地和它轉 90 度的那一塊）：boxes＝{ {minp,maxp}, ... }。
-- 一塊一塊等到生成完；等後面幾塊的時候，前面的沒有人鎖著、照樣會閒置期滿被卸掉，
-- 所以最後一塊到手的那一步把前面幾塊同步讀回來（都生成過了，讀得回來），在同一步裡叫 fn
function T.emerge_all(boxes, fn)
	for i = 1, #boxes - 1 do
		T.emerge(boxes[i][1], boxes[i][2])
	end
	return T.emerge(boxes[#boxes][1], boxes[#boxes][2], function()
		for i = 1, #boxes - 1 do
			core.load_area(boxes[i][1], boxes[i][2])
		end
		return fn and fn()
	end)
end

-- 把 pos 身邊 3×3×3 個區塊（四周至少 16 公尺）鎖在記憶體裡，到這個案例結束為止——跟有人站在那裡一樣。
-- 案例要在「沒有角色、沒有動物站著」的地方隔一陣子再讀、再放東西時用：T.flat／T.ground 只保證回來的當下讀得到，
-- 之後那塊地閒置期滿就被卸掉（要過地形時它已經在記憶體的話，閒置時間不會重新起算，所以可能幾秒後就卸），
-- 讀出來是 ignore、放方塊放不上、放實體回 nil
local holds = {}
function T.keep(pos)
	local hold = { pos = vector.round(pos) }
	island_core.keep_loaded(hold, hold.pos)
	holds[#holds + 1] = hold
	return pos
end

-- 載入一塊地（半徑 r，預設 24）並回傳 (x,z) 的地表上方座標
local GROUND_SCAN_Y = { 168, -10 } -- 從多高往下找到多低（公尺）
function T.ground(x, z, r)
	r = r or 24
	local top, bottom = GROUND_SCAN_Y[1], GROUND_SCAN_Y[2]
	local seen = {}
	local ground = T.emerge({ x = x - r, y = bottom - 10, z = z - r }, { x = x + r, y = top + 2, z = z + r },
		function()
			for y = top, bottom, -1 do
				local n = core.get_node({ x = x, y = y, z = z }).name
				local def = core.registered_nodes[n]
				if def and def.walkable and not (def.groups.leaves or def.groups.tree) then
					return { x = x, y = y + 1, z = z }
				end
				seen[n] = (seen[n] or 0) + 1
			end
		end)
	if ground then
		return ground
	end
	-- 把這一柱實際是什麼寫進錯誤訊息（全是 ignore＝地形沒讀到，不是這裡真的沒有地面）
	local parts = {}
	for n, c in pairs(seen) do
		parts[#parts + 1] = n .. "×" .. c
	end
	table.sort(parts)
	error("找不到地面 " .. x .. "," .. z .. "（這一柱：" .. table.concat(parts, "、") .. "）")
end

-- 測試用的平台：以 (cx,cz) 為中心鋪一塊半徑 r 的草地，上面清空、下面填土，回傳中心的站立座標。
-- 不靠天然地形剛好是平的、剛好沒有樹：那樣案例會因為選的座標而時好時壞
local FLAT_R = 12        -- 預設半徑（公尺）
local FLAT_CLEAR_UP = 24 -- 往上清多高（把樹連樹冠一起清掉）
local FLAT_FILL_DOWN = 4 -- 往下填多厚的土
function T.flat(cx, cz, r)
	-- 半徑取整數：帶小數的半徑會讓下面算方塊位置的索引不是整數，整塊地一格都沒鋪，也不會報錯
	--（vision 組「夜裡」那一案曾經因此站在天然的坡上：兩個人差九公尺高，火光照不到）
	r = math.ceil(r or FLAT_R)
	local g = T.ground(cx, cz, r + 16)
	local minp = { x = cx - r, y = g.y - 1 - FLAT_FILL_DOWN, z = cz - r }
	local maxp = { x = cx + r, y = g.y + FLAT_CLEAR_UP, z = cz + r }
	local vm = core.get_voxel_manip()
	local e1, e2 = vm:read_from_map(minp, maxp)
	local area = VoxelArea:new({ MinEdge = e1, MaxEdge = e2 })
	local data = vm:get_data()
	local c_air, c_dirt, c_grass = core.CONTENT_AIR,
		core.get_content_id("island_nodes:dirt"), core.get_content_id("island_nodes:grass")
	for z = minp.z, maxp.z do
		for y = minp.y, maxp.y do
			local vi = area:index(minp.x, y, z)
			local c = y < g.y - 1 and c_dirt or y == g.y - 1 and c_grass or c_air
			for _ = minp.x, maxp.x do
				data[vi] = c
				vi = vi + 1
			end
		end
	end
	vm:set_data(data)
	vm:write_to_map(true)
	-- 清掉這塊地上別的案例留下的東西（掉落物）
	for _, o in ipairs(core.get_objects_in_area(minp, maxp)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" then
			o:remove()
		end
	end
	return g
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
	-- 引擎每 2 秒才把新鎖住的區塊算進「啟用中」；在那之前剛放下去的實體偶爾會被收走
	-- （island_actors.body 會當場接回）。等區塊啟用、身體確定在，案例才往下走，
	-- 不然緊接著讀位置會讀到 nil（土牆案例曾經這樣失敗一次）
	T.wait(function()
		return core.compare_block_status(pos, "active") and island_actors.body(st)
	end, 20, "角色站穩")
	return st
end

-- 角色的身體要在世界裡。實體被引擎收走時世界會當場接回去（SPEC §7），接不回去才會到這裡：
-- 直接講明是身體不在，不要讓後面的檢查拿著 nil 報出看不懂的錯
function T.body(st, when)
	if not st.dead and not island_actors.body(st) then
		error(("角色 %s 的身體不在世界裡，而且放不回去（%s）"):format(st.name, when), 2)
	end
end

-- 下一個意圖並等它做完（回到 idle）；回傳做完後的「剛剛」。
-- 身體不在的人 act 也可能是 idle，不能當成事情做完了
function T.intent(st, intent, timeout)
	local what = "動作 " .. tostring(intent.action)
	T.body(st, what .. " 之前")
	island_actors.apply_intent(st, intent)
	T.wait(function()
		T.body(st, what .. " 做到一半")
		return st.dead or st.act.kind == "idle"
	end, timeout or 60, what .. " 做完")
	return st.wake
end

-- ------------------------------------------------------------------
-- 編號（SPEC §4.2「編號與座標」、§4.3「對象怎麼寫」，D70）：動作的對象一律寫編號。
-- 案例不自己記號碼：用名字向快照查。
-- ------------------------------------------------------------------
-- 快照的字去掉編號與座標（「[214] 一個貨箱（北，就在旁邊）(-3, 6, 443)」→「一個貨箱（北，就在旁邊）」）：
-- 案例要核對的是那一行講了什麼時用；號是多少、座標對不對另外有案例（cases_refs.lua）。給一行或一整欄（併成「｜」隔開的一串）
function T.bare(text)
	if type(text) == "table" then
		text = table.concat(text, "｜")
	end
	return (tostring(text):gsub("%[%d+%] ", ""):gsub(" ?%(%-?%d+, %-?%d+, %-?%d+%)", ""))
end

-- 拍一份快照，在 col 那一欄找名字相符的那一行，回傳它的編號（"[236]"）。
--   name＝那樣東西的叫法（「貨箱」「水囊（滿）」「流水」「陳石」）：先找叫法一模一樣的；沒有才找那一行的字裡有 name 的
--   col＝"看到"、"身上"、"方位"、"遠處"、"地勢"、"自己"；貨箱、箱籃架櫃、牛車、窯裡面的是「貨箱裡」「竹籃裡」「竹架上」「牛車上」。
--        不給＝每一欄都找
-- 找不到、或找到兩行以上＝案例失敗（測試裡也不許模糊）
function T.no(st, name, col)
	T.body(st, "查「" .. tostring(name) .. "」的編號之前")
	island_actors.snapshot(st)
	local exact, loose, all = {}, {}, {}
	for no, thing in pairs(st.refs_seen or {}) do
		local rows = { { col = thing.col, line = thing.line } }
		for _, r in ipairs(thing.lines or {}) do
			rows[#rows + 1] = r
		end
		for _, r in ipairs(rows) do
			if not col or r.col == col then
				all[#all + 1] = ("[%d] %s"):format(no, tostring(r.line))
				if thing.zh == name or thing.label == name or r.line == name then
					exact[no] = true
				elseif r.line and r.line:find(name, 1, true) then
					loose[no] = true
				end
			end
		end
	end
	local hits = {}
	for no in pairs(next(exact) and exact or loose) do
		hits[#hits + 1] = no
	end
	table.sort(hits)
	table.sort(all)
	if #hits ~= 1 then
		error(("%s的快照%s裡叫「%s」的有 %d 行（要剛好一行）：%s"):format(st.name, col and ("「" .. col .. "」欄") or "",
			tostring(name), #hits, table.concat(all, "｜")), 2)
	end
	return island_refs.tag(hits[1])
end

-- 欄位的值換成編號：已經是編號（"[12]"）、做法編號（"做#3"）、座標的照舊；
-- 字串＝名字（每一欄都找）；{ "名字", col = "欄" }＝指定哪一欄；{ 值, 值, … }＝好幾樣（with 用）
local function to_no(st, v)
	if type(v) == "string" then
		if v == "" or v:find("[", 1, true) or v:find("做#", 1, true) or island_refs.parse_at(v, true) then
			return v
		end
		return T.no(st, v)
	end
	if v.col then
		return T.no(st, v[1], v.col)
	end
	local out = {}
	for i, one in ipairs(v) do
		out[i] = to_no(st, one)
	end
	return table.concat(out, " ")
end

-- 下一個動作並等它做完（同 T.intent），target／to／with 寫名字就好，這裡用 T.no 換成編號。
--   T.act(st, { action = "drink", target = "流水" })
--   T.act(st, { action = "give", target = { "枝柴", col = "身上" }, to = "陳石", count = "1" })
--   T.act(st, { action = "start_fire", with = { "火石", "枝柴", "茅草" }, at = "(3, 6, 9)" })
-- walk 的 target 寫方位詞（「北邊」）時不要用這個（會被當成名字去查），用 T.intent
function T.act(st, intent, timeout)
	local out = {}
	for k, v in pairs(intent) do
		out[k] = v
	end
	for _, field in ipairs({ "target", "to", "with" }) do
		if out[field] ~= nil then
			out[field] = to_no(st, out[field])
		end
	end
	island_actors.snapshot(st) -- 他照的是這一份
	return T.intent(st, out, timeout)
end

-- 做法編號（"做#18"）。id＝配方的 id（island_items.RECIPES 的 id，「twine_fiber」）或不是配方的做法的整個 id（「dig:well」）。
-- 用 id 不用做法的中文名：同名的做法有好幾條（「繩子」三條），名字指不出是哪一條
function T.method(id)
	local tag = island_refs.method_tag(id:find(":", 1, true) and id or ("recipe:" .. id))
	if not tag then
		error("沒有「" .. tostring(id) .. "」這條做法的編號（island_items/method_no.lua）", 2)
	end
	return tag
end

-- 走到那樣東西旁邊（walk 到它的編號）並等走到；回傳走完的「剛剛」。name、col 同 T.no
function T.go(st, name, col, timeout)
	return T.intent(st, { action = "walk", target = T.no(st, name, col) }, timeout or 120)
end

-- ------------------------------------------------------------------
-- 用資料向快照查編號（物品 id、那一格是什麼方塊）：T.no 用叫法查（「水囊（滿）」）；
-- 加工要寫一長串 with、同名的東西有好幾行時，用下面這幾個才不必逐樣打名字
-- ------------------------------------------------------------------
local Rf = island_refs
-- 拍一份快照，回傳這一次印出來的每一樣東西（編號 → thing）
local function seen_things(st)
	island_actors.snapshot(st)
	return st.refs_seen or {}
end

local function by_no(list)
	table.sort(list, function(a, b) return a.no < b.no end)
	return list
end

-- 座標的寫法：「(3, 6, 9)」
function T.at(pos)
	return Rf.xyz(pos)
end

-- 身上 itemname 那一種的每一行（沒用過的一行、用過的一件一行）
function T.rows(st, itemname)
	local out = {}
	for _, t in pairs(seen_things(st)) do
		if t.kind == "held" and t.owner == st.id and t.name == itemname and not t.worn then
			out[#out + 1] = t
		end
	end
	return by_no(out)
end

-- 地上 itemname 那一種的每一堆（看得到的）
function T.drops(st, itemname)
	local out = {}
	for _, t in pairs(seen_things(st)) do
		if t.kind == "drop" and t.name == itemname then
			out[#out + 1] = t
		end
	end
	return by_no(out)
end

-- 那一格（pos）的東西的編號：「[440]」。快照沒印那一格＝案例失敗
function T.cell(st, pos)
	local p = vector.round(pos)
	for _, t in pairs(seen_things(st)) do
		if t.cls and t.pos and vector.equals(vector.round(t.pos), p) then
			return Rf.tag(t.no)
		end
	end
	error(("%s的快照裡沒有 %s 那一格的東西"):format(st.name, Rf.xyz(p)), 2)
end

-- 看得到的、方塊符合 spec（"group:fire" 或方塊名）的東西裡最近的一樣的編號；沒有＝nil
function T.node(st, spec)
	local group = spec:match("^group:(.+)$")
	local me = st.obj:get_pos()
	local best, bd
	for _, t in pairs(seen_things(st)) do
		local p = not t.name and not t.recalled and t.kind ~= "far" and t.pos
		local name = p and core.get_node(vector.round(p)).name
		if name and (group and core.get_item_group(name, group) > 0 or name == spec) then
			local d = vector.distance(me, p)
			if not bd or d < bd then
				best, bd = t, d
			end
		end
	end
	return best and Rf.tag(best.no) or nil
end

-- 走到最近的那樣東西旁邊（spec 同 T.node）並等走到；回傳走完的「剛剛」
function T.go_node(st, spec, timeout)
	local no = T.node(st, spec)
	if not no then
		error(("%s的快照裡沒有 %s"):format(st.name, spec), 2)
	end
	return T.intent(st, { action = "walk", target = no }, timeout or 120)
end

-- 身上物品的編號：「[12]」。好幾行（一件用過、一疊沒用過）＝第一行；沒有＝案例失敗
function T.item(st, itemname)
	local rows = T.rows(st, itemname)
	if #rows == 0 then
		error(("%s身上沒有 %s"):format(st.name, itemname), 2)
	end
	return Rf.tag(rows[1].no)
end

-- 好幾樣身上物品的編號，空白隔開（with 用）：T.items(st, "island_items:flint_steel", "island_items:branches")
function T.items(st, ...)
	local out = {}
	for i, itemname in ipairs({ ... }) do
		out[i] = T.item(st, itemname)
	end
	return table.concat(out, " ")
end

local function item_in_group(name, group)
	local def = core.registered_items[name]
	return def and def.groups and (def.groups[group] or 0) > 0
end

-- 一條配方的 with 要寫的那一串：每一樣材料在身上的每一行（opt.ground＝地上那幾堆也寫）、每一件工具、場所。
--   opt.tool＝工具用哪一樣（物品 id；不給＝身上第一件符合的）；opt.skip＝{ 物品 id = true } 這幾樣材料不寫；
--   opt.extra＝另外加的編號（取火的東西、炭坑…，字串）
function T.with(st, id, opt)
	opt = opt or {}
	local recipe
	for _, r in ipairs(island_items.RECIPES) do
		recipe = recipe or (r.id == id and r)
	end
	if not recipe then
		error("沒有「" .. tostring(id) .. "」這條配方", 2)
	end
	local out = {}
	for iname in pairs(recipe.ingredients) do
		if not (opt.skip and opt.skip[iname]) then
			for _, t in ipairs(T.rows(st, iname)) do
				out[#out + 1] = t
			end
			if opt.ground then
				for _, t in ipairs(T.drops(st, iname)) do
					out[#out + 1] = t
				end
			end
		end
	end
	by_no(out)
	for i, t in ipairs(out) do
		out[i] = Rf.tag(t.no)
	end
	for _, tl in ipairs(island_items.recipe_tools(recipe)) do
		for _, t in pairs(seen_things(st)) do
			local ok = t.kind == "held" and t.owner == st.id and t.name ~= recipe.keep_wear
				and (opt.tool and t.name == opt.tool or not opt.tool and (t.name == tl.item or tl.group and item_in_group(t.name, tl.group)))
			if ok then
				out[#out + 1] = Rf.tag(t.no)
				break
			end
		end
	end
	for _, spec in ipairs({ recipe.near_node or false, recipe.near_also or false }) do
		local no = spec and T.node(st, spec)
		if no then
			out[#out + 1] = no
		end
	end
	if opt.extra and opt.extra ~= "" then
		out[#out + 1] = opt.extra
	end
	return table.concat(out, " ")
end

-- 照配方 id 加工並等它做完；回傳「剛剛」。opt 同 T.with，另有 opt.at＝就地砌在哪一格（座標或位置）、opt.timeout
function T.craft(st, id, opt)
	opt = opt or {}
	local at = opt.at
	if type(at) == "table" then
		at = T.at(at)
	end
	local intent = { action = "craft", target = T.method(id), with = T.with(st, id, opt), at = at }
	island_actors.snapshot(st) -- 他照的是這一份
	return T.intent(st, intent, opt.timeout or 120)
end

-- 身上某一種東西共幾個（用過的工具一件一筆，要加總）
function T.count(st, itemname)
	return island_actors.held_count(st, itemname)
end

function T.remove(st)
	if st and not st.dead then
		island_actors.despawn(st)
	end
end

-- 案例分組（groups.lua）。island_selftest_groups（逗號分隔）指定只載入哪幾組；不設＝全部
local MP = core.get_modpath("island_selftest")
local want = {}
for name in (core.settings:get("island_selftest_groups") or ""):gmatch("[%w_]+") do
	want[name] = true
end
for _, f in ipairs(dofile(MP .. "/groups.lua")) do
	if not next(want) or want[f] then
		dofile(MP .. "/cases_" .. f .. ".lua")
	end
end

local function finish()
	if island_actors.lost > 0 then
		core.log("action", ("[selftest] 角色的實體不見了又當場接回：%d 次（不算失敗，SPEC §7）")
			:format(island_actors.lost))
	end
	core.log("action", ("[selftest] 結果：%d 通過／%d 失敗"):format(results.pass, results.fail))
	for _, n in ipairs(results.failed) do
		core.log("action", "[selftest] 失敗清單：" .. n)
	end
	core.request_shutdown("selftest done", false, 1)
end

local queue, co
local lost_before = 0 -- 這個案例開始時 island_actors.lost 是多少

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
	-- 測試一律在 5 倍這一檔跑（世界的上限，最快）；要看「做到一半」的案例自己用 T.speed 換慢速檔
	island_speed.set(island_selftest.TIER.mult)
	-- 營火的火星關掉（island_fire.sparks 的說明）；延燒本身照常，火的案例自己點
	if island_fire then
		island_fire.sparks = false
	end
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
		T.speed() -- 上一個案例換過檔的話，換回來
		core.set_timeofday(MORNING)
		if island_weather then
			island_weather.force = nil
		end
		island_core.idle_unload_s() -- 上一個案例改過「閒置多久卸載」又中途失敗的話，改回來
		T.far_land(true)
		co = coroutine.create(current.fn)
		lost_before = island_actors.lost
	end
	engine_set_timeofday(held_tod)
	-- 鎖定要等引擎下一輪才生效，生效前每一步都要盯著（island_core.keep_loaded 的說明）
	for _, hold in ipairs(holds) do
		island_core.keep_loaded(hold, hold.pos)
	end
	local ok, err = coroutine.resume(co, T)
	if not ok or coroutine.status(co) == "dead" then
		for _, hold in ipairs(holds) do
			island_core.release_loaded(hold)
		end
		holds = {}
	end
	if not ok then
		results.fail = results.fail + 1
		results.failed[#results.failed + 1] = current.name
		core.log("action", "[selftest] ✗ " .. current.name .. "：" .. tostring(err))
		-- 出錯的協程堆疊還留著：一行一行記下來（「　」開頭的行 tools/selftest.sh 會一起印出來）
		for line in debug.traceback(co):gmatch("[^\n]+") do
			core.log("action", "[selftest] 　" .. line)
		end
		if island_actors.lost > lost_before then
			core.log("action", ("[selftest] 　這個案例期間角色的實體不見了又接回 %d 次")
				:format(island_actors.lost - lost_before))
		end
		co = nil
	elseif coroutine.status(co) == "dead" then
		results.pass = results.pass + 1
		core.log("action", "[selftest] ✓ " .. current.name)
		co = nil
	end
end)

-- ======================================================================
-- 【子任務 3 新增】
-- ======================================================================
-- 下一個動作、不等它做完（同 island_actors.apply_intent），target／to／with 寫名字就好、換成編號的規則同 T.act。
-- 要看做到一半的樣子（追打的第一下、按著傷口的時候）用這個；回傳換好的 intent
function T.start(st, intent)
	local out = {}
	for k, v in pairs(intent) do
		out[k] = v
	end
	for _, field in ipairs({ "target", "to", "with" }) do
		if out[field] ~= nil then
			out[field] = to_no(st, out[field])
		end
	end
	island_actors.snapshot(st) -- 他照的是這一份
	T.body(st, "動作 " .. tostring(intent.action) .. " 之前")
	island_actors.apply_intent(st, out)
	return out
end
