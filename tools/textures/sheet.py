"""貼圖總覽圖：每個非植物的 node 畫成等角視圖的立體（照 nodebox 的真實形狀），
旁邊放大各面的貼圖、標中文名、標出「染色湊的」與「跟誰共用」。

用法（tools/textures.sh 會呼叫）：python sheet.py <nodes.json> <game 目錄> <輸出.png> <標題>
nodes.json 是 dump.lua 從真的 mod 定義印出來的，不是另外抄的表。
"""
import json
import math
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FONT = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
# 植物（樹、竹、灌叢、作物）由別的分支處理；遺體照 SPEC §10 刻意用活人的貼圖上色，都不在這張圖
SKIP_GROUPS = ("tree", "leaves", "bamboo", "bush", "crop", "remains")
ISO_S = 56  # 等角圖每一格幾像素
FACE_S = 48  # 各面貼圖放大成幾像素
FACE_NAMES = ("頂", "底", "東", "西", "南", "北")  # Luanti tiles 的順序：+Y −Y +X −X +Z −Z


def mods_textures(game):
    return sorted((Path(game) / "mods").glob("*/textures"))


def find_png(game, name):
    for d in mods_textures(game):
        if (d / name).exists():
            return d / name
    raise FileNotFoundError(name)


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def resolve(game, tile):
    """貼圖字串 → 16×16 影像。照引擎的意思處理本專案用到的修飾：[colorize、[verticalframe、動畫取第一格。"""
    name = tile["name"] if isinstance(tile, dict) else tile
    parts = name.split("^[")
    img = Image.open(find_png(game, parts[0])).convert("RGBA")
    img = img.crop((0, 0, img.width, img.width))  # 動畫／直排多格：取第一格
    for mod in parts[1:]:
        m = re.match(r"colorize:(#[0-9a-fA-F]{6}):(\d+)", mod)
        if m:
            c, r = hexrgb(m.group(1)), int(m.group(2)) / 255
            px = img.load()
            for y in range(img.height):
                for x in range(img.width):
                    p = px[x, y]
                    px[x, y] = tuple(round(p[i] * (1 - r) + c[i] * r) for i in range(3)) + (p[3],)
        # verticalframe:N:0 就是第一格，上面已經裁好
    return img


def full_tiles(tiles):
    """tiles 不足六面時，照引擎規則用最後一張補齊。"""
    t = list(tiles)
    while len(t) < 6:
        t.append(t[-1])
    return t[:6]


def boxes_of(node):
    dt = node["drawtype"]
    if dt == "nodebox" and node["node_box"]:
        f = node["node_box"]["fixed"]
        return [f] if isinstance(f[0], (int, float)) else f
    if dt == "firelike":  # 火焰造型：兩片交叉的面
        return [(-0.5, -0.5, -0.0005, 0.5, 0.5, 0.0005), (-0.0005, -0.5, -0.5, 0.0005, 0.5, 0.5)]
    return [(-0.5, -0.5, -0.5, 0.5, 0.5, 0.5)]


def render_iso(game, node):
    tiles = [resolve(game, t) for t in full_tiles(node["tiles"])]
    boxes = boxes_of(node)
    d = (-1 / math.sqrt(3),) * 3
    right = (1 / math.sqrt(2), 0, -1 / math.sqrt(2))
    up = (-1 / math.sqrt(6), 2 / math.sqrt(6), -1 / math.sqrt(6))
    top = max(b[4] for b in boxes)
    w, h = int(ISO_S * 1.6), int(ISO_S * (1.25 + max(1, top + 0.5) * 0.9))
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    cy = (top - 0.5) / 2  # 畫面中心對準立體的中間高度
    shade = (1.0, 0.5, 0.8, 0.6, 0.65, 0.6)
    for sy in range(h):
        for sx in range(w):
            u = (sx - w / 2) / ISO_S
            v = -(sy - h / 2) / ISO_S
            o = [right[i] * u + up[i] * v - d[i] * 6 for i in range(3)]
            o[1] += cy
            hits = []
            for b in boxes:
                t0, t1, axis = -1e9, 1e9, None
                ok = True
                for i in range(3):
                    lo, hi = b[i], b[i + 3]
                    a, bb = (lo - o[i]) / d[i], (hi - o[i]) / d[i]
                    if a > bb:
                        a, bb = bb, a
                    if a > t0:
                        t0, axis = a, i
                    t1 = min(t1, bb)
                    if t0 > t1:
                        ok = False
                        break
                if ok and axis is not None:
                    hits.append((t0, axis, b))
            for t, axis, b in sorted(hits):
                p = [o[i] + d[i] * t for i in range(3)]
                # 射線朝 −x−y−z，打到的都是正向那一面：+Y(0) +X(2) +Z(4)
                face = {0: 2, 1: 0, 2: 4}[axis]
                if face == 0:
                    uu, vv = p[0] + 0.5, p[2] + 0.5
                elif face == 2:
                    uu, vv = 0.5 - p[2], 0.5 - p[1]
                else:
                    uu, vv = p[0] + 0.5, 0.5 - p[1]
                tex = tiles[face]
                c = tex.getpixel((int((uu % 1) * tex.width) % tex.width, int((vv % 1) * tex.height) % tex.height))
                if c[3] < 128:
                    continue
                k = shade[face]
                px[sx, sy] = (round(c[0] * k), round(c[1] * k), round(c[2] * k), 255)
                break
    return img


def label_of(node):
    s = node["description"]
    if node["state"]:
        s += "（" + node["state"] + "）"
    return s


def main(nodes_json, game, out, title, extras_json):
    font = ImageFont.truetype(FONT, 15)
    small = ImageFont.truetype(FONT, 11)
    big = ImageFont.truetype(FONT, 22)
    all_nodes = json.loads(Path(nodes_json).read_text())
    nodes = [n for n in all_nodes
             if not any(n["groups"].get(g) for g in SKIP_GROUPS) and not n["name"].endswith("_flowing")]
    extras = json.loads(Path(extras_json).read_text())
    # 哪張貼圖被哪些 node 用（同一個 node 自己的各面不算共用）
    users = {}  # 算共用時連植物也算進來（木柱原本就是借樹幹的貼圖）
    for n in all_nodes:
        for t in set(str(x["name"] if isinstance(x, dict) else x) for x in n["tiles"]):
            users.setdefault(t, set()).add(label_of(n))
    card_w, card_h, cols = 520, 190, 3
    rows = math.ceil((len(nodes) + len(extras)) / cols)
    sheet = Image.new("RGB", (cols * card_w + 20, rows * card_h + 70), (34, 34, 38))
    dr = ImageDraw.Draw(sheet)
    dr.text((14, 12), title, fill=(255, 255, 255), font=big)
    items = [("node", n) for n in nodes] + [("extra", e) for e in extras]
    for i, (kind, n) in enumerate(items):
        x0 = 10 + (i % cols) * card_w
        y0 = 56 + (i // cols) * card_h
        dr.rectangle((x0, y0, x0 + card_w - 8, y0 + card_h - 8), outline=(70, 70, 78))
        if kind == "node":
            iso = render_iso(game, n)
            sheet.paste(iso, (x0 + 6, y0 + card_h - 14 - iso.height), iso)
            dr.text((x0 + 104, y0 + 6), label_of(n), fill=(255, 255, 255), font=font)
            dr.text((x0 + 104, y0 + 27), n["name"], fill=(160, 160, 170), font=small)
            # 各面：只列不同的貼圖；同一張用在幾面就把面名併起來
            faces = {}
            for fi, t in enumerate(full_tiles(n["tiles"])):
                key = str(t["name"] if isinstance(t, dict) else t)
                faces.setdefault(key, []).append(FACE_NAMES[fi])
            fx = x0 + 104
            for key, fnames in faces.items():
                tex = resolve(game, key).resize((FACE_S, FACE_S), Image.NEAREST)
                sheet.paste(tex, (fx, y0 + 46), tex)
                face_label = "".join(fnames) if len(fnames) < 6 else "六面"
                dr.text((fx, y0 + 46 + FACE_S + 2), face_label, fill=(210, 210, 210), font=small)
                note_y = y0 + 46 + FACE_S + 16
                if "^[colorize" in key:
                    dr.text((fx, note_y), "染色湊的", fill=(255, 110, 90), font=small)
                    note_y += 14
                others = sorted(users[key] - {label_of(n)})
                if others:
                    dr.text((fx, note_y), "共用：" + "、".join(others)[:6], fill=(255, 200, 90), font=small)
                dr.text((fx, y0 + card_h - 24), key.split("^")[0].replace("island_", "")[:13],
                        fill=(130, 130, 140), font=small)
                fx += FACE_S + 44
        else:
            tex = resolve(game, n["texture"]).resize((FACE_S * 2, FACE_S * 2), Image.NEAREST)
            sheet.paste(tex, (x0 + 10, y0 + 40), tex)
            dr.text((x0 + 120, y0 + 6), n["zh"], fill=(255, 255, 255), font=font)
            dr.text((x0 + 120, y0 + 30), n["texture"], fill=(160, 160, 170), font=small)
    sheet.save(out)
    print("寫出", out, "（", len(items), "項）")


if __name__ == "__main__":
    main(*sys.argv[1:6])
