-- island_actors：角色的「身體與手腳」。這裡只有動作的執行與後果，
-- 沒有任何行為決策——決策之後由大腦橋（模型）供給（第一原則）。
-- 本檔：實體、存檔接續、走路與水邊物理；動作在 actions.lua、感知在 perceive.lua，
-- 採集、遺體、認東西各有一檔（見檔尾的 dofile）。

island_actors = {}
local actors = {} -- id -> state

-- 只給觀察者看的標示（SPEC §10）：頭頂名牌、字幕。角色的輸入只來自感知快照，看不到這些。
function island_actors.label(st)
	return st.name .. " #" .. st.id
end
-- 字幕用：名字#編號（哪艘船）。船名由開局 mod 提供
island_actors.ship_label = function() return nil end
function island_actors.tag(st)
	local ship = st.ship and island_actors.ship_label(st.ship)
	return st.name .. "#" .. st.id .. (ship and ("（" .. ship .. "）") or "")
end
island_actors.death_hooks = {} -- fn(st, cause)：有人死了（給開局 mod 記名冊）
local next_id = 0

-- 時間的單位一律是模擬秒、速度是公尺／模擬秒（SPEC §5：世界只有一個時鐘）。
-- 乘上 island_clock.scale() 才是畫面上的真實秒。
-- 人走多快、跑多快、游多快：全部問 island_pace（island_core/pace.lua，SPEC §3.1），這裡沒有速度的數字。
local CHOP_S_PER_TRUNK = 864 -- 樹幹每一格高要揮斧多久（模擬秒；14.4 分鐘）【假設，之後接品質/熟練】
local CHOP_S_BAMBOO = 720    -- 砍一叢竹（模擬秒；12 分鐘）【假設】
local PICKUP_S = 1.5         -- 彎腰撿、從箱裡拿要多久（模擬秒）
island_actors.PICKUP_S = PICKUP_S

local BREATH_ALERT_S = 4     -- 頭在水裡這麼久，人會驚覺喘不過氣（模擬秒）
local DROWN_S = 40           -- 頭在水裡這麼久就溺死（模擬秒）【假設】
local WALK_CHAIN_MAX = 8     -- 一小步裡最多接著走幾段（小腦接的路；擋住無窮迴圈）
local NEAR_ENOUGH_M = 1.5    -- 目的地那一格站不進去（樹、貨箱）時，走到這麼近就算到了（公尺）。
-- 這是走路停在哪，不是「就在旁邊」：比 NEAR_M 近，走到了就一定就在旁邊

local CLIMB_M = 2.3 -- 人手腳並用爬得上去的落差（公尺）
island_actors.CLIMB_M = CLIMB_M
-- 「就在旁邊」＝伸手搆得到（公尺，人腳下到那一格的直線距離、含高低差）。凡是「身邊／旁邊／搆得到」
-- 都用這一個數（SPEC §4.2）：快照的遠近詞、方位欄的貨箱、喝水裝水、火邊、灶、門、井、拆構件、
-- 割茅草、撿東西、就地砌的材料、遞東西、「已經在X旁邊了」。以前各用各的（貨箱 10、井 2、遞 2.5、
-- 撿 2.2、砍 2.6、方塊範圍 4–5 m），快照一欄說就在旁邊、另一欄說幾步外
island_actors.NEAR_M = 3
-- 伸手搆得到的實體（地上的東西之類）：直線距離不到 NEAR_M 的。引擎的 get_objects_inside_radius 含邊界，
-- 快照的「就在旁邊」不含，所以再篩一次
function island_actors.objects_at_hand(pos)
	local out = {}
	for _, o in ipairs(core.get_objects_inside_radius(pos, island_actors.NEAR_M)) do
		local op = o:get_pos()
		if op and vector.distance(pos, op) < island_actors.NEAR_M then
			out[#out + 1] = o
		end
	end
	return out
end
local FOOT_REACH_M = 0.6     -- 人在水裡，腳下這麼近有地就算踩得到底（公尺）
local DETOUR_M = { 6, 6, 14, 14 } -- 被樹石擋住時往左右繞的距離（公尺），左右輪流
-- 人怎麼走（island_move 的參數）：爬得上多高、身體多高、浮在水裡時腳在水面下多深（頭露在外面）
-- width、face＝別人看他時的大小（SPEC §4.2 看不看得到）：身體多寬、臉多大（公尺；認出是誰要看清楚臉）
-- ladder＝會爬梯子（站在梯子那一格，每接一架多爬得上一格；SPEC §4.5 竹梯）
-- skirt_fire：路是世界替他走的（他只說要去哪），所以世界不讓他踩進燒著的營火、踩上燒著的灶（SPEC §4.3 移動）
local BODY = { climb = CLIMB_M, height = 1.7, float = 1.0, width = 0.6, face = 0.2, ladder = true, skirt_fire = true }
island_actors.BODY = BODY

-- (x,z) 這一柱是不是「站得住、水及腰、頭上露天」（SPEC §8.3：開局的人站在這種格子）。
-- 站不站得住、水多深問 island_move.stand（跟走路同一套）；到腰是多深用走路速度的那組水深（island_pace.CFG）。
-- 水面以上一路到 sky_y 都要是空氣：身體模型比碰撞箱高（1.8 m 對 1.7 m），頭不能在樹葉裡、不能在樹冠下。
-- fy＝從多高往下找（公尺）。回傳 腳的位置；不是這種格子＝nil；第二個回傳值 true＝那一柱還沒讀進記憶體
function island_actors.waist_deep(x, z, fy, sky_y)
	local foot, ground, depth, floating = island_move.stand(x, z, fy, BODY)
	if not foot then
		return nil, ground == "unloaded"
	end
	local W = island_pace.CFG
	if type(ground) ~= "table" or floating or depth <= W.wade_knee_m or depth > W.wade_waist_m + 0.01 then
		return nil
	end
	x, z = math.floor(x + 0.5), math.floor(z + 0.5)
	for y = math.floor(foot + depth + 0.51), sky_y do
		local name = core.get_node({ x = x, y = y, z = z }).name
		if name == "ignore" then
			return nil, true
		elseif name ~= "air" then
			return nil
		end
	end
	return { x = x, y = foot, z = z }
end
local BUILT_NEAR_M = 2       -- 走不過去時，這麼近有搭起來的構件就算是被它擋住（公尺；講的是什麼擋住路，不是搆不搆得到）

-- ------------------------------------------------------------------
-- 實體
-- ------------------------------------------------------------------
-- 觀察者的點選範圍：站著是整個身體；睡著時躺平，改成貼地的一大塊
local SELECT_STANDING = { -0.4, 0.0, -0.4, 0.4, 1.8, 0.4 }
island_actors.SELECT_LYING = { -1.0, 0.0, -1.0, 1.0, 0.6, 1.0 }

core.register_entity("island_actors:person", {
	initial_properties = {
		visual = "mesh",
		mesh = "island_person.obj", -- 方塊人（10 單位＝1 格，人高 18 單位）
		visual_size = { x = 1, y = 1, z = 1 },
		textures = { "island_person_blue.png" },
		-- 不交給引擎的碰撞與重力：位置全部由 island_move 算（SPEC §5「移動的做法」）
		physical = false,
		collisionbox = { -0.3, 0.0, -0.3, 0.3, 1.7, 0.3 },
		selectionbox = SELECT_STANDING, -- 點選範圍＝整個身體（預設只有腳底半格）
		pointable = true,
		static_save = false, -- 角色由 actors 表管理與重生，不靠引擎存實體
		nametag = "",
		nametag_color = "#FFFFFF",
		nametag_bgcolor = "#00000066",
	},

	-- 觀察者點人（左右鍵都行）→ 檢視面板（island_observer 提供；單向，不影響世界）
	on_rightclick = function(self, clicker)
		core.log("action", "[observer] 右鍵點擊 " .. (self._st and self._st.name or "?"))
		if self._st and island_observer_show and clicker and clicker:is_player() then
			island_observer_show(clicker, self._st)
		end
	end,
	on_punch = function(self, puncher)
		-- 玩家（觀察者）的拳頭不造成傷害；之後角色互鬥走攻擊動作，不走這裡
		if puncher and puncher:is_player() then
			return true
		end
	end,
})

-- 手上的東西（純視覺）：隨當下動作顯示在右手
core.register_entity("island_actors:held_item", {
	initial_properties = {
		visual = "wielditem",
		textures = { "island_items:axe" },
		visual_size = { x = 0.3, y = 0.3, z = 0.3 },
		physical = false,
		pointable = false,
		static_save = false,
	},
})

-- 角色不依賴玩家而活（無人伺服器的關鍵）：鎖住身邊的 mapblock，做法在 island_core
local keep_loaded = island_core.keep_loaded
island_actors.release_loaded = island_core.release_loaded

-- ------------------------------------------------------------------
-- 建立角色
-- ------------------------------------------------------------------
-- id：讀檔放回時沿用原來的編號（別人「認識的人」是用編號記的）
-- 讓 st 在 pos 有一個身體（實體）。開局、讀檔、實體不見了要放回來都走這裡
local function embody(st, pos)
	-- 先鎖住並讀進腳下那一圈區塊，再放實體：實體腳下的區塊不在記憶體就會被引擎刪掉（SPEC §7）
	st.fl_block = nil
	keep_loaded(st, pos)
	local obj = core.add_entity(pos, "island_actors:person")
	if not obj then
		return nil
	end
	st.obj = obj
	obj:get_luaentity()._st = st
	-- 上一個身體留下的持物顯示（身體被引擎收走時它不一定跟著走）
	if st.hand_ent and st.hand_ent:get_pos() then
		st.hand_ent:remove()
	end
	obj:set_properties({
		textures = { "island_person_" .. (st.skin or "blue") .. ".png" },
		nametag = island_actors.label(st),
	})
	-- 右手的持物顯示（視覺）：掛在手的位置，平常隱形
	local he = core.add_entity(pos, "island_actors:held_item")
	if he then
		he:set_attach(obj, "", { x = 4.2, y = 9.5, z = 2.0 }, { x = -40, y = 0, z = 0 })
		he:set_properties({ is_visible = false })
		st.hand_ent = he
	end
	st.hand_shown = nil
	return obj
end

function island_actors.spawn(name, pos, skin, id)
	if id then
		next_id = math.max(next_id, id)
	else
		next_id = next_id + 1
		id = next_id
	end
	local st = {
		id = id,
		name = name,
		skin = skin or "blue",
		-- 動作狀態機：{kind=..., ...}；idle 時等大腦指派
		act = { kind = "idle" },
		queue = nil, -- 走到之後要做的事
		path = nil,
		path_i = 1,
		-- 身上的東西：{ {name="island_items:axe", count=1, used=用掉多少}, ... }
		-- 沒用過的同種疊成一筆，用過的工具一件一筆（island_items/wear.lua）
		held = {},
		wake = "剛醒來",
		log = {}, -- 給觀察者的動作紀錄
	}
	if not embody(st, pos) then
		island_actors.release_loaded(st) -- embody 先鎖了區塊才放實體；人沒放成，鎖要還回去
		next_id = math.max(next_id, id)
		return nil
	end
	st.last_pos = pos
	actors[st.id] = st
	return st
end

-- 躺平（臉朝上）／站起來：睡覺用；身體被收走再接回來時也要照原來的姿勢
-- 躺平的轉法只寫在這一個地方：畫出來的樣子（pose）和「身體壓到哪幾格」（lying_cells）要是同一個轉法，
-- 不然世界以為他躺在空地上、畫面上人卻疊在火上
local function lie_rot(yaw)
	return { x = -math.pi / 2, y = yaw, z = 0 }
end
function island_actors.pose(st, lying)
	local yaw = st.obj:get_yaw() or 0
	st.obj:set_properties({ selectionbox = lying and island_actors.SELECT_LYING or SELECT_STANDING })
	st.obj:set_rotation(lying and lie_rot(yaw) or { x = 0, y = yaw, z = 0 })
	st.lying = lying
end

-- 躺著的身體佔哪幾格（SPEC §4.3 休息/睡「躺下時身體怎麼擺」）
local LIE = {
	len_m = 1.8,  -- 大人躺平從腳到頭頂多長（公尺；模型 island_person.obj 高 18 單位＝1.8 格）；孩子照體型縮
	step_m = 0.3, -- 沿著身體每隔多遠看一次壓到哪一格（公尺；比一格小，斜著躺也不會漏掉一格）
}
island_actors.LIE = LIE
local function body_len(st)
	return LIE.len_m * (st.size_shown or 1) -- size_shown＝孩子畫出來的比例（family.lua）
end
-- 腳所在的那一格：跟走路算「身體佔哪幾格」同一個算法（island_move 的 body_free）
local function foot_cell(pos)
	return { x = math.floor(pos.x + 0.5), y = math.floor(pos.y + 0.51), z = math.floor(pos.z + 0.5) }
end
-- 腳在 pos、朝向 yaw 的人躺平，身體從腳到頭壓到的格子（第一筆＝腳那一格）；第二個回傳值＝頭朝哪（水平單位向量）。
-- 頭的方向問引擎（vector.rotate 跟 set_rotation 同一套轉法，lua_api「Spatial Vectors」），不自己推正負號
function island_actors.lying_cells(pos, yaw, len)
	local dir = vector.rotate(vector.new(0, 1, 0), lie_rot(yaw))
	local foot = foot_cell(pos)
	local cells, seen = {}, {}
	for i = 0, math.ceil(len / LIE.step_m) do
		local d = math.min(len, i * LIE.step_m)
		local c = { x = math.floor(pos.x + dir.x * d + 0.5), y = foot.y, z = math.floor(pos.z + dir.z * d + 0.5) }
		local h = core.hash_node_position(c)
		if not seen[h] then
			seen[h] = true
			cells[#cells + 1] = c
		end
	end
	return cells, dir
end
-- 這個人的身體現在佔著哪幾格：站著＝腳那一格；躺著＝從腳到頭。燒傷（SPEC §4.1）、生火的落點（§4.3）都問這裡
function island_actors.body_cells(st)
	local pos = island_actors.pos_of(st)
	if not pos then
		return {}
	end
	if st.lying and st.obj and st.obj:get_pos() then
		return (island_actors.lying_cells(pos, st.obj:get_yaw() or 0, body_len(st)))
	end
	return { foot_cell(pos) }
end
-- 那一格燒著火嗎：一堆顧著的火（fire 群組：營火、燒著的灶…）或延燒的火焰（flame 群組）。是＝回傳它叫什麼
local function fire_zh(def)
	local g = def.groups or {}
	if (g.fire or 0) > 0 or (g.flame or 0) > 0 then
		return def.description
	end
end
-- 躺著的身體壓不壓得到 c 這一格：燒著的火、實心的東西、水都不行。回傳擋著的是什麼（中文）；躺得下＝nil。
-- 腳那一格只看火：他本來就站在那裡（站在淺水裡、踩在矮東西上的人，腳下本來就是那樣）
local function lie_blocker(c, is_foot)
	local def = core.registered_nodes[core.get_node(c).name]
	if not def then
		return nil
	end
	local fire = fire_zh(def)
	if fire then
		return fire
	end
	if not is_foot and (def.walkable or (def.liquidtype or "none") ~= "none") then
		return def.description ~= "" and def.description or "東西"
	end
end
-- 頭朝這四個方位各是哪個朝向（轉法問 lying_cells，這裡不另外推一次）。順序＝試的順序
local LIE_SIDES = { "北", "東", "南", "西" }
local function side_of(dir)
	if math.abs(dir.x) > math.abs(dir.z) then
		return dir.x > 0 and "東" or "西"
	end
	return dir.z > 0 and "南" or "北"
end
local side_yaw
local function side_yaws()
	if not side_yaw then
		side_yaw = {}
		for k = 0, 3 do
			local yaw = k * math.pi / 2
			local _, dir = island_actors.lying_cells(vector.zero(), yaw, LIE.len_m)
			side_yaw[side_of(dir)] = yaw
		end
	end
	return side_yaw
end
-- 腳在 pos、朝向 yaw 躺下去，第一個擋著的是什麼（沒有＝nil）；第二個回傳值＝擋著的是不是腳那一格
local function lie_blocked(pos, yaw, len)
	for i, c in ipairs(island_actors.lying_cells(pos, yaw, len)) do
		local what = lie_blocker(c, i == 1)
		if what then
			return what, i == 1
		end
	end
end
-- 躺下時頭朝哪邊（SPEC §4.3 休息/睡「躺下時身體怎麼擺」）：角色只說要睡，朝向是世界擺的，
-- 所以世界不能把人擺進火裡、牆裡、水裡。先照現在面對的方向，不行就依序試頭朝北、東、南、西。
-- 回傳朝向；四邊都躺不下＝nil, 每一邊擋著什麼的句子（世界不替他挪位置）
function island_actors.lie_yaw(st)
	local pos = st.obj:get_pos()
	local yaw, len = st.obj:get_yaw() or 0, body_len(st)
	local what, foot = lie_blocked(pos, yaw, len)
	if not what then
		return yaw
	elseif foot then
		return nil, "腳下這一格是" .. what .. "，躺不下"
	end
	local parts = {}
	for _, side in ipairs(LIE_SIDES) do
		local y = side_yaws()[side]
		local w = lie_blocked(pos, y, len)
		if not w then
			return y
		end
		parts[#parts + 1] = side .. "邊是" .. w
	end
	return nil, "這裡躺不下：" .. table.concat(parts, "，")
end
-- 躺下：朝向照 lie_yaw 挑。forced＝不是他選的（昏倒、還沒接上模型的嬰幼兒睏了）：四邊都不行也照樣躺在原來的方向。
-- 回傳 true＝躺下了；false, 原因＝沒躺（身體沒動）
function island_actors.lie_down(st, forced)
	local yaw, why = island_actors.lie_yaw(st)
	if not yaw and not forced then
		return false, why
	end
	if yaw then
		st.obj:set_yaw(yaw)
	end
	island_actors.pose(st, true)
	return true
end
-- st 的身體有沒有壓在一格燒著的火上（SPEC §4.1 燒傷）：有＝回傳那堆火叫什麼
function island_actors.body_in_fire(st)
	for _, c in ipairs(island_actors.body_cells(st)) do
		local def = core.registered_nodes[core.get_node(c).name]
		local fire = def and fire_zh(def)
		if fire then
			return fire
		end
	end
end
-- at 那一格有沒有人的身體佔著：回傳那個人（沒有＝nil）
function island_actors.body_at(at)
	for _, other in pairs(island_actors.all()) do
		if not other.dead and not other.carried_by then
			for _, c in ipairs(island_actors.body_cells(other)) do
				if c.x == at.x and c.y == at.y and c.z == at.z then
					return other
				end
			end
		end
	end
end

-- 確認 st 的身體在世界裡，回傳 實體, 位置。引擎把實體收走了（SPEC §7）就在最後站的位置
-- 當場接回去：正在做的事、後面排的事、走到一半的路都留著。死了、或真的放不回去＝回傳 nil。
-- 每一步清點一次（下面的 globalstep）；大腦回覆、意圖落地、組快照這些進入點動手前也各叫一次，
-- 因為它們可能排在清點之前執行（core.after、HTTP 回呼比本 mod 的 globalstep 早跑）。
island_actors.lost = 0 -- 開機以來接回過幾次（自動測試與觀察用）
local EMBODY_FAIL_LOG_EVERY = 10 -- 放不回去時多久記一次錯誤（秒），不要每一步洗版
function island_actors.body(st)
	if st.dead then
		return nil
	end
	local pos = st.obj and st.obj:get_pos()
	if pos then
		return st.obj, pos
	end
	pos = st.last_pos
	if not pos or not embody(st, pos) then
		local now = core.get_us_time() / 1e6
		if now - (st.embody_fail_at or -EMBODY_FAIL_LOG_EVERY) >= EMBODY_FAIL_LOG_EVERY then
			st.embody_fail_at = now
			-- 帶船與編號（SPEC §7）：同名的人不只一個，光看名字對不到是誰
			core.log("error", "[island_actors] " .. island_actors.tag(st) .. " 的實體不見了，而且放不回去")
		end
		return nil
	end
	island_actors.lost = island_actors.lost + 1
	st.lost = (st.lost or 0) + 1
	if st.last_yaw then
		st.obj:set_yaw(st.last_yaw)
	end
	if st.act.kind == "sleep" or st.act.kind == "down" then
		island_actors.pose(st, true)
		st.obj:set_properties({ nametag = island_actors.label(st) .. (st.act.kind == "sleep" and "（睡著）" or "（倒地）") })
	end
	core.log("warning", ("[island_actors] %s 的實體不見了，已在原地接回（正在做的事照舊：%s）")
		:format(island_actors.tag(st), st.act.kind))
	return st.obj, pos
end

-- 別人要知道 st 在哪（看得到誰、誰聽得到）：身體暫時不在的人以最後站的位置為準。死了＝nil
function island_actors.pos_of(st)
	if st.dead then
		return nil
	end
	return st.obj and st.obj:get_pos() or st.last_pos
end

-- 每一步清點：引擎在每一步最前面整理區塊、刪實體，之後才跑 globalstep 和每個實體的 on_step，
-- 所以在這裡接回去的人，這一步的動作照常執行，一步都不會少
core.register_globalstep(function()
	for _, st in pairs(actors) do
		island_actors.body(st)
	end
	-- 掉在地上的點著的火繩不是角色，淋雨要另外看；放在容器裡的不是地上的東西（SPEC §3.5.1）
	island_actors.douse_dropped_matchcord()
end)

function island_actors.get(id)
	return actors[id]
end

function island_actors.all()
	return actors
end

function island_actors.forget(id)
	actors[id] = nil
end

local function say_bubble(st, text)
	-- 頭上氣泡＝nametag 名字下面那幾行（簡版；之後換獨立文字實體）。話先折行（tags.lua）
	st.obj:set_properties({ nametag = island_actors.bubble_text(st, text) })
	core.after(math.max(2, #text * 0.15), function()
		if st.obj and st.obj:get_pos() then
			st.obj:set_properties({ nametag = island_actors.label(st) })
		end
	end)
end

-- ------------------------------------------------------------------
-- 動作紀錄（SPEC §7）：每個決定落地記一行「開始」、做完記一行「結束」，給事後分析用
-- （身體有多少時間在走、在做事、站著、睡著）。名字會重複，所以每行都帶船與編號。
-- ------------------------------------------------------------------
-- 身體實際在做什麼：由動作種類決定；站著做的事（說話、張望、歇著）在動作上另外標 state
local KIND_STATE = {
	walk = "walk", hunt = "walk", down = "down",
	chop = "work", work = "work", pickup = "work", busy = "work",
	sleep = "sleep", idle = "stand",
}
function island_actors.body_state(st)
	if st.act.thinking then
		return "stand" -- 等模型回覆：人站著（D28），不是在做事
	end
	return st.act.state or KIND_STATE[st.act.kind] or "stand"
end

local function act_log(st, ev, fields)
	fields.ev, fields.ship, fields.id, fields.name = ev, st.ship or "", st.id, st.name
	fields.speed = island_speed.label() -- 當下的倍速檔
	core.log("action", "[actor_act] " .. core.write_json(fields))
end
island_actors.act_log = act_log

-- 紀錄裡除了 action、target 之外還照抄的欄位（SPEC §7 動作紀錄；D70 之後對象分寫在這幾欄）：
-- 他寫了才記（沒寫的不出現在那一行），記的是他寫的原樣（編號）
local ACT_LOG_FIELDS = { "to", "with", "count", "at", "text" }

-- 手上這個決定結束了（做完、做不成、被打斷、人死了）
function island_actors.act_end(st, result)
	local cur = st.cur
	if not cur then
		return
	end
	st.cur = nil
	st.last_act = { action = cur.action, target = cur.target, result = result or st.wake or "",
		sim_s = math.floor((island_clock.now() - cur.t0) * 10 + 0.5) / 10, states = cur.by }
	for _, f in ipairs(ACT_LOG_FIELDS) do
		st.last_act[f] = cur[f]
	end
	island_actors.act_log(st, "end", table.copy(st.last_act))
end

-- 一個新的決定落地了（小腦自己接的下一段不算新的決定）
function island_actors.act_begin(st, intent)
	island_actors.act_end(st, "被新的決定打斷")
	st.cur = { action = intent.action or "", target = intent.target or "", t0 = island_clock.now(), by = {} }
	local start = { action = st.cur.action, target = st.cur.target, state = island_actors.body_state(st) }
	for _, f in ipairs(ACT_LOG_FIELDS) do
		local v = intent[f]
		if type(v) == "number" then
			v = tostring(v)
		end
		if type(v) == "string" and v ~= "" then
			st.cur[f], start[f] = v, v
		end
	end
	island_actors.act_log(st, "start", start)
	if st.act.kind == "idle" then
		island_actors.act_end(st) -- 立刻就有結果的事
	end
end

local function log_event(st, text)
	st.log[#st.log + 1] = text
	if #st.log > 60 then
		table.remove(st.log, 1)
	end
	core.log("action", "[actor:" .. st.name .. "] " .. text)
end
island_actors.log_event = log_event

-- ------------------------------------------------------------------
-- 動作指派（之後由大腦橋呼叫；自測指令也走這裡）
-- ------------------------------------------------------------------

-- 從 from 直線走得到 target 嗎——照世界自己的走路規則（island_move：人跨得上 2.3 m、站在梯子那一格多爬幾格），
-- 不碰水（碰到水就交給引擎尋路，跟原本一樣繞）
local STRAIGHT_OPTS = setmetatable({ wade = 0 }, { __index = BODY })
local function straight_ok(from, target)
	local _, _, status = island_move.advance(from, target.x, target.z, math.huge, STRAIGHT_OPTS)
	return status == "arrived"
end

-- 走到某點，之後接著做 then_act（可為 nil）
function island_actors.walk_to(st, target, then_act)
	local from = st.obj:get_pos()
	-- 直線走得到就直線走；走不到才請引擎尋路（SPEC §5「移動的做法」）。
	-- 引擎的尋路不認梯子、也只跨兩格：全交給它，搭了梯子的牆一律繞過去，梯子等於沒用。
	-- find_path 需要可走表面；尋路失敗就直線走
	local path = not straight_ok(from, target) and core.find_path(from, target, 48, 2, 2, "A*_noprefetch")
	st.path = path or { target }
	st.path_i = 1
	st.act = { kind = "walk", target = target }
	st.queue = then_act
end

-- 就地開砍（SPEC §4.3 砍伐）：tree_base＝那棵樹的那一格、axe＝他在 with 寫的那一把（身上的那一筆）。
-- 樹搆不搆得到、斧頭在不在身上由分派先查（island_refs.query）；這裡不走路、不替他找斧頭。
-- 那一格已經沒有能砍的樹＝回傳 false（什麼都沒做）
function island_actors.chop(st, tree_base, axe)
	local tree = island_items.collect_tree(tree_base)
	if not tree then
		return false
	end
	-- 一疊沒用過的：分出一件來用（磨的是這一件，其餘還是新的）。不先分開的話每一步都會從那一疊再分一件新的出來磨
	if (axe.count or 1) > 1 then
		axe.count = axe.count - 1
		axe = { name = axe.name, count = 1 }
		st.held[#st.held + 1] = axe
	end
	-- 揮斧總秒數 ~ 幹高（近似胸徑）；竹子快得多。石斧要幾倍的時間（island_items.WORK_X；SPEC §4.6）
	local secs = (tree.is_bamboo and CHOP_S_BAMBOO or (#tree.trunk * CHOP_S_PER_TRUNK))
		* island_items.work_x(axe.name)
	st.act = { kind = "chop", base = tree.base, left = secs, total = secs, tool = axe }
	return true
end

function island_actors.holds(st, itemname)
	for _, it in ipairs(st.held) do
		if it.name == itemname then
			return true
		end
	end
	return false
end

-- 這一刻手上該亮出什麼（純視覺，由動作決定）
local function hand_item_now(st)
	local a = st.act
	if a.kind == "chop" then
		return a.tool.name -- 他寫的那一把
	elseif a.kind == "hunt" then
		return a.with -- 拿來打的那一樣（徒手＝nil）
	elseif a.kind == "busy" or a.kind == "work" then
		return a.hand
	end
end

local function update_hand(st)
	if not st.hand_ent or not st.hand_ent:get_pos() then
		return
	end
	local want = hand_item_now(st)
	if want ~= st.hand_shown then
		st.hand_shown = want
		st.hand_ent:set_properties({
			is_visible = want ~= nil,
			textures = { want or "island_items:axe" },
		})
	end
end

-- 依物品群組判定（例如 axe＝任何能當斧頭用的工具；屬性在物品定義裡）
function island_actors.holds_group(st, group)
	for _, it in ipairs(st.held) do
		local def = core.registered_craftitems[it.name]
		if def and def.groups and (def.groups[group] or 0) > 0 then
			return true
		end
	end
	return false
end

-- 從容器拿「那一行」的東西（SPEC §4.3「指到的就是那一樣」）：line.tool＝用過的那一件（照號認）；不然＝沒用過的那幾個。
-- island_crate.take 只認種類，所以整種先拿出來，要的留下、其餘原樣放回去。
-- 回傳拿到的每一批 { {count=, used=, hw=, no=}, ... }、那一行原本共有幾個
local function take_line(cpos, name, n, line)
	local out, there = {}, 0
	for _, c in ipairs(island_crate.take(cpos, name, island_crate.count(cpos, name))) do
		local take = 0
		if line.tool and c.no == line.no or not line.tool and not c.no then
			there = there + c.count
			take = math.min(n, c.count)
			n = n - take
		end
		if take > 0 then
			out[#out + 1] = { count = take, used = c.used, hw = c.hw, no = c.no }
		end
		if c.count > take then
			island_crate.put(cpos, name, c.count - take, c.used, c.hw, c.no)
		end
	end
	return out, there
end

-- ------------------------------------------------------------------
-- 逐步執行：由世界時鐘一小步一小步推（island_clock.on_tick）
-- ------------------------------------------------------------------
local function stop_walk(st, wake)
	st.queue = nil
	st.act = { kind = "idle" }
	st.wake = wake
end

-- 走不過去了（why＝"steep" 地勢太陡／"obstacle" 被東西擋住）。回傳 true＝換了一條路，接著走
local function walk_blocked(st, a, pos, why)
	-- 要去的那一格本身站不進去（樹、貨箱、搭起來的東西）：走到旁邊就算到了
	if st.path_i >= #st.path
		and vector.distance({ x = pos.x, y = 0, z = pos.z }, { x = a.target.x, y = 0, z = a.target.z }) <= NEAR_ENOUGH_M then
		st.path, st.path_i = {}, 1
		return true
	end
	-- 牽著牛車（SPEC §3.5.4）：比輪軸深的水，照實講是車過不去
	local lead = island_actors.leading(st)
	if lead and why == "deep" then
		stop_walk(st, "前面的水太深，牛車過不去")
		return false
	end
	-- 大障礙交還給人（SPEC §4.3）：前面是爬不上去的陡坡崖壁就立刻停，不左右亂試
	if why == "steep" and not st.in_water then
		stop_walk(st, lead and "前面的坎太高，牛車上不去"
			or "前面的地勢太陡，爬不上去")
		return false
	end
	-- 小障礙世界自己繞：左右輪流、越繞越遠（人在林子裡本來就會繞樹）
	a.detour = (a.detour or 0) + 1
	if DETOUR_M[a.detour] then
		local dir = vector.direction(pos, { x = a.target.x, y = pos.y, z = a.target.z })
		local side = (a.detour % 2 == 1) and 1 or -1
		local via = {
			x = pos.x - dir.z * DETOUR_M[a.detour] * side,
			y = pos.y,
			z = pos.z + dir.x * DETOUR_M[a.detour] * side,
		}
		st.path = { via, a.target }
		st.path_i = 1
		return true
	end
	-- 擋路的是什麼要照實講：身邊有搭起來的東西（牆、關著的門、籬笆）就不是樹木草叢
	stop_walk(st, st.in_water and "在水裡撲騰了半天，沒能游到那邊"
		or core.find_node_near(pos, BUILT_NEAR_M, { "group:buildpart" })
			and "被搭起來的東西擋著，繞了幾次都過不去"
		or "被樹木草叢擋著，繞了幾次都擠不過去")
	return false
end

-- 這個人現在每踏進一柱走多快（island_move.advance 的 pace）。running＝用跑的（追獵物）。
-- 整個人的條件（負重、亮度、年齡、體力）一小步裡不變，先算好；坡度、地表、水深每一柱問一次。
-- 「這一帶的坡度」記在人身上（st.slope）：看的是近一段路的平均，不是腳下這一格的台階
local function pace_of(st, pos, running)
	local body = st.body
	local inp = {
		path = false, -- 人踩出來的路還沒做（SPEC §14）
		load = body and island_actors.carried_kg(st) / body.weight or 0,
		light = island_actors.light_at(pos),
		age = body and body.age,
		stamina = body and island_body.stamina_factor(body) or 1,
		spent = running and (st.wind or island_pace.CFG.run_wind_s) <= 0,
	}
	-- 端著裝了水的開口容器：自動放慢成小心端著走（SPEC §3.5.1「端著水走」）
	local carry_f = island_actors.open_water_held(st) and island_items.CARRY.walk_factor or 1
	local was_floating
	return function(ground, depth, floating, dy, run)
		-- 浮著的時候、下水與上岸的那一步，腳的高低差是浮力不是坡
		local slope_dy = (floating or was_floating) and 0 or dy
		was_floating = floating
		st.slope = island_pace.slope_after(st.slope or 0, slope_dy, run)
		if floating then
			return island_pace.swim(inp)
		end
		inp.slope, inp.terrain, inp.wade = st.slope, ground and ground._terrain, depth
		return (running and island_pace.run(inp) or island_pace.walk(inp)) * carry_f
	end
end
island_actors.pace_of = pace_of -- 追打用跑的（fight.lua）

-- 往前走 budget 個模擬秒。這一段走完、小腦又接了下一段，回傳沒用完的模擬秒（接著走，不會每段頓一下）
local function walk_some(st, budget)
	local a, obj = st.act, st.obj
	local pos = obj:get_pos()
	local pace = pace_of(st, pos)
	-- 端著水走得慢：回報帶一句為什麼慢（只講一次）
	local carried = island_actors.open_water_held(st)
	if carried and not a.slow_said then
		a.slow_said = true
		island_actors.add_note(st, island_items.CARRY.slow_zh:format(carried.short or carried.zh))
	end
	-- 牽著牛車（SPEC §3.5.4）：走不快過牛拉車的速度（跟人自己這一柱的速度取較小），也只走得到牛和車過得去的地方
	local body = BODY
	local lead = island_actors.leading(st)
	local wp0 = lead and st.path and st.path[st.path_i]
	if wp0 then
		local cap, lopts, stuck = island_actors.lead_move(st, lead, pos, wp0)
		if not cap then
			stop_walk(st, stuck)
			return nil
		end
		local own = pace
		pace = function(...)
			return math.min(own(...), cap)
		end
		body = lopts
	end
	local left = budget
	local leftover
	for _ = 1, 64 do -- 一小步裡最多換幾次目標點（路徑點、繞路）
		local wp = st.path and st.path[st.path_i]
		if not wp then
			-- 走完這一段馬上接下一段（小腦自己接的路）
			if st.queue and st.queue.now then
				local q = st.queue
				st.queue = nil
				st.act = { kind = "idle" }
				obj:move_to(pos, true)
				q.done(st)
				leftover = left
			else
				st.act = st.queue or { kind = "idle" }
				st.queue = nil
				if st.act.kind == "idle" then
					st.wake = "到了"
				end
			end
			break
		end
		local np, moved, status, used, up, down = island_move.advance(pos, wp.x, wp.z, left, body, pace)
		-- 一步高過、落過 step_m：手腳並用爬上去、跳下去，端著的水灑了
		if up > island_items.CARRY.step_m then
			island_actors.carry_check(st, "climb")
		elseif down > island_items.CARRY.step_m then
			island_actors.carry_check(st, "fall")
		end
		if moved > 0 then
			obj:set_yaw(core.dir_to_yaw(vector.direction(pos, { x = np.x, y = pos.y, z = np.z }))) -- 面向走的方向
			island_actors.drag(st, np, obj:get_yaw()) -- 牛和車跟在後面
		end
		pos, left = np, left - used
		if status == "arrived" then
			st.path_i = st.path_i + 1
		elseif status == "unloaded" then
			-- 前面的地還沒載入：先叫引擎載，這一小步原地等（時間照過）
			core.load_area(vector.offset(pos, -32, -24, -32), vector.offset(pos, 32, 24, 32))
			break
		elseif status then
			obj:move_to(pos, true)
			if not walk_blocked(st, a, pos, status) then
				return nil
			end
		else
			break -- 這一小步的時間用完了
		end
	end
	obj:move_to(pos, true) -- 給畫面的是平順的位移，不是瞬間跳過去
	st.last_pos = pos
	return leftover
end

-- 「忙著做事」往前推 used 秒（step 與純計算的測試共用這一份）。
-- 邊做邊生效的事（喝水一口一口進身體）：每一小步先結算這一步做掉的份；
-- 中途被換掉的動作不會再被呼叫，做掉的留著（SPEC §4.3 喝水）
function island_actors.busy_step(st, used)
	local a = st.act
	if a.tick then
		a.tick(st, math.min(used, a.left))
	end
	a.left = a.left - used
	if a.left <= 0 then
		st.act = { kind = "idle" }
		if a.done then
			a.done(st)
		elseif a.done_wake then
			st.wake = a.done_wake
		end
	end
end

function island_actors.step(st, dt, real_dt, first)
	local a = st.act
	local obj = st.obj
	local pos = obj:get_pos()
	if not pos then
		return
	end
	-- 不在睡就恢復站姿（睡覺時是躺平的）
	if st.lying and a.kind ~= "sleep" and a.kind ~= "down" then
		island_actors.pose(st, false)
	end
	-- 被抱著的孩子：位置跟著抱他的大人，不自己落地、不自己泡水（SPEC §4.7）
	if st.carried_by then
		island_family.ride(st)
		if st.carried_by then
			return
		end
	end
	if first then
		update_hand(st) -- 手上的東西跟著動作換
		keep_loaded(st, pos) -- 跨 mapblock 就換一批鎖住的區塊；鎖定還沒生效就盯著（island_core/loaded.lua）
		-- 重力與浮力：腳下沒東西就落到底，在水裡就浮著（頭露出水面）
		local y = island_move.stand(pos.x, pos.z, pos.y, BODY)
		if y and pos.y - y > island_items.CARRY.step_m then
			island_actors.carry_check(st, "fall") -- 腳下的地沒了，掉下去
		end
		if y and math.abs(y - pos.y) > 0.01 then
			pos.y = y
			obj:move_to(pos, true)
		end
	end
	st.last_pos = pos -- 實體萬一被引擎收走，從這裡接回來（island_actors.body）
	st.last_yaw = obj:get_yaw()
	-- 點著的火繩淋雨就滅（跟火把同一條遮蔽；SPEC §3.5.1）。閒著也要看，不然雨下了火繩還點著
	island_actors.douse_held_matchcord(st, pos)

	-- 人在水裡（SPEC §4.1）：泡到哪、踩不踩得到底、憋氣與溺水
	local function is_liquid(dy)
		local def = core.registered_nodes[core.get_node(vector.offset(pos, 0, dy, 0)).name]
		return def and def.liquidtype and def.liquidtype ~= "none"
	end
	local head_in = is_liquid(1.4)
	local body_in = head_in or is_liquid(0.6)
	st.in_water = body_in
	st.head_under = head_in
	-- 腳下 FOOT_REACH_M 之內有地＝站在水裡；沒有＝踩不到底（快照的講法不一樣）
	local under = core.registered_nodes[core.get_node(vector.offset(pos, 0, -FOOT_REACH_M, 0)).name]
	st.on_bottom = body_in and under ~= nil and under.walkable or false
	-- 開局時站在海裡的人：第一次走到不泡水的地方，那裡就是他「上岸的地方」（SPEC §4.2「方位」欄）。
	-- 腳下要真的踩著地：重開機後腳下那一塊還沒讀進來時，讀出來不是水也不是地，不能當成上了岸
	if st.at_sea and not body_in and under and under.walkable then
		st.at_sea = nil
		st.origin = { x = pos.x, y = pos.y, z = pos.z }
	end
	if head_in then
		st.submerged = (st.submerged or 0) + dt
		if st.submerged > BREATH_ALERT_S and not st.breath_alerted then
			st.breath_alerted = true
			st.wake = "頭浸在水裡，喘不過氣"
			st.queue = nil
			st.act = { kind = "idle" } -- 中斷手上的事，讓大腦立刻反應
			return
		end
		if st.submerged > DROWN_S then
			island_actors.die(st, "溺水")
			return
		end
	else
		st.submerged = 0
		st.breath_alerted = false
	end
	-- 端著裝了水的開口容器：現在的移動方式、手上的動作會不會讓水灑（查 island_items.CARRY，SPEC §3.5.1）
	island_actors.carry_check(st, island_actors.carry_mode(st, a))
	-- 沒在跑的時候，跑的力氣慢慢回來（跟動物同一套力竭規則，SPEC §3.1）
	if a.kind ~= "hunt" and st.wind then
		st.wind = st.wind + island_pace.CFG.run_wind_back * dt
		if st.wind >= island_pace.CFG.run_wind_s then
			st.wind = nil -- 回滿了
		end
	end
	if a.kind == "idle" then
		return
	end

	if a.kind == "walk" then
		local budget = dt
		for _ = 1, WALK_CHAIN_MAX do
			budget = walk_some(st, budget)
			if not budget or budget <= 0 or st.dead or st.act.kind ~= "walk" then
				break
			end
		end
		return
	end

	if a.kind == "chop" then
		obj:set_yaw(core.dir_to_yaw(vector.direction(pos, a.base))) -- 面向樹
		local swing = dt * (st.body and island_body.stamina_factor(st.body) or 1) -- 累了掄斧變慢（模擬秒）
		a.left = a.left - swing
		-- 斧頭照揮了多久磨損（SPEC §4.6）；砍到一半用壞了，樹沒倒
		-- 磨的是他寫的那一把（a.tool）；那一把不在身上了就停，不換身上另一把
		local axe
		for _, it in ipairs(st.held) do
			axe = axe or (it == a.tool and it or nil)
		end
		if not axe or island_actors.wear_tool(st, axe, island_actors.secs_to_min(swing)) then
			st.act = { kind = "idle" }
			st.wake = axe and "砍到一半停下了，樹還沒倒" or "斧頭不在手上了，樹還沒倒"
			return
		end
		-- 揮斧的可見回饋：木屑粒子（畫面效果，照真實秒）
		a.ptimer = (a.ptimer or 0) - real_dt
		if a.ptimer <= 0 then
			a.ptimer = 1.0
			core.add_particlespawner({
				amount = 6, time = 0.3,
				minpos = vector.offset(a.base, -0.3, 0.4, -0.3),
				maxpos = vector.offset(a.base, 0.3, 1.2, 0.3),
				minvel = { x = -1, y = 1, z = -1 }, maxvel = { x = 1, y = 2.5, z = 1 },
				minacc = { x = 0, y = -8, z = 0 }, maxacc = { x = 0, y = -8, z = 0 },
				minexptime = 0.4, maxexptime = 0.9, minsize = 1.5, maxsize = 2.5,
				texture = "island_wood_chip.png", -- 斧頭劈下的淺色木片（不是枝柴）
			})
		end
		if a.left <= 0 then
			local tree = island_items.collect_tree(a.base)
			if tree then
				island_actors.refresh_tree(tree.base) -- 樹上現在有沒有果先對一次（剛生成的樹還沒輪到），果才會跟著掉
				island_items.fell_tree(tree)
				log_event(st, "砍倒了一棵" .. (tree.is_bamboo and "竹" or "樹")
					.. "（幹高 " .. #tree.trunk .. "）")
				st.wake = "樹倒了，東西散落在地上"
			else
				st.wake = "那棵樹不見了"
			end
			st.act = { kind = "idle" }
		end
		return
	end

	-- 追著打（人或動物）：fight.lua
	if a.kind == "hunt" then
		island_actors.fight_step(st, a, dt, pos)
		return
	end

	-- 倒在地上不省人事（SPEC §4.1 受傷與失血）：什麼都做不了，醒不醒由身體結算決定（actions.lua）
	if a.kind == "down" then
		return
	end

	if a.kind == "busy" then
		-- 等模型（thinking）、等大腦服務重試（real）等的是真實網路，照真實秒；其餘都是模擬秒
		island_actors.busy_step(st, (a.thinking or a.real) and real_dt or dt)
		return
	end

	-- 一格一格做的活（整地、播種、收割、撒網）：每做完一格世界就變一點，
	-- 中途被打斷，做完的部分留在世界裡（SPEC §4.3「動作可以中途放棄」）
	if a.kind == "work" then
		local tp = a.todo[a.i]
		if not tp then
			st.act = { kind = "idle" }
			st.wake = a.finish(st, a)
			return
		end
		if tp.x then
			obj:set_yaw(core.dir_to_yaw(vector.direction(pos, { x = tp.x, y = pos.y, z = tp.z })))
		end
		a.left = a.left - dt * (st.body and island_body.stamina_factor(st.body) or 1)
		if a.left <= 0 then
			a.each(st, tp, a)
			a.i = a.i + 1
			a.left = a.left + a.per -- 多做的零頭算進下一格
		end
		return
	end

	if a.kind == "sleep" then
		return
	end

	if a.kind == "pickup" then
		a.left = a.left - dt
		if a.left <= 0 then
			-- 拿的就是他寫的那一行（SPEC §4.3「指到的就是那一樣」）：a.want＝哪一種、a.n＝幾個、
			-- a.line＝{ no＝那一行的號, tool＝是不是用過的那一件 }；a.crate＝容器的位置（沒有＝地上的那一堆）。
			-- 拿得動多少算多少，其餘留在原地（SPEC §3.5.1 負重）
			local taken, left_behind = 0, false
			if a.crate then
				if island_crate.is_crate(a.crate) then
					local fit = island_actors.fits(st, a.want)
					local got, there = take_line(a.crate, a.want, math.min(a.n, fit), a.line)
					left_behind = fit < math.min(a.n, there)
					for _, c in ipairs(got) do
						island_actors.add_raw(st, a.want, c.count, c.used, c.hw, c.no)
						taken = taken + c.count
					end
				end
			else
				for _, o in ipairs(island_actors.objects_at_hand(obj:get_pos())) do
					local le = o:get_luaentity()
					if le and le.name == "__builtin:item" and le.itemstring and le.itemstring ~= "" then
						local iname, cnt, used, hw, tool_no = island_items.parse_stack(le.itemstring)
						-- 就是那一堆（那一件）：旁邊另一堆同一種的不拿（跟 island_refs.have 同一個認法）
						local it_is = iname == a.want
							and (a.line.tool and tool_no == a.line.no or not a.line.tool and le._ref_no == a.line.no)
						if it_is and taken < a.n then
							local take = math.min(cnt, island_actors.fits(st, iname), a.n - taken)
							if take < math.min(cnt, a.n - taken) then
								left_behind = true
							end
							if take > 0 then
								island_actors.add_raw(st, iname, take, used, hw, tool_no)
								taken = taken + take
								if take >= cnt then
									o:remove() -- 這一堆拿光了：它的號跟著作廢（island_refs 掛在物品實體的 on_deactivate）
								else
									le:set_item(island_items.make_stack(iname, cnt - take, used, hw, tool_no))
								end
							end
						end
					end
				end
			end
			if taken > 0 then
				log_event(st, "撿起：" .. a.want .. " " .. taken)
				-- 從哪裡拿的照實講（貨箱、木箱、竹籃…；架子是「從竹架上」）
				-- 拿的是哪一行照他寫的編號講（a.line.tag＝「[215] 米（一斤裝）」；SPEC §4.3 拿取，D70）
				local from = a.crate and ("從" .. island_crate.zh(a.crate) .. (island_crate.inside_zh(a.crate) == "上" and "上" or ""))
				local what = a.line.tag or island_actors.item_zh(a.want)
				st.wake = a.crate and ("%s拿了 %s %d 個"):format(from, what, taken) .. (left_behind and "，其餘的拿不動" or "")
					or ("撿起了 %s %d 個"):format(what, taken) .. (left_behind and "，其餘的拿不動，還在地上" or "")
			elseif left_behind then
				st.wake = "身上的東西已經重得拿不動了"
			elseif a.crate then
				-- 容器還在＝那樣東西被別人拿走了；容器不在了（被搬走、拆掉）＝照實講那一行不在了（R4），不一律叫「貨箱」
				st.wake = island_crate.is_crate(a.crate)
					and (island_crate.zh(a.crate) .. island_crate.inside_zh(a.crate) .. "沒有那樣東西了")
					or ((a.line.tag or island_actors.item_zh(a.want)) .. "已經不在那裡了，" .. island_refs.ACTIONS.pick_up.undone)
			else
				st.wake = "地上沒撿到什麼"
			end
			st.act = { kind = "idle" }
		end
		return
	end
end

island_actors.say = say_bubble

-- 世界時鐘每一小步把每個人推一次（人不在、實體暫時不見的跳過）
island_clock.on_tick(function(dt, real_dt, first)
	for _, st in pairs(actors) do
		-- 一路走下去鎖住的整條路：人停下來（或死了）就放掉
		if st.far_hold and (st.dead or st.act.kind == "idle" or st.act.kind == "down" or st.act.thinking) then
			island_actors.far_release(st)
		end
		-- 伺服器這一步的第一小步先清點身體：被引擎收走的同一步就接回，這一步的動作照常推（SPEC §7）。
		-- 世界時鐘的 globalstep（island_core）比本 mod 的清點早跑，所以在這裡也要叫一次
		if first then
			island_actors.body(st)
		end
		if not st.dead and st.obj and st.obj:get_pos() then
			island_actors.step(st, dt, real_dt, first)
			local cur = st.cur
			if cur and not st.dead then
				local state = island_actors.body_state(st)
				cur.by[state] = (cur.by[state] or 0) + dt
				if st.act.kind == "idle" then
					island_actors.act_end(st)
				end
			end
		end
	end
end)

-- ------------------------------------------------------------------
-- 開發用的示範（/actortest）：在東岸沙灘放一個測試角色，走向最近的樹、砍倒、撿拾。
-- 用 /actortest 觸發（也可在 Ken 不在時由 core.after 自跑）。
-- 跟角色走同一條路：每一步下一個動作（apply_intent），對象寫編號（SPEC §4.3，D70）——號當場從他的快照查。
-- ------------------------------------------------------------------
-- 示範用：拍一份快照，回傳符合 match(thing) 的東西裡最近那一樣的編號（"[12]"）與那樣東西；沒有＝nil。
-- 「挑最近的」是示範腳本替自己做的決定，不是世界替角色做的
function island_actors.demo_ref(st, match)
	island_actors.snapshot(st)
	local pos = st.obj:get_pos()
	local best, bd
	for _, thing in pairs(st.refs_seen or {}) do
		local p = match(thing) and island_refs.where(thing, st)
		local d = p and vector.distance(pos, p)
		if d and (not bd or d < bd) then
			best, bd = thing, d
		end
	end
	return best and island_refs.tag(best.no), best
end

local function run_selftest(origin)
	local st = island_actors.spawn("測試甲", origin, "blue")
	if not st then
		return "spawn 失敗"
	end
	island_actors.attach_body(st, 58, 28) -- 快照要讀身體的感覺：沒有身體的人照不出快照
	st.held = { { name = "island_items:axe", count = 1 } }
	local tree_no, tree_t = island_actors.demo_ref(st, function(t)
		return t.kind == "tree" and not t.recalled
	end)
	if not tree_no then
		return "附近沒有看得到的樹"
	end
	-- 一步一步下：走到樹旁 → 砍 → 走到地上的東西旁 → 撿。每一步等上一步做完（idle）
	local stage = 0
	local function poll()
		if st.dead or not st.obj:get_pos() then
			return
		end
		if st.act.kind ~= "idle" then
			core.after(1, poll)
			return
		end
		stage = stage + 1
		local intent
		if stage == 1 then
			intent = { action = "walk", target = tree_no }
		elseif stage == 2 then
			intent = { action = "chop_tree", target = tree_no,
				with = island_actors.demo_ref(st, function(t) return t.kind == "held" end) }
		elseif stage == 3 or stage == 4 then
			local no = island_actors.demo_ref(st, function(t) return t.kind == "drop" end)
			intent = no and { action = stage == 3 and "walk" or "pick_up", target = no, count = stage == 4 and "全部" or nil }
		end
		if not intent then
			log_event(st, "自測完成（剛剛：" .. tostring(st.wake) .. "）；手上：" .. core.write_json(st.held))
			return
		end
		island_actors.snapshot(st) -- 他照的是這一份
		island_actors.apply_intent(st, intent)
		core.after(1, poll)
	end
	core.after(1, poll)
	return "自測開始：目標樹在 " .. core.pos_to_string(tree_t.pos)
end

core.register_chatcommand("actortest", {
	description = "角色自測：砍最近的樹並撿拾",
	func = function(pname)
		local player = core.get_player_by_name(pname)
		if not player then
			return false
		end
		return true, run_selftest(player:get_pos())
	end,
})

-- 無人時的自動自測：伺服器啟動 20 秒後在東岸跑一輪（結果看日誌）
-- 只在 island_selftest = true 時跑，正式切片不要有測試角色
core.after(20, function()
	if not core.settings:get_bool("island_selftest", false) then
		return
	end
	if island_actors.selftest_done then
		return
	end
	island_actors.selftest_done = true
	-- 東岸沙灘內側一點（r≈900, 平原區）
	local origin = { x = 430, y = 40, z = 0 }
	-- 先 emerge 再跑
	island_core.emerge(vector.offset(origin, -32, -40, -32), vector.offset(origin, 32, 40, 32),
		function()
			-- 把 y 放到地表
			for y = 120, 1, -1 do
				local n = core.get_node({ x = origin.x, y = y, z = origin.z }).name
				if n ~= "air" and n ~= "ignore" then
					origin.y = y + 1
					break
				end
			end
			local msg = run_selftest(origin)
			core.log("action", "[actortest] " .. msg)
		end)
end)

-- 動作的落地函式（D70）：動作名 → function(st, intent)。每個動作在**自己的檔案**登記；
-- intent 是模型寫的原樣（欄位裡是編號），用 island_refs.query 解。分派（perceive.lua dispatch）只查這張表
island_actors.ACT = {}
dofile(core.get_modpath("island_actors") .. "/refs.lua") -- 編號（SPEC §4.2、§4.3；D70）：快照與每個動作都用，要最先載入
dofile(core.get_modpath("island_actors") .. "/names.lua")
dofile(core.get_modpath("island_actors") .. "/tags.lua")
dofile(core.get_modpath("island_actors") .. "/lineage.lua")
dofile(core.get_modpath("island_actors") .. "/family.lua")
dofile(core.get_modpath("island_actors") .. "/remains.lua")
dofile(core.get_modpath("island_actors") .. "/actions.lua")
dofile(core.get_modpath("island_actors") .. "/firing.lua")
dofile(core.get_modpath("island_actors") .. "/cart.lua")
dofile(core.get_modpath("island_actors") .. "/gather.lua")
dofile(core.get_modpath("island_actors") .. "/mine.lua")
dofile(core.get_modpath("island_actors") .. "/smelt.lua")
dofile(core.get_modpath("island_actors") .. "/husbandry.lua")
dofile(core.get_modpath("island_actors") .. "/perceive.lua")
dofile(core.get_modpath("island_actors") .. "/fight.lua")
dofile(core.get_modpath("island_actors") .. "/dress.lua")
dofile(core.get_modpath("island_actors") .. "/aid.lua")
dofile(core.get_modpath("island_actors") .. "/butcher.lua")

-- ------------------------------------------------------------------
-- 存檔與接續（SPEC §9）：每個活人的狀態存進世界資料夾，重開機放回原地。
-- 做到一半的事不保留——他會站在那裡重新想。
-- ------------------------------------------------------------------
local storage = core.get_mod_storage()
-- 只在這次開機有意義的欄位（實體、進行中的動作、鎖住的區塊……）不存
local TRANSIENT = {
	obj = true, hand_ent = true, act = true, queue = true, path = true, path_i = true,
	fl_set = true, fl_block = true, fl_settling = true, fl_refill_at = true,
	awaiting = true, hand_shown = true, last_pos = true, last_yaw = true, lost = true, embody_fail_at = true,
	in_water = true, head_under = true, on_bottom = true, submerged = true, lying = true,
	size_obj = true, size_shown = true,
	sight = true, guide_pending = true, tracked = true, land_cache = true, called = true, cur = true, last_act = true, far_hold = true, sight_wait = true,
	sight_at = true, far_at = true, recall_at = true,
	refs = true, refs_seen = true, -- 最近一份快照的編號登記（island_refs；每份快照重做）
	lead = true, -- 套著的牛車（SPEC §3.5.4）：不存；重開機後車停在原地，要再套一次
}

function island_actors.record(st)
	-- 實體暫時不見的人也要存（用最後站的位置），不然一存檔他就永遠消失
	local pos = st.obj and st.obj:get_pos() or st.last_pos
	if st.dead or not pos then
		return nil
	end
	local rec = { pos = vector.round(pos) }
	for k, v in pairs(st) do
		if not TRANSIENT[k] and type(v) ~= "function" and type(v) ~= "userdata" then
			rec[k] = v
		end
	end
	return rec
end

function island_actors.restore(rec)
	local st = island_actors.spawn(rec.name, vector.offset(rec.pos, 0, 0.5, 0), rec.skin, rec.id)
	if not st then
		return nil
	end
	for k, v in pairs(rec) do
		if k ~= "pos" then
			st[k] = v
		end
	end
	return st
end

function island_actors.save()
	local list = {}
	for _, st in pairs(actors) do
		list[#list + 1] = island_actors.record(st)
	end
	storage:set_string("actors", core.serialize(list))
	storage:set_string("next_id", tostring(next_id))
end

next_id = tonumber(storage:get_string("next_id")) or 0
local SAVE_EVERY = 30 -- 秒
local save_t = 0
local loaded = storage:get_string("actors") == "" -- 還沒放回去之前不能存（會把存檔蓋成空的）
core.register_globalstep(function(dtime)
	save_t = save_t + dtime
	if save_t > SAVE_EVERY and loaded then
		save_t = 0
		island_actors.save()
	end
end)
core.register_on_shutdown(function()
	if loaded then
		island_actors.save()
	end
end)

core.after(6, function()
	local list = core.deserialize(storage:get_string("actors")) or {}
	local pending = #list
	if pending == 0 then
		loaded = true
		return
	end
	for _, rec in ipairs(list) do
		island_core.emerge(vector.offset(rec.pos, -24, -24, -24), vector.offset(rec.pos, 24, 24, 24),
			function()
				if not island_actors.restore(rec) then
					core.log("error", "[island_actors] 讀檔放不回 " .. tostring(rec.name))
				end
				pending = pending - 1
				if pending == 0 then
					loaded = true
					core.log("action", "[island_actors] 讀檔：" .. #list .. " 人放回原地")
				end
			end)
	end
end)
