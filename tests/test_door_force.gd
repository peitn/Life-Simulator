extends "res://tests/test_base.gd"
## B4b-3 (26. 11. 2026): trucování za zamčenými dveřmi po hádce a vyražení dveří.
## DoorPrivacy v2 (sulk + from, paměť hádek, rozbité dveře, šance otevřít / vyrazit, snímek v2, migrace v1,
## vadné varianty, fuzz), herní svět (hádka → trucování přes skutečné _begin_acting, tah utility AI, klepání soka,
## vyražení hráčem přes NetSession.handle_lot_action i přímo, důsledky pro oběť / svědky / aktéra / napětí,
## rozbité dveře nejdou zamknout, oprava z rozpočtu, zámečník po dni jen když je na něj, AI vyražení přes
## skutečné SimAgent._walk → _locked_out (statisticky), max 1×/den, uložení na disk, HUD, vypnutý systém).

const Main := preload("res://main.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const Privacy := preload("res://scripts/sim/door_privacy.gd")
const PrivacyHooks := preload("res://scripts/sim/privacy_hooks.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const UtilityPlanner := preload("res://scripts/sim/utility_planner.gd")

var clock: Node
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 240.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 2000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-door-force-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_rules()
	_test_chances()
	_test_snapshot()
	await _test_world()
	clock.running = false
	finish("test_door_force")


# ---------------------------------------------------------------- pravidla

func _test_rules() -> void:
	section("DoorPrivacy v2: trucování, hádky, rozbité dveře")
	check(Privacy.VERSION == 2 and Privacy.REASONS.has("sulk") and float(Privacy.REASONS["sulk"]["max"]) == 180.0, "verze 2, důvod „sulk“ s pojistkou 3 h")
	var pv = Privacy.new()
	check(not pv.record("Ana", 3, 100.0, "sulk") and not pv.record("Ana", 3, 100.0, "sulk", "Ana") and not pv.record("Ana", 3, 100.0, "sulk", "A\u202Eb"),
		"trucování potřebuje platného soka (ne sebe, ne bidi)")
	check(pv.record("Ana", 3, 100.0, "sulk", "Bob") and String(pv.lock_of("Ana")["from"]) == "Bob" and int(pv.stats["sulks"]) == 1, "záznam trucování nese soka")
	check(pv.record("Cyril", 4, 100.0, "hide", "Bob") and String(pv.lock_of("Cyril")["from"]) == "", "u jiného důvodu se sok neukládá")
	# Hádky
	check(pv.note_conflict("Ana", "Bob", 200.0) and pv.sulk_partner("Ana", 200.0) == "Bob" and pv.sulk_partner("Bob", 250.0) == "Ana", "hádku si pamatují obě strany")
	check(pv.sulk_partner("Ana", 320.0) == "Bob" and pv.sulk_partner("Ana", 320.1) == "" and pv.sulk_partner("Ana", 150.0) == "", "platí 2 h; po přetočení hodin zpět ne")
	check(not pv.note_conflict("Ana", "Ana", 1.0) and not pv.note_conflict("", "Bob", 1.0) and not pv.note_conflict("Ana", "Bob", NAN) and not pv.note_conflict("A\nB", "Bob", 1.0),
		"neplatná hádka se nezapíše")
	var f0: float = pv.conflict_freshness("Ana", 200.0)
	var f1: float = pv.conflict_freshness("Ana", 260.0)
	check(is_equal_approx(f0, 1.0) and is_equal_approx(f1, 0.5) and pv.conflict_freshness("Ana", 400.0) == 0.0, "čerstvost hádky 1 → 0 za 2 h")
	pv.note_conflict("Ana", "Cyril", 300.0)
	check(pv.sulk_partner("Ana", 310.0) == "Cyril" and pv.sulk_partner("Bob", 310.0) == "Ana", "novější hádka přepíše starší (Bob si tu svou pamatuje dál)")
	check(pv.prune_conflicts(1000.0) == 3 and pv.conflicts.is_empty(), "staré hádky se zapomenou")
	for i in 50:
		pv.note_conflict("X%d" % i, "Y%d" % i, 500.0)
	check(pv.conflicts.size() <= Privacy.MAX_CONFLICTS, "paměť hádek omezená (%d)" % Privacy.MAX_CONFLICTS)
	# Rozbité dveře
	var pb = Privacy.new()
	pb.record("Ana", 9, 10.0, "hide")
	check(pb.break_door(9, "Bob", 20.0) and pb.is_broken(9) and not pb.has_lock("Ana") and int(pb.stats["forced"]) == 1, "vyražení: dveře rozbité, záznam soukromí na nich zaniká")
	check(not pb.break_door(9, "Bob", 21.0) and not pb.break_door(0, "Bob", 1.0) and not pb.break_door(5, "", 1.0) and not pb.break_door(5, "Bob", INF), "znovu / neplatně nejde")
	check(not pb.record("Cyril", 9, 30.0, "shower"), "na vyražené dveře se nikdo automaticky nezamkne")
	check(pb.due_repairs(20.0 + Privacy.AUTO_REPAIR_AFTER - 1.0).is_empty() and pb.due_repairs(20.0 + Privacy.AUTO_REPAIR_AFTER) == [9]
		and pb.due_repairs(5.0).is_empty(), "zámečník až po dni (po přetočení hodin zpět ne)")
	check(pb.repair(9) and not pb.is_broken(9) and not pb.repair(9) and int(pb.stats["repaired"]) == 1, "oprava; podruhé nic")
	for i in Privacy.MAX_BROKEN + 3:
		pb.break_door(100 + i, "Bob", 1.0)
	check(pb.broken.size() == Privacy.MAX_BROKEN, "nejvýš %d rozbitých dveří" % Privacy.MAX_BROKEN)
	check(pb.can_force_today("Bob", 3) and (func(): pb.note_force_day("Bob", 3); return not pb.can_force_today("Bob", 3) and pb.can_force_today("Bob", 4)).call(),
		"AI vyrazí dveře nejvýš jednou za den")


func _test_chances() -> void:
	section("Šance: otevřít sokovi, vyrazit dveře")
	var okb := true
	for rel in range(-100, 101, 10):
		for fg in [-1.0, -0.2, 0.0, 0.2, 5.0, NAN]:
			var p := Privacy.sulk_open_chance(float(rel), fg)
			if p < 0.0 or p > 0.35 or (rel <= -30 and p != 0.0):
				okb = false
	check(okb, "sokovi otevře nejvýš 35 %, s nepřítelem nikdy (i s divnými vstupy)")
	check(Privacy.sulk_open_chance(60.0, 0.2) > Privacy.sulk_open_chance(60.0, -0.2) and Privacy.sulk_open_chance(80.0, 0.0) > Privacy.sulk_open_chance(10.0, 0.0),
		"odpouštění a vztah šanci zvyšují")
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var opp := 0
	var other := 0
	for i in 2000:
		if Privacy.answer("sulk", false, 50.0, 50.0, false, rng.randf(), true, 0.0) == "open":
			opp += 1
		if Privacy.answer("sulk", false, 50.0, 50.0, false, rng.randf(), false, 0.0) == "open":
			other += 1
	check(opp > 220 and opp < 420 and other > 880 and other < 1120, "trucující: sokovi ~16 %, jinému člověku ~50 % (jako „chce být o samotě“)", "%d / %d z 2000" % [opp, other])
	check(Privacy.answer("sulk", true, 99.0, 0.0, true, 0.0, true, 0.2) in ["open", "refuse"], "trucování není spánek (vždy odpoví)")
	check(Privacy.force_chance(59.9, -100.0, 1.0, true) == 0.0 and Privacy.force_chance(100.0, 20.1, 1.0, true) == 0.0
		and Privacy.force_chance(NAN, -50.0, 1.0, true) == 0.0 and Privacy.force_chance(90.0, NAN, 1.0, true) == 0.0, "bez vzteku ≥ 60 nebo s dobrým vztahem nikdy")
	var mono := true
	var prev := -1.0
	for an in range(60, 101, 5):
		var p2 := Privacy.force_chance(float(an), 0.0, 0.5, false)
		if p2 < prev or p2 > 0.5:
			mono = false
		prev = p2
	check(mono and Privacy.force_chance(100.0, -100.0, 5.0, true) <= 0.5, "šance roste se vztekem, nejvýš 50 %")
	check(Privacy.force_chance(80.0, 0.0, 1.0, false) > Privacy.force_chance(80.0, 0.0, 0.0, false)
		and Privacy.force_chance(80.0, 0.0, 0.0, true) > Privacy.force_chance(80.0, 0.0, 0.0, false), "impulzivita a hádka právě s ním šanci zvyšují")


# ---------------------------------------------------------------- snímek

func _v1_snapshot() -> Dictionary:
	return {"version": 1, "locks": {"Ana": {"oid": 3, "since": 100.0, "until": 190.0, "reason": "shower"}},
		"stats": {"auto_locks": 4, "auto_unlocks": 2, "expired": 1, "dropped": 0, "knocks": 3, "open": 1, "wait": 1, "refuse": 1,
			"unheard": 0, "player": 0}}


func _test_snapshot() -> void:
	section("DoorPrivacy v2: uložení, migrace v1, vadné snímky, fuzz")
	var pv = Privacy.new()
	pv.record("Ana", 3, 100.0, "sulk", "Bob")
	pv.note_conflict("Ana", "Bob", 95.0)
	pv.break_door(7, "Bob", 120.0)
	pv.note_knock("Bob", "Ana", "Bob", 101.0, "refuse")
	pv.note_force_day("Bob", 0)
	var d: Dictionary = pv.to_dict()
	check(Privacy.validate_snapshot(d) and d["broken"] is Array and d["broken"].size() == 1, "vlastní snímek je platný (rozbité dveře jako pole záznamů)")
	var back = Privacy.new()
	back.from_dict(JSON.parse_string(JSON.stringify(d)))
	check(back.load_note == "" and JSON.stringify(back.to_dict()) == JSON.stringify(d), "round-trip přes JSON")
	check(back.is_broken(7) and String(back.lock_of("Ana")["from"]) == "Bob" and back.sulk_partner("Ana", 100.0) == "Bob"
		and back.knocks.is_empty() and back.force_day.is_empty(), "trucování, hádky a rozbité dveře přežijí; klepání a denní brzda AI ne")
	# Migrace v1
	var m = Privacy.new()
	m.from_dict(JSON.parse_string(JSON.stringify(_v1_snapshot())))
	check(m.load_note == "migrated_v1" and m.has_lock("Ana") and String(m.lock_of("Ana")["from"]) == "" and int(m.stats["knocks"]) == 3
		and int(m.stats["sulks"]) == 0 and m.conflicts.is_empty() and m.broken.is_empty(), "save v1 (B4b-2) se převede na v2 beze ztrát")
	check(Privacy.validate_snapshot(m.to_dict()), "převedený snímek je platná v2")
	var v1bad := _v1_snapshot()
	v1bad["locks"]["Ana"]["reason"] = "sulk"
	m.from_dict(v1bad)
	check(m.load_note == "invalid" and m.locks.is_empty(), "v1 s trucováním (neexistovalo) odmítnuto")
	var v1extra := _v1_snapshot()
	v1extra["conflicts"] = {}
	m.from_dict(v1extra)
	check(m.load_note == "invalid", "v1 s klíči v2 odmítnuto")
	var fut := d.duplicate(true)
	fut["version"] = 3
	m.from_dict(fut)
	check(m.load_note == "future_version" and m.locks.is_empty(), "budoucí verze se zahodí")
	var muts: Array = [
		func(x): x["extra"] = 1,
		func(x): x.erase("broken"),
		func(x): x.erase("conflicts"),
		func(x): x["broken"] = {},
		func(x): x["conflicts"] = [],
		func(x): x["locks"]["Ana"].erase("from"),
		func(x): x["locks"]["Ana"]["from"] = "",
		func(x): x["locks"]["Ana"]["from"] = "Ana",
		func(x): x["locks"]["Ana"]["from"] = 5,
		func(x): x["locks"]["Ana"]["reason"] = "hide",
		func(x): x["conflicts"]["Ana"]["with"] = "Ana",
		func(x): x["conflicts"]["Ana"]["t"] = -1.0,
		func(x): x["conflicts"]["Ana"]["t"] = NAN,
		func(x): x["conflicts"]["Ana"]["q"] = 1,
		func(x): x["conflicts"]["A\u202E"] = {"with": "Bob", "t": 1.0},
		func(x): x["broken"][0]["oid"] = 0,
		func(x): x["broken"][0]["oid"] = 2.5,
		func(x): x["broken"][0]["by"] = "",
		func(x): x["broken"][0]["t"] = INF,
		func(x): x["broken"].append({"oid": 7, "t": 1.0, "by": "Bob"}),
		func(x): x["broken"].append({"oid": 3, "t": 1.0, "by": "Bob"}),
		func(x): x["stats"].erase("forced"),
		func(x): x["stats"]["sulks"] = -1,
	]
	var nrej := 0
	for mu in muts:
		var c: Dictionary = JSON.parse_string(JSON.stringify(d))
		mu.call(c)
		var t = Privacy.new()
		t.from_dict(c)
		if t.load_note == "invalid" and t.locks.is_empty() and t.broken.is_empty() and t.conflicts.is_empty():
			nrej += 1
	check(nrej == muts.size(), "%d vadných variant odmítnuto celých (vč. zámku na vyražených dveřích)" % muts.size(), "%d/%d" % [nrej, muts.size()])
	var many: Array = []
	for i in Privacy.MAX_BROKEN + 1:
		many.append({"oid": 1000 + i, "t": 1.0, "by": "Bob"})
	var big: Dictionary = d.duplicate(true)
	big["broken"] = many
	check(not Privacy.validate_snapshot(big), "víc než MAX_BROKEN rozbitých dveří odmítnuto")
	var rng := RandomNumberGenerator.new()
	rng.seed = 9090
	var vals: Array = [null, 0, -1, 1.5, NAN, INF, "", "x", "Ana", "Bob", [], {}, true, 1e12, "sulk", "A\u202E"]
	var clean := true
	var accepted_valid := true
	for i in 300:
		var c2: Dictionary = JSON.parse_string(JSON.stringify(d))
		var v = vals[rng.randi() % vals.size()]
		match rng.randi() % 5:
			0:
				c2[["version", "locks", "conflicts", "broken", "stats", "zz"][rng.randi() % 6]] = v
			1:
				c2["locks"]["Ana"][["oid", "since", "until", "reason", "from", "q"][rng.randi() % 6]] = v
			2:
				c2["conflicts"]["Ana"][["with", "t", "q"][rng.randi() % 3]] = v
			3:
				c2["broken"][0][["oid", "t", "by", "q"][rng.randi() % 4]] = v
			4:
				c2["stats"][Privacy.STAT_KEYS[rng.randi() % Privacy.STAT_KEYS.size()]] = v
		var t2 = Privacy.new()
		t2.from_dict(c2)
		if t2.load_note == "":
			if not Privacy.validate_snapshot(t2.to_dict()):
				accepted_valid = false
		elif t2.load_note != "migrated_v1" and (not t2.locks.is_empty() or not t2.broken.is_empty() or not t2.conflicts.is_empty()):
			clean = false
	check(clean and accepted_valid, "fuzz 300: odmítnuté nic nenačtou, přijaté jsou samy platné")


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	add_child(w)
	return w


## Místnost 12 × 12 buněk s dveřmi (jako test_door_privacy). {} = nenašlo se.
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


func _walk_in(world: Node3D, b: Node3D, inside: Vector3, outside: Vector3) -> Node3D:
	var dummy := Node3D.new()
	dummy.name = "ForceTarget%d" % randi()
	world.add_child(dummy)
	dummy.global_position = inside
	b.global_position = outside
	b.current_action = {"id": "test_force_walk", "label": "Test"}
	b.target = dummy
	b.target_point = inside
	b.walk_elapsed = 0.0
	b._walk(0.1)
	return dummy


## Uvede dveře do výchozího stavu: odemčené, neporušené, bez záznamu soukromí.
func _reset_door(world: Node3D, oid: int) -> void:
	var pv = world.dynamics.privacy
	if pv.is_broken(oid):
		pv.repair(oid)
	world.privacy_set_lock(oid, "")
	for k in pv.locks.keys():
		pv.release(String(k))


func _heat(world: Node3D, a: Node3D, b: Node3D) -> float:
	var r: Dictionary = world.dynamics.cold_war._rec(String(a.sim_name), String(b.sim_name), false)
	return float(r.get("heat", 0.0)) if not r.is_empty() else 0.0


func _test_world() -> void:
	section("Herní svět: hádka → trucování → vyražení → oprava")
	var world := _offline_world("ForceWorld")
	await get_tree().process_frame
	var lot = world.lot
	var pv = world.dynamics.privacy
	check(pv != null and world.sims.size() >= 3 and Privacy.VERSION == 2, "domácnost má soukromí v2 a aspoň tři postavy")
	var room := _room(world)
	check(not room.is_empty(), "místnost s dveřmi", str(room))
	if room.is_empty() or world.sims.size() < 3:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var c: Node3D = world.sims[2]
	var oid: int = room["oid"]
	var inside := Vector3(float(room["cx"]), a.global_position.y, float(room["cz"]))
	var outside := Vector3((room["out"] as Vector2).x, b.global_position.y, (room["out"] as Vector2).y)
	var key := String(a.name)
	var b_key := String(b.name)
	a.global_position = inside
	c.global_position = outside + Vector3(3.0, 0.0, -2.0)
	# 1) Hádka přes skutečný handler rozhovorů domácnosti.
	var now := float(clock.total_minutes)
	world.dynamics._on_conversation(a, b, {"success": false, "argued": true, "outcome": "argue", "now": now})
	check(pv.sulk_partner(key, now) == b_key and pv.sulk_partner(b_key, now) == key, "hádka (HouseholdDynamics._on_conversation) se zapíše oběma")
	world.dynamics._on_conversation(a, c, {"success": true, "outcome": "chat", "now": now})
	check(pv.sulk_partner(String(c.name), now) == "", "povedený rozhovor nic nezapisuje")
	# 2) Tah utility AI.
	a.emotions.shift("anger", 80.0)
	var urge: float = a.sulk_urge()
	check(urge > 0.6 and urge <= 1.0 and c.sulk_urge() == 0.0, "po hádce táhne zalézt (urge %.2f), nezúčastněnou ne" % urge)
	var hide_a: Dictionary = ActionLibrary.get_action("hide")
	var s_with: float = UtilityPlanner.score_action(a, hide_a, 14)
	var saved_conf: Dictionary = pv.conflicts.duplicate(true)
	pv.conflicts.clear()
	var s_without: float = UtilityPlanner.score_action(a, hide_a, 14)
	pv.conflicts = saved_conf
	check((s_without <= 0.0 and s_with >= s_without) or (s_without > 0.0 and absf(s_with / s_without - (1.0 + 2.0 * urge)) < 0.02),
		"skóre „stáhnout se“ × (1 + 2·urge), nic víc", "%.3f / %.3f" % [s_with, s_without])
	# 3) Stažení do postele po hádce = trucování (skutečné _begin_acting).
	_act(a, "hide")
	check(lot.lock_of(oid) == key and String(pv.lock_of(key).get("reason", "")) == "sulk" and String(pv.lock_of(key)["from"]) == b_key
		and int(pv.stats["sulks"]) == 1, "zalezl(a) a zamkl(a) se – trucování se sokem", str(pv.lock_of(key)))
	check(PrivacyHooks.tick(world) == 0 and lot.lock_of(oid) == key, "dokud leží zalezlý(á), zůstává zamčeno")
	var hud_a := " ".join(world.relationship_lines(a))
	check(hud_a.find("Trucuješ") >= 0 and hud_a.find(String(b.first_name())) >= 0, "HUD vlastníka: trucuje kvůli hádce s kým", hud_a)
	# 4) Sok klepe; vztah na bodu mrazu → odmítne (sulk_open_chance 0).
	a.relationships[b.sim_name] = -50.0
	b.relationships[a.sim_name] = -50.0
	b.emotions.levels["anger"] = 0.0
	var ref0 := int(pv.stats["refuse"])
	var rel_b0 := float(b.relationships.get(a.sim_name, 0.0))
	clock.total_minutes += 10.0
	var d1 := _walk_in(world, b, inside, outside)
	check(int(pv.stats["refuse"]) == ref0 + 1 and lot.lock_of(oid) == key and float(b.relationships.get(a.sim_name, 0.0)) < rel_b0,
		"sokovi neotevře; bez vzteku dveře nevyrazí (AI)")
	check(not pv.is_broken(oid), "dveře celé")
	d1.free()
	# 5) Hráč vyrazí dveře přes NetSession (offline: vybraná postava = B).
	world.selected = world.sims.find(b)
	check(world.lot_my_sim() == b_key, "offline hraje B")
	b.global_position = outside + Vector3(0.0, 0.0, -5.0)
	var too_far: String = world.net.handle_lot_action(1, "force", [oid])
	check(too_far == String(PrivacyHooks.FORCE_TEXT["too_far"]) and lot.lock_of(oid) == key, "z dálky nejde („musíš stát u dveří“)", too_far)
	check(world.net.handle_lot_action(1, "force", ["x"]) == "Neplatný požadavek." and world.net.handle_lot_action(1, "force", []) == "Neplatný požadavek."
		and world.net.handle_lot_action(1, "repair", [0]) == "Neplatný požadavek." and world.net.handle_lot_action(1, "force", [1.5]) == "Neplatný požadavek.",
		"vadné požadavky odmítnuty validací")
	check(world.net.handle_lot_action(1, "force", [987654]) == String(PrivacyHooks.FORCE_TEXT["no_door"]), "neexistující dveře")
	b.global_position = outside
	var rel_ab := float(a.relationships.get(b.sim_name, 0.0))
	var rel_cb := float(c.relationships.get(b.sim_name, 0.0))
	var fear_a := float(a.emotions.level("fear"))
	var heat0 := _heat(world, a, b)
	b.emotions.levels["anger"] = 70.0
	var funds0 := int(lot.funds)
	var res: String = world.net.handle_lot_action(1, "force", [oid])
	check(res == "" and lot.lock_of(oid) == "" and pv.is_broken(oid) and not pv.has_lock(key) and int(pv.stats["forced"]) == 1,
		"vyraženo: odemčeno, rozbité, záznam trucování pryč", res)
	check(float(a.relationships.get(b.sim_name, 0.0)) <= rel_ab - PrivacyHooks.REL_VICTIM + 0.01 and float(a.emotions.level("fear")) > fear_a + 10.0
		and a.mood.has_moodlet("vyrazene_dvere"), "oběť: vztah −18, strach, moodlet")
	check(_heat(world, a, b) > heat0, "dvojici to přiživí napětí (ColdWar)", "%.2f → %.2f" % [heat0, _heat(world, a, b)])
	check(c.mood.has_moodlet("rana_dvere") and float(c.relationships.get(b.sim_name, 0.0)) < rel_cb, "svědek slyšel ránu (napětí, vztah k aktérovi)")
	check(float(b.emotions.level("anger")) < 70.0 and b.mood.has_moodlet("vyrazil_jsem") and int(lot.funds) == funds0, "aktér si ulevil od vzteku; vyražení samo nic nestojí")
	# 6) Rozbité dveře nejdou zamknout (ručně, ani automatika).
	var lk: Dictionary = world.lot_apply_action("lock", [oid, LotGrid.LOCK_ALL], "Test")
	check(not bool(lk["ok"]) and String(lk["reason"]) == "door_broken", "zámek nedrží – server odmítne „door_broken“")
	check(world.net.handle_lot_action(1, "lock", [oid, b_key]) == String(LotGrid.REASON_TEXT["door_broken"]), "hráč dostane srozumitelnou hlášku")
	_stop(a)
	check(PrivacyHooks.on_action_started(world, a, {"id": "shower"}) == "door_broken" and lot.lock_of(oid) == "", "AI se za vyražené dveře nezamkne")
	check(world.lot_apply_action("lock", [oid, ""], "Test").get("reason", "") != "door_broken", "odemknout jde vždy")
	check(world.net.handle_lot_action(1, "force", [oid]) == String(PrivacyHooks.FORCE_TEXT["already_broken"]), "vyražené dveře znovu vyrazit nejde")
	check(" ".join(world.relationship_lines(c)).find("Vyražené dveře") >= 0, "HUD: vyražené dveře a cena opravy")
	# 7) Oprava z rozpočtu. A vyleze ven (zámek „pro všechny“ by ho jinak zavřel – LotGrid lock_traps).
	a.global_position = outside + Vector3(-4.0, 0.0, -4.0)
	lot.funds = Privacy.REPAIR_COST - 1
	check(world.net.handle_lot_action(1, "repair", [oid]) == String(PrivacyHooks.FORCE_TEXT["no_money"]) and pv.is_broken(oid), "bez peněz se neopraví")
	lot.funds = 10000
	var rr: String = world.net.handle_lot_action(1, "repair", [oid])
	var last: Dictionary = lot.ledger[lot.ledger.size() - 1] if not lot.ledger.is_empty() else {}
	check(rr == "" and not pv.is_broken(oid) and int(lot.funds) == 10000 - Privacy.REPAIR_COST and String(last.get("kind", "")) == "door_repair"
		and int(last.get("amount", 0)) == -Privacy.REPAIR_COST, "oprava: −%d kr v účetnictví parcely" % Privacy.REPAIR_COST, rr)
	check(world.net.handle_lot_action(1, "repair", [oid]) == String(PrivacyHooks.FORCE_TEXT["not_broken"]), "opravit celé dveře nejde")
	check(bool(world.lot_apply_action("lock", [oid, LotGrid.LOCK_ALL], "Test")["ok"]), "po opravě zámek zase drží")
	# Vlastní zámek se nevyráží.
	world.lot_apply_action("lock", [oid, ""], "Test")
	world.lot_apply_action("lock", [oid, b_key], "Test")
	check(PrivacyHooks.force_block(world, b, oid) == "own_lock", "vlastní zámek: stačí odemknout")
	world.lot_apply_action("lock", [oid, ""], "Test")
	# 8) Zámečník po dni – jen když je na něj.
	world.lot_apply_action("lock", [oid, LotGrid.LOCK_ALL], "Test")
	check(world.privacy_force_door(b_key, oid)["ok"] and pv.is_broken(oid), "zamčeno pro všechny → vyraženo i bez oběti")
	lot.funds = 500
	clock.total_minutes += Privacy.AUTO_REPAIR_AFTER + 5.0
	PrivacyHooks.tick(world)
	check(pv.is_broken(oid) and int(lot.funds) == 500, "chudoba: zámečník nepřijde, dveře zůstanou rozbité")
	lot.funds = 5000
	PrivacyHooks.tick(world)
	check(not pv.is_broken(oid) and int(lot.funds) == 5000 - Privacy.REPAIR_COST and int(pv.stats["auto_repaired"]) == 1, "s penězi přijde zámečník sám")
	# 9) AI vyráží přes skutečné SimAgent._walk → _locked_out (statisticky, max 1×/den).
	var forced := 0
	var tries := 40
	for i in tries:
		_reset_door(world, oid)
		pv.force_day.clear()
		pv.knocks.clear()
		b._lockout_at.clear()
		b.nav_blocked.clear()
		_stop(a)
		a.global_position = inside
		clock.total_minutes += 30.0
		pv.note_conflict(key, b_key, float(clock.total_minutes))
		_act(a, "hide")
		if String(pv.lock_of(key).get("reason", "")) != "sulk":
			continue
		a.relationships[b.sim_name] = -60.0
		b.relationships[a.sim_name] = -60.0
		b.emotions.levels["anger"] = 95.0
		b.rng.seed = 5000 + i
		var dd := _walk_in(world, b, inside, outside)
		if pv.is_broken(oid):
			forced += 1
			if forced == 1:
				check(lot.lock_of(oid) == "" and not pv.has_lock(key) and a.mood.has_moodlet("vyrazene_dvere"), "AI vyrazila dveře skutečnou cestou (důsledky pro oběť)")
				# Tentýž den znovu ne.
				_reset_door(world, oid)
				pv.knocks.clear()
				b._lockout_at.clear()
				_stop(a)
				a.global_position = inside
				pv.note_conflict(key, b_key, float(clock.total_minutes))
				_act(a, "hide")
				b.emotions.levels["anger"] = 95.0
				check(not PrivacyHooks.ai_try_force(world, b, a, key) and not pv.is_broken(oid), "tentýž den podruhé ne (brzda AI)")
		dd.free()
	var imp: float = 0.0
	var p_exp := Privacy.force_chance(95.0, -60.0, imp, true)
	check(forced >= 3 and forced <= 30, "AI vyrazí jen někdy: %d/%d (nejvyšší šance ~%.0f–%.0f %%)" % [forced, tries, p_exp * 100.0, (p_exp + 0.2) * 100.0])
	# Hráčova postava sama (AI) nevyráží.
	_reset_door(world, oid)
	pv.force_day.clear()
	_stop(a)
	a.global_position = inside
	pv.note_conflict(key, b_key, float(clock.total_minutes))
	_act(a, "hide")
	b.by_player = true
	b.emotions.levels["anger"] = 100.0
	check(not PrivacyHooks.ai_try_force(world, b, a, key) and lot.lock_of(oid) == key, "příkaz hráče: postava sama dveře nevyráží (rozhoduje hráč)")
	b.by_player = false
	# Dobrý vztah: AI nikdy.
	var any := false
	a.relationships[b.sim_name] = 60.0
	b.relationships[a.sim_name] = 60.0
	for i in 30:
		b.rng.seed = 7000 + i
		pv.force_day.clear()
		b.global_position = outside
		if PrivacyHooks.ai_try_force(world, b, a, key):
			any = true
			break
	check(not any and lot.lock_of(oid) == key, "kdo má zamčeného rád, dveře nevyrazí (ani ve vzteku)")
	# 10) Disk: trucování, hádka a rozbité dveře přežijí uložení.
	world.lot_apply_action("lock", [oid, ""], "Test")
	PrivacyHooks.tick(world)
	_reset_door(world, oid)
	_stop(a)
	a.global_position = inside
	pv.note_conflict(key, b_key, float(clock.total_minutes))
	_act(a, "hide")
	var oid_saved := oid
	var saved: Dictionary = world.save_game("manual")
	check(bool(saved.get("ok", false)), "uloženo", str(saved))
	world.privacy_set_lock(oid, "")
	pv.release(key)
	pv.conflicts.clear()
	var loaded: Dictionary = world.load_game("manual")
	pv = world.dynamics.privacy
	check(bool(loaded.get("ok", false)) and pv.has_lock(key) and String(pv.lock_of(key)["reason"]) == "sulk" and String(pv.lock_of(key)["from"]) == b_key
		and pv.sulk_partner(key, float(clock.total_minutes)) == b_key and world.lot.lock_of(oid_saved) == key and pv.load_note == "",
		"trucování a hádka po načtení z disku", str(loaded))
	# Rozbité dveře na disku.
	var a2: Node3D = world.find_sim(key)
	var b2: Node3D = world.find_sim(b_key)
	if a2 != null and b2 != null:
		b2.global_position = outside
		check(bool(world.privacy_force_door(b_key, oid_saved).get("ok", false)), "vyraženo po načtení")
		check(bool(world.save_game("manual").get("ok", false)), "uloženo s rozbitými dveřmi")
		world.dynamics.privacy.broken.clear()
		world.load_game("manual")
		check(world.dynamics.privacy.is_broken(oid_saved), "rozbité dveře po načtení z disku")
	else:
		check(false, "postavy po načtení")
	# 11) Vypnutý systém = staré chování.
	world.privacy_enabled = false
	check(world.privacy_force_door(b_key, oid_saved).get("reason", "") == "off" and not world.privacy_is_broken(oid_saved)
		and world.privacy_sulk_urge(world.find_sim(key)) == 0.0, "vypnuto: nic se nevyráží, žádný tah, rozbití se neuplatní")
	world.privacy_enabled = true
	# 12) Výkon vyražení.
	var w3: Node3D = world.find_sim(b_key)
	var a3: Node3D = world.find_sim(key)
	_stop(a3)
	PrivacyHooks.tick(world)
	a3.global_position = outside + Vector3(-4.0, 0.0, -4.0)
	world.lot_apply_action("lock", [oid_saved, ""], "Test")
	world.dynamics.privacy.broken.clear()
	world.lot_apply_action("lock", [oid_saved, LotGrid.LOCK_ALL], "Test")
	w3.global_position = outside
	var t0 := Time.get_ticks_usec()
	var fr: Dictionary = world.privacy_force_door(b_key, oid_saved)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	check(bool(fr.get("ok", false)) and ms < 60.0, "vyražení ve světě %.1f ms (< 60)" % ms)
	world.free()
