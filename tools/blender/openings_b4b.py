# B4b-2 (25. 11. 2026): Life Simulator door leaf and window inserts.
# Run in Blender 4.x: call clear_meshes(), build(VARIANT) with VARIANT = "door" | "window_1000" | "window_1500",
# select all and export GLB (bpy.ops.export_scene.gltf(export_format='GLB', export_yup=True, export_apply=True)).
# Geometry is authored in Godot coordinates (x, y up, z) and converted by gbox/gcyl (Godot (x, y, z) -> Blender (x, -z, y)).
# Door: hinge at x = 0, leaf toward +x (0.87 m), front face z = 0, back z = -0.04 (matches the hinge in main.gd).
# Window: centred on x, sill at y = 0, frame depth -0.035..0.035, inner sill board toward +z, outer tin sill toward -z.
# Glass is a separate mesh "<name>_glass" (Godot gives it the shared glass material and no shadow).
# Results: door_leaf 2840 tris, window_1000 / window_1500 2164 tris; Blender library assets lifesim-door-leaf,
# lifesim-window-1000, lifesim-window-1500; Godot res://assets/models/{door_leaf,window_1000,window_1500}.glb.
import bpy, math

VARIANT = "door"


def mat(name, col, rough, metal=0.0, alpha=1.0):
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
    return m

CREATED = []

# Godot (x, y_up, z) -> Blender (x, -z, y)
def gbox(name, gmin, gmax, m, bevel=0.003, segs=2):
    cx = (gmin[0]+gmax[0])/2; cy = (gmin[1]+gmax[1])/2; cz = (gmin[2]+gmax[2])/2
    sx = gmax[0]-gmin[0]; sy = gmax[1]-gmin[1]; sz = gmax[2]-gmin[2]
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(cx, -cz, cy))
    o = bpy.context.active_object
    o.name = name
    o.scale = (sx, sz, sy)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        md = o.modifiers.new("bev", "BEVEL")
        md.width = min(bevel, min(sx, sy, sz)*0.45)
        md.segments = segs
        md.limit_method = 'ANGLE'
        bpy.ops.object.modifier_apply(modifier="bev")
    o.data.materials.append(m)
    CREATED.append(o)
    return o

def gcyl(name, center, axis, r, depth, m, verts=20):
    gx, gy, gz = center
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=(gx, -gz, gy))
    o = bpy.context.active_object
    o.name = name
    if axis == 'z':
        o.rotation_euler = (math.radians(90), 0, 0)
    elif axis == 'x':
        o.rotation_euler = (0, math.radians(90), 0)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    md = o.modifiers.new("bev", "BEVEL"); md.width = min(r*0.25, 0.002); md.segments = 1; md.limit_method = 'ANGLE'
    bpy.ops.object.modifier_apply(modifier="bev")
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.materials.append(m)
    CREATED.append(o)
    return o

def build_door():
    lw = 0.87; h = 1.978; z0 = -0.04; z1 = 0.0
    wood = mat("wood_door_oak", (0.36, 0.25, 0.17), 0.55)
    panelm = mat("wood_door_panel", (0.33, 0.225, 0.15), 0.6)
    metal = mat("metal_brushed", (0.78, 0.76, 0.72), 0.28, 1.0)
    dark = mat("metal_dark", (0.08, 0.08, 0.08), 0.5, 1.0)
    st = 0.11
    gbox("StileHinge", (0, 0, z0), (st, h, z1), wood, 0.004)
    gbox("StileLock", (lw-st, 0, z0), (lw, h, z1), wood, 0.004)
    gbox("RailBottom", (st, 0, z0), (lw-st, 0.20, z1), wood, 0.004)
    gbox("RailLock", (st, 0.95, z0), (lw-st, 1.07, z1), wood, 0.004)
    gbox("RailTop", (st, h-0.11, z0), (lw-st, h, z1), wood, 0.004)
    for nm, y0, y1 in (("PanelLow", 0.20, 0.95), ("PanelHigh", 1.07, h-0.11)):
        gbox(nm, (st-0.005, y0-0.005, -0.029), (lw-st+0.005, y1+0.005, -0.011), panelm, 0.002)
        gbox(nm+"Field", (st+0.035, y0+0.035, -0.036), (lw-st-0.035, y1-0.035, -0.004), panelm, 0.012, 3)
    hx = lw - 0.065; hy = 1.02
    for side, zf, sgn in (("F", z1, 1.0), ("B", z0, -1.0)):
        gcyl("Rose"+side, (hx, hy, zf + sgn*0.005), 'z', 0.027, 0.010, metal, 28)
        gcyl("Neck"+side, (hx, hy, zf + sgn*0.03), 'z', 0.009, 0.05, metal, 16)
        gbox("Lever"+side, (hx-0.135, hy-0.009, zf + sgn*0.047 - 0.009), (hx+0.006, hy+0.009, zf + sgn*0.047 + 0.009), metal, 0.006, 2)
        gcyl("Escutch"+side, (hx, 0.915, zf + sgn*0.004), 'z', 0.021, 0.008, metal, 24)
        if sgn < 0:
            gbox("ThumbTurn", (hx-0.004, 0.900, zf - 0.024), (hx+0.004, 0.930, zf - 0.008), metal, 0.003, 1)
        else:
            gbox("KeySlot", (hx-0.0025, 0.902, zf + 0.008), (hx+0.0025, 0.925, zf + 0.0095), dark, 0.0)
    for i, y in enumerate((0.22, 1.0, 1.76)):
        gcyl("Hinge%d" % i, (-0.004, y, z1 - 0.004), 'y', 0.0085, 0.10, metal, 16)
    return "door_leaf"

def build_window(W, H, tag):
    paint = mat("paint_window_frame", (0.92, 0.91, 0.88), 0.4)
    glass = mat("glass_pane", (0.75, 0.85, 0.9), 0.04, 0.0, 0.25)
    metal = mat("metal_brushed", (0.78, 0.76, 0.72), 0.28, 1.0)
    sillm = mat("stone_sill", (0.78, 0.76, 0.72), 0.5)
    tinm = mat("metal_tin_sill", (0.42, 0.43, 0.44), 0.45, 0.8)
    f = 0.06; d0 = -0.035; d1 = 0.035; x0 = -W/2; x1 = W/2
    gbox("FrameL", (x0, 0, d0), (x0+f, H, d1), paint, 0.004)
    gbox("FrameR", (x1-f, 0, d0), (x1, H, d1), paint, 0.004)
    gbox("FrameT", (x0+f, H-f, d0), (x1-f, H, d1), paint, 0.004)
    gbox("FrameB", (x0+f, 0, d0), (x1-f, f, d1), paint, 0.004)
    m = 0.05
    gbox("Mullion", (-m/2, f, d0+0.005), (m/2, H-f, d1-0.005), paint, 0.004)
    sw = 0.05
    for side, a, b in (("L", x0+f, -m/2), ("R", m/2, x1-f)):
        sz0 = -0.025; sz1 = 0.03
        gbox("Sash%sL" % side, (a, f, sz0), (a+sw, H-f, sz1), paint, 0.005)
        gbox("Sash%sR" % side, (b-sw, f, sz0), (b, H-f, sz1), paint, 0.005)
        gbox("Sash%sT" % side, (a+sw, H-f-sw, sz0), (b-sw, H-f, sz1), paint, 0.005)
        gbox("Sash%sB" % side, (a+sw, f, sz0), (b-sw, f+sw*1.3, sz1), paint, 0.005)
        gbox("Glass%s" % side, (a+sw-0.008, f+sw*1.3-0.008, -0.004), (b-sw+0.008, H-f-sw+0.008, 0.012), glass, 0.0)
        gbox("Bead%s" % side, (a+sw, f+sw*1.3, 0.012), (a+sw+0.012, H-f-sw, 0.02), paint, 0.002, 1)
        hx = (b - 0.03) if side == "L" else (a + 0.03)
        hy = H * 0.5
        gbox("Handle%sBase" % side, (hx-0.014, hy-0.035, sz1), (hx+0.014, hy+0.035, sz1+0.01), metal, 0.004, 2)
        gbox("Handle%sGrip" % side, (hx-0.009, hy-0.11, sz1+0.012), (hx+0.009, hy, sz1+0.028), metal, 0.006, 2)
    gbox("SillBoard", (x0-0.04, -0.03, -0.01), (x1+0.04, 0.0, 0.13), sillm, 0.006)
    gbox("SillTin", (x0-0.03, -0.035, -0.17), (x1+0.03, -0.015, -0.03), tinm, 0.003)
    return tag

def build(variant):
    CREATED.clear()
    if variant == "door":
        nm = build_door()
    elif variant == "window_1000":
        nm = build_window(1.0, 1.2, "window_1000")
    else:
        nm = build_window(1.5, 1.6, "window_1500")
    objs = list(CREATED)
    glass = [o for o in objs if o.name.startswith("Glass")]
    solid = [o for o in objs if not o.name.startswith("Glass")]
    out = []
    for group, gname in ((solid, nm), (glass, nm + "_glass")):
        if not group:
            continue
        bpy.ops.object.select_all(action='DESELECT')
        for o in group:
            o.select_set(True)
        bpy.context.view_layer.objects.active = group[0]
        if len(group) > 1:
            bpy.ops.object.join()
        j = bpy.context.view_layer.objects.active
        j.name = gname
        j.data.name = gname
        out.append(j)
    return out

def clear_meshes():
    for o in list(bpy.data.objects):
        if o.type in ('MESH', 'CAMERA', 'LIGHT', 'EMPTY'):
            bpy.data.objects.remove(o, do_unlink=True)
