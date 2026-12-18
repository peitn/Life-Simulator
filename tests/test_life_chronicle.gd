extends "res://tests/test_base.gd"
## LifeChronicle + DiaryWriter: kronika života a deník postavy ((g) emergentní příběhy, 12. 12. 2026).
## Jednotky: klasifikace (vzorky + VŠECHNY šablony remember() ve zdrojácích), záznam (slučování, strop dne,
## prořez, tajemství, jizva, čištění textu), oblouky a kapitoly (narůstá → krize → řeší se → vyřešeno / jizva /
## vyšumělo, idempotentní den), deník (styl podle stavu, determinismus, citlivé jen pocitem, prázdný den,
## konec kapitoly, rod), striktní snímek + JSON + fuzz, soukromý balík pro HUD (sanitize/render).
## Scéna se skutečným světem: vzpomínka → kronika, činnosti (s obsahovým nastavením), skutečné dokončení akce
## „Píše si deník“, dodatek, net_detail/hud_info, nic ve veřejných vlastnostech, save/load, výkon.
## Spuštění: godot_run scene=res://tests/test_life_chronicle.tscn
const LC := preload("res://scripts/sim/life_chronicle.gd")
const DW := preload("res://scripts/sim/diary_writer.gd")
const Grammar := preload("res://scripts/core/grammar_cs.gd")
const Main := preload("res://main.gd")
const ActionLib := preload("res://scripts/sim/action_library.gd")
var clock: Node
var settings: Node


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_classify()
	_units_templates()
	_units_record()
	_units_arcs()
	_units_diary()
	_units_snapshot()
	_units_payload()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_life_chronicle")


# ------------------------------------------------------------------ klasifikace
func _units_classify() -> void:
	section("Klasifikace vzorků")
	var samples := [
		["Dostali jsme výzvu k vystěhování.", "eviction"],
		["Půjčila jsem si od lichváře. Doma o tom nikdo neví.", "debt"],
		["Splatil jsem lichváře.", "debt_paid"],
		["Jana mi přiznala, že dluží lichváři.", "betrayed_money"],
		["Petr potají prosázel 4 000 Kč z našich peněz.", "betrayed_money"],
		["Doma se provalilo, kolik jsem prosázela.", "gambling"],
		["Po skončení vyloučení jsem zase vsadil.", "relapse"],
		["Nechala jsem se zapsat do rejstříku vyloučených ze sázení.", "gambling_stop"],
		["Mám záznam v rejstříku.", "police"],
		["Na úřadu práce zjistili, že dělám načerno. Vzali mi podporu a dostal jsem pokutu.", "police"],
		["Porušil jsem slib a zase jsem se do kšeftů pustil.", "hustle_relapse"],
		["Vyhodili mě z práce.", "job_loss"],
		["Povýšili mě: vedoucí směny.", "promotion"],
		["Prohrála jsem souboj o povýšení (Karel).", "work_setback"],
		["Karel se se mnou rozešel", "breakup"],
		["Rozešla jsem se – Karel Novák", "breakup"],
		["Rozešel jsem se – Karla Nová", "breakup"],
		["Karel mě podvedl", "cheated_on"],
		["Začali jsme spolu chodit – Eva Malá", "romance"],
		["Coming out – Eva (orientace): odmítla mě.", "rejected"],
		["Coming out – Eva (orientace): vzala to dobře.", "accepted"],
		["Coming out – Eva (orientace): potřebuje čas.", "coming_out"],
		["Eva mi řekla, kdo je (orientace). Řekl jsem, že to nechci slyšet.", "heard_identity"],
		["Eva to o mně řekla dál bez mého svolení – Jan (orientace).", "outed"],
		["Řekla jsem dál, co jsem doslechla – o kom: Eva, komu: Jan.", "told_secret"],
		["Drb od: Eva – Petr prý prosází výplatu", "gossip"],
		["Slyšel jsem drb, že Eva prosází peníze. Tak jsem se podíval do účtů.", "gossip"],
		["Eva mi řekla, že chodí na terapii. Jsem rád, že to řeší.", "someone_struggles"],
		["Řekla jsem doma, že chodím na terapii.", "care"],
		["Skončila jsem s terapií po pár sezeních.", "care_drop"],
		["Skončil jsem u terapeuta, který mi neseděl.", "care_drop"],
		["Lék mi neseděl, psychiatr ho změnil.", "meds_trouble"],
		["Vzala jsem si prášek na zklidnění po pití. Bylo mi hodně zle.", "substance"],
		["Eva mi řekla, ať se seberu. Příště radši budu dělat, že je všechno dobrý.", "stigma"],
		["Eva si všimla, že je mi zle. Neptala se proč, jen tu byla.", "support"],
		["Panická ataka. Myslela jsem, že umřu.", "panic"],
		["Eva mi pomohla při panické atace", "support"],
		["Eva odmítla moji omluvu", "conflict"],
		["Pohádal se – Eva Malá", "conflict"],
		["Usmířila jsem se – Eva Malá", "reconcile"],
		["Vztah se zhoršil: Eva je teď moje nepřítelkyně", "rel_down"],
		["Tohle (násilí doma) se mě hluboko dotklo. Asi si to ponesu.", "trauma"],
		["Uvařila si výborné jídlo", "good_moment"],
		["Úplně obyčejná věta bez ničeho.", "misc"],
		["Zase jsem se přejídala a pak se nenáviděla.", "sensitive"],
		["Celý den jsem nejedl, abych zhubnul.", "sensitive"],
	]
	var bad: PackedStringArray = []
	for s in samples:
		var k := LC.classify(String(s[0]))
		if k != String(s[1]):
			bad.append("%s → %s (čekám %s)" % [s[0], k, s[1]])
	check(bad.is_empty(), "%d vzorků zařazeno správně" % samples.size(), "; ".join(bad))
	bad.clear()
	for k in LC.KINDS:
		var info: Dictionary = LC.KINDS[k]
		if not LC.THEMES.has(String(info["t"])) or float(info["w"]) <= 0.0 or float(info["w"]) > 1.0:
			bad.append(k)
	for r in LC.RULES:
		if not LC.KINDS.has(String(r[1])):
			bad.append("pravidlo → " + String(r[1]))
	check(bad.is_empty(), "každý druh má téma a váhu, každé pravidlo vede na známý druh", "; ".join(bad))
	bad.clear()
	for k in LC.KINDS:
		# Citlivé události se nikdy necitují ani nekomentují – mají jen SENSITIVE_LINE.
		if k != "sensitive" and not DW.REFLECT.has(k):
			bad.append(k)
	check(bad.is_empty(), "deník má reakci na každý druh události", "; ".join(bad))


## Projde zdrojáky: první řetězec za remember( na řádku (šablona) → nesmí skončit v „misc“ bez důvodu.
func _units_templates() -> void:
	section("Všechny šablony remember() ve zdrojácích")
	var files: Array = ["res://main.gd"]
	var stack: Array = ["res://scripts/"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for sub in d.get_directories():
			stack.append(dir + sub + "/")
		for f in d.get_files():
			if f.ends_with(".gd"):
				files.append(dir + f)
	var re_call := RegEx.new()
	re_call.compile("remember\\(")
	var re_str := RegEx.new()
	re_str.compile("\"((?:[^\"\\\\]|\\\\.)*)\"")
	var total := 0
	var misc: PackedStringArray = []
	var dynamic := 0
	for path in files:
		if String(path).ends_with("life_chronicle.gd") or String(path).ends_with("diary_writer.gd"):
			continue
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var line: String = lines[i]
			var m := re_call.search(line)
			if m == null or line.strip_edges().begins_with("#") or line.find("func remember") >= 0:
				continue
			var rest := line.substr(m.get_end())
			# Šablona může pokračovat na dalším řádku (s.gendered(… %\n …)).
			var sm := re_str.search(rest)
			if sm == null and i + 1 < lines.size():
				sm = re_str.search(lines[i + 1])
			if sm == null:
				dynamic += 1
				continue
			var tpl := sm.get_string(1)
			total += 1
			var sample := tpl.replace("(a)", "").replace("%s", "Eva").replace("%d", "3").replace("{g}", "")
			if sample.strip_edges() == "" or sample.strip_edges() == "Eva" or sample.strip_edges() == ".":
				dynamic += 1
				continue
			if LC.classify(sample) == "misc":
				misc.append(String(path).get_file() + ": " + tpl)
	check(total >= 100, "nalezeno dost šablon (%d, dynamických %d)" % [total, dynamic])
	check(misc.is_empty(), "žádná šablona nespadne do „ostatní“", " | ".join(misc))
	check(LC.classify("Půjčila jsem Mirkovi 700 Kč. Prý do týdne.") == "loan"
		and LC.classify("700 Kč, co jsem půjčila Mirkovi, už neuvidím.") == "betrayed_money",
		"půjčka štamgastovi a ztráta peněz patří do peněz, ne do neznámých událostí")
	check(LC.classify("Helena mi vyprávěla o rozvodu.") == "someone_struggles"
		and LC.classify("Přišlo mi to zprávou od Jany.") == "gossip",
		"cizí příběh se neplete s vlastním rozchodem; soukromá zpráva je vztahová událost")
	# Paměťové zážitky z akcí (ActionLibrary "memory").
	check(LC.classify("Dal si pořádný trénink") == "good_moment" and LC.classify("Uvařila si výborné jídlo") == "good_moment",
		"zážitky z akcí (trénink, jídlo) jsou dobré chvíle")


# ------------------------------------------------------------------ záznam
func _units_record() -> void:
	section("Záznam událostí")
	var c := LC.new()
	var b := c.record(3, 600, "Pohádal se – Eva Malá")
	check(String(b.get("k", "")) == "conflict" and int(b["d"]) == 3 and int(b["m"]) == 600 and int(b["n"]) == 1, "událost zapsána s druhem a časem")
	c.record(3, 620, "Pohádal se – Eva Malá")
	check(c.beats_for(3).size() == 1 and int(c.beats_for(3)[0]["n"]) == 2, "stejná událost týž den = jen počet")
	c.record(4, 620, "Pohádal se – Eva Malá")
	check(c.beats_for(4).size() == 1, "jiný den = nová událost")
	check(c.record(4, 1, "   ").is_empty() and c.record(4, 1, String.chr(0x202e) + String.chr(7)).is_empty(), "prázdný text / jen řídicí znaky: nic")
	var dirty := c.record(4, 2, "Ahoj" + String.chr(0x202e) + "světe" + String.chr(1) + "x".repeat(500))
	check(String(dirty["x"]).find(String.chr(0x202e)) < 0 and String(dirty["x"]).length() <= LC.MAX_TEXT, "bidi/řídicí znaky pryč, délka omezená")
	check(int(c.record(4, 5000, "Vyhodili mě z práce.")["m"]) == 1439 and int(c.record(4, -9, "Dal jsem výpověď.")["m"]) == 0, "minuta v mezích dne")
	var plain := LC.new().record(1, 0, "Půjčil jsem si od lichváře.")
	var secret := LC.new().record(1, 0, "Půjčil jsem si od lichváře. Doma o tom nikdo neví.")
	check(float(secret["w"]) > float(plain["w"]), "tajemství zvedne váhu (%.2f > %.2f)" % [secret["w"], plain["w"]])
	var forced := LC.new().record(1, 0, "Něco", {"kind": "panic", "w": NAN})
	check(String(forced["k"]) == "panic" and absf(float(forced["w"]) - 0.7) < 0.001, "vynucený druh; NaN váha = výchozí")
	var bogus := LC.new().record(1, 0, "Pohádal se – Eva", {"kind": "neexistuje"})
	check(String(bogus["k"]) == "conflict", "neznámý vynucený druh = klasifikace z textu")
	var cap := LC.new()
	for i in 60:
		cap.record(5, i, "Událost číslo %d" % i, {"w": 0.01 * float(i % 50)})
	cap.record(5, 99, "Vyhodili mě z práce.")
	check(cap.beats_for(5).size() == LC.MAX_BEATS_PER_DAY, "strop událostí za den (%d)" % cap.beats_for(5).size())
	var kept_heavy := false
	for x in cap.beats_for(5):
		if String(x["k"]) == "job_loss":
			kept_heavy = true
	check(kept_heavy, "při stropu se vyhazují nejlehčí, ne nejtěžší")
	var mil := LC.new()
	mil.record(1, 0, "Vyhodili mě z práce.")
	mil.record(1, 1, "Pohádal se – Eva")
	check(mil.milestones.size() == 1 and String(mil.milestones[0]["k"]) == "job_loss", "milník jen z těžké události")
	for i in LC.KEEP_DAYS + 2:
		mil.new_day(2 + i)
	check(mil.beats_for(1).is_empty() and mil.milestones.size() == 1, "staré události se prořežou, milníky zůstanou")
	var sens := LC.new().record(1, 0, "cokoli", {"sensitive": true})
	check(bool(sens["s"]), "citlivá událost je označená")
	var net := LC.new()
	var auto := net.record(1, 0, "Celý den jsem nejedl, abych zhubnul.")
	check(bool(auto["s"]) and String(auto["k"]) == "sensitive", "pojistka: text o jídle/ubližování se označí jako citlivý i bez příznaku")
	var txt := DW.compose(net, 1, {}, {"seed": 1, "allow_sensitive": true})
	check(txt.find("nejedl") < 0 and txt.find("zhubn") < 0, "a deník ho necituje ani při povoleném tématu")


# ------------------------------------------------------------------ oblouky
func _units_arcs() -> void:
	section("Oblouky a kapitoly")
	var c := LC.new()
	c.new_day(1)
	c.record(1, 0, "Vzal jsem si půjčku v bance.")
	check(c.active_arcs().is_empty(), "jedna drobnost oblouk nezaloží")
	c.new_day(2)
	c.record(2, 0, "Vzal jsem si půjčku v bance. A další.")
	c.new_day(3)
	c.record(3, 0, "Půjčil jsem si od lichváře.")
	check(String(c.arcs["money"]["st"]) == "rising", "opakované potíže: narůstá (%s, žár %.2f)" % [c.arcs["money"]["st"], c.arcs["money"]["heat"]])
	c.record(3, 10, "Nesplácel jsem a banka poslala dluh na vymáhání.")
	c.record(3, 20, "Dostali jsme výzvu k vystěhování.")
	check(String(c.arcs["money"]["st"]) == "crisis", "krize")
	var aa: Array = c.active_arcs(5)
	check(aa.size() == 1 and String(aa[0]["t"]) == "money" and int(aa[0]["days"]) == 3, "aktivní oblouk s počtem dní (%s)" % str(aa))
	c.record(4, 0, "Splatil jsem lichváře.")
	check(String(c.arcs["money"]["st"]) == "resolving" and bool(c.arcs["money"]["res"]), "řešení: řeší se")
	var heat_before := float(c.arcs["money"]["heat"])
	c.new_day(5)
	var h5 := float(c.arcs["money"]["heat"])
	c.new_day(5)
	check(absf(float(c.arcs["money"]["heat"]) - h5) < 1e-9 and h5 < heat_before, "nový den chladí, opakované volání téhož dne nic nezdvojí")
	var closed: Array = []
	for d in range(6, 14):
		closed.append_array(c.new_day(d))
	check(closed.size() == 1 and String(closed[0]["end"]) == "resolved" and String(closed[0]["t"]) == "money",
		"po klidných dnech uzavřená kapitola: vyřešeno (%s)" % str(closed))
	check(int(closed[0]["a"]) == 3 and int(closed[0]["b"]) == 4 and int(closed[0]["c"]) >= int(closed[0]["b"]) + LC.QUIET_DAYS,
		"kapitola má začátek, konec a den uzavření")
	check(c.chapters_closed_on(int(closed[0]["c"])).size() == 1, "kapitolu uzavřenou ten den lze najít")
	check(String(c.arcs["money"]["st"]) == "quiet" and c.active_arcs().is_empty(), "po kapitole klid")

	section("Jizva a návrat")
	var s := LC.new()
	s.new_day(1)
	s.record(1, 0, "Karel mě podvedl")
	check(String(s.arcs["love"]["st"]) == "crisis", "jedna těžká rána = krize hned")
	var ends: Array = []
	for d in range(2, 12):
		ends.append_array(s.new_day(d))
	check(ends.size() == 1 and String(ends[0]["end"]) == "scar" and int(s.scars.get("love", 0)) == 1, "krize bez řešení: zůstala jizva")
	var w_new := float(s.record(12, 0, "Dostal jsem košem – Eva")["w"])
	var w_ref := float(LC.new().record(12, 0, "Dostal jsem košem – Eva")["w"])
	check(w_new > w_ref, "po jizvě stejné téma bolí víc (%.2f > %.2f)" % [w_new, w_ref])
	var f := LC.new()
	f.new_day(1)
	f.record(1, 0, "Pohádal se – Eva")
	f.record(1, 1, "Urazil – Petr")
	for d in range(2, 12):
		ends = f.new_day(d)
		if not ends.is_empty():
			break
	check(ends.size() == 1 and String(ends[0]["end"]) == "faded", "narůstající bez krize a bez řešení: vyšumělo")
	var r := LC.new()
	r.new_day(1)
	r.record(1, 0, "Usmířila jsem se – Eva")
	check(not r.arcs.has("conflict") or String(r.arcs["conflict"]["st"]) == "quiet", "řešení bez problému nic nezaloží")
	var g := LC.new()
	g.record(1, 0, "Povýšili mě: šéf.")
	g.record(1, 1, "Začali jsme spolu chodit – Eva")
	check(g.active_arcs().is_empty() and g.milestones.size() == 2, "dobré věci jsou milníky, ne krize")


# ------------------------------------------------------------------ deník
func _day_chron() -> Object:
	var c := LC.new()
	c.new_day(3)
	c.record(3, 480, "Vyhodili mě z práce.")
	c.record(3, 600, "Pohádal se – Eva Malá")
	c.record(3, 700, "Dal jsem si pivo na nervy.", {"kind": "drinking"})
	c.record(3, 800, "Eva si všimla, že je mi zle. Neptala se proč, jen tu byla.")
	c.record(3, 900, "Uvařil si výborné jídlo")
	c.record(3, 950, "Drb od: Petr – Eva prý chodí s šéfem")
	return c


func _fact_lines(text: String, c) -> int:
	var n := 0
	for b in c.beats_for(3):
		if text.find(DW._sentence(String(b["x"]))) >= 0:
			n += 1
	return n


func _units_diary() -> void:
	section("Deník: styl podle stavu")
	check(DW.style_for({"stress": 80}) == "anxious" and DW.style_for({"panic": true}) == "anxious", "úzkost / panika → úzkostný zápis")
	check(DW.style_for({"low": 70}) == "flat" and DW.style_for({"anhedonia": true}) == "flat", "skleslost → plochý zápis")
	check(DW.style_for({"low": 70}, 0.0, false) != "flat" and DW.style_for({"elev": 0.8}, 0.0, false) != "elevated",
		"při vypnutých tématech duševního zdraví se styl diagnóz nepoužije")
	check(DW.style_for({"elev": 0.8}) == "elevated" and DW.style_for({"drunk": 0.6}) == "drunk", "zvýšená fáze, opilost")
	check(DW.style_for({}, 50.0) == "good" and DW.style_for({}) == "plain", "dobrý den / obyčejný den")
	check(DW.style_for({"stress": NAN, "low": "x", "elev": INF}) == "plain", "nesmysly: obyčejný den")
	var c = _day_chron()
	var plain := DW.compose(c, 3, {}, {"seed": 5})
	check(plain.begins_with("Den 3.") and plain.find("Vyhodili mě z práce.") >= 0, "zápis začíná dnem a obsahuje těžkou událost")
	check(plain == DW.compose(c, 3, {}, {"seed": 5}), "deterministický (stejné semínko = stejný text)")
	var differs := false
	for sd in 8:
		if DW.compose(c, 3, {}, {"seed": 100 + sd}) != plain:
			differs = true
	check(differs, "jiné semínko = jiná formulace")
	var flat := DW.compose(c, 3, {"low": 80}, {"seed": 5})
	var elev := DW.compose(c, 3, {"elev": 0.9}, {"seed": 5})
	check(_fact_lines(flat, c) <= 2 and _fact_lines(elev, c) >= 5, "skleslost píše o málu (%d), zvýšená fáze o všem (%d)" % [_fact_lines(flat, c), _fact_lines(elev, c)])
	check(flat.length() < elev.length(), "skleslý zápis je kratší (%d < %d)" % [flat.length(), elev.length()])
	check(elev.count("!") >= 3, "zvýšená fáze s vykřičníky")
	var flat_c := DW.compose(c, 3, {"low": 80}, {"seed": 5, "conditions": false})
	check(_fact_lines(flat_c, c) > 2, "vypnutá témata: žádný styl deprese")
	var empty := DW.compose(LC.new(), 7, {}, {"seed": 1})
	var mundane_ok := false
	for st in DW.MUNDANE:
		if empty.find(String(DW.MUNDANE[st][0])) >= 0:
			mundane_ok = true
	check(mundane_ok and empty.begins_with("Den 7."), "prázdný den: obyčejný zápis")
	check(plain.length() <= LC.MAX_ENTRY_TEXT and elev.length() <= LC.MAX_ENTRY_TEXT, "délka v mezích")

	section("Deník: citlivé události jen pocitem")
	var s := LC.new()
	s.record(2, 100, "TAJNÝ CITLIVÝ FAKT", {"kind": "sensitive", "sensitive": true})
	s.record(2, 200, "Pohádal se – Eva")
	var hidden := DW.compose(s, 2, {}, {"seed": 3, "allow_sensitive": false})
	var shown := DW.compose(s, 2, {}, {"seed": 3, "allow_sensitive": true})
	check(hidden.find("TAJNÝ") < 0 and hidden.find(DW.SENSITIVE_LINE) < 0, "téma vypnuté: v deníku není nic")
	check(shown.find("TAJNÝ") < 0 and shown.find(DW.SENSITIVE_LINE) >= 0, "téma povolené: jen pocit a směr k pomoci, nikdy fakt")
	var bad: PackedStringArray = []
	var tables: Array = [DW.OPEN, DW.CLOSE, DW.MUNDANE, DW.REFLECT]
	for t in tables:
		for k in t:
			for line in t[k]:
				var low := String(line).to_lower()
				for word in ["sebevra", "zabít se", "zabiju se", "kalori", "kil ", "váh"]:
					if low.find(word) >= 0:
						bad.append(String(line))
	check(bad.is_empty(), "věty deníku bez sebevražedného obsahu a bez čísel o jídle/váze", "; ".join(bad))

	section("Deník: oblouky, kapitoly, rod")
	var a := LC.new()
	a.new_day(1)
	a.record(1, 0, "Karel mě podvedl")
	var crisis := DW.compose(a, 1, {}, {"seed": 2})
	check(crisis.find("Se vztahem se to táhne") >= 0, "krize se v zápisu objeví")
	var ch_day := -1
	for d in range(2, 14):
		if not a.new_day(d).is_empty():
			ch_day = d
			break
	var end_text := DW.compose(a, ch_day, {}, {"seed": 2})
	check(ch_day > 0 and end_text.find("nic se nevyřešilo") >= 0, "den uzavření kapitoly: zápis to pojmenuje")
	var fem := Grammar.form(DW.compose(c, 3, {"drunk": 0.8}, {"seed": 9}), "f")
	check(fem.find("(a)") < 0 and fem.find("{y}") < 0, "po rodové úpravě nezůstanou značky")
	var tpl_ok := true
	for k in DW.REFLECT:
		for line in DW.REFLECT[k]:
			if String(line).find("/") >= 0:
				tpl_ok = false
	check(tpl_ok, "žádné lomítkové tvary (rod jen přes Grammar)")
	check(Grammar.form("Brečel(a) jsem.", "f") == "Brečela jsem." and Grammar.form("Unaven{y}.", "pl") == "Unavení.", "rodové značky se rozepíší")


# ------------------------------------------------------------------ snímek
func _rich() -> Object:
	var c = _day_chron()
	c.record(3, 990, "Karel mě podvedl")
	c.record(3, 991, "x", {"kind": "sensitive", "sensitive": true})
	for d in range(4, 12):
		c.new_day(d)
	c.write_entry(11, "Den 11.\nNic.")
	return c


func _units_snapshot() -> void:
	section("Snímek: round-trip a fuzz")
	var c = _rich()
	var d: Dictionary = c.to_dict()
	check(LC.validate_snapshot(d) == "", "vlastní snímek je platný (%s)" % LC.validate_snapshot(d))
	var e := LC.new()
	check(e.from_dict(d) and JSON.stringify(e.to_dict()) == JSON.stringify(d), "round-trip beze změny")
	var j = JSON.parse_string(JSON.stringify(d))
	var e2 := LC.new()
	check(e2.from_dict(j) and JSON.stringify(e2.to_dict()) == JSON.stringify(d), "přes JSON (čísla jako float) beze změny")
	check(e2.chapters.size() == c.chapters.size() and e2.entries.size() == 1 and int(e2.scars.get("love", 0)) == 1, "kapitoly, deník i jizvy přežily")
	var muts: Array = [
		func(x): x.erase("beats"),
		func(x): x["extra"] = 1,
		func(x): x["v"] = LC.VERSION + 1,
		func(x): x["day"] = -1,
		func(x): x["day"] = 1.5,
		func(x): x["rolled"] = "3",
		func(x): x["beats"] = {},
		func(x): x["beats"].append({"d": 1, "m": 1, "k": "nic", "w": 0.5, "x": "a", "s": false, "n": 1}),
		func(x): x["beats"].append({"d": 1, "m": 2000, "k": "misc", "w": 0.5, "x": "a", "s": false, "n": 1}),
		func(x): x["beats"].append({"d": 1, "m": 1, "k": "misc", "w": NAN, "x": "a", "s": false, "n": 1}),
		func(x): x["beats"].append({"d": 1, "m": 1, "k": "misc", "w": 0.5, "x": "a".repeat(500), "s": false, "n": 1}),
		func(x): x["beats"].append({"d": 1, "m": 1, "k": "misc", "w": 0.5, "x": "a", "s": 0, "n": 1}),
		func(x): x["beats"].append({"d": 1, "m": 1, "k": "misc", "w": 0.5, "x": "a", "s": false}),
		func(x): x["milestones"].append({"d": 1, "k": "misc", "x": 5, "s": false}),
		func(x): x["arcs"]["money"] = {"st": "boom", "a": 0, "last": 0, "heat": 0.0, "peak": "quiet", "res": false},
		func(x): x["arcs"]["neco"] = {"st": "quiet", "a": 0, "last": 0, "heat": 0.0, "peak": "quiet", "res": false},
		func(x): x["arcs"]["money"] = {"st": "quiet", "a": 0, "last": 0, "heat": 99.0, "peak": "quiet", "res": false},
		func(x): x["chapters"].append({"t": "money", "a": 5, "b": 3, "peak": "crisis", "end": "scar", "c": 9}),
		func(x): x["chapters"].append({"t": "money", "a": 1, "b": 3, "peak": "crisis", "end": "happy", "c": 9}),
		func(x): x["chapters"].append({"t": "money", "a": 1, "b": 3, "peak": "crisis", "end": "scar", "c": 2}),
		func(x): x["scars"]["money"] = 1000,
		func(x): x["scars"][5] = 1,
		func(x): x["entries"].append({"d": 1, "text": "x".repeat(LC.MAX_ENTRY_TEXT + 1), "n": 1}),
		func(x): x["entries"].append({"d": 1, "text": "x", "n": 0}),
		func(x): _fill(x, "entries", LC.MAX_ENTRIES + 1, {"d": 1, "text": "x", "n": 1}),
		func(x): _fill(x, "milestones", LC.MAX_MILESTONES + 1, {"d": 1, "k": "misc", "x": "a", "s": false}),
	]
	var rejected := 0
	var unchanged := true
	for m in muts:
		var x: Dictionary = d.duplicate(true)
		m.call(x)
		var tgt := LC.new()
		tgt.record(1, 1, "Pohádal se – Eva")
		var before := JSON.stringify(tgt.to_dict())
		if LC.validate_snapshot(x) != "" and not tgt.from_dict(x):
			rejected += 1
		if JSON.stringify(tgt.to_dict()) != before:
			unchanged = false
	check(rejected == muts.size(), "všech %d vadných snímků odmítnuto (%d)" % [muts.size(), rejected])
	check(unchanged, "odmítnutý snímek stav nezmění")
	for v in [null, 5, "x", [], {}]:
		check(LC.validate_snapshot(v) != "", "nesmysl %s odmítnut" % str(v))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var junk_ok := true
	for i in 300:
		var x: Dictionary = d.duplicate(true)
		var keys := x.keys()
		var k = keys[rng.randi_range(0, keys.size() - 1)]
		var vals: Array = [null, -5, 1e20, NAN, "zz", [1, 2], {"a": 1}, true]
		x[k] = vals[rng.randi_range(0, vals.size() - 1)]
		var t := LC.new()
		if t.from_dict(x) or LC.validate_snapshot(x) == "":
			junk_ok = false
	check(junk_ok, "náhodný fuzz 300× (špatný typ / rozsah v libovolném klíči): vždy odmítnuto")


func _fill(x: Dictionary, key: String, n: int, item: Dictionary) -> void:
	for i in n:
		x[key].append(item.duplicate())


# ------------------------------------------------------------------ balík pro HUD
func _units_payload() -> void:
	section("Soukromý balík pro HUD")
	var c = _rich()
	c.record(11, 10, "Dostali jsme výzvu k vystěhování.")
	var p: Dictionary = c.detail_payload()
	check(p.has("e") and p.has("ch") and p.has("arc"), "balík: zápis, kapitoly, aktivní oblouky (%s)" % str(p.keys()))
	var clean := LC.sanitize_payload(p)
	check(JSON.stringify(clean) == JSON.stringify(p), "platný balík projde očištěním beze změny")
	var short := LC.render_payload(clean, false)
	var full := LC.render_payload(clean, true)
	check(short.find("Deník – den 11:") >= 0 and short.find("Co se táhne:") >= 0 and short.find("Kapitoly:") < 0, "zkrácený pohled")
	check(full.find("Kapitoly:") >= 0 and full.find("zůstala jizva") >= 0, "celý pohled s kapitolami")
	check(LC.render_payload({}).begins_with("Deník: zatím prázdný"), "prázdný deník má vysvětlení, jak vzniká")
	var junk_inputs: Array = [null, 5, "x", {"e": "x"}, {"e": [1]}, {"e": ["a", "b"]}, {"e": [1, 2]},
		{"arc": "x"}, {"arc": [["a", "b", {}]]}, {"ch": [[1, 2, 3, 4, 5]]}, {"arc": [[NAN]]},
		{"e": [3, String.chr(0x202e) + "zlý text" + "y".repeat(5000)]}]
	var safe := true
	for jv in junk_inputs:
		var s := LC.sanitize_payload(jv)
		var txt := LC.render_payload(s, true)
		if txt.length() > LC.MAX_ENTRY_TEXT + 600 or txt.find(String.chr(0x202e)) >= 0:
			safe = false
		if s.has("e") and (typeof(s["e"][1]) != TYPE_STRING or String(s["e"][1]).length() > LC.MAX_ENTRY_TEXT):
			safe = false
	check(safe, "nesmyslné balíky ze sítě: nic nespadne, délky a znaky omezené")
	var many := {"arc": []}
	for i in 50:
		many["arc"].append(["x", "y", i])
	check(LC.sanitize_payload(many)["arc"].size() <= 8, "počet řádků omezený")
	var cens: String = settings.censor(LC.render_payload(LC.sanitize_payload({"e": [1, "Do prdele, kurva."]})))
	check(cens.find("prdel") < 0 and cens.find("kurva") < 0, "cenzura sprostých slov funguje i na deník")


# ------------------------------------------------------------------ scéna
func _world(seed: int, dir := "") -> Node:
	clock.total_minutes = 2.0 * 1440.0 + 9.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "ChronWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "disclosure": false, "seen": false}
	if dir != "":
		cfg["save_directory"] = dir
	w.net_config = cfg
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		n += 1
	return w


func _scene() -> void:
	section("Scéna: vzpomínky → kronika")
	var w := _world(23, "user://test-chron-%d" % OS.get_process_id())
	var a = w.sims[0]
	var day: int = clock.get_day()
	check(a.get("chronicle") != null and a.chronicle.get_script() == LC, "postava má kroniku")
	a.remember("Vyhodili mě z práce.")
	var bs: Array = a.chronicle.beats_for(day)
	var got := false
	for b in bs:
		if String(b["k"]) == "job_loss":
			got = true
	check(got, "vzpomínka se zapíše do kroniky dne (%d událostí)" % bs.size())
	a.remember("Vyhodili mě z práce.")
	check(a.chronicle.beats_for(day).size() == bs.size(), "opakovaná vzpomínka během půl dne se nezdvojí")

	section("Činnosti a obsahové nastavení")
	var n0: int = a.chronicle.beats_for(day).size()
	a._chronicle_action("drink")
	check(a.chronicle.beats_for(day).size() == n0 + 1, "pivo na nervy se zapíše")
	settings.set_value("addiction", false, false)
	a._chronicle_action("gamble")
	check(a.chronicle.beats_for(day).size() == n0 + 1, "vypnuté závislosti: sázení se do kroniky nezapíše")
	settings.set_value("addiction", true, false)
	a._chronicle_action("chat")
	check(a.chronicle.beats_for(day).size() == n0 + 1, "běžná činnost kroniku nezahltí")
	var grammar_txt: String = a.gendered("Brečel(a) jsem.")
	check(grammar_txt.find("(a)") < 0, "věty kroniky v rodě postavy (%s)" % grammar_txt)

	section("Skutečné dokončení akce „Píše si deník“")
	var act: Dictionary = ActionLib.get_action("journal").duplicate(true)
	check(not act.is_empty(), "akce journal existuje")
	a.current_action = act
	a.state = 2
	a.action_elapsed = float(act.get("duration", 25.0))
	a._finish(false)
	check(a.chronicle.entries.size() == 1 and int(a.chronicle.entries[0]["d"]) == day, "zápis vznikl (%d)" % a.chronicle.entries.size())
	var text: String = String(a.chronicle.entries[0]["text"]) if not a.chronicle.entries.is_empty() else ""
	check(text.find("Vyhodili mě z práce.") >= 0 and text.find("(a)") < 0 and text.find("{y}") < 0, "zápis z událostí dne, v rodě postavy")
	print("    --- ukázka zápisu (%s, rod %s) ---\n    %s" % [a.sim_name, a.grammar, text.replace("\n", "\n    ")])
	a.current_action = act.duplicate(true)
	a.state = 2
	a._finish(true)
	check(a.chronicle.entries.size() == 1 and int(a.chronicle.entries[0]["n"]) == 1, "přerušené psaní nic nenapíše")
	a.remember("Pohádal(a) se – Někdo Jiný")
	a.current_action = act.duplicate(true)
	a.state = 2
	a._finish(false)
	check(a.chronicle.entries.size() == 1 and String(a.chronicle.entries[0]["text"]).find("Dodatek:") >= 0, "druhý zápis týž den = dodatek")

	section("Soukromí: net_detail a HUD")
	a._detail_dirty = true
	a._update_net(0.0)
	var det: Dictionary = a.net_detail
	check(det.has("diary") and det["diary"].has("e"), "deník je v soukromém net_detail (jen vlastníkovi)")
	var hi: Dictionary = a.hud_info()
	check(hi.has("diary") and LC.render_payload(LC.sanitize_payload(hi["diary"])).find("Deník – den") >= 0, "HUD ho umí vykreslit")
	var leak := false
	for prop in ["net_label", "net_speech", "net_emotion", "net_action", "net_outfit"]:
		var v = a.get(prop)
		if typeof(v) == TYPE_STRING and String(v).find("Vyhodili") >= 0:
			leak = true
	check(not leak, "nic z deníku ve veřejně replikovaných vlastnostech")

	section("Den a kapitoly ve skutečném světě")
	var d0: int = clock.get_day()
	clock.advance(1440.0)
	check(int(a.chronicle.rolled) == d0 + 1, "přechod dne posune kroniku (%d → %d)" % [d0, a.chronicle.rolled])

	section("Save / load")
	a.chronicle.record(clock.get_day(), 5, "Karel mě podvedl")
	var key := String(a.name)
	var snap := JSON.stringify(a.chronicle.to_dict())
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo (%s)" % str(sv))
	a.chronicle.entries.clear()
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno (%s)" % str(ld))
	var a2 = w.find_sim(key) if w.has_method("find_sim") else null
	if a2 == null:
		for s in w.sims:
			if String(s.name) == key:
				a2 = s
	check(a2 != null and JSON.stringify(a2.chronicle.to_dict()) == snap, "kronika i deník přežily uložení beze změny")

	section("Výkon")
	var perf := LC.new()
	var t0 := Time.get_ticks_usec()
	for i in 2000:
		perf.record(1 + i / 100, i % 1440, "Pohádal se – Osoba %d" % (i % 37))
		if i % 100 == 99:
			perf.new_day(2 + i / 100)
	var rec_us := float(Time.get_ticks_usec() - t0) / 2000.0
	t0 = Time.get_ticks_usec()
	for i in 100:
		DW.compose(perf, 20, {"stress": 40}, {"seed": i})
	var comp_ms := float(Time.get_ticks_usec() - t0) / 100.0 / 1000.0
	t0 = Time.get_ticks_usec()
	for i in 300:
		LC.classify("Úplně nová věta číslo %d, kterou ještě nikdo neviděl" % i)
	var cold_us := float(Time.get_ticks_usec() - t0) / 300.0
	# Vzpomínky vznikají jednotky až desítky za herní den – i studená klasifikace je zanedbatelná.
	check(rec_us < 150.0 and comp_ms < 5.0 and cold_us < 1500.0,
		"záznam %.1f µs, studená klasifikace %.1f µs, zápis deníku %.2f ms" % [rec_us, cold_us, comp_ms])
	w.queue_free()
	await get_tree().process_frame
