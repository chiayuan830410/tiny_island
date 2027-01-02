-- island_brain：心智層（SPEC D26 三層中的第三層）。
-- 只負責搬運：snapshot → HTTP → intent → apply_intent。不含任何行為規則。

local http = core.request_http_api()
if not http then
	core.log("error", "[island_brain] 拿不到 HTTP API——island_brain 必須列在 secure.http_mods")
	return
end

-- 設定值是「一次決定」的入口網址；其他入口（出發前決定、狀態）在同一台服務上
local URL = core.settings:get("island_brain_url")
	or "http://host.docker.internal:17777/decide"
local BASE = URL:gsub("/decide$", "")

local ASK_EVERY = 0.5     -- 每幾秒掃一次有誰閒著（真實秒）；越短，做完一件事到開始想下一件之間站得越短
local PROBE_EVERY = 30    -- 世界暫停後每幾秒探一次大腦服務（真實秒）
local RETRY_BAD_OUTPUT = 10 -- 模型回的格式不對，那個人幾秒後再問（真實秒：等的是大腦服務，不是世界）
local CALL_TIMEOUT = 190  -- 比服務端的 180 秒略長

island_brain = { calls = 0, cost = 0 }

-- 這個世界的代號：角色的對話用「世界代號:角色編號」當鍵（SPEC D36）。
-- 換一個新世界就是新的代號，不會接到上一個世界同編號角色的對話
local storage = core.get_mod_storage()
local WORLD_KEY = storage:get_string("world_key")
if WORLD_KEY == "" then
	WORLD_KEY = ("%d-%06d"):format(os.time(), math.random(0, 999999))
	storage:set_string("world_key", WORLD_KEY)
end

-- D21：模擬角色絕不用這些系列的模型（名單在 island_lineage，世界端只有那一份；大腦服務會再擋一次）
island_brain.model_allowed = island_lineage.model_allowed

function island_brain.enable(st, model)
	model = model or "claude-haiku-5-5"
	if not island_brain.model_allowed(model) then
		core.log("error", "[island_brain] 拒絕模型 " .. model .. "（D21）")
		return false
	end
	st.brain = model
	-- 登島那一代的血統成分＝自己的模型 100%（SPEC §4.7 血統）；島上出生的人出生時就有成分，不動它
	st.blood = st.blood or island_lineage.founder(model)
	return true
end
-- 島上出生的孩子會說話了，由世界那邊（island_actors/family.lua）叫這個接上模型
island_actors.brain_enable = island_brain.enable

local function post(path, body, cb)
	http.fetch({
		url = BASE .. path,
		method = "POST",
		timeout = CALL_TIMEOUT,
		extra_headers = { "Content-Type: application/json" },
		data = core.write_json(body),
	}, cb)
end

-- 回應分四種（SPEC §9）：成了／那個人稍後再問／整個世界暫停／被拒絕（不能重試）。
-- 400＝這個請求本身就不對（禁用的模型、缺欄位）：再問幾次都一樣，
-- 當成「稍後再問」只會每 10 秒白打一次服務、原因也被埋掉，所以另成一種、帶著原因回去
local function classify(res)
	local resp = res.data and res.data ~= "" and core.parse_json(res.data) or nil
	if res.succeeded and res.code == 200 and resp then
		return "ok", resp
	end
	if res.code == 422 then
		return "retry", resp
	end
	if res.code == 400 then
		return "refused", type(resp) == "table" and resp.error or ("大腦服務回應 400：" .. tostring(res.data):sub(1, 200))
	end
	local why = resp and resp.error or (res.code == 0 and "連不上大腦服務" or ("大腦服務回應 " .. tostring(res.code)))
	return "pause", why
end
island_brain.classify = classify

-- 出發前的決定（一族一次）。cb(plan 或 nil, 錯誤訊息)
function island_brain.prepare(model, ship, input, cb)
	post("/prepare", { name = ship, ship = ship, model = model, input = core.write_json(input) }, function(res)
		local kind, resp = classify(res)
		if kind == "ok" and resp.plan then
			island_brain.calls = island_brain.calls + 1
			island_brain.cost = island_brain.cost + (resp.cost_usd or 0)
			cb(resp.plan)
		else
			cb(nil, type(resp) == "table" and resp.error or tostring(resp))
		end
	end)
end

-- 編號對照（號 → 名字）：只隨 /decide 送給大腦服務寫進 calls.jsonl／儀表板，給人看。
-- 大腦服務不把它交給模型（brain/test_gloss.py 釘住）；這裡也不放進 input（快照）。
-- 做法編號（做#23）的名字不會變，只算一次。
local method_names
local function names_of(refs)
	if not method_names then
		method_names = {}
		for _, no in pairs(island_items.METHOD_NO) do
			local m = island_refs.method_of(no)
			if m then
				method_names["做#" .. no] = m.zh
			end
		end
	end
	local out = {}
	for k, v in pairs(method_names) do
		out[k] = v
	end
	for no, thing in pairs(refs or {}) do
		if type(no) == "number" and thing.zh then
			out[tostring(no)] = thing.zh
		end
	end
	return out
end
island_brain.names_of = names_of

-- 送給大腦服務的 /decide 請求。模型讀到的只有 input（快照）與 guide（通則）；names 是給人看的對照，
-- 大腦服務只寫進紀錄（brain/server.py describe；brain/test_gloss.py 釘住它不進模型）。
function island_brain.decide_body(st, snap, refs)
	return { name = island_actors.self_name(st), ship = st.ship, input = core.write_json(snap),
		model = st.brain, system_extra = st.brain_extra, session = WORLD_KEY .. ":" .. st.id,
		born = st.born_day and true or nil, -- 島上出生的人用另一份開場白（SPEC §11）
		guide = island_guide and island_guide.text() or nil,
		names = names_of(refs) }
end

local function ask(st)
	-- 身體暫時不在而且放不回去（SPEC §7）：這一輪不問，下一輪再試
	if not island_actors.body(st) then
		return
	end
	st.awaiting = true
	-- 站著想事情（D28：非同步等待）。thinking 標記讓別人看到的是「站著」，
	-- 不是「在忙著做事」——視覺上他本來就只是站著。
	local wake = st.wake
	-- knows_hit：這一問是挨打之後才問的（「剛剛」已經寫著），再挨打不用作廢它（fight.lua struck）
	st.act = { kind = "busy", effort = island_actors.EFFORT.think, left = 999, done_wake = nil, thinking = true, knows_hit = st.hit_fresh }
	st.hit_fresh = nil
	local snap = island_actors.snapshot(st)
	local guide_keys = st.guide_pending -- 這一份快照附了哪幾條通則；等回覆期間別處再拿快照會蓋掉，先抄下來
	local refs = st.refs_seen -- 這一份快照有哪些編號：他的決定只認這一份裡的（SPEC §4.3，D70）；同樣先抄下來
	post("/decide", island_brain.decide_body(st, snap, refs), function(res)
		st.awaiting = false
		local kind, resp = classify(res)
		if kind == "ok" or kind == "retry" then
			-- 模型收到這一份快照了（回的格式不對也算：快照已經在他的對話裡）：
			-- 記下附了哪幾條通則，接下來一陣子不重複附（SPEC §4.2「通則」欄）
			island_actors.guide_delivered(st, guide_keys)
		end
		if not island_actors.body(st) then
			-- 死了，或身體放不回去：這次的決定作廢，但不能讓他卡在「想事情」（放回去之後要能再問）
			if not st.dead then
				st.act = { kind = "idle" }
			end
			return
		end
		-- 等回覆的這段時間裡他被打了（而這一問是挨打之前問的）、或倒下了（SPEC §4.1 受傷與失血）：
		-- 這個決定是照舊的情況想的，作廢；被打的人「剛剛」已經寫著誰打了他，下一輪照新的情況重新想
		if not st.act.thinking then
			core.log("action", "[island_brain] " .. st.name .. " 想到一半被打斷，這次的決定作廢")
			return
		end
		st.act = { kind = "idle" }
		if kind == "pause" then
			-- 叫不到模型不是他的錯：世界停下來等，他醒來時面對的是同一個「剛剛」
			st.wake = wake
			island_speed.pause(resp, "brain")
			return
		end
		if kind == "refused" then
			-- 請求本身被拒（設定錯了）：一樣不是他的錯，世界停下來；但這種不會自己好，
			-- 不交給探測自動恢復，原因講明白等人改設定後下指令繼續
			st.wake = wake
			core.log("error", "[island_brain] " .. st.name .. " 的呼叫被大腦服務拒絕：" .. tostring(resp))
			island_speed.pause("大腦服務拒絕了 " .. st.name .. " 的呼叫，不會自己恢復：" .. tostring(resp), "brain_refused")
			return
		end
		if kind == "retry" or not (resp.intent and resp.intent.action) then
			core.log("warning", "[island_brain] " .. st.name .. " 這次沒有可用的回覆："
				.. tostring(res.data):sub(1, 200))
			st.act = { kind = "busy", effort = island_actors.EFFORT.wait, left = RETRY_BAD_OUTPUT, done_wake = wake, real = true, state = "stand" } -- 站著等再問
			return
		end
		island_brain.calls = island_brain.calls + 1
		island_brain.cost = island_brain.cost + (resp.cost_usd or 0)
		st.last_intent = resp.intent -- 給觀察者檢視「他在想什麼」
		-- 編號翻成名字也要照送出去的那一份（等回覆期間他又拍了新的快照，編號就對不上了），所以在這裡存
		st.last_gloss = island_refs.gloss({ refs = refs or {} }, resp.intent)
		core.log("action", "[island_brain] " .. st.name .. " 意圖 " .. core.write_json(resp.intent))
		st.refs_seen = refs -- 他照的是送出去的那一份，不是等回覆期間別處（觀察者面板）又拍的
		island_actors.apply_intent(st, resp.intent)
	end)
end

-- 今天的總量在大腦服務那邊（跨重開機累計）；定時抄一份給觀察者的面板
local TODAY_EVERY = 15
island_brain.today = nil -- { calls_today, cost_today, ok, reason }
local today_t = TODAY_EVERY
core.register_globalstep(function(dtime)
	today_t = today_t + dtime
	if today_t >= TODAY_EVERY then
		today_t = 0
		http.fetch({ url = BASE .. "/status", timeout = 10 }, function(res)
			island_brain.today = res.succeeded and res.code == 200 and core.parse_json(res.data) or nil
		end)
	end
end)

local timer, probe_t = 0, 0
core.register_globalstep(function(dtime)
	if island_speed.paused then
		-- 只有「因為叫不到模型」而停的才由這裡恢復；探到服務說可以了就接續
		probe_t = probe_t + dtime
		if probe_t >= PROBE_EVERY and island_speed.paused_by == "brain" then
			probe_t = 0
			http.fetch({ url = BASE .. "/status", timeout = 10 }, function(res)
				local resp = res.succeeded and res.code == 200 and core.parse_json(res.data)
				if resp and resp.ok and island_speed.paused_by == "brain" then
					island_speed.resume()
				end
			end)
		end
		return
	end
	timer = timer + dtime
	if timer < ASK_EVERY then
		return
	end
	timer = 0
	for _, st in pairs(island_actors.all()) do
		if st.brain and not st.dead and st.act.kind == "idle" and not st.awaiting
			and island_actors.body(st) and island_actors.sight_ready(st) then
			ask(st)
		end
	end
end)

core.register_chatcommand("braincost", {
	description = "這次開機以來的模型呼叫次數與等值金額（今天的總量看儀表板）",
	func = function()
		return true, ("呼叫 %d 次，約 $%.4f%s"):format(island_brain.calls, island_brain.cost,
			island_speed.paused and ("（世界暫停中：" .. island_speed.paused .. "）") or "")
	end,
})
