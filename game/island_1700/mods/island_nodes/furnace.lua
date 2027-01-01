-- 煉爐、鍛爐、石砧（SPEC §4.6.1）。這裡只有「世界上有這幾種方塊」和它們的屬性；
-- 爐子燒到哪了、停風多久、開爐得到什麼，規則在 island_actors/smelt.lua、數字在 island_items/metal.lua。
-- 爐子的狀態記在方塊自己身上（meta），跟著世界存檔；沒有人在附近、區塊沒在跑的時候不用倒數，
-- 有人看、有人鼓風、有人開爐的那一刻才照世界時鐘補算（跟田、牆的耐雨同一個做法）。
--
-- 屬性（跟 init.lua 的構件同一套，另外多三個）：
--   _furnace   這是哪一種爐（"bloomery" 煉爐／"forge" 鍛爐）
--   _state_fn  現在的樣子要看方塊身上記的東西才知道（泥乾了沒、有沒有人在鼓風）：快照問這個函式
--   _fire_out  火熄的時候（燒完、被雨澆熄）自己處理，不照營火那一套留殘柴
-- 三個函式都由 island_actors 之後掛上（island_nodes.furnace_hooks）：這個 mod 不認得物品與人

island_nodes.furnace_hooks = {}
local function hook(name)
	return function(...)
		local fn = island_nodes.furnace_hooks[name]
		if fn then
			return fn(...)
		end
	end
end

local BLOOMERY_BOX = { type = "fixed", fixed = { -0.3, -0.5, -0.3, 0.3, 0.3, 0.3 } } -- 內徑約 30 cm、高約 70 cm 的小豎爐
local BLOOMERY_TILE = "island_dirt.png^[colorize:#8a5a3a:120"
local function bloomery(name, def)
	def.description = "煉爐"
	def.drawtype = "nodebox"
	def.node_box = BLOOMERY_BOX
	def.paramtype = "light"
	def._measure = "座"
	def._furnace = "bloomery"
	def._state_fn = hook("state")
	def._fire_out = hook("fire_out")
	if name ~= "bloomery" then
		def._same_part = "island_nodes:bloomery"
		def.groups.not_in_creative_inventory = 1
	end
	core.register_node("island_nodes:" .. name, def)
end
-- 砌好的煉爐：泥乾了沒有看它身上記的砌好時刻
bloomery("bloomery", {
	tiles = { BLOOMERY_TILE },
	groups = { crumbly = 2, buildpart = 1, porous = 1 },
	-- 砌好的時刻。點著、熄了換方塊的時候這個函式也會跑，但換完會把原本記的東西蓋回去（smelt.lua 的 become）
	on_construct = function(pos)
		core.get_meta(pos):set_float("built_at", island_clock.now())
	end,
})
-- 燒著的煉爐：是火（遠處看得到火光與煙、露天被雨澆熄）
bloomery("bloomery_lit", {
	tiles = { "island_dirt.png^[colorize:#ff6a00:170", BLOOMERY_TILE },
	light_source = 11,
	groups = { crumbly = 2, buildpart = 1, porous = 1, fire = 1 },
	on_timer = hook("timer"),
})
-- 火熄了、還沒開的煉爐：裡面是鐵還是渣，敲開才知道
bloomery("bloomery_cold", {
	tiles = { "island_dirt.png^[colorize:#3a2a20:150", BLOOMERY_TILE },
	groups = { crumbly = 2, buildpart = 1, porous = 1 },
})

-- 鍛爐：石塊圍起來的淺爐床，側面進風。不擋風
local FORGE_BOX = { type = "fixed", fixed = { -0.45, -0.5, -0.45, 0.45, -0.05, 0.45 } }
local FORGE_TILE = "island_gravel.png^[colorize:#4a4a4a:120"
core.register_node("island_nodes:forge", {
	description = "鍛爐",
	tiles = { FORGE_TILE },
	drawtype = "nodebox",
	node_box = FORGE_BOX,
	paramtype = "light",
	groups = { cracky = 3, buildpart = 1, porous = 1 },
	_measure = "座", _furnace = "forge",
})
core.register_node("island_nodes:forge_lit", {
	description = "鍛爐",
	tiles = { "island_gravel.png^[colorize:#ff6a00:170", FORGE_TILE },
	drawtype = "nodebox",
	node_box = FORGE_BOX,
	paramtype = "light",
	light_source = 10,
	groups = { cracky = 3, buildpart = 1, porous = 1, fire = 1, not_in_creative_inventory = 1 },
	_measure = "座", _furnace = "forge", _state_zh = "燒著炭火", _same_part = "island_nodes:forge",
	_fire_out = hook("fire_out"),
	on_timer = hook("timer"),
})

-- 石砧：一塊埋穩在地上的大石頭，鍛打時墊在底下
core.register_node("island_nodes:stone_anvil", {
	description = "石砧",
	tiles = { "island_stone.png^[colorize:#505050:60" },
	drawtype = "nodebox",
	node_box = { type = "fixed", fixed = { -0.35, -0.5, -0.3, 0.35, -0.05, 0.3 } },
	paramtype = "light",
	groups = { cracky = 1, buildpart = 1, porous = 1, anvil = 1 },
	_measure = "塊",
})
