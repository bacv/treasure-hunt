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
sc.cycles.samples = int(os.environ.get("SPP", 24))
sc.cycles.use_denoising = False
sc.cycles.max_bounces = 5
sc.cycles.transparent_max_bounces = 16
sc.render.resolution_x, sc.render.resolution_y = 640, 360
sc.view_settings.view_transform = "AgX"
lamp = bpy.data.lights.new("sun", "SUN")
lamp.energy = 12
lamp.color = (1, .8, .55)
sun = bpy.data.objects.new("sun", lamp)
sun.rotation_euler = Vector((.36, .74, -.52)).to_track_quat("-Z", "Y").to_euler()
sc.collection.objects.link(sun)
sc.world = bpy.data.worlds.new("w")
sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs[0].default_value = (.8, .95, 1.1, 1)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.angle = math.radians(84)
sc.collection.objects.link(cam)
sc.camera = cam
VIEWS = {
    "sheet_in": ((-28, 16, 2.6), (6, 34, 3), 2.0),
    "sheet_gantry": ((-20, 29, 7.7), (10, 26, 4.5), 1.8),
    "sheet_east": ((2, 17, 3.5), (14, 30, 1.5), 2.2),
    "sheet_west": ((-13, 33, 3.0), (-28, 38, 3.5), 2.4),
    "sheet_roof": ((-28, 16, 16), (2, 33, 11), -.6),
    "sheet_roof_e": ((2, 16, 14.5), (14, 34, 11.5), -.4),
    "kiln_in": ((55, -8, 3.2), (72, 4, 2), 2.0),
    "kiln_roof": ((52, -18, 15), (70, 1, 7), -.6),
    "site_high": ((-55, -55, 55), (25, 25, 0), -.8),
    "roofs_high": ((95, -20, 45), (48, 32, 3), -.8),
    "furnace_roof": ((-24, -20, 20), (2, 2, 9), -.6),
    "south": ((28, -24, 7), (8, -8, 6), -.3),
    "alley": ((-24, 12.2, 1.7), (10, 12.4, 3), 1.2),
    "passage": ((45, -9, 6), (55, 3, 2), 0),
}
only = os.environ.get("ONLY", "").split(",") if os.environ.get("ONLY") else list(VIEWS)
OUT.mkdir(parents=True, exist_ok=True)
for name in only:
    eye, to, exposure = VIEWS[name]
    cam.location = eye
    cam.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    sc.view_settings.exposure = exposure
    sc.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)
