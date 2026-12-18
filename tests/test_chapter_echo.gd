extends "res://tests/test_base.gd"
## ChapterEcho + ChapterEchoHooks: ozvěna uzavřených kapitol ((g), 13. 12. 2026 večer).
## Jednotky: jizvy a svědci z uzavřené kapitoly (dospělí, šance, drby jen u veřejných témat), bloky příkazů
## (sám sobě, nezletilý, bez jizvy, identita se nenabízí, odstup, strop nabídek), pravděpodobnost přijetí a kvalita
## naslouchání (monotonie, stigma jen u psychiky/závislosti), zpracování jizvy (klesající výnos, odbytí, strop 1,0),
## LifeChronicle v2 (eased → scar_boost, migrace v1, striktní snímek), klasifikace nových vzpomínek, deník, drby
## (obsahová nastavení, nesmyšlené druhy, repliky bez detailu), striktní snímek + fuzz.
## Scéna se skutečným světem: uzavření kapitoly přes SimAgent (nový den) → jizva, svědci, drb; server odmítá nesmysly;
## rozhovor hráčské postavy přes NetSession (veřejně jen obecný popisek); povedený / odbytý rozhovor; nabídka;
## vypnutá témata; AI (jednou denně, jen blízcí); soukromé řádky; uložení hry; výkon.
## Spuštění: godot_run scene=res://tests/test_chapter_echo.tscn
const ChapterEcho := preload("res://scripts/sim/chapter_echo.gd")
const ChapterEchoHooks := preload("res://scripts/sim/chapter_echo_hooks.gd")
const LifeChronicle := preload("res://scripts/sim/life_chronicle.gd")
const DiaryWriter := preload("res://scripts/sim/diary_writer.gd")
const Gossip := preload("res://scripts/sim/gossip_network.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")

var clock: Node
var settings: Node
const ALL := {"mental_health": true, "addiction": true}


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_closed()
	_units_blocks()
	_units_probabilities()
	_units_talk()
	_units_chronicle()
	_units_texts()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_chapter_echo")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


static func _ch(theme: String, end := "scar", peak := "crisis") -> Dictionary:
	return {"t": theme, "a": 3, "b": 8, "peak": peak, "end": end, "c": 13}


static func _hh(names: Array, adult := true) -> Array:
	var out: Array = []
	for n in names:
		out.append({"name": n, "adult": adult, "rel": 50.0})
	return out


# ------------------------------------------------------------------ uzavření kapitoly
func _units_closed() -> void:
	section("Uzavřená kapitola → jizva, svědci, drb")
	var e := ChapterEcho.new(7)
	var r: Dictionary = e.on_closed("Eva Nová", _ch("money"), _hh(["Petr Malý", "Jana Bílá"]), ALL)
	check(not (r["wound"] as Dictionary).is_empty() and String(r["wound"]["t"]) == "money", "jizva z krize bez řešení")
	check(String(r["gossip"]) == "past_money", "peníze: drb „pořád to v tom lítá“")
	check((r["wound"]["knowers"] as Array).size() == (r["witnesses"] as Array).size(), "svědci = kdo o tom ví")
	# Šance, že o tom domácnost ví (NOTICE_SCAR ≈ 0,85), na 400 hodech; nezletilý nikdy.
	var e2 := ChapterEcho.new(11)
	var known := 0
	var minor_known := 0
	for i in 400:
		var r2: Dictionary = e2.on_closed("S%d" % i, _ch("work"), _hh(["A"]) + _hh(["Dítě"], false), ALL)
		known += (r2["wound"]["knowers"] as Array).count("A")
		minor_known += (r2["wound"]["knowers"] as Array).count("Dítě")
	check(known > 300 and known < 380 and minor_known == 0, "domácnost o krizi většinou ví (%d/400), nezletilý nikdy" % known)
	check(e2.wounds.size() == ChapterEcho.MAX_SUBJECTS, "strop subjektů (%d)" % e2.wounds.size())
	var rm: Dictionary = e.on_closed("Eva Nová", _ch("mind"), _hh(["Petr Malý"]), ALL)
	check(not (rm["wound"] as Dictionary).is_empty() and String(rm["gossip"]) == "" and (rm["witnesses"] as Array).is_empty(),
		"psychika: jizva ano, drb nikdy")
	var ri: Dictionary = e.on_closed("Eva Nová", _ch("identity"), _hh(["Petr Malý"]), ALL)
	check(String(ri["gossip"]) == "", "identita: drb nikdy")
	var ra: Dictionary = e.on_closed("Eva Nová", _ch("addiction"), _hh(["Petr Malý"]), {"mental_health": true, "addiction": false})
	check(String(ra["gossip"]) == "", "závislost s vypnutými závislostmi: bez drbu")
	var ra2: Dictionary = e.on_closed("Eva Nová", _ch("addiction"), _hh(["Petr Malý"]), ALL)
	check(String(ra2["gossip"]) == "past_addiction", "závislost se zapnutými: drb bez detailu")
	var rc: Dictionary = e.on_closed("Eva Nová", _ch("law", "resolved", "crisis"), _hh(["Petr Malý"]), ALL)
	check((rc["wound"] as Dictionary).is_empty() and String(rc["gossip"]) == "comeback", "zvládnutá krize: kladná pověst, žádná jizva")
	var rr: Dictionary = e.on_closed("Eva Nová", _ch("law", "resolved", "rising"), _hh(["Petr Malý"]), ALL)
	check(String(rr["gossip"]) == "" and (rr["wound"] as Dictionary).is_empty(), "vyřešené „narůstalo to“: nic")
	var rf: Dictionary = e.on_closed("Eva Nová", _ch("money", "faded", "rising"), _hh(["Petr Malý"]), ALL)
	check(String(rf["gossip"]) == "" and (rf["wound"] as Dictionary).is_empty(), "vyšumělo: nic")
	var bad: Dictionary = e.on_closed("Eva Nová", {"t": "nesmysl", "end": "scar"}, [], ALL)
	check((bad["wound"] as Dictionary).is_empty(), "neznámé téma: nic")
	var e3 := ChapterEcho.new(1)
	for i in 12:
		e3.on_closed("X", _ch("money"), [], ALL)
	check(e3.list_of("X").size() == ChapterEcho.MAX_WOUNDS, "strop jizev na postavu")


# ------------------------------------------------------------------ bloky
func _units_blocks() -> void:
	section("Kdo smí s kým mluvit")
	var e := ChapterEcho.new(3)
	e.on_closed("Eva", _ch("money"), _hh(["Petr", "Jana"]), ALL)
	var w: Dictionary = e.list_of("Eva")[0]
	w["knowers"] = ["Petr"]
	var ad := {"a": 30, "b": 30}
	check(e.offer_block("Eva", "Eva", 0.0, ALL, ad) == "self", "sám sobě ne")
	check(e.offer_block("Petr", "Eva", 0.0, ALL, {"a": 17, "b": 30}) == "minor", "nezletilý nabízející ne")
	check(e.offer_block("Jana", "Eva", 0.0, ALL, ad) == "no_wound", "kdo o jizvě neví, nenabízí")
	check(e.offer_block("Petr", "Eva", 0.0, ALL, ad) == "", "svědek nabídnout může")
	e.note_offer("Petr", "Eva", int(w["id"]), false, T(5))
	check(e.offer_block("Petr", "Eva", T(5, 20), ALL, ad) == "cooldown", "hned znovu ne (odstup)")
	check(e.offer_block("Petr", "Eva", T(8), ALL, ad) == "", "po odstupu znovu")
	e.note_offer("Petr", "Eva", int(w["id"]), false, T(8))
	e.note_offer("Petr", "Eva", int(w["id"]), false, T(11))
	check(e.offer_block("Petr", "Eva", T(20), ALL, ad) == "too_many", "po %d nabídkách už ne – je to na ní" % ChapterEcho.MAX_OFFERS)
	check(e.talk_block("Eva", "Jana", ALL, ad) == "", "sama o tom začít může vždycky (i s tím, kdo neví)")
	check(e.talk_block("Jana", "Eva", ALL, ad) == "no_wound", "bez jizvy není o čem")
	check(e.talk_block("Eva", "Petr", ALL, {"a": 30, "b": 16}) == "minor", "s nezletilým ne")
	var e2 := ChapterEcho.new(4)
	e2.on_closed("Eva", _ch("identity"), _hh(["Petr"]), ALL)
	e2.list_of("Eva")[0]["knowers"] = ["Petr"]
	check(e2.offer_block("Petr", "Eva", 0.0, ALL, ad) == "no_wound", "identitu nikdo jiný neotevírá")
	check(e2.talk_block("Eva", "Petr", ALL, ad) == "", "o identitě může mluvit postava sama")
	var e3 := ChapterEcho.new(5)
	e3.on_closed("Eva", _ch("mind"), _hh(["Petr"]), ALL)
	e3.list_of("Eva")[0]["knowers"] = ["Petr"]
	var off := {"mental_health": false, "addiction": true}
	check(e3.offer_block("Petr", "Eva", 0.0, off, ad) == "no_wound" and e3.talk_block("Eva", "Petr", off, ad) == "no_wound",
		"vypnutá témata duševního zdraví: o „hlavě“ se nemluví")
	for code in ["self", "minor", "no_wound", "too_many", "cooldown", "busy", "jiné"]:
		check(ChapterEcho.block_text(code) != "", "text bloku " + code)


# ------------------------------------------------------------------ pravděpodobnosti
func _units_probabilities() -> void:
	section("Přijetí nabídky a kvalita naslouchání")
	var lo := ChapterEcho.accept_p({"rel": -40.0, "open": 0.5, "theme": "money"})
	var mid := ChapterEcho.accept_p({"rel": 30.0, "open": 0.5, "theme": "money"})
	var hi := ChapterEcho.accept_p({"rel": 90.0, "open": 0.9, "theme": "money"})
	check(lo < mid and mid < hi and lo >= 0.05 and hi <= 0.9, "roste se vztahem a otevřeností, nikdy jistota (%.2f %.2f %.2f)" % [lo, mid, hi])
	var dep := ChapterEcho.accept_p({"rel": 70.0, "barrier": 0.9, "theme": "money"})
	check(dep < ChapterEcho.accept_p({"rel": 70.0, "theme": "money"}) and dep > 0.05, "bariéra deprese brzdí, nezavírá (%.2f)" % dep)
	var fear_m := ChapterEcho.accept_p({"rel": 70.0, "fear": 1.0, "theme": "mind"})
	var fear_w := ChapterEcho.accept_p({"rel": 70.0, "fear": 1.0, "theme": "work"})
	check(fear_m < fear_w, "strach ze stigmatu jen u psychiky/závislosti (%.2f < %.2f)" % [fear_m, fear_w])
	check(ChapterEcho.accept_p({"rel": NAN, "open": INF}) >= 0.05, "nesmysly v číslech nespadnou")
	var q_close := ChapterEcho.listen_quality({"rel": 80.0, "care": 0.8, "theme": "money"})
	var q_enemy := ChapterEcho.listen_quality({"rel": -60.0, "care": 0.3, "theme": "money"})
	check(q_close > 0.8 and q_enemy < ChapterEcho.BRUSH_QUALITY, "blízký poslouchá, nepřítel odbyde (%.2f / %.2f)" % [q_close, q_enemy])
	var q_st := ChapterEcho.listen_quality({"rel": 40.0, "stigma": 1.0, "theme": "mind"})
	var q_st2 := ChapterEcho.listen_quality({"rel": 40.0, "stigma": 1.0, "theme": "law"})
	check(q_st < q_st2, "stigmatizující posluchač u psychiky horší (%.2f < %.2f)" % [q_st, q_st2])


# ------------------------------------------------------------------ rozhovor
func _units_talk() -> void:
	section("Rozhovor zpracovává jizvu")
	var e := ChapterEcho.new(9)
	e.on_closed("Eva", _ch("love"), [], ALL)
	var wid := int(e.list_of("Eva")[0]["id"])
	var r1: Dictionary = e.talk("Eva", "Petr", wid, 1.0)
	check(is_equal_approx(float(r1["gain"]), ChapterEcho.TALK_GAIN) and bool(r1["first_talk"]) and bool(r1["now_known"]),
		"první povedený rozhovor: plný zisk, Petr to teď ví")
	var r2: Dictionary = e.talk("Eva", "Petr", wid, 1.0)
	check(float(r2["gain"]) < float(r1["gain"]) and not bool(r2["first_talk"]), "stejnému člověku podruhé méně (klesající výnos)")
	var r3: Dictionary = e.talk("Eva", "Jana", wid, 0.1)
	check(bool(r3["brushed"]) and is_equal_approx(float(r3["gain"]), ChapterEcho.BRUSH_GAIN) and not (e.list_of("Eva")[0]["talked"] as Array).has("Jana"),
		"odbytý rozhovor: skoro nic, nepočítá se jako „mluvil(a) jsem o tom s“")
	for i in 6:
		e.talk("Eva", "N%d" % i, wid, 1.0)
	check(float(e.list_of("Eva")[0]["eased"]) == 1.0 and e.pick("Eva", "", ALL).is_empty(), "zpracování má strop 1,0; pak už není co nabízet")
	check(is_equal_approx(e.eased_of("Eva", "love"), 1.0) and e.eased_of("Eva", "money") == 0.0, "průměr zpracování podle tématu")
	check(e.talk("Eva", "Petr", 999, 1.0).is_empty() and e.talk("Nikdo", "Petr", wid, 1.0).is_empty(), "neznámá jizva: nic")
	var r4: Dictionary = ChapterEcho.new(1).talk("Eva", "Petr", wid, NAN)
	check(r4.is_empty(), "NaN kvalita / cizí záznam: nic")
	section("AI brána: jednou denně")
	check(e.ai_gate("Eva", T(3)) and not e.ai_gate("Eva", T(3, 20)) and e.ai_gate("Eva", T(4, 10)), "jedna úvaha za den")


# ------------------------------------------------------------------ kronika
func _units_chronicle() -> void:
	section("LifeChronicle v2: zpracovaná jizva váží míň, ale nezmizí")
	var c := LifeChronicle.new()
	c.scars["money"] = 1
	var w0 := float(c.record(1, 600, "Dostali jsme výzvu k vystěhování.")["w"])
	c.set_eased("money", 1.0)
	var w1 := float(c.record(1, 610, "Lichvář mi volal kvůli vymáhání.")["w"])
	var base := float(LifeChronicle.KINDS["debt"]["w"])
	check(is_equal_approx(c.scar_boost("money"), LifeChronicle.EASED_FLOOR) and c.scar_boost("work") == LifeChronicle.SCAR_BOOST,
		"násobič návratu: 1,3 → 1,1 se zpracováním (jiná témata beze změny)")
	check(w1 > base and absf(w1 - base * LifeChronicle.EASED_FLOOR) < 0.002, "návrat tématu pořád váží víc než poprvé (%.3f > %.3f)" % [w1, base])
	check(w0 > float(LifeChronicle.KINDS["eviction"]["w"]), "jizva bez zpracování: ×1,3 (%.3f)" % w0)
	c.set_eased("nesmysl", 1.0)
	c.set_eased("love", NAN)
	check(not c.eased.has("nesmysl") and not c.eased.has("love"), "neznámé téma / NaN se ignoruje")
	var snap := c.to_dict()
	check(int(snap["v"]) == 2 and snap.has("eased") and LifeChronicle.validate_snapshot(snap) == "", "snímek v2 s „eased“")
	var rt = JSON.parse_string(JSON.stringify(snap))
	var c2 := LifeChronicle.new()
	check(c2.from_dict(rt) and is_equal_approx(float(c2.eased.get("money", 0.0)), 1.0), "round trip JSON")
	var v1: Dictionary = snap.duplicate(true)
	v1.erase("eased")
	v1["v"] = 1
	var c3 := LifeChronicle.new()
	check(LifeChronicle.validate_snapshot(v1) == "" and c3.from_dict(v1) and c3.eased.is_empty(), "starší snímek v1 se načte (nic zpracováno)")
	var badv: Dictionary = snap.duplicate(true)
	badv["eased"] = {"money": 2.0}
	check(LifeChronicle.validate_snapshot(badv) != "", "eased mimo 0..1 odmítnut")
	var badv2: Dictionary = snap.duplicate(true)
	badv2["eased"] = {"nesmysl": 0.5}
	check(LifeChronicle.validate_snapshot(badv2) != "", "eased s neznámým tématem odmítnut")
	var v1e: Dictionary = v1.duplicate(true)
	v1e["eased"] = {}
	check(LifeChronicle.validate_snapshot(v1e) != "", "v1 s klíčem navíc odmítnut (přesné klíče)")
	var v3: Dictionary = snap.duplicate(true)
	v3["v"] = 3
	check(LifeChronicle.validate_snapshot(v3) != "", "budoucí verze odmítnuta")


# ------------------------------------------------------------------ texty
func _units_texts() -> void:
	section("Vzpomínky, deník a drby")
	var samples := [
		["Promluvil jsem si s Eva o tom, co se stalo s penězma. Nezmizelo to, ale je to lehčí.", "talked"],
		["Už o tom umím mluvit, aniž by se mi stáhl žaludek.", "talked"],
		["Eva mi nabídla, že si o tom můžeme promluvit.", "support"],
		["Eva se mě ptala, jestli si o tom nechci promluvit. Zatím ne.", "support"],
		["Nabídla jsem Eva, že si o tom můžeme promluvit. Zatím nechce.", "someone_struggles"],
		["Vím, čím si Eva prošla (peníze). Kdyby chtěla, jsem tu.", "someone_struggles"],
		["Eva se mi svěřila, čím si prošla. Vážím si toho.", "someone_struggles"],
		["Zkusila jsem s Eva mluvit o tom, co se stalo, a Eva to odbyla.", "brushed_off"],
	]
	var bad: PackedStringArray = []
	for s in samples:
		var k := LifeChronicle.classify(String(s[0]))
		if k != String(s[1]):
			bad.append("%s → %s" % [s[0], k])
	check(bad.is_empty(), "nové vzpomínky se zařadí (%d)" % samples.size(), "; ".join(bad))
	check(DiaryWriter.REFLECT.has("talked") and LifeChronicle.KINDS.has("talked") and bool(LifeChronicle.KINDS["talked"].get("p", false)),
		"deník má reakci na „talked“, je to dobrá věc (ne řešení oblouku)")
	for k in ChapterEcho.GOSSIP_KIND.values() + [ChapterEcho.COMEBACK_KIND]:
		var kd: Dictionary = Gossip.KINDS.get(k, {})
		check(not kd.is_empty() and not bool(kd["fab"]) and String(kd["line"]).find("%s") >= 0, "druh drbu %s: jen ze svědectví" % k)
	check(not Gossip.content_ok("past_addiction", {"mental_health": true, "addiction": false})
		and Gossip.content_ok("past_money", {"mental_health": false, "addiction": false}), "drby respektují obsahová nastavení")
	check(not bool(Gossip.KINDS["comeback"]["neg"]), "zvládnutá krize je kladná pověst")
	var g := Gossip.new(5)
	g.set_name("k_eva", "Eva Nová", "f")
	var rid := g.observe("k_petr", "k_eva", "past_addiction", 100.0, ALL)
	var ln := g.line_for(rid)
	check(rid > 0 and ln.begins_with("Eva") and ln.find("{g}") < 0 and ln.findn("alkohol") < 0 and ln.findn("hazard") < 0,
		"replika o závislosti nahlas bez detailu: " + ln)
	check(g.observe("k_petr", "k_eva", "past_addiction", 100.0, {"mental_health": true, "addiction": false}) == 0,
		"s vypnutými závislostmi drb nevznikne")
	for kk in ChapterEchoHooks.LINES:
		for l in ChapterEchoHooks.LINES[kk]:
			var t := String(l).to_lower()
			check(t.find("peníz") < 0 and t.find("penězm") < 0 and t.find("terap") < 0 and t.find("deprese") < 0 and t.find("závislost") < 0,
				"veřejná replika neprozradí téma: " + String(l))


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Striktní snímek + fuzz")
	var e := ChapterEcho.new(21)
	e.on_closed("Eva", _ch("money"), _hh(["Petr"]), ALL)
	e.on_closed("Petr", _ch("law"), _hh(["Eva"]), ALL)
	var wid := int(e.list_of("Eva")[0]["id"])
	e.talk("Eva", "Petr", wid, 0.8)
	e.note_offer("Petr", "Eva", wid, true, T(4))
	e.ai_gate("Eva", T(4))
	var snap := e.to_dict()
	check(ChapterEcho.validate_snapshot(snap) == "", "platný snímek", ChapterEcho.validate_snapshot(snap))
	var rt = JSON.parse_string(JSON.stringify(snap))
	var f := ChapterEcho.new(99)
	check(f.from_dict(rt) and JSON.stringify(f.to_dict()) == JSON.stringify(snap), "round trip JSON beze ztráty (včetně RNG)")
	check(f.roll(0.5) == e.roll(0.5) and f.rng.state == e.rng.state, "RNG pokračuje stejně po načtení")
	var bytes_rt = bytes_to_var(var_to_bytes(snap))
	check(ChapterEcho.validate_snapshot(bytes_rt) == "", "projde binárním uložením")
	var mutations: Array = []
	var m1: Dictionary = snap.duplicate(true)
	m1["v"] = 2
	mutations.append(m1)
	var m2: Dictionary = snap.duplicate(true)
	m2["wounds"]["Eva"][0]["t"] = "nesmysl"
	mutations.append(m2)
	var m3: Dictionary = snap.duplicate(true)
	m3["wounds"]["Eva"][0]["eased"] = NAN
	mutations.append(m3)
	var m4: Dictionary = snap.duplicate(true)
	m4["wounds"]["Eva"][0]["eased"] = 1.5
	mutations.append(m4)
	var m5: Dictionary = snap.duplicate(true)
	var many: Array = []
	for i in 20:
		many.append("X%d" % i)
	m5["wounds"]["Eva"][0]["knowers"] = many
	mutations.append(m5)
	var m6: Dictionary = snap.duplicate(true)
	m6["wounds"]["Eva"][0]["b"] = 0
	mutations.append(m6)
	var m7: Dictionary = snap.duplicate(true)
	m7["extra"] = 1
	mutations.append(m7)
	var m8: Dictionary = snap.duplicate(true)
	m8["rng"] = "abc"
	mutations.append(m8)
	var m9: Dictionary = snap.duplicate(true)
	m9["wounds"]["Eva"][0]["talked"] = [5]
	mutations.append(m9)
	var m10: Dictionary = snap.duplicate(true)
	m10["wounds"]["x".repeat(80)] = []
	mutations.append(m10)
	var m11: Dictionary = snap.duplicate(true)
	m11["pair_t"]["a|b"] = INF
	mutations.append(m11)
	var m12: Dictionary = snap.duplicate(true)
	m12["wounds"]["Eva"][0]["offers"] = 1.5
	mutations.append(m12)
	var rejected := 0
	for m in mutations:
		var g := ChapterEcho.new(1)
		g.on_closed("Z", _ch("work"), [], ALL)
		var before := JSON.stringify(g.to_dict())
		if ChapterEcho.validate_snapshot(m) != "" and not g.from_dict(m) and JSON.stringify(g.to_dict()) == before:
			rejected += 1
	check(rejected == mutations.size(), "poškozené snímky odmítnuty, stav beze změny (%d/%d)" % [rejected, mutations.size()])
	check(ChapterEcho.validate_snapshot("x") != "" and ChapterEcho.validate_snapshot(null) != "", "nesmyslné typy odmítnuty")
	var h := ChapterEcho.new(1)
	h.on_closed("Z", _ch("work"), [], ALL)
	check(h.from_dict({}) and h.wounds.is_empty() and int(h.stats["scars"]) == 0, "prázdný slovník (starší save) = čistý stav")
	# Náhodný fuzz: náhodné hodnoty do náhodných polí jizvy – nikdy pád, nikdy nepřijetí nesmyslu.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var junk := [null, -1, 1.0e20, "", "x".repeat(200), [], {}, true, NAN, -INF]
	var keys := ["id", "t", "a", "b", "c", "eased", "offers", "talked", "knowers", "last_offer"]
	var fuzz_ok := 0
	for i in 200:
		var m: Dictionary = snap.duplicate(true)
		m["wounds"]["Eva"][0][keys[rng.randi() % keys.size()]] = junk[rng.randi() % junk.size()]
		if ChapterEcho.validate_snapshot(m) != "":
			fuzz_ok += 1
	check(fuzz_ok >= 190, "náhodný fuzz: nesmysly odmítnuty (%d/200; zbytek náhodou platný typ)" % fuzz_ok)


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "EchoWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "chapter_echo": true,
		"save_directory": "user://test-echo-%d" % OS.get_process_id()}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	return w


## Všichni vzhůru a volní (testy rozhodují samy, AI do toho během kroku nemluví).
func _idle(list: Array) -> void:
	for s in list:
		s.player_queue.clear()
		s.command({"id": "cancel"}, null)
		s.state = 0
		s.current_action = {}
		s.think_cooldown = 1.0e9
		s.needs.values["energy"] = 90.0


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(61)
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 3, "aspoň tři dospělí (%d)" % adults.size())
	if adults.size() < 3:
		return
	var a = adults[0]
	var b = adults[1]
	var c = adults[2]
	var echo = w.dynamics.chapter_echo
	check(echo != null and echo.get_script() == ChapterEcho and w.echo_active(), "HouseholdDynamics.chapter_echo, zapnuto")
	w.echo_ai = false
	for pr in [[a, b], [b, a]]:
		pr[0].relationships[String(pr[1].sim_name)] = 70.0
	for pr in [[a, c], [c, a]]:
		pr[0].relationships[String(pr[1].sim_name)] = -60.0

	section("Kapitola se uzavře přes SimAgent (nový den)")
	# Krize s penězi bez řešení → po QUIET_DAYS klidných dnech kapitola „jizva“.
	var d0: int = clock.get_day()
	a.chronicle.record(d0, 600, "Dostali jsme výzvu k vystěhování.")
	a.chronicle.record(d0, 610, "Lichvář mi volal kvůli vymáhání.")
	check(String(a.chronicle.arcs["money"]["st"]) == "crisis", "peníze: krize")
	for i in range(1, LifeChronicle.QUIET_DAYS + 6):
		a._on_day_changed(d0 + i)
		if not echo.list_of(String(a.sim_name)).is_empty():
			break
	var wounds: Array = echo.list_of(String(a.sim_name))
	check(wounds.size() == 1 and String(wounds[0]["t"]) == "money", "jizva „peníze“ zapsaná ozvěnou", str(a.chronicle.chapters))
	if wounds.is_empty():
		return
	var wd: Dictionary = wounds[0]
	var knew: int = (wd["knowers"] as Array).size()
	check(knew == 0 or int(echo.stats["gossip"]) >= 1, "svědci (%d) si nesou drb o minulosti (%d)" % [knew, int(echo.stats["gossip"])])
	check(a.chronicle.scars.has("money"), "kronika: jizva „peníze“")
	wd["knowers"] = [String(b.sim_name), String(c.sim_name)]
	# Svědectví vytvoří pravdivý drb past_money – ověř přímo (deterministicky): svědek C, subjekt A.
	var rid: int = w.gossip_observe(c, a, "past_money")
	check(rid > 0 and String(w.gossip.rumors[rid]["kind"]) == "past_money", "drb „past_money“ ze svědectví")
	var gl: String = w.gossip.line_for(rid)
	check(gl.begins_with(String(a.first_name())) and gl.find("{g}") < 0 and gl.find("%") < 0, "replika drbu: " + gl)

	section("Server odmítá nesmysly")
	check(w.net.handle_command(0, String(b.name), "talk_past", String(a.name)) == b.gendered(ChapterEcho.block_text("no_wound")),
		"bez vlastní jizvy není o čem mluvit")
	check(w.net.handle_command(0, String(a.name), "talk_past", "") != "", "bez cíle")
	check(w.net.handle_command(0, String(a.name), "talk_past", String(a.name)) != "", "sám sobě")
	var age0: int = b.intimacy.age
	b.intimacy.age = 17
	check(w.echo_command_block(a, b, "talk_past") == "minor", "s nezletilým ne")
	b.intimacy.age = age0
	check(ActionLibrary.get_action("talk_past").get("player_only", false) == true and ActionLibrary.get_action("offer_talk").get("player_only", false) == true,
		"planner akce nevybírá sám")

	section("Rozhovor hráčské postavy přes NetSession")
	_idle([a, b, c])
	var stress0 := 40.0
	a.mental.stress = stress0
	var rel_ab0 := float(a.relationships[String(b.sim_name)])
	check(w.net.handle_command(0, String(a.name), "talk_past", String(b.name)) == "", "příkaz přijat")
	var label_ok := true
	var saw := false
	for i in 90:
		clock.advance(1.0)
		var pub := "%s %s %s %s" % [a.net_label, a.net_speech, b.net_label, b.net_speech]
		label_ok = label_ok and pub.findn("peníz") < 0 and pub.findn("penězm") < 0 and pub.findn("vystěh") < 0
		if String(a.current_action.get("id", "")) == "talk_past":
			saw = true
		if saw and String(a.current_action.get("id", "")) != "talk_past":
			break
	check(saw and label_ok, "veřejně jen obecný popisek a repliky (%s)" % a.net_label)
	var eased := float(echo.list_of(String(a.sim_name))[0]["eased"])
	check(eased > 0.2, "jizva se zpracovává (%.2f)" % eased)
	check(float(a.relationships[String(b.sim_name)]) > rel_ab0 and float(a.mental.stress) < stress0, "úleva a vztah nahoru")
	check(a.chronicle.eased.has("money") and float(a.chronicle.eased["money"]) > 0.0, "kronika ví o zpracování (eased)")
	var mem_ok := false
	for m in a.memories:
		if String(m["text"]).begins_with("Promluvil"):
			mem_ok = LifeChronicle.classify(String(m["text"])) == "talked"
	check(mem_ok, "vzpomínka „promluvil(a) jsem si s…“ → kronika „talked“")
	var bmem := false
	for m in b.memories:
		bmem = bmem or String(m["text"]).find("svěřil") >= 0
	check(bmem, "posluchač si to pamatuje")
	var pl := "\n".join(ChapterEchoHooks.private_lines(w, a))
	check(pl.find("Jizva") >= 0 and pl.find(String(b.first_name())) >= 0, "soukromý řádek: s kým jsem o tom mluvil(a)", pl)
	check(ChapterEchoHooks.private_lines(w, b).is_empty(), "cizí jizva se v mém HUD neukazuje")

	section("Odbytý rozhovor")
	_idle([a, b, c])
	var rel_ac0 := float(a.relationships[String(c.sim_name)])
	var ev: Dictionary = w.echo_start(a, c, "talk_past")
	check(String(ev.get("outcome", "")) == "brushed", "nepřítel to odbyde (%s)" % str(ev.get("outcome")))
	check(float(a.relationships[String(c.sim_name)]) < rel_ac0 and a.mood.has_moodlet("echo_odbyti"), "zklamání a vztah dolů")
	var brushed_mem := false
	for m in a.memories:
		if String(m["text"]).find("odbyl") >= 0:
			brushed_mem = LifeChronicle.classify(String(m["text"])) == "brushed_off"
	check(brushed_mem, "vzpomínka → kronika „brushed_off“")

	section("Nabídka rozhovoru")
	_idle([a, b, c])
	check(w.echo_command_block(b, a, "offer_talk") == "", "svědek B může nabídnout")
	var offers0 := int(echo.list_of(String(a.sim_name))[0]["offers"])
	var ev2: Dictionary = w.echo_start(b, a, "offer_talk")
	check(String(ev2.get("outcome", "")) in ["talk", "declined", "brushed"], "výsledek nabídky: %s" % str(ev2.get("outcome")))
	check(int(echo.list_of(String(a.sim_name))[0]["offers"]) == offers0 + 1, "nabídka se počítá")
	check(w.echo_command_block(b, a, "offer_talk") == "cooldown", "hned znovu ne")
	# Přes příkaz z HUD: blok se hráči vysvětlí (bez tématu).
	check(w.net.handle_command(0, String(b.name), "offer_talk", String(a.name)) == b.gendered(ChapterEcho.block_text("cooldown")),
		"server vysvětlí odstup")

	section("Vypnutá témata duševního zdraví")
	var mind_only := ChapterEcho.new(2)
	mind_only.on_closed(String(c.sim_name), _ch("mind"), [{"name": String(a.sim_name), "adult": true, "rel": 50.0}], ALL)
	mind_only.list_of(String(c.sim_name))[0]["knowers"] = [String(a.sim_name)]
	var keep = w.dynamics.chapter_echo
	w.dynamics.chapter_echo = mind_only
	_idle([a, b, c])
	check(w.echo_command_block(c, b, "talk_past") == "", "zapnutá témata: o „hlavě“ mluvit jde")
	check("\n".join(ChapterEchoHooks.private_lines(w, c)).find("hlava") >= 0, "zapnutá témata: řádek „hlava“")
	settings.set_value("mental_health", "off", false)
	check(not c.content_allowed("mental_health"), "nastavení: duševní zdraví vypnuto")
	check(w.echo_command_block(c, b, "talk_past") == "no_wound", "vypnutá témata: o „hlavě“ se nemluví")
	check(w.echo_command_block(a, c, "offer_talk") == "no_wound", "vypnutá témata: nikdo to nenabízí")
	var pc := "\n".join(ChapterEchoHooks.private_lines(w, c))
	check(pc.find("hlava") < 0, "vypnutá témata: soukromé řádky „hlavu“ skryjí", pc)
	settings.set_value("mental_health", "full", false)
	w.dynamics.chapter_echo = keep

	section("AI: jednou denně, jen blízkým")
	w.echo_ai = true
	_idle([a, b, c])
	var picks := 0
	var to_c := 0
	for i in 80:
		echo.ai_t.erase(String(a.sim_name))
		echo.list_of(String(a.sim_name))[0]["eased"] = 0.1
		var ch: Dictionary = w.echo_ai_choice(a)
		if not ch.is_empty():
			picks += 1
			if ch["target"] == c:
				to_c += 1
			if picks == 1:
				check(String(ch["id"]) in ["talk_past", "offer_talk"], "AI volba je akce ozvěny")
	check(picks > 3 and picks < 60 and to_c == 0, "AI se občas otevře blízkému, nepříteli nikdy (%d/80)" % picks)
	echo.ai_t.erase(String(a.sim_name))
	w.echo_ai_choice(a)
	var st: int = echo.rng.state
	check(w.echo_ai_choice(a).is_empty() and echo.rng.state == st, "podruhé týž den nic (hod se netáhne)")
	var quiet := ChapterEcho.new(1)
	var saved = w.dynamics.chapter_echo
	w.dynamics.chapter_echo = quiet
	check(w.echo_ai_choice(c).is_empty() and quiet.ai_t.is_empty(), "nikdo nemá jizvu: rychlá cesta, nic se nezapisuje")
	w.dynamics.chapter_echo = saved
	w.echo_ai = false

	section("Uložení hry")
	for s in w.sims:
		s.think_cooldown = 1.0   # _idle drží AI stranou; save přijímá jen rozumné odpočty
	var cap: Dictionary = GameSave.capture(w, true)
	check(bool(cap.get("ok", false)), "GameSave.capture", str(cap.get("reason", "")))
	var data: Dictionary = (cap.get("data", {}) as Dictionary).duplicate(true)
	check(data.get("dynamics", {}).has("chapter_echo"), "sekce dynamics.chapter_echo")
	var before := JSON.stringify(echo.to_dict())
	var a_node := String(a.name)   # GameSave.apply postavy znovu vytvoří – staré reference zmizí
	w.dynamics.chapter_echo = ChapterEcho.new()
	var ap: Dictionary = GameSave.apply(w, data.duplicate(true), true)
	check(bool(ap.get("ok", false)) and JSON.stringify(w.dynamics.chapter_echo.to_dict()) == before, "ozvěna přežije uložení", str(ap).substr(0, 120))
	var a2 = w.find_sim(a_node)
	check(a2 != null and a2.chronicle.eased.has("money"), "kronika v2 (eased) přežije uložení")
	var bad: Dictionary = data.duplicate(true)
	bad["dynamics"]["chapter_echo"]["wounds"] = {"Eva": [{"t": "money"}]}
	var ap_bad: Dictionary = GameSave.apply(w, bad, true)
	check(not bool(ap_bad.get("ok", true)) and String(ap_bad.get("reason", "")) == "bad_chapter_echo", "poškozená sekce: save odmítnut", str(ap_bad))
	var old: Dictionary = data.duplicate(true)
	old["dynamics"].erase("chapter_echo")
	var ap2: Dictionary = GameSave.apply(w, old, true)
	check(bool(ap2.get("ok", false)) and w.dynamics.chapter_echo.wounds.is_empty(), "starší save bez sekce: čistá ozvěna", str(ap2).substr(0, 120))

	section("Výkon")
	var t0 := Time.get_ticks_usec()
	var live: Array = w.sims.duplicate()
	for i in 2000:
		ChapterEchoHooks.ai_choice(w, live[i % live.size()])
	var us := float(Time.get_ticks_usec() - t0) / 2000.0
	check(us < 200.0, "ai_choice %.1f µs/volání (prázdná / po bráně)" % us)
	w.queue_free()
	await get_tree().process_frame
