# 動物模型產生器（tools/animal_models.sh 在容器裡跑這支）。
# 每種動物的部件尺寸與顏色在 shapes.py；這支只負責把那份資料變成三樣東西：
#   1. island_animals/models/island_<名字>.obj 與 textures/island_<名字>.png（遊戲用）
#   2. island_animals/model_sizes.lua（每個模型的實際大小；遊戲的點選框與身高從這裡來，不另外抄一份）
#   3. 給人看的總覽圖（每個模型一張側面＋一張斜角，另加一排同比例的排排站）
# 座標：x 左右、y 上下（腳底＝0）、z 前後（頭朝 +z），單位公尺；
# 寫進 .obj 時乘 10（Luanti 的慣例：模型 10 單位＝1 格＝1 公尺）。
import argparse
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import shapes  # noqa: E402

OBJ_UNITS_PER_M = 10      # Luanti：模型 10 單位＝1 公尺
UV_INSET_TEXEL = 0.05     # 貼圖座標往內縮多少格（避免取到隔壁那一格的顏色）
TEXEL_JITTER = 0.07       # 每一格顏色的明暗隨機幅度（毛皮的顆粒感；0＝純色）
ATLAS_SIZES = (32, 64, 128, 256)

# 每個面四個角（貼圖上的左上、右上、右下、左下）在部件自己的 0–1 座標裡的位置，
# 以及這個面在貼圖上的寬、高各對應部件的哪一軸
FACES = {
    "-x": (((0, 1, 0), (0, 1, 1), (0, 0, 1), (0, 0, 0)), 2, 1),
    "+x": (((1, 1, 1), (1, 1, 0), (1, 0, 0), (1, 0, 1)), 2, 1),
    "+z": (((0, 1, 1), (1, 1, 1), (1, 0, 1), (0, 0, 1)), 0, 1),
    "-z": (((1, 1, 0), (0, 1, 0), (0, 0, 0), (1, 0, 0)), 0, 1),
    "+y": (((0, 1, 0), (1, 1, 0), (1, 1, 1), (0, 1, 1)), 0, 2),
    "-y": (((0, 0, 1), (1, 0, 1), (1, 0, 0), (0, 0, 0)), 0, 2),
}


def rot_matrix(rx, ry, rz):
    """先繞 z（側傾）、再繞 x（俯仰）、最後繞 y（轉向）；角度"""
    ax, ay, az = (math.radians(a) for a in (rx, ry, rz))
    mx = np.array([[1, 0, 0], [0, math.cos(ax), -math.sin(ax)], [0, math.sin(ax), math.cos(ax)]])
    my = np.array([[math.cos(ay), 0, math.sin(ay)], [0, 1, 0], [-math.sin(ay), 0, math.cos(ay)]])
    mz = np.array([[math.cos(az), -math.sin(az), 0], [math.sin(az), math.cos(az), 0], [0, 0, 1]])
    return my @ mx @ mz


def texel_hash(*keys):
    """固定的雜湊（0–1）：同一份資料每次產生的貼圖一模一樣，檔案不會無故變動"""
    h = 2166136261
    for k in keys:
        for ch in str(k).encode():
            h = ((h ^ ch) * 16777619) & 0xFFFFFFFF
        h = ((h ^ 0x2C) * 16777619) & 0xFFFFFFFF
    h ^= h >> 15
    h = (h * 0x2C1B3C6D) & 0xFFFFFFFF
    h ^= h >> 12
    return (h & 0xFFFFFF) / float(0x1000000)


def hex_rgb(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


def in_range(v, rng):
    return rng is None or (rng[0] - 1e-9 <= v <= rng[1] + 1e-9)


def texel_color(model, part, face, i, j, n, size_m):
    """這一格是什麼顏色：底色，再照 paint 的規則一條一條蓋上去（後面的蓋前面的）"""
    palette = model["palette"]
    color = palette[part["color"]]
    for rule in part.get("paint", ()):
        if "faces" in rule and face not in rule["faces"]:
            continue
        if not (in_range(n[0], rule.get("x")) and in_range(n[1], rule.get("y")) and in_range(n[2], rule.get("z"))):
            continue
        if "speckle" in rule and texel_hash(model["name"], part["name"], face, i, j, rule["c"]) >= rule["speckle"]:
            continue
        if "bands" in rule:
            axis, period_m, duty = rule["bands"]
            pos_m = n["xyz".index(axis)] * size_m["xyz".index(axis)]
            if (pos_m / period_m) % 1.0 >= duty:
                continue
        color = palette[rule["c"]]
    rgb = hex_rgb(color)
    k = 1 + TEXEL_JITTER * (texel_hash(model["name"], part["name"], face, i, j) - 0.5) * 2
    return tuple(max(0, min(255, int(round(c * k)))) for c in rgb)


def build(model):
    """回傳 (頂點 Nx3 公尺, 貼圖座標 Nx2, 四邊形面的索引, 貼圖影像, 每個頂點屬於哪個部件)"""
    ppm = model["ppm"]
    rects = []  # (部件序號, 面, 寬, 高)
    for pi, part in enumerate(model["parts"]):
        for face, (_, ua, va) in FACES.items():
            w = max(1, int(round(part["size"][ua] * ppm)))
            h = max(1, int(round(part["size"][va] * ppm)))
            rects.append((pi, face, w, h))
    # 貨架式排版：高的先排，一排排滿換下一排；排不下就換大一號的貼圖
    order = sorted(range(len(rects)), key=lambda r: (-rects[r][3], -rects[r][2]))
    for atlas in ATLAS_SIZES:
        place, x, y, row_h, ok = {}, 0, 0, 0, True
        for r in order:
            _, _, w, h = rects[r]
            if x + w > atlas:
                x, y, row_h = 0, y + row_h, 0
            if y + h > atlas or w > atlas:
                ok = False
                break
            place[r] = (x, y)
            x, row_h = x + w, max(row_h, h)
        if ok:
            break
    else:
        raise SystemExit(f"{model['name']}：貼圖排不進 {ATLAS_SIZES[-1]} 像素，把 ppm 調小")

    img = Image.new("RGB", (atlas, atlas), hex_rgb(model["palette"][model["parts"][0]["color"]]))
    px = img.load()
    verts, uvs, quads, owner = [], [], [], []
    for r, (pi, face, w, h) in enumerate(rects):
        part = model["parts"][pi]
        corners, _, _ = FACES[face]
        ox, oy = place[r]
        c = np.array(corners, dtype=float)
        for j in range(h):
            for i in range(w):
                fu, fv = (i + 0.5) / w, (j + 0.5) / h
                n = (c[0] * (1 - fu) + c[1] * fu) * (1 - fv) + (c[3] * (1 - fu) + c[2] * fu) * fv
                px[ox + i, oy + j] = texel_color(model, part, face, i, j, n, part["size"])
        size = np.array(part["size"], dtype=float)
        rot = rot_matrix(*part.get("rot", (0, 0, 0)))
        center = np.array(part["pos"], dtype=float)
        pivot = np.array(part.get("pivot", part["pos"]), dtype=float)
        world = [pivot + rot @ (center + (cn - 0.5) * size - pivot) for cn in c]
        e = UV_INSET_TEXEL
        uv = [((ox + e) / atlas, 1 - (oy + e) / atlas), ((ox + w - e) / atlas, 1 - (oy + e) / atlas),
              ((ox + w - e) / atlas, 1 - (oy + h - e) / atlas), ((ox + e) / atlas, 1 - (oy + h - e) / atlas)]
        # 面要朝外（逆時針）：引擎預設不畫背面
        box_center = pivot + rot @ (center - pivot)
        normal = np.cross(world[1] - world[0], world[2] - world[0])
        if np.dot(normal, sum(world) / 4 - box_center) < 0:
            world, uv = world[::-1], uv[::-1]
        base = len(verts)
        verts.extend(world)
        uvs.extend(uv)
        owner.extend([pi] * 4)
        quads.append((base, base + 1, base + 2, base + 3))
    return np.array(verts), np.array(uvs), quads, img, owner


def write_obj(path, model, verts, uvs, quads):
    lines = [f"# {model['zh']}（tools/animal_models 產生，不要手改；改 shapes.py 再重跑 tools/animal_models.sh）",
             f"o {model['name']}"]
    for v in verts * OBJ_UNITS_PER_M:
        lines.append("v %.4f %.4f %.4f" % tuple(v))
    for t in uvs:
        lines.append("vt %.6f %.6f" % tuple(t))
    normals = []
    for q in quads:
        n = np.cross(verts[q[1]] - verts[q[0]], verts[q[2]] - verts[q[0]])
        normals.append(n / (np.linalg.norm(n) or 1))
    for n in normals:
        lines.append("vn %.4f %.4f %.4f" % tuple(n))
    for k, q in enumerate(quads):
        lines.append("f " + " ".join(f"{i + 1}/{i + 1}/{k + 1}" for i in q))
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def measure(model, verts, owner):
    """模型的實際大小（公尺）。角、鬃毛這類標了 ornament 的部件不算進身高"""
    body = np.array([v for v, o in zip(verts, owner) if not model["parts"][o].get("ornament")])
    return {
        "height": float(body[:, 1].max()),
        "length": float(body[:, 2].max() - body[:, 2].min()),
        "width": float(body[:, 0].max() - body[:, 0].min()),
        "full_height": float(verts[:, 1].max()),
    }


# ---------------------------------------------------------------- 給人看的圖

LIGHT = np.array([-0.45, 0.8, 0.4]) / np.linalg.norm([-0.45, 0.8, 0.4])
AMBIENT = 0.55  # 背光面還剩幾成亮度
SUPERSAMPLE = 3


def render(verts, uvs, quads, tex, view, px_per_m, size):
    """正投影、深度緩衝。view＝(繞 y 轉幾度, 鏡頭往下俯幾度)；回傳 (RGB 影像, 哪些像素畫到了模型)"""
    w, h = size[0] * SUPERSAMPLE, size[1] * SUPERSAMPLE
    s = px_per_m * SUPERSAMPLE
    m = rot_matrix(view[1], 0, 0) @ rot_matrix(0, view[0], 0)
    p = verts @ m.T
    lo, hi = p.min(axis=0), p.max(axis=0)
    sx = (p[:, 0] - (lo[0] + hi[0]) / 2) * s + w / 2
    sy = h * 0.93 - (p[:, 1] - lo[1]) * s
    depth = p[:, 2]
    tex_a = np.asarray(tex, dtype=float)
    th, tw = tex_a.shape[:2]
    color = np.empty((h, w, 3))
    color[:] = (214, 222, 226)
    zbuf = np.full((h, w), -1e9)
    for q in quads:
        n = np.cross(verts[q[1]] - verts[q[0]], verts[q[2]] - verts[q[0]])
        n = n / (np.linalg.norm(n) or 1)
        shade = AMBIENT + (1 - AMBIENT) * max(0.0, float(n @ LIGHT))
        for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
            xs, ys = sx[list(tri)], sy[list(tri)]
            x0, x1 = max(0, int(math.floor(xs.min()))), min(w - 1, int(math.ceil(xs.max())))
            y0, y1 = max(0, int(math.floor(ys.min()))), min(h - 1, int(math.ceil(ys.max())))
            if x1 < x0 or y1 < y0:
                continue
            gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            den = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
            if abs(den) < 1e-12:
                continue
            a = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / den
            b = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / den
            c = 1 - a - b
            inside = (a >= -1e-6) & (b >= -1e-6) & (c >= -1e-6)
            z = a * depth[tri[0]] + b * depth[tri[1]] + c * depth[tri[2]]
            sub = zbuf[y0:y1 + 1, x0:x1 + 1]
            win = inside & (z > sub)
            if not win.any():
                continue
            u = a * uvs[tri[0]][0] + b * uvs[tri[1]][0] + c * uvs[tri[2]][0]
            v = a * uvs[tri[0]][1] + b * uvs[tri[1]][1] + c * uvs[tri[2]][1]
            ti = np.clip((u * tw).astype(int), 0, tw - 1)
            tj = np.clip(((1 - v) * th).astype(int), 0, th - 1)
            sub[win] = z[win]
            color[y0:y1 + 1, x0:x1 + 1][win] = tex_a[tj[win], ti[win]] * shade
    out = Image.fromarray(color.clip(0, 255).astype(np.uint8)).resize(size, Image.LANCZOS)
    covered = Image.fromarray(((zbuf > -1e8) * 255).astype(np.uint8)).resize(size, Image.LANCZOS)
    return out, covered


SIDE_VIEW = (-90, 0)      # 從牠的左邊看，頭朝畫面右邊
ANGLE_VIEW = (-125, 22)   # 斜前方、略從上往下
CELL = (300, 215)
FONT_PATHS = ("/usr/share/fonts/noto/NotoSansCJK-Regular.ttc", "/usr/share/fonts/noto/NotoSerifCJK-Regular.ttc")


def load_font(size):
    for p in FONT_PATHS:
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    raise SystemExit("容器裡找不到中文字型（Dockerfile 應該裝 font-noto-cjk）")


def fit_scale(verts, view, cell):
    m = rot_matrix(view[1], 0, 0) @ rot_matrix(0, view[0], 0)
    p = verts @ m.T
    span = p.max(axis=0) - p.min(axis=0)
    return min(cell[0] * 0.88 / max(span[0], 1e-6), cell[1] * 0.82 / max(span[1], 1e-6))


def make_sheet(built, path, per_row=3):
    font, small = load_font(17), load_font(13)
    label_h = 44
    cw, ch = CELL[0] * 2 + 12, CELL[1] + label_h
    names = list(built)
    rows = math.ceil(len(names) / per_row)
    lineup_h = 170
    sheet = Image.new("RGB", (per_row * cw + 12, rows * ch + lineup_h + 12), (245, 245, 240))
    d = ImageDraw.Draw(sheet)
    for k, name in enumerate(names):
        model, verts, uvs, quads, tex, size = built[name]
        ox, oy = 12 + (k % per_row) * cw, 8 + (k // per_row) * ch
        d.text((ox, oy), f"{model['zh']}　{name}", font=font, fill=(20, 20, 20))
        d.text((ox, oy + 23), "站高 %.2f m（含角 %.2f）　全長 %.2f m　寬 %.2f m｜貼圖 %d px" % (
            size["height"], size["full_height"], size["length"], size["width"], tex.size[0]),
            font=small, fill=(70, 70, 70))
        for vi, view in enumerate((SIDE_VIEW, ANGLE_VIEW)):
            im, _ = render(verts, uvs, quads, tex, view, fit_scale(verts, view, CELL), CELL)
            sheet.paste(im, (ox + vi * (CELL[0] + 4), oy + label_h))
    # 同比例排排站（最左邊一根 1.6 m 的柱子當人的身高）
    top = rows * ch + 8
    d.text((12, top), "同一個比例（左邊灰柱＝人 1.6 m；小動物在這個比例下本來就只有幾個像素）", font=font, fill=(20, 20, 20))
    ppm = 62
    base_y = top + lineup_h - 16
    x = 16
    d.rectangle((x, base_y - 1.6 * ppm, x + 0.4 * ppm, base_y), fill=(150, 150, 150))
    x += int(0.4 * ppm) + 10
    for name in names:
        model, verts, uvs, quads, tex, size = built[name]
        wpx = int(size["length"] * ppm) + 8
        hpx = int(size["full_height"] * ppm) + 6
        if x + wpx > sheet.size[0] - 8:
            break
        im, covered = render(verts, uvs, quads, tex, SIDE_VIEW, ppm, (wpx, hpx))
        sheet.paste(im, (x, int(base_y - hpx * 0.93)), covered)
        x += wpx + 4
    d.line((8, base_y, sheet.size[0] - 8, base_y), fill=(90, 90, 90), width=1)
    sheet.save(path)


def write_sizes_lua(path, sizes):
    lines = ["-- 每個動物模型的實際大小（公尺）。tools/animal_models 產生，不要手改：",
             "-- 改 tools/animal_models/shapes.py 再重跑 tools/animal_models.sh。",
             "-- height：站著時頭頂多高（角不算）；length：鼻尖到尾端；width：身體最寬處。",
             "return {"]
    for name in sorted(sizes):
        s = sizes[name]
        lines.append('\t%s = { height = %.2f, length = %.2f, width = %.2f },' % (
            name, s["height"], s["length"], s["width"]))
    lines.append("}")
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mod", required=True, help="island_animals 這個 mod 的資料夾")
    ap.add_argument("--sheet", help="總覽圖要存到哪裡（不給就不畫）")
    args = ap.parse_args()
    models = shapes.all_models()
    built, sizes = {}, {}
    for d in ("models", "textures"):
        os.makedirs(os.path.join(args.mod, d), exist_ok=True)
    for model in models:
        verts, uvs, quads, tex, owner = build(model)
        name = model["name"]
        write_obj(os.path.join(args.mod, "models", f"island_{name}.obj"), model, verts, uvs, quads)
        tex.save(os.path.join(args.mod, "textures", f"island_{name}.png"), optimize=True)
        sizes[name] = measure(model, verts, owner)
        built[name] = (model, verts, uvs, quads, tex, sizes[name])
        print("%-16s %-8s 站高 %.2f 全長 %.2f 寬 %.2f　%d 個部件　貼圖 %d" % (
            name, model["zh"], sizes[name]["height"], sizes[name]["length"], sizes[name]["width"],
            len(model["parts"]), tex.size[0]))
    write_sizes_lua(os.path.join(args.mod, "model_sizes.lua"), sizes)
    if args.sheet:
        make_sheet(built, args.sheet)
        print("總覽圖：" + args.sheet)


if __name__ == "__main__":
    main()
