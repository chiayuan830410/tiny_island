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

local function dist_word(d)
	if d < 3 then return "就在旁邊"
	elseif d < 10 then return "幾步外"
	elseif d < 25 then return "不遠處"
	else return "遠處" end
end

local function time_phrase()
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

-- 視野隨光照（SPEC §4.2）：夜裡視距約三成、晨昏六成；
-- 被光源照亮的位置（營火旁）照距離看得見。
local function vision_factor()
	local t = core.get_timeofday() * 24
	if t > 6.5 and t < 17.5 then
		return 1.0
	elseif t > 5 and t < 19.5 then
		return 0.6
	end
	return 0.3
end

-- 這個位置「看不看得到」：距離在視距內，或該處被光照亮（光級≥9）
local function visible(pos, target_pos, base_range, f)
	local d = vector.distance(pos, target_pos)
	if d <= base_range * f then
		return true
	end
	if d <= base_range then
		local light = core.get_node_light(vector.round(target_pos))
		return light and light >= 9 and f < 1
	end
	return false
end

-- 眼睛看得到的範圍（公尺）：感知與找路之前先把這個範圍從磁碟載進來，
-- 沒有玩家在線時遠處的區塊不會自己載入（還沒生成過的地不會因此生成）
local SIGHT_LOAD = 64
function island_actors.load_sight(pos)
	core.load_area(vector.offset(pos, -SIGHT_LOAD, -24, -SIGHT_LOAD),
		vector.offset(pos, SIGHT_LOAD, 24, SIGHT_LOAD))
end

function island_actors.snapshot(st)
	local pos = st.obj:get_pos()
	island_actors.load_sight(pos)
	local seen = {}
	local vf = vision_factor()

	-- 人（其他角色；玩家＝觀察者，一律不可見）
	for _, other in pairs(island_actors.all()) do
		if other.id ~= st.id and not other.dead and other.obj:get_pos() then
			local op = other.obj:get_pos()
			local d = vector.distance(pos, op)
			if visible(pos, op, 24, vf) then
				local who = st.known[other.id] or "一個陌生人"
				local doing = ({
					idle = "站著", sleep = "躺著睡覺", walk = "正在走路", work = other.act.zh,
					chop = "正在砍樹", pickup = "在撿東西", busy = "在忙著做事",
					rest = "坐著休息", observe = "在張望",
				})[other.act.kind] or "站著"
				if other.act.thinking then
					doing = "站著" -- 思考中的人，外觀就是站著
				elseif other.act.pose == "rest" then
					doing = "坐著休息"
				elseif other.act.pose == "observe" then
					doing = "在張望"
				end
				seen[#seen + 1] = { d, who .. "（" .. dir_word(op.x - pos.x, op.z - pos.z)
					.. "，" .. dist_word(d) .. "）" .. doing }
			end
		end
	end

	-- 樹（最近 4 棵，含座標代號供指認）
	local bases = tree_bases_near(pos, math.max(6, math.floor(20 * vf)))
	for i = 1, math.min(4, #bases) do
		local p = bases[i]
		local d = vector.distance(pos, p)
		local kind = core.get_node(p).name == "island_nodes:bamboo" and "一叢竹子" or "一棵樹"
		seen[#seen + 1] = { d, string.format("樹#%d,%d：%s，在%s%s",
			p.x, p.z, kind, dir_word(p.x - pos.x, p.z - pos.z), dist_word(d)) }
	end

	-- 動物（外觀級：角色看到的是「一隻鹿」，不是物種資料）
	for _, o in ipairs(core.get_objects_inside_radius(pos, 20)) do
		local le = o:get_luaentity()
		local what = le and island_animals and island_animals.describe(le)
		if what then
			local op = o:get_pos()
			if op and visible(pos, op, 20, vf) then
				local d = vector.distance(pos, op)
				local vel = o:get_velocity() or { x = 0, y = 0, z = 0 }
				local doing = vector.length(vel) > 0.3 and "在動" or "停著不動"
				seen[#seen + 1] = { d, what .. "（" .. dir_word(op.x - pos.x, op.z - pos.z)
					.. dist_word(d) .. "）" .. doing }
			end
		end
	end

	-- 地上的東西
	for _, o in ipairs(core.get_objects_inside_radius(pos, 14)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= ""
			and o:get_pos() and visible(pos, o:get_pos(), 14, vf) then
			local iname = le.itemstring:match("^(%S+)")
			local cnt = tonumber(le.itemstring:match("%s(%d+)$")) or 1
			local op = o:get_pos()
			local d = vector.distance(pos, op)
			seen[#seen + 1] = { d, "地上有" .. island_actors.item_zh(iname)
				.. (cnt > 1 and ("×" .. cnt) or "")
				.. "（" .. dir_word(op.x - pos.x, op.z - pos.z) .. dist_word(d) .. "）" }
		end
	end

	-- 田（整好的地、作物長到哪了）
	if island_farm then
		for _, f in ipairs(island_farm.look(pos, math.max(6, math.floor(14 * vf)))) do
			seen[#seen + 1] = { f[1], f[3] .. "，" .. dir_word(f[2].x - pos.x, f[2].z - pos.z)
				.. dist_word(f[1]) .. "）" }
		end
	end

	-- 人造構件（看得見誰蓋了什麼）：由近到遠；太多就只講最近的幾個＋總數
	--（原本照搜尋順序取前 6 個，東西兩面牆永遠排不進去）
	local parts = core.find_nodes_in_area(
		vector.offset(pos, -10, -3, -10), vector.offset(pos, 10, 5, 10),
		{ "group:buildpart" })
	table.sort(parts, function(a, b)
		return vector.distance(pos, a) < vector.distance(pos, b)
	end)
	for i = 1, math.min(6, #parts) do
		local p = parts[i]
		local d = vector.distance(pos, p)
		local ndef = core.registered_nodes[core.get_node(p).name]
		seen[#seen + 1] = { d, "一" .. ((ndef.description == "木柱") and "根" or "面")
			.. ndef.description .. "（" .. dir_word(p.x - pos.x, p.z - pos.z) .. dist_word(d)
			.. ((p.y - pos.y) >= 1.5 and "，高過頭頂" or "") .. "）" }
	end
	if #parts > 6 then
		seen[#seen + 1] = { 10, "附近還有另外 " .. (#parts - 6) .. " 個搭起來的構件" }
	end

	-- 水與火（夜裡水難辨，火光反而遠遠可見）
	local wr = math.max(6, math.floor(20 * vf))
	local fw = island_actors.water_near(pos, wr, island_actors.FRESH)
	if fw then
		local d = vector.distance(pos, fw)
		seen[#seen + 1] = { d, dir_word(fw.x - pos.x, fw.z - pos.z) .. dist_word(d) .. "有流水" }
	end
	local sw = island_actors.water_near(pos, wr, island_actors.SEAW)
	if sw then
		local d = vector.distance(pos, sw)
		seen[#seen + 1] = { d, dir_word(sw.x - pos.x, sw.z - pos.z) .. dist_word(d) .. "是大海" }
	end
	-- 人泡在水裡時，最要緊的是岸在哪（只看得到「旁邊是大海」會往外海游——陳石事件二）
	if st.in_water then
		local land = island_actors.shore_near(pos, math.max(8, math.floor(30 * vf)))
		if land then
			seen[#seen + 1] = { 0, "露出水面的岸在" .. dir_word(land.x - pos.x, land.z - pos.z)
				.. dist_word(vector.distance(pos, land)) }
		else
			seen[#seen + 1] = { 0, "四周都是水，看不到岸" }
		end
	end
	local fire = core.find_node_near(pos, vf < 1 and 40 or 20, { "island_nodes:campfire" })
	if fire then
		local d = vector.distance(pos, fire)
		seen[#seen + 1] = { d, "有一堆火在" .. dir_word(fire.x - pos.x, fire.z - pos.z) .. dist_word(d) }
	end

	table.sort(seen, function(a, b)
		return a[1] < b[1]
	end)
	local seen_txt = {}
	for i = 1, math.min(24, #seen) do
		seen_txt[i] = seen[i][2]
	end

	local held = {}
	for _, it in ipairs(st.held) do
		held[#held + 1] = island_actors.item_zh(it.name) .. ((it.count or 1) > 1 and ("×" .. it.count) or "")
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
		table.insert(body_feel, 1, "整個人泡在水裡，腳踩不到底")
	end
	if island_actors.is_heavy(st) then
		body_feel[#body_feel + 1] = "身上背的東西很重"
	end
	-- 「自己」欄（SPEC §4.2）：初始事實。沒有這些資料的（測試假人）就沒有這一欄
	local me
	if st.sex then
		me = { ("%s，%s，%d 歲，%s"):format(st.name, st.sex, st.age + island_clock.years_since_landing(),
			island_actors.SKILL_ZH[st.skill] or "") }
		if st.relation and st.relation ~= "" then
			me[#me + 1] = st.relation
		end
		if st.mates and #st.mates > 0 then
			me[#me + 1] = "同船來的人：" .. table.concat(st.mates, "、")
		end
	end
	local wake = danger or st.wake or "（無）"
	if st.note and not danger then
		wake = (st.wake and (st.wake .. "；") or "") .. st.note
	end
	local snap = {
		["自己"] = me,
		["時刻"] = time_phrase(),
		["天氣"] = island_weather and island_weather.describe(pos) or nil,
		["身體"] = body_feel,
		["身上"] = or_none(held),
		["看到"] = or_none(seen_txt),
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

-- 名字對不對得上：2＝一模一樣、1＝有包含、nil＝對不上（「地瓜」要先對到地瓜，不是烤地瓜）
local function name_score(iname, want)
	local zh = island_actors.item_zh(iname):gsub("（.*）", "")
	if want == "" or zh == want then
		return 2
	end
	if zh:find(want, 1, true) or want:find(zh, 1, true) then
		return 1
	end
end

-- 地上最對得上、其次最近的那一堆；回傳位置與物品 id
local function nearest_item_drop(pos, want)
	local best, bname, bscore, bd
	for _, o in ipairs(core.get_objects_inside_radius(pos, 16)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local iname = le.itemstring:match("^(%S+)")
			local sc = name_score(iname, want)
			local d = vector.distance(pos, o:get_pos())
			if sc and (not bscore or sc > bscore or (sc == bscore and d < bd)) then
				best, bname, bscore, bd = o:get_pos(), iname, sc, d
			end
		end
	end
	return best, bname
end

local dispatch

-- 意圖落地。同一件「立刻就有結果」的事連做第三次起，每次要多花一段時間才知道結果：
-- 真人反覆試同一件做不成的事也是越試越久；沒有這條，模型會每四秒問一次
-- 一模一樣的問題（蓋屋測試 35 連發事件）。
function island_actors.apply_intent(st, intent)
	if st.dead then
		return
	end
	dispatch(st, intent)
	if st.dead or not st.obj:get_pos() then
		return
	end
	if st.act.kind ~= "idle" then
		st.instant_key, st.instant_n = nil, 0
		return
	end
	local key = (intent.action or "") .. "|" .. (intent.target or "")
	if key == st.instant_key then
		st.instant_n = (st.instant_n or 1) + 1
	else
		st.instant_key, st.instant_n = key, 1
	end
	if st.instant_n >= 3 then
		st.act = { kind = "busy", left = math.min(120, 10 * (st.instant_n - 2)),
			done_wake = st.wake }
	end
end

dispatch = function(st, intent)
	st.wake = nil
	st.note = nil
	st.heard = {}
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

	-- 行動紀錄（觀察者面板用）：每個意圖落地都記一行
	island_actors.log_event(st, "打算：" .. act
		.. ((intent.target or "") ~= "" and ("→" .. intent.target) or "")
		.. ((intent.say or "") ~= "" and "（開口說話）" or ""))

	if (intent.say or "") ~= "" or act == "speak" then
		island_actors.do_speak(st, intent.say ~= "" and intent.say or "……",
			intent.to, intent.introduce_as)
		return
	end

	if act == "walk" then
		local tx, tz = parse_tree_ref(target)
		if tx then
			island_actors.walk_to(st, { x = tx, y = pos.y, z = tz }, nil)
			return
		end
		for _, other in pairs(island_actors.all()) do
			-- 只能用「自己記得的稱呼」指認人；不認識的用「陌生人」指最近那位
			local label = st.known[other.id]
			local hit = (label and (label == target or target:find(label, 1, true)))
				or (not label and other.id ~= st.id and target:find("陌生人", 1, true))
			if hit then
				local op = other.obj:get_pos()
				if op then
					-- 停在一臂之外，不走進對方身體（不然會踩到對方頭上）
					if vector.distance(pos, op) > 1.6 then
						local stop_at = vector.add(op, vector.multiply(vector.direction(op, pos), 1.4))
						island_actors.walk_to(st, stop_at, nil)
					else
						st.wake = "就在" .. (st.known[other.id] or "那個陌生人") .. "身邊"
						st.act = { kind = "idle" }
					end
					return
				end
			end
		end
		if target:find("溪") or target:find("水") then
			local w = island_actors.water_near(pos, 40, island_actors.FRESH)
			if w then
				island_actors.walk_to(st, w, nil)
				return
			end
		end
		if target:find("海") then
			local w = island_actors.water_near(pos, 60, island_actors.SEAW)
			if w then
				island_actors.walk_to(st, w, nil)
				return
			end
		end
		if target:find("岸", 1, true) and st.in_water then
			local land = island_actors.shore_near(pos, 30)
			if land then
				island_actors.walk_to(st, vector.offset(land, 0, 1, 0), nil)
				return
			end
		end
		local dx, dz = island_actors.dir_vec(target)
		if dx then
			local len = math.sqrt(dx * dx + dz * dz)
			island_actors.walk_to(st, { x = pos.x + dx / len * 25, y = pos.y,
				z = pos.z + dz / len * 25 }, nil)
			return
		end
		-- 亂逛
		island_actors.walk_to(st, { x = pos.x + math.random(-15, 15), y = pos.y, z = pos.z + math.random(-15, 15) }, nil)
		return
	end

	if act == "chop_tree" then
		local tx, tz = parse_tree_ref(target)
		local base
		if tx then
			local bases = island_actors.tree_bases_near({ x = tx, y = pos.y, z = tz }, 3)
			base = bases[1]
		else
			base = island_actors.tree_bases_near(pos, 20)[1]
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
		local want, n = parse_item_ref(target)
		local where, iname = nearest_item_drop(pos, want)
		if where then
			if island_actors.fits(st, iname) < 1 then
				st.wake = "身上的東西已經重得拿不動了"
				st.act = { kind = "idle" }
				return
			end
			island_actors.walk_to(st, where, { kind = "pickup", left = 1.5, want = iname, n = n })
			return
		end
		target = want
		-- 地上沒有：指名的是裝好的構件就拆回來（SPEC §4.5 構件可加拆換）
		local parts = core.find_nodes_in_area(
			vector.offset(pos, -4, -2, -4), vector.offset(pos, 4, 4, 4),
			{ "island_nodes:wooden_post", "island_nodes:bamboo_wall", "island_nodes:bamboo_roof" })
		table.sort(parts, function(a, b)
			return vector.distance(pos, a) < vector.distance(pos, b)
		end)
		for _, p in ipairs(parts) do
			local n = core.get_node(p).name
			local desc = core.registered_nodes[n].description
			if target == "" or target:find(desc, 1, true) then
				st.act = { kind = "busy", left = 10, done = function(st2)
					local n2 = core.get_node(p).name
					local def2 = core.registered_nodes[n2]
					if def2 and def2.groups and (def2.groups.buildpart or 0) > 0 then
						core.remove_node(p)
						island_actors.add_to_held(st2, n2, 1)
						st2.wake = "把" .. def2.description .. "拆了下來"
						island_actors.log_event(st2, "拆回" .. def2.description)
					end
				end }
				return
			end
		end
		st.wake = "地上找不到那樣東西"
		st.act = { kind = "idle" }
		return
	end

	if act == "put_down" then
		local want, n = parse_item_ref(target)
		local best, bscore
		for _, it in ipairs(st.held) do
			local sc = name_score(it.name, want)
			if sc and (not bscore or sc > bscore) then
				best, bscore = it.name, sc
			end
		end
		if best then
			island_actors.do_put_down(st, best, n)
			return
		end
		st.wake = "身上沒有那樣東西"
		st.act = { kind = "idle" }
		return
	end

	if act == "drink" then
		-- 身邊有淡水喝淡水；有滿水囊就地喝水囊；否則才走向遠處的水
		if island_actors.water_near(pos, 2.5, island_actors.FRESH)
			or island_actors.holds(st, "island_items:waterskin_full")
			or island_actors.water_near(pos, 2.5, island_actors.SEAW) then
			island_actors.do_drink(st)
		else
			local far = island_actors.water_near(pos, 40, island_actors.FRESH)
				or island_actors.water_near(pos, 40, island_actors.SEAW)
			if far then
				island_actors.walk_to(st, far, { kind = "drinkarrive" })
			else
				st.wake = "附近找不到水，身上也沒有水"
				st.act = { kind = "idle" }
			end
		end
		return
	end
	if act == "fill_waterskin" then
		island_actors.do_fill_skin(st)
		return
	end
	if act == "eat" then
		island_actors.do_eat(st, target)
		return
	end
	if act == "start_fire" then
		island_actors.do_start_fire(st)
		return
	end
	if act == "cook_rice" then
		island_actors.do_cook(st)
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
		island_actors.do_harvest(st)
		return
	end
	if act == "fish" then
		island_actors.do_fish(st)
		return
	end
	if act == "craft" then
		island_actors.do_craft(st, (intent.target or "") .. " " .. (intent.reason or ""))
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
	if act == "attack" then
		-- 先只獵動物（人與人的攻擊之後做）；目標＝最近的、名字對得上的動物
		local prey, pd, pzh
		for _, ent in pairs(core.luaentities) do
			local zh = island_animals and island_animals.zh_of
				and island_animals.zh_of(ent.name or "")
			local op = zh and ent.object:get_pos()
			if op and (target == "" or target:find(zh, 1, true)
				or target:find(zh:sub(-3), 1, true)) then
				local d = vector.distance(pos, op)
				if d <= 40 and (not pd or d < pd) then
					prey, pd, pzh = ent.object, d, zh
				end
			end
		end
		if prey then
			st.act = { kind = "hunt", prey = prey }
			island_actors.log_event(st, "開始追獵" .. pzh)
		else
			st.wake = "附近沒看到能下手的獵物"
			st.act = { kind = "idle" }
		end
		return
	end
	if act == "rest" or act == "observe" then
		-- pose 讓別人看到的是「坐著休息」／「在張望」，不是籠統的「在忙」
		st.act = { kind = "busy", left = 20 + (st.idle_streak or 0) * 20,
			done_wake = "歇了一會", pose = act }
		return
	end
	st.wake = "不知道怎麼做這件事"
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
