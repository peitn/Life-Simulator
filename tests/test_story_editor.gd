extends "res://tests/test_base.gd"
## C7b – sekce Povaha a příběh (StoryEditor + StoryEffects) a její zapojení do tvorby i úpravy postavy.
## Ověřuje: pravidla rozpočtu a konfliktů rysů (vyčerpávající shoda UI stavu s pravidlem a s validátorem),
## synchronizaci se spojitými trait_levels, množiny s limitem, bílou listinu slučování, živý filtr textu
## (fuzz), poctivé a rodově neutrální vysvětlení dopadů, nastavení obsahu (full/muted/off i za běhu),
## klávesnici, tvorbu postavy až do hry, úpravu s Apply a Zpět, soukromí veřejného snapshotu a čas odezvy.

const Main := preload("res://main.gd")
const Assets := preload("res://scripts/assets/asset_library.gd")
const SE := preload("res://scripts/ui/story_editor.gd")
const FX := preload("res://scripts/character/story_effects.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Career := preload("res://scripts/sim/career.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const Creator := preload("res://scripts/ui/character_creator_panel.gd")

var _events: Array = []


func _ready() -> void:
	watchdog_seconds = 150.0
	run.call_deferred()


func _record(changes: Dictionary, description: String, coalesce: String) -> void:
	_events.append({"changes": changes, "description": description, "coalesce": coalesce})


func run() -> void:
	get_node("/root/GameClock").running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	Assets.enabled = false
	_rules()
	_sets_and_merge()
	_text_filter()
	_effects()
	await _ui_standalone(settings)
	await _creator_flow(settings)
	await _editor_flow(settings)
	settings.reset()
	finish("test_story_editor")


# ------------------------------------------------------------------ pravidla rysů

func _rules() -> void:
	section("Pravidla výrazných rysů")
	var r := SE.toggle_trait({"traits": ["optimista", "aktivni", "pedant"]}, "spolecensky", true)
	check(not r["ok"] and r["reason"] == "budget", "kladný rys nad rozpočet 4 body se odmítne", str(r))
	r = SE.toggle_trait({"traits": ["optimista", "aktivni", "pedant"]}, "zarlivy", true)
	check(r["ok"] and (r["traits"] as Array).has("zarlivy"), "negativní rys nic nestojí ani při plném rozpočtu")
	for pair in Traits.CONFLICTS:
		var a := String(pair[0])
		var b := String(pair[1])
		var r1 := SE.toggle_trait({"traits": [a]}, b, true)
		var r2 := SE.toggle_trait({"traits": [b]}, a, true)
		check(not r1["ok"] and String(r1["reason"]) == "conflict:" + a and not r2["ok"], "konflikt %s × %s platí oběma směry" % [a, b])
	var five := ["lenoch", "brucoun", "zarlivy", "vznetlivy", "impulzivni"]
	r = SE.toggle_trait({"traits": five}, "uzkostlivy", true)
	check(not r["ok"] and r["reason"] == "max", "šestý výrazný rys se odmítne (max 5)")
	r = SE.toggle_trait({"traits": ["lenoch"]}, "lenoch", false)
	check(not r["ok"] and r["reason"] == "min", "poslední výrazný rys nejde odebrat")
	r = SE.toggle_trait({"traits": ["lenoch"]}, "acc_detachment", true)
	check(not r["ok"] and r["reason"] == "unknown", "akcent osobnosti ani neznámé id nejsou výrazný rys")
	var src := {"traits": ["optimista"], "trait_levels": {"zarlivy": 0.2, "aktivni": 0.9, "optimista": 0.8}}
	var snapshot: Dictionary = src.duplicate(true)
	r = SE.toggle_trait(src, "zarlivy", true)
	check(r["ok"] and is_equal_approx(float(r["trait_levels"]["zarlivy"]), SE.LEVEL_ON), "zapnutí zvedne spojitou úroveň na 0,75")
	r = SE.toggle_trait(src, "aktivni", true)
	check(r["ok"] and is_equal_approx(float(r["trait_levels"]["aktivni"]), 0.9), "zapnutí silnější úroveň nesníží")
	r = SE.toggle_trait({"traits": ["optimista", "aktivni"], "trait_levels": {"aktivni": 0.9, "optimista": 0.8}}, "aktivni", false)
	check(r["ok"] and float(r["trait_levels"]["aktivni"]) <= SE.LEVEL_OFF + 0.0001 and float(r["trait_levels"]["aktivni"]) < 0.5, "vypnutí sníží úroveň pod práh simulace (0,5)")
	r = SE.toggle_trait({"traits": ["optimista"]}, "zarlivy", true)
	check(r["ok"] and (r["trait_levels"] as Dictionary).is_empty(), "starší postava bez posuvníků zůstane bez posuvníků")
	check(src == snapshot, "pravidlo nemění vstup")
	# Vyčerpávající shoda: stav UI ⇔ pravidlo ⇔ validátor (2000 náhodných platných sad).
	var rng := RandomNumberGenerator.new()
	rng.seed = 2811
	var pool: Array = Schema.TRAIT_COST.keys()
	var mismatch := 0
	var invalid := 0
	var tried := 0
	var base: Dictionary = CharacterData.create().to_dict()
	base["identity"]["first_name"] = "Test"
	for i in 2000:
		var set: Array = []
		for j in rng.randi_range(1, 4):
			var id: String = pool[rng.randi_range(0, pool.size() - 1)]
			if not set.has(id) and SE.trait_state(set, id) == "available":
				set.append(id)
		if set.is_empty():
			continue
		var id2: String = pool[rng.randi_range(0, pool.size() - 1)]
		var st := SE.trait_state(set, id2)
		var res := SE.toggle_trait({"traits": set}, id2, true)
		tried += 1
		if (st == "available" or st == "selected") != bool(res["ok"]):
			mismatch += 1
		if res["ok"]:
			var d: Dictionary = base.duplicate(true)
			d["personality"]["traits"] = res["traits"]
			if not Validator.validate(d, {"mode": "strict"})["ok"]:
				invalid += 1
	check(tried > 1500 and mismatch == 0, "stav tlačítka vždy odpovídá pravidlu (%d případů)" % tried, "mismatch=%d" % mismatch)
	check(invalid == 0, "každá přijatá sada rysů projde přísným validátorem", "invalid=%d" % invalid)


# ------------------------------------------------------------------ množiny a slučování

func _sets_and_merge() -> void:
	section("Množiny s limitem a bílá listina")
	var r := SE.toggle_in_set(["rodina", "kariera"], "klid", true, Schema.ASPIRATIONS, Schema.MAX_ASPIRATIONS)
	check(not r["ok"] and r["reason"] == "max", "třetí aspirace se odmítne")
	r = SE.toggle_in_set(["rodina", "rodina", 5, "xxx"], "klid", true, Schema.ASPIRATIONS, Schema.MAX_ASPIRATIONS)
	check(r["ok"] and r["list"] == ["rodina", "klid"], "duplicity a smetí ze vstupu se zahodí")
	r = SE.toggle_in_set("ne-pole", "it", true, Schema.PAST_WORK, Schema.MAX_PAST_WORK)
	check(r["ok"] and r["list"] == ["it"], "neplatný vstup = prázdná množina")
	r = SE.toggle_in_set([], "lebka", true, Schema.TRAUMAS, Schema.MAX_TRAUMAS)
	check(not r["ok"] and r["reason"] == "unknown", "neznámá položka katalogu se odmítne")
	var draft: Dictionary = CharacterData.create().to_dict()
	var before: Dictionary = draft.duplicate(true)
	var arr := ["it"]
	var ok := SE.apply_changes(draft, {
		"identity": {"first_name": "Hacker"},
		"mind": {"predispositions": {"anxiety": 1.0}, "traumas": ["sikana"]},
		"story": {"past_work": arr, "evil": 1},
		"uid": {"x": 1},
	})
	arr.append("gastro")
	check(ok, "platná část změn se sloučí")
	check(draft["identity"] == before["identity"], "identitu (jméno) sekce změnit nemůže")
	check(draft["mind"]["predispositions"] == before["mind"]["predispositions"], "predispozice sekce změnit nemůže")
	check(draft["mind"]["traumas"] == ["sikana"], "traumata jdou přes bílou listinu")
	check(not draft["story"].has("evil") and draft["uid"] == before["uid"], "neznámá pole a skupiny se ignorují")
	check(draft["story"]["past_work"] == ["it"], "slučuje se hluboká kopie (pozdější změna zdroje nic nemění)")
	check(not SE.apply_changes(draft, {"body": {"height_cm": 300}}), "změna mimo bílou listinu = nic")


# ------------------------------------------------------------------ text

func _text_filter() -> void:
	section("Živý filtr textu")
	check(SE.live_text("  Most ", 40, false) == "  Most ", "mezery na krajích zůstávají (jde psát mezi slovy)")
	check(SE.live_text("Mo\u202Est\u200B\u0007", 40, false) == "Most", "bidi, nulová šířka a řídicí znaky pryč")
	check(SE.live_text("a\nb", 40, false) == "ab", "jednořádkové pole nepřijme nový řádek")
	var many := ""
	for i in 20:
		many += "r\n"
	var ml := SE.live_text(many, 600, true)
	check(ml.count("\n") == 12, "příběh má nejvýš 12 zalomení")
	check(SE.live_text("x".repeat(700), 600, true).length() == 600, "příběh se ořízne na 600 znaků")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bad := 0
	for i in 300:
		var s := ""
		for j in rng.randi_range(0, 900):
			var c := rng.randi_range(1, 0x2FFF) if rng.randf() < 0.9 else rng.randi_range(0xE000, 0x10FFFF)
			if c >= 0xD800 and c <= 0xDFFF:
				c = 0x41
			s += String.chr(c)
		var multi := rng.randf() < 0.5
		var lim := 600 if multi else 40
		var out := SE.live_text(s, lim, multi)
		if out.length() > lim or Validator.text_problem(out.strip_edges(), lim, multi) != "":
			bad += 1
	check(bad == 0, "fuzz 300: výstup filtru vždy projde validátorem textu", "bad=%d" % bad)


# ------------------------------------------------------------------ vysvětlení

func _effects() -> void:
	section("Vysvětlení dopadů")
	var gendered := ["ho", "mu", "jeho", "jej", "něj", "on", "ona", "sám", "sama", "byl", "byla", "jemu", "jí", "její"]
	var texts: Array = []
	var missing := []
	for id in Schema.TRAIT_COST:
		var t := FX.trait_text(String(id))
		if not FX.TRAIT_TEXT.has(id) or FX.mechanics(String(id)).is_empty():
			missing.append(id)
		texts.append(t)
	check(missing.is_empty(), "každý výrazný rys má větu i mechaniku z Traits.DEFS", str(missing))
	check(FX.trait_text("vznetlivy").find("snáz se pohádá") >= 0 and FX.trait_text("optimista").find("2 body") >= 0, "mechanika a cena odpovídají datům")
	for id in Schema.ASPIRATIONS:
		texts.append(FX.aspiration_text(String(id)))
		check(FX.ASPIRATION_TEXT.has(id) and FX.aspiration_text(String(id)).find("zatím") >= 0, "aspirace „%s“ má popis a otevřeně říká, že zatím nemá mechaniku" % id)
	var career_ok := true
	for id in Schema.PAST_WORK:
		var t := FX.past_work_text(String(id))
		texts.append(t)
		var tr := Career.track_from_story([id])
		if (tr != "") != (t.find("Ve hře: postava může začít") >= 0):
			career_ok = false
		if tr != "" and t.find(String(Career.TRACKS[tr]["name"])) < 0:
			career_ok = false
	check(career_ok, "popis minulé práce přesně odpovídá Career.track_from_story")
	for id in Schema.TRAUMAS:
		var t := FX.trauma_text(String(id))
		texts.append(t)
	check(FX.trauma_text("sikana").find("vidíš ji jen ty") >= 0 and FX.trauma_text("sikana").find("nikdy není bonusem ani trestem") >= 0, "trauma: soukromí a žádný bonus ani trest")
	texts += [FX.NOTE_STORY_ONLY, FX.TRAUMA_INTRO, FX.TRAUMA_OFF, FX.NOTE_TRAUMA, FX.NOTE_ASPIRATION]
	var hits := []
	for t in texts:
		var words := String(t).to_lower()
		for ch in [".", ",", ";", ":", "–", "(", ")", "„", "“", "?", "!"]:
			words = words.replace(ch, " ")
		for w in words.split(" ", false):
			if gendered.has(w):
				hits.append("%s ← %s" % [w, String(t).substr(0, 40)])
	check(hits.is_empty(), "texty jsou rodově neutrální (žádné on/ona/ho/mu/byl/sám…)", str(hits))


# ------------------------------------------------------------------ UI samostatně

func _ui_standalone(settings) -> void:
	section("StoryEditor v UI")
	var ed = SE.new()
	ed.story_changed.connect(_record)
	add_child(ed)
	await get_tree().process_frame
	var data: Dictionary = CharacterData.create().to_dict()
	data["personality"]["traits"] = ["optimista"]
	data["personality"]["trait_levels"] = {}
	data["story"]["backstory"] = "Původní příběh."
	_events.clear()
	ed.load_data(data)
	await get_tree().process_frame
	check(_events.is_empty(), "načtení dat nic nevysílá (žádná falešná změna konceptu)")
	var focusless := []
	for c in ed.find_children("*", "", true, false):
		if (c is BaseButton or c is LineEdit or c is TextEdit) and (c as Control).focus_mode == Control.FOCUS_NONE:
			focusless.append(c.name)
	check(focusless.is_empty(), "každý ovládací prvek jde ovládat klávesnicí (fokus)", str(focusless))
	var ui_gendered := []
	for c in ed.find_children("*", "", true, false):
		var txt := ""
		if c is Label or c is Button:
			txt = String(c.text)
		elif c is LineEdit or c is TextEdit:
			txt = String(c.placeholder_text)
		var words := txt.to_lower()
		for ch in [".", ",", ";", ":", "–", "(", ")", "„", "“", "?", "!", "·"]:
			words = words.replace(ch, " ")
		for w in words.split(" ", false):
			if w in ["ho", "mu", "jeho", "on", "ona", "sám", "sama", "byl", "byla", "vyrůstala", "vyrůstal", "prošel"]:
				ui_gendered.append(txt.substr(0, 40))
	check(ui_gendered.is_empty(), "popisky v UI jsou rodově neutrální", str(ui_gendered))
	var te: TextEdit = ed.get_node("Backstory")
	if "tab_input_mode" in te:
		check(te.get("tab_input_mode") == false, "Tab v příběhu posouvá fokus, nevkládá tabulátor")
	var cb_br: CheckBox = ed.find_child("TraitPreset_brucoun", true, false)
	var cb_ak: CheckBox = ed.find_child("TraitPreset_aktivni", true, false)
	var cb_op: CheckBox = ed.find_child("TraitPreset_optimista", true, false)
	check(cb_br.disabled and cb_op.disabled and cb_op.button_pressed, "konfliktní rys zašedlý, poslední vybraný nejde odebrat")
	cb_ak.grab_focus()
	await get_tree().process_frame
	check(String(ed.get_node("Explain").text) == FX.trait_text("aktivni"), "fokus z klávesnice ukáže vysvětlení rysu")
	if "accessibility_description" in cb_ak:
		check(String(cb_ak.get("accessibility_description")) == FX.trait_text("aktivni"), "čtečka obrazovky dostane stejný popis dopadu")
	_events.clear()
	cb_ak.button_pressed = true
	check(_events.size() == 1 and _events[0]["changes"]["personality"]["traits"] == ["optimista", "aktivni"], "zaškrtnutí rysu pošle změnu")
	check(String(ed.get_node("TraitBudget").text).begins_with("Rozpočet: 3 / 4"), "rozpočet se přepočítá", ed.get_node("TraitBudget").text)
	var cb_sp: CheckBox = ed.find_child("TraitPreset_spolecensky", true, false)
	var cb_pe: CheckBox = ed.find_child("TraitPreset_pedant", true, false)
	cb_pe.button_pressed = true
	check(cb_sp.disabled, "kladný rys bez bodů je zašedlý")
	_events.clear()
	cb_sp.button_pressed = true  # i zašedlé tlačítko jde stisknout programově – pravidlo musí držet
	check(_events.is_empty() and not cb_sp.button_pressed and String(ed.get_node("StoryStatus").text).find("body") >= 0, "obejití zašedlého tlačítka se odmítne a vysvětlí")
	# aspirace
	(ed.find_child("Aspiration_rodina", true, false) as CheckBox).button_pressed = true
	(ed.find_child("Aspiration_tvorba", true, false) as CheckBox).button_pressed = true
	check((ed.find_child("Aspiration_klid", true, false) as CheckBox).disabled, "třetí aspirace je zašedlá")
	# minulá práce → nápověda kariéry
	(ed.find_child("PastWork_umeni", true, false) as CheckBox).button_pressed = true
	(ed.find_child("PastWork_it", true, false) as CheckBox).button_pressed = true
	check(String(ed.get_node("CareerHint").text).find("Kancelář") >= 0, "nápověda ukáže startovní obor z minulé práce", ed.get_node("CareerHint").text)
	# rodina
	var fam: OptionButton = ed.get_node("Family")
	_events.clear()
	for i in fam.item_count:
		if String(fam.get_item_metadata(i)) == "pestouni":
			fam.select(i)
			fam.item_selected.emit(i)
	check(_events.size() == 1 and _events[0]["changes"]["story"]["family"] == "pestouni", "výběr rodiny pošle změnu")
	# rodné město – živý filtr při psaní
	var town: LineEdit = ed.get_node("Hometown")
	_events.clear()
	# LineEdit.insert_text_at_caret v Godotu 4.7 nevysílá text_changed – simulujeme vstup uživatele.
	town.grab_focus()
	town.text = "Ústí \u202Enad"
	town.text_changed.emit(town.text)
	await get_tree().process_frame
	var last_town := String(_events[-1]["changes"]["story"]["hometown"]) if not _events.is_empty() else "?"
	check(last_town == "Ústí nad" and town.text == "Ústí nad", "bidi znak se při psaní zahodí, mezera zůstane", last_town)
	check(not _events.is_empty() and String(_events[-1]["coalesce"]) == "story:hometown", "psaní se slévá do jednoho kroku Zpět")
	# příběh
	_events.clear()
	te.text = ""
	te.insert_text_at_caret("x".repeat(700))
	await get_tree().process_frame
	await get_tree().process_frame
	check(te.text.length() == 600 and String(ed.get_node("BackstoryCounter").text).begins_with("600 / 600"), "příběh se ořízne na 600 znaků s počítadlem")
	check(not _events.is_empty() and String(_events[-1]["changes"]["story"]["backstory"]).length() == 600, "do konceptu jde oříznutý příběh")
	# nastavení obsahu – plně
	settings.set_value("mental_health", "full", false)
	await get_tree().process_frame
	var toggle: Button = ed.get_node("TraumaToggle")
	var section_box: Control = ed.get_node("TraumaSection")
	check(toggle.visible and not section_box.visible, "těžké zkušenosti jsou nabídnuté, ale sbalené")
	toggle.button_pressed = true
	check(section_box.visible, "tlačítko je rozbalí")
	_events.clear()
	for id in ["sikana", "nehoda", "rozchod"]:
		(ed.find_child("Trauma_" + id, true, false) as CheckBox).button_pressed = true
	check(_events.size() == 3 and _events[-1]["changes"]["mind"]["traumas"] == ["sikana", "nehoda", "rozchod"], "traumata se vyberou (max 3)")
	check((ed.find_child("Trauma_chudoba", true, false) as CheckBox).disabled, "čtvrté trauma je zašedlé")
	settings.set_value("mental_health", "muted", false)
	await get_tree().process_frame
	check(toggle.visible and toggle.text.find("ztlumený") >= 0, "ztlumený režim: nabídnuto s poznámkou")
	# vypnuto za běhu
	settings.set_value("mental_health", "off", false)
	await get_tree().process_frame
	check(not toggle.visible and not section_box.visible and (ed.get_node("TraumaOff") as Label).visible, "vypnutá témata: těžké zkušenosti se nenabízejí (i za běhu)")
	_events.clear()
	(ed.find_child("Trauma_chudoba", true, false) as CheckBox).button_pressed = true
	check(_events.is_empty(), "při vypnutých tématech nejde trauma přidat ani obejitím UI")
	settings.set_value("mental_health", "full", false)
	await get_tree().process_frame
	check(toggle.visible and not section_box.visible, "po zapnutí zpět je sekce znovu sbalená (nic se samo neotevře)")
	# zamčené úpravy
	ed.set_editable(false)
	_events.clear()
	(ed.find_child("Aspiration_klid", true, false) as CheckBox).button_pressed = true
	town.text = town.text + "x"
	town.text_changed.emit(town.text)
	check(_events.is_empty() and not town.text.ends_with("x"), "zamčený editor nic nepošle a vrátí text")
	var editable_left := []
	for c in ed.find_children("*", "", true, false):
		if String(c.name).begins_with("@"):
			continue  # vnitřní uzly Godotu (vyhledávání v OptionButton apod.)
		if (c is BaseButton and c != toggle and not (c as BaseButton).disabled) or (c is LineEdit and (c as LineEdit).editable) or (c is TextEdit and (c as TextEdit).editable):
			editable_left.append(c.name)
	check(editable_left.is_empty(), "zamčený editor zašedí všechna pole", str(editable_left))
	ed.set_editable(true)
	# výkon načtení
	var t0 := Time.get_ticks_usec()
	for i in 40:
		ed.load_data(data)
	var per_ms := float(Time.get_ticks_usec() - t0) / 40000.0
	check(per_ms < 8.0, "načtení sekce trvá %.2f ms (< 8 ms)" % per_ms)
	ed.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ tvorba postavy

func _find_sim_by_name(world, display: String) -> Node:
	for s in world.sims:
		if is_instance_valid(s) and String(s.sim_name) == display:
			return s
	return null


func _creator_flow(settings) -> void:
	section("Tvorba postavy → hra")
	settings.set_value("mental_health", "full", false)
	var world = Main.new()
	world.net_config = {"mode": "offline", "hud": true, "camera": false, "visuals": false, "audio": false}
	add_child(world)
	await get_tree().process_frame
	var cp = Creator.new()
	cp.main = world
	world.hud.add_child(cp)
	await get_tree().process_frame
	var story = cp.get("_story")
	check(story != null and cp.find_child("StartingTrait", true, false) == null, "tvorba má sekci Povaha a příběh místo jednoho rysu")
	var session = cp.get("_session")
	var first: LineEdit = cp.get("_first")
	first.text = "Vendula"
	first.text_changed.emit("Vendula")
	var last: LineEdit = cp.get("_last")
	last.text = "Příběhová"
	last.text_changed.emit("Příběhová")
	# Postava se spojitými posuvníky (jako z náhodného generátoru): předvolba a posuvníky se musí srovnat.
	var d0: Dictionary = session.draft()
	var lv := {}
	for id in Schema.TRAIT_SLIDERS:
		lv[id] = 0.3
	lv["aktivni"] = 0.8
	d0["personality"]["trait_levels"] = lv
	session.replace_draft(d0, "levels", "")
	cp.call("_refresh")
	var levels_before: Dictionary = session.draft()["personality"].get("trait_levels", {})
	check(not levels_before.is_empty(), "koncept má spojité úrovně rysů")
	(story.find_child("TraitPreset_cynik", true, false) as CheckBox).button_pressed = true
	var d1: Dictionary = session.draft()
	check((d1["personality"]["traits"] as Array).has("cynik"), "rys z předvolby je v konceptu")
	if not (levels_before as Dictionary).is_empty():
		check(float(d1["personality"]["trait_levels"]["cynik"]) >= SE.LEVEL_ON, "a posuvník rysu se srovnal")
		var sl = cp.get("_sliders")
		check(float(sl.character.personality["trait_levels"]["cynik"]) >= SE.LEVEL_ON, "panel posuvníků ukazuje novou úroveň")
	(story.find_child("Aspiration_napravit", true, false) as CheckBox).button_pressed = true
	(story.find_child("PastWork_it", true, false) as CheckBox).button_pressed = true
	var town: LineEdit = story.get_node("Hometown")
	town.text = ""
	town.text = "Chomutov"
	town.text_changed.emit(town.text)
	var te: TextEdit = story.get_node("Backstory")
	te.text = ""
	te.insert_text_at_caret("Vyrůstala u pěstounů, dvakrát začínala od nuly.")
	await get_tree().process_frame
	(story.get_node("TraumaToggle") as Button).button_pressed = true
	(story.find_child("Trauma_vyhozeni", true, false) as CheckBox).button_pressed = true
	var draft: Dictionary = session.draft()
	check(draft["story"]["hometown"] == "Chomutov" and String(draft["story"]["backstory"]).begins_with("Vyrůstala"), "texty jsou v konceptu")
	check(draft["mind"]["traumas"] == ["vyhozeni"], "trauma je v konceptu")
	# Zpět / Znovu přes panel
	cp.call("_on_undo")
	check(session.draft()["mind"]["traumas"] == [], "Zpět vrátí poslední volbu")
	cp.call("_on_redo")
	check(session.draft()["mind"]["traumas"] == ["vyhozeni"], "Znovu ji vrátí")
	check(not (story.find_child("Trauma_vyhozeni", true, false) as CheckBox).disabled and (story.find_child("Trauma_vyhozeni", true, false) as CheckBox).button_pressed, "UI po Zpět/Znovu odpovídá konceptu")
	# výkon jednoho úhozu v příběhu přes celý panel (koncept + náhled)
	var t0 := Time.get_ticks_usec()
	for i in 20:
		te.insert_text_at_caret("a")
		await get_tree().process_frame
	var keystroke_ms := float(Time.get_ticks_usec() - t0) / 20000.0
	print("  i úhoz v příběhu (včetně snímku): %.2f ms" % keystroke_ms)
	check(keystroke_ms < 60.0, "úhoz v příběhu se zpracuje rychle (%.1f ms/snímek)" % keystroke_ms)
	var count_before: int = world.sims.size()
	cp.call("_on_create")
	await get_tree().process_frame
	var sim = _find_sim_by_name(world, "Vendula Příběhová")
	check(sim != null and world.sims.size() == count_before + 1, "postava vznikla a je ve hře", String(cp.get("_status").text) if is_instance_valid(cp) else "")
	if sim != null:
		var rec: Dictionary = world.read_character_edit(String(sim.name))
		check(rec.get("ok", false), "autorita má záznam postavy")
		var data: Dictionary = rec.get("data", {})
		check(data["story"]["hometown"] == "Chomutov" and data["story"]["past_work"] == ["it"] and (data["personality"]["aspirations"] as Array).has("napravit"), "příběh a aspirace přežily validaci")
		check(data["mind"]["traumas"] == ["vyhozeni"], "trauma uložené (témata zapnutá)")
		check(Career.track_from_story(data["story"]["past_work"]) == "office", "minulá práce určí startovní obor")
		var cd := CharacterData.new()
		cd.set_from_dict(data)
		var pub: Dictionary = cd.public_snapshot()
		var pub_text := JSON.stringify(pub)
		check(not pub.has("story") and not pub.has("mind") and not pub_text.contains("aspirations") and not pub_text.contains("vyhozeni") and not pub_text.contains("Chomutov"), "veřejný snapshot neobsahuje příběh, aspirace ani traumata")
	# vypnutá témata: nic se nenabízí a validátor případné traumata zahodí
	settings.set_value("mental_health", "off", false)
	var cp2 = Creator.new()
	cp2.main = world
	world.hud.add_child(cp2)
	await get_tree().process_frame
	var story2 = cp2.get("_story")
	check(not (story2.get_node("TraumaToggle") as Button).visible and (story2.get_node("TraumaOff") as Label).visible, "nová tvorba při vypnutých tématech traumata nenabízí")
	var s2 = cp2.get("_session")
	var forged: Dictionary = s2.draft()
	forged["identity"]["first_name"] = "Ondra"
	forged["identity"]["last_name"] = "Bezpříběhu"
	forged["mind"]["traumas"] = ["sikana"]
	s2.replace_draft(forged, "forge", "")
	cp2.call("_on_create")
	await get_tree().process_frame
	var sim2 = _find_sim_by_name(world, "Ondra Bezpříběhu")
	check(sim2 != null, "postava vznikla i bez citlivých témat")
	if sim2 != null:
		check(world.read_character_edit(String(sim2.name))["data"]["mind"]["traumas"] == [], "podvržené trauma validátor při vypnutých tématech zahodí")
	settings.set_value("mental_health", "full", false)
	world.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ úprava postavy

func _editor_flow(settings) -> void:
	section("Úprava postavy (offline) s Apply a Zpět")
	settings.set_value("mental_health", "full", false)
	var world = Main.new()
	world.net_config = {"mode": "offline", "hud": true, "camera": false, "visuals": false, "audio": false}
	add_child(world)
	await get_tree().process_frame
	var sim = world.get_selected_sim()
	check(sim != null, "vybraná postava existuje")
	if sim == null:
		return
	var key := String(sim.name)
	var original: Dictionary = world.read_character_edit(key)["data"].duplicate(true)
	var rev0: int = int(world.read_character_edit(key)["revision"])
	var button: Button = world.hud.get("_edit_button")
	button.pressed.emit()
	await get_tree().process_frame
	var editor = world.hud.get("_character_editor")
	check(editor != null and is_instance_valid(editor), "editor je otevřený")
	if editor == null:
		return
	var story = editor.get("_story")
	var session = editor.get("_session")
	check(story != null, "editor má sekci Povaha a příběh")
	var asp_id := "pratele"
	if (original["personality"].get("aspirations", []) as Array).has(asp_id):
		asp_id = "tvorba"
	var cb: CheckBox = story.find_child("Aspiration_" + asp_id, true, false)
	if cb.disabled:
		# plné aspirace – nejdřív jednu odebrat
		for id in original["personality"]["aspirations"]:
			(story.find_child("Aspiration_" + String(id), true, false) as CheckBox).button_pressed = false
			break
	cb.button_pressed = true
	check(session.is_dirty() and (session.draft()["personality"]["aspirations"] as Array).has(asp_id), "změna aspirace je v konceptu")
	check(world.read_character_edit(key)["data"] == original, "živá postava se do Apply nemění")
	# rys s posuvníky
	var levels: Dictionary = session.draft()["personality"].get("trait_levels", {})
	var target := ""
	for id in Schema.TRAIT_COST:
		if SE.trait_state(session.draft()["personality"].get("traits", []), String(id)) == "available":
			target = String(id)
			break
	if target != "":
		(story.find_child("TraitPreset_" + target, true, false) as CheckBox).button_pressed = true
		if not levels.is_empty():
			var sl = editor.get("_sliders")
			check(float(sl.character.personality["trait_levels"][target]) >= SE.LEVEL_ON, "editor: posuvník rysu se srovnal s předvolbou")
	var shortcut := InputEventKey.new()
	shortcut.pressed = true
	shortcut.ctrl_pressed = true
	shortcut.keycode = KEY_Z
	editor._unhandled_key_input(shortcut)
	if target != "":
		check(not (session.draft()["personality"]["traits"] as Array).has(target) and not (story.find_child("TraitPreset_" + target, true, false) as CheckBox).button_pressed, "Ctrl+Z vrátí rys v konceptu i v UI")
	shortcut.keycode = KEY_Y
	editor._unhandled_key_input(shortcut)
	editor.call("_on_apply")
	await get_tree().process_frame
	var after: Dictionary = world.read_character_edit(key)
	check(after["ok"] and int(after["revision"]) > rev0, "Apply zapíše změnu (nová revize)")
	check((after["data"]["personality"]["aspirations"] as Array).has(asp_id), "aspirace je u živé postavy")
	if target != "":
		check((after["data"]["personality"]["traits"] as Array).has(target), "rys je u živé postavy")
	world.queue_free()
	await get_tree().process_frame
