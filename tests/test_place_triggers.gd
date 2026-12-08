extends "res://tests/test_base.gd"
## (a) Spouštěče vázané na místa (5. 12. 2026): Places (zóny domu, přístavba, zahrada, ulice, postavené
## místnosti), TraumaMemory s místem (jen profily place_bound, jen stopy ze hry), spouštěč „place“ jen při
## vstupu, habituace bezpečného návratu, vyhýbání místu v plánovači (nikdy zákaz), strict snapshot +
## zpětná kompatibilita, herní svět (vyražené dveře, přistižení při nevěře, skutečný _trauma_tick,
## Planner.choose, GameSave, vypnutá témata, soukromí), citlivost textů, výkon.

const TM := preload("res://scripts/sim/trauma_memory.gd")
const Places := preload("res://scripts/world/places.gd")
const Main := preload("res://main.gd")
const Planner := preload("res://scripts/sim/utility_planner.gd")
const GameSave := preload("res://scripts/save/game_save.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")

const BAD_WORDS := ["krev", "krvác", "zbil", "zbít", "uhodil", "kop", "znásil", "nůž", "řez", "zabít", "zabil", "sebevra"]

var clock: Node
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 200.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 3000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-place-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_places()
	_test_memory()
	_test_habituation()
	_test_snapshot()
	_test_texts()
	_test_perf()
	await _test_world()
	clock.running = false
	finish("test_place_triggers")


# ---------------------------------------------------------------- Places

func _test_places() -> void:
	section("Places – zóny parcely")
	var cases := {
		Vector3(-5.0, 0, 3.0): "bathroom", Vector3(-5.4, 0, -3.95): "kitchen", Vector3(-4.3, 0, -4.0): "kitchen",
		Vector3(2.5, 0, -0.85): "living", Vector3(5.75, 0, -2.0): "living", Vector3(4.6, 0, 2.6): "bedroom",
		Vector3(-1.9, 0, 3.35): "front_room", Vector3(0.6, 0, 3.4): "front_room", Vector3(-10, 0, -8): "garden",
		Vector3(0, 0, 16.5): "street",
	}
	var ok := true
	var bad := ""
	for p in cases:
		var z := Places.zone_at(p, false)
		if z != cases[p]:
			ok = false
			bad += "%s→%s " % [str(p), z]
	check(ok, "nábytek domu leží ve správných zónách (sprcha, lednice, sporák, gauč, knihovna, postel, jednolůžko, pás, strom, silnice)", bad)
	check(Places.zone_at(Vector3(7.9, 0, 3.03), false) == "garden" and Places.zone_at(Vector3(7.9, 0, 3.03), true) == "annex_room_1"
		and Places.zone_at(Vector3(18.35, 0, 3.03), true) == "annex_room_4" and Places.zone_at(Vector3(10.0, 0, 0.0), true) == "annex_corridor",
		"přístavba jen když je postavená (pokoje 1–4, chodba)")
	check(Places.zone_at(Vector3(NAN, 0, 0), false) == "" and Places.zone_at(Vector3(0, 0, INF), true) == "", "NaN/INF = žádné místo")
	check(Places.place_key(Vector3(4.6, 0, 2.6), false, null, true) == "away" and Places.place_key(Vector3(4.6, 0, 2.6), false, null, false) == "bedroom",
		"mimo parcelu = away; bez parcely jen pevné zóny")
	check(Places.valid_key("bedroom") and Places.valid_key("built:3") and Places.valid_key("") and not Places.valid_key("built:x")
		and not Places.valid_key("built:-1") and not Places.valid_key("sklep") and not Places.valid_key(5) and not Places.valid_key("built:" + "9".repeat(40)),
		"valid_key: známé zóny, built:<číslo>, nic jiného")
	check(Places.memorable("bedroom") and Places.memorable("built:2") and not Places.memorable("street") and not Places.memorable("away")
		and not Places.memorable(""), "pamatovat se dají jen místa na parcele (ne ulice ani práce)")
	var labels_ok := true
	for k in Places.LABELS:
		if k != "away" and Places.label(k) == "":
			labels_ok = false
	check(labels_ok and Places.label("built:7") == "pokoj za dveřmi" and Places.label("nesmysl") == "", "každé místo má lidské jméno")


# ---------------------------------------------------------------- TraumaMemory s místem

func _tm(ids, vuln := 0.5) -> RefCounted:
	var t = TM.new()
	t.configure(ids, vuln, false)
	return t


func _test_memory() -> void:
	section("Stopa si pamatuje místo")
	var t = _tm([], 0.8)
	t.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob Novák", 1.0, 100.0, "bedroom")
	t.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob Novák", 1.0, 110.0, "bedroom")
	var imp: Dictionary = t.find("vyrazene_dvere")
	check(not imp.is_empty() and String(imp["place"]) == "bedroom" and String(imp["place_name"]) == "ložnice", "vpád v ložnici: stopa si pamatuje ložnici", str(imp))
	t.acquire("chudoba", 1.0, "", "", 1.0, 120.0, "kitchen")
	t.acquire("chudoba", 1.0, "", "", 1.0, 121.0, "kitchen")
	var ch: Dictionary = t.find("chudoba")
	check(not ch.is_empty() and String(ch["place"]) == "", "chudoba není vázaná na místo (dopis přijde kamkoli)")
	var s = _tm(["domaci_nasili"], 0.8)
	check(String(s.find("domaci_nasili")["place"]) == "" and s.bound_places().is_empty(), "stopa z příběhu místo nemá (hra si nevyvozuje „domov je nebezpečný“)")
	var u = _tm([], 0.8)
	u.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 100.0, "street")
	u.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 101.0, "away")
	u.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 102.0, "sklep")
	check(String(u.find("vyrazene_dvere").get("place", "x")) == "", "ulice / práce / neplatné místo se nepamatuje")
	check(t.bound_places() == ["bedroom"], "bound_places", str(t.bound_places()))
	# Spouštěč „place“
	check(t.on_cue("place", TM.PLACE_INTENSITY, "", 400.0, 1.0, false, "kitchen").is_empty(), "vstup do jiného místa nic nespustí")
	check(t.on_cue("place", TM.PLACE_INTENSITY, "", 400.0, 1.0, false, "").is_empty(), "„place“ bez místa nic nespustí")
	var c0 := int(t.find("vyrazene_dvere")["count"])
	var r: Dictionary = t.on_cue("place", TM.PLACE_INTENSITY, "", 400.0, 1.0, false, "bedroom")
	check(not r.is_empty() and bool(r["place"]) and String(r["place_name"]) == "ložnice" and int(t.find("vyrazene_dvere")["count"]) == c0 + 1,
		"vstup do ložnice spustí vlnu (označenou jako místo)", str(r))
	var t2 = _tm([], 0.8)
	t2.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 100.0, "bedroom")
	t2.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 101.0, "bedroom")
	var rd: Dictionary = t2.on_cue("door_forced", 1.0, "", 400.0, 1.0, false)
	check(float(r["strength"]) < float(rd["strength"]), "místo je slabší spouštěč než samotný podnět (rána do dveří)",
		"%.2f < %.2f" % [float(r["strength"]), float(rd["strength"])])
	var r2: Dictionary = t.on_cue("place", TM.PLACE_INTENSITY, "", 410.0, 1.0, false, "bedroom")
	check(not bool(r2.get("flash", true)) and float(r2.get("strength", 1.0)) < float(r["strength"]), "hned znovu: slabší a bez vtíravé vzpomínky")
	check(t.on_cue("place", TM.PLACE_INTENSITY, "", 900.0, 0.0, false, "bedroom").is_empty(), "vypnutá témata: místo nic nespustí")
	var rm: Dictionary = _clone(t).on_cue("place", TM.PLACE_INTENSITY, "", 900.0, 0.5, false, "bedroom")
	var rf: Dictionary = _clone(t).on_cue("place", TM.PLACE_INTENSITY, "", 900.0, 1.0, false, "bedroom")
	check(not rm.is_empty() and float(rm["strength"]) < float(rf["strength"]), "tlumený režim: slabší")
	# Vyhýbání místu
	var w_bed: float = t.place_weight("bedroom", 1.0)
	check(w_bed < 1.0 and w_bed >= 0.35 and t.place_weight("kitchen", 1.0) == 1.0 and t.place_weight("bedroom", 0.0) == 1.0
		and t.place_weight("", 1.0) == 1.0, "vyhýbání místu: jen to místo, omezené 0,35..1, vypnuto = 1", "%.3f" % w_bed)
	var hi = _clone(t)
	hi.find("vyrazene_dvere")["sens"] = 1.0
	hi.find("vyrazene_dvere")["avoid"] = 1.0
	hi.find("vyrazene_dvere")["processed"] = 0.0
	var hi2 = _clone(hi)
	hi2.find("vyrazene_dvere")["processed"] = 0.9
	check(hi.place_weight("bedroom", 1.0) >= 0.35 and hi.place_weight("bedroom", 1.0) < w_bed and hi2.place_weight("bedroom", 1.0) > hi.place_weight("bedroom", 1.0),
		"silná nezpracovaná stopa = víc vyhýbání (nikdy pod 0,35); zpracování ho uvolní")
	# Prohloubení na jiném místě: stopa drží místo vzniku; stopa bez místa ho dostane
	t.acquire("vyrazene_dvere", 0.9, "u:bob", "Bob Novák", 1.0, 1000.0, "built:4")
	check(String(t.find("vyrazene_dvere")["place"]) == "bedroom", "opakování jinde: stopa drží místo, kde vznikla (vyhýbání se nestěhuje)")
	var st = _tm(["domaci_nasili"], 0.8)
	st.acquire("domaci_nasili", 0.9, "", "", 1.0, 1000.0, "built:4")
	check(String(st.find("domaci_nasili")["place"]) == "built:4" and String(st.find("domaci_nasili")["place_name"]) == "pokoj za dveřmi",
		"stopa z příběhu, kterou zasáhne událost ve hře, dostane místo té události")
	# Pending nese místo až do vzniku stopy
	var p = _tm([], 0.0)
	p.acquire("sikana", 0.4, "", "", 0.0, 100.0, "living")
	check(p.find("sikana").is_empty() and String(p.pending.get("sikana", {}).get("place", "")) == "living", "rozpracovaná zátěž nese místo")
	for i in 8:
		p.acquire("sikana", 0.6, "", "", 1.0, 101.0 + float(i), "")
	check(not p.find("sikana").is_empty() and String(p.find("sikana")["place"]) == "living", "vzniklá stopa převezme místo z rozpracované zátěže")


func _clone(t) -> RefCounted:
	var c = TM.new()
	c.from_dict(t.to_dict())
	return c


func _test_habituation() -> void:
	section("Bezpečný návrat habituuje")
	var t = _tm([], 0.3)
	t.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 100.0, "bedroom")
	t.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 101.0, "bedroom")
	t.find("vyrazene_dvere")["sens"] = 0.45
	var pr0: float = float(t.find("vyrazene_dvere")["processed"])
	var now := 500.0
	var strengths: Array = []
	for i in 12:
		now += TM.TRIGGER_GAP + 30.0
		var r: Dictionary = t.on_cue("place", TM.PLACE_INTENSITY, "", now, 1.0, true, "bedroom")
		strengths.append(float(r.get("strength", 0.0)))
		t.arousal = 0.0
	var pr1: float = float(t.find("vyrazene_dvere")["processed"])
	check(pr1 > pr0 + 0.2 and float(strengths[-1]) < float(strengths[0]), "opakovaný klidný návrat (s oporou): zpracování roste, vlny slábnou",
		"processed %.2f → %.2f, síla %.2f → %.2f" % [pr0, pr1, float(strengths[0]), float(strengths[-1])])
	var u = _tm([], 0.3)
	u.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 100.0, "bedroom")
	u.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 101.0, "bedroom")
	u.find("vyrazene_dvere")["sens"] = 0.45
	var unow := 500.0
	for i in 12:
		unow += TM.TRIGGER_GAP + 30.0
		u.on_cue("place", TM.PLACE_INTENSITY, "", unow, 1.0, false, "bedroom")
		u.arousal = 0.0
	check(float(u.find("vyrazene_dvere")["processed"]) < pr1, "bez bezpečí a opory se to tolik nezpracuje (cesta ale zůstává otevřená)")


# ---------------------------------------------------------------- snapshot

func _test_snapshot() -> void:
	section("Uložení – strict validace a zpětná kompatibilita")
	var t = _tm(["sikana"], 0.8)
	t.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 100.0, "bathroom")
	t.acquire("vyrazene_dvere", 1.0, "u:bob", "Bob", 1.0, 101.0, "bathroom")
	t.acquire("nehoda", 0.3, "", "", 0.0, 102.0, "garden")
	var d: Dictionary = t.to_dict()
	var js = JSON.parse_string(JSON.stringify(d))
	var r = TM.new()
	check(r.from_dict(js) and String(r.find("vyrazene_dvere")["place"]) == "bathroom" and String(r.find("vyrazene_dvere")["place_name"]) == "koupelna"
		and String(r.pending["nehoda"]["place"]) == "garden", "round-trip přes JSON zachová místo stopy i rozpracované zátěže")
	# Starý snapshot bez klíčů place
	var old: Dictionary = d.duplicate(true)
	for imp in old["imprints"]:
		imp.erase("place")
		imp.erase("place_name")
	for k in old["pending"]:
		old["pending"][k].erase("place")
		old["pending"][k].erase("place_name")
	var o = TM.new()
	check(o.from_dict(old) and String(o.find("vyrazene_dvere")["place"]) == "" and o.bound_places().is_empty(), "uložení ze 4. 12. (bez míst) se načte")
	# Vadné varianty
	var bad := []
	var v1: Dictionary = d.duplicate(true)
	v1["imprints"][1]["place"] = "sklep"
	bad.append(v1)
	var v2: Dictionary = d.duplicate(true)
	v2["imprints"][1]["place"] = "away"
	bad.append(v2)
	var v3: Dictionary = d.duplicate(true)
	v3["imprints"][1]["place_name"] = "x".repeat(65)
	bad.append(v3)
	var v4: Dictionary = d.duplicate(true)
	v4["imprints"][0]["place"] = "bedroom"  # sikana je ze story – ale place_bound; story se místo přesto smí jen ze hry? povoleno validací profilu
	var v5: Dictionary = d.duplicate(true)
	v5["imprints"][1]["place"] = 7
	bad.append(v5)
	var v6: Dictionary = d.duplicate(true)
	v6["imprints"][1]["place"] = ""
	v6["imprints"][1]["place_name"] = "ložnice"
	bad.append(v6)
	var v7: Dictionary = d.duplicate(true)
	v7["pending"]["nehoda"]["place"] = "built:abc"
	bad.append(v7)
	var v8 := TM.new()
	v8.configure([], 0.5, false)
	v8.acquire("chudoba", 1.0, "", "", 1.0, 1.0, "")
	v8.acquire("chudoba", 1.0, "", "", 1.0, 2.0, "")
	var v8d: Dictionary = v8.to_dict()
	v8d["imprints"][0]["place"] = "kitchen"
	var v8ok := TM.validate_snapshot(v8d)
	var v8l = TM.new()
	check(v8ok and v8l.from_dict(v8d) and String(v8l.find("chudoba")["place"]) == "" and String(v8l.find("chudoba")["place_name"]) == "",
		"místo u profilu bez vazby (např. po změně profilu v updatu) uložení nerozbije – při načtení se zahodí")
	var all_bad := true
	for b in bad:
		if TM.validate_snapshot(b):
			all_bad = false
	check(all_bad, "neplatné místo, „away“, dlouhé jméno, číslo, jméno bez místa, built:abc → odmítnuto")
	check(TM.validate_snapshot(v4), "místo u profilu vázaného na místo projde")
	# Jméno místa se při načtení odvodí z klíče (podvržené jméno se nepoužije)
	var v9: Dictionary = d.duplicate(true)
	v9["imprints"][1]["place_name"] = "cokoli"
	var r9 = TM.new()
	check(r9.from_dict(v9) and String(r9.find("vyrazene_dvere")["place_name"]) == "koupelna", "jméno místa se bere z klíče, ne z uložení")
	# Fuzz
	var rng := RandomNumberGenerator.new()
	rng.seed = 5122026
	var crash_free := true
	var junk := [null, 1, -1, "built:", "built:1e9", "garden", "street", "", [], {}, NAN, "ložnice", "\u202e", "x".repeat(200)]
	for i in 400:
		var f: Dictionary = d.duplicate(true)
		var imps: Array = f["imprints"]
		var target: Dictionary = imps[rng.randi() % imps.size()]
		target[["place", "place_name"][rng.randi() % 2]] = junk[rng.randi() % junk.size()]
		var x = TM.new()
		var okv := TM.validate_snapshot(f)
		var okl: bool = x.from_dict(f)
		if okv != okl:
			crash_free = false
		if okl:
			for im in x.imprints:
				if not Places.valid_key(String(im["place"])):
					crash_free = false
	check(crash_free, "fuzz 400 variant: validace = načtení, načtená místa vždy platná")


# ---------------------------------------------------------------- texty

func _test_texts() -> void:
	section("Texty – citlivost")
	var ok := true
	var all_txt := ""
	for k in Places.LABELS:
		for m in 20:
			var txt := TM.flash_text("vyrazene_dvere", "", float(m) * 60.0, Places.label(k) if k != "away" else "ložnice")
			all_txt += txt + " "
			if txt.find("{") >= 0:
				ok = false
	for line in TM.PLACE_FLASH:
		all_txt += String(line) + " "
	var low := all_txt.to_lower()
	for w in BAD_WORDS:
		if low.find(w) >= 0:
			ok = false
	var re := RegEx.new()
	re.compile("[0-9]")
	check(ok and re.search(all_txt) == null, "věty o místě: bez šablonových značek, bez násilných detailů, bez čísel")
	var t = _tm([], 0.8)
	t.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 100.0, "bathroom")
	t.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 101.0, "bathroom")
	var lines: PackedStringArray = t.private_lines(1.0, 102.0)
	var joined := " ".join(lines)
	check(joined.find("(koupelna)") >= 0 and re.search(joined) == null, "soukromý řádek pojmenuje místo slovy, bez čísel", joined.substr(0, 160))
	check(t.private_lines(0.0, 102.0).size() == 0, "vypnutá témata: žádné řádky")


func _test_perf() -> void:
	section("Výkon")
	var t0 := Time.get_ticks_usec()
	var n := 0
	for i in 20000:
		var p := Vector3(float(i % 400) * 0.1 - 20.0, 0, float(i / 400) * 0.5 - 10.0)
		if Places.zone_at(p, true) != "":
			n += 1
	var us := float(Time.get_ticks_usec() - t0) / 20000.0
	check(us < 5.0 and n == 20000, "zone_at %.2f µs na bod" % us)
	var t = _tm(["sikana", "nehoda"], 0.8)
	t.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 100.0, "bedroom")
	t.acquire("vyrazene_dvere", 1.0, "", "", 1.0, 101.0, "bedroom")
	var t1 := Time.get_ticks_usec()
	for i in 20000:
		t.place_weight("bedroom" if i % 2 == 0 else "kitchen", 1.0)
	var us2 := float(Time.get_ticks_usec() - t1) / 20000.0
	check(us2 < 10.0, "place_weight %.2f µs" % us2)


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	add_child(w)
	return w


func _gs() -> Node:
	return get_node_or_null("/root/GameSettings")


func _move(s: Node3D, p: Vector3) -> void:
	s.global_position = Vector3(p.x, s.global_position.y, p.z)


func _room(world: Node3D) -> Dictionary:
	var lot = world.lot
	var a: Vector2i = lot.snap_lattice(Vector2(-12.0, -12.0))
	var b: Vector2i = lot.snap_lattice(Vector2(13.0, 12.0))
	for z in range(a.y, b.y - 12, 3):
		for x in range(a.x, b.x - 12, 3):
			var ws := [[x, z, x + 12, z], [x, z, x, z + 12], [x + 12, z, x + 12, z + 12]]
			var fine := true
			for wq in ws + [[x, z + 12, x + 12, z + 12]]:
				if lot.check_wall(wq[0], wq[1], wq[2], wq[3], false) != "":
					fine = false
					break
			if not fine:
				continue
			var built: Array = []
			var ok := true
			for wq in ws:
				var r: Dictionary = world.lot_apply_action("wall", wq, "Test")
				if not bool(r["ok"]):
					ok = false
					break
				built.append(int(r["wid"]))
			var oid := 0
			if ok:
				var ro: Dictionary = world.lot_apply_action("open", [built[0], "door", 4], "Test")
				ok = bool(ro["ok"])
				oid = int(ro.get("oid", 0))
			if ok:
				var rb: Dictionary = world.lot_apply_action("wall", [x, z + 12, x + 12, z + 12], "Test")
				ok = bool(rb["ok"])
				if ok:
					built.append(int(rb["wid"]))
			if ok:
				var c: Vector2 = lot.origin + (Vector2(x + 6, z + 8) + Vector2(0.5, 0.5)) * LotGrid.CELL
				if Places.zone_at(Vector3(c.x, 0.0, c.y), false) == "garden":
					return {"oid": oid, "cx": c.x, "cz": c.y, "walls": built}
			for wid in built:
				world.lot_apply_action("unwall", [wid], "Test")
	return {}


func _test_world() -> void:
	section("Herní svět")
	var world := _offline_world("PlaceWorld")
	await get_tree().process_frame
	check(world.sims.size() >= 3 and world.has_method("place_key"), "svět s domácností a place_key")
	if world.sims.size() < 3:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var c: Node3D = world.sims[2]
	check(world.place_key(Vector3(4.6, 0, 2.6)) == "bedroom" and world.place_key(Vector3(-5.3, 0, 3.8)) == "bathroom", "svět: pevné zóny")
	# Vpád v ložnici – stopa s místem
	_move(a, Vector3(4.6, 0, 2.0))
	_move(b, Vector3(4.6, 0, 0.5))
	_move(c, Vector3(-20, 0, -20))
	check(a.place_key() == "bedroom", "postava ví, kde je", a.place_key())
	a.mental.stress = 95.0
	a.trauma_acquire("vyrazene_dvere", 0.9, b)
	a.trauma_acquire("vyrazene_dvere", 0.9, b)
	var imp: Dictionary = a.psy.trauma.find("vyrazene_dvere")
	check(not imp.is_empty() and String(imp["place"]) == "bedroom", "vyražené dveře v ložnici: stopa s místem (skutečný SimAgent.trauma_acquire)", str(imp))
	if imp.is_empty():
		world.free()
		return
	imp["sens"] = 0.8
	imp["avoid"] = 0.7
	# Setrvání na místě nic nespustí (vstup už „proběhl“)
	var cnt0 := int(imp["count"])
	clock.total_minutes += 200.0
	a._trauma_tick(1.0)
	check(int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt0, "hned po události: setrvání v ložnici nespustí druhou vlnu")
	# Odchod do kuchyně a návrat
	_move(a, Vector3(-4.0, 0, -3.0))
	clock.total_minutes += 1.0
	a._trauma_tick(1.0)
	check(int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt0, "kuchyně: nic")
	var stress0: float = float(a.mental.stress_sources.get("trauma_cue", 0.0))
	_move(a, Vector3(4.6, 0, 2.6))
	clock.total_minutes += 1.0
	a._trauma_tick(1.0)
	check(int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt0 + 1 and float(a.mental.stress_sources.get("trauma_cue", 0.0)) > stress0,
		"návrat do ložnice: vlna napětí a stres (skutečný _trauma_tick)")
	var thought_ok := false
	for th in a.mental.thoughts:
		if String(th.get("kind", "")) == "inner_trauma" and (String(th["text"]).find("ložnice") >= 0 or String(th["text"]).find("Tady se to stalo") >= 0 or String(th["text"]).find("pokoj") >= 0):
			thought_ok = true
	check(thought_ok, "vtíravá myšlenka o místě (bez podrobností)")
	clock.total_minutes += 1.0
	a._trauma_tick(1.0)
	check(int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt0 + 1, "setrvání v ložnici: žádná další vlna")
	# Spí-li postava, místo se nepočítá; odchod práce = away
	a.away = true
	_move(a, Vector3(-4.0, 0, -3.0))
	clock.total_minutes += 1.0
	a._trauma_tick(1.0)
	a.away = false
	check(a.place_key() != "away" and int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt0 + 1, "mimo parcelu: nic")
	# Plánovač: k posteli v ložnici se nechce, vybere jednolůžko u vchodu
	var w_bed: float = a.trauma_place_weight(Vector3(4.6, 0, 2.6))
	var w_single: float = a.trauma_place_weight(Vector3(-1.9, 0, 3.35))
	check(w_bed < 0.7 and w_bed >= 0.35 and w_single == 1.0, "trauma_place_weight: ložnice %.2f, pokoj u vchodu 1" % w_bed)
	_move(a, Vector3(3.6, 0, 2.6))
	a.needs.values["energy"] = 20.0
	a.needs.values["hunger"] = 90.0
	a.needs.values["hygiene"] = 90.0
	var beds := {}
	var rng := RandomNumberGenerator.new()
	for s in 40:
		rng.seed = 1000 + s
		var ch: Dictionary = Planner.choose(a, a._reachable_objects(world.get_smart_objects()), world.get_sims(), rng, 23)
		if not ch.is_empty() and ch["target"] != null and String(ch["target"].object_tag) == "bed":
			beds[String(ch["target"].display_name)] = int(beds.get(String(ch["target"].display_name), 0)) + 1
	check(beds.has("Jednolůžko") and not beds.has("Postel"), "Planner.choose: postava se stopou spí radši jinde, i když je postel v ložnici blíž", str(beds))
	var bb: Dictionary = {}
	_move(c, Vector3(3.6, 0, 2.6))
	c.needs.values["energy"] = 20.0
	c.needs.values["hunger"] = 90.0
	c.needs.values["hygiene"] = 90.0
	for s in 40:
		rng.seed = 1000 + s
		var ch2: Dictionary = Planner.choose(c, c._reachable_objects(world.get_smart_objects()), world.get_sims(), rng, 23)
		if not ch2.is_empty() and ch2["target"] != null and String(ch2["target"].object_tag) == "bed":
			bb[String(ch2["target"].display_name)] = int(bb.get(String(ch2["target"].display_name), 0)) + 1
	check(bb.has("Postel") and not bb.has("Jednolůžko"), "postava bez stopy jde k nejbližší posteli (regrese výběru objektu)", str(bb))
	# Kritické vyčerpání: tělo má přednost – vyhýbání místu skoro nebrzdí, jde k nejbližší posteli
	a.needs.values["energy"] = 4.0
	var crit := {}
	for s in 40:
		rng.seed = 3000 + s
		var chc: Dictionary = Planner.choose(a, a._reachable_objects(world.get_smart_objects()), world.get_sims(), rng, 23)
		if not chc.is_empty() and chc["target"] != null and String(chc["target"].object_tag) == "bed":
			crit[String(chc["target"].display_name)] = int(crit.get(String(chc["target"].display_name), 0)) + 1
	check(crit.has("Postel") and not crit.has("Jednolůžko"), "kritické vyčerpání: vyhýbání místu skoro nebrzdí (≥ 0,85), postava jde k nejbližší posteli", str(crit))
	a.needs.values["energy"] = 20.0
	# Jediná možnost: postava jde i tam (nikdy zákaz)
	var only: Array = []
	for o in world.get_smart_objects():
		if String(o.display_name) == "Postel":
			only.append(o)
	var got_only := false
	for s in 20:
		rng.seed = 2000 + s
		var ch3: Dictionary = Planner.choose(a, only, [], rng, 23)
		if not ch3.is_empty() and ch3["target"] != null and String(ch3["target"].display_name) == "Postel":
			got_only = true
	check(got_only, "když jiná postel není, postava jde spát i do ložnice (vyhýbání ≠ zákaz)")
	# Místnost postavená hráčem (stěny + dveře) je vlastní místo
	var room := _room(world)
	check(not room.is_empty(), "postavená místnost se stěnami a dveřmi (skutečné lot_apply_action)")
	if not room.is_empty():
		var inside := Vector3(float(room["cx"]), 0.0, float(room["cz"]))
		var bk: String = world.place_key(inside)
		check(bk == "built:%d" % int(room["oid"]) and Places.label(bk) == "pokoj za dveřmi" and world.place_key(Vector3(-20, 0, -20)) == "garden",
			"místnost postavená hráčem = built:<dveře>, venku zahrada", bk)
		_move(c, inside)
		c.mental.stress = 95.0
		c.trauma_acquire("vyrazene_dvere", 1.0, b)
		c.trauma_acquire("vyrazene_dvere", 1.0, b)
		check(String(c.psy.trauma.find("vyrazene_dvere").get("place", "")) == bk, "vpád do postaveného pokoje: stopa si pamatuje ten pokoj")
		_move(c, Vector3(-20, 0, -20))
		var wb0: float = c.trauma_place_weight(inside)
		var r_un: Dictionary = world.lot_apply_action("unopen", [int(room["oid"])], "Test")
		check(bool(r_un.get("ok", false)) and world.place_key(inside) != bk, "po zazdění dveří už to není ta místnost (cache parcely se obnoví)", str(r_un).substr(0, 80))
		check(wb0 < 1.0 and c.trauma_place_weight(inside) == 1.0, "cache míst v SimAgent se po změně stavby přepočítá", "%.2f → %.2f" % [wb0, c.trauma_place_weight(inside)])
	# Přistižení při nevěře: zátěž/stopa s místem
	_move(b, Vector3(4.6, 0, 1.6))
	b.mental.stress = 90.0
	b.on_betrayal(a, c, "caught")
	var rz: Dictionary = b.psy.trauma.find("rozchod")
	var pend: Dictionary = b.psy.trauma.pending.get("rozchod", {})
	check((not rz.is_empty() and String(rz["place"]) == "bedroom") or String(pend.get("place", "")) == "bedroom",
		"přistižení v ložnici zanechá zátěž/stopu „rozchod“ s místem", str(rz) + str(pend))
	# Vypnutá témata
	var gs := _gs()
	if gs != null:
		var prev_persist = gs.persist
		gs.persist = false
		var prev_mode = gs.get_value("mental_health")
		gs.set_value("mental_health", "off", false)
		a.sim_tick(1.0)
		check(a.trauma_place_weight(Vector3(4.6, 0, 2.6)) == 1.0, "vypnutá témata: místo neovlivní výběr")
		var cnt_off := int(a.psy.trauma.find("vyrazene_dvere")["count"])
		_move(a, Vector3(-4.0, 0, -3.0))
		clock.total_minutes += 200.0
		a._trauma_tick(1.0)
		_move(a, Vector3(4.6, 0, 2.6))
		clock.total_minutes += 1.0
		a._trauma_tick(1.0)
		check(int(a.psy.trauma.find("vyrazene_dvere")["count"]) == cnt_off, "vypnutá témata: návrat na místo nic nespustí")
		gs.set_value("mental_health", prev_mode, false)
		gs.persist = prev_persist
		a.sim_tick(1.0)
	# Uložení hry
	var data: Dictionary = GameSave.capture(world, true)
	check(bool(data.get("ok", false)), "GameSave: zachycení", str(data.get("reason", "")))
	var js: Dictionary = (data.get("data", {}) as Dictionary).duplicate(true)
	a.psy.trauma = TM.new()
	var ar: Dictionary = GameSave.apply(world, js, true)
	var ra: Dictionary = world.sims[0].psy.trauma.find("vyrazene_dvere")
	check(bool(ar.get("ok", false)) and not ra.is_empty() and String(ra["place"]) == "bedroom", "místo stopy přežije uložení hry", str(ar).substr(0, 160))
	# Soukromí: veřejné údaje
	var pub := JSON.stringify(world.net.public_spawn_data({"identity": {"first_name": "Ana"}, "mind": {"traumas": ["domaci_nasili"]}, "appearance": {}}))
	check(pub.find("place") < 0 and pub.find("bedroom") < 0 and pub.find("trauma") < 0, "veřejná data spawnu místa stop neobsahují")
	# 12 h simulace bez NaN
	var nan_free := true
	for i in 72:
		clock.total_minutes += 10.0
		for s in world.sims:
			s.sim_tick(10.0)
			if is_nan(s.psy.trauma.arousal):
				nan_free = false
	check(nan_free, "12 h simulace se stopami s místem bez NaN")
	world.free()
