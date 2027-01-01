-- 遺體（SPEC §4.1 死後、D37）：人死在哪裡，那裡就留下一具遺體。
-- 遺體是一個節點，資料存在節點的 meta（跟貨箱一樣跟著世界存檔）；
-- 死者重開機後不在角色表裡了，所以別人看到的一切只從這份 meta 來。
-- 身上的東西照原本的做法散落在原地的地上，不裝在遺體裡。

island_remains = {}

local DAY_S = 86400 -- 一天幾模擬秒

-- 隨時間的變化（SPEC §4.1 的表；出處見附錄 D「遺體」）。from_day＝死後第幾天（模擬日）起算這一階段。
--   word     ＝叫它什麼
--   note     ＝外觀上多看得出來的一句（接在後面）
--   face     ＝看不看得出性別與大概年紀（看不出來就只分大人、孩子）
--   identify ＝認識的人第一次看到，認不認得出是誰
--   dead_looks＝看不看得出死的時候身體的樣子（很瘦、嘴唇乾裂、全身濕透）
island_remains.STAGES = {
	{ id = "fresh", zh = "新鮮", from_day = 0, word = "遺體", face = true, identify = true, dead_looks = true },
	{ id = "decay", zh = "腐爛", from_day = 2, word = "遺體", note = "已經腐爛", identify = true,
		stranger_note = "面目認不出來", tint = "#4b5a3c:150" },
	{ id = "bones", zh = "白骨", from_day = 40, word = "骨骸", tint = "#e9e3d0:255" },
}
local CHILD_BELOW = 15     -- 幾歲以下的體型看得出是孩子（歲）【假設】
local AGE_ROUND = 10       -- 陌生人的年紀只看得出大概：四捨五入到幾歲（歲；SPEC §4.2 生人無名「年約三十」）
local SEARCH_R = 2         -- 腳下那一格放不下時，往旁邊找幾格（格）
local FALL_MAX = 64        -- 遺體最多往下沉／掉幾格（格）
local REFRESH_S = 30       -- 每隔幾秒檢查外觀要不要換階段（真實秒）
local SKINS = { "blue", "orange", "green", "purple" }

-- 不認識的人看一眼看得出的：性別與大概年紀（SPEC §4.2 生人無名「一個陌生男人，年約三十」）。
-- 活人與遺體共用這一份，講法才會一致。回傳：是什麼樣的人（「男人」「女孩」；不知道性別＝「大人」「孩子」）、
-- 年紀那句（孩子不講歲數；不知道年紀＝nil）
function island_actors.looks_of(sex, age)
	local child = age and age < CHILD_BELOW
	if sex then
		return sex .. (child and "孩" or "人"),
			(age and not child) and ("年約 " .. math.floor(age / AGE_ROUND + 0.5) * AGE_ROUND .. " 歲") or nil
	end
	if age then
		return child and "孩子" or "大人", nil
	end
	return nil, nil
end

-- 死後過了 days 天是哪個階段
function island_remains.stage_at(days)
	local stage = island_remains.STAGES[1]
	for _, s in ipairs(island_remains.STAGES) do
		if days >= s.from_day then
			stage = s
		end
	end
	return stage
end

local function stage_now(rec)
	return island_remains.stage_at((island_clock.now() - rec.t) / DAY_S)
end

-- 別人看到的叫法與外觀（純文字；方位距離由感知那邊加）。
--   known＝看的人怎麼稱呼死者（不認識＝nil）
--   identified＝看的人之前已經認出這具遺體是誰
-- 回傳：叫法、外觀補充（可能 nil）、這次認不認得出是誰
function island_remains.describe(rec, stage, known, identified)
	local recognized = known ~= nil and (identified or stage.identify) or false
	local notes = {}
	local name
	if recognized then
		name = known .. "的" .. stage.word
	else
		-- 臉看不出來的階段：只分大人、孩子（不給性別）
		local who, age_note = island_actors.looks_of(stage.face and rec.sex or nil, rec.age)
		if stage.face then
			notes[1] = age_note
		end
		name = "一具" .. (who and (who .. "的") or "") .. stage.word
	end
	if stage.note then
		notes[#notes + 1] = stage.note
	end
	if stage.stranger_note and not recognized then
		notes[#notes + 1] = stage.stranger_note
	end
	if stage.dead_looks and rec.looks then
		notes[#notes + 1] = rec.looks
	end
	return name, #notes > 0 and table.concat(notes, "，") or nil, recognized
end

-- ------------------------------------------------------------------
-- 節點：一個階段一種外觀（新鮮、腐爛的分四艘船的衣服顏色）
-- ------------------------------------------------------------------
local function node_name(stage, skin)
	return "island_actors:remains_" .. stage.id .. (stage.id ~= "bones" and ("_" .. skin) or "")
end

local function read(pos)
	local def = core.registered_nodes[core.get_node(pos).name]
	if not (def and def.groups and def.groups.remains) then
		return nil
	end
	return core.deserialize(core.get_meta(pos):get_string("remains"))
end
island_remains.read = read

-- 觀察者看的資訊（角色看不到，SPEC §10）
-- 日數照 SPEC §5：登島當天＝第 0 天（跟全島面板、/weather 同一套）
local function observer_lines(rec)
	local ship = rec.ship and island_actors.ship_label(rec.ship)
	local days = (island_clock.now() - rec.t) / DAY_S
	return {
		("%s #%d 的遺體%s"):format(rec.name, rec.id, ship and ("（" .. ship .. "）") or ""),
		(rec.sex and (rec.sex .. "，") or "") .. (rec.age and (rec.age .. " 歲") or "年紀不詳"),
		("死於登島後第 %d 天 %02d 時（%.1f 天前）"):format(
			math.floor(rec.t / DAY_S), math.floor(rec.t % DAY_S / 3600), days),
		"死因：" .. rec.cause,
		"現在的樣子：" .. stage_now(rec).zh,
	}
end

island_remains.observer_lines = observer_lines -- 自動測試核對日數用

local function show(pos, _, clicker)
	local rec = read(pos)
	if not (rec and clicker and clicker:is_player()) then
		return
	end
	local rows = {}
	for i, line in ipairs(observer_lines(rec)) do
		rows[i] = core.formspec_escape(line)
	end
	core.show_formspec(clicker:get_player_name(), "island_remains:view",
		"formspec_version[6]size[9,4.2]textlist[0.4,0.4;8.2,3.4;info;" .. table.concat(rows, ",") .. ";0;false]")
end

for _, stage in ipairs(island_remains.STAGES) do
	for _, skin in ipairs(stage.id == "bones" and { SKINS[1] } or SKINS) do
		core.register_node(node_name(stage, skin), {
			description = stage.word,
			drawtype = "mesh",
			mesh = "island_remains.obj", -- 方塊人躺平（island_person.obj 轉 90 度）
			tiles = { "island_person_" .. skin .. ".png" .. (stage.tint and ("^[colorize:" .. stage.tint) or "") },
			paramtype = "light",
			sunlight_propagates = true,
			walkable = false, -- 人跨得過去，不擋路
			buildable_to = false,
			diggable = false,
			floodable = false,
			on_blast = function() end,
			selection_box = { type = "fixed", fixed = { -0.45, -0.5, -0.9, 0.45, 0.0, 0.9 } },
			groups = { remains = 1 },
			on_rightclick = show,
		})
	end
end

-- 外觀跟上現在的階段（階段本身永遠由死亡時刻算，不看節點是哪一種）
local function refresh(pos)
	local rec = read(pos)
	if not rec then
		return
	end
	local want = node_name(stage_now(rec), rec.skin)
	local node = core.get_node(pos)
	if node.name ~= want then
		core.swap_node(pos, { name = want, param2 = node.param2 })
	end
	-- 觀察者把準星對著遺體看得到是誰（角色看不到這行）
	local lines = observer_lines(rec)
	core.get_meta(pos):set_string("infotext", lines[1] .. "｜" .. lines[4] .. "｜" .. lines[5])
end
core.register_abm({
	label = "遺體隨時間變化",
	nodenames = { "group:remains" },
	interval = REFRESH_S,
	chance = 1,
	action = refresh,
})

-- ------------------------------------------------------------------
-- 放下遺體
-- ------------------------------------------------------------------
local function liquid(p)
	local def = core.registered_nodes[core.get_node(p).name]
	return def and def.liquidtype and def.liquidtype ~= "none" or false
end
local function free(p)
	return core.get_node(p).name == "air" or liquid(p)
end

-- 遺體落在哪一格：腳下那一格；被東西佔著就找旁邊最近的空位。
-- 底下是空的或是水就往下（掉到地上、沉到水底）
local function resting_place(pos)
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

-- st 死在 pos，死因 cause（內部字串，只給觀察者）。回傳遺體的位置
function island_remains.place(pos, st, cause)
	local at = resting_place(pos)
	if not at then
		core.log("error", "[island_actors] " .. st.name .. " 的遺體找不到地方放")
		return nil
	end
	local rec = {
		id = st.id, name = st.name, sex = st.sex, ship = st.ship, skin = st.skin or SKINS[1],
		age = st.age and (st.age + island_clock.years_since_landing()) or nil,
		cause = cause, t = island_clock.now(),
		looks = st.body and island_body.looks(st.body, true) or nil,
	}
	core.set_node(at, { name = node_name(island_remains.STAGES[1], rec.skin) })
	core.get_meta(at):set_string("remains", core.serialize(rec))
	refresh(at)
	return at
end

-- 水面下的遺體從外面看不到（上面那一格還是水）
function island_remains.under_water(pos)
	return liquid(vector.offset(pos, 0, 1, 0))
end

-- pos 周圍 r 公尺內的遺體：{ { pos=, rec=, stage= }, ... }
function island_remains.near(pos, r)
	local out = {}
	for _, p in ipairs(core.find_nodes_in_area(
		vector.offset(pos, -r, -24, -r), vector.offset(pos, r, 24, r), { "group:remains" })) do
		local rec = read(p)
		if rec then
			out[#out + 1] = { pos = p, rec = rec, stage = stage_now(rec) }
		end
	end
	return out
end
