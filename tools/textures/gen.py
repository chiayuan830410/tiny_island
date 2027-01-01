"""照 textures.json 畫出建築與地面方塊的 16×16 貼圖（tools/textures.sh 在 Docker 裡跑）。

每一種花紋一個函式，參數全在資料表裡；同一份資料＋同一個種子永遠畫出同一張。
牆、地面這類會一格接一格排的貼圖，花紋都照「左右、上下接得起來」畫（座標取模），
排成一面牆才不會每格一條接縫。
"""
import json
import math
import random
import sys
from pathlib import Path

from PIL import Image

N = 16  # 貼圖邊長（像素）；跟現有貼圖一致
JITTER = 10  # 每個像素的顏色亂數幅度（0–255 的色階）：現有貼圖是帶雜點的平塗，這個數照它抓


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


class Canvas:
    def __init__(self, rng, w=N, h=N):
        self.w, self.h, self.rng = w, h, rng
        self.img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        self.px = self.img.load()

    def put(self, x, y, c, jitter=JITTER, alpha=255, wrap=True):
        if wrap:
            x, y = x % self.w, y % self.h
        elif not (0 <= x < self.w and 0 <= y < self.h):
            return
        if isinstance(c, str):
            c = rgb(c)
        j = self.rng.randint(-jitter, jitter) if jitter else 0
        self.px[x, y] = tuple(max(0, min(255, v + j)) for v in c) + (alpha,)

    def get(self, x, y):
        return self.px[x % self.w, y % self.h][:3]

    def fill(self, c, jitter=JITTER):
        for y in range(self.h):
            for x in range(self.w):
                self.put(x, y, c, jitter)


# ---------------------------------------------------------------- 木

def hewn_wood(cv, p):
    """削過的木頭：直紋＋每隔幾列一道削面的亮暗。"""
    base, grain, light = rgb(p["base"]), rgb(p["grain"]), rgb(p["light"])
    lines = {x: cv.rng.random() < 0.35 for x in range(N)}
    for y in range(N):
        facet = (y % p["facet_every"]) / p["facet_every"]  # 一刀削面：上緣亮、往下漸暗
        for x in range(N):
            c = mix(light, base, facet)
            if lines[x] and cv.rng.random() < 0.85:
                c = mix(c, grain, 0.7)
            cv.put(x, y, c)
    for _ in range(2):  # 節疤
        x, y = cv.rng.randrange(N), cv.rng.randrange(N)
        cv.put(x, y, grain, 4)
        cv.put(x, y + 1, grain, 4)


def end_grain(cv, p):
    """橫切面：同心年輪，中心偏一點（樹不會長得正圓）。"""
    cx, cy = 7.5 + cv.rng.uniform(-0.8, 0.8), 7.5 + cv.rng.uniform(-0.8, 0.8)
    base, ring, core = rgb(p["base"]), rgb(p["ring"]), rgb(p["core"])
    for y in range(N):
        for x in range(N):
            r = math.hypot(x - cx, y - cy) + cv.rng.uniform(-0.3, 0.3)
            c = ring if (r % p["ring_gap"]) < 0.8 else base
            if r < 1.3:
                c = core
            cv.put(x, y, c, 6)
    a = cv.rng.uniform(0, 2 * math.pi)  # 一道乾裂：從中心往外
    for t in range(3, 7):
        cv.put(round(cx + math.cos(a) * t), round(cy + math.sin(a) * t), core, 4)


# ---------------------------------------------------------------- 竹

def culm(cv, p):
    """一根根曬乾的竹竿：直條的亮面、暗面，固定幾列是竹節。"""
    base, shade, light, node = rgb(p["base"]), rgb(p["shade"]), rgb(p["light"]), rgb(p["node"])
    w = p["stripe_w"]
    for y in range(N):
        for x in range(N):
            k = x % w
            c = light if k == 1 else (shade if k == w - 1 else base)
            if y in p["node_rows"]:
                c = node
            elif (y - 1) in p["node_rows"]:
                c = mix(c, light, 0.5)  # 竹節下緣鼓起的亮邊
            cv.put(x, y, c, 6)


def slat_wall(cv, p):
    """竹牆：直排竹片（一片片深淺不同、片與片之間一道暗縫），兩道繩子橫綁。"""
    base, shade, gap, node = rgb(p["base"]), rgb(p["shade"]), rgb(p["gap"]), rgb(p["node"])
    rope, rope_dark = rgb(p["rope"]), rgb(p["rope_dark"])
    w = p["slat_w"]
    for s in range(0, N, w):
        tone = mix(base, shade, cv.rng.uniform(0, 0.6))
        node_y = cv.rng.randrange(N)
        for y in range(N):
            for k in range(w):
                x = s + k
                if k == w - 1:
                    c = gap
                elif k == 0:
                    c = mix(tone, (255, 255, 230), 0.15)
                else:
                    c = tone
                if y == node_y and k < w - 1:
                    c = node
                cv.put(x, y, c, 6)
    for ry in p["rope_rows"]:  # 繩：兩股絞起來，亮暗交錯
        for x in range(N):
            cv.put(x, ry, rope if x % 2 == 0 else rope_dark, 6)
            cv.put(x, ry + 1, rope_dark if x % 2 == 0 else rope, 6)


def slat_top(cv, p):
    """竹牆頂：一排竹片的斷口（外圈竹肉、中間空心）。"""
    base, hollow, gap = rgb(p["base"]), rgb(p["hollow"]), rgb(p["gap"])
    w = p["slat_w"]
    for y in range(N):
        for x in range(N):
            k = x % w
            on_edge = y % 8 in (0, 7)
            if k == w - 1:
                c = gap
            elif k == 1 and not on_edge and y % 8 in (2, 3, 4, 5):
                c = hollow
            else:
                c = base
            cv.put(x, y, c, 6)


def woven_door(cv, p):
    """竹門：外圈竹框，中間茅草一上一下編成的門板，四角繩綁。"""
    frame, fdark = rgb(p["frame"]), rgb(p["frame_dark"])
    a, b, g, rope = rgb(p["weave_a"]), rgb(p["weave_b"]), rgb(p["weave_gap"]), rgb(p["rope"])
    fw = p["frame_w"]
    for y in range(N):
        for x in range(N):
            # 編織：每 2×2 一格，經緯交錯；格子之間一道細縫
            cx, cy = (x - fw) // 2, y // 2
            over = (cx + cy) % 2 == 0
            c = a if over else b
            if (over and x % 2 == 1) or (not over and y % 2 == 1):
                c = mix(c, g, 0.45)
            cv.put(x, y, c, 8)
    for y in range(N):  # 左右兩根直竿
        for k in range(fw):
            for x in (k, N - 1 - k):
                cv.put(x, y, fdark if k == fw - 1 else frame, 6)
    for x in range(N):  # 頂上一道橫竿（兩格高的門上下接起來＝上緣和中間各一道）
        cv.put(x, 0, frame, 6)
        cv.put(x, 1, fdark, 6)
    for x, y in ((fw, 2), (N - 1 - fw, 2), (fw, 3), (N - 1 - fw, 3)):  # 角上的綁繩
        cv.put(x, y, rope, 4)


def door_top(cv, p):
    frame, fdark, straw = rgb(p["frame"]), rgb(p["frame_dark"]), rgb(p["straw"])
    for y in range(N):
        for x in range(N):
            edge = x < 2 or x > N - 3 or y < 2 or y > N - 3
            c = (fdark if (x in (1, N - 2) or y in (1, N - 2)) else frame) if edge else straw
            cv.put(x, y, c, 8)


# ---------------------------------------------------------------- 草、土、石

def thatch_top(cv, p):
    """茅草頂：一排排草束往下疊。每排是一根根直的草莖（深淺不一），草尾長短參差地蓋住下一排；
    被上一排壓住的地方（每排頂端）最暗，上下排錯開。"""
    cols, shadow = [rgb(c) for c in p["colors"]], rgb(p["shadow"])
    ch = p["course_h"]
    for row in range(N // ch):
        for x in range(N):
            stalk = cv.rng.choice(cols)
            tail = cv.rng.choice((0, 0, 1))  # 這根草尾多垂一格、蓋到下一排
            for dy in range(ch + tail):
                y = row * ch + dy
                c = stalk
                if dy == 0:
                    c = mix(stalk, shadow, 0.55)  # 上一排草尾底下的陰影
                elif dy == 1 and cv.rng.random() < 0.5:
                    c = mix(stalk, shadow, 0.25)
                cv.put(x, y, c, 10)


def thatch_side(cv, p):
    """簷口：剪齊的草束根部，一點一點的斷口，最下面兩列參差垂下（透明）。"""
    cols, dark = [rgb(c) for c in p["colors"]], rgb(p["dark"])
    hang = [cv.rng.choice((0, 1, 2)) for _ in range(N)]
    for y in range(N):
        for x in range(N):
            if y >= N - hang[x]:
                continue  # 透明：草尾長短不齊
            c = dark if cv.rng.random() < 0.28 else cv.rng.choice(cols)
            cv.put(x, y, c, 8)


def thatch_under(cv, p):
    """茅草頂的底面：每隔幾像素一根橫的竹椽（亮邊、暗邊），椽與椽之間是茅草的底、草莖垂直交錯。"""
    straw = [rgb(c) for c in p["straw"]]
    rafter, rdark = rgb(p["rafter"]), rgb(p["rafter_dark"])
    e = p["rafter_every"]
    for y in range(N):
        for x in range(N):
            k = y % e
            if k == 0:
                c = rafter
            elif k == 1:
                c = rdark
            else:
                c = mix(straw[(x + cv.rng.randrange(2)) % len(straw)], (0, 0, 0), 0.15 if x % 2 else 0)
            cv.put(x, y, c, 8)


def daub(cv, p):
    """竹篾塗泥：泥底帶手抹的深淺斑，散著碎草屑，幾道細裂；一兩處泥掉了露出竹篾。"""
    base, dark, light = rgb(p["base"]), rgb(p["dark"]), rgb(p["light"])
    # 手抹的深淺：幾個大斑塊（取模接縫）
    blobs = [(cv.rng.uniform(0, N), cv.rng.uniform(0, N), cv.rng.uniform(2.5, 5), cv.rng.choice((dark, light)))
             for _ in range(5)]
    for y in range(N):
        for x in range(N):
            c = base
            for bx, by, r, bc in blobs:
                dx = min(abs(x - bx), N - abs(x - bx))
                dy = min(abs(y - by), N - abs(y - by))
                if dx * dx + dy * dy < r * r:
                    c = mix(c, bc, 0.45)
            cv.put(x, y, c, 8)
    lx, ly = cv.rng.randrange(N), cv.rng.randrange(N)  # 露出的竹篾：一小段橫條
    for k in range(4):
        cv.put(lx + k, ly, p["lath"], 6)
    straw = rgb(p["straw"])
    for _ in range(p["straw_count"]):  # 草屑：和在泥裡只露出一小截，1–2 像素、顏色半埋在泥色裡
        x, y = cv.rng.randrange(N), cv.rng.randrange(N)
        dx, dy = cv.rng.choice(((1, 0), (1, 1), (1, -1), (0, 1)))
        for t in range(cv.rng.choice((1, 2))):
            cv.put(x + dx * t, y + dy * t, mix(straw, cv.get(x + dx * t, y + dy * t), 0.35), 8)
    for _ in range(p["crack_count"]):  # 乾裂
        x, y = cv.rng.randrange(N), cv.rng.randrange(N)
        for _ in range(5):
            cv.put(x, y, p["crack"], 4)
            x += cv.rng.choice((-1, 0, 1))
            y += 1


def rammed(cv, p):
    """版築夯土：水平的一層層（每層顏色略不同、層內是細碎的土粒），
    層與層的分界是一道斷斷續續、略有高低的淺凹線（不是木板那種整齊的黑縫），夾著小石子。"""
    cols, line, pebble = [rgb(c) for c in p["colors"]], rgb(p["line"]), rgb(p["pebble"])
    y = 0
    for i, h in enumerate(p["layers"]):
        tone = cols[i % len(cols)]
        for dy in range(h):
            for x in range(N):
                c = mix(tone, (0, 0, 0), 0.06 * dy / max(1, h - 1))  # 每層越往下夯得越實、略深
                if cv.rng.random() < 0.18:
                    c = mix(c, cv.rng.choice(cols), 0.6)  # 土粒
                cv.put(x, y + dy, c, p["grain"])
        # 分界線：一段有一段沒有，偶爾上下錯一像素
        for x in range(N):
            if cv.rng.random() < p["line_fill"]:
                yy = y + (1 if cv.rng.random() < 0.15 else 0)
                cv.put(x, yy, mix(cv.get(x, yy), line, 0.55), 4)
        y += h
    for _ in range(p["pebbles"]):
        x, yy = cv.rng.randrange(N), cv.rng.randrange(N)
        cv.put(x, yy, pebble, 12)
        if cv.rng.random() < 0.4:
            cv.put(x + 1, yy, mix(pebble, (0, 0, 0), 0.3), 8)


def _stone(cv, x0, y0, w, h, tone, light, shadow):
    """一顆圓石頭：四角削掉成橢圓，左上受光、右下背光。"""
    for dy in range(h):
        for dx in range(w):
            corner = (dx in (0, w - 1)) and (dy in (0, h - 1))
            if corner and w > 2 and h > 2:
                continue
            c = tone
            if dy == 0 or (dx == 0 and dy < h - 1):
                c = mix(tone, light, 0.55)
            elif dy == h - 1 or dx == w - 1:
                c = mix(tone, shadow, 0.55)
            cv.put(x0 + dx, y0 + dy, c, 8)


def cobbles(cv, p):
    """乾砌卵石：一層層，每層的石頭大小不一、縫對不齊；縫是黑的（沒有灰漿）。"""
    cols = [rgb(c) for c in p["colors"]]
    light, shadow, gap = rgb(p["light"]), rgb(p["shadow"]), rgb(p["gap"])
    cv.fill(gap, 4)
    y = 0
    for h in p["rows"]:
        x = cv.rng.randrange(N)  # 每層起點亂，上下層的縫才錯開
        start, done = x, 0
        while done < N:
            w = min(cv.rng.randint(*p["stone_w"]), N - done)
            _stone(cv, x, y, w, h, cv.rng.choice(cols), light, shadow)
            x += w
            done += w
        y += h


def pebbles(cv, p):
    """碎石：大小不一的圓石子互相疊著，間隙是暗的。"""
    cols, gap = [rgb(c) for c in p["colors"]], rgb(p["gap"])
    cv.fill(gap, 6)
    for _ in range(p["count"]):
        x, y = cv.rng.randrange(N), cv.rng.randrange(N)
        w, h = cv.rng.choice(((3, 2), (3, 3), (4, 3), (2, 2), (4, 4)))
        tone = cv.rng.choice(cols)
        _stone(cv, x, y, w, h, tone, mix(tone, (255, 255, 255), 0.35), mix(tone, (0, 0, 0), 0.35))


# ---------------------------------------------------------------- 灶、井

def stove_side(cv, p):
    """灶的一面。灶高 0.6 格，nodebox 只用到貼圖下面約 10 列：上面留泥色，內容畫在下面。"""
    mud, mud_dark = rgb(p["mud"]), rgb(p["mud_dark"])
    for y in range(N):
        for x in range(N):
            cv.put(x, y, mix(mud, mud_dark, cv.rng.random() * 0.5), 6, wrap=False)
    # 兩塊支鍋的石頭（第三塊在後面，從側面看不到）：左右各一，糊在泥裡只露出一部分
    for x0 in (1, 11):
        _stone(cv, x0, 7, 4, 6, rgb(p["stone"]), rgb(p["stone_light"]), rgb(p["stone_dark"]))
    if not p["has_mouth"]:
        return  # 側面、背面：只有石頭和泥
    # 火口（只開在正面）：中間下方一個拱形的黑洞，口上燻黑
    for y in range(10, 16):
        half = 2 if y > 10 else 1
        for x in range(8 - half - 1, 8 + half + 1):
            cv.put(x, y, p["mouth_color"], 3, wrap=False)
    for x in range(5, 11):
        cv.put(x, 9, p["soot"], 5, wrap=False)
    if p.get("glow"):
        lo, hi = rgb(p["glow"][0]), rgb(p["glow"][1])
        for y in range(12, 16):
            for x in range(6, 10):
                cv.put(x, y, hi if (y == 15 and 7 <= x <= 8) else lo, 20, wrap=False)


def stove_top(cv, p):
    """灶頂：泥緣、三塊石頭的頂、中間圓口（冷灰或燒紅的柴）。"""
    mud, mud_dark = rgb(p["mud"]), rgb(p["mud_dark"])
    for y in range(N):
        for x in range(N):
            r = math.hypot(x - 7.5, y - 7.5)
            if r < 4.2:
                c = rgb(p["ash"]) if cv.rng.random() < 0.5 else rgb(p["hole"])
                if p.get("embers"):
                    c = rgb(cv.rng.choice(p["embers"])) if cv.rng.random() < 0.75 else rgb(p["hole"])
            elif r < 5.2:
                c = mix(mud, (0, 0, 0), 0.35)  # 口緣燻黑
            else:
                c = mix(mud, mud_dark, cv.rng.random() * 0.5)
            cv.put(x, y, c, 8)
    for ang in (90, 210, 330):  # 三塊石頭圍成三角，頂面露在口緣上
        cx = 7.5 + math.cos(math.radians(ang)) * 5.2
        cy = 7.5 + math.sin(math.radians(ang)) * 5.2
        for y in range(N):
            for x in range(N):
                if math.hypot(x - cx, y - cy) < 1.7:
                    cv.put(x, y, p["stone"], 10)


def pit_top(cv, p, tex_dir):
    """挖到一半的井：拿地上那種土當底（坑是挖在土上的），中間一個越往裡越黑的圓坑，坑緣翻出鬆土。"""
    base = Image.open(tex_dir / p["base_tex"]).convert("RGBA").crop((0, 0, N, N))
    bp = base.load()
    holes = [rgb(c) for c in p["hole"]]
    rad = p["radius"]
    for y in range(N):
        for x in range(N):
            r = math.hypot(x - 7.5, y - 7.5)
            if r < rad:
                t = r / rad
                c = holes[2] if t < 0.45 else (holes[1] if t < 0.8 else holes[0])
                cv.put(x, y, c, 4)
            elif r < rad + 1.6:
                cv.put(x, y, mix(bp[x, y][:3], rgb(p["rim"]), 0.6), 10)
            else:
                cv.put(x, y, bp[x, y][:3], 0)


def well_top(cv, p):
    """井口：外圈一塊塊石頭（石縫黑），中間深色井水，水面一點反光。"""
    stones, gap = [rgb(c) for c in p["stones"]], rgb(p["gap"])
    water = [rgb(c) for c in p["water"]]
    seg_tone = [cv.rng.choice(stones) for _ in range(10)]
    for y in range(N):
        for x in range(N):
            r = math.hypot(x - 7.5, y - 7.5)
            ang = (math.degrees(math.atan2(y - 7.5, x - 7.5)) + 360) % 360
            if r < p["inner_r"]:
                c = water[0] if r > 2 else water[1]
                cv.put(x, y, c, 5)
            elif r < p["outer_r"]:
                seg = int(ang // 36)
                c = gap if (ang % 36) < 5 or abs(r - p["inner_r"]) < 0.5 else seg_tone[seg]
                cv.put(x, y, c, 8)
            else:
                cv.put(x, y, gap, 6)  # 石欄外的角落：石縫與地面的陰影
    cv.put(6, 6, "#8fbad6", 0)
    cv.put(7, 6, "#6a9cbe", 0)


# ---------------------------------------------------------------- 水、木屑

def water_anim(cv_unused, p, rng):
    """水：4 格動畫直排（16×64），水紋一格格往下移，接回第一格。"""
    frames = p["frames"]
    cv = Canvas(rng, N, N * frames)
    base, deep, ripple, spark = rgb(p["base"]), rgb(p["deep"]), rgb(p["ripple"]), rgb(p["spark"])
    noise = [[rng.random() for _ in range(N)] for _ in range(N)]
    marks = [(rng.randrange(N), rng.randrange(N), rng.choice((2, 3, 4))) for _ in range(p["ripples"])]
    for f in range(frames):
        shift = f * N // frames // 2  # 每格往下移兩像素，4 格剛好接回
        for y in range(N):
            for x in range(N):
                c = mix(base, deep, noise[(y - shift) % N][x])
                cv.put(x, f * N + y, c, 4, wrap=False)
        for mx, my, ln in marks:
            yy = (my + shift) % N
            for k in range(ln):
                cv.put((mx + k) % N, f * N + yy, ripple, 6, wrap=False)
            if ln >= 3:
                cv.put((mx + 1) % N, f * N + (yy - 1) % N, spark, 4, wrap=False)
    return cv.img


def chip(cv, p):
    """木屑：透明底上一片斜斜的淺色木片，邊緣深一點。"""
    wood, edge = rgb(p["wood"]), rgb(p["edge"])
    # 一片不規則的四邊形木片（約 7×5 像素），上緣是劈開的直紋、邊緣深
    shape = ["..####..", ".######.", "########", ".#######", "..####.."]
    for dy, row in enumerate(shape):
        for dx, ch in enumerate(row):
            if ch == "#":
                on_edge = dy in (0, len(shape) - 1) or dx in (0, len(row) - 1) or row[dx - 1] == "." or \
                    (dx + 1 < len(row) and row[dx + 1] == ".")
                cv.put(4 + dx, 6 + dy, edge if on_edge else (wood if dx % 3 else mix(wood, edge, 0.35)), 6, wrap=False)


PATTERNS = {f.__name__: f for f in (hewn_wood, end_grain, culm, slat_wall, slat_top, woven_door, door_top,
                                    thatch_top, thatch_side, thatch_under, daub, rammed, cobbles, pebbles, stove_side,
                                    stove_top, pit_top, well_top, water_anim, chip)}


def main(game_dir):
    mods = Path(game_dir) / "mods"
    data = json.loads((Path(__file__).parent / "textures.json").read_text())
    for t in data["textures"]:
        rng = random.Random(t["seed"])
        fn = PATTERNS[t["pattern"]]
        out = mods / t["mod"] / "textures" / t["file"]
        if fn is water_anim:
            img = fn(None, t, rng)
        else:
            cv = Canvas(rng)
            if fn is pit_top:
                fn(cv, t, mods / t["mod"] / "textures")
            else:
                fn(cv, t)
            img = cv.img
        img.save(out, optimize=True)
        print("寫出", out.relative_to(mods))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/game")
