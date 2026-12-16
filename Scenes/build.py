"""Builds Lyt's desktop-vinyl scenes in Blender and renders the layers the app puts together.

Run: Blender -b --factory-startup -P mac/Scenes/build.py -- <scene> <framing> <out dir> [samples] [width]
Writes background.jpg (the room; the sleeve front is plain white so the cover can be multiplied onto it),
highlight.png (the record's reflections alone, screen-blended over the spinning record), arm.png (the tonearm,
drawn over the record), and scene.json (where the sleeve and record land in the picture).
Everything here is our own: simple modelled furniture, procedural materials, our own art on the wall.
"""
import bpy, sys, json, math, os
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SCENE = argv[0] if len(argv) > 0 else "afternoon"
FRAMING = argv[1] if len(argv) > 1 else "mid"
OUT = argv[2] if len(argv) > 2 else "/tmp/scene"
SAMPLES = int(argv[3]) if len(argv) > 3 else 256
WIDTH = int(argv[4]) if len(argv) > 4 else 2560
JSON_ONLY = "--json-only" in argv  # just say where things land; no renders
CLEAR_ONLY = "--clear" in argv  # only background-clear.png: the deck and sleeves over a see-through desk
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene

# ---------- materials ----------
def node(mat, kind):
    return next(n for n in mat.node_tree.nodes if n.type == kind)

def principled(name, color, rough=0.5, metal=0.0, spec=0.5):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = node(m, "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m

def wood(name, dark, light, scale=6.0, rough=0.45):
    m = principled(name, dark, rough)
    nt = m.node_tree; b = node(m, "BSDF_PRINCIPLED")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (0.25, 6, 6)
    noise = nt.nodes.new("ShaderNodeTexNoise"); noise.inputs["Scale"].default_value = 1.2; noise.inputs["Detail"].default_value = 6
    noise.inputs["Distortion"].default_value = 0.3
    wave = nt.nodes.new("ShaderNodeTexWave"); wave.wave_type = "BANDS"; wave.bands_direction = "Y"
    wave.inputs["Scale"].default_value = scale; wave.inputs["Distortion"].default_value = 1.6; wave.inputs["Detail"].default_value = 4
    wave.inputs["Detail Scale"].default_value = 2.5
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*dark, 1); ramp.color_ramp.elements[1].color = (*light, 1)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], noise.inputs["Vector"])
    nt.links.new(noise.outputs["Color"], wave.inputs["Vector"])
    nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], b.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.08
    nt.links.new(wave.outputs["Fac"], bump.inputs["Height"]); nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m

def plaster(name, color):
    m = principled(name, color, 0.9)
    nt = m.node_tree; b = node(m, "BSDF_PRINCIPLED")
    noise = nt.nodes.new("ShaderNodeTexNoise"); noise.inputs["Scale"].default_value = 60; noise.inputs["Detail"].default_value = 10
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.05
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"]); nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m

# the picture in the frame: Lyt's own (tools/frame-art.py), or any picture of yours with LYT_FRAME_ART=<path>
ART = os.environ.get("LYT_FRAME_ART") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "art", "frame-lyt.png")

def art(name, plane_aspect=0.28 / 0.38):
    """The picture in the frame (`ART`, cropped to fill) if it's there, else soft colour fields."""
    if os.path.exists(ART):
        m = principled(name, (1, 1, 1), 0.55)
        nt = m.node_tree; b = node(m, "BSDF_PRINCIPLED")
        img = bpy.data.images.load(ART)
        w, h = img.size; ia = w / h
        tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img; tex.extension = "EXTEND"
        tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping")
        # fill the plane: crop whichever side of the picture is too long, keeping the middle
        sx, sy = (plane_aspect / ia, 1.0) if ia > plane_aspect else (1.0, ia / plane_aspect)
        mp.inputs["Scale"].default_value = (sx, sy, 1)
        mp.inputs["Location"].default_value = ((1 - sx) / 2, (1 - sy) / 2, 0)
        nt.links.new(tc.outputs["UV"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], tex.inputs["Vector"])
        nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
        return m
    # our own picture: soft overlapping colour fields
    m = principled(name, (0.8, 0.5, 0.3), 0.8)
    nt = m.node_tree; b = node(m, "BSDF_PRINCIPLED")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    grad = nt.nodes.new("ShaderNodeTexGradient"); grad.gradient_type = "SPHERICAL"
    mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Location"].default_value = (-0.35, -0.6, 0); mp.inputs["Scale"].default_value = (1.4, 1.1, 1)
    ramp = nt.nodes.new("ShaderNodeValToRGB"); r = ramp.color_ramp
    r.elements[0].position = 0.0; r.elements[0].color = (0.93, 0.86, 0.74, 1)
    r.elements[1].position = 0.75; r.elements[1].color = (0.80, 0.33, 0.16, 1)
    e = r.elements.new(0.45); e.color = (0.95, 0.66, 0.32, 1)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], grad.inputs["Vector"])
    nt.links.new(grad.outputs["Fac"], ramp.inputs["Fac"]); nt.links.new(ramp.outputs["Color"], b.inputs["Base Color"])
    return m

M = {
    "wall": plaster("Wall", (0.78, 0.74, 0.68)),
    "floor": wood("Floor", (0.18, 0.10, 0.05), (0.30, 0.18, 0.09), 3),
    "desk": wood("Desk", (0.36, 0.21, 0.10), (0.55, 0.36, 0.19), 18, 0.35),
    "walnut": wood("Walnut", (0.09, 0.045, 0.022), (0.19, 0.10, 0.05), 24, 0.3),
    "alu": principled("Aluminium", (0.80, 0.80, 0.82), 0.28, 1.0),
    "chrome": principled("Chrome", (0.9, 0.9, 0.92), 0.12, 1.0),
    "rubber": principled("Rubber", (0.03, 0.03, 0.03), 0.7),
    "vinyl": principled("Vinyl", (0.012, 0.012, 0.014), 0.16),
    "paper": principled("Sleeve", (1, 1, 1), 0.75),
    "frame": principled("Frame", (0.05, 0.045, 0.04), 0.5),
    "mat": principled("Mat", (0.92, 0.9, 0.86), 0.9),
    "art": art("Art"),
    "brass": principled("Brass", (0.75, 0.55, 0.28), 0.35, 1.0),
    "shade": principled("Shade", (0.92, 0.88, 0.8), 0.8),
}

def box(name, size, loc, mat, rot=(0, 0, 0), bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object; o.name = name; o.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        mod = o.modifiers.new("Bevel", "BEVEL"); mod.width = bevel; mod.segments = 3
    o.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return o

def cyl(name, r, depth, loc, mat, rot=(0, 0, 0), verts=96, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    o = bpy.context.object; o.name = name; o.data.materials.append(mat)
    if bevel:
        mod = o.modifiers.new("Bevel", "BEVEL"); mod.width = bevel; mod.segments = 2; mod.limit_method = "ANGLE"
    bpy.ops.object.shade_smooth(); o.data.shade_auto_smooth(angle=0.6) if hasattr(o.data, "shade_auto_smooth") else None
    return o

# ---------- the room ----------
DESK_TOP = 0.75
box("Wall", (6, 0.1, 4), (0, 0.65, 2), M["wall"])
box("Floor", (6, 4, 0.1), (0, -1.0, -0.05), M["floor"])
box("DeskTop", (2.2, 0.85, 0.04), (0, 0.17, DESK_TOP - 0.02), M["desk"], bevel=0.004)
for x in (-1.0, 1.0):
    box("DeskLeg", (0.05, 0.05, DESK_TOP - 0.04), (x, 0.0, (DESK_TOP - 0.04) / 2), M["desk"])

# turntable
PL = Vector((0.12, 0.26, DESK_TOP))
plinth = box("Plinth", (0.46, 0.36, 0.08), PL + Vector((0, 0, 0.04 + 0.012)), M["walnut"], bevel=0.006)
for dx in (-0.2, 0.2):
    for dy in (-0.15, 0.15):
        cyl("Foot", 0.02, 0.012, PL + Vector((dx, dy, 0.006)), M["rubber"], verts=32)
TOP = DESK_TOP + 0.012 + 0.08
PLATTER = PL + Vector((-0.06, 0, 0))
cyl("Platter", 0.152, 0.02, PLATTER + Vector((0, 0, TOP - DESK_TOP + 0.01)), M["alu"], bevel=0.002)
REC_R = 0.1524
REC_Z = TOP + 0.02 + 0.0015
record = cyl("Record", REC_R, 0.002, (PLATTER.x, PLATTER.y, REC_Z - 0.001), M["vinyl"], verts=192)
cyl("Spindle", 0.0035, 0.02, (PLATTER.x, PLATTER.y, REC_Z + 0.006), M["chrome"], verts=24)

# tonearm: a base at the back right, the arm reaching across to the record's outer grooves
arm_parts = []
ab = PL + Vector((0.165, 0.10, 0))
arm_parts.append(cyl("ArmBase", 0.028, 0.03, (ab.x, ab.y, TOP + 0.015), M["alu"], verts=48, bevel=0.002))
arm_parts.append(cyl("ArmPillar", 0.009, 0.05, (ab.x, ab.y, TOP + 0.045), M["chrome"], verts=32))
pivot = Vector((ab.x, ab.y, TOP + 0.062))
tip = Vector((PLATTER.x + REC_R * 0.62, PLATTER.y - REC_R * 0.5, REC_Z + 0.012))
d = tip - pivot; L = d.length
mid = pivot + d / 2
rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_euler()
arm_parts.append(cyl("ArmTube", 0.0045, L, mid, M["chrome"], rot=rot, verts=24))
back = pivot - d.normalized() * 0.05
arm_parts.append(cyl("Counterweight", 0.016, 0.03, back, M["chrome"], rot=rot, verts=48, bevel=0.002))
head = box("Headshell", (0.018, 0.032, 0.006), tip + Vector((0, 0, -0.003)), M["frame"],
           rot=(0, 0, math.atan2(d.y, d.x) + math.pi / 2), bevel=0.001)
arm_parts.append(head)
rest = cyl("ArmRest", 0.004, 0.035, PL + Vector((0.2, -0.06, TOP - DESK_TOP + 0.0175 + DESK_TOP - DESK_TOP)), M["chrome"], verts=16)
rest.location.z = TOP + 0.0175; arm_parts.append(rest)

# the sleeve on a little ledge, leaning on the wall
SLEEVE = 0.314
ledge = box("Ledge", (0.42, 0.06, 0.02), (-0.5, 0.56, DESK_TOP + 0.01), M["walnut"], bevel=0.003)
tilt = math.radians(9)
sl_center = Vector((-0.5, 0.585 - math.sin(tilt) * SLEEVE / 2, DESK_TOP + 0.02 + math.cos(tilt) * SLEEVE / 2))
sleeve = box("Sleeve", (SLEEVE, 0.004, SLEEVE), sl_center, M["paper"], rot=(-tilt, 0, 0))
lip = box("LedgeLip", (0.42, 0.008, 0.02), (-0.5, 0.535, DESK_TOP + 0.03), M["walnut"])

# a framed picture of ours on the wall, and a lamp
box("Frame", (0.44, 0.03, 0.56), (0.62, 0.585, 1.42), M["frame"], bevel=0.003)
box("Mat", (0.38, 0.005, 0.5), (0.62, 0.568, 1.42), M["mat"])
bpy.ops.mesh.primitive_plane_add(size=1, location=(0.62, 0.565, 1.42), rotation=(math.radians(90), 0, 0))
pic = bpy.context.object; pic.scale = (0.28, 0.38, 1); pic.data.materials.append(M["art"])
lamp_base = cyl("LampBase", 0.07, 0.02, (0.82, 0.38, DESK_TOP + 0.01), M["brass"], verts=64, bevel=0.003)
cyl("LampStem", 0.007, 0.42, (0.82, 0.38, DESK_TOP + 0.23), M["brass"], verts=24)
bpy.ops.mesh.primitive_cone_add(vertices=96, radius1=0.15, radius2=0.08, depth=0.17, location=(0.82, 0.38, DESK_TOP + 0.48), end_fill_type="NOTHING")
shade = bpy.context.object; shade.name = "LampShade"; shade.data.materials.append(M["shade"])
shade.modifiers.new("Solid", "SOLIDIFY").thickness = 0.003
bulb = None
# a few books under the lamp
for i, (c, h) in enumerate([((0.35, 0.12, 0.10), 0.035), ((0.12, 0.2, 0.3), 0.03), ((0.75, 0.62, 0.45), 0.028)]):
    box(f"Book{i}", (0.24, 0.17, h), (0.82, 0.12, DESK_TOP + sum(x[1] for x in [((0,0,0),0.035),((0,0,0),0.03),((0,0,0),0.028)][:i]) + h / 2),
        principled(f"Cover{i}", c, 0.6), rot=(0, 0, math.radians(8 - i * 7)), bevel=0.002)

# Late Night: a stack of earlier sleeves on the desk (their covers are put on live: the newest on top)
stack = []
if SCENE == "late-night":
    for i, (dx, dy, rz) in enumerate([(0.0, 0.0, 4), (0.012, -0.008, -5), (-0.006, 0.01, 11)]):
        o = box(f"Stack{i}", (SLEEVE, SLEEVE, 0.004), (-0.36 + dx, 0.24 + dy, DESK_TOP + 0.002 + i * 0.0042), M["paper"],
                rot=(0, 0, math.radians(rz)))
        stack.append(o)

# ---------- light ----------
world = bpy.data.worlds.new("World"); sc.world = world; world.use_nodes = True
bg = node(world, "BACKGROUND")
if SCENE == "afternoon":
    bg.inputs["Color"].default_value = (0.55, 0.62, 0.75, 1); bg.inputs["Strength"].default_value = 0.35
    sun = bpy.data.lights.new("Sun", "SUN"); sun.energy = 4.5; sun.color = (1.0, 0.86, 0.68); sun.angle = math.radians(1.5)
    so = bpy.data.objects.new("Sun", sun); sc.collection.objects.link(so)
    so.rotation_euler = (math.radians(58), 0, math.radians(-62))
    # blinds: slats between the sun and the room (off camera, to the left)
    for i in range(26):
        z = 0.55 + i * 0.075
        box(f"Slat{i}", (0.02, 1.6, 0.04), (-2.1, -0.4, z), M["frame"], rot=(0, math.radians(18), 0))
    fill = bpy.data.lights.new("Fill", "AREA"); fill.energy = 60; fill.size = 2.5; fill.color = (0.85, 0.9, 1.0)
    fo = bpy.data.objects.new("Fill", fill); sc.collection.objects.link(fo); fo.location = (0.3, -2.2, 1.6)
    fo.rotation_euler = (math.radians(75), 0, 0)
elif SCENE == "late-night":
    bg.inputs["Color"].default_value = (0.05, 0.07, 0.12, 1); bg.inputs["Strength"].default_value = 0.12
    # the lamp: a warm bulb in the shade, the shade glowing a little
    bulb = bpy.data.lights.new("Bulb", "POINT"); bulb.energy = 32; bulb.color = (1.0, 0.68, 0.38); bulb.shadow_soft_size = 0.03
    bo = bpy.data.objects.new("Bulb", bulb); sc.collection.objects.link(bo); bo.location = (0.82, 0.38, DESK_TOP + 0.45)
    b = node(M["shade"], "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value = (1.0, 0.72, 0.45, 1); b.inputs["Emission Strength"].default_value = 1.2
    # moonlight from the window, cool and faint
    moon = bpy.data.lights.new("Moon", "AREA"); moon.energy = 12; moon.size = 1.5; moon.color = (0.55, 0.65, 1.0)
    mo = bpy.data.objects.new("Moon", moon); sc.collection.objects.link(mo); mo.location = (-1.8, -0.6, 1.8)
    mo.rotation_euler = (Vector((0, 0.3, 0.9)) - mo.location).to_track_quat("-Z", "Y").to_euler()
elif SCENE == "deck":
    bg.inputs["Color"].default_value = (0.55, 0.62, 0.75, 1); bg.inputs["Strength"].default_value = 0.4
    sun = bpy.data.lights.new("Sun", "SUN"); sun.energy = 3.5; sun.color = (1.0, 0.86, 0.68); sun.angle = math.radians(2)
    so = bpy.data.objects.new("Sun", sun); sc.collection.objects.link(so)
    so.rotation_euler = (math.radians(55), 0, math.radians(-62))
    for i in range(26):
        box(f"Slat{i}", (0.02, 1.6, 0.04), (-2.1, -0.4, 0.55 + i * 0.075), M["frame"], rot=(0, math.radians(18), 0))
else:
    raise SystemExit(f"unknown scene {SCENE}")

# ---------- camera ----------
FRAMES = {
    "wide": ((0.05, -1.75, 1.42), (0.05, 0.4, 1.08), 32),
    "mid": ((-0.1, -0.98, 1.27), (-0.12, 0.4, 0.98), 35),
    "close": ((-0.04, -0.66, 1.15), (-0.05, 0.4, 0.9), 35),
}
if SCENE == "deck":  # one view: low and close on the deck
    FRAMES = {"mid": ((0.5, -0.4, 1.03), (0.11, 0.27, 0.87), 42)}
loc, look, lens = FRAMES[FRAMING]
cam = bpy.data.cameras.new("Cam"); cam.lens = lens; cam.sensor_fit = "HORIZONTAL"; cam.sensor_width = 36
cam.dof.use_dof = True; cam.dof.aperture_fstop = 5.6
co = bpy.data.objects.new("Cam", cam); sc.collection.objects.link(co); sc.camera = co
co.location = loc
co.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
cam.dof.focus_distance = (Vector((PLATTER.x, PLATTER.y, REC_Z)) - Vector(loc)).length

# ---------- render ----------
sc.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
try:
    prefs.compute_device_type = "METAL"; prefs.get_devices()
    for dev in prefs.devices: dev.use = True
    sc.cycles.device = "GPU"
except Exception as e:
    print("GPU unavailable:", e)
sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True
sc.render.resolution_x = WIDTH; sc.render.resolution_y = WIDTH * 10 // 16; sc.render.resolution_percentage = 100
sc.view_settings.view_transform = "AgX"; sc.view_settings.look = "AgX - Medium High Contrast" if "AgX - Medium High Contrast" in [i.identifier for i in bpy.types.ColorManagedViewSettings.bl_rna.properties["look"].enum_items] else "None"

def render(path, fmt, transparent=False):
    sc.render.film_transparent = transparent
    sc.render.image_settings.file_format = fmt
    if fmt == "JPEG": sc.render.image_settings.quality = 90
    else: sc.render.image_settings.color_mode = "RGBA"
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)

def only(keep):
    """Everything but `keep` becomes a holdout (still casting shadows and reflections)."""
    for o in sc.objects:
        if o.type == "MESH": o.is_holdout = o not in keep

if CLEAR_ONLY:
    # keep the furniture that sits on the desk; the desk only catches shadows; the room goes
    keep = ("Plinth", "Foot", "Platter", "Record", "Spindle", "Arm", "Counterweight", "Headshell", "Sleeve", "Ledge", "Stack")
    for o in sc.objects:
        if o.type != "MESH": continue
        if o.name.startswith("DeskTop"): o.is_shadow_catcher = True
        elif o.name.startswith("Slat"): o.visible_camera = False; o.visible_shadow = False
        elif not o.name.startswith(keep): o.visible_camera = False
    render(os.path.join(OUT, "background-clear.png"), "PNG", True)
    raise SystemExit(0)
if not JSON_ONLY:
    render(os.path.join(OUT, "background.jpg"), "JPEG")
    sc.cycles.samples = max(32, SAMPLES // 2)
    only([record]); render(os.path.join(OUT, "highlight.png"), "PNG", True)
    only(arm_parts); render(os.path.join(OUT, "arm.png"), "PNG", True)
    only([o for o in sc.objects if o.type == "MESH"])
bpy.context.view_layer.update()

# ---------- where things land (0…1, from the top left) ----------
def px(p):
    v = world_to_camera_view(sc, co, Vector(p)); return [round(v.x, 5), round(1 - v.y, 5)]
mw = sleeve.matrix_world
h = SLEEVE / 2
front = -0.002 - 0.0001  # the sleeve's front face (towards the camera)
sleeve_quad = [px(mw @ Vector((-h, front, h))), px(mw @ Vector((h, front, h))), px(mw @ Vector((h, front, -h))), px(mw @ Vector((-h, front, -h)))]
def inside(q): return all(-0.2 < x < 1.2 and -0.2 < y < 1.2 for x, y in q)
if not inside(sleeve_quad): sleeve_quad = None
# the lamp shade's centre and how far its glow reaches (0…1 of the picture's height), when it's in view
sc_ = shade.matrix_world.translation
lc = px(sc_); edge = px(sc_ + Vector((0.15, 0, 0)))
lamp_spot = {"center": lc, "radius": round(abs(edge[0] - lc[0]) * sc.render.resolution_x / sc.render.resolution_y * 2.2, 5)} \
    if -0.35 < lc[0] < 1.35 and -0.35 < lc[1] < 1.35 else None
# a patch of wall above the deck where lyrics can be painted (in the wall's plane, just in front of it)
wy = 0.6 - 0.002
wall_quad = [px((-0.62, wy, 1.42)), px((0.36, wy, 1.42)), px((0.36, wy, 1.06)), px((-0.62, wy, 1.06))]
if not inside(wall_quad): wall_quad = None
stack_quads = []
for o in stack:  # each sleeve's top face, from the far left corner; bottom of the pile first
    m = o.matrix_world; t = 0.002 + 0.0001
    stack_quads.append([px(m @ Vector((-h, h, t))), px(m @ Vector((h, h, t))), px(m @ Vector((h, -h, t))), px(m @ Vector((-h, -h, t)))])
c = Vector((PLATTER.x, PLATTER.y, REC_Z))
record_quad = [px(c + Vector((-REC_R, REC_R, 0))), px(c + Vector((REC_R, REC_R, 0))), px(c + Vector((REC_R, -REC_R, 0))), px(c + Vector((-REC_R, -REC_R, 0)))]
json.dump({"scene": SCENE, "framing": FRAMING, "size": [sc.render.resolution_x, sc.render.resolution_y],
           "sleeve": sleeve_quad, "record": record_quad, "stack": stack_quads, "labelRatio": 0.33,
           "lamp": lamp_spot, "wall": wall_quad}, open(os.path.join(OUT, "scene.json"), "w"), indent=1)
print("WROTE", OUT)
