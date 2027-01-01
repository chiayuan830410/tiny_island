# 清單定案（2027-01-01）新增的物種長什麼樣子。寫法、單位、座標跟 shapes.py 完全一樣
# （公尺、度；x 左右、y 上下、z 前後，頭朝 +z），共用它的 box／limb／quadruped。
# 分成另一個檔只是因為 shapes.py 同時有人在改；兩份由 build.py 接在一起。
# 動畫（bones／tracks／motion）的寫法也照 shapes.py：四足用 quadruped() 自動有腿的 walk／run；
# 其餘各自給。擺幅、頻率全部是【假設：照片、影片的印象，沒有文獻】，只是外觀。
# 體型數字的出處寫在每一種前面（完整網址在 SPEC 附錄 C「新增物種的體型與外觀」）；
# 【假設】＝查無文獻，照片目測或照比例推的。公母共用的模型一律照「成年母」的大小畫。
import math

from shapes import EYE, SIDES, bone, box, eye_rule, limb, one_fish, pair, quadruped, swing

TOP_SIDES = SIDES + ("+y",)

# 四足動物的骨架參數（欄位的意思見 shapes.py 的 SIZE）
SIZE = {
    # 臺灣黑熊：亞洲黑熊頭體長 110–190 cm、尾不到 12 cm（臺灣黑熊保育協會）；大雪山 2023 年捕捉的個體
    # 體全長 152–168 cm（林保署，只看到摘要）；肩高亞洲黑熊 70–100 cm、耳長 8–12 cm（維基百科，臺灣亞種查無）。
    # 照成年母（約 70 kg）畫：肩高 0.70、頭體長約 1.35【假設：取範圍下段】
    "bear": dict(back_h=0.70, trunk=(0.98, 0.46, 0.50), leg=(0.15, 0.17),
                 neck=(0.17, 0.32, 0.36, 72), head=(0.25, 0.25, 0.23), snout=(0.12, 0.12, 0.10),
                 ear=(0.10, 0.10, 0.04, 22, 0), tail=(0.07, 0.07, 0.05, 170)),
    # 石虎：頭體長 55–68 cm、尾 27–32 cm（裴家騏、陳美汀 2014）；肩高約 41 cm（ISEC Canada，不是臺灣的資料）
    # → 臺灣個體 3–6 kg 偏小，取 0.36【假設】
    "leopard_cat": dict(back_h=0.36, trunk=(0.42, 0.13, 0.15), leg=(0.04, 0.045),
                        neck=(0.08, 0.08, 0.09, 55), head=(0.10, 0.10, 0.09), snout=(0.035, 0.055, 0.045),
                        ear=(0.045, 0.045, 0.012, 20, 0), tail=(0.28, 0.05, 0.05, 118)),
    # 家貓：肩高、尾長查無（ADW 只有「體長平均 76.2 cm」，沒說含不含尾）→ 肩高 0.24、頭體長約 0.46、尾 0.28【假設：照片目測】
    "cat": dict(back_h=0.24, trunk=(0.34, 0.12, 0.13), leg=(0.035, 0.04),
                neck=(0.07, 0.07, 0.08, 50), head=(0.09, 0.09, 0.08), snout=(0.03, 0.05, 0.04),
                ear=(0.04, 0.04, 0.012, 18, 0), tail=(0.28, 0.03, 0.03, 40)),
    # 臺灣犬：肩高 公 48–53、母 43–48 cm；肩高：體長＝10：10.5；胸深：肩高＝4.5–4.7：10；
    # 立耳、鐮刀尾（FCI 第 348 號品種標準 2015）。照母的畫
    "dog": dict(back_h=0.45, trunk=(0.47, 0.17, 0.21), leg=(0.055, 0.065),
                neck=(0.15, 0.11, 0.14, 42), head=(0.15, 0.13, 0.12), snout=(0.09, 0.065, 0.06),
                ear=(0.08, 0.07, 0.02, 14, 0), tail=(0.24, 0.045, 0.045, 35)),
    # 臺灣野兔：頭體長 30–40 cm、尾 5–6 cm、耳 8–10 cm（中文維基，無附註；華南兔整種 35–45／4–5.7／6–8.2 cm）；
    # 蹲坐時背高查無 → 0.17【假設】
    "hare": dict(back_h=0.17, trunk=(0.25, 0.11, 0.12), leg=(0.03, 0.04),
                 neck=(0.04, 0.07, 0.08, 25), head=(0.07, 0.06, 0.065), snout=(0.025, 0.04, 0.035),
                 ear=(0.085, 0.035, 0.012, 8, 8), tail=(0.05, 0.04, 0.03, 150)),
    # 馬：1700 年運到臺灣的是哪一種馬查無。蒙古馬約 227–272 kg（英文維基）；肩高英文維基寫 142–152 cm，
    # 跟這個體重不相稱；華南矮馬的肩高查無 → 1.28【假設】
    "horse": dict(back_h=1.28, trunk=(1.12, 0.42, 0.56), leg=(0.11, 0.13),
                  neck=(0.50, 0.24, 0.36, 42), head=(0.30, 0.20, 0.26), snout=(0.24, 0.15, 0.17),
                  ear=(0.11, 0.06, 0.025, 14, 0), tail=(0.65, 0.10, 0.10, 168)),
    # 臺灣黃牛：專屬的體尺全部查無（家牛通用 體高 1.2–1.5 m）→ 公 1.22、母 1.10【假設：我記得的數字，沒查到出處】
    "cattle_bull": dict(back_h=1.22, trunk=(1.28, 0.48, 0.62), leg=(0.12, 0.14),
                        neck=(0.34, 0.26, 0.38, 78), head=(0.32, 0.22, 0.24), snout=(0.15, 0.17, 0.15),
                        ear=(0.14, 0.08, 0.02, 95, 0), tail=(0.80, 0.035, 0.035, 178)),
    "cattle_cow": dict(back_h=1.10, trunk=(1.15, 0.42, 0.55), leg=(0.11, 0.13),
                       neck=(0.32, 0.20, 0.30, 78), head=(0.30, 0.19, 0.21), snout=(0.14, 0.15, 0.13),
                       ear=(0.14, 0.08, 0.02, 95, 0), tail=(0.75, 0.035, 0.035, 178)),
    # 臺灣穿山甲：體全長 70–100 cm（臺北動物園 2017）；頭體長 40–58、尾 25–38 cm（維基百科引 Shepherd 2012）；
    # 走路時背高查無 → 0.20【假設】
    "pangolin": dict(back_h=0.20, trunk=(0.36, 0.16, 0.15), leg=(0.05, 0.055),
                     neck=(0.05, 0.09, 0.09, 95), head=(0.07, 0.06, 0.055), snout=(0.05, 0.03, 0.03),
                     ear=None, tail=(0.32, 0.11, 0.05, 102)),
}

PAL = {
    "bear": {"coat": "#1b1a1c", "back": "#141315", "belly": "#232225", "leg": "#171618", "hoof": "#0c0c0d",
             "nose": "#0e0d0e", "muzzle": "#6a5646", "eye": "#050505", "ear_in": "#2c2a2c", "chest": "#efe7d2"},
    "leopard_cat": {"coat": "#b58a4c", "back": "#94703a", "belly": "#f0e8d6", "leg": "#b58a4c", "hoof": "#8a683a",
                    "nose": "#b0706a", "eye": "#0c0c0c", "ear_in": "#e6d6bc", "spot": "#2a2018",
                    "stripe": "#f6f1e4", "ear_back": "#151210", "ear_spot": "#f4f0e6"},
    "cat": {"coat": "#8a7a62", "back": "#6e604a", "belly": "#d9cdb6", "leg": "#8a7a62", "hoof": "#6e604a",
            "nose": "#b0706a", "eye": "#0c0c0c", "ear_in": "#c9a9a0", "stripe": "#3a3024"},
    "dog": {"coat": "#1d1b1a", "back": "#161514", "belly": "#2a2725", "leg": "#1d1b1a", "hoof": "#0f0e0e",
            "nose": "#0a0a0a", "eye": "#3a2a1a", "ear_in": "#4a3f3a", "chest": "#d9d4c8"},
    "hare": {"coat": "#8a6a44", "back": "#6e5232", "belly": "#efe8da", "leg": "#9a7a52", "hoof": "#7a5e3c",
             "nose": "#5a4636", "eye": "#0c0c0c", "ear_in": "#d9b8a4", "ear_tip": "#1c1613", "scut": "#f4f0e6"},
    "horse": {"coat": "#7a4424", "back": "#6a3a1e", "belly": "#86502c", "leg": "#1c1614", "hoof": "#0e0c0b",
              "nose": "#2a211d", "eye": "#0a0a0a", "ear_in": "#4a2c1a", "mane": "#141110"},
    "cattle": {"coat": "#a8743c", "back": "#94642f", "belly": "#c79a62", "leg": "#a8743c", "hoof": "#1c1815",
               "nose": "#2e2622", "eye": "#0a0a0a", "ear_in": "#d9b78a", "horn": "#3a332c", "horn_tip": "#b8ad98",
               "tuft": "#3a2a1c", "hump": "#8a5a2a"},
    "pangolin": {"coat": "#6e5a42", "scale": "#4a3c2c", "belly": "#c9b79a", "leg": "#5e4c38", "hoof": "#d9cfbc",
                 "nose": "#8a7666", "eye": "#0a0a0a", "ear_in": "#8a7666", "skin": "#b8a68c"},
}


# ------------------------------------------------------------------ 臺灣黑熊

def bear():
    # 全身黑；胸前一道淡米色到白色的 V 字形斑；下巴有小白斑（ADW）。吻部顏色淺是【假設：照片目測】
    paint = {
        "trunk": [{"c": "back", "faces": ("+y",)}, {"c": "belly", "faces": ("-y",)},
                  # V 字：胸前正面兩道斜帶，往兩側肩上收
                  {"c": "chest", "faces": ("+z",), "y": (0.1, 0.42), "x": (0.18, 0.82)},
                  {"c": "coat", "faces": ("+z",), "y": (0.24, 0.42), "x": (0.36, 0.64)},
                  {"c": "chest", "faces": SIDES, "z": (0.93, 1), "y": (0.3, 0.5)}],
        "neck": [{"c": "chest", "faces": ("-y",), "y": (0, 0.5)}],
        "leg": [{"c": "hoof", "y": (0, 0.07)}],
        "head": [eye_rule((0.62, 0.78), (0.55, 0.78))],
        "snout": [{"c": "muzzle"}, {"c": "nose", "faces": ("+z",), "y": (0.45, 1)},
                  {"c": "nose", "faces": ("+y",), "z": (0.7, 1)}],
    }
    m, a = quadruped("bear", "黑熊", 30, PAL["bear"], SIZE["bear"], paint)
    length, width, depth = a["trunk"]
    # 肩背隆起一塊：熊站著的時候肩比臀高、背厚
    m["parts"].append(box("shoulder", (width * 0.9, depth * 0.14, length * 0.45),
                          (0, a["back"] + depth * 0.02, length * 0.2), "back"))
    return m


# ------------------------------------------------------------------ 石虎、家貓

def leopard_cat():
    # 石虎：吻短、耳圓；灰褐色、全身棕黑色斑點；額頭兩條灰白色縱帶；耳後有白斑（裴家騏、陳美汀 2014）。
    # 耳背底色黑、尾粗而下垂、腹面白是【假設：照片目測】
    spots = {"c": "spot", "speckle": 0.2}
    paint = {
        "trunk": [{"c": "belly", "faces": ("-y",)}, {"c": "belly", "faces": SIDES, "y": (0, 0.2)},
                  dict(spots, faces=SIDES, y=(0.2, 1)), dict(spots, faces=("+y",)),
                  {"c": "back", "faces": ("+y",), "x": (0.42, 0.58)}],
        "neck": [dict(spots, faces=TOP_SIDES), {"c": "belly", "faces": ("-y",)}],
        "leg": [dict(spots), {"c": "hoof", "y": (0, 0.08)}],
        "head": [eye_rule((0.55, 0.8), (0.45, 0.75)),
                 {"c": "stripe", "faces": ("+y",), "x": (0.28, 0.4), "z": (0.2, 1)},
                 {"c": "stripe", "faces": ("+y",), "x": (0.6, 0.72), "z": (0.2, 1)},
                 {"c": "stripe", "faces": ("+z",), "x": (0.28, 0.4), "y": (0.5, 1)},
                 {"c": "stripe", "faces": ("+z",), "x": (0.6, 0.72), "y": (0.5, 1)},
                 {"c": "belly", "faces": ("-y",)}],
        "snout": [{"c": "belly"}, {"c": "nose", "faces": ("+z",), "y": (0.5, 1), "x": (0.3, 0.7)}],
        "ear": [{"c": "ear_in", "faces": ("+z",)}, {"c": "ear_back", "faces": ("-z",)},
                {"c": "ear_spot", "faces": ("-z",), "y": (0.3, 0.7), "x": (0.25, 0.75)}],
        "tail": [dict(spots, speckle=0.3), {"c": "spot", "y": (0.88, 1)}],
    }
    m, _ = quadruped("leopard_cat", "石虎", 110, PAL["leopard_cat"], SIZE["leopard_cat"], paint)
    return m


def cat():
    # 家貓：1700 年華南家貓的毛色查無 → 畫成最常見的棕灰虎斑【假設】；尾細、常豎起
    stripes = {"c": "stripe", "bands": ("z", 0.045, 0.3)}
    paint = {
        "trunk": [{"c": "belly", "faces": ("-y",)}, dict(stripes, faces=TOP_SIDES, y=(0.25, 1)),
                  {"c": "back", "faces": ("+y",), "x": (0.4, 0.6)}],
        "leg": [{"c": "stripe", "bands": ("y", 0.04, 0.3)}, {"c": "hoof", "y": (0, 0.08)}],
        "head": [eye_rule((0.55, 0.8), (0.45, 0.75)),
                 {"c": "stripe", "faces": ("+y",), "bands": ("x", 0.022, 0.35)}],
        "snout": [{"c": "belly"}, {"c": "nose", "faces": ("+z",), "y": (0.5, 1), "x": (0.3, 0.7)}],
        "tail": [{"c": "stripe", "bands": ("y", 0.04, 0.35)}],
    }
    m, _ = quadruped("cat", "貓", 120, PAL["cat"], SIZE["cat"], paint)
    return m


# ------------------------------------------------------------------ 狗

def dog():
    # 臺灣犬：頭呈三角形、立耳、鐮刀尾直立、尾端往前彎；短毛，毛色黑、虎斑、淡黃褐、白與白配各色（FCI 第 348 號）。
    # 畫成全黑、胸前一小塊白【假設：1700 年各色比例查無】
    paint = {
        "trunk": [{"c": "back", "faces": ("+y",)}, {"c": "belly", "faces": ("-y",)},
                  {"c": "chest", "faces": ("+z",), "y": (0.1, 0.5), "x": (0.35, 0.65)}],
        "leg": [{"c": "hoof", "y": (0, 0.07)}],
        "head": [eye_rule((0.6, 0.8), (0.5, 0.75))],
        "snout": [{"c": "nose", "faces": ("+z",), "y": (0.45, 1)}, {"c": "nose", "faces": ("+y",), "z": (0.78, 1)}],
    }
    m, a = quadruped("dog", "狗", 70, PAL["dog"], SIZE["dog"], paint)
    # 鐮刀尾：尾巴頂端再往前彎一段
    tip, _ = limb("tail_tip", a["tail_end"], 0.10, (0.035, 0.035), "coat", rx=55)
    m["parts"].append(tip)
    return m


# ------------------------------------------------------------------ 野兔

def hare():
    # 臺灣野兔：栗褐色、腹部偏白；耳尖有三角形黑斑（英文維基 Chinese hare）。尾下白、後腿粗壯是【假設：照片目測】
    paint = {
        "trunk": [{"c": "belly", "faces": ("-y",)}, {"c": "belly", "faces": SIDES, "y": (0, 0.2)},
                  {"c": "back", "faces": TOP_SIDES, "y": (0.6, 1), "speckle": 0.35}],
        "leg": [{"c": "hoof", "y": (0, 0.1)}],
        "head": [eye_rule((0.45, 0.75), (0.45, 0.8))],
        "snout": [{"c": "nose", "faces": ("+z",), "y": (0.4, 1)}],
        "ear": [{"c": "ear_in", "faces": ("+z",)}, {"c": "ear_tip", "y": (0.85, 1)}],
        "tail": [{"c": "scut", "faces": ("-z", "-y", "+x", "-x")}],
    }
    m, a = quadruped("hare", "野兔", 160, PAL["hare"], SIZE["hare"], paint)
    length, width, depth = a["trunk"]
    # 後腿粗壯：大腿在身體兩側往後下方斜，腳掌長
    m["parts"] += pair(box("haunch", (0.035, 0.09, 0.10), (-width / 2 - 0.005, 0.085, -length * 0.3), "coat"))
    m["parts"] += pair(box("hind_foot", (0.03, 0.02, 0.09), (-width / 2 + 0.01, 0.01, -length * 0.28), "leg"))
    return m


# ------------------------------------------------------------------ 馬、黃牛

def horse():
    # 毛色畫成棗紅（身體紅褐，鬃、尾、四肢下段黑）【假設：1700 年運到臺灣的馬的毛色查無】
    paint = {
        "trunk": [{"c": "back", "faces": ("+y",)}, {"c": "belly", "faces": ("-y",)}],
        "leg": [{"c": "coat", "y": (0.5, 1)}, {"c": "hoof", "y": (0, 0.07)}],
        "head": [eye_rule((0.55, 0.72), (0.55, 0.8))],
        "snout": [{"c": "nose", "faces": ("+z",)}, {"c": "nose", "z": (0.8, 1)}],
        "tail": [{"c": "mane"}],
    }
    m, a = quadruped("horse", "馬", 26, PAL["horse"], SIZE["horse"], paint)
    nb, ne = a["neck_base"], a["neck_end"]
    nl, nw, nt, lean = SIZE["horse"]["neck"]
    # 鬃毛：沿著脖子背面一條
    mane, _ = limb("mane", (0, nb[1] + nt * 0.35, nb[2] - nt * 0.5), nl * 0.95, (0.04, 0.07), "mane", rx=lean, ornament=True)
    m["parts"].append(mane)
    hx, hy, hz = a["head"]
    hw, hh, hl = a["head_size"]
    m["parts"].append(box("forelock", (hw * 0.5, 0.05, hl * 0.4), (0, hy + hh / 2 + 0.01, hz - hl * 0.1), "mane",
                          ornament=True))
    return m


def cattle(name, zh, size_key, bull):
    # 臺灣黃牛：外觀的文獻全部查無；中國南方黃牛普遍帶瘤牛血統（中文維基）→ 毛色黃褐、角短、
    # 公牛有肩峰與頸下垂皮【假設：照片目測】
    paint = {
        "trunk": [{"c": "back", "faces": ("+y",)}, {"c": "belly", "faces": ("-y",)},
                  {"c": "belly", "faces": SIDES, "y": (0, 0.18)}],
        "leg": [{"c": "hoof", "y": (0, 0.07)}],
        "head": [eye_rule((0.5, 0.7), (0.55, 0.8))],
        "snout": [{"c": "nose", "faces": ("+z",)}, {"c": "nose", "z": (0.8, 1)}],
        "tail": [{"c": "tuft", "y": (0.8, 1)}],
    }
    m, a = quadruped(name, zh, 26, PAL["cattle"], SIZE[size_key], paint)
    length, width, depth = a["trunk"]
    hx, hy, hz = a["head"]
    hw, hh, hl = a["head_size"]
    horn_len = 0.16 if bull else 0.12  # 角長【假設：查無，照片目測】
    horn, _ = limb("horn", (-hw / 2 + 0.03, hy + hh / 2 - 0.03, hz - hl * 0.3), horn_len, (0.05, 0.05), "horn",
                   rx=-10, rz=55, ornament=True, paint=[{"c": "horn_tip", "y": (0.6, 1)}])
    m["parts"] += pair(horn)
    if bull:
        m["parts"].append(box("hump", (width * 0.5, depth * 0.2, length * 0.24),
                              (0, a["back"] + depth * 0.08, length * 0.3), "hump"))
        nb = a["neck_base"]
        m["parts"].append(box("dewlap", (0.05, depth * 0.3, length * 0.3),
                              (0, a["back"] - depth - depth * 0.1, length * 0.42), "belly"))
    return m


# ------------------------------------------------------------------ 穿山甲

SCALES = [{"c": "scale", "faces": TOP_SIDES, "bands": ("z", 0.05, 0.3)},
          {"c": "scale", "faces": SIDES, "bands": ("y", 0.05, 0.3)},
          {"c": "scale", "faces": ("+y",), "bands": ("x", 0.05, 0.3)}]


def pangolin():
    # 臺灣穿山甲：古銅色、身體渾圓，約 18 列覆瓦狀的鱗片（ADW）。頭小而尖、臉與腹面沒有鱗、尾扁而寬是【假設：照片目測】
    paint = {
        "trunk": SCALES + [{"c": "belly", "faces": ("-y",)}, {"c": "belly", "faces": SIDES, "y": (0, 0.15)}],
        "neck": SCALES,
        "leg": [{"c": "scale", "bands": ("y", 0.04, 0.3), "faces": SIDES + ("+z", "-z")}, {"c": "hoof", "y": (0, 0.15)}],
        "head": [eye_rule((0.5, 0.75), (0.45, 0.8)), {"c": "scale", "faces": ("+y",), "z": (0, 0.6)},
                 {"c": "skin", "faces": SIDES + ("-y",)}],
        "snout": [{"c": "skin"}, {"c": "nose", "faces": ("+z",)}],
        "tail": [{"c": "scale", "faces": ("+z", "-z", "+x", "-x"), "bands": ("y", 0.05, 0.3)},
                 {"c": "belly", "faces": ("+z",)}],
    }
    m, a = quadruped("pangolin", "穿山甲", 110, PAL["pangolin"], SIZE["pangolin"], paint)
    length, width, depth = a["trunk"]
    # 背是拱的：中段墊高
    m["parts"].append(box("arch", (width * 0.9, depth * 0.22, length * 0.6), (0, a["back"] + depth * 0.05, 0), "coat", SCALES))
    # 走路時粗尾巴跟著左右擺（照蜥蜴 tail_a 的寫法：從尾根擺）【假設：幅度照片目測】
    tail = next(q for q in m["parts"] if q["name"] == "tail")
    tail["bone"] = "tail_a"
    m["bones"] = dict(m["bones"], tail_a=bone(tail["pivot"]))
    m["tracks"] = {name: list(track) + [swing("tail_a", "y", 8, 0.0)] for name, track in m["tracks"].items()}
    return m


def pangolin_ball():
    # 遇到危險縮成一球，用鱗片抵擋（報導者、ADW）。直徑約 0.25、尾巴包在外面【假設：照片目測】
    pal = PAL["pangolin"]
    parts = [
        box("core", (0.20, 0.20, 0.22), (0, 0.11, 0), "coat", SCALES + [{"c": "belly", "faces": ("-y",)}]),
        box("top", (0.16, 0.05, 0.16), (0, 0.225, 0), "coat", SCALES),
        box("tail_wrap", (0.13, 0.17, 0.045), (0, 0.105, 0.128), "coat",
            [{"c": "scale", "bands": ("y", 0.05, 0.3)}, {"c": "scale", "faces": ("+z",), "bands": ("x", 0.05, 0.3)}]),
    ]
    parts += pair(box("side", (0.03, 0.15, 0.17), (-0.112, 0.10, 0), "coat", SCALES))
    return {"name": "pangolin_ball", "zh": "穿山甲（蜷成一團）", "ppm": 110, "palette": pal, "parts": parts}


# ------------------------------------------------------------------ 八哥（飛：翅膀張開會拍；停：收翅站著）

# 冠八哥：體長 25 cm；通體黑，嘴基有明顯的額羽，飛行時兩翅各一塊白斑（中文維基）；嘴淡黃、腳暗黃、
# 眼橙色（英文維基；中文維基寫嘴和腳都是鮮黃，臺灣亞種的確切描述查無）。尾羽末端白、翼展約 0.42 m 是【假設】
MYNA_PAL = {"body": "#141416", "wing": "#101012", "patch": "#f2f0e8", "beak": "#e8d98a", "leg": "#c9a030",
            "eye": "#d9822a", "tail": "#101012", "crest": "#0c0c0d"}
MYNA_FLAP_HZ = 9  # 八哥每秒拍翅幾下【假設：查無；比棕耳鵯大一號（約 110–130 g），取慢一點，憑印象】


def myna():
    parts = [
        box("body", (0.075, 0.07, 0.13), (0, 0.05, 0), "body"),
        box("head", (0.055, 0.055, 0.06), (0, 0.075, 0.085), "body", [eye_rule((0.55, 0.8), (0.5, 0.8))]),
        box("crest", (0.02, 0.022, 0.03), (0, 0.112, 0.105), "crest", ornament=True),
        box("beak", (0.014, 0.014, 0.03), (0, 0.068, 0.128), "beak"),
        box("tail", (0.05, 0.012, 0.09), (0, 0.06, -0.105), "tail", [{"c": "patch", "z": (0, 0.15)}]),
    ]
    shoulder = (-0.035, 0.07, 0.0)
    inner, elbow = limb("wing_in", shoulder, 0.08, (0.012, 0.10), "wing", rz=62, bone="wing_in")
    outer, _ = limb("wing_out", elbow, 0.10, (0.010, 0.085), "wing", rz=80,
                    paint=[{"c": "patch", "y": (0.0, 0.45), "faces": ("+x", "-x")}], bone="wing_out")
    parts += pair(inner) + pair(outer)
    parts += pair(box("leg", (0.008, 0.022, 0.008), (-0.018, 0.008, -0.02), "leg"))
    return {"name": "myna", "zh": "八哥（飛）", "ppm": 200, "palette": MYNA_PAL, "parts": parts,
            "bones": {"wing_in": bone(shoulder, pair=True), "wing_out": bone(elbow, "wing_in", pair=True)},
            "tracks": {"fly": [swing("wing_in", "z", 40, 0.0, 0.0), swing("wing_out", "z", 18, -0.1, 0.0)]},
            "motion": {"kind": "flap", "hz": MYNA_FLAP_HZ}}


def myna_perch():
    """停著：身體斜立、翅膀收在兩側（白斑收起來只露一小塊）、兩隻腳站著。不給 tracks＝不動"""
    tilt = -35
    parts = [
        box("body", (0.075, 0.07, 0.13), (0, 0.10, 0), "body", rot=(tilt, 0, 0)),
        box("head", (0.055, 0.055, 0.06), (0, 0.165, 0.06), "body", [eye_rule((0.55, 0.8), (0.5, 0.8))]),
        box("crest", (0.02, 0.022, 0.03), (0, 0.202, 0.08), "crest", ornament=True),
        box("beak", (0.014, 0.014, 0.03), (0, 0.158, 0.103), "beak"),
    ]
    parts += pair(box("wing", (0.012, 0.055, 0.12), (-0.043, 0.102, -0.012), "wing",
                      [{"c": "patch", "z": (0.35, 0.5), "y": (0, 0.5), "faces": ("+x", "-x")}], rot=(tilt, 0, 0)))
    tail, _ = limb("tail", (0, 0.07, -0.045), 0.09, (0.05, 0.012), "tail", rx=-125, paint=[{"c": "patch", "y": (0.85, 1)}])
    parts.append(tail)
    parts += pair(box("leg", (0.008, 0.055, 0.008), (-0.018, 0.0275, 0.012), "leg"))
    parts += pair(box("foot", (0.02, 0.006, 0.034), (-0.018, 0.003, 0.02), "leg"))
    return {"name": "myna_perch", "zh": "八哥（停）", "ppm": 200, "palette": MYNA_PAL, "parts": parts}


# ------------------------------------------------------------------ 蛙、野蜂

def frog():
    # 澤蛙：吻肛長 39–43 mm；背面灰褐或橄欖色，腿帶暗點（維基百科）。背中線、唇紋、腹白是【假設：照片目測】。蹲坐的樣子
    pal = {"body": "#6a6a44", "blotch": "#33321f", "line": "#c9c08a", "belly": "#e9e6d6", "leg": "#5e5e3c",
           "eye": "#0a0a0a", "eye_rim": "#b89a3c"}
    parts = [
        box("body", (0.03, 0.02, 0.04), (0, 0.016, -0.005), "body",
            [{"c": "blotch", "faces": TOP_SIDES, "speckle": 0.3}, {"c": "line", "faces": ("+y",), "x": (0.42, 0.58)},
             {"c": "belly", "faces": ("-y",)}], rot=(-18, 0, 0)),
        box("head", (0.026, 0.014, 0.018), (0, 0.024, 0.022), "body",
            [{"c": "blotch", "faces": SIDES, "bands": ("z", 0.006, 0.45)}, {"c": "belly", "faces": ("-y",)}]),
    ]
    parts += pair(box("eye_bump", (0.007, 0.006, 0.008), (-0.009, 0.033, 0.022), "eye_rim",
                      [{"c": EYE, "faces": SIDES}]))
    parts += pair(box("thigh", (0.012, 0.012, 0.03), (-0.02, 0.009, -0.015), "leg",
                      [{"c": "blotch", "bands": ("z", 0.008, 0.4)}], bone="leg_hind"))
    parts += pair(box("hind_foot", (0.01, 0.005, 0.025), (-0.024, 0.003, -0.002), "leg", bone="leg_hind"))
    parts += pair(box("arm", (0.007, 0.018, 0.007), (-0.013, 0.009, 0.02), "leg", bone="leg_front"))
    # 跳：兩條後腿一起蹬、前腳晚半拍【假設】；模型貼著地平移，沒有真的離地
    return {"name": "frog", "zh": "蛙（澤蛙）", "ppm": 600, "palette": pal, "parts": parts,
            "bones": {"leg_hind": bone((-0.02, 0.012, -0.03), pair=True), "leg_front": bone((-0.013, 0.018, 0.02), pair=True)},
            "tracks": {"walk": [swing("leg_hind", "x", 30, 0.0, 0.0), swing("leg_front", "x", 15, 0.5, 0.0)]},
            "motion": {"kind": "legs", "hip": 0.016}}


BEE_MILL_HZ = 1.5  # 一群蜂每秒打轉幾個來回【假設：不是拍翅頻率】


def bee():
    # 東方蜜蜂：工蜂體長 10–11 mm（維基百科）；腹部黑褐與黃褐相間【假設：照片目測】。一個實體＝飛在一起的一群，
    # 畫十幾隻散在半公尺見方裡【假設：離巢覓食時不會這樣成團，這是為了看得到】
    pal = {"body": "#3a2a14", "band": "#d9a32a", "wing": "#d9d9cf"}
    parts, bones, mill = [], {}, []
    for k in range(14):
        a, b = k * 2.399963, k * 1.7
        x, z = math.cos(a) * (0.05 + 0.018 * (k % 5)), math.sin(a) * (0.05 + 0.018 * (k % 5))
        y = 0.08 + 0.12 * (0.5 + 0.5 * math.sin(b))
        yaw = (k * 67) % 360
        parts.append(box(f"b{k}", (0.006, 0.006, 0.013), (x, y, z), "body",
                         [{"c": "band", "bands": ("z", 0.005, 0.5), "z": (0, 0.6)}], rot=(0, yaw, 0), bone=f"b{k}"))
        parts.append(box(f"w{k}", (0.016, 0.002, 0.006), (x, y + 0.004, z), "wing", rot=(0, yaw, 0), bone=f"b{k}"))
        # 每一隻繞著群的中心來回繞、各自錯開——看起來整群在打轉。翅膀每秒兩百多下畫不出來，不做
        bones[f"b{k}"] = bone((0, y, 0))
        mill.append(swing(f"b{k}", "y", 35, k * 0.21))
    return {"name": "bee", "zh": "野蜂（東方蜜蜂）", "ppm": 700, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"fly": mill}, "motion": {"kind": "flap", "hz": BEE_MILL_HZ}}


# ------------------------------------------------------------------ 海裡的

TURTLE_STROKE_HZ = 0.5  # 海龜每秒划幾下前鰭【假設：查無】


def turtle():
    # 綠蠵龜：成體背甲長 90–135 cm（中文維基）、100–120 cm（ADW）→ 畫 1.0；
    # 背甲橄欖褐帶放射紋、腹甲淡色、前肢是長槳狀的鰭【假設：照片目測；ADW 寫腹甲白、背甲藍黑】
    pal = {"shell": "#5a5234", "ray": "#8a7a44", "plastron": "#e0d49a", "skin": "#6e6a4a", "skin_edge": "#d9cf9a",
           "eye": "#0a0a0a"}
    parts = [
        box("carapace", (0.78, 0.22, 1.0), (0, 0.23, 0), "shell",
            [{"c": "ray", "faces": ("+y",), "speckle": 0.3}, {"c": "ray", "faces": ("+y",), "bands": ("z", 0.25, 0.08)},
             {"c": "plastron", "faces": ("-y",)}]),
        box("dome", (0.58, 0.09, 0.76), (0, 0.38, 0), "shell", [{"c": "ray", "speckle": 0.3}]),
        box("plastron", (0.62, 0.06, 0.82), (0, 0.10, 0), "plastron"),
        box("head", (0.15, 0.14, 0.2), (0, 0.24, 0.6), "skin",
            [eye_rule((0.45, 0.7), (0.5, 0.8)), {"c": "skin_edge", "faces": ("-y",)},
             {"c": "skin_edge", "faces": TOP_SIDES, "speckle": 0.25}]),
        box("tail", (0.07, 0.05, 0.12), (0, 0.18, -0.55), "skin"),
    ]
    fore_at, hind_at = (-0.36, 0.2, 0.3), (-0.3, 0.18, -0.42)
    fore, _ = limb("flipper_fore", fore_at, 0.55, (0.04, 0.2), "skin", rz=100, rx=-25,
                   paint=[{"c": "skin_edge", "z": (0, 0.12)}], bone="flipper_fore")
    hind, _ = limb("flipper_hind", hind_at, 0.26, (0.035, 0.16), "skin", rz=110, rx=-50, bone="flipper_hind")
    parts += pair(fore) + pair(hind)
    # 兩片前鰭同時上下划（像在水裡飛），後鰭小幅跟著【假設】
    return {"name": "turtle", "zh": "海龜（綠蠵龜）", "ppm": 36, "palette": pal, "parts": parts,
            "bones": {"flipper_fore": bone(fore_at, pair=True), "flipper_hind": bone(hind_at, pair=True)},
            "tracks": {"swim": [swing("flipper_fore", "z", 28, 0.0, 0.0), swing("flipper_hind", "z", 10, 0.25, 0.0)]},
            "motion": {"kind": "flap", "hz": TURTLE_STROKE_HZ}}


def puffer():
    # 黑點多紀魨：最大標準體長 15 cm、全長 15.9 cm（臺灣魚類資料庫、FishBase）→ 畫 0.15；
    # 背部紅褐或暗綠、布滿淡色小圓點，腹面乳白，體側胸鰭後一塊黑色大斑（臺灣魚類資料庫）。
    # 拿這一種當「河豚」的代表是【假設】
    k = 0.55  # 部件原本照 0.28 公尺長排的，整隻等比例縮到文獻的大小
    pal = {"body": "#5a5a3a", "spot": "#d9d6b8", "blotch": "#121210", "belly": "#f0eee2", "fin": "#b8a45a",
           "eye": "#0a0a0a", "eye_rim": "#d9b23a"}

    def b(name, size, pos, color, paint=(), bone="body"):
        return box(name, tuple(v * k for v in size), tuple(v * k for v in pos), color, paint, bone=bone)
    parts = [
        b("body", (0.085, 0.09, 0.17), (0, 0.055, 0), "body",
          [{"c": "spot", "faces": TOP_SIDES, "y": (0.45, 1), "speckle": 0.25}, {"c": "belly", "faces": ("-y",)},
           {"c": "belly", "faces": SIDES, "y": (0, 0.4)},
           {"c": "blotch", "faces": SIDES, "z": (0.45, 0.62), "y": (0.42, 0.68)},
           {"c": "eye_rim", "faces": SIDES, "z": (0.72, 0.9), "y": (0.55, 0.85)},
           {"c": EYE, "faces": SIDES, "z": (0.77, 0.85), "y": (0.62, 0.78)}]),
        b("mouth", (0.04, 0.035, 0.025), (0, 0.055, 0.095), "body", [{"c": "belly", "faces": ("+z", "-y")}]),
        b("peduncle", (0.035, 0.04, 0.05), (0, 0.055, -0.105), "body", [{"c": "belly", "faces": ("-y",)}]),
        b("tail", (0.012, 0.06, 0.045), (0, 0.055, -0.15), "fin", bone="tail"),
        b("dorsal", (0.01, 0.03, 0.035), (0, 0.11, -0.06), "fin"),
        b("anal", (0.01, 0.025, 0.03), (0, 0.005, -0.06), "fin"),
    ]
    parts += pair(b("pectoral", (0.006, 0.03, 0.03), (-0.046, 0.055, 0.03), "fin", bone="fin"))
    # 身體小擺、尾鰭大擺（同 shapes.py 的魚），胸鰭來回搧【假設】
    return {"name": "puffer", "zh": "河豚（黑點多紀魨）", "ppm": 400, "palette": pal, "parts": parts,
            "bones": {"body": bone((0, 0.055 * k, 0)), "tail": bone((0, 0.055 * k, -0.128 * k), "body"),
                      "fin": bone((-0.046 * k, 0.055 * k, 0.045 * k), pair=True)},  # 成對的骨頭只能接在 root 上,
            "tracks": {"swim": [swing("body", "y", 5, 0.0), swing("tail", "y", 25, -0.25), swing("fin", "y", 25, 0.0, 0.5)]},
            "motion": {"kind": "swim", "body": 0.15}}


def one_squid(tag, at, mantle, yaw, pal_body="body"):
    x, y, z = at
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    w = mantle * 0.2

    def put(name, size, back, color, paint=(), bone=None):
        return box(f"{tag}_{name}", size, (x - s * back, y, z - c * back), color, paint, rot=(0, yaw, 0), bone=bone)

    # 鎖管倒著游：尾端（鰭那一頭）朝前進方向。這裡 +z 是頭和腕那一頭
    parts = [
        put("mantle", (w, w, mantle), 0, pal_body, [{"c": "spot", "faces": TOP_SIDES, "speckle": 0.3}]),
        put("fin", (w * 2.6, w * 0.15, mantle * 0.45), mantle * 0.25, "fin", bone=f"{tag}_fin"),
        put("head", (w * 0.85, w * 0.85, mantle * 0.16), -mantle * 0.58, pal_body, [eye_rule((0.2, 0.8), (0.3, 0.8))]),
        put("arms", (w * 0.6, w * 0.6, mantle * 0.38), -mantle * 0.85, "arm", bone=f"{tag}_arms"),
    ]
    arm_root = -mantle * 0.66
    bones = {f"{tag}_fin": bone((x - s * mantle * 0.25, y, z - c * mantle * 0.25)),
             f"{tag}_arms": bone((x - s * arm_root, y, z - c * arm_root))}
    return parts, bones


def squid():
    # 鎖管（劍尖槍鎖管）：商業漁獲的外套長多為 15–25 cm、鰭約占外套長七成（SeaLifeBase、英文維基）→ 畫 0.2；
    # 半透明帶紅褐色小點是【假設：照片目測】
    pal = {"body": "#e6d2c6", "spot": "#a0523c", "fin": "#eadbd0", "arm": "#d9b8a8", "eye": "#101018"}
    parts, bones, swim = [], {}, []
    for k, (x, y, z, yaw) in enumerate([(0.0, 0.2, 0.1, 0), (-0.18, 0.08, -0.05, 8), (0.16, 0.14, -0.12, -10),
                                        (-0.05, 0.3, -0.3, 5), (0.1, 0.03, -0.38, -6)]):
        p, b = one_squid(f"s{k}", (x, y, z), 0.2, yaw)
        parts += p
        bones.update(b)
        # 鰭左右搖、腕上下擺，每隻錯開【假設：真的鎖管靠噴水前進、鰭是波動，這裡只做看得出在動】
        swim += [swing(f"s{k}_fin", "z", 12, k * 0.37), swing(f"s{k}_arms", "x", 10, k * 0.37 - 0.25)]
    return {"name": "squid", "zh": "鎖管", "ppm": 160, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"swim": swim}, "motion": {"kind": "swim", "body": 0.2}}


def one_dolphin(tag, at, length, yaw):
    x, y, z = at
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    h, w = length * 0.17, length * 0.15

    def put(name, size, fwd, up, color, paint=(), pitch=0, bone=None):
        return box(f"{tag}_{name}", size, (x + s * fwd, y + up, z + c * fwd), color, paint, rot=(pitch, yaw, 0), bone=bone)

    # 長吻飛旋海豚：吻細長、背鰭三角形、三層體色（背深灰、側淺灰、腹白）（NOAA、英文維基）
    body_paint = [{"c": "side", "faces": SIDES, "y": (0.25, 0.62)}, {"c": "belly", "faces": SIDES, "y": (0, 0.25)},
                  {"c": "belly", "faces": ("-y",)}]
    parts = [
        put("body", (w, h, length * 0.5), 0.05 * length, 0, "back", body_paint),
        put("head", (w * 0.8, h * 0.8, length * 0.13), 0.36 * length, -h * 0.03, "back",
            body_paint + [eye_rule((0.2, 0.55), (0.35, 0.6))]),
        put("beak", (w * 0.22, h * 0.16, length * 0.11), 0.47 * length, -h * 0.18, "back", [{"c": "belly", "faces": ("-y",)}]),
        put("stock", (w * 0.5, h * 0.55, length * 0.26), -0.31 * length, 0, "back", body_paint, bone=f"{tag}_stock"),
        put("fluke", (w * 1.7, h * 0.08, length * 0.09), -0.47 * length, 0, "back", bone=f"{tag}_fluke"),
        put("dorsal", (w * 0.1, h * 0.55, length * 0.11), 0.0, h * 0.72, "back", pitch=-20),
        put("flipper_l", (w * 0.55, h * 0.06, length * 0.08), 0.2 * length - 0, -h * 0.45, "back"),
    ]
    # 鯨豚的尾巴上下擺（魚是左右擺）：尾柄從身體後端擺、尾鰭晚一點跟上
    bones = {f"{tag}_stock": bone((x - s * 0.2 * length, y, z - c * 0.2 * length)),
             f"{tag}_fluke": bone((x - s * 0.43 * length, y, z - c * 0.43 * length), f"{tag}_stock")}
    return parts, bones


def dolphin():
    # 長吻飛旋海豚：成體體長 1.29–2.35 m、23–79 kg；白天休息時分成小群，有時只有十幾隻（英文維基、NOAA）。
    # 畫 1.7 m 的三隻＝一群；拿這一種當代表是【假設：臺灣東部哪一種最常見沒查到】
    pal = {"back": "#3f4a55", "side": "#8a97a2", "belly": "#eef0ee", "eye": "#0a0a0a"}
    parts, bones, swim = [], {}, []
    for k, (x, y, z, yaw) in enumerate([(0.0, 0.5, 0.6, 0), (-1.0, 0.2, -0.5, 6), (0.9, 0.35, -1.3, -5)]):
        p, b = one_dolphin(f"d{k}", (x, y, z), 1.7, yaw)
        parts += p
        bones.update(b)
        swim += [swing(f"d{k}_stock", "x", 12, k * 0.37), swing(f"d{k}_fluke", "x", 18, k * 0.37 - 0.2)]
    # 擺尾頻率借魚的算法（Bainbridge）【假設：海豚的沒查】
    return {"name": "dolphin", "zh": "海豚（長吻飛旋海豚）", "ppm": 26, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"swim": swim}, "motion": {"kind": "swim", "body": 1.7}}


def flyingfish():
    # 飛魚（白鰭飛魚）：最大 38 cm（臺灣魚類資料庫、FishBase）→ 畫 0.25【假設：常見體長查無】；
    # 背青藍、腹銀白是【假設：體色查無】；胸鰭長大、張開滑翔
    pal = {"body": "#d9dee2", "back": "#2f4f7a", "belly": "#f4f5f2", "fin": "#5a6a86", "wing": "#8a9ab8", "eye": "#0a0a0a"}
    body = [{"c": "back", "faces": SIDES, "y": (0.55, 1)}, {"c": "back", "faces": ("+y",)},
            {"c": "belly", "faces": ("-y",)}]
    parts, bones, swim = [], {}, []
    for k, (x, y, z, yaw) in enumerate([(0.0, 0.12, 0.1, 0), (-0.22, 0.03, -0.05, 8), (0.2, 0.08, -0.15, -8),
                                        (-0.06, 0.2, -0.32, 4), (0.12, 0.0, -0.42, -10)]):
        p, b = one_fish(f"f{k}", (x, y + 0.02, z), 0.25, 0.04, 0.03, yaw, body, [], dorsal=False)
        parts += p
        bones.update(b)
        swim += [swing(f"f{k}_body", "y", 6, k * 0.37), swing(f"f{k}_tail", "y", 28, k * 0.37 - 0.25)]
        c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        for side in (-1, 1):
            parts.append(box(f"f{k}_wing{side}", (0.12, 0.004, 0.05),
                             (x + side * c * 0.07 + s * 0.03, y + 0.03, z - side * s * 0.07 + c * 0.03), "wing",
                             rot=(0, yaw - side * 20, 0), bone=f"f{k}_body"))
    return {"name": "flyingfish", "zh": "飛魚", "ppm": 180, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"swim": swim}, "motion": {"kind": "swim", "body": 0.25}}


# ------------------------------------------------------------------ 溪裡的、岸邊的

EEL_WAVE_M = 0.5  # 鰻身上一個波長多長（公尺）＝模型 S 形兩個彎的長度【假設】


def eel():
    # 鱸鰻：最大 母 200、公 70 cm；背側褐色、布滿不規則的黃綠色斑塊，腹部乳白（臺灣魚類資料庫、FishBase）。畫 0.8 m【假設：常見體長查無】
    pal = {"body": "#8a7440", "blotch": "#2e2616", "belly": "#e9e4cf", "fin": "#6e5c32", "eye": "#0a0a0a"}
    paint = [{"c": "blotch", "faces": TOP_SIDES, "speckle": 0.4}, {"c": "belly", "faces": ("-y",)}]
    parts, bones, slither = [], {}, []
    segs = [(0.13, 0.05, 25), (0.14, 0.055, -35), (0.14, 0.055, 35), (0.14, 0.05, -35), (0.13, 0.04, 30), (0.1, 0.025, -10)]
    x, z, heading = 0.0, 0.2, 180.0
    for k, (ln, th, turn) in enumerate(segs):
        heading += turn
        dx, dz = math.sin(math.radians(heading)), math.cos(math.radians(heading))
        parts.append(box(f"seg{k}", (th * 0.8, th, ln + th * 0.5), (x + dx * ln / 2, 0.06, z + dz * ln / 2), "body", paint,
                         rot=(0, heading, 0), bone=f"seg{k}"))
        parts.append(box(f"fin{k}", (0.006, th * 0.25, ln), (x + dx * ln / 2, 0.06 + th * 0.6, z + dz * ln / 2), "fin",
                         rot=(0, heading, 0), bone=f"seg{k}"))
        # 同 shapes.py 的蛇：每一節從前端擺、一節比一節晚，彎曲從頭往尾巴傳
        bones[f"seg{k}"] = bone((x, 0.06, z), f"seg{k - 1}" if k else "root")
        slither.append(swing(f"seg{k}", "y", 12, -k / len(segs)))
        x, z = x + dx * ln, z + dz * ln
    parts.append(box("head", (0.045, 0.045, 0.08), (0, 0.06, 0.23), "body",
                     [eye_rule((0.55, 0.8), (0.5, 0.85)), {"c": "belly", "faces": ("-y",)}]))
    return {"name": "eel", "zh": "鰻（鱸鰻）", "ppm": 180, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"swim": slither}, "motion": {"kind": "wave", "wave": EEL_WAVE_M}}


def shrimp():
    # 溪蝦（沼蝦類）：貪食沼蝦的體長、外觀查無；大和沼蝦只有 25–35 mm（英文維基）→ 畫 0.08、灰褐、
    # 第二對步足特別長【假設：照片目測】。畫四隻＝一群
    pal = {"body": "#7a8064", "band": "#4a4e3c", "leg": "#9a9c80", "claw": "#3f4a5a", "eye": "#0a0a0a", "tail": "#8a9070"}
    parts, bones, swim = [], {}, []
    for k, (x, z, yaw) in enumerate([(0.0, 0.05, 0), (-0.1, -0.04, 25), (0.11, -0.06, -30), (0.02, -0.16, 10)]):
        c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))

        def put(name, size, fwd, up, color, paint=(), side=0, bone=None):
            return box(f"p{k}_{name}", size, (x + s * fwd + c * side, up, z + c * fwd - s * side), color, paint,
                       rot=(0, yaw, 0), bone=bone)
        parts += [
            put("thorax", (0.016, 0.018, 0.03), 0.015, 0.02, "body", [eye_rule((0.7, 1), (0.5, 0.9))]),
            put("abdomen", (0.013, 0.014, 0.035), -0.016, 0.018, "body", [{"c": "band", "bands": ("z", 0.008, 0.35)}],
                bone=f"p{k}_tail"),
            put("fan", (0.02, 0.004, 0.012), -0.04, 0.014, "tail", bone=f"p{k}_tail"),
            put("rostrum", (0.003, 0.004, 0.018), 0.038, 0.027, "band"),
            put("arm_l", (0.004, 0.004, 0.05), 0.045, 0.01, "leg", [{"c": "claw", "z": (0.7, 1)}], side=-0.012),
            put("arm_r", (0.004, 0.004, 0.05), 0.045, 0.01, "leg", [{"c": "claw", "z": (0.7, 1)}], side=0.012),
        ]
        # 腹部連尾扇上下擺，每隻錯開【假設；擺多快借魚的算法】
        bones[f"p{k}_tail"] = bone((x, 0.02, z))
        swim.append(swing(f"p{k}_tail", "x", 15, k * 0.37))
    return {"name": "shrimp", "zh": "溪蝦", "ppm": 500, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"swim": swim}, "motion": {"kind": "swim", "body": 0.08}}


def shorecrab():
    # 岸邊的方蟹類：體型、體色的文獻沒查到 → 頭胸甲寬約 5 cm、近方形、墨綠帶淺色細紋【假設：照片目測】
    pal = {"shell": "#3a4a34", "line": "#a9b88a", "belly": "#d9d2b8", "leg": "#4a5a3c", "joint": "#8a9a6a",
           "claw": "#7a4a3a", "claw_tip": "#e6dcc8", "eye": "#0a0a0a", "stalk": "#6a7a52"}
    parts = [box("carapace", (0.055, 0.02, 0.045), (0, 0.025, 0), "shell",
                 [{"c": "line", "faces": ("+y",), "bands": ("z", 0.008, 0.25)}, {"c": "belly", "faces": ("-y",)}])]
    parts += pair(box("eye_stalk", (0.005, 0.01, 0.005), (-0.018, 0.04, 0.02), "stalk", [{"c": EYE, "y": (0.5, 1)}]))
    bones, walk = {}, []
    for k, (z, rx) in enumerate(((0.012, 20), (0.0, 5), (-0.012, -12), (-0.02, -30))):
        up, knee = limb(f"leg{k}_a", (-0.025, 0.022, z), 0.03, (0.008, 0.008), "leg", rz=82, rx=rx,
                        paint=[{"c": "joint", "y": (0.8, 1)}], bone=f"leg{k}")
        down, _ = limb(f"leg{k}_b", knee, knee[1] + 0.002, (0.006, 0.006), "leg", rz=172, bone=f"leg{k}")
        parts += pair(up) + pair(down)
        # 同 shapes.py 的椰子蟹：相鄰、對面的腳輪流前後划，划回去時抬起
        bones[f"leg{k}"] = bone((-0.025, 0.022, z), pair=True)
        ph = 0.5 * (k % 2)
        walk += [swing(f"leg{k}", "y", 14, ph, 0.5), swing(f"leg{k}", "z", 8, ph + 0.25, 0.5)]
    parts += pair(box("claw", (0.018, 0.018, 0.025), (-0.022, 0.016, 0.034), "claw", [{"c": "claw_tip", "z": (0.65, 1)}]))
    # 【已知不符】方蟹是橫著走的；遊戲裡所有動物都朝頭的方向移動，這裡沒有另外處理
    return {"name": "shorecrab", "zh": "螃蟹（方蟹）", "ppm": 520, "palette": pal, "parts": parts,
            "bones": bones, "tracks": {"walk": walk}, "motion": {"kind": "legs", "hip": 0.022}}


def all_models():
    return [
        bear(), leopard_cat(), cat(), dog(), hare(), horse(),
        cattle("cattle_bull", "黃牛（公）", "cattle_bull", bull=True),
        cattle("cattle_cow", "黃牛（母、小牛）", "cattle_cow", bull=False),
        pangolin(), pangolin_ball(), myna(), myna_perch(), frog(), bee(),
        turtle(), puffer(), squid(), dolphin(), flyingfish(), eel(), shrimp(), shorecrab(),
    ]
