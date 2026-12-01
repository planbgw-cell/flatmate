"""Generate app icon / splash / branding PNGs from web flatmate_logo.png."""

from __future__ import annotations

import os

from PIL import Image

SRC = r"C:\Users\planb\Downloads\flatmate_logo.png"
OUT_ICON = r"c:\flatmate\flatmate_app\assets\icon"
OUT_BRAND = r"c:\flatmate\flatmate_app\assets\branding"
BG = (0xF9, 0xF8, 0xF6)


def near_bg(c: tuple[int, int, int, int], tol: int = 22) -> bool:
    r, g, b, a = c
    if a < 10:
        return True
    return (
        abs(r - BG[0]) <= tol and abs(g - BG[1]) <= tol and abs(b - BG[2]) <= tol
    )


def near_white(c: tuple[int, int, int, int], tol: int = 12) -> bool:
    r, g, b, a = c
    return a > 200 and r >= 255 - tol and g >= 255 - tol and b >= 255 - tol


def main() -> None:
    os.makedirs(OUT_ICON, exist_ok=True)
    os.makedirs(OUT_BRAND, exist_ok=True)

    im = Image.open(SRC).convert("RGBA")
    w, h = im.size
    pix = im.load()

    splash = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sp = splash.load()
    for y in range(h):
        for x in range(w):
            c = pix[x, y]
            if near_bg(c) or near_white(c):
                continue
            sp[x, y] = c

    bbox = splash.getbbox()
    assert bbox is not None
    content = splash.crop(bbox)
    cw, ch = content.size
    print("content", bbox, cw, ch)

    splash_out = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    scale = min(0.72 * 1024 / cw, 0.72 * 1024 / ch)
    nw, nh = int(cw * scale), int(ch * scale)
    resized = content.resize((nw, nh), Image.Resampling.LANCZOS)
    ox, oy = (1024 - nw) // 2, (1024 - nh) // 2
    splash_out.paste(resized, (ox, oy), resized)
    splash_path = os.path.join(OUT_ICON, "splash_logo.png")
    splash_out.save(splash_path, "PNG")
    print("wrote", splash_path)

    side = max(cw, ch)
    brand = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    brand.paste(content, ((side - cw) // 2, (side - ch) // 2), content)
    brand = brand.resize((1024, 1024), Image.Resampling.LANCZOS)
    brand_path = os.path.join(OUT_BRAND, "flatmate_logo.png")
    brand.save(brand_path, "PNG")
    print("wrote", brand_path)

    # Symbol only — cut before wordmark gap (~y 655 in source).
    sym_box = (bbox[0], bbox[1], bbox[2], min(bbox[3], 655))
    sym = splash.crop(sym_box)
    sb = sym.getbbox()
    assert sb is not None
    sym = sym.crop(sb)
    sw, sh = sym.size
    print("symbol", sw, sh)

    icon = Image.new("RGBA", (1024, 1024), (*BG, 255))
    iscale = min(0.58 * 1024 / sw, 0.58 * 1024 / sh)
    iw, ih = int(sw * iscale), int(sh * iscale)
    sym_r = sym.resize((iw, ih), Image.Resampling.LANCZOS)
    icon.paste(sym_r, ((1024 - iw) // 2, (1024 - ih) // 2), sym_r)
    icon_path = os.path.join(OUT_ICON, "app_icon.png")
    icon.convert("RGB").save(icon_path, "PNG")
    print("wrote", icon_path)

    fg = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    fscale = min(0.52 * 1024 / sw, 0.52 * 1024 / sh)
    fw, fh = int(sw * fscale), int(sh * fscale)
    sym_f = sym.resize((fw, fh), Image.Resampling.LANCZOS)
    fg.paste(sym_f, ((1024 - fw) // 2, (1024 - fh) // 2), sym_f)
    fg_path = os.path.join(OUT_ICON, "app_icon_foreground.png")
    fg.save(fg_path, "PNG")
    print("wrote", fg_path)

    mark = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    mscale = min(0.7 * 1024 / sw, 0.7 * 1024 / sh)
    mw, mh = int(sw * mscale), int(sh * mscale)
    sym_m = sym.resize((mw, mh), Image.Resampling.LANCZOS)
    mark.paste(sym_m, ((1024 - mw) // 2, (1024 - mh) // 2), sym_m)
    mark_path = os.path.join(OUT_BRAND, "flatmate_mark.png")
    mark.save(mark_path, "PNG")
    print("wrote", mark_path)
    print("done")


if __name__ == "__main__":
    main()
