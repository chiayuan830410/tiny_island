-- 東西的叫法，和「對象欄指的是哪一樣」（SPEC §4.3「對象怎麼認」）。
-- 每個從對象文字找出是哪一樣東西、哪一種動物、哪一種樹或作物的地方都走這裡，不各寫一套
-- （各寫一套時，熟鹿肉被認成生鹿肉、「用布、繩子」被認成要搓繩、「野果」被認成別的東西）。

-- 物品中文名（顯示與 target 解析用）。物品和方塊都在 registered_items 裡；
-- 不開遊戲的純計算測試只登記了其中一邊，所以兩邊都看
island_actors.item_zh = function(name)
	local def = core.registered_items[name] or core.registered_nodes[name]
	return (def and def.description and def.description ~= "" and def.description) or name
end

-- 去掉括號裡的份量、狀態（「生鹿肉（一塊）」→「生鹿肉」）
local function short_zh(name)
	return (island_actors.item_zh(name):gsub("（.*）", ""))
end
island_actors.short_zh = short_zh

-- ------------------------------------------------------------------
-- entry＝{ key, names＝正式叫法, loose＝統稱（「果」「鹿」，只在沒有正式叫法對得上時才算）}
-- ------------------------------------------------------------------
local FIT_EXACT, FIT_IN, FIT_PART, FIT_LOOSE = 3, 2, 1, 0
island_actors.FIT_IN = FIT_IN

-- text 裡 nm 第一個「沒被更長的名字包住」的位置（「熟鹿肉」裡的「鹿肉」不算提到鹿肉）
local function free_at(text, nm, vocab)
	local from = 1
	while true do
		local p = text:find(nm, from, true)
		if not p then
			return nil
		end
		local q = p + #nm - 1
		local covered = false
		for _, v in ipairs(vocab) do
			if #v > #nm and v:find(nm, 1, true) then
				local s = 1
				while not covered do
					local a = text:find(v, s, true)
					if not a or a > p then
						break
					end
					covered = a + #v - 1 >= q
					s = a + 1
				end
			end
			if covered then
				break
			end
		end
		if not covered then
			return p
		end
		from = q + 1
	end
end

local function better(f, g)
	if f.tier ~= g.tier then
		return f.tier > g.tier
	end
	return f.len > g.len
end
island_actors.better_fit = better

-- 對象 text 提到了 entries 裡的哪些：回傳 key → { tier, len, pos, name }。
-- extra＝不在 entries 裡、但也叫得出名字的東西（只用來判斷「有沒有被更長的名字包住」）
function island_actors.mentions(text, entries, extra)
	local vocab, main = {}, {}
	for _, e in ipairs(entries) do
		for _, n in ipairs(e.names) do
			vocab[#vocab + 1], main[n] = n, true
		end
	end
	for _, n in ipairs(extra or {}) do
		vocab[#vocab + 1], main[n] = n, true
	end
	local out = {}
	if (text or "") == "" then
		return out
	end
	for _, e in ipairs(entries) do
		local best
		local function offer(f)
			if not best or better(f, best) then
				best = f
			end
		end
		for _, n in ipairs(e.names) do
			if n ~= "" then
				if text == n then
					offer({ tier = FIT_EXACT, len = #n, pos = 1, name = n })
				else
					local p = free_at(text, n, vocab)
					if p then
						offer({ tier = FIT_IN, len = #n, pos = p, name = n })
					elseif n:find(text, 1, true) then
						offer({ tier = FIT_PART, len = #text, pos = 1, name = text })
					end
				end
			end
		end
		for _, n in ipairs(e.loose or {}) do
			local p = not main[n] and free_at(text, n, vocab)
			if p then
				offer({ tier = FIT_LOOSE, len = #n, pos = p, name = n })
			end
		end
		out[e.key] = best
	end
	return out
end

-- 從在場的 present（key 的清單，照先後排好：近的先、身上的順序）挑對象指的那一個。
-- 回傳 i, named：i＝present 的第幾個；沒挑到而 named 有值＝指名了卻不在（named＝對象裡那樣東西的叫法）；
-- 兩個都 nil＝對象裡沒有叫得出名字的東西。opts.strict＝對象裡要寫出完整的名字才算；opts.extra 同 mentions
function island_actors.pick_named(text, entries, present, opts)
	opts = opts or {}
	local fit = island_actors.mentions(text, entries, opts.extra)
	local min = opts.strict and FIT_IN or FIT_LOOSE
	local bi, bf
	for i, key in ipairs(present) do
		local f = fit[key]
		if f and f.tier >= min and (not bf or better(f, bf)) then
			bi, bf = i, f
		end
	end
	if bi then
		return bi
	end
	local nf
	for _, e in ipairs(entries) do
		local f = fit[e.key]
		if f and f.tier >= min and (not nf or better(f, nf)) then
			nf = f
		end
	end
	return nil, nf and nf.name
end

-- 所有拿得起來的東西（有重量的就是拿得起來的）。叫法＝全名、去掉括號的名字、做出它的配方名稱
local item_entry_list
function island_actors.item_entries()
	if item_entry_list then
		return item_entry_list
	end
	local alias = {}
	for _, r in ipairs(island_items.RECIPES) do
		local a = alias[r.product] or {}
		a[#a + 1] = r.zh
		for _, x in ipairs(r.also or {}) do
			a[#a + 1] = x
		end
		alias[r.product] = a
	end
	local keys = {}
	for name in pairs(island_items.KG) do
		keys[#keys + 1] = name
	end
	table.sort(keys) -- 同分時的先後要固定
	local list = {}
	for _, k in ipairs(keys) do
		local names = { island_actors.item_zh(k), short_zh(k) }
		for _, x in ipairs(alias[k] or {}) do
			names[#names + 1] = x
		end
		list[#list + 1] = { key = k, names = names }
	end
	item_entry_list = list
	return list
end

-- 全部東西的叫法（別類的對象拿來判斷「有沒有被更長的東西名字包住」）
local item_vocab_list
function island_actors.item_vocab()
	if not item_vocab_list then
		item_vocab_list = {}
		for _, e in ipairs(island_actors.item_entries()) do
			for _, n in ipairs(e.names) do
				item_vocab_list[#item_vocab_list + 1] = n
			end
		end
	end
	return item_vocab_list
end

local function sorted_keys(t)
	local keys = {}
	for k in pairs(t) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	return keys
end

-- 樹：樹種的名字；竹子另算一種。「樹」是統稱
local tree_entry_list
function island_actors.tree_entries()
	if not tree_entry_list then
		tree_entry_list = { { key = "bamboo", names = { core.registered_nodes["island_nodes:bamboo"].description } } }
		for _, id in ipairs(sorted_keys(island_items.TREE_SPECIES)) do
			tree_entry_list[#tree_entry_list + 1] = { key = id, names = { island_items.TREE_SPECIES[id].zh }, loose = { "樹" } }
		end
	end
	return tree_entry_list
end
function island_actors.tree_kind(base)
	if core.get_node(base).name == "island_nodes:bamboo" then
		return "bamboo"
	end
	local _, id = island_items.tree_species(base)
	return id
end

-- 動物：種名；名字的最後一個字是統稱（「鹿」＝梅花鹿），除非那個字本身就是另一種動物的名字（「豬」）
local animal_entry_list
function island_actors.animal_entries()
	if not animal_entry_list then
		animal_entry_list = {}
		for _, id in ipairs(sorted_keys(island_animals.SPECIES)) do
			local zh = island_animals.SPECIES[id].zh
			local last = zh:match("[\194-\244][\128-\191]*$")
			animal_entry_list[#animal_entry_list + 1] = { key = id, names = { zh }, loose = { last ~= zh and last or nil } }
		end
	end
	return animal_entry_list
end

-- 作物：作物名、種子的名字、平常的叫法（island_farm.CROPS 的 also）
local crop_entry_list
function island_actors.crop_entries()
	if not crop_entry_list then
		crop_entry_list = {}
		for _, id in ipairs(sorted_keys(island_farm.CROPS)) do
			local c = island_farm.CROPS[id]
			local names = { c.zh, island_actors.item_zh(c.seed), short_zh(c.seed) }
			for _, a in ipairs(c.also or {}) do
				names[#names + 1] = a
			end
			crop_entry_list[#crop_entry_list + 1] = { key = id, names = names }
		end
	end
	return crop_entry_list
end

-- 對象指的是哪一種作物（nil＝沒提到）
function island_actors.crop_named(text)
	local ids = {}
	for i, e in ipairs(island_actors.crop_entries()) do
		ids[i] = e.key
	end
	local i = island_actors.pick_named(text or "", island_actors.crop_entries(), ids, { extra = island_actors.item_vocab() })
	return i and ids[i]
end

-- 對象指的是身上的哪一樣（held 的順序＝同分時的先後）。回傳 物品 id, named（見 pick_named）
function island_actors.pick_held(st, text, filter)
	local keys = {}
	for _, it in ipairs(st.held) do
		if not filter or filter(it.name) then
			keys[#keys + 1] = it.name
		end
	end
	local i, named = island_actors.pick_named(text, island_actors.item_entries(), keys)
	return i and keys[i], named
end

-- entries 裡只留這些 key 的（例如只看柴、只看吃的）
function island_actors.entries_of(keys)
	local want, out = {}, {}
	for _, k in ipairs(keys) do
		want[k] = true
	end
	for _, e in ipairs(island_actors.item_entries()) do
		if want[e.key] then
			out[#out + 1] = e
		end
	end
	return out
end


-- 樹的代號（「看到」欄的「樹#172,180」）：只看井號後面的座標，前面那個字怎麼寫都認
-- （模型偶爾寫成簡體「树#…」）。回傳 x, z, 代號在對象欄裡的那一段字；沒有代號＝nil
function island_actors.tree_ref(text)
	local code = (text or ""):match("#%s*%-?%d+%s*,%s*%-?%d+")
	if not code then
		return nil
	end
	local x, z = code:match("(%-?%d+)%s*,%s*(%-?%d+)")
	return tonumber(x), tonumber(z), code
end

-- 叫得出名字的一切：物品、樹、灌叢、動物、作物、構件（動物、作物的表不在時不算：不開遊戲的純計算測試）。
-- key 前面加上是哪一類，各表的 key 才不會撞在一起
local all_entry_list
function island_actors.all_entries()
	if all_entry_list then
		return all_entry_list
	end
	local list = {}
	local function take(kind, entries)
		for _, e in ipairs(entries) do
			list[#list + 1] = { key = kind .. ":" .. e.key, names = e.names, loose = e.loose }
		end
	end
	take("item", island_actors.item_entries())
	take("tree", island_actors.tree_entries())
	local bushes = {}
	for _, id in ipairs(sorted_keys(island_items.BUSH_SPECIES)) do
		local b = island_items.BUSH_SPECIES[id]
		bushes[#bushes + 1] = { key = id, names = { b.zh }, loose = b.loose }
	end
	take("bush", bushes)
	if island_animals then
		take("animal", island_actors.animal_entries())
	end
	if island_farm then
		take("crop", island_actors.crop_entries())
	end
	local parts = {}
	for _, name in ipairs(sorted_keys(core.registered_nodes)) do
		local def = core.registered_nodes[name]
		if def.groups and (def.groups.buildpart or 0) > 0 and def.description and def.description ~= "" then
			parts[#parts + 1] = { key = name, names = { def.description } }
		end
	end
	take("part", parts)
	all_entry_list = list
	return list
end

-- 對象欄裡認得的名字（哪一類都算）；一個也認不出＝nil。回報「附近沒看到 X」用（SPEC §4.3「指名了卻沒有」）
function island_actors.name_in(text)
	local fit = island_actors.mentions(text or "", island_actors.all_entries())
	local best
	for _, e in ipairs(island_actors.all_entries()) do -- 照表的順序看：同分時挑哪一個要固定
		local f = fit[e.key]
		if f and (not best or better(f, best)) then
			best = f
		end
	end
	return best and best.name
end
