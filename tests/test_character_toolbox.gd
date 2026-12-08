extends "res://tests/test_base.gd"
## C6c – náhodná postava se zámky, neutrální předvolby a šablony z UI (soubor + sdílecí kód).
## Ověřuje: předvolby mění jen svá pole a nejsou rodové ani etnické; zámky drží přes 500 seedů a výsledek
## projde striktním validátorem; rozložení je věrohodné (výška, odstín kůže, účesy) a vzhled nezávisí na identitě;
## „mind“ se náhodou nikdy nemění; šablona „Jen vzhled“ neobsahuje soukromé údaje, „Celá postava“ respektuje
## nastavení obsahu, uid se nesdílí; podvržené/poškozené kódy se odmítnou, nebezpečné znaky ve jménu se opraví;
## UI v tvorbě (náhoda, Zpět, předvolby v záložkách, kód a soubor tam a zpět, 320 px) a v úpravě postavy
## (identita chráněná, Použít, hradlo úprav); sbalení detailů náhledu na úzkém okně; výkon.

const Main := preload("res://main.gd")
const Assets := preload("res://scripts/assets/asset_library.gd")
const Creator := preload("res://scripts/ui/character_creator_panel.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const Presets := preload("res://scripts/character/character_presets.gd")
const Codec := preload("res://scripts/character/character_codec.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")

const TEST_TEMPLATE := "zz_test_c6c_sablona"


func _ready() -> void:
	watchdog_seconds = 300.0
	run.call_deferred()


func run() -> void:
	get_node("/root/GameClock").running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	Assets.enabled = false
	_presets()
	_random_locks()
	_templates()
	await _creator_ui(settings)
	await _editor_ui(settings)
	_cleanup_files()
	settings.reset()
	finish("test_character_toolbox")


func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


func _base() -> Dictionary:
	var d: Dictionary = Schema.defaults()
	d["v"] = Schema.VERSION
	d["uid"] = CharacterData.new_uid()
	d = Presets.randomize(d, [], 1)
	d["mind"]["predispositions"] = {"anxiety": 0.5}
	d["mind"]["traumas"] = [String(Schema.TRAUMAS.keys()[0])]
	d["story"]["backstory"] = "Vyrůstala jsem u babičky."
	return d


func _without(d: Dictionary, group: String, fields: Array) -> Dictionary:
	var c := d.duplicate(true)
	for k in fields:
		(c[group] as Dictionary).erase(k)
	return c


# ------------------------------------------------------------------ předvolby

func _presets() -> void:
	section("Neutrální předvolby stavby a obličeje")
	var base := _base()
	var only_body := true
	var in_range := true
	for id in Presets.BODY_PRESETS:
		var d := Presets.apply_body_preset(base, String(id))
		only_body = only_body and _without(d, "body", Presets.BODY_FIELDS) == _without(base, "body", Presets.BODY_FIELDS)
		for k in Presets.BODY_FIELDS:
			var spec: Array = Schema.fields("body")[k]
			in_range = in_range and float(d["body"][k]) >= float(spec[1]) and float(d["body"][k]) <= float(spec[2])
	check(only_body, "předvolby stavby mění jen kostru/svaly/tuk/ramena/pas (výška, prsa, boky, identita beze změny)")
	check(in_range, "hodnoty předvoleb stavby jsou v rozsahu schématu")
	check(not Presets.BODY_FIELDS.has("height_cm") and not Presets.BODY_FIELDS.has("bust") and not Presets.BODY_FIELDS.has("hips"), "stavba nesahá na výšku, prsa ani boky")
	var only_face := true
	for id in Presets.FACE_PRESETS:
		var d := Presets.apply_face_preset(base, String(id))
		only_face = only_face and _without(d, "face", Presets.FACE_FIELDS) == _without(base, "face", Presets.FACE_FIELDS)
	check(only_face, "předvolby obličeje mění jen obrys hlavy")
	var forbidden_face := false
	for k in Presets.FACE_FIELDS:
		for bad in ["nose", "eye", "lip", "lid", "mouth", "philtrum"]:
			forbidden_face = forbidden_face or String(k).contains(bad)
	check(not forbidden_face, "předvolby obličeje nikdy nemění nos, oči, víčka ani rty")
	var neutral := Presets.apply_face_preset(base, "neutralni")
	var zero := true
	for k in Presets.FACE_FIELDS:
		zero = zero and is_equal_approx(float(neutral["face"][k]), 0.0)
	check(zero, "neutrální obrys vrátí obrysová pole na 0")
	var words := ["žen", "muž", "mužn", "ženstv", "asij", "afri", "evrop", "slovan", "romsk", "arab", "kavkaz", "orient", "exot"]
	var clean := true
	var hit := ""
	for cat in [Presets.BODY_PRESETS, Presets.FACE_PRESETS]:
		for id in cat:
			var lab := String(cat[id]["label"]).to_lower() + " " + String(id)
			for w in words:
				if lab.contains(w):
					clean = false
					hit = lab
	check(clean, "názvy předvoleb nejsou rodové ani etnické", hit)
	check(Presets.apply_body_preset(base, "neexistuje").is_empty() and Presets.apply_face_preset(base, "").is_empty() and Presets.apply_body_preset({}, "drobna").is_empty(), "neznámá předvolba nebo prázdný koncept nic nezmění")


# ------------------------------------------------------------------ náhoda se zámky

func _random_locks() -> void:
	section("Náhoda se zámky – 500 seedů")
	var base := _base()
	var locks := ["face", "skin.tone", "identity.name", "body.age"]
	var held := true
	var mind_kept := true
	var valid := true
	var why := ""
	var heights: Array = []
	var styles := {}
	var h_by_gender := {"muz": [], "zena": []}
	var t0 := Time.get_ticks_usec()
	for s in 500:
		var d := Presets.randomize(base, locks, 1000 + s)
		if d["face"] != base["face"] or d["skin"]["tone"] != base["skin"]["tone"] or d["identity"]["first_name"] != base["identity"]["first_name"] \
				or d["identity"]["last_name"] != base["identity"]["last_name"] or d["body"]["age"] != base["body"]["age"] \
				or d["uid"] != base["uid"] or d["v"] != base["v"]:
			held = false
			why = "seed %d" % (1000 + s)
		if d["mind"] != base["mind"]:
			mind_kept = false
		var r := Validator.validate(d, {"mode": "strict", "mental_health": "full"})
		if not r["ok"] and valid:
			valid = false
			why = str(r["errors"].slice(0, 3))
		heights.append(float(d["body"]["height_cm"]))
		styles[String(d["hair"]["style"])] = true
		var gi := String(d["identity"]["gender_identity"])
		if h_by_gender.has(gi):
			h_by_gender[gi].append(float(d["body"]["height_cm"]))
	var per_ms := float(Time.get_ticks_usec() - t0) / 500.0 / 1000.0
	check(held, "zámky (obličej, odstín kůže, jméno, věk) + uid a verze drží ve všech 500 seedech", why)
	check(mind_kept, "soukromé „mind“ (predispozice, traumata) se náhodou nikdy nemění")
	check(valid, "každá náhodná postava projde striktním validátorem", why)
	var mean := 0.0
	for h in heights:
		mean += h
	mean /= heights.size()
	var sd := 0.0
	for h in heights:
		sd += (h - mean) * (h - mean)
	sd = sqrt(sd / heights.size())
	check(mean > 165.0 and mean < 177.0 and sd > 6.0 and sd < 13.0, "výška má věrohodné rozložení (průměr %.1f cm, sd %.1f)" % [mean, sd])
	check(styles.size() >= 8, "účesy jsou pestré (%d různých)" % styles.size())
	var mf := _avg(h_by_gender["muz"])
	var mz := _avg(h_by_gender["zena"])
	check(h_by_gender["muz"].size() > 100 and h_by_gender["zena"].size() > 100 and absf(mf - mz) < 3.0, "výška nezávisí na genderové identitě (%.1f vs %.1f cm)" % [mf, mz])
	# odstín kůže bez zámku: rovnoměrně přes celé spektrum
	var q := [0, 0, 0, 0]
	for s in 400:
		var d := Presets.randomize(base, [], 5000 + s)
		q[clampi(int(float(d["skin"]["tone"]) * 4.0), 0, 3)] += 1
	var even := true
	for c in q:
		even = even and c > 60 and c < 140
	check(even, "odstín kůže bez zámku pokrývá celé spektrum rovnoměrně", str(q))
	var a := Presets.randomize(base, ["hair"], 77)
	var b := Presets.randomize(base, ["hair"], 77)
	check(a == b and a["hair"] == base["hair"], "stejný seed → stejná postava; zámek skupiny drží celou skupinu")
	check(Validator.validate(a, {"mode": "strict", "mental_health": "full"})["data"] == a, "výstup náhody je kanonický (kvantizace, novější pole) – stejný na všech peerech i v kódu")
	var look := Presets.randomize(base, [], 78, [], true)
	check(look["identity"] == base["identity"] and look["personality"] == base["personality"] and look["story"] == base["story"] and look["body"] != base["body"], "„Náhodný jen vzhled“ nechá identitu, povahu a příběh")
	var sexual := base.duplicate(true)
	sexual["identity"]["sexual_attracted_to"] = ["nebinarni"]
	sexual["identity"]["libido"] = 0.9
	var prot := Presets.randomize(sexual, [], 79, ["identity"])
	check(prot["identity"] == sexual["identity"], "chráněná identita (úprava postavy) zůstane celá včetně soukromé sexuality")
	check(per_ms < 20.0, "náhoda + striktní validace %.2f ms na postavu (< 20 ms)" % per_ms)
	check(Presets.expand_locks(["identity.name", "neexistuje", "body"]) == ["identity.first_name", "identity.last_name", "body", "mind"], "neznámé zámky se zahodí, jméno = obě jména, mind vždy")


func _avg(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for x in a:
		s += float(x)
	return s / a.size()


# ------------------------------------------------------------------ šablony a kódy

func _templates() -> void:
	section("Šablony a sdílecí kód (logika)")
	var base := _base()
	var defs: Dictionary = Schema.defaults()
	var look := Presets.export_template(base, "look", "full")
	check(look["identity"] == defs["identity"] and look["story"] == defs["story"] and look["mind"] == defs["mind"] and look["personality"] == defs["personality"], "„Jen vzhled“ neobsahuje jméno, identitu, povahu, příběh ani duševní zdraví")
	check(look["face"] == base["face"] and look["voice"] == base["voice"] and look["clothing"] == base["clothing"], "„Jen vzhled“ obsahuje vzhled, hlas a oblečení")
	check(look["uid"] == Presets.TEMPLATE_UID and Presets.export_template(base, "full", "full")["uid"] == Presets.TEMPLATE_UID, "skutečné uid se do šablony nikdy nedostane")
	check(Presets.export_template(base, "full", "full")["mind"] == defs["mind"], "„Celá postava“ bez výslovné volby mind NEobsahuje")
	check(Presets.export_template(base, "full", "full", true)["mind"] == base["mind"], "„Celá postava“ + zaškrtnuté duševní zdraví mind obsahuje")
	check(Presets.export_template(base, "look", "full", true)["mind"] == defs["mind"], "„Jen vzhled“ mind nikdy neobsahuje, ani se zaškrtnutím")
	check(Presets.export_template(base, "full", "off", true)["mind"] == defs["mind"], "„Celá postava“ při vypnutých tématech mind vynechá i se zaškrtnutím")
	var other := Presets.randomize(base, [], 4242)
	var code := Codec.encode_code(look)
	var dec := Presets.decode(code, "full")
	check(dec["ok"], "kód „Jen vzhled“ se dekóduje", str(dec.get("errors", "")))
	var merged := Presets.merge_template(other, dec["data"], "look")
	var look_same := true
	for g in Presets.LOOK_GROUPS:
		look_same = look_same and merged[g] == base[g]
	check(look_same and merged["identity"] == other["identity"] and merged["uid"] == other["uid"] and merged["mind"] == other["mind"], "import vzhledu převezme vzhled, identitu/uid/mind cíle nechá")
	var full_code := Codec.encode_code(Presets.export_template(base, "full", "full", true))
	var full_dec := Presets.decode(full_code, "full")
	check(Presets.merge_template(other, full_dec["data"], "full")["mind"] == other["mind"] and Presets.merge_template(other, full_dec["data"], "full", [], true)["mind"] == base["mind"], "cizí mind se převezme jen na výslovnou volbu, jinak zůstane vlastní")
	var dec_off := Presets.decode(full_code, "off")
	var merged_off := Presets.merge_template(other, dec_off["data"], "full", [], true)
	check(dec_off["ok"] and merged_off["mind"] == defs["mind"] and merged_off["identity"]["first_name"] == base["identity"]["first_name"], "import celé postavy při vypnutých tématech zahodí mind, zbytek převezme")
	var merged_prot := Presets.merge_template(other, Presets.decode(full_code, "full")["data"], "full", ["identity"])
	check(merged_prot["identity"] == other["identity"] and merged_prot["story"] == base["story"], "chráněná identita se ani celou šablonou nepřepíše")
	# podvržené a poškozené kódy
	var tampered := code.substr(0, 20) + ("A" if code[20] != "A" else "B") + code.substr(21)
	check(not Presets.decode(tampered, "full")["ok"], "pozměněný kód se odmítne (CRC)")
	check(not Presets.decode("LSC1.@@@.00000000", "full")["ok"] and not Presets.decode("ahoj", "full")["ok"], "nesmysl se odmítne")
	check(not Presets.decode("LSC1." + "A".repeat(Schema.MAX_CODE_LEN * 3) + ".00000000", "full")["ok"], "příliš dlouhý kód se odmítne")
	var evil := Presets.export_template(base, "full", "full")
	evil["identity"]["first_name"] = "Ev" + char(0x202e) + "il" + char(1)
	evil["body"]["height_cm"] = 999.0
	evil["face"]["jaw_width"] = NAN
	evil["hacker"] = {"x": 1}
	var ev := Presets.decode(Codec.encode_code(evil), "full")
	var safe: bool = ev["ok"] and not String(ev["data"]["identity"]["first_name"]).contains(char(0x202e)) and not String(ev["data"]["identity"]["first_name"]).contains(char(1)) \
		and float(ev["data"]["body"]["height_cm"]) <= 205.0 and not ev["data"].has("hacker")
	check(safe, "podvržené hodnoty (bidi/řídicí znaky, výška 999, neznámá skupina) se opraví", str(ev.get("data", {}).get("identity", {}).get("first_name", "")))
	# 300 náhodně rozbitých kódů nikdy nespadne a výsledek je vždy validní
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var robust := true
	for i in 300:
		var c := code
		var pos := rng.randi_range(5, c.length() - 1)
		c = c.substr(0, pos) + char(rng.randi_range(33, 126)) + c.substr(pos + 1)
		var r := Presets.decode(c, "full")
		if r["ok"] and not Validator.validate(r["data"], {"mode": "repair"})["ok"]:
			robust = false
	check(robust, "fuzz 300 rozbitých kódů: nic nespadne, přijaté je validní")
	check(Presets.template_file_name("Moje Šablona!!") == "moje_sablona.json" and Presets.template_file_name("../../etc") == "etc.json" and Presets.template_file_name("  ") == "", "název souboru šablony se zbaví diakritiky a cest")
	check(not Presets.load_template_file("res://project.godot", "full")["ok"] and not Presets.load_template_file(Codec.DIR + "../x.json", "full")["ok"], "šablona mimo složku šablon se nenačte")


# ------------------------------------------------------------------ UI: tvorba postavy

func _creator_ui(settings) -> void:
	section("UI tvorby postavy")
	settings.set_value("mental_health", "full", false)
	var cp = Creator.new()
	add_child(cp)
	await _frames(3)
	var tb = cp.get("_toolbox")
	var shell = cp.get("_shell")
	check(tb != null and not tb.expanded(), "nástroje jsou v tvorbě a začínají sbalené")
	if tb == null:
		cp.queue_free()
		return
	(tb.find_child("ToolboxToggle", true, false) as Button).toggled.emit(true)
	check(tb.expanded(), "přepínač nástroje rozbalí")
	var bp: OptionButton = cp.find_child("BodyPreset", true, false)
	var fp: OptionButton = cp.find_child("FacePreset", true, false)
	check(bp != null and fp != null and shell.tab_of(bp) == "body" and shell.tab_of(fp) == "face", "předvolby jsou v záložkách Tělo a Obličej")
	var session = cp.get("_session")
	var before: Dictionary = session.draft()
	tb.set_lock("face", true)
	tb.next_seed = 42
	var t0 := Time.get_ticks_usec()
	(tb.find_child("RandomCharacter", true, false) as Button).pressed.emit()
	var ui_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var after: Dictionary = session.draft()
	check(after["face"] == before["face"] and after["body"] != before["body"] and after["uid"] == before["uid"], "tlačítko Náhodná postava: obličej zamčený, zbytek nový, uid stejné")
	check(tb.last_seed == 42 and tb.status_text().contains("42"), "stav ukazuje číslo losu (reprodukovatelné)")
	check(Validator.validate(after, {"mode": "strict", "mental_health": "full"})["ok"], "vylosovaný koncept projde striktní validací (Vytvořit ho přijme)")
	print("    (náhoda v UI včetně překreslení náhledu: %.1f ms)" % ui_ms)
	cp.call("_on_undo")
	check(session.draft() == before, "Zpět vrátí celou předchozí postavu jedním krokem")
	cp.call("_on_redo")
	tb.set_lock("face", false)
	# předvolba z rozbalovací nabídky
	var height_before := float(session.draft()["body"]["height_cm"])
	var idx := -1
	for i in bp.item_count:
		if String(bp.get_item_metadata(i)) == "atleticka":
			idx = i
	bp.item_selected.emit(idx)
	var dr: Dictionary = session.draft()
	check(is_equal_approx(float(dr["body"]["muscle"]), 0.78) and is_equal_approx(float(dr["body"]["height_cm"]), height_before) and bp.selected == 0, "předvolba Atletická změní stavbu, výšku ne; nabídka se vrátí na „vyber“")
	# sdílecí kód tam a zpět (jen vzhled)
	tb.set_scope("look")
	(tb.find_child("MakeCode", true, false) as Button).pressed.emit()
	var code: String = tb.code_text()
	var coded: Dictionary = session.draft()
	check(code.begins_with("LSC1.") and code.length() <= Schema.MAX_CODE_LEN, "Vytvořit kód dá sdílecí kód (%d znaků)" % code.length())
	tb.next_seed = 43
	tb.randomize_character()
	var name_now := String(session.draft()["identity"]["first_name"])
	(tb.find_child("ImportCode", true, false) as Button).pressed.emit()
	var back: Dictionary = session.draft()
	var same := true
	for g in ["body", "face", "skin", "hair", "eyes", "voice"]:
		same = same and _approx_group(back[g], coded[g])
	check(same and String(back["identity"]["first_name"]) == name_now, "Načíst z kódu vrátí vzhled, jméno nechá (rozsah Jen vzhled)")
	# celá postava
	tb.set_scope("full")
	var full_code: String = tb.make_code()
	var full_src: Dictionary = session.draft()
	tb.next_seed = 44
	tb.randomize_character()
	check(tb.import_code(full_code) and String(session.draft()["identity"]["first_name"]) == String(full_src["identity"]["first_name"]) and session.draft()["story"] == full_src["story"], "rozsah Celá postava převezme i jméno a příběh")
	check(not tb.import_code("LSC1.xyz.12345678") and tb.status_text().begins_with("Nelze načíst"), "vadný kód: srozumitelná hláška, koncept beze změny")
	# soubor
	tb.set_scope("look")
	var saved: Dictionary = session.draft()
	check(tb.save_template("ZZ test C6c šablona"), "šablona se uloží do souboru", tb.status_text())
	var path := Codec.DIR + TEST_TEMPLATE + ".json"
	var listed := false
	var lst: OptionButton = tb.find_child("TemplateList", true, false)
	for i in lst.item_count:
		listed = listed or String(lst.get_item_metadata(i)) == path
	check(FileAccess.file_exists(path) and listed, "soubor existuje a je v seznamu šablon")
	var txt := FileAccess.get_file_as_string(path)
	check(not txt.contains(String(saved["uid"])) and not txt.contains(String(saved["identity"]["first_name"])), "soubor „Jen vzhled“ neobsahuje uid ani jméno")
	tb.next_seed = 45
	tb.randomize_character()
	(tb.find_child("LoadTemplate", true, false) as Button).pressed.emit()
	check(_approx_group(session.draft()["face"], saved["face"]) and _approx_group(session.draft()["body"], saved["body"]), "Načíst šablonu vrátí uložený vzhled")
	# nastavení obsahu
	settings.set_value("mental_health", "off", false)
	tb.set_scope("full")
	check((tb.find_child("TemplateScopeHint", true, false) as Label).text.contains("nezahrne"), "při vypnutých tématech nápověda říká, že duševní zdraví se nezahrne")
	var dm: Dictionary = session.draft()
	dm["mind"]["predispositions"] = {"depression": 0.6}
	session.replace_draft(dm, "test")
	check(not (tb.find_child("TemplateIncludeMind", true, false) as CheckBox).visible, "při vypnutých tématech se volba duševního zdraví vůbec nenabízí")
	tb.set_include_mind(true)
	var off_code: String = tb.make_code()
	check(Codec.decode_code(off_code, {"mode": "repair"})["data"]["mind"] == Schema.defaults()["mind"], "kód při vypnutých tématech neobsahuje predispozice")
	settings.set_value("mental_health", "full", false)
	tb.set_scope("full")
	check((tb.find_child("TemplateIncludeMind", true, false) as CheckBox).visible, "při zapnutých tématech je volba duševního zdraví vidět (jen u Celé postavy)")
	check(Codec.decode_code(tb.make_code(), {"mode": "repair"})["data"]["mind"]["predispositions"] == {"depression": 0.6}, "se zaškrtnutím kód predispozice obsahuje")
	tb.set_include_mind(false)
	check(Codec.decode_code(tb.make_code(), {"mode": "repair"})["data"]["mind"] == Schema.defaults()["mind"], "bez zaškrtnutí kód predispozice neobsahuje")
	tb.set_scope("look")
	check(not (tb.find_child("TemplateIncludeMind", true, false) as CheckBox).visible, "u Jen vzhled se volba nenabízí")
	# hradlo
	tb.set_editable(false)
	var locked_draft: Dictionary = session.draft()
	check(not tb.randomize_character() and not tb.import_code(code) and session.draft() == locked_draft, "zakázané nástroje nic nezmění")
	tb.set_editable(true)
	# 320 px
	get_viewport().size = Vector2i(320, 600)
	await _frames(4)
	var w: float = tb.get_combined_minimum_size().x
	check(w <= 320.0, "rozbalené nástroje se vejdou na 320 px (min. šířka %.0f)" % w)
	var pv = cp.get("_visual_preview")
	get_viewport().size = Vector2i(1600, 900)
	await _frames(3)
	check(not pv.detail_expanded(), "ruce/prsty/anatomie náhledu jsou ve výchozím stavu sbalené (editor se vejde na 1280×900)")
	pv.call("_set_detail_expanded", true)
	get_viewport().size = Vector2i(320, 600)
	await _frames(4)
	check(not pv.detail_expanded(), "na úzkém okně se rozbalené detaily samy sbalí")
	get_viewport().size = Vector2i(1600, 900)
	await _frames(4)
	check(not pv.detail_expanded(), "na širokém okně se samy nerozbalí")
	(pv.find_child("DetailToolsToggle", true, false) as Button).toggled.emit(true)
	get_viewport().size = Vector2i(320, 600)
	await _frames(4)
	check(pv.detail_expanded() and pv.find_child("AnatomyViewPicker", true, false).is_visible_in_tree(), "volba hráče (rozbalit) má přednost před automatikou")
	get_viewport().size = Vector2i(1600, 900)
	await _frames(2)
	cp.queue_free()
	await _frames(2)


func _approx_group(a: Dictionary, b: Dictionary) -> bool:
	for k in b:
		if not a.has(k):
			return false
		var x = a[k]
		var y = b[k]
		if (typeof(x) == TYPE_FLOAT or typeof(x) == TYPE_INT) and (typeof(y) == TYPE_FLOAT or typeof(y) == TYPE_INT):
			if absf(float(x) - float(y)) > 0.0011:
				return false
		elif x != y:
			return false
	return true


# ------------------------------------------------------------------ UI: úprava postavy

func _editor_ui(settings) -> void:
	section("UI úpravy postavy (offline): identita chráněná")
	var world = Main.new()
	world.net_config = {"mode": "offline", "hud": true, "camera": false, "visuals": false, "audio": false}
	add_child(world)
	await _frames(2)
	var sim = world.get_selected_sim()
	if not check(sim != null, "vybraná postava existuje"):
		world.queue_free()
		return
	var key := String(sim.name)
	(world.hud.get("_edit_button") as Button).pressed.emit()
	await _frames(3)
	var editor = world.hud.get("_character_editor")
	if not check(editor != null and is_instance_valid(editor), "editor je otevřený"):
		world.queue_free()
		return
	var tb = editor.get("_toolbox")
	var lock_id: CheckBox = tb.find_child("Lock_identity", true, false)
	check(lock_id != null and lock_id.disabled and lock_id.button_pressed, "zámek identity je v úpravě natrvalo zapnutý")
	var live: Dictionary = world.read_character_edit(key)["data"]
	tb.next_seed = 99
	check(tb.randomize_character(), "náhoda v úpravě funguje")
	var dr: Dictionary = editor.get("_session").draft()
	check(dr["identity"] == live["identity"] and dr["mind"] == live["mind"] and dr["body"] != live["body"], "identita a mind zůstaly, vzhled se změnil")
	check(world.read_character_edit(key)["data"]["body"] == live["body"], "živá postava se do Použít nemění")
	editor.call("_on_apply")
	await _frames(2)
	var applied: Dictionary = world.read_character_edit(key)["data"]
	check(_approx_group(applied["body"], dr["body"]) and applied["identity"] == live["identity"], "Použít převezme náhodný vzhled, identitu ne")
	# cizí celá šablona: jméno se nepřevezme
	var foreign := Presets.randomize(live, [], 1234)
	foreign["identity"]["first_name"] = "Cizinec"
	tb.set_scope("full")
	check(tb.import_code(Codec.encode_code(Presets.export_template(foreign, "full", "full"))) and String(editor.get("_session").draft()["identity"]["first_name"]) == String(live["identity"]["first_name"]) and tb.status_text().contains("Identita"), "celá cizí šablona v úpravě nezmění jméno a řekne to")
	tb.set_editable(false)
	check(not tb.randomize_character(), "hradlo úprav (server / čekání) náhodu zablokuje")
	editor.call("_on_cancel")
	await _frames(2)
	world.queue_free()
	await _frames(2)


func _cleanup_files() -> void:
	var p := Codec.DIR + TEST_TEMPLATE + ".json"
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	check(not FileAccess.file_exists(p), "testovací šablona uklizena")
