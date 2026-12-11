"""Place the image model's dimensional scroll and feather (cut off their blue ground by key.py)
on one 1024 stage as separate planes for the tilt clip, with silhouette shadows.
Usage: build_3d.py <cut-dir> <hero.png> <out-dir>"""
import sys, numpy as np
from PIL import Image, ImageFilter
cut, hero, out = sys.argv[1:4]
S = 1024
def despill(im):
    a = np.asarray(im).astype(np.float32); a[..., 2] = np.minimum(a[..., 2], a[..., 1] * 0.94)
    return Image.fromarray(a.astype(np.uint8), 'RGBA')
def place(im, k, dx, dy):
    w = round(S * k); st = Image.new('RGBA', (S, S)); st.alpha_composite(im.resize((w, w), Image.LANCZOS), (dx, dy)) if dx >= 0 and dy >= 0 else st.paste(im.resize((w, w), Image.LANCZOS), (dx, dy)); return st
def shadow(al, dx, dy, blur, op):
    sh = Image.new('L', (S, S)); sh.paste(al, (dx, dy)); sh = sh.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * op))
    im = Image.new('RGBA', (S, S), (74, 48, 20, 0)); im.putalpha(sh); return im
sc = despill(Image.open(f'{cut}/3d-scroll.png')); fe = despill(Image.open(f'{cut}/3d-feather.png'))
KS, KF, SHIFT = 0.78, 0.50, (55, 165)
NIB_ON_SCROLL = (560, 628)                      # where the newest gold marks end, in the scroll's own frame
fa = np.asarray(fe)[..., 3]; ys, xs = np.where(fa > 200); i = np.argmax(ys - xs); nib = (int(xs[i]), int(ys[i]))
nib_at = (round(NIB_ON_SCROLL[0] * KS) + SHIFT[0], round(NIB_ON_SCROLL[1] * KS) + SHIFT[1])
scp = place(sc, KS, SHIFT[0], SHIFT[1]); fep = place(fe, KF, nib_at[0] - round(nib[0] * KF), nib_at[1] - round(nib[1] * KF))
scp.save(f'{out}/scroll.png'); fep.save(f'{out}/feather.png')
shadow(scp.split()[3], 0, 0, 22, 0.30).save(f'{out}/scroll-shadow.png')
shadow(fep.split()[3], 0, 0, 10, 0.24).save(f'{out}/feather-shadow.png')
open(f'{out}/planes.js', 'w').write(f'window.GARI_3D = {{ nib: [{nib_at[0]}, {nib_at[1]}] }};\n')
# the still: the model's own low-camera render, cropped so the object sits centred in the square
h = Image.open(hero).convert('RGB'); n = h.width
a = np.asarray(h).astype(np.int32); bg = a[:20, :20].reshape(-1, 3).mean(0)
m = np.abs(a - bg).sum(2) > 60; ys, xs = np.where(m)
cx, cy, side = (xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2, max(np.ptp(xs), np.ptp(ys)) / 0.70
x0 = int(min(max(cx - side / 2, 0), n - side)); y0 = int(min(max(cy - side / 2, 0), n - side))
h.crop((x0, y0, x0 + int(side), y0 + int(side))).resize((S, S), Image.LANCZOS).save(f'{out}/icon-3d-1024.png')
print('nib', nib_at, 'still crop', x0, y0, int(side), 'of', n)
