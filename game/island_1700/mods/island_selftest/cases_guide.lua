-- 通則（SPEC §0 常識、附錄 G）：條目不重複、世界裡有的東西都有條目、數字跟資料一致、跟程式的規則對得上。
-- 全部是查資料，不用等世界，幾秒內跑完。

local case, T = island_selftest.case, island_selftest.T

local function by_key()
	local out = {}
	for _, e in ipairs(island_guide.entries()) do
		out[e.key] = e
	end
	return out
end

-- 物品名去掉份量（「米（一斤裝）」→「米」）
local function item_zh_bare(name)
	local def = core.registered_items[name]
	return ((def and def.description or name):gsub("（.*）", ""))
end

-- 一條的每一行（第一句＋其餘）
local function lines_of(e)
	local out = { e.brief }
	for _, m in ipairs(e.more) do
		out[#out + 1] = m
	end
	return out
end

-- 這一行有沒有印這個做法編號（「做#6」不能對到「做#61」：後面不能接著數字）
local function has_tag(line, tag)
	local from = 1
	while true do
		local _, e = line:find(tag, from, true)
		if not e then
			return false
		end
		if not line:sub(e + 1, e + 1):match("%d") then
			return true
		end
		from = e + 1
	end
end

-- 「約要 …」那一段換回分鐘（跟 island_guide.duration_zh 反過來算，拿來核對，不共用那支函式）
local function parse_mins(line)
	local s = line:match("約要 (.-)$")
	if not s then
		return nil
	end
	local h, m = s:match("^(%d+) 小時 (%d+) 分鐘$")
	if h then
		return tonumber(h) * 60 + tonumber(m)
	end
	h = s:match("^(%d+) 個小時$")
	if h then
		return tonumber(h) * 60
	end
	m = s:match("^(%d+) 分鐘$")
	return m and tonumber(m)
end

case("通則：條目不重複、每一條裡沒有重複的句子", function()
	local zh, keys = {}, {}
	for _, e in ipairs(island_guide.entries()) do
		T.check(not zh[e.zh], "條目名重複：" .. e.zh)
		T.check(not keys[e.key], "條目 key 重複：" .. e.key)
		zh[e.zh], keys[e.key] = true, true
		local seen = {}
		for _, line in ipairs(lines_of(e)) do
			T.check(not seen[line], "「" .. e.zh .. "」有重複的一行：" .. line)
			seen[line] = true
		end
		-- 一條裡同一個動作的同一句話只講一次（以前熟飯、烤物「能直接吃（eat）」兩行）
		local full = island_guide.full(e)
		local _, n = full:gsub("能直接吃（eat）", "")
		T.check(n <= 1, "「" .. e.zh .. "」講了 " .. n .. " 次能直接吃：" .. full)
	end
	-- 拿掉重複的同時不能把該有的拿掉：能吃的東西講一次能吃、當材料的東西講得出能做什麼
	local e = by_key()
	for _, f in ipairs(island_items.FOOD) do
		local full = island_guide.full(e[f.name])
		local _, n = full:gsub("能直接吃（eat），一份約頂", "")
		T.eq(n, 1, "「" .. e[f.name].zh .. "」講能吃、頂幾餐（" .. full .. "）")
	end
	for _, r in ipairs(island_items.RECIPES) do
		for name in pairs(r.ingredients) do
			-- 裝著水的容器每一格水量的條目不在全文裡（SPEC 附錄 G，併進容器那一條），用 entry() 拿
			local m = island_guide.entry(name)
			T.check(m, "材料有條目：" .. name)
			local ok = false
			for _, line in ipairs(lines_of(m)) do
				ok = ok or (line:find("可以拿來做", 1, true) and line:find(r.zh, 1, true)) ~= nil
			end
			T.check(ok, "「" .. m.zh .. "」講得出能拿來做" .. r.zh .. "：" .. island_guide.full(m))
		end
	end
end)

case("通則：世界裡有的物品、構件、方塊、動物、作物、樹種、灌叢都有條目（不列的在資料裡寫明理由）", function()
	local e = by_key()
	for name, def in pairs(core.registered_craftitems) do
		if name:find("^island_") then
			-- entry()：裝著水的容器每一格水量的條目不在全文裡，但條目要有（快照的「通則」欄用）
			T.check(island_guide.entry(name), "物品沒有條目：" .. name .. "（" .. tostring(def.description) .. "）")
		end
	end
	for name in pairs(core.registered_nodes) do
		local key = island_guide.node_key(name)
		T.check(key ~= nil, "方塊沒有對應的條目、也沒標明不列：" .. name)
		if key then
			T.check(e[key], "方塊 " .. name .. " 對應的條目不存在：" .. key)
		end
	end
	for id in pairs(island_animals.SPECIES) do
		T.check(e["animal:" .. id], "動物沒有條目：" .. id)
	end
	for id in pairs(island_farm.CROPS) do
		T.check(e["crop:" .. id], "作物沒有條目：" .. id)
	end
	for id in pairs(island_items.TREE_SPECIES) do
		T.check(e["tree:" .. id], "樹種沒有條目：" .. id)
	end
	for _, sp in pairs(island_items.BUSH_SPECIES) do
		T.check(e["bush:" .. sp.zh], "灌叢沒有條目：" .. sp.zh)
	end
	-- 遺體與遺物（D37）
	T.check(e.remains, "有遺體那一條")
	T.check((island_guide.lookup("遺物") or ""):find("散落在遺體旁邊的地上", 1, true), "查遺物查得到遺體那一條")
end)

case("通則：每條配方的工時、材料跟配方表一致（不四捨五入、裝著水的容器照實講）", function()
	local e = by_key()
	for _, r in ipairs(island_items.RECIPES) do
		T.eq(r.mins, math.floor(r.mins), r.zh .. " 的工時是整數分鐘")
		-- 沒有固定成品的做法（開爐、重打）掛在 under 那樣東西的條目底下
		-- 裝著水的容器每一格水量的條目不列在全文裡（併進容器那一條），用 entry() 拿
		local entry = island_guide.entry(r.product or r.under)
		T.check(entry, "配方的成品有條目：" .. (r.product or r.under))
		-- 這條配方的材料在一行裡該怎麼寫
		local want = {}
		for name, n in pairs(r.ingredients) do
			local w = island_items.WATER_ITEM[name]
			want[#want + 1] = w and ("裝著 %s 公升%s的%s×%d"):format(island_items.fmt_l(w.l),
				w.boiled and "燒開過的水" or "水", w.c.zh, n) or (item_zh_bare(name) .. "×" .. n)
		end
		-- 每一條做法印著它自己的做法編號（D70，SPEC 附錄 G）：找「做法 做#n 名稱（craft」開頭的那一行——
		-- 同一個名稱有好幾條配方（醃魚用鹽或粗鹽、刮皮分獸皮大小、燒炭分木頭）各有各的號，所以只會對到一行
		local tag = island_refs.recipe_tag(r)
		T.check(tag and tag:find("^做#%d+$"), r.zh .. " 有做法編號")
		local line, same_name = nil, {}
		for _, m in ipairs(entry.more) do
			if m:find("做法 " .. tag .. " " .. r.zh .. "（craft", 1, true) == 1 then
				same_name[#same_name + 1] = m
				local all = true
				for _, s in ipairs(want) do
					all = all and m:find(s, 1, true) ~= nil
				end
				line = line or (all and m or nil)
			end
		end
		T.check(line, entry.zh .. " 有「" .. r.zh .. "」的做法，材料是 " .. table.concat(want, "、") .. "（"
			.. table.concat(same_name, "｜") .. "）")
		T.eq(parse_mins(line), r.mins, entry.zh .. " 的工時（" .. line .. "）")
		T.eq(#same_name, 1, entry.zh .. " 裡「" .. tag .. "」只印在一行")
		-- 用它當材料的那幾樣，「可以拿來做」那一行列得出這一條的號
		for name in pairs(r.ingredients) do
			local ok = false
			for _, m in ipairs(lines_of(island_guide.entry(name))) do
				ok = ok or (m:find("可以拿來做", 1, true) ~= nil and has_tag(m, tag))
			end
			T.check(ok, "「" .. island_guide.entry(name).zh .. "」的「可以拿來做」列得出 " .. tag)
		end
	end
	-- 一個做法編號只當一條做法的開頭
	local heads = {}
	for _, e in ipairs(island_guide.entries()) do
		for _, m in ipairs(e.more) do
			local tag = m:match("^做法 (做#%d+) ")
			if tag then
				T.check(not heads[tag], tag .. " 是兩條做法的開頭：" .. e.zh .. "、" .. tostring(heads[tag]))
				heads[tag] = e.zh
			end
		end
	end
end)

case("通則：不是配方的做法（開井、挖炭坑、摘果、撕纖維、撿枯枝、採灌叢、割茅草、撿貝殼、撿珊瑚石、撿石塊、擠奶）號印在講它的那一條", function()
	local e = by_key()
	local function has(key, id, action)
		local tag = island_refs.method_tag(id)
		T.check(tag, id .. " 有做法編號")
		local full = island_guide.full(e[key])
		T.check(full:find("（" .. action .. "，", 1, true) and has_tag(full, "寫" .. tag),
			e[key].zh .. " 講得出 " .. id .. " 的號（" .. tostring(tag) .. "）：" .. full)
	end
	has("well", "dig:well", "dig")
	has("charcoal_pit", "dig:charcoal_pit", "dig")
	has("grass", "gather:thatch", "gather")
	has("gravel", "gather:stone", "gather")
	has("sand", "gather:shell", "gather")
	has("sand", "gather:coral_stone", "gather")
	has("tree", "gather:fruit", "gather")
	has("tree", "gather:deadwood", "gather")
	for id, sp in pairs(island_items.TREE_SPECIES) do
		has("tree:" .. id, "gather:deadwood", "gather")
		if sp.fruit then
			has("tree:" .. id, "gather:fruit", "gather")
		end
		if sp.fiber then
			has("tree:" .. id, "gather:fiber", "gather")
		end
	end
	for _, sp in pairs(island_items.BUSH_SPECIES) do
		has("bush:" .. sp.zh, "gather:bush", "gather")
	end
	for id, sp in pairs(island_animals.SPECIES) do
		if sp.life and sp.life.milk then
			has("animal:" .. id, "gather:milk", "gather")
		end
	end
	-- 扒開炭坑取炭：SPEC §4.3 挖掘那一列寫的是 target＝那個炭坑的編號（那時候坑已經在，有編號可寫）
	T.check(island_guide.full(e.charcoal_pit):find("扒開蓋著土的炭坑取炭（dig，target 寫那個炭坑的編號）", 1, true), "扒開炭坑寫的是炭坑的編號")
	-- 裝著水的容器那一條：鍋裡幾公升各一條燒開水，各印各的號
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		if c.on_fire then
			local full = island_guide.full(e[c.empty])
			for n = 1, c.steps do
				for _, r in ipairs(island_items.RECIPES) do
					if r.product == c.boiled[n] then
						T.check(has_tag(full, island_refs.recipe_tag(r)), c.zh .. " 那一條有 " .. n .. " 格水的燒開水的號：" .. full)
					end
				end
			end
		end
	end
end)

case("通則：對象怎麼寫照 D70 的欄位講——沒有「對象寫「X」」「不寫＝」「會先走過去」「照先後挑」這類世界替他決定的句子", function()
	local text = island_guide.text() .. island_guide.full_text()
	-- 裝著水的容器每一格水量的條目不在全文裡，快照的「通則」欄會附，一樣要查
	for name in pairs(island_items.WATER_ITEM) do
		text = text .. "\n" .. island_guide.full(island_guide.entry(name))
	end
	for _, bad in ipairs({ "對象寫", "對象加", "對象後面加", "不寫＝", "不寫就", "沒寫就", "不填", "會先走過去", "走過去",
		"照上面的先後", "排在最前面", "挑一種", "要寫方位", "同一個方位", "寫「上面」", "最近的" }) do
		local at = text:find(bad, 1, true)
		T.check(not at, "通則不該有「" .. bad .. "」：" .. (at and text:sub(math.max(1, at - 60), at + 90) or ""))
	end
end)

case("通則：跟程式的規則對得上（淡水、鍋、肉、雞、石鎬、交配季、沒有的動作）", function()
	T.fine_weather() -- 露天的火下雨會熄（SPEC §3.3）：不看當時的天氣
	local e = by_key()
	-- 溪水、井水：喝、裝的講法是同一套，列的容器一樣（以前井只寫水囊）
	local list = island_items.water_container_names("、")
	for _, k in ipairs({ "stream", "well" }) do
		T.check(e[k].brief:find("可以把身上空的" .. list .. "裝滿（fill_waterskin）", 1, true), k .. "：" .. e[k].brief)
		-- D70：不在旁邊就做不成，世界不帶他走過去
		T.check(e[k].brief:find("不在旁邊就喝不到、裝不了", 1, true), k .. " 講明不在旁邊就做不成：" .. e[k].brief)
	end
	-- 空容器：水從哪裡來寫在 with，水要就在旁邊（D70；原本寫「不在旁邊會先走過去」）
	for _, c in ipairs(island_items.WATER_CONTAINERS) do
		local b = e[c.empty].brief
		T.check(b:find("裝水（fill_waterskin，with 寫水從哪裡來）", 1, true) and b:find("就在旁邊才裝得到", 1, true), c.zh .. "：" .. b)
	end
	-- 鍋：煮飯鍋裡要有水（水少是飯、水多是粥，SPEC §4.3 煮飯）
	T.check(e["island_items:iron_pot"].brief:find("鍋裡要有水", 1, true), "鐵鍋講到煮飯鍋裡要有水")
	-- 生肉：每一種都寫得出怎麼得到（從屍體上割下來，butcher；以前生鹿肉少了）
	for _, f in ipairs(island_items.FOOD) do
		if f.name:find("_raw$") and f.name ~= "island_items:fish_raw" then
			T.check(e[f.name].brief:find("（butcher）", 1, true), "生肉寫得出怎麼得到：" .. e[f.name].brief)
		end
	end
	-- 雞是孵蛋，不是懷胎；鹿的交配季照月曆（244–334 天＝9–11 月）
	local chicken = island_guide.full(e["animal:chicken"])
	T.check(not chicken:find("懷", 1, true) and chicken:find("孵 21 天", 1, true), "雞講孵不講懷：" .. chicken)
	T.check(island_guide.full(e["animal:deer"]):find("9 月到 11 月是交配季", 1, true), "鹿的交配季：" .. island_guide.full(e["animal:deer"]))
	-- 石鎬：敲礦、敲石頭地用（SPEC §3.5.4）；會用壞的工具一句話後面自動加「用久了會壞」（附錄 G）
	T.eq(e["island_items:stone_pick"].brief, island_items.USE["island_items:stone_pick"] .. "；用久了會壞", "石鎬的一句話")
	-- （原本這裡查「通則沒寫傷人」：那時 attack 只獵動物。D43 起人可以打人、D45 黑熊會傷人，這條前提不在了）
	-- 每一條的全文都看（物品的條目不在固定的那一份裡，附錄 G）
	local text = island_guide.text() .. island_guide.full_text()
	-- 括號裡的動作名都是真的有的動作（brain/character_system.txt 的動作清單）
	local ACTIONS = {}
	for a in ("lie_with walk chop_tree pick_up put_down drink fill_waterskin eat start_fire write add_fuel put_out put_on take_off bellows lead tether release yoke unyoke cook_rice craft place open close "
		.. "dig till sow harvest fish attack butcher stop_bleeding speak sleep rest observe consult gather give"):gmatch("%S+") do
		ACTIONS[a] = true
	end
	for a in text:gmatch("（(%l[%l_]*)") do
		T.check(ACTIONS[a], "通則裡的動作名是有的動作：" .. a)
	end
	-- 通則裡出現的英文小寫字只有動作名和欄位名（brain/action_schema.json 的那一組）
	local FIELDS = { target = true, to = true, with = true, count = true, at = true, text = true, name_child = true }
	for a in text:gmatch("%l[%l_]+") do
		T.check(ACTIONS[a] or FIELDS[a], "通則裡的英文字是動作名或欄位名：" .. a)
	end
end)
