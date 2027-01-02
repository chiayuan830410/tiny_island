-- 工具磨損（SPEC §4.6）：每一件工具各自記著用掉了多少（used），用到 life 就壞、留下表上寫的東西；
-- 有木柄的鐵器柄先斷，剩下鐵頭（used 跟著鐵頭走），裝上新柄再用；柄還沒斷也能先換，拆下的舊柄帶著它的 hw。
-- 一筆持有物＝{ name, count, used, hw }：used＝用掉多少（單位照 WEAR 那一列的 per）；
-- hw＝柄用掉幾成（0～1；只有裝著柄的斧頭、鋤頭、刀和拆下來的舊木柄有）。
-- used、hw 都沒寫＝還沒用過，沒用過的同種可以疊成一筆；
-- 用過的一件一筆（count 一定是 1）。身上、貨箱裡、地上的掉落物都是同一個規則。
-- 這個檔只有資料和算數，不碰世界（純計算測試也載得進來）。

-- 每種工具一列。數字的出處與哪些是【假設】：SPEC §4.6「工具耐用度」表。
--   per    單位："min"＝模擬分鐘的工時（做多久耗多少）、"use"＝次（用一次耗 1）
--   life   整件（鐵器＝鐵頭）報廢前總共用得了多少（單位＝per）；日常磨利含在工時裡，不另外算
--   hit_min 拿它揮中一下（attack）算多少分鐘的工（per="min" 的硬東西才有；漁網是軟的，打人不算用它）
--   broken 整件壞掉那一刻照實回報的話
--   left   整件壞掉後留下的東西 { {物品, 個數}, ... }；沒寫＝什麼都不剩（爛掉、裂開的竹木皮革沒有規則用得到【假設】）
--   handle 木柄會比鐵頭先壞的工具才有：
--     life   一支柄用得了多少（單位＝per）。柄另外記著用掉幾成（hw，0～1），到 1 就斷。
--            舊存檔沒有 hw：照前一版的算法從 used 推（used 每跨過一個 life 的倍數柄就斷 → 餘數 ÷ life）
--     head   柄斷了剩下的鐵頭（另一樣物品，used 照舊跟著它；裝上木柄又是原本那把工具，見 crafts.lua 換柄）
--     broken 柄斷那一刻的回報
--     left   除了鐵頭，柄斷了還留下什麼（斷柄能當柴；刀柄小，裂開就碎了，什麼都不剩）
-- 「人可以攻擊人」的分支：拿工具打也走 hit_min（wear_cost），柄與鐵頭一起算；要讓揮擊特別傷柄，
-- 再加一個欄位（例如 handle.hit_mult），揮擊時 hw 多加一點就好。「廢鐵重打」的接點：left 裡的廢鐵（scrap_iron）。
local H = 60 -- 一小時幾分鐘
local STONE_EDGE_HITS = 1000 -- 石刃揮擊幾下報廢（次）
local STONE_AXE_LIFE = 10 * H
local SCRAP = "island_items:scrap_iron" -- 廢鐵（一兩＝37.5 克）
local HANDLE = "island_items:handle"
island_items.HANDLE = HANDLE
island_items.BROKEN_HANDLE = "island_items:broken_handle"
island_items.WEAR = {
	-- 鐵器：FAO 非洲十村的更換年限（斧 2–15 年多數 2–5、鋤 1–4 年多數 1–2、柴刀 0.5–15 年）
	-- × 一年用幾小時【假設：斧、刀 250 小時；鋤 500 小時】。這個年限拿來當鐵頭的壽命。
	-- 柄：FAO「工具大致每年換新，柄也會斷」——一支柄約用一年的量【假設：斧 250 小時、鋤 500 小時】。
	-- 鐵頭磨壞了剩下的廢鐵【假設：斧頭新的鐵頭約 1 公斤、磨到不能用約剩 0.9；鋤頭 1.5 → 0.75；刀身約剩 0.1】
	["island_items:axe"] = { per = "min", life = 1000 * H, hit_min = 0.1,
		broken = "斧頭的刃崩裂了，不能用了", left = { { SCRAP, 24 }, { HANDLE, 1 } },
		handle = { life = 250 * H, head = "island_items:axe_head", broken = "斧頭的木柄斷了",
			left = { { island_items.BROKEN_HANDLE, 1 } } } },
	-- 刀不受斧、鋤那樣的敲擊，柄比較耐用【假設：一支柄用得了鐵頭壽命的一半】；刀柄小，裂了就碎，不留斷柄
	["island_items:knife"] = { per = "min", life = 1000 * H, hit_min = 0.1,
		broken = "刀磨得只剩窄窄一條，斷了，不能用了", left = { { SCRAP, 3 } },
		handle = { life = 500 * H, head = "island_items:knife_blade", broken = "刀柄裂開、鬆脫了", left = {} } },
	["island_items:hoe"] = { per = "min", life = 1000 * H, hit_min = 0.1,
		broken = "鋤頭的刃磨到只剩一小截，裂了，不能用了", left = { { SCRAP, 20 }, { HANDLE, 1 } },
		handle = { life = 500 * H, head = "island_items:hoe_head", broken = "鋤頭的木柄斷了",
			left = { { island_items.BROKEN_HANDLE, 1 } } } },
	-- 打製石器：每砍 15–30 分鐘要重新打出刃口（Putz 等 2023）；打幾次石頭就太小【假設：20–30 次】。
	-- 用到底是石頭沒了；綁繩割斷，柄還在（Hardy & Sillitoe 2003：柄和綁紮是另外重做的）
	["island_items:stone_axe"] = { per = "min", life = STONE_AXE_LIFE, hit_min = STONE_AXE_LIFE / STONE_EDGE_HITS,
		broken = "石斧的石刃碎了，不能用了", left = { { HANDLE, 1 } } },
	-- 石鎬：敲礦、敲石頭地照做了多久耗（SPEC §3.5.4）。用得了多久查無【假設：跟石斧一樣】
	-- 拿來打：揮中一下算多少工時查無【假設：跟石斧一樣】
	["island_items:stone_pick"] = { per = "min", life = STONE_AXE_LIFE, hit_min = STONE_AXE_LIFE / STONE_EDGE_HITS,
		broken = "石鎬的石尖碎了，不能用了", left = { { HANDLE, 1 } } },
	["island_items:stone_sword"] = { per = "use", life = STONE_EDGE_HITS,
		broken = "石劍的石刃碎了，不能用了", left = { { HANDLE, 1 } } },
	-- 薄壁生鐵鍋「很容易裂」，用幾年查無【假設：天天煮兩鍋、用五年】。生鐵打不得，裂了的鍋另成一樣（補鍋、回爐的接點）
	["island_items:iron_pot"] = { per = "use", life = 3600,
		broken = "鐵鍋的鍋底裂了，不能用了", left = { { "island_items:iron_pot_cracked", 1 } } },
	-- 火石約敲 3000 下（出處弱）÷ 生一次火敲 10 下【假設】。用完的是火石，鋼片（火鐮）還在
	["island_items:flint_steel"] = { per = "use", life = 300,
		broken = "火石敲得只剩碎屑，捏不住，打不出火了", left = { { "island_items:fire_steel", 1 } } },
	-- 火鑽：底板一個孔鑽幾次就穿、鑽桿越磨越短；用幾次查無【假設：20 次】。試一次算一次，沒鑽出火也算
	["island_items:fire_drill"] = { per = "use", life = 20,
		broken = "火鑽的底板鑽穿了、鑽桿也磨短了，不能用了" },
	-- 沒處理過的棉、麻網泡在熱帶海水裡約 17 週爛掉（約 2,800 小時）；只算下網的時間【假設】
	["island_items:fishing_net"] = { per = "min", life = 2000 * H,
		broken = "漁網爛得到處是破洞，兜不住魚了" },
	-- 竹刃「很快就鈍」，沒有數字【假設】
	["island_items:sharp_bamboo"] = { per = "min", life = 4 * H, hit_min = 5, -- 刺中一下＝捕魚出手一次
		broken = "削尖的竹竿尖端裂開了，不能用了" },
	-- 木臼用到臼底磨穿，幾年查無【假設：天天舂一小時、用二十年】
	["island_items:mortar"] = { per = "min", life = 7000 * H, hit_min = 0.1,
		broken = "木臼的底舂穿了，不能用了" },
	-- 查無【假設】
	["island_items:rammer"] = { per = "min", life = 500 * H, hit_min = 0.1,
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
-- 柄斷了剩下的鐵頭 → 它是哪一種工具的（鐵頭的新舊照那一列的 life 算）
island_items.HEAD_OF = {}
for name, w in pairs(island_items.WEAR) do
	if w.handle then
		island_items.HEAD_OF[w.handle.head] = name
	end
end

-- 看得出來的樣子（SPEC §4.2、§4.6）：十分制 0–9（10＝壞了，壞了就不在了），詞跟著數字走。from＝幾分以上，由重到輕
island_items.WEAR_GRADES = {
	{ from = 9, zh = "快壞了" },
	{ from = 6, zh = "很舊了" },
	{ from = 3, zh = "用舊了" },
	{ from = 0, zh = "還新" },
}

-- 柄「到 1 就斷」的浮點容差（單位：成，0～1 的比例）。hw 是一步一步加（每步 cost ÷ 柄的 life）累加出來的，
-- 每加一次最多捨入 2^-53（約 1.1e-16）；一支柄 250～500 小時、世界一小步約 1 模擬秒（island_clock.QUANTUM_S），
-- 用完一支柄約 1e6～2e6 步，累積的捨入 ≤ 約 2e-10，放 1e-9 蓋得住。沒有容差的話 0.7＋0.2＋0.1 這種剛好用滿的柄會差一點點斷不了
island_items.HANDLE_BREAK_EPS = 1e-9

-- 柄斷那一刻，鐵頭的 used 最多比「一支柄 life 的整數倍」少多少（單位＝per）。
-- 因為柄差 HANDLE_BREAK_EPS 以內就算斷，鐵頭的 used 可能停在整數倍底下一點點（例如 29999.99998 分鐘）；
-- 再加上 hw 自己累加的捨入（上面估過，小於一份 EPS），合起來不到兩份 EPS × 柄的 life
function island_items.handle_break_slack(name)
	return 2 * island_items.HANDLE_BREAK_EPS * island_items.WEAR[name].handle.life
end

-- 柄現在用掉幾成：有記就照記的；舊存檔沒記＝照前一版的算法從鐵頭的用量推
function island_items.handle_wear(name, used, hw)
	local h = island_items.WEAR[name] and island_items.WEAR[name].handle
	if not h then
		return nil
	end
	return hw or ((used or 0) % h.life) / h.life
end

-- 用掉幾成，分兩部分：鐵頭（整件）、柄（沒有柄這一層＝nil）。0＝全新；不會磨損的東西永遠是 0。
-- 拆下來的舊木柄只有柄這一部分（記在 hw）
function island_items.wear_parts(name, used, hw)
	used = used or 0
	local w = island_items.WEAR[name]
	if not w then
		if name == HANDLE then
			return hw or 0, nil
		end
		local tool = island_items.HEAD_OF[name]
		return tool and math.min(1, used / island_items.WEAR[tool].life) or 0, nil
	end
	return math.min(1, used / w.life), island_items.handle_wear(name, used, hw)
end

-- 用掉幾成：看壞得比較多的那一部分
function island_items.wear_frac(name, used, hw)
	local head, handle = island_items.wear_parts(name, used, hw)
	return math.max(head, handle or 0)
end

-- 會不會磨損（工具本身、柄斷了剩下的鐵頭、拆下來的木柄）
function island_items.wears(name)
	return island_items.WEAR[name] ~= nil or island_items.HEAD_OF[name] ~= nil or name == HANDLE
end

-- 還沒用過（可以跟同種沒用過的疊成一筆）
function island_items.fresh(used, hw)
	return (used or 0) <= 0 and (hw or 0) <= 0
end

-- 十分制：0–9（還沒壞就不到 10）
function island_items.wear_tenths(name, used, hw)
	return math.min(9, math.floor(island_items.wear_frac(name, used, hw) * 10 + 1e-9))
end

-- 看得出來的詞；沒用過（或不會磨損）＝nil，不加註
function island_items.wear_grade(name, used, hw)
	if not island_items.wears(name) or island_items.fresh(used, hw) then
		return nil
	end
	local n = island_items.wear_tenths(name, used, hw)
	for _, g in ipairs(island_items.WEAR_GRADES) do
		if n >= g.from then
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
local function short_zh(name)
	return (zh_of(name):gsub("（.*）", ""))
end

-- 用了一次之後怎樣（純計算；island_actors.wear_tool 照這個改身上的東西）：
-- 回傳 新的 used、壞了哪裡（nil＝沒壞、"handle"＝柄斷了、"whole"＝整件壞了）、
-- 留下的東西 { {name=, count=, used=, hw=}, ... }、新的 hw（沒有柄這一層＝nil）
function island_items.wear_step(name, used, cost, hw)
	local w = island_items.WEAR[name]
	local h = w.handle
	local after = (used or 0) + cost
	local hw_after = h and (island_items.handle_wear(name, used, hw) + cost / h.life)
	if after >= w.life then
		local left = {}
		for _, l in ipairs(w.left or {}) do
			-- 鐵頭磨壞了，柄拔下來還是那一支木柄，帶著它用掉的幾成
			left[#left + 1] = { name = l[1], count = l[2], hw = (h and l[1] == HANDLE) and hw_after or nil }
		end
		return after, "whole", left, hw_after
	end
	if h and hw_after >= 1 - island_items.HANDLE_BREAK_EPS then
		local left = { { name = h.head, count = 1, used = after } }
		for _, l in ipairs(h.left) do
			left[#left + 1] = { name = l[1], count = l[2] }
		end
		return after, "handle", left, nil
	end
	return after, nil, {}, hw_after
end

-- 留下的東西講成一串：「斧頭的鐵頭、斷掉的木柄」「廢鐵×24、木柄」
function island_items.left_zh(left)
	local out = {}
	for _, l in ipairs(left) do
		local name, count = l.name or l[1], l.count or l[2]
		out[#out + 1] = short_zh(name) .. (count > 1 and ("×" .. count) or "")
	end
	return table.concat(out, "、")
end

-- 壞掉那一刻的回報：「斧頭的木柄斷了，剩下斧頭的鐵頭、斷掉的木柄」
function island_items.broken_zh(name, part, left)
	local w = island_items.WEAR[name]
	local s = part == "handle" and w.handle.broken or w.broken
	return #left > 0 and (s .. "，剩下" .. island_items.left_zh(left)) or s
end

-- 名字＋看得出來的樣子＋十分制：「斧頭（用舊了 4/10）」；柄比鐵頭舊時講柄：「斧頭（柄很舊了 7/10）」。
-- 十分制跟身體感覺同一個寫法（island_core.of_ten）
function island_items.label(name, used, hw)
	local g = island_items.wear_grade(name, used, hw)
	if not g then
		return zh_of(name)
	end
	local head, handle = island_items.wear_parts(name, used, hw)
	local part = handle and handle > head and "柄" or ""
	return zh_of(name) .. "（" .. part .. g .. " " .. island_core.of_ten(island_items.wear_tenths(name, used, hw)) .. "）"
end

-- 一串持有物講成一列：同一種、同一個樣子的併成一筆（「斧頭×3」「斧頭（用舊了 4/10）」）。
-- always_count＝只有一個也寫「×1」（貨箱的寫法）；on_body＝這是某個人身上的東西：
-- 穿戴類的後面註明穿著沒有（「皮甲〔穿著〕」「皮甲〔沒穿〕」；SPEC §3.5.1「穿戴」）
function island_items.list_zh(entries, always_count, on_body)
	local order, n = {}, {}
	for _, it in ipairs(entries) do
		local label = island_items.label(it.name, it.used, it.hw)
		local note = on_body and island_items.worn_note(it)
		if note then
			label = label .. "〔" .. note .. "〕"
		end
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

-- 換柄的配方（crafts.lua 照 WEAR 的 handle 產生）：鐵頭 → 配方
local function rehaft_recipe(head)
	for _, r in ipairs(island_items.RECIPES or {}) do
		if r.keep_wear == head then
			return r
		end
	end
end

-- 「累計大約用得了 N 個小時」「大約用得了 N 次」
local function span_zh(per, life)
	return per == "use" and ("大約用得了 %d 次"):format(life)
		or life >= 100 * H and ("累計大約用得了 %d 個小時"):format(life / H)
		or ("累計大約用得了 %s 個小時"):format((("%.1f"):format(life / H):gsub("%.0$", "")))
end

-- 通則用的一句：這樣東西用得了多久、壞了剩下什麼
function island_items.wear_line(name)
	local w = island_items.WEAR[name]
	if not w then
		return nil
	end
	local left = island_items.left_zh(w.left or {})
	local whole = span_zh(w.per, w.life) .. "，壞了" .. (left ~= "" and ("剩下" .. left) or "就沒了")
	local s
	if w.handle then
		local r = rehaft_recipe(w.handle.head)
		local hl = { { w.handle.head, 1 } }
		for _, l in ipairs(w.handle.left) do
			hl[#hl + 1] = l
		end
		s = "木柄" .. span_zh(w.per, w.handle.life) .. "就會壞，剩下" .. island_items.left_zh(hl)
			.. (r and ("，鐵頭裝上新的木柄（craft，對象寫「" .. r.zh .. "」）還能接著用；柄還沒斷也能先換，拆下來的舊柄留著") or "")
			.. "；鐵頭" .. whole
	else
		s = whole
	end
	local grades = {}
	for i = #island_items.WEAR_GRADES, 1, -1 do
		grades[#grades + 1] = island_items.WEAR_GRADES[i].zh
	end
	return "會用壞：" .. s .. "；看得出用了多少（" .. table.concat(grades, "→")
		.. "，後面附十分制：0/10 是全新，10/10 是壞了）"
end

-- ------------------------------------------------------------------
-- 掉在地上的東西（引擎的 item entity）：磨損記在 ItemStack 的 meta 裡，跟著那一件走
-- ------------------------------------------------------------------
local META_USED = "used"
local META_HW = "hw" -- 柄用掉幾成；舊的掉落物沒有這一欄＝照 used 推（handle_wear）
local META_NO = "no" -- 用過的工具那一件的編號（SPEC §4.2「編號」，D70）：跟著那一件走；沒發過號＝沒有這一欄

-- itemstring → 物品 id、個數、用掉多少（沒用過＝nil）、柄用掉幾成（沒記＝nil）、那一件的編號（沒有＝nil）
function island_items.parse_stack(itemstring)
	local stack = ItemStack(itemstring)
	local meta = stack:get_meta()
	local used = meta:get_float(META_USED)
	local hw = meta:get_string(META_HW) ~= "" and meta:get_float(META_HW) or nil
	local no = meta:get_int(META_NO)
	return stack:get_name(), stack:get_count(), used > 0 and used or nil, hw, no > 0 and no or nil
end

-- no＝用過的工具那一件的編號（沒用過的一疊不帶號：一疊不是一件）
function island_items.make_stack(name, count, used, hw, no)
	local stack = ItemStack(name .. " " .. (count or 1))
	if (used or 0) > 0 then
		stack:get_meta():set_float(META_USED, used)
	end
	if hw and not island_items.fresh(used, hw) then
		stack:get_meta():set_float(META_HW, hw)
	end
	if no and not island_items.fresh(used, hw) then
		stack:get_meta():set_int(META_NO, no)
	end
	return stack
end

-- 放到地上
function island_items.drop(pos, name, count, used, hw, no)
	return core.add_item(pos, island_items.make_stack(name, count, used, hw, no))
end
