import json
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector

WORK, OUT = Path(sys.argv[-2]), Path(sys.argv[-1])
bpy.ops.wm.open_mainfile(filepath=str(WORK / "world.blend"))
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.samples = 64
sc.cycles.use_denoising = False
sc.cycles.max_bounces = 6
sc.cycles.transparent_max_bounces = 16
sc.render.resolution_x, sc.render.resolution_y = 480, 270
sc.view_settings.view_transform = "AgX"
lamp = bpy.data.lights.new("sun", "SUN")
lamp.energy = 16
lamp.color = (1, .8, .55)
sun = bpy.data.objects.new("sun", lamp)
sun.rotation_euler = Vector((.36, .74, -.52)).to_track_quat("-Z", "Y").to_euler()
sc.collection.objects.link(sun)
sc.world = bpy.data.worlds.new("w")
sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs[0].default_value = (.8, .95, 1.1, 1)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.angle = math.radians(82)
sc.collection.objects.link(cam)
sc.camera = cam
OUT.mkdir(parents=True, exist_ok=True)
ONLY = os.environ.get("ONLY", "").split(",") if os.environ.get("ONLY") else []


def shoot(name, eye, to, exposure):
    cam.location = eye
    cam.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    sc.view_settings.exposure = exposure
    sc.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


for part in json.loads((WORK / "layout.json").read_text()):
    if not part["group"].startswith("r") or (ONLY and part["group"] not in ONLY):
        continue
    x0, y0, x1, y1, h = part["room"]
    shoot(part["group"], (x0 + .8, y0 + .8, min(h - .8, 2.6)), (x1 - (x1 - x0) * .25, y1 - (y1 - y0) * .2, 1.6), 1.6)
if not ONLY:
    shoot("site", (30, -30, 30), (45, 25, 0), -.6)
    shoot("yard", (18, -18, 2), (30, 0, 3), -.4)
