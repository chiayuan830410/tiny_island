-- 世界唯一的時鐘（SPEC §5）：全世界只有這一個「現在是第幾天、幾點」的來源，
-- 也只有這一個「一個真實秒等於幾個模擬秒」的比例（island_clock.scale()）。
-- 身體、動作耗時、走路、動物、作物、天氣、火，全部用它推進；沒有第二個時鐘。
-- 為什麼不用引擎的 get_day_count：引擎的日夜只是畫面上的天色；世界的時間由這裡
-- 自己存檔、自己推進，季節必須跟著這個時鐘走。

island_clock = {}

-- 單位：模擬秒／真實秒（1 倍速時）。與 time_speed=72 一致（1 倍速＝一天 20 分鐘）
island_clock.RATE = tonumber(core.settings:get("island_sim_rate")) or 72
-- 登島日（一年中的第幾天，1＝1月1日）。4 月中、雨季前夕；
-- 史實渡台避開冬季東北季風【假設，SPEC §8.3】
island_clock.LANDING_DOY = tonumber(core.settings:get("island_landing_doy")) or 100

-- ------------------------------------------------------------------
-- 倍速（SPEC §5，觀察者用 /speed 調）。檔位是資料：key＝/speed 後面打的字、mult＝倍率。
-- 1 倍＝一天 20 分鐘真實時間。慢速檔是給人看清楚、也讓模型來得及反應的：
-- 模型想一次約 5 個真實秒，1 倍時等於模擬世界過了 6 分鐘，1/20 倍時是 18 秒。
-- 最快就是 5 倍（2027-01-01 Ken 定，拿掉 10、20）：思考是真實網路時間加速不了，
-- 再快的話人等於一直站著想、世界卻飛快過去，來不及反應就死（陳石 20 倍速脫水事件）。
-- ------------------------------------------------------------------
island_speed = { mult = 1, paused = nil }
island_speed.TIERS = { -- 由慢到快排；最後一檔就是最快（/speed 的說明照這個講）
	{ key = "1/20", mult = 1 / 20 },
	{ key = "1/10", mult = 1 / 10 },
	{ key = "1/5", mult = 1 / 5 },
	{ key = "1", mult = 1 },
	{ key = "2", mult = 2 },
	{ key = "5", mult = 5 },
}
-- 每局開機用哪一檔（2027-01-01 Ken 定：1 倍）
island_speed.DEFAULT_TIER = "1"

function island_speed.tier(key)
	for _, t in ipairs(island_speed.TIERS) do
		if t.key == key then
			return t
		end
	end
end

-- 表上跟 mult 最接近的一檔
function island_speed.nearest(mult)
	local best
	for _, t in ipairs(island_speed.TIERS) do
		if not best or math.abs(t.mult - mult) < math.abs(best.mult - mult) then
			best = t
		end
	end
	return best
end

-- 目前倍率的寫法（「1/20」「5」）：給觀察者看
function island_speed.label()
	for _, t in ipairs(island_speed.TIERS) do
		if math.abs(t.mult - island_speed.mult) < 1e-9 then
			return t.key
		end
	end
	return tostring(island_speed.mult)
end

local function apply_time_speed()
	core.settings:set("time_speed", tostring(island_speed.paused and 0 or island_clock.RATE * island_speed.mult))
end

-- 世界的倍率只能是表上的一檔（SPEC §5）：表外的（例如從舊資料讀回已經拿掉的 10、20）
-- 落到最接近的一檔並記一行，不讓世界跑在沒人想過的倍率上
function island_speed.set(n)
	local t = island_speed.nearest(n)
	if math.abs(t.mult - n) > 1e-9 then
		core.log("warning", ("[island_speed] 倍率 %s 不在檔位表上，改用最接近的 %s 倍"):format(tostring(n), t.key))
	end
	island_speed.mult = t.mult
	apply_time_speed()
end
-- 整個世界暫停（SPEC §9）：模型叫不到的時候，時間不能自己往前走——
-- 不然站著等回覆的人會渴死。reason 給觀察者看。
-- by：誰喊停的（"brain"＝叫不到模型，會自己探到恢復；其他＝要人下指令才繼續）
function island_speed.pause(reason, by)
	if not island_speed.paused then
		core.chat_send_all("※ 世界暫停：" .. reason)
		core.log("action", "[island_speed] 暫停：" .. reason)
	end
	island_speed.paused = reason
	island_speed.paused_by = by or "observer"
	apply_time_speed()
end
function island_speed.resume()
	if island_speed.paused then
		island_speed.paused = nil
		island_speed.paused_by = nil
		apply_time_speed()
		core.chat_send_all("※ 世界繼續")
		core.log("action", "[island_speed] 繼續")
	end
end
-- 世界此刻的倍率（暫停＝0）；日夜用的是同一個倍率
function island_speed.simmult()
	if island_speed.paused then
		return 0
	end
	return island_speed.mult
end
core.register_on_mods_loaded(function()
	-- 每局開機回到預設檔（蓋掉上次殘留的 time_speed）
	island_speed.set(island_speed.tier(island_speed.DEFAULT_TIER).mult)
end)

-- 這一刻一個真實秒等於幾個模擬秒（暫停＝0）。所有「經過多少時間」都乘這一個數
function island_clock.scale()
	return island_clock.RATE * island_speed.simmult()
end

local storage = core.get_mod_storage()
local sim = tonumber(storage:get_string("sim_seconds")) or 0

local MONTH_DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

function island_clock.now()
	return sim
end

-- 登島當天＝第 0 天
function island_clock.day()
	return math.floor(sim / 86400)
end

-- 一天內的小時（0..24），由模擬時鐘算（不看引擎日夜：那只是天色）
function island_clock.hour()
	return (sim % 86400) / 3600
end

function island_clock.doy_of(day)
	return (island_clock.LANDING_DOY - 1 + day) % 365 + 1
end

function island_clock.month_of(day)
	local doy = island_clock.doy_of(day)
	for m = 1, 12 do
		if doy <= MONTH_DAYS[m] then
			return m, doy
		end
		doy = doy - MONTH_DAYS[m]
	end
	return 12, 31
end

function island_clock.year_of(day)
	return math.floor((island_clock.LANDING_DOY - 1 + day) / 365)
end

island_clock.MONTH_DAYS = MONTH_DAYS

-- 開局對時：把模擬時鐘的「幾點」對齊引擎日夜，之後日界線落在午夜
function island_clock.reset(timeofday)
	sim = (timeofday or core.get_timeofday()) * 86400
	storage:set_string("sim_seconds", tostring(sim))
end

-- 登島後過了幾個整年（人的年紀跟著長）
function island_clock.years_since_landing()
	return math.floor(sim / 86400 / 365)
end

-- 只給自動測試用：直接把時間往前推（世界規則全部是「經過多久」的函數，
-- 測試不必真的等一百多天）
function island_clock.advance(seconds)
	sim = sim + seconds
end

-- ------------------------------------------------------------------
-- 世界的推進（SPEC §5「小步推進」）：伺服器每一步的真實時間換成模擬秒，
-- 切成不超過 QUANTUM_S 的小步，每一小步把登記的東西（身體、人的動作、動物）各推一次。
-- 為什麼要切：5 倍速時伺服器一步是三十幾個模擬秒，整步一次算完的話，
-- 獵人一步就貼到鹿身上、鹿來不及逃——結果會跟著倍速變。切成小步，快慢兩檔走出來的事一樣。
-- ------------------------------------------------------------------
island_clock.QUANTUM_S = 1      -- 一小步最多幾個模擬秒
island_clock.MAX_SUBSTEPS = 64  -- 伺服器一步裡最多切幾小步；卡頓時寧可把每小步拉長，不讓時間少算
local tickers = {}

-- fn(dt, real_dt, first)：dt＝這一小步的模擬秒；real_dt＝它佔的真實秒（只有等模型這類
-- 真實時間的事才用）；first＝是不是伺服器這一步的第一小步（一步只要做一次的事看這個）
function island_clock.on_tick(fn)
	tickers[#tickers + 1] = fn
end

-- 把世界往前推 sim_seconds 個模擬秒（real_seconds＝它佔的真實秒）
function island_clock.run(sim_seconds, real_seconds)
	if sim_seconds <= 0 then
		return
	end
	local n = math.min(island_clock.MAX_SUBSTEPS, math.max(1, math.ceil(sim_seconds / island_clock.QUANTUM_S)))
	local dt, rdt = sim_seconds / n, (real_seconds or 0) / n
	for i = 1, n do
		sim = sim + dt
		for _, fn in ipairs(tickers) do
			fn(dt, rdt, i == 1)
		end
	end
end

local save_t = 0
core.register_globalstep(function(dtime)
	island_clock.run(dtime * island_clock.scale(), dtime)
	save_t = save_t + dtime
	if save_t > 10 then
		save_t = 0
		storage:set_string("sim_seconds", tostring(sim))
	end
end)
core.register_on_shutdown(function()
	storage:set_string("sim_seconds", tostring(sim))
end)

-- 決定性亂數（SPEC 第二原則：外來輸入只有天氣和固定種子的亂數）：
-- 同一個 (a, b) 永遠得到同一個 0..1 的數，與呼叫順序、存讀檔無關。
local SEED = tonumber(core.settings:get("fixed_map_seed")) or 20261231
-- 32 位元乘法（只留低 32 位）。直接 h * 大數 會超過 double 的精確範圍，
-- 再轉成整數的結果各家 LuaJIT 不一樣（換一版引擎，同一天的天氣就變了）；拆成兩半乘才是確定的
local function mul32(x, y)
	local xl, xh = bit.band(x, 0xffff), bit.rshift(x, 16)
	local yl, yh = bit.band(y, 0xffff), bit.rshift(y, 16)
	return bit.tobit(xl * yl + bit.lshift(bit.band(xh * yl + xl * yh, 0xffff), 16))
end

-- 參數先取整數、再取除以 2^32 的餘數（0..2^32-1），這兩步對任何大小的 double 都是精確的。
-- 不能把原數直接丟給 bit：超過 2^53 的數，LuaJIT 解譯器和 JIT 編譯後轉出來的不一樣
-- （實測 ARM64：同一個參數解譯時恆為 0.82、JIT 後又是另一個數），動物編號上千乘出來就到這個量級。
-- 小於約 3×10^7 的整數參數，結果與舊寫法逐位元相同（a*73856093 還在精確範圍內，取低 32 位一樣）。
local TWO32 = 4294967296
local function u32(x)
	return math.floor(x) % TWO32
end
local SEED_MIX = mul32(u32(SEED), 83492791)

function island_clock.rand(a, b)
	local h = bit.bxor(mul32(u32(a), 73856093), mul32(u32(b or 0), 19349663), SEED_MIX)
	h = bit.bxor(h, bit.rshift(h, 13))
	h = mul32(h, 1274126177)
	h = bit.bxor(h, bit.rshift(h, 16))
	h = mul32(h, 668265263)
	h = bit.bxor(h, bit.rshift(h, 15))
	return bit.band(h, 0x7fffffff) / 0x80000000
end
