"""
Builds the Rob West guns in Blender, bakes the three skin tiers, renders
previews and exports everything.

  python3.13 build.py <out_dir> [GunName ...]

Per gun, writes into <out_dir>/<Gun>/:
  <Gun>.blend            the model, with the three skins as materials (Skin_T1/T2/T3)
  <Gun>.fbx              for Roblox Studio's 3D importer (tier 1 texture inside)
  <Gun>_T1/T2/T3.jpg     the skins (one image each; tier 2/3 are uploaded as images)
  <Gun>_preview.jpg      the three tiers side by side
and <out_dir>/gundata.json (sights, pivots, sizes in studs for the game code).
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import skins  # noqa: E402
import guns  # noqa: E402

TEX = 1024
bpy.context.preferences.filepaths.save_version = 0


def uv_atlas(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(55), island_margin=0.004, area_weight=0.0,
                             scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.004, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


def class_materials(objs):
    mats = set()
    for o in objs:
        for s in o.material_slots:
            mats.add(s.material)
    return [m for m in mats if m]


def bake(objs, image, kind):
    for m in class_materials(objs):
        node = m.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = image
        node.name = "bake_target"
        m.node_tree.nodes.active = node
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.bake.margin = 6
    if kind == "AO":
        scene.cycles.samples = 48
        bpy.ops.object.bake(type="AO", use_clear=True)
    else:
        scene.cycles.samples = 4
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, use_clear=True)
    for m in class_materials(objs):
        n = m.node_tree.nodes.get("bake_target")
        if n:
            m.node_tree.nodes.remove(n)


def img(name):
    if name in bpy.data.images:
        bpy.data.images.remove(bpy.data.images[name])
    return bpy.data.images.new(name, TEX, TEX, alpha=False)


def skin_material(name, image):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = image
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.45
    bsdf.inputs["Metallic"].default_value = 0.25
    return m


def to_frame(p, S):
    """(x, u, v) inches -> game frame studs (x right, y up, z back)."""
    return [round(p[0] * S, 4), round(p[2] * S, 4), round(-p[1] * S, 4)]


def size_frame(s, S):
    return [round(s[0] * S, 4), round(s[2] * S, 4), round(s[1] * S, 4)]


def bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = -lo
    for o in objs:
        for v in o.data.vertices:
            w = o.matrix_world @ v.co
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def setup_render(objs, out, images):
    """Three copies side by side (one per tier), lit like an outdoor product shot."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    lo, hi = bounds(objs)
    length = hi.y - lo.y
    height = hi.z - lo.z
    gap = height * 1.25
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.78, 0.76, 0.72, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    scene.world = world
    copies = []
    for i, im in enumerate(images):
        mat = skin_material(f"preview_{i}", im)
        for o in objs:
            c = o.copy()
            c.data = o.data.copy()
            c.data.materials.clear()
            c.data.materials.append(mat)
            for p in c.data.polygons:
                p.material_index = 0
            c.location = o.location + Vector((0, 0, -i * gap))
            bpy.context.collection.objects.link(c)
            copies.append(c)
    for o in objs:
        o.hide_render = True
    cam_d = bpy.data.cameras.new("cam")
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = max(length, (height + 2 * gap) * 2.2) * 1.08
    cam = bpy.data.objects.new("cam", cam_d)
    cy = (lo.y + hi.y) / 2
    cz = (lo.z + hi.z) / 2 - gap
    target = Vector((0, cy, cz))
    direction = Vector((1.0, 0.32, 0.22)).normalized()
    cam.location = target + direction * 10 * length
    cam.rotation_euler = direction.to_track_quat("Z", "Y").to_euler()
    bpy.context.collection.objects.link(cam)
    scene.camera = cam
    for (rx, rz, e) in ((50, 60, 4.0), (-40, -120, 1.5)):
        ld = bpy.data.lights.new("sun", "SUN")
        ld.energy = e
        lo_ = bpy.data.objects.new("sun", ld)
        lo_.rotation_euler = (math.radians(rx), 0, math.radians(rz))
        bpy.context.collection.objects.link(lo_)
    scene.render.resolution_x = 1600
    scene.render.resolution_y = int(1600 / 2.2)
    scene.render.filepath = out
    bpy.ops.render.render(write_still=True)
    for c in copies:
        bpy.data.objects.remove(c)
    for o in objs:
        o.hide_render = False


def build_gun(name, builder, out_dir, rig=None):
    lib.clear_scene()
    d = builder()
    parts = d["parts"]
    objs = list(parts.values())
    S = d["scale"]
    gdir = os.path.join(out_dir, name)
    os.makedirs(gdir, exist_ok=True)

    # pivots: each moving part's origin goes on its pivot
    for pname, (pivot, kind) in d["joints"].items():
        lib.set_origin(parts[pname], pivot)

    uv_atlas(objs)
    ao = img(f"{name}_AO")
    bake(objs, ao, "AO")
    ao_px = np.array(ao.pixels[:]).reshape(TEX, TEX, 4)[:, :, 0:1]
    images = []
    for tier in (1, 2, 3):
        for m in class_materials(objs):
            skins.build(m, m.name[4:], tier)
        im = img(f"{name}_T{tier}")
        bake(objs, im, "DIFFUSE")
        px = np.array(im.pixels[:]).reshape(TEX, TEX, 4)
        px[:, :, :3] *= (0.45 + 0.55 * ao_px)
        im.pixels[:] = px.ravel()
        im.filepath_raw = os.path.join(gdir, f"{name}_T{tier}.jpg")
        im.file_format = "JPEG"
        bpy.context.scene.render.image_settings.quality = 92
        im.save(quality=92)
        images.append(im)

    bpy.context.scene.render.image_settings.file_format = "JPEG"
    bpy.context.scene.render.image_settings.quality = 90
    setup_render(objs, os.path.join(gdir, f"{name}_preview.jpg"), images)

    # one skin material per tier; the model wears tier 1
    skin_mats = [skin_material(f"Skin_T{t}", images[t - 1]) for t in (1, 2, 3)]
    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(skin_mats[0])
        for p in o.data.polygons:
            p.material_index = 0
    for m in skin_mats[1:]:
        m.use_fake_user = True
    # keep the procedural class materials too (set to tier 1) so the skins can be re-worked
    for m in bpy.data.materials:
        if m.name.startswith("cls_"):
            m.use_fake_user = True

    # game data (studs)
    lo, hi = bounds(objs)
    data = {
        "Scale": S,
        "Box": {"Centre": to_frame((lo + hi) / 2, S), "Size": size_frame(hi - lo, S)},
        "Parts": sorted(parts.keys()),
        "Joints": {k: {"Pivot": to_frame(p, S), "Kind": kind} for k, (p, kind) in d["joints"].items()},
        "Sights": {k: {"Centre": to_frame(c, S), "Size": size_frame(s, S)} for k, (c, s) in d["sights"].items()},
        "Muzzle": to_frame(d["muzzle"][0], S),
        "BoreRadius": round(d["muzzle"][1] * S, 4),
    }
    for extra in ("ScopeMount",):
        if extra in d:
            data[extra] = to_frame(d[extra], S)

    # scale everything to studs (1 Blender unit = 1 stud)
    for o in objs:
        o.location = o.location * S
        o.data.transform(Matrix.Scale(S, 4))
        o.data.update()

    if rig:
        rig(parts, S, gdir)

    # FBX for Roblox: rigid parts, no armature
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.fbx(filepath=os.path.join(gdir, f"{name}.fbx"), use_selection=True,
                             object_types={"MESH"}, apply_unit_scale=True, global_scale=1.0,
                             path_mode="COPY", embed_textures=True, mesh_smooth_type="FACE",
                             bake_anim=False, axis_forward="-Z", axis_up="Y")
    for (arm, parts_, cart) in getattr(guns, "_REPARENT", []):
        for nm, o in parts_.items():
            mw = o.matrix_world.copy()
            o.parent = arm
            o.parent_type = "BONE"
            o.parent_bone = "Root" if nm == "Body" else nm
            o.matrix_world = mw
    if hasattr(guns, "_REPARENT"):
        guns._REPARENT.clear()
    for im in images:
        im.pack()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(gdir, f"{name}.blend"), compress=True)
    return data


ALL = {
    "SingleAction": (guns.single_action, None),
}
for extra in ("winchester", "sharps", "rolling_block", "lemat", "dragoon"):
    if hasattr(guns, extra):
        nm = {"winchester": "Winchester", "sharps": "Sharps", "rolling_block": "RollingBlock",
              "lemat": "LeMat", "dragoon": "Dragoon"}[extra]
        ALL[nm] = (getattr(guns, extra), getattr(guns, "rig_" + extra, None))

if __name__ == "__main__":
    out_dir = sys.argv[1]
    which = sys.argv[2:] or list(ALL)
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "gundata.json")
    alldata = json.load(open(path)) if os.path.exists(path) else {}
    for nm in which:
        fn, rig = ALL[nm]
        alldata[nm] = build_gun(nm, fn, out_dir, rig)
        json.dump(alldata, open(path, "w"), indent=1, sort_keys=True)
        print("built", nm)
