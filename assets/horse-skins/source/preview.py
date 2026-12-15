"""Render each painted skin on the store horse in Blender.  python3 preview.py OUTDIR"""
import os, sys
import bpy
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import load
OUT = sys.argv[-1]
ROUGH = {"Common": 0.55, "Mustang": 0.65, "QuarterHorse": 0.3, "Appaloosa": 0.6}
for key, rough in ROUGH.items():
    h, _, _ = load.load_horse()
    m = bpy.data.materials.new(f"Horse_{key}")
    nt = m.node_tree
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(os.path.join(OUT, f"horse_{key}.png"))
    b = nt.nodes["Principled BSDF"]
    nt.links.new(t.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = rough
    h.data.materials.clear(); h.data.materials.append(m)
    for p in h.data.polygons: p.material_index = 0
    cams = load.stage(target=(0, 0.4, 3.3), cams=(("side", (-15, 0.4, 4.6)), ("quarter", (-9, 10, 6.5)), ("back", (8, -10, 7))), lens=42, res=(900, 700))
    for name, cam in cams:
        load.render(cam, os.path.join(OUT, f"view_{key}_{name}.png"))
    if key == "Common":
        t.image.pack()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, f"horse_{key}.blend"), compress=True)
