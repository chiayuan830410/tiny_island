-- 採集（SPEC §4.3 採集）：從還長著的東西上拿——摘果、撕纖維、割茅草、撿石塊。
-- 樹不必砍倒；採過的要過一陣子才再有（記在存檔裡）。

local storage = core.get_mod_storage()
local GATHER_S = 1800       -- 採一次花多久（模擬秒；半小時，SPEC §4.3）【假設】
local GATHER_SEE_M = 20     -- 這麼近的才會自己走過去（公尺）
local THATCH_KG = 3         -- 一捆茅草幾公斤（從那一格草地的草量扣）
local THATCH_MAX = 4        -- 一次最多割幾捆
local STONE_N = 2           -- 一次撿幾塊石頭
local WILD_FRUIT = { item = "island_items:fruit", n = 6, months = { 1, 12 }, regrow_days = 120 } -- 掛著果子的樹【假設】
local FIBER_FROM_TREE = { n = 3, regrow_days = 120 } -- 林投葉【假設】

-- 海邊撿得到的（沙灘上浪打得到的地方）：一次撿幾個。跟石塊一樣撿不完【假設：浪每天打上新的；實際上一片沙灘的殼有限】
local BEACH = {
	{ item = "island_items:shell", n = 6, measure = " 斤", loose = { "殼", "蚵殼", "蠔殼", "螺殼" } },  -- 半小時約 3.6 公斤【假設】
	{ item = "island_items:coral_stone", n = 2, measure = " 塊", loose = { "珊瑚", "咾咕石" } },      -- 一塊 2 公斤，同石塊
}
local BEACH_SEA_M = 2 -- 沙離海水這麼近（公尺）才算浪打得到的沙灘

-- 20 公尺內最近的一格露天的沙灘（旁邊就是海水）
local function beach_near(pos)
	local sands = core.find_nodes_in_area_under_air(vector.offset(pos, -GATHER_SEE_M, -6, -GATHER_SEE_M),
		vector.offset(pos, GATHER_SEE_M, 6, GATHER_SEE_M), { "island_nodes:sand" })
	table.sort(sands, function(a, b) return vector.distance(pos, a) < vector.distance(pos, b) end)
	for _, p in ipairs(sands) do
		if vector.distance(pos, p) <= GATHER_SEE_M and core.find_node_near(p, BEACH_SEA_M, { "group:sea" }) then
			return p
		end
	end
end

local function key(kind, p)
	return ("gather:%s:%d,%d"):format(kind, p.x, p.z)
end

-- 上次採過之後過了夠久沒有
local function regrown(kind, p, regrow_days)
	local last = tonumber(storage:get_string(key(kind, p)))
	return not last or island_clock.day() - last >= regrow_days
end

local function in_season(months)
	local m = island_clock.month_of(island_clock.day())
	return m >= months[1] and m <= months[2]
end

-- 這棵樹現在摘得到什麼果（沒有就 nil）
local function fruit_of(base)
	local sp = island_items.tree_species(base)
	local f = sp and sp.fruit
	if not f then
		-- 樹冠掛著果子的雜樹：野果
		local tree = island_items.collect_tree(base)
		for _, lp in ipairs(tree and tree.leaves or {}) do
			if core.get_node(lp).name == "island_nodes:leaves_fruit" then
				f = WILD_FRUIT
				break
			end
		end
	end
	return f and in_season(f.months) and regrown("fruit", base, f.regrow_days) and f or nil
end
island_actors.fruit_of = fruit_of

-- 快照用：這棵樹叫什麼、現在結著什麼
function island_actors.tree_text(base)
	local sp = island_items.tree_species(base)
	local f = fruit_of(base)
	return "一棵" .. (sp and sp.zh or "樹") .. (f and ("，結著" .. island_actors.item_zh(f.item):gsub("（.*）", "")) or "")
end

-- 附近叫得出名字的灌叢（月桃、黃藤）：{ pos, zh, sp }，由近到遠
function island_actors.named_bushes(pos, r)
	local out = {}
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -r, -6, -r), vector.offset(pos, r, 6, r),
		{ "island_nodes:bush" })) do
		local sp = island_items.bush_species(p)
		if sp then
			out[#out + 1] = { pos = p, zh = sp.zh, sp = sp }
		end
	end
	table.sort(out, function(a, b) return vector.distance(pos, a.pos) < vector.distance(pos, b.pos) end)
	return out
end

local function zh(item)
	return (island_actors.item_zh(item):gsub("（.*）", ""))
end

-- 走到 p 旁邊、花一點時間，然後 fn(st)
local function go_and(st, pos, p, fn)
	local act = { kind = "busy", left = GATHER_S, done = fn }
	local d = vector.distance(pos, p)
	if d > 2 then
		local dir = vector.direction(p, { x = pos.x, y = p.y, z = pos.z })
		island_actors.walk_to(st, { x = p.x + dir.x * 1.2, y = pos.y, z = p.z + dir.z * 1.2 }, act)
	else
		st.act = act
	end
end

-- 拿得動幾個就說幾個：多的 add_to_held 會放在腳邊
-- （測試抓到：身上太重、石塊一塊都沒拿到，卻回報「撿了石塊 2 塊」）
local function take(st, item, n, said)
	local fit = math.min(n, island_actors.fits(st, item))
	island_actors.add_to_held(st, item, n)
	if fit >= n then
		st.wake = said
	elseif fit > 0 then
		st.wake = said .. "；身上只拿得動 " .. fit .. "，其餘的放在腳邊"
	else
		st.wake = said .. "；可是身上已經重得拿不動，都放在腳邊"
	end
end

function island_actors.do_gather(st, target)
	target = target or ""
	local pos = st.obj:get_pos()
	-- 附近採得到的東西：{ names＝叫法, loose＝統稱（「果」「草」，沒有叫法對得上時才算）, at＝位置, run＝到了之後做什麼 }
	local cands = {}
	for _, base in ipairs(island_actors.tree_bases_near(pos, GATHER_SEE_M)) do
		if core.get_node(base).name == "island_nodes:tree" then
			local sp = island_items.tree_species(base)
			local f = fruit_of(base)
			if f then
				cands[#cands + 1] = { names = { zh(f.item), sp and sp.zh }, loose = { "樹", "果", "摘" }, at = base, run = function(st2)
					storage:set_string(key("fruit", base), tostring(island_clock.day()))
					take(st2, f.item, f.n, "摘了" .. zh(f.item) .. " " .. f.n .. " 個")
				end }
			end
			if sp and sp.fiber and regrown("fiber", base, FIBER_FROM_TREE.regrow_days) then
				cands[#cands + 1] = { names = { zh("island_items:fiber"), sp.zh }, loose = { "葉" }, at = base, run = function(st2)
					storage:set_string(key("fiber", base), tostring(island_clock.day()))
					take(st2, "island_items:fiber", FIBER_FROM_TREE.n, "撕了" .. sp.zh .. "的葉子，得到纖維 " .. FIBER_FROM_TREE.n .. " 束")
				end }
			end
		end
	end
	for _, b in ipairs(island_actors.named_bushes(pos, GATHER_SEE_M)) do
		if regrown("bush", b.pos, b.sp.regrow_days) then
			cands[#cands + 1] = { names = { b.zh, zh(b.sp.gives) }, loose = b.sp.loose, at = b.pos, run = function(st2)
				storage:set_string(key("bush", b.pos), tostring(island_clock.day()))
				take(st2, b.sp.gives, b.sp.n, "採了" .. b.zh .. "，得到" .. zh(b.sp.gives) .. " " .. b.sp.n)
			end }
		end
	end
	-- 茅草：腳下或身邊的草地，割多少從那一格的草量扣（鹿吃的是同一份草）
	local grass = core.find_node_near(pos, 3, { "island_nodes:grass", "island_nodes:grass_dark" }, true)
	if grass and island_grass then
		cands[#cands + 1] = { names = { zh("island_items:thatch") }, loose = { "草", "割" }, at = vector.offset(grass, 0, 1, 0), run = function(st2)
			local p2 = st2.obj:get_pos()
			local n = math.min(THATCH_MAX, math.floor(island_grass.kg(p2.x, p2.z, p2.y) / THATCH_KG))
			if n < 1 then
				st2.wake = "這裡的草太稀，割不成捆"
				return
			end
			island_grass.eat(p2.x, p2.z, p2.y, n * THATCH_KG)
			take(st2, "island_items:thatch", n, "割了茅草 " .. n .. " 捆")
		end }
	end
	-- 海邊：浪打得到的沙灘上撿貝殼、珊瑚石（SPEC §3.5.3）
	local beach = beach_near(pos)
	if beach then
		for _, b in ipairs(BEACH) do
			cands[#cands + 1] = { names = { zh(b.item) }, loose = b.loose, at = vector.offset(beach, 0, 1, 0), run = function(st2)
				take(st2, b.item, b.n, "在沙灘上撿了" .. zh(b.item) .. " " .. b.n .. b.measure)
			end }
		end
	end
	local gravel = core.find_node_near(pos, GATHER_SEE_M, { "island_nodes:gravel" }, true)
	if gravel then
		cands[#cands + 1] = { names = { zh("island_items:stone"), "卵石" }, loose = { "石" }, at = vector.offset(gravel, 0, 1, 0), run = function(st2)
			take(st2, "island_items:stone", STONE_N, "撿了石塊 " .. STONE_N .. " 塊")
		end }
	end

	-- 指名的照 SPEC §4.3「對象怎麼認」對名字（「野果」不會因為有個「果」字就摘到椰子）；
	-- 同樣對得上的採最近的；沒指名就採最近的
	table.sort(cands, function(a, b) return vector.distance(pos, a.at) < vector.distance(pos, b.at) end)
	local pick = target == "" and cands[1] or nil
	if target ~= "" then
		local keys = {}
		for i, c in ipairs(cands) do
			c.key, keys[i] = i, i
		end
		local vocab = table.copy(island_actors.item_vocab())
		for _, sp in pairs(island_items.TREE_SPECIES) do
			vocab[#vocab + 1] = sp.zh
		end
		for _, sp in pairs(island_items.BUSH_SPECIES) do
			vocab[#vocab + 1] = sp.zh
		end
		local i = island_actors.pick_named(target, cands, keys, { extra = vocab })
		pick = i and cands[i]
	end
	if not pick then
		-- 指名的東西在場（樹、灌叢，或根本不是長著的東西）：照實講它在哪、現在怎樣，不說成附近沒有
		st.wake = target ~= "" and island_actors.report(st, "gather", target, "這附近沒有採得到的" .. target)
			or "這附近沒有採得到的東西"
		st.act = { kind = "idle" }
		return
	end
	go_and(st, pos, pick.at, function(st2)
		pick.run(st2)
		-- 拿不動的那些 add_to_held 已經放在腳邊並回報了
	end)
end
