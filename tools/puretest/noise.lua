-- 照引擎的寫法重做的 2D 雜訊（Luanti src/noise.cpp 的 noise2d／NoiseFractal2D，eased），
-- 讓 island_mapgen 的 height() 不開引擎也算得出一模一樣的地形。
-- 對照過引擎實際生成的點（island_mapgen 開機探針印在伺服器日誌的 [streamprobe]、[shoreprobe]）：
-- tools/walktime/run.lua 與 tools/puretest/run.lua 開頭會核對。
-- 共用：純計算的規則測試（地形要跟引擎測試的同一座島，不然同一個案例兩邊結果不同）、步行時間的量測。

local ffi = require("ffi")
local bit = require("bit")

local function noise2d(x, y, seed)
	local n = bit.band(1619 * x + 31337 * y + 1013 * seed, 0x7fffffff)
	n = bit.bxor(bit.rshift(n, 13), n)
	local N = ffi.cast("uint64_t", n)
	local r = (N * (N * N * 60493ULL + 19990303ULL) + 1376312589ULL) % 0x80000000ULL
	return 1 - tonumber(r) / 0x40000000
end

local function ease(t)
	return t * t * t * (t * (6 * t - 15) + 10)
end

local function value2d(x, y, seed)
	local x0, y0 = math.floor(x), math.floor(y)
	local xl, yl = ease(x - x0), ease(y - y0)
	local v00, v10 = noise2d(x0, y0, seed), noise2d(x0 + 1, y0, seed)
	local v01, v11 = noise2d(x0, y0 + 1, seed), noise2d(x0 + 1, y0 + 1, seed)
	local u = v00 + (v10 - v00) * xl
	local v = v01 + (v11 - v01) * xl
	return u + (v - u) * yl
end

local M = {}

-- 回傳 core.get_perlin 的替身（只做 get_2d）。world_seed＝世界的種子（設定檔的 fixed_map_seed）
function M.perlin(world_seed)
	return function(np)
		local seed = np.seed + world_seed
		return {
			get_2d = function(_, p)
				local a, f, g = 0, 1, 1
				local x, y = p.x / np.spread.x, p.y / np.spread.y
				for i = 0, np.octaves - 1 do
					a = a + g * value2d(x * f, y * f, seed + i)
					f = f * (np.lacunarity or 2)
					g = g * np.persist
				end
				return np.offset + a * np.scale
			end,
		}
	end
end

-- 種子從伺服器設定檔讀（跟引擎用同一個檔，不另外抄一份數字）
function M.from_conf(path)
	for line in io.lines(path) do
		local v = line:match("^%s*fixed_map_seed%s*=%s*(%d+)")
		if v then
			return M.perlin(tonumber(v))
		end
	end
	error("設定檔裡沒有 fixed_map_seed：" .. path)
end

return M
