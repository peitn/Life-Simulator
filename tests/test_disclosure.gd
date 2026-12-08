extends "res://tests/test_base.gd"
## Disclosure + DisclosureHooks: „kdo co ví“ – coming out jako volitelný proces ((c), 8. 12. 2026).
## Jednotky: fasety jen z identity, pravděpodobnosti reakcí (odmítnutí není nevyhnutelné), coming out a záznam,
## výchozí stav (podíl otevřených, partner ví, determinismus), usazení „potřebuju čas“ / změknutí odmítnutí,
## vyzrazení, zátěž skrývání, soukromé řádky, striktní snímek + fuzz.
## Scéna se skutečným světem: server odmítá nesmysly (bez fasety, nezletilý, už ví, nespí/není tu), coming out
## hráčské postavy přes NetSession (veřejně jen „Svěřuje se“), dopady reakcí, vypnutá témata, vyzrazení jako zrada,
## denní usazení, zátěž skrývání, AI (odstup 3 dny, nevolí toho, od koho čeká odmítnutí), soukromí, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_disclosure.tscn
const Disclosure := preload("res://scripts/sim/disclosure.gd")
const DisclosureHooks := preload("res://scripts/sim/disclosure_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
var clock: Node
var settings: Node


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_facets()
	_units_reaction()
	_units_come_out()
	_units_seed()
	_units_settle_outing()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_disclosure")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ fasety
func _units_facets() -> void:
	section("Fasety jen z identity")
	check(Disclosure.facets_of({"group": "muzi", "attracted": ["zeny"]}).is_empty(), "muž → ženy: nic k říkání")
	check(Disclosure.facets_of({"group": "zeny", "attracted": ["muzi"]}).is_empty(), "žena → muži: nic")
	check(Disclosure.facets_of({"group": "muzi", "attracted": ["muzi"]}) == ["orientation"], "muž → muži: orientace")
	check(Disclosure.facets_of({"group": "zeny", "attracted": ["zeny", "muzi"]}) == ["orientation"], "žena → ženy i muži: orientace")
	check(Disclosure.facets_of({"group": "muzi", "attracted": ["zeny", "nebinarni"]}) == ["orientation"], "muž → i nebinární: orientace")
	check(Disclosure.facets_of({"group": "zeny", "attracted": ["muzi"], "asexual": true}) == ["orientation"], "asexualita: orientace")
	check(Disclosure.facets_of({"group": "muzi", "attracted": [], "aromantic": true}) == ["orientation"], "aromantičnost: orientace")
	check(Disclosure.facets_of({"group": "nebinarni", "attracted": ["muzi"]}) == ["gender"], "nebinární: genderová identita")
	check(Disclosure.facets_of({"group": "nebinarni", "attracted": [], "asexual": true}) == ["orientation", "gender"], "nebinární asexuál/ka: obojí")
	check(Disclosure.facets_of({"group": "", "attracted": ["muzi", "zeny"]}).is_empty(), "neuvedená identita: nic se nedomýšlí")
	check(Disclosure.facets_of({"group": 5, "attracted": "x", "asexual": "ano"}).is_empty(), "nesmyslné typy: nic")
	check(Disclosure.facet_text(["gender", "orientation"]) == "orientace a genderová identita", "text faset v pevném pořadí")
	for k in DisclosureHooks.LINES:
		for l in DisclosureHooks.LINES[k]:
			check(String(l).findn("orient") < 0 and String(l).findn("gender") < 0 and String(l).findn("gay") < 0,
				"veřejná replika neprozrazuje fasetu: " + String(l))


# ------------------------------------------------------------------ reakce
func _units_reaction() -> void:
	section("Pravděpodobnosti reakce")
	var close := Disclosure.reaction_p({"rel": 70.0, "trad": 0.0, "stigma": 0.05, "care": 0.7})
	check(float(close["reject"]) <= 0.02 and float(close["accept"]) >= 0.8, "blízký člověk bez předsudků: skoro jistě přijetí (%s)" % str(close))
	var neutral := Disclosure.reaction_p({"rel": 0.0})
	check(float(neutral["accept"]) > 0.6 and float(neutral["reject"]) < 0.1, "neutrální vztah: většinou přijetí (%s)" % str(neutral))
	var hostile := Disclosure.reaction_p({"rel": -40.0, "trad": 0.8, "stigma": 0.3, "care": 0.2})
	check(float(hostile["reject"]) >= 0.4 and float(hostile["accept"]) >= 0.05, "kombinace předsudků a špatného vztahu: odmítnutí častější, ne jisté (%s)" % str(hostile))
	var trad_close := Disclosure.reaction_p({"rel": 80.0, "trad": 0.6, "stigma": 0.0, "care": 0.8})
	check(float(trad_close["reject"]) < float(hostile["reject"]) and float(trad_close["accept"]) > 0.5,
		"tradiční, ale blízký a pečující člověk: spíš přijetí (%s)" % str(trad_close))
	var ok_sum := true
	for inp in [close, neutral, hostile]:
		ok_sum = ok_sum and absf(float(inp["accept"]) + float(inp["time"]) + float(inp["reject"]) - 1.0) < 1e-6
	check(ok_sum, "součet 1")
	var bad := Disclosure.reaction_p({"rel": NAN, "trad": INF, "stigma": "x", "care": -5})
	check(is_finite(float(bad["accept"])) and absf(float(bad["accept"]) + float(bad["time"]) + float(bad["reject"]) - 1.0) < 1e-6,
		"NaN/INF/nesmysly: konečné hodnoty")
	check(Disclosure.outing_p({"loyalty": 0.9, "rel": 70.0}) < 0.01, "loajální blízký: skoro nikdy nevyzradí")
	var po := Disclosure.outing_p({"loyalty": 0.1, "rel": -60.0, "rejected": true})
	check(po > 0.05 and po <= 0.15, "neloajální s odporem: častěji, ale se stropem (%.3f)" % po)


# ------------------------------------------------------------------ coming out
func _units_come_out() -> void:
	section("Coming out a záznam")
	var d = Disclosure.new()
	d.ensure("A", ["orientation"], [], T(1))
	d.people["A"]["open"]["orientation"] = false
	check(d.command_block("A", "B", {"age_a": 30, "age_b": 30, "facets": ["orientation"]}) == "", "může to říct")
	check(d.command_block("A", "B", {"age_a": 17, "age_b": 30, "facets": ["orientation"]}) == "minor"
		and d.command_block("A", "B", {"age_a": 30, "age_b": 16, "facets": ["orientation"]}) == "minor", "nezletilí ne")
	check(d.command_block("A", "A", {"age_a": 30, "age_b": 30, "facets": ["orientation"]}) == "self", "sám sobě ne")
	check(d.command_block("A", "B", {"age_a": 30, "age_b": 30, "facets": []}) == "no_facet", "bez fasety: nic k říkání")
	var ev: Dictionary = d.come_out("A", "B", ["orientation"], {"rel": 70.0}, T(1, 10))
	check(String(ev.get("outcome", "")) in ["accept", "time", "reject"] and d.knows("A", "orientation", "B"), "B ví (%s)" % str(ev.get("outcome")))
	check(d.come_out("A", "B", ["orientation"], {"rel": 70.0}, T(1, 11)).is_empty(), "podruhé nic")
	check(d.command_block("A", "B", {"age_a": 30, "age_b": 30, "facets": ["orientation"]}) == "already", "„už ví“")
	var h: Dictionary = d.come_out("A", "C", ["orientation"], {"rel": -90.0, "trad": 1.0}, T(1, 12), true)
	check(String(h.get("outcome", "")) == "heard" and d.reaction("A", "orientation", "C") == "heard", "postava jiného hráče jen vyslechne")
	check(int(d.stats["come_out"]) == 2 and int(d.stats["heard"]) == 1, "statistika")
	# Rozložení reakcí pro blízkého člověka (vlastní generátor, 600 pokusů).
	var counts := {"accept": 0, "time": 0, "reject": 0}
	for i in 600:
		var e: Dictionary = d.come_out("A", "X%d" % (i % 60), ["orientation"], {"rel": 60.0, "trad": 0.05, "stigma": 0.05, "care": 0.6}, T(2))
		if not e.is_empty():
			counts[String(e["outcome"])] += 1
		if i % 60 == 59:
			for j in 60:
				d.people["A"]["known"]["orientation"].erase("X%d" % j)
	check(counts["accept"] > counts["time"] and counts["reject"] < 30, "blízcí: přijetí převažuje, odmítnutí vzácné (%s)" % str(counts))
	check(d.people["A"]["known"]["orientation"].size() <= Disclosure.MAX_KNOWERS, "limit posluchačů")


# ------------------------------------------------------------------ výchozí stav
func _units_seed() -> void:
	section("Výchozí stav (seed)")
	var d1 = Disclosure.new()
	var d2 = Disclosure.new()
	var hh := [{"name": "P", "rel": 80.0, "partner": true}, {"name": "Q", "rel": 70.0}, {"name": "R", "rel": 10.0}]
	var open := 0
	var partner_ok := true
	var r_knows := 0
	for i in 400:
		var n := "S%d" % i
		d1.ensure(n, ["orientation"], hh, 0.0)
		d2.ensure(n, ["orientation"], hh, 0.0)
		if d1.is_open(n, "orientation"):
			open += 1
		else:
			partner_ok = partner_ok and d1.knows(n, "orientation", "P")
			if d1.people[n]["known"]["orientation"].has("R"):
				r_knows += 1
		if d1.people.size() >= Disclosure.MAX_PEOPLE:
			d1.people.clear()
			d2.people.clear()
	check(open > 120 and open < 200, "asi 40 %% žije otevřeně (%d/400)" % open)
	check(partner_ok, "partner ví vždy")
	check(r_knows == 0, "vzdálený člověk z výchozího stavu neví")
	check(d1.rng.state == d2.rng.state, "deterministické")
	var d3 = Disclosure.new()
	d3.ensure("A", ["orientation"], hh, 0.0)
	var before := JSON.stringify(d3.people)
	d3.ensure("A", ["orientation"], hh, 0.0)
	check(JSON.stringify(d3.people) == before, "podruhé se nic nemění")
	d3.ensure("A", ["orientation", "gender"], hh, 0.0)
	check(d3.people["A"]["known"].has("gender"), "nová faseta (úprava postavy) se nasadí zvlášť")
	for i in 80:
		d3.ensure("N%d" % i, ["gender"], [], 0.0)
	check(d3.people.size() == Disclosure.MAX_PEOPLE, "limit lidí (%d)" % d3.people.size())


# ------------------------------------------------------------------ usazení, vyzrazení, zátěž
func _units_settle_outing() -> void:
	section("Usazení a změknutí, vyzrazení, zátěž skrývání")
	var acc := 0
	for i in 300:
		var d = Disclosure.new()
		d.rng.seed = 1000 + i
		d.ensure("A", ["gender"], [], 0.0)
		d.people["A"]["open"]["gender"] = false
		d._set_known(d.people["A"], "gender", "B", "self", "time", 0.0, 10.0)
		if d.settle("A", "gender", "B", 50.0, 20.0) == "accept":
			acc += 1
	check(acc > 220, "„potřebuju čas“ se u blízkých většinou usadí v přijetí (%d/300)" % acc)
	var d = Disclosure.new()
	d.ensure("A", ["gender"], [], 0.0)
	d.people["A"]["open"]["gender"] = false
	d._set_known(d.people["A"], "gender", "B", "self", "reject", 0.0, 5.0)
	check(d.due_entries(4.0).is_empty() and d.due_entries(5.0).size() == 1, "lhůta")
	var r := ""
	var rounds := 0
	while d.reaction("A", "gender", "B") == "reject" and float(d.people["A"]["known"]["gender"]["B"]["due"]) >= 0.0 and rounds < 10:
		r = d.settle("A", "gender", "B", -50.0, 1.0e6)
		rounds += 1
	check(rounds <= Disclosure.SOFTEN_MAX, "odmítnutí se zváží nejvýš %d× (%d)" % [Disclosure.SOFTEN_MAX, rounds])
	check(d.reaction("A", "gender", "B") in ["accept", "reject"], "výsledek: přijetí nebo trvalé odmítnutí")
	# Vyzrazení
	var o = Disclosure.new()
	o.ensure("A", ["orientation"], [], 0.0)
	o.people["A"]["open"]["orientation"] = false
	check(o.out_by("A", "orientation", "K", "W", {}, 1.0).is_empty(), "kdo neví, nemůže vyzradit")
	o._set_known(o.people["A"], "orientation", "K", "self", "accept", 0.0)
	var oe: Dictionary = o.out_by("A", "orientation", "K", "W", {"rel": 30.0}, 2.0)
	check(not oe.is_empty() and o.knows("A", "orientation", "W") and String(o.people["A"]["known"]["orientation"]["W"]["via"]) == "rumor"
		and o.people["A"]["outed"].has("K"), "vyzrazení: W ví z doslechu, K zapsán(a)")
	check(o.out_by("A", "orientation", "K", "W", {}, 3.0).is_empty(), "už ví: nic")
	o.people["A"]["open"]["orientation"] = true
	check(o.out_by("A", "orientation", "K", "Z", {}, 3.0).is_empty(), "otevřeně žijící: vyzrazení neexistuje")
	# Zátěž
	var z = Disclosure.new()
	z.ensure("A", ["orientation"], [], 0.0)
	var s1: float = z.update_strain("A", 1.0, 1440.0 * 3.0)
	check(s1 > 0.9, "3 dny skrývání před všemi blízkými: zátěž roste (%.2f)" % s1)
	var s2: float = z.update_strain("A", 0.0, 1440.0)
	check(s2 < s1 * 0.5, "po coming outu odeznívá (%.2f)" % s2)
	check(is_finite(z.update_strain("A", NAN, NAN)) and z.update_strain("nikdo", 1.0, 60.0) == 0.0, "NaN a cizí jméno bezpečně")
	var namef := func(n: String) -> String: return n
	z.people["A"]["open"]["orientation"] = false
	z._set_known(z.people["A"], "orientation", "B", "self", "time", 0.0, 5.0)
	var pl := "\n".join(z.private_lines("A", ["orientation"], namef))
	check(pl.find("Coming out (orientace)") >= 0 and pl.find("B – potřebuje čas") >= 0, "soukromé řádky subjektu (%s)" % pl)
	check("\n".join(z.known_about_lines("B", namef)).find("A (orientace)") >= 0 and z.known_about_lines("C", namef).is_empty(),
		"řádky posluchače: jen kdo ví")


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Striktní snímek + fuzz")
	var d = Disclosure.new()
	d.ensure("A", ["orientation", "gender"], [{"name": "B", "rel": 90.0, "partner": true}], 5.0)
	d.people["A"]["open"]["orientation"] = false
	d.people["A"]["open"]["gender"] = false
	d.come_out("A", "C", ["orientation", "gender"], {"rel": 10.0}, 6.0)
	d.update_strain("A", 0.5, 300.0)
	var snap := d.to_dict()
	check(Disclosure.validate_snapshot(snap) and Disclosure.validate_snapshot({}), "platný snímek; prázdný = čistý stav")
	var e = Disclosure.new()
	check(e.from_dict(snap) and JSON.stringify(e.to_dict()) == JSON.stringify(snap), "round trip beze změny")
	check(e.rng.randf() == d.rng.randf(), "náhoda pokračuje stejně")
	var bytes_rt = bytes_to_var(var_to_bytes(snap))
	check(Disclosure.validate_snapshot(bytes_rt), "projde binárním uložením (var_to_bytes)")
	var muts := [
		func(s): s["v"] = 2,
		func(s): s["v"] = 1.0,
		func(s): s["rng"] = "x",
		func(s): s["people"]["A"]["strain"] = NAN,
		func(s): s["people"]["A"]["strain"] = 1.5,
		func(s): s["people"]["A"]["extra"] = 1,
		func(s): s["people"]["A"]["open"]["nesmysl"] = true,
		func(s): s["people"]["A"]["known"]["gender"]["A"] = {"t": 0.0, "via": "self", "r": "accept", "due": -1.0, "n": 0},
		func(s): s["people"]["A"]["known"]["gender"]["C"]["r"] = "hate",
		func(s): s["people"]["A"]["known"]["gender"]["C"]["via"] = 3,
		func(s): s["people"]["A"]["known"]["gender"]["C"]["n"] = 99,
		func(s): s["people"]["A"]["known"]["gender"]["C"]["due"] = INF,
		func(s): s["people"][""] = s["people"]["A"].duplicate(true),
		func(s): s["people"]["x".repeat(200)] = s["people"]["A"].duplicate(true),
		func(s): s["stats"]["come_out"] = -1,
		func(s): s["people"]["A"]["outed"]["K"] = "včera",
	]
	var all_rej := true
	for i in muts.size():
		var m: Dictionary = snap.duplicate(true)
		muts[i].call(m)
		var f = Disclosure.new()
		if Disclosure.validate_snapshot(m) or f.from_dict(m) or not f.people.is_empty():
			all_rej = false
			print("    mutace %d prošla" % i)
	var big: Dictionary = snap.duplicate(true)
	for i in 70:
		big["people"]["P%d" % i] = snap["people"]["A"].duplicate(true)
	if Disclosure.validate_snapshot(big):
		all_rej = false
		print("    příliš mnoho lidí prošlo")
	check(all_rej, "%d poškozených snímků odmítnuto celých (čistý stav)" % (muts.size() + 1))
	check(not Disclosure.validate_snapshot("x") and not Disclosure.validate_snapshot(null), "nesmyslné typy odmítnuty")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "DisclosureWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "disclosure": true}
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


func _finish_action(s, id: String, max_minutes := 120) -> bool:
	var started := false
	for i in max_minutes:
		clock.advance(1.0)
		var cur := String(s.current_action.get("id", ""))
		if cur == id:
			started = true
		elif started:
			return true
	return started and String(s.current_action.get("id", "")) != id


func _make_queer(s, group: String, att: Array) -> void:
	s.romance_group = group
	s.intimacy.romantic_attraction = att.duplicate()
	s.intimacy.sexual_attraction = att.duplicate()
	s.intimacy.asexual = false
	s.intimacy.aromantic = false


func _closet(dc, n: String, f: String) -> void:
	dc.ensure(n, [f], [], clock.total_minutes)
	dc.people[n]["open"][f] = false
	dc.people[n]["known"][f] = {}
	dc.people[n]["strain"] = 0.0


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(83, "user://test-disclosure-%d" % OS.get_process_id())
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
	var dc = w.dynamics.disclosure
	check(dc != null and dc.get_script() == Disclosure and w.disclosure_active(), "HouseholdDynamics.disclosure, zapnuto")
	w.disclosure_ai = false
	for s in adults:
		_make_queer(s, "muzi", ["zeny"])
	_make_queer(a, "muzi", ["muzi"])
	_closet(dc, String(a.sim_name), "orientation")
	for pr in [[a, b], [b, a], [a, c], [c, a]]:
		pr[0].relationships[String(pr[1].sim_name)] = 70.0
	if b.get("psy") != null and b.psy.worldview.active():
		b.psy.worldview.stance["tradition"] = 0.0

	section("Server odmítá nesmysly")
	check(w.net.handle_command(0, String(b.name), "come_out", String(a.name)) == b.gendered(Disclosure.block_text("no_facet")), "bez fasety")
	check(w.net.handle_command(0, String(a.name), "come_out", "") != "", "bez cíle")
	check(w.net.handle_command(0, String(a.name), "come_out", String(a.name)) != "", "sám sobě")
	var age0: int = c.intimacy.age
	c.intimacy.age = 17
	check(w.disclosure_command_block(a, c, "come_out") == "minor", "nezletilý posluchač: ne")
	c.intimacy.age = age0
	check(w.disclosure_command_block(a, b, "come_out") == "", "A může B říct, kdo je")
	check(ActionLibrary.get_action("come_out").get("player_only", false) == true, "planner akci nevybírá sám")

	section("Coming out hráčské postavy")
	check(w.net.handle_command(0, String(a.name), "come_out", String(b.name)) == "", "příkaz přijat")
	var label_ok := true
	var saw := false
	for i in 120:
		clock.advance(1.0)
		var lab := String(a.net_label)
		label_ok = label_ok and lab.findn("orient") < 0 and lab.findn("gender") < 0
		if String(a.current_action.get("id", "")) == "come_out" and lab.begins_with("Svěřuje se"):
			saw = true
		if dc.knows(String(a.sim_name), "orientation", String(b.sim_name)) and String(a.current_action.get("id", "")) != "come_out":
			break
	check(saw and label_ok, "veřejně jen „Svěřuje se“ (%s)" % a.net_label)
	var r: String = dc.reaction(String(a.sim_name), "orientation", String(b.sim_name))
	check(r in ["accept", "time", "reject"], "B ví, reakce %s" % r)
	var mood_ok := false
	match r:
		"accept":
			mood_ok = a.mood.has_moodlet("coming_out_prijeti_" + String(b.name))
		"time":
			mood_ok = a.mood.has_moodlet("coming_out_nejistota_" + String(b.name))
		"reject":
			mood_ok = a.mood.has_moodlet("coming_out_odmitnuti_" + String(b.name))
	check(mood_ok, "prožitek odpovídá reakci")
	check(w.net.handle_command(0, String(a.name), "come_out", String(b.name)) == a.gendered(Disclosure.block_text("already")), "podruhé: už ví")

	section("Dopady reakcí (přímo)")
	var rel_ac := float(a.relationships.get(String(c.sim_name), 0.0))
	var rel_ca := float(c.relationships.get(String(a.sim_name), 0.0))
	DisclosureHooks._apply_reaction(w, a, c, "accept", ["orientation"], false, clock.total_minutes)
	check(float(a.relationships[String(c.sim_name)]) > rel_ac and float(c.relationships[String(a.sim_name)]) > rel_ca
		and a.mood.has_moodlet("coming_out_prijeti_" + String(c.name)), "přijetí: vztah oběma nahoru, radost")
	var st0 := float(a.mental.stress)
	var rel1 := float(a.relationships[String(c.sim_name)])
	var tr0: float = a.ledger.trust_in(String(c.sim_name))
	DisclosureHooks._apply_reaction(w, a, c, "reject", ["orientation"], false, clock.total_minutes)
	check(float(a.relationships[String(c.sim_name)]) < rel1 and a.ledger.trust_in(String(c.sim_name)) < tr0
		and a.mood.has_moodlet("coming_out_odmitnuti_" + String(c.name)), "odmítnutí: vztah i důvěra dolů, smutek")
	check(float(a.mental.stress) > st0, "odmítnutí zatíží (%.1f → %.1f)" % [st0, a.mental.stress])

	section("Vypnutá témata: vztahy ano, psychika ne")
	settings.set_value("mental_health", settings.MH_OFF, false)
	var st1 := float(a.mental.stress)
	var rel2 := float(a.relationships[String(c.sim_name)])
	DisclosureHooks._apply_reaction(w, a, c, "reject", ["orientation"], false, clock.total_minutes)
	check(absf(float(a.mental.stress) - st1) < 1e-6 and float(a.relationships[String(c.sim_name)]) < rel2, "bez stresu, vztah dolů")
	settings.set_value("mental_health", settings.MH_FULL, false)

	section("Vyzrazení jako zrada")
	var an := String(a.sim_name)
	var g0: float = a.ledger.grudge(String(b.sim_name))
	var rb := float(a.relationships[String(b.sim_name)])
	dc.people[an]["known"]["orientation"].erase(String(c.sim_name))
	DisclosureHooks._apply_outing(a, b, c, "accept", "orientation", clock.total_minutes)
	check(a.ledger.grudge(String(b.sim_name)) > g0 and float(a.relationships[String(b.sim_name)]) < rb
		and a.mood.has_moodlet("vyzrazeno_" + String(b.name)), "subjekt: zášť, vztah dolů, vztek")
	var ev_out: Dictionary = dc.out_by(an, "orientation", String(b.sim_name), String(c.sim_name), {"rel": 50.0}, clock.total_minutes)
	check(not ev_out.is_empty() and dc.knows(an, "orientation", String(c.sim_name)), "C ví z doslechu")
	# Kdo to sám jen doslechl, toho subjekt nemůže vinit (neví, že to věděl) – jen ví, že se o něm mluví (Grok #676).
	var g1: float = a.ledger.grudge(String(c.sim_name))
	var rc := float(a.relationships[String(c.sim_name)])
	DisclosureHooks._apply_outing(a, c, b, "accept", "orientation", clock.total_minutes, true)
	check(a.mood.has_moodlet("mluvi_se_o_mne") and not a.mood.has_moodlet("vyzrazeno_" + String(c.name))
		and absf(a.ledger.grudge(String(c.sim_name)) - g1) < 1e-6 and absf(float(a.relationships[String(c.sim_name)]) - rc) < 1e-6,
		"vyzrazení z doslechu: „mluví se o mně“, bez zášti ke konkrétnímu člověku")

	section("Denní krok: usazení „potřebuju čas“")
	_closet(dc, an, "orientation")
	dc._set_known(dc.people[an], "orientation", String(c.sim_name), "self", "time", clock.total_minutes, clock.total_minutes + 60.0)
	dc.rng.seed = 7
	c.relationships[an] = 80.0
	var day0: int = clock.get_day()
	dc.set_meta("day", day0)
	for i in 48:
		clock.advance(60.0)
	var r2: String = dc.reaction(an, "orientation", String(c.sim_name))
	check(r2 in ["accept", "reject"], "lhůta proběhla: %s" % r2)
	check(r2 != "accept" or a.mood.has_moodlet("coming_out_usazeni_" + String(c.name)), "přijetí po čase = radost")

	section("Zátěž skrývání")
	_closet(dc, an, "orientation")
	a.relationships[String(b.sim_name)] = 70.0
	a.relationships[String(c.sim_name)] = 70.0
	for i in 72:
		clock.advance(60.0)
	check(float(dc.rec(an)["strain"]) >= 0.4 and a.mood.has_moodlet("skryvani_doma"), "3 dny skrývání před blízkými: zátěž %.2f" % float(dc.rec(an)["strain"]))
	for x in [b, c]:
		dc._set_known(dc.people[an], "orientation", String(x.sim_name), "self", "accept", clock.total_minutes)
	for i in 72:
		clock.advance(60.0)
	check(float(dc.rec(an)["strain"]) < 0.1, "když to blízcí vědí, zátěž mizí (%.2f)" % float(dc.rec(an)["strain"]))

	section("AI: odstup a obava z odmítnutí")
	_closet(dc, an, "orientation")
	w.disclosure_ai = true
	a.relationships[String(b.sim_name)] = 75.0
	a.relationships[String(c.sim_name)] = 75.0
	var picks := 0
	var first_t := -1.0
	for d in range(clock.get_day() + 1, clock.get_day() + 60):
		clock.total_minutes = float(d) * 1440.0 + 600.0
		var tgt = w.disclosure_ai_choice(a)
		if tgt != null:
			picks += 1
			if first_t < 0.0:
				first_t = clock.total_minutes
			check(tgt in [b, c], "AI volí blízkého člověka doma")
			break
	check(picks == 1, "během pár týdnů to AI někomu řekne")
	check(w.disclosure_ai_choice(a) == null, "hned znovu ne (odstup)")
	check(w.disclosure_ai_choice(b) == null, "postava bez fasety nic neříká")
	# Posluchač, o jehož odporu subjekt ví (vyslovené názory), se nevolí.
	_closet(dc, an, "orientation")
	dc.people[an]["ai_t"] = -1.0e12
	a.relationships[String(b.sim_name)] = 45.0
	a.relationships[String(c.sim_name)] = 45.0
	for x in [b, c]:
		if x.get("psy") != null:
			x.psy.worldview.base["tradition"] = 1.0
			x.psy.worldview.stance["tradition"] = 1.0
			x.psy.worldview.certainty["tradition"] = 0.95
			x.psy.worldview.voice_opinions = true
	var any_hostile := false
	for d in range(clock.get_day() + 1, clock.get_day() + 60, 3):
		clock.total_minutes = float(d) * 1440.0 + 600.0
		if w.disclosure_ai_choice(a) != null:
			any_hostile = true
	check(not any_hostile, "AI neriskuje u lidí, kteří říkají tvrdé tradiční názory")
	w.disclosure_ai = false

	section("Soukromí")
	dc._set_known(dc.people[an], "orientation", String(b.sim_name), "self", "accept", clock.total_minutes)
	var al := "\n".join(w.relationship_lines(a))
	var bl := "\n".join(w.relationship_lines(b))
	var cl := "\n".join(w.relationship_lines(c))
	check(al.find("Coming out (orientace)") >= 0, "A vidí, kdo ví")
	check(bl.find(String(a.first_name()) + " (orientace)") >= 0 and bl.find("Coming out (") < 0, "B vidí jen to, co ví o A")
	check(cl.find("(orientace)") < 0, "C nic")
	var pub = a.get("net_detail")
	check(typeof(pub) != TYPE_DICTIONARY or (JSON.stringify(pub).find("Coming out") < 0 and JSON.stringify(pub).find("orientace") < 0),
		"veřejný detail A nic neobsahuje")

	section("Save / load")
	var snap: String = JSON.stringify(dc.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	dc.people.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	check(JSON.stringify(w.dynamics.disclosure.to_dict()) == snap, "stav „kdo co ví“ přežil uložení beze změny")

	section("Výkon")
	dc = w.dynamics.disclosure
	for i in 40:
		dc.ensure("Npc%d" % i, ["gender"], [], 0.0)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		dc.set_meta("tick_t", -1.0e12)
		DisclosureHooks.tick(w)
	var per_ms := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	check(per_ms < 2.0, "krok je levný (%.3f ms)" % per_ms)
	var t1 := Time.get_ticks_usec()
	for i in 300:
		dc.set_meta("day", -5)
		DisclosureHooks._daily(w, dc, w.get_sims(), clock.total_minutes)
	var day_ms := float(Time.get_ticks_usec() - t1) / 300.0 / 1000.0
	check(day_ms < 3.0, "denní krok je levný (%.3f ms)" % day_ms)
	w.queue_free()
	await get_tree().process_frame
