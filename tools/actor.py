import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent.parent
bpy.ops.wm.read_factory_settings(use_empty=True)
COAT, PANTS, BOOT, SKIN, PACK, HAIR, LAMP = (.23, .25, .16), (.13, .12, .11), (.07, .05, .04), (.50, .33, .24), (.34, .19, .08), (.06, .045, .035), (1, .92, .7)


def between(secs):
    out = []
    for i in range(len(secs) - 1):
        a, b, c, d = secs[max(i - 1, 0)], secs[i], secs[i + 1], secs[min(i + 2, len(secs) - 1)]
        out.append(b)
        out.append(tuple((9 * (q + r) - p - s) / 16 for p, q, r, s in zip(a, b, c, d)))
    return out + [secs[-1]]


def loft(secs, col, n=10, sharp=2.6):
    secs, n, sharp = between(secs) if len(secs) > 2 else secs, n + 6, min(sharp, 2.6) - .3 if sharp < 4 else sharp
    v, f, c = [], [], []
    for x, y, z, w, d in secs:
        for i in range(n):
            a = math.tau * i / n
            q = lambda t: math.copysign(abs(t) ** (2 / sharp), t)
            v.append((x + q(math.cos(a)) * w, y + q(math.sin(a)) * d, z))
    for s in range(len(secs) - 1):
        for i in range(n):
            j = (i + 1) % n
            f.append((s * n + i, s * n + j, s * n + n + j, s * n + n + i))
    f.append(tuple(reversed(range(n))))
    f.append(tuple(range((len(secs) - 1) * n, len(secs) * n)))
    return v, f, [col] * len(f)


def join(*parts):
    v, f, c = [], [], []
    for pv, pf, pc in parts:
        o = len(v)
        v += pv
        f += [tuple(i + o for i in q) for q in pf]
        c += pc
    return v, f, c


def part(name, origin, geo, parent=None):
    v, f, c = geo
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    a = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        p.use_smooth = True
        for i in p.loop_indices:
            a.data[i].color = (*c[p.index], 1)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = origin
    if parent:
        ob.parent = parent
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(50))
    return ob


pelvis = part("Pelvis", (0, 0, .94), join(loft([(0, 0, -.10, .15, .11), (0, 0, .02, .175, .125), (0, 0, .10, .16, .115)], PANTS), loft([(0, 0, .05, .172, .128), (0, 0, .10, .172, .128)], BOOT)))
torso = part("Torso", (0, 0, .08), join(
    loft([(0, 0, -.16, .205, .150), (0, 0, 0, .175, .130), (0, .01, .20, .200, .140), (0, .01, .36, .215, .135), (0, .01, .45, .15, .105), (0, .01, .49, .075, .075)], COAT, 12),
    loft([(0, .01, .43, .115, .10), (0, .015, .50, .105, .10), (0, .02, .54, .09, .085)], COAT),
    loft([(0, .01, -.30, .225, .175), (0, 0, -.18, .205, .155), (0, 0, -.04, .180, .134)], COAT, 12),
    loft([(0, -.005, .445, .100, .098), (0, -.01, .475, .112, .108), (0, -.005, .505, .096, .094)], (.42, .13, .07), 10),
    loft([(0, 0, -.045, .186, .140), (0, 0, .005, .184, .139)], BOOT, 12),
    loft([(0, .20, .02, .15, .085), (0, .215, .12, .165, .10), (0, .21, .34, .155, .09), (0, .19, .42, .11, .06)], PACK, 10, 4),
    loft([(0, .20, .43, .17, .055), (0, .20, .52, .17, .055)], (.16, .17, .12), 8),
    loft([(-.12, -.135, .06, .022, .012), (-.13, -.14, .34, .022, .012), (-.12, -.06, .45, .022, .02)], BOOT, 6),
    loft([(.12, -.135, .06, .022, .012), (.13, -.14, .34, .022, .012), (.12, -.06, .45, .022, .02)], BOOT, 6)), pelvis)
part("Head", (0, .01, .50), join(
    loft([(0, 0, -.03, .055, .058), (0, 0, .05, .055, .06)], SKIN, 8),
    loft([(0, -.012, .035, .045, .055), (0, -.012, .08, .068, .082), (0, 0, .16, .078, .096), (0, .005, .21, .076, .094)], SKIN, 10),
    loft([(0, .012, .155, .084, .100), (0, .01, .22, .084, .102), (0, .01, .265, .066, .082), (0, .01, .285, .03, .04)], (.17, .10, .07), 10),
    loft([(0, .045, .08, .070, .062), (0, .03, .17, .082, .085)], HAIR, 10),
    loft([(0, -.102, .185, .026, .02), (0, -.102, .222, .026, .02)], LAMP, 8),
    loft([(0, -.095, .10, .012, .018), (0, -.09, .135, .009, .010)], SKIN, 6)), torso)
for s, n in ((-1, "R"), (1, "L")):
    ua = part("UpperArm" + n, (s * .225, .01, .41), loft([(0, 0, .035, .045, .05), (s * .01, 0, -.02, .062, .065), (s * .01, 0, -.16, .052, .056), (0, 0, -.29, .045, .048)], COAT, 9), torso)
    part("ForeArm" + n, (0, 0, -.28), join(loft([(0, 0, .03, .044, .046), (0, 0, -.10, .046, .048), (0, 0, -.22, .038, .040)], COAT, 9), loft([(0, 0, -.21, .026, .03), (0, -.005, -.27, .026, .042), (0, -.012, -.33, .020, .036), (0, -.015, -.38, .012, .022)], (.10, .08, .06), 8)), ua)
    th = part("Thigh" + n, (s * .09, 0, -.05), loft([(0, 0, .03, .078, .09), (0, 0, -.12, .082, .092), (0, 0, -.30, .063, .07), (0, 0, -.43, .056, .062)], PANTS, 10), pelvis)
    part("Shin" + n, (0, 0, -.42), join(loft([(0, 0, .03, .056, .062), (0, .012, -.10, .058, .066), (0, .006, -.24, .046, .05)], PANTS, 10), loft([(0, .005, -.19, .058, .062), (0, 0, -.33, .054, .062), (0, 0, -.38, .052, .07)], BOOT, 10), loft([(0, -.055, -.468, .054, .135), (0, -.055, -.43, .054, .135), (0, -.03, -.375, .047, .09)], BOOT, 10)), th)
bpy.ops.export_scene.gltf(filepath=str(ROOT / "game/world/actor.glb"), export_format="GLB", export_materials="PLACEHOLDER", export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True)
