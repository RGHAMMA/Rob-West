"""
The six guns, in inches (see lib.py for the axes). Each builder returns:
  parts:  {name: object}  "Body" plus the moving parts
  joints: {part: (pivot (x,u,v), kind)}  kind "Turn" (about X) / "Slide" / "Spin" (about the bore)
  sights: {"FrontSight"/"RearSightL"/"RearSightR": (centre, size)}
  muzzle: (x,u,v), bore radius
  scale:  studs per inch in game
"""
import os
from lib import *

SIGHT_W = 0.07  # rear notch posts
NOTCH = 0.08  # gap between them


def sights(front_u, front_v0, front_v1, rear_u, rear_v0, rear_v1, cls="blued", blade_len=0.45, front_w=0.07):
    """Front blade + two rear posts. Returns (objects, sight table)."""
    objs = []
    table = {}
    fc = (0, front_u, (front_v0 + front_v1) / 2)
    fs = (front_w, blade_len, front_v1 - front_v0)
    objs.append(profile("FrontSight", [(front_u + blade_len / 2, front_v0), (front_u + blade_len * 0.3, front_v1),
                                        (front_u - blade_len / 2, front_v1), (front_u - blade_len / 2, front_v0)],
                        -front_w / 2, front_w / 2, cls, bevel=0.01))
    table["FrontSight"] = (fc, fs)
    for side, name in ((-1, "RearSightL"), (1, "RearSightR")):
        x = side * (NOTCH / 2 + SIGHT_W / 2)
        c = (x, rear_u, (rear_v0 + rear_v1) / 2)
        s = (SIGHT_W, 0.12, rear_v1 - rear_v0)
        objs.append(box(name, c, s, cls, bevel=0.01))
        table[name] = (c, s)
    # a base bar under the notch
    objs.append(box("RearSightBase", (0, rear_u, rear_v0 + 0.03), (NOTCH + 2 * SIGHT_W + 0.08, 0.14, 0.06), cls, bevel=0.01))
    return objs, table


def revolver_cylinder(name, u0, u1, v, R, shots, fluted, cls="blued", chamber_r=0.2, chamber_at=None, centre_hole=0.0):
    c = cyl(name, (0, u0, v), (0, u1, v), R, cls, verts=48, bevel=0.06)
    apply_all(c)
    at = chamber_at or R * 0.6
    for i in range(shots):
        a = 2 * math.pi * i / shots
        y, z = math.sin(a) * at, math.cos(a) * at
        hole = cyl("h", (y, u1 - 0.25, v + z), (y, u1 + 0.2, v + z), chamber_r, cls, verts=16)
        cut(c, hole)
        if fluted:
            fa = a + math.pi / shots
            fy, fz = math.sin(fa) * (R + 0.07), math.cos(fa) * (R + 0.07)
            fl = cyl("f", (fy, u0 + 0.35, v + fz), (fy, u1 - 0.25, v + fz), 0.17, cls, verts=16)
            cut(c, fl)
        # nipples / cartridge rims at the back are hidden by the frame
    if centre_hole:
        cut(c, cyl("ch", (0, u0 - 0.1, v), (0, u1 + 0.1, v), centre_hole, cls, verts=24))
    return c


def bore(barrel, muzzle_u, v, r, depth=0.6):
    cut(barrel, cyl("bore", (0, muzzle_u - depth, v), (0, muzzle_u + 0.2, v), r, "dark", verts=20))


# ---------------------------------------------------------------------------
# Single Action (Colt 1873 style, 7.5" barrel). Replaces the six-shooter.
# ---------------------------------------------------------------------------
def single_action():
    B = []  # body pieces
    bv = 3.0  # bore height
    barrel = cyl("barrel", (0, 4.6, bv), (0, 11.7, bv), 0.27, "blued", verts=32, bevel=0.03)
    apply_all(barrel)
    bore(barrel, 11.7, bv, 0.13)
    B.append(barrel)
    B.append(cyl("barrel_ring", (0, 4.55, bv), (0, 4.85, bv), 0.34, "blued", verts=32, bevel=0.03))
    # ejector housing on the right of the barrel, with its rod head
    B.append(cyl("ejector", (0.16, 4.6, bv - 0.42), (0.16, 8.9, bv - 0.42), 0.15, "blued", verts=20, bevel=0.02))
    B.append(cyl("ejector_head", (0.16, 8.9, bv - 0.42), (0.16, 9.15, bv - 0.42), 0.12, "steel", verts=16))
    B.append(cyl("base_pin", (0, 4.2, 2.5), (0, 5.0, 2.5), 0.08, "steel", verts=12))
    # frame: top strap over the cylinder, recoil shield behind, window cut for the cylinder
    frame = profile("frame", [(4.65, 3.15), (4.5, 3.42), (1.5, 3.42), (1.25, 3.05), (1.0, 2.2), (1.05, 1.62),
                              (1.7, 1.52), (3.2, 1.55), (4.3, 1.62), (4.65, 1.85)], -0.56, 0.56, "case", bevel=0.08)
    apply_all(frame)
    cut(frame, box("win", (0, 3.35, 2.5), (1.6, 1.8, 1.75), "case", 0))
    cut(frame, box("hslot", (0, 1.15, 2.6), (0.28, 0.6, 1.6), "case", 0))
    B.append(frame)
    B.append(box("loading_gate", (0.55, 2.15, 2.3), (0.06, 0.55, 0.6), "case", 0.02))
    for (u, v) in ((4.35, 1.95), (2.1, 1.85), (1.35, 2.05), (2.8, 1.72)):
        B.append(screw("screw", 0.56, u, v, 0.07, "steel"))
        B.append(screw("screw", -0.56, u, v, 0.07, "steel", side=-1))
    # trigger guard and trigger
    B.append(tube("guard", smooth_path([(3.1, 1.6), (3.05, 1.05), (2.6, 0.62), (2.0, 0.6), (1.6, 0.95), (1.5, 1.55)], 5),
                  0.075, "brass", flat=1.6))
    B.append(tube("trigger", smooth_path([(2.45, 1.55), (2.4, 1.2), (2.2, 0.95), (2.05, 0.9)], 5), 0.06, "blued", flat=1.2))
    # grip: walnut / hard-rubber panels between the straps
    grip_pts = smooth_path([(1.6, 1.62), (1.25, 0.6), (0.82, -0.55), (0.6, -1.55), (-0.2, -1.72), (-1.3, -1.6),
                            (-1.1, -0.8), (-0.62, 0.3), (-0.1, 1.2), (0.6, 1.85), (1.05, 1.75)], 3)
    B.append(rounded("grip", grip_pts, 0.55, 0.3, "grip", rings=4))
    B.append(tube("backstrap", smooth_path([(1.0, 1.9), (0.55, 1.95), (-0.15, 1.3), (-0.68, 0.32), (-1.15, -0.8),
                                            (-1.38, -1.62)], 5), 0.11, "blued", flat=2.2))
    B.append(tube("frontstrap", smooth_path([(1.65, 1.6), (1.33, 0.6), (0.9, -0.55), (0.66, -1.62)], 5), 0.09, "blued", flat=2.2))
    B.append(tube("buttstrap", [(0.66, -1.66), (-0.2, -1.8), (-1.38, -1.66)], 0.09, "blued", flat=2.6))
    sobjs, table = sights(11.1, 3.15, 3.6, 1.55, 3.36, 3.6)
    B += sobjs
    body = join("Body", B)
    # moving parts
    cylp = revolver_cylinder("Cylinder", 2.55, 4.15, 2.5, 0.8, 6, True)
    cylp = join("Cylinder", [cylp])
    hammer = profile("Hammer", [(1.35, 2.0), (1.3, 2.9), (1.18, 3.35), (0.98, 3.68), (0.7, 3.82), (0.5, 3.7),
                                (0.72, 3.48), (0.85, 3.05), (0.85, 2.3), (0.95, 1.8)], -0.13, 0.13, "case", bevel=0.04)
    hammer = join("Hammer", [hammer])
    return dict(
        parts={"Body": body, "Cylinder": cylp, "Hammer": hammer},
        joints={"Cylinder": ((0, 3.35, 2.5), "Spin"), "Hammer": ((0, 1.0, 2.0), "Turn")},
        sights=table, muzzle=((0, 11.7, bv), 0.27), scale=0.14,
    )


def long_gun_stock(pts, half_w, butt_u, butt_v0, butt_v1, plate_cls="steel"):
    stock = rounded("stock", smooth_path(pts, 2), half_w, 0.3, "wood", rings=5)
    plate = profile("buttplate", [(butt_u + 0.05, butt_v1 + 0.05), (butt_u + 0.05, butt_v0 - 0.05),
                                  (butt_u - 0.25, butt_v0 - 0.02), (butt_u - 0.25, butt_v1)],
                    -half_w - 0.02, half_w + 0.02, plate_cls, bevel=0.06)
    return [stock, plate]


def band(name, u, v_top, v_bot, half_w, cls="blued", length=0.45):
    """A barrel band hugging barrel and fore-end: rounded box around them."""
    return profile(name, [(u + length / 2, v_top), (u + length / 2, v_bot), (u - length / 2, v_bot),
                          (u - length / 2, v_top)], -half_w, half_w, cls, bevel=0.1, segs=3)


# ---------------------------------------------------------------------------
# Winchester (1866 "Yellow Boy" carbine): brass receiver, lever action.
# Moving parts: Lever (pivots at its front pin), Hammer, Bolt (slides back).
# ---------------------------------------------------------------------------
def winchester():
    B = []
    bv = 2.3  # bore
    tv = 1.68  # magazine tube
    barrel = cyl("barrel", (0, 8.4, bv), (0, 27.6, bv), 0.34, "blued", verts=32, bevel=0.03)
    apply_all(barrel)
    bore(barrel, 27.6, bv, 0.17)
    B.append(barrel)
    B.append(cyl("magtube", (0, 8.4, tv), (0, 26.6, tv), 0.3, "blued", verts=24, bevel=0.03))
    B.append(cyl("magcap", (0, 26.6, tv), (0, 26.9, tv), 0.26, "blued", verts=24, bevel=0.03))
    # wooden fore-end under the barrel
    B.append(rounded("forend", [(8.5, 2.5), (17.0, 2.5), (17.25, 2.3), (17.25, 1.45), (17.0, 1.25), (8.5, 1.15)],
                     0.5, 0.2, "wood", rings=3))
    B.append(band("band1", 17.3, 2.7, 1.25, 0.52))
    B.append(band("band2", 26.2, 2.72, 1.3, 0.42, length=0.4))
    # brass receiver, its top slot for the bolt, and the side loading gate
    rec = profile("receiver", [(8.55, 2.75), (8.55, 0.75), (8.2, 0.5), (3.1, 0.5), (2.55, 0.75), (2.25, 1.6),
                               (1.6, 2.1), (0.9, 2.25), (0.9, 2.5), (2.6, 2.78), (7.8, 2.82)],
                  -0.6, 0.6, "brass", bevel=0.1)
    apply_all(rec)
    cut(rec, box("slot", (0, 4.6, 2.75), (0.5, 3.4, 0.5), "brass", 0))
    cut(rec, box("hslot", (0, 2.0, 2.5), (0.34, 1.6, 1.8), "brass", 0))
    B.append(rec)
    B.append(box("gate", (0.61, 6.1, 1.35), (0.04, 1.3, 0.48), "blued", 0.03))
    for (u, v) in ((7.6, 0.85), (4.0, 1.9), (3.2, 0.9), (2.4, 1.7)):
        B.append(screw("screw", 0.6, u, v, 0.08, "steel"))
        B.append(screw("screw", -0.6, u, v, 0.08, "steel", side=-1))
    # saddle ring on the left side
    B.append(ring("saddle_ring", (-0.72, 3.4, 1.4), (1, 0, 0), 0.38, 0.05, "steel"))
    B.append(cyl("ring_stud", (-0.6, 3.4, 1.4), (-0.72, 3.4, 1.4), 0.08, "steel", verts=12))
    # trigger (fixed) and the stock with its crescent brass butt plate
    B.append(tube("trigger", smooth_path([(3.0, 0.55), (2.95, 0.1), (2.75, -0.2)], 4), 0.07, "blued", flat=1.3))
    B += long_gun_stock([(1.0, 2.35), (0.0, 1.5), (-1.8, 0.75), (-6.0, 0.0), (-11.2, -0.95), (-11.35, -1.3),
                         (-11.45, -3.4), (-11.3, -4.85), (-10.9, -5.0), (-6.0, -3.0), (-2.0, -0.95), (-0.2, -0.2),
                         (1.3, 0.55)], 0.72, -11.3, -4.85, -1.05, "brass")
    sobjs, table = sights(27.0, 2.55, 3.0, 11.6, 2.62, 3.0)
    B += sobjs
    body = join("Body", B)
    # lever: a bar from the pivot under the receiver, then the finger loop under the wrist
    lever = [box("lever_bar", (0, 5.6, 0.38), (0.28, 4.6, 0.26), "blued", 0.06)]
    lever.append(tube("lever_loop", smooth_path([(3.4, 0.35), (3.2, -0.35), (2.5, -0.75), (1.2, -1.05), (-0.4, -1.5),
                                                 (-1.0, -1.6), (-1.1, -1.25), (-0.5, -0.9), (1.0, -0.45),
                                                 (2.0, 0.0), (2.3, 0.4), (3.4, 0.35)], 4), 0.12, "blued", flat=1.4))
    lever = join("Lever", lever)
    hammer = join("Hammer", [profile("hammer", [(2.6, 1.5), (2.65, 2.5), (2.5, 3.1), (2.2, 3.6), (1.75, 3.85),
                                               (1.55, 3.65), (1.95, 3.3), (2.1, 2.7), (2.05, 1.7)],
                                     -0.15, 0.15, "case", bevel=0.04)])
    bolt = join("Bolt", [box("bolt", (0, 4.6, 2.66), (0.42, 3.2, 0.36), "steel", 0.05)])
    return dict(
        parts={"Body": body, "Lever": lever, "Hammer": hammer, "Bolt": bolt},
        joints={"Lever": ((0, 7.8, 0.4), "Turn"), "Hammer": ((0, 2.3, 1.7), "Turn"), "Bolt": ((0, 4.6, 2.66), "Slide")},
        sights=table, muzzle=((0, 27.6, bv), 0.34), scale=0.14,
    )


# ---------------------------------------------------------------------------
# Sharps (1863 style, sniper): falling-block breech worked by the trigger-guard lever.
# Moving parts: Lever, BreechBlock (drops straight down), Hammer (side lock).
# ---------------------------------------------------------------------------
def sharps():
    B = []
    bv = 2.0
    barrel = cyl("barrel", (0, 7.5, bv), (0, 36.0, bv), 0.44, "blued", verts=32, r2=0.37, bevel=0.03)
    apply_all(barrel)
    bore(barrel, 36.0, bv, 0.19)
    B.append(barrel)
    B.append(cyl("muzzle_ring", (0, 35.6, bv), (0, 36.05, bv), 0.41, "blued", verts=32, bevel=0.02))
    B.append(rounded("forend", [(7.5, 2.35), (33.6, 2.25), (33.85, 2.05), (33.85, 1.3), (33.6, 1.1), (7.5, 0.95)],
                     0.52, 0.2, "wood", rings=3))
    B.append(cyl("ramrod", (0, 9.0, 1.0), (0, 35.0, 1.0), 0.1, "steel", verts=12))
    for i, u in enumerate((15.5, 23.5, 31.5)):
        B.append(band(f"band{i}", u, 2.55, 0.85, 0.56, length=0.42))
    rec = profile("receiver", [(7.6, 2.5), (7.6, 0.6), (7.0, 0.3), (3.0, 0.3), (2.4, 0.9), (2.2, 2.0), (2.5, 2.62),
                               (3.5, 2.72), (7.0, 2.72)], -0.6, 0.6, "case", bevel=0.08)
    apply_all(rec)
    cut(rec, box("slot", (0, 5.9, 1.5), (0.95, 1.5, 3.5), "case", 0))
    B.append(rec)
    # side lock plate on the right, nipple/striker boss
    B.append(profile("lockplate", [(5.6, 1.6), (5.4, 1.05), (1.0, 0.8), (0.4, 1.1), (1.0, 1.75)], 0.6, 0.68, "case", bevel=0.03))
    B.append(cyl("boss", (0.3, 4.6, 2.35), (0.75, 4.6, 2.35), 0.16, "case", verts=16))
    for (u, v) in ((6.9, 0.6), (3.4, 2.2), (1.6, 1.3)):
        B.append(screw("screw", 0.6, u, v, 0.08, "steel"))
        B.append(screw("screw", -0.6, u, v, 0.08, "steel", side=-1))
    B.append(tube("trigger", smooth_path([(3.5, 0.35), (3.4, -0.05), (3.15, -0.35)], 4), 0.07, "blued", flat=1.3))
    B += long_gun_stock([(2.4, 2.55), (1.0, 1.6), (-2.0, 0.95), (-8.0, 0.4), (-14.6, 0.15), (-14.95, -0.2),
                         (-15.0, -2.6), (-14.95, -4.4), (-14.5, -4.55), (-8.0, -3.1), (-3.5, -1.6), (-0.8, -0.6),
                         (1.5, 0.25), (2.4, 0.45)], 0.78, -14.95, -4.4, 0.0, "steel")
    B.append(box("patchbox", (0.79, -9.5, -1.6), (0.04, 2.4, 0.7), "steel", 0.05))
    # sling swivels
    B.append(ring("swivel1", (0, 23.5, 0.55), (1, 0, 0), 0.32, 0.045, "steel"))
    B.append(ring("swivel2", (0, -10.5, -3.4), (1, 0, 0), 0.32, 0.045, "steel"))
    # iron sights: tall front blade, ladder rear sight (the scope will sit over the receiver later)
    sobjs, table = sights(35.5, 2.33, 2.78, 10.5, 2.46, 2.78)
    B += sobjs
    B.append(box("ladder", (0, 10.95, 2.5), (0.35, 0.9, 0.08), "blued", 0.02))
    body = join("Body", B)
    lever = join("Lever", [tube("lever", smooth_path([(6.9, 0.3), (5.5, 0.12), (4.1, 0.05), (3.8, -0.4), (3.2, -0.95),
                                                     (2.2, -1.2), (1.2, -1.15), (0.6, -0.85), (0.5, -0.45),
                                                     (0.9, -0.3)], 4), 0.12, "case", flat=1.4)])
    block = join("BreechBlock", [box("block", (0, 5.9, 1.55), (0.85, 1.35, 2.3), "case", 0.06)])
    hammer = join("Hammer", [profile("hammer", [(1.9, 1.2), (2.8, 1.25), (3.2, 1.8), (3.8, 2.3), (4.3, 2.45),
                                               (4.45, 2.75), (4.0, 2.85), (3.3, 2.6), (2.6, 2.4), (2.1, 3.0),
                                               (1.75, 2.95), (2.0, 2.2)], 0.68, 0.86, "case", bevel=0.04)])
    return dict(
        parts={"Body": body, "Lever": lever, "BreechBlock": block, "Hammer": hammer},
        joints={"Lever": ((0, 6.9, 0.3), "Turn"), "BreechBlock": ((0, 5.9, 1.55), "Slide"),
                "Hammer": ((0.77, 2.4, 1.5), "Turn")},
        sights=table, muzzle=((0, 36.0, bv), 0.37), scale=0.125, ScopeMount=(0, 5.0, 3.05),
    )


# ---------------------------------------------------------------------------
# Rolling Block (Remington style, sniper): the breech block rolls back on a pin.
# Moving parts: Breech (rolls back), Hammer.
# ---------------------------------------------------------------------------
def rolling_block():
    B = []
    bv = 2.0
    barrel = cyl("barrel", (0, 6.5, bv), (0, 38.5, bv), 0.42, "blued", verts=32, r2=0.34, bevel=0.03)
    apply_all(barrel)
    bore(barrel, 38.5, bv, 0.18)
    B.append(barrel)
    B.append(rounded("forend", [(6.5, 2.3), (34.8, 2.2), (35.05, 2.0), (35.05, 1.35), (34.8, 1.15), (6.5, 0.95)],
                     0.5, 0.2, "wood", rings=3))
    B.append(cyl("ramrod", (0, 8.0, 1.0), (0, 37.8, 1.0), 0.1, "steel", verts=12))
    for i, u in enumerate((15.0, 25.0, 34.4)):
        B.append(band(f"band{i}", u, 2.52, 0.85, 0.54, "steel", length=0.5))
    rec = profile("receiver", [(6.6, 2.45), (6.6, 0.6), (6.0, 0.3), (2.6, 0.3), (2.0, 0.8), (1.7, 1.6), (1.8, 2.3),
                               (2.4, 2.6), (6.0, 2.65)], -0.62, 0.62, "case", bevel=0.08)
    apply_all(rec)
    cut(rec, box("slot", (0, 4.4, 2.0), (0.8, 4.2, 2.2), "case", 0))
    B.append(rec)
    for (u, v) in ((4.8, 1.0), (2.9, 1.0)):  # the two big pivot pins
        for side in (1, -1):
            B.append(cyl("pin", (0.6 * side, u, v), (0.7 * side, u, v), 0.2, "steel", verts=20))
    B.append(tube("guard", smooth_path([(4.4, 0.35), (4.3, -0.35), (3.4, -0.75), (2.2, -0.65), (1.7, -0.15),
                                        (1.5, 0.35)], 4), 0.08, "steel", flat=1.5))
    B.append(tube("trigger", smooth_path([(3.3, 0.35), (3.25, -0.05), (3.0, -0.35)], 4), 0.07, "blued", flat=1.3))
    B += long_gun_stock([(1.8, 2.4), (0.5, 1.5), (-3.0, 0.9), (-9.0, 0.45), (-15.3, 0.1), (-15.6, -0.25),
                         (-15.65, -2.6), (-15.6, -4.7), (-15.2, -4.85), (-9.0, -3.2), (-4.5, -1.9), (-1.0, -0.7),
                         (1.0, 0.2), (1.9, 0.5)], 0.76, -15.6, -4.7, -0.1, "steel")
    B.append(ring("swivel1", (0, 25.0, 0.55), (1, 0, 0), 0.32, 0.045, "steel"))
    B.append(ring("swivel2", (0, -10.0, -3.3), (1, 0, 0), 0.32, 0.045, "steel"))
    sobjs, table = sights(38.0, 2.3, 2.72, 9.0, 2.42, 2.72)
    B += sobjs
    B.append(box("ladder", (0, 9.45, 2.47), (0.35, 0.9, 0.08), "blued", 0.02))
    body = join("Body", B)
    breech = join("Breech", [profile("breech", [(6.2, 2.25), (6.2, 1.2), (5.1, 0.75), (4.45, 1.1), (4.3, 2.4),
                                               (4.55, 2.95), (4.9, 2.85), (5.6, 2.62)], -0.38, 0.38, "case", bevel=0.05)])
    hammer = join("Hammer", [profile("hammer", [(3.4, 0.75), (3.8, 1.6), (4.0, 2.35), (3.7, 2.7), (3.1, 3.1),
                                               (2.7, 3.65), (2.35, 3.55), (2.65, 3.0), (2.85, 2.2), (2.6, 1.0)],
                                     -0.3, 0.3, "case", bevel=0.05)])
    return dict(
        parts={"Body": body, "Breech": breech, "Hammer": hammer},
        joints={"Breech": ((0, 4.8, 1.0), "Turn"), "Hammer": ((0, 2.9, 1.0), "Turn")},
        sights=table, muzzle=((0, 38.5, bv), 0.34), scale=0.12, ScopeMount=(0, 4.2, 3.0),
    )


# ---------------------------------------------------------------------------
# LeMat: 9-shot cylinder around a short shot barrel, octagonal top barrel, lanyard ring.
# ---------------------------------------------------------------------------
def lemat():
    B = []
    cv = 2.7  # cylinder centre (= shot barrel)
    bv = cv + 0.66  # top barrel
    barrel = cyl("barrel", (0, 4.2, bv), (0, 10.6, bv), 0.33, "blued", verts=8, bevel=0.02, rot=math.pi / 8)
    apply_all(barrel)
    bore(barrel, 10.6, bv, 0.14)
    B.append(barrel)
    shot = cyl("shotbarrel", (0, 4.2, cv), (0, 7.9, cv), 0.33, "blued", verts=32, bevel=0.03)
    apply_all(shot)
    bore(shot, 7.9, cv, 0.24)
    B.append(shot)
    B.append(profile("lug", [(4.2, bv), (8.4, bv), (8.4, cv + 0.25), (4.2, cv)], -0.18, 0.18, "blued", bevel=0.03))
    B.append(cyl("rammer", (0.32, 4.4, cv - 0.38), (0.32, 7.4, cv - 0.38), 0.1, "steel", verts=12))
    frame = profile("frame", [(4.35, 3.6), (4.35, 1.75), (3.9, 1.5), (1.2, 1.4), (0.6, 1.7), (0.45, 2.6),
                              (0.7, 3.4), (1.05, 3.8), (1.6, 3.85), (1.6, 3.3), (4.0, 3.75)], -0.58, 0.58, "case", bevel=0.07)
    apply_all(frame)
    cut(frame, box("win", (0, 2.75, 2.7), (2.4, 1.8, 2.6), "case", 0))
    B.append(frame)
    for (u, v) in ((3.9, 1.75), (1.0, 2.0), (2.2, 1.6)):
        B.append(screw("screw", 0.58, u, v, 0.08, "steel"))
        B.append(screw("screw", -0.58, u, v, 0.08, "steel", side=-1))
    B.append(tube("guard", smooth_path([(3.0, 1.45), (3.0, 0.85), (2.55, 0.45), (1.8, 0.45), (1.35, 0.85),
                                        (1.2, 1.45)], 4), 0.08, "case", flat=1.5))
    B.append(tube("trigger", smooth_path([(2.25, 1.45), (2.2, 1.05), (2.0, 0.8)], 4), 0.06, "blued", flat=1.2))
    grip = smooth_path([(1.15, 1.5), (0.7, 0.4), (0.2, -0.9), (-0.05, -1.95), (-0.9, -2.1), (-1.7, -1.9),
                        (-1.35, -0.8), (-0.7, 0.6), (-0.1, 1.55), (0.55, 1.95)], 3)
    B.append(rounded("grip", grip, 0.52, 0.28, "grip", rings=4))
    B.append(tube("buttcap", [(0.0, -2.0), (-0.9, -2.18), (-1.72, -1.98)], 0.1, "case", flat=2.4))
    B.append(ring("lanyard", (0, -0.9, -2.55), (1, 0, 0), 0.3, 0.05, "steel"))
    sobjs, table = sights(10.2, bv + 0.25, bv + 0.62, 1.35, 3.8, 4.06)
    B += sobjs
    body = join("Body", B)
    cylp = join("Cylinder", [revolver_cylinder("Cylinder", 2.05, 3.55, cv, 0.95, 9, False, chamber_r=0.16,
                                               chamber_at=0.66, centre_hole=0.34)])
    hammer = join("Hammer", [profile("hammer", [(1.05, 1.85), (1.25, 2.9), (1.2, 3.5), (0.85, 4.1), (0.45, 4.45),
                                               (0.15, 4.4), (0.4, 4.05), (0.6, 3.5), (0.55, 2.4), (0.7, 1.8)],
                                     -0.14, 0.14, "case", bevel=0.04)])
    return dict(
        parts={"Body": body, "Cylinder": cylp, "Hammer": hammer},
        joints={"Cylinder": ((0, 2.8, cv), "Spin"), "Hammer": ((0, 0.8, 1.9), "Turn")},
        sights=table, muzzle=((0, 10.6, bv), 0.33), scale=0.14,
    )


# ---------------------------------------------------------------------------
# Dragoon (Colt 1848 style): big, heavy, open-top frame, loading lever under the barrel, brass guard.
# ---------------------------------------------------------------------------
def dragoon():
    B = []
    bv = 3.2
    cv = bv - 0.62
    barrel = cyl("barrel", (0, 7.4, bv), (0, 13.0, bv), 0.38, "blued", verts=32, bevel=0.03)
    apply_all(barrel)
    bore(barrel, 13.0, bv, 0.2)
    B.append(barrel)
    B.append(cyl("barrel_oct", (0, 5.0, bv), (0, 7.45, bv), 0.44, "blued", verts=8, rot=math.pi / 8, bevel=0.02))
    B.append(profile("lug", [(5.0, bv), (9.4, bv), (9.4, bv - 0.25), (8.9, cv - 0.3), (7.4, cv - 0.45),
                             (5.0, cv - 0.45)], -0.3, 0.3, "blued", bevel=0.05))
    # loading lever folded under the barrel
    B.append(profile("loadlever", [(12.2, bv - 0.38), (12.2, bv - 0.6), (9.2, cv - 0.6), (6.0, cv - 0.62),
                                   (5.8, cv - 0.45), (9.2, cv - 0.42)], -0.1, 0.1, "case", bevel=0.03))
    B.append(cyl("rammer", (0, 5.0, cv - 0.15), (0, 5.4, cv - 0.15), 0.16, "steel", verts=12))
    frame = profile("frame", [(5.05, cv + 0.6), (5.05, 1.4), (4.6, 1.2), (1.6, 1.15), (1.0, 1.5), (0.85, 2.4),
                              (1.0, 3.3), (1.35, 3.55), (1.55, 3.0), (1.9, cv + 0.4)], -0.6, 0.6, "case", bevel=0.08)
    apply_all(frame)
    cut(frame, box("win", (0, 3.45, cv), (2.6, 2.75, 2.6), "case", 0))
    B.append(frame)
    B.append(cyl("arbor", (0, 1.8, cv), (0, 5.1, cv), 0.14, "steel", verts=12))
    for (u, v) in ((4.6, 1.45), (1.3, 1.6), (2.2, 1.3)):
        B.append(screw("screw", 0.6, u, v, 0.09, "steel"))
        B.append(screw("screw", -0.6, u, v, 0.09, "steel", side=-1))
    B.append(tube("guard", smooth_path([(3.6, 1.2), (3.5, 0.45), (2.9, 0.3), (1.9, 0.3), (1.75, 0.7),
                                        (1.6, 1.2)], 4), 0.09, "brass", flat=1.6))
    B.append(tube("trigger", smooth_path([(2.75, 1.2), (2.7, 0.8), (2.5, 0.55)], 4), 0.065, "blued", flat=1.2))
    grip = smooth_path([(1.65, 1.2), (1.3, 0.3), (0.95, -0.9), (0.9, -1.75), (0.0, -1.85), (-1.2, -1.75),
                        (-1.05, -0.9), (-0.6, 0.3), (0.1, 1.25), (0.8, 1.7), (1.1, 1.55)], 3)
    B.append(rounded("grip", grip, 0.58, 0.3, "wood", rings=4))
    B.append(tube("backstrap", smooth_path([(0.95, 1.75), (0.1, 1.3), (-0.62, 0.3), (-1.1, -0.9), (-1.25, -1.8)], 5),
                  0.11, "brass", flat=2.3))
    B.append(tube("buttstrap", [(0.95, -1.82), (0.0, -1.95), (-1.25, -1.82)], 0.1, "brass", flat=2.6))
    # open top: the rear sight notch sits on the back of the frame
    sobjs, table = sights(12.6, bv + 0.3, bv + 0.66, 1.3, 3.6, 3.86)
    B += sobjs
    B.append(box("rear_block", (0, 1.3, 3.5), (0.4, 0.3, 0.2), "case", 0.03))
    body = join("Body", B)
    cylp = join("Cylinder", [revolver_cylinder("Cylinder", 2.1, 4.75, cv, 0.92, 6, False, chamber_r=0.24,
                                               chamber_at=0.62)])
    hammer = join("Hammer", [profile("hammer", [(1.5, 1.8), (1.6, 3.0), (1.45, 3.55), (1.15, 3.95), (0.8, 4.1),
                                               (0.65, 3.92), (0.95, 3.6), (1.0, 3.0), (0.95, 2.2), (1.1, 1.75)],
                                     -0.15, 0.15, "case", bevel=0.04)])
    return dict(
        parts={"Body": body, "Cylinder": cylp, "Hammer": hammer},
        joints={"Cylinder": ((0, 3.45, cv), "Spin"), "Hammer": ((0, 1.25, 1.9), "Turn")},
        sights=table, muzzle=((0, 13.0, bv), 0.38), scale=0.14,
    )


# ---------------------------------------------------------------------------
# Winchester rig + animations (runs after the model is scaled to studs)
# ---------------------------------------------------------------------------
LEVER_OPEN = 45  # degrees the lever swings down
HAMMER_COCK = 38  # degrees the hammer is pushed back
BOLT_TRAVEL = 1.6  # inches the bolt slides back
FPS = 30


def rig_winchester(parts, S, gdir):
    import bpy
    from mathutils import Vector
    scene = bpy.context.scene
    scene.render.fps = FPS
    arm_data = bpy.data.armatures.new("WinchesterRig")
    arm = bpy.data.objects.new("WinchesterRig", arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm_data.edit_bones
    root = eb.new("Root")
    root.head, root.tail = (0, 0, 0), (0, 0.4, 0)
    heads = {"Lever": parts["Lever"].location, "Hammer": parts["Hammer"].location, "Bolt": parts["Bolt"].location,
             "Cartridge": Vector((0.62 * S + 0.25, 5.6 * S, 1.35 * S))}
    for name, h in heads.items():
        b = eb.new(name)
        b.head = h
        b.tail = h + Vector((0, 0.3, 0))
        b.parent = root
    bpy.ops.object.mode_set(mode="OBJECT")
    # a cartridge to push through the loading gate (.44 rimfire, brass)
    import lib
    cart = lib.cyl("Cartridge", (0, -0.675 * S, 0), (0, 0.675 * S, 0), 0.23 * S, "brass", verts=12)
    cart.location = heads["Cartridge"]
    cart.data.materials.clear()
    cm = bpy.data.materials.new("Cartridge")
    cm.use_nodes = True
    cm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.75, 0.55, 0.2, 1)
    cm.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 1.0
    cart.data.materials.append(cm)
    bpy.context.view_layer.update()
    for name, obj in list(parts.items()) + [("Cartridge", cart)]:
        mw = obj.matrix_world.copy()
        obj.parent = arm
        obj.parent_type = "BONE"
        obj.parent_bone = "Root" if name == "Body" else name
        obj.matrix_world = mw
    pb = arm.pose.bones
    for b in pb:
        b.rotation_mode = "XYZ"

    def key(frame, lever=0.0, hammer=None, bolt=0.0, cart=None):
        pb["Lever"].rotation_euler = (math.radians(lever), 0, 0)
        pb["Lever"].keyframe_insert("rotation_euler", frame=frame)
        if hammer is not None:
            pb["Hammer"].rotation_euler = (math.radians(hammer), 0, 0)
            pb["Hammer"].keyframe_insert("rotation_euler", frame=frame)
        pb["Bolt"].location = (0, -BOLT_TRAVEL * S * bolt, 0)  # bone Y = forwards
        pb["Bolt"].keyframe_insert("location", frame=frame)
        if cart is not None:
            (dx, dy, sc) = cart
            pb["Cartridge"].location = (-dx, dy, 0)
            pb["Cartridge"].scale = (sc, sc, sc)
            pb["Cartridge"].keyframe_insert("location", frame=frame)
            pb["Cartridge"].keyframe_insert("scale", frame=frame)

    arm.animation_data_create()

    def cycle(start, cocked_before=True):
        # lever down: bolt back, hammer pushed back; lever up: bolt home, hammer stays cocked
        key(start, 0, HAMMER_COCK if cocked_before else 0, 0)
        key(start + 6, LEVER_OPEN, HAMMER_COCK + 6, 1)
        key(start + 8, LEVER_OPEN, HAMMER_COCK + 6, 1)
        key(start + 15, 0, HAMMER_COCK, 0)
        return start + 15

    # Fire: hammer falls, then the lever is worked for the next round
    fire = bpy.data.actions.new("Fire")
    arm.animation_data.action = fire
    key(1, 0, HAMMER_COCK, 0, (0, 0, 0))
    key(3, 0, 0, 0, (0, 0, 0))
    cycle(8, cocked_before=False)
    fire.use_fake_user = True

    # LeverReload: rounds pushed in through the side gate one by one, then a lever cycle to chamber one
    reload = bpy.data.actions.new("LeverReload")
    arm.animation_data.action = reload
    f = 1
    key(f, 0, HAMMER_COCK, 0, (0, 0, 0))
    rounds = 4
    for i in range(rounds):
        key(f + 2, 0, HAMMER_COCK, 0, (0, -0.05, 1))  # round appears by the gate
        key(f + 8, 0, HAMMER_COCK, 0, (0.2, 0.12, 1))  # pushed in and forwards
        key(f + 9, 0, HAMMER_COCK, 0, (0.2, 0.12, 0))  # gone into the magazine
        f += 10
    cycle(f + 4)
    reload.use_fake_user = True
    for act in (fire, reload):
        for fc in getattr(act, "fcurves", []):
            for kp in fc.keyframe_points:
                kp.interpolation = "BEZIER"
    arm.animation_data.action = reload
    scene.frame_start, scene.frame_end = 1, f + 20

    # rigged FBX with both animations (for Blender / Roblox's animation importer)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    for o in list(parts.values()) + [cart]:
        o.select_set(True)
    bpy.ops.export_scene.fbx(filepath=os.path.join(gdir, "Winchester_Rigged.fbx"), use_selection=True,
                             object_types={"ARMATURE", "MESH"}, add_leaf_bones=False, bake_anim=True,
                             bake_anim_use_all_actions=True, bake_anim_use_nla_strips=False,
                             path_mode="COPY", embed_textures=True, axis_forward="-Z", axis_up="Y")
    # the cartridge stays in the .blend only
    cart.hide_set(False)
    # export only the parts for the in-game model (caller exports selected meshes)
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts.values():
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    cart.hide_viewport = False
    # re-parent after the game FBX is written: caller saves the .blend last
    _REPARENT.append((arm, parts, cart))


_REPARENT = []
