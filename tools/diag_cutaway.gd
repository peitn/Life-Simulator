extends Node
const Main := preload("res://main.gd")
const WallCutaway := preload("res://scripts/world/wall_cutaway.gd")

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var clock = get_node("/root/GameClock")
	clock.running = false
	var w := Node3D.new()
	w.set_script(Main)
	w.net_config = {"mode": "offline", "audio": false, "camera": true, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": "user://diag-cut", "clock": clock}
	add_child(w)
	await get_tree().process_frame
	var rig = w.camera_rig
	rig.position = Vector3.ZERO
	rig.yaw = 0.0
	rig._apply()
	var cam: Camera3D = w.wall_cutaway.camera_provider.call()
	print("cam ", cam, " pos ", cam.global_position if cam else null, " in tree ", cam.is_inside_tree() if cam else false)
	var s = w.get_selected_sim()
	s.global_position = Vector3(0.5, s.global_position.y, -2.5)
	print("foci ", w.cutaway_foci())
	for id in w.wall_cutaway._walls:
		var r = w.wall_cutaway._walls[id]
		var occ := []
		for f in w.cutaway_foci():
			occ.append(WallCutaway.occludes(r["a"], r["b"], r["h"], cam.global_position, f, 2.2))
		print((r["node"] as Node).name, " a ", r["a"], " b ", r["b"], " h ", r["h"], " occ ", occ)
	get_tree().quit()
