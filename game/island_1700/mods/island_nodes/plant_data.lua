-- 野生植物的「長相」資料（SPEC §3.5.3「樹種各有自己的方塊與樹形」）：純資料，沒有任何引擎呼叫。
-- 遊戲（island_nodes 註冊方塊、island_mapgen 種樹）和貼圖／總覽圖的產生器（tools/plantgen）讀同一份。
-- 這裡只管看得到的東西；結什麼果、採得到什麼在 island_items.TREE_SPECIES／BUSH_SPECIES。
-- 外觀的依據（文獻）寫在 SPEC 附錄 C「植物的外觀」。

-- 樹冠一層的形狀：5×5，「L」＝樹葉。幾種常用的先取名字
local FULL = { "LLLLL", "LLLLL", "LLLLL", "LLLLL", "LLLLL" }  -- 整片方的
local ROUND = { ".LLL.", "LLLLL", "LLLLL", "LLLLL", ".LLL." } -- 去掉四個角
local DIAMOND = { "..L..", ".LLL.", "LLLLL", ".LLL.", "..L.." }
local SQ3 = { ".....", ".LLL.", ".LLL.", ".LLL.", "....." }
local PLUS = { ".....", "..L..", ".LLL.", "..L..", "....." }
local RIM = { "LLLLL", "L...L", "L...L", "L...L", "LLLLL" }     -- 只有最外一圈
local TIPS = { "L.L.L", ".....", "L...L", ".....", "L.L.L" }    -- 八個方向的末梢
local STAR = { "L.L.L", ".LLL.", "LLLLL", ".LLL.", "L.L.L" }    -- 八個方向各伸出兩格
local TUFTS = { "LL.LL", "LL.LL", ".....", "LL.LL", "LL.LL" }   -- 四個角各一簇
local OVAL_WIDE = { "..L..", ".LLL.", "LLLLL", ".LLL.", "....." } -- 九芎：三面多伸一格

-- 樹幹的粗細用半寬（公尺）。看得到的比一格細，碰撞仍是一整格（走不走得過跟以前一樣）。
local function post(hw)
	return { { -hw, -0.5, -hw, hw, 0.5, hw } }
end

-- 林投的支柱根：莖的四面各一條，分兩段往外、往下踩到地上
local function stilt_roots(hw)
	local b = post(hw)
	for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local function seg(r0, r1, y0, y1)
			local x0, x1 = d[1] * r0, d[1] * r1
			local z0, z1 = d[2] * r0, d[2] * r1
			local w = 0.06
			b[#b + 1] = {
				math.min(x0, x1) - (d[1] == 0 and w or 0), y0, math.min(z0, z1) - (d[2] == 0 and w or 0),
				math.max(x0, x1) + (d[1] == 0 and w or 0), y1, math.max(z0, z1) + (d[2] == 0 and w or 0),
			}
		end
		seg(hw, 0.29, -0.05, 0.22)
		seg(0.29, 0.45, -0.5, -0.05)
	end
	return b
end

-- 椰子：幹頂下面那一格，四面各掛一顆
local function with_nuts(hw)
	local b = post(hw)
	for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
		local cx, cz = d[1] * 0.315, d[2] * 0.315
		b[#b + 1] = { cx - 0.125, 0.0, cz - 0.125, cx + 0.125, 0.3, cz + 0.125 }
	end
	return b
end

local P = {}

-- 一棵樹的樹葉格數：每一種都一樣（跟改成分樹種之前的單一樹形相同），
-- 砍倒得到的枝柴是照樹葉格數算的（SPEC §4.3 砍伐），所以換了樹形、掉的數量不變
P.CROWN_LEAVES = 50
-- 樹葉最低只到幹頂下一格（跟以前一樣）：再低，人就走不過樹下了
P.CROWN_LOWEST = -1

-- 樹種。欄位：
--   zh      名字
--   trunk   樹幹：box＝看得到的形狀（沒寫＝一整格）；
--           parts＝幾種「同一根樹幹的不同段」：{ 後綴 = { box＝形狀, own_tex＝這一段有自己的貼圖 } }；
--           bottom／below_top＝最底那一格、幹頂下一格用哪一段；cycle＝其餘的由下往上輪著用哪幾段
--   crown   樹冠：一層一筆，e＝相對幹頂的高度（0＝幹頂那一格），rows＝5×5
--   leaf_plates  樹葉畫成三片互相垂直的薄片（大羽狀葉、劍狀葉：看得穿、有方向），沒寫＝一團枝葉的方塊
P.TREES = {
	-- 樟樹：樹冠濃密、寬圓；幹粗
	camphor = { zh = "樟樹", trunk = {},
		crown = { { e = 0, rows = ROUND }, { e = 1, rows = ROUND }, { e = 2, rows = SQ3 } } },
	-- 苦楝：樹冠開展成傘、枝葉疏，外緣下垂，樹下是空的
	melia = { zh = "苦楝", trunk = { box = post(0.36) },
		crown = { { e = -1, rows = TIPS }, { e = 0, rows = RIM }, { e = 1, rows = ROUND }, { e = 2, rows = PLUS } } },
	-- 相思樹：幹常彎（一格偏左、一格偏右），樹冠歪向一邊
	acacia = { zh = "相思樹",
		trunk = { box = { { -0.40, -0.5, -0.26, 0.12, 0.5, 0.26 } },
			parts = { b = { box = { { -0.12, -0.5, -0.26, 0.40, 0.5, 0.26 } } } }, cycle = { "", "b" } },
		crown = {
			{ e = -1, rows = { ".....", "LL...", "LL...", "LL...", "....." } },
			{ e = 0, rows = { ".LL..", "LLLL.", "LLLL.", "LLLL.", ".LL.." } },
			{ e = 1, rows = { "..LL.", ".LLLL", ".LLLL", ".LLLL", "..LL." } },
			{ e = 2, rows = { ".....", "..LLL", "..LLL", "..LLL", "...L." } },
			{ e = 3, rows = { ".....", "...L.", "...LL", ".....", "....." } },
		} },
	-- 九芎：幹細而光滑，樹冠直立、長橢圓
	jiuqiong = { zh = "九芎", trunk = { box = post(0.27) },
		crown = { { e = -1, rows = { ".....", ".LLL.", ".L.L.", ".LLL.", "....." } }, { e = 0, rows = DIAMOND },
			{ e = 1, rows = DIAMOND }, { e = 2, rows = OVAL_WIDE }, { e = 3, rows = PLUS } } },
	-- 欖仁樹：枝條水平輪生，一層一層的（中間看得到幹）
	terminalia = { zh = "欖仁樹", trunk = { box = post(0.33) },
		crown = { { e = -1, rows = FULL }, { e = 1, rows = ROUND }, { e = 2, rows = PLUS } } },
	-- 椰子樹：單幹不分枝，大羽狀葉從幹頂往八方伸出——新葉斜向上、老葉平伸、末梢下垂；葉叢下面掛著椰子
	coconut = { zh = "椰子樹", leaf_plates = true, trunk = { box = post(0.19), parts = { nuts = { box = with_nuts(0.19), own_tex = true } }, below_top = "nuts" },
		crown = { { e = -1, rows = TIPS }, { e = 0, rows = TIPS }, { e = 1, rows = STAR }, { e = 2, rows = SQ3 }, { e = 3, rows = TIPS } } },
	-- 林投：莖細、基部有支柱根；劍狀葉一簇一簇長在枝端
	pandanus = { zh = "林投", leaf_plates = true, trunk = { box = post(0.14), parts = { root = { box = stilt_roots(0.14) } }, bottom = "root" },
		crown = { { e = -1, rows = TUFTS }, { e = 0, rows = TUFTS }, { e = 1, rows = SQ3 }, { e = 2, rows = SQ3 } } },
}

-- 灌叢。欄位：zh 名字；node 方塊名（island_nodes: 之後那一段）；
-- plant＝畫成交叉的兩片（一叢草本），數字是看起來幾格高；沒寫＝一團枝葉的方塊；
-- fruit_node＝結著果的時候換成哪一個方塊（同一叢的另一個樣子）
P.BUSHES = {
	generic = { zh = "灌叢", node = "bush" },
	rubus = { zh = "刺莓", node = "bush_rubus", fruit_node = "bush_rubus_fruit" },
	alpinia = { zh = "月桃", node = "bush_alpinia", plant = 1.5 },
	rattan = { zh = "黃藤", node = "bush_rattan", plant = 1.6 },
}

-- 竹：一叢一柱。最上面幾格帶枝葉（TOP_N），底下是光的竹稈
P.BAMBOO = { zh = "竹", top_n = 2 }

return P
