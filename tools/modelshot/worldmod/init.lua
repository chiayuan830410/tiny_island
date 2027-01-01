-- 只給 tools/modelshot.sh 用：把 island_animals 登記的每個模型排在半空中，一個場景一個場景給客戶端拍。
-- 模型清單直接讀物種表，新增物種或模型不用改這裡。
local PER_ROW = 4        -- 一排幾個模型（每個模型放兩隻：側面、斜角）
local ROWS = 2           -- 一個場景幾排
local GAP_PER_LEN = 1.15 -- 兩隻之間的間隔＝場景裡最長的模型的幾倍
local MIN_GAP = 0.3      -- 間隔下限（公尺）
local DIST_PER_GAP = 3.4 -- 鏡頭離多遠＝間隔的幾倍
local SETTLE_S = 5       -- 擺好之後等幾秒再叫外面拍（等客戶端把模型畫出來）
local START_S = 10       -- 進場後等幾秒才擺第一個場景（等那一帶的區塊啟用，不然放不上去）
local BASE = { x = 0, y = 300, z = 0 } -- 半空中，背景只有天
local EYE = 1.6

core.register_entity("zz_modelshot:show", {
	initial_properties = { visual = "mesh", mesh = "island_deer_doe.obj", textures = { "island_deer_doe.png" },
		physical = false, static_save = false, pointable = false },
	on_activate = function(self, model)
		self.object:set_properties({ mesh = "island_" .. model .. ".obj", textures = { "island_" .. model .. ".png" } })
	end,
})

-- 所有模型，長的排前面；每 PER_ROW × ROWS 個一個場景
local function scenes()
	local list = {}
	for sp in pairs(island_animals.SPECIES) do
		for _, model in ipairs(island_animals.models_of(sp)) do
			list[#list + 1] = model
		end
	end
	local size = island_animals.MODEL_SIZES
	table.sort(list, function(a, b)
		if size[a].length ~= size[b].length then
			return size[a].length > size[b].length
		end
		return a < b
	end)
	local out = {}
	for i = 1, #list, PER_ROW * ROWS do
		local sc = { models = {}, len = 0 }
		for k = i, math.min(#list, i + PER_ROW * ROWS - 1) do
			sc.models[#sc.models + 1] = list[k]
			sc.len = math.max(sc.len, size[list[k]].length, size[list[k]].width)
		end
		out[#out + 1] = sc
	end
	return out
end

local world = core.get_worldpath()
local function touch(name)
	local f = io.open(world .. "/" .. name, "w")
	f:write("1")
	f:close()
end
local function exists(name)
	local f = io.open(world .. "/" .. name, "r")
	if f then
		f:close()
	end
	return f ~= nil
end

local shown = {}
local function place(sc)
	for _, o in ipairs(shown) do
		o:remove()
	end
	shown = {}
	local gap = math.max(MIN_GAP, sc.len * GAP_PER_LEN)
	local dist = gap * DIST_PER_GAP
	for i, model in ipairs(sc.models) do
		local row, col = math.floor((i - 1) / PER_ROW), (i - 1) % PER_ROW
		local y = BASE.y + EYE + (row == 0 and 0.04 or -0.27) * dist
		for k = 0, 1 do
			local x = ((col * 2 + k) - (PER_ROW * 2 - 1) / 2) * gap
			local o = core.add_entity({ x = BASE.x + x, y = y, z = BASE.z + dist }, "zz_modelshot:show", model)
			if not o then
				return false -- 區塊還沒啟用：等一下整個場景重擺
			end
			-- 側面（頭朝畫面右邊）與斜角
			o:set_yaw(k == 0 and -math.pi / 2 or -math.pi * 0.8)
			if k == 0 then
				o:set_properties({ nametag = model, nametag_color = "#ffffff" })
			end
			shown[#shown + 1] = o
		end
	end
	return true
end

core.register_on_joinplayer(function(player)
	player:set_physics_override({ gravity = 0, speed = 0, jump = 0 })
	player:hud_set_flags({ hotbar = false, crosshair = false, healthbar = false, wielditem = false,
		minimap = false, chat = false, basic_debug = false })
	local list, at, state, t = scenes(), 0, "start", 0
	core.register_globalstep(function(dt)
		player:set_pos(BASE)
		player:set_look_horizontal(0)
		player:set_look_vertical(0.12)
		t = t + dt
		if state == "start" and t >= START_S then
			state = "next"
		elseif state == "next" then
			if at + 1 > #list then
				touch("modelshot_done")
				state = "done"
				return
			end
			if place(list[at + 1]) then
				at, state, t = at + 1, "settle", 0
			end
		elseif state == "settle" and t >= SETTLE_S then
			touch(("modelshot_ready_%02d"):format(at))
			state = "wait"
		elseif state == "wait" and exists(("modelshot_ack_%02d"):format(at)) then
			state = "next"
		end
	end)
end)
