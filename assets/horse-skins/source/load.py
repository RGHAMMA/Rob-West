"""Shared: import the exported store horse and set up a preview scene."""
import math, os
import bpy
from mathutils import Vector

OBJ = os.environ.get("HORSE_OBJ", "Export.obj")  # Studio export of the Horse


def load_horse():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.obj_import(filepath=OBJ)
    horse = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    # move to origin: centre in x/y, hooves on z=0
    ws = [horse.matrix_world @ v.co for v in horse.data.vertices]
    mn = Vector([min(w[i] for w in ws) for i in range(3)])
    mx = Vector([max(w[i] for w in ws) for i in range(3)])
    centre = (mn + mx) / 2
    horse.location -= Vector((centre.x, centre.y, mn.z))
    bpy.context.view_layer.update()
    ws = [horse.matrix_world @ v.co for v in horse.data.vertices]
    mn = Vector([min(w[i] for w in ws) for i in range(3)])
    mx = Vector([max(w[i] for w in ws) for i in range(3)])
    return horse, mn, mx


def stage(target=(0, 0, 3.2), cams=(("side", (-14, 0, 4.0)),), lens=40, res=(1100, 800)):
    scn = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=80)
    g = bpy.context.object
    gm = bpy.data.materials.new("ground")
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.42, 0.37, 0.28, 1)
    g.data.materials.append(gm)
    bpy.ops.object.light_add(type="SUN", rotation=(math.radians(45), 0, math.radians(-60)))
    bpy.context.object.data.energy = 3.0
    w = bpy.data.worlds.new("w")
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.6, 0.7, 0.85, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    scn.world = w
    scn.render.engine = "CYCLES"
    scn.cycles.device = "CPU"
    scn.cycles.samples = 24
    scn.render.resolution_x, scn.render.resolution_y = res
    bpy.ops.object.empty_add(location=target)
    tgt = bpy.context.object
    out = []
    for name, loc in cams:
        bpy.ops.object.camera_add(location=loc)
        c = bpy.context.object
        c.data.lens = lens
        con = c.constraints.new("TRACK_TO")
        con.target = tgt
        out.append((name, c))
    return out


def render(cam, path):
    scn = bpy.context.scene
    scn.camera = cam
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)
