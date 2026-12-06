from PIL import Image, ImageDraw, ImageFilter
S = 1024
SS = 4  # supersample
W = S * SS

def rr(draw, box, r, fill):
    draw.rounded_rectangle([int(v*SS) for v in box], radius=int(r*SS), fill=fill)

base = Image.new("RGBA", (W, W), (0, 0, 0, 0))

# Drop shadow
shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
rr(sd, (100, 116, 924, 940), 185, (0, 0, 0, 110))
shadow = shadow.filter(ImageFilter.GaussianBlur(22 * SS))
base.alpha_composite(shadow)

# Gradient squircle body (Big Sur grid: 824px body)
grad = Image.new("RGBA", (W, W))
top, bottom = (99, 102, 241), (37, 99, 235)   # indigo -> blue
gd = ImageDraw.Draw(grad)
for y in range(W):
    t = y / W
    c = tuple(int(top[i] + (bottom[i]-top[i]) * t) for i in range(3)) + (255,)
    gd.line([(0, y), (W, y)], fill=c)
mask = Image.new("L", (W, W), 0)
rr(ImageDraw.Draw(mask), (100, 100, 924, 924), 185, 255)
body = Image.new("RGBA", (W, W), (0, 0, 0, 0))
body.paste(grad, (0, 0), mask)
base.alpha_composite(body)

# Subtle top highlight
hl = Image.new("RGBA", (W, W), (0, 0, 0, 0))
hd = ImageDraw.Draw(hl)
for y in range(int(100*SS), int(520*SS)):
    a = int(38 * (1 - (y - 100*SS) / (420*SS)))
    hd.line([(0, y), (W, y)], fill=(255, 255, 255, max(a, 0)))
hl_masked = Image.new("RGBA", (W, W), (0, 0, 0, 0))
hl_masked.paste(hl, (0, 0), mask)
base.alpha_composite(hl_masked)

d = ImageDraw.Draw(base)
# Back card (stack effect)
rr(d, (300, 250, 760, 800), 54, (255, 255, 255, 90))
# Clipboard board
board_shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
rr(ImageDraw.Draw(board_shadow), (262, 282, 722, 842), 54, (15, 23, 80, 120))
board_shadow = board_shadow.filter(ImageFilter.GaussianBlur(14 * SS))
base.alpha_composite(board_shadow)
d = ImageDraw.Draw(base)
rr(d, (262, 270, 722, 830), 54, (255, 255, 255, 255))
# Clip ("cap") at the top
rr(d, (382, 212, 602, 318), 40, (30, 41, 59, 255))
rr(d, (442, 236, 542, 266), 15, (99, 102, 241, 255))
# Cards / lines on the board
rr(d, (318, 380, 666, 488), 22, (224, 231, 255, 255))
rr(d, (346, 412, 560, 432), 10, (99, 102, 241, 255))
rr(d, (346, 446, 500, 462), 8, (165, 180, 252, 255))
rr(d, (318, 514, 666, 622), 22, (241, 245, 249, 255))
rr(d, (346, 546, 600, 566), 10, (148, 163, 184, 255))
rr(d, (346, 580, 520, 596), 8, (203, 213, 225, 255))
rr(d, (318, 648, 666, 756), 22, (241, 245, 249, 255))
rr(d, (346, 680, 580, 700), 10, (148, 163, 184, 255))
rr(d, (346, 714, 470, 730), 8, (203, 213, 225, 255))

icon = base.resize((S, S), Image.LANCZOS)
icon.save("AppIcon-1024.png")
icon.save("AppIcon.icns", sizes=[(16,16),(32,32),(64,64),(128,128),(256,256),(512,512),(1024,1024)])
print("ok")
