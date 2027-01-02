-- 黏土、陶、磚瓦、玻璃（SPEC §4.5「黏土、陶與燒製」）。這個檔只有資料：
-- 每一種坯（WARES）、擺東西的地方（SITES）、放進火裡會變成什麼（FIRE_OF）、相關的配方與用法。
-- 「擺在哪裡、擺了多久、火燒了多久」的帳在 island_actors/firing.lua。
-- 出處與哪些是【假設】：SPEC §4.5 的表、附錄 E「陶與燒製」。

local function item(name, desc, tex, stackmax, groups)
	if not core.registered_items["island_items:" .. name] then
		core.register_craftitem("island_items:" .. name, {
			description = desc,
			inventory_image = "island_item_" .. tex .. ".png",
			stack_max = stackmax or 1,
			groups = groups,
		})
	end
end

-- ------------------------------------------------------------------
-- 可調的數字（單位寫在名字上）
-- ------------------------------------------------------------------
local CLAY_LUMP_KG = 1     -- 一團黏土（公斤）【假設：取一個好算的單位】
local WET_WATER_FRAC = 0.2 -- 可塑的濕土含水約兩成（Wikipedia "Pottery"：plastic ≈ 20%），晾乾就少這麼多
local FIRED_FRAC = 0.7     -- 燒成後剩濕土重量的幾成【假設：晾乾少兩成、燒掉結晶水與雜質再少一成】
island_items.DRY_DAYS = 15 -- 坯擺著晾幾天才乾透（模擬日）。蘭嶼：捏好的陶器「置於工作房地板上晾曬半個月」
local SAND_KG = 2          -- 一袋沙（公斤）【假設】
local GLASS_KG = 2         -- 一塊玻璃（公斤）：一袋沙燒成一塊【Ken 指定的簡化】

item("clay", "黏土（一團）", "dirt_pile", 60)
item("sand", "沙（一袋）", "dirt_pile", 60)
item("glass", "玻璃（一塊）", "sharp_stone", 30)
item("potsherd", "碎陶片", "sharp_stone", 60)
island_items.KG["island_items:clay"] = CLAY_LUMP_KG
island_items.KG["island_items:sand"] = SAND_KG
island_items.KG["island_items:glass"] = GLASS_KG
island_items.KG["island_items:potsherd"] = 1 -- 【假設】

-- ------------------------------------------------------------------
-- 每一種用黏土做的東西。一列＝成形→晾乾→燒成 的三樣物品：
--   clay 用幾團黏土；count 一次做出幾個；form_min 成形要多久（模擬分鐘）【假設：工時查無】
--   raw／dry／fired 濕坯、乾坯、燒好的那一樣
-- 陶器是泥條盤築、拍打成形（蘭嶼、阿美的做法，不用轆轤）；磚、瓦用木模壓【假設：木模不另外做成物品】
-- ------------------------------------------------------------------
island_items.WARES = {
	{ id = "pot", zh = "陶鍋", raw = "island_items:pot_clay_raw", dry = "island_items:pot_clay_dry",
		fired = "island_items:clay_pot", clay = 3, count = 1, form_min = 60 },
	{ id = "jar", zh = "陶罐", fired = "island_items:clay_jar", clay = 6, count = 1, form_min = 90 },
	{ id = "bowl", zh = "陶碗", fired = "island_items:clay_bowl", clay = 1, count = 2, form_min = 30 },
	-- 磚：研究文件的土埆「150 塊/人日」約 3 分鐘一塊【假設】，這裡連揉土取 5 分鐘一塊
	{ id = "brick", zh = "磚", fired = "island_items:brick", clay = 6, count = 2, form_min = 10, stack = 30 },
	{ id = "roof_tile", zh = "瓦", fired = "island_items:roof_tile", clay = 3, count = 2, form_min = 20, stack = 30 },
}
-- 每一樣坯 → { ware＝哪一列, dry＝乾了沒 }
island_items.WARE_ITEM = {}
-- 放進火裡會變成什麼：物品 → { to＝燒成的, sites＝哪幾種地方燒得成, shard＝燒破了剩什麼, ware＝是不是坯 }
island_items.FIRE_OF = {}
for _, w in ipairs(island_items.WARES) do
	w.raw = w.raw or ("island_items:" .. w.id .. "_raw")
	w.dry = w.dry or ("island_items:" .. w.id .. "_dry")
	local wet_kg = w.clay * CLAY_LUMP_KG / w.count
	local function short(n)
		return (n:gsub("^island_items:", ""))
	end
	item(short(w.raw), w.zh .. "坯（濕）", "dirt_pile", w.stack or 10)
	item(short(w.dry), w.zh .. "坯（乾）", "dirt_pile", w.stack or 10)
	item(short(w.fired), w.zh, "iron_pot", w.stack or 10)
	island_items.KG[w.raw] = wet_kg
	island_items.KG[w.dry] = wet_kg * (1 - WET_WATER_FRAC)
	-- 裝水的容器（陶鍋、陶罐）的重量已經在容器表上，兩邊要一樣（自動測試核對）
	island_items.KG[w.fired] = island_items.KG[w.fired] or wet_kg * FIRED_FRAC
	w.fired_kg = wet_kg * FIRED_FRAC
	island_items.WARE_ITEM[w.raw] = { ware = w, dry = false }
	island_items.WARE_ITEM[w.dry] = { ware = w, dry = true }
	-- 濕坯也登記：放進火裡不是燒成，是炸裂（island_actors/firing.lua）
	for _, name in ipairs({ w.raw, w.dry }) do
		island_items.FIRE_OF[name] = { to = w.fired, sites = { pile = true, kiln = true },
			shard = "island_items:potsherd", ware = true }
	end
end
-- 玻璃：沙放進灶或窯裡燒就成【Ken 指定照 Minecraft 簡化，不是史實做法：
-- 現實裡光燒沙不會成玻璃，要加助熔的灰與石灰，溫度也遠高於灶】
island_items.FIRE_OF["island_items:sand"] = { to = "island_items:glass", sites = { kiln = true, stove = true } }

-- ------------------------------------------------------------------
-- 擺東西的地方（方塊定義的 _site 指到這裡的一列）：
--   zh／names     講法；put_down 的對象裡出現 names 的其中一個＝放進那裡
--   cap_kg        放得下多少（公斤，照物品重量加總）【假設】
--   own_fire      自己帶柴、點了就燒一整輪（窯、柴堆）；沒有＝火照別的規則生（灶）
--   fuel          點一輪要的柴（手上、腳邊地上的都算）；柴堆的柴就是砌它的材料，不另外要
--   fire_h        東西要在火裡待滿幾個模擬小時才成
--   cool_h        火熄了以後還燙多久（模擬小時），這段時間東西拿不出來、放不進去
--   loss          燒成時每一件破掉的機率；douse_loss＝燒到一半火被雨澆熄，每一件裂掉的機率
--   roofed        裡面淋不到雨（沒燒過的坯淋到雨會化回泥）
--   vanish        拿空了這個地方就沒了
-- ------------------------------------------------------------------
island_items.SITES = {
	ground = { zh = "地上", cap_kg = 30, vanish = true },
	-- 露天堆燒：80–100 分鐘的實驗（Maggetti 等，搜尋摘要）；破損率文獻只有定性的「低」，取兩成【假設】
	pile = { zh = "柴堆", names = { "柴堆", "灰堆" }, cap_kg = 12, own_fire = true,
		fire_h = 1.5, cool_h = 4, loss = 0.2, douse_loss = 0.8, vanish_after_fire = true },
	-- 窯：燒多久、用多少柴、破損率都沒查到可引用的數字【假設】
	kiln = { zh = "窯", names = { "窯" }, cap_kg = 30, own_fire = true, roofed = true,
		fuel = { item = "island_items:branches", n = 20 },
		fire_h = 8, cool_h = 12, loss = 0.1 },
	stove = { zh = "灶", names = { "灶" }, cap_kg = 4, fire_h = 2, cool_h = 0, loss = 0 },
}

-- ------------------------------------------------------------------
-- 配方（crafts.lua 併進配方表）
-- ------------------------------------------------------------------
island_items.FIRING_RECIPES = {
	-- 柴堆：木柴堆成井字、上面蓋茅草（蘭嶼的燒法）。用幾根柴、堆多久【假設】
	{ id = "firing_pile", zh = "柴堆", also = { "堆燒的柴堆", "井字柴堆" }, product = "island_nodes:firing_pile", count = 1,
		ingredients = { ["island_items:branches"] = 8, ["island_items:thatch"] = 2 }, mins = 30, in_place = true,
		salvage = {} }, -- 不是構件（拆不了）；堆好的柴只有燒掉一途【簡化】
	-- 窯：黏土和石塊砌的小窯【假設：用料、工時查無，取一個人做一天】
	{ id = "kiln", zh = "窯", also = { "陶窯", "磚窯", "土窯" }, product = "island_nodes:kiln", count = 1,
		ingredients = { ["island_items:clay"] = 20, ["island_items:stone"] = 8 }, mins = 480, in_place = true,
		dismantle_mins = 30, -- 拆一件多久（模擬分鐘；SPEC §4.5「拆除得回」，一律 30）
		salvage = { ["island_items:stone"] = 1 } }, -- 黏土被火燒硬了，敲下來是碎塊，和不回泥
	-- 磚牆：磚用泥漿砌【假設：一格 8 塊，比照石砌牆；工時比照 0.5 人日/m²】
	{ id = "brick_wall", zh = "磚牆", also = { "砌磚" }, product = "island_nodes:brick_wall", count = 1,
		ingredients = { ["island_items:brick"] = 8, ["island_items:dirt_pile"] = 1 }, mins = 240, in_place = true,
		dismantle_mins = 30, -- 拆一件多久（模擬分鐘；SPEC §4.5「拆除得回」，一律 30）
		salvage = { ["island_items:brick"] = 1 } }, -- 泥漿砌的磚敲得下來；泥收不回來
	{ id = "tile_roof", zh = "瓦頂", also = { "瓦屋頂", "鋪瓦" }, product = "island_nodes:tile_roof", count = 1,
		ingredients = { ["island_items:roof_tile"] = 8, ["island_items:bamboo_pole"] = 2 }, mins = 240,
		dismantle_mins = 30, -- 拆一件多久（模擬分鐘；SPEC §4.5「拆除得回」，一律 30）
		salvage = { ["island_items:roof_tile"] = 1, ["island_items:bamboo_pole"] = 1 } }, -- 瓦是疊上去的，掀得下來
	-- 玻璃瓶【Ken 指定照 Minecraft 簡化：現實要吹製】
	{ id = "glass_bottle", zh = "玻璃瓶", product = "island_items:glass_bottle", count = 2,
		ingredients = { ["island_items:glass"] = 1 }, mins = 30,
		near_node = "group:fire", near_zh = "附近要有燒著的火" },
}
for _, w in ipairs(island_items.WARES) do
	table.insert(island_items.FIRING_RECIPES, {
		id = "form_" .. w.id, zh = w.zh .. "坯", also = { "捏" .. w.zh, w.zh .. "的坯" },
		product = w.raw, count = w.count,
		ingredients = { ["island_items:clay"] = w.clay }, mins = w.form_min,
	})
end
for _, r in ipairs(island_items.FIRING_RECIPES) do
	r.known = true
end
island_items.KG["island_nodes:firing_pile"] = 22
island_items.KG["island_nodes:kiln"] = 36
island_items.KG["island_nodes:brick_wall"] = 37
island_items.KG["island_nodes:tile_roof"] = 14

-- ------------------------------------------------------------------
-- 用法（通則）：數字一律從上面的表印，不另外寫一份
-- ------------------------------------------------------------------
local function num(x)
	return (("%.1f"):format(x):gsub("%.0$", ""))
end
local function zh(name)
	local d = core.registered_items[name] or core.registered_nodes[name]
	return ((d and d.description or name):gsub("（.*）", ""))
end
local S, U = island_items.SITES, island_items.USE
local function burn_line(s)
	return ("燒 %s 個小時，火熄了還要燙 %s 個小時才拿得出來；燒成時大約每 %d 件破一件"):format(
		num(s.fire_h), num(s.cool_h), math.floor(1 / s.loss + 0.5))
end
U["island_items:clay"] = "在黏土地挖來（dig）；捏成陶鍋、陶罐、陶碗、磚、瓦的坯，也拿來砌窯"
U["island_items:sand"] = ("在沙地挖來（dig）；放進灶裡或還沒生火的窯裡（put_down，to 寫灶或窯的編號），在灶的火裡待滿 %s 個小時、或跟著窯燒完一輪，就變成玻璃")
	:format(num(S.stove.fire_h))
U["island_items:glass"] = "沙在灶或窯裡燒成的"
U["island_items:potsherd"] = "燒破的陶器剩下的碎片"
U["island_nodes:stove"] = U["island_nodes:stove"] .. ("；灶裡也擺得了沙（put_down，to 寫灶的編號），放得下約 %s 公斤"):format(num(S.stove.cap_kg))
U["island_items:brick"] = "砌磚牆用；不怕雨"
U["island_items:roof_tile"] = "做瓦頂用；不怕雨"
for _, w in ipairs(island_items.WARES) do
	-- 燒成的東西沒有「做法」那一條配方，怎麼來的寫在用法裡
	U[w.fired] = (U[w.fired] and (U[w.fired] .. "；") or "")
		.. ("%s坯晾乾以後，在柴堆或窯裡燒成的"):format(w.zh)
		.. (U[w.fired] and "" or "；目前沒有派得上用場的地方")
	U[w.raw] = ("黏土捏成的%s，還是濕的；放下（put_down，at 寫擺在哪一格——坯要佔的那一格，地面正上方那一格空的格子）就是擺在地上晾，擺滿 %d 天乾透，拿起來再放下要從頭算；"
		.. "也可以放進沒生火的窯裡晾（put_down，to 寫窯的編號）；沒乾透就放進火裡燒會炸裂；頭上沒有遮蔽的話淋到雨會化回黏土")
		:format(w.zh, island_items.DRY_DAYS)
	U[w.dry] = ("晾乾了的%s坯，還沒燒，一樣怕雨；放進堆好的柴堆或還沒生火的窯裡（put_down，to 寫柴堆或窯的編號），生火（start_fire，target 寫那個柴堆或窯的編號）燒過就是%s")
		:format(w.zh, w.zh)
end
U["island_nodes:firing_pile"] = ("露天燒陶用的柴堆，柴就是燃料；放得下約 %s 公斤的坯（put_down，to 寫柴堆的編號）；"
	.. "生火（start_fire，target 寫柴堆的編號）就整堆燒起來，%s；露天的話下雨會把火澆熄，燒到一半被澆熄的坯多半會裂；"
	.. "燒完剩一堆灰，東西從灰裡拿（pick_up）"):format(num(S.pile.cap_kg), burn_line(S.pile))
U["island_nodes:kiln"] = ("黏土和石塊就地砌成的窯，有頂，裡面淋不到雨；放得下約 %s 公斤的東西（put_down，to 寫窯的編號）；"
	.. "生火（start_fire，target 寫窯的編號）燒一輪要%s×%d（放在腳邊的地上也算），%s；窯裡的火雨澆不熄；"
	.. "火熄了窯還在，可以再燒；東西從窯裡拿（pick_up）"):format(num(S.kiln.cap_kg), zh(S.kiln.fuel.item), S.kiln.fuel.n, burn_line(S.kiln))
U["island_nodes:brick_wall"] = "磚用泥漿就地砌成的牆；身邊哪一面有牆，那一面的風就吹不到；不怕雨"
U["island_nodes:tile_roof"] = "可以搭在高處當屋頂" .. island_items.place_at("搭") .. "；那一格的旁邊要先有柱子或牆撐著；頭上有它就淋不到雨"
