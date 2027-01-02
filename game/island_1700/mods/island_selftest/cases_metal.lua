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
	return table.concat(island_actors.snapshot(st)["看到"] or {}, "｜")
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

case("煉爐、鍛爐、石砧：就地砌；煉爐剛砌好泥是濕的，放三天才乾透（快照看得到）", function()
	local st, base = stand({ { name = I .. "dirt_pile", count = 8 }, { name = I .. "thatch", count = 3 },
		{ name = I .. "stone", count = 10 } })
	T.eq(T.intent(st, { action = "craft", target = "煉爐 北邊" }, 200), "做好了：煉爐，就立在那裡", "六擔土三捆草砌一座煉爐")
	local north = vector.offset(base, 0, 0, -1)
	T.eq(core.get_node(north).name, BLOOMERY, "北邊是煉爐")
	T.check(seen(st):find("一座煉爐（北就在旁邊，泥還是濕的）", 1, true), "剛砌好泥是濕的：" .. seen(st))
	age(north, M.dry_days)
	T.check(seen(st):find("一座煉爐（北就在旁邊，泥乾透了）", 1, true), "放三天乾透了：" .. seen(st))
	T.eq(T.intent(st, { action = "craft", target = "鍛爐 東邊" }, 100), "做好了：鍛爐，就立在那裡", "四塊石兩擔土砌一座鍛爐")
	T.eq(core.get_node(vector.offset(base, 1, 0, 0)).name, FORGE, "東邊是鍛爐")
	T.eq(T.intent(st, { action = "craft", target = "石砧 西邊" }, 100), "做好了：石砧，就立在那裡", "六塊石埋一塊石砧")
	T.eq(core.get_node(vector.offset(base, -1, 0, 0)).name, ANVIL, "西邊是石砧")
	T.remove(st)
end)

case("生火指名煉爐：身邊沒有爐、沒有火石、料不夠，各照實講；沒指名爐子的生火照舊", function()
	local st, base = stand({ { name = I .. "flint_steel", count = 1 } })
	T.eq(T.intent(st, { action = "start_fire", target = "煉爐" }, 20), "身邊沒有煉爐", "沒有煉爐")
	T.eq(T.intent(st, { action = "start_fire", target = "鍛爐" }, 20), "身邊沒有鍛爐", "沒有鍛爐")
	T.eq(T.intent(st, { action = "bellows" }, 20), "手上沒有風箱", "沒有風箱")
	st.held = {}
	bloomery_at(base, M.dry_days)
	T.eq(T.intent(st, { action = "start_fire", target = "煉爐" }, 20), "煉爐點不著：身上沒有取得了火的東西，生不了火", "沒有取火的東西")
	if ready() then
		st.held = { { name = I .. "flint_steel", count = 1 }, { name = I .. "charcoal", count = 1 } }
		T.eq(T.intent(st, { action = "start_fire", target = "煉爐" }, 20), "材料不夠，缺木炭", "一爐的料不夠就點不了")
	end
	T.remove(st)
end)

case("煉爐沒乾透就點火：爐壁裂開、爐子毀了，料還在", function()
	if not ready() then
		return
	end
	local st, base = stand(charge())
	local at = bloomery_at(base, 1)
	T.eq(T.intent(st, { action = "start_fire", target = "煉爐" }, 60), "火一燒起來，還沒乾透的爐壁就裂開、垮了", "濕的爐一燒就裂")
	T.eq(core.get_node(at).name, "air", "煉爐沒了")
	T.eq(T.count(st, I .. "charcoal"), island_items.smelt("iron").charge[I .. "charcoal"], "料沒有燒到")
	T.remove(st)
end)

case("煉一爐鐵：裝爐點火、鼓風七個多小時、開爐得粗鐵；同一座爐同一爐的產量固定；燒滿三爐爐壁燒穿", function()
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
		T.eq(T.intent(st, { action = "start_fire", target = "煉爐" }, 60), "料裝進煉爐，火生起來了", "裝爐點火")
		T.eq(core.get_node(at).name, LIT, "煉爐燒著")
		T.eq(T.count(st, I .. "charcoal"), 0, "一爐的料一次裝進去")
		T.eq(T.intent(st, { action = "craft", target = "開爐" }, 20), "煉爐還燒著，開不得", "燒著的時候開不得")
		T.check(seen(st):find("燒著，沒有人在鼓風", 1, true), "快照看得到沒有人在鼓風：" .. seen(st))
		-- 鼓到燒完（身體的警報會打斷：打斷了就接著鼓，間隔遠小於停風容忍）
		for _ = 1, 40 do
			local wake = T.intent(st, { action = "bellows" }, 900)
			if wake == "爐裡的炭燒完了，火落下去了" or core.get_node(at).name ~= LIT then
				break
			end
		end
		T.eq(core.get_node(at).name, COLD, "風鼓夠了，火落下去")
		T.eq(core.get_meta(at):get_int("dead"), 0, "這一爐沒有廢")
		T.check(core.get_meta(at):get_float("blown_s") >= (iron.preheat_min + iron.blow_min) * 60, "鼓滿了該鼓的時間")
		local wake = T.intent(st, { action = "craft", target = "開爐" }, 100)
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
	T.intent(st, { action = "start_fire", target = "煉爐" }, 60)
	-- 停不到十五分鐘：還活著
	island_clock.advance((M.stall_min - 3) * 60)
	T.check(seen(st):find("燒著，沒有人在鼓風", 1, true), "停十二分鐘還燒著：" .. seen(st))
	-- 鼓一陣之後停超過十五分鐘
	island_actors.apply_intent(st, { action = "bellows" })
	T.wait(function()
		return core.get_meta(at):get_float("blown_s") >= 30 * 60
	end, 200, "鼓了半小時")
	st.act = { kind = "idle" }
	island_clock.advance((M.stall_min + 1) * 60)
	T.check(seen(st):find("火熄了，還沒敲開", 1, true), "停十六分鐘，火熄了：" .. seen(st))
	T.eq(core.get_node(at).name, COLD, "煉爐熄了")
	T.eq(core.get_meta(at):get_int("dead"), 1, "這一爐廢了")
	T.eq(T.intent(st, { action = "bellows" }, 20), "煉爐的火已經熄了", "熄了再鼓也沒有用")
	local wake = T.intent(st, { action = "craft", target = "開爐" }, 100)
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
	T.intent(st, { action = "start_fire", target = "煉爐" }, 60)
	island_nodes.fire_out(at, true)
	T.eq(core.get_node(at).name, COLD, "煉爐被澆熄")
	T.eq(core.get_meta(at):get_int("dead"), 1, "這一爐廢了")
	local east = vector.offset(base, 1, 0, 0)
	core.set_node(east, { name = FORGE })
	st.held = { { name = I .. "flint_steel", count = 1 }, { name = I .. "charcoal", count = island_items.forge_fuel()[I .. "charcoal"] } }
	T.eq(T.intent(st, { action = "start_fire", target = "鍛爐" }, 40), "鍛爐裡的炭火生起來了", "鍛爐生火用木炭")
	T.eq(core.get_node(east).name, FORGE_LIT, "鍛爐燒著")
	T.eq(T.count(st, I .. "charcoal"), 0, "用掉木炭")
	T.check(seen(st):find("一座鍛爐（東就在旁邊，燒著炭火）", 1, true), "快照看得到鍛爐燒著：" .. seen(st))
	island_nodes.fire_out(east, true)
	T.eq(core.get_node(east).name, FORGE, "澆熄了還是鍛爐")
	T.remove(st)
end)

case("打鐵：要燒著的鍛爐、石砧、鎚、夾、風箱，少一樣做不了；粗鐵鍛實成鐵料、打成斧刃、裝柄成斧頭；三件工具都磨損", function()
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
	island_items.drop(base, C, island_items.metal_n_of(C, 60))
	local east, west = vector.offset(base, 1, 0, 0), vector.offset(base, -1, 0, 0)
	core.set_node(east, { name = FORGE })
	T.eq(T.intent(st, { action = "craft", target = "鐵料" }, 20), "沒有趁手的工具，做不了", "沒有風箱")
	island_actors.add_to_held(st, I .. "bellows", 1)
	-- 兩個場所先看第一個（SPEC §4.3.1）：鍛爐沒生火、石砧也沒有，講的是鍛爐；火生起來才輪到石砧
	T.eq(T.intent(st, { action = "craft", target = "鐵料" }, 20), "這裡做不了——身邊要有燒著的鍛爐", "鍛爐沒生火、也沒有石砧")
	T.intent(st, { action = "start_fire", target = "鍛爐" }, 40)
	T.eq(T.intent(st, { action = "craft", target = "鐵料" }, 20), "這裡做不了——身邊要有石砧", "鍛爐燒著、沒有石砧")
	core.set_node(west, { name = ANVIL })
	for _ = 1, 3 do
		T.eq(T.intent(st, { action = "craft", target = "鐵料" }, 200), "做好了：鐵料", "兩塊粗鐵鍛實成五小塊鐵料")
		core.get_meta(east):set_float("out_at", island_clock.now() + 8 * 3600) -- 案例不管鍛爐的火燒多久
	end
	T.eq(T.count(st, I .. "iron_bar"), 15, "六塊粗鐵（3 公斤）得十五小塊鐵料（1.5 公斤）")
	T.eq(T.intent(st, { action = "craft", target = "斧刃" }, 200), "做好了：斧刃", "十五小塊鐵料打一個斧刃")
	T.eq(T.count(st, I .. "iron_bar"), 0, "鐵料用完")
	-- 對象寫「斧頭」對到的是換柄那一條配方，回報照配方名（跟 wear 組的換柄同一句）
	T.eq(T.intent(st, { action = "craft", target = "斧頭" }, 60), "做好了：斧頭換柄", "斧刃裝上木柄")
	T.eq(T.count(st, I .. "axe"), 1, "一把斧頭")
	for _, name in ipairs({ "stone_hammer", "bellows", "iron_tongs" }) do
		local e = island_actors.entry_by_name(st, I .. name)
		T.check(e and (e.used or 0) >= 3 * 300 + 240 - 1, name .. " 照工時磨損")
	end
	T.remove(st)
end)

case("重打：磨耗了的斧頭補上鐵料重打，用掉多少歸零；沒有用舊的鐵器照實講", function()
	if not ready() then
		return
	end
	local life = island_items.WEAR[I .. "axe"].life
	local st, base = stand({ { name = I .. "axe", count = 1, used = life * 0.5 }, { name = I .. "iron_bar", count = 5 },
		{ name = I .. "charcoal", count = island_items.metal_n_of(I .. "charcoal", island_items.REFORGE.charcoal_kg) }, { name = I .. "stone_hammer", count = 1 }, { name = I .. "tongs", count = 1 },
		{ name = I .. "bellows", count = 1 } })
	core.set_node(vector.offset(base, 1, 0, 0), { name = FORGE_LIT })
	island_nodes.light_fire(vector.offset(base, 1, 0, 0), 8 * 3600, 1)
	core.set_node(vector.offset(base, -1, 0, 0), { name = ANVIL })
	T.eq(T.intent(st, { action = "craft", target = "重打 斧頭" }, 100), "把斧頭重打好了", "重打斧頭")
	T.eq(island_actors.entry_by_name(st, I .. "axe").used, nil, "用掉多少歸零")
	T.eq(T.count(st, I .. "iron_bar"), 3, "用掉一半的斧頭補 2 小塊")
	T.eq(T.count(st, I .. "charcoal"), 0, "用掉木炭")
	T.eq(T.intent(st, { action = "craft", target = "重打 斧頭" }, 20), "身上沒有用舊了的斧頭", "沒用舊的不用重打")
	T.remove(st)
end)
