extends "res://tests/test_base.gd"
## Hospoda U Viaduktu v1.1 (17. 12. 2026) – body Grok #722:
##   1) veřejně známý zákaz bez výše útraty a důvodu (HUD ostatních), částka zůstává soukromá;
##   2) hráč může kdykoli odejít: s plánem 4 piv odchod v půlce = 2 piva, žádná scéna, menší sociální dopad;
##   3) série nealka tlumí stres z chuti a posměch, pivo v hospodě sérii nuluje;
##   4) strop drbu „drinking“ (1 za 3 dny, jeden svědek, u omezujících až od 5 piv);
##   5) zavíračka s lidmi uvnitř: vynucený odchod bez scény, vypité se zaplatí (i u návštěvy pod 30 %),
##      ranní dopady stejné při placení hotově i na sekyru; snímek v2 s migrací v1.
## Spuštění: godot_run scene=res://tests/test_pub_v11.tscn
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
	_units()
	await _scene()
	await _rebound()
	settings.reset()
	clock.running = false
	finish("test_pub_v11")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ jednotky
func _units() -> void:
	section("Snímek v2 a migrace v1")
	var p := Pub.new()
	p.begin("A B", "drink", 3, T(2, 18), CTX)
	p.settle("C D", 300, 0, T(2, 18))
	var d: Dictionary = p.to_dict()
	check(int(d["version"]) == 2 and Pub.validate_snapshot(d) == "", "nový snímek je v2 a platný")
	var v1 := d.duplicate(true)
	v1["version"] = 1
	for n in v1["recs"]:
		v1["recs"][n].erase("drink_gossip_day")
	check(Pub.validate_snapshot(v1) == "", "snímek v1 (bez drink_gossip_day) projde přes migraci")
	var q := Pub.new()
	check(q.from_dict(v1) and int(q.recs["C D"]["drink_gossip_day"]) == -1000000 and q.tab_of("C D") == 300
		and int(q.to_dict()["version"]) == 2, "v1 se načte, doplní výchozí den drbu a uloží jako v2")
	check(not v1["recs"]["C D"].has("drink_gossip_day"), "migrace nemění vstup (kopie)")
	var v1bad := v1.duplicate(true)
	v1bad["recs"]["C D"]["tab"] = -5
	check(Pub.validate_snapshot(v1bad) != "" and not Pub.new().from_dict(v1bad), "nesmysl ve v1 migrace neomluví")
	var v2missing := d.duplicate(true)
	v2missing["recs"]["C D"].erase("drink_gossip_day")
	check(Pub.validate_snapshot(v2missing) == "rec_keys", "v2 bez nového pole odmítnut")
	var v2bad := d.duplicate(true)
	v2bad["recs"]["C D"]["drink_gossip_day"] = 1.5
	check(Pub.validate_snapshot(v2bad) == "rec_day", "neceločíselný den drbu odmítnut")
	check(Pub.validate_snapshot({"version": 3, "presence": {}, "recs": {}, "stats": {}}) == "version", "budoucí verze odmítnuta")
	check(Pub.migrate("x") == "x" and Pub.migrate({"version": 1, "recs": "junk"})["version"] == 2, "migrace nespadne na smetí")

	section("Série nealka")
	check(Pub.sober_ease(0) == 1.0 and is_equal_approx(Pub.sober_ease(3), 0.7) and Pub.sober_ease(10) == Pub.SOBER_EASE_MIN
		and Pub.sober_ease(-4) == 1.0, "úleva 1 → 0,7 → strop 0,5")
	var s := Pub.new()
	var n := "Jana Nováková"
	for i in 3:
		s.begin(n, "sober", 0, T(2 + i, 18), CTX)
		s.resolve(n, {"frac": 1.0, "now": T(2 + i, 20)})
		s.note_sober(n)
	check(s.sober_streak_of(n) == 3, "tři večery na kofolu")
	s.begin(n, "drink", 0, T(6, 18), CTX)
	s.resolve(n, {"frac": 1.0, "now": T(6, 20)})
	check(s.sober_streak_of(n) == 3, "návštěva bez vypitého piva sérii nekončí")
	s.begin(n, "drink", 2, T(7, 18), CTX)
	s.resolve(n, {"frac": 1.0, "now": T(7, 20)})
	check(s.sober_streak_of(n) == 0 and "\n".join(s.private_lines(n, T(7, 21))).find("na nealko") < 0,
		"pivo sérii nuluje a HUD už netvrdí „chodím na nealko“")

	section("Strop drbu o pití")
	var g := Pub.new()
	g.rec(n, true)
	check(not g.drink_gossip_ok(n, 3, false, T(2, 20)) and g.drink_gossip_ok(n, 4, false, T(2, 20)), "od 4 piv")
	check(not g.drink_gossip_ok(n, 4, true, T(2, 20)) and g.drink_gossip_ok(n, 5, true, T(2, 20)), "kdo omezuje, až od 5")
	g.note_drink_gossip(n, T(2, 20))
	check(not g.drink_gossip_ok(n, 6, false, T(3, 20)) and not g.drink_gossip_ok(n, 6, false, T(4, 23, 59)), "další 2 dny nic")
	check(g.drink_gossip_ok(n, 6, false, T(5, 0, 1)), "za 3 dny znovu")
	check(not g.drink_gossip_ok("Nikdo", 6, false, T(5, 20)) and not g.drink_gossip_ok(n, 6, false, NAN), "neznámý / NaN = ne")

	section("Veřejný zákaz a zavíračka (jednotky)")
	var b := Pub.new()
	b.settle("Petr Novák", 480, 0, T(2, 20))
	check(b.public_ban_line("Petr Novák", "Petr", T(2, 21)) == "", "bez zákazu nic")
	b.ban("Petr Novák", "tab", T(2, 21), Pub.BAN_TAB_DAYS)
	var line: String = b.public_ban_line("Petr Novák", "Petr", T(3, 12))
	check(line == "Petr má zákaz v hospodě U Viaduktu." and line.find("Kč") < 0 and line.find("útrat") < 0,
		"veřejně: „%s“ – bez částky a důvodu" % line)
	var c := Pub.new()
	check(c.closing_names(T(3, 0, 5)).is_empty(), "prázdná hospoda: nikoho nevyhazuje")
	c.begin("Zdeněk Z", "drink", 2, T(2, 23, 20), CTX)
	c.begin("Alena A", "sober", 0, T(2, 23, 25), CTX)
	check(c.closing_names(T(2, 23, 59)).is_empty(), "23:59 ještě otevřeno")
	check(c.closing_names(T(3, 0, 0)) == ["Alena A", "Zdeněk Z"], "o půlnoci ven všichni (seřazeně)")
	check(c.closing_names(NAN).is_empty(), "NaN = nic")


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 17)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "PubV11World%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": true, "bills": true}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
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
	# Štamgasti z jiných domácností (17. 12. večer) mají vlastní test (test_pub_regulars); tady izolace: nikdo z nich
	# nepřijde, aby porovnání stresu / drbů měřilo jen mechaniky v1.1.
	w.dynamics.pub_regulars.active = false
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _home(sims: Array) -> void:
	for s in sims:
		if s.away:
			s._come_back()
		s.command({"id": "cancel"}, null)
		for k in s.needs.values:
			s.needs.values[k] = 85.0


func _pub_spent(w, from: int) -> int:
	var spent := 0
	for i in range(from, w.lot.ledger.size()):
		var e: Dictionary = w.lot.ledger[i]
		if String(e["kind"]) == "pub":
			spent -= int(e["amount"])
	return spent


func _uses(s) -> int:
	return (s.psy.subs._st("alcohol")["uses"] as Array).size()


## Pošle postavu do hospody serverovým příkazem a počká, až odejde z parcely; pak přepíše plán piv.
func _go(w, s, action_id: String, planned: int) -> bool:
	if w.net.handle_command(0, String(s.name), action_id, "") != "":
		return false
	for i in 30:
		clock.advance(1.0)
		if s.away and w.dynamics.pub.present(String(s.sim_name)):
			w.dynamics.pub.recs[String(s.sim_name)]["planned"] = planned
			return true
	return false


## Posouvá čas, dokud postava neskončí akci `id` (max `limit` minut). Vrací čas konce nebo -1.
func _until_done(s, id: String, limit: int) -> float:
	for i in limit:
		clock.advance(1.0)
		if String(s.current_action.get("id", "")) != id and not s.away:
			return float(clock.total_minutes)
	return -1.0


func _drinking_rumors(w) -> int:
	var c := 0
	for rid in w.gossip.rumors:
		if String(w.gossip.rumors[rid].get("kind", "")) == "drinking":
			c += 1
	return c


func _scene() -> void:
	var w := _world(83)
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr")
	if jana == null or petr == null:
		return
	var p = w.dynamics.pub
	var jn := String(jana.sim_name)
	var pn := String(petr.sim_name)
	jana.by_player = true

	section("Zavíračka s hráčkou uvnitř (úterý, zavírá se o půlnoci)")
	_home([jana, petr])
	clock.total_minutes = T(2, 22, 0)
	var led0: int = w.lot.ledger.size()
	var u0 := _uses(jana)
	var fights0: int = int(p.stats["fights"])
	check(_go(w, jana, "pub_visit", 5), "Jana jde ve 22:00 na pivo (plán 5)")
	var end := _until_done(jana, "pub_visit", 200)
	check(end >= T(3, 0, 0) and end <= T(3, 0, 0) + PubHooks.TICK + 1.0,
		"hospodský ji vyhodil o zavíračce (%s), ne až po 150 min" % str(end - T(3, 0, 0)))
	var drunk := _uses(jana) - u0
	check(drunk >= 3 and drunk <= 5, "vypila jen podíl plánu (%d z 5)" % drunk)
	check(_pub_spent(w, led0) == drunk * Pub.BEER_PRICE, "zaplaceno přesně vypité (%d Kč)" % _pub_spent(w, led0))
	check(not p.present(jn) and not p.banned(jn, end) and int(p.stats["fights"]) == fights0, "bez scény a bez zákazu")
	check(p.visits_of(jn) == 1 and p.closing_out.is_empty(), "návštěva se počítá (přes 30 %), přechodný stav uklizen")

	section("Zavíračka po krátké návštěvě (pod 30 %): vypité se zaplatí")
	_home([jana, petr])
	clock.total_minutes = T(3, 23, 25)
	var led1: int = w.lot.ledger.size()
	var u1 := _uses(jana)
	var alc1 := float(jana.mental.alcohol)
	check(_go(w, jana, "pub_visit", 4), "Jana jde ve 23:25 (plán 4)")
	var end2 := _until_done(jana, "pub_visit", 200)
	check(end2 >= T(4, 0, 0) and end2 <= T(4, 0, 0) + PubHooks.TICK + 1.0, "vyhozena o půlnoci")
	var drunk2 := _uses(jana) - u1
	check(drunk2 == 1 and _pub_spent(w, led1) == Pub.BEER_PRICE, "1 vypité pivo zaplaceno (dřív zadarmo a bez následků)")
	check(float(jana.mental.alcohol) > alc1 * 0.5 and p.visits_of(jn) == 1, "pivo prošlo copingem, do štamgastství se nepočítá")

	section("Odchod kdykoli: hráčka se 4 pivy v plánu odejde v půlce")
	_home([jana, petr])
	clock.total_minutes = T(5, 18, 0)
	jana.relationships[pn] = -70.0
	petr.relationships[jn] = -70.0
	var led2: int = w.lot.ledger.size()
	var fights1: int = int(p.stats["fights"])
	check(_go(w, petr, "pub_visit", 6), "Petr (nesnáší ji) sedí v hospodě s plánem 6")
	check(_go(w, jana, "pub_visit", 4), "Jana přijde (plán 4)")
	for i in 74:
		clock.advance(1.0)
	jana.command({"id": "cancel"}, null)
	check(not jana.away and not p.present(jn), "odešla hned na povel")
	check(_pub_spent(w, led2) == 2 * Pub.BEER_PRICE and int(p.stats["fights"]) == fights1 and not p.banned(jn, clock.total_minutes),
		"2 piva, žádná hádka ani zákaz")
	_until_done(petr, "pub_visit", 200)
	check(not p.present(pn), "Petr dopil a šel domů")

	section("Dřívější odchod = menší sociální dopad")
	_home([jana, petr])
	var gains := []
	for half in [false, true]:
		clock.total_minutes = T(7 if half else 6, 18)
		check(bool(PubHooks.begin(w, jana, "pub_visit").get("ok", false)), "návštěva (%s)" % ("půlka" if half else "celá"))
		p.recs[jn]["planned"] = 2
		jana.needs.values["social"] = 30.0
		jana.needs.values["fun"] = 30.0
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit"), 0.5 if half else 1.0, half)
		gains.append(float(jana.needs.values["social"]) - 30.0)
	check(gains[1] > 0.0 and gains[1] < gains[0] * 0.75, "půlka večera %.1f < celý %.1f" % [gains[1], gains[0]])

	section("Veřejně známý zákaz bez částky")
	_home([jana, petr])
	clock.total_minutes = T(8, 12)
	p.settle(pn, 480, 0, T(8, 12))
	p.ban(pn, "tab", T(8, 12), Pub.BAN_TAB_DAYS)
	var jl := "\n".join(w.relationship_lines(jana))
	var pl := "\n".join(w.relationship_lines(petr))
	check(jl.find("Petr má zákaz v hospodě U Viaduktu.") >= 0, "Jana ví, že Petr má zákaz")
	check(jl.find("480") < 0 and jl.find("kvůli útratě") < 0, "…ale ne kolik dluží ani proč")
	check(pl.find("Petr má zákaz v hospodě") < 0 and pl.find("480 Kč") >= 0, "Petr vidí vlastní soukromý řádek s částkou")
	p.pay_tab(pn, 480)
	check("\n".join(w.relationship_lines(jana)).find("má zákaz") < 0, "po splacení veřejný řádek zmizí")

	section("Série nealka v praxi: méně stresu z chuti")
	_home([jana, petr])
	var st: Dictionary = jana.psy.subs._st("alcohol")
	var deltas := []
	for streak in [0, 6]:
		clock.total_minutes = T(10 + streak, 18)
		st["dependence"] = 0.85
		st["craving"] = 0.9
		check(bool(PubHooks.begin(w, jana, "pub_visit_sober").get("ok", false)), "nealko (série %d)" % streak)
		p.recs[jn]["sober_streak"] = streak
		jana.mental.stress = 20.0
		# Hráčská volba: nealko hra nepřepíše (relaps by srovnání stresu zkreslil úlevou z piva).
		jana.by_player = true
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit_sober"), 1.0, false)
		deltas.append(float(jana.mental.stress) - 20.0)
	check(deltas[0] > 0.0 and deltas[1] < deltas[0] * 0.8, "stres z chuti: bez série %.2f, po 6 večerech %.2f" % [deltas[0], deltas[1]])
	check(int(p.recs[jn]["sober_streak"]) == 7, "hráčka vydržela, série roste")
	st["dependence"] = 0.0
	st["craving"] = 0.0

	section("Strop drbu o pití: 4 opilé večery = nejvýš 2 drby")
	_home([jana, petr])
	jana.relationships[pn] = 40.0
	petr.relationships[jn] = 40.0
	var r0 := _drinking_rumors(w)
	var noted := []
	for i in 4:
		clock.total_minutes = T(20 + i, 18)
		var ok1 := bool(PubHooks.begin(w, petr, "pub_visit_sober").get("ok", false))
		var ok2 := bool(PubHooks.begin(w, jana, "pub_visit").get("ok", false))
		check(ok1 and ok2, "večer %d: oba v hospodě" % (i + 1))
		p.recs[jn]["planned"] = 5
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit"), 1.0, false)
		noted.append(int(p.recs[jn]["drink_gossip_day"]))
		PubHooks.finished(w, petr, ActionLibrary.get_action("pub_visit_sober"), 1.0, false)
	var r1 := _drinking_rumors(w)
	check(noted[0] == Pub.day_of(T(20, 18)) and noted[1] == noted[0] and noted[2] == noted[0]
		and noted[3] == Pub.day_of(T(23, 18)), "drb 1. a 4. večer (%s)" % str(noted))
	check(r1 - r0 >= 1 and r1 - r0 <= 2, "nových drbů o pití %d (≤ 2)" % (r1 - r0))

	section("Save / load v2")
	var snap: String = JSON.stringify(p.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo")
	p.recs.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)) and JSON.stringify(w.dynamics.pub.to_dict()) == snap, "hospoda v2 přežila uložení")
	w.queue_free()
	await get_tree().process_frame


## Ranní dopady stejné, ať se platí hotově, nebo na sekyru (Grok #722/5d).
func _rebound() -> void:
	section("Hotově vs. na sekyru: stejné dopady pití")
	var res := []
	for tab in [false, true]:
		var w := _world(97)
		var jana = _find(w, "Jana")
		var p = w.dynamics.pub
		var jn := String(jana.sim_name)
		jana.by_player = true
		_home(w.sims)
		clock.total_minutes = T(2, 18)
		if tab:
			p.rec(jn, true)["visits"] = Pub.TAB_MIN_VISITS
			w.lot.adjust_funds(-int(w.lot.funds), clock.total_minutes, "test", "")
		check(bool(PubHooks.begin(w, jana, "pub_visit").get("ok", false)), "návštěva (%s)" % ("sekyra" if tab else "hotově"))
		p.recs[jn]["planned"] = 4
		PubHooks.finished(w, jana, ActionLibrary.get_action("pub_visit"), 1.0, false)
		var subs: Dictionary = jana.psy.subs._st("alcohol").duplicate(true)
		res.append({"alcohol": float(jana.mental.alcohol), "subs": JSON.stringify(subs), "tab": p.tab_of(jn),
			"prebral": jana.mood.has_moodlet("hospoda_prebral"), "sekyra": jana.mood.has_moodlet("hospoda_sekyra")})
		w.queue_free()
		await get_tree().process_frame
	check(is_equal_approx(float(res[0]["alcohol"]), float(res[1]["alcohol"])) and res[0]["subs"] == res[1]["subs"],
		"alkohol v krvi a Substances (chuť, tolerance, závislost) stejné: %.3f / %.3f" % [res[0]["alcohol"], res[1]["alcohol"]])
	check(bool(res[0]["prebral"]) and bool(res[1]["prebral"]), "kocovina čeká obě")
	check(int(res[0]["tab"]) == 0 and int(res[1]["tab"]) == 4 * Pub.BEER_PRICE and not bool(res[0]["sekyra"]) and bool(res[1]["sekyra"]),
		"rozdíl je jen v dluhu a pocitu z něj")
