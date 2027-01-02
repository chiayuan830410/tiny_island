-- 看不看得到（SPEC §4.2）：引擎裡的那一半——實際的牆、草、動物、火光、構件、遠處的地形、快照上限。
-- 門檻的算數、遮蔽的幾何、彙整的規則在 cases_pure.lua（不開遊戲就能跑）。
local T = island_selftest.T
local case = island_selftest.case
local Sg = island_sight

local function txt(list)
	return table.concat(list or {}, "｜")
end
local function seen(st)
	return txt(island_actors.snapshot(st)["看到"])
end
local function clear_animals(g)
	for _, o in ipairs(core.get_objects_inside_radius(g, 120)) do
		local le = o:get_luaentity()
		if le and le._sp then
			island_animals.remove(le)
		end
	end
end
-- 正午、晴天、沒有月相的問題
local function noon()
	core.set_timeofday(0.5)
	T.fine_weather()
end
-- 兩個互相認識的人，在一塊大平地上隔 gap 公尺（東西向）
local function pair(cx, cz, gap)
	noon()
	local g = T.flat(cx, cz, gap / 2 + 8)
	clear_animals(g)
	local a = T.actor(vector.offset(g, -gap / 2, 0, 0), {}, { name = "甲某" })
	local b = T.actor(vector.offset(g, gap / 2, 0, 0), {}, { name = "乙某" })
	a.known[b.id], b.known[a.id] = b.name, a.name
	T.sleep(1)
	return g, a, b
end

-- 距離都取在 60 公尺內：這一段的遮蔽照實際的方塊算，結果不跟著平台外的天然地形變
case("看人三級：三十幾公尺認得出是誰，五十八公尺只看得出是個人，牆擋住就什麼都沒有，站高了看得過牆", function()
	local g, a, b = pair(-200, 380, 58)
	T.keep(g) -- 等一下牆築在兩個人正中間，離兩邊各 29 公尺，不在任何一個人鎖住的那一圈裡
	local s = seen(a)
	T.check(s:find("一個人（東，幾十步外）", 1, true), "五十八公尺外只看得出是個人：" .. s)
	T.check(not s:find("乙某", 1, true), "認識的人遠了也叫不出名字：" .. s)
	T.eq(a.sight["person_far"], "遠處的人", "算一種看到的東西")
	T.check(not (a.seen and a.seen[b.id]), "沒認出來就不記他最後在哪")
	-- 走近到三十四公尺
	b.obj:set_pos(vector.offset(g, 5, 0, 0))
	T.sleep(1)
	s = seen(a)
	T.check(s:find("乙某（東，幾十步外）站著", 1, true), "三十四公尺認得出是誰：" .. s)
	-- 看著他走回五十八公尺外：還知道是他
	b.obj:set_pos(vector.offset(g, 29, 0, 0))
	T.sleep(1)
	s = seen(a)
	T.check(s:find("乙某（東，幾十步外）", 1, true), "看著走遠的人還叫得出名字：" .. s)
	-- 中間築一道牆：看不到，方位欄記得最後看到他的地方
	for z = -8, 8 do
		for y = 0, 3 do
			core.set_node(vector.offset(g, 0, y, z), { name = "island_nodes:dirt" })
		end
	end
	local snap = island_actors.snapshot(a)
	T.check(not txt(snap["看到"]):find("人", 1, true), "牆後的人看不到：" .. txt(snap["看到"]))
	T.check(txt(snap["方位"]):find("最後看到乙某是在東", 1, true), "方位欄：" .. txt(snap["方位"]))
	-- 站得高就看得過牆（腳下墊六格）；中間斷過，所以只看得出是個人
	local top = vector.offset(g, -29, 0, 0)
	for y = 0, 5 do
		core.set_node(vector.offset(top, 0, y, 0), { name = "island_nodes:dirt" })
	end
	a.obj:set_pos(vector.offset(top, 0, 6, 0))
	T.sleep(1)
	s = seen(a)
	T.check(s:find("一個人（東，幾十步外）", 1, true), "站高了看得過牆：" .. s)
	island_weather.force = nil
	T.remove(a)
	T.remove(b)
end)

case("夜裡：沒有月亮時十五公尺外的人認不出是誰，他站在火邊就認得出來；時刻欄講有沒有月光", function()
	local g, a, b = pair(-200, 300, 15)
	T.set_day(22) -- 登島後第 22 天：半夜月亮不在天上
	core.set_timeofday(0)
	a.tracked = nil -- 天黑前沒有一直看著他
	T.sleep(1)
	local snap = island_actors.snapshot(a)
	T.eq(snap["時刻"], "深夜，沒有月光，很黑", "時刻欄")
	T.check(txt(snap["看到"]):find("一個人（東，不遠處）", 1, true), "看得出是個人、認不出是誰：" .. txt(snap["看到"]))
	-- 一堆剛點著、有柴的火（直接放方塊的火沒有柴，是「只剩餘燼」）
	local fire = vector.offset(g, 9, 0, 0)
	core.set_node(fire, { name = "island_nodes:campfire" })
	island_nodes.light_fire(fire, core.registered_nodes["island_nodes:campfire"]._burn_s, 1)
	T.sleep(2)
	a.tracked = nil
	local s = seen(a)
	T.check(s:find("乙某（東，不遠處）", 1, true), "火光照著就認得出來：" .. s)
	T.check(s:find("有一堆火在東不遠處，燒得正旺", 1, true), "火本身夜裡看得清楚：" .. s)
	core.remove_node(fire)
	-- 滿月（第 37 天半夜；時鐘只往前撥，所以取下一次滿月）：時刻欄講月光
	T.set_day(37)
	core.set_timeofday(0)
	T.eq(island_actors.snapshot(a)["時刻"], "深夜，月光很亮", "滿月")
	core.set_timeofday(0.5)
	island_weather.force = nil
	T.remove(a)
	T.remove(b)
end)

case("火的樣子：三十公尺外白天看得出燒得正旺、火小了的火是一堆火，只剩餘燼的只看得到煙，走到十公尺內才看得出來", function()
	noon()
	local g = T.flat(-40, 300, 24)
	clear_animals(g)
	local st = T.actor(vector.offset(g, -15, 0, 0), {})
	local fire = T.keep(vector.offset(g, 15, 0, 0)) -- 火離人 30 公尺，不在人鎖住的那一圈裡；下面隔著等待改它的資料
	local per = core.registered_nodes["island_nodes:campfire"]._burn_s
	local F = island_nodes.FIRE
	core.set_node(fire, { name = "island_nodes:campfire" })
	island_nodes.light_fire(fire, per, 1)
	T.sleep(1)
	local s = seen(st)
	T.check(s:find("有一堆火在東幾十步外，" .. F.size_zh.lively, 1, true), "燒得正旺的火三十公尺外看得出來：" .. s)
	-- 火上的柴剩不到半根：火小了，火焰小一半，三十公尺還看得出來（白天到 33 公尺）
	core.get_meta(fire):set_float("out_at", island_clock.now() + per * (F.stub_frac + F.lively_fuel) / 2)
	s = seen(st)
	T.check(s:find("有一堆火在東幾十步外，" .. F.size_zh.low, 1, true), "火小了三十公尺外還看得出來：" .. s)
	-- 剩不到一截殘柴：餘燼，三十公尺外看不出是一堆火，只看得到煙
	core.get_meta(fire):set_float("out_at", island_clock.now() + per * F.stub_frac / 2)
	s = seen(st)
	T.check(not s:find("一堆火", 1, true), "餘燼三十公尺外看不出是一堆火：" .. s)
	T.check(s:find("東幾十步外有一道煙", 1, true), "看到的是煙：" .. s)
	-- 走到十公尺內
	st.obj:set_pos(vector.offset(g, 5, 0, 0))
	T.sleep(1)
	s = seen(st)
	T.check(s:find("有一堆火在東不遠處，" .. F.size_zh.embers, 1, true), "走到十公尺看得出是一堆快熄的火：" .. s)
	core.remove_node(fire)
	island_weather.force = nil
	T.remove(st)
end)

case("地上的東西：草叢裡的小東西要走近才認得出來，遠一點只知道地上有東西；沙地上、成堆的看得遠", function()
	noon()
	local g = T.flat(-120, 380, 30)
	clear_animals(g)
	local st = T.actor(g, {})
	core.add_item(vector.offset(g, 15, 0.5, 0), "island_items:axe 1")
	-- 一大堆米放在跟斧頭差不多遠的地方（另一個方向）：同樣在草裡、同樣的距離，差別只在那一堆有多大。
	-- 不放更遠：地上的東西只存在於「啟用中」的區塊，看的人四周只保證 16 公尺（SPEC §4.2 已知限制）
	core.add_item(vector.offset(g, 0, 0.5, 14), "island_items:rice 500")
	T.sleep(2)
	local s = seen(st)
	T.check(not s:find("斧頭", 1, true) and s:find("有東西（東，不遠處）", 1, true), "草叢裡十五公尺外：只知道有東西：" .. s)
	T.check(s:find("地上有米", 1, true), "十四公尺外的一大堆米認得出來：" .. s)
	-- 同一把斧頭，底下換成沙地
	for dx = 13, 17 do
		for dz = -2, 2 do
			core.set_node(vector.offset(g, dx, -1, dz), { name = "island_nodes:sand" })
		end
	end
	s = seen(st)
	T.check(s:find("地上有斧頭", 1, true), "沙地上十五公尺外認得出是斧頭：" .. s)
	island_weather.force = nil
	T.remove(st)
end)

case("動物：大的遠遠認得出是哪一種，草裡的小動物只知道有東西；認不出來的不能當獵物", function()
	noon()
	local g = T.flat(-120, 300, 50)
	clear_animals(g)
	local st = T.actor(vector.offset(g, -20, 0, 0), {})
	-- 兩隻都放在離人 30、40 公尺的地方（不在人鎖住的那一圈裡）；那一塊不在記憶體的話放不上去
	-- 量的是這兩個距離：等的這一秒真實時間就是好幾分鐘模擬時間，T.animal 放出來就站住，不會自己閒晃開好幾公尺
	local buffalo = T.animal("buffalo", T.keep(vector.offset(g, 20, 0.5, 0)))
	local lizard = T.animal("lizard", T.keep(vector.offset(g, -20, 0.5, 30)))
	T.check(buffalo and lizard, "水牛和蜥蜴放得上去")
	T.sleep(1)
	local s = seen(st)
	T.check(s:find("水牛", 1, true), "四十公尺外的水牛認得出來：" .. s)
	T.check(not s:find("蜥蜴", 1, true), "三十公尺外草裡的蜥蜴認不出來：" .. s)
	-- 認不出來的下不了手（D70）：寫名字＝沒有編號；寫那一行「有東西」的暫時號＝照實講看不到牠、不追
	T.eq(T.intent(st, { action = "attack", target = "蜥蜴" }, 20), "對象寫的是「蜥蜴」，沒有編號，沒動手", "寫名字")
	local said = T.act(st, { action = "attack", target = { "有東西", col = "看到" } }, 20)
	T.check(said:find("^看不到 %[%d+%] .+了，沒動手$") and not said:find("蜥蜴", 1, true), "認不出來的下不了手：" .. said)
	T.check(lizard.object:get_pos() and st.act.kind == "idle", "沒有追上去")
	island_animals.remove(buffalo)
	island_animals.remove(lizard)
	island_weather.force = nil
	T.remove(st)
end)

case("遠處的地形：沙灘上看得到山頂、樹林（照 mapgen 的算式，不載入那一帶的地圖）；最多六句；牆擋得住；暴雨裡山看不到", function()
	noon()
	local at = T.ground(482, 0)
	clear_animals(at)
	local st = T.actor(at, {})
	T.sleep(1)
	local snap = island_actors.snapshot(st)
	local land = txt(snap["遠處"])
	T.check(land:find("山頂在西，很遠的地方", 1, true), "看得到山頂：" .. land)
	T.check(land:find("一片樹林在西", 1, true), "看得到樹林：" .. land)
	T.check(#snap["遠處"] <= 6, "最多六句")
	-- 山頂被牆擋住：在人西邊貼身築一道高牆
	for z = -3, 3 do
		for y = 0, 6 do
			core.set_node(vector.offset(at, -2, y, z), { name = "island_nodes:dirt" })
		end
	end
	st.land_cache = nil
	T.check(not txt(island_actors.snapshot(st)["遠處"]):find("山頂", 1, true), "牆擋住了山")
	for z = -3, 3 do
		for y = 0, 6 do
			core.remove_node(vector.offset(at, -2, y, z))
		end
	end
	-- 暴雨（每小時 200 公釐，能見度約三百六十公尺）：四百多公尺外的山看不到
	island_weather.force = { rate = 200, temp = 26, wind = 3 }
	T.check(not txt(island_actors.snapshot(st)["遠處"]):find("山頂", 1, true), "暴雨裡看不到山")
	island_weather.force = nil
	T.remove(st)
end)

case("遠處搭起來的東西：四十公尺外的一排牆講成一處；登記表記得、拆掉就除名；身邊的照舊一個一個列", function()
	noon()
	local g = T.flat(-40, 420, 40)
	clear_animals(g)
	local st = T.actor(vector.offset(g, -25, 0, 0), {})
	T.keep(vector.offset(g, 18, 0, 0)) -- 牆砌在離人 43 公尺的地方，不在人鎖住的那一圈裡
	local function sites_near()
		local n = 0
		for _, s in ipairs(island_core.structures.sites()) do
			if vector.distance(s, g) < 40 then
				n = n + s.n
			end
		end
		return n
	end
	T.eq(sites_near(), 0, "本來沒有構件")
	for z = -2, 2 do
		for y = 0, 1 do
			core.set_node(vector.offset(g, 18, y, z), { name = "island_nodes:bamboo_wall" })
		end
	end
	T.eq(sites_near(), 10, "放下去就登記")
	local s = seen(st)
	T.check(s:find("搭起來的構件（東，幾十步外）", 1, true), "四十三公尺外講成一處：" .. s)
	T.check(not s:find("一面竹牆", 1, true), "不一個一個列：" .. s)
	island_core.structures.reload()
	T.eq(sites_near(), 10, "重讀存檔後還在")
	-- 走到旁邊：一個一個列、不再講成一處
	st.obj:set_pos(vector.offset(g, 14, 0, 0))
	T.sleep(1)
	s = seen(st)
	T.check(s:find("一面竹牆", 1, true) and not s:find("處搭起來的構件", 1, true), "身邊的一個一個列：" .. s)
	for z = -2, 2 do
		for y = 0, 1 do
			core.remove_node(vector.offset(g, 18, y, z))
		end
	end
	T.eq(sites_near(), 0, "拆掉就除名")
	island_weather.force = nil
	T.remove(st)
end)

case("快照上限：四十個人加一地的東西，「看到」不超過二十四句、遠處的併句；量每輪感知的耗時與字數", function()
	noon()
	local g = T.flat(-200, 220, 60)
	clear_animals(g)
	local me = T.actor(g, {}, { name = "看的人" })
	local others = {}
	for i = 1, 12 do -- 身邊一圈認得出來的人
		others[#others + 1] = T.actor(vector.offset(g, math.cos(i) * 8, 0, math.sin(i) * 8), {}, { name = "近" .. i })
		me.known[others[i].id] = others[i].name -- 認識的人才叫得出名字（不認識的是「一個陌生人」）
	end
	for i = 1, 28 do -- 五十幾公尺外一排只看得出是人的
		others[#others + 1] = T.actor(vector.offset(g, 56, 0, -28 + i * 2), {}, { name = "遠" .. i })
	end
	for i = 1, 20 do
		core.add_item(vector.offset(g, -6 - i % 5, 0.5, -10 + i), "island_items:rice 40")
	end
	T.sleep(2)
	local snap = island_actors.snapshot(me)
	local s = txt(snap["看到"])
	T.check(#snap["看到"] <= island_actors.SIGHT.seen_max, "不超過上限（" .. #snap["看到"] .. " 句）")
	T.check(s:find("個人（東，幾十步外）", 1, true), "遠處的人併成一句：" .. s)
	local named = 0
	for _ in s:gmatch("近%d+（") do
		named = named + 1
	end
	T.eq(named, 12, "擠掉的不是人：身邊十二個人都在（" .. s .. "）")
	-- 量測（只記錄，不設門檻）：一輪快照的耗時與序列化後的長度
	local t0 = core.get_us_time()
	local N = 50
	for _ = 1, N do
		me.land_cache = nil -- 每一輪都重算遠處的地形（最壞情形）
		snap = island_actors.snapshot(me)
	end
	core.log("action", ("[selftest] 　快照量測（40 人、20 堆東西）：每輪 %.2f 毫秒、%d 位元組、看到 %d 句")
		:format((core.get_us_time() - t0) / N / 1000, #core.write_json(snap), #snap["看到"]))
	for _, o in ipairs(others) do
		T.remove(o)
	end
	island_weather.force = nil
	T.remove(me)
end)
