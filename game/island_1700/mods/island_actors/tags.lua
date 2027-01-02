-- 頭上的名牌和說的話不疊在一起（SPEC §10「字不疊在一起」）。
-- 名牌是引擎畫的：整塊字以頭頂那一點為中心，字多長畫多長，不折行，也不管旁邊有沒有別人的名牌
-- （camera.cpp drawNametags）。伺服器能動的只有名牌的字，所以：
-- 一、說的話先折成短行，整塊留在說話的人頭上，不橫過半個畫面；
-- 二、站得近的人，後面的名牌在字尾補空行——整塊以頭頂為中心，尾巴補幾行，字就往上抬半數行，
--     一個疊一個排上去。補了空行的名牌不畫底色（底色會連空行一起塗，蓋住下面那個人的字）。
-- 只看世界裡的距離，不看觀察者從哪個角度看：一前一後隔很遠、從畫面上看剛好重疊的，這裡避不開。
local BUBBLE_EM = 18     -- 頭上的話一行最多幾個全形字寬
local STACK_R = 3        -- 相距幾公尺以內的名牌要上下錯開
local STACK_SEC = 0.5    -- 多久重排一次（真實秒）
local BG = "#00000066"   -- 名牌底色（沒補空行的）
local NO_BG = "#00000000" -- 補了空行的：不畫底色

-- 名牌上說的話：名字一行，話折成幾行
function island_actors.bubble_text(st, text)
	return island_actors.label(st) .. "\n" .. table.concat(island_text.wrap("「" .. text .. "」", BUBBLE_EM), "\n")
end

-- 每個名牌字尾要補幾行空行。list＝{ { id=, pos=, lines= } }（lines＝名牌本身幾行）；回傳 id → 行數。
-- 編號小的在下面。要整塊高過附近每一個已經排好的：自己的行數＋那些人裡「行數＋已補的行數」最大的
function island_actors.tag_pads(list)
	table.sort(list, function(a, b) return a.id < b.id end)
	local pads = {}
	for k, me in ipairs(list) do
		local under = 0
		for j = 1, k - 1 do
			local o = list[j]
			if vector.distance(me.pos, o.pos) <= STACK_R then
				under = math.max(under, o.lines + pads[o.id])
			end
		end
		pads[me.id] = under > 0 and (me.lines + under) or 0
	end
	return pads
end

local function count_lines(s)
	return select(2, s:gsub("\n", "")) + 1
end

local function restack()
	local list, by = {}, {}
	for _, st in pairs(island_actors.all()) do
		local pos = not st.dead and st.obj and st.obj:get_pos()
		if pos then
			-- 名牌的字各處直接設（睡著、倒地、說話），這裡只管字尾的空行：讀現在的字、去掉空行當成本來的字
			local tag = st.obj:get_properties().nametag or ""
			local base = tag:gsub("\n+$", "")
			if base ~= "" then
				list[#list + 1] = { id = st.id, pos = pos, lines = count_lines(base) }
				by[st.id] = { st = st, tag = tag, base = base }
			end
		end
	end
	for id, pad in pairs(island_actors.tag_pads(list)) do
		local e = by[id]
		local want = e.base .. ("\n"):rep(pad)
		-- 底色記在實體上：身體被引擎收走再接回來的是新實體，底色回到預設
		local ent = e.st.obj:get_luaentity()
		local no_bg = pad > 0
		if want ~= e.tag or (ent and (ent._tag_no_bg or false) ~= no_bg) then
			e.st.obj:set_properties({ nametag = want, nametag_bgcolor = no_bg and NO_BG or BG })
			if ent then
				ent._tag_no_bg = no_bg
			end
		end
	end
end
island_actors.restack_tags = restack -- 自動測試用：不等下一輪

local t = 0
core.register_globalstep(function(dtime)
	t = t + dtime
	if t >= STACK_SEC then
		t = 0
		restack()
	end
end)
