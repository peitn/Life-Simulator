extends "res://tests/test_base.gd"
## CareerComeback (scripts/sim/career_comeback.gd) + CareerComebackHooks: díra v životopise, pověst, doporučení
## (AI ručitel i žádost na postavu jiného hráče), lež v pohovoru, zkušební doba (výtky, prozrazení, ručitel),
## comeback (drb, vrácení úrovně), dlouhá nezaměstnanost, AI, serverová validace, HUD bez čísel, ukládání
## (striktní snapshot, fuzz, tolerantní načtení, save/load světa), výkon ticku.
## Spuštění: godot_run scene=res://tests/test_career_comeback.tscn
const Career := preload("res://scripts/sim/career.gd")
const CB := preload("res://scripts/sim/career_comeback.gd")
const CBH := preload("res://scripts/sim/career_comeback_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const LifeChronicle := preload("res://scripts/sim/life_chronicle.gd")
const GameSave := preload("res://scripts/save/game_save.gd")
var clock: Node
var _digit := RegEx.new()


func _ready() -> void:
	watchdog_seconds = 115.0
	_digit.compile("[0-9]")
	clock = get_node("/root/GameClock")
	clock.running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_gap()
	_units_search()
	_units_probation()
	_units_reference()
	_units_day_tick()
	_units_save()
	_units_career_api()
	await _scene()
	clock.running = false
	finish("test_career_comeback")


static func T(day: int, hour: int, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ díra v životopise a pověst
func _units_gap() -> void:
	section("Díra v životopise a pověst")
	var cb = CB.new()
	check(cb.note_unemployed("Jana Nová", 10, "fired", "office", 2), "vyhazov = nový zádrhel")
	var r: Dictionary = cb.rec("Jana Nová")
	check(String(r["cause"]) == "fired" and int(r["since"]) == 10 and int(r["best"]) == 2 and String(r["track"]) == "office",
		"zádrhel si pamatuje příčinu, den, obor a nejlepší úroveň (%s)" % str(r))
	check(cb.gap_days("Jana Nová", 17) == 7 and is_equal_approx(cb.gap_penalty("Jana Nová", 17), 0.0), "7 dní: díra ještě nevadí")
	check(is_equal_approx(cb.gap_penalty("Jana Nová", 20), 0.03), "10 dní: −3 p.b. (%.3f)" % cb.gap_penalty("Jana Nová", 20))
	check(is_equal_approx(cb.gap_penalty("Jana Nová", 60), CB.GAP_MAX), "strop díry %.2f" % CB.GAP_MAX)
	check(is_equal_approx(cb.gap_penalty("Jana Nová", 5), 0.0), "den před zádrhelem (rewind) nic")
	cb.note_unemployed("Jana Nová", 15, "quit")
	check(int(cb.rec("Jana Nová")["since"]) == 10, "běžící nezaměstnanost se nepřepisuje")
	cb.note_employed("Jana Nová", 1)
	check(cb.gap_days("Jana Nová", 30) == 0 and int(cb.rec("Jana Nová")["best"]) == 2, "práce ukončí díru, best zůstává")
	check(is_equal_approx(CB.rep_bonus(0.0), 0.0) and is_equal_approx(CB.rep_bonus(0.25), CB.REP_MAX / 3.0)
		and is_equal_approx(CB.rep_bonus(5.0), CB.REP_MAX) and is_equal_approx(CB.rep_bonus(NAN), 0.0) and is_equal_approx(CB.rep_bonus(-3.0), 0.0),
		"pověst: 0 → 0, jeden drb → třetina, strop, NaN/záporné → 0")


func _units_search() -> void:
	section("Úpravy šance při hledání")
	var cb = CB.new()
	cb.note_unemployed("Petr", 1, "fired", "warehouse", 1)
	var h: Dictionary = cb.search_adjust("Petr", 21, {"lie": false, "fresh_fired": false, "record_penalty": 0.07, "rep_positive": 0.0})
	check(is_equal_approx(float(h["bonus"]), -0.12) and is_equal_approx(float(h["record_penalty"]), 0.07) and not bool(h["ignore_fresh"]),
		"poctivě: díra −12, rejstřík zůstává (%s)" % str(h))
	var l: Dictionary = cb.search_adjust("Petr", 21, {"lie": true, "fresh_fired": true, "record_penalty": 0.07, "rep_positive": 0.0})
	check(is_equal_approx(float(l["bonus"]), CB.LIE_BONUS) and is_equal_approx(float(l["record_penalty"]), 0.0) and bool(l["ignore_fresh"]),
		"lež: díra, rejstřík i čerstvý vyhazov zamlčeny, +5 (%s)" % str(l))
	check(is_equal_approx(float(l["lie_risk"]), CB.LIE_BASE_P + CB.LIE_RECORD_P + CB.LIE_FRESH_P), "riziko prozrazení roste s rejstříkem a čerstvým vyhazovem")
	var l2: Dictionary = cb.search_adjust("Petr", 3, {"lie": true, "fresh_fired": false, "record_penalty": 0.0})
	check(is_equal_approx(float(l2["lie_risk"]), CB.LIE_BASE_P), "bez rejstříku jen základní riziko")
	check(cb.grant("Petr", "Eliška", "office", 21), "doporučení")
	var rf: Dictionary = cb.search_adjust("Petr", 22, {"lie": false, "fresh_fired": false, "record_penalty": 0.0, "rep_positive": 0.75})
	check(is_equal_approx(float(rf["bonus"]), -0.12 + CB.REF_BONUS + CB.REP_MAX) and String(rf["pref"]) == "office" and String(rf["ref_by"]) == "Eliška",
		"doporučení +15 a obor ručitele, pověst +6 (%s)" % str(rf))
	var hostile: Dictionary = cb.search_adjust("Petr", 22, {"lie": "ano", "record_penalty": INF, "rep_positive": NAN})
	check(is_finite(float(hostile["bonus"])) and float(hostile["record_penalty"]) <= 0.2, "nesmyslné vstupy nic nerozbijí")
	check(cb.has_something_to_hide("Petr", 22, false, 0.0), "díra = je co zamlčet")
	var cb2 = CB.new()
	cb2.note_unemployed("Nový", 5, "")
	check(not cb2.has_something_to_hide("Nový", 6, false, 0.0) and cb2.has_something_to_hide("Nový", 6, true, 0.0)
		and cb2.has_something_to_hide("Nový", 6, false, 0.07), "bez zádrhele a díry není co zamlčet; vyhazov/rejstřík ano")
	# Hledání: obor doporučení, zkušební doba a ručitel.
	var res: Dictionary = cb.on_search("Petr", 22, true, "office", 0, rf, false)
	check(int(res["probation"]) == CB.PROBATION_SHIFTS and String(res["voucher"]) == "Eliška" and not cb.has_ref("Petr", 22),
		"přijetí na doporučení: zkušební doba, ručitel, doporučení spotřebováno")
	var cb3 = CB.new()
	cb3.note_unemployed("Ota", 1, "fired", "retail", 0)
	cb3.grant("Ota", "Eva", "care", 1)
	var a3: Dictionary = cb3.search_adjust("Ota", 2, {})
	var res3: Dictionary = cb3.on_search("Ota", 2, true, "retail", 0, a3, false)
	check(String(res3["voucher"]) == "", "nástup jinam než na doporučení: nikdo neručí")
	var res4: Dictionary = cb3.on_search("Ota", 2, false, "", 0, {}, true)
	check(int(res4["probation"]) == 0 and int(cb3.stats["lies"]) == 1, "neúspěšná lež se jen započítá")


func _units_probation() -> void:
	section("Zkušební doba a comeback")
	var cb = CB.new()
	cb.note_unemployed("Jana", 1, "fired", "office", 2)
	cb.on_search("Jana", 5, true, "office", 0, {"ref_by": ""}, false)
	check(cb.in_probation("Jana"), "nastoupila – zkušební doba")
	var out: Dictionary = {}
	for i in CB.PROBATION_SHIFTS - 1:
		out = cb.on_shift("Jana", {"warning": false, "fraction": 1.0, "perf": 70.0, "level": 0, "roll": 0.99})
	check(String(out.get("kind", "x")) == "" and int(cb.rec("Jana")["probation"]) == 1, "devět směn: ještě jedna zbývá")
	var half: Dictionary = cb.on_shift("Jana", {"warning": false, "fraction": 0.3, "perf": 70.0, "level": 0, "roll": 0.99})
	check(String(half["kind"]) == "" and int(cb.rec("Jana")["probation"]) == 1, "půlka směny se do zkušební doby nepočítá")
	out = cb.on_shift("Jana", {"warning": false, "fraction": 1.0, "perf": 70.0, "level": 0, "roll": 0.99})
	check(String(out["kind"]) == "passed" and bool(out["comeback"]) and bool(out["restore"]), "desátá směna: comeback + vrácení zařazení (%s)" % str(out))
	check(String(cb.rec("Jana")["cause"]) == "" and not cb.in_probation("Jana") and int(cb.rec("Jana")["comebacks"]) == 1, "zádrhel uzavřen")
	# Bez zádrhele: zkušební doba ano, comeback ne; slabý výkon: bez vrácení.
	var cb2 = CB.new()
	cb2.ensure("Petr")
	cb2.on_search("Petr", 5, true, "retail", 0, {}, false)
	for i in CB.PROBATION_SHIFTS:
		out = cb2.on_shift("Petr", {"warning": false, "fraction": 1.0, "perf": 80.0, "level": 0, "roll": 0.5})
	check(String(out["kind"]) == "passed" and not bool(out["comeback"]) and not bool(out["restore"]), "první práce: jen zkušební doba, žádný comeback")
	var cb3 = CB.new()
	cb3.note_unemployed("Eva", 1, "quit", "care", 3)
	cb3.on_search("Eva", 5, true, "care", 1, {}, false)
	for i in CB.PROBATION_SHIFTS:
		out = cb3.on_shift("Eva", {"warning": false, "fraction": 1.0, "perf": 40.0, "level": 1, "roll": 0.5})
	check(bool(out["comeback"]) and not bool(out["restore"]), "comeback s průměrným výkonem: zařazení se nevrací")
	# Výtky ve zkušební době.
	var cb4 = CB.new()
	cb4.note_unemployed("Ota", 1, "fired", "kitchen", 1)
	cb4.grant("Ota", "Eva", "kitchen", 1)
	var adj: Dictionary = cb4.search_adjust("Ota", 2, {})
	cb4.on_search("Ota", 2, true, "kitchen", 0, adj, false)
	var w1: Dictionary = cb4.on_shift("Ota", {"warning": true, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": 0.5})
	check(bool(w1["warn"]) and String(w1["kind"]) == "" and String(w1["voucher"]) == "Eva", "první výtka: varování, ručitel to cítí")
	var w2: Dictionary = cb4.on_shift("Ota", {"warning": true, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": 0.5})
	check(String(w2["kind"]) == "failed", "druhá výtka = konec ve zkušební době")
	var lj: Dictionary = cb4.lost_job("Ota", 4, "probation", "kitchen", 0)
	check(bool(lj["in_probation"]) and String(lj["voucher"]) == "Eva" and String(cb4.rec("Ota")["cause"]) == "probation"
		and not cb4.in_probation("Ota") and int(cb4.stats["probation_failed"]) == 1 and int(cb4.rec("Ota")["failed"]) == 1,
		"ztráta práce ve zkušební době: neúspěch, ručitel, nový zádrhel")
	check(CB.validate_snapshot(cb4.to_dict()) == "", "stav po neúspěchu je platný snapshot")
	# Lež: prozrazení podle hodu.
	var cb5 = CB.new()
	cb5.note_unemployed("Lhář", 1, "fired", "office", 0)
	var la: Dictionary = cb5.search_adjust("Lhář", 2, {"lie": true, "fresh_fired": true, "record_penalty": 0.07})
	cb5.on_search("Lhář", 2, true, "office", 0, la, true)
	check(bool(cb5.rec("Lhář")["lied"]) and float(cb5.rec("Lhář")["lie_risk"]) > 0.1, "nastoupil na lež")
	var safe: Dictionary = cb5.on_shift("Lhář", {"warning": false, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": 0.99})
	check(String(safe["kind"]) == "", "vysoký hod: tentokrát nic")
	var caught: Dictionary = cb5.on_shift("Lhář", {"warning": false, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": 0.01})
	check(String(caught["kind"]) == "lie_caught" and int(cb5.stats["lies_caught"]) == 1, "nízký hod: provalilo se")
	var cb8 = CB.new()
	cb8.note_unemployed("Ok", 1, "fired", "office", 0)
	cb8.on_search("Ok", 2, true, "office", 0, cb8.search_adjust("Ok", 2, {"lie": true, "record_penalty": 0.07}), true)
	for i in CB.LIE_CHECK_SHIFTS:
		cb8.on_shift("Ok", {"warning": false, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": 0.99})
	var late: Dictionary = cb8.on_shift("Ok", {"warning": false, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": 0.0})
	check(String(late["kind"]) == "" and cb8.in_probation("Ok"), "po %d směnách prověrka skončila – lež už nevyplave" % CB.LIE_CHECK_SHIFTS)
	# Career propustil sám (3 výtky): on_shift nic nemění, lost_job to vyřídí.
	var cb6 = CB.new()
	cb6.note_unemployed("Kim", 1, "fired", "office", 0)
	cb6.on_search("Kim", 2, true, "office", 0, {}, false)
	var fr: Dictionary = cb6.on_shift("Kim", {"fired": true})
	check(String(fr["kind"]) == "fired" and cb6.in_probation("Kim"), "vyhazov z Career: on_shift jen ohlásí")
	# Statistická kontrola: podíl prozrazení u lži s rejstříkem během celé zkušební doby.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var caught_n := 0
	for k in 2000:
		var c7 = CB.new()
		c7.note_unemployed("X", 1, "fired", "office", 0)
		var a7: Dictionary = c7.search_adjust("X", 2, {"lie": true, "record_penalty": 0.07})
		c7.on_search("X", 2, true, "office", 0, a7, true)
		for i in CB.PROBATION_SHIFTS:
			var o7: Dictionary = c7.on_shift("X", {"warning": false, "fraction": 1.0, "perf": 50.0, "level": 0, "roll": rng.randf()})
			if String(o7["kind"]) == "lie_caught":
				caught_n += 1
				break
			if String(o7["kind"]) == "passed":
				break
	var expected := 1.0 - pow(1.0 - (CB.LIE_BASE_P + CB.LIE_RECORD_P), CB.LIE_CHECK_SHIFTS)
	var rate := float(caught_n) / 2000.0
	check(absf(rate - expected) < 0.04, "lež s rejstříkem se provalí v ~%.0f %% případů (naměřeno %.1f %%)" % [expected * 100.0, rate * 100.0])


func _units_reference() -> void:
	section("Doporučení: výběr ručitele, žádost, rozhodnutí")
	var cands := [
		{"name": "A", "employed": true, "adult": true, "rel_to": 40.0, "rel_from": 40.0},
		{"name": "B", "employed": true, "adult": true, "rel_to": 50.0, "rel_from": 30.0},
		{"name": "C", "employed": false, "adult": true, "rel_to": 90.0, "rel_from": 90.0},
		{"name": "D", "employed": true, "adult": false, "rel_to": 90.0, "rel_from": 90.0},
		{"name": "E", "employed": true, "adult": true, "rel_to": 10.0, "rel_from": 90.0},
		{"name": "F", "employed": true, "adult": true, "rel_to": 90.0, "rel_from": 10.0},
		{"name": "Me", "employed": true, "adult": true, "rel_to": 99.0, "rel_from": 99.0},
		"garbage",
	]
	check(CB.pick_voucher("Me", cands) == "A", "ručitel: zaměstnaný dospělý s oboustranně dobrým vztahem; shoda → abecedně (A)")
	check(CB.pick_voucher("Me", [cands[2], cands[3], cands[4], cands[5]]) == "", "nezaměstnaný, nezletilý, jednostranný vztah → nikdo")
	check(CB.pick_voucher("Me", [{"name": "Z", "employed": true, "adult": true, "rel_to": NAN, "rel_from": INF}]) == "", "NaN vztah neprojde")
	var cb = CB.new()
	cb.note_unemployed("Me", 1, "fired", "office", 0)
	check(cb.ask_block("Me", 2, true, "A") == "employed", "zaměstnaný nežádá")
	check(cb.ask_block("Nikdo", 2, false, "A") == "no_record", "bez záznamu")
	check(cb.ask_block("Me", 2, false, "") == "no_voucher", "nikdo vhodný")
	check(cb.ask_block("Me", 2, false, "A") == "", "jde")
	cb.note_ask("Me", 2)
	check(cb.ask_block("Me", 3, false, "A") == "ask_cooldown" and cb.ask_block("Me", 4, false, "A") == "", "odstup žádostí %d dny" % CB.ASK_GAP_DAYS)
	cb.request("Me", "A", 4)
	check(cb.ask_block("Me", 5, false, "A") == "ref_pending" and cb.pending_for("A", 5) == "Me" and cb.pending_for("A", 7) == "", "žádost čeká %d dny" % CB.REQ_DAYS)
	check(not cb.request("Me", "Me", 4) and not cb.grant("Me", "Me", "office", 4) and not cb.grant("Me", "A", "", 4), "sám sobě ani bez oboru ne")
	cb.grant("Me", "A", "office", 5)
	check(cb.has_ref("Me", 5 + CB.REF_DAYS) and not cb.has_ref("Me", 6 + CB.REF_DAYS) and not cb.pending_req("Me", 5)
		and cb.ask_block("Me", 6, false, "A") == "has_reference", "doporučení platí %d dní, žádost vyřízena" % CB.REF_DAYS)
	check(is_equal_approx(CB.give_p({"rel_from": 90.0, "boss": -20.0}), 0.0), "ručitel na kordy se šéfem se nepřimluví")
	var p_hi := CB.give_p({"rel_from": 80.0, "boss": 40.0})
	var p_rec := CB.give_p({"rel_from": 80.0, "boss": 40.0, "knows_record": true, "honesty": 0.9})
	var p_rec_dis := CB.give_p({"rel_from": 80.0, "boss": 40.0, "knows_record": true, "honesty": 0.1})
	check(p_hi > p_rec_dis and p_rec_dis > p_rec and p_rec >= 0.05 and p_hi <= 0.9, "rejstřík: poctivý ručitel váhá víc (%.2f > %.2f > %.2f)" % [p_hi, p_rec_dis, p_rec])
	check(CB.give_p({"rel_from": INF, "boss": NAN}) <= 0.9, "nesmysly omezeny")
	cb.forget("A")
	check(not cb.has_ref("Me", 6), "odchod ručitele ze světa zruší doporučení")


func _units_day_tick() -> void:
	section("Přechod dne: vypršení a dlouhá nezaměstnanost")
	var cb = CB.new()
	cb.note_unemployed("Jana", 1, "", "", 0)
	cb.ensure("Ota")
	cb.request("Jana", "Ota", 2)
	cb.note_unemployed("Ota", 1, "fired", "office", 0)
	cb.grant("Ota", "Jana", "retail", 2)
	var emp := func(n: String) -> bool: return false
	var ev: Array = cb.day_tick(5, emp)
	var kinds := {}
	for e in ev:
		kinds[String(e["kind"]) + ":" + String(e["name"])] = true
	check(kinds.has("req_expired:Jana") and not kinds.has("ref_expired:Ota"), "žádost po %d dnech vypršela, doporučení ještě platí" % CB.REQ_DAYS)
	ev = cb.day_tick(8, emp)
	kinds = {}
	for e in ev:
		kinds[String(e["kind"]) + ":" + String(e["name"])] = true
	check(kinds.has("ref_expired:Ota"), "nevyužité doporučení propadne")
	ev = cb.day_tick(15, emp)
	check(ev.size() == 1 and String(ev[0]["kind"]) == "long_gap" and String(ev[0]["name"]) == "Jana" and String(cb.rec("Jana")["cause"]) == "long_gap",
		"14 dní bez práce = zádrhel „dlouho bez práce“ (jen kdo ho ještě nemá)")
	check(cb.day_tick(16, emp).is_empty(), "jen jednou")
	var emp2 := func(n: String) -> bool: return true
	var cb2 = CB.new()
	cb2.note_unemployed("Kim", 1, "")
	check(cb2.day_tick(30, emp2).is_empty(), "zaměstnaný nedostane zádrhel")
	section("Soukromé řádky bez čísel")
	var namef := func(n: String) -> String: return n
	var cb3 = CB.new()
	cb3.note_unemployed("Jana", 1, "fired", "office", 1)
	cb3.grant("Jana", "Eva", "care", 20)
	var lines: PackedStringArray = cb3.private_lines("Jana", 20, false, namef)
	check(lines.size() == 3 and String(lines[0]) == "Za sebou: vyhazov" and String(lines[1]).contains("dlouhá díra") and String(lines[2]).contains("přimluví se za tebe Eva"), "bez práce: díra + doporučení (%s)" % " | ".join(lines))
	cb3.on_search("Jana", 20, true, "care", 0, cb3.search_adjust("Jana", 20, {"lie": true, "fresh_fired": true}), true)
	cb3.request("Ota", "Jana", 20)
	cb3.ensure("Ota")
	cb3.request("Ota", "Jana", 20)
	lines = cb3.private_lines("Jana", 21, true, namef)
	var joined := " | ".join(lines)
	check(joined.contains("Zkušební doba") and joined.contains("lež") and joined.contains("Ručí za tebe: Eva") and joined.contains("Ota tě prosí"),
		"ve zkušební době: stav, lež, ručitel, cizí žádost (%s)" % joined)
	check(_digit.search(joined) == null, "žádná čísla")
	var ev_lines: PackedStringArray = cb3.private_lines("Eva", 21, true, namef)
	check(" | ".join(ev_lines).contains("Ručíš za Jana"), "ručitel vidí, za koho ručí")


func _units_save() -> void:
	section("Ukládání: striktní snapshot, fuzz, tolerantní načtení")
	var cb = CB.new()
	cb.note_unemployed("Jana", 1, "fired", "office", 2)
	cb.grant("Jana", "Eva", "care", 3)
	cb.note_unemployed("Ota", 2, "lie_caught", "retail", 0)
	cb.request("Ota", "Eva", 3)
	cb.ensure("Lhář")
	cb.on_search("Lhář", 3, true, "office", 0, cb.search_adjust("Lhář", 3, {"lie": true, "record_penalty": 0.07}), true)
	var d: Dictionary = cb.to_dict()
	check(CB.validate_snapshot(d) == "", "platný snapshot (%s)" % CB.validate_snapshot(d))
	var cb2 = CB.new()
	cb2.from_dict(d)
	check(var_to_str(cb2.to_dict()) == var_to_str(d) and cb2.load_note == "", "round-trip beze změny")
	var bytes_ok: bool = bytes_to_var(var_to_bytes(d)) is Dictionary and CB.validate_snapshot(bytes_to_var(var_to_bytes(d))) == ""
	check(bytes_ok, "přežije binární serializaci")
	var bad := {}
	var mk := func(f: Callable) -> Dictionary:
		var x: Dictionary = d.duplicate(true)
		f.call(x)
		return x
	bad["verze"] = mk.call(func(x): x["version"] = 2)
	bad["klíč navíc"] = mk.call(func(x): x["hack"] = 1)
	bad["recs typ"] = mk.call(func(x): x["recs"] = [])
	bad["příčina"] = mk.call(func(x): x["recs"]["Jana"]["cause"] = "boss_ate_homework")
	bad["obor"] = mk.call(func(x): x["recs"]["Jana"]["track"] = "astronaut")
	bad["ručí sám za sebe"] = mk.call(func(x): x["recs"]["Ota"]["req_to"] = "Ota")
	bad["lež mimo zkušební dobu"] = mk.call(func(x): x["recs"]["Jana"]["lied"] = true)
	bad["NaN riziko"] = mk.call(func(x): x["recs"]["Lhář"]["lie_risk"] = NAN)
	bad["riziko > strop"] = mk.call(func(x): x["recs"]["Lhář"]["lie_risk"] = 0.9)
	bad["zkušební doba > 10"] = mk.call(func(x): x["recs"]["Lhář"]["probation"] = 99)
	bad["doporučení bez oboru"] = mk.call(func(x): x["recs"]["Jana"]["ref_track"] = "")
	bad["jméno s |"] = mk.call(func(x): x["recs"]["a|b"] = CB.blank())
	bad["chybí klíč"] = mk.call(func(x): x["recs"]["Jana"].erase("best"))
	bad["level float"] = mk.call(func(x): x["recs"]["Jana"]["level"] = 1.5)
	bad["záporná statistika"] = mk.call(func(x): x["stats"]["lies"] = -1)
	bad["neznámá statistika"] = mk.call(func(x): x["stats"]["cheat"] = 1)
	var big := {}
	for i in CB.MAX_RECS + 1:
		big["P%d" % i] = CB.blank()
	bad["příliš záznamů"] = mk.call(func(x): x["recs"] = big)
	var all_rejected := true
	for k in bad:
		if CB.validate_snapshot(bad[k]) == "":
			all_rejected = false
			print("    propustil: ", k)
	check(all_rejected, "striktní kontrola odmítne %d druhů vadných dat" % bad.size())
	# Náhodný fuzz: mutace hodnot nesmí shodit from_dict ani vyrobit neplatný stav.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var junk := [null, -1, 1e300, NAN, "x", [], {}, true, "office", 999999999, -99999999999]
	var fuzz_ok := true
	for i in 300:
		var x: Dictionary = d.duplicate(true)
		var names: Array = x["recs"].keys()
		var n: String = names[rng.randi() % names.size()]
		var key: String = CB.RECORD_KEYS[rng.randi() % CB.RECORD_KEYS.size()]
		x["recs"][n][key] = junk[rng.randi() % junk.size()]
		var c3 = CB.new()
		c3.from_dict(x)
		if CB.validate_snapshot(c3.to_dict()) != "":
			fuzz_ok = false
			print("    fuzz rozbil: ", key, " = ", str(x["recs"][n][key]), " -> ", CB.validate_snapshot(c3.to_dict()))
			break
	check(fuzz_ok, "300 náhodných mutací: tolerantní načtení vždy dá platný stav")
	var cf = CB.new()
	cf.from_dict({"version": 99, "recs": d["recs"]})
	check(cf.recs.is_empty() and cf.load_note == "future_version", "budoucí verze se zahodí celá")
	cf.from_dict({})
	check(cf.recs.is_empty() and cf.load_note == "", "starší save bez sekce: čistý start")
	cf.from_dict("hack")
	check(cf.recs.is_empty() and cf.load_note == "type", "nesmysl místo sekce")
	cf.from_dict({"version": 1, "recs": {"Jana": {"cause": "fired", "lied": true, "probation": 0, "lie_risk": 0.2, "voucher": "Jana",
		"ref_by": "Eva", "ref_track": "", "track": "office"}}})
	var rj: Dictionary = cf.rec("Jana")
	check(not bool(rj["lied"]) and is_equal_approx(float(rj["lie_risk"]), 0.0) and String(rj["voucher"]) == "" and String(rj["ref_by"]) == ""
		and String(rj["cause"]) == "fired" and CB.validate_snapshot(cf.to_dict()) == "", "tolerantní načtení opraví nesrovnalosti (%s)" % str(rj))


func _units_career_api() -> void:
	section("Career: bonus, zamlčený vyhazov, propuštění, vrácení úrovně")
	var c = Career.new()
	c.ensure("Jana", [], 30, T(1, 8))
	c.hire("Jana", "office", 2, T(1, 8))
	check(c.dismiss("Jana", T(3, 10)) and not c.has_job("Jana") and c.fresh_fired("Jana", T(4, 10)), "dismiss = vyhazov (čerstvý)")
	check(not c.dismiss("Jana", T(3, 11)), "nezaměstnanou propustit nejde")
	var honest: Dictionary = c.job_search("Jana", 0.999, 0.0, "", T(4, 10))
	var p_h := float(honest.get("p", 0.0))
	c.jobs["Jana"]["last_search"] = -1.0e9
	var lie: Dictionary = c.job_search("Jana", 0.999, 0.0, "", T(4, 10), 0.0, 0.05, true)
	var p_l := float(lie.get("p", 0.0))
	check(is_equal_approx(p_l - p_h, 0.18 + 0.05), "zamlčený čerstvý vyhazov + bonus: +23 p.b. (%.2f → %.2f)" % [p_h, p_l])
	c.jobs["Jana"]["last_search"] = -1.0e9
	var capped: Dictionary = c.job_search("Jana", 0.999, 0.0, "", T(4, 10), 0.0, 99.0, true)
	check(float(capped.get("p", 0.0)) <= 0.8 + 1e-6, "bonus omezen, strop šance 80 %")
	c.jobs["Jana"]["last_search"] = -1.0e9
	var hired: Dictionary = c.job_search("Jana", 0.0, 0.0, "care", T(4, 10), 0.0, 0.15)
	check(bool(hired["hired"]) and String(hired["track"]) == "care", "obor podle preference (doporučení)")
	check(c.reinstate("Jana") and int(c.record("Jana")["level"]) == 1 and int(c.stats["promotions"]) == 0, "vrácení úrovně není povýšení ze souboje")
	c.jobs["Jana"]["level"] = 4
	check(not c.reinstate("Jana"), "nad strop ne")
	check(Career.validate_snapshot(c.to_dict()), "Career snapshot v1 beze změny tvaru")
	section("Kronika: comeback uzavírá pracovní oblouk")
	check(LifeChronicle.classify("Prošel jsem zkušební dobou. Po tom všem zase stojím na nohou.") == "work_comeback"
		and bool(LifeChronicle.kind_info("work_comeback").get("r", false)), "„zase stojím na nohou“ = řešení oblouku práce")
	check(LifeChronicle.classify("V pohovoru jsem zamlčela, co se stalo. Vzali mě.") == "work_lie", "lež v pohovoru = pracovní beat")
	check(LifeChronicle.classify("Prosila jsem Evu o doporučení. Řekla, že to nejde.") == "work_reference", "odmítnuté doporučení je pracovní beat, ne odmítnutí identity")
	check(LifeChronicle.classify("Přimluvila jsem se za Petra a Petr to podělal. Šéf mi to dal sežrat.") == "work_trouble"
		and LifeChronicle.classify("Eliška se za mě přimluvila a já to nepodělala.") == "work_reference", "ostuda ručitele vs. splněný závazek")
	section("Akce v katalogu")
	for id in CB.ACTIONS:
		var a: Dictionary = ActionLibrary.get_action(id)
		check(not a.is_empty() and bool(a.get("player_only", false)) and bool(a.get("career", false)) and String(a.get("object", "x")) == "",
			"%s: player_only, career, bez cíle (server rozhoduje)" % id)


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "ComebackWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": true, "career_comeback": true}
	if dir != "":
		cfg["save_directory"] = dir
	w.net_config = cfg
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = 99999.0
		n += 1
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _remembers(s, part: String) -> bool:
	for m in s.memories:
		if str(m).contains(part):
			return true
	return false


func _shift(w, s, warning := false) -> void:
	CBH.on_shift(w, s, {"warning": warning, "fraction": 1.0, "fired": false})


func _scene() -> void:
	section("Scéna: domácnost a návrat do práce")
	var w := _world(53, "user://test-comeback-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	var eliska = _find(w, "Eliška")
	check(jana != null and petr != null and eliska != null, "Jana, Petr, Eliška")
	if jana == null or petr == null or eliska == null:
		return
	var c = w.dynamics.career
	var cb = w.dynamics.career_comeback
	check(cb != null and cb.get_script() == CB and w.comeback_active(), "HouseholdDynamics.career_comeback, zapnuto")
	CareerHooks.tick(w)
	for s in [jana, petr, eliska]:
		c.jobs[s.sim_name]["ai_day"] = 2
		c.jobs[s.sim_name]["ai_pick"] = ""
		c.jobs[s.sim_name]["hired_day"] = 1
	check(cb.recs.has(jana.sim_name) and cb.recs.has(eliska.sim_name), "evidence pro všechny dospělé")

	section("Server odmítne nesmysly")
	check(w.net.handle_command(0, String(petr.name), "ask_reference", "") == w.career_block_text("employed"), "zaměstnaný Petr o doporučení nežádá")
	check(w.net.handle_command(0, String(petr.name), "job_search_lie", "") == w.career_block_text("employed"), "zaměstnaný nelže v pohovoru")
	check(w.net.handle_command(0, String(eliska.name), "vouch_job", "") == w.career_block_text("no_request"), "nikdo Elišku nežádá")
	check(w.net.handle_command(0, String(eliska.name), "vouch_job", String(jana.name)) != "", "akce nemá cíl – cíl vybírá server")
	w.comeback_enabled = false
	check(w.net.handle_command(0, String(jana.name), "ask_reference", "") != "", "vypnutý comeback: akce nejde")
	w.comeback_enabled = true

	section("Vyhazov → zádrhel, HUD")
	c.jobs[jana.sim_name]["level"] = 2
	cb.recs[jana.sim_name]["best"] = 2
	var day := Career.day_of(float(clock.total_minutes))
	c.dismiss(jana.sim_name, float(clock.total_minutes))
	CBH.on_lost(w, jana, "fired")
	check(String(cb.rec(jana.sim_name)["cause"]) == "fired" and int(cb.rec(jana.sim_name)["since"]) == day, "zádrhel zapsán (%s)" % str(cb.rec(jana.sim_name)))
	for a in [jana, petr, eliska]:
		for b in [jana, petr, eliska]:
			if a != b:
				a.relationships[b.sim_name] = 0.0
	check(w.net.handle_command(0, String(jana.name), "ask_reference", "") == w.career_block_text("no_voucher"), "zatím nikdo, kdo by se přimluvil (vztahy)")
	for pr in [[jana, eliska, 60.0], [eliska, jana, 70.0], [jana, petr, 30.0], [petr, jana, 25.0]]:
		pr[0].relationships[pr[1].sim_name] = pr[2]
	check(CBH.pick_voucher(w, jana) == eliska, "ručitel: Eliška (nejlepší vztah)")
	check(CBH.command_block(w, jana, "job_search_lie") == "", "čerstvý vyhazov = je co zamlčet")
	check(CBH.command_block(w, eliska, "job_search_lie") == "employed", "zaměstnaná nelže")

	section("Požádat o doporučení (AI ručitel)")
	c.jobs[eliska.sim_name]["boss"] = 60.0
	check(w.net.handle_command(0, String(jana.name), "ask_reference", "") == "", "příkaz přijat")
	var done := false
	for i in 120:
		clock.advance(1.0)
		if int(cb.stats["asks"]) > 0:
			done = true
			break
	check(done, "Jana poprosila (akce doběhla)")
	var granted: bool = cb.has_ref(jana.sim_name, Career.day_of(float(clock.total_minutes)))
	check(granted != (int(cb.stats["refs_refused"]) == 1), "výsledek je buď ano, nebo ne (%s)" % ("ano" if granted else "ne"))
	if granted:
		check(jana.mood.has_moodlet("doporuceni_ano") and _remembers(eliska, "Přimluvil"), "ano: radost a vzpomínky obou")
	else:
		check(jana.mood.has_moodlet("doporuceni_ne"), "ne: zklamání")
		CBH._grant(w, jana, eliska, Career.day_of(float(clock.total_minutes)))
	check(String(cb.rec(jana.sim_name)["ref_track"]) == "office", "doporučení do oboru ručitele (kancelář)")
	check(w.net.handle_command(0, String(jana.name), "ask_reference", "") == w.career_block_text("has_reference"), "druhé doporučení ne")
	var jl: String = " | ".join(w.relationship_lines(jana))
	check(jl.contains("Doporučení") and jl.contains("Eliška"), "HUD: doporučení (%s)" % jl)

	section("Hledání s doporučením → zkušební doba s ručitelem")
	var hired := false
	for k in 40:
		c.jobs[jana.sim_name]["last_search"] = -1.0e9
		var r: Dictionary = CBH.job_search(w, jana, false)
		if bool(r.get("hired", false)):
			hired = true
			check(String(r["track"]) == "office" and String(r["voucher"]) == eliska.sim_name, "přijata do kanceláře na přímluvu Elišky")
			break
	check(hired, "Jana našla práci")
	check(cb.in_probation(jana.sim_name) and String(cb.rec(jana.sim_name)["voucher"]) == eliska.sim_name, "zkušební doba, ručí Eliška")
	check(_remembers(eliska, "nastoupil") and _remembers(jana, "na přímluvu"), "vzpomínky: přímluva")
	jl = " | ".join(w.relationship_lines(jana))
	check(jl.contains("Zkušební doba") and jl.contains("Ručí za tebe"), "HUD ve zkušební době (%s)" % jl)
	check(" | ".join(w.relationship_lines(eliska)).contains("Ručíš za"), "HUD ručitele")
	check(_digit.search(jl) == null, "HUD bez čísel")

	section("Výtka ve zkušební době → ručitel to cítí")
	var eb0 := float(c.record(eliska.sim_name)["boss"])
	_shift(w, jana, true)
	check(int(cb.rec(jana.sim_name)["p_warn"]) == 1 and is_equal_approx(float(c.record(eliska.sim_name)["boss"]), eb0 - CB.VOUCH_BOSS_WARN),
		"první výtka: šéf Elišky −%d" % int(CB.VOUCH_BOSS_WARN))

	section("Comeback po zkušební době")
	c.jobs[jana.sim_name]["perf"] = 72.0
	var rel_e0 := float(eliska.relationships.get(jana.sim_name, 0.0))
	var eb1 := float(c.record(eliska.sim_name)["boss"])
	for i in CB.PROBATION_SHIFTS:
		_shift(w, jana)
		if not cb.in_probation(jana.sim_name):
			break
	check(not cb.in_probation(jana.sim_name) and int(cb.stats["comebacks"]) == 1, "zkušební doba za ní – comeback")
	check(jana.mood.has_moodlet("comeback") and _remembers(jana, "zase stojím na nohou"), "úleva a vzpomínka „zase stojím na nohou“")
	check(int(c.record(jana.sim_name)["level"]) == 1 and jana.mood.has_moodlet("navrat_pozice"), "dobrý výkon: vrácení o úroveň (k dřívější 2)")
	check(float(c.record(eliska.sim_name)["boss"]) > eb1 and float(eliska.relationships.get(jana.sim_name, 0.0)) > rel_e0
		and eliska.mood.has_moodlet("doporuceni_vyslo_" + String(jana.name)), "ručitelka: šéf spokojenější, vztah, radost")
	var key: String = String(jana.get_script().memory_key(jana))
	var rep: Dictionary = w.gossip.reputation(key)
	print("    pověst Jany po comebacku: ", rep)
	check(int(w.gossip_observe(petr, jana, "comeback")) >= 0, "drb „comeback“ je platný druh pro GossipNetwork")
	check(float(w.gossip.reputation(key).get("positive", 0.0)) > 0.0, "kladná pověst existuje (vyhrabala se z toho)")
	check(CBH._rep_positive(w, jana) > 0.0 and CB.rep_bonus(CBH._rep_positive(w, jana)) > 0.0, "pověst se promítne do příštího hledání (+%.3f)" % CB.rep_bonus(CBH._rep_positive(w, jana)))
	check(String(cb.rec(jana.sim_name)["cause"]) == "", "zádrhel uzavřen")

	section("Lež v pohovoru (Petr) s ručitelkou → prozrazení")
	c.dismiss(petr.sim_name, float(clock.total_minutes))
	CBH.on_lost(w, petr, "fired")
	eliska.relationships[petr.sim_name] = 50.0
	petr.relationships[eliska.sim_name] = 50.0
	CBH._grant(w, petr, eliska, Career.day_of(float(clock.total_minutes)))
	var lied := false
	for k in 60:
		c.jobs[petr.sim_name]["last_search"] = -1.0e9
		var r2: Dictionary = CBH.job_search(w, petr, true)
		if bool(r2.get("hired", false)):
			lied = true
			break
	check(lied and bool(cb.rec(petr.sim_name)["lied"]) and String(cb.rec(petr.sim_name)["voucher"]) == eliska.sim_name, "Petr nastoupil na lež a na přímluvu")
	check(_remembers(petr, "zamlčel"), "ví, co zamlčel")
	cb.recs[petr.sim_name]["lie_risk"] = 0.3
	var eb2 := float(c.record(eliska.sim_name)["boss"])
	var rel_ep := float(eliska.relationships.get(petr.sim_name, 0.0))
	var caught := false
	for i in CB.PROBATION_SHIFTS:
		_shift(w, petr)
		if not c.has_job(petr.sim_name):
			caught = true
			break
	check(caught, "lež se provalila (riziko 30 % na směnu, seed deterministický)")
	if caught:
		check(String(cb.rec(petr.sim_name)["cause"]) == "lie_caught" and petr.mood.has_moodlet("lez_prozrazena") and c.fresh_fired(petr.sim_name, float(clock.total_minutes)),
			"Petr: konec, zádrhel „provalená lež“, čerstvý vyhazov")
		check(is_equal_approx(float(c.record(eliska.sim_name)["boss"]), eb2 - CB.VOUCH_BOSS_LIE)
			and float(eliska.relationships.get(petr.sim_name, 0.0)) <= rel_ep - CB.VOUCH_REL_LIE + 0.01
			and eliska.mood.has_moodlet("ostuda_doporuceni_" + String(petr.name)), "ručitelka to odnesla: šéf −%d, vztah dolů, ostuda" % int(CB.VOUCH_BOSS_LIE))
		check(_remembers(eliska, "lhal"), "Eliška ví, že jí lhal do očí")

	section("Žádost na postavu jiného hráče (MP) a „Přimluvit se“")
	var day_now := Career.day_of(float(clock.total_minutes))
	cb.recs[petr.sim_name]["asked_day"] = CB.DAY_MIN
	var old_mode: int = w.net.mode
	var old_players: Dictionary = w.net.players
	w.net.mode = w.net.Mode.HOST
	w.net.players = {1: {"sim": String(petr.name)}, 2: {"sim": String(eliska.name)}}
	check(CBH._player_owned(w, petr, eliska), "Eliška patří jinému hráči")
	CBH.finished(w, petr, {"id": "ask_reference"}, false)
	var eb_mp := float(c.record(eliska.sim_name)["boss"])
	CBH._voucher_fail(w, petr, eliska.sim_name, true)
	check(is_equal_approx(float(c.record(eliska.sim_name)["boss"]), eb_mp - CB.VOUCH_BOSS_WARN), "MP: lež kandidáta nezničí kariéru ručitele jiného hráče (šéf jen −%d)" % int(CB.VOUCH_BOSS_WARN))
	w.net.mode = old_mode
	w.net.players = old_players
	check(cb.pending_req(petr.sim_name, day_now) and cb.pending_for(eliska.sim_name, day_now) == petr.sim_name and not cb.has_ref(petr.sim_name, day_now),
		"AI za Elišku nerozhodla – žádost čeká")
	check(" | ".join(w.relationship_lines(eliska)).contains("prosí o doporučení"), "Eliška vidí soukromou žádost")
	check(w.net.handle_command(0, String(eliska.name), "vouch_job", "") == "", "Eliška se rozhodla přimluvit (příkaz přijat)")
	var vouched := false
	for i in 120:
		clock.advance(1.0)
		if cb.has_ref(petr.sim_name, Career.day_of(float(clock.total_minutes))):
			vouched = true
			break
	check(vouched and not cb.pending_req(petr.sim_name, Career.day_of(float(clock.total_minutes))), "přímluva: Petr má doporučení, žádost vyřízena")

	section("Vypršení žádosti a dlouhá nezaměstnanost (přechod dne)")
	cb.recs[petr.sim_name]["ref_by"] = ""
	cb.recs[petr.sim_name]["ref_track"] = ""
	cb.recs[petr.sim_name]["ref_until"] = CB.DAY_MIN
	cb.request(petr.sim_name, eliska.sim_name, Career.day_of(float(clock.total_minutes)))
	cb.recs[petr.sim_name]["since"] = Career.day_of(float(clock.total_minutes)) - CB.LONG_GAP_DAYS + 1
	cb.recs[petr.sim_name]["cause"] = ""
	var t0 := float(clock.total_minutes)
	clock.total_minutes = T(Career.day_of(t0) + 3, 8)
	c.set_meta("tick_t", -1.0e12)
	CareerHooks.tick(w)
	check(petr.mood.has_moodlet("doporuceni_ticho"), "žádost vypršela – Eliška se neozvala")
	check(String(cb.rec(petr.sim_name)["cause"]) == "long_gap" and petr.mood.has_moodlet("bez_prace_dlouho"), "dva týdny bez práce = zádrhel")

	section("AI: varianta hledání")
	var picks := {}
	for i in 30:
		cb.recs[petr.sim_name]["asked_day"] = CB.DAY_MIN
		picks[CBH.ai_search_variant(w, petr)] = true
	var allowed := true
	for p in picks:
		if not String(p) in ["job_search", "ask_reference", "job_search_lie"]:
			allowed = false
	check(allowed and picks.size() >= 1, "AI volí jen povolené varianty (%s)" % str(picks.keys()))
	check(CBH.ai_search_variant(w, jana) == "job_search" or CBH.command_block(w, jana, "ask_reference") == "",
		"zaměstnaná Jana: žádná zakázaná varianta")

	section("Uložení a načtení světa")
	var snap: String = var_to_str(cb.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(var_to_str(w.dynamics.career_comeback.to_dict()) == snap, "comeback přežil save/load beze změny")
	petr = _find(w, "Petr")
	jana = _find(w, "Jana")
	eliska = _find(w, "Eliška")
	var cap: Dictionary = GameSave.capture(w)
	check(bool(cap.get("ok", false)) and cap["data"]["dynamics"].has("career_comeback"), "sekce dynamics.career_comeback v uložené hře")
	var bad_save: Dictionary = cap["data"].duplicate(true)
	bad_save["dynamics"]["career_comeback"]["recs"][String(petr.sim_name)]["lie_risk"] = 5.0
	check(String(GameSave.validate_data(bad_save).get("reason", "")) == "bad_career_comeback", "podvržená sekce: celý save odmítnut (bad_career_comeback)")
	var old_save: Dictionary = cap["data"].duplicate(true)
	old_save["dynamics"].erase("career_comeback")
	check(bool(GameSave.validate_data(old_save).get("ok", false)), "starší save bez sekce projde")

	section("Výkon")
	var t_us := Time.get_ticks_usec()
	for i in 200:
		CBH.tick(w, true)
	var per := float(Time.get_ticks_usec() - t_us) / 200.0
	check(per < 2000.0, "tick comebacku pro domácnost %.0f µs (< 2 ms)" % per)
	w.queue_free()
	await get_tree().process_frame
