"""Cut an object off the flat blue ground the image model was asked for.
Usage: key.py in.png out.png  -> RGBA, tightly cropped is NOT applied (keeps 1024 canvas)."""
import sys, numpy as np
from PIL import Image
from scipy import ndimage as ndi
src, dst = sys.argv[1], sys.argv[2]
im = np.asarray(Image.open(src).convert('RGB')).astype(np.float32) / 255
# ground colour = median of the border
b = np.concatenate([im[:12].reshape(-1, 3), im[-12:].reshape(-1, 3), im[:, :12].reshape(-1, 3), im[:, -12:].reshape(-1, 3)])
bg = np.median(b, axis=0)
r, g, bl = im[..., 0], im[..., 1], im[..., 2]
# blueness: how much blue exceeds the warm channels (object is warm: r>=g>=b)
blue = np.clip(bl - np.maximum(r, g), 0, 1)
bgblue = bg[2] - max(bg[0], bg[1])
a = 1 - np.clip(blue / (bgblue * 0.80), 0, 1)
a = np.clip((a - 0.06) / 0.88, 0, 1)
# un-mix the ground out of semi-transparent pixels: C = a*F + (1-a)*bg
aa = np.maximum(a, 0.04)[..., None]
fg = np.clip((im - (1 - aa) * bg) / aa, 0, 1)
# despill: blue may not exceed the warmer channels
lim = np.maximum(fg[..., 0], fg[..., 1])
fg[..., 2] = np.minimum(fg[..., 2], lim * 0.92)
# drop specks not connected to the main object
lab, n = ndi.label(a > 0.5)
if n > 1:
    sizes = ndi.sum(a > 0.5, lab, range(1, n + 1))
    keep = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 0.002 * a.size])
    keep = ndi.binary_dilation(keep, iterations=14)
    a = a * keep
out = np.dstack([fg, a])
Image.fromarray((out * 255).round().astype(np.uint8), 'RGBA').save(dst)
ys, xs = np.where(a > 0.5)
print(dst, 'bbox', xs.min(), ys.min(), xs.max(), ys.max())
