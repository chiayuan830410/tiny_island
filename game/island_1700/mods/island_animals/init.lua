-- island_animals：動物屬於自然，用規則模擬，不呼叫模型（SPEC §3.6、附錄 C）。
-- 物種屬性全部用資料定義（SPECIES 表）；行為只有三種介質（地面／空中／水中）的通用迴圈。
-- 先行版範圍：外觀、移動、警戒、活動時段、浮力。吃→生育→餓死的完整循環
-- 接在身體倍速統一後補【假設期】。

island_animals = {}
local MP = core.get_modpath("island_animals")
dofile(MP .. "/grass.lua")
dofile(MP .. "/life.lua")

-- 單位：速度 m/s、警戒距離 m。active：day／night／always。
-- band：出生距島心的半徑範圍（m）；ground：可站立的地表節點。
local SPECIES = {
	deer = { zh = "梅花鹿", guide = "吃草，也吃田裡的作物；跑得快但沒耐力，追久了會累垮",
		medium = "ground", active = "day", step = 2.3,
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
		},
		count = 8, band = { 120, 380 }, ground = { grass = true, grass_dark = true } },
	-- 家畜家禽（船上帶來的，count=0：島上原本沒有）。不怕人；吃草，也吃田裡的作物
	chicken = { zh = "雞", guide = "不怕人；母雞會下蛋，掉在牠附近的地上；也吃田裡的作物",
		mesh = "bird", tex = "chicken", size = 1.4, medium = "ground", active = "day",
		cbox = { -0.2, 0, -0.2, 0.2, 0.45, 0.2 },
		wander = 0.8, flee_dist = 0, flee_speed = 0, hp = 1,
		drops = { ["island_items:chicken_meat_raw"] = 2 }, -- 1.5 公斤 × 可食 50% ÷ 0.45
		life = {
			adult_kg = { f = 1.5, m = 2.5 }, fawn_kg = 0.03, intake_frac = 0.06,
			maturity_days = 153, gestation_days = 21, mating_doy = { 1, 365 }, litter = 4,
			conceive_per_day = 0.005, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 15, recover_days = 10, move_below_frac = 0.3,
			eggs_per_year = 40, -- 傳統放養母雞（FAO：20–60）
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	pig = { zh = "豬", guide = "不怕人；一胎生得多；也吃田裡的作物",
		mesh = "deer", tex = "pig", size = 0.75, medium = "ground", active = "day",
		cbox = { -0.45, 0, -0.45, 0.45, 0.85, 0.45 },
		wander = 0.7, flee_dist = 0, flee_speed = 0, hp = 6,
		drops = { ["island_items:pork_raw"] = 105 }, -- 95 公斤 × 可食 50% ÷ 0.45
		life = {
			adult_kg = { f = 95, m = 110 }, fawn_kg = 0.9, intake_frac = 0.025,
			maturity_days = 240, gestation_days = 116, mating_doy = { 1, 365 }, litter = 9,
			conceive_per_day = 0.008, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 10 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	goat = { zh = "山羊", guide = "不怕人；吃草和嫩葉，也吃田裡的作物",
		mesh = "deer", tex = "goat", size = 0.6, medium = "ground", active = "day",
		cbox = { -0.35, 0, -0.35, 0.35, 0.8, 0.35 },
		wander = 0.9, flee_dist = 0, flee_speed = 0, hp = 3,
		drops = { ["island_items:goat_meat_raw"] = 25 }, -- 28 公斤 × 可食 40% ÷ 0.45
		life = {
			adult_kg = { f = 28, m = 35 }, fawn_kg = 1.8, intake_frac = 0.03,
			maturity_days = 242, gestation_days = 147, mating_doy = { 1, 365 }, litter = 2,
			conceive_per_day = 0.007, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 12 * 365, starve_days = 40, recover_days = 20, move_below_frac = 0.3,
		},
		count = 0, band = { 0, 1 }, ground = { grass = true, grass_dark = true, sand = true } },
	buffalo = { zh = "水牛", guide = "不怕人；吃草，吃得多，長得慢",
		mesh = "deer", tex = "buffalo", size = 1.4, medium = "ground", active = "day",
		cbox = { -0.6, 0, -0.6, 0.6, 1.5, 0.6 },
		wander = 0.6, flee_dist = 0, flee_speed = 0, hp = 12,
		drops = { ["island_items:beef_raw"] = 257 }, -- 350 公斤 × 可食 33% ÷ 0.45
		life = {
			adult_kg = { f = 350, m = 450 }, fawn_kg = 30, intake_frac = 0.022,
			maturity_days = 1000, gestation_days = 330, mating_doy = { 1, 365 }, litter = 1,
			conceive_per_day = 0.004, mate_range = 60, mate_min_cond = 0.5, birth_min_cond = 0.3,
			max_age_days = 20 * 365, starve_days = 50, recover_days = 30, move_below_frac = 0.3,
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

local STEP_LOW = 1.1 -- 一般走獸跨得過的高度（格）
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

-- 死亡：留下肉（依體重與肥瘦）、從世界移除
function island_animals.die(le, def, cause)
	local p = le.object:get_pos()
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
	le._flee = 3.0
	if le._hp <= 0 then
		island_animals.die(le, def, "被獵殺")
		return true, def.zh
	end
	return false, def.zh
end

local function is_liquid_at(p)
	local def = core.registered_nodes[core.get_node(p).name]
	return def and def.liquidtype and def.liquidtype ~= "none"
end

local function is_day()
	local tod = core.get_timeofday()
	return tod > 0.23 and tod < 0.77
end

-- 介質通用行為
local function animal_step(self, dtime)
	local def = SPECIES[self._sp]
	local obj = self.object
	local pos = obj:get_pos()
	if not pos then
		return
	end
	island_core.keep_loaded(self, pos)
	if def.life and not island_animals.life_tick(self, def) then
		return -- 這一步裡死了
	end
	self._timer = (self._timer or 0) - dtime * island_speed.simmult()
	self._flee = math.max(0, (self._flee or 0) - dtime * island_speed.simmult())
	local mv = island_speed.movemult() -- 移動倍率（有上限）
	local v = obj:get_velocity()

	-- 介質物理
	if def.medium == "ground" then
		if is_liquid_at(vector.offset(pos, 0, 0.3, 0)) then
			obj:set_acceleration({ x = 0, y = 3.0, z = 0 }) -- 浮力：會游泳
		else
			obj:set_acceleration({ x = 0, y = -9.8, z = 0 })
		end
	elseif def.medium == "water" then
		obj:set_acceleration({ x = 0, y = 0, z = 0 })
		if not is_liquid_at(pos) then -- 離水：掉回去
			obj:set_acceleration({ x = 0, y = -9.8, z = 0 })
		end
	end

	-- 非活動時段：歸於靜止（空中的回到棲點附近才停）
	local active = def.active == "always"
		or (def.active == "day" and is_day()) or (def.active == "night" and not is_day())
	if not active then
		if def.medium == "air" then
			local home = self._home
			if vector.distance(pos, home) > 2 then
				local dir = vector.direction(pos, home)
				obj:set_yaw(core.dir_to_yaw(dir))
				obj:set_velocity(vector.multiply(dir, def.wander))
			else
				obj:set_velocity({ x = 0, y = 0, z = 0 })
			end
		else
			obj:set_velocity({ x = 0, y = v.y, z = 0 })
		end
		return
	end

	-- 警戒：人與玩家都算（動物分不出誰是誰）
	if def.flee_dist > 0 then
		local threat
		for _, o in ipairs(core.get_objects_inside_radius(pos, def.flee_dist)) do
			local le = o:get_luaentity()
			if o:is_player() or (le and le.name == "island_actors:person") then
				threat = o:get_pos()
				break
			end
		end
		if threat then
			local away = vector.direction(threat, pos)
			away.y = (def.medium == "air") and 0.5 or 0
			obj:set_yaw(core.dir_to_yaw(away))
			-- 衝刺體力：用完只能小跑（被追垮的那一刻）
			self._wind = math.max(0, (self._wind or def.sprint or 6)
				- dtime * island_speed.simmult())
			local spd = (self._wind > 0 and def.flee_speed or def.flee_speed * 0.4) * mv
			local vel = vector.multiply(vector.normalize(away), spd)
			if def.medium == "ground" then
				vel.y = v.y
			end
			obj:set_velocity(vel)
			self._flee = 2.5
			return
		end
	end
	-- 沒在逃就回氣
	self._wind = math.min(def.sprint or 6,
		(self._wind or def.sprint or 6) + 0.3 * dtime * island_speed.simmult())
	if self._flee > 0 then
		return
	end

	-- 遊蕩（依介質）
	if self._timer <= 0 then
		self._timer = 5 + math.random() * 9
		if math.random() < 0.55 then
			local ang = math.random() * 2 * math.pi
			self._dir = { x = math.cos(ang), y = 0, z = math.sin(ang) }
			if def.medium == "air" then
				self._dir.y = (math.random() - 0.45) * 0.5
			end
			-- 離家太遠就往回（魚困在自己那段溪、其他動物有活動圈）
			local leash = def.medium == "water" and 8 or 40
			if vector.distance(pos, self._home) > leash then
				self._dir = vector.direction(pos, self._home)
			end
		else
			self._dir = nil
		end
	end
	if self._dir then
		if def.medium == "water"
			and not is_liquid_at(vector.add(pos, vector.multiply(self._dir, 0.7))) then
			self._dir = vector.multiply(self._dir, -1) -- 碰到岸就折返
		end
		obj:set_yaw(core.dir_to_yaw(self._dir))
		local vel = vector.multiply(self._dir, def.wander * mv)
		if def.medium == "ground" then
			vel.y = v.y
			-- 卡住：跳得高的（鹿）小跳過去；其餘的掉頭（不然一跳就翻過竹籬，SPEC §3.6 跨得過多高）
			if vector.length({ x = v.x, y = 0, z = v.z }) < 0.1 then
				if def.step then
					vel.y = 4.5
				else
					self._dir = vector.multiply(self._dir, -1)
				end
			end
		end
		obj:set_velocity(vel)
	else
		if def.medium == "ground" then
			obj:set_velocity({ x = 0, y = v.y, z = 0 })
		else
			obj:set_velocity({ x = 0, y = 0, z = 0 })
		end
	end
end

for name, def in pairs(SPECIES) do
	core.register_entity("island_animals:" .. name, {
		initial_properties = {
			visual = "mesh",
			mesh = "island_" .. (def.mesh or name) .. ".obj",
			visual_size = { x = def.size or 1, y = def.size or 1, z = def.size or 1 },
			textures = { "island_" .. (def.tex or def.mesh or name) .. ".png" },
			physical = true,
			collisionbox = def.cbox,
			-- 跨得過多高：鹿跟人一樣 2.3；其餘 STEP_LOW（一格半的竹籬過不去）。SPEC §3.6
			stepheight = def.medium == "ground" and (def.step or STEP_LOW) or 0,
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
			end
			if def.life or def.school then
				self._id = rec.id or new_id()
				tracked[self._id] = self
			end
			self._timer = 0
			self._flee = 0
			local p = self.object:get_pos()
			self._home = rec.home or p
			island_core.keep_loaded(self, p)
			if def.medium == "ground" then
				self.object:set_acceleration({ x = 0, y = -9.8, z = 0 })
			end
		end,
		on_step = animal_step,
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
