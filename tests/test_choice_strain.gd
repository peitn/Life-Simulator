extends "res://tests/test_base.gd"
## (a) Zúžené volby pod úzkostí (4. 12. 2026): ChoiceStrain (scripts/sim/choice_strain.gd) + SimAgent
## (strain_person / strain_for / strain_hud / _maybe_choke / _strain_overcome / příprava v _finish) + HUD
## (apply_strain_hints). Ověřuje: druhy vět a výjimky (vyhledat pomoc, odvolat souhlas, odpovědi na návrhy,
## uklidnění v atace), rozsahy a monotonii napětí, fuzz vstupů, stupně a šance (strop 50 %, půlení,
## záruka průchodu), běhový záznam pokusů, rozložení zaseknutí (Monte Carlo), texty (bez čísel,
## bez sebeobviňování, gramatika pro 4 rody), herní svět (úzkostná vs. klidná postava, zátěž vázaná na osobu
## z traumatu i zrady, skutečné _finish dechu, příkaz přes command(), determinismus, RNG klidné postavy
## beze změny), režimy obsahu full/muted/off, soukromí detailu (jen celá čísla 0–3), HUD a výkon.
## Spuštění: godot_run scene=res://tests/test_choice_strain.tscn

const CS := preload("res://scripts/sim/choice_strain.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Grammar := preload("res://scripts/core/grammar_cs.gd")

const BLAME_WORDS := ["selhal", "neschopn", "hloup", "ubož", "trapn", "zbabě", "k ničemu", "nenávidím se", "sebevra", "zabít"]

var clock: Node
var save_dir := ""


class _DenyContent extends Node:
	func allows_content(_c: String) -> bool:
		return false


func _ready() -> void:
	watchdog_seconds = 200.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 4000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	var gs := _gs()
	if gs != null:
		gs.persist = false
		gs.reset()
	save_dir = "user://test-strain-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_kinds()
	_test_strain_units()
	_test_fuzz()
	_test_tiers_chance()
	_test_log()
	_test_monte_carlo()
	_test_texts()
	_test_hud()
	await _test_world()
	clock.running = false
	finish("test_choice_strain")


func _gs() -> Node:
	return get_node_or_null("/root/GameSettings")


# ---------------------------------------------------------------- druhy a výjimky

func _test_kinds() -> void:
	section("Druhy vět a výjimky")
	check(CS.kind_of({"id": "chat"}) == CS.KIND_CONTACT, "povídat si = kontakt")
	var exp_ok := true
	for id in ["confide", "ask_out", "flirt", "apologize", "bury_hatchet", "intimacy_offer", "confess_debt", "confess_gambling", "confess_hustle"]:
		exp_ok = exp_ok and CS.kind_of({"id": id}) == CS.KIND_EXPOSE
	check(exp_ok, "svěřit se, rande, flirt, omluva, usmíření, přiznání = odhalit se")
	var as_ok := true
	for id in ["clear_air", "confront_cheating", "confront_gossip", "deny_gossip", "reproach"]:
		as_ok = as_ok and CS.kind_of({"id": id}) == CS.KIND_ASSERT
	check(as_ok, "vyříkat si, konfrontace, popření, výtka = postavit se")
	var free_ok := true
	for id in ["seek_help", "intimacy_withdraw", "break_up", "comfort_panic", "breathe", "cancel", "hesitate", "panic", "insult", "slander_rival",
			"emotional_blackmail", "guilt_trip", "stonewalling", "secret_date", "watch_tv", "", "nesmysl"]:
		free_ok = free_ok and CS.kind_of({"id": id}) == ""
	check(free_ok, "vždy volné: pomoc, ODVOLÁNÍ SOUHLASU, ROZCHOD, uklidnění v atace, dech, manipulace a urážky mimo modul")
	check(CS.kind_of({"id": "ask_out", "consent_by": "p7"}) == "" and CS.kind_of({"id": "confide", "usable_in_panic": true}) == ""
		and CS.kind_of({"id": "chat", "system": true}) == "" and CS.kind_of({"id": "chat", "involuntary": true}) == "",
		"odpověď na návrh jiného hráče, akce v atace, systémové a mimovolní akce se nezaseknou")
	# Každá akce v ACTION_KIND opravdu existuje v ActionLibrary (žádný překlep, který by tiše nic nedělal).
	var exists := true
	for id in CS.ACTION_KIND:
		if ActionLibrary.get_action(String(id)).is_empty():
			exists = false
	check(exists, "všechny vázané akce existují v ActionLibrary")
	var lib_free := true
	for a in ActionLibrary.ACTIONS:
		if bool(a.get("usable_in_panic", false)) and CS.is_strainable(a):
			lib_free = false
	check(lib_free and not CS.is_strainable(ActionLibrary.get_action("intimacy_withdraw")) and not CS.is_strainable(ActionLibrary.get_action("seek_help")),
		"skutečné definice: odvolat souhlas a vyhledat pomoc nikdy")


# ---------------------------------------------------------------- napětí

func _test_strain_units() -> void:
	section("Napětí: rozsahy, monotonie, režimy, příprava")
	var calm := {"arousal": 0.1, "social": 0.05, "low": 0.0, "person": 0.0, "k": 1.0}
	var all_zero := true
	for kind in CS.KINDS:
		all_zero = all_zero and CS.tier(CS.strain(kind, calm)) == 0
	check(all_zero, "klidná postava: všechny volby volné")
	check(CS.strain("nesmysl", calm) == 0.0, "neznámý druh = 0")
	var mono := true
	for kind in CS.KINDS:
		for key in ["arousal", "social", "low", "person"]:
			var prev := -1.0
			for i in 11:
				var c := {"arousal": 0.3, "social": 0.3, "low": 0.3, "person": 0.0, "k": 1.0}
				c[key] = float(i) / 10.0
				var s := CS.strain(kind, c)
				if s < prev - 1e-9:
					mono = false
				prev = s
	check(mono, "napětí neklesá s úzkostí, sociálním strachem, depresí ani zátěží z osoby")
	var hi := {"arousal": 0.9, "social": 0.7, "low": 0.6, "person": 0.0, "k": 1.0}
	check(CS.strain(CS.KIND_ASSERT, hi) > CS.strain(CS.KIND_CONTACT, {"arousal": 0.9, "social": 0.0, "low": 0.0, "k": 1.0}),
		"postavit se pod bušícím srdcem je těžší než prostý kontakt bez sociálního strachu")
	check(CS.strain(CS.KIND_EXPOSE, {"low": 1.0, "k": 1.0}) > CS.strain(CS.KIND_CONTACT, {"low": 1.0, "k": 1.0}),
		"deprese ztěžuje hlavně odhalit se (ne prostý kontakt)")
	var full := CS.strain(CS.KIND_ASSERT, hi)
	var hm := hi.duplicate()
	hm["k"] = 0.5
	var ho := hi.duplicate()
	ho["k"] = 0.0
	check(is_equal_approx(CS.strain(CS.KIND_ASSERT, hm), full * 0.5) and CS.strain(CS.KIND_ASSERT, ho) == 0.0, "ztlumeno = polovina, vypnuto = 0")
	var hs := hi.duplicate()
	hs["steady"] = true
	check(is_equal_approx(CS.strain(CS.KIND_ASSERT, hs), maxf(full - CS.STEADY_RELIEF, 0.0)), "příprava (dech) sníží napětí o STEADY_RELIEF")
	var pp := {"arousal": 0.2, "social": 0.1, "person": 0.9, "k": 1.0}
	var p0 := {"arousal": 0.2, "social": 0.1, "person": 0.0, "k": 1.0}
	check(CS.tier(CS.strain(CS.KIND_ASSERT, pp)) >= 2 and CS.tier(CS.strain(CS.KIND_ASSERT, p0)) == 0,
		"silná zkušenost s konkrétním člověkem dělá těžkou větu i bez celkové úzkosti")


func _test_fuzz() -> void:
	section("Fuzz vstupů")
	var r := RandomNumberGenerator.new()
	r.seed = 42
	var junk: Array = [NAN, INF, -INF, -5.0, 7.0, "0.9", null, [], {}, true, 1e30, -1e30, 0, 1]
	var ok := true
	for i in 3000:
		var c := {}
		for key in ["arousal", "social", "low", "person", "k"]:
			c[key] = junk[r.randi() % junk.size()] if r.randf() < 0.5 else r.randf_range(-2.0, 3.0)
		if r.randf() < 0.3:
			c["steady"] = junk[r.randi() % junk.size()] if r.randf() < 0.5 else true
		for kind in CS.KINDS:
			var s := CS.strain(kind, c)
			if not (s >= 0.0 and s <= 1.0) or is_nan(s):
				ok = false
	check(ok, "3000 náhodných i vadných vstupů: napětí vždy v 0..1, žádné NaN")
	check(CS.tier(NAN) == 0 and CS.tier(-1.0) == 0 and CS.tier(9.0) == 3, "stupeň z NaN/mimo rozsah bezpečně")


func _test_tiers_chance() -> void:
	section("Stupně a šance zaseknutí")
	check(CS.tier(0.29) == 0 and CS.tier(0.3) == 1 and CS.tier(0.49) == 1 and CS.tier(0.5) == 2 and CS.tier(0.719) == 2 and CS.tier(0.72) == 3,
		"hranice stupňů 0,3 / 0,5 / 0,72")
	var cap := true
	for t in range(-2, 7):
		for f in range(-1, 6):
			var p := CS.choke_chance(t, f)
			if p < 0.0 or p > 0.5 + 1e-9:
				cap = false
	check(cap, "šance nikdy nepřekročí 50 % (žádná jistota) ani nejde do záporu")
	check(CS.choke_chance(0, 0) == 0.0 and CS.choke_chance(3, 0) == 0.5 and is_equal_approx(CS.choke_chance(3, 1), 0.25)
		and CS.choke_chance(3, CS.MAX_FAILS) == 0.0 and CS.choke_chance(2, 9) == 0.0, "volná volba se nezasekne; každý pokus půlí šanci; po 2 zaseknutích projde vždy")
	check(CS.hint(0) == "" and CS.hint(2).find("zaseknout") >= 0 and CS.hint(9) == CS.hint(3) and CS.hint(-3) == "", "slovní označení bez čísel")


func _test_log() -> void:
	section("Běhový záznam pokusů (StrainLog)")
	var lg = CS.StrainLog.new()
	var k1 := CS.log_key(CS.KIND_ASSERT, "u:bob")
	check(lg.fails(k1, 100.0) == 0, "prázdný záznam = 0")
	lg.note_fail(k1, 100.0)
	lg.note_fail(k1, 130.0)
	check(lg.fails(k1, 140.0) == 2, "dvě zaseknutí v okně")
	check(lg.fails(k1, 130.0 + CS.WINDOW + 1.0) == 0, "po okně (2 h) se počítá znovu")
	check(lg.fails(CS.log_key(CS.KIND_ASSERT, "u:eva"), 140.0) == 0 and lg.fails(CS.log_key(CS.KIND_EXPOSE, "u:bob"), 140.0) == 0,
		"jiná osoba / jiný druh věty má svůj počet")
	lg.note_success(k1)
	check(lg.fails(k1, 140.0) == 0, "úspěch záznam smaže")
	lg.note_fail(k1, NAN)
	check(lg.fails(k1, NAN) == 0 and lg.entries.is_empty(), "NaN čas nic nezapíše")
	for i in 40:
		lg.note_fail(CS.log_key(CS.KIND_CONTACT, "u:%d" % i), 200.0 + i)
	check(lg.entries.size() == CS.MAX_LOG and lg.fails(CS.log_key(CS.KIND_CONTACT, "u:39"), 240.0) == 1 and lg.fails(CS.log_key(CS.KIND_CONTACT, "u:0"), 240.0) == 0,
		"záznam má strop a vypadnou nejstarší")
	check(not lg.is_steady(300.0), "bez přípravy není klid")
	lg.steady(300.0)
	check(lg.is_steady(300.0) and lg.is_steady(300.0 + CS.STEADY_MIN) and not lg.is_steady(300.0 + CS.STEADY_MIN + 1.0) and not lg.is_steady(299.0),
		"příprava platí 45 minut (a ne zpětně)")
	check(lg.fails(CS.log_key(CS.KIND_CONTACT, "u:39"), 239.0 - 2.0 * CS.WINDOW) == 0, "čas před zápisem (rewind) nepočítá staré pokusy")
	var rk := CS.log_key(CS.KIND_EXPOSE, "u:ann")
	check(lg.reward_ok(rk, 500.0) and not lg.reward_ok(rk, 560.0) and not lg.reward_ok(rk, 500.0 + CS.WINDOW - 1.0) and lg.reward_ok(rk, 500.0 + CS.WINDOW)
		and lg.reward_ok(CS.log_key(CS.KIND_ASSERT, "u:ann"), 560.0) and not lg.reward_ok(rk, NAN),
		"odměna za překonání nejvýš jednou za okno pro osobu a druh (NaN nikdy)")
	for i in 40:
		lg.reward_ok("x|%d" % i, 900.0 + i)
	check(lg.rewarded.size() == CS.MAX_LOG, "záznam odměn má strop")


func _test_monte_carlo() -> void:
	section("Rozložení zaseknutí (Monte Carlo, stupeň 3)")
	var r := RandomNumberGenerator.new()
	var max_run := 0
	var first_chokes := 0
	var attempts_needed: Array = [0, 0, 0, 0]
	var n := 20000
	for s in n:
		r.seed = s + 1
		var lg = CS.StrainLog.new()
		var key := CS.log_key(CS.KIND_ASSERT, "u:x")
		var run := 0
		for attempt in 6:
			var p := CS.choke_chance(3, lg.fails(key, 1000.0 + attempt))
			if p > 0.0 and r.randf() < p:
				lg.note_fail(key, 1000.0 + attempt)
				run += 1
				if attempt == 0:
					first_chokes += 1
			else:
				attempts_needed[mini(attempt, 3)] += 1
				break
		max_run = maxi(max_run, run)
	var share := float(first_chokes) / float(n)
	check(max_run <= CS.MAX_FAILS, "nikdy víc než %d zaseknutí po sobě – třetí pokus projde vždy" % CS.MAX_FAILS, str(max_run))
	check(absf(share - 0.5) < 0.02, "první pokus ve stupni 3 se zasekne zhruba v polovině případů", "%.3f" % share)
	check(int(attempts_needed[0]) + int(attempts_needed[1]) + int(attempts_needed[2]) == n and int(attempts_needed[3]) == 0,
		"všech %d sérií skončilo průchodem nejpozději na 3. pokus" % n, str(attempts_needed))


func _test_texts() -> void:
	section("Texty: bez čísel, bez sebeobviňování, čeština pro 4 rody")
	var re := RegEx.new()
	re.compile("[0-9]")
	var all: Array = []
	for k in CS.CHOKE_THOUGHTS:
		all.append_array(CS.CHOKE_THOUGHTS[k])
	for k in CS.CHOKE_LINES:
		all.append_array(CS.CHOKE_LINES[k])
	all.append_array(CS.OVERCOME_THOUGHTS)
	all.append_array(CS.HINTS)
	var no_digits := true
	var no_blame := true
	var forms_ok := true
	for tx in all:
		if re.search(String(tx)) != null:
			no_digits = false
		for w in BLAME_WORDS:
			if String(tx).to_lower().find(w) >= 0:
				no_blame = false
		for g in Grammar.GRAMMARS:
			var f := Grammar.form(String(tx), g)
			if f.find("(a)") >= 0 or f.find("{") >= 0:
				forms_ok = false
	check(no_digits, "žádná čísla v textech")
	check(no_blame, "žádné sebeobviňování ani násilné výrazy")
	check(forms_ok, "Grammar.form vyřeší všechny značky pro on/ona/ono/oni")
	check(Grammar.form("spolkl(a)", "f") == "spolkla" and Grammar.form("spolkl(a)", "pl") == "spolkli", "tvary příčestí")
	var paths_ok := true
	for k in CS.KINDS:
		var t2 := CS.choke_thought(k, 1)
		if t2.find("Zkusím") < 0 and t2.find("příště") < 0 and t2.find("znovu") < 0:
			paths_ok = false
	check(paths_ok, "myšlenka po druhém zaseknutí vždy ukazuje cestu dál")


# ---------------------------------------------------------------- HUD

func _list(items: Array) -> ItemList:
	var l := ItemList.new()
	for it in items:
		var idx := l.add_item(String(it[0]))
		l.set_item_metadata(idx, it[1])
	return l


func _test_hud() -> void:
	section("HUD: označení těžkých voleb")
	var items := [["✕ Zrušit", ["cancel", ""]], ["Řeči – věřit", ["__verdict", 3, "believe"]], ["Povídat si: Bob", ["chat", "Bob"]],
		["Svěřit se: Bob", ["confide", "Bob"]], ["Vyříkat si to: Bob", ["clear_air", "Bob"]], ["Vyříkat si to: Eva", ["clear_air", "Eva"]], ["Rozejít se: Bob", ["break_up", "Bob"]],
		["Odvolat souhlas: Bob", ["intimacy_withdraw", "Bob"]], ["Lednice – svačina", ["snack", 0]], ["Přiznává dluhy", ["confess_debt", ""]],
		["Vyhledat pomoc", ["seek_help", ""]]]
	var info := {"strain": {"k": {"contact": 0, "expose": 2, "assert": 1}, "who": {"Bob": {"contact": 1, "expose": 3, "assert": 3}}}}
	var l := _list(items)
	Hud.apply_strain_hints(l, info, null)
	check(l.item_count == items.size() + 1 and l.get_item_text(1).begins_with("Nejdřív se nadechnout") and Array(l.get_item_metadata(1)) == ["breathe", ""],
		"při těžké volbě se nahoře nabídne dech (hned pod Zrušit)")
	# Indexy po vložení řádku: původní i ≥ 1 se posunuly o 1.
	check(l.get_item_text(3).ends_with(CS.hint(1)), "povídat si s Bobem: nesvůj (osoba přebíjí obecné)", l.get_item_text(3))
	check(l.get_item_text(4).ends_with(CS.hint(3)) and l.get_item_custom_fg_color(4) != Color(0, 0, 0, 0), "svěřit se Bobovi: stupeň 3 se slovy a ztlumenou barvou")
	check(l.get_item_text(6).ends_with(CS.hint(1)), "vyříkat si to s Evou: obecný stupeň", l.get_item_text(6))
	check(l.get_item_text(7) == "Rozejít se: Bob" and l.get_item_text(8) == "Odvolat souhlas: Bob" and l.get_item_text(11) == "Vyhledat pomoc", "rozchod, odvolat souhlas a vyhledat pomoc bez označení (i když je Bob stupeň 3)")
	check(l.get_item_text(2) == "Řeči – věřit" and l.get_item_text(9) == "Lednice – svačina", "verdikty a předměty beze změny")
	check(l.get_item_text(10).ends_with(CS.hint(2)), "přiznání dluhu (bez cíle): obecný stupeň odhalení")
	var all_sel := true
	for i in l.item_count:
		if l.is_item_disabled(i) or not l.is_item_selectable(i):
			all_sel = false
	check(all_sel, "všechny volby zůstávají vybratelné (nic se neskrývá ani nezakazuje)")
	l.free()
	var l2 := _list(items)
	Hud.apply_strain_hints(l2, {}, null)
	var same := l2.item_count == items.size()
	for i in l2.item_count:
		same = same and l2.get_item_text(i) == String(items[i][0])
	check(same, "bez stupňů (starší server / vypnutá témata) se nic nemění")
	l2.free()
	var l3 := _list(items)
	var deny := _DenyContent.new()
	Hud.apply_strain_hints(l3, {"strain": {"k": {"assert": 2}}}, deny)
	check(l3.item_count == items.size(), "když nastavení zakáže akci dechu, řádek se nenabízí")
	deny.free()
	l3.free()
	var junk_ok := true
	for bad in [{"strain": "x"}, {"strain": {"k": "x", "who": 5}}, {"strain": {"k": {"assert": "3"}, "who": {"Bob": [1]}}},
			{"strain": {"k": {"assert": 99, "expose": -7}, "who": {"Bob": {"assert": NAN}}}}]:
		var lj := _list(items)
		Hud.apply_strain_hints(lj, bad, null)
		for i in lj.item_count:
			var tx := lj.get_item_text(i)
			if tx.find(CS.hint(3)) >= 0 and tx.find("Vyříkat") < 0:
				pass
		lj.free()
	check(junk_ok and CS.hud_tier({"k": {"assert": 99}}, "clear_air") == 3 and CS.hud_tier({"k": {"assert": 3}}, "break_up") == 0 and CS.hud_tier({"k": {"expose": -7}}, "confide") == 0
		and CS.hud_tier("x", "chat") == 0 and CS.hud_tier({"who": {"Bob": {"assert": "3"}}}, "clear_air", "Bob") == 0,
		"vadná data od serveru: bez pádu, stupně oříznuté na 0–3")
	check(CS.any_hard({"k": {"contact": 1}, "who": {"Bob": {"assert": 2}}}) and not CS.any_hard({"k": {"contact": 1}}) and not CS.any_hard(null),
		"any_hard pozná těžkou volbu i jen u jedné osoby")


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	add_child(w)
	return w


func _set_anxiety(world: Node3D, s: Node3D, anxiety: float) -> void:
	var rec: Resource = world._character_records[String(s.name)]
	var mind: Dictionary = rec.mind.duplicate(true)
	var pr: Dictionary = mind.get("predispositions", {}) if typeof(mind.get("predispositions", {})) == TYPE_DICTIONARY else {}
	pr["anxiety"] = anxiety
	mind["predispositions"] = pr
	rec.mind = mind
	s.apply_character_private(rec.to_dict(), true)


func _make_tense(s: Node3D, level: float) -> void:
	s.mental.arousal = level
	s.mental.positive_arousal = 0.0
	s.mental.threat = clampf(level / 100.0, 0.0, 1.0)
	s.mental.stress = 60.0


func _reset_idle(s: Node3D) -> void:
	s.player_queue.clear()
	s.current_action = {}
	s.target = null
	s.state = s.State.IDLE


func _test_world() -> void:
	section("Herní svět")
	var world := _offline_world("StrainWorld")
	await get_tree().process_frame
	check(world.sims.size() >= 3, "domácnost má aspoň tři postavy")
	if world.sims.size() < 3:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var c: Node3D = world.sims[2]
	var break_up: Dictionary = ActionLibrary.get_action("clear_air")  # těžká věta „postavit se“
	var chat: Dictionary = ActionLibrary.get_action("chat")
	# Klidná postava: nic, a RNG beze změny.
	_reset_idle(a)
	a.mental.arousal = 5.0
	a.mental.threat = 0.0
	a.mental.stress = 10.0
	var hud0: Dictionary = a.strain_hud()
	var zero := true
	for k in CS.KINDS:
		zero = zero and int(hud0["k"][k]) == 0
	check(zero and (hud0["who"] as Dictionary).is_empty(), "klidná postava bez zkušeností: všechny stupně 0")
	var st0: int = a.rng.state
	var choked0: bool = a._maybe_choke({"action": break_up, "target": b})
	check(not choked0 and a.rng.state == st0, "klidná postava se nezasekne a nečerpá RNG (průběh beze změny)")
	# Úzkostná postava.
	_set_anxiety(world, a, 0.9)
	_make_tense(a, 92.0)
	var t_as := CS.tier(a.strain_for(CS.KIND_ASSERT, b))
	var t_ct := CS.tier(a.strain_for(CS.KIND_CONTACT, b))
	check(t_as >= 2, "úzkost: postavit se je těžké", str(t_as))
	check(t_ct >= 1 and t_ct <= t_as + 1, "úzkost: i kontakt je nesvůj", str(t_ct))
	# Série pokusů o rozchod: zaseknutí max. 2× po sobě, pak projde.
	var lines_before: int = a.mental.thoughts.size()
	var chokes := 0
	var passed := false
	var src0 := float(a.mental.stress_sources.get("choice_freeze", 0.0))
	a.strain_log = CS.StrainLog.new()
	var seq_rng_state: int = a.rng.state
	var seq: Array = []
	for attempt in 4:
		_reset_idle(a)
		_make_tense(a, 92.0)
		clock.total_minutes += 5.0
		var ch: bool = a._maybe_choke({"action": break_up, "target": b})
		seq.append(ch)
		if ch:
			chokes += 1
			check(String(a.current_action.get("strain_choke", "")) == CS.KIND_ASSERT and String(a.current_action.get("label", "")) == "Zarazí se a nic neřekne"
				and a.target == null, "zaseknutí: krátká chvíle s veřejně neutrálním popisem (pokus %d)" % (attempt + 1))
			a._finish(true)
		else:
			passed = true
			break
	check(passed and chokes <= CS.MAX_FAILS, "nejvýš %d zaseknutí, pak „vyříkat si to“ projde" % CS.MAX_FAILS, str(seq))
	if chokes > 0:
		check(float(a.mental.stress_sources.get("choice_freeze", 0.0)) > src0 and a.mood.has_moodlet("slova_nesla_ven")
			and a.mental.thoughts.size() > lines_before, "zaseknutí: malý stres, moodlet a soukromá myšlenka")
		var th_ok := true
		for th in a.mental.thoughts.slice(lines_before):
			if String(th["text"]).find("(a)") >= 0 or String(th["text"]).find("{") >= 0:
				th_ok = false
		check(th_ok, "myšlenky v rodě postavy, bez šablonových značek")
	check(a.mood.has_moodlet("dokazal_to_rict"), "těžká věta, která vyšla: dobrý pocit (expozice)")
	# Determinismus: stejný stav RNG + stejný stav = stejná posloupnost.
	a.strain_log = CS.StrainLog.new()
	a.rng.state = seq_rng_state
	var seq2: Array = []
	for attempt in 4:
		_reset_idle(a)
		_make_tense(a, 92.0)
		var ch2: bool = a._maybe_choke({"action": break_up, "target": b})
		seq2.append(ch2)
		if ch2:
			a._finish(true)
		else:
			break
	check(seq2 == seq, "determinismus: stejná posloupnost zaseknutí", "%s vs %s" % [str(seq), str(seq2)])
	# Mastery roste jen při stupni 2+.
	_reset_idle(a)
	_make_tense(a, 92.0)
	a.strain_log = CS.StrainLog.new()
	a.strain_log.note_fail(CS.log_key(CS.KIND_ASSERT, a.memory_key(b)), clock.total_minutes)
	a.strain_log.note_fail(CS.log_key(CS.KIND_ASSERT, a.memory_key(b)), clock.total_minutes)
	var m0: float = a.mental.mastery
	check(not a._maybe_choke({"action": break_up, "target": b}) and a.mental.mastery > m0, "po dvou zaseknutích vždy projde a přidá zvládnutí")
	var m1: float = a.mental.mastery
	for i in 10:
		_reset_idle(a)
		_make_tense(a, 92.0)
		clock.total_minutes += 1.0
		if a._maybe_choke({"action": break_up, "target": b}):
			a._finish(true)
	check(is_equal_approx(a.mental.mastery, m1), "spam téže těžké věty v okně zvládnutí nefarmí", "%.4f → %.4f" % [m1, a.mental.mastery])
	# Výjimky v herním světě.
	var exempt_ok := true
	for id in ["intimacy_withdraw", "break_up", "seek_help", "comfort_panic", "breathe"]:
		var act := ActionLibrary.get_action(id)
		for i in 50:
			_reset_idle(a)
			var stx: int = a.rng.state
			if a._maybe_choke({"action": act, "target": b if act.get("object", "") == "sim" else null}) or a.rng.state != stx:
				exempt_ok = false
	var answer := break_up.duplicate(true)
	answer["consent_by"] = "p2"
	for i in 30:
		_reset_idle(a)
		if a._maybe_choke({"action": answer, "target": b}):
			exempt_ok = false
	check(exempt_ok, "odvolat souhlas, rozchod, pomoc, uklidnění, dech a odpovědi na návrhy se ani při max. úzkosti nezaseknou (a nečerpají RNG)")
	# Zátěž vázaná na osobu: trauma (b) a zrada (c).
	_reset_idle(a)
	a.mental.arousal = 5.0
	a.mental.threat = 0.0
	a.mental.stress = 95.0
	a.trauma_acquire("vyrazene_dvere", 0.9, b)
	a.trauma_acquire("vyrazene_dvere", 0.9, b)
	a.mental.stress = 10.0
	var pb: float = a.strain_person(b)
	check(pb > 0.0 and a.strain_person(world) == 0.0 and a.strain_person(null) == 0.0 and a.strain_person(a) == 0.0,
		"stopa po vyražených dveřích spojená s Bobem zatěžuje jen jeho", "%.2f" % pb)
	a.psy.betrayal.open(a.memory_key(c), String(c.sim_name), "", "", 0.9, float(clock.total_minutes), 0.3)
	var pc: float = a.strain_person(c)
	check(pc > 0.3, "rána ze zrady zatěžuje řeč se zrádcem", "%.2f" % pc)
	var hud1: Dictionary = a.strain_hud()
	var who: Dictionary = hud1["who"]
	var b_differs := false
	for kind in CS.KINDS:
		if CS.tier(a.strain_for(kind, b)) != int(hud1["k"][kind]):
			b_differs = true
	check(who.has(String(b.name)) == b_differs and who.has(String(c.name)) and int(who[String(c.name)][CS.KIND_ASSERT]) > int(hud1["k"][CS.KIND_ASSERT]),
		"HUD: řádek osoby jen tam, kde se stupeň liší (zrádce ano; slabá čerstvá stopa beze změny stupně ne)", str(hud1))
	var imp: Dictionary = a.psy.trauma.find("vyrazene_dvere")
	imp["sens"] = 0.95
	imp["avoid"] = 0.9
	var hud2: Dictionary = a.strain_hud()
	check((hud2["who"] as Dictionary).has(String(b.name)) and int(hud2["who"][String(b.name)][CS.KIND_ASSERT]) >= 2,
		"silná, zažitá stopa spojená s Bobem: věty k němu jsou těžké i v klidu", str(hud2))
	# Soukromí: jen celá čísla 0–3 a jména uzlů.
	var d: Dictionary = a._build_detail()
	var priv_ok: bool = d.has("strain")
	var js := JSON.stringify(d.get("strain", {}))
	for kk in (d.get("strain", {}) as Dictionary):
		pass
	var re := RegEx.new()
	re.compile("\\d+\\.\\d")
	priv_ok = priv_ok and re.search(js) == null and js.find("vyrazene") < 0 and js.find("u:") < 0 and js.length() < 600
	check(priv_ok, "soukromý detail: jen stupně 0–3 (žádná desetinná čísla, žádné id zkušeností ani uid)", js)
	# Příprava přes skutečné _finish dechového cvičení.
	_reset_idle(a)
	_make_tense(a, 70.0)
	var before_s: float = a.strain_for(CS.KIND_ASSERT, c)
	a.current_action = ActionLibrary.get_action("breathe").duplicate(true)
	a.state = a.State.ACTING
	a.action_elapsed = float(a.current_action.get("duration", 10.0))
	a.target = null
	a._finish(false)
	_make_tense(a, 70.0)
	var after_s: float = a.strain_for(CS.KIND_ASSERT, c)
	check(a.strain_log.is_steady(clock.total_minutes) and after_s < before_s - 0.05, "dech (skutečné _finish) na chvíli uleví těžkým větám", "%.2f → %.2f" % [before_s, after_s])
	# Příkaz přes command(): projde frontou a buď začne, nebo se zasekne – nikdy se nezahodí bez stopy.
	_reset_idle(a)
	_reset_idle(b)
	a.strain_log = CS.StrainLog.new()
	_make_tense(a, 92.0)
	var acc: bool = a.command(chat, b)
	var cid := String(a.current_action.get("id", ""))
	check(acc and (cid == "chat" or (cid == "hesitate")), "command(): povídání začne, nebo postava váhá/zasekne se", cid)
	# Režimy obsahu.
	var gs := _gs()
	if gs != null:
		_reset_idle(a)
		gs.set_value("mental_health", "muted", false)
		a.sim_tick(0.1)
		_make_tense(a, 92.0)
		var muted_chokes := 0
		for i in 40:
			_reset_idle(a)
			a.strain_log = CS.StrainLog.new()
			if a._maybe_choke({"action": break_up, "target": c}):
				muted_chokes += 1
		check(muted_chokes == 0 and a.strain_hud().has("k"), "ztlumeno: jen slovní označení, žádné zaseknutí")
		gs.set_value("mental_health", "off", false)
		a.sim_tick(0.1)
		_make_tense(a, 92.0)
		var off_chokes := 0
		for i in 40:
			_reset_idle(a)
			if a._maybe_choke({"action": break_up, "target": c}):
				off_chokes += 1
		check(off_chokes == 0 and a.strain_hud().is_empty() and not a._build_detail().has("strain") and a.strain_for(CS.KIND_ASSERT, c) == 0.0,
			"vypnuto: nic se neoznačuje ani nezasekává, detail bez stupňů")
		gs.set_value("mental_health", "full", false)
		a.sim_tick(0.1)
	# Výkon.
	_make_tense(a, 80.0)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		a.strain_hud()
	var per_hud := float(Time.get_ticks_usec() - t0) / 200.0 / 1000.0
	t0 = Time.get_ticks_usec()
	for i in 500:
		_reset_idle(a)
		a.strain_log = CS.StrainLog.new()
		if a._maybe_choke({"action": chat, "target": b}):
			a._finish(true)
	var per_choke := float(Time.get_ticks_usec() - t0) / 500.0 / 1000.0
	check(per_hud < 1.0 and per_choke < 1.0, "výkon: strain_hud %.3f ms, rozhodnutí o zaseknutí %.3f ms" % [per_hud, per_choke])
	# Den simulace se zaseknutími: bez NaN.
	var nan_free := true
	for i in 144:
		clock.total_minutes += 10.0
		for s in world.sims:
			s.sim_tick(10.0)
			for k in s.needs.values:
				if is_nan(float(s.needs.values[k])):
					nan_free = false
			if is_nan(float(s.mental.mastery)) or is_nan(float(s.mental.stress)):
				nan_free = false
	check(nan_free, "24 h simulace bez NaN")
	world.queue_free()
	await get_tree().process_frame
