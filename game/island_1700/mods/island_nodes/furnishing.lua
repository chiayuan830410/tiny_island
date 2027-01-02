-- 建築構件第三批、家具、存放、照明、木牌（SPEC §4.5「構件總表」；Minecraft 清單 J、K、L、M 類）。
-- 另開一個檔：同一段時間有別的工作在改 init.lua 的既有構件，分開放比較不會互相蓋掉。
--
-- 每個構件自己的屬性寫在定義裡，規則只認這些資料、不比名字（欄位的意思跟 init.lua 一樣，這裡多的是）：
--   groups.porous    透風：不算擋風的牆（SPEC §3.3 擋風）
--   groups.rain_open 漏雨：在頭上也遮不了雨（SPEC §3.3 遮蔽；柱子、籬笆、梯子、架子這類有縫的）
--   walkable=false   人和牲口都走得過（草蓆、床、梯子、開著的門、插著的火把）
--   collision_box    比一格高＝最多跨一格的牲口過不去（籬笆門，跟竹籬同一個做法）
--   groups.ladder    梯子：站在它那一格，跨得上去的落差多一格（island_core/move.lua）；同一個方位再放一架會往上接
--   groups.bed、_bed 睡在上面的效果：warm_c＝躺著時下臨界溫度降幾度（island_body；數字的出處見 SPEC §4.1）
--   groups.crate、_store  能放東西（island_items/crate.lua）：
--                    kg＝最多放多重（公斤；沒寫＝不限，只有開局的貨箱）、on=true＝東西是擺在「上面」不是「裡面」
--   _portable        空著的時候整個拿得起來（pick_up 拿回來的是它自己，不是拆成材料）
--   groups.lightable、_lit、_burn_s、_oil  點得著的照明：點著變成哪個方塊、點一次燒多久（模擬秒）、
--                    要不要添油（_oil＝哪些物品算燈油；沒寫＝它自己就是燃料，燒完就沒了）
--   groups.lamp      點著的照明（只有光：不取暖、不能煮東西，所以不是 fire 群組）
--   groups.sign      刻得上字的牌子（字記在那一格的 meta）

local PLANK = "island_tree_top.png^[colorize:#b98f58:130"       -- 劈開的木板：比樹幹斷面淺
local PLANK_DARK = "island_tree_top.png^[colorize:#8a6238:140"
local BAMBOO = "island_bamboo_wall.png"
local BAMBOO_PALE = "island_bamboo_wall.png^[colorize:#d9c98a:90"
local THATCH = "island_grass_dark.png^[colorize:#b89a4a:150"
local RATTAN = "island_bamboo_wall.png^[colorize:#a07a3c:150"
local CLOTH = "island_sand.png^[colorize:#d8d2c0:170"
local STONE = "island_gravel.png^[colorize:#6a6a6a:90"

-- 構件共同的設定：都是 buildpart（支撐檢查、快照的「搭起來的構件」、拆除都認這個群組）
local function part(name, def)
	def.groups.buildpart = 1
	if def.node_box then
		def.drawtype = "nodebox"
		def.paramtype = "light" -- 不是整格的東西不該把光整格擋掉
	end
	-- 名字裡已經有「:」＝照寫的名字註冊（開局的貨箱沿用舊名 island_items:crate：存檔的世界裡已經是這個名字）
	core.register_node(name:find(":", 1, true) and name or ("island_nodes:" .. name), def)
end
local function box(...)
	return { type = "fixed", fixed = { ... } }
end
local FULL = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 0.5, 0.5 } }

-- ------------------------------------------------------------------
-- 牆、梯、鷹架、門
-- ------------------------------------------------------------------
-- 木板牆：劈開的厚板用繩綁在一起（沒有鐵釘）。整格實心：擋風、在頭上遮雨
part("plank_wall", {
	description = "木板牆",
	tiles = { PLANK },
	groups = { choppy = 2 },
})
-- 竹梯：兩根竹竿當邊、橫綁幾根踏腳。人站在它那一格就多爬得上一格高；一格一架，往上接
part("ladder", {
	description = "竹梯",
	tiles = { BAMBOO_PALE },
	node_box = box({ -0.4, -0.5, 0.3, -0.3, 0.5, 0.4 }, { 0.3, -0.5, 0.3, 0.4, 0.5, 0.4 },
		{ -0.4, -0.3, 0.32, 0.4, -0.22, 0.38 }, { -0.4, 0.1, 0.32, 0.4, 0.18, 0.38 }),
	walkable = false,
	groups = { choppy = 3, porous = 1, rain_open = 1, ladder = 1 },
	_measure = "架",
})
-- 竹鷹架：四根竹竿立成架、上面鋪竹片。踩得上去、撐得住別的構件；四面是空的，不擋風也不遮雨
part("scaffold", {
	description = "竹鷹架",
	tiles = { BAMBOO_PALE },
	node_box = box({ -0.5, -0.5, -0.5, -0.38, 0.5, -0.38 }, { 0.38, -0.5, -0.5, 0.5, 0.5, -0.38 },
		{ -0.5, -0.5, 0.38, -0.38, 0.5, 0.5 }, { 0.38, -0.5, 0.38, 0.5, 0.5, 0.5 },
		{ -0.5, 0.38, -0.5, 0.5, 0.5, 0.5 }),
	collision_box = FULL, -- 頂面是整格高：人才站得上去（走路的規則只站得上整格高的東西）
	groups = { choppy = 3, porous = 1, rain_open = 1 },
	_measure = "座",
})

-- 籬笆門：跟竹籬一樣一格半高、透風；開著人和牲口都走得過（door 群組：1 關著、2 開著，island_actors.do_door）
local GATE_COLLISION = { type = "fixed", fixed = { -0.5, -0.5, -0.5, 0.5, 1.0, 0.5 } }
part("fence_gate", {
	description = "籬笆門",
	tiles = { BAMBOO_PALE },
	node_box = box({ -0.5, -0.5, -0.06, 0.5, 0.5, 0.06 }),
	collision_box = GATE_COLLISION,
	groups = { choppy = 3, porous = 1, rain_open = 1, door = 1 },
	_measure = "扇", _state_zh = "關著", _toggle = "island_nodes:fence_gate_open", _door_zh = "籬笆門",
})
part("fence_gate_open", {
	description = "籬笆門",
	tiles = { BAMBOO_PALE },
	node_box = box({ -0.5, -0.5, -0.5, -0.38, 0.5, 0.5 }), -- 門扇收在一邊
	walkable = false,
	groups = { choppy = 3, porous = 1, rain_open = 1, door = 2, not_in_creative_inventory = 1 },
	_measure = "扇", _state_zh = "開著", _toggle = "island_nodes:fence_gate", _door_zh = "籬笆門",
	_same_part = "island_nodes:fence_gate",
})
-- 木門：木板拼的門，跟竹門一樣兩格高（tall）；關著跟牆一樣
part("plank_door", {
	description = "木門",
	tiles = { PLANK_DARK },
	node_box = box({ -0.5, -0.5, -0.5, 0.5, 1.5, 0.5 }),
	groups = { choppy = 2, door = 1, tall = 1 },
	_measure = "扇", _state_zh = "關著", _toggle = "island_nodes:plank_door_open",
})
part("plank_door_open", {
	description = "木門",
	tiles = { PLANK_DARK },
	node_box = box({ -0.5, -0.5, -0.5, -0.38, 1.5, 0.5 }),
	walkable = false,
	groups = { choppy = 2, door = 2, tall = 1, not_in_creative_inventory = 1 },
	_measure = "扇", _state_zh = "開著", _toggle = "island_nodes:plank_door", _same_part = "island_nodes:plank_door",
})

-- ------------------------------------------------------------------
-- 睡的、坐的、擺東西的
-- ------------------------------------------------------------------
-- 草蓆、竹床：人走得過去、躺得上去（walkable=false，跟遺體一樣不擋路）。
-- warm_c【假設】：直接躺在地上，身體的熱會被地面帶走；墊一層草、或架高離地就少掉一些。
-- 文獻只查到「地面導熱是露宿失溫的主因之一、要墊東西隔開」這個方向，沒有可以直接換成度數的數字
part("straw_mat", {
	description = "草蓆",
	tiles = { THATCH },
	node_box = box({ -0.5, -0.5, -0.5, 0.5, -0.44, 0.5 }),
	walkable = false,
	groups = { snappy = 3, porous = 1, rain_open = 1, bed = 1 },
	_measure = "張", _portable = true,
	_bed = { warm_c = 1 },
})
part("bamboo_bed", {
	description = "竹床",
	tiles = { BAMBOO_PALE },
	node_box = box({ -0.5, -0.2, -0.5, 0.5, -0.1, 0.5 }, { -0.5, -0.5, -0.5, -0.4, -0.2, -0.4 },
		{ 0.4, -0.5, -0.5, 0.5, -0.2, -0.4 }, { -0.5, -0.5, 0.4, -0.4, -0.2, 0.5 }, { 0.4, -0.5, 0.4, 0.5, -0.2, 0.5 }),
	walkable = false,
	groups = { choppy = 3, porous = 1, rain_open = 1, bed = 1 },
	_measure = "張",
	_bed = { warm_c = 2 },
})
-- 木桌（木工檯、書案、做箭的檯子都是它）、木凳：占一格、過不去；矮矮的不擋風
part("table", {
	description = "木桌",
	tiles = { PLANK },
	node_box = box({ -0.5, 0.2, -0.5, 0.5, 0.3, 0.5 }, { -0.45, -0.5, -0.45, -0.35, 0.2, -0.35 },
		{ 0.35, -0.5, -0.45, 0.45, 0.2, -0.35 }, { -0.45, -0.5, 0.35, -0.35, 0.2, 0.45 }, { 0.35, -0.5, 0.35, 0.45, 0.2, 0.45 }),
	groups = { choppy = 2, porous = 1, rain_open = 1 },
	_measure = "張",
})
part("stool", {
	description = "木凳",
	tiles = { PLANK },
	node_box = box({ -0.3, -0.1, -0.3, 0.3, 0, 0.3 }, { -0.28, -0.5, -0.28, -0.2, -0.1, -0.2 },
		{ 0.2, -0.5, -0.28, 0.28, -0.1, -0.2 }, { -0.28, -0.5, 0.2, -0.2, -0.1, 0.28 }, { 0.2, -0.5, 0.2, 0.28, -0.1, 0.28 }),
	groups = { choppy = 2, porous = 1, rain_open = 1 },
	_measure = "張",
})
-- 旗：布綁在竹竿上。人走得過
part("flag", {
	description = "旗",
	tiles = { CLOTH },
	node_box = box({ -0.04, -0.5, -0.04, 0.04, 0.5, 0.04 }, { 0.04, 0.05, -0.02, 0.5, 0.45, 0.02 }),
	walkable = false,
	groups = { snappy = 3, porous = 1, rain_open = 1 },
	_measure = "面",
})

-- ------------------------------------------------------------------
-- 存放（SPEC §3.5.1 容器）：crate 群組＝放得進、拿得出東西；開局的貨箱也是這張表的一列，沒有自己的規則。
-- 放得下多重是【假設】（沒有文獻；取「一個人搬得動的箱子」「一個背簍」的量級）
-- ------------------------------------------------------------------
-- 開局的貨箱（SPEC §8.3）：船上帶來的大木箱，一船的貨全部裝在裡面；放得下多重沿用原本的「不限」（_store 不寫 kg）。
-- 會燒：燃料種類跟木箱一樣由 init.lua 的延燒燃料表給（木板那一列，SPEC §3.5.4）
island_nodes.CARGO_CRATE = "island_items:crate"
part(":" .. island_nodes.CARGO_CRATE, {
	description = "貨箱",
	tiles = { "island_crate.png" },
	groups = { choppy = 2, porous = 1, rain_open = 1, crate = 1 },
	_measure = "個", _portable = true,
	_store = {},
})
part("wooden_chest", {
	description = "木箱",
	tiles = { PLANK_DARK },
	node_box = box({ -0.4, -0.5, -0.3, 0.4, 0.1, 0.3 }),
	groups = { choppy = 2, porous = 1, rain_open = 1, crate = 1 },
	_measure = "口", _portable = true,
	_store = { kg = 60 },
})
part("basket", {
	description = "竹籃",
	tiles = { RATTAN },
	node_box = box({ -0.3, -0.5, -0.3, 0.3, 0, 0.3 }),
	groups = { snappy = 3, porous = 1, rain_open = 1, crate = 1 },
	_measure = "個", _portable = true,
	_store = { kg = 20 },
})
part("cloth_sack", {
	description = "布袋",
	tiles = { CLOTH },
	node_box = box({ -0.25, -0.5, -0.25, 0.25, -0.05, 0.25 }),
	groups = { snappy = 3, porous = 1, rain_open = 1, crate = 1 },
	_measure = "個", _portable = true,
	_store = { kg = 30 },
})
part("bamboo_shelf", {
	description = "竹架",
	tiles = { BAMBOO_PALE },
	node_box = box({ -0.5, -0.5, -0.3, -0.42, 0.5, -0.22 }, { 0.42, -0.5, -0.3, 0.5, 0.5, -0.22 },
		{ -0.5, -0.5, 0.22, -0.42, 0.5, 0.3 }, { 0.42, -0.5, 0.22, 0.5, 0.5, 0.3 },
		{ -0.5, -0.15, -0.3, 0.5, -0.08, 0.3 }, { -0.5, 0.3, -0.3, 0.5, 0.37, 0.3 }),
	groups = { choppy = 3, porous = 1, rain_open = 1, crate = 1 },
	_measure = "座",
	_store = { kg = 40, on = true },
})
part("cabinet", {
	description = "木櫃",
	tiles = { PLANK_DARK },
	node_box = box({ -0.5, -0.5, -0.35, 0.5, 0.5, 0.35 }),
	groups = { choppy = 2, porous = 1, rain_open = 1, crate = 1 },
	_measure = "座",
	_store = { kg = 100 },
})
-- ------------------------------------------------------------------
-- 照明：火把、油燈（SPEC §3.5.1「照明」）。亮度是方塊資料上的 light_source，
-- 越暗越好睡（§4.1）、被光照亮的東西看得見（§4.2）本來就看那一格有多亮，不必另外接。
-- 數字都是【假設】：燒多久沒有查到可用的實測（只查到燈心草蘸油脂的燈 72 公分燒 57 分鐘，
-- Gilbert White 1789，轉引自 Wikipedia "Rushlight"）；亮度取比營火（12）、灶火（10）暗
-- ------------------------------------------------------------------
island_nodes.LAMP = {
	douse_mm_h = 1,      -- 雨下到這麼大，露天的火把、油燈就熄（mm/小時；跟露天的火同一條線，SPEC §3.3）
	keep_frac = 0.05,    -- 被雨澆熄時還剩這麼多以上才算「還點得著」（比例）
}

-- 點著（pos 那一格是還沒點的火把或油燈）。還剩幾成沒燒記在那一格上（left_frac；沒記＝全新或剛添滿油）
function island_nodes.light_lamp(pos)
	local def = core.registered_nodes[core.get_node(pos).name]
	local left = core.get_meta(pos):get_float("left_frac")
	if left <= 0 then
		left = 1
	end
	core.set_node(pos, { name = def._lit })
	island_nodes.light_fire(pos, def._burn_s * left, left)
end

-- 這一盞上次沒燒完、還點得著（油燈＝燈裡還有油，不必再添）
function island_nodes.lamp_has_fuel(pos)
	return core.get_meta(pos):get_float("left_frac") > 0
end

-- 熄了（燒完、或被雨澆熄）。油燈變回沒點的燈；火把燒完就沒了，被澆熄的還剩一截、插在原地
function island_nodes.lamp_out(pos, doused)
	local def = core.registered_nodes[core.get_node(pos).name]
	local frac = core.get_meta(pos):get_float("fuel_frac")
	local left = doused and (frac > 0 and frac or 1) * island_nodes.fire_left(pos) or 0
	local back = def._unlit or (left > island_nodes.LAMP.keep_frac and def._same_part) or nil
	if not back then
		core.remove_node(pos)
		return
	end
	core.set_node(pos, { name = back })
	if left > island_nodes.LAMP.keep_frac then
		core.get_meta(pos):set_float("left_frac", left)
	end
end

local function lamp_timer(pos)
	if island_clock.now() >= core.get_meta(pos):get_float("out_at") then
		island_nodes.lamp_out(pos, false)
		return false
	end
	-- 露天淋到雨就熄；頭上有遮蔽的不受影響（跟火同一個定義，island_weather.sheltered）
	if island_weather and island_weather.rain_rate() >= island_nodes.LAMP.douse_mm_h
		and not island_weather.sheltered(pos) then
		island_nodes.lamp_out(pos, true)
		return false
	end
	return true
end

-- 火把：《番俗六考》「夜無燈，用松木片植石上然之」——一截木頭立著燒。島上沒有松，用枝柴纏乾茅草【假設】。
-- 它自己就是燃料：燒完整支沒了
local TORCH_BOX = box({ -0.05, -0.5, -0.05, 0.05, 0.25, 0.05 })
local TORCH_BURN_S = 1 * 3600 -- 一支燒多久（模擬秒）【假設】
part("torch", {
	description = "火把",
	tiles = { "island_tree.png" },
	node_box = TORCH_BOX,
	walkable = false, -- 細細一支、矮矮一盞：不擋路
	walkable = false,
	groups = { choppy = 3, porous = 1, rain_open = 1, lightable = 1 },
	_measure = "支", _portable = true,
	_lit = "island_nodes:torch_lit", _burn_s = TORCH_BURN_S,
})
part("torch_lit", {
	description = "火把",
	tiles = { "island_tree.png^[colorize:#ff7a10:150", "island_tree.png", "island_tree.png" },
	node_box = TORCH_BOX,
	walkable = false, -- 細細一支、矮矮一盞：不擋路
	walkable = false,
	light_source = 10,
	groups = { choppy = 3, porous = 1, rain_open = 1, lamp = 1, not_in_creative_inventory = 1 },
	_measure = "支", _state_zh = "燒著", _same_part = "island_nodes:torch", _burn_s = TORCH_BURN_S,
	on_timer = lamp_timer,
})
-- 油燈：淺碟盛油、一根燈芯。《諸羅縣志》「油取於麻、於菜子、於落花生」。
-- 哪些東西算燈油由 island_items 填（island_nodes.LAMP_OIL；別的工作加了獸脂、蠟，登記在那張表就接得上）
island_nodes.LAMP_OIL = {}
local LAMP_BOX = box({ -0.15, -0.5, -0.15, 0.15, -0.38, 0.15 })
local LAMP_BURN_S = 8 * 3600 -- 添一份油燒多久（模擬秒）【假設：小燈一小時約燒 10 克油】
part("oil_lamp", {
	description = "油燈",
	tiles = { STONE },
	node_box = LAMP_BOX,
	walkable = false, -- 細細一支、矮矮一盞：不擋路
	walkable = false,
	groups = { cracky = 3, porous = 1, rain_open = 1, lightable = 1 },
	_measure = "盞", _portable = true,
	_lit = "island_nodes:oil_lamp_lit", _burn_s = LAMP_BURN_S, _oil = island_nodes.LAMP_OIL,
})
part("oil_lamp_lit", {
	description = "油燈",
	tiles = { "island_gravel.png^[colorize:#ffb040:170", STONE },
	node_box = LAMP_BOX,
	walkable = false, -- 細細一支、矮矮一盞：不擋路
	walkable = false,
	light_source = 8,
	groups = { cracky = 3, porous = 1, rain_open = 1, lamp = 1, not_in_creative_inventory = 1 },
	_measure = "盞", _state_zh = "點著", _unlit = "island_nodes:oil_lamp", _same_part = "island_nodes:oil_lamp",
	_burn_s = LAMP_BURN_S,
	on_timer = lamp_timer,
})

-- ------------------------------------------------------------------
-- 火藥包、火藥桶、爆竹（SPEC §3.5.1「火藥與鳥槍」；D68）。
-- 成品是擺得上地的方塊，跟火把同一條：先 place，再 start_fire 點引信。
-- 這一版沒有引信倒數：start_fire 做完就拿掉這一格，炸或響由 island_actors 結算。
-- 貼圖還沒畫，先借竹牆、陶的顏色（TEXTURE_PENDING）
-- ------------------------------------------------------------------
local PACK_BOX = box({ -0.12, -0.5, -0.12, 0.12, -0.15, 0.12 })
local BARREL_BOX = box({ -0.22, -0.5, -0.22, 0.22, -0.05, 0.22 })
local CRACKER_BOX = box({ -0.08, -0.5, -0.08, 0.08, -0.28, 0.08 })
part("powder_pack", {
	description = "火藥包",
	tiles = { BAMBOO },
	node_box = PACK_BOX,
	walkable = false, -- 一小包，不擋路
	groups = { choppy = 3, porous = 1, rain_open = 1 },
	_measure = "包", _portable = true,
	_blast_j = 80, -- 力道（焦耳）；SPEC §3.5.1【假設：遊戲刻度】
	_fuel = "bamboo_build", -- 周圍 26 格有火焰就炸，不走燒完；寫燃料是讓火點得著這一格（SPEC §3.5.4）
})
part("powder_barrel", {
	description = "火藥桶",
	tiles = { STONE },
	node_box = BARREL_BOX,
	walkable = false,
	groups = { cracky = 3, porous = 1, rain_open = 1 },
	_measure = "桶", _portable = true,
	_blast_j = 160, -- 力道（焦耳）；SPEC §3.5.1【假設：遊戲刻度】
	_fuel = "bamboo_build", -- 陶罐本身不燒；周圍 26 格有火焰就炸，寫燃料是讓火點得著這一格（SPEC §3.5.4）
})
part("firecracker", {
	description = "爆竹",
	tiles = { BAMBOO_PALE },
	node_box = CRACKER_BOX,
	walkable = false,
	groups = { choppy = 3, porous = 1, rain_open = 1 },
	_measure = "支", _portable = true,
	_bang = true, -- 響一聲、不傷人；聽得到的距離跟槍同一條
	_fuel = "bamboo_build", -- 火碰到照竹搭的構件燒；燒完才響（SPEC §3.5.1、§3.5.4）
})

-- ------------------------------------------------------------------
-- 木牌：一塊木板立在地上，用刀刻字（SPEC §4.3 刻字）。刻的字記在那一格，走近的人看得到
-- ------------------------------------------------------------------
island_nodes.SIGN = {
	max_chars = 20,     -- 一塊木牌刻得下幾個字【假設：巴掌大的字、一塊板】
	mins_per_char = 3,  -- 刻一個字要幾模擬分鐘【假設：工時查無】
	read_m = 6,         -- 走到這麼近才看得清上面的字（公尺；跟看箱籃架櫃裡面同一個距離）
}
part("sign", {
	description = "木牌",
	tiles = { PLANK },
	node_box = box({ -0.04, -0.5, -0.04, 0.04, 0, 0.04 }, { -0.4, 0, -0.03, 0.4, 0.45, 0.03 }),
	walkable = false,
	groups = { choppy = 2, porous = 1, rain_open = 1, sign = 1 },
	_measure = "塊",
})
