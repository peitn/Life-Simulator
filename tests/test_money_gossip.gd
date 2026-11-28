extends "res://tests/test_base.gd"
## Drby z peněžních tajemství (28. 11. 2026): GossipNetwork druhy gambling / dirty_money / police,
## svědci z GamblingHooks / HustleHooks._on_learn, přiznání drb nezakládá, nastavení obsahu (závislosti),
## replika bez detailu, drb dorazivší domů může tajemství provalit (rumor_tip přes main._apply_gossip_event),
## snapshot savu, žádné smyšlené peněžní drby, výkon.
## Spuštění: godot_run scene=res://tests/test_money_gossip.tscn
const GossipNetwork := preload("res://scripts/sim/gossip_network.gd")
const Gambling := preload("res://scripts/sim/gambling.gd")
const GamblingHooks := preload("res://scripts/sim/gambling_hooks.gd")
const Hustle := preload("res://scripts/sim/hustle.gd")
const HustleHooks := preload("res://scripts/sim/hustle_hooks.gd")
const SimAgent := preload("res://scripts/sim/sim_agent.gd")
const Main := preload("res://main.gd")
const NEW_KINDS := ["gambling", "dirty_money", "police"]
const ON := {"mental_health": true, "addiction": true}
const NO_ADDICTION := {"mental_health": true, "addiction": false}
var clock: Node
var settings: Node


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
	_units_observe()
	_units_share_and_save()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_money_gossip")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


static func P(key: String, honesty := 0.5, extra := 0.5, rel := {}, grudge := {}) -> Dictionary:
	return {"key": key, "honesty": honesty, "extraversion": extra, "agreeableness": 0.5, "stigma": 0.0,
		"rel": rel, "grudge": grudge}


# ------------------------------------------------------------------ katalog
func _units_catalog() -> void:
	section("Katalog peněžních drbů")
	var ok := true
	for k in NEW_KINDS:
		var d: Dictionary = GossipNetwork.KINDS.get(k, {})
		ok = ok and not d.is_empty() and bool(d["neg"]) and not bool(d["fab"]) and not bool(d["about_listener"]) \
			and not bool(d.get("news", false)) and float(d["sev"]) > 0.0 and float(d["sev"]) <= 1.0
	check(ok, "gambling / dirty_money / police: záporné, pravdivé (nejdou smyslet), ne o posluchači")
	check(String(GossipNetwork.KINDS["gambling"]["content"]) == "addiction", "hazard = závislost → řídí ho nastavení obsahu")
	check(String(GossipNetwork.KINDS["dirty_money"]["content"]) == "" and String(GossipNetwork.KINDS["police"]["content"]) == "",
		"kšefty a policie bez obsahové brány")
	check(GossipNetwork.MONEY_SECRET_KINDS == NEW_KINDS, "MONEY_SECRET_KINDS = tři nové druhy")
	var line_ok := true
	for k in NEW_KINDS:
		line_ok = line_ok and String(GossipNetwork.KINDS[k]["line"]).count("%s") == 1
	check(line_ok, "každá replika má právě jedno jméno")
	var g: String = String(GossipNetwork.KINDS["gambling"]["line"]).to_lower()
	check(g.find("sáz") < 0 and g.find("hazard") < 0 and g.find("automat") < 0 and g.find("kasin") < 0,
		"replika o hazardu nahlas neříká detail (v MP ji slyší všichni)")
	check(GossipNetwork.KINDS["police"]["sev"] > GossipNetwork.KINDS["dirty_money"]["sev"], "policie váží víc než kšefty")


# ------------------------------------------------------------------ svědectví
func _units_observe() -> void:
	section("Svědectví a nastavení obsahu")
	var net := GossipNetwork.new(7)
	net.set_name("jana", "Jana Nováková", "f")
	net.set_name("petr", "Petr Novák", "m")
	check(net.observe("petr", "jana", "gambling", T(2), NO_ADDICTION) == 0, "vypnuté závislosti: drb o sázkách nevznikne")
	check(net.rumors.is_empty(), "nic se nezapsalo")
	var rg := net.observe("petr", "jana", "gambling", T(2), ON)
	check(rg > 0 and bool(net.rumors[rg]["truth"]) and String(net.rumors[rg]["origin"]) == "petr", "zapnuté: pravdivý drb, původce svědek")
	check(is_equal_approx(net.belief("petr", rg), 1.0) and String(net.know["petr"][rg]["from"]) == "", "svědek věří naplno, viděl sám")
	check(net.observe("petr", "jana", "gambling", T(2, 12), ON) == rg and net.rumors.size() == 1, "stejný den: bez duplikátu")
	var rd := net.observe("petr", "jana", "dirty_money", T(2), ON)
	var rp := net.observe("petr", "jana", "police", T(2), NO_ADDICTION)
	check(rd > 0 and rp > 0 and rd != rp, "kšefty i policie vznikají i bez závislostí")
	check(net.observe("jana", "jana", "police", T(2), ON) == 0, "sám o sobě drb ne")
	var line := net.line_for(rg)
	check(line.begins_with("Jana ") and line.find("Nováková") < 0, "replika jen s křestním jménem: %s" % line)
	check(net.line_for(rp).find("Jana") >= 0, "replika o policii: %s" % net.line_for(rp))
	net.set_name("eva", "Eva Malá", "f")
	net.share(P("petr", 0.1, 1.0, {"eva": 60.0}, {"jana": 80.0}), P("eva", 0.5, 0.5, {"petr": 60.0}), T(2, 15), ON)
	check(net.rumors.size() == 3, "sdílení nezakládá nové drby")


# ------------------------------------------------------------------ šíření a save
func _units_share_and_save() -> void:
	section("Šíření: obsah a smyšlené drby")
	var net := GossipNetwork.new(11)
	for k in ["a", "b", "c", "d"]:
		net.set_name(k, k.to_upper() + " Test", "m")
	net.observe("a", "b", "gambling", T(1), ON)
	var told_off := 0
	for i in 60:
		var ev: Array = net.share(P("a", 0.0, 1.0, {"c": 90.0}, {"b": 100.0}), P("c", 0.2, 0.5, {"a": 90.0}), T(1, 10) + i, NO_ADDICTION)
		for e in ev:
			if String(e["kind"]) == "gambling":
				told_off += 1
	check(told_off == 0, "s vypnutými závislostmi se drb o sázkách nešíří")
	var told_on := 0
	var neg_ok := true
	for i in 60:
		var ev2: Array = net.share(P("a", 0.0, 1.0, {"c": 90.0}, {"b": 100.0}), P("c", 0.2, 0.5, {"a": 90.0}), T(2, 10) + i, ON)
		for e in ev2:
			if String(e["kind"]) == "gambling":
				told_on += 1
				neg_ok = neg_ok and float(e["delta_rel"]) < 0.0 and float(e["belief"]) > 0.0
	check(told_on == 1, "zapnuté: drb se donese, jednou (told)")
	check(neg_ok, "drb o sázkách posluchači ubere na vztahu k subjektu")
	var fab := GossipNetwork.new(5)
	for k in ["x", "y", "z"]:
		fab.set_name(k, k.to_upper() + " Fab", "f")
	var bad := 0
	var made := 0
	for i in 400:
		var ev3: Array = fab.share(P("x", 0.0, 1.0, {"z": 80.0, "y": -90.0}, {"y": 100.0}), P("z", 0.3, 0.5, {"x": 80.0}), T(3) + i * 30.0, ON)
		for e in ev3:
			if bool(e["fabricated"]):
				made += 1
				if NEW_KINDS.has(String(e["kind"])):
					bad += 1
	check(made > 0 and bad == 0, "smyšlených %d, žádné peněžní (pravdivé jen ze svědectví)" % made)

	section("Snapshot savu s novými druhy")
	var d := net.to_dict()
	check(GossipNetwork.validate_snapshot(d), "snapshot s gambling projde validací")
	var back := GossipNetwork.new(99)
	check(back.from_dict(bytes_to_var(var_to_bytes(d))), "binární round-trip (jako uložení) se načte")
	check(_same(back, net), "round-trip zachová drby")
	var hostile = bytes_to_var(var_to_bytes(d))
	hostile["rumors"][0]["kind"] = "gambling_x"
	check(not GossipNetwork.validate_snapshot(hostile), "neznámý druh odmítnut")
	var hostile2 = bytes_to_var(var_to_bytes(d))
	hostile2["rumors"][0]["kind"] = 12
	check(not GossipNetwork.validate_snapshot(hostile2), "druh jiného typu odmítnut")


func _same(a, b) -> bool:
	if a.rumors.size() != b.rumors.size():
		return false
	for rid in a.rumors:
		if not b.rumors.has(rid) or String(a.rumors[rid]["kind"]) != String(b.rumors[rid]["kind"]):
			return false
	return true


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 19)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "MoneyGossipWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": true, "bills": true,
		"save_directory": "user://test-money-gossip-%d" % OS.get_process_id()}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		n += 1
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _known(w, who, subject, kind: String) -> int:
	var k: String = SimAgent.memory_key(who)
	var sk: String = SimAgent.memory_key(subject)
	for rid in w.gossip.know.get(k, {}):
		var r: Dictionary = w.gossip.rumors.get(rid, {})
		if not r.is_empty() and String(r["subject"]) == sk and String(r["kind"]) == kind:
			return int(rid)
	return 0


func _shared(w, teller, listener, subject, rid: int, kind: String) -> void:
	w._apply_gossip_event({"type": "shared", "teller": SimAgent.memory_key(teller), "listener": SimAgent.memory_key(listener),
		"rid": rid, "subject": SimAgent.memory_key(subject), "kind": kind, "fabricated": false, "truth": true,
		"belief": 1.0, "belief_gain": 0.0, "delta_rel": 0.0, "bond": 0.0}, float(clock.total_minutes))


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(83)
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null and w.gossip != null, "Jana, Petr, GossipNetwork")
	if jana == null or petr == null or w.gossip == null:
		return
	w.bills_ai = false
	w.gambling_ai = false
	w.hustle_ai = false
	w.careers_enabled = false
	for s in w.sims:
		if s.away:
			s._come_back()
		s.command({"id": "cancel"}, null)
	var jn := String(jana.sim_name)
	var g = w.dynamics.gambling
	var h = w.dynamics.hustle
	check(g != null and h != null, "hazard i kšefty v HouseholdDynamics")
	if g == null or h == null:
		return
	var now := float(clock.total_minutes)

	section("Přiznání drb nezakládá")
	var r1: int = w.gossip.rumors.size()
	g.rec(jn, true)["hidden"] = 2000
	GamblingHooks._on_learn(w, jana, g.confess(jn), true, now)
	h.ensure(jn)
	h.people[jn]["hidden"] = 600
	HustleHooks._on_learn(w, jana, h.confess(jn), "confess", now)
	check(w.gossip.rumors.size() == r1, "po přiznání sázek i kšeftů žádný nový drb")
	check(petr.mood.has_moodlet("sazky_priznani_" + String(jana.name)), "přiznání Petr slyšel")

	section("Vypnuté závislosti: odhalení sázek drb nezaloží")
	settings.set_value("addiction", false, false)
	g.rec(jn, true)["hidden"] = 2000
	var r2: int = w.gossip.rumors.size()
	GamblingHooks._on_learn(w, jana, g.reveal(jn), false, now)
	check(w.gossip.rumors.size() == r2 and _known(w, petr, jana, "gambling") == 0, "bez drbu o sázkách")
	check(petr.mood.has_moodlet("sazky_tajil_" + String(jana.name)), "Petr se to ale dozvěděl (jen se o tom nedrbe)")
	settings.reset()
	settings.persist = false

	section("Odhalení → svědci drbu")
	var r0: int = w.gossip.rumors.size()
	var id0: int = int(w.gossip._next_id)
	g.rec(jn, true)["hidden"] = 3000
	GamblingHooks._on_learn(w, jana, g.reveal(jn), false, now)
	var rid_g := _known(w, petr, jana, "gambling")
	check(rid_g > 0 and String(w.gossip.know[SimAgent.memory_key(petr)][rid_g]["from"]) == "", "Petr přišel na sázky → je svědek")
	h.ensure(jn)
	h.people[jn]["hidden"] = 800
	HustleHooks._on_learn(w, jana, h.reveal(jn), "revealed", now)
	check(_known(w, petr, jana, "dirty_money") > 0, "odhalený kšeft → drb dirty_money")
	HustleHooks._on_learn(w, jana, 0, "caught", now)
	check(_known(w, petr, jana, "police") > 0, "dopis z policie → drb police")
	var kinds_ok := true
	for rid_n in w.gossip.rumors:
		if int(rid_n) >= id0 and w.gossip.rumors[rid_n]["subject"] == SimAgent.memory_key(jana) and not NEW_KINDS.has(String(w.gossip.rumors[rid_n]["kind"])):
			kinds_ok = false
	check(w.gossip.rumors.size() - r0 >= 3 and kinds_ok, "nové drby jen peněžní (%d → %d)" % [r0, w.gossip.rumors.size()])

	section("rumor_tip: brány")
	g.rec(jn, true)["hidden"] = 3000
	check(not GamblingHooks.rumor_tip(w, petr, jana, 0.0), "víra 0 → nic")
	check(not GamblingHooks.rumor_tip(w, jana, jana, 1.0), "sama sobě ne")
	check(not GamblingHooks.rumor_tip(w, petr, jana, NAN), "NaN víra → nic")
	jana.away = true
	check(not GamblingHooks.rumor_tip(w, petr, jana, 1.0), "subjekt pryč → nic")
	jana.away = false
	petr.away = true
	check(not GamblingHooks.rumor_tip(w, petr, jana, 1.0), "posluchač pryč (není doma) → nic")
	petr.away = false
	g.rec(jn)["hidden"] = Gambling.REVEAL_MIN - 1
	check(not GamblingHooks.rumor_tip(w, petr, jana, 1.0), "drobná ztráta pod prahem → nic")
	h.people[jn]["hidden"] = Hustle.MIN_SECRET - 1
	check(not HustleHooks.rumor_tip(w, petr, jana, 1.0), "drobný tajný příjem pod prahem → nic")
	check(g.hidden_of(jn) == Gambling.REVEAL_MIN - 1 and h.hidden_of(jn) == Hustle.MIN_SECRET - 1, "brány nic nezměnily")

	section("rumor_tip: rozložení (víra 0,6 → ~30 %)")
	var hits := 0
	var trials := 200
	for i in trials:
		g.rec(jn)["hidden"] = 3000
		if GamblingHooks.rumor_tip(w, petr, jana, 0.6):
			hits += 1
	var frac := float(hits) / float(trials)
	check(frac > 0.2 and frac < 0.4, "provalí se %.0f %% případů" % (frac * 100.0))
	g.rec(jn)["hidden"] = 3000
	var tipped := false
	for i in 40:
		if GamblingHooks.rumor_tip(w, petr, jana, 1.0):
			tipped = true
			break
	check(tipped and g.hidden_of(jn) == 0, "po provalení nic tajeného")
	var mem := false
	for e in petr.memories:
		if String(e["text"]).find("drb") >= 0 and String(e["text"]).find("Jana") >= 0:
			mem = true
	check(mem, "Petr si pamatuje, že to začalo drbem")

	section("Drb doma přes autoritu (main._apply_gossip_event)")
	var teller = null
	for s in w.sims:
		if s != petr and s != jana:
			teller = s
			break
	if teller == null:
		teller = jana
	var rid := _known(w, petr, jana, "gambling")
	g.rec(jn)["hidden"] = 4000
	var revealed := false
	for i in 40:
		_shared(w, teller, petr, jana, rid, "gambling")
		if g.hidden_of(jn) == 0:
			revealed = true
			break
	check(revealed, "drb o sázkách doma → tajené prohry vyšly najevo")
	h.people[jn]["hidden"] = 900
	var rid2 := _known(w, petr, jana, "dirty_money")
	var revealed2 := false
	for i in 40:
		_shared(w, teller, petr, jana, rid2, "dirty_money")
		if h.hidden_of(jn) == 0:
			revealed2 = true
			break
	check(revealed2 and petr.mood.has_moodlet("kseft_tajil_" + String(jana.name)), "drb o kšeftech doma → tajný příjem vyšel najevo")
	g.rec(jn)["hidden"] = 4000
	for i in 40:
		_shared(w, teller, petr, jana, rid, "fight")
	check(g.hidden_of(jn) == 4000, "drb o hádce prohry neprozradí")
	settings.set_value("addiction", false, false)
	for i in 40:
		_shared(w, teller, petr, jana, rid, "gambling")
	check(g.hidden_of(jn) == 4000, "vypnuté závislosti: ani podstrčená událost o sázkách nic neprovalí")
	settings.reset()
	settings.persist = false

	section("HUD: co se o mně povídá (bez čísel)")
	w.gossip.exposed[SimAgent.memory_key(jana)] = {rid: float(clock.total_minutes)}
	var lines: PackedStringArray = w.gossip.exposed_lines(SimAgent.memory_key(jana))
	var digits := false
	for l in lines:
		for c in "0123456789":
			if l.find(c) >= 0:
				digits = true
	check(lines.size() == 1 and lines[0].find("prosázím") >= 0 and not digits, "řádek: %s" % (lines[0] if lines.size() > 0 else "-"))

	section("Výkon")
	g.rec(jn)["hidden"] = 0
	h.people[jn]["hidden"] = 0
	var t0 := Time.get_ticks_usec()
	for i in 2000:
		GamblingHooks.rumor_tip(w, petr, jana, 1.0)
		HustleHooks.rumor_tip(w, petr, jana, 1.0)
	var us := float(Time.get_ticks_usec() - t0) / 4000.0
	check(us < 200.0, "rumor_tip bez tajemství %.1f µs/volání" % us)
	w.queue_free()
	await get_tree().process_frame
