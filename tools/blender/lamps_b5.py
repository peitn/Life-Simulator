# B5 (18. 12. 2026): Life Simulator light fixtures – Blender models for the four catalog lamps.
#
# Run in Blender 4.x (headless):
#   exec(this file); build_all()  -> builds every lamp in its own collection and returns {name: info}
#   export_lamp(name, path)        -> GLB of one lamp (objects of that lamp only)
# Geometry is authored in Godot coordinates (x, y up, z; front = +Z, origin = floor centre of the footprint)
# and converted by gpt() (Godot (x, y, z) -> Blender (x, -z, y)); export uses export_yup=True, so the GLB is
# back in Godot coordinates.
#
# Conventions shared with door_leaf/window_* (openings_b4b.py):
#   * one solid mesh "<name>" (casts shadows) and one mesh "<name>_glow" with the parts that light up
#     (bulb glass, fabric shade, opal diffuser). Godot gives every glow surface its own emissive material per
#     lamp instance and turns off its shadow (the shade is translucent, the light sits inside it);
#   * an empty "LightSocket" at the light centre: LotFurnisher puts the OmniLight3D there;
#   * no collider – lamps are decor, the footprint and collisions come from LotGrid (as for all catalog items);
#   * material name prefixes drive AssetLibrary detail: fabric_ (weave normal map), wood_, enamel_ (clearcoat),
#     metal_/glass_/plastic_/stone_/acrylic_ stay plain PBR.
# Heights match buy_catalog.gd exactly (bare 1.50, table 0.55, floor 1.60, LED 1.80 m), footprints stay inside
# 0.5 x 0.5 m. Colours are linear (glTF baseColorFactor); shade colours are the catalog hex values linearised.
import bpy, bmesh, math

LAMPS = ("lamp_bare_bulb", "lamp_table", "lamp_floor", "lamp_led_cool")
CATALOG_H = {"lamp_bare_bulb": 1.5, "lamp_table": 0.55, "lamp_floor": 1.6, "lamp_led_cool": 1.8}
SOCKETS = {}
CREATED = {}
_CUR = None


def srgb_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hexlin(h):
    h = h.lstrip("#")
    return tuple(srgb_lin(int(h[i:i + 2], 16) / 255.0) for i in (0, 2, 4))


def mat(name, col, rough, metal=0.0, alpha=1.0, transmission=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (col[0], col[1], col[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        try:
            m.blend_method = 'BLEND'
        except Exception:
            pass
    if transmission > 0.0:
        for key in ("Transmission Weight", "Transmission"):
            if key in b.inputs:
                b.inputs[key].default_value = transmission
                break
    return m


def gpt(x, y, z):
    return (x, -z, y)


def _register(o, glow):
    o["glow"] = 1 if glow else 0
    CREATED.setdefault(_CUR, []).append(o)
    return o


def lathe(name, profile, segs, m, glow=False, closed=False, smooth=True, cx=0.0, cz=0.0):
    """Revolve a (radius, y) profile around the vertical axis at (cx, cz). closed=True joins the last point
    back to the first (a solid ring with wall thickness). Points with radius 0 collapse into a pole."""
    bm = bmesh.new()
    rings = []
    for (r, y) in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new(gpt(cx, y, cz))])
            continue
        ring = []
        for j in range(segs):
            a = 2.0 * math.pi * j / segs
            ring.append(bm.verts.new(gpt(cx + r * math.cos(a), y, cz + r * math.sin(a))))
        rings.append(ring)
    pairs = list(zip(rings[:-1], rings[1:]))
    if closed:
        pairs.append((rings[-1], rings[0]))
    for ra, rb in pairs:
        if len(ra) == 1 and len(rb) == 1:
            continue
        for j in range(segs):
            j2 = (j + 1) % segs
            if len(ra) == 1:
                bm.faces.new((ra[0], rb[j], rb[j2]))
            elif len(rb) == 1:
                bm.faces.new((ra[j], ra[j2], rb[0]))
            else:
                bm.faces.new((ra[j], ra[j2], rb[j2], rb[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    me.materials.append(m)
    return _register(o, glow)


def gbox(name, gmin, gmax, m, bevel=0.002, segs=1, glow=False, yaw=0.0):
    cx = (gmin[0] + gmax[0]) / 2; cy = (gmin[1] + gmax[1]) / 2; cz = (gmin[2] + gmax[2]) / 2
    sx = gmax[0] - gmin[0]; sy = gmax[1] - gmin[1]; sz = gmax[2] - gmin[2]
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=gpt(cx, cy, cz))
    o = bpy.context.active_object
    o.name = name
    o.scale = (sx, sz, sy)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        md = o.modifiers.new("bev", "BEVEL")
        md.width = min(bevel, min(sx, sy, sz) * 0.45)
        md.segments = segs
        md.limit_method = 'ANGLE'
        bpy.ops.object.modifier_apply(modifier="bev")
    if yaw != 0.0:
        # rotation about Godot +Y around the box centre = rotation about Blender +Z
        o.rotation_euler = (0.0, 0.0, math.radians(yaw))
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    o.data.materials.append(m)
    return _register(o, glow)


def gcyl(name, p0, p1, r, m, verts=12, glow=False, caps=True):
    """Cylinder between two Godot points (used for poles, cords and spokes)."""
    a = gpt(*p0); b = gpt(*p1)
    d = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    L = math.sqrt(d[0] ** 2 + d[1] ** 2 + d[2] ** 2)
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=L,
                                        end_fill_type='NGON' if caps else 'NOTHING',
                                        location=((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2))
    o = bpy.context.active_object
    o.name = name
    import mathutils
    o.rotation_euler = mathutils.Vector((0, 0, 1)).rotation_difference(mathutils.Vector(d).normalized()).to_euler()
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.materials.append(m)
    return _register(o, glow)


def torus(name, y, R, rr, m, major=24, minor=6, cx=0.0, cz=0.0):
    bpy.ops.mesh.primitive_torus_add(major_segments=major, minor_segments=minor, major_radius=R, minor_radius=rr,
                                     location=gpt(cx, y, cz))
    o = bpy.context.active_object
    o.name = name
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.materials.append(m)
    return _register(o, False)


def socket(name, y, cx=0.0, cz=0.0):
    e = bpy.data.objects.new("LightSocket", None)
    e.empty_display_type = 'SPHERE'
    e.empty_display_size = 0.02
    e.location = gpt(cx, y, cz)
    bpy.context.collection.objects.link(e)
    SOCKETS[name] = (cx, y, cz)
    CREATED.setdefault(name, []).append(e)
    return e


def cord(prefix, y0, r_base, m_cable, m_switch):
    """Power cord leaving the base towards the back-left corner (-X, -Z) along the floor, with an inline switch.
    It ends at the footprint corner (0.24, 0.24), so nothing leaves the 0.5 x 0.5 m catalog footprint."""
    r = 0.0032
    d = (-math.sqrt(0.5), -math.sqrt(0.5))
    def at(s, y):
        return (d[0] * s, y, d[1] * s)
    s0 = r_base * 0.92
    s1 = r_base + 0.02
    s_end = 0.335
    s_sw = (s1 + s_end) * 0.5
    gcyl(prefix + "Cord1", at(s0, y0), at(s1, r), r, m_cable, 8)
    gcyl(prefix + "Cord2", at(s1, r), at(s_sw - 0.026, r), r, m_cable, 8)
    c = at(s_sw, 0.0)
    gbox(prefix + "Switch", (c[0] - 0.015, 0.0, c[2] - 0.026), (c[0] + 0.015, 0.02, c[2] + 0.026), m_switch, 0.004, 2,
         yaw=45.0)
    gbox(prefix + "SwitchKey", (c[0] - 0.007, 0.019, c[2] - 0.011), (c[0] + 0.007, 0.025, c[2] + 0.011), m_switch,
         0.002, 1, yaw=45.0)
    gcyl(prefix + "Cord3", at(s_sw + 0.026, r), at(s_end, r), r, m_cable, 8)


# ------------------------------------------------------------------ shared materials
def materials():
    M = {}
    M["black"] = mat("metal_painted_black", (0.018, 0.018, 0.02), 0.42, 0.55)
    M["chrome"] = mat("metal_chrome", (0.8, 0.8, 0.8), 0.16, 1.0)
    M["steel"] = mat("metal_brushed_steel", (0.62, 0.62, 0.6), 0.32, 1.0)
    M["brass"] = mat("metal_brass_aged", (0.62, 0.42, 0.18), 0.34, 1.0)
    M["alu"] = mat("metal_aluminium_anodised", (0.7, 0.71, 0.72), 0.36, 1.0)
    M["powder"] = mat("metal_powder_white", hexlin("#d6d9dc"), 0.55, 0.0)
    M["bakelite"] = mat("plastic_bakelite_brown", (0.035, 0.018, 0.012), 0.33)
    M["cable"] = mat("plastic_cable_white", (0.75, 0.74, 0.7), 0.45)
    M["cable_black"] = mat("plastic_cable_black", (0.02, 0.02, 0.02), 0.5)
    M["switch"] = mat("plastic_switch_white", (0.8, 0.8, 0.78), 0.35)
    M["cap"] = mat("metal_e27_cap", (0.75, 0.72, 0.65), 0.3, 1.0)
    M["bulb_clear"] = mat("glass_bulb_clear", (0.98, 0.95, 0.88), 0.05, 0.0, 1.0, 0.0)
    M["bulb_frost"] = mat("glass_bulb_frosted", (0.96, 0.94, 0.9), 0.4)
    M["ceramic"] = mat("enamel_ceramic_sage", (0.24, 0.32, 0.22), 0.22)
    M["felt"] = mat("fabric_felt_pad", (0.03, 0.03, 0.03), 0.95)
    M["marble"] = mat("stone_marble_base", (0.62, 0.6, 0.56), 0.28)
    M["shade_table"] = mat("fabric_lampshade_table", hexlin("#d8c29a"), 0.9)
    M["shade_floor"] = mat("fabric_lampshade_floor", hexlin("#c9b48a"), 0.9)
    M["opal"] = mat("acrylic_opal_diffuser", (0.93, 0.94, 0.95), 0.3)
    M["rubber"] = mat("plastic_rubber_foot", (0.02, 0.02, 0.02), 0.8)
    return M


def a60(prefix, y0, scale, m, glow=True):
    """Standard A60 bulb (60 mm, ~105 mm with cap). y0 = bottom of the glass (top of the socket)."""
    s = scale
    prof = [(0.0135, 0.0), (0.0148, 0.010), (0.0195, 0.026), (0.0255, 0.042), (0.0293, 0.056), (0.030, 0.064),
            (0.0288, 0.074), (0.0245, 0.083), (0.016, 0.0895), (0.0, 0.092)]
    lathe(prefix + "Bulb", [(r * s, y0 + y * s) for (r, y) in [(0.0, 0.0)] + prof], 20, m, glow=glow)
    return y0 + 0.058 * s   # light centre (~filament)


# ------------------------------------------------------------------ the four lamps
def build_bare_bulb(M):
    """750 lm / 60 W bulb on a cheap chrome floor stand; the shade got lost, only its ring is left."""
    n = "lamp_bare_bulb"
    lathe(n + "Base", [(0.0, 0.0), (0.122, 0.0), (0.128, 0.004), (0.13, 0.014), (0.124, 0.024),
                       (0.06, 0.031), (0.022, 0.034), (0.0, 0.035)], 32, M["black"])
    lathe(n + "Foot", [(0.105, 0.0), (0.118, 0.0), (0.118, 0.003), (0.105, 0.003)], 32, M["rubber"], closed=True)
    gcyl(n + "Pole", (0, 0.03, 0), (0, 1.352, 0), 0.0105, M["chrome"], 14)
    lathe(n + "Collar", [(0.0105, 0.70), (0.0145, 0.703), (0.0145, 0.727), (0.0105, 0.73)], 14, M["chrome"])
    # bakelite socket with the shade-holder thread ring (the ring is what is left of the shade)
    lathe(n + "Socket", [(0.0, 1.348), (0.012, 1.348), (0.0185, 1.358), (0.0195, 1.40), (0.0215, 1.402),
                         (0.0215, 1.413), (0.0165, 1.415), (0.0, 1.415)], 18, M["bakelite"])
    torus(n + "ShadeRing", 1.405, 0.034, 0.0016, M["steel"], 20, 4)
    for k in range(3):
        a = 2 * math.pi * k / 3
        gcyl(n + "RingSpoke%d" % k, (0.021 * math.cos(a), 1.405, 0.021 * math.sin(a)),
             (0.034 * math.cos(a), 1.405, 0.034 * math.sin(a)), 0.0012, M["steel"], 4)
    lathe(n + "Cap", [(0.0, 1.405), (0.0135, 1.405), (0.0138, 1.415), (0.0, 1.415)], 16, M["cap"])
    c = a60(n, 1.408, 1.0, M["bulb_clear"])
    socket(n, c)
    cord(n, 0.012, 0.13, M["cable_black"], M["switch"])
    return n


def build_table(M):
    """Small table lamp: glazed ceramic vase base, brass stem, linen cone shade on an uno fitter, P45 bulb."""
    n = "lamp_table"
    lathe(n + "Pad", [(0.0, 0.0), (0.072, 0.0), (0.072, 0.003), (0.0, 0.003)], 28, M["felt"])
    lathe(n + "Base", [(0.0, 0.003), (0.074, 0.003), (0.079, 0.009), (0.079, 0.016), (0.071, 0.022),
                       (0.082, 0.06), (0.088, 0.11), (0.084, 0.15), (0.068, 0.195), (0.044, 0.232),
                       (0.024, 0.252), (0.021, 0.268), (0.026, 0.272), (0.0, 0.275)], 28, M["ceramic"])
    gcyl(n + "Stem", (0, 0.27, 0), (0, 0.392, 0), 0.0075, M["brass"], 12)
    lathe(n + "Socket", [(0.0, 0.39), (0.0145, 0.39), (0.0165, 0.398), (0.0165, 0.428), (0.0, 0.43)], 16, M["brass"])
    torus(n + "Fitter", 0.428, 0.019, 0.0018, M["brass"], 16, 4)
    # uno fitter: three spokes from the socket ring to the shade wall (shade radius at y = 0.428)
    r_at = 0.13 - 0.05 * (0.428 - 0.37) / 0.18
    for k in range(3):
        a = 2 * math.pi * (k / 3.0 + 1.0 / 12.0)
        gcyl(n + "Spoke%d" % k, (0.019 * math.cos(a), 0.428, 0.019 * math.sin(a)),
             ((r_at - 0.003) * math.cos(a), 0.428, (r_at - 0.003) * math.sin(a)), 0.0013, M["brass"], 4)
    # P45 "golf ball" bulb
    lathe(n + "Bulb", [(0.0, 0.428), (0.011, 0.428), (0.0175, 0.437), (0.0222, 0.452), (0.0225, 0.46),
                       (0.0195, 0.471), (0.012, 0.478), (0.0, 0.48)], 16, M["bulb_frost"], glow=True)
    socket(n, 0.457)
    # cone shade: bottom r 0.13 at y 0.37, top r 0.08 at y 0.55, 2.5 mm wall, wire rims
    t = 0.0025
    lathe(n + "Shade", [(0.13, 0.37), (0.08, 0.55), (0.08 - t, 0.55), (0.13 - t, 0.37)], 36,
          M["shade_table"], glow=True, closed=True)
    torus(n + "RimLow", 0.371, 0.1298, 0.0016, M["brass"], 36, 4)
    torus(n + "RimTop", 0.549, 0.0798, 0.0016, M["brass"], 28, 4)
    cord(n, 0.01, 0.079, M["cable"], M["switch"])
    return n


def build_floor(M):
    """Warm floor lamp: marble disc base, brushed steel pole, large linen drum-cone shade, A60 bulb."""
    n = "lamp_floor"
    lathe(n + "Base", [(0.0, 0.0), (0.148, 0.0), (0.155, 0.006), (0.155, 0.022), (0.148, 0.03),
                       (0.03, 0.032), (0.0, 0.033)], 36, M["marble"])
    gcyl(n + "Pole", (0, 0.03, 0), (0, 1.335, 0), 0.0125, M["steel"], 14)
    lathe(n + "Joint", [(0.0125, 0.80), (0.016, 0.804), (0.016, 0.826), (0.0125, 0.83)], 14, M["steel"])
    lathe(n + "Socket", [(0.0, 1.33), (0.016, 1.33), (0.019, 1.34), (0.019, 1.372), (0.0, 1.375)], 16, M["bakelite"])
    torus(n + "Fitter", 1.372, 0.024, 0.002, M["steel"], 16, 4)
    r_at = 0.2 - 0.07 * (1.372 - 1.3) / 0.3
    for k in range(3):
        a = 2 * math.pi * (k / 3.0 + 1.0 / 12.0)
        gcyl(n + "Spoke%d" % k, (0.024 * math.cos(a), 1.372, 0.024 * math.sin(a)),
             ((r_at - 0.003) * math.cos(a), 1.372, (r_at - 0.003) * math.sin(a)), 0.0016, M["steel"], 4)
    c = a60(n, 1.372, 0.92, M["bulb_frost"])
    socket(n, c)
    t = 0.003
    lathe(n + "Shade", [(0.2, 1.30), (0.13, 1.60), (0.13 - t, 1.60), (0.2 - t, 1.30)], 40,
          M["shade_floor"], glow=True, closed=True)
    torus(n + "RimLow", 1.301, 0.1998, 0.002, M["steel"], 40, 4)
    torus(n + "RimTop", 1.599, 0.1298, 0.002, M["steel"], 32, 4)
    cord(n, 0.012, 0.155, M["cable"], M["switch"])
    return n


def build_led(M):
    """Cool 5000 K LED uplighter: white powder-coated base, aluminium pole with dimmer, bowl head with opal diffuser."""
    n = "lamp_led_cool"
    lathe(n + "Base", [(0.0, 0.0), (0.135, 0.0), (0.14, 0.004), (0.14, 0.014), (0.13, 0.02),
                       (0.04, 0.03), (0.018, 0.034), (0.0, 0.035)], 36, M["powder"])
    gcyl(n + "Pole", (0, 0.03, 0), (0, 1.735, 0), 0.0105, M["alu"], 14)
    lathe(n + "Dimmer", [(0.0, 1.02), (0.016, 1.02), (0.019, 1.028), (0.019, 1.082), (0.016, 1.09), (0.0, 1.09)],
          18, M["powder"])
    torus(n + "DimmerWheel", 1.055, 0.0205, 0.004, M["rubber"], 18, 6)
    # bowl head: outer from the stem to the rim, 3 mm wall, closed ring
    lathe(n + "Head", [(0.012, 1.728), (0.03, 1.74), (0.09, 1.758), (0.15, 1.78), (0.17, 1.797), (0.17, 1.8),
                       (0.165, 1.8), (0.165, 1.795), (0.148, 1.781), (0.088, 1.761), (0.028, 1.744),
                       (0.009, 1.733)], 40, M["powder"], closed=True)
    lathe(n + "Diffuser", [(0.0, 1.790), (0.164, 1.790), (0.164, 1.793), (0.0, 1.793)], 40, M["opal"],
          glow=True, closed=False)
    socket(n, 1.815)
    cord(n, 0.012, 0.14, M["cable"], M["switch"])
    return n


BUILDERS = {"lamp_bare_bulb": build_bare_bulb, "lamp_table": build_table, "lamp_floor": build_floor,
            "lamp_led_cool": build_led}


def clear_all():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me)
    CREATED.clear()
    SOCKETS.clear()


def _join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    j = bpy.context.view_layer.objects.active
    j.name = name
    j.data.name = name
    return j


def tris_of(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def build_one(name, M):
    """Builds one lamp and joins it into <name> + <name>_glow (+ LightSocket). Returns an info dict."""
    global _CUR
    _CUR = name
    BUILDERS[name](M)
    objs = CREATED[name]
    meshes = [o for o in objs if o.type == 'MESH']
    emp = [o for o in objs if o.type == 'EMPTY'][0]
    solid_parts = [o for o in meshes if not o.get("glow")]
    glow_parts = [o for o in meshes if o.get("glow")]
    solid = _join(solid_parts, name)
    glow = _join(glow_parts, name + "_glow")
    for o in (solid, glow):
        bm = bmesh.new(); bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bm.to_mesh(o.data); bm.free()
    CREATED[name] = [solid, glow, emp]
    xs = []; ys = []; zs = []
    for o in (solid, glow):
        for v in o.data.vertices:
            bx, by, bz = v.co
            xs.append(bx); ys.append(bz); zs.append(-by)   # back to Godot axes
    return {"name": name, "tris": tris_of(solid) + tris_of(glow), "tris_glow": tris_of(glow),
            "aabb_min": [round(min(xs), 4), round(min(ys), 4), round(min(zs), 4)],
            "aabb_max": [round(max(xs), 4), round(max(ys), 4), round(max(zs), 4)],
            "socket": [round(v, 4) for v in SOCKETS[name]],
            "materials": sorted({m.name for o in (solid, glow) for m in o.data.materials})}


def build_all():
    clear_all()
    M = materials()
    return {n: build_one(n, M) for n in LAMPS}


def export_lamp(name, path):
    # Blender keeps object names unique per file: park the other sockets under their own names so that the exported
    # lamp's empty is exactly "LightSocket" (otherwise the GLB would carry "LightSocket.001").
    for n in CREATED:
        for o in CREATED[n]:
            if o.type == 'EMPTY':
                o.name = "LightSocket_" + n
    [o for o in CREATED[name] if o.type == 'EMPTY'][0].name = "LightSocket"
    bpy.ops.object.select_all(action='DESELECT')
    for o in CREATED[name]:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_apply=True, export_materials='EXPORT', export_extras=False)
    return path


def render_sheet(path, lit=True, res=(1400, 760), samples=40):
    """QA render: all four lamps in a row on a floor against a wall (Cycles). lit=True = evening, glow parts
    emit (Blender-only emission, the GLB carries none) and a point light sits in every LightSocket;
    lit=False = neutral daylight studio. The lamps are moved only for the render (call after the exports)."""
    import mathutils
    scn = bpy.context.scene
    xs = {"lamp_bare_bulb": -0.9, "lamp_table": -0.3, "lamp_floor": 0.3, "lamp_led_cool": 0.9}
    kel = {"lamp_bare_bulb": (1.0, 0.71, 0.42), "lamp_table": (1.0, 0.71, 0.42), "lamp_floor": (1.0, 0.71, 0.42),
           "lamp_led_cool": (1.0, 0.9, 0.82)}
    for n in LAMPS:
        for o in CREATED[n]:
            o.location = (o.location[0] + xs[n], o.location[1], o.location[2])
    floor_m = mat("qa_floor", (0.32, 0.22, 0.14), 0.6)
    wall_m = mat("qa_wall", (0.62, 0.6, 0.56), 0.9)
    bpy.ops.mesh.primitive_plane_add(size=6, location=(0, 0, 0)); bpy.context.active_object.data.materials.append(floor_m)
    bpy.ops.mesh.primitive_plane_add(size=6, location=(0, 0.45, 3), rotation=(math.radians(90), 0, 0))
    bpy.context.active_object.data.materials.append(wall_m)
    for m in bpy.data.materials:
        if not m.use_nodes:
            continue
        b = m.node_tree.nodes.get("Principled BSDF")
        users = [o for n in LAMPS for o in CREATED[n] if o.type == 'MESH' and o.name.endswith("_glow")
                 and m.name in [mm.name for mm in o.data.materials]]
        if b is not None and users and lit:
            n = users[0].name[:-5]
            b.inputs["Emission Color"].default_value = (kel[n][0], kel[n][1], kel[n][2], 1.0)
            b.inputs["Emission Strength"].default_value = 6.0 if m.name.startswith("glass_") else 2.5
    if lit:
        for n in LAMPS:
            sx, sy, sz = SOCKETS[n]
            ld = bpy.data.lights.new("qa_" + n, 'POINT')
            ld.energy = {"lamp_bare_bulb": 40, "lamp_table": 18, "lamp_floor": 45, "lamp_led_cool": 60}[n]
            ld.color = kel[n]
            ld.shadow_soft_size = 0.02
            lo = bpy.data.objects.new("qa_" + n, ld)
            lo.location = gpt(sx + xs[n], sy, sz)
            scn.collection.objects.link(lo)
        world_strength = 0.03
    else:
        sd = bpy.data.lights.new("qa_key", 'AREA'); sd.energy = 400; sd.size = 3
        so = bpy.data.objects.new("qa_key", sd); so.location = (1.5, -3, 3.2)
        so.rotation_euler = (math.radians(55), 0, math.radians(25)); scn.collection.objects.link(so)
        world_strength = 0.6
    if scn.world is None:
        scn.world = bpy.data.worlds.new("qa_world")
    scn.world.use_nodes = True
    bg = scn.world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.6, 0.65, 0.75, 1)
    bg.inputs[1].default_value = world_strength
    cd = bpy.data.cameras.new("qa_cam"); cd.lens = 38
    co = bpy.data.objects.new("qa_cam", cd); scn.collection.objects.link(co)
    co.location = (0.0, -4.4, 1.2)
    tgt = mathutils.Vector((0.0, 0.0, 0.85))
    co.rotation_euler = (tgt - co.location).to_track_quat('-Z', 'Y').to_euler()
    scn.camera = co
    scn.render.engine = 'CYCLES'
    scn.cycles.samples = samples
    scn.cycles.use_denoising = False   # the headless build has no OpenImageDenoise
    scn.render.resolution_x, scn.render.resolution_y = res
    scn.render.resolution_percentage = 100
    scn.view_settings.view_transform = 'AgX' if 'AgX' in [i.identifier for i in
        scn.view_settings.bl_rna.properties['view_transform'].enum_items] else 'Filmic'
    scn.render.image_settings.file_format = 'JPEG'
    scn.render.image_settings.quality = 88
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return path
