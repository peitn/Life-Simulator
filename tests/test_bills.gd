extends "res://tests/test_base.gd"
## HouseholdBills (scripts/sim/household_bills.gd) + BillsHooks: životní náklady, účty, eskalace (upomínka, odpojený
## proud, výzva k vystěhování, exekutor), večerka na sekeru a prázdná spíž, půjčky banka/lichvář (tajný dluh,
## návštěva, odhalení, zabavení), podpora z úřadu práce, přiznání dluhu, tlak, AI, rewind, striktní snapshot + fuzz,
## a scéna se skutečným světem (server odmítá nesmysly, akce hráče, odpojený proud blokuje spotřebiče, návštěva
## lichváře doma, exekutor odnese věc, finanční stres, hádka o peníze, save/load, HUD jen vlastníkovi).
## Spuštění: godot_run scene=res://tests/test_bills.tscn
const Bills := preload("res://scripts/sim/household_bills.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
var clock: Node


class Wallet extends RefCounted:
	var funds := 0
	var log: Array = []

	func _init(f: int = 0) -> void:
		funds = f

	func adjust_funds(amount: int, _now: float, kind: String, _actor: String = "") -> int:
		var before := funds
		funds = maxi(0, funds + amount)
		if funds != before:
			log.append([kind, funds - before])
		return funds - before


func _ready() -> void:
	watchdog_seconds = 115.0
	clock = get_node("/root/GameClock")
	clock.running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_catalog()
	_units_costs()
	_units_escalation()
	_units_bank()
	_units_shark()
	_units_benefits()
	_units_time_ai()
	_units_save()
	await _scene()
	clock.running = false
	finish("test_bills")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


static func _kinds(events: Array) -> Array:
	var out: Array = []
	for e in events:
		out.append(String(e["kind"]))
	return out


## Posune účty den po dni od `from` do `to` (včetně) a vrátí všechny události.
static func _run_days(b, w, from: int, to: int, adults: Array, employed := {}) -> Array:
	var all: Array = []
	for d in range(from, to + 1):
		all.append_array(b.advance(T(d), w, adults, employed))
	return all


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog akcí a texty")
	for k in Bills.MONEY_ACTIONS:
		var a: Dictionary = ActionLibrary.get_action(k)
		check(not a.is_empty() and bool(a.get("player_only", false)) and bool(a.get("money", false)) and String(a["object"]) == "",
			"akce %s v knihovně (player_only, money, bez cíle)" % k)
	var ok_txt := true
	for code in ["nothing_due", "no_money", "has_loan", "bad_credit", "no_job", "no_debt", "has_job", "already", "not_now",
			"no_secret", "minor", "power", "pantry"]:
		if Bills.block_text(code) == "Tohle teď nejde.":
			ok_txt = false
	check(ok_txt, "každý kód blokace má vlastní text")
	check(ActionLibrary.random_line("complaint_money", RandomNumberGenerator.new()) != "", "repliky hádky o peníze")
	check(Bills.kr(1234567) == "1 234 567 kr" and Bills.kr(-500) == "-500 kr" and Bills.kr(0) == "0 kr", "formát částek")
	check(Bills.weekday_of(1) == 0 and Bills.weekday_of(8) == 0 and Bills.day_of(T(8)) == 8, "den 1 = pondělí")


# ------------------------------------------------------------------ náklady a autoplatba
func _units_costs() -> void:
	section("Ukotvení, jídlo, nájem, energie podle spotřeby, autoplatba")
	var b = Bills.new()
	var w := Wallet.new(100000)
	var ad := ["A", "B", "C"]
	check(b.advance(T(1), w, ad, {}).is_empty() and w.funds == 100000 and b.last_day == 1, "první krok jen ukotví den (nic se neúčtuje zpětně)")
	b.advance(T(2), w, ad, {})
	check(w.funds == 100000 - 3 * Bills.GROCERY_PER_ADULT_DAY, "denní nákup jídla za 3 dospělé (−%d kr)" % (3 * Bills.GROCERY_PER_ADULT_DAY))
	check(b.advance(T(2, 20), w, ad, {}).is_empty() and w.funds == 100000 - 255, "týž den podruhé nic")
	b.note_usage("tv", 600.0)
	b.note_usage("stove", 120.0)
	b.note_usage("bookshelf", 600.0)
	b.note_usage("tv", -50.0)
	b.note_usage("tv", NAN)
	b.note_usage("tv", INF)
	var exp_en := Bills.ENERGY_BASE + int(floor((600.0 + 120.0 * 1.5) / 60.0 * float(Bills.ENERGY_PER_HOUR)))
	check(b.energy_estimate() == exp_en, "energie = základ + vážená spotřeba (TV, sporák 1,5×); kniha/záporné/NaN/INF se nepočítají", str(b.energy_estimate()))
	var ev := _run_days(b, w, 3, 8, ad)
	check(_kinds(ev).has("bills_issued") and not b.bill_of("rent").is_empty() and int(b.bill_of("energy")["amount"]) == exp_en,
		"pondělí (den 8): nájem a energie vystavené", str(_kinds(ev)))
	check(int(b.bill_of("rent")["due"]) == 8 + Bills.DUE_DAYS and b.usage == 0.0, "splatnost za %d dní, spotřeba vynulovaná" % Bills.DUE_DAYS)
	var f8 := w.funds
	_run_days(b, w, 9, 12, ad)
	check(not b.bills.is_empty() and w.funds == f8 - 4 * 255, "před splatností autoplatba nic nestrhne")
	_run_days(b, w, 13, 13, ad)
	check(b.bills.is_empty() and w.funds == f8 - 5 * 255 - Bills.RENT_WEEKLY - exp_en, "v den splatnosti autoplatba zaplatí vše")
	check(b.household_strain(13) == 0.0 and b.personal_strain("A", 13) == 0.0, "bez dluhů žádný tlak")
	check(b.private_lines("A", T(13)).has("Účty: vše zaplaceno"), "HUD: vše zaplaceno")

	section("Přežitelnost: jeden dospělý na nejnižší mzdě, bez půjčky (Grok #580)")
	var bs = Bills.new()
	var ws := Wallet.new(15000)
	bs.advance(T(1), ws, ["Solo"], {})
	var min_wage := 850
	var ok_weeks := true
	for d in range(2, 29):
		if Bills.weekday_of(d) < 5:
			ws.adjust_funds(min_wage, T(d), "wage")
			bs.note_usage("tv", 120.0)
			bs.note_usage("stove", 40.0)
		bs.advance(T(d), ws, ["Solo"], {})
		if bs.overdue_total(d) > 0:
			ok_weeks = false
	check(ok_weeks and ws.funds > 0, "4 týdny bez dluhu po splatnosti (rozpočet %d kr)" % ws.funds)
	var bu = Bills.new()
	var wu := Wallet.new(15000)
	bu.advance(T(1), wu, ["Solo"], {})
	var first_overdue := -1
	for d in range(2, 60):
		bu.advance(T(d), wu, ["Solo"], {})
		if first_overdue < 0 and bu.overdue_total(d) > 0:
			first_overdue = d
			break
	check(first_overdue >= 21, "bez příjmu vydrží startovní rezerva aspoň 3 týdny (první dluh den %d)" % first_overdue)
	var ln2 := "\n".join(bu.private_lines("Solo", T(first_overdue)))
	check(ln2.find("Pozor: výzva k vystěhování přijde za") >= 0 or ln2.find("Pozor: energetika") >= 0, "HUD předem varuje, kolik dní zbývá do tvrdých následků", ln2)

	section("Pořadí plateb a částečná platba")
	var b2 = Bills.new()
	b2.add_bill("groceries", 400, 1, 1)
	b2.add_bill("energy", 700, 1, 1)
	b2.add_bill("rent", 3200, 1, 1)
	var w2 := Wallet.new(3500)
	check(b2.pay(w2, T(2), 2, true) == 3500, "zaplaceno vše, co bylo")
	check(b2.bill_of("rent").is_empty() and int(b2.bill_of("energy")["amount"]) == 400 and int(b2.bill_of("groceries")["amount"]) == 400,
		"nejdřív nájem, pak energie (částečně), večerka nakonec")
	check(int(b2.add_bill("energy", 100, 3, 9)["amount"]) == 500 and int(b2.bill_of("energy")["due"]) == 1 and b2.bills.size() == 2,
		"stejný druh se přičte k otevřenému účtu (nejstarší splatnost zůstává)")
	var b3 = Bills.new()
	var w3 := Wallet.new(3000)
	b3.add_bill("rent", 3200, 1, 1)
	b3.pay(w3, T(2), 2, true)
	var ev3: Array = []
	b3._escalate(1 + Bills.LATE_FEE_AFTER, ev3)
	check(int(b3.bill_of("rent")["amount"]) == 200 + 20, "penále 10 %% jen z dlužné části (200 → 220), ne z už zaplacených 3 000", str(b3.bill_of("rent")))
	b3.bad_credit["Old"] = 5
	b3.bad_credit["New"] = 500
	b3.ai_day["Old"] = 1
	b3.advance(T(20), w3, [], {})
	b3.advance(T(21), w3, [], {})
	check(not b3.bad_credit.has("Old") and b3.bad_credit.has("New") and not b3.ai_day.has("Old"), "prošlé záznamy se uklízí (save nebobtná)")
	check(b2.add_bill("nonsense", 100, 1, 1).is_empty() and b2.add_bill("rent", 0, 1, 1).is_empty() and b2.add_bill("rent", -5, 1, 1).is_empty(),
		"neznámý druh / nulová / záporná částka se odmítne")


# ------------------------------------------------------------------ eskalace
func _units_escalation() -> void:
	section("Bez peněz: večerka na sekeru → prázdná spíž")
	var b = Bills.new()
	var w := Wallet.new(0)
	var ad := ["A", "B"]
	b.advance(T(1), w, ad, {})
	var ev := _run_days(b, w, 2, 8, ad)
	check(int(b.bill_of("groceries")["amount"]) == 7 * 170 and not b.pantry_empty(), "7 dní na sekeru (%d kr), limit ještě ne" % (7 * 170))
	ev.append_array(_run_days(b, w, 9, 10, ad))
	check(b.pantry_empty() and _kinds(ev).count("pantry_empty") == 1, "nad limitem %d kr prázdná spíž (událost jednou)" % Bills.TAB_LIMIT)
	check(b.object_block("stove") == "pantry" and b.object_block("fridge") == "" and b.object_block("tv") == "",
		"sporák: není z čeho vařit; lednice (zbytky) a TV jdou")
	var tab := int(b.bill_of("groceries")["amount"])
	_run_days(b, w, 11, 11, ad)
	check(int(b.bill_of("groceries")["amount"]) >= tab, "s prázdnou spíží se dluh ve večerce nezvětšuje o další nákupy")

	section("Upomínka, odpojení proudu, výzva k vystěhování, exekutor")
	var all := ev
	all.append_array(_run_days(b, w, 12, 45, ad))
	var k := _kinds(all)
	var rent: Dictionary = b.bill_of("rent")
	check(k.has("late_fee") and bool(rent["fee"]), "upomínka s penále %d %%" % Bills.LATE_FEE_PCT)
	check(k.has("power_cut") and b.power_off and not b.bill_of("reconnect").is_empty(), "po %d dnech odpojený proud + poplatek za připojení" % Bills.POWER_CUT_AFTER)
	check(b.object_block("tv") == "power" and b.object_block("treadmill") == "power" and b.object_block("shower") == "",
		"bez proudu nejde TV ani pás; sprcha jde (studená)")
	check(k.has("evict_notice") and b.evict_notice, "nájem %d dní po splatnosti → výzva k vystěhování" % Bills.EVICT_NOTICE_AFTER)
	check(k.count("seize") >= 1, "nájem %d dní po splatnosti → exekutor (každých %d dní)" % [Bills.SEIZE_AFTER, Bills.SEIZE_EVERY], str(k.count("seize")))
	var strain: float = b.household_strain(45)
	check(strain > 0.8 and strain <= 1.0, "tlak domácnosti v krizi (%.2f)" % strain)
	var lines := b.private_lines("A", T(45))
	var joined := "\n".join(lines)
	check(joined.find("po splatnosti") >= 0 and joined.find("Proud: odpojený") >= 0 and joined.find("výzva k vystěhování") >= 0
		and joined.find("lednice je prázdná") >= 0, "HUD ukáže dluhy, proud, výzvu i prázdnou lednici")
	var w_rich := Wallet.new(1000000)
	var paid: int = b.pay(w_rich, T(46), 46, false)
	check(paid > 0 and b.bills.is_empty() and not b.power_off and not b.evict_notice and not b.pantry_empty(),
		"po zaplacení všeho: proud zpět, výzva i prázdná spíž zrušené")
	check(int(b.stats["power_cuts"]) == 1 and int(b.stats["evict_notices"]) == 1, "statistiky eskalace")
	check(b.apply_seizure("rent", 0, w_rich, T(46), 46) == 0 and int(b.stats["seizures"]) == 1, "zabavení bez výnosu nic neplatí")


# ------------------------------------------------------------------ banka
func _units_bank() -> void:
	section("Banka: jen se zaměstnáním, splátky, vymáhání")
	var b = Bills.new()
	var w := Wallet.new(0)
	b.advance(T(1), w, ["A"], {})
	check(b.command_block("A", "loan_bank", T(1), {"has_job": false, "age": 30, "funds": 0}) == "no_job", "bez práce banka nepůjčí")
	check(b.command_block("A", "loan_bank", T(1), {"has_job": true, "age": 17, "funds": 0}) == "minor", "nezletilý nic")
	check(b.command_block("A", "loan_bank", T(1), {"has_job": true, "age": 30, "funds": 0}) == "", "se zaměstnáním ano")
	var r: Dictionary = b.take_loan("A", "bank", w, T(1))
	var l: Dictionary = b.loan("A", "bank")
	check(bool(r["ok"]) and w.funds == Bills.BANK_PRINCIPAL and int(l["owed"]) == Bills.BANK_PRINCIPAL * Bills.BANK_TOTAL_PCT / 100
		and int(l["installment"]) == 700, "půjčka 5 000 kr, splatit 5 600 kr po 700 kr")
	check(not bool(b.take_loan("A", "bank", w, T(1))["ok"]) and b.command_block("A", "loan_bank", T(1), {"has_job": true, "age": 30}) == "has_loan",
		"druhá bankovní půjčka ne")
	w.funds = 5000
	var ev := _run_days(b, w, 2, 8, [], {})
	check(int(l["owed"]) == 4900 and w.funds == 4300 and int(l["missed"]) == 0, "týdenní splátka strhnutá (zbývá 4 900)")
	w.funds = 0
	ev = _run_days(b, w, 9, 29, [], {})
	var k := _kinds(ev)
	check(k.count("bank_missed") == 2 and k.has("bank_default"), "2× zmeškaná splátka, třetí → vymáhání", str(k))
	check(b.loan("A", "bank").is_empty() and not b.bill_of("collection").is_empty() and int(b.bill_of("collection")["amount"]) == 4900 + 3 * Bills.BANK_LATE_FEE,
		"dluh přešel na domácnost jako vymáhání (vč. poplatků)", str(b.bill_of("collection")))
	check(b.command_block("A", "loan_bank", T(30), {"has_job": true, "age": 30}) == "bad_credit", "po vymáhání banka dlouho nepůjčí")
	check(b.command_block("A", "loan_bank", T(30 + Bills.BAD_CREDIT_DAYS), {"has_job": true, "age": 30}) == "", "po %d dnech zase ano" % Bills.BAD_CREDIT_DAYS)
	ev = _run_days(b, w, 30, 40, [], {})
	check(_kinds(ev).has("seize"), "nezaplacené vymáhání → exekutor")
	var b2 = Bills.new()
	var w2 := Wallet.new(0)
	b2.take_loan("B", "bank", w2, T(1))
	w2.funds = 100000
	var rp: Dictionary = b2.repay("B", w2, T(2))
	check(bool(rp["ok"]) and (rp["closed"] as Array).has("bank") and b2.loans.is_empty(), "předčasné splacení uzavře půjčku")
	check(b2.command_block("B", "repay_loans", T(2), {"funds": 100}) == "no_debt", "bez půjček není co splácet")


# ------------------------------------------------------------------ lichvář
func _units_shark() -> void:
	section("Lichvář: tajná půjčka, telefony, návštěva, úrok se stropem")
	var b = Bills.new()
	var w := Wallet.new(0)
	b.advance(T(1), w, ["A"], {})
	b.first_day = Bills.DAY_MAX   # izolovaně: bez nájmu a energie (jinak by autoplatba nájmu měla přednost)
	check(b.command_block("A", "loan_shark", T(1), {"has_job": false, "age": 30}) == "", "lichvář půjčí komukoli dospělému")
	b.take_loan("A", "shark", w, T(1))
	var l: Dictionary = b.loan("A", "shark")
	check(w.funds == Bills.SHARK_PRINCIPAL and b.has_secret("A") and int(l["owed"]) == 2000, "2 000 kr, doma o tom nikdo neví")
	check(w.log.size() == 1 and String(w.log[0][0]) == "cash_in", "v knize rozpočtu jen neutrální „hotovost“ (ne lichvář)", str(w.log))
	check(b.command_block("A", "confess_debt", T(1), {}) == "" and b.command_block("B", "confess_debt", T(1), {}) == "no_secret",
		"přiznat může jen ten, kdo tají")
	w.funds = 0
	var ev := _run_days(b, w, 2, 8, [], {})
	check(_kinds(ev) == ["shark_call"] and int(l["stage"]) == 1 and int(l["owed"]) == 2400, "nezaplaceno → výhrůžný telefon, úrok 20 %% (2 400)", str(_kinds(ev)))
	w.funds = 300
	ev = _run_days(b, w, 9, 15, [], {})
	var visit: Dictionary = ev[0] if not ev.is_empty() else {}
	check(String(visit.get("kind", "")) == "shark_visit" and bool(visit["revealed"]) and int(visit["amount"]) == 300 and w.funds == 0,
		"druhý týden návštěva doma: vezme, co najde (300 kr), dluh praskne", str(visit))
	check(not b.has_secret("A") and int(b.stats["revealed"]) == 1, "tajemství je pryč")
	ev = _run_days(b, w, 16, 22, [], {})
	check(not ev.is_empty() and bool(ev[0].get("seize", false)) and not bool(ev[0]["revealed"]), "třetí týden: bere si věci (zabavení)")
	b.shark_seized("A", 500)
	var o1 := int(l["owed"])
	for i in 30:
		_run_days(b, w, 23 + i * 7, 29 + i * 7, [], {})
	check(int(l["owed"]) <= Bills.SHARK_PRINCIPAL * Bills.SHARK_CAP_MULT and int(l["owed"]) >= o1, "úrok má strop %d× jistiny (%d kr)" % [Bills.SHARK_CAP_MULT, int(l["owed"])])
	var day := 23 + 30 * 7
	l["week_paid"] = Bills.shark_demand(int(l["owed"]))
	l["next_due"] = day
	var st0 := int(l["stage"])
	b.advance(T(day), w, [], {})
	check(int(l["stage"]) == st0 - 1, "zaplacený týdenní požadavek → lichvář o stupeň polevil")
	var w2 := Wallet.new(1000000)
	var rp: Dictionary = b.repay("A", w2, T(day))
	check((rp["closed"] as Array).has("shark") and b.loan("A", "shark").is_empty(), "splaceno → konec")
	var b3 = Bills.new()
	var w3 := Wallet.new(0)
	b3.take_loan("C", "shark", w3, T(1))
	check(b3.confess("C") and not b3.has_secret("C") and not b3.confess("C"), "přiznání: jednou, pak už není co")
	check(Bills.shark_demand(10000) == 2500 and Bills.shark_demand(100) == 100 and Bills.shark_demand(800) == 300, "týdenní požadavek: 25 %, min 300, max dluh")


# ------------------------------------------------------------------ podpora
func _units_benefits() -> void:
	section("Podpora z úřadu práce")
	var b = Bills.new()
	var w := Wallet.new(0)
	b.advance(T(1), w, [], {})
	b.first_day = Bills.DAY_MAX
	check(not bool(b.apply_benefits("A", true, T(1))["ok"]) and b.command_block("A", "apply_benefits", T(1), {"has_job": true, "age": 30}) == "has_job",
		"se zaměstnáním ne")
	check(bool(b.apply_benefits("A", false, T(1))["ok"]) and b.benefit_active("A", 1), "bez práce ano")
	check(b.command_block("A", "apply_benefits", T(2), {"has_job": false, "age": 30}) == "already", "podruhé ne")
	var ev := _run_days(b, w, 2, 50, [], {"A": false})
	check(_kinds(ev).count("benefit_paid") == Bills.BENEFIT_WEEKS and w.funds == Bills.BENEFIT_WEEKS * Bills.BENEFIT_WEEKLY,
		"%d týdnů po %d kr" % [Bills.BENEFIT_WEEKS, Bills.BENEFIT_WEEKLY], str(w.funds))
	check(_kinds(ev).count("benefit_end") == 1 and not b.benefit_active("A", 50), "pak konec")
	check(b.command_block("A", "apply_benefits", T(50), {"has_job": false, "age": 30}) == "not_now", "nová žádost až po odstupu")
	var b2 = Bills.new()
	var w2 := Wallet.new(0)
	b2.advance(T(1), w2, [], {})
	b2.first_day = Bills.DAY_MAX
	b2.apply_benefits("B", false, T(1))
	var ev2 := _run_days(b2, w2, 2, 20, [], {"B": true})
	check(_kinds(ev2).has("benefit_end") and w2.funds == 0, "našel práci → podpora končí (bez výplaty)")


# ------------------------------------------------------------------ čas, tlak, AI
func _units_time_ai() -> void:
	section("Rewind a dohánění skoku")
	var b = Bills.new()
	var w := Wallet.new(100000)
	b.advance(T(10), w, ["A"], {})
	b.advance(T(11), w, ["A"], {})
	var f := w.funds
	check(b.advance(T(5), w, ["A"], {}).is_empty() and w.funds == f and b.last_day == 11, "rewind: nic se neopakuje ani nevrací")
	b.advance(T(200), w, ["A"], {})
	check(int(b.stats["groceries_paid"]) == (1 + Bills.MAX_CATCHUP) * 85, "skok o 189 dní: dožene se nejvýš %d dní" % Bills.MAX_CATCHUP,
		str(b.stats["groceries_paid"]))

	section("Tlak: domácnost vs. osobní")
	var b2 = Bills.new()
	var w2 := Wallet.new(0)
	b2.advance(T(1), w2, ["A", "B"], {})
	b2.take_loan("A", "shark", w2, T(1))
	check(b2.personal_strain("A", 1) > b2.personal_strain("B", 1), "lichvář tlačí jen dlužníka")
	b2.add_bill("rent", 3200, 1, 1)
	check(b2.household_strain(10) > 0.3 and b2.personal_strain("B", 10) == b2.household_strain(10), "dluh po splatnosti tlačí celou domácnost")
	var ln := "\n".join(b2.private_lines("A", T(10)))
	var lb := "\n".join(b2.private_lines("B", T(10)))
	check(ln.find("Lichvář") >= 0 and ln.find("doma o tom nikdo neví") >= 0 and lb.find("Lichvář") < 0 and lb.find("po splatnosti") >= 0,
		"soukromí: lichváře vidí jen dlužník, účty domácnosti všichni")

	section("AI rozhodnutí (nejvýš jednou denně, lichvář zřídka)")
	var b3 = Bills.new()
	var w3 := Wallet.new(0)
	b3.advance(T(1), w3, ["A"], {})
	b3.add_bill("energy", 1000, 1, 1)
	b3.power_off = true
	var inp := {"has_job": true, "funds": 0, "honesty": 0.8, "impulsive": 0.0, "barrier": 0.0, "roll": 0.3, "roll2": 0.9}
	check(b3.ai_choice("A", inp, T(20)) == "loan_bank", "krize + práce → banka")
	check(b3.ai_choice("A", inp, T(20, 15)) == "", "týž den už nic")
	var inp2 := inp.duplicate()
	inp2["has_job"] = false
	inp2["roll"] = 0.9
	var b4 = Bills.new()
	b4.add_bill("energy", 1000, 1, 1)
	b4.power_off = true
	check(b4.ai_choice("A", inp2, T(20)) == "", "poctivá, rozvážná postava bez práce k lichváři nejde (roll2 0,9)")
	inp2["impulsive"] = 1.0
	inp2["honesty"] = 0.1
	inp2["roll2"] = 0.3
	check(b4.ai_choice("A", inp2, T(21)) == "loan_shark", "impulzivní a v krizi → lichvář")
	b4.take_loan("A", "shark", Wallet.new(0), T(21))
	var inp3 := inp.duplicate()
	inp3["roll"] = 0.05
	check(b4.ai_choice("A", inp3, T(22)) == "confess_debt", "poctivá postava s tajným dluhem se občas přizná")
	var inp4 := {"has_job": false, "funds": 0, "honesty": 0.5, "roll": 0.3, "roll2": 1.0, "barrier": 0.0}
	var b5 = Bills.new()
	b5.add_bill("rent", 3200, 1, 1)
	check(b5.ai_choice("B", inp4, T(9)) == "apply_benefits", "bez práce a s dluhy → úřad práce")
	inp4["barrier"] = 0.95
	var b6 = Bills.new()
	b6.add_bill("rent", 3200, 1, 1)
	check(b6.ai_choice("B", inp4, T(9)) != "apply_benefits", "těžká deprese papírování brzdí (bariéra)")
	var b7 = Bills.new()
	b7.take_loan("C", "bank", Wallet.new(0), T(1))
	check(b7.ai_choice("C", {"has_job": true, "funds": 100000, "roll": 0.9, "roll2": 0.9}, T(3)) == "repay_loans", "s rezervou AI splácí")


# ------------------------------------------------------------------ ukládání
func _units_save() -> void:
	section("Snapshot: round-trip, JSON, striktní kontrola, fuzz")
	var b = Bills.new()
	var w := Wallet.new(0)
	b.advance(T(1), w, ["A", "B"], {})
	_run_days(b, w, 2, 30, ["A", "B"])
	b.take_loan("A", "shark", w, T(30))
	b.take_loan("B", "bank", w, T(30))
	b.apply_benefits("A", false, T(30))
	b.bad_credit["Z"] = 99
	b.ai_choice("A", {"roll": 0.99, "roll2": 0.99}, T(30))
	b.note_usage("tv", 33.3)
	var d: Dictionary = b.to_dict()
	check(Bills.validate_snapshot(d), "vlastní snímek projde")
	var js = JSON.parse_string(JSON.stringify(d))
	check(Bills.validate_snapshot(js), "projde i po JSON (čísla jako float)")
	var c = Bills.new()
	c.from_dict(js)
	check(c.load_note == "" and JSON.stringify(c.to_dict()) == JSON.stringify(d), "round-trip přes JSON beze ztráty")
	var bad: Array = []
	var v: Dictionary
	v = d.duplicate(true); v["x"] = 1; bad.append(["extra klíč", v])
	v = d.duplicate(true); v.erase("loans"); bad.append(["chybí klíč", v])
	v = d.duplicate(true); v["version"] = 0; bad.append(["verze 0", v])
	v = d.duplicate(true); v["power_off"] = 1; bad.append(["bool jako int", v])
	v = d.duplicate(true); v["usage"] = NAN; bad.append(["NaN spotřeba", v])
	v = d.duplicate(true); v["usage"] = -1.0; bad.append(["záporná spotřeba", v])
	v = d.duplicate(true); v["residents"] = 100000; bad.append(["moc obyvatel", v])
	v = d.duplicate(true); v["next_bill"] = 0; bad.append(["next_bill 0", v])
	var bk: String = String(d["bills"].keys()[0])
	v = d.duplicate(true); v["bills"][bk]["amount"] = -5; bad.append(["záporný účet", v])
	v = d.duplicate(true); v["bills"][bk]["kind"] = "casino"; bad.append(["neznámý druh účtu", v])
	v = d.duplicate(true); v["bills"][bk]["id"] = 999999; bad.append(["id účtu nesedí s klíčem", v])
	v = d.duplicate(true); v["bills"]["999"] = (v["bills"][bk] as Dictionary).duplicate(); bad.append(["duplicitní druh účtu / id mimo rozsah", v])
	var lk: String = String(d["loans"].keys()[0])
	v = d.duplicate(true); v["loans"][lk]["stage"] = 4; bad.append(["stupeň lichváře 4", v])
	v = d.duplicate(true); v["loans"][lk]["who"] = "A>B"; bad.append(["jméno s oddělovačem", v])
	v = d.duplicate(true); v["loans"][lk]["kind"] = "mafia"; bad.append(["neznámý druh půjčky", v])
	v = d.duplicate(true); v["loans"][lk]["secret"] = "ano"; bad.append(["secret jako text", v])
	v = d.duplicate(true); v["loans"][lk]["owed"] = 0.5; bad.append(["dluh necelé číslo", v])
	v = d.duplicate(true); v["benefits"]["A"]["until"] = "zítra"; bad.append(["podpora: text místo dne", v])
	v = d.duplicate(true); v["ai_day"]["X".repeat(65)] = 1; bad.append(["moc dlouhé jméno", v])
	v = d.duplicate(true); v["stats"]["paid"] = -1; bad.append(["záporná statistika", v])
	v = d.duplicate(true); v["stats"].erase("paid"); bad.append(["chybí statistika", v])
	var big := {}
	for i in Bills.MAX_PEOPLE + 1:
		big["P%d" % i] = 1
	v = d.duplicate(true); v["bad_credit"] = big; bad.append(["moc záznamů", v])
	var all_bad := true
	var which := ""
	for pair in bad:
		if Bills.validate_snapshot(pair[1]):
			all_bad = false
			which += String(pair[0]) + "; "
	check(all_bad, "%d vadných variant odmítnuto" % bad.size(), which)
	var e = Bills.new()
	e.from_dict(bad[2][1])
	check(e.load_note == "invalid" and e.loans.is_empty() and e.last_day == Bills.DAY_MIN, "vadný snímek se celý zahodí (čistý start)")
	v = d.duplicate(true); v["version"] = 99
	e.from_dict(v)
	check(e.load_note == "future_version" and e.bills.is_empty(), "budoucí verze se zahodí")
	e.from_dict({})
	check(e.load_note == "" and e.last_day == Bills.DAY_MIN, "prázdná sekce = čistý start")
	e.from_dict("nesmysl")
	check(e.load_note == "type", "jiný typ se zahodí")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var keys: Array = d.keys()
	var junk: Array = [null, -1, 1.5, "x", [], {}, true, INF, NAN, 1e20, "A>B"]
	var fuzz_ok := true
	for i in 300:
		var m: Dictionary = d.duplicate(true)
		var k = keys[rng.randi() % keys.size()]
		if typeof(m[k]) == TYPE_DICTIONARY and not (m[k] as Dictionary).is_empty() and rng.randf() < 0.6:
			var sub: Dictionary = m[k]
			var sk = sub.keys()[rng.randi() % sub.size()]
			if typeof(sub[sk]) == TYPE_DICTIONARY and not (sub[sk] as Dictionary).is_empty():
				var inner: Dictionary = sub[sk]
				inner[inner.keys()[rng.randi() % inner.size()]] = junk[rng.randi() % junk.size()]
			else:
				sub[sk] = junk[rng.randi() % junk.size()]
		else:
			m[k] = junk[rng.randi() % junk.size()]
		var f2 = Bills.new()
		f2.from_dict(m)
		if f2.load_note == "":
			if not Bills.validate_snapshot(f2.to_dict()):
				fuzz_ok = false
		elif not (f2.bills.is_empty() and f2.loans.is_empty()):
			fuzz_ok = false
	check(fuzz_ok, "fuzz 300 mutací: buď platný stav, nebo čistý start (bez pádu)")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)   # úterý 9:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "BillsWorld%d" % seed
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


func _spot(lot, id: String) -> Vector2i:
	for zi in range(0, 40):
		for xi in range(0, 40):
			var c: Vector2i = lot.cell_of_world(Vector2(6.5 + xi * 0.12, 6.0 + zi * 0.12))
			if lot.check(id, c.x, c.y, 0) == "":
				return c
	return Vector2i(-1, -1)


## Nechá postavu dokončit peněžní akci (posun herního času po minutách).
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
	section("Scéna: domácnost s účty")
	var w := _world(41, "user://test-bills-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	var eliska = _find(w, "Eliška")
	check(jana != null and petr != null and eliska != null, "Jana, Petr, Eliška")
	if jana == null or petr == null or eliska == null:
		return
	var b = w.dynamics.bills
	check(b != null and b.get_script() == Bills and w.bills_enabled, "HouseholdDynamics.bills, účty zapnuté")
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	check(b.last_day == 2, "ukotveno dnem startu")
	w.bills_ai = false
	w.careers_enabled = false   # nikdo neodchází do práce – testy řídí příkazy (zaměstnání v Career zůstává)
	# AI dnes o penězích nerozhoduje (testy řídí příkazy), kariéry neposílají nikoho pryč.
	for s in [jana, petr, eliska]:
		b.ai_day[String(s.sim_name)] = 2
		var c = w.dynamics.career
		if c.jobs.has(s.sim_name):
			c.jobs[s.sim_name]["ai_day"] = 2
			c.jobs[s.sim_name]["ai_pick"] = ""
			c.jobs[s.sim_name]["hired_day"] = 1
	w.dynamics.career.quit(String(eliska.sim_name))
	check(not w.dynamics.career.has_job(String(eliska.sim_name)), "Eliška bez práce (pro test podpory)")

	section("Server odmítne nesmysly")
	check(w.net.handle_command(0, String(eliska.name), "loan_bank", "") == Bills.block_text("no_job"), "Eliška bez práce → banka ne")
	check(w.net.handle_command(0, String(jana.name), "confess_debt", "") == Bills.block_text("no_secret"), "Jana nemá co přiznávat")
	check(w.net.handle_command(0, String(petr.name), "repay_loans", "") == Bills.block_text("no_debt"), "Petr nemá půjčky")
	check(w.net.handle_command(0, String(petr.name), "pay_bills", "") == Bills.block_text("nothing_due"), "žádné účty")
	var rpb: String = w.net.handle_command(0, String(petr.name), "apply_benefits", "")
	check(rpb == Bills.block_text("has_job"), "Petr má práci → podpora ne", rpb)

	section("Akce hráče: lichvář (tajně) a úřad práce")
	var f0 := int(w.lot.funds)
	check(w.net.handle_command(0, String(jana.name), "loan_shark", "") == "", "Jana si jde půjčit k lichváři")
	check(_finish_action(jana, "loan_shark"), "akce doběhla")
	var sl: Dictionary = b.loan(String(jana.sim_name), "shark")
	check(not sl.is_empty() and bool(sl["secret"]) and int(w.lot.funds) >= f0 + Bills.SHARK_PRINCIPAL - 400,
		"půjčka v rozpočtu, tajná (%d → %d kr)" % [f0, int(w.lot.funds)])
	var jl := "\n".join(w.relationship_lines(jana))
	var pl := "\n".join(w.relationship_lines(petr))
	check(jl.find("Lichvář") >= 0 and pl.find("Lichvář") < 0 and pl.find("Účty") >= 0, "HUD: lichváře vidí jen Jana, účty i Petr")
	var reb: String = w.net.handle_command(0, String(eliska.name), "apply_benefits", "")
	check(reb == "", "Eliška jde na úřad práce", reb)
	check(_finish_action(eliska, "apply_benefits"), "úřad práce hotový")
	check(b.benefit_active(String(eliska.sim_name), Bills.day_of(clock.total_minutes)) and eliska.mood.has_moodlet("urad_prace"),
		"podpora přiznaná, stigma fronty a formulářů")

	section("Odpojený proud blokuje spotřebiče")
	w.lot.adjust_funds(-int(w.lot.funds), clock.total_minutes, "test", "")
	var today: int = Bills.day_of(clock.total_minutes)
	b.add_bill("energy", 900, today - 12, today - Bills.POWER_CUT_AFTER + 1)
	clock.total_minutes = T(today + 1, 7)
	clock.advance(11.0)
	check(b.power_off and w.bills_power_off(), "proud odpojený (energie %d dní po splatnosti)" % Bills.POWER_CUT_AFTER)
	check(jana.mood.has_moodlet("bez_proudu") and petr.mood.has_moodlet("bez_proudu"), "všichni dospělí naštvaní")
	var reach: Array = jana._reachable_objects(w.get_smart_objects())
	var any_tv := false
	var any_fridge := false
	for o in reach:
		if o != null and String(o.object_tag) in ["tv", "stove", "treadmill"]:
			any_tv = true
		if o != null and String(o.object_tag) == "fridge":
			any_fridge = true
	check(not any_tv and any_fridge, "AI bez proudu TV/sporák/pás nevybírá; lednice zůstává")
	check(w.bills_object_block("tv") == "power" and w.bills_block_text("power").find("proud") >= 0, "důvod blokace pro hráče")
	check(jana.mood.has_moodlet("penize"), "finanční stres (moodlet „peníze“)")

	section("Lichvář u dveří: domácnost se dozví")
	sl["stage"] = 1
	sl["week_paid"] = 0
	var d_now: int = Bills.day_of(clock.total_minutes)
	sl["next_due"] = d_now + 1
	var rel0 := float(petr.relationships.get(String(jana.sim_name), 0.0))
	var rel_e0 := float(eliska.relationships.get(String(jana.sim_name), 0.0))
	for s in [jana, petr, eliska]:
		if s.away:
			s._come_back()
	clock.total_minutes = T(d_now + 1, 7, 30)
	clock.advance(11.0)
	check(not bool(sl["secret"]) and int(sl["stage"]) == 2, "návštěva doma: tajemství prasklo", str(sl))
	check(jana.mood.has_moodlet("dluh_odhalen") and jana.mood.has_moodlet("lichvar_navsteva"), "Jana: stud a strach")
	var petr_knows: bool = petr.mood.has_moodlet("dluh_tajil_" + String(jana.name))
	var eliska_knows: bool = eliska.mood.has_moodlet("dluh_tajil_" + String(jana.name))
	check(petr_knows and eliska_knows, "Petr i Eliška ví, že Jana tajila dluhy")
	check(float(petr.relationships.get(String(jana.sim_name), 0.0)) < rel0 and float(eliska.relationships.get(String(jana.sim_name), 0.0)) < rel_e0,
		"vztah k Janě klesl")

	section("Exekutor odnese věc")
	var sp := _spot(w.lot, "plant_monstera")
	w.lot.adjust_funds(5000, clock.total_minutes, "test", "")
	var rb: Dictionary = w.lot_apply_action("buy", ["plant_monstera", sp.x, sp.y, 0], "Test")
	check(bool(rb.get("ok", false)), "koupená rostlina (věc k zabavení)", str(rb))
	w.lot.adjust_funds(-int(w.lot.funds), clock.total_minutes, "test", "")
	var items0: int = w.lot.items.size()
	var d2: int = Bills.day_of(clock.total_minutes)
	var rent: Dictionary = b.add_bill("rent", 3200, d2 - 40, d2 - Bills.SEIZE_AFTER)
	rent["due"] = d2 - Bills.SEIZE_AFTER
	b.last_seize = Bills.DAY_MIN
	var rent0 := int(rent["amount"])
	clock.total_minutes = T(d2 + 1, 8)
	clock.advance(11.0)
	var rent_now: Dictionary = b.bill_of("rent")
	check(w.lot.items.size() == items0 - 1, "věc zmizela z parcely (%d → %d)" % [items0, w.lot.items.size()])
	check(rent_now.is_empty() or int(rent_now["amount"]) < rent0 + rent0 * Bills.LATE_FEE_PCT / 100, "výnos šel na nájem (zbývá %s)" % str(rent_now.get("amount", 0)))
	check(petr.mood.has_moodlet("zabaveno") and b.evict_notice, "zabaveno, výzva k vystěhování platí")

	section("Hádka o peníze (třenice money)")
	var dyn = w.dynamics
	var fr0 := int(dyn.stats["friction"].get("money", 0))
	dyn.apply_friction(petr, jana, "money", clock.total_minutes)
	check(int(dyn.stats["friction"].get("money", 0)) == fr0 + 1 and String(petr.pending_complaints.get(jana.sim_name, {}).get("topic", "")) == "money",
		"Petr má na Janu stížnost kvůli penězům")
	check(not dyn.can_friction(petr, jana, "money", clock.total_minutes), "další hádka o peníze až po odstupu")

	section("Přiznání a splacení")
	sl["secret"] = true
	w.lot.adjust_funds(20000, clock.total_minutes, "test", "")
	check(w.net.handle_command(0, String(jana.name), "confess_debt", "") == "", "Jana se přizná")
	check(_finish_action(jana, "confess_debt"), "přiznání doběhlo", "%s / %s / away=%s" % [str(jana.current_action.get("id", "")), str(jana.state), str(jana.away)])
	check(not bool(sl["secret"]) and jana.mood.has_moodlet("dluh_priznan"), "už to netají")
	check(w.net.handle_command(0, String(jana.name), "repay_loans", "") == "", "Jana splácí")
	check(_finish_action(jana, "repay_loans"), "splátka doběhla")
	check(b.loan(String(jana.sim_name), "shark").is_empty() and jana.mood.has_moodlet("lichvar_konec"), "lichvář splacený", str(b.loan(String(jana.sim_name), "shark")) + " funds=" + str(w.lot.funds))
	check(w.net.handle_command(0, String(petr.name), "pay_bills", "") == "", "Petr platí účty")
	check(_finish_action(petr, "pay_bills"), "platba doběhla")
	check(not b.power_off, "po zaplacení je proud zpět", str(b.bills) + " funds=" + str(w.lot.funds))

	section("Save / load")
	var bl: Dictionary = b.take_loan(String(petr.sim_name), "bank", w.lot, clock.total_minutes)
	check(bool(bl["ok"]), "Petr si vzal bankovní půjčku")
	var snap: String = JSON.stringify(b.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	b.loans.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	var b2 = w.dynamics.bills
	petr = _find(w, "Petr")
	check(JSON.stringify(b2.to_dict()) == snap, "stav účtů a půjček přežil uložení beze změny")
	check(not b2.loan(String(petr.sim_name), "bank").is_empty(), "půjčka je po načtení zpátky")

	section("Výkon")
	var t0 := Time.get_ticks_usec()
	for i in 200:
		BillsHooks.tick(w)
		b2.set_meta("tick_t", -1.0e12)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 5.0, "krok účtů je levný (%.3f ms)" % per_ms)
	w.queue_free()
	await get_tree().process_frame
