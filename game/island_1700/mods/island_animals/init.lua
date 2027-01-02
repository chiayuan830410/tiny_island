-- island_animals：動物屬於自然，用規則模擬，不呼叫模型（SPEC §3.6、附錄 C）。
-- 物種屬性全部用資料定義（SPECIES 表）；行為只有三種介質（地面／空中／水中）的通用迴圈。
-- 有一生的（SPECIES 裡帶 life 欄位：梅花鹿、山豬、山羌，船上帶來的雞、豬、山羊、水牛）跑
-- life.lua 的「吃→長→生育→餓死／老死」；其餘（鳥、老鼠、蜥蜴、蛇、椰子蟹、狐蝠）是外觀級：移動、警戒、活動時段、浮力。
-- 溪魚、近岸的魚以群為單位、帶著現存量（D33）；草在 grass.lua（D34）。

island_animals = {}
local MP = core.get_modpath("island_animals")
dofile(MP .. "/grass.lua")
dofile(MP .. "/life.lua")
dofile(MP .. "/carcass.lua")

-- kg：沒有一生（life）的外觀級動物的體重（公斤；受傷模型用）【假設：概略值，沒有逐一查】；有一生的照年紀、性別算。
-- 單位：速度 公尺／模擬秒、時間 模擬秒、警戒距離 m（SPEC §5：世界只有一個時鐘）。active：day／night／always。
-- band：出生距島心的半徑範圍（m）；ground：可站立的地表節點。
-- look：長什麼樣子＝用哪個模型（tools/animal_models 產生的 island_<名字>.glb 與 .png）。
--   all＝這種動物不分公母大小都同一個；f／m＝成年母／成年公（沒寫 m＝公母共用 f 的）；
--   young＝幼體專用的模型，用到 young_days 天大（沒寫＝到成年）。沒成年的公的用 f 的模型。
--   rest＝停著不動時換的姿勢（鳥收翅站著、狐蝠倒掛）；在動的時候用 all。
--   在動的時候播哪一段動畫、播多快：模型產生器寫在 model_sizes.lua 的 motion（見下面「動畫」）。
--   走動時身體佔多高（過不過得去、游水吃水多深）＝成體模型的實際高度，不另外寫一個數（SPEC §3.6）。
--   不同物種不共用模型（自動測試會檢查）。
-- tame：養著的牲口（船上帶來的）——不怕人，可以用繩子牽、拴（SPEC §3.6「牽與拴」）。
-- life.fodder：放在地上牠吃得下哪幾類東西（FODDER 表的 kind；沒寫＝只吃草和田裡的作物）。
--   （life.feed = "none" 是另一回事：牠真正的食物世界裡還沒有，不結算吃，見 species_added.lua）
-- life.milk：生過小的之後擠得出奶。l_per_day＝人一天擠得到幾公升（小的吃剩的）；days＝生產後擠得了幾天。
--   出處與【假設】見 SPEC 附錄 C「牲口的奶」
-- 泌乳（life.milk）：l_per_day＝肥的母畜一天擠得到幾公升、days＝生了之後有奶幾天。
-- 【假設】：沼澤型水牛、非乳用本地山羊的泌乳量與泌乳期 2027-01-01 查無數字，
-- 只有定性的一句「沼澤型水牛主要役用，只有少量的奶」（Singh & Barwal 2010）。取小的數
local BUFFALO_MILK = { l_per_day = 2, days = 240 }
local GOAT_MILK = { l_per_day = 0.5, days = 120 }
local SPECIES = {
	deer = { zh = "梅花鹿", guide = "吃草，也吃田裡的作物；跑得快但沒耐力，追久了會累垮",
		look = { f = "deer_doe", m = "deer_stag" }, -- 公鹿成年才有角；小鹿跟母鹿同樣有白斑，用母鹿的模型縮小
		medium = "ground", active = "day", step = 2.3, -- step：跨得過多高（公尺）；沒寫＝STEP_LOW
		wander = 1.3, flee_dist = 10, flee_speed = 4.2,
		sprint = 6, -- 衝刺體力（秒）：鹿快但沒耐力，人可以把牠追垮（持續狩獵）
		hide = true, -- 有皮可剝（解體時整張剝下來；大小看死的時候多重，island_items.HIDES）
		-- drops＝屍體上的肉（解體才拿得到，SPEC §4.3）
		drops = { ["island_items:venison_raw"] = 50 }, -- 一頭成年母鹿：50 公斤 × 可食 45% ÷ 一塊 0.45 公斤；依體重與肥瘦增減
		-- 一生的參數（SPEC 附錄 C；【假設】＝查無文獻）
		life = {
			adult_kg = { f = 50, m = 75 }, -- 成體重（臺北動物園：母 51.3、公 73.7）
			fawn_kg = 5,              -- 初生重（4.5–7）
			intake_frac = 0.02,       -- 每天吃體重幾成的乾物（北海道梅花鹿 1.5–2.2%）
			maturity_days = 730,      -- 幾天長成、能生育（約 2 歲首胎）
			gestation_days = 225,     -- 懷孕天數（215–235）
			mating_doy = { 244, 334 }, -- 交配季：9–11 月
			conceive_per_day = 0.05,  -- 交配季裡每天懷上的機率【假設】
			mate_range = 300,         -- 公鹿要在幾公尺內（發情期公鹿會四處找母鹿）【假設】
			mate_min_cond = 0.5,      -- 身體狀況幾成以上才懷得上【假設】
			birth_min_cond = 0.3,     -- 臨盆時低於這個就保不住【假設】
			fodder = { roughage = true, vine = true },
			max_age_days = 12 * 365,  -- 野外壽命約 10–12 年（弱出處）
			starve_days = 40,         -- 完全沒得吃，幾天餓死【假設】
			recover_days = 20,        -- 吃飽幾天養回來【假設】
			move_below_frac = 0.3,    -- 腳下的草剩不到幾成就往鄰格搬【假設】
		},
		count = 9, band = { 200, 380 }, ground = { grass = true, grass_dark = true } },
	-- 野生（島上原有）。數字出處見 SPEC 附錄 C；【假設】＝查無文獻
	boar = { zh = "山豬", guide = "吃草，也吃田裡的作物",
		look = { f = "boar_f", m = "boar_m", young = "boar_piglet", young_days = 90 }, -- 小豬的縱條紋約三個月消退（TaiEOL）
		medium = "ground", active = "always",
		wander = 1.1, flee_dist = 10, flee_speed = 4.0, sprint = 9, hide = true,
		drops = { ["island_items:pork_raw"] = 60 }, -- 60 公斤 × 可食 45%【假設】÷ 0.45
		life = {
			adult_kg = { f = 60, m = 90 }, fawn_kg = 0.9, intake_frac = 0.025,
			maturity_days = 334, gestation_days = 115, mating_doy = { 1, 365 }, litter = 3,
			conceive_per_day = 0.004, mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
			fodder = { grain = true, tuber = true, vine = true },
		},
		count = 6, band = { 150, 400 }, ground = { grass = true, grass_dark = true } },
	muntjac = { zh = "山羌", guide = "吃草；個子小，很會躲",
		look = { f = "muntjac_doe", m = "muntjac_buck", young = "muntjac_fawn", young_days = 45 }, -- 初生的斑點約 45 天消失（臺北動物園）
		medium = "ground", active = "night",
		wander = 1.2, flee_dist = 12, flee_speed = 4.0, sprint = 6, hide = true,
		drops = { ["island_items:muntjac_meat_raw"] = 9 }, -- 去內臟重 6.8 公斤 × 0.6 ÷ 0.45＝9.07（四捨五入）
		life = {
			adult_kg = { f = 8, m = 10 }, fawn_kg = 0.6, intake_frac = 0.035,
			maturity_days = 150, gestation_days = 210, mating_doy = { 1, 365 }, litter = 1,
			conceive_per_day = 0.01, mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 30, recover_days = 20, move_below_frac = 0.3,
			fodder = { roughage = true, vine = true },
		},
		count = 8, band = { 120, 380 }, ground = { grass = true, grass_dark = true } },
	-- 家畜家禽（船上帶來的，count=0：島上原本沒有）。不怕人；吃草，也吃田裡的作物
	chicken = { zh = "雞", guide = "母雞會下蛋，掉在牠附近的地上，抱窩孵蛋的那段日子不下；啄食草葉，也吃田裡的作物",
		tame = true,
		look = { f = "hen", m = "rooster" }, -- 小雞的絨羽顏色查無，用母雞的模型縮小
		medium = "ground", active = "day",
		wander = 0.8, flee_dist = 0, flee_speed = 0,
		drops = { ["island_items:chicken_meat_raw"] = 2 }, -- 1.5 公斤 × 可食 50% ÷ 0.45
		life = {
			adult_kg = { f = 1.5, m = 2.5 }, fawn_kg = 0.03, intake_frac = 0.06,
			maturity_days = 153, gestation_days = 21, mating_doy = { 1, 365 }, litter = 4,
			conceive_per_day = 0.005, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 15, recover_days = 10, move_below_frac = 0.3,
			eggs_per_year = 40, -- 傳統放養母雞（FAO：20–60）
			hatch = true, -- 小的是孵出來的：gestation_days＝孵蛋天數、litter＝一窩孵出幾隻（通則講成「孵」不講「懷」）
			fodder = { grain = true },
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	pig = { zh = "豬", guide = "吃草，也吃田裡的作物",
		tame = true,
		look = { f = "pig" }, -- 公母外形差不多，共用
		medium = "ground", active = "day",
		wander = 0.7, flee_dist = 0, flee_speed = 0, hide = true,
		drops = { ["island_items:pork_raw"] = 106 }, -- 95 公斤 × 可食 50% ÷ 0.45＝105.6（四捨五入，跟其他物種同一種取整）
		life = {
			adult_kg = { f = 95, m = 110 }, fawn_kg = 0.9, intake_frac = 0.025,
			maturity_days = 240, gestation_days = 116, mating_doy = { 1, 365 }, litter = 9,
			conceive_per_day = 0.008, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
			fodder = { grain = true, tuber = true, vine = true },
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	goat = { zh = "山羊", guide = "吃草，也吃田裡的作物",
		tame = true,
		look = { f = "goat_nanny", m = "goat_billy", young = "goat_kid" }, -- 小羊沒有角和鬚【假設：長到成年才換】
		medium = "ground", active = "day",
		wander = 0.9, flee_dist = 0, flee_speed = 0, hide = true,
		drops = { ["island_items:goat_meat_raw"] = 25 }, -- 28 公斤 × 可食 40% ÷ 0.45
		life = {
			adult_kg = { f = 28, m = 35 }, fawn_kg = 1.8, intake_frac = 0.03,
			maturity_days = 242, gestation_days = 147, mating_doy = { 1, 365 }, litter = 2,
			conceive_per_day = 0.007, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 12 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
			fodder = { roughage = true, vine = true, tuber = true, grain = true },
			milk = GOAT_MILK,
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	-- draught＝役畜：長成了套得上牛車（SPEC §3.5.4；船上帶來的是馴好的役牛）。看這一欄，不比名字
	buffalo = { zh = "水牛", guide = "吃草，吃得多，也吃田裡的作物；馴好的役牛，長成了的套得上牛車拉車",
		tame = true, draught = true,
		look = { f = "buffalo", young = "buffalo_calf", young_days = 365 }, -- 公母體型無顯著差異，共用；小牛沒有角【假設：滿一歲換】
		medium = "ground", active = "day",
		wander = 0.6, flee_dist = 0, flee_speed = 0, hide = true,
		drops = { ["island_items:beef_raw"] = 375 }, -- 512 公斤 × 可食 33% ÷ 0.45
		life = {
			adult_kg = { f = 512, m = 607 }, fawn_kg = 30, intake_frac = 0.022, -- 成熟體重：農業知識入口網（臺灣水牛）
			maturity_days = 1000, gestation_days = 330, mating_doy = { 1, 365 }, litter = 1,
			conceive_per_day = 0.004, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 20 * 365, starve_days = 50, recover_days = 30, move_below_frac = 0.3,
			fodder = { roughage = true, vine = true, tuber = true, grain = true },
			milk = BUFFALO_MILK,
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	bird = { look = { all = "bird", rest = "bird_perch" }, zh = "鳥", kg = 0.05, medium = "air", active = "day",
		wander = 3.0, flee_dist = 6, flee_speed = 5.0,
		count = 12, band = { 120, 420 }, ground = { grass = true, grass_dark = true, sand = true } },
	rat = { look = { all = "rat" }, zh = "老鼠", kg = 0.2, medium = "ground", active = "always",
		wander = 1.0, flee_dist = 4, flee_speed = 2.4,
		count = 8, band = { 150, 430 }, ground = { grass = true, grass_dark = true, sand = true } },
	lizard = { look = { all = "lizard" }, zh = "蜥蜴", kg = 0.02, medium = "ground", active = "day",
		wander = 0.8, flee_dist = 3, flee_speed = 2.0,
		count = 8, band = { 140, 420 }, ground = { grass = true, grass_dark = true, gravel = true } },
	snake = { look = { all = "snake" }, zh = "蛇", kg = 0.15, medium = "ground", active = "day",
		wander = 0.5, flee_dist = 0, flee_speed = 0, -- 青竹絲不逃，人自己要閃
		count = 4, band = { 180, 350 }, ground = { grass_dark = true } },
	crab = { look = { all = "crab" }, zh = "椰子蟹", kg = 1.5, medium = "ground", active = "night",
		wander = 0.7, flee_dist = 2, flee_speed = 1.2,
		count = 6, band = { 430, 470 }, ground = { sand = true, gravel = true } },
	-- 魚以「群」為單位（SPEC §3.6：小動物以群為單位）：一個實體＝一群，帶著現存量（公斤）。
	-- school.k_kg：這群的環境容量；r_year：族群內稟成長率（logistic）；
	-- q：每小時能撈走現存量的比例（網／魚叉／徒手）。出處與【假設】見 SPEC 附錄 C。
	fish = { zh = "溪魚", guide = "住在溪裡；一群不多，捕了很久才長得回來",
		look = { all = "fish" }, unit = "群", medium = "water", active = "always",
		wander = 1.2, flee_dist = 2, flee_speed = 2.2,
		count = 8, diag = true, -- 出生在對角線溪流的水裡
		school = { k_kg = 5, r_year = 0.2, q = { net = 0.5, spear = 0.15, hand = 0.03 } } },
	seafish = { zh = "魚", guide = "在近岸的淺海裡；捕多了會變少，慢慢才長得回來",
		look = { all = "seafish" }, unit = "群", medium = "water", active = "always",
		wander = 1.2, flee_dist = 2, flee_speed = 2.2,
		count = 24, band = { 508, 525 }, water = "island_nodes:sea_water_source", -- 近岸淺水一圈
		-- 全島近岸約 32 公噸（未開發礁區約 1,000 kg/公頃 × 約 32 公頃）÷ 24 群
		school = { k_kg = 1333, r_year = 0.2, q = { net = 0.0009, spear = 0.0003, hand = 0.00003 } } },
	bat = { look = { all = "bat", rest = "bat_roost" }, zh = "狐蝠", kg = 0.5, medium = "air", active = "night",
		wander = 3.5, flee_dist = 0, flee_speed = 0,
		count = 6, band = { 150, 350 }, ground = { grass_dark = true, grass = true } },
}
-- 清單定案新增的物種（黑熊、石虎、穿山甲、狗、貓……）在另一個檔，併進同一張表
for sp, def in pairs(dofile(MP .. "/species_added.lua")) do
	assert(not SPECIES[sp], "物種重複：" .. sp)
	SPECIES[sp] = def
end

-- 牽與拴（SPEC §3.6）。單位：公尺、公尺／模擬秒
local LEAD_SLACK_M = 2    -- 牽著走：離牽的人這麼遠以內就不用動（繩子是鬆的）
local LEAD_BREAK_M = 10   -- 離得比這遠＝沒跟上（被擋住、人跑掉），繩子脫手
local LEAD_SPEED = 3.0    -- 牽著走時跟得上的速度【假設：不拖慢牽的人；牛實際走得比人慢，沒做】
local TETHER_M = 3        -- 拴著的牲口離拴的地方最遠幾公尺（繩長）【假設】
island_animals.TETHER_M = TETHER_M
local ROPE_ITEM = "island_items:rope" -- 牽、拴用的繩子（物品由 island_items 註冊；這裡只在牲口死掉時把它掉回地上）

local STEP_LOW = 1.1 -- 一般走獸跨得過的高度（公尺）；一格半的竹籬過不去（SPEC §3.6）
-- 閒晃：每隔一陣子決定一次要不要走動，要走就走一小段。
-- 原本「決定的間隔」跟「走多久」是同一個數（真實秒）；世界只有一個時鐘之後兩個分開講：
-- 間隔照原本 1 倍速時的模擬時間（5–14 真實秒 × 72），一段照原本走的距離（5–14 秒 × 速度）。
-- 這樣一頭鹿一天閒晃約 1 公里【假設：梅花鹿日移動距離查無，取公里量級】
local WANDER_EVERY_S = { 360, 1008 } -- 隔多久決定一次（模擬秒，下限與上限）
local WANDER_BOUT_S = { 5, 14 }      -- 一段走多久（模擬秒，下限與上限）
local WANDER_CHANCE = 0.55           -- 決定的時候有幾成會走動【假設】
local FLEE_HOLD_S = 2.5     -- 威脅離開後還繃著多久不閒晃（模擬秒）
local HURT_FLEE_S = 3.0     -- 被打到之後（模擬秒）
local INJURY_TICK_S = 10    -- 受了傷的動物每隔多久結算一次流血與癒合（模擬秒；跟人的身體同一個間隔）
local WIND_BACK_PER_S = 0.3 -- 沒在逃的時候，衝刺體力每模擬秒回多少秒
local SPENT_FACTOR = 0.4    -- 衝刺體力用完後，逃跑速度剩幾成
local LEASH_M = { ground = 40, air = 40, water = 8 } -- 離家多遠就往回走（公尺）；魚困在自己那段水裡
local FLOAT_FRAC = 0.8      -- 走獸游水時身體有幾成在水面下【假設】
local SWIM_SUBSTEP_M = 0.5  -- 魚和鳥每挪這麼遠看一次前面（公尺）

local SIZES = dofile(MP .. "/model_sizes.lua") -- 每個模型的實際大小（公尺），模型產生器寫的

-- 每一種怎麼走（island_move 的參數），從物種資料算出來。
-- 身體佔多高＝成體模型裡最高的那個（公母不同取高的；幼體、停棲的姿勢不算）
local MOVE = {}
for sp, def in pairs(SPECIES) do
	local h = 0
	for _, key in ipairs({ "all", "f", "m" }) do
		local model = def.look[key]
		h = math.max(h, model and SIZES[model].height or 0)
	end
	MOVE[sp] = { climb = def.step or STEP_LOW, height = h, float = h * FLOAT_FRAC }
end
-- 這種動物走動的參數（climb 跨得過多高、height 身體佔多高、float 游水時腳在水面下多深；公尺）
function island_animals.move_of(sp)
	return MOVE[sp]
end

-- 現在幾公斤（有一生的動物；牛拉得動多重看牠的體重，SPEC §3.5.4）
function island_animals.kg_now(le)
	local life = SPECIES[le._sp] and SPECIES[le._sp].life
	return life and island_animals.weight_of(life, le, island_clock.now() / 86400)
end

-- 長成了沒（套車要長成的牛）
function island_animals.is_adult(le)
	local life = SPECIES[le._sp] and SPECIES[le._sp].life
	return life ~= nil and le._born ~= nil and island_clock.now() / 86400 - le._born >= life.maturity_days
end

-- 這種動物跨得過多高（公尺）
function island_animals.climb_of(sp)
	return MOVE[sp] and MOVE[sp].climb
end

-- 牠正往哪邊動（單位向量；沒在動＝nil）。感知快照用
function island_animals.heading(le)
	return le._going
end
island_animals.SPECIES = SPECIES -- 通則（island_guide）從這份資料產生每種動物的說明

-- ------------------------------------------------------------------
-- 外觀：每個個體用哪個模型、多大（只影響畫面與點選，不影響任何規則）
-- ------------------------------------------------------------------
local MIN_BOX_H = 0.1    -- 點選框最矮多高（公尺）：蜥蜴、蛇貼地只有幾公分，再矮準星點不到
local RESIZE_STEP = 0.03 -- 體型變了超過這個比例才重送外觀（省得每小時都送）
island_animals.MODEL_SIZES = SIZES
island_carcass.register(SPECIES, SIZES)

-- 這種動物、這個性別、這個日齡，用哪個模型；第二個回傳值＝那個模型是照成年公還是成年母的大小畫的
-- （tools/animal_models/shapes.py 的約定：只有 m 專用的模型照成年公畫，其餘都照成年母）
function island_animals.look_of(def, sex, age_days)
	local look = def.look
	if look.all then
		return look.all
	end
	local mature = def.life.maturity_days
	if look.young and age_days < (look.young_days or mature) then
		return look.young, "f"
	end
	if sex == "m" and look.m and age_days >= mature then
		return look.m, "m"
	end
	return look.f, "f"
end

-- 一種動物用到的所有模型名稱（排序過）
function island_animals.models_of(sp)
	local seen, out = {}, {}
	for _, key in ipairs({ "all", "rest", "f", "m", "young", "pose" }) do
		local model = SPECIES[sp].look[key]
		if model and not seen[model] then
			seen[model] = true
			out[#out + 1] = model
		end
	end
	table.sort(out)
	return out
end

-- 模型放大 scale 倍之後的外觀屬性。點選框跟著模型走：高＝頭頂，
-- 寬取身寬與身長的平均（引擎的框不跟著轉向，只能是正方形）
local function look_props(model, scale)
	local size = SIZES[model]
	local half = (size.width + size.length) / 4 * scale
	return {
		mesh = "island_" .. model .. ".glb",
		textures = { "island_" .. model .. ".png" },
		visual_size = { x = scale, y = scale, z = scale },
		collisionbox = { -half, 0, -half, half, math.max(MIN_BOX_H, size.height * scale), half },
	}
end

-- 照牠現在的性別、年紀、體重換上該有的樣子（有一生的動物；其餘的出生時就定了）。
-- 大小：長度比＝體重比的立方根【假設：等比例縮放；幼獸腿比較長這類差別沒做】
function island_animals.apply_look(self, def, now_day)
	local model, drawn_as = island_animals.look_of(def, self._sex, now_day - self._born)
	model = self._pose or model -- 擺著特別的姿勢（蜷成一團）：換那個姿勢的模型，大小照樣跟著體重
	local scale = (island_animals.weight_of(def.life, self, now_day) / def.life.adult_kg[drawn_as]) ^ (1 / 3)
	if model ~= self._model or math.abs(scale - (self._shown or 0)) > RESIZE_STEP then
		if self._anim and model ~= self._model then
			-- 換成沒有這段動畫的模型（蜷成一團）之前要先停掉（引擎的規定）
			self.object:stop_animation(self._anim)
			self._anim = nil
		end
		self._model, self._shown = model, scale
		self.object:set_properties(look_props(model, scale))
	end
end

-- ------------------------------------------------------------------
-- 動畫（只是外觀：不讀也不改任何規則用的狀態以外的東西，位置、碰撞、走多快都不受影響）。
-- 在動的時候照移動速度播一段、停下來就關掉（回到站著的姿勢）。
-- 播放速度＝每秒幾個週期（模型裡每一段長 1 秒＝一個週期）。速度用的是「模擬的公尺／模擬秒」、
-- 播放用真實秒：腿照這種動物那個速度真正的節奏動，跟 /speed 檔位無關（1 倍速時一個模擬秒
-- 只佔 1/72 真實秒，照畫面上的位移去配步頻會快到看不見）。
-- ------------------------------------------------------------------
local GRAVITY = 9.81 -- m/s²
-- 用腳走的：動態相似（Alexander）——一步的長度／髖高＝STRIDE_K ×（Froude 數）^STRIDE_EXP，
-- Froude 數＝v²／(g·髖高)；超過 RUN_FROUDE 換成跑的那一段（走轉跑約在 0.5，Alexander 1989）
local GAIT = { stride_k = 2.3, stride_exp = 0.3, run_froude = 0.5 }
-- 魚：Bainbridge（1958）的擺尾頻率與速度 v＝L(3f−4)／4 反過來算 f＝(4v／L＋4)／3（L 體長，公尺）
local ANIM_MAX_HZ = 6      -- 一秒最多幾個週期：再快客戶端畫不出來，只會看到亂閃【假設】
local ANIM_RESEND = 0.15   -- 播放速度變了超過這個比例才重送給客戶端（省網路）

-- 這個模型、用 speed 公尺／模擬秒在動（scale＝個體放大幾倍，幼獸腿短、步子小）：
-- 播哪一段、每秒幾個週期。模型沒有動畫＝nil
function island_animals.gait(model, speed, scale)
	local m = SIZES[model] and SIZES[model].motion
	if not m or not speed or speed <= 0 then
		return nil
	end
	local has = {}
	for _, t in ipairs(m.tracks) do
		has[t] = true
	end
	local track, hz = m.tracks[1], nil
	if m.kind == "legs" then
		local hip = m.hip * (scale or 1)
		local fr = speed * speed / (GRAVITY * hip)
		track = (fr >= GAIT.run_froude and has.run) and "run" or "walk"
		hz = speed / (hip * GAIT.stride_k * fr ^ GAIT.stride_exp)
	elseif m.kind == "flap" then
		hz = m.hz
	elseif m.kind == "wave" then
		hz = speed / (m.wave * (scale or 1))
	elseif m.kind == "swim" then
		hz = (4 * speed / (m.body * (scale or 1)) + 4) / 3
	end
	return track, math.min(ANIM_MAX_HZ, hz)
end

-- 一個伺服器步看一次：換姿勢（鳥、狐蝠停著收翅）、開關與調整動畫。
-- 換成沒有這段動畫的模型之前要先停掉（引擎的規定），所以先停、再換、再播
local function show_motion(self)
	local def = SPECIES[self._sp]
	local look, obj = def.look, self.object
	local model = self._model or look.all
	if look.rest then
		model = self._going and look.all or look.rest
	end
	local track, hz
	if self._going then
		track, hz = island_animals.gait(model, self._pace, self._shown)
	end
	if self._anim and self._anim ~= track then
		obj:stop_animation(self._anim)
		self._anim = nil
	end
	if model ~= self._model then
		self._model = model
		obj:set_properties(look_props(model, self._shown or 1))
	end
	if track and track ~= self._anim then
		obj:play_animation(track, { speed = hz })
		self._anim, self._anim_hz = track, hz
	elseif track and math.abs(hz - self._anim_hz) > ANIM_RESEND * self._anim_hz then
		obj:update_animation(track, { speed = hz })
		self._anim_hz = hz
	end
end
island_animals.show_motion = show_motion -- 自動測試用

function island_animals.zh_of(entname)
	local sp = SPECIES[entname:match("^island_animals:(%w+)$") or ""]
	return sp and sp.zh
end

-- 魚群現在有多少（公斤）：照 logistic 把上次到現在這段時間補算
local function school_kg(le)
	local sc = SPECIES[le._sp].school
	local now = island_clock.now() / 86400
	local dt = now - (le._kg_day or now)
	if dt > 0 and le._kg > 0 then
		local k = sc.k_kg
		le._kg = k / (1 + (k / le._kg - 1) * math.exp(-sc.r_year / 365 * dt))
	end
	le._kg_day = now
	return le._kg
end

-- 外觀描述（感知快照用）：「一隻梅花鹿」「一群魚，密密麻麻」
function island_animals.describe(le)
	local sp = SPECIES[le._sp or ""]
	if not sp then
		return nil
	end
	if sp.season_doy and not island_animals.in_season(sp) then
		return nil -- 洄游的：不在季節裡就不在這裡
	end
	local text = "一" .. (sp.unit or "隻") .. sp.zh
	-- 繩子看得到：拴著、有人牽著、身上拖著一條沒人拿的繩子
	if le._tether then
		text = text .. "，用繩子拴著"
	elseif le._led_by then
		text = text .. "，有人用繩子牽著"
	elseif le._rope then
		text = text .. "，身上繫著一條繩子"
	end
	if sp.school then
		local frac = school_kg(le) / sp.school.k_kg
		text = text .. (frac > 0.6 and "，密密麻麻" or frac < 0.25 and "，稀稀落落" or "")
	end
	return text .. island_animals.state_text(le, sp)
end

-- 離 pos 最近、還有魚的魚群（r 公尺內）
function island_animals.school_near(pos, r)
	local best, bd
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		local sp = le and SPECIES[le._sp or ""]
		if sp and sp.school and school_kg(le) > 0.01 then
			local d = vector.distance(pos, o:get_pos())
			if not bd or d < bd then
				best, bd = le, d
			end
		end
	end
	return best
end

-- 捕魚的世界端：用某種方法撈 hours 小時，回傳撈到幾公斤（從這群扣掉）
function island_animals.fish(le, method, hours)
	local sc = SPECIES[le._sp].school
	local kg = math.min(school_kg(le), le._kg * (sc.q[method] or sc.q.hand) * hours)
	le._kg = le._kg - kg
	return kg
end

-- ------------------------------------------------------------------
-- 有狀態的動物（會生老病死的、魚群）：每隻有編號，狀態定期存檔，重開機照存檔放回去。
-- 外觀級的動物（鳥、蜥蜴……）沒有狀態，每次開機照固定點位重放。
-- ------------------------------------------------------------------
local storage = core.get_mod_storage()
local tracked = {} -- id → luaentity
local next_id = tonumber(storage:get_string("next_id")) or 0

local function new_id()
	next_id = next_id + 1
	return next_id
end

function island_animals.tracked()
	return tracked
end
island_animals.SPECIES = SPECIES

local function record_of(le)
	local p = le.object:get_pos()
	return p and {
		sp = le._sp, id = le._id, pos = vector.round(p), home = le._home,
		kg = le._kg, kg_day = le._kg_day,
		sex = le._sex, born = le._born, cond = le._cond, due = le._due, life_h = le._life_h,
		inj = le._inj, -- 身上的傷（重開機帶著）
		owner = le._owner, rest = le._rest,
		-- 牽著的不存（重開機後沒有人拿著繩子）：繩子還在牠身上
		rope = le._rope, tether = le._tether, fed = le._fed,
		milk_until = le._milk_until, milked = le._milked,
	}
end
island_animals.record_of = record_of

-- 全島動物清點（給觀察者的面板；角色看不到）。
-- 有狀態的（鹿、魚群）照名冊算，是全島的數；外觀級的只數得到目前載入區域裡的
function island_animals.census()
	local out, order = {}, {}
	local function row(key)
		if not out[key] then
			out[key] = { zh = SPECIES[key].zh, unit = SPECIES[key].unit or "隻", n = 0, whole_island = false }
			order[#order + 1] = key
		end
		return out[key]
	end
	local today = island_clock.day()
	for _, le in pairs(tracked) do
		local sp = SPECIES[le._sp]
		local r = row(le._sp)
		r.n = r.n + 1
		r.whole_island = true
		if sp.school then
			r.kg = (r.kg or 0) + school_kg(le)
			r.cap_kg = (r.cap_kg or 0) + sp.school.k_kg
		elseif sp.life then
			r.female = (r.female or 0) + (le._sex == "f" and 1 or 0)
			r.young = (r.young or 0) + ((today - (le._born or today)) < sp.life.maturity_days and 1 or 0)
			r.pregnant = (r.pregnant or 0) + (le._due and 1 or 0)
		end
	end
	for _, le in pairs(core.luaentities) do
		if le._sp and SPECIES[le._sp] and not le._id and le.object:get_pos() then
			row(le._sp).n = row(le._sp).n + 1
		end
	end
	table.sort(order)
	local list = {}
	for _, key in ipairs(order) do
		list[#list + 1] = out[key]
	end
	return list
end

function island_animals.save()
	local list = {}
	for _, le in pairs(tracked) do
		list[#list + 1] = record_of(le) or le._last
	end
	storage:set_string("animals", core.write_json(list))
	storage:set_string("next_id", tostring(next_id))
end

-- 照一筆紀錄把動物放回世界
function island_animals.restore(rec)
	local obj = core.add_entity(rec.pos, "island_animals:" .. rec.sp, core.write_json(rec))
	return obj and obj:get_luaentity()
end

-- 在 pos 放一隻（船上帶來的家畜用）：k 奇數是母的、偶數是公的，年紀是成年的。
-- owner＝哪一船帶來的（跟著人的動物認這個；生下來的小的跟母親同一船）
function island_animals.spawn_at(sp, pos, k, owner)
	return SPECIES[sp] and island_animals.restore({ sp = sp, pos = pos, k = k, home = pos, owner = owner })
end

-- 等那一帶地圖載好再放回去
local function restore_when_loaded(rec)
	island_core.emerge(vector.offset(rec.pos, -8, -8, -8), vector.offset(rec.pos, 8, 8, 8),
		function()
			if SPECIES[rec.sp] then
				island_animals.restore(rec)
			end
		end)
end

-- 保險：有狀態的動物只能死於世界裡的原因（餓、老、被獵）。引擎會把站在「還沒啟用、剛好被卸載」的
-- 區塊上的實體收掉（實測：一年半裡 11 隻鹿無聲消失 4 隻，沒有任何死亡紀錄）。那個空窗由
-- island_core/loaded.lua 擋（SPEC §7「世界怎麼擋」第 3 點）；這裡是擋不到時的最後一道：
-- 發現實體不見了就照最後的紀錄放回原地（剛放下去的在 on_activate 就記了第一筆）。
local GUARD_EVERY = 5 -- 秒
island_animals.lost = 0 -- 開機以來放回過幾次（自動測試盯這個數字）
island_animals.deaths = {} -- 開機以來各種死因的次數
local guard_t = 0
core.register_globalstep(function(dtime)
	guard_t = guard_t + dtime
	if guard_t < GUARD_EVERY then
		return
	end
	guard_t = 0
	for id, le in pairs(tracked) do
		local rec = record_of(le)
		if rec then
			le._last = rec
		elseif le._last then
			island_animals.lost = island_animals.lost + 1
			tracked[id] = nil -- 放回去的那隻會用同一個編號重新登記
			island_core.release_loaded(le)
			local lp = le._last.pos
			core.log("warning", ("[island_animals] %s #%d 的實體不見了，照紀錄放回（%d,%d,%d 區塊 loaded=%s active=%s）")
				:format(le._sp, id, lp.x, lp.y, lp.z,
					tostring(core.compare_block_status(lp, "loaded")), tostring(core.compare_block_status(lp, "active"))))
			restore_when_loaded(le._last)
		else
			tracked[id] = nil
		end
	end
end)

-- ------------------------------------------------------------------
-- 牽與拴（SPEC §3.6）。繩子是一件真的東西：拴上去就在牠身上，解下來才回到人手上。
-- 這裡只管動物這一邊的狀態；誰來牽、有沒有繩子由 island_actors 決定。
-- ------------------------------------------------------------------
-- 牠身上有沒有繩子、現在怎樣：nil＝沒有｜"tether"＝拴著｜"led"＝有人牽著｜"loose"＝繫著沒人拿
function island_animals.rope_state(le)
	return le._tether and "tether" or le._led_by and "led" or le._rope and "loose" or nil
end

-- 由 actor_id 這個人牽著（繩子已經在牠身上或這一刻繫上）
function island_animals.lead(le, actor_id)
	le._rope, le._led_by, le._tether = true, actor_id, nil
end

-- 拴在 pos（樹、柱子、籬笆旁）：牠只能在繩長以內活動
function island_animals.tether(le, pos)
	le._rope, le._led_by, le._tether = true, nil, vector.round(pos)
	le._home = le._tether
end

-- 放手（繩子留在牠身上）；untie＝把繩子也解下來
function island_animals.release(le, untie)
	le._led_by, le._tether = nil, nil
	if untie then
		le._rope = nil
	end
	local p = le.object:get_pos()
	le._home = p and vector.round(p) or le._home
end

-- actor_id 現在牽著的那一隻（沒有＝nil）
function island_animals.led_by(actor_id)
	for _, le in pairs(island_animals.tracked()) do
		if le._led_by == actor_id and le.object:get_pos() then
			return le
		end
	end
end

-- ------------------------------------------------------------------
-- 擠奶（SPEC §3.6）：生過小的、還在泌乳期的母畜才有。乳房裡的奶從上次擠過之後慢慢漲回來，
-- 最多漲到一天的量【假設】。
-- ------------------------------------------------------------------
-- 現在擠得到幾公升（不是泌乳的母畜＝0）
function island_animals.milk_ready(le)
	local sp = SPECIES[le._sp or ""]
	local m = sp and sp.life and sp.life.milk
	local now = island_clock.now() / 86400
	if not m or le._sex ~= "f" or not le._milk_until or now >= le._milk_until then
		return 0
	end
	local since = math.min(1, now - (le._milked or now))
	-- 瘦的母畜奶少：照身體狀況打折
	return m.l_per_day * since * math.max(0, le._cond or 0)
end

-- 擠掉：回傳擠到幾公升
function island_animals.take_milk(le)
	local l = island_animals.milk_ready(le)
	le._milked = island_clock.now() / 86400
	return l
end

-- 這一隻現在多重（公斤）、身上有哪一種肉、幾塊（依體重與肥瘦；沒有肉的資料＝nil, 0）、
-- 解體的副產物（骨、筋、脂肪、角、羽毛；island_items.animal_parts，脂肪跟肉用同一個體重肥瘦係數）
function island_animals.carcass_of(le, def)
	local kg, factor = def.kg or 1, 1
	if def.life then
		kg = island_animals.weight_of(def.life, le, island_clock.now() / 86400)
		factor = kg / def.life.adult_kg.f * (0.5 + 0.5 * math.max(0, le._cond))
	end
	local meat_item, meat = nil, 0
	for iname, cnt in pairs(def.drops or {}) do
		meat_item, meat = iname, math.max(1, math.floor(cnt * factor + 0.5))
	end
	-- 長成了沒：沒有一生資料的外觀級動物一律算長成
	local adult = not def.life or (island_clock.now() / 86400 - (le._born or 0)) >= def.life.maturity_days
	return kg, meat_item, meat, island_items.animal_parts(le._sp, le._sex, adult, factor)
end

-- 死亡：不論怎麼死（被獵、餓死、老死……都走這裡），原地留下屍體、從世界移除（SPEC §3.6 屍體）。
-- 肉和皮都還在屍體上，要解體才拿得到。魚群是一群、不是一具身體，不留屍體。身上的繩子掉在原地
function island_animals.die(le, def, cause)
	local p = le.object:get_pos()
	if le._rope and p then
		core.add_item(p, ROPE_ITEM)
	end
	if not def.school then
		local kg, meat_item, meat, parts = island_animals.carcass_of(le, def)
		island_carcass.place(p, island_carcass.new(le._sp, def.zh, kg, meat_item, meat, def.hide, cause,
			island_clock.now(), le._id, parts))
	end
	island_core.release_loaded(le)
	if le._id then
		tracked[le._id] = nil
		island_animals.deaths[cause] = (island_animals.deaths[cause] or 0) + 1
		island_core.event("animal_death", { sp = le._sp, cause = cause, x = math.floor(p.x), z = math.floor(p.z) })
	end
	le.object:remove()
end

-- 被別的動物吃掉：整隻沒了，不留肉
function island_animals.taken(le, cause)
	local p = le.object:get_pos()
	island_core.release_loaded(le)
	if le._id then
		tracked[le._id] = nil
		island_animals.deaths[cause] = (island_animals.deaths[cause] or 0) + 1
		island_core.event("animal_death", { sp = le._sp, cause = cause, x = math.floor(p.x), z = math.floor(p.z) })
	end
	le.object:remove()
end

-- 把動物從世界拿掉但不算死亡（自動測試清場用）：連清點名冊一起除名，不然會被當成無故消失放回來
function island_animals.remove(le)
	island_core.release_loaded(le)
	if le._id then
		tracked[le._id] = nil
	end
	le.object:remove()
end

-- 生產：小的出生在母親身邊
function island_animals.birth(mother, def)
	local p = mother.object:get_pos()
	local id = new_id()
	local now_day = island_clock.now() / 86400
	local le = island_animals.restore({
		sp = mother._sp, id = id, pos = vector.offset(p, 1, 0.5, 0), home = mother._home,
		sex = island_repro.is_female(id, 4712, 0.5) and "f" or "m", born = now_day, cond = 0.8,
		life_h = now_day * 24, owner = mother._owner,
	})
	if le then
		island_core.event("animal_birth", { sp = mother._sp, x = math.floor(p.x), z = math.floor(p.z) })
		-- 生了小的才有奶（泌乳期從這一天算）
		local m = def.life.milk
		if m then
			mother._milk_until, mother._milked = now_day + m.days, now_day
		end
	end
	return le
end

-- 動物的身體（受傷模型用，island_body/injury.lua）：體重照現在的年紀算，傷口記在牠身上
local function body_of(le)
	local def = SPECIES[le._sp]
	le._inj = le._inj or {}
	le._inj.weight = def.life and island_animals.weight_of(def.life, le, island_clock.now() / 86400) or def.kg or 1
	return le._inj
end
island_animals.body_of = body_of

-- 受擊（狩獵／攻擊的世界端）：跟人同一套受傷模型（SPEC §4.1）。props＝手上東西的屬性（nil＝徒手）；
-- r1–r3＝固定種子亂數；by＝誰打的。傷重當場死＝原地留下屍體（island_animals.die）；沒死必逃（倒下的動不了）。
-- 回傳：死了沒、叫什麼、這個傷口
function island_animals.hurt(objref, props, r1, r2, r3, by)
	local le = objref and objref:get_luaentity()
	local def = le and SPECIES[le._sp or ""]
	if not def then
		return false
	end
	local wound, cause = island_body.hit(body_of(le), props, r1, r2, r3, by)
	le._flee = HURT_FLEE_S
	le._provoked = def.attack and true or nil -- 會傷人的動物被打傷會還手（behavior.lua）
	if cause then
		island_animals.die(le, def, "被獵殺")
		return true, def.zh, wound
	end
	return false, def.zh, wound
end

-- 被火燒（SPEC §3.5.4）：跟人同一套燒傷（island_body 的 burn：占全身皮膚的幾成、到幾成就死），
-- 記在牠的身體上。secs＝在火裡待了幾模擬秒。回傳 true＝燒死了
function island_animals.burn(objref, secs)
	local le = objref and objref:get_luaentity()
	local def = le and SPECIES[le._sp or ""]
	if not def then
		return false
	end
	local b, C = body_of(le), island_body.CFG
	b.burn = math.min(1, (b.burn or 0) + C.burn_flame_per_s * secs)
	le._flee = HURT_FLEE_S
	if b.burn >= C.burn_death then
		island_animals.die(le, def, "被火燒死")
		return true
	end
	return false
end

local function is_day()
	local tod = core.get_timeofday()
	return tod > 0.23 and tod < 0.77
end

-- 動物怕的東西在哪：人（角色）與玩家都算（動物分不出誰是誰）。伺服器每一步更新一次玩家的位置
local player_pos = {}
local function nearest_threat(pos, range)
	local best, bd
	local function consider(p)
		local d = p and vector.distance(pos, p)
		if d and d <= range and (not bd or d < bd) then
			best, bd = p, d
		end
	end
	for _, st in pairs(island_actors and island_actors.all() or {}) do
		if not st.dead then
			consider(st.last_pos)
		end
	end
	for _, p in ipairs(player_pos) do
		consider(p)
	end
	return best
end
island_animals.threat_near = nearest_threat

-- 動物怕火（SPEC §3.5.4）：延燒中的火焰在這麼近以內就往反方向走。查的是火的登記表，沒有火的時候不花力氣
local FIRE_FLEE_M = 12   -- 公尺【假設】
local FIRE_BURN_M = 0.9  -- 火焰這麼近＝燒到身上（公尺；跟人同一個距離，island_fire.HEAT_FLAME_M）
local function nearest_flame(pos, range)
	local fire = rawget(_G, "island_fire")
	return fire and fire.near(pos, range)[1]
end

-- 用 speed 公尺／模擬秒往 dir 的方向挪 dt 模擬秒（依介質）。回傳 false＝被擋住、一步都沒動
local function move(self, def, pos, dir, speed, dt)
	local obj = self.object
	local dist = speed * dt
	local np, moved = pos, 0
	if def.medium == "ground" then
		local far = dist + 1
		np, moved = island_move.advance(pos, pos.x + dir.x * far, pos.z + dir.z * far, dist, MOVE[self._sp])
	else
		-- 魚只能待在水裡、鳥不能飛進實心的東西：每挪一小段看一次前面
		while moved < dist - 1e-6 do
			local s = math.min(SWIM_SUBSTEP_M, dist - moved)
			local q = vector.add(np, vector.multiply(dir, s))
			local ndef = core.registered_nodes[core.get_node(q).name]
			local ok
			if def.medium == "water" then
				ok = ndef and ndef.liquidtype and ndef.liquidtype ~= "none"
			else
				ok = ndef and not ndef.walkable and ndef.name ~= "ignore" -- 還沒載入的地方不飛進去
			end
			if not ok then
				break
			end
			np, moved = q, moved + s
		end
	end
	if moved <= 0 then
		self._going = nil
		return false
	end
	obj:set_yaw(core.dir_to_yaw(dir))
	obj:move_to(np, true) -- 平順位移
	self._going = dir
	self._pace = speed -- 只給動畫用（走多快就擺多快）
	return true
end

island_animals.move = move
dofile(MP .. "/behavior.lua") -- 幾種動物特有的行為（會傷人、跟著人、抓別的動物、蜷起來、洄游）

-- 介質通用行為。dt＝這一小步的模擬秒；first＝伺服器這一步的第一小步
local function animal_step(self, dt, first)
	local def = SPECIES[self._sp]
	local obj = self.object
	local pos = obj:get_pos()
	if not pos then
		return
	end
	if first then
		island_core.keep_loaded(self, pos)
		if def.life and not island_animals.life_tick(self, def) then
			return -- 這一步裡死了
		end
		-- 重力與浮力（走獸）：腳下沒東西就落到底，在水裡就浮著
		if def.medium == "ground" then
			local y = island_move.stand(pos.x, pos.z, pos.y, MOVE[self._sp])
			if y and math.abs(y - pos.y) > 0.01 then
				pos.y = y
				obj:move_to(pos, true)
			end
		end
	end
	-- 受了傷的：流血、凝血、癒合（每 INJURY_TICK_S 結算一次）；失血過多就死；倒下的動不了
	local inj = self._inj
	if inj then
		inj.acc = (inj.acc or 0) + dt
		if inj.acc >= INJURY_TICK_S then
			local h = inj.acc / 3600
			inj.acc = 0
			body_of(self)
			if island_body.injury_step(inj, h) then
				island_animals.die(self, def, "被獵殺")
				return
			end
			if #(inj.wounds or {}) == 0 and (inj.blood_lost or 0) <= 0 then
				self._inj = nil -- 傷都好了
			end
		end
		if self._inj and not island_body.conscious(inj) then
			self._going = nil
			return
		end
	end
	-- 被人牽著：跟著那個人走，別的都不管（不閒晃、不分日夜）。跟丟了＝繩子脫手，繩子還在牠身上
	if self._led_by then
		local st = island_actors and island_actors.get(self._led_by)
		local lp = st and not st.dead and st.last_pos
		local d = lp and vector.distance(pos, lp)
		if not d or d > LEAD_BREAK_M then
			island_animals.release(self)
			if st and not st.dead then
				island_actors.add_note(st, "牽著的" .. def.zh .. "沒跟上，繩子脫手了")
			end
		else
			self._going = nil
			if d > LEAD_SLACK_M then
				local dir = vector.normalize({ x = lp.x - pos.x, y = 0, z = lp.z - pos.z })
				move(self, def, pos, dir, math.min((d - LEAD_SLACK_M) / dt, LEAD_SPEED), dt)
			end
			self._home = vector.round(pos)
			return
		end
	end
	-- 拴著：活動圈就是繩長
	local leash = self._tether and TETHER_M or LEASH_M[def.medium]
	if self._tether then
		self._home = self._tether
	end
	self._timer = (self._timer or 0) - dt
	self._flee = math.max(0, (self._flee or 0) - dt)
	-- 這一小步裡還在走的時間：一段路剩不到一小步就只走剩下的（伺服器忙的時候一小步會變長，
	-- 不能因此少走或多走）
	local walk_t = math.min(dt, self._bout or 0)
	self._bout = math.max(0, (self._bout or 0) - dt)
	self._going = nil

	local active = def.active == "always"
		or (def.active == "day" and is_day()) or (def.active == "night" and not is_day())
	if island_animals.behave(self, def, pos, dt, active) then
		return -- 這一小步牠在撲人、跟人、抓東西、蜷著，或根本不在（洄游）
	end
	-- 非活動時段：歸於靜止（空中的回到棲點附近才停）
	if not active then
		if def.medium == "air" and vector.distance(pos, self._home) > 2 then
			move(self, def, pos, vector.direction(pos, self._home), def.wander, dt)
		end
		return
	end

	-- 警戒：怕人的躲人；火是每一種都躲（水裡的除外），不怕人的用平常走動的速度離開
	local threat = def.flee_dist > 0 and nearest_threat(pos, def.flee_dist)
	-- 最近的火焰在哪，伺服器一步只找一次（火場大的時候一小步一小步找太貴）
	if first then
		self._fire = def.medium ~= "water" and nearest_flame(pos, FIRE_FLEE_M) or nil
	end
	local fire = self._fire
	if fire and vector.distance(pos, fire.cell) <= FIRE_BURN_M then
		-- 火燒到身上（SPEC §3.5.4）：燒傷一路累積，撐不住就死
		if island_animals.burn(obj, dt) then
			return
		end
	end
	threat = threat or (fire and fire.cell)
	if threat then
		local away = vector.direction(threat, pos)
		away.y = (def.medium == "air") and 0.5 or 0
		away = vector.normalize(away)
		-- 衝刺體力：用完只能小跑（被追垮的那一刻）
		self._wind = math.max(0, (self._wind or def.sprint or 6) - dt)
		local fast = def.flee_speed > 0 and def.flee_speed or def.wander
		local spd = self._wind > 0 and fast or fast * SPENT_FACTOR
		move(self, def, pos, away, spd, dt)
		self._flee = FLEE_HOLD_S
		return
	end
	-- 沒在逃就回氣
	self._wind = math.min(def.sprint or 6, (self._wind or def.sprint or 6) + WIND_BACK_PER_S * dt)
	if self._flee > 0 then
		return
	end

	-- 遊蕩（依介質）
	if self._timer <= 0 then
		self._timer = WANDER_EVERY_S[1] + math.random() * (WANDER_EVERY_S[2] - WANDER_EVERY_S[1])
		if math.random() < WANDER_CHANCE then
			local ang = math.random() * 2 * math.pi
			self._dir = { x = math.cos(ang), y = 0, z = math.sin(ang) }
			if def.medium == "air" then
				self._dir = vector.normalize({ x = self._dir.x, y = (math.random() - 0.45) * 0.5, z = self._dir.z })
			end
			-- 離家太遠就往回（魚困在自己那段溪、其他動物有活動圈）
			if vector.distance(pos, self._home) > leash then
				self._dir = vector.direction(pos, self._home)
				if def.medium ~= "air" then
					self._dir = vector.normalize({ x = self._dir.x, y = 0, z = self._dir.z })
				end
			end
			self._bout = WANDER_BOUT_S[1] + math.random() * (WANDER_BOUT_S[2] - WANDER_BOUT_S[1])
		else
			self._dir = nil
		end
	end
	if self._dir and walk_t > 0 then
		-- 走到活動圈外就往回，不等下一次決定（一段路走完才看的話，會衝出圈外一大截）
		local back = vector.subtract(self._home, pos)
		if def.medium ~= "air" then
			back.y = 0
		end
		if vector.length(back) > leash and vector.dot(back, self._dir) < 0 then
			self._dir = vector.normalize(back)
		end
		if not move(self, def, pos, self._dir, def.wander, walk_t) then
			self._dir = vector.multiply(self._dir, -1) -- 被擋住（岸、籬笆、陡坡）就掉頭
		end
	end
end

-- 世界時鐘每一小步把每一隻推一次
local alive = {} -- luaentity → true（還在世界裡的每一隻）
local roll = {}  -- 這一步要推的名單（推的途中會有出生、死亡，不能邊走邊改 alive）
island_clock.on_tick(function(dt, _, first)
	if first then
		player_pos, roll = {}, {}
		for i, player in ipairs(core.get_connected_players()) do
			player_pos[i] = player:get_pos()
		end
		for le in pairs(alive) do
			roll[#roll + 1] = le
		end
	end
	for _, le in ipairs(roll) do
		if le.object:get_pos() then
			animal_step(le, dt, first)
			if first and le.object:get_pos() then
				show_motion(le) -- 一個伺服器步只看一次，省得同一步裡來回換
			end
		else
			alive[le] = nil
		end
	end
end)

for name, def in pairs(SPECIES) do
	-- 出生那一刻先用成體（母）的樣子；有一生的動物在 on_activate 馬上照個體換
	local props = look_props(def.look.all or def.look.f, 1)
	props.visual = "mesh"
	-- 不交給引擎的碰撞與重力：位置由 island_move 算（SPEC §5「移動的做法」），
	-- 所以 collisionbox 只剩「準星點得到的範圍」這個用途。
	-- 跨得過多高看 MOVE 表：鹿跟人一樣 2.3，其餘 STEP_LOW
	props.physical = false
	props.static_save = false
	props.nametag = ""
	core.register_entity("island_animals:" .. name, {
		initial_properties = props,
		on_activate = function(self, staticdata)
			-- staticdata＝存檔紀錄（重開機、出生）或 {k=第幾隻}（開局）
			local rec = staticdata and staticdata ~= "" and core.parse_json(staticdata) or {}
			self._sp = name
			if def.school then
				self._kg = rec.kg or def.school.k_kg -- 沒人捕過的水域：滿載
				self._kg_day = rec.kg_day
			end
			if def.life then
				local k = rec.k or 1
				local now_day = island_clock.now() / 86400
				self._sex = rec.sex or (k % 2 == 0 and "m" or "f")
				-- 開局的鹿群：2–8 歲不等（固定、與第幾隻有關）【假設】
				-- 長得慢的（水牛）至少放成年的進來
				self._born = rec.born or (now_day - math.max((2 + (k * 3) % 7) * 365, def.life.maturity_days + 100))
				self._cond = rec.cond or 0.8
				self._due = rec.due
				self._life_h = rec.life_h
				self._owner = rec.owner
				self._rest = rec.rest
				island_animals.apply_look(self, def, now_day)
				self._rope, self._tether, self._fed = rec.rope, rec.tether, rec.fed
				self._milk_until, self._milked = rec.milk_until, rec.milked
			end
			self._inj = type(rec.inj) == "table" and rec.inj or nil
			if def.life or def.school then
				self._id = rec.id or new_id()
				tracked[self._id] = self
			end
			self._timer = math.random() * WANDER_EVERY_S[1] -- 錯開，不要全島同一刻一起動
			self._flee = 0
			alive[self] = true
			local p = self.object:get_pos()
			self._home = rec.home or p
			-- 帶上實體：每一步最後看牠現在站的區塊啟用了沒（island_core/loaded.lua，SPEC §7）
			island_core.keep_loaded(self, p, self.object)
			-- 放下去的這一刻就有紀錄：第一次清點之前實體不見了，保險（上面的清點）也放得回來
			self._last = self._id and record_of(self) or nil
		end,
		on_deactivate = function(self)
			alive[self] = nil
		end,
	})
end

-- ------------------------------------------------------------------
-- 出生：固定亂數點位（黃金角散佈，與地圖種子無關但每次開機相同），
-- 逐點 emerge 後找合適的落點。
-- ------------------------------------------------------------------
local placed = {}

-- 植被層：往下找地面時穿過去，不算地表
local CANOPY_GROUPS = { "leaves", "tree", "bamboo", "bush" }
local CANOPY = setmetatable({}, { __index = function(t, name)
	local hit = false
	for _, g in ipairs(CANOPY_GROUPS) do
		hit = hit or core.get_item_group(name, g) > 0
	end
	t[name] = hit -- 每種方塊只查一次
	return hit
end })

-- extra：開局那一隻另外指定的欄位（固定點的公母）
local function first_record(name, extra)
	local rec = { k = (placed[name] or 0) + 1 }
	for key, v in pairs(extra or {}) do
		rec[key] = v
	end
	return core.write_json(rec)
end

local function try_column(name, def, cx, cz, relaxed, extra)
	for y = 120, -2, -1 do -- 海面在 y=0，要掃到海平面以下
		local n = core.get_node({ x = cx, y = y, z = cz }).name
		if def.medium == "water" then
			if n == (def.water or "island_nodes:water_source") then
				local p = { x = cx, y = y, z = cz }
				if core.add_entity(p, "island_animals:" .. name, first_record(name, extra)) then
					placed[name] = (placed[name] or 0) + 1
				end
				return true
			elseif n ~= "air" and n ~= "ignore" and not CANOPY[n] then
				return false -- 這柱沒水
			end
		elseif n ~= "air" and n ~= "ignore" and not CANOPY[n] then
			local suffix = n:match("^island_nodes:(%w+)$")
			local ok = suffix and def.ground and def.ground[suffix]
			if not ok and relaxed then
				-- 放寬：任何非水地面都行（寧可棲地略失真，不要動物缺席）
				local ndef = core.registered_nodes[n]
				ok = ndef and ndef.walkable and not (ndef.liquidtype and ndef.liquidtype ~= "none")
			end
			if ok then
				local p = { x = cx, y = y + 1 + (def.medium == "air" and 4 or 0), z = cz }
				if core.add_entity(p, "island_animals:" .. name, first_record(name, extra)) then
					placed[name] = (placed[name] or 0) + 1
				end
				return true
			end
			return false -- 地表不合這物種
		end
	end
	return false
end

local function spawn_one(name, def, x, z, extra)
	local origin = { x = math.floor(x), y = 60, z = math.floor(z) }
	island_core.emerge(vector.offset(origin, -10, -60, -10), vector.offset(origin, 10, 60, 10),
		function()
			-- 原點不合就在附近多試幾柱；全不合再放寬棲地重試一輪
			local offs = { { 0, 0 }, { 4, 0 }, { -4, 0 }, { 0, 4 }, { 0, -4 },
				{ 6, 6 }, { -6, 6 }, { 6, -6 }, { -6, -6 } }
			for _, off in ipairs(offs) do
				if try_column(name, def, origin.x + off[1], origin.z + off[2], false, extra) then
					return
				end
			end
			for _, off in ipairs(offs) do
				if try_column(name, def, origin.x + off[1], origin.z + off[2], true, extra) then
					return
				end
			end
		end)
end

-- 存檔裡有紀錄＝這個世界開過局：有狀態的動物照紀錄放回去，不重新發一批
local saved = core.parse_json(storage:get_string("animals") ~= "" and storage:get_string("animals") or "null")

core.after(15, function()
	if saved then
		for _, rec in ipairs(saved) do
			restore_when_loaded(rec)
		end
	end
	for name, def in pairs(SPECIES) do
		local stateful = def.life or def.school
		for k = 1, (saved and stateful) and 0 or def.count do
			if def.spots then
				-- 指定的固定點（黑熊：SPEC §3.6）
				local s = def.spots[k]
				spawn_one(name, def, s.x, s.z, { sex = s.sex })
			elseif def.diag then
				-- 對角線溪流上的點：四條溪輪流、距離交錯
				local d = 110 + (k * 37 + (def.diag_shift or 0)) % 120
				local sx = (k % 4 < 2) and 1 or -1
				local sz = (k % 2 == 0) and 1 or -1
				spawn_one(name, def, sx * d, sz * d)
			else
				local ang = k * 2.399963 + (#name) * 1.7 -- 黃金角＋物種相位
				local r = def.band[1] + (k * 53) % (def.band[2] - def.band[1])
				spawn_one(name, def, math.cos(ang) * r, math.sin(ang) * r)
			end
		end
	end
	core.after(12, function()
		local parts = {}
		for name, def in pairs(SPECIES) do
			parts[#parts + 1] = def.zh .. (placed[name] or 0) .. "/" .. def.count
		end
		core.log("action", "[island_animals] 就位：" .. table.concat(parts, "、"))
	end)
end)

-- 定期存檔（有狀態的動物）
local save_t = 0
core.register_globalstep(function(dtime)
	save_t = save_t + dtime
	if save_t > 60 then
		save_t = 0
		island_animals.save()
	end
end)
core.register_on_shutdown(island_animals.save)

-- 觀察者：鹿群概況（角色看不到數字）
core.register_chatcommand("herd", {
	description = "鹿群概況（只給觀察者）",
	func = function()
		local n, f, young, preg = 0, 0, 0, 0
		local now_day = island_clock.now() / 86400
		for _, le in pairs(tracked) do
			if le._sp == "deer" then
				n = n + 1
				f = f + (le._sex == "f" and 1 or 0)
				young = young + ((now_day - le._born) < SPECIES.deer.life.maturity_days and 1 or 0)
				preg = preg + (le._due and 1 or 0)
			end
		end
		return true, ("梅花鹿 %d 隻（母 %d、未成年 %d、懷孕 %d）"):format(n, f, young, preg)
	end,
})
