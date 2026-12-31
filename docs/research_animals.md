# 動物參數文獻查證（康熙年間台灣南部外海小島生存模擬用）

查證日期：2027-01-01。標記規則：
- 【文獻】有來源的數字；【現代】來源是現代品種／現代飼養，不是 1700 年的傳統狀態；
- 【假設】查無，給建議值並說明怎麼推的；【低可靠】只有科普／事實網站，沒有原始研究。
- 「未讀原文」＝只看到搜尋摘要或二手轉引，沒打開原始文件核對。

---

## 0. 先更正題目裡的一個前提

- **桃園豬不是華南型豬**。農業部引《中國豬品種志》：桃園豬與太湖流域的太湖豬「同屬江海型豬種」（原名龍潭陂種／中壢種，1910 年起統稱桃園種）。來源：農業部 https://www.moa.gov.tw/ws.php?id=2469
- 清代閩南移民實際帶來的豬屬於哪一型，查無可靠文獻（有網路文章說漢人帶來桃園豬、美濃豬、頂雙溪豬，但沒有原始史料）。下面豬的數字仍以**桃園豬**為準，因為它是唯一有完整試驗資料、存活至今的台灣本地豬種。
- 另外：ILRI 網站上的「Taoyuan pig」是**湖南桃源縣**的桃源黑豬，不是台灣桃園豬，不能混用（https://agtr.ilri.org/taoyuan.html）。

---

## A1. 台灣野豬 Sus scrofa taivanus

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 範圍 50–160（不分公母）；建議 母 60、公 90【假設】 | 臺灣生命大百科（TaiEOL）https://taieol.tw/pages/75530 。公母分開的數字查無；建議值取範圍下半段，理由是野外個體多在長足前死亡（日本環境省資料也這樣說明野豬平均體重意義有限：https://www.env.go.jp/nature/choju/effort/effort5/effort5-3b/1_0130_ino.pdf ，未讀原文）|
| newborn_kg | 0.6–1.0；常用 0.9 | Animal Diversity Web／GBIF（歐亞野豬，非台灣亞種）https://animaldiversity.org/accounts/Sus_scrofa/ 、https://gbif.org/species/190600663 ；AnAge 0.96 kg https://genomics.senescence.info/species/entry.php?species=Sus_scrofa |
| intake_frac | 查無；建議 0.025【假設】 | 找不到野豬每日乾物採食比例。依家豬維持量推估：懷孕母豬每天給 2.3–3.5 kg 飼料（AHDB https://ahdb.org.uk/knowledge-library/feeding-gestating-dry-sows ，現代 200 kg 級母豬）≈ 體重 1.2–1.5%；野豬活動量大、飼料品質差，往上取 2.5% |
| maturity_days | 母 334、公 768（但公豬約 5 歲才實際交配） | AnAge（同上，Sus scrofa 全種）|
| gestation_days | 115 | TaiEOL（台灣亞種）|
| mating_doy | 全年（繁殖季不集中） | TaiEOL |
| litter | 3–8，常見 2–3；建議常用 3 | TaiEOL。對照：韓國野豬平均 5.7（Sci Rep 2022 https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9758127/ ）、瑞典 5.4 |
| litters_per_year | 1 | TaiEOL（「每年一胎」）|
| max_age_days | 野外最多約 9–10 年，多數 1–2 年內死亡；飼養下最長 27 年。建議 3650【假設取野外上限】 | BioKIDS／ADW https://biokids.umich.edu/critters/Sus_scrofa （未讀原文）；AnAge 27 年 |
| meat_kg | 查無野豬屠宰率；建議可食肉 ≈ 活重 45%【假設】 | 依家豬屠體率約 70%（台灣全國 2008 年平均 82.5% 是現代豬含頭皮，不適用）再扣骨頭約三分之一推估 |
| active | 晝夜都活動，清晨是高峰；白天躲在人少的林地 | TaiEOL；玉山國家公園 https://www.ysnp.gov.tw/Child/StaticPage/AK003 |
| flee | 會逃；最高約 40 km/h ≈ 11 m/s【低可靠】 | 只有事實網站（a-z-animals 等），查無量測研究。受傷或被逼時會反擊，見下文 |
| diet | 雜食：植物根莖、果實為主，拱土找蚯蚓、昆蟲幼蟲、軟體動物；也吃嫩莖葉、鼠、蛙 | TaiEOL；玉山國家公園 |
| habitat | 森林（白天躲在人為干擾少的林地），夜間／清晨出林緣、農地 | TaiEOL；吳幸如 2019 報告 |

### 山豬對人的危險性
- 美國 Mayer（2013, *Wild pig attacks on humans*，412 件攻擊）：量化資料顯示攻擊「很少見」；傷口常引發嚴重感染。https://digitalcommons.unl.edu/icwdm_wdmconfproc/151/ （只讀摘要）
- Mayer、Garabedian、Kilgo（2023）全球 2000–2019 年致命攻擊：163 份報告、172 人死亡、29 國。**非狩獵情境**的致命攻擊多數是看似無挑釁的**單隻**野豬；**狩獵情境**多數是被激怒或**受傷**的野豬；僅 12% 涉及多隻。https://research.fs.usda.gov/treesearch/68334 （只讀摘要；新聞稱總攻擊數 1,532 件，未核對原文）
- 德國研究：野豬傷人以**獠牙穿刺傷**為主，不是咬傷（https://hrcak.srce.hr/file/453411 ，未讀原文）。
- 清代史料：《諸羅縣志》（1717）毛之屬「野猪」：似家猪，腹小腳長，毛褐，有利牙。https://zh.wikisource.org/wiki/諸羅縣志/卷10
- 模擬建議（建議，非定案）：平常見人逃；被困、受傷（被打／陷阱）、母豬帶仔時有機率反擊，傷害是撕裂穿刺傷＋高感染風險。反擊機率的數字查無【假設】。

### 吃作物的習性
- 林務局委託屏科大吳幸如（2019 期末報告，高雄桃源區）：受害作物有金煌芒果、芋頭、南瓜、高麗菜、水蜜桃、桂竹（筍）；除啃食外還會**翻掘農地**；作物成熟期與乾季出現頻率有變化。https://conservation.forest.gov.tw/File.aspx?fno=74491 （經搜尋摘要，未讀全文）
- 吳幸如受訪：山豬嗅覺可聞到地下約 1.5 m 的地瓜、芋頭（新聞，https://udn.com/news/story/7470/9162999 ）。
- 結論：根莖類（地瓜、芋頭）、瓜類、筍、成熟果實都會被吃；1700 年情境下對地瓜、芋、稻田的威脅合理，但稻作受害在台灣報告中沒直接列出。

---

## A2. 山羌 Muntiacus reevesi micrurus

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 去內臟重：公 8.3、母 6.8（宜蘭 383 隻，>2 歲）。全重建議 母 8、公 10【假設】 | Pei 1996, *Zoological Studies* 35(2):111–117 https://zoolstud.sinica.edu.tw/Journals/35.2/111.pdf （只讀摘要；PDF 連結 404）。全重參考：伊豆大島的キョン（台灣來源）體重 6–12 kg（東京都資料 https://www.kankyo.metro.tokyo.lg.jp/ ，未讀全文）。去內臟→全重係數 ≈1.2 是推估 |
| newborn_kg | 文獻衝突：0.55–0.65（encyclopedia.com）、1.05（AnAge）、約 0.62（Columbus Zoo 22 oz）。建議 0.6【假設：台灣亞種體型比英國／大陸族群小，取低值】 | AnAge https://genomics.senescence.info/species/entry.php?species=Muntiacus_reevesi ；Columbus Zoo https://www.columbuszoo.org/animals/reeves-muntjac |
| intake_frac | 查無；建議 0.035【假設】 | 小型嫩葉食性反芻動物；山羊推廣資料的 2–4% 乾物（OSU https://extension.okstate.edu:443/programs/meat-goat-production/site-files/docs/chapter-5-goat-nutrition.pdf ）取偏高，因體型更小 |
| maturity_days | 母約 150（5 個月開始排卵）；公約 270（9 個月性成熟）。AnAge 母 274 | 台北市教育資源（引 TEIA https://teia.tw/zh-hant/natural-valley/species/12248 ）；AnAge |
| gestation_days | 約 210（AnAge 199；Wikipedia 209–220） | Mammal Society https://mammal.org.uk/british-mammals/muntjac-deer ；AnAge |
| mating_doy | 全年 | 台北市教育資源／TEIA：產後 3–4 天可再受孕、不受哺乳影響，全年可繁殖；英國資料：產後 24 小時內發情 |
| litter | 1 | AnAge；多數資料 |
| litters_per_year | 約 1.5–1.7 | AnAge 1.5（胎距 215 天）；365/210 ≈ 1.7 |
| max_age_days | 野外 10–13 年；飼養最長 23.2 年。建議 3650 | Mammal Society；AnAge |
| meat_kg | 查無；建議可食肉 ≈ 去內臟重 × 0.6 ≈ 4–5 kg【假設】 | 去內臟重扣頭、皮、骨推估 |
| active | 英國族群主要夜行、晨昏；台灣亞種的活動時段專論本次未查到 → 建議晨昏＋夜【假設偏向】 | PTES https://ptes.org/get-informed/facts-figures/reeves-chinese-muntjac/ |
| flee | 會逃：受擾時跳躍迅速逃竄、搖尾露白毛；會發出狗吠般的警戒叫聲。速度查無；建議 8 m/s【假設】 | TEIA；Wildlife Online https://www.wildlifeonline.me.uk/animals/species/reeves-muntjac-deer 。速度無任何量測 |
| diet | 嫩葉、幼芽、嫩草、漿果（咬葉留柄）；英國族群以灌木葉為主，春夏多吃草，也剝樹皮 | 台北市教育資源；Wildlife Online |
| habitat | 森林（天然闊葉林、混生林），低海拔至 3000 m | 台北市教育資源（引維基百科）|

---

## B1. 雞（傳統土雞）

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 母 1.47、公 2.47（47 週齡） | 中興大學保種土雞（1984 年採自嘉義竹崎）農業部 https://kmweb.moa.gov.tw/subject/subject.php?id=9160 （經搜尋摘要）。對照：坦尚尼亞散養土雞 公 2.21／母 1.66 |
| newborn_kg | 約 0.03【假設】 | 雛雞重 ≈ 蛋重 65–70%（本次未查到文獻），蛋重 30–49 g |
| intake_frac | 建議 0.06（母雞每天約 80–90 g 穀＋覓食，乾物）【假設】 | FAO：傳統村落每隻母雞每天補餵約 **35 g 穀**，其餘靠覓食（白天 90% 時間在 110–175 m 範圍內覓食）https://www.fao.org/4/Y5169E/y5169e04.htm 。總採食量查無；建議值未查到文獻 |
| maturity_days | 153（初產日齡） | 中興保種土雞，同上 |
| gestation_days（孵化） | 21 | 嘉義大學禽學實習報告（1–19 天孵化、20–21 天出雛）https://ncyuweb.ncyu.edu.tw/files/list/ans/100學年第2學期禽學實習報告.pdf |
| mating_doy | 全年【假設】 | 亞熱帶散養雞無明確繁殖季資料 |
| litter（一窩蛋） | 約 10–15，常用 12 | FAO：孟加拉一年 50 顆＝4 窩（≈12.5 顆／窩），孵化率 80%，育成死亡 25% https://www.fao.org/4/Y5169E/y5169e0b.htm |
| litters_per_year | 2–4，常用 3 | FAO，同上 |
| **母雞年產蛋** | 傳統 20–30；稍改善 40–60；建議 40 | FAO 表 10.1 與散養村雞比較表，同上。台灣土雞：40 週齡前累積 39 顆 |
| **蛋重** | 30–49 g；建議 40 g | FAO，同上 |
| **蛋熱量** | 土雞蛋（生，去殼）129 kcal/100 g（2022 年樣品 137）→ 一顆 40 g 帶殼約 46 kcal【計算：可食部分 88% 為假設】 | 衛福部食藥署食品營養成分資料庫（開放資料 InfoId=20）|
| max_age_days | 飼養最長 30 年未證實，比較分析建議用 15–20 年；建議 3650（10 年）【假設】 | AnAge https://genomics.senescence.info/species/entry.php?species=Gallus_gallus |
| meat_kg | 屠宰率 65–72%；可食肉建議 ≈ 活重 50%【假設】 | FAO 散養雞資料：坦尚尼亞 65.2–65.7%（LRRD https://lrrd.org/lrrd26/7/sank26127.htm ）、南非 72%（未讀原文）|
| active | 白天 | 家禽常識，未另查 |
| flee | 不逃（家禽） | — |
| diet | 穀物＋覓食（蟲、草籽、廚餘） | FAO |
| habitat | 住家周圍 | — |

另：台灣土雞的抱窩性強，畜試所認為這是產蛋數比外來雞低的主因（https://agrkb.angrin.tlri.gov.tw/modules/smartsection/makepdf.php?itemid=321 ，未讀原文）。

---

## B2. 豬（以桃園豬為準）

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 6 月齡 48.0±10.9；1 歲 94.6±14.5（不分公母）。建議 母 95、公 110【假設：成體≈1 歲重，公略重】 | 畜試所品種簡介（經搜尋摘要，畜試所網站無法連線）https://www.angrin.tlri.gov.tw/apec2003/Chapter4TWPig.pdf |
| newborn_kg | 查無桃園豬數字；建議 0.9【假設】 | 取 AnAge 野豬 0.96 |
| intake_frac | 查無傳統數字；建議 0.025（飼料／廚餘乾物）【假設】 | 現代懷孕母豬 2.3–3.5 kg/天（AHDB，同上，**現代**）。桃園豬「耐粗飼、生長慢」（農業部）|
| maturity_days | 查無；「早熟」。建議 240【假設】 | 農業部 ws.php?id=2469 只寫「早熟」 |
| gestation_days | 116±1 | 畜試所簡介 |
| mating_doy | 全年 | 家豬無繁殖季（常識，未另查）|
| litter | 6–13，平均 9.11（1965 調查活仔）；畜試所 11.3±2.8（出生） | 蒔田德義 1965，引自農業部；畜試所 |
| litters_per_year | 建議 2【假設】 | 116 天懷孕＋傳統哺乳 45–60 天推算 |
| max_age_days | 飼養最長 27 年；建議 3650【假設】 | AnAge（Sus scrofa）|
| meat_kg | 查無本地豬屠宰率；建議屠體 70%、可食肉 ≈ 活重 50%【假設】 | 台灣 2008 全國平均屠宰率 82.5% 是現代豬（含頭皮），不採用；桃園豬「瘦肉率低」→ 可食部分肥肉比例高 |
| active | 白天 | — |
| flee | 不逃（家畜） | — |
| diet | 雜食：廚餘、番薯藤、米糠、野菜 | 中研院研究：19 世紀後期養豬是台灣最普遍的家庭副業（https://econ.ntu.edu.tw/wp-content/uploads/2023/12/hist_1080502.pdf ，未讀全文）；飼料種類為常識【假設】|
| habitat | 圈養／放養在住家附近 | — |

---

## B3. 水牛（沼澤型）

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 公 325–450（FAO）；泰國公牛 450–600。母查無，建議 母 350、公 450【假設】 | FAO 水牛生產技術叢書（REU 67）https://www.fao.org/docrep/pdf/010/ah847e/ah847e00.pdf （經搜尋摘要）；泰國：https://www.angrin.tlri.gov.tw/apec2003/Chapter1Thai.pdf （無法連線，摘要）|
| newborn_kg | 30（泰國 Surin 1,736 頭平均 30.11±4.49）；另一泰國研究約 28 | https://agris.fao.org/search/en/records/6472378253aa8c89630294e2 （未讀原文）|
| intake_frac | 約 0.020–0.025（乾物）| 河流型公牛試驗 2.00–2.65% 體重 https://pmc.ncbi.nlm.nih.gov/articles/PMC6104573/table/tbl2 ；沼澤型查無，沿用【部分假設】|
| maturity_days | 初產 36–56 個月 → 初配約 26–46 個月；建議 1000【計算】 | 水牛繁殖回顧 https://pmc.ncbi.nlm.nih.gov/articles/PMC7150070 （經摘要；確切篇章未核對）|
| gestation_days | 沼澤型 320–340；建議 330 | 同上（另一表把 305–320 給河流型）|
| mating_doy | 全年（有季節高峰，台灣資料查無）【部分假設】 | — |
| litter | 1 | AnAge |
| litters_per_year | 胎距 15–21 個月 → 0.6–0.8；建議 0.67 | 同上回顧 |
| max_age_days | 飼養最長 34.9 年；建議 7300（20 年）【假設】 | AnAge https://genomics.senescence.info/species/entry.php?species=Bubalus_bubalis |
| meat_kg | 屠宰率 40.8–50%（多數 <50%）；可食肉 ≈ 活重 33%【假設：屠體去骨 ×0.7】 | FAO https://www.fao.org/4/ah806e/ah806e09.htm ；泰國試驗 42.9–49.5%、1 歲牛 48.2% |
| active | 白天（役用） | — |
| flee | 不逃（家畜） | — |
| diet | 草、稻草等粗料 | — |
| habitat | 水田、沼澤、要泥浴 | 台灣水牛屬沼澤型、適應高溫多濕（農業部 https://www.moa.gov.tw/ws.php?id=12559 ）|

---

## B4. 黃牛（台灣黃牛）

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 母 394（6 歲以上）～450；公 520（4 歲）～700【現代保種族群】；建議 母 350、公 450【假設：1700 年無選育、粗飼，取偏低】 | 農業部品種登記 https://www.moa.gov.tw/ws.php?id=20482 ；農業知識入口網 https://kmweb.moa.gov.tw/theme_data.php?theme=important_breed&id=86 |
| newborn_kg | 公 25、母 23 | 同上 |
| intake_frac | 0.020（低品質粗料 1.8–2%）| Alberta 農業廳：牛乾物採食 1.4–4.0% 體重，低品質飼料約 1.8–2% https://www1.agric.gov.ab.ca/$Department/deptdocs.nsf/All/faq7811 |
| maturity_days | 約 360（公 362、母 360 初次發情）；初產 654 天 | 農業知識入口網，同上【現代】|
| gestation_days | 查無台灣黃牛；建議 280（AnAge 牛 277）【部分假設】 | AnAge https://genomics.senescence.info/species/entry.php?species=Bos_taurus |
| mating_doy | 全年 | 平均胎距 361 天、發情週期 22 天（同上）|
| litter | 1 | — |
| litters_per_year | 約 1（胎距 361 天）【現代】；粗放飼養建議 0.8【假設】 | 同上 |
| max_age_days | 飼養 20 年；建議 5475（15 年）【假設】 | AnAge |
| meat_kg | 屠宰率略高於 50%；可食肉 ≈ 活重 35%【假設】 | FAO 指牛「通常略高於 50%」https://www.fao.org/4/ah806e/ah806e09.htm |
| active | 白天 | — |
| flee | 不逃（家畜） | — |
| diet | 草、粗飼料（耐粗飼） | 農業知識入口網 |
| habitat | 旱田、草地；拉車、馱運 | 荷治時期已來臺，早期主要用於馱運（畜試所 W_T11 品種說明，摘要）|

### 拉犁效率（水牛／黃牛 vs 人用鋤頭）
- FAO（2006 引 FAO 1981）：**手鋤初耕約 500 人時／公頃；役畜犁耕約 60 小時／公頃** → 每公頃省工約 8 倍。出處：FAO《Farm power and mechanization for small farms in sub-Saharan Africa》§5.1.5 https://www.fao.org/4/a0651e/a0651e.pdf （已讀原文）。注意：是非洲、牛隻（不分種），不是水田。
- 越南北部（水牛單頭）：旱田 900–1,080 m²／天，水田 1,260–1,440 m²／天；湄公河三角洲一對水牛水田 450 m²／小時，每天工作 3–5 小時。https://revues.cirad.fr/index.php/REMVT/article/download/9201/9195/9202 （經搜尋摘要，原文連線失敗，作者年份未核對）
- 換算建議【計算】：
  - 人用鋤頭：500 h/ha ÷ 每天 8 h ≈ 62 人日／公頃 ≈ **每人每天 160 m²**。
  - 水牛（一頭＋一人）：**每天 0.10–0.14 公頃**（水田取 1,300 m²）→ 約人力的 **6–9 倍**。
  - 黃牛：查無台灣／華南專屬數字；建議用 FAO 役畜 60 h/ha、每天 5 h → 每天約 0.08 公頃（約人力 5 倍）【假設】。舊文獻普遍認為水牛適合水田、黃牛適合旱田與拉車（《諸羅縣志》：黃牛角短而悍，水牛較重而慢）。

---

## B5. 山羊（台灣黑山羊／土山羊）

| 欄位 | 值 | 來源／說明 |
|---|---|---|
| adult_kg | 1 歲 20–25；6 月齡 公 20.1、母 15.0。成體查無，建議 母 28、公 35【假設】 | 畜試所山羊品種介紹（經搜尋摘要）https://www.angrin.tlri.gov.tw/goat_rwd/goatintr ；東部保種研究（同上，摘要）|
| newborn_kg | 公 2.02、母 1.71 | 畜試所品種簡介 https://www.angrin.tlri.gov.tw/english/grine/taiwan-goat.html （摘要）|
| intake_frac | 0.03（2–4% 乾物，小型羊取偏高） | 奧克拉荷馬州立大學 https://extension.okstate.edu:443/programs/meat-goat-production/site-files/docs/chapter-5-goat-nutrition.pdf |
| maturity_days | 初次受孕 242±19 天；公羊青春期 135 天 | 畜試所品種簡介 |
| gestation_days | 147±1 | 同上 |
| mating_doy | 全年（無明顯發情季） | 畜試所品種介紹 |
| litter | 1–3，平均 1.61–1.86；建議 2 | 畜試所（雙胎 54.8%、單胎 41.9%、三胎 3.3%；另一份雙胎率 79.2%）|
| litters_per_year | 胎距 221±13 天 → 1.65 | 畜試所品種簡介 |
| max_age_days | 飼養最長 20.8 年；建議 4380（12 年）【假設】 | AnAge https://genomics.senescence.info/species/entry.php?species=Capra_hircus |
| meat_kg | 屠宰率 54.6%（閹公羊 n=5，活重 27.2 kg）～58.1%；可食肉 ≈ 活重 40%【假設】 | 畜試所土山羊保種資料（摘要）|
| active | 白天 | — |
| flee | 不逃（家畜） | — |
| diet | 嫩葉、灌木、草（耐粗飼） | 畜試所：體型小、耐粗飼、抗熱、繁殖力強 |
| habitat | 草地、林緣、坡地 | — |

畜試所資料：台灣土山羊「由中國華南移入」（經搜尋摘要）。

---

## C. 康熙年間台灣漢人養哪些家畜家禽？帶活畜渡海？

1. **蔣毓英《臺灣府志》（約 1685）卷四 物產「畜之屬」**：「牛（有水牛、黃牛。山多野牛，取來教訓，方可耕田）、豬、羊、犬（產之番社，而能捕鹿，不咬人）、猫、鷄、鵝、鴨（以上三邑俱有）。」https://zh.wikisource.org/wiki/臺灣府志_(蔣志)/卷04 （已讀原文）
   - 同卷「毛之屬」有「麂（似鹿而小，無角）」「山猪（似家猪，肉赤色）」「麋鹿」。
2. **《諸羅縣志》（1717）卷十 物產志「畜之屬」**：牛（分黃牛、水牛）、馬（自內地來）、羊、犬、猫、猪、雞、鵝、鴨、鴿。https://zh.wikisource.org/wiki/諸羅縣志/卷10 （已讀原文）
3. **郁永河《裨海紀遊》（1697）**轉引：「文武各官……出入皆騎黃犢，市中挽用百物及民間男婦遠適者皆用犢車。」（東海大學期刊轉引 https://dcollection.lib.thu.edu.tw/wp-content/uploads/2024/12/164期78-82.pdf ，未核對原書）
4. **荷蘭時期**：農委會說水牛 1624 年起由荷蘭人自爪哇引進，但也說現存水牛多是先民自中國大陸帶來（農業部 https://www.moa.gov.tw/ws.php?id=12559 ）；荷蘭人另從印度引進牛隻設繁殖場（說法不一）。牧師 Gravius 以公司貸款購得 121 頭牛交蕭壠社飼養（東海轉引，同上）；漢人移民獲發工具、耕牛與種子（英文維基草稿，**低可靠**）。畜試所：黃牛約 17 世紀由華南引進。
5. **帶活畜渡海**：**查無直接史料**。本次沒有找到清代渡臺船隻載運豬、雞、牛的記錄或禁令。

---

## D. 肉與蛋熱量（kcal／100 g，生）

| 食物 | kcal | 來源 |
|---|---|---|
| 豬肉 | 後腿肉（去皮）123、下肩肉 200、大里肌 212；建議用 200（帶點肥的家常部位）| 食藥署食品營養成分資料庫（開放資料 https://data.fda.gov.tw/opendata/exportDataList.do?method=ExportData&InfoId=20&logType=2 ，已下載核對）|
| 牛肉 | 牛後腿肉 122、後腿股肉 153；建議 140 | 同上（樣品是進口牛，非黃牛／水牛）|
| 水牛肉 | 99 | USDA SR Legacy “Game meat, buffalo, water, raw”（經 nutritionvalue.org 換算）|
| 山羊肉 | 帶皮羊肉塊 164、前腿 123、後腿 170；USDA 109 | 食藥署；USDA FDC 175303 |
| 雞肉 | 土雞（全雞肉，生）**196**；肉雞 248 | 食藥署 |
| 雞蛋 | 土雞蛋 **129**（2022 樣品 137） | 食藥署 |
| 山豬肉 | USDA 野豬 122；台灣市售「山豬肉片」466（冷凍肉片，多為家豬雜交且帶肥，不代表野豬）| USDA SR Legacy “Game meat, boar, wild, raw”；食藥署 |
| 鹿肉 | 120 | USDA SR Legacy “Game meat, deer, raw” |
| 山羌肉 | 查無；建議用鹿肉 120【替代】 | — |

---

## 查無／假設清單（給實作時注意）
1. 野豬：公母分開體重、每日採食比例、屠宰率、逃跑速度（只有低可靠 40 km/h）、反擊機率。
2. 山羌：全重（只有去內臟重）、初生重（文獻衝突）、每日採食比例、屠宰率、台灣族群活動時段、逃跑速度。
3. 雞：雛雞重、每日總採食量（只知補餵 35 g 穀）、壽命、繁殖季。
4. 豬：清代閩南豬種本身；桃園豬初生重、性成熟日齡、成體公母重、屠宰率、每年胎數、每日採食量。
5. 水牛：沼澤型母牛體重、台灣水牛專屬數字、繁殖季、壽命。
6. 黃牛：懷孕天數（用一般牛 277–280）、1700 年未選育體重、拉犁效率專屬數字。
7. 山羊：成體公母體重、壽命。
8. 史實：船運活畜渡海的直接史料。
9. 所有「可食肉＝活重 × 某比例」中的去骨係數（0.7）都是推估。
