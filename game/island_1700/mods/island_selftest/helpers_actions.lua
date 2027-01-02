-- 動作案例共用的小工具（cases_water／fire／production／pottery／metal／building／furnishing）：
-- 動作的欄位一律寫編號（SPEC §4.3「對象怎麼寫」，D70），案例不自己記號碼——用物品 id、方塊群組向快照查。
-- T.no 用叫法查（「水囊（滿）」）；這裡用資料查（物品 id、那一格是什麼方塊），加工要寫一長串 with 時才不必逐樣打名字。
-- 用法：local H = dofile(core.get_modpath("island_selftest") .. "/helpers_actions.lua")
local T = island_selftest.T
local Rf = island_refs
local H = {}

-- 拍一份快照，回傳這一次印出來的每一樣東西（編號 → thing）
local function seen(st)
	island_actors.snapshot(st)
	return st.refs_seen or {}
end

local function sorted(list)
	table.sort(list, function(a, b) return a.no < b.no end)
	return list
end

-- 座標的寫法：「(3, 6, 9)」
function H.at(pos)
	return Rf.xyz(pos)
end

-- 身上 itemname 那一種的每一行（沒用過的一行、用過的一件一行）
function H.held(st, itemname)
	local out = {}
	for _, t in pairs(seen(st)) do
		if t.kind == "held" and t.owner == st.id and t.name == itemname and not t.worn then
			out[#out + 1] = t
		end
	end
	return sorted(out)
end

-- 地上 itemname 那一種的每一堆（看得到的）
function H.drops(st, itemname)
	local out = {}
	for _, t in pairs(seen(st)) do
		if t.kind == "drop" and t.name == itemname then
			out[#out + 1] = t
		end
	end
	return sorted(out)
end

-- 那一格（pos）的東西的編號：「[440]」。快照沒印那一格＝案例失敗
function H.cell(st, pos)
	local p = vector.round(pos)
	for _, t in pairs(seen(st)) do
		if t.cls and t.pos and vector.equals(vector.round(t.pos), p) then
			return Rf.tag(t.no)
		end
	end
	error(("%s的快照裡沒有 %s 那一格的東西"):format(st.name, Rf.xyz(p)), 2)
end

-- 看得到的、方塊符合 spec（"group:fire" 或方塊名）的東西裡最近的一樣的編號；沒有＝nil
function H.node(st, spec)
	local group = spec:match("^group:(.+)$")
	local me = st.obj:get_pos()
	local best, bd
	for _, t in pairs(seen(st)) do
		local p = not t.name and not t.recalled and t.kind ~= "far" and t.pos
		local name = p and core.get_node(vector.round(p)).name
		if name and (group and core.get_item_group(name, group) > 0 or name == spec) then
			local d = vector.distance(me, p)
			if not bd or d < bd then
				best, bd = t, d
			end
		end
	end
	return best and Rf.tag(best.no) or nil
end

-- 走到最近的那樣東西旁邊（spec 同 H.node）並等走到；回傳走完的「剛剛」
function H.go(st, spec, timeout)
	local no = H.node(st, spec)
	if not no then
		error(("%s的快照裡沒有 %s"):format(st.name, spec), 2)
	end
	return T.intent(st, { action = "walk", target = no }, timeout or 120)
end

-- 身上物品的編號：「[12]」。好幾行（一件用過、一疊沒用過）＝第一行；沒有＝案例失敗
function H.no(st, itemname)
	local rows = H.held(st, itemname)
	if #rows == 0 then
		error(("%s身上沒有 %s"):format(st.name, itemname), 2)
	end
	return Rf.tag(rows[1].no)
end

-- 好幾樣身上物品的編號，空白隔開（with 用）：H.nos(st, "island_items:flint_steel", "island_items:branches")
function H.nos(st, ...)
	local out = {}
	for i, itemname in ipairs({ ... }) do
		out[i] = H.no(st, itemname)
	end
	return table.concat(out, " ")
end

local function in_group(name, group)
	local def = core.registered_items[name]
	return def and def.groups and (def.groups[group] or 0) > 0
end

-- 一條配方的 with 要寫的那一串：每一樣材料在身上的每一行（opt.ground＝地上那幾堆也寫）、每一件工具、場所。
--   opt.tool＝工具用哪一樣（物品 id；不給＝身上第一件符合的）；opt.skip＝{ 物品 id = true } 這幾樣材料不寫；
--   opt.extra＝另外加的編號（取火的東西、炭坑…，字串）
function H.with(st, id, opt)
	opt = opt or {}
	local recipe
	for _, r in ipairs(island_items.RECIPES) do
		recipe = recipe or (r.id == id and r)
	end
	if not recipe then
		error("沒有「" .. tostring(id) .. "」這條配方", 2)
	end
	local out = {}
	for iname in pairs(recipe.ingredients) do
		if not (opt.skip and opt.skip[iname]) then
			for _, t in ipairs(H.held(st, iname)) do
				out[#out + 1] = t
			end
			if opt.ground then
				for _, t in ipairs(H.drops(st, iname)) do
					out[#out + 1] = t
				end
			end
		end
	end
	sorted(out)
	for i, t in ipairs(out) do
		out[i] = Rf.tag(t.no)
	end
	for _, tl in ipairs(island_items.recipe_tools(recipe)) do
		for _, t in pairs(seen(st)) do
			local ok = t.kind == "held" and t.owner == st.id and t.name ~= recipe.keep_wear
				and (opt.tool and t.name == opt.tool or not opt.tool and (t.name == tl.item or tl.group and in_group(t.name, tl.group)))
			if ok then
				out[#out + 1] = Rf.tag(t.no)
				break
			end
		end
	end
	for _, spec in ipairs({ recipe.near_node or false, recipe.near_also or false }) do
		local no = spec and H.node(st, spec)
		if no then
			out[#out + 1] = no
		end
	end
	if opt.extra and opt.extra ~= "" then
		out[#out + 1] = opt.extra
	end
	return table.concat(out, " ")
end

-- 照配方 id 加工並等它做完；回傳「剛剛」。opt 同 H.with，另有 opt.at＝就地砌在哪一格（座標或位置）、opt.timeout
function H.craft(st, id, opt)
	opt = opt or {}
	local at = opt.at
	if type(at) == "table" then
		at = H.at(at)
	end
	local intent = { action = "craft", target = T.method(id), with = H.with(st, id, opt), at = at }
	island_actors.snapshot(st) -- 他照的是這一份
	return T.intent(st, intent, opt.timeout or 120)
end

return H
