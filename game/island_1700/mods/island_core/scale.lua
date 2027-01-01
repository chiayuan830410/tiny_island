-- 十分制（SPEC §4.2 身體感覺、§4.6 工具的新舊）：身體和工具共用這一個寫法，不各寫一份。
-- 0＝完全沒有（不渴、全新），10＝到頭了（身體撐不住、工具壞了）。n 由各自的規則算好，這裡只管寫法
function island_core.of_ten(n)
	return ("%d/10"):format(math.max(0, math.min(10, n)))
end
