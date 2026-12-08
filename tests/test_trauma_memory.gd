extends "res://tests/test_base.gd"
## (a) Trauma a spouštěče (3. 12. 2026): TraumaMemory – otisky z příběhu i ze hry, spouštěče, vtíravé
## vzpomínky bez podrobností, špatné sny, vyhýbání, uzemnění a opora, habituace, režimy obsahu,
## strict snapshot (vadné varianty + fuzz), PsycheExt (staré uložení), herní svět (hádka, svědek, urážka,
## upomínka, padák, člověk spojený s otiskem, dech přes skutečné _finish, den simulace, GameSave),
## soukromí (žádná čísla), citlivost textů, výkon.

const TM := preload("res://scripts/sim/trauma_memory.gd")
const PsycheExt := preload("res://scripts/sim/psyche_ext.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const GameSave := preload("res://scripts/save/game_save.gd")
const FX := preload("res://scripts/character/story_effects.gd")
const Schema := preload("res://scripts/character/character_schema.gd")

const BAD_WORDS := ["krev", "krvác", "zbil", "zbít", "uhodil", "bil mě", "kop", "znásil", "nůž", "řez", "zabít", "zabil", "sebevra", "vášeň"]

var clock: Node
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 240.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 3000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-trauma-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_configure()
	_test_cues()
	_test_acquire()
	_test_recovery()
	_test_sleep_thoughts()
	_test_weights()
	_test_snapshot()
	_test_psyche_ext()
	_test_texts()
	_test_perf()
	await _test_world()
	clock.running = false
	finish("test_trauma_memory")


func _tm(ids, vuln := 0.5) -> RefCounted:
	var t = TM.new()
	t.configure(ids, vuln, false)
	return t


# ---------------------------------------------------------------- konfigurace

func _test_configure() -> void:
	section("Konfigurace z příběhu postavy")
	var t = _tm(["domaci_nasili", "x", "domaci_nasili", 5, "vyrazene_dvere", "nehoda", "sikana", "chudoba"], 0.5)
	var ids: Array = []
	for imp in t.imprints:
		ids.append(String(imp["id"]))
	check(ids == ["domaci_nasili", "nehoda", "sikana"], "jen platné zkušenosti z příběhu, bez duplicit a „jen ze hry“, nejvýš 3", str(ids))
	check(is_equal_approx(float(t.imprints[0]["sens"]), 0.3 + 0.35 * 0.5) and String(t.imprints[0]["src"]) == "story", "citlivost podle zranitelnosti, zdroj „story“")
	var all_story := true
	for id in Schema.TRAUMAS:
		if not TM.PROFILES.has(String(id)) or bool(TM.PROFILES[String(id)].get("event_only", false)):
			all_story = false
	check(all_story and TM.story_ids().size() == Schema.TRAUMAS.size(), "každá zkušenost ze schématu má profil spouštěčů (a nic navíc)")
	var cues_ok := true
	for id in TM.PROFILES:
		for c in TM.PROFILES[id]["cues"]:
			if not TM.CUE_KINDS.has(c):
				cues_ok = false
	check(cues_ok, "profily používají jen známé druhy spouštěčů")
	check(_tm([], 0.5).imprints.is_empty() and _tm("nope", 0.5).imprints.is_empty(), "bez zkušeností (i vadný vstup) = prázdné")
	# Živá úprava v editoru: naučený stav zůstane, odebraná zkušenost zmizí, nová přibude.
	var e = _tm(["sikana", "nehoda"], 0.4)
	e.on_cue("insult", 1.0, "", 100.0, 1.0, false)
	var a0: float = e.arousal
	var s_sik: float = float(e.find("sikana")["sens"])
	e.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob Novák", 1.0, 110.0)
	e.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob Novák", 1.0, 120.0)
	e.configure(["sikana", "chudoba"], 0.4, true)
	check(e.find("nehoda").is_empty() and not e.find("chudoba").is_empty() and float(e.find("sikana")["sens"]) == s_sik and e.arousal == a0
		and not e.find("vyrazene_dvere").is_empty(), "úprava v editoru: odebraná zmizí, nová přibude, stav a stopy ze hry zůstanou")
	e.configure([], 0.4, false)
	check(e.imprints.is_empty() and e.arousal == 0.0 and e.pending.is_empty(), "nový spawn = čistý stav")


# ---------------------------------------------------------------- spouštěče

func _test_cues() -> void:
	section("Spouštěče a reakce")
	var t = _tm(["domaci_nasili"], 0.5)
	check(t.on_cue("debt_letter", 1.0, "", 100.0, 1.0, false).is_empty(), "nesouvisející spouštěč nic nedělá")
	check(t.on_cue("shouting", 0.0, "", 100.0, 1.0, false).is_empty() and t.on_cue("shouting", NAN, "", 100.0, 1.0, false).is_empty()
		and t.on_cue("nesmysl", 1.0, "", 100.0, 1.0, false).is_empty() and t.on_cue("shouting", 1.0, "", INF, 1.0, false).is_empty(), "nulový / NaN / neznámý podnět i čas ignorován")
	var r1: Dictionary = t.on_cue("shouting", 0.5, "", 100.0, 1.0, false)
	check(not r1.is_empty() and float(r1["strength"]) > 0.0 and t.arousal > 0.0, "křik vyvolá vlnu napětí", str(r1))
	var t2 = _tm(["domaci_nasili"], 0.5)
	var r2: Dictionary = t2.on_cue("shouting", 1.0, "", 100.0, 1.0, false)
	check(float(r2["strength"]) > float(r1["strength"]), "silnější podnět = silnější reakce")
	var t3 = _tm(["domaci_nasili"], 0.5)
	var r3: Dictionary = t3.on_cue("shouting", 1.0, "", 100.0, 0.5, false)
	check(float(r3["strength"]) < float(r2["strength"]) and float(r3["strength"]) > 0.0, "tlumený režim: slabší, ale přítomná")
	var t4 = _tm(["domaci_nasili"], 0.5)
	check(t4.on_cue("shouting", 1.0, "", 100.0, 0.0, false).is_empty() and t4.arousal == 0.0, "vypnutá témata: žádná reakce")
	# Opakování krátce po vlně.
	var t5 = _tm(["domaci_nasili"], 1.0)
	t5.find("domaci_nasili")["sens"] = 0.9
	var f1: Dictionary = t5.on_cue("door_forced", 1.0, "", 200.0, 1.0, false)
	var f2: Dictionary = t5.on_cue("door_forced", 1.0, "", 230.0, 1.0, false)
	check(bool(f1["flash"]) and not bool(f2["flash"]) and float(f2["strength"]) < float(f1["strength"]), "silná vlna = vtíravá vzpomínka; hned znovu už ne a slabší",
		"%.2f / %.2f" % [float(f1["strength"]), float(f2["strength"])])
	var f3: Dictionary = t5.on_cue("door_forced", 1.0, "", 200.0 + TM.TRIGGER_GAP + 1.0, 1.0, false)
	check(bool(f3["flash"]), "po odstupu přijde znovu")
	check(int(t5.find("domaci_nasili")["count"]) == 2, "počítají se jen plné reakce")
	# Člověk spojený s otiskem
	var p = _tm([], 0.5)
	p.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 10.0)
	p.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 20.0)
	check(not p.find("vyrazene_dvere").is_empty() and String(p.find("vyrazene_dvere")["who"]) == "u:bob", "otisk ze hry nese člověka")
	check(not p.on_cue("person", 0.6, "u:bob", 400.0, 1.0, false).is_empty() and p.on_cue("person", 0.6, "u:eva", 600.0, 1.0, false).is_empty(),
		"blízkost toho člověka spouští, jiného ne")
	var p2 = _tm([], 0.5)
	p2.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 10.0)
	p2.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 20.0)
	var with_who: Dictionary = p2.on_cue("insult", 0.6, "u:bob", 400.0, 1.0, false)
	check(not with_who.is_empty(), "i jiný podnět od toho člověka zasáhne (shoda osoby)")


# ---------------------------------------------------------------- vznik stopy ze hry

func _test_acquire() -> void:
	section("Vznik stopy ze hry (kumulovaná zátěž)")
	var t = _tm([], 0.5)
	check(t.acquire("vyhozeni", 0.8, "", "", 0.3, 100.0) == "" and t.imprints.is_empty() and t.pending.has("vyhozeni"), "jedna událost v běžném stresu stopu nezanechá")
	check(t.acquire("vyhozeni", 0.8, "", "", 0.3, 200.0) == "" , "ani druhá při nízkém stresu")
	var got := ""
	for i in 6:
		got = t.acquire("vyhozeni", 0.8, "", "", 0.3, 300.0 + i)
		if got == "created":
			break
	check(got == "created" and not t.find("vyhozeni").is_empty() and String(t.find("vyhozeni")["src"]) == "event" and not t.pending.has("vyhozeni"),
		"opakovaná zátěž stopu zanechá")
	check(t.acquire("vyhozeni", 0.8, "", "", 0.9, 400.0) == "deepened", "další zátěž existující stopu prohloubí")
	var hs = _tm([], 0.5)
	hs.acquire("chudoba", 0.9, "", "", 1.0, 0.0)
	var hs2 = _tm([], 0.5)
	hs2.acquire("chudoba", 0.9, "", "", 0.0, 0.0)
	check(float(hs.pending["chudoba"]["load"]) > float(hs2.pending["chudoba"]["load"]), "ve vysokém stresu zátěž přibývá rychleji")
	var dec = _tm([], 0.5)
	dec.acquire("chudoba", 0.8, "", "", 0.5, 0.0)
	dec.tick(200000.0)
	check(not dec.pending.has("chudoba"), "zátěž bez opakování časem vyhasne")
	check(t.acquire("neznamy", 1.0, "", "", 1.0, 1.0) == "" and t.acquire("chudoba", 0.0, "", "", 1.0, 1.0) == "" and t.acquire("chudoba", 1.0, "", "", 1.0, NAN) == "",
		"neznámý druh, nulová síla, NaN čas: nic")
	var cap = _tm(["sikana", "nehoda", "chudoba"], 0.5)
	for id in ["vyhozeni", "vyrazene_dvere", "domaci_nasili", "rozchod"]:
		for i in 4:
			cap.acquire(id, 1.0, "", "", 1.0, 10.0 + i)
	var nstory := 0
	for imp in cap.imprints:
		if String(imp["src"]) == "story":
			nstory += 1
	check(cap.imprints.size() <= TM.MAX_IMPRINTS and nstory == 3, "nejvýš %d stop; ze hry nikdy nevytlačí příběh" % TM.MAX_IMPRINTS)
	for i in 20:
		cap.acquire(["vyhozeni", "chudoba", "rozchod", "sikana", "nehoda", "ztrata_blizkeho", "domaci_nasili"][i % 7], 0.01, "", "", 0.0, 50.0)
	check(cap.pending.size() <= TM.MAX_PENDING, "rozpracovaná zátěž omezená")


# ---------------------------------------------------------------- zotavení

func _test_recovery() -> void:
	section("Zotavení: čas, opora, uzemnění, bezpečná expozice, vyhýbání")
	var t = _tm(["domaci_nasili"], 0.5)
	t.tick(0.0)
	var s0: float = float(t.find("domaci_nasili")["sens"])
	t.tick(30.0 * 1440.0)
	var s30: float = float(t.find("domaci_nasili")["sens"])
	t.tick(730.0 * 1440.0)
	var s730: float = float(t.find("domaci_nasili")["sens"])
	check(s30 < s0 and s730 < s0 * 0.1 and not t.find("domaci_nasili").is_empty(), "citlivost slábne vždy, i bez zpracování (cesta nikdy uzavřená); příběh zůstává", "%.3f %.3f %.3f" % [s0, s30, s730])
	var ev = _tm([], 1.0)
	ev.acquire("vyhozeni", 1.0, "", "", 1.0, 0.0)
	ev.acquire("vyhozeni", 1.0, "", "", 1.0, 1.0)
	ev.tick(5000.0 * 1440.0)
	check(ev.imprints.is_empty(), "stopa ze hry se nakonec úplně rozpustí")
	# Zpracování zrychlí slábnutí.
	var a = _tm(["sikana"], 0.5)
	var b = _tm(["sikana"], 0.5)
	a.tick(0.0)
	b.tick(0.0)
	for i in 5:
		b.on_support(1.0, 10.0 * i)
	a.tick(60.0 * 1440.0)
	b.tick(60.0 * 1440.0)
	check(float(b.find("sikana")["processed"]) > float(a.find("sikana")["processed"]) + 0.3 and float(b.find("sikana")["sens"]) < float(a.find("sikana")["sens"]),
		"terapie/opora zpracovává a citlivost slábne rychleji")
	# Opora od člověka spojeného s otiskem se nepočítá.
	var w = _tm([], 0.5)
	w.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 0.0)
	w.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 1.0)
	check(not w.on_support(0.5, 10.0, "u:bob") and w.on_support(0.5, 10.0, "u:eva"), "svěřit se tomu, kdo ublížil, zpracování nepočítá")
	check(not w.on_support(0.0, 10.0) and not _tm([]).on_support(1.0, 10.0), "bez síly nebo bez stop nic")
	# Uzemnění
	var g = _tm(["nehoda"], 0.8)
	check(not g.on_grounding(5.0), "bez napětí uzemnění nic nedělá")
	g.on_cue("bang", 1.0, "", 10.0, 1.0, false)
	var ar: float = g.arousal
	var pr0: float = float(g.find("nehoda")["processed"])
	check(g.on_grounding(15.0) and g.arousal < ar * 0.6 and float(g.find("nehoda")["processed"]) > pr0, "dech: vlna povolí, malý krok zpracování")
	# Bezpečná slabá expozice vs. silná v nebezpečí
	var h1 = _tm(["sikana"], 0.3)
	var h2 = _tm(["sikana"], 0.3)
	for i in 10:
		h1.on_cue("insult", 0.35, "", 100.0 + 200.0 * i, 1.0, true)
	var h2s0: float = float(h2.find("sikana")["sens"])
	h2.find("sikana")["sens"] = 0.95
	for i in 10:
		h2.on_cue("insult", 1.0, "", 100.0 + 200.0 * i, 1.0, false)
	check(float(h1.find("sikana")["processed"]) > 0.25 + 0.3 and float(h2.find("sikana")["processed"]) <= 0.26, "slabý spouštěč v bezpečí habituje (zpracování roste)")
	check(float(h2.find("sikana")["sens"]) > 0.95 - 0.01 and h2s0 > 0.0, "silný spouštěč bez bezpečí citlivost udržuje/zvyšuje")
	# Vyhýbání: roste z napětí bez zpracování, zesiluje reakce
	var v1 = _tm(["domaci_nasili"], 0.5)
	v1.tick(0.0)
	var v0: float = float(v1.find("domaci_nasili")["avoid"])
	for d in 10:
		v1.on_cue("shouting", 1.0, "", d * 1440.0 + 1.0, 1.0, false)
		v1.tick(d * 1440.0 + 60.0)
	check(float(v1.find("domaci_nasili")["avoid"]) > v0, "opakované napětí bez zpracování = vyhýbání roste", "%.3f → %.3f" % [v0, float(v1.find("domaci_nasili")["avoid"])])
	var c1 = _tm(["domaci_nasili"], 0.5)
	var c2 = _tm(["domaci_nasili"], 0.5)
	c2.find("domaci_nasili")["avoid"] = 0.9
	check(float(c2.on_cue("shouting", 0.6, "", 50.0, 1.0, false)["strength"]) > float(c1.on_cue("shouting", 0.6, "", 50.0, 1.0, false)["strength"]),
		"vyhýbání strach udržuje: reakce silnější")
	var c3 = _tm(["domaci_nasili"], 0.5)
	c3.find("domaci_nasili")["avoid"] = 0.9
	var c4 = _tm(["domaci_nasili"], 0.5)
	c3.on_support(1.0, 1.0)
	c4.on_support(1.0, 1.0)
	check(float(c3.find("domaci_nasili")["processed"]) < float(c4.find("domaci_nasili")["processed"]), "vyhýbání brzdí zpracování")
	# Dlouhodobé vyhýbání bez zpracování zpomalí přirozené slábnutí (Grok #633/5), ale nezastaví ho.
	var hv = _tm(["nehoda"], 0.5)
	var hn = _tm(["nehoda"], 0.5)
	for x in [hv, hn]:
		x.find("nehoda")["processed"] = 0.0
		x.tick(0.0)
	hv.find("nehoda")["avoid"] = 1.0
	hn.find("nehoda")["avoid"] = 0.0
	hv.tick(60.0 * 1440.0)
	hn.tick(60.0 * 1440.0)
	var sv := float(hv.find("nehoda")["sens"])
	var sn := float(hn.find("nehoda")["sens"])
	check(sv > sn and sv < 0.3 + 0.35 * 0.5, "„schovat se“ slábnutí zpomalí, ale nezastaví", "%.3f vs %.3f" % [sv, sn])
	# Agency (Grok #633/1): i silná stopa jde aktivně zmírnit bez grindu – pár sezení odborné pomoci,
	# svěření a pár bezpečných setkání se spouštěčem v malé síle během dvou týdnů.
	var ag = _tm(["domaci_nasili"], 1.0)
	var imp_ag: Dictionary = ag.find("domaci_nasili")
	imp_ag["sens"] = 0.9
	imp_ag["processed"] = 0.0
	imp_ag["avoid"] = 0.6
	ag.tick(0.0)
	var lvl0: float = ag.max_level()
	for day in 14:
		var t0 := float(day) * 1440.0
		if day % 4 == 0:
			ag.on_support(1.0, t0 + 600.0)   # odborná pomoc
		if day % 3 == 1:
			ag.on_support(0.5, t0 + 900.0)   # svěření
		if day % 2 == 0:
			ag.on_cue("shouting", 0.25, "", t0 + 1000.0, 1.0, true)  # vzdálený křik v bezpečí
		ag.tick(t0 + 1400.0)
	var lvl14: float = ag.max_level()
	check(lvl14 < lvl0 * 0.6 and float(imp_ag["avoid"]) < 0.6, "aktivní zvládání za 2 týdny citelně zmírní stopu (−%d %%) a vyhýbání klesne" % int(100.0 * (1.0 - lvl14 / lvl0)),
		"%.3f → %.3f" % [lvl0, lvl14])
	var pas = _tm(["domaci_nasili"], 1.0)
	pas.find("domaci_nasili")["sens"] = 0.9
	pas.find("domaci_nasili")["processed"] = 0.0
	pas.find("domaci_nasili")["avoid"] = 0.6
	pas.tick(0.0)
	pas.tick(14.0 * 1440.0)
	check(pas.max_level() > lvl14, "bez zvládání za stejnou dobu výrazně méně")
	check(TM.EVENT_LABEL.has("vyrazene_dvere") and TM.EVENT_LABEL.has("vyhozeni") and TM.EVENT_LABEL.has("chudoba"), "vzpomínka na vznik stopy říká, z čeho vznikla")


# ---------------------------------------------------------------- spánek a myšlenky

func _test_sleep_thoughts() -> void:
	section("Špatné sny a vtíravé vzpomínky")
	var t = _tm(["domaci_nasili"], 1.0)
	t.find("domaci_nasili")["sens"] = 0.95
	t.find("domaci_nasili")["processed"] = 0.0
	var nights := 0
	for d in 40:
		if t.nightmare(d * 1440.0 + 120.0, d, 1.0):
			nights += 1
		check_once_per_night(t, d)
	check(nights > 5 and nights < 40, "silná stopa: sny chodí často, ne každou noc", str(nights))
	var same := true
	# Determinismus: dvě stejné instance = stejné noci.
	var x1 = _tm(["sikana"], 0.9)
	var x2 = _tm(["sikana"], 0.9)
	for d in 30:
		if x1.nightmare(d * 1440.0, d, 1.0) != x2.nightmare(d * 1440.0, d, 1.0):
			same = false
	check(same, "sny deterministické (bez náhody)")
	var low = _tm(["sikana"], 0.0)
	low.find("sikana")["sens"] = 0.1
	var lown := 0
	var off := 0
	var offt = _tm(["sikana"], 1.0)
	for d in 30:
		if low.nightmare(d * 1440.0, d, 1.0):
			lown += 1
		if offt.nightmare(d * 1440.0, d, 0.0):
			off += 1
	check(lown == 0 and off == 0, "slabá stopa ani vypnutá témata sny nepřinášejí")
	# Vtíravé vzpomínky
	var q = _tm(["nehoda"], 1.0)
	q.find("nehoda")["sens"] = 0.9
	q.on_cue("bang", 1.0, "", 1000.0, 1.0, false)
	var th: Dictionary = q.intrusive_thought(1010.0, true, 1.0)
	check(not th.is_empty() and String(th["text"]) != "" and String(th["text"]).find("{") < 0, "po vlně přijde vtíravá vzpomínka (bez šablonových značek)", str(th))
	check(q.intrusive_thought(1050.0, true, 1.0).is_empty() and not q.intrusive_thought(1010.0 + TM.THOUGHT_GAP + 1.0, true, 1.0).is_empty(), "nejvýš jednou za 2 h")
	check(_tm(["nehoda"], 1.0).intrusive_thought(10.0, true, 0.0).is_empty(), "vypnutá témata: žádné vzpomínky")
	var calm = _tm(["nehoda"], 0.0)
	calm.find("nehoda")["sens"] = 0.2
	check(calm.intrusive_thought(10.0, false, 1.0).is_empty(), "klidná slabá stopa v rozptýlení se nevtírá")
	check(TM.flash_text("vyrazene_dvere", "", 60.0).find("{") < 0 and TM.flash_text("vyrazene_dvere", "", 60.0) != "" and TM.flash_text("vyrazene_dvere", "Bob Novák", 120.0).find("Novák") < 0,
		"bez jména žádné „{name}“; jen křestní jméno")
	var named := false
	for m in 200:
		if TM.flash_text("vyrazene_dvere", "Bob Novák", m * 60.0).find("Bob") >= 0:
			named = true
	check(named, "jméno člověka se ve vzpomínce objeví")
	# Moodlety a spánek
	var s = _tm(["nehoda"], 1.0)
	s.find("nehoda")["sens"] = 1.0
	s.on_cue("bang", 1.0, "", 500.0, 1.0, false)
	var me: Array = s.mood_entries(1.0, 505.0)
	check(me.size() >= 1 and float(me[0]["strength"]) < 0.0 and s.sleep_quality_mult(1.0, 505.0) < 1.0, "napětí: moodlet a horší spánek")
	check(s.mood_entries(0.0, 505.0).is_empty() and s.sleep_quality_mult(0.0, 505.0) == 1.0, "vypnutá témata: nic")
	check(s.mood_entries(1.0, 505.0 + 3000.0).is_empty(), "napětí odezní (za pár hodin žádný moodlet)")


var _nd := {}
func check_once_per_night(t, d: int) -> void:
	_nd[d] = t.nightmare_day == d
	# podruhé tutéž noc nikdy
	if t.nightmare(d * 1440.0 + 300.0, d, 1.0):
		check(false, "druhý sen tutéž noc")


func _night_had(d: int) -> bool:
	return bool(_nd.get(d, false))


# ---------------------------------------------------------------- násobiče

func _test_weights() -> void:
	section("Vliv na chování (omezené násobiče)")
	var t = _tm(["nehoda", "sikana"], 1.0)
	var empty = _tm([], 1.0)
	var bounds := true
	var exact := true
	var acts: Array = (ActionLibrary.ACTIONS as Array).duplicate()
	if acts.is_empty():
		for id in ["breathe", "go_walk", "chat", "confide", "journal", "seek_help", "drink", "hide", "doomscroll", "flirt", "sleep"]:
			acts.append(ActionLibrary.get_action(id))
	for stage in 4:
		t.on_cue("bang", 1.0, "", 1000.0 * stage, 1.0, false)
		for imp in t.imprints:
			imp["avoid"] = 0.3 * stage
		for a in acts:
			for k in [0.0, 0.5, 1.0]:
				var w: float = t.action_weight(a, k, 1000.0 * stage + 5.0)
				if w < 0.4 or w > 2.5 or is_nan(w):
					bounds = false
				if k == 0.0 and w != 1.0:
					exact = false
				if empty.action_weight(a, k, 5.0) != 1.0:
					exact = false
	check(bounds, "násobiče akcí v mezích 0,4–2,5 pro %d akcí × 3 režimy × 4 stavy" % acts.size())
	check(exact, "vypnutá témata a postava bez stop: přesně 1,0")
	var n = _tm(["nehoda"], 1.0)
	n.find("nehoda")["avoid"] = 0.8
	n.on_cue("bang", 1.0, "", 10.0, 1.0, false)
	check(n.action_weight(ActionLibrary.get_action("breathe"), 1.0, 12.0) > 1.3 and n.action_weight(ActionLibrary.get_action("go_walk"), 1.0, 12.0) < 0.85,
		"po vlně táhne dech; po nehodě se vyhýbá procházkám")
	var p = _tm([], 0.5)
	p.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 0.0)
	p.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 1.0)
	var chat: Dictionary = ActionLibrary.get_action("chat")
	check(p.target_weight("u:bob", chat, 1.0) < 0.9 and p.target_weight("u:eva", chat, 1.0) == 1.0 and p.target_weight("u:bob", chat, 0.0) == 1.0
		and p.target_weight("u:bob", ActionLibrary.get_action("journal"), 1.0) == 1.0, "člověka spojeného se stopou se straní (jen sociální akce)")
	check(p.target_weight("u:bob", chat, 1.0) >= 0.1, "nikdy úplný zákaz")
	var h = _tm(["domaci_nasili"], 1.0)
	h.find("domaci_nasili")["sens"] = 0.95
	h.find("domaci_nasili")["processed"] = 0.0
	check(h.help_need() > 0.3 and _tm([]).help_need() == 0.0 and _tm(["sikana"], 0.0).help_need() == 0.0, "silná nezpracovaná stopa = důvod vyhledat pomoc")


# ---------------------------------------------------------------- snímek

func _sample() -> RefCounted:
	var t = _tm(["domaci_nasili", "chudoba"], 0.6)
	t.on_cue("shouting", 1.0, "", 500.0, 1.0, false)
	t.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob Novák", 1.0, 510.0)
	t.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob Novák", 1.0, 520.0)
	t.acquire("vyhozeni", 0.5, "", "", 0.2, 530.0)
	t.nightmare(600.0, 1, 1.0)
	t.take_alone_night(1)
	t.tick(700.0)
	return t


func _test_snapshot() -> void:
	section("Uložení: strict snapshot, JSON, vadné varianty, fuzz")
	var t = _sample()
	var d: Dictionary = t.to_dict()
	check(TM.validate_snapshot(d), "vlastní snímek je platný")
	var r = TM.new()
	check(r.from_dict(d) and r.to_dict() == d, "round-trip beze ztráty")
	var j = JSON.parse_string(JSON.stringify(d))
	var rj = TM.new()
	check(TM.validate_snapshot(j) and rj.from_dict(j), "přes JSON (čísla jako float) projde")
	var same_beh: bool = absf(float(rj.on_cue("shouting", 0.8, "", 900.0, 1.0, false).get("strength", -1.0)) - float(r.on_cue("shouting", 0.8, "", 900.0, 1.0, false).get("strength", -2.0))) < 1e-9
	check(same_beh, "po JSON stejné chování")
	var bad: Array = []
	bad.append("x")
	bad.append({"evil": 1})
	var d1 := d.duplicate(true); d1["imprints"][0]["id"] = "neexistuje"; bad.append(d1)
	var d2 := d.duplicate(true); d2["imprints"][0]["sens"] = 1.5; bad.append(d2)
	var d3 := d.duplicate(true); d3["imprints"][0]["sens"] = NAN; bad.append(d3)
	var d4 := d.duplicate(true); d4["imprints"][0]["src"] = "hacker"; bad.append(d4)
	var d5 := d.duplicate(true); d5["imprints"][0]["who_name"] = "x".repeat(200); bad.append(d5)
	var d6 := d.duplicate(true); d6["arousal"] = -0.1; bad.append(d6)
	var d7 := d.duplicate(true); d7["pending"]["neexistuje"] = {"load": 0.5, "t": 0.0, "who": "", "who_name": ""}; bad.append(d7)
	var d8 := d.duplicate(true); d8["pending"]["chudoba"] = {"load": 9.0, "t": 0.0}; bad.append(d8)
	var d9 := d.duplicate(true); d9["imprints"][0]["extra"] = 1; bad.append(d9)
	var d10 := d.duplicate(true)
	for i in 8:
		d10["imprints"].append(d10["imprints"][0].duplicate())
	bad.append(d10)
	var d11 := d.duplicate(true); d11["imprints"][0]["t"] = INF; bad.append(d11)
	var d12 := d.duplicate(true); d12["nightmare_day"] = "dnes"; bad.append(d12)
	var d13 := d.duplicate(true)
	var ev_story: Dictionary = d13["imprints"][0].duplicate(); ev_story["id"] = "vyrazene_dvere"; ev_story["src"] = "story"; d13["imprints"] = [ev_story]; bad.append(d13)
	var d14 := d.duplicate(true)
	var st: Array = []
	for id in ["sikana", "nehoda", "rozchod", "chudoba"]:
		var x: Dictionary = d["imprints"][0].duplicate(); x["id"] = id; x["src"] = "story"; st.append(x)
	d14["imprints"] = st; bad.append(d14)
	var d15 := d.duplicate(true); d15["imprints"][0]["count"] = -1; bad.append(d15)
	var d16 := d.duplicate(true); d16["vuln"] = 2; bad.append(d16)
	var d17 := d.duplicate(true); d17["imprints"] = "x"; bad.append(d17)
	var rej := 0
	for b in bad:
		var z = TM.new()
		if not TM.validate_snapshot(b) and not z.from_dict(b):
			rej += 1
	check(rej == bad.size(), "%d vadných variant odmítnuto (a nic nenačteno)" % bad.size(), "%d/%d" % [rej, bad.size()])
	# Duplicitní otisk téhož druhu: první vyhrává.
	var dd := d.duplicate(true)
	var dup: Dictionary = dd["imprints"][0].duplicate()
	dup["sens"] = 0.01
	dd["imprints"].append(dup)
	var zd = TM.new()
	check(TM.validate_snapshot(dd) and zd.from_dict(dd) and zd.imprints.size() == d["imprints"].size(), "duplicitní otisk se zahodí")
	# Fuzz
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var crash_free := true
	var vals: Array = [null, -1, 0, 0.5, 2.0, NAN, INF, "", "x", [], {}, true, 1e14, -1e14]
	for i in 300:
		var f := d.duplicate(true)
		var target = f
		if rng.randf() < 0.6 and not (f["imprints"] as Array).is_empty():
			target = f["imprints"][rng.randi() % (f["imprints"] as Array).size()]
		var keys: Array = (target as Dictionary).keys()
		target[keys[rng.randi() % keys.size()]] = vals[rng.randi() % vals.size()]
		var z = TM.new()
		var ok: bool = z.from_dict(f)
		if ok:
			z.tick(1000.0)
			z.on_cue("shouting", 1.0, "", 1001.0, 1.0, false)
			if is_nan(z.arousal) or z.arousal < 0.0 or z.arousal > 1.0:
				crash_free = false
	check(crash_free, "fuzz 300: platné snímky po načtení počítají v mezích, vadné se odmítnou")


# ---------------------------------------------------------------- PsycheExt

func _test_psyche_ext() -> void:
	section("PsycheExt: konfigurace z mind, uložení, staré uložení")
	var p = PsycheExt.new()
	p.configure({"traumas": ["sikana", "nehoda"], "predispositions": {"anxiety": 1.0, "depression": 0.0}}, {}, 7, false)
	check(p.trauma.imprints.size() == 2 and is_equal_approx(p.trauma.vuln, 0.7), "mind.traumas → otisky; zranitelnost 0,2 + 0,5·úzkost", str(p.trauma.vuln))
	var q = PsycheExt.new()
	q.configure({"traumas": "nesmysl", "predispositions": {"anxiety": NAN}}, {}, 7, false)
	check(q.trauma.imprints.is_empty() and is_equal_approx(q.trauma.vuln, 0.2), "vadný vstup = žádné stopy, výchozí zranitelnost")
	p.trauma.on_cue("insult", 1.0, "", 100.0, 1.0, false)
	var d: Dictionary = p.to_dict()
	check(d.has("trauma") and PsycheExt.validate_snapshot(d), "snímek psychiky obsahuje stopy a je platný")
	var r = PsycheExt.new()
	r.configure({"traumas": ["chudoba"]}, {}, 7, false)
	check(r.from_dict(d) and r.trauma.to_dict() == p.trauma.to_dict(), "načtení obnoví stopy")
	var old := d.duplicate(true)
	old.erase("trauma")
	var o = PsycheExt.new()
	o.configure({"traumas": ["chudoba"]}, {}, 7, false)
	check(o.from_dict(old) and not o.trauma.find("chudoba").is_empty(), "staré uložení bez klíče: zůstanou otisky z příběhu postavy")
	var bad := d.duplicate(true)
	bad["trauma"] = {"imprints": "x"}
	check(not PsycheExt.validate_snapshot(bad), "vadná stopa zneplatní snímek psychiky")
	var act: Dictionary = ActionLibrary.get_action("breathe")
	p._now = 101.0
	var off = PsycheExt.new()
	off.configure({"traumas": ["sikana"]}, {}, 7, false)
	off.set_mode("off")
	off.trauma.arousal = 0.9
	check(off.action_weight(act, 12) == 1.0 and off.target_weight(50.0, ActionLibrary.get_action("chat"), "u:x") == 1.0, "režim vypnuto: násobiče přesně 1")


# ---------------------------------------------------------------- texty

func _all_texts() -> Array:
	var out: Array = []
	for id in TM.FLASH:
		out += TM.FLASH[id]
	out += TM.FLASH_GENERIC + TM.GROUNDING
	for id in TM.PROFILES:
		out.append(TM.cue_summary(id))
	var t = _tm(["domaci_nasili"], 1.0)
	t.find("domaci_nasili")["sens"] = 1.0
	t.find("domaci_nasili")["avoid"] = 0.9
	t.on_cue("shouting", 1.0, "", 100.0, 1.0, false)
	t.nightmare(110.0, 0, 1.0)
	t.nightmare_t = 110.0
	out += Array(t.private_lines(1.0, 120.0))
	for e in t.mood_entries(1.0, 120.0):
		out.append(String(e["label"]))
	var t2 = _tm(["sikana"], 0.5)
	t2.find("sikana")["processed"] = 0.9
	out += Array(t2.private_lines(1.0, 10.0))
	for id in Schema.TRAUMAS:
		out.append(FX.trauma_text(String(id)))
	return out


func _test_texts() -> void:
	section("Texty: citlivost, žádná čísla, poctivé vysvětlení")
	var texts := _all_texts()
	var bad := []
	var digits := []
	for s in texts:
		var l := String(s).to_lower()
		for w in BAD_WORDS:
			if l.find(w) >= 0:
				bad.append(s)
		var re := RegEx.new()
		re.compile("[0-9]")
		if re.search(String(s)) != null:
			digits.append(s)
	check(bad.is_empty(), "žádné podrobnosti násilí ani metod (%d textů)" % texts.size(), str(bad))
	check(digits.is_empty(), "žádná čísla v textech pro hráče", str(digits))
	var t = _tm(["domaci_nasili"], 1.0)
	var lines: PackedStringArray = t.private_lines(1.0, 1.0)
	check(" ".join(lines).find("odborná pomoc") >= 0 and " ".join(lines).find("křik") >= 0, "soukromý řádek: co spouští a co pomáhá")
	check(t.private_lines(0.0, 1.0).is_empty(), "vypnutá témata: žádné řádky")
	var sik := FX.trauma_text("sikana")
	check(sik.find("urážky") >= 0 and sik.find("vidíš ji jen ty") >= 0 and sik.find("nikdy není bonusem ani trestem") >= 0 and sik.find("Ve hře zatím") < 0,
		"editor Příběh: poctivý popis dopadů a spouštěčů", sik)


# ---------------------------------------------------------------- výkon

func _test_perf() -> void:
	section("Výkon")
	var t = _tm(["domaci_nasili", "sikana", "chudoba"], 0.7)
	var chat: Dictionary = ActionLibrary.get_action("chat")
	var t0 := Time.get_ticks_usec()
	for i in 10000:
		t.on_cue("shouting", 0.7, "", float(i) * 3.0, 1.0, false)
		t.tick(float(i) * 3.0 + 1.0)
		t.action_weight(chat, 1.0, float(i) * 3.0 + 1.0)
	var us := float(Time.get_ticks_usec() - t0) / 10000.0
	check(us < 60.0, "spouštěč + krok + násobič %.1f µs" % us)


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	add_child(w)
	return w


## Zapíše zkušenosti do skutečného záznamu postavy (CharacterData) a použije ho přes apply_character_private.
func _give_traumas(world: Node3D, s: Node3D, ids: Array, anxiety: float) -> void:
	var rec: Resource = world._character_records[String(s.name)]
	var mind: Dictionary = rec.mind.duplicate(true)
	mind["traumas"] = ids.duplicate()
	if anxiety >= 0.0:
		var pr: Dictionary = mind.get("predispositions", {}) if typeof(mind.get("predispositions", {})) == TYPE_DICTIONARY else {}
		pr["anxiety"] = anxiety
		mind["predispositions"] = pr
	rec.mind = mind
	s.apply_character_private(rec.to_dict(), true)


func _gs() -> Node:
	return get_node_or_null("/root/GameSettings")


func _test_world() -> void:
	section("Herní svět")
	var world := _offline_world("TraumaWorld")
	await get_tree().process_frame
	check(world.sims.size() >= 3, "domácnost má aspoň tři postavy")
	if world.sims.size() < 3:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var c: Node3D = world.sims[2]
	_give_traumas(world, a, ["domaci_nasili", "sikana"], 0.8)
	_give_traumas(world, c, ["chudoba"], -1.0)
	check(a.psy.trauma.imprints.size() == 2 and c.psy.trauma.imprints.size() == 1 and not b.psy.trauma.has_imprints(), "CharacterData mind.traumas → stopy (skutečné apply_character_private)")
	# Hádka a–b: a zareaguje, b bez stop ne.
	a.global_position = Vector3(0, a.global_position.y, 0)
	b.global_position = Vector3(1, b.global_position.y, 0)
	c.global_position = Vector3(30, c.global_position.y, 30)
	var fear0 := float(a.emotions.level("fear"))
	a._social_outcome(b, -10.0, "argue")
	check(float(a.mental.stress_sources.get("trauma_cue", 0.0)) > 0.0 and a.psy.trauma.arousal > 0.0 and float(a.emotions.level("fear")) > fear0,
		"hádka: vlna napětí, stres a strach u postavy se stopou")
	check(float(b.mental.stress_sources.get("trauma_cue", 0.0)) == 0.0 and b.psy.trauma.arousal == 0.0, "postava bez stop reaguje jen běžným stresem")
	# Urážka (b urazí a) – sikana
	var cnt0 := int(a.psy.trauma.find("sikana")["count"])
	clock.total_minutes += 200.0
	b._social_outcome(a, -10.0, "insult")
	check(int(a.psy.trauma.find("sikana")["count"]) == cnt0 + 1, "urážka zasáhne stopu po šikaně")
	# Svědek hádky
	c.global_position = Vector3(2, c.global_position.y, 1)
	a.psy.trauma.imprints[0]["last_trig"] = -1.0e12
	var arc0: float = a.psy.trauma.arousal
	clock.total_minutes += 300.0
	b._social_outcome(c, -10.0, "argue")
	check(a.psy.trauma.arousal > 0.0 and int(a.psy.trauma.find("domaci_nasili")["count"]) >= 2, "svědek hádky se stopou po křiku zareaguje", "%.3f" % arc0)
	# Upomínka (BillsHooks) – c se stopou po chudobě
	var cc0 := int(c.psy.trauma.find("chudoba")["count"])
	BillsHooks._apply_event(world, null, {"kind": "late_fee"}, float(clock.total_minutes), clock.get_day())
	check(int(c.psy.trauma.find("chudoba")["count"]) == cc0 + 1, "upomínka zasáhne stopu po chudobě (skutečný BillsHooks)")
	# Výzva k vystěhování zanechá zátěž (a s vysokým stresem časem stopu)
	BillsHooks._apply_event(world, null, {"kind": "evict_notice"}, float(clock.total_minutes) + 1.0, clock.get_day())
	check(b.psy.trauma.pending.has("chudoba") or b.psy.trauma.has_imprints(), "výzva k vystěhování: zátěž u postavy bez stop")
	# Padák
	CareerHooks._apply_fired(b)
	check(b.psy.trauma.pending.has("vyhozeni") or not b.psy.trauma.find("vyhozeni").is_empty(), "padák (CareerHooks) zanechá zátěž")
	# Stopa ze hry s člověkem: b vyrazí a dveře opakovaně ve velkém stresu
	a.mental.stress = 95.0
	var res1: String = a.trauma_acquire("vyrazene_dvere", 0.9, b)
	var res2: String = a.trauma_acquire("vyrazene_dvere", 0.9, b)
	var mem_ok := false
	for m in a.memories if a.get("memories") != null else []:
		if String(m.get("text", m) if typeof(m) == TYPE_DICTIONARY else m).find("vyražené dveře") >= 0:
			mem_ok = true
	check(mem_ok or a.get("memories") == null, "vzpomínka postavy uvádí důvod vzniku stopy")
	check(res1 in ["", "created"] and res2 in ["created", "deepened"] and not a.psy.trauma.find("vyrazene_dvere").is_empty()
		and String(a.psy.trauma.find("vyrazene_dvere")["who"]) == a.memory_key(b) and String(a.psy.trauma.find("vyrazene_dvere")["src"]) == "event",
		"vpád ve velkém stresu (u zranitelné postavy i jediný) zanechá stopu spojenou s tím člověkem", res1 + "/" + res2)
	# Blízkost toho člověka v kroku traumatu (přes hodinu)
	a.psy.trauma.find("vyrazene_dvere")["last_trig"] = -1.0e12
	b.global_position = a.global_position + Vector3(2, 0, 0)
	var cnt_v := int(a.psy.trauma.find("vyrazene_dvere")["count"])
	clock.total_minutes = floor(float(clock.total_minutes) / 60.0) * 60.0 + 59.0
	clock.total_minutes += 2.0
	a._trauma_tick(2.0)
	check(int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt_v + 1, "blízkost člověka spojeného se stopou spouští (hodinový krok)")
	var chat: Dictionary = ActionLibrary.get_action("chat")
	check(a.psy.trauma.target_weight(a.memory_key(b), chat, a.psy.k()) < 0.95 and a.psy.trauma.target_weight(a.memory_key(c), chat, a.psy.k()) == 1.0,
		"výběr partnera (stopa v psychice postavy): straní se jen jeho")
	# Uzemnění přes skutečné _finish dechového cvičení
	a.psy.trauma.arousal = 0.8
	a.psy.trauma.arousal_t = float(clock.total_minutes)
	a.current_action = ActionLibrary.get_action("breathe").duplicate(true)
	a.state = a.State.ACTING
	a.action_elapsed = float(a.current_action.get("duration", 10.0))
	a.target = null
	a._finish(false)
	check(a.psy.trauma.arousal < 0.6, "dechové cvičení (skutečné _finish) vlnu ztlumí", "%.2f" % a.psy.trauma.arousal)
	# Vtíravá vzpomínka v myšlenkách a soukromé řádky
	var lines: PackedStringArray = a.psyche_private_lines()
	check(" ".join(lines).find("tělo zareaguje dřív než hlava") >= 0, "soukromé řádky vlastníka (slova)")
	var re := RegEx.new()
	re.compile("[0-9]")
	var nod := true
	for l in lines:
		if l.find("starou věc") >= 0 and re.search(l) != null:
			nod = false
	check(nod, "bez čísel")
	# Den simulace: nic nespadne, žádné NaN
	var nan_free := true
	for i in 144:
		clock.total_minutes += 10.0
		for s in world.sims:
			s.sim_tick(10.0)
			for k in s.needs.values:
				if is_nan(float(s.needs.values[k])):
					nan_free = false
			if is_nan(s.psy.trauma.arousal):
				nan_free = false
	check(nan_free, "24 h simulace se stopami bez NaN")
	var thoughts := 0
	for th in a.mental.thoughts:
		if String(th.get("kind", "")) in ["inner_trauma", "inner_relief"]:
			thoughts += 1
			if String(th["text"]).find("{") >= 0:
				nan_free = false
	check(nan_free, "myšlenky bez šablonových značek (%d traumatických/úlevných)" % thoughts)
	# Režim vypnuto: žádné reakce
	var gs := _gs()
	if gs != null:
		var prev_persist = gs.persist
		gs.persist = false
		var prev_mode = gs.get_value("mental_health")
		gs.set_value("mental_health", "off", false)
		a.sim_tick(1.0)
		check(a.psy.k() == 0.0, "vypnuto: k = 0")
		var src0 := float(a.mental.stress_sources.get("trauma_cue", 0.0))
		a.psy.trauma.imprints[0]["last_trig"] = -1.0e12
		check(a.trauma_cue("shouting", 1.0, b).is_empty() and float(a.mental.stress_sources.get("trauma_cue", 0.0)) == src0 and a.trauma_acquire("domaci_nasili", 1.0, b) == "",
			"vypnutá témata: spouštěče ani nové stopy nic nedělají")
		check(a.psyche_private_lines().size() == 0 or " ".join(a.psyche_private_lines()).find("starou věc") < 0, "vypnutá témata: žádné řádky o traumatu")
		gs.set_value("mental_health", prev_mode, false)
		gs.persist = prev_persist
		a.sim_tick(1.0)
	# Uložení hry (GameSave capture → JSON → apply)
	var data: Dictionary = GameSave.capture(world, true)
	check(bool(data.get("ok", false)), "GameSave: zachycení hry", str(data.get("reason", "")))
	var js: Dictionary = (data.get("data", {}) as Dictionary).duplicate(true)
	var before: Dictionary = a.psy.trauma.to_dict()
	a.psy.trauma = TM.new()
	var ar: Dictionary = GameSave.apply(world, js, true)
	check(bool(ar.get("ok", false)), "GameSave: zachycení a obnova hry projde", str(ar).substr(0, 200))
	var after: Dictionary = world.sims[0].psy.trauma.to_dict()
	check(after.get("imprints", []).size() == before.get("imprints", []).size() and is_equal_approx(float(after["arousal"]), float(before["arousal"])),
		"stopy přežijí uložení hry")
	# Soukromí: veřejná data postavy stopy neobsahují
	var cdp := {"identity": {"first_name": "Ana"}, "mind": {"traumas": ["domaci_nasili"]}, "appearance": {}}
	var pub := JSON.stringify(world.net.public_spawn_data(cdp))
	check(pub.find("trauma") < 0 and pub.find("domaci_nasili") < 0, "veřejná data spawnu o stopách nic neprozradí")
	world.free()
