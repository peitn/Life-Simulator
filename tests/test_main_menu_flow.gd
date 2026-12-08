extends "res://tests/test_base.gd"
## C8a (1. 12. 2026): hlavní menu → tvorba postavy → hra.
## MainMenu (scripts/ui/main_menu.gd): stránky a navigace, Pokračovat jen s platným autosave, validace adresy,
## ověření kódu postavy (strict + nastavení obsahu), tvorba postavy v režimu submit (menu nic nespawnuje),
## poslední postava v user://, vložený kód, online konfigurace. Main.launch_config: offline hra s vlastní
## postavou, hostitel s vlastní postavou a skutečné ENet připojení klienta s vlastní postavou z menu.
## Soukromí spawnu (NetSession.public_spawn_data + loutky bez soukromých skupin), determinismus vzhledu
## (veřejný snapshot a podpis vizuálu – meshe, blend shapes, materiály – shodné na serveru i klientech), výkon.
## Spuštění: godot_run scene=res://tests/test_main_menu_flow.tscn

const Main := preload("res://main.gd")
const MainMenu := preload("res://scripts/ui/main_menu.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const CharacterCodec := preload("res://scripts/character/character_codec.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const ClothingWardrobe := preload("res://scripts/assets/clothing_wardrobe.gd")
const Protocol := preload("res://scripts/net/net_protocol.gd")

const PRIVATE_GROUPS := ["story", "mind"]

var clock: Node
var settings: Node
var port := 0
var dir := ""
var launched: Array = []


func _ready() -> void:
	watchdog_seconds = 300.0
	randomize()
	port = 29100 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	settings.set_value("warning_ack", true, false)
	ClothingWardrobe.async_load = false
	Main.household_override = []
	dir = "user://test-menu-" + str(OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _run() -> void:
	_test_should_open_menu()
	await _test_menu_basics()
	await _test_creator_flow()
	await _test_last_and_code()
	await _test_online_config()
	_test_spawn_whitelist()
	await _test_offline_launch_and_continue()
	await _test_multiplayer_launch()
	settings.reset()
	_rm_dir(dir)
	finish("test_main_menu_flow")


# ---------------------------------------------------------------- pomocníci

func _character(first: String, last := "", aspirations := ["kariera"], variant := false) -> Dictionary:
	var c: Resource = CharacterData.create()
	var d: Dictionary = c.to_dict()
	d["identity"]["first_name"] = first
	d["identity"]["last_name"] = last
	d["identity"]["nickname"] = "Mimi"
	d["personality"]["traits"] = ["aktivni"]
	var asp: Array = []
	for a in aspirations:
		if Schema.ASPIRATIONS.has(a):
			asp.append(a)
	d["personality"]["aspirations"] = asp
	d["story"]["backstory"] = "Vyrůstala u babičky, tohle je soukromé."
	d["body"]["height_cm"] = 171.0
	if variant:
		# Jiný vzhled: první spojité pole obličeje, kůže a těla k horní mezi (test netriviality podpisu).
		d["body"]["height_cm"] = 186.0
		for g in ["face", "skin", "body"]:
			for k in Schema.fields(g):
				var spec: Array = Schema.fields(g)[k]
				if spec[0] == "f" and k != "height_cm":
					d[g][k] = lerpf(float(spec[1]), float(spec[2]), 0.85)
					break
	var r := Validator.validate(d, {"mode": "repair"})
	return r["data"]


func _menu(extra := {}) -> Control:
	var m := Control.new()
	m.set_script(MainMenu)
	m.save_directory = dir + "/saves"
	m.last_character_path = dir + "/last_character.lsc"
	m.show_first_run_warning = false
	m.launch_hook = func(cfg: Dictionary): launched.append(cfg)
	for k in extra:
		m.set(k, extra[k])
	add_child(m)
	return m


func _btn(root: Node, node_name: String) -> Button:
	return root.find_child(node_name, true, false) as Button


func _select(o: OptionButton, meta: String) -> bool:
	for i in o.item_count:
		if String(o.get_item_metadata(i)) == meta:
			o.select(i)
			o.item_selected.emit(i)
			return true
	return false


func _branch(bname: String, cfg: Dictionary, via_launch := false) -> Node3D:
	var holder := Node.new()
	holder.name = bname
	add_child(holder)
	get_tree().set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	if cfg.get("mode", "") == "client":
		var c := Node.new()
		c.set_script(GameClockScript)
		c.name = "Clock"
		holder.add_child(c)
		cfg["clock"] = c
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "World"
	if via_launch:
		Main.launch_config = cfg
	else:
		w.net_config = cfg
	holder.add_child(w)
	return w


## Izolace skutečné hry v testu: bez zvuku, HUD, kamery a denního cyklu, ukládání jen do testovacích složek.
func _iso(cfg: Dictionary) -> Dictionary:
	cfg["audio"] = false
	cfg["hud"] = false
	cfg["camera"] = false
	cfg["visuals"] = false
	cfg["server_persistence"] = false
	cfg["autosave"] = false
	cfg["reconnect_grace"] = 0.0
	if not cfg.has("save_directory"):
		cfg["save_directory"] = dir + "/saves"
	return cfg


func _cleanup(worlds: Array) -> void:
	for w in worlds:
		if is_instance_valid(w):
			if w.net != null and w.net.has_method("shutdown"):
				w.net.shutdown()
			w.get_parent().queue_free()
	await get_tree().process_frame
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


## Podpis vzhledu postavy: každý MeshInstance3D (mesh, počet ploch, hodnoty morfů vzhledu, barvy/parametry
## materiálů). Výrazy tváře/mrkání (ex_*) a indikátor nálady jsou okamžitý stav, ne vzhled – vynechány.
## Jména uzlů s automatickým @číslem se normalizují; výsledek je seřazený seznam řetězců.
func _visual_sig(root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	if root == null:
		return out
	var re := RegEx.new()
	re.compile("@[A-Za-z0-9_]*@?[0-9]*")
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.push_back(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		# Indikátor nálady nad hlavou (barva podle aktuální nálady) je stav, ne vzhled.
		if mi.get_parent() == root and mi.mesh is SphereMesh:
			continue
		var parts := PackedStringArray()
		parts.append(re.sub(str(root.get_path_to(mi)), "@", true))
		parts.append(mi.mesh.resource_path.get_file())
		parts.append(str(mi.mesh.get_surface_count()))
		parts.append(str(mi.visible))
		if mi.mesh is ArrayMesh:
			var am := mi.mesh as ArrayMesh
			for i in am.get_blend_shape_count():
				# ex_* = výrazy tváře a mrkání (okamžitá emoce/animace), ne vzhled postavy.
				var bn := String(am.get_blend_shape_name(i))
				if bn.begins_with("ex_"):
					continue
				parts.append("%s=%.4f" % [bn, mi.get_blend_shape_value(i)])
		for i in mi.get_surface_override_material_count():
			parts.append(_mat_sig(mi.get_surface_override_material(i)))
		parts.append(_mat_sig(mi.material_override))
		out.append("|".join(parts))
	out.sort()
	return out


func _sig_diff(x: PackedStringArray, y: PackedStringArray) -> String:
	var parts := PackedStringArray()
	for i in mini(x.size(), y.size()):
		if x[i] != y[i]:
			var xa := x[i].split("|")
			var ya := y[i].split("|")
			var cols := PackedStringArray()
			for j in mini(xa.size(), ya.size()):
				if xa[j] != ya[j]:
					cols.append("#%d %s≠%s" % [j, xa[j].substr(0, 90), ya[j].substr(0, 90)])
			parts.append(xa[0] + ": " + "; ".join(cols.slice(0, 4)))
	return " || ".join(parts.slice(0, 6))


func _mat_sig(m: Material) -> String:
	if m == null:
		return "-"
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		return "S%s/%.3f/%.3f" % [sm.albedo_color.to_html(), sm.roughness, sm.metallic]
	if m is ShaderMaterial:
		var sh := m as ShaderMaterial
		var vals := PackedStringArray()
		if sh.shader != null:
			for u in sh.shader.get_shader_uniform_list():
				var v = sh.get_shader_parameter(String(u["name"]))
				if typeof(v) in [TYPE_FLOAT, TYPE_INT, TYPE_COLOR, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_BOOL]:
					vals.append("%s=%s" % [u["name"], _round(v)])
		return "H" + ",".join(vals)
	return m.get_class()


func _round(v) -> String:
	match typeof(v):
		TYPE_FLOAT:
			return "%.4f" % v
		TYPE_COLOR:
			return "%.4f,%.4f,%.4f,%.4f" % [v.r, v.g, v.b, v.a]
		TYPE_VECTOR3:
			return "%.4f,%.4f,%.4f" % [v.x, v.y, v.z]
		_:
			return str(v)


func _private_free(look: Dictionary) -> bool:
	for g in PRIVATE_GROUPS:
		if look.has(g):
			return false
	if typeof(look.get("personality")) == TYPE_DICTIONARY:
		for k in look["personality"]:
			if not Schema.is_public("personality", String(k)):
				return false
	if typeof(look.get("identity")) == TYPE_DICTIONARY:
		for k in look["identity"]:
			if not Schema.is_public("identity", String(k)):
				return false
	return not look.has("uid")


# ---------------------------------------------------------------- sekce

func _test_should_open_menu() -> void:
	section("Přesměrování do menu jen ve skutečném okně")
	var w := Node3D.new()
	w.set_script(Main)
	check(not w.should_open_menu(), "uzel mimo strom menu neotevře")
	w.net_config = {"mode": "offline"}
	check(not w.should_open_menu(), "s net_config (testy) se menu neotevře")
	w.free()
	check(DisplayServer.get_name() == "headless" and Main.menu_enabled, "headless: menu se nikdy neotevře (should_open_menu kontroluje DisplayServer)")
	check(ResourceLoader.exists(Main.MENU_SCENE), "scéna hlavního menu existuje")
	var packed := load(Main.MENU_SCENE) as PackedScene
	var inst: Node = packed.instantiate() if packed != null else null
	check(inst != null and inst.get_script() == MainMenu, "scéna menu používá MainMenu")
	if inst != null:
		inst.free()
	for flag in ["--server", "--join", "--test", "--character", "--no-menu", "--host"]:
		check(Main.DIRECT_START_FLAGS.has(flag), "argument %s spouští hru přímo" % flag)


func _test_menu_basics() -> void:
	section("Menu: stránky, navigace, Pokračovat bez uložení, adresa")
	var t0 := Time.get_ticks_usec()
	var m := _menu()
	await get_tree().process_frame
	var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(build_ms < 400.0, "menu se postaví rychle (%.1f ms)" % build_ms)
	check(m.current_page() == "home", "výchozí stránka Vítej")
	check(not m.has_autosave() and not _btn(m, "Continue").visible, "bez uložené hry není Pokračovat vidět")
	for n in ["NewGame", "Online", "Settings", "Help", "Quit"]:
		check(_btn(m, n) != null and _btn(m, n).visible, "tlačítko %s" % n)
	_btn(m, "Help").pressed.emit()
	check(m.current_page() == "help", "stránka pomoci")
	var help_text := ""
	for l in m.find_children("*", "Label", true, false):
		help_text += (l as Label).text + "\n"
	check(help_text.find("116 123") >= 0 and help_text.find("findahelpline") >= 0, "krizová linka 116 123 a findahelpline.com v menu")
	check(_btn(m, "OpenHelpline") != null, "tlačítko pro otevření findahelpline.com")
	# Esc vrací na Vítej.
	var ev := InputEventAction.new()
	ev.action = "ui_cancel"
	ev.pressed = true
	m._unhandled_input(ev)
	check(m.current_page() == "home", "Esc (ui_cancel) vrací na úvodní stránku")
	_btn(m, "Continue").pressed.emit()
	check(launched.is_empty(), "Pokračovat bez uložení nic nespustí")
	# Adresa serveru.
	check(MainMenu.address_problem("") != "", "prázdná adresa odmítnuta")
	check(MainMenu.address_problem("a b") != "", "mezera v adrese odmítnuta")
	check(MainMenu.address_problem("x".repeat(300)) != "", "příliš dlouhá adresa odmítnuta")
	check(MainMenu.address_problem("evil" + char(0x202E) + "moc.lan") != "", "bidi řídicí znak v adrese odmítnut")
	check(MainMenu.address_problem("192.168.0.10") == "" and MainMenu.address_problem("::1") == "" \
		and MainMenu.address_problem("hra.example.cz") == "", "IPv4, IPv6 a hostname projdou")
	# Ověření kódů.
	check(not bool(m.check_code("nesmysl")["ok"]), "nesmyslný kód odmítnut")
	check(not bool(m.check_code("LSC1" + "A".repeat(9000) + ".00000000")["ok"]), "příliš dlouhý kód odmítnut")
	var good := CharacterCodec.encode_code(_character("Mira"))
	var bad := good.substr(0, good.length() - 1) + ("0" if not good.ends_with("0") else "1")
	check(not bool(m.check_code(bad)["ok"]), "kód s poškozeným kontrolním součtem odmítnut")
	check(bool(m.check_code(good)["ok"]), "platný kód projde")
	m.queue_free()
	await get_tree().process_frame


func _test_creator_flow() -> void:
	section("Nová hra → tvorba postavy → spuštění (menu postavu nespawnuje)")
	launched.clear()
	var m := _menu()
	await get_tree().process_frame
	_btn(m, "NewGame").pressed.emit()
	check(m.current_page() == "new", "stránka Nová hra")
	var choice := m.find_child("NewCharacterChoice", true, false) as OptionButton
	check(choice != null and _select(choice, MainMenu.CHAR_NEW), "volba Vytvořit novou postavu")
	check(_btn(m, "StartNew").text.begins_with("Vytvořit"), "tlačítko říká, že se otevře tvorba")
	var t0 := Time.get_ticks_usec()
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr: Control = m.creator()
	var open_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(cr != null and cr.submit_handler.is_valid(), "tvorba postavy otevřená v režimu menu (%.0f ms)" % open_ms)
	check(open_ms < 6000.0, "tvorba se otevře do 6 s i se 3D náhledem (%.0f ms)" % open_ms)
	if cr == null:
		m.queue_free()
		return
	var create := _btn(cr, "CreateCharacter")
	check(create != null and create.text == "Vytvořit a hrát", "potvrzovací tlačítko „Vytvořit a hrát“")
	var title := cr.find_child("Title", true, false) as Label
	check(title != null and title.text == "Vytvořit postavu", "nadpis bez „offline“ z herního panelu")
	# Neplatné jméno → stav s chybou, nic se nespustí, panel zůstane.
	cr._first.text_changed.emit("")
	create.pressed.emit()
	await get_tree().process_frame
	var status := cr.find_child("Status", true, false) as Label
	check(launched.is_empty() and is_instance_valid(cr) and status != null and status.text.find("nelze") >= 0,
		"prázdné jméno: chyba ve stavu, nic se nespustí", status.text if status != null else "")
	cr._first.text_changed.emit("Mira")
	cr._last.text_changed.emit("Nováková")
	var closed_with: Array = []
	cr.closed.connect(func(created: bool): closed_with.append(created))
	create.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	check(closed_with == [true] and not is_instance_valid(cr), "tvorba se po potvrzení zavřela (closed=true)")
	check(launched.size() == 1, "spuštění vyžádáno právě jednou")
	if launched.is_empty():
		m.queue_free()
		return
	var cfg: Dictionary = launched[0]
	check(String(cfg["mode"]) == "offline" and cfg.get("autoload") == false and bool(cfg.get("from_menu")),
		"offline, bez načtení staré domácnosti, z menu")
	check(String(cfg.get("save_directory", "")) == dir + "/saves", "nová hra ukládá tam, kde menu hledá Pokračovat")
	var dec := CharacterCodec.decode_code(String(cfg["character"]), {"mode": "strict", "mental_health": settings.mental_health_mode()})
	check(bool(dec["ok"]) and String(dec["data"]["identity"]["first_name"]) == "Mira" \
		and String(dec["data"]["identity"]["last_name"]) == "Nováková", "kód postavy projde striktní validací serveru a nese jméno")
	check(FileAccess.file_exists(dir + "/last_character.lsc") \
		and FileAccess.get_file_as_string(dir + "/last_character.lsc").strip_edges() == String(cfg["character"]),
		"poslední postava uložena lokálně")
	check(get_tree().current_scene == null or get_tree().current_scene.get_script() != Main, "menu samo hru nespustilo (jen launch_hook)")
	# Zrušení tvorby: closed(false), nic se nespustí.
	launched.clear()
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr2: Control = m.creator()
	var closed2: Array = []
	if cr2 != null:
		cr2.closed.connect(func(created: bool): closed2.append(created))
		_btn(cr2, "Cancel").pressed.emit()
	await get_tree().process_frame
	check(closed2 == [false] and launched.is_empty() and m.creator() == null, "Zrušit: nic se nespustí, menu zůstane")
	m.queue_free()
	await get_tree().process_frame


func _test_last_and_code() -> void:
	section("Poslední postava, vložený kód, nastavení obsahu")
	launched.clear()
	var m := _menu()
	await get_tree().process_frame
	check(m.last_character_code() != "", "menu si pamatuje poslední postavu")
	var choice := m.find_child("NewCharacterChoice", true, false) as OptionButton
	var has_last := false
	for i in choice.item_count:
		if String(choice.get_item_metadata(i)) == MainMenu.CHAR_LAST:
			has_last = choice.get_item_text(i).find("Mira Nováková") >= 0
	check(has_last, "volba „Poslední vlastní postava: Mira Nováková“")
	_btn(m, "NewGame").pressed.emit()
	_select(choice, MainMenu.CHAR_LAST)
	_btn(m, "StartNew").pressed.emit()
	check(launched.size() == 1 and String(launched[0]["character"]) == m.last_character_code(), "start s poslední postavou")
	# Vložený kód: neplatný → hláška, platný → start a stane se poslední postavou.
	launched.clear()
	_select(choice, MainMenu.CHAR_CODE)
	var box := m.find_child("NewCode", true, false) as TextEdit
	check(box.visible, "pole pro kód se ukáže")
	box.text = "LSC1-tohle-neni-postava"
	_btn(m, "StartNew").pressed.emit()
	var hint := m.find_child("NewHint", true, false) as Label
	check(launched.is_empty() and hint.text.find("Kód postavy nejde použít") >= 0, "neplatný kód: hláška, žádný start")
	var other := CharacterCodec.encode_code(_character("Tomáš", "Vrba"))
	box.text = other.substr(0, 40) + "\n" + other.substr(40)   # zalomení při kopírování z chatu
	_btn(m, "StartNew").pressed.emit()
	check(launched.size() == 1 and bool(CharacterCodec.decode_code(String(launched[0]["character"]), {"mode": "strict"})["ok"]),
		"platný kód (i zalomený) spustí hru")
	m.queue_free()
	await get_tree().process_frame
	var m2 := _menu()
	await get_tree().process_frame
	check(String(CharacterCodec.decode_code(m2.last_character_code(), {})["data"]["identity"]["first_name"]) == "Tomáš",
		"vložený kód se stal poslední postavou")
	m2.queue_free()
	# Poškozený soubor poslední postavy → volba zmizí, nic nespadne.
	var f := FileAccess.open(dir + "/last_character.lsc", FileAccess.WRITE)
	f.store_string("LSC1poskozene.zzzzzzzz")
	f.close()
	var m3 := _menu()
	await get_tree().process_frame
	var ch3 := m3.find_child("NewCharacterChoice", true, false) as OptionButton
	var listed := false
	for i in ch3.item_count:
		listed = listed or String(ch3.get_item_metadata(i)) == MainMenu.CHAR_LAST
	check(m3.last_character_code() == "" and not listed, "poškozený soubor poslední postavy se ignoruje")
	m3.queue_free()
	# Nastavení obsahu: při vypnutých tématech duševního zdraví kód z menu nenese predispozice ani traumata.
	settings.set_value("mental_health", "off", false)
	var m4 := _menu()
	await get_tree().process_frame
	var r: Dictionary = m4.check_code(CharacterCodec.encode_code(_character("Eva")))
	var mind: Dictionary = r.get("data", {}).get("mind", {})
	var clean := true
	for k in ["traumas", "predispositions"]:
		var v = mind.get(k)
		if v != null and (typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY) and not v.is_empty():
			clean = false
	check(bool(r["ok"]) and clean and bool(Validator.validate(r["data"], {"mode": "strict", "mental_health": "off"})["ok"]),
		"vypnutá témata: kód projde strict(off) a nenese traumata ani predispozice")
	m4.queue_free()
	settings.set_value("mental_health", "full", false)
	await get_tree().process_frame
	# Obnovit platnou poslední postavu pro další sekce.
	f = FileAccess.open(dir + "/last_character.lsc", FileAccess.WRITE)
	f.store_string(CharacterCodec.encode_code(_character("Mira", "Nováková")))
	f.close()


func _test_online_config() -> void:
	section("Hrát s ostatními: validace a konfigurace")
	launched.clear()
	var m := _menu()
	await get_tree().process_frame
	_btn(m, "Online").pressed.emit()
	var addr := m.find_child("Address", true, false) as LineEdit
	var status := m.find_child("OnlineStatus", true, false) as Label
	var choice := m.find_child("OnlineCharacterChoice", true, false) as OptionButton
	(m.find_child("Port", true, false) as SpinBox).value = 25001
	addr.text = ""
	_btn(m, "Join").pressed.emit()
	check(launched.is_empty() and status.text != "", "prázdná adresa: hláška, žádné připojení")
	addr.text = "127.0.0.1"
	_select(choice, MainMenu.CHAR_LAST)
	(m.find_child("PlayerName", true, false) as LineEdit).text = ""
	_btn(m, "Join").pressed.emit()
	check(launched.size() == 1, "připojení s poslední postavou")
	if launched.size() == 1:
		var c: Dictionary = launched[0]
		check(String(c["mode"]) == "client" and String(c["address"]) == "127.0.0.1" and int(c["port"]) == 25001,
			"klient: adresa a port")
		check(String(c["name"]) == "Mira", "jméno hráče = křestní jméno postavy, když pole zůstane prázdné")
		check(not c.has("save_directory") and not c.has("autoload"), "klient neřeší offline uložení")
	launched.clear()
	(m.find_child("PlayerName", true, false) as LineEdit).text = "  Kuba" + char(7) + "  "
	_select(choice, MainMenu.CHAR_HOUSEHOLD)
	_btn(m, "Host").pressed.emit()
	check(launched.size() == 1 and String(launched[0]["mode"]) == "host" and String(launched[0]["character"]) == "" \
		and String(launched[0]["name"]) == Protocol.sanitize_name("  Kuba" + char(7) + "  "),
		"hostitel bez vlastní postavy, jméno hráče sanitizované")
	m.queue_free()
	await get_tree().process_frame


func _test_spawn_whitelist() -> void:
	section("Soukromí spawnu: bílá listina spawn dat")
	var full := _character("Ola")
	var d := {"name": "Ola", "grammar": "f", "traits": ["aktivni"], "look": full, "pos": Vector3.ONE, "seed": 7,
		"node_name": "Ola", "mind": full["mind"], "story": full["story"], "uid": "x", "aspirations": ["kariera"]}
	var out: Dictionary = NetSession.public_spawn_data(d)
	check(not out.has("mind") and not out.has("story") and not out.has("uid") and not out.has("aspirations"),
		"mysl, příběh, uid ani aspirace z dat spawnu neodejdou")
	check(_private_free(out["look"]), "plná data postavy v `look` se zúží na veřejný snapshot")
	check(out["traits"] == ["aktivni"] and out["name"] == "Ola" and out["seed"] == 7, "veřejné klíče zůstanou")
	d["traits"] = ["aktivni", "neexistujici_rys", 7, "aktivni"]
	check(NetSession.public_spawn_data(d)["traits"] == ["aktivni"], "rysy jen jako známá id bez duplicit")
	d["look"]["personality"]["aspirations"] = ["kariera"]
	check(not (NetSession.public_spawn_data(d)["look"]["personality"] as Dictionary).has("aspirations"), "aspirace z look odstraněny")


func _test_offline_launch_and_continue() -> void:
	section("Main.launch_config: offline hra s vlastní postavou, uložení, Pokračovat")
	var code := CharacterCodec.encode_code(_character("Mira", "Nováková", ["kariera"]))
	var t0 := Time.get_ticks_usec()
	var w := _branch("OfflineLaunch", _iso({"mode": "offline", "character": code, "autoload": false, "from_menu": true}), true)
	var ready_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(Main.launch_config.is_empty() and w.launched_from_menu, "hra spotřebovala launch_config z menu")
	check(not w.should_open_menu(), "spuštěná hra se do menu nepřesměruje")
	var own: Node = null
	for s in w.sims:
		if is_instance_valid(s) and String(s.name).begins_with("Ja_"):
			own = s
	check(own != null and w.get_selected_sim() == own, "vlastní postava ve hře a vybraná (%.0f ms)" % ready_ms)
	check(w.sims.size() >= 4, "domácnost + vlastní postava (%d)" % w.sims.size())
	if own != null:
		check(String(own.sim_name) == "Mira Nováková" and own.aspirations == ["kariera"], "jméno a soukromé aspirace na autoritě")
		check(String(own.first_name()) == "Mira", "křestní jméno z CharacterData")
	var sv: Dictionary = w.save_game("autosave")
	check(bool(sv.get("ok", false)), "hra se uloží (pro Pokračovat)", String(sv.get("reason", "")))
	await _cleanup([w])
	launched.clear()
	var m := _menu()
	await get_tree().process_frame
	check(m.has_autosave() and _btn(m, "Continue").visible, "s uloženou hrou je Pokračovat vidět")
	_btn(m, "Continue").pressed.emit()
	check(launched.size() == 1 and launched[0]["autoload"] == true and String(launched[0]["save_directory"]) == dir + "/saves",
		"Pokračovat načte autosave ze správné složky")
	var cfg: Dictionary = launched[0] if not launched.is_empty() else {}
	m.queue_free()
	await get_tree().process_frame
	# Nová hra s rozehranou domácností vyžaduje potvrzení.
	launched.clear()
	var m2 := _menu()
	await get_tree().process_frame
	_btn(m2, "NewGame").pressed.emit()
	_select(m2.find_child("NewCharacterChoice", true, false) as OptionButton, MainMenu.CHAR_HOUSEHOLD)
	_btn(m2, "StartNew").pressed.emit()
	var hint := m2.find_child("NewHint", true, false) as Label
	check(launched.is_empty() and hint.text.find("potvrzení") >= 0, "první stisk Nové hry jen varuje před přepsáním")
	_btn(m2, "StartNew").pressed.emit()
	check(launched.is_empty(), "okamžitý druhý stisk (dvojklik) se jako potvrzení nepočítá")
	m2._confirm_new_at -= MainMenu.CONFIRM_MAX_MS + 1000
	_btn(m2, "StartNew").pressed.emit()
	check(launched.is_empty(), "po vypršení potvrzení se znovu jen varuje")
	m2._confirm_new_at -= 1000
	_btn(m2, "StartNew").pressed.emit()
	check(launched.size() == 1 and launched[0]["autoload"] == false, "vědomý druhý stisk začne novou domácnost")
	m2.queue_free()
	await get_tree().process_frame
	# Pokračovat skutečně obnoví domácnost s vlastní postavou.
	if not cfg.is_empty():
		var w2 := _branch("ContinueLaunch", _iso(cfg.duplicate()), true)
		var found := false
		for s in w2.sims:
			found = found or (is_instance_valid(s) and String(s.sim_name) == "Mira Nováková")
		check(found, "Pokračovat obnoví uloženou domácnost i s vlastní postavou")
		await _cleanup([w2])


func _test_multiplayer_launch() -> void:
	section("ENet z menu: hostitel s vlastní postavou, klient s vlastní postavou, soukromí, determinismus")
	var host_code := CharacterCodec.encode_code(_character("Hana", "Malá", ["kariera"], true))
	var host := _branch("HostLaunch", _iso({"mode": "host", "port": port, "name": "Hana", "character": host_code,
		"clock": clock, "from_menu": true, "autoload": false}), true)
	check(host.net.mode == NetSession.Mode.HOST and host.launched_from_menu, "hostitel spuštěný z menu")
	var hs: Node = host._real_sim(host.net.my_sim)
	check(hs != null and String(hs.sim_name) == "Hana Malá" and hs.aspirations == ["kariera"], "hostitel hraje svou postavu")
	var cl_code := CharacterCodec.encode_code(_character("Mira", "Nováková", ["rodina"] if Schema.ASPIRATIONS.has("rodina") else []))
	var code_uid := String(CharacterCodec.decode_code(cl_code, {})["data"]["uid"])
	var t0 := Time.get_ticks_usec()
	var ca := _branch("ClientLaunch", _iso({"mode": "client", "address": "127.0.0.1", "port": port, "name": "",
		"character": cl_code, "from_menu": true}), true)
	check(ca.launched_from_menu, "klient spuštěný z menu")
	var welcomed := await wait_until(func(): return ca.net.my_sim != "", 8.0)
	var join_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(welcomed, "klient přivítán (%.0f ms)" % join_ms)
	check(welcomed and join_ms < 8000.0, "vstup do hry pod 8 s")
	var sa: Node = host._real_sim(ca.net.my_sim) if welcomed else null
	check(sa != null and String(sa.sim_name) == "Mira Nováková" and bool(sa.get_meta("player_character", false)),
		"server spawnul vlastní postavu klienta")
	if sa == null:
		await _cleanup([ca, host])
		return
	check(String(sa.get_meta("character_uid", "")) != code_uid and String(sa.get_meta("character_uid", "")).length() > 0,
		"server přidělil vlastní uid (uid z kódu se ignoruje)")
	var cb := _branch("ClientB", _iso({"mode": "client", "address": "127.0.0.1", "port": port, "name": "Bea", "character": ""}))
	check(await wait_until(func(): return cb.net.my_sim != "", 8.0), "druhý klient bez vlastní postavy přivítán")
	var pa_own: Node = null
	var pa_b: Node = null
	var ph_b: Node = null
	if await wait_until(func(): return ca.find_sim(String(sa.name)) != null and cb.find_sim(String(sa.name)) != null \
			and cb.find_sim(String(hs.name)) != null, 6.0):
		pa_own = ca.find_sim(String(sa.name))
		pa_b = cb.find_sim(String(sa.name))
		ph_b = cb.find_sim(String(hs.name))
	check(pa_own != null and pa_b != null and ph_b != null, "loutky postav na obou klientech")
	if pa_b == null:
		await _cleanup([cb, ca, host])
		return
	# Soukromí: loutky nesou jen veřejný snapshot (bez příběhu, mysli, aspirací, orientace, uid).
	check(_private_free(pa_b.look) and _private_free(ph_b.look) and _private_free(pa_own.look),
		"loutky (cizí i vlastní) nemají soukromé skupiny ani pole")
	check(String(pa_b.look["identity"]["first_name"]) == "Mira" and not (pa_b.look["identity"] as Dictionary).has("gender_identity"),
		"cizí klient zná jméno, ne genderovou identitu")
	check(not pa_b.has_private and pa_b.net_detail.is_empty(), "cizí klient nedostal soukromý detail postavy")
	var got_private := await wait_until(func(): return pa_own.has_private, 4.0)
	check(got_private and not ph_b.has_private, "soukromý detail jen vlastníkovi")
	# Determinismus vzhledu: veřejný snapshot a podpis vykreslení shodné na serveru i obou klientech.
	check(JSON.stringify(sa.look, "", true) == JSON.stringify(pa_b.look, "", true)
		and JSON.stringify(pa_b.look, "", true) == JSON.stringify(pa_own.look, "", true), "veřejný snapshot shodný na 3 peerech")
	var sig_s := _visual_sig(sa.get("visual"))
	var sig_a := _visual_sig(pa_own.get("visual"))
	var sig_b := _visual_sig(pa_b.get("visual"))
	check(sig_s.size() > 0, "vizuál postavy má meshe (%d)" % sig_s.size())
	check(sig_s == sig_a and sig_a == sig_b, "podpis vykreslení (meshe, blend shapes, materiály) shodný na 3 peerech",
		_sig_diff(sig_s, sig_b))
	var hsig := _visual_sig(hs.get("visual"))
	check(hsig.size() > 0 and hsig == _visual_sig(ph_b.get("visual")), "hostitelova postava vypadá u klienta stejně")
	check(sig_s != hsig, "dvě různé postavy mají různý podpis (test není triviální)")
	# Neplatný kód z menu by server odmítl – menu ho proto ověřuje stejně (strict) předem.
	var junk := cl_code.substr(0, cl_code.length() - 3) + "zzz"
	check(not bool(host.net.validate_character_code(junk)["ok"]), "server odmítne poškozený kód")
	await _cleanup([cb, ca, host])
