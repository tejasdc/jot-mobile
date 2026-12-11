"""Turn the image model's cut-outs into the layer set every Gari deliverable is built from.
Reads  <cut>/scroll.png, <cut>/feather.png (RGBA, 1024, from key.py) and <raw>/writing.png.
Writes <layers>/scroll.png, roll-l.png, roll-r.png, sheet.png, scroll-shadow.png, feather.png,
feather-shadow.png, writing.png and layers.js (the geometry the animations read).
Nothing here draws art: it crops, places, blurs a silhouette for shadows and measures lines."""
import json, sys, numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage as ndi

cut, raw_writing, out = sys.argv[1], sys.argv[2], sys.argv[3]
S = 1024
BG, BG_DARK = '#F4EEE3', '#15120F'

# ---------------------------------------------------------------- placement on the 1024 stage
# The scroll is small and low-left, the feather long and up-right, and the pair is centred as
# one object inside the central 80% (iOS rounds the corners). SCROLL_SCALE keeps the unrolled
# height near 0.78 of the feather's length (his true-scale rule: 0.5 to 0.8).
SCROLL_SCALE, FEATHER_SCALE = 0.648, 0.513
NIB = (466, 614)                                 # where the nib touches; the scroll is placed from it
# measured on the scroll cut-out (px in its own 1024 frame)
ROLL_L_END, ROLL_R_START = 236, 786              # where the flat sheet meets each roll
PAPER = dict(x0=264, x1=762, y0=214)             # usable writing area on the sheet
LINE_TIGHTEN = 0.80                              # the model spaced its lines wider than a letter-writer would
SLOTS, WRITE_SLOT_FRONT = 10, 0.70               # lines shown; how far the newest line has got

def bbox(a, thr=128):
    ys, xs = np.where(a > thr); return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1

def despill(im):
    a = np.asarray(im).astype(np.float32)
    a[..., 2] = np.minimum(a[..., 2], a[..., 1] * 0.94)   # warm objects: blue never above green
    return Image.fromarray(a.astype(np.uint8), 'RGBA')

# ---------------------------------------------------------------- handwriting pitch (needed to place the scroll under the nib)
_w = np.asarray(Image.open(raw_writing).convert('L').resize((S, S), Image.LANCZOS)).astype(np.float32)
_a = np.clip((236 - _w) / (236 - 70), 0, 1); _on = (_a > 0.35).sum(1) > 6
_lab, _n = ndi.label(_on); _yc = [np.mean(np.where(_lab == r)[0]) for r in range(1, _n + 1) if (_lab == r).sum() >= 8]
_cols = np.where((_a > 0.35).sum(0) > 0)[0]; _pitch = float(np.median(np.diff(_yc))); _tw = _cols[-1] + 1 - _cols[0]

# ---------------------------------------------------------------- scroll
sc = despill(Image.open(f'{cut}/scroll.png'))
bx0, by0, bx1, by1 = bbox(np.asarray(sc)[..., 3])
sc = sc.crop((bx0, by0, bx1, by1))
_pw = (PAPER['x1'] - PAPER['x0']) * SCROLL_SCALE; _lh = LINE_TIGHTEN * _pitch * _pw / _tw
SCROLL_AT = (round(NIB[0] - (PAPER['x0'] - bx0) * SCROLL_SCALE - WRITE_SLOT_FRONT * _pw),
             round(NIB[1] - (PAPER['y0'] - by0) * SCROLL_SCALE - (SLOTS - 1 + 0.62) * _lh))
sw, sh = round(sc.width * SCROLL_SCALE), round(sc.height * SCROLL_SCALE)
sc_s = sc.resize((sw, sh), Image.LANCZOS)
stage = Image.new('RGBA', (S, S)); stage.paste(sc_s, SCROLL_AT); stage.save(f'{out}/scroll.png')
k = SCROLL_SCALE
def sx(x): return SCROLL_AT[0] + (x - bx0) * k
def sy(y): return SCROLL_AT[1] + (y - by0) * k
# pieces for unrolling: the two rolls, and the sheet that runs under them
rl_w = round((ROLL_L_END - bx0) * k) + 2
rr_x = round((ROLL_R_START - bx0) * k) - 2
sc_s.crop((0, 0, rl_w, sh)).save(f'{out}/roll-l.png')
sc_s.crop((rr_x, 0, sw, sh)).save(f'{out}/roll-r.png')
# the sheet alone: take the flat part and stretch its ends under the rolls so that a half-open
# scroll never shows a hole
flat = sc_s.crop((rl_w - 2, 0, rr_x + 2, sh))
flat.save(f'{out}/sheet.png')
# shadow: the scroll's own silhouette, pushed down-right and blurred (light is upper-left)
alpha = stage.split()[3]
def shadow(al, dx, dy, blur, op, col=(74, 48, 20)):
    sh_ = Image.new('L', (S, S)); sh_.paste(al, (dx, dy))
    sh_ = sh_.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * op))
    im = Image.new('RGBA', (S, S), col + (0,)); im.putalpha(sh_); return im
shd = Image.alpha_composite(shadow(alpha, 10, 16, 20, 0.26), shadow(alpha, 3, 5, 5, 0.30))
shd.save(f'{out}/scroll-shadow.png')

# ---------------------------------------------------------------- feather
fe = despill(Image.open(f'{cut}/feather.png'))
fa = np.asarray(fe)[..., 3]
fx0, fy0, fx1, fy1 = bbox(fa)
pad = 40
fe = fe.crop((fx0 - pad, fy0 - pad, fx1 + pad, fy1 + pad)); fa = np.asarray(fe)[..., 3]
# the nib is the opaque point furthest toward bottom-left
ys, xs = np.where(fa > 200); i = np.argmax(ys - xs); nib = (int(xs[i]) - 1, int(ys[i]) + 1)
j = np.argmax(xs - ys); length = float(np.hypot(xs[j] - nib[0], ys[j] - nib[1]))
reach = (float(xs[j] - nib[0]), float(ys[j] - nib[1]))
fe.save(f'{out}/feather.png')
fs = Image.new('RGBA', fe.size, (58, 36, 14, 0)); fs.putalpha(fe.split()[3]); fs.save(f'{out}/feather-shadow.png')

# ---------------------------------------------------------------- handwriting
wr = Image.open(raw_writing).convert('L').resize((S, S), Image.LANCZOS)
lum = np.asarray(wr).astype(np.float32)
a = np.clip((236 - lum) / (236 - 70), 0, 1)
ink = np.zeros((S, S, 4), np.uint8); ink[..., :3] = (58, 36, 18); ink[..., 3] = (a * 255).round()
Image.fromarray(ink, 'RGBA').save(f'{out}/writing.png')
rows = (a > 0.35).sum(1); on = rows > 6
lab, n = ndi.label(on)
lines = []
for r in range(1, n + 1):
    yy = np.where(lab == r)[0]
    if len(yy) < 8: continue
    cols = (a[yy.min():yy.max() + 1] > 0.35).sum(0) > 0
    xs = np.where(cols)[0]
    # words: runs of ink separated by gaps wider than a letter space
    words, start, gap = [], xs[0], 0
    for x in range(xs[0], xs[-1] + 2):
        if x <= xs[-1] and cols[x]:
            if gap >= 9 and x - gap > start: words.append([int(start), int(x - gap)]); start = x
            gap = 0
        else: gap += 1
    words.append([int(start), int(xs[-1] + 1)])
    lines.append(dict(yc=float((yy.min() + yy.max()) / 2), x0=int(xs[0]), x1=int(xs[-1] + 1), words=words))
pitch = float(np.median(np.diff([l['yc'] for l in lines])))
W = dict(src='writing.png', x0=min(l['x0'] for l in lines), x1=max(l['x1'] for l in lines), pitch=pitch, strip=pitch * LINE_TIGHTEN, lines=lines)

# ---------------------------------------------------------------- paper geometry on the stage
px0, px1 = sx(PAPER['x0']), sx(PAPER['x1'])
line_h = LINE_TIGHTEN * pitch * (px1 - px0) / (W['x1'] - W['x0'])
paper = dict(x=px0, y=sy(PAPER['y0']), w=px1 - px0, lineH=line_h, slots=SLOTS, front=WRITE_SLOT_FRONT)
nib_at = dict(x=px0 + WRITE_SLOT_FRONT * (px1 - px0), y=paper['y'] + (SLOTS - 1 + 0.62) * line_h)
char_h = np.median([np.ptp(np.where(lab == r)[0]) for r in range(1, n + 1)]) * (px1 - px0) / (W['x1'] - W['x0'])
feather_len = length * FEATHER_SCALE

G = dict(
    bg=BG, bgDark=BG_DARK,
    scroll=dict(src='scroll.png', shadow='scroll-shadow.png', rollOverlap=6,
                rollL=dict(src='roll-l.png', x=SCROLL_AT[0], y=SCROLL_AT[1], w=rl_w, h=sh),
                rollR=dict(src='roll-r.png', x=SCROLL_AT[0] + rr_x, y=SCROLL_AT[1], w=sw - rr_x, h=sh),
                sheet=dict(src='sheet.png', x=SCROLL_AT[0] + rl_w - 2, y=SCROLL_AT[1], w=flat.width, h=sh),
                box=dict(x=SCROLL_AT[0], y=SCROLL_AT[1], w=sw, h=sh)),
    feather=dict(src='feather.png', shadow='feather-shadow.png', nib=dict(x=nib[0], y=nib[1]), scale=FEATHER_SCALE, length=feather_len),
    writing=W, paper=paper, nibAt=nib_at,
)
open(f'{out}/layers.js', 'w').write('// written by tools/build_layers.py — geometry of the image-model layers\nwindow.GARI_LAYERS = ' + json.dumps(G, indent=1) + ';\n')
print('lines', len(lines), 'pitch', round(pitch, 1), 'lineH on stage', round(line_h, 1))
print('feather length', round(feather_len), 'scroll height', sh, 'ratio', round(sh / feather_len, 2))
print('character height', round(float(char_h), 1), 'feather:character', round(feather_len / float(char_h)), ': 1')
tip = (nib_at['x'] + reach[0] * FEATHER_SCALE, nib_at['y'] + reach[1] * FEATHER_SCALE)
print('nib at', nib_at, 'feather reaches', [round(v) for v in tip])
print('content box x', SCROLL_AT[0], '..', round(tip[0]), ' y', round(tip[1]), '..', SCROLL_AT[1] + sh)
