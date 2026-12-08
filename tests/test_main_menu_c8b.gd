extends "res://tests/test_base.gd"
## C8b (2. 12. 2026): doladění hlavního menu a přechodu menu → tvorba → hra.
## * škálování menu podle GameSettings.ui_scale (živě, meze, bez nafukování při opakování, tvorba se neškáluje dvakrát),
## * focus graf klávesnice a gamepadu (skutečné InputEventAction / InputEventJoypadButton přes Viewport.push_input),
## * „Upravit postavu…“ – poslední postava v tvorbě (offline i online, nastavení obsahu, potvrzení přepsání),
## * potvrzení tvorby počká na dostavění náhledu (čekání, zrušení úpravou, limit, žádné dvojí odeslání),
## * skutečná asynchronní stavba účesu v tvorbě z menu (náhled se nezasekne, čekání se změří),
## * ENet: server s vypnutými tématy odstraní traumata/predispozice a klientovi to oznámí; klient se skrytými
##   tématy se připojí k serveru s plnými tématy bez hlášky.
## Spuštění: godot_run scene=res://tests/test_main_menu_c8b.tscn

const Main := preload("res://main.gd")
const MainMenu := preload("res://scripts/ui/main_menu.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const CharacterCodec := preload("res://scripts/character/character_codec.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const ClothingWardrobe := preload("res://scripts/assets/clothing_wardrobe.gd")
const HairRig := preload("res://scripts/assets/hair_rig.gd")

var clock: Node
var settings: Node
var port := 0
var dir := ""
var launched: Array = []
var busy := false
## Diagnostika posledního potvrzení [čekání ms, vypršel limit] – čte se v signálu closed (panel se pak uvolní).
var diag: Array = [-2, false]


func _ready() -> void:
	watchdog_seconds = 300.0
	randomize()
	port = 29800 + randi() % 500
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	settings.set_value("warning_ack", true, false)
	ClothingWardrobe.async_load = false
	HairRig.async_build = false
	Main.household_override = []
	dir = "user://test-menu-c8b-" + str(OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _run() -> void:
	await _test_scale()
	await _test_focus_graph()
	await _test_edit_last()
	await _test_preview_wait()
	await _test_async_preview()
	await _test_hidden_mind_file()
	await _test_server_content_off()
	HairRig.async_build = false
	ClothingWardrobe.async_load = false
	settings.reset()
	_rm_dir(dir)
	finish("test_main_menu_c8b")


# ---------------------------------------------------------------- pomocníci

func _character(first: String, last := "", traumas := []) -> Dictionary:
	var d: Dictionary = CharacterData.create().to_dict()
	d["identity"]["first_name"] = first
	d["identity"]["last_name"] = last
	d["personality"]["traits"] = ["aktivni"]
	d["mind"]["traumas"] = traumas.duplicate()
	if not traumas.is_empty():
		d["mind"]["self_defectiveness"] = 0.6
	var r := Validator.validate(d, {"mode": "repair"})
	return r["data"]


func _write_last(code: String) -> void:
	var f := FileAccess.open(dir + "/last_character.lsc", FileAccess.WRITE)
	f.store_string(code)
	f.close()


func _menu(extra := {}) -> Control:
	var m := Control.new()
	m.set_script(MainMenu)
	m.save_directory = dir + "/saves"
	m.last_character_path = dir + "/last_character.lsc"
	m.show_first_run_warning = false
	m.enable_async_assets = false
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


func _nb(c: Control, prop: String) -> Node:
	var p: NodePath = c.get(prop)
	return c.get_node_or_null(p) if not p.is_empty() else null


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func _push_action(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	get_viewport().push_input(ev)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	get_viewport().push_input(up)


func _push_dpad(button: JoyButton) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = true
	get_viewport().push_input(ev)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	get_viewport().push_input(up)


func _track(cr: Control) -> void:
	diag = [-2, false]
	cr.closed.connect(func(_created: bool): diag = [cr.last_submit_wait_ms, cr.last_submit_timed_out])


func _free(n: Node) -> void:
	if is_instance_valid(n):
		n.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _branch(bname: String, cfg: Dictionary) -> Node3D:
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
	w.net_config = cfg
	holder.add_child(w)
	return w


func _iso(cfg: Dictionary) -> Dictionary:
	cfg["audio"] = false
	cfg["hud"] = false
	cfg["camera"] = false
	cfg["visuals"] = false
	cfg["server_persistence"] = false
	cfg["autosave"] = false
	cfg["reconnect_grace"] = 0.0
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


# ---------------------------------------------------------------- sekce

func _test_scale() -> void:
	section("Škálování menu podle GameSettings.ui_scale")
	settings.set_value("ui_scale", 1.0, false)
	var m := _menu()
	await get_tree().process_frame
	var title := m.find_child("Title", true, false) as Label
	var nav := _btn(m, "NewGame")
	check(is_equal_approx(m.ui_scale(), 1.0) and m.theme.default_font_size == MainMenu.BASE_FONT, "výchozí měřítko 1,0 a písmo 16 px")
	check(title.get_theme_font_size("font_size") == 40 and nav.custom_minimum_size.y >= 44.0, "nadpis 40 px, navigace ≥ 44 px")
	var t0 := Time.get_ticks_usec()
	settings.set_value("ui_scale", 1.4, false)
	var scale_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(is_equal_approx(m.ui_scale(), 1.4), "změna v Nastavení se v menu projeví hned")
	check(m.theme.default_font_size == 22 and title.get_theme_font_size("font_size") == 56, "1,4: písmo 22 px, nadpis 56 px")
	check(nav.custom_minimum_size.y >= 61.0 and nav.custom_minimum_size.x >= 336.0, "1,4: navigace větší i do šířky (%.0f×%.0f)" % [nav.custom_minimum_size.x, nav.custom_minimum_size.y])
	check(scale_ms < 60.0, "přeškálování menu je rychlé (%.1f ms)" % scale_ms)
	settings.set_value("ui_scale", 1.0, false)
	settings.set_value("ui_scale", 1.4, false)
	settings.set_value("ui_scale", 1.0, false)
	check(title.get_theme_font_size("font_size") == 40 and is_equal_approx(nav.custom_minimum_size.y, 44.0),
		"opakované přepínání nic nenafukuje (původní velikosti v meta)")
	check(is_equal_approx(m.set_ui_scale(9.0), MainMenu.SCALE_MAX) and is_equal_approx(m.set_ui_scale(0.1), MainMenu.SCALE_MIN),
		"měřítko omezeno na 0,8–1,6")
	check(is_equal_approx(m.set_ui_scale(NAN), 1.0) and is_equal_approx(m.set_ui_scale(INF), 1.0), "NaN/∞ → 1,0")
	m.set_ui_scale(0.8)
	var port_le := (m.find_child("Port", true, false) as SpinBox)
	check(port_le.custom_minimum_size.y >= 25.0 and _btn(m, "Join").custom_minimum_size.y >= 25.0,
		"i při 0,8 mají cíle aspoň %.0f px" % roundf(MainMenu.MIN_TARGET * 0.8))
	# Tvorba postavy má vlastní škálování (EditorShell) – menu ji nesmí škálovat podruhé.
	m.set_ui_scale(1.0)
	_btn(m, "NewGame").pressed.emit()
	_select(m.find_child("NewCharacterChoice", true, false) as OptionButton, MainMenu.CHAR_NEW)
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr: Control = m.creator()
	check(cr != null, "tvorba otevřená")
	if cr != null:
		settings.set_value("ui_scale", 1.3, false)
		var ctitle := cr.find_child("Title", true, false) as Label
		check(not ctitle.has_meta("_mm_font") and not cr.has_meta("_mm_min"), "menu tvorbu neškáluje (žádná meta menu v tvorbě)")
		check(ctitle.get_theme_font_size("font_size") == roundi(22 * 1.3) or ctitle.get_theme_font_size("font_size") == 22,
			"nadpis tvorby škáluje jen shell (%d px)" % ctitle.get_theme_font_size("font_size"))
		_btn(cr, "Cancel").pressed.emit()
	settings.set_value("ui_scale", 1.0, false)
	await _free(m)


func _test_focus_graph() -> void:
	section("Focus graf: klávesnice a gamepad bez myši")
	_write_last(CharacterCodec.encode_code(_character("Mira", "Nováková")))
	var m := _menu()
	await get_tree().process_frame
	await get_tree().process_frame
	var nav: Array = m.nav_buttons()
	check(nav.size() == 5 and (nav[0] as Button).name == "NewGame", "5 navigačních tlačítek bez Pokračovat (%d)" % nav.size())
	check(_focus() == nav[0], "po otevření má fokus první tlačítko")
	var first: Control = nav[0]
	var last: Control = nav[nav.size() - 1]
	check(_nb(last, "focus_neighbor_bottom") == first and _nb(first, "focus_neighbor_top") == last, "navigace nahoru/dolů cyklí")
	check(_nb(first, "focus_neighbor_left") == first, "← z navigace nikam neuteče")
	check(_nb(first, "focus_neighbor_right") == first, "Vítej nemá ovladatelný obsah → → zůstane na místě")
	# Skutečné vstupní události přes Viewport.
	_push_action("ui_down")
	await get_tree().process_frame
	check(_focus() == nav[1], "šipka dolů (ui_down) posune fokus", str(_focus()))
	_push_dpad(JOY_BUTTON_DPAD_UP)
	await get_tree().process_frame
	check(_focus() == nav[0], "D-pad nahoru (gamepad) posune fokus zpět", str(_focus()))
	_push_dpad(JOY_BUTTON_DPAD_UP)
	await get_tree().process_frame
	check(_focus() == last, "D-pad nahoru z prvního tlačítka skočí na poslední", str(_focus()))
	# Otevření stránky (ui_accept) přesune fokus do obsahu.
	first.grab_focus()
	_push_action("ui_accept")
	await get_tree().process_frame
	await get_tree().process_frame
	var choice := m.find_child("NewCharacterChoice", true, false) as OptionButton
	check(m.current_page() == "new" and _focus() == choice, "Enter/A na Nová hra otevře stránku a fokus je na volbě postavy", str(_focus()))
	var items: Array = m.page_focusables("new")
	check(items.size() >= 2 and items[0] == choice and items.has(_btn(m, "StartNew")), "stránka Nová hra: volba + Začít (%d prvků)" % items.size())
	for c in items:
		if _nb(c, "focus_neighbor_left") != first:
			check(false, "← z obsahu vede na tlačítko stránky (%s)" % c.name)
			break
	check(_nb(first, "focus_neighbor_right") == choice, "→ z Nová hra vede do obsahu stránky")
	_push_action("ui_down")
	await get_tree().process_frame
	check(_focus() == items[1], "ui_down uvnitř stránky jde na další prvek", str(_focus()))
	# Volba „poslední postava“ přidá Upravit postavu… do grafu.
	_select(choice, MainMenu.CHAR_LAST)
	items = m.page_focusables("new")
	check(items.has(_btn(m, "EditNew")), "„Upravit postavu…“ je v grafu, když je zvolená poslední postava")
	_select(choice, MainMenu.CHAR_CODE)
	items = m.page_focusables("new")
	check(items.has(m.find_child("NewCode", true, false)) and not items.has(_btn(m, "EditNew")), "pole kódu v grafu, Upravit ne")
	# Esc / B vrátí na Vítej a fokus na tlačítko stránky.
	_push_action("ui_cancel")
	await get_tree().process_frame
	check(m.current_page() == "home" and _focus() == first, "Esc/B vrátí na Vítej s fokusem na Nová hra", str(_focus()))
	# Stránka online: SpinBox portu přes vnitřní LineEdit, tlačítka.
	var online := _btn(m, "Online")
	online.grab_focus()
	online.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var oitems: Array = m.page_focusables("online")
	var port_le := (m.find_child("Port", true, false) as SpinBox).get_line_edit()
	check(_focus() == m.find_child("PlayerName", true, false), "online: fokus na jménu hráče", str(_focus()))
	check(oitems.has(port_le) and oitems.has(_btn(m, "Join")) and oitems.has(_btn(m, "Host")), "online: port (LineEdit SpinBoxu), Připojit, Hostovat v grafu")
	var dis := 0
	for c in oitems:
		if c is BaseButton and (c as BaseButton).disabled:
			dis += 1
	check(dis == 0, "zakázané prvky nejsou v grafu")
	check(_nb(oitems[oitems.size() - 1], "focus_next") == nav[0], "Tab z posledního prvku stránky jde na začátek navigace")
	# Výkon grafu.
	var t0 := Time.get_ticks_usec()
	for i in 20:
		m._wire_focus()
	check((Time.get_ticks_usec() - t0) / 20000.0 < 5.0, "stavba grafu < 5 ms (%.2f ms)" % ((Time.get_ticks_usec() - t0) / 20000.0))
	await _free(m)


func _test_edit_last() -> void:
	section("Upravit postavu…: poslední postava v tvorbě (offline, online, nastavení obsahu)")
	launched.clear()
	_write_last(CharacterCodec.encode_code(_character("Mira", "Nováková", ["rozchod"])))
	var m := _menu()
	await get_tree().process_frame
	_btn(m, "NewGame").pressed.emit()
	var choice := m.find_child("NewCharacterChoice", true, false) as OptionButton
	check(not _btn(m, "EditNew").visible, "bez volby poslední postavy není Upravit vidět")
	_select(choice, MainMenu.CHAR_LAST)
	check(_btn(m, "EditNew").visible, "s volbou poslední postavy je Upravit vidět")
	_btn(m, "EditNew").pressed.emit()
	await get_tree().process_frame
	var cr: Control = m.creator()
	check(cr != null and m.pending_mode() == "offline", "Upravit otevře tvorbu (offline)")
	if cr == null:
		await _free(m)
		return
	cr.preview_busy_override = func(): return false
	var d: Dictionary = cr._session.draft()
	check(String(d["identity"]["first_name"]) == "Mira" and String(d["identity"]["last_name"]) == "Nováková", "koncept = poslední postava")
	check((d["mind"]["traumas"] as Array) == ["rozchod"], "plná témata: těžká zkušenost se načte")
	check((cr.find_child("Title", true, false) as Label).text == "Upravit postavu" and _btn(cr, "CreateCharacter").text == "Uložit a hrát",
		"nadpis „Upravit postavu“, tlačítko „Uložit a hrát“")
	cr._first.text_changed.emit("Mirka")
	_btn(cr, "CreateCharacter").pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	check(launched.size() == 1 and String(launched[0]["mode"]) == "offline", "potvrzení spustí offline hru")
	if launched.size() == 1:
		var dec := CharacterCodec.decode_code(String(launched[0]["character"]), {"mode": "strict"})
		check(bool(dec["ok"]) and String(dec["data"]["identity"]["first_name"]) == "Mirka" and (dec["data"]["mind"]["traumas"] as Array) == ["rozchod"],
			"spuštěná postava nese úpravu i zachovaná data")
		check(FileAccess.get_file_as_string(dir + "/last_character.lsc").strip_edges() == String(launched[0]["character"]), "úprava přepsala poslední postavu")
	var label := ""
	for i in choice.item_count:
		if String(choice.get_item_metadata(i)) == MainMenu.CHAR_LAST:
			label = choice.get_item_text(i)
	check(label.find("Mirka") >= 0, "nabídka ukazuje nové jméno (%s)" % label)
	# Vypnutá témata: úprava nenačte traumata (opravný režim s aktuálním nastavením).
	launched.clear()
	settings.set_value("mental_health", "off", false)
	_select(choice, MainMenu.CHAR_LAST)
	check(_btn(m, "EditNew").visible, "po změně nastavení obsahu zůstane poslední postava k úpravě")
	_btn(m, "EditNew").pressed.emit()
	await get_tree().process_frame
	var cr2: Control = m.creator()
	if cr2 != null:
		var d2: Dictionary = cr2._session.draft()
		check((d2["mind"]["traumas"] as Array).is_empty() and is_zero_approx(float(d2["mind"]["self_defectiveness"])),
			"vypnutá témata: koncept nenese traumata ani vnitřní přesvědčení")
		_btn(cr2, "Cancel").pressed.emit()
		await get_tree().process_frame
	else:
		check(false, "tvorba při vypnutých tématech otevřená")
	check(launched.is_empty() and m.creator() == null, "Zrušit úpravu: nic se nespustí")
	settings.set_value("mental_health", "full", false)
	# Rozehraná domácnost: offline úprava vyžaduje stejné vědomé potvrzení jako Nová hra.
	m._has_autosave = true
	_btn(m, "EditNew").pressed.emit()
	await get_tree().process_frame
	check(m.creator() == null and (m.find_child("NewHint", true, false) as Label).text.find("potvrzení") >= 0,
		"s rozehranou hrou první stisk Upravit jen varuje")
	_btn(m, "EditNew").pressed.emit()
	check(m.creator() == null, "dvojklik se nepočítá")
	m._confirm_new_at -= 1000
	_btn(m, "EditNew").pressed.emit()
	await get_tree().process_frame
	check(m.creator() != null, "vědomý druhý stisk otevře úpravu")
	if m.creator() != null:
		_btn(m.creator(), "Cancel").pressed.emit()
		await get_tree().process_frame
	m._has_autosave = false
	# Online: volba hostovat / připojit se, kontrola adresy před otevřením.
	launched.clear()
	_btn(m, "Online").pressed.emit()
	var och := m.find_child("OnlineCharacterChoice", true, false) as OptionButton
	_select(och, MainMenu.CHAR_LAST)
	var mode_pick := m.find_child("EditOnlineMode", true, false) as OptionButton
	check(_btn(m, "EditOnline").visible and mode_pick.visible, "online: Upravit + volba hostovat/připojit")
	(m.find_child("Address", true, false) as LineEdit).text = "spatna adresa"
	_btn(m, "EditOnline").pressed.emit()
	await get_tree().process_frame
	check(m.creator() == null and (m.find_child("OnlineStatus", true, false) as Label).text != "",
		"klient se špatnou adresou: hláška, tvorba se neotevře")
	_select(mode_pick, "host")
	_btn(m, "EditOnline").pressed.emit()
	await get_tree().process_frame
	var cr3: Control = m.creator()
	check(cr3 != null and m.pending_mode() == "host" and _btn(cr3, "CreateCharacter").text == "Uložit a hostovat",
		"hostovat: tvorba s tlačítkem „Uložit a hostovat“ (adresa se nekontroluje)")
	if cr3 != null:
		cr3.preview_busy_override = func(): return false
		_btn(cr3, "CreateCharacter").pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
	check(launched.size() == 1 and String(launched[0]["mode"]) == "host" and String(launched[0]["name"]) == "Mirka",
		"spuštění hostitele s upravenou postavou (jméno hráče z postavy)")
	await _free(m)


func _test_preview_wait() -> void:
	section("Potvrzení počká na dostavění náhledu")
	launched.clear()
	var m := _menu({"preview_wait_max_ms": 400})
	await get_tree().process_frame
	_btn(m, "NewGame").pressed.emit()
	_select(m.find_child("NewCharacterChoice", true, false) as OptionButton, MainMenu.CHAR_NEW)
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr: Control = m.creator()
	if cr == null:
		check(false, "tvorba otevřená")
		await _free(m)
		return
	check(cr.wait_for_preview and cr.preview_wait_max_ms == 400, "tvorba z menu čeká na náhled (limit z menu)")
	busy = true
	cr.preview_busy_override = func(): return busy
	_track(cr)
	var create := _btn(cr, "CreateCharacter")
	create.pressed.emit()
	await get_tree().process_frame
	var status := cr.find_child("Status", true, false) as Label
	check(launched.is_empty() and cr.submit_pending() and create.disabled and status.text.find("Dokončuji") >= 0,
		"během stavby se nepotvrdí: čeká, tlačítko zašedlé, hláška")
	cr._on_create()
	check(cr.submit_pending(), "Ctrl+Enter během čekání nic nezdvojí")
	# Úprava během čekání odeslání zruší.
	cr._first.text_changed.emit("Jana")
	await get_tree().process_frame
	check(not cr.submit_pending() and not create.disabled and status.text.find("změnila") >= 0 and launched.is_empty(),
		"úprava během čekání odeslání zruší")
	# Náhled dostaví → potvrdí se samo.
	create.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	busy = false
	var done := await wait_until(func(): return launched.size() == 1, 2.0)
	check(done and diag[1] == false and int(diag[0]) >= 0, "po dostavění se potvrdí samo (%d ms)" % int(diag[0]))
	if done:
		check(String(CharacterCodec.decode_code(String(launched[0]["character"]), {})["data"]["identity"]["first_name"]) == "Jana",
			"potvrdí se aktuální koncept")
	await get_tree().process_frame
	# Limit: náhled se nedostaví → po limitu se potvrdí i tak.
	launched.clear()
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr2: Control = m.creator()
	if cr2 != null:
		busy = true
		cr2.preview_busy_override = func(): return busy
		_track(cr2)
		var t0 := Time.get_ticks_msec()
		_btn(cr2, "CreateCharacter").pressed.emit()
		var done2 := await wait_until(func(): return launched.size() == 1, 3.0)
		var waited := Time.get_ticks_msec() - t0
		check(done2 and diag[1] == true and waited >= 380 and waited < 2500, "po limitu se potvrdí i bez náhledu (%d ms)" % waited)
		busy = false
	else:
		check(false, "druhá tvorba otevřená")
	# Zrušit během čekání: nic se nespustí.
	launched.clear()
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr3: Control = m.creator()
	if cr3 != null:
		busy = true
		cr3.preview_busy_override = func(): return busy
		_btn(cr3, "CreateCharacter").pressed.emit()
		await get_tree().process_frame
		_btn(cr3, "Cancel").pressed.emit()
		await get_tree().create_timer(0.6).timeout
		check(launched.is_empty() and m.creator() == null, "Zrušit během čekání: nic se nespustí ani po limitu")
		busy = false
	# Herní panel (bez menu) dál potvrzuje hned.
	var defaults: Control = load("res://scripts/ui/character_creator_panel.gd").new()
	check(not defaults.wait_for_preview, "herní tvorba ve hře nečeká (výchozí false)")
	defaults.free()
	await _free(m)


func _test_async_preview() -> void:
	section("Skutečná asynchronní stavba účesu v tvorbě z menu")
	launched.clear()
	var m := _menu({"enable_async_assets": true})
	await get_tree().process_frame
	check(HairRig.async_build and ClothingWardrobe.async_load, "menu zapnulo asynchronní účesy i oblečení")
	_btn(m, "NewGame").pressed.emit()
	_select(m.find_child("NewCharacterChoice", true, false) as OptionButton, MainMenu.CHAR_NEW)
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr: Control = m.creator()
	if cr == null:
		check(false, "tvorba otevřená")
		await _free(m)
		return
	# Účes, který tenhle proces ještě nestavěl (jiný než výchozí).
	var hair := cr.find_child("HairStyle", true, false) as OptionButton
	var current := String(cr._session.draft()["hair"]["style"])
	var pick := -1
	for i in range(hair.item_count - 1, -1, -1):
		var sid := String(hair.get_item_metadata(i))
		if sid != current and sid != "" and not sid.contains("bald") and not sid.contains("hol"):
			pick = i
			break
	check(pick >= 0, "nalezen jiný účes (%s)" % (String(hair.get_item_metadata(pick)) if pick >= 0 else "-"))
	var t0 := Time.get_ticks_usec()
	hair.select(pick)
	hair.item_selected.emit(pick)
	var pick_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(pick_ms < 400.0, "změna účesu nezasekne náhled (%.0f ms)" % pick_ms)
	var picked_style := String(hair.get_item_metadata(pick))
	var was_busy: bool = cr.preview_busy()
	_track(cr)
	var t1 := Time.get_ticks_msec()
	_btn(cr, "CreateCharacter").pressed.emit()
	var ok := await wait_until(func(): return launched.size() == 1, 25.0)
	var total := Time.get_ticks_msec() - t1
	check(ok, "potvrzení proběhlo (náhled %s; čekání %d ms, celkem %d ms)" % ["se stavěl" if was_busy else "už byl hotový", int(diag[0]), total])
	if was_busy:
		check(int(diag[0]) >= 0 and diag[1] == false, "potvrzení počkalo na dostavění a stihlo se v limitu")
	if ok:
		var dec := CharacterCodec.decode_code(String(launched[0]["character"]), {"mode": "strict"})
		check(bool(dec["ok"]) and String(dec["data"]["hair"]["style"]) == picked_style, "kód nese vybraný účes")
	HairRig.async_build = false
	ClothingWardrobe.async_load = false
	await _free(m)


func _test_hidden_mind_file() -> void:
	section("Vypnutá témata: soubor poslední postavy si citlivá data stejné postavy ponechá (audit Gemini #3)")
	launched.clear()
	settings.set_value("mental_health", "full", false)
	var orig := _character("Olga", "Stará", ["rozchod", "sikana"])
	_write_last(CharacterCodec.encode_code(orig))
	settings.set_value("mental_health", "off", false)
	var m := _menu()
	await get_tree().process_frame
	_btn(m, "NewGame").pressed.emit()
	_select(m.find_child("NewCharacterChoice", true, false) as OptionButton, MainMenu.CHAR_LAST)
	_btn(m, "EditNew").pressed.emit()
	await get_tree().process_frame
	var cr: Control = m.creator()
	if cr == null:
		check(false, "úprava otevřená")
		await _free(m)
		return
	cr.preview_busy_override = func(): return false
	check((cr._session.draft()["mind"]["traumas"] as Array).is_empty(), "při vypnutých tématech je tvorba nenabízí ani nenačte")
	cr._nick.text_changed.emit("Olinka")
	_btn(cr, "CreateCharacter").pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	check(launched.size() == 1, "úprava potvrzena")
	if launched.size() == 1:
		var sent := CharacterCodec.decode_code(String(launched[0]["character"]), {"mode": "repair", "mental_health": "full"})
		check((sent["data"]["mind"]["traumas"] as Array).is_empty(), "do hry odchází kód bez těžkých zkušeností")
	var onfile := CharacterCodec.decode_code(FileAccess.get_file_as_string(dir + "/last_character.lsc").strip_edges(), {"mode": "strict", "mental_health": "full"})
	check(bool(onfile["ok"]) and String(onfile["data"]["identity"]["nickname"]) == "Olinka", "soubor nese úpravu (přezdívka)")
	check(bool(onfile["ok"]) and (onfile["data"]["mind"]["traumas"] as Array) == ["rozchod", "sikana"] and is_equal_approx(float(onfile["data"]["mind"]["self_defectiveness"]), 0.6),
		"soubor si ponechal hráčova citlivá data stejné postavy")
	check(m.last_character_code() == String(launched[0]["character"]) if launched.size() == 1 else false, "menu dál nabízí verzi bez citlivých dat")
	# Jiná postava (nová, jiné uid) nic nezdědí.
	launched.clear()
	_select(m.find_child("NewCharacterChoice", true, false) as OptionButton, MainMenu.CHAR_NEW)
	_btn(m, "StartNew").pressed.emit()
	await get_tree().process_frame
	var cr2: Control = m.creator()
	if cr2 != null:
		cr2.preview_busy_override = func(): return false
		_btn(cr2, "CreateCharacter").pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
	var onfile2 := CharacterCodec.decode_code(FileAccess.get_file_as_string(dir + "/last_character.lsc").strip_edges(), {"mode": "repair", "mental_health": "full"})
	check(launched.size() == 1 and bool(onfile2["ok"]) and String(onfile2["data"]["uid"]) != String(orig["uid"]) \
		and (onfile2["data"]["mind"]["traumas"] as Array).is_empty(), "nová postava cizí citlivá data nezdědí")
	settings.set_value("mental_health", "full", false)
	await _free(m)


func _test_server_content_off() -> void:
	section("ENet: server s vypnutými tématy oznámí odstranění; klient se skrytými tématy na plném serveru")
	settings.set_value("mental_health", "full", false)
	var heavy := CharacterCodec.encode_code(_character("Mira", "Nováková", ["rozchod"]))
	check(bool(CharacterCodec.decode_code(heavy, {"mode": "strict", "mental_health": "full"})["ok"]), "klientský kód s těžkou zkušeností je platný (plná témata)")
	settings.set_value("mental_health", "off", false)
	var host := _branch("HostOff", _iso({"mode": "host", "port": port, "name": "Hana", "character": "", "clock": clock, "autoload": false}))
	check(host.net.mode == NetSession.Mode.HOST, "hostitel s vypnutými tématy běží")
	var ca := _branch("ClientHeavy", _iso({"mode": "client", "address": "127.0.0.1", "port": port, "name": "", "character": heavy}))
	var notes_a: Array = []
	ca.net.notice.connect(func(t: String): notes_a.append(t))
	var welcomed := await wait_until(func(): return ca.net.my_sim != "", 8.0)
	check(welcomed, "klient s těžkou zkušeností přijat (témata se odstraní, ne odmítne)")
	await wait_until(func(): return not notes_a.is_empty(), 3.0)
	var got := false
	for t in notes_a:
		got = got or String(t).find("vypnutá témata duševního zdraví") >= 0
	check(got, "klient dostal srozumitelnou hlášku", str(notes_a))
	check(int(host.net.stats.get("characters_mind_stripped", 0)) == 1, "server odstranění započítal")
	var sa: Node = host._real_sim(ca.net.my_sim) if welcomed else null
	check(sa != null and is_zero_approx(float(sa.self_defectiveness_belief)), "na serveru postava nenese vnitřní přesvědčení z kódu")
	check(not NetSession.mind_stripped({"warnings": PackedStringArray(["identity.gender_custom: x"])}) \
		and NetSession.mind_stripped({"warnings": ["mind: x"]}), "mind_stripped pozná jen varování skupiny mind")
	# Klient bez citlivých dat (vytvořený se skrytými tématy) – žádná hláška.
	var light := CharacterCodec.encode_code(_character("Bea", "Lehká"))
	var cb := _branch("ClientLight", _iso({"mode": "client", "address": "127.0.0.1", "port": port, "name": "", "character": light}))
	var notes_b: Array = []
	cb.net.notice.connect(func(t: String): notes_b.append(t))
	check(await wait_until(func(): return cb.net.my_sim != "", 8.0), "klient bez citlivých dat přijat")
	await get_tree().create_timer(0.4).timeout
	var bad := false
	for t in notes_b:
		bad = bad or String(t).find("vypnutá témata") >= 0
	check(not bad and int(host.net.stats.get("characters_mind_stripped", 0)) == 1, "bez citlivých dat žádná hláška")
	# Opačně: server přepne na plná témata, klient se skrytými tématy (kód bez traumat) – přijat, bez hlášky.
	settings.set_value("mental_health", "full", false)
	var cc := _branch("ClientHidden", _iso({"mode": "client", "address": "127.0.0.1", "port": port, "name": "", "character": light}))
	var notes_c: Array = []
	cc.net.notice.connect(func(t: String): notes_c.append(t))
	var ok_c := await wait_until(func(): return cc.net.my_sim != "", 8.0)
	await get_tree().create_timer(0.3).timeout
	var bad_c := false
	for t in notes_c:
		bad_c = bad_c or String(t).find("vypnutá témata") >= 0
	check(ok_c and not bad_c, "klient se skrytými tématy na serveru s plnými tématy: přijat, bez hlášky")
	var sc: Node = host._real_sim(cc.net.my_sim) if ok_c else null
	check(sc != null and is_zero_approx(float(sc.self_defectiveness_belief)), "postava bez citlivých dat zůstane bez nich")
	# Soukromí: hláška jde jen dotčenému klientovi, ostatní ji nedostanou.
	var leaked := false
	for t in notes_b + notes_c:
		leaked = leaked or String(t).find("vypnutá témata") >= 0
	check(not leaked, "hláška o odstranění nedorazila jiným hráčům")
	await _cleanup([cc, cb, ca, host])
	settings.set_value("mental_health", "full", false)
