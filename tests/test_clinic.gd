extends "res://tests/test_base.gd"
## Clinic (scripts/sim/clinic.gd) + ClinicHooks: poliklinika jako místo ve městě ((b), 13. 12. 2026).
## Jednotky: místo a hodiny, přítomnost a čekárna (kdo koho potkal, strop), krizové centrum (blokace, cooldown,
## odchod z půlky, plán, doporučení a jeho spotřeba/expirace), AI (jen akutní krize, mezera, plán, termín brzy,
## líná náhoda), Therapy.book s doporučením, HUD, striktní snapshot + fuzz, texty bez násilných detailů.
## Scéna se skutečným světem: server spustí krizové centrum, veřejně neutrální, dopady na psychiku, cooldown,
## objednání s doporučením, čekárna (blízcí / nepřátelé / vypnutá témata), „říct doma“ u toho, kdo tě tam viděl,
## sezení i psychiatr zapisují přítomnost, úklid visící přítomnosti, AI v krizi, vypnutá témata, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_clinic.tscn

const Clinic := preload("res://scripts/sim/clinic.gd")
const ClinicHooks := preload("res://scripts/sim/clinic_hooks.gd")
const Therapy := preload("res://scripts/sim/therapy.gd")
const TherapyHooks := preload("res://scripts/sim/therapy_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")

const BAD_WORDS := ["sebevra", "zabít", "zabil", "řez", "krev", "krvác", "prášky na", "předávk", "skočit", "oběs", "kalori", "kil"]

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
	_units_place()
	_units_crisis()
	_units_ai()
	_units_booking()
	_units_snapshot()
	_units_texts()
	if not OS.get_cmdline_user_args().has("--units"):
		await _scene()
	settings.reset()
	clock.running = false
	finish("test_clinic")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ místo a čekárna

func _units_place() -> void:
	section("Místo, hodiny, čekárna")
	check(Clinic.is_open("crisis", T(6, 3)) and Clinic.is_open("crisis", T(2, 23)), "krizové centrum nonstop (sobota ve 3, úterý ve 23)")
	check(Clinic.is_open("therapy", T(2, 10)) and not Clinic.is_open("therapy", T(6, 10)) and not Clinic.is_open("psychiatry", T(2, 20)),
		"ordinace jen ve všední dny v ordinační době")
	check(not Clinic.is_open("sklep", T(2, 10)) and not Clinic.is_open("crisis", NAN), "neznámé křídlo / NaN = zavřeno")
	check(Clinic.notice_p("therapy", "psychiatry") == Clinic.NOTICE_SAME_FLOOR and Clinic.notice_p("therapy", "crisis") == Clinic.NOTICE_CORRIDOR
		and Clinic.notice_p("x", "crisis") == 0.0, "stejné patro = čekárna, jinak chodba")
	var c = Clinic.new()
	check(c.enter("Bára", "therapy", 100.0).is_empty() and c.present("Bára") and c.wing_of("Bára") == "therapy", "první příchozí nikoho nepotká")
	var o: Array = c.enter("Adam", "crisis", 110.0)
	check(o.size() == 1 and String(o[0]["name"]) == "Bára" and String(o[0]["wing"]) == "therapy", "druhý vidí, kdo už tam je")
	var o2: Array = c.enter("Cyril", "psychiatry", 120.0)
	check(o2.size() == 2 and String(o2[0]["name"]) == "Adam" and String(o2[1]["name"]) == "Bára", "pořadí podle jmen (deterministicky)")
	check(c.enter("", "therapy", 1.0).is_empty() and c.enter("X", "sklep", 1.0).is_empty() and c.enter("Y", "crisis", INF).is_empty()
		and not c.present("X") and not c.present("Y"), "neplatné jméno / křídlo / čas se nezapíše")
	var m1: Dictionary = c.note_meet("Bára", "Adam", 130.0)
	var m2: Dictionary = c.note_meet("Adam", "Bára", 140.0)
	check(bool(m1["first"]) and not bool(m2["first"]) and int(m2["count"]) == 2 and c.met("Adam", "Bára") and c.met("Bára", "Adam")
		and not c.met("Adam", "Cyril") and c.met_pairs.size() == 1, "setkání je symetrické, opakované se počítá")
	check(c.note_meet("Adam", "Adam", 1.0).is_empty() and not c.met("Adam", "Adam"), "sám se sebou ne")
	c.leave("Adam")
	check(not c.present("Adam") and c.met("Adam", "Bára"), "odchod nemaže, kdo se potkal")
	for i in Clinic.MAX_MET + 20:
		c.note_meet("P%d" % i, "Q%d" % i, float(i))
	check(c.met_pairs.size() == Clinic.MAX_MET and not c.met("Adam", "Bára") and c.met("P%d" % (Clinic.MAX_MET + 19), "Q%d" % (Clinic.MAX_MET + 19)),
		"strop setkání: nejstarší se zahodí")
	c.note_meet("Adam", "Bára", 1.0)
	c.forget("Bára")
	check(not c.met("Adam", "Bára") and not c.present("Bára"), "forget odstraní člověka všude")


# ------------------------------------------------------------------ krizové centrum

func _units_crisis() -> void:
	section("Krizové centrum – data")
	var c = Clinic.new()
	check(c.crisis_block("Ana", T(2, 3), {"content": false}) == "content" and c.crisis_block("Ana", T(2, 3), {"age": 17}) == "minor"
		and c.crisis_block("Ana", T(6, 3), {"content": true, "age": 30}) == "", "blokace: témata vypnutá, nezletilí; jinak nonstop")
	var b: Dictionary = c.crisis_begin("Ana", T(2, 3))
	check(bool(b["ok"]) and bool(b["first"]) and c.crisis_block("Ana", T(2, 3), {}) == "already_there", "začátek návštěvy")
	var ev: Dictionary = c.crisis_resolve("Ana", {"frac": 0.2, "now": T(2, 4), "in_course": false})
	check(bool(ev["left_early"]) and not bool(ev["attended"]) and not c.referral_active("Ana", T(2, 5)) and not c.has_plan("Ana"),
		"odchod z půlky: bez plánu i doporučení")
	check(c.crisis_block("Ana", T(2, 5), {}) == "cooldown", "i po odchodu z půlky chvíli cooldown")
	check(c.crisis_block("Ana", T(2, 4) + Clinic.CRISIS_COOLDOWN + 1.0, {}) == "", "po cooldownu znovu")
	c.crisis_begin("Ana", T(3, 3))
	var ev2: Dictionary = c.crisis_resolve("Ana", {"frac": 1.0, "now": T(3, 5), "in_course": false})
	check(bool(ev2["attended"]) and bool(ev2["first"]) and bool(ev2["plan_new"]) and bool(ev2["referral"])
		and c.referral_active("Ana", T(3, 5)) and c.has_plan("Ana"), "celá návštěva: plán a doporučení")
	check(c.referral_active("Ana", T(3, 5) + float(Clinic.REFERRAL_DAYS) * 1440.0 - 1.0)
		and not c.referral_active("Ana", T(3, 5) + float(Clinic.REFERRAL_DAYS) * 1440.0 + 1.0), "doporučení platí 14 dní")
	check(c.use_referral("Ana", T(4, 10)) and not c.referral_active("Ana", T(4, 10)) and not c.use_referral("Ana", T(4, 10)),
		"objednání doporučení spotřebuje (jednou)")
	c.crisis_begin("Ana", T(5, 3))
	var ev3: Dictionary = c.crisis_resolve("Ana", {"frac": 1.0, "now": T(5, 5), "in_course": true})
	check(bool(ev3["attended"]) and not bool(ev3["first"]) and not bool(ev3["plan_new"]) and not bool(ev3["referral"]),
		"kdo už terapii má, doporučení nedostane; plán už má")
	check(c.crisis_resolve("Ana", {"frac": 1.0, "now": T(5, 6)}).is_empty() and c.crisis_resolve("Nikdo", {}).is_empty(),
		"bez probíhající návštěvy nic")
	check(int(c.stats["crisis"]) == 2 and int(c.stats["referrals"]) == 1 and int(c.stats["referrals_used"]) == 1, "statistiky")
	c.crisis_begin("Ana", T(9, 3))
	var ev4: Dictionary = c.crisis_resolve("Ana", {"frac": NAN, "now": NAN})
	check(bool(ev4.get("attended", false)) and is_finite(float(c.crec("Ana")["last_t"])), "NaN vstupy nerozbijí záznam")


func _units_ai() -> void:
	section("Krizové centrum – AI")
	var c = Clinic.new()
	var calm := {"acute": 0.5, "need": 0.9, "roll": 0.0}
	check(not c.ai_crisis("Ana", calm, T(2, 3)) and c.crec("Ana").is_empty(), "bez akutní krize nic (a nic nevznikne)")
	check(not c.ai_crisis("Ana", {"acute": 1.0, "need": 0.3, "roll": 0.0}, T(2, 3)), "akutní, ale bez potřeby pomoci: ne")
	var hot := {"acute": 1.0, "need": 0.9, "barrier": 0.0, "stigma_fear": 0.0, "roll": 0.1}
	check(c.ai_crisis("Ana", hot, T(2, 3)), "akutní krize, nízký hod: jde")
	check(not c.ai_crisis("Ana", hot, T(2, 3) + 10.0), "rozhoduje se nejvýš jednou za AI_GAP")
	var c2 = Clinic.new()
	check(not c2.ai_crisis("Ana", {"acute": 1.0, "need": 0.9, "barrier": 1.0, "stigma_fear": 1.0, "roll": 0.25}, T(2, 3)),
		"silná bariéra a strach ze stigmatu brzdí (p %.2f)" % (0.4 * 0.5 * 0.4))
	var c3 = Clinic.new()
	check(not c3.ai_crisis("Ana", {"acute": 0.7, "need": 0.9, "appt_soon": true, "roll": 0.15}, T(2, 3)),
		"termín terapie do 24 h: méně často")
	var c4 = Clinic.new()
	c4.crisis_begin("Ana", T(1, 3))
	c4.crisis_resolve("Ana", {"frac": 1.0, "now": T(1, 5)})
	check(not c4.ai_crisis("Ana", {"acute": 1.0, "need": 1.0, "roll": 0.0}, T(1, 6)), "během cooldownu ne")
	var g := RandomNumberGenerator.new()
	g.seed = 7
	var st := g.state
	var c5 = Clinic.new()
	c5.ai_crisis("Ana", {"acute": 0.3, "need": 1.0, "rng": g}, T(2, 3))
	check(g.state == st, "líná náhoda: bez krize se hod netáhne")
	# Rozložení: v trvající krizi jde AI během pár dní; s plánem o něco méně často, ale pořád.
	var went := 0
	var went_plan := 0
	for s in 200:
		var r := RandomNumberGenerator.new()
		r.seed = 1000 + s
		var cc = Clinic.new()
		var cp = Clinic.new()
		cp.crec("Ana", true)["plan"] = true
		for h in 8:
			var now := T(2, 0) + float(h) * Clinic.AI_GAP
			if cc.ai_crisis("Ana", {"acute": 0.85, "need": 0.8, "barrier": 0.4, "stigma_fear": 0.3, "rng": r}, now):
				went += 1
				break
		for h in 8:
			var now2 := T(2, 0) + float(h) * Clinic.AI_GAP
			if cp.ai_crisis("Ana", {"acute": 0.85, "need": 0.8, "barrier": 0.4, "stigma_fear": 0.3, "rng": r}, now2):
				went_plan += 1
				break
	check(went > 110 and went < 185 and went_plan < went and went_plan > 70,
		"za den akutní krize jde většina, ne všichni; s plánem méně (%d / %d z 200)" % [went, went_plan])


func _units_booking() -> void:
	section("Therapy.book s doporučením")
	var ok := true
	for i in 50:
		var t = Therapy.new()
		var r: Dictionary = t.book("Ana", "public", T(2, 10), [float(i) / 50.0, 0.5, 0.5], true)
		if not bool(r["ok"]) or int(r["wait_days"]) < Therapy.REFERRAL_WAIT[0] or int(r["wait_days"]) > Therapy.REFERRAL_WAIT[1] \
				or not bool(r["referral"]) or float(r["appt"]) - T(2, 10) > 10.0 * 1440.0:
			ok = false
	check(ok, "přes pojišťovnu s doporučením 3–7 dní (termín do 10 dní)")
	var t2 = Therapy.new()
	var r2: Dictionary = t2.book("Ana", "private", T(2, 10), [0.0, 0.5, 0.5], true)
	check(bool(r2["ok"]) and not bool(r2["referral"]) and int(r2["wait_days"]) >= Therapy.PRIVATE_WAIT[0], "soukromě doporučení nic nemění")
	var t3 = Therapy.new()
	var r3: Dictionary = t3.book("Ana", "public", T(2, 10), [0.0, 0.5, 0.5])
	check(int(r3["wait_days"]) >= Therapy.PUBLIC_WAIT[0] and not bool(r3["referral"]), "bez doporučení beze změny (zpětná kompatibilita)")


# ------------------------------------------------------------------ snapshot

func _sample() -> Clinic:
	var c = Clinic.new()
	c.enter("Ana", "therapy", 100.0)
	c.enter("Bob", "crisis", 110.0)
	c.note_meet("Ana", "Bob", 111.0)
	c.crisis_begin("Bob", 110.0)
	c.crisis_resolve("Bob", {"frac": 1.0, "now": 230.0})
	c.crisis_begin("Bob", 2000.0)
	return c


func _units_snapshot() -> void:
	section("Uložení – strict + fuzz")
	var c := _sample()
	var d: Dictionary = c.to_dict()
	var js = JSON.parse_string(JSON.stringify(d))
	var r = Clinic.new()
	check(r.from_dict(js) and r.present("Ana") and r.wing_of("Bob") == "crisis" and r.met("Bob", "Ana") and r.has_plan("Bob")
		and r.referral_active("Bob", 300.0) and bool(r.crec("Bob")["in_visit"]) and int(r.stats["crisis"]) == 1,
		"round-trip přes JSON")
	check(JSON.stringify(r.to_dict()) == JSON.stringify(c.to_dict()), "opakované uložení je totožné")
	var e = Clinic.new()
	check(e.from_dict({}) and e.presence.is_empty(), "{} = čistý start (starší save bez sekce)")
	var bad: Array = []
	var v: Dictionary
	v = d.duplicate(true); v["version"] = 2; bad.append(v)
	v = d.duplicate(true); v["presence"]["Ana"]["wing"] = "sklep"; bad.append(v)
	v = d.duplicate(true); v["presence"]["Ana"]["since"] = INF; bad.append(v)
	v = d.duplicate(true); v["presence"]["Ana"]["x"] = 1; bad.append(v)
	v = d.duplicate(true); v["met"][0]["a"] = "Bob"; v["met"][0]["b"] = "Ana"; bad.append(v)
	v = d.duplicate(true); v["met"].append(v["met"][0].duplicate()); bad.append(v)
	v = d.duplicate(true); v["met"][0]["n"] = 0; bad.append(v)
	v = d.duplicate(true); v["crisis"]["Bob"]["plan"] = 1; bad.append(v)
	v = d.duplicate(true); v["crisis"]["Bob"]["visits"] = -1; bad.append(v)
	v = d.duplicate(true); v["crisis"]["Bob"].erase("ai_t"); bad.append(v)
	v = d.duplicate(true); v["crisis"]["x".repeat(65)] = d["crisis"]["Bob"].duplicate(); bad.append(v)
	v = d.duplicate(true); v["stats"]["visits"] = -3; bad.append(v)
	v = d.duplicate(true); v["met"] = {}; bad.append(v)
	var all_bad := true
	for b in bad:
		var x = Clinic.new()
		if Clinic.validate_snapshot(b) or x.from_dict(b) or not x.presence.is_empty():
			all_bad = false
	check(all_bad, "neplatné varianty (%d) odmítnuty celé" % bad.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 13122026
	var junk := [null, 1, -1, 1.5, "", "therapy", "crisis", "x".repeat(70), [], {}, NAN, INF, true, "\u202e", 1.0e11]
	var consistent := true
	for i in 500:
		var f: Dictionary = d.duplicate(true)
		match rng.randi() % 4:
			0:
				f["presence"]["Ana"][["wing", "since"][rng.randi() % 2]] = junk[rng.randi() % junk.size()]
			1:
				f["met"][0][["a", "b", "t", "n"][rng.randi() % 4]] = junk[rng.randi() % junk.size()]
			2:
				f["crisis"]["Bob"][["last_t", "visits", "referral_until", "plan", "ai_t", "in_visit"][rng.randi() % 6]] = junk[rng.randi() % junk.size()]
			3:
				f[["presence", "met", "crisis", "stats", "version"][rng.randi() % 5]] = junk[rng.randi() % junk.size()]
		var x = Clinic.new()
		var okv := Clinic.validate_snapshot(f)
		var okl: bool = x.from_dict(f)
		if okv != okl:
			consistent = false
		if okl:
			for n in x.presence:
				if not Clinic.is_wing(x.presence[n]["wing"]):
					consistent = false
	check(consistent, "fuzz 500 variant: validace = načtení, načtené hodnoty platné")


func _units_texts() -> void:
	section("Texty – citlivost a tón")
	var all := ""
	for code in ["content", "minor", "already_there", "cooldown", "busy", "x"]:
		all += Clinic.block_text(code) + " "
	for w in Clinic.WING_LABEL:
		all += String(Clinic.WING_LABEL[w]) + " "
	var c := _sample()
	all += " ".join(c.private_lines("Bob", 300.0)) + " " + " ".join(c.private_lines("Ana", 300.0))
	var src := FileAccess.get_file_as_string("res://scripts/sim/clinic_hooks.gd")
	var re := RegEx.new()
	re.compile("\"([^\"]*[a-zá-ž][^\"]*)\"")
	for m in re.search_all(src):
		all += m.get_string(1) + " "
	var low := all.to_lower()
	var hit := ""
	for w in BAD_WORDS:
		if low.find(w) >= 0:
			hit += w + " "
	check(hit == "", "bez metod, násilných detailů a čísel jako cíle", hit)
	check(" ".join(c.private_lines("Bob", 300.0)).find("plán") >= 0 and " ".join(c.private_lines("Bob", 300.0)).find("doporučení") >= 0,
		"soukromé řádky: plán a doporučení")
	check(Clinic._days_word(1) == "den" and Clinic._days_word(3) == "dny" and Clinic._days_word(14) == "dní", "skloňování dní")


# ------------------------------------------------------------------ scéna

func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = T(2, 9)   # úterý 9:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "ClinicWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "therapy": true}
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


func _crisis_state(s) -> void:
	s.mental.stress = 96.0
	s.mental.arousal = 80.0
	s.psy.voice.hopelessness = 0.85


## Opakuje příchod, dokud se `a` a `b` na klinice nepotkají (šance 0,8 / 0,3 na pokus).
func _meet(w, a, b, wing_a := "therapy", wing_b := "therapy") -> bool:
	var c = w.dynamics.clinic
	for i in 30:
		c.leave(String(a.sim_name))
		c.leave(String(b.sim_name))
		var before := int(c.stats["encounters"])
		ClinicHooks.arrive(w, b, wing_b)
		ClinicHooks.arrive(w, a, wing_a)
		if int(c.stats["encounters"]) > before:
			c.leave(String(a.sim_name))
			c.leave(String(b.sim_name))
			return true
	return false


func _scene() -> void:
	section("Scéna: katalog a svět")
	var act: Dictionary = ActionLibrary.get_action("crisis_center")
	check(not act.is_empty() and bool(act.get("therapy", false)) and bool(act.get("away", false)) and bool(act.get("player_only", false))
		and String(act.get("content", "")) == "mental_health" and String(act.get("public_label", "")) == "Vyřizuje něco ve městě"
		and String(act.get("public_label", "")).findn("kriz") < 0, "akce crisis_center: mimo parcelu, obsah duševního zdraví, veřejně neutrální")
	var w := _world(71, "user://test-clinic-%d" % OS.get_process_id())
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 3 and w.dynamics.clinic != null and w.dynamics.clinic.get_script() == Clinic and w.therapy_active(),
		"svět: aspoň tři dospělí, HouseholdDynamics.clinic")
	if adults.size() < 3:
		w.free()
		return
	var a = adults[0]
	var b = adults[1]
	var d = adults[2]
	var c = w.dynamics.clinic
	var t = w.dynamics.therapy
	w.therapy_ai = false

	section("Krizové centrum ve hře")
	clock.total_minutes = T(6, 2)   # sobota 2:00 – ordinace zavřené, centrum ne
	_crisis_state(a)
	check(ClinicHooks.acute_of(a) >= Clinic.AI_ACUTE, "akutní krize (%.2f)" % ClinicHooks.acute_of(a))
	check(w.net.handle_command(0, String(a.name), "crisis_center", "x") != "", "s cílem odmítnuto")
	check(w.net.handle_command(0, String(a.name), "crisis_center", "") == "", "v sobotu ve 2 ráno jde")
	var masked := false
	var leak := false
	var present_seen := false
	for i in 20:
		clock.advance(1.0)
		leak = leak or String(a.net_label).findn("kriz") >= 0 or String(a.net_action).begins_with("crisis")
		if String(a.current_action.get("id", "")) == "crisis_center":
			masked = masked or String(a.net_label) == "Vyřizuje něco ve městě"
			present_seen = present_seen or (c.present(String(a.sim_name)) and c.wing_of(String(a.sim_name)) == "crisis" and bool(a.away))
	check(masked and not leak, "veřejně jen „Vyřizuje něco ve městě“ (%s / %s)" % [a.net_label, a.net_action])
	check(present_seen, "je na poliklinice v křídle krizového centra a mimo parcelu")
	var hope0 := float(a.psy.voice.hopelessness)
	check(_finish_action(a, "crisis_center", 200), "návštěva doběhla")
	check(not bool(a.away) and not c.present(String(a.sim_name)), "vrátil(a) se, už není na klinice")
	# Beznaděj přepočítává vnitřní hlas průběžně ze stavu – stačí, že nevzrostla.
	check(float(a.mental.stress) < 80.0 and float(a.psy.voice.hopelessness) <= hope0 + 1.0e-6 and a.mood.has_moodlet("krize_vyslechli"),
		"úleva: stres %.0f, beznaděj %.2f → %.2f, moodlet" % [a.mental.stress, hope0, a.psy.voice.hopelessness])
	check(c.has_plan(String(a.sim_name)) and c.referral_active(String(a.sim_name), clock.total_minutes), "plán a doporučení")
	var mem := ""
	for m in a.memories:
		mem += String(m["text"]) + "\n"
	check(mem.find("krizovém centru") >= 0 and mem.find("doporučení") >= 0, "vzpomínky na návštěvu")
	var pl := "\n".join(w.relationship_lines(a))
	var plb := "\n".join(w.relationship_lines(b))
	check(pl.find("plán") >= 0 and pl.find("doporučení") >= 0 and plb.find("krizov") < 0, "soukromé řádky jen vlastníkovi")
	var rej: String = w.net.handle_command(0, String(a.name), "crisis_center", "")
	check(rej != "" and rej.find("plán") >= 0, "hned znovu: cooldown s odkazem na plán a blízké", rej)
	check(TherapyHooks.command_block(w, a, "crisis_center") == "crisis_cooldown", "kód s předponou (nekoliduje s terapií)")

	section("Floor: úleva nesrazí stres pod rozumnou mez")
	a.mental.stress = 30.0
	ClinicHooks._apply_crisis(a, {"first": false}, clock.total_minutes)
	check(float(a.mental.stress) >= Clinic.DAY * 0.0 + ClinicHooks.CRISIS_STRESS_FLOOR - 0.01, "stres 30 → %.1f (mez %.0f)" % [a.mental.stress, ClinicHooks.CRISIS_STRESS_FLOOR])

	section("Objednání na terapii s doporučením")
	clock.total_minutes = T(9, 10)   # pondělí 10:00
	check(c.referral_active(String(a.sim_name), clock.total_minutes), "doporučení ještě platí")
	check(w.net.handle_command(0, String(a.name), "therapy_book_public", "") == "", "objednává se přes pojišťovnu")
	check(_finish_action(a, "therapy_book_public"), "telefonát doběhl")
	var rec: Dictionary = t.rec(String(a.sim_name))
	var wait: float = (float(rec.get("next_appt", -1.0)) - clock.total_minutes) / 1440.0
	check(String(rec.get("stage", "")) == "waiting" and wait <= 10.0 and wait > 0.0, "termín do 10 dní místo týdnů (%.1f dne)" % wait)
	check(not c.referral_active(String(a.sim_name), clock.total_minutes) and int(c.stats["referrals_used"]) == 1, "doporučení spotřebované")

	section("Čekárna: blízcí")
	a.relationships[String(b.sim_name)] = 20.0
	b.relationships[String(a.sim_name)] = 20.0
	check(_meet(w, a, b), "potkají se (opakovaný příchod)")
	check(c.met(String(a.sim_name), String(b.sim_name)) and a.mood.has_moodlet("klinika_nejsem_sam") and b.mood.has_moodlet("klinika_nejsem_sam"),
		"oba: „nejsem v tom jen já“")
	check(float(a.relationships[String(b.sim_name)]) >= 23.0 and float(b.relationships[String(a.sim_name)]) >= 23.0, "vztah se trochu posunul")
	var am := ""
	for m in a.memories:
		am += String(m["text"]) + "\n"
	check(am.find("Potkal") >= 0 and am.find(String(b.first_name())) >= 0, "vzpomínka na setkání")
	a.mood.remove_moodlet("klinika_nejsem_sam")
	var r_before := float(a.relationships[String(b.sim_name)])
	_meet(w, a, b)
	check(not a.mood.has_moodlet("klinika_nejsem_sam") and float(a.relationships[String(b.sim_name)]) > r_before
		and float(a.relationships[String(b.sim_name)]) <= r_before + 1.01, "další setkání: jen malý posun, bez nového moodletu")

	var dl := "\n".join(w.relationship_lines(d))
	var gj := JSON.stringify(w.gossip.to_dict()) if w.get("gossip") != null else ""
	check(dl.find("poliklini") < 0 and dl.find("čekárn") < 0 and gj.find("poliklini") < 0 and gj.find("čekárn") < 0,
		"třetí postava o setkání nic neví, do drbů nic neodešlo")

	section("Čekárna: nepřátelé")
	a.relationships[String(d.sim_name)] = -60.0
	d.relationships[String(a.sim_name)] = -60.0
	check(_meet(w, a, d, "therapy", "psychiatry"), "potkají se")
	check(a.mood.has_moodlet("klinika_trapne_" + String(d.name)) and d.mood.has_moodlet("klinika_trapne_" + String(a.name))
		and float(a.relationships[String(d.sim_name)]) == -60.0, "trapná chvíle, vztah beze změny")

	section("Vypnutá témata: setkání neutrální")
	settings.set_value("mental_health", settings.MH_OFF, false)
	c.forget(String(b.sim_name))
	b.mood.remove_moodlet("klinika_nejsem_sam")
	var mem_n: int = b.memories.size()
	_meet(w, a, b)
	var last_b := String(b.memories[-1]["text"]) if b.memories.size() > mem_n else ""
	check(last_b.find("na poliklinice") >= 0 and not b.mood.has_moodlet("klinika_nejsem_sam"), "jen „potkal(a) jsem X na poliklinice“", last_b)
	check(ClinicHooks.command_block(w, a, "crisis_center") == "content" and ClinicHooks.ai_choice(w, a) == ""
		and ClinicHooks.private_lines(w, a).is_empty() and ClinicHooks.acute_of(a) == 0.0, "krizové centrum nejde, AI mlčí, HUD prázdný")
	check(w.net.handle_command(0, String(a.name), "crisis_center", "") != "", "server akci odmítne")
	settings.set_value("mental_health", settings.MH_FULL, false)

	section("Říct doma: kdo tě viděl na klinice, nezlehčuje")
	c.forget(String(b.sim_name))
	c.note_meet(String(a.sim_name), String(b.sim_name), clock.total_minutes)
	t.rec(String(a.sim_name))["told"] = false
	b.relationships[String(a.sim_name)] = -80.0
	b.mental.stress = 100.0
	for x in w.sims:
		if x != a and x != b:
			x.away = true
	TherapyHooks._tell(w, a, t, clock.total_minutes)
	for x in w.sims:
		if x != a and x != b:
			x.away = false
	check(a.mood.has_moodlet("terapie_podpora") and not a.mood.has_moodlet("terapie_shozeno_" + String(b.name)),
		"i při špatném vztahu a stresu: podpora (věděl(a), jaké to je)")

	section("Sezení a psychiatr zapisují přítomnost")
	var appt := float(t.rec(String(a.sim_name))["next_appt"])
	clock.total_minutes = appt - 30.0
	check(w.net.handle_command(0, String(a.name), "therapy_session", "") == "", "jde na sezení")
	var on_floor := false
	for i in 40:
		clock.advance(1.0)
		if String(a.current_action.get("id", "")) == "therapy_session" and c.wing_of(String(a.sim_name)) == "therapy":
			on_floor = true
	check(on_floor, "během sezení je v křídle psychoterapie")
	check(_finish_action(a, "therapy_session", 200) and not c.present(String(a.sim_name)), "po sezení odešel/odešla z kliniky")
	var med = w.dynamics.medication
	var mb: Dictionary = med.book(String(d.sim_name), "public", clock.total_minutes, [0.0, 0.0, 0.0]) if med.has_method("book") else {}
	if bool(mb.get("ok", false)):
		clock.total_minutes = float(med.rec(String(d.sim_name))["next_appt"]) - 20.0
		var mr: String = w.net.handle_command(0, String(d.name), "med_visit", "")
		var psy_seen := false
		for i in 40:
			clock.advance(1.0)
			if String(d.current_action.get("id", "")) == "med_visit" and c.wing_of(String(d.sim_name)) == "psychiatry":
				psy_seen = true
		check(mr == "" and psy_seen, "u psychiatra je v psychiatrické ambulanci", mr)
		_finish_action(d, "med_visit", 120)
		check(not c.present(String(d.sim_name)), "po návštěvě odešel/odešla")
	else:
		check(false, "objednání k psychiatrovi pro test", str(mb))

	section("Úklid visící přítomnosti")
	c.enter(String(b.sim_name), "therapy", clock.total_minutes)
	c.crisis_begin(String(b.sim_name), clock.total_minutes)
	c.set_meta("tick_t", -1.0e12)
	ClinicHooks.tick(w)
	check(not c.present(String(b.sim_name)) and not bool(c.crec(String(b.sim_name))["in_visit"]), "bez probíhající návštěvy se přítomnost i návštěva uzavře")

	section("Hráč může jít i mimo akutní krizi (Grok #700)")
	clock.total_minutes = T(12, 22)
	d.mental.stress = 60.0
	d.away = false
	var ac_d := ClinicHooks.acute_of(d)
	check(w.net.handle_command(0, String(d.name), "crisis_center", "") == "", "příkaz hráče projde (akutnost %.2f < %.1f)" % [ac_d, Clinic.AI_ACUTE])
	check(_finish_action(d, "crisis_center", 200) and c.has_plan(String(d.sim_name)) and float(d.mental.stress) <= 60.0
		and d.mood.has_moodlet("krize_vyslechli"), "plán i mírná úleva (stres %.0f)" % d.mental.stress)

	section("AI v krizi")
	w.therapy_ai = true
	var cc = Clinic.new()
	w.dynamics.clinic = cc
	_crisis_state(b)
	b.away = false
	var chosen := ""
	for h in 40:
		clock.total_minutes = T(13, 0) + float(h) * Clinic.AI_GAP
		var id: String = TherapyHooks.ai_choice(w, b)
		if id == "crisis_center":
			chosen = id
			break
	check(chosen == "crisis_center", "v trvající akutní krizi AI během pár dní zajde na krizové centrum")
	var calm = d
	calm.mental.stress = 5.0
	calm.mental.arousal = 5.0
	calm.mental.panic_active = false
	calm.mental.panic_times = []
	calm.psy.voice.hopelessness = 0.0
	calm.mental.dep.episode_active = false
	var st: int = calm.rng.state
	check(ClinicHooks.ai_choice(w, calm) == "" and calm.rng.state == st and cc.crec(String(calm.sim_name)).is_empty(),
		"klidná postava: nic, hod se netáhne, záznam nevznikne")
	w.therapy_ai = false

	section("Uložení hry")
	var an := String(a.sim_name)
	var bn := String(b.sim_name)
	cc.note_meet(String(a.sim_name), String(b.sim_name), clock.total_minutes)
	cc.crisis_begin(String(b.sim_name), clock.total_minutes)
	cc.crisis_resolve(String(b.sim_name), {"frac": 1.0, "now": clock.total_minutes})
	var cap: Dictionary = GameSave.capture(w, true)
	check(bool(cap.get("ok", false)), "GameSave.capture", str(cap.get("reason", "")))
	var data: Dictionary = (cap.get("data", {}) as Dictionary).duplicate(true)
	check(data.get("dynamics", {}).has("clinic"), "sekce dynamics.clinic")
	w.dynamics.clinic = Clinic.new()
	var ap: Dictionary = GameSave.apply(w, data.duplicate(true), true)
	var lc = w.dynamics.clinic
	check(bool(ap.get("ok", false)) and lc.met(an, bn) and lc.has_plan(bn)
		and lc.referral_active(bn, clock.total_minutes), "klinika přežije uložení", str(ap).substr(0, 120))
	var visitors := {}
	for vn in lc.crisis:
		if int(lc.crisis[vn]["visits"]) > 0:
			visitors[String(vn)] = true
	var old: Dictionary = data.duplicate(true)
	old["dynamics"].erase("clinic")
	var ap2: Dictionary = GameSave.apply(w, old, true)
	check(bool(ap2.get("ok", false)) and w.dynamics.clinic.met_pairs.is_empty() and w.dynamics.clinic.crisis.is_empty(),
		"starší save bez sekce: čistá klinika", str(ap2).substr(0, 120))

	section("Soukromí v multiplayeru")
	var pub := JSON.stringify(w.net.public_spawn_data({"identity": {"first_name": "Ana"}, "mind": {}, "appearance": {}}))
	check(pub.find("clinic") < 0 and pub.find("krizov") < 0, "veřejná data spawnu o klinice nic")
	# Replikované veřejné hodnoty (popisek, akce, replika) o klinice nic neříkají; net_detail jde jen vlastníkovi
	# (ověřuje test_multiplayer). Soukromá data o návštěvě drží jen ti, kdo tam byli.
	var leak_ok := true
	for x in w.sims:
		var pubv := "%s %s %s" % [x.net_label, x.net_action, x.net_speech]
		if pubv.findn("kriz") >= 0 or pubv.findn("poliklin") >= 0:
			leak_ok = false
	check(leak_ok and visitors.size() >= 1, "veřejné replikované hodnoty o klinice nic")
	calm = w.sims[w.sims.size() - 1]

	section("Výkon")
	var t0 := Time.get_ticks_usec()
	for i in 5000:
		ClinicHooks.ai_choice(w, calm)
	var us := float(Time.get_ticks_usec() - t0) / 5000.0
	check(us < 40.0, "ai_choice bez krize %.1f µs" % us)
	var c6 = Clinic.new()
	for i in 200:
		c6.enter("P%d" % i, Clinic.WINGS[i % 3], float(i))
	var t1 := Time.get_ticks_usec()
	for i in 200:
		c6.enter("Q%d" % i, "therapy", 500.0)
		c6.leave("Q%d" % i)
	var us2 := float(Time.get_ticks_usec() - t1) / 200.0
	check(us2 < 500.0, "příchod do plné kliniky (200 lidí) %.0f µs" % us2)
	w.free()
