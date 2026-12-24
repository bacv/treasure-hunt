import math
import sys
import time
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

WORK, SIZE, SPP = Path(sys.argv[-3]), int(sys.argv[-2]), int(sys.argv[-1])
SUN_DIR = Vector((0.36, 0.74, -0.52)).normalized()
LO, DIM = Vector((-26, -34, 0)), (68, 48, 10)
FINE = 4

bpy.ops.wm.open_mainfile(filepath=str(WORK / "world.blend"))
sc = bpy.context.scene
sc.render.engine = "CYCLES"
cy = sc.cycles
cy.device = "CPU"
cy.use_denoising = False
cy.max_bounces = 8
cy.diffuse_bounces = 6
cy.transparent_max_bounces = 24
cy.sample_clamp_indirect = 6
cy.use_adaptive_sampling = False
sc.render.threads_mode = "AUTO"

lamp = bpy.data.lights.new("sun", "SUN")
lamp.energy = math.pi
lamp.angle = math.radians(0.55)
sun = bpy.data.objects.new("sun", lamp)
sun.rotation_euler = SUN_DIR.to_track_quat("-Z", "Y").to_euler()
sc.collection.objects.link(sun)

world = bpy.data.worlds.new("w")
sc.world = world
world.use_nodes = True
nt = world.node_tree
bg = nt.nodes["Background"]
geo = nt.nodes.new("ShaderNodeNewGeometry")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
rampn = nt.nodes.new("ShaderNodeValToRGB")
nt.links.new(geo.outputs["Incoming"], sep.inputs[0])
neg = nt.nodes.new("ShaderNodeMath")
neg.operation = "MULTIPLY"
neg.inputs[1].default_value = -1
nt.links.new(sep.outputs[2], neg.inputs[0])
nt.links.new(neg.outputs[0], rampn.inputs[0])
nt.links.new(rampn.outputs[0], bg.inputs[0])
e = rampn.color_ramp.elements
e[0].position, e[0].color = 0.0, (1.0, 0.93, 0.80, 1)
e[1].position, e[1].color = 0.6, (0.52, 0.68, 0.95, 1)
cy.sample_map_resolution = 256


def portal(c, w, h, rot):
    li = bpy.data.lights.new("p", "AREA")
    li.shape, li.size, li.size_y = "RECTANGLE", w, h
    li.cycles.is_portal = True
    ob = bpy.data.objects.new("p", li)
    ob.location, ob.rotation_euler = c, rot
    sc.collection.objects.link(ob)


portal((0, -10.6, 4.4), 44, 6.8, (math.pi / 2, 0, 0))
portal((0, 10.6, 6.8), 44, 2.4, (-math.pi / 2, 0, 0))
portal((13.75, 1.25, 9.7), 6, 8, (0, 0, 0))
portal((22.8, 0, 3.5), 7, 15, (0, math.pi / 2, 0))
portal((-22.8, 0, 6), 3.6, 15, (0, -math.pi / 2, 0))


def light(sun_on, sky_on):
    lamp.energy = math.pi if sun_on else 0
    sun.hide_render = not sun_on
    bg.inputs[1].default_value = 1.0 if sky_on else 0.0


def target(ob, w, h):
    im = bpy.data.images.new("bake", w, h, alpha=True, float_buffer=True)
    im.colorspace_settings.name = "Non-Color"
    for s in ob.material_slots:
        t = s.material.node_tree
        n = t.nodes.new("ShaderNodeTexImage")
        n.name = "BAKE"
        n.image = im
        for q in t.nodes:
            q.select = False
        n.select = True
        t.nodes.active = n
    return im


def untarget(ob, im):
    for s in ob.material_slots:
        t = s.material.node_tree
        t.nodes.remove(t.nodes["BAKE"])
    bpy.data.images.remove(im)


def bake(ob, kind, w, h, spp, margin, **kw):
    im = target(ob, w, h)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    cy.samples = spp
    sc.render.bake.margin = margin
    sc.render.bake.use_clear = True
    t0 = time.time()
    bpy.ops.object.bake(type=kind, use_clear=True, margin=margin, **kw)
    a = np.empty(w * h * 4, "f")
    im.pixels.foreach_get(a)
    untarget(ob, im)
    print(f"BAKE {ob.name} {kind} {kw.get('pass_filter', '')} {w}x{h} spp {spp}: {time.time() - t0:.1f}s", flush=True)
    return a.reshape(h, w, 4)


def lightmaps():
    for name in ("floor", "shell", "props", "outside"):
        ob = bpy.data.objects[name]
        ob.data.uv_layers.active = ob.data.uv_layers["Lightmap"]
        s = SIZE
        q = s * (2 if name in ("floor", "shell") else 1)
        t = s // 2 if name == "floor" else s
        u = q * t // s
        light(True, False)
        d = bake(ob, "DIFFUSE", q, u, max(16, SPP // 4), 0, pass_filter={"DIRECT"})
        i = bake(ob, "DIFFUSE", s, t, SPP, 0, pass_filter={"INDIRECT"})
        light(False, True)
        k = bake(ob, "DIFFUSE", s, t, SPP, 0, pass_filter={"DIRECT", "INDIRECT"})
        n = bake(ob, "NORMAL", s, t, 1, 0, normal_space="OBJECT")
        p = bake(ob, "POSITION", s, t, 1, 0)
        np.savez(WORK / f"lm_{name}.npz", sun=d[..., :3].astype("f2"), bounce=i[..., :3].astype("f2"), sky=k[..., :3].astype("f2"),
                 normal=n[..., :3].astype("f2"), pos=p[..., :3].astype("f4"), mask=p[..., 3] > 0.5)


def probes():
    nx, ny, nz = DIM
    s = 0.012
    v, f = [], []
    cube = [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]
    for z in range(nz):
        for y in range(ny):
            for x in range(nx):
                c = LO + Vector((x + .5, y + .5, z + .5))
                for d in cube:
                    n = Vector(d)
                    a = n.orthogonal().normalized() * s
                    b = n.cross(a)
                    i = len(v)
                    q = c + n * s
                    v += [tuple(q - a - b), tuple(q + a - b), tuple(q + a + b), tuple(q - a + b)]
                    f.append((i, i + 1, i + 2, i + 3))
    me = bpy.data.meshes.new("probes")
    me.from_pydata(v, [], f)
    W = 512
    uv = me.uv_layers.new(name="UVMap")
    k = np.arange(len(f))
    px, py = k % W, k // W
    q = np.stack([np.stack([px, py], 1), np.stack([px + 1, py], 1), np.stack([px + 1, py + 1], 1), np.stack([px, py + 1], 1)], 1) / W
    uv.data.foreach_set("uv", q.astype("f").ravel())
    m = bpy.data.materials.new("probe")
    m.use_nodes = True
    m.node_tree.nodes.clear()
    o = m.node_tree.nodes.new("ShaderNodeOutputMaterial")
    b = m.node_tree.nodes.new("ShaderNodeBsdfDiffuse")
    b.inputs[0].default_value = (1, 1, 1, 1)
    m.node_tree.links.new(b.outputs[0], o.inputs[0])
    me.materials.append(m)
    ob = bpy.data.objects.new("probes", me)
    sc.collection.objects.link(ob)
    ob.visible_diffuse = ob.visible_shadow = ob.visible_transmission = False
    out = {}
    light(True, False)
    out["bounce"] = bake(ob, "DIFFUSE", W, W, SPP * 2, 0, pass_filter={"INDIRECT"})
    light(False, True)
    out["sky"] = bake(ob, "DIFFUSE", W, W, SPP * 2, 0, pass_filter={"DIRECT", "INDIRECT"})
    np.savez(WORK / "probes.npz", **{n: a[..., :3].reshape(-1, 3)[:len(f)].reshape(nz, ny, nx, 6, 3) for n, a in out.items()})
    bpy.data.objects.remove(ob)


def volume():
    def tree(names):
        v, t, tr = [], [], []
        for n in names:
            me = bpy.data.objects[n].data
            me.calc_loop_triangles()
            o = len(v)
            v += [tuple(q.co) for q in me.vertices]
            t += [tuple(o + i for i in q.vertices) for q in me.loop_triangles]
            for q in me.loop_triangles:
                mt = me.materials[q.material_index].name
                if mt == "panes":
                    uv = me.uv_layers["UVMap"].data
                    u, w = (sum(uv[i].uv[a] for i in q.loops) / 3 for a in (0, 1))
                    tr.append(PANE[int(w * 4) % 4, int(u * 4) % 4])
                else:
                    tr.append({"leaves": .45, "ivy": .5}.get(mt, .85))
        return BVHTree.FromPolygons(v, t, all_triangles=True), tr

    im = next(m for m in bpy.data.materials if m.name == "panes").node_tree.nodes["Image Texture"].image
    a = np.array(im.pixels[:], "f").reshape(im.size[1], im.size[0], 4)
    c = im.size[0] // 4
    global PANE
    PANE = np.array([[float((1 - a[j * c:(j + 1) * c, i * c:(i + 1) * c, 3]).mean()) for i in range(4)] for j in range(4)])
    print("pane transmission", PANE.round(2).tolist())
    solid, _ = tree(("floor", "shell", "props", "outside"))
    thin, trans = tree(("glass", "foliage"))
    back = -SUN_DIR
    nx, ny, nz = (d * FINE for d in DIM)
    out = np.zeros((nz, ny, nx), "f")
    inside = np.zeros((DIM[2], DIM[1], DIM[0]), bool)
    rng = np.random.default_rng(3)
    t0 = time.time()
    SUB = 3
    J = rng.random((nz * ny * nx, SUB, 3))
    n = 0
    for z in range(nz):
        for y in range(ny):
            for x in range(nx):
                acc = 0.0
                for s in range(SUB):
                    j = J[n, s]
                    p = LO + Vector(((x + j[0]) / FINE, (y + j[1]) / FINE, (z + j[2]) / FINE))
                    if solid.ray_cast(p, back, 90)[0] is not None:
                        continue
                    t = 1.0
                    for _ in range(8):
                        h = thin.ray_cast(p, back, 90)
                        if h[0] is None:
                            break
                        t *= trans[h[2]]
                        p = h[0] + back * 0.004
                    acc += t
                out[z, y, x] = acc / SUB
                n += 1
    dirs = [Vector(d) for d in ((1, .1, .05), (-1, .1, .05), (.1, 1, .05), (.1, -1, .05), (.05, .1, 1), (.05, .1, -1))]
    for z in range(DIM[2]):
        for y in range(DIM[1]):
            for x in range(DIM[0]):
                p = LO + Vector((x + .5, y + .5, z + .5))
                hits = 0
                for d in dirs:
                    h = solid.ray_cast(p, d, 60)
                    if h[0] is not None and h[1].dot(d) > 0:
                        hits += 1
                inside[z, y, x] = hits >= 3
    print(f"VOLUME {nx}x{ny}x{nz} x{SUB} rays: {time.time() - t0:.1f}s, probes inside solids {int(inside.sum())}")
    np.savez(WORK / "volume.npz", sun=out, solid=inside)


t = time.time()
volume()
probes()
lightmaps()
print(f"TOTAL {time.time() - t:.0f}s")
