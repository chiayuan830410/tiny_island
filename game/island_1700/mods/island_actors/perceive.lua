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
		island_nodes.TRUNK_GROUPS)
	local bases = {}
	for _, p in ipairs(trunks) do
		if not island_items.is_trunk(core.get_node(vector.offset(p, 0, -1, 0)).name) then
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
	"island_nodes:scorched", "island_nodes:scorched_dark",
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

-- 走過去停在哪（公尺）。這不是「就在旁邊」（NEAR_M）：要停得比它近，走到了才一定搆得到
local STANDOFF_M = 1.3      -- 走去水邊、火邊、構件邊時，停在離那一格這麼遠的地方（伸手搆得到、腳不踩進水裡火裡）
local EDGE_MARGIN = 2       -- 朝一個方向走，離深水還有這麼遠就停（公尺）
local WALK_STEP = 25        -- 走路每一段多長（公尺）；走完一段看一眼要不要停
local WALK_FAR_M = 200      -- 只說方向時最多一路走多遠（公尺）
-- 動作的耗時是世界裡的事，單位都是模擬秒（SPEC §5：世界只有一個時鐘）
local OBSERVE_S = 8         -- 停下來看一圈要多久（模擬秒）
local REST_S = 1440         -- 歇一會＝兩個這麼久（模擬秒；24 分鐘），連續歇著每次再多一個【假設】
-- 擋模型亂試的等待（SPEC §5「擋模型亂試的等待」）：防的是真實的呼叫次數，所以是真實秒——
-- 用模擬秒的話 1 倍速下 8 模擬秒只有 0.1 真實秒，等於沒擋；暫停時世界不推進，這段也不倒數
local OBSERVE_FREE = 2           -- 連續觀察幾次以內不多等
local OBSERVE_EXTRA_REAL_S = 8   -- 連續觀察第三次起，看完之後每次再多站多久（真實秒）
local OBSERVE_EXTRA_MAX_REAL_S = 32 -- 上面那個最多多站多久（真實秒）
local RETRY_STEP_REAL_S = 10     -- 同一件做不成的事連做第三次起，每次多等多久才知道結果（真實秒）
local RETRY_MAX_REAL_S = 120     -- 上面那個最多等多久（真實秒）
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
-- 「看到」欄列構件的範圍（公尺；往下、往上）。指名要拆的構件在這個範圍裡、不在旁邊，就先走過去
local PART_SEE = { down = 3, up = 5 } -- 水平半徑問 sight_r("part")
local CRATE_REACH_M = 16    -- 拿、放東西時，這麼近的貨箱會自己走過去（公尺；跟地上的東西一樣）
local CRATE_FETCH_M = 60     -- 貨箱在這麼近以內，指名要拿的東西附近沒有，就先走回貨箱邊再拿（公尺）
local CRATE_STANDOFF = 1.4  -- 走到貨箱邊時停在離箱心多遠（公尺；箱子占一整格，再近就撞進箱子）
local PERSON_STANDOFF_M = 1.4 -- 走到人旁邊時停在離他多遠（公尺；一臂之外，不踩到對方）
local KNOWN_WALK_MIN_GAIN = 5 -- 往認得的地方走，一段（25 m）至少要靠近這麼多才接著走（公尺）
local GROUND_KINDS_MAX = 4  -- 「地勢」欄最多列幾種別的地面
local TERRAIN_MIN_RANGE = 6 -- 再黑也看得到腳邊這麼遠的地勢（公尺）
local SCAN_M = 40           -- 找地面時往上、往下最多看多遠（公尺）
local SIGHT_STANDOFF_M = 1.2 -- 走向快照裡講到的一樣東西（樹、灌叢、動物、構件…），停在離它這麼遠（公尺）
-- 走路說去井、溪邊、水邊、海邊：對象裡有哪個字、找哪一種水（known_spot 的 kind）、方塊種類、回報裡叫什麼
local WALK_WATER = {
	{ words = { "井" }, kind = "well", kinds = "WELL", zh = "井" },
	{ words = { "溪", "水" }, kind = "fresh", kinds = "FRESH", zh = "水" },
	{ words = { "海" }, kind = "sea", kinds = "SEAW", zh = "水" },
}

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
		or def.groups.bamboo or def.groups.crate or def.groups.cart) or false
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
	-- 找地面往上、往下各看 SCAN_M，比鎖在人身邊的那一圈（上下至少 16 公尺）和 load_sight（上下 24 公尺）都遠：
	-- 站在崖邊時崖下的地面不在記憶體，讀出來是 ignore，會被當成「找不到地面」而講成平地。先把要掃的範圍讀回來
	local reach = SCAN_M + 3
	core.load_area(vector.offset(pos, -range, -reach, -range), vector.offset(pos, range, reach, range))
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
	local out_at = {} -- out 的第幾句講的是哪一格（深水、陡升、陡降才有；坡度那幾句講的是一個方向，不是一格地）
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
			local what
			if above and above.liquidtype and above.liquidtype ~= "none" then
				text, what = dist_word(d) .. "是深水", "深水"
			elseif h - prev > CLIMB_M then
				text, what = dist_word(d) .. "，地勢陡升，約" .. persons(h - prev) .. "高，爬不上去", "陡升的地勢"
			elseif prev - h > CLIFF_DROP_M then
				text, what = dist_word(d) .. "，地面陡降，落差約" .. persons(prev - h) .. "高", "陡降的地面"
			end
			if text then
				out_at[#out + 1] = { pos = { x = x, y = h, z = z }, zh = what }
				break
			end
			local kind = kind_at(x, h, z)
			if kind and kind ~= underfoot and (not kinds[kind] or d < kinds[kind][1]) then
				if not kinds[kind] then
					kind_list[#kind_list + 1] = kind
				end
				kinds[kind] = { d, dir[1], x, z, h }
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
	-- marks＝第三個回傳值：哪幾句講的是一格地（{ i＝ground 的第幾句, pos＝那一格地面, zh＝叫法 }）——快照替它們編號、附座標
	local marks = {}
	local ground = { underfoot and ("腳下是" .. underfoot) or nil }
	if underfoot then
		marks[1] = { i = 1, pos = { x = px, y = h0, z = pz }, zh = underfoot }
	end
	for i = 1, math.min(#kind_list, GROUND_KINDS_MAX) do
		local k = kinds[kind_list[i]]
		ground[#ground + 1] = kind_list[i] .. "在" .. k[2] .. dist_word(k[1])
		marks[#marks + 1] = { i = #ground, pos = { x = k[3], y = k[5], z = k[4] }, zh = kind_list[i] }
	end
	for j, line in ipairs(out) do
		ground[#ground + 1] = line
		if out_at[j] then
			marks[#marks + 1] = { i = #ground, pos = out_at[j].pos, zh = out_at[j].zh }
		end
	end
	-- 第二個回傳值：講到的每種地面在哪（走路說「沙地」「草地」時用）
	local where = {}
	for i = 1, math.min(#kind_list, GROUND_KINDS_MAX) do
		local k = kinds[kind_list[i]]
		where[kind_list[i]] = { x = k[3], z = k[4] }
	end
	return ground, where, marks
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
local SEEN_FORGET_M = 6 -- 人走到「最後看到他的地方」這麼近（公尺）卻沒看到他，就不再記得他在那裡（SPEC §4.2）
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
local PRI_AT_HAND = 0 -- 「看到」欄超過上限時最先留的：伸手搆得到的（比 island_sight.PRI_PERSON 還前面；SPEC §4.2「上限」）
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
	-- 追著打的人在跑；拿弓射的人站在原地（fight.lua）
	local moving = other.act.kind == "walk" or (other.act.kind == "hunt" and not other.act.ranged)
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
island_actors.sees_person = sees_person

-- 一樣一樣掃描的東西現在看多遠（公尺）：快照列什麼、動作會自己走過去的是什麼（SPEC §4.3「自動走過去」）
-- 都用這一份，不各算各的。每一種＝「多大的東西、要看到哪一級」問 island_sight，夾在掃描範圍裡
local node_t = { size = SIGHT.node_m }
local SCAN = { -- kind → { 東西, 要看到哪一級, 最近, 最遠 }
	tree = { { size = SIGHT.tree_m }, Sg.RECOGNIZE, NEAR_M, SIGHT.trees_m },   -- 樹、竹（看得出是樹）
	bush = { { size = SIGHT.node_m, detail = SIGHT.leaf_m }, Sg.IDENTIFY, NEAR_M, SIGHT.bushes_m }, -- 叫得出名字的灌叢
	field = { node_t, Sg.RECOGNIZE, NEAR_M, SIGHT.field_m },                   -- 田
	water = { node_t, Sg.RECOGNIZE, NEAR_M + 1, SIGHT.water_m },               -- 身邊一格一格的流水、井、大海
	ground = { node_t, Sg.RECOGNIZE, TERRAIN_MIN_RANGE, WALK_STEP },           -- 地勢（「地勢」欄看的是走一段的距離）
	part = { node_t, Sg.RECOGNIZE, NEAR_M, SIGHT.parts_m },                    -- 身邊一個一個列的構件
}
local function sight_r(kind, cond)
	local k = SCAN[kind]
	return range_within(k[1], k[2], cond or sight_cond(), k[3], k[4])
end
island_actors.sight_r = sight_r

-- 站在 pos 看一隻動物（le＝牠的 luaentity）。回傳 看得到的程度、距離、牠正往哪邊動（沒在動＝nil）。
-- 大小＝牠現在身上的點選框（照模型與體型算出來的，幼獸比較小；island_animals 的 look_props）；快照、追獵、捕魚共用
local function animal_look(pos, le, cond)
	local op = le.object:get_pos()
	local sp = op and le._sp and island_animals.SPECIES[le._sp]
	if not sp then
		return Sg.NONE
	end
	local box = le.object:get_properties().collisionbox
	local tall = box[5] - box[2]
	local vel = island_animals.heading(le)
	local lvl, d = look(pos, op, { size = Sg.size_of_box(box), moving = vel ~= nil,
		contrast = contrast_at(op, tall) }, cond or sight_cond(), vector.offset(op, 0, tall / 2, 0))
	return lvl, d, vel
end
-- 認不認得出是那一種動物（打獵、捕魚要認得出來才下得了手，SPEC §4.2 認出級）
function island_actors.animal_seen(pos, le, cond)
	return animal_look(pos, le, cond) >= Sg.IDENTIFY
end
-- 地上的一堆東西看到什麼程度：大小照那一堆的重量算（island_sight.size_of_kg）：成堆的遠遠看得到，零散的要走近
local function item_look(pos, op, iname, cnt, cond)
	local size = Sg.size_of_kg((island_items.kg(iname) or 0) * cnt)
	return look(pos, op, { size = size, contrast = contrast_at(op, size) }, cond or sight_cond())
end
local function item_seen(pos, op, iname, cnt, cond)
	return item_look(pos, op, iname, cnt, cond) >= Sg.IDENTIFY
end
island_actors.item_seen = item_seen
-- 看得到的貨箱（一格大的東西）：回傳位置、距離；沒有＝nil
-- （只認開局那一種貨箱；自己做的箱籃架櫃是構件，跟別的構件列在一起）
local function crate_seen(pos, cond)
	local cpos, cd = island_crate.near(pos, SIGHT.crate_m, island_crate.is_ship)
	if cpos and look(pos, cpos, node_t, cond or sight_cond()) >= Sg.RECOGNIZE then
		return cpos, cd
	end
end
island_actors.crate_seen = crate_seen
-- 自己做的箱籃架櫃（也是一格大的東西）看不看得到：指名裡面的東西時用（identify.lua）
function island_actors.store_seen(pos, p, cond)
	return look(pos, p, node_t, cond or sight_cond()) >= Sg.RECOGNIZE
end
-- 遺體看到什麼程度（大小照躺著的人算）
local function remains_look(pos, rpos, cond)
	-- 看的是遺體的上面（它躺在那一格的底部；看格子中心的話，淺坑的邊會把它擋住）
	return look(pos, rpos, { size = LYING_SIZE, detail = BODY.face,
		contrast = contrast_at(rpos, SIGHT.lying_h_m) }, cond or sight_cond(), vector.offset(rpos, 0, REMAINS_LOOK_UP_M, 0))
end

-- 動物的屍體看到什麼程度（c＝island_carcass.near 的一筆）：大小照牠倒在地上的身長與身寬（island_carcass.size_m），
-- 看的是那一格中心上方（跟遺體一樣，淺坑的邊才不會擋住）。認得出是哪一種動物的屍體才算看到（SPEC §4.2 屍體）
local function carcass_look(pos, c, cond)
	local size, low = island_carcass.size_m(c.rec)
	return look(pos, c.pos, { size = size, contrast = contrast_at(c.pos, low) }, cond or sight_cond(),
		vector.offset(c.pos, 0, REMAINS_LOOK_UP_M, 0))
end
function island_actors.carcass_seen(pos, c, cond)
	return carcass_look(pos, c, cond) >= Sg.IDENTIFY
end
island_actors.CARCASS_SCAN_M = SIGHT.objects_m -- 屍體最遠掃到哪裡（公尺；跟活的動物、地上的東西同一個掃描範圍）

-- 「看到」欄的遠近詞：25 公尺內跟 dist_word 同一套，再遠用步數的量級
local function sight_dist(d)
	if d < 25 then return dist_word(d)
	elseif d < 80 then return "幾十步外"
	elseif d < 200 then return "一兩百步外"
	else return "很遠的地方" end
end

-- 看火（SPEC §4.2 火光與煙）。距離、高度的單位都是公尺
local FIRE_SIGHT = {
	-- 火焰的大小不在這裡：照火的樣子（燒得正旺／火小了／只剩餘燼）寫在 island_nodes.FIRE.flame_m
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
	-- 延燒中的火（SPEC §3.5.4）：遠處看的是「哪一帶有火」（16 m 一格），不是一格一格的火焰
	wild_far_max = 12,     -- 一次最多看幾帶（近的先）；整座島在燒的時候不一帶一帶全算
	-- 火場越大煙越遠：可見距離∝火場邊長（跟上面 smoke_m 用的同一個比例，Byram & Jemison 1948），
	-- 所以是 smoke_m × √(那一帶幾格在燒)；煙柱也照同一個比例變高【假設】，上限如下
	wild_smoke_up_max_m = 300,
	wild_windproof_n = 30, -- 一帶有這麼多格在燒，風再大也吹不散那片煙【假設】
	wild_fuels_max = 3,    -- 「燒的是…」最多講幾種
	wild_near_max_m = 60,  -- 一格一格的火焰最遠看多遠（公尺）：再遠的只看「哪一帶有火」
}
island_actors.FIRE_SIGHT = FIRE_SIGHT
local FAR_FIRE_ZH = { -- 遠處看到的是什麼：叫法、「看到」欄的句尾
	glow = { "火光", "有火光" },
	smoke = { "煙", "有一道煙" },
	wild_glow = { "一片火光", "有一片火光" },
	wild_smoke = { "一大片煙", "有一大片煙" },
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

-- 站在 pos、隔 d 公尺看 f 那堆火的火焰（island_sight.level 的 t）：自己會發光的東西，越暗越看得清楚（白天對比低）。
-- 大小照火現在的樣子（island_nodes.flame_m）：只剩餘燼的要走近得多才看得出是一堆火。
-- 連燒得正旺都認不出來的距離就不必查那堆火；遠處的火那一格可能沒載入，要查才讀進來
local FLAME_M = island_nodes.FIRE.flame_m
local function flame_of(f, d, cond)
	local t = { size = FLAME_M.lively, glow = true, day_contrast = FIRE_SIGHT.flame_day_contrast }
	if f and Sg.level(t, d, cond) >= Sg.RECOGNIZE then
		core.load_area(f, f)
		t.size = island_nodes.flame_m(f)
	end
	return t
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
		if Sg.level(flame_of(f, d, cond), d, cond) >= Sg.RECOGNIZE and (d < NEAR_M or Sg.clear(eye, f, SIGHT_ENV, GLOW_O)) then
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
	-- 延燒中的火：近的講得出燒的是什麼；遠的是一片火光、一大片煙
	local wild
	if island_fire and island_fire.count() > 0 then
		-- 看得出是火的距離：一格延燒的火焰當成燒得正旺的營火那麼大、同一套視覺（island_sight），中間有東西擋著的不算
		local near_m = math.min(C.wild_near_max_m, Sg.range(flame_of(nil, 0, cond), Sg.RECOGNIZE, cond))
		local fuels, has = {}, {}
		for _, hit in ipairs(island_fire.near(pos, near_m)) do
			if hit.d < NEAR_M or Sg.clear(eye, hit.cell, SIGHT_ENV, GLOW_O) then
				wild = wild or { pos = hit.cell, d = hit.d, fuels = fuels }
				local zh = island_fire.model.FUELS[hit.cell.f].zh
				if not has[zh] and #fuels < C.wild_fuels_max then
					has[zh] = true
					fuels[#fuels + 1] = zh
				end
			end
		end
		local wild_near_m = near_m
		if not near_only then
			local blazes = island_fire.blazes()
			for _, b in ipairs(blazes) do
				b.d = vector.distance(pos, b)
			end
			table.sort(blazes, function(a, b)
				return a.d < b.d
			end)
			local raining = island_weather and island_weather.rain_rate() > 0
			local windy = island_weather and island_weather.wind() >= island_weather.STRONG_WIND_MS
			local taken = 0
			for _, b in ipairs(blazes) do
				if taken >= C.wild_far_max then
					break
				end
				if b.d > wild_near_m then
					taken = taken + 1
					local size = math.sqrt(b.n)
					local reach = cond.regime ~= "night" and not raining and not (windy and b.n < C.wild_windproof_n)
						and math.min(C.glow_night_m, C.smoke_m * size) or 0
					if b.d <= glow_m and far_clear(eye, vector.offset(b, 0, C.flame_up_m, 0), true) then
						far[#far + 1] = { pos = b, d = b.d, kind = "wild_glow" }
					elseif b.d <= reach and far_clear(eye,
						vector.offset(b, 0, math.min(C.wild_smoke_up_max_m, C.smoke_up_m * size), 0), false) then
						far[#far + 1] = { pos = b, d = b.d, kind = "wild_smoke" }
					end
				end
			end
		end
	end
	table.sort(far, function(a, b)
		return a.d < b.d
	end)
	return near, far, wild
end

-- 看得出是一堆火的那一堆（最近的；沒有＝nil）。快照的「有一堆火在…」和煮飯、烤東西「先走到火邊」共用，
-- 都查火的登記表（island_core.fires），不各找各的
function island_actors.fire_seen(pos)
	local near = fires_in_view(pos, sight_cond(), true)
	return near and near.pos
end

-- ------------------------------------------------------------------
-- 人知不知道某一種地方在哪（SPEC §4.3「自動走過去只走向看得到、記得的東西」）。
-- 喝水、裝水、煮飯、火邊的加工、走路說去溪邊／井／海邊，都問這一個函式，不自己去找最近的一格。
-- ------------------------------------------------------------------
local SPOT_FORGET_M = 6 -- 走到記得的水、井這麼近卻沒看到，就不再記得（公尺；跟 FIRE_SIGHT.forget_m 同一個數）
local SPOTS = {         -- kind → 哪幾種方塊、記在 st 的哪一欄（nil＝不記）、記得的那個地方怎麼叫
	fresh = { kinds = "FRESH", memo = "stream", zh = "看過流水的地方" },
	well = { kinds = "WELL", memo = "well_seen", zh = "看過井的地方" },
	sea = { kinds = "SEAW" }, -- 海不另外記：人認得的海邊是上岸的地方（方位欄）
}
-- 看得到的水：跟快照「看到」欄同一個範圍（上下至少跟「伸手搆得到」一樣大，SPEC §4.2）
local function water_seen(pos, kinds, cond)
	return island_actors.water_near(pos, sight_r("water", cond), kinds, math.max(3, NEAR_M))
end

-- kind＝fresh（溪水）／well（井）／sea（海）／fire（火）。回傳
--   where＝{ pos, seen＝現在看得到（true）或記得的、遠處才看得到的（false）, zh＝那個地方怎麼叫 }；
--   都沒有＝nil, gone（gone＝剛剛才發現不在了的那個記得的地方，沒有＝nil）
local function known_spot(st, pos, kind)
	local cond = sight_cond()
	local now = island_clock.now()
	if kind == "fire" then
		local near, far = fires_in_view(pos, cond)
		local f = near or far[1]
		if f then
			local zh = f.kind and FAR_FIRE_ZH[f.kind][1] or "火"
			st.fire_seen = { x = f.pos.x, y = f.pos.y, z = f.pos.z, t = now, zh = zh }
			return { pos = f.pos, seen = near ~= nil, zh = "有" .. zh .. "的地方" }
		end
		-- 最後看到的火：跟快照「方位」欄同一條（過了一天、走到那裡沒有火就不再記得）
		local fs = st.fire_seen
		if fs and (now - fs.t > FIRE_SIGHT.seen_s or vector.distance(pos, fs) < FIRE_SIGHT.forget_m) then
			st.fire_seen = nil
			return nil, "最後看到" .. fs.zh .. "的地方"
		end
		return fs and { pos = fs, seen = false, zh = "最後看到" .. fs.zh .. "的地方" }
	end
	local s = SPOTS[kind]
	local p = water_seen(pos, island_actors[s.kinds], cond)
	if p then
		if s.memo then
			st[s.memo] = { x = p.x, y = p.y, z = p.z }
		end
		return { pos = p, seen = true, zh = s.zh }
	end
	local m = s.memo and st[s.memo]
	if m and vector.distance(pos, m) < SPOT_FORGET_M then
		st[s.memo] = nil
		return nil, s.zh
	end
	return m and { pos = m, seen = false, zh = s.zh }
end
island_actors.known_spot = known_spot

-- 喝水、裝水要走向的水：看得到的淡水（溪、井）先，再來記得的淡水；
-- sea＝都沒有時看得到的海水也算（只有喝水用，SPEC §4.3 喝水的順序）。
-- 回傳 where, 方塊種類, 叫法（「水」「井」）；都沒有＝nil, nil, nil, gone（見 known_spot）
local FRESH_ORDER = { { "fresh", "FRESH", "水" }, { "well", "WELL", "井" } }
function island_actors.water_to_go(st, pos, sea)
	local memo, gone
	for _, k in ipairs(FRESH_ORDER) do
		local w, g = known_spot(st, pos, k[1])
		gone = gone or g
		if w and w.seen then
			return w, island_actors[k[2]], k[3]
		end
		memo = memo or (w and { w, island_actors[k[2]], k[3] })
	end
	if memo then
		return memo[1], memo[2], memo[3]
	end
	local w = sea and known_spot(st, pos, "sea")
	if w then
		return w, island_actors.SEAW, "水"
	end
	return nil, nil, nil, gone
end

-- 遠處的地形大目標（SPEC §4.2 遠處的地形）：山頂、湖、海、沙灘、樹林、溪。
-- 在哪、多大由 mapgen 的算式給（island_mapgen.landmarks），不載入地圖；看不看得到照樣問 island_sight。
-- 回傳看得到的那幾個 { key, x, y, z, dist }。人沒走遠、光線天氣沒變就用上次算的
local LANDMARK_ZH = { peak = "山頂", lake = "湖", sea = "大海", beach = "沙灘", forest = "一片樹林", stream = "流水" }
-- 走路的對象怎麼叫它（第一個＝「遠處」欄那一行裡的字）
local LANDMARK_NAMES = { peak = { "山頂", "山" }, lake = { "湖" }, sea = { "大海", "海" }, beach = { "沙灘" },
	forest = { "一片樹林", "樹林" }, stream = { "流水", "溪" } }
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
	local seen = {} -- 每筆 { 距離, 文字, 優先（可省）, 講的地方 }
	-- 看得到、但只看得出是哪一類（或只知道那裡有東西）的：同方位、同遠近的併成一句（island_sight.group）
	local far = {}
	local in_view = {}
	local gkeys_people = false -- 眼前、懷裡有沒有還不會說話的孩子（通則附「孩子」那一條）
	-- 眼前值得停下來看的東西（鍵 → 叫法）：一路走下去時拿來比「有沒有新東西」（SPEC §4.3 移動）
	local sight = {}
	local cond = sight_cond()
	-- 每一行講到的東西在哪、叫法是什麼：走路的對象寫那個叫法就走得到（SPEC §4.2「走路都認得」）。
	-- names＝這一行裡的叫法；講不出位置的行（「四周都是水，看不到岸」）p＝false。pri＝超過上限時的優先（island_sight.PRI_*）。
	-- 快照每加一種東西都要經過這裡（測試會抓沒登記的行）
	local function place_of(p, names, zh)
		return p and { pos = p, names = names, zh = zh or names[1] } or false
	end
	-- 編號（SPEC §4.2「編號與座標」，D70）：每一行講的那樣東西一個號（island_refs）。號在組字的時候就查好；
	-- 登記進「這一份快照有哪些號」要等確定那一行留在快照裡——被上限擠掉的行沒印出號，那個號這一次就指不到
	local Rf = island_refs
	local reg = Rf.begin()
	local me_no = Rf.no(Rf.key.person(st.id))
	local function thing(kind, no, zh, p, extra)
		local t = extra or {}
		t.kind, t.no, t.zh, t.pos = kind, no, zh, p
		t.legacy = t.legacy or zh -- 舊分派認的叫法（island_refs.legacy；待子任務 1–3 移除）
		return t
	end
	-- 一格一樣的東西（樹、構件、井、礦…）：那一格的號；格子裡換了一類東西就是新的號
	local function cell_thing(kind, zh, p, extra)
		local t = thing(kind, nil, zh, p, extra)
		t.cls = Rf.class_at(p) or "node"
		t.no = Rf.cell_no(p, t.cls)
		return t
	end
	-- 遠處只看得出類別的（「一個人」「一頭動物」「有東西」）：暫時號，這個人眼裡的一樣東西一個（sub＝它其實是什麼，
	-- 只有世界知道）。不能印它本來的號：遠遠一個「人」掛著阿福的號，等於沒看清臉就知道是誰。
	-- 認出來、看不到了，暫時號就作廢（下面只留這一份快照裡還在的）
	local far_nos, far_now = st.far_nos or {}, {}
	local function far_ref(sub, zh, p, legacy)
		far_nos[sub] = far_nos[sub] or Rf.fresh()
		far_now[sub] = far_nos[sub]
		return thing("far", far_nos[sub], zh, p, { legacy = legacy })
	end
	-- 這一份快照裡已經有主的「地上那一堆」的號（同一格、同一種有兩堆疊不起來時，第二堆另外一個號）
	local heap_taken = {}
	-- ref＝這一行講的那樣東西（thing）；subs＝這一行裡面另外有號的東西（容器裡的每一樣）
	local function saw(d, text, p, names, zh, pri, ref, subs)
		seen[#seen + 1] = { d, text, pri, place_of(p, names, zh), ref, subs }
	end
	-- 遠處只看得出一類的：併句之後那一句講的地方＝那幾個裡最近的一個（island_sight.group）
	local function saw_far(e, p, names, zh, ref)
		e.place = place_of(p, names, zh)
		e.place.thing = ref
		far[#far + 1] = e
	end
	-- 容器裡的每一行（貨箱、箱籃架櫃、牛車、窯、晾著的坯）：「[215] 米（一斤裝）×497」。
	-- store＝那個容器的 thing；沒用過的同一種併成一行（這個容器＋這種東西一個號），用過的工具一件一行（它自己的號）
	local function stored_lines(store, items, subs, is_site)
		local order, by = {}, {}
		for _, it in ipairs(items) do
			local k = it.no and ("#" .. it.no) or it.name
			local t = by[k]
			if not t then
				t = thing("stored", it.no or Rf.no(Rf.key.stored(store.no, it.name)),
					island_items.label(it.name, it.used, it.hw), store.pos, {
						name = it.name, count = 0, tool = it.no ~= nil, store = store.pos, store_zh = store.zh,
						on = store.on or "裡", site = is_site, col = store.zh .. (store.on or "裡"),
						legacy = island_actors.item_zh(it.name) })
				by[k] = t
				order[#order + 1] = t
			end
			t.count = t.count + (it.count or 1)
		end
		local out = {}
		for i, t in ipairs(order) do
			t.line = t.zh .. "×" .. t.count
			out[i] = Rf.tag(t.no) .. " " .. t.line
			subs[#subs + 1] = t
		end
		return out
	end
	-- 動物屍體的號：那一具（扛走再放下還是同一具）。沒有編號的動物（外觀級）的屍體＝那一格
	local function carcass_no(rec, p)
		if rec.id then
			return Rf.no(Rf.key.carcass(rec.id))
		end
		-- 屍體是擺在那一格上的東西，不是那一格的方塊：另外一個號
		return p and Rf.no("cc:" .. Rf.xyz(p)) or Rf.tool_no(rec)
	end
	local function where_of(p, d)
		return dir_word(p.x - pos.x, p.z - pos.z) .. "，" .. sight_dist(d)
	end
	-- 只察覺到的：講得出的只有「那裡有東西」、在不在動
	local function far_thing(p, d, moving, sub)
		if moving then
			sight["moving_far"] = "遠處在動的東西"
		end
		saw_far({ d = d, noun = "有東西", where = where_of(p, d), tail = moving and "在動" or nil,
			pri = moving and Sg.PRI_MOVING or Sg.PRI_FAR }, p, { "有東西", "東西" }, "那個東西那裡",
			far_ref(sub, "東西", p))
	end

	-- 人（其他角色；玩家＝觀察者，一律不可見）
	local tracked = {}
	for _, other in pairs(island_actors.all()) do
		-- 被抱著的孩子不另外列：跟抱他的人寫在同一行（SPEC §4.2）
		local op = other.id ~= st.id and not other.carried_by and island_actors.pos_of(other)
		if op then
			local lvl, d = person_seen(st, pos, other, op, cond)
			-- 走路的人看得出往哪邊走
			local going = other.act.kind == "walk" and other.act.target
				and vector.distance(op, other.act.target) > 2
				and dir_word(other.act.target.x - op.x, other.act.target.z - op.z) or nil
			if lvl >= Sg.IDENTIFY then
				-- 不認識的人只看得出性別與大概年紀；還小的看得出是嬰兒、幼兒、小孩（SPEC §4.2、§4.7）
				local who = st.known[other.id] or island_family.stranger_word(other)
				tracked[other.id] = true
				in_view[other.id] = true
				sight["p:" .. other.id] = who
				if st.known[other.id] then
					-- 親眼看到的最後位置（SPEC §4.2 最後看到的人）
					st.seen = st.seen or {}
					if st.lost_track then
						st.lost_track[other.id] = nil -- 又看到了：不再是「剛失去線索」
					end
					st.seen[other.id] = { x = op.x, y = op.y, z = op.z, going = going, t = island_clock.now(),
						looks = other.body and island_body.looks(other.body) }
				end
				local doing = ({
					idle = "站著", sleep = "躺著睡覺", walk = "正在走路", work = other.act.zh,
					chop = "正在砍樹", pickup = "在撿東西", busy = "在忙著做事",
					rest = "坐著休息", observe = "在張望", down = "倒在地上不動",
				})[other.act.kind] or "站著"
				if other.act.kind == "hunt" then
					-- 正在打誰、手上拿著什麼，旁人看得出來（SPEC §4.2）
					local v = other.act.victim
					local whom = v == st and "我" or v and (st.known[v.id] or "一個陌生人") or other.act.label
					local R = other.act.ranged
					-- 射的不追：站著拿弓朝誰放箭
					doing = R and ("正在用" .. other.act.with_zh .. R.verb .. whom)
						or ("正在追打" .. whom .. (other.act.with_zh and ("，手上拿著" .. other.act.with_zh) or ""))
				end
				if going then
					doing = "正往" .. going .. "走"
				end
				if other.act.thinking then
					doing = "站著" -- 思考中的人，外觀就是站著
				elseif other.act.pose == "rest" then
					doing = "坐著休息"
				elseif other.act.pose == "observe" then
					doing = "在張望"
				elseif other.act.pose == "press" then
					-- 按著誰的傷口，旁人看得出來（SPEC §4.2）
					local v = other.act.press_label
					doing = "正按著" .. (v == st and "我" or v and (st.known[v.id] or "一個陌生人") or "自己") .. "的傷口"
				elseif other.act.pose == "lie" then
					doing = "躺著"
				end
				if other.crying then
					doing = "在哭"
				end
				-- 抱著誰、肚子看不看得出來（SPEC §4.2、§4.7）
				local carrying, belly = island_family.carrying_text(st, other), island_family.belly(other)
				if carrying or island_family.is_small(other) then
					gkeys_people = true
				end
				-- 身上穿戴著的護甲看得出來（SPEC §3.5.1 護甲；從護甲的資料印，不比名字）
				local worn = island_items.worn_zh(other.held, island_actors.awake(other))
				doing = doing .. (carrying and ("，" .. carrying) or "") .. (belly and ("，" .. belly) or "")
					.. (worn and ("，" .. worn) or "")
				local looks = other.body and island_body.looks(other.body)
				saw(d, who .. "（" .. dir_word(op.x - pos.x, op.z - pos.z)
					.. "，" .. sight_dist(d) .. "）" .. doing .. (looks and ("，看起來" .. looks) or ""), op,
					st.known[other.id] and { who } or { who, "陌生人" }, nil, Sg.PRI_PERSON,
					thing("person", Rf.no(Rf.key.person(other.id)), who, op,
						{ id = other.id, legacy = st.known[other.id] or "陌生人" }))
			elseif lvl == Sg.RECOGNIZE then
				-- 看得出是個人、看不出是誰（認識的人也一樣）；往哪邊走看得出來，樣子看不出來
				sight["person_far"] = "遠處的人"
				saw_far({ d = d, noun = "人", unit = "個", where = where_of(op, d),
					tail = going and ("正往" .. going .. "走") or nil, pri = Sg.PRI_PERSON }, op, { "人", "那個人", "人影" }, "那個人那裡",
					far_ref("p:" .. other.id, "人", op, "那個人"))
			elseif lvl == Sg.DETECT then
				far_thing(op, d, going ~= nil, "p:" .. other.id)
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
			lvl, d = remains_look(pos, r.pos, cond)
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
			saw(d, name .. "（" .. dir_word(r.pos.x - pos.x, r.pos.z - pos.z)
				.. "，" .. sight_dist(d) .. "）" .. (note and ("，" .. note) or ""), r.pos, { name, "遺體", "骨骸" }, nil, nil,
				thing("remains", Rf.no(Rf.key.remains(rec.id)), name, r.pos, { id = rec.id }))
		elseif lvl == Sg.RECOGNIZE then
			-- 看得出地上躺著一個人；是死是活、是誰，這個距離看不出來
			sight["lying_far"] = "遠處躺在地上的人"
			saw_far({ d = d, noun = "躺在地上的人", unit = "個", where = where_of(r.pos, d), pri = Sg.PRI_PERSON },
				r.pos, { "躺在地上的人" }, "躺在地上的人那裡", far_ref("r:" .. rec.id, "躺在地上的人", r.pos))
		elseif lvl == Sg.DETECT then
			far_thing(r.pos, d, false, "r:" .. rec.id)
		end
	end

	-- 看在眼裡、拿在身上的東西，通則各附一句（SPEC §0 常識、附錄 G）
	-- 物品另外記「在身上」與「離多遠」：物品的條目一次附不完時，身上的先、近的先（island_guide.turn）
	local gkeys, gheld, gdist = {}, {}, {}
	local function gitem(name, d)
		gkeys[#gkeys + 1] = name
		if not gdist[name] or d < gdist[name] then
			gdist[name] = d
		end
	end
	if gkeys_people or st.carrying and #island_family.carried(st) > 0 then
		gkeys[#gkeys + 1] = "infant"
	end
	for _, it in ipairs(st.held) do
		gitem(it.name, 0)
		gheld[it.name] = true
	end
	if st.body and st.body.wounds and #st.body.wounds > 0 then
		gkeys[#gkeys + 1] = "wound" -- 身上有傷：附「傷」那一條
	end

	-- 動物的屍體（SPEC §4.2 屍體）：什麼動物、現在什麼樣子（新鮮、發臭、腐爛、只剩骨頭；皮和肉被取走多少）。
	-- 看不看得到跟活的動物同一套（carcass_seen）；水面下的看不到
	for _, c in ipairs(island_actors.carcasses_near(pos, nil, cond)) do
		local name, note = island_carcass.describe(c.rec, c.stage)
		gkeys[#gkeys + 1] = "carcass"
		sight["carcass:" .. c.rec.sp] = name
		saw(c.d, "一具" .. name .. "（" .. dir_word(c.pos.x - pos.x, c.pos.z - pos.z)
			.. "，" .. sight_dist(c.d) .. "）" .. (note and ("，" .. note) or ""), c.pos,
			{ name, c.rec.zh .. "的屍體", c.stage.word, "屍體" }, name, nil,
			thing("carcass", carcass_no(c.rec, c.pos), name, c.pos, { id = c.rec.id, sp = c.rec.sp }))
	end
	if st.carcass then
		gkeys[#gkeys + 1] = "carcass"
	end

	-- 樹（最近幾棵，含座標代號供指認）。看得出是樹就列；樹種、結了什麼要看得清楚果葉才講
	local listed = 0
	for _, p in ipairs(tree_bases_near(pos, SIGHT.trees_m)) do
		local d = vector.distance(pos, p)
		-- 伸手搆得到的一律列（SPEC §4.2「上限」）：上限只擠搆不到的
		if listed >= SIGHT.trees_max and d >= NEAR_M then
			break
		end
		local lvl = level_of({ size = SIGHT.tree_m, detail = SIGHT.fruit_m }, d, cond)
		if lvl >= Sg.RECOGNIZE then
			listed = listed + 1
			local kind, names, zh
			-- 舊的代號「樹#x,z」：快照不再印（由編號取代），只留給舊分派認（island_refs.legacy；待子任務 1 移除）
			local code = string.format("樹#%d,%d", p.x, p.z)
			if core.get_item_group(core.get_node(p).name, "bamboo") > 0 then
				kind, zh = "一叢竹子", "竹子"
				names = { "竹子", "竹叢", code }
				gkeys[#gkeys + 1] = "bamboo"
			elseif lvl >= Sg.IDENTIFY then
				local sp, sp_id = island_items.tree_species(p)
				kind, zh = island_actors.tree_text(p), sp and sp.zh or "樹"
				names = { sp and sp.zh or "樹", code }
				gkeys[#gkeys + 1] = "tree"
				gkeys[#gkeys + 1] = "tree:" .. sp_id
			else
				kind, zh = "一棵樹", "樹"
				names = { "樹", code }
				gkeys[#gkeys + 1] = "tree"
			end
			saw(d, kind .. "（" .. dir_word(p.x - pos.x, p.z - pos.z) .. "，" .. sight_dist(d) .. "）",
				p, names, kind, nil, cell_thing("tree", zh, p, { legacy = code }))
		end
	end

	-- 叫得出名字的灌叢（月桃、黃藤）：最近兩叢；要看得清楚葉子才叫得出名字
	listed = 0
	for _, b in ipairs(island_actors.named_bushes(pos, SIGHT.bushes_m)) do
		local d = vector.distance(pos, b.pos)
		if listed >= SIGHT.bushes_max and d >= NEAR_M then
			break
		end
		if level_of({ size = SIGHT.node_m, detail = SIGHT.leaf_m }, d, cond) >= Sg.IDENTIFY then
			listed = listed + 1
			gkeys[#gkeys + 1] = "bush:" .. b.zh
			saw(d, "一叢" .. b.zh .. (b.fruiting and "，結著果" or "") .. "（" .. dir_word(b.pos.x - pos.x, b.pos.z - pos.z) .. "，" .. sight_dist(d) .. "）",
				b.pos, { b.zh }, "一叢" .. b.zh, nil, cell_thing("bush", b.zh, b.pos))
		end
	end

	-- 礦點、噴氣孔（SPEC §3.5.4）：每一種講看得到的最近那一處；看多遠跟看樹一樣
	for _, o in ipairs(island_actors.ores_seen(pos, sight_r("tree", cond))) do
		gkeys[#gkeys + 1] = o.key
		sight[o.key] = o.zh
		saw(o.d, o.seen .. "（" .. dir_word(o.pos.x - pos.x, o.pos.z - pos.z) .. "，" .. sight_dist(o.d) .. "）"
			.. (o.tail or ""), o.pos, { o.zh }, o.zh, nil, cell_thing("ore", o.zh, o.pos))
	end

	-- 動物與地上的東西（引擎的實體；只有載著的區塊裡才有）
	for _, o in ipairs(core.get_objects_inside_radius(pos, SIGHT.objects_m)) do
		local le = o:get_luaentity()
		local op = le and o:get_pos()
		local sp = op and le._sp and island_animals and island_animals.SPECIES[le._sp]
		if sp then
			-- 動物（外觀級：角色看到的是「一隻鹿」，不是物種資料）
			local lvl, d, vel = animal_look(pos, le, cond)
			if lvl >= Sg.IDENTIFY then
				local what = island_animals.describe(le)
				gkeys[#gkeys + 1] = "animal:" .. le._sp
				sight["animal:" .. le._sp] = what
				st.seen_animals = st.seen_animals or {}
				-- 那一隻的號：有一生的、魚群照牠自己的編號（跟著存檔）；外觀級的物種沒有存檔的身分，
				-- 號記在這一次開機的實體上（重開機重新放的是新的一隻、新的號）
				if not le._id and not le._ref_no then
					le._ref_no = Rf.fresh()
				end
				local ano = le._id and Rf.no(Rf.key.animal(le._id)) or le._ref_no
				st.seen_animals[le._sp] = { x = op.x, y = op.y, z = op.z, t = island_clock.now(),
					zh = sp.zh, going = vel and dir_word(vel.x, vel.z) or nil, no = ano }
				saw(d, what .. "（" .. dir_word(op.x - pos.x, op.z - pos.z)
					.. sight_dist(d) .. "）" .. (vel and "在動" or "停著不動"), op, { sp.zh }, what, vel and Sg.PRI_MOVING or nil,
					thing("animal", ano, sp.zh, op, { id = le._id, sp = le._sp }))
			elseif lvl == Sg.RECOGNIZE then
				-- 看得出是一隻動物，看不出是哪一種
				sight["animal_far"] = "遠處的動物"
				saw_far({ d = d, noun = "動物", unit = "隻", where = where_of(op, d),
					tail = vel and "在動" or nil, pri = Sg.PRI_MOVING }, op, { "動物" }, "那隻動物那裡",
					far_ref("a:" .. tostring(le._id or le), "動物", op))
			elseif lvl == Sg.DETECT then
				far_thing(op, d, vel ~= nil, "a:" .. tostring(le._id or le))
			end
		elseif op and le.name == "__builtin:item" and le.itemstring ~= "" then
			-- 地上的東西。大小照那一堆的重量算（island_sight.size_of_kg）：成堆的遠遠看得到，零散的要走近
			local iname, cnt, used, hw, tool_no = island_items.parse_stack(le.itemstring)
			if iname then
				local lvl, d = item_look(pos, op, iname, cnt, cond)
				local dkey = Rf.key.drop(op, iname)
				if lvl >= Sg.IDENTIFY then
					gitem(iname, d)
					sight[iname] = "地上的" .. island_actors.item_zh(iname)
					-- 號：用過的工具＝那一件自己的號（沒有就發一個、寫回那一件）；其餘＝這一格＋這種東西
					local tool = not island_items.fresh(used, hw)
					if tool and not tool_no then
						tool_no = Rf.fresh()
						le:set_item(island_items.make_stack(iname, cnt, used, hw, tool_no))
					end
					local label = island_items.label(iname, used, hw)
					saw(d, "地上有" .. label
						.. (cnt > 1 and ("×" .. cnt) or "")
						.. "（" .. dir_word(op.x - pos.x, op.z - pos.z) .. sight_dist(d) .. "）", op,
						{ label, island_actors.item_zh(iname) }, sight[iname], nil,
						thing("drop", tool and tool_no or Rf.heap_no(le, dkey, heap_taken), label, op,
							{ name = iname, count = cnt, tool = tool, legacy = island_actors.item_zh(iname) }))
				elseif lvl >= Sg.DETECT then
					far_thing(op, d, false, dkey)
				end
			end
		end
	end

	-- 貨箱（一格大的東西；走近才看得到裡面）
	local crate_inside
	local cpos, cd = crate_seen(pos, cond)
	if cpos then
		gkeys[#gkeys + 1] = "crate"
		sight["crate"] = "貨箱"
		local crate_t = cell_thing("crate", "貨箱", cpos, { on = "裡" })
		local subs = {}
		if cd <= CRATE_LOOK_M then
			local inside = island_crate.numbered(cpos, Rf.fresh)
			for _, it in ipairs(inside) do
				gitem(it.name, cd)
			end
			crate_inside = stored_lines(crate_t, inside, subs)
			if #crate_inside == 0 then
				crate_inside[1] = "（空的）"
			end
		end
		saw(cd, "一個貨箱（" .. dir_word(cpos.x - pos.x, cpos.z - pos.z) .. "，" .. sight_dist(cd) .. "）", cpos, { "貨箱" },
			nil, nil, crate_t, subs)
	end

	-- 牛車（SPEC §3.5.4）：一格大的東西，看不看得到跟箱籃架櫃同一套（store_seen）；走近才看得到車上有什麼
	for _, kpos in ipairs(island_crate.all_near(pos, SIGHT.crate_m, island_cart.is_cart)) do
		if island_actors.store_seen(pos, kpos, cond) then
			local kd = vector.distance(pos, kpos)
			gitem(island_cart.NODE, kd)
			sight[island_cart.NODE] = "牛車"
			local puller = island_actors.cart_pulled(kpos)
			local extra = ""
			-- 牛車會動：號記在車身上（方塊的 meta 跟著車走，island_items/cart.lua）
			local cart_t = thing("cart", Rf.meta_no(kpos), "牛車", kpos, { cls = "cart", on = "上" })
			local subs = {}
			if kd <= CRATE_LOOK_M then
				local inside = island_crate.numbered(kpos, Rf.fresh)
				for _, it in ipairs(inside) do
					gitem(it.name, kd)
				end
				local list = stored_lines(cart_t, inside, subs)
				extra = "，車上" .. (#list > 0 and ("有：" .. table.concat(list, "、")) or "是空的")
			end
			saw(kd, "一輛牛車（" .. dir_word(kpos.x - pos.x, kpos.z - pos.z) .. "，" .. sight_dist(kd) .. "）"
				.. (puller and ("，套著牛" .. (puller == st and "，牽在我手上" or "，有人牽著")) or "，沒有套牛") .. extra,
				kpos, { "牛車" }, nil, nil, cart_t, subs)
		end
	end
	-- 一格大的東西（田、構件、水）現在看得出來的距離，各自夾在掃描範圍裡（sight_r）
	-- 田（整好的地、作物長到哪了）
	if island_farm then
		for _, f in ipairs(island_farm.look(pos, range_within(node_t, Sg.RECOGNIZE, cond, NEAR_M, SIGHT.field_m))) do
			gkeys[#gkeys + 1] = "field"
			sight["field"] = "田"
			local label = f[3]:match("^[^：（]+") -- 「田裡的稻」「整好的空田」「枯死的作物」
			saw(f[1], f[3] .. "，" .. dir_word(f[2].x - pos.x, f[2].z - pos.z)
				.. dist_word(f[1]) .. "）", f[2], { label, "田" }, nil, nil,
				-- 一行講的是一群格子：號＝這一帶＋這種作物（SPEC §4.2「編號」）
				thing("field", Rf.zone_no("field:" .. label, f[2]), label, f[2]))
		end
	end

	-- 擺在地上晾的坯、露天堆燒的柴堆和灰堆（窯和灶是構件，列在下面）：SPEC §4.5「黏土、陶與燒製」
	-- 看多遠跟身邊一個一個列的構件同一把尺
	local site_subs
	local function site_fmt(items, p, zh)
		-- 窯裡、柴堆裡、晾著的每一樣也各有號（那個地方＋那種東西）
		return stored_lines({ no = Rf.cell_no(p), pos = p, zh = zh or "那裡", on = "裡" }, items, site_subs, true)
	end
	site_subs = {}
	for _, s in ipairs(island_firing.look(pos, sight_r("part", cond), site_fmt)) do
		for _, k in ipairs(s.keys) do
			gitem(k, s.d)
		end
		-- 這一行裡面的東西：look 一格一格叫 site_fmt，照位置分回各自那一行
		local subs = {}
		for _, t in ipairs(site_subs) do
			if vector.equals(t.store, s.pos) then
				subs[#subs + 1] = t
			end
		end
		saw(s.d, s.zh .. "（" .. dir_word(s.pos.x - pos.x, s.pos.z - pos.z) .. "，" .. sight_dist(s.d)
			.. (s.state and ("；" .. s.state) or "") .. "）", s.pos, s.names, nil, nil,
			cell_thing("site", s.names[1], s.pos), subs)
	end

	-- 人造構件（看得見誰蓋了什麼）：由近到遠；太多就只講最近的幾個＋總數
	--（原本照搜尋順序取前 6 個，東西兩面牆永遠排不進去）
	local pr = sight_r("part", cond)
	local parts = core.find_nodes_in_area(
		vector.offset(pos, -pr, -PART_SEE.down, -pr), vector.offset(pos, pr, PART_SEE.up, pr),
		{ "group:buildpart" })
	table.sort(parts, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	-- 最近的 parts_max 個之外，伸手搆得到的一律列（SPEC §4.2「上限」）：上限只擠搆不到的
	local parts_listed = 0
	for i = 1, #parts do
		local p = parts[i]
		local d = vector.distance(pos, p)
		if i > SIGHT.parts_max and d >= NEAR_M then
			break
		end
		parts_listed = i
		local ndef = core.registered_nodes[island_nodes.ripen(p)]
		gkeys[#gkeys + 1] = "shelter"
		sight["shelter"] = "搭起來的構件"
		-- 放得了東西的（箱籃架櫃）：走近才看得到裡面、上面有什麼（跟貨箱同一個距離）
		local extra = ""
		local part_t = cell_thing("part", ndef.description, p, { on = island_crate.inside_zh(p) })
		local subs = {}
		if (ndef.groups.crate or 0) > 0 and d <= CRATE_LOOK_M then
			local inside = island_crate.numbered(p, Rf.fresh)
			for _, it in ipairs(inside) do
				gitem(it.name, d)
			end
			local list = stored_lines(part_t, inside, subs)
			extra = "，" .. island_crate.inside_zh(p) .. "面" .. (#list > 0 and ("有：" .. table.concat(list, "、")) or "是空的")
		end
		-- 窯、灶裡擺著的東西（_state_fn 的那一句）：每一樣也有號
		local state_more = ndef._state_fn and ndef._state_fn(p, function(items)
			return stored_lines(part_t, items, subs, true)
		end)
		-- 木牌：走近才看得清刻了什麼（字照刻的人寫的原樣，不加解讀）
		if (ndef.groups.sign or 0) > 0 and d <= island_nodes.SIGN.read_m then
			local text = core.get_meta(p):get_string("text")
			extra = extra .. (text ~= "" and ("，上面刻著「" .. text .. "」") or "，上面沒有字")
		end
		-- 量詞、現在的樣子（開著／關著、燒著火）寫在方塊定義裡（_measure、_state_zh）
		saw(d, "一" .. (ndef._measure or "面")
			.. ndef.description .. "（" .. dir_word(p.x - pos.x, p.z - pos.z) .. sight_dist(d)
			.. ((p.y - pos.y) >= 1.5 and "，高過頭頂" or "")
			.. (ndef._state_zh and ("，" .. ndef._state_zh) or "")
			-- 燒著火的構件（灶）：接著講火的樣子（SPEC §3.5.1 添柴）
			.. ((island_core.fires.is_fire(ndef.name) and ndef._burn_s) and ("，" .. island_nodes.fire_size_zh(p)) or "")
			.. (state_more and ("，" .. state_more) or "")
			.. extra
			.. ((ndef._rain_days and island_weather and island_weather.wall_hits(p) > 0)
				and "，被雨沖得坑坑洞洞" or "") .. "）", p, { ndef.description, "構件" }, ndef.description, nil, part_t, subs)
	end
	if #parts > parts_listed then
		-- 沒一個一個列的：這一行沒有號（它講的不是一樣東西），只附最近那一個的座標
		saw(pr, "附近還有另外 " .. (#parts - parts_listed) .. " 個搭起來的構件，最近的一個在 "
			.. Rf.xyz(parts[parts_listed + 1]), parts[parts_listed + 1],
			{ "構件" }, "搭起來的構件")
	end
	-- 遠處搭起來的東西：查構件的登記表（island_core.structures），一處算一個目標，大小＝√構件數。
	-- 視線看到那一處的邊上為止（牆本身不算擋住自己）
	local site_o = { end_gap = island_core.structures.CELL_M / 2 }
	for _, site in ipairs(island_core.structures.sites()) do
		if vector.distance(pos, site) > SIGHT.site_min_m then
			local lvl, d = look(pos, site, { size = math.sqrt(site.n) * SIGHT.node_m }, cond, nil, site_o)
			if lvl >= Sg.RECOGNIZE then
				sight["site_far"] = "遠處搭起來的構件"
				local sp = { x = site.x, y = site.y, z = site.z }
				saw_far({ d = d, noun = "搭起來的構件", unit = "處", where = where_of(site, d) },
					sp, { "搭起來的構件", "構件" }, "搭起來的構件那裡",
					far_ref(Rf.key.place(site) .. ":site", "搭起來的構件", sp))
			elseif lvl == Sg.DETECT then
				far_thing(site, d, false, Rf.key.place(site) .. ":site")
			end
		end
	end

	-- 身邊的水：一格一格找（「就在旁邊」要跟 island_actors.at_hand 對得上）；更遠的溪與海在「遠處」欄
	-- 上下看的範圍至少跟「伸手搆得到」一樣大
	local wr, wdy = sight_r("water", cond), math.max(3, NEAR_M)
	-- 流水、出水的井：看得到的記下來，離開視線後還認得路（SPEC §4.2「記得的水」、§4.3 移動）；
	-- 記得、走到那裡卻沒看到＝不再記得。跟喝水、裝水自己走過去用的是同一個判斷（known_spot）
	local fw = known_spot(st, pos, "fresh")
	-- 只記得、現在看不到的要變成 nil（不是 false）：下面拿「fw ~= nil」當「流水還看得到」，
	-- false 會被當成看得到，方位欄那句「看過流水的地方在…」就永遠不出來
	fw = fw and fw.seen and fw.pos or nil
	if fw then
		local d = vector.distance(pos, fw)
		gkeys[#gkeys + 1] = "stream"
		sight["stream"] = "流水"
		-- 一行講的是最近那一格水，人一走就換格：號＝這一帶的流水（SPEC §4.2「編號」）
		saw(d, dir_word(fw.x - pos.x, fw.z - pos.z) .. sight_dist(d) .. "有流水", fw, { "流水" }, nil, nil,
			thing("water", Rf.zone_no("fresh", fw), "流水", fw, { water = "fresh" }))
	end
	known_spot(st, pos, "well")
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
		saw(d, "一口" .. ndef.description .. "（" .. dir_word(p.x - pos.x, p.z - pos.z)
			.. sight_dist(d) .. deep .. "）", p, { ndef.description, "井" }, ndef.description, nil,
			cell_thing("well", ndef.description, p))
	end
	-- 炭坑：空的、蓋著土在悶燒的（冒不冒煙、土有沒有被雨沖開，island_items.CHARCOAL.describe）
	for _, p in ipairs(core.find_nodes_in_area(vector.offset(pos, -wr, -3, -wr), vector.offset(pos, wr, 3, wr),
		{ "group:charcoal_pit" })) do
		local d = vector.distance(pos, p)
		local what, state = island_items.CHARCOAL.describe(p)
		gkeys[#gkeys + 1] = "charcoal_pit"
		saw(d, what .. "（" .. dir_word(p.x - pos.x, p.z - pos.z) .. sight_dist(d)
			.. (state and ("，" .. state) or "") .. "）", p, { "炭坑" }, nil, nil, cell_thing("pit", "炭坑", p))
	end
	local sw = island_actors.water_near(pos, wr, island_actors.SEAW, wdy)
	if sw then
		local d = vector.distance(pos, sw)
		gkeys[#gkeys + 1] = "sea"
		sight["sea"] = "大海"
		saw(d, dir_word(sw.x - pos.x, sw.z - pos.z) .. sight_dist(d) .. "是大海", sw, { "大海", "海" }, "大海", nil,
			thing("water", Rf.no("sea"), "大海", sw, { water = "sea" }))
	end
	-- 遠處的地形（SPEC §4.2）：一種一句。身邊已經講過的流水、大海不重複。
	-- 不算「一路走下去時看到的新東西」：山和海一直都在，不該讓人走一段就停一次
	local land_txt, land_at = {}, {}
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
			-- 號：大海只有一個；溪＝那一帶的流水（走近了「看到」欄是同一個號）；其餘＝那一帶的那種地形
			local lp = { x = lm.x, y = lm.y, z = lm.z }
			local lno = lm.key == "sea" and Rf.no("sea") or lm.key == "stream" and Rf.zone_no("fresh", lp)
				or Rf.no(Rf.key.landmark(lm.key, lp))
			local lt = Rf.add(reg, thing(lm.key == "sea" and "water" or lm.key == "stream" and "water" or "landmark",
				lno, LANDMARK_ZH[lm.key], lp, { col = "遠處", recalled = true, legacy = LANDMARK_NAMES[lm.key][1] }))
			lt.line = LANDMARK_ZH[lm.key] .. "在" .. dir_word(lm.x - pos.x, lm.z - pos.z) .. "，" .. sight_dist(d)
			land_txt[#land_txt + 1] = Rf.line(lt, lt.line)
			-- 「遠處」欄的每一行也登記：走路的對象寫它就朝那裡走（SPEC §4.2「走路都認得」）
			land_at[#land_at + 1] = { line = land_txt[#land_txt],
				place = place_of(lp, LANDMARK_NAMES[lm.key]) }
		end
	end
	-- 火：看得出是火的是「一堆火」；其餘的夜裡是火光、白天是煙（同一個方位、同樣遠近的併成一句）
	local fire_near, fires_far, wild = fires_in_view(pos, cond)
	local fire_now = fire_near or wild or fires_far[1] -- 這一輪看到的火裡最近的那一堆
	if fire_near then
		local fire, d = fire_near.pos, fire_near.d
		sight["fire"] = "火"
		-- 看得出是一堆火就看得出火大火小（SPEC §3.5.1 添柴、§4.2）
		-- 燒東西的火堆（石灰堆）近看得出是什麼（節點資料的 _fire_zh），不只是「一堆火」
		local fzh = (core.registered_nodes[core.get_node(fire).name] or {})._fire_zh
		saw(d, "有" .. (fzh or "一堆火") .. "在" .. dir_word(fire.x - pos.x, fire.z - pos.z) .. sight_dist(d)
			.. (fzh and "" or ("，" .. island_nodes.fire_size_zh(fire))), fire, { "火" }, "火", nil,
			cell_thing("fire", fzh or "火", fire, { legacy = "火" }))
	end
	-- 延燒中的火（SPEC §3.5.4）：只講在哪、燒的是什麼
	if wild then
		sight["wildfire"] = "延燒的火"
		gkeys[#gkeys + 1] = "wildfire"
		saw(wild.d, dir_word(wild.pos.x - pos.x, wild.pos.z - pos.z) .. sight_dist(wild.d)
			.. "有一片火在燒，燒的是" .. table.concat(wild.fuels, "、"), wild.pos, { "火" }, "火", nil,
			thing("fire", Rf.zone_no("wildfire", wild.pos), "一片火", wild.pos, { legacy = "火" }))
	end
	local said = {}
	for _, f in ipairs(fires_far) do
		local zh = FAR_FIRE_ZH[f.kind]
		local line = dir_word(f.pos.x - pos.x, f.pos.z - pos.z)
			.. (f.d < FIRE_SIGHT.far_m and far_word(f.d) or "很遠的地方") .. zh[2]
		sight[f.kind] = zh[1]
		if not said[line] then
			said[line] = true
			-- 遠處的火光、煙：號＝那一堆火那一格（走近了看得出是一堆火時是同一個號）；延燒的＝那一帶
			local wildf = f.kind == "wild_glow" or f.kind == "wild_smoke"
			saw(f.d, line, f.pos, { zh[1] }, "有" .. zh[1] .. "的地方", nil,
				thing("fire", wildf and Rf.zone_no("wildfire", f.pos) or Rf.cell_known(f.pos, "fire"), zh[1], f.pos,
					{ far_fire = true, recalled = true }))
		end
	end
	if fire_now then
		gkeys[#gkeys + 1] = "fire"
		-- 最後看到火的地方（SPEC §4.2）：離開視線後方位欄還講得出來
		st.fire_seen = { x = fire_now.pos.x, y = fire_now.pos.y, z = fire_now.pos.z, t = island_clock.now(),
			zh = fire_now.kind and FAR_FIRE_ZH[fire_now.kind][1] or "火" }
		-- 記得的那一堆火的號（方位欄印它）
		st.fire_seen.no = (fire_now == wild or fire_now.kind == "wild_glow" or fire_now.kind == "wild_smoke")
			and Rf.zone_no("wildfire", fire_now.pos) or Rf.cell_known(fire_now.pos, "fire")
	end
	-- 方位欄：認得的地方各在哪一邊
	-- 跟「看到」欄一樣，每一句講的地方和叫法都登記：走路的對象寫那個叫法就走得回去（SPEC §4.2「走路都認得」）
	local places, recall = {}, {}
	-- ref＝記得的那樣東西（號是它本來的號；座標是記得的地方，不是它現在在哪）
	local function knew(text, p, names, zh, ref)
		if ref then
			ref.recalled, ref.col, ref.line = true, "方位", text
			Rf.add(reg, ref)
			text = Rf.line(ref, text)
		end
		places[#places + 1] = text
		recall[#recall + 1] = { line = text, place = { pos = p, names = names, zh = zh or names[1] } }
	end
	if st.crate then
		-- 跟「看到」欄同一把尺（dist_word）：那一欄說幾步外，這裡就不說就在旁邊
		local d = vector.distance(pos, st.crate)
		knew(d < NEAR_M and "我們的貨箱就在旁邊"
			or ("我們的貨箱在" .. dir_word(st.crate.x - pos.x, st.crate.z - pos.z) .. "，" .. far_word(d)),
			st.crate, { "我們的貨箱", "貨箱" }, nil,
			thing("crate", Rf.cell_known(st.crate, "crate"), "我們的貨箱", st.crate, { legacy = "貨箱" }))
	elseif st.origin then
		knew("上岸的地方在" .. dir_word(st.origin.x - pos.x, st.origin.z - pos.z)
			.. far_word(vector.distance(pos, st.origin)), st.origin, { "上岸的地方" }, nil,
			thing("place", Rf.no(Rf.key.place(st.origin)), "上岸的地方", st.origin))
	end
	-- 流水、井還看得到的時候「看到」欄已經有了，這裡只講看不到之後
	for _, k in ipairs({ { "stream", "看過流水的地方" }, { "well_seen", "看過井的地方" } }) do
		local m = st[k[1]]
		-- 遠遠看到的溪（「遠處」欄）也算還看得到
		if m and vector.distance(pos, m) > wr and not (k[1] == "stream" and stream_in_view) then
			knew(k[2] .. "在" .. dir_word(m.x - pos.x, m.z - pos.z) .. "，" .. far_word(vector.distance(pos, m)),
				m, { k[2] }, nil,
				k[1] == "stream" and thing("water", Rf.zone_no("fresh", m), k[2], m, { water = "fresh" })
					or thing("well", Rf.cell_known(m, "well"), k[2], m))
		end
	end
	-- 最後看到的人：認得、現在不在視線裡的，講他親眼看到的最後位置
	local gone = {}
	for id, rec in pairs(st.seen or {}) do
		if not in_view[id] and st.known[id] and not (st.dead_seen and st.dead_seen[id]) then
			if vector.distance(pos, rec) < SEEN_FORGET_M then
				-- 走到那裡了、人不在：不管是專程去找還是順路經過，他都不再知道那個人在哪。
				-- 正在專程去找他的，下一段路要回報「走到了、沒看到他」，所以記一下是剛剛才失去線索的
				st.seen[id] = nil
				st.lost_track = st.lost_track or {}
				st.lost_track[id] = true
			else
				gone[#gone + 1] = { id = id, rec = rec }
			end
		end
	end
	table.sort(gone, function(a, b)
		return (a.rec.t or 0) > (b.rec.t or 0)
	end)
	for i = 1, math.min(SEEN_MAX, #gone) do
		local rec = gone[i].rec
		local d = vector.distance(pos, rec)
		local label = st.known[gone[i].id]
		knew("最後看到" .. label .. "是在"
			.. dir_word(rec.x - pos.x, rec.z - pos.z) .. "，" .. far_word(d)
			.. (rec.going and ("，那時他正往" .. rec.going .. "走") or "")
			.. (rec.looks and ("，那時他看起來" .. rec.looks) or ""), rec, { label }, "最後看到" .. label .. "的地方",
			thing("person", Rf.no(Rf.key.person(gone[i].id)), label, { x = rec.x, y = rec.y, z = rec.z }, { id = gone[i].id }))
	end
	-- 看過的遺體（認得出是誰的）：現在不在視線裡的，講它在哪
	local bodies = {}
	for id, rec in pairs(st.dead_seen or {}) do
		if not remains_in_view[id] and st.known[id] then
			bodies[#bodies + 1] = { vector.distance(pos, rec), st.known[id] .. "的遺體在"
				.. (vector.distance(pos, rec) < 6 and "這附近"
					or (dir_word(rec.x - pos.x, rec.z - pos.z) .. "，" .. far_word(vector.distance(pos, rec)))),
				rec, st.known[id], id }
		end
	end
	table.sort(bodies, function(a, b)
		return a[1] < b[1]
	end)
	for i = 1, math.min(SEEN_MAX, #bodies) do
		local bp = bodies[i][3]
		knew(bodies[i][2], bp, { bodies[i][4] .. "的遺體", bodies[i][4] }, bodies[i][4] .. "的遺體那裡",
			thing("remains", Rf.no(Rf.key.remains(bodies[i][5])), bodies[i][4] .. "的遺體", { x = bp.x, y = bp.y, z = bp.z },
				{ id = bodies[i][5] }))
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
		knew("最後看到" .. rec.zh .. "是在"
			.. (d < 6 and "這附近" or (dir_word(rec.x - pos.x, rec.z - pos.z) .. "，" .. far_word(d)))
			.. (rec.going and ("，那時牠往" .. rec.going .. "跑") or ""), rec, { rec.zh }, "最後看到" .. rec.zh .. "的地方",
			-- 舊存檔裡記得的動物沒有號：這一行就沒有號（下次再看到就有了）
			rec.no and thing("animal", rec.no, rec.zh, { x = rec.x, y = rec.y, z = rec.z }) or nil)
	end
	-- 最後看到的火：現在看不到任何火才講。過了一天、或人已經走到那裡卻沒有火，就不再記得
	local fs = st.fire_seen
	if fs and not fire_now then
		local d = vector.distance(pos, fs)
		if island_clock.now() - fs.t > FIRE_SIGHT.seen_s or d < FIRE_SIGHT.forget_m then
			st.fire_seen = nil
		else
			knew("最後看到" .. fs.zh .. "是在" .. dir_word(fs.x - pos.x, fs.z - pos.z)
				.. "，" .. far_word(d), fs, { fs.zh, "火" }, "最後看到" .. fs.zh .. "的地方",
				fs.no and thing("fire", fs.no, fs.zh, { x = fs.x, y = fs.y, z = fs.z }, { legacy = "火" }) or nil)
		end
	end
	if #places == 0 then
		places = nil
	end

	-- 人泡在水裡時，最要緊的是岸在哪（只看得到「旁邊是大海」會往外海游——陳石事件二）
	if st.in_water then
		local land = island_actors.shore_near(pos, range_within(node_t, Sg.RECOGNIZE, cond, SHORE_MIN, SHORE_NEAR))
		if land then
			saw(0, "露出水面的岸在" .. dir_word(land.x - pos.x, land.z - pos.z)
				.. dist_word(vector.distance(pos, land)), land, { "岸" }, nil, Sg.PRI_PERSON,
				thing("ground", Rf.no(Rf.key.ground("岸", land)), "岸", land))
		elseif island_seen(pos, cond) then
			-- 島中央的山有 150 公尺高，在海上看得到（島心在原點，D27）
			saw(0, "看得到島，在" .. dir_word(-pos.x, -pos.z) .. "很遠的地方", { x = 0, y = pos.y, z = 0 }, { "島" },
				nil, Sg.PRI_PERSON, thing("landmark", Rf.no(Rf.key.landmark("island")), "島", { x = 0, y = pos.y, z = 0 },
					{ recalled = true }))
		else
			saw(0, "四周都是水，看不到岸", false, nil, nil, Sg.PRI_PERSON)
		end
	end
	-- 彙整與上限（SPEC §4.2 快照長度）：遠處只看得出一類的先併句、取最要緊的幾句；
	-- 整欄超過上限時人優先、會動的其次，留下來的由近到遠排
	for _, e in ipairs((Sg.pick(Sg.group(far), SIGHT.far_max))) do
		seen[#seen + 1] = e
	end
	-- 伸手搆得到的一律留著（SPEC §4.2「上限」）：上限只擠搆不到的——留下來的才有號，擠掉搆得到的等於他摸得到卻指不了
	local at_hand = 0
	for _, e in ipairs(seen) do
		if e[1] < NEAR_M then
			e[3], at_hand = PRI_AT_HAND, at_hand + 1
		end
	end
	local seen_txt = {}
	st.sight_at = {} -- 這一份「看到」欄每一行講的地方（走路的對象用；測試也拿它查有沒有漏登記）
	for i, e in ipairs((Sg.pick(seen, math.max(SIGHT.seen_max, at_hand)))) do
		local text = e[2]
		-- 這一行留下來了：它講的那樣東西、裡面的每一樣，登記進這一份快照的號
		local ref = e[5] or (e[4] and e[4].thing)
		if ref then
			ref.col, ref.line = ref.col or "看到", text
			Rf.add(reg, ref)
			text = Rf.line(ref, text)
		end
		for _, sub_t in ipairs(e[6] or {}) do
			Rf.add(reg, sub_t)
		end
		seen_txt[i] = text
		st.sight_at[i] = { line = text, place = e[4] }
	end
	st.far_nos = far_now
	st.far_at = land_at -- 「遠處」欄每一行講的地方
	st.recall_at = recall
	-- 貨箱那一行被上限擠掉時（不會發生在搆得到的距離），「貨箱裡」欄的號還是要能用：那一欄照樣印出來了
	if crate_inside then
		for _, e in ipairs(seen) do
			if e[5] and e[5].kind == "crate" then
				for _, sub_t in ipairs(e[6] or {}) do
					sub_t.col = "貨箱裡"
					Rf.add(reg, sub_t)
				end
			end
		end
	end

	-- 身上的每一行（SPEC §4.2）：沒用過的同一種併成一行（這個人＋這種東西一個號；穿著的與沒穿的分開），
	-- 用過的工具一件一行、一件一個號，號跟著那一件走。工具看得出用了多少（「斧頭（用舊了 4/10）」；SPEC §4.6）
	local held = {}
	do
		local order, by = {}, {}
		for _, it in ipairs(st.held) do
			local tool = not island_items.fresh(it.used, it.hw)
			local k = tool and ("#" .. Rf.tool_no(it)) or (it.name .. (it.worn and ":worn" or ""))
			local t = by[k]
			if not t then
				local label = island_items.label(it.name, it.used, it.hw)
				local note = island_items.worn_note(it) -- 穿戴類的註明穿著沒有（SPEC §3.5.1「穿戴」）
				t = thing("held", tool and it.no or Rf.no(Rf.key.held(me_no, it.name, it.worn)),
					label, pos, { name = it.name, owner = st.id, tool = tool, worn = it.worn and true or nil, count = 0,
						col = "身上", label = note and (label .. "〔" .. note .. "〕") or label,
						legacy = island_actors.item_zh(it.name) })
				by[k] = t
				order[#order + 1] = t
			end
			t.count = t.count + (it.count or 1)
		end
		for i, t in ipairs(order) do
			t.line = t.label .. (t.count > 1 and ("×" .. t.count) or "")
			t.pos = nil -- 身上的東西不附座標（就在自己身上）
			Rf.add(reg, t)
			held[i] = Rf.line(t, t.line)
		end
	end
	local carcass_zh = island_actors.carried_carcass_zh(st) -- 扛著的屍體（SPEC §3.6）
	if carcass_zh then
		local t = Rf.add(reg, thing("carcass", carcass_no(st.carcass), island_carcass.describe(st.carcass,
			island_carcass.stage_of(st.carcass)), nil, { id = st.carcass.id, sp = st.carcass.sp, col = "身上",
			carried = st.id, line = carcass_zh }))
		held[#held + 1] = Rf.line(t, carcass_zh)
	end
	local carrying = island_family.carrying_text(st, st)
	if carrying then
		-- 抱著的孩子是人：印他的號（好幾個就照順序都印）
		local tags = {}
		for _, c in ipairs(island_family.carried(st)) do
			local t = Rf.add(reg, thing("person", Rf.no(Rf.key.person(c.id)), st.known[c.id] or island_family.stranger_word(c),
				nil, { id = c.id, col = "身上", line = carrying, legacy = st.known[c.id] or "孩子" }))
			tags[#tags + 1] = Rf.tag(t.no)
		end
		held[#held + 1] = table.concat(tags, " ") .. " " .. carrying
	end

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
	local carried = island_actors.open_water_held(st)
	if carried then
		body_feel[#body_feel + 1] = island_items.CARRY.feel_zh:format(carried.short or carried.zh)
	end
	local leading = island_actors.leading_text(st)
	if leading then
		body_feel[#body_feel + 1] = leading
	end
	if island_actors.is_heavy(st) then
		body_feel[#body_feel + 1] = "身上背的東西很重"
	end
	-- 懷孕、有奶：只有身體的感覺，沒有診斷（SPEC §4.7）
	for _, f in ipairs(island_family.feelings(st)) do
		body_feel[#body_feel + 1] = f
	end
	-- 「自己」欄（SPEC §4.2）：初始事實。沒有這些資料的（測試假人）就沒有這一欄
	-- 第一行印自己的編號與腳下那一格（SPEC §4.2「自己」欄，D70）：替自己止血寫它；擺、挖、生火要算落點，得知道自己在哪
	local self_t = Rf.add(reg, thing("self", me_no, "自己", pos, { id = st.id, col = "自己", legacy = "自己" }))
	local me
	if not st.sex then
		me = { Rf.line(self_t, st.name or "") } -- 沒有這些資料的（測試假人）只有這一行
	end
	if st.sex then
		me = { Rf.line(self_t, ("%s，%s，%s"):format(st.named == false and "還沒有名字" or st.name, st.sex,
			island_actors.age_text(st))) }
		self_t.line = me[1]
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
			me[#me + 1] = (st.mates_title or "同船來的人（一起出發、一路同船，彼此都認識）") .. "：" .. table.concat(list, "、")
		end
		local kids = island_family.children_text(st)
		if kids then
			me[#me + 1] = "你生的孩子：" .. kids
		end
	end
	local wake = danger or st.wake or "（無）"
	if st.note and not danger then
		wake = (st.wake and (st.wake .. "；") or "") .. st.note
	end
	local ground_txt, ground_where, ground_marks
	if not st.in_water or st.on_bottom then
		ground_txt, ground_where, ground_marks = terrain(pos,
			range_within(node_t, Sg.RECOGNIZE, cond, TERRAIN_MIN_RANGE, WALK_STEP))
	end
	-- 地勢欄講到的每一格地（腳下、別種地面、深水、陡升、陡降）：號＝那一帶的那種地（SPEC §4.2「編號」），座標是地面那一格
	for _, m in ipairs(ground_marks or {}) do
		local t = Rf.add(reg, thing("ground", Rf.no(Rf.key.ground(m.zh, m.pos)), m.zh, m.pos,
			{ col = "地勢", line = ground_txt[m.i], recalled = true }))
		ground_txt[m.i] = Rf.line(t, ground_txt[m.i])
	end
	st.refs_seen = reg
	st.ground_seen = ground_where
	st.sight = sight
	-- 「通則」欄（SPEC §4.2、附錄 G）：物品附整條（附過的隔一陣子才再附），其餘各一句。
	-- 這裡只算不記：哪幾條真的送到了大腦，由送的那一邊回頭記（guide_delivered）——
	-- 快照不只大腦在拿（走路途中、自動測試），拿一次就記一次的話，還沒送出去的條目會被當成附過了。
	-- 這一份附了哪幾條先放在 st.guide_pending（跟 st.sight 一樣是「最近一份快照」的東西，不存檔）
	local guide_lines
	if island_guide then
		guide_lines, st.guide_pending = island_guide.turn(gkeys, { held = gheld, dist = gdist,
			sent = st.guide_sent, turn = (st.guide_turn or 0) + 1 })
	end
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
		["通則"] = guide_lines,
		["查到的通則"] = st.guide_recent and #st.guide_recent > 0 and st.guide_recent or nil,
		["方位"] = places,
		["聽到"] = or_none(st.heard),
		["記得"] = or_none(st.memory),
		["剛剛"] = wake,
	}
	return snap
end

-- 這一份快照送到大腦了：記下這一次附了哪幾條物品的條目（SPEC §4.2「通則」欄：附過的隔一陣子才再附）。
-- keys＝送出去的那一份快照算出來的 st.guide_pending（送的人在拿快照的當下抄下來）
function island_actors.guide_delivered(st, keys)
	local keep = island_guide.CFG.resend_turns
	st.guide_turn = (st.guide_turn or 0) + 1
	local sent = st.guide_sent or {}
	for _, k in ipairs(keys or {}) do
		sent[k] = st.guide_turn
	end
	-- 過了期限的不留：這張表跟著人存檔
	for k, t in pairs(sent) do
		if st.guide_turn - t >= keep then
			sent[k] = nil
		end
	end
	st.guide_sent = sent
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
-- 自己做的箱、籃、袋、架、櫃也一樣（「米 竹籃」「曬架上的魚」）：第三個回傳值＝指名的是哪一種方塊
-- （寫了好幾種就認最後面那一個：「把竹籃放進貨箱」放東西的地方是貨箱）；只寫「箱子」「箱」＝哪一種都行（nil）
local store_names
local function split_crate(text)
	text = text or ""
	if not store_names then
		store_names = {}
		for name, def in pairs(core.registered_nodes) do
			if def.groups and (def.groups.crate or 0) > 0 then
				store_names[#store_names + 1] = { name = name, zh = def.description }
			end
		end
	end
	local kind, zh, at
	for _, s in ipairs(store_names) do
		local from, last = 1, nil
		while true do
			local i = text:find(s.zh, from, true)
			if not i then
				break
			end
			last, from = i, i + 1
		end
		if last and (not at or last > at) then
			kind, zh, at = s.name, s.zh, last
		end
	end
	if not kind and not text:find("箱", 1, true) then
		return text, false
	end
	local words = { "放進", "放到", "貨箱裡的", "箱子裡的", "貨箱裡", "箱子裡", "貨箱", "箱子", "箱" }
	if kind and kind ~= island_crate.NODE then
		-- 只拿掉指名的那一種的名字：「把竹籃放進貨箱」的「竹籃」是要放的東西，要留著
		words = { "放進", "放到", zh .. "裡面的", zh .. "上面的", zh .. "裡的", zh .. "上的",
			zh .. "裡面", zh .. "上面", zh .. "裡", zh .. "上", zh }
	end
	for _, w in ipairs(words) do
		local i, j = text:find(w, 1, true)
		while i do
			text = text:sub(1, i - 1) .. text:sub(j + 1)
			i, j = text:find(w, 1, true)
		end
	end
	return text, true, kind
end
-- near 用的篩選：只要指名的那一種（沒指名＝都行）
local function store_kind(kind)
	return kind and function(p)
		return core.get_node(p).name == kind
	end or nil
end

-- 走到一樣東西旁邊要站的位置（離它 standoff 公尺）；已經在旁邊回 nil
local side_of
function island_actors.side_of(pos, at, standoff)
	local dx, dz = pos.x - at.x, pos.z - at.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d <= standoff + 0.3 then
		return nil
	end
	return { x = at.x + dx / d * standoff, y = pos.y, z = at.z + dz / d * standoff }
end
side_of = island_actors.side_of
-- 貨箱已經「就在旁邊」（NEAR_M，跟快照同一把尺）＝不用走，回 nil
local function crate_side(pos, cpos)
	if vector.distance(pos, cpos) < NEAR_M then
		return nil
	end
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
-- strict＝對象裡要有那樣東西的完整名字才算（走路用：「水」是去溪邊，不是去水囊那裡）。
-- 只找看得到的（跟「看到」欄同一套距離與光線，SPEC §4.3「自動走過去」）；r＝最遠找多遠（公尺）
local ITEM_REACH_M = CRATE_REACH_M -- 拿取：這麼近、看得到的地上的東西會自己走過去（公尺；跟貨箱同一個距離）
local function nearest_item_drop(pos, want, strict, r)
	local drops = {}
	local cond = sight_cond()
	for _, o in ipairs(core.get_objects_inside_radius(pos, r or ITEM_REACH_M)) do
		local le = o:get_luaentity()
		local op = o:get_pos()
		if op and le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local iname, cnt = island_items.parse_stack(le.itemstring)
			if iname and item_seen(pos, op, iname, cnt, cond) then
				drops[#drops + 1] = { at = op, name = iname, d = vector.distance(pos, op) }
			end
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

-- 這個人已經死了、而且說話的人親眼認出過他的遺體（SPEC §4.3 說話、給）：
-- 世界照他知道的事實講「已經死了」，不再用對活人的講法（「不在聽得到的地方」）。
-- 還沒看過遺體的人不知道他死了，照舊去找、找不到（世界不替他揭曉）
-- 回傳他的稱呼；不是這種情況＝nil。重開機後死者已不在角色表裡，所以照「看過的遺體」那張表認稱呼
local function known_dead(st, text)
	if not text or text == "" or not st.dead_seen then
		return nil
	end
	local alive = find_person(st, text)
	if alive and not alive.dead then
		return nil -- 對象指的是活著的人（稱呼互相包住時，活人那個更貼）
	end
	local best
	for id in pairs(st.dead_seen) do
		local label = st.known[id]
		if label and text:find(label, 1, true) and (not best or #label > #best) then
			best = label
		end
	end
	return best
end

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
-- 回傳 "here"＝他已經就在旁邊（NEAR_M）；"going"＝安排好了（或已經回報走不了）；
-- "lost"＝到了最後看到他的地方卻沒看到；"unknown"＝不知道他在哪。走過去停在他前面 PERSON_STANDOFF_M
local APPROACH_LEGS = 16 -- 最多接幾段（一段 25 m；16 段＝400 m）
local function approach(st, pos, other, intent)
	local label = st.known[other.id] or island_family.stranger_word(other)
	local op = island_actors.pos_of(other)
	local goal, near
	if op and sees_person(st, pos, other, op, sight_cond()) then
		if vector.distance(pos, op) < NEAR_M then
			return "here"
		end
		goal, near = op, PERSON_STANDOFF_M
	else
		local rec = st.seen and st.seen[other.id]
		if not rec then
			if st.lost_track and st.lost_track[other.id] then
				st.lost_track[other.id] = nil -- 剛走到最後看到他的地方（快照那邊已經把線索拿掉了）
				return "lost"
			end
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
		wet and { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done_wake = "走到水邊停下了，再往前水很深" }
		or { now = true, done = function(st2)
			island_actors.apply_intent(st2, again)
		end })
	return "going"
end

island_actors.approach = approach
-- 走向 known_spot 找到的地方（SPEC §4.3「自動走過去」）：
-- 看得到＝走到它旁邊（go_beside；kinds、zh 同 go_beside），到了搆得到就做 then_act；
-- 記得的、遠處才看得到的＝朝那裡走一段（最多 WALK_STEP，停在離它 STANDOFF_M 的地方），
-- 走完 redo(st2) 從頭再判斷一次——看得到了就走到旁邊，不在了 known_spot 會忘掉它、照實回報
local function go_known(st, pos, where, kinds, zh, then_act, redo)
	if where.seen then
		go_beside(st, pos, where.pos, kinds, zh, then_act)
		return
	end
	local goal = where.pos
	local ox, oz = goal.x - pos.x, goal.z - pos.z
	local d = math.sqrt(ox * ox + oz * oz)
	local step = math.min(d - STANDOFF_M, WALK_STEP)
	st.fetch_legs = (st.fetch_legs or 0) + 1
	if st.fetch_legs > APPROACH_LEGS or step < 0.5 then
		-- step 不夠＝水平上已經到了、只是高低差大（known_spot 量的是直線距離，還沒把它忘掉）
		st.wake = step < 0.5 and ("已經在" .. where.zh .. "了") or ("走了好長一段路，還是沒走到" .. where.zh)
		st.act = { kind = "idle" }
		return
	end
	local can, wet = dry_reach(st, pos, ox / d, oz / d, step)
	if can < 1 then
		st.wake = "往" .. where.zh .. "是深水，沒有往前走"
		st.act = { kind = "idle" }
		return
	end
	island_actors.walk_to(st, { x = pos.x + ox / d * can, y = pos.y, z = pos.z + oz / d * can },
		wet and { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done_wake = "走到水邊停下了，再往前水很深" }
		or { now = true, done = function(st2)
			local p2 = st2.obj:get_pos()
			if not p2 then
				return
			end
			-- 一段走下來靠近不到一半（最多要求 KNOWN_WALK_MIN_GAIN）＝被擋住了
			local d2 = math.sqrt((goal.x - p2.x) ^ 2 + (goal.z - p2.z) ^ 2)
			if st2.wake or d - d2 < math.min(KNOWN_WALK_MIN_GAIN, can / 2) then
				st2.wake = st2.wake or ("往" .. where.zh .. "走了一段，前面不好走，還沒到")
				return
			end
			redo(st2)
		end })
end
island_actors.go_known = go_known

-- 同一個意圖走完一段之後再下一次（不重記、不重說）
local function redo_intent(intent)
	local again = {}
	for k, v in pairs(intent) do
		again[k] = v
	end
	again.after_speaking, again.remember, again.say = true, nil, nil
	return function(st2)
		island_actors.apply_intent(st2, again)
	end
end

-- 走路的對象是快照裡講到的哪一樣東西（SPEC §4.2「走路都認得」）：先看「看到」欄，再看「方位」欄；
-- 對象裡出現的叫法取最長的，一樣長取近的。先重看一次（人可能已經走動了，要的是現在看得到的）。
-- 回傳 { pos, zh, seen＝在「看到」欄 }；對不上＝nil
local function named_place(st, pos, target)
	island_actors.snapshot(st)
	local lists = { st.sight_at or {}, st.far_at or {}, st.recall_at or {} }
	-- 對象整行照抄快照的那一行：就是那一行講的那一個。同一種東西看得到兩個時（南邊、西邊各一叢月桃）
	-- 只比叫法會一律落到最近的那一個，抄了「西，不遠處」那一行卻往南走
	for pass, list in ipairs(lists) do
		for _, e in ipairs(list) do
			if e.place and e.line and e.line ~= "" and target:find(e.line, 1, true) then
				return { pos = e.place.pos, zh = e.place.zh, seen = pass == 1 }
			end
		end
	end
	-- 「看到」欄、「遠處」欄、「方位」欄；只有第一種是走得到旁邊的（其餘朝那裡走一段再看）
	for pass, list in ipairs(lists) do
		local best, bl, bd
		for _, e in ipairs(list) do
			local pl = e.place
			for _, n in ipairs(pl and pl.names or {}) do
				if n ~= "" and target:find(n, 1, true) then
					local d = vector.distance(pos, pl.pos)
					if not bl or #n > bl or (#n == bl and d < bd) then
						best, bl, bd = { pos = pl.pos, zh = pl.zh, seen = pass == 1 }, #n, d
					end
				end
			end
		end
		if best then
			return best
		end
	end
end
island_actors.named_place = named_place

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
	-- 倒在地上不省人事的人什麼都做不了（SPEC §4.1 受傷與失血）：意圖作廢
	if st.act.kind == "down" then
		return
	end
	-- 編號只認這一次輸入裡出現的（SPEC §4.3，D70）：新的決定照最近送出去的那一份快照；
	-- 小腦自己接的下一段（after_speaking）還是照原本那一份
	if not intent.after_speaking then
		island_refs.adopt(st)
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
		-- wait：只是多等一段時間才知道結果，不算在做那個動作（端著的水不會因此灑，SPEC §3.5.1）
		st.act = { kind = "busy", effort = island_actors.EFFORT.wait, real = true, wait = true, state = "stand", done_wake = st.wake,
			left = math.min(RETRY_MAX_REAL_S, RETRY_STEP_REAL_S * (st.instant_n - 2)) }
	end
end

dispatch = function(st, intent)
	st.wake = nil
	st.note = nil
	if not intent.after_speaking then
		st.called = nil
		st.heard = {} -- 說話期間聽到的還沒給大腦看過，不能清
		st.fetch_legs = 0 -- 新的決定：自己走向記得的地方（go_known）重新算段數
	end
	if intent.remember and intent.remember ~= "" then
		island_actors.remember(st, intent.remember)
	end
	local pos = st.obj:get_pos()
	if not pos then
		return -- 實體不在（剛死、區塊卸載）：意圖作廢，絕不能讓它炸掉 server
	end
	island_actors.load_sight(pos)
	-- 【舊路徑，待子任務 1–3 移除】欄位裡的編號、count、at、text、做#n 先翻成舊分派看得懂的名字（island_refs.legacy）；
	-- 編號不在這一次輸入裡、東西已經不在＝當場回報、不執行。每個動作改成 island_refs.query 之後就不再經過這裡
	local bridged, refused = island_refs.legacy(st, intent)
	if not bridged then
		st.wake = refused
		st.act = { kind = "idle" }
		island_actors.log_event(st, "打算：" .. (intent.action or "") .. "；" .. refused)
		return
	end
	intent = bridged
	local act = intent.action or ""
	local target = intent.target or ""
	st.doing = act -- 手上在做哪一個動作（端著的水灑不灑查 island_items.CARRY 用）

	-- 退避統計：連續觀察、連續歇著各算各的（SPEC §4.3 兩條各自計數）——
	-- 共用一個數的話，看了三次再歇，第一次歇就被當成連續歇了好幾次
	if act == "observe" then
		st.observe_streak, st.rest_streak = (st.observe_streak or 0) + 1, 0
	elseif act == "rest" then
		st.observe_streak, st.rest_streak = 0, (st.rest_streak or 0) + 1
	else
		st.observe_streak, st.rest_streak = 0, 0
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
		local gone = known_dead(st, intent.to)
		local listener = not gone and find_person(st, intent.to) or nil
		if listener and island_family.is_small(listener) then
			listener = nil -- 對還不會說話的孩子說話：不必等他聽懂
		end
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
		if gone then
			st.act.done_wake = "話說完了；" .. gone .. "已經死了"
		elseif listener and not heard_by[listener.id] then
			st.act.done_wake = "話說完了；" .. st.known[listener.id] .. "不在聽得到的地方"
		elseif n == 0 then
			st.act.done_wake = "話說完了；附近沒有人聽到"
		end
		-- 替孩子取名（SPEC §4.7）：孩子要在聽得到的地方；聽到這句話的人從此這樣叫他
		if (intent.name_child or "") ~= "" then
			local child = island_family.find_child(st, intent.to) or island_family.find_child(st, target)
			local cp = child and island_actors.pos_of(child)
			if cp and vector.distance(pos, cp) <= island_actors.HEAR_M
				and island_family.name_child(st, child, intent.name_child, heard_by) then
				island_actors.add_note(st, "從此叫那個孩子「" .. st.known[child.id] .. "」")
			else
				island_actors.add_note(st, "身邊沒有可以取名的孩子，名字沒有取成")
			end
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

	-- 【新路徑，D70】已經照 SPEC §4.3「每個動作的欄位」改好的動作登記在 island_actors.ACT：
	-- 模型寫的原樣（編號）直接交給它，不走下面照名字認對象、自動走過去的分支
	local handler = island_actors.ACT[act]
	if handler then
		return handler(st, intent)
	end

	if act == "walk" then
		local tx, tz = parse_tree_ref(target)
		if tx then
			island_actors.walk_to(st, { x = tx, y = pos.y, z = tz }, nil)
			return
		end
		-- 目的地寫的是編號或座標（SPEC §4.3 移動，D70）：就是那一樣、那一格，不照名字找
		local goal = island_refs.walk_goal(st, intent)
		if goal and goal.err then
			st.wake = goal.err
			st.act = { kind = "idle" }
			return
		end
		-- 認得的人：看得到就走向他，看不到就走向最後看到他的地方（SPEC §4.3 移動）
		-- 【舊路徑，待子任務 1 移除】沒寫編號時照稱呼找人（find_person）
		local person = goal and goal.person or not goal and find_person(st, target)
		-- 對象寫了已經看過遺體的那個人的稱呼：走回那具遺體那裡（做法在下面 walk_known）。
		-- 對象先清掉，不然名字裡的字會被後面當成別的意思（「林阿水」的「水」＝去溪邊）
		local walk_again = target -- 還沒走到、接下一段時要重下的對象（原文）
		local body_at, body_zh
		for id, rec in pairs(not goal and st.dead_seen or {}) do
			if st.known[id] and target:find(st.known[id], 1, true) then
				body_at, body_zh = rec, st.known[id] .. "的遺體那裡"
				target = ""
				break
			end
		end
		if person and not body_at then
			local how = approach(st, pos, person, intent)
			local label = st.known[person.id] or (goal and goal.thing.zh) or "他"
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
		-- 「陌生男人」「陌生女孩」也是在叫陌生人（快照裡就是這樣講的）
		if target:find("陌生", 1, true) or target:find("那個人", 1, true) or target:find("人影", 1, true) then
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
				-- 停在一臂之外，不走進對方身體（不然會踩到對方頭上）；已經就在旁邊就不走
				if nd >= NEAR_M then
					island_actors.walk_to(st, vector.add(near, vector.multiply(vector.direction(near, pos), PERSON_STANDOFF_M)), nil)
				else
					st.wake = "就在那個陌生人身邊"
					st.act = { kind = "idle" }
				end
				return
			end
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
				wake and { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done_wake = wake } or nil)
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
		local function walk_redo(st2)
			island_actors.apply_intent(st2, { action = "walk", target = walk_again, after_speaking = true })
		end
		-- 走到看得到的一樣東西旁邊（停在離它 standoff 的地方；遠的一段一段走過去）
		local function walk_beside(at, zh, standoff, seen_it)
			-- 看得到、而且已經「就在旁邊」（NEAR_M，跟快照同一把尺，SPEC §4.2）＝不用走：
			-- 不然站在 2.6 m 的人會被當成還要再走 1.2 m，又因為那一小段太短被講成「已經在貨箱了」
			local side = not (seen_it and vector.distance(pos, at) < NEAR_M) and side_of(pos, at, standoff)
			if side then
				walk_known(side, zh)
			else
				st.wake = "已經在" .. zh .. (seen_it and "旁邊了" or "了")
				st.act = { kind = "idle" }
			end
		end
		if goal then
			-- 編號：走到那樣東西旁邊（看得到的停在旁邊；記得的走到記得的地方）。座標：走到那一格
			if goal.coord then
				walk_known(goal.pos, goal.zh)
			else
				walk_beside(goal.pos, goal.zh, goal.standoff, goal.seen)
			end
			return
		end
		-- 【舊路徑，待子任務 1 移除】以下照名字找目的地
		-- 看得到的地上的東西：走到它旁邊（成堆的遠遠看得到，也走得過去）
		local item_at = target ~= "" and nearest_item_drop(pos, target, true, SIGHT.objects_m)
		if item_at then
			if vector.distance(pos, item_at) >= NEAR_M then
				walk_known(item_at, "那樣東西那裡")
			else
				st.wake = "那樣東西就在旁邊"
				st.act = { kind = "idle" }
			end
			return
		end
		-- 井、溪邊、水邊、海邊：看得到的走到水邊；看不到、但記得的一路走回去（SPEC §4.3 移動、「自動走過去」）。
		-- 看不到的水不替他找（以前 40 m 內的溪不管看不看得到都走得到）
		for _, w in ipairs(WALK_WATER) do
			local said = false
			for _, word in ipairs(w.words) do
				said = said or target:find(word, 1, true) ~= nil
			end
			if said then
				local where, gone = known_spot(st, pos, w.kind)
				if where then
					go_known(st, pos, where, island_actors[w.kinds], w.zh, nil, walk_redo)
					return
				elseif gone then
					st.wake = gone .. "現在沒看到水"
					st.act = { kind = "idle" }
					return
				end
			end
		end
		-- 泡在水裡說岸邊、島（快照講的「露出水面的岸」「看得到島」）
		if (target:find("岸", 1, true) or target:find("島", 1, true)) and st.in_water then
			local land = island_actors.shore_near(pos, SHORE_NEAR)
			if land then
				island_actors.walk_to(st, vector.offset(land, 0, 1, 0), nil)
				return
			end
			if island_seen(pos, sight_cond()) then
				local d = math.sqrt(pos.x * pos.x + pos.z * pos.z)
				local step = math.min(SWIM_STEP, d)
				island_actors.walk_to(st, { x = pos.x - pos.x / d * step, y = pos.y, z = pos.z - pos.z / d * step },
					{ kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done_wake = "往島的方向游了一段，還沒踩到底" })
				return
			end
			st.wake = "四周都是水，天太黑，看不出岸在哪個方向"
			st.act = { kind = "idle" }
			return
		end
		-- 人認得自己從哪裡上岸（SPEC §4.2「方位」欄）。在陸地上說海邊、岸邊而看不到海，
		-- 也是朝那裡走：那是他知道的海邊
		-- 「貨箱」：看得到的就走到箱邊（跟「看到」欄一樣遠遠就看得到）；看不到就朝自己船的貨箱走（他知道在哪）
		local to_crate = target:find("箱", 1, true) ~= nil
		local seen_crate = to_crate and crate_seen(pos)
		if seen_crate then
			walk_beside(seen_crate, "貨箱", CRATE_STANDOFF, true)
			return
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
		-- 火、火光、煙：看得出是一堆火的就走到火邊；遠處看得到的朝它走；
		-- 現在看不到就朝最後看到的地方走，到了沒有火照實回報（跟走向人同一套）
		if target:find("火", 1, true) or target:find("煙", 1, true) then
			local near, far, wild = fires_in_view(pos, sight_cond())
			near = near or wild -- 延燒中的火也一樣：走到它旁邊
			if near then
				-- 跟煮飯走到火邊同一套：已經就在旁邊＝「已經在火邊了」，不然停在 STANDOFF_M
				go_beside(st, pos, near.pos, island_actors.FIRE, "火", nil)
				return
			end
			-- 朝遠處的一個地方走，停在它旁邊（不踩進火裡）；最後一段走完再看一次那裡有什麼
			local function toward(place, zh)
				local spot = side_of(pos, place, STANDOFF_M) or pos
				if vector.distance(pos, place) > WALK_STEP then
					walk_known(spot, zh)
					return
				end
				island_actors.walk_to(st, spot, { kind = "busy", effort = island_actors.EFFORT.wait, left = 0, done = function(st2)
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
		-- 快照裡講到的其他東西（灌叢、竹子、樹名、動物、田、構件、井、最後看到的動物…）：
		-- 看得到的走到它旁邊，「方位」欄記得的走到記得的地方（SPEC §4.2「走路都認得」）
		local spot = target ~= "" and named_place(st, pos, target)
		if spot then
			walk_beside(spot.pos, spot.zh, SIGHT_STANDOFF_M, spot.seen)
			return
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
					st2.act = { kind = "busy", effort = island_actors.EFFORT.wait, real = true, state = "stand", left = SIGHT_WAIT_STEP_S, done = look }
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
				wet and { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done_wake = "走到水邊停下了，再往前水很深" }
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
			-- 對象講的是在場、但不是樹的東西、或認不出是哪一棵＝照實講，不拿最近的樹來砍（identify.lua）；
			-- 沒寫（或只順帶講到身上的東西）＝最近的樹
			local bases = island_actors.tree_bases_near(pos, sight_r("tree")) -- 看得到的樹（跟「看到」欄同一個範圍）
			local kinds = {}
			for i, b in ipairs(bases) do
				kinds[i] = island_actors.tree_kind(b)
			end
			local i, named = island_actors.pick_named(target, island_actors.tree_entries(), kinds,
				{ extra = island_actors.item_vocab() })
			local said = not i and island_actors.unresolved(st, act, target, named and ("附近沒看到" .. named) or nil)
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

	if act == "lie_with" then
		-- 同房（SPEC §4.3、§4.7）：向對方表示；對方也表示了才成立
		local person = find_person(st, intent.to) or find_person(st, target)
		if not person or island_family.is_small(person) then
			st.wake = "沒說清楚要跟誰，沒有表示"
			st.act = { kind = "idle" }
			return
		end
		local label = st.known[person.id]
		local how = approach(st, pos, person, intent)
		if how == "here" then
			island_family.lie_with(st, person)
		elseif how == "lost" then
			st.wake = "走到最後看到" .. label .. "的地方，沒看到他，沒有表示"
		elseif how == "unknown" then
			st.wake = "不知道" .. label .. "現在在哪裡，沒有表示"
		end
		if how ~= "going" and how ~= "here" then
			st.act = { kind = "idle" }
		end
		return
	end

	-- 抱起孩子、放下孩子（SPEC §4.3：pick_up／put_down 的對象是還不會說話的孩子）
	if act == "pick_up" or act == "put_down" then
		local child = island_family.find_child(st, target, act == "put_down")
		if child and act == "put_down" then
			island_family.put_down(st, child)
			return
		elseif child then
			local how = approach(st, pos, child, intent)
			if how == "here" then
				st.act = { kind = "busy", effort = island_actors.EFFORT.pick_up, left = island_actors.PICKUP_S, done = function(st2)
					island_family.carry(st2, child)
				end }
			elseif how ~= "going" then
				st.wake = "沒看到那個孩子，沒有抱到"
				st.act = { kind = "idle" }
			end
			return
		end
	end

	if act == "pick_up" then
		local plain, _, store = split_crate(target)
		local want, n = parse_item_ref(plain)
		if store == island_cart.NODE and want == "" then
			-- 牛車不是拿得起來的東西（牽著走是 lead，SPEC §3.5.4）
			st.wake = "牛車太重，搬不動"
			st.act = { kind = "idle" }
			return
		end
		if store and want == "" then
			-- 對象只寫了「竹籃」：要拿的是那個籃子本身，不是裡面的東西
			want, n = parse_item_ref(target)
			store = nil
		end
		local where, iname = nearest_item_drop(pos, want)
		-- 地上沒有、附近的貨箱裡有：走到箱邊從箱裡拿
		if not where then
			local cname
			local cpos = island_crate.near(pos, CRATE_REACH_M, function(p)
				if want == "" or (store and core.get_node(p).name ~= store) then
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
		-- 地上、貨箱裡都沒有那樣東西，而對象講的是屍體、或寫了附近某一具屍體是哪一種動物：整具扛起來（SPEC §3.6）
		if not where then
			local hit, _, picked = island_actors.carcass_named(pos, want, CRATE_REACH_M)
			if hit and (picked or island_actors.says_carcass(want)) then
				island_actors.do_lift_carcass(st, hit)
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
		-- 地上、貨箱裡沒有：擺在地上晾的、柴堆灰堆裡的、窯和灶裡的（SPEC §4.5「黏土、陶與燒製」）
		if island_firing.pick_up(st, want, n) then
			return
		end
		-- 地上沒有：指名的是裝好的構件就拆下來，得回材料（SPEC §4.5 構件可加拆換、拆除得回）。
		-- 找的是「看到」欄列得出來的那些構件；要拆的得就在旁邊（NEAR_M），不在旁邊先走過去
		local part_r = sight_r("part")
		local parts = core.find_nodes_in_area(
			vector.offset(pos, -part_r, -PART_SEE.down, -part_r),
			vector.offset(pos, part_r, PART_SEE.up, part_r), { "group:buildpart" })
		table.sort(parts, function(a, b)
			return vector.distance(pos, a) < vector.distance(pos, b)
		end)
		-- 指名的構件照 SPEC §4.3「對象怎麼認」對名字（「夯土牆」不會拆到旁邊的「土牆」）；一樣的取最近的；沒指名＝最近的
		local part_names = {}
		for i, p in ipairs(parts) do
			part_names[i] = island_nodes.ripen(p) -- 放著等的東西：日子夠了，這一刻就是成了的樣子
		end
		-- 沒指名＝只拆就在旁邊最近的那一件：沒講要拆什麼，不會走過去拆別處的牆
		local hi = target == "" and (parts[1] and vector.distance(pos, parts[1]) < NEAR_M and 1)
			or target ~= "" and island_actors.pick_named(target, part_entries(), part_names)
		local hit = hi and parts[hi]
		if hit and vector.distance(pos, hit) >= NEAR_M then
			local label = core.registered_nodes[core.get_node(hit).name].description
			local spot = not intent.at_part and side_of(pos, hit, STANDOFF_M)
			if not spot then
				-- 走過去了（或水平上已經夠近）還搆不到：高度差太大，照實講（跟走到水邊同一種講法）
				local hx, hz = hit.x - pos.x, hit.z - pos.z
				st.wake = math.sqrt(hx * hx + hz * hz) <= STANDOFF_M + 0.3
					and (label .. "在" .. (hit.y > pos.y and "上面，太高了" or "下面，太低了") .. "，搆不到")
					or (label .. "在" .. dir_word(hx, hz) .. dist_word(vector.distance(pos, hit)) .. "，還搆不到")
				st.act = { kind = "idle" }
				return
			end
			-- 到了再拆一次（at_part：只走這一趟）
			island_actors.walk_to(st, spot, { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done = function(st2)
				island_actors.apply_intent(st2, { action = "pick_up", target = target, at_part = true, after_speaking = true })
			end })
			return
		end
		if hit then
			local p = hit
			-- 拆一件多久寫在構件的資料裡（SPEC §4.5「拆除得回」；island_items 照配方填 _dismantle_s）。
			-- 整個拿得起來的（草蓆、木箱、竹籃、火把、油燈；方塊資料 _portable）：拿回來的是它自己，跟撿東西一樣快
			local hdef = core.registered_nodes[core.get_node(p).name]
			st.act = { kind = "busy", effort = hdef._portable and island_actors.EFFORT.pick_up or island_actors.EFFORT.dismantle,
				left = hdef._portable and island_actors.PICKUP_S or hdef._dismantle_s,
				carry = not hdef._portable and "dismantle" or nil, done = function(st2)
				local n2 = island_nodes.ripen(p) -- 放著等的東西：做的這段時間裡日子夠了，收到的就是成了的
				local def2 = core.registered_nodes[n2]
				local is_part = def2 and def2.groups and (def2.groups.buildpart or 0) > 0
				local is_store = is_part and (def2.groups.crate or 0) > 0
				if is_part and (def2.groups.lamp or 0) > 0 then
					st2.wake = def2.description .. "還" .. (def2._state_zh or "點著") .. "，拿不起來"
				elseif is_part and def2._portable then
					if is_store and #island_crate.contents(p) > 0 then
						st2.wake = def2.description .. island_crate.inside_zh(p) .. "面還有東西，整個拿不起來"
					elseif island_actors.fits(st2, n2) < 1 then
						st2.wake = "身上的東西已經重得拿不動了"
					else
						core.remove_node(p)
						island_actors.add_to_held(st2, n2, 1)
						st2.wake = "把" .. def2.description .. "拿了起來"
					end
				elseif is_part then
					-- 架子、櫃子拆掉：上面、裡面的東西落在地上
					if is_store then
						island_crate.spill(p)
					end
					-- 拆下來得回的是材料、有損耗（SPEC §4.5「拆除得回」）：得回什麼由 island_items 照配方算好放在 _salvage
					core.remove_node(p)
					for _, g in ipairs(def2._salvage) do
						island_actors.add_to_held(st2, g[1], g[2])
					end
					-- 成了的（釀好的酒、曬好的肉乾）是收成品，不是拆東西：講法寫在方塊定義上
					st2.wake = (def2._take_zh or ("把" .. def2.description .. "拆了下來")) .. "，得回" .. island_items.salvage_zh(n2)
					island_actors.log_event(st2, "拆下" .. def2.description)
				end
			end }
			return
		end
		local crate_d = st.crate and vector.distance(pos, st.crate)
		-- 對象寫的是東西的名字才走回貨箱找；在場但不是擺著的東西（月桃）、認不出的字，就地照實講
		local _, item_named = island_actors.pick_named(target, island_actors.item_entries(), {})
		if item_named and crate_d and crate_d > CRATE_REACH_M and crate_d <= CRATE_FETCH_M and not intent.at_crate then
			-- 先走回貨箱邊，到了再拿一次（at_crate：只走這一趟，到了還是沒有就照實回報）
			island_actors.walk_to(st, crate_side(pos, st.crate), { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done = function(st2)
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
		local plain, into_crate, store = split_crate(target)
		local site
		plain, site = island_firing.split_site(plain)
		local want, n = parse_item_ref(plain)
		if store and want == "" and island_actors.holds(st, store) then
			-- 對象只寫了「竹籃」、手上正拿著一個：是把籃子放下，不是把東西放進籃子
			want, n = parse_item_ref(target)
			into_crate, store = false, nil
		end
		local best, named = island_actors.pick_held(st, want)
		if want == "" then
			best = st.held[1] and st.held[1].name
		end
		-- 扛著的屍體：對象講的是屍體、寫了牠是哪一種動物，或沒寫對象而身上沒有別的東西＝放在腳邊
		if st.carcass and not best and (want == "" or island_actors.says_carcass(want)
			or island_actors.pick_named(want, island_actors.animal_entries(), { st.carcass.sp },
				{ extra = island_actors.item_vocab() })) then
			st.wake = island_actors.drop_carcass(st)
			st.act = { kind = "idle" }
			return
		end
		-- 放進窯、柴堆、灶裡；沒燒過的坯放下＝擺在地上晾（SPEC §4.5「黏土、陶與燒製」）
		if best and not into_crate and island_firing.put_down(st, best, n, site) then
			return
		end
		if best and into_crate then
			local cpos = island_crate.near(pos, CRATE_REACH_M, store_kind(store))
			if not cpos then
				st.wake = "這附近沒有" .. (store and core.registered_nodes[store].description or "貨箱")
				st.act = { kind = "idle" }
				return
			end
			local put = { kind = "busy", effort = island_actors.EFFORT.hand_over, left = island_actors.HANDOVER_S, done = function(st2)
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
		st.wake = island_actors.report(st, act, want, named and ("身上沒有" .. named) or island_actors.ACTS_ON[act].unknown)
		st.act = { kind = "idle" }
		return
	end

	if act == "give" then
		-- 給誰寫在「說話的對象」欄；沒寫就看對象欄裡有沒有提到認得的人
		local gone = known_dead(st, intent.to) or (not find_person(st, intent.to) and known_dead(st, target))
		if gone then
			st.wake = gone .. "已經死了，東西沒給出去"
			st.act = { kind = "idle" }
			return
		end
		local person = find_person(st, intent.to) or island_family.find_child(st, intent.to) or find_person(st, target)
		if not person then
			st.wake = "沒說清楚要給誰，東西沒給出去"
			st.act = { kind = "idle" }
			return
		end
		local label = st.known[person.id] or island_family.stranger_word(person)
		-- 把抱著的孩子交給別人抱（對象寫孩子、to 寫交給誰）
		local kid = island_family.find_child(st, target, true)
		if kid and kid ~= person then
			local how = approach(st, pos, person, intent)
			if how == "here" then
				st.act = { kind = "busy", effort = island_actors.EFFORT.hand_over, left = island_actors.HANDOVER_S, done = function(st2)
					island_family.hand_over(st2, kid, person)
				end }
			elseif how ~= "going" then
				st.wake = (how == "lost" and ("走到最後看到" .. label .. "的地方，沒看到他") or ("不知道" .. label .. "現在在哪裡"))
					.. "，孩子還在自己身上"
				st.act = { kind = "idle" }
			end
			return
		end
		-- 對象裡的稱呼拿掉（照字面拿，不當成比對樣式：稱呼裡可能有括號、點）
		local at = target:find(label, 1, true)
		local rest = at and (target:sub(1, at - 1) .. target:sub(at + #label)) or target
		local want, n = parse_item_ref(rest)
		local best, named = island_actors.pick_held(st, want)
		if want == "" then
			best = st.held[1] and st.held[1].name
		end
		if not best then
			st.wake = island_actors.report(st, act, want, named and ("身上沒有" .. named) or island_actors.ACTS_ON[act].unknown)
			st.act = { kind = "idle" }
			return
		end
		local how = approach(st, pos, person, intent)
		if how == "lost" then
			st.wake = "走到最後看到" .. label .. "的地方，沒看到他，東西沒給出去"
		elseif how == "unknown" then
			st.wake = "不知道" .. label .. "現在在哪裡，東西沒給出去"
		end
		if how == "here" then
			st.act = { kind = "busy", effort = island_actors.EFFORT.hand_over, left = island_actors.HANDOVER_S, hand = best, done = function(st2)
				if island_family.is_small(person) then
					-- 還不會自己拿東西的孩子：給＝餵（SPEC §4.7）
					st2.wake = island_actors.held_count(st2, best) > 0 and island_family.feed(st2, person, best)
						or "身上沒有那樣東西"
				else
					island_actors.do_give(st2, person, best, n or 1)
				end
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
		-- 寫了、卻不是水也不是哪一種容器（月桃、認不出的字）：照實講，不替他喝身上或身邊的水
		if not island_actors.container_mentioned(target) and island_actors.refused(st, act, target) then
			return
		end
		-- 身邊有淡水（溪水、井水）喝淡水；身上有裝著水的容器就地喝；否則才走向看得到、記得的水（淡水優先，
		-- SPEC §4.3「自動走過去」：看不到也不記得的水不替他找）
		if island_actors.at_hand(pos, island_actors.FRESH)
			or island_actors.at_hand(pos, island_actors.WELL)
			or island_actors.held_water(st)
			or island_actors.at_hand(pos, island_actors.SEAW) then
			island_actors.do_drink(st, target)
		else
			local where, kinds, zh, gone = island_actors.water_to_go(st, pos, true)
			if where then
				go_known(st, pos, where, kinds, zh, { kind = "drinkarrive" }, redo_intent(intent))
			else
				st.wake = island_actors.report(st, act, target, gone and (gone .. "現在沒看到水，身上也沒有水")
					or "附近沒看到水，也不記得哪裡有水，身上也沒有水")
				st.act = { kind = "idle" }
			end
		end
		return
	end
	if act == "fill_waterskin" then
		-- 寫了、卻不是哪一種容器（月桃、認不出的字）：照實講，不替他裝身上第一個容器、也不走去水邊
		if not island_actors.container_mentioned(target) and island_actors.refused(st, act, target) then
			return
		end
		-- 看得到、記得淡水（溪水、井水）、不在身邊：先走過去再裝（SPEC §4.3 喝水／裝水、「自動走過去」；以前只回「身邊沒有水」）。
		-- 對象寫了兩樣容器＝容器之間倒水，不必去水邊；身上有裝著水的鍋時也不走：那是「從鍋裡倒」（SPEC §3.5.1）
		if (#island_actors.containers_in(target, st) < 2 or not target:find("倒", 1, true))
			and island_actors.held_fillable(st, target)
			and not island_actors.held_water(st, target, function(c) return c.open_top end)
			and not island_actors.at_hand(pos, island_actors.FRESH)
			and not island_actors.at_hand(pos, island_actors.WELL) then
			local where, kinds, zh, gone = island_actors.water_to_go(st, pos, false)
			if where then
				go_known(st, pos, where, kinds, zh, { kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done = function(st2)
					island_actors.do_fill_skin(st2, target)
				end }, redo_intent(intent))
				return
			end
			-- 身邊是海水的照原本的回報（「這水又鹹又苦」）
			if not island_actors.at_hand(pos, island_actors.SEAW) then
				st.wake = gone and (gone .. "現在沒看到水") or "附近沒看到淡水，也不記得哪裡有淡水"
				st.act = { kind = "idle" }
				return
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
		-- 對象寫了煉爐、鍛爐：在爐裡生火（smelt.lua）；其餘照原本的生火
		if not island_actors.light_furnace(st, target) then
			island_actors.do_start_fire(st, target)
		end
		return
	end
	if act == "bellows" then
		island_actors.do_bellows(st)
		return
	end
	if act == "add_fuel" then
		island_actors.do_add_fuel(st, target)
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
		-- 看得到的魚群（跟「看到」欄看動物同一套）：先走到離牠最近的水邊再下手（以前站在幾步外就回報「水裡沒看到魚」）
		local school = island_animals.school_near(pos, SIGHT.objects_m)
		local sp = school and school.object:get_pos()
		if sp and not island_actors.animal_seen(pos, school) then
			sp = nil
		end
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
					{ kind = "busy", effort = island_actors.EFFORT.wait, left = AT_ONCE, done = island_actors.do_fish })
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
	if act == "put_out" then
		island_actors.do_put_out(st, target)
		return
	end
	if act == "put_on" or act == "take_off" then
		island_actors.do_dress(st, target, act == "put_on") -- dress.lua
		return
	end
	if act == "butcher" then
		island_actors.do_butcher(st, target)
		return
	end
	if act == "open" or act == "close" then
		island_actors.do_door(st, act == "open")
		return
	end
	if act == "stop_bleeding" then
		island_actors.do_stop_bleeding(st, intent, pos) -- aid.lua
		return
	end
	if act == "lead" then
		island_actors.do_lead(st, intent.target)
		return
	end
	if act == "write" then
		island_actors.do_write(st, intent.target)
		return
	end
	if act == "attack" then
		island_actors.do_attack(st, intent, pos) -- fight.lua
		return
	end
	if act == "observe" then
		-- 停下來看一圈用不了多久（世界裡的事）；連續一直看，看完還要多站一會才再問模型（擋呼叫風暴）
		st.act = { kind = "busy", effort = island_actors.EFFORT.observe, left = OBSERVE_S, done_wake = "四周看了一圈", pose = act, state = "stand" }
		local extra = math.min(OBSERVE_EXTRA_MAX_REAL_S,
			math.max(0, (st.observe_streak or 0) - OBSERVE_FREE) * OBSERVE_EXTRA_REAL_S)
		if extra > 0 then
			st.act.done = function(st2)
				st2.act = { kind = "busy", effort = island_actors.EFFORT.observe, real = true, left = extra, done_wake = "四周看了一圈",
					pose = act, state = "stand" }
			end
		end
		return
	end
	if act == "rest" then
		-- pose 讓別人看到的是「坐著休息」，不是籠統的「在忙」
		st.act = { kind = "busy", effort = island_actors.EFFORT.rest, left = REST_S * (1 + (st.rest_streak or 0)),
			done_wake = "歇了一會", pose = act, state = "stand" }
		return
	end
	if act == "consult" then
		-- 查通則的一條（SPEC 附錄 G）：全文下一輪出現在「查到的通則」欄，留最近查的幾條。
		-- 沒有這個名字、一個名字對到好幾條：照實回報，不替他挑一條
		local answer, report = island_guide.consult(target)
		if answer then
			st.guide_recent = st.guide_recent or {}
			for i = #st.guide_recent, 1, -1 do
				if st.guide_recent[i] == answer then
					table.remove(st.guide_recent, i) -- 重查同一條不佔新位子
				end
			end
			st.guide_recent[#st.guide_recent + 1] = answer
			while #st.guide_recent > island_guide.CFG.consult_keep do
				table.remove(st.guide_recent, 1)
			end
		end
		st.wake = report
		st.act = { kind = "busy", effort = island_actors.EFFORT.consult, left = island_guide.CFG.consult_s, done_wake = report, state = "stand" }
		return
	end
	-- 沒有的動作：照實講沒有這個動作，不替他換成別的事做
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
		{ action = "fill_waterskin", target = "鐵鍋" }, -- 煮飯要鍋裡有水（SPEC §4.3 煮飯）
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
	island_core.emerge(vector.offset(origin, -24, -30, -24), vector.offset(origin, 24, 40, 24),
		function()
			for y = 90, 1, -1 do
				local n = core.get_node({ x = origin.x, y = y, z = origin.z }).name
				if n ~= "air" and n ~= "ignore" then
					origin.y = y + 1
					break
				end
			end
			core.log("action", "[demo] " .. island_actors.run_demo(origin))
		end)
end)
