-- 天氣（SPEC §3.3／D32）與它的後果：火、淋濕、寒冷、睡眠。

local case, T = island_selftest.case, island_selftest.T

case("雨：露天的營火被澆熄、有頂的不會；人淋濕、有遮蔽就不淋", function()
	local p = T.flat(300, 40)
	local open_fire = vector.offset(p, 3, 0, 0)
	local roofed_fire = vector.offset(p, -3, 0, 0)
	core.set_node(open_fire, { name = "island_nodes:campfire" })
	core.set_node(roofed_fire, { name = "island_nodes:campfire" })
	core.set_node(vector.offset(roofed_fire, 0, 3, 0), { name = "island_nodes:bamboo_roof" })
	local wet = T.actor(p, {})
	local dry_pos = vector.offset(p, 0, 0, 4)
	core.set_node(vector.offset(dry_pos, 0, 3, 0), { name = "island_nodes:bamboo_roof" })
	local dry = T.actor(dry_pos, {})
	T.sleep(1)

	island_weather.force = { rate = 10, temp = 26, wind = 3 }
	T.wait(function() return core.get_node(open_fire).name ~= "island_nodes:campfire" end, 15, "露天的火熄掉")
	T.eq(core.get_node(roofed_fire).name, "island_nodes:campfire", "有頂的火還在燒")
	T.wait(function() return wet.body.wet > 0.9 end, 30, "露天的人濕透")
	T.check(dry.body.wet < 0.1, "屋頂下的人沒濕")
	local snap = island_actors.snapshot(wet)
	T.check(table.concat(snap["天氣"], "｜"):find("雨直接淋在身上", 1, true), "快照：淋著雨")
	T.check(table.concat(snap["身體"], "｜"):find("全身濕透", 1, true), "快照：全身濕透")
	T.check(table.concat(island_actors.snapshot(dry)["天氣"], "｜"):find("頭上有東西遮著", 1, true), "快照：有遮蔽")

	-- 露天睡覺被雨淋醒；屋頂下睡得著（夜裡、夠睏才躺得下去，SPEC §4.1 越暗越好睡）
	core.set_timeofday(0.9)
	wet.body.fatigue, dry.body.fatigue = 0.9, 0.9
	island_actors.apply_intent(wet, { action = "sleep" })
	island_actors.apply_intent(dry, { action = "sleep" })
	T.wait(function() return wet.act.kind == "idle" end, 10, "露天的人被淋醒")
	T.eq(wet.wake, "被雨淋醒了", "醒來的原因")
	T.eq(dry.act.kind, "sleep", "屋頂下的人還在睡")

	-- 雨停：身上慢慢乾
	island_weather.force = { rate = 0, temp = 26, wind = 3 }
	T.wait(function() return wet.body.wet < 0.5 end, 60, "雨停後晾乾")
	island_weather.force = nil
	core.set_timeofday(0.3)
	core.remove_node(roofed_fire)
	T.remove(wet)
	T.remove(dry)
end)

case("寒冷：濕＋風＋低溫要多燒熱量；火邊不冷；撐過頭會失溫而死", function()
	-- 純身體模型（不必等世界時間）
	local function run(env, hours, activity)
		local b = island_body.new(60, 30)
		b.water_deficit = -1000 -- 這個案例只看冷，不讓他先渴死
		local cause
		for _ = 1, hours * 4 do
			cause = cause or island_body.tick(b, activity or "rest", 0.25, env)
			b.water_deficit = -1000
			b.reserve = math.max(b.reserve, b.cap * 0.5)
		end
		return b, cause
	end
	local warm = run({ temp = 27, rain = 0, wind = 2 }, 8)
	T.eq(warm.chill, 0, "夏天乾爽：核心體溫不掉")
	T.check(warm.cold < 1, "夏天乾爽：不覺得冷")

	local winter_wet = run({ temp = 18, rain = 5, wind = 5 }, 8)
	T.check(winter_wet.cold > 8, "冬夜淋雨吹風：冷得發抖")
	T.check(winter_wet.chill > 0 and winter_wet.chill < island_body.CFG.chill_death_c,
		"冬夜淋雨一晚：體溫下降但還活著（" .. winter_wet.chill .. "）")

	local by_fire = run({ temp = 18, rain = 0, wind = 5, fire = true }, 8)
	T.eq(by_fire.chill, 0, "火邊：體溫不掉")

	-- 燒的熱量：同樣 8 小時，冷的人儲備掉得多
	local b1 = island_body.new(60, 30)
	local b2 = island_body.new(60, 30)
	for _ = 1, 32 do
		island_body.tick(b1, "rest", 0.25, { temp = 27, rain = 0, wind = 0 })
		island_body.tick(b2, "rest", 0.25, { temp = 18, rain = 5, wind = 5 })
	end
	T.check(b2.reserve < b1.reserve - 500, "發抖多燒了熱量")

	local _, cause = run({ temp = 16, rain = 20, wind = 35 }, 48)
	T.eq(cause, "失溫", "颱風夜淋兩天：失溫而死")
end)

-- 讀不到不是空的（SPEC §7）：頭上那一柱跨到上面一個區塊、而上面那一塊不在記憶體時，
-- 屋頂讀出來是 ignore，有頂的火、燈、泥牆會被當成露天的。這裡把它排成必然（引擎設定不動）：
-- 在沒有動物會鎖到的遠海上，腳下那一格放在一個區塊的最上面一層、屋頂放在上面那個區塊，
-- 等兩塊都閒置被卸掉之後，只把腳下那一塊讀回來
local ROOF_SPOT = { x = 2400, y = 31, z = 400 } -- y=31 是區塊（16–31）的最上面一層
local ROOF_UP = 5                                -- 屋頂在頭上第幾格（在上面那個區塊裡；遮蔽往上看 12 格）
local UNLOAD_WAIT_S = 90                         -- 等卸載最多等多久（秒）：期限 29 秒、每 2.95 秒檢查一次
case("遮蔽：頭上的屋頂在沒讀進記憶體的區塊裡，照樣算有遮（讀不到先讀回來，不當成沒有頂）", function()
	local pos = vector.new(ROOF_SPOT)
	local roof = vector.offset(pos, 0, ROOF_UP, 0)
	T.emerge(vector.offset(pos, 0, -1, 0), roof, function()
		core.set_node(vector.offset(pos, 0, -1, 0), { name = "island_nodes:stone" })
		core.set_node(roof, { name = "island_nodes:bamboo_roof" })
		T.check(island_weather.sheltered(pos), "都在記憶體時：有遮")
	end)
	T.wait(function()
		return not core.compare_block_status(pos, "loaded") and not core.compare_block_status(roof, "loaded")
	end, UNLOAD_WAIT_S, "腳下和屋頂那兩塊都閒置被卸掉")
	core.load_area(pos)
	T.check(core.compare_block_status(pos, "loaded"), "腳下那一塊讀回來了")
	T.eq(core.get_node(roof).name, "ignore", "屋頂那一塊不在記憶體，直接讀是 ignore")
	T.check(island_weather.sheltered(pos), "屋頂那一塊不在記憶體：照樣算有遮")
	core.remove_node(roof)
	T.check(not island_weather.sheltered(pos), "屋頂拿掉之後：沒有遮")
	core.remove_node(vector.offset(pos, 0, -1, 0))
end)
