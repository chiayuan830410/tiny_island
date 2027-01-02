-- 拿東西打（SPEC §3.5.1「拿來打」、§4.1 受傷與失血）：每樣東西打起來怎樣，由它的屬性算，
-- 不是每樣東西手寫一個殺傷力。屬性＝重量（island_items.KG）加上這張表的三欄：
--   len    握著揮的時候，手到打中的那一端有多長（公尺）【假設：照常見的尺寸】
--   edge   有利刃（砍得出口子）
--   point  有尖（刺得進去）
--   sharp  利度 0..1（有刃或有尖的才有）：刃是做來幹什麼的（劍是砍人的長薄刃，最利；刀次之；
--          斧頭是劈木頭的厚刃；鋤頭是翻土的鈍刃）× 材質（同一種東西鐵的比石的利）【假設，見 SPEC 附錄 D】。
--          砍、刺的傷由利度和力道一起決定（island_body.strike_of）：重的不一定傷得重，利的才是
-- 兩個都沒有＝鈍的。軟的、散的東西（布、繩、一袋米、肉）不在這張表，列在 SOFT：
-- 拿它打人跟徒手一樣（打中的是手）。每樣拿得起來的東西一定在兩張表的其中一張（自動測試核對）。
-- 這個檔只有資料和算數，不碰世界。
local P = "island_items:"
island_items.STRIKE = {
	[P .. "stone_sword"] = { len = 0.6, edge = true, point = true, sharp = 0.9 },
	[P .. "knife"] = { len = 0.25, edge = true, point = true, sharp = 0.85 },
	[P .. "axe"] = { len = 0.7, edge = true, sharp = 0.6 },
	[P .. "stone_axe"] = { len = 0.6, edge = true, sharp = 0.5 },
	[P .. "sharp_stone"] = { len = 0.1, edge = true, sharp = 0.5 },
	[P .. "sharp_bamboo"] = { len = 1.0, point = true, sharp = 0.5 },
	[P .. "stone_pick"] = { len = 0.6, point = true, sharp = 0.4 },
	-- 煉鐵與打鐵（SPEC §4.6.1）：長度、利度都沒有量過【假設】。鎬有尖；鎚、夾、鐵塊、礦塊是鈍的
	[P .. "iron_pick"] = { len = 0.9, point = true, sharp = 0.5 },
	[P .. "iron_hammer"] = { len = 0.4 },
	[P .. "stone_hammer"] = { len = 0.6 },
	[P .. "iron_tongs"] = { len = 0.5 },
	[P .. "tongs"] = { len = 0.5 },
	[P .. "iron_bloom"] = { len = 0.08 },
	[P .. "iron_bar"] = { len = 0.05 },
	[P .. "copper_ingot"] = { len = 0.05 },
	[P .. "gold_ingot"] = { len = 0.02 },
	[P .. "slag"] = { len = 0.2 },
	[P .. "iron_ore_roasted"] = { len = 0.12 },
	[P .. "hoe"] = { len = 1.2, edge = true, sharp = 0.3 },
	[P .. "iron_pot"] = { len = 0.35 },
	[P .. "flint_steel"] = { len = 0.08 },
	[P .. "god_statue"] = { len = 0.3 },
	[P .. "log"] = { len = 1.0 },
	[P .. "branches"] = { len = 0.8 },
	[P .. "charred_wood"] = { len = 0.3 },
	[P .. "bamboo_pole"] = { len = 1.0 },
	[P .. "bamboo_tube_empty"] = { len = 0.3 },
	[P .. "handle"] = { len = 0.5 },
	[P .. "mortar"] = { len = 0.4 },
	[P .. "rammer"] = { len = 1.2 },
	[P .. "stone"] = { len = 0.12 },
	-- 礦石一塊（SPEC §3.5.4）：拳頭大的石頭，長度沒有量過【假設】
	[P .. "iron_ore"] = { len = 0.15 },
	[P .. "copper_ore"] = { len = 0.15 },
	[P .. "quartz"] = { len = 0.06 },
	[P .. "jade"] = { len = 0.12 },
	-- 珊瑚石一塊跟石塊一樣重，長度比照石塊【假設】
	[P .. "coral_stone"] = { len = 0.12 },
	[P .. "coconut"] = { len = 0.2 },
	-- 工具壞了留下的東西（SPEC §4.6）：沒有柄的鐵頭握在手裡，比裝了柄的短；利度照原本那把【假設】
	[P .. "axe_head"] = { len = 0.15, edge = true, sharp = 0.6 },
	[P .. "hoe_head"] = { len = 0.2, edge = true, sharp = 0.3 },
	[P .. "knife_blade"] = { len = 0.2, edge = true, point = true, sharp = 0.85 },
	[P .. "broken_handle"] = { len = 0.25 },
	[P .. "scrap_iron"] = { len = 0.1 },
	[P .. "fire_steel"] = { len = 0.08 },
	-- 枯枝一把細枝、火鑽的鑽桿：長度沒有量過【假設】
	[P .. "deadwood"] = { len = 0.5 },
	[P .. "fire_drill"] = { len = 0.4 },
	[P .. "iron_pot_cracked"] = { len = 0.35 },
	-- 牛車的零件（一個人背不動，照資料仍要有一筆）：板輪直徑約五尺、車架含轅【長度是假設】
	[P .. "cart_wheel"] = { len = 1.6 },
	[P .. "cart_frame"] = { len = 3.0 },
	-- 陶器、磚瓦、玻璃（SPEC §4.5）：燒成的、晾乾的都是硬的鈍物；長度【假設：照常見的尺寸】。
	-- 打了會不會破沒做（陶器摔破列在以後再做）
	[P .. "clay_pot"] = { len = 0.35 },
	[P .. "clay_jar"] = { len = 0.4 },
	[P .. "clay_bowl"] = { len = 0.15 },
	[P .. "glass_bottle"] = { len = 0.25 },
	[P .. "glass"] = { len = 0.2 },
	[P .. "brick"] = { len = 0.2 },
	[P .. "brick_dry"] = { len = 0.2 },
	[P .. "roof_tile"] = { len = 0.3 },
	[P .. "roof_tile_dry"] = { len = 0.3 },
	[P .. "pot_clay_dry"] = { len = 0.35 },
	[P .. "jar_dry"] = { len = 0.4 },
	[P .. "bowl_dry"] = { len = 0.15 },
	[P .. "potsherd"] = { len = 0.1 },
	-- 骨與角（SPEC §3.5.3 獸皮骨角）：長骨、鹿角是硬的鈍物，骨錐有尖；長度、利度沒有量過【假設】。
	-- 骨針、骨魚鉤太小，握在手裡打人跟徒手一樣，列在軟的那張表
	[P .. "bone"] = { len = 0.3 },
	[P .. "antler"] = { len = 0.4 },
	[P .. "bone_awl"] = { len = 0.12, point = true, sharp = 0.4 },
	-- 木板、木提桶（SPEC §4.5 第三批）：硬的鈍物；長度【假設：劈開的一片板約一公尺、桶高約三十公分】
	[P .. "plank"] = { len = 1.0 },
	[P .. "wooden_bucket"] = { len = 0.3 },
}
island_items.SOFT = {}
for _, n in ipairs({ "waterskin_empty", "fishing_net", "rice", "cooked_rice", "fruit", "salt", "cloth", "rope",
	"feather", "sinew", "fat", "rawhide", "leather", "leather_thong", "bone_needle", "bone_hook", "glue",
	"clay", "sand", "pot_clay_raw", "jar_raw", "bowl_raw", "brick_raw", "roof_tile_raw",
	"ramie_root", "ramie_stem", "ramie_fiber", "thread", "cloth_strip", "clothes", "net_panel",
	"dirt_pile", "peanut_oil", "shell", "lime", "salt_crude", "bellows", "iron_ore_crushed", "copper_ore_crushed", "gold_coin", "charcoal", "sulfur", "niter_earth", "gold_ore", "paddy", "fiber", "rattan", "thatch", "terminalia_nut", "pandanus_fruit", "peanut", "egg", "taro", "sweet_potato" }) do
	island_items.SOFT[P .. n] = true
end
-- 獸皮是軟的（整張生皮）
for _, h in ipairs(island_items.HIDES) do
	island_items.SOFT[h.item] = true
end
-- 吃的東西都是軟的（椰子例外，已經在上面）
for _, f in ipairs(island_items.FOOD) do
	if not island_items.STRIKE[f.name] then
		island_items.SOFT[f.name] = true
	end
end
-- 裝著水的容器跟空的那一個是同一件東西（重量不同，由 KG 算）
for name, w in pairs(island_items.WATER_ITEM) do
	island_items.STRIKE[name] = island_items.STRIKE[w.c.empty]
	island_items.SOFT[name] = island_items.SOFT[w.c.empty]
end
-- 能拿來包傷口的東西（SPEC §4.3 止血）：用掉一件
island_items.DRESSING = { [P .. "cloth"] = true }

-- 拿在手上的構件（木柱、牆片…）：又大又重的硬東西【假設：一律當一公尺長的鈍物】
local PART_LEN_M = 1.0

-- 這樣東西拿來打的屬性：{ kg, len, edge, point, sharp }；軟的東西＝nil（跟徒手一樣）；
-- 第二個回傳值＝這樣東西有沒有資料（沒有＝漏填，自動測試會抓）
function island_items.strike_props(name)
	local s = island_items.STRIKE[name]
	-- 構件＝island_nodes 的方塊，或別處註冊、資料上是構件的（開局的貨箱沿用舊名 island_items:crate）
	local ndef = core.registered_nodes[name]
	local is_part = name:find("^island_nodes:") or (ndef and (ndef.groups.buildpart or 0) > 0)
	if not s and not island_items.SOFT[name] and is_part then
		s = { len = PART_LEN_M }
	end
	if s then
		return { kg = island_items.kg(name), len = s.len, edge = s.edge, point = s.point, sharp = s.sharp }, true
	end
	return nil, island_items.SOFT[name] == true
end

-- 通則用的一句：拿這樣東西打（attack）會怎樣。只講傷的類別、會不會流血；
-- 不講力道多大——那等於給角色一張武器排行（第一原則：不暗示行為）
function island_items.strike_line(name)
	local props = island_items.strike_props(name)
	if not props then
		return nil
	end
	local _, kinds = island_body.strike_of(props)
	local how = {}
	for _, k in ipairs(kinds) do
		how[#how + 1] = ({ blunt = "鈍的，打出來的是不流血的瘀傷", cut = "有刃，砍出來的是會流血的口子", stab = "有尖，刺出來的是又深又會流血的傷" })[k]
	end
	return "拿來打（attack，with 寫它的編號）：" .. table.concat(how, "；")
end
