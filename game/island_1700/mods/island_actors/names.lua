-- 東西的叫法（回報、快照、紀錄裡怎麼叫一樣物品）。
-- D70：動作的對象一律寫編號，原本這個檔「從對象欄的字認是哪一樣」的那一套（mentions、pick_named…）整個拿掉了。

-- 物品中文名（顯示與 target 解析用）。物品和方塊都在 registered_items 裡；
-- 不開遊戲的純計算測試只登記了其中一邊，所以兩邊都看
island_actors.item_zh = function(name)
	local def = core.registered_items[name] or core.registered_nodes[name]
	return (def and def.description and def.description ~= "" and def.description) or name
end

-- 去掉括號裡的份量、狀態（「生鹿肉（一塊）」→「生鹿肉」）
local function short_zh(name)
	return (island_actors.item_zh(name):gsub("（.*）", ""))
end
island_actors.short_zh = short_zh
