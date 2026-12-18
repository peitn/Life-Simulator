extends "res://tests/test_base.gd"
## (e) PsycheCinema: filmový obraz a „těžší“ kamera podle psychického stavu vlastní postavy.
## Ověřuje čistou funkci (mapování, meze, nastavení, přístupnost, fuzz), CameraRig (výchozí chování beze změny,
## setrvačnost, chvění, houpání, sanitizace), PsycheFX (vrstva pod HUD, plynulý přechod, předání kameře),
## GameSettings (cinema_opts, validace) a soukromý mind detail (elev/drunk podle nastavení obsahu).

const PsycheCinema := preload("res://scripts/world/psyche_cinema.gd")
const CameraRig := preload("res://scripts/world/camera_rig.gd")
const Main := preload("res://main.gd")
const SimAgent := preload("res://scripts/sim/sim_agent.gd")

const FULL := {"mh": 1.0, "body": 1.0, "film": false, "reduce_motion": false}

var gs: Node
var clock: Node


func _ready() -> void:
	watchdog_seconds = 60.0
	clock = get_node("/root/GameClock")
	clock.running = false
	gs = get_node("/root/GameSettings")
	gs.persist = false
	gs.reset()
	_run.call_deferred()


func _approx(a: float, b: float, eps := 0.0005) -> bool:
	return absf(a - b) <= eps


func _camera_neutral(p: Dictionary) -> bool:
	return _approx(p["lag"], 0.0) and _approx(p["zoom_rate"], 8.0) and _approx(p["pan_mult"], 1.0) \
		and _approx(p["pitch_off_deg"], 0.0) and _approx(p["fov_off"], 0.0) and _approx(p["shake_deg"], 0.0) \
		and _approx(p["sway_deg"], 0.0)


func _run() -> void:
	_pure_mapping()
	_settings_and_fuzz()
	await _camera_rig()
	await _integration()
	_shader()
	gs.reset()
	finish("test_psyche_cinema")


# ------------------------------------------------------------------ čistá funkce

func _pure_mapping() -> void:
	section("Klid, bez filmového obrazu → nic se nemění")
	var calm := {"stress": 10, "arousal": 20, "aversive_arousal": 20, "panic": false, "low": 5, "elev": 0.0, "drunk": 0.0}
	var p := PsycheCinema.compute(calm, FULL)
	check(PsycheCinema.image_neutral(p), "obraz neutrální")
	check(_camera_neutral(p), "kamera neutrální (lag 0, zoom 8/s, posun ×1)")
	check(PsycheCinema.image_neutral(PsycheCinema.compute({}, FULL)), "prázdný mind = neutrální")

	section("Filmový obraz bez stavů")
	var f := PsycheCinema.compute(calm, {"mh": 1.0, "body": 1.0, "film": true})
	check(_approx(f["grain"], PsycheCinema.FILM_GRAIN) and _approx(f["vignette"], PsycheCinema.FILM_VIGNETTE),
		"zrno a vinětace = základ filmu", "%s" % f)
	check(not PsycheCinema.image_neutral(f), "filmový průchod viditelný")
	check(_camera_neutral(f), "film nemění kameru")
	check(_approx(f["contrast"], 1.0) and _approx(f["saturation"], 1.0), "film nemění kontrast ani sytost")

	section("Deprese → plochý studený obraz, těžká kamera")
	var dep := PsycheCinema.compute({"low": 80, "aversive_arousal": 20}, FULL)
	check(dep["lag"] > 0.4, "setrvačnost kamery > 0,4 s", "%.3f" % dep["lag"])
	check(_approx(dep["pitch_off_deg"], -6.0), "pohled klesá k zemi o 6°", "%.2f" % dep["pitch_off_deg"])
	check(_approx(dep["fov_off"], -5.0), "zorné pole užší o 5°", "%.2f" % dep["fov_off"])
	check(dep["pan_mult"] < 0.7 and dep["zoom_rate"] < 4.0, "posun i zoom zpomalené", "%.2f %.2f" % [dep["pan_mult"], dep["zoom_rate"]])
	check(dep["contrast"] < 0.86 and dep["lift"] > 0.03 and dep["warmth"] < 0.0, "nižší kontrast, zvednuté černé, chladný tón")
	check(_approx(dep["shake_deg"], 0.0) and _approx(dep["sway_deg"], 0.0), "deprese kamerou nechvěje")
	var lags: Array = []
	for low in [0, 25, 40, 55, 70, 80, 100]:
		lags.append(float(PsycheCinema.compute({"low": low}, FULL)["lag"]))
	var mono := true
	for i in range(1, lags.size()):
		mono = mono and lags[i] >= lags[i - 1] - 1e-6
	check(mono and _approx(lags[0], 0.0) and _approx(lags[1], 0.0), "setrvačnost roste s tíhou, pod prahem 0", "%s" % [lags])

	section("Úzkost a panika → chvění z ruky")
	var anx := PsycheCinema.compute({"aversive_arousal": 95, "low": 0}, FULL)
	check(_approx(anx["shake_deg"], 0.35), "chvění 0,35° při plné úzkosti", "%.3f" % anx["shake_deg"])
	check(anx["aberration"] > 0.0035, "aberace k okrajům", "%.4f" % anx["aberration"])
	check(_approx(anx["lag"], 0.0), "úzkost kameru nezpomaluje (bdělost)")
	var pan := PsycheCinema.compute({"aversive_arousal": 30, "panic": true}, FULL)
	check(pan["shake_deg"] > 0.5, "panika přidá chvění i při nízkém vzrušení", "%.3f" % pan["shake_deg"])

	section("Zvýšená fáze → sytý teplý obraz, neklid, žádná výhoda")
	var el := PsycheCinema.compute({"elev": 1.0}, FULL)
	check(_approx(el["saturation"], 1.3) and el["warmth"] > 0.04 and el["glow"] > 0.45, "sytost 1,3, teplo, záře")
	check(_approx(el["fov_off"], 4.0) and _approx(el["zoom_rate"], 8.0) and _approx(el["pan_mult"], 1.0), "širší pohled, ale posun ani zoom se nezrychlí (žádná výhoda)")
	check(_approx(el["shake_deg"], 0.2), "neklidné těkání pohledu", "%.3f" % el["shake_deg"])
	check(_approx(el["lag"], 0.0), "bez setrvačnosti")

	section("Alkohol → houpání, dvojité vidění, zpožděná kamera")
	var dr := PsycheCinema.compute({"drunk": 1.0}, FULL)
	check(_approx(dr["sway_deg"], 2.2) and dr["ghost"] > 0.0035 and _approx(dr["lag"], 0.35), "houpání 2,2°, dvojité vidění, lag 0,35 s", "%s" % dr)
	var tipsy := PsycheCinema.compute({"drunk": 0.2}, FULL)
	check(_approx(tipsy["ghost"], 0.0), "slabá opilost bez dvojitého vidění")

	section("Nastavení: MH vypnuto / ztlumeno / tělo vypnuto")
	var worst := {"low": 100, "aversive_arousal": 100, "panic": true, "elev": 1.0, "drunk": 1.0}
	var off := PsycheCinema.compute(worst, {"mh": 0.0, "body": 1.0})
	check(_approx(off["lag"], 0.35) and _approx(off["shake_deg"], 0.0) and _approx(off["pitch_off_deg"], 0.0)
		and _approx(off["saturation"], 1.0), "MH vypnuto: zůstane jen opilost", "%s" % off)
	var none := PsycheCinema.compute(worst, {"mh": 0.0, "body": 0.0})
	check(PsycheCinema.image_neutral(none) and _camera_neutral(none), "vše vypnuto = neutrální")
	var muted := PsycheCinema.compute({"low": 80}, {"mh": 0.4, "body": 0.0})
	check(_approx(muted["pitch_off_deg"], -2.4) and _approx(muted["lag"], 0.18), "ztlumeno = 0,4× síla", "%s" % muted)

	section("Přístupnost: omezit pohyb kamery")
	var calm_opts := {"mh": 1.0, "body": 1.0, "film": true, "reduce_motion": true}
	var rm := PsycheCinema.compute(worst, calm_opts)
	check(_approx(rm["shake_deg"], 0.0) and _approx(rm["sway_deg"], 0.0), "bez chvění a houpání")
	check(rm["lag"] <= PsycheCinema.LAG_REDUCED_MAX + 1e-6, "setrvačnost ≤ 0,2 s", "%.3f" % rm["lag"])
	check(rm["saturation"] > 1.0 and rm["contrast"] != 1.0, "barvy obrazu se mění dál")
	check(_approx(rm["fov_off"], 0.0), "zorné pole se nemění (kinetóza)")
	check(_approx(rm["ghost"], 0.0), "bez dvojitého vidění")
	var quiet := PsycheCinema.compute(worst, {"mh": 0.0, "body": 0.0, "film": false, "reduce_motion": true})
	check(PsycheCinema.image_neutral(quiet) and _camera_neutral(quiet), "omezení pohybu + vše vypnuto = přesně výchozí obraz i kamera")

	section("Determinismus a přechod")
	check(PsycheCinema.compute(worst, FULL) == PsycheCinema.compute(worst.duplicate(), FULL.duplicate()), "stejný vstup = stejný výstup")
	var b0 := PsycheCinema.blend(PsycheCinema.NEUTRAL, dep, 0.0)
	var b1 := PsycheCinema.blend(PsycheCinema.NEUTRAL, dep, 1.0)
	var bh := PsycheCinema.blend(PsycheCinema.NEUTRAL, dep, 0.5)
	check(_approx(b0["lag"], 0.0) and _approx(b1["lag"], dep["lag"]) and _approx(bh["lag"], dep["lag"] * 0.5), "blend 0 / 1 / ½")
	check(_approx(PsycheCinema.blend({}, dep, 7.0)["lag"], dep["lag"]), "blend ořízne rate a doplní chybějící klíče")


func _settings_and_fuzz() -> void:
	section("GameSettings.cinema_opts")
	gs.reset()
	var o: Dictionary = gs.cinema_opts()
	check(_approx(o["mh"], 1.0) and _approx(o["body"], 1.0) and bool(o["film"]) and not bool(o["reduce_motion"]), "výchozí: plně, film zapnutý, pohyb povolen", "%s" % o)
	gs.set_value("mental_health", "muted", false)
	check(_approx(gs.cinema_opts()["mh"], 0.4) and _approx(gs.cinema_opts()["body"], 1.0), "ztlumeno: psychika 0,4, tělo 1")
	gs.set_value("mental_health", "off", false)
	check(_approx(gs.cinema_opts()["mh"], 0.0) and _approx(gs.cinema_opts()["body"], 1.0), "MH vypnuto: psychika 0, opilost dál")
	gs.reset()
	gs.set_value("addiction", false, false)
	check(_approx(gs.cinema_opts()["body"], 0.0), "závislosti vypnuté: opilost 0")
	gs.reset()
	gs.set_value("distortion_fx", false, false)
	check(_approx(gs.cinema_opts()["mh"], 0.0) and _approx(gs.cinema_opts()["body"], 0.0), "zkreslení vypnuté: vše 0")
	gs.reset()
	check(not gs.set_value("film_look", "ano", false) and not gs.set_value("reduce_motion", 1, false), "neplatné typy odmítnuty")
	check(gs.set_value("reduce_motion", true, false) and bool(gs.cinema_opts()["reduce_motion"]), "omezení pohybu jde zapnout")
	gs.set_value("distortion_strength", 0.5, false)
	check(_approx(gs.cinema_opts()["body"], 0.5), "síla zkreslení škáluje i opilost")
	gs.reset()

	section("Fuzz: nesmyslné vstupy nikdy nevybočí z mezí")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var junk := [NAN, INF, -INF, -1e9, 1e9, "x", null, [], {}, true, -5, 250]
	var ok := true
	var bad := ""
	var t0 := Time.get_ticks_usec()
	for i in 3000:
		var m := {}
		for k in ["low", "aversive_arousal", "arousal", "elev", "drunk", "panic"]:
			if rng.randf() < 0.7:
				m[k] = junk[rng.randi() % junk.size()] if rng.randf() < 0.4 else rng.randf_range(-50.0, 150.0)
		var opts := {"mh": junk[rng.randi() % junk.size()] if rng.randf() < 0.3 else rng.randf(),
			"body": rng.randf_range(-1.0, 2.0), "film": rng.randf() < 0.5, "reduce_motion": rng.randf() < 0.5}
		var p := PsycheCinema.compute(m, opts)
		for k in p:
			if not is_finite(float(p[k])):
				ok = false
				bad = "%s=%s" % [k, p[k]]
		if p["lag"] < 0.0 or p["lag"] > PsycheCinema.LAG_MAX or p["contrast"] < 0.8 or p["contrast"] > 1.1 \
				or p["saturation"] < 1.0 or p["saturation"] > 1.31 or p["shake_deg"] > 0.81 or p["pan_mult"] > 1.0001 or p["zoom_rate"] > 8.0001 or p["sway_deg"] > 2.21 \
				or p["fov_off"] < -5.01 or p["fov_off"] > 4.01 or p["pan_mult"] < 0.4 or p["zoom_rate"] < 2.0:
			ok = false
			bad = "%s" % p
		if opts["reduce_motion"] == true and (p["fov_off"] != 0.0 or p["shake_deg"] != 0.0 or p["sway_deg"] != 0.0 or p["lag"] > PsycheCinema.LAG_REDUCED_MAX):
			ok = false
			bad = "reduce_motion %s" % p
	var us := float(Time.get_ticks_usec() - t0) / 3000.0
	check(ok, "3000 náhodných vstupů v mezích a konečné", bad)
	check(us < 200.0, "compute ≤ 200 µs (snímek)", "%.1f µs" % us)


# ------------------------------------------------------------------ kamera

func _expected_original(rig: Node3D) -> Transform3D:
	var b := Basis.from_euler(Vector3(rig.pitch, rig.yaw, 0.0))
	return Transform3D(b, b * Vector3(0, 0, rig.distance))


func _camera_rig() -> void:
	section("CameraRig: výchozí chování beze změny (regrese)")
	var rig := Node3D.new()
	rig.set_script(CameraRig)
	add_child(rig)
	rig.set_process(false)
	rig.step_view(0.016)
	check(rig.camera.transform.is_equal_approx(_expected_original(rig)) and _approx(rig.camera.fov, 50.0), "výchozí transformace = původní vzorec")
	rig.focus_on(Vector3(12, 0, -7))
	rig.step_view(0.016)
	check(rig.camera.transform.is_equal_approx(_expected_original(rig)), "bez setrvačnosti kamera skočí hned na cíl")

	section("Setrvačnost (deprese)")
	rig.set_psyche_motion(PsycheCinema.compute({"low": 80}, FULL))
	rig.focus_on(Vector3(-10, 0, 10))
	rig.step_view(1.0 / 60.0)
	var gap0: float = rig.view_pos.distance_to(rig.position)
	check(gap0 > 0.9 * Vector3(22, 0, -17).length(), "po 1 snímku je pohled stále skoro na starém místě", "%.2f m" % gap0)
	for i in 300:
		rig.step_view(1.0 / 60.0)
	check(rig.view_pos.distance_to(rig.position) < 0.01, "za 5 s dorazí (< 1 cm z 28 m)", "%.4f" % rig.view_pos.distance_to(rig.position))
	var exp_pitch: float = clampf(rig.pitch + deg_to_rad(-6.0), deg_to_rad(-88.0), deg_to_rad(-5.0))
	check(_approx(rig.camera.rotation.x, exp_pitch, 0.002), "sklon kamery −6°", "%.4f vs %.4f" % [rig.camera.rotation.x, exp_pitch])
	check(_approx(rig.camera.fov, 45.0, 0.01), "FOV 45°", "%.2f" % rig.camera.fov)
	rig.yaw += 2.0
	rig.step_view(1.0 / 60.0)
	check(absf(angle_difference(rig.view_yaw, rig.yaw)) > 1.8, "otočení se taky zpožďuje")

	section("Chvění a houpání")
	rig.set_psyche_motion(PsycheCinema.compute({"aversive_arousal": 95, "drunk": 1.0}, FULL))
	for i in 240:
		rig.step_view(1.0 / 60.0)
	var max_roll := 0.0
	var dev := 0.0
	var base_b := Basis.from_euler(Vector3(clampf(rig.view_pitch, deg_to_rad(-88.0), deg_to_rad(-5.0)), rig.view_yaw, 0.0))
	for i in 300:
		rig.step_view(1.0 / 60.0)
		max_roll = maxf(max_roll, absf(rig.camera.rotation.z))
		dev = maxf(dev, rig.camera.basis.z.angle_to(base_b.z))
	check(max_roll > deg_to_rad(1.5) and max_roll <= deg_to_rad(2.2) + 1e-4, "houpání horizontu do 2,2°", "%.2f°" % rad_to_deg(max_roll))
	check(dev > deg_to_rad(0.1) and dev < deg_to_rad(4.0), "pohled se chvěje, ale málo", "%.2f°" % rad_to_deg(dev))
	rig.set_psyche_motion(PsycheCinema.compute({"aversive_arousal": 95, "drunk": 1.0}, {"mh": 1.0, "body": 1.0, "reduce_motion": true}))
	for i in 60:
		rig.step_view(1.0 / 60.0)
	var still := true
	for i in 120:
		rig.step_view(1.0 / 60.0)
		still = still and absf(rig.camera.rotation.z) < 1e-6
	check(still, "omezení pohybu: žádný náklon horizontu")

	section("Sanitizace vstupu kamery")
	rig.set_psyche_motion({"lag": NAN, "fov_off": INF, "shake_deg": 999.0, "sway_deg": -3.0, "pan_mult": "x", "zoom_rate": 0.0})
	check(is_finite(rig.motion["lag"]) and is_finite(rig.motion["fov_off"]) and rig.motion["shake_deg"] <= 3.0
		and rig.motion["sway_deg"] >= 0.0 and rig.motion["zoom_rate"] >= 0.5 and typeof(rig.motion["pan_mult"]) == TYPE_FLOAT,
		"NaN/INF/text ignorovány, meze oříznuty", "%s" % rig.motion)
	rig.set_psyche_motion(PsycheCinema.NEUTRAL)
	rig.step_view(0.016)
	check(rig.camera.transform.is_equal_approx(_expected_original(rig)), "po návratu na neutrál opět původní vzorec")
	rig.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ integrace

func _integration() -> void:
	section("Integrace: hra s HUD a kamerou")
	var world := Node3D.new()
	world.set_script(Main)
	world.net_config = {"mode": "offline", "audio": false, "hud": true, "camera": true, "visuals": false}
	add_child(world)
	await get_tree().process_frame
	await get_tree().process_frame
	var fx: CanvasLayer = world.psyche_fx
	var film: CanvasLayer = fx.get_node("FilmLayer")
	check(film != null and film.layer < 1 and world.hud.layer > film.layer, "filmová vrstva je pod HUD", "film %d hud %d" % [film.layer, world.hud.layer])
	var sim = world.get_sims()[0]
	world.selected = 0
	for s in world.get_sims():
		s.think_cooldown = 1.0e9

	section("Soukromý mind detail")
	sim.mental.alcohol = 0.63
	var m: Dictionary = sim._mind_detail()
	check(m.has("elev") and m.has("drunk") and _approx(m["drunk"], 0.65), "drunk zaokrouhleno na 0,05", "%s" % m.get("drunk"))
	check(sim.hud_info()["mind"].has("drunk") and bool(sim.hud_info().get("private", false)), "jde jen přes soukromé hud_info / net_detail")
	gs.set_value("addiction", false, false)
	check(_approx(sim._mind_detail()["drunk"], 0.0), "závislosti vypnuté: opilost se neposílá")
	gs.reset()
	sim.psy.mood.pole = 0.8
	check(_approx(sim._mind_detail()["elev"], 0.8), "zvýšená fáze v detailu", "%s" % sim._mind_detail()["elev"])
	gs.set_value("mental_health", "off", false)
	check(_approx(sim._mind_detail()["elev"], 0.0), "MH vypnuto: zvýšená fáze se neposílá")
	gs.reset()
	sim.psy.mood.pole = 0.0
	sim.mental.alcohol = 0.0

	section("PsycheFX → shader a kamera")
	var opts: Dictionary = gs.cinema_opts()
	fx.step_cinema({"low": 5}, opts, 10.0)
	check(fx.get_node("FilmLayer/FilmRect").visible, "výchozí filmový obraz viditelný")
	gs.set_value("film_look", false, false)
	fx.step_cinema({"low": 5}, gs.cinema_opts(), 10.0)
	check(not fx.get_node("FilmLayer/FilmRect").visible, "bez filmu a bez stavů průchod skrytý (nic nestojí)")
	gs.reset()
	fx.step_cinema({"low": 85}, gs.cinema_opts(), 1.0 / 60.0)
	check(fx.cinema["lag"] < 0.02, "přechod je plynulý (po 1 snímku skoro nic)", "%.3f" % fx.cinema["lag"])
	for i in 600:
		fx.step_cinema({"low": 85}, gs.cinema_opts(), 1.0 / 60.0)
	check(fx.cinema["lag"] > 0.4 and _approx(world.camera_rig.motion["lag"], fx.cinema["lag"], 0.001), "za 10 s plná tíha a kamera ji převzala", "%.3f" % world.camera_rig.motion["lag"])
	fx.step_cinema({"aversive_arousal": 99, "drunk": 1.0}, gs.cinema_opts(), 5.0)
	check(world.camera_rig.motion["sway_deg"] > 1.0, "opilost rozhoupe kameru")
	gs.set_value("reduce_motion", true, false)
	fx.step_cinema({"aversive_arousal": 99, "drunk": 1.0}, gs.cinema_opts(), 1.0 / 60.0)
	check(_approx(world.camera_rig.motion["sway_deg"], 0.0) and _approx(world.camera_rig.motion["shake_deg"], 0.0)
		and world.camera_rig.motion["lag"] <= 0.2 + 1e-6, "omezení pohybu platí okamžitě, bez přechodu")
	gs.reset()
	fx.step_cinema({}, gs.cinema_opts(), 60.0)
	check(_camera_neutral(world.camera_rig.motion), "cizí / žádný stav → kamera neutrální", "%s" % world.camera_rig.motion)

	section("Výkon snímku PsycheFX")
	var t0 := Time.get_ticks_usec()
	for i in 500:
		fx.step_cinema({"low": 60, "aversive_arousal": 70, "drunk": 0.4}, gs.cinema_opts(), 1.0 / 60.0)
	var us := float(Time.get_ticks_usec() - t0) / 500.0
	check(us < 500.0, "step_cinema ≤ 0,5 ms / snímek", "%.1f µs" % us)
	world.queue_free()
	await get_tree().process_frame


func _shader() -> void:
	section("Filmový shader")
	var sh := Shader.new()
	sh.code = PsycheCinema.FILM_SHADER
	var names := []
	for u in sh.get_shader_uniform_list():
		names.append(String(u["name"]))
	var want := ["grain", "aberration", "contrast", "lift", "saturation", "warmth", "glow", "ghost", "ghost_dir", "vignette", "seed"]
	var missing := []
	for w in want:
		if not names.has(w):
			missing.append(w)
	check(missing.is_empty(), "shader se zparsuje a má všechny uniformy", "chybí %s (nalezeno %s)" % [missing, names])
