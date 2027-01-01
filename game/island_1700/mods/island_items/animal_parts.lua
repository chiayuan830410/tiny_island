-- 動物身上的材料（SPEC §3.5.3「獸皮、骨、角、羽、筋、脂、膠」）：解體的副產物、鞣皮、骨角製品、膠。
-- 這個檔只有物品、資料表和配方，不碰世界（純計算測試也載得進來）。
-- 獸皮（小、中、大張，island_items.HIDES，帶 hide 群組與面積）在 init.lua；這裡只管「拿到獸皮之後」。

local KG_PER_MEAT = 0.45 -- 一塊肉、一塊脂肪都是 0.45 公斤（跟肉的單位一樣，SPEC 附錄 C）

local function item(name, desc, tex, stackmax, groups, kg, use)
	core.register_craftitem("island_items:" .. name, {
		description = desc,
		inventory_image = "island_item_" .. tex .. ".png", -- 新縮圖還沒畫：先借相近的圖（回報列了要畫的）
		stack_max = stackmax or 1,
		groups = groups,
	})
	island_items.KG["island_items:" .. name] = kg
	island_items.USE["island_items:" .. name] = use
end

-- 重量都是【假設】（沒有逐一秤過的文獻）：骨一根取梅花鹿一條腿骨的量級、鹿角一支取成年公鹿的一支
item("bone", "獸骨（一根）", "handle", 30, nil, 0.3, "解體動物得到的長骨；磨成骨針、骨錐、魚鉤")
item("antler", "鹿角（一支）", "handle", 20, nil, 0.5, "解體成年公鹿、公山羌得到；在鍋裡久熬成膠")
item("feather", "羽毛（一把）", "rope", 60, nil, 0.05, "解體雞、鳥得到")
item("sinew", "筋（一條）", "rope", 30, nil, 0.05, "解體動物從背上、腿上抽出來的筋，曬乾了撕成細絲能當縫線")
item("fat", "脂肪（一塊）", "venison_raw", 60, nil, KG_PER_MEAT, "解體動物剝下來的油脂；鞣皮要用")
item("rawhide", "生皮（刮淨晾乾的一張）", "cloth", 30, nil, 0.5, "刮掉肉和油、撐開晾乾的獸皮，乾的放著不會爛，硬得像板子；鞣過才軟")
item("leather", "皮革（鞣過的熟皮，一張）", "cloth", 30, nil, 0.4, "鞣過、煙燻過的皮，軟而韌，淋濕了乾了還是軟的")
item("leather_thong", "皮條", "rope", 20, nil, 0.2, "生皮割成的長條，綁東西用")
item("bone_needle", "骨針", "handle", 30, { needle = 1 }, 0.005, "骨頭磨成、尾端鑽了孔的針")
item("bone_awl", "骨錐", "handle", 10, { awl = 1 }, 0.03, "骨頭磨尖的錐子，在皮上扎孔好穿線")
item("bone_hook", "骨魚鉤", "handle", 30, { hook = 1 }, 0.01, "骨頭磨成的魚鉤")
item("glue", "膠（一塊）", "fruit", 30, nil, 0.12, "鹿角在鍋裡熬出來的膠，冷了凝成塊，加熱化開能黏東西")

-- ------------------------------------------------------------------
-- 解體的副產物：哪一種動物出什麼、多少（SPEC §3.5.3 表）。動物的 id 對 island_animals.SPECIES。
--   n        一頭出幾個
--   by       "fixed"＝不管大小肥瘦都是這麼多（骨、筋、角的個數是骨架決定的）；
--            "weight"＝跟肉一樣照體重與肥瘦增減（factor，見 island_animals.die），四捨五入、至少 1
--   male_adult  只有成年的公的才有（鹿角）
-- 脂肪：n＝成體母的體重 × 脂肪比例 ÷ 一塊 0.45 公斤，比例全是【假設】（家豬最肥、野生的鹿羌最瘦）
-- 骨一頭 8 根＝四條腿各取兩根能用的長骨【假設】；筋 2 條＝背上兩條長筋（〈東番記〉鹿筋另外曬乾賣）
-- ------------------------------------------------------------------
local function fat_n(adult_kg, frac)
	return math.max(1, math.floor(adult_kg * frac / KG_PER_MEAT + 0.5))
end
island_items.ANIMAL_PARTS = {
	deer = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(50, 0.03), by = "weight" },
		{ item = "island_items:antler", n = 2, by = "fixed", male_adult = true },
	},
	muntjac = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(8, 0.03), by = "weight" },
		{ item = "island_items:antler", n = 2, by = "fixed", male_adult = true },
	},
	boar = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(60, 0.08), by = "weight" },
	},
	pig = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(95, 0.15), by = "weight" },
	},
	goat = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(28, 0.04), by = "weight" },
	},
	buffalo = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(350, 0.03), by = "weight" },
	},
	-- 2027-01-01 整合時補的新物種：脂肪比例全是【假設】（熊秋天很肥，取跟山豬同級；馬、黃牛比照水牛）。
	-- 石虎、穿山甲、野兔、狗、貓這些小的沒有列：一根骨 0.3 公斤是鹿腿骨的量級，牠們的骨頭磨不成這些東西【假設】
	bear = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(70, 0.08), by = "weight" },
	},
	horse = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(250, 0.03), by = "weight" },
	},
	cattle = {
		{ item = "island_items:bone", n = 8, by = "fixed" },
		{ item = "island_items:sinew", n = 2, by = "fixed" },
		{ item = "island_items:fat", n = fat_n(280, 0.03), by = "weight" },
	},
	chicken = {
		{ item = "island_items:feather", n = 1, by = "fixed" },
	},
	myna = {
		{ item = "island_items:feather", n = 1, by = "fixed" },
	},
	bird = {
		{ item = "island_items:feather", n = 1, by = "fixed" },
	},
}

-- 解體一頭得到的副產物：{ { 物品, 個數 }, ... }（照表的順序）。
-- sp＝物種 id；sex＝"m"/"f"；adult＝長成了沒；factor＝跟肉同一個體重肥瘦係數（沒給＝1）
function island_items.animal_parts(sp, sex, adult, factor)
	local out = {}
	for _, p in ipairs(island_items.ANIMAL_PARTS[sp] or {}) do
		if not p.male_adult or (sex == "m" and adult) then
			local n = p.n
			if p.by == "weight" then
				n = math.max(1, math.floor(p.n * (factor or 1) + 0.5))
			end
			out[#out + 1] = { p.item, n }
		end
	end
	return out
end

-- 工具群組（SPEC §4.3.1）：刮皮、削骨的刃（scraper：刀、尖石）、扎孔的錐（awl：骨錐、刀尖）、
-- 熬東西的鍋（on_fire：容器表上放得上火的那幾種，鐵鍋、陶鍋）。群組寫在物品定義上（init.lua、本檔的骨錐），不比名字。
-- 配方。工時全是【假設】（文獻只有「刮到乾要好幾個小時」這種量級，見 SPEC §3.5.3）
local RECIPES = {
	{
		-- 脂鞣（腦鞣同一個道理：靠乳化的油脂）＋煙燻：生皮泡軟、抹油脂、邊拉邊揉到乾，再放在煙上燻
		id = "tan_leather", zh = "鞣皮", also = { "熟皮", "皮革", "揉皮", "燻皮" },
		product = "island_items:leather", count = 1,
		ingredients = { ["island_items:rawhide"] = 1, ["island_items:fat"] = 1 },
		mins = 360, near_node = "group:fire", near_zh = "附近要有燒著的火（燻皮）",
	},
	{
		id = "leather_thong", zh = "皮條", also = { "皮繩", "割皮條" },
		product = "island_items:leather_thong", count = 4,
		ingredients = { ["island_items:rawhide"] = 1 },
		tool_group = "scraper", mins = 60,
	},
	{
		-- 皮囊（水囊）：錐子扎孔、筋線縫合，縫口抹油脂【假設：島上沒有樹脂、蜂蠟的時候用脂】
		id = "leather_waterskin", zh = "皮囊", also = { "縫水囊", "做水囊" },
		product = "island_items:waterskin_empty", count = 1,
		ingredients = { ["island_items:leather"] = 1, ["island_items:sinew"] = 1, ["island_items:fat"] = 1 },
		tool_group = "awl", mins = 180,
	},
	{
		id = "bone_needle", zh = "骨針", also = { "磨骨針" },
		product = "island_items:bone_needle", count = 3,
		ingredients = { ["island_items:bone"] = 1, }, -- 在隨便一塊石頭上磨，不耗石塊
		tool_group = "scraper", mins = 120,
	},
	{
		id = "bone_awl", zh = "骨錐", also = { "磨骨錐", "錐子" },
		product = "island_items:bone_awl", count = 1,
		ingredients = { ["island_items:bone"] = 1 },
		tool_group = "scraper", mins = 60,
	},
	{
		id = "bone_hook", zh = "骨魚鉤", also = { "魚鉤", "磨魚鉤" },
		product = "island_items:bone_hook", count = 2,
		ingredients = { ["island_items:bone"] = 1 },
		tool_group = "scraper", mins = 120,
	},
	{
		-- 鹿角膠（〈使槎3〉「煎角為膠」「角百對，只可煎膠二十餘觔」：兩百支出膠約 12 公斤 → 一支約 0.06 公斤）。
		-- 一塊膠 0.12 公斤＝兩支角。熬多久查無【假設：半天】；鍋裡的水不另外算【假設】
		id = "antler_glue", zh = "煎膠", also = { "熬膠", "鹿角膠" },
		product = "island_items:glue", count = 1,
		ingredients = { ["island_items:antler"] = 2 },
		tool_group = "on_fire", mins = 480, near_node = "group:fire", near_zh = "附近要有燒著的火",
	},
}
-- 刮皮晾乾：趁濕在木頭上刮掉肉和油，撐開晾乾。晾乾要等的日子沒算（二期），只算刮的工。
-- 獸皮分小、中、大張（island_items.HIDES）：一種一條同名的「刮皮」，刮出幾張生皮、要多久都照那張皮的面積算
-- ——一張生皮（皮革）＝RAWHIDE_M2 平方公尺，就是一張小張獸皮那麼大【假設】；工時一張生皮的量 90 分鐘【假設】
local RAWHIDE_M2 = 0.3
local FLESH_MIN = 90
island_items.RAWHIDE_M2 = RAWHIDE_M2
for _, h in ipairs(island_items.HIDES) do
	local n = math.max(1, math.floor(h.area_m2 / RAWHIDE_M2 + 0.5))
	table.insert(RECIPES, {
		id = "flesh_" .. h.id, zh = "刮皮", also = { "晾皮", "生皮", "刮肉", "曬皮" },
		product = "island_items:rawhide", count = n,
		ingredients = { [h.item] = 1 },
		tool_group = "scraper", mins = FLESH_MIN * n,
	})
end
island_items.ANIMAL_PART_RECIPES = RECIPES

-- 骨錐扎皮：用到碎【假設：查無，取 50 小時】；拿來刺（attack）中一下算 5 分鐘的工【假設：同削尖的竹竿】
island_items.WEAR["island_items:bone_awl"] = { per = "min", life = 50 * 60, hit_min = 5,
	broken = "骨錐的尖端斷了，不能用了" }

for _, r in ipairs(RECIPES) do
	r.known = true
	island_items.RECIPES[#island_items.RECIPES + 1] = r
end
