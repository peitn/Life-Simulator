extends "res://tests/test_base.gd"
## (b) B5c umělé světlo (7. 12. 2026): katalog svítidel (lm/W/K/druh), RoomLighting (barva z teploty, lampy
## v regionech se stíněním zdí, osvětlenost, spínání podle obsazených místností, večerní účinek, spotřeba),
## herní svět (main._lamp_tick, room_atmosphere_hour, room_info, odpojený proud, účet za energii), DayNight
## (lampa svítí jen se svým meta lamp_on a s proudem), odolnost vstupů a výkon.

const RL := preload("res://scripts/world/room_lighting.gd")
const RA := preload("res://scripts/world/room_atmosphere.gd")
const Catalog := preload("res://scripts/world/buy_catalog.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const LotFurnisher := preload("res://scripts/world/lot_furnisher.gd")
const DayNight := preload("res://scripts/world/day_night.gd")
const Bills := preload("res://scripts/sim/household_bills.gd")
const Main := preload("res://main.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const NetSession := preload("res://scripts/net/net_session.gd")

var clock: Node
var save_dir := ""
var port := 0


func _ready() -> void:
	watchdog_seconds = 150.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	_set_hour(21.0)
	save_dir = "user://test-room-light-" + str(OS.get_process_id())
	randomize()
	port = 26200 + randi() % 600
	_run.call_deferred()


func _set_hour(h: float) -> void:
	clock.total_minutes = 2.0 * 1440.0 + h * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()


func _run() -> void:
	_test_catalog()
	_test_color()
	_test_rooms_and_lux()
	_test_switching()
	_test_evening()
	_test_usage()
	await _test_day_night()
	await _test_world()
	_test_remote_apply()
	await _test_multiplayer()
	clock.running = false
	finish("test_room_lighting")


# ---------------------------------------------------------------- katalog

func _test_catalog() -> void:
	section("Katalog svítidel")
	var errs: Array = Catalog.validate(LotGrid.CELL)
	check(errs.is_empty(), "katalog je konzistentní (včetně parametrů světla)", str(errs))
	var ids: Array = Catalog.ids_in("lighting")
	check(ids.size() == 4 and ids.has("lamp_bare_bulb") and ids.has("lamp_table") and ids.has("lamp_floor") and ids.has("lamp_led_cool"),
		"4 svítidla v kategorii Osvětlení", str(ids))
	var all_spec := true
	for id in ids:
		var sp: Dictionary = RL.spec(String(id))
		if sp.is_empty() or not RL.LAMP_KINDS.has(String(sp["kind"])):
			all_spec = false
	check(all_spec, "každé svítidlo má lm, W, K a druh")
	check(RL.spec("sofa_lagom").is_empty() and RL.spec("neexistuje").is_empty() and RL.spec("").is_empty(), "jiné položky nejsou svítidla")
	var bulb: Dictionary = RL.spec("lamp_bare_bulb")
	var led: Dictionary = RL.spec("lamp_led_cool")
	check(float(bulb["lm"]) / float(bulb["watt"]) < 20.0 and float(led["lm"]) / float(led["watt"]) > 80.0,
		"stará žárovka má mizernou účinnost, LED dobrou (lm/W)", "%.1f vs %.1f" % [float(bulb["lm"]) / float(bulb["watt"]), float(led["lm"]) / float(led["watt"])])
	check(int(Catalog.get_item("lamp_bare_bulb")["price"]) < int(Catalog.get_item("lamp_table")["price"])
		and int(Catalog.get_item("lamp_bare_bulb")["appeal"]) < 0, "holá žárovka: nejlevnější k pořízení, ale ponurá")
	var place_ok := true
	for id in ids:
		if String(Catalog.get_item(String(id))["place"]) != "indoor" or String(Catalog.get_item(String(id))["tag"]) != "":
			place_ok = false
	check(place_ok, "svítidla jsou vnitřní dekorace bez akcí")


func _test_color() -> void:
	section("Barva světla z teploty")
	var warm: Color = RL.kelvin_color(2700.0)
	var cool: Color = RL.kelvin_color(5000.0)
	var day: Color = RL.kelvin_color(6500.0)
	check(absf(warm.r - 1.0) < 1e-6 and warm.b < 0.6 and warm.g < 0.85, "2700 K: teplé (r = 1, málo modré)", str(warm))
	check(cool.b > warm.b + 0.25 and cool.b > 0.8, "5000 K: chladnější", str(cool))
	check(day.r > 0.95 and day.g > 0.9 and day.b > 0.9, "6500 K: skoro bílé", str(day))
	var nanc: Color = RL.kelvin_color(NAN)
	check(nanc.is_equal_approx(RL.kelvin_color(2700.0)) and RL.kelvin_color(-50.0).r <= 1.0 and RL.kelvin_color(1e9).b <= 1.0, "NaN = 2700 K, extrémy oříznuté")


# ---------------------------------------------------------------- místnosti, osvětlenost

func _lot() -> RefCounted:
	var lot = LotGrid.new()
	lot.setup(Vector2(-10, -10), Vector2(10, 10))
	lot.rebuild()
	lot.funds = 1000000
	return lot


## Dvě místnosti 3 × 3 m (stejné jako test_room_atmosphere): A a B, dveře mezi nimi, okna.
func _two_rooms(lot) -> Dictionary:
	var w := {}
	for spec in [["a_n", 8, 8, 20, 8], ["a_w", 8, 8, 8, 20], ["ab", 20, 8, 20, 20], ["a_s", 8, 20, 20, 20],
			["b_n", 20, 8, 32, 8], ["b_e", 32, 8, 32, 20], ["b_s", 20, 20, 32, 20]]:
		var r: Dictionary = lot.build_wall(spec[1], spec[2], spec[3], spec[4], 0.0)
		if not bool(r["ok"]):
			return {"error": "%s: %s" % [spec[0], r["reason"]]}
		w[spec[0]] = int(r["wid"])
	for spec in [["door_a", "a_s", "door", 4], ["door_ab", "ab", "door", 1], ["win_b", "b_e", "window", 4]]:
		var r2: Dictionary = lot.build_opening(w[spec[1]], spec[2], spec[3], 0.0)
		if not bool(r2["ok"]):
			return {"error": "%s: %s" % [spec[0], r2["reason"]]}
	return {"walls": w}


var PA := Vector2(-10.0 + 14.0 * 0.25, -10.0 + 14.0 * 0.25)
var PB := Vector2(-10.0 + 26.0 * 0.25, -10.0 + 14.0 * 0.25)


func _buy(lot, id: String, p: Vector2) -> bool:
	var c: Vector2i = lot.snap_anchor(id, p, 0)
	var r: Dictionary = lot.buy(id, c.x, c.y, 0, 0.0)
	return bool(r["ok"])


func _reg(lot, p: Vector2) -> Dictionary:
	return RA.region_at(Vector3(p.x, 0, p.y), false, lot, false)


func _test_rooms_and_lux() -> void:
	section("Lampy v místnostech a osvětlenost")
	var lot = _lot()
	var built := _two_rooms(lot)
	check(not built.has("error"), "dvě místnosti postaveny", str(built.get("error", "")))
	if built.has("error"):
		return
	var ok_a := _buy(lot, "lamp_floor", PA + Vector2(-0.75, -0.75))
	var ok_b := _buy(lot, "lamp_bare_bulb", PB + Vector2(0.75, -0.75))
	check(ok_a and ok_b, "stojací lampa v A, holá žárovka v B (postavená místnost = uvnitř)")
	var cg: Vector2i = lot.snap_anchor("plant_monstera", PA, 0)
	var cg_ok: String = lot.check("planter_raised", cg.x, cg.y, 0)
	for off in [Vector2(0.0, -1.0), Vector2(0.5, -1.0), Vector2(0.75, 0.0), Vector2(-0.25, 0.5)]:
		if cg_ok == "":
			break
		cg = lot.snap_anchor("planter_raised", PA + off, 0)
		cg_ok = lot.check("planter_raised", cg.x, cg.y, 0)
	check(cg_ok == "", "venkovní záhon do postavené místnosti smí (bez střechy – může to být ohrada; staré savy zůstanou)", cg_ok)
	var cl: Vector2i = lot.snap_anchor("lamp_table", Vector2(0.0, 8.5), 0)
	check(lot.check("lamp_table", cl.x, cl.y, 0) == "indoor_only", "lampa na otevřenou zahradu nejde")
	var ra := _reg(lot, PA)
	var rb := _reg(lot, PB)
	var ls: Array = RL.lamps(lot, false)
	check(ls.size() == 2 and String(ls[0]["key"]) != String(ls[1]["key"]), "dvě lampy, každá ve své místnosti", str(ls.map(func(l): return l["key"])))
	var ia: Dictionary = RL.illuminance(ra, ls, true, true)
	var ib: Dictionary = RL.illuminance(rb, ls, true, true)
	var expect_a := 1100.0 * RL.UF / 9.0
	check(absf(float(ia["lux"]) - expect_a) < 0.01 and absf(float(ia["warm"]) - 1.0) < 1e-6 and float(ia["bare"]) == 0.0,
		"A: E = 1100 lm × 0,55 / 9 m² ≈ %.0f lx, teplé" % expect_a, str(ia))
	check(absf(float(ib["lux"]) - 750.0 * RL.UF / 9.0) < 0.01 and absf(float(ib["bare"]) - 1.0) < 1e-6, "B: holá žárovka, jen její světlo (zeď stíní lampu z A)", str(ib))
	check(float(RL.illuminance(ra, ls, false, true)["lux"]) == 0.0 and float(RL.illuminance(ra, ls, true, false)["lux"]) == 0.0, "nesvítí se nebo není proud = 0 lx")
	var garden := RA.region_at(Vector3(0, 0, 8.0), false, lot, false)
	check(garden["kind"] == "outside" and float(RL.illuminance(garden, ls, true, true)["lux"]) == 0.0, "venku se umělé světlo nepočítá")
	# Pevné regiony: stropní světla domu
	var house := RA.region_at(Vector3(2.5, 0, -0.85), false, null, false)
	var bath := RA.region_at(Vector3(-5.0, 0, 3.0), false, null, false)
	var annex := RA.region_at(Vector3(7.9, 0, 3.03), true, null, false)
	check(absf(float(RL.illuminance(house, [], true, true)["lux"]) - 120.0) < 1e-6 and absf(float(RL.illuminance(bath, [], true, true)["lux"]) - 200.0) < 1e-6
		and absf(float(RL.illuminance(annex, [], true, true)["lux"]) - 100.0) < 1e-6, "pevný dům 120 lx, koupelna 200 lx, pokoj přístavby 100 lx")
	check(float(RL.illuminance(house, [], true, false)["lux"]) == 0.0, "bez proudu nesvítí ani strop domu")
	var hl := [{"key": "house", "lm": 1100.0, "watt": 13.0, "kelvin": 2700.0, "kind": "shade"}]
	var ih: Dictionary = RL.illuminance(house, hl, true, true)
	check(float(ih["lux"]) > 120.0 and float(ih["warm"]) < RL.DOMINANT, "lampa v otevřeném domě přidá, ale nepřevládne nad stropními světly", str(ih))
	# Vybouraná zeď: obě lampy v jedné místnosti
	var walls: Dictionary = built["walls"]
	for oid in lot.sorted_oids():
		if int(lot.openings[oid]["wid"]) == int(walls["ab"]):
			lot.remove_opening(oid, 0.0)
	var rw: Dictionary = lot.remove_wall(int(walls["ab"]), 0.0)
	var ls2: Array = RL.lamps(lot, false)
	check(bool(rw["ok"]) and String(ls2[0]["key"]) == String(ls2[1]["key"]), "po vybourání zdi jsou obě lampy v jedné místnosti", str(rw))
	var i2: Dictionary = RL.illuminance(_reg(lot, PA), ls2, true, true)
	check(absf(float(i2["lux"]) - 1850.0 * RL.UF / float(_reg(lot, PA)["area"])) < 0.05 and float(i2["bare"]) > 0.3 and float(i2["bare"]) < 0.5,
		"společná místnost: světlo se sčítá a dělí plochou", str(i2))
	check(float(RL.illuminance({"kind": "built", "key": "room:1", "area": 0.0}, ls2, true, true)["lux"]) == 0.0
		and float(RL.illuminance({"kind": "built", "key": "room:1", "area": NAN}, ls2, true, true)["lux"]) == 0.0, "nulová / NaN plocha = 0")
	check(RL.lamps(null, false).is_empty(), "bez parcely žádné lampy")


func _test_switching() -> void:
	section("Spínání podle obsazené místnosti")
	var occ := {"room:5": true, "house": true, "outside": true, "away": true}
	check(RL.lit_regions(occ, 1.0, true).is_empty() and RL.lit_regions(occ, RL.LAMP_SUN, true).is_empty(), "ve dne nic nesvítí")
	var lit: Dictionary = RL.lit_regions(occ, 0.0, true)
	check(lit.has("room:5") and lit.has("house") and not lit.has("outside") and not lit.has("away"), "v noci svítí obsazené místnosti, venku ne", str(lit))
	check(RL.lit_regions(occ, 0.0, false).is_empty(), "bez proudu nic")
	check(RL.lit_regions({}, 0.0, true).is_empty(), "prázdný dům nesvítí")
	check(RL.lit_regions(occ, NAN, true).is_empty(), "NaN slunce = nesvítí")
	check(RL.lit_regions(occ, RA.sun(19.3), true).has("house") and not RL.lit_regions(occ, RA.sun(18.0), true).has("house"),
		"rozsvítí se kolem půl osmé, v šest ještě ne", "%.2f %.2f" % [RA.sun(19.3), RA.sun(18.0)])


func _test_evening() -> void:
	section("Večerní účinek")
	var room := {"key": "room:5", "kind": "built", "area": 9.0, "df": 0.5}
	var dark := {"lux": 0.0, "lamp_lux": 0.0, "warm": 0.0, "bare": 0.0, "cool": 0.0}
	var r: Dictionary = RL.evening_effect({"eve_h": 3}, room, dark, 0.8, true, true)
	check(int(r["state"]["eve_h"]) == 0 and (r["moodlet"] as Dictionary).is_empty(), "ve dne: večerní série končí, nic")
	r = RL.evening_effect({"eve_h": 1}, room, dark, 0.0, false, true)
	check(int(r["state"]["eve_h"]) == 1 and (r["moodlet"] as Dictionary).is_empty(), "spánek: beze změny")
	r = RL.evening_effect({"eve_h": 1}, {"kind": "away"}, dark, 0.0, true, true)
	check(int(r["state"]["eve_h"]) == 1 and (r["moodlet"] as Dictionary).is_empty(), "mimo parcelu: beze změny")
	r = RL.evening_effect({"eve_h": 1}, {"kind": "outside"}, dark, 0.0, true, true)
	check((r["moodlet"] as Dictionary).is_empty(), "venku v noci: nic")
	var st := {}
	var got: Array = []
	for i in 5:
		var e: Dictionary = RL.evening_effect(st, room, dark, 0.0, true, true)
		st = e["state"]
		got.append([int(st["eve_h"]), String(e["moodlet"].get("id", "")), float(e["moodlet"].get("strength", 0.0))])
	check(got[0][1] == "" and got[1][1] == "vecer_potme" and got[1][2] < 0.0 and got[4][2] < got[1][2] - 1e-9 and got[4][2] >= -1.5 - 1e-9,
		"potmě: 1. hodina nic, od 2. „Večer potmě“, roste a je omezené", str(got))
	var np: Dictionary = RL.evening_effect({"eve_h": 1}, room, dark, 0.0, true, false)
	check(String(np["moodlet"].get("id", "")) == "bez_proudu" and float(np["moodlet"]["strength"]) < float(got[1][2]) - 0.5,
		"odpojený proud: silnější „Bez proudu“", str(np["moodlet"]))
	var warm := {"lux": 67.0, "lamp_lux": 67.0, "warm": 1.0, "bare": 0.0, "cool": 0.0}
	r = RL.evening_effect({"eve_h": 4}, room, warm, 0.0, true, true)
	check(int(r["state"]["eve_h"]) == 0 and String(r["moodlet"].get("id", "")) == "utulne_svetlo" and float(r["moodlet"]["strength"]) > 0.0,
		"teplé světlo lampy: „Útulné večerní světlo“ a série končí")
	var bare := {"lux": 46.0, "lamp_lux": 46.0, "warm": 0.0, "bare": 1.0, "cool": 0.0}
	r = RL.evening_effect({}, room, bare, 0.0, true, true)
	check(String(r["moodlet"].get("id", "")) == "hola_zarovka" and float(r["moodlet"]["strength"]) < 0.0, "holá žárovka: ponurá nálada")
	var cool := {"lux": 146.0, "lamp_lux": 146.0, "warm": 0.0, "bare": 0.0, "cool": 1.0}
	r = RL.evening_effect({"eve_h": 3}, room, cool, 0.0, true, true)
	check((r["moodlet"] as Dictionary).is_empty() and int(r["state"]["eve_h"]) == 0, "studené LED: vidět je, bez útulnosti, bez trestu")
	var harsh := {"lux": 900.0, "lamp_lux": 900.0, "warm": 1.0, "bare": 0.0, "cool": 0.0}
	r = RL.evening_effect({}, room, harsh, 0.0, true, true)
	check((r["moodlet"] as Dictionary).is_empty(), "přesvětleno (900 lx): útulné to není")
	var house := {"key": "house", "kind": "house", "area": 100.25}
	var hi: Dictionary = RL.illuminance(house, [], true, true)
	r = RL.evening_effect({}, house, hi, 0.0, true, true)
	check((r["moodlet"] as Dictionary).is_empty(), "výchozí dům se stropními světly: neutrální (žádný bonus zdarma)")
	r = RL.evening_effect({"eve_h": "x"}, room, {"lux": NAN}, 0.0, true, true)
	check(int(r["state"]["eve_h"]) == 1, "nesmysl ve stavu a NaN lux = potmě, bez pádu")
	r = RL.evening_effect({"eve_h": 999}, room, dark, 0.0, true, true)
	check(int(r["state"]["eve_h"]) <= 24 and float(r["moodlet"]["strength"]) >= -1.5 - 1e-9, "série i síla omezené")
	var M = load("res://scripts/sim/mood.gd")
	var ok := true
	for id in RL.MOODLETS:
		if not M.EMOTIONS.has(String(RL.MOODLETS[id]["emo"])):
			ok = false
	check(ok, "emoce moodletů existují v Mood.EMOTIONS")
	check(RL.evening_word({"kind": "built"}, dark, true) == "večer potmě" and RL.evening_word({"kind": "built"}, dark, false) == "večer bez proudu"
		and RL.evening_word({"kind": "built"}, warm, true).begins_with("večer útulně") and RL.evening_word({"kind": "built"}, bare, true).begins_with("večer holá žárovka")
		and RL.evening_word({"kind": "outside"}, warm, true) == "", "slovní popis večera pro UI")


func _test_usage() -> void:
	section("Spotřeba lamp a účet za energii")
	var ls := [{"key": "a", "watt": 60.0}, {"key": "b", "watt": 13.0}, {"key": "c", "watt": 22.0}]
	var u_bulb: float = RL.usage_minutes(ls, {"a": true}, 60.0)
	var u_led: float = RL.usage_minutes(ls, {"b": true}, 60.0)
	check(absf(u_bulb - 5.4) < 1e-6 and absf(u_led - 1.17) < 1e-6, "hodina žárovky 60 W = 5,4 vážených minut, lampa 13 W = 1,17", "%.3f %.3f" % [u_bulb, u_led])
	check(RL.usage_minutes(ls, {}, 60.0) == 0.0 and RL.usage_minutes(ls, {"a": true}, NAN) == 0.0 and RL.usage_minutes(ls, {"a": true}, -5.0) == 0.0,
		"nesvítí / NaN / záporný čas = 0")
	var b := Bills.new()
	var u0: float = b.usage
	b.note_usage("light", u_bulb * 5.0)
	var per_week: float = (b.usage - u0) / 60.0 * float(Bills.ENERGY_PER_HOUR) * 7.0
	check(b.usage > u0 and per_week > 60.0 and per_week < 150.0, "žárovka 5 h denně ≈ %.0f kr týdně navíc (LED by stála ~%.0f kr)" % [per_week, per_week * 13.0 / 60.0])
	b.power_off = true
	var u1: float = b.usage
	b.note_usage("light", 100.0)
	check(b.usage == u1, "při odpojeném proudu se nic neúčtuje")


# ---------------------------------------------------------------- DayNight

func _test_day_night() -> void:
	section("DayNight: lampy podle místnosti a proudu")
	var dn := Node3D.new()
	dn.set_script(DayNight)
	add_child(dn)
	await get_tree().process_frame
	var l_on := OmniLight3D.new()
	var l_off := OmniLight3D.new()
	var l_fixed := OmniLight3D.new()
	var shade := StandardMaterial3D.new()
	shade.set_meta("glow_base", 1.6)
	l_on.set_meta("lamp_on", true)
	l_on.set_meta("energy_mul", 0.5)
	l_on.set_meta("shade", shade)
	l_off.set_meta("lamp_on", false)
	for l in [l_on, l_off, l_fixed]:
		dn.add_child(l)
		dn.add_interior_light(l)
	dn._lamp_level = 1.0
	dn.apply_lamps()
	check(l_on.visible and absf(l_on.light_energy - DayNight.LAMP_ENERGY * 0.5) < 1e-6 and not l_off.visible and l_off.light_energy == 0.0
		and l_fixed.visible and absf(l_fixed.light_energy - DayNight.LAMP_ENERGY) < 1e-6, "zapnutá lampa svítí svou silou, vypnutá ne, stropní světlo podle soumraku")
	check(absf(shade.emission_energy_multiplier - 1.6) < 1e-6, "stínidlo / žárovka svítí s lampou")
	dn.power_off = true
	dn.apply_lamps()
	check(not l_on.visible and not l_fixed.visible and l_fixed.light_energy == 0.0 and shade.emission_energy_multiplier < 0.3,
		"odpojený proud: zhasne vše včetně stropu, žárovka jen doutná ve tmě (odraz)")
	dn.power_off = false
	l_fixed.free()
	dn.apply_lamps()
	check(dn.interior_lights.size() == 2, "zrušené světlo se z DayNight vyřadí (žádný pád)")
	dn.queue_free()
	await get_tree().process_frame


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


func _buy_near(lot, id: String, centers: Array) -> int:
	for c in centers:
		for dx in [0.0, 0.5, -0.5, 1.0, -1.0]:
			for dz in [0.0, 0.5, -0.5, 1.0, -1.0]:
				var p := (c as Vector2) + Vector2(dx, dz)
				var a: Vector2i = lot.snap_anchor(id, p, 0)
				var r: Dictionary = lot.buy(id, a.x, a.y, 0, float(clock.total_minutes))
				if bool(r["ok"]):
					return int(r.get("uid", lot.sorted_uids()[-1]))
	return 0


func _test_world() -> void:
	section("Herní svět")
	var world := _offline_world("LightWorld", {"room_light": true, "bills": true})
	await get_tree().process_frame
	check(world.room_light_enabled and world.has_method("_lamp_tick") and world.sims.size() >= 3, "svět se světlem, účty a domácností")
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
		s.away = false
	var lot = world.lot
	var uid := _buy_near(lot, "lamp_floor", [Vector2(2.5, -0.85), Vector2(1.5, 1.5), Vector2(4.0, 2.0)])
	check(uid > 0, "stojací lampa koupena do domu (uid %d)" % uid)
	var bad_out := 0
	for pt in [Vector2(2.5, -0.85), Vector2(-2.0, 1.0), Vector2(1.0, -2.5)]:
		var ch: Vector2i = lot.snap_anchor("bench_garden", pt, 0)
		if lot.check("bench_garden", ch.x, ch.y, 0) == "outdoor_only":
			bad_out += 1
	check(bad_out >= 1, "do pevného domu venkovní věc dál nejde (outdoor_only)")
	world.lot_sync_nodes()
	_set_hour(21.0)
	_move(a, Vector3(2.5, 0, -0.85))
	_move(b, Vector3(-10.0, 0, -8.0))
	_move(c, Vector3(-10.0, 0, -7.0))
	world._lamp_minutes = 0.0
	world._lamp_tick(Main.LAMP_TICK)
	var st: Dictionary = world.lamp_state
	check(bool(st.get("powered", false)) and (st["lit"] as Dictionary).has("house"), "21:00, postava v domě: dům svítí", str(st.get("lit", {})))
	var node = world.lot_node(uid)
	if node != null and node.has_meta("lot_light"):
		check(bool(node.get_meta("lot_light").get_meta("lamp_on", false)), "uzel lampy: lamp_on = true")
	# Spotřeba se účtuje
	var bills = world.dynamics.bills
	var u0: float = bills.usage
	world._lamp_tick(30.0)
	check(bills.usage > u0 and absf((bills.usage - u0) - RL.usage_minutes(world.lamp_state["lamps"], world.lamp_state["lit"], 30.0)) < 1e-6,
		"svítící lampa zvedá spotřebu energie", "%.3f → %.3f" % [u0, bills.usage])
	# Postava odejde ven: dům je prázdný → lampa zhasne, nic se neúčtuje
	_move(a, Vector3(-10.0, 0, -6.0))
	world._lamp_tick(Main.LAMP_TICK)
	var u1: float = bills.usage
	world._lamp_tick(30.0)
	check(not (world.lamp_state["lit"] as Dictionary).has("house") and bills.usage == u1, "prázdný dům: lampa zhasne, neúčtuje se")
	if node != null and node.has_meta("lot_light"):
		check(not bool(node.get_meta("lot_light").get_meta("lamp_on", true)), "uzel lampy: lamp_on = false")
	# Spící postava lampu nerozsvítí
	_move(a, Vector3(2.5, 0, -0.85))
	a.state = a.State.ACTING
	a.current_action = {"name": "sleep", "id": "sleep", "tags": ["sleep"]}
	world._lamp_tick(Main.LAMP_TICK)
	check(a._is_sleeping() and not (world.lamp_state["lit"] as Dictionary).has("house"), "spící postava lampu nerozsvítí")
	a.state = a.State.IDLE
	a.current_action = {}
	# Ve dne nic
	_set_hour(12.0)
	world._lamp_tick(Main.LAMP_TICK)
	check((world.lamp_state["lit"] as Dictionary).is_empty(), "v poledne lampy nesvítí")
	# Večerní nálada v domě se stropními světly a lampou: neutrální; večer v koupelně OK
	_set_hour(21.0)
	_move(a, Vector3(2.5, 0, -0.85))
	a.mood.remove_moodlet("vecer_potme")
	a.mood.remove_moodlet("bez_proudu")
	world._room_state[String(a.name)] = {}
	world.room_atmosphere_hour(false)
	world.room_atmosphere_hour(false)
	check(not a.mood.has_moodlet("vecer_potme") and not a.mood.has_moodlet("bez_proudu") and int(world._room_state[String(a.name)].get("eve_h", -1)) == 0,
		"dům s proudem: večer ne potmě", str(world._room_state[String(a.name)]))
	check(world._room_state[String(a.name)].has("dark_h"), "denní série zůstává ve stavu vedle večerní")
	# Odpojený proud: tma, „Bez proudu“, lampy zhasnou, neúčtuje se
	bills.power_off = true
	check(world.bills_power_off(), "domácnost bez proudu")
	world._lamp_tick(Main.LAMP_TICK)
	check(not bool(world.lamp_state["powered"]) and (world.lamp_state["lit"] as Dictionary).is_empty(), "bez proudu nic nesvítí")
	world.room_atmosphere_hour(false)
	world.room_atmosphere_hour(false)
	check(a.mood.has_moodlet("bez_proudu"), "druhá hodina večer bez proudu: „Bez proudu – večer potmě“")
	var info: Dictionary = world.room_info(Vector3(2.5, 0, -0.85))
	check(String(info.get("evening", "")) == "večer bez proudu" and String(info.get("text", "")).find("bez proudu") >= 0, "room_info: večer bez proudu", String(info.get("text", "")))
	bills.power_off = false
	var info2: Dictionary = world.room_info(Vector3(2.5, 0, -0.85))
	check(float(info2.get("evening_lux", 0.0)) > 120.0 and String(info2.get("evening", "")).begins_with("večer"), "room_info po zapojení: %s" % String(info2.get("evening", "")))
	# Den resetuje večerní sérii; mimo parcelu nic
	_set_hour(12.0)
	world.room_atmosphere_hour(false)
	check(int(world._room_state[String(a.name)].get("eve_h", -1)) == 0, "přes den se večerní série nuluje")
	# Vypnuté room_light: _lot_appeal_tick lampy nespíná
	world.room_light_enabled = false
	world.lamp_state = {}
	world._lot_appeal_minutes = 0.0
	world._lot_appeal_tick(10.0)
	check(world.lamp_state.is_empty(), "vypnuté světlo místností: lampy se neřídí (výchozí chování podle soumraku)")
	world.room_light_enabled = true
	world._lamp_tick(NAN)
	world._lamp_tick(-10.0)
	check(is_finite(world._lamp_minutes), "NaN / záporný čas nic nerozbije")
	# Výkon
	_set_hour(21.0)
	var t0 := Time.get_ticks_usec()
	for i in 50:
		world._lamp_tick(Main.LAMP_TICK)
	var per := float(Time.get_ticks_usec() - t0) / 50000.0
	check(per < 3.0, "_lamp_tick: %.3f ms" % per)
	var t1 := Time.get_ticks_usec()
	for i in 30:
		world.room_atmosphere_hour(true)
	var per2 := float(Time.get_ticks_usec() - t1) / 30000.0
	check(per2 < 6.0, "room_atmosphere_hour se světlem: %.3f ms" % per2)
	world.free()


# ---------------------------------------------------------------- síť

func _test_remote_apply() -> void:
	section("Klient: validace stavu lamp od serveru")
	check(RL.MAX_LAMP_UIDS == LotGrid.MAX_ITEMS, "limit paketu = limit předmětů parcely")
	var w := _offline_world("LampRemote")
	var bad := [[["x"], false], [[1, 2], "ano"], [[0], false], [[-3], false], [[1, 1], false], [[1.5], false],
		[null, false], ["1,2", false], [range(1, 70), false], [[1, 2], 1]]
	var rej := 0
	for b in bad:
		if not w.lamps_apply_remote(b[0], b[1]):
			rej += 1
	check(rej == bad.size() and w._lamp_view.is_empty(), "%d/%d vadných paketů odmítnuto, stav beze změny" % [rej, bad.size()])
	check(w.lamps_apply_remote(PackedInt32Array([3, 7]), true) and (w._lamp_view["on"] as Dictionary).has(7) and bool(w._lamp_view["power_off"]),
		"platný paket (PackedInt32Array) převzat")
	check(w.lamps_apply_remote([], false) and (w._lamp_view["on"] as Dictionary).is_empty(), "prázdný seznam = vše zhasnuto")
	var ns: Array = w.lamp_net_state()
	check(ns.size() == 2 and (ns[0] as Array).is_empty() and ns[1] == false, "lamp_net_state")
	w.free()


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


func _lamp_on(w: Node3D, uid: int) -> Variant:
	var n = w.lot_node(uid)
	if n == null or not n.has_meta("lot_light"):
		return null
	return bool(n.get_meta("lot_light").get_meta("lamp_on", true))


func _test_multiplayer() -> void:
	section("Multiplayer: lampy a proud ze serveru (ENet)")
	_set_hour(21.0)
	var server := _branch("LampServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false})
	check(server.net.mode == NetSession.Mode.DEDICATED and server.room_light_enabled, "dedikovaný server se světlem místností")
	var a := _client("LampClientA", "Svetlonos")
	check(await wait_until(func(): return a.net.my_sim != "", 6.0), "klient přivítán")
	var uid := _buy_near(server.lot, "lamp_floor", [Vector2(2.5, -0.85), Vector2(1.5, 1.5), Vector2(4.0, 2.0)])
	server.lot_sync_nodes()
	server.net.broadcast_lot()
	check(uid > 0 and await wait_until(func(): return a.lot.items.has(uid) and a.lot_node(uid) != null, 3.0), "lampa koupená na serveru dorazila klientovi")
	for s2 in server.sims:
		s2.away = false
		if s2._is_sleeping():
			s2.state = s2.State.IDLE
			s2.current_action = {}
		_move(s2, Vector3(-10.0, 0, -8.0))
	_move(server.sims[0], Vector3(2.5, 0, -0.85))
	server._lamp_minutes = 0.0
	server._lamp_tick(Main.LAMP_TICK)
	check((server.lamp_state["lit"] as Dictionary).has("house"), "server: dům obsazený, lampa svítí")
	check(await wait_until(func(): return _lamp_on(a, uid) == true and (a._lamp_view.get("on", {}) as Dictionary).has(uid), 3.0),
		"klient: lampa svítí podle serveru")
	_move(server.sims[0], Vector3(-10.0, 0, -6.0))
	server._lamp_tick(Main.LAMP_TICK)
	check(await wait_until(func(): return _lamp_on(a, uid) == false, 3.0), "klient: prázdný dům → lampa zhasne i u klienta")
	var bills = server.dynamics.get("bills")
	if bills != null:
		bills.power_off = true
		_move(server.sims[0], Vector3(2.5, 0, -0.85))
		server._lamp_tick(Main.LAMP_TICK)
		check(await wait_until(func(): return bool(a._lamp_view.get("power_off", false)), 3.0) and _lamp_on(a, uid) == false,
			"klient: odpojený proud → tma (lampa zhasnutá, power_off)")
		# Pozdní připojení dostane aktuální stav.
		var b := _client("LampClientB", "Pozdni")
		check(await wait_until(func(): return b.net.my_sim != "" and bool(b._lamp_view.get("power_off", false)) and b.lot_node(uid) != null, 6.0),
			"pozdě připojený hráč dostane stav lamp a proudu")
		bills.power_off = false
		server._lamp_tick(Main.LAMP_TICK)
		check(await wait_until(func(): return _lamp_on(b, uid) == true and not bool(b._lamp_view.get("power_off", true)), 3.0),
			"po zapojení proudu svítí i u pozdního klienta")
		var sent: String = server.net._lamps_sent
		server._lamp_tick(Main.LAMP_TICK)
		check(server.net._lamps_sent == sent, "beze změny se znovu neposílá")
		b.net.shutdown()
		await wait_seconds(0.2)
		b.get_parent().queue_free()
	else:
		check(false, "server má účty domácnosti")
	# Klient nemůže poslat stav lamp serveru (RPC jen od autority).
	var lit_before: Dictionary = (server.lamp_state["lit"] as Dictionary).duplicate()
	a.net._s2c_lamps.rpc_id(1, PackedInt32Array([]), true)
	await wait_seconds(0.4)
	check(server._lamp_view.get("power_off", false) == false and (server.lamp_state["lit"] as Dictionary) == lit_before, "klient stav lamp na serveru nezmění")
	for w in [a, server]:
		w.net.shutdown()
	await wait_seconds(0.3)
	for w in [a, server]:
		w.get_parent().queue_free()
	await wait_seconds(0.2)
