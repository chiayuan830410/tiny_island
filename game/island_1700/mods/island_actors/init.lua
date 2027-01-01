-- island_actors：角色的「身體與手腳」。這裡只有動作的執行與後果，
-- 沒有任何行為決策——決策之後由大腦橋（模型）供給（第一原則）。
-- 本檔先做 L3b 範圍：實體、走路（尋路）、砍樹、撿放；含伺服端自測。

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

local WALK_SPEED = 2.6 -- m/s（約時速 9.4 km 的 60%，Tobler 無路近似【假設】）
local CHOP_SEC_PER_CM = 1.0 -- 每公分胸徑揮斧秒數的占位值【假設，之後接品質/熟練】

local CLIMB_M = 2.3 -- 人手腳並用爬得上去的落差（公尺）；實體的 stepheight 用同一個數
island_actors.CLIMB_M = CLIMB_M
local FOOT_REACH_M = 0.6     -- 人在水裡，腳下這麼近有地就算踩得到底（公尺）
local BLOCK_SEC = 6          -- 這麼久沒有往前進，算被擋住（秒）
local STEEP_CHECK_SEC = 1.5  -- 沒往前進這麼久就先看是不是地勢太陡（秒）
local DETOUR_M = { 6, 6, 14, 14 } -- 被樹石擋住時往左右繞的距離（公尺），左右輪流

-- 往 target 的方向兩步之內，地面是不是一下子高出 CLIMB_M 以上（陡坡、崖壁）。
-- 走不過去的時候要老實講是被什麼擋住：以前一律說成「樹木草叢」
local function steep_ahead(pos, target)
	local dir = vector.direction(pos, { x = target.x, y = pos.y, z = target.z })
	for d = 1, 2 do
		local x, z = math.floor(pos.x + dir.x * d + 0.5), math.floor(pos.z + dir.z * d + 0.5)
		for y = math.floor(pos.y) + 12, math.floor(pos.y) + 1, -1 do
			local def = core.registered_nodes[core.get_node({ x = x, y = y, z = z }).name]
			-- 竹叢、貨箱、搭起來的構件是擋路的東西，不是陡坡：交給繞路處理
			-- （測試局：前面是竹叢，地勢欄寫緩坡，卻連續回報「太陡爬不上去」三十幾次）
			if def and def.walkable and not (def.groups.tree or def.groups.leaves or def.groups.bamboo
				or def.groups.crate or def.groups.buildpart) then
				if y + 0.5 - pos.y > CLIMB_M then
					return true
				end
				break
			end
		end
	end
	return false
end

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
		physical = true,
		collide_with_objects = true,
		collisionbox = { -0.3, 0.0, -0.3, 0.3, 1.7, 0.3 },
		selectionbox = SELECT_STANDING, -- 點選範圍＝整個身體（預設只有腳底半格）
		pointable = true,
		stepheight = CLIMB_M, -- 人能手腳並用爬上兩格落差（溪溝、矮坎），不然四條溪會把島切成四塊
		static_save = false, -- 角色由 actors 表管理與重生，不靠引擎存實體
		nametag = "",
		nametag_color = "#FFFFFF",
		nametag_bgcolor = "#00000066",
	},

	on_activate = function(self, staticdata)
		self.object:set_acceleration({ x = 0, y = -9.8, z = 0 })
	end,

	on_step = function(self, dtime)
		local st = self._st
		if not st then
			return
		end
		island_actors.step(st, self, dtime)
	end,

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
		held = {}, -- { {name="island_items:axe", count=1}, ... }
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
function island_actors.pose(st, lying)
	st.obj:set_properties({ selectionbox = lying and island_actors.SELECT_LYING or SELECT_STANDING })
	st.obj:set_rotation({ x = lying and -math.pi / 2 or 0, y = st.obj:get_yaw() or 0, z = 0 })
	st.lying = lying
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
			core.log("error", "[island_actors] " .. st.name .. " 的實體不見了，而且放不回去")
		end
		return nil
	end
	island_actors.lost = island_actors.lost + 1
	st.lost = (st.lost or 0) + 1
	if st.last_yaw then
		st.obj:set_yaw(st.last_yaw)
	end
	if st.act.kind == "sleep" then
		island_actors.pose(st, true)
		st.obj:set_properties({ nametag = island_actors.label(st) .. "（睡著）" })
	end
	core.log("warning", ("[island_actors] %s 的實體不見了，已在原地接回（正在做的事照舊：%s）")
		:format(st.name, st.act.kind))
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
	-- 頭上氣泡＝nametag 第二行（簡版；之後換獨立文字實體）
	st.obj:set_properties({ nametag = island_actors.label(st) .. "\n「" .. text .. "」" })
	core.after(math.max(2, #text * 0.15), function()
		if st.obj and st.obj:get_pos() then
			st.obj:set_properties({ nametag = island_actors.label(st) })
		end
	end)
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

-- 走到某點，之後接著做 then_act（可為 nil）
function island_actors.walk_to(st, target, then_act)
	local from = st.obj:get_pos()
	-- find_path 需要可走表面；先直線退路：尋路失敗就直線走
	local path = core.find_path(from, target, 48, 2, 2, "A*_noprefetch")
	st.path = path or { target }
	st.path_i = 1
	st.act = { kind = "walk", target = target }
	st.queue = then_act
end

function island_actors.chop(st, tree_base)
	local tree = island_items.collect_tree(tree_base)
	if not tree then
		st.wake = "那裡沒有能砍的樹"
		st.act = { kind = "idle" }
		return
	end
	local has_axe = island_actors.holds_group(st, "axe")
	if not has_axe then
		st.wake = "手上沒有斧頭，砍不了樹"
		st.act = { kind = "idle" }
		return
	end
	-- 揮斧總秒數 ~ 幹高（近似胸徑）；竹子快得多
	local secs = (tree.is_bamboo and 10 or (#tree.trunk * 12)) * CHOP_SEC_PER_CM
	-- 站位：樹基四鄰裡挑「腳下有地、身位是空」的格子
	local stand = vector.offset(tree.base, 1, 0, 0)
	for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local p = vector.offset(tree.base, d[1], 0, d[2])
		local here = core.get_node(p).name
		local above = core.get_node(vector.offset(p, 0, 1, 0)).name
		local below = core.get_node(vector.offset(p, 0, -1, 0)).name
		local bdef = core.registered_nodes[below]
		-- 站位要容得下一個人：腳、頭兩格都是空的
		if here == "air" and above == "air" and bdef and bdef.walkable then
			stand = p
			break
		end
	end
	island_actors.walk_to(st, stand, {
		kind = "chop", base = tree.base, left = secs, total = secs,
	})
end

function island_actors.pick_up_nearby(st)
	st.act = { kind = "pickup", left = 1.5 }
end

function island_actors.holds(st, itemname)
	for _, it in ipairs(st.held) do
		if it.name == itemname then
			return true
		end
	end
	return false
end

-- 揮擊殺傷力：手上最好的傢伙（weapon 群組值＝殺傷力；斧頭勉強能用；徒手很弱）
-- 回傳 殺傷力, 物品名（物品名給手持顯示用）
function island_actors.strike_damage(st)
	local best, best_name = 0.4, nil
	for _, it in ipairs(st.held) do
		local def = core.registered_craftitems[it.name]
		local g = def and def.groups or {}
		if (g.weapon or 0) > best then
			best, best_name = g.weapon, it.name
		elseif (g.axe or 0) > 0 and 1.2 > best then
			best, best_name = 1.2, it.name
		end
	end
	return best, best_name
end

-- 這一刻手上該亮出什麼（純視覺，由動作決定）
local function hand_item_now(st)
	local a = st.act
	if a.kind == "chop" then
		for _, it in ipairs(st.held) do
			local def = core.registered_craftitems[it.name]
			if def and def.groups and (def.groups.axe or 0) > 0 then
				return it.name
			end
		end
	elseif a.kind == "hunt" then
		local _, name = island_actors.strike_damage(st)
		return name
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

-- ------------------------------------------------------------------
-- 逐步執行
-- ------------------------------------------------------------------
function island_actors.step(st, lua, dtime)
	local a = st.act
	local obj = st.obj
	-- 不在睡就恢復站姿（睡覺時是躺平的）
	if st.lying and a.kind ~= "sleep" then
		island_actors.pose(st, false)
	end
	update_hand(st) -- 手上的東西跟著動作換
	-- 跨 mapblock 就換一批鎖住的區塊
	local pos = obj:get_pos()
	keep_loaded(st, pos)
	st.last_pos = pos -- 實體萬一被引擎收走，從這裡接回來（island_actors.body）
	st.last_yaw = obj:get_yaw()

	-- 水的物理（SPEC §4.1）：浮力、划水、憋氣與溺水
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
	if head_in then
		obj:set_acceleration({ x = 0, y = 6.0, z = 0 }) -- 浮力推回水面（本能：頭要出水）
	elseif body_in then
		obj:set_acceleration({ x = 0, y = 0, z = 0 }) -- 踩水持平：頭穩在水面上
	else
		obj:set_acceleration({ x = 0, y = -9.8, z = 0 })
	end
	if body_in then
		-- 水的阻尼：限制垂直速度，不然會在水面上下彈跳、頭反覆沒入
		local vv = obj:get_velocity()
		if vv.y > 1.2 then
			obj:set_velocity({ x = vv.x, y = 1.2, z = vv.z })
		elseif vv.y < -1.2 then
			obj:set_velocity({ x = vv.x, y = -1.2, z = vv.z })
		end
	end
	if head_in then
		st.submerged = (st.submerged or 0) + dtime
		if st.submerged > 4 and not st.breath_alerted then
			st.breath_alerted = true
			st.wake = "頭浸在水裡，喘不過氣"
			st.queue = nil
			st.act = { kind = "idle" } -- 中斷手上的事，讓大腦立刻反應
			return
		end
		if st.submerged > 40 then
			island_actors.die(st, "溺水")
			return
		end
	else
		st.submerged = 0
		st.breath_alerted = false
	end
	if a.kind == "idle" then
		obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
		return
	end

	if a.kind == "walk" then
		local pos = obj:get_pos()
		-- 走不到就放棄（不能讓任何角色永遠卡死在推牆）
		a.t = (a.t or 0) + dtime
		local dleft = vector.distance(pos, a.target)
		if not a.best or dleft < a.best - 0.3 then
			a.best = dleft
			a.t = 0
		end
		-- 大障礙交還給人（SPEC §4.3）：前面是爬不上去的陡坡崖壁就立刻停，不左右亂試
		local aim = (st.path and st.path[st.path_i]) or a.target
		if a.t > STEEP_CHECK_SEC and not st.in_water and steep_ahead(pos, aim) then
			obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
			st.queue = nil
			st.act = { kind = "idle" }
			st.wake = "前面的地勢太陡，爬不上去"
			return
		end
		if a.t > BLOCK_SEC then
			obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
			-- 走不到樹邊、但已在掄斧可及的距離：就地開砍，不用硬擠進去
			if st.queue and st.queue.kind == "chop"
				and vector.distance(pos, st.queue.base) < 2.6 then
				st.act = st.queue
				st.queue = nil
				return
			end
			-- 小障礙世界自己繞：左右輪流、越繞越遠（人在林子裡本來就會繞樹）
			a.detour = (a.detour or 0) + 1
			if DETOUR_M[a.detour] then
				local dir = vector.direction(pos, a.target)
				local side = (a.detour % 2 == 1) and 1 or -1
				local via = {
					x = pos.x - dir.z * DETOUR_M[a.detour] * side,
					y = pos.y,
					z = pos.z + dir.x * DETOUR_M[a.detour] * side,
				}
				st.path = { via, a.target }
				st.path_i = 1
				a.t = 0
				a.best = nil
				return
			end
			st.queue = nil
			st.act = { kind = "idle" }
			st.wake = st.in_water and "在水裡撲騰了半天，沒能游到那邊"
				or "被樹木草叢擋著，繞了幾次都擠不過去"
			return
		end
		local wp = st.path and st.path[st.path_i]
		if not wp then
			-- 走完這一段馬上接下一段（小腦自己接的路）：不煞車，人不會每 25 公尺頓一下
			if st.queue and st.queue.now then
				local q = st.queue
				st.queue = nil
				st.act = { kind = "idle" }
				q.done(st)
				return
			end
			obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
			st.act = st.queue or { kind = "idle" }
			st.queue = nil
			if st.act.kind == "idle" then
				st.wake = "到了"
			end
			return
		end
		local d = vector.distance({ x = pos.x, y = 0, z = pos.z }, { x = wp.x, y = 0, z = wp.z })
		if d < 0.4 then
			st.path_i = st.path_i + 1
			return
		end
		local dir = vector.direction(pos, { x = wp.x, y = pos.y, z = wp.z })
		local v = obj:get_velocity()
		local stam = st.body and island_body.stamina_factor(st.body) or 1
		local speed = (st.in_water and WALK_SPEED * 0.5 or WALK_SPEED)
			* island_speed.movemult() * stam
		-- 這一步不能跨過頭：5 倍速時一步有一公尺多，衝過頭會多走到水裡、火裡
		speed = math.min(speed, 0.5 * d / math.max(dtime, 0.01)) -- 0.5：每步的時間長短不一，留一半餘裕
		obj:set_yaw(core.dir_to_yaw(dir)) -- 面向走的方向
		obj:set_velocity({ x = dir.x * speed, y = v.y, z = dir.z * speed })
		-- 卡住偵測：貼著障礙就小跳
		if vector.length({ x = v.x, y = 0, z = v.z }) < 0.2 and math.abs(v.y) < 0.1 then
			obj:set_velocity({ x = dir.x * WALK_SPEED, y = 5.2, z = dir.z * WALK_SPEED })
		end
		return
	end

	if a.kind == "chop" then
		obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
		obj:set_yaw(core.dir_to_yaw(vector.direction(pos, a.base))) -- 面向樹
		a.left = a.left - dtime * island_speed.simmult()
			* (st.body and island_body.stamina_factor(st.body) or 1) -- 累了掄斧變慢
		-- 揮斧的可見回饋：木屑粒子
		a.ptimer = (a.ptimer or 0) - dtime
		if a.ptimer <= 0 then
			a.ptimer = 1.0
			core.add_particlespawner({
				amount = 6, time = 0.3,
				minpos = vector.offset(a.base, -0.3, 0.4, -0.3),
				maxpos = vector.offset(a.base, 0.3, 1.2, 0.3),
				minvel = { x = -1, y = 1, z = -1 }, maxvel = { x = 1, y = 2.5, z = 1 },
				minacc = { x = 0, y = -8, z = 0 }, maxacc = { x = 0, y = -8, z = 0 },
				minexptime = 0.4, maxexptime = 0.9, minsize = 1.5, maxsize = 2.5,
				texture = "island_item_branches.png",
			})
		end
		if a.left <= 0 then
			local tree = island_items.collect_tree(a.base)
			if tree then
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

	if a.kind == "hunt" then
		local tp = a.prey and a.prey:get_pos()
		if not tp then
			st.act = { kind = "idle" }
			st.wake = "獵物不見了"
			return
		end
		a.t = (a.t or 0) + dtime
		local d = vector.distance(pos, tp)
		if a.t > 90 then
			st.act = { kind = "idle" }
			st.wake = "追了半天追不上，讓牠跑了"
			return
		end
		if d > 50 then
			st.act = { kind = "idle" }
			st.wake = "獵物跑遠了，追丟了"
			return
		end
		local dirh = vector.direction(pos, { x = tp.x, y = pos.y, z = tp.z })
		obj:set_yaw(core.dir_to_yaw(dirh))
		if d < 1.9 then
			obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
			a.cool = (a.cool or 0) - dtime
			if a.cool <= 0 then
				a.cool = 1.2
				local dead, zh = island_animals.hurt(a.prey, island_actors.strike_damage(st))
				if dead then
					island_actors.log_event(st, "獵倒了一隻" .. (zh or "動物"))
					st.wake = (zh or "獵物") .. "倒下了，東西散落在地上"
					st.act = { kind = "idle" }
					return
				end
			end
		else
			-- 追獵用跑的（約步行的 1.5 倍）；體力差跑不快
			local stam = st.body and island_body.stamina_factor(st.body) or 1
			local spd = WALK_SPEED * 1.5 * island_speed.movemult() * stam
			local v = obj:get_velocity()
			obj:set_velocity({ x = dirh.x * spd, y = v.y, z = dirh.z * spd })
			if vector.length({ x = v.x, y = 0, z = v.z }) < 0.2 and math.abs(v.y) < 0.1 then
				obj:set_velocity({ x = dirh.x * spd, y = 5.2, z = dirh.z * spd })
			end
		end
		return
	end

	if a.kind == "busy" then
		obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
		a.left = a.left - dtime * (a.thinking and 1 or island_speed.simmult()) -- 思考等的是真實網路，不能加速
		if a.left <= 0 then
			st.act = { kind = "idle" }
			if a.done then
				a.done(st)
			elseif a.done_wake then
				st.wake = a.done_wake
			end
		end
		return
	end

	-- 一格一格做的活（整地、播種、收割、撒網）：每做完一格世界就變一點，
	-- 中途被打斷，做完的部分留在世界裡（SPEC §4.3「動作可以中途放棄」）
	if a.kind == "work" then
		obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
		local tp = a.todo[a.i]
		if not tp then
			st.act = { kind = "idle" }
			st.wake = a.finish(st, a)
			return
		end
		if tp.x then
			obj:set_yaw(core.dir_to_yaw(vector.direction(pos, { x = tp.x, y = pos.y, z = tp.z })))
		end
		a.left = a.left - dtime * island_speed.simmult()
			* (st.body and island_body.stamina_factor(st.body) or 1)
		if a.left <= 0 then
			a.each(st, tp, a)
			a.i = a.i + 1
			a.left = a.per
		end
		return
	end

	if a.kind == "drinkarrive" then
		island_actors.do_drink(st)
		return
	end

	if a.kind == "sleep" then
		obj:set_velocity({ x = 0, y = obj:get_velocity().y, z = 0 })
		return
	end

	if a.kind == "pickup" then
		a.left = a.left - dtime * island_speed.simmult()
		if a.left <= 0 then
			-- a.want＝只拿這一種（nil＝伸手構得到的都拿）；a.n＝最多幾個。
			-- 拿得動多少算多少，其餘留在原地（SPEC §3.5.1 負重）
			local pos = obj:get_pos()
			local got, taken, left_behind = {}, 0, false
			-- 從貨箱拿（a.crate＝箱子的位置）：一樣拿得動多少算多少
			if a.crate and island_crate.is_crate(a.crate) then
				for _, it in ipairs(island_crate.contents(a.crate)) do
					if it.name == a.want then
						local take = math.min(it.count, island_actors.fits(st, it.name), a.n or it.count)
						left_behind = take < (a.n or it.count) and take < it.count
						take = island_crate.take(a.crate, it.name, take)
						if take > 0 then
							island_actors.add_raw(st, it.name, take)
							got[1] = it.name .. " " .. take
						end
					end
				end
			end
			for _, o in ipairs(a.crate and {} or core.get_objects_inside_radius(pos, 2.2)) do
				local le = o:get_luaentity()
				if le and le.name == "__builtin:item" and le.itemstring and le.itemstring ~= "" then
					local iname = le.itemstring:match("^(%S+)")
					local cnt = tonumber(le.itemstring:match("%s(%d+)$")) or 1
					if (not a.want or iname == a.want) and (not a.n or taken < a.n) then
						local take = math.min(cnt, island_actors.fits(st, iname), a.n and (a.n - taken) or cnt)
						if take < cnt and not (a.n and taken + take >= a.n) then
							left_behind = true
						end
						if take > 0 then
							island_actors.add_raw(st, iname, take)
							taken = taken + take
							got[#got + 1] = iname .. " " .. take
							if take >= cnt then
								o:remove()
							else
								le:set_item(iname .. " " .. (cnt - take))
							end
						end
					end
				end
			end
			if #got > 0 then
				log_event(st, "撿起：" .. table.concat(got, "、"))
				local gname, gn = (got[1] or ""):match("^(%S+) (%d+)$")
				st.wake = a.crate and (left_behind and "從貨箱拿了拿得動的份量"
						or ("從貨箱拿了%s %s 個"):format(island_actors.item_zh(gname or a.want), gn or "?"))
					or left_behind and "拿了拿得動的份量，其餘的還在地上" or "撿起了地上的東西"
			elseif left_behind then
				st.wake = "身上的東西已經重得拿不動了"
			elseif a.crate then
				st.wake = "貨箱裡沒有那樣東西了"
			else
				st.wake = "地上沒撿到什麼"
			end
			st.act = { kind = "idle" }
		end
		return
	end
end

island_actors.say = say_bubble

-- ------------------------------------------------------------------
-- L3b 伺服端自測：在東岸沙灘放一個測試角色，走向最近的樹、砍倒、撿拾。
-- 用 /actortest 觸發（也可在 Ken 不在時由 core.after 自跑）。
-- ------------------------------------------------------------------
local function run_selftest(origin)
	local st = island_actors.spawn("測試甲", origin, "blue")
	if not st then
		return "spawn 失敗"
	end
	st.held = { { name = "island_items:axe", count = 1 } }
	-- 找最近的樹幹基部
	local trees = core.find_nodes_in_area(
		vector.offset(origin, -25, -8, -25), vector.offset(origin, 25, 8, 25),
		{ "island_nodes:tree", "island_nodes:bamboo" })
	if #trees == 0 then
		return "附近沒有樹"
	end
	table.sort(trees, function(p, q)
		return vector.distance(origin, p) < vector.distance(origin, q)
	end)
	island_actors.chop(st, trees[1])
	-- 樹倒之後自動去撿（自測專用的小排程，非角色行為）
	local function poll()
		if st.wake == "樹倒了，東西散落在地上" then
			st.wake = ""
			island_actors.walk_to(st, trees[1], { kind = "pickup", left = 1.5 })
		elseif st.wake == "撿起了地上的東西" then
			log_event(st, "自測完成；手上：" .. core.write_json(st.held))
			return
		end
		core.after(1, poll)
	end
	core.after(1, poll)
	return "自測開始：目標樹在 " .. core.pos_to_string(trees[1])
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
	core.emerge_area(vector.offset(origin, -32, -40, -32), vector.offset(origin, 32, 40, 32),
		function(bpos, action, remaining)
			if remaining == 0 then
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
			end
		end)
end)

dofile(core.get_modpath("island_actors") .. "/actions.lua")
dofile(core.get_modpath("island_actors") .. "/gather.lua")
dofile(core.get_modpath("island_actors") .. "/perceive.lua")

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
	sight = true, called = true,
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
		core.emerge_area(vector.offset(rec.pos, -24, -24, -24), vector.offset(rec.pos, 24, 24, 24),
			function(_, _, remaining)
				if remaining ~= 0 then
					return
				end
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
