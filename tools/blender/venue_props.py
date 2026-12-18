# (e) 18. 12. 2026: reusable props for the two off-lot venues – Polyclinic Na Vinici (waiting room, reception)
# and the U Viaduktu pub (bar counter with taps, table, chair, half-litre mug). Not placed in the game yet: both
# venues are still abstract off-lot places (docs/clinic.md, docs/pub.md); these are the building blocks for a later
# interior and for preview scenes. Generic shapes only – no brands, logos or copies of real products.
#
# Run in Blender 4.x after the helpers of lamps_b5.py (same conventions):
#   exec(lamps_b5.py); exec(venue_props.py); build_props()  -> {name: info}
#   export_prop(name, path)                                   -> GLB of one prop
#   preview_scene(kind, glb_dir, path)                        -> Cycles render of "pub" / "clinic" assembled
#                                                                from the EXPORTED GLBs (round trip check)
# Authored in Godot coordinates (front / customer side = +Z, origin = floor centre of the footprint, y up), one
# mesh per prop "<name>" (+ "<name>_glass" for transparent parts, like the windows), no colliders, no sockets.
# Material prefixes as in AssetLibrary: wood_ (grain), fabric_ (weave), enamel_ (clear coat), metal_, plastic_,
# glass_, stone_, liquid_, foam_.
import bpy, bmesh, math

PROPS = ("clinic_waiting_bench", "clinic_reception_desk", "pub_bar_counter", "pub_table", "pub_chair",
         "pub_beer_mug")
FOOTPRINT = {"clinic_waiting_bench": (1.70, 0.62, 0.82), "clinic_reception_desk": (2.0, 0.8, 1.11),
             "pub_bar_counter": (2.4, 0.7, 1.57), "pub_table": (0.8, 0.8, 0.76), "pub_chair": (0.44, 0.50, 0.88),
             "pub_beer_mug": (0.13, 0.095, 0.16)}


def tilt(o, deg):
    """Rotate an object about the Godot X axis (= Blender X) around its own origin and apply it."""
    o.rotation_euler = (math.radians(deg), 0.0, 0.0)
    bpy.ops.object.select_all(action='DESELECT')
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    return o


def prop_materials():
    M = {}
    M["steel"] = mat("metal_brushed_steel", (0.62, 0.62, 0.6), 0.32, 1.0)
    M["steel_dark"] = mat("metal_powder_graphite", (0.06, 0.065, 0.07), 0.5, 0.3)
    M["chrome"] = mat("metal_chrome", (0.8, 0.8, 0.8), 0.16, 1.0)
    M["brass"] = mat("metal_brass_aged", (0.62, 0.42, 0.18), 0.34, 1.0)
    M["seat"] = mat("plastic_seat_teal", hexlin("#3f7f86"), 0.45)
    M["rubber"] = mat("plastic_rubber_foot", (0.02, 0.02, 0.02), 0.8)
    M["laminate"] = mat("plastic_laminate_grey", hexlin("#c9ccc8"), 0.55)
    M["birch"] = mat("wood_birch_veneer", hexlin("#d9bf93"), 0.5)
    M["screen"] = mat("glass_screen_off", (0.01, 0.012, 0.015), 0.08)
    M["black"] = mat("plastic_matte_black", (0.02, 0.02, 0.022), 0.6)
    M["paper"] = mat("fabric_paper_stack", (0.85, 0.85, 0.82), 0.95)
    M["oak_dark"] = mat("wood_oak_stained_dark", hexlin("#4a2f1c"), 0.45)
    M["oak_top"] = mat("wood_oak_bar_top", hexlin("#5a3820"), 0.28)
    M["pine"] = mat("wood_beech_chair", hexlin("#8a5a34"), 0.5)
    M["glass"] = mat("glass_mug_clear", (0.9, 0.95, 0.92), 0.04, 0.0, 0.22)
    M["beer"] = mat("liquid_beer_lager", (0.55, 0.28, 0.03), 0.08, 0.0, 0.85)
    M["foam"] = mat("foam_beer_head", (0.92, 0.88, 0.78), 0.8)
    return M


def _begin(name):
    global _CUR
    _CUR = name
    CREATED[name] = []


# ------------------------------------------------------------------ clinic
def build_waiting_bench(M):
    """Three-seat beam bench of a public waiting room: steel beam on two T-legs, moulded plastic seats."""
    n = "clinic_waiting_bench"
    _begin(n)
    gbox(n + "Beam", (-0.85, 0.33, -0.05), (0.85, 0.37, 0.01), M["steel_dark"], 0.004)
    for x in (-0.6, 0.6):
        gbox(n + "Post%d" % (x > 0), (x - 0.025, 0.03, -0.045), (x + 0.025, 0.33, 0.005), M["steel_dark"], 0.004)
        gbox(n + "Foot%d" % (x > 0), (x - 0.03, 0.006, -0.29), (x + 0.03, 0.036, 0.27), M["steel_dark"], 0.005)
        for z in (-0.27, 0.25):
            gbox(n + "Pad%d%d" % (x > 0, z > 0), (x - 0.028, 0.0, z - 0.02), (x + 0.028, 0.006, z + 0.02),
                 M["rubber"], 0.0015)
    for i, x in enumerate((-0.54, 0.0, 0.54)):
        gbox(n + "Arm%d" % i, (x - 0.02, 0.37, -0.03), (x + 0.02, 0.43, 0.0), M["steel_dark"], 0.003)
        seat = gbox(n + "Seat%d" % i, (x - 0.24, 0.43, -0.2), (x + 0.24, 0.452, 0.25), M["seat"], 0.009, 3)
        tilt(seat, -3.0)   # negative = front edge slightly up
        gbox(n + "Spine%d" % i, (x - 0.02, 0.43, -0.24), (x + 0.02, 0.62, -0.21), M["steel_dark"], 0.003)
        back = gbox(n + "Back%d" % i, (x - 0.23, 0.50, -0.265), (x + 0.23, 0.82, -0.243), M["seat"], 0.009, 3)
        tilt(back, -9.0)   # negative = top leans back (-Z)
    return n


def build_reception_desk(M):
    """Polyclinic reception desk: raised customer ledge (+Z), lower staff worktop (-Z), monitor, keyboard, papers."""
    n = "clinic_reception_desk"
    _begin(n)
    W = 1.0
    gbox(n + "Front", (-W, 0.05, 0.34), (W, 1.08, 0.38), M["birch"], 0.004)
    gbox(n + "Plinth", (-W + 0.02, 0.0, 0.30), (W - 0.02, 0.06, 0.36), M["steel_dark"], 0.002)
    gbox(n + "SideL", (-W, 0.0, -0.4), (-W + 0.02, 1.08, 0.38), M["laminate"], 0.003)
    gbox(n + "SideR", (W - 0.02, 0.0, -0.4), (W, 1.08, 0.38), M["laminate"], 0.003)
    gbox(n + "Ledge", (-W, 1.08, 0.12), (W, 1.11, 0.40), M["laminate"], 0.006, 2)
    gbox(n + "LedgeBack", (-W + 0.02, 0.75, 0.12), (W - 0.02, 1.08, 0.14), M["laminate"], 0.002)
    gbox(n + "Worktop", (-W + 0.02, 0.72, -0.4), (W - 0.02, 0.75, 0.12), M["laminate"], 0.004)
    gbox(n + "Drawers", (0.45, 0.06, -0.38), (W - 0.02, 0.72, 0.1), M["laminate"], 0.003)
    for k in range(3):
        y = 0.18 + k * 0.2
        gbox(n + "Pull%d" % k, (0.62, y, -0.395), (0.78, y + 0.012, -0.383), M["steel"], 0.002)
    # monitor and keyboard (staff side faces -Z)
    gbox(n + "MonBase", (-0.18, 0.75, -0.1), (0.02, 0.76, 0.04), M["black"], 0.004)
    gbox(n + "MonNeck", (-0.095, 0.76, -0.01), (-0.065, 0.95, 0.01), M["black"], 0.003)
    gbox(n + "MonBody", (-0.36, 0.88, -0.03), (0.2, 1.21, 0.0), M["black"], 0.006)
    gbox(n + "MonScreen", (-0.35, 0.89, -0.032), (0.19, 1.2, -0.03), M["screen"], 0.0)
    gbox(n + "Keyboard", (-0.3, 0.75, -0.3), (0.13, 0.768, -0.16), M["black"], 0.004)
    gbox(n + "Papers", (0.3, 0.75, -0.32), (0.51, 0.785, -0.02), M["paper"], 0.002)
    gbox(n + "PapersLedge", (-0.8, 1.11, 0.2), (-0.59, 1.118, 0.35), M["paper"], 0.001)
    lathe(n + "PenCup", [(0.0, 1.11), (0.035, 1.11), (0.035, 1.2), (0.031, 1.2), (0.031, 1.118), (0.0, 1.118)],
          16, M["steel"])
    return n


# ------------------------------------------------------------------ pub
def build_bar_counter(M):
    """Pub bar (výčep): panelled dark oak front, thick bar top, brass foot rail, drip tray and a plain two-tap
    tower on the staff side. Customer side = +Z."""
    n = "pub_bar_counter"
    _begin(n)
    L = 1.2
    gbox(n + "Body", (-L + 0.02, 0.0, -0.33), (L - 0.02, 1.04, 0.24), M["oak_dark"], 0.004)
    for k in range(12):
        x = -L + 0.1 + k * 0.2
        gbox(n + "Panel%d" % k, (x - 0.085, 0.14, 0.24), (x + 0.085, 0.96, 0.256), M["oak_dark"], 0.008, 2)
    gbox(n + "Kick", (-L + 0.02, 0.0, 0.2), (L - 0.02, 0.1, 0.25), M["steel_dark"], 0.002)
    gbox(n + "Top", (-L, 1.04, -0.35), (L, 1.10, 0.32), M["oak_top"], 0.018, 3)
    gbox(n + "WorkShelf", (-L + 0.04, 0.84, -0.35), (L - 0.04, 0.87, -0.2), M["steel"], 0.002)
    # foot rail on brackets
    gcyl(n + "Rail", (-L + 0.06, 0.2, 0.305), (L - 0.06, 0.2, 0.305), 0.022, M["brass"], 16)
    for x in (-L + 0.15, 0.0, L - 0.15):
        gcyl(n + "RailArm%d" % int(x * 10), (x, 0.2, 0.256), (x, 0.2, 0.292), 0.012, M["brass"], 10)
    # drip tray and tap tower (staff side)
    gbox(n + "DripTray", (-0.32, 1.10, -0.28), (0.32, 1.118, -0.12), M["steel"], 0.003)
    gbox(n + "DripGrid", (-0.3, 1.118, -0.27), (0.3, 1.121, -0.13), M["chrome"], 0.0)
    lathe(n + "TowerBase", [(0.0, 1.10), (0.07, 1.10), (0.07, 1.115), (0.045, 1.13), (0.0, 1.13)], 20, M["chrome"],
          cz=-0.06)
    gcyl(n + "Tower", (0, 1.12, -0.06), (0, 1.42, -0.06), 0.035, M["chrome"], 20)
    gcyl(n + "TowerBar", (-0.2, 1.38, -0.06), (0.2, 1.38, -0.06), 0.03, M["chrome"], 20)
    for x in (-0.14, 0.14):
        gcyl(n + "Spout%d" % (x > 0), (x, 1.38, -0.09), (x, 1.38, -0.15), 0.011, M["chrome"], 12)
        gcyl(n + "Nozzle%d" % (x > 0), (x, 1.38, -0.15), (x, 1.32, -0.15), 0.008, M["chrome"], 12)
        gcyl(n + "HandleStem%d" % (x > 0), (x, 1.40, -0.1), (x, 1.44, -0.1), 0.006, M["chrome"], 8)
        gcyl(n + "Handle%d" % (x > 0), (x, 1.44, -0.1), (x, 1.56, -0.11), 0.014, M["black"], 10)
    return n


def build_pub_table(M):
    """Square four-seat pub table: stained oak top with apron and tapered legs."""
    n = "pub_table"
    _begin(n)
    gbox(n + "Top", (-0.4, 0.72, -0.4), (0.4, 0.76, 0.4), M["oak_dark"], 0.008, 2)
    for z in (-1, 1):
        gbox(n + "ApronZ%d" % (z > 0), (-0.33, 0.62, z * 0.33 - 0.012), (0.33, 0.72, z * 0.33 + 0.012),
             M["oak_dark"], 0.003)
    for x in (-1, 1):
        gbox(n + "ApronX%d" % (x > 0), (x * 0.33 - 0.012, 0.62, -0.33), (x * 0.33 + 0.012, 0.72, 0.33),
             M["oak_dark"], 0.003)
    for x in (-1, 1):
        for z in (-1, 1):
            lathe(n + "Leg%d%d" % (x > 0, z > 0),
                           [(0.0, 0.0), (0.019, 0.0), (0.026, 0.62), (0.026, 0.72), (0.0, 0.72)], 8, M["oak_dark"],
                           smooth=False, cx=x * 0.335, cz=z * 0.335)
    return n


def build_pub_chair(M):
    """Simple beech pub chair: seat 0.45 m, rear legs run up into the backrest posts, two back rails."""
    n = "pub_chair"
    _begin(n)
    for x in (-1, 1):
        gcyl(n + "FrontLeg%d" % (x > 0), (x * 0.19, 0.0, 0.2), (x * 0.19, 0.43, 0.2), 0.016, M["pine"], 8)
        gcyl(n + "RearLeg%d" % (x > 0), (x * 0.18, 0.0, -0.23), (x * 0.18, 0.43, -0.2), 0.017, M["pine"], 8)
        gcyl(n + "Post%d" % (x > 0), (x * 0.18, 0.43, -0.2), (x * 0.18, 0.88, -0.24), 0.016, M["pine"], 8)
        gcyl(n + "SideRail%d" % (x > 0), (x * 0.19, 0.16, 0.2), (x * 0.18, 0.16, -0.22), 0.01, M["pine"], 6)
    gcyl(n + "FrontRail", (-0.19, 0.22, 0.2), (0.19, 0.22, 0.2), 0.01, M["pine"], 6)
    gbox(n + "Seat", (-0.215, 0.43, -0.23), (0.215, 0.455, 0.235), M["pine"], 0.008, 2)
    gbox(n + "BackTop", (-0.18, 0.76, -0.245), (0.18, 0.86, -0.22), M["pine"], 0.006, 2)
    gbox(n + "BackMid", (-0.18, 0.6, -0.235), (0.18, 0.64, -0.215), M["pine"], 0.004, 1)
    return n


def build_beer_mug(M):
    """Half-litre glass mug with handle and a poured lager (liquid + foam). Glass is a separate _glass mesh."""
    n = "pub_beer_mug"
    _begin(n)
    R = 0.0425
    lathe(n + "Glass", [(0.0, 0.0), (R - 0.002, 0.0), (R, 0.004), (R, 0.158), (R - 0.0015, 0.16),
                        (R - 0.0035, 0.158), (R - 0.0035, 0.012), (0.0, 0.012)], 28, M["glass"])
    CREATED[n][-1]["glass"] = 1
    # handle: arc of short cylinders on the +X side
    pts = []
    for k in range(9):
        a = -math.pi / 2 + math.pi * k / 8
        pts.append((R + 0.002 + 0.036 * math.cos(a) * 0.9, 0.083 + 0.05 * math.sin(a), 0.0))
    for k in range(8):
        o = gcyl(n + "Handle%d" % k, pts[k], pts[k + 1], 0.0075, M["glass"], 8)
        o["glass"] = 1
    lathe(n + "Beer", [(0.0, 0.012), (R - 0.0036, 0.012), (R - 0.0036, 0.128), (0.0, 0.128)], 24, M["beer"])
    lathe(n + "Foam", [(0.0, 0.128), (R - 0.0036, 0.128), (R - 0.0036, 0.152), (R - 0.012, 0.157), (0.0, 0.158)],
          24, M["foam"])
    return n


PROP_BUILDERS = {"clinic_waiting_bench": build_waiting_bench, "clinic_reception_desk": build_reception_desk,
                 "pub_bar_counter": build_bar_counter, "pub_table": build_pub_table, "pub_chair": build_pub_chair,
                 "pub_beer_mug": build_beer_mug}


def build_prop(name, M):
    PROP_BUILDERS[name](M)
    objs = [o for o in CREATED[name] if o.type == 'MESH']
    glass = [o for o in objs if o.get("glass")]
    solid = [o for o in objs if not o.get("glass")]
    out = [_join(solid, name)]
    if glass:
        out.append(_join(glass, name + "_glass"))
    for o in out:
        # the joined object keeps the origin of its first part (gbox parts sit at their centre): bake the
        # transform so that the GLB node sits at the prop origin (floor centre) with identity transform
        bpy.ops.object.select_all(action='DESELECT')
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        bm = bmesh.new(); bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bm.to_mesh(o.data); bm.free()
    CREATED[name] = out
    xs = []; ys = []; zs = []
    for o in out:
        for v in o.data.vertices:
            xs.append(v.co[0]); ys.append(v.co[2]); zs.append(-v.co[1])
    return {"name": name, "tris": sum(tris_of(o) for o in out),
            "aabb_min": [round(min(xs), 4), round(min(ys), 4), round(min(zs), 4)],
            "aabb_max": [round(max(xs), 4), round(max(ys), 4), round(max(zs), 4)],
            "meshes": [o.name for o in out],
            "materials": sorted({m.name for o in out for m in o.data.materials})}


def build_props():
    clear_all()
    M = prop_materials()
    return {n: build_prop(n, M) for n in PROPS}


def export_prop(name, path):
    bpy.ops.object.select_all(action='DESELECT')
    for o in CREATED[name]:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_apply=True, export_materials='EXPORT', export_extras=False)
    return path


# ------------------------------------------------------------------ preview scenes (from exported GLBs)
def _import(path, loc, yaw=0.0):
    """Import a GLB and place it at a Godot position (x, y, z) with a Godot yaw in degrees."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    roots = [o for o in new if o.parent is None or o.parent not in new]
    for o in roots:
        o.location = gpt(*loc)
        o.rotation_mode = 'XYZ'   # the glTF importer uses quaternions; Euler values would be ignored
        o.rotation_euler = (o.rotation_euler[0], o.rotation_euler[1], math.radians(yaw))
    return new


def _room(floor_col, wall_col, size=(6.0, 5.0), wall_h=2.8, wainscot=None):
    fm = mat("qa_floor_" + str(floor_col), floor_col, 0.55)
    wm = mat("qa_wall_" + str(wall_col), wall_col, 0.9)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 0, 0))
    f = bpy.context.active_object; f.scale = (size[0], size[1], 1); f.data.materials.append(fm)
    for (loc, rot, sc) in (((0, size[1] / 2, wall_h / 2), (math.radians(90), 0, 0), (size[0], wall_h, 1)),
                           ((-size[0] / 2, 0, wall_h / 2), (math.radians(90), 0, math.radians(90)), (size[1], wall_h, 1))):
        bpy.ops.mesh.primitive_plane_add(size=1, location=loc, rotation=rot)
        w = bpy.context.active_object; w.scale = sc; w.data.materials.append(wm)
    if wainscot is not None:
        am = mat("qa_wainscot", wainscot, 0.5)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0, size[1] / 2 - 0.01, 0.55))
        b = bpy.context.active_object; b.scale = (size[0], 0.02, 1.1); b.data.materials.append(am)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(-size[0] / 2 + 0.01, 0, 0.55))
        b = bpy.context.active_object; b.scale = (0.02, size[1], 1.1); b.data.materials.append(am)


def preview_scene(kind, glb_dir, path, res=(1200, 680), samples=96):
    """kind = "pub" | "clinic". Imports the exported GLBs (props + lamps) and renders a small interior.
    Back wall = Blender +Y (= Godot -Z), so props face the camera with their +Z (customer) side."""
    import mathutils
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    scn = bpy.context.scene
    g = lambda nme: "%s/%s.glb" % (glb_dir, nme)
    if kind == "pub":
        _room((0.18, 0.11, 0.06), (0.55, 0.45, 0.3), wainscot=(0.16, 0.09, 0.05))
        _import(g("pub_bar_counter"), (0.3, 0.0, -1.9))
        for i, x in enumerate((-0.35, 0.95)):
            _import(g("pub_beer_mug"), (x, 1.10, -1.72))
        for (tx, tz) in ((-1.5, -0.5), (0.9, 0.3)):
            _import(g("pub_table"), (tx, 0.0, tz))
            for (dx, dz, yaw) in ((0.0, 0.62, 180.0), (0.0, -0.62, 0.0), (0.62, 0.0, -90.0), (-0.62, 0.0, 90.0)):
                _import(g("pub_chair"), (tx + dx, 0.0, tz + dz), yaw)
            _import(g("pub_beer_mug"), (tx + 0.12, 0.76, tz + 0.1))
            _import(g("pub_beer_mug"), (tx - 0.15, 0.76, tz - 0.12), 140.0)
        _import(g("lamp_floor"), (-2.6, 0.0, -2.1))
        lamp_xy = [(-2.6, 1.425, -2.1)]
        cam_loc, cam_tgt = (2.6, -4.3, 2.2), (-0.4, 0.4, 0.8)   # Blender coordinates
    else:
        _room((0.62, 0.64, 0.62), (0.78, 0.82, 0.8))
        _import(g("clinic_reception_desk"), (1.6, 0.0, -1.6))
        _import(g("lamp_table"), (2.25, 0.75, -1.85))
        _import(g("clinic_waiting_bench"), (-2.1, 0.0, -2.15))
        _import(g("clinic_waiting_bench"), (-0.35, 0.0, -2.15))
        _import(g("clinic_waiting_bench"), (-2.65, 0.0, -0.4), 90.0)
        lamp_xy = [(2.25, 0.75 + 0.457, -1.85)]
        cam_loc, cam_tgt = (2.3, -3.4, 1.7), (-0.5, 1.3, 0.6)   # Blender coordinates
    for (lx, ly, lz) in lamp_xy:
        ld = bpy.data.lights.new("qa_lamp", 'POINT'); ld.energy = 25; ld.color = (1.0, 0.75, 0.5)
        lo = bpy.data.objects.new("qa_lamp", ld); lo.location = gpt(lx, ly, lz); scn.collection.objects.link(lo)
    ad = bpy.data.lights.new("qa_ceiling", 'AREA'); ad.energy = 260 if kind == "pub" else 170; ad.size = 3.5
    ad.color = (1.0, 0.82, 0.62) if kind == "pub" else (0.95, 0.98, 1.0)
    ao = bpy.data.objects.new("qa_ceiling", ad); ao.location = (0.0, -0.8, 2.75); scn.collection.objects.link(ao)
    if scn.world is None:
        scn.world = bpy.data.worlds.new("qa_world")
    scn.world.use_nodes = True
    bg = scn.world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.7, 0.75, 0.85, 1); bg.inputs[1].default_value = 0.15
    cd = bpy.data.cameras.new("qa_cam"); cd.lens = 30
    co = bpy.data.objects.new("qa_cam", cd); scn.collection.objects.link(co)
    co.location = cam_loc
    co.rotation_euler = (mathutils.Vector(cam_tgt) - co.location).to_track_quat('-Z', 'Y').to_euler()
    scn.camera = co
    scn.render.engine = 'CYCLES'
    scn.cycles.samples = samples
    scn.cycles.use_denoising = False
    scn.render.resolution_x, scn.render.resolution_y = res
    scn.render.resolution_percentage = 100
    scn.view_settings.view_transform = 'AgX' if 'AgX' in [i.identifier for i in
        scn.view_settings.bl_rna.properties['view_transform'].enum_items] else 'Filmic'
    scn.view_settings.exposure = -0.8 if kind == "clinic" else 0.0   # white clinic walls burn out otherwise
    scn.render.image_settings.file_format = 'JPEG'
    scn.render.image_settings.quality = 88
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return path
