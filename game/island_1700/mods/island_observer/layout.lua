-- 觀察者面板的版面數字，和「字有沒有畫出自己那一格」的純計算檢查（SPEC §10「字不疊在一起」）。
-- 組面板的程式（init.lua）和自動測試用同一份數字。
--
-- 長度單位都是 formspec 座標單位（下面寫「格」）。引擎把一格畫成
-- max(視窗短邊 ÷ 15, 0.5555 × DPI) 像素，字則固定是 font_size（預設 16）× DPI ÷ 96 像素，
-- 不跟著格子縮放（guiFormSpecMenu.cpp getImgsize）。所以一個全形字最寬佔 16 ÷ 53.3 = 0.30 格；
-- 前提是整個視窗放得下面板（放不下時引擎把格子縮小、字不縮，字就會比這裡估的寬——
-- 那時靠「有範圍的 label」由引擎自己折行、裁掉，還是不會畫到隔壁）。
local L = {
	EM = 0.30,          -- 一個全形字的寬度（格），取最寬的情況
	LINE_H = 0.45,      -- 有範圍的 label 裡一行字的高度（格）；字高約 0.4 格，留一點空
	LABEL_STEP = 0.5,   -- 沒有範圍的 label 遇到換行，每行往下幾格（引擎寫死）
	BUTTON_PAD = 0.2,   -- 按鈕左右邊框一共吃掉多少寬度（格）
	FORM_W = 23.0,      -- 面板寬（格）。16:10 的視窗短邊 15 格時長邊約 23 格，再寬就會被引擎縮小
	FORM_H_MAX = 14.5,  -- 面板最高幾格；內容更多就在裡面捲動
	MARGIN = 0.4,       -- 面板邊緣留白（格）
	SCROLLBAR_W = 0.4,  -- 捲軸寬（格）
	COLS = 4,           -- 一排放幾欄（四艘船）；多出來的組別（島上出生、沒有船的）排到下一排
	COL_GAP = 0.2,      -- 欄跟欄中間空多少（格）
	PAD = 0.1,          -- 欄裡的字離欄邊多少（格）
	BTN_H = 0.55,       -- 名字、詳細按鈕的高度（格）
	DETAIL_W = 1.3,     -- 「詳細」按鈕的寬度（格）
	BTN_GAP = 0.1,      -- 兩個按鈕中間空多少（格）
	ROW_GAP = 0.25,     -- 人跟人、段落跟段落之間空多少（格）
	EPS = 0.001,        -- 浮點數比較的容許誤差（格）
}
L.CONTENT_W = L.FORM_W - 2 * L.MARGIN - L.SCROLLBAR_W -- 捲動區的寬（格）
L.COL_W = L.CONTENT_W / L.COLS                          -- 一欄的寬，含右邊的空隙（格）
L.TEXT_W = L.COL_W - L.COL_GAP - 2 * L.PAD              -- 欄裡一行字最多多寬（格）

-- 把 formspec 字串拆成元素：{ name, parts }，parts 已經去掉跳脫
local function elements(fs)
	local out, i = {}, 1
	while true do
		local s, e, name = fs:find("([%a_][%w_]*)%[", i)
		if not s then
			return out
		end
		local parts, cur, j = {}, {}, e + 1
		while j <= #fs do
			local c = fs:sub(j, j)
			if c == "\\" then
				cur[#cur + 1] = fs:sub(j + 1, j + 1)
				j = j + 1
			elseif c == ";" then
				parts[#parts + 1] = table.concat(cur)
				cur = {}
			elseif c == "]" then
				break
			else
				cur[#cur + 1] = c
			end
			j = j + 1
		end
		parts[#parts + 1] = table.concat(cur)
		out[#out + 1] = { name = name, parts = parts }
		i = j + 1
	end
end

local function pair(s)
	local a, b = (s or ""):match("^([^,]*),([^,]*)")
	return tonumber(a), tonumber(b)
end

local function lines_of(text)
	local out = {}
	for l in (text .. "\n"):gmatch("(.-)\n") do
		out[#out + 1] = l
	end
	return out
end

-- 檢查一份 formspec：每一段字放不放得進自己那一格、格子跟格子有沒有疊到、有沒有超出面板。
-- 回傳問題清單（字串陣列），沒問題就是空的。純計算，不看畫面。
function L.problems(fs)
	local bad = {}
	local form_w, form_h
	-- 現在畫在哪個區域裡：最外層是整個面板；進了捲動區就換成捲動區（裡面的座標從它的左上角算，
	-- 上下可以捲所以不檢查超出下緣）
	local region = { id = 0 }
	local stack, rects, next_id = {}, {}, 0
	local function short(t)
		t = t:gsub("\n", "⏎")
		return #t > 45 and (t:sub(1, 45):gsub("[\192-\255]?[\128-\191]*$", "") .. "…") or t
	end
	local function add(kind, x, y, w, h, text)
		rects[#rects + 1] = { kind = kind, x = x, y = y, w = w, h = h, text = short(text or ""), region = region.id }
		local rw, rh = region.w or form_w, not region.scroll and (region.h or form_h)
		if x < -L.EPS or (rw and x + w > rw + L.EPS) then
			bad[#bad + 1] = ("%s「%s」左右超出所在的區域（x %.2f～%.2f，區域寬 %.2f）"):format(kind, short(text or ""), x, x + w, rw or 0)
		end
		if y < -L.EPS or (rh and y + h > rh + L.EPS) then
			bad[#bad + 1] = ("%s「%s」上下超出所在的區域（y %.2f～%.2f，區域高 %.2f）"):format(kind, short(text or ""), y, y + h, rh)
		end
	end
	for _, el in ipairs(elements(fs)) do
		local p = el.parts
		if el.name == "size" then
			form_w, form_h = pair(p[1])
		elseif el.name == "scroll_container" then
			local x, y = pair(p[1])
			local w, h = pair(p[2])
			add("捲動區", x, y, w, h)
			stack[#stack + 1] = region
			next_id = next_id + 1
			region = { id = next_id, w = w, h = h, scroll = true }
		elseif el.name == "scroll_container_end" then
			region = table.remove(stack)
		elseif el.name == "label" and #p == 2 then
			-- 沒有範圍的 label：字多長畫多長，以 y 為第一行的中線
			local x, y = pair(p[1])
			local ls, w = lines_of(p[2]), 0
			for _, l in ipairs(ls) do
				w = math.max(w, island_text.width(l) * L.EM)
			end
			add("字", x, y - L.LINE_H / 2, w, (#ls - 1) * L.LABEL_STEP + L.LINE_H, p[2])
		elseif el.name == "label" and #p == 3 then
			-- 有範圍的 label：引擎會折行、裁掉超出的；這裡要求根本不必裁
			local x, y = pair(p[1])
			local w, h = pair(p[2])
			local ls = lines_of(p[3])
			for _, l in ipairs(ls) do
				if island_text.width(l) * L.EM > w + L.EPS then
					bad[#bad + 1] = ("字「%s」寬 %.2f 格，放不進 %.2f 格寬的範圍"):format(short(l), island_text.width(l) * L.EM, w)
				end
			end
			if #ls * L.LINE_H > h + L.EPS then
				bad[#bad + 1] = ("字「%s」有 %d 行，放不進 %.2f 格高的範圍"):format(short(p[3]), #ls, h)
			end
			add("字", x, y, w, h, p[3])
		elseif el.name == "button" or el.name == "button_exit" then
			local x, y = pair(p[1])
			local w, h = pair(p[2])
			if island_text.width(p[4] or "") * L.EM > w - L.BUTTON_PAD + L.EPS then
				bad[#bad + 1] = ("按鈕「%s」的字寬 %.2f 格，放不進 %.2f 格寬的按鈕"):format(short(p[4]), island_text.width(p[4]) * L.EM, w)
			end
			add("按鈕", x, y, w, h, p[4])
		elseif el.name == "scrollbar" or el.name == "textarea" then
			local x, y = pair(p[1])
			local w, h = pair(p[2])
			add(el.name == "scrollbar" and "捲軸" or "文字框", x, y, w, h)
		end
	end
	-- 同一個區域裡的格子兩兩不相疊
	for i = 1, #rects do
		for j = i + 1, #rects do
			local a, b = rects[i], rects[j]
			if a.region == b.region and a.x < b.x + b.w - L.EPS and b.x < a.x + a.w - L.EPS
				and a.y < b.y + b.h - L.EPS and b.y < a.y + a.h - L.EPS then
				bad[#bad + 1] = ("%s「%s」跟%s「%s」疊在一起"):format(a.kind, a.text, b.kind, b.text)
			end
		end
	end
	return bad
end

return L
