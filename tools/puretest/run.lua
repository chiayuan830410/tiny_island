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
	-- 地形雜訊一律回 0：島的形狀只剩基準剖面（山、谷、溪都在），每次算出來都一樣
	get_perlin = function() return { get_2d = function() return 0 end } end,
})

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
