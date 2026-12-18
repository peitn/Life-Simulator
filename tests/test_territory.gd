extends "res://tests/test_base.gd"
## Territory + TerritoryHooks: vlastní místa a zvyky ((a), 12. 12. 2026 večer).
## Jednotky: klíče předmětů, růst a vyhasínání zvyku, nárok (jasný / sporný / partner sdílí), váhy pro AI
## (svůj / cizí / kritická potřeba), spánek v cizí posteli, vniknutí → objevení / svědek, okno objevení,
## noci bez vlastní postele, soukromý řádek bez čísel a řídicích znaků, striktní snímek + fuzz, limity.
## Scéna se skutečným světem: zvyk z reálného kroku, majitel přistihne / objeví / je vytlačen, pochopení
## při vyčerpání, partner/ka není vetřelec, plánovač dává přednost vlastní posteli, kvalita spánku, save/load,
## 3 dny skutečné simulace (postavy si vytvoří vlastní postele, nic neselže), výkon.
## Spuštění: godot_run scene=res://tests/test_territory.tscn
const Territory := preload("res://scripts/sim/territory.gd")
const Hooks := preload("res://scripts/sim/territory_hooks.gd")
const Main := preload("res://main.gd")
const SaveGame := preload("res://scripts/save/game_save.gd")
const Planner := preload("res://scripts/sim/utility_planner.gd")
var clock: Node
var settings: Node
var no_partner := func(_n: String) -> String: return ""


class FakeObj:
	extends Node3D
	var object_tag := "bed"
	var lot_uid := 0


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_keys()
	_units_habit()
	_units_claim()
	_units_weights()
	_units_intrusion()
	_units_rough()
	_units_line()
	_units_snapshot()
	_units_perf()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_territory")


func _partners(a: String, b: String) -> Callable:
	return func(n: String) -> String: return b if n == a else (a if n == b else "")


# ------------------------------------------------------------------ klíče
func _units_keys() -> void:
	section("Klíče předmětů")
	var o := FakeObj.new()
	o.position = Vector3(4.6, 0, 2.6)
	check(Territory.object_key(o) == "", "výchozí kus mimo strom: klíč nejde určit (žádný falešný klíč z lokální pozice)")
	add_child(o)
	check(Territory.object_key(o) == "bed#d46,26", "výchozí postel: tag + pozice v dm", Territory.object_key(o))
	o.lot_uid = 12
	check(Territory.object_key(o) == "bed#u12", "koupená postel: tag + uid z parcely")
	o.object_tag = "fridge"
	check(Territory.object_key(o) == "", "lednice není teritoriální")
	o.object_tag = "sofa"
	check(Territory.object_key(o) == "sofa#u12" and Territory.tag_of("sofa#u12") == "sofa", "gauč: tag z klíče")
	check(Territory.object_key(null) == "", "null = žádný klíč")
	o.free()
	for k in ["bed#u12", "bed#d46,26", "sofa#d-5,3"]:
		check(Territory.valid_key(k), "platný klíč " + k)
	var bad := ["", "bed", "bed#", "bed#u0", "bed#u-3", "bed#ux", "bed#d1", "bed#d1,x", "tv#u3", "#u3", 5, null,
		"bed#u" + "9".repeat(60)]
	var all_bad := true
	for k in bad:
		if Territory.valid_key(k):
			all_bad = false
	check(all_bad, "neplatné klíče odmítnuty (prázdné, bez tagu, uid ≤ 0, cizí tag, typy, délka)")
	check(Territory.label_of("bed#u3") == "postel" and Territory.label_of("sofa#u3") == "místo na gauči", "lidské názvy")


# ------------------------------------------------------------------ zvyk
func _units_habit() -> void:
	section("Zvyk roste používáním a vyhasíná")
	var t := Territory.new()
	t.use("Eva", "bed#u1", 600.0)
	var f1 := t.familiarity("Eva", "bed#u1")
	t.use("Eva", "bed#u1", 600.0)
	var f2 := t.familiarity("Eva", "bed#u1")
	check(f1 > 0.3 and f1 < 0.5 and f2 > f1 and f2 < 1.0, "jedna noc ~0,39, druhá víc, nikdy přes 1 (%.2f → %.2f)" % [f1, f2])
	for i in 30:
		t.use("Eva", "bed#u1", 600.0)
	check(t.familiarity("Eva", "bed#u1") <= 1.0 and t.familiarity("Eva", "bed#u1") > 0.99, "nasycení na 1")
	var t2 := Territory.new()
	t2.use("Eva", "sofa#u2", 300.0)
	var fs := t2.familiarity("Eva", "sofa#u2")
	t2.use("Eva", "bed#u2", 300.0)
	check(fs > t2.familiarity("Eva", "bed#u2"), "na gauči si člověk zvykne rychleji než na posteli (kratší tau)")
	t.decay(Territory.FORGET_TAU)
	var fd := t.familiarity("Eva", "bed#u1")
	check(absf(fd - exp(-1.0)) < 0.02, "14 dní bez používání → ~37 %% (%.3f)" % fd)
	t.decay(Territory.FORGET_TAU * 7.0)
	check(t.familiarity("Eva", "bed#u1") == 0.0 and not t.fam.has("Eva"), "dlouhá nepřítomnost: zvyk zmizí (prořezání)")
	var t3 := Territory.new()
	t3.use("", "bed#u1", 100.0)
	t3.use("Eva", "nesmysl", 100.0)
	t3.use("Eva", "bed#u1", -5.0)
	t3.use("Eva", "bed#u1", NAN)
	t3.use("Eva", "bed#u1", INF)
	t3.decay(NAN)
	check(t3.fam.is_empty(), "nesmysly (jméno, klíč, záporné / NaN / INF minuty) nic nezapíšou")
	for i in Territory.MAX_KEYS_PER_SIM + 6:
		t3.use("Eva", "bed#u%d" % (i + 1), 10.0 + float(i))
	check(t3.fam["Eva"].size() == Territory.MAX_KEYS_PER_SIM, "limit předmětů na postavu (nejslabší vypadne)")
	check(t3.fam["Eva"].has("bed#u%d" % (Territory.MAX_KEYS_PER_SIM + 6)), "nejnovější zůstává")
	for i in Territory.MAX_SIMS + 5:
		t3.use("P%d" % i, "bed#u1", 10.0)
	check(t3.fam.size() <= Territory.MAX_SIMS, "limit postav")


# ------------------------------------------------------------------ nárok
func _units_claim() -> void:
	section("Nárok: jasný, sporný, partner sdílí")
	var t := Territory.new()
	t.use("Eva", "bed#u1", 600.0)
	check(t.owners("bed#u1", no_partner) == [], "po jedné noci (%.2f) to ještě „moje“ není" % t.familiarity("Eva", "bed#u1"))
	t.use("Eva", "bed#u1", 600.0)
	check(t.owners("bed#u1", no_partner) == ["Eva"], "po dvou nocích je to Evina postel")
	check(t.is_owner("Eva", "bed#u1", no_partner) and not t.is_owner("Jan", "bed#u1", no_partner), "is_owner")
	t.use("Jan", "bed#u1", 900.0)
	check(t.owners("bed#u1", no_partner).is_empty(), "spolubydlící spí ve stejné posteli podobně často → sporné, ničí")
	check(t.owners("bed#u1", _partners("Eva", "Jan")) == ["Eva", "Jan"] or t.owners("bed#u1", _partners("Eva", "Jan")) == ["Jan", "Eva"],
		"partneři: postel je společná", str(t.owners("bed#u1", _partners("Eva", "Jan"))))
	var t2 := Territory.new()
	t2.use("Eva", "bed#u1", 2400.0)
	t2.use("Jan", "bed#u1", 120.0)
	check(t2.owners("bed#u1", _partners("Eva", "Jan")) == ["Eva"], "partner, který tam skoro nespal, ještě není spolumajitel")
	t2.use("Jan", "bed#u1", 400.0)
	check(t2.owners("bed#u1", _partners("Eva", "Jan")).size() == 2, "po čase sdílí")
	check(t2.owned_by("Jan", _partners("Eva", "Jan"), "bed") == ["bed#u1"] and t2.owned_by("Jan", no_partner, "bed").is_empty(),
		"po rozchodu (bez partnera) Jan nárok nemá")
	var t3 := Territory.new()
	t3.use("Bob", "bed#u1", 2400.0)
	t3.use("Ada", "bed#u1", 2400.0)
	check(t3.owners("bed#u1", no_partner) == [], "remíza dvou cizích: nikdo")
	t3.use("Ada", "bed#u2", 2400.0)
	check(t3.owned_by("Ada", no_partner) == ["bed#u2"], "owned_by vrací jen jasné nároky")


# ------------------------------------------------------------------ váhy
func _units_weights() -> void:
	section("Váhy pro AI a spánek")
	var t := Territory.new()
	t.use("Eva", "bed#u1", 2400.0)
	t.use("Jan", "bed#u2", 2400.0)
	check(t.object_weight("Eva", "bed#u1", no_partner, false) == Territory.OWN_WEIGHT, "svoje postel ×1,2")
	var wo := t.object_weight("Eva", "bed#u2", no_partner, false)
	check(wo < 0.5 and wo > 0.0, "cizí postel jen nerada (%.2f), nikdy zákaz" % wo)
	check(t.object_weight("Eva", "bed#u2", no_partner, true) >= Territory.CRITICAL_FLOOR, "kritická únava: skoro žádná brzda")
	check(t.object_weight("Eva", "bed#u9", no_partner, false) == 1.0, "ničí postel 1,0")
	check(t.object_weight("Eva", "xx", no_partner, false) == 1.0, "neplatný klíč 1,0")
	t.use("Jan", "sofa#u5", 2400.0)
	check(t.object_weight("Eva", "sofa#u5", no_partner, false) > wo, "cizí místo na gauči vadí míň než cizí postel")
	check(t.sleep_mult("Eva", "bed#u1", no_partner) == 1.0, "ve své posteli se spí normálně")
	check(t.sleep_mult("Eva", "bed#u2", no_partner) == Territory.FOREIGN_SLEEP, "v cizí posteli hůř")
	check(t.sleep_mult("Eva", "bed#u9", no_partner) == Territory.FOREIGN_SLEEP, "mám svou, ale spím v jiné (ničí) → hůř")
	check(t.sleep_mult("Ida", "bed#u9", no_partner) == 1.0, "nemám svou a postel je ničí → normálně (žádný trest pro nové)")
	check(t.sleep_mult("Eva", "sofa#u5", no_partner) == 1.0, "gauč: násobič spánku se neřeší tady")


# ------------------------------------------------------------------ vniknutí
func _units_intrusion() -> void:
	section("Vniknutí a objevení")
	var t := Territory.new()
	t.use("Eva", "bed#u1", 2400.0)
	check(t.on_intrusion("Eva", "bed#u1", 100.0, no_partner, false).is_empty(), "do své postele se nevniká")
	var hit := t.on_intrusion("Jan", "bed#u1", 100.0, no_partner, true)
	check(hit == ["Eva"] and t.pending.size() == 1 and bool(t.pending[0]["excuse"]), "Jan vlezl do Eviny: Eva, omluva uložena")
	t.on_intrusion("Jan", "bed#u1", 200.0, no_partner, false)
	check(t.pending.size() == 1 and float(t.pending[0]["t"]) == 200.0, "opakované vniknutí stejné dvojice = jeden (nejnovější) záznam")
	check(t.on_intrusion("Jan", "sofa#u1", 100.0, no_partner, false).is_empty(), "na gauč se „nevniká“")
	var tp := Territory.new()
	tp.use("Eva", "bed#u1", 2400.0)
	check(tp.on_intrusion("Jan", "bed#u1", 100.0, _partners("Eva", "Jan"), false).is_empty(),
		"partner/ka není vetřelec, ani když postel ještě nesdílí")
	check(t.take_discoveries("Jan", "bed#u1", 300.0).is_empty(), "objevit může jen majitel/ka")
	check(t.take_discoveries("Eva", "bed#u2", 300.0).is_empty(), "jen ve své posteli")
	var found := t.take_discoveries("Eva", "bed#u1", 300.0)
	check(found.size() == 1 and String(found[0]["intruder"]) == "Jan" and t.pending.is_empty(), "Eva uléhá → pozná, že tu ležel Jan")
	t.on_intrusion("Jan", "bed#u1", 1000.0, no_partner, false)
	check(t.take_discoveries("Eva", "bed#u1", 1000.0 + Territory.DISCOVER_WINDOW + 1.0).is_empty() and t.pending.is_empty(),
		"po víc než dni se už nepozná (stopa vyprchala)")
	t.on_intrusion("Jan", "bed#u1", 5000.0, no_partner, false)
	t.resolve_witnessed("Eva", "Jan", "bed#u1")
	check(t.pending.is_empty(), "viděla to hned → nepoznaný záznam zmizí (žádná dvojí reakce)")
	var t4 := Territory.new()
	t4.use("Eva", "bed#u1", 2400.0)
	for i in Territory.MAX_PENDING + 10:
		t4.on_intrusion("X%d" % i, "bed#u1", float(i), no_partner, false)
	check(t4.pending.size() == Territory.MAX_PENDING, "limit nepoznaných záznamů")
	check(t4.on_intrusion("", "bed#u1", 1.0, no_partner, false).is_empty() and t4.on_intrusion("A", "zz", 1.0, no_partner, false).is_empty(),
		"nesmysly nic nezapíšou")
	t4.forget_sim("Eva")
	check(t4.pending.is_empty() and not t4.fam.has("Eva"), "zapomenutí postavy smaže i její záznamy")


# ------------------------------------------------------------------ noci bez postele
func _units_rough() -> void:
	section("Noci bez vlastní postele")
	var t := Territory.new()
	t.note_night("Ida", 3, true)
	check(not t.rootless("Ida", 3, no_partner), "jedna noc na gauči ještě nic")
	t.note_night("Ida", 4, true)
	check(t.rootless("Ida", 4, no_partner), "druhá → „nemám tu ani vlastní postel“")
	check(not t.rootless("Ida", 4 + Territory.ROUGH_DAYS + 1, no_partner), "po pár dnech v posteli to přejde")
	t.use("Ida", "bed#u1", 2400.0)
	check(not t.rootless("Ida", 4, no_partner), "kdo má vlastní postel, není bez domova ani po noci na gauči")
	t.note_night("Ida", 4, true)
	t.note_night("Ida", 4, true)
	check((t.rough["Ida"] as Array).count(4) == 1, "stejná noc se nepočítá dvakrát")
	t.note_night("Ida", 30, false)
	check(not t.rough.has("Ida"), "staré noci se prořežou")


# ------------------------------------------------------------------ soukromý řádek
func _units_line() -> void:
	section("Soukromý řádek – slova, bez čísel")
	var t := Territory.new()
	var where := func(k: String) -> String: return "ložnice" if k == "bed#u1" else ""
	check(t.private_line("Eva", no_partner, where, 0.0, 1) == "", "nic nemám, nic se nestalo → prázdno")
	t.use("Eva", "bed#u1", 2400.0)
	t.use("Eva", "sofa#u2", 2400.0)
	var l1 := t.private_line("Eva", no_partner, where, 0.0, 1)
	check(l1.find("postel (ložnice)") >= 0 and l1.find("místo na gauči") >= 0 and l1.begins_with("Moje místa:"), "moje místa", l1)
	t.use("Jan", "bed#u1", 1600.0)
	var l2 := t.private_line("Eva", _partners("Eva", "Jan"), where, 0.0, 1)
	check(l2.find("Postel sdílíme") >= 0, "s partnerem: sdílíme", l2)
	t.note_complaint("Eva", "Jan mi vlezl do postele." + String.chr(0x202E) + String.chr(7), 100.0)
	var l3 := t.private_line("Eva", no_partner, where, 200.0, 1)
	check(l3.find("Jan mi vlezl do postele.") >= 0 and l3.find(String.chr(0x202E)) < 0 and l3.find(String.chr(7)) < 0,
		"poslední mrzutost, bez bidi a řídicích znaků", l3)
	check(t.private_line("Eva", no_partner, where, 200.0 + Territory.RECENT_DAYS * 1440.0 + 1.0, 1).find("vlezl") < 0,
		"po pár dnech už to v řádku není")
	var digits := false
	for ch in l1 + l2:
		if ch >= "0" and ch <= "9":
			digits = true
	check(not digits, "žádná čísla")
	var t2 := Territory.new()
	t2.note_night("Ida", 3, true)
	t2.note_night("Ida", 4, true)
	check(t2.private_line("Ida", no_partner, where, 0.0, 4) == "Nemám tu ani vlastní postel.", "bez postele: řekne to slovy")
	t2.note_complaint("Ida", "x".repeat(500), 0.0)
	check(String(t2.recent["Ida"]["text"]).length() <= Territory.MAX_TEXT, "délka textu omezená")


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Striktní snímek + fuzz")
	var t := Territory.new()
	t.use("Eva", "bed#u1", 2400.0)
	t.use("Jan", "sofa#d25,-8", 600.0)
	t.on_intrusion("Jan", "bed#u1", 123.0, no_partner, true)
	t.note_night("Ida", 5, true)
	t.note_complaint("Eva", "Jan mi vlezl do postele.", 130.0)
	var d := t.to_dict()
	check(Territory.validate_snapshot(d) == "", "vlastní snímek je platný", Territory.validate_snapshot(d))
	var j: Variant = JSON.parse_string(JSON.stringify(d))
	var u := Territory.new()
	check(u.from_dict(j), "načte se i po JSON (int jako float)")
	check(JSON.stringify(u.to_dict()) == JSON.stringify(t.to_dict()) or _same(u, t), "round-trip beze změny")
	check(u.pending.size() == 1 and bool(u.pending[0]["excuse"]) and u.rough.has("Ida"), "obsah zachován")
	var empty := Territory.new()
	check(not empty.from_dict({}) and empty.fam.is_empty(), "prázdný (starší save) = čistý start")
	var muts: Array = []
	muts.append(func(x): x["v"] = 2)
	muts.append(func(x): x["extra"] = 1)
	muts.append(func(x): x.erase("rough"))
	muts.append(func(x): x["fam"]["Eva"]["bed#u1"] = 1.5)
	muts.append(func(x): x["fam"]["Eva"]["bed#u1"] = NAN)
	muts.append(func(x): x["fam"]["Eva"]["tv#u1"] = 0.5)
	muts.append(func(x): x["fam"][""] = {})
	muts.append(func(x): x["fam"]["E".repeat(80)] = {})
	muts.append(func(x): x["pending"].append({"owner": "A"}))
	muts.append(func(x): x["pending"][0]["excuse"] = "ano")
	muts.append(func(x): x["pending"][0]["t"] = -5.0)
	muts.append(func(x): x["rough"]["Ida"] = [1, 2, 3, 4])
	muts.append(func(x): x["rough"]["Ida"] = [1.5])
	muts.append(func(x): x["recent"]["Eva"]["text"] = "x".repeat(400))
	muts.append(func(x): x["recent"]["Eva"]["t"] = INF)
	muts.append(func(x): x["stats"]["intrusions"] = -1)
	muts.append(func(x): x["stats"][5] = 1)
	muts.append(func(x): x["fam"] = [])
	var all_rej := true
	var i := 0
	for m in muts:
		var c: Dictionary = t.to_dict().duplicate(true)
		m.call(c)
		if Territory.validate_snapshot(c) == "":
			all_rej = false
			print("    nepřijato by mělo být: mutace %d" % i)
		var v := Territory.new()
		v.use("Zed", "bed#u7", 999.0)
		if v.from_dict(c) or not v.fam.is_empty():
			all_rej = false
		i += 1
	check(all_rej, "%d mutací odmítnuto a neplatný snímek = čistý start" % muts.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var junk_ok := true
	for k in 300:
		var junk: Variant = _junk(rng, 3)
		var vv := Territory.new()
		if vv.from_dict(junk) and Territory.validate_snapshot(junk) != "":
			junk_ok = false
	check(junk_ok, "300 náhodných struktur: nic nepadá, nic neplatného se nenačte")


func _same(a, b) -> bool:
	return JSON.stringify(a.fam) == JSON.stringify(b.fam) and a.pending.size() == b.pending.size()


func _junk(rng: RandomNumberGenerator, depth: int) -> Variant:
	match rng.randi() % 7:
		0:
			return rng.randf() * 3.0 - 1.0
		1:
			return "bed#u%d" % (rng.randi() % 5)
		2:
			return rng.randi() % 4 - 1
		3:
			return null
		4:
			if depth <= 0:
				return []
			var a: Array = []
			for i in rng.randi() % 4:
				a.append(_junk(rng, depth - 1))
			return a
		_:
			if depth <= 0:
				return {}
			var d := {}
			var keys := ["v", "fam", "pending", "rough", "recent", "stats", "Eva", "bed#u1", "t", "owner"]
			for i in rng.randi() % 7:
				d[keys[rng.randi() % keys.size()]] = _junk(rng, depth - 1)
			if rng.randf() < 0.3:
				d["v"] = 1
			return d


func _units_perf() -> void:
	section("Výkon")
	var t := Territory.new()
	for i in 8:
		for b in 6:
			t.use("P%d" % i, "bed#u%d" % (b + 1), 300.0 * float((i + b) % 5 + 1))
	var t0 := Time.get_ticks_usec()
	for k in 2000:
		t.object_weight("P%d" % (k % 8), "bed#u%d" % (k % 6 + 1), no_partner, false)
	var us := float(Time.get_ticks_usec() - t0) / 2000.0
	check(us < 200.0, "váha předmětu pro AI (8 postav × 6 postelí): %.1f µs" % us)


# ------------------------------------------------------------------ scéna
func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 11)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "TerrWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "disclosure": false,
		"save_directory": "user://test-territory-%d" % OS.get_process_id()}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	return w


func _beds(w) -> Array:
	var out: Array = []
	for o in w.get_smart_objects():
		if String(o.object_tag) == "bed":
			out.append(o)
	return out


func _idle(x) -> void:
	if x.target != null and is_instance_valid(x.target) and x.target.has_method("release"):
		x.target.release(x)
	x.current_action = {}
	x.target = null
	x.state = 0


func _lie(w, x, bed, id := "sleep") -> String:
	_idle(x)
	bed.reserve(x)
	x.target = bed
	x.current_action = {"id": id, "tags": ["sleep"] if id != "hide" else [], "posture": "lie"}
	x.state = 2
	x.global_position = bed.global_position
	return Hooks.on_action_started(w, x, x.current_action, bed)


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(5)
	var terr = w.dynamics.territory
	check(terr != null and terr.get_script() == Territory, "HouseholdDynamics.territory existuje")
	var beds := _beds(w)
	var adults: Array = []
	for s in w.sims:
		adults.append(s)
	check(beds.size() >= 2 and adults.size() >= 3, "aspoň 2 postele a 3 postavy (%d / %d)" % [beds.size(), adults.size()])
	if beds.size() < 2 or adults.size() < 3:
		return
	var a = adults[0]
	var b = adults[1]
	var c = adults[2]
	var an := String(a.sim_name)
	var bn := String(b.sim_name)
	var cn := String(c.sim_name)
	# Romance pryč – vetřelec nesmí být partner/ka (zkouší se zvlášť).
	w.dynamics.romance.pairs.clear()
	var bed1 = beds[0]
	var bed2 = beds[1]
	var k1 := Territory.object_key(bed1)
	var k2 := Territory.object_key(bed2)
	check(k1 != "" and k2 != "" and k1 != k2, "postele mají různé stabilní klíče (%s, %s)" % [k1, k2])

	section("Zvyk z reálného kroku")
	_lie(w, a, bed1)
	for i in 36:
		Hooks.tick(terr, [a], 10.0)
	check(terr.familiarity(an, k1) > 0.2, "spánek v kroku domácnosti buduje zvyk (%.2f)" % terr.familiarity(an, k1))
	_idle(a)
	a.state = 2
	a.current_action = {"id": "chat", "posture": "stand"}
	var before: float = terr.familiarity(an, k1)
	Hooks.tick(terr, [a], 10.0)
	check(terr.familiarity(an, k1) <= before, "postávání nic nebuduje")
	_idle(a)
	terr.fam.clear()
	terr.use(an, k1, 2400.0)
	terr.use(bn, k2, 2400.0)
	check(terr.owners(k1, Hooks.partner_fn(w)) == [an] and terr.owners(k2, Hooks.partner_fn(w)) == [bn], "A má postel 1, B postel 2")

	section("Majitel/ka přistihne vetřelce")
	for x in adults:
		_idle(x)
	c.needs.values["energy"] = 80.0
	# Druhá postel volná a ničí → C má kam jít, „neměl/a kam“ neplatí (omluvu zkouší sekce o pochopení).
	terr.forget_sim(bn)
	# A je vzhůru vedle.
	a.global_position = bed1.global_position + Vector3(1.0, 0, 0)
	var witnessed := 0
	var codes: PackedStringArray = []
	for i in 30:
		w.dynamics._last_friction.clear()
		w.dynamics._friction_day.clear()
		terr.pending.clear()
		var code := _lie(w, c, bed1, "nap")
		codes.append(code)
		if code.find("witnessed") >= 0:
			witnessed += 1
		_idle(c)
	check(witnessed >= 10, "A vidí C ve své posteli a často se ozve (%d/30)" % witnessed, " ".join(codes.slice(0, 6)))
	check(terr.pending.is_empty(), "co bylo viděno, nezůstává k pozdějšímu objevení")
	check(String(a.pending_complaints.get(cn, {}).get("topic", "")) == "territory", "stížnost „moje postel“ čeká na příští rozhovor")
	var has_mem := false
	for m in a.memories:
		if String(m["text"]).find("do postele") >= 0:
			has_mem = true
	check(has_mem, "A si to pamatuje")
	check(int(w.dynamics.stats["friction"].get("territory", 0)) >= 10, "třenice „territory“ se počítá do domácnosti")
	check(c.mood.has_moodlet("vyhozen_" + String(a.name)), "vetřelec cítí, že na něj vyjeli")
	var line: String = w.territory_line(a)
	check(line.find("Moje místo") >= 0 and line.find("postel") >= 0, "soukromý řádek majitelky", line)

	section("Majitel/ka objeví až při uléhání")
	w.dynamics._last_friction.clear()
	w.dynamics._friction_day.clear()
	terr.pending.clear()
	a.global_position = bed1.global_position + Vector3(60, 0, 0)  # pryč z dohledu
	a.away = false
	var code2 := _lie(w, c, bed1, "nap")
	check(code2 == "unseen" and terr.pending.size() == 1, "A není poblíž → nepoznané vniknutí", code2)
	_idle(c)
	var disc := 0
	for i in 20:
		w.dynamics._last_friction.clear()
		w.dynamics._friction_day.clear()
		terr.pending.clear()
		_lie(w, c, bed1, "nap")
		_idle(c)
		a.global_position = bed1.global_position
		var cd := _lie(w, a, bed1)
		if cd.find("discovered") >= 0:
			disc += 1
		_idle(a)
		a.global_position = bed1.global_position + Vector3(60, 0, 0)
	check(disc >= 6, "A to při uléhání často pozná (%d/20)" % disc)

	section("Pochopení: vyčerpání, partner/ka, cooldown")
	var angry_tired := 0
	var angry_fine := 0
	for i in 40:
		for tired in [true, false]:
			w.dynamics._last_friction.clear()
			w.dynamics._friction_day.clear()
			terr.pending.clear()
			a.global_position = bed1.global_position + Vector3(1.0, 0, 0)
			c.needs.values["energy"] = 5.0 if tired else 80.0
			var cc := _lie(w, c, bed1, "nap")
			if cc.find("witnessed") >= 0:
				if tired:
					angry_tired += 1
				else:
					angry_fine += 1
			_idle(c)
	check(angry_tired < angry_fine, "vyčerpanému se odpouští víc (%d < %d ze 40)" % [angry_tired, angry_fine])
	c.needs.values["energy"] = 80.0
	w.dynamics._last_friction.clear()
	w.dynamics._friction_day.clear()
	terr.pending.clear()
	w.dynamics.romance.pairs.clear()
	var rec: Dictionary = w.dynamics.romance._rec(an, cn, true)
	rec["status"] = "partners"
	var pf := Hooks.partner_fn(w)
	check(String(pf.call(an)) == cn, "A a C jsou pár (Romance)")
	var cp := _lie(w, c, bed1, "nap")
	check(cp.find("witnessed") < 0 and cp.find("unseen") < 0 and terr.pending.is_empty(), "partner/ka do postele smí", cp)
	_idle(c)
	w.dynamics.romance.pairs.clear()
	terr.pending.clear()
	w.dynamics._last_friction.clear()
	w.dynamics._friction_day.clear()
	var first := ""
	for i in 20:
		var cx := _lie(w, c, bed1, "nap")
		_idle(c)
		if cx.find("witnessed") >= 0:
			first = cx
			var again := _lie(w, c, bed1, "nap")
			_idle(c)
			check(again.find("witnessed") < 0, "stejná dvojice hned znovu: cooldown (žádné řetězové hádky)", again)
			break
	check(first != "", "aspoň jednou se ozvala")

	section("Vytlačení z vlastní postele")
	for x in adults:
		_idle(x)
	terr.pending.clear()
	var displaced := 0
	for i in 20:
		w.dynamics._last_friction.clear()
		w.dynamics._friction_day.clear()
		_lie(w, c, bed1, "sleep")  # C spí v A-ině posteli
		var cd2 := _lie(w, a, bed2, "sleep")  # A jde jinam
		if cd2.find("displaced") >= 0:
			displaced += 1
		_idle(a)
		_idle(c)
		terr.pending.clear()
	check(displaced >= 8, "A najde C ve své posteli a jde jinam – to ji naštve (%d/20)" % displaced)
	check(int(terr.stats["displaced"]) >= 20, "vytlačení se počítá (i když se neozve)")

	section("Plánovač a spánek")
	for x in adults:
		_idle(x)
	a.needs.values["energy"] = 20.0
	b.needs.values["energy"] = 20.0
	terr.use(bn, k2, 2400.0)
	a.global_position = bed2.global_position + Vector3(0.5, 0, 0)  # blíž k cizí posteli
	var w_own: float = a.territory_object_weight(bed1, false)
	var w_other: float = a.territory_object_weight(bed2, false)
	check(w_own > 1.0 and w_other < 0.5, "SimAgent: svoje %.2f, cizí %.2f" % [w_own, w_other])
	var to_own := 0
	var to_other := 0
	for i in 60:
		var ch: Dictionary = Planner.choose(a, w.get_smart_objects(), w.sims, a.rng, 23)
		if not ch.is_empty() and String(ch["action"].get("id", "")) == "sleep":
			if ch["target"] == bed1:
				to_own += 1
			elif ch["target"] == bed2:
				to_other += 1
	check(to_own > 0 and to_other == 0, "unavená A jde spát do své postele, i když cizí je blíž (%d : %d)" % [to_own, to_other])
	check(w.territory_sleep_mult(a, bed1) == 1.0 and w.territory_sleep_mult(a, bed2) == Territory.FOREIGN_SLEEP,
		"kvalita spánku: svoje 1,0, cizí %.2f" % Territory.FOREIGN_SLEEP)

	section("Noci na gauči")
	terr.forget_sim(cn)
	terr.rough.clear()
	var sofa = null
	for o in w.get_smart_objects():
		if String(o.object_tag) == "sofa":
			sofa = o
	if sofa != null:
		_idle(c)
		var r1 := Hooks.on_action_started(w, c, {"id": "sleep_sofa"}, sofa)
		clock.total_minutes += 1440.0
		var r2 := Hooks.on_action_started(w, c, {"id": "sleep_sofa"}, sofa)
		clock.total_minutes -= 1440.0
		check(r1 == "rough" and r2 == "rootless", "druhá noc na gauči: „nemám tu ani vlastní postel“", "%s %s" % [r1, r2])
	else:
		check(true, "gauč v domě není (přeskočeno)")

	section("Save / load")
	for x in adults:
		_idle(x)
	terr.on_intrusion(cn, k1, clock.total_minutes, Hooks.partner_fn(w), false)
	var cap: Dictionary = SaveGame.capture(w)
	check(bool(cap.get("ok", false)), "uložit jde", str(cap.get("reason", "")))
	if bool(cap.get("ok", false)):
		var data: Dictionary = cap["data"]
		check(data["dynamics"].has("territory") and Territory.validate_snapshot(data["dynamics"]["territory"]) == "", "sekce territory ve snímku")
		var snap: String = JSON.stringify(terr.to_dict())
		terr.fam.clear()
		terr.pending.clear()
		var ap: Dictionary = SaveGame.apply(w, data)
		check(bool(ap.get("ok", false)) and JSON.stringify(w.dynamics.territory.to_dict()) == snap, "načtení obnoví zvyky i nepoznané vniknutí", str(ap))
		var bad: Dictionary = data.duplicate(true)
		bad["dynamics"]["territory"]["fam"][an] = {k1: 9.0}
		check(not bool(SaveGame.validate_data(bad, w).get("ok", true)), "neplatná sekce territory → save odmítnut")
		var old: Dictionary = data.duplicate(true)
		old["dynamics"].erase("territory")
		check(bool(SaveGame.validate_data(old, w).get("ok", false)), "starší save bez sekce projde (čistý start)")
	w.queue_free()
	await get_tree().process_frame

	section("Tři dny skutečné simulace")
	var w2 := _world(11)
	var t0 := Time.get_ticks_msec()
	var ok_num := true
	for step in 3 * 720:
		clock.advance(2.0)
	var terr2 = w2.dynamics.territory
	for s in terr2.fam:
		for k in terr2.fam[s]:
			var v := float(terr2.fam[s][k])
			if not is_finite(v) or v < 0.0 or v > 1.0:
				ok_num = false
	check(ok_num, "všechny zvyky konečné v 0..1")
	var with_bed := 0
	var pf2 := Hooks.partner_fn(w2)
	for s in w2.sims:
		if not terr2.owned_by(String(s.sim_name), pf2, "bed").is_empty():
			with_bed += 1
	check(with_bed >= 1, "po třech dnech má aspoň někdo „svou“ postel (%d z %d)" % [with_bed, w2.sims.size()])
	check(Territory.validate_snapshot(terr2.to_dict()) == "", "stav po simulaci je platný snímek")
	print("    statistiky: %s, ms %d" % [str(terr2.stats), Time.get_ticks_msec() - t0])
	w2.queue_free()
	await get_tree().process_frame
