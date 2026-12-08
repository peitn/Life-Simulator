extends "res://tests/test_base.gd"
## QA ChatGPT #665 (8. 12. 2026): menu a svět musí ukládat a hledat autosave ve STEJNÉ složce.
## Chyba: svět s domácností osmi dospělých ukládal do user://saves_extreme8, menu hledalo v user://saves,
## takže po návratu do menu chybělo „Pokračovat“. Navíc návrat do menu (svět mimo strom) vyvolal chybu
## `multiplayer_peer` na null v Main._on_time_advanced, protože autoload GameClock tiká dál.
## Test: (1) pravidlo Main.offline_save_directory, (2) menu bez explicitní složky použije totéž pravidlo,
## (3) E2E větší domácnost: menu → Nová hra → svět → uložení → návrat → Pokračovat → obnoví všechny postavy,
## (4) staré malé domácnosti zůstávají oddělené, (5) tik hodin po odchodu světa ze stromu nic nedělá.
## Spuštění: godot_run scene=res://tests/test_menu_save_directory.tscn

const Main := preload("res://main.gd")
const MainMenu := preload("res://scripts/ui/main_menu.gd")
const SaveGame := preload("res://scripts/save/game_save.gd")

## Zachytí chyby enginu i skriptu (Godot 4.5+ Logger), aby test poznal runtime chybu, ne jen pád.
class ErrCatcher extends Logger:
	var errors: PackedStringArray = []
	var _m := Mutex.new()
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_m.lock()
		errors.append("%s %s:%d %s %s" % [function, file, line, code, rationale])
		_m.unlock()
	func _log_message(_message: String, _error: bool) -> void:
		pass

var clock: Node
var settings: Node
var dir := ""
var launched: Array = []


func _ready() -> void:
	watchdog_seconds = 240.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	dir = "user://test-menu-savedir-%d" % OS.get_process_id()
	_rm_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _run() -> void:
	_test_rule()
	_test_menu_default()
	await _test_e2e_large_household()
	await _test_tick_after_exit()
	_rm_dir(dir)
	finish("menu_save_directory")


func _test_rule() -> void:
	section("Pravidlo složky offline uložení (Main.offline_save_directory)")
	check(Main.offline_save_directory({}, true) == Main.SAVE_DIR_CLASSIC, "headless test bez přání → user://saves")
	check(Main.offline_save_directory({"eight_member_household": true}, true) == Main.SAVE_DIR_EIGHT,
		"domácnost osmi dospělých → vlastní složka user://saves_extreme8")
	check(Main.offline_save_directory({"eight_member_household": false}, false) == Main.SAVE_DIR_CLASSIC,
		"malá domácnost → user://saves (staré savy zůstávají oddělené)")
	check(Main.offline_save_directory({"save_directory": "user://x", "eight_member_household": true}, false) == "user://x",
		"výslovná složka má přednost")
	# V okně (ne headless, ne --test) je výchozí osm dospělých – stejné pravidlo jako Main._eight_household_enabled.
	var windowed := DisplayServer.get_name() != "headless"
	check(Main.eight_household_default({}, false) == windowed, "výchozí velikost domácnosti odpovídá režimu okna")
	check(Main.SAVE_DIR_CLASSIC != Main.SAVE_DIR_EIGHT, "dvě oddělené složky")


func _test_menu_default() -> void:
	section("Menu bez výslovné složky použije pravidlo světa")
	var m := Control.new()
	m.set_script(MainMenu)
	m.last_character_path = dir + "/last_character.lsc"
	m.show_first_run_warning = false
	m.launch_overrides = {"eight_member_household": true}
	m.launch_hook = func(cfg: Dictionary): launched.append(cfg)
	check(m.save_directory == "", "výchozí save_directory menu je prázdné = automatické")
	check(m.effective_save_directory() == Main.SAVE_DIR_EIGHT, "menu s osmi dospělými hledá v user://saves_extreme8")
	m.launch_overrides = {"eight_member_household": false}
	check(m.effective_save_directory() == Main.SAVE_DIR_CLASSIC, "menu s malou domácností hledá v user://saves")
	m.launch_overrides = {"eight_member_household": true}
	# Spuštění předá složku výslovně (svět ji neodvozuje znovu). Menu se nepřidává do stromu – nečte disk.
	launched.clear()
	m._launch({"mode": "offline", "autoload": true})
	check(launched.size() == 1 and String(launched[0].get("save_directory", "")) == Main.SAVE_DIR_EIGHT,
		"Pokračovat předá světu tutéž složku, kde menu hledalo")
	launched.clear()
	m._launch({"mode": "client", "address": "127.0.0.1"})
	check(launched.size() == 1 and not launched[0].has("save_directory"), "klient offline uložení neřeší")
	m.free()
	launched.clear()


func _iso_overrides(save_dir: String) -> Dictionary:
	return {"eight_member_household": true, "save_directory": save_dir, "audio": false, "hud": false,
		"camera": false, "visuals": false, "server_persistence": false, "autosave": true}


func _menu(overrides: Dictionary) -> Control:
	var m := Control.new()
	m.set_script(MainMenu)
	m.last_character_path = dir + "/last_character.lsc"
	m.show_first_run_warning = false
	m.launch_overrides = overrides
	m.launch_hook = func(cfg: Dictionary): launched.append(cfg)
	add_child(m)
	return m


func _world(cfg: Dictionary) -> Node3D:
	var holder := Node.new()
	holder.name = "Holder%d" % Time.get_ticks_usec()
	add_child(holder)
	get_tree().set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "World"
	Main.launch_config = cfg
	holder.add_child(w)
	return w


func _test_e2e_large_household() -> void:
	section("E2E: větší domácnost → uložení → návrat do menu → Pokračovat")
	var save_dir := dir + "/saves_extreme8"
	var old_dir := dir + "/saves"
	# Stará malá domácnost v jiné složce nesmí menu s osmi dospělými zmást ani být přepsána.
	var old_mgr = SaveGame.new(old_dir)
	DirAccess.make_dir_recursive_absolute(old_dir)
	var marker := FileAccess.open(old_dir + "/marker.txt", FileAccess.WRITE)
	marker.store_string("stará domácnost")
	marker.close()
	launched.clear()
	var m := _menu(_iso_overrides(save_dir))
	await get_tree().process_frame
	check(not m.has_autosave(), "na začátku žádná rozehraná větší domácnost")
	m._launch({"mode": "offline", "autoload": false})
	check(launched.size() == 1, "Nová hra spustí svět")
	var cfg: Dictionary = launched[0] if not launched.is_empty() else {}
	check(String(cfg.get("save_directory", "")) == save_dir, "svět dostane složku z menu")
	m.queue_free()
	await get_tree().process_frame
	var w := _world(cfg)
	await get_tree().process_frame
	check(w._eight_household_enabled, "svět běží s domácností osmi dospělých")
	var n_sims: int = w.sims.size()
	check(n_sims >= 8, "ve světě je větší domácnost (%d postav)" % n_sims)
	check(w._save_manager != null and String(w._save_manager.directory) == save_dir, "svět ukládá do složky z menu")
	var names := []
	for s in w.sims:
		if is_instance_valid(s):
			names.append(String(s.sim_name))
	names.sort()
	var sv: Dictionary = w.save_game("autosave")
	check(bool(sv.get("ok", false)), "autosave se zapsal", String(sv.get("reason", "")))
	# Návrat do menu: svět opouští strom, hodiny tikají dál.
	w.get_parent().queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	launched.clear()
	var m2 := _menu(_iso_overrides(save_dir))
	await get_tree().process_frame
	var cont := m2.find_child("Continue", true, false) as Button
	check(m2.has_autosave() and cont != null and cont.visible, "po návratu je vidět Pokračovat")
	if cont != null:
		cont.pressed.emit()
	check(launched.size() == 1 and bool(launched[0].get("autoload", false))
		and String(launched[0].get("save_directory", "")) == save_dir, "Pokračovat načte ze stejné složky")
	var cfg2: Dictionary = launched[0] if not launched.is_empty() else {}
	m2.queue_free()
	await get_tree().process_frame
	var w2 := _world(cfg2)
	await get_tree().process_frame
	var names2 := []
	for s in w2.sims:
		if is_instance_valid(s):
			names2.append(String(s.sim_name))
	names2.sort()
	check(names2 == names, "obnovena celá domácnost (%d → %d postav, stejná jména)" % [names.size(), names2.size()])
	check(String(w2._save_notice).begins_with("Hra obnovena"), "svět hlásí obnovení z uložení")
	w2.get_parent().queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check(FileAccess.file_exists(old_dir + "/marker.txt"), "složka staré malé domácnosti nedotčena")
	check(not old_mgr.load_slot("autosave").get("ok", false), "větší domácnost se do staré složky neuložila")
	# Malá domácnost (jiné menu) větší domácnost nevidí – oddělení zůstává.
	var small := _iso_overrides(old_dir)
	small["eight_member_household"] = false
	var m3 := _menu(small)
	await get_tree().process_frame
	check(not m3.has_autosave(), "menu malé domácnosti nenabízí Pokračovat do větší")
	m3.queue_free()
	await get_tree().process_frame


func _test_tick_after_exit() -> void:
	section("Tik hodin po odchodu světa ze stromu (návrat do menu)")
	var cfg := _iso_overrides(dir + "/tick")
	cfg["autosave"] = false
	cfg["mode"] = "offline"
	cfg["autoload"] = false
	var w := _world(cfg)
	await get_tree().process_frame
	var holder := w.get_parent()
	check(w.dynamics != null, "svět má dynamiku domácnosti")
	var catcher := ErrCatcher.new()
	OS.add_logger(catcher)
	push_error("menu_save_directory: kontrolní chyba zachytávače (očekávaná)")
	check(catcher.errors.size() == 1, "kontrola: zachytávač chyb opravdu chytá chyby")
	catcher.errors.clear()
	holder.remove_child(w)
	check(not w.is_inside_tree(), "svět je mimo strom")
	# Dřív: Invalid access to property 'multiplayer_peer' on a base object of type 'null instance'.
	w._on_time_advanced(1.0)
	clock.time_advanced.emit(1.0)
	OS.remove_logger(catcher)
	var errs: Array = Array(catcher.errors).slice(0, 3)
	check(catcher.errors.is_empty(), "tik hodin mimo strom bez chyby ve světě ani v postavách (%d)" % catcher.errors.size(),
		"; ".join(errs))
	var still := 0
	for sim in w.sims:
		if is_instance_valid(sim) and clock.time_advanced.is_connected(sim.sim_tick):
			still += 1
	check(not clock.time_advanced.is_connected(w._on_time_advanced) and still == 0,
		"svět i postavy jsou od autoloadu GameClock odpojené (%d postav zůstalo)" % still)
	check(is_instance_valid(w) and not w.is_inside_tree(), "svět po tiku dál existuje mimo strom")
	w.free()
	holder.queue_free()
	await get_tree().process_frame


func _rm_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)
