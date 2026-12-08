extends "res://tests/test_base.gd"
## Medication (scripts/sim/medication.gd) + MedicationHooks: psychiatr a léky ((a), 6. 12. 2026 večer) a omluva
## termínu terapie (Therapy v2).
## Jednotky: katalog akcí (soukromé veřejné popisky), objednání, návštěva (bez léků / antidepresivum /
## antipsychotikum, most na zklidnění a jeho odmítnutí, doplatek, zkrácená návštěva), nástup účinku (energie dřív než
## nálada), osobní odpověď, vedlejší účinky (odeznění × přetrvání), pravidelnost, samovolné vysazení a vysazovací
## příznaky, postupné vysazení bez příznaků, změna léku na kontrole, zklidnění (limit, rozestup, tolerance, závislost
## jen s povolenými tématy, odraz, prodloužení), absence a vyřazení, AI, omluva terapie, striktní snapshot + fuzz.
## Scéna se skutečným světem: objednání, návštěva (veřejně neutrální), lék a doplatek neutrálně v knize, denní
## dávka, dopady na depresi, vedlejší účinky, zklidnění a kombinace s alkoholem, vysazení naráz, soukromé řádky
## jen vlastníkovi, vypnutá témata, omluva terapie přes server, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_medication.tscn
const Medication := preload("res://scripts/sim/medication.gd")
const MedicationHooks := preload("res://scripts/sim/medication_hooks.gd")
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
	_units_visit()
	_units_effect()
	_units_adherence()
	_units_bridge()
	_units_missed()
	_units_ai()
	_units_therapy_cancel()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_medication")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


const CTX := {"age": 30, "content": true, "funds": 10000, "addiction": true}


## Kurz s nasazeným lékem (bez vlastní návštěvy). resp/se/persist/blunt přímo.
static func _on_med(m, n: String, med: String, start: float, resp := 0.9, se := 0.5, persist := false, blunt := false) -> Dictionary:
	m.book(n, "public", start - 20.0 * 1440.0, [0.0, 0.0, 0.0])
	var r: Dictionary = m.rec(n)
	r["stage"] = "care"
	r["med"] = med
	r["med_t"] = start
	r["resp"] = resp
	r["se"] = se
	r["se_persist"] = persist
	r["blunt"] = blunt
	r["supply"] = 30
	r["adh"] = Medication.ADH_START
	r["day_done"] = Medication.day_of(start)
	r["next_appt"] = start + 21.0 * 1440.0
	return r


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog akcí a texty")
	for id in MedicationHooks.IDS + ["therapy_cancel"]:
		var a: Dictionary = ActionLibrary.get_action(id)
		check(not a.is_empty() and bool(a.get("therapy", false)) and bool(a.get("player_only", false))
			and String(a.get("content", "")) == "mental_health" and String(a["object"]) == "",
			"akce %s (therapy, player_only, obsah duševního zdraví, bez cíle)" % id)
		var pl := String(a.get("public_label", ""))
		check(pl != "" and pl.findn("psych") < 0 and pl.findn("lék") < 0 and pl.findn("terap") < 0
			and ActionLibrary.get_action(String(a.get("public_id", ""))).is_empty(),
			"%s: veřejný popisek „%s“ nic neprozrazuje, veřejné id není skutečná akce" % [id, pl])
	var v: Dictionary = ActionLibrary.get_action("med_visit")
	check(bool(v.get("away", false)) and not bool(v.get("interruptible", true)), "návštěva je mimo parcelu a nepřerušitelná")
	var texts := {}
	for code in ["med_already", "med_no_money", "med_no_care", "med_already_there", "med_not_yet", "med_no_appt",
			"med_no_med", "med_taken", "med_no_supply", "med_no_bridge", "med_bridge_limit", "med_bridge_gap", "med_tapering"]:
		texts[Medication.block_text(code)] = true
		check(TherapyHooks.block_text(code) == Medication.block_text(code), "TherapyHooks předá text %s" % code)
	check(texts.size() == 13 and not texts.has("Tohle teď nejde."), "každý kód blokace má vlastní text")
	check(Therapy.block_text("too_late") != Therapy.block_text("cancel_used") and Therapy.block_text("too_late") != "Tohle teď nejde.",
		"omluva terapie má vlastní texty")
	check(TherapyHooks.ai_choice(null, null) == "" and MedicationHooks.command_block(null, null, "med_take") == "unknown",
		"bez světa nic")


# ------------------------------------------------------------------ objednání
func _units_booking() -> void:
	section("Objednání k psychiatrovi")
	var m = Medication.new()
	check(m.command_block("A", "med_book_public", T(6, 10), CTX) == "closed", "o víkendu zavřeno")
	check(m.command_block("A", "med_book_private", T(2, 10), {"age": 30, "content": true, "funds": 1499}) == "med_no_money",
		"soukromě bez peněz ne")
	check(m.command_block("A", "med_book_public", T(2, 10), {"age": 17, "content": true, "funds": 0}) == "minor", "nezletilý ne")
	check(m.command_block("A", "med_book_public", T(2, 10), {"age": 30, "content": false, "funds": 0}) == "content", "vypnutá témata")
	check(m.command_block("A", "med_take", T(2, 10), CTX) == "med_no_med" and m.command_block("A", "med_visit", T(2, 10), CTX) == "med_no_care",
		"bez kurzu: lék ani návštěva")
	check(m.command_block("A", "nesmysl", T(2, 10), CTX) == "unknown", "neznámá akce")
	var wp: Array = []
	var wq: Array = []
	var weekend := false
	var hours := {}
	for i in 200:
		var mm = Medication.new()
		var rr := float(i) / 200.0
		var r: Dictionary = mm.book("P%d" % i, "public", T(2, 10), [rr, fmod(rr * 7.3, 1.0), fmod(rr * 3.1, 1.0)])
		wp.append(int(r["wait_days"]))
		var appt := float(r["appt"])
		weekend = weekend or Career.weekday_of(Career.day_of(appt)) >= 5
		hours[int(Career.minute_of(appt) / 60.0)] = true
		wq.append(int(mm.book("Q%d" % i, "private", T(2, 10), [rr, 0.5, 0.5])["wait_days"]))
	check(wp.min() == 10 and wp.max() == 42, "pojišťovna 10–42 dní (%d–%d)" % [wp.min(), wp.max()])
	check(wq.min() == 2 and wq.max() == 7, "soukromě 2–7 dní")
	check(not weekend and hours.size() == 4, "termíny ve všední dny, 4 ordinační hodiny")
	var r2: Dictionary = m.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	check(bool(r2["ok"]) and String(m.rec("A")["stage"]) == "waiting" and m.command_block("A", "med_book_public", T(2, 11), CTX) == "med_already",
		"objednáno, podruhé ne")
	check(not bool(m.book("", "public", T(2, 10), [])["ok"]) and not bool(m.book("B", "x", T(2, 10), [])["ok"])
		and not bool(m.book("B", "public", NAN, [])["ok"]), "neplatné vstupy odmítnuty")


# ------------------------------------------------------------------ návštěva
func _units_visit() -> void:
	section("Návštěva: rozhodnutí psychiatra")
	var m = Medication.new()
	var w := Wallet.new(5000)
	m.book("A", "private", T(2, 10), [0.0, 0.0, 0.0])
	var appt := float(m.rec("A")["next_appt"])
	check(m.window("A", appt - 60.0) == "early" and m.window("A", appt - 30.0) == "open" and m.window("A", appt + 25.0) == "missed",
		"okno návštěvy: brzo / otevřeno / zmeškáno")
	check(not bool(m.begin_visit("A", appt - 60.0, w)["ok"]), "brzo nejde")
	var bv: Dictionary = m.begin_visit("A", appt - 10.0, w)
	check(bool(bv["ok"]) and int(bv["fee"]) == Medication.VISIT_FEE and w.funds == 3500 and String(w.log[0][0]) == "cash_out"
		and String(w.log[0][2]) == "", "soukromě 1 500 kr, v knize neutrálně")
	check(m.command_block("A", "med_visit", appt, CTX) == "med_already_there", "podruhé ne (už tam je)")
	var ev: Dictionary = m.resolve_visit("A", {"frac": 1.0, "kind": "anxiety", "need": 0.2, "now": appt + 60.0}, [0.5, 0.5, 0.5, 0.5, 0.5], w)
	check(String(ev["decision"]) == "no_med" and String(m.rec("A")["stage"]) == "ended" and String(m.rec("A")["end_reason"]) == "no_med"
		and String(m.rec("A")["med"]) == "", "nízká potřeba: bez léků, doporučí terapii, péče končí")
	# Deprese: antidepresivum, doplatek, zásoba, první kontrola za 3 týdny.
	var m2 = Medication.new()
	var w2 := Wallet.new(1000)
	m2.book("B", "public", T(2, 10), [0.0, 0.0, 0.0])
	var a2 := float(m2.rec("B")["next_appt"])
	m2.begin_visit("B", a2, w2)
	var e2: Dictionary = m2.resolve_visit("B", {"frac": 1.0, "kind": "depression", "need": 0.7, "acute": 0.8, "now": a2 + 60.0},
		[0.1, 0.5, 0.5, 0.9, 0.9], w2)
	var r2: Dictionary = m2.rec("B")
	check(String(e2["decision"]) == "start" and String(r2["med"]) == "ad" and int(r2["supply"]) == Medication.SUPPLY
		and w2.funds == 1000 - Medication.COPAY and bool(e2["refill"]), "deprese: antidepresivum, recept za doplatek 120 kr")
	check(bool(e2["bridge"]) and int(r2["bridge_left"]) == Medication.BRIDGE_DAYS, "akutní úzkost bez rizika: most na zklidnění")
	check(String(r2["stage"]) == "care" and Medication.day_of(float(r2["next_appt"])) - Medication.day_of(a2) >= Medication.FOLLOW_FIRST,
		"první kontrola za ≥ 3 týdny")
	check(float(r2["resp"]) >= 0.6, "hod pod 0,65: lék zabírá (odpověď %.2f)" % float(r2["resp"]))
	# Psychotické prožívání: antipsychotikum, bez mostu.
	var m3 = Medication.new()
	m3.book("C", "public", T(2, 10), [0.0, 0.0, 0.0])
	var a3 := float(m3.rec("C")["next_appt"])
	m3.begin_visit("C", a3, null)
	var e3: Dictionary = m3.resolve_visit("C", {"frac": 1.0, "kind": "psychosis", "need": 0.3, "acute": 0.9, "now": a3 + 60.0},
		[0.9, 0.5, 0.5, 0.5, 0.5], null)
	check(String(m3.rec("C")["med"]) == "ap" and not bool(e3["bridge"]), "psychotické prožívání: antipsychotikum i při nízké potřebě, bez mostu")
	check(bool(e3["no_copay"]) and int(m3.rec("C")["supply"]) == 0, "bez peněženky / peněz: recept se nevyzvedne")
	check(float(m3.rec("C")["resp"]) <= Medication.NONRESP_MAX, "hod nad 0,65: první lék nezabírá (odpověď %.2f)" % float(m3.rec("C")["resp"]))
	# Riziko závislosti: most odmítnut.
	var m4 = Medication.new()
	m4.book("D", "public", T(2, 10), [0.0, 0.0, 0.0])
	var a4 := float(m4.rec("D")["next_appt"])
	m4.begin_visit("D", a4, null)
	var e4: Dictionary = m4.resolve_visit("D", {"frac": 1.0, "kind": "anxiety", "need": 0.8, "acute": 0.9, "addiction_risk": true,
		"now": a4 + 60.0}, [], Wallet.new(500))
	check(bool(e4["bridge_refused"]) and int(m4.rec("D")["bridge_left"]) == 0 and String(m4.rec("D")["med"]) == "ad",
		"při riziku závislosti: lék ano, zklidnění ne")
	# Zkrácená návštěva.
	var m5 = Medication.new()
	m5.book("E", "public", T(2, 10), [0.0, 0.0, 0.0])
	var a5 := float(m5.rec("E")["next_appt"])
	m5.begin_visit("E", a5, null)
	var e5: Dictionary = m5.resolve_visit("E", {"frac": 0.3, "now": a5 + 20.0}, [], null)
	check(bool(e5["cut_short"]) and int(m5.rec("E")["visits"]) == 0 and String(m5.rec("E")["med"]) == ""
		and float(m5.rec("E")["next_appt"]) > a5, "odešel z půlky: nic nenasazeno, nový termín")
	check(m5.resolve_visit("E", {"frac": 1.0, "now": a5}, [], null).is_empty(), "bez probíhající návštěvy nic")


# ------------------------------------------------------------------ účinek
func _units_effect() -> void:
	section("Nástup účinku, odpověď, vedlejší účinky")
	var m = Medication.new()
	var t0 := T(10, 8)
	var r := _on_med(m, "A", "ad", t0, 0.9, 0.8, false, true)
	r["adh"] = 1.0
	r["taken_day"] = Medication.day_of(t0)
	var e0: Dictionary = m.effect("A", t0 + 1440.0 * 3.0)
	r["taken_day"] = Medication.day_of(t0 + 1440.0 * 12.0)
	var e12: Dictionary = m.effect("A", t0 + 1440.0 * 12.0)
	r["taken_day"] = Medication.day_of(t0 + 1440.0 * 30.0)
	var e30: Dictionary = m.effect("A", t0 + 1440.0 * 30.0)
	check(float(e0["eff"]) == 0.0, "3. den: bez účinku")
	check(float(e12["eff"]) > 0.0 and float(e12["eff"]) < 0.5, "12. den: začíná (%.2f)" % float(e12["eff"]))
	check(float(e30["eff"]) >= 0.85, "30. den: plný účinek (%.2f)" % float(e30["eff"]))
	check(float(e12["vigour"]) > float(e12["eff"]), "energie se zlepšuje dřív než nálada (%.2f > %.2f)" % [e12["vigour"], e12["eff"]])
	r["taken_day"] = Medication.day_of(t0 + 1440.0 * 2.0)
	var se2 := float(m.effect("A", t0 + 1440.0 * 2.0)["se"])
	check(se2 >= 0.6 and float(e30["se"]) == 0.0, "vedlejší účinky na začátku (%.2f), za měsíc odezní" % se2)
	check(float(e30["blunt"]) > 0.2 and float(e0["blunt"]) == 0.0, "otupělost přijde s účinkem (%.2f)" % float(e30["blunt"]))
	var rp := _on_med(m, "B", "ad", t0, 0.9, 0.8, true)
	rp["taken_day"] = Medication.day_of(t0 + 1440.0 * 40.0)
	check(float(m.effect("B", t0 + 1440.0 * 40.0)["se"]) >= 0.8 * Medication.SE_PERSIST_LEVEL - 0.001,
		"u části lidí vedlejší účinky přetrvají")
	rp["taken_day"] = Medication.day_of(t0 + 1440.0 * 30.0)
	check(float(m.effect("B", t0 + 1440.0 * 40.0)["se"]) < float(Medication.side_level(rp, t0 + 1440.0 * 31.0)) + 0.001,
		"bez užívání vedlejší účinky slábnou")
	var rn := _on_med(m, "C", "ad", t0, 0.1)
	rn["adh"] = 1.0
	check(float(m.effect("C", t0 + 1440.0 * 40.0)["eff"]) <= 0.1, "kdo na lék neodpovídá, účinek nemá")
	var rl := _on_med(m, "D", "ad", t0, 0.9)
	rl["adh"] = 0.3
	check(float(m.effect("D", t0 + 1440.0 * 40.0)["eff"]) == 0.0, "nepravidelné užívání: bez účinku")
	check(Medication.onset("ap", 10.0) > Medication.onset("ad", 10.0), "antipsychotikum nastupuje rychleji")
	# Rozložení odpovědi a přetrvání vedlejších účinků přes skutečné hody.
	var works := 0
	var persist := 0
	var blunt := 0
	var g := RandomNumberGenerator.new()
	g.seed = 77
	for i in 400:
		var mm = Medication.new()
		mm.book("X", "public", T(2, 10), [0.0, 0.0, 0.0])
		var rr: Dictionary = mm.rec("X")
		mm._start_med(rr, "ad", T(30, 9), [g.randf(), g.randf(), g.randf(), g.randf(), g.randf()], 0)
		works += 1 if float(rr["resp"]) >= 0.6 else 0
		persist += 1 if bool(rr["se_persist"]) else 0
		blunt += 1 if bool(rr["blunt"]) else 0
	check(works > 220 and works < 300, "první lék zabírá zhruba 2 ze 3 (%d / 400)" % works)
	check(persist > 80 and persist < 160 and blunt > 60 and blunt < 140, "přetrvání %d / 400, otupělost %d / 400" % [persist, blunt])


# ------------------------------------------------------------------ pravidelnost a vysazení
func _units_adherence() -> void:
	section("Pravidelnost, vysazení naráz a postupné")
	var m = Medication.new()
	var t0 := T(10, 8)
	var r := _on_med(m, "A", "ad", t0)
	check(bool(m.take("A", t0 + 60.0)["ok"]) and not bool(m.take("A", t0 + 120.0)["ok"]) and int(r["supply"]) == 29,
		"jednou denně, zásoba ubývá")
	check(m.command_block("A", "med_take", t0 + 120.0, CTX) == "med_taken", "podruhé za den: blokace")
	for d in range(1, 26):
		# Ranní dávka před denním krokem (i to musí pravidelnost poznat – prev_taken_day).
		m.take("A", t0 + 1440.0 * d + 60.0)
		m.daily("A", t0 + 1440.0 * d + 120.0, [0.5, 0.5, 0.5])
	check(float(r["adh"]) > 0.95, "pravidelně: pravidelnost ~1 (%.2f)" % float(r["adh"]))
	var lapsed := {}
	for d in range(26, 32):
		var ev: Dictionary = m.daily("A", t0 + 1440.0 * d + 120.0, [0.0, 1.0, 0.5])
		if bool(ev["lapsed"]):
			lapsed = ev
	check(not lapsed.is_empty() and bool(lapsed["disc"]) and String(r["med"]) == "", "4 dny bez dávky po 25 dnech: vysazeno, vysazovací příznaky")
	var de: Dictionary = m.effect("A", t0 + 1440.0 * 31.0)
	check(float(de["disc"]) > 0.0 and float(m.effect("A", t0 + 1440.0 * 45.0)["disc"]) == 0.0, "příznaky trvají dny, pak odezní")
	# Krátce na léku: bez vysazovacích příznaků.
	var m2 = Medication.new()
	_on_med(m2, "B", "ad", t0)
	var st: Dictionary = m2.stop("B", t0 + 1440.0 * 10.0, [0.5, 0.5])
	check(bool(st["ok"]) and not bool(st["disc"]) and bool(st["early"]), "po 10 dnech: bez příznaků (ale brzy)")
	check(not bool(m2.stop("B", t0 + 1440.0 * 11.0, [])["ok"]), "vysadit podruhé nejde")
	# Došly prášky.
	var m3 = Medication.new()
	var r3 := _on_med(m3, "C", "ad", t0)
	r3["supply"] = 0
	var ran := false
	for d in range(1, 8):
		var ev3: Dictionary = m3.daily("C", t0 + 1440.0 * (25 + d), [0.5, 0.5, 0.5])
		ran = ran or (bool(ev3["lapsed"]) and bool(ev3["ran_out"]))
	check(ran and String(r3["med"]) == "", "prášky došly: lék skončí sám (ran_out)")
	# Postupné vysazení.
	var m4 = Medication.new()
	var r4 := _on_med(m4, "D", "ad", t0)
	check(m4.command_block("D", "med_taper", T(40, 10), CTX) == "", "domluvit vysazení jde v ordinační době")
	check(m4.taper("D", T(40, 10)) and not m4.taper("D", T(40, 11)) and m4.command_block("D", "med_taper", T(40, 11), CTX) == "med_tapering",
		"vysazování běží, podruhé ne")
	var half := float(m4.effect("D", T(47, 10))["eff"])
	var full := float(Medication.onset("ad", 37.0)) * 0.9 * Medication.adh_factor(float(r4["adh"]))
	check(half < full and half > 0.0, "během vysazování účinek klesá (%.2f < %.2f)" % [half, full])
	var tapered := false
	var disc := false
	for d in range(41, 58):
		m4.take("D", T(d, 8))
		var ev4: Dictionary = m4.daily("D", T(d, 9), [0.5, 0.5, 0.5])
		tapered = tapered or bool(ev4["tapered"])
		disc = disc or bool(ev4["disc"])
	check(tapered and not disc and String(r4["med"]) == "" and String(r4["stage"]) == "ended" and String(r4["end_reason"]) == "tapered"
		and float(m4.effect("D", T(58, 9))["disc"]) == 0.0, "po domluvě postupně: bez příznaků, péče uzavřená")
	# Kontrola: změna léku při přetrvávajících vedlejších účincích / bez účinku.
	var m5 = Medication.new()
	var w := Wallet.new(1000)
	var r5 := _on_med(m5, "E", "ad", t0, 0.9, 0.9, true)
	r5["taken_day"] = Medication.day_of(t0 + 1440.0 * 21.0)
	r5["next_appt"] = t0 + 1440.0 * 21.0 + 60.0
	m5.begin_visit("E", float(r5["next_appt"]), w)
	var ev5: Dictionary = m5.resolve_visit("E", {"frac": 1.0, "kind": "depression", "need": 0.5, "now": float(r5["next_appt"]) + 60.0},
		[0.1, 0.5, 0.1, 0.9, 0.9], w)
	check(String(ev5["decision"]) == "switch" and int(r5["switches"]) == 1 and not bool(r5["se_persist"])
		and float(m5.effect("E", float(r5["next_appt"]))["disc"]) == 0.0, "nesnesitelné vedlejší účinky: jiný lék, bez vysazovacích příznaků")
	var m6 = Medication.new()
	var r6 := _on_med(m6, "F", "ad", t0, 0.1)
	r6["adh"] = 0.9
	r6["next_appt"] = t0 + 1440.0 * 45.0
	m6.begin_visit("F", float(r6["next_appt"]), null)
	check(String(m6.resolve_visit("F", {"frac": 1.0, "kind": "depression", "need": 0.6, "now": float(r6["next_appt"])}, [0.1, 0.5, 0.1, 0.9, 0.9], null)["decision"]) == "switch",
		"po 6 týdnech poctivého užívání bez účinku: změna")
	var m7 = Medication.new()
	var r7 := _on_med(m7, "G", "ad", t0, 0.1)
	r7["adh"] = 0.4
	r7["next_appt"] = t0 + 1440.0 * 45.0
	m7.begin_visit("G", float(r7["next_appt"]), null)
	check(String(m7.resolve_visit("G", {"frac": 1.0, "kind": "depression", "need": 0.6, "now": float(r7["next_appt"])}, [], null)["decision"]) == "adherence",
		"nepravidelně: lékař řeší pravidelnost, lék nemění")


# ------------------------------------------------------------------ zklidnění
func _units_bridge() -> void:
	section("Zklidnění: limit, tolerance, závislost, odraz")
	var m = Medication.new()
	var r := _on_med(m, "A", "ad", T(10, 8))
	r["bridge_left"] = Medication.BRIDGE_DAYS
	var c1: Dictionary = m.calm("A", T(10, 9), true)
	check(bool(c1["ok"]) and float(c1["relief"]) == 1.0, "první prášek: plná úleva")
	check(m.command_block("A", "med_calm", T(10, 10), CTX) == "med_bridge_gap" and not bool(m.calm("A", T(10, 10), true)["ok"]),
		"rozestup: hodinu potom ne")
	check(bool(m.calm("A", T(10, 14), true)["ok"]), "po 4 h druhý")
	check(m.command_block("A", "med_calm", T(10, 20), CTX) == "med_bridge_limit" and not bool(m.calm("A", T(10, 20), true)["ok"]),
		"třetí za den ne")
	var rel: Array = []
	for d in range(11, 24):
		var c: Dictionary = m.calm("A", T(d, 9), true)
		m.calm("A", T(d, 15), true)
		rel.append(float(c.get("relief", 0.0)))
		m.daily("A", T(d, 23), [0.5, 0.5, 0.5])
	check(float(rel[rel.size() - 1]) < float(rel[0]), "tolerance: úleva klesá (%.2f → %.2f)" % [rel[0], rel[rel.size() - 1]])
	check(float(r["bridge_dep"]) >= Medication.REBOUND_DEP, "denně dvakrát po dva týdny: závislost (%.2f)" % float(r["bridge_dep"]))
	var reb := false
	for d in range(24, 28):
		var ev: Dictionary = m.daily("A", T(d, 9), [0.5, 0.5, 0.5])
		reb = reb or bool(ev["rebound"])
	check(int(r["bridge_left"]) == 0 and reb and float(m.effect("A", T(27, 10))["rebound"]) > 0.0, "konec předpisu při závislosti: odraz úzkosti")
	check(m.command_block("A", "med_calm", T(27, 10), CTX) == "med_no_bridge", "bez předpisu nic")
	# Prodloužení odmítnuto kvůli závislosti.
	r["next_appt"] = T(28, 10)
	m.begin_visit("A", T(28, 10), null)
	var ev2: Dictionary = m.resolve_visit("A", {"frac": 1.0, "kind": "anxiety", "need": 0.6, "acute": 0.9, "now": T(28, 11)}, [], null)
	check(bool(ev2["bridge_refused"]) and int(r["bridge_left"]) == 0, "při závislosti lékař most neprodlouží")
	# Bez povolených témat závislostí: jen tolerance, žádná závislost.
	var m2 = Medication.new()
	var r2 := _on_med(m2, "B", "ad", T(10, 8))
	r2["bridge_left"] = Medication.BRIDGE_DAYS
	for d in range(10, 24):
		m2.calm("B", T(d, 9), false)
		m2.calm("B", T(d, 15), false)
	check(float(r2["bridge_dep"]) == 0.0 and float(r2["bridge_tol"]) > 0.0, "témata závislostí vypnutá: bez závislosti")
	# Jedno prodloužení bez závislosti.
	var m3 = Medication.new()
	var r3 := _on_med(m3, "C", "ad", T(10, 8))
	r3["bridge_left"] = 0
	r3["next_appt"] = T(31, 10)
	m3.begin_visit("C", T(31, 10), null)
	var e3: Dictionary = m3.resolve_visit("C", {"frac": 1.0, "kind": "anxiety", "need": 0.6, "acute": 0.8, "now": T(31, 11)}, [], null)
	check(bool(e3["bridge"]) and bool(r3["bridge_renewed"]), "prodloužení mostu (jednou)")
	r3["bridge_left"] = 0
	r3["next_appt"] = T(52, 10)
	m3.begin_visit("C", T(52, 10), null)
	var e4: Dictionary = m3.resolve_visit("C", {"frac": 1.0, "kind": "anxiety", "need": 0.6, "acute": 0.8, "now": T(52, 11)}, [], null)
	check(not bool(e4["bridge"]), "podruhé už ne")


# ------------------------------------------------------------------ absence
func _units_missed() -> void:
	section("Zmeškané kontroly")
	var m = Medication.new()
	m.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	var a := float(m.rec("A")["next_appt"])
	check(m.check_missed("A", a + 10.0).is_empty(), "v okně ještě ne")
	var e1: Dictionary = m.check_missed("A", a + 25.0)
	check(bool(e1["missed"]) and not bool(e1["dropped"]) and float(m.rec("A")["next_appt"]) > a, "první absence: nový termín")
	var a2 := float(m.rec("A")["next_appt"])
	var e2: Dictionary = m.check_missed("A", a2 + 25.0)
	check(bool(e2["dropped"]) and String(m.rec("A")["stage"]) == "ended" and String(m.rec("A")["end_reason"]) == "dropped",
		"druhá za sebou (pojišťovna): vyřazení")
	check(m.command_block("A", "med_book_public", T(40, 10), CTX) == "", "objednat se znovu jde")
	var mp = Medication.new()
	mp.book("B", "private", T(2, 10), [0.0, 0.0, 0.0])
	for i in 3:
		var ap := float(mp.rec("B")["next_appt"])
		mp.check_missed("B", ap + 25.0)
	check(String(mp.rec("B")["stage"]) == "waiting", "soukromě se nevyřazuje")


# ------------------------------------------------------------------ AI
func _units_ai() -> void:
	section("AI: dávky, návštěvy, zklidnění, objednání")
	var m = Medication.new()
	var r := _on_med(m, "A", "ad", T(10, 8))
	var base := {"need": 0.5, "barrier": 0.0, "funds": 5000, "stigma_fear": 0.0, "arousal": 20.0, "alcohol": 0.0, "hour": 9}
	var inp := base.duplicate()
	inp["roll"] = 0.1
	check(m.ai_choice("A", inp, T(12, 9)) == "med_take", "ráno: vezme lék")
	m.take("A", T(12, 9))
	check(m.ai_choice("A", inp, T(12, 10)) != "med_take", "vzatý: už ne")
	var skip := base.duplicate()
	skip["roll"] = 0.99
	skip["barrier"] = 1.0
	check(m.ai_choice("A", skip, T(13, 9)) == "" and m.ai_choice("A", inp, T(13, 11)) == "", "vynechá den (bariéra) – a ten den už nerozhoduje znovu")
	# Rozložení: bariéra deprese a vedlejší účinky snižují pravidelnost.
	var g := RandomNumberGenerator.new()
	g.seed = 5
	var taken_low := 0
	var taken_high := 0
	for i in 300:
		var mm = Medication.new()
		_on_med(mm, "X", "ad", T(10, 8), 0.9, 0.05)
		var i1 := base.duplicate()
		i1["rng"] = g
		taken_low += 1 if mm.ai_choice("X", i1, T(40, 9)) == "med_take" else 0
		var mh = Medication.new()
		_on_med(mh, "Y", "ad", T(39, 8), 0.9, 1.0)
		var i2 := base.duplicate()
		i2["barrier"] = 0.8
		i2["rng"] = g
		taken_high += 1 if mh.ai_choice("Y", i2, T(40, 9)) == "med_take" else 0
	check(taken_low > 260 and taken_high < taken_low - 60, "pravidelnost: v pohodě %d / 300, s bariérou a vedlejšími účinky %d / 300" % [taken_low, taken_high])
	# Návštěva v termínu (jednou rozhodnout).
	r["next_appt"] = T(20, 10)
	var iv := base.duplicate()
	iv["roll"] = 0.9
	check(m.ai_choice("A", iv, T(20, 9, 40)) == "med_visit", "termín: jde")
	# Zklidnění: bez alkoholu ano, s alkoholem jen impulzivní a vzácně.
	r["bridge_left"] = 5
	var ic := base.duplicate()
	ic["arousal"] = 80.0
	ic["roll3"] = 0.3
	m.take("A", T(21, 8))
	check(m.ai_choice("A", ic, T(21, 12)) == "med_calm", "vysoká úzkost: prášek na zklidnění")
	ic["alcohol"] = 0.4
	ic["impulsive"] = 0.0
	check(m.ai_choice("A", ic, T(21, 14)) == "", "po pití (neimpulzivní): ne")
	# Klidná postava bez záznamu nic nedělá a netáhne náhodu.
	var mc = Medication.new()
	var gc := RandomNumberGenerator.new()
	gc.seed = 9
	var st := gc.state
	var ic2 := base.duplicate()
	ic2["need"] = 0.2
	ic2["rng"] = gc
	check(mc.ai_choice("Z", ic2, T(2, 10)) == "" and gc.state == st and mc.people.is_empty(), "bez potřeby: nic, bez hodu, bez záznamu")
	# Vysoká potřeba: během pár všedních dní se objedná.
	var booked := ""
	for d in range(2, 30):
		var ib := base.duplicate()
		ib["need"] = 0.9
		ib["rng"] = g
		var id: String = mc.ai_choice("Z", ib, T(d, 11))
		if id.begins_with("med_book"):
			booked = id
			break
	check(booked != "", "vysoká potřeba: objedná se (%s)" % booked)
	# Vysazení „protože je líp“ se děje, ale vzácně.
	var stops := 0
	for i in 400:
		var ms = Medication.new()
		_on_med(ms, "S", "ad", T(10, 8), 0.9, 0.1)
		ms.take("S", T(60, 8))
		var isx := base.duplicate()
		isx["need"] = 0.05
		isx["rng"] = g
		stops += 1 if ms.ai_choice("S", isx, T(60, 12)) == "med_stop" else 0
	check(stops > 2 and stops < 35, "„už je mi líp“: vysazení naráz občas (%d / 400 dní)" % stops)


# ------------------------------------------------------------------ omluva terapie
func _units_therapy_cancel() -> void:
	section("Terapie v2: omluva termínu předem")
	var t = Therapy.new()
	t.book("A", "public", T(2, 10), [0.0, 0.0, 0.0])
	var appt := float(t.rec("A")["next_appt"])   # út 16. den 9:00
	check(t.command_block("A", "therapy_cancel", T(15, 11), CTX) == "too_late", "méně než 24 h předem: pozdě")
	check(t.command_block("A", "therapy_cancel", T(13, 20), CTX) == "closed", "mimo ordinační dobu: zavřeno")
	check(t.command_block("A", "therapy_cancel", T(14, 10), CTX) == "closed", "v neděli zavřeno")
	check(t.command_block("A", "therapy_cancel", T(15, 8, 30), CTX) == "", "den předem ráno (> 24 h) v ordinační době: jde")
	var c: Dictionary = t.cancel("A", T(15, 8, 30))
	check(bool(c["ok"]) and float(c["appt"]) > appt and int(c["left"]) == 0 and int(t.rec("A")["missed"]) == 0
		and float(t.rec("A")["alliance"]) == Therapy.ALLIANCE_START, "omluveno: nový termín, žádná absence, vztah beze změny")
	check(Career.day_of(float(c["appt"])) - Career.day_of(appt) >= Therapy.INTERVAL["public"] - 2, "posun o interval (%d dní)" % [Career.day_of(float(c["appt"])) - Career.day_of(appt)])
	check(t.command_block("A", "therapy_cancel", float(c["appt"]) - 2.0 * 1440.0 + 60.0, CTX) == "cancel_used"
		or not Therapy.is_office(float(c["appt"]) - 2.0 * 1440.0 + 60.0), "přes pojišťovnu jen jednou za kurz")
	check(t.check_missed("A", appt + 25.0, null).is_empty(), "původní termín se nepočítá jako absence")
	var tp = Therapy.new()
	var w := Wallet.new(5000)
	tp.book("B", "private", T(2, 10), [0.0, 0.0, 0.0])
	var ok2 := 0
	for i in 3:
		var ap := float(tp.rec("B")["next_appt"])
		var now := ap - 2.0 * 1440.0
		while not Therapy.is_office(now):
			now += 60.0
		if ap - now >= Therapy.CANCEL_NOTICE and bool(tp.cancel("B", now)["ok"]):
			ok2 += 1
	check(ok2 == 3 and w.funds == 5000, "soukromě omluva bez limitu a bez storna (%d×)" % ok2)
	# AI: deprese a strach ze stigmatu tlačí k omluvě, ne k neomluvené absenci; rozhodne jednou za termín.
	var lo := 0
	var hi := 0
	var twice := 0
	var g := RandomNumberGenerator.new()
	g.seed = 3
	for i in 300:
		for pair in [[0.0, 0.0], [1.0, 0.8]]:
			var tt = Therapy.new()
			tt.book("C", "public", T(2, 10), [0.0, 0.0, 0.0])
			var ap2 := float(tt.rec("C")["next_appt"])
			var now2 := ap2 - 1440.0 - 30.0
			var id: String = tt.ai_choice("C", {"barrier": pair[0], "stigma_fear": pair[1], "need": 0.5, "rng": g}, now2)
			if id == "therapy_cancel":
				if pair[0] > 0.5:
					hi += 1
				else:
					lo += 1
			if tt.ai_choice("C", {"barrier": pair[0], "stigma_fear": pair[1], "roll3": 0.0}, now2 + 10.0) == "therapy_cancel":
				twice += 1
	check(twice == 0, "rozhoduje se jednou za termín")
	check(lo == 0 and hi > 60 and hi < 140, "AI se omlouvá jen s bariérou (%d / 300 vs %d / 300)" % [hi, lo])
	# Migrace v1 → v2.
	var snap: Dictionary = t.to_dict()
	snap["version"] = 1
	for n in snap["people"]:
		snap["people"][n].erase("cancels")
		snap["people"][n].erase("ai_cancel_appt")
	var t2 = Therapy.new()
	check(t2.from_dict(snap) and int(t2.rec("A")["cancels"]) == 0 and float(t2.rec("A")["ai_cancel_appt"]) == -1.0,
		"uložená hra v1 se načte (omluvy 0)")
	snap["version"] = 3
	check(not Therapy.new().from_dict(snap), "budoucí verze se odmítne")


# ------------------------------------------------------------------ snapshot
func _units_snapshot() -> void:
	section("Striktní snapshot a fuzz")
	var m = Medication.new()
	_on_med(m, "A", "ad", T(10, 8))
	m.book("B", "private", T(2, 10), [0.3, 0.3, 0.3])
	var d: Dictionary = m.to_dict()
	var m2 = Medication.new()
	check(m2.from_dict(JSON.parse_string(JSON.stringify(d))) and JSON.stringify(m2.to_dict()) == JSON.stringify(d),
		"round-trip přes JSON beze změny")
	check(m2.from_dict({}) and m2.people.is_empty(), "prázdný snapshot = čistý start")
	var bad := 0
	var cases := 0
	var g := RandomNumberGenerator.new()
	g.seed = 11
	var keys: Array = Medication._new_rec().keys()
	var junk: Array = [NAN, INF, -1, 1.5, "x", null, [], {}, 1.0e12, true, "zzzzzzzzzzzzzzzzzzzzz", -1.0e12, 999999]
	for i in 400:
		var dd: Dictionary = JSON.parse_string(JSON.stringify(d))
		var k: String = keys[g.randi() % keys.size()]
		var v = junk[g.randi() % junk.size()]
		dd["people"]["A"][k] = v
		# Validace bez načtení (from_dict by u každého odmítnutí varoval); načítá se jen přijaté.
		cases += 1
		if Medication.validate_snapshot(dd):
			var mm = Medication.new()
			# Přijato jen to, co je platné: načte se a po uložení je znovu validní.
			if not mm.from_dict(dd) or not Medication.validate_snapshot(mm.to_dict()):
				bad += 1
	check(bad == 0, "fuzz %d případů: nic neplatného neprošlo" % cases)
	var broken: Dictionary = JSON.parse_string(JSON.stringify(d))
	broken["people"]["A"]["adh"] = 7.0
	var mb = Medication.new()
	check(not mb.from_dict(broken) and mb.people.is_empty(), "odmítnutý snapshot = prázdný stav")
	var big := {"version": 1, "people": {}, "stats": {}}
	for i in Medication.MAX_PEOPLE + 1:
		big["people"]["P%d" % i] = Medication._new_rec()
	check(not Medication.validate_snapshot(big), "příliš mnoho záznamů odmítnuto")
	var inc: Dictionary = JSON.parse_string(JSON.stringify(d))
	inc["people"]["A"]["stage"] = "ended"
	check(not Medication.validate_snapshot(inc), "nekonzistence (ukončeno s termínem) odmítnuta")
	var inc2: Dictionary = JSON.parse_string(JSON.stringify(d))
	inc2["people"]["A"]["med"] = ""
	inc2["people"]["A"]["taper_until"] = 5.0
	check(not Medication.validate_snapshot(inc2), "vysazování bez léku odmítnuto")
	var rm = Medication.new()
	for i in Medication.MAX_PEOPLE + 5:
		rm.rec("M%d" % i, true)
	check(rm.people.size() == Medication.MAX_PEOPLE, "záznamů nejvýš MAX_PEOPLE")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "MedicationWorld%d" % seed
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
	section("Scéna: domácnost s psychiatrem")
	var w := _world(83, "user://test-medication-%d" % OS.get_process_id())
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 2, "aspoň dva dospělí (%d)" % adults.size())
	if adults.size() < 2:
		return
	var a = adults[0]
	var b = adults[1]
	var m = w.dynamics.medication
	check(m != null and m.get_script() == Medication and w.therapy_active(), "HouseholdDynamics.medication, zapnuto")
	w.therapy_ai = false
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")

	section("Server odmítá nesmysly")
	check(w.net.handle_command(0, String(a.name), "med_take", "") == a.gendered(Medication.block_text("med_no_med")), "lék bez léku")
	check(w.net.handle_command(0, String(a.name), "med_visit", "") != "", "návštěva bez termínu")
	check(w.net.handle_command(0, String(a.name), "med_book_public", "x") != "", "objednání s cílem odmítnuto")
	clock.total_minutes = T(6, 10)
	check(w.net.handle_command(0, String(a.name), "med_book_public", "") == a.gendered(Medication.block_text("closed")), "o víkendu zavřeno")
	clock.total_minutes = T(2, 10)

	section("Objednání a návštěva (veřejně neutrální)")
	check(w.net.handle_command(0, String(a.name), "med_book_private", "") == "", "objednává se soukromě")
	check(_finish_action(a, "med_book_private"), "telefonát doběhl")
	var rec: Dictionary = m.rec(String(a.sim_name))
	check(String(rec.get("stage", "")) == "waiting" and a.mood.has_moodlet("lek_objednano"), "čeká na návštěvu, moodlet")
	var appt := float(rec["next_appt"])
	clock.total_minutes = appt - 20.0
	a.mental.dep.burden = 0.75
	a.mental.dep.episode_active = true
	var f0 := int(w.lot.funds)
	check(w.net.handle_command(0, String(a.name), "med_visit", "") == "", "jde k psychiatrovi")
	var label_ok := true
	var masked := false
	var saw_away := false
	for i in 30:
		clock.advance(1.0)
		label_ok = label_ok and String(a.net_label).findn("psych") < 0 and not String(a.net_action).begins_with("med_")
		if String(a.current_action.get("id", "")) == "med_visit":
			saw_away = saw_away or bool(a.away)
			masked = masked or (String(a.net_label) == "Vyřizuje něco ve městě" and String(a.net_action) == "errand|-1")
	check(saw_away and label_ok and masked, "mimo parcelu, veřejně jen „Vyřizuje něco ve městě“ (%s / %s)" % [a.net_label, a.net_action])
	check(_finish_action(a, "med_visit", 120), "návštěva doběhla")
	rec = m.rec(String(a.sim_name))
	check(String(rec["stage"]) == "care" and String(rec["med"]) == "ad" and int(rec["supply"]) == Medication.SUPPLY,
		"deprese: antidepresivum, zásoba na měsíc")
	check(int(w.lot.funds) == f0 - Medication.VISIT_FEE - Medication.COPAY, "zaplaceno 1 500 + doplatek 120 kr")
	var neutral := true
	for e in w.lot.ledger:
		if float(e["t"]) >= appt - 21.0 and String(e["by"]) != "":
			neutral = false
	check(neutral, "v knize rozpočtu bez jména")
	check(a.mood.has_moodlet("lek_nasazen"), "moodlet: předepsaný lék, zabere za týdny")

	section("Denní dávka a dopady")
	check(w.net.handle_command(0, String(a.name), "med_take", "") == "", "bere lék")
	check(_finish_action(a, "med_take", 30), "dávka doběhla")
	check(int(m.rec(String(a.sim_name))["supply"]) == Medication.SUPPLY - 1, "zásoba −1")
	check(w.net.handle_command(0, String(a.name), "med_take", "") == a.gendered(Medication.block_text("med_taken")), "podruhé za den ne")
	# 35 dní: každý den dávka + denní krok (bez herní simulace mezi tím – měří se jen dopady léku).
	var r: Dictionary = m.rec(String(a.sim_name))
	r["resp"] = 0.9
	r["se"] = 0.7
	r["se_persist"] = false
	# Kontrola po 3 týdnech by dala nový recept; tady jen doplníme zásobu (dojít prášky testují jednotky).
	r["supply"] = Medication.SUPPLY_MAX
	a.mental.dep.burden = 0.7
	var vig0 := float(a.mental.dep.vigour)
	a.mental.dep.vigour = 0.4
	var se_seen := false
	var start: float = clock.total_minutes
	var d0 := Medication.day_of(start)
	for d in range(1, 36):
		clock.total_minutes = float(d0 + d - 1) * 1440.0 + 8.0 * 60.0
		m.take(String(a.sim_name), clock.total_minutes)
		if d <= 8:
			a.mental.dep.burden = 0.7   # první týden lék nezabírá: zátěž držíme, ať je vidět nástup
		m.set_meta("tick_t", -1.0e12)
		MedicationHooks.tick(w)
		se_seen = se_seen or a.mood.has_moodlet("lek_nevolnost") or a.mood.has_moodlet("lek_spanek") or a.mood.has_moodlet("lek_neklid")
	check(se_seen, "první dny vedlejší účinky (nevolnost / spánek / neklid)")
	check(float(a.mental.dep.burden) < 0.6, "po měsíci zátěž deprese klesla (%.3f)" % float(a.mental.dep.burden))
	check(float(a.mental.dep.burden) >= MedicationHooks.BURDEN_FLOOR - 0.0001, "nikdy pod podlahu")
	check(float(a.mental.dep.vigour) > 0.4, "energie vzrostla (%.2f → %.2f)" % [0.4, a.mental.dep.vigour])
	check(bool(r["felt"]) and a.mood.has_moodlet("lek_zabira"), "„léky asi začínají zabírat“")
	check(not a.mood.has_moodlet("lek_vysazeni"), "pravidelně: žádné vysazovací příznaky")

	section("Zklidnění a kombinace s alkoholem")
	r["bridge_left"] = 5
	for s in [a, b]:
		if s.away:
			s._come_back()
	clock.total_minutes = float(Medication.day_of(clock.total_minutes)) * 1440.0 + 10.0 * 60.0 - 1440.0 + 1440.0
	a.mental.arousal = 85.0
	a.mental.alcohol = 0.0
	check(w.net.handle_command(0, String(a.name), "med_calm", "") == "", "bere prášek na zklidnění")
	check(_finish_action(a, "med_calm", 30), "doběhlo")
	check(float(a.mental.arousal) < 70.0 and a.mood.has_moodlet("lek_zklidneni"), "úleva (%.1f)" % float(a.mental.arousal))
	clock.total_minutes += 300.0
	a.mental.alcohol = 0.4
	a.needs.values["energy"] = 80.0
	check(w.net.handle_command(0, String(a.name), "med_calm", "") == "", "znovu, po pití")
	check(_finish_action(a, "med_calm", 30), "doběhlo")
	check(a.mood.has_moodlet("lek_kombinace") and float(a.needs.values["energy"]) < 40.0 and int(m.stats["combo"]) >= 1,
		"prášek + alkohol: silný útlum a varování")
	check(w.net.handle_command(0, String(a.name), "med_calm", "") != "", "třetí za den ne")

	section("Vysazení naráz")
	clock.total_minutes += 1440.0
	check(w.net.handle_command(0, String(a.name), "med_stop", "") == "", "vysazuje naráz")
	check(_finish_action(a, "med_stop", 30), "doběhlo")
	check(String(m.rec(String(a.sim_name))["med"]) == "" and a.mood.has_moodlet("lek_vysazeni")
		and float(m.effect(String(a.sim_name), clock.total_minutes)["disc"]) > 0.0, "po měsíci: vysazovací příznaky")
	m.set_meta("tick_t", -1.0e12)
	clock.total_minutes += 1440.0
	MedicationHooks.tick(w)
	check(a.mood.has_moodlet("lek_vysazovani_priznaky"), "další den: závratě a podrážděnost")

	section("Soukromé řádky jen vlastníkovi")
	var al := "\n".join(w.relationship_lines(a))
	var bl := "\n".join(w.relationship_lines(b))
	check(al.find("Psychiatr (") >= 0 and bl.find("Psychiatr (") < 0, "A vidí svého psychiatra, B ne")
	var pub = b.get("net_detail")
	check(typeof(pub) != TYPE_DICTIONARY or JSON.stringify(pub).findn("psychiatr") < 0, "veřejný detail nic neobsahuje")

	section("Omluva terapie přes server")
	var t = w.dynamics.therapy
	clock.total_minutes = T(Medication.day_of(clock.total_minutes) + 7 - posmod(Medication.day_of(clock.total_minutes) - 1, 7), 10)
	t.book(String(b.sim_name), "public", clock.total_minutes, [0.0, 0.0, 0.0])
	var tappt := float(t.rec(String(b.sim_name))["next_appt"])
	clock.total_minutes = tappt - 2.0 * 1440.0 + 60.0
	while not Therapy.is_office(clock.total_minutes):
		clock.total_minutes -= 1440.0
	check(w.net.handle_command(0, String(b.name), "therapy_cancel", "") == "", "omlouvá se (%s)" % Therapy.appt_text(tappt, clock.total_minutes))
	check(_finish_action(b, "therapy_cancel", 30), "telefonát doběhl")
	check(float(t.rec(String(b.sim_name))["next_appt"]) > tappt and int(t.rec(String(b.sim_name))["missed"]) == 0
		and b.mood.has_moodlet("terapie_omluva"), "nový termín, bez absence")

	section("Vypnutá témata")
	settings.set_value("mental_health", settings.MH_OFF, false)
	check(w.net.handle_command(0, String(a.name), "med_book_public", "") != "", "server odmítne")
	check(MedicationHooks.command_block(w, a, "med_take") == "content" and MedicationHooks.ai_choice(w, a) == ""
		and MedicationHooks.private_lines(w, a).is_empty(), "blokace, AI mlčí, HUD prázdný")
	# Vypnuto uprostřed léčby: účetnictví stojí (žádné vynechané dávky ani vysazení), po zapnutí od dneška.
	var rf: Dictionary = m.rec(String(a.sim_name))
	rf["med"] = "ad"
	rf["med_t"] = clock.total_minutes - 40.0 * 1440.0
	rf["supply"] = 20
	rf["miss_run"] = 0
	var adh_f := float(rf["adh"])
	for i in 6:
		clock.total_minutes += 1440.0
		m.set_meta("tick_t", -1.0e12)
		MedicationHooks.tick(w)
	check(String(rf["med"]) == "ad" and int(rf["miss_run"]) == 0 and float(rf["adh"]) == adh_f
		and int(rf["day_done"]) == Medication.day_of(clock.total_minutes), "vypnutá témata uprostřed léčby: nic se nepočítá ani nevysadí")
	settings.set_value("mental_health", settings.MH_FULL, false)

	section("AI v plném světě")
	w.therapy_ai = true
	var c = b
	var mm = Medication.new()
	w.dynamics.medication = mm
	c.mental.dep.burden = 0.9
	c.mental.dep.episode_active = true
	check(MedicationHooks.need_of(c) >= 0.55, "potřeba (%.2f)" % MedicationHooks.need_of(c))
	var got := ""
	for d in range(2, 40):
		clock.total_minutes = T(d, 11)
		var id: String = MedicationHooks.ai_choice(w, c)
		if id.begins_with("med_book"):
			got = id
			break
	check(got != "", "vážná deprese: objedná se k psychiatrovi (%s)" % got)
	w.dynamics.medication = m

	section("Save / load")
	var snap: String = JSON.stringify(m.to_dict())
	var tsnap: String = JSON.stringify(t.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	m.people.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.medication.to_dict()) == snap, "léky přežily uložení beze změny")
	check(JSON.stringify(w.dynamics.therapy.to_dict()) == tsnap, "terapie v2 přežila uložení beze změny")

	section("Výkon")
	for i in 40:
		var rr: Dictionary = w.dynamics.medication.rec("Npc%d" % i, true)
		rr["med"] = "ad"
	var t0 := Time.get_ticks_usec()
	for i in 200:
		w.dynamics.medication.set_meta("tick_t", -1.0e12)
		MedicationHooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 2.0, "krok léků je levný (%.3f ms)" % per_ms)
	var t1 := Time.get_ticks_usec()
	for i in 500:
		TherapyHooks.ai_choice(w, a)
	var ai_ms := float(Time.get_ticks_usec() - t1) / 500.0 / 1000.0
	check(ai_ms < 0.5, "rozhodnutí AI (terapie + léky) je levné (%.4f ms)" % ai_ms)
	w.queue_free()
	await get_tree().process_frame
