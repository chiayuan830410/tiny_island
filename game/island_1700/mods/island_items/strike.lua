-- 拿東西打（SPEC §3.5.1「拿來打」、§4.1 受傷與失血）：每樣東西打起來怎樣，由它的屬性算，
-- 不是每樣東西手寫一個殺傷力。屬性＝重量（island_items.KG）加上這張表的三欄：
--   len    握著揮的時候，手到打中的那一端有多長（公尺）【假設：照常見的尺寸】
--   edge   有利刃（砍得出口子）
--   point  有尖（刺得進去）
-- 兩個都沒有＝鈍的。軟的、散的東西（布、繩、一袋米、肉）不在這張表，列在 SOFT：
-- 拿它打人跟徒手一樣（打中的是手）。每樣拿得起來的東西一定在兩張表的其中一張（自動測試核對）。
-- 這個檔只有資料和算數，不碰世界。
local P = "island_items:"
island_items.STRIKE = {
	[P .. "axe"] = { len = 0.7, edge = true },
	[P .. "stone_axe"] = { len = 0.6, edge = true },
	[P .. "stone_pick"] = { len = 0.6, point = true },
	[P .. "stone_sword"] = { len = 0.6, edge = true, point = true },
	[P .. "knife"] = { len = 0.25, edge = true, point = true },
	[P .. "hoe"] = { len = 1.2, edge = true },
	[P .. "sharp_bamboo"] = { len = 1.0, point = true },
	[P .. "sharp_stone"] = { len = 0.1, edge = true },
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
	[P .. "coconut"] = { len = 0.2 },
}
island_items.SOFT = {}
for _, n in ipairs({ "waterskin_empty", "fishing_net", "rice", "cooked_rice", "fruit", "salt", "cloth", "rope",
	"dirt_pile", "paddy", "fiber", "rattan", "thatch", "terminalia_nut", "pandanus_fruit", "peanut", "egg", "taro", "sweet_potato" }) do
	island_items.SOFT[P .. n] = true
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
-- 拿在手上的構件（木柱、牆片…）：又大又重的硬東西【假設：一律當一公尺長的鈍物】
local PART_LEN_M = 1.0

-- 這樣東西拿來打的屬性：{ kg, len, edge, point }；軟的東西＝nil（跟徒手一樣）；
-- 第二個回傳值＝這樣東西有沒有資料（沒有＝漏填，自動測試會抓）
function island_items.strike_props(name)
	local s = island_items.STRIKE[name]
	if not s and not island_items.SOFT[name] and name:find("^island_nodes:") then
		s = { len = PART_LEN_M }
	end
	if s then
		return { kg = island_items.kg(name), len = s.len, edge = s.edge, point = s.point }, true
	end
	return nil, island_items.SOFT[name] == true
end

-- 通則用的一句：拿這樣東西打（attack）會怎樣。力道講成徒手的幾倍（四捨五入到半倍）
function island_items.strike_line(name)
	local props = island_items.strike_props(name)
	if not props then
		return nil
	end
	local dmg, kinds = island_body.strike_of(props)
	local bare = island_body.strike_of(nil)
	local how = {}
	for _, k in ipairs(kinds) do
		how[#how + 1] = ({ blunt = "鈍的，打出來的是瘀傷", cut = "有刃，砍出來的是會流血的口子", stab = "有尖，刺出來的是又深又會流血的傷" })[k]
	end
	local times = math.floor(dmg / bare * 2 + 0.5) / 2
	return "拿來打（attack，with 寫它）：" .. table.concat(how, "；") .. "；一下的力道大約是徒手的 "
		.. (("%.1f"):format(times):gsub("%.0$", "")) .. " 倍"
end
