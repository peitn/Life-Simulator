extends Node
## Diagnostika (C7c, 1. 12. 2026): kde se rozejde běh s cold reloadem od nepřerušené kontroly
## (fixture household_stress7, reload po RELOAD_DAY dnech). Vypíše první hodinu, postavu a pole.

const Main := preload("res://main.gd")
const SaveGame := preload("res://scripts/save/game_save.gd")
const RELOAD_DAY := 5
const TOTAL_DAYS := 16

var clock: Node
var base_dir := ""


func _ready() -> void:
	clock = get_node("/root/GameClock")
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	base_dir = "user://diag-c7c-" + str(OS.get_process_id())
	_run.call_deferred()


func _new_world() -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autoload": false, "autosave": false, "save_directory": base_dir, "clock": clock}
	add_child(w)
	return w


func _reset_clock() -> void:
	clock.running = false
	clock.total_minutes = 480.0
	clock._last_hour = clock.get_hour()
	clock._last_day = clock.get_day()


func _trace(world: Node3D, out: Array) -> void:
	out.append(SaveGame.capture(world)["data"])


func _run() -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/household_stress7.json"))
	Main.household_override = raw
	# Kontrola.
	_reset_clock()
	var world := _new_world()
	var ctrl: Array = []
	for step in TOTAL_DAYS * 720:
		clock.advance(2.0)
		if step % 30 == 29:
			_trace(world, ctrl)
	world.free()
	# Běh s reloadem.
	_reset_clock()
	world = _new_world()
	var res: Array = []
	for step in TOTAL_DAYS * 720:
		if step > 0 and step % (RELOAD_DAY * 720) == 0:
			world.save_game("manual")
			world.free()
			clock.running = false
			world = _new_world()
			print("reload ok=", world.load_game("manual").get("ok", false))
		clock.advance(2.0)
		if step % 30 == 29:
			_trace(world, res)
	world.free()
	Main.household_override = []
	var n: int = mini(ctrl.size(), res.size())
	for h in n:
		var a: Dictionary = ctrl[h]
		var b: Dictionary = res[h]
		if a == b:
			continue
		print("FIRST DIFF hour ", h + 1, " (day ", (h + 1) / 24, ")")
		for k in a:
			if not b.has(k) or a[k] != b[k]:
				print("  top: ", k)
		for i in a["sims"].size():
			var sa: Dictionary = a["sims"][i]["state"]
			var sb: Dictionary = b["sims"][i]["state"]
			for key in sa:
				if not sb.has(key) or sa[key] != sb[key]:
					print("  ", a["sims"][i]["node"], ".", key, "\n    ctrl=", str(sa[key]).substr(0, 300), "\n    res =", str(sb.get(key)).substr(0, 300))
		if a.get("dynamics") != b.get("dynamics"):
			var da: Dictionary = a["dynamics"]
			var db: Dictionary = b["dynamics"]
			for key in da:
				if not db.has(key) or da[key] != db[key]:
					print("  dynamics.", key, "\n    ctrl=", str(da[key]).substr(0, 300), "\n    res =", str(db.get(key)).substr(0, 300))
		break
	print("DIAG DONE hours=", n)
	get_tree().quit()
