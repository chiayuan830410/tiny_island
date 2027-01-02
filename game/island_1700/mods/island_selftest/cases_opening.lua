-- 開局機制（SPEC §8、§9、§3.5.1、§4.2／D35）。全程不呼叫模型：出發前決定用假的回覆。

local case, T = island_selftest.case, island_selftest.T
-- 全島生成要好幾分鐘；平常的測試關掉它（只生成四個沙灘），要量時間時把測試設定打開
local PREGEN_WAIT = core.settings:get_bool("island_opening_pregen", true) and 1800 or 120

-- 一船的貨箱裡現在有什麼：物品 id → 數量
local CRATE_FIND_M = 20 -- 貨箱在登陸點四周多遠內找（公尺）
local HEN_NEAR_M = 4    -- 「卸在貨箱旁」＝離貨箱多遠內（公尺）；程式放在 3 公尺的圈上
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

-- 一個人站的地方（腳的位置 pos）：腳那一格是海水、腳下是實心的地、水深及腰、水面以上一路露天（SPEC §8.3）。
-- 不問 island_actors.waist_deep（那是挑格子用的同一份程式），這裡自己一格一格讀。回傳水深（公尺）
local SKY_Y = 60 -- 頭上看到多高（公尺）：開局讀進記憶體的高度範圍的頂
local function check_waist_deep(pos, who)
	local x, z, fy = math.floor(pos.x + 0.5), math.floor(pos.z + 0.5), math.floor(pos.y + 1)
	-- 頭上要一路讀到 SKY_Y：站著的人只鎖住身邊的區塊，更高的那幾塊不一定還在記憶體裡（生成過了，讀得回來）
	core.load_area({ x = x, y = fy - 1, z = z }, { x = x, y = SKY_Y, z = z })
	local function name(y)
		return core.get_node({ x = x, y = y, z = z }).name
	end
	T.check(island_actors.SEAW[name(fy)], who .. " 腳那一格是海水：" .. name(fy))
	local under = core.registered_nodes[name(fy - 1)]
	T.check(under and under.walkable, who .. " 腳下是實心的地：" .. name(fy - 1))
	T.eq(pos.y, fy - 0.5, who .. " 腳踩在水底上")
	local top = fy
	while island_actors.SEAW[name(top + 1)] do
		top = top + 1
	end
	local depth = top + 0.5 - pos.y
	local W = island_pace.CFG
	T.check(depth > W.wade_knee_m and depth <= W.wade_waist_m, who .. " 水深及腰（比膝深、不過腰）：" .. depth .. " m")
	-- 頭（身體模型 1.8 m）在水面上，而且水面以上一路到頂都是空氣：頭不在樹葉裡、不在樹冠下
	T.check(pos.y + 1.8 > top + 0.5, who .. " 頭露在水面上")
	for y = top + 1, SKY_Y do
		if name(y) ~= "air" then
			T.check(false, ("%s 頭上 y=%d 不是空氣：%s"):format(who, y, name(y)))
		end
	end
	return depth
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

-- 四個登陸點：貨箱那一格是乾的陸地；人站的每一格是岸外及腰的海水；四個方向一模一樣（SPEC §8.3、§3.1 四向公平）。
-- 3 人（試跑）與 10 人（正式）都驗
case("四個登陸點：貨箱那一格是乾地，人站的每一格是及腰的海水、踩得到底、頭上露天、彼此在幾步內；四個方向一模一樣；3 人與 10 人", function()
	local function liquid(p)
		local def = core.registered_nodes[core.get_node(p).name]
		return def and def.liquidtype and def.liquidtype ~= "none"
	end
	for _, n in ipairs({ 3, 10 }) do
		local ref
		for _, ship in ipairs(island_opening.SHIPS) do
			local len = math.sqrt(ship.x * ship.x + ship.z * ship.z)
			local ux, uz = ship.x / len, ship.z / len -- 往海
			local got = T.emerge_all(island_opening.ship_boxes(ship), function()
				local crate, people, unread = island_opening.layout(ship, n)
				T.check(people, ("%s 岸外找得到 %d 格及腰的海水（讀不到的格：%s）"):format(ship.zh, n, unread and core.pos_to_string(unread) or "沒有"))
				T.eq(#people, n, ship.zh .. " 一人一格")
				local y = island_opening.ground_y(crate.x, crate.z)
				local what = ("%s的貨箱那一格 (%d,%d)"):format(ship.zh, crate.x, crate.z)
				T.check(y, what .. "找得到地面")
				T.check(not liquid({ x = crate.x, y = y, z = crate.z }) and not liquid({ x = crate.x, y = y + 1, z = crate.z }),
					what .. "是乾地")
				T.eq((crate.x - ship.x) * ux + (crate.z - ship.z) * uz, -5, what .. "在登陸點往島內 5 m（原本的位置）")
				local out = { y .. " " .. core.get_node({ x = crate.x, y = y - 1, z = crate.z }).name }
				for i, pos in ipairs(people) do
					local who = ("%s的第 %d 個人 %s"):format(ship.zh, i, core.pos_to_string(pos))
					local depth = check_waist_deep(pos, who)
					local seaward = (pos.x - ship.x) * ux + (pos.z - ship.z) * uz
					T.check(seaward > 0, who .. " 在登陸點往海的那一邊")
					for j = 1, i - 1 do
						local d = vector.distance(pos, people[j])
						T.check(d >= 1, who .. " 跟第 " .. j .. " 個人不在同一格")
						T.check(d < 10, who .. " 跟第 " .. j .. " 個人在幾步內（" .. d .. " m）")
					end
					-- 往海幾公尺、沿岸偏幾公尺（取絕對值：四個方向是鏡射對稱的）、腳多高、水多深、水底是什麼
					out[#out + 1] = ("%d/%d y%.1f 深%.1f %s"):format(seaward, math.abs((pos.x - ship.x) * uz - (pos.z - ship.z) * ux),
						pos.y, depth, core.get_node({ x = pos.x, y = pos.y - 0.5, z = pos.z }).name)
				end
				return table.concat(out, "｜")
			end)
			core.log("action", ("[selftest] 　%s（%d 人）：%s"):format(ship.zh, n, got))
			ref = ref or got
			T.eq(got, ref, ship.zh .. "跟" .. island_opening.SHIPS[1].zh .. "一樣（貨箱與每個人那一格）")
		end
	end
end)

case("開局放人：十個人站在岸外及腰的海水裡（頭上露天、彼此看得到）、貨箱與牲口在沙灘原位、記得貨箱卸在哪、看得到岸、walk 走得上岸、知道自己是誰和同船的人、不認得別船的人", function()
	local ship, other = island_opening.SHIPS[1], island_opening.SHIPS[4]
	T.emerge_all(island_opening.ship_boxes(ship))
	T.emerge_all(island_opening.ship_boxes(other))
	local plan = island_opening.validate(island_opening.default_plan(ship.id))
	plan.people[1].relation = "陳石的哥哥"
	-- 再帶兩隻雞：活的牲口不在貨箱裡，要另外講
	for _, g in ipairs(island_opening.GOODS) do
		if g.animal == "chicken" then
			plan.cargo[#plan.cargo + 1] = { good = g, count = 2 }
		end
	end
	local landed, err = island_opening.land(ship, plan, nil)
	T.check(landed, "放人放貨：" .. tostring(err))
	T.eq(#landed, 10, "十個人")
	-- 牲口卸在哪要在放下去的這一步就量：沒有拴的雞照規則自己閒晃，測試的倍速下等兩秒就能走開十公尺以上
	--（實測同一條在離箱 3、5、11 公尺都量到過，再遠一點就數不到）。量完當場站住（T.still），
	-- 後面用這一船的檢查不跟著牠走到哪而變——這是測試的做法，世界裡的雞照舊自己走
	local hens = {}
	for _, o in ipairs(core.get_objects_inside_radius(select(2, crate_items(ship)), HEN_NEAR_M)) do
		local le = o:get_luaentity()
		if le and le._sp == "chicken" then
			hens[#hens + 1] = le
			T.still(le)
		end
	end
	T.sleep(2)
	local me = landed[1]
	local pos = me.obj:get_pos()
	-- 每個人：腳那一格是海水、水及腰、踩得到底、頭上一路露天（不在樹下）；世界照「站在水裡」算，不是游
	for i, who in ipairs(landed) do
		local wp = who.obj:get_pos()
		check_waist_deep(wp, who.name)
		T.check(who.in_water and who.on_bottom and not who.head_under, who.name .. " 站在水裡、踩得到底、頭在水面上")
		for j = 1, i - 1 do
			local d = vector.distance(wp, landed[j].obj:get_pos())
			T.check(d >= 1 and d < 10, who.name .. " 跟 " .. landed[j].name .. " 一人一格、在幾步內（" .. d .. " m）")
		end
	end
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
	T.eq(next(ground_items(cpos, 20)), nil, "沙灘上沒有散落的東西")
	-- 貨箱與牲口在原本的位置：貨箱在登陸點往島內 5 m 的沙灘上，雞卸在貨箱旁
	local crate_at = island_opening.layout(ship)
	T.eq(cpos.x .. "," .. cpos.z, crate_at.x .. "," .. crate_at.z, "貨箱在原本那一格")
	T.check(not island_actors.SEAW[core.get_node(vector.offset(cpos, 0, -1, 0)).name], "貨箱在乾地上")
	T.eq(#hens, 2, "兩隻雞卸在貨箱旁（沙灘上），不在海裡")
	for _, le in ipairs(hens) do
		local hp = le.object:get_pos()
		T.check(vector.distance(hp, cpos) <= HEN_NEAR_M and not island_actors.SEAW[core.get_node(hp).name],
			"雞還在卸下的地方、不在海裡：" .. core.pos_to_string(hp))
	end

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
	T.eq(snap["剛剛"], "剛下了船，站在及腰的海水裡；船上帶來的東西都裝在貨箱裡，卸在岸上", "第一句剛剛")
	-- 東西是他們自己裝上船的：知道帶了什麼
	T.check(self_txt:find("出發時船上帶的東西（卸下船時都裝在貨箱裡）：", 1, true)
		and self_txt:find(island_actors.item_zh(plan.cargo[1].good.item) .. "×" .. plan.cargo[1].count, 1, true), "知道船上帶了什麼：" .. self_txt)
	local cargo_at = select(2, self_txt:find("出發時船上帶的東西（卸下船時都裝在貨箱裡）：", 1, true))
	local cargo_txt = cargo_at and island_refs.before(self_txt:sub(cargo_at + 1), { "｜" }) or ""
	T.check(not cargo_txt:find("雞", 1, true), "牲口不列在「裝在貨箱裡」那一句：" .. cargo_txt)
	T.check(self_txt:find("船上帶來的牲口（活的，不在貨箱裡；卸下船時放在貨箱旁，沒有拴）：雞×2", 1, true), "知道帶了活的雞：" .. self_txt)
	-- 第一份快照照實寫：人站在及腰的水裡、岸在哪、同船的人在旁邊；貨箱在哪是他自己「記得」欄的一筆
	--（卸下那時的座標）；還沒上過岸，方位欄沒有「上岸的地方」，也不講貨箱
	local crate_memo = "船上帶來的東西裝在貨箱裡，卸在岸上，貨箱在 " .. island_refs.xyz(cpos)
	for _, who in ipairs(landed) do
		local wsnap = island_actors.snapshot(who)
		local body = table.concat(wsnap["身體"], "｜")
		T.check(body:find("站在水裡，水淹到腰", 1, true), who.name .. " 身體欄寫站在水裡：" .. body)
		local seen_all = table.concat(wsnap["看到"], "｜")
		T.check(seen_all:find("露出水面的岸在", 1, true), who.name .. " 看到欄講岸在哪：" .. seen_all)
		local memo = table.concat(wsnap["記得"], "｜")
		T.check(memo:find(crate_memo, 1, true), who.name .. " 記得貨箱卸在哪（" .. crate_memo .. "）：" .. memo)
		local places = T.bare(wsnap["方位"] or {})
		T.check(not places:find("上岸的地方", 1, true), who.name .. " 還沒上過岸，方位欄沒有上岸的地方：" .. places)
		T.check(not places:find("貨箱", 1, true), who.name .. " 方位欄不講貨箱在哪：" .. places)
		T.eq(who.origin, nil, who.name .. " 還沒有上岸的地方")
	end
	-- 同船的人看得到彼此（認得，講名字）
	local seen0 = table.concat(snap["看到"], "｜")
	for i = 2, #landed do
		T.check(seen0:find(landed[i].name .. "（", 1, true), "看得到同船的" .. landed[i].name .. "：" .. seen0)
	end
	-- 世界不替他走：放著不管，人還在水裡原地
	T.sleep(2)
	T.check(vector.distance(me.obj:get_pos(), pos) < 0.1 and me.in_water, "沒有人替他走上岸")
	-- 他自己寫 walk、對象寫「看到」欄岸那一行的編號：走得上去；踏上不泡水的地方，那裡記成他上岸的地方
	local last = landed[#landed]
	local from = last.obj:get_pos()
	local walked = T.go(last, "岸", "看到", 240)
	local ashore = last.obj:get_pos()
	T.check(not last.in_water and ashore.y > from.y, "walk 寫岸的編號走上了岸（剛剛：" .. tostring(walked) .. "）")
	T.check(last.origin and vector.distance(last.origin, ashore) < 3, "踏上岸的那一點記成上岸的地方")
	local places = T.bare(island_actors.snapshot(last)["方位"] or {})
	T.check(places:find("上岸的地方在", 1, true), "上過岸之後方位欄講上岸的地方：" .. places)
	T.check(not places:find("貨箱", 1, true), "方位欄照舊不講貨箱：" .. places)
	-- 那一筆記憶是寫下來的座標，不是世界替他盯著的東西：人走開了，它一個字都不變
	T.check(table.concat(island_actors.snapshot(last)["記得"], "｜"):find(crate_memo, 1, true), "走上岸之後那一筆記憶原樣還在")
	last.obj:set_pos(from) -- 站回水裡：後面的檢查（和接著用這一船人的案例）照剛開局的樣子
	T.sleep(1)
	T.eq(me.crate, nil, "角色身上不再記著貨箱的固定座標")
	T.eq(snap["貨箱裡"], nil, "沒有另外的「貨箱裡」一欄")
	-- 物資拿得到：人在箱邊（直接放過去——登陸點在樹林帶裡，從海裡走不走得到箱邊看樹怎麼長，不是這一條要驗的），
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
	-- 放回去、站回原位：後面的檢查（和接著用這一船人的案例）照剛開局的樣子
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
	T.check(stranger.sex and stranger.age and age_note, "別船的人有性別、年紀")
	T.check(seen:find("一個陌生" .. kind .. "，" .. age_note .. "（", 1, true), "看得出是" .. kind .. "、" .. age_note .. "：" .. seen)

	-- 第一年過完，年紀長一歲
	island_clock.advance(365 * 86400)
	T.check(table.concat(island_actors.snapshot(me)["自己"], "｜"):find((age + 1) .. " 歲", 1, true), "過了一年長一歲")
	island_opening._test_landed = landed
end)

-- 2027-01-02 完整測試（22 組同時跑、機器很忙）時上一條偶發「另一艘船放不上人」的根因：
-- 另一艘船的沙灘在要過地形之後、真的放人之前閒置期滿被卸掉，整柱讀出來是 ignore，
-- 放人的那一步把它當成「這裡沒有地」。這裡把它排成必然（引擎設定不動）：
-- 在沒有動物會鎖到的遠海上鋪一塊地當沙灘、岸外墊一條及腰深的淺灘，等它真的被卸掉再放人
local FAR_BEACH = { x = 2400, z = 0 } -- 離島夠遠的海上（公尺）
local FAR_BEACH_R = 32               -- 鋪多大（公尺）
local FAR_BEACH_Y = 1                -- 鋪在海面上一格
local FAR_SHOAL = { 40, 48 }         -- 淺灘墊在登陸點往海（+x）幾公尺到幾公尺
local FAR_SHOAL_HALF = 6             -- 淺灘沿岸往兩邊各多寬（公尺）；比一排人寬
local FAR_SHOAL_Y = -1               -- 墊到這一格：上面剩一格海水（海面那一格是 y=0），就是及腰
local UNLOAD_WAIT_S = 90             -- 等卸載最多等多久（秒）：期限 29 秒、每 2.95 秒檢查一次
case("開局放人的那塊沙灘讀不到（沒生成過）就照實說讀不到、不放人；只有海＝貨箱放不上；有沙灘但岸外沒有及腰的水＝人放不下、貨也不放；生成過但被卸掉了，先讀回來照樣放", function()
	local ship = table.copy(island_opening.SHIPS[4])
	ship.x, ship.z = FAR_BEACH.x, FAR_BEACH.z
	local plan = island_opening.validate(island_opening.default_plan(ship.id))
	local at = { x = ship.x, y = FAR_BEACH_Y, z = ship.z }
	local function people_here()
		local n = 0
		for _, st in pairs(island_actors.all()) do
			n = n + ((not st.dead and vector.distance(st.last_pos or at, at) < 4 * FAR_BEACH_R) and 1 or 0)
		end
		return n
	end
	local people0 = people_here()

	-- 沒生成過：整柱是 ignore
	T.eq(core.get_node(at).name, "ignore", "還沒生成過的海上讀出來是 ignore")
	local landed, err = island_opening.land(ship, plan, nil)
	T.check(not landed and tostring(err):find("沙灘讀不到", 1, true), "沒生成過：說的是讀不到（" .. tostring(err) .. "）")
	T.eq(island_crate.near(at, FAR_BEACH_R), nil, "讀不到的時候沒有放貨箱")

	-- 生成過、只有海：這才是「放不上去」；接著鋪一塊地——有沙灘、岸外是深海：人沒有及腰的水可站，貨也不放；
	-- 再在岸外墊一條淺灘
	local boxes = island_opening.ship_boxes(ship)
	local got = T.emerge_all(boxes, function()
		local _, e = island_opening.land(ship, plan, nil)
		for x = ship.x - FAR_BEACH_R, ship.x + FAR_BEACH_R do
			for z = ship.z - FAR_BEACH_R, ship.z + FAR_BEACH_R do
				core.set_node({ x = x, y = FAR_BEACH_Y, z = z }, { name = "island_nodes:sand" })
			end
		end
		local _, e2 = island_opening.land(ship, plan, nil)
		local crate_then = island_crate.near(at, FAR_BEACH_R)
		for x = ship.x + FAR_SHOAL[1], ship.x + FAR_SHOAL[2] do
			for z = ship.z - FAR_SHOAL_HALF, ship.z + FAR_SHOAL_HALF do
				core.set_node({ x = x, y = FAR_SHOAL_Y, z = z }, { name = "island_nodes:sand" })
			end
		end
		return { e, e2, crate_then }
	end)
	local sea_err, deep_err, crate_then = got[1], got[2], got[3]
	T.check(tostring(sea_err):find("放不上沙灘", 1, true), "只有海：說的是放不上沙灘（" .. tostring(sea_err) .. "）")
	T.check(tostring(deep_err):find(("岸外找不到 %d 格及腰深"):format(island_opening.PEOPLE), 1, true), "岸外沒有及腰的水：說的是人放不下去（" .. tostring(deep_err) .. "）")
	T.eq(crate_then, nil, "人放不下去的時候貨箱也沒放")
	T.eq(people_here(), people0, "放不上去的時候一個人都沒放")

	-- 等那塊地真的被卸掉（沒有人、沒有動物鎖著它）
	T.wait(function() return not core.compare_block_status(at, "loaded") end, UNLOAD_WAIT_S, "那塊沙灘閒置期滿被卸掉")
	T.eq(core.get_node(at).name, "ignore", "被卸掉之後讀出來是 ignore")
	landed, err = island_opening.land(ship, plan, nil)
	T.check(landed, "被卸掉的沙灘先讀回來，照樣放人放貨：" .. tostring(err))
	T.eq(#landed, island_opening.PEOPLE, "整船的人都放下去了")
	local first = landed[1].obj:get_pos()
	T.eq(first.y, FAR_SHOAL_Y + 0.5, "站在墊的那條淺灘的水底上")
	T.check(first.x >= ship.x + FAR_SHOAL[1] and first.x <= ship.x + FAR_SHOAL[2], "在淺灘上：" .. core.pos_to_string(first))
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
	-- 清掉前面案例放下去的人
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
	T.eq(n, 0, "中止時沒有任何人下船")
	for _, ship in ipairs(island_opening.SHIPS) do
		T.check(island_opening.beach_ready(ship), ship.zh .. " 的沙灘讀得到、岸外及腰的水裡站得下一船人")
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
		T.eq(by_ship[ship.id], island_opening.PEOPLE, ship.zh .. " 的人都放下去了")
	end
	-- 正式流程放的人也都在及腰的海水裡、還沒有上岸的地方、記得貨箱卸在哪
	for _, st in pairs(island_actors.all()) do
		if st.ship and not st.dead then
			check_waist_deep(st.last_pos, st.name)
			T.eq(st.origin, nil, st.name .. " 還沒有上岸的地方")
			T.check((st.memory[1] or ""):find("卸在岸上，貨箱在 (", 1, true), st.name .. " 記得貨箱卸在哪：" .. tostring(st.memory[1]))
		end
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
