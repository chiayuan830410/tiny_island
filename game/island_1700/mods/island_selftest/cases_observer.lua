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
