-- 人與動物的移動（SPEC §5「移動的做法」）：不靠引擎的速度與碰撞，自己一格一格往前挪。
-- 為什麼：世界只有一個時鐘，1 倍速時人一個真實秒要走 187 公尺、伺服器一步就是十幾公尺；
-- 把這種速度交給引擎的碰撞，人會穿牆、卡進地裡、衝過目的地掉進水裡。
-- 這裡每往前半公尺就看一次要踏進去的那一柱站不站得住，任何倍速走的都是同一條路。

island_move = {}

local SUBSTEP_M = 0.5 -- 每次往前挪多遠就檢查一次（公尺）；比一格小，不會跳過任何一柱
local MAX_DROP = 64   -- 往下找地面最多找幾格；再深就當成沒有底

local P = { x = 0, y = 0, z = 0 } -- 重複用同一張表查節點（走路是最熱的迴圈）
local function def_at(x, y, z)
	P.x, P.y, P.z = x, y, z
	local name = core.get_node(P).name
	if name == "ignore" then
		return nil -- 還沒載入
	end
	return core.registered_nodes[name] or core.registered_nodes["air"]
end

local function is_liquid(def)
	return def.liquidtype ~= nil and def.liquidtype ~= "none"
end

-- 這一格實心的東西頂面有多高（竹籬的碰撞箱比一格高，跨不跨得過要看它）。
-- 跟引擎同一條規矩：沒寫 collision_box 的 nodebox，碰撞就是 node_box——
-- 不照這條，兩格高的竹門、木門（node_box 高到 1.5）會被當成一格高，關著的門牲口一跨就出去了
local function top_of(def, y)
	local cb = def.collision_box or (def.drawtype == "nodebox" and def.node_box)
	if cb and cb.type == "fixed" and cb.fixed then
		local f = cb.fixed
		if type(f[1]) == "table" then
			local top = -0.5
			for _, b in ipairs(f) do
				top = math.max(top, b[5])
			end
			return y + top
		end
		return y + f[5]
	end
	return y + 0.5
end

-- 擋路的是「東西」（樹、竹、灌叢、貨箱、搭起來的構件）還是地形：回報要講對是被什麼擋住
local function blocker_kind(def)
	local g = def.groups or {}
	if g.tree or g.leaves or g.bamboo or g.bush or g.crate or g.cart or g.buildpart then
		return "obstacle"
	end
	return "steep"
end

-- 撐不撐得住身體（SPEC §5「移動的做法」）：實心、而且不是樹葉。
-- 樹葉照樣擋路（body_free 看的是實心），可是踩不上去、也接不住落下來的身體——
-- 當成站得住的面，腳比樹下的地面高一格的人（貨箱頂、坡的上側）會從樹冠的角一層一層踩上樹頂，下不來
local function holds(def)
	return def.walkable and not (def.groups and (def.groups.leaves or 0) > 0)
end

-- 腳在 fy、身高 height 的身體，在 (x,z) 這一柱有沒有被實心的東西佔住。
-- 回傳 true＝空的；false, 擋住的節點定義；nil＝沒載入
local function body_free(x, z, fy, height)
	for y = math.floor(fy + 0.51), math.floor(fy + height + 0.49) do
		local def = def_at(x, y, z)
		if not def then
			return nil
		end
		if def.walkable then
			return false, def
		end
	end
	return true
end

-- 從腳高 fy 踏進 (x,z) 這一柱，會站在多高。
-- opts：climb＝跨得上去的落差（公尺）、height＝身高（公尺）、float＝浮在水裡時腳在水面下多深（公尺）、
--       wade＝水最深到多少還過得去（公尺；沒寫＝不限，會浮著游過去。牛車不會浮，SPEC §3.5.4）
-- 回傳 腳的高度, 腳下踩的節點定義（浮著＝nil）, 水深（公尺，水面到腳底；沒踩水＝0）, 是不是浮著；
-- 走不進去回傳 nil, 原因（"steep" 地勢太陡／"obstacle" 被東西擋住／"deep" 水比 wade 深／"unloaded" 那裡還沒載入）
function island_move.stand(x, z, fy, opts)
	x, z = math.floor(x + 0.5), math.floor(z + 0.5)
	local free, blocker = body_free(x, z, fy, opts.height)
	if free == nil then
		return nil, "unloaded"
	end
	if free then
		-- 身位是空的：走進去，腳下沒東西就落到底；底下是水就浮著（或踩著水底站著）
		local a = math.floor(fy + 0.51)
		local surf
		local here = def_at(x, a, z)
		if is_liquid(here) then
			surf = a
			for y = a + 1, a + MAX_DROP do
				local d = def_at(x, y, z)
				if not d then
					return nil, "unloaded"
				end
				if not is_liquid(d) then
					break
				end
				surf = y
			end
		end
		local foot, ground, bottom
		for y = a - 1, a - MAX_DROP, -1 do
			local d = def_at(x, y, z)
			if not d then
				return nil, "unloaded"
			end
			if holds(d) then
				foot, ground = top_of(d, y), d
				bottom = foot
				break
			end
			if not surf and is_liquid(d) then
				surf = y
			end
		end
		local floating = false
		if surf then
			if opts.wade and (not bottom or surf + 0.5 - bottom > opts.wade + 0.01) then
				return nil, "deep"
			end
			local afloat = surf + 0.5 - opts.float
			if not foot or afloat > foot then
				foot, ground, floating = afloat, nil, true
			end
		end
		if not foot then
			return nil, "steep" -- 底下深不見底
		end
		if foot - fy > opts.climb + 0.01 then
			return nil, "steep"
		end
		return foot, ground, surf and math.max(0, surf + 0.5 - foot) or 0, floating
	end
	-- 身位被佔住：找一個跨得上去、撐得住、上面容得下身體的頂面
	local kind = blocker_kind(blocker)
	for y = math.floor(fy + 0.51), math.floor(fy + opts.climb + 0.5) do
		local d = def_at(x, y, z)
		if not d then
			return nil, "unloaded"
		end
		if holds(d) then
			local top = top_of(d, y)
			if top - fy > opts.climb + 0.01 then
				break
			end
			if top > fy and body_free(x, z, top, opts.height) then
				return top, d, 0, false
			end
		end
	end
	return nil, kind
end

-- 梯子（SPEC §4.5 竹梯）：站的這一柱從腳邊往上連著接了幾架梯子（ladder 群組），跨得上去的落差就多幾格。
-- 只有 opts.ladder 的會爬（人）；牲口不會
local LADDER_MAX = 8 -- 最多算幾架（格）：再高的梯子不模擬
local function ladder_rise(x, z, fy)
	local y0, n = math.floor(fy + 0.51), 0
	for y = y0, y0 + LADDER_MAX - 1 do
		local def = def_at(x, y, z)
		if not (def and def.groups and (def.groups.ladder or 0) > 0) then
			break
		end
		n = n + 1
	end
	return n
end

-- 腳踩在 fy 的人，腳那一格是不是一堆燒著的火（fire 群組：營火、燒著的灶…；看資料不看名字）。
-- 延燒的火焰（flame 群組）不算：要不要穿過火線是人自己的事（SPEC §4.1 燒傷）
local function in_fire(x, z, fy)
	local def = def_at(x, math.floor(fy + 0.51), z)
	return def ~= nil and def.groups ~= nil and (def.groups.fire or 0) > 0
end

-- 從 pos 朝 (tx,tz) 沿地面走。
-- 沒給 pace：最多走 budget 公尺（動物：速度是物種表的一個數，呼叫的人自己乘好）。
-- 有給 pace：最多走 budget 秒，每踏進一柱問一次 pace(腳下的節點定義, 水深, 是不是浮著, 升高幾公尺, 水平走了幾公尺)
--   → 在這一柱上走多快（公尺／秒）。人的速度看坡度、地表、水深（SPEC §3.1），一段路上每一柱都不一樣。
-- 回傳 新位置, 實際走了幾公尺, 狀態, 用掉多少 budget, 最大的一步往上, 最大的一步往下：
--   "arrived" 到了；nil 這次的 budget 用完了還沒到；"steep"／"obstacle"／"deep"／"unloaded" 停在擋住的那一柱前面
-- opts.skirt_fire＝不踩進、不踩上一堆燒著的火（人）：那一柱當成被東西擋住（"obstacle"），走路的人照繞樹的辦法繞開
-- opts.wide＝要兩格寬的路才過得去（牛車比人寬）：要踏進去的那一柱，左邊或右邊至少有一柱也站得進去
--   最大的一步（公尺）：這一段路上，跨進下一柱時腳的高度一次變了多少（端著水的人爬高、落下會灑，SPEC §3.5.1）
function island_move.advance(pos, tx, tz, budget, opts, pace)
	local x, y, z = pos.x, pos.y, pos.z
	local cx, cz = math.floor(x + 0.5), math.floor(z + 0.5)
	local moved, used, status = 0, 0, nil
	local up, down = 0, 0
	local cost = 1 -- 每走一公尺用掉多少 budget（沒給 pace＝1，budget 就是公尺）
	local run = 0  -- 上次換柱之後水平走了幾公尺
	if pace then
		local fy, ground, depth, floating = island_move.stand(cx, cz, y, opts)
		if not fy and ground == "unloaded" then
			return { x = x, y = y, z = z }, 0, "unloaded", 0, 0, 0 -- 腳下這一柱還沒載入
		end
		-- 腳下這一柱站不住（人被放下來的東西卡住）：照一般的硬地算，讓他走得出去
		if not fy then
			ground, depth, floating = nil, 0, false
		end
		cost = 1 / pace(ground, depth, floating, 0, 0)
	end
	while true do
		local dx, dz = tx - x, tz - z
		local left = math.sqrt(dx * dx + dz * dz)
		if left < 1e-3 then
			status = "arrived"
			break
		end
		local s = math.min(SUBSTEP_M, left, (budget - used) / cost)
		if s <= 1e-6 then
			break
		end
		local nx, nz = x + dx / left * s, z + dz / left * s
		local ncx, ncz = math.floor(nx + 0.5), math.floor(nz + 0.5)
		if ncx ~= cx or ncz ~= cz then
			-- 斜著跨過兩柱的交角：兩邊都是牆就鑽不過去（牆角不是縫）
			if ncx ~= cx and ncz ~= cz
				and not island_move.stand(ncx, cz, y, opts) and not island_move.stand(cx, ncz, y, opts) then
				status = "obstacle"
				break
			end
			-- 站在梯子那一格：接了幾架就多跨得上幾格（其餘的身體資料照舊）
			local step = opts
			local rise = opts.ladder and ladder_rise(cx, cz, y) or 0
			if rise > 0 then
				step = setmetatable({ climb = opts.climb + rise }, { __index = opts })
			end
			local ny, why, depth, floating = island_move.stand(ncx, ncz, y, step)
			if not ny then
				status = why
				break
			end
			if opts.skirt_fire and in_fire(ncx, ncz, ny) then
				status = "obstacle"
				break
			end
			if opts.wide then
				-- 走的方向的左右兩柱（方向取整到格子）
				local sx, sz = math.floor(-dz / left + 0.5), math.floor(dx / left + 0.5)
				if not island_move.stand(ncx + sx, ncz + sz, ny, opts)
					and not island_move.stand(ncx - sx, ncz - sz, ny, opts) then
					status = "obstacle"
					break
				end
			end
			up, down = math.max(up, ny - y), math.max(down, y - ny)
			if pace then
				cost = 1 / pace(why, depth, floating, ny - y, run + s)
				run = -s
			end
			y, cx, cz = ny, ncx, ncz
		end
		x, z, moved, used, run = nx, nz, moved + s, used + s * cost, run + s
	end
	return { x = x, y = y, z = z }, moved, status, used, up, down
end
