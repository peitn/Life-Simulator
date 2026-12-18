extends "res://tests/test_base.gd"
## SeenStruggle + SeenStruggleHooks: co z cizí skleslosti vidí lidé doma a jak reagují ((a), 10. 12. 2026 večer).
## Jednotky: znaky jen z chování (brána příčiny), maskování skryje (pláč ne úplně), všímání a vyprchání,
## odstup reakcí, pravděpodobnosti reakcí (monotónnost: stigma, vztah, péče, vlastní zkušenost, stres; ztlumeně
## bez odsouzení; nesmysly konečné), přijetí opory, rozložení a determinismus, dynamika maskování, limity,
## striktní snímek + fuzz, repliky bez čísel a bez sebevražedných obsahů.
## Scéna se skutečným světem: všímání v reálném kroku (blízko / daleko / spí / pryč), reakce a dopady (opora,
## odbytá opora, odsouzení, vyhnutí), maskování skryje znaky a stojí sílu, nastavení vypnuto/ztlumeně, postava
## jiného hráče za sebe nereaguje, soukromé řádky slovy, napojení na krok světa, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_seen_struggle.tscn
const SeenStruggle := preload("res://scripts/sim/seen_struggle.gd")
const Hooks := preload("res://scripts/sim/seen_struggle_hooks.gd")
const Main := preload("res://main.gd")
var clock: Node
var settings: Node


class FakeNet:
	extends Node
	var owners := {}
	func owner_peer_of(n: String) -> int:
		return int(owners.get(n, 0))


class FakeWorld:
	extends Node
	var net: Node = null


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_signs()
	_units_notice()
	_units_reaction()
	_units_react_mask()
	_units_snapshot()
	_units_lines()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_seen_struggle")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ znaky
func _units_signs() -> void:
	section("Znaky jen z chování")
	var full := {"burden": 0.7, "day_bed": true, "hygiene": 5.0, "crying": true, "withdrawn": true}
	check(SeenStruggle.raw_signs({"burden": 0.2, "day_bed": true, "hygiene": 0.0, "crying": true, "withdrawn": true}) == 0.0,
		"bez skleslosti (zátěž pod prahem) chování nic neznamená – noční směna není deprese")
	check(SeenStruggle.raw_signs({"burden": 0.7}) == 0.0, "skleslost bez viditelného chování: nic vidět není")
	var bed := SeenStruggle.raw_signs({"burden": 0.6, "day_bed": true})
	var hyg := SeenStruggle.raw_signs({"burden": 0.6, "hygiene": 5.0})
	var cry := SeenStruggle.raw_signs({"burden": 0.6, "crying": true})
	var wd := SeenStruggle.raw_signs({"burden": 0.6, "withdrawn": true})
	check(bed > 0.0 and hyg > 0.0 and cry > 0.0 and wd > 0.0, "každé chování je trochu vidět (%.2f %.2f %.2f %.2f)" % [bed, hyg, cry, wd])
	check(SeenStruggle.raw_signs({"burden": 0.6, "downcast": true}) > 0.0, "sklíčený výraz je vidět i bez dalšího chování")
	check(Hooks.DAY_BED_ACTIONS.has("nap") and Hooks.DAY_BED_ACTIONS.has("sleep_sofa"), "zdřímnutí / gauč přes den se počítá jako „v posteli“")
	check(SeenStruggle.raw_signs(full) <= 1.0 and SeenStruggle.raw_signs(full) > cry, "součet se strop 1 (%.2f)" % SeenStruggle.raw_signs(full))
	var shallow := SeenStruggle.raw_signs({"burden": 0.35, "day_bed": true})
	var deep := SeenStruggle.raw_signs({"burden": 0.85, "day_bed": true})
	check(deep > shallow, "hlubší skleslost je z téhož chování čitelnější (%.2f > %.2f)" % [deep, shallow])
	check(SeenStruggle.raw_signs({"burden": NAN, "day_bed": "ano", "hygiene": INF, "crying": 1, "withdrawn": null}) == 0.0,
		"nesmysly: nic")
	check(SeenStruggle.raw_signs({"burden": 0.7, "hygiene": NAN}) == 0.0, "NaN hygiena = čistý")
	var raw := SeenStruggle.raw_signs(full)
	check(SeenStruggle.visible(raw, 1.0) < raw * 0.5 and SeenStruggle.visible(raw, 1.0) > 0.0,
		"úplné maskování skryje většinu, ne všechno (%.2f z %.2f)" % [SeenStruggle.visible(raw, 1.0), raw])
	check(SeenStruggle.visible(raw, 0.0) == raw and SeenStruggle.visible(raw, NAN) == raw, "bez maskování beze změny")


# ------------------------------------------------------------------ všímání
func _units_notice() -> void:
	section("Všímání, vyprchání, odstup")
	var d = SeenStruggle.new()
	var first := 0
	for i in 24:
		if d.observe("B", "A", 1.0, 10.0):
			first += 1
	check(absf(float(d.pair("B", "A")["n"]) - 1.0) < 1e-6, "4 h plně viditelných znaků: všiml(a) si (n = %.2f)" % float(d.pair("B", "A")["n"]))
	check(first == 1 and int(d.stats["noticed"]) == 1, "„všiml(a) si“ se hlásí jednou")
	check(d.pair("C", "A").is_empty(), "kdo nic neviděl, nemá záznam")
	d.observe("C", "A", 0.0, 600.0)
	check(d.pair("C", "A").is_empty(), "nulové znaky záznam nezakládají")
	d.observe("D", "A", 0.2, 120.0)
	check(float(d.pair("D", "A")["n"]) < SeenStruggle.REACT_AT, "slabé znaky krátce: ještě si nevšiml(a)")
	check(d.ready_to_react("B", "A", T(1)) and not d.ready_to_react("D", "A", T(1)), "reaguje jen ten, kdo si všiml")
	d.fade("A", 3.0 * 1440.0)
	check(float(d.pair("B", "A")["n"]) < 0.4, "za 3 dny bez znaků vyprchá (%.2f)" % float(d.pair("B", "A")["n"]))
	d.fade("A", -50.0)
	d.fade("A", NAN)
	check(float(d.pair("B", "A")["n"]) >= 0.0, "záporné / NaN vyprchání nic nerozbije")
	d.observe("B", "A", 1.0, 1440.0)
	check(d.record("B", "A", "avoid", T(2)), "zápis reakce")
	check(not d.ready_to_react("B", "A", T(2, 20)), "odstup: tentýž den už ne")
	check(float(d.pair("B", "A")["n"]) <= SeenStruggle.AFTER_REACT_N + 1e-9, "po reakci zůstane jen zbytek „všimnutí“")
	d.observe("B", "A", 1.0, 240.0)
	check(not d.ready_to_react("B", "A", T(3, 9, 1)) and d.ready_to_react("B", "A", T(4, 9, 1)), "znovu až po dvou dnech")
	check(not d.record("B", "A", "laugh", T(3)), "neznámý druh reakce se nezapíše")
	check(d._pair("X|Y", "A") == null and d._pair("A", "A") == null and d._pair("", "A") == null, "neplatná jména (oddělovač, sám sebe, prázdné)")


# ------------------------------------------------------------------ pravděpodobnosti
func _units_reaction() -> void:
	section("Pravděpodobnosti reakcí")
	var base := {"rel": 20.0, "stigma": 0.1, "care": 0.5, "stress": 30.0, "own": 0.0, "belief": 0.5}
	var ok_sum := true
	var ok_fin := true
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 400:
		var inp := {"rel": rng.randf_range(-100, 100), "stigma": rng.randf(), "care": rng.randf(), "stress": rng.randf_range(0, 100),
			"own": rng.randf(), "belief": rng.randf(), "muted": rng.randf() < 0.3}
		var p := SeenStruggle.reaction_p(inp)
		ok_sum = ok_sum and absf(float(p["support"]) + float(p["dismiss"]) + float(p["avoid"]) - 1.0) < 1e-6
		ok_fin = ok_fin and float(p["support"]) >= 0.0 and float(p["dismiss"]) >= 0.0 and float(p["avoid"]) >= 0.0
	check(ok_sum and ok_fin, "400 náhodných vstupů: součet 1, nezáporné")
	var bad := SeenStruggle.reaction_p({"rel": NAN, "stigma": INF, "care": "x", "stress": -5, "own": null})
	check(is_finite(float(bad["support"])) and absf(float(bad["support"]) + float(bad["dismiss"]) + float(bad["avoid"]) - 1.0) < 1e-6,
		"NaN/INF/nesmysly: konečné hodnoty")
	var p0 := SeenStruggle.reaction_p(base)
	var mk := func(k: String, v) -> Dictionary:
		var x := base.duplicate()
		x[k] = v
		return SeenStruggle.reaction_p(x)
	var st: Dictionary = mk.call("stigma", 0.6)
	check(float(st["dismiss"]) > float(p0["dismiss"]) and float(st["support"]) < float(p0["support"]), "rys stigma: víc odsouzení, méně opory")
	var own: Dictionary = mk.call("own", 1.0)
	check(float(own["support"]) > float(p0["support"]) and float(own["dismiss"]) < float(p0["dismiss"]), "vlastní zkušenost: víc opory, méně odsouzení")
	var rel: Dictionary = mk.call("rel", 80.0)
	check(float(rel["support"]) > float(p0["support"]), "blízký vztah: víc opory")
	var care: Dictionary = mk.call("care", 0.95)
	check(float(care["support"]) > float(p0["support"]), "hodnota péče: víc opory")
	var stress: Dictionary = mk.call("stress", 95.0)
	check(float(stress["dismiss"]) > float(p0["dismiss"]), "vlastní stres: víc vyjede")
	var bel: Dictionary = mk.call("belief", 1.0)
	check(float(bel["support"]) > float(p0["support"]), "kdo věří, že je to opravdu těžké, víc podrží")
	var worst := SeenStruggle.reaction_p({"rel": -100.0, "stigma": 1.0, "care": 0.0, "stress": 100.0, "own": 0.0, "belief": 0.0})
	check(float(worst["dismiss"]) <= 0.8 and float(worst["support"]) > 0.0, "ani nejhorší kombinace není jistota (%s)" % str(worst))
	var best := SeenStruggle.reaction_p({"rel": 100.0, "stigma": 0.0, "care": 1.0, "stress": 0.0, "own": 1.0, "belief": 1.0})
	check(float(best["dismiss"]) > 0.0 and float(best["dismiss"]) < 0.02 and float(best["support"]) < 0.8,
		"ani nejlepší kombinace není jistota opory (%s)" % str(best))
	var neutral := SeenStruggle.reaction_p({"rel": 0.0, "stigma": 0.1, "care": 0.5, "stress": 30.0})
	check(float(neutral["avoid"]) > float(neutral["support"]) and float(neutral["avoid"]) > float(neutral["dismiss"]),
		"cizí neutrální člověk většinou dělá, že nic nevidí (%s)" % str(neutral))
	var mu := base.duplicate()
	mu["stigma"] = 0.9
	mu["muted"] = true
	var pm := SeenStruggle.reaction_p(mu)
	check(float(pm["dismiss"]) == 0.0 and float(pm["avoid"]) > 0.0, "ztlumeně: žádné odsouzení (jen vyhnutí)")
	section("Přijetí opory")
	var a0 := SeenStruggle.accept_p({"rel": 40.0, "mask": 0.0, "burden": 0.5})
	var a1 := SeenStruggle.accept_p({"rel": 40.0, "mask": 1.0, "burden": 0.5})
	var a2 := SeenStruggle.accept_p({"rel": 40.0, "mask": 0.0, "burden": 1.0})
	check(a1 < a0 and a2 < a0, "maskování a hluboká skleslost: častěji „nic mi není“ (%.2f, %.2f < %.2f)" % [a1, a2, a0])
	check(SeenStruggle.accept_p({"rel": -100.0, "mask": 1.0, "burden": 1.0}) >= 0.15 and SeenStruggle.accept_p({"rel": 100.0}) <= 0.9,
		"meze 0,15–0,9 (opora nikdy není marná ani zaručená)")
	check(is_finite(SeenStruggle.accept_p({"rel": NAN, "mask": INF})), "nesmysly: konečné")


# ------------------------------------------------------------------ reakce + maskování
func _units_react_mask() -> void:
	section("Rozložení reakcí a determinismus")
	var counts := {"support": 0, "brushed": 0, "dismiss": 0, "avoid": 0}
	var d = SeenStruggle.new()
	var kind_inp := {"rel": 60.0, "stigma": 0.05, "care": 0.7, "stress": 20.0, "own": 0.3}
	var hostile_inp := {"rel": -20.0, "stigma": 0.45, "care": 0.3, "stress": 60.0, "own": 0.0}
	for i in 600:
		var obs := "K%d" % (i % 30)
		d.observe(obs, "A", 1.0, 300.0)
		var ev: Dictionary = d.react(obs, "A", kind_inp, {"rel": 50.0, "burden": 0.6}, T(1 + i, 10))
		counts[String(ev.get("kind", "avoid"))] += 1
		d.people["A"]["mask"] = 0.0
	check(counts["support"] + counts["brushed"] > 330 and counts["dismiss"] < 40, "laskavý blízký: hlavně opora (%s)" % str(counts))
	check(counts["brushed"] > 30, "opora bývá i odbyta „nic mi není“ (%d)" % counts["brushed"])
	var hc := {"support": 0, "brushed": 0, "dismiss": 0, "avoid": 0}
	for i in 600:
		var obs := "H%d" % (i % 30)
		d.observe(obs, "Z", 1.0, 300.0)
		var ev: Dictionary = d.react(obs, "Z", hostile_inp, {"rel": 0.0, "burden": 0.6}, T(1 + i, 10))
		hc[String(ev.get("kind", "avoid"))] += 1
	check(hc["dismiss"] > counts["dismiss"] * 3 and hc["support"] + hc["brushed"] > 10, "odsuzující člověk: hlavně odsouzení, ale ne vždy (%s)" % str(hc))
	check(d.react("nikdo", "A", kind_inp, {}, T(1)).is_empty(), "kdo si nevšiml, nereaguje")
	var r1 = SeenStruggle.new()
	var r2 = SeenStruggle.new()
	var same := true
	for i in 200:
		for r in [r1, r2]:
			r.observe("B", "A", 1.0, 300.0)
		var e1: Dictionary = r1.react("B", "A", hostile_inp, {"rel": 10.0, "burden": 0.6}, T(1 + i))
		var e2: Dictionary = r2.react("B", "A", hostile_inp, {"rel": 10.0, "burden": 0.6}, T(1 + i))
		same = same and String(e1.get("kind", "")) == String(e2.get("kind", ""))
	check(same and JSON.stringify(r1.to_dict()) == JSON.stringify(r2.to_dict()), "stejný stav + stejné vstupy = stejné reakce")

	section("Maskování")
	var m = SeenStruggle.new()
	m.observe("C", "A", 1.0, 300.0)
	m.record("C", "A", "dismiss", T(1))
	check(absf(m.mask_of("A") - SeenStruggle.MASK_DISMISS) < 1e-6, "odsouzení → začne hrát, že je v pohodě (%.2f)" % m.mask_of("A"))
	m.record("C", "A", "dismiss", T(2))
	check(m.mask_of("A") >= SeenStruggle.MASK_STRAIN_AT and int(m.stats["masked"]) == 1, "druhé odsouzení: maskování stojí sílu (%.2f)" % m.mask_of("A"))
	for i in 10:
		m.record("C", "A", "dismiss", T(3 + i))
	check(m.mask_of("A") <= 1.0, "strop 1")
	var before: float = m.mask_of("A")
	m.record("B", "A", "support", T(20))
	check(m.mask_of("A") < before * 0.7, "přijatá opora maskování zmenší (%.2f → %.2f)" % [before, m.mask_of("A")])
	check(float(m.pair("B", "A")["belief"]) > 0.5, "pozorovatel, který podržel, víc věří, že je to opravdu těžké")
	var mb: float = m.mask_of("A")
	m.record("B", "A", "brushed", T(21))
	check(m.mask_of("A") < mb and m.mask_of("A") > mb * 0.8, "odbytá opora maskování trochu povolí (ne past)")
	for i in 40:
		m.daily()
	check(m.mask_of("A") < 0.05, "bez dalšího odsouzení maskování za pár týdnů odezní (%.3f)" % m.mask_of("A"))
	check(m.recent_about("A", T(21, 12)) == [["B", "brushed"]] and m.recent_about("A", T(14)) == [["C", "dismiss"]] \
		and m.recent_about("A", T(40)).is_empty() and m.recent_about("A", T(0)).is_empty(), "nedávné reakce (5 dní, ne budoucí)")
	m.forget("C")
	check(m.pair("C", "A").is_empty() and not m.pair("B", "A").is_empty(), "zapomenutí osoby")

	section("Limity")
	var big = SeenStruggle.new()
	for i in SeenStruggle.MAX_PAIRS + 40:
		big.observe("O%d" % i, "S%d" % (i % 70), 1.0, 300.0)
	check(big.pairs.size() <= SeenStruggle.MAX_PAIRS, "nejvýš %d dvojic (%d)" % [SeenStruggle.MAX_PAIRS, big.pairs.size()])
	for i in 100:
		big.record("O%d" % i, "S%d" % i, "dismiss", T(1))
	check(big.people.size() <= SeenStruggle.MAX_PEOPLE, "nejvýš %d osob (%d)" % [SeenStruggle.MAX_PEOPLE, big.people.size()])
	# Plná tabulka s dávnými reakcemi se musí umět uvolnit (audit Gemini #2).
	var full = SeenStruggle.new()
	for i in SeenStruggle.MAX_PAIRS:
		full.record("F%d" % i, "G", "avoid", T(1))
		full.pairs["F%d|G" % i]["n"] = 0.0
	check(full.pairs.size() == SeenStruggle.MAX_PAIRS and full.observe("novy", "G", 1.0, 300.0) and full.pair("novy", "G").size() == 5,
		"plná tabulka vyprchaných dvojic uvolní místo pro nové všimnutí")
	check(full.retain(["novy", "G"]) > 0 and full.pairs.size() == 1 and full.people.size() == 1, "retain: záznamy zmizelých postav pryč")
	var long_name := "x".repeat(SeenStruggle.MAX_NAME + 1)
	check(not big.record(long_name, "A", "avoid", T(1)) or big.pairs.size() <= SeenStruggle.MAX_PAIRS, "příliš dlouhé jméno se nezapíše")


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Snímek a fuzz")
	var d = SeenStruggle.new()
	d.observe("B", "A", 1.0, 300.0)
	d.react("B", "A", {"rel": 10.0, "stigma": 0.4}, {"rel": 0.0, "burden": 0.6}, T(2))
	d.observe("C", "A", 0.5, 100.0)
	d.record("C", "A", "dismiss", T(2, 12))
	var snap := d.to_dict()
	var e = SeenStruggle.new()
	check(e.from_dict(snap) and JSON.stringify(e.to_dict()) == JSON.stringify(snap), "kulatý oběh beze změny")
	check(var_to_bytes(e.to_dict()) == var_to_bytes(snap), "binárně shodné (typy zachované)")
	check(SeenStruggle.validate_snapshot({}) and not e.from_dict({}) and e.pairs.is_empty(), "prázdný (starší save) = čistý stav")
	var bads := []
	var b1 := snap.duplicate(true)
	b1["v"] = 2
	bads.append(b1)
	var b2 := snap.duplicate(true)
	b2["pairs"]["B|A"]["n"] = NAN
	bads.append(b2)
	var b3 := snap.duplicate(true)
	b3["pairs"]["B|A"]["last"] = "kill"
	bads.append(b3)
	var b4 := snap.duplicate(true)
	b4["pairs"]["A|A"] = b4["pairs"]["B|A"].duplicate(true)
	bads.append(b4)
	var b5 := snap.duplicate(true)
	b5["people"]["A"]["mask"] = 1.5
	bads.append(b5)
	var b6 := snap.duplicate(true)
	b6["extra"] = 1
	bads.append(b6)
	var b7 := snap.duplicate(true)
	b7["pairs"]["B|A"]["c"] = [1, 2, 3]
	bads.append(b7)
	var b8 := snap.duplicate(true)
	b8["pairs"]["B|A|X"] = b8["pairs"]["B|A"].duplicate(true)
	bads.append(b8)
	var b9 := snap.duplicate(true)
	b9["rng"] = 1.5
	bads.append(b9)
	var b10 := snap.duplicate(true)
	b10["pairs"]["B|A"]["evil"] = true
	bads.append(b10)
	var b11 := snap.duplicate(true)
	for i in SeenStruggle.MAX_PAIRS + 1:
		b11["pairs"]["P%d|A" % i] = snap["pairs"]["B|A"].duplicate(true)
	bads.append(b11)
	var rejected := 0
	for b in bads:
		if not SeenStruggle.validate_snapshot(b):
			rejected += 1
	check(rejected == bads.size(), "neplatné snímky odmítnuty (%d/%d)" % [rejected, bads.size()])
	check(not e.from_dict(b2) and e.pairs.is_empty() and e.people.is_empty(), "neplatný snímek → čistý stav")
	check(not SeenStruggle.validate_snapshot("x") and not SeenStruggle.validate_snapshot(null) and not SeenStruggle.validate_snapshot([1]), "jiné typy odmítnuty")
	# Fuzz: náhodné mutace platného snímku – nic nespadne, načte se buď platný, nebo čistý stav.
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var vals := [NAN, INF, -1, 2.0, "x", null, [], {}, 1e13, -1e13, true, 0, "support", 999999]
	var ok := true
	for i in 300:
		var m := snap.duplicate(true)
		var r := rng.randi() % 5
		match r:
			0:
				m["pairs"]["B|A"][["n", "t", "last", "c", "belief"][rng.randi() % 5]] = vals[rng.randi() % vals.size()]
			1:
				m["people"]["A"]["mask"] = vals[rng.randi() % vals.size()]
			2:
				m["stats"][["noticed", "dismiss", "zzz"][rng.randi() % 3]] = vals[rng.randi() % vals.size()]
			3:
				m[["v", "rng", "pairs", "people", "stats"][rng.randi() % 5]] = vals[rng.randi() % vals.size()]
			4:
				m["pairs"]["B|A"]["c"][rng.randi() % 4] = vals[rng.randi() % vals.size()]
		var f = SeenStruggle.new()
		var loaded: bool = f.from_dict(m)
		if loaded:
			ok = ok and SeenStruggle.validate_snapshot(f.to_dict())
		else:
			ok = ok and f.pairs.is_empty() and f.people.is_empty()
	check(ok, "300 mutací: žádný pád, vždy platný nebo čistý stav")


# ------------------------------------------------------------------ repliky
func _units_lines() -> void:
	section("Repliky a texty")
	var forbidden := ["sebevra", "zabít se", "zabij", "umřít", "kalori", "kg", "váh"]
	var ok := true
	var digits := true
	for k in Hooks.LINES:
		for l in Hooks.LINES[k]:
			for f in forbidden:
				ok = ok and String(l).findn(f) < 0
			for ch in "0123456789":
				digits = digits and String(l).find(ch) < 0
	for k in Hooks.PRIVATE_TEXT:
		for ch in "0123456789":
			digits = digits and String(Hooks.PRIVATE_TEXT[k]).find(ch) < 0
	check(ok, "žádné sebevražedné obsahy ani čísla těla v replikách")
	check(digits, "žádná čísla v replikách ani soukromých řádcích")
	var ms := FileAccess.get_file_as_string("res://scripts/sim/mental_state.gd")
	check(ms.find("\"dismissed_low\"") >= 0, "myšlenky po odsouzení existují (MentalState.THOUGHTS)")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 11)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "SeenWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "disclosure": false, "seen": true}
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


func _wake(x) -> void:
	if x._is_sleeping():
		x.current_action = {}
		x.state = 0


## Subjekt viditelně na dně: skleslost, zanedbaná hygiena, stažení.
func _low(a) -> void:
	a.mental.dep.burden = 0.7
	a.mental.dep.isolation = 2000.0
	a.needs.values["hygiene"] = 5.0
	a.needs.values["social"] = 10.0


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(91, "user://test-seen-%d" % OS.get_process_id())
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 3, "aspoň tři dospělí (%d)" % adults.size())
	if adults.size() < 3:
		return
	var a = adults[0]
	var b = adults[1]
	var c = adults[2]
	var sc = w.dynamics.seen
	check(sc != null and sc.get_script() == SeenStruggle and w.seen_active(), "HouseholdDynamics.seen, zapnuto")
	var an := String(a.sim_name)
	var bn := String(b.sim_name)
	var cn := String(c.sim_name)

	section("Všímání v reálném kroku")
	for x in adults:
		_wake(x)
	_low(a)
	b.global_position = a.global_position + Vector3(1.5, 0, 0)
	c.global_position = a.global_position + Vector3(40, 0, 0)
	var vis: float = SeenStruggle.visible(SeenStruggle.raw_signs(Hooks.sign_inputs(w, a)), 0.0)
	check(vis > 0.3, "zanedbaná hygiena a stažení jsou vidět (%.2f)" % vis)
	sc.pairs.clear()
	sc.people.clear()
	# Reakce vypnout (vysoký odstup): tady jen všímání.
	for i in 40:
		sc.set_meta("tick_t", clock.total_minutes - 10.0)
		Hooks._subject_step(w, sc, a, [a, b, c], 10.0, clock.total_minutes)
		var p: Dictionary = sc.pair(bn, an)
		if not p.is_empty():
			p["t"] = clock.total_minutes
	check(float(sc.pair(bn, an).get("n", 0.0)) >= SeenStruggle.REACT_AT, "kdo je poblíž, všimne si (n %.2f)" % float(sc.pair(bn, an).get("n", 0.0)))
	check(sc.pair(cn, an).is_empty(), "kdo je daleko, nevidí nic")
	var away0 = c.get("away")
	c.global_position = a.global_position + Vector3(0, 0, 1.5)
	c.away = true
	Hooks._subject_step(w, sc, a, [a, b, c], 60.0, clock.total_minutes)
	check(sc.pair(cn, an).is_empty(), "kdo je pryč (v práci), nevidí nic")
	c.away = away0
	var sleep_act := {"id": "sleep", "tags": ["sleep"]}
	c.current_action = sleep_act
	c.state = 2
	if c._is_sleeping():
		Hooks._subject_step(w, sc, a, [a, b, c], 60.0, clock.total_minutes)
		check(sc.pair(cn, an).is_empty(), "kdo spí, nevidí nic")
	_wake(c)

	section("Reakce ve skutečném kroku")
	sc.pairs.clear()
	sc.people.clear()
	b.relationships[an] = 70.0
	a.relationships[bn] = 60.0
	var reacted := ""
	for i in 40:
		_low(a)
		_wake(b)
		b.global_position = a.global_position + Vector3(1.5, 0, 0)
		Hooks._subject_step(w, sc, a, [a, b], 10.0, clock.total_minutes + float(i) * 10.0)
		if String(sc.pair(bn, an).get("last", "")) != "":
			reacted = String(sc.pair(bn, an)["last"])
			break
	check(reacted in SeenStruggle.KINDS, "kdo si všiml, zareaguje (%s)" % reacted)

	section("Dopady: opora")
	var rel_ab := float(a.relationships.get(bn, 0.0))
	var rel_ba := float(b.relationships.get(an, 0.0))
	var bur0 := float(a.mental.dep.burden)
	Hooks.apply_reaction(w, a, b, "support", clock.total_minutes)
	check(float(a.relationships[bn]) > rel_ab and float(b.relationships[an]) > rel_ba, "opora: vztah oběma nahoru")
	check(a.mood.has_moodlet("vsiml_si_" + String(b.name)), "opora: „všiml(a) si, že mi není dobře“")
	check(float(a.mental.dep.burden) < bur0, "opora je kontakt, který trochu uleví (%.3f → %.3f)" % [bur0, a.mental.dep.burden])
	section("Dopady: odbytá opora")
	Hooks.apply_reaction(w, a, c, "brushed", clock.total_minutes)
	check(a.mood.has_moodlet("zeptal_se_" + String(c.name)) and c.mood.has_moodlet("odbyl_me_" + String(a.name)), "„nic mi není“: malá úleva, pozorovatel tomu nevěří")
	section("Dopady: odsouzení")
	var st0 := float(a.mental.stress)
	var rel_ac := float(a.relationships.get(cn, 0.0))
	var th0: int = a.mental.thoughts.size()
	var b1 := float(a.mental.dep.burden)
	var g0: float = a.ledger.grudge(cn)
	Hooks.apply_reaction(w, a, c, "dismiss", clock.total_minutes)
	check(a.mood.has_moodlet("odbyti_" + String(c.name)), "odsouzení: „řekl(a) mi, ať se seberu“")
	check(float(a.mental.stress) > st0, "odsouzení zatíží (%.1f → %.1f)" % [st0, a.mental.stress])
	check(float(a.relationships[cn]) < rel_ac and a.ledger.grudge(cn) > g0, "vztah dolů, křivda")
	check(float(a.mental.dep.burden) > b1, "odsouzení skleslost mírně prohloubí")
	check(a.mental.thoughts.size() >= th0, "myšlenka po odsouzení (nebo omezená frekvencí)")
	section("Dopady: vyhnutí")
	Hooks.apply_reaction(w, a, c, "avoid", clock.total_minutes)
	check(a.mood.has_moodlet("nikdo_nic"), "„všichni dělají, že nic nevidí“")

	section("Maskování skryje znaky a stojí sílu")
	sc.pairs.clear()
	sc.people.clear()
	_low(a)
	var raw_v: float = SeenStruggle.raw_signs(Hooks.sign_inputs(w, a))
	sc.record(cn, an, "dismiss", clock.total_minutes)
	sc.record(cn, an, "dismiss", clock.total_minutes + 1.0)
	check(SeenStruggle.visible(raw_v, sc.mask_of(an)) < raw_v * 0.75, "po odsouzení je vidět méně (%.2f z %.2f)" % [SeenStruggle.visible(raw_v, sc.mask_of(an)), raw_v])
	var st1 := float(a.mental.stress)
	var en1 := float(a.needs.values["energy"])
	_wake(a)
	_wake(b)
	b.global_position = a.global_position + Vector3(1.5, 0, 0)
	Hooks._mask_strain(sc, a, 1, 1.0, 60.0)
	check(a.mood.has_moodlet("maskovani") and float(a.mental.stress) > st1 and float(a.needs.values["energy"]) < en1,
		"hraní, že je v pohodě: nepříjemný pocit, stres, únava")
	var st2 := float(a.mental.stress)
	Hooks._mask_strain(sc, a, 0, 1.0, 60.0)
	check(absf(float(a.mental.stress) - st2) < 1e-6, "sám/sama nemusí nic hrát – bez nákladů")

	section("Nastavení obsahu")
	settings.set_value("mental_health", settings.MH_OFF, false)
	check(Hooks._k(a) == 0.0, "vypnuto: k = 0")
	sc.pairs.clear()
	sc.people.clear()
	for i in 30:
		_low(a)
		_wake(b)
		b.global_position = a.global_position + Vector3(1.5, 0, 0)
		Hooks._subject_step(w, sc, a, [a, b], 10.0, clock.total_minutes + float(i) * 10.0)
	check(sc.pairs.is_empty() and int(sc.stats["dismiss"]) >= 0 and Hooks.private_lines(w, a).is_empty(), "vypnuto: nikdo nic nevidí, žádné řádky")
	settings.set_value("mental_health", settings.MH_MUTED, false)
	if a.get("psy") != null and a.psy.has_method("k"):
		a.psy.mode = "muted"
	check(Hooks._k(a) > 0.0 and Hooks._k(a) < 1.0, "ztlumeně: 0 < k < 1 (%.2f)" % Hooks._k(a))
	var cdis := 0
	var creact := 0
	for x in [b, c]:
		x.relationships[an] = -60.0
	for i in 120:
		sc.pairs.clear()
		sc.people.clear()
		sc.observe(bn, an, 1.0, 300.0)
		var ev: Dictionary = sc.react(bn, an, Hooks.reaction_inputs(b, a, Hooks._k(a) < 1.0), {"rel": 0.0, "burden": 0.7}, clock.total_minutes)
		if not ev.is_empty():
			creact += 1
			if String(ev["kind"]) == "dismiss":
				cdis += 1
	check(creact == 120 and cdis == 0, "ztlumeně: ani nepřátelský člověk neodsoudí (%d/%d)" % [cdis, creact])
	settings.set_value("mental_health", settings.MH_FULL, false)
	if a.get("psy") != null:
		a.psy.mode = "full"
	b.relationships[an] = 70.0

	section("Postava jiného hráče za sebe nereaguje")
	var fw := FakeWorld.new()
	var fn := FakeNet.new()
	fw.net = fn
	add_child(fw)
	fw.add_child(fn)
	fn.owners = {String(a.name): 1, String(b.name): 2, String(c.name): 1}
	check(Hooks._player_owned(fw, a, b) and not Hooks._player_owned(fw, a, c), "B patří jinému hráči, C témuž")
	fn.owners = {String(b.name): 2}
	check(Hooks._player_owned(fw, a, b), "AI postava vs. hráčova postava: hráč za sebe")
	fn.owners = {}
	check(not Hooks._player_owned(fw, a, b), "offline: nikdo")
	fw.queue_free()

	section("Soukromé řádky")
	sc.pairs.clear()
	sc.people.clear()
	sc.observe(bn, an, 1.0, 300.0)
	sc.record(bn, an, "support", clock.total_minutes)
	sc.observe(cn, an, 1.0, 300.0)
	sc.record(cn, an, "dismiss", clock.total_minutes - 2.0)
	sc.record(cn, an, "dismiss", clock.total_minutes - 1.0)
	sc.observe(bn, an, 1.0, 300.0)
	var al := "\n".join(Hooks.private_lines(w, a))
	var bl := "\n".join(Hooks.private_lines(w, b))
	var cl := "\n".join(Hooks.private_lines(w, c))
	check(al.find("Doma vidí, že mi není dobře") >= 0 and al.find(String(b.first_name())) >= 0 and al.find("ať se seberu") >= 0,
		"A vidí, kdo podržel a kdo odsoudil: " + al)
	check(al.find("hraju, že jsem v pohodě") >= 0, "A ví, že maskuje")
	check(bl.find("na dně: " + String(a.first_name())) >= 0, "B vidí, že A je na dně: " + bl)
	check(cl.find("Doma vidí") < 0, "C nevidí soukromí A")
	var digits := false
	for ch in "0123456789":
		digits = digits or al.find(ch) >= 0 or bl.find(ch) >= 0
	check(not digits and al.findn("deprese") < 0 and bl.findn("deprese") < 0, "slovy, bez čísel a bez diagnózy")
	var wl := "\n".join(w.relationship_lines(a))
	check(wl.find("Doma vidí, že mi není dobře") >= 0, "řádky jsou v HUD vlastníka (relationship_lines)")
	var pub = a.get("net_detail")
	check(typeof(pub) != TYPE_DICTIONARY or JSON.stringify(pub).find("Doma vidí") < 0, "veřejný detail nic neobsahuje")

	section("Napojení na krok světa")
	sc.set_meta("tick_t", -1.0e12)
	var t_before := float(clock.total_minutes)
	for i in 30:
		clock.advance(1.0)
	check(float(sc.get_meta("tick_t", -1.0)) >= t_before, "main volá SeenStruggleHooks.tick")
	var day0 := int(sc.get_meta("day", -1))
	var m0: float = sc.mask_of(an)
	clock.advance(1440.0)
	check(int(sc.get_meta("day", -1)) == day0 + 1 or int(sc.get_meta("day", -1)) > day0, "denní krok proběhl")
	check(sc.mask_of(an) < m0, "maskování přes den trochu odeznělo (%.3f → %.3f)" % [m0, sc.mask_of(an)])
	w.seen_enabled = false
	check(not w.seen_active() and Hooks.private_lines(w, a).size() >= 0 and w.relationship_lines(a).size() >= 0, "vypnutý modul: nic nepadá")
	w.seen_enabled = true

	section("Save / load")
	sc.record(bn, an, "support", clock.total_minutes)
	var snap: String = JSON.stringify(sc.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	sc.pairs.clear()
	sc.people.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.seen.to_dict()) == snap, "stav přežil uložení beze změny")

	section("Výkon")
	sc = w.dynamics.seen
	var live: Array = w.get_sims()   # po načtení jsou to nové uzly postav
	for x in live:
		_wake(x)
	_low(live[0])
	var t0 := Time.get_ticks_usec()
	for i in 200:
		sc.set_meta("tick_t", -1.0e12)
		Hooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 2.0, "krok je levný (%.3f ms pro %d postav)" % [per_ms, live.size()])
	w.queue_free()
	await get_tree().process_frame
