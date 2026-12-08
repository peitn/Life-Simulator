extends "res://tests/test_base.gd"
## Sociální deprivace (8. 12. 2026): SocialDeprivation (scripts/sim/social_deprivation.gd) + napojení v SimAgent,
## PsycheExt, MentalState, HouseholdDynamics (společné chvíle), Therapy (fokus „isolation“) a HUD.
## Ověřuje: jednotky (vznik z dlouhé samoty, stupně s prodlevou a hysterezí, povrchní kontakt pokryje jen
## polovinu potřeby, osobnostní rozdíly bez imunity, okolnosti, zotavení pomalejší než vznik, nejistý první
## kontakt, úleva, zrezivění, odmítnutí, terapie, meze všech dopadů, paradox stahování, režimy obsahu,
## deterministické myšlenky, slova bez čísel), strict snapshot + fuzz + migrace starého uložení, skutečný svět
## (samota vs. domácnost, moodlety, soukromý detail, AI váhy a planner, šance rozhovoru, odmítnutí, pomoc,
## terapie, vypnuto/ztlumeno, žádné RNG navíc, uložení a navázání bit po bitu), soukromí v ENet (dedikovaný
## server + 2 klienti) a výkon.
## Spuštění: godot_run scene=res://tests/test_social_deprivation.tscn

const SD := preload("res://scripts/sim/social_deprivation.gd")
const PsycheExt := preload("res://scripts/sim/psyche_ext.gd")
const Main := preload("res://main.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const GameSave := preload("res://scripts/save/game_save.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const UtilityPlanner := preload("res://scripts/sim/utility_planner.gd")
const Therapy := preload("res://scripts/sim/therapy.gd")
const TherapyHooks := preload("res://scripts/sim/therapy_hooks.gd")

var clock: Node
var settings: Node
var port := 0
var fixture: Array = []


func _ready() -> void:
	watchdog_seconds = 170.0
	randomize()
	port = 29100 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/household_stress7.json"))
	fixture = raw if typeof(raw) == TYPE_ARRAY else []
	_run.call_deferred()


func _run() -> void:
	_units_onset()
	_units_personality()
	_units_recovery()
	_units_superficial_vs_quality_recovery()
	_units_effects()
	_units_modes()
	_units_snapshot()
	_units_fuzz()
	_world_effects()
	_world_isolation_run()
	_world_save_resume()
	_world_rng()
	await _multiplayer()
	_perf()
	settings.reset()
	clock.running = false
	finish("test_social_deprivation")


# ------------------------------------------------------------------ pomocníci
## Simuluje `minutes` minut modulu po krocích `step`; contact_every = kvalitní rozhovor každých N minut (0 = nikdy).
static func _run_sd(sd, minutes: float, step: float, ctx: Dictionary, contact_every := 0.0, kind := "talk", t0 := 0.0) -> float:
	var t := t0
	var next_c := t0 + contact_every if contact_every > 0.0 else INF
	while t < t0 + minutes:
		t += step
		sd.tick(step, ctx)
		if t >= next_c:
			sd.on_contact(kind, 1.0, t)
			next_c += contact_every
	return t


## Minuty úplné samoty do dosažení stupně `st` (nebo -1).
static func _minutes_to(st: int, need: float, vuln := 0.0, mods := 1.0, limit := 20000.0) -> float:
	var sd = SD.new()
	sd.set_context(need, vuln, mods)
	sd.deep = 0.0
	sd.sup = 0.0
	var t := 0.0
	while t < limit:
		t += 10.0
		sd.tick(10.0, {"k": 1.0})
		if sd.stage >= st:
			return t
	return -1.0


static func _has_digit(s: String) -> bool:
	for c in s:
		if c >= "0" and c <= "9":
			return true
	return false


func _set_mode(mode: String) -> void:
	settings.set_value("mental_health", mode, false)


# ------------------------------------------------------------------ jednotky: vznik a stupně
func _units_onset() -> void:
	section("Vznik: dlouhá samota → osamělost → izolace → deprivace (prodleva, hystereze)")
	var sd = SD.new()
	check(sd.is_neutral() and sd.stage == 0 and sd.load == 0.0, "nová postava: neutrální stav")
	var t1 := _minutes_to(1, 1.0)
	var t2 := _minutes_to(2, 1.0)
	var t3 := _minutes_to(3, 1.0)
	check(t1 > 1440.0 and t1 < 3600.0, "úplná samota: osamělost za 1–2,5 dne (%.0f min)" % t1)
	check(t2 > t1 and t2 < 6500.0, "izolace později, do ~4,5 dne (%.0f min)" % t2)
	check(t3 > t2 and t3 < 12000.0, "deprivace ještě později, do ~8 dní (%.0f min)" % t3)
	# Jeden dobrý rozhovor denně udrží postavu bez deprivace (týden).
	var ok = SD.new()
	_run_sd(ok, 10080.0, 10.0, {"k": 1.0}, 1440.0)
	check(ok.stage == 0 and ok.load < 0.1, "rozhovor denně: týden bez osamělosti (zátěž %.3f)" % ok.load)
	# Rozhovor jednou za 3 dny: zátěž pomalu roste, ale méně než v úplné samotě.
	var sparse = SD.new()
	_run_sd(sparse, 7200.0, 10.0, {"k": 1.0}, 4320.0)
	var alone = SD.new()
	alone.deep = 0.0
	alone.sup = 0.0
	_run_sd(alone, 7200.0, 10.0, {"k": 1.0})
	check(sparse.load > 0.02 and sparse.load < alone.load, "řídký kontakt: pomalejší přírůstek než samota (%.2f < %.2f)" % [sparse.load, alone.load])
	# Povrchní kontakt (přítomnost lidí každou hodinu + zprávy) pokryje nejvýš polovinu potřeby.
	var surf = SD.new()
	surf.deep = 0.0
	var t := 0.0
	while t < 7200.0:
		t += 60.0
		surf.tick(60.0, {"k": 1.0})
		surf.on_contact("presence", 1.0, t)
		if int(t) % 720 == 0:
			surf.on_contact("text", 1.0, t)
	check(surf.satiation() <= SD.SUP_SHARE + 1e-6, "povrchní kontakt: nasycení nejvýš 0,4 (%.2f)" % surf.satiation())
	check(surf.load > 0.1 and surf.load < alone.load, "jen povrchní kontakt: samota tíží, ale méně (%.2f)" % surf.load)
	# Práce: kolegové = povrchní kontakt.
	var w = SD.new()
	w.deep = 0.0
	w.sup = 0.0
	w.tick(480.0, {"k": 1.0, "work": true})
	check(w.sup > 0.5 and w.deep == 0.0, "směna v práci dá povrchní kontakt, ne kvalitní")
	# Prodleva: zátěž nad prahem, ale krátce → stupeň nestoupne.
	var dw = SD.new()
	dw.load = 0.36
	dw.deep = 0.0
	dw.sup = 0.0
	dw.tick(60.0, {"k": 1.0})
	check(dw.stage == 0, "nad prahem jen hodinu: stupeň ještě ne (prodleva)")
	for i in 40:
		dw.tick(10.0, {"k": 1.0})
	check(dw.stage == 1, "po setrvání nad prahem: osamělost")
	# Hystereze: mezi DOWN a UP stupeň drží.
	var hy = SD.new()
	hy.stage = 2
	hy.load = 0.52
	hy.deep = 0.64
	hy.sup = 0.0
	hy.tick(10.0, {"k": 1.0})
	check(hy.stage == 2, "zátěž 0,52 (pod UP 0,6, nad DOWN 0,48): izolace drží")
	hy.load = 0.47
	hy.tick(10.0, {"k": 1.0})
	check(hy.stage == 1, "pod DOWN: o stupeň níž")
	check(hy.dwell == 0.0, "prodleva se při poklesu nuluje")
	# Okolnosti: studená válka / zamčení / šero zrychlí vznik, spánek zpomalí.
	var tm := _minutes_to(2, 1.0, 0.0, 1.3)
	check(tm > 0.0 and tm < t2, "nepříznivé okolnosti (×1,3): izolace dřív (%.0f < %.0f)" % [tm, t2])
	var tv := _minutes_to(2, 1.0, 1.0)
	check(tv > 0.0 and tv < t2, "zranitelnost: izolace dřív (%.0f)" % tv)
	var sl = SD.new()
	sl.deep = 0.0
	sl.sup = 0.0
	sl.tick(600.0, {"k": 1.0, "sleeping": true})
	var aw = SD.new()
	aw.deep = 0.0
	aw.sup = 0.0
	aw.tick(600.0, {"k": 1.0})
	check(sl.load < aw.load * 0.5, "ve spánku samota přibývá pomaleji")
	# Odmítnutí prohloubí samotu (malý krok, se stropem).
	var rj = SD.new()
	rj.on_rejection(1.0, 1.0)
	check(rj.load > 0.0 and rj.load <= 0.02, "odmítnutí přidá malou zátěž (%.3f)" % rj.load)
	rj.load = 0.99
	rj.on_rejection(1.0, 1.0)
	check(rj.load <= 1.0, "zátěž nikdy nad 1")
	var rj0 = SD.new()
	rj0.on_rejection(1.0, 0.0)
	check(rj0.load == 0.0, "vypnutá témata: odmítnutí nic nepřidá")


func _units_personality() -> void:
	section("Osobnost: introvert snese víc samoty, ale imunitu nemá; extrovert dřív")
	var ti := _minutes_to(2, 0.55)
	var tn := _minutes_to(2, 1.0)
	var te := _minutes_to(2, 1.45)
	check(te > 0.0 and tn > te, "společenský (1,45) dřív než běžný (%.0f < %.0f)" % [te, tn])
	check(ti > tn, "samotář (0,55) později než běžný (%.0f > %.0f)" % [ti, tn])
	check(ti > 0.0 and _minutes_to(3, 0.55, 0.0, 1.0, 40000.0) > 0.0, "samotář v úplné samotě nakonec dojde až k deprivaci (žádná imunita)")
	# Introvertovi stačí méně kontaktu: rozhovor jednou za 2 dny.
	var intro = SD.new()
	intro.set_context(0.55, 0.0, 1.0)
	_run_sd(intro, 10080.0, 10.0, {"k": 1.0}, 2880.0)
	var extra = SD.new()
	extra.set_context(1.45, 0.0, 1.0)
	_run_sd(extra, 10080.0, 10.0, {"k": 1.0}, 2880.0)
	check(intro.stage == 0 and extra.load > intro.load, "rozhovor 1× za 2 dny: samotáři stačí, společenskému méně (%.2f vs %.2f)" % [intro.load, extra.load])
	var bad = SD.new()
	bad.set_context(NAN, INF, -5.0)
	check(bad.need == 1.0 and bad.vuln == 0.0 and bad.mods == 1.0, "neplatný kontext → bezpečné výchozí")
	bad.set_context(99.0, 5.0, 9.0)
	check(bad.need == 1.8 and bad.vuln == 1.0 and bad.mods == 1.5, "kontext omezen stropy")


func _units_recovery() -> void:
	section("Zotavení: kontakt, opora, terapie; první kontakty nejisté, ale pomáhají")
	var sd = SD.new()
	sd.deep = 0.0
	sd.sup = 0.0
	var t := _run_sd(sd, 12000.0, 10.0, {"k": 1.0})
	check(sd.stage == 3 and sd.rust > 0.2, "po dlouhé samotě deprivace a zrezivění (rust %.2f)" % sd.rust)
	var r: Dictionary = sd.on_contact("talk", 1.0, t)
	check(bool(r["deep"]) and bool(r["awkward"]), "první rozhovor po izolaci: nejistý (awkward)")
	check(bool(r["relief"]), "… ale „bylo to těžké, ale dobře mi to udělalo“")
	var r2: Dictionary = sd.on_contact("talk", 1.0, t + 30.0)
	check(not bool(r2["awkward"]) and not bool(r2["relief"]), "nejistota a úleva nejvýš jednou za okno")
	var rust_before: float = sd.rust
	sd.on_contact("confide", 1.0, t + 60.0)
	check(sd.rust < rust_before, "každý kvalitní kontakt ubírá zrezivění")
	# Pravidelný kontakt (2× denně) → zpět pod izolaci i k nule; pomaleji než vznik.
	var rec_t := 0.0
	var t_iso := -1.0
	while rec_t < 20160.0 and sd.stage > 0:
		rec_t += 10.0
		sd.tick(10.0, {"k": 1.0})
		if int(rec_t) % 720 == 0:
			sd.on_contact("talk", 1.0, t + rec_t)
		if t_iso < 0.0 and sd.stage <= 1:
			t_iso = rec_t
	check(sd.stage == 0, "pravidelný kontakt: deprivace odezní do 2 týdnů (%.0f min)" % rec_t)
	check(t_iso > 0.0 and rec_t > _minutes_to(1, 1.0) * 0.8, "zotavení není okamžité (izolace pryč za %.0f min)" % t_iso)
	# Opora zrychlí zotavení.
	var a = SD.new()
	var b = SD.new()
	for x in [a, b]:
		x.stage = 2
		x.load = 0.6
		x.deep = 2.0
	a.tick(600.0, {"k": 1.0, "support": 0.0})
	b.tick(600.0, {"k": 1.0, "support": 0.8})
	check(b.load < a.load, "opora: zotavení rychlejší")
	# Zrezivění zpomaluje zotavení.
	var c = SD.new()
	c.stage = 2
	c.load = 0.6
	c.deep = 2.0
	c.rust = 0.8
	c.tick(600.0, {"k": 1.0})
	check(c.load > a.load, "zrezivělé dovednosti: zotavení pomalejší")
	# Terapie: menší zrezivění, zátěž jen trochu (vztahy nenahrazuje).
	var th = SD.new()
	th.stage = 3
	th.load = 0.85
	th.rust = 0.6
	th.on_therapy(1.0, true)
	check(th.rust < 0.6 - 0.1 and th.load > 0.8, "terapie s fokusem: zrezivění dolů, zátěž jen málo (rust %.2f, load %.2f)" % [th.rust, th.load])
	var th2 = SD.new()
	th2.stage = 3
	th2.rust = 0.6
	th2.on_therapy(1.0, false)
	check(th2.rust > th.rust, "fokus na samotu pomůže víc než obecné sezení")
	th2.on_therapy(NAN, true)
	check(is_finite(th2.rust), "terapie s NaN nic nerozbije")
	# Neplatný kontakt nic nedělá.
	var n = SD.new()
	var d0: Dictionary = n.to_dict()
	n.on_contact("nesmysl", 1.0, 0.0)
	n.on_contact("talk", NAN, 0.0)
	n.on_contact("talk", -1.0, 0.0)
	check(n.to_dict() == d0, "neznámý druh / NaN / záporná kvalita: beze změny")
	# Bezvýchodnost: z maxima se vždy dá vrátit.
	var mx = SD.new()
	mx.stage = 3
	mx.load = 1.0
	mx.rust = 1.0
	_run_sd(mx, 30240.0, 10.0, {"k": 1.0}, 480.0)
	check(mx.stage == 0, "i z maxima (zátěž 1, zrezivění 1) vede kontakt zpět (stupeň %d)" % mx.stage)


func _units_effects() -> void:
	section("Dopady: meze, paradox stahování, cesta ven otevřená")
	var chat := ActionLibrary.get_action("chat")
	var text := ActionLibrary.get_action("text_friend")
	var help := ActionLibrary.get_action("seek_help")
	var confide := ActionLibrary.get_action("confide")
	var hide := ActionLibrary.get_action("hide")
	var insult := ActionLibrary.get_action("insult")
	var sd = SD.new()
	check(sd.action_weight(chat, 1.0) == 1.0 and sd.target_weight(10.0, chat, 1.0) == 1.0 and sd.social_cost(1.0) == 0.0
		and sd.talk_penalty(1.0) == 0.0 and sd.rejection_mult(1.0) == 1.0 and sd.perceived_add(1.0) == 0.0
		and sd.sleep_mult(1.0) == 1.0 and sd.dep_vuln(1.0) == 0.0 and sd.help_need(1.0) == 0.0
		and sd.mood_entries(1.0, "m").is_empty() and sd.private_line(1.0, "m") == "" and sd.thought(0.0, 1.0) == "",
		"stupeň 0: všechny dopady přesně neutrální")
	sd.stage = 1
	check(sd.action_weight(chat, 1.0) > 1.0, "osamělost: touha po lidech (chat lákavější)")
	sd.stage = 3
	sd.rust = 0.7
	check(sd.action_weight(chat, 1.0) < 1.0, "deprivace: paradoxní stahování (chat méně lákavý: %.2f)" % sd.action_weight(chat, 1.0))
	check(sd.action_weight(text, 1.0) > 1.0, "nízkoprahový kontakt (zpráva) lákavější (%.2f)" % sd.action_weight(text, 1.0))
	check(sd.action_weight(help, 1.0) > 1.0, "hledání pomoci lákavější")
	check(sd.action_weight(confide, 1.0) > sd.action_weight(chat, 1.0), "svěřit se je stažením zasaženo méně než chat")
	check(sd.action_weight(hide, 1.0) > 1.0, "únik pod peřinu lákavější")
	check(sd.action_weight(insult, 1.0) == 1.0, "urážky a nátlak se nemění (žádné agresivní dopady)")
	check(sd.target_weight(80.0, chat, 1.0) > sd.target_weight(0.0, chat, 1.0), "při stažení radši blízký člověk")
	var bounds_ok := true
	for st in 4:
		for ru in [0.0, 0.5, 1.0]:
			for kk in [0.0, 0.5, 1.0]:
				sd.stage = st
				sd.rust = ru
				for a in ActionLibrary.ACTIONS:
					var w: float = sd.action_weight(a, kk)
					if w < 0.6 or w > 1.6:
						bounds_ok = false
				for rel in [-100.0, 0.0, 50.0, 100.0]:
					var tw: float = sd.target_weight(rel, chat, kk)
					if tw < 0.75 or tw > 1.2:
						bounds_ok = false
				if sd.social_cost(kk) > 0.2 or sd.talk_penalty(kk) > 0.08 or sd.rejection_mult(kk) > 1.45 \
						or sd.perceived_add(kk) > 0.05 or sd.sleep_mult(kk) < 0.92 or sd.dep_vuln(kk) > 0.14 \
						or sd.help_need(kk) > 0.7 or sd.avoid(kk) > 0.6:
					bounds_ok = false
	check(bounds_ok, "všechny dopady v mezích (váhy 0,6–1,6, výběr 0,75–1,2, náklady ≤ 0,2, spánek ≥ 0,92…)")
	sd.stage = 3
	sd.rust = 0.5
	check(sd.help_need(1.0) >= 0.5, "deprivace otevírá AI cestu k pomoci (help_need %.2f)" % sd.help_need(1.0))
	# Slova bez čísel, rod.
	var lines: Array = []
	for st in 4:
		sd.stage = st
		for g in ["m", "f", "n", "pl"]:
			lines.append(sd.private_line(1.0, g))
			lines.append(sd.private_line(0.5, g))
			for e in sd.mood_entries(1.0, g):
				lines.append(String(e["label"]))
	var digits := false
	var raw := false
	for l in lines:
		if _has_digit(String(l)):
			digits = true
		if String(l).contains("(a)") or String(l).contains("{y}"):
			raw = true
	check(not digits, "soukromé věty a moodlety bez čísel")
	check(not raw, "rodové značky nahrazeny")
	sd.stage = 3
	check(sd.private_line(1.0, "f").contains("odtržená") and sd.private_line(1.0, "m").contains("odtržený"), "ženský / mužský rod v soukromé větě")
	check(sd.private_line(1.0, "m").begins_with("Sociální deprivace"), "plně: název stavu")
	check(not sd.private_line(0.5, "m").contains("deprivace") and sd.private_line(0.5, "m") != "", "ztlumeně: bez názvu stavu, jen jemná věta")
	sd.stage = 0
	sd.rust = 0.5
	check(sd.private_line(1.0, "m").contains("odvykl"), "po zotavení: věta o zbytku nejistoty")
	# Deterministické myšlenky: bez RNG, s odstupem.
	sd.stage = 3
	sd.last_thought = -1.0e12
	var th1: String = sd.thought(1000.0, 1.0)
	check(th1 != "" and sd.thought(1100.0, 1.0) == "", "myšlenka a pak odstup")
	var sd2 = SD.new()
	sd2.stage = 3
	check(sd2.thought(1000.0, 1.0) == th1, "stejná situace → stejná myšlenka (deterministicky)")
	var bad_words := ["ublížit si", "zabít", "skončit se životem", "sebevra"]
	var all_t: Array = SD.THOUGHTS + SD.THOUGHTS_DEEP
	var clean := true
	for tx in all_t + lines:
		for bw in bad_words:
			if String(tx).to_lower().contains(bw):
				clean = false
	check(clean, "žádné sebepoškozující ani sebevražedné obsahy")


func _units_modes() -> void:
	section("Režimy obsahu: vypnuto = nic, ztlumeno = polovina")
	var chat := ActionLibrary.get_action("chat")
	var sd = SD.new()
	sd.stage = 3
	sd.rust = 0.6
	check(sd.action_weight(chat, 0.0) == 1.0 and sd.target_weight(0.0, chat, 0.0) == 1.0 and sd.social_cost(0.0) == 0.0
		and sd.talk_penalty(0.0) == 0.0 and sd.rejection_mult(0.0) == 1.0 and sd.perceived_add(0.0) == 0.0
		and sd.sleep_mult(0.0) == 1.0 and sd.dep_vuln(0.0) == 0.0 and sd.help_need(0.0) == 0.0
		and sd.mood_entries(0.0, "m").is_empty() and sd.private_line(0.0, "m") == "" and sd.thought(0.0, 0.0) == "",
		"vypnuto: žádný účinek ani text")
	check(is_equal_approx(sd.social_cost(0.5), sd.social_cost(1.0) * 0.5) and is_equal_approx(sd.rejection_mult(0.5) - 1.0, (sd.rejection_mult(1.0) - 1.0) * 0.5)
		and is_equal_approx(float(sd.mood_entries(0.5, "m")[0]["strength"]), float(sd.mood_entries(1.0, "m")[0]["strength"]) * 0.5),
		"ztlumeno: účinky poloviční")
	var off = SD.new()
	off.deep = 0.0
	off.sup = 0.0
	off.tick(5000.0, {"k": 0.0})
	check(off.load == 0.0 and off.stage == 0, "vypnuto: zátěž nepřibývá")
	off.load = 0.7
	off.stage = 2
	off.deep = 3.0
	off.tick(1440.0, {"k": 0.0})
	check(off.load < 0.7, "vypnuto: zotavovat se může dál")
	off.rust = 0.3
	var r0: float = off.rust
	off.load = 0.9
	off.stage = 3
	off.deep = 0.0
	off.tick(600.0, {"k": 0.0})
	check(off.rust <= r0, "vypnuto: zrezivění nepřibývá")


# ------------------------------------------------------------------ snapshot
func _units_snapshot() -> void:
	section("Strict snapshot, migrace, PsycheExt")
	var sd = SD.new()
	sd.deep = 0.123456789
	sd.sup = 0.987654321
	sd.load = 0.71
	sd.stage = 2
	sd.dwell = 33.3
	sd.rust = 0.44
	sd.last_deep = 12345.678
	sd.last_awkward = 777.0
	sd.last_relief = 888.0
	sd.last_thought = 999.0
	sd.set_context(0.55, 0.3, 1.15)
	var d: Dictionary = sd.to_dict()
	check(SD.validate_snapshot(d), "vlastní snapshot je platný")
	var sd2 = SD.new()
	check(sd2.from_dict(d) and var_to_bytes(sd2.to_dict()) == var_to_bytes(d), "obnova bit po bitu (var_to_bytes)")
	var bytes_rt: Dictionary = bytes_to_var(var_to_bytes(d))
	var sd3 = SD.new()
	check(sd3.from_dict(bytes_rt) and sd3.to_dict() == d, "přes binární uložení beze ztráty")
	check(SD.validate_snapshot({}) and SD.new().from_dict({}), "prázdný snapshot = výchozí stav")
	var bad_cases := [null, 5, "x", [], {"load": 1.5}, {"load": NAN}, {"load": "0.5"}, {"stage": 4}, {"stage": 1.0},
		{"stage": -1}, {"rust": INF}, {"nesmysl": 1}, {"v": 2}, {"v": "1"}, {"need": 0.1}, {"mods": 2.0}, {"deep": 99.0},
		{"last_deep": 1.0e14}, {1: 0.5}]
	var all_bad := true
	for b in bad_cases:
		if SD.validate_snapshot(b):
			all_bad = false
			print("    prošlo neplatné: ", b)
	check(all_bad, "neplatné snapshoty odmítnuty (%d případů)" % bad_cases.size())
	var keep = SD.new()
	keep.load = 0.4
	check(not keep.from_dict({"load": NAN}) and keep.load == 0.4, "odmítnutý snapshot stav nemění")
	# PsycheExt: nový klíč, starší uložení bez klíče, neplatný klíč.
	var pe = PsycheExt.new()
	pe.socdep.load = 0.66
	pe.socdep.stage = 2
	var pd: Dictionary = pe.to_dict()
	check(pd.has("socdep") and PsycheExt.validate_snapshot(pd), "PsycheExt ukládá „socdep“")
	var pe2 = PsycheExt.new()
	check(pe2.from_dict(pd) and pe2.socdep.stage == 2 and pe2.socdep.load == 0.66, "PsycheExt obnoví deprivaci")
	var old := pd.duplicate(true)
	old.erase("socdep")
	var pe3 = PsycheExt.new()
	pe3.socdep.stage = 3
	check(pe3.from_dict(old) and pe3.socdep.stage == 0 and pe3.socdep.is_neutral(), "staré uložení bez klíče → čistý stav (migrace)")
	var badp := pd.duplicate(true)
	badp["socdep"] = {"stage": 9}
	check(not PsycheExt.validate_snapshot(badp), "neplatný socdep → celé psyche_ext odmítnuto")


func _units_fuzz() -> void:
	section("Fuzz snapshotu")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var vals := [0, 1, 3, 4, -1, 0.5, -0.5, 2.0, 7.0, 1.0e14, NAN, INF, -INF, "x", true, null, [], {}, 1.2, 0.4, 1.8]
	var crashed := false
	var accepted_ok := true
	var accepted := 0
	for i in 3000:
		var d := {}
		var n := rng.randi_range(0, 8)
		for j in n:
			var key: Variant = SD.KEYS[rng.randi_range(0, SD.KEYS.size() - 1)] if rng.randf() < 0.85 else "k%d" % rng.randi_range(0, 3)
			d[key] = vals[rng.randi_range(0, vals.size() - 1)]
		var sd = SD.new()
		if SD.validate_snapshot(d):
			accepted += 1
			if not sd.from_dict(d):
				accepted_ok = false
			# Po načtení vše konečné a v mezích; krok ani dopady nespadnou.
			sd.tick(10.0, {"k": 1.0})
			if not (is_finite(sd.load) and sd.load >= 0.0 and sd.load <= 1.0 and sd.stage >= 0 and sd.stage <= 3 and is_finite(sd.rust)):
				accepted_ok = false
			if not SD.validate_snapshot(sd.to_dict()):
				accepted_ok = false
	check(not crashed and accepted_ok, "3000 náhodných snapshotů: platné se načtou a zůstanou v mezích (%d přijato)" % accepted)


# ------------------------------------------------------------------ svět
func _world(chars: Array, wname: String, seed: int, extra := {}) -> Node:
	clock.total_minutes = 2000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = chars
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false}
	cfg.merge(extra, true)
	w.net_config = cfg
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	Main.household_override = []
	return w


func _force(s, stage: int, load: float, rust: float) -> void:
	s.psy.socdep.stage = stage
	s.psy.socdep.load = load
	s.psy.socdep.rust = rust
	s.psy.socdep.deep = 0.0
	s.psy.socdep.sup = 0.0
	s._socdep_apply()
	s._detail_dirty = true


func _world_effects() -> void:
	section("Svět: moodlety, soukromý detail, AI, rozhovor, odmítnutí, pomoc, terapie, režimy")
	if fixture.size() < 2:
		check(false, "fixture domácnosti")
		return
	_set_mode("full")
	var w := _world([fixture[0], fixture[5]], "SDWorld", 11)
	var a: Node = w.sims[0]
	var b: Node = w.sims[1]
	a.global_position = Vector3(2, 0, 2)
	b.global_position = Vector3(3, 0, 2)
	clock.advance(1.0)
	var chat := ActionLibrary.get_action("chat")
	var text := ActionLibrary.get_action("text_friend")
	var w_chat0: float = a.psyche_action_weight(chat)
	var diff0: float = a.mental.social_difficulty(a.mental_cfg())
	var p0: float = a.talk_success_chance(b)
	var rej0: float = a.perceived_rejection_chance()
	var help0: float = a.psyche_gate("help")
	var vuln0: float = a.mental.dep_vulnerability(a.mental_cfg())
	var ratio0: float = UtilityPlanner.score_action(a, chat, 15) / maxf(UtilityPlanner.score_action(a, text, 15), 0.001)
	a.relationships[b.sim_name] = -40.0
	var p0b: float = a.talk_success_chance(b)
	check(a.psy.socdep.is_neutral() and w_chat0 == 1.0, "postava bez deprivace: váha přesně 1")
	check(not a._build_detail().has("isolation"), "bez deprivace: žádný řádek v detailu")
	_force(a, 3, 0.9, 0.7)
	clock.advance(1.0)
	_force(a, 3, 0.9, 0.7)
	var mls: Array = []
	for m in a.mood.all_moodlets():
		mls.append(String(m["label"]))
	check(mls.any(func(x): return String(x).contains("Odtržen")), "moodlet „Odtržený/á od lidí“", str(mls))
	var det: Dictionary = a._build_detail()
	check(String(det.get("isolation", "")).begins_with("Sociální deprivace") and not _has_digit(String(det["isolation"])), "soukromý detail: slova bez čísel")
	var hi: Dictionary = a.hud_info()
	check(String(hi.get("isolation", "")) != "" and not (hi.get("psyche_lines", PackedStringArray()) as PackedStringArray).has(String(hi.get("isolation", ""))),
		"HUD vlastníka: řádek jednou (net_detail), ne zdvojeně v psyche_lines")
	check(a.psyche_action_weight(chat) < w_chat0 and a.psyche_action_weight(text) > 1.0, "AI: chat méně, zpráva víc (paradox stahování)")
	# Planner: celkové skóre ovlivní i nálada a potřeba společnosti (touha po lidech); paradox stahování se ukáže
	# v POMĚRU rozhovor : zpráva (nízkoprahový kontakt získává oproti rozhovoru tváří v tvář).
	var ratio1: float = UtilityPlanner.score_action(a, chat, 15) / maxf(UtilityPlanner.score_action(a, text, 15), 0.001)
	check(ratio1 < ratio0, "planner: rozhovor ztrácí oproti zprávě (%.2f → %.2f)" % [ratio0, ratio1])
	check(a.mental.social_difficulty(a.mental_cfg()) > diff0, "rozhovory náročnější (nejistota)")
	check(a.talk_success_chance(b) < p0b or p0b <= 0.08, "šance hladkého rozhovoru nižší (zrezivění: %.3f → %.3f)" % [p0b, a.talk_success_chance(b)])
	check(a.perceived_rejection_chance() > rej0, "snadněji čte odmítnutí")
	check(a.psyche_gate("help") > help0 and a.psyche_gate("help") >= 0.5, "AI brána pomoci otevřená")
	check(a.mental.dep_vulnerability(a.mental_cfg()) > vuln0, "vyšší zranitelnost depresí")
	check(TherapyHooks.focus_of(a) == "isolation" or float(a.mental.dep.burden) > 0.6, "terapie: fokus „samota a odtržení od lidí“ (%s)" % TherapyHooks.focus_of(a))
	# Hráčský příkaz se neblokuje.
	a.command({"id": "cancel"}, null)
	var q0: int = a.player_queue.size()
	a.command(chat.duplicate(true), b)
	check(a.player_queue.size() == q0 + 1 or String(a.current_action.get("id", "")) == "chat" or String(a.current_action.get("id", "")) == "hesitate",
		"hráčský příkaz „povídat si“ přijat (nic se neodmítá)")
	a.command({"id": "cancel"}, null)
	# Odmítnutí bolí víc.
	var st0: float = a.mental.stress
	var res: Dictionary = a._on_rejection_cue("real", b, 0.0)
	var gain_dep: float = a.mental.stress - st0
	_force(a, 0, 0.0, 0.0)
	a.mental.stress = st0
	a._on_rejection_cue("real", b, 0.0)
	var gain_ok: float = a.mental.stress - st0
	check(res.is_empty() or gain_dep >= gain_ok, "odmítnutí po izolaci zasáhne víc (%.2f ≥ %.2f)" % [gain_dep, gain_ok])
	# Kontakt přes skutečné cesty: socdep_contact, sdílená chvíle, svěření, terapie.
	_force(a, 3, 0.9, 0.7)
	a.mood.remove_moodlet("sd_nejiste")
	a.mood.remove_moodlet("sd_ulevilo")
	a.socdep_contact("talk", b)
	check(a.mood.has_moodlet("sd_nejiste"), "první rozhovor po izolaci: moodlet nejistoty")
	check(a.mood.has_moodlet("sd_ulevilo"), "… a úleva „bylo to těžké, ale dobře mi to udělalo“")
	check(a.psy.socdep.deep > 0.5, "kontakt se počítá")
	_force(a, 2, 0.6, 0.0)
	var d0: float = a.psy.socdep.deep
	a.global_position = Vector3(2, 0, 2)
	b.global_position = Vector3(2.5, 0, 2)
	a.socdep_contact("shared", b)
	check(a.psy.socdep.deep > d0, "společná chvíle = kvalitní kontakt")
	var d1: float = a.psy.socdep.deep
	a.socdep_therapy(1.0, true)
	a.socdep_contact("therapy", null, 0.6)
	check(a.psy.socdep.deep > d1, "terapie je i lidský kontakt")
	check(SimAgentKind.kind_ok(), "mapování akcí na druh kontaktu")
	# Skutečný rozhovor přes _finish.
	_force(a, 2, 0.6, 0.0)
	a.command({"id": "cancel"}, null)
	b.command({"id": "cancel"}, null)
	a.global_position = Vector3(2, 0, 2)
	b.global_position = Vector3(3, 0, 2)
	a.needs.values["energy"] = 90.0
	b.needs.values["energy"] = 90.0
	var dd0: float = a.psy.socdep.deep + a.psy.socdep.sup
	var done := false
	for attempt in 6:
		a.command(chat.duplicate(true), b)
		for i in 120:
			clock.advance(1.0)
		if a.psy.socdep.deep + a.psy.socdep.sup > dd0 * exp(-720.0 / SD.TAU_SUP) + 0.1:
			done = true
			break
	check(done, "skutečný rozhovor (SimAgent._finish) přidá kontakt")
	# Režimy obsahu ve světě.
	_force(a, 3, 0.9, 0.7)
	_set_mode("off")
	clock.advance(1.0)
	_force(a, 3, 0.9, 0.7)
	check(a.psy.k() == 0.0 and not a._build_detail().has("isolation") and a.psyche_action_weight(chat) == a.psyche_action_weight(chat) \
		and a.psy.socdep.action_weight(chat, a.psy.k()) == 1.0 and a.mental.isolation_social_cost == 0.0 and a.mental.isolation_dep_vuln == 0.0,
		"vypnuto: žádný účinek ani text ve světě")
	var mlo: Array = []
	for m in a.mood.all_moodlets():
		mlo.append(String(m["id"]) if m.has("id") else String(m["label"]))
	check(not str(mlo).contains("Odtržen") and not str(a.mood.all_moodlets()).contains("Odtržen"), "vypnuto: žádný moodlet")
	_set_mode("muted")
	clock.advance(1.0)
	_force(a, 3, 0.9, 0.7)
	var dm: String = String(a._build_detail().get("isolation", ""))
	check(dm != "" and not dm.contains("deprivace"), "ztlumeno: jemná věta bez názvu stavu (%s)" % dm)
	check(is_equal_approx(a.mental.isolation_social_cost, a.psy.socdep.social_cost(1.0) * 0.5), "ztlumeno: poloviční nejistota")
	_set_mode("full")
	w.free()


class SimAgentKind:
	static func kind_ok() -> bool:
		var SA = load("res://scripts/sim/sim_agent.gd")
		var lib := preload("res://scripts/sim/action_library.gd")
		return SA.socdep_kind(lib.get_action("chat"), true) == "talk" and SA.socdep_kind(lib.get_action("chat"), false) == "talk_bad" \
			and SA.socdep_kind(lib.get_action("insult"), true) == "" and SA.socdep_kind(lib.get_action("guilt_trip"), true) == "" \
			and SA.socdep_kind(lib.get_action("ask_out"), true) == "romance" and SA.socdep_kind(lib.get_action("apologize"), true) == "repair" \
			and SA.socdep_kind(lib.get_action("comfort_panic"), true) == "support" and SA.socdep_kind(lib.get_action("breathe"), true) == ""


func _world_isolation_run() -> void:
	section("Svět: 5 dní sám/sama vs. v domácnosti")
	if fixture.size() < 6:
		return
	_set_mode("full")
	var solo := _world([fixture[0]], "SDSolo", 21)
	var s: Node = solo.sims[0]
	var t0 := Time.get_ticks_msec()
	for i in 7200:
		clock.advance(1.0)
	var ms_solo := Time.get_ticks_msec() - t0
	check(s.psy.socdep.stage >= 1, "společenská postava 5 dní bez lidí: aspoň osamělost (stupeň %d, zátěž %.2f)" % [s.psy.socdep.stage, s.psy.socdep.load])
	var load_solo: float = s.psy.socdep.load
	var stage_solo: int = s.psy.socdep.stage
	solo.free()
	var pair := _world([fixture[0], fixture[5]], "SDPair", 21)
	var p: Node = pair.sims[0]
	for i in 7200:
		clock.advance(1.0)
	check(p.psy.socdep.load < load_solo and p.psy.socdep.stage <= stage_solo, "ve dvou: méně samoty (%.2f < %.2f, stupeň %d)" % [p.psy.socdep.load, load_solo, p.psy.socdep.stage])
	print("    (5 dní sólo: %d ms)" % ms_solo)
	pair.free()


func _world_save_resume() -> void:
	section("Uložení a navázání bit po bitu")
	if fixture.size() < 2:
		return
	_set_mode("full")
	var dir := "user://test-socdep-" + str(OS.get_process_id())
	var w1 := _world([fixture[0], fixture[3]], "SDSave1", 31, {"save_directory": dir})
	_force(w1.sims[0], 2, 0.62, 0.35)
	w1.sims[0].psy.socdep.set_context(1.45, 0.4, 1.15)
	for i in 600:
		clock.advance(1.0)
	var cap: Dictionary = GameSave.capture(w1, true)
	check(bool(cap.get("ok", false)), "zachycení hry", str(cap.get("reason", "")))
	var store := GameSave.new(dir)
	var sv: Dictionary = store.save_slot(GameSave.SAVE_SLOTS[0], cap.get("data", {}))
	check(bool(sv.get("ok", false)), "uloženo na disk", str(sv))
	var ld: Dictionary = store.load_slot(GameSave.SAVE_SLOTS[0])
	check(bool(ld.get("ok", false)), "načteno z disku", str(ld.get("reason", "")))
	var t_save: float = clock.total_minutes
	var ref: Array = []
	for s in w1.sims:
		ref.append(var_to_bytes(s.psy.socdep.to_dict()))
	var w2 := _world([fixture[0], fixture[3]], "SDSave2", 99, {"save_directory": dir})
	clock.total_minutes = t_save
	var ap: Dictionary = GameSave.apply(w2, ld.get("data", {}), true)
	check(bool(ap.get("ok", false)), "obnova do nového světa", str(ap).substr(0, 200))
	var same: bool = w2.sims.size() == ref.size()
	for i in mini(w2.sims.size(), ref.size()):
		if var_to_bytes(w2.sims[i].psy.socdep.to_dict()) != ref[i]:
			same = false
	check(same, "stav deprivace po načtení bit po bitu stejný")
	check(is_equal_approx(w2.sims[0].mental.isolation_social_cost, w1.sims[0].mental.isolation_social_cost), "odvozené dopady obnoveny hned po načtení")
	# Navázání: stejný krok modulu z uloženého stavu dá stejný výsledek.
	var x1 = SD.new()
	var x2 = SD.new()
	x1.from_dict(bytes_to_var(ref[0]))
	x2.from_dict(w2.sims[0].psy.socdep.to_dict())
	for i in 500:
		x1.tick(1.0, {"k": 1.0})
		x2.tick(1.0, {"k": 1.0})
	check(var_to_bytes(x1.to_dict()) == var_to_bytes(x2.to_dict()), "navázání po načtení deterministické")
	# Staré uložení bez „socdep“ se načte.
	var old: Dictionary = (ld.get("data", {}) as Dictionary).duplicate(true)
	var stripped := 0
	for item in old.get("sims", []):
		var st = item.get("state", {}) if typeof(item) == TYPE_DICTIONARY else {}
		if typeof(st) == TYPE_DICTIONARY and typeof(st.get("psyche_ext")) == TYPE_DICTIONARY:
			(st["psyche_ext"] as Dictionary).erase("socdep")
			stripped += 1
	var ap2: Dictionary = GameSave.apply(w2, old, true)
	check(stripped > 0 and bool(ap2.get("ok", false)) and w2.sims[0].psy.socdep.is_neutral(), "staré uložení (bez klíče) se načte s čistým stavem (%d postav)" % stripped)
	w1.free()
	w2.free()
	var da := DirAccess.open(dir)
	if da != null:
		for f in da.get_files():
			da.remove(f)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _world_rng() -> void:
	section("Determinismus: klidná postava nečerpá RNG navíc")
	if fixture.size() < 2:
		return
	var w := _world([fixture[0], fixture[5]], "SDRng", 41)
	var a: Node = w.sims[0]
	var b: Node = w.sims[1]
	var r0: int = a.rng.state
	var pr0: int = a.psy.rng.state
	var chat := ActionLibrary.get_action("chat")
	for i in 200:
		a._socdep_tick(1.0)
		a.socdep_contact("talk", b)
		a.socdep_contact("presence", null)
		a.psyche_action_weight(chat)
		a.psy.socdep.thought(float(i) * 60.0, 1.0)
	check(a.rng.state == r0 and a.psy.rng.state == pr0, "modul ani napojení nespotřebují RNG postavy")
	_force(a, 3, 0.9, 0.6)
	for i in 50:
		a._socdep_tick(61.0)
	check(a.rng.state == r0 and a.psy.rng.state == pr0, "ani v deprivaci (myšlenky bez RNG)")
	w.free()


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


func _multiplayer() -> void:
	section("ENet: dedikovaný server + 2 klienti – soukromí")
	_set_mode("full")
	Main.household_override = []
	clock.total_minutes = 2000.0
	var server := _branch("SDServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(server.net.mode == NetSession.Mode.DEDICATED, "dedikovaný server běží")
	var ca := _client("SDClientA", "Osamělá")
	check(await wait_until(func(): return ca.net.my_sim != "", 6.0), "klient A přivítán")
	var cb := _client("SDClientB", "Cizí")
	check(await wait_until(func(): return cb.net.my_sim != "", 6.0), "klient B přivítán")
	var sa: Node = server._real_sim(ca.net.my_sim)
	var sb: Node = server._real_sim(cb.net.my_sim)
	if sa == null or sb == null or sa == sb:
		check(false, "postavy hráčů")
		await _teardown([ca, cb, server])
		return
	_force(sa, 3, 0.9, 0.7)
	for i in 15:
		clock.advance(1.0)
	_force(sa, 3, 0.9, 0.7)
	sa._detail_dirty = true
	clock.advance(1.0)
	var pa: Node = ca.find_sim(ca.net.my_sim)
	check(await wait_until(func(): return pa != null and String(pa.net_detail.get("isolation", "")) != "", 4.0), "vlastník (klient A) vidí soukromou větu")
	if pa != null:
		var line := String(pa.net_detail.get("isolation", ""))
		check(not _has_digit(line) and line.contains("deprivace"), "věta bez čísel: „%s…“" % line.left(40))
		check(String(pa.hud_info().get("isolation", "")) == line, "HUD klienta A ji ukáže")
	await wait_seconds(0.5)
	var pb_a: Node = cb.find_sim(String(sa.name))
	check(pb_a != null, "klient B vidí postavu A ve světě")
	if pb_a != null:
		var leaked := str(pb_a.net_detail) + str(pb_a.hud_info()) + String(pb_a.net_label)
		check(not pb_a.net_detail.has("isolation") and not leaked.contains("deprivace") and not leaked.contains("Odtržen") and not leaked.contains("odtržen"),
			"cizí hráč (B) o deprivaci A nic neví")
	var pb_b: Node = cb.find_sim(cb.net.my_sim)
	check(pb_b != null and not pb_b.net_detail.has("isolation"), "B nemá řádek ani o sobě (bez deprivace)")
	# Veřejná data spawnu.
	var pub := JSON.stringify(server.net.public_spawn_data({"identity": {"first_name": "A"}, "mind": {}, "appearance": {}}))
	check(not pub.contains("socdep") and not pub.contains("isolation"), "veřejná data spawnu bez deprivace")
	# Server: vypnutá témata → vlastník už řádek nedostane.
	_set_mode("off")
	for i in 15:
		clock.advance(1.0)
	sa._detail_dirty = true
	clock.advance(1.0)
	check(await wait_until(func(): return pa != null and not pa.net_detail.has("isolation"), 4.0), "server s vypnutými tématy: řádek zmizí i vlastníkovi")
	_set_mode("full")
	await _teardown([ca, cb, server])


func _teardown(ws: Array) -> void:
	for w in ws:
		w.net.shutdown()
	await wait_seconds(0.3)
	for w in ws:
		w.get_parent().queue_free()
	await wait_seconds(0.2)


# ------------------------------------------------------------------ výkon
func _perf() -> void:
	section("Výkon")
	var sd = SD.new()
	var chat := ActionLibrary.get_action("chat")
	var t0 := Time.get_ticks_usec()
	for i in 100000:
		sd.tick(1.0, {"k": 1.0})
	var us_tick := float(Time.get_ticks_usec() - t0) / 100000.0
	sd.stage = 3
	sd.rust = 0.5
	t0 = Time.get_ticks_usec()
	for i in 100000:
		sd.action_weight(chat, 1.0)
	var us_w := float(Time.get_ticks_usec() - t0) / 100000.0
	check(us_tick < 20.0, "krok modulu %.2f µs" % us_tick)
	check(us_w < 20.0, "váha akce %.2f µs" % us_w)


func _units_superficial_vs_quality_recovery() -> void:
	section("Již vzniklá deprivace: povrchní zprávy vs. kvalitní kontakt")
	var baseline = SD.new()
	baseline.deep = 0.0
	baseline.sup = 0.0
	var t := _run_sd(baseline, 12000.0, 10.0, {"k": 1.0})
	check(baseline.stage == 3, "srovnání začíná plně rozvinutou deprivací")
	var shallow = SD.new()
	var quality = SD.new()
	var shallow_loaded: bool = shallow.from_dict(baseline.to_dict())
	var quality_loaded: bool = quality.from_dict(baseline.to_dict())
	check(shallow_loaded and quality_loaded, "oba průběhy začínají stejným stavem")
	if not (shallow_loaded and quality_loaded):
		return
	var first: Dictionary = quality.on_contact("talk", 1.0, t)
	check(bool(first["deep"]) and bool(first["relief"]), "první rozhovor dává úlevu")
	check(quality.stage == baseline.stage and is_equal_approx(quality.load, baseline.load),
		"první rozhovor deprivaci ihned nevymaže")
	var previous_load: float = shallow.load
	var shallow_held := true
	for i in range(1, 577):
		var now := t + 10.0 * i
		if i % 6 == 0:
			shallow.on_contact("text", 1.0, now)
		if i % 72 == 0:
			quality.on_contact("talk", 1.0, now)
		shallow.tick(10.0, {"k": 1.0})
		quality.tick(10.0, {"k": 1.0})
		if shallow.stage != 3 or shallow.deep != 0.0 or shallow.load < previous_load:
			shallow_held = false
		previous_load = shallow.load
	check(shallow_held and shallow.satiation() <= SD.SUP_SHARE + 1e-6,
		"ani hodinové zprávy čtyři dny po sobě deprivaci nevymažou")
	check(quality.load < baseline.load and quality.load < shallow.load,
		"opakované kvalitní rozhovory skutečně snižují zátěž")
	for i in range(577, 2017):
		if i % 72 == 0:
			quality.on_contact("talk", 1.0, t + 10.0 * i)
		quality.tick(10.0, {"k": 1.0})
	check(quality.stage == 0, "udržovaný kvalitní kontakt umožní návrat k normálu")
