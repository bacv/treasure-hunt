import math
import random
from collections import defaultdict

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

TILE = {
    "floor": 4.0, "concrete": 3.0, "cement": 4.0, "brick": 2.0, "plaster": 3.2, "ceiling": 3.6,
    "rust": 1.6, "teal": 2.2, "yellow": 1.6, "blue": 1.8, "steel": 1.8, "dark": 1.6,
    "corrugated": 2.0, "wood": 1.4, "crate": 0.9, "board": 1.8, "bark": 1.6,
    "ground": 3.0, "gravel": 2.2, "dirt": 3.0, "moss": 1.2, "tiles": 1.8, "checker": 2.4, "paint": 2.0, "timber": 1.0, "parquet": 1.6, "sand": 1.5, "burlap": .5, "glass": .5,
}


TINT_SCALE = 2.0


class Part:
    def __init__(self):
        self.v, self.f, self.uv, self.m, self.c = [], [], [], [], []


class Kit:
    def __init__(self, seed):
        self.parts = defaultdict(Part)
        self.r = random.Random(seed)
        self.mute = False
        self.leafy = random.Random(seed + 9)

    def face(self, group, pts, uvs, mat, tint=1.0):
        if self.mute:
            return
        p = self.parts[group]
        i = len(p.v)
        p.v.extend(tuple(q) for q in pts)
        p.f.append(tuple(range(i, i + len(pts))))
        p.uv.extend(uvs)
        p.m.append(mat)
        t = tint if isinstance(tint, tuple) else (tint,) * 3
        p.c.extend([t] * len(pts))

    def box(self, group, at, size, mat, rot=(0, 0, 0), faces=None, tint=None, skip="", parent=None, tile=None):
        faces = faces or {}
        tint = self.r.uniform(0.82, 1.08) if tint is None else tint
        m = Matrix.Translation(at) @ Euler(rot).to_matrix().to_4x4()
        if parent is not None:
            m = parent @ m
        x, y, z = (s / 2 for s in size)
        sides = {
            "x+": [(x, -y, -z), (x, y, -z), (x, y, z), (x, -y, z)],
            "x-": [(-x, y, -z), (-x, -y, -z), (-x, -y, z), (-x, y, z)],
            "y+": [(x, y, -z), (-x, y, -z), (-x, y, z), (x, y, z)],
            "y-": [(-x, -y, -z), (x, -y, -z), (x, -y, z), (-x, -y, z)],
            "z+": [(-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)],
            "z-": [(-x, y, -z), (x, y, -z), (x, -y, -z), (-x, -y, -z)],
        }
        ou, ov = self.r.random(), self.r.random()
        for k, pts in sides.items():
            if k in skip.split():
                continue
            mt = faces.get(k, mat)
            t = tile or TILE.get(mt, 2.0)
            a, b = {"x": (1, 2), "y": (0, 2), "z": (0, 1)}[k[0]]
            if k[0] == "z" and size[1] > size[0]:
                a, b = 1, 0
            if k[0] != "z" and size[2] > 2.5 * max(size[0], size[1]) and mt in ("wood", "board", "crate"):
                a, b = 2, a
            uvs = [(q[a] / t + ou, q[b] / t + ov) for q in pts]
            self.face(group, [m @ Vector(q) for q in pts], uvs, mt, tint)

    def lathe(self, group, at, prof, mat, seg=12, rot=(0, 0, 0), tint=None, cap=(True, True), arc=math.tau, parent=None):
        tint = self.r.uniform(0.85, 1.05) if tint is None else tint
        m = Matrix.Translation(at) @ Euler(rot).to_matrix().to_4x4()
        if parent is not None:
            m = parent @ m
        t = TILE.get(mat, 2.0)
        rmax = max(r for r, _ in prof)
        reps = max(1, round(math.tau * rmax / t))
        off = self.r.random()
        ln = 0
        for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
            d = math.hypot(r1 - r0, z1 - z0)
            for i in range(seg):
                a0, a1 = arc * i / seg, arc * (i + 1) / seg
                p = [(r0 * math.cos(a0), r0 * math.sin(a0), z0), (r0 * math.cos(a1), r0 * math.sin(a1), z0),
                     (r1 * math.cos(a1), r1 * math.sin(a1), z1), (r1 * math.cos(a0), r1 * math.sin(a0), z1)]
                u0, u1 = reps * i / seg + off, reps * (i + 1) / seg + off
                uv = [(u0, ln / t), (u1, ln / t), (u1, (ln + d) / t), (u0, (ln + d) / t)]
                if r0 < 1e-4:
                    p, uv = p[1:], uv[1:]
                elif r1 < 1e-4:
                    p, uv = p[:3], uv[:3]
                self.face(group, [m @ Vector(q) for q in p], uv, mat, tint)
            ln += d
        for on, (r, z), flip in ((cap[0], prof[0], True), (cap[1], prof[-1], False)):
            if on and r > 1e-4:
                ring = [(r * math.cos(arc * i / seg), r * math.sin(arc * i / seg), z) for i in range(seg)]
                if flip:
                    ring.reverse()
                self.face(group, [m @ Vector(q) for q in ring], [(q[0] / t, q[1] / t) for q in ring], mat, tint)

    def tube(self, group, a, b, r, mat, seg=8, tint=None, cap=(True, True)):
        a, b = Vector(a), Vector(b)
        d = b - a
        q = d.to_track_quat("Z", "Y").to_euler()
        self.lathe(group, a, [(r, 0), (r, d.length)], mat, seg, tuple(q), tint, cap)

    def path(self, group, pts, r, mat, seg=8, tint=1.0):
        for a, b in zip(pts, pts[1:]):
            self.tube(group, a, b, r, mat, seg, tint)

    def bar(self, group, a, b, w, h, mat, tint=None):
        a, b = Vector(a), Vector(b)
        d = b - a
        m = Matrix.Translation((a + b) / 2) @ d.to_track_quat("X", "Z").to_matrix().to_4x4()
        self.box(group, (0, 0, 0), (d.length, w, h), mat, parent=m, tint=tint)

    def card(self, group, at, w, h, mat, yaw=0.0, pitch=0.0, roll=0.0, base=True, uv=(0, 0, 1, 1), tint=None):
        if mat == "ivy":
            for q in range(4):
                r = self.leafy
                side, up = r.uniform(-.42, .42) * w, r.uniform(-.12, .22)
                self.card(group, (at[0] + side * math.cos(yaw), at[1] + side * math.sin(yaw), at[2] + up), r.uniform(.6, 1.0), r.uniform(.6, 1.0), "leaves", yaw + r.uniform(-.5, .5), r.uniform(-.5, .5), base=False, tint=r.uniform(.6, .95))
        tint = self.r.uniform(0.75, 1.1) if tint is None else tint
        m = Matrix.Translation(at) @ Euler((pitch, roll, yaw)).to_matrix().to_4x4()
        z0 = 0 if base else -h / 2
        p = [(-w / 2, 0, z0), (w / 2, 0, z0), (w / 2, 0, z0 + h), (-w / 2, 0, z0 + h)]
        u0, v0, u1, v1 = uv
        self.face(group, [m @ Vector(q) for q in p], [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], mat, tint)

    def frond(self, group, at, way, w, h, spin, mat, tint=1.0, hang=False):
        way = Vector(way).normalized()
        side = way.cross(Vector((0, 0, 1)) if abs(way.z) < .95 else Vector((1, 0, 0))).normalized()
        side = Matrix.Rotation(spin, 3, way) @ side * (w / 2)
        at, end = Vector(at), Vector(at) + way * h
        v0, v1 = (1, 0) if hang else (0, 1)
        self.face(group, [at - side, at + side, end + side, end - side], [(0, v0), (1, v0), (1, v1), (0, v1)], mat, tint)

    def flat_card(self, group, at, w, h, mat, yaw=0.0, uv=(0, 0, 1, 1), tint=1.0):
        self.card(group, at, w, h, mat, yaw, -math.pi / 2, base=False, uv=uv, tint=tint)

    def build(self, materials):
        out = {}
        for name, p in self.parts.items():
            me = bpy.data.meshes.new(name)
            me.from_pydata(p.v, [], p.f)
            names = sorted(set(p.m))
            for n in names:
                me.materials.append(materials[n])
            idx = {n: i for i, n in enumerate(names)}
            me.polygons.foreach_set("material_index", [idx[n] for n in p.m])
            uv = me.uv_layers.new(name="UVMap")
            uv.data.foreach_set("uv", np.array(p.uv, "f").ravel())
            col = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
            c = np.ones((len(p.c), 4), "f")
            c[:, :3] = np.clip(np.array(p.c, "f") / TINT_SCALE, 0, 1)
            col.data.foreach_set("color", c.ravel())
            me.validate()
            me.update()
            ob = bpy.data.objects.new(name, me)
            bpy.context.scene.collection.objects.link(ob)
            out[name] = ob
        return out


CUT = {"leaves", "spray", "strands", "ivy", "grass", "fern", "drips", "litter", "decals", "marks", "murals"}


def make_materials(texdir):
    mats = {}
    for f in sorted(texdir.glob("*.png")):
        n = f.stem
        if n == "bluenoise":
            continue
        m = bpy.data.materials.new(n)
        m.use_nodes = True
        t = m.node_tree
        t.nodes.clear()
        out = t.nodes.new("ShaderNodeOutputMaterial")
        img = t.nodes.new("ShaderNodeTexImage")
        img.image = bpy.data.images.load(str(f))
        uv = t.nodes.new("ShaderNodeUVMap")
        uv.uv_map = "UVMap"
        t.links.new(uv.outputs[0], img.inputs[0])
        col = t.nodes.new("ShaderNodeVertexColor")
        col.layer_name = "Col"
        mul = t.nodes.new("ShaderNodeVectorMath")
        mul.operation = "MULTIPLY"
        t.links.new(img.outputs[0], mul.inputs[0])
        full = t.nodes.new("ShaderNodeVectorMath")
        full.operation = "SCALE"
        full.inputs["Scale"].default_value = TINT_SCALE
        t.links.new(col.outputs[0], full.inputs[0])
        t.links.new(full.outputs[0], mul.inputs[1])
        dif = t.nodes.new("ShaderNodeBsdfDiffuse")
        t.links.new(mul.outputs[0], dif.inputs[0])
        last = dif
        if n == "glass":
            see = t.nodes.new("ShaderNodeBsdfTransparent")
            t.links.new(mul.outputs[0], see.inputs[0])
            half = t.nodes.new("ShaderNodeMixShader")
            half.inputs[0].default_value = .7
            t.links.new(dif.outputs[0], half.inputs[1])
            t.links.new(see.outputs[0], half.inputs[2])
            last = half
        if n in CUT or n == "panes":
            tr = t.nodes.new("ShaderNodeBsdfTranslucent")
            t.links.new(mul.outputs[0], tr.inputs[0])
            add = t.nodes.new("ShaderNodeMixShader")
            add.inputs[0].default_value = 0.55 if n in ("leaves", "spray", "strands", "ivy", "grass", "fern", "panes") else 0.0
            t.links.new(dif.outputs[0], add.inputs[1])
            t.links.new(tr.outputs[0], add.inputs[2])
            clear = t.nodes.new("ShaderNodeBsdfTransparent")
            mx = t.nodes.new("ShaderNodeMixShader")
            t.links.new(img.outputs[1], mx.inputs[0])
            t.links.new(clear.outputs[0], mx.inputs[1])
            t.links.new(add.outputs[0], mx.inputs[2])
            last = mx
        t.links.new(last.outputs[0], out.inputs[0])
        mats[n] = m
    return mats
