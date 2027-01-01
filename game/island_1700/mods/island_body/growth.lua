-- 從嬰兒長到大人（SPEC §4.7 成長；數字與出處在附錄 D「生育與成長」）。
-- 全部是「幾歲 → 多少」的資料表，中間線性內插；身體模型（init.lua）只認這裡算出來的幾個係數。

local curve = island_repro.curve
local G = {}
island_body.GROWTH = G

G.ADULT_YEARS = 18 -- 幾歲算長成（歲）：這之後體重、各項係數都不再變

-- 體重中位數（公斤）。0–10 歲：WHO 兒童生長標準與 2007 參考值；12.5–17.5 歲：FAO/WHO/UNU 2004 表 4 用的參考中位數
G.REF_KG = {
	["男"] = { { 0, 3.3 }, { 1, 9.6 }, { 2, 12.2 }, { 3, 14.3 }, { 5, 18.3 }, { 8, 25.4 }, { 10, 31.2 },
		{ 12.5, 42.3 }, { 14.5, 53.8 }, { 16.5, 64.4 }, { 17.5, 67.8 }, { 18, 67.8 } },
	["女"] = { { 0, 3.2 }, { 1, 8.9 }, { 2, 11.5 }, { 3, 13.9 }, { 5, 18.2 }, { 8, 25.0 }, { 10, 31.9 },
		{ 12.5, 43.8 }, { 14.5, 52.1 }, { 16.5, 56.4 }, { 17.5, 56.7 }, { 18, 56.7 } },
}
-- 這個世界的大人體重（公斤；SPEC §8.1）。整條曲線等比例縮到 18 歲剛好是這個數
-- 【假設：18 世紀的孩子各年齡矮小多少查不到，取等比例】
G.ADULT_KG = { ["男"] = 58, ["女"] = 50 }

-- 每公斤體重每天要的熱量，是 18 歲的幾倍（FAO/WHO/UNU 2004：各年齡每日熱量 ÷ 上表體重；
-- 用男孩那一列，女孩的比值相近【簡化】）。0 歲是頭一個月（113 大卡／公斤），半歲 81
G.KCAL_FACTOR = { { 0, 2.2 }, { 0.5, 1.6 }, { 1.5, 1.74 }, { 2.5, 1.70 }, { 3.5, 1.64 }, { 5.5, 1.52 },
	{ 8.5, 1.36 }, { 10.5, 1.30 }, { 12.5, 1.20 }, { 14.5, 1.12 }, { 16.5, 1.04 }, { 17.5, 1.0 } }

-- 醒著時累得多快，是大人的幾倍【假設：由各年齡一天睡幾小時反推；新生兒 14–17 小時、
-- 1–2 歲 11–14、3–5 歲 10–13、6–13 歲 9–11、大人 7–9（Hirshkowitz 2015，這次沒有重新查證）】
G.FATIGUE_FACTOR = { { 0, 6 }, { 1, 4 }, { 3, 3 }, { 6, 2 }, { 12, 1.3 }, { 18, 1 } }

-- 走路、做事的快慢是大人的幾成【假設：沒有逐歲的文獻；錨點只有「一歲左右會走」（WHO）、
-- 「五歲以上最多採得到自己一半的吃食」（Hadza）、「十八歲前吃的比拿回來的多」（Kaplan 2000）】
G.ABILITY = { { 0, 0 }, { 0.99, 0 }, { 1, 0.15 }, { 3, 0.35 }, { 5, 0.5 }, { 10, 0.7 }, { 14, 0.85 }, { 18, 1 } }

-- 每天要的水（公升）照體重算（Holliday & Segar 1957：頭 10 公斤每公斤 100 毫升、
-- 再 10 公斤每公斤 50、之後每公斤 20；這次沒有重新查證）
local function hs_litres(kg)
	return (math.min(kg, 10) * 100 + math.max(0, math.min(kg, 20) - 10) * 50 + math.max(0, kg - 20) * 20) / 1000
end
local HS_ADULT_PER_KG = hs_litres(60) / 60

function G.weight(sex, years)
	local ref = G.REF_KG[sex] or G.REF_KG["女"]
	return curve(ref, years) * (G.ADULT_KG[sex] or G.ADULT_KG["女"]) / ref[#ref][2]
end

-- 每公斤要的水是大人的幾倍（越小的孩子越多）
function G.water_factor(kg)
	return math.max(1, hs_litres(kg) / kg / HS_ADULT_PER_KG)
end

-- 照年紀把身體換成那個歲數的樣子：體重、熱量儲備上限（已有的儲備照比例跟著走）、各項係數
function island_body.grow(b, sex, years)
	if years >= G.ADULT_YEARS then
		b.kcal_factor, b.water_factor, b.fatigue_factor, b.ability = nil, nil, nil, nil
		years = G.ADULT_YEARS
	else
		b.kcal_factor = curve(G.KCAL_FACTOR, years)
		b.fatigue_factor = curve(G.FATIGUE_FACTOR, years)
		b.ability = curve(G.ABILITY, years)
	end
	local w = G.weight(sex, years)
	local frac = b.reserve / b.cap
	b.weight = w
	b.cap = w * island_body.CFG.reserve_max_per_kg
	b.reserve = b.cap * frac
	b.water_factor = years < G.ADULT_YEARS and G.water_factor(w) or nil
	b.age = years
end
