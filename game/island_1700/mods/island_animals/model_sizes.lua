-- 每個動物模型的實際大小（公尺）與動法。tools/animal_models 產生，不要手改：
-- 改 tools/animal_models/shapes.py 再重跑 tools/animal_models.sh。
-- height：站著時頭頂多高（角不算）；length：鼻尖到尾端；width：身體最寬處。
-- motion：模型裡有哪幾段動畫（tracks）、遊戲怎麼從移動速度算播放速度（kind 與尺寸，公尺；
--   legs＝hip 髖高、flap＝hz 每秒拍幾下、wave＝蛇身一個波長、swim＝body 魚的體長）；沒有＝不會動的姿勢。
return {
	bat = { height = 0.16, length = 0.31, width = 0.98, motion = { hz = 2.5, kind = "flap", tracks = { "fly" } } },
	bat_roost = { height = 0.33, length = 0.10, width = 0.15 },
	bird = { height = 0.15, length = 0.35, width = 0.42, motion = { hz = 12, kind = "flap", tracks = { "fly" } } },
	bird_perch = { height = 0.22, length = 0.26, width = 0.10 },
	boar_f = { height = 0.56, length = 1.08, width = 0.30, motion = { hip = 0.343, kind = "legs", tracks = { "run", "walk" } } },
	boar_m = { height = 0.62, length = 1.20, width = 0.33, motion = { hip = 0.38, kind = "legs", tracks = { "run", "walk" } } },
	boar_piglet = { height = 0.56, length = 1.08, width = 0.30, motion = { hip = 0.343, kind = "legs", tracks = { "run", "walk" } } },
	buffalo = { height = 1.32, length = 2.06, width = 0.62, motion = { hip = 0.91, kind = "legs", tracks = { "run", "walk" } } },
	buffalo_calf = { height = 1.32, length = 2.06, width = 0.62, motion = { hip = 0.91, kind = "legs", tracks = { "run", "walk" } } },
	crab = { height = 0.24, length = 0.56, width = 0.68, motion = { hip = 0.12, kind = "legs", tracks = { "walk" } } },
	deer_doe = { height = 1.05, length = 1.29, width = 0.33, motion = { hip = 0.53, kind = "legs", tracks = { "run", "walk" } } },
	deer_stag = { height = 1.29, length = 1.45, width = 0.38, motion = { hip = 0.69, kind = "legs", tracks = { "run", "walk" } } },
	fish = { height = 0.23, length = 0.44, width = 0.23, motion = { body = 0.15, kind = "swim", tracks = { "swim" } } },
	goat_billy = { height = 0.74, length = 0.94, width = 0.29, motion = { hip = 0.435, kind = "legs", tracks = { "run", "walk" } } },
	goat_kid = { height = 0.68, length = 0.87, width = 0.28, motion = { hip = 0.385, kind = "legs", tracks = { "run", "walk" } } },
	goat_nanny = { height = 0.68, length = 0.87, width = 0.28, motion = { hip = 0.385, kind = "legs", tracks = { "run", "walk" } } },
	hen = { height = 0.36, length = 0.38, width = 0.18, motion = { hip = 0.175, kind = "legs", tracks = { "run", "walk" } } },
	lizard = { height = 0.03, length = 0.34, width = 0.08, motion = { hip = 0.016, kind = "legs", tracks = { "walk" } } },
	muntjac_buck = { height = 0.55, length = 0.69, width = 0.20, motion = { hip = 0.325, kind = "legs", tracks = { "run", "walk" } } },
	muntjac_doe = { height = 0.52, length = 0.64, width = 0.19, motion = { hip = 0.302, kind = "legs", tracks = { "run", "walk" } } },
	muntjac_fawn = { height = 0.52, length = 0.64, width = 0.19, motion = { hip = 0.302, kind = "legs", tracks = { "run", "walk" } } },
	pig = { height = 0.54, length = 1.13, width = 0.42, motion = { hip = 0.34, kind = "legs", tracks = { "run", "walk" } } },
	rat = { height = 0.07, length = 0.35, width = 0.06, motion = { hip = 0.035, kind = "legs", tracks = { "run", "walk" } } },
	rooster = { height = 0.45, length = 0.37, width = 0.19, motion = { hip = 0.215, kind = "legs", tracks = { "run", "walk" } } },
	seafish = { height = 0.36, length = 0.58, width = 0.29, motion = { body = 0.17, kind = "swim", tracks = { "swim" } } },
	snake = { height = 0.03, length = 0.67, width = 0.21, motion = { kind = "wave", tracks = { "walk" }, wave = 0.45 } },
}
