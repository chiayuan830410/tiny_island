-- 延燒的推進（SPEC §3.5.4）：一張「正在燒的格子」登記表＋一串照時刻排好的事（哪一格幾點著火、幾點燒完）。
-- 為什麼這樣做：
--   ・不掃地圖。只有登記表裡的格子和它們旁邊的格子會被讀到，沒有火的地方一格都不碰。
--   ・每件事帶著自己的時刻（世界時鐘的模擬秒）。伺服器一步只處理有限幾件；來不及就晚一點處理，
--     但算的是「那個時刻」的風和雨——所以火怎麼燒只看種子和時刻，跟伺服器忙不忙、那裡有沒有人在無關。
--   ・地圖怎麼讀寫由 world 提供（init.lua 給真的地圖；純計算的測試給一張表），這個檔不碰引擎。
--
-- world 要提供：
--   fuel_at(x, y, z)          那一格是哪一種燃料（FUELS 的 key）；不是燃料＝nil；地圖還沒準備好＝"wait"
--   dryness(x, y, z, F, t)    那一格在時刻 t 有多好燒（0..1）
--   wind(t)                   風速 m/s、風往哪邊吹的單位向量 wx, wz
--   rand(a, b)                固定種子的亂數 0..1
--   on_ignite(cell)           一格燒起來了
--   on_out(cell, how)         一格不燒了（how＝"burnt" 燒完、"doused" 被澆熄或拍熄）

local model = island_fire.model
local FUELS, CFG, NEAR, FAR = model.FUELS, model.CFG, model.NEAR, model.FAR

local S = {}
S.__index = S

local IGNITE, OUT, RESPARK, SPREAD = 1, 2, 3, 4 -- SPREAD＝一格著火時旁邊的地圖還沒好，等好了再引燃旁邊
local GRID_M = 16 -- 「哪一帶有火」的格子多大（公尺）：遠處看火、動物逃火先查這個，不用一格一格找

-- 位置 → 一個數（跟引擎的 hash_node_position 同一個算法，但這裡不依賴引擎）
local function hash(x, y, z)
	return (z + 32768) * 4294967296 + (y + 32768) * 65536 + (x + 32768)
end
S.hash = hash

local function grid_key(x, z)
	return math.floor(x / GRID_M) * 8192 + math.floor(z / GRID_M)
end

function S.new(world)
	return setmetatable({
		world = world,
		cells = {},    -- hash → { x, y, z, f＝燃料, t0＝著火時刻, out＝燒完時刻, ros＝火燒過來的速度, n＝試過幾輪 }
		pending = {},  -- hash → 預定著火的時刻（同一格被好幾格引燃，算最早的那一次）
		heap = {}, seq = 0,
		-- 地圖還沒準備好、等著的事。有事在等的時候，比它晚的事一律不處理（wait_t）：
		-- 火的時鐘停在那一刻，等地圖好了照順序接著算，結果才跟沒等過一模一樣
		waiting = {}, wait_t = nil,
		grid = {},     -- grid_key → { n＝幾格在燒, x, y, z＝其中一格, cells＝{hash→cell} }
		count = 0,     -- 現在幾格在燒
		stats = { ignited = 0, burnt = 0, doused = 0, events = 0 },
	}, S)
end

-- 最小堆（照時刻；同時刻照排進來的順序，結果才固定）
local function before(a, b)
	return a.t < b.t or (a.t == b.t and a.seq < b.seq)
end
function S:push(e)
	self.seq = self.seq + 1
	e.seq = self.seq
	local h = self.heap
	local i = #h + 1
	h[i] = e
	while i > 1 do
		local p = math.floor(i / 2)
		if not before(h[i], h[p]) then
			break
		end
		h[i], h[p] = h[p], h[i]
		i = p
	end
end
function S:pop()
	local h = self.heap
	local top, n = h[1], #h
	h[1] = h[n]
	h[n] = nil
	n = n - 1
	local i = 1
	while true do
		local l, r, m = i * 2, i * 2 + 1, i
		if l <= n and before(h[l], h[m]) then
			m = l
		end
		if r <= n and before(h[r], h[m]) then
			m = r
		end
		if m == i then
			break
		end
		h[i], h[m] = h[m], h[i]
		i = m
	end
	return top
end

-- 預定 (x,y,z) 在時刻 t 著火（ros＝火燒過來的速度；沒有＝被火星點著的）
function S:schedule(x, y, z, t, ros)
	local h = hash(x, y, z)
	if self.cells[h] or (self.pending[h] and self.pending[h] <= t) then
		return
	end
	self.pending[h] = t
	self:push({ t = t, k = IGNITE, x = x, y = y, z = z, ros = ros })
end

-- 從一個火源試著引燃旁邊：src＝{ x, y, z, n＝第幾輪, strength＝機率再乘多少（火星＜1）, offsets }
-- 回傳：false＝旁邊有地圖還沒準備好，這一輪要晚點重試；這一輪引燃的格子裡最晚的那一格要等多久
function S:spread(src, t)
	local w = self.world
	local wind, wx, wz = w.wind(t)
	local lean = wind >= CFG.lean_wind_ms
	local strength = src.strength or 1
	local a = src.x + src.z * 1024
	local ok, longest = true, 0
	local function try(i, o)
		local x, y, z = src.x + o[1], src.y + o[2], src.z + o[3]
		local h = hash(x, y, z)
		if self.cells[h] then
			return
		end
		local f = w.fuel_at(x, y, z)
		if f == "wait" then
			ok = false
			return
		end
		local F = f and FUELS[f]
		if not F then
			return
		end
		local p, delay, ros = model.link(F, o[1], o[2], o[3], wx, wz, wind, w.dryness(x, y, z, F, t))
		if p > 0 and w.rand(a, ((src.n or 0) * 256 + (src.y + 64)) * 128 + i) < p * strength then
			self:schedule(x, y, z, t + delay, src.strength and 0 or ros)
			longest = math.max(longest, delay)
		end
	end
	for i, o in ipairs(src.offsets or NEAR) do
		try(i, o)
	end
	if lean and not src.offsets then
		for i, o in ipairs(FAR) do
			local hlen = math.sqrt(o[1] * o[1] + o[3] * o[3])
			if (o[1] * wx + o[3] * wz) / hlen >= CFG.lean_cos then
				try(#NEAR + i, o)
			end
		end
	end
	return ok, longest
end

local function grid_add(self, h, cell)
	local k = grid_key(cell.x, cell.z)
	local g = self.grid[k]
	if not g then
		g = { n = 0, cells = {} }
		self.grid[k] = g
	end
	g.n = g.n + 1
	g.cells[h] = cell
	g.x, g.y, g.z = cell.x, cell.y, cell.z
	self.count = self.count + 1
end

local function grid_remove(self, h, cell)
	local k = grid_key(cell.x, cell.z)
	local g = self.grid[k]
	if g and g.cells[h] then
		g.cells[h] = nil
		g.n = g.n - 1
		self.count = self.count - 1
		if g.n <= 0 then
			self.grid[k] = nil
		else
			local _, any = next(g.cells)
			g.x, g.y, g.z = any.x, any.y, any.z
		end
	end
end

-- 已經在燒的格子改燒另一種燃料。掉在地上的爆竹擺回正在燒的站立格時用：
-- 從這一刻起照新燃料燒完；舊的 OUT 對不上新的 cell.out，變成空操作。
-- 延燒、再延燒跟這一格剛被點著同一套，不然竹構件會沿用草剩下的秒數
function S:reburn(cell, f, was)
	local F = FUELS[f]
	if not F then
		return
	end
	local t = self.now_hint or cell.t0
	cell.f = f
	cell.was = was
	cell.p2 = 0
	cell.t0 = t
	cell.n = 0
	cell.out = t + F.burn_s
	self:push({ t = cell.out, k = OUT, x = cell.x, y = cell.y, z = cell.z })
	if F.burn_s > CFG.respark_s then
		self:push({ t = t + CFG.respark_s, k = RESPARK, x = cell.x, y = cell.y, z = cell.z })
	end
	if not self:first_spread(cell) then
		self:wait({ t = t, k = SPREAD, x = cell.x, y = cell.y, z = cell.z, first = true })
	end
end

-- 讀檔時把一格放回登記表（不再引燃旁邊：那在它著火的當下已經算過）
function S:restore(cell)
	local h = hash(cell.x, cell.y, cell.z)
	self.cells[h] = cell
	grid_add(self, h, cell)
	self:push({ t = cell.out, k = OUT, x = cell.x, y = cell.y, z = cell.z })
	if cell.out - cell.t0 > CFG.respark_s then
		local n = math.floor(((self.now_hint or cell.t0) - cell.t0) / CFG.respark_s)
		self:push({ t = cell.t0 + (n + 1) * CFG.respark_s, k = RESPARK, x = cell.x, y = cell.y, z = cell.z })
	end
end

-- 一格剛著火：引燃旁邊，並定下它燒到什麼時候。
-- 火線是連續的：這一格要燒到火傳到下一格為止（慢慢往回燒的火，一公尺要走一分多鐘），
-- 不然火焰會一格一格地明滅；最久不超過 smoulder_max_s
function S:first_spread(cell)
	local ok, longest = self:spread(cell, cell.t0)
	if ok then
		cell.out = cell.t0 + math.max(FUELS[cell.f].burn_s, math.min(longest, CFG.smoulder_max_s))
		self:push({ t = cell.out, k = OUT, x = cell.x, y = cell.y, z = cell.z })
	end
	return ok
end

local function handle(self, e)
	local w = self.world
	local h = hash(e.x, e.y, e.z)
	if e.k == IGNITE then
		if self.pending[h] ~= e.t then
			return true -- 同一格有更早的那一次，這一次作廢
		end
		if self.cells[h] then
			self.pending[h] = nil
			return true
		end
		local f = w.fuel_at(e.x, e.y, e.z)
		if f == "wait" then
			return false
		end
		self.pending[h] = nil
		local F = f and FUELS[f]
		-- 火燒到的那一刻再看一次：東西還在不在、是不是正淋著雨
		if not F or w.dryness(e.x, e.y, e.z, F, e.t) <= 0 then
			return true
		end
		local cell = { x = e.x, y = e.y, z = e.z, f = f, t0 = e.t, out = e.t + F.burn_s, ros = e.ros or 0, n = 0 }
		self.cells[h] = cell
		grid_add(self, h, cell)
		self.stats.ignited = self.stats.ignited + 1
		w.on_ignite(cell)
		-- 火藥包、火藥桶點著就炸完：不留在登記表、不引燃旁邊（SPEC §3.5.1：這一炸不生火）
		if cell.spent then
			if self.cells[h] == cell then
				self.cells[h] = nil
				grid_remove(self, h, cell)
			end
			return true
		end
		if F.burn_s > CFG.respark_s then
			self:push({ t = e.t + CFG.respark_s, k = RESPARK, x = e.x, y = e.y, z = e.z })
		end
		if not self:first_spread(cell) then
			self:wait({ t = e.t, k = SPREAD, x = e.x, y = e.y, z = e.z, first = true })
		end
	elseif e.k == SPREAD then
		if e.first then
			local cell = self.cells[h]
			return not cell or self:first_spread(cell)
		end
		return (self:spread(e.src, e.t))
	elseif e.k == OUT then
		local cell = self.cells[h]
		if cell and cell.out == e.t then
			self.cells[h] = nil
			grid_remove(self, h, cell)
			self.stats.burnt = self.stats.burnt + 1
			w.on_out(cell, "burnt")
		end
	elseif e.k == RESPARK then
		local cell = self.cells[h]
		if cell and e.t < cell.out then
			cell.n = cell.n + 1
			if not self:spread(cell, e.t) then
				self:wait({ t = e.t, k = SPREAD, x = e.x, y = e.y, z = e.z, src = { x = e.x, y = e.y, z = e.z, n = cell.n } })
			end
			if e.t + CFG.respark_s < cell.out then
				self:push({ t = e.t + CFG.respark_s, k = RESPARK, x = e.x, y = e.y, z = e.z })
			end
		end
	end
	return true
end

function S:wait(e)
	self.waiting[#self.waiting + 1] = e
	self.wait_t = math.min(self.wait_t or e.t, e.t)
end

-- 把時刻到了的事處理掉，最多 max 件；over()＝這一步的時間用完了沒。回傳處理了幾件
function S:run(now, max, over)
	self.now_hint = now
	local n = 0
	local heap = self.heap
	while heap[1] and heap[1].t <= math.min(now, self.wait_t or now) and n < max
		and not (over and n % 16 == 15 and over()) do
		local e = self:pop()
		if not handle(self, e) then
			self:wait(e)
		end
		n = n + 1
	end
	self.stats.events = self.stats.events + n
	return n
end

-- 地圖準備好了：把等著的事排回去（時刻不變，所以結果跟沒等過一樣）
function S:retry_waiting()
	local list = self.waiting
	self.waiting, self.wait_t = {}, nil
	for _, e in ipairs(list) do
		self:push(e) -- 預定著火的那一格，pending 還留著同一個時刻
	end
	return #list
end

-- 等太久（那一塊地圖一直生不出來）：放棄等著的事，那幾格當作沒有東西可燒。回傳放棄了幾件
function S:drop_waiting()
	local n = #self.waiting
	for _, e in ipairs(self.waiting) do
		local h = hash(e.x, e.y, e.z)
		if e.k == IGNITE then
			self.pending[h] = nil
		elseif e.first and self.cells[h] then
			-- 已經著火、等著引燃旁邊的那一格：照它自己燒多久燒完
			self:push({ t = self.cells[h].out, k = OUT, x = e.x, y = e.y, z = e.z })
		end
	end
	self.waiting, self.wait_t = {}, nil
	return n
end

-- 落後世界時鐘幾秒（最早一件還沒處理的事）；沒有落後＝0
function S:lag(now)
	local top = self.heap[1]
	return top and math.max(0, now - top.t) or 0
end

-- 把一格弄熄（雨、水、拍打）。回傳那一格（本來沒在燒＝nil）
function S:douse(x, y, z)
	local h = hash(x, y, z)
	local cell = self.cells[h]
	if cell then
		self.cells[h] = nil
		grid_remove(self, h, cell)
		self.stats.doused = self.stats.doused + 1
		self.world.on_out(cell, "doused")
	end
	return cell
end

-- pos 周圍 r 公尺內在燒的格子（照遠近排）。先看「哪一帶有火」的格子，沒有火的地方一格都不找
function S:near(pos, r)
	local out = {}
	if self.count == 0 then
		return out
	end
	for gx = math.floor((pos.x - r) / GRID_M), math.floor((pos.x + r) / GRID_M) do
		for gz = math.floor((pos.z - r) / GRID_M), math.floor((pos.z + r) / GRID_M) do
			local g = self.grid[gx * 8192 + gz]
			if g then
				for _, cell in pairs(g.cells) do
					local dx, dy, dz = cell.x - pos.x, cell.y - pos.y, cell.z - pos.z
					local d = math.sqrt(dx * dx + dy * dy + dz * dz)
					if d <= r then
						out[#out + 1] = { cell = cell, d = d }
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.d ~= b.d then
			return a.d < b.d
		end
		return hash(a.cell.x, a.cell.y, a.cell.z) < hash(b.cell.x, b.cell.y, b.cell.z)
	end)
	return out
end

-- 哪幾帶有火：每一帶 { x, y, z＝其中一格, n＝幾格在燒 }
function S:blazes()
	local out = {}
	for _, g in pairs(self.grid) do
		out[#out + 1] = { x = g.x, y = g.y, z = g.z, n = g.n }
	end
	return out
end

return S
