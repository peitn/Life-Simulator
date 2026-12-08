extends "res://tests/test_base.gd"
## C6b – scéna náhledu postavy: světla den/noc/interiér, pózy a animace, plynulé přiblížení
## celá postava → obličej, otáčení (posuvník, tlačítka, tažení myší, kolečko), a hlavně:
## nic z toho nikdy nemění koncept postavy (snímek, koncept relace, Zpět/Znovu).
## Navíc rozpočet času jedné změny posuvníku po skupinách vzhledu (show_draft → apply_look).

const Preview := preload("res://scripts/ui/character_preview.gd")
const Stage := preload("res://scripts/ui/preview_stage.gd")
const Creator := preload("res://scripts/ui/character_creator_panel.gd")
const Randomizer := preload("res://scripts/character/character_randomizer.gd")
const Assets := preload("res://scripts/assets/asset_library.gd")
const HairRig := preload("res://scripts/assets/hair_rig.gd")
const Wardrobe := preload("res://scripts/assets/clothing_wardrobe.gd")


func _ready() -> void:
	watchdog_seconds = 300.0
	run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _char(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return Randomizer.generate(rng)


func run() -> void:
	get_node("/root/GameClock").running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_pure()
	var p = Preview.new()
	add_child(p)
	await _frames(3)
	var data := _char(11)
	p.show_draft(data)
	await _frames(2)
	var snap_before: Dictionary = p.public_snapshot()
	_defaults(p)
	_lights(p)
	_zoom(p)
	await _yaw(p)
	await _poses(p, data)
	await _narrow(p)
	check(p.public_snapshot() == snap_before, "světla, zoom, otočení a pózy nezměnily veřejný snímek postavy")
	await _budget(p)
	p.queue_free()
	await _frames(2)
	await _creator(settings)
	settings.reset()
	finish("test_character_preview_stage")


# ------------------------------------------------------------------ čistá data

func _pure() -> void:
	section("PreviewStage – předvolby a záběr")
	check(Stage.LIGHT_IDS.size() == 4 and Stage.LIGHT_IDS[0] == "studio", "4 světla, výchozí studio")
	for id in Stage.LIGHT_IDS:
		check(Stage.LIGHTS.has(id) and Stage.LIGHT_LABELS.has(id), "světlo %s má data i popisek" % id)
	for id in Stage.POSE_IDS:
		var p: Dictionary = Stage.POSES[id]
		check(p.has("clip") and p.has("animated") and String(p["label"]) != "", "póza %s je úplná" % id)
	check(not Stage.valid_light("disco") and not Stage.valid_light(""), "neznámé světlo odmítnuto")
	check(not Stage.valid_pose("lie") and not Stage.valid_pose("x"), "neznámá póza odmítnuta")
	check(Stage.clamp_zoom(NAN) == 0.0 and Stage.clamp_zoom(INF) == 0.0, "zoom NaN/INF → 0")
	check(Stage.clamp_zoom(-3.0) == 0.0 and Stage.clamp_zoom(7.0) == 1.0, "zoom ořezán do 0..1")
	for h in [1.45, 1.62, 1.78, 1.95, 2.1]:
		var f0: Dictionary = Stage.zoom_framing(h, 0.0)
		var f1: Dictionary = Stage.zoom_framing(h, 1.0)
		var legacy_ok: bool = is_equal_approx(float(f0["size"]), maxf(2.5, h * 1.4)) and is_equal_approx(float(f0["y"]), h * 0.52)
		check(legacy_ok, "zoom 0 = historický záběr celé postavy (%.2f m)" % h)
		var face_ok: bool = absf(float(f1["size"]) - 0.36 * h / 1.78) < 1e-4 and absf(float(f1["y"]) - 1.66 * h / 1.78) < 1e-4
		check(face_ok, "zoom 1 = záběr obličeje (%.2f m)" % h)
		var mono := true
		var last := INF
		for i in 21:
			var s := float(Stage.zoom_framing(h, i / 20.0)["size"])
			if s > last + 1e-6:
				mono = false
			last = s
		check(mono, "přiblížení je monotónní (%.2f m)" % h)
	var fbad: Dictionary = Stage.zoom_framing(NAN, 0.5)
	check(is_finite(float(fbad["size"])) and is_finite(float(fbad["y"])), "záběr odolá NaN výšce")
	var a := {"body": {"x": 1}, "face": {"y": 1}, "hair": {"s": "a"}}
	var b := {"body": {"x": 2}, "face": {"y": 1}, "hair": {"s": "b"}}
	check(Stage.changed_groups(a, b) == ["body", "hair"] or (Stage.changed_groups(a, b).size() == 2 and "body" in Stage.changed_groups(a, b) and "hair" in Stage.changed_groups(a, b)), "změněné skupiny rozpoznány")


# ------------------------------------------------------------------ výchozí stav

func _defaults(p) -> void:
	section("Výchozí stav = historický náhled")
	var env: Environment = p.get("_environment")
	var key: DirectionalLight3D = p.get("_key_light")
	check(env != null and env.background_color.is_equal_approx(Color(0.075, 0.09, 0.12)), "pozadí studia beze změny")
	check(env != null and is_equal_approx(env.ambient_light_energy, 0.65), "ambient studia beze změny")
	check(key != null and is_equal_approx(key.light_energy, 1.5) and key.rotation_degrees.is_equal_approx(Vector3(-35, -25, 0)), "hlavní světlo studia beze změny")
	check(not p.get("_lamp").visible, "lampa ve studiu vypnutá")
	check(p.light_preset() == "studio" and p.pose() == "still" and p.zoom() == 0.0, "výchozí studio / klidný postoj / celá postava")
	check(p.camera.size > 2.0, "výchozí záběr celé postavy")
	check(p.visual.process_mode == Node.PROCESS_MODE_DISABLED, "vizuál náhledu dál bez herního zpracování")
	for n in ["LightPresetPicker", "PosePicker", "ZoomSlider", "YawSlider"]:
		var c: Control = p.find_child(n, true, false)
		check(c != null and c.focus_mode != Control.FOCUS_NONE, "%s je ovladatelný klávesnicí" % n)


# ------------------------------------------------------------------ světla

func _lights(p) -> void:
	section("Světla den / noc / interiér")
	var env: Environment = p.get("_environment")
	var key: DirectionalLight3D = p.get("_key_light")
	var lamp: OmniLight3D = p.get("_lamp")
	var seen := {}
	for id in Stage.LIGHT_IDS:
		check(p.set_light_preset(id), "světlo %s nastaveno" % id)
		var d: Dictionary = Stage.LIGHTS[id]
		var ok: bool = env.background_color.is_equal_approx(d["bg"]) and is_equal_approx(key.light_energy, float(d["key_energy"])) \
			and key.light_color.is_equal_approx(d["key_color"]) and lamp.visible == bool(d["lamp"])
		check(ok, "světlo %s se promítlo do prostředí, slunce i lampy" % id)
		var picker: OptionButton = p.find_child("LightPresetPicker", true, false)
		check(String(picker.get_item_metadata(picker.selected)) == id, "výběr světla zobrazuje %s" % id)
		seen[str(env.background_color) + str(key.light_energy)] = true
	check(seen.size() == 4, "4 opravdu různá světla")
	check(p.set_light_preset("night") and lamp.visible and env.ambient_light_energy < 0.3, "noc: tma + lampa")
	check(not p.set_light_preset("strobo") and p.light_preset() == "night", "neplatné světlo odmítnuto, stav beze změny")
	var picker2: OptionButton = p.find_child("LightPresetPicker", true, false)
	picker2.select(2)
	picker2.item_selected.emit(2)
	check(p.light_preset() == String(Stage.LIGHT_IDS[2]), "výběr v UI přepne světlo")
	p.set_light_preset("studio")
	check(env.background_color.is_equal_approx(Color(0.075, 0.09, 0.12)) and not lamp.visible, "návrat do studia obnoví původní světlo")


# ------------------------------------------------------------------ přiblížení

func _zoom(p) -> void:
	section("Přiblížení celá postava → obličej")
	var sizes := []
	for z in [0.0, 0.25, 0.5, 0.75, 1.0]:
		p.set_zoom(z)
		sizes.append(p.camera.size)
	var mono := true
	for i in range(1, sizes.size()):
		if sizes[i] >= sizes[i - 1]:
			mono = false
	check(mono, "kamera se plynule přibližuje", str(sizes))
	check(p.camera.size < 0.5, "zoom 1 = obličej")
	var slider: HSlider = p.find_child("ZoomSlider", true, false)
	check(is_equal_approx(slider.value, 1.0), "posuvník přiblížení synchronní")
	slider.value = 0.0
	check(p.zoom() == 0.0 and p.camera.size > 2.0, "posuvník vrátí celou postavu")
	p.set_zoom(NAN)
	check(p.zoom() == 0.0, "NaN zoom ignorován (0)")
	var img: TextureRect = p.find_child("PreviewImage", true, false)
	check(img != null and img.mouse_filter == Control.MOUSE_FILTER_STOP, "obraz přijímá myš")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	for i in 3:
		img.gui_input.emit(wheel)
	check(p.zoom() > 0.2, "kolečko přibližuje", str(p.zoom()))
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	for i in 10:
		img.gui_input.emit(wheel)
	check(p.zoom() == 0.0, "kolečko oddálí až na celou postavu")
	# jiné záběry: posuvník zoomu se zamkne, hand closeup dál funguje
	var dp: OptionButton = p.find_child("DetailCameraPicker", true, false)
	dp.select(1)
	dp.item_selected.emit(1)
	check(not slider.editable and p.camera.size < 0.5, "Obličej zblízka: pevný záběr, zoom zamčen")
	dp.select(0)
	dp.item_selected.emit(0)
	check(slider.editable and p.camera.size > 2.0, "Celá postava: zoom zase povolen")
	p._hand_closeup = true
	p._frame_character()
	check(p.camera.size < 0.5, "detail ruky beze změny")
	check(not slider.editable, "v detailu ruky je zoom zamčený")
	p._hand_closeup = false
	p._frame_character()


# ------------------------------------------------------------------ otáčení

func _yaw(p) -> void:
	section("Otáčení")
	p.set_yaw_degrees(90.0)
	check(absf(p.visual.rotation.y - PI / 2.0) < 1e-4, "90° otočí postavu")
	var ys: HSlider = p.find_child("YawSlider", true, false)
	check(is_equal_approx(ys.value, 90.0), "posuvník otočení synchronní")
	ys.value = -45.0
	check(absf(p.visual.rotation.y + PI / 4.0) < 1e-3, "posuvník otočí postavu")
	p._turn(0.0)
	check(is_zero_approx(p.visual.rotation.y) and is_zero_approx(ys.value), "Zepředu = 0°")
	p._turn(PI / 4.0)
	check(is_equal_approx(ys.value, 45.0), "tlačítko Vpravo posune posuvník")
	p.set_yaw_degrees(NAN)
	check(is_equal_approx(ys.value, 45.0), "NaN otočení ignorováno")
	p.set_yaw_degrees(540.0)
	check(absf(absf(p.yaw_degrees()) - 180.0) < 0.01, "otočení se zalomí do ±180°")
	p._turn(0.0)
	var img: TextureRect = p.find_child("PreviewImage", true, false)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	img.gui_input.emit(press)
	var mv := InputEventMouseMotion.new()
	mv.relative = Vector2(60, 0)
	img.gui_input.emit(mv)
	var rel := press.duplicate()
	rel.pressed = false
	img.gui_input.emit(rel)
	var after: float = p.visual.rotation.y
	img.gui_input.emit(mv)
	check(after > 0.5 and is_equal_approx(p.visual.rotation.y, after), "tažení otáčí, po puštění už ne", str(after))
	var dp: OptionButton = p.find_child("DetailCameraPicker", true, false)
	dp.select(2)
	dp.item_selected.emit(2)
	check(is_equal_approx(ys.value, 90.0), "Profil obličeje nastaví posuvník na 90°")
	dp.select(0)
	dp.item_selected.emit(0)
	p._turn(0.0)
	await _frames(1)


# ------------------------------------------------------------------ pózy

func _bone_sig(p) -> String:
	var sk: Skeleton3D = p.visual.call("_skeleton")
	if sk == null:
		return ""
	var s := ""
	for name in ["spine", "chest", "neck", "head", "upper_arm_l", "thigh_l", "shin_r"]:
		var i := sk.find_bone(name)
		if i >= 0:
			s += str(sk.get_bone_pose(i).origin.snapped(Vector3.ONE * 1e-4)) + str(sk.get_bone_pose_rotation(i).normalized())
	return s


func _poses(p, data: Dictionary) -> void:
	section("Pózy a animace")
	var anim = p.visual.get("_anim")
	var has_model: bool = p.visual.uses_model() and anim is AnimationPlayer
	check(has_model, "náhled má model s animacemi", "Assets.enabled=%s" % Assets.enabled)
	if not has_model:
		return
	var ap := anim as AnimationPlayer
	check(p.set_pose("still") and String(ap.current_animation) == "idle" and is_zero_approx(ap.current_animation_position), "Klidný postoj = 1. snímek klidu")
	var s0 := _bone_sig(p)
	await _frames(20)
	check(_bone_sig(p) == s0, "klidný postoj se nehýbe")
	check(p.set_pose("idle") and p.pose_animated(), "dýchání je animované")
	var sa := _bone_sig(p)
	await wait_seconds(0.6)
	check(_bone_sig(p) != sa and ap.current_animation_position > 0.2, "dýchání se v čase opravdu hýbe", "pos=%.2f" % ap.current_animation_position)
	p.visible = false
	var hidden_pos := ap.current_animation_position
	await _frames(10)
	check(is_equal_approx(ap.current_animation_position, hidden_pos), "skrytý náhled animaci neposouvá (šetří výkon)")
	p.visible = true
	check(p.set_pose("walk") and String(ap.current_animation) == "walk", "chůze na místě")
	var sw := _bone_sig(p)
	await wait_seconds(0.3)
	check(_bone_sig(p) != sw, "chůze hýbe nohama")
	var phone = p.visual.get("_held_phone")
	var book = p.visual.get("_read_book")
	check(p.set_pose("phone") and String(ap.current_animation) == "text", "telefon: klip text")
	check(phone == null or (phone.visible and (book == null or not book.visible)), "telefon v ruce, kniha schovaná")
	check(p.set_pose("read") and String(ap.current_animation) == "read", "čtení: klip read")
	check(book == null or (book.visible and (phone == null or not phone.visible)), "kniha v ruce, telefon schovaný")
	check(not p.set_pose("lie") and p.pose() == "read", "neplatná póza odmítnuta")
	var picker: OptionButton = p.find_child("PosePicker", true, false)
	picker.select(2)
	picker.item_selected.emit(2)
	check(p.pose() == "walk" and String(ap.current_animation) == "walk", "výběr pózy v UI")
	# změna konceptu nepřeruší pózu
	var d2 := data.duplicate(true)
	d2["body"]["height_cm"] = clampf(float(d2["body"]["height_cm"]) + 6.0, 150.0, 205.0)
	p.show_draft(d2)
	var ap2 = p.visual.get("_anim")
	check(p.pose() == "walk" and ap2 is AnimationPlayer and String(ap2.current_animation) == "walk", "póza přežije změnu posuvníku")
	check(p.visual.process_mode == Node.PROCESS_MODE_DISABLED, "animace běží bez zapnutí herní logiky vizuálu")
	p.set_pose("still")
	check((phone == null or not phone.visible) and (book == null or not book.visible), "klidný postoj bez rekvizit")
	p.show_draft(data)


# ------------------------------------------------------------------ rozpočet

func _median(a: Array) -> float:
	var b := a.duplicate()
	b.sort()
	return float(b[b.size() / 2])


func _budget(p) -> void:
	section("Rozpočet času změny posuvníku po skupinách")
	# Stejná cesta jako ve hře (main.gd): první stavba účesu a oblečení běží ve vlákně.
	var hair_async_before: bool = HairRig.async_build
	var wardrobe_async_before: bool = Wardrobe.async_load
	HairRig.async_build = true
	Wardrobe.async_load = true
	var saw_loading := false
	var base := _char(11)
	var others := [_char(21), _char(22), _char(23), _char(24), _char(25), _char(26)]
	p.show_draft(base)
	var report := []
	for g in Stage.APPLY_BUDGET_MS.keys():
		var times := []
		var ok_groups := true
		for i in others.size():
			var d := base.duplicate(true)
			d[g] = others[i][g].duplicate(true)
			p.show_draft(d)
			if p.loading():
				saw_loading = true
			if p.last_apply_groups.size() > 0:
				if not (g in p.last_apply_groups) or p.last_apply_groups.size() != 1:
					ok_groups = false
				times.append(p.last_apply_usec / 1000.0)
			p.show_draft(base)
			await wait_until(func(): return not p.visual.hair_waiting() and not p.visual.wardrobe_waiting(), 20.0)
		if times.is_empty():
			check(true, "%s: náhodné postavy se v této skupině neliší (přeskočeno)" % g)
			continue
		var med := _median(times)
		var worst: float = times.max()
		report.append("%s med %.1f / max %.1f ms" % [g, med, worst])
		check(ok_groups, "%s: změna se přiřadí jen do své skupiny" % g)
		check(med <= float(Stage.APPLY_BUDGET_MS[g]), "%s: medián %.1f ms ≤ rozpočet %.0f ms" % [g, med, Stage.APPLY_BUDGET_MS[g]])
	print("  ROZPOČET: " + "; ".join(report))
	check(saw_loading, "nový účes / oblečení: náhled hlásí přípravu místo zamrznutí")
	var done: bool = await wait_until(func(): return not p.visual.hair_waiting() and not p.visual.wardrobe_waiting(), 30.0)
	await _frames(2)
	check(done and not p.loading(), "příprava účesu doběhne a hláška zmizí")
	HairRig.async_build = hair_async_before
	Wardrobe.async_load = wardrobe_async_before
	var t0 := Time.get_ticks_usec()
	for i in 200:
		p.set_light_preset(Stage.LIGHT_IDS[i % 4])
		p.set_zoom(float(i % 10) / 10.0)
		p.set_yaw_degrees(float(i))
	var per := (Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per < 1.0, "světlo + zoom + otočení < 1 ms (%.3f ms)" % per)
	p.set_light_preset("studio")
	p.set_zoom(0.0)
	p.set_yaw_degrees(0.0)


# ------------------------------------------------------------------ tvorba postavy

func _creator(settings) -> void:
	section("Náhled v tvorbě postavy nemění koncept")
	var cp = Creator.new()
	add_child(cp)
	await _frames(3)
	var session = cp.get("_session")
	var preview = cp.get("_visual_preview")
	check(preview != null and preview.find_child("StageControls", true, false) != null, "tvorba postavy má ovládání scény")
	if preview == null or session == null:
		cp.queue_free()
		return
	var before: Dictionary = session.draft().duplicate(true)
	var undo_before: bool = session.can_undo()
	var redo_before: bool = session.can_redo()
	for id in Stage.LIGHT_IDS:
		preview.set_light_preset(id)
	for id in Stage.POSE_IDS:
		preview.set_pose(id)
	preview.set_zoom(0.8)
	preview.set_yaw_degrees(-120.0)
	await _frames(5)
	check(session.draft() == before, "koncept je po všech změnách náhledu bit po bitu stejný")
	check(session.can_undo() == undo_before and session.can_redo() == redo_before, "náhled nezakládá kroky Zpět/Znovu")
	var st: Dictionary = preview.preview_state()
	check(not before.has("preview") and not before.get("clothing", {}).has("light"), "stav náhledu se nepropisuje do dat postavy")
	check(st["pose"] == "read" and st["light"] == "interior" and is_equal_approx(float(st["zoom"]), 0.8), "stav náhledu je čitelný (diagnostika)")
	cp.queue_free()
	await _frames(2)


func _narrow(p) -> void:
	section("Úzké okno: ovládání scény se sbalí")
	var toggle: Button = p.find_child("StageControlsToggle", true, false)
	check(toggle != null and toggle.focus_mode != Control.FOCUS_NONE, "přepínač scény existuje a jde na něj fokus")
	p.size = Vector2(320, p.size.y)
	await _frames(2)
	check(not p.stage_expanded(), "320 px: ovládání scény sbalené")
	var h_collapsed: float = p.get_combined_minimum_size().y
	p.size = Vector2(900, p.size.y)
	await _frames(2)
	check(p.stage_expanded(), "900 px: ovládání scény rozbalené")
	var h_expanded: float = p.get_combined_minimum_size().y
	check(h_collapsed < h_expanded, "sbalení šetří výšku (%.0f < %.0f px)" % [h_collapsed, h_expanded])
	toggle.button_pressed = false
	await _frames(1)
	p.size = Vector2(950, p.size.y)
	await _frames(2)
	check(not p.stage_expanded(), "volba hráče má přednost před automatikou")
	toggle.button_pressed = true
	await _frames(1)
	check(p.stage_expanded() and p.find_child("LightPresetPicker", true, false).is_visible_in_tree(), "přepínač ovládání zase ukáže")
