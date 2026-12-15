"""
Shared helpers for building the Rob West guns in Blender (bpy).

Every gun is modelled in INCHES, in side view:
  Blender X = the gun's right side, Blender Y = forwards (towards the muzzle),
  Blender Z = up. The origin is where the shooting hand holds the gun.
Points are written (u, v) = (forwards, up), or (x, u, v) in 3D.
Each piece gets a material CLASS (blued, brass, wood, case, grip, steel,
silver, gold); the skin tiers decide what each class looks like.
"""
import math
import bmesh
import bpy
from mathutils import Vector, Matrix

CLASSES = ["blued", "brass", "wood", "case", "grip", "steel", "dark"]


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _mat(cls):
    name = "cls_" + cls
    m = bpy.data.materials.get(name)
    if not m:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
    return m


def _finish(obj, cls, bevel=0.0, segs=2, smooth=True, angle=40):
    obj.data.materials.append(_mat(cls))
    if bevel > 0:
        mod = obj.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = segs
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(30)
        mod.harden_normals = False
    if smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
        try:
            mod = obj.modifiers.new("smooth", "SMOOTH_BY_ANGLE")
        except Exception:
            mod = None
        if hasattr(obj.data, "set_sharp_from_angle"):
            obj.data.set_sharp_from_angle(angle=math.radians(angle))
    bpy.context.collection.objects.link(obj)
    return obj


def _obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return bpy.data.objects.new(name, me)


def profile(name, pts, x0, x1, cls, bevel=0.05, segs=2):
    """Side-view outline (u, v) extruded across from x = x0 to x = x1."""
    bm = bmesh.new()
    verts = [bm.verts.new((x0, u, v)) for (u, v) in pts]
    face = bm.faces.new(verts)
    bmesh.ops.recalc_face_normals(bm, faces=[face])
    res = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [e for e in res["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=moved, vec=(x1 - x0, 0, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return _finish(_obj(name, bm), cls, bevel, segs)


def cyl(name, a, b, r, cls, verts=32, r2=None, bevel=0.0, rot=0.0, cap=True):
    """Cylinder (or cone with r2) from point a to point b, both (x, u, v)."""
    a, b = Vector(a), Vector(b)
    d = b - a
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=verts,
                          radius1=r, radius2=(r if r2 is None else r2), depth=d.length)
    # cone is built along Z centred on 0
    rot_m = Matrix.Rotation(rot, 4, "Z")
    bmesh.ops.transform(bm, matrix=rot_m, verts=bm.verts)
    q = Vector((0, 0, 1)).rotation_difference(d.normalized())
    bmesh.ops.transform(bm, matrix=Matrix.Translation((a + b) / 2) @ q.to_matrix().to_4x4(), verts=bm.verts)
    return _finish(_obj(name, bm), cls, bevel, 2, angle=50)


def box(name, c, s, cls, bevel=0.03):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=s, verts=bm.verts)
    bmesh.ops.translate(bm, vec=c, verts=bm.verts)
    return _finish(_obj(name, bm), cls, bevel, 2, smooth=False)


def tube(name, pts, r, cls, closed=False, x=0.0, flat=None):
    """A round (or flattened) bar along a side-view path of (u, v) points."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    sp = cu.splines.new("POLY")
    sp.points.add(len(pts) - 1)
    for i, (u, v) in enumerate(pts):
        sp.points[i].co = (x, u, v, 1)
    sp.use_cyclic_u = closed
    cu.bevel_depth = r
    cu.bevel_resolution = 4
    cu.use_fill_caps = True
    tmp = bpy.data.objects.new(name + "_c", cu)
    bpy.context.collection.objects.link(tmp)
    # smooth the path a little
    sp.type = "BEZIER" if False else "POLY"
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp)
    obj = bpy.data.objects.new(name, me)
    if flat:
        for vtx in me.vertices:
            vtx.co.x = x + (vtx.co.x - x) * flat
    return _finish(obj, cls, 0, smooth=True, angle=60)


def smooth_path(pts, n=6):
    """Catmull-Rom through (u, v) points, n steps between each pair."""
    out = []
    P = [pts[0]] + list(pts) + [pts[-1]]
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = (Vector(P[i - 1]), Vector(P[i]), Vector(P[i + 1]), Vector(P[i + 2]))
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            q = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
            out.append((q.x, q.y))
    out.append(tuple(pts[-1]))
    clean = [out[0]]
    for p in out[1:]:
        if (Vector(p) - Vector(clean[-1])).length > 0.02:
            clean.append(p)
    return clean


def ring(name, centre, axis, R, r, cls):
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=24, minor_segments=8,
                                     location=centre)
    obj = bpy.context.active_object
    obj.name = name
    q = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized())
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = q
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    obj.data.materials.append(_mat(cls))
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def screw(name, x, u, v, r=0.09, cls="steel", side=1):
    """A screw head on the side of a part (side = +1 right, -1 left)."""
    return cyl(name, (x, u, v), (x + 0.04 * side, u, v), r, cls, verts=16, r2=r * 0.8)


def cut(target, cutter):
    """Boolean difference, then deletes the cutter."""
    mod = target.modifiers.new("cut", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = cutter
    mod.solver = "EXACT"
    bpy.context.view_layer.objects.active = target
    # keep the bevel after the cut
    while target.modifiers.find("cut") > 0:
        bpy.ops.object.modifier_move_up(modifier="cut")
    bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(cutter)


def apply_all(obj):
    bpy.context.view_layer.objects.active = obj
    for m in list(obj.modifiers):
        if m.type == "NODES" and "Smooth by Angle" in m.name:
            continue
        try:
            bpy.ops.object.modifier_apply(modifier=m.name)
        except Exception:
            obj.modifiers.remove(m)


def join(name, objs):
    """Joins objects into one part (keeps each piece's material class)."""
    objs = [o for o in objs if o]
    for o in objs:
        apply_all(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    obj.data.name = name
    # merge duplicate material slots
    seen = {}
    for i, slot in enumerate(obj.material_slots):
        seen.setdefault(slot.material.name, i)
    remap = {i: seen[s.material.name] for i, s in enumerate(obj.material_slots)}
    for p in obj.data.polygons:
        p.material_index = remap[p.material_index]
    return obj


def set_origin(obj, point):
    """Moves an object's origin to a pivot point (x, u, v) without moving the mesh."""
    p = Vector(point)
    obj.data.transform(Matrix.Translation(-p))
    obj.location = p


def _offset(pts, d):
    """Moves each point of a closed (u, v) outline inwards by d."""
    n = len(pts)
    # orientation: positive area = counter-clockwise
    area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
    sgn = 1 if area > 0 else -1
    out = []
    for i in range(n):
        p0, p1, p2 = Vector(pts[i - 1]), Vector(pts[i]), Vector(pts[(i + 1) % n])
        e1 = (p1 - p0).normalized()
        e2 = (p2 - p1).normalized()
        n1 = Vector((-e1.y, e1.x)) * sgn  # inward normals
        n2 = Vector((-e2.y, e2.x)) * sgn
        m = (n1 + n2)
        if m.length < 1e-6:
            m = n1
        m.normalize()
        k = max(0.4, m.dot(n1))
        q = p1 + m * (d / k)
        out.append((q.x, q.y))
    return out


def rounded(name, pts, half_w, r, cls, rings=4):
    clean = [pts[0]]
    for p in pts[1:]:
        if (Vector(p) - Vector(clean[-1])).length > 0.02:
            clean.append(p)
    if (Vector(clean[0]) - Vector(clean[-1])).length < 0.02:
        clean.pop()
    pts = clean
    """A solid from a side outline with all its long edges rounded over (radius r):
    stocks, grips, fore-ends."""
    import math as _m
    layers = []
    for k in range(rings + 1):  # left edge -> flat
        a = _m.pi / 2 * k / rings
        layers.append((-half_w + r - r * _m.cos(a) * 1.0 + 0 * a, r * (1 - _m.sin(a))))
    # x from -half_w (inset r) to -half_w+r (inset 0)
    layers = []
    for k in range(rings + 1):
        a = _m.pi / 2 * k / rings
        layers.append((-half_w + r - r * _m.cos(a), r - r * _m.sin(a)))
    for k in range(rings + 1):
        a = _m.pi / 2 * k / rings
        layers.append((half_w - r + r * _m.sin(a), r - r * _m.cos(a)))
    n_ = len(pts)
    area = sum(pts[i][0] * pts[(i + 1) % n_][1] - pts[(i + 1) % n_][0] * pts[i][1] for i in range(n_))
    if area < 0:
        pts = list(reversed(pts))  # counter-clockwise, so the side faces point outwards as built
    bm = bmesh.new()
    rows = []
    for (x, inset) in layers:
        ring_pts = _offset(pts, inset) if inset > 1e-5 else pts
        rows.append([bm.verts.new((x, u, v)) for (u, v) in ring_pts])
    n = len(pts)
    for a_row, b_row in zip(rows, rows[1:]):
        for i in range(n):
            bm.faces.new((a_row[i], a_row[(i + 1) % n], b_row[(i + 1) % n], b_row[i]))
    c0 = bm.faces.new(list(rows[0]))
    c1 = bm.faces.new(list(rows[-1]))
    for f, want in ((c0, -1), (c1, 1)):
        f.normal_update()
        if f.normal.x * want < 0:
            f.normal_flip()
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    return _finish(_obj(name, bm), cls, 0, smooth=True, angle=50)
