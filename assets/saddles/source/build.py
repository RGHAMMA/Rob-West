"""Builds the Rob West saddles in Blender, fitted to the store horse.

Run headless:  HORSE_OBJ=path/to/Export.obj python3 build.py out_dir
(pip install bpy, Blender 5.3).  Writes:
  out_dir/Saddles.blend   every saddle sitting on the horse (one per scene collection)
  out_dir/Saddles.obj/.mtl  for Studio's 3D importer (one import, all saddles)

How the fit works: every leather piece is laid on the horse's own body. For each
spot along the back we cast rays at the horse from outside, so a piece's
underside follows the back, withers and barrel exactly; pieces stack outward in
thin layers (lining, skirt, fender, jockey, seat). Below the widest point of the
barrel the fenders hang straight down instead of following the belly in.

Each saddle's parts are joined by colour slot and named <Saddle>_<Slot>:
  Main, Accent  the two colours players pick
  Metal         stirrup irons, conchos, rings (finish set by rarity)
  Natural       sheepskin lining, cinch, rope (fixed)
plus Fit_Torso, a copy of the horse's torso, which the game lines up with the
real torso so every saddle lands in the same place it sits here.
"""
import math, os, sys
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

OBJ = os.environ.get("HORSE_OBJ", "Export.obj")
OUT = sys.argv[-1] if len(sys.argv) > 1 and not sys.argv[-1].endswith(".py") else "out"
os.makedirs(OUT, exist_ok=True)

# ---------------------------------------------------------------------------
# Horse and its surface
# ---------------------------------------------------------------------------
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=OBJ, use_split_groups=True)
HORSE = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
horse_col = bpy.data.collections.new("Horse")
bpy.context.scene.collection.children.link(horse_col)
for o in HORSE.values():
    for c in o.users_collection:
        c.objects.unlink(o)
    horse_col.objects.link(o)

_bm = bmesh.new()
for n in ("torso", "torsoback", "neck"):
    o = HORSE[n]
    t = bmesh.new()
    t.from_mesh(o.data)
    t.transform(o.matrix_world)
    me = bpy.data.meshes.new("tmp")
    t.to_mesh(me)
    _bm.from_mesh(me)
    bpy.data.meshes.remove(me)
BVH = BVHTree.FromBMesh(_bm)

tv = [HORSE["torso"].matrix_world @ v.co for v in HORSE["torso"].data.vertices]
X0 = (min(v.x for v in tv) + max(v.x for v in tv)) / 2  # horse centre line
ZC = 6.2  # barrel axis height (horse coordinates, studs)
GROUND = min((o.matrix_world @ v.co).z for o in HORSE.values() for v in o.data.vertices)

# radius of the horse's outer surface around the barrel axis, R[y][theta]
Y0, Y1, DY = 627.6, 635.0, 0.05
NY = int(round((Y1 - Y0) / DY)) + 1
NT = 91  # theta 0..180 in 2 degree steps (0 = straight up, 90 = side, 180 = belly)


def _cast(y, th):
    d = Vector((math.sin(th), 0, math.cos(th)))
    best = []
    for side in (1, -1):
        dd = Vector((d.x * side, 0, d.z))
        hit = BVH.ray_cast(Vector((X0, y, ZC)) + dd * 4, -dd)
        if hit[0] is not None:
            best.append(4 - hit[3])
    return sum(best) / len(best) if best else None


R = []
for i in range(NY):
    y = Y0 + i * DY
    row = [_cast(y, math.radians(j * 2)) for j in range(NT)]
    # fill misses from neighbours
    last = next((r for r in row if r is not None), 0.8)
    for j in range(NT):
        if row[j] is None:
            row[j] = last
        last = row[j]
    R.append(row)


def _blur(a, ry, rt, passes):
    for _ in range(passes):
        b = [row[:] for row in a]
        for i in range(NY):
            for j in range(NT):
                s, n = 0.0, 0
                for di in range(-ry, ry + 1):
                    for dj in range(-rt, rt + 1):
                        ii, jj = i + di, j + dj
                        if 0 <= ii < NY and 0 <= jj < NT:
                            s += a[ii][jj]
                            n += 1
                b[i][j] = s / n
        a = b
    return a


R = _blur(R, 3, 3, 3)  # the horse is low-poly: smooth the facets out


def rad(y, th):
    fi = min(max((y - Y0) / DY, 0), NY - 1.001)
    fj = min(max(math.degrees(abs(th)) / 2, 0), NT - 1.001)
    i, j = int(fi), int(fj)
    a, b = fi - i, fj - j
    return (R[i][j] * (1 - a) * (1 - b) + R[i + 1][j] * a * (1 - b)
            + R[i][j + 1] * (1 - a) * b + R[i + 1][j + 1] * a * b)


def true_pt(y, th, off=0.0):
    """Point on the horse's real surface (wraps under the belly), pushed out by off."""
    r = rad(y, th)
    d = Vector((math.sin(th), 0, math.cos(th)))
    # outward normal from the radius slope
    e = 0.02
    dr = (rad(y, th + e) - rad(y, th - e)) / (2 * e)
    t = Vector((math.cos(th), 0, -math.sin(th)))  # d(dir)/dth
    tangent = t * r + d * dr
    n = Vector((tangent.z, 0, -tangent.x)).normalized()
    if n.dot(d) < 0:
        n = -n
    return Vector((X0, y, ZC)) + d * r + n * off


# arc-length tables per y (right side), with a straight drop below the widest point
_ARC = {}


def _widest_theta_raw(y):
    best, bt = -1e9, math.radians(90)
    for k in range(40, 141, 2):
        th = math.radians(k)
        x = true_pt(y, th).x
        if x > best:
            best, bt = x, th
    return bt


_TW = [_widest_theta_raw(Y0 + i * DY) for i in range(NY)]
for _ in range(6):  # smooth along the horse so the hang line is even
    _TW = [sum(_TW[max(0, i - 6):i + 7]) / len(_TW[max(0, i - 6):i + 7]) for i in range(NY)]


def widest_theta(y):
    fi = min(max((y - Y0) / DY, 0), NY - 1.001)
    i = int(fi)
    return _TW[i] + (_TW[i + 1] - _TW[i]) * (fi - i)


def _table(y):
    key = round(y, 3)
    if key in _ARC:
        return _ARC[key]
    tw = widest_theta(y)
    n = max(int(math.degrees(tw)), 4)
    ths = [tw * k / n for k in range(n + 1)]
    pts = [true_pt(y, t) for t in ths]
    ds = [0.0]
    for k in range(1, len(pts)):
        ds.append(ds[-1] + (pts[k] - pts[k - 1]).length)
    _ARC[key] = (ths, ds)
    return _ARC[key]


def surf(y, d, off=0.0):
    """Point d studs down the side from the spine (negative d = left side),
    following the back to the widest point of the barrel, then hanging straight
    down. off pushes it outward (studs)."""
    ths, ds = _table(y)
    side = 1 if d >= 0 else -1
    d = abs(d)
    if d <= ds[-1]:
        k = 0
        while k < len(ds) - 2 and ds[k + 1] < d:
            k += 1
        f = (d - ds[k]) / max(ds[k + 1] - ds[k], 1e-6)
        th = ths[k] + (ths[k + 1] - ths[k]) * min(max(f, 0), 1)
        p = true_pt(y, th, off)
    else:
        p = true_pt(y, ths[-1], 0)
        p = Vector((p.x + off, p.y, p.z - (d - ds[-1])))
    if side < 0:
        p = Vector((2 * X0 - p.x, p.y, p.z))
    return p


def widest_d(y):
    return _table(y)[1][-1]


def d_at_z(y, z):
    """How far down the side (d) the hanging part reaches height z."""
    wz = surf(y, widest_d(y), 0).z
    return widest_d(y) + max(wz - z, 0)


def normal_at(y, d):
    a = surf(y, d, 0)
    b = surf(y, d, 0.1)
    return (b - a).normalized()


# ---------------------------------------------------------------------------
# Mesh builders
# ---------------------------------------------------------------------------
PIECES = []  # (slot, bmesh) for the saddle being built


def add(slot, bm):
    PIECES.append((slot, bm))


def slab(nu, nv, top, bot, slot, close_u=False):
    """Closed solid from two grids: top(u, v) and bot(u, v), u, v in 0..1."""
    bm = bmesh.new()
    T = [[bm.verts.new(top(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
    B = [[bm.verts.new(bot(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
    for i in range(nu):
        for j in range(nv):
            bm.faces.new((T[i][j], T[i + 1][j], T[i + 1][j + 1], T[i][j + 1]))
            bm.faces.new((B[i][j], B[i][j + 1], B[i + 1][j + 1], B[i + 1][j]))
    for i in range(nu):
        bm.faces.new((T[i][0], B[i][0], B[i + 1][0], T[i + 1][0]))
        bm.faces.new((T[i + 1][nv], B[i + 1][nv], B[i][nv], T[i][nv]))
    for j in range(nv):
        bm.faces.new((T[0][j + 1], B[0][j + 1], B[0][j], T[0][j]))
        bm.faces.new((T[nu][j], B[nu][j], B[nu][j + 1], T[nu][j + 1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add(slot, bm)
    return bm


def rounded(half, r, x):
    """Half-height of a rounded-corner box edge at x (|x| <= half)."""
    dist = half - abs(x)
    if dist >= r:
        return 0.0
    return r - math.sqrt(max(r * r - (r - dist) ** 2, 0))


def skirt_piece(slot, yc, half_len, depth, r, off0, off1, nu=20, nv=16, top_d=None,
                lift=None):
    """A piece over the back, crossing the spine, both sides at once.
    yc/half_len: where it runs along the back. depth: how far down each side.
    r: corner rounding (bottom corners). top_d: if set, the piece is two side
    pieces starting this far down from the spine (a gap at the spine)."""
    def dm(u):
        y = yc + (2 * u - 1) * half_len
        return y, depth - rounded(half_len, r, y - yc)

    if top_d is None:
        def f(off):
            def g(u, v):
                y, D = dm(u)
                lf = lift(u, v) if lift else 0
                return surf(y, (2 * v - 1) * D, off + lf)
            return g
        slab(nu, nv, f(off1), f(off0), slot)
    else:
        for side in (1, -1):
            def f(off, side=side):
                def g(u, v):
                    y, D = dm(u)
                    lf = lift(u, v) if lift else 0
                    return surf(y, side * (top_d + v * max(D - top_d, 0.01)), off + lf)
                return g
            slab(nu, nv // 2, f(off1), f(off0), slot)


def hang_piece(slot, yc, d0, d1, w0, w1, r_bot, off0, off1, lean=0.0, nu=8, nv=16,
               sides=(1, -1), w_fn=None):
    """A piece hanging down a side (fender, flap): from d0 to d1 down the side,
    w0 wide (along the back) at the top, w1 at the bottom, rounded bottom
    corners r_bot. lean shifts the bottom forward (+) or back."""
    for side in sides:
        def f(off, side=side):
            def g(u, v):
                d = d0 + v * (d1 - d0)
                w = w_fn(v) if w_fn else w0 + (w1 - w0) * v
                # rounded bottom
                dist = d1 - d
                if dist < r_bot:
                    w = w - (r_bot - math.sqrt(max(r_bot ** 2 - (r_bot - dist) ** 2, 0)))
                y = yc + lean * v + (2 * u - 1) * max(w, 0.005)
                return surf(y, side * d, off)
            return g
        slab(nu, nv, f(off1), f(off0), slot)


def strip(slot, pts, width, thick, normals, ends=True):
    """A flat strap along pts (list of Vector), lying flat against normals."""
    bm = bmesh.new()
    rows = []
    n = len(pts)
    for i, p in enumerate(pts):
        a = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
        a.normalize()
        nn = normals[i].normalized()
        s = a.cross(nn).normalized() * (width / 2)
        t = nn * (thick / 2)
        rows.append([bm.verts.new(p + s + t), bm.verts.new(p - s + t),
                     bm.verts.new(p - s - t), bm.verts.new(p + s - t)])
    for i in range(n - 1):
        for k in range(4):
            bm.faces.new((rows[i][k], rows[i][(k + 1) % 4], rows[i + 1][(k + 1) % 4], rows[i + 1][k]))
    if ends:
        bm.faces.new(rows[0][::-1])
        bm.faces.new(rows[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add(slot, bm)


def tube(slot, pts, radius, seg=8, closed=False):
    bm = bmesh.new()
    rings = []
    n = len(pts)
    prev_side = None
    for i, p in enumerate(pts):
        if closed:
            a = pts[(i + 1) % n] - pts[(i - 1) % n]
        else:
            a = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
        a.normalize()
        up = Vector((0, 0, 1)) if abs(a.z) < 0.9 else Vector((1, 0, 0))
        s = a.cross(up).normalized() if prev_side is None else (prev_side - a * prev_side.dot(a)).normalized()
        prev_side = s
        t = a.cross(s).normalized()
        rings.append([bm.verts.new(p + (s * math.cos(2 * math.pi * k / seg) + t * math.sin(2 * math.pi * k / seg)) * radius)
                      for k in range(seg)])
    last = n if closed else n - 1
    for i in range(last):
        r0, r1 = rings[i], rings[(i + 1) % n]
        for k in range(seg):
            bm.faces.new((r0[k], r0[(k + 1) % seg], r1[(k + 1) % seg], r1[k]))
    if not closed:
        bm.faces.new(rings[0][::-1])
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add(slot, bm)


def disc(slot, centre, normal, radius, thick, seg=12, dome=0.0):
    """A round plate (concho) lying on a surface."""
    bm = bmesh.new()
    n = normal.normalized()
    s = n.cross(Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))).normalized()
    t = n.cross(s)
    bot = [bm.verts.new(centre + (s * math.cos(a) + t * math.sin(a)) * radius)
           for a in [2 * math.pi * k / seg for k in range(seg)]]
    top = [bm.verts.new(centre + n * thick + (s * math.cos(a) + t * math.sin(a)) * radius * 0.85)
           for a in [2 * math.pi * k / seg for k in range(seg)]]
    tip = bm.verts.new(centre + n * (thick + dome))
    for k in range(seg):
        k2 = (k + 1) % seg
        bm.faces.new((bot[k], bot[k2], top[k2], top[k]))
        bm.faces.new((top[k], top[k2], tip))
    bm.faces.new(bot[::-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add(slot, bm)


def rosette(slot, y, d, size, off, petals=5):
    """A raised tooled flower (floral carving) on the leather."""
    def f(o):
        def g(u, v):
            a = u * 2 * math.pi
            rr = size * v * (0.72 + 0.28 * math.cos(petals * a))
            return surf(y + rr * math.cos(a), d + rr * math.sin(a), o)
        return g
    slab(petals * 4, 2, f(off + 0.022), f(off - 0.01), slot)


def cylinder(slot, base, axis, r0, r1, length, seg=12, cap=True):
    bm = bmesh.new()
    a = axis.normalized()
    s = a.cross(Vector((1, 0, 0)) if abs(a.x) < 0.9 else Vector((0, 1, 0))).normalized()
    t = a.cross(s)
    ring0 = [bm.verts.new(base + (s * math.cos(2 * math.pi * k / seg) + t * math.sin(2 * math.pi * k / seg)) * r0) for k in range(seg)]
    top = base + a * length
    ring1 = [bm.verts.new(top + (s * math.cos(2 * math.pi * k / seg) + t * math.sin(2 * math.pi * k / seg)) * r1) for k in range(seg)]
    for k in range(seg):
        bm.faces.new((ring0[k], ring0[(k + 1) % seg], ring1[(k + 1) % seg], ring1[k]))
    if cap:
        bm.faces.new(ring0[::-1])
        bm.faces.new(ring1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add(slot, bm)


def oval_cap(slot, centre, axis, rx, ry, thick, seg=16, fwd=Vector((0, 1, 0))):
    """Horn cap: an oval disc, rx across the horse, ry along it."""
    bm = bmesh.new()
    a = axis.normalized()
    f = (fwd - a * fwd.dot(a)).normalized()
    s = f.cross(a).normalized()
    pts = [(s * math.cos(2 * math.pi * k / seg) * rx + f * math.sin(2 * math.pi * k / seg) * ry) for k in range(seg)]
    b = [bm.verts.new(centre + p) for p in pts]
    t = [bm.verts.new(centre + a * thick + p * 0.96) for p in pts]
    for k in range(seg):
        bm.faces.new((b[k], b[(k + 1) % seg], t[(k + 1) % seg], t[k]))
    bm.faces.new(b[::-1])
    bm.faces.new(t)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add(slot, bm)


# ---------------------------------------------------------------------------
# Shared saddle parts
# ---------------------------------------------------------------------------
def smooth(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0), 1)
    return t * t * (3 - 2 * t)


def tree(S, seat_slot="Accent", body_slot="Main"):
    """Fork (swell), seat and cantle. S: the saddle's settings."""
    yf, yb = S["fork_y"], S["cantle_y"]  # front of the fork, back of the cantle
    base = S["seat_off"]
    W = S["seat_w"]
    # fork / swell: a hump over the withers that flares down the sides
    fl = S["fork_len"]
    hs = S["swell"]
    fw = S["fork_w"]

    def fork(off_extra):
        def g(u, v):
            y = yf - u * fl
            d = (2 * v - 1) * fw
            hump = hs * (1 - (abs(d) / fw) ** 2) * math.sin(math.pi * min(u * 1.15, 1)) ** 0.5
            return surf(y, d, base + off_extra + hump)
        return g
    slab(10, 16, fork(0.0), lambda u, v: surf(yf - u * fl, (2 * v - 1) * fw, base - 0.05), body_slot)

    # cantle: an arched back wall, leaning back
    hc, cw, cl = S["cantle"], S["cantle_w"], S["cantle_len"]
    lean = S.get("cantle_lean", 0.35)

    def cant(o):
        def g(u, v):
            d = (2 * v - 1) * cw
            arch = math.sqrt(max(1 - (d / cw) ** 2, 0))
            h = hc * arch
            y = yb + u * cl
            p = surf(y, d, base + o)
            return p + Vector((0, -lean * h * (1 - u * 0.4), h * (0.55 + 0.45 * u)))
        return g
    slab(6, 18, cant(0.0), lambda u, v: surf(yb + u * cl, (2 * v - 1) * cw, base - 0.05), body_slot)
    S["_cantle_top"] = [cant(0.0)(1.0, v / 20) for v in range(21)]

    # seat: dished, from the fork to the cantle
    ys0, ys1 = yf - fl * 0.55, yb + cl * 0.6

    def seat(o):
        def g(u, v):
            y = ys0 + (ys1 - ys0) * u
            w = W * (0.62 + 0.38 * smooth(0, 0.7, u))
            d = (2 * v - 1) * w
            rise = S["seat_rise"] * (smooth(0.75, 1.0, u) ** 1.5 + 0.6 * (1 - smooth(0.0, 0.25, u)))
            return surf(y, d, base + o + rise + 0.04 * (abs(2 * v - 1) ** 2))
        return g
    slab(16, 10, seat(0.03), seat(-0.04), seat_slot)
    return ys0, ys1


def horn(S, slot_post="Main", slot_cap="Accent"):
    kind = S.get("horn")
    if not kind:
        return
    yf, fl = S["fork_y"], S["fork_len"]
    top = surf(yf - fl * 0.4, 0, S["seat_off"] + S["swell"] * 0.98)
    tilt = math.radians(S.get("horn_tilt", 12))
    axis = Vector((0, math.sin(tilt), math.cos(tilt)))
    h, r, cap = S["horn_h"], S["horn_r"], S["horn_cap"]
    cylinder(slot_post, top - axis * 0.05, axis, r * 1.6, r, h * 0.55, seg=12)
    cylinder(slot_post, top + axis * (h * 0.5), axis, r, r * 1.15, h * 0.5, seg=12)
    oval_cap(slot_cap, top + axis * h, axis, cap[0], cap[1], cap[2], fwd=Vector((0, 1, 0)))
    if S.get("horn_wrap"):
        cylinder(S["horn_wrap"], top + axis * (h * 0.45), axis, r * 1.18, r * 1.25, h * 0.4, seg=12)


def cantle_binding(S, slot):
    pts = S["_cantle_top"]
    tube(slot, pts, S.get("binding_r", 0.035), seg=8)


def stirrup(S, y, side, z_bottom, x_out, slot="Metal", kind="western"):
    """Stirrup hanging under a fender: a loop across the foot plus a tread."""
    cx = X0 + side * x_out
    if kind == "western":
        wt, wb, hgt, depth = 0.12, 0.2, 0.42, 0.2
    elif kind == "oxbow":
        wt, wb, hgt, depth = 0.1, 0.17, 0.4, 0.08
    else:  # english iron
        wt, wb, hgt, depth = 0.08, 0.15, 0.38, 0.12
    pts = []
    for k in range(13):
        a = math.pi * k / 12
        # half-loop from tread corner over the top to the other corner
        x = cx + math.cos(a) * (wb + (wt - wb) * math.sin(a))
        z = z_bottom + math.sin(a) * hgt
        pts.append(Vector((x, y, z)))
    # tube for the loop (as a flat band when western: two offset tubes)
    tube(slot, pts, 0.03 if kind != "western" else 0.035, seg=8)
    if kind == "western":
        for dy in (-depth / 2, depth / 2):
            tube(slot, [p + Vector((0, dy, 0)) for p in pts], 0.022, seg=6)
    # tread
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((wb * 2 + 0.04, depth + 0.04, 0.05)), verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector((cx, y, z_bottom)), verts=bm.verts)
    add(slot, bm)
    return Vector((cx, y, z_bottom + hgt))


def stirrup_leather(slot, y, side, d_top, z_end, off, width=0.09):
    pts, nrm = [], []
    d = d_top
    while True:
        p = surf(y, side * d, off)
        pts.append(p)
        nrm.append(Vector((side, 0, 0)))
        if p.z <= z_end:
            break
        d += 0.08
    strip(slot, pts, width, 0.025, [Vector((side, 0, 0))] * len(pts))
    return pts[-1]


def string_pair(slot, y, d, off, length, side, spread=0.04, width=0.035):
    """Saddle strings: two thin laces hanging from a spot."""
    for k, dy in enumerate((-spread, spread)):
        pts = []
        dd = d
        for i in range(12):
            p = surf(y + dy, side * dd, off + 0.01)
            pts.append(p)
            dd += length / 11
        strip(slot, pts, width, 0.012, [normal_at(y + dy, side * (d + length * i / 11)) for i in range(12)])


def concho(y, d, off, side, r=0.075, slot="Metal"):
    p = surf(y, side * d, off)
    disc(slot, p, normal_at(y, side * d), r, 0.02, seg=12, dome=0.02)


def cinch(S, slot="Natural", latigo="Main", ring_slot="Metal"):
    yc = S["cinch_y"]
    w = S.get("cinch_w", 0.11)
    th0 = math.radians(S.get("cinch_from", 105))
    off = 0.02

    def f(o):
        def g(u, v):
            th = th0 + (2 * math.pi - 2 * th0) * v  # from right side, under the belly, up the left
            y = yc + (2 * u - 1) * w
            th = th if th <= math.pi else th - 2 * math.pi
            return true_pt(y, th, o)
        return g
    slab(2, 30, f(off + 0.04), f(off), slot)
    # latigo straps up to the rigging rings on the skirt
    for side in (1, -1):
        pts, nrm = [], []
        y = yc
        ring_d = S["ring_d"]
        # follow the side from the ring down to the cinch top
        top = surf(yc, side * ring_d, S["skirt_off"][1] + 0.01)
        bot_th = th0 * side
        n = 10
        bot = true_pt(yc, bot_th, off + 0.05)
        for i in range(n + 1):
            t = i / n
            p = top.lerp(bot, t)
            # push it out so it sits on the horse/skirt
            pts.append(p + Vector((side * 0.03, 0, 0)))
            nrm.append(Vector((side, 0, 0)))
        strip(latigo, pts, 0.07, 0.025, nrm)
        tube(ring_slot, [top + Vector((side * 0.04, 0, -0.03)) + Vector((0, math.cos(a) * 0.08, math.sin(a) * 0.08))
                         for a in [2 * math.pi * k / 12 for k in range(12)]], 0.018, seg=6, closed=True)


def lining(S, slot="Natural"):
    yc, hl, dep, r = S["skirt"]
    skirt_piece(slot, yc, hl + 0.03, dep + 0.03, r + 0.03, 0.0, S["skirt_off"][0])


def skirts(S, slot="Main", top_d=None):
    yc, hl, dep, r = S["skirt"]
    o0, o1 = S["skirt_off"]
    skirt_piece(slot, yc, hl, dep, r, o0, o1, top_d=top_d)


def welt(S, slot, which="skirt", off=None, r_t=0.018):
    """Raised edging (buckstitch / lacing) round the bottom and ends of the skirt."""
    yc, hl, dep, r = S[which]
    o = (S["skirt_off"][1] if off is None else off) + 0.005
    for side in (1, -1):
        pts = []
        n = 40
        # back end top -> back bottom corner -> along bottom -> front bottom corner -> front top
        for i in range(n + 1):
            t = i / n
            y = yc - hl + (2 * hl) * t
            D = dep - rounded(hl, r, y - yc) - 0.025
            pts.append(surf(y, side * D, o))
        tube(slot, pts, r_t, seg=6)


def fenders(S, slot="Main", stirrup_kind="western", stirrup_slot="Metal", welt_slot=None,
            leather_slot=None):
    yc, d0, d1, w0, w1, rb = S["fender"]
    if d1 == FZ:
        d1 = d_at_z(yc, S.get("fender_z", 5.55))
    o0, o1 = S["fender_off"]
    lean = S.get("fender_lean", 0.05)
    hang_piece(slot, yc, d0, d1, w0, w1, rb, o0, o1, lean=lean)
    if welt_slot:
        for side in (1, -1):
            pts = []
            for i in range(31):
                v = i / 30
                d = d0 + 0.15 + v * (d1 - d0 - 0.17)
                w = w0 + (w1 - w0) * (d - d0) / (d1 - d0) - 0.03
                dist = d1 - d
                if dist < rb:
                    w -= rb - math.sqrt(max(rb ** 2 - (rb - dist) ** 2, 0))
                pts.append(surf(yc + lean * (d - d0) / (d1 - d0) + w, side * d, o1 + 0.004))
            for i in range(30, -1, -1):
                v = i / 30
                d = d0 + 0.15 + v * (d1 - d0 - 0.17)
                w = w0 + (w1 - w0) * (d - d0) / (d1 - d0) - 0.03
                dist = d1 - d
                if dist < rb:
                    w -= rb - math.sqrt(max(rb ** 2 - (rb - dist) ** 2, 0))
                pts.append(surf(yc + lean * (d - d0) / (d1 - d0) - w, side * d, o1 + 0.004))
            tube(welt_slot, pts, 0.016, seg=6)
    # stirrups below the fender
    for side in (1, -1):
        bottom = surf(yc + lean, side * d1, o1)
        # stirrup leather wrap (keeper) at the bottom of the fender
        z_b = bottom.z - 0.45
        x_out = bottom.x - X0 if side > 0 else X0 - bottom.x
        top = stirrup(S, yc + lean, side, z_b, x_out + 0.02, stirrup_slot, stirrup_kind)
        # short leather from fender bottom to the stirrup top
        p0 = bottom + Vector((side * 0.01, 0, 0.08))
        strip(leather_slot or slot, [p0, p0.lerp(top, 0.5), top + Vector((0, 0, 0.02))],
              0.12, 0.03, [Vector((side, 0, 0))] * 3)


# ---------------------------------------------------------------------------
# The saddles
# ---------------------------------------------------------------------------
# All y values are along the horse (bigger = towards the head); d is studs down
# the side from the spine. The back's low point is around y = 631.
SADDLES = []


def saddle(fn):
    SADDLES.append(fn)
    return fn


FZ = "z"  # fender bottom: set by height (fender_z), not length
COMMON = dict(skirt_off=(0.03, 0.08), fender_off=(0.1, 0.15), seat_off=0.12, ring_d=0.7)


@saddle
def Flat():
    """Common. From saddle1: an English-style flat saddle. No horn, low cantle,
    big rounded knee flaps, thin stirrup leathers and plain irons."""
    S = dict(COMMON, skirt=(631.25, 1.0, 0.62, 0.45),
             fork_y=632.25, fork_len=0.3, fork_w=0.45, swell=0.08,
             cantle_y=630.35, cantle_len=0.18, cantle=0.2, cantle_w=0.42, cantle_lean=0.4,
             seat_w=0.42, seat_rise=0.05, horn=None, cinch_y=631.85, cinch_w=0.13, ring_d=0.55)
    # panels (lining) and the seat/tree all in Main, seat Accent
    skirt_piece("Natural", 631.15, 1.0, 0.45, 0.3, 0.0, 0.05)
    tree(S, seat_slot="Main", body_slot="Main")
    # knee flaps: rounded, leaning forward
    def wf(v):
        return 0.42 + 0.12 * math.sin(math.pi * min(v * 1.3, 1)) - 0.08 * v
    hang_piece("Main", 631.65, 0.18, widest_d(631.6) + 0.55, 0, 0, 0.32, 0.08, 0.13, lean=0.28, w_fn=wf)
    # knee rolls along the front of each flap (Accent)
    for side in (1, -1):
        pts = [surf(631.65 + 0.28 * v + wf(v) - 0.07, side * (0.3 + v * (widest_d(631.6) + 0.25)), 0.135)
               for v in [i / 16 for i in range(17)]]
        tube("Accent", pts, 0.045, seg=8)
    cantle_binding(S, "Accent")
    # stirrup leathers + irons
    for side in (1, -1):
        y = 631.85
        end = stirrup_leather("Accent", y, side, 0.3, 5.45, 0.145, width=0.07)
        stirrup(S, y, side, end.z - 0.4, (end.x - X0) * side + 0.01, "Metal", "english")
    cinch(S, "Natural", latigo="Accent")
    concho(632.1, 0.28, 0.14, 1, r=0.035)
    concho(632.1, 0.28, 0.14, -1, r=0.035)
    return S


@saddle
def Trail():
    """Common. From saddle2: plain working western saddle with rounded skirts,
    a two-tone seat and a short horn."""
    S = dict(COMMON, skirt=(631.15, 1.15, 1.2, 0.35),
             fork_y=632.3, fork_len=0.38, fork_w=0.55, swell=0.22,
             cantle_y=630.15, cantle_len=0.16, cantle=0.42, cantle_w=0.48,
             seat_w=0.48, seat_rise=0.1, horn="short", horn_h=0.3, horn_r=0.05,
             horn_cap=(0.1, 0.09, 0.04), horn_tilt=14,
             fender=(631.55, 0.45, FZ, 0.22, 0.3, 0.12), fender_lean=0.06,
             cinch_y=632.0)
    lining(S)
    skirts(S, "Main")
    skirt_piece("Main", 630.05, 0.25, 0.42, 0.2, 0.08, 0.11)  # rear jockeys
    tree(S, seat_slot="Accent")
    horn(S, "Main", "Accent")
    cantle_binding(S, "Main")
    fenders(S, "Main", "western", "Metal")
    cinch(S, "Natural", latigo="Main")
    for side in (1, -1):
        concho(632.05, 0.55, 0.12, side, r=0.05)
        string_pair("Accent", 632.05, 0.55, 0.12, 0.7, side)
        concho(630.25, 0.4, 0.12, side, r=0.05)
        string_pair("Accent", 630.25, 0.4, 0.12, 0.65, side)
    return S


@saddle
def Wade():
    """Uncommon. From saddle3: a ranch Wade with a low, wide, flat-capped horn,
    a tall straight cantle, roughout seat and fenders and tooled skirts."""
    S = dict(COMMON, skirt=(631.1, 1.2, 1.25, 0.25),
             fork_y=632.35, fork_len=0.36, fork_w=0.5, swell=0.16,
             cantle_y=630.1, cantle_len=0.17, cantle=0.55, cantle_w=0.45, cantle_lean=0.15,
             seat_w=0.5, seat_rise=0.08, horn="wade", horn_h=0.22, horn_r=0.07,
             horn_cap=(0.17, 0.15, 0.04), horn_tilt=6,
             fender=(631.5, 0.42, FZ, 0.24, 0.32, 0.18), fender_lean=0.05,
             cinch_y=632.0, binding_r=0.045)
    lining(S)
    skirts(S, "Main")
    skirt_piece("Main", 630.0, 0.28, 0.48, 0.15, 0.08, 0.11)
    for side in (1, -1):  # tooling on the skirt corners
        rosette("Main", 630.2, side * 0.75, 0.16, 0.08)
        rosette("Main", 632.0, side * 0.78, 0.14, 0.08)
    tree(S, seat_slot="Accent")
    horn(S, "Main", "Main")
    cantle_binding(S, "Main")
    fenders(S, "Accent", "western", "Metal", leather_slot="Main")
    cinch(S, "Natural", latigo="Main")
    for side in (1, -1):
        concho(632.1, 0.5, 0.12, side, r=0.06)
        string_pair("Main", 632.1, 0.5, 0.12, 0.8, side)
        concho(630.15, 0.45, 0.12, side, r=0.06)
        string_pair("Main", 630.15, 0.45, 0.12, 0.75, side)
    return S


@saddle
def Roper():
    """Rare. From saddle4: a ranch roper. Square skirts with round corners, tall
    slim horn with a wrap, suede seat, floral tooling all over, back cinch."""
    S = dict(COMMON, skirt=(631.05, 1.25, 1.28, 0.2),
             fork_y=632.35, fork_len=0.4, fork_w=0.55, swell=0.24,
             cantle_y=630.05, cantle_len=0.16, cantle=0.45, cantle_w=0.5,
             seat_w=0.5, seat_rise=0.1, horn="roper", horn_h=0.42, horn_r=0.045,
             horn_cap=(0.08, 0.075, 0.035), horn_tilt=18, horn_wrap="Accent",
             fender=(631.5, 0.45, FZ, 0.22, 0.3, 0.1), fender_lean=0.04,
             cinch_y=632.0)
    lining(S)
    skirts(S, "Main")
    welt(S, "Accent")
    skirt_piece("Main", 629.95, 0.27, 0.5, 0.12, 0.08, 0.11)
    for side in (1, -1):
        for (y, d, s) in ((630.15, 0.72, 0.15), (630.55, 0.82, 0.12), (631.95, 0.8, 0.15), (632.0, 0.45, 0.1)):
            rosette("Main", y, side * d, s, 0.08)
        for (d) in (0.75, 1.0, 1.25):
            rosette("Main", 631.55 + 0.04 * (d - 0.45), side * d, 0.11, 0.15, petals=6)
    tree(S, seat_slot="Accent")
    horn(S, "Main", "Main")
    cantle_binding(S, "Accent")
    fenders(S, "Main", "western", "Metal", welt_slot="Accent")
    cinch(S, "Natural", latigo="Main")
    # back cinch
    S2 = dict(S, cinch_y=630.35, cinch_w=0.13, cinch_from=100, ring_d=0.75)
    cinch(S2, "Main", latigo="Main")
    for side in (1, -1):
        concho(632.1, 0.55, 0.12, side, r=0.06)
        string_pair("Accent", 632.1, 0.55, 0.12, 0.85, side)
        concho(630.15, 0.45, 0.12, side, r=0.06)
        string_pair("Accent", 630.15, 0.45, 0.12, 0.85, side)
    return S


@saddle
def Vaquero():
    """Rare. From saddle6: an old tooled show saddle. Square skirts with silver
    corner plates, padded seat with a laced edge, a lariat coiled on the horn."""
    S = dict(COMMON, skirt=(631.05, 1.3, 1.25, 0.08),
             fork_y=632.35, fork_len=0.42, fork_w=0.56, swell=0.26,
             cantle_y=630.0, cantle_len=0.18, cantle=0.42, cantle_w=0.52, cantle_lean=0.4,
             seat_w=0.5, seat_rise=0.1, horn="tall", horn_h=0.36, horn_r=0.05,
             horn_cap=(0.11, 0.1, 0.035), horn_tilt=16,
             fender=(631.45, 0.45, FZ, 0.25, 0.33, 0.06), fender_lean=0.03,
             cinch_y=632.0, binding_r=0.045)
    lining(S)
    skirts(S, "Main")
    skirt_piece("Main", 629.9, 0.3, 0.52, 0.05, 0.08, 0.11)
    yc, hl, dep, r = S["skirt"]
    # silver corner plates on the back and front bottom corners
    for side in (1, -1):
        for yy in (yc - hl + 0.18, yc + hl - 0.18):
            def f(o, yy=yy, side=side):
                def g(u, v):
                    return surf(yy + (2 * u - 1) * 0.16, side * (dep - 0.3 + v * 0.27), o)
                return g
            slab(6, 6, f(0.1), f(0.075), "Metal")
        for (y, d) in ((630.4, 0.75), (631.9, 0.75), (630.0, 0.35)):
            rosette("Main", y, side * d, 0.15, 0.08, petals=6)
    tree(S, seat_slot="Accent")
    horn(S, "Main", "Accent")
    cantle_binding(S, "Accent")
    # stud row along the cantle and the seat edge
    for p in S["_cantle_top"][2:-2:2]:
        disc("Metal", p + Vector((0, -0.04, 0)), Vector((0, -1, 0.3)), 0.025, 0.015, seg=6, dome=0.01)
    fenders(S, "Main", "western", "Metal", welt_slot="Accent")
    for side in (1, -1):
        for d in (0.8, 1.1):
            rosette("Main", 631.48 + 0.03 * d, side * d, 0.12, 0.15, petals=5)
    cinch(S, "Natural", latigo="Main")
    for side in (1, -1):
        concho(632.15, 0.55, 0.12, side, r=0.07)
        string_pair("Main", 632.15, 0.55, 0.12, 0.6, side)
        concho(630.1, 0.45, 0.12, side, r=0.07)
        string_pair("Main", 630.1, 0.45, 0.12, 0.6, side)
    # lariat: a coil of rope hanging on the right of the fork
    base = surf(632.2, 0.62, 0.2)
    for k in range(4):
        rr = 0.26 + 0.015 * k
        c = base + Vector((0.03 * k + 0.02, 0, -0.22))
        tube("Natural", [c + Vector((0, math.cos(a) * rr, math.sin(a) * rr * 1.1))
                         for a in [2 * math.pi * i / 20 for i in range(20)]], 0.025, seg=6, closed=True)
    strip("Main", [base + Vector((0.06, 0, 0.1)), base + Vector((0.06, 0, -0.05))], 0.05, 0.02, [Vector((1, 0, 0))] * 2)
    return S


@saddle
def BarrelRacer():
    """Epic. From saddle5: a barrel racer. Round skirts, tall forward horn,
    padded seat, bright buckstitch lacing on every edge, brass conchos and a
    badge on each fender."""
    S = dict(COMMON, skirt=(631.15, 1.1, 1.18, 0.6),
             fork_y=632.3, fork_len=0.4, fork_w=0.52, swell=0.26,
             cantle_y=630.2, cantle_len=0.16, cantle=0.5, cantle_w=0.48, cantle_lean=0.3,
             seat_w=0.48, seat_rise=0.12, horn="barrel", horn_h=0.5, horn_r=0.04,
             horn_cap=(0.07, 0.065, 0.03), horn_tilt=24, horn_wrap="Main",
             fender=(631.55, 0.45, FZ, 0.2, 0.28, 0.14), fender_lean=0.08,
             cinch_y=632.0)
    lining(S)
    skirts(S, "Main")
    welt(S, "Accent", r_t=0.022)
    skirt_piece("Main", 630.1, 0.24, 0.45, 0.22, 0.08, 0.11)
    for side in (1, -1):
        rosette("Main", 631.95, side * 0.78, 0.17, 0.08)
        rosette("Main", 630.35, side * 0.75, 0.17, 0.08)
    tree(S, seat_slot="Accent")
    horn(S, "Main", "Main")
    cantle_binding(S, "Accent")
    fenders(S, "Main", "western", "Metal", welt_slot="Accent")
    for side in (1, -1):
        # oval badge high on the fender
        p = surf(631.55, side * 0.85, 0.155)
        disc("Metal", p, normal_at(631.55, side * 0.85), 0.11, 0.02, seg=16, dome=0.01)
        rosette("Main", 631.6, side * 1.3, 0.13, 0.15)
    cinch(S, "Natural", latigo="Main")
    for side in (1, -1):
        for (y, d) in ((632.05, 0.52), (630.3, 0.42)):
            concho(y, d, 0.12, side, r=0.065)
            string_pair("Main", y, d, 0.12, 0.45, side)
    return S


@saddle
def Parade():
    """Legendary. From saddle7: a full parade rig. Double round skirts with
    lacing, tooled everywhere, a breast collar with conchos, silver on every
    corner and a studded cantle."""
    S = dict(COMMON, skirt=(631.1, 1.22, 1.3, 0.5),
             fork_y=632.35, fork_len=0.42, fork_w=0.56, swell=0.28,
             cantle_y=630.05, cantle_len=0.17, cantle=0.5, cantle_w=0.52, cantle_lean=0.3,
             seat_w=0.5, seat_rise=0.12, horn="tall", horn_h=0.44, horn_r=0.05,
             horn_cap=(0.11, 0.1, 0.035), horn_tilt=16, horn_wrap="Accent",
             fender=(631.5, 0.45, FZ, 0.24, 0.34, 0.16), fender_lean=0.05,
             cinch_y=632.0, binding_r=0.045)
    lining(S)
    skirts(S, "Main")
    welt(S, "Accent", r_t=0.02)
    # second (upper) skirt layer, smaller
    S2 = dict(S, skirt=(631.1, 1.08, 1.05, 0.45), skirt_off=(0.08, 0.11))
    skirts(S2, "Main")
    welt(S2, "Accent", r_t=0.018)
    for side in (1, -1):
        for (y, d, s) in ((630.3, 0.6, 0.14), (631.95, 0.62, 0.14), (630.0, 0.35, 0.1)):
            rosette("Main", y, side * d, s, 0.11, petals=6)
    tree(S, seat_slot="Accent")
    horn(S, "Main", "Main")
    cantle_binding(S, "Metal")
    for p in S["_cantle_top"][1:-1:2]:
        disc("Metal", p + Vector((0, -0.05, -0.02)), Vector((0, -1, 0.2)), 0.03, 0.015, seg=6, dome=0.012)
    fenders(S, "Main", "western", "Metal", welt_slot="Accent")
    for side in (1, -1):
        for d in (0.75, 1.0, 1.25):
            rosette("Main", 631.5 + 0.03 * d, side * d, 0.12, 0.15, petals=5)
        p = surf(631.55, side * 1.55, 0.155)
        disc("Metal", p, Vector((side, 0, 0)), 0.07, 0.02, seg=12, dome=0.02)
    cinch(S, "Natural", latigo="Main")
    for side in (1, -1):
        for (y, d) in ((632.15, 0.5), (630.15, 0.42), (631.1, 0.95)):
            concho(y, d, 0.12, side, r=0.07)
        string_pair("Accent", 632.15, 0.5, 0.12, 0.85, side)
        string_pair("Accent", 630.15, 0.42, 0.12, 0.85, side)
    breast_collar(S)
    return S


def chest_pt(phi, z, off):
    """Horizontal ray at height z from behind the chest, phi from straight ahead."""
    q = Vector((X0, 632.4, z))
    d = Vector((math.sin(phi), math.cos(phi), 0))
    hit = BVH.ray_cast(q + d * 4, -d)
    if hit[0] is None:
        return None, None
    n = Vector((d.x, d.y, 0)).normalized()
    return hit[0] + n * off, n


def breast_collar(S):
    pts, nrm = [], []
    for k in range(-30, 31):
        phi = math.radians(k * 3)
        # a little higher at the sides, dipping across the chest
        z = 6.05 + 0.25 * (abs(k) / 30) ** 2
        p, n = chest_pt(phi, z, 0.04)
        if p is not None:
            pts.append(p)
            nrm.append(n)
    strip("Main", pts, 0.2, 0.04, nrm)
    # accent lacing down the middle and conchos
    strip("Accent", [p + n * 0.025 for p, n in zip(pts, nrm)], 0.06, 0.02, nrm)
    for i in range(0, len(pts), 10):
        disc("Metal", pts[i] + nrm[i] * 0.03, nrm[i], 0.06, 0.02, seg=12, dome=0.02)
    mid = len(pts) // 2
    # centre medallion and drop strap
    disc("Metal", pts[mid] + nrm[mid] * 0.04, nrm[mid], 0.1, 0.03, seg=16, dome=0.03)
    # tug straps from the collar ends back to the fork
    for i, side in ((0, -1), (len(pts) - 1, 1)):
        a = pts[i]
        b = surf(632.3, side * 0.65, 0.12)
        strip("Main", [a.lerp(b, t / 6) for t in range(7)], 0.1, 0.03, [Vector((side, 0, 0))] * 7)
        disc("Metal", b + Vector((side * 0.03, 0, 0)), Vector((side, 0, 0)), 0.06, 0.02, seg=12, dome=0.02)


# ---------------------------------------------------------------------------
# Materials (preview colours; the game sets the real ones)
# ---------------------------------------------------------------------------
DEFAULTS = {
    "Flat": dict(Main=(150, 78, 48), Accent=(92, 50, 32), Metal=(110, 112, 118)),
    "Trail": dict(Main=(196, 118, 62), Accent=(38, 32, 30), Metal=(150, 152, 158)),
    "Wade": dict(Main=(92, 36, 32), Accent=(192, 152, 108), Metal=(160, 165, 172)),
    "Roper": dict(Main=(176, 124, 80), Accent=(70, 40, 26), Metal=(200, 202, 208)),
    "Vaquero": dict(Main=(105, 52, 30), Accent=(40, 30, 26), Metal=(200, 202, 208)),
    "BarrelRacer": dict(Main=(72, 42, 28), Accent=(58, 168, 162), Metal=(196, 154, 84)),
    "Parade": dict(Main=(184, 104, 52), Accent=(30, 28, 28), Metal=(218, 178, 72)),
}
NATURAL = (176, 152, 118)


def mat(name, rgb, metal=False, rough=0.6):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    lin = tuple((c / 255) ** 2.2 for c in rgb)
    b.inputs["Base Color"].default_value = (*lin, 1)
    b.inputs["Metallic"].default_value = 0.9 if metal else 0.0
    b.inputs["Roughness"].default_value = 0.3 if metal else rough
    m.diffuse_color = (*lin, 1)
    return m


# ---------------------------------------------------------------------------
# Build everything
# ---------------------------------------------------------------------------
def to_object(name, bms, material, col):
    me = bpy.data.meshes.new(name)
    big = bmesh.new()
    for bm in bms:
        tmp = bpy.data.meshes.new("tmp")
        bm.to_mesh(tmp)
        big.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
    bmesh.ops.remove_doubles(big, verts=big.verts, dist=1e-5)
    big.to_mesh(me)
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    ob.data.materials.append(material)
    col.objects.link(ob)
    return ob, len(me.polygons) and sum(len(p.vertices) - 2 for p in me.polygons)


REPORT = {}
for fn in SADDLES:
    PIECES.clear()
    name = fn.__name__
    S = fn()
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    colours = dict(DEFAULTS[name], Natural=NATURAL)
    tri = {}
    for slot in ("Main", "Accent", "Metal", "Natural"):
        bms = [bm for s, bm in PIECES if s == slot]
        if not bms:
            continue
        m = mat(f"{name}_{slot}", colours[slot], metal=(slot == "Metal"), rough=0.9 if slot == "Natural" else 0.55)
        ob, t = to_object(f"{name}_{slot}", bms, m, col)
        tri[slot] = t
    REPORT[name] = tri
    print("built", name, tri)

# Fit_Torso: the horse's torso, so the game can line the saddles up with it
fit = HORSE["torso"].copy()
fit.data = HORSE["torso"].data.copy()
fit.name = "Fit_Torso"
fit.data.materials.clear()
fit.data.materials.append(mat("Fit_Torso", (255, 0, 255)))
fitcol = bpy.data.collections.new("Fit")
bpy.context.scene.collection.children.link(fitcol)
fitcol.objects.link(fit)

import json
json.dump({"report": REPORT, "x0": X0, "ground": GROUND}, open(os.path.join(OUT, "report.json"), "w"), indent=1)
# Studio import file: saddles + Fit_Torso, Y up and -Z forward (Studio's own axes)
bpy.ops.object.select_all(action="DESELECT")
for c in bpy.data.collections:
    if c.name != "Horse":
        for o in c.objects:
            o.select_set(True)
bpy.ops.wm.obj_export(filepath=os.path.abspath(os.path.join(OUT, "Saddles.obj")), export_selected_objects=True,
                      forward_axis="NEGATIVE_Z", up_axis="Y", export_materials=True, export_uv=False,
                      export_normals=True, export_triangulated_mesh=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(OUT, "Saddles.blend")))
print("saved")
