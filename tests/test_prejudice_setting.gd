extends "res://tests/test_base.gd"
## (c) Nastavení obsahu „Předsudky kvůli identitě“ (full / muted / off, 10. 12. 2026; Grok #676, otázka #675).
## GameSettings.prejudice (validace, výchozí), Disclosure (reaction_p, settle, outing_p, due_entries(all), prej_mode –
## zpětná kompatibilita režimu full včetně spotřeby náhody), DisclosureHooks (režim z nastavení autority, zátěž
## skrývání × STRAIN_SCALE, v „off“ žádné vyzrazení a usazení nevyřešených reakcí, AI bez obavy), ServerRules v2
## (klíč prejudice ve veřejném snímku: strict + fuzz, popis, rozdíly, rozsah), SettingsMenu (volba, synchronizace,
## „Ztlumit citlivá témata“). Scéna se skutečným světem a skutečné ENet (dedikovaný server + 2 klienti): pravidla
## s prejudice po vstupu i po změně, coming out postavě jiného hráče = jen „vyslechne“ v každém režimu, veřejně
## bez fasety. Spuštění: godot_run scene=res://tests/test_prejudice_setting.tscn

const Disclosure := preload("res://scripts/sim/disclosure.gd")
const DisclosureHooks := preload("res://scripts/sim/disclosure_hooks.gd")
const Main := preload("res://main.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const Rules := preload("res://scripts/net/server_rules.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")

var clock: Node
var settings: Node
var port := 0


class StubSettings:
	extends RefCounted
	var v := {"mental_health": "full", "prejudice": "full", "addiction": true, "sh_ed_topics": false, "adult_intimacy": false}
	func get_value(k: String) -> Variant:
		return v.get(k)


func _ready() -> void:
	watchdog_seconds = 170.0
	randomize()
	port = 30100 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_settings_units()
	_reaction_units()
	_settle_outing_units()
	_rules_units()
	_menu_units()
	await _scene()
	settings.reset()
	await _enet()
	settings.reset()
	clock.running = false
	finish("test_prejudice_setting")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ nastavení
func _settings_units() -> void:
	section("GameSettings.prejudice")
	check(String(settings.get_value("prejudice")) == "full" and settings.prejudice_mode() == "full", "výchozí: plně")
	check(settings.PREJ_MODES == Disclosure.PREJUDICE_MODES and settings.PREJ_MODES == Rules.PREJ_MODES,
		"režimy shodné v nastavení, Disclosure i pravidlech serveru")
	var bad := 0
	for v in [null, 1, 2.0, "", "FULL", "off ", "vypnuto", [], {}, true, &"off"]:
		if settings.set_value("prejudice", v, false):
			bad += 1
	check(bad == 0 and settings.prejudice_mode() == "full", "neplatné hodnoty odmítnuty (%d prošlo)" % bad)
	for m in ["muted", "off", "full"]:
		check(settings.set_value("prejudice", m, false) and settings.prejudice_mode() == m, "režim %s" % m)
	check(settings.allows_content("prejudice"), "štítek obsahu „prejudice“ = jen plně")
	settings.set_value("prejudice", "muted", false)
	check(not settings.allows_content("prejudice"), "ztlumeně: štítek obsahu nepovolen")
	settings.reset()
	check(settings.prejudice_mode() == "full", "reset → plně")
	check(settings.CONTENT_WARNING.contains("předsudky"), "obsahové varování zmiňuje předsudky")


# ------------------------------------------------------------------ reakce
func _reaction_units() -> void:
	section("Disclosure.reaction_p podle režimu")
	var cases := [{"rel": 70.0, "trad": 0.0, "stigma": 0.05, "care": 0.7}, {"rel": 0.0},
		{"rel": -40.0, "trad": 0.8, "stigma": 0.3, "care": 0.2}, {"rel": -100.0, "trad": 1.0, "stigma": 1.0, "care": 0.0}]
	var compat := true
	var muted_ok := true
	var off_ok := true
	for c in cases:
		var base := Disclosure.reaction_p(c)
		var cf: Dictionary = c.duplicate()
		cf["prejudice"] = "full"
		compat = compat and Disclosure.reaction_p(cf) == base
		var cm: Dictionary = c.duplicate()
		cm["prejudice"] = "muted"
		var pm := Disclosure.reaction_p(cm)
		muted_ok = muted_ok and float(pm["reject"]) == 0.0 and float(pm["accept"]) >= float(base["accept"]) - 1e-9 \
			and absf(float(pm["accept"]) + float(pm["time"]) - 1.0) < 1e-6
		var co: Dictionary = c.duplicate()
		co["prejudice"] = "off"
		off_ok = off_ok and Disclosure.reaction_p(co) == {"accept": 1.0, "time": 0.0, "reject": 0.0}
	check(compat, "plně = beze změny oproti dřívějšku (bez klíče i s klíčem „full“)")
	check(muted_ok, "ztlumeně: nikdy odmítnutí, přijetí aspoň jako plně, součet 1")
	check(off_ok, "vypnuto: vždy přijetí")
	var hostile: Dictionary = cases[3].duplicate()
	hostile["prejudice"] = "muted"
	var pmh := Disclosure.reaction_p(hostile)
	check(float(pmh["time"]) > 0.3, "ztlumeně u nepřátelského člověka: „potřebuju čas“ (%s)" % str(pmh))
	check(Disclosure.prej_mode(null) == "full" and Disclosure.prej_mode(5) == "full" and Disclosure.prej_mode("OFF") == "full"
		and Disclosure.prej_mode(&"off") == "full" and Disclosure.prej_mode("off") == "off", "neplatný režim = plně (fail-safe na výchozí)")

	section("Coming out: rozložení a spotřeba náhody")
	var counts := {"full": {}, "muted": {}, "off": {}}
	for m in counts:
		var d = Disclosure.new()
		d.rng.seed = 4242
		for i in 400:
			var inp: Dictionary = cases[2].duplicate()
			inp["prejudice"] = m
			var ev: Dictionary = d.come_out("S%d" % (i % 60), "L%d" % i, ["orientation"], inp, 0.0)
			var o := String(ev.get("outcome", "?"))
			counts[m][o] = int(counts[m].get(o, 0)) + 1
	check(int(counts["full"].get("reject", 0)) > 100, "plně: odmítnutí u kombinace předsudků časté (%s)" % str(counts["full"]))
	check(not counts["muted"].has("reject") and int(counts["muted"].get("time", 0)) > 100, "ztlumeně: 0 odmítnutí, víc času (%s)" % str(counts["muted"]))
	check(counts["off"].keys() == ["accept"], "vypnuto: jen přijetí (%s)" % str(counts["off"]))
	# Zpětná kompatibilita: stejný seed, bez klíče vs. „full“ = stejná posloupnost výsledků a stav RNG.
	var d1 = Disclosure.new()
	var d2 = Disclosure.new()
	d1.rng.seed = 99
	d2.rng.seed = 99
	var same := true
	for i in 200:
		var subj := "A%d" % (i % 50)
		var a: Dictionary = d1.come_out(subj, "X%d" % i, ["gender"], cases[i % 4], float(i))
		var cf: Dictionary = cases[i % 4].duplicate()
		cf["prejudice"] = "full"
		var b: Dictionary = d2.come_out(subj, "X%d" % i, ["gender"], cf, float(i))
		same = same and String(a.get("outcome")) == String(b.get("outcome"))
	check(same and d1.rng.state == d2.rng.state and JSON.stringify(d1.to_dict()["people"]) == JSON.stringify(d2.to_dict()["people"]),
		"plně: stejné výsledky i stav náhody jako dřív (kalibrované běhy se nemění)")


# ------------------------------------------------------------------ usazení, vyzrazení
func _fresh(r0: String, due: float) -> Variant:
	var d = Disclosure.new()
	d.ensure("A", ["gender"], [], 0.0)
	d.people["A"]["open"]["gender"] = false
	d._set_known(d.people["A"], "gender", "B", "self", r0, 0.0, due)
	return d


func _settle_outing_units() -> void:
	section("Usazení podle režimu")
	var acc_m := 0
	var soft_m := 0
	var soft_f := 0
	for i in 300:
		var d = _fresh("time", 10.0)
		d.rng.seed = 500 + i
		if d.settle("A", "gender", "B", -80.0, 20.0, "muted") == "accept":
			acc_m += 1
		var e = _fresh("reject", 10.0)
		e.rng.seed = 900 + i
		if e.settle("A", "gender", "B", -80.0, 20.0, "muted") == "accept":
			soft_m += 1
		var f = _fresh("reject", 10.0)
		f.rng.seed = 900 + i
		if f.settle("A", "gender", "B", -80.0, 20.0) == "accept":
			soft_f += 1
	check(acc_m == 300, "ztlumeně: „potřebuju čas“ se vždy usadí v přijetí i při špatném vztahu (%d/300)" % acc_m)
	check(soft_m > 120 and soft_m > soft_f * 2, "ztlumeně: dřívější odmítnutí měkne snáz (%d vs. plně %d /300)" % [soft_m, soft_f])
	var o = _fresh("reject", -1.0)
	var st0: int = o.rng.state
	check(o.settle("A", "gender", "B", -100.0, 5.0, "off") == "accept" and o.rng.state == st0
		and float(o.people["A"]["known"]["gender"]["B"]["due"]) == -1.0, "vypnuto: i trvalé odmítnutí → přijetí, bez hodu kostkou")
	check(o.settle("A", "gender", "B", 0.0, 6.0, "off") == "", "už přijato: nic dalšího")
	var t = _fresh("time", 1.0e9)
	check(t.due_entries(10.0).is_empty() and t.due_entries(10.0, true).size() == 1, "due_entries(all): i bez uplynulé lhůty")
	var p = _fresh("reject", -1.0)
	check(p.due_entries(1.0e9).is_empty() and p.due_entries(0.0, true).size() == 1, "due_entries(all): i trvalé odmítnutí")
	var h = _fresh("heard", -1.0)
	check(h.due_entries(0.0, true).is_empty(), "„vyslechl(a)“ (jiný hráč) se nikdy neusazuje za hráče")

	section("Vyzrazení podle režimu")
	var inputs := [{"loyalty": 0.1, "rel": -30.0, "rejected": true}, {"loyalty": 0.5, "rel": 10.0}, {}]
	var ok_full := true
	var ok_muted := true
	var ok_off := true
	for inp in inputs:
		var base := Disclosure.outing_p(inp)
		var f: Dictionary = inp.duplicate()
		f["prejudice"] = "full"
		ok_full = ok_full and Disclosure.outing_p(f) == base
		var m: Dictionary = inp.duplicate()
		m["prejudice"] = "muted"
		ok_muted = ok_muted and absf(Disclosure.outing_p(m) - base * 0.5) < 1e-9
		var x: Dictionary = inp.duplicate()
		x["prejudice"] = "off"
		ok_off = ok_off and Disclosure.outing_p(x) == 0.0
	check(ok_full, "plně: pravděpodobnost vyzrazení beze změny")
	check(ok_muted, "ztlumeně: poloviční")
	check(ok_off, "vypnuto: nikdy")


# ------------------------------------------------------------------ pravidla serveru
func _rules_units() -> void:
	section("ServerRules v2: prejudice ve veřejném snímku")
	var st := StubSettings.new()
	st.v["prejudice"] = "muted"
	var s := Rules.snapshot(st, "soft")
	check(Rules.VERSION == 2 and s.size() == Rules.RULE_KEYS.size() and s["prejudice"] == "muted" and Rules.validate(s) == s,
		"snímek nese režim předsudků a projde validací beze změny")
	check(Rules.snapshot(null, "open")["prejudice"] == "full", "bez nastavení: plně")
	st.v["prejudice"] = "hodně"
	check(Rules.snapshot(st, "open")["prejudice"] == "full", "neplatný režim v nastavení se nepřenese")
	st.v.erase("prejudice")
	check(Rules.snapshot(st, "open")["prejudice"] == "full", "starší nastavení bez klíče: plně")
	var old := s.duplicate()
	old.erase("prejudice")
	old["v"] = 1
	var bad := [old]
	for v in [null, 1, "", "FULL", "vypnuto", true, [], &"off"]:
		var d := s.duplicate()
		d["prejudice"] = v
		bad.append(d)
	var rejected := 0
	for b in bad:
		if Rules.validate(b).is_empty():
			rejected += 1
	check(rejected == bad.size(), "%d vadných snímků odmítnuto (formát v1, typy a hodnoty prejudice)" % bad.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 1675
	var junk: Array = [null, 0, 1.0, NAN, "", "full", "muted", "off", "open", true, [], {}, "off\u202e"]
	var fuzz_ok := true
	var acc := 0
	for i in 300:
		var c: Dictionary = s.duplicate()
		var k: String = (Rules.RULE_KEYS + ["prejudice", "zz"])[rng.randi() % (Rules.RULE_KEYS.size() + 2)]
		c[k] = junk[rng.randi() % junk.size()]
		var v := Rules.validate(c)
		if not v.is_empty():
			acc += 1
			fuzz_ok = fuzz_ok and Rules.validate(v) == v and Rules.PREJ_MODES.has(String(v["prejudice"]))
	check(fuzz_ok, "fuzz 300: co projde, je platné (%d přijato)" % acc)
	check(" ".join(Rules.describe(s)).contains("Předsudky kvůli identitě: ztlumeně"), "popis pravidel")
	var srv := Rules.snapshot(StubSettings.new(), "open")
	var mine := StubSettings.new()
	mine.v["prejudice"] = "off"
	var diff := Rules.differences(srv, mine)
	check((diff["more"] as Array).has(Rules.TOPIC_TEXT["prejudice"]), "server plně, já vypnuto → „server má navíc“", str(diff))
	srv["prejudice"] = "off"
	mine.v["prejudice"] = "full"
	diff = Rules.differences(srv, mine)
	check((diff["less"] as Array).has(Rules.TOPIC_TEXT["prejudice"]), "server vypnuto, já plně → „server má vypnuto“", str(diff))
	check(Rules.SERVER_KEYS.has("prejudice") and Rules.scope("prejudice", "client") == "display" and Rules.scope("prejudice", "host") == "server"
		and Rules.scope("prejudice", "offline") == "local", "rozsah: o simulaci rozhoduje server")
	check(Rules.scope_note("prejudice", "client").contains("hostitel") and Rules.scope_note("prejudice", "offline") == "", "poznámka u klienta")
	var notice := Rules.join_notice(srv, mine, "soft")
	check(notice.contains("předsudky kvůli identitě"), "hláška po vstupu zmíní rozdíl", notice)


# ------------------------------------------------------------------ panel
func _menu_units() -> void:
	section("Panel Nastavení: volba Předsudky")
	var holder := Node.new()
	add_child(holder)
	var m := CanvasLayer.new()
	m.set_script(SettingsMenu)
	holder.add_child(m)
	m.toggle()
	var opt: OptionButton = m._prejudice
	check(opt != null and opt.item_count == 3 and opt.selected == 0, "volba se třemi režimy, výchozí plně")
	opt.select(2)
	opt.item_selected.emit(2)
	check(settings.prejudice_mode() == "off", "výběr „Vypnuto“ se uloží do nastavení")
	settings.set_value("prejudice", "muted", false)
	m._sync_from_settings()
	check(opt.selected == 1, "panel ukazuje aktuální režim po synchronizaci")
	check(m._scope_notes.has("prejudice"), "poznámka o rozsahu (server/klient)")
	m.toggle()
	settings.reset()
	m._ack_warning("muted")
	check(settings.prejudice_mode() == "muted" and settings.mental_health_mode() == "muted", "„Ztlumit citlivá témata“ ztlumí i předsudky")
	settings.reset()
	m._ack_warning("")
	check(settings.prejudice_mode() == "full", "„Rozumím“ nic neztlumí")
	settings.reset()
	holder.queue_free()


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "PrejudiceWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "disclosure": true}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		n += 1
	return w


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
	dc.people[n]["outed"] = {}
	dc.people[n]["strain"] = 0.0


func _hostile(x) -> void:
	if x.get("psy") != null and x.psy.get("worldview") != null:
		x.psy.worldview.base["tradition"] = 1.0
		x.psy.worldview.stance["tradition"] = 1.0
		x.psy.worldview.certainty["tradition"] = 0.95
		x.psy.worldview.voice_opinions = true


func _scene() -> void:
	section("Scéna: domácnost s nepřátelskými posluchači")
	var w := _world(91)
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 3 and w.disclosure_active(), "aspoň tři dospělí, Disclosure zapnuté (%d)" % adults.size())
	if adults.size() < 3:
		w.queue_free()
		return
	var a = adults[0]
	var b = adults[1]
	var c = adults[2]
	var dc = w.dynamics.disclosure
	var an := String(a.sim_name)
	w.disclosure_ai = false
	for s in adults:
		_make_queer(s, "zeny", ["muzi"])
	_make_queer(a, "zeny", ["zeny"])
	for x in [b, c]:
		_hostile(x)
		x.relationships[an] = -40.0
		a.relationships[String(x.sim_name)] = 45.0
	check(DisclosureHooks.prejudice_mode(w) == "full" and DisclosureHooks.prejudice_mode(null) == "full", "režim z nastavení autority (bez světa plně)")

	var outcomes := {"full": {}, "muted": {}, "off": {}}
	for m in outcomes:
		settings.set_value("prejudice", m, false)
		check(DisclosureHooks.prejudice_mode(w) == m, "hooks čtou režim %s" % m)
		for i in 30:
			_closet(dc, an, "orientation")
			var ev: Dictionary = DisclosureHooks.come_out(w, a, b)
			var o := String(ev.get("outcome", "?"))
			outcomes[m][o] = int(outcomes[m].get(o, 0)) + 1
	check(int(outcomes["full"].get("reject", 0)) > 0, "plně: nepřátelský člověk někdy odmítne (%s)" % str(outcomes["full"]))
	check(not outcomes["muted"].has("reject") and not outcomes["muted"].has("blocked"), "ztlumeně: nikdy odmítnutí (%s)" % str(outcomes["muted"]))
	check(outcomes["off"].keys() == ["accept"], "vypnuto: vždy přijetí (%s)" % str(outcomes["off"]))
	check(not a.mood.has_moodlet("coming_out_odmitnuti_" + String(b.name)) or int(outcomes["full"].get("reject", 0)) > 0,
		"smutek z odmítnutí jen z plného režimu")

	section("Vypnuto: nevyřešené reakce se usadí v přijetí")
	settings.set_value("prejudice", "full", false)
	_closet(dc, an, "orientation")
	dc._set_known(dc.people[an], "orientation", String(b.sim_name), "self", "reject", clock.total_minutes, -1.0)
	dc._set_known(dc.people[an], "orientation", String(c.sim_name), "self", "time", clock.total_minutes, clock.total_minutes + 9.0 * 1440.0)
	dc.set_meta("day", clock.get_day())
	for i in 30:
		clock.advance(60.0)
	check(dc.reaction(an, "orientation", String(b.sim_name)) == "reject" and dc.reaction(an, "orientation", String(c.sim_name)) == "time",
		"plně: trvalé odmítnutí i čekání zůstávají (lhůty běží)")
	settings.set_value("prejudice", "off", false)
	for i in 30:
		clock.advance(60.0)
	check(dc.reaction(an, "orientation", String(b.sim_name)) == "accept" and dc.reaction(an, "orientation", String(c.sim_name)) == "accept",
		"po přepnutí na vypnuto: denní krok obě usadí v přijetí")
	check(a.mood.has_moodlet("coming_out_usazeni_" + String(b.name)) and a.mood.has_moodlet("coming_out_usazeni_" + String(c.name))
		and JSON.stringify(a.memories).contains("nakonec přijal"), "subjekt: radost a vzpomínka „nakonec to přijal(a)“",
		"moodlety %s" % str(a.mood.moodlets.map(func(x): return String(x.get("id", "")) if x is Dictionary else str(x))))
	# Vztah: settle přidá +6 (odmítnutí → omluva); okolní život (žárlivost, hádky) ho mezitím může posunout, proto přímo:
	var rel_t := 40.0
	a.relationships[String(b.sim_name)] = rel_t
	_closet(dc, an, "orientation")
	dc._set_known(dc.people[an], "orientation", String(b.sim_name), "self", "reject", clock.total_minutes, -1.0)
	dc.set_meta("day", -5)
	DisclosureHooks._daily(w, dc, [], clock.total_minutes)
	check(dc.reaction(an, "orientation", String(b.sim_name)) == "accept" and float(a.relationships[String(b.sim_name)]) > rel_t,
		"omluva po vypnutí předsudků zlepší vztah (%.1f → %.1f)" % [rel_t, float(a.relationships[String(b.sim_name)])])

	section("Vyzrazení podle režimu (denní krok)")
	var counts := {}
	for m in ["full", "muted", "off"]:
		settings.set_value("prejudice", m, false)
		_closet(dc, an, "orientation")
		dc._set_known(dc.people[an], "orientation", String(b.sim_name), "self", "reject", clock.total_minutes, -1.0)
		dc.rng.seed = 31337
		var n := 0
		for i in 400:
			var before: int = int(dc.stats["outed"])
			DisclosureHooks._daily(w, dc, w.get_sims(), clock.total_minutes)
			if int(dc.stats["outed"]) > before:
				n += 1
				var keep: Dictionary = dc.people[an]["known"]["orientation"][String(b.sim_name)]
				dc.people[an]["known"]["orientation"] = {String(b.sim_name): keep}
		counts[m] = n
	check(int(counts["full"]) > 0, "plně: kdo odmítl, občas to řekne dál (%s)" % str(counts))
	check(int(counts["muted"]) < int(counts["full"]), "ztlumeně: méně často (%s)" % str(counts))
	check(int(counts["off"]) == 0, "vypnuto: nikdy (%s)" % str(counts))

	section("Zátěž skrývání podle režimu")
	var strain := {}
	for x in [b, c]:
		a.relationships[String(x.sim_name)] = 70.0
	for m in ["full", "muted", "off"]:
		settings.set_value("prejudice", m, false)
		_closet(dc, an, "orientation")
		dc.set_meta("tick_t", clock.total_minutes)
		for i in 72:
			clock.advance(60.0)
		strain[m] = float(dc.rec(an)["strain"])
	check(float(strain["full"]) > 0.85, "plně: 3 dny skrývání před blízkými zatěžují (%s)" % str(strain))
	check(float(strain["muted"]) > 0.35 and float(strain["muted"]) < 0.6, "ztlumeně: zhruba poloviční (%s)" % str(strain))
	check(float(strain["off"]) < 0.05, "vypnuto: skrývání nezatěžuje (%s)" % str(strain))

	section("AI: bez předsudků se nemusí bát")
	w.disclosure_ai = true
	for x in [b, c]:
		_hostile(x)   # přijetí v předchozích kolech jejich tradiční postoj trochu posunulo
		a.relationships[String(x.sim_name)] = 45.0   # blízko (≥ AI_REL), ale ne tak, aby to přebilo obavu
	var picks := {}
	for m in ["full", "off"]:
		settings.set_value("prejudice", m, false)
		_closet(dc, an, "orientation")
		dc.people[an]["ai_t"] = -1.0e12
		var got := false
		for d in range(clock.get_day() + 1, clock.get_day() + 90, 3):
			clock.total_minutes = float(d) * 1440.0 + 600.0
			if w.disclosure_ai_choice(a) != null:
				got = true
				break
		picks[m] = got
	check(not bool(picks["full"]), "plně: AI neriskuje u lidí s tvrdými tradičními názory")
	check(bool(picks["off"]), "vypnuto: AI se časem svěří (nečeká odmítnutí)")
	w.disclosure_ai = false
	settings.reset()
	w.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ ENet
func _branch(bname: String, cfg: Dictionary) -> Node3D:
	var holder := Node.new()
	holder.name = bname
	add_child(holder)
	get_tree().set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	if cfg.get("mode", "") == "client":
		var c := Node.new()
		c.set_script(GameClockScript)
		c.name = "Clock"
		holder.add_child(c)
		cfg["clock"] = c
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "World"
	w.net_config = cfg
	holder.add_child(w)
	return w


func _client(bname: String, player_name: String) -> Node3D:
	return _branch(bname, {"mode": "client", "address": "127.0.0.1", "port": port, "name": player_name,
		"audio": false, "hud": false, "camera": false, "visuals": false})


func _cmd(net, pid: int, sim: String, action: String, target: String) -> String:
	if net.players.has(pid):
		net.players[pid]["cmd"] = NetSession.Protocol.RateLimiter.new(1000.0, 1000.0, NetSession._now())
	return net.handle_command(pid, sim, action, target)


func _teardown(ws: Array) -> void:
	for w in ws:
		w.net.shutdown()
	await wait_seconds(0.3)
	for w in ws:
		w.get_parent().queue_free()
	await wait_seconds(0.2)


func _enet() -> void:
	section("ENet: dedikovaný server + 2 klienti – pravidla s předsudky")
	clock.total_minutes = T(3, 10)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var server := _branch("PrejServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(server.disclosure_active(), "dedikovaný server má Disclosure zapnuté (výchozí)")
	server.disclosure_ai = false
	var ca := _client("PrejClientA", "Svěřující")
	check(await wait_until(func(): return ca.net.my_sim != "", 6.0), "klient A přivítán s postavou")
	var cb := _client("PrejClientB", "Posluchač")
	check(await wait_until(func(): return cb.net.my_sim != "", 6.0), "klient B přivítán s postavou")
	check(await wait_until(func(): return cb.net.server_rules == server.net.server_rules and not cb.net.server_rules.is_empty(), 3.0),
		"klient dostal pravidla v2")
	check(String(cb.net.server_rules.get("prejudice", "")) == "full", "pravidla nesou předsudky = plně")
	settings.set_value("prejudice", "off", false)
	var both_off := func() -> bool: return String(ca.net.server_rules.get("prejudice", "")) == "off" and String(cb.net.server_rules.get("prejudice", "")) == "off"
	check(await wait_until(both_off, 3.0), "změna na serveru dorazí oběma klientům")
	settings.set_value("prejudice", "full", false)
	check(await wait_until(func(): return String(cb.net.server_rules.get("prejudice", "")) == "full", 3.0), "a zpět")

	section("ENet: coming out postavě jiného hráče = jen vyslechne")
	var sa: Node = server._real_sim(ca.net.my_sim)
	var sb: Node = server._real_sim(cb.net.my_sim)
	check(sa != null and sb != null and sa != sb, "postavy obou hráčů na serveru")
	if sa == null or sb == null:
		await _teardown([ca, cb, server])
		return
	var net = server.net
	var pid_a := int(net.owner_peer_of(String(sa.name)))
	var dc = server.dynamics.disclosure
	var an := String(sa.sim_name)
	_make_queer(sb, "muzi", ["zeny"])
	_make_queer(sa, "zeny", ["zeny"])
	_hostile(sb)
	sb.relationships[an] = -60.0
	sa.relationships[String(sb.sim_name)] = 50.0
	for m in ["full", "off"]:
		settings.set_value("prejudice", m, false)
		_closet(dc, an, "orientation")
		var res: String = _cmd(net, pid_a, String(sa.name), "come_out", String(sb.name))
		check(res == "", "%s: příkaz přijat serverem (%s)" % [m, res])
		var label_ok := true
		var done := false
		for i in 240:
			clock.advance(1.0)
			label_ok = label_ok and String(sa.net_label).findn("orient") < 0 and String(sa.net_label).findn("gender") < 0
			if dc.knows(an, "orientation", String(sb.sim_name)) and String(sa.current_action.get("id", "")) != "come_out":
				done = true
				break
		var r: String = dc.reaction(an, "orientation", String(sb.sim_name))
		check(done and r == "heard", "%s: postava jiného hráče jen vyslechla (AI za hráče nereaguje) – %s" % [m, r])
		check(label_ok, "%s: veřejný štítek bez fasety" % m)
		check(not sa.mood.has_moodlet("coming_out_odmitnuti_" + String(sb.name)), "%s: žádné odmítnutí vymyšlené za hráče" % m)
		await wait_seconds(0.05)
	# Ani při vypnutých předsudcích se „vyslechnutí“ jiného hráče za něj neusadí (hráč za sebe mluví sám).
	settings.set_value("prejudice", "off", false)
	dc.set_meta("day", -5)
	DisclosureHooks._daily(server, dc, server.get_sims(), clock.total_minutes)
	check(dc.reaction(an, "orientation", String(sb.sim_name)) == "heard", "vypnuto: denní krok nemění reakci jiného hráče")
	# Soukromý detail (paměť „Coming out – …“) dostane jen vlastník; klient B ho o postavě A nemá.
	var own_ok := func() -> bool:
		var pa = ca.find_sim(String(sa.name))
		return pa != null and bool(pa.get("has_private")) and JSON.stringify(pa.get("net_detail")).find("Coming out") >= 0
	check(await wait_until(own_ok, 4.0), "vlastník A vidí ve svém soukromém detailu, komu to řekl(a)")
	var pb = cb.find_sim(String(sa.name))
	check(pb != null and not bool(pb.get("has_private")) and JSON.stringify(pb.get("net_detail")).find("Coming out") < 0,
		"klient B soukromý detail postavy A nedostal (jen veřejný štítek)")
	settings.reset()
	await _teardown([ca, cb, server])
