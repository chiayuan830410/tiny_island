-- island_slice：垂直切片（SPEC §13）開局。兩個角色、開局物資、上岸地點、清晨。
-- 這裡只有初始條件；之後每一步都由模型決定（第一原則）。

local LANDING = { x = 450, y = 40, z = 0 } -- 東灘
local MODEL = core.settings:get("island_brain_model") or "claude-haiku-5-5"

local CAST = {
	{ name = "林阿水", skin = "blue", weight = 62, age = 26, held = {
		{ name = "island_items:axe", count = 1 },
		{ name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:waterskin_full", count = 1 },
		{ name = "island_items:rice", count = 2 },
	} },
	{ name = "陳石", skin = "orange", weight = 70, age = 34, held = {
		{ name = "island_items:iron_pot", count = 1 },
		{ name = "island_items:knife", count = 1 },
		{ name = "island_items:waterskin_full", count = 1 },
		{ name = "island_items:rice", count = 2 },
	} },
}

local function ground_y(x, z)
	for y = 120, 1, -1 do
		local n = core.get_node({ x = x, y = y, z = z }).name
		if n ~= "air" and n ~= "ignore" then
			return y + 1
		end
	end
end

local started = false
function island_slice_start()
	if started then
		return "切片已經開始了"
	end
	started = true
	core.set_timeofday(0.24) -- 天剛亮
	local spawned = {}
	for i, c in ipairs(CAST) do
		local x, z = LANDING.x, LANDING.z + (i - 1) * 3
		local y = ground_y(x, z)
		if not y then
			return "地還沒長出來，稍後再試"
		end
		local st = island_actors.spawn(c.name, { x = x, y = y, z = z }, c.skin)
		if not st then
			return c.name .. " spawn 失敗"
		end
		island_actors.attach_body(st, c.weight, c.age)
		st.held = c.held
		st.wake = "船靠了岸，剛踏上這座島的沙灘"
		spawned[#spawned + 1] = st
	end
	-- 同船渡海，彼此認得真名（初始事實，不是行為）
	for _, a in ipairs(spawned) do
		for _, b in ipairs(spawned) do
			if a.id ~= b.id then
				a.known[b.id] = b.name
			end
		end
	end
	for _, st in ipairs(spawned) do
		island_brain.enable(st, MODEL)
	end
	core.log("action", "[island_slice] 開局：" .. #spawned .. " 人上岸，模型 " .. MODEL)
	return "切片開始：" .. #spawned .. " 人在東灘上岸"
end

-- 無人驗證：island_slice_auto = true 時開機自動開場
core.after(25, function()
	if not core.settings:get_bool("island_slice_auto", false) then
		return
	end
	core.emerge_area(
		vector.offset(LANDING, -32, -40, -32), vector.offset(LANDING, 32, 60, 32),
		function(bpos, action, remaining)
			if remaining == 0 then
				core.log("action", "[island_slice] " .. island_slice_start())
			end
		end)
end)

-- ------------------------------------------------------------------
-- 工具製作測試（Ken 指定的作弊測試）：給測試角色一段「怎麼做石斧」的
-- 附加提示，驗證 大腦→合成→用新工具砍樹 的全鏈路。只進這個測試角色，
-- 不碰正式提示詞。
-- ------------------------------------------------------------------
local CHEAT = "【測試】你心裡有一張清單，要依序完成："
	.. "①帶著刀去攻擊一隻梅花鹿，追到牠倒下；②撿起地上的鹿肉；"
	.. "③用火石和枝柴生火；④在火邊烤鹿肉；⑤吃熟鹿肉。"
	.. "一步完成就接著做下一步，不用休息也不用管別的。"

function island_slice_crafttest(pos)
	local y
	for yy = 120, 1, -1 do
		local n = core.get_node({ x = math.floor(pos.x), y = yy, z = math.floor(pos.z) }).name
		if n ~= "air" and n ~= "ignore" then
			y = yy + 1
			break
		end
	end
	if not y then
		return "地還沒長出來"
	end
	local st = island_actors.spawn("測試丁", { x = math.floor(pos.x), y = y, z = math.floor(pos.z) }, "orange")
	if not st then
		return "spawn 失敗"
	end
	core.set_timeofday(0.3) -- 測試從清晨開始（夜裡視野三成，找鹿是折磨）
	island_actors.attach_body(st, 60, 30)
	st.held = {
		{ name = "island_items:knife", count = 1 },
		{ name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:branches", count = 3 },
	}
	st.wake = "想起要辦的事"
	st.brain_extra = CHEAT
	island_brain.enable(st, core.settings:get("island_brain_model") or "claude-haiku-5-5")
	return "工具測試開始：測試丁（有作弊提示）"
end

core.register_chatcommand("crafttest", {
	description = "工具製作測試：作弊提示→做石斧→砍樹",
	privs = { server = true },
	func = function(pname)
		local player = core.get_player_by_name(pname)
		if not player then
			return false
		end
		return true, island_slice_crafttest(player:get_pos())
	end,
})

core.after(30, function()
	if not core.settings:get_bool("island_crafttest_auto", false) then
		return
	end
	-- 出生在一隻鹿附近（獵鹿測試要有鹿可追）
	local origin = { x = 260, y = 60, z = 60 }
	for _, ent in pairs(core.luaentities) do
		if ent.name == "island_animals:deer" and ent.object:get_pos() then
			local dp = ent.object:get_pos()
			origin = { x = math.floor(dp.x) + 15, y = 60, z = math.floor(dp.z) }
			break
		end
	end
	core.emerge_area(vector.offset(origin, -24, -70, -24), vector.offset(origin, 24, 60, 24),
		function(bpos, action, remaining)
			if remaining == 0 then
				core.log("action", "[crafttest] " .. island_slice_crafttest(origin))
			end
		end)
end)

-- 蓋屋測試（L4a 驗收）：作弊清單→三面牆兩層＋竹頂收口→裡面睡一覺
local BUILD_CHEAT = "【測試】你要在原地蓋一個能遮頭的小棚，依序完成："
	.. "①把竹牆放在北邊；②再把竹牆放在北邊（會疊上去）；"
	.. "③竹牆放東邊；④再放東邊；⑤竹牆放西邊；⑥再放西邊；"
	.. "⑦竹頂放北邊；⑧竹頂放東邊；⑨竹頂放西邊；⑩竹頂放上面；"
	.. "⑪蓋完就在棚子裡睡一覺。一步完成就接著做下一步。"

function island_slice_buildtest(pos)
	local y
	for yy = 120, 1, -1 do
		local n = core.get_node({ x = math.floor(pos.x), y = yy, z = math.floor(pos.z) }).name
		if n ~= "air" and n ~= "ignore" then
			y = yy + 1
			break
		end
	end
	if not y then
		return "地還沒長出來"
	end
	local st = island_actors.spawn("測試戊", { x = math.floor(pos.x), y = y, z = math.floor(pos.z) }, "blue")
	if not st then
		return "spawn 失敗"
	end
	core.set_timeofday(0.3)
	island_actors.attach_body(st, 58, 28)
	st.held = {
		{ name = "island_nodes:bamboo_wall", count = 6 },
		{ name = "island_nodes:bamboo_roof", count = 4 },
	}
	st.wake = "想起要辦的事"
	st.brain_extra = BUILD_CHEAT
	island_brain.enable(st, core.settings:get("island_brain_model") or "claude-haiku-5-5")
	return "蓋屋測試開始：測試戊"
end

core.register_chatcommand("buildtest", {
	description = "蓋屋測試：三面牆＋竹頂＋裡面睡覺",
	privs = { server = true },
	func = function(pname)
		local player = core.get_player_by_name(pname)
		if not player then
			return false
		end
		return true, island_slice_buildtest(player:get_pos())
	end,
})

core.after(32, function()
	if not core.settings:get_bool("island_buildtest_auto", false) then
		return
	end
	local origin = { x = 300, y = 60, z = -60 }
	core.emerge_area(vector.offset(origin, -24, -70, -24), vector.offset(origin, 24, 60, 24),
		function(bpos, action, remaining)
			if remaining == 0 then
				core.log("action", "[buildtest] " .. island_slice_buildtest(origin))
			end
		end)
end)

core.register_chatcommand("slice", {
	description = "開始垂直切片：兩人清晨在東灘上岸",
	privs = { server = true },
	func = function()
		return true, island_slice_start()
	end,
})
