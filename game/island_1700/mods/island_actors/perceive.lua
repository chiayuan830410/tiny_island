-- 感知快照（SPEC §4.2）：全中文、實體級、無數值、生人無名。
-- 這是模型唯一的輸入來源；觀察者（玩家）永不出現在快照裡（D29）。

local function dir_word(dx, dz)
	local ang = math.deg(math.atan2(dz, dx))
	if ang >= -22.5 and ang < 22.5 then return "東"
	elseif ang >= 22.5 and ang < 67.5 then return "南偏東"
	elseif ang >= 67.5 and ang < 112.5 then return "南"
	elseif ang >= 112.5 and ang < 157.5 then return "南偏西"
	elseif ang >= -67.5 and ang < -22.5 then return "北偏東"
	elseif ang >= -112.5 and ang < -67.5 then return "北"
	elseif ang >= -157.5 and ang < -112.5 then return "北偏西"
	else return "西" end
end

local NEAR_M = island_actors.NEAR_M
local function dist_word(d)
	if d < NEAR_M then return "就在旁邊" -- 伸手搆得到（SPEC §4.2）：要在東西旁邊才做得成的動作用同一個數
	elseif d < 10 then return "幾步外"
	elseif d < 25 then return "不遠處"
	else return "遠處" end
end
island_actors.dir_word, island_actors.dist_word = dir_word, dist_word

-- 記得的地方有多遠（比 dist_word 遠得多；用步數的量級講，不給公尺）
local function far_word(d)
	if d < 25 then return dist_word(d)
	elseif d < 80 then return "幾十步外"
	elseif d < 200 then return "一兩百步外"
	else return "很遠，要走好一陣子" end
end

-- 方向走路可以帶的遠近詞（SPEC §4.3 移動）：跟 dist_word 講的是同一套，走的是那一段的中間
local WALK_NEAR_WORDS = { { "旁邊", 2 }, { "幾步", 6 }, { "不遠", 15 } }

local time_phrase
function island_actors.time_phrase()
	return time_phrase()
end

function time_phrase()
	local t = core.get_timeofday() * 24
	if t < 4.5 then return "深夜"
	elseif t < 6.5 then return "天剛亮"
	elseif t < 11 then return "上午"
	elseif t < 13.5 then return "中午"
	elseif t < 17 then return "下午"
	elseif t < 19.5 then return "傍晚，天色漸暗"
	elseif t < 21.5 then return "入夜"
	else return "深夜" end
end

-- 找「樹的基部」：幹節點且下方不是幹
local function tree_bases_near(pos, r)
	local trunks = core.find_nodes_in_area(
		vector.offset(pos, -r, -6, -r), vector.offset(pos, r, 6, r),
		{ "island_nodes:tree", "island_nodes:bamboo" })
	local bases = {}
	for _, p in ipairs(trunks) do
		local below = core.get_node(vector.offset(p, 0, -1, 0)).name
		if below ~= "island_nodes:tree" and below ~= "island_nodes:bamboo" then
			bases[#bases + 1] = p
		end
	end
	table.sort(bases, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	return bases
end
island_actors.tree_bases_near = tree_bases_near

-- 最近一塊露出水面、站得住的地（給泡在水裡的人找岸用）
local LAND = { "island_nodes:sand", "island_nodes:grass", "island_nodes:grass_dark",
	"island_nodes:dirt", "island_nodes:gravel", "island_nodes:stone" }
function island_actors.shore_near(pos, r)
	local best, bd
	for _, p in ipairs(core.find_nodes_in_area_under_air(
		vector.offset(pos, -r, -1, -r), vector.offset(pos, r, 3, r), LAND)) do
		local d = vector.distance(pos, p)
		if not bd or d < bd then
			best, bd = p, d
		end
	end
	return best
end

local STANDOFF_M = 1.3      -- 走去水邊、火邊時，停在離那一格這麼遠的地方（公尺；伸手搆得到、腳不踩進去）
local EDGE_MARGIN = 2       -- 朝一個方向走，離深水還有這麼遠就停（公尺）
local WALK_STEP = 25        -- 走路每一段多長（公尺）；走完一段看一眼要不要停
local WALK_FAR_M = 200      -- 只說方向時最多一路走多遠（公尺）
-- 耗時的單位都是模擬秒（SPEC §5：世界只有一個時鐘）
local OBSERVE_S = 8         -- 停下來看一圈要多久（模擬秒）
local OBSERVE_FREE = 2      -- 連續觀察幾次以內不加時間
local OBSERVE_MAX_S = 40    -- 連續觀察最久停多久（模擬秒）
local REST_S = 1440         -- 歇一會＝兩個這麼久（模擬秒；24 分鐘），連續歇著每次再多一個【假設】
local RETRY_STEP_S = 10     -- 同一件做不成的事連做第三次起，每次多耗多久才知道結果（模擬秒）
local RETRY_MAX_S = 120     -- 上面那個最多耗多久（模擬秒）
local AT_ONCE = 0           -- 走到之後接著回報、接著做，不另外花時間（模擬秒）
local SWIM_STEP = 40        -- 朝遠處的島一次最多游幾公尺
local SHORE_NEAR = 30       -- 泡在水裡的人找岸，最遠找這麼遠（公尺；掃描範圍的上限）
local SHORE_MIN = 8         -- 再黑也摸得到這麼近的岸（公尺）

local CLIMB_M = island_actors.CLIMB_M -- 人爬得上去的落差（公尺）
local CLIFF_DROP_M = 3      -- 相鄰一步低下去超過這麼多算陡降（公尺）
local SLOPE_GENTLE_M = 3    -- 一次走路的距離內高低差超過這麼多才算坡（公尺）
local SLOPE_STEEP_M = 10    -- 超過這麼多算陡坡（公尺）
local PERSON_M = 1.7        -- 高度用「幾個人高」講
local SIGHT_WAIT_MAX_S = 5  -- 等引擎把身邊的東西放出來，最多等多久（真實秒；引擎預設 2 秒一輪）
local SIGHT_WAIT_STEP_S = 0.1 -- 多久再看一次放出來了沒（真實秒）
local CRATE_LOOK_M = 6      -- 走到貨箱這麼近才看得到裡面（公尺）
local CRATE_HERE_M = 10     -- 人在自己的貨箱這麼近，方位欄就講「就在旁邊」不給方向（公尺）
local CRATE_REACH_M = 16    -- 拿、放東西時，這麼近的貨箱會自己走過去（公尺；跟地上的東西一樣）
local CRATE_FETCH_M = 60     -- 貨箱在這麼近以內，指名要拿的東西附近沒有，就先走回貨箱邊再拿（公尺）
local GIVE_REACH_M = 2.5    -- 遞東西要走到對方這麼近（公尺）
local CRATE_STANDOFF = 1.4  -- 走到貨箱邊時停在離箱心多遠（公尺）
local KNOWN_WALK_MIN_GAIN = 5 -- 往認得的地方走，一段（25 m）至少要靠近這麼多才接著走（公尺）
local FISH_SEE_M = 25       -- 這麼近的魚群，下 fish 會自己走到水邊（公尺）
local GROUND_KINDS_MAX = 4  -- 「地勢」欄最多列幾種別的地面
local TERRAIN_MIN_RANGE = 6 -- 再黑也看得到腳邊這麼遠的地勢（公尺）
local SCAN_M = 40           -- 找地面時往上、往下最多看多遠（公尺）

-- (x,z) 這一柱是不是深水：水面下第二格還是水（沒過腰，人站不住）。y＝參考高度
local function deep_water(x, z, y)
	for yy = math.floor(y) + 6, math.floor(y) - 10, -1 do
		local def = core.registered_nodes[core.get_node({ x = x, y = yy, z = z }).name]
		if def and def.liquidtype and def.liquidtype ~= "none" then
			local below = core.registered_nodes[core.get_node({ x = x, y = yy - 1, z = z }).name]
			return below and below.liquidtype and below.liquidtype ~= "none" or false
		elseif def and def.walkable then
			return false
		end
	end
	return false
end
island_actors.deep_water = deep_water

-- 要走到 p 旁邊的人該站的位置：p 的這一側、離 p STANDOFF_M 的地方（水平方向）。
-- 直接走到水那一格會整個人踩進溪裡（深的溪就泡進去了）；火那一格會踩進火裡
local function beside(pos, p)
	local dx, dz = pos.x - p.x, pos.z - p.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d <= STANDOFF_M then
		return nil -- 水平上已經夠近（搆不到就是高低差太大）
	end
	return { x = p.x + dx / d * STANDOFF_M, y = pos.y, z = p.z + dz / d * STANDOFF_M }
end

-- 走到 p（kinds 的其中一格，zh＝「水」「火」）旁邊，到了搆得到才接著做 then_act。
-- 算不算「已經在旁邊」、到了算不算搆得到，跟快照的「就在旁邊」、喝水裝水煮飯用的是同一把尺
-- （island_actors.at_hand）。以前泡在海裡的人說去溪邊，一律回「已經在水邊了」（一局六次，溪在不遠處）
local function go_beside(st, pos, p, kinds, zh, then_act)
	-- 看得到、走不到搆得到的地方（岸比水面高太多）：照實講還差在哪裡，不說成「沒有水」
	local function cannot(from, walked)
		local hx, hz = p.x - from.x, p.z - from.z
		local where = math.sqrt(hx * hx + hz * hz) <= STANDOFF_M and (zh .. "在下面，太低了，搆不到")
			or (zh .. "在" .. dir_word(hx, hz) .. dist_word(vector.distance(from, p)) .. "，還搆不到")
		st.wake = (walked and "走到了，可是" or "") .. where
		st.act = { kind = "idle" }
	end
	if island_actors.at_hand(pos, kinds) then
		if then_act then
			st.act = then_act
		else
			st.wake = "已經在" .. zh .. "邊了"
			st.act = { kind = "idle" }
		end
		return
	end
	local spot = beside(pos, p)
	if not spot then
		cannot(pos, false)
		return
	end
	island_actors.walk_to(st, spot, { now = true, done = function(st2)
		local p2 = st2.obj:get_pos()
		if not p2 then
			return
		end
		if island_actors.at_hand(p2, kinds) then
			if then_act then
				st2.act = then_act
			else
				st2.wake = "到了"
			end
		else
			cannot(p2, true)
		end
	end })
end
island_actors.go_beside = go_beside


-- 是不是「地」：站得住、而且不是樹（樹和葉子不算地形）
local function is_ground(x, y, z)
	local def = core.registered_nodes[core.get_node({ x = x, y = y, z = z }).name]
	-- 竹叢、貨箱也不是地形（以前竹叢被講成「地勢陡升，爬不上去」、貨箱被當成一種地面）
	return def and def.walkable and not (def.groups.tree or def.groups.leaves
		or def.groups.bamboo or def.groups.crate) or false
end
-- (x,z) 這一柱的地面高度；從 near_y 附近找起（相鄰兩柱的高度通常差不多）。找不到回 nil
local function ground_y(x, z, near_y)
	local y = near_y + 3
	if is_ground(x, y, z) then -- 這裡已經埋在土石裡：往上找頂
		for up = 1, SCAN_M do
			if not is_ground(x, y + up, z) then
				return y + up - 1
			end
		end
		return y + SCAN_M
	end
	for down = 1, SCAN_M do
		if is_ground(x, y - down, z) then
			return y - down
		end
	end
	return nil
end

local function persons(m)
	local n = math.floor(m / PERSON_M + 0.5)
	return n <= 1 and "一個人" or (n >= SCAN_M / PERSON_M - 1) and "幾十個人" or (n .. " 個人")
end

local DIRS8 = { -- 跟 dir_word 同一套方位：北是 −z
	{ "北", 0, -1 }, { "北偏東", 1, -1 }, { "東", 1, 0 }, { "南偏東", 1, 1 },
	{ "南", 0, 1 }, { "南偏西", -1, 1 }, { "西", -1, 0 }, { "北偏西", -1, -1 },
}

-- 四周的地勢（SPEC §4.2「地勢」欄）：只講地形，不講該怎麼辦
-- range＝看得出地形的距離（公尺；白天＝走一段路的距離，暗的時候照 island_sight 縮短）
local function terrain(pos, range)
	local px, pz = math.floor(pos.x + 0.5), math.floor(pos.z + 0.5)
	local h0 = ground_y(px, pz, math.floor(pos.y) - 2)
	if not h0 then
		return nil
	end
	local function kind_at(x, y, z)
		local def = core.registered_nodes[core.get_node({ x = x, y = y, z = z }).name]
		return def and def.description ~= "" and def.description or nil
	end
	local underfoot = kind_at(px, h0, pz)
	local kinds, kind_list = {}, {} -- 別種地面：名稱 → { 距離, 方位 }
	local out, flat = {}, 0
	for _, dir in ipairs(DIRS8) do
		local len = math.sqrt(dir[2] * dir[2] + dir[3] * dir[3])
		local prev, text = h0, nil
		for d = 1, range do
			local x = math.floor(pos.x + dir[2] / len * d + 0.5)
			local z = math.floor(pos.z + dir[3] / len * d + 0.5)
			local h = ground_y(x, z, prev)
			if not h then
				break
			end
			local above = core.registered_nodes[core.get_node({ x = x, y = h + 2, z = z }).name]
			if above and above.liquidtype and above.liquidtype ~= "none" then
				text = dist_word(d) .. "是深水"
			elseif h - prev > CLIMB_M then
				text = dist_word(d) .. "，地勢陡升，約" .. persons(h - prev) .. "高，爬不上去"
			elseif prev - h > CLIFF_DROP_M then
				text = dist_word(d) .. "，地面陡降，落差約" .. persons(prev - h) .. "高"
			end
			if text then
				break
			end
			local kind = kind_at(x, h, z)
			if kind and kind ~= underfoot and (not kinds[kind] or d < kinds[kind][1]) then
				if not kinds[kind] then
					kind_list[#kind_list + 1] = kind
				end
				kinds[kind] = { d, dir[1], x, z }
			end
			prev = h
		end
		if not text then
			local dh = prev - h0
			if dh > SLOPE_STEEP_M then text = "陡上坡，走得過去"
			elseif dh > SLOPE_GENTLE_M then text = "緩緩上坡"
			elseif dh < -SLOPE_STEEP_M then text = "陡下坡，走得過去"
			elseif dh < -SLOPE_GENTLE_M then text = "緩緩下坡" end
		end
		if text then
			out[#out + 1] = dir[1] .. "：" .. text
		else
			flat = flat + 1
		end
	end
	if #out == 0 then
		out = { "四周都是平地" }
	elseif flat > 0 then
		out[#out + 1] = "其餘方向是平地"
	end
	-- 地面是什麼：腳下一句，別種地面由近到遠
	table.sort(kind_list, function(a, b) return kinds[a][1] < kinds[b][1] end)
	local ground = { underfoot and ("腳下是" .. underfoot) or nil }
	for i = 1, math.min(#kind_list, GROUND_KINDS_MAX) do
		local k = kinds[kind_list[i]]
		ground[#ground + 1] = kind_list[i] .. "在" .. k[2] .. dist_word(k[1])
	end
	for _, line in ipairs(out) do
		ground[#ground + 1] = line
	end
	-- 第二個回傳值：講到的每種地面在哪（走路說「沙地」「草地」時用）
	local where = {}
	for i = 1, math.min(#kind_list, GROUND_KINDS_MAX) do
		local k = kinds[kind_list[i]]
		where[kind_list[i]] = { x = k[3], z = k[4] }
	end
	return ground, where
end
island_actors.terrain = terrain

-- ------------------------------------------------------------------
-- 看不看得到（SPEC §4.2）：一律問 island_sight（island_core/sight.lua）。
-- 這裡只有三樣：這個世界怎麼查（光線、天氣、方塊、天然地形）、每種東西多大、掃描與快照的上限。
-- ------------------------------------------------------------------
local Sg = island_sight
local BODY = island_actors.BODY
local EYE_M = 1.5         -- 眼睛離腳多高（公尺）
local SEEN_MAX = 6        -- 「方位」欄最多講幾個「最後看到的人」
local ANIMAL_SEEN_MAX = 4 -- 「方位」欄最多講幾種「最後看到的動物」
local ANIMAL_SEEN_S = 86400 -- 看到動物之後多久就不再講牠在哪（模擬秒；一天）

-- 感知與找路之前先把身邊這個範圍從磁碟載進來（公尺）：沒有玩家在線時遠處的區塊不會自己載入
--（還沒生成過的地不會因此生成）。這是引擎的負擔上限，不是視力：更遠的東西靠登記表
--（人、火、構件）和 mapgen 的算式（地形）知道，不載入地圖
local SIGHT_LOAD = 64
function island_actors.load_sight(pos)
	core.load_area(vector.offset(pos, -SIGHT_LOAD, -24, -SIGHT_LOAD),
		vector.offset(pos, SIGHT_LOAD, 24, SIGHT_LOAD))
end

local SIGHT = {
	near_ray_m = 60,      -- 眼前這麼遠以內照實際的方塊看遮蔽（公尺；在 SIGHT_LOAD 裡面）
	lit_light = 9,        -- 夜裡那一格的光級（0–15）到這裡算被火光照亮
	cover_contrast = 0.1, -- 埋在草裡的東西跟背景的對比（0..1）【假設】
	-- 一樣一樣列出來的東西，各掃描身邊多大的範圍（公尺）。這是效能與快照長度的上限，不是視力；
	-- 範圍裡的每一樣還是要過 island_sight 才算看得到
	objects_m = 60, crate_m = 60, remains_m = 60, trees_m = 20, bushes_m = 14,
	parts_m = 10, water_m = 20, field_m = 14,
	site_min_m = 14,      -- 比這近的構件已經一個一個列了，不再講成「一處」（公尺）
	-- 大小（公尺）：沒有自己尺寸資料的東西
	node_m = 1,           -- 一格大的東西（貨箱、構件、灌叢、一格水、一步高的地形起伏）
	tree_m = 4,           -- 一棵樹（mapgen：幹高 4–6、樹冠寬 5）
	fruit_m = 0.2,        -- 樹上的果子（要看清楚它才分得出樹種、結了什麼）【假設】
	leaf_m = 0.3,         -- 灌叢的葉子（要看清楚它才叫得出是月桃還是黃藤）【假設】
	lying_h_m = 0.3,      -- 躺在地上的人有多高【假設】
	-- 快照長度
	seen_max = 24,        -- 「看到」欄最多幾句
	far_max = 6,          -- 其中「只看得出是哪一類／只知道有東西」的最多幾句（彙整之後）
	trees_max = 4, bushes_max = 2, parts_max = 6,
	land_cache_m = 8,     -- 人沒走超過這麼遠、光線天氣沒變，遠處的地形不重算（公尺）
}
island_actors.SIGHT = SIGHT
local PERSON_SIZE = math.sqrt(BODY.height * BODY.width)
local LYING_SIZE = math.sqrt(BODY.height * SIGHT.lying_h_m)
local REMAINS_LOOK_UP_M = 0.4 -- 看遺體看的是那一格中心上方這麼高的一點（公尺）

-- 現在看東西的條件：光線看引擎的時刻（天亮天黑是引擎的）、月相看世界時鐘的日子、雨看天氣
local function sight_cond()
	return Sg.conditions(core.get_timeofday() * 24, island_clock.day(),
		island_weather and island_weather.rain_rate() or 0)
end
island_actors.sight_cond = sight_cond

-- p 那一格擋不擋視線（island_sight.clear 的 env.block）
local function block_at(p)
	local name = core.get_node(vector.round(p)).name
	if name == "ignore" then
		return "unknown"
	end
	local def = core.registered_nodes[name]
	if not def or not def.walkable then
		return nil
	end
	return (def.groups.leaves or 0) > 0 and "leaves" or "solid"
end
local SIGHT_ENV = {
	near_m = SIGHT.near_ray_m,
	block = block_at,
	ground = function(x, z)
		return island_mapgen.ground(x, z)
	end,
}
local VAST_O = { vast = true }
local GLOW_O = { leaves_ok = true, no_forest = true } -- 火光、煙：枝葉有縫；遠處的樹不算（SPEC §4.2 已知限制）

-- 站在 tpos 的東西跟背景的對比：腳下的地面長著比它高的草＝埋在草裡（地面的 _cover_m，資料）
local function contrast_at(tpos, height_m)
	local def = core.registered_nodes[core.get_node(vector.round(vector.offset(tpos, 0, -0.6, 0))).name]
	local cover = def and def._cover_m
	return cover and height_m < cover and SIGHT.cover_contrast or 1
end

-- 站在 pos 看 tpos 那裡的東西 t（island_sight.level 的 t）。回傳 看得到的程度（0–3）、距離。
-- at＝視線看向哪一點（沒給＝tpos）；o＝遮蔽的選項（island_sight.clear 的 o）
local function look(pos, tpos, t, cond, at, o)
	local d = vector.distance(pos, tpos)
	if d < NEAR_M then
		return Sg.IDENTIFY, d -- 伸手搆得到的東西再黑也認得出來（摸得到；SPEC §4.2）
	end
	if cond.regime == "night" and not t.glow then
		local light = core.get_node_light(vector.round(vector.offset(tpos, 0, 0.5, 0)))
		t.lit = light ~= nil and light >= SIGHT.lit_light
	end
	local lvl = Sg.level(t, d, cond)
	if lvl > Sg.NONE and not Sg.clear(vector.offset(pos, 0, EYE_M, 0), at or tpos, SIGHT_ENV, o) then
		lvl = Sg.NONE
	end
	return lvl, d
end

-- 不會被擋住的東西（樹、灌叢自己就是擋別人的）：只看大小與距離；伸手搆得到的一樣認得出來
local function level_of(t, d, cond)
	return d < NEAR_M and Sg.IDENTIFY or Sg.level(t, d, cond)
end

-- 某一級最遠看多遠，夾在 lo..hi 之間（掃描範圍用）
local function range_within(t, level, cond, lo, hi)
	return math.max(lo, math.min(hi, math.floor(Sg.range(t, level, cond))))
end

-- st 看 other（站在 op）看得到什麼程度。認出來之後只要一直看得出是個人，就還知道那是誰
--（看著他走遠的人不會走到一半變成「一個人」）；st.tracked 由快照更新
local function person_seen(st, pos, other, op, cond)
	local moving = other.act.kind == "walk" or other.act.kind == "hunt"
	local lvl, d = look(pos, op, { size = PERSON_SIZE, detail = BODY.face, moving = moving }, cond,
		vector.offset(op, 0, EYE_M, 0))
	if lvl == Sg.RECOGNIZE and st.tracked and st.tracked[other.id] then
		lvl = Sg.IDENTIFY
	end
	return lvl, d
end
-- 認不認得出是他（走向人、說話、給東西用）
local function sees_person(st, pos, other, op, cond)
	return person_seen(st, pos, other, op, cond) >= Sg.IDENTIFY
end

-- 「看到」欄的遠近詞：25 公尺內跟 dist_word 同一套，再遠用步數的量級
local function sight_dist(d)
	if d < 25 then return dist_word(d)
	elseif d < 80 then return "幾十步外"
	elseif d < 200 then return "一兩百步外"
	else return "很遠的地方" end
end

-- 看火（SPEC §4.2 火光與煙）。距離、高度的單位都是公尺
local FIRE_SIGHT = {
	flame_m = 0.5,            -- 火焰的大小【假設：一根柴的營火，火焰約半公尺】
	flame_day_contrast = 0.1, -- 白天火焰跟背景的對比（夜裡＝1）【假設：大太陽下火焰很淡】
	-- 夜裡火光看多遠：一根蠟燭的肉眼極限約 2.6 km（Krisciunas & Carona 2015, arXiv:1507.06270），
	-- 營火比蠟燭亮得多，拿它當下限——比島的直徑（1 km）長，所以夜裡擋得住火光的只有山、樹、牆
	glow_night_m = 2600,
	glow_twilight_m = 500, -- 晨昏火光看多遠【假設：天還沒全黑，火光沒那麼顯眼；取島的半徑】
	-- 白天、晨昏煙看多遠【假設：查不到小營火的數字。四分之一英畝（約 1,000 m²）火場的煙，
	-- 瞭望員平均 7–13 km 看得到（Byram & Jemison 1948, USDA Tech. Bull. 954）；
	-- 照煙柱寬度∝火場邊長縮到 1 m² 的營火（約 1/30），得 230–430 m，取 300】
	smoke_m = 300,
	flame_up_m = 1,        -- 火光在火堆上方多高
	smoke_up_m = 15,       -- 煙升到多高還看得出是一道煙【假設：約兩棵樹高；島上的樹頂離地 8 m】
	fire_end_m = 16,       -- 火那一頭有沒有牆、樹擋著：照實際的方塊看這麼長一段
	far_m = 200,           -- 這以上只講「很遠的地方」
	seen_s = 86400,        -- 看過的火過多久就不再講它在哪（模擬秒；一堆火只燒半天）
	forget_m = 6,          -- 走到看過火的地方這麼近、卻沒看到火，就不再記得那裡有火
	standoff_m = 1.5,      -- 走向火時停在離火多遠
}
island_actors.FIRE_SIGHT = FIRE_SIGHT
local FAR_FIRE_ZH = { -- 遠處看到的是什麼：叫法、「看到」欄的句尾
	glow = { "火光", "有火光" },
	smoke = { "煙", "有一道煙" },
}

-- 兩點之間照實際的方塊有沒有實心的東西擋著（樹幹、竹、牆、土石）。樹葉不算：
-- 枝葉有縫，火光和煙從縫裡看得到（雨和風的遮蔽也不算樹葉，SPEC §3.3）
local function blocks_clear(a, b)
	local d = vector.distance(a, b)
	local dir = vector.direction(a, b)
	for s = 0, d, Sg.C.ray_step_m do
		if block_at(vector.add(a, vector.multiply(dir, s))) == "solid" then
			return false
		end
	end
	return true
end

-- 從 eye 看不看得到遠處的火光或煙（target）。眼前照實際的方塊、再遠照天然地形（island_sight.clear）；
-- far_end＝火那一頭也照實際的方塊算（屋裡的火，光透不出牆）
local function far_clear(eye, target, far_end)
	if not Sg.clear(eye, target, SIGHT_ENV, GLOW_O) then
		return false
	end
	local d = vector.distance(eye, target)
	if far_end and d > SIGHT.near_ray_m then
		local dir = vector.direction(eye, target)
		local back = vector.subtract(target,
			vector.multiply(dir, math.min(FIRE_SIGHT.fire_end_m, d - SIGHT.near_ray_m)))
		local minp, maxp = vector.sort(target, back)
		core.load_area(minp, maxp)
		return blocks_clear(target, back)
	end
	return true
end

-- 站在 pos 看得到哪些火：near＝看得出是一堆火的（最近那一堆）{ pos, d }；
-- far＝其餘的，每堆 { pos, d, kind }，kind＝glow（火光）或 smoke（煙）。near_only＝只問看得出是火的那一堆
local function fires_in_view(pos, cond, near_only)
	local C = FIRE_SIGHT
	local glow_m = cond.regime == "night" and C.glow_night_m or cond.regime == "twilight" and C.glow_twilight_m or 0
	-- 煙要有天光才看得到；下雨、風大就散了（FM 21-76 第 19 章）
	local smoke_m = cond.regime ~= "night" and not (island_weather and (island_weather.rain_rate() > 0
		or island_weather.wind() >= island_weather.STRONG_WIND_MS)) and C.smoke_m or 0
	local eye = vector.offset(pos, 0, EYE_M, 0)
	local near, far = nil, {}
	for _, f in ipairs(island_core.fires.list()) do
		local d = vector.distance(pos, f)
		-- 火焰本身：自己會發光的東西，越暗越看得清楚（白天對比低）
		local flame = { size = C.flame_m, glow = true, day_contrast = C.flame_day_contrast }
		if Sg.level(flame, d, cond) >= Sg.RECOGNIZE and (d < NEAR_M or Sg.clear(eye, f, SIGHT_ENV, GLOW_O)) then
			if not near or d < near.d then
				near = { pos = f, d = d }
			end
		elseif near_only then
			-- 遠處的不問
		elseif d <= glow_m and far_clear(eye, vector.offset(f, 0, C.flame_up_m, 0), true) then
			far[#far + 1] = { pos = f, d = d, kind = "glow" }
		elseif d <= smoke_m and far_clear(eye, vector.offset(f, 0, C.smoke_up_m, 0), false) then
			far[#far + 1] = { pos = f, d = d, kind = "smoke" }
		end
	end
	table.sort(far, function(a, b)
		return a.d < b.d
	end)
	return near, far
end

-- 看得出是一堆火的那一堆（最近的；沒有＝nil）。快照的「有一堆火在…」和煮飯、烤東西「先走到火邊」共用，
-- 都查火的登記表（island_core.fires），不各找各的
function island_actors.fire_seen(pos)
	local near = fires_in_view(pos, sight_cond(), true)
	return near and near.pos
end

-- 遠處的地形大目標（SPEC §4.2 遠處的地形）：山頂、湖、海、沙灘、樹林、溪。
-- 在哪、多大由 mapgen 的算式給（island_mapgen.landmarks），不載入地圖；看不看得到照樣問 island_sight。
-- 回傳看得到的那幾個 { key, x, y, z, dist }。人沒走遠、光線天氣沒變就用上次算的
local LANDMARK_ZH = { peak = "山頂", lake = "湖", sea = "大海", beach = "沙灘", forest = "一片樹林", stream = "流水" }
local function landmarks_seen(st, pos, cond)
	local key = cond.regime .. "|" .. math.floor(cond.acuity)
		.. "|" .. (cond.vis_m == math.huge and 0 or math.floor(cond.vis_m / 100))
	local c = st.land_cache
	if c and c.key == key and c.fn == island_mapgen.landmarks and vector.distance(c, pos) < SIGHT.land_cache_m then
		return c.list
	end
	local eye = vector.offset(pos, 0, EYE_M, 0)
	local list = {}
	for _, lm in ipairs(island_mapgen.landmarks(pos.x, pos.z)) do
		if Sg.level({ size = lm.size }, vector.distance(pos, lm), cond) >= Sg.RECOGNIZE then
			local o = lm.vast and VAST_O or nil
			local ok = Sg.clear(eye, lm, SIGHT_ENV, o)
			for _, p in ipairs(not ok and lm.also or {}) do
				ok = ok or Sg.clear(eye, p, SIGHT_ENV, o)
			end
			if ok then
				list[#list + 1] = lm
			end
		end
	end
	st.land_cache = { x = pos.x, y = pos.y, z = pos.z, key = key, list = list, fn = island_mapgen.landmarks }
	return list
end

-- 泡在海裡的人看不看得到島：海上沒有東西擋著，只看山那麼大的東西在這個距離、這種光線下看不看得出來
local function island_seen(pos, cond)
	for _, lm in ipairs(island_mapgen.landmarks(pos.x, pos.z)) do
		if lm.key == "peak" then
			return Sg.level({ size = lm.size }, vector.distance(pos, lm), cond) >= Sg.RECOGNIZE
		end
	end
	return false
end

-- 夜裡有沒有月光（「時刻」欄；只講看得到的現象）
local function moon_phrase(cond)
	if cond.regime ~= "night" then
		return ""
	end
	return cond.moon >= 0.5 and "，月光很亮" or cond.moon >= 0.05 and "，有月光" or "，沒有月光，很黑"
end

-- 身邊的東西引擎放出來了沒。地上的東西（引擎存的實體）只有在「啟用中」的區塊才存在；
-- 剛鎖住的區塊要等引擎下一輪（active_block_mgmt_interval，預設 2 真實秒）才算啟用。
-- 人走得比這個快的時候（1 倍速＝每真實秒 187 公尺），一到就看會漏掉地上的東西，所以先等。
-- 等不到（鎖定失敗之類）就照看，不讓人永遠站著。
function island_actors.sight_ready(st)
	local _, pos = island_actors.body(st)
	if not pos then
		return false
	end
	island_core.keep_loaded(st, pos)
	local ready = true
	for dx = -1, 1 do
		for dz = -1, 1 do
			if not core.compare_block_status(vector.offset(pos, dx * 16, 0, dz * 16), "active") then
				ready = false
			end
		end
	end
	local now = core.get_us_time()
	st.sight_wait = not ready and (st.sight_wait or now) or nil
	return ready or now - st.sight_wait > SIGHT_WAIT_MAX_S * 1e6
end

-- 一路走下去時鎖住的整條路放掉
function island_actors.far_release(st)
	for _, holder in ipairs(st.far_hold or {}) do
		island_core.release_loaded(holder)
	end
	st.far_hold = nil
end

-- 回傳快照；身體暫時不在而且放不回去（SPEC §7）＝回傳 nil, 原因，呼叫端稍後再問
function island_actors.snapshot(st)
	local _, pos = island_actors.body(st)
	if not pos then
		return nil, "身體暫時不在"
	end
	island_actors.load_sight(pos)
	local seen = {} -- 每筆 { 距離, 文字, 優先（可省） }
	-- 看得到、但只看得出是哪一類（或只知道那裡有東西）的：同方位、同遠近的併成一句（island_sight.group）
	local far = {}
	local in_view = {}
	-- 眼前值得停下來看的東西（鍵 → 叫法）：一路走下去時拿來比「有沒有新東西」（SPEC §4.3 移動）
	local sight = {}
	local cond = sight_cond()
	local function where_of(p, d)
		return dir_word(p.x - pos.x, p.z - pos.z) .. "，" .. sight_dist(d)
	end
	-- 只察覺到的：講得出的只有「那裡有東西」、在不在動
	local function far_thing(p, d, moving)
		if moving then
			sight["moving_far"] = "遠處在動的東西"
		end
		far[#far + 1] = { d = d, noun = "有東西", where = where_of(p, d), tail = moving and "在動" or nil,
			pri = moving and Sg.PRI_MOVING or Sg.PRI_FAR }
	end

	-- 人（其他角色；玩家＝觀察者，一律不可見）
	local tracked = {}
	for _, other in pairs(island_actors.all()) do
		local op = other.id ~= st.id and island_actors.pos_of(other)
		if op then
			local lvl, d = person_seen(st, pos, other, op, cond)
			-- 走路的人看得出往哪邊走
			local going = other.act.kind == "walk" and other.act.target
				and vector.distance(op, other.act.target) > 2
				and dir_word(other.act.target.x - op.x, other.act.target.z - op.z) or nil
			if lvl >= Sg.IDENTIFY then
				local who = st.known[other.id] or "一個陌生人"
				tracked[other.id] = true
				in_view[other.id] = true
				sight["p:" .. other.id] = who
				if st.known[other.id] then
					-- 親眼看到的最後位置（SPEC §4.2 最後看到的人）
					st.seen = st.seen or {}
					st.seen[other.id] = { x = op.x, y = op.y, z = op.z, going = going, t = island_clock.now(),
						looks = other.body and island_body.looks(other.body) }
				end
				local doing = ({
					idle = "站著", sleep = "躺著睡覺", walk = "正在走路", work = other.act.zh,
					chop = "正在砍樹", pickup = "在撿東西", busy = "在忙著做事",
					rest = "坐著休息", observe = "在張望",
				})[other.act.kind] or "站著"
				if going then
					doing = "正往" .. going .. "走"
				end
				if other.act.thinking then
					doing = "站著" -- 思考中的人，外觀就是站著
				elseif other.act.pose == "rest" then
					doing = "坐著休息"
				elseif other.act.pose == "observe" then
					doing = "在張望"
				end
				local looks = other.body and island_body.looks(other.body)
				seen[#seen + 1] = { d, who .. "（" .. dir_word(op.x - pos.x, op.z - pos.z)
					.. "，" .. sight_dist(d) .. "）" .. doing .. (looks and ("，看起來" .. looks) or ""), Sg.PRI_PERSON }
			elseif lvl == Sg.RECOGNIZE then
				-- 看得出是個人、看不出是誰（認識的人也一樣）；往哪邊走看得出來，樣子看不出來
				sight["person_far"] = "遠處的人"
				far[#far + 1] = { d = d, noun = "人", unit = "個", where = where_of(op, d),
					tail = going and ("正往" .. going .. "走") or nil, pri = Sg.PRI_PERSON }
			elseif lvl == Sg.DETECT then
				far_thing(op, d, going ~= nil)
			end
		end
	end
	st.tracked = tracked

	-- 遺體（SPEC §4.2 遺體）：大小照躺著的人算；認不認得出是誰看認識關係與遺體的階段
	local remains_in_view = {}
	for _, r in ipairs(island_remains.near(pos, SIGHT.remains_m)) do
		local rec = r.rec
		local lvl, d = Sg.NONE, 0
		if rec.id ~= st.id and not island_remains.under_water(r.pos) then
			-- 看的是遺體的上面（它躺在那一格的底部；看格子中心的話，淺坑的邊會把它擋住）
			lvl, d = look(pos, r.pos, { size = LYING_SIZE, detail = BODY.face,
				contrast = contrast_at(r.pos, SIGHT.lying_h_m) }, cond, vector.offset(r.pos, 0, REMAINS_LOOK_UP_M, 0))
		end
		if lvl >= Sg.IDENTIFY then
			local identified = st.dead_seen and st.dead_seen[rec.id] ~= nil
			local name, note, recognized = island_remains.describe(rec, r.stage, st.known[rec.id], identified)
			if recognized then
				remains_in_view[rec.id] = true
				if not identified then
					-- 第一次認出來：記住這件事；他不再是「最後在哪裡看到」的活人
					island_actors.remember(st, "看到了" .. name)
				end
				st.dead_seen = st.dead_seen or {}
				st.dead_seen[rec.id] = { x = r.pos.x, y = r.pos.y, z = r.pos.z }
				if st.seen then
					st.seen[rec.id] = nil
				end
			end
			sight["remains:" .. rec.id] = name
			seen[#seen + 1] = { d, name .. "（" .. dir_word(r.pos.x - pos.x, r.pos.z - pos.z)
				.. "，" .. sight_dist(d) .. "）" .. (note and ("，" .. note) or "") }
		elseif lvl == Sg.RECOGNIZE then
			-- 看得出地上躺著一個人；是死是活、是誰，這個距離看不出來
			sight["lying_far"] = "遠處躺在地上的人"
			far[#far + 1] = { d = d, noun = "躺在地上的人", unit = "個", where = where_of(r.pos, d), pri = Sg.PRI_PERSON }
		elseif lvl == Sg.DETECT then
			far_thing(r.pos, d, false)
		end
	end

	-- 看在眼裡、拿在身上的東西，通則各附一句（SPEC §0 常識、附錄 G）
	local gkeys = {}
	for _, it in ipairs(st.held) do
		gkeys[#gkeys + 1] = it.name
	end

	-- 樹（最近幾棵，含座標代號供指認）。看得出是樹就列；樹種、結了什麼要看得清楚果葉才講
	local listed = 0
	for _, p in ipairs(tree_bases_near(pos, SIGHT.trees_m)) do
		if listed >= SIGHT.trees_max then
			break
		end
		local d = vector.distance(pos, p)
		local lvl = level_of({ size = SIGHT.tree_m, detail = SIGHT.fruit_m }, d, cond)
		if lvl >= Sg.RECOGNIZE then
			listed = listed + 1
			local kind
			if core.get_node(p).name == "island_nodes:bamboo" then
				kind = "一叢竹子"
				gkeys[#gkeys + 1] = "bamboo"
			elseif lvl >= Sg.IDENTIFY then
				local _, sp_id = island_items.tree_species(p)
				kind = island_actors.tree_text(p)
				gkeys[#gkeys + 1] = "tree"
				gkeys[#gkeys + 1] = "tree:" .. sp_id
			else
				kind = "一棵樹"
				gkeys[#gkeys + 1] = "tree"
			end
			seen[#seen + 1] = { d, string.format("樹#%d,%d：%s，在%s%s",
				p.x, p.z, kind, dir_word(p.x - pos.x, p.z - pos.z), sight_dist(d)) }
		end
	end

	-- 叫得出名字的灌叢（月桃、黃藤）：最近兩叢；要看得清楚葉子才叫得出名字
	listed = 0
	for _, b in ipairs(island_actors.named_bushes(pos, SIGHT.bushes_m)) do
		if listed >= SIGHT.bushes_max then
			break
		end
		local d = vector.distance(pos, b.pos)
		if level_of({ size = SIGHT.node_m, detail = SIGHT.leaf_m }, d, cond) >= Sg.IDENTIFY then
			listed = listed + 1
			gkeys[#gkeys + 1] = "bush:" .. b.zh
			seen[#seen + 1] = { d, "一叢" .. b.zh .. "（" .. dir_word(b.pos.x - pos.x, b.pos.z - pos.z) .. "，" .. sight_dist(d) .. "）" }
		end
	end

	-- 動物與地上的東西（引擎的實體；只有載著的區塊裡才有）
	for _, o in ipairs(core.get_objects_inside_radius(pos, SIGHT.objects_m)) do
		local le = o:get_luaentity()
		local op = le and o:get_pos()
		local sp = op and le._sp and island_animals and island_animals.SPECIES[le._sp]
		if sp then
			-- 動物（外觀級：角色看到的是「一隻鹿」，不是物種資料）。大小＝牠的碰撞箱（資料）
			local box = sp.cbox
			local tall = box[5] - box[2]
			local vel = island_animals.heading(le) -- 牠正往哪邊動（沒在動＝nil）
			local lvl, d = look(pos, op, { size = Sg.size_of_box(box), moving = vel ~= nil,
				contrast = contrast_at(op, tall) }, cond, vector.offset(op, 0, tall / 2, 0))
			if lvl >= Sg.IDENTIFY then
				local what = island_animals.describe(le)
				gkeys[#gkeys + 1] = "animal:" .. le._sp
				sight["animal:" .. le._sp] = what
				st.seen_animals = st.seen_animals or {}
				st.seen_animals[le._sp] = { x = op.x, y = op.y, z = op.z, t = island_clock.now(),
					zh = sp.zh, going = vel and dir_word(vel.x, vel.z) or nil }
				seen[#seen + 1] = { d, what .. "（" .. dir_word(op.x - pos.x, op.z - pos.z)
					.. sight_dist(d) .. "）" .. (vel and "在動" or "停著不動"), vel and Sg.PRI_MOVING or nil }
			elseif lvl == Sg.RECOGNIZE then
				-- 看得出是一隻動物，看不出是哪一種
				sight["animal_far"] = "遠處的動物"
				far[#far + 1] = { d = d, noun = "動物", unit = "隻", where = where_of(op, d),
					tail = vel and "在動" or nil, pri = Sg.PRI_MOVING }
			elseif lvl == Sg.DETECT then
				far_thing(op, d, vel ~= nil)
			end
		elseif op and le.name == "__builtin:item" and le.itemstring ~= "" then
			-- 地上的東西。大小照那一堆的重量算（island_sight.size_of_kg）：成堆的遠遠看得到，零散的要走近
			local iname, cnt, used = island_items.parse_stack(le.itemstring)
			if iname then
				local size = Sg.size_of_kg((island_items.kg(iname) or 0) * cnt)
				local lvl, d = look(pos, op, { size = size, contrast = contrast_at(op, size) }, cond)
				if lvl >= Sg.IDENTIFY then
					gkeys[#gkeys + 1] = iname
					sight[iname] = "地上的" .. island_actors.item_zh(iname)
					seen[#seen + 1] = { d, "地上有" .. island_items.label(iname, used)
						.. (cnt > 1 and ("×" .. cnt) or "")
						.. "（" .. dir_word(op.x - pos.x, op.z - pos.z) .. sight_dist(d) .. "）" }
				elseif lvl >= Sg.DETECT then
					far_thing(op, d, false)
				end
			end
		end
	end

	-- 貨箱（一格大的東西；走近才看得到裡面）
	local crate_inside
	local cpos, cd = island_crate.near(pos, SIGHT.crate_m)
	if cpos and look(pos, cpos, { size = SIGHT.node_m }, cond) >= Sg.RECOGNIZE then
		gkeys[#gkeys + 1] = "crate"
		sight["crate"] = "貨箱"
		seen[#seen + 1] = { cd, "一個貨箱（" .. dir_word(cpos.x - pos.x, cpos.z - pos.z) .. "，" .. sight_dist(cd) .. "）" }
		if cd <= CRATE_LOOK_M then
			local inside = island_crate.contents(cpos)
			for _, it in ipairs(inside) do
				gkeys[#gkeys + 1] = it.name
			end
			crate_inside = island_items.list_zh(inside, true)
			if #crate_inside == 0 then
				crate_inside[1] = "（空的）"
			end
		end
	end

	-- 一格大的東西（田、構件、水）現在看得出來的距離，各自夾在掃描範圍裡
	local node_t = { size = SIGHT.node_m }
	-- 田（整好的地、作物長到哪了）
	if island_farm then
		for _, f in ipairs(island_farm.look(pos, range_within(node_t, Sg.RECOGNIZE, cond, NEAR_M, SIGHT.field_m))) do
			gkeys[#gkeys + 1] = "field"
			sight["field"] = "田"
			seen[#seen + 1] = { f[1], f[3] .. "，" .. dir_word(f[2].x - pos.x, f[2].z - pos.z)
				.. dist_word(f[1]) .. "）" }
		end
	end

	-- 人造構件（看得見誰蓋了什麼）：身邊的由近到遠一個一個列；太多就只講最近的幾個＋總數
	--（原本照搜尋順序取前 6 個，東西兩面牆永遠排不進去）
	local pr = range_within(node_t, Sg.RECOGNIZE, cond, NEAR_M, SIGHT.parts_m)
	local parts = core.find_nodes_in_area(
		vector.offset(pos, -pr, -3, -pr), vector.offset(pos, pr, 5, pr),
		{ "group:buildpart" })
	table.sort(parts, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	for i = 1, math.min(SIGHT.parts_max, #parts) do
		local p = parts[i]
		local d = vector.distance(pos, p)
		local ndef = core.registered_nodes[core.get_node(p).name]
		gkeys[#gkeys + 1] = "shelter"
		sight["shelter"] = "搭起來的構件"
		-- 量詞、現在的樣子（開著／關著、燒著火）寫在方塊定義裡（_measure、_state_zh）
		seen[#seen + 1] = { d, "一" .. (ndef._measure or "面")
			.. ndef.description .. "（" .. dir_word(p.x - pos.x, p.z - pos.z) .. sight_dist(d)
			.. ((p.y - pos.y) >= 1.5 and "，高過頭頂" or "")
			.. (ndef._state_zh and ("，" .. ndef._state_zh) or "")
			.. ((ndef._rain_days and island_weather and island_weather.wall_hits(p) > 0)
				and "，被雨沖得坑坑洞洞" or "") .. "）" }
	end
	if #parts > SIGHT.parts_max then
		seen[#seen + 1] = { pr, "附近還有另外 " .. (#parts - SIGHT.parts_max) .. " 個搭起來的構件" }
	end
	-- 遠處搭起來的東西：查構件的登記表（island_core.structures），一處算一個目標，大小＝√構件數。
	-- 視線看到那一處的邊上為止（牆本身不算擋住自己）
	local site_o = { end_gap = island_core.structures.CELL_M / 2 }
	for _, site in ipairs(island_core.structures.sites()) do
		if vector.distance(pos, site) > SIGHT.site_min_m then
			local lvl, d = look(pos, site, { size = math.sqrt(site.n) * SIGHT.node_m }, cond, nil, site_o)
			if lvl >= Sg.RECOGNIZE then
				sight["site_far"] = "遠處搭起來的構件"
				far[#far + 1] = { d = d, noun = "搭起來的構件", unit = "處", where = where_of(site, d) }
			elseif lvl == Sg.DETECT then
				far_thing(site, d, false)
			end
		end
	end

	-- 身邊的水：一格一格找（「就在旁邊」要跟 island_actors.at_hand 對得上）；更遠的溪與海在「遠處」欄
	-- 上下看的範圍至少跟「伸手搆得到」一樣大
	local wr, wdy = range_within(node_t, Sg.RECOGNIZE, cond, NEAR_M + 1, SIGHT.water_m), math.max(3, NEAR_M)
	local fw = island_actors.water_near(pos, wr, island_actors.FRESH, wdy)
	if fw then
		local d = vector.distance(pos, fw)
		gkeys[#gkeys + 1] = "stream"
		sight["stream"] = "流水"
		st.stream = fw -- 看過流水的地方：離開視線後還認得路（SPEC §4.3 移動）
		seen[#seen + 1] = { d, dir_word(fw.x - pos.x, fw.z - pos.z) .. sight_dist(d) .. "有流水" }
	end
	-- 井（挖到一半的也看得到，挖多深了用「幾個人深」講）
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -wr, -3, -wr), vector.offset(pos, wr, 3, wr),
		{ "group:well_water", "group:well_pit" })) do
		local ndef = core.registered_nodes[core.get_node(p).name]
		local d = vector.distance(pos, p)
		local deep = ""
		if ndef._well then
			local m = core.get_meta(p):get_float("dug_min") / 60 / ndef._well.hours_per_m
			deep = m < 1 and "，才剛開挖" or ("，約" .. persons(m) .. "深")
		end
		gkeys[#gkeys + 1] = "well"
		seen[#seen + 1] = { d, "一口" .. ndef.description .. "（" .. dir_word(p.x - pos.x, p.z - pos.z)
			.. sight_dist(d) .. deep .. "）" }
	end
	local sw = island_actors.water_near(pos, wr, island_actors.SEAW, wdy)
	if sw then
		local d = vector.distance(pos, sw)
		gkeys[#gkeys + 1] = "sea"
		sight["sea"] = "大海"
		seen[#seen + 1] = { d, dir_word(sw.x - pos.x, sw.z - pos.z) .. sight_dist(d) .. "是大海" }
	end
	-- 遠處的地形（SPEC §4.2）：一種一句。身邊已經講過的流水、大海不重複。
	-- 不算「一路走下去時看到的新東西」：山和海一直都在，不該讓人走一段就停一次
	local land_txt = {}
	local stream_in_view = fw ~= nil
	for _, lm in ipairs(landmarks_seen(st, pos, cond)) do
		local skip = (lm.key == "stream" and fw) or (lm.key == "sea" and sw)
		if lm.key == "stream" and not fw then
			-- 遠遠看到的溪也是「看過流水的地方」：之後說去溪邊走得到（SPEC §4.3 移動）
			st.stream = { x = lm.x, y = lm.y, z = lm.z }
			stream_in_view = true
		end
		if not skip then
			local d = lm.dist and math.max(0, lm.dist) or vector.distance(pos, lm)
			land_txt[#land_txt + 1] = LANDMARK_ZH[lm.key] .. "在" .. dir_word(lm.x - pos.x, lm.z - pos.z)
				.. "，" .. sight_dist(d)
		end
	end
	-- 火：看得出是火的是「一堆火」；其餘的夜裡是火光、白天是煙（同一個方位、同樣遠近的併成一句）
	local fire_near, fires_far = fires_in_view(pos, cond)
	local fire_now = fire_near or fires_far[1] -- 這一輪看到的火裡最近的那一堆
	if fire_near then
		local fire, d = fire_near.pos, fire_near.d
		sight["fire"] = "火"
		seen[#seen + 1] = { d, "有一堆火在" .. dir_word(fire.x - pos.x, fire.z - pos.z) .. sight_dist(d) }
	end
	local said = {}
	for _, f in ipairs(fires_far) do
		local zh = FAR_FIRE_ZH[f.kind]
		local line = dir_word(f.pos.x - pos.x, f.pos.z - pos.z)
			.. (f.d < FIRE_SIGHT.far_m and far_word(f.d) or "很遠的地方") .. zh[2]
		sight[f.kind] = zh[1]
		if not said[line] then
			said[line] = true
			seen[#seen + 1] = { f.d, line }
		end
	end
	if fire_now then
		gkeys[#gkeys + 1] = "fire"
		-- 最後看到火的地方（SPEC §4.2）：離開視線後方位欄還講得出來
		st.fire_seen = { x = fire_now.pos.x, y = fire_now.pos.y, z = fire_now.pos.z, t = island_clock.now(),
			zh = fire_now.kind and FAR_FIRE_ZH[fire_now.kind][1] or "火" }
	end
	-- 方位欄：認得的地方各在哪一邊
	local places = {}
	if st.crate then
		places[1] = vector.distance(pos, st.crate) < CRATE_HERE_M and "我們的貨箱就在旁邊"
			or ("我們的貨箱在" .. dir_word(st.crate.x - pos.x, st.crate.z - pos.z)
				.. "，" .. far_word(vector.distance(pos, st.crate)))
	elseif st.origin then
		places[1] = "上岸的地方在" .. dir_word(st.origin.x - pos.x, st.origin.z - pos.z)
			.. far_word(vector.distance(pos, st.origin))
	end
	-- 流水還看得到的時候「看到」欄已經有了，這裡只講看不到之後
	if st.stream and not stream_in_view then
		places[#places + 1] = "看過流水的地方在" .. dir_word(st.stream.x - pos.x, st.stream.z - pos.z)
			.. "，" .. far_word(vector.distance(pos, st.stream))
	end
	-- 最後看到的人：認得、現在不在視線裡的，講他親眼看到的最後位置
	local gone = {}
	for id, rec in pairs(st.seen or {}) do
		if not in_view[id] and st.known[id] and not (st.dead_seen and st.dead_seen[id]) then
			gone[#gone + 1] = { id = id, rec = rec }
		end
	end
	table.sort(gone, function(a, b)
		return (a.rec.t or 0) > (b.rec.t or 0)
	end)
	for i = 1, math.min(SEEN_MAX, #gone) do
		local rec = gone[i].rec
		local d = vector.distance(pos, rec)
		places[#places + 1] = "最後看到" .. st.known[gone[i].id] .. "是在"
			.. (d < 6 and "這附近" or (dir_word(rec.x - pos.x, rec.z - pos.z) .. "，" .. far_word(d)))
			.. (rec.going and ("，那時他正往" .. rec.going .. "走") or "")
			.. (rec.looks and ("，那時他看起來" .. rec.looks) or "")
	end
	-- 看過的遺體（認得出是誰的）：現在不在視線裡的，講它在哪
	local bodies = {}
	for id, rec in pairs(st.dead_seen or {}) do
		if not remains_in_view[id] and st.known[id] then
			bodies[#bodies + 1] = { vector.distance(pos, rec), st.known[id] .. "的遺體在"
				.. (vector.distance(pos, rec) < 6 and "這附近"
					or (dir_word(rec.x - pos.x, rec.z - pos.z) .. "，" .. far_word(vector.distance(pos, rec)))) }
		end
	end
	table.sort(bodies, function(a, b)
		return a[1] < b[1]
	end)
	for i = 1, math.min(SEEN_MAX, #bodies) do
		places[#places + 1] = bodies[i][2]
	end
	-- 最後看到的動物：一種記最近那一次，過了一天就不講了
	local beasts = {}
	for sp, rec in pairs(st.seen_animals or {}) do
		if island_clock.now() - rec.t > ANIMAL_SEEN_S then
			st.seen_animals[sp] = nil
		elseif not sight["animal:" .. sp] then
			beasts[#beasts + 1] = rec
		end
	end
	table.sort(beasts, function(a, b)
		return a.t > b.t
	end)
	for i = 1, math.min(ANIMAL_SEEN_MAX, #beasts) do
		local rec = beasts[i]
		local d = vector.distance(pos, rec)
		places[#places + 1] = "最後看到" .. rec.zh .. "是在"
			.. (d < 6 and "這附近" or (dir_word(rec.x - pos.x, rec.z - pos.z) .. "，" .. far_word(d)))
			.. (rec.going and ("，那時牠往" .. rec.going .. "跑") or "")
	end
	-- 最後看到的火：現在看不到任何火才講。過了一天、或人已經走到那裡卻沒有火，就不再記得
	local fs = st.fire_seen
	if fs and not fire_now then
		local d = vector.distance(pos, fs)
		if island_clock.now() - fs.t > FIRE_SIGHT.seen_s or d < FIRE_SIGHT.forget_m then
			st.fire_seen = nil
		else
			places[#places + 1] = "最後看到" .. fs.zh .. "是在" .. dir_word(fs.x - pos.x, fs.z - pos.z)
				.. "，" .. far_word(d)
		end
	end
	if #places == 0 then
		places = nil
	end

	-- 人泡在水裡時，最要緊的是岸在哪（只看得到「旁邊是大海」會往外海游——陳石事件二）
	if st.in_water then
		local land = island_actors.shore_near(pos, range_within(node_t, Sg.RECOGNIZE, cond, SHORE_MIN, SHORE_NEAR))
		if land then
			seen[#seen + 1] = { 0, "露出水面的岸在" .. dir_word(land.x - pos.x, land.z - pos.z)
				.. dist_word(vector.distance(pos, land)), Sg.PRI_PERSON }
		elseif island_seen(pos, cond) then
			-- 島中央的山有 150 公尺高，在海上看得到（島心在原點，D27）
			seen[#seen + 1] = { 0, "看得到島，在" .. dir_word(-pos.x, -pos.z) .. "很遠的地方", Sg.PRI_PERSON }
		else
			seen[#seen + 1] = { 0, "四周都是水，看不到岸", Sg.PRI_PERSON }
		end
	end
	-- 彙整與上限（SPEC §4.2 快照長度）：遠處只看得出一類的先併句、取最要緊的幾句；
	-- 整欄超過上限時人優先、會動的其次，留下來的由近到遠排
	for _, e in ipairs((Sg.pick(Sg.group(far), SIGHT.far_max))) do
		seen[#seen + 1] = e
	end
	local seen_txt = {}
	for i, e in ipairs((Sg.pick(seen, SIGHT.seen_max))) do
		seen_txt[i] = e[2]
	end

	-- 工具看得出用了多少（「斧頭（用舊了）」；SPEC §4.6）
	local held = island_items.list_zh(st.held)

	-- write_json 會把空 table 寫成 null；給模型看的輸入必須明確（SPEC §4.2）
	local function or_none(list)
		return (list and #list > 0) and list or { "（無）" }
	end
	-- 危急的身體狀態放最前面，而且蓋過「剛剛」——溺水中的人感受不到別的事
	local body_feel = island_body.feelings(st.body)
	local danger
	if st.head_under then
		danger = (st.submerged or 0) > 15
			and "嗆了好幾口水，眼前發黑，就要溺死了！"
			or "頭浸在水裡，喘不過氣！"
		table.insert(body_feel, 1, danger)
	elseif st.in_water then
		table.insert(body_feel, 1, st.on_bottom and "站在水裡，水淹到腰" or "整個人泡在水裡，腳踩不到底")
	end
	if island_actors.is_heavy(st) then
		body_feel[#body_feel + 1] = "身上背的東西很重"
	end
	-- 「自己」欄（SPEC §4.2）：初始事實。沒有這些資料的（測試假人）就沒有這一欄
	local me
	if st.sex then
		me = { ("%s，%s，%d 歲"):format(st.name, st.sex, st.age + island_clock.years_since_landing()) }
		if st.relation and st.relation ~= "" then
			me[#me + 1] = st.relation
		end
		if st.cargo_known then
			me[#me + 1] = "出發時船上帶的東西（都裝在貨箱裡）：" .. st.cargo_known
		end
		if st.stock_known then
			me[#me + 1] = "船上帶來的牲口（活的，不在貨箱裡；上岸時放在貨箱旁，沒有拴）：" .. st.stock_known
		end
		if st.mates and #st.mates > 0 then
			local years, list = island_clock.years_since_landing(), {}
			for i, m in ipairs(st.mates) do
				if type(m) == "table" then
					local rel = m.relation and m.relation ~= "" and ("；" .. m.relation) or ""
					list[i] = ("%s（%s，%d 歲%s）"):format(m.name, m.sex, m.age + years, rel)
				else
					list[i] = m -- 舊存檔只記了名字
				end
			end
			me[#me + 1] = "同船來的人（一起出發、一路同船，彼此都認識）：" .. table.concat(list, "、")
		end
	end
	local wake = danger or st.wake or "（無）"
	if st.note and not danger then
		wake = (st.wake and (st.wake .. "；") or "") .. st.note
	end
	local ground_txt, ground_where
	if not st.in_water or st.on_bottom then
		ground_txt, ground_where = terrain(pos,
			range_within(node_t, Sg.RECOGNIZE, cond, TERRAIN_MIN_RANGE, WALK_STEP))
	end
	st.ground_seen = ground_where
	st.sight = sight
	local snap = {
		["自己"] = me,
		["時刻"] = time_phrase() .. moon_phrase(cond),
		["天氣"] = island_weather and island_weather.describe(pos) or nil,
		["身體"] = body_feel,
		["身上"] = or_none(held),
		["看到"] = or_none(seen_txt),
		["地勢"] = ground_txt,
		["遠處"] = #land_txt > 0 and land_txt or nil,
		["貨箱裡"] = crate_inside,
		["通則"] = island_guide and island_guide.briefs(gkeys),
		["方位"] = places,
		["聽到"] = or_none(st.heard),
		["記得"] = or_none(st.memory),
		["剛剛"] = wake,
	}
	return snap
end

-- ------------------------------------------------------------------
-- 意圖 → 動作（模型輸出永遠是資料；做不做得到由這裡裁定）
-- ------------------------------------------------------------------
local function parse_tree_ref(s)
	local x, z = s:match("樹#(-?%d+),(-?%d+)")
	if x then
		return tonumber(x), tonumber(z)
	end
end

-- 對象欄拆成「東西的名字」和「幾個」：「米 20」「20斤米」「原木×2」「漁網」
local function parse_item_ref(text)
	text = text or ""
	local n = tonumber(text:match("%d+"))
	local name = text:gsub("%d+", ""):gsub("×", ""):gsub("[xX%s]", "")
	return name, n
end

-- 對象裡有沒有提到貨箱；回傳去掉那些字之後的對象（「米 2 貨箱」→「米 2」、「貨箱裡的水囊」→「水囊」）
local function split_crate(text)
	text = text or ""
	if not text:find("箱", 1, true) then
		return text, false
	end
	for _, w in ipairs({ "放進", "放到", "貨箱裡的", "箱子裡的", "貨箱裡", "箱子裡", "貨箱", "箱子", "箱" }) do
		text = text:gsub(w, "")
	end
	return text, true
end

-- 走到一樣東西旁邊要站的位置（離它 standoff 公尺）；已經在旁邊回 nil
local function side_of(pos, at, standoff)
	local dx, dz = pos.x - at.x, pos.z - at.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d <= standoff + 0.3 then
		return nil
	end
	return { x = at.x + dx / d * standoff, y = pos.y, z = at.z + dz / d * standoff }
end
local function crate_side(pos, cpos)
	return side_of(pos, cpos, CRATE_STANDOFF)
end

-- 構件的叫法：拿得起來的構件跟物品同一套（含配方名稱）；就地砌的、門開著的樣子沒有物品那一筆，用方塊自己的名字
local part_entry_list
local function part_entries()
	if not part_entry_list then
		local by_key, names = {}, {}
		for _, e in ipairs(island_actors.item_entries()) do
			by_key[e.key] = e
		end
		for name, def in pairs(core.registered_nodes) do
			if def.groups and (def.groups.buildpart or 0) > 0 then
				names[#names + 1] = name
			end
		end
		table.sort(names)
		part_entry_list = {}
		for _, name in ipairs(names) do
			part_entry_list[#part_entry_list + 1] = by_key[name]
				or { key = name, names = { core.registered_nodes[name].description } }
		end
	end
	return part_entry_list
end

-- 地上對象指的那一堆（SPEC §4.3「對象怎麼認」）；對象空白＝最近的那一堆。回傳位置與物品 id
-- strict＝對象裡要有那樣東西的完整名字才算（走路用：「水」是去溪邊，不是去水囊那裡）
local function nearest_item_drop(pos, want, strict)
	local drops = {}
	for _, o in ipairs(core.get_objects_inside_radius(pos, 16)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			drops[#drops + 1] = { at = o:get_pos(), name = island_items.parse_stack(le.itemstring), d = vector.distance(pos, o:get_pos()) }
		end
	end
	table.sort(drops, function(a, b) return a.d < b.d end)
	if want == "" then
		return drops[1] and drops[1].at, drops[1] and drops[1].name
	end
	local keys = {}
	for i, dr in ipairs(drops) do
		keys[i] = dr.name
	end
	local i = island_actors.pick_named(want, island_actors.item_entries(), keys, { strict = strict })
	if i then
		return drops[i].at, drops[i].name
	end
end

-- 對象欄講的是哪個認得的人（只能用自己記得的稱呼指認）
local function find_person(st, text)
	if not text or text == "" then
		return nil
	end
	-- 一模一樣的先；其次對象裡出現的稱呼取最長的（「陳阿福」不會認成叫「阿福」的另一個人）
	local best, blen
	for _, other in pairs(island_actors.all()) do
		local label = st.known[other.id]
		if label and other.id ~= st.id then
			if label == text then
				return other
			elseif text:find(label, 1, true) and (not blen or #label > blen) then
				best, blen = other, #label
			end
		end
	end
	return best
end
island_actors.find_person = find_person

-- 朝 (ux,uz) 走 maxd 公尺，碰到深水之前能走多遠（公尺）、是不是被水擋下來的
local function dry_reach(st, pos, ux, uz, maxd, swim)
	if (st.in_water and not st.on_bottom) or swim then
		return maxd, false
	end
	for d = 1, math.floor(maxd) do
		if deep_water(math.floor(pos.x + ux * d + 0.5), math.floor(pos.z + uz * d + 0.5), pos.y) then
			return d - EDGE_MARGIN, true
		end
	end
	return maxd, false
end

-- 走向一個認得的人（小腦）：看得到就走向他，看不到就走向最後看到他的地方。
-- 一次走一段，走完把同一個意圖再落地一次（他可能動了、可能出現在視線裡）。
-- 回傳 "here"＝已經在 reach 內；"going"＝安排好了（或已經回報走不了）；
-- "lost"＝到了最後看到他的地方卻沒看到；"unknown"＝不知道他在哪
local APPROACH_LEGS = 16 -- 最多接幾段（一段 25 m；16 段＝400 m）
local function approach(st, pos, other, intent, reach)
	local label = st.known[other.id]
	local op = island_actors.pos_of(other)
	local goal, near
	if op and sees_person(st, pos, other, op, sight_cond()) then
		if vector.distance(pos, op) <= reach then
			return "here"
		end
		goal, near = op, reach * 0.8
	else
		local rec = st.seen and st.seen[other.id]
		if not rec then
			return "unknown"
		end
		if vector.distance(pos, rec) < 3 then
			st.seen[other.id] = nil -- 人不在這裡了：他不再知道那個人在哪
			return "lost"
		end
		goal, near = rec, 0
	end
	local legs = (intent.legs or 0) + 1
	if legs > APPROACH_LEGS then
		st.wake = "走了好長一段路，還是沒走到" .. label .. "那裡"
		st.act = { kind = "idle" }
		return "going"
	end
	local ox, oz = goal.x - pos.x, goal.z - pos.z
	local d = math.sqrt(ox * ox + oz * oz)
	local step = math.min(d - near, WALK_STEP)
	local can, wet = dry_reach(st, pos, ox / d, oz / d, step)
	if can < 1 then
		st.wake = "往" .. label .. "那邊是深水，沒有往前走"
		st.act = { kind = "idle" }
		return "going"
	end
	local again = {}
	for k, v in pairs(intent) do
		again[k] = v
	end
	-- 接下去的每一段不再重記一次、不清掉路上聽到的話
	again.legs, again.after_speaking, again.remember = legs, true, nil
	if intent.action ~= "speak" then
		again.say = nil -- 話在出發時已經說了
	end
	island_actors.walk_to(st, { x = pos.x + ox / d * can, y = pos.y, z = pos.z + oz / d * can },
		wet and { kind = "busy", left = AT_ONCE, done_wake = "走到水邊停下了，再往前水很深" }
		or { now = true, done = function(st2)
			island_actors.apply_intent(st2, again)
		end })
	return "going"
end

local dispatch

-- 意圖落地。同一件「立刻就有結果」的事連做第三次起，每次要多花一段時間才知道結果：
-- 真人反覆試同一件做不成的事也是越試越久；沒有這條，模型會每四秒問一次
-- 一模一樣的問題（蓋屋測試 35 連發事件）。
local land
function island_actors.apply_intent(st, intent)
	-- 身體暫時不在而且放不回去：意圖作廢，「剛剛」原封不動（SPEC §7）
	if st.dead or not island_actors.body(st) then
		return
	end
	land(st, intent)
	-- 動作紀錄（SPEC §7）：新的決定記一行開始；小腦自己接的下一段不算
	if not intent.after_speaking and not st.dead and st.obj:get_pos() then
		island_actors.act_begin(st, intent)
	end
end

land = function(st, intent)
	dispatch(st, intent)
	if st.dead or not st.obj:get_pos() then
		return
	end
	if st.act.kind ~= "idle" then
		st.instant_key, st.instant_n = nil, 0
		return
	end
	-- 同一個動作得到同一句結果就算同一件事（對象欄的寫法每次不太一樣，不能拿來比）
	local key = (intent.action or "") .. "|" .. (st.wake or "")
	if key == st.instant_key then
		st.instant_n = (st.instant_n or 1) + 1
		if st.instant_n == 2 and st.wake then
			-- 碰了兩次壁會記得（SPEC §4.4 重複嘗試）
			island_actors.remember(st, "試過了：" .. st.wake)
		end
	else
		st.instant_key, st.instant_n = key, 1
	end
	if st.instant_n >= 3 then
		st.act = { kind = "busy", left = math.min(RETRY_MAX_S, RETRY_STEP_S * (st.instant_n - 2)), state = "stand",
			done_wake = st.wake }
	end
end

dispatch = function(st, intent)
	st.wake = nil
	st.note = nil
	if not intent.after_speaking then
		st.called = nil
		st.heard = {} -- 說話期間聽到的還沒給大腦看過，不能清
	end
	if intent.remember and intent.remember ~= "" then
		island_actors.remember(st, intent.remember)
	end
	local pos = st.obj:get_pos()
	if not pos then
		return -- 實體不在（剛死、區塊卸載）：意圖作廢，絕不能讓它炸掉 server
	end
	island_actors.load_sight(pos)
	local act = intent.action or ""
	local target = intent.target or ""

	-- 退避統計：連續無事（observe/rest/idle）就拉長下次喚醒
	if act == "observe" or act == "rest" then
		st.idle_streak = (st.idle_streak or 0) + 1
	else
		st.idle_streak = 0
	end

	-- 行動紀錄（觀察者面板用）：每個意圖落地都記一行（小腦接的下一段不重記）
	if not intent.legs then
		island_actors.log_event(st, "打算：" .. act
			.. ((intent.target or "") ~= "" and ("→" .. intent.target) or "")
			.. ((intent.say or "") ~= "" and "（開口說話）" or ""))
	end

	if (intent.say or "") ~= "" or act == "speak" then
		-- 指名的人不在聽得到的地方：先走過去再開口（SPEC §4.3 說話）
		-- 只有「專程說話」才走過去；手上另有別的事的人，話是順口說的
		local listener = find_person(st, intent.to)
		if listener and act == "speak" then
			local how = approach(st, pos, listener, intent, island_actors.HEAR_M - 3)
			if how == "going" then
				return
			elseif how == "lost" then
				st.wake = "走到最後看到" .. st.known[listener.id] .. "的地方，沒看到他，話沒說出口"
				st.act = { kind = "idle" }
				return
			end
		end
		local n, heard_by = island_actors.do_speak(st, intent.say ~= "" and intent.say or "……",
			intent.to, intent.introduce_as)
		if listener and not heard_by[listener.id] then
			st.act.done_wake = "話說完了；" .. st.known[listener.id] .. "不在聽得到的地方"
		elseif n == 0 then
			st.act.done_wake = "話說完了；附近沒有人聽到"
		end
		-- 別的動作同時帶了話：邊做邊說，不站著把話說完才動（SPEC §4.3 說話）
		if act == "speak" or act == "" then
			return
		end
		st.act = { kind = "idle" }
		if n == 0 then
			st.note = "剛才那句話附近沒有人聽到"
		end
	end

	if act == "walk" then
		local tx, tz = parse_tree_ref(target)
		if tx then
			island_actors.walk_to(st, { x = tx, y = pos.y, z = tz }, nil)
			return
		end
		-- 認得的人：看得到就走向他，看不到就走向最後看到他的地方（SPEC §4.3 移動）
		local person = find_person(st, target)
		-- 對象寫了已經看過遺體的那個人的稱呼：走回那具遺體那裡（做法在下面 walk_known）。
		-- 對象先清掉，不然名字裡的字會被後面當成別的意思（「林阿水」的「水」＝去溪邊）
		local walk_again = target -- 還沒走到、接下一段時要重下的對象（原文）
		local body_at, body_zh
		for id, rec in pairs(st.dead_seen or {}) do
			if st.known[id] and target:find(st.known[id], 1, true) then
				body_at, body_zh = rec, st.known[id] .. "的遺體那裡"
				target = ""
				break
			end
		end
		if person and not body_at then
			local how = approach(st, pos, person, intent, 1.6)
			local label = st.known[person.id]
			if how == "here" then
				st.wake = "就在" .. label .. "身邊"
			elseif how == "lost" then
				st.wake = "走到最後看到" .. label .. "的地方，沒看到他"
			elseif how == "unknown" then
				st.wake = "不知道" .. label .. "現在在哪裡，沒有動"
			end
			if how ~= "going" then
				st.act = { kind = "idle" }
			end
			return
		end
		-- 不認識的人用「陌生人」指、遠到看不出是誰的人用「那個人」「人影」指：看得到的裡面最近那位
		if target:find("陌生人", 1, true) or target:find("那個人", 1, true) or target:find("人影", 1, true) then
			local near, nd
			local cond = sight_cond()
			for _, other in pairs(island_actors.all()) do
				local op = other.id ~= st.id and island_actors.pos_of(other)
				local lvl, d = 0, 0
				if op then
					lvl, d = person_seen(st, pos, other, op, cond)
				end
				-- 認出來而且認識的人不算（那要寫他的稱呼）
				if lvl >= Sg.RECOGNIZE and not (lvl >= Sg.IDENTIFY and st.known[other.id]) and (not nd or d < nd) then
					near, nd = op, d
				end
			end
			if near then
				-- 停在一臂之外，不走進對方身體（不然會踩到對方頭上）
				if nd > 1.6 then
					island_actors.walk_to(st, vector.add(near, vector.multiply(vector.direction(near, pos), 1.4)), nil)
				else
					st.wake = "就在那個陌生人身邊"
					st.act = { kind = "idle" }
				end
				return
			end
		end
		-- 看得到的地上的東西：走到它旁邊
		local item_at = target ~= "" and nearest_item_drop(pos, target, true)
		if item_at then
			if vector.distance(pos, item_at) > 1.5 then
				island_actors.walk_to(st, item_at, nil)
			else
				st.wake = "那樣東西就在腳邊"
				st.act = { kind = "idle" }
			end
			return
		end
		if target:find("井", 1, true) then
			local w = island_actors.water_near(pos, island_actors.WATER_FIND_M, island_actors.WELL)
			if w then
				go_beside(st, pos, w, island_actors.WELL, "井", nil)
				return
			end
		end
		if target:find("溪") or target:find("水") then
			local w = island_actors.water_near(pos, island_actors.WATER_FIND_M, island_actors.FRESH)
			if w then
				go_beside(st, pos, w, island_actors.FRESH, "水", nil)
				return
			end
		end
		if target:find("海") then
			local w = island_actors.water_near(pos, island_actors.SEA_FIND_M, island_actors.SEAW)
			if w then
				go_beside(st, pos, w, island_actors.SEAW, "水", nil)
				return
			end
		end
		if target:find("岸", 1, true) and st.in_water then
			local land = island_actors.shore_near(pos, SHORE_NEAR)
			if land then
				island_actors.walk_to(st, vector.offset(land, 0, 1, 0), nil)
				return
			end
			if island_seen(pos, sight_cond()) then
				local d = math.sqrt(pos.x * pos.x + pos.z * pos.z)
				local step = math.min(SWIM_STEP, d)
				island_actors.walk_to(st, { x = pos.x - pos.x / d * step, y = pos.y, z = pos.z - pos.z / d * step },
					{ kind = "busy", left = AT_ONCE, done_wake = "往島的方向游了一段，還沒踩到底" })
				return
			end
			st.wake = "四周都是水，天太黑，看不出岸在哪個方向"
			st.act = { kind = "idle" }
			return
		end
		-- 朝 (ux,uz) 走最多 maxd 公尺。人不會不知不覺走進深水：碰到深水就停在水邊。
		-- 已經在水裡的、或明講要「游」的不擋（SPEC §4.3）
		local function walk_toward(ux, uz, maxd, short_wake)
			local reach, hit_water = maxd, false
			-- 站在淺水裡（踩得到底）的人一樣要擋；只有已經在游的、或明講要游的不擋
			if not (st.in_water and not st.on_bottom) and not target:find("游", 1, true) then
				for d = 1, math.floor(maxd) do
					if deep_water(math.floor(pos.x + ux * d + 0.5), math.floor(pos.z + uz * d + 0.5), pos.y) then
						reach, hit_water = d - EDGE_MARGIN, true
						break
					end
				end
			end
			if reach < 1 then
				st.wake = "那邊是水，很深，沒有往前走"
				st.act = { kind = "idle" }
				return
			end
			local wake = hit_water and "走到水邊停下了，再往前水很深" or short_wake
			island_actors.walk_to(st, { x = pos.x + ux * reach, y = pos.y, z = pos.z + uz * reach },
				wake and { kind = "busy", left = AT_ONCE, done_wake = wake } or nil)
		end
		-- 人認得自己從哪裡上岸（SPEC §4.2「方位」欄）。在陸地上說海邊、岸邊而附近看不到海，
		-- 也是朝那裡走：那是他知道的海邊
		-- 「貨箱」：看得到的就走到箱邊；看不到就朝自己船的貨箱走（他知道在哪）
		local to_crate = target:find("箱", 1, true) ~= nil
		local seen_crate = to_crate and island_crate.near(pos, CRATE_REACH_M)
		if seen_crate then
			local side = crate_side(pos, seen_crate)
			if side then
				island_actors.walk_to(st, side, nil)
			else
				st.wake = "已經在貨箱旁邊了"
				st.act = { kind = "idle" }
			end
			return
		end
		-- 走到認得的地方 known：一段一段接著走到為止，不必每一段都回頭問大腦（SPEC §4.3 移動）。
		-- 一段走下來沒靠近多少＝被擋住了，停下來回報
		local function walk_known(known, known_zh)
			local ox, oz = known.x - pos.x, known.z - pos.z
			local d = math.sqrt(ox * ox + oz * oz)
			if d < 1.5 then
				st.wake = "已經在" .. known_zh .. "了"
				st.act = { kind = "idle" }
			elseif d <= WALK_STEP then
				island_actors.walk_to(st, { x = known.x, y = pos.y, z = known.z }, nil)
			else
				walk_toward(ox / d, oz / d, WALK_STEP, "往" .. known_zh .. "走了一段，還沒到")
				local go_on = st.act.kind == "walk" and st.queue
				if go_on then
					go_on.done_wake = nil
					go_on.done = function(st2)
						local p2 = st2.obj:get_pos()
						local d2 = p2 and math.sqrt((known.x - p2.x) ^ 2 + (known.z - p2.z) ^ 2)
						if not d2 or st2.wake or d - d2 < KNOWN_WALK_MIN_GAIN then
							st2.wake = st2.wake or ("往" .. known_zh .. "走了一段，前面不好走，還沒到")
							return
						end
						island_actors.apply_intent(st2, { action = "walk", target = walk_again, after_speaking = true })
					end
				end
			end
		end
		local known = to_crate and st.crate or st.origin
		if known and (to_crate or target:find("上岸", 1, true) or target:find("沙灘", 1, true)
			or target:find("船", 1, true) or target:find("海", 1, true) or target:find("岸", 1, true)) then
			walk_known(known, to_crate and "貨箱" or "上岸的地方")
			return
		end
		if body_at then
			walk_known(body_at, body_zh)
			return
		end
		-- 沒指名是誰的：看得到的裡面最近那一具
		if target:find("遺體", 1, true) or target:find("骨骸", 1, true) then
			local near, nd
			local cond = sight_cond()
			for _, r in ipairs(island_remains.near(pos, SIGHT.remains_m)) do
				local d = vector.distance(pos, r.pos)
				if not island_remains.under_water(r.pos) and (not nd or d < nd)
					and look(pos, r.pos, { size = LYING_SIZE, detail = BODY.face,
						contrast = contrast_at(r.pos, SIGHT.lying_h_m) }, cond,
						vector.offset(r.pos, 0, REMAINS_LOOK_UP_M, 0)) >= Sg.RECOGNIZE then
					near, nd = r.pos, d
				end
			end
			if near then
				walk_known(near, "遺體那裡")
				return
			end
		end
		-- 看過的流水（現在看不到了）：照記得的位置走回去；走近了上面那段「看得到水」會接手停在水邊
		if st.stream and (target:find("溪") or target:find("水")) then
			walk_known(st.stream, "看過流水的地方")
			return
		end
		-- 火、火光、煙：看得出是一堆火的就走到火邊；遠處看得到的朝它走；
		-- 現在看不到就朝最後看到的地方走，到了沒有火照實回報（跟走向人同一套）
		if target:find("火", 1, true) or target:find("煙", 1, true) then
			local near, far = fires_in_view(pos, sight_cond())
			if near then
				local side = side_of(pos, near.pos, FIRE_SIGHT.standoff_m)
				if side then
					island_actors.walk_to(st, side, nil)
				else
					st.wake = "已經在火邊了"
					st.act = { kind = "idle" }
				end
				return
			end
			-- 朝遠處的一個地方走，停在它旁邊（不踩進火裡）；最後一段走完再看一次那裡有什麼
			local function toward(place, zh)
				local spot = side_of(pos, place, FIRE_SIGHT.standoff_m) or pos
				if vector.distance(pos, place) > WALK_STEP then
					walk_known(spot, zh)
					return
				end
				island_actors.walk_to(st, spot, { kind = "busy", left = 0, done = function(st2)
					island_actors.apply_intent(st2, { action = "walk", target = target, after_speaking = true })
				end })
			end
			local fs = st.fire_seen
			if far[1] then
				toward(far[1].pos, "有" .. FAR_FIRE_ZH[far[1].kind][1] .. "的地方")
				return
			elseif fs and vector.distance(pos, fs) < FIRE_SIGHT.forget_m then
				st.wake = "走到最後看到" .. fs.zh .. "的地方，沒看到火"
				st.fire_seen = nil
				st.act = { kind = "idle" }
				return
			elseif fs then
				toward(fs, "最後看到" .. fs.zh .. "的地方")
				return
			end
		end
		-- 「沙地」「草地」這類地勢欄講過的地面：走到最近的那一塊
		for zh, gp in pairs(st.ground_seen or {}) do
			if target:find(zh, 1, true) then
				island_actors.walk_to(st, { x = gp.x, y = pos.y, z = gp.z }, nil)
				return
			end
		end
		local dx, dz = island_actors.dir_vec(target)
		if dx then
			local len = math.sqrt(dx * dx + dz * dz)
			local maxd = WALK_STEP
			for _, w in ipairs(WALK_NEAR_WORDS) do
				if target:find(w[1], 1, true) then
					maxd = w[2]
					break
				end
			end
			local far = maxd == WALK_STEP
			if not far then
				walk_toward(dx / len, dz / len, maxd, nil)
				return
			end
			-- 只說方向：一路走下去，每一段看一眼，有事才停（SPEC §4.3 移動）
			local ux, uz = dx / len, dz / len
			local left = intent.far_left or WALK_FAR_M
			local seen0 = intent.far_seen
			if not seen0 then
				island_actors.snapshot(st)
				seen0 = st.sight
				-- 整條路先鎖住：每一段走到的時候那裡早就啟用了，不必每一段都停下來等引擎
				island_actors.far_release(st)
				st.far_hold = {}
				for k = 1, math.ceil(left / WALK_STEP) do
					st.far_hold[k] = {}
					island_core.keep_loaded(st.far_hold[k],
						{ x = pos.x + ux * WALK_STEP * k, y = pos.y, z = pos.z + uz * WALK_STEP * k })
				end
			end
			local can, wet = dry_reach(st, pos, ux, uz, math.min(WALK_STEP, left), target:find("游", 1, true))
			if can < 1 then
				st.wake = intent.legs and "走到水邊停下了，再往前水很深" or "那邊是水，很深，沒有往前走"
				st.act = { kind = "idle" }
				return
			end
			local again = {}
			for k, v in pairs(intent) do
				again[k] = v
			end
			again.legs, again.after_speaking = (intent.legs or 0) + 1, true
			again.remember, again.say, again.far_left = nil, nil, left - can
			local function look(st2)
				if st2.called then
					st2.wake = "走到一半，聽到有人叫我，停下來了"
					return
				end
				if not island_actors.sight_ready(st2) then
					st2.act = { kind = "busy", real = true, state = "stand", left = SIGHT_WAIT_STEP_S, done = look }
					return
				end
				island_actors.snapshot(st2)
				local news = {}
				for key, zh in pairs(st2.sight) do
					if not seen0[key] then
						news[#news + 1] = zh
					end
				end
				if #news > 0 then
					table.sort(news)
					st2.wake = "走了一段，看到了" .. table.concat(news, "、") .. "，停下來了"
					return
				end
				if again.far_left < 1 then
					st2.wake = "往" .. target .. "走了好一段路，停下來了"
					return
				end
				again.far_seen = seen0
				island_actors.apply_intent(st2, again)

			end
			island_actors.walk_to(st, { x = pos.x + ux * can, y = pos.y, z = pos.z + uz * can },
				wet and { kind = "busy", left = AT_ONCE, done_wake = "走到水邊停下了，再往前水很深" }
				or { now = true, done = look })
			return
		end
		-- 說不清楚要去哪裡就不動；世界不替他隨便挑一個方向（以前會亂走再回報「到了」）
		st.wake = "看不到那個地方，不知道往哪邊走，沒有動"
		st.act = { kind = "idle" }
		return
	end

	if act == "chop_tree" then
		local tx, tz = parse_tree_ref(target)
		local base
		if tx then
			local bases = island_actors.tree_bases_near({ x = tx, y = pos.y, z = tz }, 3)
			base = bases[1]
		else
			-- 指名了樹種就找那一種（SPEC §4.3「對象怎麼認」）；指名的樹種附近沒有＝照實說；
			-- 對象講的是在場、但不是樹的東西＝照實講，不拿最近的樹來砍（identify.lua）；都沒有＝最近的樹
			local bases = island_actors.tree_bases_near(pos, 20)
			local kinds = {}
			for i, b in ipairs(bases) do
				kinds[i] = island_actors.tree_kind(b)
			end
			local i, named = island_actors.pick_named(target, island_actors.tree_entries(), kinds,
				{ extra = island_actors.item_vocab() })
			local said = not i and island_actors.report(st, act, target, named and ("附近沒看到" .. named) or nil)
			if said then
				st.wake = said
				st.act = { kind = "idle" }
				return
			end
			base = bases[i or 1]
		end
		if base then
			island_actors.chop(st, base)
		else
			st.wake = "找不到那棵樹"
			st.act = { kind = "idle" }
		end
		return
	end

	if act == "pick_up" then
		local want, n = parse_item_ref((split_crate(target)))
		local where, iname = nearest_item_drop(pos, want)
		-- 地上沒有、附近的貨箱裡有：走到箱邊從箱裡拿
		if not where then
			local cname
			local cpos = island_crate.near(pos, CRATE_REACH_M, function(p)
				if want == "" then
					return false
				end
				local keys = {}
				for _, it in ipairs(island_crate.contents(p)) do
					keys[#keys + 1] = it.name
				end
				local i = island_actors.pick_named(want, island_actors.item_entries(), keys)
				cname = i and keys[i]
				return cname ~= nil
			end)
			if cpos then
				if island_actors.fits(st, cname) < 1 then
					st.wake = "身上的東西已經重得拿不動了"
					st.act = { kind = "idle" }
					return
				end
				-- 從貨箱拿，沒寫幾個就是 1 個（SPEC §4.3 拿取）
				local take = { kind = "pickup", left = island_actors.PICKUP_S, want = cname, n = n or 1, crate = cpos }
				local side = crate_side(pos, cpos)
				if side then
					island_actors.walk_to(st, side, take)
				else
					st.act = take
				end
				return
			end
		end
		if where then
			if island_actors.fits(st, iname) < 1 then
				st.wake = "身上的東西已經重得拿不動了"
				st.act = { kind = "idle" }
				return
			end
			island_actors.walk_to(st, where, { kind = "pickup", left = island_actors.PICKUP_S, want = iname, n = n })
			return
		end
		target = want
		-- 地上沒有：指名的是裝好的構件就拆下來，得回材料（SPEC §4.5 構件可加拆換、拆除得回）
		local parts = core.find_nodes_in_area(
			vector.offset(pos, -4, -2, -4), vector.offset(pos, 4, 4, 4),
			{ "group:buildpart" })
		table.sort(parts, function(a, b)
			return vector.distance(pos, a) < vector.distance(pos, b)
		end)
		-- 指名的構件照 SPEC §4.3「對象怎麼認」對名字（「夯土牆」不會拆到旁邊的「土牆」）；一樣的取最近的；沒指名＝最近的
		local part_names = {}
		for i, p in ipairs(parts) do
			part_names[i] = core.get_node(p).name
		end
		local hi = target == "" and (parts[1] and 1) or island_actors.pick_named(target, part_entries(), part_names)
		local hit = hi and parts[hi]
		if hit then
			local p = hit
			st.act = { kind = "busy", left = island_actors.DISMANTLE_S, done = function(st2)
				local n2 = core.get_node(p).name
				local def2 = core.registered_nodes[n2]
				if def2 and def2.groups and (def2.groups.buildpart or 0) > 0 then
					-- 拆下來得回的是材料、有損耗（SPEC §4.5「拆除得回」）：得回什麼由 island_items 照配方算好放在 _salvage
					core.remove_node(p)
					for _, g in ipairs(def2._salvage) do
						island_actors.add_to_held(st2, g[1], g[2])
					end
					st2.wake = "把" .. def2.description .. "拆了下來，得回" .. island_items.salvage_zh(n2)
					island_actors.log_event(st2, "拆下" .. def2.description)
				end
			end }
			return
		end
		local crate_d = st.crate and vector.distance(pos, st.crate)
		if target ~= "" and crate_d and crate_d > CRATE_REACH_M and crate_d <= CRATE_FETCH_M and not intent.at_crate then
			-- 先走回貨箱邊，到了再拿一次（at_crate：只走這一趟，到了還是沒有就照實回報）
			island_actors.walk_to(st, crate_side(pos, st.crate), { kind = "busy", left = AT_ONCE, done = function(st2)
				-- 數量要一起帶過去（target 這時只剩名字，不帶數量會整堆拿走）
				island_actors.apply_intent(st2, { action = "pick_up", target = target .. (n and (" " .. n) or ""),
					at_crate = true, after_speaking = true })
			end })
			return
		end
		st.wake = target ~= "" and ((island_crate.near(pos, CRATE_REACH_M) and "貨箱裡和附近的地上都沒有" or "這附近沒看到")
			.. target) or "這附近地上沒有東西可以撿"
		-- 指名的東西在場、只是不是擺著的東西（長在樹上的果、灌叢、動物）：照實講，不說成沒看到
		local said = island_actors.report(st, act, target, nil)
		if said then
			st.wake = said
		elseif st.crate and vector.distance(pos, st.crate) > CRATE_REACH_M then
			st.wake = st.wake .. "（我們的貨箱在" .. dir_word(st.crate.x - pos.x, st.crate.z - pos.z)
				.. "，" .. far_word(vector.distance(pos, st.crate)) .. "，太遠拿不到）"
		end
		st.act = { kind = "idle" }
		return
	end

	if act == "put_down" then
		local plain, into_crate = split_crate(target)
		local want, n = parse_item_ref(plain)
		local best, named = island_actors.pick_held(st, want)
		if want == "" then
			best = st.held[1] and st.held[1].name
		end
		if best and into_crate then
			local cpos = island_crate.near(pos, CRATE_REACH_M)
			if not cpos then
				st.wake = "這附近沒有貨箱"
				st.act = { kind = "idle" }
				return
			end
			local put = { kind = "busy", left = island_actors.HANDOVER_S, done = function(st2)
				island_actors.do_put_in_crate(st2, cpos, best, n)
			end }
			local side = crate_side(pos, cpos)
			if side then
				island_actors.walk_to(st, side, put)
			else
				st.act = put
			end
			return
		end
		if best then
			island_actors.do_put_down(st, best, n)
			return
		end
		st.wake = island_actors.report(st, act, want, named and ("身上沒有" .. named) or "身上沒有那樣東西")
		st.act = { kind = "idle" }
		return
	end

	if act == "give" then
		-- 給誰寫在「說話的對象」欄；沒寫就看對象欄裡有沒有提到認得的人
		local person = find_person(st, intent.to) or find_person(st, target)
		if not person then
			st.wake = "沒說清楚要給誰，東西沒給出去"
			st.act = { kind = "idle" }
			return
		end
		local label = st.known[person.id]
		-- 對象裡的稱呼拿掉（照字面拿，不當成比對樣式：稱呼裡可能有括號、點）
		local at = target:find(label, 1, true)
		local rest = at and (target:sub(1, at - 1) .. target:sub(at + #label)) or target
		local want, n = parse_item_ref(rest)
		local best, named = island_actors.pick_held(st, want)
		if want == "" then
			best = st.held[1] and st.held[1].name
		end
		if not best then
			st.wake = island_actors.report(st, act, want, named and ("身上沒有" .. named) or "身上沒有那樣東西")
			st.act = { kind = "idle" }
			return
		end
		local how = approach(st, pos, person, intent, GIVE_REACH_M)
		if how == "lost" then
			st.wake = "走到最後看到" .. label .. "的地方，沒看到他，東西沒給出去"
		elseif how == "unknown" then
			st.wake = "不知道" .. label .. "現在在哪裡，東西沒給出去"
		end
		if how == "here" then
			st.act = { kind = "busy", left = island_actors.HANDOVER_S, hand = best, done = function(st2)
				island_actors.do_give(st2, person, best, n or 1)
			end }
		elseif how ~= "going" then
			st.act = { kind = "idle" }
		end
		return
	end

	if act == "drink" then
		-- 對象指名了哪一種容器：就喝那個容器裡的（SPEC §4.3「對象怎麼認」）
		if island_actors.container_named(target) then
			island_actors.do_drink(st, target)
			return
		end
		-- 身邊有淡水（溪水、井水）喝淡水；身上有裝著水的容器就地喝；否則才走向遠處的水（淡水優先）
		if island_actors.at_hand(pos, island_actors.FRESH)
			or island_actors.at_hand(pos, island_actors.WELL)
			or island_actors.held_water(st)
			or island_actors.at_hand(pos, island_actors.SEAW) then
			island_actors.do_drink(st, target)
		else
			local kinds, zh, far
			for _, k in ipairs({ { island_actors.FRESH, "水" }, { island_actors.WELL, "井" }, { island_actors.SEAW, "水" } }) do
				kinds, zh = k[1], k[2]
				far = island_actors.water_near(pos, island_actors.WATER_FIND_M, kinds)
				if far then
					break
				end
			end
			if far then
				go_beside(st, pos, far, kinds, zh, { kind = "drinkarrive" })
			else
				st.wake = island_actors.report(st, act, target, "附近找不到水，身上也沒有水")
				st.act = { kind = "idle" }
			end
		end
		return
	end
	if act == "fill_waterskin" then
		-- 看得到淡水（溪水、井水）、不在身邊：先走到水邊再裝（SPEC §4.3 喝水／裝水；以前只回「身邊沒有水」）。
		-- 身上有裝著水的鍋時不走：那是「從鍋裡倒」（SPEC §3.5.1），端著鍋走水也會灑光
		if island_actors.held_fillable(st, target)
			and not island_actors.held_water(st, target, function(c) return c.open_top end)
			and not island_actors.at_hand(pos, island_actors.FRESH)
			and not island_actors.at_hand(pos, island_actors.WELL) then
			for _, k in ipairs({ { island_actors.FRESH, "水" }, { island_actors.WELL, "井" } }) do
				local far = island_actors.water_near(pos, island_actors.WATER_FIND_M, k[1])
				if far then
					go_beside(st, pos, far, k[1], k[2], { kind = "busy", left = AT_ONCE, done = function(st2)
						island_actors.do_fill_skin(st2, target)
					end })
					return
				end
			end
		end
		island_actors.do_fill_skin(st, target)
		return
	end
	if act == "eat" then
		island_actors.do_eat(st, target)
		return
	end
	if act == "start_fire" then
		island_actors.do_start_fire(st, target)
		return
	end
	if act == "cook_rice" then
		island_actors.do_cook(st, target)
		return
	end
	if act == "gather" then
		island_actors.do_gather(st, target)
		return
	end
	if act == "sleep" then
		island_actors.do_sleep(st)
		return
	end
	if act == "till" then
		island_actors.do_till(st, intent.target, intent.reason)
		return
	end
	if act == "sow" then
		island_actors.do_sow(st, intent.target, intent.reason)
		return
	end
	if act == "harvest" then
		island_actors.do_harvest(st, target)
		return
	end
	if act == "fish" then
		-- 看得到的魚群：先走到離牠最近的水邊再下手（以前站在幾步外就回報「水裡沒看到魚」）
		local school = island_animals.school_near(pos, FISH_SEE_M)
		local sp = school and school.object:get_pos()
		if sp and not st.in_water then
			local dx, dz = sp.x - pos.x, sp.z - pos.z
			local d = math.sqrt(dx * dx + dz * dz)
			local edge
			for step = 1, math.floor(d) do
				local q = { x = pos.x + dx / d * step, y = pos.y, z = pos.z + dz / d * step }
				if island_actors.water_near(q, 1.2, island_actors.FRESH)
					or island_actors.water_near(q, 1.2, island_actors.SEAW) then
					edge = step - 1
					break
				end
			end
			if edge and edge > 2 then
				island_actors.walk_to(st, { x = pos.x + dx / d * edge, y = pos.y, z = pos.z + dz / d * edge },
					{ kind = "busy", left = AT_ONCE, done = island_actors.do_fish })
				return
			end
		end
		island_actors.do_fish(st)
		return
	end
	if act == "craft" then
		island_actors.do_craft(st, intent.target, intent.reason)
		return
	end
	if act == "place" then
		island_actors.do_place(st, intent.target, intent.reason)
		return
	end
	if act == "dig" then
		island_actors.do_dig(st, intent.target, intent.reason)
		return
	end
	if act == "open" or act == "close" then
		island_actors.do_door(st, act == "open")
		return
	end
	if act == "attack" then
		-- 先只獵動物（人與人的攻擊之後做）；目標＝對象指名的那一種裡最近的，沒指名＝最近的
		local near = {}
		for _, ent in pairs(core.luaentities) do
			local id = (ent.name or ""):match("^island_animals:(%w+)$")
			local sp = id and island_animals.SPECIES[id]
			local op = sp and ent.object:get_pos()
			local d = op and vector.distance(pos, op)
			-- 認得出是哪一種動物才下得了手（跟「看到」欄同一個函式；原本是 40 公尺內不管看不看得到）
			if d and look(pos, op, { size = Sg.size_of_box(sp.cbox), moving = island_animals.heading(ent) ~= nil,
				contrast = contrast_at(op, sp.cbox[5] - sp.cbox[2]) }, sight_cond(),
				vector.offset(op, 0, (sp.cbox[5] - sp.cbox[2]) / 2, 0)) >= Sg.IDENTIFY then
				near[#near + 1] = { obj = ent.object, id = id, d = d }
			end
		end
		table.sort(near, function(a, b) return a.d < b.d end)
		local ids = {}
		for i, n in ipairs(near) do
			ids[i] = n.id
		end
		local i, named = island_actors.pick_named(target, island_actors.animal_entries(), ids,
			{ extra = island_actors.item_vocab() })
		if named then
			st.wake = "附近沒看到" .. named
			st.act = { kind = "idle" }
			return
		end
		-- 對象欄寫了東西、但不是哪一種動物：先看它是不是在場的別的東西（灌叢、樹、身上的東西），
		-- 是就照實講，不拿最近的動物來打（跟砍樹同一個做法，identify.lua）
		local said = not i and target ~= "" and island_actors.report(st, act, target, nil)
		if said then
			st.wake = said
			st.act = { kind = "idle" }
			return
		end
		local hit = near[i or 1]
		local prey, pzh = hit and hit.obj, hit and island_animals.SPECIES[hit.id].zh
		if prey then
			st.act = { kind = "hunt", prey = prey }
			island_actors.log_event(st, "開始追獵" .. pzh)
		else
			st.wake = island_actors.report(st, act, target, "附近沒看到能下手的獵物")
			st.act = { kind = "idle" }
		end
		return
	end
	if act == "observe" then
		-- 停下來看一圈用不了多久；連續一直看才越看越久（擋呼叫風暴）
		local extra = math.max(0, (st.idle_streak or 0) - OBSERVE_FREE) * OBSERVE_S
		st.act = { kind = "busy", left = math.min(OBSERVE_MAX_S, OBSERVE_S + extra),
			done_wake = "四周看了一圈", pose = act, state = "stand" }
		return
	end
	if act == "rest" then
		-- pose 讓別人看到的是「坐著休息」，不是籠統的「在忙」
		st.act = { kind = "busy", left = REST_S * (1 + (st.idle_streak or 0)),
			done_wake = "歇了一會", pose = act, state = "stand" }
		return
	end
	-- 沒有的動作（例如已經拿掉的 consult）：照實講沒有這個動作，不替他換成別的事做
	st.wake = "沒有「" .. act .. "」這個動作，什麼也沒做"
	st.act = { kind = "idle" }
end

-- ------------------------------------------------------------------
-- L3c 全動作 demo（canned intents，非角色行為；驗收後移除）：
-- 喝水→裝水→砍樹→撿→生火→煮→吃→說話→睡。每步前把 snapshot 寫進 log。
-- ------------------------------------------------------------------
function island_actors.run_demo(origin)
	local st = island_actors.spawn("測試乙", origin, "orange")
	if not st then
		return "spawn 失敗"
	end
	island_actors.attach_body(st, 58, 28)
	st.body.water_deficit = 1.6 -- 開場就渴，逼出喝水行為鏈
	st.held = {
		{ name = "island_items:axe", count = 1 },
		{ name = "island_items:knife", count = 1 },
		{ name = "island_items:bamboo_pole", count = 1 },
		{ name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:iron_pot", count = 1 },
		{ name = "island_items:rice", count = 3 },
		{ name = "island_items:waterskin_empty", count = 1 },
	}
	local steps = {
		{ action = "drink" },
		{ action = "craft", target = "削尖的竹竿" },
		{ action = "craft", target = "把石頭磨成鏡子" }, -- 試做失敗路徑
		{ action = "fill_waterskin" },
		{ action = "chop_tree" },
		{ action = "pick_up" },
		{ action = "start_fire" },
		{ action = "cook_rice" },
		{ action = "eat" },
		{ action = "speak", say = "今晚有飯吃了。", remember = "我在溪邊生了火、煮了飯" },
		{ action = "sleep" },
	}
	local i = 0
	local function next_step()
		if st.dead then
			core.log("action", "[demo] 角色死亡，停止：" .. st.dead)
			return
		end
		if st.act.kind ~= "idle" or (st.wake == nil and i > 0) then
			core.after(2, next_step)
			return
		end
		local snap = island_actors.snapshot(st)
		core.log("action", "[demo:snapshot] " .. core.write_json(snap))
		i = i + 1
		if not steps[i] then
			core.log("action", "[demo] 全動作序列完成")
			return
		end
		core.log("action", "[demo:intent " .. i .. "] " .. steps[i].action
			.. "（剛剛：" .. (st.wake or "") .. "）")
		island_actors.apply_intent(st, steps[i])
		core.after(2, next_step)
	end
	core.after(2, next_step)
	return "demo 開始"
end

core.register_chatcommand("actordemo", {
	func = function(pname)
		local player = core.get_player_by_name(pname)
		if not player then return false end
		return true, island_actors.run_demo(player:get_pos())
	end,
})

-- 無人自動 demo：開機 40 秒後在溪邊跑（東南對角線溪 t≈0.5 → (177,177) 附近）
-- 只在 island_selftest = true 時跑
core.after(40, function()
	if not core.settings:get_bool("island_selftest", false) then
		return
	end
	if island_actors.demo_done then
		return
	end
	island_actors.demo_done = true
	local origin = { x = 172, y = 30, z = 177 }
	core.emerge_area(vector.offset(origin, -24, -30, -24), vector.offset(origin, 24, 40, 24),
		function(bpos, action, remaining)
			if remaining == 0 then
				for y = 90, 1, -1 do
					local n = core.get_node({ x = origin.x, y = y, z = origin.z }).name
					if n ~= "air" and n ~= "ignore" then
						origin.y = y + 1
						break
					end
				end
				core.log("action", "[demo] " .. island_actors.run_demo(origin))
			end
		end)
end)
