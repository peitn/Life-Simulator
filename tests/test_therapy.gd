extends "res://tests/test_base.gd"
## Therapy (scripts/sim/therapy.gd) + TherapyHooks: psychoterapie jako proces ((a), 6. 12. 2026).
## Jednotky: katalog akcí, objednání (lhůty, ordinační doba, terapeut, sedí/nesedí), okno a začátek sezení (platba
## neutrálně), průběh sezení (vztah, roztržka a oprava, těžké sezení, úkol, zkrácené sezení), dokončení (pojišťovna /
## soukromě), absence (storno, vyřazení), AI (jednou za termín, denní hod, líná náhoda), HUD, striktní snapshot + fuzz.
## Scéna se skutečným světem: server odmítá nesmysly, objednání hráčské postavy, odchod na sezení (veřejně jen
## „Vyřizuje něco ve městě“), dopady na psychiku, úkol, říct doma (opora × stigma), absence v ticku, soukromé řádky jen
## vlastníkovi, vypnutá / ztlumená témata, AI se objedná při skutečné potřebě, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_therapy.tscn
const Therapy := preload("res://scripts/sim/therapy.gd")
const TherapyHooks := preload("res://scripts/sim/therapy_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const Career := preload("res://scripts/sim/career.gd")
var clock: Node
var settings: Node


class Wallet extends RefCounted:
	var funds := 0
	var log: Array = []

	func _init(f: int = 0) -> void:
		funds = f

	func adjust_funds(amount: int, _now: float, kind: String, actor: String = "") -> int:
		var before := funds
		funds = maxi(0, funds + amount)
		if funds != before:
			log.append([kind, funds - before, actor])
		return funds - before


func _ready() -> void:
	watchdog_seconds = 115.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_catalog()
	_units_booking()
	_units_session()
	_units_course()
	_units_missed()
	_units_ai()
	_units_hud_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_therapy")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


const CTX := {"age": 30, "content": true, "funds": 10000}


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog akcí a texty")
	var ids := ["therapy_book_public", "therapy_book_private", "therapy_session", "therapy_homework", "therapy_quit", "therapy_tell"]
	for id in ids:
		var a: Dictionary = ActionLibrary.get_action(id)
		check(not a.is_empty() and bool(a.get("therapy", false)) and bool(a.get("player_only", false))
			and String(a.get("content", "")) == "mental_health" and String(a["object"]) == "",
			"akce %s (therapy, player_only, obsah duševního zdraví, bez cíle)" % id)
	var ses: Dictionary = ActionLibrary.get_action("therapy_session")
	check(bool(ses.get("away", false)) and not bool(ses.get("interruptible", true)) and String(ses.get("public_label", "")) != ""
		and String(ses.get("public_label", "")).findn("terap") < 0 and ActionLibrary.get_action(String(ses.get("public_id", ""))).is_empty(),
		"sezení: mimo parcelu, veřejný popisek neprozrazuje terapii, veřejné id není skutečná akce")
	var texts := {}
	for code in ["content", "minor", "already", "closed", "no_money", "no_course", "already_there", "not_yet", "no_appt",
			"no_homework", "homework_done", "already_told"]:
		texts[Therapy.block_text(code)] = true
	check(texts.size() == 12 and not texts.has("Tohle teď nejde."), "každý kód blokace má vlastní text")
	check(TherapyHooks.block_text("busy") != Therapy.block_text("unknown"), "blokace „nejsem doma“ má text")
	for f in Therapy.FOCI:
		check(Therapy.HOMEWORK.has(f) and Therapy.FOCUS_LABEL.has(f), "fokus %s má úkol a popisek" % f)


# ------------------------------------------------------------------ objednání
func _units_booking() -> void:
	section("Objednání: lhůty, ordinační doba, terapeut")
	check(Therapy.is_office(T(1, 8)) and Therapy.is_office(T(5, 17, 59)), "po 8:00 a pá 17:59 se volat dá")
	check(not Therapy.is_office(T(1, 7, 59)) and not Therapy.is_office(T(1, 18)) and not Therapy.is_office(T(6, 10))
		and not Therapy.is_office(T(7, 10)) and not Therapy.is_office(NAN), "před 8, po 18, o víkendu a NaN ne")
	var t = Therapy.new()
	check(t.command_block("A", "therapy_book_public", T(6, 10), CTX) == "closed", "v sobotu: zavřeno")
	check(t.command_block("A", "therapy_book_private", T(2, 10), {"age": 30, "content": true, "funds": 899}) == "no_money",
		"soukromě bez peněz ne")
	check(t.command_block("A", "therapy_book_public", T(2, 10), {"age": 17, "content": true, "funds": 0}) == "minor", "nezletilý ne")
	check(t.command_block("A", "therapy_book_public", T(2, 10), {"age": 30, "content": false, "funds": 0}) == "content",
		"vypnutá témata: content")
	check(t.command_block("A", "therapy_session", T(2, 10), CTX) == "no_course", "sezení bez kurzu ne")
	check(t.command_block("A", "nesmysl", T(2, 10), CTX) == "unknown", "neznámá akce: unknown")
	var waits_pub: Array = []
	var waits_pri: Array = []
	var hours := {}
	var weekend := false
	for i in 200:
		var tt = Therapy.new()
		var rr := float(i) / 200.0
		var r: Dictionary = tt.book("P%d" % i, "public", T(2, 10), [rr, fmod(rr * 7.3, 1.0), fmod(rr * 3.1, 1.0)])
		waits_pub.append(int(r["wait_days"]))
		var appt := float(r["appt"])
		hours[int(Career.minute_of(appt) / 60.0)] = true
		weekend = weekend or Career.weekday_of(Career.day_of(appt)) >= 5
		if appt < T(2, 0) + float(r["wait_days"]) * 1440.0:
			weekend = true
		var r2: Dictionary = tt.book("Q%d" % i, "private", T(2, 10), [rr, 0.5, 0.5])
		waits_pri.append(int(r2["wait_days"]))
	check(waits_pub.min() == 14 and waits_pub.max() == 35, "pojišťovna: čekání 14–35 dní (%d–%d)" % [waits_pub.min(), waits_pub.max()])
	check(waits_pri.min() == 2 and waits_pri.max() == 5, "soukromě: 2–5 dní")
	check(not weekend and hours.size() == 4 and hours.has(9) and hours.has(16), "termíny jen všední dny v ordinačních hodinách")
	var r3: Dictionary = t.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	check(bool(r3["ok"]) and String(t.rec("A")["stage"]) == "waiting" and float(r3["appt"]) == T(16, 9),
		"objednáno: čeká, první termín út 16. den 9:00", str(r3))
	check(not bool(t.book("A", "private", T(2, 11), [0.5, 0.5, 0.5])["ok"]) and t.command_block("A", "therapy_book_private", T(2, 11), CTX) == "already",
		"podruhé ne (už objednán)")
	check(not bool(t.book("A", "nesmysl", T(2, 11), [])["ok"]) and not bool(t.book("", "public", T(2, 11), [])["ok"]),
		"neplatná cesta / jméno odmítnuto")
	# Fit: deterministický, v mezích, většinou slušný, občas nesedí.
	var fits: Array = []
	for i in 400:
		fits.append(Therapy.fit_for("X%d" % i, i % 6, 0))
	var low := 0
	var sum := 0.0
	for f in fits:
		low += 1 if float(f) < Therapy.POOR_FIT else 0
		sum += float(f)
	check(fits.min() >= 0.35 and fits.max() <= 1.0 and Therapy.fit_for("Eva", 2, 0) == Therapy.fit_for("Eva", 2, 0),
		"fit 0,35..1, deterministický")
	check(sum / 400.0 > 0.7 and low > 4 and low < 80, "většinou sedí (průměr %.2f), občas ne (%d / 400)" % [sum / 400.0, low])
	# Nový kurz po skončení = jiný terapeut.
	var t2 = Therapy.new()
	t2.book("B", "public", T(2, 10), [0.5, 0.5, 0.0])
	var th0 := int(t2.rec("B")["therapist"])
	t2.quit("B", T(2, 12))
	t2.book("B", "public", T(3, 10), [0.5, 0.5, 0.0])
	check(int(t2.rec("B")["therapist"]) != th0 and int(t2.rec("B")["courses"]) == 1, "po odchodu nový kurz u jiného terapeuta")


# ------------------------------------------------------------------ začátek sezení a platba
func _units_session() -> void:
	section("Okno sezení a platba")
	var t = Therapy.new()
	var w := Wallet.new(2000)
	var r: Dictionary = t.book("A", "private", T(2, 10), [0.0, 0.0, 0.0])
	var appt := float(r["appt"])
	check(t.window("A", appt - 60.0) == "early" and t.window("A", appt - 45.0) == "open" and t.window("A", appt + 20.0) == "open"
		and t.window("A", appt + 21.0) == "missed" and t.window("Z", appt) == "none", "okno −45 … +20 minut")
	check(t.command_block("A", "therapy_session", appt - 60.0, CTX) == "not_yet", "brzo: not_yet")
	check(t.command_block("A", "therapy_session", appt + 30.0, CTX) == "no_appt", "pozdě: no_appt")
	check(not bool(t.begin_session("A", appt - 60.0, w)["ok"]), "začít brzo nejde")
	var poor := Wallet.new(500)
	check(String(t.begin_session("A", appt, poor)["reason"]) == "no_money" and poor.funds == 500, "bez peněz nezačne a nic nevezme")
	var b: Dictionary = t.begin_session("A", appt - 10.0, w)
	check(bool(b["ok"]) and int(b["fee"]) == Therapy.PRIVATE_FEE and w.funds == 2000 - Therapy.PRIVATE_FEE, "zaplaceno 900 kr")
	check(w.log.size() == 1 and String(w.log[0][0]) == "cash_out" and String(w.log[0][2]) == "", "platba v knize neutrálně, bez jména")
	check(String(t.rec("A")["stage"]) == "active" and bool(t.rec("A")["in_session"]), "první sezení: kurz aktivní, je na sezení")
	check(not bool(t.begin_session("A", appt, w)["ok"]) and t.command_block("A", "therapy_session", appt, CTX) == "already_there",
		"podruhé ne")
	check(t.quit("A", appt).is_empty() or not bool(t.quit("A", appt)["ok"]), "během sezení se ukončit nedá")
	var pub = Therapy.new()
	var pw := Wallet.new(0)
	var pr: Dictionary = pub.book("P", "public", T(2, 10), [0.0, 0.0, 0.0])
	check(bool(pub.begin_session("P", float(pr["appt"]), pw)["ok"]) and pw.log.is_empty(), "pojišťovna: bez platby")


func _sess(t, n: String, focus: String, rolls: Array, readiness := 0.5) -> Dictionary:
	var appt := float(t.rec(n)["next_appt"])
	var b: Dictionary = t.begin_session(n, appt, Wallet.new(100000))
	if not bool(b.get("ok", false)):
		return {}
	return t.resolve_session(n, {"frac": 1.0, "focus": focus, "readiness": readiness, "now": appt + 90.0}, rolls)


# ------------------------------------------------------------------ průběh kurzu
func _units_course() -> void:
	section("Sezení: vztah, roztržka a oprava, těžké sezení, úkol")
	var t = Therapy.new()
	t.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	t.rec("A")["fit"] = 0.9
	var e1: Dictionary = _sess(t, "A", "depression", [0.99, 0.99, 0.5])
	check(bool(e1["attended"]) and bool(e1["first"]) and int(e1["sessions"]) == 1 and float(e1["alliance"]) > Therapy.ALLIANCE_START,
		"první sezení: počítá se, vztah roste")
	check(String(e1["homework"]) == "depression" and String(t.rec("A")["homework"]) == "depression", "úkol podle fokusu")
	var na := float(e1["next_appt"])
	check(na - (T(16, 9)) == 14.0 * 1440.0 or Career.weekday_of(Career.day_of(na)) < 5, "další termín po 14 dnech ve všední den")
	check(int(Career.minute_of(na) / 60.0) == 9, "ve stejnou hodinu")
	check(t.command_block("A", "therapy_homework", na - 2000.0, CTX) == "" and t.do_homework("A", na - 2000.0)
		and t.command_block("A", "therapy_homework", na - 1000.0, CTX) == "homework_done", "úkol jde udělat jednou")
	# Úkol zvyšuje přínos: dva stejné kurzy, jeden s úkolem.
	var ta = Therapy.new()
	var tb = Therapy.new()
	for x in [ta, tb]:
		x.book("C", "public", T(2, 10), [0.0, 0.0, 0.0])
		x.rec("C")["fit"] = 0.8
		x.rec("C")["alliance"] = 0.5
		x.rec("C")["homework"] = "anxiety"
		x.rec("C")["stage"] = "active"
	ta.rec("C")["hw_done"] = true
	var ea: Dictionary = _sess(ta, "C", "anxiety", [0.99, 0.99, 0.5])
	var eb: Dictionary = _sess(tb, "C", "anxiety", [0.99, 0.99, 0.5])
	check(float(ea["eff"]) > float(eb["eff"]) and int(ta.rec("C")["hw_count"]) == 1, "splněný úkol: větší přínos (%.3f > %.3f)" % [ea["eff"], eb["eff"]])
	# Zaměření terapeuta: stejný fokus u specialisty o 10 % užitečnější; žádný terapeut není nejlepší pro všechny.
	var ts1 = Therapy.new()
	var ts2 = Therapy.new()
	for x in [ts1, ts2]:
		x.book("S", "public", T(2, 10), [0.0, 0.0, 0.0])
		x.rec("S")["fit"] = 0.8
		x.rec("S")["alliance"] = 0.5
	ts1.rec("S")["therapist"] = Therapy.SPECIALTY.find("trauma")
	ts2.rec("S")["therapist"] = Therapy.SPECIALTY.find("anxiety")
	var es1: Dictionary = _sess(ts1, "S", "trauma", [0.99, 0.99, 0.5])
	var es2: Dictionary = _sess(ts2, "S", "trauma", [0.99, 0.99, 0.5])
	check(absf(float(es1["eff"]) / float(es2["eff"]) - Therapy.SPECIALTY_BONUS) < 0.001 and Therapy.SPECIALTY.size() == Therapy.THERAPISTS.size(),
		"specialista na trauma: přínos ×1,1 (%.3f / %.3f)" % [es1["eff"], es2["eff"]])
	var specs := {}
	for sp in Therapy.SPECIALTY:
		specs[sp] = true
	check(specs.size() == Therapy.SPECIALTY.size(), "každý terapeut má jiné zaměření")
	# Roztržka a oprava.
	var tr = Therapy.new()
	tr.book("R", "private", T(2, 10), [0.0, 0.0, 0.0])
	tr.rec("R")["fit"] = 0.9
	tr.rec("R")["alliance"] = 0.4
	var er: Dictionary = _sess(tr, "R", "general", [0.0, 0.99, 0.5])
	check(bool(er["rupture"]) and float(er["alliance"]) < 0.4 and bool(tr.rec("R")["rupture_open"]), "roztržka srazí vztah a zůstane otevřená")
	var a_r := float(er["alliance"])
	var ep: Dictionary = _sess(tr, "R", "general", [0.0, 0.99, 0.5])
	check(bool(ep["repaired"]) and not bool(ep["rupture"]) and float(ep["alliance"]) > a_r + 0.05 and not bool(tr.rec("R")["rupture_open"]),
		"příští sezení roztržku opraví a vztah posílí")
	# Těžké sezení jen u traumatu / zrady a s důvěrou.
	var th = Therapy.new()
	th.book("H", "public", T(2, 10), [0.0, 0.0, 0.0])
	th.rec("H")["alliance"] = 0.5
	th.rec("H")["fit"] = 0.9
	var eh: Dictionary = _sess(th, "H", "trauma", [0.99, 0.0, 0.5])
	check(bool(eh["hard"]), "trauma s důvěrou: těžké sezení")
	var eh2: Dictionary = _sess(th, "H", "depression", [0.99, 0.0, 0.5])
	check(not bool(eh2["hard"]), "deprese: těžké sezení ne")
	var tl = Therapy.new()
	tl.book("L", "public", T(2, 10), [0.0, 0.0, 0.0])
	var el: Dictionary = _sess(tl, "L", "trauma", [0.99, 0.0, 0.5])
	check(not bool(el["hard"]), "bez důvěry (začátek) se do těžkého nejde")
	# Zkrácené sezení.
	var tc = Therapy.new()
	tc.book("K", "public", T(2, 10), [0.0, 0.0, 0.0])
	var appt := float(tc.rec("K")["next_appt"])
	tc.begin_session("K", appt, null)
	var ec: Dictionary = tc.resolve_session("K", {"frac": 0.3, "focus": "general", "now": appt + 30.0}, [])
	check(bool(ec["cut_short"]) and int(tc.rec("K")["sessions"]) == 0 and float(tc.rec("K")["next_appt"]) > appt
		and not bool(tc.rec("K")["in_session"]), "odchod z půlky: nepočítá se, další termín platí")
	check(tc.resolve_session("K", {"frac": 1.0, "now": appt + 100.0}, []).is_empty(), "konec bez začátku nic nedělá")

	section("Dokončení: pojišťovna po 12 sezeních, soukromě po dohodě")
	var tp = Therapy.new()
	tp.book("P", "public", T(2, 10), [0.0, 0.0, 0.0])
	var last: Dictionary = {}
	for i in 12:
		last = _sess(tp, "P", "general", [0.99, 0.99, 0.5])
	check(bool(last["completed"]) and String(tp.rec("P")["stage"]) == "ended" and String(tp.rec("P")["end_reason"]) == "completed"
		and float(tp.rec("P")["next_appt"]) < 0.0 and int(tp.rec("P")["courses"]) == 1, "pojišťovna: 12. sezení kurz uzavře")
	var tq = Therapy.new()
	tq.book("S", "private", T(2, 10), [0.0, 0.0, 0.0])
	tq.rec("S")["fit"] = 1.0
	var n_done := 0
	var prev_p := 0.0
	var mono := true
	for i in 60:
		var e: Dictionary = _sess(tq, "S", "anxiety", [0.99, 0.99, 0.5], 0.8)
		if e.is_empty():
			break
		mono = mono and float(e["progress"]) >= prev_p
		prev_p = float(e["progress"])
		n_done = int(e["sessions"])
		if bool(e["completed"]):
			break
	check(String(tq.rec("S")["end_reason"]) == "completed" and n_done >= Therapy.COMPLETE_MIN_SESSIONS and n_done <= 40,
		"soukromě: dokončení po dohodě po %d sezeních" % n_done)
	check(mono and float(tq.rec("S")["progress"]) >= Therapy.COMPLETE_PROGRESS, "pokrok neklesá a dosáhne prahu")
	# Nesedící terapeut: nápověda „zkusit jiného“.
	var tf = Therapy.new()
	tf.book("F", "private", T(2, 10), [0.0, 0.0, 0.0])
	tf.rec("F")["fit"] = 0.36
	var hinted := false
	for i in 6:
		var e2: Dictionary = _sess(tf, "F", "general", [0.0 if i % 2 == 0 else 0.99, 0.99, 0.5])
		hinted = hinted or bool(e2.get("fit_hint", false))
	check(hinted and bool(tf.rec("F")["fit_hint"]), "nesedící terapeut: po pár sezeních nápověda")
	var q: Dictionary = tf.quit("F", T(80, 10))
	check(bool(q["ok"]) and bool(q["fit_hint"]) and String(tf.rec("F")["end_reason"]) == "quit", "ukončení s nápovědou")


# ------------------------------------------------------------------ absence
func _units_missed() -> void:
	section("Absence: storno, vyřazení, další termín")
	var t = Therapy.new()
	var w := Wallet.new(300)
	t.book("A", "private", T(2, 10), [0.0, 0.0, 0.0])
	var appt := float(t.rec("A")["next_appt"])
	check(t.check_missed("A", appt + 10.0, w).is_empty(), "v okně to absence není")
	var ev: Dictionary = t.check_missed("A", appt + 25.0, w)
	check(bool(ev["missed"]) and int(ev["fee"]) == 300 and w.funds == 0 and bool(ev["first"]), "storno jen kolik je (300 z 450)")
	check(float(t.rec("A")["next_appt"]) > appt + 25.0 and String(t.rec("A")["stage"]) == "waiting", "další termín platí")
	check(t.check_missed("A", appt + 26.0, w).is_empty(), "jedna absence se nepočítá dvakrát")
	var tp = Therapy.new()
	tp.book("P", "public", T(2, 10), [0.0, 0.0, 0.0])
	var a1 := float(tp.rec("P")["next_appt"])
	var e1: Dictionary = tp.check_missed("P", a1 + 30.0, null)
	check(not bool(e1["removed"]) and int(tp.rec("P")["missed_row"]) == 1, "první absence přes pojišťovnu: varování")
	var a2 := float(tp.rec("P")["next_appt"])
	var e2: Dictionary = tp.check_missed("P", a2 + 30.0, null)
	check(bool(e2["removed"]) and String(tp.rec("P")["end_reason"]) == "removed" and float(tp.rec("P")["next_appt"]) < 0.0,
		"druhá za sebou: vyřazení")
	check(tp.command_block("P", "therapy_book_public", T(40, 10), CTX) == "", "po vyřazení se dá znovu objednat")
	# Dlouhý výpadek: nevrší se termíny v minulosti.
	var tl = Therapy.new()
	tl.book("L", "private", T(2, 10), [0.0, 0.0, 0.0])
	var far := float(tl.rec("L")["next_appt"]) + 90.0 * 1440.0
	tl.check_missed("L", far, Wallet.new(0))
	check(float(tl.rec("L")["next_appt"]) > far, "po dlouhém výpadku je další termín v budoucnu")


# ------------------------------------------------------------------ AI
func _units_ai() -> void:
	section("AI: termín, denní hod, potřeba, líná náhoda")
	var t = Therapy.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var st0 := rng.state
	check(t.ai_choice("A", {"need": 0.2, "rng": rng}, T(2, 10)) == "" and rng.state == st0 and t.people.is_empty(),
		"bez potřeby: nic, žádný hod, žádný záznam")
	check(t.ai_choice("A", {"need": 0.9, "rng": rng}, T(6, 10)) == "" and rng.state == st0, "o víkendu se nevolá (bez hodu)")
	var id: String = t.ai_choice("A", {"need": 0.9, "roll": 0.0, "roll2": 0.9, "funds": 0}, T(2, 10))
	check(id == "therapy_book_public", "velká potřeba, bez peněz: pojišťovna")
	check(t.ai_choice("A", {"need": 0.9, "roll": 0.0}, T(2, 11)) == "", "podruhé týž den ne")
	var t2 = Therapy.new()
	check(t2.ai_choice("B", {"need": 0.9, "roll": 0.0, "roll2": 0.9, "funds": 20000}, T(2, 10)) == "therapy_book_private",
		"s penězi a velkou potřebou: soukromě")
	# Sezení: rozhodnutí jednou za termín.
	t.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	var appt := float(t.rec("A")["next_appt"])
	check(t.ai_choice("A", {"roll": 0.9}, appt - 30.0) == "therapy_session", "v okně jde")
	check(t.ai_choice("A", {"roll": 0.0}, appt - 20.0) == "therapy_session", "rozhodnutí platí celý termín (nový hod nic nemění)")
	var t3 = Therapy.new()
	t3.book("C", "public", T(2, 10), [0.0, 0.0, 0.0])
	var ap3 := float(t3.rec("C")["next_appt"])
	check(t3.ai_choice("C", {"roll": 0.01, "barrier": 0.9}, ap3 - 30.0) == "" and t3.ai_choice("C", {"roll": 0.99}, ap3 - 10.0) == "",
		"vynechá: deprese vyhrála, a do konce okna se to nezmění")
	# Statistika vynechání: bariéra deprese zvyšuje podíl absencí, nikdy 100 %.
	var skip_low := 0
	var skip_high := 0
	var r2 := RandomNumberGenerator.new()
	r2.seed = 99
	for i in 600:
		var tt = Therapy.new()
		tt.book("X", "public", T(2, 10), [0.0, 0.0, 0.0])
		var ap := float(tt.rec("X")["next_appt"])
		if tt.ai_choice("X", {"barrier": 0.0, "rng": r2}, ap) == "":
			skip_low += 1
		var tu = Therapy.new()
		tu.book("X", "public", T(2, 10), [0.0, 0.0, 0.0])
		if tu.ai_choice("X", {"barrier": 1.0, "stigma_fear": 1.0, "rng": r2}, ap) == "":
			skip_high += 1
	check(skip_low < 60 and skip_high > 200 and skip_high < 600 * 0.65, "vynechání: %d / 600 bez bariéry, %d / 600 s depresí (nikdy vždy)" % [skip_low, skip_high])
	# Úkol a „zkusit jiného“.
	var t4 = Therapy.new()
	t4.book("D", "private", T(2, 10), [0.0, 0.0, 0.0])
	_sess(t4, "D", "anxiety", [0.99, 0.99, 0.5])
	var dd := Career.day_of(float(t4.rec("D")["next_appt"])) - 3
	check(t4.ai_choice("D", {"roll": 0.0}, T(dd, 12)) == "therapy_homework", "mezi sezeními: úkol")
	t4.rec("D")["fit_hint"] = true
	t4.do_homework("D", T(dd + 1, 12))
	check(t4.ai_choice("D", {"roll": 0.9, "roll3": 0.0}, T(dd + 1, 13)) == "therapy_quit", "nesedí: AI zkusí jiného")
	# Po odchodu AI týden znovu nevolá.
	t4.quit("D", T(dd + 1, 14))
	check(t4.ai_choice("D", {"need": 0.95, "roll": 0.0}, T(dd + 2, 10)) == "" and t4.ai_choice("D", {"need": 0.95, "roll": 0.0}, T(dd + 10, 10)) != "",
		"po odchodu týden pauza, pak zase")


# ------------------------------------------------------------------ HUD a snapshot
func _units_hud_snapshot() -> void:
	section("HUD a snapshot")
	var t = Therapy.new()
	t.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	var l1 := "\n".join(t.private_lines("A", T(2, 11)))
	check(l1.find("čekám na první sezení") >= 0 and l1.find("za 14 dní") >= 0, "čekání s termínem", l1)
	_sess(t, "A", "trauma", [0.99, 0.99, 0.5])
	var l2 := "\n".join(t.private_lines("A", T(17, 9)))
	check(l2.find("1. sezení") >= 0 and l2.find("Úkol z terapie") >= 0 and l2.find("Hrazený kurz: 1 z 12") >= 0, "aktivní kurz", l2)
	check(t.private_lines("nikdo", T(2, 10)).is_empty(), "cizí jméno: nic")
	var snap: Dictionary = t.to_dict()
	var js := JSON.stringify(snap)
	var t2 = Therapy.new()
	check(t2.from_dict(JSON.parse_string(js)) and JSON.stringify(t2.to_dict()) == js, "round trip přes JSON beze změny")
	check(Therapy.validate_snapshot(snap), "vlastní snapshot je validní")
	check(t2.from_dict({}) and t2.people.is_empty(), "prázdný = začátek načisto")
	var bad := 0
	var mutations := [
		["stage", "nesmysl"], ["track", "vip"], ["focus", "x"], ["homework", "x"], ["alliance", 1.5], ["fit", -0.1],
		["progress", NAN], ["sessions", -1], ["sessions", 1.5], ["therapist", 6], ["paid", -5], ["next_appt", -1.0],
		["next_appt", INF], ["in_session", 1], ["told", "ano"], ["end_reason", "completed"], ["ai_day", 1.0e12],
		["focus", "anxiety_anxiety_anxiety"],
	]
	for mu in mutations:
		var d: Dictionary = JSON.parse_string(js)
		d["people"]["A"][mu[0]] = mu[1]
		var tx = Therapy.new()
		if not Therapy.validate_snapshot(d) and not tx.from_dict(d) and tx.people.is_empty():
			bad += 1
		else:
			print("    nezachyceno: ", mu)
	check(bad == mutations.size(), "fuzz: všech %d poškozených záznamů odmítnuto" % mutations.size())
	var d2: Dictionary = JSON.parse_string(js)
	d2["people"]["A"]["navic"] = 1
	var d3: Dictionary = JSON.parse_string(js)
	d3["version"] = Therapy.VERSION + 1   # budoucí verze (v2 od 6. 12. večer: omluva termínu)
	var d4: Dictionary = JSON.parse_string(js)
	d4["people"]["x".repeat(65)] = d4["people"]["A"]
	var d5: Dictionary = JSON.parse_string(js)
	d5["stats"]["sessions"] = -1
	check(not Therapy.validate_snapshot(d2) and not Therapy.validate_snapshot(d3) and not Therapy.validate_snapshot(d4)
		and not Therapy.validate_snapshot(d5) and not Therapy.validate_snapshot("x") and not Therapy.validate_snapshot(null),
		"pole navíc, verze, dlouhé jméno, záporná statistika, špatný typ")
	var big := {"version": 1, "people": {}, "stats": {}}
	for i in Therapy.MAX_PEOPLE + 1:
		big["people"]["N%d" % i] = d2["people"]["A"].duplicate()
	check(not Therapy.validate_snapshot(big), "víc než MAX_PEOPLE lidí odmítnuto")
	var tm = Therapy.new()
	for i in Therapy.MAX_PEOPLE + 5:
		tm.rec("M%d" % i, true)
	check(tm.people.size() == Therapy.MAX_PEOPLE, "záznamů nejvýš MAX_PEOPLE")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)   # úterý 9:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "TherapyWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "therapy": true}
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


func _finish_action(s, id: String, max_minutes := 240) -> bool:
	var started := false
	for i in max_minutes:
		clock.advance(1.0)
		var cur := String(s.current_action.get("id", ""))
		if cur == id:
			started = true
		elif started:
			return true
	return started and String(s.current_action.get("id", "")) != id


func _scene() -> void:
	section("Scéna: domácnost s terapií")
	var w := _world(61, "user://test-therapy-%d" % OS.get_process_id())
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 2, "aspoň dva dospělí (%d)" % adults.size())
	if adults.size() < 2:
		return
	var a = adults[0]
	var b = adults[1]
	var t = w.dynamics.therapy
	check(t != null and t.get_script() == Therapy and w.therapy_active(), "HouseholdDynamics.therapy, terapie zapnutá")
	w.therapy_ai = false
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")

	section("Server odmítá nesmysly")
	check(w.net.handle_command(0, String(a.name), "therapy_session", "") == a.gendered(Therapy.block_text("no_course")), "sezení bez kurzu")
	check(w.net.handle_command(0, String(a.name), "therapy_homework", "") != "", "úkol bez kurzu")
	check(w.net.handle_command(0, String(a.name), "therapy_book_public", "x") != "", "objednání s cílem odmítnuto")
	clock.total_minutes = T(6, 10)   # sobota
	check(w.net.handle_command(0, String(a.name), "therapy_book_public", "") == a.gendered(Therapy.block_text("closed")), "o víkendu zavřeno")
	clock.total_minutes = T(2, 10)

	section("Objednání hráčské postavy")
	var mast0 := float(a.mental.mastery)
	check(w.net.handle_command(0, String(a.name), "therapy_book_private", "") == "", "objednává se soukromě")
	check(_finish_action(a, "therapy_book_private"), "telefonát doběhl")
	var rec: Dictionary = t.rec(String(a.sim_name))
	check(String(rec.get("stage", "")) == "waiting" and a.mood.has_moodlet("terapie_objednano"), "čeká na první sezení, moodlet")
	check(float(a.mental.mastery) >= mast0, "pocit kontroly neklesl")

	section("Odchod na sezení: veřejně neutrální")
	var appt := float(rec["next_appt"])
	clock.total_minutes = appt - 30.0
	var f0 := int(w.lot.funds)
	a.mental.sensitivity = 0.5
	var sens0 := float(a.mental.sensitivity)
	check(w.net.handle_command(0, String(a.name), "therapy_session", "") == "", "jde na sezení")
	var saw_away := false
	var label_ok := true
	var act_ok := true
	var masked := false
	for i in 30:
		clock.advance(1.0)
		# Veřejné hodnoty nesmí terapii prozradit nikdy (ani v kroku, kdy se teprve přepínají).
		label_ok = label_ok and String(a.net_label).findn("terap") < 0
		act_ok = act_ok and not String(a.net_action).begins_with("therapy")
		if String(a.current_action.get("id", "")) == "therapy_session":
			saw_away = saw_away or bool(a.away)
			masked = masked or (String(a.net_label) == "Vyřizuje něco ve městě" and String(a.net_action) == "errand|-1")
	check(saw_away, "postava odešla z parcely")
	check(label_ok and act_ok and masked, "veřejný popisek i akce neprozrazují terapii (%s / %s)" % [a.net_label, a.net_action])
	check(int(w.lot.funds) == f0 - Therapy.PRIVATE_FEE, "zaplaceno 900 kr")
	var neutral := true
	for e in w.lot.ledger:
		if float(e["t"]) >= appt - 31.0 and String(e["by"]) != "":
			neutral = false
	check(neutral, "v knize rozpočtu bez jména")
	check(_finish_action(a, "therapy_session", 200), "sezení doběhlo")
	check(not bool(a.away) and int(t.rec(String(a.sim_name))["sessions"]) == 1 and String(t.rec(String(a.sim_name))["stage"]) == "active",
		"vrátil(a) se, 1. sezení, kurz aktivní")
	var any_mood: bool = a.mood.has_moodlet("terapie_lehceji") or a.mood.has_moodlet("terapie_tezka") or a.mood.has_moodlet("terapie_neporozumeni")
	check(any_mood, "prožitek sezení (úleva / těžké / nepochopení)")
	check(float(a.mental.sensitivity) <= sens0 + 0.02, "citlivost úzkosti nevzrostla (%.3f → %.3f)" % [sens0, a.mental.sensitivity])

	section("Přímé dopady sezení (bez herního času)")
	a.mental.sensitivity = 0.6
	a.mental.dep.burden = 0.5
	a.mental.dep.pessimism = 0.5
	a.psy.voice.hopelessness = 0.6
	var m1 := float(a.mental.mastery)
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 1.0, "focus": "depression", "alliance": 0.7}, clock.total_minutes)
	check(float(a.mental.sensitivity) < 0.6 and float(a.mental.dep.burden) < 0.5 and float(a.mental.dep.pessimism) < 0.5
		and float(a.psy.voice.hopelessness) < 0.6 and (float(a.mental.mastery) > m1 or m1 >= 0.99),
		"citlivost, zátěž, pesimismus, beznaděj dolů; kontrola nahoru")
	var floor_s := float(a.mental.baseline_sensitivity(a.mental_cfg())) * TherapyHooks.SENS_FLOOR
	for i in 200:
		TherapyHooks._apply_session(w, a, {"attended": true, "eff": 1.2, "focus": "anxiety", "alliance": 1.0}, clock.total_minutes + float(i))
	check(float(a.mental.sensitivity) >= floor_s - 1.0e-6 and float(a.mental.dep.burden) >= TherapyHooks.BURDEN_FLOOR - 1.0e-6,
		"ani 200 sezení zranitelnost nevymaže (podlahy %.3f / %.2f)" % [floor_s, TherapyHooks.BURDEN_FLOOR])
	a.mental.dep.scar = 0.5
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 0.8, "focus": "general", "alliance": 0.7, "completed": true,
		"progress": 0.85}, clock.total_minutes)
	check(float(a.mental.dep.scar) < 0.5 - 0.05 and a.mood.has_moodlet("terapie_dokoncena"), "dokončení po dohodě: menší jizva, moodlet")
	a.mood.remove_moodlet("terapie_dokoncena")
	a.mental.dep.scar = 0.5
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 0.8, "focus": "general", "alliance": 0.7, "completed": true,
		"progress": 0.2}, clock.total_minutes)
	var scar_part := float(a.mental.dep.scar)
	check(scar_part < 0.5 and scar_part > 0.5 * 0.8 + 0.05 and a.mood.has_moodlet("terapie_dokoncena"),
		"konec hrazeného kurzu s malým pokrokem není „vyléčeno“: jizva jen trochu (%.3f)" % scar_part)
	# Klesající výnos v kurzu: stejné sezení na konci kurzu ubere méně zátěže než na začátku.
	a.mental.dep.burden = 0.6
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 1.0, "focus": "depression", "alliance": 0.7, "progress": 0.0}, clock.total_minutes)
	var d_early := 0.6 - float(a.mental.dep.burden)
	a.mental.dep.burden = 0.6
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 1.0, "focus": "depression", "alliance": 0.7, "progress": 0.9}, clock.total_minutes)
	var d_late := 0.6 - float(a.mental.dep.burden)
	check(d_late > 0.0 and d_late < d_early * 0.7, "klesající výnos: pozdě %.4f < brzy %.4f" % [d_late, d_early])
	# Ztlumená témata: dopady slabší, vypnutá: žádné.
	settings.set_value("mental_health", settings.MH_MUTED, false)
	clock.advance(1.0)
	a.mental.dep.burden = 0.5
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 1.0, "focus": "depression", "alliance": 0.7}, clock.total_minutes)
	var muted_drop := 0.5 - float(a.mental.dep.burden)
	settings.set_value("mental_health", settings.MH_FULL, false)
	clock.advance(1.0)
	a.mental.dep.burden = 0.5
	TherapyHooks._apply_session(w, a, {"attended": true, "eff": 1.0, "focus": "depression", "alliance": 0.7}, clock.total_minutes)
	var full_drop := 0.5 - float(a.mental.dep.burden)
	check(muted_drop > 0.0 and muted_drop < full_drop, "ztlumeno: slabší dopad (%.4f < %.4f)" % [muted_drop, full_drop])

	section("Úkol z terapie")
	var r2: Dictionary = t.rec(String(a.sim_name))
	clock.total_minutes = float(r2["next_appt"]) - 3.0 * 1440.0
	if Therapy.is_office(clock.total_minutes) == false:
		clock.total_minutes = float(r2["next_appt"]) - 2.0 * 1440.0
	check(w.net.handle_command(0, String(a.name), "therapy_homework", "") == "", "dělá úkol")
	check(_finish_action(a, "therapy_homework"), "úkol doběhl")
	check(bool(t.rec(String(a.sim_name))["hw_done"]) and a.mood.has_moodlet("terapie_ukol"), "úkol hotový, moodlet")
	check(w.net.handle_command(0, String(a.name), "therapy_homework", "") == a.gendered(Therapy.block_text("homework_done")), "podruhé ne")

	section("Říct doma: opora nebo stigma")
	for s in [a, b]:
		if s.away:
			s._come_back()
	b.relationships[String(a.sim_name)] = 40.0
	var rb0 := float(b.relationships.get(String(a.sim_name), 0.0))
	check(w.net.handle_command(0, String(a.name), "therapy_tell", "") == "", "říká to doma")
	check(_finish_action(a, "therapy_tell"), "rozhovor doběhl")
	var told := bool(t.rec(String(a.sim_name))["told"])
	var reacted: bool = a.mood.has_moodlet("terapie_podpora") or a.mood.has_moodlet("terapie_shozeno_" + String(b.name)) \
		or a.mood.has_moodlet("terapie_nikdo")
	check(told or a.mood.has_moodlet("terapie_nikdo"), "doma to vědí (nebo nikdo nebyl doma)")
	check(reacted, "reakce: opora / stigma / nikdo")
	if a.mood.has_moodlet("terapie_podpora"):
		check(float(b.relationships.get(String(a.sim_name), 0.0)) >= rb0, "opora: vztah posluchače neklesl")
	check(w.net.handle_command(0, String(a.name), "therapy_tell", "") != "" or not told, "podruhé už ne")
	# Stigma statisticky: posluchač se silným rysem stigma a nízkým vztahem shazuje častěji.
	var dismiss := 0
	var trials := 0
	for i in 60:
		var tt = Therapy.new()
		w.dynamics.therapy = tt
		tt.book(String(a.sim_name), "public", T(2, 10), [0.0, 0.0, 0.0])
		b.relationships[String(a.sim_name)] = -30.0
		a.mood.remove_moodlet("terapie_shozeno_" + String(b.name))
		TherapyHooks._tell(w, a, tt, clock.total_minutes)
		if bool(tt.rec(String(a.sim_name))["told"]):
			trials += 1
			if a.mood.has_moodlet("terapie_shozeno_" + String(b.name)):
				dismiss += 1
	w.dynamics.therapy = t
	check(trials == 0 or dismiss > 0, "při chladném vztahu někdy přijde „na cvokaře?“ (%d / %d)" % [dismiss, trials])

	section("Absence v ticku")
	var ra: Dictionary = t.rec(String(a.sim_name))
	var na := float(ra["next_appt"])
	clock.total_minutes = na + 25.0
	var f1 := int(w.lot.funds)
	t.set_meta("tick_t", -1.0e12)
	TherapyHooks.tick(w)
	check(int(t.rec(String(a.sim_name))["missed"]) == 1 and int(w.lot.funds) == f1 - Therapy.NO_SHOW_FEE
		and a.mood.has_moodlet("terapie_storno"), "zmeškané sezení: storno 450 kr a výčitky")
	check(float(t.rec(String(a.sim_name))["next_appt"]) > clock.total_minutes, "další termín platí")
	# Pojistka: „na sezení“ bez akce sezení se uzavře jako nedoběhlé.
	t.rec(String(a.sim_name))["in_session"] = true
	t.set_meta("tick_t", -1.0e12)
	TherapyHooks.tick(w)
	check(not bool(t.rec(String(a.sim_name))["in_session"]), "visící „na sezení“ se uzavře")

	section("Soukromé řádky jen vlastníkovi")
	var al := "\n".join(w.relationship_lines(a))
	var bl := "\n".join(w.relationship_lines(b))
	check(al.find("Terapie (") >= 0 and bl.find("Terapie (") < 0, "A vidí svou terapii, B ne")
	var pub = b.get("net_detail")
	check(typeof(pub) != TYPE_DICTIONARY or JSON.stringify(pub).find("Terapie") < 0, "veřejný detail B nic neobsahuje")

	section("Vypnutá témata")
	settings.set_value("mental_health", settings.MH_OFF, false)
	check(w.net.handle_command(0, String(a.name), "therapy_quit", "") != "", "server akci odmítne")
	check(TherapyHooks.command_block(w, a, "therapy_book_public") == "content", "blokace content")
	check(TherapyHooks.ai_choice(w, a) == "" and TherapyHooks.private_lines(w, a).is_empty(), "AI mlčí, HUD prázdný")
	settings.set_value("mental_health", settings.MH_FULL, false)

	section("AI se objedná při skutečné potřebě")
	w.therapy_ai = true
	var c = b
	var tn = Therapy.new()
	w.dynamics.therapy = tn
	c.mental.dep.burden = 0.85
	c.mental.dep.episode_active = true
	check(TherapyHooks.need_of(c) >= 0.45, "potřeba pomoci (%.2f)" % TherapyHooks.need_of(c))
	var booked := ""
	for d in range(2, 30):
		clock.total_minutes = T(d, 11)
		var id: String = TherapyHooks.ai_choice(w, c)
		if id.begins_with("therapy_book"):
			booked = id
			break
	check(booked != "", "během pár všedních dní se objedná (%s)" % booked)
	var calm = a
	var tq = Therapy.new()
	w.dynamics.therapy = tq
	calm.mental.dep.burden = 0.05
	calm.mental.dep.episode_active = false
	calm.mental.stress = 5.0
	calm.mental.conditions = {}
	var st: int = calm.rng.state
	var any := false
	for d in range(2, 20):
		clock.total_minutes = T(d, 11)
		if TherapyHooks.need_of(calm) < 0.45 and TherapyHooks.ai_choice(w, calm) != "":
			any = true
	check(not any and (TherapyHooks.need_of(calm) >= 0.45 or (calm.rng.state == st and tq.people.is_empty())),
		"klidná postava se neobjednává a nemění proud náhody")
	w.dynamics.therapy = t

	section("Save / load")
	var snap: String = JSON.stringify(t.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	t.people.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.therapy.to_dict()) == snap, "stav terapie přežil uložení beze změny")

	section("Výkon")
	for i in 40:
		w.dynamics.therapy.rec("Npc%d" % i, true)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		w.dynamics.therapy.set_meta("tick_t", -1.0e12)
		TherapyHooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 2.0, "krok terapie je levný (%.3f ms)" % per_ms)
	var t1 := Time.get_ticks_usec()
	for i in 500:
		TherapyHooks.ai_choice(w, a)
	var ai_ms := float(Time.get_ticks_usec() - t1) / 500.0 / 1000.0
	check(ai_ms < 0.5, "rozhodnutí AI je levné (%.4f ms)" % ai_ms)
	w.queue_free()
	await get_tree().process_frame
