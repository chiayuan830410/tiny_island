"""礦點貼圖、貼圖總覽、礦點俯視圖的產生器（用 tools/oregen.sh 跑，在容器裡）。

貼圖：16×16，疊在現成的地面貼圖（石、碎石、土）上，照 textures.json 每一筆的 kind（畫法）與參數畫；
亂數種子由檔名決定，所以每次產生的一模一樣。
俯視圖：礦點的位置、數量讀遊戲自己的資料（dump.lua 從 ore_data.lua、ore_sites.lua 讀出來）。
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
HERE = ROOT / "tools/oregen"
MODS = ROOT / "game/island_1700/mods"
TEX_DIR = MODS / "island_nodes/textures"
N = 16  # 貼圖邊長（像素）
FONT = "/usr/share/fonts/truetype/wqy/wqy-microhei.ttc"

# 島的輪廓（公尺）。這幾個數跟 island_mapgen/init.lua、island_opening 的一樣，只用來畫底圖
ISLAND_R = 500
RIM_R = 42.5
LANDING_R = 450
LANDINGS = [("東船", LANDING_R, 0), ("南船", 0, LANDING_R), ("西船", -LANDING_R, 0), ("北船", 0, -LANDING_R)]


def rgb(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def mix(c, d, t):
    return tuple(int(c[i] * (1 - t) + d[i] * t + 0.5) for i in range(3)) + (255,)


# ------------------------------------------------------------------ 貼圖

def draw_texture(name, p):
    rng = random.Random(zlib.crc32(name.encode()))
    img = Image.open(TEX_DIR / f"island_{p['base']}.png").convert("RGBA").crop((0, 0, N, N))
    px = img.load()
    colors = [rgb(c) for c in p.get("colors", [])]
    kind = p["kind"]

    if p.get("darken"):
        for y in range(N):
            for x in range(N):
                px[x, y] = mix(px[x, y], (0, 0, 0, 255), p["darken"])
    if p.get("wash"):  # 整片蓋一層淡色（換質過的灰白地面、乾土）
        for y in range(N):
            for x in range(N):
                px[x, y] = mix(px[x, y], rgb(p["wash"]), p["wash_a"])

    if kind == "earthy":  # 土狀：幾乎整面換成礦的顏色，留一點底
        for y in range(N):
            for x in range(N):
                if rng.random() < p["cover"]:
                    px[x, y] = rng.choice(colors)
    elif kind == "patches":  # 一片片鏽斑
        for _ in range(p["patch_n"]):
            cx, cy, r = rng.randrange(N), rng.randrange(N), rng.randint(*p["patch_r"])
            for y in range(cy - r, cy + r + 1):
                for x in range(cx - r, cx + r + 1):
                    if (x - cx) ** 2 + (y - cy) ** 2 <= r * r + rng.random():
                        px[x % N, y % N] = rng.choice(colors)
    elif kind == "vein":  # 斜斜穿過去的一道脈
        w = rng.randint(*p["width"])
        off = rng.randrange(N)
        for y in range(N):
            wobble = rng.choice([-1, 0, 0, 1])
            for i in range(w):
                px[(off + y // 2 + wobble + i) % N, y] = rng.choice(colors)
    elif kind == "crust":  # 地面上結的一層殼：一小團一小團
        for y in range(N):
            for x in range(N):
                if rng.random() < p["cover"]:
                    c = rng.choice(colors)
                    px[x, y] = c
                    if rng.random() < 0.5:
                        px[(x + 1) % N, y] = c
    for key, n_key in (("specks", "speck_n"), ("specks2", "speck2_n")):
        for _ in range(p.get(n_key, 0)):
            px[rng.randrange(N), rng.randrange(N)] = rgb(p[key])
    return img


def draw_fumarole():
    """噴氣孔的頂面：岩石中間一個黑洞，洞口一圈黃色的硫磺。"""
    rng = random.Random(zlib.crc32(b"fumarole"))
    img = Image.open(TEX_DIR / "island_stone.png").convert("RGBA").crop((0, 0, N, N))
    px = img.load()
    for y in range(N):
        for x in range(N):
            d = math.hypot(x - 7.5, y - 7.5)
            if d < 2.6:
                px[x, y] = rgb("#0c0a08")
            elif d < 3.6:
                px[x, y] = rgb("#3a3326")
            elif d < 6.2 and rng.random() < 0.75 - (d - 3.6) * 0.2:
                px[x, y] = rgb(rng.choice(["#e8d44d", "#f3e67a", "#d4b92f", "#cfccc0"]))
    return img


def draw_steam():
    """白氣的粒子：中間濃、邊緣淡的一團。"""
    rng = random.Random(zlib.crc32(b"steam"))
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    px = img.load()
    for y in range(N):
        for x in range(N):
            d = math.hypot(x - 7.5, y - 7.5) / 7.5
            if d < 1 and rng.random() < 1.1 - d:
                px[x, y] = (245, 245, 240, int(150 * (1 - d) + 30))
    return img


def make_textures():
    params = json.loads((HERE / "textures.json").read_text())
    out = {}
    for name, p in params.items():
        if name.startswith("_"):
            continue
        out[name] = draw_texture(name, p)
    out["fumarole"] = draw_fumarole()
    out["steam"] = draw_steam()
    for name, img in out.items():
        img.save(TEX_DIR / f"island_{name}.png")
    print(f"貼圖 {len(out)} 張 → {TEX_DIR}")
    return out


# ------------------------------------------------------------------ 讀遊戲資料

def game_data():
    raw = subprocess.run(["luajit", str(HERE / "dump.lua"), str(MODS)], capture_output=True, text=True, check=True)
    return json.loads(raw.stdout)


# ------------------------------------------------------------------ 貼圖總覽

def make_sheet(path, tex, data):
    scale, pad, label_h = 10, 16, 44
    items = [(o["site_zh"], o["look"], tex["ore_" + o["id"]]) for o in data["ores"]]
    items.append((data["fumarole"]["zh"], data["fumarole"]["look"], tex["fumarole"]))
    cell_w = 560
    img = Image.new("RGB", (cell_w * 2 + pad * 3, (N * scale + pad) * math.ceil(len(items) / 2) + pad + label_h), "#f6f4ee")
    d = ImageDraw.Draw(img)
    big, small = ImageFont.truetype(FONT, 20), ImageFont.truetype(FONT, 13)
    d.text((pad, 10), "礦點方塊的貼圖（16×16，放大 10 倍）", font=big, fill="#222222")
    for i, (zh, look, t) in enumerate(items):
        x = pad + (i % 2) * (cell_w + pad)
        y = label_h + pad + (i // 2) * (N * scale + pad)
        img.paste(t.resize((N * scale, N * scale), Image.NEAREST).convert("RGB"), (x, y))
        # 旁邊再拼 2×2 看接起來的樣子
        tile = t.resize((N * 3, N * 3), Image.NEAREST).convert("RGB")
        for ty in range(2):
            for tx in range(2):
                img.paste(tile, (x + N * scale + 12 + tx * N * 3, y + ty * N * 3))
        d.text((x + N * scale + 12, y + N * 6 + 8), zh, font=big, fill="#222222")
        # 說明折行
        line, yy = "", y + N * 6 + 36
        for ch in look:
            if d.textlength(line + ch, font=small) > cell_w - N * scale - 24:
                d.text((x + N * scale + 12, yy), line, font=small, fill="#444444")
                line, yy = "", yy + 17
            line += ch
        d.text((x + N * scale + 12, yy), line, font=small, fill="#444444")
    img.save(path)
    print(f"貼圖總覽 → {path}")


# ------------------------------------------------------------------ 礦點俯視圖

MAP_COLORS = {  # 每一種在圖上的顏色
    "iron_ore": "#a4561f", "copper_ore": "#1f9d63", "quartz": "#8a8f98", "jade": "#2f6f4a",
    "sulfur": "#d9b400", "niter_earth": "#7b5a3a", "gold_ore": "#e08a00", "fumarole": "#d1342f",
}


def draw_island(d, cx, cy, s, font, detail):
    """底圖：島、火口湖、四條溪（對角線）、軸線、登陸點。s＝一公尺幾像素。"""
    def pt(x, z):
        return (cx + x * s, cy + z * s)

    r = ISLAND_R * s
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill="#e9efd9", outline="#6f8f6f", width=2)
    for k in range(4):  # 溪：從火口緣的缺口沿對角線到海
        a = math.radians(45 + 90 * k)
        d.line((pt(RIM_R * math.cos(a), RIM_R * math.sin(a)), pt(ISLAND_R * 0.985 * math.cos(a), ISLAND_R * 0.985 * math.sin(a))),
               fill="#5aa0d8", width=3 if detail else 2)
    rr = RIM_R * s
    d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill="#9cc8ee", outline="#555555", width=2)
    d.text((cx, cy), "火口湖", font=font, fill="#1f4f7a", anchor="mm")
    for k in range(4):  # 軸線（虛線感：短線段）
        a = math.radians(90 * k)
        for t in range(int(RIM_R) + 6, ISLAND_R, 24):
            d.line((pt(t * math.cos(a), t * math.sin(a)), pt((t + 10) * math.cos(a), (t + 10) * math.sin(a))), fill="#c9c9c9", width=1)
    return pt


def make_map(path, data):
    W, H = 2200, 1190
    img = Image.new("RGB", (W, H), "#ffffff")
    d = ImageDraw.Draw(img)
    title, big, small = ImageFont.truetype(FONT, 26), ImageFont.truetype(FONT, 17), ImageFont.truetype(FONT, 14)
    d.text((24, 16), "島上的礦點（俯視；北在上。位置與數量讀自 island_mapgen/ore_sites.lua）", font=title, fill="#111111")

    plan = data["plan"]

    def kind_of(p):
        return p.get("ore") or "fumarole"

    # 左：全島
    ZOOM_M = 130  # 右圖放大島心正負幾公尺
    s1, cx1, cy1 = 0.86, 480, 560
    d.text((30, 64), "全島（圓＝海岸，半徑 500 公尺；藍線＝四條溪；虛線＝東南西北軸線）", font=big, fill="#333333")
    pt = draw_island(d, cx1, cy1, s1, small, False)
    for zh, x, z in LANDINGS:
        px_, pz_ = pt(x, z)
        d.rectangle((px_ - 7, pz_ - 7, px_ + 7, pz_ + 7), fill="#222222")
        d.text((px_, pz_ + (22 if z >= 0 else -22)), zh + "登陸點", font=small, fill="#222222", anchor="mm")
    for p in plan:
        px_, pz_ = pt(p["x"], p["z"])
        d.rectangle((px_ - 2, pz_ - 2, px_ + 2, pz_ + 2), fill=MAP_COLORS[kind_of(p)])
    d.rectangle((cx1 - ZOOM_M * s1, cy1 - ZOOM_M * s1, cx1 + ZOOM_M * s1, cy1 + ZOOM_M * s1), outline="#888888", width=1)
    d.text((cx1 + ZOOM_M * s1 + 6, cy1 - ZOOM_M * s1 - 2), "右圖放大的範圍", font=small, fill="#666666")
    gx, gz = pt(191, 191)
    d.text((gx + 12, gz - 4), "含金砂的溪床（四條溪各 16 格）", font=small, fill=MAP_COLORS["gold_ore"])

    # 右：島心放大。先畫在另一張圖上再貼過來，超出範圍的自然被裁掉
    s2 = 3.5
    side = int(ZOOM_M * 2 * s2)
    zx, zy = 1010, 100
    zoom = Image.new("RGB", (side, side), "#e9efd9")
    zd = ImageDraw.Draw(zoom)
    c0 = side / 2
    for k in range(4):
        a = math.radians(45 + 90 * k)
        zd.line((c0 + RIM_R * s2 * math.cos(a), c0 + RIM_R * s2 * math.sin(a), c0 + 300 * s2 * math.cos(a), c0 + 300 * s2 * math.sin(a)),
                fill="#5aa0d8", width=5)
        a = math.radians(90 * k)
        for t in range(int(RIM_R) + 4, 200, 8):
            zd.line((c0 + t * s2 * math.cos(a), c0 + t * s2 * math.sin(a), c0 + (t + 4) * s2 * math.cos(a), c0 + (t + 4) * s2 * math.sin(a)),
                    fill="#c2c2c2", width=1)
    rr = RIM_R * s2
    zd.ellipse((c0 - rr, c0 - rr, c0 + rr, c0 + rr), fill="#9cc8ee", outline="#555555", width=2)
    zd.text((c0, c0 - 8), "火口湖", font=big, fill="#1f4f7a", anchor="mm")
    zd.text((c0, c0 + 16), "（火口緣＝山頂，約 150 m）", font=small, fill="#1f4f7a", anchor="mm")

    def cell(x, z, color):
        zd.rectangle((c0 + (x - 0.5) * s2, c0 + (z - 0.5) * s2, c0 + (x + 0.5) * s2, c0 + (z + 0.5) * s2), fill=color)

    for cave in data["caves"]:
        for c in cave["cells"]:
            cell(c["x"], c["z"], "#cfc8ba")
    for p in plan:
        cell(p["x"], p["z"], MAP_COLORS[kind_of(p)])
    zd.rectangle((0, 0, side - 1, side - 1), outline="#888888")
    img.paste(zoom, (zx, zy))
    d.text((zx, 64), "島心放大（±%d 公尺；一個小方塊＝一格）" % ZOOM_M, font=big, fill="#333333")

    # 東邊、東南那一份的標籤：放在右圖右邊，拉一條線過去
    labels = [
        ("copper_ore", 89, -36, "銅礦露頭 2 格＋石英脈 2 格（軸線另一側的那一處）"),
        ("fumarole", 53, 4, "噴氣孔 1 個＋周圍硫磺地 8 格"),
        ("iron_ore", 69, 4, "褐鐵礦露頭 9 格（3×3）"),
        ("niter_earth", 99, 4, "岩洞：洞口朝外（東），往島心挖進 10 格，最裡面 6 格硝土"),
        ("copper_ore", 89, 36, "銅礦露頭 2 格＋石英脈 2 格"),
        ("jade", 102, 98, "玉礦露頭：溪兩岸各 2 格"),
    ]
    lx = zx + side + 26
    for i, (kind, x, z, text) in enumerate(labels):
        ly = zy + 150 + i * 92
        px_, pz_ = zx + c0 + x * s2, zy + c0 + z * s2
        d.line((px_, pz_, lx - 6, ly + 9), fill=MAP_COLORS[kind], width=1)
        # 說明折行
        line, yy = "", ly
        for ch in text:
            if d.textlength(line + ch, font=small) > W - lx - 16:
                d.text((lx, yy), line, font=small, fill=MAP_COLORS[kind])
                line, yy = "", yy + 18
            line += ch
        d.text((lx, yy), line, font=small, fill=MAP_COLORS[kind])
    d.text((lx, zy + 150 + len(labels) * 92), "只標東邊、東南那一份；", font=small, fill="#555555")
    d.text((lx, zy + 168 + len(labels) * 92), "另外三份是它轉 90°、180°、270°", font=small, fill="#555555")

    # 圖例與儲量
    y = 1040
    d.text((24, y), "儲量（全島；每一格挖完就沒有，不再生）", font=big, fill="#111111")
    count = {}
    for p in plan:
        count[kind_of(p)] = count.get(kind_of(p), 0) + 1
    rows = []
    for o in data["ores"]:
        n = count[o["id"]]
        total = n * o["n"]
        rows.append((o["id"], f"{o['site_zh']}：{n} 格 × {o['n']} ＝ {o['item_zh']} {total} 份（{total * o['item_kg']:.4g} kg）"))
    rows.append(("fumarole", f"噴氣孔：{count['fumarole']} 個（挖不動）"))
    for i, (kind, text) in enumerate(rows):
        x, yy = 24 + (i % 4) * 540, y + 34 + (i // 4) * 28
        d.rectangle((x, yy + 3, x + 12, yy + 15), fill=MAP_COLORS[kind])
        d.text((x + 18, yy), text, font=small, fill="#222222")
    img.save(path)
    print(f"礦點俯視圖 → {path}")


def main():
    tex = make_textures()
    args = sys.argv[1:]
    data = game_data() if args else None
    for i in range(0, len(args) - 1, 2):
        if args[i] == "--sheet":
            make_sheet(args[i + 1], tex, data)
        elif args[i] == "--map":
            make_map(args[i + 1], data)


if __name__ == "__main__":
    main()
