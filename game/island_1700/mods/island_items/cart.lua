-- 牛車（SPEC §3.5.4）：清代臺灣的板輪牛車。這裡放的是「車」本身的資料與算法——
-- 載得了多少、牛拉得拉得動、走多快、方塊怎麼跟著挪。誰在牽、怎麼套牛在 island_actors/cart.lua。
-- 車上的東西跟貨箱同一套存法（island_items/crate.lua：存在方塊的 meta，跟著世界存檔）。

island_cart = {}

local NODE = "island_nodes:ox_cart"
island_cart.NODE = NODE

local JIN_KG = 0.6 -- 一斤幾公斤（跟船貨表、通則同一個換算）

-- 可調的數字集中在這裡。出處與【假設】：SPEC §3.5.4 的表、附錄 E「牛車」
local CART = {
	-- 載重上限（公斤）：《諸羅縣志》卷八「一牛約運六、七百斤」，取上限 700 斤
	capacity_kg = 700 * JIN_KG,
	-- 牛拉車在平地走多快（公尺／模擬秒）：兩頭牛拉的牛車 3–4 km/h（Dennis 1999）；
	-- 耕作中的牛實測平均 1.03 m/s（英國 ODA R6609）
	ox_mps = 1.0,
	-- 牛長時間拉得出的力是體重的幾成：10–12%（FAO, Inns）取中間
	draught_frac = 0.11,
	-- 短時間硬拉能到長時間的幾倍【假設：文獻只說短時間拉得出更大的力，沒有查到倍數】
	burst = 2.0,
	-- 滾動阻力係數（車與貨每公斤要幾公斤的拉力）【假設：十九世紀驛馬車在土路 0.0385–0.073，
	-- 板輪、木軸、沒有路，取上限附近】
	crr = 0.07,
	-- 水最深到多少還過得去（公尺）【假設：輪高五尺許（約 1.6 m）、軸高約 0.8 m，取一格深】
	wade_m = 1.0,
	-- 量坡度時往前看多遠（公尺）
	grade_window_m = 8,
	-- 套牛、卸牛各要多久（模擬秒）【假設：查無】；牽起牛走養牲口那一套（husbandry.lua）
	yoke_s = 600, unyoke_s = 120,
}
island_cart.CART = CART

-- 這一格是不是牛車
function island_cart.is_cart(pos)
	return core.get_node(pos).name == NODE
end

-- r 公尺內最近的牛車（可以給 want(pos) 只挑符合條件的）
function island_cart.near(pos, r, want)
	return island_crate.near(pos, r, function(p)
		return island_cart.is_cart(p) and (not want or want(p))
	end)
end

-- 空車多重（公斤）：照組裝配方的材料加起來，不另外寫一個數
local function empty_kg()
	for _, r in ipairs(island_items.RECIPES) do
		if r.product == NODE then
			local kg = 0
			for name, n in pairs(r.ingredients) do
				kg = kg + island_items.kg(name) * n
			end
			return kg
		end
	end
	error("牛車沒有配方，算不出空車多重")
end
CART.empty_kg = empty_kg()
island_items.KG[NODE] = CART.empty_kg

-- 車上還放得下多少：跟箱籃架櫃同一套（island_crate.room_kg／fits 讀方塊的 _store.kg）
function island_cart.free_kg(pos)
	return island_crate.room_kg(pos)
end
function island_cart.fits(pos, itemname)
	return island_crate.fits(pos, itemname)
end

-- 牛拉不拉得動、走多快（純計算）。
--   load_kg 車上的貨；grade 坡度（上坡為正；升高÷水平距離）；ox_kg 牛的體重
-- 要的拉力＝（空車＋貨）×（滾動阻力＋坡度）；下坡是牛往後撐住車，一樣算力。
-- 回傳 速度（公尺／模擬秒）；拉不動（或撐不住）回傳 nil, "up"／"down"
function island_cart.pull(load_kg, grade, ox_kg)
	local need = (CART.empty_kg + load_kg) * (CART.crr + grade)
	local sustain = CART.draught_frac * ox_kg
	if math.abs(need) > sustain * CART.burst then
		return nil, need > 0 and "up" or "down"
	end
	-- 超過長時間拉得出的力：功率不變，力大了就慢
	return CART.ox_mps * math.min(1, sustain / math.max(math.abs(need), 1e-6))
end

-- 這個載重、這頭牛，最陡上得去的坡度（通則和測試用）
function island_cart.max_grade(load_kg, ox_kg)
	return CART.draught_frac * ox_kg * CART.burst / (CART.empty_kg + load_kg) - CART.crr
end

-- 把牛車從 from 挪到 to（車上的東西跟著走）。車佔掉的那一格原本是什麼（草、淺水）記在車上，車走了放回去。
-- yaw＝車頭朝哪（弧度；沒給就不轉）。挪不了（to 那格站著別的實心東西）回傳 false
function island_cart.move(from, to, yaw)
	if not island_cart.is_cart(from) then
		return false
	end
	if vector.equals(from, to) then
		return true
	end
	local there = core.get_node(to)
	local tdef = core.registered_nodes[there.name]
	if not tdef or tdef.walkable then
		return false
	end
	local node = core.get_node(from)
	local meta = core.get_meta(from)
	local tbl = meta:to_table()
	local under = meta:get_string("under")
	-- 先放回原本那一格，再到新的那一格（順序反了，兩格相鄰時水會先流進來）
	core.set_node(from, under ~= "" and core.deserialize(under) or { name = "air" })
	if yaw then
		node.param2 = core.dir_to_facedir(core.yaw_to_dir(yaw))
	end
	core.set_node(to, node)
	local nmeta = core.get_meta(to)
	nmeta:from_table(tbl)
	nmeta:set_string("under", there.name ~= "air" and core.serialize({ name = there.name, param2 = there.param2 }) or "")
	return true
end

-- 通則裡牛車那一條的第一句（數字從上面的資料印）
island_items.USE[NODE] = ("套上長成的水牛、由人牽著走的車；東西放上去（put_down，to 寫牛車的編號），從車上拿（pick_up，target 寫「牛車上」那一行的編號）；"
	.. "最多載約 %d 斤；套車（yoke，target 寫手上用繩子牽著的那頭長成的水牛，to 寫牛車）；"
	.. "卸車（unyoke，target 寫牛車），牛還牽在手上、車停在原地；牽著車走得比空手慢，載得越重越慢、越上不了坡，"
	.. "水深過一格、一格高以上的坎、樹擠得沒有兩步寬的地方都過不去；車搬不動、拆不了")
	:format(CART.capacity_kg / JIN_KG + 0.5)
island_items.USE["island_items:cart_wheel"] = "整片木板拼成的實心車輪，兩個加上車架組成牛車；很重，一個人背不動"
island_items.USE["island_items:cart_frame"] = "牛車的軸、兩根轅和套牛的軛；加上兩個車輪組成牛車；很重，一個人背不動"

-- 載重上限寫在方塊的 _store 上（東西是放在車「上」）：放、拿、看內容都走 island_crate 那一套
core.override_item(NODE, { _store = { kg = CART.capacity_kg, on = true } })
