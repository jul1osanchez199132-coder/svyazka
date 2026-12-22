"""Renders the launcher icon layers. Run from the project root: python3 design/make_icon.py"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageChops

S = 1728  # 4x supersampled 432 px adaptive layer
TOP, BOTTOM = (21, 148, 115), (9, 92, 76)
WHITE, MINT = (255, 255, 255, 255), (163, 236, 207, 255)

def ring(box, radius, width):
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle(box, radius, fill=255)
    d.rounded_rectangle([box[0] + width, box[1] + width, box[2] - width, box[3] - width], radius - width, fill=0)
    return mask

def foreground(c1=WHITE, c2=MINT):
    w, side, r, off = 92, 500, 190, 150
    c = S // 2
    a = [c - off // 2 - side // 2 - 35, c - off // 2 - side // 2 - 35]
    a += [a[0] + side, a[1] + side]
    b = [a[0] + off + 70, a[1] + off + 70, a[2] + off + 70, a[3] + off + 70]
    ma, mb = ring(a, r, w), ring(b, r, w)
    # Weave: ring A passes over B at the upper crossing, B over A at the lower one.
    gap = 26
    fat_a = ring([a[0] - gap, a[1] - gap, a[2] + gap, a[3] + gap], r + gap, w + 2 * gap)
    fat_b = ring([b[0] - gap, b[1] - gap, b[2] + gap, b[3] + gap], r + gap, w + 2 * gap)
    upper = Image.new("L", (S, S), 0)
    upper = Image.new("L", (S, S), 0)
    # Crossings sit on opposite sides of the main diagonal.
    ImageDraw.Draw(upper).polygon([(0, 0), (S, 0), (S, S)], fill=255)
    lower = ImageChops.invert(upper)
    vis_b = ImageChops.subtract(mb, ImageChops.multiply(fat_a, upper))
    vis_a = ImageChops.subtract(ma, ImageChops.multiply(fat_b, lower))
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    img.paste(Image.new("RGBA", (S, S), c2), (0, 0), vis_b)
    img.paste(Image.new("RGBA", (S, S), c1), (0, 0), vis_a)
    return img

def background():
    col = Image.new("RGBA", (1, S))
    for y in range(S):
        t = y / (S - 1)
        col.putpixel((0, y), tuple(round(p + (q - p) * t) for p, q in zip(TOP, BOTTOM)) + (255,))
    return col.resize((S, S))

fg, bg, mono = foreground(), background(), foreground(WHITE, WHITE)
legacy = Image.alpha_composite(bg, fg).crop((288, 288, 1440, 1440))
mask = Image.new("L", legacy.size, 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, 1151, 1151], 260, fill=255)
legacy.putalpha(mask)
res = Path("Android/app/src/main/res")
for name, k in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
    layer, small = round(108 * k), round(48 * k)
    for suffix, im, px in [("", legacy, small), ("_foreground", fg, layer),
                           ("_background", bg, layer), ("_monochrome", mono, layer)]:
        im.resize((px, px), Image.LANCZOS).save(res / f"mipmap-{name}" / f"ic_launcher{suffix}.png")
legacy.resize((576, 576), Image.LANCZOS).save("design/icon.png")
