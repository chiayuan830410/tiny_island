-- 案例分組＝一個檔一組（cases_<組名>.lua）。開機載入案例（init.lua）和純計算測試檢查案例寫法（cases_pure.lua）共用這一份。
-- 新增一組要同時加進 tools/selftest.sh 的 GROUPS
return { "pure", "building", "furnishing", "weather", "production", "ecology", "opening", "water", "people", "body", "clock",
	"wear", "fight", "guide", "vision", "fire", "plants", "mining", "pottery", "family", "metal", "cart", "refs", "observer" }
