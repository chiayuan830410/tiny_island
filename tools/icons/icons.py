"""物品縮圖產生器（tools/icons.sh 呼叫；在 tiny-island-icons 容器裡跑）。

每張圖的像素在 pixels.py 的資料表裡：一張圖＝一份調色盤＋16 行字串，一個字元一格。
這支只負責把資料畫成 PNG、再拼一張給人看的總覽圖（contact sheet）。

  python icons.py build <game 目錄>                     照資料表產生全部 PNG 到各 mod 的 textures/
  python icons.py sheet <items.json> <game 目錄> <輸出 png>   拼總覽圖；items.json 由 list_items.lua 產生
"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

SIZE = 16          # 像素圖邊長（格）；跟專案現有的圖一致
SCALE = 8          # 總覽圖放大倍數
COLS = 6           # 總覽圖一列幾格
CELL_W, CELL_H = 380, 150   # 總覽圖一格的大小（像素）
FONT = "/usr/share/fonts/noto/NotoSansCJK-Regular.ttc"
FONT_INDEX = 2     # ttc 裡第 3 個是繁中（TC）字形


def hexrgba(s):
    s = s.lstrip("#")
    if len(s) == 6:
        s += "ff"
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4, 6))


def render(icon):
    """資料表的一筆 → 16×16 RGBA 圖。'.' 是透明。"""
    rows, pal = icon["px"], icon["pal"]
    if len(rows) != SIZE or any(len(r) != SIZE for r in rows):
        raise ValueError(f"{icon['file']}：像素資料不是 {SIZE}×{SIZE}")
    im = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = im.load()
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch == ".":
                continue
            if ch not in pal:
                raise ValueError(f"{icon['file']}：第 {y + 1} 行用了調色盤沒有的字元「{ch}」")
            px[x, y] = hexrgba(pal[ch])
    return im


def build(game):
    from pixels import ICONS
    seen = set()
    for icon in ICONS:
        icon["file"] = "island_item_" + icon["id"] + ".png"
        if icon["file"] in seen:
            raise ValueError(f"{icon['file']} 重複定義")
        seen.add(icon["file"])
        out = os.path.join(game, "mods", icon["mod"], "textures", icon["file"])
        im = render(icon)
        # 像素一樣就不重寫：PNG 每次編碼的位元組不一定相同，重寫會讓沒改的圖也出現在 diff 裡
        if os.path.exists(out) and list(Image.open(out).convert("RGBA").getdata()) == list(im.getdata()):
            continue
        im.save(out, optimize=True)
    print(f"產生了 {len(ICONS)} 張圖")
    # 資料表裡沒有的舊縮圖：物品改名或刪掉後留下來的，列出來給人刪（不自動刪）
    for mod in sorted({i["mod"] for i in ICONS}):
        tex = os.path.join(game, "mods", mod, "textures")
        for f in sorted(os.listdir(tex)):
            if f.startswith("island_item_") and f not in seen:
                print(f"資料表沒有這張、可能是沒人用的舊圖：{mod}/textures/{f}")


def _font(size):
    return ImageFont.truetype(FONT, size, index=FONT_INDEX)


def _checker(w, h, a=(236, 236, 228), b=(214, 214, 204), step=SCALE):
    """透明的地方畫淺色棋盤格，才看得出圖的輪廓"""
    im = Image.new("RGB", (w, h), a)
    d = ImageDraw.Draw(im)
    for y in range(0, h, step):
        for x in range(0, w, step):
            if (x // step + y // step) % 2:
                d.rectangle([x, y, x + step - 1, y + step - 1], fill=b)
    return im


def sheet(cells, out, title):
    """cells：[{im, label, note, warn}]；im 是 16×16（或更大）的 RGBA 圖"""
    rows = (len(cells) + COLS - 1) // COLS
    head = 60
    W, H = COLS * CELL_W, head + rows * CELL_H
    page = Image.new("RGB", (W, H), (250, 250, 246))
    d = ImageDraw.Draw(page)
    d.text((16, 14), f"{title}（{len(cells)} 樣）", font=_font(26), fill=(30, 30, 30))
    f_label, f_note = _font(22), _font(14)
    for i, c in enumerate(cells):
        x0, y0 = (i % COLS) * CELL_W, head + (i // COLS) * CELL_H
        big = c["im"].resize((SIZE * SCALE, SIZE * SCALE), Image.NEAREST)
        bg = _checker(big.width, big.height)
        bg.paste(big, (0, 0), big)
        page.paste(bg, (x0 + 8, y0 + 8))
        tx = x0 + 8 + big.width + 10
        y = y0 + 10
        for line in _wrap(c["label"], 10):
            d.text((tx, y), line, font=f_label, fill=(20, 20, 20))
            y += 28
        y += 4
        for line in _wrap(c.get("note", ""), 13):
            d.text((tx, y), line, font=f_note, fill=(90, 90, 90))
            y += 18
        for line in _wrap(c.get("warn", ""), 11):
            d.text((tx, y), line, font=f_note, fill=(200, 20, 20))
            y += 18
        d.rectangle([x0, y0, x0 + CELL_W - 1, y0 + CELL_H - 1], outline=(220, 220, 212))
    page.save(out)


def _wrap(s, n):
    return [s[i:i + n] for i in range(0, len(s), n)] if s else []


def sheet_from_items(items_json, game, out):
    items = json.load(open(items_json))
    cells = []
    for it in items:
        mod = it["name"].split(":")[0]
        # 還在借圖的（island_items.ICON_PENDING）：畫它現在借的那張（加工的只取底圖；構件沒寫縮圖的留白），紅字標出來
        image = it["image"].split("^")[0]
        path = os.path.join(game, "mods", mod, "textures", image)
        if not os.path.exists(path):
            path = os.path.join(game, "mods", "island_items", "textures", image)
        im = Image.open(path).convert("RGBA") if image and os.path.exists(path) else Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        cells.append({"im": im, "label": it["desc"], "note": it["name"].split(":")[1],
                      "warn": ("還沒畫：借 " + image.replace("island_item_", "").replace(".png", "") if image
                               else "還沒畫：沒有縮圖") if it.get("pending") else ""})
    # 預先畫好、物品還沒註冊的排在後面，紅字標出來
    from pixels import ICONS, PENDING
    registered = {it["image"] for it in items}
    for icon in ICONS:
        f = "island_item_" + icon["id"] + ".png"
        if f not in registered:
            cells.append({"im": render(dict(icon, file=f)), "label": PENDING.get(icon["id"], icon["id"]),
                          "note": icon["id"], "warn": "預先畫好，物品還沒註冊" if icon["id"] in PENDING
                          else "資料表有、遊戲裡沒有這樣東西"})
    sheet(cells, out, "物品縮圖總覽（放大 8 倍）")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "build":
        build(sys.argv[2])
    elif cmd == "sheet":
        sheet_from_items(sys.argv[2], sys.argv[3], sys.argv[4])
    else:
        sys.exit(__doc__)
