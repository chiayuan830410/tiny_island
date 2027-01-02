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
-- 檔尾另有 island_core.emerge：等一塊地生成完、讀進記憶體再做事。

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

-- ------------------------------------------------------------------
-- 有實體站在還沒啟用的區塊上時，不讓引擎卸載任何區塊（SPEC §7「世界怎麼擋」第 3 點）
-- ------------------------------------------------------------------
-- 上面 settle 擋不到的那一種：引擎一步裡的順序是「整理 active 名單、刪實體 → 跑 Lua → 卸載閒置期滿的區塊」
-- （Luanti 5.18.1 server.cpp AsyncRunStep、serverenvironment.cpp step）。腳下的區塊在這一步的最後被卸掉、
-- 下一步一開頭剛好輪到整理，實體就在 Lua 有機會把區塊讀回來之前被刪了。一步拖得越長（機器忙）越容易連著發生。
-- Lua 沒辦法讓引擎「當場啟用」一個區塊，也沒辦法把閒置時間歸零；管得到的只有「多久算閒置」這個設定
-- （引擎每次要卸載之前都重讀）。所以每一步的最後看一次：有實體站在還沒啟用的區塊上，就把它調到等於不卸載；
-- 下一輪整理把那個區塊排進 active（鎖著、又還在記憶體，一定排得進去），之後沒有人暴露了才調回來。
local UNLOAD_KEY = "server_unload_unused_data_timeout" -- 引擎設定：區塊閒置幾秒就卸載
local UNLOAD_NEVER_S = 1e9                             -- 暴露期間用的秒數（等於不卸載）
-- 設定檔裡寫的（沒寫＝nil；get 沒寫也會回引擎的預設值，所以先用 has 分清楚）
local unload_conf = core.settings:has(UNLOAD_KEY) and core.settings:get(UNLOAD_KEY) or nil
local unload_s = tonumber(core.settings:get(UNLOAD_KEY)) or 29 -- 平常的秒數（引擎預設 29）
local unload_boot_s = unload_s -- 開機時的秒數（自動測試改過之後改回這個）
local unload_held = false -- 現在是不是調成不卸載
local HELD_WARN_S = 60    -- 連續不卸載這麼久就記一筆警告（真實秒）；正常一次不到 2 秒
local held_since          -- 從什麼時候開始連續不卸載（真實秒；沒有＝nil）
local watched = {}        -- holder → true：鎖著區塊、身上帶著實體（holder.fl_obj）的每一個

local function set_unload(held)
	if held ~= unload_held then
		unload_held = held
		core.settings:set(UNLOAD_KEY, tostring(held and UNLOAD_NEVER_S or unload_s))
	end
end

-- 只給自動測試用：把「平常閒置幾秒就卸載」改掉（不給＝改回開機時的設定），用來把「剛好閒置期滿」排成必然
function island_core.idle_unload_s(s)
	unload_s = s or unload_boot_s
	if not unload_held then
		core.settings:set(UNLOAD_KEY, tostring(unload_s))
	end
end

-- 每一步最後（所有 mod 的 globalstep 都跑完、人和動物都走完之後）看一次每個實體現在站的區塊。
-- 用實體現在的位置、不用 keep_loaded 上次拿到的：這一步裡牠可能已經走出鎖住的那一圈
-- （keep_loaded 在一步的開頭叫；逃跑的鹿、被牛車帶著的牛一步可以走好幾個區塊）
local function guard_unload()
	local exposed
	for holder in pairs(watched) do
		local pos = holder.fl_obj:get_pos()
		if not pos then
			watched[holder] = nil -- 實體沒了（死了、被拿掉）：不用再看
		elseif not core.compare_block_status(pos, "active") then
			exposed = pos
			-- 牠走到鎖住的那一圈外面了：現在就換一圈鎖，下一輪整理才排得進 active
			island_core.keep_loaded(holder, pos)
			core.load_area(pos) -- 已經不在記憶體（被搬到沒載入的地方）就讀回來；在的話這一行不做事
		end
	end
	set_unload(exposed ~= nil)
	-- 一直有實體暴露＝那一塊一直排不進 active（鎖不住、讀不回來）：記憶體只進不出，一定要讓人知道
	local now = core.get_us_time() / 1e6
	held_since = exposed and (held_since or now) or nil
	if held_since and now - held_since >= HELD_WARN_S then
		core.log("warning", ("[island_core] 已經連續 %d 秒沒讓引擎卸載區塊：一直有實體站在還沒啟用的區塊上（例如 %s）")
			:format(HELD_WARN_S, core.pos_to_string(exposed, 0)))
		held_since = now
	end
end
-- 排在所有 mod 載入之後才登記，才會是每一步最後一個跑的 globalstep
core.register_on_mods_loaded(function()
	core.register_globalstep(guard_unload)
end)
-- 引擎正常關機時會把改過的設定寫回設定檔：調過的值不能留到下一次開機，設定檔原本怎樣就還原成怎樣
core.register_on_shutdown(function()
	if unload_conf then
		core.settings:set(UNLOAD_KEY, unload_conf)
	else
		core.settings:remove(UNLOAD_KEY)
	end
end)

-- 每一步都叫（角色與動物的每一步）：跨了區塊就換一圈鎖，還沒生效就盯著。
-- obj＝站在這裡的實體（有的話）：給了就列入「每一步最後看牠站的區塊啟用了沒」（上面 guard_unload）
function island_core.keep_loaded(holder, pos, obj)
	if obj then
		holder.fl_obj = obj
		watched[holder] = true
	end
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
	holder.fl_obj = nil
	watched[holder] = nil
end

-- ------------------------------------------------------------------
-- 讀一格；那一塊不在記憶體就先同步讀回來再讀（SPEC §7「讀不到不是空的」）
-- ------------------------------------------------------------------
-- 沒載入的地方引擎回的是 ignore：它不是實心、不是水、沒有任何群組，直接拿去判斷就等於「那裡什麼都沒有」——
-- 頭上的屋頂變成沒有屋頂、崖下的地面變成沒有地面。要讀的位置離人不一定在鎖住的那一圈裡時用這個：
-- 生成過的地一定讀得到；回 nil＝那一塊還沒生成過（真的沒有資料），由呼叫的地方決定怎麼辦，不能當成空的
function island_core.node_at(p)
	local n = core.get_node_or_nil(p)
	if not n then
		core.load_area(p)
		n = core.get_node_or_nil(p)
	end
	return n
end

-- ------------------------------------------------------------------
-- 等一塊地生成完、讀進記憶體，再做事（SPEC §7「等地形生成完再讀」）
-- ------------------------------------------------------------------
-- core.emerge_area 回報「剩 0 塊」不代表那塊地現在讀得到（Luanti 5.18.1 emerge.cpp、map.cpp）：
-- 1. 它是一塊一塊回報的。先回報「已在記憶體」的區塊不會因此重新起算閒置時間，
--    其餘的還在排隊或生成時，它照樣閒置期滿被卸掉——全部回報完的那一刻，先回報的已經不在了。
-- 2. 別的要求正在生成同一個生成單位（5×5×5 個區塊）時，這邊的區塊被回報成「取消」，
--    一樣算進「剩 0 塊」，可是那一塊還是空的（讀出來是 ignore）。
-- 所以：被取消的區塊再要一次，到全部真的到手為止；然後在叫 fn 的同一步把整塊地同步讀回記憶體。
-- fn 裡讀到的就是真的地形；要讀就在 fn 裡讀，不要留到之後（之後區塊照樣會閒置被卸）。
local EMERGE_RETRY_S = 0.1   -- 再要一次還是被取消（別人還在生成）時，隔多久再要（秒）
local EMERGE_RETRY_MAX = 100 -- 最多再要幾次；還是不行就記錯誤、照樣叫 fn

function island_core.emerge(minp, maxp, fn)
	local tries = 0
	local request
	-- 一批要求全部回報完：failed 是這一批裡被取消或生成失敗的區塊
	local function finished(failed)
		if #failed > 0 and tries < EMERGE_RETRY_MAX then
			tries = tries + 1
			-- 第一次馬上再要（多半是同一個要求裡別的線程剛生成完）；之後才隔一下。
			-- 一律排到伺服器自己的步裡去要，不在生成線程的回報裡直接要
			core.after(tries == 1 and 0 or EMERGE_RETRY_S, request, failed)
			return
		end
		if #failed > 0 then
			core.log("error", ("[island_core] 地形要不到：%s～%s 有 %d 個區塊一直被取消或生成失敗")
				:format(core.pos_to_string(minp), core.pos_to_string(maxp), #failed))
		end
		core.load_area(minp, maxp)
		fn()
	end
	-- blocks＝只要這幾個區塊（區塊座標）；不給＝整塊地
	request = function(blocks)
		local failed, pending = {}, blocks and #blocks or 1
		local function report(bp, action, remaining)
			if action == core.EMERGE_CANCELLED or action == core.EMERGE_ERRORED then
				failed[#failed + 1] = bp
			end
			if remaining == 0 then
				pending = pending - 1
				if pending == 0 then
					finished(failed)
				end
			end
		end
		if not blocks then
			return core.emerge_area(minp, maxp, report)
		end
		for _, bp in ipairs(blocks) do
			core.emerge_area(corner(bp), corner(bp), report)
		end
	end
	request()
end
