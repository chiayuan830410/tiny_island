-- 採集（SPEC §4.3 採集）：從還長著的東西上拿——摘果、撕纖維、割茅草、撿石塊。
-- 樹不必砍倒；採過的要過一陣子才再有（記在存檔裡）。

local storage = core.get_mod_storage()
local GATHER_S = 1800       -- 採一次花多久（模擬秒；半小時，SPEC §4.3）【假設】
local GRASS = { ["island_nodes:grass"] = true, ["island_nodes:grass_dark"] = true } -- 割得到茅草的地面
local THATCH_KG = 3         -- 一捆茅草幾公斤（從那一格草地的草量扣）
local THATCH_MAX = 4        -- 一次最多割幾捆
local STONE_N = 2           -- 一次撿幾塊石頭
local LOOK_EVERY_S, LOOK_CHANCE = 20, 6 -- 樹上、叢上有沒有果的樣子多久對一次（真實秒；每次輪到幾分之一）

-- 海邊撿得到的（沙灘上浪打得到的地方）：一次撿幾個。跟石塊一樣撿不完【假設：浪每天打上新的；實際上一片沙灘的殼有限】
local BEACH = {
	shell = { item = "island_items:shell", n = 6, measure = " 斤" },        -- 半小時約 3.6 公斤【假設】
	coral_stone = { item = "island_items:coral_stone", n = 2, measure = " 塊" }, -- 一塊 2 公斤，同石塊
}
local BEACH_SEA_M = 2 -- 沙離海水這麼近（公尺）才算浪打得到的沙灘

-- 那一格是不是浪打得到的沙灘：沙地（方塊資料的 _terrain，走路速度用的同一欄，不比名字）、上面露天、旁邊就是海水
local function is_beach(p)
	local def = core.registered_nodes[core.get_node(p).name]
	return def ~= nil and def._terrain == "sand" and core.get_node(vector.offset(p, 0, 1, 0)).name == "air"
		and core.find_node_near(p, BEACH_SEA_M, { "group:sea" }) ~= nil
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
	if months[1] <= months[2] then
		return m >= months[1] and m <= months[2]
	end
	return m >= months[1] or m <= months[2] -- 跨年（十月到隔年二月）
end

-- 這棵樹現在摘得到什麼果（沒有就 nil）：每種樹結自己的果，照季節、照上次摘過多久
local function fruit_of(base)
	local sp = island_items.tree_species(base)
	local f = sp and sp.fruit
	return f and in_season(f.months) and regrown("fruit", base, f.regrow_days) and f or nil
end
island_actors.fruit_of = fruit_of

-- 這一叢現在採得到東西嗎（季節對、上次採過夠久）
local function bush_ready(p, sp)
	return (not sp.months or in_season(sp.months)) and regrown("bush", p, sp.regrow_days)
end

-- 看得到的樣子跟著規則走（SPEC §3.5.3）：樹上現在摘得到果，樹葉就是「有果」的樣子；摘掉了、過季了就換回來。
-- 只換這棵樹自己樹形上、自己這一種的葉（鄰樹伸過來的不碰）。
local function refresh_tree(base)
	local _, id = island_items.tree_species(base)
	if not id then
		return
	end
	local tree = island_items.collect_tree(base)
	local want = fruit_of(base) and "fruit" or "bare"
	local ground = vector.offset(tree.base, 0, -1, 0)
	-- 島上的樹照方向轉過（四向對稱），這裡不知道這一棵轉了幾個 90°：四種轉法的格子都看
	for turn = 0, 3 do
		for _, c in ipairs(island_nodes.tree_cells(id, #tree.trunk, turn)) do
			if c[5] then
				local p = vector.offset(ground, c[1], c[2], c[3])
				local def = core.registered_nodes[core.get_node(p).name]
				if def and def._species == id and def._look and def._look[want] ~= core.get_node(p).name then
					core.swap_node(p, { name = def._look[want] })
				end
			end
		end
	end
end
local function refresh_bush(p)
	local name = core.get_node(p).name
	local def = core.registered_nodes[name]
	local sp = island_items.bush_species(p)
	if sp and def._look then
		local want = def._look[bush_ready(p, sp) and "fruit" or "bare"]
		if want ~= name then
			core.swap_node(p, { name = want })
		end
	end
end
island_actors.refresh_tree, island_actors.refresh_bush = refresh_tree, refresh_bush
core.register_abm({
	label = "樹上、叢上有沒有果的樣子",
	nodenames = { "group:tree", "group:bush" },
	interval = LOOK_EVERY_S,
	chance = LOOK_CHANCE,
	action = function(pos, node)
		if core.get_item_group(node.name, "bush") > 0 then
			refresh_bush(pos)
		elseif not island_items.is_trunk(core.get_node(vector.offset(pos, 0, -1, 0)).name) then
			refresh_tree(pos) -- 只從樹基那一格對一次
		end
	end,
})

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
		{ "group:bush" })) do
		local sp = island_items.bush_species(p)
		if sp then
			out[#out + 1] = { pos = p, zh = sp.zh, sp = sp, fruiting = sp.fruiting and bush_ready(p, sp) }
		end
	end
	table.sort(out, function(a, b) return vector.distance(pos, a.pos) < vector.distance(pos, b.pos) end)
	return out
end

local function zh(item)
	return (island_actors.item_zh(item):gsub("（.*）", ""))
end

-- 東西入手（拿不動的部分 add_to_held 會落在腳邊，回報講落在哪一格、它的編號）
local function take(st, item, n, said)
	island_actors.add_to_held(st, item, n)
	st.wake = said
end

-- ------------------------------------------------------------------
-- 採集 gather（SPEC §4.3 採集，D70）：target＝那棵樹、那叢竹、那叢灌叢、那頭母畜，或「地勢」欄那一塊地的編號；
-- with＝採哪一種的做法編號（擠奶再加裝奶的空竹筒那一行）。要伸手搆得到；世界不挑、不走過去。
-- 每一種做法一筆（資料）：on＝作用在哪一類東西（island_refs.KIND）、what＝採的是什麼（回報「上現在沒有採得到的…」）、
--   ready(thing, st)＝那樣東西現在採得到嗎（採得到回傳做完時要用的資料）、run(st, thing, got, v)＝做完那一刻
-- ------------------------------------------------------------------
local function is_tree(p)
	return core.get_item_group(core.get_node(p).name, "tree") > 0
end
local function node_is(p, set)
	return set[core.get_node(p).name] == true
end
local GRAVEL = { ["island_nodes:gravel"] = true }
local MILK_MIN_L = 0.05 -- 乳房裡不到這麼多就當作擠不出來（公升）
local MILK_LEAVE_M = 4  -- 擠到一半牲口離開這麼遠＝走開了（公尺；牲口站著也會挪步，比伸手搆得到寬一點）

local WAYS = {
	fruit = { on = "tree", what = "果子",
		ready = function(t) return is_tree(t.pos) and fruit_of(t.pos) or nil end,
		run = function(st, t, f)
			storage:set_string(key("fruit", t.pos), tostring(island_clock.day()))
			refresh_tree(t.pos)
			take(st, f.item, f.n, "摘了" .. zh(f.item) .. " " .. f.n .. " 個")
		end },
	fiber = { on = "tree", what = "纖維",
		ready = function(t)
			local sp = is_tree(t.pos) and island_items.tree_species(t.pos)
			return sp and sp.fiber and regrown("fiber", t.pos, sp.fiber.regrow_days) and sp or nil
		end,
		run = function(st, t, sp)
			storage:set_string(key("fiber", t.pos), tostring(island_clock.day()))
			take(st, "island_items:fiber", sp.fiber.n, "撕了" .. sp.zh .. "的葉子，得到纖維 " .. sp.fiber.n .. " 束")
		end },
	-- 樹下的枯枝（SPEC §3.5.3）：一棵樹各記各的，撿過要過一陣子才再有；竹子底下沒有
	deadwood = { on = "tree", what = "枯枝",
		ready = function(t)
			local dw = island_items.DEADWOOD
			return is_tree(t.pos) and regrown("deadwood", t.pos, dw.regrow_days) and dw or nil
		end,
		run = function(st, t, dw)
			storage:set_string(key("deadwood", t.pos), tostring(island_clock.day()))
			take(st, dw.item, dw.n, "在樹下撿了" .. zh(dw.item) .. " " .. dw.n .. " 把")
		end },
	bush = { on = "bush", what = "東西",
		ready = function(t)
			local sp = island_items.bush_species(t.pos)
			return sp and bush_ready(t.pos, sp) and sp or nil
		end,
		run = function(st, t, sp)
			storage:set_string(key("bush", t.pos), tostring(island_clock.day()))
			refresh_bush(t.pos)
			take(st, sp.gives, sp.n, "採了" .. sp.zh .. "，得到" .. zh(sp.gives) .. " " .. sp.n)
		end },
	-- 茅草：那一格草地，割多少從那一格的草量扣（鹿吃的是同一份草）
	thatch = { on = "ground", what = "茅草",
		ready = function(t)
			if not island_grass or not node_is(t.pos, GRASS) then
				return nil
			end
			local n = math.min(THATCH_MAX, math.floor(island_grass.kg(t.pos.x, t.pos.z, t.pos.y + 1) / THATCH_KG))
			return n >= 1 and n or nil
		end,
		run = function(st, t, n)
			island_grass.eat(t.pos.x, t.pos.z, t.pos.y + 1, n * THATCH_KG)
			take(st, "island_items:thatch", n, "割了茅草 " .. n .. " 捆")
		end },
	-- 海邊：浪打得到的沙灘上撿貝殼、珊瑚石（SPEC §3.5.3）
	shell = { on = "ground", what = "貝殼",
		ready = function(t) return is_beach(t.pos) and BEACH.shell or nil end,
		run = function(st, t, b) take(st, b.item, b.n, "在沙灘上撿了" .. zh(b.item) .. " " .. b.n .. b.measure) end },
	coral_stone = { on = "ground", what = "珊瑚石",
		ready = function(t) return is_beach(t.pos) and BEACH.coral_stone or nil end,
		run = function(st, t, b) take(st, b.item, b.n, "在沙灘上撿了" .. zh(b.item) .. " " .. b.n .. b.measure) end },
	stone = { on = "ground", what = "石塊",
		ready = function(t) return node_is(t.pos, GRAVEL) or nil end,
		run = function(st) take(st, "island_items:stone", STONE_N, "撿了石塊 " .. STONE_N .. " 塊") end },
	-- 擠奶（SPEC §3.6）：奶裝在 with 寫的那一行空竹筒裡；一次擠不滿一筒的零頭記在人身上，下次接著算
	milk = { on = "animal", what = "奶", vessel = true,
		ready = function(t)
			local le = island_refs.animal(t)
			local m = le and island_items.MILK[le._sp]
			return m and island_animals.milk_ready(le) >= MILK_MIN_L and { le = le, m = m } or nil
		end,
		run = function(st, t, v, got)
			local le, m = v.le, v.m
			local sp_zh = island_animals.SPECIES[le._sp].zh
			local ap, p2 = le.object:get_pos(), st.obj:get_pos()
			if not ap or vector.distance(ap, p2) > MILK_LEAVE_M then
				st.wake = island_refs.name(t) .. "走開了，沒擠到奶"
				return
			end
			local tube = got.vessel and island_refs.entry(st, got.vessel)
			if not tube then
				st.wake = island_refs.name(got.vessel) .. "不在身上了，沒有擠"
				return
			end
			st.milk_frac = st.milk_frac or {}
			local l = (st.milk_frac[m.item] or 0) + island_animals.take_milk(le)
			local n = math.min(tube.count or 1, math.floor(l / m.vessel_l + 1e-9))
			st.milk_frac[m.item] = l - n * m.vessel_l
			if n > 0 then
				island_actors.take_from_held(st, m.vessel, n)
				island_actors.add_to_held(st, m.item, n)
				st.wake = ("擠了%s的奶，裝滿了 %d 個%s"):format(sp_zh, n, island_actors.short_zh(m.vessel))
			else
				st.wake = "擠了" .. sp_zh .. "的奶，還裝不滿一個" .. island_actors.short_zh(m.vessel)
			end
			island_actors.log_event(st, "擠" .. sp_zh .. "奶")
		end },
}
-- 採得到東西的那幾類（其餘＝R6「它不是長著的草木、碎石地、沙灘或擠得出奶的母畜」）
local GATHER_ON = { tree = true, bush = true, ground = true, animal = true }

island_actors.ACT.gather = function(st, intent)
	local q = island_refs.query(st, intent, "gather")
	local t = q:target()
	if not t then
		return q:fail()
	end
	local m = q:method()
	if not m then
		return q:fail()
	end
	local way = m.kind == "gather" and WAYS[m.what]
	if not way then
		q.err = island_refs.say.wrong_method(m, "採集", island_refs.ACTIONS.gather.undone)
		return q:fail()
	end
	if not GATHER_ON[t.kind] then
		return q:wrong(t)
	end
	-- with 欄：擠奶要裝奶的竹筒（Q3：只有一樣也要寫）；別的做法 with 裡只有做法編號。
	-- 做法編號已經讀過了：從 with 裡拿掉再解剩下的編號（不然「做#224」會被當成寫了字沒有編號）
	local rest = table.copy(intent)
	rest.with = tostring(intent.with or ""):gsub("做%s*#%s*%d+", ""):gsub("做%s*＃%s*%d+", "")
	q.intent = rest
	local roles = {}
	if way.vessel then
		local le = island_refs.animal(t)
		local vessel = le and island_items.MILK[le._sp] and island_items.MILK[le._sp].vessel
			or (select(2, next(island_items.MILK)) or {}).vessel
		roles[1] = { id = "vessel", zh = island_actors.short_zh(vessel),
			is = function(w) return w.kind == "held" and w.name == vessel end }
	end
	local got = q:with(roles)
	if not got then
		return q:fail()
	end
	if got.vessel and not q:on_me(got.vessel) then
		return q:fail()
	end
	if not q:reach(t) then
		return q:fail()
	end
	local none = island_refs.name(t) .. (t.kind == "animal" and "身上" or "上") .. "現在沒有採得到的" .. way.what
		.. "，" .. island_refs.ACTIONS.gather.undone
	if t.kind ~= way.on or not way.ready(t, st) then
		st.wake, st.act = none, { kind = "idle" }
		return
	end
	st.act = { kind = "busy", effort = island_actors.EFFORT.gather, left = GATHER_S, done = function(st2)
		-- 採的這半小時裡別人先採走了、過季了：照當下的算
		local v = way.ready(t, st2)
		if not v then
			st2.wake = none
			return
		end
		way.run(st2, t, v, got)
	end }
end
