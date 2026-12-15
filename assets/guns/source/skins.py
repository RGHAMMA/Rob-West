"""
Skin tiers: what each material class looks like.
  Tier 1 "Standard"      - the craftable gun: blued steel, case colours, brass, walnut, hard rubber
  Tier 2 "Nickel & Ivory" - nickel plating, polished brass, rosewood, ivory grips
  Tier 3 "Gilded"         - black-blue steel with gold scroll engraving, gold, ebony burl, pearl grips
Built from Blender procedural nodes (object space, inches), then baked to one image per gun per tier.
"""
import bpy

BAKING = True

TIERS = {1: "Standard", 2: "Nickel & Ivory", 3: "Gilded"}


class NB:
    def __init__(self, mat):
        mat.use_nodes = True
        self.nt = mat.node_tree
        self.nt.nodes.clear()
        self.out = self.n("ShaderNodeOutputMaterial")
        self.bsdf = self.n("ShaderNodeBsdfPrincipled")
        self.link(self.bsdf, "BSDF", self.out, "Surface")
        self.coord = self.n("ShaderNodeTexCoord")

    def n(self, kind, **props):
        node = self.nt.nodes.new(kind)
        for k, v in props.items():
            if k.startswith("in_"):
                node.inputs[k[3:].replace("_", " ")].default_value = v
            else:
                setattr(node, k, v)
        return node

    def link(self, a, out, b, inp):
        self.nt.links.new(a.outputs[out], b.inputs[inp])

    def obj(self):
        return self.coord.outputs["Object"]

    def ramp(self, fac_socket, stops):
        r = self.n("ShaderNodeValToRGB")
        els = r.color_ramp.elements
        while len(els) > 1:
            els.remove(els[-1])
        els[0].position, els[0].color = stops[0][0], (*stops[0][1], 1)
        for p, c in stops[1:]:
            e = els.new(p)
            e.color = (*c, 1)
        self.nt.links.new(fac_socket, r.inputs["Fac"])
        return r

    def noise(self, scale, detail=6, rough=0.6, vec=None, dims="3D"):
        t = self.n("ShaderNodeTexNoise", in_Scale=scale, in_Detail=detail, in_Roughness=rough)
        self.nt.links.new(vec or self.obj(), t.inputs["Vector"])
        return t

    def mix(self, fac, a, b):
        m = self.n("ShaderNodeMix", data_type="RGBA")
        self.nt.links.new(fac, m.inputs[0])
        if isinstance(a, tuple):
            m.inputs[6].default_value = (*a, 1)
        else:
            self.nt.links.new(a, m.inputs[6])
        if isinstance(b, tuple):
            m.inputs[7].default_value = (*b, 1)
        else:
            self.nt.links.new(b, m.inputs[7])
        return m.outputs[2]

    def base(self, socket, metallic, rough):
        self.nt.links.new(socket, self.bsdf.inputs["Base Color"])
        # baking reads the diffuse colour, which metal hides: bake as non-metal
        self.bsdf.inputs["Metallic"].default_value = 0.0 if BAKING else metallic
        self.bsdf.inputs["Roughness"].default_value = rough


def worn_metal(nb, dark, light, scale=4.0, wear=0.35):
    n = nb.noise(scale, 8, 0.65)
    r = nb.ramp(n.outputs["Fac"], [(0.0, dark), (1.0 - wear * 0.6, dark), (1.0, light)])
    return r.outputs["Color"]


def engraving(nb, ground, line, scale=2.2):
    """Gold scrollwork: twisted ring bands, thin lines."""
    w1 = nb.n("ShaderNodeTexWave", wave_type="RINGS", rings_direction="SPHERICAL", in_Scale=scale,
              in_Distortion=9.0, in_Detail=3.0, in_Detail_Scale=1.5)
    nb.nt.links.new(nb.obj(), w1.inputs["Vector"])
    w2 = nb.n("ShaderNodeTexWave", wave_type="RINGS", rings_direction="SPHERICAL", in_Scale=scale * 1.7,
              in_Distortion=12.0, in_Detail=2.0, in_Detail_Scale=2.0)
    nb.nt.links.new(nb.obj(), w2.inputs["Vector"])
    r1 = nb.ramp(w1.outputs["Fac"], [(0.0, (0, 0, 0)), (0.88, (0, 0, 0)), (0.91, (1, 1, 1)), (0.94, (0, 0, 0))])
    r2 = nb.ramp(w2.outputs["Fac"], [(0.0, (0, 0, 0)), (0.9, (0, 0, 0)), (0.925, (1, 1, 1)), (0.95, (0, 0, 0))])
    mx = nb.n("ShaderNodeMix", data_type="RGBA", blend_type="LIGHTEN")
    mx.inputs[0].default_value = 1.0
    nb.nt.links.new(r1.outputs["Color"], mx.inputs[6])
    nb.nt.links.new(r2.outputs["Color"], mx.inputs[7])
    return nb.mix(mx.outputs[2], ground, line)


def wood(nb, dark, light, scale=1.2, burl=False):
    # grain runs along the gun (Y)
    mapping = nb.n("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1.0, 0.12, 1.0) if not burl else (1, 1, 1)
    nb.nt.links.new(nb.obj(), mapping.inputs["Vector"])
    w = nb.n("ShaderNodeTexWave", wave_type="BANDS", bands_direction="Z" if not burl else "X",
             in_Scale=scale * (3.0 if burl else 1.0), in_Distortion=(6 if not burl else 18), in_Detail=6.0,
             in_Detail_Scale=1.2)
    nb.nt.links.new(mapping.outputs["Vector"], w.inputs["Vector"])
    r = nb.ramp(w.outputs["Fac"], [(0.0, dark), (0.5, light), (1.0, dark)])
    n = nb.noise(18, 4, 0.5)
    rr = nb.ramp(n.outputs["Fac"], [(0.0, (0.75, 0.75, 0.75)), (1.0, (1, 1, 1))])
    m = nb.n("ShaderNodeMix", data_type="RGBA", blend_type="MULTIPLY")
    m.inputs[0].default_value = 1.0
    nb.nt.links.new(r.outputs["Color"], m.inputs[6])
    nb.nt.links.new(rr.outputs["Color"], m.inputs[7])
    return m.outputs[2]


def checkered(nb, colour, light):
    out = []
    for rot in (0.785, -0.785):
        mp = nb.n("ShaderNodeMapping")
        mp.inputs["Rotation"].default_value = (rot, 0, 0)
        nb.nt.links.new(nb.obj(), mp.inputs["Vector"])
        w = nb.n("ShaderNodeTexWave", wave_type="BANDS", bands_direction="Y", in_Scale=7.0, in_Distortion=0.0,
                 wave_profile="SAW")
        nb.nt.links.new(mp.outputs["Vector"], w.inputs["Vector"])
        out.append(w.outputs["Fac"])
    m = nb.n("ShaderNodeMath", operation="MULTIPLY")
    nb.nt.links.new(out[0], m.inputs[0])
    nb.nt.links.new(out[1], m.inputs[1])
    r = nb.ramp(m.outputs[0], [(0.0, colour), (0.6, colour), (1.0, light)])
    return r.outputs["Color"]


def case_colours(nb):
    n = nb.noise(3.0, 10, 0.75)
    r = nb.ramp(n.outputs["Fac"], [(0.30, (0.06, 0.07, 0.16)), (0.40, (0.22, 0.14, 0.24)), (0.47, (0.42, 0.28, 0.12)),
                                   (0.52, (0.28, 0.30, 0.34)), (0.58, (0.10, 0.14, 0.30)), (0.70, (0.36, 0.36, 0.40))])
    return r.outputs["Color"]


def build(mat, cls, tier):
    nb = NB(mat)
    if cls == "dark":
        nb.base(nb.mix(nb.noise(5).outputs["Fac"], (0.01, 0.01, 0.01), (0.03, 0.03, 0.03)), 0.5, 0.6)
        return nb
    if tier == 1:
        if cls == "blued":
            nb.base(worn_metal(nb, (0.045, 0.05, 0.07), (0.22, 0.22, 0.24)), 1.0, 0.35)
        elif cls == "steel":
            nb.base(worn_metal(nb, (0.32, 0.32, 0.34), (0.5, 0.5, 0.52)), 1.0, 0.4)
        elif cls == "brass":
            nb.base(worn_metal(nb, (0.48, 0.33, 0.12), (0.72, 0.55, 0.25)), 1.0, 0.35)
        elif cls == "case":
            nb.base(case_colours(nb), 1.0, 0.3)
        elif cls == "wood":
            nb.base(wood(nb, (0.085, 0.04, 0.02), (0.19, 0.095, 0.045)), 0.0, 0.5)
        elif cls == "grip":
            nb.base(checkered(nb, (0.035, 0.032, 0.03), (0.1, 0.095, 0.09)), 0.0, 0.6)
    elif tier == 2:
        if cls in ("blued", "case", "steel"):
            nb.base(worn_metal(nb, (0.62, 0.62, 0.64), (0.78, 0.78, 0.8), 6, 0.25), 1.0, 0.18)
        elif cls == "brass":
            nb.base(worn_metal(nb, (0.78, 0.58, 0.22), (0.9, 0.75, 0.4), 6, 0.2), 1.0, 0.18)
        elif cls == "wood":
            nb.base(wood(nb, (0.14, 0.03, 0.02), (0.30, 0.09, 0.05), 1.8), 0.0, 0.35)
        elif cls == "grip":
            nb.base(wood(nb, (0.72, 0.66, 0.5), (0.88, 0.84, 0.7), 2.5), 0.0, 0.3)
    else:
        gold = (0.85, 0.62, 0.2)
        if cls == "blued":
            nb.base(engraving(nb, (0.02, 0.025, 0.06), gold), 1.0, 0.25)
        elif cls in ("case", "brass", "steel"):
            nb.base(engraving(nb, gold, (0.35, 0.22, 0.06), 2.6), 1.0, 0.22)
        elif cls == "wood":
            nb.base(wood(nb, (0.04, 0.022, 0.015), (0.16, 0.08, 0.035), 1.0, burl=True), 0.0, 0.3)
        elif cls == "grip":
            n = nb.noise(6, 8, 0.7)
            r = nb.ramp(n.outputs["Fac"], [(0.3, (0.62, 0.68, 0.80)), (0.45, (0.93, 0.91, 0.86)),
                                           (0.55, (0.70, 0.84, 0.80)), (0.7, (0.92, 0.78, 0.86))])
            nb.base(r.outputs["Color"], 0.0, 0.15)
    return nb
