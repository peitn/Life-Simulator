extends "res://tests/test_base.gd"
## GamblingLedger (scripts/sim/gambling.gd) + GamblingHooks: hazard se skutečnými penězi domácnosti.
## Jednotky: katalog, záporné očekávání (house edge), výše vkladu (závislost, honění ztrát, stropy), účetnictví
## (tajené prohry, honění, denní limit, neutrální záznamy v knize rozpočtu), odhalení, přiznání, sebevyloučení a
## relaps, blokace (dospělý, obsah), AI cesta ven, HUD, striktní snapshot + fuzz.
## Scéna se skutečným světem: server odmítá nesmysly, sázka hráčské postavy jde z rozpočtu, návyk se počítá právě
## jednou, prohra bolí, prázdný rozpočet zavře bránu AI, odhalení doma (vztah, křivda, partner), přiznání,
## rejstřík vyloučených blokuje sázky, obsah „závislosti“ vypnutý, HUD jen vlastníkovi, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_gambling.tscn
const Gambling := preload("res://scripts/sim/gambling.gd")
const GamblingHooks := preload("res://scripts/sim/gambling_hooks.gd")
const Bills := preload("res://scripts/sim/household_bills.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
var clock: Node
var settings: Node
var check_once_morning := true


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
	_units_edge()
	_units_stake()
	_units_bet()
	_units_reveal_exit()
	_units_ai_hud()
	_units_save()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_gambling")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


const CTX_OK := {"age": 30, "funds": 10000, "content": true}


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog akcí a texty")
	var g: Dictionary = ActionLibrary.get_action("gamble")
	check(not g.is_empty() and bool(g.get("gambling", false)) and String(g.get("content", "")) == "addiction"
		and String(g.get("substance", "")) == "gambling", "sázení: příznak gambling, obsah závislosti, behaviorální návyk")
	for k in ["confess_gambling", "self_exclude"]:
		var a: Dictionary = ActionLibrary.get_action(k)
		check(not a.is_empty() and bool(a.get("player_only", false)) and bool(a.get("gambling_exit", false))
			and String(a["object"]) == "" and String(a.get("content", "")) == "addiction",
			"akce %s (player_only, gambling_exit, bez cíle, obsah závislosti)" % k)
	var texts := {}
	for code in ["excluded", "day_cap", "no_money", "no_secret", "never_bet", "minor", "content"]:
		texts[Gambling.block_text(code)] = true
	check(texts.size() == 7 and not texts.has("Tohle teď nejde."), "každý kód blokace má vlastní text")
	check(Gambling.kr(-1234567) == "−1 234 567 kr" and Gambling.kr(500) == "+500 kr" and Gambling.kr(0) == "0 kr", "formát bilance")
	# Herní balanc: očekávání vkladu musí být záporné (hra sázení nikdy neodměňuje).
	var ev := Gambling.WIN_P * float(Gambling.WIN_MULT) + Gambling.BIG_P * float(Gambling.BIG_MULT) - 1.0
	check(ev < -0.05 and ev > -0.2, "teoretické očekávání vkladu %.3f (záporné, ~ −10 %%)" % ev)


# ------------------------------------------------------------------ house edge
func _units_edge() -> void:
	section("Výsledky: house edge, velké výhry, skoro-výhry")
	var g = Gambling.new()
	var w := Wallet.new(0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var staked := 0
	var paid := 0
	var n := 20000
	for i in n:
		w.funds = 1000   # vklad vždy 200 (základ; strop 25 % z 1000 = 250) při dep = 0
		var day := 10 + i / Gambling.DAY_BETS_MAX
		var r: Dictionary = g.bet("A", w, T(day, 12), 0.0, rng.randf(), rng.randf())
		if not bool(r.get("ok", false)):
			continue
		staked += int(r["stake"])
		paid += int(r["payout"])
	var ret := float(paid - staked) / float(maxi(1, staked))
	check(int(g.stats["bets"]) == n, "všech %d sázek proběhlo (denní limit hlídán)" % n, str(g.stats["bets"]))
	check(ret < -0.04 and ret > -0.17, "empirická návratnost %.3f (záporná, kolem −10 %%)" % ret)
	var bw := float(g.stats["big_wins"]) / float(n)
	var nm := float(g.stats["near_misses"]) / float(n)
	check(bw > 0.005 and bw < 0.02, "velké výhry vzácné (%.4f)" % bw)
	check(nm > 0.12 and nm < 0.24, "skoro-výhry ~30 %% proher (%.3f)" % nm)
	check(int(g.stats["wins"]) <= int(g.stats["bets"]) and int(g.stats["big_wins"]) <= int(g.stats["wins"]), "konzistence statistik")
	var net := int(g.rec("A")["net"])
	check(net == paid - staked, "čistá bilance osoby = výplaty − vklady (%d)" % net)


# ------------------------------------------------------------------ vklad
func _units_stake() -> void:
	section("Výše vkladu: závislost, honění ztrát, stropy")
	var g = Gambling.new()
	check(g.stake_for("A", 99, 0.0) == 0 and g.stake_for("A", 0, 1.0) == 0, "pod minimem nic")
	check(g.stake_for("A", 100000, 0.0) == Gambling.BASE_STAKE, "bez závislosti základní vklad %d" % Gambling.BASE_STAKE)
	check(g.stake_for("A", 100000, 1.0) == Gambling.BASE_STAKE + Gambling.DEP_STAKE, "plná závislost vklad navýší")
	check(g.stake_for("A", 400, 0.0) == Gambling.MIN_STAKE, "strop podílem rozpočtu, ale ne pod minimum")
	check(g.stake_for("A", 150, 0.0) == Gambling.MIN_STAKE and g.stake_for("A", 150, 1.0) == 112, "malý rozpočet: minimum / podíl", str(g.stake_for("A", 150, 1.0)))
	check(g.stake_for("A", 100000, NAN) == Gambling.BASE_STAKE and g.stake_for("A", 100000, INF) == Gambling.BASE_STAKE,
		"NaN / INF závislost = 0")
	var r := g.rec("A", true)
	r["chase"] = 6000
	var s0: int = g.stake_for("A", 100000, 0.0)
	var s1: int = g.stake_for("A", 100000, 0.8)
	check(s0 == Gambling.BASE_STAKE, "honění ztrát bez závislosti vklad nezvedá")
	check(absi(s1 - (Gambling.BASE_STAKE + 640 + 2400)) <= 1,
		"honění ztrát se závislostí vklad zvedá (%d)" % s1)
	r["chase"] = 100000
	check(g.stake_for("A", 1000000, 1.0) == Gambling.MAX_STAKE, "absolutní strop %d" % Gambling.MAX_STAKE)
	check(g.stake_for("A", 3000, 1.0) <= 3000 * 3 / 4, "při závislosti nejvýš 75 % rozpočtu")


# ------------------------------------------------------------------ účetnictví
func _units_bet() -> void:
	section("Sázka: peníze, tajená ztráta, honění, denní limit, soukromí v knize")
	var g = Gambling.new()
	var w := Wallet.new(10000)
	var r: Dictionary = g.bet("A", w, T(3, 20), 0.0, 0.99, 0.99)   # prohra (ne skoro-výhra)
	check(bool(r["ok"]) and String(r["outcome"]) == "loss" and not bool(r["near_miss"]) and w.funds == 10000 - 200,
		"prohra: vklad 200 zmizel z rozpočtu", str(r))
	check(g.hidden_of("A") == 200 and g.chase_of("A") == 200 and int(g.rec("A")["net"]) == -200, "tajená ztráta i honění = 200")
	r = g.bet("A", w, T(3, 21), 0.0, 0.99, 0.0)
	check(String(r["outcome"]) == "loss" and bool(r["near_miss"]), "skoro-výhra je prohra s příznakem")
	r = g.bet("A", w, T(3, 22), 0.0, Gambling.BIG_P + 0.01, 0.5)   # výhra 2×
	check(String(r["outcome"]) == "win" and int(r["payout"]) == 2 * int(r["stake"]), "výhra vrací 2× vklad")
	check(g.hidden_of("A") == 400 - int(r["stake"]) and g.chase_of("A") == g.hidden_of("A"), "výhra tajenou ztrátu i honění zmenší",
		"%d/%d" % [g.hidden_of("A"), g.chase_of("A")])
	r = g.bet("A", w, T(3, 23), 0.0, 0.0, 0.5)
	check(String(r["outcome"]) == "big" and int(r["payout"]) == Gambling.BIG_MULT * int(r["stake"]), "velká výhra 8×")
	check(g.hidden_of("A") == 0 and g.chase_of("A") == 0 and int(g.rec("A")["net"]) > 0, "po velké výhře nic tajeného ani k honění")
	var kinds_ok := true
	for e in w.log:
		if not (String(e[0]) in ["cash_out", "cash_in"]) or String(e[2]) != "":
			kinds_ok = false
	check(kinds_ok and w.log.size() == 6, "kniha rozpočtu: jen neutrální cash_out / cash_in bez jména", str(w.log))
	# denní limit
	for i in Gambling.DAY_BETS_MAX - 4:
		g.bet("A", w, T(3, 23, 10 + i), 0.0, 0.99, 0.99)
	check(g.bets_today("A", 3) == Gambling.DAY_BETS_MAX, "dnes %d vkladů" % Gambling.DAY_BETS_MAX)
	var f0 := w.funds
	r = g.bet("A", w, T(3, 23, 50), 0.0, 0.99, 0.99)
	check(not bool(r["ok"]) and String(r["reason"]) == "day_cap" and w.funds == f0, "nad denní limit: odmítnuto, peníze netknuté")
	check(g.command_block("A", "gamble", T(3, 23, 55), CTX_OK) == "day_cap", "blokace day_cap")
	check(g.bets_today("A", 4) == 0 and g.command_block("A", "gamble", T(4, 8), CTX_OK) == "", "další den znovu (líné přepnutí dne)")
	check(g.bets_today("A", 2) == 0, "zpětný chod času: jiný den = žádné dnešní vklady (nic se nevrací)")
	var empty := Wallet.new(50)
	r = g.bet("B", empty, T(4, 9), 1.0, 0.0, 0.0)
	check(not bool(r["ok"]) and String(r["reason"]) == "no_money" and empty.funds == 50 and g.rec("B").is_empty(),
		"bez peněz na minimální vklad nic (ani záznam)")
	check(g.command_block("B", "gamble", T(4, 9), {"age": 30, "funds": 99, "content": true}) == "no_money", "blokace no_money")
	check(g.command_block("B", "gamble", T(4, 9), {"age": 17, "funds": 9999, "content": true}) == "minor", "nezletilý: nikdy")
	check(g.command_block("B", "gamble", T(4, 9), {"age": 30, "funds": 9999, "content": false}) == "content", "obsah vypnutý")
	check(g.command_block("A>x", "gamble", T(4, 9), CTX_OK) == "unknown" and g.command_block("A", "drink", T(4, 9), CTX_OK) == "unknown",
		"neplatné jméno / cizí akce")
	# Týdenní bilance se přepne v pondělí.
	var wk := int(g.rec("A")["week_net"])
	g.bet("A", w, T(8, 10), 0.0, 0.99, 0.99)
	check(int(g.rec("A")["week_net"]) == -200 and wk != -200, "nový týden (pondělí): týdenní bilance od nuly")


# ------------------------------------------------------------------ odhalení, přiznání, vyloučení, relaps
func _units_reveal_exit() -> void:
	section("Odhalení, přiznání, sebevyloučení, relaps")
	var g = Gambling.new()
	var w := Wallet.new(100000)
	check(g.reveal_chance("A", 5000, true) == 0.0, "kdo nesázel, nemá co odhalit")
	g.bet("A", w, T(2, 20), 0.0, 0.99, 0.99)
	check(g.hidden_of("A") < Gambling.REVEAL_MIN and g.reveal_chance("A", 5000, true) == 0.0, "malá ztráta pod prahem")
	g.rec("A")["hidden"] = 2500
	var p1: float = g.reveal_chance("A", 5000, false)
	var p2: float = g.reveal_chance("A", 5000, true)
	g.rec("A")["hidden"] = 50000
	var p3: float = g.reveal_chance("A", 5000, true)
	check(p1 > Gambling.REVEAL_BASE_P and p2 > p1 and p3 > p2 and p3 <= 0.75, "šance roste s výší a s účty po splatnosti (%.2f / %.2f / %.2f)" % [p1, p2, p3])
	g.rec("A")["chase"] = 3000
	check(g.reveal("A") == 50000 and g.hidden_of("A") == 0 and g.chase_of("A") == 3000 and int(g.rec("A")["reveals"]) == 1,
		"odhalení vynuluje tajené, honění zůstává v hlavě")
	check(g.reveal("A") == 0 and g.confess("A") == 0, "není co odhalit ani přiznat")
	check(g.command_block("A", "confess_gambling", T(3), CTX_OK) == "no_secret", "přiznání bez tajemství nejde")
	g.rec("A")["hidden"] = 1200
	check(g.command_block("A", "confess_gambling", T(3), CTX_OK) == "", "s tajemstvím jde")
	check(g.confess("A") == 1200 and g.hidden_of("A") == 0 and int(g.rec("A")["confessions"]) == 1, "přiznání")
	check(g.command_block("Z", "self_exclude", T(3), CTX_OK) == "never_bet" and not g.self_exclude("Z", T(3)), "kdo nesázel, nevylučuje se")
	check(g.self_exclude("A", T(3)) and g.excluded("A", 3) and g.excluded("A", 3 + Gambling.EXCLUDE_DAYS) and not g.excluded("A", 4 + Gambling.EXCLUDE_DAYS),
		"vyloučení na %d dní" % Gambling.EXCLUDE_DAYS)
	check(g.chase_of("A") == 0, "rozhodnutí přestat: honění se odepíše")
	check(not g.self_exclude("A", T(5)) and g.command_block("A", "self_exclude", T(5), CTX_OK) == "excluded", "podruhé během vyloučení ne")
	var f0 := w.funds
	var r: Dictionary = g.bet("A", w, T(10), 1.0, 0.0, 0.0)
	check(not bool(r["ok"]) and String(r["reason"]) == "excluded" and w.funds == f0, "v rejstříku nelze vsadit, peníze netknuté")
	var end := 3 + Gambling.EXCLUDE_DAYS
	r = g.bet("A", w, T(end + 5), 1.0, 0.99, 0.99)
	check(bool(r["ok"]) and bool(r["relapse"]) and int(g.rec("A")["relapses"]) == 1, "první sázka po vyloučení = relaps")
	r = g.bet("A", w, T(end + 6), 1.0, 0.99, 0.99)
	check(not bool(r["relapse"]), "relaps se počítá jednou")
	var gd = Gambling.new()
	gd.bet("C", w, T(5, 10), 0.0, 0.99, 0.99)
	gd.rec("C")["chase"] = 1000
	gd.chase_decay("C", 5)
	var c_same: int = gd.chase_of("C")
	gd.chase_decay("C", 6)
	gd.chase_decay("C", 7)
	check(c_same == 1000 and gd.chase_of("C") == 722, "honění slábne jen ve dnech bez sázky (1000 → 850 → 722)", str(gd.chase_of("C")))
	var g2 = Gambling.new()
	g2.bet("B", w, T(1), 0.0, 0.99, 0.99)
	g2.self_exclude("B", T(1))
	r = g2.bet("B", w, T(2 + Gambling.EXCLUDE_DAYS + Gambling.RELAPSE_WINDOW + 1), 0.0, 0.99, 0.99)
	check(bool(r["ok"]) and not bool(r["relapse"]), "po uplynutí okna už ne relaps")


# ------------------------------------------------------------------ AI a HUD
func _units_ai_hud() -> void:
	section("AI cesta ven a HUD")
	var g = Gambling.new()
	var w := Wallet.new(100000)
	check(g.ai_choice("A", {"honesty": 1.0, "roll": 0.0, "roll2": 0.0, "dep": 1.0}, T(2)) == "", "kdo nesázel, nic")
	g.bet("A", w, T(2, 8), 0.5, 0.99, 0.99)
	g.rec("A")["hidden"] = 5000
	check(g.ai_choice("A", {"honesty": 0.3, "roll": 0.0, "roll2": 1.0, "dep": 0.6}, T(2)) == "", "nepoctivý se nepřizná")
	check(g.ai_choice("A", {"honesty": 1.0, "roll": 0.0, "roll2": 1.0, "dep": 0.6}, T(2)) == "", "nejvýš jedno rozhodnutí za den")
	check(g.ai_choice("A", {"honesty": 0.9, "roll": 0.1, "roll2": 1.0, "dep": 0.6}, T(3)) == "confess_gambling", "poctivý se přizná (velká tajená ztráta)")
	g.confess("A")
	check(g.ai_choice("A", {"honesty": 0.9, "roll": 1.0, "roll2": 0.05, "dep": 0.2}, T(4)) == "", "slabá závislost: rejstřík ne")
	check(g.ai_choice("A", {"honesty": 0.9, "roll": 1.0, "roll2": 0.05, "dep": 0.6, "barrier": 1.0}, T(5)) == "", "deprese (bariéra 1) brzdí")
	check(g.ai_choice("A", {"honesty": 0.9, "roll": 1.0, "roll2": 0.05, "dep": 0.6, "impulsive": 0.0}, T(6)) == "self_exclude",
		"po přiznání se závislostí: rejstřík")
	check(g.private_lines("Z", T(6)).is_empty(), "HUD: kdo nesázel, nic")
	g.rec("A")["hidden"] = 1500
	g.rec("A")["chase"] = 900
	var hl := "\n".join(g.private_lines("A", T(6)))
	check(hl.find("Sázení:") >= 0 and hl.find("1 500 kr") >= 0 and hl.find("vyhrát zpátky 900 kr") >= 0, "HUD: bilance, tajené, honění", hl)
	check(hl.find("%") < 0 and hl.find("kurz") < 0, "HUD: žádné kurzy ani pravděpodobnosti")
	g.self_exclude("A", T(6))
	hl = "\n".join(g.private_lines("A", T(6)))
	check(hl.find("Rejstřík vyloučených: ještě %d dní" % (Gambling.EXCLUDE_DAYS + 1)) >= 0 and hl.find("zpátky") < 0, "HUD: rejstřík", hl)
	hl = "\n".join(g.private_lines("A", T(6 + Gambling.EXCLUDE_DAYS + 3)))
	check(hl.find("nejkřehčí") >= 0, "HUD: po skončení vyloučení varování")


# ------------------------------------------------------------------ save
func _units_save() -> void:
	section("Ukládání: round-trip, striktní snímek, fuzz")
	var g = Gambling.new()
	var w := Wallet.new(100000)
	for i in 6:
		g.bet("A", w, T(2, 10 + i), 0.4, float(i) / 6.0, 0.2)
	g.bet("Bára Nová", w, T(2, 18), 0.0, 0.99, 0.99)
	g.self_exclude("Bára Nová", T(2))
	var d: Dictionary = g.to_dict()
	check(Gambling.validate_snapshot(d), "vlastní snímek je platný")
	var js: Variant = JSON.parse_string(JSON.stringify(d))
	check(Gambling.validate_snapshot(js), "platný i po JSON (int → float)")
	var g2 = Gambling.new()
	g2.from_dict(js)
	check(g2.load_note == "" and JSON.stringify(g2.to_dict()) == JSON.stringify(d), "round-trip beze změny")
	g2.from_dict({})
	check(g2.load_note == "" and g2.people.is_empty(), "prázdná sekce = čistý start")
	var bad := []
	var x: Dictionary
	x = d.duplicate(true); x["extra"] = 1; bad.append(x)
	x = d.duplicate(true); x.erase("stats"); bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["hidden"] = -1; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["wins"] = 999; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["big"] = int(x["people"]["A"]["wins"]) + 1; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["day_bets"] = Gambling.DAY_BETS_MAX + 1; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["net"] = NAN; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["chase"] = 1.5; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["exclude_until"] = "zítra"; bad.append(x)
	x = d.duplicate(true); x["people"]["A"]["foo"] = 0; bad.append(x)
	x = d.duplicate(true); x["people"]["A>B"] = x["people"]["A"].duplicate(); bad.append(x)
	x = d.duplicate(true); x["people"][""] = x["people"]["A"].duplicate(); bad.append(x)
	x = d.duplicate(true); x["people"]["A"] = []; bad.append(x)
	x = d.duplicate(true); x["stats"]["bets"] = -5; bad.append(x)
	x = d.duplicate(true); x["stats"]["nope"] = 1; bad.append(x)
	x = d.duplicate(true); x["version"] = 0; bad.append(x)
	x = d.duplicate(true)
	for i in Gambling.MAX_PEOPLE + 1:
		x["people"]["P%d" % i] = d["people"]["A"].duplicate()
	bad.append(x)
	var all_rej := true
	for b in bad:
		if Gambling.validate_snapshot(b):
			all_rej = false
		var g3 = Gambling.new()
		g3.bet("Keep", w, T(1), 0.0, 0.99, 0.99)
		g3.from_dict(b)
		if g3.load_note != "invalid" or not g3.people.is_empty():
			all_rej = false
	check(all_rej, "%d vadných variant odmítnuto, nic se nenačte" % bad.size())
	var fut := d.duplicate(true)
	fut["version"] = Gambling.VERSION + 1
	var g4 = Gambling.new()
	g4.from_dict(fut)
	check(g4.load_note == "future_version" and g4.people.is_empty(), "budoucí verze sekce se zahodí")
	g4.from_dict("nesmysl")
	check(g4.load_note == "type", "jiný typ se zahodí")
	# Fuzz: náhodné mutace nikdy nespadnou; buď platné, nebo odmítnuté beze stopy.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var vals: Array = [null, -1, 0, 1, 2.5, NAN, INF, -1.0e20, "x", [], {}, true, 2000000001]
	var ok := true
	var accepted := 0
	for i in 300:
		var m: Dictionary = d.duplicate(true)
		var pk: Array = m["people"].keys()
		var who: String = pk[rng.randi() % pk.size()]
		var keys: Array = Gambling.REC_KEYS
		m["people"][who][keys[rng.randi() % keys.size()]] = vals[rng.randi() % vals.size()]
		var g5 = Gambling.new()
		g5.from_dict(m)
		if Gambling.validate_snapshot(m):
			accepted += 1
			if g5.load_note != "" or not Gambling.validate_snapshot(g5.to_dict()):
				ok = false
		elif g5.load_note != "invalid" or not g5.people.is_empty():
			ok = false
	check(ok, "fuzz 300 mutací: platné se načtou a zůstanou platné, ostatní odmítnuty (přijato %d)" % accepted)


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)   # úterý 9:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "GamblingWorld%d" % seed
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
	section("Scéna: domácnost s rozpočtem a sázkařkou")
	var w := _world(53, "user://test-gambling-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr")
	if jana == null or petr == null:
		return
	var g = w.dynamics.gambling
	var b = w.dynamics.bills
	check(g != null and g.get_script() == Gambling and w.gambling_active(), "HouseholdDynamics.gambling, hazard zapnutý s účty")
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	w.bills_ai = false
	w.gambling_ai = false
	w.careers_enabled = false
	for s in w.sims:
		b.ai_day[String(s.sim_name)] = 2
		var c = w.dynamics.career
		if c.jobs.has(s.sim_name):
			c.jobs[s.sim_name]["ai_day"] = 2
			c.jobs[s.sim_name]["ai_pick"] = ""
	# Jana má k sázení sklon (zvyk + náchylnost → výchozí závislost).
	jana.psy.subs.configure({"gambling": 0.7}, 0.6, false)
	var dep0: float = jana.psy.subs.dependence("gambling")
	check(dep0 > 0.2, "Jana: návyk na sázení (%.2f)" % dep0)
	w.lot.adjust_funds(30000 - int(w.lot.funds), clock.total_minutes, "test", "")

	section("Server odmítá nesmysly")
	check(w.net.handle_command(0, String(jana.name), "confess_gambling", "") == Gambling.block_text("no_secret"), "Jana nemá co přiznávat")
	check(w.net.handle_command(0, String(petr.name), "self_exclude", "") == petr.gendered(Gambling.block_text("never_bet")), "Petr nikdy nesázel")
	check(w.net.handle_command(0, String(jana.name), "gamble", "x") != "", "sázka s cílem odmítnuta")

	section("Sázka hráčské postavy jde z rozpočtu")
	var f0 := int(w.lot.funds)
	var uses0: int = jana.psy.subs.uses_today("gambling", clock.total_minutes)
	check(w.net.handle_command(0, String(jana.name), "gamble", "") == "", "Jana jde sázet")
	check(_finish_action(jana, "gamble"), "sázka doběhla")
	var rec: Dictionary = g.rec(String(jana.sim_name))
	check(not rec.is_empty() and int(rec["bets"]) == 1, "jedna sázka v knize hazardu")
	var bal := int(w.lot.funds) - f0
	var groceries := 0
	for e in w.lot.ledger:
		if String(e["kind"]) == "groceries" and float(e["t"]) >= T(2, 9):
			groceries += int(e["amount"])
	check(bal - groceries == int(rec["net"]), "rozpočet se změnil přesně o bilanci sázky (%d)" % int(rec["net"]))
	var neutral := true
	for e in w.lot.ledger:
		if String(e["kind"]) in ["cash_out", "cash_in"] and String(e["by"]) != "":
			neutral = false
	check(neutral, "v knize rozpočtu bez jména (doma nikdo neví, kam peníze šly)")
	check(jana.psy.subs.uses_today("gambling", clock.total_minutes) == uses0 + 1, "návyk se započetl právě jednou")

	section("Série sázek: prohry bolí, honění, skoro-výhry")
	var saw_loss := false
	var saw_chase := false
	for i in 7:
		var before := int(g.rec(String(jana.sim_name))["bets"])
		jana.mood.remove_moodlet("sazka_prohra")
		var played: bool = GamblingHooks.finished(w, jana, false)
		if not played:
			break
		var r2: Dictionary = g.rec(String(jana.sim_name))
		if int(r2["net"]) < 0 and jana.mood.has_moodlet("sazka_prohra"):
			saw_loss = true
		if int(r2["chase"]) > 0:
			saw_chase = true
		check(int(r2["bets"]) == before + 1, "sázka %d zapsána" % (i + 2))
	check(saw_loss, "prohra přinesla moodlet „Zase jsem prohrál(a)“")
	check(saw_chase or int(g.rec(String(jana.sim_name))["net"]) >= 0, "po prohrách je co honit")
	check(not GamblingHooks.finished(w, jana, false), "denní limit vkladů: devátá sázka už ne")
	check(w.net.handle_command(0, String(jana.name), "gamble", "") == jana.gendered(Gambling.block_text("day_cap")), "server: limit vyčerpán")

	section("Prázdný rozpočet zavře bránu sázení")
	clock.total_minutes = T(3, 9)
	jana.psy.subs._st("gambling")["craving"] = 0.9
	check(float(jana.psyche_gate("substance:gambling")) > 0.0, "s penězi a chutí je brána otevřená")
	w.lot.adjust_funds(-int(w.lot.funds), clock.total_minutes, "test", "")
	check(float(jana.psyche_gate("substance:gambling")) == 0.0, "bez peněz brána zavřená (AI ani HUD sázku nenabídnou)")
	check(w.net.handle_command(0, String(jana.name), "gamble", "") == Gambling.block_text("no_money"), "server: není z čeho")

	section("Odhalení doma")
	w.lot.adjust_funds(20000, clock.total_minutes, "test", "")
	g.rec(String(jana.sim_name))["hidden"] = 6000
	var today: int = Gambling.day_of(clock.total_minutes)
	b.add_bill("rent", 3200, today - 9, today - 2)   # nájem po splatnosti → šance vyšší
	var rel0 := float(petr.relationships.get(String(jana.sim_name), 0.0))
	var grudge0: float = petr.ledger.grudge(String(jana.sim_name))
	for s in [jana, petr]:
		if s.away:
			s._come_back()
	var revealed := false
	check_once_morning = true
	for dd in range(0, 30):
		clock.total_minutes = T(today + dd, 10)
		GamblingHooks.tick(w)
		check_once_morning = check_once_morning and g.hidden_of(String(jana.sim_name)) == 6000
		clock.total_minutes = T(today + dd, 19)
		GamblingHooks.tick(w)
		if g.hidden_of(String(jana.sim_name)) == 0:
			revealed = true
			break
	check(check_once_morning, "ráno se nic neodhaluje (denní kontrola běží večer, kdy jsou lidé doma)")
	check(revealed and int(g.rec(String(jana.sim_name))["reveals"]) == 1, "tajená ztráta vyšla najevo (večer)")
	check(petr.mood.has_moodlet("sazky_tajil_" + String(jana.name)), "Petr ví, že Jana potají prosázela peníze")
	check(float(petr.relationships.get(String(jana.sim_name), 0.0)) < rel0 and petr.ledger.grudge(String(jana.sim_name)) > grudge0,
		"vztah dolů, křivda nahoru")
	check(jana.mood.has_moodlet("sazky_odhaleno"), "Jana: stud, že se to provalilo")

	section("Přiznání a rejstřík vyloučených")
	g.rec(String(jana.sim_name))["hidden"] = 2000
	var grudge1: float = petr.ledger.grudge(String(jana.sim_name))
	check(w.net.handle_command(0, String(jana.name), "confess_gambling", "") == "", "Jana se přizná")
	check(_finish_action(jana, "confess_gambling"), "přiznání doběhlo")
	check(g.hidden_of(String(jana.sim_name)) == 0 and jana.mood.has_moodlet("sazky_priznano"), "už nic netají")
	var heard := []
	for x in w.sims:
		if x != jana and x.mood.has_moodlet("sazky_priznani_" + String(jana.name)):
			heard.append(x)
	check(not heard.is_empty(), "přiznání slyšel někdo blízký (%d)" % heard.size())
	if heard.has(petr):
		check(petr.ledger.grudge(String(jana.sim_name)) > grudge1, "přiznání bolí taky (míň)")
	var mastery0 := float(jana.mental.mastery)
	check(w.net.handle_command(0, String(jana.name), "self_exclude", "") == "", "Jana se zapíše do rejstříku")
	check(_finish_action(jana, "self_exclude"), "zápis doběhl")
	var dnow: int = Gambling.day_of(clock.total_minutes)
	check(g.excluded(String(jana.sim_name), dnow) and jana.mood.has_moodlet("sazky_vylouceni") and (float(jana.mental.mastery) > mastery0 or mastery0 >= 0.98),
		"vyloučena, první krok, pocit kontroly")
	check(float(jana.psyche_gate("substance:gambling")) == 0.0, "v rejstříku AI sázku nevybere")
	check(w.net.handle_command(0, String(jana.name), "gamble", "") == jana.gendered(Gambling.block_text("excluded")), "server: v rejstříku nelze")
	var bets_ex := int(g.rec(String(jana.sim_name))["bets"])
	jana.command(ActionLibrary.get_action("gamble"), null)
	for i in 60:
		clock.advance(1.0)
	check(int(g.rec(String(jana.sim_name))["bets"]) == bets_ex, "ani přímý příkaz obcházející server nevsadí")

	section("HUD jen vlastníkovi")
	var jl := "\n".join(w.relationship_lines(jana))
	var pl := "\n".join(w.relationship_lines(petr))
	check(jl.find("Sázení:") >= 0 and jl.find("Rejstřík vyloučených") >= 0 and pl.find("Sázení:") < 0, "Jana vidí svou bilanci, Petr ne")

	section("Obsah „závislosti“ vypnutý")
	settings.set_value("addiction", false, false)
	var rc: String = w.net.handle_command(0, String(jana.name), "confess_gambling", "")
	check(rc != "", "server akci odmítne", rc)
	check(GamblingHooks.command_block(w, jana, "gamble") == "content", "blokace content")
	check(GamblingHooks.ai_choice(w, jana) == "", "AI cesta ven mlčí")
	settings.set_value("addiction", true, false)

	section("Save / load")
	var snap: String = JSON.stringify(g.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	g.people.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.gambling.to_dict()) == snap, "stav hazardu přežil uložení beze změny")

	section("Výkon")
	clock.total_minutes = T(Gambling.day_of(clock.total_minutes), 20)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		w.dynamics.gambling.set_meta("day", -1000000)
		GamblingHooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 3.0, "denní krok hazardu je levný (%.3f ms)" % per_ms)
	w.queue_free()
	await get_tree().process_frame
