-- 不靠玩家而活的東西（角色、動物）：鎖住身邊 3×3×3 個 mapblock。
-- 只鎖腳下那一塊不夠：
--   1. 隔壁沒載入的區塊對引擎來說是一堵牆（走不過去），讀出來是 ignore。
--   2. 引擎每 2 秒才把新鎖的區塊算進「啟用中」；實體一跨進還沒啟用的區塊就會被引擎收掉
--     （實測：只鎖一塊時，在 y=0 上下浮動的魚群和走動的鹿會無聲消失）。
--     鎖一圈，跨過去的那一塊早就啟用了。
-- holder 是任何一張表（角色狀態、動物的 luaentity），鎖了哪些記在它身上。

local function block_of(pos)
	return vector.apply(vector.divide(pos, 16), math.floor)
end

function island_core.keep_loaded(holder, pos)
	local blk = block_of(pos)
	if holder.fl_block and vector.equals(blk, holder.fl_block) then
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
	local have = holder.fl_set or {}
	for h, b in pairs(want) do
		if not have[h] and not core.forceload_block(vector.multiply(b, 16), true) then
			-- 鎖不住＝會卡在看不見的牆裡或無聲消失，一定要讓人知道
			core.log("error", "[island_core] 區塊鎖定失敗，請調高 max_forceloaded_blocks")
		end
	end
	for h, b in pairs(have) do
		if not want[h] then
			core.forceload_free_block(vector.multiply(b, 16), true)
		end
	end
	holder.fl_set = want
	holder.fl_block = blk
end

function island_core.release_loaded(holder)
	for _, b in pairs(holder.fl_set or {}) do
		core.forceload_free_block(vector.multiply(b, 16), true)
	end
	holder.fl_set = {}
	holder.fl_block = nil
end
