-- island_guide：通則（SPEC §0 常識、附錄 G）。
-- 這個世界裡人人都知道的事：每樣物品怎麼用、怎麼做，動物植物的習性，地上水裡各是什麼。
-- 內容一律從遊戲資料產生（物品表、配方表、食物表、作物表、物種表），資料改了通則就跟著改，
-- 不另外手寫一份。角色看得到的分三處（SPEC 附錄 G「角色怎麼看到」，Ken 2027-01-01 裁示）：
--   text()         固定的那一份，接在角色提示詞最後：物品以外各類的全文＋全部物品的名字。
--                  每一輪一字不變（吃得到快取），所以跟著情況變的東西一律不放這裡
--   turn(keys, o)  一份快照的「通則」欄：身上的、眼前的物品和用它們做得出來的成品各附整條，
--                  附過的隔一陣子才再附；物品以外的各附一句
--   consult(text)  角色查一條（consult 動作）：全文，或照實回報沒有這一條／對到哪幾條
-- 給人看的：full_text()（每一條的全文）、export_md()（整份 GUIDE.md）。
-- 給自動測試與開發用的：build()（重組一次）、lookup(text)（照名字找一條，找不準時會自己挑，角色不走這條）、
-- node_key(方塊名)（那種方塊在哪一條）、duration_zh(分鐘)、brief(key)、entry(key)、entries()。
-- 每一條怎麼組（第一句從哪來、拿來頂的不重複、工時照實印……）見 SPEC 附錄 G。

island_guide = {}

local MEAL_KCAL = 700    -- 一餐飯的熱量（用來把熱量講成「頂幾餐」）
local JIN_KG = 0.6       -- 一斤幾公斤
local ITEM_CAT = "物品"  -- 只在提示詞裡列名字的那一類
local NAME_SEP = "｜"     -- 名字清單用什麼隔開（有的物品名裡有頓號：「車架（軸、轅和軛）」）

-- 角色怎麼看到通則的可調數字（SPEC 附錄 G「角色怎麼看到」；提示詞裡講到的數字也從這裡印）
island_guide.CFG = {
	brief_max = 14,    -- 句：一份快照裡，物品以外的東西最多各附一句的句數
	entry_max = 20,    -- 條：一份快照最多附幾條物品的整條條目【假設】
	resend_turns = 20, -- 次：一條附過之後，接下來幾份快照不再附（0＝每一份都附）【假設：約一次換摘要之間的輪數】
	consult_keep = 3,  -- 條：「查到的通則」欄留最近查的幾條
	consult_s = 2,     -- 模擬秒：查一條花多久
	suggest_max = 8,   -- 個：查不到時，回報裡最多列幾個名字裡有那幾個字的條目
}

local ACTIVE_ZH = { day = "白天活動", night = "夜裡活動", always = "日夜都活動" }

local entries, by_key = {}, {}
local uses = {} -- 物品名 → 用它當材料的做法（build 最後建）

local function item_zh(name)
	local def = core.registered_items[name]
	return def and def.description or name
end

-- 名字去掉括號裡的份量（「米（一斤裝）」→「米」）
local function bare(name)
	return (item_zh(name):gsub("（.*）", ""))
end

local QIAN_PER_JIN = 160 -- 一斤十六兩、一兩十錢
local function jin(kg)
	local j = kg / JIN_KG
	if j < 0.05 then -- 輕到寫成斤會變 0 的（金砂）：用錢講
		return (string.format("%.1f", j * QIAN_PER_JIN):gsub("%.0$", "")) .. " 錢"
	end
	return (j >= 10 and string.format("%d", j + 0.5) or string.format("%.1f", j):gsub("%.0$", "")) .. " 斤"
end

-- 一年的第幾天（1–365）是幾月：照世界時鐘的月曆（island_clock.MONTH_DAYS），通則講月份不講第幾天
local function month_of(doy)
	for m, days in ipairs(island_clock.MONTH_DAYS) do
		if doy <= days then
			return m
		end
		doy = doy - days
	end
	return 12
end

-- 配方的工時（模擬分鐘）照實講，不四捨五入：「36 分鐘」「4 個小時」「2 小時 17 分鐘」
function island_guide.duration_zh(mins)
	local m = math.floor(mins + 0.5)
	local h, r = math.floor(m / 60), m % 60
	if h == 0 then
		return r .. " 分鐘"
	end
	return r == 0 and (h .. " 個小時") or (h .. " 小時 " .. r .. " 分鐘")
end

local function add(key, cat, zh, brief, more, aliases)
	local e = { key = key, cat = cat, zh = zh, brief = brief, more = more or {}, aliases = aliases or {} }
	entries[#entries + 1] = e
	by_key[key] = e
	return e
end

-- 配方要的工具群組講成中文：從物品的群組資料列出哪些東西算（屬性用資料定義，不手寫一份名單）
local function tool_group_zh(g)
	local names = {}
	for name, def in pairs(core.registered_items) do
		if def.groups and (def.groups[g] or 0) > 0 then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	for i, name in ipairs(names) do
		names[i] = bare(name)
	end
	if #names <= 1 then
		return names[1] or g
	end
	return table.concat(names, "、") .. "（哪一樣都行）"
end

-- 這一類工具裡有做得慢的（石器；island_items.WORK_X）：照資料補一句「用石斧要 3.6 倍的時間」
local function slow_note(group)
	local slow = {}
	for name, x in pairs(island_items.WORK_X) do
		local def = core.registered_items[name]
		if x ~= 1 and def and def.groups and (def.groups[group] or 0) > 0 then
			slow[#slow + 1] = "用" .. bare(name) .. "要 " .. x .. " 倍的時間"
		end
	end
	table.sort(slow)
	return #slow > 0 and ("；" .. table.concat(slow, "、")) or ""
end

-- 材料的講法：裝著水的容器照它裝著什麼講（「裝著 1 公升水的鐵鍋」），其餘去掉份量
local function ingredient_zh(name)
	local w = island_items.WATER_ITEM[name]
	if w then
		return ("裝著 %s 公升%s的%s"):format(island_items.fmt_l(w.l), w.boiled and "燒開過的水" or "水", w.c.zh)
	end
	return bare(name)
end

-- 一條配方講成一句：「竹竿×4、繩子×1；工具：…；附近要有燒著的火；一次做出 3 個；約要 36 分鐘」
local function recipe_line(r)
	local parts = {}
	for name, n in pairs(r.ingredients) do
		parts[#parts + 1] = ingredient_zh(name) .. "×" .. n
	end
	table.sort(parts)
	local s = table.concat(parts, "、")
	-- 要的工具可以不只一件（打鐵：鎚、夾、風箱），每一件都要在手上
	local tools = {}
	for _, t in ipairs(island_items.recipe_tools(r)) do
		tools[#tools + 1] = t.item and item_zh(t.item) or (tool_group_zh(t.group) .. slow_note(t.group))
	end
	if #tools > 0 then
		s = s .. "；工具：" .. table.concat(tools, "＋")
	end
	if r.near_zh then
		s = s .. "；" .. r.near_zh
	end
	if r.near_also_zh then
		s = s .. "；" .. r.near_also_zh
	end
	if r.note then
		s = s .. "；" .. r.note
	end
	s = s .. ((r.count or 1) > 1 and ("；一次做出 " .. r.count .. " 個") or "") -- 開爐、重打沒有固定的成品，也就沒有個數
	s = s .. (r.ground and "；材料放在腳邊的地上也算" or "")
	-- 要做多久：配方的模擬分鐘照實印（以前四捨五入到十分鐘，6、12、18、24 印成 10、10、20、20）
	-- 有石器做得慢的那一類工具：印的是鐵器的時間，講明白
	return s .. "；" .. ((r.tool_group and slow_note(r.tool_group) ~= "") and "用鐵器" or "") .. "約要 " .. island_guide.duration_zh(r.mins)
end

-- 做法編號（SPEC §4.3「做法編號」、附錄 G）：每一條做法前面印它的號。號怎麼印只有 island_refs 那一份；
-- 號碼表上沒有的（不該發生，開機會擋）印空字串，不讓通則整份組不出來
local function recipe_tag(r)
	return island_refs.recipe_tag(r) or ""
end
local function method_tag(id)
	return island_refs.method_tag(id) or ""
end

-- 淡水（溪水、井水）共用的一句：喝、裝、生水的後果都是同一套規則（SPEC §4.3 喝水／裝水、§4.1）。
-- D70：不在旁邊就做不成，世界不帶他走過去，所以這裡只講「就在旁邊時」
local function fresh_water_zh()
	return "淡水；就在旁邊時可以喝（drink）、可以把身上空的" .. island_items.water_container_names("、")
		.. "裝滿（fill_waterskin）；不在旁邊就喝不到、裝不了；"
		.. "沒燒開就喝，偶爾會鬧肚子、發熱，過幾天才發作，吃得飽、睡得夠的人幾天會好，餓得虛弱的人好不了；燒開過的水不會"
end

-- 世界元素（不是物品也不是動物的）：{ key, zh, 一句話, 其他叫法 }。數字從各自的資料印
local function world_elements()
	local reach = island_farm.WATER_REACH
	local camp = core.registered_nodes["island_nodes:campfire"]
	local fuels = {}
	for _, f in ipairs(island_items.FUEL) do
		if f.kindle ~= false then -- 整根原木點不著火，只添得進燒旺的火
			fuels[#fuels + 1] = bare(f.name)
		end
	end
	return {
		{ "sea", "大海", ("鹹水，喝了更渴；近岸的淺水裡有魚；離海 %d 步內的作物會被鹽害死"):format(reach),
			{ "海", "海水", "海邊" } },
		{ "stream", "流水", fresh_water_zh() .. ("；溪裡有魚；旁邊 %d 步內的田土一直是濕的"):format(reach),
			{ "溪", "溪水", "淡水", "湖", "河" } },
		{ "deep", "深水", "腳踩不到底；頭泡在水裡太久會溺死", {} },
		{ "tree", "樹", "用斧頭砍倒（chop_tree）得到原木和枝柴；有的樹結果子，不必砍倒就摘得到（gather，with 寫" .. method_tag("gather:fruit")
			.. "）；樹下的地上撿得到枯枝（gather，with 寫" .. method_tag("gather:deadwood") .. "），不必有工具；樹葉擋不了雨", { "樹木" } },
		{ "bamboo", "竹子", "用斧頭砍倒（chop_tree）得到竹竿", { "竹", "竹叢" } },
		{ "grass", "草地", "可以整成田（till）；可以割茅草（gather，with 寫" .. method_tag("gather:thatch") .. "），割多了草就少；鹿和牲口在這裡吃草；久沒下雨草會枯黃，枯黃的草會燒；挖得起來（dig，at 寫挖哪一格），得到一擔土堆",
			{ "草", "深草地" } },
		{ "dirt", "土", "挖得起來（dig，at 寫挖哪一格），一格得一擔土堆；可以整成田（till）；可以在上面挖井", { "土地", "泥土" } },
		{ "gravel", "碎石地", "溪床、山頂的火口裡有；可以撿石塊（gather，with 寫" .. method_tag("gather:stone") .. "）；挖得起來（dig，at 寫挖哪一格），得到一擔土堆", { "碎石", "溪床" } },
		{ "sand", "沙地", "可以整成田（till），但留不住水，乾得快；挖起來（dig，at 寫挖哪一格）是沙；海邊浪打得到的沙灘上撿得到貝殼（gather，with 寫" .. method_tag("gather:shell")
			.. "）、珊瑚石（gather，with 寫" .. method_tag("gather:coral_stone") .. "）", { "沙灘" } },
		{ "clay_ground", "黏土地", "溪岸的低地上一片一片，顏色灰灰的；挖起來（dig，at 寫挖哪一格）是黏土", {} },
		{ "field", "田", ("整好的空田可以撒種（sow）；作物靠雨水或 %d 步內的溪水長大，太久沒水會枯死；黃熟了才收得成（harvest），熟了太久不收也會枯；枯掉的作物收的時候會拔乾淨"):format(reach),
			{ "空田", "作物", "田土" } },
		{ "fire", "火", ("生火（start_fire）是生一堆新的火，要身邊有燒著的火、或身上有一樣取火的東西，每次用掉一份柴（%s都行）；"
			.. ("燒著的火（快熄了只剩餘燼的也算）可以添柴（add_fuel），不用取火的東西，火多燒那根柴燒得了的時間；火上還沒燒的柴已經有 %d 根完好的柴那麼多就放不下；整根原木點不著火，只有火燒得正旺時添得進去；"):format(island_nodes.FIRE.max_fuel)
			.. "火邊可以煮飯、烤東西、把鍋裡的水燒開；人在火邊不會冷，沒淋雨的話濕衣服乾得快；"
			.. "一根完好的柴大約燒 %d 個小時，燒到熄剩下一截殘柴；露天的火會被雨澆熄，還沒燒掉的柴留在原地；頭上有東西遮著的火不會被雨澆熄；"
			.. "夜裡的火光很遠都看得到，中間有山、有樹幹、有牆擋著就看不到；白天遠處看到的是煙，下雨、風大時煙會散掉；"
			.. "火生在草地上或緊貼著會燒的東西，火星會把旁邊點著，生在沙地、土、石頭上不會"):format(
				table.concat(fuels, "、"), camp._burn_s / 3600), { "營火", "火堆" } },
		-- 延燒（SPEC §3.5.4）
		{ "wildfire", "延燒的火", "火會燒到旁邊會燒的東西：枯黃的草、灌叢、竹子、樹葉、茅草頂、竹搭的牆和籬笆和門、木柱、自己做的箱籃架櫃、田裡黃熟的稻子和枯死的作物、地上的柴和竹竿和茅草；"
			.. "沙、土、石頭、翻過的田土、挖掉草皮的地、水不會燒，火到那裡就過不去；船上帶來的貨箱不會燒；越久沒下雨燒得越快，順著風的那一邊最快，上坡比下坡快；"
			.. "剛下過雨燒不起來，下雨時淋得到的火會熄；草燒過的地是焦地，草之後會長回來；樹幹燒不掉；"
			.. "人在火裡或緊貼著火會燒傷，燒傷重了會死；動物會躲開火；"
			.. "把火弄熄（put_out）：with 寫裝著水的容器是潑水，寫枝柴或布是拍；貼地的矮火拍得熄、燒得猛的拍不熄",
			{ "野火", "火燒", "延燒", "焦地", "火災" } },
		{ "crate", "貨箱", "裝東西的大木箱，搬不動，誰都打得開；走近才看得到裡面；放進去（put_down，to 寫貨箱的編號）、拿出來（pick_up，target 寫「貨箱裡」那一行的編號）",
			{ "箱子", "箱" } },
		{ "shelter", "搭起來的構件", "頭上有頂就淋不到雨，頂底下的火不會被雨澆熄；身邊哪一面有牆，那一面的風就吹不到；拆得下來（pick_up），拿回來的是材料，不是整個構件；茅草頂、竹搭的、木頭的會燒，土牆、夯土牆、石砌牆不會",
			{ "構件", "屋頂", "遮蔽" } },
		-- 受傷（SPEC §4.1 受傷與失血）：數字從受傷模型的資料印
		{ "wound", "傷", ("被打中（attack）會受傷：鈍的東西打出瘀傷；有刃、有尖的東西打出會流血的傷口；被箭射中是刺傷。打中的地方有穿著的護甲護著，傷得輕一些。傷越重越痛，走路做事越慢，"
			.. "重到一個程度人會倒在地上不省人事，再重會死。淺的傷口血自己會止，傷到大血管的止不住；"
			.. "血流多了會頭暈、站不穩、昏過去，流掉約 %d 成會死。按住在流血的傷口一陣子（stop_bleeding，約 %d 分鐘），一般的傷口血會止住；"
			.. "傷到大血管的：在手腳上的，徒手按多半止不住，用布包紮綁緊（stop_bleeding，with 寫布的編號，用掉一塊）有時止得住；在頭和身上的從外面壓不住。"
			.. "流掉的血身體會慢慢補回來，補的時候人會渴。傷大約 %d 個星期養得好")
			:format(island_body.INJURY.death_frac * 10, island_body.INJURY.press.hand.min, island_body.INJURY.heal_days / 7),
			{ "受傷", "傷口", "流血", "失血", "瘀傷" } },
	}
end

-- 遺體（SPEC §4.1 死後、D37）：數字與各階段看得出什麼，從 island_remains.STAGES 印。
-- 快照的「通則」欄不附這一條（SPEC §4.2「遺體不附通則」）；全文裡有，人人都知道人死了會怎樣
local function remains_entry()
	local stages = island_remains.STAGES
	local lines = {
		"死者身上的東西散落在遺體旁邊的地上，跟其他掉在地上的東西一樣撿得起來（pick_up）",
	}
	for i, s in ipairs(stages) do
		local nxt = stages[i + 1]
		local when = i == 1 and ("死後不到 %d 天"):format(nxt.from_day)
			or ("死後約 %d 天起%s"):format(s.from_day, s.note or ("只剩" .. s.word))
		local who = s.identify and "認識的人認得出是誰" or "認識的人也認不出是誰（之前已經認出過的除外）"
		local look = s.face and "不認識的人看得出是男是女、大概幾歲" or "不認識的人只看得出是大人還是孩子"
		lines[#lines + 1] = when .. "：" .. who .. "，" .. look
			.. (s.dead_looks and "；還看得出死前身上的樣子（瘦得皮包骨、嘴唇乾裂、全身濕透這類）" or "")
	end
	add("remains", "地方與東西", "遺體",
		"人死在哪裡，那裡就留下一具遺體；搬不動、挖不掉，人跨得過去；死在水裡的沉到水底，上面有水蓋著就看不到",
		lines, { "骨骸", "屍體", "遺物", "死人" })
end

-- 世界裡每一種方塊在通則的哪一條（key）；false＝不列，後面寫理由。
-- 方塊定義寫了 _guide 的照它；構件、作物、田、遺體、貨箱、礦點、屍體照群組或定義對應（node_key）；
-- 物品表裡有的方塊（柴堆、石灰堆）就是它自己那一條。新加的方塊沒對應，自動測試會抓到
local NODE_ENTRY = {
	["island_nodes:dirt"] = "dirt", ["island_nodes:sand"] = "sand",
	["island_nodes:gravel"] = "gravel", ["island_nodes:grass"] = "grass", ["island_nodes:grass_dark"] = "grass",
	["island_nodes:clay_ground"] = "clay_ground",
	["island_nodes:water_source"] = "stream", ["island_nodes:water_flowing"] = "stream",
	["island_nodes:sea_water_source"] = "sea", ["island_nodes:sea_water_flowing"] = "sea",
	["island_nodes:well_pit"] = "well", ["island_nodes:well"] = "well",
	["island_nodes:campfire"] = "fire",
	["island_nodes:flame"] = "wildfire", -- 延燒的火焰
}
function island_guide.node_key(name)
	local def = core.registered_nodes[name]
	if not def then
		return nil
	end
	local g = def.groups or {}
	if def._guide ~= nil then
		return def._guide
	elseif NODE_ENTRY[name] ~= nil then
		return NODE_ENTRY[name]
	elseif def._mine then
		return "ore:" .. def._mine.key -- 礦點、石頭地：挖法寫在方塊上，條目是礦點那一條
	elseif (g.fumarole or 0) > 0 then
		return "ore:" .. island_nodes.FUMAROLE.id
	elseif (g.carcass or 0) > 0 then
		return "carcass" -- 每一種動物、每一個階段各一個方塊，都歸「動物的屍體」
	elseif (g.charcoal_pit or 0) > 0 then
		return "charcoal_pit"
	elseif (g.scorched or 0) > 0 then
		return "wildfire" -- 燒過的焦地
	elseif (g.bamboo or 0) > 0 then
		return "bamboo"
	elseif (g.tree or 0) > 0 or (g.leaves or 0) > 0 then
		return "tree" -- 每一種樹各有自己的樹幹、樹葉方塊（island_nodes/plants.lua），都歸「樹」
	elseif (g.bush or 0) > 0 then
		-- 沒名字的灌叢：採不到東西、快照也不提；叫得出名字的各有一條（bush:…）
		local sp = island_items.BUSH_SPECIES[def._species or ""]
		return sp and ("bush:" .. sp.zh) or false
	elseif (g.buildpart or 0) > 0 then
		-- 構件的條目是那一樣物品（開著的門＝竹門、燒著的灶＝灶；曬好的曬架＝掛上去時的那一座）
		return def._same_part or def._made_from or name
	elseif (g.crop or 0) > 0 then
		return def._crop and ("crop:" .. def._crop) or "field" -- 枯死的作物歸「田」
	elseif (g.field or 0) > 0 then
		return "field"
	elseif (g.remains or 0) > 0 then
		return "remains"
	elseif (g.crate or 0) > 0 then
		return "crate"
	elseif island_items.KG[name] then
		return name
	end
	-- 引擎內建的（air、ignore、unknown）不是世界裡的東西
	if name == "air" or name == "ignore" or name:find("^:") or not name:find(":", 1, true) then
		return false
	end
	return nil
end

-- 燒炭的一條做法（一種木頭一句、各有各的做法編號）：「做法 做#61 燒炭（craft；…）：原木×18、土堆×1……，照常燒完約得木炭 100 斤」
local function charcoal_line(r)
	local C = island_items.CHARCOAL
	local load = C.load_by_id(r.pit)
	local parts = {}
	for name, n in pairs(r.ingredients) do
		parts[#parts + 1] = item_zh(name):gsub("（.*）", "") .. "×" .. n
	end
	table.sort(parts)
	-- 工時放在最後（「約要 …」結尾），跟其他做法同一個講法
	return ("做法 %s %s（craft；要在挖好的炭坑旁邊；材料放在腳邊的地上也算；還要點得著火：身邊有燒著的火，或身上有取得了火的東西）：%s；"
		.. "蓋土之後悶 %d 個小時燒透，照常燒完約得木炭 %d 斤（多少有出入）；把%s堆進坑、點火、蓋上土約要 %s")
		:format(recipe_tag(r), r.zh, table.concat(parts, "、"), C.burn_h, r.count,
			item_zh(load.item):gsub("（.*）", ""), island_guide.duration_zh(r.mins))
end

local function build()
	entries, by_key = {}, {}

	-- 哪些動物打倒了掉這樣東西（肉從物種表的 drops 算，不在物品表另寫一份）
	local dropped_by = {}
	local sp_ids = {}
	for id in pairs(island_animals.SPECIES) do
		sp_ids[#sp_ids + 1] = id
	end
	table.sort(sp_ids)
	for _, id in ipairs(sp_ids) do
		local sp = island_animals.SPECIES[id]
		for name in pairs(sp.drops or {}) do
			dropped_by[name] = dropped_by[name] or {}
			table.insert(dropped_by[name], sp.zh)
		end
	end

	-- 物品（含構件）
	local names = {}
	for name in pairs(island_items.KG) do
		names[#names + 1] = name
	end
	table.sort(names)
	local food = {}
	for _, f in ipairs(island_items.FOOD) do
		food[f.name] = f
	end
	for _, name in ipairs(names) do
		local zh = item_zh(name)
		local more = {}
		local aliases = { (zh:gsub("（.*）", "")) }
		local made_here = false
		for _, r in ipairs(island_items.RECIPES) do
			if (r.product or r.under) == name then
				made_here = true
				-- 配方的叫法（「烤鹿肉」「舂米」）也查得到這一條
				aliases[#aliases + 1] = r.zh
				for _, a in ipairs(r.also or {}) do
					aliases[#aliases + 1] = a
				end
				-- 每一條做法前面印它的做法編號（D70）：同一個成品有好幾條做法就各印各的號，寫哪一條做哪一條
				more[#more + 1] = r.pit and charcoal_line(r) or r.in_place
					and ("做法 " .. recipe_tag(r) .. " " .. r.zh .. "（craft；就地砌：at 寫砌在哪一格，做好就立在那裡；材料放在腳邊的地上也算）："
						.. recipe_line(r))
					or ("做法 " .. recipe_tag(r) .. " " .. r.zh .. "（craft）：" .. recipe_line(r))
			end
		end
		-- 用它當材料的每一條做法，後面附做法編號；同一個名稱有好幾條用到它的（木柄：枝柴或枯枝不會同時出現，
		-- 但醃魚用鹽或粗鹽、刮皮分大小會）名稱只列一次、號全部列
		local made, made_at = {}, {}
		for _, r in ipairs(island_items.RECIPES) do
			if r.ingredients[name] then
				local m = made_at[r.zh]
				if not m then
					m = { zh = r.zh, tags = {} }
					made_at[r.zh] = m
					made[#made + 1] = m
				end
				m.tags[#m.tags + 1] = recipe_tag(r)
			end
		end
		for i, m in ipairs(made) do
			made[i] = m.zh .. "（" .. table.concat(m.tags, "、") .. "）"
		end
		local made_line = #made > 0 and ("可以拿來做：" .. table.concat(made, "、")) or nil
		local f = food[name]
		local food_line = f and ("能直接吃（eat），一份約頂 " .. string.format("%.1f", f.kcal / MEAL_KCAL):gsub("%.0$", "")
			.. " 餐飯" .. (f.spoiled and "；已經壞了，吃了多半會生病，病得厲害會死"
				or f.ill_p >= 0.1 and "；生吃容易鬧肚子，鬧得厲害會死" or ""))
		local drop_line = dropped_by[name] and ("從" .. table.concat(dropped_by[name], "、") .. "的屍體上割下來（butcher）")
		-- 一句話＝寫好的用法；沒寫的依序拿打獵得到、能吃、能做什麼頂上，都沒有就照實講（附錄 G）。
		-- 拿來頂的那一句不再重複列在全文裡（以前熟飯「能直接吃（eat）」兩行、石鎬做法兩行）
		local brief = island_items.USE[name] or drop_line or food_line or made_line or "目前沒有派得上用場的地方"
		local extra = { drop_line, made_line, food_line } -- 沒有的是 nil，所以用數字跑三格、不用 ipairs（遇 nil 就停）
		for i = 1, 3 do
			if extra[i] and extra[i] ~= brief then
				more[#more + 1] = extra[i]
			end
		end
		-- 會用壞的工具：用得了多久從磨損表印（SPEC §4.6）
		local wear = island_items.wear_line(name)
		if wear then
			more[#more + 1] = wear
			brief = brief .. "；用久了會壞"
		end
		-- 構件：拆一件多久、拆下來得回什麼（SPEC §4.5「拆除得回」），跟拆的工時、回報同一份資料
		local ndef = core.registered_nodes[name]
		-- 整個拿得起來的（草蓆、木箱、火把…，_portable）不拆，用法那一句已經講了
		if ndef and ndef._salvage and not ndef._portable then
			brief = brief .. "；拆掉（pick_up）約要 " .. island_guide.duration_zh(ndef._dismantle_s / 60) .. "，得回" .. island_items.salvage_zh(name)
		end
		if ndef and ndef._rain_days then
			more[#more + 1] = ("頭上沒有東西遮著的話，一天下 %d 公釐以上的大雨就被沖壞一些，捱過約 %d 個這樣的大雨天就垮了，"
				.. "垮下來的材料跟拆掉得回的一樣，落在牆腳"):format(island_weather.HEAVY_DAY_MM, ndef._rain_days)
		end
		-- 拿來打會怎樣：從物品的屬性算（island_items/strike.lua）
		-- 射的東西（弓）講怎麼射：with 寫弓和箭是射，不是拿它打（island_items/arms.lua）
		local strike = island_items.ranged_line(name) or island_items.strike_line(name)
		if strike then
			more[#more + 1] = strike
		end
		-- 護甲：護哪裡（只講部位，不講減幾成）
		local armor = island_items.armor_line(name)
		if armor then
			more[#more + 1] = armor
		end
		if island_items.DRESSING[name] then
			more[#more + 1] = "能拿來把在流血的傷口包紮綁緊（stop_bleeding，with 寫它的編號），包一次用掉一個"
		end
		more[#more + 1] = "一個約 " .. jin(island_items.kg(name))
		local e = add(name, "物品", zh, brief, more, aliases)
		e.craftable = made_here
		if island_items.WATER_ITEM[name] then
			-- 裝著水的容器：一格水量一樣物品（鐵鍋 8 樣、木提桶 16 樣），全文裡併進那個容器的一條（下面），
			-- 不各列一條——全文每一輪都送給模型。條目本身留著：快照的「通則」欄照手上那一樣講裡面有幾公升
			table.remove(entries)
		end
	end
	-- 一種容器一條：空的那一樣當本條，補上裝著水的時候怎麼用、燒開要多久（從配方表算）
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		local e = by_key[c.empty]
		e.title = c.zh
		e.more[#e.more + 1] = island_items.WATER_USE[c.empty]
		local boil, boil_zh = {}, nil
		for n = 1, c.steps do
			for _, r in ipairs(island_items.RECIPES) do
				if r.product == c.boiled[n] then
					boil_zh = boil_zh or r
					-- 鍋裡幾公升各是一條配方、各有各的做法編號
					boil[#boil + 1] = recipe_tag(r) .. " " .. island_items.fmt_l(island_items.WATER_ITEM[c.raw[n]].l) .. " 公升約要 "
						.. island_guide.duration_zh(r.mins)
				end
			end
		end
		if boil_zh then
			e.more[#e.more + 1] = "做法 " .. boil_zh.zh .. "（craft）：" .. boil_zh.near_zh .. "；裡面的水有幾公升各是一條："
				.. table.concat(boil, "、")
			e.aliases[#e.aliases + 1] = boil_zh.zh
			for _, a in ipairs(boil_zh.also or {}) do
				e.aliases[#e.aliases + 1] = a
			end
		end
	end

	-- 作物：全部從作物表算
	local reach = island_farm.WATER_REACH
	for id, c in pairs(island_farm.CROPS) do
		local more = {
			(c.wilt_days and ("連續 %d 天沒水會枯死"):format(c.wilt_days) or "沒水的時候不長，但不會枯死")
				.. (c.overripe_days and ("；熟了 %d 天不收也會枯"):format(c.overripe_days) or "；長成了不收也不會枯"),
			("一格（一步見方）收約 %s %s%s，缺過水的收得少"):format(tostring(c.yield_per_m2), c.unit or "斤", bare(c.product)),
			"長到哪了：" .. table.concat(c.stage_zh, " → "),
			("田要先整好（till）；靠雨水，或離溪水 %d 步內才夠濕（井水不算）；離海 %d 步內會被鹽害死"):format(reach, reach),
		}
		if c.perennial then
			more[#more + 1] = "收成（harvest）只割地上的部分，根留在土裡，割過的那一格從頭再長，不必再種"
		end
		-- 有的作物才有的性質：從作物表的欄位印
		if c.heat then
			more[#more + 1] = ("怕熱：天氣比 %d 度熱的日子不長，連續熱 %d 天會熱死"):format(c.heat.above_c, c.heat.die_days)
		end
		if c.bolt then
			more[#more + 1] = ("熟了不收、再放 %d 天會開花結莢，那時候收到的是%s，不是%s"):format(
				c.bolt.after_days, bare(c.bolt.item), bare(c.product))
		end
		if c.byproduct then
			more[#more + 1] = "收的時候另外得到" .. bare(c.byproduct.item)
		end
		add("crop:" .. id, "作物", c.zh,
			("種子是%s，一%s種 %d 格（sow）；約 %d 天%s"):format(bare(c.seed), c.seed_unit or "斤",
				c.m2_per_seed, c.days, c.perennial and "長到能收" or "熟"),
			more, {})
	end

	-- 動物：全部從物種表算
	for _, id in ipairs(sp_ids) do
		local sp = island_animals.SPECIES[id]
		local drops = {}
		for name in pairs(sp.drops or {}) do
			drops[#drops + 1] = bare(name)
		end
		table.sort(drops)
		-- 骨、筋、脂肪、角、羽毛（island_items.ANIMAL_PARTS）：照表的順序列；只有長成的公的才有的另外講
		local parts = {}
		for _, pt in ipairs(island_items.ANIMAL_PARTS[id] or {}) do
			parts[#parts + 1] = bare(pt.item) .. (pt.male_adult and "（只有長成的公的有）" or "")
		end
		local parts_zh = #parts > 0 and ("；整具解完還有" .. table.concat(parts, "、")) or ""
		local brief = ACTIVE_ZH[sp.active]
			.. ((sp.flee_dist or 0) > 0 and ("；人走到 " .. sp.flee_dist .. " 步內就逃") or "；不躲人")
			.. (sp.school and "；在水邊可以捕（fish）" or
				(#drops > 0 and ("；死了留下屍體，解體（butcher）得到" .. table.concat(drops, "、") .. (sp.hide and "和獸皮" or "") .. parts_zh)
					or ("；死了留下屍體，上面沒有成塊的肉可取" .. (#parts > 0 and ("，解體（butcher）得到" .. table.concat(parts, "、")) or ""))))
			.. (sp.guide and ("；" .. sp.guide) or "")
		local more = {}
		local lf = sp.life
		if lf then
			-- 雞的小的是孵出來的（hatch），其餘是懷胎生的：講法照資料分，不把雞講成「懷」
			local bear, young = lf.hatch and "孵" or "懷", lf.hatch and "孵得出小的" or "懷得上"
			local season = (lf.mating_doy[2] - lf.mating_doy[1] >= 360) and ("整年都" .. young)
				or (month_of(lf.mating_doy[1]) .. " 月到 " .. month_of(lf.mating_doy[2]) .. " 月是交配季")
			more[#more + 1] = ("約 %d 天長成；%s，%s %d 天；最多活約 %d 年"):format(
				lf.maturity_days, season, bear, lf.gestation_days, lf.max_age_days / 365)
			if (lf.litter or 1) > 1 then
				more[#more + 1] = (lf.hatch and "一窩孵出 " or "一胎生 ") .. lf.litter .. " 隻"
			end
			if lf.eggs_per_year then
				more[#more + 1] = "母的一年下約 " .. lf.eggs_per_year .. " 顆蛋"
			end
			if lf.rest_days then
				more[#more + 1] = ("生過之後約 %d 天不會再懷"):format(lf.rest_days)
			end
			more[#more + 1] = lf.feed == "none" and ("母的附近有成年的公的才" .. young)
				or ("吃的不夠會瘦，瘦到底會餓死；母的夠肥、附近有成年的公的才" .. young)
			-- 放在地上牠會吃的東西：從草料表印（只列牠吃的那幾類）
			local eats = {}
			for name, f in pairs(island_animals.FODDER) do
				if lf.fodder and lf.fodder[f.kind] and core.registered_items[name] then
					eats[#eats + 1] = bare(name)
				end
			end
			table.sort(eats)
			if #eats > 0 then
				more[#more + 1] = "放在牠身邊地上（put_down）牠會吃的：" .. table.concat(eats, "、")
			end
			if lf.milk then
				more[#more + 1] = ("母的生了小的之後約 %d 天有奶，一天擠得到約 %s 公升（gather，target 寫那頭母的編號，with 寫%s；身上要有空竹筒）；瘦的奶少")
					:format(lf.milk.days, tostring(lf.milk.l_per_day), method_tag("gather:milk"))
			end
		end
		-- 特有的行為：數字都從物種資料印（island_animals/species_added.lua）
		local at = sp.attack
		if at then
			more[#more + 1] = ("平常見人就走開；人突然出現在 %d 步內、帶著小的母的被人走到 %d 步內、或被人打傷，會撲上來抓咬，咬一陣就走開")
				:format(at.surprise_m, at.cub_guard_m)
			more[#more + 1] = "被抓咬的傷跟被利器砍的一樣會流血"
		end
		if sp.curl then
			more[#more + 1] = ("人走到 %d 步內就蜷成一團不動，人走開一陣子才鬆開"):format(sp.curl.dist_m)
		end
		if sp.bond then
			more[#more + 1] = ("%d 步內有帶牠來的那一船的人就跟著走；別船的人或會傷人的野獸走到 %d 步內會吠叫，%d 步內的人聽得到")
				:format(sp.bond.see_m, sp.bond.stranger_m, sp.bond.hear_m)
		end
		if sp.hunt then
			local prey = {}
			for pid in pairs(sp.hunt.prey) do
				prey[#prey + 1] = island_animals.SPECIES[pid].zh
			end
			table.sort(prey)
			more[#more + 1] = "肚子餓了會抓" .. table.concat(prey, "、") .. "吃，整隻吃掉"
		end
		if sp.season_doy then
			more[#more + 1] = ("一年裡只有 %d 月到 %d 月在，其餘時候不在這一帶"):format(
				month_of(sp.season_doy[1]), month_of(sp.season_doy[2]))
		end
		if sp.tame then
			more[#more + 1] = "可以用繩子牽著走（lead）、拴在樹、柱子或籬笆旁（tether），繩子解得下來（release）"
		end
		if sp.school then
			more[#more + 1] = "用漁網捕得最多，削尖的竹竿其次，徒手最少"
		end
		add("animal:" .. id, "動物", sp.zh, brief, more, {})
	end

	-- 樹種、叫得出名字的灌叢：從資料印
	local function months(m)
		return (m[1] == 1 and m[2] == 12) and "整年" or (m[1] .. (m[1] > m[2] and " 月到隔年 " or " 到 ") .. m[2] .. " 月")
	end
	for id, sp in pairs(island_items.TREE_SPECIES) do
		local parts = { "用斧頭砍倒（chop_tree）得到原木和枝柴" }
		if sp.fruit then
			parts[#parts + 1] = ("%s結%s，不必砍樹就摘得到（gather，with 寫%s），一次約 %d 個，摘過要等約 %d 天才再有"):format(
				months(sp.fruit.months), bare(sp.fruit.item), method_tag("gather:fruit"), sp.fruit.n, sp.fruit.regrow_days)
		end
		if sp.fiber then
			parts[#parts + 1] = ("葉子撕得出纖維（gather，with 寫%s），一次約 %d 束，撕過要等約 %d 天才再有"):format(
				method_tag("gather:fiber"), sp.fiber.n, sp.fiber.regrow_days)
		end
		local dw = island_items.DEADWOOD
		parts[#parts + 1] = ("樹下撿得到%s（gather，with 寫%s），一次約 %d 把，撿過要等約 %d 天才再有"):format(
			item_zh(dw.item):gsub("（.*）", ""), method_tag("gather:deadwood"), dw.n, dw.regrow_days)
		add("tree:" .. id, "樹木與野生植物", sp.zh, table.concat(parts, "；"), {}, {})
	end
	for _, sp in pairs(island_items.BUSH_SPECIES) do
		add("bush:" .. sp.zh, "樹木與野生植物", sp.zh, ("一叢一叢長在地上；%s採了（gather，with 寫%s）得到%s，一次約 %d，採過要等約 %d 天才再長"):format(
			sp.months and (months(sp.months) .. "才有；") or "", method_tag("gather:bush"), bare(sp.gives), sp.n, sp.regrow_days), {}, {})
	end

	for _, w in ipairs(world_elements()) do
		add(w[1], "地方與東西", w[2], w[3], {}, w[4])
	end
	-- 火：取火的法子一種一句，從取火表印（SPEC §3.5.1「取火」）
	for _, line in ipairs(island_items.igniter_lines()) do
		by_key.fire.more[#by_key.fire.more + 1] = "取火的法子——" .. line
	end
	-- D70：用哪一樣取火、哪一樣柴是他寫的，世界不照表上的先後替他挑
	by_key.fire.more[#by_key.fire.more + 1] = "生火（start_fire）用的取火的東西、柴、火絨都寫在 with；拿燒著的火、點著的火把或油燈引火，with 寫的是它的編號；"
		.. "火生在哪裡：at 寫一格地是在那一格生一堆營火，target 寫灶、窯、柴堆、煉爐、鍛爐、火把、油燈的編號是把那一樣點著"
	-- 井：數字從「挖到一半的井」的定義印
	local well = core.registered_nodes["island_nodes:well_pit"]._well
	-- 井水比溪水乾淨多少：從身體模型的水源表印（SPEC §4.1）
	local W = island_body.WATER
	local cleaner = math.floor(W.stream.ill_per_l / W.well.ill_per_l + 0.5)
	add("well", "地方與東西", "井",
		"井水是" .. fresh_water_zh() .. "；井是在土地上往下挖出來的（dig，target 寫" .. method_tag("dig:well") .. "，at 寫挖在哪一格）",
		{
			("井水也是生水，沒燒開就喝一樣會鬧肚子，不過機會比溪水小得多（約 1/%d）；燒開過的水不會"):format(cleaner),
			("要往下挖約 %d 公尺才見水；每往下一公尺約要一個人 %d 個小時的工，幾個人挖同一口，工是加在一起算的"):format(
				well.depth_m, well.hours_per_m),
			("一次挖約 %s就停下來；沒挖完的留著，再挖（dig，target 寫那口井的編號）是接著挖"):format(
				island_guide.duration_zh(well.round_min)),
			"每挖深一公尺，挖出來的一擔土到手上",
			"土、草地、沙地、碎石地挖得了；石頭地、上面有東西擋著的挖不了",
			"井不是流水：井裡沒有魚，也不會讓旁邊的田變濕",
		}, { "水井", "井水", "挖井", "挖到一半的井" })
	remains_entry()
	-- 炭坑：數字從 island_items.CHARCOAL 印
	local C = island_items.CHARCOAL
	local loads = {}
	for _, l in ipairs(C.LOADS) do
		loads[#loads + 1] = ("%s %d 個約得木炭 %d 斤"):format(item_zh(l.item):gsub("（.*）", ""), l.n,
			math.floor(C.expected_jin(l) + 0.5))
	end
	add("charcoal_pit", "地方與東西", "炭坑",
		"在土地上挖的坑，木頭堆進去點火、蓋上土悶燒，燒成木炭；挖坑（dig，target 寫" .. method_tag("dig:charcoal_pit") .. "，at 寫挖在哪一格），挖出來的一擔土到手上",
		{
			"在挖好的炭坑旁邊燒炭（craft，做法在「木炭」那一條）：木頭和一擔土（材料放在腳邊的地上也算），還要點得著火（身邊有燒著的火，或身上有取得了火的東西）；一坑裝一種木頭：" .. table.concat(loads, "；"),
			("蓋上土之後悶約 %d 個小時才燒透；燒透了坑口就不冒煙"):format(C.burn_h),
			("扒開蓋著土的炭坑取炭（dig，target 寫那個炭坑的編號），約要 %d 分鐘，蓋坑的那擔土拿回來，坑還在、可以再燒"):format(C.open_min),
			"還沒燒透就扒開，一見風沒燒成炭的木頭會燒成灰，只剩燒成的那一部分",
			"悶燒時碰上大雨、坑上沒有遮，蓋的土會被沖開，裡面大半燒成灰",
			"石頭地挖不了",
		}, { "炭窯", "土窯", "燒炭坑" })

	-- 礦點、石頭地、噴氣孔（SPEC §3.5.4）：全部從礦表與方塊的挖法印
	local function tool_zh(m)
		if m.level == 0 then
			return "空手就挖得動"
		end
		local s = "要用鎬（" .. island_nodes.PICK_ZH[m.level] .. "就行）"
		local faster = {}
		for level = m.level + 1, #island_nodes.PICK_TIME do
			-- 只講世界裡做得出來的鎬
			for name, def in pairs(core.registered_items) do
				if def.groups and def.groups.pick == level then
					faster[#faster + 1] = ("用%s只要 %d 分鐘"):format(island_nodes.PICK_ZH[level],
						math.floor(island_nodes.mine_mins(m, level) + 0.5))
					break
				end
			end
		end
		return s .. (#faster > 0 and ("；" .. table.concat(faster, "、")) or "")
	end
	for _, m in ipairs(island_nodes.MINABLE) do
		local src = m.ore or m.rock
		local got = item_zh(m.item):gsub("（.*）", "") .. "×" .. m.n
		local aliases = {}
		for i = 2, #m.names do
			-- 挖下來的東西自己有一條（物品），那個名字不搶
			if m.names[i] ~= item_zh(m.item):gsub("（.*）", "") then
				aliases[#aliases + 1] = m.names[i]
			end
		end
		add("ore:" .. m.key, "地方與東西", m.zh,
			("%s；在%s；%s，挖一格約要 %d 分鐘、得到%s（dig，target 寫它的編號）"):format(
				src.look, src.where_zh, tool_zh(m), m.mins, got)
				.. (m.ore and "；挖完的那一格就沒有了，不會再長" or "；挖掉的那一格留下一個坑"),
			{ src.note_zh }, aliases)
	end
	local F = island_nodes.FUMAROLE
	add("ore:" .. F.id, "地方與東西", F.zh, F.look .. "；" .. F.where_zh .. "；挖不動", {}, {})

	-- 動物的屍體與解體：數字從屍體的資料印（island_animals/carcass.lua）
	local cc, stages = island_carcass.CFG, {}
	for _, s in ipairs(island_carcass.STAGES) do
		stages[s.id] = s
	end
	local edges = {}
	for name, def in pairs(core.registered_items) do
		if def.groups and (def.groups.cut or 0) > 0 then
			edges[#edges + 1] = item_zh(name)
		end
	end
	table.sort(edges)
	add("carcass", "地方與東西", "動物的屍體",
		"動物死了，身體留在原地；肉和皮要解體（butcher，target 寫那具屍體的編號）才拿得到；要有割得開皮肉的利器（"
			.. table.concat(edges, "、") .. "），" .. cc.hand_max_kg .. " 公斤以下的小動物（雞那麼大）徒手也解得開",
		{
			("解體的工照體重算：每公斤約 %d 分鐘，最少 %d 分鐘；幾個人解同一具，工是加在一起算的"):format(cc.min_per_kg, cc.min_floor),
			("一次做約 %d 分鐘就停下來；沒解完的留著，再解（butcher）是接著做；先開膛剝皮，皮整張下來之後才一塊一塊割下肉；骨、筋、脂肪、角、羽毛這些要整具解完才到手；太小的動物剝不成一張皮")
				:format(cc.round_min),
			("死後約 %d 個小時起發臭，這時割下來的是發臭的肉；約 %d 天起整具腐爛，肉和皮都取不了；約 %d 天後只剩骨頭")
				:format(stages.stale.from_day * 24, stages.decay.from_day, stages.bones.from_day),
			"拿得動的屍體可以整具扛走（pick_up，target 寫那具屍體的編號），重量算在身上，一次只能扛一具；放下（put_down，target 寫扛著的那一具的編號）",
		}, { "屍體", "骨骸", "解體", "死掉的動物" })

	-- 人的生育與孩子（SPEC §4.7）：數字從 island_family.CFG 印
	local fam = island_family.CFG
	local function months(years)
		return math.floor(years * 12 + 0.5)
	end
	-- 穿戴（SPEC §3.5.1「穿戴」）：數字從 island_items.DRESS 印
	local dress = island_items.DRESS
	add("dress", "人", "穿戴",
		"衣物和護甲要穿上（put_on，target 寫「身上」欄那一件的編號）才算數，帶在身上沒穿的不擋、不保暖；脫下（take_off，target 寫那一件的編號）。木盾是舉起來（put_on）、收起來（take_off）",
		{
			"同一層同時只穿得了一件（頭上一頂、上衣一件、鎖子甲一件、甲一件、手臂、腿、腳各一件、手上一面盾）；不同層可以疊",
			("穿上一件約 %d 秒，脫下約 %d 秒；木盾舉起、收起各約 %d 秒"):format(dress.on_s, dress.off_s, dress.hand_on_s),
			"穿著、帶著都一樣重",
			"舉著木盾佔一隻手，要兩手的弓、弩放不了",
			"穿著的那一件要先脫下，才放得下、給得出去",
			"「身上」欄裡穿戴的東西後面註明穿著沒有",
		}, { "穿", "脫", "穿上", "脫下", "穿衣", "舉盾" })
	add("lie_with", "人", "同房",
		"向一個人表示想同房（lie_with，to 寫那個人的編號）；對方也這樣表示了才成立。一男一女同房，女的可能懷上孩子",
		{
			"懷上了沒有，當下誰都不知道；懷上的人月事不來，過幾個月肚子大起來、肚子裡會動",
			("從懷上到生下來約 %d 天"):format(fam.gestation_mean),
			"餓得虛弱的女人懷不上；剛生完、一直在餵奶的女人，頭半年懷不上",
			"生產的時候女人有可能死；孩子有可能生下來就沒有氣息，生下來的頭一個月也有可能死",
		}, { "懷孕", "生孩子", "生產" })
	add("infant", "人", "孩子（還不會說話的）",
		"餓了、渴了、冷了會哭；抱起來（pick_up）、放下（put_down）都是 target 寫那個孩子的編號，抱著的孩子算在身上的重量裡",
		{
			("抱在有奶的女人身上，餓了渴了自己會吃奶；吃到約 %d 個月大"):format(months(fam.wean_years)),
			("生過孩子、一直有孩子在吃奶的女人才有奶；約 %d 天沒有孩子吃，奶就退了。餵奶的女人自己餓得快、渴得快"):format(fam.milk_dry_days),
			("約 %d 個月大起餵得進別的吃食（give，target 寫那一樣吃食的編號，to 寫孩子的編號）；水也是這樣餵（give，target 寫裝著水的容器的編號）"):format(months(fam.solid_years)),
			("約 %d 個月大會自己走，沒被抱著時會跟著最後抱過他的大人；約 %d 歲會說話"):format(months(fam.walk_years), fam.brain_years),
			"把抱著的孩子交給別人抱（give，target 寫孩子的編號，to 寫那個人的編號）",
			"替孩子取名：對他說話（speak，to 寫孩子的編號）時在 name_child 寫名字；聽到的人從此這樣叫他",
			"沒有人餵、沒有人抱的孩子會餓、會渴、會冷，跟大人一樣撐不住就死",
		}, { "嬰兒", "幼兒", "小孩", "孩子", "吃奶", "餵奶" })

	table.sort(entries, function(a, b)
		if a.cat ~= b.cat then
			return a.cat < b.cat
		end
		return a.zh < b.zh
	end)

	-- 每樣東西當材料的做法各做出哪一條（turn 用；從配方表算，不比名字）
	uses = {}
	for _, r in ipairs(island_items.RECIPES) do
		local pk = r.product or r.under
		-- 成品是裝著水的容器（燒開水）：做法寫在那種容器的那一條
		local w = island_items.WATER_ITEM[pk]
		pk = w and w.c.empty or pk
		for name in pairs(r.ingredients) do
			uses[name] = uses[name] or {}
			table.insert(uses[name], { key = pk, ingredients = r.ingredients })
		end
	end
end
island_guide.build = build

-- 一句話：「流水：淡水；就在旁邊時可以喝（drink）…」
function island_guide.brief(key)
	local e = by_key[key]
	return e and (e.zh .. "：" .. e.brief)
end

-- 一條的內容：第一句＋其餘各句
local function body(e)
	local s = e.brief
	for _, m in ipairs(e.more) do
		s = s .. "。" .. m
	end
	return s
end

function island_guide.full(e)
	return "【" .. e.zh .. "】" .. body(e)
end

-- 用 have（物品名的集合）裡的東西當材料做得出來的成品，只往外一層。
-- 「做得出來」＝那條做法的每一種材料都在 have 裡（只看種類；數量、工具、場所不看——缺什麼條目裡寫著）。
-- order＝那些物品的先後（身上的先、近的先）。回傳成品的 key，照用到的材料的先後，一樣的照配方表的順序
local function products_of(order, have)
	local out, done = {}, {}
	for _, name in ipairs(order) do
		for _, u in ipairs(uses[name] or {}) do
			local all = true
			for ing in pairs(u.ingredients) do
				all = all and have[ing] ~= nil
			end
			if all and not done[u.key] and not have[u.key] and by_key[u.key] then
				done[u.key] = true
				out[#out + 1] = u.key
			end
		end
	end
	return out
end

-- 一份快照的「通則」欄（SPEC §4.2、附錄 G「角色怎麼看到」）。
-- keys＝這個人身上的、眼前的東西各在哪一條（有重複沒關係，照看到的先後）。
-- o.held[key]＝在身上；o.dist[key]＝離多遠（公尺）；o.sent[key]＝上一次附這一條是第幾份快照；o.turn＝這是第幾份。
-- 物品（條目的類別是物品，看資料不看 key 長什麼樣）附整條，加上用它們當材料做得出來的成品（一層）；
-- 其餘各附一句——它們的全文在提示詞裡。
-- 回傳：欄位的內容（沒有東西是 nil）、這一份附了整條的是哪幾條（給 island_actors.guide_delivered 記）
function island_guide.turn(keys, o)
	o = o or {}
	local C = island_guide.CFG
	local held, dist, sent, now = o.held or {}, o.dist or {}, o.sent or {}, o.turn or 0
	local briefs, items, have, done = {}, {}, {}, {}
	for i, k in ipairs(keys) do
		local e = by_key[k]
		if e and not done[k] then
			done[k] = true
			if e.cat == ITEM_CAT then
				items[#items + 1] = { key = k, held = held[k] and 0 or 1, d = dist[k] or 0, i = i }
				have[k] = true
			elseif #briefs < C.brief_max then
				briefs[#briefs + 1] = island_guide.brief(k)
			end
		end
	end
	-- 身上的先，再來近的先；一樣近照看到的先後
	table.sort(items, function(a, b)
		if a.held ~= b.held then
			return a.held < b.held
		end
		if a.d ~= b.d then
			return a.d < b.d
		end
		return a.i < b.i
	end)
	local order = {}
	for i, it in ipairs(items) do
		order[i] = it.key
	end
	for _, k in ipairs(products_of(order, have)) do
		order[#order + 1] = k
	end
	local out, attached, left = {}, {}, 0
	for _, k in ipairs(order) do
		-- 附過的隔一陣子才再附：延續的對話裡先前那一份還在（SPEC D36）
		local recent = C.resend_turns > 0 and sent[k] and now - sent[k] <= C.resend_turns
		if not recent then
			if #attached < C.entry_max then
				attached[#attached + 1] = k
				out[#out + 1] = by_key[k].zh .. "：" .. body(by_key[k])
			else
				left = left + 1
			end
		end
	end
	if left > 0 then
		out[#out + 1] = ("還有 %d 條這一次沒附上"):format(left)
	end
	for _, b in ipairs(briefs) do
		out[#out + 1] = b
	end
	return #out > 0 and out or nil, attached
end

-- 照名字找一條（自動測試與開發用；角色查通則走 consult，不走這裡——這裡找不準時會自己挑一條）：
-- 名字一模一樣的先、其次是提到的條目名最長的。
-- 同一個叫法對到好幾條（「竹筒」＝竹筒（空）和竹筒（滿））：有做法的那一條先
function island_guide.lookup(text)
	text = (text or ""):gsub("%s", "")
	local best, blen, same
	for _, e in ipairs(entries) do
		for _, name in ipairs({ e.zh, unpack(e.aliases) }) do
			if name == text and (e.zh == text or e.craftable) then
				return island_guide.full(e)
			end
			if name == text then
				same = same or e
			end
			if name ~= "" and text:find(name, 1, true) and (not blen or #name > blen) then
				best, blen = e, #name
			end
		end
	end
	best = same or best
	return best and island_guide.full(best)
end

-- 照名字對條目，不挑：回傳「就是這個名字」的條目（可能不只一條）、名字裡有這幾個字的條目。
-- 條目自己的名字（標題）對上的算數；沒有，才看別的叫法（去掉份量的名字、做法的名稱…）
local function match(text)
	local own, alias, part = {}, {}, {}
	for _, e in ipairs(entries) do
		local title = e.title or e.zh
		if title == text or e.zh == text then
			own[#own + 1] = e
		else
			local hit = false
			for _, a in ipairs(e.aliases) do
				hit = hit or a == text
			end
			if hit then
				alias[#alias + 1] = e
			elseif title:find(text, 1, true) then
				part[#part + 1] = e
			end
		end
	end
	return #own > 0 and own or alias, part
end

local function titles(list, max)
	local out = {}
	for i = 1, math.min(#list, max or #list) do
		out[i] = list[i].title or list[i].zh
	end
	return table.concat(out, "、") .. ((max and #list > max) and (" 等 " .. #list .. " 條") or "")
end

-- 角色查通則的一條（consult 動作，SPEC 附錄 G「查一條」）。回傳：全文（沒查到是 nil）、「剛剛」欄的回報。
-- 名字要對得上一條：沒有這個名字、一個名字對到好幾條，都照實回報，不替他挑（第一原則）
function island_guide.consult(text)
	text = (text or ""):gsub("%s", "")
	if text == "" then
		return nil, "沒寫要查通則的哪一條，什麼也沒查"
	end
	local exact, part = match(text)
	if #exact == 1 then
		return island_guide.full(exact[1]), "查了通則的「" .. (exact[1].title or exact[1].zh) .. "」"
	end
	if #exact > 1 then
		return nil, ("通則裡叫「%s」的有 %d 條：%s，沒寫是哪一條，什麼也沒查"):format(text, #exact, titles(exact))
	end
	return nil, "通則裡沒有「" .. text .. "」這一條"
		.. (#part > 0 and ("，名字裡有「" .. text .. "」的是：" .. titles(part, island_guide.CFG.suggest_max)) or "")
end

-- 把條目照類別印成一節一節。names_only[類別]＝那一類只印 intro 和名字
local function sections(names_only, intro)
	local out = {}
	local cat, names
	local function flush()
		if names then
			out[#out + 1] = table.concat(names, NAME_SEP)
			out[#out + 1] = ""
			names = nil
		end
	end
	for _, e in ipairs(entries) do
		if e.cat ~= cat then
			flush()
			cat = e.cat
			out[#out + 1] = "## " .. cat
			out[#out + 1] = ""
			if names_only[cat] then
				out[#out + 1] = intro
				out[#out + 1] = ""
				names = {}
			end
		end
		if names then
			names[#names + 1] = e.title or e.zh
		else
			out[#out + 1] = "### " .. (e.title or e.zh)
			out[#out + 1] = ""
			out[#out + 1] = "- " .. e.brief
			for _, m in ipairs(e.more) do
				out[#out + 1] = "- " .. m
			end
			out[#out + 1] = ""
		end
	end
	flush()
	return table.concat(out, "\n")
end

-- 物品那一節開頭的一段：只講條目在哪裡看得到（事實），不講該不該查。數字從 CFG 印
local function items_intro()
	local C = island_guide.CFG
	return ("這一類在這裡只列名字，條目不在這裡。拿在身上的、眼前看得到的物品，和材料都在身上或眼前的那些做法做出來的東西，"
		.. "條目附在輸入的「通則」欄：一次最多 %d 條，身上的先、近的先%s。其餘的條目要查（consult，target 寫下面的名字）才看得到；"
		.. "查到的在輸入的「查到的通則」欄，留最近查的 %d 條。"):format(C.entry_max,
			C.resend_turns > 0 and ("；附過的那一條，接下來 " .. C.resend_turns .. " 次輸入不再附") or "", C.consult_keep)
end

-- 固定的那一份：物品以外各類的全文＋全部物品的名字。角色提示詞最後接的就是這一份（附錄 G），
-- 所以這裡不能有給開發者看的話；同一份資料每次產生的字要一模一樣（提示詞不變才吃得到快取）
function island_guide.text()
	return sections({ [ITEM_CAT] = true }, items_intro())
end

-- 每一條的全文（給人看的 GUIDE.md；角色要看物品的條目是靠快照的「通則」欄和 consult）
function island_guide.full_text()
	return sections({})
end

function island_guide.export_md()
	return table.concat({ "# 通則", "",
		"這個世界裡人人都知道的事。**這份檔案是從遊戲資料自動產生的，不要手改**",
		"（改物品表、配方表、作物表、物種表或 `island_guide` 的世界元素表，再跑 `tools/selftest.sh --guide`）。", "",
		"這裡是每一條的全文，給人看的。角色怎麼看到（SPEC 附錄 G）：「物品」以外各節的全文和全部物品的名字，",
		"每一輪都接在角色提示詞的最後；拿在身上、看在眼裡的物品，和用它們當材料做得出來的東西，",
		"條目附在快照的「通則」欄；其餘物品的條目，角色要查（consult）才看得到。", "", "" }, "\n")
		.. island_guide.full_text()
end

function island_guide.entries()
	return entries
end

-- 單一條目（含沒列在全文裡的：裝著水的容器每一格水量各一條）
function island_guide.entry(key)
	return by_key[key]
end

-- 純計算測試沒有「全部載完」那一刻，自己叫一次（tools/puretest；案例「通則建得起來」）
island_guide.build = build
core.register_on_mods_loaded(function()
	build()
	-- 每次開機把最新的通則寫進世界資料夾；tools/selftest.sh --guide 會把它抄回專案根目錄的 GUIDE.md
	core.safe_file_write(core.get_worldpath() .. "/GUIDE.md", island_guide.export_md())
end)
