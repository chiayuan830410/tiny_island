# 每一種動物長什麼樣子：部件（方塊）的尺寸、位置與顏色。build.py 讀這份資料產生模型與貼圖。
# 單位一律公尺、角度一律度。x 左右、y 上下（腳底＝0）、z 前後（頭朝 +z）。
# 體型數字的出處寫在 SIZE 表每一行後面（完整網址在 SPEC 附錄 C「動物的體型與外觀」）；
# 【假設】＝查無文獻，照片目測或照比例推的。
#
# 畫哪一個體：公母有各自模型的，各照成年公、成年母的大小畫；
# 其餘（公母共用、幼體專用的模型）一律照「成年母」的大小畫，遊戲再依個體的體重縮放
# （island_animals/life.lua：長度比＝體重比的立方根）。
import copy
import math

import numpy as np


def _rot(rx, rz):
    ax, az = math.radians(rx), math.radians(rz)
    mx = np.array([[1, 0, 0], [0, math.cos(ax), -math.sin(ax)], [0, math.sin(ax), math.cos(ax)]])
    mz = np.array([[math.cos(az), -math.sin(az), 0], [math.sin(az), math.cos(az), 0], [0, 0, 1]])
    return mx @ mz


def box(name, size, pos, color, paint=(), rot=(0, 0, 0), pivot=None, ornament=False):
    """一個方塊。size＝(左右, 上下, 前後)；pos＝中心；rot＝繞 (x, y, z) 轉幾度，繞 pivot（沒給＝中心）。
    ornament：不算進身高（角、鬃毛、雞冠——點選框與身高只看身體）"""
    p = {"name": name, "size": tuple(size), "pos": tuple(pos), "color": color, "paint": list(paint),
         "rot": tuple(rot)}
    if pivot is not None:
        p["pivot"] = tuple(pivot)
    if ornament:
        p["ornament"] = True
    return p


def limb(name, base, length, thick, color, rx=0, rz=0, paint=(), ornament=False):
    """從 base 長出去的一根（腿、脖子、尾巴、角）：沒轉之前朝正上方。
    rx 正＝往前倒、rz 正＝往 −x 倒。回傳 (部件, 末端的位置)"""
    b = np.array(base, dtype=float)
    part = box(name, (thick[0], length, thick[1]), (b[0], b[1] + length / 2, b[2]), color, paint,
               rot=(rx, 0, rz), pivot=tuple(b), ornament=ornament)
    return part, tuple(b + _rot(rx, rz) @ np.array([0, length, 0]))


def mirrored(part):
    """左右對稱的另一邊"""
    q = copy.deepcopy(part)
    q["name"] = part["name"] + "_r"
    q["pos"] = (-part["pos"][0], part["pos"][1], part["pos"][2])
    if "pivot" in part:
        q["pivot"] = (-part["pivot"][0], part["pivot"][1], part["pivot"][2])
    q["rot"] = (part["rot"][0], -part["rot"][1], -part["rot"][2])
    for rule in q["paint"]:
        if "x" in rule:
            rule["x"] = (1 - rule["x"][1], 1 - rule["x"][0])
    return q


def pair(part):
    return [part, mirrored(part)]


SIDES = ("+x", "-x")
EYE = "eye"


def eye_rule(z, y, color=EYE):
    return {"c": color, "faces": SIDES, "z": z, "y": y}


# ------------------------------------------------------------------ 體型資料
# 四足動物共用的骨架參數：
#   back_h 肩高（背頂離地）｜trunk 軀幹 (長, 寬, 深)｜leg 腿 (寬, 前後厚)
#   neck (長, 寬, 前後厚, 往前傾幾度；0＝直立、90＝水平往前)
#   head (長, 寬, 高)｜snout 吻 (長, 寬, 高)｜ear (長, 寬, 厚, 往外張幾度, 往後倒幾度)
#   tail (長, 寬, 厚, 角度：180＝垂直往下、90＝水平往後、0＝直立)
SIZE = {
    # 臺灣梅花鹿：體高 公約 90、母約 70 cm，體長 公約 110、母約 95 cm（農業知識入口網）；
    # 肩高 70–90、頭體長約 150、尾約 13 cm（TaiEOL）。頭頸的比例照片目測【假設】
    "deer_stag": dict(back_h=0.90, trunk=(1.05, 0.34, 0.42), leg=(0.09, 0.10),
                      neck=(0.42, 0.16, 0.20, 30), head=(0.20, 0.15, 0.15), snout=(0.12, 0.09, 0.09),
                      ear=(0.13, 0.07, 0.02, 55, 15), tail=(0.13, 0.07, 0.04, 170)),
    "deer_doe": dict(back_h=0.70, trunk=(0.92, 0.28, 0.34), leg=(0.075, 0.085),
                     neck=(0.36, 0.12, 0.15, 30), head=(0.18, 0.125, 0.13), snout=(0.11, 0.075, 0.075),
                     ear=(0.12, 0.065, 0.02, 55, 15), tail=(0.13, 0.06, 0.04, 170)),
    # 山羌：臺灣亞種頭體長 40–70、尾 5–10 cm（TaiEOL、玉山國家公園）；肩高臺灣亞種查無，
    # 全種 43–45 cm（ADW），臺灣亞種體型較小 → 公 0.43、母 0.40【假設】
    "muntjac_buck": dict(back_h=0.43, trunk=(0.44, 0.18, 0.21), leg=(0.05, 0.055),
                         neck=(0.16, 0.09, 0.11, 50), head=(0.12, 0.09, 0.09), snout=(0.07, 0.055, 0.055),
                         ear=(0.07, 0.045, 0.015, 45, 10), tail=(0.08, 0.05, 0.03, 165)),
    "muntjac_doe": dict(back_h=0.40, trunk=(0.41, 0.165, 0.195), leg=(0.045, 0.05),
                        neck=(0.15, 0.08, 0.10, 50), head=(0.115, 0.085, 0.085), snout=(0.065, 0.05, 0.05),
                        ear=(0.07, 0.045, 0.015, 45, 10), tail=(0.08, 0.05, 0.03, 165)),
    # 臺灣野豬：頭體長 90–180、尾 13–20 cm（TaiEOL、臺北動物園）；肩高臺灣亞種查無，
    # 用日本野豬實測 公約 58、母約 54 cm（J-STAGE 1986，只看到摘要）→ 公 0.62、母 0.56【假設：公 90 kg 略大於日本樣本】
    "boar_m": dict(back_h=0.62, trunk=(0.86, 0.34, 0.40), leg=(0.09, 0.10),
                   neck=(0.15, 0.27, 0.32, 88), head=(0.23, 0.21, 0.23), snout=(0.19, 0.11, 0.115),
                   ear=(0.11, 0.08, 0.02, 25, 10), tail=(0.18, 0.03, 0.03, 175)),
    "boar_f": dict(back_h=0.56, trunk=(0.76, 0.30, 0.355), leg=(0.08, 0.09),
                   neck=(0.13, 0.24, 0.285, 88), head=(0.205, 0.185, 0.20), snout=(0.17, 0.10, 0.10),
                   ear=(0.10, 0.075, 0.02, 25, 10), tail=(0.16, 0.03, 0.03, 175)),
    # 桃園豬：成年體尺查無。畜試所 7 月齡母豬（59.9 kg）體長 92.1、體高 46.1、胸深 28.1 cm，
    # 依體重比的立方根放大到成年母 95 kg → 體長約 107、體高約 54 cm【推算】
    "pig": dict(back_h=0.54, trunk=(0.90, 0.38, 0.34), leg=(0.09, 0.10),
                neck=(0.12, 0.30, 0.32, 92), head=(0.21, 0.24, 0.23), snout=(0.10, 0.13, 0.12),
                ear=(0.17, 0.14, 0.02, 100, -25), tail=(0.25, 0.03, 0.03, 178)),
    # 臺灣黑山羊：1 歲體長 50–55、體高 45–47 cm、20–25 kg（養羊協會）；花蓮品系成熟體高 50–60 cm（只看到摘要）
    # → 成年母（28 kg）體高 0.52、公（35 kg）0.58【推算】
    "goat_billy": dict(back_h=0.58, trunk=(0.62, 0.24, 0.29), leg=(0.06, 0.07),
                       neck=(0.23, 0.11, 0.14, 35), head=(0.15, 0.11, 0.12), snout=(0.09, 0.075, 0.075),
                       ear=(0.10, 0.05, 0.015, 95, 0), tail=(0.10, 0.05, 0.03, 35)),
    "goat_nanny": dict(back_h=0.52, trunk=(0.57, 0.22, 0.27), leg=(0.055, 0.065),
                       neck=(0.21, 0.09, 0.12, 35), head=(0.14, 0.10, 0.11), snout=(0.085, 0.07, 0.07),
                       ear=(0.10, 0.05, 0.015, 95, 0), tail=(0.10, 0.05, 0.03, 35)),
    # 臺灣水牛（沼澤型）：成熟肩高 公 130、母 127 cm，體長 公 143、母 137 cm（畜試所，只看到摘要；
    # 旁證：菲律賓沼澤型 124–137 cm，Cockrill 1977）。公母體型沒有顯著差異 → 共用一個模型，照母的畫
    "buffalo": dict(back_h=1.27, trunk=(1.40, 0.62, 0.72), leg=(0.16, 0.18),
                    neck=(0.38, 0.32, 0.42, 82), head=(0.34, 0.26, 0.26), snout=(0.20, 0.20, 0.17),
                    ear=(0.17, 0.10, 0.025, 92, 0), tail=(0.80, 0.045, 0.045, 178)),
}

# 上表之外的尺寸（公尺）
EXTRA = {
    "deer_antler_beam": 0.50,      # 公鹿角長約半公尺、典型四尖（農業知識入口網）
    "muntjac_antler": 0.07,        # 山羌角約 7 cm（玉山國家公園，只看到摘要；Wikipedia：通常 10 cm 以下）
    "muntjac_pedicel": 0.06,       # 角柄【假設：長度查無，照片目測與角差不多長】
    "muntjac_tusk": 0.025,         # 公山羌上犬齒露出 2.5–5 cm（ADW）取下緣
    "boar_tusk": 0.06,             # 公山豬獠牙露出【假設：長度查無】
    "goat_horn_billy": 0.16, "goat_horn_nanny": 0.10,  # 角長 8–16 cm、公母都有（花蓮品系，只看到摘要）
    "goat_beard_billy": 0.07, "goat_beard_nanny": 0.04,  # 成熟公母都有鬚（農業知識入口網）；長度【假設】
    "buffalo_horn_half_span": 0.55,  # 水牛角：頭側到角尖的水平距離【假設：角展查無】
}

PAL = {
    "deer": {"coat": "#b06a35", "back": "#6e3f20", "belly": "#efe3cc", "spot": "#f6efe0", "leg": "#b98a58",
             "hoof": "#2b2320", "nose": "#2a2220", "eye": "#15110f", "ear_in": "#e9d6c0", "rump": "#f7f2e6",
             "rump_edge": "#2a211c", "antler": "#cdb98d", "antler_tip": "#efe6cf", "mane": "#7a4a28"},
    "muntjac": {"coat": "#9a5b2b", "back": "#7c4420", "belly": "#e6d2b4", "leg": "#5b3a24", "hoof": "#231c19",
                "nose": "#2a2220", "eye": "#15110f", "ear_in": "#e2c9a8", "under_tail": "#f6f0e4",
                "face_line": "#241a15", "pedicel": "#7c4420", "antler": "#cdb98d", "tusk": "#f3efe2"},
    "boar": {"coat": "#3b302a", "back": "#2a221e", "belly": "#5a4a3f", "leg": "#241d1a", "hoof": "#151210",
             "nose": "#6b5850", "eye": "#0e0c0b", "ear_in": "#5a4a3f", "mane": "#1b1614", "tusk": "#efe9d8",
             "cheek": "#6e6258"},
    "piglet": {"coat": "#8a623c", "back": "#6b4a2c", "belly": "#d9c09a", "leg": "#6b4a2c", "hoof": "#2a211c",
               "nose": "#6b5850", "eye": "#0e0c0b", "ear_in": "#b08a62", "stripe": "#e2cfa4"},
    "pig": {"coat": "#3d3c40", "back": "#343337", "belly": "#47454a", "leg": "#343337", "hoof": "#161517",
            "nose": "#1c1b1e", "eye": "#0a0a0b", "ear_in": "#2c2b2f", "wrinkle": "#1f1e22", "teat": "#5e5358"},
    "goat": {"coat": "#2c2927", "back": "#232120", "belly": "#363230", "leg": "#232120", "hoof": "#0f0e0d",
             "nose": "#3a3432", "eye": "#c9a24a", "ear_in": "#4a403c", "horn": "#6a6258", "horn_tip": "#a59c8c",
             "beard": "#171514"},
    "buffalo": {"coat": "#55585c", "back": "#484b4f", "belly": "#5f6266", "leg": "#6c6f72", "sock": "#a9aaa6",
                "hoof": "#1b1b1c", "nose": "#26272a", "eye": "#0c0c0d", "ear_in": "#7a7c7e", "horn": "#2c2d30",
                "horn_tip": "#8a8a84", "chevron": "#d8d8d2", "tuft": "#1e1f21"},
}


def quadruped(name, zh, ppm, palette, g, paint=None):
    """頭、頸、軀幹、四條腿、耳、尾。回傳 (模型, 幾個定位點)——角、獠牙、鬃毛由各物種自己加"""
    paint = paint or {}
    length, width, depth = g["trunk"]
    back = g["back_h"]
    lw, lt = g["leg"]
    leg_len = back - depth + 0.04
    parts = [box("trunk", (width, depth, length), (0, back - depth / 2, 0), "coat", paint.get("trunk", ()))]
    leg_x, leg_z = width / 2 - lw / 2, length / 2 - lt / 2 - length * 0.03
    for tag, z in (("front", leg_z), ("hind", -leg_z)):
        parts += pair(box(f"leg_{tag}", (lw, leg_len, lt), (-leg_x, leg_len / 2, z), "leg",
                          paint.get("leg", [{"c": "hoof", "y": (0, 0.09)}])))
    nl, nw, nt, lean = g["neck"]
    neck_base = (0, back - nt * 0.75, length / 2 - nt * 0.45)
    neck, neck_end = limb("neck", neck_base, nl, (nw, nt), "coat", rx=lean, paint=paint.get("neck", ()))
    parts.append(neck)
    hl, hw, hh = g["head"]
    head_c = (0, neck_end[1] + hh * 0.12, neck_end[2] + hl * 0.22)
    parts.append(box("head", (hw, hh, hl), head_c, "coat", paint.get("head", [eye_rule((0.5, 0.75), (0.5, 0.8))])))
    sl, sw, sh = g["snout"]
    snout_c = (0, head_c[1] - hh / 2 + sh / 2 + g.get("snout_lift", 0.0), head_c[2] + hl / 2 + sl / 2 - 0.004)
    parts.append(box("snout", (sw, sh, sl), snout_c, "coat",
                     paint.get("snout", [{"c": "nose", "faces": ("+z",)}, {"c": "nose", "z": (0.8, 1), "y": (0.5, 1)}])))
    if g.get("ear"):
        el, ew, et, splay, back_tilt = g["ear"]
        ear, _ = limb("ear", (-hw / 2 + 0.012, head_c[1] + hh / 2 - 0.02, head_c[2] - hl * 0.32), el, (ew, et),
                      "coat", rx=-back_tilt, rz=splay, paint=paint.get("ear", [{"c": "ear_in", "faces": ("+z",)}]))
        parts += pair(ear)
    tl, tw, tt, tail_rx = g["tail"]
    tail, tail_end = limb("tail", (0, back - 0.03, -length / 2 + tt / 2), tl, (tw, tt), "coat", rx=-tail_rx,
                          paint=paint.get("tail", ()))
    parts.append(tail)
    model = {"name": name, "zh": zh, "ppm": ppm, "palette": palette, "parts": parts}
    anchors = {"head": head_c, "head_size": (hw, hh, hl), "snout": snout_c, "snout_size": (sw, sh, sl),
               "neck_base": neck_base, "neck_end": neck_end, "tail_end": tail_end,
               "back": back, "trunk": (length, width, depth), "leg": (lw, lt, leg_len, leg_x, leg_z)}
    return model, anchors


# ------------------------------------------------------------------ 梅花鹿

DEER_PAINT = {
    "trunk": [
        {"c": "belly", "y": (0, 0.2), "faces": SIDES}, {"c": "belly", "faces": ("-y",)},
        {"c": "spot", "faces": SIDES, "y": (0.38, 0.95), "speckle": 0.17},   # 夏毛：背側與體側的白斑
        {"c": "spot", "faces": ("+y",), "speckle": 0.13},
        {"c": "back", "faces": ("+y",), "x": (0.4, 0.6)},                    # 背中線一條深色
        {"c": "rump_edge", "faces": ("-z",), "y": (0.3, 1)},                 # 臀斑：白底、黑邊
        {"c": "rump", "faces": ("-z",), "y": (0.36, 0.92), "x": (0.12, 0.88)},
        {"c": "rump", "faces": SIDES, "z": (0, 0.04), "y": (0.45, 0.9)},
    ],
    "neck": [{"c": "belly", "faces": ("+z",), "y": (0, 0.6)}],
    "head": [eye_rule((0.55, 0.75), (0.5, 0.8)), {"c": "back", "faces": ("+y",), "x": (0.3, 0.7), "z": (0, 0.6)}],
    "snout": [{"c": "belly", "faces": ("-y",)}, {"c": "nose", "faces": ("+z",), "y": (0.35, 1)},
              {"c": "nose", "faces": ("+y",), "z": (0.75, 1)}],
    "leg": [{"c": "hoof", "y": (0, 0.08)}],
    "tail": [{"c": "rump", "faces": ("-z", "+x", "-x", "-y")}, {"c": "rump_edge", "faces": ("+z",)}],
}


def deer(name, zh, antlers):
    m, a = quadruped(name, zh, 36, PAL["deer"], SIZE[name], DEER_PAINT)
    if antlers:
        hx, hy, hz = a["head"]
        hw, hh, hl = a["head_size"]
        t = (0.028, 0.028)
        base = (-hw * 0.3, hy + hh / 2 - 0.01, hz - hl * 0.2)
        beam = EXTRA["deer_antler_beam"]
        # 主幹分兩段（先往外往後、再往上往前收），眉叉、第二叉、頂端再分一叉：成年公鹿通常四尖
        lower, mid = limb("antler_a", base, beam * 0.5, t, "antler", rx=-32, rz=32, ornament=True)
        upper, tip = limb("antler_b", mid, beam * 0.5, t, "antler", rx=-2, rz=10, ornament=True,
                          paint=[{"c": "antler_tip", "y": (0.75, 1)}])
        brow, _ = limb("antler_brow", base, beam * 0.26, (0.022, 0.022), "antler", rx=58, rz=18, ornament=True,
                       paint=[{"c": "antler_tip", "y": (0.6, 1)}])
        trez, _ = limb("antler_trez", mid, beam * 0.28, (0.022, 0.022), "antler", rx=48, rz=25, ornament=True,
                       paint=[{"c": "antler_tip", "y": (0.6, 1)}])
        back, _ = limb("antler_back", (mid[0] + (tip[0] - mid[0]) * 0.55, mid[1] + (tip[1] - mid[1]) * 0.55,
                                       mid[2] + (tip[2] - mid[2]) * 0.55), beam * 0.2, (0.022, 0.022), "antler",
                       rx=-50, rz=-10, ornament=True, paint=[{"c": "antler_tip", "y": (0.6, 1)}])
        for p in (lower, upper, brow, trez, back):
            m["parts"] += pair(p)
    return m


# ------------------------------------------------------------------ 山羌

MUNTJAC_PAINT = {
    "trunk": [{"c": "belly", "faces": ("-y",)}, {"c": "belly", "faces": SIDES, "y": (0, 0.12)},
              {"c": "back", "faces": ("+y",)}, {"c": "back", "faces": SIDES, "y": (0.8, 1)}],
    "neck": [{"c": "belly", "faces": ("+z",), "y": (0.3, 1)}],
    "leg": [{"c": "hoof", "y": (0, 0.08)}],
    "tail": [{"c": "under_tail", "faces": ("-z", "+x", "-x", "-y")}, {"c": "back", "faces": ("+z",)}],
    "snout": [{"c": "nose", "faces": ("+z",), "y": (0.35, 1)}, {"c": "nose", "faces": ("+y",), "z": (0.7, 1)},
              {"c": "belly", "faces": ("-y",)}],
}


def muntjac(name, zh, male, fawn=False):
    paint = dict(MUNTJAC_PAINT)
    if fawn:
        # 初生的山羌身上布滿白色斑點，約 45 天消失（臺北動物園、玉山國家公園）
        paint["trunk"] = MUNTJAC_PAINT["trunk"] + [{"c": "under_tail", "faces": SIDES + ("+y",), "y": (0.3, 1), "speckle": 0.1}]
    if male:
        # 公的：額頭兩條黑線順著角柄下來，合成 V 字
        paint["head"] = [eye_rule((0.55, 0.8), (0.45, 0.8)),
                         {"c": "face_line", "faces": ("+y",), "x": (0.1, 0.32)},
                         {"c": "face_line", "faces": ("+y",), "x": (0.68, 0.9)},
                         {"c": "face_line", "faces": ("+z",), "x": (0.1, 0.32), "y": (0.4, 1)},
                         {"c": "face_line", "faces": ("+z",), "x": (0.68, 0.9), "y": (0.4, 1)}]
    else:
        # 母的：沒有角，額頭一塊黑色菱形
        paint["head"] = [eye_rule((0.55, 0.8), (0.45, 0.8)),
                         {"c": "face_line", "faces": ("+y",), "x": (0.3, 0.7), "z": (0.2, 1)}]
    m, a = quadruped(name, zh, 80, PAL["muntjac"], SIZE["muntjac_buck" if male else "muntjac_doe"], paint)
    length, width, depth = a["trunk"]
    # 山羌站著的時候臀部比肩高、背是拱的：在後半段背上墊高一塊
    rump_paint = [{"c": "back", "faces": ("+y",)}, {"c": "back", "faces": SIDES, "y": (0.5, 1)}]
    if fawn:
        rump_paint.append({"c": "under_tail", "faces": SIDES + ("+y",), "speckle": 0.1})
    m["parts"].append(box("rump", (width * 0.98, depth * 0.2, length * 0.62),
                          (0, a["back"] + depth * 0.01, -length * 0.18), "coat", rump_paint))
    if male:
        hx, hy, hz = a["head"]
        hw, hh, hl = a["head_size"]
        ped, ped_end = limb("pedicel", (-hw * 0.3, hy + hh / 2 - 0.01, hz - hl * 0.15), EXTRA["muntjac_pedicel"],
                            (0.022, 0.022), "pedicel", rx=-50, rz=12, ornament=True,
                            paint=[{"c": "face_line", "faces": ("+z",)}])
        ant, _ = limb("antler", ped_end, EXTRA["muntjac_antler"], (0.016, 0.016), "antler", rx=-40, rz=-8,
                      ornament=True)
        sx, sy, sz = a["snout"]
        sw, sh, sl = a["snout_size"]
        tusk = box("tusk", (0.008, EXTRA["muntjac_tusk"], 0.01),
                   (-sw / 2 - 0.002, sy - sh / 2 - EXTRA["muntjac_tusk"] / 2 + 0.008, sz + sl * 0.05), "tusk")
        for p in (ped, ant, tusk):
            m["parts"] += pair(p)
    return m


# ------------------------------------------------------------------ 山豬、家豬

def boar_paint(pal_has_stripes):
    trunk = [{"c": "belly", "faces": ("-y",)}, {"c": "belly", "faces": SIDES, "y": (0, 0.15)},
             {"c": "back", "faces": ("+y",)}, {"c": "back", "faces": SIDES, "y": (0.85, 1)}]
    if pal_has_stripes:
        # 小山豬：淺色縱條紋，從肩一路到臀
        trunk += [{"c": "stripe", "faces": SIDES, "y": (0.2, 0.95), "bands": ("y", 0.09, 0.45)},
                  {"c": "stripe", "faces": ("+y",), "bands": ("x", 0.09, 0.45)}]
    return {
        "trunk": trunk,
        "leg": [{"c": "hoof", "y": (0, 0.1)}],
        "head": [eye_rule((0.55, 0.75), (0.6, 0.85))],
        "snout": [{"c": "nose", "faces": ("+z",)}, {"c": "nose", "z": (0.85, 1)}],
        "tail": [{"c": "back", "y": (0.75, 1)}],
    }


def boar(name, zh, size_key, tusks, mane, piglet=False):
    g = SIZE[size_key]
    m, a = quadruped(name, zh, 40, PAL["piglet" if piglet else "boar"], g, boar_paint(piglet))
    length, width, depth = a["trunk"]
    if not piglet:
        # 山豬前重後輕：肩隆起，往臀部低下去
        m["parts"].append(box("shoulder", (width * 0.92, depth * 0.14, length * 0.5),
                              (0, a["back"] + depth * 0.02, length * 0.22), "back"))
        sx, sy, sz = a["snout"]
        sw, sh, sl = a["snout_size"]
        m["parts"] += pair(box("cheek", (0.03, sh * 0.8, sl * 0.5), (-sw / 2 - 0.01, sy, sz - sl * 0.2), "cheek"))
    if mane:
        # 頸背到肩一排豎起的鬃毛
        m["parts"].append(box("mane", (0.03, 0.05, length * 0.62), (0, a["back"] + depth * 0.09 + 0.02, length * 0.2),
                              "mane", ornament=True))
    if tusks:
        sx, sy, sz = a["snout"]
        sw, sh, sl = a["snout_size"]
        tusk, _ = limb("tusk", (-sw / 2 - 0.004, sy - sh * 0.2, sz + sl * 0.12), EXTRA["boar_tusk"], (0.018, 0.018),
                       "tusk", rx=-15, rz=25)
        m["parts"] += pair(tusk)
    return m


def pig():
    g = SIZE["pig"]
    paint = {
        "trunk": [{"c": "back", "faces": ("+y",)}],
        "leg": [{"c": "hoof", "y": (0, 0.12)}],
        # 臉上一道道深皺褶
        "head": [eye_rule((0.55, 0.75), (0.6, 0.85)),
                 {"c": "wrinkle", "faces": ("+x", "-x", "+y"), "bands": ("z", 0.07, 0.3)},
                 {"c": "wrinkle", "faces": ("+z",), "bands": ("y", 0.07, 0.3)}],
        "snout": [{"c": "nose", "faces": ("+z",)}, {"c": "wrinkle", "faces": ("+x", "-x", "+y"), "bands": ("z", 0.05, 0.35)}],
        "ear": [],
    }
    m, a = quadruped("pig", "豬（桃園豬）", 40, PAL["pig"], g, paint)
    length, width, depth = a["trunk"]
    lw, lt, leg_len, leg_x, leg_z = a["leg"]
    belly_bottom = 0.10  # 垂腹離地【假設：照片上幾乎貼地】
    belly_top = a["back"] - depth + 0.02
    # 垂腹：肚子在前後腿之間往下墜；背往下凹（肩與臀各墊高一塊，中間就凹了）
    m["parts"].append(box("belly", (width * 1.04, belly_top - belly_bottom, length * 0.56),
                          (0, (belly_top + belly_bottom) / 2, -length * 0.02), "belly",
                          [{"c": "teat", "faces": ("-y",), "bands": ("z", 0.1, 0.25), "x": (0.2, 0.8)}]))
    for tag, z in (("shoulder", length * 0.33), ("rump", -length * 0.33)):
        m["parts"].append(box(tag, (width * 0.94, depth * 0.16, length * 0.32), (0, a["back"] + depth * 0.03, z), "back"))
    return m


# ------------------------------------------------------------------ 山羊

def goat(name, zh, size_key, horn, beard):
    g = SIZE[size_key]
    paint = {
        "trunk": [{"c": "belly", "faces": ("-y",)}, {"c": "back", "faces": ("+y",)}],
        "leg": [{"c": "hoof", "y": (0, 0.09)}],
        "head": [eye_rule((0.55, 0.78), (0.5, 0.82))],
        "snout": [{"c": "nose", "faces": ("+z",), "y": (0.3, 1)}],
    }
    m, a = quadruped(name, zh, 64, PAL["goat"], g, paint)
    hx, hy, hz = a["head"]
    hw, hh, hl = a["head_size"]
    if horn:
        # 角往後上方彎（分兩段）
        h1, mid = limb("horn_a", (-hw * 0.28, hy + hh / 2 - 0.01, hz - hl * 0.25), horn * 0.55, (0.03, 0.035),
                       "horn", rx=-25, rz=8, ornament=True)
        h2, _ = limb("horn_b", mid, horn * 0.45, (0.022, 0.026), "horn", rx=-65, rz=14, ornament=True,
                     paint=[{"c": "horn_tip", "y": (0.5, 1)}])
        m["parts"] += pair(h1) + pair(h2)
    if beard:
        sx, sy, sz = a["snout"]
        sw, sh, sl = a["snout_size"]
        m["parts"].append(box("beard", (0.03, beard, 0.03), (0, sy - sh / 2 - beard / 2 + 0.01, sz - sl * 0.3), "beard"))
    return m


# ------------------------------------------------------------------ 水牛

def buffalo(name, zh, calf):
    g = SIZE["buffalo"]
    paint = {
        "trunk": [{"c": "belly", "faces": ("-y",)}, {"c": "back", "faces": ("+y",)},
                  ],
        "neck": [{"c": "chevron", "faces": ("+z",), "bands": ("y", 0.19, 0.3)},
                 {"c": "chevron", "faces": SIDES, "z": (0.72, 1), "bands": ("y", 0.19, 0.3)}],
        "leg": [{"c": "sock", "y": (0, 0.42)}, {"c": "hoof", "y": (0, 0.09)}],   # 四肢下半段顏色淺
        "head": [eye_rule((0.5, 0.7), (0.55, 0.8))],
        "snout": [{"c": "nose", "faces": ("+z",)}, {"c": "nose", "z": (0.8, 1)}],
        "tail": [{"c": "tuft", "y": (0.78, 1)}],
    }
    m, a = quadruped(name, zh, 24, PAL["buffalo"], g, paint)
    length, width, depth = a["trunk"]
    # 肩峰：肩比腰臀高一點
    m["parts"].append(box("withers", (width * 0.7, depth * 0.1, length * 0.3), (0, a["back"] + depth * 0.02, length * 0.3),
                          "back"))
    if not calf:
        hx, hy, hz = a["head"]
        hw, hh, hl = a["head_size"]
        span = EXTRA["buffalo_horn_half_span"]
        # 大彎角：貼著頭頂往兩側平伸，再往後往上彎成新月形（三段）
        seg = span * 0.5
        h1, p1 = limb("horn_a", (-hw / 2 + 0.02, hy + hh / 2 - 0.05, hz - hl * 0.3), seg, (0.12, 0.11), "horn",
                      rx=-10, rz=84, ornament=True)
        h2, p2 = limb("horn_b", p1, seg, (0.10, 0.09), "horn", rx=-38, rz=58, ornament=True)
        h3, _ = limb("horn_c", p2, seg * 0.8, (0.07, 0.065), "horn", rx=-50, rz=12, ornament=True,
                     paint=[{"c": "horn_tip", "y": (0.45, 1)}])
        m["parts"] += pair(h1) + pair(h2) + pair(h3)
    return m


# ------------------------------------------------------------------ 雞

# 站高與體長：土雞查無。紅原雞全長 公 65–78（含尾羽，尾最長約 28）、母 41–46 cm（ADW、All About Birds）
# → 站高（頭頂離地，冠不算）公 0.45、母 0.36【假設：照片目測】。
# 外觀：單冠、腳脛鉛色或黑色、喙黑；公雞冠大鮮紅、羽色紅褐與金黃交雜、尾羽黑或深青；
# 母雞淺褐黃色、冠小（農業知識入口網，只看到摘要，講的是現代選育的土雞；1700 年的雞長相查無）。
# 小雞的絨羽顏色查無 → 不另做模型，用母雞的模型縮小
CHICKEN = {
    # body (長, 寬, 高)
    "rooster": dict(stand=0.45, body=(0.26, 0.16, 0.17), leg=0.13, neck=0.14, head=0.065, tail=0.22, comb=0.045),
    "hen": dict(stand=0.36, body=(0.23, 0.15, 0.15), leg=0.10, neck=0.09, head=0.055, tail=0.11, comb=0.018),
}
CHICKEN_PAL = {
    "rooster": {"body": "#7a2f1a", "breast": "#1f2422", "neck": "#d9922b", "head": "#c8651f", "wing": "#5c2414",
                "tail": "#16302a", "tail_hi": "#2f5a4a", "comb": "#c9201f", "beak": "#2a2623", "leg": "#55565a",
                "eye": "#111111"},
    "hen": {"body": "#b08a52", "breast": "#c9a56a", "neck": "#b98a4a", "head": "#b98a4a", "wing": "#8f6a3c",
            "tail": "#5c4330", "tail_hi": "#6e533a", "comb": "#c9413a", "beak": "#2a2623", "leg": "#55565a",
            "eye": "#111111", "fleck": "#6e4f2c"},
}


def chicken(name, zh):
    c, pal = CHICKEN[name], CHICKEN_PAL[name]
    bl, bw, bh = c["body"]
    leg = c["leg"]
    parts = []
    body_paint = [{"c": "breast", "z": (0.72, 1)}, {"c": "breast", "faces": ("-y",)}]
    if "fleck" in pal:
        body_paint.append({"c": "fleck", "faces": ("+x", "-x", "+y"), "speckle": 0.16})
    parts.append(box("body", (bw, bh, bl), (0, leg + bh / 2, 0), "body", body_paint, rot=(-12, 0, 0)))
    parts += pair(box("wing", (0.015, bh * 0.6, bl * 0.62), (-bw / 2 - 0.006, leg + bh * 0.58, -bl * 0.05), "wing",
                      rot=(-12, 0, 0)))
    for p in pair(box("leg", (0.016, leg + 0.02, 0.016), (-bw * 0.22, (leg + 0.02) / 2, 0.0), "leg")):
        parts.append(p)
    parts += pair(box("foot", (0.03, 0.01, 0.055), (-bw * 0.22, 0.005, 0.02), "leg"))
    neck_base = (0, leg + bh * 0.62, bl * 0.36)
    neck, neck_end = limb("neck", neck_base, c["neck"] + bh * 0.3, (bw * 0.5, bw * 0.5), "neck", rx=18)
    parts.append(neck)
    hs = c["head"]
    head_c = (0, c["stand"] - hs / 2, neck_end[2] + hs * 0.1)
    parts.append(box("head", (hs * 0.9, hs, hs * 1.1), head_c, "head", [eye_rule((0.45, 0.8), (0.4, 0.8))]))
    parts.append(box("beak", (hs * 0.35, hs * 0.3, hs * 0.55), (0, head_c[1] - hs * 0.1, head_c[2] + hs * 0.8), "beak"))
    if c["comb"] > 0:
        parts.append(box("comb", (0.012, c["comb"], hs * 0.95), (0, head_c[1] + hs / 2 + c["comb"] / 2 - 0.003, head_c[2]),
                         "comb", ornament=True))
        parts.append(box("wattle", (hs * 0.45, c["comb"] * 0.9, 0.012),
                         (0, head_c[1] - hs / 2 - c["comb"] * 0.35, head_c[2] + hs * 0.35), "comb"))
    if c["tail"] > 0:
        rise = 50 if name == "rooster" else 35
        tail, tail_end = limb("tail", (0, leg + bh * 0.85, -bl * 0.42), c["tail"], (bw * 0.35, bl * 0.3), "tail",
                              rx=-rise, paint=[{"c": "tail_hi", "faces": ("+x", "-x"), "bands": ("y", 0.06, 0.5)}],
                              ornament=(name == "rooster"))
        parts.append(tail)
        if name == "rooster":
            # 公雞的鐮羽：尾巴頂端再往後垂下一段
            sickle, _ = limb("sickle", tail_end, c["tail"] * 0.55, (bw * 0.3, bl * 0.22), "tail", rx=-140,
                             paint=[{"c": "tail_hi", "faces": ("+x", "-x"), "bands": ("y", 0.06, 0.5)}], ornament=True)
            parts.append(sickle)
    return {"name": name, "zh": zh, "ppm": 120, "palette": pal, "parts": parts}


# ------------------------------------------------------------------ 鳥、狐蝠（在空中：翅膀張開）

def bird():
    # 棕耳鵯：全長 27–29 cm、尾 11–12 cm；頭頂灰、耳羽栗色、背暗棕灰、胸栗褐帶淺色斑點、腹中央白、
    # 尾棕色、嘴黑（TaiEOL、Wikipedia）。翼展查無【假設：約 0.4 m】
    pal = {"body": "#5f574e", "belly": "#e6e2d6", "breast": "#7a5a40", "head": "#9a9c9a", "ear": "#7a3f22",
           "wing": "#4a4038", "tail": "#5a4632", "beak": "#1c1b1a", "eye": "#0d0d0d", "leg": "#2f2622",
           "fleck": "#cfcabb"}
    parts = [
        box("body", (0.075, 0.07, 0.13), (0, 0.05, 0), "body",
            [{"c": "belly", "faces": ("-y",), "z": (0, 0.55)}, {"c": "breast", "z": (0.55, 1), "y": (0, 0.6)},
             {"c": "breast", "faces": ("-y",), "z": (0.55, 1)},
             {"c": "fleck", "faces": SIDES + ("-y", "+z"), "z": (0.55, 1), "y": (0, 0.6), "speckle": 0.25}]),
        box("head", (0.055, 0.055, 0.06), (0, 0.075, 0.085), "head",
            [eye_rule((0.55, 0.8), (0.5, 0.8)), {"c": "ear", "faces": SIDES, "z": (0.1, 0.5), "y": (0.2, 0.7)}]),
        box("beak", (0.014, 0.014, 0.03), (0, 0.07, 0.128), "beak"),
        box("tail", (0.05, 0.012, 0.12), (0, 0.06, -0.12), "tail"),
    ]
    wing, _ = limb("wing", (-0.035, 0.07, 0.0), 0.16, (0.012, 0.10), "wing", rz=80,
                   paint=[{"c": "body", "y": (0, 0.3)}])
    parts += pair(wing)
    parts += pair(box("leg", (0.008, 0.02, 0.008), (-0.018, 0.008, -0.02), "leg"))
    return {"name": "bird", "zh": "鳥（棕耳鵯）", "ppm": 200, "palette": pal, "parts": parts}


def bat():
    # 臺灣狐蝠：頭體長約 20 cm、前臂 12–14 cm、翼展可達約 1 m；暗褐色，頸肩一圈金黃，
    # 吻突出、耳小、沒有尾巴（TaiEOL）
    pal = {"body": "#3a2a20", "mantle": "#d9b46a", "head": "#4a3426", "snout": "#2a1e18", "ear": "#1f1613",
           "wing": "#2a2422", "finger": "#3f3632", "eye": "#0a0a0a", "foot": "#1f1613"}
    parts = [
        box("body", (0.09, 0.08, 0.15), (0, 0.04, -0.03), "body", [{"c": "mantle", "z": (0.72, 1)}]),
        box("head", (0.06, 0.06, 0.06), (0, 0.055, 0.075), "head", [eye_rule((0.5, 0.8), (0.45, 0.8))]),
        box("snout", (0.034, 0.03, 0.04), (0, 0.045, 0.122), "snout"),
    ]
    parts += pair(box("ear", (0.018, 0.03, 0.01), (-0.02, 0.098, 0.06), "ear"))
    inner, elbow = limb("wing_in", (-0.04, 0.06, -0.01), 0.23, (0.008, 0.17), "wing", rz=78,
                        paint=[{"c": "finger", "z": (0.88, 1)}])
    outer, _ = limb("wing_out", elbow, 0.24, (0.008, 0.13), "wing", rz=96,
                    paint=[{"c": "finger", "z": (0.85, 1)}, {"c": "finger", "bands": ("y", 0.08, 0.15)}])
    parts += pair(inner) + pair(outer)
    parts += pair(box("foot", (0.012, 0.012, 0.04), (-0.025, 0.03, -0.12), "foot"))
    return {"name": "bat", "zh": "狐蝠", "ppm": 160, "palette": pal, "parts": parts}


# ------------------------------------------------------------------ 老鼠、蜥蜴、蛇

def rat():
    # 小黃腹鼠（蘭嶼、綠島有分布）：頭體長 12–19、尾 11–19 cm；背濃褐、腹污白、尾褐色（TaiEOL）
    pal = {"body": "#5a4432", "belly": "#d6cfc0", "ear": "#8a6a5a", "nose": "#b08a80", "tail": "#6a5040",
           "foot": "#b89a8a", "eye": "#0a0a0a"}
    parts = [
        box("body", (0.055, 0.05, 0.11), (0, 0.035, 0), "body",
            [{"c": "belly", "faces": ("-y",)}, {"c": "belly", "faces": SIDES, "y": (0, 0.3)}]),
        box("head", (0.04, 0.038, 0.05), (0, 0.032, 0.075), "body",
            [eye_rule((0.4, 0.7), (0.5, 0.85)), {"c": "belly", "faces": ("-y",)}]),
        box("snout", (0.022, 0.02, 0.025), (0, 0.025, 0.11), "body", [{"c": "nose", "faces": ("+z",)}]),
    ]
    parts += pair(box("ear", (0.006, 0.022, 0.02), (-0.02, 0.058, 0.058), "ear"))
    parts += pair(box("leg_front", (0.012, 0.014, 0.018), (-0.02, 0.007, 0.04), "foot"))
    parts += pair(box("leg_hind", (0.014, 0.014, 0.03), (-0.022, 0.007, -0.035), "foot"))
    t1, e1 = limb("tail_a", (0, 0.02, -0.055), 0.09, (0.01, 0.01), "tail", rx=-95)
    t2, _ = limb("tail_b", e1, 0.08, (0.007, 0.007), "tail", rx=-82)
    parts += [t1, t2]
    return {"name": "rat", "zh": "老鼠", "ppm": 260, "palette": pal, "parts": parts}


def lizard():
    # 長尾南蜥：吻肛長 10–14 cm、全長可達 40 cm（尾是吻肛長的兩倍以上）；背褐色、腹黃，
    # 體側一條深褐色縱帶從眼到後肢（香港大學）
    pal = {"body": "#8a6a3c", "side": "#1f1a15", "belly": "#d9d2a8", "head": "#94744a", "leg": "#7a5c34",
           "tail": "#80623a", "eye": "#0a0a0a"}
    side_band = [{"c": "side", "faces": SIDES, "y": (0.4, 0.85)}, {"c": "belly", "faces": ("-y",)},
                 {"c": "belly", "faces": SIDES, "y": (0, 0.3)}]
    parts = [
        box("body", (0.028, 0.02, 0.075), (0, 0.016, 0), "body", side_band),
        box("head", (0.022, 0.017, 0.035), (0, 0.018, 0.053), "head",
            [eye_rule((0.4, 0.7), (0.5, 0.9)), {"c": "belly", "faces": ("-y",)}]),
    ]
    t1, e1 = limb("tail_a", (0, 0.014, -0.035), 0.09, (0.02, 0.016), "tail", rx=-90, paint=side_band)
    t2, e2 = limb("tail_b", (e1[0], e1[1], e1[2]), 0.08, (0.013, 0.011), "tail", rx=-93)
    t3, _ = limb("tail_c", (e2[0], e2[1], e2[2]), 0.06, (0.007, 0.006), "tail", rx=-90)
    parts += [t1, t2, t3]
    for tag, z, rz in (("front", 0.025, 75), ("hind", -0.03, 75)):
        leg, _ = limb(f"leg_{tag}", (-0.012, 0.012, z), 0.028, (0.008, 0.01), "leg", rz=rz, rx=20 if tag == "front" else -20)
        parts += pair(leg)
    return {"name": "lizard", "zh": "蜥蜴（長尾南蜥）", "ppm": 420, "palette": pal, "parts": parts}


def snake():
    # 赤尾青竹絲：全長最大約 90 cm → 畫 0.7 m【假設：取常見大小】；背綠、腹淡黃綠，體側一條白線，
    # 尾背鏽紅，頭寬呈三角形、跟脖子分得很清楚，虹膜磚紅（Snakes of Taiwan）
    pal = {"body": "#3f9a2e", "belly": "#b9d66a", "line": "#f2f2e6", "tail": "#9a4a2c", "head": "#3a8f2a",
           "eye": "#c93a1e"}
    paint = [{"c": "belly", "faces": ("-y",)}, {"c": "line", "faces": SIDES, "y": (0, 0.3)}]
    parts = []
    # 身體一節一節接成 S 形（每節轉一個角度）；數字是 (長, 粗, 往左右轉幾度)
    segs = [(0.11, 0.022, 35), (0.12, 0.026, -40), (0.12, 0.028, 40), (0.12, 0.026, -40), (0.11, 0.02, 30),
            (0.08, 0.012, -10)]
    x, z = 0.0, 0.16
    heading = 180.0  # 從頭後面往尾巴排
    for k, (ln, th, turn) in enumerate(segs):
        heading += turn
        dx, dz = math.sin(math.radians(heading)), math.cos(math.radians(heading))
        cx, cz = x + dx * ln / 2, z + dz * ln / 2
        last = k == len(segs) - 1
        parts.append(box(f"seg{k}", (th, th * 0.85, ln + th * 0.6), (cx, th * 0.425, cz), "tail" if last else "body",
                         [] if last else paint, rot=(0, heading, 0)))
        x, z = x + dx * ln, z + dz * ln
    parts.append(box("head", (0.048, 0.022, 0.055), (0, 0.014, 0.18), "head",
                     [eye_rule((0.45, 0.75), (0.4, 0.9)), {"c": "belly", "faces": ("-y",)}]))
    parts.append(box("muzzle", (0.024, 0.016, 0.02), (0, 0.012, 0.212), "head", [{"c": "belly", "faces": ("-y",)}]))
    return {"name": "snake", "zh": "蛇（赤尾青竹絲）", "ppm": 300, "palette": pal, "parts": parts}


# ------------------------------------------------------------------ 椰子蟹

def crab():
    # 椰子蟹：體長可達 40 cm、腳展最大約 1 m → 畫體長 0.3、腳展約 0.7【假設：取中等個體】；
    # 多數深藍、部分帶紅；第一對是大螯，左螯比右螯大（Wikipedia、ADW；臺灣族群實測查無）
    pal = {"shell": "#3d3a78", "shell_hi": "#5a5aa0", "belly": "#b5774a", "leg": "#3a3570", "joint": "#c07a3c",
           "claw": "#4a4488", "claw_tip": "#1c1a2e", "eye": "#0a0a0a", "stalk": "#c07a3c"}
    parts = [
        box("carapace", (0.14, 0.085, 0.15), (0, 0.085, 0.03), "shell",
            [{"c": "shell_hi", "faces": ("+y",), "speckle": 0.3}, {"c": "belly", "faces": ("-y",)}]),
        box("abdomen", (0.16, 0.09, 0.12), (0, 0.07, -0.1), "shell",
            [{"c": "shell_hi", "faces": ("+y", "-z"), "bands": ("z", 0.04, 0.3)}, {"c": "belly", "faces": ("-y",)}]),
    ]
    parts += pair(box("eye_stalk", (0.012, 0.03, 0.012), (-0.03, 0.135, 0.1), "stalk", [{"c": "eye", "y": (0.5, 1)}]))
    # 三對步足：往外張再往下折
    for k, (z, rx) in enumerate(((0.07, 28), (0.02, 0), (-0.03, -28))):
        up, knee = limb(f"leg{k}_a", (-0.06, 0.09, z), 0.17, (0.03, 0.03), "leg", rz=62, rx=rx,
                        paint=[{"c": "joint", "y": (0.85, 1)}])
        down, _ = limb(f"leg{k}_b", knee, knee[1] + 0.005, (0.022, 0.022), "leg", rz=170,
                       paint=[{"c": "claw_tip", "y": (0.8, 1)}])
        parts += pair(up) + pair(down)
    # 大螯（左大右小）：先往前外伸，再接一塊厚的鉗
    for side, scale in ((-1, 1.35), (1, 1.0)):
        arm, wrist = limb(f"claw_arm{side}", (side * 0.055, 0.07, 0.09), 0.10 * scale, (0.04 * scale, 0.04 * scale),
                          "leg", rx=70, rz=-side * 35, paint=[{"c": "joint", "y": (0.8, 1)}])
        parts.append(arm)
        parts.append(box(f"claw{side}", (0.06 * scale, 0.065 * scale, 0.1 * scale),
                         (wrist[0], max(0.035 * scale, wrist[1] - 0.01), wrist[2] + 0.04 * scale), "claw",
                         [{"c": "claw_tip", "z": (0.75, 1)}, {"c": "claw_tip", "faces": ("+z",)}]))
    return {"name": "crab", "zh": "椰子蟹", "ppm": 140, "palette": pal, "parts": parts}


# ------------------------------------------------------------------ 魚（一個實體＝一群：幾條排在一起）

def one_fish(tag, at, length, height, thick, yaw, body_paint, tail_paint, dorsal=True):
    x, y, z = at
    parts = [box(f"{tag}_body", (thick, height, length * 0.72), (x, y, z), "body", body_paint, rot=(0, yaw, 0))]
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    back = length * 0.46
    parts.append(box(f"{tag}_tail", (thick * 0.4, height * 0.85, length * 0.24), (x - s * back, y, z - c * back),
                     "fin", tail_paint, rot=(0, yaw, 0)))
    front = length * 0.40
    parts.append(box(f"{tag}_head", (thick * 0.8, height * 0.72, length * 0.12), (x + s * front, y - height * 0.02, z + c * front),
                     "body", [eye_rule((0.2, 0.8), (0.45, 0.85))], rot=(0, yaw, 0)))
    if dorsal:
        parts.append(box(f"{tag}_dorsal", (thick * 0.3, height * 0.18, length * 0.35), (x, y + height * 0.58, z - c * length * 0.03),
                         "fin", rot=(0, yaw, 0)))
    return parts


def school(name, zh, ppm, pal, length, height, thick, spots, body_paint, tail_paint):
    parts = []
    for k, (x, y, z, yaw) in enumerate(spots):
        parts += one_fish(f"f{k}", (x, y + height / 2, z), length, height, thick, yaw, body_paint, tail_paint)
    return {"name": name, "zh": zh, "ppm": ppm, "palette": pal, "parts": parts}


def fish():
    # 溪魚（湯鯉）：通常 8–15 cm、最大標準體長 17.9 cm；銀色，尾鰭底色淡、後緣黑邊（FishBase）
    pal = {"body": "#c9d0cf", "back": "#6f7a66", "belly": "#f0f2ee", "fin": "#d9d3b8", "edge": "#1c1c1c", "eye": "#0a0a0a"}
    body = [{"c": "back", "faces": SIDES, "y": (0.68, 1)}, {"c": "back", "faces": ("+y",)},
            {"c": "belly", "faces": SIDES, "y": (0, 0.25)}, {"c": "belly", "faces": ("-y",)}]
    tail = [{"c": "edge", "z": (0, 0.3)}]
    spots = [(0.0, 0.10, 0.06, 0), (-0.09, 0.02, -0.08, 12), (0.10, 0.06, -0.14, -10), (0.02, 0.17, -0.22, 6)]
    return school("fish", "溪魚（湯鯉）", 200, pal, 0.15, 0.05, 0.022, spots, body, tail)


def seafish():
    # 近岸礁區的魚（條紋刺尾鯛）：常見全長 17 cm；橄欖灰、腹面淡到白，身上四道黑色橫帶，
    # 另一道過眼、一道在尾柄（FishBase）
    pal = {"body": "#b9bd9a", "back": "#a3a982", "belly": "#f0efe2", "fin": "#c2c49f", "bar": "#161616", "eye": "#d9b21f"}
    body = [{"c": "back", "faces": SIDES, "y": (0.7, 1)}, {"c": "belly", "faces": SIDES, "y": (0, 0.2)},
            {"c": "bar", "faces": SIDES + ("+y",), "bands": ("z", 0.03, 0.3)}]
    tail = [{"c": "bar", "z": (0.7, 1)}]
    spots = [(0.0, 0.16, 0.10, 0), (-0.13, 0.04, -0.02, 10), (0.12, 0.10, -0.10, -8), (-0.04, 0.26, -0.20, 5),
             (0.08, 0.0, -0.30, -12)]
    return school("seafish", "魚（條紋刺尾鯛）", 180, pal, 0.17, 0.085, 0.024, spots, body, tail)


# ------------------------------------------------------------------ 全部

def all_models():
    return [
        deer("deer_stag", "梅花鹿（公）", antlers=True),
        deer("deer_doe", "梅花鹿（母、幼）", antlers=False),
        muntjac("muntjac_buck", "山羌（公）", male=True),
        muntjac("muntjac_doe", "山羌（母）", male=False),
        muntjac("muntjac_fawn", "山羌（初生）", male=False, fawn=True),
        boar("boar_m", "山豬（公）", "boar_m", tusks=True, mane=True),
        boar("boar_f", "山豬（母）", "boar_f", tusks=False, mane=True),
        boar("boar_piglet", "山豬（小豬）", "boar_f", tusks=False, mane=False, piglet=True),
        pig(),
        goat("goat_billy", "山羊（公）", "goat_billy", EXTRA["goat_horn_billy"], EXTRA["goat_beard_billy"]),
        goat("goat_nanny", "山羊（母）", "goat_nanny", EXTRA["goat_horn_nanny"], EXTRA["goat_beard_nanny"]),
        goat("goat_kid", "山羊（小羊）", "goat_nanny", 0, 0),
        buffalo("buffalo", "水牛", calf=False),
        buffalo("buffalo_calf", "水牛（小牛）", calf=True),
        chicken("rooster", "雞（公）"),
        chicken("hen", "雞（母、小雞）"),
        bird(), bat(), rat(), lizard(), snake(), crab(), fish(), seafish(),
    ]
