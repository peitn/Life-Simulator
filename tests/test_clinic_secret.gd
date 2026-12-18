extends "res://tests/test_base.gd"
## ClinicSecret + ClinicSecretHooks: tajemství z čekárny polikliniky jako zbraň v rivalitě ((c), 14. 12. 2026).
## Jednotky: bloky (pořadí důvodů, nezletilí, obsah, bez soka, bez setkání, už ví, odstup), reakce posluchače
## (monotonie, meze, rozložení na 2000 hodech), nahlášení oběti, self-reveal, „slyší“ u posluchače jiného hráče
## (žádný hod nerozhoduje za hráče, stejná délka RNG), AI (poctivý nikdy, pomsta, odstrašení), soukromé řádky,
## veřejné repliky bez prozrazení, striktní snímek + fuzz.
## Scéna se skutečným světem: oběť vybírá server (klient nic nepodstrčí), příkaz přes NetSession, veřejný popisek
## neutrální, posluchač ví, odstup / „už ví“, dopady na oběť (jen když se to dozví), docházka na terapii se nemění,
## vypnutá témata, nezletilý, PvP úroveň, AI, uložení hry, výkon.
## Spuštění: godot_run scene=res://tests/test_clinic_secret.tscn
const ClinicSecret := preload("res://scripts/sim/clinic_secret.gd")
const ClinicSecretHooks := preload("res://scripts/sim/clinic_secret_hooks.gd")
const ServerRules := preload("res://scripts/net/server_rules.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")

var clock: Node
var settings: Node
## Slova, která nesmí zaznít nahlas ani být ve veřejném popisku.
const SECRET_WORDS := ["poliklin", "terap", "psychiat", "cvok", "krizov", "klinik"]


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_blocks()
	_units_listener()
	_units_resolve()
	_units_ai()
	_units_texts()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_clinic_secret")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


static func _ctx(met := true, now := 0.0) -> Dictionary:
	return {"met": met, "content": true, "ages": {"a": 30, "l": 30, "v": 30}, "now": now}


static func _leaks(text: String) -> bool:
	var t := text.to_lower()
	for w in SECRET_WORDS:
		if t.find(w) >= 0:
			return true
	return false


# ------------------------------------------------------------------ bloky
func _units_blocks() -> void:
	section("Kdo smí co vynést")
	var c := ClinicSecret.new(3)
	check(c.out_block("A", "A", "V", _ctx()) == "self", "sám sobě ne")
	check(c.out_block("", "L", "V", _ctx()) == "self" and c.out_block("A>B", "L", "V", _ctx()) == "self", "neplatné jméno ne")
	var m := _ctx()
	m["ages"] = {"a": 30, "l": 17, "v": 30}
	check(c.out_block("A", "L", "V", m) == "minor", "nezletilý posluchač ne")
	m["ages"] = {"a": 30, "l": 30, "v": 16}
	check(c.out_block("A", "L", "V", m) == "minor", "nezletilá oběť ne")
	var off := _ctx()
	off["content"] = false
	check(c.out_block("A", "L", "V", off) == "content", "vypnutá témata duševního zdraví: nejde")
	check(c.out_block("A", "L", "", _ctx()) == "no_rival", "bez soka: nejde")
	check(c.out_block("A", "L", "L", _ctx()) == "no_rival" and c.out_block("A", "L", "A", _ctx()) == "no_rival", "oběť = posluchač / já: nejde")
	check(c.out_block("A", "L", "V", _ctx(false)) == "no_secret", "soka jsem na klinice nepotkal(a): není co vynést")
	check(c.out_block("A", "L", "V", _ctx(true, T(2))) == "", "jinak jde")
	c.resolve("A", "L", "V", {}, T(2))
	check(c.out_block("A", "L", "V", _ctx(true, T(5))) == "already_knows", "posluchač už ví: nejde")
	check(c.out_block("A", "K", "V", _ctx(true, T(2, 15))) == "not_now", "odstup %d min" % int(ClinicSecret.OUT_GAP))
	check(c.out_block("A", "K", "W", _ctx(true, T(2, 22))) == "", "po odstupu znovu (jiný sok)")
	check(c.out_block("A", "K", "V", _ctx(true, T(2, 22))) == "again", "stejný sok: odstup %d dní (útlum, Grok #710)" % int(ClinicSecret.VICTIM_GAP / 1440.0))
	check(c.out_block("A", "K", "V", _ctx(true, T(5, 10))) == "", "stejný sok po odstupu znovu")
	var nan := _ctx(true, NAN)
	check(c.out_block("A", "K", "V", nan) == "self", "NaN čas: nejde")
	for code in ["self", "minor", "content", "no_rival", "no_secret", "already_knows", "not_now", "busy", "again", "nothing", "told", "jiné"]:
		var t := ClinicSecret.block_text(code)
		check(t != "" and not _leaks(t.replace("duševního zdraví", "")), "text bloku %s bez prozrazení: %s" % [code, t])


# ------------------------------------------------------------------ posluchač
func _units_listener() -> void:
	section("Reakce posluchače: kdo vynášeče prokoukne, kdo oběť odsoudí")
	var base := ClinicSecret.listener_p({})
	var caring := ClinicSecret.listener_p({"care": 1.0, "own": 1.0, "rel_v": 80.0, "stigma": 0.0})
	var stig := ClinicSecret.listener_p({"care": 0.0, "stigma": 1.0, "rel_v": -40.0})
	check(float(caring["condemn"]) > float(base["condemn"]) and float(base["condemn"]) > float(stig["condemn"]),
		"odsouzení vynášeče roste s péčí, zkušeností a vztahem k oběti (%.2f > %.2f > %.2f)" % [caring["condemn"], base["condemn"], stig["condemn"]])
	check(float(stig["judge"]) > float(base["judge"]) and is_zero_approx(float(caring["judge"])),
		"odsouzení oběti jen se stigmatem (%.2f), kdo sám chodí na terapii, nikdy (%.2f)" % [stig["judge"], caring["judge"]])
	check(float(stig["condemn"]) >= 0.2 and float(stig["judge"]) <= 0.35 and float(caring["condemn"]) <= 0.9,
		"meze: vynášeče prokoukne vždy aspoň 20 %, oběť odsoudí nejvýš 35 %")
	check(is_zero_approx(float(base["judge"])), "běžný posluchač (střední stigma i péče) oběť neodsoudí (%.2f)" % base["judge"])
	var own0 := ClinicSecret.listener_p({"stigma": 0.6})
	var own1 := ClinicSecret.listener_p({"stigma": 0.6, "own": 1.0})
	check(float(own1["judge"]) < float(own0["judge"]) and float(own1["condemn"]) > float(own0["condemn"]),
		"vlastní zkušenost s pomocí tlumí stigma")
	var hate_a := ClinicSecret.listener_p({"rel_a": -80.0})
	var love_a := ClinicSecret.listener_p({"rel_a": 80.0})
	check(float(hate_a["condemn"]) > float(love_a["condemn"]), "kdo vynášeče nesnáší, prokoukne ho snáz")
	var junk := ClinicSecret.listener_p({"stigma": NAN, "care": INF, "rel_v": "x", "own": -5.0})
	var s := float(junk["condemn"]) + float(junk["judge"])
	check(s <= 1.0 + 1e-9 and float(junk["condemn"]) >= 0.2, "nesmysly v číslech nespadnou, součet ≤ 1")
	var worst := 0.0
	for st in [0.0, 0.5, 1.0]:
		for ca in [0.0, 0.5, 1.0]:
			for rv in [-100.0, 0.0, 100.0]:
				var p := ClinicSecret.listener_p({"stigma": st, "care": ca, "rel_v": rv})
				worst = maxf(worst, float(p["condemn"]) + float(p["judge"]))
	check(worst <= 1.0 + 1e-9, "na celé mřížce vstupů je součet pravděpodobností ≤ 1 (%.3f)" % worst)
	section("Nahlášení oběti")
	check(ClinicSecret.report_p("condemned", 90.0) > ClinicSecret.report_p("uneasy", 90.0) and ClinicSecret.report_p("uneasy", 90.0) > ClinicSecret.report_p("judged", 90.0),
		"kdo se zastal, řekne to oběti nejspíš; kdo ji odsoudil, málokdy")
	check(ClinicSecret.report_p("condemned", 100.0) > ClinicSecret.report_p("condemned", -50.0), "blízký spíš než cizí")
	check(ClinicSecret.report_p("heard", 100.0) == 0.0 and ClinicSecret.report_p("condemned", NAN) > 0.0, "„slyší“ (jiný hráč) nikdy automaticky; NaN nespadne")


# ------------------------------------------------------------------ vyhodnocení
func _units_resolve() -> void:
	section("Vyhodnocení na 2000 hodech")
	var c := ClinicSecret.new(77)
	var counts := {"condemned": 0, "uneasy": 0, "judged": 0}
	var rep := 0
	var selfr := 0
	var inp := {"care": 0.8, "stigma": 0.1, "rel_v": 60.0, "own": 0.0}
	var p := ClinicSecret.listener_p(inp)
	for i in 2000:
		var r: Dictionary = c.resolve("A%d" % (i % 50), "L%d" % i, "V%d" % (i % 37), inp, T(1) + float(i))
		counts[String(r["outcome"])] += 1
		rep += 1 if bool(r["reported"]) else 0
		selfr += 1 if bool(r["self_reveal"]) else 0
	var fc := float(counts["condemned"]) / 2000.0
	check(absf(fc - float(p["condemn"])) < 0.04, "podíl odsouzení vynášeče odpovídá modelu (%.3f vs %.3f)" % [fc, p["condemn"]])
	check(selfr > 600 and selfr < 1200, "posluchač si často domyslí, že vynášeč tam byl taky (%d/2000)" % selfr)
	check(rep > 400 and rep < 1500, "oběť se to dozví jen někdy (%d/2000)" % rep)
	check(c.known.size() <= ClinicSecret.MAX_KNOWN and c.outs.size() <= ClinicSecret.MAX_OUTS and c.exposed.size() <= ClinicSecret.MAX_OUTS,
		"limity drží (%d/%d/%d)" % [c.known.size(), c.outs.size(), c.exposed.size()])
	section("Posluchač jiného hráče jen slyší")
	var h := ClinicSecret.new(5)
	var h2 := ClinicSecret.new(5)
	var rh: Dictionary = h.resolve("A", "L", "V", {"heard_only": true, "care": 1.0}, T(1))
	h2.resolve("A", "L", "V", {"care": 1.0}, T(1))
	check(String(rh["outcome"]) == "heard" and not bool(rh["reported"]) and not bool(rh["self_reveal"]),
		"„slyší“: žádná reakce za hráče, nic se automaticky neříká oběti")
	check(h.knows("L", "V") and h.rng.state == h2.rng.state, "ví to, RNG postoupil stejně (determinismus nezávisí na vlastníkovi)")
	section("Pomsta a vzájemné rukojmí")
	var x := ClinicSecret.new(9)
	x.exposed["V>A"] = T(1)
	check(x.was_exposed_by("V", "A") and not x.was_exposed_by("A", "V"), "oběť ví, kdo ji vynesl")
	var rr: Dictionary = x.resolve("V", "L", "A", {}, T(2))
	check(bool(rr["retaliation"]) and int(x.stats["retaliations"]) == 1, "oplácení stejnou mincí se pozná")
	check(x.resolve("A", "A", "V", {}, T(2)).is_empty() and x.resolve("A", "L", "V", {}, INF).is_empty(), "nesmysly: nic")
	x.forget("A")
	var left := true
	for k in x.known.keys() + x.outs.keys() + x.exposed.keys():
		left = left and String(k).find("A") < 0
	check(left and not x.last_t.has("A"), "forget smaže člověka ze všech záznamů")


# ------------------------------------------------------------------ AI
func _units_ai() -> void:
	section("AI: jen velmi nepoctiví, odstrašení, pomsta")
	check(ClinicSecret.ai_p({"honesty": 0.6, "heat": 1.0}) == 0.0, "poctivá postava nikdy")
	check(ClinicSecret.ai_p({"honesty": 0.1, "heat": 0.3}) == 0.0, "slabá rivalita: nikdy")
	var p0 := ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9})
	var pf := ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9, "fear_self": 1.0})
	var pv := ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9, "vindictive_v": 1.0})
	check(p0 > 0.0 and pf < p0 and pv < p0 and p0 <= ClinicSecret.AI_P_MAX,
		"vlastní strach ze stigmatu a pomstychtivá oběť brzdí (%.3f → %.3f / %.3f)" % [p0, pf, pv])
	var pr := ClinicSecret.ai_p({"honesty": 0.4, "heat": 0.1, "revenge": true})
	check(pr > 0.0 and ClinicSecret.ai_p({"honesty": 0.4, "heat": 0.9}) == 0.0, "z pomsty i středně poctivý (%.3f)" % pr)
	check(ClinicSecret.ai_p({"honesty": NAN, "heat": INF}) >= 0.0, "nesmysly nespadnou")
	var g := ClinicSecret.new(1)
	check(g.ai_gate("A", T(3)) and not g.ai_gate("A", T(3, 20)) and g.ai_gate("A", T(4, 10)), "jedna úvaha denně")


# ------------------------------------------------------------------ texty
func _units_texts() -> void:
	section("Veřejné repliky a soukromé řádky")
	for kk in ClinicSecretHooks.LINES:
		for l in ClinicSecretHooks.LINES[kk]:
			check(not _leaks(String(l)), "replika nahlas neprozradí: " + String(l))
	var a: Dictionary = ActionLibrary.get_action("out_clinic")
	check(not a.is_empty() and bool(a.get("player_only", false)) and String(a.get("content", "")) == "mental_health"
		and not _leaks(String(a.get("public_label", "x poliklin"))), "akce: player_only, obsah duševního zdraví, veřejně neutrální")
	check(ServerRules.action_tier("out_clinic") == ServerRules.TIER_HARSH, "PvP: tvrdý konflikt (jako pomluva)")
	var c := ClinicSecret.new(2)
	c.resolve("A", "L", "V", {"care": 1.0, "own": 1.0, "rel_v": 100.0}, T(1))
	c.exposed["V>A"] = T(1)
	c.outs["A>V"]["rep"] = ["L"]
	c.resolve("A", "M", "V", {"care": 0.0, "stigma": 0.0}, T(2))
	if (c.outs["A>V"]["rep"] as Array).has("M"):
		(c.outs["A>V"]["rep"] as Array).erase("M")
	var namef := func(n: String) -> String: return n + "x"
	var pv := "\n".join(c.private_lines("V", namef))
	var pa := "\n".join(c.private_lines("A", namef))
	var pl := "\n".join(c.private_lines("L", namef))
	check(pv.find("Ax") >= 0 and pv.find("Lx") >= 0 and pv.find("Mx") < 0,
		"oběť vidí, kdo vynesl a kdo jí to řekl – ne všechny, kterým to vynášeč řekl", pv)
	check(pa.find("Vynesl(a)") >= 0 and pa.find("Vx") >= 0, "vynášeč vidí, co udělal", pa)
	check(pl.find("Vx") >= 0 and pl.find("Ax") >= 0, "posluchač ví, od koho", pl)
	check(c.private_lines("Z", namef).is_empty(), "nezúčastněný nic")


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Striktní snímek + fuzz")
	var c := ClinicSecret.new(21)
	c.resolve("A", "L", "V", {"care": 1.0}, T(1))
	c.resolve("V", "K", "A", {}, T(2))
	c.exposed["V>A"] = T(2)
	c.ai_gate("A", T(3))
	var snap := c.to_dict()
	check(ClinicSecret.validate_snapshot(snap) == "", "platný snímek", ClinicSecret.validate_snapshot(snap))
	var rt = JSON.parse_string(JSON.stringify(snap))
	var f := ClinicSecret.new(99)
	check(f.from_dict(rt) and JSON.stringify(f.to_dict()) == JSON.stringify(snap), "round trip JSON beze ztráty (včetně RNG)")
	check(f.roll() == c.roll(), "RNG pokračuje stejně po načtení")
	check(ClinicSecret.validate_snapshot(bytes_to_var(var_to_bytes(snap))) == "", "projde binárním uložením")
	var muts: Array = []
	var m1: Dictionary = snap.duplicate(true)
	m1["v"] = ClinicSecret.VERSION + 1  # budoucí verze (od 16. 12. je aktuální v2)
	muts.append(m1)
	var m2: Dictionary = snap.duplicate(true)
	m2["known"]["X|X"] = {"by": "", "t": 1.0}
	muts.append(m2)
	var m3: Dictionary = snap.duplicate(true)
	m3["known"]["L|V"]["t"] = NAN
	muts.append(m3)
	var m4: Dictionary = snap.duplicate(true)
	m4["outs"]["A>V"]["n"] = 0
	muts.append(m4)
	var m5: Dictionary = snap.duplicate(true)
	var many: Array = []
	for i in 20:
		many.append("P%d" % i)
	m5["outs"]["A>V"]["to"] = many
	muts.append(m5)
	var m5b: Dictionary = snap.duplicate(true)
	m5b["outs"]["A>V"].erase("rep")
	muts.append(m5b)
	var m6: Dictionary = snap.duplicate(true)
	m6["exposed"]["V|A"] = 1.0
	muts.append(m6)
	var m7: Dictionary = snap.duplicate(true)
	m7["extra"] = 1
	muts.append(m7)
	var m8: Dictionary = snap.duplicate(true)
	m8["rng"] = "abc"
	muts.append(m8)
	var m9: Dictionary = snap.duplicate(true)
	m9["stats"]["hack"] = 1
	muts.append(m9)
	var m10: Dictionary = snap.duplicate(true)
	m10["last_t"]["x".repeat(80)] = 1.0
	muts.append(m10)
	var m11: Dictionary = snap.duplicate(true)
	m11["known"]["L|V"]["by"] = 5
	muts.append(m11)
	var m12: Dictionary = snap.duplicate(true)
	m12["ai_t"]["A"] = 1.0e30
	muts.append(m12)
	var rejected := 0
	for m in muts:
		var g := ClinicSecret.new(1)
		g.resolve("Q", "R", "S", {}, 5.0)
		var before := JSON.stringify(g.to_dict())
		if ClinicSecret.validate_snapshot(m) != "" and not g.from_dict(m) and JSON.stringify(g.to_dict()) == before:
			rejected += 1
	check(rejected == muts.size() and muts.size() == 13, "poškozené snímky odmítnuty, stav beze změny (%d/%d)" % [rejected, muts.size()])
	check(ClinicSecret.validate_snapshot("x") != "" and ClinicSecret.validate_snapshot(null) != "", "nesmyslné typy odmítnuty")
	var h := ClinicSecret.new(1)
	h.resolve("Q", "R", "S", {}, 5.0)
	check(h.from_dict({}) and h.known.is_empty() and int(h.stats["outs"]) == 0, "prázdný slovník (starší save) = čistý stav")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var junk := [null, -1, 1.0e20, "", "x".repeat(200), [], {}, true, NAN, -INF]
	var keys := ["n", "t", "to", "rep"]
	var ok := 0
	var bad_total := 0
	for i in 200:
		var m: Dictionary = snap.duplicate(true)
		var key: String = keys[rng.randi() % keys.size()]
		var val = junk[rng.randi() % junk.size()]
		# Prázdný seznam posluchačů je platná hodnota (nikomu to oběti neřekl) – to není nesmysl.
		if key in ["to", "rep"] and typeof(val) == TYPE_ARRAY and (val as Array).is_empty():
			continue
		if key == "t" and typeof(val) == TYPE_INT:
			continue  # −1 je platný čas
		bad_total += 1
		m["outs"]["A>V"][key] = val
		if ClinicSecret.validate_snapshot(m) != "":
			ok += 1
	check(bad_total >= 150 and ok == bad_total, "náhodný fuzz: všechny nesmysly odmítnuty (%d/%d)" % [ok, bad_total])


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	# Výchozí domácnost má tři dospělé; čtvrtý (další posluchač) je obyčejná dospělá postava bez zvláštností.
	var hh: Array = Main.HOUSEHOLD.duplicate(true)
	hh.append({"uid": "c5ec00000000000d", "identity": {"first_name": "Karel", "last_name": "Dvořák", "grammar": "m",
		"gender_identity": "muz"}, "body": {"age": 41}, "personality": {"traits": ["knihomol"]}})
	Main.household_override = hh
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "SecretWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "clinic_secret": true,
		"save_directory": "user://test-clinicsecret-%d" % OS.get_process_id()}
	add_child(w)
	Main.household_override = []
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	return w


func _idle(list: Array) -> void:
	for s in list:
		s.player_queue.clear()
		s.command({"id": "cancel"}, null)
		s.state = 0
		s.current_action = {}
		s.think_cooldown = 1.0e9
		s.needs.values["energy"] = 90.0


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(71)
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 4, "aspoň čtyři dospělí (%d)" % adults.size())
	if adults.size() < 4:
		return
	var a = adults[0]
	var l = adults[1]
	var v = adults[2]
	var k = adults[3]
	var sec = w.dynamics.clinic_secret
	check(sec != null and sec.get_script() == ClinicSecret and w.clinic_secret_active(), "HouseholdDynamics.clinic_secret, zapnuto")
	w.clinic_secret_ai = false
	var an := String(a.sim_name)
	var vn := String(v.sim_name)
	_idle([a, l, v, k])

	section("Oběť vybírá server")
	check(w.clinic_secret_command_block(a, l, "out_clinic") == "no_rival", "bez soka nejde")
	w.dynamics.rivalry.feel(an, vn, "status", 0.7, float(clock.total_minutes))
	check(w.clinic_secret_command_block(a, l, "out_clinic") == "no_secret", "sok bez setkání na klinice: není co vynést")
	w.dynamics.clinic.note_meet(an, vn, float(clock.total_minutes))
	check(w.clinic_secret_command_block(a, l, "out_clinic") == "", "sok potkaný na klinice: jde")
	check(w.clinic_secret_victim(a, l) == v and w.clinic_secret_victim(a, v) == null, "oběť = sok; před ním samotným ne")
	check(w.clinic_secret_command_block(a, v, "out_clinic") == "no_rival", "vynést soka před ním samým nejde")
	check(w.net.handle_command(0, String(a.name), "out_clinic", "") != "", "bez posluchače odmítnuto")
	check(w.net.handle_command(0, String(a.name), "out_clinic", String(a.name)) != "", "sám sobě odmítnuto")
	var age0: int = l.intimacy.age
	l.intimacy.age = 17
	check(w.clinic_secret_command_block(a, l, "out_clinic") == "minor", "nezletilý posluchač: nejde")
	l.intimacy.age = age0
	var vage: int = v.intimacy.age
	v.intimacy.age = 17
	check(w.clinic_secret_victim(a, l) == null and w.clinic_secret_command_block(a, l, "out_clinic") == "no_secret",
		"nezletilý sok se jako oběť nevybírá")
	v.intimacy.age = vage

	section("Příkaz hráče přes NetSession")
	var therapy_before := JSON.stringify(w.dynamics.therapy.to_dict())
	var clinic_before := JSON.stringify(w.dynamics.clinic.crisis)
	var rumors0: int = w.gossip.rumors.size()
	check(w.net.handle_command(0, String(a.name), "out_clinic", String(l.name)) == "", "příkaz přijat")
	var leak := false
	var saw := false
	for i in 120:
		clock.advance(1.0)
		var pub := "%s %s %s %s" % [a.net_label, a.net_speech, l.net_label, l.net_speech]
		leak = leak or _leaks(pub)
		if String(a.current_action.get("id", "")) == "out_clinic":
			saw = true
		if saw and String(a.current_action.get("id", "")) != "out_clinic":
			break
	check(saw and not leak, "proběhlo; veřejně nic o klinice (%s / %s)" % [a.net_label, l.net_speech])
	check(sec.knows(String(l.sim_name), vn), "posluchač teď ví")
	check(w.gossip.rumors.size() == rumors0, "žádný drb v síti drbů (psychika nikdy není drb)")
	check(int(sec.stats["outs"]) == 1, "jedno vynesení")
	var lm := false
	for m in l.memories:
		lm = lm or String(m["text"]).find(String(v.first_name())) >= 0 and String(m["text"]).find("poliklin") >= 0
	check(lm, "posluchač si to pamatuje (soukromě)")
	check(w.clinic_secret_command_block(a, l, "out_clinic") == "already_knows", "znovu stejnému: už ví")
	check(w.clinic_secret_command_block(a, k, "out_clinic") == "not_now", "hned dalšímu: odstup")
	check(w.net.handle_command(0, String(a.name), "out_clinic", String(k.name)) == a.gendered(ClinicSecret.block_text("not_now")),
		"server vysvětlí odstup")
	check(JSON.stringify(w.dynamics.therapy.to_dict()) == therapy_before and JSON.stringify(w.dynamics.clinic.crisis) == clinic_before,
		"terapie ani krizové centrum oběti se nemění (hledání pomoci se netrestá)")

	section("Oběť se to dozví")
	_idle([a, l, v, k])
	var rel0 := float(v.relationships.get(an, 0.0))
	var stress0 := float(v.mental.stress)
	var heat0: float = w.dynamics.rivalry.heat(vn, an, float(clock.total_minutes))
	ClinicSecretHooks._victim_learns(w, a, l, v, "condemned", 1.0, float(clock.total_minutes))
	check(float(v.relationships.get(an, 0.0)) < rel0 and float(v.mental.stress) > stress0, "vztah k vynášeči dolů, stres nahoru")
	check(w.dynamics.rivalry.heat(vn, an, float(clock.total_minutes)) > heat0, "rivalita oplátkou")
	check(v.mood.has_moodlet("vynesene_tajemstvi") and v.mood.has_moodlet("zastal_se"), "stud + opora od toho, kdo se zastal")
	check(not _leaks(v.net_label + v.net_speech), "veřejně nic")
	section("Vzájemné rukojmí: oběť může oplatit")
	sec.exposed[vn + ">" + an] = float(clock.total_minutes)
	w.dynamics.rivalry.feel(vn, an, "status", 0.6, float(clock.total_minutes))
	check(w.clinic_secret_victim(v, k) == a and w.clinic_secret_command_block(v, k, "out_clinic") == "",
		"setkání je oboustranné – oběť zná tajemství vynášeče")
	var pv := "\n".join(ClinicSecretHooks.private_lines(w, v))
	check(pv.find(String(a.first_name())) >= 0 and pv.find("(a)") < 0, "soukromý řádek oběti (rod vyřešen)", pv)

	section("Vypnutá témata duševního zdraví")
	settings.set_value("mental_health", "off", false)
	check(w.clinic_secret_command_block(v, k, "out_clinic") == "content", "vypnuto: nejde")
	check(ClinicSecretHooks.private_lines(w, v).is_empty(), "vypnuto: žádné soukromé řádky")
	check(ClinicSecretHooks.ai_choice(w, a).is_empty(), "vypnuto: AI nic")
	settings.set_value("mental_health", "full", false)

	section("PvP úroveň se posuzuje podle oběti")
	check(ServerRules.block("open", "soft", "open", ServerRules.action_tier("out_clinic")) == "target",
		"oběť s mírnými konflikty: tvrdý útok jiného hráče neprojde")

	section("AI")
	w.clinic_secret_ai = true
	_idle([a, l, v, k])
	sec.known.clear()
	sec.last_t.clear()
	sec.outs.clear()
	a.hexaco["honesty"] = 0.9
	sec.ai_t.erase(an)
	check(w.clinic_secret_ai_choice(a).is_empty() and not sec.ai_t.has(an), "poctivý: nic, nic se nezapisuje")
	a.hexaco["honesty"] = -0.95
	w.dynamics.rivalry.feel(an, vn, "status", 0.9, float(clock.total_minutes))
	l.relationships[vn] = 60.0
	l.relationships[an] = 10.0
	k.relationships[vn] = 30.0
	k.relationships[an] = 10.0
	var picks := 0
	var bad_target := 0
	for i in 300:
		sec.ai_t.erase(an)
		var ch: Dictionary = w.clinic_secret_ai_choice(a)
		if not ch.is_empty():
			picks += 1
			if ch["target"] == v or ch["target"] == a or String(ch["id"]) != "out_clinic":
				bad_target += 1
	check(picks > 5 and picks < 120 and bad_target == 0, "velmi nepoctivý se silným sokem občas (%d/300), nikdy před obětí" % picks)
	sec.ai_t.erase(an)
	w.clinic_secret_ai_choice(a)
	var st: int = sec.rng.state
	check(w.clinic_secret_ai_choice(a).is_empty() and sec.rng.state == st, "podruhé týž den nic (hod se netáhne)")
	w.clinic_secret_ai = false

	section("Uložení hry")
	for s in w.sims:
		s.think_cooldown = 1.0
	var cap: Dictionary = GameSave.capture(w, true)
	check(bool(cap.get("ok", false)), "GameSave.capture", str(cap.get("reason", "")))
	var data: Dictionary = (cap.get("data", {}) as Dictionary).duplicate(true)
	check(data.get("dynamics", {}).has("clinic_secret"), "sekce dynamics.clinic_secret")
	var before := JSON.stringify(sec.to_dict())
	w.dynamics.clinic_secret = ClinicSecret.new()
	var ap: Dictionary = GameSave.apply(w, data.duplicate(true), true)
	check(bool(ap.get("ok", false)) and JSON.stringify(w.dynamics.clinic_secret.to_dict()) == before, "přežije uložení", str(ap).substr(0, 120))
	var bad: Dictionary = data.duplicate(true)
	bad["dynamics"]["clinic_secret"]["known"] = {"x": 1}
	var ap_bad: Dictionary = GameSave.apply(w, bad, true)
	check(not bool(ap_bad.get("ok", true)) and String(ap_bad.get("reason", "")) == "bad_clinic_secret", "poškozená sekce: save odmítnut", str(ap_bad))
	var old: Dictionary = data.duplicate(true)
	old["dynamics"].erase("clinic_secret")
	var ap2: Dictionary = GameSave.apply(w, old, true)
	check(bool(ap2.get("ok", false)) and w.dynamics.clinic_secret.known.is_empty(), "starší save bez sekce: čistý stav", str(ap2).substr(0, 120))

	section("Výkon")
	var live: Array = w.sims.duplicate()
	var t0 := Time.get_ticks_usec()
	for i in 2000:
		ClinicSecretHooks.ai_choice(w, live[i % live.size()])
	var us := float(Time.get_ticks_usec() - t0) / 2000.0
	check(us < 200.0, "ai_choice %.1f µs/volání" % us)
	w.queue_free()
	await get_tree().process_frame
