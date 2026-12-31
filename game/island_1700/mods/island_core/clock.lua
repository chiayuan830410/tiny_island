-- 模擬時鐘與曆法（SPEC §5）：全世界只有這一個「現在是第幾天」的來源。
-- 為什麼不用引擎的 get_day_count：10/20 倍速只加速日夜，人、作物、動物、
-- 天氣的時間上限是 5 倍（island_speed.simmult）；兩者會分岔，季節必須跟著身體時鐘走。

island_clock = {}

-- 單位：模擬秒／真實秒。與 time_speed=72 一致（1 倍速＝一天 20 分鐘）
island_clock.RATE = tonumber(core.settings:get("island_sim_rate")) or 72
-- 登島日（一年中的第幾天，1＝1月1日）。4 月中、雨季前夕；
-- 史實渡台避開冬季東北季風【假設，SPEC §8.3】
island_clock.LANDING_DOY = tonumber(core.settings:get("island_landing_doy")) or 100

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

-- 一天內的小時（0..24），由模擬時鐘算（不看引擎日夜，快轉時兩者不同步）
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

local save_t = 0
core.register_globalstep(function(dtime)
	sim = sim + dtime * island_clock.RATE * island_speed.simmult()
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

function island_clock.rand(a, b)
	local h = bit.bxor(a * 73856093, (b or 0) * 19349663, SEED * 83492791)
	h = bit.bxor(h, bit.rshift(h, 13))
	h = mul32(h, 1274126177)
	h = bit.bxor(h, bit.rshift(h, 16))
	h = mul32(h, 668265263)
	h = bit.bxor(h, bit.rshift(h, 15))
	return bit.band(h, 0x7fffffff) / 0x80000000
end
