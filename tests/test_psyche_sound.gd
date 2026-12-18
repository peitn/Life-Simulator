extends "res://tests/test_base.gd"
## (f) PsycheSound: svět zní zevnitř hlavy vlastní postavy (deprese, úzkost, panika, zvýšená fáze, alkohol).
## Ověřuje čistou funkci (mapování, meze, nastavení, přístupnost, fuzz, výkon), deterministickou syntézu
## vnitřních zvuků (pískání, dech – bez švu smyčky), aplikaci na sběrnice (idempotentní efekty, plynulost,
## okamžité vypnutí, zápis jen při změně, hudba kombinovaná s úzkostí), GameSettings, menu a integraci s PsycheFX.

const PsycheSound := preload("res://scripts/audio/psyche_sound.gd")
const Main := preload("res://main.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")

const FULL := {"mh": 1.0, "body": 1.0, "mode": "full"}
const WORST := {"low": 100, "aversive_arousal": 100, "panic": true, "elev": 1.0, "drunk": 1.0, "anhedonia": true}

var gs: Node
var am: Node
var clock: Node


func _ready() -> void:
	watchdog_seconds = 90.0
	clock = get_node("/root/GameClock")
	clock.running = false
	gs = get_node("/root/GameSettings")
	gs.persist = false
	gs.reset()
	am = get_node("/root/AudioManager")
	_run.call_deferred()


func _approx(a: float, b: float, eps := 0.0005) -> bool:
	return absf(a - b) <= eps


func _run() -> void:
	_pure_mapping()
	_settings_and_fuzz()
	_synthesis()
	_buses()
	_menu()
	await _integration()
	am.psyche.step({}, FULL, 100.0)
	gs.reset()
	finish("test_psyche_sound")


# ------------------------------------------------------------------ čistá funkce

func _pure_mapping() -> void:
	section("Klid → zvuk beze změny")
	var calm := {"stress": 10, "aversive_arousal": 20, "panic": false, "low": 5, "elev": 0.0, "drunk": 0.0}
	check(PsycheSound.is_neutral(PsycheSound.compute(calm, FULL)), "klidná mysl = neutrální mix")
	check(PsycheSound.is_neutral(PsycheSound.compute({}, FULL)), "prázdný mind (cizí postava) = neutrální")

	section("Deprese → svět tlumený a vzdálený, hudba bez výšek")
	var dep := PsycheSound.compute({"low": 80}, FULL)
	check(_approx(dep["world_cut_hz"], 20000.0 * pow(2.0, -3.2), 1.0), "low-pass světa ≈ 2,2 kHz", "%.0f" % dep["world_cut_hz"])
	check(_approx(dep["world_db"], -4.5, 0.001), "svět o 4,5 dB tišší", "%.2f" % dep["world_db"])
	check(_approx(dep["reverb_extra"], 0.16, 0.001), "víc dozvuku (vzdálenost)")
	check(dep["presence"] < 1.0, "méně výšek (presence < 1)", "%.2f" % dep["presence"])
	check(_approx(dep["music_db"], -3.0, 0.001) and dep["music_cut_hz"] > 8000.0 and dep["music_cut_hz"] < 9500.0,
		"hudba −3 dB a ořez ≈ 8,7 kHz", "%.2f dB %.0f Hz" % [dep["music_db"], dep["music_cut_hz"]])
	check(dep["tinnitus"] == 0.0 and dep["breath"] == 0.0 and dep["chorus_wet"] == 0.0, "deprese bez dechu, pískání a choru")
	var anh := PsycheSound.compute({"low": 80, "anhedonia": true}, FULL)
	check(anh["music_cut_hz"] < dep["music_cut_hz"] * 0.6 and anh["music_db"] < dep["music_db"] - 1.0,
		"anhedonie: hudba ještě plošší a tišší („nic nedělá“)", "%.0f Hz %.2f dB" % [anh["music_cut_hz"], anh["music_db"]])
	check(_approx(anh["world_cut_hz"], dep["world_cut_hz"], 1.0), "anhedonie mění hudbu, ne svět")
	var cuts: Array = []
	for low in [0, 25, 40, 55, 70, 85, 100]:
		cuts.append(float(PsycheSound.compute({"low": low}, FULL)["world_cut_hz"]))
	var mono := true
	for i in range(1, cuts.size()):
		mono = mono and cuts[i] <= cuts[i - 1] + 1e-3
	check(mono and _approx(cuts[0], 20000.0, 1.0) and _approx(cuts[1], 20000.0, 1.0), "ořez klesá s tíhou, pod prahem nic", "%s" % [cuts])

	section("Rostoucí úzkost → bdělost (ostřejší, hlasitější), zrychlený dech")
	var anx := PsycheSound.compute({"aversive_arousal": 80}, FULL)
	check(anx["presence"] > 1.4 and anx["presence"] <= 1.6 and anx["world_db"] > 0.6 and anx["world_db"] <= 1.0,
		"zvuky ostré a dotěrné, jen mírně hlasitější (přetížení, ne výhoda)", "%s" % anx)
	check(_approx(anx["world_cut_hz"], 20000.0, 1.0), "bez tlumení (svět není daleko)")
	check(anx["breath"] > 0.5 and anx["breath_rate"] > 1.2, "mělký zrychlený dech", "%.2f ×%.2f" % [anx["breath"], anx["breath_rate"]])
	check(anx["tinnitus"] == 0.0, "pod 0,75 úzkosti bez pískání")
	var hi := PsycheSound.compute({"aversive_arousal": 95}, FULL)
	check(hi["tinnitus"] > 0.99, "extrémní vzrušení: pískání v uších", "%.2f" % hi["tinnitus"])

	section("Panika → svět se zavře, píská v uších")
	var pan := PsycheSound.compute({"aversive_arousal": 30, "panic": true}, FULL)
	check(pan["world_cut_hz"] < 1700.0, "silný low-pass světa", "%.0f" % pan["world_cut_hz"])
	check(_approx(pan["world_db"], -3.0, 0.001) and _approx(pan["presence"], 1.0, 0.001), "tišší a bez ostrosti (bdělost mizí)", "%s" % pan)
	check(_approx(pan["tinnitus"], 1.0), "pískání naplno (stále tiché – strop −27 dB)")
	check(pan["breath"] > 0.9, "dech zrychlený (panika = úzkost ≥ 0,9)")

	section("Zvýšená fáze → jasnější vnímání, žádná výhoda")
	var el := PsycheSound.compute({"elev": 1.0}, FULL)
	check(_approx(el["presence"], 1.4) and _approx(el["world_db"], 1.5) and _approx(el["music_db"], 1.5), "jasněji a hlasitěji", "%s" % el)
	check(_approx(el["world_cut_hz"], 20000.0, 1.0) and el["tinnitus"] == 0.0 and el["breath"] == 0.0, "nic dalšího")

	section("Alkohol → rozmazání a tlumení")
	var dr := PsycheSound.compute({"drunk": 1.0}, FULL)
	check(_approx(dr["chorus_wet"], 0.45) and _approx(dr["world_cut_hz"], 20000.0 * pow(2.0, -2.4), 1.0) and _approx(dr["music_db"], -1.0),
		"chorus 0,45, ořez ≈ 3,8 kHz, hudba −1 dB", "%s" % dr)

	section("Determinismus a přechod v oktávách")
	check(PsycheSound.compute(WORST, FULL) == PsycheSound.compute(WORST.duplicate(), FULL.duplicate()), "stejný vstup = stejný výstup")
	var tgt := PsycheSound.NEUTRAL.duplicate()
	tgt["world_cut_hz"] = 2500.0
	tgt["world_db"] = -4.0
	var mid := PsycheSound.blend(PsycheSound.NEUTRAL, tgt, 0.5)
	check(_approx(mid["world_cut_hz"], sqrt(20000.0 * 2500.0), 1.0), "polovina cesty = geometrický střed frekvencí", "%.0f" % mid["world_cut_hz"])
	check(_approx(mid["world_db"], -2.0), "dB lineárně")
	var junk := PsycheSound.blend({"world_cut_hz": NAN, "world_db": "x"}, {"presence": INF}, 1.0)
	check(_approx(junk["world_cut_hz"], 20000.0, 1.0) and _approx(junk["world_db"], 0.0) and _approx(junk["presence"], 1.0),
		"blend: NaN/INF/text = neutrál", "%s" % junk)
	var fast := PsycheSound.blend(PsycheSound.NEUTRAL, pan, 0.1, 0.5)
	check(fast["tinnitus"] > 0.49 and fast["world_db"] > -0.31, "vnitřní zvuky mají vlastní (rychlejší) přechod")


func _settings_and_fuzz() -> void:
	section("Režimy a nastavení obsahu")
	check(PsycheSound.is_neutral(PsycheSound.compute(WORST, {"mh": 1.0, "body": 1.0, "mode": "off"})), "Vypnuto = vždy neutrál")
	var soft := PsycheSound.compute(WORST, {"mh": 1.0, "body": 1.0, "mode": "soft"})
	check(soft["tinnitus"] == 0.0 and soft["chorus_wet"] == 0.0, "Jemně: bez pískání a choru")
	var sdep := PsycheSound.compute({"low": 80}, {"mh": 1.0, "body": 1.0, "mode": "soft"})
	check(_approx(sdep["world_db"], -2.25, 0.001), "Jemně: poloviční síla", "%.2f" % sdep["world_db"])
	check(PsycheSound.compute(WORST, {"mh": 1.0, "body": 1.0, "mode": 42})["tinnitus"] > 0.9, "neplatný režim = výchozí Plně")
	var nomh := PsycheSound.compute(WORST, {"mh": 0.0, "body": 1.0, "mode": "full"})
	check(_approx(nomh["chorus_wet"], 0.45) and nomh["tinnitus"] == 0.0 and nomh["breath"] == 0.0 and _approx(nomh["presence"], 1.0),
		"MH vypnuto: zůstane jen opilost", "%s" % nomh)
	check(PsycheSound.is_neutral(PsycheSound.compute(WORST, {"mh": 0.0, "body": 0.0, "mode": "full"})), "MH i závislosti vypnuté = neutrál")
	var muted := PsycheSound.compute({"low": 80}, {"mh": 0.4, "body": 0.0, "mode": "full"})
	check(_approx(muted["world_db"], -1.8, 0.001), "ztlumeno = 0,4×", "%.2f" % muted["world_db"])

	section("GameSettings.psyche_sound")
	gs.reset()
	var o: Dictionary = gs.psyche_sound_opts()
	check(String(o["mode"]) == "full" and _approx(o["mh"], 1.0) and _approx(o["body"], 1.0), "výchozí: Plně", "%s" % o)
	check(not gs.set_value("psyche_sound", "loud", false) and not gs.set_value("psyche_sound", 1, false), "neplatné hodnoty odmítnuty")
	check(gs.set_value("psyche_sound", "soft", false) and String(gs.psyche_sound_opts()["mode"]) == "soft", "Jemně jde nastavit")
	gs.set_value("mental_health", "muted", false)
	check(_approx(gs.psyche_sound_opts()["mh"], 0.4), "MH ztlumeno → 0,4")
	gs.set_value("mental_health", "off", false)
	check(_approx(gs.psyche_sound_opts()["mh"], 0.0), "MH vypnuto → 0")
	gs.reset()
	gs.set_value("addiction", false, false)
	check(_approx(gs.psyche_sound_opts()["body"], 0.0), "závislosti vypnuté → opilost 0")
	gs.reset()
	gs.set_value("distortion_fx", false, false)
	check(_approx(gs.psyche_sound_opts()["mh"], 0.0) and _approx(gs.psyche_sound_opts()["body"], 0.0), "zkreslení vypnuté → 0")
	gs.reset()

	section("Fuzz: nesmyslné vstupy nevybočí z mezí")
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	var junk := [NAN, INF, -INF, -1e9, 1e9, "x", null, [], {}, true, -5, 250]
	var ok := true
	var bad := ""
	var t0 := Time.get_ticks_usec()
	for i in 3000:
		var m := {}
		for k in ["low", "aversive_arousal", "arousal", "elev", "drunk", "panic", "anhedonia"]:
			if rng.randf() < 0.7:
				m[k] = junk[rng.randi() % junk.size()] if rng.randf() < 0.4 else rng.randf_range(-50.0, 150.0)
		var opts := {"mh": junk[rng.randi() % junk.size()] if rng.randf() < 0.3 else rng.randf(),
			"body": rng.randf_range(-1.0, 2.0), "mode": ["full", "soft", "off", "?", null][rng.randi() % 5]}
		var p := PsycheSound.compute(m, opts)
		for k in p:
			if not is_finite(float(p[k])):
				ok = false
				bad = "%s=%s" % [k, p[k]]
		if p["world_cut_hz"] < PsycheSound.CUT_MIN or p["world_cut_hz"] > PsycheSound.CUT_MAX or p["music_cut_hz"] < PsycheSound.CUT_MIN \
				or p["world_db"] < -9.0 or p["world_db"] > 3.0 or p["music_db"] < -7.0 or p["music_db"] > 2.0 \
				or p["presence"] < 0.6 or p["presence"] > 2.0 or p["tinnitus"] < 0.0 or p["tinnitus"] > 1.0 \
				or p["breath_rate"] < 1.0 or p["breath_rate"] > 1.35 or p["chorus_wet"] > 0.45 or p["reverb_extra"] > 0.3:
			ok = false
			bad = "%s" % p
		if opts["mode"] == "soft" and (p["tinnitus"] != 0.0 or p["chorus_wet"] != 0.0):
			ok = false
			bad = "soft %s" % p
		if opts["mode"] == "off" and not PsycheSound.is_neutral(p):
			ok = false
			bad = "off %s" % p
	var us := float(Time.get_ticks_usec() - t0) / 3000.0
	check(ok, "3000 náhodných vstupů v mezích a konečné", bad)
	check(us < 200.0, "compute ≤ 200 µs", "%.1f µs" % us)


# ------------------------------------------------------------------ syntéza

func _samples(w: AudioStreamWAV) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(w.data.size() / 2)
	for i in out.size():
		out[i] = float(w.data.decode_s16(i * 2)) / 32767.0
	return out


func _synthesis() -> void:
	section("Pískání v uších (syntéza)")
	var t1 := PsycheSound.make_tinnitus()
	var t2 := PsycheSound.make_tinnitus()
	check(t1.data == t2.data, "deterministické bajty")
	check(t1.mix_rate == 22050 and not t1.stereo and t1.format == AudioStreamWAV.FORMAT_16_BITS, "mono 22 050 Hz 16 bit")
	check(t1.loop_mode == AudioStreamWAV.LOOP_FORWARD and t1.loop_end == 88200, "smyčka 4 s")
	var s := _samples(t1)
	var peak := 0.0
	var zc := 0
	var dmax := 0.0
	for i in s.size():
		peak = maxf(peak, absf(s[i]))
		if i > 0:
			dmax = maxf(dmax, absf(s[i] - s[i - 1]))
			if (s[i] >= 0.0) != (s[i - 1] >= 0.0):
				zc += 1
	var f_est := float(zc) / 2.0 / 4.0
	check(peak > 0.45 and peak < 0.52, "špička ≈ 0,5", "%.3f" % peak)
	check(f_est > 6300.0 and f_est < 7500.0, "hlavní tón ≈ 6,8 kHz", "%.0f Hz" % f_est)
	var seam := absf(s[0] - s[s.size() - 1])
	check(seam <= dmax * 1.05, "šev smyčky není větší než běžný krok signálu", "šev %.4f, max krok %.4f" % [seam, dmax])

	section("Dech (syntéza)")
	var b1 := PsycheSound.make_breath()
	check(b1.data == PsycheSound.make_breath().data, "deterministické bajty")
	check(b1.loop_end == int(22050 * 3.2), "smyčka 3,2 s")
	var b := _samples(b1)
	var rms := func(a: float, z: float) -> float:
		var acc := 0.0
		var n := 0
		for i in range(int(a * 22050), int(z * 22050)):
			acc += b[i] * b[i]
			n += 1
		return sqrt(acc / maxf(n, 1))
	var inhale: float = rms.call(0.3, 0.9)
	var gap: float = rms.call(1.21, 1.34)
	var exhale: float = rms.call(1.6, 2.6)
	var tail: float = rms.call(2.9, 3.19)
	check(inhale > 0.05 and exhale > 0.05, "nádech i výdech slyšet", "%.3f / %.3f" % [inhale, exhale])
	check(gap < 0.002 and tail < 0.002, "pauzy tiché", "%.4f / %.4f" % [gap, tail])
	check(absf(b[0]) < 0.001 and absf(b[b.size() - 1]) < 0.01, "začátek i konec v tichu (smyčka bez švu)")
	var bp := 0.0
	for x in b:
		bp = maxf(bp, absf(x))
	check(bp > 0.4 and bp < 0.47, "špička ≈ 0,45", "%.3f" % bp)


# ------------------------------------------------------------------ sběrnice

func _count(bus: String, kind: String) -> int:
	var idx := AudioServer.get_bus_index(bus)
	var n := 0
	for i in AudioServer.get_bus_effect_count(idx):
		var e := AudioServer.get_bus_effect(idx, i)
		if e.has_meta("psyche") and String(e.get_meta("psyche")) == kind:
			n += 1
	return n


func _eff(bus: String, kind: String) -> AudioEffect:
	var idx := AudioServer.get_bus_index(bus)
	var i := PsycheSound.find_effect(idx, kind)
	return AudioServer.get_bus_effect(idx, i) if i >= 0 else null


func _eff_on(bus: String, kind: String) -> bool:
	var idx := AudioServer.get_bus_index(bus)
	return AudioServer.is_bus_effect_enabled(idx, PsycheSound.find_effect(idx, kind))


func _reverb_wet() -> float:
	var sfx := AudioServer.get_bus_index("SFX")
	for i in AudioServer.get_bus_effect_count(sfx):
		var e := AudioServer.get_bus_effect(sfx, i)
		if e is AudioEffectReverb:
			return (e as AudioEffectReverb).wet
	return -1.0


func _buses() -> void:
	section("Sběrnice a efekty")
	var ps: Node = am.psyche
	check(ps != null and ps.get_parent() == am, "AudioManager má dítě PsycheSound")
	var inner := AudioServer.get_bus_index("Inner")
	check(inner >= 0 and AudioServer.get_bus_send(inner) == &"Master", "sběrnice Inner → Master")
	check(am._heart.bus == &"Inner" and ps.get_node("Tinnitus").bus == &"Inner" and ps.get_node("Breath").bus == &"Inner",
		"tep, pískání a dech hrají na Inner (mimo filtry světa)")
	var once := true
	for bus in ["SFX", "Ambience"]:
		for kind in ["lp", "shelf", "chorus"]:
			once = once and _count(bus, kind) == 1
	ps.ensure_buses()
	ps.ensure_buses()
	for bus in ["SFX", "Ambience"]:
		for kind in ["lp", "shelf", "chorus"]:
			once = once and _count(bus, kind) == 1
	check(once, "každý efekt na SFX i Ambience právě jednou (i po opakovaném ensure_buses)")
	ps.step({}, FULL, 100.0)
	check(not _eff_on("SFX", "lp") and not _eff_on("SFX", "shelf") and not _eff_on("Ambience", "chorus"), "v klidu jsou efekty vypnuté (nic nestojí)")
	check(_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), -3.0, 0.06)
		and _approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambience")), -9.0, 0.06), "základní hlasitosti sběrnic")
	check(_approx(_reverb_wet(), 0.12, 0.004), "dozvuk interiéru beze změny", "%.3f" % _reverb_wet())

	section("Deprese na sběrnicích – plynule")
	var dep_mind := {"low": 80, "anhedonia": true}
	ps.step(dep_mind, FULL, 1.0 / 60.0)
	check(ps.current["world_db"] > -0.1, "po 1 snímku skoro beze změny (přechod)", "%.3f" % ps.current["world_db"])
	for i in 600:
		ps.step(dep_mind, FULL, 1.0 / 60.0)
	var tgt := PsycheSound.compute(dep_mind, FULL)
	var lp := _eff("SFX", "lp") as AudioEffectLowPassFilter
	check(_eff_on("SFX", "lp") and absf(lp.cutoff_hz - tgt["world_cut_hz"]) < tgt["world_cut_hz"] * 0.02, "SFX low-pass na cíli",
		"%.0f vs %.0f" % [lp.cutoff_hz, tgt["world_cut_hz"]])
	check(_eff_on("Ambience", "lp"), "tlumí i ambienci")
	check(_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), -7.5, 0.1), "SFX −3 −4,5 dB",
		"%.2f" % AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")))
	check(_approx(_reverb_wet(), 0.28, 0.01), "dozvuk 0,28 (vzdálenost)", "%.3f" % _reverb_wet())
	check(_approx(am.psyche_music_db, -4.5, 0.05) and am.music_cut_hz() < 5000.0, "hudba −4,5 dB a bez výšek",
		"%.2f dB %.0f Hz" % [am.psyche_music_db, am.music_cut_hz()])
	am.step_for_test(0.05)
	var mus := AudioServer.get_bus_index("Music")
	var want: float = am.MUSIC_BUS_DB + am.TENSION_DUCK_DB * am.tension + am.psyche_music_db
	check(_approx(AudioServer.get_bus_volume_db(mus), want, 0.1), "hlasitost hudby zahrnuje PsycheSound", "%.2f vs %.2f" % [AudioServer.get_bus_volume_db(mus), want])
	am.set_psyche_level(0.9, 130.0)
	check(_approx(am.music_cut_hz(), minf(lerpf(20000.0, 650.0, pow(0.9, 0.7)), tgt["music_cut_hz"]), tgt["music_cut_hz"] * 0.015), "ořez hudby = přísnější z úzkosti a skleslosti")
	am.set_psyche_level(0.0, 70.0)
	check(_approx(am.music_cut_hz(), tgt["music_cut_hz"], tgt["music_cut_hz"] * 0.015), "bez úzkosti platí ořez skleslosti (zápis při změně > 1 %)",
		"%.0f vs %.0f" % [am.music_cut_hz(), tgt["music_cut_hz"]])
	var w0: int = ps.stats["bus_writes"]
	for i in 30:
		ps.step(dep_mind, FULL, 1.0 / 60.0)
	check(ps.stats["bus_writes"] - w0 <= 2, "ustálený stav: (skoro) žádné zápisy na sběrnice", "%d" % (ps.stats["bus_writes"] - w0))

	section("Panika: pískání a dech na Inner")
	var pan := {"aversive_arousal": 95, "panic": true}
	for i in 240:
		ps.step(pan, FULL, 1.0 / 60.0)
	var st: Dictionary = ps.inner_state()
	check(st["tinnitus"] and st["breath"], "pískání i dech hrají", "%s" % st)
	check(st["tinnitus_db"] <= PsycheSound.TINNITUS_MAX_DB + 0.01 and st["tinnitus_db"] > PsycheSound.TINNITUS_MAX_DB - 1.0, "pískání nejvýš −27 dB", "%.2f" % st["tinnitus_db"])
	check(ps.get_node("Breath").pitch_scale > 1.25, "dech zrychlený", "%.2f" % ps.get_node("Breath").pitch_scale)
	am.speed_index = 3
	ps.step(pan, FULL, 1.0 / 60.0)
	check(_approx(ps.inner_state()["tinnitus_db"], st["tinnitus_db"] + linear_to_db(0.6), 0.3), "rychlý čas: vnitřní zvuky tišší (×0,6)")
	am.speed_index = 1
	ps.step(pan, {"mh": 1.0, "body": 1.0, "mode": "soft"}, 1.0 / 60.0)
	check(ps.inner_state()["tinnitus_db"] < st["tinnitus_db"] - 3.0, "Jemně: pískání hned klesá (doznění bez lupnutí)", "%.2f" % ps.inner_state()["tinnitus_db"])
	for i in 11:
		ps.step(pan, {"mh": 1.0, "body": 1.0, "mode": "soft"}, 1.0 / 60.0)
	check(not ps.inner_state()["tinnitus"], "Jemně: do 0,2 s pískání úplně zmizí (přístupnost)")

	section("Opilost: rozmazání")
	for i in 400:
		ps.step({"drunk": 1.0}, FULL, 1.0 / 60.0)
	var ch := _eff("SFX", "chorus") as AudioEffectChorus
	check(_eff_on("SFX", "chorus") and ch.wet > 0.4, "chorus zapnutý", "%.3f" % ch.wet)
	ps.step({"drunk": 1.0}, {"mh": 1.0, "body": 1.0, "mode": "soft"}, 1.0 / 60.0)
	check(not _eff_on("SFX", "chorus"), "Jemně: chorus hned pryč")

	section("Vypnuto platí okamžitě")
	for i in 120:
		ps.step(WORST, FULL, 1.0 / 60.0)
	ps.step(WORST, {"mh": 1.0, "body": 1.0, "mode": "off"}, 1.0 / 60.0)
	check(not _eff_on("SFX", "lp") and not _eff_on("Ambience", "shelf") and not _eff_on("SFX", "chorus") and _approx(ps.current["world_db"], 0.0),
		"jeden snímek: mix světa neutrální, efekty vypnuté")
	for i in 12:
		ps.step(WORST, {"mh": 1.0, "body": 1.0, "mode": "off"}, 1.0 / 60.0)
	st = ps.inner_state()
	check(PsycheSound.is_neutral(ps.current) and not st["tinnitus"] and not st["breath"], "do 0,2 s i vnitřní zvuky ticho (doznění)")
	check(_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), -3.0, 0.06) and _approx(_reverb_wet(), 0.12, 0.004)
		and _approx(am.psyche_music_db, 0.0), "hlasitosti a dozvuk zpět na výchozí")

	section("Výkon snímku")
	var t0 := Time.get_ticks_usec()
	for i in 500:
		ps.step({"low": 40 + (i % 40), "aversive_arousal": 60 + (i % 30), "drunk": 0.3}, FULL, 1.0 / 60.0)
	var us := float(Time.get_ticks_usec() - t0) / 500.0
	check(us < 400.0, "step ≤ 0,4 ms / snímek", "%.1f µs" % us)
	ps.step({}, FULL, 100.0)


func _menu() -> void:
	section("Menu nastavení")
	gs.reset()
	var menu := CanvasLayer.new()
	menu.set_script(SettingsMenu)
	add_child(menu)
	var opt: OptionButton = menu.find_child("PsycheSound", true, false)
	check(opt != null and opt.item_count == 3 and opt.tooltip_text.length() > 40, "volba „Zvuk podle psychiky“ se 3 režimy a popisem")
	if opt != null:
		opt.select(1)
		opt.item_selected.emit(1)
		check(String(gs.get_value("psyche_sound")) == "soft", "výběr Jemně uloží soft")
		gs.set_value("psyche_sound", "off", false)
		menu._sync_from_settings()
		check(opt.selected == 2, "menu ukáže stav z nastavení")
	menu.queue_free()
	gs.reset()


# ------------------------------------------------------------------ integrace

func _integration() -> void:
	section("Integrace: PsycheFX předává soukromý stav vlastní postavy")
	var world := Node3D.new()
	world.set_script(Main)
	world.net_config = {"mode": "offline", "audio": false, "hud": true, "camera": true, "visuals": false}
	add_child(world)
	await get_tree().process_frame
	await get_tree().process_frame
	for s in world.get_sims():
		s.think_cooldown = 1.0e9
	world.selected = 0
	var sim = world.get_sims()[0]
	sim.mental.dep.burden = 0.95
	var ok := await wait_until(func(): return float(am.psyche.current["world_cut_hz"]) < 6000.0, 6.0)
	check(ok, "skleslost vybrané postavy ztlumí svět", "%.0f Hz" % am.psyche.current["world_cut_hz"])
	gs.set_value("psyche_sound", "off", false)
	await get_tree().process_frame
	await get_tree().process_frame
	check(PsycheSound.is_neutral(am.psyche.current), "volba Vypnuto v běžící hře platí hned")
	gs.reset()
	world.selected = -1
	ok = await wait_until(func(): return float(am.psyche.current["world_cut_hz"]) > 19000.0, 8.0)
	check(ok, "bez vybrané postavy se zvuk vrátí do normálu", "%.0f Hz" % am.psyche.current["world_cut_hz"])
	sim.mental.dep.burden = 0.0
	world.queue_free()
	await get_tree().process_frame
