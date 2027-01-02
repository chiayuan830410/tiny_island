-- 煉鐵與打鐵（SPEC §4.6.1）：砌爐、風乾、裝爐點火、鼓風、停風、開爐、爐的壽命、鍛爐、鍛實、打器物、重打。
-- 礦石（iron_ore）、木炭（charcoal）由別的檔登記：還沒登記的時候，用得到它們的案例只記一行就結束。

local case, T = island_selftest.case, island_selftest.T

local I = "island_items:"
local M = island_items.METAL
local BLOOMERY, LIT, COLD = "island_nodes:bloomery", "island_nodes:bloomery_lit", "island_nodes:bloomery_cold"
local FORGE, FORGE_LIT, ANVIL = "island_nodes:forge", "island_nodes:forge_lit", "island_nodes:stone_anvil"

local function ready()
	if core.registered_items[I .. "charcoal"] and island_items.smelt("iron").charge then
		return true
	end
	core.log("action", "[selftest] 　木炭或鐵礦石還沒登記，這個案例沒有跑")
	return false
end

local function just(st)
	return island_actors.snapshot(st)["剛剛"]
end

local function seen(st)
	return T.bare(island_actors.snapshot(st)["看到"] or {}) -- 只看講了什麼，不看編號與座標
end

-- with 要寫的一串編號：names 這幾種物品在身上的每一行（ground＝看得到的地上那幾堆也寫）
local function tags(st, names, ground)
	local out = {}
	for _, name in ipairs(names) do
		for _, t in ipairs(T.rows(st, name)) do
			out[#out + 1] = island_refs.tag(t.no)
		end
		for _, t in ipairs(ground and T.drops(st, name) or {}) do
			out[#out + 1] = island_refs.tag(t.no)
		end
	end
	return table.concat(out, " ")
end

-- 裝爐點火（SPEC §4.6.1 第 5 步）：target＝那座煉爐的編號，with＝取火的東西＋這一爐的礦和木炭
local function light_bloomery(st, at, timeout)
	local names = { I .. "flint_steel" }
	for name in pairs(island_items.smelt("iron").charge) do
		names[#names + 1] = name
	end
	return T.act(st, { action = "start_fire", target = T.cell(st, at), with = tags(st, names) }, timeout or 60)
end

-- 鍛爐生火：target＝那座鍛爐的編號，with＝取火的東西＋木炭
local function light_forge(st, at, timeout)
	return T.act(st, { action = "start_fire", target = T.cell(st, at),
		with = tags(st, { I .. "flint_steel", I .. "charcoal" }) }, timeout or 40)
end

-- 開爐：with＝鎚＋那座煉爐的編號
local function open_furnace(st, at, timeout)
	return T.craft(st, "open_furnace", { extra = T.cell(st, at), timeout = timeout })
end

-- 鼓風：target＝那座煉爐的編號，with＝身上那一個風箱
local function bellows_intent(st, at)
	return { action = "bellows", target = T.cell(st, at), with = T.item(st, I .. "bellows") }
end

-- 「剛剛」是不是「做好了：X，立在 at，是 [n]」
local function built(wake, zh, at)
	return tostring(wake):find("做好了：" .. zh .. "，立在 " .. T.at(at) .. "，是 [", 1, true) == 1
end

local function moved(st, from)
	return vector.distance(st.obj:get_pos(), from) > 0.2
end

-- 整平一塊地、放一個角色，回傳角色和他站的那一格（晴天：露天的煉爐、鍛爐下雨會熄，SPEC §3.3）
local function stand(held)
	T.fine_weather()
	local g = T.flat(-100, -320, 8)
	local st = T.actor(g, held, { weight = 120 })
	T.sleep(1)
	return st, vector.round(st.obj:get_pos())
end

-- 把砌好的時刻往回撥 days 天（等於已經風乾了那麼久）
local function age(pos, days)
	core.get_meta(pos):set_float("built_at", island_clock.now() - days * 86400)
end

-- 一爐煉鐵的料
local function charge()
	local held = { { name = I .. "flint_steel", count = 1 } }
	for name, n in pairs(island_items.smelt("iron").charge) do
		held[#held + 1] = { name = name, count = n }
	end
	return held
end

-- 在 base 北邊放一座煉爐，回傳位置
local function bloomery_at(base, days)
	local north = vector.offset(base, 0, 0, -1)
	core.set_node(north, { name = BLOOMERY })
	age(north, days)
	return north
end

case("煉爐、鍛爐、石砧：就地砌在寫的那一格（沒寫哪一格就不砌）；煉爐剛砌好泥是濕的，放三天才乾透（快照看得到）", function()
	local st, base = stand({ { name = I .. "dirt_pile", count = 8 }, { name = I .. "thatch", count = 3 },
		{ name = I .. "stone", count = 10 } })
	local was = st.obj:get_pos() -- 動作前站的地方：核對世界沒有替他走
	local north = vector.offset(base, 0, 0, -1)
	local none = T.craft(st, "bloomery", { timeout = 20 })
	T.check(none:find("^沒寫") and none:find("什麼也沒做$"), "沒寫砌在哪一格就不砌（R1）：" .. none)
	T.eq(T.count(st, I .. "dirt_pile"), 8, "土沒動")
	local far = T.craft(st, "bloomery", { at = vector.offset(base, 0, 0, -7), timeout = 20 })
	T.check(far:find("離這裡 %d+ 公尺，伸手搆不到，什麼也沒做$") and not moved(st, was), "那一格太遠：不替他走過去（R5）：" .. far)
	local wake = T.craft(st, "bloomery", { at = north, timeout = 200 })
	T.check(built(wake, "煉爐", north), "六擔土三捆草砌一座煉爐：" .. wake)
	T.eq(core.get_node(north).name, BLOOMERY, "北邊是煉爐")
	T.check(seen(st):find("一座煉爐（北就在旁邊，泥還是濕的）", 1, true), "剛砌好泥是濕的：" .. seen(st))
	age(north, M.dry_days)
	T.check(seen(st):find("一座煉爐（北就在旁邊，泥乾透了）", 1, true), "放三天乾透了：" .. seen(st))
	wake = T.craft(st, "forge", { at = vector.offset(base, 1, 0, 0), timeout = 100 })
	T.check(built(wake, "鍛爐", vector.offset(base, 1, 0, 0)), "四塊石兩擔土砌一座鍛爐：" .. wake)
	T.eq(core.get_node(vector.offset(base, 1, 0, 0)).name, FORGE, "東邊是鍛爐")
	wake = T.craft(st, "stone_anvil", { at = vector.offset(base, -1, 0, 0), timeout = 100 })
	T.check(built(wake, "石砧", vector.offset(base, -1, 0, 0)), "六塊石埋一塊石砧：" .. wake)
	T.eq(core.get_node(vector.offset(base, -1, 0, 0)).name, ANVIL, "西邊是石砧")
	T.remove(st)
end)

case("生火寫煉爐、鍛爐的編號：沒寫落點、寫名字、搆不到、沒寫取火的東西、寫了用不上的、料不夠，各照實講，什麼都沒動、人也沒走過去", function()
	local FS, C = I .. "flint_steel", I .. "charcoal"
	local st, base = stand({ { name = FS, count = 1 }, { name = I .. "bellows", count = 1 } })
	local was = st.obj:get_pos() -- 動作前站的地方：核對世界沒有替他走
	-- 爐在六公尺外：寫了編號也搆不到，世界不替他走過去（R5）
	local far_b, far_f = vector.offset(base, 6, 0, 0), vector.offset(base, 0, 0, 6)
	core.set_node(far_b, { name = BLOOMERY })
	age(far_b, M.dry_days)
	core.set_node(far_f, { name = FORGE })
	-- 鼓風：沒寫哪一座爐（R1）、寫名字（R2）、沒寫風箱（R9）、爐太遠（R5）都不鼓，不替他找爐、不走過去
	T.eq(T.intent(st, { action = "bellows", with = T.item(st, I .. "bellows") }, 20), "沒寫要鼓哪一座爐，沒鼓風", "鼓風沒寫哪一座爐（R1）")
	T.eq(T.intent(st, { action = "bellows", target = "煉爐", with = T.item(st, I .. "bellows") }, 20),
		"對象寫的是「煉爐」，沒有編號，沒鼓風", "鼓風寫名字不算（R2）")
	local blow = T.act(st, { action = "bellows", target = T.cell(st, far_b) }, 20)
	T.check(blow:find("^with 沒寫風箱；身上的風箱有 ") and blow:find("沒鼓風$"), "鼓風沒寫用哪一個風箱：不替他挑（R9）：" .. blow)
	blow = T.act(st, bellows_intent(st, far_b), 20)
	T.check(blow:find("伸手搆不到，沒鼓風$") and not moved(st, was), "鼓風的爐太遠（R5）：" .. blow)
	T.eq(T.act(st, { action = "start_fire", with = T.item(st, FS) }, 20), "沒寫火生在哪裡，沒生火", "沒寫生在哪裡（R1）")
	T.eq(T.intent(st, { action = "start_fire", target = "煉爐", with = T.item(st, FS) }, 20),
		"對象寫的是「煉爐」，沒有編號，沒生火", "寫名字不算（R2）")
	T.eq(T.intent(st, { action = "start_fire", target = "鍛爐", with = T.item(st, FS) }, 20),
		"對象寫的是「鍛爐」，沒有編號，沒生火", "寫名字不算（R2）")
	for _, far in ipairs({ far_b, far_f }) do
		local wake = T.act(st, { action = "start_fire", target = T.cell(st, far), with = T.item(st, FS) }, 20)
		T.check(wake:find("伸手搆不到，沒生火$") and not moved(st, was), "爐太遠：不替他走過去（R5）：" .. wake)
	end
	core.remove_node(far_b)
	core.remove_node(far_f)
	-- 爐就在手邊
	local north, east = bloomery_at(base, M.dry_days), vector.offset(base, 1, 0, 0)
	core.set_node(east, { name = FORGE })
	for _, at in ipairs({ north, east }) do
		local wake = T.act(st, { action = "start_fire", target = T.cell(st, at) }, 20)
		T.check(wake:find("^with 沒寫取火的東西；身上的取火的東西有 ") and wake:find("沒生火$"), "沒寫用什麼取火：不替他挑（R9）：" .. wake)
		wake = T.act(st, { action = "start_fire", target = T.cell(st, at), with = T.item(st, FS) .. " " .. T.cell(st, at) }, 20)
		T.check(wake:find("^with 寫的 ") and wake:find("不是這個動作用得上的東西，沒生火$"), "with 寫了用不上的東西：" .. wake)
	end
	st.held = {}
	T.eq(T.act(st, { action = "start_fire", target = T.cell(st, north) }, 20), "with 沒寫取火的東西，沒生火", "身上也沒有取火的東西")
	if ready() then
		local charge_n = island_items.smelt("iron").charge
		local ore
		for name in pairs(charge_n) do
			ore = name ~= C and name or ore
		end
		st.held = { { name = FS, count = 1 }, { name = C, count = 1 } }
		-- with 沒寫礦：不知道這一爐煉什麼（R9）
		local wake = light_bloomery(st, north, 20)
		T.check(wake:find("^with 沒寫要煉的礦") and wake:find("沒生火$"), "沒寫礦（R9）：" .. wake)
		-- 礦夠、木炭只有一個：寫了也不夠一爐
		st.held = { { name = FS, count = 1 }, { name = ore, count = charge_n[ore] }, { name = C, count = 1 } }
		local coal = T.item(st, C) .. " " .. island_items.label(C)
		T.eq(light_bloomery(st, north, 20), ("%s只有 1 個，要 %d 個，沒生火"):format(coal, charge_n[C]), "一爐的料不夠就點不了")
		T.eq(light_forge(st, east, 20), ("%s只有 1 個，要 %d 個，沒生火"):format(coal, island_items.forge_fuel()[C]),
			"鍛爐的炭不夠也點不了")
		-- with 寫的料不在身上了（R7）：另一個人身上的木炭
		local other = T.actor(vector.offset(base, -1, 0, 0), { { name = C, count = 3 } })
		local theirs = T.item(other, C)
		island_actors.snapshot(st)
		wake = T.act(st, { action = "start_fire", target = T.cell(st, north), with = T.item(st, FS) .. " " .. theirs }, 20)
		T.check(wake:find("沒生火$"), "別人身上的炭不能拿來裝爐：" .. wake)
		T.remove(other)
		T.eq(T.count(st, C), 1, "炭沒動")
	end
	T.eq(core.get_node(north).name, BLOOMERY, "煉爐沒點著")
	T.eq(core.get_node(east).name, FORGE, "鍛爐沒點著")
	-- 沒燒著的煉爐鼓不了風
	st.held = { { name = I .. "bellows", count = 1 } }
	T.eq(T.bare(T.act(st, bellows_intent(st, north), 20)), "煉爐沒有燒著，沒鼓風", "沒燒著的爐不鼓風")
	T.check(not moved(st, was), "人沒動")
	T.remove(st)
end)

case("煉爐沒乾透就點火：爐壁裂開、爐子毀了，料還在", function()
	if not ready() then
		return
	end
	local st, base = stand(charge())
	local at = bloomery_at(base, 1)
	T.eq(light_bloomery(st, at), "火一燒起來，還沒乾透的爐壁就裂開、垮了", "濕的爐一燒就裂")
	T.eq(core.get_node(at).name, "air", "煉爐沒了")
	T.eq(T.count(st, I .. "charcoal"), island_items.smelt("iron").charge[I .. "charcoal"], "料沒有燒到")
	T.remove(st)
end)

case("煉一爐鐵：裝爐點火（礦和木炭寫在 with）、鼓風七個多小時、開爐（with 寫鎚和那座爐）得粗鐵；同一座爐同一爐的產量固定；燒滿三爐爐壁燒穿", function()
	if not ready() then
		return
	end
	local iron = island_items.smelt("iron")
	local at
	for round = 1, M.bloomery_smelts do
		local held = charge()
		held[#held + 1] = { name = I .. "bellows", count = 1 }
		held[#held + 1] = { name = I .. "stone_hammer", count = 1 }
		local st, base = stand(held)
		if round == 1 then
			at = bloomery_at(base, M.dry_days)
		else
			-- 換一個人接手同一座爐（整地會把爐子清掉：照原樣放回去）
			core.set_node(at, { name = BLOOMERY })
			age(at, M.dry_days)
			core.get_meta(at):set_int("uses", round - 1)
		end
		T.eq(light_bloomery(st, at), "料裝進煉爐，火生起來了", "裝爐點火")
		T.eq(core.get_node(at).name, LIT, "煉爐燒著")
		T.eq(T.count(st, I .. "charcoal"), 0, "一爐的料一次裝進去")
		if round == 1 then
			T.check(T.act(st, { action = "start_fire", target = T.cell(st, at), with = T.item(st, I .. "flint_steel") }, 20)
				:find("已經燒著火了，沒生火$"), "燒著的爐不能再生一次火：" .. tostring(st.wake))
			local none = T.craft(st, "open_furnace", { timeout = 20 })
			T.check(none:find("^with 沒寫煉爐") and none:find("什麼也沒做$"), "開爐沒寫哪一座爐：不替他找（R9）：" .. none)
			none = T.act(st, { action = "craft", target = T.method("open_furnace"), with = T.cell(st, at) }, 20)
			T.check(none:find("^with 沒寫") and none:find("什麼也沒做$"), "開爐沒寫用哪一把鎚：不替他挑（R9）：" .. none)
		end
		T.check(seen(st):find("燒著，沒有人在鼓風", 1, true), "快照看得到沒有人在鼓風：" .. seen(st))
		-- 鼓到燒完（身體的警報會打斷：打斷了就接著鼓，間隔遠小於停風容忍）
		for _ = 1, 40 do
			local wake = T.act(st, bellows_intent(st, at), 900)
			if wake == "爐裡的炭燒完了，火落下去了" or core.get_node(at).name ~= LIT then
				break
			end
		end
		T.eq(core.get_node(at).name, COLD, "風鼓夠了，火落下去")
		T.eq(core.get_meta(at):get_int("dead"), 0, "這一爐沒有廢")
		T.check(core.get_meta(at):get_float("blown_s") >= (iron.preheat_min + iron.blow_min) * 60, "鼓滿了該鼓的時間")
		local wake = open_furnace(st, at, 100)
		local n = T.count(st, I .. "iron_bloom")
		T.check(wake:find("^敲開煉爐，得到粗鐵×" .. n), "開爐得粗鐵：" .. wake)
		T.check(n >= iron.yield_kg[1] / 0.5 and n <= iron.yield_kg[2] / 0.5, "產量在 2.5–5 公斤之間：" .. n .. " 塊")
		if round < M.bloomery_smelts then
			T.eq(core.get_node(at).name, BLOOMERY, "爐子還能再用")
			T.check(seen(st):find("泥乾透了", 1, true), "用過的爐不用再風乾")
		else
			T.check(wake:find("爐壁燒穿了", 1, true), "第三爐開完爐壁燒穿：" .. wake)
			T.eq(core.get_node(at).name, "air", "煉爐沒了")
		end
		T.remove(st)
	end
end)

case("開爐：with 寫火熄了的那一座煉爐和鎚，敲開的粗鐵拿在手上、鎚照工時磨損；爐子還在、算用過一爐；沒寫鎚、爐太遠都不開", function()
	if not ready() then
		return
	end
	local iron = island_items.smelt("iron")
	local held = charge()
	held[#held + 1] = { name = I .. "stone_hammer", count = 1 }
	local st, base = stand(held)
	local was = st.obj:get_pos()
	local at = bloomery_at(base, M.dry_days)
	T.eq(light_bloomery(st, at), "料裝進煉爐，火生起來了", "裝爐點火")
	-- 這一條只看開爐：風當作已經鼓滿（鼓風本身在上面「煉一爐鐵」、下面「停風」兩條），爐子照規則自己落火
	local meta = core.get_meta(at)
	meta:set_float("blown_s", (iron.preheat_min + iron.blow_min) * 60)
	meta:set_float("last_blow", island_clock.now())
	T.check(seen(st):find("火熄了，還沒敲開", 1, true), "風鼓夠了火落下去：" .. seen(st))
	T.eq(core.get_node(at).name, COLD, "煉爐熄了")
	-- 沒寫鎚（R9）：不替他從身上挑
	local none = T.act(st, { action = "craft", target = T.method("open_furnace"), with = T.cell(st, at) }, 20)
	T.check(none:find("^with 沒寫") and none:find("什麼也沒做$"), "沒寫鎚（R9）：" .. none)
	-- 站到六公尺外：寫了爐的編號也搆不到，不替他走過去（R5）
	local away = vector.offset(was, 6, 0, 0)
	st.obj:set_pos(away)
	none = open_furnace(st, at, 20)
	T.check(none:find("伸手搆不到，什麼也沒做$") and not moved(st, away), "爐太遠（R5）：" .. none)
	T.eq(core.get_node(at).name, COLD, "爐還沒敲開")
	st.obj:set_pos(was)
	local wake = open_furnace(st, at, 100)
	local n = T.count(st, I .. "iron_bloom")
	T.check(n > 0 and wake == "敲開煉爐，得到粗鐵×" .. n, "開爐得粗鐵、拿在手上：" .. wake)
	T.check(n >= iron.yield_kg[1] / 0.5 and n <= iron.yield_kg[2] / 0.5, "產量在 2.5–5 公斤之間：" .. n .. " 塊")
	local hammer = island_actors.entry_by_name(st, I .. "stone_hammer")
	T.check(hammer and (hammer.used or 0) > 0, "鎚照工時磨損")
	T.eq(core.get_node(at).name, BLOOMERY, "爐子還在")
	T.eq(core.get_meta(at):get_int("uses"), 1, "算用過一爐")
	T.remove(st)
end)

case("開爐：煉爐還燒著就開不得，照實講是哪一座爐", function()
	if not ready() then
		return
	end
	local held = charge()
	held[#held + 1] = { name = I .. "stone_hammer", count = 1 }
	local st, base = stand(held)
	local at = bloomery_at(base, M.dry_days)
	T.eq(light_bloomery(st, at), "料裝進煉爐，火生起來了", "裝爐點火")
	T.eq(T.bare(open_furnace(st, at, 20)), "煉爐還燒著，開不得，什麼也沒做", "燒著的時候開不得")
	T.eq(core.get_node(at).name, LIT, "爐還燒著")
	T.eq(T.count(st, I .. "iron_bloom"), 0, "沒有敲出東西")
	T.remove(st)
end)

case("停風：沒有人鼓風連續超過十五分鐘，這一爐廢了；開爐只有爐渣和沒燒到的料", function()
	if not ready() then
		return
	end
	local held = charge()
	local st, base = stand(held)
	local iron = island_items.smelt("iron")
	held[#held + 1] = { name = I .. "bellows", count = 1 }
	held[#held + 1] = { name = I .. "stone_hammer", count = 1 }
	local at = bloomery_at(base, M.dry_days)
	T.eq(light_bloomery(st, at), "料裝進煉爐，火生起來了", "裝爐點火")
	-- 停不到十五分鐘：還活著
	island_clock.advance((M.stall_min - 3) * 60)
	T.check(seen(st):find("燒著，沒有人在鼓風", 1, true), "停十二分鐘還燒著：" .. seen(st))
	-- 鼓一陣之後停超過十五分鐘
	T.start(st, bellows_intent(st, at))
	T.wait(function()
		return core.get_meta(at):get_float("blown_s") >= 30 * 60
	end, 200, "鼓了半小時")
	st.act = { kind = "idle" }
	island_clock.advance((M.stall_min + 1) * 60)
	T.check(seen(st):find("火熄了，還沒敲開", 1, true), "停十六分鐘，火熄了：" .. seen(st))
	T.eq(core.get_node(at).name, COLD, "煉爐熄了")
	T.eq(core.get_meta(at):get_int("dead"), 1, "這一爐廢了")
	T.eq(T.bare(T.act(st, bellows_intent(st, at), 20)), "煉爐的火已經熄了，沒鼓風", "熄了再鼓也沒有用")
	local wake = open_furnace(st, at, 100)
	T.check(wake:find("^敲開煉爐，裡面沒有結成塊，只有爐渣×1；沒燒到的"), "開爐只有渣：" .. wake)
	T.eq(T.count(st, I .. "iron_bloom"), 0, "沒有粗鐵")
	local left = tonumber(wake:match("木炭×(%d+)"))
	T.check(left and left > 0 and left < iron.charge[I .. "charcoal"], "沒燒到的炭照比例留在爐邊：" .. wake)
	T.eq(core.get_node(at).name, BLOOMERY, "爐子還在（用掉一爐的壽命）")
	T.eq(core.get_meta(at):get_int("uses"), 1, "算用過一爐")
	T.remove(st)
end)

case("下雨：露天的煉爐被澆熄，這一爐廢了；鍛爐被澆熄變回沒火的鍛爐", function()
	if not ready() then
		return
	end
	local st, base = stand(charge())
	local at = bloomery_at(base, M.dry_days)
	T.eq(light_bloomery(st, at), "料裝進煉爐，火生起來了", "裝爐點火")
	island_nodes.fire_out(at, true)
	T.eq(core.get_node(at).name, COLD, "煉爐被澆熄")
	T.eq(core.get_meta(at):get_int("dead"), 1, "這一爐廢了")
	local east = vector.offset(base, 1, 0, 0)
	core.set_node(east, { name = FORGE })
	st.held = { { name = I .. "flint_steel", count = 1 }, { name = I .. "charcoal", count = island_items.forge_fuel()[I .. "charcoal"] } }
	T.eq(light_forge(st, east), "鍛爐裡的炭火生起來了", "鍛爐生火用木炭")
	T.eq(core.get_node(east).name, FORGE_LIT, "鍛爐燒著")
	T.eq(T.count(st, I .. "charcoal"), 0, "用掉木炭")
	T.check(seen(st):find("一座鍛爐（東就在旁邊，燒著炭火）", 1, true), "快照看得到鍛爐燒著：" .. seen(st))
	island_nodes.fire_out(east, true)
	T.eq(core.get_node(east).name, FORGE, "澆熄了還是鍛爐")
	T.remove(st)
end)

case("打鐵：with 要寫燒著的鍛爐、石砧、鎚、夾、風箱和料，少寫一樣、場所搆不到都做不了；粗鐵鍛實成鐵料、打成斧刃、裝柄成斧頭；三件工具都磨損", function()
	if not ready() then
		return
	end
	local C = I .. "charcoal"
	-- 身上只帶鍛爐生火的炭；打鐵用的 60 公斤木炭（一個一斤）堆在腳邊——材料放在腳邊也算（SPEC §4.6.1），
	-- 全揹在身上會超過拿得動的上限，後來拿到手的風箱就落在地上、不算在手上
	local st, base = stand({ { name = I .. "flint_steel", count = 1 }, { name = C, count = island_items.forge_fuel()[C] },
		{ name = I .. "iron_bloom", count = 6 }, { name = I .. "handle", count = 1 },
		{ name = I .. "stone_hammer", count = 1 }, { name = I .. "iron_tongs", count = 1 },
		{ name = I .. "knife", count = 1 } }) -- 裝柄要有刃的工具削柄頭（SPEC §4.6 換柄、§4.6.1 步驟 10）
	local was = st.obj:get_pos() -- 動作前站的地方：核對世界沒有替他走
	local east, west, far = vector.offset(base, 1, 0, 0), vector.offset(base, -1, 0, 0), vector.offset(base, 0, 0, 6)
	core.set_node(east, { name = FORGE })
	-- 鍛爐沒生火：寫了它的編號也不算「燒著的鍛爐」
	local wake = T.act(st, { action = "craft", target = T.method("iron_bar"), with = T.with(st, "iron_bar") .. " " .. T.cell(st, east) }, 20)
	T.check(wake:find("^with 寫的 ") and wake:find("不是這個動作用得上的東西，什麼也沒做$"), "沒生火的鍛爐用不上：" .. wake)
	T.eq(light_forge(st, east), "鍛爐裡的炭火生起來了", "鍛爐生火")
	island_items.drop(base, C, island_items.metal_n_of(C, 60))
	T.sleep(1)
	local function bar(timeout)
		return T.craft(st, "iron_bar", { ground = true, timeout = timeout or 20 })
	end
	-- 兩個場所先看第一個（SPEC §4.3.1）；沒有石砧＝with 寫不出來（R9）
	T.eq(bar(), "with 沒寫石砧，什麼也沒做", "鍛爐燒著、沒寫石砧（R9）")
	core.set_node(west, { name = ANVIL })
	T.eq(bar(), "with 沒寫皮囊風箱，什麼也沒做", "沒有風箱（R9）")
	island_actors.add_to_held(st, I .. "bellows", 1)
	-- 石砧在六公尺外：寫了編號也搆不到，世界不替他走過去（R5）
	core.remove_node(west)
	core.set_node(far, { name = ANVIL })
	wake = bar()
	T.check(wake:find("伸手搆不到，什麼也沒做$") and not moved(st, was), "石砧太遠（R5）：" .. wake)
	core.remove_node(far)
	core.set_node(west, { name = ANVIL })
	-- 沒寫燒著的鍛爐（R9）：不替他找身邊那一座
	wake = T.act(st, { action = "craft", target = T.method("iron_bar"),
		with = tags(st, { I .. "iron_bloom", C, I .. "stone_hammer", I .. "iron_tongs", I .. "bellows" }, true) .. " " .. T.cell(st, west) }, 20)
	T.check(wake:find("^with 沒寫") and wake:find("什麼也沒做$"), "沒寫鍛爐（R9）：" .. wake)
	T.eq(T.count(st, I .. "iron_bloom"), 6, "什麼都沒用掉")
	for _ = 1, 3 do
		T.eq(bar(200), "做好了：鐵料", "兩塊粗鐵鍛實成五小塊鐵料")
		core.get_meta(east):set_float("out_at", island_clock.now() + 8 * 3600) -- 案例不管鍛爐的火燒多久
	end
	T.eq(T.count(st, I .. "iron_bar"), 15, "六塊粗鐵（3 公斤）得十五小塊鐵料（1.5 公斤）")
	T.eq(T.craft(st, "axe_head", { ground = true, timeout = 200 }), "做好了：斧刃", "十五小塊鐵料打一個斧刃")
	T.eq(T.count(st, I .. "iron_bar"), 0, "鐵料用完")
	-- 裝柄走換柄那一條配方，回報照配方名（跟 wear 組的換柄同一句）
	T.eq(T.craft(st, "rehaft_axe", { timeout = 60 }), "做好了：斧頭換柄", "斧刃裝上木柄")
	T.eq(T.count(st, I .. "axe"), 1, "一把斧頭")
	for _, name in ipairs({ "stone_hammer", "bellows", "iron_tongs" }) do
		local e = island_actors.entry_by_name(st, I .. name)
		T.check(e and (e.used or 0) >= 3 * 300 + 240 - 1, name .. " 照工時磨損")
	end
	T.remove(st)
end)

case("重打：with 寫要重打的那一件、鐵料、木炭、工具和場所；磨耗了的斧頭重打完用掉多少歸零、不再有自己的號；寫了兩件用舊的、沒有用舊的鐵器都照實講", function()
	if not ready() then
		return
	end
	local life = island_items.WEAR[I .. "axe"].life
	local st, base = stand({ { name = I .. "axe", count = 1, used = life * 0.5 },
		{ name = I .. "knife", count = 1, used = island_items.WEAR[I .. "knife"].life * 0.5 }, { name = I .. "iron_bar", count = 5 },
		{ name = I .. "charcoal", count = island_items.metal_n_of(I .. "charcoal", island_items.REFORGE.charcoal_kg) }, { name = I .. "stone_hammer", count = 1 }, { name = I .. "tongs", count = 1 },
		{ name = I .. "bellows", count = 1 } })
	core.set_node(vector.offset(base, 1, 0, 0), { name = FORGE_LIT })
	island_nodes.light_fire(vector.offset(base, 1, 0, 0), 8 * 3600, 1)
	core.set_node(vector.offset(base, -1, 0, 0), { name = ANVIL })
	local mats = { I .. "axe", I .. "iron_bar", I .. "charcoal" }
	local none = T.act(st, { action = "craft", target = T.method("reforge"),
		with = tags(st, { I .. "axe", I .. "iron_bar", I .. "charcoal", I .. "stone_hammer", I .. "tongs", I .. "bellows" }) }, 20)
	T.check(none:find("^with 沒寫") and none:find("什麼也沒做$"), "沒寫鍛爐和石砧：不替他找（R9）：" .. none)
	-- with 寫了兩件用舊的鐵器：一次打一件，世界不替他挑磨得最厲害的那一件
	local axe_no, knife_no = T.item(st, I .. "axe"), T.item(st, I .. "knife")
	local two = T.craft(st, "reforge", { extra = tags(st, { I .. "axe", I .. "knife", I .. "iron_bar", I .. "charcoal" }), timeout = 20 })
	T.check(two:find("^with 寫了 2 件用舊的鐵器（") and two:find(axe_no, 1, true) and two:find(knife_no, 1, true)
		and two:find("重打一次打一件，什麼也沒做$"), "寫了兩件用舊的：照實講、不做：" .. two)
	T.eq(T.count(st, I .. "iron_bar"), 5, "鐵料沒動")
	T.eq(island_actors.entry_by_name(st, I .. "axe").used, life * 0.5, "斧頭沒打")
	T.eq(T.craft(st, "reforge", { extra = tags(st, mats), timeout = 100 }), "把斧頭重打好了", "重打斧頭")
	local axe = island_actors.entry_by_name(st, I .. "axe")
	T.eq(axe.used, nil, "用掉多少歸零")
	T.eq(axe.no, nil, "跟新的一樣：不再有自己的號")
	T.check(T.item(st, I .. "axe") ~= axe_no, "快照上那把斧頭不再是原來那個號")
	T.eq(T.count(st, I .. "iron_bar"), 3, "用掉一半的斧頭補 2 小塊")
	T.eq(T.count(st, I .. "charcoal"), 0, "用掉木炭")
	T.eq(island_actors.entry_by_name(st, I .. "knife").used, island_items.WEAR[I .. "knife"].life * 0.5, "刀沒動")
	T.eq(T.craft(st, "reforge", { extra = T.item(st, I .. "axe"), timeout = 20 }),
		"沒寫要重打哪一件（with 裡沒有用舊了的鐵器），什麼也沒做", "沒用舊的不用重打")
	T.remove(st)
end)
