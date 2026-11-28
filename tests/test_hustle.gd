extends "res://tests/test_base.gd"
## Hustle (scripts/sim/hustle.gd) + HustleHooks: šedá ekonomika a drobná kriminalita (K2, 27. 11. 2026).
## Jednotky: katalog a akce, blokace (věk, otevírací doba, denní limit, venku), kšeft (výdělek, pozornost
## policie, chycení, pokuta, rejstřík od druhého přestupku, kontrola úřadu při podpoře, přerušení, rewind),
## šance na chycení (strop, praxe), útlum pozornosti, tajemství / přiznání / slib / relaps, postih v hledání
## práce, AI (jedna kostka denně, jen pod tlakem), HUD bez čísel, účet „pokuta“ a odebrání podpory,
## striktní snapshot + fuzz.
## Scéna se skutečným světem: server odmítá nesmysly, fuška hráčské postavy (odchod z parcely, výdělek do
## rozpočtu), denní limit, chycení s pokutou nad rozpočet (účet), dopis z policie domů, kontrola úřadu,
## odhalení doma večer, přiznání, slib a relaps, AI okno, vypnuté účty = žádné kšefty, HUD jen vlastníkovi,
## save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_hustle.tscn
const Hustle := preload("res://scripts/sim/hustle.gd")
const HustleHooks := preload("res://scripts/sim/hustle_hooks.gd")
const Bills := preload("res://scripts/sim/household_bills.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Career := preload("res://scripts/sim/career.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
var clock: Node
var settings: Node

const CTX := {"age": 30, "on_benefits": false, "away": false}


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
	_units_block()
	_units_gig()
	_units_risk()
	_units_secret()
	_units_career_bills()
	_units_ai_hud()
	_units_save()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_hustle")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog a akce")
	check(Hustle.GIG_IDS.size() == 3 and Hustle.GIGS.size() == 3, "tři kšefty")
	var ok := true
	for k in Hustle.GIG_ACTIONS:
		var a: Dictionary = ActionLibrary.get_action(k)
		ok = ok and not a.is_empty() and bool(a.get("hustle", false)) and bool(a.get("away", false)) \
			and bool(a.get("player_only", false)) and a.get("interruptible", true) == false
	check(ok, "akce kšeftů: hustle + away + player_only + nepřerušitelné")
	for k in Hustle.EXIT_ACTIONS:
		var a2: Dictionary = ActionLibrary.get_action(k)
		check(not a2.is_empty() and bool(a2.get("hustle_exit", false)) and bool(a2.get("player_only", false)), "akce %s" % k)
	var crime_ok := true
	for g in Hustle.GIGS:
		var d: Dictionary = Hustle.GIGS[g]
		crime_ok = crime_ok and int(d["pay"][0]) < int(d["pay"][1]) and int(d["open"]) < int(d["close"])
	check(crime_ok, "rozpětí výdělků a otevíracích dob dávají smysl")
	check(not bool(Hustle.GIGS["cash_job"]["crime"]) and bool(Hustle.GIGS["fence"]["crime"]) and bool(Hustle.GIGS["shoplift"]["crime"]),
		"fuška je přestupek, překupování a krádež trestné")


# ------------------------------------------------------------------ blokace
func _units_block() -> void:
	section("Blokace")
	var h := Hustle.new()
	var n := "Jana Nováková"
	check(h.command_block(n, "hustle_cash_job", T(2, 9), CTX) == "", "fuška v 9:00 jde")
	check(h.command_block(n, "hustle_cash_job", T(2, 6), CTX) == "closed", "v 6:00 zavřeno")
	check(h.command_block(n, "hustle_cash_job", T(2, 15), CTX) == "closed", "v 15:00 už se na fušku nejde")
	check(h.command_block(n, "hustle_fence", T(2, 22), CTX) == "closed", "překupník ve 22:00 ne")
	check(h.command_block(n, "hustle_shoplift", T(2, 9), {"age": 17}) == "minor", "nezletilý ne")
	check(h.command_block(n, "hustle_shoplift", T(2, 9), {"age": 30, "away": true}) == "away", "kdo je pryč, nevyrazí")
	check(h.command_block(n, "hack", T(2, 9), CTX) == "unknown", "neznámá akce")
	check(h.command_block("", "hustle_shoplift", T(2, 9), CTX) == "unknown", "prázdné jméno")
	check(h.command_block("A>B", "hustle_shoplift", T(2, 9), CTX) == "unknown", "jméno s oddělovačem")
	check(h.command_block(n, "confess_hustle", T(2, 9), CTX) == "no_secret", "nemá co přiznat")
	check(h.command_block(n, "go_straight", T(2, 9), CTX) == "nothing_to_quit", "není s čím končit")
	check(bool(h.begin_gig(n, "hustle_cash_job", T(2, 9), CTX)["ok"]), "začátek fušky")
	check(h.command_block(n, "hustle_shoplift", T(2, 12), CTX) == "daily_limit", "druhý kšeft téhož dne ne")
	check(h.command_block(n, "hustle_shoplift", T(3, 12), CTX) == "", "druhý den zase jde")
	check(h.command_block(n, "hustle_shoplift", T(1, 12), CTX) == "daily_limit", "rewind: den před posledním kšeftem nic nového")
	check(not bool(h.begin_gig(n, "confess_hustle", T(3, 12), CTX)["ok"]), "begin_gig jen pro kšefty")


# ------------------------------------------------------------------ kšeft
func _units_gig() -> void:
	section("Kšeft: fuška, kontrola úřadu, přerušení")
	var h := Hustle.new()
	var n := "Petr Novák"
	h.begin_gig(n, "hustle_cash_job", T(2, 9), CTX)
	var ev: Dictionary = h.resolve(n, "hustle_cash_job", 1.0, T(2, 13), CTX, [0.5, 0.0, 0.9])
	check(int(ev["pay"]) >= 550 and int(ev["pay"]) <= 950 and not bool(ev["caught"]) and not bool(ev["fraud"]),
		"fuška vydělá %d kr, bez chycení" % int(ev["pay"]))
	check(not bool(ev["hidden"]) and h.hidden_of(n) == 0, "fuška není tajný příjem")
	check(is_equal_approx(h.heat_of(n), 0.02), "pozornost +0,02")
	check(h.resolve(n, "hustle_cash_job", 1.0, T(3, 13), CTX, [0.5, 0.5, 0.5]).is_empty(), "bez začátku dnes se nic nepočítá")
	h.begin_gig(n, "hustle_cash_job", T(3, 9), CTX)
	var ev2: Dictionary = h.resolve(n, "hustle_cash_job", 1.0, T(3, 13), {"on_benefits": true}, [0.5, 0.5, 0.05])
	check(bool(ev2["fraud"]) and int(ev2["fine"]) == Hustle.FRAUD_FINE, "na podpoře: kontrola z úřadu, pokuta")
	h.begin_gig(n, "hustle_cash_job", T(4, 9), CTX)
	var ev3: Dictionary = h.resolve(n, "hustle_cash_job", 1.0, T(4, 13), {"on_benefits": false}, [0.5, 0.5, 0.05])
	check(not bool(ev3["fraud"]), "bez podpory žádná kontrola")
	h.begin_gig(n, "hustle_fence", T(5, 11), CTX)
	var g0 := int(h.rec(n)["gigs"])
	var ev4: Dictionary = h.resolve(n, "hustle_fence", 0.3, T(5, 12), CTX, [0.5, 0.0, 0.5])
	check(bool(ev4["aborted"]) and int(ev4["pay"]) == 0 and int(h.rec(n)["gigs"]) == g0, "předčasný návrat: nic, ani riziko")

	section("Kšeft: překupování a krádež, chycení, rejstřík")
	var h2 := Hustle.new()
	var m := "Jana Nováková"
	h2.begin_gig(m, "hustle_fence", T(2, 11), CTX)
	var f1: Dictionary = h2.resolve(m, "hustle_fence", 1.0, T(2, 13), CTX, [1.0, 0.99, 0.5])
	check(not bool(f1["caught"]) and int(f1["pay"]) > 0 and bool(f1["hidden"]) and h2.hidden_of(m) == int(f1["pay"]),
		"úspěšné překupování: %d kr do tajného příjmu" % int(f1["pay"]))
	check(int(f1["pay"]) <= 1700 and int(f1["pay"]) >= int(round(1700.0 * (1.0 - Hustle.FENCE_HEAT_PAY))), "pozornost policie snižuje výdělek překupníka")
	h2.begin_gig(m, "hustle_shoplift", T(3, 11), CTX)
	var s1: Dictionary = h2.resolve(m, "hustle_shoplift", 1.0, T(3, 12), CTX, [0.5, 0.0, 0.5])
	check(bool(s1["caught"]) and int(s1["pay"]) == 0 and int(s1["fine"]) == Hustle.FINES["shoplift"], "chycena při krádeži: bez lupu, pokuta")
	check(not bool(s1["record_added"]) and h2.record_of(m) == 0, "první krádež: jen pokuta, bez záznamu")
	h2.begin_gig(m, "hustle_shoplift", T(10, 11), CTX)
	var s2: Dictionary = h2.resolve(m, "hustle_shoplift", 1.0, T(10, 12), CTX, [0.5, 0.0, 0.5])
	check(bool(s2["caught"]) and bool(s2["record_added"]) and bool(s2["first_record"]) and h2.record_of(m) == 1, "druhá do 30 dní: záznam v rejstříku")
	h2.begin_gig(m, "hustle_shoplift", T(60, 11), CTX)
	var s3: Dictionary = h2.resolve(m, "hustle_shoplift", 1.0, T(60, 12), CTX, [0.5, 0.0, 0.5])
	check(bool(s3["caught"]) and not bool(s3["record_added"]), "po 50 dnech zase jen pokuta")
	h2.begin_gig(m, "hustle_fence", T(61, 11), CTX)
	var f2: Dictionary = h2.resolve(m, "hustle_fence", 1.0, T(61, 12), CTX, [0.5, 0.0, 0.5])
	check(bool(f2["caught"]) and bool(f2["record_added"]) and not bool(f2["first_record"]) and h2.record_of(m) == 2,
		"překupník chycen: vždy záznam, pokuta %d" % int(f2["fine"]))
	check(int(h2.stats["caught"]) == 4 and int(h2.stats["records"]) == 2, "statistiky chycení a záznamů")


# ------------------------------------------------------------------ riziko
func _units_risk() -> void:
	section("Riziko: šance na chycení, praxe, útlum pozornosti")
	var h := Hustle.new()
	var n := "Petr Novák"
	h.ensure(n)
	check(h.catch_chance(n, "cash_job") == 0.0, "fuška: policie nehrozí")
	var p0: float = h.catch_chance(n, "shoplift")
	h.people[n]["heat"] = 0.5
	var p1: float = h.catch_chance(n, "shoplift")
	h.people[n]["heat"] = 1.0
	var p2: float = h.catch_chance(n, "fence")
	check(p0 > 0.0 and p1 > p0 and p2 <= Hustle.CATCH_MAX, "pozornost zvyšuje riziko (%.2f → %.2f), strop %.2f" % [p0, p1, p2])
	h.people[n]["gigs"] = 1000
	var p3: float = h.catch_chance(n, "fence")
	check(p3 < p2 and p3 >= p2 * (1.0 - Hustle.PRACTICE_MAX) - 0.0001, "praxe pomáhá, ale riziko nezmizí (%.2f)" % p3)
	h.people[n]["heat"] = 0.5
	h.people[n]["heat_day"] = 10
	h.day_tick(14)
	check(is_equal_approx(h.heat_of(n), 0.5 - 4.0 * Hustle.HEAT_DECAY), "za 4 dny pozornost klesla")
	h.day_tick(12)
	check(is_equal_approx(h.heat_of(n), 0.5 - 4.0 * Hustle.HEAT_DECAY), "rewind: útlum se nevrací ani neopakuje")
	h.day_tick(1000)
	check(h.heat_of(n) == 0.0, "po dlouhé době nula")
	h.ensure("Prázdný")
	h.people["Prázdný"]["ai_day"] = 999
	h.day_tick(1001)
	check(not h.people.has("Prázdný") and h.people.has(n), "záznam bez historie se zahodí, skutečná historie zůstává")
	for i in Hustle.MAX_PEOPLE:
		h.ensure("P%d" % i)
	h.day_tick(1002)
	check(h.people.size() == 1 and h.command_block("Nový", "hustle_cash_job", T(1003, 9), CTX) == "", "strop se po úklidu neucpe")
	# Statistika chycení: při vysoké pozornosti chytí častěji (stejné hody).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var caught_lo := 0
	var caught_hi := 0
	for i in 2000:
		var r := rng.randf()
		var hl := Hustle.new()
		hl.ensure("A")
		if r < hl.catch_chance("A", "shoplift"):
			caught_lo += 1
		hl.people["A"]["heat"] = 0.8
		if r < hl.catch_chance("A", "shoplift"):
			caught_hi += 1
	check(caught_hi > caught_lo * 2, "známí zloději chyceni častěji (%d vs %d z 2000)" % [caught_hi, caught_lo])


# ------------------------------------------------------------------ tajemství
func _units_secret() -> void:
	section("Tajemství, přiznání, slib a relaps")
	var h := Hustle.new()
	var n := "Jana Nováková"
	h.ensure(n)
	check(h.reveal_chance(n, 5000) == 0.0, "bez tajného příjmu nic k odhalení")
	h.people[n]["hidden"] = 2500
	var pa: float = h.reveal_chance(n, 5000)
	h.people[n]["hidden"] = 50000
	var pb: float = h.reveal_chance(n, 5000)
	check(pa > Hustle.REVEAL_BASE and pb == Hustle.REVEAL_MAX, "čím víc peněz, tím spíš se provalí (%.2f, strop %.2f)" % [pa, pb])
	check(h.reveal(n) == 50000 and h.hidden_of(n) == 0 and h.reveal(n) == 0, "odhalení vynuluje tajemství")
	h.people[n]["hidden"] = 80
	check(h.command_block(n, "confess_hustle", T(2, 9), CTX) == "no_secret" and h.confess(n) == 0, "drobnost pod 100 kr se nepřiznává")
	h.people[n]["hidden"] = 1200
	check(h.command_block(n, "confess_hustle", T(2, 9), CTX) == "" and h.confess(n) == 1200 and h.hidden_of(n) == 0, "přiznání")
	check(not h.pledge(n, T(2, 9)), "slib bez jediného kšeftu nejde")
	h.people[n]["gigs"] = 3
	check(h.pledge(n, T(2, 9)) and h.straight(n, 2) and h.straight(n, 16) and not h.straight(n, 17), "slib na 14 dní")
	check(h.command_block(n, "go_straight", T(3, 9), CTX) == "already_straight" and not h.pledge(n, T(3, 9)), "druhý slib během prvního ne")
	h.begin_gig(n, "hustle_shoplift", T(5, 11), CTX)
	var ev: Dictionary = h.resolve(n, "hustle_shoplift", 1.0, T(5, 12), CTX, [0.5, 0.99, 0.5])
	check(bool(ev["relapse"]) and not h.straight(n, 5) and int(h.rec(n)["relapses"]) == 1, "kšeft během slibu = relaps, slib padá")
	check(h.pledge(n, T(6, 9)), "cesta ven zůstává otevřená: nový slib jde")


# ------------------------------------------------------------------ kariéra a účty
func _units_career_bills() -> void:
	section("Záznam v rejstříku a hledání práce")
	var h := Hustle.new()
	h.ensure("A")
	check(h.record_penalty("A") == 0.0, "bez záznamu bez postihu")
	h.people["A"]["record"] = 1
	check(is_equal_approx(h.record_penalty("A"), Hustle.RECORD_PENALTY), "jeden záznam")
	h.people["A"]["record"] = 9
	check(is_equal_approx(h.record_penalty("A"), Hustle.RECORD_PENALTY_MAX), "strop postihu")
	var c1 := Career.new()
	var c2 := Career.new()
	for c in [c1, c2]:
		c.ensure("Petr Novák", [], 30, T(2, 9))
	var r1: Dictionary = c1.job_search("Petr Novák", 0.2, 0.0, "office", T(2, 10))
	var r2: Dictionary = c2.job_search("Petr Novák", 0.2, 0.0, "office", T(2, 10), 0.2)
	check(bool(r1["hired"]) and not bool(r2["hired"]), "stejný hod: bez záznamu přijat, se záznamem ne (p %.2f vs %.2f)" % [float(r1["p"]), float(r2["p"])])
	var c3 := Career.new()
	c3.ensure("X", [], 30, T(2, 9))
	var r3: Dictionary = c3.job_search("X", 0.99, 0.0, "office", T(2, 10), 99.0)
	check(float(r3["p"]) >= 0.05, "postih ořezaný, šance nikdy pod minimum")

	section("Účet „pokuta“ a odebrání podpory")
	var b := Bills.new()
	var fb: Dictionary = b.add_bill("fine", 2000, 5, 19)
	check(not fb.is_empty() and String(fb["kind"]) == "fine" and Bills.KIND_LABEL.has("fine"), "pokuta jako účet")
	check(Bills.validate_snapshot(b.to_dict()), "snapshot účtů s pokutou je platný")
	var ap: Dictionary = b.apply_benefits("Petr Novák", false, T(5, 9))
	check(bool(ap["ok"]) and b.benefit_active("Petr Novák", 5), "podpora přiznána")
	check(b.revoke_benefits("Petr Novák", 6) and not b.benefit_active("Petr Novák", 6), "úřad podporu odebral")
	check(not bool(b.apply_benefits("Petr Novák", false, T(30, 9))["ok"]), "nová žádost hned nejde (odstup)")
	check(not b.revoke_benefits("Petr Novák", 7), "neaktivní podporu nelze odebrat znovu")
	check(Bills.validate_snapshot(b.to_dict()), "snapshot po odebrání platný")
	var events: Array = []
	b.last_seize = -1000
	b._escalate(5 + 14 + Bills.SEIZE_AFTER, events)
	var seize := false
	for e in events:
		if String(e["kind"]) == "seize" and String(e["reason"]) == "fine":
			seize = true
	check(seize, "nezaplacená pokuta → exekutor")


# ------------------------------------------------------------------ AI a HUD
func _units_ai_hud() -> void:
	section("AI: jen pod tlakem, jedna kostka denně")
	var h := Hustle.new()
	var calm := {"honesty": 0.2, "impulsive": 0.8, "strain": 0.0, "short": false, "unemployed": true, "roll": 0.0, "roll2": 0.0}
	check(h.ai_choice("A", calm, T(2, 11), CTX) == "", "bez finančního tlaku AI nekšeftuje")
	check(not h.ai_pending("A", T(2, 12)), "dnes už se AI neptá (kostka padla)")
	check(h.ai_pending("A", T(3, 11)), "zítra znovu")
	var dirty := {"honesty": 0.1, "impulsive": 0.6, "strain": 1.0, "short": true, "unemployed": true, "roll": 0.0, "roll2": 0.0}
	var pick: String = h.ai_choice("B", dirty, T(2, 11), CTX)
	check(pick == "hustle_shoplift", "nepoctivý v nouzi: krádež (%s)" % pick)
	var honest := {"honesty": 0.95, "impulsive": 0.0, "strain": 1.0, "short": true, "unemployed": true, "roll": 0.1, "roll2": 0.0}
	check(h.ai_choice("C", honest, T(2, 11), CTX) == "hustle_cash_job", "poctivý v nouzi bez práce: jen fuška")
	var honest_shift := honest.duplicate()
	honest_shift["employed_today"] = true
	honest_shift["unemployed"] = false
	check(h.ai_choice("D", honest_shift, T(2, 11), CTX) == "", "poctivý se směnou dnes nekšeftuje")
	check(h.ai_choice("E", dirty, T(2, 11), {"age": 17}) == "", "nezletilý nikdy")
	check(h.ai_choice("F", dirty, T(2, 22), CTX) == "", "mimo otevírací dobu nic")
	h.ensure("G")
	h.people["G"]["hidden"] = 3000
	var conf := {"honesty": 0.8, "impulsive": 0.0, "strain": 0.0, "short": false, "roll": 0.1, "roll2": 0.5}
	check(h.ai_choice("G", conf, T(2, 11), CTX) == "confess_hustle", "poctivý s tajemstvím se přizná")
	h.ensure("H")
	h.people["H"]["gigs"] = 5
	h.people["H"]["caught"] = 1
	check(h.ai_choice("H", conf, T(2, 11), CTX) == "go_straight", "po chycení se rozhodne skončit")
	# Rozložení: nepoctiví v nouzi kšeftují častěji než poctiví, ale ne každý den.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var crimes_lo := 0
	var crimes_hi := 0
	var days_lo := 0
	for d in 300:
		var hh := Hustle.new()
		var i_lo := {"honesty": 0.15, "impulsive": 0.5, "strain": 0.7, "short": true, "unemployed": false, "roll": rng.randf(), "roll2": rng.randf()}
		var p_lo: String = hh.ai_choice("L", i_lo, T(2, 11), CTX)
		var i_hi := i_lo.duplicate()
		i_hi["honesty"] = 0.85
		var p_hi: String = hh.ai_choice("M", i_hi, T(2, 11), CTX)
		if p_lo in ["hustle_shoplift", "hustle_fence"]:
			crimes_lo += 1
		if p_hi in ["hustle_shoplift", "hustle_fence"]:
			crimes_hi += 1
		if p_lo != "":
			days_lo += 1
	check(crimes_hi == 0 and crimes_lo > 30 and days_lo < 270, "poctiví nekradou, nepoctiví občas (%d/300 dní, kšeft %d)" % [crimes_lo, days_lo])

	section("HUD bez čísel")
	var hu := Hustle.new()
	hu.ensure("A")
	check(hu.private_lines("A", T(2, 9)).is_empty(), "čistý záznam: nic")
	hu.people["A"]["heat"] = 0.7
	hu.people["A"]["record"] = 1
	hu.people["A"]["hidden"] = 1500
	hu.people["A"]["straight_until"] = 10
	var lines := hu.private_lines("A", T(2, 9))
	var digits := false
	for l in lines:
		for ch in l:
			if ch >= "0" and ch <= "9":
				digits = true
	check(lines.size() == 4 and not digits, "policie, rejstřík, tajemství, slib – bez čísel (%d)" % lines.size())


# ------------------------------------------------------------------ save
func _units_save() -> void:
	section("Snapshot: striktní validace, migrace, fuzz")
	var h := Hustle.new()
	h.begin_gig("Jana Nováková", "hustle_fence", T(2, 11), CTX)
	h.resolve("Jana Nováková", "hustle_fence", 1.0, T(2, 12), CTX, [0.5, 0.0, 0.5])
	h.ensure("Petr Novák")
	h.people["Petr Novák"]["hidden"] = 900
	var d: Dictionary = h.to_dict()
	check(Hustle.validate_snapshot(d), "vlastní snapshot je platný")
	var js = JSON.parse_string(JSON.stringify(d))
	check(Hustle.validate_snapshot(js), "platný i po JSON (int → float)")
	var h2 := Hustle.new()
	h2.from_dict(js)
	check(h2.load_note == "" and not h2.people.is_empty(), "načteno bez poznámky")
	check(Hustle.validate_snapshot(h2.to_dict()) and h2.record_of("Jana Nováková") == 1 and h2.hidden_of("Petr Novák") == 900, "obsah přežil")
	var bad: Array = []
	var x: Dictionary
	x = d.duplicate(true); x["extra"] = 1; bad.append(x)
	x = d.duplicate(true); x["version"] = 2; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["heat"] = 2.0; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["heat"] = NAN; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["hidden"] = -5; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["record"] = 100; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["offenses"] = [1, 2, 3, 4, 5, 6, 7, 8, 9]; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["offenses"] = ["x"]; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["ai_pick"] = "rob_bank"; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["gigs"] = 1.5; bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"].erase("caught"); bad.append(x)
	x = d.duplicate(true); x["people"]["Jana Nováková"]["x"] = 0; bad.append(x)
	x = d.duplicate(true); x["people"]["A>B"] = Hustle.blank(); bad.append(x)
	x = d.duplicate(true); x["people"][""] = Hustle.blank(); bad.append(x)
	x = d.duplicate(true); x["stats"]["gigs"] = -1; bad.append(x)
	x = d.duplicate(true); x["stats"]["hack"] = 1; bad.append(x)
	x = d.duplicate(true); x["people"] = []; bad.append(x)
	var all_bad := true
	for i in bad.size():
		if Hustle.validate_snapshot(bad[i]):
			all_bad = false
			print("  nečekaně platná varianta ", i)
	check(all_bad, "%d vadných variant odmítnuto" % bad.size())
	var hf := Hustle.new()
	hf.from_dict({"version": 99, "people": {"A": Hustle.blank()}, "stats": {}})
	check(hf.load_note == "future_version" and hf.people.is_empty(), "budoucí verze se zahodí")
	hf.from_dict({"people": {}})
	check(hf.load_note == "legacy_unversioned", "bez verze se zahodí")
	hf.from_dict({})
	check(hf.load_note == "" and hf.people.is_empty(), "starý save bez sekce: nikdo nekšeftoval")
	# Fuzz: tolerantní načtení libovolného smetí vždy dá platný stav.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var vals: Array = [null, -1, 0, 1, 1.5, 1e30, -1e30, NAN, INF, "x", "", [], {}, [1, "a"], {"a": 1}, true, 99, 1000000000]
	var fuzz_ok := true
	for i in 300:
		var y: Dictionary = d.duplicate(true)
		var p: Dictionary = y["people"]["Jana Nováková"]
		for k in 3:
			var key: String = Hustle.REC_KEYS[rng.randi() % Hustle.REC_KEYS.size()]
			p[key] = vals[rng.randi() % vals.size()]
		if rng.randf() < 0.2:
			y["stats"] = vals[rng.randi() % vals.size()]
		if rng.randf() < 0.1:
			y["people"]["Q" + str(i)] = vals[rng.randi() % vals.size()]
		var hz := Hustle.new()
		hz.from_dict(y)
		if not Hustle.validate_snapshot(hz.to_dict()):
			fuzz_ok = false
	check(fuzz_ok, "fuzz 300: from_dict vždy vrátí platný stav")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)   # úterý 9:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "HustleWorld%d" % seed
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


func _finish_action(s, id: String, max_minutes := 300) -> bool:
	var started := false
	for i in max_minutes:
		clock.advance(1.0)
		var cur := String(s.current_action.get("id", ""))
		if cur == id:
			started = true
		elif started:
			return true
	return started and String(s.current_action.get("id", "")) != id


func _ev(gig: String, caught: bool, fine: int, record: bool, fraud: bool = false) -> Dictionary:
	return {"kind": "gig", "name": "", "gig": gig, "pay": 0 if caught else 500, "caught": caught, "fine": fine,
		"record_added": record, "fraud": fraud, "relapse": false, "hidden": not caught and gig != "cash_job",
		"crime": gig != "cash_job", "aborted": false, "first_record": record, "heat": 0.3}


func _scene() -> void:
	section("Scéna: domácnost s rozpočtem")
	var w := _world(61, "user://test-hustle-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr")
	if jana == null or petr == null:
		return
	var h = w.dynamics.hustle
	var b = w.dynamics.bills
	check(h != null and h.get_script() == Hustle and w.hustle_active(), "HouseholdDynamics.hustle, zapnuto s účty")
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	w.bills_ai = false
	w.gambling_ai = false
	w.hustle_ai = false
	w.careers_enabled = false
	for s in w.sims:
		b.ai_day[String(s.sim_name)] = 2
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")
	var jn := String(jana.sim_name)

	section("Server odmítá nesmysly")
	check(w.net.handle_command(0, String(jana.name), "confess_hustle", "") == jana.gendered(Hustle.block_text("no_secret")), "nemá co přiznat")
	check(w.net.handle_command(0, String(jana.name), "go_straight", "") == jana.gendered(Hustle.block_text("nothing_to_quit")), "není s čím končit")
	check(w.net.handle_command(0, String(jana.name), "hustle_cash_job", "x") != "", "kšeft s cílem odmítnut")
	clock.total_minutes = T(2, 6)
	check(w.net.handle_command(0, String(jana.name), "hustle_cash_job", "") == jana.gendered(Hustle.block_text("closed")), "v 6:00 zavřeno")
	clock.total_minutes = T(2, 9)

	section("Fuška hráčské postavy: odchod z parcely, výdělek do rozpočtu")
	var ledger0: int = w.lot.ledger.size()
	check(w.net.handle_command(0, String(jana.name), "hustle_cash_job", "") == "", "Jana jde na fušku")
	var was_away := false
	var started := false
	var done := false
	for i in 330:
		clock.advance(1.0)
		if String(jana.current_action.get("id", "")) == "hustle_cash_job":
			started = true
			was_away = was_away or bool(jana.away)
		elif started:
			done = true
			break
	check(started and done, "fuška proběhla celá")
	check(was_away and not jana.away and jana.visible, "byla pryč z parcely a vrátila se")
	var earned := 0
	for i in range(ledger0, w.lot.ledger.size()):
		var e: Dictionary = w.lot.ledger[i]
		if String(e["kind"]) == "hustle":
			earned += int(e["amount"])
	check(earned >= 550 and earned <= 950 and earned == int(h.rec(jn)["earned"]), "výdělek %d kr v knize rozpočtu" % earned)
	check(jana.mood.has_moodlet("fuska_hotovo"), "Jana: aspoň něco")
	check(w.net.handle_command(0, String(jana.name), "hustle_shoplift", "") == jana.gendered(Hustle.block_text("daily_limit")), "druhý kšeft dnes ne")

	section("Chycení: pokuta nad rozpočet → účet, dopis z policie domů")
	clock.total_minutes = T(3, 11)
	for s in [jana, petr]:
		if s.away:
			s._come_back()
	w.lot.adjust_funds(1000 - int(w.lot.funds), clock.total_minutes, "test", "")
	h.people[jn]["hidden"] = 700
	var rel0 := float(petr.relationships.get(jn, 0.0))
	var grudge0: float = petr.ledger.grudge(jn)
	# Skutečný kšeft: začátek a vyhodnocení v datech (hod 0 = chycení), dopady přes HustleHooks.
	check(bool(h.begin_gig(jn, "hustle_fence", clock.total_minutes, HustleHooks._ctx(w, jana))["ok"]), "Jana vyrazí překupovat")
	var cev: Dictionary = h.resolve(jn, "hustle_fence", 1.0, clock.total_minutes + 120.0, HustleHooks._ctx(w, jana), [0.5, 0.0, 0.5])
	check(bool(cev["caught"]) and bool(cev["record_added"]) and h.record_of(jn) == 1, "chycena, záznam v datech")
	HustleHooks._apply_gig(w, jana, cev, clock.total_minutes)
	check(int(w.lot.funds) == 0, "rozpočet vyčerpán pokutou")
	var fb: Dictionary = b.bill_of("fine")
	check(not fb.is_empty() and int(fb["amount"]) == 2000, "zbytek pokuty jako účet (%s)" % str(fb.get("amount", "-")))
	check(jana.mood.has_moodlet("kseft_chycen") and jana.mood.has_moodlet("kseft_rejstrik") and jana.mood.has_moodlet("kseft_pokuta_dluh"),
		"Jana: ostuda, rejstřík, dluh")
	check(petr.mood.has_moodlet("kseft_policie_" + String(jana.name)), "Petr: dopis z policie")
	check(float(petr.relationships.get(jn, 0.0)) < rel0 and petr.ledger.grudge(jn) > grudge0, "vztah dolů, křivda nahoru")
	check(h.hidden_of(jn) == 0, "s dopisem padá i tajemství")

	section("Kontrola úřadu: podpora pryč")
	var day3: int = Hustle.day_of(clock.total_minutes)
	b.apply_benefits(String(petr.sim_name), false, clock.total_minutes)
	check(b.benefit_active(String(petr.sim_name), day3), "Petr pobírá podporu")
	w.lot.adjust_funds(5000, clock.total_minutes, "test", "")
	HustleHooks._apply_gig(w, petr, _ev("cash_job", false, Hustle.FRAUD_FINE, false, true), clock.total_minutes)
	check(not b.benefit_active(String(petr.sim_name), day3) and petr.mood.has_moodlet("urad_kontrola"), "podpora odebrána, Petr ví proč")
	check(int(w.lot.funds) == 5000 + 500 - Hustle.FRAUD_FINE, "pokuta zaplacena z rozpočtu (výdělek fušky zůstal)")

	section("Odhalení tajného příjmu doma (večer)")
	h.people[jn]["hidden"] = 6000
	var rel1 := float(petr.relationships.get(jn, 0.0))
	var morning_ok := true
	var revealed := false
	var today: int = Hustle.day_of(clock.total_minutes)
	for dd in range(0, 40):
		for s in [jana, petr]:
			if s.away:
				s._come_back()
		clock.total_minutes = T(today + dd, 10)
		HustleHooks.tick(w)
		morning_ok = morning_ok and h.hidden_of(jn) == 6000
		clock.total_minutes = T(today + dd, 19)
		HustleHooks.tick(w)
		if h.hidden_of(jn) == 0:
			revealed = true
			break
	check(morning_ok, "ráno se nic neodhaluje")
	check(revealed, "tajné peníze vyšly najevo")
	check(petr.mood.has_moodlet("kseft_tajil_" + String(jana.name)) and float(petr.relationships.get(jn, 0.0)) < rel1, "Petr ví, vztah dolů")
	check(jana.mood.has_moodlet("kseft_odhaleno"), "Jana: provalilo se")

	section("Přiznání a slib skončit (server)")
	clock.total_minutes = T(Hustle.day_of(clock.total_minutes) + 1, 12)
	for s in [jana, petr]:
		if s.away:
			s._come_back()
		s.command({"id": "cancel"}, null)
	h.people[jn]["hidden"] = 1500
	check(w.net.handle_command(0, String(jana.name), "confess_hustle", "") == "", "Jana se přizná")
	check(_finish_action(jana, "confess_hustle", 120), "přiznání doběhlo")
	check(h.hidden_of(jn) == 0 and jana.mood.has_moodlet("kseft_priznano"), "už nic netají")
	var heard := false
	for x in w.sims:
		if x != jana and x.mood.has_moodlet("kseft_priznani_" + String(jana.name)):
			heard = true
	check(heard, "přiznání někdo slyšel")
	check(w.net.handle_command(0, String(jana.name), "go_straight", "") == "", "Jana slíbí, že končí")
	check(_finish_action(jana, "go_straight", 120), "slib doběhl")
	var dnow: int = Hustle.day_of(clock.total_minutes)
	check(h.straight(jn, dnow) and jana.mood.has_moodlet("kseft_konec"), "slib platí")
	check(w.net.handle_command(0, String(jana.name), "go_straight", "") == jana.gendered(Hustle.block_text("already_straight")), "druhý slib server odmítne")
	# Relaps: kšeft během slibu (přes skutečný začátek a vyhodnocení).
	clock.total_minutes = T(dnow + 1, 11)
	var bg: Dictionary = HustleHooks.begin(w, jana, "hustle_shoplift")
	check(bool(bg.get("ok", false)) and String(bg.get("line", "")) != "", "odchod na kšeft s replikou")
	HustleHooks.finished(w, jana, ActionLibrary.get_action("hustle_shoplift"), 1.0, false)
	check(int(h.rec(jn)["relapses"]) == 1 and jana.mood.has_moodlet("kseft_relaps"), "relaps: stud")

	section("AI okno a vypnuté účty")
	w.hustle_ai = true
	clock.total_minutes = T(dnow + 2, 8)
	check(w.hustle_ai_choice(petr) == "", "mimo rozhodovací okno AI nic")
	clock.total_minutes = T(dnow + 2, 11)
	var c1: String = w.hustle_ai_choice(petr)
	check(w.hustle_ai_choice(petr) == "", "v okně jen jedna kostka (%s)" % c1)
	w.hustle_ai = false
	w.bills_enabled = false
	check(not w.hustle_active() and w.hustle_command_block(jana, "hustle_cash_job") == "unknown", "bez účtů šedá ekonomika vypnutá")
	check(w.net.handle_command(0, String(jana.name), "hustle_cash_job", "") != "", "server kšeft odmítne")
	w.bills_enabled = true

	section("HUD jen vlastníkovi")
	var jl := "\n".join(w.relationship_lines(jana))
	var pl := "\n".join(w.relationship_lines(petr))
	check(jl.find("Rejstřík:") >= 0 and pl.find("Rejstřík:") < 0, "Jana vidí svůj rejstřík, Petr ne")

	section("Save / load")
	var snap: String = JSON.stringify(h.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	h.people.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.hustle.to_dict()) == snap, "stav šedé ekonomiky přežil uložení beze změny")
	check(Bills.validate_snapshot(w.dynamics.bills.to_dict()), "účty (s pokutou) po načtení platné")

	section("Výkon")
	clock.total_minutes = T(Hustle.day_of(clock.total_minutes), 20)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		w.dynamics.hustle.set_meta("day", -1000000)
		HustleHooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 3.0, "denní krok je levný (%.3f ms)" % per_ms)
	w.queue_free()
	await get_tree().process_frame
