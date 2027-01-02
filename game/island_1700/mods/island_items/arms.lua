-- 弓箭、劍、護甲、火藥與鳥槍（SPEC §3.5.1「射的東西」「護甲」「火藥與鳥槍」、§4.1 受傷與失血、§4.3 攻擊）。
-- 這個檔只有物品、資料表、配方和算數，不碰世界（純計算測試也載得進來）。
-- 打與受傷沿用既有的那一套：劍進 STRIKE 表（strike.lua）、箭與彈丸射中走 island_body.hit、
-- 護甲是 island_body.hit 的一個輸入（哪個部位、哪一類的傷減幾成）。規則在 island_actors/fight.lua。
-- 每個數字的出處與哪些是【假設】：SPEC §3.5.1 與附錄 D「弓箭、劍、護甲」。

local P = "island_items:"
local item = island_items.item

-- 新物品一律先借相近的縮圖、列進 ICON_PENDING（SPEC §10 物品縮圖；畫好一張就從這裡自動接上）
local function add(id, desc, borrow, stack, groups, kg, use)
	item(id, desc, borrow, stack, groups)
	island_items.KG[P .. id] = kg
	island_items.USE[P .. id] = use
	if not island_items.own_icon(P .. id) then
		island_items.ICON_PENDING[P .. id] = true
	end
end

-- ------------------------------------------------------------------
-- 射的東西（弓；火繩槍之後加一列就接得上）
-- ------------------------------------------------------------------
-- 一種射的東西一列。射出去的那一發怎麼傷人、傷動物，跟拿東西打是同一個模型（island_body.strike_of）：
-- 只是力道不是手揮出來的，而是這張表給的（energy_j），尖不尖照那一發自己的利度（STRIKE 的 sharp）。
--   ammo        用哪一類的東西當一發（物品群組；箭＝arrow）
--   verb／unit  回報用的字（「射了 3 箭」「射中身上」）
--   energy_j    一發離手時的動能（焦耳）。弓：Pontzer 等 2017 量 Hadza 獵人的單體木弓，箭的動能 36.9 ± 13.4 J
--               （拉力約 70 磅、箭速 45 m/s）；竹弓沒有量測，借這個數【假設】。飛行途中掉多少沒算
--   pierce      一發的傷再乘幾倍：箭細，整支的力道集中在鏃尖上，穿得比手刺的深
--               【假設：定成鐵鏃箭一箭約等於刀刺一下（約 1.1 個單位）；沒有能換算的文獻】
--   spread_rad  瞄不準的程度：落點的散布（一個標準差）佔距離的幾成（弧度）【假設：逐箭命中率查無】
--   range_m     超過這麼遠不放（公尺）【假設：Hadza 的實驗靶距 15、30、50 公尺，取最遠的】
--   draw_s      搭一發、拉開、瞄、放要多久（模擬秒）【假設】
--   break_hit／break_miss  射中、沒射中時這一發折損的機率（0～1）【假設】；沒折的落在地上，撿得回來
--   miss_past_m 沒射中的那一發落在目標後面多遠（公尺）【假設】
--   thrown      擲出去的就是它自己（鏢槍）：不另外要彈藥，擲一支少一支
--   hold_zh     不放的時候回報的結尾（「沒放箭」「沒擲」）
--   two_hands   用它的時候兩手都佔著：拿在手上才擋的護具（木盾）這時候擋不了
-- 弩：1700 年臺灣的方志沒有弩（查無），數字全是【假設】——比弓有力、好瞄、上弦慢；用的是同一種箭【假設】。
-- 鏢槍：《諸羅縣志》卷八「鏢鎗，桿長五尺許，疏可及三、四十步」（一步五尺，約 48–64 公尺）；
-- 動能【假設：0.8 公斤、約 13 m/s】、散布、折損【假設】；桿粗，不另外乘穿得深的倍數
island_items.RANGED = {
	[P .. "bow"] = { ammo = "arrow", verb = "射", unit = "箭", hold_zh = "沒放箭", two_hands = true,
		energy_j = 37, pierce = 2.0, spread_rad = 0.02, range_m = 50, draw_s = 6,
		break_hit = 0.3, break_miss = 0.15, miss_past_m = 5 },
	[P .. "crossbow"] = { ammo = "arrow", verb = "射", unit = "箭", hold_zh = "沒放箭", two_hands = true,
		energy_j = 50, pierce = 2.0, spread_rad = 0.015, range_m = 50, draw_s = 15,
		break_hit = 0.3, break_miss = 0.15, miss_past_m = 5 },
	[P .. "javelin"] = { thrown = true, verb = "擲", unit = "支", hold_zh = "沒擲",
		energy_j = 70, pierce = 1.0, spread_rad = 0.03, range_m = 50, draw_s = 4,
		break_hit = 0.1, break_miss = 0.05, miss_past_m = 3 },
	-- 火繩槍、石英鳥槍（D66、D67）：同一張表另外兩列。數字全部來自 SPEC §3.5.1「火藥與鳥槍」數字表。
	-- gun＝走火藥那一套（火藥、彈丸、點火、淋雨、槍響）；彈丸不折、不掉在地上。
	-- ignite＝點火靠什麼：matchcord＝身上點著的火繩；quartz＝身上的石英（石英不扣）。
	-- 乾天石英點不著的機會 0、淋雨沒遮蔽 0.5【假設】；火繩槍淋雨沒遮蔽不能放（不擲骰）
	[P .. "matchlock"] = { ammo = "shot", verb = "放", unit = "發", hold_zh = "沒放", two_hands = true,
		gun = true, ignite = "matchcord", ammo_lack = "彈丸",
		energy_j = 130, pierce = 2.0, spread_rad = 0.03, range_m = 60, draw_s = 20,
		break_hit = 0, break_miss = 0, miss_past_m = 0, hear_m = 200 },
	[P .. "quartz_musket"] = { ammo = "shot", verb = "放", unit = "發", hold_zh = "沒放", two_hands = true,
		gun = true, ignite = "quartz", ammo_lack = "彈丸",
		energy_j = 130, pierce = 2.0, spread_rad = 0.03, range_m = 60, draw_s = 20,
		break_hit = 0, break_miss = 0, miss_past_m = 0, hear_m = 200,
		dry_misfire = 0, rain_misfire = 0.5 },
}

-- 槍的點火與淋雨（SPEC §3.5.1「火藥與鳥槍」）。純計算：淋雨沒遮蔽由呼叫端算好再傳進來。
-- 回傳：nil＝這一種天氣不能放（火繩槍淋雨）；數字＝點不著的機會（0＝不擲失敗）
function island_items.gun_misfire_p(ranged, raining_unsheltered)
	if not ranged or not ranged.gun then
		return 0
	end
	if ranged.ignite == "matchcord" then
		-- Lua 的 and／or 傳不出 nil：淋雨不能放必須用 if，不然會變成 0（當成可以放）
		if raining_unsheltered then
			return nil
		end
		return 0
	end
	if raining_unsheltered then
		return ranged.rain_misfire or 0
	end
	return ranged.dry_misfire or 0
end

-- 火藥包、火藥桶炸到的格子：擺著的那一格，加上六個面鄰格（SPEC【假設】；這一版沒有現成的鄰格函式）
function island_items.blast_cells(at)
	local out = { vector.new(at) }
	for _, d in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
		out[#out + 1] = vector.offset(at, d[1], d[2], d[3])
	end
	return out
end

-- 這一炸打中時的屬性：只給力道，不另乘穿得深，沒有刃也沒有尖 → 鈍傷（SPEC【假設】）
function island_items.blast_props(energy_j)
	return { energy_j = energy_j }
end
-- 目標有多大：當成一個圓，半徑＝size_k × 體重（公斤）的立方根（公尺）
-- 【假設：60 公斤的人軀幹約半徑 0.25 公尺；動物照同一條式子縮放】
island_items.SHOT = { size_k = 0.064 }

-- 這一發射不射得中的機率：落點是二維常態散布，目標是一個圓 → 1 − exp(−(半徑 ÷ (散布 × 距離))² ÷ 2)。
-- 離得越遠越不容易中、目標越小越不容易中；不分目標在動不在動【假設】
function island_items.shot_hit_p(ranged, dist_m, target_kg)
	local r = island_items.SHOT.size_k * (target_kg or 0) ^ (1 / 3)
	local sigma = ranged.spread_rad * math.max(dist_m, 0.5)
	return 1 - math.exp(-(r / sigma) ^ 2 / 2)
end

-- 這一發打中時的屬性（給 island_body.strike_of／hit）：力道照射的東西，尖與利度照那一發自己的資料
function island_items.shot_props(launcher, ammo)
	local r, s = island_items.RANGED[launcher], island_items.STRIKE[ammo]
	return { kg = island_items.kg(ammo), len = 0, point = true, sharp = s.sharp, energy_j = r.energy_j, pierce = r.pierce }
end

-- 某一樣東西是不是哪一類的一發（箭）
function island_items.is_ammo(name, kind)
	local def = core.registered_items[name]
	return def and def.groups and (def.groups[kind] or 0) > 0 or false
end

-- 通則用的一句：拿這樣東西射會怎樣（數字全部從上面那一列印）
function island_items.ranged_line(name)
	local r = island_items.RANGED[name]
	if not r then
		return nil
	end
	if r.thrown then
		return ("拿來%s（attack，with 寫它）：站在原地一%s一%s%s出去，不追上去，%s一%s身上就少一%s；要看得到對方；"
			.. "離得越遠、對方個頭越小越不容易%s中，超過約 %d 公尺不%s；%s一%s約 %d 秒；%s中的是刺傷；"
			.. "%s出去的有的折了，沒折的落在對方那邊的地上，撿得回來")
			:format(r.verb, r.unit, r.unit, r.verb, r.verb, r.unit, r.unit, r.verb, r.range_m, r.verb,
				r.verb, r.unit, r.draw_s, r.verb, r.verb)
	end
	-- 槍：講火藥、彈丸，不講箭。動作的字是「放」，打中／沒打中寫「打」（SPEC §3.5.1「火藥與鳥槍」）
	if r.gun then
		local ignite = r.ignite == "matchcord" and "身上要有點著的火繩" or "身上要有石英"
		local rain = r.ignite == "matchcord" and "淋著雨、頭上沒有遮蔽不能放"
			or "淋著雨、頭上沒有遮蔽時有時點不著"
		return ("拿來%s（attack，with 寫它；身上要有火藥、彈丸，%s）：站在原地一%s一%s放，不追上去；要看得到對方；"
			.. "離得越遠、對方個頭越小越不容易打中，超過約 %d 公尺不放；裝填到放約 %d 秒；"
			.. "打中的是刺傷；彈丸不掉在地上、撿不回來；身上有好幾種彈丸時，"
			.. "with 裡也寫了哪一種就用那一種，沒寫就用身上排在最前面的那一種；%s")
			:format(r.verb, ignite, r.unit, r.unit, r.range_m, r.draw_s, rain)
	end
	return ("拿來%s（attack，with 寫它；身上要有箭）：站在原地一%s一%s放，不追上去；要看得到對方；"
		.. "離得越遠、對方個頭越小越不容易%s中，超過約 %d 公尺不放；搭一%s、拉開到放出去約 %d 秒；"
		.. "%s中的是刺傷；%s出去的箭有的折了，沒折的落在對方那邊的地上，撿得回來；身上有好幾種箭時，"
		.. "with 裡也寫了哪一種就用那一種，沒寫就用身上排在最前面的那一種")
		:format(r.verb, r.unit, r.unit, r.verb, r.range_m, r.unit, r.draw_s, r.verb, r.verb)
end

-- 弓：竹弓身、弓背纏藤、苧麻弦（《臺海使槎錄》卷五〈北路諸羅番二・器用〉、《諸羅縣志》卷八）。重量、長度【假設】
add("bow", "竹弓", "bamboo_pole", 1, nil, 0.5,
	"竹子削的弓，弓背纏藤、苧麻線當弦；有箭才射得出去（attack，with 寫它）")
-- 箭：小竹當桿、傅翎（《諸羅縣志》卷八「小竹堅直……用為箭，傅以翎」）。箭鏃的材質就是這支箭的等級——
-- 利度填在 STRIKE（跟同材質的刀、尖石、骨錐、削尖的竹竿一致）。文獻的鏃只寫「銛利」「如鎗舌」，鏢鏃是鐵；
-- 骨、石、削尖的竹當鏃在 1700 年臺灣的文獻查無【假設：Ken 定的清單】。
-- arrow 群組＝能搭在弓上射的；一支的重量【假設：由 Hadza 箭的動能與箭速反推約 36 公克】
local ARROWS = {
	{ id = "arrow_bamboo", zh = "竹箭（削尖的，沒有鏃）", sharp = 0.5, use = "箭桿前端直接削尖的竹箭" },
	{ id = "arrow_bone", zh = "骨鏃箭", sharp = 0.4, use = "裝了骨頭磨的箭鏃的竹箭" },
	{ id = "arrow_stone", zh = "石鏃箭", sharp = 0.5, use = "裝了石片打的箭鏃的竹箭" },
	{ id = "arrow_iron", zh = "鐵鏃箭", sharp = 0.85, use = "裝了鐵打的箭鏃的竹箭" },
}
island_items.ARROWS = ARROWS
local ARROW_KG, ARROW_LEN_M = 0.035, 0.8
for _, a in ipairs(ARROWS) do
	add(a.id, a.zh, "sharp_bamboo", 60, { arrow = 1 }, ARROW_KG, a.use .. "；搭在弓上射（attack，with 寫弓）")
	island_items.STRIKE[P .. a.id] = { len = ARROW_LEN_M, point = true, sharp = a.sharp }
	island_items.FLAMMABLE[P .. a.id] = true
end
add("arrowhead_iron", "鐵箭鏃", "knife_blade", 60, nil, 0.03, "鐵打的箭鏃，綁在竹箭桿上就是鐵鏃箭")
island_items.STRIKE[P .. "arrowhead_iron"] = { len = 0.08, point = true, sharp = 0.85 }
-- 弓拿在手上揮是一根竹條（鈍的）；with 寫弓＝射，不是拿弓打（fight.lua）
island_items.STRIKE[P .. "bow"] = { len = 1.4 }
island_items.FLAMMABLE[P .. "bow"] = true
-- 弓用幾次會壞查無【假設：2000 發】
island_items.WEAR[P .. "bow"] = { per = "use", life = 2000, broken = "竹弓的弓身裂了，不能用了" }
-- 弩：木弩身、竹片弓、苧麻弦、鐵打的弩機。重量、長度、壽命【假設】
add("crossbow", "弩", "bamboo_pole", 1, nil, 2.5,
	"木頭削的弩身、竹片當弓、苧麻線當弦、鐵打的弩機；有箭才射得出去（attack，with 寫它）")
add("crossbow_trigger", "弩機", "knife_blade", 20, nil, 0.1, "鐵打的弩機，裝在弩身上扣弦、放弦")
island_items.STRIKE[P .. "crossbow"] = { len = 0.8 }
island_items.STRIKE[P .. "crossbow_trigger"] = { len = 0.08 }
island_items.FLAMMABLE[P .. "crossbow"] = true
island_items.WEAR[P .. "crossbow"] = { per = "use", life = 2000, broken = "弩的弓片裂了，不能用了" }
-- 鏢槍：竹桿、鐵鏢頭（《東番記》「鏢，竹棅鐵鏃，長五尺有咫，銛甚」）。重量【假設】；
-- 利度同刀（鐵打的尖）。with 寫它＝擲；不另外記磨損（折了就是沒了）
add("javelin", "鏢槍", "sharp_bamboo", 20, nil, 0.8, "竹桿裝了鐵鏢頭的鏢槍，擲出去的（attack，with 寫它）")
add("javelin_head", "鐵鏢頭", "knife_blade", 60, nil, 0.1, "鐵打的鏢頭，綁在竹桿上就是鏢槍")
island_items.STRIKE[P .. "javelin"] = { len = 1.6, point = true, sharp = 0.85 }
island_items.STRIKE[P .. "javelin_head"] = { len = 0.08, point = true, sharp = 0.85 }
island_items.FLAMMABLE[P .. "javelin"] = true

-- ------------------------------------------------------------------
-- 火藥與鳥槍（SPEC §3.5.1「火藥與鳥槍」；D66、D67、D68）
-- 份數是遊戲裡的一份，不是史料配比。攜帶重量照 SPEC 同一節的【假設】加總。
-- ------------------------------------------------------------------
-- 硝石一份跟硫磺、木炭同一份「一斤」；火藥一份＝三樣加總；火繩＝苧麻線＋硝石
local NITER_KG, POWDER_KG = 0.6, 1.8
local CORD_KG = 0.0375 + NITER_KG -- 苧麻線一團＋硝石一份
local SHOT_KG = 0.02
add("niter", "硝石", "salt", 60, nil, NITER_KG, "硝土熬出來的；配火藥、做火繩要用")
add("gunpowder", "火藥", "charcoal", 60, nil, POWDER_KG, "硝石、硫磺、木炭配成的；放槍、裝火藥包、做爆竹要用")
add("matchcord", "火繩", "rope", 20, nil, CORD_KG, "苧麻線泡過硝石的；點著了才能放火繩槍、點火藥包和爆竹（start_fire，對象寫「火繩」）")
add("matchcord_lit", "火繩（點著）", "rope", 20, nil, CORD_KG, "點著的火繩；放火繩槍、點引信要用它；淋到雨、頭上沒有遮蔽就滅")
add("shot_stone", "石丸", "stone", 60, { shot = 1 }, SHOT_KG, "石頭打的彈丸；裝在槍上放（attack，with 寫槍）")
add("shot_iron", "鐵丸", "scrap_iron", 60, { shot = 1 }, SHOT_KG, "鐵打的彈丸；裝在槍上放（attack，with 寫槍）")
-- 槍的攜帶重量用數字表 3 kg；§4.6.1 那一列的 1.5 kg 是打器物的含鐵量，跟劍同一欄
add("matchlock", "火繩槍", "bamboo_pole", 1, nil, 3,
	"鐵打的槍管、木頭槍托；要火藥、彈丸、點著的火繩才放得出去（attack，with 寫它）")
add("quartz_musket", "石英鳥槍", "bamboo_pole", 1, nil, 3,
	"鐵打的槍管、木頭槍托，火鐮做進槍裡；要火藥、彈丸、石英才放得出去（attack，with 寫它；石英不扣）")
-- 彈丸利度跟鐵鏃一樣 0.85（SPEC 數字表）；長度【假設：一顆小圓粒】
island_items.STRIKE[P .. "shot_stone"] = { len = 0.02, point = true, sharp = 0.85 }
island_items.STRIKE[P .. "shot_iron"] = { len = 0.02, point = true, sharp = 0.85 }
-- 槍拿在手上揮是一根長鐵管（鈍的）；with 寫槍＝放，不是拿槍打
island_items.STRIKE[P .. "matchlock"] = { len = 1.2 }
island_items.STRIKE[P .. "quartz_musket"] = { len = 1.2 }
island_items.SOFT[P .. "niter"] = true
island_items.SOFT[P .. "gunpowder"] = true
island_items.SOFT[P .. "matchcord"] = true
island_items.SOFT[P .. "matchcord_lit"] = true
island_items.FLAMMABLE[P .. "gunpowder"] = true
island_items.FLAMMABLE[P .. "matchcord"] = true
island_items.FLAMMABLE[P .. "matchcord_lit"] = true
island_items.FLAMMABLE[P .. "matchlock"] = true
island_items.FLAMMABLE[P .. "quartz_musket"] = true
-- 用壞：放 500 發（SPEC §4.6）；點不著、淋雨沒放不算
island_items.WEAR[P .. "matchlock"] = { per = "use", life = 500, broken = "火繩槍的槍管裂了，不能用了" }
island_items.WEAR[P .. "quartz_musket"] = { per = "use", life = 500, broken = "石英鳥槍的槍管裂了，不能用了" }
-- 擺得上地的成品：重量＝用掉的材料加總（SPEC【假設】）
local PACK, BARREL, CRACKER = "island_nodes:powder_pack", "island_nodes:powder_barrel", "island_nodes:firecracker"
island_items.KG[PACK] = POWDER_KG * 2 + 0.9 + CORD_KG -- 火藥×2＋空竹筒＋火繩
island_items.KG[BARREL] = POWDER_KG * 4 + 4.2 + CORD_KG -- 火藥×4＋陶罐＋火繩
island_items.KG[CRACKER] = POWDER_KG + 0.9 + CORD_KG -- 火藥×1＋空竹筒＋火繩
island_items.USE[PACK] = "可以擺在地上。擺好之後用點著的火繩點引信，引信燒完會炸，同一格與旁邊一格裡的人、動物會受傷。"
	.. "火碰到擺著的或掉在地上的也會炸，範圍和力道一樣。"
	.. "裝在開局貨箱、木箱、竹籃、布袋、竹架、木櫃、牛車裡的，那些東西燒掉時會掉在地上，再照地上的規則。整包拿得起來。"
island_items.USE[BARREL] = "可以擺在地上。擺好之後用點著的火繩點引信，引信燒完會炸，同一格與旁邊一格裡的人、動物會受傷。"
	.. "火碰到擺著的或掉在地上的也會炸，範圍和力道一樣，力道比火藥包大。"
	.. "裝在開局貨箱、木箱、竹籃、布袋、竹架、木櫃、牛車裡的，那些東西燒掉時會掉在地上，再照地上的規則。整桶拿得起來。"
island_items.USE[CRACKER] = "可以擺在地上。擺好之後用點著的火繩點引信，立刻響一聲，不傷人。"
	.. "火碰到擺著的，照竹搭的東西燒，一格燒十五分鐘。還沒燒到一半就弄熄，爆竹還在，不響。燒完才響，不傷人。"
	.. "掉在地上的，火碰到時若腳下那一格是空的或正在燒，會擺回那一格再燒；那一格有別的東西，就留在地上，這一次不燒、也不響。"
island_items.FLAMMABLE[PACK] = true
island_items.FLAMMABLE[BARREL] = true
island_items.FLAMMABLE[CRACKER] = true

-- 生火對象認這張表，不拿「火繩」兩個字去套「火繩槍」（SPEC §3.5.1 點火繩）。
-- 順序固定：對象寫了好幾樣時照這個順序看，不靠 pairs
island_items.POWDER_FIRE = {
	{ kind = "cord", names = { "火繩", "火繩（點著）" },
		items = { "island_items:matchcord", "island_items:matchcord_lit" } },
	{ kind = "blast", names = { "火藥包" }, node = PACK, zh = "火藥包" },
	{ kind = "blast", names = { "火藥桶" }, node = BARREL, zh = "火藥桶" },
	{ kind = "bang", names = { "爆竹", "煙火" }, node = CRACKER, zh = "爆竹" },
}
island_items.POWDER_FIRE_IDS = {
	["island_items:matchcord"] = true,
	["island_items:matchcord_lit"] = true,
	[PACK] = true,
	[BARREL] = true,
	[CRACKER] = true,
}
-- 火碰到會立刻炸的（一份火藥、火繩、槍只是燒掉）
island_items.POWDER_BLAST_IDS = { [PACK] = true, [BARREL] = true }
island_items.POWDER_BANG_IDS = { [CRACKER] = true }

function island_items.powder_fire_plain()
	local out = {}
	for _, row in ipairs(island_items.POWDER_FIRE) do
		for _, n in ipairs(row.names) do
			out[#out + 1] = n
		end
	end
	return out
end

-- ------------------------------------------------------------------
-- 劍（Ken：「只做石頭、木頭、鐵、銅的劍」「劍最利，砍人最強」）。石劍在 init.lua／strike.lua
-- ------------------------------------------------------------------
-- 利度：鐵 1.0 ＞ 銅 0.95 ＞ 石 0.9（同一種東西鐵的最利）；木劍沒有刃口，是鈍的。
-- 鐵劍的長度照《皇朝禮器圖式》卷十五的佩刀（刃長二尺二寸，約 0.7 公尺；通長二尺六寸四分）；重量該書沒寫【假設】
add("iron_sword", "鐵劍", "stone_sword", 1, { cut = 1, steel = 1 }, 1.2,
	"鐵打的長刃，有刃有尖（attack 的 with 寫它）")
add("copper_sword", "銅劍", "stone_sword", 1, { cut = 1 }, 1.2,
	"銅打的長刃，有刃有尖（attack 的 with 寫它）")
add("wooden_sword", "木劍", "handle", 1, nil, 0.6, "木頭削成劍的樣子，沒有刃口")
island_items.STRIKE[P .. "iron_sword"] = { len = 0.8, edge = true, point = true, sharp = 1.0 }
island_items.STRIKE[P .. "copper_sword"] = { len = 0.7, edge = true, point = true, sharp = 0.95 }
island_items.STRIKE[P .. "wooden_sword"] = { len = 0.7 }
island_items.FLAMMABLE[P .. "wooden_sword"] = true
-- 劍只拿來打，照揮中的次數算。用得了幾下查無【假設：鐵 5000、銅 2000、木 200；石劍 1000（wear.lua）】。
-- 壞了留下的金屬【假設：約九成】
island_items.WEAR[P .. "iron_sword"] = { per = "use", life = 5000,
	broken = "鐵劍的刃崩裂、斷了，不能用了", left = { { P .. "scrap_iron", 24 } } }
island_items.WEAR[P .. "copper_sword"] = { per = "use", life = 2000,
	broken = "銅劍的刃捲了、斷了，不能用了", left = { { P .. "copper_ingot", 9 } } }
island_items.WEAR[P .. "wooden_sword"] = { per = "use", life = 200, broken = "木劍裂開、斷了，不能用了" }

-- ------------------------------------------------------------------
-- 護甲
-- ------------------------------------------------------------------
-- 一件一列。穿著的才擋（island_items.WEARABLE；帶在身上沒穿的不算）。
--   parts   護住哪些部位（island_body.INJURY.parts 的 id）
--   blunt／cut／stab  打在護住的部位上，這一類的傷減幾成（0～1）；流的血、傷到大血管的機率跟著減
--   in_hand 舉在手上的（木盾）：人醒著才擋得了
-- 好幾件穿著的護同一個部位：一層一層減（剩下的傷＝各層 1−減幾成 相乘【假設】），擋到的每一件各磨損一次。
-- 皮的：5 公釐厚的皮革擋得住約 50 焦耳的刃、30 焦耳的尖（Williams 2003，二手轉述）÷ 一下的力道上限 125 焦耳
-- → 砍減四成、刺減兩成半；鈍擊【假設】。鐵的、銅的、鎖子甲、木盾沒有查到量測，全是【假設】，
-- 只照材料排了順序：鐵 ＞ 銅 ＞ 皮；鎖子甲擋砍不擋刺；木盾是一整塊硬木
local LEATHER = { blunt = 0.1, cut = 0.4, stab = 0.25 }
-- slot、state、on、off、hands＝穿戴表的欄位（island_items.WEARABLE；SPEC §3.5.1「穿戴」的那張表）
local WORN, ON_HEAD = { state = "穿著", on = "穿上", off = "脫下" }, { state = "戴著", on = "戴上", off = "脫下" }
local function row(parts, slot, how, k, extra)
	local r = { parts = parts, blunt = k.blunt, cut = k.cut, stab = k.stab }
	local w = { slot = slot, state = how.state, on = how.on, off = how.off, hands = how.hands }
	for key, v in pairs(extra or {}) do
		r[key] = v
	end
	return r, w
end
island_items.ARMOR = {}
for id, def in pairs({
	leather_cap = { row({ "head" }, "head", ON_HEAD, LEATHER) },
	leather_armor = { row({ "torso" }, "vest", WORN, LEATHER) },
	leather_bracers = { row({ "arm" }, "arms", ON_HEAD, LEATHER) },
	leather_trousers = { row({ "leg" }, "legs", WORN, LEATHER) },
	leather_boots = { row({ "foot" }, "feet", WORN, LEATHER) },
	-- 舉著的木盾佔一隻手
	wooden_shield = { row({ "torso", "arm" }, "hand", { state = "舉著", on = "舉起", off = "收起", hands = 1 },
		{ blunt = 0.5, cut = 0.6, stab = 0.6 }, { in_hand = true }) },
	-- 鎖子甲自己一層：穿在片甲裡面【假設】
	chainmail = { row({ "torso", "arm" }, "mail", WORN, { blunt = 0.1, cut = 0.8, stab = 0.4 }) },
	copper_helmet = { row({ "head" }, "head", ON_HEAD, { blunt = 0.3, cut = 0.7, stab = 0.5 }) },
	copper_armor = { row({ "torso" }, "vest", WORN, { blunt = 0.3, cut = 0.7, stab = 0.5 }) },
	iron_helmet = { row({ "head" }, "head", ON_HEAD, { blunt = 0.3, cut = 0.8, stab = 0.6 }) },
	iron_armor = { row({ "torso" }, "vest", WORN, { blunt = 0.3, cut = 0.8, stab = 0.6 }) },
}) do
	island_items.ARMOR[P .. id], island_items.WEARABLE[P .. id] = def[1], def[2]
end
local KINDS = { "blunt", "cut", "stab" }

-- 身上穿著的護甲護住了什麼：part → kind → { frac＝合起來減幾成, items＝擋到的是哪幾件 }（給 island_body.hit 的 guard）。
-- 只算穿著的（held 那一筆的 worn）；awake＝人醒著（舉在手上的木盾醒著才擋得了）；什麼都沒穿＝nil
function island_items.guard_of(held, awake)
	local g
	for _, it in ipairs(held or {}) do
		local a = it.worn and island_items.ARMOR[it.name]
		if a and a.in_hand and not awake then
			a = nil
		end
		for _, part in ipairs(a and a.parts or {}) do
			g = g or {}
			g[part] = g[part] or {}
			for _, kind in ipairs(KINDS) do
				if (a[kind] or 0) > 0 then
					local cur = g[part][kind] or { frac = 0, items = {} }
					cur.frac = 1 - (1 - cur.frac) * (1 - a[kind])
					cur.items[#cur.items + 1] = it.name
					g[part][kind] = cur
				end
			end
		end
	end
	return g
end

-- 別人看得出他身上穿著哪些護甲、舉著盾沒有（SPEC §3.5.1 護甲「旁人看得出來」）：只列穿著的，
-- 照身上的順序、同一種只講一次；awake＝人醒著（睡著、倒地的人不算舉著盾）；沒有＝nil
function island_items.worn_zh(held, awake)
	local seen, out = {}, {}
	for _, it in ipairs(held or {}) do
		local a = it.worn and island_items.ARMOR[it.name]
		if a and not seen[it.name] and (awake or not a.in_hand) then
			seen[it.name] = true
			out[#out + 1] = island_items.WEARABLE[it.name].state .. (core.registered_items[it.name].description:gsub("（.*）", ""))
		end
	end
	return #out > 0 and table.concat(out, "、") or nil
end

-- 通則用的一句：只講護住哪裡，不講減幾成（那等於給角色一張護甲排行；第一原則）
function island_items.armor_line(name)
	local a = island_items.ARMOR[name]
	if not a then
		return nil
	end
	local parts = {}
	for _, p in ipairs(a.parts) do
		parts[#parts + 1] = island_body.PART_ZH[p]
	end
	local w = island_items.WEARABLE[name]
	return (a.in_hand and "舉起來（put_on）才算數，帶在身上沒舉的不算；舉著時佔一隻手，人醒著才擋得了：舉著時"
			or (w.on .. "（put_on）才算數，帶在身上沒穿的不算：" .. w.state .. "時"))
		.. table.concat(parts, "、") .. "被打中、被抓咬、被射中時傷得輕一些，擋不掉全部；"
		.. "每擋一下磨損一次；" .. w.state .. "時別人看得出來；" .. w.off .. "用 take_off"
end

-- 重量：皮的＝用掉的皮革；鐵的、銅的＝成品含的金屬＋皮條；木盾【假設：高約一公尺、寬兩尺、一寸不到厚的硬木板】
local function armor(id, zh, borrow, kg, use, life, broken, left)
	add(id, zh, borrow, 1, { armor = 1 }, kg, use)
	island_items.WEAR[P .. id] = { per = "use", life = life, broken = broken, left = left }
end
-- 擋得了幾下查無【假設：皮 200 下、木盾 500 下、銅 1000 下、鐵 2000 下】
armor("leather_cap", "皮帽", "cloth", 0.4, "皮革縫的帽子，護頭", 200, "皮帽被打得裂開了，不能用了")
armor("leather_armor", "皮甲（護身的皮背心）", "cloth", 1.6, "皮革縫的背心，護身上", 200, "皮甲被打得裂開了，不能用了")
armor("leather_bracers", "護臂（皮的，一對）", "cloth", 0.4, "皮革縫的護臂，護手臂", 200, "護臂被打得裂開了，不能用了")
armor("leather_trousers", "皮褲", "cloth", 1.6, "皮革縫的褲子，護腿", 200, "皮褲被打得裂開了，不能用了")
armor("leather_boots", "皮靴（一雙）", "cloth", 0.8, "皮革縫的靴子，護腳", 200, "皮靴被打得裂開了，不能用了")
-- 文獻叫「木牌」「挨牌」；「木牌」在島上已經是刻字的牌子（island_nodes:sign），所以叫木盾
armor("wooden_shield", "木盾", "handle", 6, "整塊硬木刳的盾，拿在手上擋身上和手臂", 500, "木盾被打得裂成兩半，不能用了")
armor("chainmail", "鎖子甲", "iron_pot", 6, "鐵環一環扣一環串成的上衣，護身上和手臂", 2000,
	"鎖子甲的鐵環斷了一大片，不能用了", { { P .. "scrap_iron", 144 } })
armor("copper_helmet", "銅盔", "iron_pot", 1.5, "銅打的盔，護頭", 1000, "銅盔被打得裂開了，不能用了",
	{ { P .. "copper_ingot", 13 } })
armor("copper_armor", "銅甲（皮條串的銅片背心）", "iron_pot", 5.8, "銅片用皮條串起來的背心，護身上", 1000,
	"銅甲的皮條斷了、銅片散了，不能用了", { { P .. "copper_ingot", 45 } })
armor("iron_helmet", "鐵盔", "iron_pot", 1.5, "鐵打的盔，護頭", 2000, "鐵盔被打得裂開了，不能用了",
	{ { P .. "scrap_iron", 36 } })
armor("iron_armor", "鐵甲（皮條串的鐵片背心）", "iron_pot", 5.8, "鐵片用皮條串起來的背心，護身上", 2000,
	"鐵甲的皮條斷了、鐵片散了，不能用了", { { P .. "scrap_iron", 120 } })
-- 護甲拿在手上打人：皮的是軟的（跟徒手一樣）；木的、金屬的是硬的鈍物【長度是假設】
for _, id in ipairs({ "leather_cap", "leather_armor", "leather_bracers", "leather_trousers", "leather_boots" }) do
	island_items.SOFT[P .. id] = true
	island_items.FLAMMABLE[P .. id] = true
end
island_items.FLAMMABLE[P .. "wooden_shield"] = true
for id, len in pairs({ iron_helmet = 0.25, iron_armor = 0.5, copper_helmet = 0.25, copper_armor = 0.5,
	chainmail = 0.5, wooden_shield = 0.6 }) do
	island_items.STRIKE[P .. id] = { len = len }
end
-- 保暖（SPEC §4.1；island_items.WARMTH）：皮甲是一件厚背心
-- 【假設：比照 ASHRAE 55 表 5.2.2.2B 的厚背心 0.22 clo；皮革實際多少查無】。穿著才算；其餘的不算
island_items.WARMTH[P .. "leather_armor"] = { clo = 0.22 }

-- ------------------------------------------------------------------
-- 配方（不用鍛爐的）。工時全是【假設】
-- ------------------------------------------------------------------
local ARROWS_PER_POLE = 5 -- 一根竹竿劈出幾支箭桿【假設】
local RECIPES = {
	-- 「弓無弰，背密纏以籐；苧繩為弦，漬以鹿血」（泡鹿血沒做）
	{ id = "bow", zh = "竹弓", also = { "弓" }, product = P .. "bow", count = 1,
		ingredients = { [P .. "bamboo_pole"] = 1, [P .. "rattan"] = 1, [P .. "thread"] = 1 },
		tool_group = "carve", mins = 240 },
	-- 箭：竹桿＋羽毛；削尖的不用鏃，其餘各一種鏃。一把羽毛、一團線夠一批【假設】
	{ id = "arrow_bamboo", zh = "竹箭", also = { "箭", "削箭" }, product = P .. "arrow_bamboo", count = ARROWS_PER_POLE,
		ingredients = { [P .. "bamboo_pole"] = 1, [P .. "feather"] = 1, [P .. "thread"] = 1 },
		tool_group = "carve", mins = 120 },
	-- 骨鏃：一根長骨磨得出一批【假設】；石鏃：一塊尖石再敲成小片【假設】
	{ id = "arrow_bone", zh = "骨鏃箭", also = { "骨箭" }, product = P .. "arrow_bone", count = ARROWS_PER_POLE,
		ingredients = { [P .. "bamboo_pole"] = 1, [P .. "feather"] = 1, [P .. "thread"] = 1, [P .. "bone"] = 1 },
		tool_group = "carve", mins = 240 },
	{ id = "arrow_stone", zh = "石鏃箭", also = { "石箭" }, product = P .. "arrow_stone", count = ARROWS_PER_POLE,
		ingredients = { [P .. "bamboo_pole"] = 1, [P .. "feather"] = 1, [P .. "thread"] = 1, [P .. "sharp_stone"] = 1 },
		tool_group = "carve", mins = 240 },
	{ id = "arrow_iron", zh = "鐵鏃箭", also = { "鐵箭" }, product = P .. "arrow_iron", count = ARROWS_PER_POLE,
		ingredients = { [P .. "bamboo_pole"] = 1, [P .. "feather"] = 1, [P .. "thread"] = 1,
			[P .. "arrowhead_iron"] = ARROWS_PER_POLE },
		tool_group = "carve", mins = 120 },
	{ id = "wooden_sword", zh = "木劍", also = { "木刀" }, product = P .. "wooden_sword", count = 1,
		ingredients = { [P .. "branches"] = 2 }, tool_group = "carve", mins = 60 },
	-- 皮的：骨錐（或刀尖）扎孔、筋當縫線（跟皮囊同一套）。一張皮革 0.3 平方公尺
	{ id = "leather_cap", zh = "皮帽", product = P .. "leather_cap", count = 1,
		ingredients = { [P .. "leather"] = 1, [P .. "sinew"] = 1 }, tool_group = "awl", mins = 120 },
	{ id = "leather_armor", zh = "皮甲", also = { "皮背心" }, product = P .. "leather_armor", count = 1,
		ingredients = { [P .. "leather"] = 4, [P .. "sinew"] = 2 }, tool_group = "awl", mins = 360 },
	{ id = "leather_trousers", zh = "皮褲", product = P .. "leather_trousers", count = 1,
		ingredients = { [P .. "leather"] = 4, [P .. "sinew"] = 2 }, tool_group = "awl", mins = 360 },
	{ id = "leather_boots", zh = "皮靴", also = { "皮鞋", "靴子" }, product = P .. "leather_boots", count = 1,
		ingredients = { [P .. "leather"] = 2, [P .. "sinew"] = 1 }, tool_group = "awl", mins = 240 },
	{ id = "leather_bracers", zh = "護臂", product = P .. "leather_bracers", count = 1,
		ingredients = { [P .. "leather"] = 1, [P .. "sinew"] = 1 }, tool_group = "awl", mins = 120 },
	-- 木盾：「刳木為牌，高齊膺，闊二尺許；取木之最堅者為之」（《諸羅縣志》卷八）
	{ id = "wooden_shield", zh = "木盾", also = { "盾", "盾牌", "挨牌" }, product = P .. "wooden_shield", count = 1,
		ingredients = { [P .. "log"] = 1 }, tool_group = "axe", mins = 300 },
	-- 弩：弩身用枝柴削【假設】、竹片當弓、苧麻線當弦、鐵打的弩機
	{ id = "crossbow", zh = "弩", product = P .. "crossbow", count = 1,
		ingredients = { [P .. "branches"] = 2, [P .. "bamboo_pole"] = 1, [P .. "thread"] = 1, [P .. "crossbow_trigger"] = 1 },
		tool_group = "carve", mins = 480 },
	-- 鏢槍：竹桿綁上鐵鏢頭
	{ id = "javelin", zh = "鏢槍", also = { "鏢", "標槍" }, product = P .. "javelin", count = 1,
		ingredients = { [P .. "bamboo_pole"] = 1, [P .. "javelin_head"] = 1, [P .. "thread"] = 1 },
		tool_group = "carve", mins = 60 },
	-- 火藥與鳥槍（SPEC §3.5.1 配方表）。份數【遊戲簡化】；工時【假設】。不寫淋洗、配比、造粒
	{ id = "niter", zh = "熬硝", also = { "硝石" }, product = P .. "niter", count = 1,
		ingredients = { [P .. "niter_earth"] = 4 },
		tool_group = "on_fire", near_node = "group:fire", near_zh = "附近要有燒著的火", mins = 60 },
	{ id = "gunpowder", zh = "配火藥", also = { "火藥" }, product = P .. "gunpowder", count = 1,
		ingredients = { [P .. "niter"] = 1, [P .. "sulfur"] = 1, [P .. "charcoal"] = 1 },
		tool_group = "mortar", mins = 20 },
	{ id = "matchcord", zh = "做火繩", also = { "火繩" }, product = P .. "matchcord", count = 1,
		ingredients = { [P .. "thread"] = 1, [P .. "niter"] = 1 }, mins = 20 },
	{ id = "shot_stone", zh = "打石丸", also = { "石丸" }, product = P .. "shot_stone", count = 5,
		ingredients = { [P .. "stone"] = 1 }, tool_group = "hammer", mins = 10 },
	-- 火藥包、火藥桶、爆竹是構件：配方在 furnishing.lua，要趕在算拆除得回之前進表
}
for _, r in ipairs(RECIPES) do
	r.known = true
	island_items.RECIPES[#island_items.RECIPES + 1] = r
end

-- ------------------------------------------------------------------
-- 鍛打的（鍛爐、石砧、鎚、夾、風箱那一套：metal.lua 的器物表，加幾列）。工時與耗炭【假設】
-- ------------------------------------------------------------------
for _, w in ipairs({
	{ id = "iron_sword", zh = "鐵劍", also = { "長刀", "佩刀" }, kg = 1.0, charcoal_kg = 10, mins = 360, handle = 1 },
	{ id = "arrowhead_iron", zh = "鐵箭鏃", also = { "箭鏃", "箭頭" }, kg = 0.03 * ARROWS_PER_POLE, count = ARROWS_PER_POLE,
		charcoal_kg = 5, mins = 120 },
	{ id = "iron_helmet", zh = "鐵盔", kg = 1.5, charcoal_kg = 10, mins = 480 },
	{ id = "iron_armor", zh = "鐵甲", kg = 5.0, charcoal_kg = 30, mins = 1200, extra = { [P .. "leather_thong"] = 4 } },
	{ id = "crossbow_trigger", zh = "弩機", kg = 0.1, charcoal_kg = 5, mins = 120 },
	{ id = "javelin_head", zh = "鐵鏢頭", also = { "鏢頭" }, kg = 0.1, charcoal_kg = 5, mins = 60 },
	-- 鎖子甲：鐵打成細條、繞成小環、一環一環鉚合，極費工；島上沒有拉絲板【假設】
	{ id = "chainmail", zh = "鎖子甲", also = { "鎖甲" }, kg = 6.0, charcoal_kg = 30, mins = 3000 },
	{ id = "copper_helmet", zh = "銅盔", kg = 1.5, charcoal_kg = 10, mins = 480, metal = "copper" },
	{ id = "copper_armor", zh = "銅甲", kg = 5.0, charcoal_kg = 30, mins = 1200, metal = "copper",
		extra = { [P .. "leather_thong"] = 4 } },
	-- 銅劍：清單上的做法是鑄（坩堝、石範）；鑄造還沒做，先用鍛爐打【假設】
	{ id = "copper_sword", zh = "銅劍", kg = 1.0, charcoal_kg = 10, mins = 360, handle = 1, metal = "copper" },
	-- 槍和鐵丸（SPEC §4.6.1）：kg 是含鐵量，跟劍同一欄；槍托用原木×1，不是木柄。
	-- 石英鳥槍多耗一支現成的火鐮，火鐮算做進槍裡。耗炭：17 斤→10、9 斤→5（一斤 0.6 kg，跟劍同一套）
	{ id = "matchlock", zh = "火繩槍", also = { "鳥槍" }, kg = 1.5, charcoal_kg = 10, mins = 480,
		extra = { [P .. "log"] = 1 } },
	{ id = "quartz_musket", zh = "石英鳥槍", kg = 1.5, charcoal_kg = 10, mins = 480,
		extra = { [P .. "log"] = 1, [P .. "fire_steel"] = 1 } },
	{ id = "shot_iron", zh = "鐵丸", also = { "彈丸" }, kg = 0.1, count = 5, charcoal_kg = 5, mins = 60 },
}) do
	island_items.METAL_WARES[#island_items.METAL_WARES + 1] = w
end
island_items.metal_hookup()
