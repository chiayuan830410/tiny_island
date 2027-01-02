-- 給人看的字要排多寬、在哪裡換行（SPEC §10「字不疊在一起」）。
-- 引擎的 label、名牌都不會自己換行，字多長就畫多長；觀察者面板、頭上的話都靠這一份先折好，
-- 不各寫一次。寬度是估的（伺服器拿不到玩家那邊的字型），所以每個數字都往寬的那邊估。
island_text = {}

-- 一個字佔幾個「全形字寬」（em）。英數在比例字型裡大約半個全形字，估寬一點
local EM = {
	wide = 1.0,  -- 中文字、全形標點、其他非 ASCII
	ascii = 0.6, -- 英文字母、數字、半形標點
	space = 0.35, -- 半形空白
}

-- 折行時優先斷在這些字的後面（一句話的自然停頓）
local BREAK_AFTER = {}
for _, c in ipairs({ "、", "，", "。", "；", "！", "？", "｜", "」", "）" }) do
	BREAK_AFTER[c] = true
end
-- 沒有停頓可斷才斷在空白（「山豬 6 隻」斷在空白會把一個項目拆成兩行）
local BREAK_AT_SPACE = { [" "] = true, ["　"] = true }
-- 這些字不放在一行的開頭（標點掉到下一行開頭很難讀）
local NOT_FIRST = {}
for _, c in ipairs({ "、", "，", "。", "；", "！", "？", "」", "）", "：" }) do
	NOT_FIRST[c] = true
end
-- 自然停頓要落在這一行的後半才用；太前面就寧可塞滿（不然一行只剩兩三個字）
local BREAK_MIN_FILL = 0.5

local function chars(s)
	local out = {}
	for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		out[#out + 1] = c
	end
	return out
end

local function char_em(c)
	if #c > 1 then
		return EM.wide
	end
	return c == " " and EM.space or EM.ascii
end

-- 一行字的估計寬度（em）。不處理換行：要算多行就先拆開
function island_text.width(s)
	local w = 0
	for _, c in ipairs(chars(s)) do
		w = w + char_em(c)
	end
	return w
end

-- 把字折成每行不超過 max_em 的幾行（回傳陣列）。原本就有的換行照留。
function island_text.wrap(s, max_em)
	local lines = {}
	for para in (s .. "\n"):gmatch("(.-)\n") do
		local cs = chars(para)
		local from = 1
		repeat
			local w, cut, cut_space, stop = 0, nil, nil, nil
			for i = from, #cs do
				local cw = char_em(cs[i])
				if w + cw > max_em and i > from then
					stop = i - 1
					break
				end
				w = w + cw
				if w >= max_em * BREAK_MIN_FILL then
					if BREAK_AFTER[cs[i]] then
						cut = i
					elseif BREAK_AT_SPACE[cs[i]] then
						cut_space = i
					end
				end
			end
			local last = #cs
			if stop then
				last = cut or cut_space or stop
				-- 下一行的頭不放標點：把前一個字一起帶下去
				if NOT_FIRST[cs[last + 1] or ""] and last > from then
					last = last - 1
				end
			end
			-- 折出來的行，行尾、下一行的行頭都不留空白
			local to = last
			while stop and to > from and BREAK_AT_SPACE[cs[to]] do
				to = to - 1
			end
			lines[#lines + 1] = table.concat(cs, "", from, to)
			from = last + 1
			while stop and BREAK_AT_SPACE[cs[from] or ""] do
				from = from + 1
			end
		until from > #cs
	end
	return lines
end
