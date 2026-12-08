extends "res://tests/test_base.gd"
## C5-fin (30. 11. 2026): oblečení ve hře podle situace.
## OutfitSituation (scripts/sim/outfit_situation.gd): silné situace (spánek v posteli, cvičení, směna), návrat
## do výchozí sady přes den, noc beze změn, ruční převlečení a jeho konec, změna výchozí sady editorem, ranní
## „nedokáže se převléknout z pyžama“ (deprese; vypnuto s tématy duševního zdraví), snímek v1 strict + JSON +
## fuzz. SimVisual.set_outfit (pohled, snapshot se nemutuje, živá úprava vzhledu přepis zachová, rozpočet času).
## Herní svět offline (skutečné _begin_acting / command → sim_tick → _finish, HUD řádek, save/load na disk,
## AI dress_* nevolí). Skutečné ENet: dedikovaný server + klient – replikace net_outfit loutce, příkaz dress_*
## přes RPC, cizí postavu převléknout nejde, podvržená kategorie na klientu se ignoruje, pozdní připojení.
## Spuštění: godot_run scene=res://tests/test_outfit_situation.tscn

const Main := preload("res://main.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const Outfit := preload("res://scripts/sim/outfit_situation.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const SimVisual := preload("res://scripts/sim/sim_visual.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const ClothingWardrobe := preload("res://scripts/assets/clothing_wardrobe.gd")
const UtilityPlanner := preload("res://scripts/sim/utility_planner.gd")

var clock: Node
var settings: Node
var port := 0
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 300.0
	randomize()
	port = 28400 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 3.0 * 1440.0 + 10.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	ClothingWardrobe.async_load = false
	save_dir = "user://test-outfit-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_rules()
	_test_manual_and_base()
	_test_stuck()
	_test_snapshot()
	_test_perf()
	await _test_visual()
	await _test_world()
	await _test_multiplayer()
	clock.running = false
	settings.reset()
	finish("test_outfit_situation")


func _a(id: String) -> Dictionary:
	return ActionLibrary.get_action(id)


func _start(o, id: String, hour: int, day := 3, chance := 0.0, roll := 0.5) -> Dictionary:
	return o.on_action_start(_a(id), hour, day, chance, roll)


# ---------------------------------------------------------------- pravidla

func _test_rules() -> void:
	section("OutfitSituation: silné situace a návrat přes den")
	check(Outfit.need_for(_a("sleep")) == "spani" and Outfit.need_for(_a("workout")) == "sport"
		and Outfit.need_for(_a("work_shift")) == "pracovni" and Outfit.need_for(_a("work_slack")) == "pracovni",
		"spánek v posteli → na spaní, cvičení → sport, směna → pracovní")
	check(Outfit.need_for(_a("sleep_sofa")) == "" and Outfit.need_for(_a("nap")) == "" and Outfit.need_for(_a("call_in_sick")) == ""
		and Outfit.need_for(_a("hustle_shoplift")) == "" and Outfit.need_for({}) == "",
		"gauč, zdřímnutí, telefon do práce ani kšeft nic nevyžadují (do krádeže se v obleku nechodí)")
	check(Outfit.keeps(_a("shower")) and Outfit.keeps(_a("nap")) and Outfit.keeps(_a("dress_sport")) and not Outfit.keeps(_a("snack")),
		"sprcha, dřímání a převlékání oblečení nemění")
	var o = Outfit.new()
	o.ensure("bezne")
	check(o.active == "bezne" and o.base == "bezne", "výchozí sada z editoru")
	var r := _start(o, "sleep", 23)
	check(bool(r["changed"]) and o.active == "spani" and String(r["from"]) == "bezne", "jde spát → pyžamo")
	r = _start(o, "snack", 2)
	check(not bool(r["changed"]) and o.active == "spani", "noční svačina v pyžamu (v noci se nepřevléká)")
	r = _start(o, "snack", 7)
	check(bool(r["changed"]) and o.active == "bezne", "ráno zpět do běžného")
	r = _start(o, "workout", 18)
	check(o.active == "sport", "cvičení → sport")
	r = _start(o, "shower", 19)
	check(not bool(r["changed"]) and o.active == "sport", "sprcha po cvičení nic nemění")
	r = _start(o, "cook", 19)
	check(o.active == "bezne", "pak zase běžné")
	r = _start(o, "work_shift", 7)
	check(o.active == "pracovni", "odchod na směnu → pracovní")
	r = _start(o, "watch_tv", 16)
	check(o.active == "bezne", "po návratu z práce zpět do běžného")
	r = _start(o, "workout", 23)
	r = _start(o, "snack", 23)
	check(o.active == "sport", "po večerním cvičení se v noci už nepřevléká")
	var o2 = Outfit.new()
	o2.ensure("kostym")
	check(o2.base == "bezne" and o2.active == "bezne", "neznámá výchozí sada → běžné")
	var o3 = Outfit.new()
	o3.ensure("spani")
	_start(o3, "snack", 10)
	check(o3.active == "spani" and o3.stuck_day == -1, "kdo má jako výchozí pyžamo, v něm zůstává (není to symptom)")
	_start(o3, "workout", 10)
	_start(o3, "snack", 11)
	check(o3.active == "spani", "…a po cvičení se do něj vrací")


func _test_manual_and_base() -> void:
	section("Ruční převlečení a výchozí sada z editoru")
	var o = Outfit.new()
	o.ensure("bezne")
	check(not o.set_manual("kostym") and not o.set_manual("") and o.active == "bezne", "neplatná kategorie se odmítne")
	check(o.set_manual("spolecenske") and o.active == "spolecenske" and o.manual == "spolecenske", "hráč se hodí do gala")
	_start(o, "snack", 12)
	_start(o, "shower", 13)
	_start(o, "watch_tv", 14)
	check(o.active == "spolecenske" and o.manual == "spolecenske", "ruční volba drží přes běžné činnosti")
	_start(o, "sleep", 23)
	check(o.active == "spani" and o.manual == "", "jít spát ruční volbu ukončí")
	o.set_manual("sport")
	_start(o, "workout", 10)
	check(o.active == "sport" and o.manual == "", "cvičení ve sportovním – ruční volba nahrazena situací")
	o.set_manual("spani")
	check(o.clear_manual(12) and o.active == "bezne" and o.manual == "", "„podle situace“ přes den → výchozí sada")
	o.set_manual("spolecenske")
	check(not o.clear_manual(2) and o.active == "spolecenske" and o.manual == "", "v noci zrušení ruční volby nepřevlékne")
	var b = Outfit.new()
	b.ensure("bezne")
	check(b.set_base("pracovni") and b.active == "pracovni" and b.base == "pracovni", "editor změnil výchozí sadu → postava v ní")
	check(not b.set_base("pracovni") and not b.set_base("kostym"), "beze změny / neplatná sada nic nedělá")
	b.set_manual("sport")
	check(not b.set_base("spolecenske") and b.active == "sport" and b.base == "spolecenske", "ruční volba se změnou výchozí sady nepřepíše")
	var line: String = b.private_line(3)
	check(line.find("Sport") >= 0 and line.find("ručně") >= 0 and not _has_digit(line), "soukromý řádek bez čísel", line)


func _test_stuck() -> void:
	section("Deprese: ráno se nedokáže převléknout z pyžama")
	var o = Outfit.new()
	o.ensure("bezne")
	_start(o, "sleep", 23, 3)
	var r := _start(o, "snack", 8, 4, 0.6, 0.2)
	check(bool(r["stuck"]) and o.active == "spani" and o.stuck_day == 4 and o.is_stuck(4), "zůstal(a) v pyžamu (hod 0,2 < 0,6)")
	r = _start(o, "watch_tv", 11, 4, 0.6, 0.99)
	check(not bool(r["stuck"]) and o.active == "spani", "ten den už se o to znovu nepokouší (jedno rozhodnutí za den)")
	var line: String = o.private_line(4)
	check(line.find("pyžama") >= 0 and not _has_digit(line), "soukromý řádek: nedokáže se převléknout", line)
	r = _start(o, "work_shift", 12, 4, 0.6, 0.0)
	check(o.active == "pracovni" and not bool(r["stuck"]), "do práce se obléct musí (silná situace symptom přebije)")
	_start(o, "sleep", 23, 4)
	r = _start(o, "snack", 8, 5, 0.6, 0.7)
	check(o.active == "bezne" and not bool(r["stuck"]), "další den s hodem 0,7 > 0,6 se obléká normálně")
	_start(o, "sleep", 23, 5)
	r = _start(o, "snack", 8, 6, 9.0, Outfit.STUCK_MAX + 0.001)
	check(o.active == "bezne", "šance je shora omezená (%.2f) – i v nejhlubší depresi se to někdy podaří" % Outfit.STUCK_MAX)
	_start(o, "sleep", 23, 6)
	r = _start(o, "snack", 8, 7, 0.0, 0.0)
	check(o.active == "bezne" and not bool(r["stuck"]), "bez deprese (šance 0) nikdy")
	_start(o, "sleep", 23, 6)
	_start(o, "snack", 8, 7, 0.9, 0.1)
	check(o.is_stuck(7), "(znovu v pyžamu)")
	r = _start(o, "watch_tv", 10, 7, 0.0, 0.0)
	check(o.active == "bezne" and o.stuck_day == -1, "když se během dne vypnou témata duševního zdraví (šance 0), stav se zruší a postava se oblékne")
	_start(o, "sleep", 23, 7)
	_start(o, "snack", 8, 8, 0.9, 0.1)
	check(o.is_stuck(8) and o.set_manual("bezne") and o.active == "bezne" and o.stuck_day == -1, "hráčův příkaz se převléknout vždy uspěje")


func _test_snapshot() -> void:
	section("Snímek v1: strict, JSON, fuzz")
	var o = Outfit.new()
	o.ensure("bezne")
	o.set_manual("spolecenske")
	o.stuck_day = 12
	var d: Dictionary = o.to_dict()
	check(Outfit.validate_snapshot(d), "platný snímek")
	var o2 = Outfit.new()
	check(o2.from_dict(d) and o2.to_dict() == d, "obnova beze ztráty")
	var o3 = Outfit.new()
	check(o3.from_dict(JSON.parse_string(JSON.stringify(d))) and o3.to_dict() == d, "přes JSON (čísla jako float)")
	var bad: Array = []
	for k in d:
		var m: Dictionary = d.duplicate()
		m.erase(k)
		bad.append(m)
	var extra: Dictionary = d.duplicate()
	extra["evil"] = 1
	bad.append(extra)
	for kv in [["v", 2], ["v", "1"], ["base", "kostym"], ["active", ""], ["active", 3], ["manual", "kostym"], ["manual_need", 5],
			["stuck_day", 1.5], ["stuck_day", -7], ["changes", -1], ["changes", "x"], ["changes", NAN], ["changes", 1e12], ["base", null]]:
		var m2: Dictionary = d.duplicate()
		m2[kv[0]] = kv[1]
		bad.append(m2)
	bad.append_array([null, [], "x", 4, {}])
	var rejected := 0
	for b in bad:
		var t = Outfit.new()
		t.ensure("pracovni")
		if not Outfit.validate_snapshot(b) and not t.from_dict(b) and t.active == "pracovni" and t.manual == "":
			rejected += 1
	check(rejected == bad.size(), "%d vadných variant odmítnuto, stav beze změny" % bad.size(), "%d/%d" % [rejected, bad.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var pool: Array = ["bezne", "sport", "", "kostym", 1, -1, 2.5, NAN, null, [], {}, "a\u202eb", true, 1e20]
	var crash_free := true
	var accepted_valid := true
	for i in 300:
		var f := {}
		for k in ["v", "base", "active", "manual", "manual_need", "stuck_day", "changes", "zz"]:
			if rng.randf() < 0.85:
				f[k] = pool[rng.randi() % pool.size()]
		var t2 = Outfit.new()
		t2.ensure("bezne")
		var ok: bool = t2.from_dict(f)
		if ok and not (Outfit.valid(t2.active) and Outfit.valid(t2.base)):
			accepted_valid = false
		if typeof(t2.active) != TYPE_STRING:
			crash_free = false
	check(crash_free and accepted_valid, "fuzz 300: žádný pád, přijatý stav vždy platný")


func _test_perf() -> void:
	section("Výkon rozhodování")
	var o = Outfit.new()
	o.ensure("bezne")
	var ids := ["sleep", "snack", "workout", "shower", "cook", "work_shift", "watch_tv", "nap"]
	var acts: Array = []
	for id in ids:
		acts.append(_a(id))
	var t0 := Time.get_ticks_usec()
	for i in 20000:
		o.on_action_start(acts[i % acts.size()], (i * 7) % 24, i / 50, 0.3, float(i % 97) / 97.0)
	var us := float(Time.get_ticks_usec() - t0) / 20000.0
	check(us < 20.0, "jedno rozhodnutí %.2f µs (< 20 µs)" % us)


func _has_digit(s: String) -> bool:
	for c in s:
		if c >= "0" and c <= "9":
			return true
	return false


# ---------------------------------------------------------------- vizuál

func _test_visual() -> void:
	section("SimVisual.set_outfit: pohled, snapshot se nemění")
	var world := _offline_world("OutfitVisualWorld")
	await get_tree().process_frame
	var look: Dictionary = (world.sims[0] as Node).look.duplicate(true) if not world.sims.is_empty() else {}
	world.free()
	check(not look.is_empty() and typeof(look.get("clothing")) == TYPE_DICTIONARY, "veřejný snapshot postavy s oblečením")
	if look.is_empty():
		return
	var before: Dictionary = look.duplicate(true)
	var same: Dictionary = SimVisual.with_outfit(look, "kostym")
	var cp: Dictionary = SimVisual.with_outfit(look, "sport")
	check(same == look and String(cp["clothing"]["active"]) == "sport" and look == before, "with_outfit: neplatná sada beze změny, originál nemutuje")
	var v = SimVisual.new()
	v.configure(Color.GRAY, false)
	v.apply_look(look)
	add_child(v)
	await get_tree().process_frame
	var base_cat := Outfit.base_from_look(look)
	check(v.current_outfit() == base_cat, "výchozí sada z editoru (%s)" % base_cat)
	# Zahřát šatník (první sestavení druhu oděvu trvá v testu synchronně) – pak měřit.
	for cat in Schema.OUTFIT_CATEGORIES:
		v.set_outfit(cat)
	v.set_outfit("")
	var worst := 0.0
	var ok_all := true
	for cat in ["spani", "sport", "pracovni", "spolecenske", "bezne"]:
		var t0 := Time.get_ticks_usec()
		var changed: bool = v.set_outfit(cat)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		worst = maxf(worst, ms)
		var want: Dictionary = look["clothing"][cat]
		if not changed or v.current_outfit() != cat or String(v.look_params["outfit_top"]) != String(want["top"]) \
				or String(v.look_params["outfit_shoes"]) != String(want["shoes"]):
			ok_all = false
	check(ok_all, "každá z pěti sad se zobrazí s vlastními díly (vršek, boty)")
	check(look == before, "snapshot postavy zůstal nedotčený")
	check(worst < 120.0, "převlečení nejvýš %.1f ms (zahřátý šatník; rozpočet 120 ms – děje se pár krát denně)" % worst)
	check(not v.set_outfit("bezne") and not v.set_outfit("kostym") and v.current_outfit() == "bezne", "stejná / neplatná sada nic nedělá")
	v.set_outfit("spani")
	var shoes_ok := true
	for foot in v._foot_detail_nodes:
		if not (foot as Node3D).visible:
			shoes_ok = false
	check(String(v.look_params["outfit_shoes"]) == String(look["clothing"]["spani"]["shoes"]) and (String(look["clothing"]["spani"]["shoes"]) != "bosy" or shoes_ok),
		"pyžamo: boty podle sady (bosá chodidla viditelná)")
	# Živá úprava vzhledu (nový snapshot) přepis zachová.
	var edited: Dictionary = look.duplicate(true)
	edited["clothing"]["spani"]["top_color"] = "#aa3344"
	v.apply_look(edited)
	var tc: Color = v.look_params["top"]
	var want_c := Color.html("#aa3344")
	check(v.current_outfit() == "spani" and absf(tc.r - want_c.r) < 0.002 and absf(tc.g - want_c.g) < 0.002 and absf(tc.b - want_c.b) < 0.002,
		"živá úprava vzhledu: zůstává v pyžamu a vidí novou barvu", "%s / %s" % [v.current_outfit(), str(tc)])
	v.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	add_child(w)
	return w


func _at(day: int, hour: int) -> void:
	clock.total_minutes = float(day) * 1440.0 + float(hour) * 60.0 + 5.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()


func _act(s: Node3D, id: String) -> void:
	s.current_action = ActionLibrary.get_action(id).duplicate(true)
	s.target = null
	s.by_player = false
	s._begin_acting()


func _stop(s: Node3D) -> void:
	s.current_action = {}
	s.target = null
	s.state = 0


func _calm(s: Node3D) -> void:
	for k in s.needs.values:
		s.needs.values[k] = 95.0


## Zadá příkaz jako hráč a tiká postavou, dokud akce neskončí. Vrací, zda akce proběhla.
func _command(s: Node3D, id: String) -> bool:
	_stop(s)
	_calm(s)
	if not s.command(ActionLibrary.get_action(id), null):
		return false
	var seen := false
	for i in 40:
		if String(s.current_action.get("id", "")) == id:
			seen = true
		elif seen:
			return true
		s.sim_tick(1.0)
	return seen and String(s.current_action.get("id", "")) != id


func _test_world() -> void:
	section("Herní svět offline: situace, příkaz, HUD, save")
	var world := _offline_world("OutfitWorld")
	await get_tree().process_frame
	check(world.sims.size() >= 2, "domácnost s postavami")
	if world.sims.size() < 2:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var base_cat := Outfit.base_from_look(a.look)
	check(a.outfit.active == base_cat and a.net_outfit == base_cat and a.visual.outfit_override == base_cat, "nová postava ve výchozí sadě (data, síť, vizuál)")
	var day: int = clock.get_day() + 1
	_at(day, 23)
	_act(a, "sleep")
	check(a.outfit.active == "spani" and a.net_outfit == "spani" and a.visual.outfit_override == "spani", "jde spát → pyžamo (skutečné _begin_acting)")
	_stop(a)
	_at(day + 1, 7)
	a.mental.dep.vigour = 1.0
	a.mental.dep.burden = 0.05
	_act(a, "snack")
	check(a.outfit.active == base_cat and a.net_outfit == base_cat, "ráno se obléká")
	_stop(a)
	_act(a, "workout")
	check(a.net_outfit == "sport", "cvičení na pásu ve sportovním")
	_stop(a)
	_act(a, "shower")
	check(a.net_outfit == "sport", "sprcha nic nemění (vizuál ji maskuje zvlášť)")
	_stop(a)
	# Hráčův příkaz přes skutečnou frontu → sim_tick → _finish.
	_at(day + 1, 12)
	check(_command(a, "dress_spolecenske") and a.outfit.manual == "spolecenske" and a.net_outfit == "spolecenske",
		"příkaz „Hodí se do gala“ proběhne a drží", str(a.outfit.to_dict()))
	var detail: Dictionary = a._build_detail()
	check(String(detail.get("outfit", "")).find("Společenské") >= 0, "soukromý řádek HUD vlastníka", str(detail.get("outfit", "")))
	_stop(a)
	_act(a, "watch_tv")
	check(a.net_outfit == "spolecenske", "v gala i u televize")
	_stop(a)
	check(_command(a, "dress_auto") and a.outfit.manual == "" and a.net_outfit == base_cat, "„Bude se oblékat podle situace“ → výchozí sada")
	# AI dress_* nevolí (jen hráč).
	var ai_ok := true
	for id in Outfit.MANUAL_ACTIONS.keys() + [Outfit.AUTO_ACTION]:
		var act: Dictionary = ActionLibrary.get_action(id)
		if act.is_empty() or not bool(act.get("player_only", false)) or String(act.get("object", "x")) != "":
			ai_ok = false
	check(ai_ok, "převlékání je jen příkaz hráče bez cíle (AI se převléká samo podle situace)")
	# Deprese: najít den, kdy hod padne pod šanci.
	a.mental.dep.vigour = 0.15
	a.mental.dep.burden = 0.85
	var chance: float = a.outfit_stuck_chance()
	check(chance > 0.5 and chance <= Outfit.STUCK_MAX, "hluboká deprese: šance zůstat v pyžamu %.2f" % chance)
	settings.set_value("mental_health", "off", false)
	check(a.outfit_stuck_chance() == 0.0, "s vypnutými tématy duševního zdraví nikdy")
	settings.set_value("mental_health", "full", false)
	_at(day, 8)
	var day_off: int = clock.get_day() - day  # GameClock.get_day() může číslovat jinak než _at()
	var below := 0
	var stuck_day := -1
	for d in range(day + 2, day + 1002):
		if a._outfit_roll(d) < 0.5:
			below += 1
			if stuck_day < 0 and a._outfit_roll(d + day_off) < chance:
				stuck_day = d
	check(below > 440 and below < 560, "deterministický ranní hod je rovnoměrný (%d/1000 pod 0,5)" % below)
	check(stuck_day > 0, "našel se den, kdy hod padne pod šanci")
	if stuck_day < 0:
		stuck_day = day + 2
	_at(stuck_day - 1, 23)
	_act(a, "sleep")
	_stop(a)
	_at(stuck_day, 8)
	_act(a, "snack")
	var has_ml := false
	for m in a.mood.all_moodlets():
		if String(m.get("id", "")) == "v_pyzamu":
			has_ml = true
	check(a.net_outfit == "spani" and a.outfit.is_stuck(stuck_day + day_off) and has_ml, "ráno zůstal(a) v pyžamu (vidí to i ostatní), malý moodlet", "%s %s %s %s" % [a.net_outfit, str(a.outfit.to_dict()), str(has_ml), str(a.mood.moodlets.map(func(m): return m["id"]))])
	check(String(a._build_detail().get("outfit", "")).find("pyžama") >= 0, "soukromý řádek: nedokáže se převléknout")
	_stop(a)
	check(_command(a, "dress_bezne") and a.net_outfit == "bezne", "hráč postavu převlékne – příkaz se neodmítá")
	var won := false
	for m in a.mood.all_moodlets():
		if String(m.get("id", "")) == "prevleceni":
			won = true
	check(won, "převléknout se v takový den je malé vítězství (moodlet)")
	a.mental.dep.vigour = 1.0
	a.mental.dep.burden = 0.05
	# Výchozí sada z editoru (živá úprava vzhledu).
	_stop(a)
	a.outfit.manual = ""
	a.outfit.active = a.outfit.base
	var lk: Dictionary = a.look.duplicate(true)
	lk["clothing"]["active"] = "pracovni"
	a.look = lk
	a.outfit_look_changed()
	check(a.outfit.base == "pracovni" and a.net_outfit == "pracovni", "editor změnil výchozí sadu → postava v ní")
	# Save / load na disk.
	_at(stuck_day + 1, 23)
	_act(a, "sleep")
	var key := String(a.name)
	var saved: Dictionary = world.save_game("manual")
	check(bool(saved.get("ok", false)), "uloženo", str(saved))
	a.outfit.active = "sport"
	a.net_outfit = "sport"
	var loaded: Dictionary = world.load_game("manual")
	var a2: Node3D = world.find_sim(key)
	check(bool(loaded.get("ok", false)) and a2 != null and a2.outfit.active == "spani" and a2.net_outfit == "spani"
		and a2.visual.outfit_override == "spani" and a2.outfit.base == "pracovni", "po načtení z disku v pyžamu, výchozí sada zachovaná",
		str(a2.outfit.to_dict()) if a2 != null else "")
	check(a2 != null and not a2.restore_outfit({"v": 9}) and a2.outfit.active == Outfit.base_from_look(a2.look), "vadný uložený stav → výchozí sada")
	world.free()
	await get_tree().process_frame


# ---------------------------------------------------------------- ENet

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


func _test_multiplayer() -> void:
	section("ENet: replikace aktivního oblečení, příkazy, pozdní připojení")
	Main.household_override = []
	var server := _branch("OutfitServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(server.net.mode == NetSession.Mode.DEDICATED, "dedikovaný server běží")
	var ca := _client("OutfitClientA", "Ada")
	check(await wait_until(func(): return ca.net.my_sim != "", 6.0), "klient přivítán s postavou")
	var sa: Node = server._real_sim(ca.net.my_sim)
	var other: Node = null
	for s in server.sims:
		if is_instance_valid(s) and s != sa and s.has_method("command"):
			other = s
			break
	check(sa != null and other != null, "postava hráče a AI postava na serveru")
	if sa == null or other == null:
		await _cleanup([ca, server])
		return
	var pa: Node = ca.find_sim(String(sa.name))
	var po: Node = ca.find_sim(String(other.name))
	check(pa != null and po != null and pa.has_method("apply_private") and pa.net_outfit == sa.net_outfit,
		"loutky na klientu, výchozí sada přišla při spawnu (%s)" % (pa.net_outfit if pa != null else "?"))
	# AI postava jde spát na serveru → klient to vidí.
	_at(clock.get_day() + 1, 23)
	_act(other, "sleep")
	check(await wait_until(func(): return po.net_outfit == "spani", 4.0) and po.visual.outfit_override == "spani",
		"AI postava v pyžamu i na klientu (replikace net_outfit)")
	# Hráč se převlékne přes RPC.
	_at(clock.get_day(), 14)
	_stop(sa)
	_calm(sa)
	ca.net.request_command(ca.net.my_sim, "dress_sport", "")
	var queued := await wait_until(func(): return _has_cmd(sa, "dress_sport"), 4.0)
	check(queued, "příkaz dress_sport došel na server přes ENet")
	for i in 30:
		if sa.outfit.manual == "sport":
			break
		sa.sim_tick(1.0)
	check(sa.outfit.manual == "sport" and await wait_until(func(): return pa.net_outfit == "sport", 4.0), "převlečeno na serveru, klient vidí sport")
	# Cizí postavu převléknout nejde.
	var peer := int(server.net.owner_peer_of(String(sa.name)))
	var err: String = server.net.handle_command(peer, String(other.name), "dress_spolecenske", "")
	check(err != "" and other.outfit.manual == "", "cizí postavu klient nepřevlékne", err)
	check(server.net.handle_command(peer, String(sa.name), "dress_sport", 3) != "", "dress_* s cílem se odmítne")
	# Podvržená kategorie na klientu (setter ji zahodí).
	pa.net_outfit = "kostym"
	pa.net_outfit = ""
	check(pa.net_outfit == "sport" and pa.visual.outfit_override == "sport", "neplatná kategorie na klientu se ignoruje")
	# Veřejné je jen jméno kategorie; soukromý řádek (ruční volba) jen vlastníkovi.
	sa._detail_dirty = true
	sa._update_net(1.0)
	check(String(sa.net_detail.get("outfit", "")).find("ručně") >= 0 and not other.net_detail.has("outfit") or String(other.net_detail.get("outfit", "")) == "",
		"řádek o ruční volbě je v soukromém detailu vlastníka")
	# Pozdní připojení dostane aktuální stav.
	var cb := _client("OutfitClientB", "Bea")
	check(await wait_until(func(): return cb.net.my_sim != "", 6.0), "druhý klient přivítán")
	var pb: Node = null
	if await wait_until(func(): return cb.find_sim(String(sa.name)) != null and cb.find_sim(String(other.name)) != null, 4.0):
		pb = cb.find_sim(String(sa.name))
	var pbo: Node = cb.find_sim(String(other.name)) if pb != null else null
	check(pb != null and await wait_until(func(): return pb.net_outfit == "sport" and pbo.net_outfit == "spani", 4.0),
		"pozdní klient vidí sport i pyžamo hned po spawnu")
	await _cleanup([cb, ca, server])


func _has_cmd(s: Node, id: String) -> bool:
	if String(s.current_action.get("id", "")) == id:
		return true
	for c in s.player_queue:
		if String(c["action"].get("id", "")) == id:
			return true
	return false


func _cleanup(worlds: Array) -> void:
	for w in worlds:
		if is_instance_valid(w):
			if w.net != null and w.net.has_method("shutdown"):
				w.net.shutdown()
			w.get_parent().queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
