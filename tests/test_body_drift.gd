extends "res://tests/test_base.gd"
## Tělo podle života – BodyDrift ((a) 18. 12. 2026).
## Jednotky: trénink a věk, ztráta kondice, sedavý život bez úletu, jídlo bez hladu a alkohol, hladovění tělo
## NEZTENČÍ, ochrana při potížích s jídlem, vypnuté nastavení, meze, NaN, determinismus, soukromý řádek (žádná
## čísla ani hodnocení postavy), snímek + fuzz, veřejný posun a jeho ořez, posun → váhy blend shapes těla.
## Scéna: skutečný svět – trénink na pásu vs. bez pohybu (net_body, vizuál), jídlo „na nervy“ vs. běžné jídlo,
## vypnuté nastavení, save/load, loutka MP ořezává data ze sítě, SYNC_PROPS.
## Spuštění: godot_run scene=res://tests/test_body_drift.tscn
const BodyDrift := preload("res://scripts/sim/body_drift.gd")
const BodyMorphs := preload("res://scripts/character/body_morphs.gd")
const Resolver := preload("res://scripts/character/appearance_resolver.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")
const SimPuppet := preload("res://scripts/sim/sim_puppet.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const Main := preload("res://main.gd")
var clock: Node
var settings: Node


func _ready() -> void:
	watchdog_seconds = 150.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units()
	_safety()
	_snapshot()
	_visual()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_body_drift")


## Jeden den: `ex` minut cvičení, jídla [hlad na začátku, porce], spánek a stres.
static func _day(b, ex: float, meals: Array = [], sleep_min := 480.0, stress := 20.0) -> void:
	if ex > 0.0:
		b.note_activity("workout", ["exercise", "fun", "solo"], ex)
	for m in meals:
		b.note_intake(float(m[1]) * 0.5, float(m[0]), true)
		b.note_intake(float(m[1]) * 0.5, float(m[0]) + float(m[1]) * 0.5, false)
	b.note_minute(sleep_min, 0.0, true)
	b.note_minute(1440.0 - sleep_min, stress, false)


static func _days(b, n: int, ex: float, ctx: Dictionary, meals: Array = [], sleep_min := 480.0, stress := 20.0) -> void:
	for i in n:
		_day(b, ex, meals, sleep_min, stress)
		b.end_day(ctx)


# ------------------------------------------------------------------ jednotky
func _units() -> void:
	section("Výchozí stav")
	var b := BodyDrift.new()
	check(b.muscle_off == 0.0 and b.fat_off == 0.0 and b.fitness == 0.0 and b.public_offset() == Vector2i.ZERO, "nová postava = žádný posun")
	check(is_equal_approx(b.energy_mult(), 1.0), "bez kondice únava beze změny")

	section("Trénink: svaly nahoru, tuk dolů, kondice")
	var t30 := BodyDrift.new()
	_days(t30, 60, 45.0, {"age": 30})
	check(t30.muscle_off > 0.08 and t30.muscle_off <= BodyDrift.MUSCLE_UP, "60 dní cvičení (30 let): svaly %+.3f" % t30.muscle_off)
	check(t30.fat_off < -0.02, "tuk z pohybu dolů %+.3f" % t30.fat_off)
	check(t30.fitness > 0.9 and t30.energy_mult() < 0.93, "kondice %.2f → únava ×%.3f" % [t30.fitness, t30.energy_mult()])
	var t70 := BodyDrift.new()
	_days(t70, 60, 45.0, {"age": 70})
	check(t70.muscle_off > 0.02 and t70.muscle_off < t30.muscle_off * 0.75, "v 70 letech pomaleji (%+.3f < %+.3f)" % [t70.muscle_off, t30.muscle_off])
	var walk := BodyDrift.new()
	for i in 60:
		walk.note_activity("go_walk", [], 40.0)
		walk.note_minute(480.0, 0.0, true)
		walk.end_day({"age": 30})
	check(walk.muscle_off > 0.0 and walk.muscle_off < t30.muscle_off * 0.5, "procházky pomáhají míň než cvičení (%+.3f)" % walk.muscle_off)
	var long := BodyDrift.new()
	_days(long, 1000, 120.0, {"age": 25})
	check(long.muscle_off <= BodyDrift.MUSCLE_UP and long.muscle_off > 0.12, "dlouhý tvrdý trénink se saturuje pod stropem (%+.3f)" % long.muscle_off)

	section("Bez pohybu: kondice a svaly jdou dolů, ale bez úletu")
	var peak := t30.muscle_off
	_days(t30, 60, 0.0, {"age": 30})
	check(t30.muscle_off < peak - 0.05 and t30.fitness < 0.1, "60 dní na gauči: svaly %+.3f → %+.3f, kondice %.2f" % [peak, t30.muscle_off, t30.fitness])
	var sed := BodyDrift.new()
	_days(sed, 365, 0.0, {"age": 30})
	check(sed.muscle_off < 0.0 and sed.muscle_off > -0.035, "rok sedavě (30): svaly %+.3f (set point brzdí)" % sed.muscle_off)
	check(sed.fat_off >= 0.0 and sed.fat_off < 0.05, "rok sedavě: tuk %+.3f (běžný život bez úletu)" % sed.fat_off)
	var sed80 := BodyDrift.new()
	_days(sed80, 365, 0.0, {"age": 80})
	check(sed80.muscle_off < sed.muscle_off and sed80.muscle_off >= -BodyDrift.MUSCLE_DOWN, "ve stáří úbytek větší (%+.3f), v mezích" % sed80.muscle_off)

	section("Jídlo bez hladu, alkohol, spánek, stres")
	var comfort := BodyDrift.new()
	_days(comfort, 60, 0.0, {"age": 30, "alcohol": 3}, [[92.0, 24.0], [88.0, 24.0]], 330.0, 70.0)
	check(comfort.fat_off > 0.08 and comfort.fat_off <= BodyDrift.FAT_UP, "60 dní: jídlo na nervy + pití + málo spánku + stres → tuk %+.3f" % comfort.fat_off)
	var normal := BodyDrift.new()
	_day(normal, 0.0, [[45.0, 72.0], [30.0, 72.0]])
	check(is_zero_approx(float(normal.acc["surplus"])), "běžné jídlo s hladem (i velká porce) není přebytek")
	normal.reset_day()
	_day(normal, 0.0, [[85.0, 24.0]])
	check(is_equal_approx(float(normal.acc["surplus"]), 24.0), "svačina bez hladu = přebytek 24")
	var bal := BodyDrift.new()
	_day(bal, 0.0, [], 330.0, 70.0)
	var b_bad := bal.fat_balance({"alcohol": 2})
	bal.reset_day()
	_day(bal, 0.0, [], 480.0, 20.0)
	var b_ok := bal.fat_balance({"alcohol": 0})
	check(b_bad > b_ok and b_ok >= 0.0 and b_ok <= 0.1, "krátký spánek, stres a pití zvednou bilanci (%.2f > %.2f)" % [b_bad, b_ok])
	var back := comfort.fat_off
	_days(comfort, 120, 0.0, {"age": 30})
	check(comfort.fat_off < back * 0.6, "po návratu k běžnému životu se tuk vrací k výchozí stavbě (%+.3f → %+.3f)" % [back, comfort.fat_off])

	section("Meze, NaN, determinismus")
	var x := BodyDrift.new()
	for i in 400:
		x.note_activity("workout", ["exercise"], 1.0e6)
		x.note_intake(1.0e6, 99.0, true)
		x.note_minute(NAN, NAN, false)
		x.note_activity("workout", ["exercise"], NAN)
		x.note_intake(NAN, 99.0, true)
		x.end_day({"age": 18, "alcohol": 99})
	check(x.muscle_off <= BodyDrift.MUSCLE_UP and x.muscle_off >= -BodyDrift.MUSCLE_DOWN \
		and x.fat_off <= BodyDrift.FAT_UP and x.fat_off >= -BodyDrift.FAT_DOWN and not is_nan(x.fat_off) and not is_nan(x.muscle_off),
		"extrémní a NaN vstupy: posuny v mezích (%+.3f / %+.3f)" % [x.muscle_off, x.fat_off])
	var d1 := BodyDrift.new()
	var d2 := BodyDrift.new()
	for i in 90:
		var ex := float((i * 37) % 70)
		var meals := [[float(40 + (i * 13) % 55), 24.0]]
		_day(d1, ex, meals, 300.0 + float((i * 7) % 240), float((i * 11) % 90))
		_day(d2, ex, meals, 300.0 + float((i * 7) % 240), float((i * 11) % 90))
		d1.end_day({"age": 41, "alcohol": i % 4})
		d2.end_day({"age": 41, "alcohol": i % 4})
	check(var_to_bytes(d1.to_dict()) == var_to_bytes(d2.to_dict()), "stejné vstupy = bitově stejný stav (bez RNG)")

	section("Vypnuté nastavení")
	var off := BodyDrift.new()
	_day(off, 60.0, [[95.0, 24.0]])
	var ch := off.end_day({"enabled": false, "age": 30})
	check(not ch and off.muscle_off == 0.0 and off.fat_off == 0.0 and off.days == 0 and is_zero_approx(float(off.acc["ex"])),
		"body_change vypnuto: nic se nemění a den se zahodí")


# ------------------------------------------------------------------ citlivý obsah (PPP)
func _safety() -> void:
	section("Hladovění tělo nezteničí (nic k „optimalizaci“)")
	var st := BodyDrift.new()
	for i in 120:
		st.note_minute(480.0, 0.0, true)
		st.note_minute(960.0, 30.0, false)
		st.end_day({"age": 30})   # žádné jídlo, žádný pohyb
	var sed := BodyDrift.new()
	for i in 120:
		_day(sed, 0.0, [[40.0, 72.0], [35.0, 72.0]])
		sed.end_day({"age": 30})
	check(st.fat_off >= 0.0 and is_equal_approx(st.fat_off, sed.fat_off), "120 dní bez jídla = stejně jako běžné jídlo (tuk %+.3f / %+.3f)" % [st.fat_off, sed.fat_off])
	check(not BodyDrift.new().has_method("note_skipped_meal"), "API nemá žádný vstup „nejedl/a“")

	section("Potíže s jídlem: tuk ten den neklesá")
	var g := BodyDrift.new()
	_days(g, 20, 0.0, {"age": 30}, [[90.0, 24.0]])
	var prev := g.fat_off
	var never_down := true
	for i in 40:
		_day(g, 60.0)
		g.end_day({"age": 30, "eating_guard": true})
		never_down = never_down and g.fat_off >= prev - 1e-9
		prev = g.fat_off
	check(never_down and g.fat_off > 0.0, "40 dní cvičení s eating_guard: tuk ani jednou neklesl (%+.3f)" % g.fat_off)
	check(g.muscle_off > 0.0, "svaly a kondice se dál počítají (pohyb není trestaný)")

	section("Soukromý řádek: jen kondice, bez čísel a hodnocení postavy")
	var lines: Array = []
	var p := BodyDrift.new()
	_days(p, 30, 60.0, {"age": 30})
	lines.append(p.private_line())
	_days(p, 10, 0.0, {"age": 30})
	lines.append(p.private_line())
	var q := BodyDrift.new()
	_days(q, 30, 20.0, {"age": 30})
	lines.append(q.private_line())
	var c := BodyDrift.new()
	_days(c, 60, 0.0, {"age": 30, "alcohol": 5}, [[95.0, 40.0]])
	var c_line := c.private_line()
	var bad := RegEx.create_from_string("(?i)[0-9]|tlust|hubn|v[aá]h|kalori|bmi|přib|zhub|tuk|post?ava")
	var clean := true
	for l in lines + [c_line]:
		clean = clean and bad.search(String(l)) == null
	check(String(lines[0]) != "" and String(lines[1]) != "" and String(lines[2]) != "", "trénink / ztráta kondice / mírný pohyb mají řádek")
	check(c_line == "", "přibírání z jídla a pití nemá žádný řádek (žádné komentáře k tělu)")
	check(clean, "žádná čísla, váha, kalorie ani hodnocení postavy: %s" % [lines])


# ------------------------------------------------------------------ snímek
func _snapshot() -> void:
	section("Snímek: round trip a striktní validace")
	var b := BodyDrift.new()
	_days(b, 25, 50.0, {"age": 33}, [[90.0, 24.0]])
	_day(b, 20.0)
	var d: Dictionary = b.to_dict()
	check(BodyDrift.validate_snapshot(d) == "", "platný snímek")
	var r := BodyDrift.new()
	check(r.from_dict(d) and var_to_bytes(r.to_dict()) == var_to_bytes(d), "round trip beze ztráty (i rozběhnutý den)")
	var bads := [null, [], "x", {}]
	var v1 := d.duplicate(true); v1["v"] = 2; bads.append(v1)
	var v2 := d.duplicate(true); v2["muscle"] = 0.5; bads.append(v2)
	var v3 := d.duplicate(true); v3["fat"] = NAN; bads.append(v3)
	var v4 := d.duplicate(true); v4["fitness"] = 1.5; bads.append(v4)
	var v5 := d.duplicate(true); v5["extra"] = 1; bads.append(v5)
	var v6 := d.duplicate(true); v6["acc"]["ex"] = -1.0; bads.append(v6)
	var v7 := d.duplicate(true); v7["recent"] = [{"a": 9.0, "b": 0.0}]; bads.append(v7)
	var v8 := d.duplicate(true); v8["days"] = 1.5; bads.append(v8)
	var v9 := d.duplicate(true); v9["recent"] = []; for i in 8: v9["recent"].append({"a": 0.0, "b": 0.0}); bads.append(v9)
	var v10 := d.duplicate(true); v10["acc"].erase("sleep"); bads.append(v10)
	var rejected := 0
	for x in bads:
		var t := BodyDrift.new()
		_days(t, 5, 60.0, {"age": 30})
		if BodyDrift.validate_snapshot(x) != "" and not t.from_dict(x) and t.muscle_off == 0.0 and t.days == 0:
			rejected += 1
	check(rejected == bads.size(), "%d/%d neplatných snímků odmítnuto a stav vynulován" % [rejected, bads.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var crash_free := true
	var accepted_ok := true
	for i in 400:
		var f := d.duplicate(true)
		var keys := ["v", "muscle", "fat", "fitness", "days"]
		var k: String = keys[rng.randi() % keys.size()]
		var vals := [rng.randf_range(-2.0, 2.0), rng.randi_range(-5, 5), "s", null, INF, [], {}]
		f[k] = vals[rng.randi() % vals.size()]
		var t := BodyDrift.new()
		var ok := t.from_dict(f)
		if ok:
			accepted_ok = accepted_ok and t.muscle_off >= -BodyDrift.MUSCLE_DOWN and t.muscle_off <= BodyDrift.MUSCLE_UP \
				and t.fat_off >= -BodyDrift.FAT_DOWN and t.fat_off <= BodyDrift.FAT_UP and t.fitness >= 0.0 and t.fitness <= 1.0
	check(crash_free and accepted_ok, "fuzz 400 snímků: co projde, je v mezích")


# ------------------------------------------------------------------ veřejný posun a vzhled
func _visual() -> void:
	section("Veřejný posun: kvantovaný a ořezaný")
	var b := BodyDrift.new()
	b.muscle_off = 0.0349
	b.fat_off = -0.0151
	check(b.public_offset() == Vector2i(30, -20), "kvantování po 10 ‰ (%s)" % b.public_offset())
	check(BodyDrift.clamp_public(Vector2i(9999, -9999)) == Vector2i(180, -80) and BodyDrift.clamp_public("x") == Vector2i.ZERO \
		and BodyDrift.clamp_public(Vector2(0.5, 0.5)) == Vector2i.ZERO, "ořez dat ze sítě (meze, typ)")

	section("Posun → stavba → blend shapes těla")
	var snap := {"body": {"muscle": 0.35, "body_fat": 0.3, "height_cm": 170.0}, "uid": "x"}
	check(BodyDrift.with_body(snap, Vector2i.ZERO) == snap, "nulový posun vrací stejný snapshot")
	var s2 := BodyDrift.with_body(snap, Vector2i(120, 100))
	check(is_equal_approx(float(s2["body"]["muscle"]), 0.47) and is_equal_approx(float(s2["body"]["body_fat"]), 0.4)
		and float(snap["body"]["muscle"]) == 0.35, "svaly +0,12, tuk +0,10; původní snapshot nezměněn")
	var edge := BodyDrift.with_body({"body": {"muscle": 0.97, "body_fat": 0.02}}, Vector2i(180, -80))
	check(float(edge["body"]["muscle"]) == 1.0 and float(edge["body"]["body_fat"]) == 0.0, "výsledek ořezán do 0..1 schématu")
	check(BodyDrift.with_body({"uid": "x"}, Vector2i(50, 50)) == {"uid": "x"}, "snapshot bez těla beze změny")
	var w0: Dictionary = BodyMorphs.weights(snap["body"])
	var w1: Dictionary = BodyMorphs.weights(s2["body"])
	check(float(w0["muscle_hi"]) == 0.0 and float(w1["muscle_hi"]) > 0.15 and float(w1["fat_hi"]) > 0.12, "váhy: muscle_hi %.3f, fat_hi %.3f" % [float(w1["muscle_hi"]), float(w1["fat_hi"])])
	var lean := BodyDrift.with_body(snap, Vector2i(-60, -80))
	var wl: Dictionary = BodyMorphs.weights(lean["body"])
	check(float(wl["muscle_lo"]) > 0.1 and float(wl["fat_lo"]) > 0.2, "úbytek jde na klíče *_lo (jiný tvar než zrcadlo)")
	var r0: Dictionary = Resolver.resolve(snap)
	var r1: Dictionary = Resolver.resolve(s2)
	check(typeof(r1.get("body")) == TYPE_DICTIONARY and float(r1["body"].get("muscle_hi", 0.0)) > float(r0["body"].get("muscle_hi", 0.0)),
		"AppearanceResolver předá posunuté váhy (to, co aplikuje SimVisual)")


# ------------------------------------------------------------------ scéna
func _world() -> Node:
	clock.total_minutes = 1440.0 + 6.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "BodyDriftWorld"
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false}
	add_child(w)
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _scene() -> void:
	var w := _world()
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr ve světě")
	if jana == null or petr == null:
		return
	var tread = null
	for o in w.get_smart_objects():
		if String(o.get("object_tag")) == "treadmill":
			tread = o
	check(tread != null, "na parcele je běžecký pás")
	check(jana.net_body == Vector2i.ZERO and jana.visual.body_offset == Vector2i.ZERO, "po spawnu žádný posun")

	section("Jídlo na nervy vs. běžné jídlo (skutečné _act)")
	jana.command({"id": "cancel"}, null)
	jana.needs.values["hunger"] = 92.0
	jana.body_drift.reset_day()
	var fridge = null
	for o in w.get_smart_objects():
		if String(o.get("object_tag")) == "fridge":
			fridge = o
	jana.command(ActionLibrary.get_action("snack"), fridge)
	await _until(func(): return jana.last_action_id == "snack" or float(jana.body_drift.acc["surplus"]) >= 23.0, 240.0)
	check(float(jana.body_drift.acc["surplus"]) > 20.0, "svačina při plném břiše = přebytek %.1f" % float(jana.body_drift.acc["surplus"]))
	jana.command({"id": "cancel"}, null)
	jana.body_drift.reset_day()
	jana.needs.values["hunger"] = 35.0
	jana.command(ActionLibrary.get_action("snack"), fridge)
	await _until(func(): return float(jana.needs.values["hunger"]) > 55.0, 240.0)
	check(is_zero_approx(float(jana.body_drift.acc["surplus"])), "svačina s hladem = žádný přebytek")

	section("Trénink na pásu vs. bez pohybu (14 dní skutečné simulace)")
	jana.by_player = true
	petr.by_player = true
	var days_a := 0
	for d in 14:
		for s in [jana, petr]:
			s.command({"id": "cancel"}, null)
			s.needs.values["energy"] = 90.0
			s.needs.values["hunger"] = 70.0
		if tread != null:
			jana.command(ActionLibrary.get_action("workout"), tread)
		var day0: int = clock.get_day()
		await _advance_to_day(day0 + 1)
		var r: Array = jana.body_drift.recent
		if not r.is_empty() and float(r[r.size() - 1]["a"]) > 0.5:
			days_a += 1
	check(days_a >= 12, "Jana cvičila %d/14 dní (aktivita z _act)" % days_a)
	check(jana.body_drift.muscle_off > petr.body_drift.muscle_off + 0.02, "svaly: Jana %+.3f > Petr %+.3f" % [jana.body_drift.muscle_off, petr.body_drift.muscle_off])
	check(jana.body_drift.fitness > 0.4 and petr.body_drift.fitness < 0.1, "kondice: Jana %.2f, Petr %.2f" % [jana.body_drift.fitness, petr.body_drift.fitness])
	check(jana.net_body.x >= 20 and jana.net_body == jana.body_drift.public_offset() and jana.visual.body_offset == jana.net_body,
		"net_body %s = veřejný posun = vizuál" % jana.net_body)
	var ld: Dictionary = jana._build_detail() if jana.has_method("_build_detail") else {}
	check(String(ld.get("body", "")) != "", "vlastník vidí řádek o kondici: „%s“" % String(ld.get("body", "")))

	section("Save / load")
	var cap: Dictionary = GameSave.capture(w)
	check(bool(cap.get("ok", false)), "capture ok")
	var data: Dictionary = cap.get("data", {})
	var saved: Dictionary = jana.body_drift.to_dict()
	jana.body_drift.from_dict({})
	jana._body_apply()
	check(jana.net_body == Vector2i.ZERO, "vynulováno před načtením")
	var res: Dictionary = GameSave.apply(w, data)
	check(bool(res.get("ok", false)), "save načten (%s)" % str(res.get("reason", "")))
	jana = _find(w, "Jana")   # apply postavy znovu vytvoří
	check(var_to_bytes(jana.body_drift.to_dict()) == var_to_bytes(saved) and jana.net_body.x >= 20, "stav těla obnoven přesně, net_body %s" % jana.net_body)
	var bad := data.duplicate(true)
	for rec in bad.get("sims", []):
		if typeof(rec) == TYPE_DICTIONARY and typeof(rec.get("state")) == TYPE_DICTIONARY:
			rec["state"]["body_drift"] = {"v": 1, "muscle": 9.0}
	var res2: Dictionary = GameSave.apply(w, bad)
	jana = _find(w, "Jana")
	check(bool(res2.get("ok", false)) and jana.net_body == Vector2i.ZERO and jana.body_drift.days == 0, "vadný stav těla → výchozí stavba, zbytek savu platí")
	GameSave.apply(w, data)
	jana = _find(w, "Jana")
	check(jana.net_body.x >= 20 and jana.visual.body_offset == jana.net_body, "znovu načteno: vizuál nové instance má posun %s" % jana.visual.body_offset)

	section("Vypnuté nastavení")
	settings.set_value("body_change", false, false)
	check(jana.net_body == Vector2i.ZERO and jana.visual.body_offset == Vector2i.ZERO, "přepnutí se projeví hned (signál nastavení)")
	jana._body_day()
	check(jana.net_body == Vector2i.ZERO and jana.visual.body_offset == Vector2i.ZERO, "vypnuto: postava jako z editoru")
	check(String(jana._build_detail().get("body", "")) == "", "vypnuto: žádný řádek")
	var keep: float = jana.body_drift.muscle_off
	settings.set_value("body_change", true, false)
	jana._body_apply()
	check(jana.body_drift.muscle_off == keep and jana.net_body.x >= 20, "zapnuto zpět: stav zůstal (nic se nesmazalo)")

	section("Multiplayer: veřejně jen posun, loutka ořezává")
	check(NetSession.SYNC_PROPS.has("net_body") and not NetSession.SYNC_PROPS.has("body_drift"), "SYNC_PROPS: net_body ano, soukromý stav ne")
	var pup = SimPuppet.new()
	pup.net_body = Vector2i(5000, -5000)
	check(pup.net_body == Vector2i(180, -80), "loutka ořízne posun ze sítě (%s)" % pup.net_body)
	pup.free()
	w.queue_free()
	await get_tree().process_frame


func _until(cond: Callable, max_minutes: float) -> bool:
	var t := 0.0
	while t < max_minutes:
		if cond.call():
			return true
		clock.advance(2.0)
		t += 2.0
	return bool(cond.call())


func _advance_to_day(day: int) -> void:
	while clock.get_day() < day:
		clock.advance(60.0)
	clock.advance(360.0)  # do 6:00
