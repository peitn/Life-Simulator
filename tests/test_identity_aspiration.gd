extends "res://tests/test_base.gd"
## C7c (1. 12. 2026): identita v řeči + zpětná vazba filtru jmen + aspirace jako cíle AI.
##  - Grammar: zájmena v 1./3./4. pádě a přivlastňovací pro on/ona/ono/oni.
##  - IdentitySpeech: oslovení (přezdívka jen od blízkých), koncovky a zájmena podle rodu ADRESÁTA, jméno se
##    vkládá až nakonec (přezdívka „Mar(a){t:on}[b]“ nic nepřepíše), bez adresáta se značky odstraní;
##    ActionLibrary.random_line bez adresáta značky nikdy nevrátí a čerpá RNG stejně (determinismus).
##  - NameField: hlášky odpovídají validátoru, návrh opravy projde strict validací celé postavy.
##  - AspirationGoals: bez aspirací přesně 1,0; meze 0,8–1,4; pojistky (škodlivé nikdy > 1, pomoc nikdy < 1,
##    škodlivé nikdy nepřispívají k naplnění); měřitelná změna volby plánovače; ŽÁDNÁ vazba identita → chování;
##    denní naplnění a „drift“; snímek strict + JSON + fuzz; kariérní ctižádost v Career.ai_choice.
##  - Svět offline: víceslovné křestní jméno, oslovení přezdívkou podle vztahu, skutečné repliky bez zbytků
##    značek, naplnění aspirace přes _begin_acting → sim_tick → _finish, save/load z disku.
## Spuštění: godot_run scene=res://tests/test_identity_aspiration.tscn

const Main := preload("res://main.gd")
const Grammar := preload("res://scripts/core/grammar_cs.gd")
const IdentitySpeech := preload("res://scripts/character/identity_speech.gd")
const AspirationGoals := preload("res://scripts/sim/aspiration_goals.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const UtilityPlanner := preload("res://scripts/sim/utility_planner.gd")
const NameField := preload("res://scripts/ui/name_field.gd")
const CV := preload("res://scripts/character/character_validator.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const Career := preload("res://scripts/sim/career.gd")

var clock: Node
var settings: Node
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 240.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 3.0 * 1440.0 + 10.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	save_dir = "user://test-c7c-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_grammar()
	_test_speech()
	_test_lines()
	_test_name_field()
	_test_aspiration_rules()
	_test_aspiration_state()
	_test_career_drive()
	_test_perf()
	await _test_world()
	clock.running = false
	settings.reset()
	finish("test_identity_aspiration")


# ---------------------------------------------------------------- gramatika

func _test_grammar() -> void:
	section("Zájmena podle gramatického rodu")
	var exp := {"m": ["on", "ho", "mu", "jeho"], "f": ["ona", "ji", "jí", "její"],
		"n": ["ono", "ho", "mu", "jeho"], "pl": ["oni", "je", "jim", "jejich"]}
	var ok := true
	for g in exp:
		var got := [Grammar.pronoun(g), Grammar.pronoun_acc(g), Grammar.pronoun_dat(g), Grammar.pronoun_poss(g)]
		if got != exp[g]:
			ok = false
			print("    ", g, " ", got)
	check(ok, "on/ona/ono/oni ve 4 tvarech")
	check(Grammar.pronoun_acc(42) == "ho" and Grammar.pronoun_poss("xx") == "jeho", "neplatný rod → výchozí mužský (jako zbytek Grammar)")
	check(Grammar.preview("f", "Jana").size() == 3, "náhled v editoru beze změny (3 věty)")


# ---------------------------------------------------------------- IdentitySpeech

func _test_speech() -> void:
	section("IdentitySpeech: oslovení, rod adresáta, bezpečné vkládání jména")
	check(IdentitySpeech.address_name("Jana", "Janča", 50.0) == "Janča", "blízký vztah → přezdívka")
	check(IdentitySpeech.address_name("Jana", "Janča", 29.9) == "Jana", "vzdálenější vztah → křestní jméno")
	check(IdentitySpeech.address_name("Jana", "", 90.0) == "Jana", "bez přezdívky vždy jméno")
	check(IdentitySpeech.address_name("Jana", "Janča", -80.0) == "Jana", "nepřítel přezdívku nepoužije")
	var tpl := "Tohle sis neměl{t:a} dovolit, {t}. Viděl(a) jsem {t:ho} a dal(a) jsem {t:mu} {t:jeho} věci, {t:on} to ví."
	var want := {
		"m": "Tohle sis neměl dovolit, Alex. Viděla jsem ho a dala jsem mu jeho věci, on to ví.",
		"f": "Tohle sis neměla dovolit, Alex. Viděla jsem ji a dala jsem jí její věci, ona to ví.",
		"n": "Tohle sis nemělo dovolit, Alex. Viděla jsem ho a dala jsem mu jeho věci, ono to ví.",
		"pl": "Tohle sis neměli dovolit, Alex. Viděla jsem je a dala jsem jim jejich věci, oni to ví.",
	}
	var all_ok := true
	for g in want:
		var got := IdentitySpeech.resolve(tpl, "f", IdentitySpeech.addressee("Alex", g))
		if got != want[g]:
			all_ok = false
			print("    ", g, ": ", got)
	check(all_ok, "koncovky a zájmena podle rodu ADRESÁTA, (a) podle rodu MLUVČÍHO (4 × 4 tvary)")
	var evil := "Mar(a){t:on}{t}[b]x[/b]{g}"
	var got_evil := IdentitySpeech.resolve("{t}, neměl{t:a} jsi.", "m", IdentitySpeech.addressee(evil, "f"))
	check(got_evil == evil + ", neměla jsi.", "přezdívka se vkládá doslova – její „(a)“, „{t:on}“, „{t}“ ani „{g}“ se nevyhodnotí", got_evil)
	var r2 := IdentitySpeech.resolve("{t}, ty seš fakt k ničemu.", "m", {})
	check(r2 == "Ty seš fakt k ničemu.", "bez adresáta: oslovení na začátku pryč + velké písmeno", r2)
	var r3 := IdentitySpeech.resolve("Kurva, {t}, poslouchej mě aspoň jednou.", "m", {})
	check(r3 == "Kurva, poslouchej mě aspoň jednou.", "bez adresáta: oslovení uprostřed pryč", r3)
	var r4 := IdentitySpeech.resolve("Dobře, {t}. Zapomeňme na to.", "f", {})
	check(r4 == "Dobře. Zapomeňme na to.", "bez adresáta: oslovení na konci věty pryč", r4)
	var r5 := IdentitySpeech.resolve("{t}, děkuju.", "f", IdentitySpeech.addressee("", "f"))
	check(r5 == "Děkuju.", "prázdné jméno adresáta = jako bez adresáta", r5)
	var nm: Dictionary = IdentitySpeech.names_from_identity({"first_name": "Ja" + char(0x202E) + "na", "nickname": "Ž" + char(0x200B) + "ába"})
	check(nm["first"] == "Jana" and nm["nick"] == "Žába", "jména ze sítě se čistí (bidi, neviditelné znaky)", str(nm))
	check(IdentitySpeech.names_from_identity(42) == {"first": "", "nick": ""} and IdentitySpeech.names_from_identity({"first_name": 7})["first"] == "", "vadný typ → prázdné")


func _test_lines() -> void:
	section("ActionLibrary: repliky s adresátem")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var leaks := 0
	var addressed_kinds := 0
	for kind in ActionLibrary.LINES:
		for i in 40:
			if ActionLibrary.random_line(String(kind), rng).find("{t") >= 0:
				leaks += 1
		for l in ActionLibrary.LINES[kind]:
			if String(l).find("{t") >= 0:
				addressed_kinds += 1
				break
	check(leaks == 0, "bez adresáta se replika se značkou nikdy nevylosuje (%d druhů × 40)" % ActionLibrary.LINES.size())
	check(addressed_kinds >= 15, "oslovující repliky má %d druhů" % addressed_kinds)
	var unresolved := []
	for kind in ActionLibrary.LINES:
		for l in ActionLibrary.LINES[kind]:
			var s := String(l)
			if not IdentitySpeech.has_addressee_tokens(s):
				continue
			for g in Grammar.GRAMMARS:
				for sg in Grammar.GRAMMARS:
					var out := IdentitySpeech.resolve(s, sg, IdentitySpeech.addressee("Kim", g))
					var bare := IdentitySpeech.resolve(s, sg, {})
					if out.find("{") >= 0 or out.find("(a)") >= 0 or out.find("Kim") < 0 or bare.find("{") >= 0 or bare.find("Kim") >= 0:
						unresolved.append(s + " → " + out + " / " + bare)
	check(unresolved.is_empty(), "každá oslovující replika se vyplní pro 4 × 4 rody bez zbytků značek", str(unresolved.slice(0, 3)))
	var r1 := RandomNumberGenerator.new()
	var r2 := RandomNumberGenerator.new()
	r1.seed = 5
	r2.seed = 5
	ActionLibrary.random_line("argue", r1)
	ActionLibrary.random_line("argue", r2, true)
	check(r1.state == r2.state, "s adresátem i bez něj právě jeden hod RNG (determinismus)")
	var share := 0
	for i in 400:
		if ActionLibrary.random_line("argue", rng, true).find("{t") >= 0:
			share += 1
	check(share > 60 and share < 200, "s adresátem se oslovení objeví v části hádek (%d/400)" % share)


# ---------------------------------------------------------------- NameField

func _validate_with_name(first: String, nick: String) -> bool:
	var cd = CharacterData.create()
	cd.identity["first_name"] = first
	cd.identity["nickname"] = nick
	cd.personality["traits"] = ["optimista"]
	return bool(CV.validate(cd.to_dict(), {"mode": "strict", "mental_health": "full"}).get("ok", false))


func _test_name_field() -> void:
	section("NameField: živá zpětná vazba filtru jmen")
	var nf = NameField.new()
	nf.configure("FirstName", "Jméno", "name", 1, 24)
	check(nf.line.name == "FirstName" and nf.name == "FirstNameField", "LineEdit má jméno, podle kterého ho hledají panely a testy")
	var cases := ["Jana", "", "Ja" + char(0x202E) + "na", "Jana@", " Jana", "@@@", "Nguyễn", "Ngọc Ánh", "Jana" + char(0x200B), "J" + char(10) + "ana", "ab" + "c".repeat(30)]
	var consistent := true
	var fixes_ok := true
	var hidden_never_shown := true
	for t in cases:
		var emitted := []
		var cb := func(v): emitted.append(v)
		nf.line.text_changed.connect(cb)
		nf.line.text = t
		nf.refresh()
		var server_ok := _validate_with_name(t, "")
		if nf.is_valid() != server_ok:
			consistent = false
			print("    nesoulad: ", t.c_escape(), " field=", nf.is_valid(), " server=", server_ok)
		for c in [0x202E, 0x200B, 0x0A]:
			if nf.feedback.text.find(char(c)) >= 0:
				hidden_never_shown = false
		if nf.suggestion != "":
			nf.apply_suggestion()
			if not _validate_with_name(nf.line.text, "") or emitted.is_empty() or not nf.is_valid() or nf.feedback.visible:
				fixes_ok = false
				print("    návrh neprošel: ", t.c_escape(), " → ", nf.line.text)
		nf.line.text_changed.disconnect(cb)
	check(consistent, "pole hlásí chybu právě tehdy, když by ji odmítl strict validátor serveru (%d případů)" % cases.size())
	check(fixes_ok, "„Použít návrh“ vede k jménu, které strict validace přijme, a panel se o změně dozví (text_changed)")
	check(hidden_never_shown, "skryté/řídicí znaky se v hlášce nikdy nevypisují")
	nf.line.text = "Jana@"
	nf.refresh()
	check(nf.feedback.visible and nf.feedback.text.find("Návrh: „Jana“") >= 0 and nf.fix_button.visible and nf.line.tooltip_text == nf.feedback.text,
		"hláška říká co je špatně a co navrhujeme (i v tooltipu)", nf.feedback.text)
	check(String(nf.line.get("accessibility_description")).find("Návrh") >= 0 or nf.line.get("accessibility_description") == null, "popis pro čtečky obsahuje hlášku")
	nf.line.text = ""
	nf.refresh()
	check(nf.feedback.text == "Jméno je povinné." and not nf.fix_button.visible, "prázdné povinné jméno")
	nf.line.text = "@@@"
	nf.refresh()
	check(nf.suggestion == "" and not nf.fix_button.visible and nf.feedback.text.find("nepůjde uložit") >= 0, "bez použitelného návrhu radí zvolit jiné")
	nf.free()
	var nk = NameField.new()
	nk.configure("Nickname", "Přezdívka", "text", 0, 16)
	nk.line.text = char(0x202E)
	nk.refresh()
	check(not nk.is_valid() and nk.fix_button.visible and nk.feedback.text.find("vyprázdní") >= 0, "přezdívka jen ze skrytých znaků → nabídne vyprázdnit")
	nk.apply_suggestion()
	check(nk.line.text == "" and nk.is_valid(), "po použití je pole prázdné a platné")
	nk.line.text = "Žába"
	nk.refresh()
	check(nk.is_valid() and _validate_with_name("Jana", "Žába"), "běžná přezdívka projde")
	nk.free()


# ---------------------------------------------------------------- AspirationGoals: pravidla

func _test_aspiration_rules() -> void:
	section("AspirationGoals: násobič, meze a pojistky")
	var neutral := true
	for a in ActionLibrary.ACTIONS:
		if AspirationGoals.action_weight([], a) != 1.0:
			neutral = false
	check(neutral, "bez aspirací přesně 1,0 pro všech %d akcí" % ActionLibrary.ACTIONS.size())
	var ids: Array = Schema.ASPIRATIONS.keys()
	var combos: Array = []
	for x in ids:
		combos.append([x])
		for y in ids:
			if x < y:
				combos.append([x, y])
	var bounds := true
	var no_boost := true
	var no_dampen := true
	var no_progress := true
	var harmful := 0
	var helpful := 0
	for combo in combos:
		for a in ActionLibrary.ACTIONS:
			var w: float = AspirationGoals.action_weight(combo, a)
			var id := String(a["id"])
			var tags: Array = a.get("tags", [])
			if w < AspirationGoals.MULT_MIN - 0.0001 or w > AspirationGoals.MULT_MAX + 0.0001:
				bounds = false
			var bad := AspirationGoals.NEVER_BOOST_IDS.has(id)
			for t in AspirationGoals.NEVER_BOOST_TAGS:
				if tags.has(t):
					bad = true
			if bad:
				harmful += 1
				if w > 1.0:
					no_boost = false
					print("    boost ", combo, " ", id, " ", w)
				for asp in combo:
					if AspirationGoals.progress_value(String(asp), id, tags) > 0.0:
						no_progress = false
			if id in ["seek_help", "confide", "breathe", "journal", "go_walk"] or AspirationGoals.NEVER_DAMPEN_IDS.has(id):
				helpful += 1
				if w < 1.0:
					no_dampen = false
					print("    dampen ", combo, " ", id, " ", w)
	check(bounds, "všech %d kombinací × akcí v mezích %.1f–%.1f" % [combos.size(), AspirationGoals.MULT_MIN, AspirationGoals.MULT_MAX])
	check(no_boost and harmful > 0, "alkohol, látky, hazard, kšefty, nátlak, urážky, intimita, tajné schůzky nikdy > 1 (%d kontrol)" % harmful)
	check(no_dampen and helpful > 0, "hledání pomoci, svěření, zdravé copingy, přiznání a omluvy nikdy < 1 (%d kontrol)" % helpful)
	check(no_progress, "škodlivé akce nikdy nepřispívají k naplnění aspirace")
	check(is_equal_approx(AspirationGoals.action_weight(["tvorba"], ActionLibrary.get_action("journal")), 1.35), "Tvořit něco svého → deník ×1,35")
	check(AspirationGoals.action_weight(["klid"], ActionLibrary.get_action("slander_rival")) < 1.0, "Klidný život tlumí pomlouvání soka")
	check(AspirationGoals.action_weight(["uznani"], ActionLibrary.get_action("slander_rival")) > 1.0, "Uznání ho naopak trochu láká (morálně šedé)")
	check(AspirationGoals.action_weight(["penize"], ActionLibrary.get_action("gamble")) < 1.0, "Finanční jistota hazard tlumí")
	check(AspirationGoals.action_weight(["napravit"], ActionLibrary.get_action("hide")) <= 1.0 and AspirationGoals.action_weight(["klid"], ActionLibrary.get_action("hide")) <= 1.0,
		"zalézt (nezdravý coping s tagem quiet) nezvýhodní ani Klidný život")
	check(AspirationGoals.sanitize(["kariera", "kariera", "xyz", 5, "klid", "rodina"]) == ["kariera", "klid"] and AspirationGoals.sanitize("x") == [],
		"sanitize: jen známé, bez duplicit, nejvýš 2")
	# Žádná vazba identita → chování: API dostává jen id aspirací (žádné jméno/rod/identitu).
	var args: Array = []
	for m in AspirationGoals.new().get_script().get_script_method_list():
		if String(m["name"]) == "action_weight":
			for a in m["args"]:
				args.append(String(a["name"]))
	check(args == ["asps", "a"], "action_weight bere jen aspirace a akci", str(args))


func _test_aspiration_state() -> void:
	section("AspirationGoals: denní naplnění, drift, snímek")
	var g = AspirationGoals.new()
	var asps := ["tvorba", "pratele"]
	check(not bool(g.on_day(asps, 10)["drift"]) and g.last_fulfilled_day == 10, "první den: bez driftu, počítá se od teď")
	var journal: Dictionary = ActionLibrary.get_action("journal")
	check(g.on_finish(asps, "journal", journal["tags"], true, 10).is_empty(), "jeden deník ještě nestačí")
	var done: Array = g.on_finish(asps, "journal", journal["tags"], true, 10)
	check(done == ["tvorba"] and g.fulfilled_today == ["tvorba"], "druhý deník → naplněno (Tvořit něco svého)")
	check(g.on_finish(asps, "journal", journal["tags"], true, 10).is_empty(), "znovu téhož dne už ne (1× denně)")
	var chat: Dictionary = ActionLibrary.get_action("chat")
	for i in 5:
		g.on_finish(asps, "chat", chat["tags"], false, 10)
	check(float(g.progress.get("pratele", 0.0)) == 0.0, "povídání, které dopadlo špatně (hádka), se nepočítá")
	var drink: Dictionary = ActionLibrary.get_action("drink")
	g.on_finish(["klid"], "drink", drink["tags"], true, 10)
	check(not g.progress.has("klid"), "alkohol k Klidnému životu nepřispěje")
	check(not bool(g.on_day(asps, 11)["drift"]) and not bool(g.on_day(asps, 12)["drift"]), "1–2 dny bez naplnění: nic")
	check(bool(g.on_day(asps, 13)["drift"]), "3. den bez naplnění: „Kam to všechno vede?“")
	check(not bool(g.on_day(asps, 13)["drift"]), "téhož dne jen jednou")
	check(g.progress.is_empty() and g.fulfilled_today.is_empty(), "nový den = nový pokrok")
	g.on_finish(asps, "journal", journal["tags"], true, 13)
	var snap: Dictionary = g.to_dict()
	check(AspirationGoals.validate_snapshot(snap) == "", "snímek je platný", AspirationGoals.validate_snapshot(snap))
	var j = JSON.parse_string(JSON.stringify(snap))
	var g2 = AspirationGoals.new()
	check(g2.from_dict(j) and g2.to_dict() == snap, "JSON round-trip beze ztráty (čísla jako float)", str(g2.to_dict()))
	var bad := [null, 5, {}, {"v": 2}, _with(snap, {"v": 9}), _with(snap, {"day": "x"}), _with(snap, {"day": 1.5}),
		_with(snap, {"progress": {"xyz": 0.5}}), _with(snap, {"progress": {"tvorba": 2.0}}), _with(snap, {"progress": {"tvorba": NAN}}),
		_with(snap, {"progress": {"tvorba": -0.1}}), _with(snap, {"fulfilled": ["xyz"]}), _with(snap, {"fulfilled": "tvorba"}),
		_with(snap, {"last": -5}), _with(snap, {"drift": 1.0e9}), _with(snap, {"extra": 1})]
	var b2: Dictionary = snap.duplicate(true)
	b2.erase("drift")
	bad.append(b2)
	var rejected := 0
	for b in bad:
		var gx = AspirationGoals.new()
		gx.day = 77
		if not gx.from_dict(b) and gx.day == 77:
			rejected += 1
	check(rejected == bad.size(), "%d/%d vadných snímků odmítnuto beze změny stavu" % [rejected, bad.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var fuzz_ok := true
	for i in 300:
		var f: Dictionary = snap.duplicate(true)
		var k: String = f.keys()[rng.randi_range(0, f.size() - 1)]
		var vals: Array = [null, -2, 3.7, "x", [], {}, 1.0e12, true, ["kariera", "kariera", "klid"]]
		f[k] = vals[rng.randi_range(0, vals.size() - 1)]
		var gf = AspirationGoals.new()
		if gf.from_dict(f):
			if AspirationGoals.validate_snapshot(gf.to_dict()) != "":
				fuzz_ok = false
	check(fuzz_ok, "fuzz 300: co se načte, je zase platné")


func _with(d: Dictionary, over: Dictionary) -> Dictionary:
	var o: Dictionary = d.duplicate(true)
	for k in over:
		o[k] = over[k]
	return o


func _test_career_drive() -> void:
	section("Kariérní ctižádost z aspirací")
	check(AspirationGoals.career_drive([]) == 0.0 and AspirationGoals.career_drive(["kariera"]) == 1.0
		and AspirationGoals.career_drive(["klid", "uznani"]) == 0.6, "drive: bez 0, Kariéra 1, Uznání 0,6")
	var calm := {"dep": 0.0, "barrier": 0.0, "stress": 20.0, "energy": 80.0, "honesty": 0.6, "lazy": false, "roll": 0.5}
	var c0 = Career.new()
	c0.ensure("A", [], 30, 1440.0)
	c0.hire("A", "office", 0, 0.0)
	var now := 2.0 * 1440.0 + 8.0 * 60.0 + 40.0
	var p0: String = c0.ai_choice("A", calm, now)
	var c1 = Career.new()
	c1.ensure("A", [], 30, 1440.0)
	c1.hire("A", "office", 0, 0.0)
	var hot: Dictionary = calm.duplicate()
	hot["drive"] = 1.0
	var p1: String = c1.ai_choice("A", hot, now)
	check(p0 == "work_shift" and p1 == "work_hard", "stejný den a hod: bez ambice běžná směna, s Kariérou naplno (%s → %s)" % [p0, p1])
	var c2 = Career.new()
	c2.ensure("A", [], 30, 1440.0)
	c2.hire("A", "office", 0, 0.0)
	var tired: Dictionary = hot.duplicate()
	tired["energy"] = 25.0
	check(c2.ai_choice("A", tired, now) == "work_slack", "únava má přednost před ambicí")
	var c3 = Career.new()
	c3.ensure("A", [], 30, 1440.0)
	c3.hire("A", "office", 0, 0.0)
	var bad: Dictionary = calm.duplicate()
	bad["drive"] = "x"
	check(c3.ai_choice("A", bad, now) == "work_shift", "vadný vstup drive = 0")


func _test_perf() -> void:
	section("Výkon")
	var a: Dictionary = ActionLibrary.get_action("journal")
	var t0 := Time.get_ticks_usec()
	for i in 10000:
		AspirationGoals.action_weight(["tvorba", "klid"], a)
	var us := float(Time.get_ticks_usec() - t0) / 10000.0
	check(us < 30.0, "action_weight %.2f µs" % us)
	var t1 := Time.get_ticks_usec()
	for i in 10000:
		IdentitySpeech.resolve("Kurva, {t}, neměl{t:a} jsi to dělat.", "m", IdentitySpeech.addressee("Žába", "f"))
	var us2 := float(Time.get_ticks_usec() - t1) / 10000.0
	check(us2 < 60.0, "resolve %.2f µs" % us2)


# ---------------------------------------------------------------- svět offline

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


func _calm(s: Node3D) -> void:
	for k in s.needs.values:
		s.needs.values[k] = 95.0


func _stop(s: Node3D) -> void:
	s.current_action = {}
	s.target = null
	s.state = 0


## Spustí akci jako by ji vybrala AI a tiká, dokud neskončí (skutečné _begin_acting → sim_tick → _finish).
func _do(s: Node3D, id: String) -> bool:
	_stop(s)
	_calm(s)
	s.current_action = ActionLibrary.get_action(id).duplicate(true)
	s.target = null
	s.by_player = false
	s._begin_acting()
	for i in 200:
		if String(s.current_action.get("id", "")) != id:
			return true
		s.sim_tick(1.0)
	return false


func _has_moodlet(s: Node3D, id: String) -> bool:
	for m in s.mood.all_moodlets():
		if String(m.get("id", "")) == id:
			return true
	return false


func _pick_rate(world: Node3D, s: Node3D, id: String, n: int) -> int:
	# Rozptyl stavů potřeb (vlastní RNG, aby oba běhy dostaly stejnou posloupnost) – volba se měří napříč situacemi.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var nrng := RandomNumberGenerator.new()
	nrng.seed = 777
	var hits := 0
	for i in n:
		for k in s.needs.values:
			s.needs.values[k] = nrng.randf_range(35.0, 95.0)
		var plan: Dictionary = UtilityPlanner.choose(s, world.smart_objects, world.sims, rng, 15)
		if String((plan.get("action", {}) as Dictionary).get("id", "")) == id:
			hits += 1
	return hits


func _test_world() -> void:
	section("Herní svět offline: jména, oslovení, aspirace, save")
	var world := _offline_world("C7cWorld")
	await get_tree().process_frame
	check(world.sims.size() >= 2, "domácnost s postavami")
	if world.sims.size() < 2:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var rec_a = world._character_records.get(String(a.name))
	check(rec_a != null and a.first_name() == rec_a.first_name(), "first_name z CharacterData (%s)" % a.first_name())
	check(a.aspirations == AspirationGoals.sanitize(rec_a.personality.get("aspirations", [])), "aspirace z CharacterData na autoritě", str(a.aspirations))
	# Víceslovné křestní jméno + přezdívka.
	var cd = CharacterData.create()
	cd.identity["first_name"] = "Anna Marie"
	cd.identity["last_name"] = "Nová"
	cd.identity["nickname"] = "Mája"
	cd.identity["grammar"] = "f"
	cd.personality["aspirations"] = ["tvorba"]
	cd.personality["traits"] = ["optimista"]
	var v: Dictionary = CV.validate(cd.to_dict(), {"mode": "strict", "mental_health": "full"})
	check(bool(v.get("ok", false)), "nová postava je platná", str(v.get("errors", [])))
	var c: Node3D = world.spawn_character(v["data"], Vector3(2.0, 0.0, 2.0), 99, "C7c_Anna")
	await get_tree().process_frame
	check(c != null and c.first_name() == "Anna Marie" and c.nickname == "Mája", "víceslovné křestní jméno a přezdívka (dřív „Anna“)", c.first_name() if c != null else "")
	if c == null:
		world.free()
		return
	# Oslovení podle vztahu.
	a.relationships[c.sim_name] = 10.0
	a.say("{t}, neměl{t:a} jsi to dělat.", c)
	check(a.speech == "Anna Marie, neměla jsi to dělat.", "vzdálenější vztah: jméno, koncovka podle jejího rodu", a.speech)
	a.relationships[c.sim_name] = 60.0
	a.say("{t}, neměl{t:a} jsi to dělat.", c)
	check(a.speech == "Mája, neměla jsi to dělat.", "blízký vztah: přezdívka", a.speech)
	a.say("{t}, neměl{t:a} jsi to dělat.")
	check(a.speech == "Neměl jsi to dělat." or a.speech == "Neměla jsi to dělat." or a.speech.begins_with("Neměl"), "bez adresáta značky zmizí", a.speech)
	a.say("Přišel(a) jsem.", c)
	check(a.speech == Grammar.form("Přišel(a) jsem.", a.grammar), "replika bez značek se chová jako dřív (rod mluvčího)", a.speech)
	# Skutečné repliky z her: přímá cesta argue / apology / support.
	var heard: Array = []
	var on_speech := func(_s, text): heard.append(String(text))
	for s in world.sims:
		s.speech_started.connect(on_speech)
	var t0: float = clock.total_minutes
	for step in 900:
		clock.total_minutes = t0 + float(step)
		for s in world.sims:
			if s.needs.values["hunger"] < 30.0:
				s.needs.values["hunger"] = 80.0
			s.sim_tick(1.0)
	var dirty: Array = []
	for h in heard:
		if h.find("{") >= 0 or h.find("(a)") >= 0 or h.find("}") >= 0:
			dirty.append(h)
	check(dirty.is_empty(), "%d replik za 15 herních hodin bez zbytků značek" % heard.size(), str(dirty.slice(0, 3)))
	for s in world.sims:
		s.speech_started.disconnect(on_speech)
	# Konkrétní cesta: omluva se značkou adresáta.
	b.relationships[a.sim_name] = 0.0
	var line := ActionLibrary.LINES["apology"][0] as String
	b.say(line, a)
	check(b.speech.begins_with(a.first_name()) and b.speech.find("{") < 0, "omluva oslovuje adresáta jménem", b.speech)
	# Měřitelná změna volby plánovače (stejné potřeby, stejné RNG, jen jiná aspirace).
	_stop(c)
	# Deník je coping (láká až s duševní zátěží) – měřitelnost volby ověřujeme na čtení a aspiraci Kariéra (×1,2).
	c.aspirations = []
	var base: int = _pick_rate(world, c, "read", 200)
	c.aspirations = ["kariera"]
	var with_asp: int = _pick_rate(world, c, "read", 200)
	check(with_asp > base, "aspirace Kariéra: čtení %d → %d ze 200 voleb (stejné potřeby i RNG)" % [base, with_asp])
	var s_plain := UtilityPlanner.score_action(c, ActionLibrary.get_action("read"), 15)
	c.aspirations = []
	var s_none := UtilityPlanner.score_action(c, ActionLibrary.get_action("read"), 15)
	check(s_none > 0.0 and is_equal_approx(s_plain / s_none, 1.2), "užitek čtení ×1,2 (%.2f / %.2f)" % [s_plain, s_none])
	# Žádná vazba identita → chování: stejná postava s jiným rodem / identitou / jménem = stejný užitek.
	c.aspirations = ["kariera"]
	var ref := UtilityPlanner.score_action(c, ActionLibrary.get_action("read"), 15)
	var g0: String = c.grammar
	var gn: String = c.given_name
	var rg: String = String(c.romance_group)
	c.grammar = "pl"
	c.given_name = "Kdokoli"
	c.nickname = ""
	c.romance_group = "x"
	var other := UtilityPlanner.score_action(c, ActionLibrary.get_action("read"), 15)
	c.grammar = g0
	c.given_name = gn
	c.nickname = "Mája"
	c.romance_group = rg
	check(ref > 0.0 and is_equal_approx(ref, other), "rod, jméno ani genderová skupina užitek nemění (%.3f / %.3f)" % [ref, other])
	c.aspirations = ["tvorba"]
	# Naplnění přes skutečné dokončení akce.
	var day: int = clock.get_day()
	_at(day + 1, 9)
	c._aspiration_day(clock.get_day())
	c.mood.remove_moodlet("aspirace_tvorba")
	check(_do(c, "journal") and not _has_moodlet(c, "aspirace_tvorba") and float(c.aspiration.progress.get("tvorba", 0.0)) < 1.0, "první deník dokončen, ještě bez moodletu")
	check(_do(c, "journal") and _has_moodlet(c, "aspirace_tvorba"), "druhý deník → moodlet „Žiju podle sebe: Tvořit něco svého“")
	var ml_label := ""
	for m in c.mood.all_moodlets():
		if String(m.get("id", "")) == "aspirace_tvorba":
			ml_label = String(m.get("label", ""))
	check(ml_label == "Žiju podle sebe: Tvořit něco svého", "popisek moodletu", ml_label)
	# Drift po 3 dnech bez naplnění.
	var d0: int = clock.get_day()
	for k in [1, 2, 3]:
		_at(d0 + k, 8)
		c._on_day_changed(clock.get_day())
	check(_has_moodlet(c, "aspirace_drift"), "3 dny bez naplnění → „Kam to všechno vede?“")
	_at(d0 + 3, 12)
	_do(c, "journal")
	_do(c, "journal")
	check(not _has_moodlet(c, "aspirace_drift") and _has_moodlet(c, "aspirace_tvorba"), "naplnění drift zruší")
	# Save / load na disk.
	_do(c, "journal")
	var key := String(c.name)
	var snap: Dictionary = c.aspiration.to_dict()
	var saved: Dictionary = world.save_game("manual")
	check(bool(saved.get("ok", false)), "uloženo", str(saved))
	c.aspiration = AspirationGoals.new()
	var loaded: Dictionary = world.load_game("manual")
	var c2: Node3D = world.find_sim(key)
	check(bool(loaded.get("ok", false)) and c2 != null and c2.aspiration.to_dict() == snap and c2.aspirations == ["tvorba"]
		and c2.first_name() == "Anna Marie" and c2.nickname == "Mája", "po načtení z disku stejný stav aspirací, jméno i přezdívka",
		str(c2.aspiration.to_dict()) if c2 != null else "")
	check(c2 != null and not c2.restore_aspiration({"v": 9}) and c2.aspiration.day == -1, "vadný uložený stav → čerstvý stav")
	world.free()
	await get_tree().process_frame
