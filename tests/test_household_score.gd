extends "res://tests/test_base.gd"
## Adaptivní hudba „Tíha“ (běh 27. 11. 2026 večer): ScoreSnapshot (tlak domácnosti), HouseholdScore (režisér vrstev),
## zvuky dopisu a odchodu / návratu (EngineSfx).
## Jednotky: kvantizace a sanitizace snapshotu (NaN, inf, text, záporné, obří čísla), váha (samotné tajemství
## skladbu nespustí), cílová zesílení vrstev (strop součtu, rychlý čas), hystereze vstupu / odchodu.
## Soubory: pět stemů stejné délky 32 s, mono 22 050 Hz 16 bit, bez ticha a přebuzení, šev smyčky; tři SFX.
## Scéna se skutečným světem (offline): peníze (účty po splatnosti, odpojený proud), studená válka, skleslost
## (deprese jen při povoleném obsahu, ztlumený režim slabší), tajemství (lichvář, hazard, kšeft, románek), dopisy
## (upomínka, výzva k vystěhování, dopis z policie), net_detail nese snapshot, veřejná replikace ne, vypnutí,
## režisér s AudioManagerem (vstup, vrstvy podle tlaku, dopis jen při změně a ne při přepnutí postavy, odchod
## po poklesu tlaku, zastavení), zvuky odchodu / návratu (první pozorování ticho, rychlý čas bez zvuku), výkon.
## Spuštění: godot_run scene=res://tests/test_household_score.tscn
const ScoreSnapshot := preload("res://scripts/sim/score_snapshot.gd")
const HouseholdScore := preload("res://scripts/audio/household_score.gd")
const EngineSfx := preload("res://scripts/audio/engine_sfx.gd")
const WavLoader := preload("res://scripts/audio/wav_loader.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const HustleHooks := preload("res://scripts/sim/hustle_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const Main := preload("res://main.gd")
var clock: Node
var settings: Node


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_snapshot()
	_units_director()
	_source_modes()
	_files()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_household_score")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ snapshot
func _units_snapshot() -> void:
	section("ScoreSnapshot: kvantizace, sanitizace, váha")
	check(is_equal_approx(ScoreSnapshot.q(0.123), 0.1) and is_equal_approx(ScoreSnapshot.q(0.126), 0.15), "kvantizace po 0,05")
	check(ScoreSnapshot.q(NAN) == 0.0 and ScoreSnapshot.q(INF) == 0.0 and ScoreSnapshot.q(-3.0) == 0.0 and ScoreSnapshot.q(7.0) == 1.0,
		"NaN / inf / mimo rozsah → meze")
	var e := ScoreSnapshot.empty()
	check(e.keys().size() == ScoreSnapshot.KEYS.size() and int(e["letters"]) == 0, "prázdný snapshot má všechny klíče")
	var bad := [null, 5, "x", [], {"money": "hodně"}, {"money": NAN, "low": INF, "conflict": -1, "secret": 9, "letters": -5},
		{"letters": 1.0e30}, {"letters": NAN}, {"money": 0.5, "evil": "payload"}]
	var ok := true
	for d in bad:
		var s := ScoreSnapshot.sanitize(d)
		ok = ok and s.keys().size() == 5
		for k in ["money", "conflict", "low", "secret"]:
			ok = ok and float(s[k]) >= 0.0 and float(s[k]) <= 1.0 and is_finite(float(s[k]))
		ok = ok and int(s["letters"]) >= 0 and int(s["letters"]) <= ScoreSnapshot.MAX_LETTERS
		ok = ok and not s.has("evil")
	check(ok, "sanitizace %d vadných vstupů → jen čísla v mezích, žádné cizí klíče" % bad.size())
	var fz := RandomNumberGenerator.new()
	fz.seed = 99
	var fok := true
	for i in 300:
		var d := {}
		for k in ScoreSnapshot.KEYS:
			match fz.randi_range(0, 4):
				0: d[k] = fz.randf_range(-1e9, 1e9)
				1: d[k] = fz.randi()
				2: d[k] = str(fz.randi())
				3: d[k] = [fz.randf()]
				_: pass
		var s := ScoreSnapshot.sanitize(d)
		fok = fok and ScoreSnapshot.weight(s) >= 0.0 and ScoreSnapshot.weight(s) <= 1.0
	check(fok, "fuzz 300 snapshotů: váha vždy 0..1")
	check(is_equal_approx(float(ScoreSnapshot.sanitize({"money": 0.42})["money"]), 0.4), "platná hodnota projde kvantizovaná")
	check(ScoreSnapshot.weight({"secret": 1.0}) < HouseholdScore.ENTER, "samotné tajemství skladbu nespustí")
	check(is_equal_approx(ScoreSnapshot.weight({"money": 0.5, "secret": 1.0}), 0.5), "váha = nejsilnější složka")


# ------------------------------------------------------------------ režisér (čisté funkce)
func _units_director() -> void:
	section("HouseholdScore: vrstvy a hystereze")
	var off := HouseholdScore.layer_targets({"money": 1.0}, false, 1)
	var all0 := true
	for k in off:
		all0 = all0 and float(off[k]) == 0.0
	check(all0 and off.size() == HouseholdScore.STEMS.size(), "neaktivní skladba = všechny vrstvy 0")
	var t := HouseholdScore.layer_targets({"money": 0.6, "conflict": 0.0, "low": 0.2, "secret": 0.0}, true, 1)
	check(is_equal_approx(float(t["score_bed"]), HouseholdScore.BED_GAIN), "základ hraje vždy")
	check(is_equal_approx(float(t["score_money"]), 0.54) and float(t["score_conflict"]) == 0.0 and is_equal_approx(float(t["score_low"]), 0.17),
		"vrstvy podle složek (peníze 0,54, skleslost 0,17)")
	var full := HouseholdScore.layer_targets({"money": 1.0, "conflict": 1.0, "low": 1.0, "secret": 1.0}, true, 1)
	var sum := 0.0
	for k in ["score_money", "score_conflict", "score_low", "score_secret"]:
		sum += float(full[k])
	check(absf(sum - HouseholdScore.LAYER_SUM_CAP) < 0.001, "strop součtu vrstev %.2f" % sum)
	var fast := HouseholdScore.layer_targets({"money": 0.6}, true, 3)
	check(is_equal_approx(float(fast["score_bed"]), HouseholdScore.BED_GAIN * HouseholdScore.FAST_SPEED_MULT), "rychlý čas ztiší skladbu")
	check(not HouseholdScore.next_active(false, 0.34, 0.0) and HouseholdScore.next_active(false, 0.35, 0.0), "vstup od 0,35")
	check(HouseholdScore.next_active(true, 0.25, 100.0), "mezi prahy zůstává")
	check(HouseholdScore.next_active(true, 0.1, 5.0), "pod prahem, ale krátce aktivní → zůstává")
	check(not HouseholdScore.next_active(true, 0.1, HouseholdScore.MIN_ACTIVE), "pod prahem po minimální době → odchází")


# ------------------------------------------------------------------ koho peer poslouchá (síť)
func _source_modes() -> void:
	section("Zdroj snapshotu: offline / host / klient")
	var Stub = load("res://tests/score_stubs.gd")
	var Pup := GDScript.new()
	Pup.source_code = "extends Node3D\nvar net_detail := {}\n"
	Pup.reload()
	var world: Node = Stub.new()
	var net: Node = Stub.new()
	world.net = net
	var mine := Node3D.new()
	mine.set_script(Pup)
	mine.name = "Mine"
	var other := Node3D.new()
	other.set_script(Pup)
	other.name = "Other"
	world.sims = [mine, other]
	world.selected = other
	world.authority_snaps = {"Mine": {"money": 0.2, "conflict": 0.0, "low": 0.0, "secret": 0.0, "letters": 1},
		"Other": {"money": 0.9, "conflict": 0.9, "low": 0.9, "secret": 1.0, "letters": 7}}
	var Am := GDScript.new()
	Am.source_code = "extends Node\nvar main\nvar current_track := \"\"\nvar speed_index := 1\n"
	Am.reload()
	var fake_am := Node.new()
	fake_am.set_script(Am)
	fake_am.main = world
	var hs := HouseholdScore.new()
	hs.am = fake_am
	# offline: vybraná postava
	net.mode = "offline"
	var src: Dictionary = hs.source()
	check(String(src["key"]) == "Other" and float(src["snap"]["money"]) == 0.9, "offline: poslouchá vybranou postavu")
	# host: jen vlastní postava (my_sim), i když má vybranou cizí
	net.mode = "host"
	net.my_sim = "Mine"
	world.snapshot_calls.clear()
	src = hs.source()
	check(String(src["key"]) == "Mine" and is_equal_approx(float(src["snap"]["money"]), 0.2) and not world.snapshot_calls.has("Other"),
		"host: jen vlastní postava, cizí snapshot se ani nepočítá")
	net.my_sim = ""
	check(String(hs.source()["key"]) == "" and ScoreSnapshot.weight(hs.source()["snap"]) == 0.0, "host bez postavy: ticho")
	# klient: soukromý net_detail vlastní loutky (sanitizovaný), nikdy výpočet ani cizí loutka
	net.mode = "client"
	net.my_sim = "Mine"
	mine.net_detail = {"score": {"money": 0.66, "conflict": "x", "low": NAN, "secret": 1, "letters": 3, "evil": 1}}
	other.net_detail = {"score": {"money": 1.0}}
	world.snapshot_calls.clear()
	src = hs.source()
	check(String(src["key"]) == "Mine" and is_equal_approx(float(src["snap"]["money"]), 0.65) and float(src["snap"]["conflict"]) == 0.0
		and float(src["snap"]["low"]) == 0.0 and int(src["snap"]["letters"]) == 3 and not src["snap"].has("evil"),
		"klient: vlastní net_detail, sanitizovaný")
	check(world.snapshot_calls.is_empty(), "klient snapshot nepočítá (není autorita)")
	mine.net_detail = {}
	check(ScoreSnapshot.weight(hs.source()["snap"]) == 0.0, "klient bez soukromých dat: ticho")
	hs.free()
	fake_am.free()
	mine.free()
	other.free()
	world.free()
	net.free()


# ------------------------------------------------------------------ soubory
func _files() -> void:
	section("Soubory skladby a zvuků")
	var len0 := -1
	for id in HouseholdScore.STEMS:
		var info := _wav(EngineSfx.path(id))
		check(not info.is_empty(), "%s existuje a je 16bit PCM" % id)
		if info.is_empty():
			continue
		check(int(info["ch"]) == 1 and int(info["sr"]) == 22050, "%s: mono 22 050 Hz" % id)
		check(absf(float(info["sec"]) - 32.0) < 0.001, "%s: přesně 32 s (8 taktů při 60 BPM)" % id, "%.3f" % info["sec"])
		if len0 < 0:
			len0 = int(info["n"])
		check(int(info["n"]) == len0, "%s: stejná délka jako základ (vrstvy zůstanou v taktu)" % id)
		check(float(info["peak"]) > 0.2 and float(info["peak"]) <= 0.8 and float(info["rms"]) > 0.01,
			"%s: není ticho ani přebuzené" % id, "peak %.2f rms %.3f" % [info["peak"], info["rms"]])
		check(float(info["seam"]) <= maxf(0.035, float(info["p99"]) * 1.5) or float(info["seam"]) <= float(info["onset"]),
			"%s: šev smyčky není cvaknutí" % id, "šev %.3f p99 %.3f" % [info["seam"], info["p99"]])
		check(FileAccess.get_file_as_string(EngineSfx.path(id) + ".import").contains("keep"), "%s: .import keep" % id)
	for id in ["sfx_letter", "sfx_door_leave", "sfx_door_return"]:
		var info := _wav(EngineSfx.path(id))
		check(not info.is_empty() and float(info["sec"]) > 0.8 and float(info["sec"]) < 4.0 and float(info["peak"]) > 0.2 and float(info["peak"]) <= 0.8,
			"%s: krátký zvuk 0,8–4 s, slyšitelný" % id)
		check(EngineSfx.ALL_IDS.has(id), "%s v seznamu souborů EngineSfx" % id)


func _wav(p: String) -> Dictionary:
	var s := WavLoader.load_wav(p, false)
	if s == null:
		return {}
	var d: PackedByteArray = s.data
	var ch := 2 if s.stereo else 1
	var n := d.size() / (2 * ch)
	var peak := 0.0
	var acc := 0.0
	var diffs := PackedFloat32Array()
	var prev := 0.0
	for i in n:
		var v := d.decode_s16(i * 2 * ch) / 32768.0
		peak = maxf(peak, absf(v))
		acc += v * v
		if i > 0:
			diffs.append(absf(v - prev))
		prev = v
	diffs.sort()
	var first := d.decode_s16(0) / 32768.0
	var last := d.decode_s16((n - 1) * 2 * ch) / 32768.0
	# Nástup noty přímo na první době: jako šev připustíme skok menší než nejsilnější nástup ve stopě.
	return {"ch": ch, "sr": s.mix_rate, "n": n, "sec": n / float(s.mix_rate), "peak": peak, "rms": sqrt(acc / maxf(1.0, n)),
		"seam": absf(first - last), "p99": diffs[int(diffs.size() * 0.99)] if diffs.size() > 0 else 0.0,
		"onset": diffs[diffs.size() - 1] if diffs.size() > 0 else 0.0}


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "ScoreWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": true, "bills": true}
	if dir != "":
		cfg["save_directory"] = dir
	w.net_config = cfg
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _scene() -> void:
	section("Scéna: tlak domácnosti")
	var w := _world(71, "user://test-score-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr")
	if jana == null or petr == null:
		return
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	w.bills_ai = false
	w.gambling_ai = false
	w.hustle_ai = false
	w.careers_enabled = false
	var b = w.dynamics.bills
	var jn := String(jana.sim_name)
	var pn := String(petr.sim_name)
	for s in w.sims:
		b.ai_day[String(s.sim_name)] = 2
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")
	for s in [jana, petr]:
		s.mental.dep.burden = 0.0
		s.mood.value = 10.0
	var s0: Dictionary = w.score_snapshot(jana)
	check(float(s0["money"]) < 0.2 and float(s0["conflict"]) == 0.0 and float(s0["secret"]) == 0.0 and float(s0["low"]) == 0.0,
		"klidná domácnost: žádný tlak (%s)" % str(s0))
	check(ScoreSnapshot.weight(s0) < HouseholdScore.ENTER, "klid = skladba nehraje")

	section("Peníze")
	var day: int = b.day_of(clock.total_minutes)
	b.add_bill("rent", 9000, day - 20, day - 10)
	var s1: Dictionary = w.score_snapshot(jana)
	check(float(s1["money"]) >= 0.35, "nájem po splatnosti → tlak peněz %.2f" % float(s1["money"]))
	b.power_off = true
	check(float(w.score_snapshot(jana)["money"]) > float(s1["money"]), "odpojený proud tlak zvedne")
	b.power_off = false

	section("Konflikt")
	var now: float = clock.total_minutes
	for k in 3:
		w.dynamics.cold_war.note(jn, pn, "argue", now + k)
	var st: int = w.dynamics.cold_war.stage(jn, pn)
	var c1 := float(w.score_snapshot(jana)["conflict"])
	check(st >= 1 and c1 >= 0.45, "hádky → stupeň %d, konflikt %.2f" % [st, c1])
	check(float(w.score_snapshot(petr)["conflict"]) == c1, "konflikt je symetrický (oba to cítí)")

	section("Skleslost a nastavení obsahu")
	jana.mental.dep.burden = 0.8
	check(is_equal_approx(float(w.score_snapshot(jana)["low"]), 0.8), "deprese 0,8 → skleslost 0,8")
	settings.set_value("mental_health", "muted", false)
	var lm := float(w.score_snapshot(jana)["low"])
	check(lm < 0.8 and lm >= 0.4, "ztlumený režim: skleslost slabší (%.2f)" % lm)
	settings.set_value("mental_health", "off", false)
	check(float(w.score_snapshot(jana)["low"]) == 0.0, "vypnutá témata: deprese do hudby nevstupuje")
	jana.mood.value = -70.0
	check(is_equal_approx(float(w.score_snapshot(jana)["low"]), ScoreSnapshot.MOOD_LOW_SHARE), "špatná nálada zní i bez témat duševního zdraví")
	settings.reset()
	jana.mood.value = 10.0
	jana.mental.dep.burden = 0.0

	section("Tajemství")
	var dyn = w.dynamics
	check(not ScoreSnapshot.has_secret(dyn, jn), "zatím bez tajemství")
	check(dyn.hustle.ensure(jn), "záznam šedé ekonomiky")
	if dyn.hustle.people.has(jn):
		dyn.hustle.people[jn]["hidden"] = 500
		check(ScoreSnapshot.has_secret(dyn, jn) and float(w.score_snapshot(jana)["secret"]) == 1.0, "tajný příjem z kšeftu")
		dyn.hustle.people[jn]["hidden"] = 0
	dyn.infidelity.affairs["X|Y"] = {"since": now, "last": now, "dates": 1, "betrays": {jn: pn}, "known_by": []}
	check(dyn.infidelity.has_secret_affair(jn) and not dyn.infidelity.has_secret_affair(pn), "tajný románek (jen u toho, kdo zrazuje)")
	dyn.infidelity.affairs["X|Y"]["known_by"] = [pn]
	check(not dyn.infidelity.has_secret_affair(jn), "partner ví → už to není tajemství")
	dyn.infidelity.affairs.erase("X|Y")
	check(not ScoreSnapshot.has_secret(dyn, pn), "Petr bez tajemství")

	section("Dopisy domů")
	var l0 := int(w.score_snapshot(jana)["letters"])
	BillsHooks._apply_event(w, b, {"kind": "late_fee"}, now, day)
	check(int(w.score_snapshot(jana)["letters"]) == l0 + 1 and int(w.score_snapshot(petr)["letters"]) >= 1, "upomínka: dopis oběma doma")
	BillsHooks._apply_event(w, b, {"kind": "evict_notice"}, now, day)
	check(int(w.score_snapshot(jana)["letters"]) == l0 + 2, "výzva k vystěhování: další dopis")
	var pl := int(w.score_snapshot(petr)["letters"])
	check(dyn.hustle.ensure(jn), "Jana v šedé ekonomice")
	var hev := {"kind": "gig", "name": jn, "gig": "fence", "pay": 0, "caught": true, "fine": 3000, "record_added": true,
		"fraud": false, "relapse": false, "hidden": false, "crime": true, "aborted": false, "first_record": true, "heat": 0.3}
	w.lot.adjust_funds(5000 - int(w.lot.funds), now, "test", "")
	HustleHooks._apply_gig(w, jana, hev, now)
	check(int(w.score_snapshot(petr)["letters"]) == pl + 1 and int(w.score_snapshot(jana)["letters"]) == l0 + 3,
		"dopis z policie: Petr doma i Jana")
	jana.mental.dep.burden = 0.0

	section("Soukromí")
	jana._detail_dirty = true
	var det: Dictionary = jana._build_detail()
	check(det.has("score") and det["score"] == w.score_snapshot(jana), "net_detail (jen vlastníkovi) nese snapshot")
	check(not NetSession.SYNC_PROPS.has("net_detail") and not NetSession.SYNC_PROPS.has("score"), "veřejná replikace snapshot nenese")
	w.score_enabled = false
	check(ScoreSnapshot.weight(w.score_snapshot(jana)) == 0.0, "vypnuto = prázdný snapshot")
	w.score_enabled = true

	section("Výkon")
	var t0 := Time.get_ticks_usec()
	for i in 200:
		w.score_snapshot(jana)
	var per := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per < 0.5, "snapshot %.3f ms" % per)

	await _director(w, jana, petr)
	await _doors(w, jana)
	w.queue_free()
	await get_tree().process_frame


func _director(w: Node, jana: Node, petr: Node) -> void:
	section("Režisér s AudioManagerem")
	var am := get_node_or_null("/root/AudioManager")
	check(am != null and am.score != null and am.score.stems_loaded(), "AudioManager má HouseholdScore s načtenými stemy")
	if am == null or am.score == null:
		return
	var old_main = am.main
	am.main = w
	var sc = am.score
	sc.set_process(false)
	w.selected = w.sims.find(jana)
	sc._poll_left = 0.0
	sc.step(0.01)
	check(sc.active and sc.listen_key == String(jana.name), "tlak (dluh, hádky) → skladba aktivní pro vybranou postavu")
	check(am.choose_track() == HouseholdScore.TRACK, "režisér hudby volí „Tíha“")
	am.play_music(HouseholdScore.TRACK)
	check(am.current_track == HouseholdScore.TRACK, "přepnuto na Tíhu")
	for i in 60:
		sc.step(0.1)
	check(float(sc.gains["score_bed"]) > 0.5 and float(sc.gains["score_money"]) > 0.3 and float(sc.gains["score_conflict"]) > 0.3,
		"vrstvy náběhly (základ %.2f, peníze %.2f, konflikt %.2f)" % [sc.gains["score_bed"], sc.gains["score_money"], sc.gains["score_conflict"]])
	check(float(sc.gains["score_secret"]) == 0.0, "bez tajemství vrstva tajemství mlčí")
	check(sc.player("score_bed").playing and sc.player("score_money").playing, "stemy hrají")
	var cues: int = sc.stats["letter_cues"]
	w.score_letter([jana])
	sc._poll_left = 0.0
	sc.step(0.01)
	check(int(sc.stats["letter_cues"]) == cues + 1, "nový dopis → zvuk dopisu")
	sc.step(0.6)
	check(int(sc.stats["letter_cues"]) == cues + 1, "bez dalšího dopisu žádný zvuk")
	w.score_letter([petr])
	w.selected = w.sims.find(petr)
	sc._poll_left = 0.0
	sc.step(0.01)
	check(int(sc.stats["letter_cues"]) == cues + 1 and sc.listen_key == String(petr.name), "přepnutí na jinou postavu dopis nepřehraje")
	w.selected = w.sims.find(jana)

	section("Přechody nejsou skokové; vypnutí v nastavení")
	var prev: Dictionary = sc.gains.duplicate()
	var maxjump := 0.0
	w.dynamics.cold_war.pairs.clear()
	for i in 30:
		sc._poll_left = 0.0
		sc.step(0.05)
		for k in sc.gains:
			maxjump = maxf(maxjump, absf(float(sc.gains[k]) - float(prev[k])))
		prev = sc.gains.duplicate()
	check(maxjump <= HouseholdScore.RISE * 0.05 + 0.0001, "změna zesílení za krok ≤ rychlost × dt (%.4f), i při náhlé změně tlaku" % maxjump)
	settings.set_value("adaptive_music", false, false)
	sc._poll_left = 0.0
	sc.step(0.01)
	check(not sc.active, "vypnuto v nastavení → skladba okamžitě neaktivní (vrstvy doznějí)")
	sc.step(HouseholdScore.LETTER_COOLDOWN + 0.1)  # odstup od předchozího dopisu
	var cues2: int = sc.stats["letter_cues"]
	w.score_letter([jana])
	sc._poll_left = 0.0
	sc.step(0.01)
	check(int(sc.stats["letter_cues"]) == cues2 + 1, "dopis zní i s vypnutou skladbou (zvuk světa)")
	settings.set_value("adaptive_music", true, false)
	sc._poll_left = 0.0
	sc.step(0.01)
	check(sc.active, "zapnuto zpět → skladba hraje (dluh trvá)")

	section("Tlak opadne → skladba odejde")
	var b = w.dynamics.bills
	b.bills.clear()
	w.dynamics.cold_war.pairs.clear()
	sc._poll_left = 0.0
	sc.step(0.01)
	check(sc.active, "hned neodchází (minimální doba)")
	for i in 260:
		sc.step(0.1)
	check(not sc.active, "po poklesu tlaku a minimální době neaktivní")
	check(am.choose_track() != HouseholdScore.TRACK, "režisér volí zase běžnou hudbu")
	am.play_music(am.choose_track())
	for i in 120:
		sc.step(0.1)
	var silent := true
	for k in sc.gains:
		silent = silent and float(sc.gains[k]) == 0.0
	check(silent and not sc.player("score_bed").playing, "vrstvy dozněly a stemy stojí")
	am.main = old_main
	sc.set_process(true)


func _doors(w: Node, jana: Node) -> void:
	section("Odchod a návrat (EngineSfx)")
	var am := get_node_or_null("/root/AudioManager")
	if am == null or am.engine == null:
		check(false, "EngineSfx chybí")
		return
	var eng = am.engine
	var old_main = am.main
	am.main = w
	eng.update(0.016, 12.0, 1)
	var l0: int = eng.stats["door_leave"]
	var r0: int = eng.stats["door_return"]
	eng.update(0.016, 12.0, 1)
	check(int(eng.stats["door_leave"]) == l0 and int(eng.stats["door_return"]) == r0, "doma beze změny = ticho")
	var parent: Node = jana.get_parent()
	var cues0 := _door_cues(parent)
	jana._go_away()
	eng.update(0.016, 12.0, 1)
	check(int(eng.stats["door_leave"]) == l0 + 1 and _door_cues(parent) == cues0 + 1, "odchod z domu → dveře a klíče")
	eng.update(0.016, 12.0, 1)
	check(int(eng.stats["door_leave"]) == l0 + 1, "zvuk jen jednou")
	jana._come_back()
	eng.update(0.016, 12.0, 1)
	check(int(eng.stats["door_return"]) == r0 + 1, "návrat domů → odemknutí a dveře")
	jana._go_away()
	var c1 := _door_cues(parent)
	eng.update(0.016, 12.0, 3)
	check(int(eng.stats["door_leave"]) == l0 + 2 and _door_cues(parent) == c1, "rychlý čas: přechod zaznamenán, bez zvuku")
	jana._come_back()
	eng.update(0.016, 12.0, 3)
	check(not EngineSfx.is_away(jana) and not EngineSfx.is_away(null), "doma / bez dat = není pryč")
	var puppet := Node3D.new()
	puppet.set_meta("x", 1)
	check(not EngineSfx.is_away(puppet), "uzel bez stavu = doma")
	puppet.free()
	am.main = old_main


func _door_cues(parent: Node) -> int:
	var n := 0
	for c in parent.get_children():
		if String(c.name).begins_with("DoorCue"):
			n += 1
	return n
