-- 清單定案（2027-01-01）新增的物種（SPEC §3.6、附錄 C「清單定案新增的物種」）。
-- 欄位跟 init.lua 的物種表完全一樣，init.lua 把兩份併成一張表；分檔只因為那張表已經很長。
-- 數字的出處在 SPEC 附錄 C；【假設】＝查無文獻。單位：公尺、模擬秒、公斤、天。
--
-- 這一批多出來的欄位（都是資料，行為在 behavior.lua 的通用迴圈裡）：
--   life.feed = "none"：吃什麼還沒有由世界結算（牠真正的食物——果實、螞蟻、鼠——世界裡還沒有或不會再生），
--     身體狀況不會因為沒得吃往下掉【假設，二期補】。沒寫＝吃草（跟鹿一樣）。
--   life.rest_days：生過之後幾天內不會再懷（帶幼獸的期間）。
--   spots：開局放在哪幾個固定的點 { x, z, sex }（沒寫＝照 band 散佈）。
--   attack：會傷人。surprise_m 人出現在幾公尺內就撲上來；cub_guard_m 帶著幼獸的母獸的這個距離；
--     cub_days 幼獸幾天大以前算「帶著」；speed 撲過來的速度；reach_m 搆得到的距離；every_s 隔幾秒抓咬一下；
--     blood_l 一下讓人流多少血（公升；換成受傷模型的一個割傷，island_actors.struck_by_animal）；bout_s 一陣最多打多久；break_m 人離開多遠就不追；
--     leave_s 打完一陣之後多久內不再撲人（照平常的規則走開）。
--   curl：受驚就蜷起來不動。dist_m 人走到幾公尺內；hold_s 人走了之後多久才鬆開。look.pose＝蜷起來的模型。
--   bond：跟著帶牠來的那一船的人。see_m 幾公尺內有自家人就跟；near_m 離人超過這個距離就靠過去；
--     speed 跟上去的速度；stranger_m 別船的人或會傷人的野獸走到幾公尺內就吠；hear_m 幾公尺內的人聽得到。
--   hunt：會抓別的動物吃。prey 物種 → 一隻抵幾公斤食物；see_m 幾公尺內看得到；reach_m 搆得到；speed 撲的速度。
--   diag_shift：沿溪散佈的點往下游挪幾公尺（公尺；不寫會跟溪魚疊在同一點）。
--   season_doy：一年裡只有這段日子在（洄游）；其餘時間看不到。
--   kg：沒有一生（life）的外觀級動物的體重（公斤；受傷模型用）【假設：概略值，沒有逐一查；野蜂是一隻的重量】。
--   state_zh：快照裡「一隻某某」後面接的狀態（只述事實）。

-- 臺灣黑熊的五個點（SPEC §3.6）：四隻在正東西南北的稜線上、離島心 110 公尺（近山頂的樹林；
-- 四艘船各在一個方向，距離相同），第五隻放不進四重對稱，放在島心旁的火口緣上【假設】
local BEAR_RING_M = 110
local BEAR_RIM_M = 48

return {
	-- ---------------------------------------------------------------- 島上野生
	-- 臺灣黑熊（Ken 指定：五隻、近山頂的樹林、會繁殖、會攻擊人）。平常避開人：玉山一帶近 200 次人熊相遇，
	-- 熊發現人之後 64% 離開、13% 威嚇，接近或追趕人都發生在 20 公尺內（黃美秀 2010）
	bear = { zh = "黑熊", guide = "住在近山頂的樹林裡，各過各的，不成群",
		look = { f = "bear" }, -- 公母外形一樣，公的比較大（照體重放大）
		medium = "ground", active = "day", -- 白天活動的比例 54–57%（Hwang & Garshelis 2006）；晨昏與夜間的活動沒做
		body_h = 0.75,
		wander = 1.0, flee_dist = 15, flee_speed = 6.0, sprint = 20, -- 都是【假設】
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		drops = { ["island_items:bear_meat_raw"] = 62 }, -- 70 公斤 × 可食 40%【假設】÷ 0.45
		life = {
			feed = "none",                -- 食性：植物 53%、動物 40%（蜂巢最多），秋冬靠殼斗科堅果（黃美秀 2010）——世界裡還沒有
			adult_kg = { f = 70, m = 110 }, -- ADW：母 65–90、公 110–150，取下段【假設】；大雪山 2023 年 2 母 2 公 58–85
			fawn_kg = 0.26,               -- 初生 8–10.5 盎司（ADW）
			intake_frac = 0.03,           -- 每天食量查無【假設】；feed = "none" 時用不到
			maturity_days = 1460,         -- 母熊 4–5 歲首次生育（臺灣黑熊保育協會）
			gestation_days = 210,         -- 6–8 個月，含延遲著床（同上）
			mating_doy = { 154, 243 },    -- 6–8 月交配，12 月到隔年 2 月生產
			litter = 2,                   -- 1–3 隻，通常 2 隻（ADW）
			conceive_per_day = 0.03,      -- 【假設】
			mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設，同梅花鹿】
			rest_days = 365,              -- 至多每兩年一胎：生完隔年夏天不懷，再下一個夏天才懷
			max_age_days = 25 * 365,      -- 野外最高 25 年（ADW）
			starve_days = 60, recover_days = 30, move_below_frac = 0.3, -- 【假設】；feed = "none" 時用不到
		},
		-- 什麼時候傷人（出處見 SPEC 附錄 C）：近距離突然遭遇、帶小熊的母熊、被打傷。日本月輪熊多半一擊就走。
		-- 距離、速度、一下流多少血都是【假設】；小熊跟母熊約一年半（日本環境省）
		attack = { surprise_m = 5, cub_guard_m = 10, cub_days = 540, speed = 8.0, reach_m = 1.5, every_s = 3,
			blood_l = 0.3, bout_s = 6, break_m = 25, leave_s = 600 },
		state_zh = { fight = "，正撲向人" },
		count = 5, ground = { grass = true, grass_dark = true, stone = true, gravel = true },
		spots = {
			{ x = BEAR_RING_M, z = 0, sex = "f" }, { x = 0, z = BEAR_RING_M, sex = "m" },
			{ x = -BEAR_RING_M, z = 0, sex = "f" }, { x = 0, z = -BEAR_RING_M, sex = "m" },
			{ x = BEAR_RIM_M, z = BEAR_RIM_M, sex = "f" },
		} },
	-- 石虎：數字多半出自裴家騏、陳美汀 2014（苗栗）與 ADW
	leopardcat = { zh = "石虎", guide = "住在林子裡，獨來獨往",
		look = { f = "leopard_cat" }, -- 公母外觀相同（ADW）
		medium = "ground", active = "night", -- 主要夜間和晨昏
		body_h = 0.4,
		wander = 1.0, flee_dist = 15, flee_speed = 5.0, sprint = 8, -- 都是【假設】
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		life = {
			feed = "none",                -- 食性：鼠約四成、其他小獸近兩成、鳥近三成——只做了抓鼠和雞（下面 hunt）
			adult_kg = { f = 3.5, m = 4.5 }, -- 3–6 公斤、沒分公母 → 分成 3.5／4.5【假設】
			fawn_kg = 0.1,                -- 初生 75–120 公克
			intake_frac = 0.06,           -- 每天食量查無【假設】
			maturity_days = 548,          -- 平均 18 個月
			gestation_days = 66,          -- 60–72 天
			mating_doy = { 1, 365 },      -- 臺灣的繁殖季查無；東南亞全年【假設：照東南亞】
			litter = 2,                   -- 1–4 隻、平均 2.5
			conceive_per_day = 0.02,      -- 【假設】
			mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設】
			rest_days = 300,              -- 可每年繁殖 → 一年一胎【假設】
			max_age_days = 13 * 365,      -- 野外平均約 4 年；圈養最高 13–20 年，取 13【假設】
			starve_days = 20, recover_days = 15, move_below_frac = 0.3, -- 【假設】；用不到
		},
		-- 會抓雞：苗栗 25 戶受害養雞戶，偏好 0.6–1.8 公斤的家禽。距離、速度【假設】；老鼠一隻 0.1 公斤【假設】
		hunt = { prey = { rat = 0.1, chicken = 1.5 }, see_m = 10, reach_m = 1, speed = 4.0 },
		count = 2, band = { 150, 280 }, ground = { grass_dark = true, grass = true } }, -- 兩隻【假設：雌的活動範圍約 2 平方公里，這座島養不起一個族群】
	-- 臺灣穿山甲：臺北動物園 2017、2021 年報告；Sun 等 2019（臺東）
	pangolin = { zh = "穿山甲", guide = "住在林子裡的土洞，獨來獨往；走得慢",
		look = { f = "pangolin", pose = "pangolin_ball" },
		medium = "ground", active = "night", -- 地棲、夜行
		body_h = 0.25,
		wander = 0.4, flee_dist = 0, flee_speed = 0, -- 走路速度查無，只有「行動緩慢」【假設】
		life = {
			feed = "none",                -- 吃螞蟻、白蟻——世界裡還沒有
			adult_kg = { f = 4.5, m = 5.5 }, -- 母約 4–5、公約 5–6 公斤
			fawn_kg = 0.09,               -- 約 93 公克（維基百科引 National Geographic）
			intake_frac = 0.04,           -- 每天食蟻量查無【假設】；用不到
			maturity_days = 438,          -- 母 1.2 歲可受孕
			gestation_days = 195,         -- 6–7 個月（臺北動物園 2021 更正舊的 315 天）
			mating_doy = { 1, 365 },      -- 臺灣的繁殖季查無【假設：全年】
			litter = 1,
			conceive_per_day = 0.01,      -- 【假設】
			mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設】
			rest_days = 180,              -- 一年一胎、育幼約半年
			max_age_days = 15 * 365,      -- 野外壽命查無【假設】
			starve_days = 30, recover_days = 20, move_below_frac = 0.3, -- 【假設】；用不到
		},
		curl = { dist_m = 6, hold_s = 120 }, -- 遇危險縮成一球；幾公尺、多久才鬆開【假設】
		state_zh = { curled = "，蜷成一團" },
		count = 4, band = { 120, 280 }, ground = { grass_dark = true, grass = true } }, -- 臺東 12.8 隻／平方公里 × 島上密林約 0.26 平方公里 ≈ 3.4
	-- 臺灣野兔：維基百科（華南兔整種的數字）；臺灣亞種的多半查無
	hare = { zh = "野兔", guide = "吃草，也吃田裡的作物；白天躲在草叢裡",
		look = { f = "hare" },
		medium = "ground", active = "night", -- 夜行，傍晚到清晨覓食
		body_h = 0.25,
		wander = 1.0, flee_dist = 12, flee_speed = 6.0, sprint = 8, -- 都是【假設】
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		drops = { ["island_items:hare_meat_raw"] = 2 }, -- 1.5 公斤 × 可食 50%【假設】÷ 0.45
		life = {
			adult_kg = { f = 1.5, m = 1.5 }, -- 1.03–1.94 公斤
			fawn_kg = 0.1,                -- 【假設】
			intake_frac = 0.05,           -- 【假設】
			maturity_days = 240,          -- 查無【假設】
			gestation_days = 42,          -- 查無【假設：兔屬大約六週】
			mating_doy = { 93, 243 },     -- 繁殖季 4–8 月（英文維基；中文維基寫四季都生）
			litter = 3,                   -- 通常 3 隻
			conceive_per_day = 0.01,      -- 【假設】
			mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設】
			rest_days = 60,               -- 【假設】
			max_age_days = 6 * 365,       -- 查無【假設】
			starve_days = 15, recover_days = 10, move_below_frac = 0.3, -- 【假設】
		},
		count = 6, band = { 250, 420 }, ground = { grass = true, grass_dark = true } }, -- 六隻【假設：密度查無】
	-- 以下外觀級（SPEC §0.2）：在那裡、看得到、會躲人，沒有一生
	myna = { look = { all = "myna", rest = "myna_perch" }, zh = "八哥", kg = 0.1, medium = "air", active = "day",
		body_h = 0.3,
		wander = 3.0, flee_dist = 6, flee_speed = 5.0,
		count = 8, band = { 280, 440 }, ground = { grass = true, grass_dark = true, sand = true } },
	frog = { look = { all = "frog" }, zh = "蛙", kg = 0.03, medium = "ground", active = "night",
		body_h = 0.1,
		wander = 0.4, flee_dist = 2, flee_speed = 1.5,
		count = 8, diag = true, diag_shift = 17, ground = { grass = true, grass_dark = true, gravel = true } },
	bee = { look = { all = "bee" }, zh = "野蜂", kg = 0.0001, unit = "群", medium = "air", active = "day",
		body_h = 0.3,
		wander = 1.5, flee_dist = 0, flee_speed = 0,
		count = 4, band = { 200, 300 }, ground = { grass = true, grass_dark = true } },
	shorecrab = { look = { all = "shorecrab" }, zh = "螃蟹", kg = 0.1, medium = "ground", active = "always",
		body_h = 0.1,
		wander = 0.5, flee_dist = 3, flee_speed = 1.5,
		count = 12, band = { 470, 498 }, ground = { sand = true, gravel = true } },

	-- ---------------------------------------------------------------- 船上帶來的（count=0：島上原本沒有）
	-- 狗（臺灣犬）：FCI 第 348 號品種標準；繁殖是家犬通用值（ADW）
	dog = { zh = "狗", guide = "不怕人",
		look = { f = "dog" },
		medium = "ground", active = "always", -- 【假設：看守不分日夜】
		body_h = 0.7,
		wander = 1.0, flee_dist = 0, flee_speed = 0,
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		life = {
			feed = "none",                -- 靠人餵、撿剩食——還沒做
			adult_kg = { f = 14, m = 16 }, -- 母 12–16、公 14–18 公斤
			fawn_kg = 0.3,                -- 【假設】
			intake_frac = 0.03,           -- 【假設】；用不到
			maturity_days = 270,          -- 6–12 個月
			gestation_days = 63,
			mating_doy = { 1, 365 },
			litter = 4,                   -- 3–9 隻，取下段【假設：不另算夭折】
			conceive_per_day = 0.01,      -- 【假設】
			mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設，同其他家畜】
			rest_days = 120,              -- 約每六個月可繁殖一次
			max_age_days = 13 * 365,      -- 臺灣犬 10–13 年（中文維基）
			starve_days = 20, recover_days = 15, move_below_frac = 0.3, -- 【假設】；用不到
		},
		-- 獵犬、看守犬（FCI）。距離與速度都是【假設】
		bond = { see_m = 30, near_m = 6, speed = 4.0, stranger_m = 15, hear_m = 40 },
		state_zh = { bark = "，在吠叫" },
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	-- 家貓：ADW
	cat = { zh = "貓", guide = "不怕人",
		look = { f = "cat" },
		medium = "ground", active = "always", -- ADW 寫夜行【假設：日夜都活動】
		body_h = 0.35,
		wander = 0.8, flee_dist = 0, flee_speed = 0,
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		life = {
			feed = "none",                -- 只做了抓鼠（下面 hunt）；抓不到也不會餓
			adult_kg = { f = 4, m = 5 },  -- 4.1–5.4 公斤、公的較大
			fawn_kg = 0.12,               -- 初生 110–125 公克
			intake_frac = 0.04,           -- 一天 200–300 大卡（ADW）÷ 整隻鼠約每公克 1.7 大卡【假設】≈ 0.15 公斤 ≈ 體重 4%
			maturity_days = 180,          -- 母 6 個月
			gestation_days = 64,          -- 60–67 天
			mating_doy = { 1, 365 },      -- 【假設：亞熱帶全年】
			litter = 4,                   -- 平均值查無【假設】
			conceive_per_day = 0.01,      -- 【假設】
			mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設】
			rest_days = 120,              -- 一年幾胎查無【假設】
			max_age_days = 14 * 365,      -- 圈養約 14 年
			starve_days = 15, recover_days = 10, move_below_frac = 0.3, -- 【假設】；用不到
		},
		hunt = { prey = { rat = 0.1 }, see_m = 10, reach_m = 1, speed = 4.0 }, -- 距離、速度、老鼠一隻 0.1 公斤【假設】
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	-- 馬：1700 年運到臺灣的是哪一種查無；體重用蒙古馬，繁殖用家馬通用值（ADW）
	horse = { zh = "馬", unit = "匹", guide = "不怕人；吃草，吃得多",
		look = { f = "horse" },
		medium = "ground", active = "day",
		body_h = 1.65,
		wander = 0.8, flee_dist = 0, flee_speed = 0,
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		drops = { ["island_items:horse_meat_raw"] = 200 }, -- 250 公斤 × 可食 36%【假設】÷ 0.45
		life = {
			adult_kg = { f = 250, m = 270 }, -- 蒙古馬約 227–272 公斤（英文維基）
			fawn_kg = 25,                 -- 【假設：約母馬體重一成】
			intake_frac = 0.02,           -- 食量查無【假設】
			maturity_days = 1095,         -- 母馬平均 36 個月
			gestation_days = 335,         -- 平均 335 天
			mating_doy = { 1, 365 },      -- 【假設：亞熱帶全年】
			litter = 1,
			conceive_per_day = 0.004,     -- 【假設，同水牛】
			mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設】
			max_age_days = 25 * 365,      -- 家馬 25–30 年
			starve_days = 50, recover_days = 30, move_below_frac = 0.3, -- 【假設】
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	-- 黃牛：臺灣黃牛專屬的數字全部查無；繁殖用家牛通用值（ADW），體重是【假設】
	cattle = { zh = "黃牛", unit = "頭", guide = "不怕人；吃草，吃得多",
		look = { f = "cattle_cow", m = "cattle_bull" }, -- 公牛有肩峰和頸下的垂皮；小牛用母牛的模型縮小
		medium = "ground", active = "day",
		body_h = 1.2,
		wander = 0.6, flee_dist = 0, flee_speed = 0,
		hide = true, -- 有皮可剝（大小看死的時候多重，island_items.HIDES；太輕的剝不成一張）【假設：有毛皮的獸都算，沒有逐種查】
		drops = { ["island_items:beef_raw"] = 205 }, -- 280 公斤 × 可食 33%【假設，同水牛】÷ 0.45
		life = {
			adult_kg = { f = 280, m = 400 }, -- 【假設：我記得的數字，沒查到出處】
			fawn_kg = 20,                 -- 【假設】
			intake_frac = 0.022,          -- 【假設，同水牛】
			maturity_days = 548,          -- 母牛平均 548 天
			gestation_days = 277,         -- 平均 277 天
			mating_doy = { 1, 365 },
			litter = 1,
			conceive_per_day = 0.004,     -- 【假設，同水牛】
			mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3, -- 【假設】
			max_age_days = 20 * 365,      -- 可超過 20 年
			starve_days = 50, recover_days = 30, move_below_frac = 0.3, -- 【假設】
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },

	-- ---------------------------------------------------------------- 水裡的（外觀級：在那裡、看得到，還捕不到）
	turtle = { look = { all = "turtle" }, zh = "海龜", kg = 100, medium = "water", active = "always",
		body_h = 0.4,
		wander = 0.8, flee_dist = 3, flee_speed = 2.0,
		count = 4, band = { 512, 530 }, water = "island_nodes:sea_water_source" },
	puffer = { look = { all = "puffer" }, zh = "河豚", kg = 0.5, medium = "water", active = "always",
		body_h = 0.2,
		wander = 0.6, flee_dist = 2, flee_speed = 1.5,
		count = 4, band = { 508, 525 }, water = "island_nodes:sea_water_source" },
	squid = { look = { all = "squid" }, zh = "鎖管", kg = 0.1, unit = "群", medium = "water", active = "night",
		body_h = 0.35,
		wander = 1.2, flee_dist = 3, flee_speed = 3.0,
		count = 8, band = { 512, 530 }, water = "island_nodes:sea_water_source" },
	dolphin = { look = { all = "dolphin" }, zh = "海豚", kg = 100, unit = "群", medium = "water", active = "day",
		body_h = 0.8,
		wander = 2.5, flee_dist = 0, flee_speed = 0,
		count = 2, band = { 580, 680 }, water = "island_nodes:sea_water_source" },
	flyingfish = { look = { all = "flyingfish" }, zh = "飛魚", kg = 0.3, unit = "群", medium = "water", active = "always",
		body_h = 0.25,
		wander = 2.0, flee_dist = 3, flee_speed = 4.0,
		season_doy = { 62, 181 }, -- 黑潮每年 3–6 月帶來飛魚（臺灣魚類資料庫、中文維基「飛魚祭」）
		count = 8, band = { 512, 530 }, water = "island_nodes:sea_water_source" },
	eel = { look = { all = "eel" }, zh = "鰻", kg = 1, medium = "water", active = "night",
		body_h = 0.15,
		wander = 0.6, flee_dist = 2, flee_speed = 2.0,
		count = 4, diag = true, diag_shift = 61 },
	shrimp = { look = { all = "shrimp" }, zh = "溪蝦", kg = 0.005, unit = "群", medium = "water", active = "night",
		body_h = 0.1,
		wander = 0.3, flee_dist = 1, flee_speed = 1.0,
		count = 8, diag = true, diag_shift = 89 },
}
