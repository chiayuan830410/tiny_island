-- 配方表（SPEC §4.3.1、D30）：封閉表、查表裁定、模型不參與。
-- 配方＝無序材料組合＋工具（＋之後的工作場所）。內容取自史實工藝，
-- 絕不借用任何現成遊戲的配方。known=true＝時代工藝，開局人人會。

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
		product = "island_nodes:bamboo_wall", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 4, ["island_items:rope"] = 1 },
		secs = 45,
		known = true,
	},
	{
		id = "bamboo_roof",
		zh = "竹頂片",
		product = "island_nodes:bamboo_roof", count = 1,
		ingredients = { ["island_items:bamboo_pole"] = 3, ["island_items:rope"] = 1 },
		secs = 40,
		known = true,
	},
	{
		id = "roast_venison",
		zh = "烤鹿肉",
		product = "island_items:venison_cooked", count = 1,
		ingredients = { ["island_items:venison_raw"] = 1 },
		secs = 20,
		known = true,
		near_node = "island_nodes:campfire", -- 場所條件：要在火邊
		near_zh = "附近要有燒著的火",
	},
}
