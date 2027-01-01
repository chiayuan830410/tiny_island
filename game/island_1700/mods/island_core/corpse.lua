-- 死掉的身體留在世界上（SPEC §4.1 死後、§3.6 屍體）：人的遺體（island_actors/remains.lua）
-- 和動物的屍體（island_animals/carcass.lua）共用這一份——同一個時鐘、同一組腐敗天數、
-- 同一套「落在哪一格」「存在節點的 meta 裡」「畫面跟著階段換」的做法。
-- 資料存在節點的 meta（跟貨箱一樣跟著世界存檔），鍵名＝那一類節點的群組名（"remains"／"carcass"）。

island_corpse = {}

island_corpse.DAY_S = 86400 -- 一天幾模擬秒

-- 腐敗的時間線（死後第幾個模擬日起；兩種身體共用）。
-- 出處：夏威夷歐胡島露天豬屍實驗（Russo 2005，SPEC 附錄 D「遺體」）——
-- 新鮮 2 天、腫脹 3 天、腐敗 5 天、腐敗後期 30 天，之後進入白骨期。
island_corpse.DECAY_FROM_DAY = 2  -- 開始腐爛（腫脹期起）
island_corpse.BONES_FROM_DAY = 40 -- 只剩骨頭
-- 畫面上的樣子：整個染色（階段資料的 tint 用這兩個）
island_corpse.TINT = { decay = "#4b5a3c:150", bones = "#e9e3d0:255" }

local SEARCH_R = 2    -- 腳下那一格放不下時，往旁邊找幾格（格）
local FALL_MAX = 64   -- 最多往下沉／掉幾格（格）
local REFRESH_S = 30  -- 每隔幾秒檢查外觀要不要換階段（真實秒）
local NEAR_DY = 24    -- 找附近的屍體時，上下看多遠（格）

-- stages＝由早到晚排的階段表，每一列有 from_day（死後第幾天起）。過了 days 天是哪個階段
function island_corpse.stage_at(stages, days)
	local stage = stages[1]
	for _, s in ipairs(stages) do
		if days >= s.from_day then
			stage = s
		end
	end
	return stage
end

-- rec.t＝死的那一刻（世界時鐘的秒）
function island_corpse.days_dead(rec)
	return (island_clock.now() - rec.t) / island_corpse.DAY_S
end

function island_corpse.stage_of(stages, rec)
	return island_corpse.stage_at(stages, island_corpse.days_dead(rec))
end

local function liquid(p)
	local def = core.registered_nodes[core.get_node(p).name]
	return def and def.liquidtype and def.liquidtype ~= "none" or false
end
local function free(p)
	return core.get_node(p).name == "air" or liquid(p)
end

-- 身體落在哪一格：腳下那一格；被東西佔著就找旁邊最近的空位。
-- 底下是空的或是水就往下（掉到地上、沉到水底）。找不到＝nil
function island_corpse.resting_place(pos)
	local foot = vector.round(vector.offset(pos, 0, 0.5, 0))
	local at = free(foot) and foot or nil
	for r = 1, SEARCH_R do
		for dy = 0, r do
			for dx = -r, r do
				for dz = -r, r do
					local p = vector.offset(foot, dx, dy, dz)
					if not at and free(p) then
						at = p
					end
				end
			end
		end
	end
	if not at then
		return nil
	end
	for _ = 1, FALL_MAX do
		local below = vector.offset(at, 0, -1, 0)
		if not free(below) then
			break
		end
		at = below
	end
	return at
end

-- 水面下的從外面看不到（上面那一格還是水）
function island_corpse.under_water(pos)
	return liquid(vector.offset(pos, 0, 1, 0))
end

-- pos 那一格是不是 group 這一類的身體；是＝回傳它的資料
function island_corpse.read(pos, group)
	local def = core.registered_nodes[core.get_node(pos).name]
	if not (def and def.groups and (def.groups[group] or 0) > 0) then
		return nil
	end
	return core.deserialize(core.get_meta(pos):get_string(group))
end

function island_corpse.write(pos, group, rec)
	core.get_meta(pos):set_string(group, core.serialize(rec))
end

-- pos 周圍 r 公尺內 group 這一類的身體：{ { pos=, rec=, stage= }, ... }
function island_corpse.near(pos, r, group, stages)
	local out = {}
	for _, p in ipairs(core.find_nodes_in_area(
		vector.offset(pos, -r, -NEAR_DY, -r), vector.offset(pos, r, NEAR_DY, r), { "group:" .. group })) do
		local rec = island_corpse.read(p, group)
		if rec then
			out[#out + 1] = { pos = p, rec = rec, stage = island_corpse.stage_of(stages, rec) }
		end
	end
	return out
end

-- 外觀跟上現在的階段：階段永遠由死亡時刻算，節點是哪一種只是畫面。
-- refresh(pos)＝把那一格換成現在該有的樣子
function island_corpse.keep_looks(group, label, refresh)
	core.register_abm({
		label = label,
		nodenames = { "group:" .. group },
		interval = REFRESH_S,
		chance = 1,
		action = refresh,
	})
end

-- 觀察者按右鍵看的視窗（角色看不到，SPEC §10）
function island_corpse.show(clicker, formname, lines)
	if not (clicker and clicker:is_player()) then
		return
	end
	local rows = {}
	for i, line in ipairs(lines) do
		rows[i] = core.formspec_escape(line)
	end
	core.show_formspec(clicker:get_player_name(), formname,
		"formspec_version[6]size[9,4.2]textlist[0.4,0.4;8.2,3.4;info;" .. table.concat(rows, ",") .. ";0;false]")
end
