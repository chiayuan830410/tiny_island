-- 生育與成長裡「人和牲口都一樣」的那幾步（SPEC §3.6、§4.7）：共用一份，不各寫一次。
-- 全部是固定種子的亂數與查表：同一個（編號、哪一天）永遠得到同一個答案，跟呼叫順序、存讀檔無關。

island_repro = {}

-- 每個個體每天一個 0..1 的數（salt＝問的是哪一件事）。同一天問幾次都是同一個數
function island_repro.daily(id, day, salt)
	return island_clock.rand(id * 1000 + day, salt)
end

-- 今天這件機率 p 的事有沒有發生
function island_repro.chance(id, day, salt, p)
	return island_repro.daily(id, day, salt) < p
end

-- 新生的是不是母的／女的（female_frac＝母的佔幾成）
function island_repro.is_female(id, salt, female_frac)
	return island_clock.rand(id, salt) < female_frac
end

-- 一段時間裡合計機率 total 的事，攤成每天各自擲一次，每天的機率是多少
function island_repro.per_day(total, days)
	return 1 - (1 - total) ^ (1 / days)
end

-- 查表內插：points＝{ {x, y}, ... }（x 由小到大），中間線性內插，兩端取頭尾的值
function island_repro.curve(points, x)
	local px, py = points[1][1], points[1][2]
	if x <= px then
		return py
	end
	for i = 2, #points do
		local qx, qy = points[i][1], points[i][2]
		if x <= qx then
			return py + (qy - py) * (x - px) / (qx - px)
		end
		px, py = qx, qy
	end
	return py
end

-- 查分段表：bands＝{ {從這個 x 起, 值}, ... }（x 由小到大），取最後一個「x 已經到了」的值
function island_repro.band(bands, x)
	local v
	for _, b in ipairs(bands) do
		if x >= b[1] then
			v = b[2]
		end
	end
	return v
end
