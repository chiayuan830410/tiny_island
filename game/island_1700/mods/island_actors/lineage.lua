-- 血統與小孩用哪個模型（SPEC §4.7「血統」、D38）。純計算：不碰世界、不碰時鐘。
-- 每個人帶著一份血統成分（各模型的比例，總和 1）：
--   登島那一代＝自己那艘船的模型 100%；小孩＝父、母成分的平均；
--   小孩實際用的模型照自己的成分抽一次，抽到之後終身不變；傳給下一代的是成分，不是抽到的那個模型。

island_lineage = {}

-- D21：模擬角色絕不用這些系列的模型。世界端只有這一份名單（island_brain 用的也是它）
island_lineage.FORBIDDEN = { "fable", "mythos" }

function island_lineage.model_allowed(model)
	if type(model) ~= "string" or model == "" then
		return false
	end
	for _, bad in ipairs(island_lineage.FORBIDDEN) do
		if model:lower():find(bad, 1, true) then
			return false
		end
	end
	return true
end

-- 登島那一代的成分
function island_lineage.founder(model)
	return { [model] = 1 }
end

-- 小孩的成分＝父、母成分的平均。有一邊沒有成分（沒接模型的人）＝只照另一邊；兩邊都沒有＝nil
function island_lineage.mix(father, mother)
	if not (father and next(father)) then
		father = mother
	elseif not (mother and next(mother)) then
		mother = father
	end
	if not (father and next(father)) then
		return nil
	end
	local out = {}
	for model, f in pairs(father) do
		out[model] = (out[model] or 0) + f / 2
	end
	for model, f in pairs(mother) do
		out[model] = (out[model] or 0) + f / 2
	end
	return out
end

-- 照成分抽一個模型。u＝0..1 的固定種子亂數。D21 擋掉的模型不抽（其餘的照比例放大）；
-- 沒有任何抽得到的＝nil。模型名照字母排好再抽：同一個 u 永遠抽到同一個，跟表的走訪順序無關
function island_lineage.draw(blood, u)
	local names, total = {}, 0
	for model, f in pairs(blood or {}) do
		if f > 0 and island_lineage.model_allowed(model) then
			names[#names + 1] = model
			total = total + f
		end
	end
	if #names == 0 then
		return nil
	end
	table.sort(names)
	local acc = 0
	for _, model in ipairs(names) do
		acc = acc + blood[model] / total
		if u < acc then
			return model
		end
	end
	return names[#names]
end

-- 給人看的寫法：「claude-haiku-5-5 50%、claude-opus-5-6 25%」（多的在前）
function island_lineage.text(blood)
	local parts = {}
	for model, f in pairs(blood or {}) do
		parts[#parts + 1] = { model, f }
	end
	table.sort(parts, function(a, b)
		return a[2] > b[2] or (a[2] == b[2] and a[1] < b[1])
	end)
	for i, p in ipairs(parts) do
		parts[i] = ("%s %.4g%%"):format(p[1], p[2] * 100)
	end
	return #parts > 0 and table.concat(parts, "、") or "（沒有）"
end
