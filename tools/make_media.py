"""Builds the addon icon and the CurseForge page images.

    py tools/make_media.py

Writes:
  Media/Icon.tga                  in-game icon (addon list, window, minimap, toasts)
  curseforge/icon-400.png         CurseForge project avatar
  curseforge/icon-1024.png        large master of the icon
  curseforge/banner.png           header image for the description
  curseforge/how-it-works.png     five-step flow for the description
"""
import math
import os
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SS = 4  # supersampling factor

BG = (15, 17, 21)
SURFACE = (23, 26, 32)
SURFACE2 = (30, 34, 42)
BORDER = (42, 47, 56)
TEXT = (230, 232, 235)
DIM = (154, 163, 173)
GOLD_HI = (250, 222, 128)
GOLD = (242, 193, 78)
GOLD_LO = (196, 140, 40)
GOLD_RIM = (150, 100, 24)
GREEN = (74, 222, 128)
GREEN_LO = (22, 140, 72)
CLASSES = [(255, 255, 255), (255, 124, 10), (244, 140, 186), (0, 112, 221)]  # priest, druid, paladin, shaman

FONT_DIR = "C:/Windows/Fonts"


def font(name, size):
    return ImageFont.truetype(os.path.join(FONT_DIR, name), size)


def vgrad(w, h, top, bottom):
    g = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        g.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return g.resize((w, h))


def fill_shape(img, box, top, bottom, shape="ellipse", radius=0):
    """Paints a vertical gradient through an ellipse or rounded-rect mask."""
    w, h = img.size
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    if shape == "ellipse":
        d.ellipse(box, fill=255)
    else:
        d.rounded_rectangle(box, radius=radius, fill=255)
    x0, y0, x1, y1 = [round(v) for v in box]
    grad = Image.new("RGB", (w, h))
    grad.paste(vgrad(x1 - x0 + 1, y1 - y0 + 1, top, bottom), (x0, y0))
    img.paste(grad, (0, 0), mask)


def cross(cx, cy, arm, half):
    """Points of a plus sign centred on cx, cy."""
    a, l = arm / 2, half
    return [(cx - a, cy - l), (cx + a, cy - l), (cx + a, cy - a), (cx + l, cy - a),
            (cx + l, cy + a), (cx + a, cy + a), (cx + a, cy + l), (cx - a, cy + l),
            (cx - a, cy + a), (cx - l, cy + a), (cx - l, cy - a), (cx - a, cy - a)]


ICON_VARIANT = "stack"  # coin | stack | wings | rays  (compare with: py tools/make_media.py --sheet out.png)


def layer(S):
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def glow(img, S, box, color, alpha, blur):
    g = layer(S)
    ImageDraw.Draw(g).ellipse(box, fill=color + (alpha,))
    img.alpha_composite(g.filter(ImageFilter.GaussianBlur(blur)))


def draw_coin(img, S, cx, cy, r):
    """A face-on gold coin stamped with a green healing cross."""
    sh = layer(S)
    ImageDraw.Draw(sh).ellipse([cx - r, cy - r + S * 0.025, cx + r, cy + r + S * 0.025], fill=(0, 0, 0, 150))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(S * 0.02)))
    rgb = img.convert("RGB")
    fill_shape(rgb, [cx - r, cy - r, cx + r, cy + r], GOLD, GOLD_RIM)
    ri = r * 0.84
    fill_shape(rgb, [cx - ri, cy - ri, cx + ri, cy + ri], GOLD_HI, GOLD_LO)
    d = ImageDraw.Draw(rgb)
    d.ellipse([cx - ri, cy - ri, cx + ri, cy + ri], outline=GOLD_RIM, width=round(r * 0.033))
    # the cross, with a dark outline so it reads on gold
    arm, half = r * 0.46, r * 0.62
    d.polygon(cross(cx, cy + r * 0.017, arm + r * 0.14, half + r * 0.07), fill=(24, 60, 36))
    cm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(cm).polygon(cross(cx, cy, arm, half), fill=255)
    grad = Image.new("RGB", (S, S))
    grad.paste(vgrad(S, round(2 * half) + 2, (120, 240, 165), GREEN_LO), (0, round(cy - half)))
    rgb.paste(grad, (0, 0), cm)
    img.paste(rgb)
    # highlight on the upper left
    hl = layer(S)
    ImageDraw.Draw(hl).ellipse([cx - ri * 0.8, cy - ri * 0.92, cx + ri * 0.2, cy - ri * 0.3], fill=(255, 255, 255, 46))
    img.alpha_composite(hl.filter(ImageFilter.GaussianBlur(r * 0.08)))


def draw_stack(img, S, cx, bottom, rx, count):
    """Gold coins stacked on their sides, seen from slightly above."""
    ry, t = rx * 0.36, rx * 0.3
    sh = layer(S)
    ImageDraw.Draw(sh).ellipse([cx - rx * 1.1, bottom - ry * 0.9, cx + rx * 1.1, bottom + ry * 1.1], fill=(0, 0, 0, 140))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(S * 0.015)))
    rgb = img.convert("RGB")
    for i in range(count):
        top = bottom - t * (i + 1)
        # edge: body plus rounded underside, then the top face
        edge = Image.new("L", (S, S), 0)
        de = ImageDraw.Draw(edge)
        de.ellipse([cx - rx, top + t - ry, cx + rx, top + t + ry], fill=255)
        de.rectangle([cx - rx, top, cx + rx, top + t], fill=255)
        eg = Image.new("RGB", (S, S))
        eg.paste(vgrad(round(2 * rx) + 2, round(t + ry) + 2, GOLD_LO, GOLD_RIM), (round(cx - rx), round(top)))
        rgb.paste(eg, (0, 0), edge)
        d = ImageDraw.Draw(rgb)
        for k in range(1, 7):  # milled edge
            x = cx - rx + 2 * rx * k / 7
            d.line([x, top + ry * 0.2, x, top + t + ry * 0.6], fill=GOLD_RIM, width=max(1, round(rx * 0.03)))
        fill_shape(rgb, [cx - rx, top - ry, cx + rx, top + ry], GOLD_HI, GOLD)
        d.ellipse([cx - rx, top - ry, cx + rx, top + ry], outline=GOLD_RIM, width=max(1, round(rx * 0.04)))
        d.ellipse([cx - rx * 0.72, top - ry * 0.72, cx + rx * 0.72, top + ry * 0.72], outline=GOLD_LO, width=max(1, round(rx * 0.03)))
    img.paste(rgb)


def sparkle(img, S, cx, cy, L, color=(220, 255, 230)):
    """A four-point twinkle with a soft glow."""
    glow(img, S, [cx - L, cy - L, cx + L, cy + L], GREEN, 90, L * 0.5)
    w = L * 0.2
    ImageDraw.Draw(img).polygon([(cx, cy - L), (cx + w, cy - w), (cx + L, cy), (cx + w, cy + w),
                                 (cx, cy + L), (cx - w, cy + w), (cx - L, cy), (cx - w, cy - w)], fill=color)


def ellipse_poly(cx, cy, a, b, angle, n=48):
    ca, sa = math.cos(angle), math.sin(angle)
    pts = []
    for i in range(n):
        t = 2 * math.pi * i / n
        x, y = a * math.cos(t), b * math.sin(t)
        pts.append((cx + x * ca - y * sa, cy + x * sa + y * ca))
    return pts


def draw_wings(img, S, cx, cy, r):
    """Pale holy wings either side of the coin."""
    wing = layer(S)
    d = ImageDraw.Draw(wing)
    root = (cx + r * 0.45, cy - r * 0.1)
    # longest feather first so shorter ones layer on top
    feathers = [(-0.78, 1.55), (-0.5, 1.45), (-0.22, 1.28), (0.06, 1.05), (0.34, 0.8)]
    shades = [(196, 186, 156), (212, 203, 176), (226, 219, 196), (238, 233, 214), (250, 247, 236)]
    for (ang, length), col in zip(feathers, shades):
        a, b = r * length / 2, r * 0.15
        ex = root[0] + math.cos(ang) * a
        ey = root[1] + math.sin(ang) * a
        d.polygon(ellipse_poly(ex, ey, a, b, ang), fill=col, outline=(150, 135, 100))
    img.alpha_composite(wing)
    img.alpha_composite(wing.transpose(Image.FLIP_LEFT_RIGHT))


def draw_rays(img, S, cx, cy):
    """Golden light radiating from behind the coin."""
    rays = layer(S)
    d = ImageDraw.Draw(rays)
    L = S * 0.75
    for i in range(16):
        a = 2 * math.pi * i / 16 + math.pi / 16
        w = math.radians(5.5 if i % 2 else 3.5)
        d.polygon([(cx, cy), (cx + L * math.cos(a - w), cy + L * math.sin(a - w)),
                   (cx + L * math.cos(a + w), cy + L * math.sin(a + w))], fill=GOLD + (120 if i % 2 else 70,))
    # fade the rays out towards the edges
    fade = Image.new("L", (S, S), 0)
    df = ImageDraw.Draw(fade)
    for k in range(60, 0, -1):
        rr = S * 0.5 * k / 60
        df.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=round(255 * (1 - k / 60) ** 0.8))
    rays.putalpha(ImageChops.multiply(rays.getchannel("A"), fade))
    img.alpha_composite(rays.filter(ImageFilter.GaussianBlur(S * 0.006)))


def draw_icon(size, variant=None):
    variant = variant or ICON_VARIANT
    S = size * SS
    img = Image.new("RGBA", (S, S))
    img.paste(vgrad(S, S, SURFACE2, BG), (0, 0))

    if variant == "stack":
        glow(img, S, [S * 0.1, S * 0.08, S * 0.8, S * 0.78], GREEN, 70, S * 0.07)
        draw_stack(img, S, S * 0.66, S * 0.88, S * 0.2, 4)
        draw_coin(img, S, S * 0.42, S * 0.42, S * 0.3)
        sparkle(img, S, S * 0.84, S * 0.17, S * 0.07)
        sparkle(img, S, S * 0.12, S * 0.82, S * 0.045)
    elif variant == "wings":
        glow(img, S, [S * 0.08, S * 0.1, S * 0.92, S * 0.9], GREEN, 60, S * 0.08)
        draw_wings(img, S, S / 2, S * 0.55, S * 0.27)
        draw_coin(img, S, S / 2, S * 0.57, S * 0.27)
        sparkle(img, S, S * 0.5, S * 0.14, S * 0.06)
    elif variant == "rays":
        draw_rays(img, S, S / 2, S / 2)
        glow(img, S, [S * 0.2, S * 0.2, S * 0.8, S * 0.8], GREEN, 70, S * 0.06)
        draw_coin(img, S, S / 2, S / 2, S * 0.32)
        sparkle(img, S, S * 0.83, S * 0.2, S * 0.065)
        sparkle(img, S, S * 0.18, S * 0.8, S * 0.045)
    else:
        glow(img, S, [S * 0.14, S * 0.14, S * 0.86, S * 0.86], GREEN, 70, S * 0.07)
        draw_coin(img, S, S / 2, S / 2, S * 0.36)
    return img.resize((size, size), Image.LANCZOS)


def chip(d, x, y, text, f, dot, scale):
    pad, h = 22 * scale, 52 * scale
    tw = d.textlength(text, font=f)
    w = tw + pad * 2 + 22 * scale
    d.rounded_rectangle([x, y, x + w, y + h], radius=h / 2, fill=SURFACE, outline=BORDER, width=2 * scale)
    d.ellipse([x + pad, y + h / 2 - 6 * scale, x + pad + 12 * scale, y + h / 2 + 6 * scale], fill=dot)
    d.text((x + pad + 22 * scale, y + h / 2), text, font=f, fill=TEXT, anchor="lm")
    return w


def draw_banner():
    k = 2
    W, H = 1600 * k, 400 * k
    img = vgrad(W, H, SURFACE2, BG).convert("RGBA")
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([-200 * k, -150 * k, 700 * k, 550 * k], fill=GREEN + (36,))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(120 * k)))
    icon = draw_icon(280 * k)
    m = Image.new("L", icon.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, icon.size[0] - 1, icon.size[1] - 1], radius=48 * k, fill=255)
    img.paste(icon, (70 * k, 60 * k), m)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([70 * k, 60 * k, 350 * k - 1, 340 * k - 1], radius=48 * k, outline=BORDER, width=2 * k)

    x = 410 * k
    d.text((x, 92 * k), "Healers for Hire", font=font("segoeuib.ttf", 104 * k), fill=TEXT, anchor="lt")
    d.text((x, 222 * k), "Hire a healer for your dungeon run, paid in gold.", font=font("segoeui.ttf", 44 * k), fill=DIM, anchor="lt")
    f = font("seguisb.ttf", 30 * k)
    cx = x
    for text, dot in [("Browse healers", CLASSES[0]), ("Split the bill", GOLD), ("Shared wishlists", CLASSES[3]), ("Loot pact", GREEN)]:
        cx += chip(d, cx, 290 * k, text, f, dot, k) + 14 * k
    # class stripe along the bottom
    sw = W / 4
    for i, col in enumerate(CLASSES):
        d.rectangle([i * sw, H - 6 * k, (i + 1) * sw, H], fill=col)
    return to_page_width(img.convert("RGB"))


PAGE_W = 850  # CurseForge description images are at most this wide


def to_page_width(img):
    w, h = img.size
    return img.resize((PAGE_W, round(h * PAGE_W / w)), Image.LANCZOS)


def draw_flow():
    # Designed on a 1600-wide canvas with large type, so it stays readable at 850.
    k = 2
    W = 1600 * k
    steps = [
        ("Browse", "Find a healer by dungeon, price and rating."),
        ("Book", "Choose who pays and add your wishlist."),
        ("Pay", "Trade the gold. The healer confirms it."),
        ("Run", "Everyone sees who Needs on what."),
        ("Rate", "A receipt posts, then everyone rates."),
    ]
    n, gap, side, top, pad = len(steps), 18 * k, 40 * k, 150 * k, 22 * k
    cw = (W - 2 * side - gap * (n - 1)) / n
    ft, fb, fn = font("segoeuib.ttf", 44 * k), font("segoeui.ttf", 32 * k), font("segoeuib.ttf", 32 * k)
    lh = 42 * k  # body line height
    measure = ImageDraw.Draw(Image.new("RGB", (1, 1)))

    def wrap(body):
        lines, line = [], ""
        for w in body.split():
            trial = (line + " " + w).strip()
            if line and measure.textlength(trial, font=fb) > cw - 2 * pad:
                lines.append(line)
                line = w
            else:
                line = trial
        return lines + [line]

    wrapped = [wrap(body) for _, body in steps]
    body_top = 186 * k
    ch = body_top + max(len(l) for l in wrapped) * lh + 24 * k  # every card fits the longest text
    H = top + ch + 40 * k
    img = vgrad(W, H, SURFACE2, BG)
    d = ImageDraw.Draw(img)
    d.text((side, 46 * k), "How it works", font=font("segoeuib.ttf", 64 * k), fill=TEXT, anchor="lt")
    for i, (title, _) in enumerate(steps):
        x0 = side + i * (cw + gap)
        d.rounded_rectangle([x0, top, x0 + cw, top + ch], radius=20 * k, fill=SURFACE, outline=BORDER, width=2 * k)
        col = GOLD if i == 2 else GREEN
        d.ellipse([x0 + pad, top + 24 * k, x0 + pad + 64 * k, top + 88 * k], fill=col)
        d.text((x0 + pad + 32 * k, top + 56 * k), str(i + 1), font=fn, fill=BG, anchor="mm")
        d.text((x0 + pad, top + 118 * k), title, font=ft, fill=TEXT, anchor="lt")
        for j, line in enumerate(wrapped[i]):
            d.text((x0 + pad, top + body_top + j * lh), line, font=fb, fill=DIM, anchor="lt")
        if i < n - 1:
            ax, ay = x0 + cw + gap / 2, top + ch / 2
            d.polygon([(ax - 6 * k, ay - 10 * k), (ax + 6 * k, ay), (ax - 6 * k, ay + 10 * k)], fill=DIM)
    return to_page_width(img)


def draw_sheet(path):
    """Every icon variant side by side, at page size and at in-game sizes."""
    names = ["coin", "stack", "wings", "rays"]
    cell = 300
    sheet = Image.new("RGB", (cell * len(names), 420), BG)
    d = ImageDraw.Draw(sheet)
    f = font("seguisb.ttf", 20)
    for i, name in enumerate(names):
        x = i * cell + 22
        sheet.paste(draw_icon(256, name), (x, 22))
        sheet.paste(draw_icon(64, name), (x, 300))
        sheet.paste(draw_icon(32, name), (x + 80, 332))
        sheet.paste(draw_icon(20, name), (x + 128, 344))
        d.text((x + 170, 340), name, font=f, fill=TEXT, anchor="lm")
    sheet.save(path)


def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--sheet":
        draw_sheet(sys.argv[2])
        return
    media = os.path.join(ROOT, "Media")
    cf = os.path.join(ROOT, "curseforge")
    os.makedirs(media, exist_ok=True)
    os.makedirs(cf, exist_ok=True)
    draw_icon(128).convert("RGBA").save(os.path.join(media, "Icon.tga"))
    draw_icon(400).save(os.path.join(cf, "icon-400.png"))
    draw_icon(1024).save(os.path.join(cf, "icon-1024.png"))
    draw_banner().save(os.path.join(cf, "banner.png"))
    draw_flow().save(os.path.join(cf, "how-it-works.png"))
    print("Wrote Media/Icon.tga and curseforge/*.png")


if __name__ == "__main__":
    main()
