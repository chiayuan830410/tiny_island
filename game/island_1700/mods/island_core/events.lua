-- 事件紀錄（SPEC §7）：每個關鍵世界事件一行 JSON，寫進世界資料夾的 events.jsonl。
-- 只給觀眾與事後分析用，永遠不回傳給角色。

local path = core.get_worldpath() .. "/events.jsonl"
local fh

function island_core.event(kind, data)
	data = data or {}
	data.k = kind
	data.day = island_clock.day()
	data.hour = math.floor(island_clock.hour() * 10) / 10
	data.t = os.time()
	fh = fh or io.open(path, "a")
	if fh then
		fh:write(core.write_json(data), "\n")
		fh:flush()
	end
end

core.register_on_shutdown(function()
	if fh then
		fh:close()
	end
end)
