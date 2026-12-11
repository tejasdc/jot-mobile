"""Trace the image model's flat glyph art (black on white) into vector paths with Potrace and
assemble the keyboard-key mark. Nothing is drawn by hand: the scroll, its two written dashes and
the feather are traced shapes; this file only scales, places and knocks a gap between them.
Usage: build_glyph.py <scroll.png> <feather.png> <out-dir>"""
import json, sys, numpy as np, potrace
from PIL import Image
from scipy import ndimage as ndi

scroll_png, feather_png, out = sys.argv[1:4]
N = 1024

def load(p):
    im = Image.open(p).convert('L').resize((N, N), Image.LANCZOS)
    return np.asarray(im) < 128

def path_d(mask, tx=0.0, ty=0.0, k=1.0):
    bm = potrace.Bitmap(~mask)  # this Potrace port fills where the bitmap is False
    pl = bm.trace(turdsize=20, alphamax=1.0, opttolerance=0.4)
    f = lambda p: f'{(p.x * k + tx):.2f} {(p.y * k + ty):.2f}'
    d = []
    for c in pl:
        d.append('M' + f(c.start_point))
        for s in c.segments:
            if s.is_corner: d.append('L' + f(s.c) + 'L' + f(s.end_point))
            else: d.append('C' + f(s.c1) + ' ' + f(s.c2) + ' ' + f(s.end_point))
        d.append('Z')
    return ''.join(d)

def bbox(m):
    ys, xs = np.where(m); return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1

# ---- scroll: body (frame + rolls) and the written dashes are separate connected pieces
sc = load(scroll_png)
lab, n = ndi.label(sc)
sizes = ndi.sum(sc, lab, range(1, n + 1))
body = lab == (int(np.argmax(sizes)) + 1)
dashes = []
for i, s in enumerate(sizes):
    if i == int(np.argmax(sizes)) or s < 400: continue
    m = lab == i + 1; x0, y0, x1, y1 = bbox(m)
    dashes.append((y0, m))
dashes = [m for _, m in sorted(dashes, key=lambda t: t[0])]

# ---- feather
fe = load(feather_png)
ys, xs = np.where(fe); i = np.argmax(ys - xs); nib = (float(xs[i]), float(ys[i]))

# ---- the mark, on a 100-unit square. The feather is the subject (it is the name), the scroll
# is where it writes. Sizes were chosen by looking at the mark inside a real 40 pt key.
V = 100
sx0, sy0, sx1, sy1 = bbox(body)
SC_W = 50.0; ks = SC_W / (sx1 - sx0); SC_X, SC_Y = 3.0, 87.0 - (sy1 - sy0) * ks
st = (SC_X - sx0 * ks, SC_Y - sy0 * ks)
fx0, fy0, fx1, fy1 = bbox(fe)
FE_LEN = 80.0; kf = FE_LEN / float(np.hypot(fx1 - fx0, fy1 - fy0))
# nib lands at the end of the lower dash
d_last = dashes[-1]; dx0, dy0, dx1, dy1 = bbox(d_last)
nib_at = (dx1 * ks + st[0] + 3.5, (dy0 + dy1) / 2 * ks + st[1])
ft = (nib_at[0] - nib[0] * kf, nib_at[1] - nib[1] * kf)

parts = dict(
    viewBox=V,
    scroll=path_d(body, st[0], st[1], ks),
    dashes=[dict(d=path_d(m, st[0], st[1], ks), box=[float(v) for v in (bbox(m)[0] * ks + st[0], bbox(m)[1] * ks + st[1], bbox(m)[2] * ks + st[0], bbox(m)[3] * ks + st[1])]) for m in dashes],
    feather=path_d(fe, ft[0], ft[1], kf),
    nib=[nib_at[0], nib_at[1]],
)
open(f'{out}/glyph-parts.js', 'w').write('// written by tools/build_glyph.py — Potrace outlines of the image-model glyph art\nwindow.GARI_GLYPH = ' + json.dumps(parts) + ';\n')

GAP = 5.0   # clear ground between feather and scroll where they cross, so both stay readable small
def svg(colour, with_scroll=True):
    dash = ''.join(f'<path d="{d["d"]}"/>' for d in parts['dashes'])
    if not with_scroll:
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {V} {V}" fill="{colour}" fill-rule="evenodd"><path d="{parts["feather"]}"/></svg>'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {V} {V}" fill="{colour}" fill-rule="evenodd">'
            f'<mask id="k" maskUnits="userSpaceOnUse" x="0" y="0" width="{V}" height="{V}"><rect width="{V}" height="{V}" fill="#fff"/>'
            f'<path d="{parts["feather"]}" fill="#000" stroke="#000" stroke-width="{GAP}" stroke-linejoin="round"/></mask>'
            f'<g mask="url(#k)"><path d="{parts["scroll"]}"/>{dash}</g><path d="{parts["feather"]}"/></svg>')
open(f'{out}/gari-key-glyph.svg', 'w').write(svg('currentColor'))
open(f'{out}/gari-key-glyph-feather-only.svg', 'w').write(svg('currentColor', False))
print('dashes', len(dashes), 'nib', [round(v, 1) for v in nib_at], 'feather box', [round(v * kf + t, 1) for v, t in ((fx0, ft[0]), (fy0, ft[1]), (fx1, ft[0]), (fy1, ft[1]))])
