-- 配方表（SPEC §4.3.1、D30）：封閉表、查表裁定、模型不參與。
-- 配方＝無序材料組合＋工具（＋之後的工作場所）。內容取自史實工藝，
-- 絕不借用任何現成遊戲的配方。known=true＝時代工藝，開局人人會。
-- secs＝做一個要幾秒（1 倍速的真實秒；× island_clock.RATE ÷ 60＝模擬分鐘，所以 secs＝模擬分鐘 ÷ 1.2）。
-- 哪些工時有文獻、哪些是【假設】：SPEC §4.5「構件工時」表。
-- in_place=true＝就地砌的東西：對象要帶方位，做完直接立在那一格（不經過手上），
-- 腳邊地上的材料也算數（SPEC §4.3.1）。

island_items.RECIPES = {
	{
		id = "sharp_bamboo",
		zh = "削尖的竹竿",
		product = "island_items:sharp_bamboo", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 1 },
		tool = "island_items:knife",
		secs = 30, -- 真實秒（受倍速影響）；約半模擬小時
		known = true,
	},
	{
		id = "handle",
		zh = "木柄",
		product = "island_items:handle", count = 1,
		ingredients = { ["island_items:branches"] = 2 },
		tool = "island_items:knife",
		secs = 25,
		known = true,
	},
	{
		id = "stone_axe",
		zh = "石斧",
		product = "island_items:stone_axe", count = 1,
		-- 石斧＝尖石綁上木柄（繩綁紮，消耗）
		ingredients = { ["island_items:handle"] = 1, ["island_items:sharp_stone"] = 1,
			["island_items:rope"] = 1 },
		secs = 40,
		known = true,
	},
	{
		id = "stone_pick",
		zh = "石鎬",
		product = "island_items:stone_pick", count = 1,
		ingredients = { ["island_items:handle"] = 1, ["island_items:sharp_stone"] = 1,
			["island_items:rope"] = 1 },
		secs = 40,
		known = true,
	},
	{
		id = "stone_sword",
		zh = "石劍",
		product = "island_items:stone_sword", count = 1,
		ingredients = { ["island_items:handle"] = 1, ["island_items:sharp_stone"] = 2,
			["island_items:rope"] = 1 },
		secs = 45,
		known = true,
	},
	{
		id = "wooden_post",
		zh = "木柱",
		product = "island_nodes:wooden_post", count = 1,
		ingredients = { ["island_items:log"] = 1 },
		tool_group = "axe", -- 鐵斧、石斧都行
		secs = 35,
		known = true,
	},
	{
		id = "bamboo_wall",
		zh = "竹牆片",
		also = { "竹牆" },
		product = "island_nodes:bamboo_wall", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 4, ["island_items:rope"] = 1 },
		secs = 45,
		known = true,
	},
	{
		id = "bamboo_roof",
		zh = "竹頂片",
		also = { "竹頂", "屋頂" },
		product = "island_nodes:bamboo_roof", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 3, ["island_items:rope"] = 1 },
		secs = 40,
		known = true,
	},
	{
		id = "mortar",
		zh = "木臼",
		product = "island_items:mortar", count = 1,
		-- 一段原木鑿出凹槽，連同一根杵
		ingredients = { ["island_items:log"] = 1 },
		tool_group = "axe",
		secs = 50,
		known = true,
	},
	{
		id = "rammer",
		zh = "夯具",
		also = { "夯杵", "模板" },
		product = "island_items:rammer", count = 1,
		-- 一段原木劈成夾土的模板和一根杵【假設：用料、工時查無】
		ingredients = { ["island_items:log"] = 1 },
		tool_group = "axe",
		secs = 50,
		known = true,
	},
	{
		id = "hull_rice",
		zh = "舂米",
		also = { "去殼", "脫殼", "碾米", "舂成米" },
		product = "island_items:rice", count = 4,
		-- 稻穀舂去殼得糙米，重量約剩八成【假設：碾糙率查無定值，附錄 E】
		ingredients = { ["island_items:paddy"] = 5 },
		tool_group = "mortar",
		secs = 40,
		known = true,
	},
	{
		id = "roast_sweet_potato",
		zh = "烤地瓜",
		product = "island_items:sweet_potato_cooked", count = 1,
		ingredients = { ["island_items:sweet_potato"] = 1 },
		secs = 25,
		known = true,
		near_node = "group:fire",
		near_zh = "附近要有燒著的火",
	},
	{
		id = "roast_fish",
		zh = "烤魚",
		product = "island_items:fish_cooked", count = 1,
		ingredients = { ["island_items:fish_raw"] = 1 },
		secs = 20,
		known = true,
		near_node = "group:fire",
		near_zh = "附近要有燒著的火",
	},
	{
		id = "roast_venison",
		zh = "烤鹿肉",
		also = { "熟鹿肉" },
		product = "island_items:venison_cooked", count = 1,
		ingredients = { ["island_items:venison_raw"] = 1 },
		secs = 20,
		known = true,
		near_node = "group:fire", -- 場所條件：要在火邊
		near_zh = "附近要有燒著的火",
	},
}

for _, r in ipairs({
	{ id = "twine_fiber", zh = "搓繩", also = { "繩子", "搓繩子" }, product = "island_items:rope", count = 1,
		ingredients = { ["island_items:fiber"] = 3 }, secs = 60 }, -- 三束纖維搓一捆【假設：搓繩速度查無】
	{ id = "twine_rattan", zh = "藤繩", product = "island_items:rope", count = 1,
		ingredients = { ["island_items:rattan"] = 2 }, secs = 30 },
	{ id = "knap", zh = "打石", also = { "尖石", "敲石", "打製石器" }, product = "island_items:sharp_stone", count = 1,
		ingredients = { ["island_items:stone"] = 2 }, secs = 90 }, -- 一塊當錘、一塊敲出刃【假設：1–2 小時/件】
	-- 茅草頂、土牆的工時照研究文件的建議值 0.5 人日/m²（一人日 8 小時【假設】→ 一格 240 模擬分鐘＝200 秒）。
	-- 這個數本身也是【假設】：文獻查不到台灣的工時，茅草頂只有英國造價反推的 0.6–1.75 人日/m²（可信度低）
	{ id = "thatch_roof", zh = "茅草頂", product = "island_nodes:thatch_roof", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 2, ["island_items:thatch"] = 4, ["island_items:rope"] = 1 }, secs = 200 },
	{ id = "bamboo_fence", zh = "竹籬", also = { "籬笆", "圍籬", "竹籬笆" }, product = "island_nodes:bamboo_fence", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 2 }, secs = 30 }, -- 【假設：工時查無】
	-- 竹框編上茅草的門（「織蓬為門」）【假設：用料、工時查無】
	{ id = "door", zh = "竹門", also = { "門", "草門", "門板" }, product = "island_nodes:door", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 2, ["island_items:thatch"] = 2, ["island_items:rope"] = 1 }, secs = 45 },
	-- 三塊石支鍋、縫用泥糊（「泥以上或用石甃」）【假設：工時查無】
	{ id = "stove", zh = "灶", also = { "爐灶", "石灶", "土灶", "爐子" }, product = "island_nodes:stove", count = 1,
		ingredients = { ["island_items:stone"] = 3, ["island_items:dirt_pile"] = 1 }, secs = 60, in_place = true },
	{ id = "earth_wall", zh = "土牆", also = { "土埆", "夾泥牆" }, product = "island_nodes:earth_wall", count = 1,
		ingredients = { ["island_items:dirt_pile"] = 2, ["island_items:thatch"] = 1 }, secs = 200, in_place = true },
	-- 夯土：手工 4 人組一天 12–15 m² 牆面（約 3.5 m²/人日）；一人日算 8 小時【假設】→ 一格約 137 模擬分鐘。
	-- 用土比土牆多：鬆土夯實後體積縮小【假設：3 擔】
	{ id = "rammed_earth_wall", zh = "夯土牆", also = { "版築", "夯土" }, product = "island_nodes:rammed_earth_wall", count = 1,
		ingredients = { ["island_items:dirt_pile"] = 3 }, tool_group = "rammer", secs = 114, in_place = true },
	-- 石塊乾砌：工時查無，用 0.5 人日/m²【假設】→ 一格 240 模擬分鐘；用幾塊石也是【假設】
	{ id = "stone_wall", zh = "石砌牆", also = { "石牆", "石垣", "砌石" }, product = "island_nodes:stone_wall", count = 1,
		ingredients = { ["island_items:stone"] = 8 }, secs = 200, in_place = true },
	{ id = "roast_taro", zh = "烤芋頭", also = { "熟芋頭" }, product = "island_items:taro_cooked", count = 1,
		ingredients = { ["island_items:taro"] = 1 }, secs = 30,
		near_node = "group:fire", near_zh = "附近要有燒著的火" },
}) do
	r.known = true
	island_items.RECIPES[#island_items.RECIPES + 1] = r
end

-- 各種肉在火邊烤熟（一種肉一條，從肉的資料表產生）
for _, m in ipairs(island_items.MEATS) do
	island_items.RECIPES[#island_items.RECIPES + 1] = {
		id = "roast_" .. m.id,
		zh = "烤" .. m.zh,
		also = { "熟" .. m.zh },
		product = "island_items:" .. m.id .. "_cooked", count = 1,
		ingredients = { ["island_items:" .. m.id .. "_raw"] = 1 },
		secs = 20,
		known = true,
		near_node = "group:fire",
		near_zh = "附近要有燒著的火",
	}
end
