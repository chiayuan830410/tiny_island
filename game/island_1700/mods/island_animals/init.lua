-- island_animals：動物屬於自然，用規則模擬，不呼叫模型（SPEC §3.6、附錄 C）。
-- 物種屬性全部用資料定義（SPECIES 表）；行為只有三種介質（地面／空中／水中）的通用迴圈。
-- 先行版範圍：外觀、移動、警戒、活動時段、浮力。吃→生育→餓死的完整循環
-- 接在身體倍速統一後補【假設期】。

island_animals = {}
local MP = core.get_modpath("island_animals")
dofile(MP .. "/grass.lua")
dofile(MP .. "/life.lua")

-- 單位：速度 公尺／模擬秒、時間 模擬秒、警戒距離 m（SPEC §5：世界只有一個時鐘）。active：day／night／always。
-- band：出生距島心的半徑範圍（m）；ground：可站立的地表節點。
-- tame：養著的牲口（船上帶來的）——不怕人，可以用繩子牽、拴（SPEC §3.6「牽與拴」）。
-- life.feed：放在地上牠吃得下哪幾類東西（FODDER 表的 kind；沒寫＝只吃草和田裡的作物）。
-- life.milk：生過小的之後擠得出奶。l_per_day＝人一天擠得到幾公升（小的吃剩的）；days＝生產後擠得了幾天。
--   出處與【假設】見 SPEC 附錄 C「牲口的奶」
-- 泌乳（life.milk）：l_per_day＝肥的母畜一天擠得到幾公升、days＝生了之後有奶幾天。
-- 【假設】：沼澤型水牛、非乳用本地山羊的泌乳量與泌乳期 2027-01-01 查無數字，
-- 只有定性的一句「沼澤型水牛主要役用，只有少量的奶」（Singh & Barwal 2010）。取小的數
local BUFFALO_MILK = { l_per_day = 2, days = 240 }
local GOAT_MILK = { l_per_day = 0.5, days = 120 }
local SPECIES = {
	deer = { zh = "梅花鹿", guide = "吃草，也吃田裡的作物；跑得快但沒耐力，追久了會累垮",
		medium = "ground", active = "day", step = 2.3, -- step：跨得過多高（公尺）；沒寫＝STEP_LOW
		cbox = { -0.5, 0, -0.5, 0.5, 1.2, 0.5 },
		wander = 1.3, flee_dist = 10, flee_speed = 4.2,
		hp = 5, sprint = 6, -- 衝刺體力（秒）：鹿快但沒耐力，人可以把牠追垮（持續狩獵）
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
			feed = { roughage = true, vine = true },
			max_age_days = 12 * 365,  -- 野外壽命約 10–12 年（弱出處）
			starve_days = 40,         -- 完全沒得吃，幾天餓死【假設】
			recover_days = 20,        -- 吃飽幾天養回來【假設】
			move_below_frac = 0.3,    -- 腳下的草剩不到幾成就往鄰格搬【假設】
		},
		count = 9, band = { 200, 380 }, ground = { grass = true, grass_dark = true } },
	-- 野生（島上原有）。數字出處見 SPEC 附錄 C；【假設】＝查無文獻
	boar = { zh = "山豬", guide = "吃草根野果，也吃田裡的作物；白天夜裡都出來",
		mesh = "deer", tex = "boar", size = 0.8, medium = "ground", active = "always",
		cbox = { -0.45, 0, -0.45, 0.45, 0.9, 0.45 },
		wander = 1.1, flee_dist = 10, flee_speed = 4.0, hp = 6, sprint = 9,
		drops = { ["island_items:pork_raw"] = 60 }, -- 60 公斤 × 可食 45%【假設】÷ 0.45
		life = {
			adult_kg = { f = 60, m = 90 }, fawn_kg = 0.9, intake_frac = 0.025,
			maturity_days = 334, gestation_days = 115, mating_doy = { 1, 365 }, litter = 3,
			conceive_per_day = 0.004, mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
			feed = { grain = true, tuber = true, vine = true },
		},
		count = 6, band = { 150, 400 }, ground = { grass = true, grass_dark = true } },
	muntjac = { zh = "山羌", guide = "吃嫩葉嫩草；個子小，很會躲",
		mesh = "deer", tex = "muntjac", size = 0.45, medium = "ground", active = "night",
		cbox = { -0.3, 0, -0.3, 0.3, 0.6, 0.3 },
		wander = 1.2, flee_dist = 12, flee_speed = 4.0, hp = 2.5, sprint = 6,
		drops = { ["island_items:muntjac_meat_raw"] = 10 }, -- 去內臟重 6.8 公斤 × 0.6 ÷ 0.45
		life = {
			adult_kg = { f = 8, m = 10 }, fawn_kg = 0.6, intake_frac = 0.035,
			maturity_days = 150, gestation_days = 210, mating_doy = { 1, 365 }, litter = 1,
			conceive_per_day = 0.01, mate_range = 300, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 30, recover_days = 20, move_below_frac = 0.3,
			feed = { roughage = true, vine = true },
		},
		count = 8, band = { 120, 380 }, ground = { grass = true, grass_dark = true } },
	-- 家畜家禽（船上帶來的，count=0：島上原本沒有）。不怕人；吃草，也吃田裡的作物
	chicken = { zh = "雞", guide = "不怕人；母雞會下蛋，掉在牠附近的地上，抱窩孵蛋的那段日子不下；也吃田裡的作物",
		tame = true, mesh = "bird", tex = "chicken", size = 1.4, medium = "ground", active = "day",
		cbox = { -0.2, 0, -0.2, 0.2, 0.45, 0.2 },
		wander = 0.8, flee_dist = 0, flee_speed = 0, hp = 1,
		drops = { ["island_items:chicken_meat_raw"] = 2 }, -- 1.5 公斤 × 可食 50% ÷ 0.45
		life = {
			adult_kg = { f = 1.5, m = 2.5 }, fawn_kg = 0.03, intake_frac = 0.06,
			maturity_days = 153, gestation_days = 21, mating_doy = { 1, 365 }, litter = 4,
			conceive_per_day = 0.005, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 15, recover_days = 10, move_below_frac = 0.3,
			eggs_per_year = 40, -- 傳統放養母雞（FAO：20–60）
			feed = { grain = true },
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	pig = { zh = "豬", guide = "不怕人；一胎生得多；也吃田裡的作物",
		tame = true, mesh = "deer", tex = "pig", size = 0.75, medium = "ground", active = "day",
		cbox = { -0.45, 0, -0.45, 0.45, 0.85, 0.45 },
		wander = 0.7, flee_dist = 0, flee_speed = 0, hp = 6,
		drops = { ["island_items:pork_raw"] = 105 }, -- 95 公斤 × 可食 50% ÷ 0.45
		life = {
			adult_kg = { f = 95, m = 110 }, fawn_kg = 0.9, intake_frac = 0.025,
			maturity_days = 240, gestation_days = 116, mating_doy = { 1, 365 }, litter = 9,
			conceive_per_day = 0.008, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
			feed = { grain = true, tuber = true, vine = true },
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	goat = { zh = "山羊", guide = "不怕人；吃草和嫩葉，也吃田裡的作物",
		tame = true, mesh = "deer", tex = "goat", size = 0.6, medium = "ground", active = "day",
		cbox = { -0.35, 0, -0.35, 0.35, 0.8, 0.35 },
		wander = 0.9, flee_dist = 0, flee_speed = 0, hp = 3,
		drops = { ["island_items:goat_meat_raw"] = 25 }, -- 28 公斤 × 可食 40% ÷ 0.45
		life = {
			adult_kg = { f = 28, m = 35 }, fawn_kg = 1.8, intake_frac = 0.03,
			maturity_days = 242, gestation_days = 147, mating_doy = { 1, 365 }, litter = 2,
			conceive_per_day = 0.007, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 12 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
			feed = { roughage = true, vine = true, tuber = true, grain = true },
			milk = GOAT_MILK,
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	buffalo = { zh = "水牛", guide = "不怕人；吃草，吃得多，長得慢",
		tame = true, mesh = "deer", tex = "buffalo", size = 1.4, medium = "ground", active = "day",
		cbox = { -0.6, 0, -0.6, 0.6, 1.5, 0.6 },
		wander = 0.6, flee_dist = 0, flee_speed = 0, hp = 12,
		drops = { ["island_items:beef_raw"] = 257 }, -- 350 公斤 × 可食 33% ÷ 0.45
		life = {
			adult_kg = { f = 350, m = 450 }, fawn_kg = 30, intake_frac = 0.022,
			maturity_days = 1000, gestation_days = 330, mating_doy = { 1, 365 }, litter = 1,
			conceive_per_day = 0.004, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 20 * 365, starve_days = 50, recover_days = 30, move_below_frac = 0.3,
			feed = { roughage = true, vine = true, tuber = true, grain = true },
			milk = BUFFALO_MILK,
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	bird = { zh = "鳥", medium = "air", active = "day",
		cbox = { -0.2, 0, -0.2, 0.2, 0.4, 0.2 },
		wander = 3.0, flee_dist = 6, flee_speed = 5.0,
		count = 12, band = { 120, 420 }, ground = { grass = true, grass_dark = true, sand = true } },
	rat = { zh = "老鼠", medium = "ground", active = "always",
		cbox = { -0.15, 0, -0.15, 0.15, 0.25, 0.15 },
		wander = 1.0, flee_dist = 4, flee_speed = 2.4,
		count = 8, band = { 150, 430 }, ground = { grass = true, grass_dark = true, sand = true } },
	lizard = { zh = "蜥蜴", medium = "ground", active = "day",
		cbox = { -0.12, 0, -0.12, 0.12, 0.15, 0.12 },
		wander = 0.8, flee_dist = 3, flee_speed = 2.0,
		count = 8, band = { 140, 420 }, ground = { grass = true, grass_dark = true, gravel = true } },
	snake = { zh = "蛇", medium = "ground", active = "day",
		cbox = { -0.15, 0, -0.15, 0.15, 0.15, 0.15 },
		wander = 0.5, flee_dist = 0, flee_speed = 0, -- 青竹絲不逃，人自己要閃
		count = 4, band = { 180, 350 }, ground = { grass_dark = true } },
	crab = { zh = "椰子蟹", medium = "ground", active = "night",
		cbox = { -0.3, 0, -0.3, 0.3, 0.3, 0.3 },
		wander = 0.7, flee_dist = 2, flee_speed = 1.2,
		count = 6, band = { 430, 470 }, ground = { sand = true, gravel = true } },
	-- 魚以「群」為單位（SPEC §3.6：小動物以群為單位）：一個實體＝一群，帶著現存量（公斤）。
	-- school.k_kg：這群的環境容量；r_year：族群內稟成長率（logistic）；
	-- q：每小時能撈走現存量的比例（網／魚叉／徒手）。出處與【假設】見 SPEC 附錄 C。
	fish = { zh = "溪魚", guide = "住在溪裡；一群不多，捕了很久才長得回來",
		unit = "群", medium = "water", active = "always",
		cbox = { -0.12, 0, -0.12, 0.12, 0.25, 0.12 },
		wander = 1.2, flee_dist = 2, flee_speed = 2.2,
		count = 8, diag = true, -- 出生在對角線溪流的水裡
		school = { k_kg = 5, r_year = 0.2, q = { net = 0.5, spear = 0.15, hand = 0.03 } } },
	seafish = { zh = "魚", guide = "在近岸的淺海裡；捕多了會變少，慢慢才長得回來",
		unit = "群", medium = "water", active = "always",
		mesh = "fish", size = 1.6,
		cbox = { -0.2, 0, -0.2, 0.2, 0.4, 0.2 },
		wander = 1.2, flee_dist = 2, flee_speed = 2.2,
		count = 24, band = { 508, 525 }, water = "island_nodes:sea_water_source", -- 近岸淺水一圈
		-- 全島近岸約 32 公噸（未開發礁區約 1,000 kg/公頃 × 約 32 公頃）÷ 24 群
		school = { k_kg = 1333, r_year = 0.2, q = { net = 0.0009, spear = 0.0003, hand = 0.00003 } } },
	bat = { zh = "狐蝠", medium = "air", active = "night",
		cbox = { -0.2, 0, -0.2, 0.2, 0.4, 0.2 },
		wander = 3.5, flee_dist = 0, flee_speed = 0,
		count = 6, band = { 150, 350 }, ground = { grass_dark = true, grass = true } },
}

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
local WIND_BACK_PER_S = 0.3 -- 沒在逃的時候，衝刺體力每模擬秒回多少秒
local SPENT_FACTOR = 0.4    -- 衝刺體力用完後，逃跑速度剩幾成
local LEASH_M = { ground = 40, air = 40, water = 8 } -- 離家多遠就往回走（公尺）；魚困在自己那段水裡
local FLOAT_FRAC = 0.8      -- 走獸游水時身體有幾成在水面下【假設】
local SWIM_SUBSTEP_M = 0.5  -- 魚和鳥每挪這麼遠看一次前面（公尺）

-- 每一種怎麼走（island_move 的參數），從物種資料算出來
local MOVE = {}
for sp, def in pairs(SPECIES) do
	local h = def.cbox[5]
	MOVE[sp] = { climb = def.step or STEP_LOW, height = h, float = h * FLOAT_FRAC }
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
	return text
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

-- 在 pos 放一隻（船上帶來的家畜用）：k 奇數是母的、偶數是公的，年紀是成年的
function island_animals.spawn_at(sp, pos, k)
	return SPECIES[sp] and island_animals.restore({ sp = sp, pos = pos, k = k, home = pos })
end

-- 等那一帶地圖載好再放回去
local function restore_when_loaded(rec)
	core.emerge_area(vector.offset(rec.pos, -8, -8, -8), vector.offset(rec.pos, 8, 8, 8),
		function(_, _, remaining)
			if remaining == 0 and SPECIES[rec.sp] then
				island_animals.restore(rec)
			end
		end)
end

-- 保險：有狀態的動物只能死於世界裡的原因（餓、老、被獵）。引擎偶爾會把剛跨進
-- 還沒啟用的區塊的實體收掉（實測：一年半裡 11 隻鹿無聲消失 4 隻，沒有任何死亡紀錄）；
-- 發現實體不見了就照最後的紀錄放回原地。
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

-- 死亡：留下肉（依體重與肥瘦）、從世界移除。身上的繩子掉在原地
function island_animals.die(le, def, cause)
	local p = le.object:get_pos()
	if le._rope and p then
		core.add_item(p, ROPE_ITEM)
	end
	local factor = 1
	if def.life then
		local w = island_animals.weight_of(def.life, le, island_clock.now() / 86400)
		factor = w / def.life.adult_kg.f * (0.5 + 0.5 * math.max(0, le._cond))
	end
	for iname, cnt in pairs(def.drops or {}) do
		core.add_item(p, iname .. " " .. math.max(1, math.floor(cnt * factor + 0.5)))
	end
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
		sex = island_clock.rand(id, 4712) < 0.5 and "f" or "m", born = now_day, cond = 0.8,
		life_h = now_day * 24,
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

-- 受擊（狩獵／攻擊的世界端）：扣血、必逃；倒下＝屍體化為肉等掉落物
function island_animals.hurt(objref, dmg)
	local le = objref and objref:get_luaentity()
	local def = le and SPECIES[le._sp or ""]
	if not def then
		return false
	end
	le._hp = (le._hp or def.hp or 1.5) - dmg
	le._flee = HURT_FLEE_S
	if le._hp <= 0 then
		island_animals.die(le, def, "被獵殺")
		return true, def.zh
	end
	return false, def.zh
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

-- 往 dir 的方向挪 dist 公尺（依介質）。回傳 false＝被擋住、一步都沒動
local function move(self, def, pos, dir, dist)
	local obj = self.object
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
	return true
end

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
				move(self, def, pos, dir, math.min(d - LEAD_SLACK_M, LEAD_SPEED * dt))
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

	-- 非活動時段：歸於靜止（空中的回到棲點附近才停）
	local active = def.active == "always"
		or (def.active == "day" and is_day()) or (def.active == "night" and not is_day())
	if not active then
		if def.medium == "air" and vector.distance(pos, self._home) > 2 then
			move(self, def, pos, vector.direction(pos, self._home), def.wander * dt)
		end
		return
	end

	-- 警戒
	if def.flee_dist > 0 then
		local threat = nearest_threat(pos, def.flee_dist)
		if threat then
			local away = vector.direction(threat, pos)
			away.y = (def.medium == "air") and 0.5 or 0
			away = vector.normalize(away)
			-- 衝刺體力：用完只能小跑（被追垮的那一刻）
			self._wind = math.max(0, (self._wind or def.sprint or 6) - dt)
			local spd = self._wind > 0 and def.flee_speed or def.flee_speed * SPENT_FACTOR
			move(self, def, pos, away, spd * dt)
			self._flee = FLEE_HOLD_S
			return
		end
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
		if not move(self, def, pos, self._dir, def.wander * walk_t) then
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
		else
			alive[le] = nil
		end
	end
end)

for name, def in pairs(SPECIES) do
	core.register_entity("island_animals:" .. name, {
		initial_properties = {
			visual = "mesh",
			mesh = "island_" .. (def.mesh or name) .. ".obj",
			visual_size = { x = def.size or 1, y = def.size or 1, z = def.size or 1 },
			textures = { "island_" .. (def.tex or def.mesh or name) .. ".png" },
			-- 不交給引擎的碰撞與重力：位置由 island_move 算（SPEC §5「移動的做法」）。
			-- 跨得過多高看 MOVE 表：鹿跟人一樣 2.3，其餘 STEP_LOW
			physical = false,
			collisionbox = def.cbox,
			static_save = false,
			nametag = "",
		},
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
				self._rope, self._tether, self._fed = rec.rope, rec.tether, rec.fed
				self._milk_until, self._milked = rec.milk_until, rec.milked
			end
			if def.life or def.school then
				self._id = rec.id or new_id()
				tracked[self._id] = self
			end
			self._timer = math.random() * WANDER_EVERY_S[1] -- 錯開，不要全島同一刻一起動
			self._flee = 0
			alive[self] = true
			local p = self.object:get_pos()
			self._home = rec.home or p
			island_core.keep_loaded(self, p)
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
local CANOPY = {
	["island_nodes:leaves"] = true, ["island_nodes:leaves_fruit"] = true,
	["island_nodes:tree"] = true, ["island_nodes:bamboo"] = true,
	["island_nodes:bush"] = true,
}

local function try_column(name, def, cx, cz, relaxed)
	for y = 120, -2, -1 do -- 海面在 y=0，要掃到海平面以下
		local n = core.get_node({ x = cx, y = y, z = cz }).name
		if def.medium == "water" then
			if n == (def.water or "island_nodes:water_source") then
				local p = { x = cx, y = y, z = cz }
				if core.add_entity(p, "island_animals:" .. name,
					core.write_json({ k = (placed[name] or 0) + 1 })) then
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
				if core.add_entity(p, "island_animals:" .. name,
					core.write_json({ k = (placed[name] or 0) + 1 })) then
					placed[name] = (placed[name] or 0) + 1
				end
				return true
			end
			return false -- 地表不合這物種
		end
	end
	return false
end

local function spawn_one(name, def, x, z)
	local origin = { x = math.floor(x), y = 60, z = math.floor(z) }
	core.emerge_area(vector.offset(origin, -10, -60, -10), vector.offset(origin, 10, 60, 10),
		function(bpos, action, remaining)
			if remaining > 0 then
				return
			end
			-- 原點不合就在附近多試幾柱；全不合再放寬棲地重試一輪
			local offs = { { 0, 0 }, { 4, 0 }, { -4, 0 }, { 0, 4 }, { 0, -4 },
				{ 6, 6 }, { -6, 6 }, { 6, -6 }, { -6, -6 } }
			for _, off in ipairs(offs) do
				if try_column(name, def, origin.x + off[1], origin.z + off[2]) then
					return
				end
			end
			for _, off in ipairs(offs) do
				if try_column(name, def, origin.x + off[1], origin.z + off[2], true) then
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
			if def.diag then
				-- 對角線溪流上的點：四條溪輪流、距離交錯
				local d = 110 + (k * 37) % 120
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
