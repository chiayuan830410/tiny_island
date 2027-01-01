"""植物貼圖與樹種總覽圖的產生器（用 tools/plantgen.sh 跑，在容器裡）。

貼圖：16×16，照 textures.json 每一筆的 kind（畫法）與參數畫；亂數種子由檔名決定，所以每次產生的一模一樣。
總覽圖：用遊戲自己的樹形與方塊定義（dump.lua 從 island_nodes/plants.lua 讀出來）把每種樹一格一格畫出來。
"""
import json
import math
import random
import subprocess
import sys
import zlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path("/work")
HERE = ROOT / "tools/plantgen"
MOD = ROOT / "game/island_1700/mods/island_nodes"
TEX_DIR = MOD / "textures"
N = 16  # 貼圖邊長（像素）
CLEAR = (0, 0, 0, 0)


def rgb(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


class Tex:
    """一張 16×16 的圖；超出邊界的點左右上下接回來（樹皮、樹葉要能無縫拼接）。"""

    def __init__(self, name, wrap=True):
        self.img = Image.new("RGBA", (N, N), CLEAR)
        self.px = self.img.load()
        self.rng = random.Random(zlib.crc32(name.encode()))
        self.wrap = wrap

    def set(self, x, y, c):
        x, y = math.floor(x + 0.5), math.floor(y + 0.5)  # 四捨五入（round() 遇到 .5 取偶數，直線會斷）
        if self.wrap:
            x, y = x % N, y % N
        elif not (0 <= x < N and 0 <= y < N):
            return
        self.px[x, y] = c

    def get(self, x, y):
        return self.px[x % N, y % N]

    def line(self, x0, y0, x1, y1, c):
        n = int(max(abs(x1 - x0), abs(y1 - y0), 1))
        for i in range(n + 1):
            self.set(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, c)

    def noise(self, colors, weights=None):
        for y in range(N):
            for x in range(N):
                self.px[x, y] = self.rng.choices(colors, weights)[0]


# ------------------------------------------------------------------ 樹皮

def bark_fissure(t, p):
    """縱裂的樹皮：cracks 條裂溝，每條一段一段（run＝一段多長），裂溝旁邊一條亮的稜。"""
    base = [rgb(c) for c in p["base"]]
    t.noise(base, [3, 2, 2])
    # 先拉出直紋：同一欄的顏色偏向一致
    for x in range(N):
        c = t.rng.choice(base)
        for y in range(N):
            if t.rng.random() < 0.45:
                t.px[x, y] = c
    cols = t.rng.sample(range(N), p["cracks"]) if p["cracks"] <= N else list(range(N))
    for x in cols:
        y = t.rng.randrange(N)
        drawn = 0
        while drawn < N:
            run = t.rng.randint(*p["run"])
            for i in range(run):
                t.set(x, y + i, rgb(p["crack"]))
                if t.rng.random() < 0.7:
                    t.set(x + 1, y + i, rgb(p["ridge"]))
            gap = t.rng.randint(1, 3)
            y += run + gap
            drawn += run + gap
            x += t.rng.choice([0, 0, 1, -1])  # 裂溝不是筆直的


def bark_mottle(t, p):
    """光滑、一塊一塊剝落的樹皮：底色上幾塊不規則的淺色斑。"""
    base = [rgb(c) for c in p["base"]]
    t.noise(base, [4, 2, 2])
    patch = [rgb(c) for c in p["patch"]]
    for _ in range(p["patches"]):
        cx, cy = t.rng.randrange(N), t.rng.randrange(N)
        w, h = t.rng.randint(*p["size"]), t.rng.randint(*p["size"]) + 1
        for dy in range(-h, h + 1):
            for dx in range(-w, w + 1):
                if (dx / w) ** 2 + (dy / h) ** 2 <= 1 and t.rng.random() < 0.85:
                    t.set(cx + dx, cy + dy, t.rng.choices(patch, [3, 2])[0])


def bark_rings(t, p):
    """一圈一圈橫紋的幹（葉痕）：每 every 列一條深色的環；dots＝幹上的刺；nuts＝掛著的果。"""
    base = [rgb(c) for c in p["base"]]
    t.noise(base, [3, 2, 2])
    for y in range(N):
        if y % p["every"] == p["every"] - 1:
            for x in range(N):
                if t.rng.random() < 0.85:
                    t.px[x, y] = rgb(p["ring"])
    if "dots" in p:
        for _ in range(10):
            t.set(t.rng.randrange(N), t.rng.randrange(N), rgb(p["dots"]))
    if "nuts" in p:
        nut = p["nuts"]
        fill = [rgb(c) for c in nut["fill"]]
        y0, y1 = nut["rows"]
        for x0, x1 in nut["cols"]:
            for y in range(y0, y1 + 1):
                for x in range(x0, x1 + 1):
                    t.px[x, y] = t.rng.choices(fill, [3, 2, 1])[0]
                t.px[x1, y] = rgb(nut["shade"])
            for x in range(x0, x1 + 1):
                t.px[x, y1] = rgb(nut["shade"])


def wood_top(t, p):
    """樹幹的橫切面：外圈樹皮，裡面一圈一圈的年輪。core＝中間另一種顏色的方塊（掛椰子那一格的幹）。"""
    wood = [rgb(c) for c in p["wood"]]
    for y in range(N):
        for x in range(N):
            ring = min(x, y, N - 1 - x, N - 1 - y)
            t.px[x, y] = rgb(p["bark"]) if ring == 0 else wood[ring % 2]
    if "core" in p:
        c, a, b = p["core"]
        for y in range(a, b + 1):
            for x in range(a, b + 1):
                t.px[x, y] = rgb(c)


# ------------------------------------------------------------------ 樹葉

def leaves(t, p):
    """樹葉：先鋪一層暗色的底（留 holes 比例的洞），再照 pattern 畫這種樹的葉子。"""
    dark, mid, light = (rgb(c) for c in p["colors"])
    rng = t.rng
    pat = p["pattern"]
    for y in range(N):
        for x in range(N):
            if rng.random() >= p["holes"]:
                t.px[x, y] = dark
    if pat == "blob":  # 濃密：一團一團的葉
        for _ in range(26):
            cx, cy = rng.randrange(N), rng.randrange(N)
            for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)):
                t.set(cx + dx, cy + dy, mid)
            t.set(cx, cy, light if rng.random() < 0.5 else mid)
    elif pat == "pinnate":  # 羽狀複葉：一條葉軸，兩邊一對一對的小葉
        for _ in range(6):
            x, y = rng.randrange(N), rng.randrange(N)
            dx = rng.choice([1, -1])
            for i in range(7):
                t.set(x + i * dx, y + i, dark)
                if i % 2 == 0:
                    t.set(x + i * dx + 1, y + i - 1, light if i % 4 == 0 else mid)
                    t.set(x + i * dx - 1, y + i + 1, mid)
    elif pat == "sickle":  # 細長微彎的假葉
        for _ in range(20):
            x, y = rng.randrange(N), rng.randrange(N)
            dx = rng.choice([1, -1])
            c = light if rng.random() < 0.35 else mid
            for i, (ox, oy) in enumerate(((0, 0), (0, 1), (dx, 2), (dx, 3))):
                t.set(x + ox, y + oy, c)
    elif pat == "dots":  # 小葉
        for _ in range(60):
            t.set(rng.randrange(N), rng.randrange(N), light if rng.random() < 0.4 else mid)
    elif pat == "broad":  # 大葉：一片一片橢圓，中間一條葉脈
        for _ in range(9):
            cx, cy = rng.randrange(N), rng.randrange(N)
            for dy in range(-2, 3):
                for dx in range(-1, 2):
                    if abs(dy) < 2 or dx == 0:
                        t.set(cx + dx, cy + dy, mid)
            for dy in range(-2, 3):
                t.set(cx, cy + dy, light)
    elif pat == "frond":  # 大羽狀葉：橫直各一條葉軸穿過正中，兩邊整排斜的細小葉（貼在薄片上，相鄰的格子葉軸接得起來）
        for i in range(N):
            for a, b in ((i, 7), (i, 8), (7, i), (8, i)):
                t.set(a, b, light)
        for i in range(0, N, 2):
            for j in range(1, 6):
                c = mid if j < 4 else dark
                t.set(i + j, 7 - j, c)
                t.set(i + j, 8 + j, c)
                t.set(7 - j, i + j, c)
                t.set(8 + j, i + j, c)
    elif pat == "sword":  # 劍狀葉：從正中往四面八方放射的長葉，葉尖淺
        for dx, dy in ((1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1), (2, 1), (-2, 1), (1, -2), (-1, -2)):
            for i in range(1, 9):
                x, y = 7.5 + dx * i * (0.5 if abs(dx) == 2 else 1), 7.5 + dy * i * (0.5 if abs(dy) == 2 else 1)
                t.set(x, y, mid if i < 6 else light)
                if i < 7:
                    t.set(x + 1, y, dark)
    if "fruit" in p:
        fruit(t, p["fruit"])


def fruit(t, f):
    """掛在葉間的果：n 顆；size＝1、2（幾格見方）、"pod"（莢果：一小段斜線）、"aggregate"（林投那種一大顆聚合果）。"""
    rng = t.rng
    c, shine = rgb(f["color"]), rgb(f["shine"])
    for _ in range(f["n"]):
        x, y = rng.randrange(1, N - 3), rng.randrange(1, N - 3)
        if f["size"] == "pod":
            for i in range(4):
                t.set(x, y + i, c if i else shine)
        elif f["size"] == "aggregate":
            x, y = 9, 9
            for dy in range(4):
                for dx in range(4):
                    if (dx, dy) not in ((0, 0), (3, 0), (0, 3), (3, 3)):
                        t.set(x + dx, y + dy, rgb(f["dark"]) if (dx + dy) % 2 else c)
            t.set(x + 1, y + 1, shine)
        else:
            s = f["size"]
            for dy in range(s):
                for dx in range(s):
                    t.set(x + dx, y + dy, c)
            t.set(x, y, shine if s > 1 or rng.random() < 0.4 else c)


# ------------------------------------------------------------------ 竹梢、草本、作物（透明底，貼在地上長）

def bamboo_top(t, p):
    """竹梢：中間幾欄照抄竹稈的貼圖，兩邊是一枝一枝細長的葉。"""
    culm = Image.open(TEX_DIR / (p["culm_from"] + ".png")).convert("RGBA")
    a, b = p["culm_cols"]
    dark, mid, light = (rgb(c) for c in p["colors"])
    for k in range(p["sprays"]):
        y = 1 + k * 2 + t.rng.randint(0, 1)
        side = 1 if k % 2 == 0 else -1
        x0 = b + 1 if side > 0 else a - 1
        length = t.rng.randint(3, 5)
        for i in range(length):
            t.set(x0 + side * i, y + i // 2, mid if i % 2 else light)
            if i > 0:
                t.set(x0 + side * i, y + i // 2 - 1, dark)
                t.set(x0 + side * i, y + i // 2 + 2, dark if i % 2 else mid)
    for y in range(N):
        for x in range(a, b + 1):
            t.px[x, y] = culm.getpixel((x, y))


def herb_blades(t, p):
    """叢生的大葉草本（月桃）：幾根從基部往外彎的莖，莖上左右互生的長葉。"""
    dark, mid, light = (rgb(c) for c in p["colors"])
    n = p["stems"]
    for k in range(n):
        lean = (k - (n - 1) / 2) / ((n - 1) / 2)  # -1（最左）..1（最右）
        h = t.rng.randint(*p["height"])
        x = 7.5 + lean * 1.5
        for i in range(h):
            y = N - 1 - i
            x += lean * (0.15 + 0.035 * i)
            t.set(x, y, rgb(p["stem"]))
            if i >= 3 and i % 3 == 0:
                side = 1 if (i // 3 + k) % 2 else -1
                bl, bw = p["blade"]
                for j in range(1, bl + 1):
                    c = light if j == bl else mid
                    t.set(x + side * j, y - j // 2, c)
                    if bw > 1 and j < bl:
                        t.set(x + side * j, y - j // 2 + 1, dark)
        t.set(x, N - 1 - h, light)


def herb_fronds(t, p):
    """有刺的攀緣藤（黃藤）：暗褐帶黑刺的莖，往兩邊伸出羽狀葉（葉軸＋整排細小葉）。"""
    dark, mid, light = (rgb(c) for c in p["colors"])
    xs = [4, 8, 12][: p["stems"]]
    for k, x0 in enumerate(xs):
        h = t.rng.randint(*p["height"])
        x = x0
        for i in range(h):
            y = N - 1 - i
            t.set(x, y, rgb(p["stem"]))
            if i % 3 == 1:  # 成輪的刺
                t.set(x - 1, y, rgb(p["spine"]))
                t.set(x + 1, y, rgb(p["spine"]))
            if i % 5 == 4:
                x += t.rng.choice([-1, 0, 1])
        for i in range(5, h, 5):  # 羽狀葉：葉軸斜向上，兩邊一對一對的細小葉
            y = N - 1 - i
            side = 1 if (i // 5 + k) % 2 else -1
            for j in range(1, 6):
                t.set(x + side * j, y - j, light)
                if j % 2 == 0:
                    t.set(x + side * (j + 1), y - j + 1, mid)
                    t.set(x + side * (j - 1), y - j - 1, mid)
                    t.set(x + side * (j + 2), y - j + 2, dark)


def taro(t, p):
    """芋：每片葉 [中心 x, 中心 y, 半徑]；心形的大葉頂在一根粗葉柄上。"""
    dark, mid, light = (rgb(c) for c in p["colors"])
    for cx, cy, r in p["leaves"]:
        t.line(8 + (cx - 8) * 0.2, N - 1, cx, cy, rgb(p["petiole"]))
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                # 心形：上緣中間凹一格，下端收尖
                width = r if dy <= 0 else r - dy
                if abs(dx) <= width and not (dy == -r and dx == 0) and not (dy == -r and abs(dx) == r):
                    t.set(cx + dx, cy + dy, dark if abs(dx) == width else mid)
        for dy in range(-r + 1, r):
            t.set(cx, cy + dy, light)  # 中肋
        if r >= 3:
            t.set(cx - 1, cy - 1, light)
            t.set(cx + 1, cy - 1, light)


def peanut(t, p):
    """落花生：貼地的一叢一叢，[中心 x, 大小]；小葉橢圓、兩對。"""
    dark, mid, light = (rgb(c) for c in p["colors"])
    for cx, s in p["clumps"]:
        for k in range(s * 3):
            x = cx + t.rng.randint(-s - 1, s + 1)
            y = N - 1 - t.rng.randint(0, s + 1)
            t.set(x, y, mid)
            t.set(x + 1, y, light if k % 3 == 0 else mid)
            t.set(x, y - 1, dark if k % 2 else mid)
        t.line(cx, N - 1, cx, N - 1 - s, dark)


KINDS = {f.__name__: f for f in (bark_fissure, bark_mottle, bark_rings, wood_top, leaves,
                                 bamboo_top, herb_blades, herb_fronds, taro, peanut)}
NO_WRAP = {"bamboo_top", "herb_blades", "herb_fronds", "taro", "peanut"}


def make_textures():
    spec = json.loads((HERE / "textures.json").read_text())["textures"]
    for name, p in spec.items():
        seed_name = name
        if "like" in p:  # 掛果的樹葉＝同一張樹葉（同一個亂數種子）再加上果
            seed_name = p["like"]
            p = {**spec[p["like"]], **{k: v for k, v in p.items() if k != "like"}}
        t = Tex(seed_name, wrap=p["kind"] not in NO_WRAP)
        KINDS[p["kind"]](t, p)
        t.img.save(TEX_DIR / (name + ".png"))
    return len(spec)


# ------------------------------------------------------------------ 總覽圖

A, B = 15, 17  # 一格在圖上：水平半寬、垂直高度（像素）
SHADE = {"top": 1.0, "z": 0.82, "x": 0.64}
_tex_cache = {}


def tex(name):
    if name not in _tex_cache:
        base = name.split("^")[0]
        _tex_cache[name] = Image.open(TEX_DIR / base).convert("RGBA").crop((0, 0, N, N))
    return _tex_cache[name]


def project(x, y, z):
    return ((x - z) * A, (x + z) * A / 2 - y * B)


def paste_face(canvas, origin, image, p0, pu, pv, shade):
    """把 image 貼成平行四邊形：p0＝左上角、pu＝右上角、pv＝左下角（圖上的座標）。"""
    w, h = image.size
    ux, uy = pu[0] - p0[0], pu[1] - p0[1]
    vx, vy = pv[0] - p0[0], pv[1] - p0[1]
    det = ux * vy - vx * uy
    if abs(det) < 1e-6:
        return
    xs = [p0[0], pu[0], pv[0], pu[0] + vx]
    ys = [p0[1], pu[1], pv[1], pu[1] + vy]
    bx, by = int(min(xs)) - 1, int(min(ys)) - 1
    bw, bh = int(max(xs)) - bx + 2, int(max(ys)) - by + 2
    # 圖上的點 (X,Y) → 貼圖上的 (u,v)
    ox, oy = p0[0] - bx, p0[1] - by
    a, b = vy / det * w, -vx / det * w
    d, e = -uy / det * h, ux / det * h
    # 先放大四倍再取樣，邊緣才不會缺角
    big = image.resize((w * 4, h * 4), Image.NEAREST)
    coeffs = (a * 4, b * 4, -(a * ox + b * oy) * 4, d * 4, e * 4, -(d * ox + e * oy) * 4)
    face = big.transform((bw, bh), Image.AFFINE, coeffs, resample=Image.NEAREST)
    if shade < 1:
        r, g, bl, al = face.split()
        face = Image.merge("RGBA", (r.point(lambda v: int(v * shade)), g.point(lambda v: int(v * shade)),
                                    bl.point(lambda v: int(v * shade)), al))
    canvas.alpha_composite(face, (int(origin[0] + bx), int(origin[1] + by)))


def crop(image, u0, v0, u1, v1):
    u0, v0 = max(0, min(N - 1, int(round(u0)))), max(0, min(N - 1, int(round(v0))))
    u1, v1 = max(u0 + 1, min(N, int(round(u1)))), max(v0 + 1, min(N, int(round(v1))))
    return image.crop((u0, v0, u1, v1))


def draw_box(canvas, origin, pos, box, tiles):
    """畫一個方塊裡的一塊（box＝相對方塊中心的 x0,y0,z0,x1,y1,z1）：看得到的三面。貼圖照位置裁，跟引擎一樣。"""
    x0, y0, z0, x1, y1, z1 = box
    px, py, pz = pos
    top, side = tex(tiles[0]), tex(tiles[-1])
    P = lambda x, y, z: project(px + x, py + y, pz + z)
    # +x 面（圖上往右下）
    paste_face(canvas, origin, crop(side, (0.5 - z1) * N, (0.5 - y1) * N, (0.5 - z0) * N, (0.5 - y0) * N),
               P(x1, y1, z1), P(x1, y1, z0), P(x1, y0, z1), SHADE["x"])
    # +z 面（圖上往左下）
    paste_face(canvas, origin, crop(side, (x0 + 0.5) * N, (0.5 - y1) * N, (x1 + 0.5) * N, (0.5 - y0) * N),
               P(x0, y1, z1), P(x1, y1, z1), P(x0, y0, z1), SHADE["z"])
    # 頂面
    paste_face(canvas, origin, crop(top, (x0 + 0.5) * N, (z0 + 0.5) * N, (x1 + 0.5) * N, (z1 + 0.5) * N),
               P(x0, y1, z0), P(x1, y1, z0), P(x0, y1, z1), SHADE["top"])


def draw_cells(canvas, origin, cells, nodes):
    """cells＝[[x, y, z, 方塊名], ...]；由遠到近、由下到上畫。"""
    for x, y, z, name, *_ in sorted(cells, key=lambda c: (c[0] + c[2], c[1])):
        d = nodes[name]
        if d["drawtype"] == "plantlike":
            s = d.get("scale") or 1
            im = tex(d["tiles"][0]).resize((int(2 * A * s), int(2 * A * s)), Image.NEAREST)
            cx, cy = project(x, y - 0.5, z)
            canvas.alpha_composite(im, (int(origin[0] + cx - im.width / 2), int(origin[1] + cy - im.height)))
            continue
        for box in d.get("boxes") or [[-0.5, -0.5, -0.5, 0.5, 0.5, 0.5]]:
            draw_box(canvas, origin, (x, y, z), box, d["tiles"])


def font(size):
    return ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-microhei.ttc", size)


def make_sheet(path):
    dump = json.loads(subprocess.run(["luajit", str(HERE / "dump.lua"), str(MOD), "5"],
                                     capture_output=True, text=True, check=True).stdout)
    nodes, trees = dump["nodes"], dump["trees"]
    spec = json.loads((HERE / "textures.json").read_text())["textures"]
    order = ["camphor", "melia", "acacia", "jiuqiong", "terminalia", "coconut", "pandanus"]
    assert sorted(order) == sorted(trees), "總覽圖的順序表跟遊戲裡的樹種對不上"
    PW, PH, Z = 470, 400, 6  # 一格的寬高、貼圖放大倍數
    cols = 4
    rows = (len(order) + 1 + cols - 1) // cols
    sheet = Image.new("RGBA", (PW * cols, PH * rows + 250), (38, 40, 44, 255))
    draw = ImageDraw.Draw(sheet)
    f_big, f_small = font(22), font(13)

    def swatch(x, y, name, label, zoom=Z):
        im = tex(name + ".png").resize((N * zoom, N * zoom), Image.NEAREST)
        draw.rectangle((x - 1, y - 1, x + N * zoom, y + N * zoom), fill=(70, 74, 80, 255))
        sheet.alpha_composite(im, (x, y))
        draw.text((x, y + N * zoom + 2), label, font=f_small, fill=(210, 210, 210))

    for i, sid in enumerate(order):
        ox, oy = (i % cols) * PW, (i // cols) * PH
        t = trees[sid]
        draw.text((ox + 12, oy + 8), t["zh"], font=f_big, fill=(255, 255, 255))
        why = spec.get("island_trunk_" + sid, {}).get("_依據", "")
        draw.text((ox + 12, oy + 36), why[:34], font=f_small, fill=(170, 175, 180))
        # 樹形：地面一片草＋整棵樹
        origin = (ox + 170, oy + 330)
        ground = [[x, 0, z, "ground"] for x in range(-2, 3) for z in range(-2, 3)]
        nodes["ground"] = {"drawtype": "normal", "tiles": ["island_grass.png", "island_grass_side.png"]}
        draw_cells(sheet, origin, ground + t["cells"], nodes)
        n_leaf = sum(1 for c in t["cells"] if len(c) > 4 and c[4])
        draw.text((ox + 12, oy + PH - 24), "樹幹 %d 格、樹葉 %d 格" % (len(t["cells"]) - n_leaf, n_leaf),
                  font=f_small, fill=(170, 175, 180))
        sx = ox + PW - N * Z - 24
        swatch(sx, oy + 60, "island_trunk_" + sid, "樹幹")
        swatch(sx, oy + 60 + 118, "island_leaves_" + sid, "樹葉")
        swatch(sx, oy + 60 + 236, "island_leaves_" + sid + "_fruit", "掛果的樹葉")

    # 最後一格：竹
    i = len(order)
    ox, oy = (i % cols) * PW, (i // cols) * PH
    draw.text((ox + 12, oy + 8), "竹（刺竹）", font=f_big, fill=(255, 255, 255))
    draw.text((ox + 12, oy + 36), spec["island_bamboo_top"]["_依據"][:34], font=f_small, fill=(170, 175, 180))
    ground = [[x, 0, z, "ground"] for x in range(-1, 2) for z in range(-1, 2)]
    draw_cells(sheet, (ox + 170, oy + 330), ground + dump["bamboo"], nodes)
    sx = ox + PW - N * Z - 24
    swatch(sx, oy + 60, "island_bamboo", "竹稈")
    swatch(sx, oy + 60 + 118, "island_bamboo_top", "竹梢")

    # 底下一排：灌叢與作物
    y = PH * rows + 14
    draw.text((12, y), "灌叢與作物", font=f_big, fill=(255, 255, 255))
    x = 12
    for bid in ("generic", "rubus", "alpinia", "rattan"):
        b = dump["bushes"][bid]
        swatch(x, y + 40, nodes[b["node"]]["tiles"][0][:-4], b["zh"])
        draw_cells(sheet, (x + 48, y + 216), [[0, 0, 0, "ground"], [0, 1, 0, b["node"]]], nodes)
        x += 124
    x += 20
    for crop_id, zh in (("taro", "芋頭"), ("peanut", "花生"), ("sweet_potato", "地瓜"), ("rice", "稻子")):
        for stage in range(1, 5):
            swatch(x, y + 40, "island_%s_%d" % (crop_id, stage), "%s %d" % (zh, stage), 4)
            x += N * 4 + 6
        x += 12
    draw.text((x - 400, y + 170), "地瓜、稻子是原有的貼圖（這次沒動），放在這裡對照", font=f_small, fill=(170, 175, 180))
    sheet.convert("RGB").save(path)


if __name__ == "__main__":
    n = make_textures()
    print("貼圖 %d 張 → %s" % (n, TEX_DIR.relative_to(ROOT)))
    if "--sheet" in sys.argv:
        out = sys.argv[sys.argv.index("--sheet") + 1]
        make_sheet(out)
        print("總覽圖 → " + out)
