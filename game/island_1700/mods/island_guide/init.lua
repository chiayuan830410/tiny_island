-- island_guide：通則（SPEC §0 常識、附錄 G）。
-- 這個世界裡人人都知道的事：每樣物品怎麼用、怎麼做，動物植物的習性，地上水裡各是什麼。
-- 內容一律從遊戲資料產生（物品表、配方表、食物表、作物表、物種表），資料改了通則就跟著改，
-- 不另外手寫一份。四個出口：
--   brief(key)   一句話，快照看到／拿到那樣東西時附上
--   lookup(text) 一條的全文（自動測試核對條目用；角色看的是提示詞最後的全文）
--   text()       全部條目的全文，接在角色提示詞最後（附錄 G）
--   export_md()  整份 GUIDE.md（給人看：text() 前面加一段給開發者的說明）

island_guide = {}

local MEAL_KCAL = 700    -- 一餐飯的熱量（用來把熱量講成「頂幾餐」）
local JIN_KG = 0.6       -- 一斤幾公斤
local BRIEF_MAX = 14     -- 一份快照最多附幾句（多的要自己查）

-- 世界元素（不是物品也不是動物的）：key → { zh, 類別, 一句話, 其他叫法 }
local WORLD = {
	{ "sea", "大海", "鹹水，喝了更渴；近岸的淺水裡有魚；離海兩步內的作物會被鹽害死", { "海", "海水", "海邊" } },
	{ "stream", "流水", "淡水，可以喝（drink）、可以把空的" .. island_items.water_container_names("、")
		.. "裝滿（fill_waterskin）；沒燒開就喝，會喝進一點讓人鬧肚子的髒東西，人餓得虛弱時容易因此病倒，燒開過的就沒有；"
		.. "溪裡有魚；旁邊兩步內的田土一直是濕的",
		{ "溪", "溪水", "淡水", "湖", "河" } },
	{ "deep", "深水", "腳踩不到底；頭泡在水裡太久會溺死", {} },
	{ "tree", "樹", "用斧頭砍倒（chop_tree）得到原木和枝柴；有的樹結果子，不必砍倒就摘得到（gather）；樹葉擋不了雨", { "樹木" } },
	{ "bamboo", "竹子", "用斧頭砍倒（chop_tree）得到竹竿", { "竹", "竹叢" } },
	{ "grass", "草地", "可以整成田（till）；可以割茅草（gather），割多了草就少；鹿和牲口在這裡吃草", { "草", "深草地" } },
	{ "gravel", "碎石地", "溪床和山上有；可以撿石塊（gather）", { "碎石", "溪床" } },
	{ "sand", "沙地", "可以整成田（till），但留不住水，乾得快", { "沙", "沙灘" } },
	{ "field", "田", "整好的空田可以撒種（sow）；作物靠雨水或旁邊的淡水長大，太久沒水會枯死；黃熟了才收得成（harvest），熟了太久不收也會枯",
		{ "空田", "作物", "田土" } },
	{ "fire", "火", "生火（start_fire）要火石，每次用掉一根枝柴、一根竹竿或一截殘柴；火邊可以煮飯、烤東西、把鍋裡的水燒開，人不會冷、濕衣服會乾；一根完好的柴大約燒半天，燒到熄剩下一截殘柴；露天的火會被雨澆熄，還沒燒掉的柴留在原地；夜裡的火光很遠都看得到，中間有山、有樹幹、有牆擋著就看不到；白天遠處看到的是煙，下雨、風大時煙會散掉", { "營火", "火堆" } },
	{ "crate", "貨箱", "裝東西的大木箱，搬不動，誰都打得開；走近才看得到裡面；拿用 pick_up，放進去是 put_down 的對象加「貨箱」",
		{ "箱子", "箱" } },
	{ "shelter", "搭起來的構件", "頭上有頂就淋不到雨，頂底下的火不會被雨澆熄；身邊哪一面有牆，那一面的風就吹不到；拆得下來（pick_up），拿回來的是材料，不是整個構件",
		{ "構件", "屋頂", "遮蔽" } },
}

local ACTIVE_ZH = { day = "白天活動", night = "夜裡活動", always = "日夜都活動" }

local entries, by_key = {}, {}

local function item_zh(name)
	local def = core.registered_items[name]
	return def and def.description or name
end

local QIAN_PER_JIN = 160 -- 一斤十六兩、一兩十錢
local function jin(kg)
	local j = kg / JIN_KG
	if j < 0.05 then -- 輕到寫成斤會變 0 的（金砂）：用錢講
		return (string.format("%.1f", j * QIAN_PER_JIN):gsub("%.0$", "")) .. " 錢"
	end
	return (j >= 10 and string.format("%d", j + 0.5) or string.format("%.1f", j):gsub("%.0$", "")) .. " 斤"
end

-- 一年的第幾天是幾月（通則講月份，不講第幾天）
local function month_of(doy)
	return math.min(12, math.floor((doy - 1) / 30.44) + 1)
end

local function add(key, cat, zh, brief, more, aliases)
	local e = { key = key, cat = cat, zh = zh, brief = brief, more = more or {}, aliases = aliases or {} }
	entries[#entries + 1] = e
	by_key[key] = e
	return e
end

-- 一條配方講成一句：「竹竿×4、繩子×1；要用斧頭一類的工具；附近要有燒著的火」
local TOOL_GROUP_ZH = { axe = "斧頭（鐵斧、石斧都行）", blade = "刀或斧頭（刀、鐵斧、石斧都行）", mortar = "木臼", rammer = "夯具" }
local function recipe_line(r)
	local parts = {}
	for name, n in pairs(r.ingredients) do
		parts[#parts + 1] = item_zh(name):gsub("（.*）", "") .. "×" .. n
	end
	table.sort(parts)
	local s = table.concat(parts, "、")
	if r.tool then
		s = s .. "；工具：" .. item_zh(r.tool)
	elseif r.tool_group then
		s = s .. "；工具：" .. (TOOL_GROUP_ZH[r.tool_group] or r.tool_group)
	end
	if r.near_zh then
		s = s .. "；" .. r.near_zh
	end
	s = s .. (r.count > 1 and ("；一次做出 " .. r.count .. " 個") or "")
	-- 要做多久：從配方的秒數換成世界裡的時間，不另外寫一份
	local mins = r.mins
	if mins >= 90 then
		s = s .. "；約要 " .. string.format("%.1f", mins / 60):gsub("%.0$", "") .. " 個小時"
	else
		s = s .. "；約要 " .. math.floor(mins / 10 + 0.5) * 10 .. " 分鐘"
	end
	return s
end

local function build()
	entries, by_key = {}, {}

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
			if r.product == name then
				made_here = true
				-- 配方的叫法（「烤鹿肉」「舂米」）也查得到這一條
				aliases[#aliases + 1] = r.zh
				for _, a in ipairs(r.also or {}) do
					aliases[#aliases + 1] = a
				end
				more[#more + 1] = r.in_place
					and ("做法（craft，對象寫「" .. r.zh .. "」加方位，例如「" .. r.zh
						.. " 北邊」；就地砌在身旁那一格，那格有東西就往上疊，做好就立在那裡；材料放在腳邊的地上也算）："
						.. recipe_line(r))
					or ("做法（craft，對象寫「" .. r.zh .. "」）：" .. recipe_line(r))
			end
		end
		local made = {}
		for _, r in ipairs(island_items.RECIPES) do
			if r.ingredients[name] then
				made[#made + 1] = r.zh
			end
		end
		if #made > 0 then
			more[#more + 1] = "可以拿來做：" .. table.concat(made, "、")
		end
		local f = food[name]
		if f then
			more[#more + 1] = "能直接吃（eat），一份約頂 " .. string.format("%.1f", f.kcal / MEAL_KCAL):gsub("%.0$", "")
				.. " 餐飯" .. (f.pathogen >= 0.1 and "；生吃容易鬧肚子，鬧得厲害會死" or "")
		end
		-- 會用壞的工具：用得了多久從磨損表印（SPEC §4.6）
		local wear = island_items.wear_line(name)
		if wear then
			more[#more + 1] = wear
		end
		more[#more + 1] = "一個約 " .. jin(island_items.kg(name))
		-- 沒有寫用法、也沒有做法和吃法的東西：世界裡沒有規則用到它，照實講
		local brief = island_items.USE[name]
			or (f and "能直接吃（eat）")
			or (#made > 0 and ("可以拿來做" .. table.concat(made, "、")))
			or (#more > 1 and more[1])
			or "目前沒有派得上用場的地方"
		if wear then
			brief = brief .. "；用久了會壞"
		end
		-- 構件：拆下來得回什麼（SPEC §4.5「拆除得回」），跟拆的回報同一句
		local ndef = core.registered_nodes[name]
		if ndef and ndef._salvage then
			brief = brief .. "；拆掉（pick_up）得回" .. island_items.salvage_zh(name)
		end
		add(name, "物品", zh, brief, more, aliases).craftable = made_here
	end

	-- 作物：全部從作物表算
	for id, c in pairs(island_farm.CROPS) do
		add("crop:" .. id, "作物", c.zh,
			("種子是%s，一斤種 %d 格（sow）；約 %d 天熟"):format(item_zh(c.seed):gsub("（.*）", ""), c.m2_per_seed, c.days),
			{
				("連續 %d 天沒水會枯死；熟了 %d 天不收也會枯"):format(c.wilt_days, c.overripe_days),
				("一格（一步見方）收約 %s 斤%s，缺過水的收得少"):format(tostring(c.yield_per_m2), item_zh(c.product):gsub("（.*）", "")),
				"長到哪了：" .. table.concat(c.stage_zh, " → "),
				"田要先整好（till）；靠雨水或離淡水兩步內才夠濕；離海兩步內會被鹽害死",
			}, {})
	end

	-- 動物：全部從物種表算
	for id, sp in pairs(island_animals.SPECIES) do
		local drops = {}
		for name in pairs(sp.drops or {}) do
			drops[#drops + 1] = item_zh(name):gsub("（.*）", "")
		end
		local brief = ACTIVE_ZH[sp.active]
			.. ((sp.flee_dist or 0) > 0 and ("；人走到 " .. sp.flee_dist .. " 步內就逃") or "；不躲人")
			.. (sp.school and "；在水邊可以捕（fish）" or
				(#drops > 0 and ("；打倒了（attack）有" .. table.concat(drops, "、")) or "；打倒了沒有東西可拿"))
			.. (sp.guide and ("；" .. sp.guide) or "")
		local more = {}
		local lf = sp.life
		if lf then
			local season = (lf.mating_doy[2] - lf.mating_doy[1] >= 360) and "整年都能懷"
				or (month_of(lf.mating_doy[1]) .. " 月到 " .. month_of(lf.mating_doy[2]) .. " 月是交配季")
			more[#more + 1] = ("約 %d 天長成；%s，懷 %d 天；最多活約 %d 年"):format(
				lf.maturity_days, season, lf.gestation_days, lf.max_age_days / 365)
			if (lf.litter or 1) > 1 then
				more[#more + 1] = "一胎生 " .. lf.litter .. " 隻"
			end
			if lf.eggs_per_year then
				more[#more + 1] = "母的一年下約 " .. lf.eggs_per_year .. " 顆蛋"
			end
			more[#more + 1] = "草不夠吃會瘦、會餓死；母的夠肥、附近有公的才懷得上"
		end
		if sp.school then
			more[#more + 1] = "用漁網捕得最多，削尖的竹竿其次，徒手最少"
		end
		add("animal:" .. id, "動物", sp.zh, brief, more, {})
	end

	-- 樹種、叫得出名字的灌叢：從資料印
	local function months(m)
		return (m[1] == 1 and m[2] == 12) and "整年" or (m[1] .. " 到 " .. m[2] .. " 月")
	end
	for id, sp in pairs(island_items.TREE_SPECIES) do
		local parts = { "用斧頭砍倒（chop_tree）得到原木和枝柴" }
		if sp.fruit then
			parts[#parts + 1] = ("%s結%s，不必砍樹就摘得到（gather），一次約 %d 個，摘過要等約 %d 天才再有"):format(
				months(sp.fruit.months), item_zh(sp.fruit.item):gsub("（.*）", ""), sp.fruit.n, sp.fruit.regrow_days)
		end
		if sp.fiber then
			parts[#parts + 1] = "葉子撕得出纖維（gather）"
		end
		add("tree:" .. id, "樹木與野生植物", sp.zh, table.concat(parts, "；"), {}, {})
	end
	for id, sp in pairs(island_items.BUSH_SPECIES) do
		add("bush:" .. sp.zh, "樹木與野生植物", sp.zh, ("一叢一叢長在地上；採了（gather）得到%s，一次約 %d，採過要等約 %d 天才再長"):format(
			item_zh(sp.gives):gsub("（.*）", ""), sp.n, sp.regrow_days), {}, {})
	end

	for _, w in ipairs(WORLD) do
		add(w[1], "地方與東西", w[2], w[3], {}, w[4])
	end
	-- 井：數字從「挖到一半的井」的定義印
	local well = core.registered_nodes["island_nodes:well_pit"]._well
	add("well", "地方與東西", "井",
		"井水是淡水，可以喝（drink）、可以裝水囊（fill_waterskin）；井是在土地上往下挖出來的（dig，對象寫「井」加方位，例如「井 北邊」，挖在身旁那一格）",
		{
			("要往下挖約 %d 公尺才見水；每往下一公尺約要一個人 %d 個小時的工，幾個人挖同一口，工是加在一起算的"):format(
				well.depth_m, well.hours_per_m),
			("一次挖約 %d 個小時就停下來；沒挖完的留著，站在旁邊再下一次 dig（對象寫「井」）就接著挖"):format(well.round_min / 60),
			"每挖深一公尺，挖出來的一擔土到手上",
			"石頭地挖不了",
		}, { "水井", "井水", "挖井", "挖到一半的井" })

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
			("%s；在%s；%s，挖一格約要 %d 分鐘、得到%s（dig，對象寫「%s」）"):format(
				src.look, src.where_zh, tool_zh(m), m.mins, got, m.names[2] or m.zh)
				.. (m.ore and "；挖完的那一格就沒有了，不會再長" or "；挖掉的那一格留下一個坑"),
			{}, aliases)
	end
	local F = island_nodes.FUMAROLE
	add("ore:" .. F.id, "地方與東西", F.zh, F.look .. "；" .. F.where_zh .. "；挖不動", {}, {})

	table.sort(entries, function(a, b)
		if a.cat ~= b.cat then
			return a.cat < b.cat
		end
		return a.zh < b.zh
	end)
end

-- 一句話：「水囊（空）：站在淡水邊可以裝滿（fill_waterskin），裝得下 1.8 公升」
function island_guide.brief(key)
	local e = by_key[key]
	return e and (e.zh .. "：" .. e.brief)
end

-- 一組 key（有重複沒關係）→ 快照的「通則」欄
function island_guide.briefs(keys)
	local out, done = {}, {}
	for _, k in ipairs(keys) do
		if not done[k] and #out < BRIEF_MAX then
			done[k] = true
			out[#out + 1] = island_guide.brief(k)
		end
	end
	return #out > 0 and out or nil
end

function island_guide.full(e)
	local s = "【" .. e.zh .. "】" .. e.brief
	for _, m in ipairs(e.more) do
		s = s .. "。" .. m
	end
	return s
end

-- 角色查通則：名字一模一樣的先、其次是對象裡提到的條目名最長的。
-- 同一個叫法對到好幾條（「竹筒」＝竹筒（空）和竹筒（滿））：有做法的那一條先，不然查不到怎麼做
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

-- 全部條目的全文，照類別分。角色提示詞最後接的就是這一份（附錄 G），
-- 所以這裡不能有給開發者看的話；同一份資料每次產生的字要一模一樣（提示詞不變才吃得到快取）
function island_guide.text()
	local out = {}
	local cat
	for _, e in ipairs(entries) do
		if e.cat ~= cat then
			cat = e.cat
			out[#out + 1] = "## " .. cat
			out[#out + 1] = ""
		end
		out[#out + 1] = "### " .. e.zh
		out[#out + 1] = ""
		out[#out + 1] = "- " .. e.brief
		for _, m in ipairs(e.more) do
			out[#out + 1] = "- " .. m
		end
		out[#out + 1] = ""
	end
	return table.concat(out, "\n")
end

function island_guide.export_md()
	return table.concat({ "# 通則", "",
		"這個世界裡人人都知道的事。**這份檔案是從遊戲資料自動產生的，不要手改**",
		"（改物品表、配方表、作物表、物種表或 `island_guide` 的世界元素表，再跑 `tools/selftest.sh`）。", "",
		"角色怎麼看到：下面各節的全文每一輪都接在角色提示詞的最後；",
		"拿在身上、看在眼裡的東西，快照的「通則」欄另外附上那一條的第一句。", "", "" }, "\n")
		.. island_guide.text()
end

function island_guide.entries()
	return entries
end

core.register_on_mods_loaded(function()
	build()
	-- 每次開機把最新的通則寫進世界資料夾；tools/selftest.sh 會把它抄回專案根目錄的 GUIDE.md
	core.safe_file_write(core.get_worldpath() .. "/GUIDE.md", island_guide.export_md())
end)
