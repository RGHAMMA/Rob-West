"""Paint the four breed skins onto the store horse's own photo layout.

The store horse wraps one side-view photo (a buckskin with a halter) around
every part, so a skin is simply a new picture of the same shape. This keeps the
photo's light and shade (muscles, hair) and repaints the colours per breed.

    python3 paint.py PHOTO.png OUTDIR
"""
import os, sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd

PHOTO, OUT = sys.argv[1], sys.argv[2]
W, H = 1024, 813  # same shape as the original (315 x 250); Roblox's max side is 1024
rng = np.random.default_rng(7)
os.makedirs(OUT, exist_ok=True)

# ---------- 1. clean the photo: drop the halter, bleed colour past the edges
src = np.asarray(Image.open(PHOTO).convert("RGB")).astype(float) / 255
h0, w0 = src.shape[:2]
lum0 = src @ [0.3, 0.59, 0.11]
white0 = (lum0 > 0.9) & (src.min(-1) > 0.85)
u0 = np.arange(w0)[None, :] / w0
t0 = np.arange(h0)[:, None] / h0
halter = (u0 > 0.80) & (t0 < 0.40) & (src[..., 2] / (src[..., 0] + 1e-3) > 0.55) & (lum0 > 0.10) & ~white0
halter = nd.binary_dilation(halter, iterations=2) & ~white0
EYE = (0.900, 0.148)  # centre of the eye in the photo (u across, t down)
halter &= ((u0 - EYE[0]) * w0 / 7) ** 2 + ((t0 - EYE[1]) * h0 / 5) ** 2 > 1  # never paint out the eye


def fill(img, known, rounds=80, sigma=1.5):
    """Fill unknown pixels from their known neighbours, growing inwards."""
    img = img.copy()
    known = known.copy()
    for _ in range(rounds):
        w = nd.gaussian_filter(known.astype(float), sigma)
        s = nd.gaussian_filter(img * known[..., None], (sigma, sigma, 0))
        grow = ~known & (w > 0.04)
        img[grow] = (s / np.maximum(w, 1e-4)[..., None])[grow]
        known |= grow
    return img


clean = fill(src, ~halter & ~white0, rounds=40)
inside0 = nd.binary_fill_holes(~white0)
inside0 = nd.binary_opening(inside0, iterations=1)
clean = fill(clean, inside0 & ~nd.binary_dilation(~inside0, iterations=1), rounds=30)  # bleed outwards

photo = np.asarray(Image.fromarray((clean.clip(0, 1) * 255).astype("uint8")).resize((W, H), Image.BICUBIC)).astype(float) / 255
inside = np.asarray(Image.fromarray(inside0.astype("uint8") * 255).resize((W, H), Image.BILINEAR)) > 127
L = photo @ [0.3, 0.59, 0.11]
u = np.arange(W)[None, :] / W
t = np.arange(H)[:, None] / H


def smooth(x, lo, hi):
    x = np.clip((x - lo) / (hi - lo), 0, 1)
    return x * x * (3 - 2 * x)


def noise(scale_px, seed):
    r = np.random.default_rng(seed).random((H // scale_px + 2, W // scale_px + 2))
    return np.asarray(Image.fromarray((r * 255).astype("uint8")).resize(((W // scale_px + 2) * scale_px, (H // scale_px + 2) * scale_px), Image.BICUBIC))[:H, :W] / 255


# ---------- 2. what to keep from the photo
points = smooth(nd.gaussian_filter(L, 1.2), 0.24, 0.12)  # mane, tail, lower legs, muzzle, eye
points = np.maximum(points, smooth(u, 0.075, 0.06))  # the whole tail
points = np.maximum(points, smooth(t, 0.86, 0.9))  # hooves and pasterns
body_mean = np.median(L[inside & (points < 0.2)])
broad = nd.gaussian_filter(L, 30)
detail = np.clip(L / np.maximum(broad, 0.05), 0.6, 1.45)  # fine muscle and hair
shade = np.clip(broad / body_mean, 0.55, 1.25) ** 0.5  # gentle big-shape shading
shade = np.where(points > 0.5, 1.0, shade)

# outlines in the photo (for stripes along the back and down the face)
ys, xs = np.indices((H, W))
top = np.where(inside.any(0), inside.argmax(0), H)[None, :]  # first horse row per column
below_top = ys - top  # pixels below the topline
front = np.where(inside.any(1), W - 1 - inside[:, ::-1].argmax(1), 0)[:, None]
behind_front = front - xs  # pixels back from the face profile


def col(c):
    return np.array(c, float)[None, None, :]


def paint(base_a, base_b, pts, layers, sheen=0.1, detail_amt=1.0, shade_amt=1.0):
    n = noise(48, 1) * 0.7 + noise(12, 2) * 0.3
    img = col(base_a) * (1 - n[..., None]) + col(base_b) * n[..., None]
    for mask, c in layers:
        img = img * (1 - mask[..., None]) + col(c) * mask[..., None]
    img = img * (1 - points[..., None]) + col(pts) * points[..., None]
    d = 1 + (detail - 1) * detail_amt
    s = 1 + (shade - 1) * shade_amt
    img = img * (d * s)[..., None] + (detail[..., None] - 1) * sheen
    return img


head = smooth(u, 0.80, 0.83) * smooth(t, 0.42, 0.36)
muzzle = smooth(u, 0.935, 0.955) * smooth(t, 0.20, 0.24) * head
lower_legs = smooth(t, 0.60, 0.66)
along_back = smooth(u, 0.07, 0.10) * smooth(u, 0.55, 0.50)

# Bay (Common): red-brown, black points, small white star
star = smooth(behind_front, 16, 9) * smooth(t, 0.065, 0.08) * smooth(t, 0.135, 0.12) * head
common = paint((0.47, 0.22, 0.10), (0.56, 0.28, 0.13), (0.07, 0.05, 0.04),
               [(lower_legs * 0.9, (0.09, 0.06, 0.05)), (muzzle * 0.6, (0.20, 0.10, 0.06)),
                (star, (0.93, 0.91, 0.86))])

# Dun (Mustang): sandy, dark stripe down the back, faint leg bars, dark points
dorsal = smooth(below_top, 24, 14) * along_back * (below_top >= -2)
bars = smooth(np.sin(t * 260), 0.4, 0.9) * smooth(t, 0.60, 0.64) * smooth(t, 0.80, 0.76) * 0.5
mustang = paint((0.70, 0.55, 0.32), (0.78, 0.63, 0.40), (0.14, 0.10, 0.07),
                [(dorsal * 0.9, (0.20, 0.14, 0.09)), (bars, (0.25, 0.18, 0.11)),
                 (muzzle * 0.6, (0.30, 0.22, 0.15))])

# Glossy black (Quarter Horse): black with a white blaze down the face
blaze = smooth(behind_front, 18, 11) * smooth(t, 0.06, 0.08) * smooth(t, 0.27, 0.24) * head
quarter = paint((0.07, 0.065, 0.065), (0.10, 0.09, 0.09), (0.05, 0.045, 0.045),
                [(blaze, (0.92, 0.90, 0.86))], sheen=0.22, shade_amt=0.6)
# the blaze shouldn't be eaten by the dark-muzzle points: repaint it on top
quarter = quarter * (1 - blaze[..., None] * 0.85) + col((0.90, 0.88, 0.84)) * (blaze[..., None] * 0.85) * detail[..., None]

# Leopard Appaloosa: white with dark spots (bigger and thicker on the rump), mottled muzzle
spots = np.zeros((H, W))
wob = noise(6, 3)
for _ in range(420):
    cx, cy = rng.random() * W, rng.random() * H
    rump = 1.0 if cx / W < 0.45 else 0.45
    if rng.random() > rump:
        continue
    r = rng.uniform(5, 13) * (1.25 if cx / W < 0.45 else 0.85) * (0.7 if cx / W > 0.8 else 1.0)
    rx, ry = r * rng.uniform(0.8, 1.25), r * rng.uniform(0.8, 1.25)
    d = np.sqrt(((xs - cx) / rx) ** 2 + ((ys - cy) / ry) ** 2) + (wob - 0.5) * 0.5
    spots = np.maximum(spots, smooth(d, 1.05, 0.9))
spots *= smooth(t, 0.70, 0.62)  # not on the lower legs
spots *= 1 - head * 0.85  # only faint freckles on the face
spots *= smooth(below_top, 8, 18)  # none along the topline (it smears over the back)
appaloosa = paint((0.86, 0.84, 0.79), (0.93, 0.91, 0.87), (0.20, 0.17, 0.15),
                  [(spots, (0.16, 0.12, 0.10)), (muzzle * 0.8, (0.55, 0.45, 0.43)),
                   (lower_legs * 0.5, (0.45, 0.40, 0.37))], sheen=0.05, shade_amt=0.7)

def add_eye(img, rim):
    """A dark, glossy eye with a soft lid ring and a small highlight, on both sides
    of the head (the photo is shared by both)."""
    ex, ey = EYE[0] * W, EYE[1] * H
    a = np.radians(-18)
    dx, dy = xs - ex, ys - ey
    rx_, ry_ = dx * np.cos(a) - dy * np.sin(a), dx * np.sin(a) + dy * np.cos(a)
    d = np.sqrt((rx_ / 19) ** 2 + (ry_ / 11.5) ** 2)
    lid = smooth(d, 1.55, 1.15) * (1 - smooth(d, 1.15, 0.95))
    ball = smooth(d, 1.05, 0.85)
    shine = smooth(np.hypot(xs - (ex + 5), ys - (ey - 4)), 4.0, 2.0)
    img = img * (1 - lid[..., None] * 0.8) + col(rim) * (lid[..., None] * 0.8)
    grad = smooth(d, 0.0, 1.0)[..., None]
    eyecol = col((0.10, 0.06, 0.04)) * (1 - grad) + col((0.03, 0.02, 0.015)) * grad
    img = img * (1 - ball[..., None]) + eyecol * ball[..., None]
    img = img * (1 - shine[..., None] * 0.85) + col((0.95, 0.95, 0.95)) * (shine[..., None] * 0.85)
    return img


common = add_eye(common, (0.10, 0.06, 0.04))
mustang = add_eye(mustang, (0.16, 0.11, 0.07))
quarter = add_eye(quarter, (0.32, 0.30, 0.29))
appaloosa = add_eye(appaloosa, (0.85, 0.80, 0.76))  # appaloosas show white around the eye

for name, img in (("Mustang", common), ("Common", mustang),  # bay is the Mustang, dun the Common
                   ("QuarterHorse", quarter), ("Appaloosa", appaloosa)):
    Image.fromarray((img.clip(0, 1) * 255).astype("uint8")).save(os.path.join(OUT, f"horse_{name}.png"))
    print("painted", name)
