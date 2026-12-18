"""Renders saddles from Saddles.blend on the horse.
python3 preview.py Saddles.blend horse_skin.png out_dir [names...] [--cycles] [--views side,front,q]"""
import math, os, sys
import bpy
from mathutils import Vector

args = [a for a in sys.argv[1:] if not a.startswith("--")]
flags = [a for a in sys.argv[1:] if a.startswith("--")]
BLEND, SKIN, OUT = args[0], args[1], args[2]
NAMES = args[3:]
CYCLES = True
VIEWS = next((f.split("=")[1] for f in flags if f.startswith("--views=")), "side,q,back").split(",")
RES = next((int(f.split("=")[1]) for f in flags if f.startswith("--res=")), 700)
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=BLEND)
scn = bpy.context.scene

# horse skin
img = bpy.data.images.load(os.path.abspath(SKIN))
hm = bpy.data.materials.new("horse")
hm.use_nodes = True
nt = hm.node_tree
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = img
nt.links.new(tex.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
nt.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.8
for o in bpy.data.collections["Horse"].objects:
    o.data.materials.clear()
    o.data.materials.append(hm)
bpy.data.collections["Fit"].hide_render = True
all_saddles = [c.name for c in bpy.data.collections if c.name not in ("Horse", "Fit")]
NAMES = NAMES or all_saddles

hz = [(o.matrix_world @ v.co) for o in bpy.data.collections["Horse"].objects for v in o.data.vertices]
X0 = (min(v.x for v in hz) + max(v.x for v in hz)) / 2
G = min(v.z for v in hz)
bpy.ops.mesh.primitive_plane_add(size=60, location=(X0, 631, G))
gm = bpy.data.materials.new("ground")
gm.use_nodes = True
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.42, 0.36, 0.27, 1)
bpy.context.object.data.materials.append(gm)
bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), 0, math.radians(-50)))
bpy.context.object.data.energy = 3.2
w = bpy.data.worlds.new("w")
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.72, 0.85, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = 0.8
scn.world = w
if CYCLES:
    scn.render.engine = "CYCLES"
    scn.cycles.device = "CPU"
    scn.cycles.samples = int(next((f.split("=")[1] for f in flags if f.startswith("--samples=")), 12))
    scn.cycles.use_denoising = True
else:
    scn.render.engine = "BLENDER_WORKBENCH"
    scn.display.shading.light = "STUDIO"
    scn.display.shading.color_type = "TEXTURE"
    scn.display.shading.show_shadows = True
    scn.display.shading.show_cavity = True
scn.render.resolution_x = RES
scn.render.resolution_y = int(RES * 0.8)

tgt_loc = Vector((X0, 631.2, 6.6))
bpy.ops.object.empty_add(location=tgt_loc)
tgt = bpy.context.object
CAMS = {
    "side": (Vector((X0 + 9, 631.2, 7.2)), 38),
    "left": (Vector((X0 - 9, 631.2, 7.2)), 38),
    "q": (Vector((X0 + 5.5, 635.5, 9.5)), 35),
    "back": (Vector((X0 - 4.5, 626.0, 9.0)), 35),
    "front": (Vector((X0, 640, 7.5)), 60),
    "top": (Vector((X0 + 0.01, 631.2, 16)), 45),
    "wide": (Vector((X0 + 14, 637, 10)), 30),
}
cams = {}
for k, (loc, lens) in CAMS.items():
    bpy.ops.object.camera_add(location=loc)
    c = bpy.context.object
    c.data.lens = lens
    con = c.constraints.new("TRACK_TO")
    con.target = tgt
    cams[k] = c

COMBOS = os.environ.get("COMBOS", "")  # "Main r g b/Accent r g b;..."
combos = [None]
if COMBOS:
    combos = []
    for c in COMBOS.split(";"):
        m, a = c.split("/")
        combos.append(([int(x) for x in m.split()], [int(x) for x in a.split()]))


def recolor(n, combo):
    for slot, rgb in (("Main", combo[0]), ("Accent", combo[1])):
        m = bpy.data.materials.get(f"{n}_{slot}")
        if m:
            lin = tuple((c / 255) ** 2.2 for c in rgb)
            m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*lin, 1)


for n, ci in [(n, ci) for n in NAMES for ci in range(len(combos))]:
    suffix = "" if combos[ci] is None else f"_c{ci}"
    if combos[ci] is not None:
        recolor(n, combos[ci])
    for c in all_saddles:
        bpy.data.collections[c].hide_render = (c != n)
    for v in VIEWS:
        scn.camera = cams[v]
        if v == "wide":
            tgt.location = Vector((X0, 631.2, 5.3))
        else:
            tgt.location = tgt_loc
        scn.render.filepath = os.path.abspath(os.path.join(OUT, f"{n}{suffix}_{v}.png"))
        bpy.ops.render.render(write_still=True)
print("done")
