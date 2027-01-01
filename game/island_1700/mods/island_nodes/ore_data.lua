-- 礦與石材的資料（SPEC §3.5.4）：純資料，沒有任何引擎呼叫。
-- 遊戲（island_nodes 註冊方塊、island_items 註冊物品、island_mapgen 放礦點、island_actors 的挖掘與快照、
-- island_guide 的通則）和畫圖的工具（tools/oregen）讀同一份；數字只寫在這裡。
-- 哪些是 Ken 指定的設定、哪些有臺灣的產狀根據、哪些是【假設】：SPEC 附錄 B「島的地質設定」。

local D = {}

-- 鎬的等級＝物品的 pick 群組值（屬性用資料定義，不比名字）：1 石鎬、2 銅鎬、3 鐵鎬。
-- 之後別的任務做出來的鎬，只要在物品上寫 groups.pick = 等級，這裡就自動接上。
-- 值＝同一格礦用這一級的鎬要花的工時倍數（石鎬＝1）【假設：沒有找到可引用的比較數字】
D.PICK_TIME = { [1] = 1, [2] = 0.7, [3] = 0.5 }
D.PICK_ZH = { [1] = "石鎬", [2] = "銅鎬", [3] = "鐵鎬" }

-- 每一種礦一列。欄位（單位寫在名字上）：
--   id          物品 island_items:<id>、礦點方塊 island_nodes:ore_<id>
--   zh          礦的叫法；site_zh＝那一處地方的叫法（方塊的名字）；also＝對象欄裡也認的叫法
--   seen        「看到」欄怎麼講那一處（後面接方位與遠近）
--   look        看起來怎樣（通則）；where_zh＝島上哪一帶有（通則）
--   item_zh     挖下來的東西的名字（括號裡是一份多大）；item_kg＝一份幾公斤；stack＝一疊最多幾份
--   level       挖得動的最低等級：0＝空手，1＝要鎬（石鎬就行）
--   mins        挖完一格要幾模擬分鐘（空手，或石鎬；鎬越好越快，見 PICK_TIME）
--   n           一格挖完得到幾份；挖完那一格就沒有了，不會再生
--   spent       挖完之後那一格變成什麼方塊（沒寫＝挖掉、留下一個坑）
--   base        貼圖的底（礦是長在哪種地面上的：stone／gravel／dirt）
--   metal_zh、metal_frac  給冶煉的任務用：一公斤礦石煉得出幾公斤什麼（這裡只是擺數字，煉的規則不在這個檔）
D.ORES = {
	{ id = "iron_ore", zh = "褐鐵礦", site_zh = "褐鐵礦露頭", also = { "鐵礦石", "鐵礦" },
		seen = "一處褐鐵礦露頭", look = "黃褐到鏽紅色、一塊塊鬆鬆的土狀石頭，摸了手上沾一層黃褐色的粉",
		where_zh = "山頂火口外緣的岩坡上",
		item_zh = "鐵礦石（一塊）", item_kg = 5, stack = 20,
		level = 1, mins = 60, n = 4, base = "stone",
		-- 礦石到打好的鐵料 6.25%＝煉鐵那條鏈實際的產率（SPEC §4.6.1：一爐 30 公斤礦石平均得粗鐵 3.75 公斤、
		-- 鍛實剩一半；人力鼓風的小爐。Sauder & Williams 2002 熟手全流程的 21% 是上限）。puretest 釘住兩邊一致
		metal_zh = "鐵料", metal_frac = 0.0625 },
	{ id = "copper_ore", zh = "銅礦", site_zh = "銅礦露頭", also = { "銅礦石", "孔雀石", "自然銅" },
		seen = "一處銅礦露頭", look = "灰褐的岩石上一片片翠綠色的鏽斑，裂縫裡夾著紅銅色的小粒",
		where_zh = "山頂火口外側的山腰岩坡上，跟石英脈長在一起",
		item_zh = "銅礦石（一塊）", item_kg = 5, stack = 20,
		level = 1, mins = 90, n = 4, base = "stone",
		metal_zh = "銅", metal_frac = 0.15 }, -- 【假設：手揀的氧化帶礦石含銅一成五】
	{ id = "quartz", zh = "石英", site_zh = "石英脈", also = {},
		seen = "一條石英脈", look = "岩石裡一道乳白色、半透明的硬石頭",
		where_zh = "山頂火口外側的山腰岩坡上，跟銅礦長在一起",
		item_zh = "石英（一塊）", item_kg = 0.2, stack = 60,
		level = 1, mins = 120, n = 5, base = "stone" },
	{ id = "jade", zh = "玉礦", site_zh = "玉礦露頭", also = {},
		seen = "一處玉礦露頭", look = "暗灰的石頭裡一帶墨綠到黃綠色、油亮細緻的石頭，很韌，敲不太碎",
		where_zh = "四條溪上游的溪岸邊",
		item_zh = "玉石（一塊）", item_kg = 2, stack = 20,
		level = 1, mins = 240, n = 1, base = "stone" },
	{ id = "sulfur", zh = "硫磺", site_zh = "硫磺地", also = { "磺土", "磺花" },
		seen = "一片硫磺地", look = "灰白色的地面上結著一層鮮黃色的硬殼，有刺鼻的臭味",
		where_zh = "山頂火口緣外、噴氣孔周圍",
		item_zh = "硫磺（一斤）", item_kg = 0.6, stack = 99,
		level = 0, mins = 30, n = 3, base = "gravel" },
	{ id = "niter_earth", zh = "硝土", site_zh = "岩洞裡的硝土", also = {},
		seen = "岩洞地上的一層硝土", look = "乾燥岩洞地上一層鬆鬆的淺褐色乾土，表面泛著白霜一樣的細末",
		where_zh = "山腰岩壁上淋不到雨的岩洞裡",
		item_zh = "硝土（一筐）", item_kg = 5, stack = 20,
		level = 0, mins = 30, n = 4, base = "dirt" },
	{ id = "gold_ore", zh = "砂金", site_zh = "含金砂的溪床", also = { "金砂", "淘金" },
		seen = "一段含金砂的溪床", look = "溪底的砂礫裡夾著一點一點黃亮的細粒",
		where_zh = "四條溪中游的溪底",
		item_zh = "金砂（一錢）", item_kg = 0.00373, stack = 99, -- 一錢＝3.73 公克
		level = 0, mins = 120, n = 1, base = "gravel", spent = "island_nodes:gravel" },
}

-- 石頭地（地形上露出來的岩石）：同一套挖法，挖下來的是石塊。露在外面的那一格才挖得到
D.ROCK = { id = "rock", node = "island_nodes:stone", zh = "石頭地", also = { "石頭", "岩石", "安山岩" },
	look = "山上高處露出來的整片岩石", where_zh = "山上高處",
	note_zh = "挖不了井，也整不成田", -- 通則那一條多講的一句（井挖在土、草、沙、碎石上；田只整得了土、草、沙、焦地）
	item = "island_items:stone", level = 1, mins = 120, n = 4 }

-- 噴氣孔：看得到、挖不動、不產東西（周圍那一圈硫磺地才是礦）
D.FUMAROLE = { id = "fumarole", node = "island_nodes:fumarole", zh = "噴氣孔",
	seen = "一個噴氣孔", seen_tail = "，嘶嘶冒著白氣，有刺鼻的臭味",
	look = "岩地上一個洞，不停冒出白氣，有刺鼻的臭味；洞口周圍的地面結著黃色的硫磺",
	where_zh = "山頂火口緣外，東南西北各一個",
	steam_every_s = 2 } -- 每幾真實秒冒一次白氣（畫面效果）

return D
