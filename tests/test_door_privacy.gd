extends "res://tests/test_base.gd"
## B4b-2 (25. 11. 2026): soukromí za dveřmi + Blender modely dveří a oken.
## DoorPrivacy (pravidla, odpovědi, snímek + 20 vadných variant + fuzz), LotGrid.enclosing_door (místnost, vnořené
## místnosti, dva vchody, velká oblast, pohled se obnoví, výkon), herní svět (automatický zámek při sprše přes
## skutečné SimAgent._begin_acting, příkaz hráče, partner, někdo uvnitř, uvolnění po konci / pojistce / odchodu /
## cizí změně, klepání přes skutečné SimAgent._walk: moment / neslyší / otevře / odmítne / cooldown / hráčova
## postava, HUD jen vlastníkovi, vypnutý systém = staré chování, disk), modely (křídlo, okna, sklo, náhrada).

const Main := preload("res://main.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const Privacy := preload("res://scripts/sim/door_privacy.gd")
const PrivacyHooks := preload("res://scripts/sim/privacy_hooks.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const AssetLibrary := preload("res://scripts/assets/asset_library.gd")

var clock: Node
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 200.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 1000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-door-privacy-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_rules()
	_test_answers()
	_test_snapshot()
	_test_enclosing()
	await _test_world()
	await _test_player_owner()
	await _test_models()
	clock.running = false
	finish("test_door_privacy")


# ---------------------------------------------------------------- pravidla

func _test_rules() -> void:
	section("DoorPrivacy: pravidla")
	check(Privacy.reason_for("shower") == "shower" and Privacy.reason_for("hide") == "hide" and Privacy.reason_for("sleep") == "sleep"
		and Privacy.reason_for("nap") == "sleep" and Privacy.reason_for("watch_tv") == "" and Privacy.reason_for("sleep_sofa") == "",
		"soukromé činnosti: sprcha, stažení do postele, spánek/zdřímnutí (gauč ne – není to místnost)")
	var bad_keys: Array = [5, null, "", "*", "x".repeat(65), "A\u202Eb", "A\nB", "\uFEFFA", "A\u200Bb"]
	var nbad := 0
	for k in bad_keys:
		if not Privacy.valid_key(k):
			nbad += 1
	check(nbad == bad_keys.size() and Privacy.valid_key("Sim_2") and Privacy.valid_key("Šárka"), "klíče postav: řídicí/bidi/nulová šířka/délka odmítnuty")
	var pv = Privacy.new()
	check(pv.record("Ana", 3, 100.0, "shower") and pv.has_lock("Ana") and pv.who_locked(3) == "Ana", "záznam zámku")
	check(not pv.record("Ana", 4, 100.0, "hide"), "jedna postava = jeden zámek")
	check(not pv.record("Bob", 3, 100.0, "hide"), "jedny dveře = jeden záznam")
	check(not pv.record("Bob", 4, 100.0, "party") and not pv.record("Bob", 0, 100.0, "hide") and not pv.record("Bob", 4, NAN, "hide")
		and not pv.record("Bob", 4, -1.0, "hide") and not pv.record("A\u202E", 4, 1.0, "hide"), "neplatný důvod / oid / čas / klíč")
	check(is_equal_approx(float(pv.lock_of("Ana")["until"]), 100.0 + float(Privacy.REASONS["shower"]["max"])), "pojistka podle důvodu (sprcha 90 min)")
	check(pv.expired(189.0).is_empty() and pv.expired(190.0) == ["Ana"] and pv.expired(50.0).is_empty(), "vypršení na hranici; po přetočení hodin zpět ne")
	var full = Privacy.new()
	for i in Privacy.MAX_LOCKS:
		full.record("S%d" % i, i + 1, 10.0, "hide")
	check(full.locks.size() == Privacy.MAX_LOCKS and not full.record("Extra", 999, 10.0, "hide"), "limit %d zámků" % Privacy.MAX_LOCKS)
	check(pv.release("Ana").get("oid") == 3 and not pv.has_lock("Ana") and pv.release("Ana").is_empty(), "uvolnění vrací záznam, podruhé nic")
	check(pv.can_knock("Bob", "Ana", 500.0), "první zaklepání smí")
	pv.note_knock("Bob", "Ana", "Bob", 500.0, "wait")
	check(not pv.can_knock("Bob", "Ana", 529.0) and pv.can_knock("Bob", "Ana", 530.0) and pv.can_knock("Bob", "Ana", 400.0) and pv.can_knock("Cyril", "Ana", 501.0),
		"cooldown 30 min na dvojici; po přetočení hodin zpět smí; jiný klepající smí")
	for i in 10:
		pv.note_knock("K%d" % i, "Ana", "K%d" % i, 600.0 + i, "refuse")
	check(pv.notices["Ana"].size() == Privacy.NOTICE_MAX and pv.fresh_notices("Ana", 620.0).size() == Privacy.NOTICE_MAX
		and pv.fresh_notices("Ana", 700.0).is_empty() and pv.fresh_notices("Ana", 100.0).is_empty(), "upozornění: nejvýš 4, platí hodinu")
	for i in 100:
		pv.note_knock("X%d" % i, "Y", "X", 1.0, "nonsense")
	check(pv.knocks.size() <= Privacy.MAX_KNOCKS and int(pv.stats["knocks"]) == 111, "paměť klepání omezená; neznámá odpověď do statistik nepadne")


func _test_answers() -> void:
	section("DoorPrivacy: odpovědi na klepání")
	check(Privacy.answer("shower", false, -90.0, 0.0, false, 0.99) == "wait", "sprcha → vždy „moment“ (bez újmy)")
	check(Privacy.answer("sleep", true, 50.0, 50.0, false, 0.5) == "unheard" and Privacy.answer("sleep", true, 50.0, 50.0, false, 0.9) == "refuse",
		"spí: většinou neslyší, výjimečně se vzbudí nevrlý(á)")
	check(Privacy.answer("sleep", false, 99.0, 0.0, true, 0.0) == "refuse", "nespí, ale zamkl(a) se na spaní → neotevře")
	check(Privacy.answer("", false, 100.0, 0.0, true, 0.0) == "refuse", "ruční zámek AI samo nepovolí")
	check(Privacy.open_chance(-30.0, 0.0, true) == 0.0 and Privacy.answer("hide", false, -50.0, 0.0, true, 0.0) == "refuse", "s nepřítelem (≤ −30) nikdy")
	var mono := true
	var prev := -1.0
	for r in range(-29, 101, 10):
		var p := Privacy.open_chance(float(r), 50.0, false)
		if p < prev or p < 0.05 or p > 0.85:
			mono = false
		prev = p
	check(mono, "šance roste se vztahem, v mezích 0,05–0,85")
	check(Privacy.open_chance(40.0, 0.0, false) > Privacy.open_chance(40.0, 100.0, false) and Privacy.open_chance(40.0, 50.0, true) > Privacy.open_chance(40.0, 50.0, false),
		"osamělost a partnerství šanci zvyšují")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var opened_close := 0
	var opened_cold := 0
	for i in 2000:
		if Privacy.answer("hide", false, 80.0, 30.0, false, rng.randf()) == "open":
			opened_close += 1
		if Privacy.answer("hide", false, 0.0, 90.0, false, rng.randf()) == "open":
			opened_cold += 1
	check(opened_close > 1100 and opened_close < 1700 and opened_cold < 350 and opened_cold > 150,
		"rozložení: blízký člověk ~70 %, cizí ~12 %", "%d / %d z 2000" % [opened_close, opened_cold])


# ---------------------------------------------------------------- snímek

func _test_snapshot() -> void:
	section("DoorPrivacy: uložení, vadné snímky, fuzz")
	var pv = Privacy.new()
	pv.record("Ana", 3, 100.0, "shower")
	pv.record("Bob", 7, 120.5, "sleep")
	pv.note_knock("Bob", "Ana", "Bob", 101.0, "wait")
	var d: Dictionary = pv.to_dict()
	var back = Privacy.new()
	back.from_dict(JSON.parse_string(JSON.stringify(d)))
	check(back.load_note == "" and JSON.stringify(back.to_dict()) == JSON.stringify(d), "round-trip přes JSON (int z JSON jako float)")
	check(back.knocks.is_empty() and back.notices.is_empty(), "klepání a upozornění se neukládají (krátkodobá)")
	var empty = Privacy.new()
	empty.from_dict({})
	check(empty.load_note == "" and empty.locks.is_empty(), "starší save bez sekce = čistý start")
	var fut = d.duplicate(true)
	fut["version"] = 99
	empty.from_dict(fut)
	check(empty.load_note == "future_version" and empty.locks.is_empty(), "budoucí verze se zahodí")
	var muts: Array = [
		func(x): x["extra"] = 1,
		func(x): x.erase("stats"),
		func(x): x["version"] = "1",
		func(x): x["locks"] = [],
		func(x): x["locks"]["Ana"]["oid"] = 0,
		func(x): x["locks"]["Ana"]["oid"] = 1.5,
		func(x): x["locks"]["Ana"]["reason"] = "party",
		func(x): x["locks"]["Ana"]["since"] = NAN,
		func(x): x["locks"]["Ana"]["until"] = INF,
		func(x): x["locks"]["Ana"]["until"] = 50.0,
		func(x): x["locks"]["Ana"]["until"] = 100.0 + 91.0,
		func(x): x["locks"]["Ana"]["since"] = -5.0,
		func(x): x["locks"]["Ana"]["x"] = 1,
		func(x): x["locks"]["Bob"]["oid"] = 3,
		func(x): x["locks"]["A\u202Ena"] = x["locks"]["Ana"].duplicate(),
		func(x): x["locks"]["*"] = {"oid": 9, "since": 1.0, "until": 2.0, "reason": "hide"},
		func(x): x["stats"]["knocks"] = -1,
		func(x): x["stats"]["bogus"] = 1,
		func(x): x["stats"].erase("open"),
		func(x): x["locks"]["Ana"]["reason"] = 5,
	]
	var rejected := 0
	for m in muts:
		var c: Dictionary = d.duplicate(true)
		m.call(c)
		var t = Privacy.new()
		t.from_dict(c)
		if t.load_note == "invalid" and t.locks.is_empty():
			rejected += 1
	check(rejected == muts.size(), "%d vadných variant odmítnuto celých" % muts.size(), "%d/%d" % [rejected, muts.size()])
	var many := {}
	for i in Privacy.MAX_LOCKS + 1:
		many["S%d" % i] = {"oid": i + 1, "since": 1.0, "until": 2.0, "reason": "hide"}
	var big: Dictionary = d.duplicate(true)
	big["locks"] = many
	check(not Privacy.validate_snapshot(big), "víc než MAX_LOCKS záznamů odmítnuto")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var vals: Array = [null, 0, -1, 1.5, NAN, INF, "", "x", "*", [], {}, true, 1e12, "shower", "A\u202E"]
	var crash_free := true
	var accepted_valid := true
	for i in 300:
		var c2: Dictionary = d.duplicate(true)
		var path := rng.randi() % 4
		var v = vals[rng.randi() % vals.size()]
		match path:
			0:
				c2[["version", "locks", "stats", "zz"][rng.randi() % 4]] = v
			1:
				c2["locks"]["Ana"][["oid", "since", "until", "reason", "q"][rng.randi() % 5]] = v
			2:
				c2["stats"][Privacy.STAT_KEYS[rng.randi() % Privacy.STAT_KEYS.size()]] = v
			3:
				c2["locks"][str(v) if v != null else "null"] = {"oid": v, "since": 1.0, "until": 2.0, "reason": "hide"}
		var t2 = Privacy.new()
		t2.from_dict(c2)
		if t2.load_note == "":
			# přijatý snímek musí být sám platný
			if not Privacy.validate_snapshot(t2.to_dict()):
				accepted_valid = false
		elif not t2.locks.is_empty():
			crash_free = false
	check(crash_free and accepted_valid, "fuzz 300: odmítnuté nic nenačtou, přijaté jsou samy platné")


# ---------------------------------------------------------------- místnosti

func _syn():
	var lot = LotGrid.new()
	lot.setup(Vector2.ZERO, Vector2(25.0, 10.0))
	lot.rebuild()
	lot.funds = LotGrid.MAX_FUNDS
	return lot


func _box(lot, x0: int, z0: int, x1: int, z1: int, door_at: int) -> int:
	lot.build_wall(x0, z0, x1, z0, 1000.0)
	lot.build_wall(x0, z0, x0, z1, 1000.0)
	lot.build_wall(x1, z0, x1, z1, 1000.0)
	var wid: int = lot.next_wid - 3
	var r: Dictionary = lot.build_opening(wid, "door", door_at, 1000.0)
	lot.build_wall(x0, z1, x1, z1, 1000.0)
	return int(r.get("oid", 0))


func _pt(lot, cx: float, cz: float) -> Vector2:
	return lot.origin + Vector2(cx, cz) * LotGrid.CELL


func _test_enclosing() -> void:
	section("LotGrid.enclosing_door")
	var lot = _syn()
	check(lot.enclosing_door(_pt(lot, 5, 5)).is_empty(), "bez dveří nic")
	var oid := _box(lot, 10, 10, 22, 22, 4)
	var enc: Dictionary = lot.enclosing_door(_pt(lot, 16.5, 16.5))
	check(oid > 0 and int(enc.get("oid", 0)) == oid and int(enc["cells"]) == 144, "místnost 12 × 12 buněk za jedněmi dveřmi", str(enc))
	check(lot.enclosing_door(_pt(lot, 40, 5)).is_empty(), "venku nic")
	check(lot.enclosing_door(_pt(lot, 16.5, 16.5), 100).is_empty(), "oblast nad limit (byt) se nezamyká")
	check(lot.enclosing_door(Vector2(NAN, 1.0)).is_empty() and lot.enclosing_door(Vector2(-500, -500)).is_empty(), "neplatný / mimo mřížku bod")
	# Vnořené: byt 24 × 16 buněk s vchodem, uvnitř koupelna 8 × 8 s vlastními dveřmi.
	var lot2 = _syn()
	var flat := _box(lot2, 50, 4, 74, 20, 10)
	var bath := _box(lot2, 64, 8, 72, 16, 2)
	var e2: Dictionary = lot2.enclosing_door(_pt(lot2, 68.5, 12.5))
	check(flat > 0 and bath > 0 and int(e2.get("oid", 0)) == bath and int(e2["cells"]) == 64, "vnořená koupelna: vybere vnitřní dveře, ne vchod do bytu", str(e2))
	var e3: Dictionary = lot2.enclosing_door(_pt(lot2, 55.5, 8.5))
	check(int(e3.get("oid", 0)) == flat and int(e3["cells"]) == 384, "v bytě mimo koupelnu → vchod bytu (384 buněk, pod limitem)", str(e3))
	# Druhé dveře do koupelny → žádné jedny ji neuzavírají.
	var bottom: int = lot2.next_wid - 1
	var r2: Dictionary = {}
	for at in [3, 2, 4]:
		if lot2.check_opening(bottom, "door", at) == "":
			r2 = lot2.build_opening(bottom, "door", at, 1000.0)
			break
	var e4: Dictionary = lot2.enclosing_door(_pt(lot2, 68.5, 12.5))
	check(bool(r2.get("ok", false)) and int(e4.get("oid", 0)) == flat, "koupelna se dvěma dveřmi už vlastní místnost není (zbývá vchod bytu)", str(e4))
	lot.nav_viewer = "Ana"
	lot.enclosing_door(_pt(lot, 16.5, 16.5))
	check(lot.nav_viewer == "Ana" and lot._nav_unlock == 0, "pohled navigace se obnoví")
	lot.nav_viewer = ""
	# Zámek na dveřích nevadí výpočtu (pohled bez zámků).
	lot.set_lock(oid, "*", [])
	check(int(lot.enclosing_door(_pt(lot, 16.5, 16.5)).get("oid", 0)) == oid, "výpočet ignoruje zámky")
	# Výkon: mnoho dveří.
	var full = _syn()
	for row in 6:
		for col in 5:
			var wr: Dictionary = full.build_wall(col * 20, 2 + row * 6, col * 20 + 16, 2 + row * 6, 1000.0)
			if bool(wr["ok"]):
				full.build_opening(int(wr["wid"]), "door", 1, 1000.0)
	var t0 := Time.get_ticks_usec()
	for i in 5:
		full._enclosing_cache.clear()
		full.enclosing_door(_pt(full, 7.5, 5.5))
	var ms := float(Time.get_ticks_usec() - t0) / 5000.0
	var r_first: Dictionary = full.enclosing_door(_pt(full, 7.5, 5.5))
	var t1 := Time.get_ticks_usec()
	var r_cached: Dictionary = full.enclosing_door(_pt(full, 7.5, 5.5))
	var us_cached := Time.get_ticks_usec() - t1
	r_cached["oid"] = -1
	check(full.enclosing_door(_pt(full, 7.5, 5.5)) == r_first and us_cached < 2000, "cache: stejný výsledek, kopie (úprava výsledku cache nezmění), %d µs" % us_cached)
	check(int(lot.enclosing_door(_pt(lot, 16.5, 16.5)).get("oid", 0)) == oid, "místnost v cache")
	lot.set_lock(oid, "", [])
	lot.remove_opening(oid, 1000.0)
	check(not lot.openings.has(oid) and lot.enclosing_door(_pt(lot, 16.5, 16.5)).is_empty(), "po vybourání dveří se stará odpověď z cache nepoužije")
	check(full.openings.size() >= 25 and ms < 40.0, "výkon: %d dveří, %.1f ms na dotaz (< 40)" % [full.openings.size(), ms])


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String, script: Script = Main) -> Node3D:
	var w := Node3D.new()
	w.set_script(script)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	add_child(w)
	return w


## Místnost 12 × 12 buněk s dveřmi (jako test_door_locks). {} = nenašlo se.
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
				var ab: Array = lot.opening_world(lot.openings[oid])
				var dc: Vector2 = ((ab[0] as Vector2) + (ab[1] as Vector2)) * 0.5
				return {"oid": oid, "cx": c.x, "cz": c.y, "walls": built, "door": dc, "out": dc + Vector2(0.0, -1.5)}
			for wid in built:
				world.lot_apply_action("unwall", [wid], "Test")
	return {}


func _act(s: Node3D, id: String) -> void:
	s.current_action = ActionLibrary.get_action(id).duplicate(true)
	s.target = null
	s.by_player = false
	s._begin_acting()


func _stop(s: Node3D) -> void:
	s.current_action = {}
	s.target = null
	s.state = 0


## B jde k cíli uvnitř místnosti (skutečné SimAgent._walk); vrací dummy cíl.
func _walk_in(world: Node3D, b: Node3D, inside: Vector3, outside: Vector3) -> Node3D:
	var dummy := Node3D.new()
	dummy.name = "PrivTarget%d" % randi()
	world.add_child(dummy)
	dummy.global_position = inside
	b.global_position = outside
	b.current_action = {"id": "test_priv_walk", "label": "Test"}
	b.target = dummy
	b.target_point = inside
	b.walk_elapsed = 0.0
	b._walk(0.1)
	return dummy


## Předpověď odpovědi z kopie RNG zamčené postavy (stejný výpočet jako PrivacyHooks.knock).
func _predict(world: Node3D, locker: Node3D, knocker: Node3D, reason: String, asleep: bool) -> String:
	var r2 := RandomNumberGenerator.new()
	r2.seed = locker.rng.seed
	r2.state = locker.rng.state
	var partner: bool = String(world.dynamics.romance.partner_of(String(locker.sim_name))) == String(knocker.sim_name)
	return Privacy.answer(reason, asleep, float(locker.relationships.get(knocker.sim_name, 0.0)),
		float(locker.needs.get_value("social")), partner, r2.randf())


func _test_world() -> void:
	section("Herní svět: automatický zámek a klepání")
	var world := _offline_world("PrivWorld")
	await get_tree().process_frame
	var lot = world.lot
	var pv = world.dynamics.privacy
	check(pv != null and world.sims.size() >= 3, "domácnost má soukromí a aspoň tři postavy")
	var room := _room(world)
	check(not room.is_empty(), "místnost s dveřmi", str(room))
	if room.is_empty() or world.sims.size() < 3:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var c: Node3D = world.sims[2]
	var home_b: Vector3 = b.global_position
	var oid: int = room["oid"]
	var inside := Vector3(float(room["cx"]), a.global_position.y, float(room["cz"]))
	var outside := Vector3((room["out"] as Vector2).x, b.global_position.y, (room["out"] as Vector2).y)
	var key := String(a.name)
	var b_key := String(b.name)
	var c_key := String(c.name)
	a.global_position = inside
	# Skutečné _begin_acting → hook → zámek.
	_act(a, "shower")
	check(lot.lock_of(oid) == key and pv.has_lock(key) and String(pv.lock_of(key)["reason"]) == "shower" and int(pv.stats["auto_locks"]) == 1,
		"sprcha: AI se zamkne osobním zámkem (přes _begin_acting)", lot.lock_of(oid))
	check(PrivacyHooks.tick(world) == 0 and lot.lock_of(oid) == key, "dokud se sprchuje, zůstává zamčeno")
	var lines: PackedStringArray = world.relationship_lines(a)
	check(" ".join(lines).find("Zamčeno kvůli soukromí (sprcha)") >= 0, "HUD vlastníka: proč je zamčeno", " | ".join(lines))
	check(" ".join(world.relationship_lines(b)).find("soukromí") < 0, "HUD jiné postavy o tom nic neví")
	# Klepání při sprše → „moment“.
	var rel0 := float(b.relationships.get(a.sim_name, 0.0))
	var k0 := int(pv.stats["knocks"])
	var d1 := _walk_in(world, b, inside, outside)
	check(int(pv.stats["knocks"]) == k0 + 1 and int(pv.stats["wait"]) == 1 and b.mood.has_moodlet("obsazeno"), "B zaklepe: „moment, jsem ve sprše“")
	check(is_equal_approx(float(b.relationships.get(a.sim_name, 0.0)), rel0) and not b.mood.has_moodlet("zamceno_" + key), "čekání na sprchu vztah nepoškodí")
	check(b.nav_blocked.has(d1.get_instance_id()) and absf(float(b.nav_blocked[d1.get_instance_id()]) - (float(clock.total_minutes) + 25.0)) < 0.01,
		"B to zkusí znovu za 25 min (ne za 2 h)")
	check(lot.lock_of(oid) == key, "dveře zůstávají zamčené")
	var notes := " ".join(world.relationship_lines(a))
	check(notes.find("Na dveře klepe") >= 0 and notes.find("moment") >= 0, "A v HUD vidí, kdo klepal a co odpověděl(a)", notes)
	d1.free()
	# Cooldown: druhý pokus hned → nic nového.
	var d2 := _walk_in(world, b, inside, outside)
	check(int(pv.stats["knocks"]) == k0 + 1 and b.target == null, "do 30 min se znovu neklepe (B to jen vzdá)")
	d2.free()
	# Konec sprchy přes skutečné _finish → tick odemkne.
	a._finish(false)
	PrivacyHooks.tick(world)
	check(lot.lock_of(oid) == "" and not pv.has_lock(key) and int(pv.stats["auto_unlocks"]) == 1, "po sprše se samo odemkne")
	# Příkaz hráče se nezamyká sám.
	a.current_action = ActionLibrary.get_action("shower").duplicate(true)
	a.by_player = true
	a.target = null
	a._begin_acting()
	check(lot.lock_of(oid) == "" and not pv.has_lock(key), "přímý příkaz hráče: zamyká jen hráč sám")
	a.by_player = false
	_stop(a)
	# Někdo jiný uvnitř → nezamkne (lock_traps).
	c.global_position = inside + Vector3(0.5, 0, 0)
	check(PrivacyHooks.on_action_started(world, a, {"id": "hide"}) == "lock_traps" and lot.lock_of(oid) == "", "s někým uvnitř se nezamkne (zavřel by ho)")
	c.global_position = home_b + Vector3(1.0, 0, 0)
	# Mimo místnost → nic.
	var home_a := inside + Vector3(0, 0, 30.0)
	a.global_position = home_a
	check(PrivacyHooks.on_action_started(world, a, {"id": "hide"}) in ["no_room"], "mimo malou místnost se nezamyká")
	a.global_position = inside
	# Spánek s partnerem doma → nezamyká se.
	var rr: Dictionary = world.dynamics.romance._rec(String(a.sim_name), String(b.sim_name), true)
	rr["status"] = "partners"
	check(PrivacyHooks.on_action_started(world, a, {"id": "sleep"}) == "partner", "spí-li s partnerem v domě, ložnici nezamyká")
	b.away = true
	check(PrivacyHooks.on_action_started(world, a, {"id": "nap"}) == "" and lot.lock_of(oid) == key, "partner v práci → zdřímnutí zamkne")
	b.away = false
	world.privacy_set_lock(oid, "")
	pv.release(key)
	rr["status"] = ""
	# Spánek: neslyší / vzbudí se.
	_act(a, "sleep")
	check(lot.lock_of(oid) == key and String(pv.lock_of(key)["reason"]) == "sleep", "spánek: zamčeno")
	clock.total_minutes += 40.0
	var want := _predict(world, a, b, "sleep", true)
	var rel1 := float(b.relationships.get(a.sim_name, 0.0))
	var d3 := _walk_in(world, b, inside, outside)
	var rel2 := float(b.relationships.get(a.sim_name, 0.0))
	if want == "unheard":
		check(int(pv.stats["unheard"]) == 1 and b.mood.has_moodlet("nikdo_neotvira") and is_equal_approx(rel1, rel2), "spí → neslyší, bez újmy na vztahu")
	else:
		check(int(pv.stats["refuse"]) == 1 and rel2 < rel1, "spí → vzbudí se nevrlý(á) a odmítne (bolí)")
	d3.free()
	# Pojistka: spánek přes 12 h.
	clock.total_minutes += float(Privacy.REASONS["sleep"]["max"]) + 1.0
	PrivacyHooks.tick(world)
	check(lot.lock_of(oid) == "" and not pv.has_lock(key) and int(pv.stats["expired"]) == 1, "pojistka: po 12 h se odemkne i bez konce spánku")
	_stop(a)
	# Stažení do postele + blízký člověk + osamělost → otevře (seed, kde to vyjde).
	a.relationships[b.sim_name] = 90.0
	a.needs.values["social"] = 0.0
	_act(a, "hide")
	check(lot.lock_of(oid) == key and String(pv.lock_of(key)["reason"]) == "hide", "„chce být o samotě“: zamčeno")
	var seed_ok := false
	for sd in range(1, 200):
		a.rng.seed = sd
		if _predict(world, a, b, "hide", false) == "open":
			a.rng.seed = sd
			seed_ok = true
			break
	clock.total_minutes += 40.0
	var rel3 := float(b.relationships.get(a.sim_name, 0.0))
	var d4 := _walk_in(world, b, inside, outside)
	check(seed_ok and lot.lock_of(oid) == "" and not pv.has_lock(key) and int(pv.stats["open"]) == 1, "blízkému člověku otevře (odemkne, záznam pryč)")
	check(not b.nav_blocked.has(d4.get_instance_id()) and is_equal_approx(float(b.relationships.get(a.sim_name, 0.0)), rel3)
		and a.mood.has_moodlet("nekdo_prisel"), "B může dovnitř hned; A drobná útěcha; vztah bez trestu")
	d4.free()
	_stop(a)
	# Nepřítel → odmítne (vztah −2, A slyší bušení).
	a.relationships[c.sim_name] = -60.0
	_act(a, "hide")
	clock.total_minutes += 40.0
	var rel4 := float(c.relationships.get(a.sim_name, 0.0))
	var d5 := _walk_in(world, c, inside, outside)
	check(int(pv.stats["refuse"]) >= 1 and float(c.relationships.get(a.sim_name, 0.0)) < rel4 and lot.lock_of(oid) == key and c.mood.has_moodlet("zamceno_" + key),
		"člověku, se kterým je na ostří nože, neotevře (bolí ve vztahu)")
	d5.free()
	# Cizí změna zámku (hráč odemkne) → záznam se jen zapomene.
	world.lot_apply_action("lock", [oid, ""], "Test")
	PrivacyHooks.tick(world)
	check(not pv.has_lock(key) and lot.lock_of(oid) == "" and int(pv.stats["dropped"]) == 1, "hráč zámek změnil → automatika ho nepřepisuje, jen zapomene")
	# Odchod z parcely → odemkne.
	_act(a, "hide")
	a.away = true
	PrivacyHooks.tick(world)
	check(lot.lock_of(oid) == "" and not pv.has_lock(key), "postava odešla (práce) → odemčeno")
	a.away = false
	_stop(a)
	# Disk: záznam i zámek přežijí uložení; nekonzistentní záznam po načtení zmizí.
	_act(a, "hide")
	var saved: Dictionary = world.save_game("manual")
	check(bool(saved.get("ok", false)), "uloženo", str(saved))
	world.privacy_set_lock(oid, "")
	pv.release(key)
	var loaded: Dictionary = world.load_game("manual")
	pv = world.dynamics.privacy
	# Načtení staví postavy znovu – staré uzly jsou pryč.
	a = world.find_sim(key)
	b = world.find_sim(b_key)
	c = world.find_sim(c_key)
	check(a != null and b != null and c != null, "postavy po načtení nalezeny podle jména uzlu")
	if a == null or b == null:
		world.free()
		return
	check(bool(loaded.get("ok", false)) and pv.has_lock(key) and world.lot.lock_of(oid) == key, "zámek kvůli soukromí po načtení z disku", str(loaded))
	world.lot.set_lock(oid, "", [])
	PrivacyHooks.tick(world)
	check(not pv.has_lock(key), "záznam bez zámku na parcele se po načtení zapomene")
	_stop(a)
	# Vypnutý systém = staré chování (bez automatiky, klepání postaru).
	world.privacy_enabled = false
	_act(a, "hide")
	check(lot.lock_of(oid) == "" and world.privacy_knock(b, a).is_empty() and world.privacy_action_started(a, {"id": "hide"}) == "off", "vypnuto: nic se nezamyká, klepání postaru")
	world.privacy_enabled = true
	_stop(a)
	# Výkon automatického zámku v herním světě.
	a.global_position = inside
	var t0 := Time.get_ticks_usec()
	world.privacy_action_started(a, {"id": "hide"})
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	check(lot.lock_of(oid) == key and ms < 60.0, "automatický zámek ve světě %.1f ms (< 60)" % ms)
	world.free()


func _test_player_owner() -> void:
	section("Hráčova postava v síti: rozhoduje hráč")
	var src := GDScript.new()
	src.source_code = "extends \"res://main.gd\"\nvar fake_owner := \"\"\nfunc _net_owner(s: Node) -> int:\n\treturn 7 if s != null and String(s.name) == fake_owner else 0\n"
	check(src.reload() == OK, "testovací svět s podvrženým vlastníkem postavy")
	var world := _offline_world("PrivOwner", src)
	await get_tree().process_frame
	var room := _room(world)
	if room.is_empty() or world.sims.size() < 2:
		check(false, "místnost pro test vlastníka")
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var oid: int = room["oid"]
	var inside := Vector3(float(room["cx"]), a.global_position.y, float(room["cz"]))
	var outside := Vector3((room["out"] as Vector2).x, b.global_position.y, (room["out"] as Vector2).y)
	a.global_position = inside
	world.set("fake_owner", String(a.name))
	a.relationships[b.sim_name] = 95.0
	_act(a, "hide")
	var rel0 := float(b.relationships.get(a.sim_name, 0.0))
	var d := _walk_in(world, b, inside, outside)
	var pv = world.dynamics.privacy
	check(int(pv.stats["player"]) == 1 and world.lot.lock_of(oid) == String(a.name) and is_equal_approx(float(b.relationships.get(a.sim_name, 0.0)), rel0),
		"hráčova postava neodpoví sama: zámek trvá, vztah beze změny")
	check(" ".join(world.relationship_lines(a)).find("režimu zařizování") >= 0, "hráč dostane upozornění v HUD")
	d.free()
	world.free()


# ---------------------------------------------------------------- modely

func _mesh_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var xf: Transform3D = root.global_transform.affine_inverse() * m.global_transform
		var bb: AABB = xf * m.get_aabb()
		out = bb if first else out.merge(bb)
		first = false
	return out


func _test_models() -> void:
	section("Blender modely dveří a oken")
	check(AssetLibrary.has_model("door_leaf") and AssetLibrary.has_model("window_1000") and AssetLibrary.has_model("window_1500"), "GLB v assets/models")
	var leaf := AssetLibrary.instantiate("door_leaf")
	add_child(leaf)
	var bb := _mesh_aabb(leaf)
	check(absf(bb.position.x + 0.0125) < 0.01 and absf(bb.end.x - 0.87) < 0.01 and absf(bb.position.y) < 0.01 and absf(bb.end.y - 1.978) < 0.01,
		"křídlo: pant v x = 0, šířka 0,87 m, výška 1,978 m", str(bb))
	var tris := 0
	for mi in leaf.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			tris += (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	check(tris > 1000 and tris < 8000, "rozpočet trojúhelníků křídla (%d)" % tris)
	leaf.queue_free()
	var world := _offline_world("PrivModels")
	await get_tree().process_frame
	var room := _room(world)
	var lot = world.lot
	var hinge: Node3D = null
	for wid in room.get("walls", []):
		var wn: Node3D = world.wall_node(int(wid))
		if wn != null and wn.get_node_or_null("Door_%d/Hinge" % int(room["oid"])) != null:
			hinge = wn.get_node("Door_%d/Hinge" % int(room["oid"]))
	var leaf_node: Node = hinge.get_node_or_null("Leaf") if hinge != null else null
	check(leaf_node != null and String(leaf_node.get_meta("lot_model", "")) == "door_leaf" and hinge.get_node_or_null("Handle") == null,
		"dveře ve světě používají Blender křídlo (jméno Leaf zůstává)")
	# Okno na volné stěně místnosti.
	var side: int = int(room["walls"][1])
	var ow: Dictionary = {}
	for at in [3, 4, 5, 2, 6]:
		if lot.check_opening(side, "window", at) == "":
			ow = world.lot_apply_action("open", [side, "window", at], "Test")
			break
	check(bool(ow.get("ok", false)), "okno osazeno", str(ow))
	if bool(ow.get("ok", false)):
		var wnode: Node3D = world.wall_node(side)
		var holder: Node = wnode.get_node_or_null("Window_%d" % int(ow["oid"])) if wnode != null else null
		var model: Node = holder.get_node_or_null("WindowModel") if holder != null else null
		var glass_ok := false
		if model != null:
			for mi in model.find_children("*", "MeshInstance3D", true, false):
				if String(mi.name).ends_with("_glass") and (mi as MeshInstance3D).material_override == world._open_mats[2] \
						and (mi as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					glass_ok = true
		check(model != null and String(model.get_meta("lot_model", "")) == "window_1000" and holder.get_node_or_null("JambA") == null
			and holder.get_node_or_null("Glass") == null, "okno ve světě = Blender model (bez procedurálních krabic)")
		check(glass_ok, "sklo: sdílený skleněný materiál, bez stínu")
		check(wnode.get_node_or_null("WindowCollision_%d" % int(ow["oid"])) != null, "okno má dál kolizi přes celý otvor")
		if model != null:
			var mb := _mesh_aabb(model as Node3D)
			check(absf(mb.size.x - 1.08) < 0.02 and absf((model as Node3D).position.y - 0.9) < 0.001, "okno 1,0 m + parapet, sedí na parapetní výšce", str(mb))
	# Náhrada bez modelů.
	world.opening_models = false
	world._wall_nodes.clear()
	for ch in world._lot_root.get_children():
		if ch.has_meta("lot_wall"):
			ch.free()
	world.lot_sync_nodes()
	var h2: Node = null
	for wid in room.get("walls", []):
		var wn2: Node3D = world.wall_node(int(wid))
		if wn2 != null and wn2.get_node_or_null("Door_%d/Hinge" % int(room["oid"])) != null:
			h2 = wn2.get_node("Door_%d/Hinge" % int(room["oid"]))
	check(h2 != null and h2.get_node_or_null("Leaf") is MeshInstance3D and h2.get_node_or_null("Handle") != null, "bez modelů procedurální náhrada (dedikovaný server)")
	world.free()
