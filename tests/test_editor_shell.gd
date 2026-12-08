extends "res://tests/test_base.gd"
## C6a – sdílený shell editoru postavy (záložky, ZÁKLAD/POKROČILÉ, klávesnice/gamepad, škálování UI, 320 px).
## Ověřuje: nastavení ui_scale/editor_advanced (validace), rozmístění všech ovládacích prvků tvorby i úpravy
## do správných záložek, přepínání záložek klávesnicí a gamepadem (včetně blokace překryvným oknem),
## cyklus klávesy Tab nikdy nevstoupí do skryté záložky a projde všechny prvky aktuální záložky,
## posuvníky z klávesnice po krocích 5 % rozsahu (a změna dorazí do konceptu), Ctrl+Z / Ctrl+Enter,
## základ vs. pokročilé (jen zobrazení, data se nemění), škálování 0,8–1,6, úzké okno 320 px bez
## vodorovného přetečení i při měřítku 1,6, návrat do širokého rozložení a čas přepnutí záložky.

const Main := preload("res://main.gd")
const Assets := preload("res://scripts/assets/asset_library.gd")
const Shell := preload("res://scripts/ui/editor_shell.gd")
const Creator := preload("res://scripts/ui/character_creator_panel.gd")
const Schema := preload("res://scripts/character/character_schema.gd")


func _ready() -> void:
	watchdog_seconds = 240.0
	run.call_deferred()


func run() -> void:
	get_node("/root/GameClock").running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	Assets.enabled = false
	_settings_rules(settings)
	await _standalone(settings)
	await _creator(settings)
	await _editor(settings)
	settings.reset()
	finish("test_editor_shell")


# ------------------------------------------------------------------ pomocné

func _key(code: int, ctrl := false, shift := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	e.ctrl_pressed = ctrl
	e.shift_pressed = shift
	get_viewport().push_input(e)
	var r: InputEventKey = e.duplicate()
	r.pressed = false
	get_viewport().push_input(r)


func _joy(button: int) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	get_viewport().push_input(e)
	var r: InputEventJoypadButton = e.duplicate()
	r.pressed = false
	get_viewport().push_input(r)


func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


## Všechny viditelné ovládací prvky (listy i kontejnery) pod uzlem.
func _visible_controls(node: Node, out: Array) -> void:
	if node is Control:
		if not (node as Control).is_visible_in_tree():
			return
		out.append(node)
	for c in node.get_children():
		_visible_controls(c, out)


## Vrací [ok, popis prvního přetečení] – nic viditelného nesmí přesahovat šířku okna.
func _fits(root: Node, width: float) -> Array:
	var all: Array = []
	var worst := [true, ""]
	_visible_controls(root, all)
	for c in all:
		var r: Rect2 = (c as Control).get_global_rect()
		if r.size.x <= 0.0:
			continue
		if r.position.x < -0.5 or r.end.x > width + 0.5:
			# nejhlubší přetékající prvek = příčina (rodiče přetékají kvůli němu)
			worst = [false, "%s %s x=%.1f..%.1f min=%.1f" % [c.get_class(), c.name, r.position.x, r.end.x, (c as Control).get_combined_minimum_size().x]]
	return worst


## Projde cyklus Tab od prvního prvku záložky. Vrací {visited, leaked, closed}.
func _tab_cycle(shell, tab: String, max_steps := 500) -> Dictionary:
	shell.set_tab(tab, true)
	await _frames(1)
	var start := _focus()
	var visited := {}
	var leaked: Array = []
	var closed := false
	if start == null:
		return {"visited": visited, "leaked": ["no-start"], "closed": false}
	visited[start.get_instance_id()] = true
	for i in max_steps:
		_key(KEY_TAB)
		var f := _focus()
		if f == null:
			leaked.append("lost-focus")
			break
		if f == start:
			closed = true
			break
		visited[f.get_instance_id()] = true
		var owner_tab: String = shell.tab_of(f)
		if owner_tab != "" and owner_tab != tab:
			leaked.append("%s v záložce %s" % [f.name, owner_tab])
		if not f.is_visible_in_tree():
			leaked.append("skrytý " + String(f.name))
	return {"visited": visited, "leaked": leaked, "closed": closed}


# ------------------------------------------------------------------ nastavení

func _settings_rules(settings) -> void:
	section("GameSettings: ui_scale a editor_advanced")
	check(is_equal_approx(float(settings.get_value("ui_scale")), 1.0) and settings.get_value("editor_advanced") == false, "výchozí měřítko 1,0 a základní režim")
	check(settings.set_value("ui_scale", 1.34, false) and is_equal_approx(float(settings.get_value("ui_scale")), 1.3), "měřítko se zaokrouhlí na krok 0,1")
	settings.set_value("ui_scale", 9.0, false)
	check(is_equal_approx(float(settings.get_value("ui_scale")), 1.6), "měřítko nad rozsah se ořízne na 1,6")
	settings.set_value("ui_scale", -2, false)
	check(is_equal_approx(float(settings.get_value("ui_scale")), 0.8), "měřítko pod rozsah se ořízne na 0,8")
	check(not settings.set_value("ui_scale", NAN, false) and not settings.set_value("ui_scale", "1.2", false) and not settings.set_value("ui_scale", INF, false), "NaN, nekonečno a text se odmítnou")
	check(not settings.set_value("editor_advanced", 1, false) and settings.set_value("editor_advanced", true, false), "editor_advanced přijme jen bool")
	settings.reset()


# ------------------------------------------------------------------ samostatný shell

func _standalone(settings) -> void:
	section("Shell samostatně: záložky, pokročilé, škálování, krok posuvníku")
	var shell = Shell.new()
	shell.settings_override = settings
	var tabs_ok := true
	for t in Shell.TABS:
		tabs_ok = tabs_ok and shell.tab_button(t) != null and shell.page(t) != null
	check(Shell.TABS == ["body", "face", "skin", "hair", "clothing", "identity", "personality", "story"] and tabs_ok, "8 záložek v pořadí Tělo…Příběh, každá s tlačítkem a stránkou")
	var labels: Array = []
	for t in Shell.TABS:
		labels.append(Shell.TAB_LABELS[t])
	check(labels == ["Tělo", "Obličej", "Kůže", "Vlasy", "Oblečení", "Identita", "Povaha", "Příběh"], "české popisky záložek")
	var described := true
	for t in Shell.TABS:
		if "accessibility_description" in shell.tab_button(t):
			described = described and String(shell.tab_button(t).get("accessibility_description")) == Shell.TAB_HINTS[t]
	check(described, "tlačítka záložek mají popis pro čtečky obrazovky")
	var basic := Button.new()
	basic.name = "BasicButton"
	var adv := HSlider.new()
	adv.name = "AdvSlider"
	adv.min_value = -1.0
	adv.max_value = 1.0
	adv.step = 0.01
	var big := Label.new()
	big.add_theme_font_size_override("font_size", 20)
	shell.add_to_tab("face", basic)
	shell.add_to_tab("face", adv, true)
	shell.add_to_tab("face", big)
	add_child(shell)
	await _frames(3)
	check(shell.current_tab() == "body" and shell.page("body").visible and not shell.page("face").visible, "začíná se v záložce Tělo, ostatní stránky jsou skryté")
	shell.set_tab("face", false)
	var only_face := true
	for t in Shell.TABS:
		only_face = only_face and shell.page(t).visible == (t == "face")
	check(only_face and shell.tab_button("face").button_pressed and not shell.tab_button("body").button_pressed, "set_tab ukáže jen jednu stránku a zvýrazní její tlačítko")
	check(shell.cycle_tab(-1) == "body" and shell.cycle_tab(-1) == "story" and shell.cycle_tab(1) == "body", "cyklus záložek přetéká přes okraje oběma směry")
	shell.set_tab("face", false)
	check(not adv.visible and shell.page("face").find_child("BasicNote_face", false, false).visible, "základní režim skryje pokročilý prvek a ukáže poznámku")
	check(not shell.page("body").find_child("BasicNote_body", false, false).visible, "poznámka jen v záložce, která pokročilé prvky má")
	shell.set_advanced(true)
	check(adv.visible and not shell.page("face").find_child("BasicNote_face", false, false).visible and settings.get_value("editor_advanced") == true, "Pokročilé ukážou prvek, skryjí poznámku a uloží se do nastavení")
	shell.set_advanced(false)
	check(not adv.visible and settings.get_value("editor_advanced") == false, "návrat do základu")
	check(shell.page("face").get_child(shell.page("face").get_child_count() - 1).name == "BasicNote_face", "poznámka zůstává poslední na stránce")
	check(is_equal_approx(Shell.key_step(adv), 0.1) and is_equal_approx(Shell.key_step(shell.find_child("UiScale", true, false)), 0.1), "posuvník z klávesnice/gamepadu jde po 5 % rozsahu", str(Shell.key_step(adv)))
	# škálování
	check(shell.set_ui_scale(1.6) == 1.6, "měřítko 1,6 přijato")
	await _frames(1)
	check(shell.theme.default_font_size == 26 and big.get_theme_font_size("font_size") == 32, "písmo: výchozí 16→26, přepsané 20→32", "%d / %d" % [shell.theme.default_font_size, big.get_theme_font_size("font_size")])
	check(basic.get_theme_font_size("font_size") == 26, "běžné tlačítko dědí škálované písmo z tématu shellu", str(basic.get_theme_font_size("font_size")))
	check(is_equal_approx(basic.custom_minimum_size.y, 45.0) and is_equal_approx(adv.custom_minimum_size.y, 45.0), "minimální výška ovládacích prvků 28 px × 1,6", str(basic.custom_minimum_size))
	check(is_equal_approx(float(settings.get_value("ui_scale")), 1.6), "měřítko se ukládá do nastavení")
	var late := Button.new()
	late.text = "Pozdě přidaný"
	shell.page("face").add_child(late)
	await _frames(2)
	check(is_equal_approx(late.custom_minimum_size.y, 45.0), "prvek přidaný později (i mimo add_to_tab) se přeškáluje sám", str(late.custom_minimum_size))
	shell.set_ui_scale(0.8)
	check(shell.theme.default_font_size == 13 and big.get_theme_font_size("font_size") == 16 and is_equal_approx(basic.custom_minimum_size.y, 24.0), "měřítko 0,8 zmenší písmo i prvky, ale cíl kliknutí zůstane aspoň 24 px (WCAG 2.2)")
	shell.set_ui_scale(1.0)
	check(shell.theme.default_font_size == 16 and big.get_theme_font_size("font_size") == 20 and is_equal_approx(basic.custom_minimum_size.y, 28.0), "návrat na 1,0 obnoví přesně původní hodnoty")
	check(is_equal_approx(shell.set_ui_scale(7.0), 1.6) and is_equal_approx(shell.set_ui_scale(NAN), 1.0) and is_equal_approx(shell.set_ui_scale(0.86), 0.9), "mimo rozsah / NaN / mezikrok se bezpečně upraví")
	settings.set_value("ui_scale", 1.2, false)
	check(is_equal_approx(shell.ui_scale(), 1.2), "změna v Nastavení se do otevřeného editoru promítne hned")
	settings.set_value("editor_advanced", true, false)
	check(shell.is_advanced() and adv.visible, "přepnutí Pokročilých z nastavení se promítne")
	shell.queue_free()
	settings.reset()
	await _frames(2)


# ------------------------------------------------------------------ tvorba postavy

func _creator(settings) -> void:
	section("Tvorba postavy v záložkách")
	settings.set_value("mental_health", "full", false)
	var cp = Creator.new()
	add_child(cp)
	await _frames(3)
	var shell = cp.get("_shell")
	check(shell != null and shell.get_parent() != null, "tvorba postavy používá shell")
	if shell == null:
		cp.queue_free()
		return
	var app = cp.get("_appearance")
	var story = cp.get("_story")
	var expect := {
		"body": [cp.get("_age"), cp.get("_height"), app.slider("body", "frame"), app.slider("body", "muscle"), app.slider("body", "body_fat")],
		"face": [app.slider("face", Schema.fields("face").keys()[0]), app.slider("eyes", "iris")],
		"skin": [app.slider("skin", "tone"), app.slider("skin", "undertone"), app.slider("skin", "freckles")],
		"hair": [cp.get("_hair"), app.slider("hair", "melanin"), app.slider("hair", "grey")],
		"clothing": [cp.get("_style"), cp.find_child("OpenClothingStudio", true, false)],
		"identity": [cp.get("_first"), cp.get("_last"), cp.get("_grammar"), cp.get("_gender"), cp.get("_voice")],
		"personality": [cp.find_child("TraitPreset_" + String(Schema.TRAIT_COST.keys()[0]), true, false), cp.find_child("Aspirations", true, false), cp.find_child("TraitBudget", true, false), cp.get("_sliders")],
		"story": [story.find_child("Family", true, false), story.find_child("Backstory", true, false), story.find_child("TraumaToggle", true, false), story.find_child("Hometown", true, false)],
	}
	for tab in expect:
		var ok := true
		var bad := ""
		for c in expect[tab]:
			if c == null or shell.tab_of(c) != tab:
				ok = false
				bad = str(c.name if c != null else "null") + " → " + (shell.tab_of(c) if c != null else "")
				break
		check(ok, "záložka %s obsahuje své prvky" % Shell.TAB_LABELS[tab], bad)
	# makeup a pleť ve Kůži
	var makeup_keys: Array = Schema.fields("makeup").keys()
	check(makeup_keys.is_empty() or shell.tab_of(app.section("makeup")) == "skin", "líčení je v záložce Kůže")
	check(not app.find_child("AppearanceCategory", true, false).visible, "výběr kategorie vzhledu je zbytečný (vše v záložkách) a je skrytý")
	check(shell.tab_of(cp.get("_visual_preview")) == "" and cp.get("_visual_preview").get_parent() == shell.preview_slot(), "náhled je mimo záložky (vidět ze všech)")
	# Povaha: rysy mají vlastní „Co to dělá“
	var tb: CheckBox = cp.find_child("TraitPreset_" + String(Schema.TRAIT_COST.keys()[1]), true, false)
	tb.focus_entered.emit()
	var ex_pers: Label = cp.find_child("ExplainPersonality", true, false)
	check(ex_pers != null and shell.tab_of(ex_pers) == "personality" and ex_pers.text == tb.tooltip_text, "záložka Povaha má vlastní vysvětlení dopadu rysu")
	# základ / pokročilé
	check(not cp.get("_sliders").visible and not cp.find_child("OpenClothingStudio", true, false).visible, "základ: jemné posuvníky povahy a dílna oblečení skryté")
	var draft_before: Dictionary = cp.get("_session").draft()
	shell.set_advanced(true)
	check(cp.get("_sliders").is_visible_in_tree() == false and cp.get("_sliders").visible, "pokročilé: posuvníky zapnuté (ukážou se v záložce Povaha)")
	shell.set_advanced(false)
	check(cp.get("_session").draft() == draft_before and not cp.get("_session").can_undo(), "přepínání režimu nemění data ani historii Zpět")
	# každá záložka má v základu aspoň jeden ovladatelný prvek
	var all_have := true
	var empty_tab := ""
	for t in Shell.TABS:
		shell.set_tab(t, false)
		await _frames(1)
		if shell.focusables(t).is_empty():
			all_have = false
			empty_tab = t
	check(all_have, "každá záložka má v základním režimu co ovládat", empty_tab)

	section("Tvorba: klávesnice a gamepad")
	shell.set_tab("body", true)
	await _frames(1)
	_key(KEY_TAB, true)
	await _frames(1)
	check(shell.current_tab() == "face" and shell.tab_of(_focus()) == "face", "Ctrl+Tab → Obličej a fokus na první prvek", "%s / %s" % [shell.current_tab(), _focus().name if _focus() else "null"])
	_key(KEY_TAB, true, true)
	check(shell.current_tab() == "body", "Ctrl+Shift+Tab → zpět Tělo")
	_key(KEY_PAGEDOWN, true)
	_key(KEY_PAGEDOWN, true)
	check(shell.current_tab() == "skin", "Ctrl+PgDn dvakrát → Kůže")
	_key(KEY_PAGEUP, true)
	check(shell.current_tab() == "face", "Ctrl+PgUp → Obličej")
	_joy(JOY_BUTTON_RIGHT_SHOULDER)
	check(shell.current_tab() == "skin", "gamepad R1 → další záložka")
	_joy(JOY_BUTTON_LEFT_SHOULDER)
	_joy(JOY_BUTTON_LEFT_SHOULDER)
	_joy(JOY_BUTTON_LEFT_SHOULDER)
	check(shell.current_tab() == "story", "gamepad L1 přeteče z Těla na Příběh")
	_key(KEY_PAGEDOWN)
	check(shell.current_tab() == "story", "PgDn bez Ctrl záložku nepřepíná (patří posouvání)")
	# Tab cyklus v každé záložce
	var leak_free := true
	var closed_all := true
	var covered := true
	var detail := ""
	for t in Shell.TABS:
		var focusables: Array = shell.focusables(t)
		var res: Dictionary = await _tab_cycle(shell, t)
		if not (res["leaked"] as Array).is_empty():
			leak_free = false
			detail = t + ": " + str(res["leaked"].slice(0, 3))
		if not res["closed"]:
			closed_all = false
			detail = t + ": cyklus se neuzavřel"
		for c in focusables:
			if not (res["visited"] as Dictionary).has(c.get_instance_id()):
				covered = false
				detail = t + ": nenavštíveno " + String(c.name)
				break
	check(leak_free, "Tab nikdy nevstoupí do skryté záložky ani na skrytý prvek", detail)
	check(closed_all, "Tab cyklus se v každé záložce vrátí na začátek (nikde neuvázne)", detail)
	check(covered, "Tab projde všechny ovladatelné prvky aktuální záložky", detail)
	# posuvník z klávesnice
	shell.set_tab("face", true)
	await _frames(1)
	var fkey: String = String(Schema.fields("face").keys()[0])
	var fs: HSlider = app.slider("face", fkey)
	fs.grab_focus()
	var before := float(cp.get("_session").draft()["face"][fkey])
	_key(KEY_RIGHT)
	await _frames(1)
	var after := float(cp.get("_session").draft()["face"][fkey])
	var want := minf(before + (fs.max_value - fs.min_value) * Shell.KEY_STEP_FRACTION, fs.max_value)
	check(absf(after - want) < 0.011, "šipka posune posuvník o 5 % rozsahu a změna je v konceptu", "%.3f → %.3f (čekáno %.3f)" % [before, after, want])
	_key(KEY_Z, true)
	await _frames(1)
	check(absf(float(cp.get("_session").draft()["face"][fkey]) - before) < 0.0001, "Ctrl+Z v tvorbě postavy vrátí změnu")
	_key(KEY_Y, true)
	check(absf(float(cp.get("_session").draft()["face"][fkey]) - after) < 0.0001, "Ctrl+Y ji vrátí zpět")
	# dílna oblečení blokuje zkratky
	shell.set_advanced(true)
	cp.call("_open_clothing_studio")
	await _frames(2)
	var studio = cp.get("_clothing_studio")
	var tab_before: String = shell.current_tab()
	_key(KEY_TAB, true)
	_joy(JOY_BUTTON_RIGHT_SHOULDER)
	check(studio != null and shell.current_tab() == tab_before, "otevřená dílna oblečení si zkratky nechá (záložka se nepřepne)")
	if studio != null:
		studio.queue_free()
	await _frames(2)
	_key(KEY_TAB, true)
	check(shell.current_tab() != tab_before, "po zavření dílny zkratky zase fungují")
	shell.set_advanced(false)

	section("Tvorba: úzké okno 320 px a škálování")
	var original_size: Vector2i = get_viewport().size
	get_viewport().size = Vector2i(320, 600)
	await _frames(4)
	check(not shell.is_wide() and shell.preview_slot().get_parent() != null and shell.preview_slot().get_parent().name == "PageContent", "úzké okno: náhled se přesune nad obsah záložky")
	check((cp.get("_actions") as GridContainer).columns == 2, "akce ve dvou sloupcích")
	check(int(cp.find_child("TraitPresets", true, false).columns) == 1 and int(story.find_child("PastWork", true, false).columns) == 1, "mřížky rysů a prací na jeden sloupec")
	for scale in [1.0, 1.4, 1.6]:
		shell.set_ui_scale(scale)
		var all_fit := true
		var why := ""
		for t in Shell.TABS:
			shell.set_tab(t, false)
			await _frames(2)
			var r: Array = _fits(cp, 320.0)
			if not r[0]:
				all_fit = false
				why = t + ": " + String(r[1])
				break
		check(all_fit, "320 px při měřítku %.1f: nic nepřetéká vodorovně v žádné záložce" % scale, why)
	shell.set_advanced(true)
	shell.set_tab("personality", false)
	await _frames(2)
	var adv_fit: Array = _fits(cp, 320.0)
	check(adv_fit[0], "320 px i s pokročilými posuvníky povahy", String(adv_fit[1]))
	shell.set_advanced(false)
	shell.set_ui_scale(1.0)
	get_viewport().size = Vector2i(1600, 900)
	await _frames(4)
	print("  (původní velikost okna v testu: %s)" % str(original_size))
	check(shell.is_wide() and shell.preview_slot().get_parent().name == "Split", "zpět široké okno: náhled vedle záložek")
	check(int(cp.find_child("TraitPresets", true, false).columns) == 2 and int(story.find_child("PastWork", true, false).columns) == 3, "mřížky se vrátí na původní počet sloupců")

	section("Tvorba: výkon")
	var t0 := Time.get_ticks_usec()
	for i in 80:
		shell.cycle_tab(1)
	var per_switch := float(Time.get_ticks_usec() - t0) / 80.0 / 1000.0
	check(per_switch < 8.0, "přepnutí záložky trvá v průměru %.2f ms (< 8 ms)" % per_switch)
	t0 = Time.get_ticks_usec()
	shell.set_ui_scale(1.3)
	shell.set_ui_scale(1.0)
	var per_scale := float(Time.get_ticks_usec() - t0) / 2.0 / 1000.0
	check(per_scale < 60.0, "přeškálování celého editoru %.1f ms (< 60 ms)" % per_scale)
	cp.queue_free()
	settings.reset()
	await _frames(2)


# ------------------------------------------------------------------ úprava postavy

func _editor(settings) -> void:
	section("Úprava postavy v záložkách (offline)")
	var world = Main.new()
	world.net_config = {"mode": "offline", "hud": true, "camera": false, "visuals": false, "audio": false}
	add_child(world)
	await _frames(2)
	var sim = world.get_selected_sim()
	check(sim != null, "vybraná postava existuje")
	if sim == null:
		world.queue_free()
		return
	var key := String(sim.name)
	var button: Button = world.hud.get("_edit_button")
	button.pressed.emit()
	await _frames(3)
	var editor = world.hud.get("_character_editor")
	check(editor != null and is_instance_valid(editor), "editor je otevřený")
	if editor == null:
		world.queue_free()
		return
	var shell = editor.get("_shell")
	check(shell != null and editor.get("_body_scroll") == shell, "úprava používá stejný shell (síťové hradlo skrývá celý shell)")
	var app = editor.get("_appearance")
	var expect := {
		"identity": [editor.find_child("Sexual_asexual", true, false), editor.find_child("SexualOrientationSpectrum", true, false), editor.get("_voice")],
		"clothing": [editor.find_child("Garment_top", true, false), editor.get("_style"), editor.get("_slot")],
		"personality": [editor.get("_sliders"), editor.find_child("Aspirations", true, false), editor.find_child("TraitPresets", true, false)],
		"story": [editor.get("_story").find_child("Backstory", true, false)],
		"face": [app.slider("face", Schema.fields("face").keys()[0])],
		"skin": [app.slider("skin", "tone")],
		"hair": [app.slider("hair", "melanin")],
		"body": [app.slider("body", "frame")],
	}
	var all_ok := true
	var bad := ""
	for tab in expect:
		for c in expect[tab]:
			if c == null or shell.tab_of(c) != tab:
				all_ok = false
				bad = tab + ": " + (String(c.name) + " → " + shell.tab_of(c) if c != null else "null")
	check(all_ok, "úprava: sexualita a hlas v Identitě, oblečení, povaha, příběh a vzhled ve svých záložkách", bad)
	check(editor.find_child("DraftSummary", true, false).get_parent() == shell.preview_slot(), "souhrn návrhu je u náhledu")
	check(not editor.get("_sliders").visible and editor.find_child("BasicNote_personality", true, false).visible, "základní režim i v úpravě")
	# klávesnice: posuvník + Ctrl+Enter použije změnu na živou postavu
	shell.set_tab("skin", true)
	await _frames(1)
	var sl: HSlider = app.slider("skin", "freckles")
	sl.grab_focus()
	var before := float(world.read_character_edit(key)["data"]["skin"]["freckles"])
	if before > 0.5:
		_key(KEY_LEFT)
	else:
		_key(KEY_RIGHT)
	await _frames(1)
	var drafted := float(editor.get("_session").draft()["skin"]["freckles"])
	check(absf(drafted - before) > 0.04, "šipka změní pihy v konceptu", "%.3f → %.3f" % [before, drafted])
	check(absf(float(world.read_character_edit(key)["data"]["skin"]["freckles"]) - before) < 0.0001, "živá postava se do Použít nemění")
	_key(KEY_ENTER, true)
	await _frames(2)
	var applied := float(world.read_character_edit(key)["data"]["skin"]["freckles"])
	check(absf(applied - drafted) < 0.011, "Ctrl+Enter změnu použije na živou postavu", "%.3f" % applied)
	_key(KEY_TAB, true)
	check(shell.current_tab() == "hair", "Ctrl+Tab přepíná záložky i v úpravě")
	get_viewport().size = Vector2i(320, 600)
	await _frames(4)
	var fit_all := true
	var why := ""
	for t in Shell.TABS:
		shell.set_tab(t, false)
		await _frames(2)
		var r: Array = _fits(editor, 320.0)
		if not r[0]:
			fit_all = false
			why = t + ": " + String(r[1])
			break
	check(fit_all, "úprava na 320 px: nic nepřetéká v žádné záložce", why)
	get_viewport().size = Vector2i(1600, 900)
	await _frames(2)
	_key(KEY_ESCAPE)
	await _frames(2)
	check(not is_instance_valid(world.hud.get("_character_editor")) or world.hud.get("_character_editor") == null or world.hud.get("_character_editor").is_queued_for_deletion(), "Esc editor zavře")
	world.queue_free()
	await _frames(2)
