-- 開局機制（SPEC §8、§9、§3.5.1、§4.2／D35）。全程不呼叫模型：出發前決定用假的回覆。

local case, T = island_selftest.case, island_selftest.T
-- 全島生成要好幾分鐘；平常的測試關掉它（只生成四個沙灘），要量時間時把測試設定打開
local PREGEN_WAIT = core.settings:get_bool("island_opening_pregen", true) and 1800 or 120

-- 一船的貨箱裡現在有什麼：物品 id → 數量
local CRATE_FIND_M = 20 -- 貨箱在登陸點四周多遠內找（公尺）
local function crate_items(ship)
	local at = { x = ship.x, y = 2, z = ship.z }
	-- 找之前先把那一帶讀回記憶體：貨箱那一塊不一定是誰腳下的那一塊，人剛放上去、鎖定還沒生效的那一兩秒裡
	-- 它照樣可能閒置期滿被卸掉，沒載入的地方找方塊會悄悄略過（變成「沙灘上沒有貨箱」）
	core.load_area(vector.offset(at, -CRATE_FIND_M, -8, -CRATE_FIND_M), vector.offset(at, CRATE_FIND_M, 8, CRATE_FIND_M))
	local cpos = island_crate.near(at, CRATE_FIND_M)
	T.check(cpos, ship.zh .. " 的沙灘上有貨箱")
	local out = {}
	for _, it in ipairs(island_crate.contents(cpos)) do
		out[it.name] = it.count
	end
	return out, cpos
end

local function ground_items(pos, r)
	local out = {}
	for _, o in ipairs(core.get_objects_inside_radius(pos, r)) do
		local le = o:get_luaentity()
		if le and le.name == "__builtin:item" and le.itemstring ~= "" then
			local name = le.itemstring:match("^(%S+)")
			out[name] = (out[name] or 0) + (tonumber(le.itemstring:match("%s(%d+)$")) or 1)
		end
	end
	return out
end

-- 回報句裡的編號換成 [n]、座標換成 (x, y, z)（號、座標每次跑都不一樣；句子其餘照原樣比）
local function nos(text)
	return (tostring(text):gsub("%[%d+%]", "[n]"):gsub("%(%-?%d+, %-?%d+, %-?%d+%)", "(x, y, z)"))
end

case("負重：拿得動多少拿多少、指名與數量、多的落在腳邊、放下指定數量", function()
	local p = T.flat(300, 160)
	local st = T.actor(p, {}, { weight = 58 }) -- 上限 29 公斤
	T.sleep(1)
	core.add_item(vector.offset(p, 2, 0.3, 0), "island_items:rice 1800")
	core.add_item(vector.offset(p, 0, 0.3, 2), "island_items:axe 4")
	core.add_item(vector.offset(p, -2, 0.3, 0), "island_items:log 3")
	T.sleep(1.5)
	local snap = table.concat(island_actors.snapshot(st)["看到"], "｜")
	T.check(snap:find("米（一斤裝）×1800", 1, true), "看得到一堆米和數量：" .. snap)

	-- 對象寫「看到」欄那一堆的編號，幾個寫在 count（SPEC §4.3 拿取/放下）
	local axe, rice, log = { "斧頭", col = "看到" }, { "米（一斤裝）", col = "看到" }, { "原木", col = "看到" }
	local wake = T.act(st, { action = "pick_up", target = axe })
	T.check(wake:find("斧頭有 4 個，沒寫幾個，沒拿$"), "沒寫幾個不拿：" .. wake)
	T.eq(T.count(st, "island_items:axe"), 0, "沒寫幾個：一把都沒拿")
	-- 成功的回報帶他寫的那一行的編號（SPEC §4.3 拿取/放下）
	T.eq(nos(T.act(st, { action = "pick_up", target = axe, count = "1" })), "撿起了 [n] 斧頭 1 個", "指名拿一把斧頭")
	T.eq(T.count(st, "island_items:axe"), 1, "只拿一把")
	T.eq(ground_items(p, 6)["island_items:axe"], 3, "地上還有三把")
	T.eq(T.count(st, "island_items:rice"), 0, "沒指名的米沒被順手拿走")

	T.eq(nos(T.act(st, { action = "pick_up", target = rice, count = "10" })), "撿起了 [n] 米（一斤裝） 10 個", "拿十斤米")
	T.eq(T.count(st, "island_items:rice"), 10, "十斤")
	-- 現在身上 1.5＋6＝7.5 公斤；再拿米：拿得動 (29−7.5)/0.6＝35 斤
	T.eq(nos(T.act(st, { action = "pick_up", target = rice, count = "全部" })), "撿起了 [n] 米（一斤裝） 35 個，其餘的拿不動，還在地上",
		"拿到拿不動為止")
	T.eq(T.count(st, "island_items:rice"), 45, "共 45 斤")
	T.eq(ground_items(p, 6)["island_items:rice"], 1755, "地上的米一斤都沒憑空消失")
	T.check(island_actors.carried_kg(st) <= 29, "沒有超過體重的一半")
	T.check(table.concat(island_actors.snapshot(st)["身體"], "｜"):find("身上背的東西很重", 1, true), "身體覺得重")
	T.eq(T.act(st, { action = "pick_up", target = log, count = "1" }), "身上的東西已經重得拿不動了", "原木二十公斤，拿不動")

	-- 放下：對象寫「身上」欄那一行的編號；沒寫、寫得不對＝什麼都沒放下
	local mine = { "米（一斤裝）", col = "身上" }
	wake = T.act(st, { action = "put_down", target = mine })
	T.check(wake:find("米（一斤裝）有 45 個，沒寫幾個，沒放下$"), "沒寫幾個不放：" .. wake)
	T.eq(T.intent(st, { action = "put_down", count = "40" }), "沒寫要放下哪一樣，沒放下", "沒寫對象")
	T.eq(T.intent(st, { action = "put_down", target = "米", count = "40" }), "對象寫的是「米」，沒有編號，沒放下", "寫名字不認")
	wake = T.act(st, { action = "put_down", target = log, count = "1" })
	T.check(wake:find("，不在身上，沒放下$"), "地上的東西放不下：" .. wake)
	T.eq(T.count(st, "island_items:rice"), 45, "寫得不對：米都還在身上")
	T.eq(nos(T.act(st, { action = "put_down", target = mine, count = "40" })), "放下了 [n] 米（一斤裝） 40 個，在 (x, y, z)，是 [n]", "放下四十斤")
	T.eq(T.count(st, "island_items:rice"), 5, "身上剩五斤")
	T.eq(nos(T.act(st, { action = "pick_up", target = log, count = "全部" })), "撿起了 [n] 原木 1 個，其餘的拿不動，還在地上", "現在拿得動一根原木")
	T.eq(T.count(st, "island_items:log"), 1, "只拿得動一根")
	T.eq(ground_items(p, 6)["island_items:log"], 2, "另外兩根還在地上")

	-- 收成、砍樹這類直接入手的：超過的落在腳邊
	local before = ground_items(p, 6)["island_items:paddy"] or 0
	island_actors.add_to_held(st, "island_items:paddy", 100)
	local held = T.count(st, "island_items:paddy")
	T.check(held > 0 and held < 100, "只留下拿得動的（" .. held .. " 斤）")
	T.sleep(0.5)
	T.eq((ground_items(p, 6)["island_items:paddy"] or 0) - before, 100 - held, "多的落在腳邊，一斤不少")
	T.check(island_actors.snapshot(st)["剛剛"]:find("落在腳邊", 1, true), "他知道東西掉了")
	T.remove(st)
end)

-- 四個登陸點（人站的每一格、貨箱那一格）都是乾的陸地，四個方向一模一樣（SPEC §8.3、§3.1 四向公平）。
-- 東岸 x≈476–496 一帶有比海面低的窪地（海水灌進來成潟湖）；登陸點在它內側，這裡釘住不要落進水裡
case("四個登陸點：人站的每一格、貨箱那一格都是乾地，四個方向的高度、地面一模一樣", function()
	local function liquid(p)
		local def = core.registered_nodes[core.get_node(p).name]
		return def and def.liquidtype and def.liquidtype ~= "none"
	end
	local ref
	for _, ship in ipairs(island_opening.SHIPS) do
		local crate, people = island_opening.layout(ship)
		local cells = { crate }
		for _, c in ipairs(people) do
			cells[#cells + 1] = c
		end
		local got = T.emerge({ x = ship.x - 24, y = -16, z = ship.z - 24 }, { x = ship.x + 24, y = 60, z = ship.z + 24 }, function()
			local out = {}
			for i, c in ipairs(cells) do
				local y = island_opening.ground_y(c.x, c.z)
				local what = ("%s的第 %d 格 (%d,%d)"):format(ship.zh, i, c.x, c.z)
				T.check(y, what .. "找得到地面")
				T.check(not liquid({ x = c.x, y = y, z = c.z }) and not liquid({ x = c.x, y = y + 1, z = c.z }),
					what .. "是乾地（站的那一格沒有水）")
				out[i] = y .. " " .. core.get_node({ x = c.x, y = y - 1, z = c.z }).name
			end
			return table.concat(out, "｜")
		end)
		core.log("action", "[selftest] 　" .. ship.zh .. "：" .. got)
		ref = ref or got
		T.eq(got, ref, ship.zh .. "跟" .. island_opening.SHIPS[1].zh .. "一樣（每一格的高度與地面）")
		-- 登陸點往海那一段的地形（印出來看：岸邊有沒有比海面低、灌了海水的窪地）
		local len = math.sqrt(ship.x * ship.x + ship.z * ship.z)
		local ux, uz = ship.x / len, ship.z / len
		local prof = T.emerge({ x = math.min(ship.x, ux * 515) - 2, y = -8, z = math.min(ship.z, uz * 515) - 2 },
			{ x = math.max(ship.x, ux * 515) + 2, y = 8, z = math.max(ship.z, uz * 515) + 2 }, function()
			local out = {}
			for r = 450, 510, 2 do
				local x, z = math.floor(ux * r + 0.5), math.floor(uz * r + 0.5)
				local h = island_mapgen.height(x, z)
				out[#out + 1] = r .. ":" .. h .. (liquid({ x = x, y = h + 1, z = z }) and "水" or "")
			end
			return table.concat(out, " ")
		end)
		core.log("action", "[selftest] 　" .. ship.zh .. "往海：" .. prof)
	end
end)

case("上岸：十個人站在沙灘、船貨裝在貨箱裡、看得到貨箱的人拿得到裡面的東西、知道自己是誰和同船的人、不認得別船的人", function()
	local ship, other = island_opening.SHIPS[1], island_opening.SHIPS[4]
	T.ground(ship.x, ship.z)
	T.ground(other.x, other.z)
	local plan = island_opening.validate(island_opening.default_plan(ship.id))
	plan.people[1].relation = "陳石的哥哥"
	-- 再帶兩隻雞：活的牲口不在貨箱裡，要另外講
	for _, g in ipairs(island_opening.GOODS) do
		if g.animal == "chicken" then
			plan.cargo[#plan.cargo + 1] = { good = g, count = 2 }
		end
	end
	local landed, err = island_opening.land(ship, plan, nil)
	T.check(landed, "上岸：" .. tostring(err))
	T.eq(#landed, 10, "十個人")
	T.sleep(2)
	local me = landed[1]
	local pos = me.obj:get_pos()
	T.check(pos.y > 0.5 and not me.in_water, "站在岸上，不在水裡")
	T.eq(#me.held, 0, "身上什麼都沒有")
	T.eq(me.body.weight, 58, "男 58 公斤")
	T.eq(landed[2].body.weight, 50, "女 50 公斤")
	T.check(not me.brain, "自動測試不接大腦")

	local inside, cpos = crate_items(ship)
	for _, c in ipairs(plan.cargo) do
		if not c.good.animal then
			T.eq(inside[c.good.item], c.count, "貨箱裡有 " .. c.good.zh .. "×" .. c.count)
		end
	end
	T.eq(next(ground_items(pos, 20)), nil, "沙灘上沒有散落的東西")

	-- 前面的案例已經把時鐘撥過好幾年；年紀＝上船時的 27 歲＋登島後過了幾年
	local age = 27 + island_clock.years_since_landing()
	local snap = island_actors.snapshot(me)
	local self_txt = table.concat(snap["自己"], "｜")
	T.check(self_txt:find("林阿水，男，" .. age .. " 歲", 1, true), "自己：" .. self_txt)
	T.check(self_txt:find("陳石的哥哥", 1, true), "出發前的關係原文照給")
	-- 同船的人彼此認識：名字、性別、年紀、關係都知道
	local mates_txt = self_txt:match("同船來的人（一起出發、一路同船，彼此都認識）：(.*)") or ""
	local m2 = landed[2]
	T.check(mates_txt:find(("%s（%s，%d 歲"):format(m2.name, m2.sex, m2.age + island_clock.years_since_landing()), 1, true),
		"知道同船的人的性別年紀：" .. mates_txt)
	local self2 = table.concat(island_actors.snapshot(m2)["自己"], "｜")
	T.check(self2:find("林阿水（男，" .. age .. " 歲；陳石的哥哥）", 1, true), "別人也知道他跟誰是什麼關係：" .. self2)
	T.check(not core.write_json(snap):find("不相識", 1, true), "同船的人不會互不相識")
	T.check(mates_txt:find("鄭火", 1, true) and not mates_txt:find("林阿水", 1, true), "名單不含自己：" .. mates_txt)
	T.eq(snap["剛剛"], "船靠了岸，剛踏上這座島的沙灘；船上帶來的東西都裝在沙灘上的貨箱裡", "第一句剛剛")
	-- 東西是他們自己裝上船的：知道帶了什麼
	T.check(self_txt:find("出發時船上帶的東西（上岸時都裝在貨箱裡）：", 1, true)
		and self_txt:find(island_actors.item_zh(plan.cargo[1].good.item) .. "×" .. plan.cargo[1].count, 1, true), "知道船上帶了什麼：" .. self_txt)
	local cargo_at = select(2, self_txt:find("出發時船上帶的東西（上岸時都裝在貨箱裡）：", 1, true))
	local cargo_txt = cargo_at and island_refs.before(self_txt:sub(cargo_at + 1), { "｜" }) or ""
	T.check(not cargo_txt:find("雞", 1, true), "牲口不列在「裝在貨箱裡」那一句：" .. cargo_txt)
	T.check(self_txt:find("船上帶來的牲口（活的，不在貨箱裡；上岸時放在貨箱旁，沒有拴）：雞×2", 1, true), "知道帶了活的雞：" .. self_txt)
	-- 貨箱在幾步外。它跟別的箱籃架櫃一樣是構件（SPEC §3.5.1 存放）：看得到的人「看到」欄有它、講的遠近照距離；
	-- 貨箱在哪不另外塞給他——方位欄只講上岸的地方，不講貨箱
	local n_seen = 0
	for _, who in ipairs(landed) do
		local wsnap = island_actors.snapshot(who)
		local d = vector.distance(who.obj:get_pos(), cpos)
		local cw = island_actors.dist_word(d)
		local crate_seen
		for _, s in ipairs(wsnap["看到"]) do
			if T.bare(s):find("一個貨箱（", 1, true) == 1 then
				crate_seen = s
			end
		end
		if crate_seen then
			n_seen = n_seen + 1
			T.check(crate_seen:find(cw, 1, true), who.name .. " 看到欄講貨箱" .. cw .. "：" .. crate_seen)
		else
			T.check(d > island_actors.sight_r("part"), who.name .. " 看到欄沒有貨箱，是因為真的看不到（離 " .. d .. " m）")
		end
		local places = T.bare(wsnap["方位"] or {})
		T.check(places:find("上岸的地方在", 1, true) == 1, who.name .. " 方位欄講上岸的地方：" .. places)
		T.check(not places:find("貨箱", 1, true), who.name .. " 方位欄不講貨箱在哪：" .. places)
	end
	core.log("action", ("[selftest] 　十個人裡 %d 個看得到貨箱"):format(n_seen))
	T.check(n_seen >= 5, "大多數人看得到貨箱（" .. n_seen .. " 個）")
	T.eq(me.crate, nil, "角色身上不再記著貨箱的固定座標")
	T.eq(snap["貨箱裡"], nil, "沒有另外的「貨箱裡」一欄")
	-- 物資拿得到：人在箱邊（直接放過去——登陸點在樹林帶裡，走不走得過去看樹和人怎麼站，不是這一條要驗的），
	-- 寫箱裡那一行的編號拿一個
	local first = plan.cargo[1].good.item
	me.obj:set_pos(vector.add(vector.offset(cpos, 0, 0.5, 0), vector.multiply(vector.direction(cpos, vector.new(pos.x, cpos.y, pos.z)), 2)))
	T.sleep(1)
	local took = T.act(me, { action = "pick_up", target = { island_items.label(first), col = "貨箱裡" }, count = "1" }, 30)
	T.eq(T.bare(took), "從貨箱拿了 " .. island_items.label(first) .. " 1 個", "從貨箱拿到船上帶來的東西")
	T.eq(T.count(me, first), 1, "東西在身上")
	T.eq(island_crate.count(cpos, first), plan.cargo[1].count - 1, "箱裡少了一個")
	-- 還裝著一船的貨：整個拿不起來（跟木箱同一句）
	T.eq(T.act(me, { action = "pick_up", target = { "貨箱", col = "看到" } }, 30), "貨箱裡面還有東西，整個拿不起來", "裝著貨的貨箱拿不起來")
	T.eq(core.get_node(cpos).name, island_crate.NODE, "貨箱還在原地")
	-- 放回去、站回原位：後面的檢查（和接著用這一船人的案例）照剛上岸的樣子
	T.check(T.act(me, { action = "put_down", target = T.item(me, first), count = "1", to = { "貨箱", col = "看到" } }, 30)
		:find("放進了", 1, true), "放回貨箱：" .. tostring(me.wake))
	me.obj:set_pos(pos)
	T.sleep(1)
	snap = island_actors.snapshot(me)
	local seen = table.concat(snap["看到"], "｜")
	T.check(seen:find("陳石（", 1, true), "認得同船的人：" .. seen)
	for _, word in ipairs({ "東船", "east", "族", "隊" }) do
		T.check(not core.write_json(snap):find(word, 1, true), "快照不該有船或族的標籤「" .. word .. "」")
	end

	-- 另一艘船的人走到面前：是陌生人
	local stranger = island_opening.land(other, island_opening.validate(island_opening.default_plan(other.id)), nil)[1]
	stranger.obj:set_pos(vector.offset(pos, 3, 0.5, 0))
	T.sleep(1)
	seen = table.concat(island_actors.snapshot(me)["看到"], "｜")
	T.check(not seen:find(stranger.name, 1, true), "別船的人是陌生人：" .. seen)
	-- 陌生人看得出性別與大概年紀（SPEC §4.2「一個陌生男人，年約三十」），跟遺體同一套講法
	local kind, age_note = island_actors.looks_of(stranger.sex, stranger.age)
	T.check(stranger.sex and stranger.age and age_note, "登岸的人有性別、年紀")
	T.check(seen:find("一個陌生" .. kind .. "，" .. age_note .. "（", 1, true), "看得出是" .. kind .. "、" .. age_note .. "：" .. seen)

	-- 第一年過完，年紀長一歲
	island_clock.advance(365 * 86400)
	T.check(table.concat(island_actors.snapshot(me)["自己"], "｜"):find((age + 1) .. " 歲", 1, true), "過了一年長一歲")
	island_opening._test_landed = landed
end)

-- 2027-01-02 完整測試（22 組同時跑、機器很忙）時上一條偶發「另一艘船放不上人」的根因：
-- 另一艘船的沙灘在要過地形之後、真的放人之前閒置期滿被卸掉，整柱讀出來是 ignore，
-- 放人的那一步把它當成「這裡沒有地」。這裡把它排成必然（引擎設定不動）：
-- 在沒有動物會鎖到的遠海上鋪一塊地當沙灘，等它真的被卸掉再放人
local FAR_BEACH = { x = 2400, z = 0 } -- 離島夠遠的海上（公尺）
local FAR_BEACH_R = 32               -- 鋪多大（公尺）；比一船人排開的範圍大
local FAR_BEACH_Y = 1                -- 鋪在海面上一格
local UNLOAD_WAIT_S = 90             -- 等卸載最多等多久（秒）：期限 29 秒、每 2.95 秒檢查一次
case("上岸的那塊沙灘讀不到（沒生成過）就照實說讀不到、不放人；生成過但被卸掉了，先讀回來照樣上岸", function()
	local ship = table.copy(island_opening.SHIPS[4])
	ship.x, ship.z = FAR_BEACH.x, FAR_BEACH.z
	local plan = island_opening.validate(island_opening.default_plan(ship.id))
	local at = { x = ship.x, y = FAR_BEACH_Y, z = ship.z }
	local function people_here()
		local n = 0
		for _, st in pairs(island_actors.all()) do
			n = n + ((not st.dead and vector.distance(st.last_pos or at, at) < 2 * FAR_BEACH_R) and 1 or 0)
		end
		return n
	end
	local people0 = people_here()

	-- 沒生成過：整柱是 ignore
	T.eq(core.get_node(at).name, "ignore", "還沒生成過的海上讀出來是 ignore")
	local landed, err = island_opening.land(ship, plan, nil)
	T.check(not landed and tostring(err):find("沙灘讀不到", 1, true), "沒生成過：說的是讀不到（" .. tostring(err) .. "）")
	T.eq(island_crate.near(at, FAR_BEACH_R), nil, "讀不到的時候沒有放貨箱")

	-- 生成過、只有海：這才是「放不上去」；接著鋪一塊地
	local minp = { x = ship.x - FAR_BEACH_R, y = -16, z = ship.z - FAR_BEACH_R }
	local maxp = { x = ship.x + FAR_BEACH_R, y = 60, z = ship.z + FAR_BEACH_R }
	local sea_err = T.emerge(minp, maxp, function()
		local _, e = island_opening.land(ship, plan, nil)
		for x = minp.x, maxp.x do
			for z = minp.z, maxp.z do
				core.set_node({ x = x, y = FAR_BEACH_Y, z = z }, { name = "island_nodes:sand" })
			end
		end
		return e
	end)
	T.check(tostring(sea_err):find("放不上沙灘", 1, true), "只有海：說的是放不上沙灘（" .. tostring(sea_err) .. "）")
	T.eq(people_here(), people0, "放不上去的時候一個人都沒放")

	-- 等那塊地真的被卸掉（沒有人、沒有動物鎖著它）
	T.wait(function() return not core.compare_block_status(at, "loaded") end, UNLOAD_WAIT_S, "那塊沙灘閒置期滿被卸掉")
	T.eq(core.get_node(at).name, "ignore", "被卸掉之後讀出來是 ignore")
	landed, err = island_opening.land(ship, plan, nil)
	T.check(landed, "被卸掉的沙灘先讀回來，照樣上岸：" .. tostring(err))
	T.eq(#landed, island_opening.PEOPLE, "整船的人都放上去了")
	T.eq(landed[1].obj:get_pos().y, FAR_BEACH_Y + 1, "站在鋪的那塊地上")
	T.check(island_crate.near(at, FAR_BEACH_R), "貨箱也放上去了")
	for _, st in ipairs(landed) do
		island_actors.despawn(st)
		island_actors.forget(st.id)
	end
end)

case("存檔接續：人的身體、身上的東西、記憶、認識的人原樣放回；做到一半的事不保留", function()
	local st = island_opening._test_landed[3]
	st.held = { { name = "island_items:rice", count = 7 }, { name = "island_items:axe", count = 1 } }
	island_actors.remember(st, "溪在西邊")
	st.body.water_deficit = 1.25
	st.wake = "剛喝了水"
	island_actors.apply_intent(st, { action = "rest" })
	local rec = core.deserialize(core.serialize(island_actors.record(st)))
	T.check(rec and not rec.act and not rec.obj, "進行中的動作與實體不進存檔")
	local id, pos = st.id, vector.round(st.obj:get_pos())
	island_actors.despawn(st)
	island_actors.forget(id)

	local back = island_actors.restore(rec)
	T.check(back, "放回去")
	T.eq(back.id, id, "編號不變（別人是用編號記得他的）")
	T.eq(back.name, st.name, "名字")
	T.check(vector.distance(back.obj:get_pos(), pos) < 1.5, "原地")
	T.eq(T.count(back, "island_items:rice"), 7, "米還在")
	T.eq(back.body.water_deficit, 1.25, "身體狀態")
	T.eq(back.memory[#back.memory], "溪在西邊", "記憶")
	T.eq(back.sex, st.sex, "性別")
	T.eq(back.ship, st.ship, "哪艘船")
	T.eq(back.act.kind, "idle", "站著，等重新想")
	local mate = island_opening._test_landed[1]
	T.eq(back.known[mate.id], mate.name, "還認得同船的人")
	T.eq(mate.known[back.id], back.name, "同船的人也還認得他")
	T.check(table.concat(island_actors.snapshot(back)["自己"], "｜"):find(back.name, 1, true), "自己欄還在")

	-- 死人不進存檔
	island_actors.die(back, "測試")
	T.eq(island_actors.record(back), nil, "死了的人不存")
end)

case("世界暫停：時間、身體、動作全部停住；恢復後接著走", function()
	local p = T.flat(300, 200)
	local st = T.actor(p, {})
	T.sleep(1)
	island_actors.apply_intent(st, { action = "rest" })
	island_speed.pause("測試", "test")
	local t0, thirst0, left0 = island_clock.now(), st.body.water_deficit, st.act.left
	T.sleep(3)
	T.eq(island_clock.now(), t0, "模擬時鐘沒走")
	T.eq(st.body.water_deficit, thirst0, "身體沒有變渴")
	T.eq(st.act.left, left0, "手上的事沒有進展")
	T.eq(core.settings:get("time_speed"), "0", "日夜停住")
	island_speed.resume()
	T.sleep(2)
	T.check(island_clock.now() > t0, "恢復後時鐘繼續走")
	T.check(st.body.water_deficit > thirst0, "身體繼續變渴")
	T.check(tonumber(core.settings:get("time_speed")) > 0, "日夜恢復")
	T.remove(st)
end)

case("大腦回應的分類：成了／那個人稍後再問／整個世界暫停／被拒絕不重試；禁用模型", function()
	local c = island_brain.classify
	local function kind(res)
		return (c(res))
	end
	T.eq(kind({ succeeded = true, code = 200, data = '{"intent":{"action":"rest"}}' }), "ok", "200")
	T.eq(kind({ succeeded = true, code = 422, data = '{"error":"x","kind":"bad_output"}' }), "retry", "格式不對只重問")
	-- 400（禁用的模型、請求有問題）重問也一樣：不能重試，原因照服務說的帶回來
	local k400, why400 = c({ succeeded = true, code = 400,
		data = '{"error":"模擬角色不能用這個模型（D21）：claude-fable-5-2","kind":"forbidden_model"}' })
	T.eq(k400, "refused", "400 不重問")
	T.eq(why400, "模擬角色不能用這個模型（D21）：claude-fable-5-2", "400 的原因照服務說的")
	T.eq(kind({ succeeded = true, code = 429, data = '{"error":"到每日上限","kind":"daily_cap"}' }), "pause", "上限")
	T.eq(kind({ succeeded = true, code = 503, data = '{"error":"rate limit","kind":"model_error"}' }), "pause", "限流")
	T.eq(kind({ succeeded = false, code = 0, data = "" }), "pause", "連不上")
	local _, why = c({ succeeded = true, code = 429, data = '{"error":"到每日上限"}' })
	T.eq(why, "到每日上限", "暫停的原因照服務說的")
	T.check(island_brain.model_allowed("claude-haiku-5-5"), "haiku 可以")
	T.check(not island_brain.model_allowed("claude-fable-5-2"), "fable 不行")
	T.check(not island_brain.model_allowed("Claude-Mythos-5"), "mythos 不行")
	local dummy = { }
	T.check(not island_brain.enable(dummy, "claude-fable-5-2") and not dummy.brain, "不會把禁用模型接到角色上")
end)

case("開局流程：四族各問一次、不合重問、再不合用預設、叫不到模型就中止不上岸", function()
	local real = island_brain.prepare
	local asked, mode = {}, "down"
	island_brain.prepare = function(model, ship, input, cb)
		asked[ship] = (asked[ship] or 0) + 1
		local again = input["上一次的清單哪裡不合"]
		core.after(0.2, function()
			if mode == "down" then
				return cb(nil, "今天已經到每日上限")
			end
			local plan = island_opening.default_plan(ship)
			if ship == "west" then
				plan.cargo[1].count = 99999 -- 兩次都超重
			elseif ship == "south" and not again then
				plan.people[1].age = 99 -- 第一次不合，第二次改好
			elseif ship == "north" then
				plan.cargo = { { item = "米", count = 500 }, { item = "斧頭", count = 10 } }
			end
			cb(plan)
		end)
	end
	-- 清掉前面案例放在沙灘上的人
	for _, st in pairs(island_actors.all()) do
		if st.ship and not st.dead then
			island_actors.despawn(st)
			island_actors.forget(st.id)
		end
	end


	local ok, msg = island_opening.start()
	T.check(ok, "開始：" .. tostring(msg))
	T.wait(function() return island_opening.state() == "" end, PREGEN_WAIT, "叫不到模型：開局中止")
	local n = 0
	for _, st in pairs(island_actors.all()) do
		n = n + ((st.ship and not st.dead) and 1 or 0)
	end
	T.eq(n, 0, "中止時沒有任何人上岸")
	for _, ship in ipairs(island_opening.SHIPS) do
		T.check(island_opening.beach_ready(ship), ship.zh .. " 的沙灘讀得到")
	end
	T.check(not island_opening.beach_ready({ x = 0, z = 900 }), "沒生成過的地方讀不到")

	mode, asked = "up", {}
	T.check(island_opening.start(), "排除後可以再開")
	T.wait(function() return island_opening.state() == "done" end, PREGEN_WAIT, "開局完成")
	T.eq(asked.east, 1, "東船問一次")
	T.eq(asked.west, 2, "西船問兩次")
	T.eq(asked.south, 2, "南船問兩次")
	T.eq(asked.north, 1, "北船問一次")
	local by_ship = {}
	for _, st in pairs(island_actors.all()) do
		if st.ship and not st.dead then
			by_ship[st.ship] = (by_ship[st.ship] or 0) + 1
			T.eq(st.brain, "claude-haiku-5-5", "接上預設模型")
			st.brain = nil -- 測試不真的呼叫
		end
	end
	for _, ship in ipairs(island_opening.SHIPS) do
		T.eq(by_ship[ship.id], island_opening.PEOPLE, ship.zh .. " 的人都上岸了")
	end
	T.sleep(2)
	local by_id = {}
	for _, ship in ipairs(island_opening.SHIPS) do
		by_id[ship.id] = ship
	end
	local north, west = crate_items(by_id.north), crate_items(by_id.west)
	T.eq(north["island_items:rice"], 500, "北船照自己的清單：米 500")
	T.eq(north["island_items:axe"], 10, "北船：斧頭 10")
	T.eq(north["island_items:hoe"], nil, "北船沒帶鋤頭就是沒有")
	T.eq(west["island_items:rice"], 1800, "西船兩次不合：用預設清單")
	T.eq(island_clock.day(), 0, "登島是第 0 天")
	T.check(math.abs(island_clock.hour() - 0.24 * 24) < 1, "清晨")
	local again, why = island_opening.start()
	T.check(not again and why:find("已經開過局", 1, true), "一個世界只能開一次")
	island_brain.prepare = real
end)
