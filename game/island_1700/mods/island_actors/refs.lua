-- 編號（SPEC §4.2「編號與座標」、§4.3「對象怎麼寫」，D70）：唯一一份。
-- 世界裡每一樣東西一個號：全世界共用、同一樣東西固定不變、永不重用；跟著世界存檔。
-- 角色的動作只寫編號；「這個號是什麼、搆不搆得到、寫得不對怎麼回報」全部在這裡，別的檔不自己拼句子。
--
-- ======================================================================
-- API 一覽（R＝island_refs）
-- ======================================================================
-- 【發號】（快照用；動作檔通常用不到）
--   R.no(key)                → 整數。key（字串）第一次出現就發新號並存檔；之後永遠回同一個號。
--   R.peek(key)              → 整數或 nil。只查不發。
--   R.fresh()                → 整數。發一個不綁 key 的新號（暫時號、工具的號）。
--   R.retire(key)            → 這個 key 的號作廢（東西沒了）；同一個 key 下次是新號。
--   R.cell_no(pos)           → 整數。那一格的號：格子裡的東西換了一類（樹→牆）就是新號。
--   R.cell_known(pos, guess) → 整數。記得的、遠遠看到的那一格：已經有號就用，不因為讀不到那一格而換號。
--   R.retire_cell(pos)       → 那一格的號作廢。平常不用自己叫：方塊被拿掉（set_node／remove_node）時自動作廢。
--   R.zone_no(kind, pos)     → 整數。「一帶」的號（流水、田、延燒的火…；ZONE_M 見下）。
--   R.tool_no(entry)         → 整數。用過的工具那一件的號：寫在 entry.no 上，跟著那一件走。
--   R.heap_no(le, key, taken)→ 整數。地上那一堆（物品實體）的號；那一堆沒了自動作廢。
--   R.key.person(id)／remains(id)／animal(id)／carcass(id)／drop(pos, name)／held(owner_no, name, worn)／
--     stored(store_no, name)／landmark(id, pos)／ground(zh, pos)／place(pos)   → key 字串
--   R.xyz(pos)               → "(x, y, z)"（整數；第三個數越大越南）
--   R.tag(no)                → "[n]"
--
-- 【這一份快照有哪些號】
--   R.begin()                → reg（空的登記表）
--   R.add(reg, thing)        → thing（登記進 reg；thing.no 要先有）
--   R.adopt(st)              → 新的決定落地時叫：st.refs＝他這一次輸入的登記表（st.refs_seen）
--   thing＝{ no=, kind=（R.KIND 的鍵）, zh=（回報裡叫它什麼）, pos=（登記時的位置，整數）, col=（快照哪一欄）,
--            line=（那一行的字）, 其餘照 kind：id／name／count／owner／store／cls／recalled／label／legacy }
--
-- 【把動作欄位解成東西】一個動作的標準寫法（照抄）：
--   local q = island_refs.query(st, intent, "drink")
--   local src = q:target()                 -- target 欄那一樣；沒寫、寫名字、號不在這次輸入、東西不在了＝nil
--   if not src then return q:fail() end    -- q:fail() 把回報寫進 st.wake、把人放回 idle
--   if not q:reach(src) then return q:fail() end     -- 伸手搆不到（R5／R5'）
--   if not 是水(src) then return q:wrong(src) end    -- 不是這個動作作用的東西（R6）
--   ……照做……
--   q:target(opt)／q:to(opt)               → thing 或 nil。opt.optional＝true：沒寫不算錯（回 nil、q.err 也是 nil）
--   q:with(roles)                          → { 角色id = thing } 或 nil。roles＝{ { id="fuel", zh="柴", is=function(thing) … end,
--                                             optional=true（可省） }, … }；with 欄每個編號照 is 分到角色
--   q:with_all()                           → with 欄的每一樣（清單，可能是空的）或 nil（有一個解不出來）
--   q:count(thing, have)                   → 整數或 nil。count 欄：數字、「全部」＝have；沒寫＝R10
--   q:at()                                 → { x=, y=, z= } 或 nil。at 欄的座標（三個整數）
--   q:method()                             → 做法 或 nil。target（或 with）欄的「做#n」
--   q:reach(thing, reach_m)                → true／false。reach_m 不給＝這個動作在 R.ACTIONS 的 reach_m
--   q:reach_at(pos, reach_m)               → true／false。落點（at）搆不搆得到（R12）
--   q:on_me(thing)                         → true／false。要在自己身上的（R7）
--   q:wrong(thing)／q:blocked(pos, 什麼)    → 寫好回報並 fail（R6／R12「那一格有…」）
--   q:undone(text)                         → 換掉這一次回報句尾的「沒做成」（「[240] 枝柴沒添進去」）
--   q:fail()                               → st.wake＝回報句、st.act＝idle；回傳 nil
--   q.err                                  → 最近一次失敗的回報句（不想 fail 的呼叫端自己拿）
--   失敗時一律回 nil／false，回報句在 q.err；q:fail() 之前世界什麼都不該做。
--
-- 【東西現在在哪、還在不在】
--   R.where(thing, st)       → 現在的位置（會動的東西重新查）；不在了＝nil。st（可省）＝問的人
--   R.entry(st, thing)       → 身上那一筆（st.held 裡的 table）或 nil；R.have(st, thing)＝那一行共幾個
--   R.person(thing)          → 那個角色（st）或 nil
--   R.animal(thing)          → 那一隻（luaentity）或 nil
--
-- 【回報句】R.say.*（純字串函式；q 的方法會自己叫，別的檔不要自己拼）——清單見 R.say 的註解
-- 【做法編號】R.method_no(id)／R.method_tag(id)／R.method_of(n)／R.recipe_tag(recipe)
-- 【給人看】R.describe(st, text)：把「[214]」翻成「[214] 貨箱」（觀察者面板、儀表板、紀錄用）
-- 【舊路徑】R.LEGACY_NAMES、R.legacy(st, intent)：見檔尾。改好的動作登記在 island_actors.ACT（init.lua），就不再經過舊路徑

island_refs = {}
local R = island_refs
local storage = core.get_mod_storage()

-- ------------------------------------------------------------------
-- 可調的數字（集中在這裡）
-- ------------------------------------------------------------------
R.ZONE_M = 16                       -- 「一帶」多大（公尺）：流水、田、延燒的火、遠處的地形照這個方格切
R.NEAR_M = island_actors.NEAR_M     -- 伸手搆得到（公尺；SPEC §4.2「就在旁邊」，D62）
local FISH_REACH_M = 10             -- 漁網撒得到魚群（公尺；SPEC §4.2「不同的數」）
local HEAR_M = 15                   -- 說話聽得到（公尺；跟 island_actors.HEAR_M 同一個數，那個檔比這裡晚載入）
local DROP_FIND_M = 0.9             -- 地上那一堆還在不在：登記的位置這麼近以內有同一種東西就算（公尺）
local ABOVE_M = 1.5                 -- 水平這麼近、卻搆不到＝高低差的問題（公尺；回報講「在上面／在下面」）

-- 走到那樣東西旁邊時停在離它多遠（公尺；走路 walk 用）。比 NEAR_M 近，走到了一定搆得到
local STANDOFF = { default = 1.2, water = 1.3, fire = 1.3, crate = 1.4, person = 1.4 }

-- 東西的種類（資料；不比名字）。
--   moves＝位置要重新查；standoff＝走到旁邊停多遠；on＝「在…」怎麼講（R7）
R.KIND = {
	self = { moves = true },
	person = { moves = true, standoff = STANDOFF.person },
	far = {},                                   -- 遠處只看得出類別的（暫時號）
	remains = {},
	animal = { moves = true },
	carcass = {},
	tree = {}, bush = {}, ore = {}, field = {},
	part = {},                                  -- 搭起來的構件（含門、木牌、床、灶、窯、爐、箱籃架櫃）
	crate = { standoff = STANDOFF.crate },      -- 開局的貨箱
	cart = { standoff = STANDOFF.crate, moves = true },
	site = {},                                  -- 晾著的坯、柴堆、灰堆
	drop = {},                                  -- 地上的一堆東西
	held = { on = "身上" },                     -- 某個人身上的一行
	stored = { on = "裡" },                     -- 貨箱裡、容器裡、車上、窯裡的一行
	water = { standoff = STANDOFF.water },      -- 流水、大海
	well = { standoff = STANDOFF.water }, pit = {},
	fire = { standoff = STANDOFF.fire },        -- 一堆火、延燒的一片火、遠處的火光與煙
	landmark = {}, ground = {}, place = {},     -- 遠處的山海樹林、地勢欄的地面與陡坡、記得的地點
}

-- 每個動作：欄位沒寫時怎麼問（R1／R8）、沒做成怎麼講、對象要多近（公尺；nil＝不看距離）
--   ask.target／to／with／at／text／method＝「沒寫〔…〕」的那幾個字
R.ACTIONS = {
	walk = { ask = { target = "要走去哪裡" }, undone = "沒有動" },
	speak = { ask = { to = "要對誰說" }, undone = "話沒說出口", reach_m = HEAR_M, kind_zh = "聽得到話的人" },
	chop_tree = { ask = { target = "要砍哪一棵" }, undone = "沒砍", reach_m = R.NEAR_M, kind_zh = "樹或竹子" },
	lie_with = { ask = { to = "要跟誰" }, undone = "沒有表示", reach_m = R.NEAR_M },
	pick_up = { ask = { target = "要拿哪一樣" }, undone = "沒拿", reach_m = R.NEAR_M, verb = "拿",
		kind_zh = "擺在地上、容器裡的東西或搭起來的構件" },
	put_down = { ask = { target = "要放下哪一樣", at = "沒燒過的坯要擺在哪一格晾" }, undone = "沒放下", reach_m = R.NEAR_M, verb = "放",
		kind_zh = "身上帶著的東西" },
	give = { ask = { target = "要給哪一樣", to = "要給誰" }, undone = "東西沒給出去", reach_m = R.NEAR_M, verb = "給",
		kind_zh = "身上帶著的東西" },
	eat = { ask = { target = "要吃哪一樣" }, undone = "沒吃", kind_zh = "能直接吃的東西" },
	drink = { ask = { target = "要喝哪一樣" }, undone = "沒喝", reach_m = R.NEAR_M, kind_zh = "水或裝著水的容器" },
	fill_waterskin = { ask = { target = "要裝哪一個容器", with = "水從哪裡來" }, undone = "沒裝", reach_m = R.NEAR_M,
		kind_zh = "裝水的容器" },
	start_fire = { ask = { target = "火生在哪裡", at = "火生在哪裡", with = "用什麼生火" }, undone = "沒生火",
		reach_m = R.NEAR_M, kind_zh = "灶、窯、爐、火把或油燈" },
	add_fuel = { ask = { target = "要添哪一堆火", with = "用哪一樣柴" }, undone = "沒添柴", reach_m = R.NEAR_M,
		kind_zh = "燒著的火" },
	cook_rice = { ask = { target = "要在哪一堆火上煮", with = "用哪一口鍋、哪一樣米" }, undone = "沒煮",
		reach_m = R.NEAR_M, kind_zh = "燒著的火" },
	put_out = { ask = { target = "要撲哪一堆火", with = "用什麼撲" }, undone = "沒撲", reach_m = R.NEAR_M,
		kind_zh = "燒著的火" },
	bellows = { ask = { target = "要鼓哪一座爐", with = "用哪一個風箱" }, undone = "沒鼓風", reach_m = R.NEAR_M,
		kind_zh = "燒著的煉爐" },
	craft = { ask = { method = "要做哪一條做法", target = "要做哪一條做法", with = "用哪些材料和工具", at = "做在哪一格" },
		undone = "什麼也沒做", reach_m = R.NEAR_M },
	place = { ask = { target = "要擺哪一個構件", at = "擺在哪一格" }, undone = "沒擺", reach_m = R.NEAR_M,
		kind_zh = "能搭起來的構件或土堆" },
	open = { ask = { target = "要開哪一扇門" }, undone = "沒開", reach_m = R.NEAR_M, kind_zh = "門" },
	close = { ask = { target = "要關哪一扇門" }, undone = "沒關", reach_m = R.NEAR_M, kind_zh = "門" },
	write = { ask = { target = "要刻哪一塊木牌", text = "要刻什麼字", with = "用什麼刻" }, undone = "沒刻",
		reach_m = R.NEAR_M, kind_zh = "木牌" },
	dig = { ask = { at = "要挖哪一格", target = "要挖哪一格", with = "用什麼挖" }, undone = "沒挖", reach_m = R.NEAR_M },
	till = { ask = { at = "要整哪一格", with = "用什麼整地" }, undone = "沒整地", reach_m = R.NEAR_M },
	sow = { ask = { target = "要種哪一樣" }, undone = "沒種", kind_zh = "能種進田裡的種子" },
	harvest = { ask = { target = "要收哪一塊田" }, undone = "沒收", reach_m = R.NEAR_M, kind_zh = "田裡種的作物" },
	fish = { ask = { target = "要捕哪一群魚", with = "用什麼捕" }, undone = "沒捕", reach_m = FISH_REACH_M,
		kind_zh = "魚群" },
	gather = { ask = { target = "要採哪一樣", method = "要採哪一種" }, undone = "沒採", reach_m = R.NEAR_M,
		kind_zh = "長著的草木、碎石地、沙灘或擠得出奶的母畜" },
	butcher = { ask = { target = "要解體哪一具", with = "用什麼解體" }, undone = "沒動手", reach_m = R.NEAR_M,
		kind_zh = "動物的屍體" },
	lead = { ask = { target = "要牽哪一隻", with = "用哪一條繩子" }, undone = "沒牽", reach_m = R.NEAR_M,
		kind_zh = "養著的牲口" },
	tether = { ask = { target = "要拴哪一隻", to = "要拴在哪裡" }, undone = "沒拴", reach_m = R.NEAR_M,
		kind_zh = "手上牽著的牲口" },
	release = { ask = { target = "要放開哪一隻" }, undone = "沒放開", reach_m = R.NEAR_M, kind_zh = "繫著繩子的牲口" },
	yoke = { ask = { target = "要套哪一頭牛", to = "要套哪一輛車" }, undone = "沒套車", reach_m = R.NEAR_M,
		kind_zh = "手上牽著的役牛" },
	unyoke = { ask = { target = "要卸哪一輛車" }, undone = "沒卸車", reach_m = R.NEAR_M, kind_zh = "套著牛的牛車" },
	attack = { ask = { target = "要打誰、打什麼" }, undone = "沒動手", kind_zh = "打得到的人或動物" },
	stop_bleeding = { ask = { target = "要替誰止血" }, undone = "沒做什麼", reach_m = R.NEAR_M, kind_zh = "人" },
	put_on = { ask = { target = "要穿戴哪一件" }, undone = "沒穿上", kind_zh = "穿戴在身上的東西" },
	take_off = { ask = { target = "要脫下哪一件" }, undone = "沒脫下", kind_zh = "穿戴在身上的東西" },
	sleep = { ask = { target = "要睡哪一張" }, undone = "沒躺下", reach_m = R.NEAR_M, kind_zh = "草蓆或床" },
}
local NO_ACTION = { ask = {}, undone = "什麼也沒做" }

-- 欄位在回報裡怎麼叫（R2、R11；跟提示詞講的欄位名同一套）
R.FIELD_ZH = { target = "對象", to = "to", with = "with", at = "at", count = "count", text = "text" }

-- ------------------------------------------------------------------
-- 發號與存檔
-- ------------------------------------------------------------------
-- 存在 island_actors 的 mod storage（跟世界一起存）：
--   refs_next＝下一個號；"ref:"..key＝「號」或「號|類」（格子要記當時是哪一類）
local cache = {}      -- key → { no=, cls= }
local next_no = tonumber(storage:get_string("refs_next")) or 0

local function load(key)
	local c = cache[key]
	if c == nil then
		local s = storage:get_string("ref:" .. key)
		local no, cls = (s or ""):match("^(%d+)|?(.*)$")
		c = no and { no = tonumber(no), cls = cls ~= "" and cls or nil } or false
		cache[key] = c
	end
	return c or nil
end

function R.fresh()
	next_no = next_no + 1
	storage:set_string("refs_next", tostring(next_no))
	return next_no
end

local function issue(key, cls)
	local c = { no = R.fresh(), cls = cls }
	cache[key] = c
	storage:set_string("ref:" .. key, c.no .. (cls and ("|" .. cls) or ""))
	return c
end

function R.no(key)
	return (load(key) or issue(key)).no
end

function R.peek(key)
	local c = load(key)
	return c and c.no
end

function R.retire(key)
	cache[key] = false
	storage:set_string("ref:" .. key, "")
end

-- 測試用：把記憶體裡的對照丟掉，下一次從存檔讀（等於重開機）
function R.reload()
	cache = {}
	next_no = tonumber(storage:get_string("refs_next")) or next_no
end

function R.tag(no)
	return "[" .. no .. "]"
end

local function cell(p)
	return math.floor(p.x + 0.5), math.floor(p.y + 0.5), math.floor(p.z + 0.5)
end

function R.xyz(p)
	return ("(%d, %d, %d)"):format(cell(p))
end

-- 那一格現在是哪一類東西（資料：方塊的群組；從上往下第一個對上的）。
-- 同一類之間換樣子（門開了、灶生了火、樹結了果）還是同一樣東西；換了一類就是另一樣
local CELL_CLASS = {
	{ group = "cart", cls = "cart" },
	{ group = "buildpart", cls = "part" },
	{ group = "crate", cls = "crate" },
	{ group = "tree", cls = "tree" }, { group = "bamboo", cls = "tree" },
	{ group = "bush", cls = "bush" },
	{ group = "well_water", cls = "well" }, { group = "well_pit", cls = "well" },
	{ group = "charcoal_pit", cls = "pit" },
	{ group = "crop", cls = "field" }, { group = "field", cls = "field" },
}
local class_of
function R.class_at(pos)
	return class_of(core.get_node(pos).name)
end

local function cell_key(pos)
	return ("n:%d,%d,%d"):format(cell(pos))
end

function class_of(name)
	local def = core.registered_nodes[name]
	if not def or name == "air" or name == "ignore" then
		return nil
	end
	for _, c in ipairs(CELL_CLASS) do
		if (def.groups and def.groups[c.group] or 0) > 0 then
			return c.cls
		end
	end
	if island_core.fires.is_fire(name) then
		return "fire"
	end
	if def.liquidtype and def.liquidtype ~= "none" then
		return nil -- 水不是「一格一樣東西」（流水照一帶）
	end
	return "node"
end

-- cls 不給＝照那一格現在的方塊判；給了＝呼叫的人已經知道是哪一類（省一次讀方塊）
function R.cell_no(pos, cls)
	local key = cell_key(pos)
	cls = cls or R.class_at(pos) or "node"
	local c = load(key)
	if not c or c.cls ~= cls then
		c = issue(key, cls) -- 這一格原本的東西已經不是同一類：舊號作廢（不重用），發新號
	end
	return c.no
end

-- 記得的、遠遠看到的那一格（不一定讀得到那裡現在是什麼）：已經有號就是那個號；沒有才發（guess＝他以為那裡是什麼）
function R.cell_known(pos, guess)
	local key = cell_key(pos)
	return (load(key) or issue(key, R.class_at(pos) or guess)).no
end

function R.retire_cell(pos)
	R.retire(cell_key(pos))
end

-- 一格的東西沒了（拆掉、砍倒、燒光、挖掉）：那一格的號作廢——之後同一格再搭、再長、再生一堆火，是新的號。
-- 掛在每一種方塊的 after_destruct 上（set_node／remove_node 都會叫；swap_node 不叫——門開關、灶生火是同一樣東西）。
-- 換成同一類的另一個樣子（火變大、作物長大）不算沒了。沒發過號的格子只查一次存檔，不寫
core.register_on_mods_loaded(function()
	for name, def in pairs(core.registered_nodes) do
		if name:find(":", 1, true) then
			local before = def.after_destruct
			core.override_item(name, { after_destruct = function(pos, oldnode)
				if before then
					before(pos, oldnode)
				end
				local key = cell_key(pos)
				local c = cache[key]
				if c == nil and storage:get_string("ref:" .. key) == "" then
					return
				end
				if class_of(core.get_node(pos).name) ~= class_of(oldnode.name) then
					R.retire(key)
				end
			end })
		end
	end
end)

-- 會搬動的一格東西（牛車）：號記在方塊的 meta 上，搬的時候 meta 跟著走（island_items/cart.lua）
function R.meta_no(pos)
	local meta = core.get_meta(pos)
	local no = meta:get_int("ref_no")
	if no == 0 then
		no = R.fresh()
		meta:set_int("ref_no", no)
	end
	return no
end

local function zone_key(kind, pos)
	return ("z:%s:%d,%d"):format(kind, math.floor(pos.x / R.ZONE_M), math.floor(pos.z / R.ZONE_M))
end
function R.zone_no(kind, pos)
	return R.no(zone_key(kind, pos))
end

R.key = {
	person = function(id) return "p:" .. id end,
	remains = function(id) return "r:" .. id end,
	animal = function(id) return "a:" .. id end,
	carcass = function(id) return "c:" .. id end,
	-- 地上的一堆＝這一格＋這種東西（撿起來放到別處是新的號）
	drop = function(pos, name) return ("d:%d,%d,%d:%s"):format(math.floor(pos.x + 0.5), math.floor(pos.y + 0.5),
		math.floor(pos.z + 0.5), name) end,
	-- 身上的一行＝這個人＋這種東西（穿著的與沒穿的分兩行）
	held = function(owner_no, name, worn) return ("h:%d:%s%s"):format(owner_no, name, worn and ":worn" or "") end,
	-- 容器裡的一行＝這個容器＋這種東西
	stored = function(store_no, name) return ("s:%d:%s"):format(store_no, name) end,
	landmark = function(id, pos) return pos and zone_key("lm:" .. id, pos) or ("lm:" .. id) end,
	ground = function(zh, pos) return zone_key("g:" .. zh, pos) end,
	place = function(pos) return ("pl:%d,%d"):format(math.floor(pos.x + 0.5), math.floor(pos.z + 0.5)) end,
}

-- 地上的一堆（沒用過的東西；用過的工具照下面一件一號）：號記在那一堆的實體上（le._ref_no），
-- 存檔裡照「那一格＋那一種」記（實體收起來再放出來、重開機，照位置認回同一個號）。
-- 引擎會把 1 m 內同一種的兩堆併成一堆、挪到其中一堆的位置（builtin item_entity 的 try_merge_with）：
-- 留下來的那一堆號不變（存檔的位置跟著改），被併掉的那一堆號作廢（見檔尾 on_deactivate）。
-- taken＝這一份快照裡已經給出去的號（同一格同一種有兩堆疊不起來時，第二堆用 key~2）
function R.heap_no(le, key, taken)
	if le._ref_no and le._ref_key ~= key then
		-- 這一堆被挪到別格了：舊位置的紀錄拿掉，新位置記它的號
		if R.peek(le._ref_key) == le._ref_no then
			R.retire(le._ref_key)
		end
		le._ref_key = nil
	end
	if not le._ref_key then
		local k, i = key, 1
		if le._ref_no then
			-- 新位置上原本那一堆（被它併掉的）已經作廢；還有別堆佔著就往下找空位
			while R.peek(k) and R.peek(k) ~= le._ref_no do
				i = i + 1
				k = key .. "~" .. i
			end
			cache[k] = { no = le._ref_no }
			storage:set_string("ref:" .. k, tostring(le._ref_no))
		else
			while taken[R.no(k)] do
				i = i + 1
				k = key .. "~" .. i
			end
			le._ref_no = R.no(k)
		end
		le._ref_key = k
	end
	taken[le._ref_no] = true
	return le._ref_no
end

-- 用過的工具：一件一個號，寫在那一筆上（entry.no），放地上、進貨箱、給人都帶著（island_items 的 make_stack／parse_stack）
function R.tool_no(entry)
	if not entry.no then
		entry.no = R.fresh()
	end
	return entry.no
end

-- 地上那一堆沒了（撿光、被併掉、燒掉、放太久消失）：它的號作廢。收起來（區塊卸載）不算沒了
core.register_on_mods_loaded(function()
	local item = core.registered_entities["__builtin:item"]
	if not item then
		return -- 不開遊戲的純計算測試（tools/puretest）沒有物品實體
	end
	local before = item.on_deactivate
	item.on_deactivate = function(self, removal)
		if removal and self._ref_key and R.peek(self._ref_key) == self._ref_no then
			R.retire(self._ref_key)
		end
		if before then
			before(self, removal)
		end
	end
end)

-- ------------------------------------------------------------------
-- 這一份快照有哪些號
-- ------------------------------------------------------------------
function R.begin()
	return {}
end

function R.add(reg, thing)
	if thing.pos then
		local x, y, z = cell(thing.pos)
		thing.pos = { x = x, y = y, z = z }
	end
	-- 同一個號在這一份快照裡出現不只一行（「看到」欄的貨箱和「方位」欄的「我們的貨箱」）：
	-- 後登記的那一筆算數，先前那幾行記在 thing.lines（{ {col=, line=}, … }；測試用名字查號時每一行都找得到）
	local old = reg[thing.no]
	thing.lines = old and old ~= thing and old.lines or thing.lines or {}
	if old and old ~= thing then
		thing.lines[#thing.lines + 1] = { col = old.col, line = old.line }
	end
	reg[thing.no] = thing
	return thing
end

-- 新的決定落地：他照的是哪一份輸入（大腦送出去的那一份；測試＝最近拍的那一份）
function R.adopt(st)
	st.refs = st.refs_seen or st.refs or {}
end

-- 快照的一行：「[214] 一個貨箱（北偏東，就在旁邊）(-3, 6, 443)」
function R.line(thing, text)
	local tail = thing.pos and R.xyz(thing.pos) or nil
	return R.tag(thing.no) .. " " .. text .. (tail and ((text:sub(-3) == "）" and "" or " ") .. tail) or "")
end

-- ------------------------------------------------------------------
-- 東西現在在哪、還在不在
-- ------------------------------------------------------------------
function R.person(thing)
	local other = (thing.kind == "person" or thing.kind == "self") and island_actors.get(thing.id)
	return other and not other.dead and other or nil
end

function R.animal(thing)
	if thing.kind ~= "animal" then
		return nil
	end
	if thing.id and island_animals and island_animals.tracked()[thing.id] then
		local le = island_animals.tracked()[thing.id]
		return le.object:get_pos() and le or nil
	end
	for _, le in pairs(core.luaentities) do
		if le._sp and (thing.id and le._id == thing.id or not thing.id and le._ref_no == thing.no) then
			return le.object:get_pos() and le or nil
		end
	end
end

-- 身上那一行現在的那一筆；用過的工具照號找，沒用過的照種類（與穿著沒有）找
function R.entry(st, thing)
	if thing.kind ~= "held" or thing.owner ~= st.id then
		return nil
	end
	for _, it in ipairs(st.held) do
		if thing.tool and it.no == thing.no then
			return it
		elseif not thing.tool and it.name == thing.name and not it.no
			and (it.worn and true or false) == (thing.worn and true or false)
			and island_items.fresh(it.used, it.hw) then
			return it
		end
	end
end

-- 那一行現在共幾個
function R.have(st, thing)
	if thing.kind == "held" then
		local it = R.entry(st, thing)
		return it and (it.count or 1) or 0
	elseif thing.kind == "stored" and thing.store then
		local n = 0
		for _, it in ipairs(thing.site and island_firing.contents(thing.store) or island_crate.contents(thing.store)) do
			if thing.tool and it.no == thing.no or not thing.tool and it.name == thing.name and not it.no then
				n = n + (it.count or 1)
			end
		end
		return n
	elseif thing.kind == "drop" then
		local n = 0
		for _, o in ipairs(core.get_objects_inside_radius(thing.pos, DROP_FIND_M)) do
			local le = o:get_luaentity()
			if le and le.name == "__builtin:item" and le.itemstring ~= "" then
				local name, cnt, _, _, no = island_items.parse_stack(le.itemstring)
				-- 就是那一堆（那一件）：旁邊另一堆同一種的不算
				if name == thing.name and (thing.tool and no == thing.no or not thing.tool and le._ref_no == thing.no) then
					n = n + cnt
				end
			end
		end
		return n
	end
	return thing.count or 1
end

-- 現在的位置；不在了＝nil。只看得出類別的遠處東西、記得的地方＝登記時的位置（他知道的就是那裡）
-- st（可省）＝問的人：他自己身上的東西直接查他（不必是登記在世界裡的角色）
function R.where(thing, st)
	local k = thing.kind
	if thing.recalled or k == "far" then
		return thing.pos
	end
	if (k == "person" or k == "self") and st and thing.id == st.id then
		return st.obj and st.obj:get_pos() or st.last_pos
	elseif k == "person" or k == "self" then
		local other = R.person(thing)
		return other and island_actors.pos_of(other) or nil
	elseif k == "animal" then
		local le = R.animal(thing)
		return le and le.object:get_pos() or nil
	elseif k == "held" then
		local mine = st and st.id == thing.owner
		local other = mine and st or island_actors.get(thing.owner)
		return other and R.entry(other, thing)
			and (mine and (st.obj and st.obj:get_pos() or st.last_pos) or island_actors.pos_of(other)) or nil
	elseif k == "stored" then
		return R.have(nil, thing) > 0 and thing.store or nil
	elseif k == "drop" then
		return R.have(nil, thing) > 0 and thing.pos or nil
	elseif thing.cls then
		-- 一格一樣的東西：那一格還是同一類才算還在
		return R.class_at(thing.pos) == thing.cls and thing.pos or nil
	end
	return thing.pos
end

-- ------------------------------------------------------------------
-- 回報句（R1–R13；SPEC §4.3「回報句型」）。只講他寫了什麼、缺什麼、那樣東西在哪。
-- 每一句最後都是「，〔沒做成〕」（undone）。全部是純字串函式。
-- ------------------------------------------------------------------
-- 方位詞（跟快照同一套：第三個數越大越南）
local function dir_word(dx, dz)
	return island_actors.dir_word(dx, dz)
end

local function name_of(thing)
	return R.tag(thing.no) .. " " .. (thing.zh or "")
end

-- 「北偏西 14 公尺外 (-12, 5, 433)」
local function far_zh(from, p)
	local d = vector.distance(from, p)
	return ("%s %d 公尺外 %s"):format(dir_word(p.x - from.x, p.z - from.z), math.floor(d + 0.5), R.xyz(p))
end

R.say = {}
local S = R.say
-- R1 對象欄空的：「沒寫要喝哪一樣，沒喝」。R8 缺第二個對象（to／with）同一句。
function S.empty(ask, undone)
	return "沒寫" .. ask .. "，" .. undone
end
-- R2 寫了字、沒有編號：「對象寫的是「溪水」，沒有編號，沒喝」
function S.no_ref(field, text, undone)
	return (R.FIELD_ZH[field] or field) .. "寫的是「" .. text .. "」，沒有編號，" .. undone
end
-- R3 編號不在這一次輸入裡：「這一次的輸入裡沒有 [88]，沒拿」
function S.absent(no, undone)
	return "這一次的輸入裡沒有 " .. R.tag(no) .. "，" .. undone
end
-- R4 落地時東西已經不在：「[531] 枝柴已經不在 (-1, 6, 440) 了，沒拿」
function S.gone(thing, undone)
	return name_of(thing) .. "已經不在" .. (thing.pos and (" " .. R.xyz(thing.pos) .. " ") or "那裡") .. "了，" .. undone
end
-- R5 不在手邊：「[301] 流水在北偏西 14 公尺外 (-12, 5, 433)，伸手搆不到，沒喝」
-- how＝搆不到怎麼講（說話＝「不在聽得到的地方」；預設「伸手搆不到」）
function S.far(thing, from, p, undone, how)
	return name_of(thing) .. "在" .. far_zh(from, p) .. "，" .. (how or "伸手搆不到") .. (undone and ("，" .. undone) or "")
end
-- R5' 高低差搆不到：「[410] 竹頂在上面，太高了，搆不到，沒拆」
function S.high(thing, up, undone)
	return name_of(thing) .. (up and "在上面，太高了" or "在下面，太低了") .. "，搆不到，" .. undone
end
-- R6 不是這個動作作用的東西：「[502] 月桃在西 12 公尺外 (…)，可是它不是水或裝著水的容器，沒喝」
-- where＝「在身上」「在貨箱裡」或 far_zh；it＝「它」「牠」「他」
function S.wrong(thing, where, kind_zh, undone, it)
	return name_of(thing) .. where .. "，可是" .. (it or "它") .. "不是" .. kind_zh .. "，" .. undone
end
-- R7 在場但位置不對：「[215] 米在貨箱裡，不在身上，東西沒給出去」
function S.not_on_me(thing, where, undone)
	return name_of(thing) .. where .. "，不在身上，" .. undone
end
-- R9 with 欄少了一種要用的東西：「with 沒寫箭；身上的箭有 [260] 竹箭、[261] 鐵鏃箭，沒動手」
-- have＝身上那一類的東西（thing 的清單，可以是空的）
function S.role_missing(role_zh, have, undone)
	local list = {}
	for i, t in ipairs(have or {}) do
		list[i] = name_of(t)
	end
	return "with 沒寫" .. role_zh .. (#list > 0 and ("；身上的" .. role_zh .. "有 " .. table.concat(list, "、")) or "")
		.. "，" .. undone
end
-- R10 數量：「[215] 米有 497 個，沒寫幾個，沒拿」
function S.no_count(thing, have, undone)
	return name_of(thing) .. "有 " .. have .. " 個，沒寫幾個，" .. undone
end
-- R10 數量寫的不是數字：「count 寫的是「很多」，不是數字，沒拿」
function S.bad_count(text, undone)
	return "count 寫的是「" .. text .. "」，不是數字，" .. undone
end
-- R10 寫的比有的多：「[215] 米只有 3 個，count 寫的是 5，沒拿」
function S.short(thing, have, want, undone)
	return name_of(thing) .. "只有 " .. have .. " 個，count 寫的是 " .. want .. "，" .. undone
end
-- R11 at 欄寫的不是座標：「at 寫的是「北邊」，不是位置，沒擺」
function S.bad_at(text, undone)
	return "at 寫的是「" .. text .. "」，不是位置，" .. undone
end
-- R12 落點不在手邊：「(-4, 6, 446) 離這裡 7 公尺，伸手搆不到，沒擺」
function S.at_far(p, from, undone)
	return R.xyz(p) .. " 離這裡 " .. math.floor(vector.distance(from, p) + 0.5) .. " 公尺，伸手搆不到，" .. undone
end
-- R12 落點不是空的：「(-4, 6, 446) 那一格有一叢月桃，沒生火」
function S.at_taken(p, what, undone)
	return R.xyz(p) .. " 那一格有" .. what .. "，" .. undone
end
-- R13 做法編號不存在：「通則裡沒有「做#999」這個做法，什麼也沒做」
function S.no_method(text, undone)
	return "通則裡沒有「" .. text .. "」這個做法，" .. undone
end
-- R2 的做法版：寫了字、沒有做法編號：「對象寫的是「繩子」，沒有做法編號，什麼也沒做」
function S.no_method_ref(field, text, undone)
	return (R.FIELD_ZH[field] or field) .. "寫的是「" .. text .. "」，沒有做法編號，" .. undone
end
-- 一個欄位只能有一樣、卻寫了好幾個：「對象寫了 2 個編號（[3]、[4]），沒寫清楚是哪一個，沒喝」
function S.many(field, nos, undone)
	local tags = {}
	for i, n in ipairs(nos) do
		tags[i] = R.tag(n)
	end
	return (R.FIELD_ZH[field] or field) .. "寫了 " .. #nos .. " 個編號（" .. table.concat(tags, "、") .. "），沒寫清楚是哪一個，"
		.. undone
end
-- with 欄寫了這個動作用不上的東西：「with 寫的 [502] 月桃不是這個動作用得上的東西，沒生火」
function S.role_unused(thing, undone)
	return "with 寫的 " .. name_of(thing) .. "不是這個動作用得上的東西，" .. undone
end

-- 東西「在哪」的講法（R6、R7）：身上／某個容器裡／幾公尺外
function R.where_zh(st, from, thing)
	if thing.kind == "held" then
		if thing.owner == st.id then
			return "在身上"
		end
		return "在別人身上"
	elseif thing.kind == "stored" then
		return "在" .. (thing.store_zh or "貨箱") .. (thing.on or "裡")
	end
	local p = R.where(thing) or thing.pos
	return p and ("在" .. far_zh(from, p)) or "不知道在哪裡"
end

-- ------------------------------------------------------------------
-- 把欄位的字解成編號、座標、數量、做法（純字串；不碰世界）
-- ------------------------------------------------------------------
-- 中文的字是好幾個 byte：Lua 的字元集（[^：（]、[「『]+）是一個 byte 一個 byte 比的，拿全形字放進字元集去切
-- 會把別的字切成半個（「田裡的稻」的叫法被切壞、刻字結尾的「一」少一個 byte）。切中文一律用下面兩個，照整個字比。
-- text 裡最先出現 marks 任何一個之前的那一段（一個都沒有＝整串）
function R.before(text, marks)
	local cut = #text + 1
	for _, m in ipairs(marks) do
		local at = text:find(m, 1, true)
		if at and at < cut then
			cut = at
		end
	end
	return text:sub(1, cut - 1)
end
-- 去掉 text 頭尾的空白和 marks 裡的那幾種字（引號）
function R.strip(text, marks)
	local changed = true
	while changed do
		changed = false
		local t = text:gsub("^%s+", ""):gsub("%s+$", "")
		for _, m in ipairs(marks) do
			if t:sub(1, #m) == m then
				t = t:sub(#m + 1)
			end
			if #t >= #m and t:sub(-#m) == m then
				t = t:sub(1, -#m - 1)
			end
		end
		changed = t ~= text
		text = t
	end
	return text
end

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- 欄位裡的編號（半形、全形方括號都認）→ 整數的清單、去掉編號之後剩下的字
function R.parse_nos(text)
	text = trim(text):gsub("［", "["):gsub("］", "]")
	local nos = {}
	local rest = text:gsub("%[%s*(%d+)%s*%]", function(n)
		nos[#nos + 1] = tonumber(n)
		return " "
	end)
	-- 全形標點是多位元組：放進字元集合會拆到別的字（「個」），所以一個一個換
	return nos, trim(rest:gsub("，", " "):gsub("、", " "):gsub("[,%s]+", " "))
end

-- 「(-4, 6, 446)」→ { x, y, z }；兩個數＝(東西, 南北)，高度不給（只有走路用）。不是座標＝nil
function R.parse_at(text, allow_xz)
	text = trim(text):gsub("（", "("):gsub("）", ")"):gsub("，", ",")
	local x, y, z = text:match("^%(?%s*(-?%d+)%s*,%s*(-?%d+)%s*,%s*(-?%d+)%s*%)?$")
	if x then
		return { x = tonumber(x), y = tonumber(y), z = tonumber(z) }
	end
	if allow_xz then
		x, z = text:match("^%(?%s*(-?%d+)%s*,%s*(-?%d+)%s*%)?$")
		if x then
			return { x = tonumber(x), z = tonumber(z) }
		end
	end
	return nil
end

-- 「3」「3 個」→ 3；「全部」→ "all"；沒寫＝nil, "empty"；看不出＝nil, "bad"
function R.parse_count(text)
	text = trim(text)
	if text == "" then
		return nil, "empty"
	end
	if text:find("全部", 1, true) then
		return "all"
	end
	local n = tonumber(text:match("^(%d+)[^%d]*$"))
	if n and n > 0 then
		return n
	end
	return nil, "bad"
end

-- 「做#23」→ 23（全形＃也認）；沒有＝nil
function R.parse_method(text)
	local n = trim(text):gsub("＃", "#"):match("做%s*#%s*(%d+)")
	return n and tonumber(n) or nil
end

-- ------------------------------------------------------------------
-- 做法編號（SPEC §4.3；號碼表在 island_items/method_no.lua）
-- ------------------------------------------------------------------
local method_by_no

local function methods()
	if not method_by_no then
		method_by_no = {}
		local recipes = {}
		for _, r in ipairs(island_items.RECIPES or {}) do
			recipes["recipe:" .. tostring(r.id)] = r
		end
		for id, no in pairs(island_items.METHOD_NO) do
			local r = recipes[id]
			local kind, what = id:match("^(%a+):(.+)$")
			-- 號碼表上有、但這個世界沒有這條配方（它要的東西還沒登記）：查不到，照「沒有這個做法」回報
			if kind ~= "recipe" or r then
				method_by_no[no] = { no = no, id = id, kind = kind, what = what, recipe = r,
					zh = r and r.zh or island_items.METHOD_ZH[id] or id }
			end
		end
	end
	return method_by_no
end
-- 配方表開機後還會變（island_items.on_recipes_changed）：對照表跟著重做
if island_items.on_recipes_changed then
	table.insert(island_items.on_recipes_changed, function()
		method_by_no = nil
	end)
end

function R.method_no(id)
	return island_items.METHOD_NO[id]
end
function R.method_tag(id)
	local no = island_items.METHOD_NO[id]
	return no and ("做#" .. no) or nil
end
function R.recipe_tag(recipe)
	return R.method_tag("recipe:" .. tostring(recipe.id))
end
-- n → { no, id, kind＝"recipe"／"dig"／"gather", what, recipe（配方才有）, zh } 或 nil
function R.method_of(n)
	return methods()[n]
end

-- 開機核對：每一條配方都有號、沒有兩條同號。缺了就不開機——漏編號的做法角色永遠指不到
core.register_on_mods_loaded(function()
	local seen = {}
	for id, no in pairs(island_items.METHOD_NO) do
		assert(not seen[no], ("做法編號 %d 重複：%s 與 %s（island_items/method_no.lua）"):format(no, id, tostring(seen[no])))
		seen[no] = id
	end
	for _, r in ipairs(island_items.RECIPES or {}) do
		assert(island_items.METHOD_NO["recipe:" .. tostring(r.id)],
			("配方 %s（%s）沒有做法編號：在 island_items/method_no.lua 最後面接一個新的號"):format(tostring(r.id), tostring(r.zh)))
	end
end)

-- ------------------------------------------------------------------
-- 查詢：一個動作一個 q
-- ------------------------------------------------------------------
local Q = {}
Q.__index = Q

function R.query(st, intent, action)
	local pos = st.obj and st.obj:get_pos() or st.last_pos
	return setmetatable({ st = st, intent = intent, action = action, A = R.ACTIONS[action] or NO_ACTION,
		pos = pos, reg = st.refs or {} }, Q)
end

function Q:undone(text)
	self.undone_text = text
	return self
end

local function undone_of(q)
	return q.undone_text or q.A.undone
end

local function miss(q, text)
	q.err = text
	return nil
end

-- 欄位裡的每一個編號 → thing 的清單。沒寫＝{}, "empty"；寫了字沒編號＝nil（R2）；號不在輸入裡＝nil（R3）；
-- 東西不在了＝nil（R4）
local function things_of(q, field)
	local text = trim(q.intent[field])
	if text == "" then
		return {}, "empty"
	end
	local nos = R.parse_nos(text)
	if #nos == 0 then
		return miss(q, S.no_ref(field, text, undone_of(q)))
	end
	local out = {}
	for i, no in ipairs(nos) do
		local thing = q.reg[no]
		if not thing then
			return miss(q, S.absent(no, undone_of(q)))
		end
		if not R.where(thing, q.st) then
			return miss(q, S.gone(thing, undone_of(q)))
		end
		out[i] = thing
	end
	return out
end

function Q:one(field, opt)
	self.err = nil
	local list, why = things_of(self, field)
	if not list then
		return nil
	end
	if why == "empty" then
		if opt and opt.optional then
			return nil
		end
		return miss(self, S.empty(self.A.ask[field] or ("要對哪一樣" .. (self.action or "")), undone_of(self)))
	end
	if #list > 1 then
		local nos = {}
		for i, t in ipairs(list) do
			nos[i] = t.no
		end
		return miss(self, S.many(field, nos, undone_of(self)))
	end
	return list[1]
end

function Q:target(opt)
	return self:one("target", opt)
end
function Q:to(opt)
	return self:one("to", opt)
end

function Q:with_all()
	self.err = nil
	local list = things_of(self, "with")
	return list
end

-- with 欄照角色分：每個編號給第一個 is(thing) 為真的角色；
-- 少了必要的角色＝R9（列出身上那一類的東西）；多出用不上的＝照實講
function Q:with(roles)
	local list = self:with_all()
	if not list then
		return nil
	end
	local got = {}
	for _, thing in ipairs(list) do
		local placed = false
		for _, role in ipairs(roles) do
			if not got[role.id] and role.is(thing) then
				got[role.id], placed = thing, true
				break
			end
		end
		if not placed then
			return miss(self, S.role_unused(thing, undone_of(self)))
		end
	end
	for _, role in ipairs(roles) do
		if not got[role.id] and not role.optional then
			local have = {}
			for _, thing in pairs(self.reg) do
				if thing.kind == "held" and thing.owner == self.st.id and role.is(thing) then
					have[#have + 1] = thing
				end
			end
			table.sort(have, function(a, b) return a.no < b.no end)
			return miss(self, S.role_missing(role.zh, have, undone_of(self)))
		end
	end
	return got
end

function Q:count(thing, have)
	self.err = nil
	have = have or R.have(self.st, thing)
	local n, why = R.parse_count(self.intent.count)
	if why == "empty" then
		return miss(self, S.no_count(thing, have, undone_of(self)))
	elseif why == "bad" then
		return miss(self, S.bad_count(trim(self.intent.count), undone_of(self)))
	end
	if n == "all" then
		return have
	end
	if n > have then
		return miss(self, S.short(thing, have, n, undone_of(self)))
	end
	return n
end

function Q:at(opt)
	self.err = nil
	local text = trim(self.intent.at)
	if text == "" then
		if opt and opt.optional then
			return nil
		end
		return miss(self, S.empty(self.A.ask.at or "位置", undone_of(self)))
	end
	local p = R.parse_at(text)
	if not p then
		return miss(self, S.bad_at(text, undone_of(self)))
	end
	return p
end

-- 做法編號寫在 target；動作另有對象（採集的那棵樹）時寫在 with
function Q:method(opt)
	self.err = nil
	for _, field in ipairs({ "target", "with" }) do
		local text = trim(self.intent[field])
		local n = R.parse_method(text)
		if n then
			local m = R.method_of(n)
			if not m then
				return miss(self, S.no_method("做#" .. n, undone_of(self)))
			end
			return m
		end
	end
	if opt and opt.optional then
		return nil
	end
	local text = trim(self.intent.target)
	if text == "" or #R.parse_nos(text) > 0 then
		return miss(self, S.empty(self.A.ask.method or "要做哪一條做法", undone_of(self)))
	end
	return miss(self, S.no_method_ref("target", text, undone_of(self)))
end

function Q:reach(thing, reach_m, how)
	self.err = nil
	reach_m = reach_m or self.A.reach_m or R.NEAR_M
	if thing.kind == "held" and thing.owner == self.st.id or thing.kind == "self" then
		return true
	end
	local p = R.where(thing)
	if not p then
		self.err = S.gone(thing, undone_of(self))
		return false
	end
	if vector.distance(self.pos, p) < reach_m then
		return true
	end
	local flat = math.sqrt((p.x - self.pos.x) ^ 2 + (p.z - self.pos.z) ^ 2)
	if flat <= ABOVE_M and not how then
		self.err = S.high(thing, p.y > self.pos.y, undone_of(self))
	else
		self.err = S.far(thing, self.pos, p, undone_of(self), how)
	end
	return false
end

function Q:reach_at(p, reach_m)
	self.err = nil
	if vector.distance(self.pos, p) < (reach_m or self.A.reach_m or R.NEAR_M) then
		return true
	end
	self.err = S.at_far(p, self.pos, undone_of(self))
	return false
end

function Q:on_me(thing)
	self.err = nil
	if thing.kind == "held" and thing.owner == self.st.id and R.entry(self.st, thing) then
		return true
	end
	self.err = S.not_on_me(thing, R.where_zh(self.st, self.pos, thing), undone_of(self))
	return false
end

function Q:wrong(thing, kind_zh)
	local it = (thing.kind == "animal" and "牠") or ((thing.kind == "person" or thing.kind == "self") and "他") or "它"
	self.err = S.wrong(thing, R.where_zh(self.st, self.pos, thing), kind_zh or self.A.kind_zh or "這個動作作用的東西",
		undone_of(self), it)
	return self:fail()
end

function Q:blocked(p, what)
	self.err = S.at_taken(p, what, undone_of(self))
	return self:fail()
end

function Q:fail()
	self.st.wake = self.err or undone_of(self)
	self.st.act = { kind = "idle" }
	return nil
end

-- ------------------------------------------------------------------
-- 走路的目的地（SPEC §4.3 移動）：編號、座標、方位詞三種寫法。
-- 回傳 nil＝不是編號也不是座標（方位詞，或舊的名字寫法）；
-- { err＝回報句 }；{ thing＝, pos＝現在的位置, zh＝, standoff＝, seen＝現在看得到, person＝那個角色 }；
-- { pos＝座標, zh＝"(x, y, z)", standoff＝0, coord＝true }
-- ------------------------------------------------------------------
function R.walk_goal(st, intent)
	local q = R.query(st, intent, "walk")
	for _, field in ipairs({ "target", "at" }) do
		local text = trim(intent[field])
		local nos = R.parse_nos(text)
		if #nos > 0 then
			local thing = q:one(field)
			if not thing then
				return { err = q.err }
			end
			local p = R.where(thing)
			local K = R.KIND[thing.kind] or {}
			return { thing = thing, pos = p, zh = name_of(thing), standoff = K.standoff or STANDOFF.default,
				seen = not thing.recalled and thing.kind ~= "far", person = not thing.recalled and R.person(thing) or nil }
		end
		local p = R.parse_at(text, true)
		if p then
			p.y = p.y or q.pos.y
			return { pos = p, zh = R.xyz(p), standoff = 0, coord = true }
		end
	end
	return nil
end

-- ------------------------------------------------------------------
-- 給人看：把字裡的「[214]」翻成「[214] 貨箱」（觀察者面板、儀表板、一局報告；不進模型）
-- ------------------------------------------------------------------
function R.describe(st, text)
	local reg = st.refs or st.refs_seen or {}
	return (tostring(text or ""):gsub("%[(%d+)%]", function(n)
		local thing = reg[tonumber(n)]
		return thing and (R.tag(thing.no) .. " " .. (thing.zh or "")) or nil
	end):gsub("做#(%d+)", function(n)
		local m = R.method_of(tonumber(n))
		return m and ("做#" .. n .. " " .. m.zh) or nil
	end))
end

-- 這一次決定的欄位各指什麼（只進紀錄，不進模型）：{ target＝"[214] 貨箱", to＝…, with＝… }
function R.gloss(st, intent)
	local out = {}
	for _, field in ipairs({ "target", "to", "with" }) do
		if trim(intent[field]) ~= "" then
			out[field] = R.describe(st, intent[field])
		end
	end
	return out
end

-- ======================================================================
-- 舊路徑（待子任務 1–3 移除）
-- ======================================================================
-- R.LEGACY_NAMES＝true：動作的分派還是舊的「用名字認對象、自動走過去」（perceive.lua dispatch 以下、actions.lua…）。
-- 在它們一個一個改成 island_refs.query 之前，這裡把新寫法翻成舊分派看得懂的名字，兩種寫法同時能用：
--   · 欄位裡的編號先照這一次輸入查（不在輸入裡＝R3、東西不在了＝R4，當場回報、不執行），
--     再換成那樣東西的舊叫法（thing.legacy）交給舊分派；
--   · count 接在對象後面（舊分派從對象欄讀數字）、at 換成方位詞、text 放回對象欄（write）、
--     做#n 換成做法的名字、tether／release／yoke／unyoke 換成 lead 加上舊的關鍵字。
-- 翻成名字之後，同名的東西舊分派還是會挑最近的——精確照編號做，要等那個動作改成 query。
-- 每個動作改成 query 之後，在**它自己的檔案**登記 `island_actors.ACT.動作名 = function(st, intent) … end`
-- （不用來改這個檔，也不用改 perceive.lua）：登記了的動作，分派把模型寫的原樣（編號）直接交給它，
-- 不經過這裡、也不經過舊的照名字認對象的分支。全部登記完之後刪這一段與 R.legacy 的呼叫（perceive.lua dispatch 開頭）。
R.LEGACY_NAMES = true
-- 走路已經自己認編號與座標（R.walk_goal），不翻
local NOT_BRIDGED = { walk = true }

-- 新動作名 → 舊的 lead 對象怎麼寫（husbandry.lua、cart.lua 認這幾個字）
local LEGACY_LEAD = {
	tether = function(t) return "拴 " .. t end,
	release = function(t) return "放開 " .. t end,
	yoke = function() return "牛車" end,
	unyoke = function() return "卸下牛車" end,
}
-- at → 方位詞：只翻得了緊鄰的四個方向與正上方（舊的放置、就地砌只認這幾個）
local function legacy_dir(from, p)
	local dx, dy, dz = p.x - math.floor(from.x + 0.5), p.y - math.floor(from.y + 0.5), p.z - math.floor(from.z + 0.5)
	if dx == 0 and dz == 0 then
		return dy > 0 and "上面" or ""
	end
	if math.abs(dx) >= math.abs(dz) then
		return dx > 0 and "東邊" or "西邊"
	end
	return dz > 0 and "南邊" or "北邊"
end

-- 回傳 舊分派用的意圖（新的一份 table，原本那份不動）；做不成＝nil, 回報句
function R.legacy(st, intent)
	local name = intent.action or ""
	if intent.bridged or not R.LEGACY_NAMES or NOT_BRIDGED[name] or island_actors.ACT[name] then
		return intent
	end
	local out = {}
	for k, v in pairs(intent) do
		out[k] = v
	end
	out.bridged = true
	local act = intent.action or ""
	local q = R.query(st, intent, act)
	do
		for _, field in ipairs({ "target", "to", "with" }) do
			local text = trim(intent[field])
			local nos, rest = R.parse_nos(text)
			if #nos > 0 then
				local list = things_of(q, field)
				if not list then
					return nil, q.err
				end
				local names = {}
				for i, thing in ipairs(list) do
					names[i] = thing.legacy or thing.zh or ""
					-- 容器裡的東西：舊分派從對象欄的字認「哪個容器裡的」（「貨箱裡的米」「竹架上的魚」）
					if thing.kind == "stored" and not thing.site and field == "target" then
						names[i] = (thing.store_zh or "貨箱") .. (thing.on or "裡") .. "的" .. names[i]
					end
				end
				out[field] = trim(table.concat(names, " ") .. " " .. rest)
				out.refs = out.refs or {}
				out.refs[field] = list
			end
		end
		local n = R.parse_method(intent.target) or R.parse_method(intent.with)
		if n then
			local m = R.method_of(n)
			if not m then
				return nil, S.no_method("做#" .. n, q.A.undone)
			end
			out.method = m
			if R.parse_method(intent.target) then
				out.target = m.zh
			else
				out.with = nil
				out.target = trim((out.target or "") .. " " .. m.zh)
			end
		end
		if LEGACY_LEAD[act] then
			out.action, out.target = "lead", LEGACY_LEAD[act](out.target or "")
		end
		-- 放下：to 寫的是容器（貨箱、箱籃架櫃、牛車、窯…）＝舊分派的「放進…」，寫在對象欄
		local into = act == "put_down" and out.refs and out.refs.to and out.refs.to[1]
		if into and into.kind ~= "person" and into.kind ~= "self" then
			out.target = trim((out.target or "") .. " 放進" .. (into.legacy or into.zh))
			out.to = nil
		end
		local cnt = R.parse_count(intent.count)
		if cnt == "all" then
			local thing = out.refs and out.refs.target and out.refs.target[1]
			cnt = thing and R.have(st, thing) or nil
		end
		if cnt then
			out.target = trim((out.target or "") .. " " .. cnt)
		end
		local p = R.parse_at(intent.at)
		if p then
			out.at_pos = p
			out.target = trim((out.target or "") .. " " .. legacy_dir(q.pos, p))
		end
		if trim(intent.text) ~= "" and act == "write" then
			out.target = intent.text
		end
	end
	return out
end

-- ======================================================================
-- 【子任務 1 新增】分派（perceive.lua）用的回報句與小工具。只加新函式，上面的都沒動。
-- ======================================================================
-- 「[12] 黃阿生」：回報裡帶編號的叫法（動作自己的事實句開頭用；上面的 name_of 是這個檔自己用的）
function R.name(thing)
	return name_of(thing)
end
-- 說話的對象是「方位」欄記得的那一句：講的是記得的位置（SPEC §4.3 說話）
-- 「最後看到 [12] 黃阿生是在北 40 公尺外 (-4, 6, 402)，不在聽得到的地方」
function S.last_seen(thing, from, p, how)
	return "最後看到 " .. name_of(thing) .. "是在" .. far_zh(from, p) .. "，" .. how
end
-- 說話的對象在聽得到的距離、卻沒聽到（睡著的人聽不到）：「[12] 黃阿生睡著了，沒有聽到」
function S.asleep(thing)
	return name_of(thing) .. "睡著了，沒有聽到"
end
-- R6 不帶句尾：動作照做了，只是對象不是那一類（對遺體說話＝照說）
-- 「[88] 黃阿生的遺體在東 2 公尺外 (…)，可是它不是聽得到話的人」
function S.not_kind(thing, where, kind_zh, it)
	return name_of(thing) .. where .. "，可是" .. (it or "它") .. "不是" .. kind_zh
end
-- 要寫別人的欄位寫了自己的號：「[7] 是自己，東西沒給出去」
function S.is_self(thing, undone)
	return R.tag(thing.no) .. " 是自己，" .. undone
end

-- ======================================================================
-- 【子任務 2 新增】actions.lua 的動作要用的回報句與小工具（只加新函式，上面的不動）
-- ======================================================================
-- 播種的 to（種到哪一塊田）沒寫時怎麼問：上面的表沒有這一欄，q:empty("to") 會把欄位名「to」原樣印進回報
R.ACTIONS.sow.ask.to = "要種到哪一塊田"

-- 一樣東西自己的事實：「[440] 灶已經燒著火了，沒生火」。undone＝nil＝後面不接「沒做成」（「[420] 竹門本來就開著」）
function S.fact(thing, fact, undone)
	return name_of(thing) .. fact .. (undone and ("，" .. undone) or "")
end
-- 一格地自己的事實：「(-4, 6, 446) 那一格沒有支撐，擺不住，沒擺」
function S.at_fact(p, fact, undone)
	return R.xyz(p) .. " 那一格" .. fact .. (undone and ("，" .. undone) or "")
end
-- 不指哪一樣東西的事實：「材料不夠，缺纖維，什麼也沒做」
function S.plain(fact, undone)
	return fact .. (undone and ("，" .. undone) or "")
end
-- 太重，落在腳邊（SPEC §4.3 加工、§3.5.1 負重；裁定第 6 條）：只述事實——東西是什麼、幾個、落在哪一格、它的編號。
-- 「身上拿不動了，木箱 1 個落在腳邊 (-3, 6, 443)，是 [612]」；no＝nil（那一堆沒放成實體）＝不講編號
function S.heavy(zh, n, p, no)
	return ("身上拿不動了，%s %d 個落在腳邊 %s"):format(zh, n, R.xyz(p)) .. (no and ("，是 " .. R.tag(no)) or "")
end
-- 東西擺出來、放下之後在哪、是幾號：「，在 (2, 6, 445)，是 [612]」（接在「把竹牆安好了」「做好了：灶」後面）
function S.now_at(p, no)
	return "，在 " .. R.xyz(p) .. (no and ("，是 " .. R.tag(no)) or "")
end

function Q:fact(thing, fact, bare)
	self.err = S.fact(thing, fact, not bare and undone_of(self) or nil)
	return self:fail()
end
function Q:at_fact(p, fact)
	self.err = S.at_fact(p, fact, undone_of(self))
	return self:fail()
end
function Q:plain(fact)
	self.err = S.plain(fact, undone_of(self))
	return self:fail()
end
-- 這個動作的「沒做成」（動作自己要接句尾時用）
function Q:undone_zh()
	return undone_of(self)
end
-- 欄位沒寫（R1／R8），由動作自己決定什麼時候問（start_fire 的 target 與 at 二擇一）
function Q:empty(field)
	self.err = S.empty(self.A.ask[field] or field, undone_of(self))
	return self:fail()
end
-- 他身上（這一次輸入裡）符合 is(thing) 的每一行，照編號排（R9 列出來用）
function Q:held_like(is)
	local have = {}
	for _, thing in pairs(self.reg) do
		if thing.kind == "held" and thing.owner == self.st.id and is(thing) then
			have[#have + 1] = thing
		end
	end
	table.sort(have, function(a, b) return a.no < b.no end)
	return have
end
-- R9：with 少了一類（角色要等別的欄位解出來才知道缺不缺的，動作自己問）。回傳 nil（q.err 已寫好，還沒 fail）
function Q:lacks(role_zh, is)
	self.err = S.role_missing(role_zh, self:held_like(is), undone_of(self))
	return nil
end
-- with 寫了用不上的東西（同上，動作自己分角色時用）
function Q:unused(thing)
	self.err = S.role_unused(thing, undone_of(self))
	return nil
end

-- 那一格現在有什麼（R12「那一格有…」）：方塊的叫法；門這類兩格高的，上面那一格講的是下面那個構件
function R.cell_zh(p)
	local def = core.registered_nodes[core.get_node(p).name]
	if def and def.description and def.description ~= "" and core.get_node(p).name ~= "air" then
		return def.description
	end
	local below = core.registered_nodes[core.get_node({ x = p.x, y = p.y - 1, z = p.z }).name]
	if below and (below.groups.tall or 0) > 0 then
		return below.description
	end
	return "東西"
end

-- 地上那一堆（drop）現在的實體（同一堆可能不只一個實體：疊不起來的工具）；不在了＝{}
function R.heap(thing)
	local out = {}
	if thing.kind ~= "drop" then
		return out
	end
	for _, o in ipairs(core.get_objects_inside_radius(thing.pos, DROP_FIND_M)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local name, _, _, _, no = island_items.parse_stack(le.itemstring)
			if name == thing.name and (thing.tool and no == thing.no or not thing.tool and le._ref_no == thing.no) then
				out[#out + 1] = le
			end
		end
	end
	return out
end

-- 剛落到地上的那一堆的號（obj＝island_items.drop 回傳的實體）：用過的工具＝它自己的號，其餘＝那一格＋那一種
function R.dropped_no(obj, pos, name, tool_no)
	local le = obj and obj:get_luaentity()
	if tool_no then
		return tool_no
	end
	return le and R.heap_no(le, R.key.drop(pos, name), {}) or nil
end

-- ======================================================================
-- 【子任務 3 新增】採集、解體、牽、爐、打、止血、穿戴共用的幾個小工具（只加新函式，上面的都沒動）
-- ======================================================================
-- 做法編號寫對了、卻不是這個動作的做法（gather 寫了搓繩的號）：「做#18 搓繩不是採集的做法，沒採」
-- act_zh＝這個動作叫什麼（「採集」「冶煉」）
function S.wrong_method(m, act_zh, undone)
	return "做#" .. m.no .. " " .. (m.zh or "") .. "不是" .. act_zh .. "的做法，" .. undone
end

-- with 欄解出來的東西（q:with 的 { 角色 = thing }，或 q:with_all 的清單）→ 清單，照編號排（結果固定）
function R.list_of(got)
	local out = {}
	for _, t in pairs(got or {}) do
		if type(t) == "table" and t.no then
			out[#out + 1] = t
		elseif type(t) == "table" then
			-- 可以寫好幾行的角色（一爐的料、同一種材料身上一行地上一堆）是一串
			for _, one in ipairs(t) do
				out[#out + 1] = one
			end
		end
	end
	table.sort(out, function(a, b) return a.no < b.no end)
	return out
end

-- 這幾樣裡在自己身上的那幾筆（st.held 裡的 table）：取火表、材料的判斷只看他寫的這幾筆
function R.entries_of(st, things)
	local out = {}
	for _, t in ipairs(things or {}) do
		local e = R.entry(st, t)
		if e then
			out[#out + 1] = e
		end
	end
	return out
end

-- 剛落在地上的那一堆（island_items.drop 回傳的物品實體）：{ no＝它的號, pos＝那一格 }；實體不在＝nil
function R.heap_ref(obj, name)
	local le = obj and obj:get_luaentity()
	local p = obj and obj:get_pos()
	if not le or not p then
		return nil
	end
	local x, y, z = cell(p)
	local at = { x = x, y = y, z = z }
	return { no = R.heap_no(le, R.key.drop(at, name), {}), pos = at }
end

-- 用的就是他寫的那一件：一疊沒用過的（刀×2）先分出一件來用，之後磨損、壞掉都落在這同一件上
-- （磨損 wear_tool 碰到一疊會每次分一件新的出來：一把刀解了一天，磨的卻是每一把）。回傳那一件
function R.one_of(st, entry)
	if (entry.count or 1) > 1 then
		entry.count = entry.count - 1
		local one = { name = entry.name, count = 1 }
		st.held[#st.held + 1] = one
		return one
	end
	return entry
end

-- 那一件還在他身上嗎（壞了、給人了、放下了＝不在；世界不拿同一種的另一件頂上）
function R.has_entry(st, entry)
	for _, it in ipairs(st.held) do
		if it == entry then
			return true
		end
	end
	return false
end

-- with 寫的材料夠不夠（一爐的料、燒一輪的柴、重打要補的鐵）：need＝{ 物品 = 個數 }；things＝with 寫的那幾樣。
-- 同一種寫了好幾行（身上的、腳邊地上那一堆）加在一起算；地上那一堆要伸手搆得到。
-- 夠＝nil；不夠＝回報句：沒寫那一種＝R9（列出身上那一種有哪幾行）、寫了但不夠＝「[240] 枝柴只有 3 個，要 8 個，沒生火」
function R.materials(st, things, need, undone)
	local names = {}
	for iname in pairs(need) do
		names[#names + 1] = iname
	end
	table.sort(names)
	local pos = st.obj and st.obj:get_pos() or st.last_pos
	for _, iname in ipairs(names) do
		local have, first = 0, nil
		for _, t in ipairs(things) do
			if t.name == iname and (t.kind == "held" and t.owner == st.id
				or t.kind == "drop" and pos and vector.distance(pos, t.pos) < R.NEAR_M) then
				have, first = have + R.have(st, t), first or t
			end
		end
		if not first then
			local mine = {}
			for _, t in pairs(st.refs or {}) do
				if t.kind == "held" and t.owner == st.id and t.name == iname then
					mine[#mine + 1] = t
				end
			end
			table.sort(mine, function(a, b) return a.no < b.no end)
			return S.role_missing(island_actors.short_zh(iname), mine, undone)
		end
		if have < need[iname] then
			return name_of(first) .. "只有 " .. have .. " 個，要 " .. need[iname] .. " 個，" .. undone
		end
	end
end

-- 用掉 with 寫的材料 need（先用身上的，不夠再用寫了的地上那一堆；R.materials 核對過才叫）
function R.use_materials(st, things, need)
	for iname, n in pairs(need) do
		local left = n
		for _, t in ipairs(things) do
			if left > 0 and t.name == iname and t.kind == "held" then
				local k = math.min(left, R.have(st, t))
				if k > 0 and island_actors.take_from_held(st, iname, k) then
					left = left - k
				end
			end
		end
		for _, t in ipairs(things) do
			if left > 0 and t.name == iname and t.kind == "drop" then
				for _, o in ipairs(core.get_objects_inside_radius(t.pos, DROP_FIND_M)) do
					local le = o:get_luaentity()
					if left > 0 and le and le.name == "__builtin:item" and le._ref_no == t.no and le.itemstring ~= "" then
						local nm, cnt, used, hw, no = island_items.parse_stack(le.itemstring)
						local k = math.min(left, cnt)
						if k >= cnt then
							o:remove()
						else
							le:set_item(island_items.make_stack(nm, cnt - k, used, hw, no))
						end
						left = left - k
					end
				end
			end
		end
	end
end
