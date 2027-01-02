-- 黏土、陶、窯、磚瓦、玻璃（SPEC §4.5「黏土、陶與燒製」）。

local case, T = island_selftest.case, island_selftest.T

local CLAY, SAND = "island_items:clay", "island_items:sand"
local RAW, DRY, POT = "island_items:pot_clay_raw", "island_items:pot_clay_dry", "island_items:clay_pot"
local SHARD, GLASS = "island_items:potsherd", "island_items:glass"
local DAY = 86400
local S = island_items.SITES

local function seen(st)
	return T.bare(island_actors.snapshot(st)["看到"] or {}) -- 只看講了什麼，不看編號與座標
end
local function sunny()
	T.fine_weather()
end
local FS = "island_items:flint_steel"
-- 在窯、柴堆裡生火：target＝那一座的編號，with＝取火的東西（＋fuel 那一種柴在身上、地上的每一堆）
local function light(st, pos, fuel, timeout)
	local with = { T.item(st, FS) }
	for _, t in ipairs(fuel and T.rows(st, fuel) or {}) do
		with[#with + 1] = island_refs.tag(t.no)
	end
	for _, t in ipairs(fuel and T.drops(st, fuel) or {}) do
		with[#with + 1] = island_refs.tag(t.no)
	end
	return T.act(st, { action = "start_fire", target = T.cell(st, pos), with = table.concat(with, " ") }, timeout or 60)
end
-- 「剛剛」是不是「做好了：X，立在 at，是 [n]」
local function built(wake, zh, at)
	return tostring(wake):find("做好了：" .. zh .. "，立在 " .. T.at(at) .. "，是 [", 1, true) == 1
end
local function moved(st, from)
	return vector.distance(st.obj:get_pos(), from) > 0.2
end
-- 窯裡、柴堆裡、灶裡、晾著的那一攤裡 itemname 那一行的編號（拿的時候 target 寫它）；快照沒印＝案例失敗
local function inside(st, pos, itemname)
	island_actors.snapshot(st)
	local p = vector.round(pos)
	for no, t in pairs(st.refs_seen or {}) do
		if t.kind == "stored" and t.site and t.name == itemname and vector.equals(vector.round(t.store), p) then
			return island_refs.tag(no)
		end
	end
	error(("%s的快照裡 %s 那一格沒有 %s"):format(st.name, T.at(p), itemname), 2)
end
-- 放進窯、柴堆、灶：target＝身上 itemname 那一行，to＝那個地方的編號，count＝n。回傳剛剛、那一行的號、那個地方的號
local function put_in(st, itemname, n, pos, timeout)
	local row, site = T.item(st, itemname), T.cell(st, pos)
	return T.act(st, { action = "put_down", target = row, count = tostring(n), to = site }, timeout or 30), row, site
end
-- 擺在地上晾：target＝身上 itemname 那一行，at＝那一格。回傳剛剛、那一行的號
local function lay(st, itemname, n, at, timeout)
	local row = T.item(st, itemname)
	return T.act(st, { action = "put_down", target = row, count = tostring(n), at = T.at(at) }, timeout or 30), row
end
-- 擺在地上晾成了的那一句：「把 [n] 陶鍋坯（濕） 1 個擺在地上晾，在 (x, y, z)，是 [m]」（m＝那一格的號）
local function laid(st, row, zh, n, at)
	return ("把 %s %s %d 個擺在地上晾，在 %s，是 %s"):format(row, zh, n, T.at(at), T.cell(st, at))
end
-- 從那個地方拿：target＝裡面那一行的編號，count＝n
local function take(st, pos, itemname, n, timeout)
	local row = inside(st, pos, itemname)
	return T.act(st, { action = "pick_up", target = row, count = tostring(n) }, timeout or 30), row
end

case("黏土地：地圖上溪岸有、挖寫的那一格起來是黏土；沙地挖起來是沙；沒寫哪一格、那一格太遠都不挖；地勢欄講得出黏土地", function()
	-- 地圖：照 island_mapgen.clay_at 找一格，那一柱的地表真的是黏土地。
	-- 找的是西北那條對角線溪谷的岸邊（離島心約 400 m；黏土地四個方向一模一樣，cases_pure「黏土地的位置」）。
	-- 這一段（x −300…−280、z −310…−270）沒有任何一組案例鋪過平台：最近的 furnishing T.flat(-250, -260, 10)、
	-- water T.flat(-330, -260, 10)、T.flat(-250, -300, 10) 都隔二十公尺以上。
	-- 為什麼要挑：好幾組接著在同一個世界跑時（selftest.sh -g water,pottery、或只給過濾字），前面的組鋪過的平台
	-- 把黏土地鋪成了草地。原本找的東北那一段（第一格 (215, 210)）就落在 water「方位」案例 T.flat(160, 220, 70) 的平台裡
	local cx, cz
	for x = -300, -280 do
		for z = -310, -270 do
			if not cx and island_mapgen.clay_at(x, z) then
				cx, cz = x, z
			end
		end
	end
	T.check(cx, "溪岸找得到黏土地")
	local g = T.ground(cx, cz)
	T.eq(core.get_node(vector.offset(g, 0, -1, 0)).name, "island_nodes:clay_ground", "那一格的地表是黏土地")

	local p = T.flat(-100, 300, 8)
	local st = T.actor(p, {})
	T.sleep(1)
	local was = st.obj:get_pos() -- 動作前站的地方：核對世界沒有替他走
	local base = vector.round(was)
	core.set_node(vector.offset(base, 0, -1, -1), { name = "island_nodes:clay_ground" })
	core.set_node(vector.offset(base, 1, -1, 0), { name = "island_nodes:sand" })
	T.check(table.concat(island_actors.snapshot(st)["地勢"] or {}, "｜"):find("黏土地", 1, true), "地勢欄看得到黏土地")
	T.eq(T.intent(st, { action = "dig" }, 40), "沒寫要挖哪一格，沒挖", "沒寫挖哪一格（R1）")
	T.eq(T.intent(st, { action = "dig", target = "北邊" }, 40), "對象寫的是「北邊」，沒有編號，沒挖", "寫方向不算（R2）")
	local far = T.intent(st, { action = "dig", at = T.at(vector.offset(base, 0, -1, -7)) }, 40)
	T.check(far:find("離這裡 %d+ 公尺，伸手搆不到，沒挖$") and not moved(st, was), "那一格太遠：不替他走過去（R5）：" .. far)
	T.eq(T.count(st, CLAY), 0, "什麼都沒挖到")
	T.eq(T.intent(st, { action = "dig", at = T.at(vector.offset(base, 0, -1, -1)) }, 40), "挖起了一堆黏土", "挖黏土地")
	T.eq(T.count(st, CLAY), 20, "一格二十團")
	T.check(core.get_node(vector.offset(base, 0, -1, -1)).name ~= "island_nodes:clay_ground", "那一格挖掉了")
	st.held = {}
	T.eq(T.intent(st, { action = "dig", at = T.at(vector.offset(base, 1, -1, 0)) }, 40), "挖起了一堆沙", "挖沙地")
	T.eq(T.count(st, SAND), 10, "一格十袋沙")
	T.remove(st)
end)

case("從黏土到陶鍋（露天堆燒）：捏坯→擺在地上晾十五天→放進柴堆→在柴堆生火（寫它的編號和取火的東西）→燙著拿不出來→涼了才拿", function()
	sunny()
	local p = T.flat(-140, 300, 8)
	local st = T.actor(p, {
		{ name = CLAY, count = 3 }, { name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:branches", count = 8 }, { name = "island_items:thatch", count = 2 },
	})
	T.sleep(1)
	T.eq(T.craft(st, "form_pot", { timeout = 90 }), "做好了：陶鍋坯", "捏坯")
	T.eq(T.count(st, RAW), 1, "得到一個濕坯")
	T.eq(T.count(st, CLAY), 0, "三團黏土用掉")
	-- 擺在哪一格晾是他寫的（at）：沒寫（R1）、那一格太遠（R5）都不擺，世界不替他挑一格、不走過去
	local was = st.obj:get_pos()
	local base = vector.round(was)
	local spot = vector.offset(base, 1, 0, 0)
	T.eq(T.act(st, { action = "put_down", target = T.item(st, RAW), count = "1" }, 30),
		"沒寫沒燒過的坯要擺在哪一格晾，沒放下", "沒寫擺在哪一格（R1）")
	local far = lay(st, RAW, 1, vector.offset(base, 0, 0, 7))
	T.check(far:find("離這裡 %d+ 公尺，伸手搆不到，沒放下$") and not moved(st, was), "那一格太遠：不替他走過去（R5）：" .. far)
	-- 寫成地面那一格、懸空的一格：跟擺構件同一份判斷與回報（R12a／R12b），世界不替他換一格
	local spot_ground, spot_air = vector.offset(spot, 0, -1, 0), vector.offset(spot, 0, 1, 0)
	T.eq(lay(st, RAW, 1, spot_ground), T.at(spot_ground) .. " 那一格是實心的草地，坯要擺在空的格子裡，它正上方 " .. T.at(spot) .. " 是空的，沒放下",
		"at 寫地面那一格")
	T.eq(lay(st, RAW, 1, spot_air), T.at(spot_air) .. " 那一格底下 " .. T.at(spot) .. " 是空的，沒有支撐，擺不住，往下第一個實心的是 "
		.. T.at(spot_ground) .. " 的草地，沒放下", "at 寫懸空的一格")
	T.eq(core.get_node(spot).name, "air", "沒有替他擺到別的格子")
	T.eq(T.count(st, RAW), 1, "坯還在身上")
	local wake, row = lay(st, RAW, 1, spot)
	T.eq(wake, laid(st, row, "陶鍋坯（濕）", 1, spot), "擺在寫的那一格晾")
	T.eq(core.get_node(spot).name, "island_nodes:ware_spot", "地上多了一攤晾著的坯")
	T.check(seen(st):find("地上擺著陶鍋坯（濕）×1", 1, true), "看得到擺著的濕坯：" .. seen(st))

	-- 還沒乾：拿起來還是濕的；再放下要從頭算
	island_clock.advance(10 * DAY)
	T.eq(island_firing.count(spot, RAW), 1, "十天還是濕的")
	island_clock.advance(5 * DAY + 60)
	T.eq(island_firing.count(spot, DRY), 1, "滿十五天乾了")
	wake, row = take(st, spot, DRY, 1)
	T.eq(wake, "從擺在地上的坯裡拿了 " .. row .. " 陶鍋坯（乾） 1 個", "拿起乾坯")
	T.eq(core.get_node(spot).name, "air", "拿空了，那一攤就沒了")

	local pile = vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
	wake = T.craft(st, "firing_pile", { at = pile, timeout = 60 })
	T.check(built(wake, "柴堆", pile), "堆柴堆：" .. wake)
	T.eq(core.get_node(pile).name, "island_nodes:firing_pile", "柴堆立在寫的那一格")
	wake = T.intent(st, { action = "put_down", target = T.item(st, DRY), count = "1", to = "柴堆" }, 30)
	T.eq(wake, "to寫的是「柴堆」，沒有編號，沒放下", "to 寫名字不算（R2）")
	local site
	wake, row, site = put_in(st, DRY, 1, pile)
	T.eq(wake, "把 " .. row .. " 陶鍋坯（乾） 1 個放進了 " .. site .. " 柴堆", "坯放進柴堆")
	T.check(seen(st):find("柴堆（", 1, true) and seen(st):find("裡面有陶鍋坯（乾）×1", 1, true), "看得到柴堆裡有什麼：" .. seen(st))
	-- 沒寫落點（R1）、寫名字（R2）、沒寫取火的東西（R9）：都沒生
	T.eq(T.act(st, { action = "start_fire", with = T.item(st, FS) }, 60), "沒寫火生在哪裡，沒生火", "沒寫生在哪裡：不替他找柴堆（R1）")
	T.eq(T.intent(st, { action = "start_fire", target = "柴堆", with = T.item(st, FS) }, 60),
		"對象寫的是「柴堆」，沒有編號，沒生火", "寫名字不算（R2）")
	wake = T.act(st, { action = "start_fire", target = T.cell(st, pile) }, 60)
	T.check(wake:find("^with 沒寫取火的東西；身上的取火的東西有 ") and wake:find("沒生火$"), "沒寫用什麼取火：不替他挑（R9）：" .. wake)
	T.eq(core.get_node(pile).name, "island_nodes:firing_pile", "柴堆還沒點著")
	T.eq(light(st, pile), "柴堆的火生起來了", "點柴堆（不另外要柴）")
	wake = light(st, pile)
	T.check(wake:find("已經燒著火了，沒生火$"), "燒著的柴堆不能再生一次火：" .. wake)
	T.eq(core.get_node(pile).name, "island_nodes:firing_pile_lit", "柴堆燒起來了")
	T.eq(take(st, pile, DRY, 1), "柴堆還燙著，裡面的東西拿不出來", "燒著拿不出來")

	island_clock.advance(S.pile.fire_h * 3600 + 60)
	T.wait(function() return core.get_node(pile).name == "island_nodes:firing_pile_ash" end, 20, "燒完剩灰堆")
	T.eq(island_firing.count(pile, POT) + island_firing.count(pile, SHARD), 1, "一個坯＝一個陶鍋或一堆碎陶片")
	T.eq(island_firing.count(pile, DRY), 0, "坯燒過了")
	T.check(seen(st):find("還燙著", 1, true), "灰堆還燙著：" .. seen(st))
	local what = island_firing.count(pile, POT) == 1 and POT or SHARD
	T.eq(take(st, pile, what, 1), "燒過的灰堆還燙著，裡面的東西拿不出來", "剛熄還燙")
	island_clock.advance(S.pile.cool_h * 3600 + 60)
	wake, row = take(st, pile, what, 1)
	T.eq(wake, "從燒過的灰堆裡拿了 " .. row .. " " .. island_items.label(what) .. " 1 個", "涼了拿得出來")
	T.eq(core.get_node(pile).name, "air", "灰堆拿空就沒了")
	island_weather.force = nil
	T.remove(st)
end)

case("濕坯直接燒會炸裂；露天的坯淋到雨化回黏土，有頂遮著、放在窯裡的不會；露天的柴堆燒到一半被雨澆熄", function()
	sunny()
	local p = T.flat(-180, 300, 8)
	local st = T.actor(p, { { name = RAW, count = 2 }, { name = DRY, count = 3 }, { name = "island_items:flint_steel", count = 1 } })
	T.sleep(1)
	local base = vector.round(st.obj:get_pos())
	-- 濕坯進柴堆：一燒就炸
	local pile = vector.offset(base, 0, 0, -2)
	core.set_node(pile, { name = "island_nodes:firing_pile" })
	local wake, row, site = put_in(st, RAW, 1, pile)
	T.eq(wake, "把 " .. row .. " 陶鍋坯（濕） 1 個放進了 " .. site .. " 柴堆", "濕坯也放得進去")
	T.eq(light(st, pile), "柴堆的火生起來了", "點火")
	island_clock.advance(600)
	T.eq(island_firing.count(pile, SHARD), 1, "濕坯炸成碎片")
	T.eq(island_firing.count(pile, RAW), 0, "濕坯沒了")
	core.remove_node(pile)

	-- 露天晾著的坯淋到雨：化回黏土（一個陶鍋坯三團）；有頂遮著的沒事
	local spot = vector.offset(base, 1, 0, 0)
	wake, row = lay(st, RAW, 1, spot)
	T.eq(wake, laid(st, row, "陶鍋坯（濕）", 1, spot), "擺在露天")
	local roofed = vector.offset(base, 0, 0, 3)
	core.set_node(vector.offset(roofed, 0, 3, 0), { name = "island_nodes:bamboo_roof" })
	st.obj:set_pos(vector.offset(roofed, 1, 0, 0))
	wake, row = lay(st, DRY, 1, roofed)
	T.eq(wake, laid(st, row, "陶鍋坯（乾）", 1, roofed), "擺在屋頂下")
	local roofed_no = T.cell(st, roofed)
	-- 寫的那一格已經有一攤晾著的：擺在一起（還是那一攤、同一個號）
	wake, row = lay(st, DRY, 1, roofed)
	T.eq(wake, laid(st, row, "陶鍋坯（乾）", 1, roofed), "擺進已經有的那一攤")
	T.eq(T.cell(st, roofed), roofed_no, "還是那一攤")
	T.eq(island_firing.count(roofed, DRY), 2, "兩個都在屋頂下那一攤")
	-- 窯裡（有頂）
	local kiln = vector.offset(base, 3, 0, 0)
	core.set_node(kiln, { name = "island_nodes:kiln" })
	st.obj:set_pos(vector.offset(kiln, -1, 0, 0))
	wake, row, site = put_in(st, DRY, 1, kiln)
	T.eq(wake, "把 " .. row .. " 陶鍋坯（乾） 1 個放進了 " .. site .. " 窯", "乾坯放進窯")
	T.check(seen(st):find("一座窯", 1, true) and seen(st):find("裡面有陶鍋坯（乾）×1", 1, true), "看得到窯裡有什麼：" .. seen(st))

	island_weather.force = { rate = 10, temp = 26, wind = 3 }
	T.eq(island_firing.count(spot, CLAY), 3, "露天的濕坯化回三團黏土")
	T.eq(island_firing.count(spot, RAW), 0, "坯沒了")
	T.eq(island_firing.count(roofed, DRY), 2, "屋頂下的沒事")
	T.eq(island_firing.count(kiln, DRY), 1, "窯裡的沒事")

	-- 露天的柴堆燒到一半被雨澆熄：坯不是裂了就是原樣（沒有燒成的）
	sunny()
	local pile2 = vector.offset(base, -3, 0, 0)
	core.set_node(pile2, { name = "island_nodes:firing_pile" })
	st.held = { { name = DRY, count = 4 }, { name = "island_items:flint_steel", count = 1 } }
	st.obj:set_pos(vector.offset(pile2, 1, 0, 0))
	wake, row, site = put_in(st, DRY, 4, pile2)
	T.eq(wake, "把 " .. row .. " 陶鍋坯（乾） 4 個放進了 " .. site .. " 柴堆", "四個乾坯")
	T.eq(light(st, pile2), "柴堆的火生起來了", "點火")
	island_weather.force = { rate = 10, temp = 26, wind = 3 }
	T.wait(function() return core.get_node(pile2).name == "island_nodes:firing_pile_ash" end, 20, "被雨澆熄")
	T.eq(island_firing.count(pile2, POT), 0, "沒有一個燒成")
	T.eq(island_firing.count(pile2, SHARD) + island_firing.count(pile2, CLAY) / 3 + island_firing.count(pile2, DRY), 4,
		"四個坯：裂了的是碎片，沒裂的是坯（又淋到雨就化回黏土）")
	island_weather.force = nil
	for _, q in ipairs({ spot, roofed, kiln, pile2, vector.offset(roofed, 0, 3, 0) }) do
		core.remove_node(q)
	end
	T.remove(st)
end)

case("窯：就地砌在寫的那一格；窯太遠、沒寫取火的東西、柴不夠都生不了火；二十根柴燒八小時、雨澆不熄；燒完燙十二小時；沙燒成玻璃；登記表跟著存檔；拆窯得回石塊", function()
	sunny()
	local p = T.flat(-220, 300, 8)
	local st = T.actor(p, { { name = CLAY, count = 20 }, { name = "island_items:flint_steel", count = 1 } })
	T.sleep(1)
	island_items.drop(vector.offset(st.obj:get_pos(), 1, 0, 1), "island_items:stone", 8)
	local home = st.obj:get_pos()
	local kiln = vector.offset(vector.round(home), 0, 0, -1)
	local wake = T.craft(st, "kiln", { at = kiln, ground = true, timeout = 300 })
	T.check(built(wake, "窯", kiln), "砌窯（石塊在腳邊也算）：" .. wake)
	T.eq(core.get_node(kiln).name, "island_nodes:kiln", "窯立在寫的那一格")
	T.check(seen(st):find("一座窯", 1, true) and seen(st):find("裡面是空的", 1, true), "空窯：" .. seen(st))

	st.held = { { name = DRY, count = 4 }, { name = SAND, count = 2 }, { name = "island_items:flint_steel", count = 1 },
		{ name = "island_items:rice", count = 1 } }
	-- 窯在六公尺外：寫了窯的編號也搆不到，不替他走過去（R5）
	local away = vector.offset(home, 0, 0, 6)
	st.obj:set_pos(away)
	wake = put_in(st, DRY, 4, kiln)
	T.check(wake:find("伸手搆不到，沒放下$") and not moved(st, away), "窯太遠放不進去（R5）：" .. wake)
	T.eq(T.count(st, DRY), 4, "坯還在身上")
	st.obj:set_pos(home)
	local row, site
	wake, row, site = put_in(st, DRY, 4, kiln)
	T.eq(wake, "把 " .. row .. " 陶鍋坯（乾） 4 個放進了 " .. site .. " 窯", "四個乾坯進窯")
	wake, row, site = put_in(st, SAND, 2, kiln)
	T.eq(wake, "把 " .. row .. " 沙（一袋） 2 個放進了 " .. site .. " 窯", "沙進窯")
	wake, row = put_in(st, "island_items:rice", 1, kiln)
	T.eq(wake, row .. " 米（一斤裝）在身上，可是它不是擺進窯裡燒的東西，沒放下", "不是燒的東西")
	wake = T.act(st, { action = "start_fire", target = T.cell(st, kiln) }, 30)
	T.check(wake:find("^with 沒寫取火的東西；身上的取火的東西有 ") and wake:find("沒生火$"), "沒寫用什麼取火（R9）：" .. wake)
	T.eq(light(st, kiln, nil, 30), "with 沒寫枝柴，沒生火", "with 沒寫柴（R9）")
	-- 腳邊的柴差一根：寫了也不夠一輪（柴放在腳邊的地上也算）
	local wood = vector.offset(st.obj:get_pos(), -1, 0, 1)
	island_items.drop(wood, "island_items:branches", S.kiln.fuel.n - 1)
	T.sleep(1)
	wake = light(st, kiln, "island_items:branches", 30)
	T.check(wake:find("枝柴只有 " .. (S.kiln.fuel.n - 1) .. " 個，要 " .. S.kiln.fuel.n .. " 個，沒生火$"), "柴不夠一輪：" .. wake)
	T.eq(core.get_node(kiln).name, "island_nodes:kiln", "柴不夠沒點著")
	island_items.drop(wood, "island_items:branches", 1)
	T.sleep(1)
	-- 站到六公尺外：寫了窯的編號也搆不到，世界不替他走回去（R5）
	st.obj:set_pos(away)
	wake = light(st, kiln, nil, 30)
	T.check(wake:find("伸手搆不到，沒生火$") and not moved(st, away), "窯太遠（R5）：" .. wake)
	T.eq(core.get_node(kiln).name, "island_nodes:kiln", "窯沒點著")
	st.obj:set_pos(home)
	T.eq(light(st, kiln, "island_items:branches"), "窯的火生起來了", "點窯（柴寫在 with，放在腳邊的地上）")
	T.eq(core.get_node(kiln).name, "island_nodes:kiln_lit", "窯燒起來了")
	T.check(not core.find_node_near(st.obj:get_pos(), 3, { "island_nodes:campfire" }), "沒有另外生一堆營火")
	local left = 0
	for _, o in ipairs(core.get_objects_inside_radius(st.obj:get_pos(), 4)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and island_items.parse_stack(le.itemstring) == "island_items:branches" then
			left = left + 1
		end
	end
	T.eq(left, 0, "二十根柴都用掉了")
	T.eq(T.count(st, SAND), 0, "沙都放進去了")

	-- 雨澆不熄
	island_weather.force = { rate = 10, temp = 26, wind = 3 }
	T.sleep(7)
	T.eq(core.get_node(kiln).name, "island_nodes:kiln_lit", "下雨窯照燒")
	sunny()
	island_clock.advance(S.kiln.fire_h * 3600 / 2)
	T.eq(island_firing.count(kiln, DRY), 4, "燒到一半還沒成")
	island_clock.advance(S.kiln.fire_h * 3600 / 2 + 60)
	T.wait(function() return core.get_node(kiln).name == "island_nodes:kiln" end, 20, "燒完火熄，窯還在")
	local pots, shards = island_firing.count(kiln, POT), island_firing.count(kiln, SHARD)
	T.eq(pots + shards, 4, "四個坯：燒成的加破掉的")
	T.eq(island_firing.count(kiln, GLASS), 2, "兩袋沙燒成兩塊玻璃（玻璃不算破損）")
	T.eq(take(st, kiln, GLASS, 2), "窯還燙著，裡面的東西拿不出來", "剛熄還燙")
	T.eq(T.bare(light(st, kiln, nil, 30)), "窯還燙著，生不了新的火，沒生火", "燙著不能再燒")

	-- 登記表跟著存檔：重讀之後一樣
	island_firing.reload()
	T.eq(island_firing.count(kiln, POT), pots, "重讀後陶鍋數一樣")
	T.eq(island_firing.count(kiln, GLASS), 2, "重讀後玻璃一樣")

	island_clock.advance(S.kiln.cool_h * 3600 + 60)
	-- 站遠了：寫了窯裡那一行的編號也搆不到，不替他走過去（R5）
	st.obj:set_pos(away)
	wake = take(st, kiln, GLASS, 2)
	T.check(wake:find("伸手搆不到，沒拿$") and not moved(st, away), "窯太遠拿不到（R5）：" .. wake)
	st.obj:set_pos(home)
	wake, row = take(st, kiln, GLASS, 2)
	T.eq(wake, "從窯裡拿了 " .. row .. " 玻璃（一塊） 2 個", "涼了拿玻璃")
	-- 拆窯：target 寫窯的編號；得回石塊；裡面剩的東西落在原地
	T.eq(T.bare(T.act(st, { action = "pick_up", target = T.cell(st, kiln) }, 40)), "把 窯拆了下來，得回石塊×8；黏土收不回來", "拆窯")
	T.eq(core.get_node(kiln).name, "air", "窯沒了")
	T.eq(island_firing.count(kiln, POT), 0, "登記也清掉了")
	island_weather.force = nil
	T.remove(st)
end)

case("灶裡燒沙：火生在寫的那口灶裡，沙待滿兩小時變玻璃；坯放不進灶", function()
	sunny()
	local p = T.flat(-100, 340, 8)
	local st = T.actor(p, { { name = SAND, count = 1 }, { name = DRY, count = 1 },
		{ name = "island_items:flint_steel", count = 1 }, { name = "island_items:branches", count = 1 } })
	T.sleep(1)
	local stove = vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
	core.set_node(stove, { name = "island_nodes:stove" })
	local wake, row, site = put_in(st, DRY, 1, stove)
	T.eq(wake, row .. " 陶鍋坯（乾）在身上，可是它不是擺進灶裡燒的東西，沒放下", "坯不進灶")
	wake, row, site = put_in(st, SAND, 1, stove)
	T.eq(wake, "把 " .. row .. " 沙（一袋） 1 個放進了 " .. site .. " 灶", "沙進灶")
	local lit = T.act(st, { action = "start_fire", target = T.cell(st, stove), with = T.items(st, FS, "island_items:branches") }, 60)
	T.check(lit:find("^灶裡的火生起來了"), "火生在灶裡：" .. lit)
	island_clock.advance(S.stove.fire_h * 3600 - 600)
	T.eq(island_firing.count(stove, GLASS), 0, "還沒滿兩小時")
	island_clock.advance(660)
	T.eq(island_firing.count(stove, GLASS), 1, "滿兩小時變玻璃")
	T.check(seen(st):find("裡面有玻璃（一塊）×1", 1, true), "看得到灶裡的玻璃：" .. seen(st))
	wake, row = take(st, stove, GLASS, 1)
	T.eq(wake, "從灶裡拿了 " .. row .. " 玻璃（一塊） 1 個", "灶口是開的，燒著也拿得出來")
	T.eq(T.act(st, { action = "craft", target = T.method("glass_bottle"), with = T.item(st, GLASS) }, 60),
		"with 沒寫燒著的火，什麼也沒做", "沒寫在哪一堆火邊做（R9）")
	T.eq(T.craft(st, "glass_bottle", { timeout = 60 }), "做好了：玻璃瓶", "火邊做玻璃瓶")
	T.eq(T.count(st, "island_items:glass_bottle"), 2, "一塊玻璃兩個瓶")
	core.remove_node(stove)
	island_weather.force = nil
	T.remove(st)
end)

case("陶鍋頂替鐵鍋：煮飯、燒開水、走動會灑；陶罐一次喝兩公升；煮到壞了照實講", function()
	sunny()
	local p = T.flat(-140, 340, 8)
	local st = T.actor(p, { { name = "island_items:clay_pot_water_1", count = 1 }, { name = "island_items:rice", count = 2 } })
	T.sleep(1)
	local fire = vector.offset(vector.round(st.obj:get_pos()), 1, 0, 1)
	core.set_node(fire, { name = "island_nodes:campfire" })
	-- 煮飯要鍋裡有水（SPEC §3.5.1「煮飯要水」；規則跟鐵鍋一樣，認容器表不認名字）
	local RICE = "island_items:rice"
	local function cook(pot, timeout)
		return T.act(st, { action = "cook_rice", target = T.cell(st, fire), with = T.items(st, pot, RICE) }, timeout)
	end
	T.eq(cook("island_items:clay_pot_water_1", 240), "飯煮好了，鍋裡的水煮乾了", "陶鍋煮飯")
	T.eq(T.count(st, "island_items:cooked_rice"), 3, "一斤米三餐")
	T.eq(T.count(st, POT), 1, "鍋還在、空了")
	local dry = cook(POT, 20)
	T.check(dry:find("裡沒有水，沒煮$"), "空的陶鍋煮不了飯：" .. dry)
	-- 鍋裡有水：燒開
	st.held = { { name = "island_items:clay_pot_water_4", count = 1 }, { name = "island_items:rice", count = 1 } }
	T.eq(T.craft(st, "clay_pot_boil_4", { timeout = 60 }), "做好了：燒開水", "陶鍋燒開水")
	T.eq(T.count(st, "island_items:clay_pot_boiled_4"), 1, "四公升燒開過的水")
	-- 快壞的陶鍋：這一鍋煮好了才裂
	st.held = { { name = "island_items:clay_pot_water_1", count = 1, used = island_items.WEAR[POT].life - 1 },
		{ name = "island_items:rice", count = 1 } }
	local got = cook("island_items:clay_pot_water_1", 240)
	T.check(got:find("飯煮好了", 1, true), "最後一鍋還是煮好了：" .. got)
	local just = tostring(island_actors.snapshot(st)["剛剛"])
	T.check(just:find(island_items.WEAR[POT].broken, 1, true), "鍋裂了照實講：" .. just)
	T.eq(T.count(st, POT), 0, "鍋沒了")
	-- 陶罐：十公升、一次喝兩公升
	st.held = { { name = "island_items:clay_jar_water_5", count = 1 } }
	st.body.water_deficit = 3
	local drank = T.act(st, { action = "drink", target = T.item(st, "island_items:clay_jar_water_5") }, 400) -- 喝水要花時間（SPEC §4.3 喝水）
	T.check(drank:find("2 公升", 1, true) and drank:find("8 公升", 1, true), "喝陶罐：一次兩公升、還剩八公升：" .. drank)
	T.eq(T.count(st, "island_items:clay_jar_water_4"), 1, "剩四格")
	core.remove_node(fire)
	island_weather.force = nil
	T.remove(st)
end)

case("磚牆、瓦頂：磚瓦的坯照樣晾、照樣燒；磚牆就地砌在寫的那一格、不怕雨；拆掉得回磚瓦", function()
	sunny()
	local p = T.flat(-180, 340, 8)
	local st = T.actor(p, { { name = CLAY, count = 9 } })
	T.sleep(1)
	T.eq(T.craft(st, "form_brick", { timeout = 30 }), "做好了：磚坯", "壓磚坯")
	T.eq(T.count(st, "island_items:brick_raw"), 2, "六團土兩塊")
	T.eq(T.craft(st, "form_roof_tile", { timeout = 40 }), "做好了：瓦坯", "壓瓦坯")
	T.eq(T.count(st, "island_items:roof_tile_raw"), 2, "三團土兩片")
	st.held = { { name = "island_items:brick", count = 8 }, { name = "island_items:dirt_pile", count = 1 } }
	local wall = vector.offset(vector.round(st.obj:get_pos()), 0, 0, -1)
	local wake = T.craft(st, "brick_wall", { at = wall, timeout = 120 })
	T.check(built(wake, "磚牆", wall) and core.get_node(wall).name == "island_nodes:brick_wall", "砌磚牆：" .. wake)
	T.check( not core.registered_nodes["island_nodes:brick_wall"]._rain_days, "磚牆立著、不是會被雨沖壞的那一類")
	T.eq(T.bare(T.act(st, { action = "pick_up", target = T.cell(st, wall) }, 40)), "把 磚牆拆了下來，得回磚×8；土堆收不回來", "拆磚牆")
	st.held = { { name = "island_items:roof_tile", count = 8 }, { name = "island_items:bamboo_pole", count = 2 } }
	T.eq(T.craft(st, "tile_roof", { timeout = 120 }), "做好了：瓦頂", "做瓦頂")
	T.eq(T.count(st, "island_nodes:tile_roof"), 1, "瓦頂在手上，等著搭上去")
	island_weather.force = nil
	T.remove(st)
end)
