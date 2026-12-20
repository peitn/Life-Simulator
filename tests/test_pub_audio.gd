extends "res://tests/test_base.gd"
## PubAudio + PubAudioRig: zvuková pravidla hospody U Viaduktu ((f) zvuk, 20. 12. 2026).
## Jednotky: konstanty a mix (výhra nikdy hlasitější než roztočení), stav automatu z herního času (zavřeno =
## vypnuto, rozbitý celý provozní den, noc po pátku patří k pátku), rozložení poruch, obsah (vypnutá témata
## závislostí = automat vypnutý), svit (vypnutý nesvítí nikdy), přechodové zvuky a přeskoky času, povolené zvuky
## podle stavu, attract pauza, pozice hrací skříňky a synchronizace přes konec smyčky, plynulé mizení se
## vzdáleností, události kroku, sběrnice PubJukebox → SFX bez zesílení, fuzz nesmyslných vstupů.
## Scéna: uzel PubAudioRig v provozu (celý pátek po minutách), herní zvuky jen v aktivním stavu, výhra neovlivní
## hrací skříňku, plynulé mizení při odchodu, late join slyší stejnou pozici, výkon.
## Spuštění: godot --headless --path . res://tests/test_pub_audio.tscn
const PubAudio := preload("res://scripts/audio/pub_audio.gd")
const PubAudioRig := preload("res://scripts/audio/pub_audio_rig.gd")
const Pub := preload("res://scripts/sim/pub.gd")

## Den 0 = pondělí; pátek = den 4, sobota = den 5.
const FRI := 4


func _ready() -> void:
	watchdog_seconds = 100.0
	var clock := get_node_or_null("/root/GameClock")
	if clock:
		clock.running = false
	_run.call_deferred()


func _run() -> void:
	_units_constants()
	_units_state()
	_units_broken_distribution()
	_units_content()
	_units_glow()
	_units_transitions()
	_units_cues()
	_units_jukebox()
	_units_distance()
	_units_step_events()
	_units_bus()
	_units_fuzz()
	await _scene()
	_perf()
	finish("test_pub_audio")


static func T(day: int, hour: int, minute: int = 0) -> float:
	return float(day) * 1440.0 + float(hour) * 60.0 + float(minute)


## Najde první den >= from, kdy automat (ne)jede.
static func find_day(broken: bool, from: int = 0) -> int:
	for d in range(from, from + 2000):
		if PubAudio.broken_on(d) == broken:
			return d
	return -1


func _units_constants() -> void:
	section("Konstanty a mix")
	check(absf(PubAudio.JUKEBOX_LOOP_S - 24.0 * 4.0 * 60.0 / 88.0) < 0.001, "smyčka hrací skříňky = 24 taktů @ 88 BPM",
		str(PubAudio.JUKEBOX_LOOP_S))
	check(absf(PubAudio.ATTRACT_LOOP_S - 8.0 * 60.0 / 90.0) < 0.001, "attract smyčka = 8 dob @ 90 BPM")
	var c: Dictionary = PubAudio.CUES
	check(float(c["slot_win_small"]["db"]) <= float(c["slot_spin"]["db"]), "výhra nikdy hlasitější než roztočení")
	check(float(c["slot_win_small"]["len"]) <= 3.0, "výhra je krátká (≤ 3 s)")
	var headroom := true
	for k in c:
		headroom = headroom and float(c[k]["db"]) <= -6.0
	check(headroom, "všechny zvuky hospody pod -6 dB (rezerva proti hlasům a ambienci)")
	check(float(c["slot_attract"]["db"]) < float(c["jukebox"]["db"]), "klidová smyčka automatu tišší než hrací skříňka")
	check(not c.has("slot_win_big") and not c.has("slot_near_miss"), "velká výhra ani near-miss neexistují")
	check(PubAudio.PLAY_CUES.size() == 3, "herní zvuky jen spin / lose / win_small")


func _units_state() -> void:
	section("Stav automatu z herního času")
	var ok_day := find_day(false)
	check(ok_day >= 0, "existuje den, kdy automat jede")
	# Dorovnat na pracovní den, kdy jede (a předchozí noc není pátek/sobota).
	var d := ok_day
	while PubAudio.broken_on(d) or Pub.LATE_DAYS.has(posmod(d - 1, 7)):
		d += 1
	check(PubAudio.machine_state(T(d, 8)) == "powered_off", "ráno před otevřením vypnuto")
	check(PubAudio.machine_state(T(d, 10)) == "active", "v 10:00 jede")
	check(PubAudio.machine_state(T(d, 23, 59)) == "active", "ve 23:59 jede")
	check(PubAudio.machine_state(T(d + 1, 0, 30)) == "powered_off" or Pub.LATE_DAYS.has(posmod(d, 7)),
		"po půlnoci ve všední den vypnuto")
	# Pátek: noc do 2:00 patří k pátku.
	var fri := FRI
	while PubAudio.broken_on(fri):
		fri += 7
	check(PubAudio.machine_state(T(fri + 1, 1, 30)) == "active", "sobota 1:30 (pátečni noc) jede")
	check(PubAudio.business_day(T(fri + 1, 1, 30)) == fri, "páteční noc patří k pátku (provozní den)")
	check(PubAudio.machine_state(T(fri + 1, 2, 0)) == "powered_off", "sobota 2:00 vypnuto (zavírá se)")
	var bad := find_day(true)
	var same := true
	for m in range(10 * 60, 24 * 60, 7):
		same = same and PubAudio.machine_state(float(bad) * 1440.0 + float(m)) == "broken"
	check(bad >= 0 and same, "rozbitý celý provozní den (každá otevřená minuta)", str(bad))
	check(PubAudio.machine_state(T(bad, 9, 59)) == "powered_off", "rozbitý automat před otevřením = vypnutý")
	var det := true
	for i in 300:
		var t := float(i) * 97.3
		det = det and PubAudio.machine_state(t) == PubAudio.machine_state(t)
	check(det, "stav je čistá funkce herního času (determinismus napříč peery)")


func _units_broken_distribution() -> void:
	section("Rozložení poruch")
	var n := 0
	var streak := 0
	var max_streak := 0
	for day in 3000:
		if PubAudio.broken_on(day):
			n += 1
			streak += 1
			max_streak = maxi(max_streak, streak)
		else:
			streak = 0
	var ratio := float(n) / 3000.0
	check(ratio > 0.05 and ratio < 0.11, "porucha zhruba jednou za 12 dní", "%.3f" % ratio)
	check(max_streak <= 4, "žádné nekonečné série rozbitého automatu", str(max_streak))


func _units_content() -> void:
	section("Obsah: vypnutá témata závislostí")
	var off := true
	for s in PubAudio.STATES:
		off = off and PubAudio.presented_state(s, false) == "powered_off"
	check(off, "s vypnutými tématy je automat pro klienta vždy vypnutý")
	check(PubAudio.presented_state("active", true) == "active", "se zapnutými tématy beze změny")
	check(PubAudio.presented_state("hacked", true) == "powered_off", "neznámý stav = vypnuto")
	check(PubAudio.presented_state("", true) == "powered_off", "prázdný stav = vypnuto")


func _units_glow() -> void:
	section("Svit _glow")
	var dark := true
	for m in range(0, 7 * 1440, 13):
		dark = dark and PubAudio.glow("powered_off", float(m)) == 0.0
	check(dark, "vypnutý automat nesvítí nikdy (ani v noci)")
	check(PubAudio.glow("active", 600.0) == 1.0, "aktivní svítí naplno")
	var flick := 0
	var max_g := 0.0
	for m in 20000:
		var g := PubAudio.glow("broken", float(m))
		max_g = maxf(max_g, g)
		if g > 0.0:
			flick += 1
	var fr := float(flick) / 20000.0
	check(fr > 0.04 and fr < 0.08, "rozbitý jen občas problikne (~6 % minut)", "%.3f" % fr)
	check(max_g < 1.0 and max_g > 0.0, "probliknutí je slabší než plný svit")
	check(PubAudio.glow("nonsense", 10.0) == 0.0, "neznámý stav nesvítí")


func _units_transitions() -> void:
	section("Přechodové zvuky")
	check(PubAudio.transition_cue("active", "powered_off", 1.0) == "slot_power_down", "zavíračka = power_down")
	check(PubAudio.transition_cue("active", "broken", 1.0) == "slot_power_down", "porucha = power_down")
	check(PubAudio.transition_cue("powered_off", "active", 1.0) == "slot_power_up", "otevření = power_up")
	check(PubAudio.transition_cue("broken", "active", 1.0) == "slot_power_up", "oprava = power_up")
	check(PubAudio.transition_cue("powered_off", "broken", 1.0) == "", "rozbitý zůstane po otevření potichu")
	check(PubAudio.transition_cue("broken", "powered_off", 1.0) == "", "rozbitý při zavíračce potichu")
	check(PubAudio.transition_cue("active", "active", 1.0) == "", "beze změny nic")
	check(PubAudio.transition_cue("active", "powered_off", 60.0) == "", "přeskok času (načtení, rychlé tempo) je tichý")
	check(PubAudio.transition_cue("active", "powered_off", -1.0) == "", "čas pozpátku nic nespustí")
	check(PubAudio.transition_cue("active", "powered_off", NAN) == "", "NaN mezera nic nespustí")
	check(PubAudio.transition_cue("x", "active", 1.0) == "", "neznámý stav nic nespustí")


func _units_cues() -> void:
	section("Povolené zvuky podle stavu")
	for cue in PubAudio.PLAY_CUES:
		check(PubAudio.cue_allowed("active", cue) and not PubAudio.cue_allowed("broken", cue)
			and not PubAudio.cue_allowed("powered_off", cue), "%s jen v aktivním stavu" % cue)
	check(PubAudio.cue_allowed("broken", "slot_fault_buzz") and not PubAudio.cue_allowed("active", "slot_fault_buzz")
		and not PubAudio.cue_allowed("powered_off", "slot_fault_buzz"), "bzukot jen u rozbitého automatu")
	check(not PubAudio.cue_allowed("active", "jukebox") and not PubAudio.cue_allowed("active", "slot_attract"),
		"smyčky nejsou jednorázové zvuky")
	check(not PubAudio.cue_allowed("active", "slot_jackpot"), "neznámý zvuk odmítnut")
	check(not PubAudio.attract_plays("active", 10.0, 8.0), "attract mlčí během jednorázového zvuku a chvíli po něm")
	check(PubAudio.attract_plays("active", 12.1, 8.0), "attract se vrátí po pauze")
	check(not PubAudio.attract_plays("broken", 100.0, 0.0) and not PubAudio.attract_plays("powered_off", 100.0, 0.0),
		"rozbitý / vypnutý automat nemá attract")


func _units_jukebox() -> void:
	section("Hrací skříňka: pozice a synchronizace")
	var d := 1
	var open_t := T(d, Pub.OPEN_HOUR)
	check(PubAudio.jukebox_plays(open_t) and not PubAudio.jukebox_plays(T(d, 9)), "hraje jen v otevřené hospodě")
	check(is_zero_approx(PubAudio.jukebox_position(open_t)), "při otevření začíná od začátku")
	check(absf(PubAudio.jukebox_position(open_t + 1.0) - 1.0) < 1e-4, "herní minuta = 1 s při normálním tempu")
	check(absf(PubAudio.jukebox_position(open_t + 1.0, 2.0) - 2.0) < 1e-4, "respektuje sekundy na herní minutu")
	var wrap := PubAudio.jukebox_position(open_t + 100.0)
	check(absf(wrap - (100.0 - PubAudio.JUKEBOX_LOOP_S)) < 1e-3, "pozice se zacyklí přes konec smyčky", str(wrap))
	var fri := FRI
	var late := PubAudio.jukebox_position(T(fri + 1, 1, 0))
	var expect := fposmod((T(fri + 1, 1, 0) - T(fri, Pub.OPEN_HOUR)), PubAudio.JUKEBOX_LOOP_S)
	check(absf(late - expect) < 1e-3, "páteční noc pokračuje v páteční smyčce")
	check(PubAudio.jukebox_position(T(d, 9)) == 0.0, "zavřeno = pozice 0")
	check(PubAudio.jukebox_position(open_t + 5.0, 0.0) == 0.0 and PubAudio.jukebox_position(open_t + 5.0, NAN) == 0.0,
		"nesmyslné tempo = pozice 0")
	check(absf(PubAudio.loop_distance(65.3, 0.1) - (PubAudio.JUKEBOX_LOOP_S - 65.2)) < 1e-3,
		"vzdálenost pozic přes konec smyčky")
	check(not PubAudio.needs_resync(65.3, 0.1), "malý rozdíl přes konec smyčky nevyžaduje skok")
	check(PubAudio.needs_resync(10.0, 30.0), "velký rozdíl se srovná")


func _units_distance() -> void:
	section("Vzdálenost: plynulé mizení")
	check(PubAudio.distance_gain(0.0) == 1.0 and PubAudio.distance_gain(PubAudio.HEAR_FULL_M) == 1.0, "zblízka naplno")
	check(PubAudio.distance_gain(PubAudio.HEAR_MAX_M) == 0.0 and PubAudio.distance_gain(50.0) == 0.0, "daleko ticho")
	var mono := true
	var max_step := 0.0
	var prev := 1.0
	var x := 0.0
	while x <= 20.0:
		var g := PubAudio.distance_gain(x)
		mono = mono and g <= prev + 1e-6
		max_step = maxf(max_step, absf(g - prev))
		prev = g
		x += 0.05
	check(mono, "zisk se vzdáleností nikdy neroste")
	check(max_step < 0.03, "žádný skok (max změna na 5 cm)", "%.4f" % max_step)
	check(PubAudio.distance_gain(NAN) == 0.0 and PubAudio.distance_gain(INF) == 0.0, "NaN / INF = ticho")
	var g2 := 1.0
	var worst := 0.0
	for i in 120:
		var n := PubAudio.smooth_gain(g2, 0.0, 1.0 / 60.0)
		worst = maxf(worst, g2 - n)
		g2 = n
	check(worst < 0.03, "vyhlazení: žádný střih při odchodu (max pokles za snímek)", "%.4f" % worst)
	check(g2 < 0.05, "za 2 s prakticky dozní", "%.4f" % g2)
	check(PubAudio.gain_db("jukebox", 0.0) == -80.0 and PubAudio.gain_db("nope", 1.0) == -80.0, "ticho = -80 dB")
	check(is_equal_approx(PubAudio.gain_db("jukebox", 1.0), float(PubAudio.CUES["jukebox"]["db"])), "plný zisk = úroveň zvuku")


func _units_step_events() -> void:
	section("Události kroku herního času")
	var d := find_day(false, 1)
	while PubAudio.broken_on(d) or Pub.LATE_DAYS.has(posmod(d - 1, 7)) or Pub.LATE_DAYS.has(posmod(d, 7)):
		d += 1
	var ev := PubAudio.step_events(T(d, 9, 59), T(d, 10, 0), true)
	check(ev.size() == 1 and ev[0]["cue"] == "slot_power_up", "otevření = power_up", str(ev))
	ev = PubAudio.step_events(T(d, 23, 59), T(d + 1, 0, 0), true)
	check(ev.size() == 1 and ev[0]["cue"] == "slot_power_down", "zavíračka = power_down", str(ev))
	ev = PubAudio.step_events(T(d, 9), T(d, 12), true)
	check(ev.is_empty(), "přeskok přes otevření je tichý")
	var quiet := true
	var t := 0.0
	while t < 7.0 * 1440.0:
		quiet = quiet and PubAudio.step_events(t, t + 1.0, false).is_empty()
		t += 1.0
	check(quiet, "vypnutá témata závislostí: týden po minutách bez jediného zvuku automatu")
	# Rozbitý den: bzukot jen při probliknutí, nikdy power_up.
	var b := find_day(true, 1)
	var buzz := 0
	var flick := 0
	var ups := 0
	t = T(b, 9, 0)
	while t < T(b, 23, 59):
		for e in PubAudio.step_events(t, t + 1.0, true):
			if e["cue"] == "slot_fault_buzz":
				buzz += 1
			elif e["cue"] == "slot_power_up":
				ups += 1
		if PubAudio.flicker_at(t + 1.0) and PubAudio.machine_state(t + 1.0) == "broken":
			flick += 1
		t += 1.0
	check(buzz == flick and buzz > 0, "bzukot přesně při probliknutí rozbitého automatu", "%d/%d" % [buzz, flick])
	check(ups == 0, "rozbitý den bez power_up")
	check(PubAudio.step_events(NAN, 5.0, true).is_empty() and PubAudio.step_events(5.0, INF, true).is_empty(),
		"NaN/INF čas nic nespustí")


func _units_bus() -> void:
	section("Sběrnice PubJukebox")
	var idx := PubAudio.ensure_bus()
	check(idx >= 0 and AudioServer.get_bus_name(idx) == PubAudio.BUS, "sběrnice existuje")
	check(PubAudio.ensure_bus() == idx, "ensure_bus je idempotentní")
	var send := String(AudioServer.get_bus_send(idx))
	var sfx_exists := AudioServer.get_bus_index("SFX") >= 0
	check(send == ("SFX" if sfx_exists else "Master"), "posílá do SFX (PsycheSound ji tlumí jako svět)", send)
	var kinds := []
	var boost := false
	for i in AudioServer.get_bus_effect_count(idx):
		var fx := AudioServer.get_bus_effect(idx, i)
		kinds.append(fx.get_class())
		if fx is AudioEffectAmplify and (fx as AudioEffectAmplify).volume_db > 0.0:
			boost = true
		if fx is AudioEffectDistortion and (fx as AudioEffectDistortion).post_gain > 0.0:
			boost = true
	check(kinds.has("AudioEffectHighPassFilter") and kinds.has("AudioEffectLowPassFilter"), "EQ malého reproduktoru",
		str(kinds))
	check(not boost, "nic na sběrnici nezesiluje")
	check(AudioServer.get_bus_volume_db(idx) <= 0.0, "sběrnice nemá kladný zisk")


func _units_fuzz() -> void:
	section("Fuzz nesmyslných vstupů")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2012
	var vals := [NAN, INF, -INF, 1e300, -1e300, -1.0, 0.0, 1e10, -1e10]
	var ok := true
	for i in 4000:
		var t: float = vals[rng.randi() % vals.size()] if rng.randf() < 0.3 else rng.randf_range(-1e6, 1e7)
		var s := PubAudio.machine_state(t)
		ok = ok and PubAudio.STATES.has(s)
		var g := PubAudio.glow(s, t)
		ok = ok and g >= 0.0 and g <= 1.0
		var p := PubAudio.jukebox_position(t, rng.randf_range(-2.0, 3.0))
		ok = ok and is_finite(p) and p >= 0.0 and p < PubAudio.JUKEBOX_LOOP_S + 1e-6
		var dg := PubAudio.distance_gain(rng.randf_range(-100.0, 100.0) if i % 2 else t)
		ok = ok and dg >= 0.0 and dg <= 1.0
		var ev := PubAudio.step_events(t, t + rng.randf_range(-10.0, 10.0), rng.randf() < 0.5)
		ok = ok and ev.size() <= 2
	check(ok, "4000 nesmyslných vstupů: platné stavy a rozsahy, žádný pád")
	check(PubAudio.machine_state(1e300) == "powered_off" and PubAudio.machine_state(NAN) == "powered_off",
		"mimo rozsah času = vypnuto")


# ------------------------------------------------------------------ scéna
func _rig() -> Node3D:
	var r: Node3D = PubAudioRig.new()
	r.allows_addiction_override = true
	r.set_process(false)   # krokujeme ručně
	add_child(r)
	return r


func _scene() -> void:
	section("Scéna: PubAudioRig v provozu")
	var fri := FRI
	while PubAudio.broken_on(fri):
		fri += 7
	var r := _rig()
	await get_tree().process_frame
	check(r.get_node_or_null("Jukebox") is AudioStreamPlayer3D and r.get_node_or_null("SlotOneShot") != null,
		"rig vytvořil přehrávače")
	check(String(r.get_node("Jukebox").bus) == PubAudio.BUS, "hrací skříňka hraje přes PubJukebox")
	var glows := []
	r.glow_changed.connect(func(v): glows.append(v))
	var near := r.to_global(r.jukebox_position) + Vector3(1.0, 0.0, 0.0)
	# Pátek 9:58 → sobota 2:05 po herních minutách (1 min = 1 s reálně).
	var t := T(fri, 9, 58)
	while t <= T(fri + 1, 2, 5):
		r.step(t, 1.0, near)
		t += 1.0
	check(r.cue_count("slot_power_up") == 1, "jedno zapnutí při otevření", str(r.stats))
	check(r.cue_count("slot_power_down") == 1, "jedno vypnutí po páteční noci", str(r.stats))
	check(r.state == "powered_off" and r.glow_value == 0.0, "po zavíračce tma")
	check(glows.size() >= 2 and glows[0] == 1.0 and glows[glows.size() - 1] == 0.0, "svit: rozsvícení a zhasnutí", str(glows))
	check(not r.play_cue("slot_spin"), "zavřeno: automat nejde roztočit")
	# Den provozu: herní zvuky.
	t = T(fri + 7 * 1, 18)
	while PubAudio.broken_on(PubAudio.business_day(t)):
		t += 7.0 * 1440.0
	r.step(t, 10.0, near)
	r.step(t + 1.0, 1.0, near)
	check(r.state == "active", "večer jede")
	for i in 200:
		r.step(t + 1.0 + float(i) / 60.0, 1.0 / 60.0, near)
	var jb_before: float = r.jukebox_gain
	check(jb_before > 0.9, "u hrací skříňky je slyšet naplno", "%.3f" % jb_before)
	check(r.play_cue("slot_spin"), "roztočení zazní")
	check(r.oneshot_active(), "jednorázový zvuk běží")
	check(r.play_cue("slot_win_small"), "malá výhra zazní")
	check(not r.play_cue("slot_jackpot") and not r.play_cue("slot_fault_buzz"), "neznámý / cizí zvuk odmítnut")
	var at_before: float = r.attract_gain
	for i in 30:
		r.step(t + 5.0 + float(i) / 60.0, 1.0 / 60.0, near)
	check(absf(r.jukebox_gain - jb_before) < 0.01, "výhra hrací skříňku neztlumí ani nezesílí")
	check(r.attract_gain <= at_before + 1e-6, "během výhry se attract nespouští")
	# Odchod pryč: plynulé mizení, žádný střih.
	var far := r.to_global(r.jukebox_position) + Vector3(40.0, 0.0, 0.0)
	var worst := 0.0
	var prev: float = r.jukebox_gain
	for i in 240:
		r.step(t + 10.0 + float(i) / 60.0, 1.0 / 60.0, far)
		worst = maxf(worst, prev - r.jukebox_gain)
		prev = r.jukebox_gain
	check(worst < 0.03 and r.jukebox_gain < 0.02, "odchod: plynulé dožnění bez střihu", "%.4f / %.4f" % [worst, r.jukebox_gain])
	r.queue_free()
	# Rozbitý den: tma, bzukot jen při probliknutí, herní zvuky odmítnuty.
	var bad := find_day(true, 7)
	var rb := _rig()
	await get_tree().process_frame
	t = T(bad, 9, 50)
	var flick := 0
	while t <= T(bad, 22, 0):
		rb.step(t, 1.0, near)
		if rb.state == "broken" and PubAudio.flicker_at(t):
			flick += 1
		t += 1.0
	check(rb.state == "broken", "rozbitý den: stav broken")
	check(rb.cue_count("slot_power_up") == 0, "rozbitý automat se nerozsvítí")
	check(rb.cue_count("slot_fault_buzz") > 0 and rb.cue_count("slot_fault_buzz") <= flick, "bzukot při probliknutí",
		"%d/%d" % [rb.cue_count("slot_fault_buzz"), flick])
	check(not rb.play_cue("slot_spin"), "rozbitý automat nejde roztočit")
	rb.queue_free()
	# Vypnutá témata: žádný zvuk ani svit automatu, hrací skříňka hraje dál.
	var rc := _rig()
	rc.allows_addiction_override = false
	await get_tree().process_frame
	t = T(fri, 9, 55)
	var lit := false
	while t <= T(fri, 12):
		rc.step(t, 1.0, near)
		lit = lit or rc.glow_value > 0.0
		t += 1.0
	check(not lit and (rc.stats["cues"] as Dictionary).is_empty(), "vypnutá témata: automat tmavý a tichý")
	check(rc.jukebox_gain > 0.5, "hrací skříňka hraje i s vypnutými tématy")
	rc.queue_free()
	# Late join: druhý klient přijde o 300 s později a slyší stejné místo ve smyčce.
	var a := _rig()
	var b := _rig()
	await get_tree().process_frame
	var t0 := T(fri, 10) + 7.0
	var dt := 1.0 / 30.0
	var steps := 0
	while steps < 30 * 300:
		a.step(t0 + float(steps) * dt, dt, near)
		steps += 1
	var tj := t0 + float(steps) * dt
	b.step(tj, dt, near)
	a.step(tj, dt, near)
	var diff := PubAudio.loop_distance(a.jukebox_pos, b.jukebox_pos)
	check(diff < 0.2, "late join: stejná pozice hrací skříňky (±0,2 s)", "%.3f" % diff)
	check(int(b.stats["resyncs"]) == 1, "pozdě příchozí se srovnal jednou")
	# Zrychlené tempo (3 herní min / s): hrací skříňka hraje dál reálným časem a vzdálí se; po návratu
	# k normálnímu tempu se jednou srovná, takže se peeři zase shodnou (Gemini review #1).
	a.normal_speed = false
	var tf := tj
	for i in 30 * 20:
		tf += 3.0 * dt
		a.step(tf, dt, near)
	var drift := PubAudio.loop_distance(a.jukebox_pos, PubAudio.jukebox_position(tf))
	check(drift > PubAudio.RESYNC_TOL_S, "ve zrychleném tempu se pozice od herního času vzdálí", "%.2f" % drift)
	var rs: int = int(a.stats["resyncs"])
	a.normal_speed = true
	tf += dt
	a.step(tf, dt, near)
	check(int(a.stats["resyncs"]) == rs + 1 and PubAudio.loop_distance(a.jukebox_pos, PubAudio.jukebox_position(tf)) < 0.1,
		"návrat k normálnímu tempu: jedno srovnání s herním časem")
	tf += dt
	a.step(tf, dt, near)
	check(int(a.stats["resyncs"]) == rs + 1, "srovnání jen jednou, ne každý snímek")
	a.queue_free()
	b.queue_free()
	# Přepnutí tématu závislostí za běhu nespustí power_down/up (stav je jen prezentace).
	var rt := _rig()
	await get_tree().process_frame
	var ton := T(fri, 18)
	for i in 5:
		rt.step(ton + float(i), 1.0, near)
	var before: Dictionary = (rt.stats["cues"] as Dictionary).duplicate()
	rt.allows_addiction_override = false
	rt.step(ton + 5.0, 1.0, near)
	check(rt.state == "powered_off" and rt.glow_value == 0.0, "vypnutí témat za běhu: automat hned tmavý")
	rt.allows_addiction_override = true
	rt.step(ton + 6.0, 1.0, near)
	check(rt.state == "active", "zapnutí témat: automat zase jede")
	check(rt.cue_count("slot_power_down") == int(before.get("slot_power_down", 0))
		and rt.cue_count("slot_power_up") == int(before.get("slot_power_up", 0)),
		"přepnutí nastavení nepustí přechodový zvuk")
	# Znovuvložení uzlu: žádný falešný přechod z minulého běhu (Gemini review #5).
	rt.step(T(fri + 1, 1, 58), 1.0, near)   # páteční noc, ještě otevřeno
	var downs: int = rt.cue_count("slot_power_down")
	remove_child(rt)
	add_child(rt)
	rt.step(T(fri + 1, 2, 1), 1.0, near)    # 3 min později, po zavíračce
	check(rt.state == "powered_off" and rt.cue_count("slot_power_down") == downs,
		"po znovuvložení uzlu se předchozí čas nepoužije (žádný falešný přechodový zvuk)")
	rt.queue_free()


func _perf() -> void:
	section("Výkon")
	var t0 := Time.get_ticks_usec()
	var n := 0
	for i in 20000:
		var t := float(i) * 3.7
		n += PubAudio.step_events(t, t + 1.0, true).size()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	check(ms < 1500.0, "20 000 kroků událostí pod 1,5 s", "%.1f ms (%d)" % [ms, n])
