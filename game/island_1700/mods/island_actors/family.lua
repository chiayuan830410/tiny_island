-- 生育、懷孕、生產、孩子（SPEC §4.7、D38、D39）。
-- 這裡只有身體與世界的規則：同房要雙方都表示才成立、懷不懷得上由身體狀況＋固定種子亂數算、
-- 孩子沒有人餵會餓會渴。要不要生、要不要養、取什麼名字，都不在這裡（第一原則）。
-- 「每天擲一次」「新生的是男是女」「幾歲多重」跟牲口共用一份（island_core/repro.lua）。

island_family = {}

local DAY_S = 86400

-- 可調的數字集中在這裡；出處與可信度見 SPEC 附錄 D「生育與成長」
local F = {
	-- 同房（lie_with）
	adult_years = 18,        -- 幾歲以上同房才成立（歲）【建議：不是身體的規則，是這個模擬不演未成年人這件事的界線】
	consent_s = 3600,        -- 一方表示之後，另一方多久內也表示才算數（模擬秒）【假設】
	lie_s = 900,             -- 同房花多久（模擬秒；15 分鐘）【假設】
	reach_m = 2.5,           -- 要走到對方這麼近（公尺；跟遞東西同一個距離）
	-- 受孕
	cycle_days = 28,         -- 月經週期（天）【假設：取常見的平均】
	ovulation_day = 14,      -- 週期的第幾天排卵（0 起算）【假設】
	fertile_days = 6,        -- 排卵前 5 天到排卵當天（Wilcox 1995）
	p_window = { 0.10, 0.33 }, -- 可孕窗頭一天、排卵當天同房的受孕機率（Wilcox 1995）；中間線性內插【假設】
	-- 年紀對受孕的影響（從這個歲數起，乘幾成）
	age_factor = {
		{ 0, 0 },
		{ 18, 0.5 },   -- 初經後頭幾年一半以上的週期不排卵（Rosenfield 2013；初經約 16.5 歲，1840 年歐洲）
		{ 20, 0.75 },  -- 初經後第五年約 75% 的週期有排卵（同上）
		{ 22, 1.0 },
		{ 36, 0.74 },  -- Hutterites 不孕比例：35 歲以下 10%、36–40 歲 33%、41–45 歲 87.5% →（1−不孕）÷0.9
		{ 41, 0.14 },
		{ 46, 0.05 },  -- 【假設】
		{ 50, 0 },     -- 停經年齡中位約 50 歲
	},
	ovulate_min_reserve = 0.45, -- 熱量儲備低於上限的幾成就不排卵【假設：跟「肚子很餓」的警報同一條線】
	-- 產後
	no_nursing_back_days = 53,  -- 沒有餵奶，產後幾天恢復排卵（Bongaarts & Potter 1983 的式子代 0 個月＝1.75 個月）
	nursing_block_days = 182,   -- 一直在餵奶，產後這麼多天內不排卵（Bellagio 共識：六個月內 98%）
	nursing_back_per_cycle = 0.08, -- 之後還在餵奶，每 28 天恢復排卵的機率【假設：讓餵到兩歲的人中位約 14 個月恢復】
	-- 懷孕
	gestation_mean = 267, gestation_sd = 10, gestation_min = 247, gestation_max = 284, -- 受孕到生產（天；Jukic 2013）
	extra_kcal_day = { { 0, 85 }, { 92, 285 }, { 183, 475 } }, -- 懷孕第幾天起，每天多燒幾大卡（FAO/WHO/UNU 2004）
	extra_water_l_day = 0.3,  -- 懷孕每天多要幾公升水（EFSA 2010）
	early_loss = 0.22,        -- 受孕後 early_loss_days 天內流掉的比例（本人還不知道；Wilcox 1988）
	early_loss_days = 28,
	-- 之後到 loss_until_day 流產的比例，看母親幾歲（Nybo Andersen 2000）
	loss_by_age = { { 0, 0.106 }, { 20, 0.089 }, { 25, 0.095 }, { 30, 0.120 }, { 35, 0.197 }, { 40, 0.408 }, { 45, 0.747 } },
	loss_mid_day = 70,        -- 這一天以前發生其中的 loss_before_mid【假設：多數流產在懷孕頭三個月】
	loss_before_mid = 0.8,
	loss_until_day = 126,
	-- 本人的感覺、別人看得出來的樣子：受孕後第幾天起（到第幾天止）
	feel = {
		{ from = 15, to = 98, text = "月事遲了，一直沒有來" },
		{ from = 28, to = 84, text = "一早起來反胃想吐" },      -- 孕吐：懷孕第 6–14 週（衛教資料）
		{ from = 98, to = 196, text = "肚子隆起來了" },          -- 【假設】
		{ from = 112, text = "肚子裡有東西在動" },               -- 胎動：初產婦第 16–18 週（同上）
		{ from = 196, text = "肚子很大，彎腰、走動都吃力" },     -- 【假設】
	},
	look = { { from = 126, to = 196, text = "肚子隆起" }, { from = 196, text = "肚子很大" } }, -- 【假設：查不到】
	-- 生產
	labor_hours = { first = 6, later = 4 }, -- 陣痛到生下來（小時）：Zhang 2010 初產婦活躍期＋第二產程中位約 6 小時；經產婦【假設】
	stillbirth = 0.045,       -- 每次生產死產的機率（前現代英格蘭每千次出生 40–60；Woods 2009、Galley）
	maternal_death = 0.0134,  -- 每次生產產婦死亡的機率（英格蘭 1700–24；Wrigley 等 1997 表 6.29）
	after_birth_fatigue = 0.9, -- 剛生完有多累（0–1）【假設】
	boy_per_100_girls = 105,  -- 出生性別比
	-- 奶
	milk_kcal_day = 520,      -- 一個女人一天最多出多少奶（大卡）：傳統社會約 780 克／天（FAO 2004）× 每克 0.67 大卡
	milk_kcal_per_l = 670,    -- 一公升奶多少大卡（FAO 2004：2.8 kJ/g；這次沒有重新核對）
	milk_efficiency = 0.8,    -- 身體把吃進去的熱量變成奶的效率（FAO 2004；這次沒有重新核對）
	milk_dry_days = 14,       -- 多久沒有孩子吃奶，奶就退了（天）【假設】
	nurse_below = 0.78,       -- 孩子的熱量儲備低於上限的幾成就要吃奶【假設】
	nurse_to = 0.85,          -- 一次吃到幾成【假設】
	-- 孩子
	solid_years = 5 / 12,     -- 幾歲起吃得下別的東西（歲；傳統社會平均 5 個月，Sellen 2001）
	wean_years = 29 / 12,     -- 吃奶吃到幾歲（歲；傳統社會平均 29 個月，Sellen 2001）
	walk_years = 1.0,         -- 幾歲會自己走（歲；WHO：中位 12.0 個月）
	brain_years = 3.0,        -- 幾歲會說話、接上模型（歲；CDC 里程碑：三歲能來回對話、別人多半聽得懂）
	child_step_s = 60,        -- 孩子的身體規則多久看一次（模擬秒）
	cry_again_s = 1800,       -- 一直沒人理，隔多久再哭一次讓人聽到（模擬秒）【假設】
	sleep_at = 0.6,           -- 睏到多少就睡（0–1）【假設】
	follow_gap_m = 3,         -- 離跟著的大人超過這麼遠就跟上去（公尺）
	follow_see_m = 24,        -- 大人在這麼近以內才跟得上（公尺；跟「一定看得到人」同一個距離）
	-- 交孩子：兩個人要伸手搆得到（公尺；跟所有「伸手」的動作同一個數，refs.lua 的 NEAR_M）。
	-- 以前寫死 4 m、又會先走過去；D70 之後不走過去，遠了照實回報
	hand_over_m = island_refs.NEAR_M,
	familiar_days = 30,       -- 在孩子身邊（聽得到說話的距離內）待過這麼多天的人，孩子會說話時認得【假設】
	name_max_chars = 8,       -- 名字最多幾個字
}
island_family.CFG = F

-- 固定種子亂數的鹽（每件事一個，互不相干）
local SALT = { cycle = 5101, conceive = 5102, gest1 = 5103, gest2 = 5104, early = 5105, loss = 5106,
	still = 5107, maternal = 5108, sex = 5109, model = 5111, back = 5112 }

local function now_day()
	return island_clock.now() / DAY_S
end

-- 幾歲（小數）。島上出生的人照出生日算；登島那一代照出發時的歲數加上過了幾年
function island_actors.age_years(st)
	if st.born_day then
		return (now_day() - st.born_day) / 365
	end
	return st.age and (st.age + island_clock.years_since_landing()) or nil
end

-- 「幾歲」的寫法：不到一歲講幾個月
function island_actors.age_text(st)
	local y = island_actors.age_years(st)
	if not y then
		return nil
	end
	if y < 1 then
		return math.max(0, math.floor(y * 12)) .. " 個月"
	end
	return math.floor(y) .. " 歲"
end

-- 他自己認的名字（還沒取名的孩子沒有）
function island_actors.self_name(st)
	return st.named == false and "一個還沒有名字的孩子" or st.name
end

-- 還不會說話、沒接模型的孩子
local function is_small(st)
	return st.born_day ~= nil and not st.brain and island_actors.age_years(st) < F.brain_years
end
island_family.is_small = is_small

-- 不認識的人看起來是什麼（照年紀；SPEC §4.2）
-- 小的照年紀分嬰兒、幼兒、小孩；再大的只看得出性別與大概年紀（跟遺體同一個講法，island_actors.looks_of）
local LOOK_BY_AGE = { { 0, "一個嬰兒" }, { 1, "一個幼兒" }, { 3, "一個小孩" } }
local LOOK_GROWN_FROM = 15 -- 滿幾歲起照大人的講法（歲）
function island_family.stranger_word(st)
	local y = island_actors.age_years(st)
	if y and y < LOOK_GROWN_FROM then
		return island_repro.band(LOOK_BY_AGE, y) or "一個陌生人"
	end
	local kind, age_note = island_actors.looks_of(st.sex, y)
	return "一個陌生" .. (kind or "人") .. (age_note and ("，" .. age_note) or "")
end

-- 把睡著的人弄醒（名牌上的「（睡著）」一起拿掉；躺平的姿勢由 step() 恢復）
local function rouse(st, why)
	if st.act.kind == "sleep" then
		st.act = { kind = "idle" }
		if st.obj and st.obj:get_pos() then
			st.obj:set_properties({ nametag = island_actors.label(st) })
		end
		st.wake = why
	else
		st.wake = st.wake or why
	end
end

-- ------------------------------------------------------------------
-- 名冊：每個跟生育有關的人（父、母、孩子）是誰生的、血統成分、實際用的模型。
-- 人死了紀錄還在——後代的血統要往上查。存在世界資料夾，重開機接續（SPEC §9）
-- ------------------------------------------------------------------
local storage = core.get_mod_storage()
local people = core.deserialize(storage:get_string("people") or "") or {}
island_family.people = people

local function save_people()
	storage:set_string("people", core.serialize(people))
end

-- 生育紀錄（SPEC §4.7「紀錄」）：角色不知道的事（懷上了沒有、父親是誰），事後要找得回因果。
-- 每件事寫三個地方：伺服器 log 一行、世界資料夾的 events.jsonl、存檔（重開機還在）
local history = core.deserialize(storage:get_string("history") or "") or {}
island_family.history = history

-- 一個人在紀錄裡的寫法：編號＋名字（死了、不在場的從名冊查）
local function who(id)
	if not id then
		return nil
	end
	local st = island_actors.get(id)
	local rec = people[id]
	return { id = id, name = st and st.name or rec and rec.name or nil }
end

local function record(kind, data)
	island_core.event(kind, data) -- 會補上 k、day、hour、t
	core.log("action", "[family] " .. core.write_json(data))
	history[#history + 1] = data
	storage:set_string("history", core.serialize(history))
end
island_family.record = record

-- 存檔裡的生育紀錄原文（自動測試核對存檔用）
function island_family.saved_history()
	return storage:get_string("history")
end

-- 存檔裡的名冊原文（自動測試核對存檔用）
function island_family.saved_people()
	return storage:get_string("people")
end

local function enroll(st)
	local rec = people[st.id] or {}
	rec.name, rec.sex, rec.born_day = st.name, st.sex, st.born_day
	rec.father, rec.mother = st.father, st.mother
	rec.blood, rec.model = st.blood, st.brain
	people[st.id] = rec
	save_people()
	return rec
end
island_family.enroll = enroll

-- ------------------------------------------------------------------
-- 受孕
-- ------------------------------------------------------------------
local function age_factor(years)
	return island_repro.band(F.age_factor, years) or 0
end
island_family.age_factor = age_factor

-- 這個女人這一天在週期的第幾天、是第幾個週期
local function cycle_of(id, day)
	local d = day + math.floor(island_clock.rand(id, SALT.cycle) * F.cycle_days)
	return d % F.cycle_days, math.floor(d / F.cycle_days)
end
island_family.cycle_of = cycle_of

-- 週期的這一天同房，受孕的機率（不看年紀與身體）
local function p_cycle_day(cday)
	local first = F.ovulation_day - (F.fertile_days - 1)
	if cday < first or cday > F.ovulation_day then
		return 0
	end
	return island_repro.curve({ { first, F.p_window[1] }, { F.ovulation_day, F.p_window[2] } }, cday)
end
island_family.p_cycle_day = p_cycle_day

-- 身體現在會不會排卵（不會＝怎麼同房都懷不上）
local function ovulating(st)
	if st.preg or st.anov then
		return false
	end
	return not st.body or st.body.reserve / st.body.cap >= F.ovulate_min_reserve
end
island_family.ovulating = ovulating

local function gestation_days(id, cycle)
	-- 兩個均勻亂數換成常態（Box–Muller）
	local u1 = math.max(1e-9, island_clock.rand(id * 1000 + cycle, SALT.gest1))
	local u2 = island_clock.rand(id * 1000 + cycle, SALT.gest2)
	local z = math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
	return math.max(F.gestation_min, math.min(F.gestation_max, F.gestation_mean + F.gestation_sd * z))
end

-- 一男一女同房之後：懷上了沒有。一個週期只擲一次（同一個週期同房幾次都是同一個數，
-- 所以週期裡最接近排卵日的那一次算數）。程式不告訴任何人結果
-- 回傳這一次是怎麼算的（整份寫進紀錄）：週期、機率、抽到的數、結果
function island_family.conceive_roll(woman, day)
	local cday, cycle = cycle_of(woman.id, day)
	local roll = { cycle = cycle, cycle_day = cday, ovulating = ovulating(woman), conceived = false }
	if not roll.ovulating then
		roll.why = woman.preg and "懷著孕" or woman.anov and "產後還沒恢復" or "熱量儲備太低"
		return roll
	end
	roll.age_factor = age_factor(island_actors.age_years(woman) or 0)
	roll.p = p_cycle_day(cday) * roll.age_factor
	roll.u = island_clock.rand(woman.id * 1000 + cycle, SALT.conceive)
	roll.conceived = roll.u < roll.p
	return roll
end

function island_family.would_conceive(woman, day)
	return island_family.conceive_roll(woman, day).conceived
end

-- 回傳 懷上了沒有, 那一次是怎麼算的
function island_family.try_conceive(woman, man)
	local roll = island_family.conceive_roll(woman, math.floor(now_day()))
	if not roll.conceived then
		return false, roll
	end
	local days = gestation_days(woman.id, roll.cycle)
	woman.preg = { day0 = now_day(), father = man.id, due = now_day() + days }
	woman.fam_day = math.floor(now_day())
	enroll(woman)
	enroll(man)
	record("conception", { mother = who(woman.id), father = who(man.id), roll = roll, gestation_days = days })
	return true, roll
end

-- ------------------------------------------------------------------
-- 同房（SPEC §4.3 lie_with）：雙方各自表示才成立
-- ------------------------------------------------------------------
local function label_of(st, other)
	return st.known[other.id] or island_family.stranger_word(other)
end

local function lie_done(st, other)
	st.wake = "跟" .. label_of(st, other) .. "同房了"
	st.consent = nil
end

-- st 已經走到 other 身邊。回傳 true＝成立了（兩個人都開始了）
function island_family.lie_with(st, other)
	st.act = { kind = "idle" }
	local label = label_of(st, other)
	local ya, yb = island_actors.age_years(st), island_actors.age_years(other)
	if (ya and ya < F.adult_years) or (yb and yb < F.adult_years) then
		st.wake = (ya and ya < F.adult_years) and "年紀還小，沒有成立" or (label .. "年紀還小，沒有成立")
		return false
	end
	if other.act.kind == "sleep" then
		st.wake = label .. "睡著了，沒有表示"
		return false
	end
	local now = island_clock.now()
	local back = other.consent
	if back and back.to == st.id and back.until_s >= now then
		other.consent = nil
		st.act = { kind = "busy", effort = island_actors.EFFORT.lie_with, left = F.lie_s, pose = "lie", state = "stand", done = function(st2)
			lie_done(st2, other)
			-- 一男一女才可能懷上；懷上了沒有，誰都不會被告知
			local woman = st2.sex == "女" and st2 or other.sex == "女" and other or nil
			local man = st2.sex == "男" and st2 or other.sex == "男" and other or nil
			local roll
			if woman and man and not woman.dead and not man.dead then
				roll = select(2, island_family.try_conceive(woman, man))
			end
			local p = island_actors.pos_of(st2)
			-- 同房這一筆寫在懷上那一筆之後也無妨：兩筆都帶同一份 roll
			record("lie_with", { a = who(st2.id), b = who(other.id), roll = roll,
				pos = p and { x = math.floor(p.x), y = math.floor(p.y), z = math.floor(p.z) } or nil })
		end }
		other.queue, other.path = nil, nil
		other.act = { kind = "busy", effort = island_actors.EFFORT.lie_with, left = F.lie_s, pose = "lie", state = "stand", done = function(o2)
			lie_done(o2, st)
		end }
		return true
	end
	st.consent = { to = other.id, until_s = now + F.consent_s }
	local from = label_of(other, st)
	other.heard = other.heard or {}
	other.heard[#other.heard + 1] = from .. "向我表示想同房"
	if #other.heard > 10 then
		table.remove(other.heard, 1)
	end
	other.wake = other.wake or "有人向我表示想同房"
	st.wake = "向" .. label .. "表示了想同房；他還沒有同樣表示"
	return false
end

-- ------------------------------------------------------------------
-- 抱孩子（SPEC §4.3：pick_up／put_down／give 的對象是孩子）
-- ------------------------------------------------------------------
local function carried_list(st)
	local out = {}
	for _, id in ipairs(st.carrying or {}) do
		local c = island_actors.get(id)
		if c and not c.dead and c.carried_by == st.id then
			out[#out + 1] = c
		end
	end
	return out
end
island_family.carried = carried_list

-- 抱著的孩子一共多重（算進負重，SPEC §3.5.1）
function island_family.carried_kg(st)
	local kg = 0
	for _, c in ipairs(carried_list(st)) do
		kg = kg + (c.body and c.body.weight or 0)
	end
	return kg
end

local function detach(child)
	local carrier = child.carried_by and island_actors.get(child.carried_by)
	if carrier and carrier.carrying then
		for i, id in ipairs(carrier.carrying) do
			if id == child.id then
				table.remove(carrier.carrying, i)
				break
			end
		end
	end
	child.carried_by = nil
end

local function attach(st, child)
	detach(child)
	st.carrying = st.carrying or {}
	st.carrying[#st.carrying + 1] = child.id
	child.carried_by = st.id
	child.follow = st.id -- 孩子跟著最後抱他的人
	child.queue, child.path = nil, nil
	if child.act.kind ~= "sleep" then
		child.act = { kind = "idle" }
	end
	island_actors.release_loaded(child) -- 抱著的孩子跟著大人，不另外鎖區塊
end

-- 把孩子放到地上（抱他的人腳邊）
local function set_down(child)
	local carrier = child.carried_by and island_actors.get(child.carried_by)
	local pos = carrier and island_actors.pos_of(carrier)
	detach(child)
	if pos and child.obj and child.obj:get_pos() then
		child.obj:set_pos(pos)
		child.last_pos = pos
	end
end
island_family.set_down = set_down

function island_family.carry(st, child)
	st.act = { kind = "idle" }
	local label = label_of(st, child)
	if child.dead or not is_small(child) then
		st.wake = label .. "不是抱得起來的孩子"
		return false
	end
	if child.carried_by == st.id then
		st.wake = label .. "已經抱在身上了"
		return false
	end
	if child.carried_by then
		st.wake = label .. "在別人身上抱著，沒有抱過來"
		return false
	end
	if st.body and island_actors.free_kg(st) < child.body.weight then
		st.wake = "身上的東西已經重得拿不動了，抱不起" .. label
		return false
	end
	attach(st, child)
	st.wake = "把" .. label .. "抱了起來"
	return true
end

function island_family.put_down(st, child)
	st.act = { kind = "idle" }
	set_down(child)
	st.wake = "把" .. label_of(st, child) .. "放在腳邊的地上"
end

function island_family.hand_over(st, child, other)
	st.act = { kind = "idle" }
	local label, who = label_of(st, child), label_of(st, other)
	local pos, op = island_actors.pos_of(st), island_actors.pos_of(other)
	if not op or vector.distance(pos, op) >= F.hand_over_m then
		st.wake = who .. "走開了，孩子還在自己身上"
	elseif other.act.kind == "sleep" then
		st.wake = who .. "睡著了，孩子還在自己身上"
	elseif is_small(other) then
		st.wake = who .. "還太小，抱不了孩子"
	elseif other.body and island_actors.free_kg(other) < child.body.weight then
		st.wake = who .. "身上的東西已經重得拿不動了，孩子還在自己身上"
	else
		attach(other, child)
		st.wake = "把" .. label .. "交給了" .. who
		island_actors.remember(other, label_of(other, st) .. "把" .. label_of(other, child) .. "交給我抱")
	end
end

-- 【相容，待收尾移除】對象欄照字講的是哪個孩子：先照自己記得的稱呼；沒有稱呼的用「孩子、嬰兒」這類字指——
-- 身上抱著的先，其次看得到的裡面最近的（世界替他挑：D70 之前的做法）。mine＝只找自己抱著的。
-- 只剩 perceive.lua 舊的分派（子任務 1）在叫；孩子是人，改成寫他的編號之後整段刪
local CHILD_WORDS = { "孩子", "嬰兒", "幼兒", "小孩", "娃" }
function island_family.find_child(st, text, mine)
	if not text or text == "" then
		return nil
	end
	local pos = island_actors.pos_of(st)
	local best, blen
	for _, c in pairs(island_actors.all()) do
		local label = st.known[c.id]
		if c.id ~= st.id and is_small(c) and label and text:find(label, 1, true)
			and (not mine or c.carried_by == st.id) and (not blen or #label > blen) then
			best, blen = c, #label
		end
	end
	if best then
		return best
	end
	local said = false
	for _, w in ipairs(CHILD_WORDS) do
		said = said or text:find(w, 1, true) ~= nil
	end
	if not said then
		return nil
	end
	local near, nd
	for _, c in pairs(island_actors.all()) do
		local cp = c.id ~= st.id and is_small(c) and island_actors.pos_of(c)
		if cp and (not mine or c.carried_by == st.id) then
			local d = c.carried_by == st.id and -1 or vector.distance(pos, cp)
			if d <= F.follow_see_m and (not nd or d < nd) then
				near, nd = c, d
			end
		end
	end
	return near
end

-- ------------------------------------------------------------------
-- 取名（SPEC §4.7）：程式不替孩子取名。大人說話時在 name_child 欄寫了名字，聽到的人就這樣叫他；
-- 孩子自己認的名字＝生他的人頭一個取的（生他的人都不在了，才是頭一個這樣叫他的人取的）
-- ------------------------------------------------------------------
local function utf8_len(s)
	local _, n = s:gsub("[\1-\127\194-\244][\128-\191]*", "")
	return n
end

function island_family.name_child(st, child, name, heard_by)
	name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" or utf8_len(name) > F.name_max_chars or child.named ~= false and not is_small(child) then
		return false
	end
	st.known[child.id] = name
	for id in pairs(heard_by or {}) do
		local o = island_actors.get(id)
		if o and o.id ~= child.id then
			o.known[child.id] = name
		end
	end
	local own = false
	if child.named == false then
		local parent_alive = false
		for _, pid in ipairs({ child.mother, child.father }) do
			local p = pid and island_actors.get(pid)
			parent_alive = parent_alive or (p ~= nil and not p.dead)
		end
		if st.id == child.mother or st.id == child.father or not parent_alive then
			child.name, child.named, own = name, true, true
			enroll(child)
			if child.obj and child.obj:get_pos() then
				child.obj:set_properties({ nametag = island_actors.label(child) })
			end
			core.chat_send_all("※ " .. island_actors.tag(st) .. " 替孩子 #" .. child.id .. " 取名「" .. name .. "」")
		end
	end
	record("child_named", { child = who(child.id), name = name, by = who(st.id), own = own })
	return true
end

-- ------------------------------------------------------------------
-- 懷孕：每過一天看一次（時鐘一次跳好幾天就一天一天補）
-- ------------------------------------------------------------------
local function clinical_loss_per_day(years, d)
	local total = island_repro.band(F.loss_by_age, years) or 0
	local first = total * F.loss_before_mid
	if d <= F.loss_mid_day then
		return island_repro.per_day(first, F.loss_mid_day - F.early_loss_days)
	end
	return island_repro.per_day((total - first) / (1 - first), F.loss_until_day - F.loss_mid_day)
end
island_family.clinical_loss_per_day = clinical_loss_per_day

local function end_pregnancy(st)
	st.preg = nil
	if st.body then
		st.body.extra_kcal_day, st.body.extra_water_l_day = 0, 0
	end
end

-- 回傳 true＝這一胎沒了
local function pregnancy_day(st, day)
	local d = day - math.floor(st.preg.day0)
	if d < 1 or d > F.loss_until_day then
		return false
	end
	if d <= F.early_loss_days then
		local p = island_repro.per_day(F.early_loss, F.early_loss_days)
		if island_repro.chance(st.id, day, SALT.early, p) then
			-- 本人還不知道有過這一胎：什麼感覺都沒有，只是月事照來
			record("early_loss", { mother = who(st.id), father = who(st.preg.father), day_of = d, p = p })
			end_pregnancy(st)
			return true
		end
		return false
	end
	local p = clinical_loss_per_day(island_actors.age_years(st) or 0, d)
	if island_repro.chance(st.id, day, SALT.loss, p) then
		record("miscarriage", { mother = who(st.id), father = who(st.preg.father), day_of = d, p = p })
		core.chat_send_all("※ " .. island_actors.tag(st) .. " 流產了（懷孕第 " .. d .. " 天）")
		end_pregnancy(st)
		-- 只講身體的感覺，不講這是什麼
		rouse(st, "肚子一陣絞痛，下面流了很多血")
		return true
	end
	return false
end

-- ------------------------------------------------------------------
-- 生產
-- ------------------------------------------------------------------
local function blood_of(id)
	local st = id and island_actors.get(id)
	return st and st.blood or (id and people[id] and people[id].blood) or nil
end

-- 孩子出生在母親懷裡
local function new_child(mother, father_id)
	local pos = island_actors.pos_of(mother)
	local child = island_actors.spawn(mother.name .. "的孩子", pos, mother.skin)
	if not child then
		core.log("error", "[family] " .. mother.name .. " 的孩子放不進世界")
		return nil
	end
	child.sex = island_repro.is_female(child.id, SALT.sex, 100 / (100 + F.boy_per_100_girls)) and "女" or "男"
	child.born_day, child.named = now_day(), false
	child.mother, child.father = mother.id, father_id
	child.blood = island_lineage.mix(blood_of(father_id), blood_of(mother.id))
	island_actors.attach_body(child, island_body.GROWTH.weight(child.sex, 0), 0)
	island_body.grow(child.body, child.sex, 0)
	child.fam_day = math.floor(now_day())
	child.wake = nil
	mother.known[child.id] = "我的孩子"
	attach(mother, child)
	enroll(child)
	return child
end

local function give_birth(st)
	local day = math.floor(now_day())
	local father = st.preg.father
	end_pregnancy(st)
	st.births = (st.births or 0) + 1
	st.last_birth_day = now_day()
	st.anov = true
	st.milk_until = now_day() + F.milk_dry_days
	if st.body then
		st.body.fatigue = math.max(st.body.fatigue, F.after_birth_fatigue)
	end
	rouse(st, nil)
	local stillborn = island_repro.chance(st.id, day, SALT.still, F.stillbirth)
	local child = not stillborn and new_child(st, father) or nil
	if child then
		st.wake = "孩子生下來了，是個" .. (child.sex == "男" and "男嬰" or "女嬰") .. "，抱在懷裡"
		record("birth", { mother = who(st.id), father = who(father), child = who(child.id), sex = child.sex,
			blood = child.blood, nth = st.births })
		core.chat_send_all(("※ %s 生下了一個%s（#%d）"):format(island_actors.tag(st), child.sex == "男" and "男嬰" or "女嬰", child.id))
	else
		st.milk_until = nil
		st.wake = "孩子生下來了，沒有氣息，也沒有哭"
		record("stillbirth", { mother = who(st.id), father = who(father), nth = st.births })
		core.chat_send_all("※ " .. island_actors.tag(st) .. " 生下的孩子是死產")
	end
	island_actors.remember(st, st.wake)
	if island_repro.chance(st.id, day, SALT.maternal, F.maternal_death) then
		record("maternal_death", { mother = who(st.id), child = child and who(child.id) or nil })
		island_actors.die(st, "難產")
	end
end
island_family.give_birth = give_birth

-- ------------------------------------------------------------------
-- 孩子會說話了：接上模型（SPEC §4.7）
-- ------------------------------------------------------------------
local function hook_up(child)
	local u = island_clock.rand(child.id, SALT.model)
	local model = island_lineage.draw(child.blood, u)
	if not model then
		if not child.no_model_logged then
			child.no_model_logged = true
			record("child_brain", { child = who(child.id), blood = child.blood, u = u,
				seed = { id = child.id, salt = SALT.model }, why = "血統裡沒有可用的模型（D21）" })
			core.log("error", "[family] " .. child.name .. "#" .. child.id .. " 的血統裡沒有可用的模型，接不上大腦")
		end
		return false
	end
	if child.carried_by then
		set_down(child)
	end
	-- 認得誰：生他的人、從小在身邊的人（用那個人的名字）
	local mother = child.mother and island_actors.get(child.mother)
	local mname = mother and not mother.dead and mother.name or (people[child.mother or 0] or {}).name
	child.known = {}
	local mates, years = {}, island_clock.years_since_landing()
	for id, days in pairs(child.familiar or {}) do
		local o = island_actors.get(id)
		if o and not o.dead and days >= F.familiar_days and o.named ~= false then
			child.known[o.id] = o.name
			if o.id ~= child.mother then
				mates[#mates + 1] = { name = o.name, sex = o.sex,
					age = math.floor(island_actors.age_years(o) or 0) - years }
			end
		end
	end
	if mother and not mother.dead then
		child.known[mother.id] = mother.name
	end
	table.sort(mates, function(a, b) return a.name < b.name end)
	child.relation = "在這座島上出生" .. (mname and ("；生你的人是" .. mname) or "")
	child.mates, child.mates_title = mates, "從小就在你身邊的人"
	child.memory, child.heard, child.familiar = {}, {}, nil
	child.crying, child.follow = nil, nil
	child.act = { kind = "idle" }
	child.wake = nil
	if island_actors.brain_enable then
		if not island_actors.brain_enable(child, model) then
			return false
		end
	else
		child.brain = model -- 沒有大腦服務的環境（自動測試）：只記下抽到哪個模型
	end
	enroll(child)
	record("child_brain", { child = who(child.id), blood = child.blood, model = model, u = u,
		seed = { id = child.id, salt = SALT.model } })
	core.chat_send_all(("※ %s 會說話了，接上模型 %s"):format(island_actors.tag(child), model))
	return true
end
island_family.hook_up = hook_up

-- ------------------------------------------------------------------
-- 孩子的身體規則（還沒接模型的）：吃奶、哭、睡、跟著大人
-- ------------------------------------------------------------------
-- 有奶的女人
local function has_milk(st)
	return st.sex == "女" and st.milk_until ~= nil and now_day() <= st.milk_until
end
island_family.has_milk = has_milk

-- 孩子在抱他的人身上吃奶。奶的熱量和水從那個女人身上出（守恆）
local function nurse(child, carrier)
	local b, mb = child.body, carrier.body
	local today = math.floor(now_day())
	if carrier.milk_day ~= today then
		carrier.milk_day, carrier.milk_kcal = today, 0
	end
	local left = F.milk_kcal_day - (carrier.milk_kcal or 0)
	local want = 0
	if b.reserve < b.cap * F.nurse_below then
		want = b.cap * F.nurse_to - b.reserve
	end
	-- 渴也是靠奶解：喝進去的奶比身體存得下的多，多的熱量就是沒存下來
	want = math.max(want, b.water_deficit * F.milk_kcal_per_l)
	local kcal = math.min(want, left)
	-- 還在吃奶的孩子一吸，奶就不會退（就算今天的奶已經吸完了）
	carrier.milk_until = now_day() + F.milk_dry_days
	carrier.nursed_day = now_day()
	if kcal <= 0 then
		return 0
	end
	local litres = kcal / F.milk_kcal_per_l
	island_body.eat(b, kcal, 0)
	b.water_deficit = math.max(0, b.water_deficit - litres)
	carrier.milk_kcal = (carrier.milk_kcal or 0) + kcal
	if mb then
		mb.reserve = mb.reserve - kcal / F.milk_efficiency
		mb.water_deficit = mb.water_deficit + litres
	end
	return kcal
end
island_family.nurse = nurse

-- 把吃的、喝的餵給還不會自己拿的孩子（SPEC §4.3 give 的對象是孩子）。回傳「剛剛」那句。
-- what＝身上那一筆（island_refs.entry 解出來的，D70：餵的就是寫的那一行）；
-- 【相容，待收尾移除】也收物品名（perceive.lua 舊的 give 分支還在傳名字）
function island_family.feed(st, child, what)
	local entry = type(what) == "table" and what or nil
	local itemname = entry and entry.name or what
	local label = label_of(st, child)
	local years = island_actors.age_years(child)
	if island_items.WATER_ITEM[itemname] then
		-- 喝掉那個容器的一格（容器還在大人手上）
		local c, litres, boiled = island_actors.use_water(st, itemname)
		-- 容器裡的生水一律算地表水等級（跟大人喝容器裡的水同一條，SPEC §4.1）
		island_body.drink(child.body, litres, boiled and "boiled" or "stream")
		return "餵" .. label .. "喝了" .. (c.short or c.zh) .. "裡的水"
	end
	local food
	for _, f in ipairs(island_items.FOOD) do
		if f.name == itemname then
			food = f
		end
	end
	if not food then
		return label .. "還太小，拿不住東西，沒有給"
	end
	if years < F.solid_years then
		return label .. "還太小，只會吃奶，餵不進去"
	end
	if entry then
		if not island_refs.has_entry(st, entry) then
			return island_actors.short_zh(itemname) .. "已經不在身上了，沒有給"
		end
		island_actors.take_entry(st, entry)
	elseif not island_actors.take_from_held(st, itemname, 1) then
		return "身上沒有那樣東西"
	end
	island_body.eat(child.body, food.kcal, food.ill_p, food.toxin_units)
	if food.water_l then
		island_body.drink(child.body, food.water_l, food.water_boiled and "boiled" or "nut") -- 跟大人吃同一樣東西同一條
	end
	return "餵" .. label .. "吃了" .. island_actors.short_zh(itemname)
end

-- 哭：渴、餓、冷、病到了大人會醒的那條線就哭；聽得到的人都聽到，睡著的也會被吵醒【假設】
local function needs(child)
	local b = child.body
	return island_body.thirst_level(b) > 1.2 or island_body.hunger_level(b) > 0.55 or b.cold > 8 or island_body.sick(b)
end

local function cry(child)
	local pos = island_actors.pos_of(child)
	for _, o in pairs(island_actors.all()) do
		local op = o.id ~= child.id and not is_small(o) and island_actors.pos_of(o)
		if op and vector.distance(pos, op) <= island_actors.HEAR_M then
			o.heard = o.heard or {}
			o.heard[#o.heard + 1] = label_of(o, child) .. "在哭"
			if #o.heard > 10 then
				table.remove(o.heard, 1)
			end
			rouse(o, o.act.kind == "sleep" and "被孩子的哭聲吵醒了" or "聽到孩子在哭")
		end
	end
end

local function child_step(child)
	local b = child.body
	local years = island_actors.age_years(child)
	if years >= F.brain_years then
		hook_up(child)
		return
	end
	local carrier = child.carried_by and island_actors.get(child.carried_by)
	if child.carried_by and (not carrier or carrier.dead) then
		child.carried_by, carrier = nil, nil
	end
	-- 吃奶：抱在有奶的女人身上，餓了渴了自己會吃
	if carrier and years < F.wean_years and has_milk(carrier) then
		nurse(child, carrier)
	end
	-- 哭
	if needs(child) then
		local now = island_clock.now()
		if not child.crying or now - (child.cry_at or 0) >= F.cry_again_s then
			child.crying, child.cry_at = true, now
			rouse(child, nil)
			cry(child)
		end
	else
		child.crying = nil
	end
	-- 睡：睏了就睡；醒來照大人同一套（身體時鐘那邊）
	if child.act.kind == "idle" and not child.crying and b.fatigue > F.sleep_at then
		island_actors.do_sleep(child)
	end
	-- 跟著大人：會走了、沒被抱著、醒著，大人走遠了就跟上去
	if not child.carried_by and child.act.kind == "idle" and years >= F.walk_years and child.follow then
		local who = island_actors.get(child.follow)
		local pos, wp = island_actors.pos_of(child), who and island_actors.pos_of(who)
		if wp then
			local d = vector.distance(pos, wp)
			if d > F.follow_gap_m and d <= F.follow_see_m then
				island_actors.walk_to(child, vector.add(wp, vector.multiply(vector.direction(wp, pos), F.follow_gap_m * 0.5)), nil)
			end
		end
	end
	child.wake = nil -- 沒接模型的孩子不看「剛剛」
end

-- 抱著的孩子跟著大人走（island_actors.step 每一小步叫一次）
function island_family.ride(child)
	local carrier = island_actors.get(child.carried_by)
	local pos = carrier and island_actors.pos_of(carrier)
	if not pos then
		child.carried_by = nil
		return
	end
	child.obj:set_pos(vector.offset(pos, 0, 0.9, 0))
	child.last_pos = pos
	-- 大人的頭進了水裡，懷裡的孩子也是
	child.in_water, child.head_under, child.on_bottom = carrier.in_water, carrier.head_under, false
end

-- ------------------------------------------------------------------
-- 每個人每過一天的事、每隔一會兒的事
-- ------------------------------------------------------------------
local CATCH_UP_DAYS = 4000 -- 時鐘一次跳很多天（自動測試）時最多補幾天

local function day_step(st, day)
	if st.preg and pregnancy_day(st, day) then
		return
	end
	-- 產後什麼時候恢復排卵
	if st.anov then
		local since = day - math.floor(st.last_birth_day or day)
		local nursing = st.nursed_day and day - st.nursed_day <= 2
		if not nursing then
			st.anov = since < F.no_nursing_back_days or nil
		elseif since >= F.nursing_block_days
			and island_repro.chance(st.id, day, SALT.back, island_repro.per_day(F.nursing_back_per_cycle, F.cycle_days)) then
			st.anov = nil
		end
	end
end

local function person_step(st)
	local today = math.floor(now_day())
	st.fam_day = st.fam_day or today
	local first_of_day = st.fam_day < today
	for day = math.max(st.fam_day + 1, today - CATCH_UP_DAYS), today do
		st.fam_day = day
		day_step(st, day)
		if st.dead then
			return
		end
	end
	-- 長大
	if st.born_day and st.body and (first_of_day or not st.body.age) then
		local years = island_actors.age_years(st)
		if (st.body.age or 0) < island_body.GROWTH.ADULT_YEARS then
			island_body.grow(st.body, st.sex, years)
		end
	end
	-- 懷孕多出來的消耗、陣痛、生產
	if st.preg then
		local d = now_day() - st.preg.day0
		st.body.extra_kcal_day = island_repro.band(F.extra_kcal_day, d) or 0
		st.body.extra_water_l_day = F.extra_water_l_day
		if not st.preg.labor_end and now_day() >= st.preg.due then
			local hours = (st.births or 0) == 0 and F.labor_hours.first or F.labor_hours.later
			st.preg.labor_end = now_day() + hours / 24
			record("labor", { mother = who(st.id), father = who(st.preg.father), nth = (st.births or 0) + 1 })
			rouse(st, "肚子一陣一陣地痛起來，越來越密")
		elseif st.preg.labor_end and now_day() >= st.preg.labor_end then
			give_birth(st)
			if st.dead then
				return
			end
		end
	end
	if is_small(st) then
		-- 從小在誰身邊（一天記一次）
		if first_of_day then
			local pos = island_actors.pos_of(st)
			st.familiar = st.familiar or {}
			for _, o in pairs(island_actors.all()) do
				local op = o.id ~= st.id and island_actors.pos_of(o)
				if op and vector.distance(pos, op) <= island_actors.HEAR_M then
					st.familiar[o.id] = (st.familiar[o.id] or 0) + 1
				end
			end
		end
		child_step(st)
	elseif st.born_day and not st.brain then
		hook_up(st) -- 上次沒接成（大腦服務沒開）：再試
	end
	-- 體型跟著體重（孩子看得出是孩子）
	if st.born_day and st.obj and st.body then
		local s = 0.3 + 0.7 * math.min(1, st.body.weight / island_body.GROWTH.ADULT_KG[st.sex])
		if st.size_obj ~= st.obj or math.abs(s - (st.size_shown or 0)) > 0.02 then
			st.size_obj, st.size_shown = st.obj, s
			st.obj:set_properties({ visual_size = { x = s, y = s, z = s } })
		end
	end
end
island_family.person_step = person_step

local acc = 0
island_clock.on_tick(function(dt)
	acc = acc + dt
	if acc < F.child_step_s then
		return
	end
	acc = 0
	for _, st in pairs(island_actors.all()) do
		if not st.dead and st.body and island_actors.pos_of(st) and st.obj and st.obj:get_pos() then
			person_step(st)
		end
	end
end)

-- 有人死了：抱著的孩子落在他腳邊；被抱著的孩子從大人身上除名；名冊記一筆
island_actors.death_hooks[#island_actors.death_hooks + 1] = function(st, cause)
	cause = cause or st.dead
	if st.born_day then
		record("child_death", { child = who(st.id), cause = cause, age_years = island_actors.age_years(st),
			mother = who(st.mother), father = who(st.father), carried_by = who(st.carried_by) })
	end
	if st.preg then
		record("died_pregnant", { mother = who(st.id), father = who(st.preg.father), cause = cause,
			day_of = math.floor(now_day() - st.preg.day0) })
	end
	for _, c in ipairs(carried_list(st)) do
		set_down(c)
	end
	if st.carried_by then
		set_down(st)
	end
	if people[st.id] then
		people[st.id].died, people[st.id].cause = now_day(), cause
		save_people()
	end
end

-- 每個島上出生的人是誰生的（觀察者的 /family 用；死了的也列，角色看不到）
function island_family.parent_lines()
	local function name_of(id)
		local w = who(id)
		return w and ((w.name or "？") .. "#" .. id) or "不明"
	end
	local ids = {}
	for id, rec in pairs(people) do
		if rec.born_day then
			ids[#ids + 1] = id
		end
	end
	table.sort(ids)
	local out = {}
	for _, id in ipairs(ids) do
		local rec = people[id]
		local st = island_actors.get(id)
		local state = rec.died and ("死於第 %d 天（%s）"):format(rec.died, rec.cause or "？")
			or st and island_actors.age_text(st) or "？"
		out[#out + 1] = ("%s　%s　%s　生母 %s｜生父 %s｜血統 %s｜模型 %s"):format(name_of(id), rec.sex or "？", state,
			name_of(rec.mother), name_of(rec.father), island_lineage.text(rec.blood), rec.model or "還沒接")
	end
	return out
end

-- ------------------------------------------------------------------
-- 給快照用的（SPEC §4.2）
-- ------------------------------------------------------------------
local function in_span(list, d)
	local out = {}
	for _, f in ipairs(list) do
		if d >= f.from and (not f.to or d < f.to) then
			out[#out + 1] = f.text
		end
	end
	return out
end

-- 本人的感覺（只有感覺，不是診斷）
function island_family.feelings(st)
	local out = {}
	if st.preg then
		if st.preg.labor_end then
			out[1] = "肚子一陣一陣地劇痛（8/10）"
		else
			out = in_span(F.feel, now_day() - st.preg.day0)
		end
	end
	if has_milk(st) then
		out[#out + 1] = "胸口脹脹的，有奶"
	end
	return out
end

-- 別人眼裡 st 抱著誰（用看的人自己的叫法）
function island_family.carrying_text(viewer, st)
	local out = {}
	for _, c in ipairs(carried_list(st)) do
		out[#out + 1] = label_of(viewer, c) .. (c.crying and "（在哭）" or c.act.kind == "sleep" and "（睡著）" or "")
	end
	return #out > 0 and ("抱著" .. table.concat(out, "、")) or nil
end

-- 別人眼裡懷孕看得出來的樣子
function island_family.belly(st)
	local l = st.preg and in_span(F.look, now_day() - st.preg.day0) or {}
	return l[1]
end

-- 「自己」欄：生過的、還活著的孩子
function island_family.children_text(st)
	local out = {}
	for _, c in pairs(island_actors.all()) do
		if c.mother == st.id and not c.dead then
			out[#out + 1] = { c.born_day, ("%s（%s，%s）"):format(c.named == false and "還沒取名" or c.name, c.sex,
				island_actors.age_text(c)) }
		end
	end
	table.sort(out, function(a, b) return a[1] < b[1] end)
	for i, o in ipairs(out) do
		out[i] = o[2]
	end
	return #out > 0 and table.concat(out, "、") or nil
end

-- ------------------------------------------------------------------
-- 給觀察者用的（SPEC §10）：每個模型現在有幾個活人在用、幾個活人的血統裡有它
-- ------------------------------------------------------------------
function island_family.census()
	local by = {}
	local function row(model)
		by[model] = by[model] or { model = model, users = 0, carriers = 0, share = 0 }
		return by[model]
	end
	local n = 0
	for _, st in pairs(island_actors.all()) do
		if not st.dead then
			if st.brain then
				row(st.brain).users = row(st.brain).users + 1
			end
			if st.blood then
				n = n + 1
				for model, f in pairs(st.blood) do
					local r = row(model)
					r.carriers, r.share = r.carriers + 1, r.share + f
				end
			end
		end
	end
	local list = {}
	for _, r in pairs(by) do
		r.share = n > 0 and r.share / n or 0
		list[#list + 1] = r
	end
	table.sort(list, function(a, b) return a.model < b.model end)
	return list
end

-- 一個人在生育這件事上的現況（觀察者的 /who、檢視面板用；角色看不到）
function island_family.status(st)
	local out = {}
	if st.preg then
		out[#out + 1] = ("懷孕第 %d 天（預產第 %d 天%s）"):format(now_day() - st.preg.day0, st.preg.due - st.preg.day0,
			st.preg.labor_end and "，陣痛中" or "")
	end
	if has_milk(st) then
		out[#out + 1] = "有奶"
	end
	if st.anov then
		out[#out + 1] = "產後還沒恢復排卵"
	end
	local carried = {}
	for _, c in ipairs(carried_list(st)) do
		carried[#carried + 1] = c.name .. "#" .. c.id
	end
	if #carried > 0 then
		out[#out + 1] = "抱著 " .. table.concat(carried, "、")
	end
	if st.born_day then
		out[#out + 1] = "島上出生（母 #" .. tostring(st.mother) .. "、父 #" .. tostring(st.father) .. "）"
		if st.carried_by then
			out[#out + 1] = "被 #" .. st.carried_by .. " 抱著"
		end
		if st.crying then
			out[#out + 1] = "在哭"
		end
	end
	if st.blood then
		out[#out + 1] = "血統 " .. island_lineage.text(st.blood)
	end
	return #out > 0 and table.concat(out, "｜") or nil
end
