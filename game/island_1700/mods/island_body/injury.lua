-- 受傷與失血（SPEC §4.1「受傷與失血」，D43）。沒有血條：一下打擊留下一個傷口，
-- 傷口的後果（痛、流血、倒下、死）由身體的量算出來。人和動物用同一套：
-- 任何帶著 weight（公斤）的表都可以當身體（動物只有這一部分，沒有渴餓冷）。
-- 這個檔只有資料和算數，不碰世界（純計算測試也載得進來）。
-- 數字的出處與哪些是【假設】：SPEC 附錄 D「受傷與失血」。

local I = {
	-- 揮擊的力道（焦耳）＝出拳的動能（½ × 出拳的等效質量 × 手速²）＋手上東西的動能（½ × 重量 × 末端速度²），有上限；
	-- 末端速度＝手速 ×（1＋東西的長度 ÷ 手臂長）。照這個算：徒手約 50 J、刀約 67 J（受過訓練的人直刺平均 66.5 J，Leova 等 2021）
	fist_mass_kg = 2.9,     -- 出拳的等效質量（公斤；Walilko 等 2005，奧運拳擊手）
	hand_mps = 5.9,         -- 一般人出手的手速（公尺／秒）【假設：拳擊手 9.14（同一篇），沒練過的人查無，取六成半】
	arm_m = 0.7,            -- 手臂長（公尺）：東西越長，末端越快
	energy_max_j = 125,     -- 一下揮擊最多多少焦耳【假設：受過訓練的人全力刀刺最大 126 J（Leova 等 2021）、球棒打頭約 112 J】
	j_per_dmg = 125,        -- 幾焦耳算 1 個單位的傷（徒手一拳約 0.4、刀約 1.0——對上原本打動物的數字）【假設】
	-- 利刃、尖頭把力集中在一條線、一個點上，同樣的力道傷得深：傷再乘（1＋sharp_k × 利度）。
	-- 利度是物品的資料（island_items.STRIKE 的 sharp，0..1）【假設：sharp_k 定成讓刀一下約 1.0，對上原本打動物的數字】
	sharp_k = 1.05,
	-- 打中哪裡：機率與這個部位的傷算幾倍（頭是要害）【假設；平均約 1 倍】。
	-- 腳是從腿的 20% 分出來的（腿 15＋腳 5，倍數一樣，整體的傷不變）：皮靴要有地方護（SPEC §3.5.1 護甲）
	parts = {
		{ id = "head", zh = "頭", p = 0.15, mult = 2 },
		{ id = "torso", zh = "身上", p = 0.45, mult = 1 },
		{ id = "arm", zh = "手臂", p = 0.20, mult = 0.5 },
		{ id = "leg", zh = "腿", p = 0.15, mult = 0.5 },
		{ id = "foot", zh = "腳", p = 0.05, mult = 0.5 },
	},
	-- 身體受得了多少傷（單位同上）＝cap_k × 體重^cap_exp：傷加起來到這個數就死，到 down_frac 就倒下。
	-- 兩個數是照原本每種動物「幾下倒」的數字擬合出來的【假設】（雞 1.5 kg→1、鹿 50 kg→5、水牛 350 kg→12）
	cap_k = 0.83, cap_exp = 0.455,
	down_frac = 0.6,        -- 傷到受得了的幾成就倒地不起【假設】
	down_hours = 1 / 6,     -- 被打倒之後昏過去多久（小時；10 分鐘）【假設：輕度腦傷的定義是失去意識不到 30 分鐘】
	heal_days = 21,         -- 一個傷口多久養好（天；線性）【假設：瘀傷約兩週消退、不縫合的傷口三到四週起跳，取三週】
	-- 血
	blood_l_per_kg = 0.07,  -- 血量（公升／公斤體重；成人約 70 mL/kg）
	bleed_l_min = { cut = 0.03, stab = 0.03 }, -- 每 1 單位的傷，一開始每分鐘流多少（公升）【假設】；鈍傷不流血
	clot_half_min = 10,     -- 流血每過幾分鐘減半（自己凝住）【假設：小傷口 2–9 分鐘止血，大的久一些】
	major_l_min = 0.13,     -- 傷到大血管：每分鐘流多少（公升），自己止不住（股動脈約 132 mL/分，Marrone 等 2023）
	major_p = {             -- 這一下傷到大血管的機率【假設】
		cut = { head = 0.05, torso = 0.10, arm = 0.10, leg = 0.10, foot = 0.05 },
		stab = { head = 0.10, torso = 0.30, arm = 0.10, leg = 0.10, foot = 0.05 },
	},
	point_stab_p = 0.5,     -- 有刃又有尖的東西（刀），這一下是刺的機率【假設】
	dizzy_frac = 0.15,      -- 失血到這個比例開始頭暈心悸（ATLS 第二級）
	weak_frac = 0.30,       -- 站不穩、眼前發黑（第三級）
	faint_frac = 0.40,      -- 昏過去（第四級）
	death_frac = 0.50,      -- 死【文獻沒有單一數字：法醫模型用 40%、教學資料寫一半到三分之二；取一半】
	refill_frac_day = 0.10, -- 血量每天補回幾成（補的是水分，會口渴）【捐血 500 mL 約一成血量，液體約一天補回；大量失血時沿用同一個速率是假設】
	-- 痛和失血讓人做事、走路變慢（乘在體力係數上）【假設】
	pain_slow = 0.5,        -- 傷到倒地那條線時慢掉幾成
	dizzy_slow = 0.8, weak_slow = 0.5,
	-- 止血（SPEC §4.1「止血」；出處見附錄 D）：按住傷口一陣子。hand＝徒手按；cloth＝用布包紮綁緊。
	--   min      要按多久（分鐘）：股動脈小洞徒手壓到止血中位數 10 分鐘（Schulz-Schüpke 等 2014）；一般割傷壓 10 分鐘（NHS）
	--   flow     按著的時候，血流剩幾成【假設】
	--   limb_p   傷到大血管、傷在手臂或腿上：按完止得住的機率（止得住＝變成會自己慢慢止的）。
	--            徒手：豬的股動脈只用紗布加壓 21 隻止住 2 隻（Acheson 2005、Kheirabadi 2009）；
	--            布：臨時做的布條止血帶約一半完全阻斷（Salchner 等 2023；假人上絞緊的 68%，Altamirano 等 2015）
	--   after    止得住之後，流速剩大血管流速的幾成（接著照一般傷口每 clot_half_min 減半）【假設】
	-- 頭和身上的大血管從外面壓不住（不可壓迫性出血）：按著的時候流得少一點，放手照舊
	press = {
		hand = { min = 10, flow = 0.5, limb_p = 0.1, after = 0.2 },
		cloth = { min = 10, flow = 0.3, limb_p = 0.5, after = 0.1 },
	},
	compressible = { arm = true, leg = true, foot = true }, -- 哪些部位的大血管從外面壓得住
	seen_frac = 0.05,       -- 傷到受得了的幾成以上，別人看得出他受了傷【假設】
	stagger_factor = 0.75,  -- 痛和失血讓他慢到幾成以下，別人看得出他搖搖晃晃【假設】
}
island_body.INJURY = I

local KIND_ZH = { blunt = "打", cut = "砍", stab = "刺" }
island_body.WOUND_VERB = KIND_ZH

-- 拿這樣東西揮一下的力道（焦耳）。props＝{ kg, len }；nil＝徒手
function island_body.strike_energy(props)
	local kg, len = props and props.kg or 0, props and props.len or 0
	local v = I.hand_mps * (1 + len / I.arm_m)
	return math.min(I.energy_max_j, 0.5 * I.fist_mass_kg * I.hand_mps ^ 2 + 0.5 * kg * v * v)
end

-- 拿這樣東西打一下是幾個單位的傷（還沒算打中哪裡）、是哪一類的傷（kinds：可能的類別）
-- props＝{ kg, len, edge＝有利刃, point＝有尖, sharp＝利度 }；nil＝徒手。
-- props.dmg＝不是人揮出來的（動物的爪牙）：直接給幾個單位的傷，不照出手的力道算。
-- props.energy_j＝不是手揮出來的（弓射出去的箭）：力道直接給（焦耳），其餘照同一條式子；
-- props.pierce＝這一下的傷再乘幾倍（箭細、穿得深；island_items.RANGED）
function island_body.strike_of(props)
	local sharp = props and (props.edge or props.point) and (props.sharp or 0) or nil
	local energy = props and props.energy_j or island_body.strike_energy(props)
	local dmg = props and props.dmg
		or energy / I.j_per_dmg * (sharp and (1 + I.sharp_k * sharp) or 1) * (props and props.pierce or 1)
	local kinds = {}
	if props and props.edge then
		kinds[#kinds + 1] = "cut"
	end
	if props and props.point then
		kinds[#kinds + 1] = "stab"
	end
	if #kinds == 0 then
		kinds[1] = "blunt"
	end
	return dmg, kinds
end

-- 一個不傷到大血管的割傷，從流血到自己凝住總共流掉 litres 公升，是幾個單位的傷
--（動物抓咬的資料記的是「一下流多少血」，換成傷害模型的輸入；打中的部位倍率不算在內）
function island_body.cut_dmg_for_blood(litres)
	return litres / (I.bleed_l_min.cut * I.clot_half_min / math.log(2))
end

local function wounds(b)
	b.wounds = b.wounds or {}
	return b.wounds
end

function island_body.capacity(b)
	return I.cap_k * b.weight ^ I.cap_exp
end

-- 現在身上的傷加起來幾個單位
function island_body.trauma(b)
	local t = 0
	for _, w in ipairs(b.wounds or {}) do
		t = t + w.dmg
	end
	return t
end

-- 傷有多重：0＝沒事，1＝死
function island_body.hurt_level(b)
	return island_body.trauma(b) / island_body.capacity(b)
end

function island_body.blood_frac(b)
	return (b.blood_lost or 0) / (I.blood_l_per_kg * b.weight)
end

-- 現在每分鐘流多少血（公升）
function island_body.bleeding(b)
	local r = 0
	for _, w in ipairs(b.wounds or {}) do
		r = r + (w.bleed or 0)
	end
	return r
end

-- 醒著嗎（昏過去、失血太多＝倒在地上不省人事）
function island_body.conscious(b)
	return (b.inj_h or 0) >= (b.out_until or 0) and island_body.blood_frac(b) < I.faint_frac
end

-- 打中一下。props＝手上東西的屬性（nil＝徒手）；r1、r2、r3＝三個 0..1 的固定種子亂數
--（打中哪裡、是砍是刺、有沒有傷到大血管）；by＝誰、用什麼（記在傷口上，死因用）。
-- guard＝挨打的人穿著的護甲護住了什麼（part → kind → { frac＝合起來減幾成, items＝哪幾件 }；island_items.guard_of）：
-- 打在護住的部位上，傷減那幾成，流的血、傷到大血管的機率跟著減；擋到的是哪幾件記在傷口的 guard 上（磨損用）。
-- 回傳這個傷口，以及 "傷重"（當場死）或 nil
function island_body.hit(b, props, r1, r2, r3, by, guard)
	local dmg, kinds = island_body.strike_of(props)
	local kind = kinds[1]
	if #kinds > 1 and r2 < I.point_stab_p then
		kind = "stab"
	end
	local part = I.parts[#I.parts]
	local acc = 0
	for _, p in ipairs(I.parts) do
		acc = acc + p.p
		if r1 < acc then
			part = p
			break
		end
	end
	local g = guard and guard[part.id] and guard[part.id][kind]
	local pass = g and (1 - g.frac) or 1
	dmg = dmg * pass
	local w = { part = part.id, kind = kind, dmg = dmg * part.mult, dmg0 = dmg * part.mult,
		by = by and by.id, by_name = by and by.name, with = by and by.with, guard = g and g.items or nil }
	local rate = I.bleed_l_min[kind]
	if rate then
		w.major = r3 < I.major_p[kind][part.id] * pass or nil
		w.bleed = w.major and I.major_l_min or rate * dmg
	end
	local list = wounds(b)
	list[#list + 1] = w
	local level = island_body.hurt_level(b)
	if level >= 1 then
		b.alive = false
		return w, "傷重"
	end
	if level >= I.down_frac then
		b.out_until = (b.inj_h or 0) + I.down_hours
	end
	return w, nil
end

-- 過了 h 小時：流血、凝血、傷口癒合、血量補回。回傳 "失血"（死）或 nil
function island_body.injury_step(b, h)
	b.inj_h = (b.inj_h or 0) + h
	local list = b.wounds
	if (not list or #list == 0) and (b.blood_lost or 0) <= 0 then
		return nil
	end
	local volume = I.blood_l_per_kg * b.weight
	local lost = b.blood_lost or 0
	local mins = h * 60
	local decay = 0.5 ^ (mins / I.clot_half_min)
	-- 有人按著傷口：這段時間流得少
	local held = b.press and I.press[b.press.how].flow or 1
	for i = #(list or {}), 1, -1 do
		local w = list[i]
		if w.bleed then
			if w.major then
				lost = lost + w.bleed * mins * held
			else
				-- 這段時間裡流掉的＝流速從 bleed 一路減半下來的積分
				lost = lost + w.bleed * I.clot_half_min / math.log(2) * (1 - decay) * held
				w.bleed = w.bleed * decay
				if w.bleed < 1e-4 then
					w.bleed = nil -- 血止住了
				end
			end
		end
		w.dmg = w.dmg - w.dmg0 * h / (I.heal_days * 24)
		if w.dmg <= 0 then
			table.remove(list, i)
		end
	end
	if lost >= volume * I.death_frac then
		b.blood_lost = lost
		b.alive = false
		return "失血"
	end
	-- 血量慢慢補回來：補進去的是水，身體因此更缺水（失血的人會口渴）
	local back = math.min(lost, volume * I.refill_frac_day * h / 24)
	if back > 0 and island_body.bleeding(b) <= 0 then
		lost = lost - back
		if b.water_deficit then
			b.water_deficit = b.water_deficit + back
		end
	end
	b.blood_lost = lost
	return nil
end

-- 按完了（how＝"hand" 徒手按／"cloth" 用布包）；r＝0..1 的固定種子亂數。
-- 一般的傷口按這麼久血就止了；傷到大血管的，手腳上的有 limb_p 的機率止得住（變成會自己慢慢止的），
-- 頭和身上的壓不住。用布包的傷口記著包了布（別人看得出來）。
-- 回傳 "stopped"（都止住了）／"less"（大血管的止住了，還在慢慢流）／"still"（還有止不住的）／nil（本來就沒在流）
function island_body.press_done(b, how, r)
	local P = I.press[how]
	local any, less, still = false, false, false
	for i, w in ipairs(b.wounds or {}) do
		if w.bleed then
			any = true
			if not w.major then
				w.bleed = nil
			elseif I.compressible[w.part] and (r + i * 0.618) % 1 < P.limb_p then
				w.major = nil
				w.bleed = I.major_l_min * P.after
				less = true
			else
				still = true
			end
			if how == "cloth" then
				w.dressed = true
			end
		end
	end
	if not any then
		return nil
	end
	return still and "still" or less and "less" or "stopped"
end

-- 痛和失血讓人慢多少（0..1，乘在體力係數上）
function island_body.injury_factor(b)
	if not b.wounds and not b.blood_lost then
		return 1
	end
	local f = 1 - I.pain_slow * math.min(1, island_body.hurt_level(b) / I.down_frac)
	local bf = island_body.blood_frac(b)
	return f * (bf >= I.weak_frac and I.weak_slow or bf >= I.dizzy_frac and I.dizzy_slow or 1)
end

-- 站著的人（或動物）看起來怎樣：傷和失血讓他慢到一個程度＝搖搖晃晃（打的人看得到的只有這個）
function island_body.staggering(b)
	return island_body.injury_factor(b) <= I.stagger_factor
end

local PART_ZH = {}
for _, p in ipairs(I.parts) do
	PART_ZH[p.id] = p.zh
end
island_body.PART_ZH = PART_ZH

-- 哪些部位有傷（照頭、身上、手臂、腿、腳的順序）
local function hurt_parts(b)
	local has, out = {}, {}
	for _, w in ipairs(b.wounds or {}) do
		has[w.part] = true
	end
	for _, p in ipairs(I.parts) do
		if has[p.id] then
			out[#out + 1] = p.zh
		end
	end
	return out
end

-- 身體感覺（只有感覺；十分制跟著詞的分級走，10＝會死）。回傳 { {詞, 分數或 nil}, ... }
function island_body.injury_feelings(b, score)
	local out = {}
	local parts = hurt_parts(b)
	if #parts > 0 then
		local lv = island_body.hurt_level(b)
		local word = lv >= I.down_frac and "痛得快撐不住" or lv >= 0.35 and "痛得厲害" or lv >= 0.15 and "很痛" or "有點痛"
		out[#out + 1] = { table.concat(parts, "、") .. word, score(lv, { { 0.15, 2 }, { 0.35, 5 }, { I.down_frac, 8 }, { 1, 10 } }) }
	end
	local rate = island_body.bleeding(b)
	if rate >= I.major_l_min then
		out[#out + 1] = { "血一直湧出來，止不住" }
	elseif rate > 0 then
		out[#out + 1] = { "傷口在流血" }
	end
	local bf = island_body.blood_frac(b)
	if bf >= I.dizzy_frac then
		out[#out + 1] = { bf >= I.weak_frac and "眼前發黑、站不穩" or "頭暈、心跳得很快",
			score(bf, { { I.dizzy_frac, 3 }, { I.weak_frac, 6 }, { I.faint_frac, 8 }, { I.death_frac, 10 } }) }
	end
	return out
end

-- 別人看得出來的樣子。dead＝問的是遺體上看得出來的（傷是哪一類的東西弄的、流了多少血）
local DEAD_WOUND_ZH = { blunt = "身上有被重擊的傷", cut = "身上有利器砍的傷口", stab = "身上有被刺穿的傷口" }
local KIND_ORDER = { "blunt", "cut", "stab" }
function island_body.injury_looks(b, dead)
	local out = {}
	if dead then
		local has = {}
		for _, w in ipairs(b.wounds or {}) do
			has[w.kind] = true
		end
		for _, k in ipairs(KIND_ORDER) do
			if has[k] then
				out[#out + 1] = DEAD_WOUND_ZH[k]
			end
		end
		if island_body.blood_frac(b) >= I.dizzy_frac then
			out[#out + 1] = "流了很多血"
		end
		return out
	end
	if island_body.hurt_level(b) >= I.seen_frac then
		out[#out + 1] = "受了傷"
	end
	if island_body.bleeding(b) > 0 then
		out[#out + 1] = "在流血"
	end
	for _, w in ipairs(b.wounds or {}) do
		if w.dressed then
			out[#out + 1] = "傷口包著布"
			break
		end
	end
	return out
end

-- 傷口是誰弄的（只給觀察者與死因）：被人打＝「名字#編號用什麼／徒手」；
-- 動物抓咬的沒有角色編號（by 是 nil），只有那種動物的叫法；沒記來源＝nil
function island_body.wound_source(w)
	if not w.by_name then
		return nil
	end
	if not w.by then
		return w.by_name
	end
	return w.by_name .. "#" .. w.by .. (w.with and ("用" .. w.with) or "徒手")
end

-- 觀察者看的（角色看不到數字）：每個傷口一句、失血幾成
function island_body.injury_lines(b)
	local out = {}
	for _, w in ipairs(b.wounds or {}) do
		local src = island_body.wound_source(w)
		out[#out + 1] = ("%s%s傷 %.2f%s%s"):format(PART_ZH[w.part], KIND_ZH[w.kind], w.dmg,
			(w.major and "（大血管）" or (w.bleed and "（流血）" or "")) .. (w.dressed and "（包著布）" or ""),
			src and ("←" .. src) or "")
	end
	if #out > 0 or (b.blood_lost or 0) > 0 then
		out[#out + 1] = ("傷 %d%%／失血 %d%%"):format(island_body.hurt_level(b) * 100 + 0.5, island_body.blood_frac(b) * 100 + 0.5)
	end
	return out
end
