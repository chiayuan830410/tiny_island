-- island_body：沒有血條。水分差、熱量儲備、病原 vs 免疫、疲勞各自記帳，
-- 誰先超出生理極限誰死（SPEC §4.1）。公式移植自封存的 Rust 版（tag archive-rust-engine）。

island_body = {}

local CFG = {
	water_l_day = 2.6,          -- 每日基礎需水（60kg 成人）
	bmr_kcal_per_kg = 22,       -- 基礎代謝
	reserve_max_per_kg = 1500,  -- 熱量儲備上限（kcal/kg 體重）
	dehydration_death_frac = 0.13,
	pathogen_grow_day = 0.5,
	pathogen_clear_day = 1.6,
	pathogen_death_load = 3.0,
	water_pathogen_per_l = 0.02, -- 生溪水【假設，沿用 Rust 版】
	boiled_water_pathogen_per_l = 0, -- 燒開過的水：滾沸殺滅細菌、病毒、原蟲（WHO 2015，SPEC 附錄 B）
	-- 淋濕與寒冷（SPEC §4.1；出處見附錄 D）
	soak_hours = 1 / 6,          -- 淋雨或泡水多久全身濕透（小時）【假設】
	dry_hours = 2.0,             -- 離開雨水後自然晾乾（小時）【假設】
	dry_hours_fire = 1 / 3,      -- 在火邊烤乾（小時）【假設】
	lct_dry_c = 24,              -- 下臨界溫度：穿單薄衣物、乾、靜止（°C）【假設；裸身 26–28】
	lct_wet_c = 28,              -- 衣服濕透＝保暖幾乎歸零，等同裸身（Pugh 1966）
	wind_c_per_ms = 0.5,         -- 每 1 m/s 風把下臨界溫度墊高幾度【假設】
	wind_c_max = 6,              -- 風的影響上限（°C）【假設】
	act_heat_c = { sleep = -1, rest = 0, light = 3, work = 6, heavy = 9 }, -- 活動產熱抵掉幾度【假設】
	shiver_bmr_per_c = 0.25,     -- 每冷 1°C 要多燒幾倍基礎代謝來發抖【假設】
	shiver_max_bmr = 2.5,        -- 發抖可持續的上限：基礎代謝的 2.5–3.5 倍（Haman）
	chill_c_per_h_per_c = 0.15,  -- 超過發抖能補的部分，每 1°C 每小時讓核心體溫掉幾度【假設】
	rewarm_c_per_h = 1.0,        -- 不冷之後核心體溫回升（°C/小時）【假設】
	chill_death_c = 11,          -- 核心體溫掉 11°C（37→26）致死（瑞士分級 III：24–28°C）
	-- 燒傷（SPEC §4.1；最小的一版，等受傷與失血的身體模型併進來時改成其中一種傷）。
	-- burn＝燒傷占全身皮膚的幾成（0..1）
	burn_flame_per_s = 0.02,     -- 人在火焰裡，每模擬秒多燒傷幾成【假設】
	burn_near_per_s = 0.0005,    -- 火焰就在旁邊（沒碰到），每模擬秒多燒傷幾成【假設】
	burn_death = 0.4,            -- 燒傷到幾成就死【假設：有醫療時燒傷五成多的死亡率約四成（美國燒傷中心統計），
	                             -- 沒有醫療的數字沒查到，取低一點】
	burn_heal_per_day = 0.01,    -- 每天好幾成【假設】
	burn_fluid_from = 0.15,      -- 燒傷到幾成以上，身體從傷口大量失水【假設：記得補液公式從一成五到兩成起算，沒查證】
	burn_water_l_day = 24,       -- 那時一天多失水幾公升 × 燒傷的成數（60 kg 成人；三成＝多 7.2 公升）
	                             -- 【假設：記得 Parkland 補液公式是 4 mL × 體重 × 燒傷百分比／24 小時，沒查證】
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
		wet = 0,                  -- 0..1，身上有多濕
		chill = 0,                -- 核心體溫比 37°C 低幾度
		cold = 0,                 -- 此刻比下臨界溫度冷幾度（感覺用）
		burn = 0,                 -- 燒傷占全身皮膚的幾成
		heat = nil,               -- 此刻火焰有多近："flame"＝人在火裡、"near"＝就在旁邊（感覺用）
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
-- 越暗越好睡（SPEC §4.1）；light＝人躺的地方的亮度 0..1
local SLEEP_LIGHT_SLOW = 0.3  -- 全亮時睏意消得慢幾成【假設】
local SLEEP_WAKE_BRIGHT = 0.5 -- 全亮時睏意剩多少就醒（全黑＝0，睡到飽）【假設】

-- 這麼亮的地方，睏意降到多少就會醒；躺下時已經低於它就睡不著
function island_body.sleep_wake_at(light)
	return SLEEP_WAKE_BRIGHT * light
end

local ACT_FATIGUE = { sleep = -0.10, rest = 0.008, light = 0.025, work = 0.05, heavy = 0.08 }

-- 寒冷：濕＋風＋低溫把「下臨界溫度」墊高；比它冷就得發抖（燒熱量），
-- 發抖補不上的部分讓核心體溫往下掉。env＝{temp, rain, wind, fire, in_water}
local function cold_step(b, activity, h, env)
	local soaking = (env.rain or 0) > 0 or env.in_water
	if soaking then
		b.wet = math.min(1, b.wet + h / CFG.soak_hours)
	else
		b.wet = math.max(0, b.wet - h / (env.fire and CFG.dry_hours_fire or CFG.dry_hours))
	end
	local lct = CFG.lct_dry_c + (CFG.lct_wet_c - CFG.lct_dry_c) * b.wet
		+ math.min(CFG.wind_c_max, (env.wind or 0) * CFG.wind_c_per_ms)
		- (CFG.act_heat_c[activity] or 0)
	b.cold = env.fire and 0 or math.max(0, lct - env.temp)
	local shiver = math.min(CFG.shiver_max_bmr, b.cold * CFG.shiver_bmr_per_c)
	local beyond = b.cold - CFG.shiver_max_bmr / CFG.shiver_bmr_per_c
	if beyond > 0 then
		b.chill = b.chill + beyond * CFG.chill_c_per_h_per_c * h
	else
		b.chill = math.max(0, b.chill - CFG.rewarm_c_per_h * h)
	end
	return shiver
end

-- 推進 sim_hours 模擬小時；env＝身邊的環境（沒給＝不算寒冷）；回傳死因或 nil
function island_body.tick(b, activity, sim_hours, env)
	if not b.alive then
		return nil
	end
	local h = sim_hours
	local size = b.weight / 60
	local shiver = env and cold_step(b, activity, h, env) or 0

	-- 火焰（env.heat，island_fire.heat_at）：在火裡、在火邊都會燒傷；離開之後慢慢好
	local burnt = b.burn or 0 -- 舊存檔的身體沒有這一欄
	b.heat = env and env.heat or nil
	if b.heat then
		burnt = math.min(1, burnt + (b.heat == "flame" and CFG.burn_flame_per_s or CFG.burn_near_per_s) * h * 3600)
	else
		burnt = math.max(0, burnt - CFG.burn_heal_per_day * h / 24)
	end
	b.burn = burnt

	local need_l = CFG.water_l_day * size
	if activity == "work" or activity == "heavy" then
		need_l = need_l + 1.0 * size
	end
	if b.pathogen > 1.0 then
		need_l = need_l + 2.0 * size -- 病中失水
	end
	if burnt >= CFG.burn_fluid_from then
		need_l = need_l + CFG.burn_water_l_day * burnt * size -- 大片燒傷從傷口失水
	end
	b.water_deficit = b.water_deficit + need_l * h / 24

	local burn = CFG.bmr_kcal_per_kg * b.weight * ((ACT_KCAL[activity] or 1.3) + shiver)
	if b.pathogen > 1.0 then
		burn = burn * 1.15 -- 發熱
	end
	b.reserve = b.reserve - burn * h / 24

	if b.pathogen > 0 then
		local grow = CFG.pathogen_grow_day * b.pathogen
		local clear = CFG.pathogen_clear_day * immunity(b) * b.pathogen / (0.3 + b.pathogen)
		b.pathogen = math.max(0, b.pathogen + (grow - clear) * h / 24)
	end

	local df = ACT_FATIGUE[activity] or 0
	if activity == "sleep" and env and env.light then
		df = df * (1 - SLEEP_LIGHT_SLOW * env.light) -- 越亮睡得越淺（SPEC §4.1）
	end
	b.fatigue = math.min(1, math.max(0, b.fatigue + df * h))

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
	if b.chill >= CFG.chill_death_c then
		b.alive = false
		return "失溫"
	end
	if burnt >= CFG.burn_death then
		b.alive = false
		return "燒傷"
	end
	return nil
end

-- 喝水：litres 公升；sea=true 是海水（腎臟排鹽反而更缺水，SPEC 附錄 B）；boiled=true 是燒開過的淡水
function island_body.drink(b, litres, sea, boiled)
	if sea then
		b.water_deficit = b.water_deficit + litres * 1.0 -- 淨失水
		b.pathogen = b.pathogen + litres * 0.1           -- 鎂/硫酸鹽致瀉
	else
		b.water_deficit = math.max(0, b.water_deficit - litres)
		b.pathogen = b.pathogen + litres * (boiled and CFG.boiled_water_pathogen_per_l or CFG.water_pathogen_per_l)
	end
end

function island_body.eat(b, kcal, pathogen)
	b.reserve = math.min(b.cap, b.reserve + kcal)
	b.pathogen = b.pathogen + (pathogen or 0)
end

-- 十分制的強度：數字跟著詞的分級走（SPEC §4.2）。pts＝{ {量, 分數}, ... }，中間線性內插
local function score(v, pts)
	local px, py = 0, 0
	for _, p in ipairs(pts) do
		if v <= p[1] then
			return math.floor(py + (p[2] - py) * (v - px) / (p[1] - px) + 0.5)
		end
		px, py = p[1], p[2]
	end
	return 10
end
-- 缺水量（以體重 2% 為 1）在這以下就是「不渴」：感覺欄和喝完水的回報用同一條線
island_body.NOT_THIRSTY = 0.6
local THIRST_PTS = { { island_body.NOT_THIRSTY, 3 }, { 1.2, 5 }, { 2.0, 8 }, { CFG.dehydration_death_frac / 0.02, 10 } }
local HUNGER_PTS = { { 0.45, 4 }, { 0.7, 7 }, { 1, 10 } }
local FATIGUE_PTS = { { 0.5, 4 }, { 0.75, 7 }, { 0.9, 9 }, { 1, 10 } }

-- 燒傷到幾成、身體怎麼感覺【分級是假設】
local BURN_LEVELS = {
	{ 0.005, "身上有幾處燙傷，火辣辣地痛" },
	{ 0.1, "身上燒傷了好幾片，痛得厲害" },
	{ 0.25, "全身大片燒傷，痛得幾乎動不了" },
}
island_body.BURN_LEVELS = BURN_LEVELS

-- 身體感覺（中文、分級，後面附十分制的強度）——感知快照用
function island_body.feelings(b)
	local out = {}
	local function add(word, n)
		out[#out + 1] = ("%s（%d/10）"):format(word, n)
	end
	local th = b.water_deficit / (b.weight * 0.02)
	add(th > 2.0 and "渴得頭昏" or th > 1.2 and "很渴" or th > island_body.NOT_THIRSTY and "有點渴" or "不渴", score(th, THIRST_PTS))
	local hu = 1 - b.reserve / b.cap
	add(hu > 0.7 and "餓得發慌" or hu > 0.45 and "肚子餓了" or "不太餓", score(hu, HUNGER_PTS))
	add(b.fatigue > 0.9 and "睏得快睜不開眼" or b.fatigue > 0.75 and "非常疲倦"
		or b.fatigue > 0.5 and "有些累" or "不累", score(b.fatigue, FATIGUE_PTS))
	if b.pathogen > 1.0 then
		add("身體發熱、肚子絞痛", score(b.pathogen, { { 1.0, 5 }, { CFG.pathogen_death_load, 10 } }))
	end
	if b.wet > 0.5 then
		out[#out + 1] = "全身濕透"
	end
	if b.chill > 5 then
		add("冷到神智恍惚、手腳不聽使喚", 9)
	elseif b.chill > 2 then
		add("冷得手腳僵硬、牙齒打顫", 7)
	elseif b.cold > 8 then
		add("冷得直發抖", 5)
	elseif b.cold > 3 then
		add("有點冷", 3)
	end
	-- 火與燒傷
	local burn = b.burn or 0
	if b.heat == "flame" then
		add("人在火裡，火燒到身上", 10)
	elseif b.heat == "near" then
		add("火就在旁邊，熱得皮膚發痛", 6)
	end
	for i = #BURN_LEVELS, 1, -1 do
		if burn > BURN_LEVELS[i][1] then
			add(BURN_LEVELS[i][2], score(burn, { { BURN_LEVELS[1][1], 2 }, { CFG.burn_death, 10 } }))
			break
		end
	end
	return out
end

-- 別人看得出來的樣子：到了外表看得出來的程度才有（SPEC §4.2 最後看到的人）
-- 每一項：到了看得出來的程度沒有、活人看起來怎樣、遺體上看得出什麼（nil＝人死了就看不出來）。
-- 遺體那一欄只寫留在身體上的樣子（SPEC §4.1 死後），不是死因
local LOOKS = {
	{ function(b) return b.water_deficit / (b.weight * 0.02) > 1.2 end, "很渴", "嘴唇乾裂、眼窩凹陷" },
	{ function(b) return 1 - b.reserve / b.cap > 0.7 end, "餓得沒力", "瘦得皮包骨" },
	{ function(b) return b.fatigue > 0.75 end, "很疲倦", nil },
	{ function(b) return b.pathogen > 1.0 end, "生病了", nil },
	{ function(b) return b.wet > 0.5 end, "全身濕透", "全身濕透" },
	{ function(b) return b.chill > 2 or b.cold > 8 end, "冷得發抖", nil },
	{ function(b) return (b.burn or 0) > BURN_LEVELS[2][1] end, "身上有燒傷", "身上有大片燒傷" },
}
-- dead＝true：問的是這個人死後遺體上看得出來的樣子
function island_body.looks(b, dead)
	local out = {}
	for _, look in ipairs(LOOKS) do
		local word = look[dead and 3 or 2]
		if word and look[1](b) then
			out[#out + 1] = word
		end
	end
	return #out > 0 and table.concat(out, "、") or nil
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
