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

core.register_chatcommand("slice", {
	description = "開始垂直切片：兩人清晨在東灘上岸",
	privs = { server = true },
	func = function()
		return true, island_slice_start()
	end,
})
