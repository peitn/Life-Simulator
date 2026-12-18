extends "res://tests/test_base.gd"
## LearnedSilence + LearnedSilenceHooks: naučené mlčení po odbytí ((g)/(a), 14. 12. 2026 večer).
## Jednotky: učení (vůči člověku / k tématu / obecně, citlivost, rozšíření při víc lidech), líný útlum, zúžená volba
## (BLOCK), hojení (korektivní zkušenost, omluva, terapie – terapie nesahá na mlčení vůči lidem), váhy a srážky
## (nikdy zákaz), stropy a pročištění, soukromé řádky (téma jen při povoleném obsahu), striktní snímek + fuzz.
## Scéna: odbytý rozhovor o jizvě přes ChapterEchoHooks → mlčení → server (NetSession) odmítne talk_past s vysvětlením;
## dobrý rozhovor jinde hojí; svěření (SimAgent._start_confide) učí mlčení; AI váha svěření a výběr pro otevření se;
## přijatá nabídka hůř; omluva; vypnutý modul nic nedělá; uložení hry (round-trip, poškozená sekce, starší save); výkon.
## Spuštění: godot_run scene=res://tests/test_learned_silence.tscn
const LS := preload("res://scripts/sim/learned_silence.gd")
const LSH := preload("res://scripts/sim/learned_silence_hooks.gd")
const ChapterEcho := preload("res://scripts/sim/chapter_echo.gd")
const ChapterEchoHooks := preload("res://scripts/sim/chapter_echo_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")

var clock: Node
var settings: Node
const ALL := {"mental_health": true, "addiction": true}
const DAY := 1440.0


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_learn()
	_units_decay()
	_units_heal()
	_units_weights()
	_units_caps()
	_units_lines()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_learned_silence")


static func _nf(n: String) -> String:
	return n


static func _gf(_n: String, t: String) -> String:
	return t.replace("(a)", "")


# ------------------------------------------------------------------ učení
func _units_learn() -> void:
	section("Učení po odbytí")
	check(is_equal_approx(LS.sensitivity(0.5, 0.0), 1.0), "citlivost: průměr = 1,0")
	check(LS.sensitivity(1.0, 1.0) == LS.SENS_MAX and LS.sensitivity(0.0, 0.0) >= LS.SENS_MIN, "citlivost v mezích")
	check(LS.sensitivity(NAN, INF) >= LS.SENS_MIN and LS.sensitivity(NAN, INF) <= LS.SENS_MAX, "citlivost: NaN/∞ bezpečně")
	check(LS.sensitivity(1.0, 0.0) > LS.sensitivity(0.0, 0.0) and LS.sensitivity(0.5, 1.0) > LS.sensitivity(0.5, 0.0),
		"emocionálnější / depresivnější se naučí rychleji")
	var ls := LS.new()
	var r: Dictionary = ls.learn("Eva", "Petr", "money", 1.0, 0.0)
	check(is_equal_approx(float(r["by"]), 0.5) and is_equal_approx(float(r["th"]), 0.3) and is_equal_approx(float(r["g"]), 0.12),
		"první odbytí: vůči člověku 0,5, téma 0,3, obecně 0,12", str(r))
	check(not bool(r["spread"]) and not bool(r["newly_blocked"]), "jeden člověk: bez rozšíření, bez blokace")
	check(ls.toward("Eva", "Jana", 0.0) == 0.0 and ls.theme_of("Eva", "love", 0.0) == 0.0, "jiný člověk / téma netknuté")
	var r2: Dictionary = ls.learn("Eva", "Petr", "money", 1.0, 10.0)
	check(is_equal_approx(float(r2["by"]), 0.75), "druhé odbytí od téhož: klesající přírůstek (0,75)")
	check(not ls.blocked("Eva", "Petr", 10.0), "po dvou odbytích při průměrné citlivosti ještě volba zůstává")
	var r3: Dictionary = ls.learn("Eva", "Petr", "money", 1.0, 20.0)
	check(bool(r3["newly_blocked"]) and ls.blocked("Eva", "Petr", 20.0), "po třetím: „tomuhle už to neřeknu“ (%.3f)" % float(r3["by"]))
	var g_before := ls.general("Eva", 30.0)
	var r4: Dictionary = ls.learn("Eva", "Jana", "", 1.0, 30.0)
	check(bool(r4["spread"]), "odbyl další člověk v okně 30 dní → rozšíření")
	check(ls.general("Eva", 30.0) - g_before > LS.GAIN_G * (1.0 - g_before) + 0.001, "rozšíření: obecné mlčení skočí víc")
	var ls2 := LS.new()
	ls2.learn("Eva", "Petr", "", 1.0, 0.0)
	var r5: Dictionary = ls2.learn("Eva", "Jana", "", 1.0, 40.0 * DAY)
	check(not bool(r5["spread"]), "mimo okno 30 dní: bez rozšíření")
	var hi := LS.new()
	var lo := LS.new()
	hi.learn("A", "B", "", 1.5, 0.0)
	lo.learn("A", "B", "", 0.5, 0.0)
	check(hi.toward("A", "B", 0.0) > lo.toward("A", "B", 0.0), "vyšší citlivost = silnější mlčení")
	check(ls.learn("Eva", "Eva", "", 1.0, 0.0).is_empty(), "sám sebe neodbyde")
	check(ls.learn("", "Petr", "", 1.0, 0.0).is_empty() and ls.learn("Eva", "x".repeat(65), "", 1.0, 0.0).is_empty(), "neplatná jména")
	check(ls.learn("Eva", "Petr", "", 1.0, NAN).is_empty(), "NaN čas odmítnut")
	var rb: Dictionary = LS.new().learn("Eva", "Petr", "nesmysl", 1.0, 0.0)
	check(not rb.is_empty() and float(rb["th"]) == 0.0, "neznámé téma = bez tématu")
	var big := LS.new()
	for i in 30:
		big.learn("Eva", "Petr", "money", 1.5, float(i))
	check(big.toward("Eva", "Petr", 30.0) <= 1.0 and big.general("Eva", 30.0) <= 1.0 and big.theme_of("Eva", "money", 30.0) <= 1.0,
		"hodnoty nikdy nad 1")


# ------------------------------------------------------------------ útlum
func _units_decay() -> void:
	section("Líný útlum")
	var ls := LS.new()
	ls.learn("Eva", "Petr", "money", 1.0, 0.0)
	var v0 := ls.toward("Eva", "Petr", 0.0)
	var v90 := ls.toward("Eva", "Petr", 90.0 * DAY)
	check(absf(v90 - v0 / exp(1.0)) < 0.001, "vůči člověku: po 90 dnech 1/e (%.3f)" % v90)
	check(absf(ls.theme_of("Eva", "money", 60.0 * DAY) - 0.3 / exp(1.0)) < 0.001, "téma: τ 60 dní")
	check(absf(ls.general("Eva", 45.0 * DAY) - 0.12 / exp(1.0)) < 0.001, "obecně: τ 45 dní")
	check(ls.toward("Eva", "Petr", -100.0) == v0, "čas pozpátku: uložená hodnota (nic neroste)")
	# Čtení nemění stav (determinismus nezávislý na tom, kdo se kdy podíval).
	var snap := JSON.stringify(ls.to_dict())
	for i in 50:
		ls.toward("Eva", "Petr", float(i) * DAY)
		ls.reluctance("Eva", "Petr", "money", float(i) * DAY)
	check(JSON.stringify(ls.to_dict()) == snap, "čtení nemění stav")
	# Zablokované mlčení se samo časem uvolní.
	var b := LS.new()
	for i in 3:
		b.learn("Eva", "Petr", "", 1.0, float(i))
	check(b.blocked("Eva", "Petr", 3.0) and not b.blocked("Eva", "Petr", 30.0 * DAY), "blokace se časem uvolní (nikdy navždy)")


# ------------------------------------------------------------------ hojení
func _units_heal() -> void:
	section("Cesty ven")
	var ls := LS.new()
	for i in 3:
		ls.learn("Eva", "Petr", "money", 1.0, float(i))
	ls.learn("Eva", "Jana", "money", 1.0, 5.0)
	var g0 := ls.general("Eva", 10.0)
	var th0 := ls.theme_of("Eva", "money", 10.0)
	var p0 := ls.toward("Eva", "Petr", 10.0)
	check(ls.heal("Eva", "Karel", "money", 0.5, 10.0) < 0.0 and ls.general("Eva", 10.0) == g0, "slabý rozhovor (q < 0,6) nehojí")
	var d: float = ls.heal("Eva", "Karel", "money", 0.9, 10.0)
	check(d > 0.0 and ls.general("Eva", 10.0) < g0 and ls.theme_of("Eva", "money", 10.0) < th0, "korektivní zkušenost s jiným: obecně i téma dolů")
	check(is_equal_approx(ls.toward("Eva", "Petr", 10.0), p0), "…ale mlčení vůči Petrovi zůstává (to se řeší s ním)")
	ls.heal("Eva", "Petr", "money", 0.9, 11.0)
	check(ls.toward("Eva", "Petr", 11.0) < p0 * 0.5, "povedený rozhovor s tím, kdo odbyl: mlčení vůči němu klesne")
	var ap := LS.new()
	for i in 3:
		ap.learn("Eva", "Petr", "", 1.0, float(i))
	var a0 := ap.toward("Eva", "Petr", 5.0)
	check(ap.apology("Eva", "Petr", false, 5.0) and absf(ap.toward("Eva", "Petr", 5.0) - a0 * 0.75) < 0.001, "omluva „uvidíme“: ×0,75")
	var a1 := ap.toward("Eva", "Petr", 6.0)
	check(ap.apology("Eva", "Petr", true, 6.0) and absf(ap.toward("Eva", "Petr", 6.0) - a1 * 0.4) < 0.001, "přijatá omluva: ×0,4")
	check(not ap.blocked("Eva", "Petr", 6.0), "po omluvě se volba vrací")
	check(not ap.apology("Eva", "Jana", true, 6.0), "omluva od někoho, kdo neodbyl: nic")
	var th := LS.new()
	th.learn("Eva", "Petr", "mind", 1.0, 0.0)
	var tg := th.general("Eva", 1.0)
	var tp := th.toward("Eva", "Petr", 1.0)
	var tt := th.theme_of("Eva", "mind", 1.0)
	check(th.therapy("Eva", 1.0, 1.0) and th.general("Eva", 1.0) < tg and th.theme_of("Eva", "mind", 1.0) < tt, "terapie tlumí obecné i téma")
	check(absf(th.toward("Eva", "Petr", 1.0) - tp * 0.9) < 0.001, "terapie mlčení vůči lidem jen mírně (×0,9)")
	var hs := LS.new()
	var hl := LS.new()
	for x in [hs, hl]:
		x.learn("Eva", "Petr", "", 1.0, 0.0)
	hs.heal("Eva", "Karel", "", 0.8, 1.0, 1.5)
	hl.heal("Eva", "Karel", "", 0.8, 1.0, 0.5)
	check(hs.general("Eva", 1.0) < hl.general("Eva", 1.0), "citlivější cítí silněji i vyslechnutí (hojení × citlivost)")
	check(not th.therapy("Eva", 0.0, 1.0) and not th.therapy("Nikdo", 1.0, 1.0), "terapie bez účinku / bez dat: nic")
	# Hojení je multiplikativní – nikdy pod 0 a nedá se „farmit“ do záporu.
	for i in 40:
		th.heal("Eva", "Karel", "mind", 1.0, 2.0 + float(i))
	check(th.general("Eva", 50.0) >= 0.0, "opakované hojení nikdy pod 0")
	# Pročištění: vybledlé záznamy zmizí, subjekt bez ničeho živého taky.
	var pr := LS.new()
	pr.learn("Eva", "Petr", "", 0.5, 0.0)
	pr.heal("Eva", "Karel", "", 1.0, 400.0 * DAY)
	check(not pr.subjects.has("Eva"), "po roce a dobrém rozhovoru: záznam pročištěn")


# ------------------------------------------------------------------ váhy
func _units_weights() -> void:
	section("Působení: nikdy zákaz, jen méně")
	var ls := LS.new()
	check(ls.target_weight("Eva", "Petr", "", 0.0) == 1.0 and ls.accept_penalty("Eva", "Petr", "", 0.0) == 0.0, "bez dat: beze změny")
	for i in 6:
		ls.learn("Eva", "Petr", "money", 1.5, float(i))
	ls.learn("Eva", "Jana", "money", 1.5, 10.0)
	var wp := ls.target_weight("Eva", "Petr", "money", 10.0)
	var wk := ls.target_weight("Eva", "Karel", "money", 10.0)
	var wk2 := ls.target_weight("Eva", "Karel", "love", 10.0)
	check(wp >= 0.15 and wp < wk and wk < wk2 and wk2 < 1.0, "váha: odbyvatel < cizí o tématu < cizí o jiném < 1 (%.2f %.2f %.2f)" % [wp, wk, wk2])
	check(ls.accept_penalty("Eva", "Petr", "money", 10.0) <= 0.45 and ls.accept_penalty("Eva", "Petr", "money", 10.0) > 0.3, "srážka přijetí ≤ 0,45")
	var base := ChapterEcho.accept_p({"rel": 50.0, "theme": "money"})
	var low := ChapterEcho.accept_p({"rel": 50.0, "theme": "money", "silence": 0.4})
	check(low < base and low >= 0.05, "přijetí nabídky s mlčením nižší, nikdy pod 0,05")
	check(ChapterEcho.accept_p({"rel": 50.0, "theme": "money", "silence": 99.0}) >= 0.05
		and ChapterEcho.accept_p({"rel": 50.0, "theme": "money", "silence": NAN}) == base, "srážka oříznutá, NaN ignorováno")
	check(ChapterEcho.block_text("silenced") != "" and ChapterEcho.block_text("silenced").find("(a)") < 0, "text zúžené volby bez cizího rodu")


# ------------------------------------------------------------------ stropy
func _units_caps() -> void:
	section("Stropy")
	var ls := LS.new()
	for i in 20:
		ls.learn("Eva", "P%d" % i, "", 1.0, float(i))
	check((ls.subjects["Eva"]["by"] as Dictionary).size() == LS.MAX_BY, "lidé na subjekt ≤ %d" % LS.MAX_BY)
	check((ls.subjects["Eva"]["recent"] as Array).size() <= LS.MAX_RECENT, "nedávná odbytí ≤ %d" % LS.MAX_RECENT)
	check((ls.subjects["Eva"]["by"] as Dictionary).has("P19"), "nejnovější člověk zůstává")
	var many := LS.new()
	for i in 80:
		many.learn("S%02d" % i, "X", "", 1.0, float(i))
	check(many.subjects.size() == LS.MAX_SUBJECTS, "subjekty ≤ %d" % LS.MAX_SUBJECTS)
	check(many.subjects.has("S79"), "nový subjekt se při plném stropu sám nevyhodí")


# ------------------------------------------------------------------ řádky
func _units_lines() -> void:
	section("Soukromé řádky")
	var ls := LS.new()
	check(ls.private_lines("Eva", 0.0, ALL, _nf, _gf).is_empty(), "bez dat: nic")
	for i in 3:
		ls.learn("Eva", "Petr", "mind", 1.0, float(i))
	ls.learn("Eva", "Jana", "money", 1.0, 5.0)
	var l := "\n".join(ls.private_lines("Eva", 5.0, ALL, _nf, _gf))
	check(l.find("s Petr o tom mluvit nebudu") >= 0, "zablokovaný: „s … o tom mluvit nebudu“", l)
	check(l.find("před Jana") >= 0, "slabší: „před … si to radši nechávám“", l)
	check(l.find("hlava") >= 0, "téma hlava se zapnutým obsahem", l)
	var off := "\n".join(ls.private_lines("Eva", 5.0, {"mental_health": false, "addiction": true}, _nf, _gf))
	check(off.find("hlava") < 0 and off.find("Petr") >= 0, "vypnuté duševní zdraví: téma skryté, vztahy zůstávají", off)
	var digits := false
	for ch in l:
		digits = digits or ch in "0123456789"
	check(not digits, "bez čísel")
	check(ls.private_lines("Petr", 5.0, ALL, _nf, _gf).is_empty(), "cizí mlčení v mém HUD není")
	var g := LS.new()
	g.learn("Eva", "A", "", 1.5, 0.0)
	g.learn("Eva", "B", "", 1.5, 1.0)
	g.learn("Eva", "C", "", 1.5, 2.0)
	var gl := "\n".join(g.private_lines("Eva", 3.0, ALL, _nf, _gf))
	check(gl.find("Stejně to nikoho nezajímá") >= 0 and gl.find("Nemusí mít pravdu") >= 0, "obecná myšlenka s dovětkem", gl)


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Striktní snímek + fuzz")
	var ls := LS.new()
	for i in 3:
		ls.learn("Eva", "Petr", "money", 1.2, float(i))
	ls.learn("Jana", "Eva", "", 0.8, 9.0)
	ls.apology("Eva", "Petr", true, 12.0)
	var d := ls.to_dict()
	check(LS.validate_snapshot(d) == "", "platný snímek", LS.validate_snapshot(d))
	var j = JSON.parse_string(JSON.stringify(d))
	var r := LS.new()
	check(r.from_dict(j) and JSON.stringify(r.to_dict()) == JSON.stringify(d), "round-trip přes JSON (inty jako floaty)")
	check(is_equal_approx(r.toward("Eva", "Petr", 100.0), ls.toward("Eva", "Petr", 100.0)), "obnovená hodnota stejná")
	check(r.from_dict({}) and r.subjects.is_empty(), "prázdný slovník = starší save, čistý stav")
	var fut := d.duplicate(true)
	fut["v"] = 2
	var keep := LS.new()
	keep.learn("X", "Y", "", 1.0, 0.0)
	check(not keep.from_dict(fut) and keep.subjects.has("X"), "budoucí verze odmítnuta, stav beze změny")
	var bads: Array = []
	var b1 := d.duplicate(true); b1["extra"] = 1; bads.append(b1)
	var b2 := d.duplicate(true); b2["subjects"]["Eva"]["g"]["v"] = 1.5; bads.append(b2)
	var b3 := d.duplicate(true); b3["subjects"]["Eva"]["g"]["v"] = NAN; bads.append(b3)
	var b4 := d.duplicate(true); b4["subjects"]["Eva"]["th"]["nesmysl"] = {"v": 0.1, "t": 0.0}; bads.append(b4)
	var b5 := d.duplicate(true); b5["subjects"]["Eva"]["by"]["Eva"] = {"v": 0.1, "t": 0.0}; bads.append(b5)
	var b6 := d.duplicate(true); b6["subjects"]["x".repeat(65)] = b6["subjects"]["Eva"]; bads.append(b6)
	var b7 := d.duplicate(true); b7["subjects"]["Eva"]["n"] = -1; bads.append(b7)
	var b8 := d.duplicate(true); b8["subjects"]["Eva"]["recent"] = [{"n": "A", "t": "x"}]; bads.append(b8)
	var b9 := d.duplicate(true); b9["subjects"]["Eva"]["by"]["Petr"]["extra"] = 0; bads.append(b9)
	var b10 := d.duplicate(true); b10["stats"]["learned"] = -5; bads.append(b10)
	var b11 := d.duplicate(true)
	for i in 13:
		b11["subjects"]["Eva"]["by"]["Z%d" % i] = {"v": 0.1, "t": 0.0}
	bads.append(b11)
	var b12 := d.duplicate(true); b12["subjects"] = []; bads.append(b12)
	var rejected := 0
	for b in bads:
		if LS.validate_snapshot(b) != "":
			rejected += 1
	check(rejected == bads.size(), "ruční poškození odmítnuta (%d/%d)" % [rejected, bads.size()])
	# Náhodný fuzz: mutace hodnot na nesmysly nesmí shodit ani projít s nesmyslem.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var junk := [null, -1, 2.5, NAN, INF, "x", [], {}, true, 1 << 50]
	var crashed := false
	var passed_bad := 0
	for i in 300:
		var m := d.duplicate(true)
		var s: Dictionary = m["subjects"]["Eva"]
		var which := rng.randi() % 6
		var v = junk[rng.randi() % junk.size()]
		match which:
			0: s["g"]["v"] = v
			1: s["g"]["t"] = v
			2: s["by"]["Petr"]["v"] = v
			3: s["n"] = v
			4: s["recent"] = v
			5: m["v"] = v
		var res := LS.validate_snapshot(m)
		var x := LS.new()
		var ok := x.from_dict(m)
		if ok != (res == ""):
			crashed = true
		if res == "":
			# Projít smí jen hodnota, která je náhodou platná (např. 2.5 jako čas, true nikdy).
			var vv = v
			# Výjimka: prázdný seznam nedávných odbytí je platný stav.
			if (not (typeof(vv) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(vv))) and not (which == 4 and typeof(vv) == TYPE_ARRAY and (vv as Array).is_empty()):
				passed_bad += 1
	check(not crashed and passed_bad == 0, "fuzz 300×: from_dict ⇔ validate, žádný nesmysl neprošel (%d)" % passed_bad)


# ------------------------------------------------------------------ scéna
func _world(seed: int, silence: bool = true) -> Node:
	clock.total_minutes = 1440.0 + 9.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "SilenceWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "chapter_echo": true,
		"learned_silence": silence, "save_directory": "user://test-silence-%d" % OS.get_process_id()}
	add_child(w)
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


func _adults(w) -> Array:
	var out: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			out.append(s)
	return out


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(73)
	var ad := _adults(w)
	check(ad.size() >= 3, "aspoň tři dospělí (%d)" % ad.size())
	if ad.size() < 3:
		return
	var a = ad[0]
	var b = ad[1]
	var c = ad[2]
	var ls = w.dynamics.silence
	var echo = w.dynamics.chapter_echo
	check(ls != null and ls.get_script() == LS and w.silence_active(), "HouseholdDynamics.silence, zapnuto")
	w.echo_ai = false
	for pr in [[a, b], [b, a]]:
		pr[0].relationships[String(pr[1].sim_name)] = 70.0
	for pr in [[a, c], [c, a]]:
		pr[0].relationships[String(pr[1].sim_name)] = -60.0
	echo.on_closed(String(a.sim_name), {"t": "money", "a": 1, "b": 2, "peak": "crisis", "end": "scar", "c": 3},
		[{"name": String(b.sim_name), "adult": true, "rel": 70.0}], ALL)
	check(not echo.list_of(String(a.sim_name)).is_empty(), "A má jizvu „peníze“")

	section("Odbytý rozhovor o jizvě → mlčení")
	_idle([a, b, c])
	var ev: Dictionary = w.echo_start(a, c, "talk_past")
	check(String(ev.get("outcome", "")) == "brushed", "nepřítel to odbyde")
	var an := String(a.sim_name)
	var cn := String(c.sim_name)
	var now := float(clock.total_minutes)
	check(ls.toward(an, cn, now) > 0.2 and ls.theme_of(an, "money", now) > 0.1 and ls.general(an, now) > 0.0,
		"mlčení vůči C, k penězům i obecně (%.2f)" % ls.toward(an, cn, now))
	check(float(a.ledger.grudge(cn)) > 0.0, "odbytí je drobná křivda (jde se omluvit)")
	var tries := 1
	while w.echo_command_block(a, c, "talk_past") == "" and tries < 8:
		_idle([a, b, c])
		w.echo_start(a, c, "talk_past")
		tries += 1
	check(w.echo_command_block(a, c, "talk_past") == "silenced", "po %d odbytích: zúžená volba (silenced)" % tries)
	check(w.echo_command_block(a, b, "talk_past") == "", "s B mluvit dál jde")
	var srv: String = w.net.handle_command(0, String(a.name), "talk_past", String(c.name))
	check(srv == a.gendered(ChapterEcho.block_text("silenced")), "server odmítne a vysvětlí (%s)" % srv)
	var mem_block := false
	for m in a.memories:
		mem_block = mem_block or String(m["text"]).find("už mluvit nebudu") >= 0
	check(mem_block, "vzpomínka „s … o tom už mluvit nebudu“")
	var pl := "\n".join(LSH.private_lines(w, a))
	check(pl.find(String(c.first_name())) >= 0 and pl.find("nebudu") >= 0, "soukromý řádek vlastníka", pl)
	check(LSH.private_lines(w, c).is_empty() and LSH.private_lines(w, b).is_empty(), "jiní mé mlčení nevidí")
	var main_lines := "\n".join(w.relationship_lines(a))
	check(main_lines.find("Mlčení") >= 0, "řádky jsou v souhrnu soukromých řádků HUD")

	section("Nabídka od toho, kdo odbyl: přijetí hůř")
	var pen: float = LSH.reluctance(w, a, c, "money")
	check(pen > 0.7, "zdrženlivost vůči C vysoká (%.2f)" % pen)
	var p_b := ChapterEcho.accept_p({"rel": 50.0, "theme": "money", "silence": 0.45 * LSH.reluctance(w, a, b, "money")})
	var p_c := ChapterEcho.accept_p({"rel": 50.0, "theme": "money", "silence": 0.45 * pen})
	check(p_c < p_b, "stejný vztah: nabídka od C přijata spíš ne (%.2f < %.2f)" % [p_c, p_b])

	section("AI: komu se otevřu")
	_idle([a, b, c])
	a.relationships[cn] = 90.0   # i kdyby C teď byl(a) nejbližší, AI za ním nepůjde – zablokováno
	var to_c := 0
	var picks := 0
	w.echo_ai = true
	for i in 120:
		echo.ai_t.erase(an)
		echo.list_of(an)[0]["eased"] = 0.1
		var ch: Dictionary = w.echo_ai_choice(a)
		if not ch.is_empty() and String(ch["id"]) == "talk_past":
			picks += 1
			if ch["target"] == c:
				to_c += 1
	w.echo_ai = false
	check(to_c == 0 and picks > 0, "AI se otevírá B, ne C (%d výběrů)" % picks)
	a.relationships[cn] = -60.0
	check(a.silence_target_weight(c, "confide") < a.silence_target_weight(b, "confide"), "planner: svěřit se C má menší váhu")
	check(a.silence_target_weight(c, "chat") == 1.0, "běžný rozhovor mlčení nebrzdí")
	check(a.silence_target_weight(c, "confide") >= 0.15, "nikdy zákaz (≥ 0,15)")

	section("Korektivní zkušenost")
	_idle([a, b, c])
	var g0: float = ls.general(an, float(clock.total_minutes))
	var ev2: Dictionary = w.echo_start(a, b, "talk_past")
	check(String(ev2.get("outcome", "")) == "talk", "B vyslechne (%s)" % str(ev2.get("outcome")))
	check(ls.general(an, float(clock.total_minutes)) < g0, "obecné mlčení po dobrém rozhovoru klesne")
	check(w.echo_command_block(a, c, "talk_past") == "silenced", "…mlčení vůči C to samo nespraví")

	section("Omluva")
	var pc0: float = ls.toward(an, cn, float(clock.total_minutes))
	w.silence_on_apology(a, c, "accepted")
	check(ls.toward(an, cn, float(clock.total_minutes)) < pc0 * 0.5, "přijatá omluva od C tlumí mlčení vůči C")
	check(w.echo_command_block(a, c, "talk_past") == "", "volba se vrací")

	section("Svěření (SimAgent._start_confide)")
	var learned0 := int(ls.stats["learned"])
	var healed0 := int(ls.stats["healed"])
	var dismissed := 0
	var heard := 0
	var act: Dictionary = ActionLibrary.get_action("confide")
	for i in 12:
		_idle([a, b, c])
		a._start_confide(c, act.duplicate(true))
		if a._confide_dismissed:
			dismissed += 1
		else:
			heard += 1
	check(dismissed > 0 and int(ls.stats["learned"]) - learned0 == dismissed, "každé odbyté svěření učí mlčení (%d)" % dismissed)
	check(int(ls.stats["healed"]) - healed0 <= heard, "vyslechnuté svěření může hojit (%d/%d)" % [int(ls.stats["healed"]) - healed0, heard])

	section("Terapie")
	var gt: float = ls.general(an, float(clock.total_minutes))
	var bt: float = ls.toward(an, cn, float(clock.total_minutes))
	check(LSH.on_therapy(w, a, 1.0) and ls.general(an, float(clock.total_minutes)) < gt, "sezení tlumí obecné mlčení")
	check(ls.toward(an, cn, float(clock.total_minutes)) > bt * 0.85, "…mlčení vůči C jen mírně")

	section("Uložení hry")
	for s in w.sims:
		s.think_cooldown = 1.0
	var cap: Dictionary = GameSave.capture(w, true)
	check(bool(cap.get("ok", false)), "GameSave.capture", str(cap.get("reason", "")))
	var data: Dictionary = (cap.get("data", {}) as Dictionary).duplicate(true)
	check(data.get("dynamics", {}).has("learned_silence"), "sekce dynamics.learned_silence")
	var before := JSON.stringify(ls.to_dict())
	w.dynamics.silence = LS.new()
	var ap: Dictionary = GameSave.apply(w, data.duplicate(true), true)
	check(bool(ap.get("ok", false)) and JSON.stringify(w.dynamics.silence.to_dict()) == before, "mlčení přežije uložení", str(ap).substr(0, 120))
	var bad: Dictionary = data.duplicate(true)
	bad["dynamics"]["learned_silence"]["subjects"] = {"Eva": {"g": 5}}
	var ap_bad: Dictionary = GameSave.apply(w, bad, true)
	check(not bool(ap_bad.get("ok", true)) and String(ap_bad.get("reason", "")) == "bad_learned_silence", "poškozená sekce: save odmítnut", str(ap_bad))
	var old: Dictionary = data.duplicate(true)
	old["dynamics"].erase("learned_silence")
	var ap2: Dictionary = GameSave.apply(w, old, true)
	check(bool(ap2.get("ok", false)) and w.dynamics.silence.subjects.is_empty(), "starší save bez sekce: nikdo nemlčí", str(ap2).substr(0, 120))

	section("Výkon")
	var live: Array = w.sims.duplicate()
	for i in 20:
		w.dynamics.silence.learn(String(live[i % live.size()].sim_name), "Někdo%d" % i, "money", 1.0, float(clock.total_minutes))
	var t0 := Time.get_ticks_usec()
	for i in 4000:
		live[i % live.size()].silence_target_weight(live[(i + 1) % live.size()], "confide")
	var us := float(Time.get_ticks_usec() - t0) / 4000.0
	check(us < 40.0, "silence_target_weight %.1f µs/volání" % us)
	w.queue_free()
	await get_tree().process_frame

	section("Vypnutý modul")
	var w2 := _world(74, false)
	var ad2 := _adults(w2)
	if ad2.size() >= 3:
		var a2 = ad2[0]
		var c2 = ad2[2]
		check(not w2.silence_active(), "silence_active = false")
		w2.silence_on_brushed(a2, c2, "")
		check(w2.dynamics.silence.subjects.is_empty(), "vypnuto: nic se neučí")
		check(a2.silence_target_weight(c2, "confide") == 1.0 and not LSH.blocked(w2, a2, c2), "vypnuto: žádné váhy ani blokace")
		check(LSH.private_lines(w2, a2).is_empty(), "vypnuto: žádné řádky")
	w2.queue_free()
	await get_tree().process_frame
