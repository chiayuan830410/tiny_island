-- island_brain：心智層（SPEC D26 三層中的第三層）。
-- 只負責搬運：snapshot → HTTP → intent → apply_intent。不含任何行為規則。

local http = core.request_http_api()
if not http then
	core.log("error", "[island_brain] 拿不到 HTTP API——island_brain 必須列在 secure.http_mods")
	return
end

local URL = core.settings:get("island_brain_url")
	or "http://host.docker.internal:17777/decide"

island_brain = { calls = 0, cost = 0 }
-- 保險絲：一次伺服器生命週期最多呼叫這麼多次模型，超過就全面停腦（防失控燒錢）
local MAX_CALLS = tonumber(core.settings:get("island_brain_max_calls")) or 2000

function island_brain.enable(st, model)
	st.brain = model or "claude-haiku-5-5"
end

local timer = 0
core.register_globalstep(function(dtime)
	timer = timer + dtime
	if timer < 1.5 then
		return
	end
	timer = 0
	if island_brain.calls >= MAX_CALLS then
		if not island_brain.fuse_blown then
			island_brain.fuse_blown = true
			core.log("error", "[island_brain] 呼叫數達上限 " .. MAX_CALLS .. "，停腦")
			core.chat_send_all("※ 模型呼叫數達上限，所有角色停止思考")
		end
		return
	end
	for _, st in pairs(island_actors.all()) do
		if st.brain and not st.dead and st.act.kind == "idle" and not st.awaiting
			and st.obj:get_pos() then
			st.awaiting = true
			-- 站著想事情（D28：非同步等待）。thinking 標記讓別人看到的是「站著」，
			-- 不是「在忙著做事」——視覺上他本來就只是站著。
			st.act = { kind = "busy", left = 999, done_wake = nil, thinking = true }
			local snap = island_actors.snapshot(st)
			http.fetch({
				url = URL,
				method = "POST",
				timeout = 190,
				extra_headers = { "Content-Type: application/json" },
				data = core.write_json({ name = st.name, input = core.write_json(snap),
					model = st.brain, system_extra = st.brain_extra }),
			}, function(res)
				st.awaiting = false
				if st.dead or not st.obj:get_pos() then
					return
				end
				st.act = { kind = "idle" }
				if not res.succeeded or res.code ~= 200 then
					core.log("warning", "[island_brain] " .. st.name .. " 呼叫失敗 code="
						.. tostring(res.code) .. " " .. tostring(res.data):sub(1, 200))
					st.act = { kind = "busy", left = 10, done_wake = st.wake } -- 稍後重試，保留原 wake
					return
				end
				local resp = core.parse_json(res.data)
				if resp and resp.intent and resp.intent.action then
					island_brain.calls = island_brain.calls + 1
					island_brain.cost = island_brain.cost + (resp.cost_usd or 0)
					st.last_intent = resp.intent -- 給觀察者檢視「他在想什麼」
					core.log("action", "[island_brain] " .. st.name .. " 意圖 " .. core.write_json(resp.intent))
					island_actors.apply_intent(st, resp.intent)
				else
					core.log("warning", "[island_brain] " .. st.name .. " 回應解析失敗：" .. tostring(res.data):sub(1, 200))
				end
			end)
		end
	end
end)

core.register_chatcommand("braincost", {
	description = "目前模型呼叫次數與成本",
	func = function()
		return true, ("呼叫 %d 次，約 $%.4f"):format(island_brain.calls, island_brain.cost)
	end,
})
