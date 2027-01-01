-- 工具磨損（SPEC §4.6）：每一件工具各自記著用掉了多少（used），用到 life 就壞、從世界上少一件。
-- 一筆持有物＝{ name, count, used }：used 沒寫＝還沒用過，沒用過的同種可以疊成一筆；
-- 用過的一件一筆（count 一定是 1）。身上、貨箱裡、地上的掉落物都是同一個規則。
-- 這個檔只有資料和算數，不碰世界（純計算測試也載得進來）。

-- 每種工具一列。數字的出處與哪些是【假設】：SPEC §4.6「工具耐用度」表。
--   per    單位："min"＝模擬分鐘的工時（做多久耗多少）、"use"＝次（用一次耗 1）
--   life   整件報廢前總共用得了多少（單位＝per）；日常磨利含在工時裡，不另外算
--   hit_min 拿它揮中一下（attack）算多少分鐘的工（只有 per="min" 而且能當兵器的才有）
--   broken 壞掉那一刻照實回報的話
local H = 60 -- 一小時幾分鐘
local STONE_EDGE_HITS = 1000 -- 石刃揮擊幾下報廢（次）
local STONE_AXE_LIFE = 10 * H
island_items.WEAR = {
	-- 鐵器：FAO 非洲十村的更換年限（斧 2–15 年多數 2–5、鋤 1–4 年多數 1–2、柴刀 0.5–15 年）
	-- × 一年用幾小時【假設：斧、刀 250 小時；鋤 500 小時】
	["island_items:axe"] = { per = "min", life = 1000 * H, hit_min = 0.1,
		broken = "斧頭的刃崩裂了，不能用了" },
	["island_items:knife"] = { per = "min", life = 1000 * H, hit_min = 0.1,
		broken = "刀磨得只剩窄窄一條，斷了，不能用了" },
	["island_items:hoe"] = { per = "min", life = 1000 * H,
		broken = "鋤頭的刃磨到只剩一小截，裂了，不能用了" },
	-- 打製石器：每砍 15–30 分鐘要重新打出刃口（Putz 等 2023）；打幾次石頭就太小【假設：20–30 次】
	["island_items:stone_axe"] = { per = "min", life = STONE_AXE_LIFE, hit_min = STONE_AXE_LIFE / STONE_EDGE_HITS,
		broken = "石斧的石刃碎了，不能用了" },
	["island_items:stone_sword"] = { per = "use", life = STONE_EDGE_HITS,
		broken = "石劍的石刃碎了，不能用了" },
	-- 薄壁生鐵鍋「很容易裂」，用幾年查無【假設：天天煮兩鍋、用五年】
	["island_items:iron_pot"] = { per = "use", life = 3600,
		broken = "鐵鍋的鍋底裂了，不能用了" },
	-- 火石約敲 3000 下（出處弱）÷ 生一次火敲 10 下【假設】
	["island_items:flint_steel"] = { per = "use", life = 300,
		broken = "火石敲得只剩碎屑，捏不住，打不出火了" },
	-- 沒處理過的棉、麻網泡在熱帶海水裡約 17 週爛掉（約 2,800 小時）；只算下網的時間【假設】
	["island_items:fishing_net"] = { per = "min", life = 2000 * H,
		broken = "漁網爛得到處是破洞，兜不住魚了" },
	-- 竹刃「很快就鈍」，沒有數字【假設】
	["island_items:sharp_bamboo"] = { per = "min", life = 4 * H,
		broken = "削尖的竹竿尖端裂開了，不能用了" },
	-- 木臼用到臼底磨穿，幾年查無【假設：天天舂一小時、用二十年】
	["island_items:mortar"] = { per = "min", life = 7000 * H,
		broken = "木臼的底舂穿了，不能用了" },
	-- 查無【假設】
	["island_items:rammer"] = { per = "min", life = 500 * H,
		broken = "夯具的模板裂了、杵頭也劈開了，不能用了" },
}
-- 皮水囊用幾年查無【假設：一天裝兩次、用三年】。fill=true＝裝一次水算用一次（鍋不算：鍋是煮一鍋算一次）
island_items.WEAR["island_items:waterskin_empty"] = { per = "use", life = 2000, fill = true,
	broken = "水囊的皮裂了，裝不住水了" }
-- 陶器（SPEC §4.5「黏土、陶與燒製」）：低溫燒的陶鍋放在火上反覆燒會裂。用幾年沒查到可引用的數字
-- 【假設：天天煮兩鍋、用一年半——民族誌裡炊煮陶鍋的壽命多在一兩年上下，憑印象、未讀原文】；
-- 陶罐只裝水不上火【假設：一天裝兩次、五年】
island_items.WEAR["island_items:clay_pot"] = { per = "use", life = 1000,
	broken = "陶鍋的鍋底燒裂了，不能用了" }
island_items.WEAR["island_items:clay_jar"] = { per = "use", life = 3600, fill = true,
	broken = "陶罐裂了一道縫，裝不住水了" }
-- 裝水的容器不管空的、滿的、裝著幾公升、燒開過沒有，都是同一件東西的幾個樣子：
-- 同一列，磨損跟著那一件走（容器表 island_items.WATER_ITEM）
for name, w in pairs(island_items.WATER_ITEM or {}) do
	island_items.WEAR[name] = island_items.WEAR[w.c.empty]
end

-- 看得出來的樣子（角色看到的是這幾個詞，不是數字；SPEC §4.6）。from＝用掉幾成以上，由重到輕
island_items.WEAR_GRADES = {
	{ from = 0.9, zh = "快壞了" },
	{ from = 2 / 3, zh = "很舊了" },
	{ from = 1 / 3, zh = "用舊了" },
}

-- 用掉幾成（0＝全新；不會磨損的東西永遠是 0）
function island_items.wear_frac(name, used)
	local w = island_items.WEAR[name]
	return w and math.min(1, (used or 0) / w.life) or 0
end

function island_items.wear_grade(name, used)
	local frac = island_items.wear_frac(name, used)
	for _, g in ipairs(island_items.WEAR_GRADES) do
		if frac >= g.from then
			return g.zh
		end
	end
end

-- 這一次用掉多少：照工時算的耗 minutes；照次數算的一律 1；minutes 沒給＝揮擊一下
function island_items.wear_cost(name, minutes)
	local w = island_items.WEAR[name]
	if not w then
		return 0
	end
	if w.per == "use" then
		return 1
	end
	return minutes or w.hit_min or 0
end

local function zh_of(name)
	local def = core.registered_items[name]
	return def and def.description or name
end

-- 名字＋看得出來的樣子：「斧頭（用舊了）」
function island_items.label(name, used)
	local g = island_items.wear_grade(name, used)
	return zh_of(name) .. (g and ("（" .. g .. "）") or "")
end

-- 一串持有物講成一列：同一種、同一個樣子的併成一筆（「斧頭×3」「斧頭（用舊了）」）。
-- always_count＝只有一個也寫「×1」（貨箱的寫法）
function island_items.list_zh(entries, always_count)
	local order, n = {}, {}
	for _, it in ipairs(entries) do
		local label = island_items.label(it.name, it.used)
		if not n[label] then
			order[#order + 1] = label
			n[label] = 0
		end
		n[label] = n[label] + (it.count or 1)
	end
	for i, label in ipairs(order) do
		order[i] = label .. ((always_count or n[label] > 1) and ("×" .. n[label]) or "")
	end
	return order
end

-- 通則用的一句：這樣東西用得了多久
function island_items.wear_line(name)
	local w = island_items.WEAR[name]
	if not w then
		return nil
	end
	local span = w.per == "use" and ("大約用得了 %d 次"):format(w.life)
		or w.life >= 100 * H and ("累計大約用得了 %d 個小時"):format(w.life / H)
		or ("累計大約用得了 %s 個小時"):format((("%.1f"):format(w.life / H):gsub("%.0$", "")))
	local grades = {}
	for i = #island_items.WEAR_GRADES, 1, -1 do
		grades[#grades + 1] = island_items.WEAR_GRADES[i].zh
	end
	return "會用壞：" .. span .. "，壞了就少一件；看得出用了多少（" .. table.concat(grades, "→") .. "）"
end

-- ------------------------------------------------------------------
-- 掉在地上的東西（引擎的 item entity）：磨損記在 ItemStack 的 meta 裡，跟著那一件走
-- ------------------------------------------------------------------
local META_USED = "used"

-- itemstring → 物品 id、個數、用掉多少（沒用過＝nil）
function island_items.parse_stack(itemstring)
	local stack = ItemStack(itemstring)
	local used = stack:get_meta():get_float(META_USED)
	return stack:get_name(), stack:get_count(), used > 0 and used or nil
end

function island_items.make_stack(name, count, used)
	local stack = ItemStack(name .. " " .. (count or 1))
	if (used or 0) > 0 then
		stack:get_meta():set_float(META_USED, used)
	end
	return stack
end

-- 放到地上
function island_items.drop(pos, name, count, used)
	return core.add_item(pos, island_items.make_stack(name, count, used))
end
