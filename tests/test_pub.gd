extends "res://tests/test_base.gd"
## Pub (scripts/sim/pub.gd) + PubHooks: hospoda U Viaduktu jako místo ve městě ((b) svět, 16. 12. 2026).
## Jednotky: katalog a akce, otevírací doba (pá/so do 2:00, poslední objednávka), blokace (věk, peníze, útrata,
## zákaz, denní limit, splátka i se zákazem), plán piv (omezování, vypnutá témata, peníze, strop, rozložení),
## útrata a zákaz po splatnosti, štamgast, hádka u stolu, relaps jen AI, AI (okno, jedna kostka denně, nealko),
## soukromé řádky, striktní snapshot + fuzz.
## Scéna se skutečným světem: server odmítá nesmysly, návštěva hráčské postavy (odchod z parcely, piva přes coping
## a Substances, platba v knize rozpočtu, veřejně jen „Je v hospodě“), setkání známých, nealko hráče nikdy
## nepřepíše (AI může neodolat), na sekyru → zákaz → splátka zákaz ruší, runda, hádka a vyhození, vypnutá témata
## závislostí (bez scén, max 2 piva), AI okno, vypnuté účty, HUD jen vlastníkovi, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_pub.tscn
const Pub := preload("res://scripts/sim/pub.gd")
const PubHooks := preload("res://scripts/sim/pub_hooks.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
var clock: Node
var settings: Node

const CTX := {"age": 30, "away": false, "funds": 5000, "others": 0}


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
	_units_hours()
	_units_block()
	_units_plan()
	_units_tab()
	_units_regular_fight()
	_units_ai_hud()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_pub")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog a akce")
	var ok := true
	for id in Pub.ACTION_MODE:
		var a: Dictionary = ActionLibrary.get_action(id)
		ok = ok and not a.is_empty() and bool(a.get("pub", false)) and bool(a.get("away", false)) \
			and bool(a.get("player_only", false)) and a.get("interruptible", true) == false \
			and String(a.get("public_label", "")) == "Je v hospodě" and String(a.get("public_id", "")) == "pub" \
			and not a.has("coping")
	check(ok, "4 akce: pub + away + player_only + nepřerušitelné, veřejně jen „Je v hospodě“, bez coping (piva počítá PubHooks)")
	check(Pub.mode_of("pub_visit") == "drink" and Pub.mode_of("pub_visit_sober") == "sober" and Pub.mode_of("pub_round") == "round"
		and Pub.mode_of("pub_pay_tab") == "pay" and Pub.mode_of("drink") == "", "režimy akcí")
	check(PubHooks.is_pub("pub_visit") and not PubHooks.is_pub("crisis_center"), "is_pub")


# ------------------------------------------------------------------ otevírací doba
func _units_hours() -> void:
	section("Otevírací doba")
	check(not Pub.is_open(T(2, 9, 59)) and Pub.is_open(T(2, 10)) and Pub.is_open(T(2, 23, 59)), "úterý 10–24")
	check(not Pub.is_open(T(3, 0, 30)), "ve středu ve 0:30 (po úterku) zavřeno")
	check(Pub.is_open(T(6, 0, 30)), "v sobotu ve 0:30 (po pátku) otevřeno")
	check(Pub.is_open(T(7, 1, 59)) and not Pub.is_open(T(7, 2, 0)), "v neděli do 2:00 (po sobotě)")
	check(not Pub.is_open(T(8, 0, 30)), "v pondělí ve 0:30 (po neděli) zavřeno")
	check(is_equal_approx(Pub.minutes_to_close(T(2, 23)), 60.0), "úterý 23:00 → 60 min do zavíračky")
	check(is_equal_approx(Pub.minutes_to_close(T(5, 23)), 180.0), "pátek 23:00 → 180 min")
	check(is_equal_approx(Pub.minutes_to_close(T(6, 1)), 60.0), "sobota 1:00 → 60 min")
	check(Pub.minutes_to_close(T(2, 5)) == 0.0, "zavřeno → 0")
	check(not Pub.is_open(NAN) and not Pub.is_open(INF), "nekonečný čas = zavřeno")
	check(Pub.weekday(T(1)) == 0 and Pub.weekday(T(5)) == 4 and Pub.weekday(T(-1)) == 5, "den v týdnu (i záporný čas)")

	section("Celotýdenní hranice otevírací doby")
	var schedule_ok := true
	var close_ok := true
	for day in range(1, 15):
		for minute in range(1440):
			var weekday := posmod(day - 1, 7)
			var late_previous := weekday == 5 or weekday == 6
			var late_today := weekday == 4 or weekday == 5
			var expected := minute >= 600 or (late_previous and minute < 120)
			var remaining := 0.0
			if expected:
				remaining = float((120 if minute < 120 else (1560 if late_today else 1440)) - minute)
			var now := T(day, 0, minute)
			schedule_ok = schedule_ok and Pub.is_open(now) == expected
			close_ok = close_ok and is_equal_approx(Pub.minutes_to_close(now), remaining)
	check(schedule_ok, "otevírací doba každou minutu dvou týdnů")
	check(close_ok, "zbývající čas do zavření každou minutu dvou týdnů")


# ------------------------------------------------------------------ blokace
func _units_block() -> void:
	section("Blokace")
	var p := Pub.new()
	var n := "Jana Nováková"
	check(p.block(n, "drink", T(2, 18), CTX) == "", "v úterý v 18:00 jde")
	check(p.block(n, "drink", T(2, 18), {"age": 17, "funds": 5000}) == "minor", "nezletilým se nenalévá")
	check(p.block(n, "drink", T(2, 9), CTX) == "closed", "v 9:00 zavřeno")
	check(p.block(n, "drink", T(2, 23, 45), CTX) == "last_call", "15 min před zavíračkou už ne")
	check(p.block(n, "drink", T(2, 23, 30), CTX) == "", "weekday 23:30 allowed")
	check(p.block(n, "drink", T(2, 23, 31), CTX) == "last_call", "weekday 23:31 blocked")
	for day in [6, 7]:
		check(p.block(n, "drink", T(day, 1, 30), CTX) == "", "víkend den %d: 01:30 ještě objednávka" % day)
		check(p.block(n, "drink", T(day, 1, 31), CTX) == "last_call", "víkend den %d: 01:31 poslední objednávka skončila" % day)
		check(p.block(n, "drink", T(day, 1, 59), CTX) == "last_call", "víkend den %d: 01:59 bez objednávky" % day)
		check(p.block(n, "drink", T(day, 2), CTX) == "closed", "víkend den %d: 02:00 zavřeno" % day)
	check(p.block(n, "drink", T(2, 18), {"age": 30, "away": true, "funds": 5000}) == "busy", "kdo je pryč, nevyrazí")
	check(p.block(n, "dance", T(2, 18), CTX) == "unknown" and p.block("", "drink", T(2, 18), CTX) == "unknown", "neznámý režim / jméno")
	check(p.block(n, "drink", T(2, 18), {"age": 30, "funds": 10}) == "no_money", "bez peněz a útraty nic")
	check(p.block(n, "sober", T(2, 18), {"age": 30, "funds": 50}) == "", "na kofolu stačí 50 Kč")
	check(p.block(n, "round", T(2, 18), {"age": 30, "funds": 300, "others": 2}) == "no_money_round", "runda za 312 Kč + pivo z 300 ne")
	check(p.block(n, "pay", T(2, 18), CTX) == "no_tab", "nic nedluží")
	p.settle("Dlužník X", 100, 0, T(2, 18))
	check(p.block("Dlužník X", "pay", T(2, 18), {"age": 30, "funds": 0}) == "no_money_pay", "splácet bez peněz nejde (vlastní text)")
	check(bool(p.begin(n, "drink", 2, T(2, 18), CTX)["ok"]), "příchod")
	check(p.block(n, "drink", T(2, 18, 30), CTX) == "already_there", "už tam je")
	p.resolve(n, {"frac": 1.0, "now": T(2, 20)})
	check(bool(p.begin(n, "sober", 0, T(2, 21), CTX)["ok"]), "druhá návštěva dnes")
	p.resolve(n, {"frac": 1.0, "now": T(2, 22)})
	check(p.block(n, "drink", T(2, 22, 30), CTX) == "enough_today", "třetí návštěva téhož dne ne")
	check(p.block(n, "drink", T(3, 18), CTX) == "", "druhý den zase jde")
	p.recs[n]["visits"] = 5
	check(p.tab_room(n) == Pub.TAB_LIMIT and p.block(n, "drink", T(3, 18), {"age": 30, "funds": 0}) == "", "známému nalejou na sekyru")
	p.ban(n, "fight", T(3, 18), Pub.BAN_FIGHT_DAYS)
	check(p.block(n, "drink", T(4, 18), CTX) == "banned" and p.block(n, "sober", T(4, 18), CTX) == "banned", "zákaz platí i na nealko")
	check(p.block(n, "drink", T(6, 18, 1), CTX) == "", "po 3 dnech zákaz vyprší")
	var r: Dictionary = p.begin(n, "drink", 99, T(7, 18), CTX)
	check(bool(r["ok"]) and p.planned_of(n) == Pub.MAX_DRINKS, "plán piv se ořízne na strop")
	check(Pub.block_text("banned") != "" and Pub.block_text("xyz") == "Tohle teď nejde.", "texty blokací")


# ------------------------------------------------------------------ plán piv
func _units_plan() -> void:
	section("Kolik piv")
	var base := {"mode": "drink", "craving": 0.0, "dependence": 0.0, "cutting": false, "k": 1.0, "regular": false,
		"friends": 0, "funds": 5000, "tab_room": 0, "roll": 0.0}
	check(Pub.drinks_plan(base) == 1, "bez chuti, nízký hod → 1 pivo")
	var b2 := base.duplicate(); b2["roll"] = 0.99
	check(Pub.drinks_plan(b2) == 2, "vysoký hod → 2")
	var b3 := base.duplicate(); b3["dependence"] = 1.0; b3["regular"] = true; b3["friends"] = 2; b3["roll"] = 0.99
	check(Pub.drinks_plan(b3) == Pub.MAX_DRINKS, "závislost + štamgast + známí → strop %d" % Pub.MAX_DRINKS)
	var b4 := b3.duplicate(); b4["cutting"] = true
	check(Pub.drinks_plan(b4) == Pub.CUT_DOWN_MAX, "omezuju to → nejvýš 2")
	var b5 := b3.duplicate(); b5["k"] = 0.0
	check(Pub.drinks_plan(b5) <= Pub.CONTENT_OFF_MAX, "vypnutá témata → nejvýš 2")
	var b6 := b3.duplicate(); b6["funds"] = 120
	check(Pub.drinks_plan(b6) == 2, "na víc než 2 piva nejsou peníze")
	var b7 := b6.duplicate(); b7["tab_room"] = 600
	check(Pub.drinks_plan(b7) == Pub.MAX_DRINKS, "útrata dovolí pít dál")
	var b8 := base.duplicate(); b8["mode"] = "sober"; b8["dependence"] = 1.0
	check(Pub.drinks_plan(b8) == 0, "nealko = 0 piv")
	var b9 := b3.duplicate(); b9["mode"] = "round"; b9["funds"] = 400; b9["round_cost"] = 300
	check(Pub.drinks_plan(b9) == 1, "runda ukrojí z peněz na vlastní pivo")
	var bad := base.duplicate(); bad["craving"] = NAN; bad["roll"] = INF; bad["funds"] = -50; bad["tab_room"] = 300
	var bp: int = Pub.drinks_plan(bad)
	check(bp >= 0 and bp <= Pub.MAX_DRINKS, "nesmyslné vstupy v mezích (%d)" % bp)
	# Rozložení: běžný člověk bez návyku 1–2 piva (průměr ~1,5), se závislostí víc.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var s_plain := 0.0
	var s_dep := 0.0
	for i in 1000:
		var a := base.duplicate(); a["roll"] = rng.randf()
		s_plain += Pub.drinks_plan(a)
		var d := base.duplicate(); d["roll"] = rng.randf(); d["dependence"] = 0.6
		s_dep += Pub.drinks_plan(d)
	check(absf(s_plain / 1000.0 - 1.5) < 0.1, "bez návyku průměr %.2f piva" % (s_plain / 1000.0))
	check(s_dep / 1000.0 > s_plain / 1000.0 + 1.0, "se závislostí víc (%.2f)" % (s_dep / 1000.0))


# ------------------------------------------------------------------ útrata
func _units_tab() -> void:
	section("Útrata, zákaz po splatnosti, splátka")
	var p := Pub.new()
	var n := "Karel Dvořák"
	var s1: Dictionary = p.settle(n, 260, 100, T(2, 20))
	check(int(s1["paid"]) == 100 and int(s1["tabbed"]) == 160 and p.tab_of(n) == 160, "z 260 Kč zaplaceno 100, 160 na sekyru")
	check(is_equal_approx(float(p.recs[n]["tab_since"]), T(2, 20)), "datum první útraty")
	p.settle(n, 104, 0, T(4, 20))
	check(p.tab_of(n) == 264 and is_equal_approx(float(p.recs[n]["tab_since"]), T(2, 20)), "další útrata nemění datum")
	check(p.settle(n, -50, 100, T(4, 20))["paid"] == 0, "záporná cena nic")
	check(p.day_tick(T(15, 20)).is_empty(), "13 dní po útratě ještě bez zákazu")
	var banned: Array = p.day_tick(T(16, 20))
	check(banned == [n] and p.banned(n, T(16, 21)) and String(p.recs[n]["ban_reason"]) == "tab", "po 14 dnech zákaz kvůli útratě")
	check(p.day_tick(T(17, 20)).is_empty(), "zákaz se nezdvojí")
	check(p.block(n, "pay", T(17, 18), CTX) == "", "splatit se dá i se zákazem")
	check(p.pay_tab(n, 100) == 100 and p.tab_of(n) == 164 and p.banned(n, T(17, 21)), "částečná splátka zákaz neruší")
	check(p.pay_tab(n, 5000) == 164 and p.tab_of(n) == 0 and not p.banned(n, T(17, 21)), "splaceno → zákaz kvůli útratě končí")
	check(p.pay_tab(n, 5000) == 0, "nic dalšího")
	p.ban(n, "fight", T(18, 20), Pub.BAN_FIGHT_DAYS)
	p.settle(n, 52, 0, T(18, 20))
	p.pay_tab(n, 52)
	check(p.banned(n, T(18, 21)), "zákaz po scéně splátka nezruší")
	check(int(p.recs[n]["throwouts"]) == 1 and int(p.stats["throwouts"]) == 1, "vyhození se počítá")


# ------------------------------------------------------------------ štamgast a hádka
func _units_regular_fight() -> void:
	section("Štamgast, hádka u stolu, relaps")
	var p := Pub.new()
	var n := "Eva Malá"
	for d in range(1, 8):
		p.begin(n, "drink", 1, T(d * 2 - 1, 18), CTX)
		p.resolve(n, {"frac": 1.0, "now": T(d * 2 - 1, 20)})
	check(not p.regular(n, T(14, 12)), "7 večerů ještě není štamgast")
	p.begin(n, "drink", 1, T(14, 18), CTX)
	p.resolve(n, {"frac": 1.0, "now": T(14, 20)})
	check(p.regular(n, T(14, 21)), "8 večerů za měsíc = štamgast")
	check(not p.regular(n, T(45, 12)), "po měsíci bez hospody už ne")
	p.begin(n, "drink", 4, T(46, 18), CTX)
	var ev: Dictionary = p.resolve(n, {"frac": 0.2, "now": T(46, 18, 30)})
	check(int(ev["drinks"]) == 1 and not bool(ev["counted"]), "odchod po čtvrthodině: 1 pivo, do štamgastství se nepočítá")
	var pz := Pub.new()
	pz.begin("Z Z", "drink", 6, T(50, 18), CTX)
	check(pz.drunk_so_far("Z Z", T(50, 18)) == 0 and pz.drunk_so_far("Z Z", T(50, 19, 15)) == 3
		and pz.drunk_so_far("Z Z", T(50, 21)) == 6 and pz.drunk_so_far("Nikdo", T(50, 21)) == 0,
		"do hádky se počítá jen už vypité (0 → 3 → 6), ne plán")
	check(Pub.fight_p(2, 6, -80.0, 1.0) == 0.0, "střízlivý se nehádá")
	check(Pub.fight_p(4, 4, 20.0, 1.0) == 0.0, "kamarádi se nehádají")
	check(Pub.fight_p(6, 6, -80.0, 0.0) == 0.0, "vypnutá témata = žádná scéna")
	var a := Pub.fight_p(3, 3, -20.0, 1.0)
	var b := Pub.fight_p(6, 6, -90.0, 1.0)
	check(a > 0.0 and b > a and b <= 0.7, "víc piv a horší vztah = větší šance (%.2f → %.2f, strop 0,7)" % [a, b])
	check(Pub.fight_p(6, 6, NAN, 1.0) == 0.0, "NaN vztah = nic")
	check(Pub.relapse_p({"craving": 0.9, "k": 0.0}) == 0.0 and Pub.relapse_p({"craving": 0.1, "k": 1.0}) == 0.0,
		"bez témat / bez chuti žádný relaps")
	var rp := Pub.relapse_p({"craving": 1.0, "dependence": 1.0, "mastery": 0.0, "k": 1.0, "regulars": true})
	check(rp > 0.3 and rp <= 0.6, "silná chuť a štamgasti: %.2f (strop 0,6)" % rp)
	check(Pub.relapse_p({"craving": 1.0, "mastery": 1.0, "k": 1.0}) < Pub.relapse_p({"craving": 1.0, "mastery": 0.0, "k": 1.0}),
		"zvládání (mastery) chrání")


# ------------------------------------------------------------------ AI a HUD
func _units_ai_hud() -> void:
	section("AI a soukromé řádky")
	var p := Pub.new()
	var n := "Petr Novák"
	var inp := {"hour": 19, "lonely": 1.0, "stress": 1.0, "habit": 1.0, "craving": 1.0, "cutting": false, "roll": 0.0, "roll2": 1.0}
	var i2 := inp.duplicate(); i2["hour"] = 12
	check(p.ai_pub(n, i2, T(2, 12), CTX) == "", "v poledne AI do hospody nejde")
	check(p.ai_pub(n, inp, T(2, 19), CTX) == "drink", "večer se chutí a samotou jde pít")
	check(p.ai_pub(n, inp, T(2, 20), CTX) == "", "jedna kostka denně")
	var i3 := inp.duplicate(); i3["cutting"] = true
	check(p.ai_pub(n, i3, T(3, 19), CTX) == "sober", "kdo omezuje, jde na nealko")
	var i4 := inp.duplicate(); i4["shift_today"] = true
	check(p.ai_pub(n, i4, T(4, 19), CTX) == "", "se směnou před sebou ne")
	var i5 := inp.duplicate(); i5["roll"] = 0.99; i5["lonely"] = 0.0; i5["stress"] = 0.0; i5["habit"] = 0.0; i5["craving"] = 0.0
	check(p.ai_pub(n, i5, T(5, 19), CTX) == "", "spokojený bez návyku většinou nejde")
	check(p.ai_pub(n, inp, T(6, 19), {"age": 30, "funds": 0}) == "", "bez peněz a útraty AI nejde")
	check(p.ai_pub(n, inp, T(7, 19), {"age": 16, "funds": 5000}) == "", "nezletilí ne")
	var lines := "\n".join(p.private_lines(n, T(8, 12)))
	check(lines == "", "bez historie žádné řádky")
	p.settle(n, 300, 0, T(8, 12))
	lines = "\n".join(p.private_lines(n, T(8, 13)))
	check(lines.find("na sekyru 300 Kč") >= 0 and lines.find("14 dní") >= 0, "útrata a lhůta: " + lines)
	p.day_tick(T(23, 20))
	lines = "\n".join(p.private_lines(n, T(23, 21)))
	check(lines.find("zákaz kvůli útratě") >= 0 and lines.find("došla trpělivost") >= 0, "zákaz v soukromých řádcích")
	check("\n".join(p.private_lines("Někdo Jiný", T(23, 21))) == "", "cizí řádky nikdo nevidí")


# ------------------------------------------------------------------ snapshot
func _units_snapshot() -> void:
	section("Snapshot: round-trip, striktní kontrola, fuzz")
	var p := Pub.new()
	p.begin("A B", "drink", 3, T(2, 18), CTX)
	p.settle("C D", 300, 0, T(2, 18))
	p.ban("C D", "fight", T(2, 19), 3)
	var d: Dictionary = p.to_dict()
	check(Pub.validate_snapshot(d) == "", "vlastní snímek je platný")
	var q := Pub.new()
	check(q.from_dict(d) and JSON.stringify(q.to_dict()) == JSON.stringify(d), "round-trip beze změny")
	check(Pub.new().from_dict({}), "{} = čistý start")
	var bad1 := d.duplicate(true); bad1["version"] = 3
	var bad2 := d.duplicate(true); bad2["evil"] = 1
	var bad3 := d.duplicate(true); bad3["recs"]["C D"]["tab"] = -5
	var bad4 := d.duplicate(true); bad4["recs"]["A B"]["mode"] = "orgie"
	var bad5 := d.duplicate(true); bad5["presence"]["X Y"] = {"mode": "drink", "since": 0.0}
	var bad6 := d.duplicate(true); bad6["recs"]["A B"]["planned"] = 50
	var bad7 := d.duplicate(true); bad7["recs"]["C D"]["ban_reason"] = "hate"
	var bad8 := d.duplicate(true); bad8["recs"]["A B"]["visit_days"] = [3, 2]
	var bad9 := d.duplicate(true); bad9["recs"]["A B"]["in_visit"] = false
	var all_bad := true
	for b in [bad1, bad2, bad3, bad4, bad5, bad6, bad7, bad8, bad9]:
		all_bad = all_bad and Pub.validate_snapshot(b) != ""
	check(all_bad, "verze, klíč navíc, záporná útrata, neznámý režim, přítomnost bez návštěvy, plán > strop, důvod zákazu, pořadí dnů, přítomnost bez rozjeté návštěvy")
	var z := Pub.new()
	check(not z.from_dict(bad3) and z.recs.is_empty() and z.presence.is_empty(), "neplatný snímek → prázdná hospoda")
	# Fuzz: náhodné mutace nikdy neprojdou jako platné s nesmyslem a nespadnou.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var junk := [null, -1, 1.5, "x", [], {}, NAN, INF, 1e30, true, "drink", -1e11]
	var crashed := false
	var accepted_bad := 0
	for i in 300:
		var m := d.duplicate(true)
		var sect: String = ["presence", "recs", "stats", "version"][rng.randi() % 4]
		var v = junk[rng.randi() % junk.size()]
		if sect == "version":
			m["version"] = v
		elif sect == "stats":
			m["stats"][["visits", "drinks", "nový"][rng.randi() % 3]] = v
		elif sect == "presence":
			m["presence"]["A B"][["mode", "since"][rng.randi() % 2]] = v
		else:
			var key: String = Pub._new_rec().keys()[rng.randi() % Pub._new_rec().size()]
			m["recs"][["A B", "C D"][rng.randi() % 2]][key] = v
		var res := Pub.validate_snapshot(m)
		if res == "":
			var z2 := Pub.new()
			if not z2.from_dict(m):
				crashed = true
			# Projít smí jen hodnota, která je v mezích (např. 1.5 → ne, -1 → ne, "drink" jako režim ano).
			var back := Pub.validate_snapshot(z2.to_dict())
			if back != "":
				accepted_bad += 1
	check(not crashed and accepted_bad == 0, "300 mutací: from_dict = validate, nic neplatného neprošlo (%d)" % accepted_bad)


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 17)   # úterý 17:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "PubWorld%d" % seed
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


func _home(sims: Array) -> void:
	for s in sims:
		if s.away:
			s._come_back()
		s.command({"id": "cancel"}, null)
		# Časové skoky v testu neposouvají potřeby – čerstvé potřeby, ať postavu nepřepadne nouzový spánek.
		for k in s.needs.values:
			s.needs.values[k] = 85.0


func _pub_spent(w, from: int) -> int:
	var spent := 0
	for i in range(from, w.lot.ledger.size()):
		var e: Dictionary = w.lot.ledger[i]
		if String(e["kind"]) == "pub":
			spent -= int(e["amount"])
	return spent


## Návštěva bez chůze: příchod a odchod přímo přes PubHooks (jako SimAgent, jen bez čekání).
func _visit(w, s, action_id: String, planned := -1) -> Dictionary:
	var r: Dictionary = PubHooks.begin(w, s, action_id)
	if bool(r.get("ok", false)) and planned >= 0:
		w.dynamics.pub.recs[String(s.sim_name)]["planned"] = planned
	return r


func _scene() -> void:
	section("Scéna: domácnost a hospoda")
	var w := _world(83, "user://test-pub-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr")
	if jana == null or petr == null:
		return
	var p = w.dynamics.pub
	check(p != null and p.get_script() == Pub and w.pub_active(), "HouseholdDynamics.pub, zapnuto s účty")
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	w.bills_ai = false
	w.gambling_ai = false
	w.hustle_ai = false
	w.pub_ai = false
	w.careers_enabled = false
	for s in w.sims:
		w.dynamics.bills.ai_day[String(s.sim_name)] = 2
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")
	var jn := String(jana.sim_name)
	var pn := String(petr.sim_name)

	section("Server odmítá nesmysly")
	clock.total_minutes = T(2, 9)
	check(w.net.handle_command(0, String(jana.name), "pub_visit", "") == jana.gendered(Pub.block_text("closed")), "v 9:00 zavřeno")
	clock.total_minutes = T(2, 18)
	check(w.net.handle_command(0, String(jana.name), "pub_visit", "x") != "", "hospoda s cílem odmítnuta")
	check(w.net.handle_command(0, String(jana.name), "pub_pay_tab", "") == jana.gendered(Pub.block_text("no_tab")), "nic nedluží")

	section("Návštěva hráčské postavy: odchod z parcely, piva, platba, veřejně jen „Je v hospodě“")
	_home([jana, petr])
	var ledger0: int = w.lot.ledger.size()
	var subs_uses0: int = (jana.psy.subs._st("alcohol")["uses"] as Array).size()
	var social0 := float(jana.needs.values["social"])
	check(w.net.handle_command(0, String(jana.name), "pub_visit", "") == "", "Jana jde do hospody")
	var was_away := false
	var started := false
	var done := false
	var public_ok := true
	var planned := -1
	for i in 260:
		clock.advance(1.0)
		if String(jana.current_action.get("id", "")) == "pub_visit":
			started = true
			if jana.away:
				was_away = true
				planned = p.planned_of(jn)
				public_ok = public_ok and String(jana.net_label) == "Je v hospodě" and String(jana.net_action).begins_with("pub|")
		elif started:
			done = true
			break
	check(started and done and was_away and not jana.away and jana.visible, "byla v hospodě a vrátila se")
	check(public_ok, "ostatní vidí jen „Je v hospodě“ (bez počtu piv)")
	check(planned >= 1 and planned <= Pub.MAX_DRINKS, "plán %d piv" % planned)
	var spent := _pub_spent(w, ledger0)
	check(spent == planned * Pub.BEER_PRICE, "zaplaceno %d Kč = %d × %d" % [spent, planned, Pub.BEER_PRICE])
	var uses1: int = (jana.psy.subs._st("alcohol")["uses"] as Array).size()
	check(uses1 - subs_uses0 == mini(planned, 12 - subs_uses0), "každé pivo přes Substances (%d)" % (uses1 - subs_uses0))
	check(float(jana.mental.alcohol) > 0.0 and float(jana.needs.values["social"]) > social0, "alkohol v krvi, sociální potřeba nahoru")
	check(p.visits_of(jn) == 1 and not p.present(jn), "jedna započtená návštěva, už tam není")

	section("Setkání známých v hospodě")
	_home([jana, petr])
	clock.total_minutes = T(3, 18)
	jana.relationships[pn] = 40.0
	petr.relationships[jn] = 40.0
	check(bool(_visit(w, petr, "pub_visit", 2).get("ok", false)), "Petr sedí v hospodě")
	check(bool(_visit(w, jana, "pub_visit_sober").get("ok", false)), "Jana přijde na kofolu")
	check(p.planned_of(jn) == 0, "na nealko žádné pivo v plánu")
	var rel_p0 := float(petr.relationships[jn])
	var led1: int = w.lot.ledger.size()
	jana.by_player = true
	PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit_sober"), 1.0, false)
	check(float(petr.relationships[jn]) > rel_p0, "společný večer: vztah nahoru")
	check(_pub_spent(w, led1) == Pub.SOFT_PRICE, "kofola za %d Kč" % Pub.SOFT_PRICE)
	check(jana.mood.has_moodlet("hospoda_spolecnost") or jana.mood.has_moodlet("hospoda_kofola"), "Jana: dobrá společnost")
	var mem := false
	for e in petr.memories:
		if String(e["text"]).find("v hospodě U Viaduktu") >= 0:
			mem = true
	check(mem, "Petr si pamatuje, že ji tam potkal")
	PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit"), 1.0, false)
	check(p.presence.is_empty(), "hospoda prázdná")

	section("Nealko: hráčovu volbu hra nepřepíše, AI může neodolat")
	_home([jana, petr])
	var st: Dictionary = jana.psy.subs._st("alcohol")
	var relapses_player := 0
	var relapses_ai := 0
	var resisted := 0
	var proud := false
	for i in 40:
		clock.total_minutes = T(4 + i, 18)
		st["dependence"] = 0.85
		st["craving"] = 0.9
		jana.mental.mastery = 0.1
		jana.by_player = i < 20
		if not bool(_visit(w, jana, "pub_visit_sober").get("ok", false)):
			continue
		var rel_b: int = int(p.stats["relapses"])
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit_sober"), 1.0, false)
		var drank: bool = int(p.stats["relapses"]) > rel_b
		if i < 20:
			if drank:
				relapses_player += 1
			else:
				resisted += 1
			proud = proud or jana.mood.has_moodlet("hospoda_vydrzel")
		elif drank:
			relapses_ai += 1
	check(relapses_player == 0 and resisted == 20, "hráčka: 20× nealko, 0× pivo")
	check(relapses_ai > 0 and relapses_ai < 20, "AI se stejnou chutí občas neodolá (%d/20)" % relapses_ai)
	check(proud, "vydržet = hrdost")
	check(int(p.stats["relapses"]) == relapses_ai, "statistika relapsů sedí")
	st["dependence"] = 0.0
	st["craving"] = 0.0
	jana.by_player = true

	section("Na sekyru → zákaz → splátka zákaz ruší")
	_home([jana, petr])
	clock.total_minutes = T(50, 18)
	p.recs[jn]["visits"] = 1
	w.lot.adjust_funds(-int(w.lot.funds), clock.total_minutes, "test", "")
	check(w.net.handle_command(0, String(jana.name), "pub_visit", "") == jana.gendered(Pub.block_text("no_money")), "neznámé nenalejou na sekyru")
	_home([jana, petr])
	p.recs[jn]["visits"] = Pub.TAB_MIN_VISITS
	check(bool(_visit(w, jana, "pub_visit", 3).get("ok", false)), "známé nalejou")
	PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit"), 1.0, false)
	check(p.tab_of(jn) == 3 * Pub.BEER_PRICE and jana.mood.has_moodlet("hospoda_sekyra"), "útrata %d Kč a pocit dluhu" % p.tab_of(jn))
	clock.total_minutes = T(50 + Pub.TAB_DUE_DAYS, 20, 30)
	PubHooks.tick(w)
	check(p.banned(jn, clock.total_minutes) and jana.mood.has_moodlet("hospoda_zakaz"), "po splatnosti zákaz")
	clock.total_minutes = T(65, 18)
	check(w.net.handle_command(0, String(jana.name), "pub_visit", "") == jana.gendered(Pub.block_text("banned")), "server pustí jen se splátkou")
	# Rozpočet dost velký i na účty, které si mezitím strhne BillsHooks (zpožděný nájem po časovém skoku).
	w.lot.adjust_funds(50000, clock.total_minutes, "test", "")
	_home([jana, petr])
	var led_pay: int = w.lot.ledger.size()
	check(w.net.handle_command(0, String(jana.name), "pub_pay_tab", "") == "", "jde splatit")
	check(_finish_action(jana, "pub_pay_tab", 240), "splátka doběhla (%s)" % String(jana.current_action.get("id", "")))
	check(p.tab_of(jn) == 0 and not p.banned(jn, clock.total_minutes) and _pub_spent(w, led_pay) == 3 * Pub.BEER_PRICE,
		"splaceno, zákaz zrušen, peníze z rozpočtu")

	section("Runda pro všechny")
	_home([jana, petr])
	clock.total_minutes = T(66, 18)
	w.lot.adjust_funds(5000, clock.total_minutes, "test", "")
	p.recs[jn]["day_visits"] = 0
	check(bool(_visit(w, petr, "pub_visit", 1).get("ok", false)), "Petr v hospodě")
	var rr: Dictionary = _visit(w, jana, "pub_round", 1)
	check(bool(rr.get("ok", false)), "Jana platí rundu (%s)" % String(rr.get("reason", "")))
	var rel_r0 := float(petr.relationships[jn])
	# Kniha rozpočtu má strop záznamů (starší vypadávají) – tady stačí rozdíl rozpočtu (přímé volání bez ticku účtů).
	var funds_r0: int = int(w.lot.funds)
	PubHooks.finished(w, jana, ActionLibrary.get_action("pub_round"), 1.0, false)
	var sp_r: int = funds_r0 - int(w.lot.funds)
	check(sp_r == Pub.round_cost(1) + Pub.BEER_PRICE, "runda %d Kč + vlastní pivo (zaplaceno %d, na sekyru %d)" % [Pub.round_cost(1), sp_r, p.tab_of(jn)])
	check(float(petr.relationships[jn]) > rel_r0 + 2.0 and petr.mood.has_moodlet("hospoda_runda_" + String(jana.name)), "Petr: platila rundu")
	PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit"), 1.0, false)
	# Runda se na sekyru nedá: když mezitím dojdou peníze, zaplatí se jen to, co zbývá, a dluh nevznikne.
	clock.total_minutes = T(67, 18)
	check(bool(_visit(w, petr, "pub_visit", 1).get("ok", false)) and bool(_visit(w, jana, "pub_round", 1).get("ok", false)), "druhá runda")
	w.lot.adjust_funds(100 - int(w.lot.funds), clock.total_minutes, "test", "")
	var tab_r0: int = p.tab_of(jn)
	PubHooks.finished(w, jana, ActionLibrary.get_action("pub_round"), 1.0, false)
	check(int(w.lot.funds) == 0 and p.tab_of(jn) == tab_r0, "runda z posledních 100 Kč: vlastní pivo zaplaceno, runda jen do zbytku, bez sekyry")
	PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit"), 1.0, false)
	w.lot.adjust_funds(20000, clock.total_minutes, "test", "")

	section("Hádka u stolu a vyhození")
	_home([jana, petr])
	var fought := false
	for i in 25:
		clock.total_minutes = T(70 + i, 19)
		jana.relationships[pn] = -60.0
		petr.relationships[jn] = -60.0
		if not bool(_visit(w, petr, "pub_visit", 6).get("ok", false)) or not bool(_visit(w, jana, "pub_visit", 6).get("ok", false)):
			PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit"), 1.0, false)
			continue
		var f0: int = int(p.stats["fights"])
		clock.total_minutes += Pub.VISIT_MINUTES
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit"), 1.0, false)
		PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit"), 1.0, false)
		if int(p.stats["fights"]) > f0:
			fought = true
			break
	check(fought, "dva opilí, kteří se nesnášejí, se pohádali")
	check(float(jana.relationships[pn]) < -60.0 and jana.mood.has_moodlet("hospoda_hadka") and petr.mood.has_moodlet("hospoda_hadka"),
		"vztah dolů, oba naštvaní")
	check(p.banned(jn, clock.total_minutes + 60.0) and p.banned(pn, clock.total_minutes + 60.0) and String(p.recs[jn]["ban_reason"]) == "fight",
		"oba (6 piv) vyhozeni se zákazem")
	check(jana.mood.has_moodlet("hospoda_vyhozen"), "ostuda")

	section("Vypnutá témata závislostí: max 2 piva, žádné scény")
	_home([jana, petr])
	settings.set_value("addiction", false, false)
	var fights0: int = int(p.stats["fights"])
	var max_pl := 0
	for i in 12:
		clock.total_minutes = T(100 + i, 19)
		jana.relationships[pn] = -90.0
		petr.relationships[jn] = -90.0
		jana.psy.subs._st("alcohol")["dependence"] = 1.0
		if bool(_visit(w, petr, "pub_visit").get("ok", false)) and bool(_visit(w, jana, "pub_visit").get("ok", false)):
			max_pl = maxi(max_pl, maxi(p.planned_of(jn), p.planned_of(pn)))
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit"), 1.0, false)
		PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit"), 1.0, false)
	check(max_pl >= 1 and max_pl <= Pub.CONTENT_OFF_MAX, "nejvýš %d piva (%d)" % [Pub.CONTENT_OFF_MAX, max_pl])
	check(int(p.stats["fights"]) == fights0, "žádná hádka u stolu")
	settings.set_value("addiction", true, false)
	jana.psy.subs._st("alcohol")["dependence"] = 0.0

	section("AI okno a vypnuté účty")
	_home([jana, petr])
	w.pub_ai = true
	clock.total_minutes = T(120, 11)
	check(w.pub_ai_choice(petr) == "", "dopoledne AI do hospody nechodí")
	clock.total_minutes = T(120, 19)
	var c1: String = w.pub_ai_choice(petr)
	check(c1 == "" or PubHooks.is_pub(c1), "večer: %s" % (c1 if c1 != "" else "zůstane doma"))
	check(w.pub_ai_choice(petr) == "", "jedna kostka denně")
	w.pub_ai = false
	w.bills_enabled = false
	check(not w.pub_active() and w.pub_command_block(jana, "pub_visit") == "unknown", "bez účtů hospoda vypnutá")
	check(w.net.handle_command(0, String(jana.name), "pub_visit", "") != "", "server hospodu odmítne")
	w.bills_enabled = true

	section("HUD jen vlastníkovi")
	p.settle(jn, 104, 0, clock.total_minutes)
	var jl := "\n".join(w.relationship_lines(jana))
	var pl := "\n".join(w.relationship_lines(petr))
	check(jl.find("na sekyru") >= 0 and pl.find("na sekyru 104") < 0, "Jana vidí svou útratu, Petr ne")

	section("Save / load")
	var snap: String = JSON.stringify(p.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	p.recs.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.pub.to_dict()) == snap, "stav hospody přežil uložení beze změny")

	section("Výkon")
	clock.total_minutes = T(130, 20, 30)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		w.dynamics.pub.set_meta("tick_t", -1.0e12)
		w.dynamics.pub.set_meta("tab_day", -1000000)
		PubHooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 2.0, "krok hospody je levný (%.3f ms)" % per_ms)
	var petr2 = _find(w, "Petr")
	var t1 := Time.get_ticks_usec()
	for i in 200:
		w.pub_ai_choice(petr2)
	check(float(Time.get_ticks_usec() - t1) / 200.0 / 1000.0 < 1.0, "rozhodnutí AI je levné")
	w.queue_free()
	await get_tree().process_frame
