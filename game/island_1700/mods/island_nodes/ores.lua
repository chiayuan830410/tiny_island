-- 礦點的方塊、噴氣孔、石頭地的挖法（SPEC §3.5.4）。資料在 ore_data.lua，這裡只照資料註冊。
-- 「能不能挖、怎麼挖、挖到什麼」寫在方塊定義的 _mine 上；island_actors 的挖掘、快照、通則都讀它，
-- 不認方塊的名字。ore 群組＝有限的礦點（挖完就沒有）；fumarole 群組＝噴氣孔。

local D = dofile(core.get_modpath("island_nodes") .. "/ore_data.lua")
island_nodes.ORES = D.ORES
island_nodes.ROCK = D.ROCK
island_nodes.FUMAROLE = D.FUMAROLE
island_nodes.PICK_TIME = D.PICK_TIME
island_nodes.PICK_ZH = D.PICK_ZH

-- 挖得到東西的方塊，照固定的順序（礦在前、石頭地最後）：每一筆就是那個方塊的 _mine
--   key 代號、node 方塊、zh 那一處的叫法、names 對象欄認的叫法、item 挖下來的物品、
--   level／mins／n／spent 見 ore_data.lua、open_only＝只有露在外面的那一格挖得到（石頭地）
island_nodes.MINABLE = {}
island_nodes.ORE_BY_ID = {}

local function minable(m)
	island_nodes.MINABLE[#island_nodes.MINABLE + 1] = m
	return m
end

for _, o in ipairs(D.ORES) do
	island_nodes.ORE_BY_ID[o.id] = o
	o.node = "island_nodes:ore_" .. o.id
	o.item = "island_items:" .. o.id
	local names = { o.site_zh, o.zh, (o.item_zh:gsub("（.*）", "")) }
	for _, a in ipairs(o.also) do
		names[#names + 1] = a
	end
	core.register_node(o.node, {
		description = o.site_zh,
		tiles = { "island_ore_" .. o.id .. ".png" },
		-- 引擎的挖掘群組只給觀察者以外的工具用；角色挖礦走 _mine
		groups = { cracky = 1, ore = 1 },
		_mine = minable({ key = o.id, node = o.node, zh = o.site_zh, names = names, item = o.item,
			level = o.level, mins = o.mins, n = o.n, spent = o.spent, ore = o }),
	})
end

-- 挖這一格要幾模擬分鐘（m＝那個方塊的 _mine；level＝手上鎬的等級，空手挖得動的不看鎬）
function island_nodes.mine_mins(m, level)
	if m.level == 0 then
		return m.mins
	end
	return m.mins * (D.PICK_TIME[level] or D.PICK_TIME[#D.PICK_TIME])
end

-- 石頭地：方塊已經在 init.lua 註冊，這裡補上挖法。
-- 要走 override_item：引擎註冊後的定義表擋掉一般的寫入（__newindex 是空函式），直接指定會靜靜地丟掉
local R = D.ROCK
local rock_names = { R.zh }
for _, a in ipairs(R.also) do
	rock_names[#rock_names + 1] = a
end
core.override_item(R.node, { _mine = minable({ key = R.id, node = R.node, zh = R.zh, names = rock_names,
	item = R.item, level = R.level, mins = R.mins, n = R.n, open_only = true, rock = R }) })

-- 噴氣孔：一格實心的岩石，頂上一個洞。挖不動（沒有 _mine）
local F = D.FUMAROLE
core.register_node(F.node, {
	description = F.zh,
	tiles = { "island_fumarole.png", "island_stone.png", "island_stone.png" },
	groups = { cracky = 1, fumarole = 1 },
})

-- 白氣（純畫面；只有附近有人或觀察者、區塊在跑的時候才冒）
core.register_abm({
	label = "噴氣孔的白氣",
	nodenames = { "group:fumarole" },
	interval = F.steam_every_s,
	chance = 1,
	action = function(pos)
		core.add_particlespawner({
			amount = 8, time = F.steam_every_s,
			minpos = vector.offset(pos, -0.2, 0.5, -0.2), maxpos = vector.offset(pos, 0.2, 0.6, 0.2),
			minvel = { x = -0.15, y = 0.8, z = -0.15 }, maxvel = { x = 0.15, y = 1.6, z = 0.15 },
			minexptime = 2, maxexptime = 4, minsize = 3, maxsize = 7,
			texture = "island_steam.png",
		})
	end,
})
