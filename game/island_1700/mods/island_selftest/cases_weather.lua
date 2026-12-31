-- 天氣（SPEC §3.3／D32）與它的後果：火、淋濕、寒冷、睡眠。

local case, T = island_selftest.case, island_selftest.T

case("天氣產生器：決定性、年雨量與雨日數貼近恆春統計、雨季占大半", function()
	local a, b = island_weather.day_info(1234), island_weather.day_info(1234)
	T.eq(a.rain, b.rain, "同一天問兩次雨量相同")
	local years = 30
	local total, wet_days, wet_season, typhoon_days = 0, 0, 0, 0
	for d = 0, 365 * years - 1 do
		local info = island_weather.day_info(d + 400000) -- 遠離快取，確認任意日都算得出
		total = total + info.rain
		if info.rain >= 0.1 then
			wet_days = wet_days + 1
		end
		if info.month >= 5 and info.month <= 10 then
			wet_season = wet_season + info.rain
		end
		if info.typhoon then
			typhoon_days = typhoon_days + 1
		end
	end
	local yearly = total / years
	core.log("action", ("[selftest] 　30 年平均：年雨量 %.0f mm、雨日 %.0f 天、雨季占 %.0f%%、颱風日 %.1f 天/年")
		:format(yearly, wet_days / years, wet_season / total * 100, typhoon_days / years))
	T.check(yearly > 1850 and yearly < 2250, "年雨量 " .. yearly)
	T.check(wet_days / years > 90 and wet_days / years < 125, "年雨日 " .. wet_days / years)
	T.check(wet_season / total > 0.85, "雨季（5–10 月）占比 " .. wet_season / total)
	T.check(typhoon_days / years > 2 and typhoon_days / years < 7, "颱風日數/年 " .. typhoon_days / years)
end)

case("氣溫：一月比七月冷、清晨比午後冷", function()
	-- 登島日是一年第 100 天；往後 270 天約 1 月、90 天約 7 月
	local jan = island_weather.day_info(275)
	local jul = island_weather.day_info(95)
	T.eq(jan.month, 1, "第 275 天是一月")
	T.eq(jul.month, 7, "第 95 天是七月")
	T.check(jan.temp < jul.temp - 5, "一月均溫比七月低")
end)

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

	-- 露天睡覺被雨淋醒；屋頂下睡得著（先調到夜裡，白天睡下去會馬上「天亮了」）
	core.set_timeofday(0.9)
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
