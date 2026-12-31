-- island_body：沒有血條。水分差、熱量儲備、病原 vs 免疫、疲勞各自記帳，
-- 誰先超出生理極限誰死（SPEC §4.1）。公式移植自封存的 Rust 版（tag archive-rust-engine）。

island_body = {}

-- 模擬倍速：1 真實秒＝幾模擬秒。與 time_speed(72) 一致，20 分鐘真實＝1 模擬日。
island_body.SIM_RATE = tonumber(core.settings:get("island_sim_rate")) or 72

local CFG = {
	water_l_day = 2.6,          -- 每日基礎需水（60kg 成人）
	bmr_kcal_per_kg = 22,       -- 基礎代謝
	reserve_max_per_kg = 1500,  -- 熱量儲備上限（kcal/kg 體重）
	dehydration_death_frac = 0.13,
	pathogen_grow_day = 0.5,
	pathogen_clear_day = 1.6,
	pathogen_death_load = 3.0,
	water_pathogen_per_l = 0.02, -- 生溪水
}
island_body.CFG = CFG

function island_body.new(weight_kg, age_years)
	local cap = weight_kg * CFG.reserve_max_per_kg
	return {
		weight = weight_kg,
		age = age_years,
		water_deficit = 0,        -- 公升
		reserve = cap * 0.8,      -- kcal
		cap = cap,
		pathogen = 0,
		fatigue = 0.3,            -- 0..1
		alive = true,
	}
end

local function immunity(b)
	local food_f = math.min(1, math.max(0.2, b.reserve / (b.cap * 0.5)))
	local rest_f = 1 - 0.4 * b.fatigue
	return food_f * rest_f
end

-- activity: "sleep" | "rest" | "light" | "work" | "heavy"
local ACT_KCAL = { sleep = 1.0, rest = 1.3, light = 1.7, work = 2.3, heavy = 2.9 }
-- 醒著一律累積睡眠壓力（每個人都需要睡，SPEC §4.1）；
-- 16h 普通活動約 +0.45、一夜 8h 睡約 -0.8 → 正常作息可持平，熬夜必然垮
local ACT_FATIGUE = { sleep = -0.10, rest = 0.008, light = 0.025, work = 0.05, heavy = 0.08 }

-- 推進 sim_hours 模擬小時；回傳死因或 nil
function island_body.tick(b, activity, sim_hours)
	if not b.alive then
		return nil
	end
	local h = sim_hours
	local size = b.weight / 60

	local need_l = CFG.water_l_day * size
	if activity == "work" or activity == "heavy" then
		need_l = need_l + 1.0 * size
	end
	if b.pathogen > 1.0 then
		need_l = need_l + 2.0 * size -- 病中失水
	end
	b.water_deficit = b.water_deficit + need_l * h / 24

	local burn = CFG.bmr_kcal_per_kg * b.weight * (ACT_KCAL[activity] or 1.3)
	if b.pathogen > 1.0 then
		burn = burn * 1.15 -- 發熱
	end
	b.reserve = b.reserve - burn * h / 24

	if b.pathogen > 0 then
		local grow = CFG.pathogen_grow_day * b.pathogen
		local clear = CFG.pathogen_clear_day * immunity(b) * b.pathogen / (0.3 + b.pathogen)
		b.pathogen = math.max(0, b.pathogen + (grow - clear) * h / 24)
	end

	b.fatigue = math.min(1, math.max(0, b.fatigue + (ACT_FATIGUE[activity] or 0) * h))

	if b.water_deficit > b.weight * CFG.dehydration_death_frac then
		b.alive = false
		return "脫水"
	end
	if b.reserve <= 0 then
		b.alive = false
		return "飢餓"
	end
	if b.pathogen > CFG.pathogen_death_load then
		b.alive = false
		return "感染"
	end
	return nil
end

-- 喝水：litres 公升；sea=true 是海水（腎臟排鹽反而更缺水，SPEC 附錄 B）
function island_body.drink(b, litres, sea)
	if sea then
		b.water_deficit = b.water_deficit + litres * 1.0 -- 淨失水
		b.pathogen = b.pathogen + litres * 0.1           -- 鎂/硫酸鹽致瀉
	else
		b.water_deficit = math.max(0, b.water_deficit - litres)
		b.pathogen = b.pathogen + litres * CFG.water_pathogen_per_l
	end
end

function island_body.eat(b, kcal, pathogen)
	b.reserve = math.min(b.cap, b.reserve + kcal)
	b.pathogen = b.pathogen + (pathogen or 0)
end

-- 身體感覺（中文、分級、無數值）——感知快照用
function island_body.feelings(b)
	local out = {}
	local th = b.water_deficit / (b.weight * 0.02)
	out[#out + 1] = th > 2.0 and "渴得頭昏" or th > 1.2 and "很渴"
		or th > 0.6 and "有點渴" or "不渴"
	local hu = 1 - b.reserve / b.cap
	out[#out + 1] = hu > 0.7 and "餓得發慌" or hu > 0.45 and "肚子餓了" or "不太餓"
	if b.fatigue > 0.9 then
		out[#out + 1] = "睏得快睜不開眼"
	elseif b.fatigue > 0.75 then
		out[#out + 1] = "非常疲倦"
	elseif b.fatigue > 0.5 then
		out[#out + 1] = "有些累"
	end
	if b.pathogen > 1.0 then
		out[#out + 1] = "身體發熱、肚子絞痛"
	end
	return out
end

function island_body.thirst_level(b)
	return b.water_deficit / (b.weight * 0.02)
end

function island_body.hunger_level(b)
	return 1 - b.reserve / b.cap
end

-- 體力係數：疲勞拖慢走路與工時（0.4 以下不扣，累到頂剩一半）
function island_body.stamina_factor(b)
	return 1 - 0.5 * math.max(0, b.fatigue - 0.4) / 0.6
end
