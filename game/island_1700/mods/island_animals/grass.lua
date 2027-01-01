-- 草（SPEC §3.5：草留在場層）。每 16 公尺一格記「地上有多少草」（公斤乾物），
-- 鹿吃就從牠腳下那一格扣；草照雨水慢慢長回來。沒有「草原退化」事件——
-- 吃得比長得快，那一格就禿；雨季來了又長。

island_grass = {}

local CELL = 16 -- 一格的邊長（公尺）
-- 草長滿時每平方公尺有多少（公斤乾物），依地表節點。平地：非洲 Themeda 草原地上部峰值 3.4 t/公頃；
-- 丘陵林下較少【假設】。台灣草地數值查無（SPEC 附錄 C）
local K_PER_M2 = { ["island_nodes:grass"] = 0.34, ["island_nodes:grass_dark"] = 0.25 }
local GROWTH_PER_DAY = 0.04 -- logistic 內稟日生長率：水分充足時年產約 9 t/公頃（斯里蘭卡山地草原）【推導】
local START_FRAC = 0.7      -- 開局每格草量＝容量的幾成【假設】
local FLOOR_FRAC = 0.02     -- 啃不到、燒不掉的草根；從這裡長回來【假設】
-- 火燒過的草地（SPEC §3.5.4）：焦地上的草長回多少、至少過幾天，地表才又是草地
local REGROW_FRAC = 0.15    -- 那一格的草量回到容量的幾成【假設】
local REGROW_MIN_DAYS = 14  -- 至少幾天（白茅火後一兩週冒新芽，附錄 C）
island_grass.CELL = CELL

local storage = core.get_mod_storage()
local cells = core.parse_json(storage:get_string("grass") ~= "" and storage:get_string("grass") or "{}") or {}

local function key(x, z)
	return math.floor(x / CELL) .. "," .. math.floor(z / CELL)
end

-- 某一天草的水分係數（0.1–1）：最近 30 天的雨 ÷ 蒸發散量。跟火的延燒看的是同一個數（island_weather.moist）
local moist_of = island_weather.moist

-- 一格裡取樣五個點，看地表實際是什麼（草地才有草；沙、石、田、水都沒有）。
-- 回傳這一格長滿時的草量（公斤）；有取樣點還沒載入就回 nil（晚點再問）
local SAMPLES = { { 8, 8 }, { 4, 4 }, { 12, 4 }, { 4, 12 }, { 12, 12 } }
local SCAN = 14 -- 從參考高度上下各掃幾格找地表
local function capacity_of(x, z, y)
	local x0, z0 = math.floor(x / CELL) * CELL, math.floor(z / CELL) * CELL
	local sum = 0
	for _, off in ipairs(SAMPLES) do
		local found = false
		for yy = math.floor(y) + SCAN, math.floor(y) - SCAN, -1 do
			local name = core.get_node({ x = x0 + off[1], y = yy, z = z0 + off[2] }).name
			if name == "ignore" then
				return nil
			end
			local def = core.registered_nodes[name]
			-- 燒過的焦地：草根還在，容量照它原本是哪一種草地算（節點資料 _was）
			name = def and def._was or name
			if K_PER_M2[name] then
				sum = sum + K_PER_M2[name]
				found = true
				break
			elseif def and (def.walkable or def.liquidtype ~= "none")
				and not (def.groups.leaves or def.groups.tree) then
				found = true -- 地表不是草
				break
			end
		end
		if not found then
			-- 上下 14 格內都是空氣或樹：地表在更遠的地方（陡坡），這個點當作沒有草
		end
	end
	return sum / #SAMPLES * CELL * CELL
end

-- 取得（必要時建立）一格，並把草量補算到今天。y＝問的人所在的高度（找地表用）
local function cell_at(x, z, y)
	local k = key(x, z)
	local c = cells[k]
	local today = island_clock.day()
	if not c then
		local cap = capacity_of(x, z, y)
		if not cap then
			return nil
		end
		c = { k = cap, b = cap * START_FRAC, day = today }
		cells[k] = c
	end
	if c.k > 0 then
		for d = c.day, today - 1 do
			c.b = c.b + GROWTH_PER_DAY * c.b * (1 - c.b / c.k) * moist_of(d)
		end
	end
	c.day = today
	return c
end

-- 在 (x,z) 吃草，想吃 want 公斤；回傳實際吃到的（從那一格扣掉）
function island_grass.eat(x, z, y, want)
	if island_grass.barren then
		return 0
	end
	local c = cell_at(x, z, y)
	if not c then
		return 0
	end
	local got = math.max(0, math.min(want, c.b - c.k * FLOOR_FRAC))
	c.b = c.b - got
	return got
end

-- 那一格的草還剩容量的幾成（沒有草的地方、還沒載入的地方都是 0）
function island_grass.frac(x, z, y)
	if island_grass.barren then
		return 0
	end
	local c = cell_at(x, z, y)
	return c and c.k > 0 and c.b / c.k or 0
end

-- 那一格現在有多少草（公斤）
function island_grass.kg(x, z, y)
	local c = not island_grass.barren and cell_at(x, z, y)
	return c and math.max(0, c.b - c.k * FLOOR_FRAC) or 0
end

-- (x,z) 這一平方公尺的草被火燒掉了（SPEC §3.5.4）。ground＝燒之前地表是哪一種草地。
-- 扣掉的是「這一平方公尺上的草」：今天第一把火燒到這一格時草有幾成，之後每燒一平方公尺都照那個成數扣
-- （整格 256 平方公尺燒完，剛好扣光到草根）
function island_grass.burn(x, z, y, ground)
	local c = cell_at(x, z, y)
	if not c or c.k <= 0 then
		return
	end
	local today = island_clock.day()
	if c.burnt ~= today then
		c.burnt, c.burn_frac = today, c.b / c.k
	end
	c.b = math.max(c.k * FLOOR_FRAC, c.b - (K_PER_M2[ground] or 0) * c.burn_frac)
end

-- 焦地上的草長回來了沒（island_fire 拿這個決定焦地什麼時候變回草地）
function island_grass.regrown(x, z, y)
	local c = cell_at(x, z, y)
	return c ~= nil and c.k > 0 and island_clock.day() - (c.burnt or -REGROW_MIN_DAYS) >= REGROW_MIN_DAYS
		and c.b / c.k >= REGROW_FRAC
end

-- 自動測試用
function island_grass.cell(x, z, y)
	return cell_at(x, z, y)
end
island_grass.barren = false -- true＝全島寸草不生（測餓死用）

local function save()
	storage:set_string("grass", core.write_json(cells))
end
local t = 0
core.register_globalstep(function(dtime)
	t = t + dtime
	if t > 60 then
		t = 0
		save()
	end
end)
core.register_on_shutdown(save)
