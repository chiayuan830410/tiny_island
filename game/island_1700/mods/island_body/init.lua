-- island_body：沒有血條。水分差、熱量儲備、腸胃病（染上的機率照水源與食物分級）、疲勞各自記帳，
-- 誰先超出生理極限誰死（SPEC §4.1）。公式移植自封存的 Rust 版（tag archive-rust-engine）；
-- 腸胃病那一段 2027-01-01 照文獻重寫（機率＋病程，見附錄 B），不再是 Rust 版的累積門檻。

island_body = {}

local CFG = {
	water_l_day = 2.6,          -- 每日基礎需水（60kg 成人）
	bmr_kcal_per_kg = 22,       -- 基礎代謝
	reserve_max_per_kg = 1500,  -- 熱量儲備上限（kcal/kg 體重）
	dehydration_death_frac = 0.13,
	-- 腸胃病（SPEC §4.1；數字出處見附錄 B「生水的病原」）
	sick_load = 1.0,             -- 載量到這條線就是「發病」（感覺、外觀、病中失水、發熱都以它為界）
	onset_load = 1.2,            -- 發病那一刻的載量：剛過發病線
	pathogen_death_load = 3.0,   -- 載量到這裡死（死因「感染」）
	incubate_h = { 48, 168 },    -- 潛伏期（小時）：彎曲桿菌 2–5 天、賈第鞭毛蟲與隱孢子蟲平均 7 天
	course_h = { 48, 168 },      -- 免疫撐得住時一場病拖幾個小時（2–7 天：自限性腸胃炎、背包客自述平均 2 天）
	immunity_hold = 0.4,         -- 免疫低於這個值，病就收不住：載量往上爬【假設：只知道營養不良會讓腹瀉拖久、致死】
	worsen_load_day = 0.5,       -- 免疫完全不夠時載量每天漲多少（1.2→3.0 約 3.6 天）【假設】
	sick_water_l_day = 1.0,      -- 病中每天多失的水（公升）【假設：文獻只給「稀便 >200 g/日」與「>1 L/日＝大量腹瀉」】
	fever_burn = 1.13,           -- 發燒 1°C 多燒 13% 熱量（Du Bois；StatPearls 10–12.5%）
	-- 淋濕與寒冷（SPEC §4.1；出處見附錄 D）
	soak_hours = 1 / 6,          -- 淋雨或泡水多久全身濕透（小時）【假設】
	dry_hours = 2.0,             -- 離開雨水後自然晾乾（小時）【假設】
	dry_hours_fire = 1 / 3,      -- 在火邊烤乾（小時）【假設】
	-- 下臨界溫度（乾、靜止）＝裸身 − 每 clo 幾度 × 身上衣服的 clo ×（1 − 濕）。衣服濕透保暖幾乎歸零（Pugh 1966）
	lct_naked_c = 28,            -- 裸身（°C）：熱中性區下限 26–28（Kingma 2014 轉引）
	c_per_clo = 6,               -- 每 clo 把下臨界溫度壓低幾度（ASHRAE 55-2010 附錄 B：約 6°C/clo）
	-- 開局每個人身上那身單薄衣褲（不是物品、不會破）：0.67 clo 讓乾的時候剛好是原本的 24°C【假設】；
	-- ASHRAE 表 5.2.2.2A：長褲＋短袖 0.57、長褲＋長袖 0.61。自己做的衣服另外加，見 island_items.WARMTH
	base_clothes = { zh = "單薄的衣褲", clo = 0.67 },
	wind_c_per_ms = 0.5,         -- 每 1 m/s 風把下臨界溫度墊高幾度【假設】
	wind_c_max = 6,              -- 風的影響上限（°C）【假設】
	shiver_bmr_per_c = 0.25,     -- 每冷 1°C 要多燒幾倍基礎代謝來發抖【假設】
	shiver_max_bmr = 2.5,        -- 發抖可持續的上限：基礎代謝的 2.5–3.5 倍（Haman）
	chill_c_per_h_per_c = 0.15,  -- 超過發抖能補的部分，每 1°C 每小時讓核心體溫掉幾度【假設】
	rewarm_c_per_h = 1.0,        -- 不冷之後核心體溫回升（°C/小時）【假設】
	chill_death_c = 11,          -- 核心體溫掉 11°C（37→26）致死（瑞士分級 III：24–28°C）
	-- 燒傷（SPEC §4.1；最小的一版，等受傷與失血的身體模型併進來時改成其中一種傷）。
	-- burn＝燒傷占全身皮膚的幾成（0..1）
	-- 兩個速度都沒有現實依據（真的火幾秒就把人燒傷）【假設】：刻意放慢到「每模擬分鐘」，角色才有反應的時間——
	-- 模型回一次要 3–10 現實秒，1 倍速下是 216–720 模擬秒，這段時間人站在原地。在火裡等滿 720 秒約兩成四（活著、
	-- 傷得不輕），待滿 20 模擬分鐘才到 burn_death。原本是每模擬秒 2%：火到身邊後現實 0.3 秒就死，回答永遠來不及
	burn_flame_per_s = 0.02 / 60,   -- 人在火焰裡，每模擬秒多燒傷幾成（＝每模擬分鐘 2%）【假設】
	burn_near_per_s = 0.0005 / 60,  -- 火焰就在旁邊（沒碰到），每模擬秒多燒傷幾成（＝每模擬分鐘 0.05%）【假設】
	burn_death = 0.4,            -- 燒傷到幾成就死【假設：有醫療時燒傷五成多的死亡率約四成（美國燒傷中心統計），
	                             -- 沒有醫療的數字沒查到，取低一點】
	burn_heal_per_day = 0.01,    -- 每天好幾成【假設】
	burn_fluid_from = 0.15,      -- 燒傷到幾成以上，身體從傷口大量失水【假設：記得補液公式從一成五到兩成起算，沒查證】
	burn_water_l_day = 24,       -- 那時一天多失水幾公升 × 燒傷的成數（60 kg 成人；三成＝多 7.2 公升）
	                             -- 【假設：記得 Parkland 補液公式是 4 mL × 體重 × 燒傷百分比／24 小時，沒查證】
	-- 吃進有毒的東西（SPEC §4.1 中毒；目前只有苦楝子，數字出處見附錄 C）。最小的一版：
	-- 吃下去先在肚子裡（tox_gut），慢慢吸收進身體（tox），再慢慢排掉；量＝「致死量的幾倍」。
	-- 文獻只有「6–9 顆果可致中毒」「6–8 顆可致兒童死亡」這類沒有體重、沒有臨床劑量研究的說法；
	-- 下面幾個數是湊成：20 公斤的小孩一次吃 7 顆會死、6 顆不會；60 公斤的大人吃 6–9 顆會發作、約 21 顆致死【假設】
	toxin_lethal_units_per_kg = 0.34, -- 一次吃下「體重×這個數」顆就到致死量
	toxin_absorb_h = 5,          -- 吸收的時間常數（小時）：文獻說典型 4–6 小時發作、最快半小時【由發作時間回推】
	toxin_half_life_h = 24,      -- 身體裡的量每幾小時剩一半【假設：病例都在數天內恢復，確切天數查無】
	toxin_sick = 0.2,            -- 身體裡的量到這個數開始噁心、嘔吐、肚子痛（1＝致死）【假設】
	toxin_weak = 0.4,            -- 到這個數開始手腳發麻無力【假設】
	toxin_weak_stamina = 0.5,    -- 發麻無力時做事、走路剩幾成力【假設】
	toxin_water_l_day = 2.0,     -- 上吐下瀉多失的水（公升／日，60 公斤成人）【假設：跟病中失水同一個數】
}
-- 一次吃下「致死量」之後，身體裡的量最高到多少（邊吸收邊排掉，到不了 1）：死亡、發作的門檻都乘這個數
do
	local ka, ke = 1 / CFG.toxin_absorb_h, math.log(2) / CFG.toxin_half_life_h
	local t = math.log(ka / ke) / (ka - ke)
	CFG.toxin_peak = ka / (ka - ke) * (math.exp(-ke * t) - math.exp(-ka * t))
end
island_body.CFG = CFG

-- 水源（屬性用資料定義，不比名字）：喝一公升這種水，染上腸胃病的機率。
-- 數字出處見 SPEC 附錄 B「生水的病原」：
--   stream 0.003／公升＝野外未處理地表水（有野生動物的集水區）的背包客流行病學回推；
--   well＝溪水的十分之一（同一地區溪水與手掘井的糞便指標菌差約一個數量級）；
--   boiled 0＝滾沸殺滅細菌、病毒、原蟲（WHO 2015）；nut＝椰子水封在果殼裡；
--   sea 不走病原這條路，只走淨失水（net_loss_per_l，附錄 B 腎臟排鹽）。
-- 湖水、池水跟溪水同一個節點，也同一個數字【假設：靜水對流水的比值查無】。
island_body.WATER = {
	stream = { zh = "溪水", ill_per_l = 0.003 },
	well = { zh = "井水", ill_per_l = 0.0003 },
	boiled = { zh = "燒開過的水", ill_per_l = 0 },
	nut = { zh = "椰子水", ill_per_l = 0 },
	sea = { zh = "海水", ill_per_l = 0, net_loss_per_l = 1.0 },
}
-- 固定種子亂數（SPEC §7）：第幾次擲骰放在第二個參數，身體編號放第一個。
-- 兩個數不可以先乘起來再塞進同一個參數——island_clock.rand 內部會再乘一個大質數，
-- 參數一大就超出 double 能精確表示的範圍，擲出來的數不再均勻（實測平均變成 0.34）
local RAND_DRAW = 2      -- 一次曝露用掉兩個連號：擲中沒有、潛伏多久
local RAW_EPS = 1e-9     -- 公升；一口一口加起來的一公升差在浮點零頭，不能因此少擲一次

function island_body.new(weight_kg, age_years, rid)
	local cap = weight_kg * CFG.reserve_max_per_kg
	return {
		weight = weight_kg,
		age = age_years,
		water_deficit = 0,        -- 公升
		reserve = cap * 0.8,      -- kcal
		cap = cap,
		pathogen = 0,
		incubate_h = 0,           -- 已經染上、還沒發病：還剩幾個小時（0＝沒在潛伏）
		sick_h = 0,               -- 這場病還要拖幾個小時（免疫撐得住才倒數）
		rid = rid or 0,           -- 這個人的亂數編號（同一個人每次擲骰都不一樣，SPEC §7）
		draws = 0,                -- 擲過幾次骰
		raw_l = 0,                -- 上次擲骰之後又喝了多少生水（公升，不滿 1；滿一公升擲一次）
		raw_p = 0,                -- 那些生水加起來的發病機率（每一口的公升數 × 水源的每公升機率）
		fatigue = 0.3,            -- 0..1
		sleep_pressure = 0.3,     -- 疲勞裡只有睡覺消得掉的那一部分（≤ fatigue）
		wet = 0,                  -- 0..1，身上有多濕
		chill = 0,                -- 核心體溫比 37°C 低幾度
		tox_gut = 0,              -- 肚子裡還沒吸收的毒（致死量的幾倍）
		tox = 0,                  -- 身體裡的毒（致死量的幾倍）
		cold = 0,                 -- 此刻比下臨界溫度冷幾度（感覺用）
		burn = 0,                 -- 燒傷占全身皮膚的幾成
		heat = nil,               -- 此刻火焰有多近："flame"＝人在火裡、"near"＝就在旁邊（感覺用）
		-- 額外的消耗（懷孕、餵奶；SPEC §4.7）：每天多燒幾大卡、多要幾公升水
		extra_kcal_day = 0,
		extra_water_l_day = 0,
		-- 還沒長大的孩子另有四個係數（kcal_factor、water_factor、fatigue_factor、ability），
		-- 由 island_body.grow 照年紀設；大人沒有這四欄＝1
		alive = true,
	}
end

-- 身體是整份存檔、整份讀回來的（island_actors.record），所以讀檔讀到的可能是
-- 2027-01-01 改成機率模型之前的身體，沒有腸胃病那幾個欄位：用到之前先補上預設值
local function fill(b)
	b.incubate_h, b.sick_h = b.incubate_h or 0, b.sick_h or 0
	b.rid, b.draws = b.rid or 0, b.draws or 0
	b.raw_l, b.raw_p = b.raw_l or 0, b.raw_p or 0
end

local function immunity(b)
	local food_f = math.min(1, math.max(0.2, b.reserve / (b.cap * 0.5)))
	local rest_f = 1 - 0.4 * b.fatigue
	return food_f * rest_f
end

-- 勞動強度（SPEC §4.1「勞動強度」表）：每個動作是哪一級寫在動作那邊的資料（island_actors.EFFORT），
-- 這裡只認級別，不看是什麼動作。
--   par＝代謝倍數（基礎代謝的幾倍；FAO/WHO/UNU 2004 與 Vaz et al. 2005 用的就是這個單位 PAR，
--        跟 bmr_kcal_per_kg 直接相乘，不必換算 MET）
--   fatigue_h＝疲勞每模擬小時的變化（0..1 的量沒有文獻單位，全部【假設】）
--   heat_c＝活動產熱把下臨界溫度抵掉幾度（°C）【假設】
--   sweat_l_day＝出汗多要的水（公升／日，60 kg；做這一級的時候照比例算）【假設，沿用 Rust 版】
--   asleep＝睡著了：睡眠壓力跟著消、越亮消得越慢
local EFFORT = {
	-- 睡覺：PAR 1.0（FAO/WHO/UNU 2004 表 5.1；Garby 1987 量到 0.94–0.97）
	sleep = { par = 1.0, fatigue_h = -0.10, heat_c = -1, sweat_l_day = 0, asleep = true },
	-- 坐著歇：PAR 1.2（Vaz 2005 各研究「坐著休息／靜坐」1.05–1.46，取 Dufour 1984 的 1.2）
	-- 會消掉勞動累出來的疲勞，但消不掉睡眠壓力（見 tick），所以不能拿歇著代替睡
	rest = { par = 1.2, fatigue_h = -0.05, heat_c = 0, sweat_l_day = 0 },
	-- 站著不做事（張望、說話、等大腦回覆想事情）：PAR 1.4（Vaz 2005「站著」1.23–1.74；
	-- FAO 2004 表 5.1「輕度休閒：看電視、聊天」1.4）
	still = { par = 1.4, fatigue_h = 0.02, heat_c = 0, sweat_l_day = 0 },
	-- 輕活（煮飯、生火、坐著做手工、拿東西遞東西）：PAR 2.1（FAO 2004 表 5.1「煮飯」2.1；
	-- 「站著、拿輕的東西」2.2）
	light = { par = 2.1, fatigue_h = 0.025, heat_c = 3, sweat_l_day = 0 },
	-- 中等（走路、播種、收成、採集、捕魚、建造）：PAR 3.5（FAO 2004 表 5.1「不負重走路」3.2、
	-- 「非機械化農活：播種、除草、採集」4.1；Vaz 2005 播種 2.6–4.3、收成 2.8–4.4）
	moderate = { par = 3.5, fatigue_h = 0.05, heat_c = 6, sweat_l_day = 1.0 },
	-- 重活（砍樹、挖土、翻土、追獵、游泳）：PAR 6.0（Vaz 2005 挖土 5.7–6.25、劈柴 4.9–6.45、
	-- 伐大樹 7.3–8.0、鋤地 4.6–4.8；游泳的文獻值更高，見 island_actors.EFFORT.swim）
	heavy = { par = 6.0, fatigue_h = 0.08, heat_c = 9, sweat_l_day = 1.0 },
}
island_body.EFFORT = EFFORT
-- 醒著一律累積睡眠壓力（每個人都需要睡，SPEC §4.1）：不管做什麼都照「站著不做事」的速率漲，
-- 只有睡覺消得掉（Borbély 1982 雙歷程模型的 Process S：醒著就漲、睡著才降）。
-- 疲勞＝睡眠壓力＋勞動累出來的；歇著只消後者，降到睡眠壓力為止。
-- 16h 站著不做事約 +0.32、一夜 8h 全黑睡約 -0.8 → 正常作息可持平，熬夜必然垮
local SLEEP_PRESSURE_H = EFFORT.still.fatigue_h
-- 越暗越好睡（SPEC §4.1）；light＝人躺的地方的亮度 0..1
local SLEEP_LIGHT_SLOW = 0.3  -- 全亮時睏意消得慢幾成【假設】
local SLEEP_WAKE_BRIGHT = 0.5 -- 全亮時睏意剩多少就醒（全黑＝0，睡到飽）【假設】

-- 這麼亮的地方，睏意降到多少就會醒；躺下時已經低於它就睡不著
function island_body.sleep_wake_at(light)
	return SLEEP_WAKE_BRIGHT * light
end

-- 靜止、沒風時的下臨界溫度（°C）：wet＝身上多濕 0..1；clo_extra＝開局那身以外多穿的衣服（clo）
function island_body.lct_still(wet, clo_extra)
	local clo = CFG.base_clothes.clo + (clo_extra or 0)
	return CFG.lct_naked_c - CFG.c_per_clo * clo * (1 - (wet or 0))
end

-- 寒冷：濕＋風＋低溫把「下臨界溫度」墊高；比它冷就得發抖（燒熱量），
-- 發抖補不上的部分讓核心體溫往下掉。env＝{temp, rain, wind, fire, in_water, bed_c}
-- bed_c＝睡的地方墊著東西讓人暖幾度（草蓆、床的資料 _bed.warm_c，SPEC §4.1）；只有躺著睡的時候算
local function cold_step(b, activity, h, env)
	local soaking = (env.rain or 0) > 0 or env.in_water
	if soaking then
		b.wet = math.min(1, b.wet + h / CFG.soak_hours)
	else
		b.wet = math.max(0, b.wet - h / (env.fire and CFG.dry_hours_fire or CFG.dry_hours))
	end
	local lct = island_body.lct_still(b.wet, env.clo_extra)
		+ math.min(CFG.wind_c_max, (env.wind or 0) * CFG.wind_c_per_ms)
		- EFFORT[activity].heat_c
		- (EFFORT[activity].asleep and (env.bed_c or 0) or 0)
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

-- 推進 sim_hours 模擬小時；activity＝勞動強度的級別（EFFORT 的鍵）；
-- env＝身邊的環境（沒給＝不算寒冷）；回傳死因或 nil
function island_body.tick(b, activity, sim_hours, env)
	if not b.alive then
		return nil
	end
	local eff = EFFORT[activity] or error("沒有這一級勞動強度：" .. tostring(activity))
	fill(b)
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

	local need_l = CFG.water_l_day * size * (b.water_factor or 1) -- 孩子每公斤要的水比大人多（SPEC §4.7 成長）
	need_l = need_l + eff.sweat_l_day * size
	if island_body.sick(b) then
		need_l = need_l + CFG.sick_water_l_day * size -- 病中失水（腹瀉）
	end
	if burnt >= CFG.burn_fluid_from then
		need_l = need_l + CFG.burn_water_l_day * burnt * size -- 大片燒傷從傷口失水
	end
	-- 中毒：吸收、排掉；發作時上吐下瀉多失水（舊存檔沒有這兩欄＝0）
	local gut, tox = b.tox_gut or 0, b.tox or 0
	if gut > 0 or tox > 0 then
		local moved = gut * (1 - math.exp(-h / CFG.toxin_absorb_h))
		b.tox_gut = gut - moved
		b.tox = (tox + moved) * 0.5 ^ (h / CFG.toxin_half_life_h)
		if b.tox < 0.001 and b.tox_gut < 0.001 then
			b.tox, b.tox_gut = 0, 0
		end
		if b.tox > CFG.toxin_sick * CFG.toxin_peak then
			need_l = need_l + CFG.toxin_water_l_day * size
		end
	end
	need_l = need_l + (b.extra_water_l_day or 0)
	b.water_deficit = b.water_deficit + need_l * h / 24

	local burn = CFG.bmr_kcal_per_kg * b.weight * (b.kcal_factor or 1) * (eff.par + shiver)
	if island_body.sick(b) then
		burn = burn * CFG.fever_burn -- 發燒
	end
	burn = burn + (b.extra_kcal_day or 0)
	b.reserve = b.reserve - burn * h / 24

	-- 潛伏期滿＝發病：載量跨過發病線，病程的長短在發病那一刻抽出來
	if b.incubate_h > 0 then
		b.incubate_h = b.incubate_h - h
		if b.incubate_h <= 0 then
			b.incubate_h = 0
			b.pathogen = CFG.onset_load
			b.draws = b.draws + 1
			local lo, hi = CFG.course_h[1], CFG.course_h[2]
			b.sick_h = lo + (hi - lo) * island_clock.rand(b.rid, b.draws * RAND_DRAW)
		end
	elseif b.pathogen > 0 then
		-- 免疫撐得住（吃得飽、睡得夠）：病程倒數完就好了（SPEC §4.1 狀態互相影響）
		local short = CFG.immunity_hold - immunity(b)
		if short <= 0 then
			b.sick_h = (b.sick_h or 0) - h
			if b.sick_h <= 0 then
				b.pathogen, b.sick_h = 0, 0
			else -- 病中免疫回來了：先把惡化掉的載量壓回發病線
				b.pathogen = math.max(CFG.onset_load, b.pathogen - CFG.worsen_load_day * h / 24)
			end
		else
			-- 餓到虛弱、累垮的人收不住：載量一路往致死線爬，病程不倒數
			b.pathogen = b.pathogen + CFG.worsen_load_day * (short / CFG.immunity_hold) * h / 24
		end
	end

	-- 這一欄之前的存檔沒有：當作累的全是睡眠壓力（歇著消不掉，睡一覺就對上了）。
	-- 睡眠壓力是疲勞的一部分，不會比疲勞大
	b.sleep_pressure = math.min(b.sleep_pressure or b.fatigue, b.fatigue)
	local df = eff.fatigue_h
	if eff.asleep then
		if env and env.light then
			df = df * (1 - SLEEP_LIGHT_SLOW * env.light) -- 越亮睡得越淺（SPEC §4.1）
		end
		b.fatigue = math.max(0, b.fatigue + df * h)
	else
		-- 孩子醒著累得快（SPEC §4.7 成長）：睡眠壓力、做事累出來的都乘那個歲數的係數
		local kid = b.fatigue_factor or 1
		b.sleep_pressure = b.sleep_pressure + SLEEP_PRESSURE_H * kid * h
		if df > 0 then
			df = df * kid
		end
		if df < 0 then
			-- 歇著：勞動累出來的消得掉，消到只剩睡眠壓力為止（那一部分照樣在漲）
			b.fatigue = math.max(b.sleep_pressure, b.fatigue + df * h)
		else
			b.fatigue = b.fatigue + df * h
		end
	end
	b.fatigue = math.min(1, b.fatigue)
	b.sleep_pressure = math.min(b.sleep_pressure, b.fatigue)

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
	if (b.tox or 0) >= CFG.toxin_peak then
		b.alive = false
		return "中毒"
	end
	-- 傷口：流血、凝血、癒合（injury.lua）；失血過多回傳「失血」
	return island_body.injury_step(b, h)
end

-- 正在發病（SPEC §4.1；感覺、外觀、病中失水、發熱共用這一條線）
function island_body.sick(b)
	return b.pathogen >= CFG.sick_load
end

-- 擲一次骰：p＝這一口水（或這一份生食）讓人染上腸胃病的機率。
-- 已經在發病或在潛伏期的不重複染（一次病就是一次病）。固定種子亂數，與呼叫順序無關（SPEC §7）。
-- 回傳這一次有沒有染上
function island_body.expose(b, p)
	fill(b)
	if (p or 0) <= 0 or b.incubate_h > 0 or island_body.sick(b) then
		return false
	end
	b.draws = b.draws + 1
	local n = b.draws * RAND_DRAW
	if island_clock.rand(b.rid, n) >= p then
		return false
	end
	local lo, hi = CFG.incubate_h[1], CFG.incubate_h[2]
	b.incubate_h = lo + (hi - lo) * island_clock.rand(b.rid, n + 1)
	return true
end

-- 喝水：litres 公升，source＝水源（island_body.WATER 的一列；不給＝生的地表水）。
-- 海水喝了反而淨失水（腎臟排鹽，SPEC 附錄 B；鎂／硫酸鹽致瀉的那一份算在這個淨失水裡【假設】）
function island_body.drink(b, litres, source)
	local w = island_body.WATER[source or "stream"]
	if w.net_loss_per_l then
		b.water_deficit = b.water_deficit + litres * w.net_loss_per_l
		return
	end
	b.water_deficit = math.max(0, b.water_deficit - litres)
	if w.ill_per_l <= 0 then
		return
	end
	-- 每喝滿一公升生水擲一次骰（SPEC §4.1），跟這一公升分幾口喝下去無關：
	-- 喝水是花時間、一口一口進身體的（§4.3），照口數擲會變成一公升擲上百次。
	-- 還沒湊滿一公升的零頭記在身上，下次喝生水接著算；溪水、井水混著喝，那一公升的機率照各占多少加權
	fill(b)
	b.raw_l = b.raw_l + litres
	b.raw_p = b.raw_p + litres * w.ill_per_l
	while b.raw_l >= 1 - RAW_EPS do
		local p = b.raw_p / b.raw_l -- 這一公升的發病機率
		b.raw_l = math.max(0, b.raw_l - 1)
		b.raw_p = b.raw_l > 0 and math.max(0, b.raw_p - p) or 0
		island_body.expose(b, p)
	end
end

-- 吃：kcal 熱量；ill_p＝這一份讓人發病的機率（生食高，見 island_items.FOOD）
-- toxin_units：這一口有毒的東西是幾顆（沒毒＝不給）；體重越輕，同樣幾顆越接近致死量
function island_body.eat(b, kcal, ill_p, toxin_units)
	b.reserve = math.min(b.cap, b.reserve + kcal)
	island_body.expose(b, ill_p)
	if toxin_units then
		b.tox_gut = (b.tox_gut or 0) + toxin_units / (CFG.toxin_lethal_units_per_kg * b.weight)
	end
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
		out[#out + 1] = word .. "（" .. island_core.of_ten(n) .. "）"
	end
	local th = b.water_deficit / (b.weight * 0.02)
	add(th > 2.0 and "渴得頭昏" or th > 1.2 and "很渴" or th > island_body.NOT_THIRSTY and "有點渴" or "不渴", score(th, THIRST_PTS))
	local hu = 1 - b.reserve / b.cap
	add(hu > 0.7 and "餓得發慌" or hu > 0.45 and "肚子餓了" or "不太餓", score(hu, HUNGER_PTS))
	add(b.fatigue > 0.9 and "睏得快睜不開眼" or b.fatigue > 0.75 and "非常疲倦"
		or b.fatigue > 0.5 and "有些累" or "不累", score(b.fatigue, FATIGUE_PTS))
	if island_body.sick(b) then
		add("身體發熱、肚子絞痛", score(b.pathogen, { { CFG.sick_load, 5 }, { CFG.pathogen_death_load, 10 } }))
	end
	local tox = (b.tox or 0) / CFG.toxin_peak
	if tox > CFG.toxin_weak then
		add("噁心想吐、肚子痛，手腳發麻沒有力氣", score(tox, { { CFG.toxin_weak, 7 }, { 1, 10 } }))
	elseif tox > CFG.toxin_sick then
		add("噁心想吐、肚子痛", score(tox, { { CFG.toxin_sick, 4 }, { CFG.toxin_weak, 7 } }))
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
	-- 傷：哪裡痛、有沒有在流血、失血的感覺（injury.lua）
	for _, f in ipairs(island_body.injury_feelings(b, score)) do
		if f[2] then
			add(f[1], f[2])
		else
			out[#out + 1] = f[1]
		end
	end
	-- 火與燒傷（燒傷是全身幾成，不是一處一處的傷口；跟上面的傷同一欄講）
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
	{ function(b) return island_body.sick(b) or (b.tox or 0) > CFG.toxin_sick * CFG.toxin_peak end, "生病了", nil },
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
	-- 傷：活人「受了傷、在流血」；遺體上看得出是哪一類的傷、流了多少血（SPEC §4.1 死後）
	for _, word in ipairs(island_body.injury_looks(b, dead)) do
		out[#out + 1] = word
	end
	return #out > 0 and table.concat(out, "、") or nil
end

function island_body.thirst_level(b)
	return b.water_deficit / (b.weight * 0.02)
end

function island_body.hunger_level(b)
	return 1 - b.reserve / b.cap
end

-- 體力係數：疲勞拖慢走路與工時（0.4 以下不扣，累到頂剩一半）；痛和失血再往下扣（injury.lua）
-- 還沒長大的孩子再乘上那個歲數的快慢（SPEC §4.7 成長）
function island_body.stamina_factor(b)
	local f = (1 - 0.5 * math.max(0, b.fatigue - 0.4) / 0.6) * island_body.injury_factor(b) * (b.ability or 1)
	return (b.tox or 0) > CFG.toxin_weak * CFG.toxin_peak and f * CFG.toxin_weak_stamina or f -- 中毒發麻無力
end

dofile(core.get_modpath("island_body") .. "/injury.lua")
dofile(core.get_modpath("island_body") .. "/growth.lua")
