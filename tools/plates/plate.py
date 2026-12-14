"""Outils communs : décors d'appareils vus de dessus, aux coordonnées de la grille (points, y vers le haut)."""
import bpy, bmesh, math, random, sys
from mathutils import Vector

def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return a

def setup(w, h, scale, samples, out):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        sc.cycles.device = "GPU"
    except Exception as e:
        print("GPU indisponible :", e)
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 10
    sc.cycles.transparent_max_bounces = 16
    sc.cycles.film_transparent_glass = False
    sc.render.film_transparent = True
    sc.render.resolution_x = int(round(w * scale))
    sc.render.resolution_y = int(round(h * scale))
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.filepath = out
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"

    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = max(w, h)
    co = bpy.data.objects.new("cam", cam)
    co.location = (w / 2, h / 2, 2000)
    cam.clip_end = 6000
    sc.collection.objects.link(co)
    sc.camera = co

    world = bpy.data.worlds.new("w")
    sc.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.55, 0.57, 0.62, 1)
    bg.inputs["Strength"].default_value = 0.45

    # Lumière principale en haut à gauche, comme dans le reste de l'app.
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 2.2
    sun.angle = math.radians(18)
    sun.color = (1.0, 0.95, 0.88)
    so = bpy.data.objects.new("sun", sun)
    so.rotation_euler = (math.radians(-38), math.radians(-34), 0)
    sc.collection.objects.link(so)
    # Grande boîte à lumière : donne le dégradé des reflets sur les surfaces brillantes.
    softbox((w * 0.12, h * 1.15, 520), (w * 0.75, h * 0.45), 0.9, (w / 2, h / 2, 0), (1.0, 0.97, 0.93))
    softbox((w * 1.15, h * 0.15, 420), (w * 0.3, h * 0.8), 0.35, (w / 2, h / 2, 0), (0.78, 0.86, 1.0))
    return sc

def softbox(loc, size, strength, target, color):
    l = bpy.data.lights.new("area", "AREA")
    l.shape = "RECTANGLE"
    l.size, l.size_y = size
    d = (Vector(loc) - Vector(target)).length
    l.energy = strength * d * d * 3.2
    l.color = color
    o = bpy.data.objects.new("area", l)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(o)
    return o

def render():
    bpy.ops.render.render(write_still=True)

# ---------------------------------------------------------------- matières

def mat(name, color, rough=0.4, metal=0.0, transmission=0.0, ior=1.45, coat=0.0, emit=None, emit_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*lin(color), 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Transmission Weight"].default_value = transmission
    b.inputs["IOR"].default_value = ior
    b.inputs["Coat Weight"].default_value = coat
    if emit:
        b.inputs["Emission Color"].default_value = (*lin(emit), 1)
        b.inputs["Emission Strength"].default_value = emit_strength
    return m

def lin(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)

def add_bump(m, kind="noise", scale=1.0, strength=0.2, distance=1.0, stretch=(1, 1, 1)):
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeNewGeometry")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = tuple(scale * s for s in stretch)
    nt.links.new(tc.outputs["Position"], mp.inputs["Vector"])
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = 1.0
    n.inputs["Detail"].default_value = 3
    nt.links.new(mp.outputs["Vector"], n.inputs["Vector"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = distance
    nt.links.new(n.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m

def add_mottle(m, colors, scale=0.02, distortion=2.0, detail=4):
    """Marbrure (bakélite) : mélange de teintes par un bruit déformé."""
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale, scale * 1.6, scale)
    nt.links.new(geo.outputs["Position"], mp.inputs["Vector"])
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = 1.0
    n.inputs["Detail"].default_value = detail
    n.inputs["Distortion"].default_value = distortion
    nt.links.new(mp.outputs["Vector"], n.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.38, (*lin(colors[0]), 1)
    els[1].position, els[1].color = 0.66, (*lin(colors[-1]), 1)
    if len(colors) == 3:
        e = els.new(0.52)
        e.color = (*lin(colors[1]), 1)
    nt.links.new(n.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], b.inputs["Base Color"])
    return m

# ---------------------------------------------------------------- volumes

def link(o):
    bpy.context.scene.collection.objects.link(o)
    return o

def outline(x, y, w, h, r, seg=10):
    r = max(0.01, min(r, w / 2 - 0.001, h / 2 - 0.001))
    pts = []
    for cx, cy, a0 in ((x + w - r, y + h - r, 0), (x + r, y + h - r, 90), (x + r, y + r, 180), (x + w - r, y + r, 270)):
        for i in range(seg + 1):
            a = math.radians(a0 + 90 * i / seg)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts

def prism(pts, z0, z1, m, bevel=0.0, seg=3, name="p"):
    bm = bmesh.new()
    vs = [bm.verts.new((px, py, z0)) for px, py in pts]
    f = bm.faces.new(vs)
    ex = bmesh.ops.extrude_face_region(bm, geom=[f])
    for v in [g for g in ex["geom"] if isinstance(g, bmesh.types.BMVert)]:
        v.co.z = z1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    me.materials.append(m)
    link(o)
    finish(o, bevel, seg)
    return o

def finish(o, bevel, seg=3):
    for p in o.data.polygons:
        p.use_smooth = True
    if bevel > 0:
        md = o.modifiers.new("bev", "BEVEL")
        md.width = bevel
        md.segments = seg
        md.limit_method = "ANGLE"
        md.angle_limit = math.radians(40)
        md.harden_normals = False
    else:
        o.data.set_sharp_from_angle(angle=math.radians(40))

def box(x, y, w, h, z0, z1, m, r=0.0, bevel=0.0, name="b"):
    return prism(outline(x, y, w, h, r), z0, z1, m, bevel, name=name)

def cyl(cx, cy, r, z0, z1, m, bevel=0.0, seg=64, name="c"):
    pts = [(cx + r * math.cos(2 * math.pi * i / seg), cy + r * math.sin(2 * math.pi * i / seg)) for i in range(seg)]
    return prism(pts, z0, z1, m, bevel, name=name)

def cut(target, x, y, w, h, z0, z1, r=0.0, m=None, shape="box"):
    """Creuse `target` (poche ou trou)."""
    cutter = (cyl(x, y, w, z0, z1, m or target.data.materials[0]) if shape == "cyl"
              else box(x, y, w, h, z0, z1, m or target.data.materials[0], r=r))
    md = target.modifiers.new("cut", "BOOLEAN")
    md.operation = "DIFFERENCE"
    md.solver = "EXACT"
    md.object = cutter
    cutter.hide_render = True
    cutter.hide_viewport = True
    # Le biseau doit s'appliquer après la découpe.
    for name in [mm.name for mm in target.modifiers if mm.type == "BEVEL"]:
        idx = target.modifiers.find(name)
        target.modifiers.move(idx, len(target.modifiers) - 1)
    return cutter

def tube(points, radius, m, closed=False, name="t"):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = 4
    sp = cu.splines.new("POLY")
    sp.points.add(len(points) - 1)
    for i, p in enumerate(points):
        sp.points[i].co = (*p, 1)
    sp.use_cyclic_u = closed
    cu.materials.append(m)
    return link(bpy.data.objects.new(name, cu))

def screw(x, y, z, r, m, angle=0.5):
    head = cyl(x, y, r, z, z + r * 0.55, m, bevel=r * 0.3)
    dark = mat("slot", (0.08, 0.08, 0.08), 0.6)
    c, s = math.cos(angle), math.sin(angle)
    for a, b in ((c, s), (-s, c)):
        L, W = r * 0.62, r * 0.13
        pts = [(x + a * L - b * W, y + b * L + a * W), (x - a * L - b * W, y - b * L + a * W),
               (x - a * L + b * W, y - b * L - a * W), (x + a * L + b * W, y + b * L - a * W)]
        prism(pts, z + r * 0.5, z + r * 0.58, dark)
    return head

def gear(cx, cy, r, teeth, z0, z1, m, hole=0.25):
    pts = []
    for i in range(teeth * 4):
        a = 2 * math.pi * i / (teeth * 4)
        rr = r if i % 4 in (0, 1) else r * 0.86
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    prism(pts, z0, z1, m, bevel=0.5)
    cyl(cx, cy, r * hole, z0, z1 + 2, mat("axle", (0.75, 0.75, 0.78), 0.25, metal=1), bevel=0.6)
    for k in range(5):
        a = 2 * math.pi * k / 5
        cyl(cx + r * 0.52 * math.cos(a), cy + r * 0.52 * math.sin(a), r * 0.14, z1 - 0.2, z1 + 0.15,
            mat("hole", (0.05, 0.05, 0.05), 0.7))

# ---------------------------------------------------------------- la palette de Platine : métal neutre, sans couleur
FINISHES = {   # (teinte, rugosité, métal)
    "satin":     ((0.13, 0.13, 0.14), 0.40, 0.7),    # noir
    "walnut":    ((0.34, 0.34, 0.36), 0.38, 0.9),    # graphite
    "aluminium": ((0.80, 0.81, 0.83), 0.36, 1.0),    # argent
    "ivory":     ((0.94, 0.94, 0.93), 0.30, 0.0),    # blanc
}

def shell(name):
    """Aluminium anodisé microbillé (ou laque blanche) : le grain reste très fin."""
    color, rough, metal = FINISHES[name]
    return add_bump(mat("coque_" + name, color, rough, metal=metal, coat=0.15), scale=1.4, strength=0.08)
