-- 不開遊戲跑「純計算」的規則案例（island_selftest/cases_pure.lua）。
-- 做法：給一個什麼都不做的假 core，把需要的 mod 照相依順序載進來，再跑案例。
-- 這裡的案例在完整測試（tools/selftest.sh）裡也會在真的引擎裡再跑一次；
-- 這支只是為了改這類規則時一秒內知道結果，不用等伺服器開機。

local MODS_DIR = "/game/mods/"
-- 案例用得到的 mod，照相依順序
-- LOAD 是全域：貼圖總覽圖（tools/textures/dump.lua）載同一串
LOAD = { "island_core", "island_nodes", "island_items", "island_body", "island_weather", "island_fire", "island_farm",
	"island_mapgen", "island_animals", "island_actors", "island_brain", "island_opening", "island_guide" }

dofile("/tools/puretest/fakecore.lua").load(MODS_DIR, LOAD, {
	-- 地形雜訊照引擎的算法、用引擎測試那份設定的種子：島的形狀跟 tools/selftest.sh 裡的是同一座。
	-- 原本一律回 0（只剩基準剖面），看地形的案例在這裡過、到真引擎裡才失敗（2027-01-01 整合：pure 組 3 條）
	get_perlin = dofile("/tools/puretest/noise.lua").from_conf("/conf/minetest.conf"),
})
-- 雜訊重做得對不對：引擎實際生成的兩處（伺服器日誌 2027-01-01 的 [streamprobe]、[shoreprobe]）
assert(island_mapgen.height(106, 106) == 39, "雜訊跟引擎對不上（106,106）")
-- 東岸在軸線上：2027-01-02 軸線接縫接起來之後這兩柱的高度跟著變（原本 -1、0）
assert(island_mapgen.height(495, 0) == 0 and island_mapgen.height(505, 0) == 0, "雜訊跟引擎對不上（東岸）")

-- 跟遊戲裡同一套 T.check／T.eq；純計算的案例不能等世界（沒有 T.wait）
local cases, T = {}, {}
island_selftest = { T = T, case = function(name, fn) cases[#cases + 1] = { name = name, fn = fn } end }
function T.check(cond, what)
	if not cond then error("檢查失敗：" .. tostring(what), 2) end
	return true
end
function T.eq(got, want, what)
	if got ~= want then
		error(("檢查失敗：%s（得到 %s，應為 %s）"):format(what, tostring(got), tostring(want)), 2)
	end
end
dofile(MODS_DIR .. "island_selftest/cases_pure.lua")

local filter, pass, fail = arg[1] or "", 0, 0
for _, c in ipairs(cases) do
	if filter == "" or c.name:find(filter, 1, true) then
		local ok, err = xpcall(c.fn, debug.traceback)
		print((ok and "✓ " or "✗ ") .. c.name .. (ok and "" or ("：" .. tostring(err))))
		pass, fail = pass + (ok and 1 or 0), fail + (ok and 0 or 1)
	end
end
print(("結果：%d 通過／%d 失敗"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
