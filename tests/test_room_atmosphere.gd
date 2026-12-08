extends "res://tests/test_base.gd"
## (b) B5b místnosti, denní světlo a atmosféra (5. 12. 2026): LotGrid.rooms_layout (místnosti se zavřenými
## dveřmi, okna ven / do jiné místnosti), RoomAtmosphere (regiony, DF, slunce, světlo, stínění atmosféry zdmi,
## hodinový účinek, natěsnání), herní svět (main.room_atmosphere_hour, room_info, přepínač room_light),
## determinismus mezi autoritou a klientem (veřejný snímek), odolnost vstupů a výkon.

const RA := preload("res://scripts/world/room_atmosphere.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const Main := preload("res://main.gd")

var clock: Node
var save_dir := ""


func _ready() -> void:
	watchdog_seconds = 150.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 2.0 * 1440.0 + 12.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-room-atmo-" + str(OS.get_process_id())
	_run.call_deferred()


func _run() -> void:
	_test_sun_and_regions()
	_test_hour_effect()
	_test_crowd()
	_test_rooms_layout()
	await _test_world()
	clock.running = false
	finish("test_room_atmosphere")


# ---------------------------------------------------------------- čisté funkce

func _test_sun_and_regions() -> void:
	section("Slunce, regiony, faktor denního světla")
	check(RA.sun(5.0) == 0.0 and RA.sun(6.0) == 0.0 and RA.sun(20.0) == 0.0 and RA.sun(23.5) == 0.0, "noc a hranice východu/západu = 0")
	check(absf(RA.sun(13.0) - 1.0) < 1e-6 and RA.sun(9.0) > 0.55 and RA.sun(9.0) < 0.7 and RA.sun(17.0) > 0.55, "vrchol ve 13:00, 9:00 a 17:00 kolem 0,62", "%.3f %.3f" % [RA.sun(9.0), RA.sun(17.0)])
	var mono := true
	for i in 13:
		if RA.sun(6.0 + float(i) * 0.5) > RA.sun(6.5 + float(i) * 0.5) + 1e-9:
			mono = false
	check(mono, "ráno slunce monotónně stoupá")
	check(RA.sun(NAN) == 0.0 and RA.sun(INF) == 0.0 and absf(RA.sun(37.0) - RA.sun(13.0)) < 1e-6, "NaN/INF = 0, hodina se bere modulo 24")
	check(RA.daylight_factor(1.2, 9.0) > 1.0 - 1e-9 and absf(RA.daylight_factor(0.6, 9.0) - 0.5556) < 0.001 and RA.daylight_factor(1.0, 0.0) == 0.0
		and RA.daylight_factor(NAN, 9.0) == 0.0 and RA.daylight_factor(-3.0, 9.0) == 0.0, "DF: oříznutí 0..1, nulová plocha a NaN = 0")
	var house: Dictionary = RA.region_at(Vector3(2.5, 0, -0.85), false, null, false)
	var kitchen: Dictionary = RA.region_at(Vector3(-5.0, 0, -3.9), false, null, false)
	var bath: Dictionary = RA.region_at(Vector3(-5.0, 0, 3.0), false, null, false)
	var garden: Dictionary = RA.region_at(Vector3(-10.0, 0, -8.0), false, null, false)
	var annex_r: Dictionary = RA.region_at(Vector3(7.9, 0, 3.03), true, null, false)
	var away: Dictionary = RA.region_at(Vector3(2.5, 0, -0.85), false, null, true)
	check(house["key"] == "house" and kitchen["key"] == "house" and house["label"] == "obývák" and kitchen["label"] == "kuchyně",
		"otevřený půdorys: kuchyně i obývák jsou jeden region (jiný popisek)")
	check(absf(float(house["df"]) - 0.359) < 0.01 and RA.df_word(house) == "středně světlá", "dům: dvě okna na 100 m² = DF ≈ 0,36, středně světlá", str(house["df"]))
	check(bath["key"] == "bathroom" and float(bath["df"]) == 0.0 and RA.df_word(bath) == "bez oken", "koupelna bez okna")
	check(garden["kind"] == "outside" and float(garden["df"]) == 1.0 and RA.df_word(garden) == "venku", "zahrada = venku")
	check(annex_r["key"] == "annex_room_1" and absf(float(annex_r["df"]) - 0.5) < 0.01, "pokoj přístavby: vypůjčené světlo DF ≈ 0,5")
	check(away["kind"] == "away" and RA.light(away, 13.0) == -1.0, "mimo parcelu: světlo neznámé (−1)")
	check(absf(RA.light(house, 13.0) - float(house["df"])) < 1e-6 and RA.light(house, 2.0) == 0.0 and RA.light(garden, 13.0) == 1.0, "světlo = DF × slunce")
	var bad: Dictionary = RA.region_at(Vector3(NAN, 0, 0), false, null, false)
	check(bad["kind"] == "outside", "NaN bod = venku (žádný pád)")
	check(RA.describe(bath, 0.0).find("koupelna") >= 0 and RA.describe(bath, 0.0).find("bez oken") >= 0 and RA.describe(house, 3.4).find("+3") >= 0,
		"popis pro UI", RA.describe(house, 3.4))


func _test_hour_effect() -> void:
	section("Hodinový účinek světla")
	var r: Dictionary = RA.hour_effect({}, 1.0, 1.0, false, 0.5)
	check((r["moodlet"] as Dictionary).is_empty() and float(r["burden"]) == 0.0 and int(r["state"]["dark_h"]) == 0, "spánek: nic")
	r = RA.hour_effect({"dark_h": 2}, 0.0, 0.1, true, 0.5)
	check((r["moodlet"] as Dictionary).is_empty() and int(r["state"]["dark_h"]) == 0, "noc / soumrak: nic a série se nuluje (patří jednomu dni)")
	r = RA.hour_effect({"dark_h": 2}, 0.05, 0.9, false, 0.5)
	check((r["moodlet"] as Dictionary).is_empty() and int(r["state"]["dark_h"]) == 2, "zdřímnutí přes den: série beze změny")
	r = RA.hour_effect({"dark_h": 2}, -1.0, 1.0, true, 0.5)
	check((r["moodlet"] as Dictionary).is_empty() and int(r["state"]["dark_h"]) == 2, "mimo parcelu: nic")
	r = RA.hour_effect({"dark_h": 4}, 0.9, 1.0, true, 0.2)
	check(String(r["moodlet"].get("id", "")) == "denni_svetlo" and float(r["moodlet"]["strength"]) > 0.0 and int(r["state"]["dark_h"]) == 0
		and float(r["burden"]) < 0.0 and absf(float(r["burden"]) + RA.BURDEN_RELIEF) < 1e-9, "světlo: moodlet, série nula, mírná úleva")
	r = RA.hour_effect({}, 0.9, 1.0, true, RA.BASE_BURDEN)
	check(float(r["burden"]) == 0.0, "úleva nejde pod výchozí zátěž")
	r = RA.hour_effect({}, 0.9, 1.0, true, RA.BASE_BURDEN + 0.0001)
	check(absf(float(r["burden"]) + 0.0001) < 1e-9, "úleva je oříznutá na výchozí zátěž")
	var st := {}
	var got: Array = []
	for h in 7:
		var e: Dictionary = RA.hour_effect(st, 0.05, 0.9, true, 0.2)
		st = e["state"]
		got.append([int(st["dark_h"]), String(e["moodlet"].get("id", "")), float(e["moodlet"].get("strength", 0.0)), float(e["burden"])])
	check(got[0][1] == "" and got[1][1] == "" and got[2][1] == "bez_svetla" and got[0][3] == 0.0 and got[2][3] > 0.0,
		"šero: 1.–2. hodina nic, od 3. hodiny moodlet a zátěž", str(got))
	check(got[4][2] < got[2][2] - 1e-9 and absf(got[6][2] - got[5][2]) < 1e-9 and got[6][2] >= -3.0 - 1e-9 and got[2][2] < 0.0,
		"síla šera roste s délkou a je omezená (≥ −3)", str(got))
	var e_ep: Dictionary = RA.hour_effect({"dark_h": 5}, 0.05, 0.9, true, 0.6)
	var e_no: Dictionary = RA.hour_effect({"dark_h": 5}, 0.05, 0.9, true, 0.2)
	check(absf(float(e_ep["burden"]) - float(e_no["burden"]) * RA.EPISODE_MULT) < 1e-9, "v depresivní epizodě je postava na tmu citlivější (×1,5)")
	var b_ep: Dictionary = RA.hour_effect({}, 0.9, 0.9, true, 0.6)
	check(absf(float(b_ep["burden"]) + RA.BURDEN_RELIEF * RA.EPISODE_MULT) < 1e-9, "… a světlo jí víc uleví")
	r = RA.hour_effect({"dark_h": 3}, 0.3, 1.0, true, 0.2)
	check(int(r["state"]["dark_h"]) == 2 and (r["moodlet"] as Dictionary).is_empty(), "přítmí: série pomalu klesá, bez moodletu")
	r = RA.hour_effect({"dark_h": "x"}, NAN, 1.0, true, NAN)
	check((r["moodlet"] as Dictionary).is_empty() and float(r["burden"]) == 0.0, "NaN/nesmysl ve stavu: nic")
	r = RA.hour_effect({"dark_h": 999}, 0.0, 1.0, true, 0.1)
	check(int(r["state"]["dark_h"]) <= 24, "série je omezená")
	var moods_ok := true
	for id in RA.MOODLETS:
		var M = load("res://scripts/sim/mood.gd")
		if not M.EMOTIONS.has(String(RA.MOODLETS[id]["emo"])):
			moods_ok = false
	check(moods_ok, "emoce moodletů existují v Mood.EMOTIONS")


func _test_crowd() -> void:
	section("Natěsnání")
	var bath := {"key": "bathroom", "kind": "bathroom", "area": 7.75, "df": 0.0}
	var house := {"key": "house", "kind": "house", "area": 100.25, "df": 0.36}
	check(RA.crowd_effect(bath, 2).is_empty() and String(RA.crowd_effect(bath, 3).get("id", "")) == "natlaceni", "koupelna: dva v pohodě, tři namačkaní")
	check(String(RA.crowd_effect({"kind": "built", "area": 2.5}, 2).get("id", "")) == "natlaceni" and RA.crowd_effect({"kind": "built", "area": 3.5}, 2).is_empty(),
		"dva v kumbálu < 1,5 m² na osobu: namačkaní; ve 3,5 m² ne")
	check(RA.crowd_effect(house, 8).is_empty(), "dům s osmi lidmi: ne")
	check(RA.crowd_effect({"kind": "outside", "area": 0.0}, 30).is_empty() and RA.crowd_effect(bath, -5).is_empty(), "venku a nesmysly: ne")
	check(float(RA.crowd_effect({"kind": "built", "area": 1.0}, 20)["strength"]) >= -3.5, "síla omezená")


# ---------------------------------------------------------------- LotGrid místnosti

func _lot() -> RefCounted:
	var lot = LotGrid.new()
	lot.setup(Vector2(-10, -10), Vector2(10, 10))
	lot.rebuild()
	lot.funds = 1000000
	return lot


## Dvě sousední místnosti 3 × 3 m: A má dveře ven, A–B dveře a okno ve společné zdi, B okno ven.
func _two_rooms(lot) -> Dictionary:
	var w := {}
	for spec in [["a_n", 8, 8, 20, 8], ["a_w", 8, 8, 8, 20], ["ab", 20, 8, 20, 20], ["a_s", 8, 20, 20, 20],
			["b_n", 20, 8, 32, 8], ["b_e", 32, 8, 32, 20], ["b_s", 20, 20, 32, 20]]:
		var r: Dictionary = lot.build_wall(spec[1], spec[2], spec[3], spec[4], 0.0)
		if not bool(r["ok"]):
			return {"error": "%s: %s" % [spec[0], r["reason"]]}
		w[spec[0]] = int(r["wid"])
	var out := {"walls": w}
	for spec in [["door_a", "a_s", "door", 4], ["door_ab", "ab", "door", 1], ["win_ab", "ab", "window", 7], ["win_b", "b_e", "window", 4]]:
		var r2: Dictionary = lot.build_opening(w[spec[1]], spec[2], spec[3], 0.0)
		if not bool(r2["ok"]):
			return {"error": "%s: %s" % [spec[0], r2["reason"]]}
		out[spec[0]] = int(r2["oid"])
	return out


func _test_rooms_layout() -> void:
	section("LotGrid.rooms_layout – místnosti a okna")
	var lot = _lot()
	var lay: Dictionary = lot.rooms_layout()
	check((lay["rooms"] as Dictionary).is_empty() and lot.room_at(Vector2(0, 0)) == 0, "bez stěn žádné místnosti")
	var built := _two_rooms(lot)
	check(not built.has("error"), "postaveny dvě místnosti s dveřmi a okny", str(built.get("error", "")))
	if built.has("error"):
		return
	var pa := Vector2(-10.0 + 14.0 * 0.25, -10.0 + 14.0 * 0.25)
	var pb := Vector2(-10.0 + 26.0 * 0.25, -10.0 + 14.0 * 0.25)
	var ra: int = lot.room_at(pa)
	var rb: int = lot.room_at(pb)
	check(ra > 0 and rb > 0 and ra != rb, "A a B jsou dvě místnosti, i když je spojují dveře", "%d %d" % [ra, rb])
	check(lot.room_at(Vector2(0, 5)) == 0 and lot.room_at(Vector2(-9.9, -9.9)) == 0 and lot.room_at(Vector2(50, 50)) == 0 and lot.room_at(Vector2(NAN, 0)) == 0,
		"venku, mimo parcelu a NaN = 0")
	var reca: Dictionary = lot.room_record(ra)
	var recb: Dictionary = lot.room_record(rb)
	check(int(reca["cells"]) == 144 and int(recb["cells"]) == 144, "plocha 3 × 3 m = 144 buněk", "%d %d" % [reca["cells"], recb["cells"]])
	check(absf(float(reca["glass"]) - 1.2) < 1e-6 and absf(float(reca["glass_eff"]) - 0.6) < 1e-6 and int(reca["windows"]) == 1,
		"A: jen okno do B = vypůjčené světlo (polovina)", str(reca))
	check(absf(float(recb["glass"]) - 2.4) < 1e-6 and absf(float(recb["glass_eff"]) - 1.8) < 1e-6 and int(recb["windows"]) == 2,
		"B: okno ven celé + okno do A polovinou", str(recb))
	var rga: Dictionary = RA.region_at(Vector3(pa.x, 0, pa.y), false, lot, false)
	var rgb: Dictionary = RA.region_at(Vector3(pb.x, 0, pb.y), false, lot, false)
	check(rga["kind"] == "built" and absf(float(rga["area"]) - 9.0) < 1e-6 and absf(float(rga["df"]) - 0.5556) < 0.001 and absf(float(rgb["df"]) - 1.0) < 1e-6,
		"DF: A 0,56, B 1,0", "%s %s" % [rga["df"], rgb["df"]])
	check(rga["key"] != rgb["key"] and String(rga["key"]).begins_with("room:"), "klíče regionů se liší")
	# Zamčené dveře ani pohled postavy na místnosti nemají vliv; dveře jsou pro místnost vždy zavřené.
	lot.nav_viewer = "Nekdo"
	lot.revision += 1
	check(lot.room_at(pa) > 0 and lot.room_at(pb) > 0, "pohled postavy (nav_viewer) místnosti nemění")
	lot.nav_viewer = ""
	# Vybourání společné zdi: A a B splynou v jednu místnost 18 m².
	var rm: Dictionary = lot.remove_opening(built["win_ab"], 0.0)
	var rm2: Dictionary = lot.remove_opening(built["door_ab"], 0.0)
	var rw: Dictionary = lot.remove_wall(built["walls"]["ab"], 0.0)
	check(bool(rm["ok"]) and bool(rm2["ok"]) and bool(rw["ok"]), "vybourání společné zdi")
	var ra2: int = lot.room_at(pa)
	check(ra2 > 0 and ra2 == lot.room_at(pb) and int(lot.room_record(ra2)["cells"]) >= 288, "po vybourání jedna místnost ≥ 18 m²", str(lot.room_record(ra2)))
	check(absf(float(lot.room_record(ra2)["glass_eff"]) - 1.2) < 1e-6, "zůstalo jen okno ven")
	# Otevřená stěna: odstranění vnější zdi = venku.
	var rw2: Dictionary = lot.remove_wall(built["walls"]["b_e"], 0.0)
	check(bool(rw2["ok"]) and lot.room_at(pa) == 0 and lot.room_at(pb) == 0, "bez vnější zdi je prostor venku")
	# Determinismus: klient z veřejného snímku vidí stejné místnosti.
	var l1 = _lot()
	var b1 := _two_rooms(l1)
	var l2 = _lot()
	var applied: bool = l2.apply_public(l1.public_snapshot())
	var same := applied and not b1.has("error")
	if same:
		var o1: PackedInt32Array = l1.rooms_layout()["of"]
		var o2: PackedInt32Array = l2.rooms_layout()["of"]
		same = o1 == o2 and str(l1.rooms_layout()["rooms"]) == str(l2.rooms_layout()["rooms"])
	check(same, "autorita a klient (public_snapshot) mají stejné místnosti a okna")
	var l3 = _lot()
	var r3: Dictionary = l3.from_dict(l1.to_dict())
	check(bool(r3.get("ok", true)) and l3.rooms_layout()["of"] == l1.rooms_layout()["of"], "uložení a načtení parcely: stejné místnosti")
	# Stínění atmosféry zdí
	var lot4 = _lot()
	var b4 := _two_rooms(lot4)
	var c_in: Vector2i = lot4.snap_anchor("plant_monstera", Vector2(pa.x - 0.5, pa.y), 0)
	var c_out: Vector2i = lot4.snap_anchor("plant_monstera", Vector2(pa.x + 0.1, -4.3), 0)  # x < −6,1: zahrada, ne zóna pevného domu
	var bi: Dictionary = lot4.buy("plant_monstera", c_in.x, c_in.y, 0, 0.0)
	var bo: Dictionary = lot4.buy("plant_monstera", c_out.x, c_out.y, 0, 0.0)
	check(not b4.has("error") and bool(bi["ok"]) and bool(bo["ok"]), "rostlina v místnosti a za zdí", "%s %s" % [bi.get("reason", ""), bo.get("reason", "")])
	if bool(bi["ok"]) and bool(bo["ok"]):
		var src: Array = RA.appeal_sources(lot4, false)
		var key := String(RA.region_at(Vector3(pa.x, 0, pa.y), false, lot4, false)["key"])
		var old: float = lot4.appeal_at(pa)
		var new_a: float = RA.appeal_in(src, pa, key)
		check(old > new_a + 1.0 and new_a >= 3.0 - 1e-6, "zeď stíní: rostlina za zdí se do místnosti nepočítá (dřív %.1f, teď %.1f)" % [old, new_a])
		var out_key := String(RA.region_at(Vector3(pa.x, 0, -4.0), false, lot4, false)["key"])
		check(out_key == "outside" and RA.appeal_in(src, Vector2(pa.x, -4.0), out_key) >= 3.0 - 1e-6 and RA.appeal_in(src, Vector2(pa.x, -4.0), out_key) < old + 3.0,
			"venku je vidět rostlina venku a okna, ne rostlina uvnitř")
		var win_keys := []
		for s in src:
			if (s["keys"] as Array).size() == 2:
				win_keys.append(s["keys"])
		check(win_keys.size() >= 1, "okno vidí do obou stran", str(win_keys))
		check(RA.appeal_in(src, pa, "away") == 0.0 and RA.appeal_in(src, Vector2(INF, 0), key) == 0.0, "away a INF = 0")
	# Výkon: přepočet místností na plné mřížce 80 × 80
	var t0 := Time.get_ticks_usec()
	for i in 20:
		lot4._rooms_key = ""  # vynutit plný flood fill (nejhorší případ)
		lot4._rooms_rev_key = ""
		lot4.rooms_layout()
	var per := float(Time.get_ticks_usec() - t0) / 20000.0
	check(per < 40.0, "rooms_layout 80 × 80: %.2f ms" % per)
	# Změna peněz zvedne revizi, ale stavbu nemění → bez nového flood fillu (stejné pole, levný podpis)
	var of_before: PackedInt32Array = lot4.rooms_layout()["of"]
	var t2 := Time.get_ticks_usec()
	for i in 50:
		lot4.adjust_funds(-1, 0.0, "test")
		lot4.rooms_layout()
	var per2 := float(Time.get_ticks_usec() - t2) / 50000.0
	check(per2 < 1.0 and lot4.rooms_layout()["of"] == of_before, "změna peněz: místnosti z cache (%.3f ms)" % per2)
	var rw4: Dictionary = lot4.remove_wall(b4["walls"]["b_e"], 0.0) if not b4.has("error") else {"ok": false}
	check(bool(rw4["ok"]) and lot4.room_at(pb) == 0, "změna stavby se po cache projeví")
	var t1 := Time.get_ticks_usec()
	for i in 1000:
		lot4.room_at(pa)
	check(float(Time.get_ticks_usec() - t1) / 1000.0 < 0.05 * 1000.0, "room_at z cache: %.4f ms" % (float(Time.get_ticks_usec() - t1) / 1000000.0))


# ---------------------------------------------------------------- herní svět

func _offline_world(wname: String, extra: Dictionary = {}) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	var cfg := {"mode": "offline", "audio": false, "camera": false, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir + "-" + wname, "clock": clock}
	cfg.merge(extra, true)
	w.net_config = cfg
	add_child(w)
	return w


func _move(s: Node3D, p: Vector3) -> void:
	s.global_position = Vector3(p.x, s.global_position.y, p.z)


func _set_hour(h: float) -> void:
	clock.total_minutes = 2.0 * 1440.0 + h * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()


func _test_world() -> void:
	section("Herní svět")
	var plain := _offline_world("RoomPlain")
	await get_tree().process_frame
	check(plain.room_light_enabled == false, "izolované headless testy: denní světlo vypnuté (kalibrované soaky beze změny)")
	plain.free()
	var world := _offline_world("RoomWorld", {"room_light": true})
	await get_tree().process_frame
	check(world.room_light_enabled and world.sims.size() >= 3 and world.has_method("room_atmosphere_hour"), "svět se zapnutým světlem a domácností")
	if world.sims.size() < 3:
		world.free()
		return
	var a: Node3D = world.sims[0]
	var b: Node3D = world.sims[1]
	var c: Node3D = world.sims[2]
	for s in [a, b, c]:
		if s._is_sleeping():
			s.state = s.State.IDLE
			s.current_action = {}
	check(not a._is_sleeping(), "postava bdí")
	_move(a, Vector3(-5.0, 0, 3.0))
	_move(b, Vector3(-10.0, 0, -8.0))
	_move(c, Vector3(2.5, 0, -0.85))
	_set_hour(12.0)
	a.mental.dep.burden = 0.2
	var b0: float = a.mental.dep.burden
	a.mood.remove_moodlet("bez_svetla")
	world.room_atmosphere_hour(false)
	world.room_atmosphere_hour(false)
	check(not a.mood.has_moodlet("bez_svetla") and int(world._room_state[String(a.name)]["dark_h"]) == 2, "koupelna v poledne: po dvou hodinách ještě nic")
	world.room_atmosphere_hour(false)
	check(a.mood.has_moodlet("bez_svetla") and a.mental.dep.burden > b0, "třetí hodina v koupelně bez okna: „Celý den v šeru“ a mírná zátěž",
		"%.5f → %.5f" % [b0, a.mental.dep.burden])
	check(b.mood.has_moodlet("denni_svetlo") and not c.mood.has_moodlet("denni_svetlo") and not c.mood.has_moodlet("bez_svetla"),
		"zahrada: denní světlo; obývák (DF 0,36): neutrální")
	_move(a, Vector3(-10.0, 0, -6.0))
	world.room_atmosphere_hour(false)
	check(a.mood.has_moodlet("denni_svetlo") and int(world._room_state[String(a.name)]["dark_h"]) == 0, "ven na světlo: série v šeru končí")
	# Noc: nic
	_set_hour(23.0)
	_move(a, Vector3(-5.0, 0, 3.0))
	a.mood.remove_moodlet("bez_svetla")
	for i in 5:
		world.room_atmosphere_hour(false)
	check(not a.mood.has_moodlet("bez_svetla") and int(world._room_state[String(a.name)]["dark_h"]) == 0, "v noci se šero nepočítá")
	# Mimo parcelu: nic
	_set_hour(12.0)
	a.away = true
	for i in 4:
		world.room_atmosphere_hour(false)
	a.away = false
	check(not a.mood.has_moodlet("bez_svetla"), "mimo parcelu (práce): nic")
	# Strop zátěže (vypnutá témata snižují strop) – zhoršení nepřekročí strop
	var cap: float = a.mental.dep._cap(a.mental_cfg())
	a.mental.dep.burden = cap
	world._room_state[String(a.name)] = {"dark_h": 5}
	world.room_atmosphere_hour(false)
	check(a.mental.dep.burden <= cap + 1e-9, "zátěž ze šera nepřekročí strop (%.2f)" % cap)
	a.mental.dep.burden = 0.2
	# Natěsnání
	for s in [a, b, c]:
		s.mood.remove_moodlet("natlaceni")
		_move(s, Vector3(-5.0 + randf() * 0.1, 0, 3.0))
	world.room_atmosphere_hour(false)
	check(a.mood.has_moodlet("natlaceni") and b.mood.has_moodlet("natlaceni") and c.mood.has_moodlet("natlaceni"), "tři v koupelně: namačkaní")
	_move(c, Vector3(2.5, 0, -0.85))
	for s in [a, b, c]:
		s.mood.remove_moodlet("natlaceni")
	world.room_atmosphere_hour(false)
	check(not a.mood.has_moodlet("natlaceni"), "dva v koupelně: v pohodě")
	# Stínění atmosféry: rostlina na zahradě za zadní zdí domu
	var lot = world.lot
	var anc: Vector2i = lot.snap_anchor("plant_monstera", Vector2(0.0, -5.6), 0)
	var bo: Dictionary = lot.buy("plant_monstera", anc.x, anc.y, 0, float(clock.total_minutes))
	check(bool(bo["ok"]), "rostlina za domem koupena", str(bo.get("reason", "")))
	if bool(bo["ok"]):
		var src: Array = RA.appeal_sources(lot, false)
		var inside := Vector2(0.0, -3.9)
		check(lot.appeal_at(inside) > 1.0 and RA.appeal_in(src, inside, "house") == 0.0, "zadní zeď domu stíní atmosféru zahrady (dřív %.1f)" % lot.appeal_at(inside))
	# room_info pro UI
	var info_b: Dictionary = world.room_info(Vector3(-5.0, 0, 3.0))
	var info_h: Dictionary = world.room_info(Vector3(2.5, 0, -0.85))
	check(String(info_b.get("text", "")).find("koupelna") >= 0 and String(info_b["text"]).find("bez oken") >= 0, "room_info: koupelna bez oken", String(info_b.get("text", "")))
	check(String(info_h.get("text", "")).find("otevřený dům") >= 0 and String(info_h["text"]).find("středně světlá") >= 0, "room_info: obývák", String(info_h.get("text", "")))
	check(world.room_info(Vector3(NAN, 0, 0)).is_empty(), "room_info NaN = {}")
	# Úklid stavu odebraných postav
	world._room_state["Duch"] = {"dark_h": 3}
	world.room_atmosphere_hour(false)
	check(not world._room_state.has("Duch"), "stav neexistujících postav se uklidí")
	# Skutečný tick přes čas: 60 minut po kouscích = jedna hodina
	_set_hour(12.0)
	_move(a, Vector3(-5.0, 0, 3.0))
	world._room_state[String(a.name)] = {"dark_h": 0}
	world._lot_appeal_minutes = 0.0
	for i in 6:
		world._lot_appeal_tick(10.0)
	check(int(world._room_state[String(a.name)]["dark_h"]) == 1, "_lot_appeal_tick: 6 × 10 min = jedna hodina")
	world._lot_appeal_tick(NAN)
	world._lot_appeal_tick(-50.0)
	check(int(world._room_state[String(a.name)]["dark_h"]) == 1 and is_finite(world._lot_appeal_minutes), "NaN / záporný čas nic nezmění")
	# Výkon hodinového ticku
	var t0 := Time.get_ticks_usec()
	for i in 50:
		world.room_atmosphere_hour(true)
	var per := float(Time.get_ticks_usec() - t0) / 50000.0
	check(per < 5.0, "room_atmosphere_hour: %.3f ms" % per)
	world.free()
