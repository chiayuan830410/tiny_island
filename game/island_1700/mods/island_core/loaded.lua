-- 不靠玩家而活的東西（角色、動物）：鎖住身邊 3×3×3 個 mapblock（SPEC §7）。
-- 只鎖腳下那一塊不夠：隔壁沒載入的區塊對引擎來說是一堵牆（走不過去），讀出來是 ignore；
-- 一跨出去腳下就是沒鎖的區塊。
--
-- 引擎什麼時候把實體收走（Luanti 5.18.1 serverenvironment.cpp deactivateFarObjects、lua_api.md）：
-- static_save=false 的實體只在「腳下的區塊不在記憶體」時被刪，跟區塊是不是 active 無關。
-- 區塊閒置滿 29 秒就卸載（每 2.95 秒檢查一次），只有 active 名單裡的區塊不會閒置；
-- 而 forceload 要等引擎下一輪整理（每 2 秒）才進 active 名單。中間這段空窗，鎖了的區塊
-- 照樣可能閒置期滿被卸掉，站在上面的實體下一輪整理就被刪。所以鎖完之後要盯到全部 active 為止。
-- holder 是任何一張表（角色狀態、動物的 luaentity），鎖了哪些記在它身上。

local BLOCK_M = 16          -- 一個 mapblock 的邊長（公尺）
local REFILL_EVERY_US = 1e6 -- 身邊（不是腳下）被卸掉的區塊多久補讀一次（微秒）

local function block_of(pos)
	return vector.apply(vector.divide(pos, BLOCK_M), math.floor)
end

local function corner(b)
	return vector.multiply(b, BLOCK_M)
end

-- 把鎖住的那一圈裡已經生成過的地形同步讀進記憶體（還沒生成的不會因此生成）
local function load_ring(blk)
	core.load_area(corner(vector.offset(blk, -1, -1, -1)),
		vector.add(corner(vector.offset(blk, 1, 1, 1)), BLOCK_M - 1))
end

-- 鎖定還沒全部生效：腳下的區塊被卸掉就當場讀回來（重新起算閒置時間，撐得到鎖定生效），
-- 身邊其餘被卸掉的每 REFILL_EVERY_US 補讀一次（還沒生成的區塊每次都要查磁碟，不能每一步查）
local function settle(holder)
	local all_active, missing = true, false
	for _, b in pairs(holder.fl_set) do
		local p = corner(b)
		if not core.compare_block_status(p, "active") then
			all_active = false
			if not core.compare_block_status(p, "loaded") then
				if vector.equals(b, holder.fl_block) then
					core.load_area(p)
				else
					missing = true
				end
			end
		end
	end
	if all_active then
		holder.fl_settling = nil
	elseif missing then
		local now = core.get_us_time()
		if now - (holder.fl_refill_at or 0) >= REFILL_EVERY_US then
			holder.fl_refill_at = now
			load_ring(holder.fl_block)
		end
	end
end

-- 每一步都叫（角色與動物的 on_step）：跨了區塊就換一圈鎖，還沒生效就盯著
function island_core.keep_loaded(holder, pos)
	local blk = block_of(pos)
	if holder.fl_block and vector.equals(blk, holder.fl_block) then
		if holder.fl_settling then
			settle(holder)
		end
		return
	end
	local want = {}
	for dx = -1, 1 do
		for dy = -1, 1 do
			for dz = -1, 1 do
				local b = vector.offset(blk, dx, dy, dz)
				want[core.hash_node_position(b)] = b
			end
		end
	end
	-- 鎖定要等引擎下一輪才生效，而且是排隊載入；已經生成過的地形現在就同步讀進來，
	-- 不讓「剛走到的地方讀出來是空的」取決於佇列塞不塞（還沒生成的仍要等引擎生成）
	load_ring(blk)
	local have = holder.fl_set or {}
	for h, b in pairs(want) do
		if not have[h] and not core.forceload_block(corner(b), true) then
			-- 鎖不住＝會卡在看不見的牆裡或無聲消失，一定要讓人知道
			core.log("error", "[island_core] 區塊鎖定失敗，請調高 max_forceloaded_blocks")
		end
	end
	for h, b in pairs(have) do
		if not want[h] then
			core.forceload_free_block(corner(b), true)
		end
	end
	holder.fl_set = want
	holder.fl_block = blk
	holder.fl_settling = true
end

function island_core.release_loaded(holder)
	for _, b in pairs(holder.fl_set or {}) do
		core.forceload_free_block(corner(b), true)
	end
	holder.fl_set = {}
	holder.fl_block = nil
	holder.fl_settling = nil
end
