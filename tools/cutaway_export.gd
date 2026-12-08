extends Node
## B5 vizuální kontrola ořezu stěn: postaví skutečný svět (dům s přístavbou jako ve hře v okně), nastaví
## herní kameru, nechá WallCutaway ustálit v daném režimu a vypíše viditelnou geometrii jako kvádry pro
## Blender (souřadnice Blenderu: x, -z, y). Krabicové meshe (stěny, klony, řezy) přesně podle rozměru
## a natočení, ostatní meshe jako osově zarovnaný obal ve světě. Výstup: res://previews/cutaway_<mode>.json.
## Spuštění: godot --headless res://tools/cutaway_export.tscn (režimy cut, down, full v jednom běhu).

const Main := preload("res://main.gd")

const RADIUS := 24.0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var clock = get_node("/root/GameClock")
	clock.running = false
	var gs = get_node("/root/GameSettings")
	gs.persist = false
	var w := Node3D.new()
	w.set_script(Main)
	w.net_config = {"mode": "offline", "audio": false, "camera": true, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": "user://cutaway-export", "clock": clock,
		"eight_member_household": true}
	add_child(w)
	await get_tree().process_frame
	var lot = w.lot
	# Hráčem postavená zeď s dveřmi na předzahrádce (ukáže ořez i u stěn parcely).
	var a: Vector2i = lot.snap_lattice(Vector2(2.0, 7.0))
	var b: Vector2i = lot.snap_lattice(Vector2(5.5, 7.0))
	var rw: Dictionary = w.lot_apply_action("wall", [a.x, a.y, b.x, b.y], "Export")
	print("wall ", rw.get("ok", false), " ", rw.get("reason", ""))
	var rig = w.camera_rig
	rig.position = Vector3(1.0, 0.0, 1.5)
	rig.yaw = deg_to_rad(35.0)
	rig.pitch = deg_to_rad(-38.0)
	rig.distance = 19.0
	rig._target_distance = 19.0
	rig._apply()
	var s = w.get_selected_sim()
	if s != null:
		s.global_position = Vector3(-1.5, s.global_position.y, -2.0)
	var wc = w.wall_cutaway
	for mode in ["cut", "down", "full"]:
		wc.set_mode(mode)
		for i in 80:
			wc.update(0.02)
		_export(w, mode)
	get_tree().quit()


func _export(w: Node3D, mode: String) -> void:
	var cam: Camera3D = w.camera_rig.get("camera")
	var center: Vector3 = w.camera_rig.global_position
	var out: Array = []
	for n in w.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		var gt := mi.global_transform
		if Vector2(gt.origin.x - center.x, gt.origin.z - center.z).length() > RADIUS:
			continue
		var col := _color(mi)
		if mi.mesh is BoxMesh:
			var sz: Vector3 = (mi.mesh as BoxMesh).size
			var sx := gt.basis.x.length() * sz.x
			var sy := gt.basis.y.length() * sz.y
			var sz2 := gt.basis.z.length() * sz.z
			if sx < 0.005 or sy < 0.005 or sz2 < 0.005:
				continue
			var yaw := atan2(-gt.basis.x.z, gt.basis.x.x)
			out.append([_r(gt.origin.x), _r(-gt.origin.z), _r(gt.origin.y), _r(sx), _r(sz2), _r(sy), _r(yaw), col])
		else:
			var ab: AABB = gt * mi.mesh.get_aabb()
			if ab.size.x < 0.01 or ab.size.y < 0.01 or ab.size.z < 0.01:
				continue
			var c := ab.get_center()
			out.append([_r(c.x), _r(-c.z), _r(c.y), _r(ab.size.x), _r(ab.size.z), _r(ab.size.y), 0.0, col])
	# Postavy (vizuál je v exportu vypnutý) jako válce – jen poloha.
	var sims: Array = []
	for sim in w.sims:
		if is_instance_valid(sim) and sim.is_visible_in_tree():
			var p: Vector3 = sim.global_position
			sims.append([_r(p.x), _r(-p.z), _r(p.y), 1 if sim == w.get_selected_sim() else 0])
	var cp := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var d := Vector3(fwd.x, -fwd.z, fwd.y)
	var rx := atan2(Vector2(d.x, d.y).length(), -d.z)
	var rz := atan2(d.y, d.x) - PI * 0.5
	var cut: Array = []
	for node in w.wall_cutaway.cut_walls():
		cut.append(String(node.name))
	var data := {"mode": mode, "boxes": out, "sims": sims,
		"camera": {"loc": [_r(cp.x), _r(-cp.z), _r(cp.y)], "rot": [_r(rx), 0.0, _r(rz)], "fov_v": cam.fov},
		"cut": cut}
	var path := "res://previews/cutaway_%s.json" % mode
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	print("EXPORT %s boxes=%d sims=%d cut=%d bytes=%d" % [mode, out.size(), sims.size(), cut.size(), FileAccess.get_file_as_string(path).length()])


func _r(v: float) -> float:
	return snappedf(v, 0.001)


func _color(mi: MeshInstance3D) -> String:
	var m: Material = mi.material_override
	if m == null and mi.mesh.get_surface_count() > 0:
		m = mi.get_surface_override_material(0) if mi.get_surface_override_material(0) != null else mi.mesh.surface_get_material(0)
	if m is StandardMaterial3D:
		var c: Color = (m as StandardMaterial3D).albedo_color
		return c.to_html(true)
	return "8a8a8aff"
