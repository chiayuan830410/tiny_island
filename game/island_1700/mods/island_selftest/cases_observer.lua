-- 編號翻回名字給人看（SPEC §4.3「編號」、D70）：觀察者面板、大腦服務的紀錄補上名字；
-- 送給模型的內容一個字都不多。
local T = island_selftest.T
local case = island_selftest.case

local function scene(cx, cz)
	core.set_timeofday(0.5)
	local g = T.flat(cx, cz, 16)
	T.keep(g)
	island_crate.place(vector.offset(g, 3, 0, 0), { { name = "island_items:rice", count = 5 } })
	local a = T.actor(g, { { name = "island_items:flint_steel", count = 1 } }, { name = "甲某" })
	T.sleep(1)
	return g, a
end

case("觀察者面板：最後的打算把編號補上名字，做法編號也是；沒有對照（舊存檔）就照原樣", function()
	local g, a = scene(-330, -120)
	island_actors.snapshot(a)
	local crate = T.no(a, "貨箱")
	local tool = T.no(a, "火石", "身上")
	local method = T.method("twine_fiber")
	local li = { action = "craft", target = method, with = tool .. " " .. crate, count = "2", at = "(1, 5, 2)", reason = "x" }
	local gloss = island_refs.gloss({ refs = a.refs_seen }, li)
	local line = island_observer.intent_text(li, gloss)
	T.check(line:find("craft → " .. method .. " 搓繩", 1, true), "做法編號補了名字：" .. line)
	T.check(line:find(crate .. " 貨箱", 1, true), "with 裡的編號補了名字：" .. line)
	T.check(line:find("｜數量 2", 1, true) and line:find("｜在 (1, 5, 2)", 1, true), "count、at 照原樣帶出來：" .. line)
	-- 查不到的號原樣留著
	local gone = island_observer.intent_text({ action = "drink", target = "[99999]" },
		island_refs.gloss({ refs = a.refs_seen }, { target = "[99999]" }))
	T.eq(gone, "drink → [99999]", "查不到的號原樣留著")
	-- 沒有對照（舊存檔、舊紀錄）
	T.eq(island_observer.intent_text({ action = "drink", target = crate }, nil), "drink → " .. crate, "沒有對照照原樣")
	T.eq(island_observer.intent_text(nil, nil), "（還沒想過）", "還沒想過")
end)

case("送給大腦服務的 /decide：input 就是快照本身，名字對照是另一個欄位（大腦服務只寫進紀錄，不交給模型）", function()
	local g, a = scene(-360, -120)
	local snap = island_actors.snapshot(a)
	local refs = a.refs_seen
	local crate = T.no(a, "貨箱")
	local body = island_brain.decide_body(a, snap, refs)
	T.eq(body.input, core.write_json(snap), "input 一字不差是快照")
	T.check(not body.input:find('"names"', 1, true), "快照裡沒有對照欄位")
	T.check(not body.input:find("甲某的對照", 1, true), "快照裡沒有多出來的字")
	T.eq(body.names[crate:match("%d+")], "貨箱", "對照有這一份快照的號")
	T.eq(body.names["做#" .. T.method("twine_fiber"):match("%d+")], "搓繩", "對照有做法編號")
	-- 快照本身沒被對照汙染：再拍一次，欄位一樣
	local again = island_actors.snapshot(a)
	for k in pairs(again) do
		T.check(snap[k] ~= nil or k == "剛剛", "快照欄位不因送出而多出來：" .. k)
	end
end)

-- ------------------------------------------------------------------
-- 字不疊在一起（SPEC §10）：面板每一段字放得進自己那一格；頭上的話折行、站得近的名牌上下錯開
-- ------------------------------------------------------------------
local SHIP_IDS = { "east", "west", "south", "north" }
local SURNAMES = { "林", "陳", "王", "黃" }

-- 每艘船 per_ship 人站在一塊平地上。每艘船第一個人身體狀況全滿（最長的一行字）、第二個泡在水裡
local function crowd(cx, cz, per_ship)
	-- 別的案例留下來的人會多出「沒有船的」一欄；這裡要的是 Ken 開局看到的那四欄
	for _, st in pairs(table.copy(island_actors.all())) do
		T.remove(st)
	end
	local g = T.flat(cx, cz, 16)
	T.keep(g)
	local people = {}
	for si, ship in ipairs(SHIP_IDS) do
		for i = 1, per_ship do
			local st = T.actor(vector.offset(g, (si - 2.5) * 6, 0, (i - per_ship / 2) * 2.5), {},
				{ name = SURNAMES[si] .. "某" .. i })
			st.ship, st.sex, st.age = ship, i % 2 == 0 and "女" or "男", 17 + i
			if i == 1 then
				local b = st.body
				b.water_deficit, b.reserve, b.fatigue, b.wet, b.chill = b.weight * 0.05, b.cap * 0.1, 0.95, 1, 6
			elseif i == 2 then
				st.in_water = true
			end
			people[#people + 1] = st
		end
	end
	return people
end

local function no_overlap(fs, what)
	local bad = island_observer.layout.problems(fs)
	T.check(#bad == 0, what .. "：" .. #bad .. " 處字放不下或疊在一起——" .. table.concat(bad, "；", 1, math.min(#bad, 6)))
end

-- 把全島面板印進日誌（一行；畫面開不了的時候拿這個看版面）
local function dump(tag, fs)
	core.log("action", "[selftest] FORMSPEC " .. tag .. " " .. fs:gsub("\n", "\\n"))
end

case("全島面板：每船 3 人（共 12 人），每一段字都放得進自己那一格、不跟別的字疊", function()
	local people = crowd(-330, -60, 3)
	local fs = island_observer.overview_formspec()
	dump("12", fs)
	no_overlap(fs, "12 人的面板")
	for _, st in ipairs(people) do
		T.check(fs:find("goto_" .. st.id .. ";", 1, true), st.name .. " 的名字點得到")
		T.check(fs:find("detail_" .. st.id .. ";", 1, true), st.name .. " 旁邊有「詳細」")
	end
	T.check(fs:find("不渴", 1, true) and fs:find("泡在水裡", 1, true), "身體狀況都還在面板上")
end)

case("全島面板：每船 10 人（共 40 人）也排得下——放不進一頁就捲動，死者一樣不疊", function()
	local people = crowd(-330, 0, 10)
	-- 兩個人死掉：死者名單那幾行也要放得進欄裡
	island_actors.die(people[3], "被火引爆的火藥炸死")
	island_actors.die(people[14], "失血")
	local fs = island_observer.overview_formspec()
	dump("40", fs)
	no_overlap(fs, "40 人的面板")
	local L = island_observer.layout
	local _, h = fs:match("size%[([%d.]+),([%d.]+)%]")
	T.check(tonumber(h) <= L.FORM_H_MAX + L.EPS, "面板不高過 " .. L.FORM_H_MAX .. " 格：" .. tostring(h))
	T.check(fs:find("scroll_container[", 1, true) and fs:find("scrollbar[", 1, true), "人多的時候可以捲")
	T.check(fs:find("✝ " .. people[3].name, 1, true), "死者還在名單上")
	T.check(not fs:find("detail_" .. people[3].id .. ";", 1, true), "死者沒有「詳細」（全島面板找不到他的遺體在哪）")
	-- 捲到哪裡記得住：面板每兩秒重送一次，不能每次跳回最上面
	local who = { get_player_name = function() return "不在線上的人" end, is_player = function() return true end }
	island_observer.on_fields(who, "", { ov_scroll = "CHG:37" })
	T.check(island_observer.overview_formspec(37):find("scrollbar%[[^%]]*;ov_scroll;37%]"), "重送時帶著捲到的位置")
end)

case("全島面板：按「詳細」開的就是對著那個人按右鍵的那一頁，而且回得了全島面板", function()
	local people = crowd(-330, 60, 1)
	local st = people[1]
	island_actors.remember(st, "在沙灘上看到一口貨箱")
	-- 身上帶七樣（排成兩排），其中有名字很長的：圖示下面的字也不能蓋到隔壁那一格
	st.held = {}
	for _, n in ipairs({ "flint_steel", "rice", "axe", "rope", "cloth", "waterskin", "knife" }) do
		if core.registered_items["island_items:" .. n] then
			st.held[#st.held + 1] = { name = "island_items:" .. n, count = 12 }
		end
	end
	T.check(#st.held >= 2, "測試用的東西至少要有兩樣：" .. #st.held)
	st.held[1].used = 0.75
	no_overlap(island_observer.inspect_formspec(st), "狀態頁")
	local shown = {}
	local real = core.show_formspec
	core.show_formspec = function(name, formname, fs)
		shown[#shown + 1] = { name = name, formname = formname, fs = fs }
	end
	-- 名字跟上一條不同：捲到哪是照玩家名字記的
	local who = { get_player_name = function() return "另一個不在線上的人" end, is_player = function() return true end }
	local ok, err = pcall(function()
		-- 右鍵：引擎叫的是實體的 on_rightclick
		core.registered_entities["island_actors:person"].on_rightclick(st.obj:get_luaentity(), who)
		island_observer.on_fields(who, "", { ["detail_" .. st.id] = "詳細" })
		T.eq(#shown, 2, "右鍵、詳細各開一頁")
		T.eq(shown[2].formname, shown[1].formname, "同一個頁面")
		T.eq(shown[2].fs, shown[1].fs, "內容一字不差")
		T.check(shown[1].fs:find("在沙灘上看到一口貨箱", 1, true), "是那個人的狀態頁")
		-- 回全島面板
		T.check(shown[1].fs:find("button[", 1, true) and shown[1].fs:find(";back;", 1, true), "狀態頁有回全島面板的按鈕")
		island_observer.on_fields(who, shown[1].formname, { back = "回全島狀態" })
		T.eq(#shown, 3, "按了回去，開出一頁")
		T.eq(shown[3].fs, island_observer.overview_formspec(), "開出來的是全島面板")
		-- 從那一頁點名字、點詳細一樣有用
		island_observer.on_fields(who, shown[3].formname, { ["detail_" .. st.id] = "詳細" })
		T.eq(shown[4] and shown[4].fs, shown[1].fs, "回來的面板上再按詳細，還是同一頁")
	end)
	core.show_formspec = real
	T.check(ok, tostring(err))
end)

case("頭上的話折成短行；兩個人站得近，名牌上下錯開、走開就復原", function()
	local people = crowd(-360, 60, 1)
	local a, b = people[1], people[2]
	local text = "守仁，你歇一下，看你很累了。井還沒出水，先別挖了。小弟去哪裡了？溪在哪個方向，你知道嗎？我身上的水囊空了，我想先去裝水。"
	local tag = island_actors.bubble_text(a, text)
	local lines = tag:split("\n")
	T.eq(lines[1], island_actors.label(a), "第一行是名字")
	T.check(#lines >= 4, "話折成好幾行：" .. #lines)
	for i = 2, #lines do
		T.check(island_text.width(lines[i]) <= 18, "每行不超過 18 個全形字寬：" .. lines[i])
	end
	T.eq(table.concat(lines, "", 2), "「" .. text .. "」", "話一個字不少")
	-- 站到一起：編號大的往上抬
	local lo, hi = a.id < b.id and a or b, a.id < b.id and b or a
	hi.obj:set_pos(vector.offset(lo.obj:get_pos(), 1, 0, 0))
	island_actors.say(lo, "有人在嗎")
	island_actors.restack_tags()
	local lo_tag, hi_tag = lo.obj:get_properties().nametag, hi.obj:get_properties().nametag
	T.check(not lo_tag:find("\n$"), "下面那個不動")
	T.eq(hi_tag, island_actors.label(hi) .. ("\n"):rep(1 + 2), "上面那個字尾補的空行＝自己 1 行＋下面 2 行")
	-- 走開：復原
	hi.obj:set_pos(vector.offset(lo.obj:get_pos(), 12, 0, 0))
	island_actors.restack_tags()
	T.eq(hi.obj:get_properties().nametag, island_actors.label(hi), "走開就不補了")
end)
