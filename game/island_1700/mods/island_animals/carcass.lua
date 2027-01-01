-- 動物的屍體（SPEC §3.6 屍體、§4.3 解體）：動物不論怎麼死，原地留下一具屍體。
-- 屍體是一個節點，資料存在節點的 meta（跟人的遺體同一套：island_core/corpse.lua）——
-- 是哪一種、什麼時候死的、多重、身上還剩多少肉、皮還在不在、已經花了多少工解體。
-- 肉和皮不會自己掉出來，要有人拿利器一輪一輪解體（island_actors/butcher.lua）。
-- 這個檔上半是純算數（不碰世界，純計算測試也跑），下半才是節點與放置。

island_carcass = {}

local GROUP = "carcass" -- 節點的群組名，也是 meta 的鍵名
island_carcass.GROUP = GROUP

-- 可調的數字都在這裡（出處與【假設】見 SPEC 附錄 C「屍體、解體與獸皮」）
local CFG = {
	stale_from_day = 0.5, -- 死後幾天起肉發臭、不能吃（天；熱天沒開膛的獵物「幾個小時」就壞，取半天【假設】）
	min_per_kg = 2,       -- 解體一公斤體重要幾分鐘的工（模擬分鐘／公斤；鹿、野牛兩筆實測換算）
	min_floor = 15,       -- 再小的一隻也要這麼久（模擬分鐘；拔毛、開膛）【假設】
	skin_frac = 0.3,      -- 有皮可剝的：前面這幾成的工是開膛剝皮，皮整張下來之後才開始割肉【假設】
	round_min = 60,       -- 一輪做多久就停下來重新想（模擬分鐘）【假設】
	tick_min = 5,         -- 一輪裡每幾分鐘結算一次（模擬分鐘）
	hand_max_kg = 3,      -- 這麼輕以下的（雞、剛出生的小獸）徒手撕得開；再大的沒有利器割不開皮（公斤）【假設】
	meat_kg = 0.45,       -- 一塊肉多重（公斤；跟肉的物品同一個數，SPEC §3.6）
}
island_carcass.CFG = CFG

-- 隨時間的變化：天數跟人的遺體共用（island_corpse），只多一條「肉發臭」的線。
--   word  ＝叫它什麼；note＝外觀上看得出來的一句
--   meat  ＝這時候割下來的肉是哪一種："fresh" 生肉／"spoiled" 發臭的生肉／nil 割不出能用的肉
--   hide  ＝這時候皮還剝不剝得成一張
--   refuse＝肉和皮都取不了的階段，有人要解體時照實回報的話（接在叫法後面）
--   look  ＝畫面上用哪一種樣子（新鮮和發臭長得一樣）
island_carcass.STAGES = {
	{ id = "fresh", zh = "新鮮", from_day = 0, word = "屍體", note = "還新鮮", meat = "fresh", hide = true, look = "fresh" },
	{ id = "stale", zh = "發臭", from_day = CFG.stale_from_day, word = "屍體", note = "已經發臭",
		meat = "spoiled", hide = true, look = "fresh" },
	{ id = "decay", zh = "腐爛", from_day = island_corpse.DECAY_FROM_DAY, word = "屍體", note = "已經腐爛",
		refuse = "已經腐爛，割不出能用的肉和皮", look = "decay", tint = island_corpse.TINT.decay },
	{ id = "bones", zh = "白骨", from_day = island_corpse.BONES_FROM_DAY, word = "骨骸",
		refuse = "上沒有肉和皮可取", look = "bones", tint = island_corpse.TINT.bones },
}

function island_carcass.stage_at(days)
	return island_corpse.stage_at(island_carcass.STAGES, days)
end

function island_carcass.stage_of(rec)
	return island_corpse.stage_of(island_carcass.STAGES, rec)
end

-- 一具新的屍體的資料。
--   sp＝物種 id、zh＝叫法；kg＝死的時候的體重（公斤）
--   meat_item／meat＝身上的肉是哪一種物品、共幾塊（沒有肉的資料＝nil, 0）
--   has_hide＝這種動物有沒有皮可剝（物種表的 hide）
function island_carcass.new(sp, zh, kg, meat_item, meat, has_hide, cause, t, id)
	local hide = has_hide and island_items.hide_for(kg) or nil
	return {
		sp = sp, zh = zh, id = id, cause = cause, t = t, kg = kg,
		meat_item = meat_item, meat_total = meat or 0, meat_left = meat or 0,
		hide = hide and hide.item or nil, -- 還在身上的皮（剝下來是哪一樣物品）；沒有皮、剝掉了＝nil
		skinned = false,                  -- 皮是不是被人剝走了（外觀看得出來）
		done_min = 0,                     -- 已經花在解體上的工（模擬分鐘，幾個人的加在一起）
		taken_kg = 0,                     -- 已經割走、剝走多少（公斤）
	}
end

-- 解體完要多少工（模擬分鐘）
function island_carcass.total_min(rec)
	return math.max(CFG.min_floor, rec.kg * CFG.min_per_kg)
end

-- 現在還剩多重（公斤）：割走的肉、剝走的皮不算
function island_carcass.kg_now(rec)
	return math.max(0, rec.kg - rec.taken_kg)
end

-- 徒手做不做得來（看體重，不看是哪一種）
function island_carcass.by_hand(rec)
	return rec.kg <= CFG.hand_max_kg
end

-- 還有沒有東西可以取（照現在的階段）
function island_carcass.anything_left(rec, stage)
	return (stage.meat and rec.meat_left > 0) or (stage.hide and rec.hide ~= nil) or false
end

-- 別人看到的叫法與外觀（純文字；方位距離由感知那邊加）。回傳：叫法、外觀補充
function island_carcass.describe(rec, stage)
	local notes = { stage.note }
	if stage.meat or stage.hide then -- 爛了、成了白骨之後看不出這些
		if rec.skinned then
			notes[#notes + 1] = "皮已經剝掉"
		end
		if rec.meat_total > 0 and rec.meat_left <= 0 then
			notes[#notes + 1] = "肉已經割光"
		elseif rec.meat_left < rec.meat_total then
			notes[#notes + 1] = "肉割走了一部分"
		end
	end
	return rec.zh .. "的" .. stage.word, #notes > 0 and table.concat(notes, "，") or nil
end

-- 在這具屍體上做 minutes 分鐘的工（幾個人輪流、同時做都是加在同一個數上）。
-- 先開膛剝皮：做滿前面 skin_frac 的工，皮整張下來；之後的工照比例一塊一塊割下肉，做滿＝割完。
-- 回傳這一次到手的東西 { hide＝皮的物品名（這一次剝下來才有）, meat＝幾塊, meat_item＝哪一種肉 }
function island_carcass.work(rec, minutes, stage)
	local out = { meat = 0 }
	local total = island_carcass.total_min(rec)
	rec.done_min = math.min(total, rec.done_min + minutes)
	-- 有皮的要先剝皮；本來就沒有皮的（雞、太小的）整段工都在取肉
	local skin_min = (rec.hide or rec.skinned) and total * CFG.skin_frac or 0
	if rec.hide and stage.hide and rec.done_min >= skin_min - 1e-6 then
		out.hide = rec.hide
		rec.skinned = true
		rec.taken_kg = rec.taken_kg + island_items.kg(rec.hide)
		rec.hide = nil
	end
	if stage.meat and rec.meat_left > 0 then
		local frac = total > skin_min and math.max(0, (rec.done_min - skin_min) / (total - skin_min)) or 1
		local should_be_out = math.floor(rec.meat_total * math.min(1, frac) + 1e-6)
		local n = math.min(rec.meat_left, should_be_out - (rec.meat_total - rec.meat_left))
		if n > 0 then
			rec.meat_left = rec.meat_left - n
			rec.taken_kg = rec.taken_kg + n * CFG.meat_kg
			out.meat = n
			out.meat_item = stage.meat == "spoiled" and island_items.SPOILED[rec.meat_item] or rec.meat_item
		end
	end
	return out
end

-- ------------------------------------------------------------------
-- 以下碰世界：節點、放置、讀寫
-- ------------------------------------------------------------------
local LIE_PARAM2 = 12 -- facedir：模型的「上」轉向水平（側躺）

local function node_name(sp, look)
	return "island_animals:carcass_" .. sp .. "_" .. look
end

function island_carcass.read(pos)
	return island_corpse.read(pos, GROUP)
end

-- 觀察者看的資訊（角色看不到，SPEC §10）
local function observer_lines(rec)
	local stage = island_carcass.stage_of(rec)
	return {
		("%s%s的屍體"):format(rec.zh, rec.id and (" #" .. rec.id) or ""),
		("死於登島後第 %d 天 %02d 時（%.1f 天前）"):format(
			math.floor(rec.t / island_corpse.DAY_S), math.floor(rec.t % island_corpse.DAY_S / 3600),
			island_corpse.days_dead(rec)),
		"死因：" .. tostring(rec.cause),
		"現在的樣子：" .. stage.zh,
		("體重 %.1f 公斤（還剩 %.1f）；肉 %d／%d 塊；皮%s；解體 %d／%d 分鐘"):format(
			rec.kg, island_carcass.kg_now(rec), rec.meat_left, rec.meat_total,
			rec.hide and "還在" or (rec.skinned and "剝走了" or "沒有"),
			rec.done_min, island_carcass.total_min(rec)),
	}
end

-- 外觀跟上現在的階段；資料有變（被割過）之後也叫這個，把觀察者看的那一行更新
local function refresh(pos)
	local rec = island_carcass.read(pos)
	if not rec then
		return
	end
	local want = node_name(rec.sp, island_carcass.stage_of(rec).look)
	local node = core.get_node(pos)
	if node.name ~= want and core.registered_nodes[want] then
		core.swap_node(pos, { name = want, param2 = node.param2 })
	end
	local lines = observer_lines(rec)
	core.get_meta(pos):set_string("infotext", lines[1] .. "｜" .. lines[3] .. "｜" .. lines[4] .. "｜" .. lines[5])
end

function island_carcass.write(pos, rec)
	island_corpse.write(pos, GROUP, rec)
	refresh(pos)
end

-- 每一種動物一組節點（新鮮／腐爛／白骨三種樣子）：用牠活著時的模型與貼圖側躺，只引用物種表的外觀欄位
function island_carcass.register(species)
	local looks = {}
	for _, stage in ipairs(island_carcass.STAGES) do
		looks[stage.look] = stage
	end
	for sp, def in pairs(species) do
		if not def.school then -- 魚群不是一具身體
			local size = def.size or 1
			local c = def.cbox
			for look, stage in pairs(looks) do
				core.register_node(node_name(sp, look), {
					description = def.zh .. "的" .. stage.word,
					drawtype = "mesh",
					mesh = "island_" .. (def.mesh or sp) .. ".obj",
					visual_scale = size,
					tiles = { "island_" .. (def.tex or def.mesh or sp) .. ".png"
						.. (stage.tint and ("^[colorize:" .. stage.tint) or "") },
					paramtype = "light",
					paramtype2 = "facedir",
					sunlight_propagates = true,
					walkable = false, -- 人跨得過去，不擋路
					buildable_to = false,
					diggable = false,
					floodable = false,
					on_blast = function() end,
					-- 活著時的碰撞箱，跟模型一起轉成側躺
					selection_box = { type = "fixed", fixed = { c[1], c[2], c[3], c[4], c[5], c[6] } },
					groups = { [GROUP] = 1 },
					on_rightclick = function(pos, _, clicker)
						local rec = island_carcass.read(pos)
						if rec then
							island_corpse.show(clicker, "island_carcass:view", observer_lines(rec))
						end
					end,
				})
			end
		end
	end
end

-- 把一具屍體放在 pos（死在那裡、或被人扛來放下）。回傳它落在哪一格；找不到地方放＝nil
function island_carcass.place(pos, rec)
	local at = island_corpse.resting_place(pos)
	if not at then
		core.log("error", "[island_animals] " .. rec.zh .. "的屍體找不到地方放")
		return nil
	end
	core.set_node(at, { name = node_name(rec.sp, island_carcass.stage_of(rec).look), param2 = LIE_PARAM2 })
	island_carcass.write(at, rec)
	return at
end

-- 把 pos 那一具從地上拿起來（被人扛走）：回傳它的資料，那一格清空
function island_carcass.take(pos)
	local rec = island_carcass.read(pos)
	if rec then
		core.remove_node(pos)
	end
	return rec
end

island_carcass.under_water = island_corpse.under_water

-- pos 周圍 r 公尺內的屍體：{ { pos=, rec=, stage= }, ... }
function island_carcass.near(pos, r)
	return island_corpse.near(pos, r, GROUP, island_carcass.STAGES)
end

island_corpse.keep_looks(GROUP, "動物的屍體隨時間變化", refresh)
