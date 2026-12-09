extends "res://tests/test_base.gd"
## (b) B5d podlahy a povrchy stěn (9. 12. 2026): katalog SurfaceFinish (ceny, odrazivost, vlhkost, plíseň),
## LotGrid v5 (povrchy s kotvou, atomické nahrazení, vratky, limit, save v4→v5, apply_public fuzz),
## RoomAtmosphere (region s povrchy, rozdělení/spojení místností, plocha stěn, plošná atmosféra),
## RoomLighting (tmavá stěna spolkne světlo), herní svět (finish_quote, akce, vlhkost → plíseň → moodlet, vizuál,
## room_info), NetSession validace a ENet (klient objedná povrch, server rozhodne, snímek dorazí), výkon.

const SF := preload("res://scripts/world/surface_finish.gd")
const RA := preload("res://scripts/world/room_atmosphere.gd")
const RL := preload("res://scripts/world/room_lighting.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const FinishVisual := preload("res://scripts/world/finish_visual.gd")
const Main := preload("res://main.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const NetSession := preload("res://scripts/net/net_session.gd")

var clock: Node
var save_dir := ""
var port := 0
var PA := Vector2(-10.0 + 14.0 * 0.25, -10.0 + 14.0 * 0.25)
var PB := Vector2(-10.0 + 26.0 * 0.25, -10.0 + 14.0 * 0.25)


func _ready() -> void:
	watchdog_seconds = 170.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 2.0 * 1440.0 + 12.0 * 60.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-surface-finish-" + str(OS.get_process_id())
	randomize()
	port = 26800 + randi() % 600
	_run.call_deferred()


func _run() -> void:
	_test_catalog()
	_test_damp_model()
	_test_lot_finishes()
	_test_regions()
	_test_split_merge()
	_test_save()
	_test_public()
	await _test_world()
	_test_net_validation()
	await _test_multiplayer()
	_test_performance()
	clock.running = false
	finish("test_surface_finish")


# ---------------------------------------------------------------- pomocné

func _lot() -> RefCounted:
	var lot = LotGrid.new()
	lot.setup(Vector2(-10, -10), Vector2(10, 10))
	lot.rebuild()
	lot.funds = 1000000
	return lot


## Dvě místnosti 3 × 3 m (stejné jako test_room_lighting): A (bez okna) a B (okno ven), dveře mezi nimi.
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


## Kopie parcely bez povrchů (srovnání atmosféry).
func _lot_copy_without_finishes(lot) -> RefCounted:
	var c = _lot()
	var d: Dictionary = lot.to_dict()
	d["finishes"] = []
	c.from_dict(d, 0.0)
	return c


func _cell(lot, p: Vector2) -> Vector2i:
	return lot.cell_of_world(p)


func _reg(lot, p: Vector2) -> Dictionary:
	return RA.region_at(Vector3(p.x, 0, p.y), false, lot, false)


## Povrch do regionu bodu p přes LotGrid (cena z plochy, nahrazení jako v main.finish_quote).
func _finish(lot, surface: String, id: String, p: Vector2, now: float = 0.0) -> Dictionary:
	var c := _cell(lot, p)
	var t: Dictionary = RA.finish_targets(lot, false, surface, c.x, c.y)
	var m2: float = RA.surface_m2(lot, t["region"], surface)
	return lot.add_finish(surface, id, c.x, c.y, SF.price(id, m2), t["fids"], now)


# ---------------------------------------------------------------- katalog

func _test_catalog() -> void:
	section("Katalog povrchů")
	var errs: Array = SF.validate()
	check(errs.is_empty(), "katalog konzistentní", str(errs))
	var fl: Array = SF.ids("floor")
	var wa: Array = SF.ids("wall")
	check(fl.size() == 5 and wa.size() == 6, "5 podlah a 6 povrchů stěn", "%d / %d" % [fl.size(), wa.size()])
	var sorted_ok := true
	for i in range(1, fl.size()):
		if int(SF.FLOORS[fl[i]]["per_m2"]) < int(SF.FLOORS[fl[i - 1]]["per_m2"]):
			sorted_ok = false
	check(sorted_ok and fl[0] == "fl_linoleum" and fl[-1] == "fl_oak", "podlahy podle ceny (linoleum → dub)", str(fl))
	check(SF.has("floor", "fl_oak") and not SF.has("wall", "fl_oak") and not SF.has("floor", 5) and not SF.has(null, "fl_oak")
		and not SF.has("floor", "x".repeat(40)) and not SF.has("ceiling", "fl_oak"), "has() hlídá druh, typ a délku")
	check(SF.surface_of("wa_dark") == "wall" and SF.surface_of("fl_tiles") == "floor" and SF.surface_of("??") == "", "surface_of")
	check(SF.price("fl_oak", 10.0) == 14900 and SF.price("wa_white", 31.2) == int(ceil(45.0 * 31.2)), "cena = kr/m² × plocha (nahoru)",
		"%d %d" % [SF.price("fl_oak", 10.0), SF.price("wa_white", 31.2)])
	check(SF.price("fl_oak", 1.0e9) == SF.max_price("fl_oak") and SF.price("fl_oak", -5.0) == 0 and SF.price("nic", 5.0) == -1
		and SF.price("fl_oak", NAN) == -1, "cena: strop plochy, záporná = 0, neznámé/NaN = −1")
	check(absf(SF.light_mult(SF.DEFAULT_REFL) - 1.0) < 1e-9 and absf(SF.daylight_mult(SF.DEFAULT_REFL) - 1.0) < 1e-9,
		"výchozí omítka = beze změny světla")
	var dark := SF.light_mult(SF.wall_refl("wa_dark"))
	var white := SF.light_mult(SF.wall_refl("wa_white"))
	check(dark > 0.6 and dark < 0.8 and white > 1.0 and white < 1.1, "tmavě modrá ~0,7× světla, bílá trochu víc", "%.3f / %.3f" % [dark, white])
	check(SF.daylight_mult(0.2) > 0.8 and SF.daylight_mult(0.2) < SF.daylight_mult(0.85), "denní světlo se mění méně než od lamp")
	check(SF.light_mult(NAN) == 1.0 and SF.wall_refl("fl_oak") == SF.DEFAULT_REFL, "NaN / podlaha místo stěny = výchozí")
	check(SF.appeal("fl_oak", "wa_wood", false) == 5.0 and SF.appeal("fl_oak", "", true) == 3.0 + SF.MOULD_APPEAL and SF.appeal("", "", false) == 0.0,
		"atmosféra: dub + dřevo = 5, plíseň −4")
	check(SF.describe("fl_oak", "wa_dark", 0).contains("polyká světlo") and SF.describe("", "", 2).begins_with("plíseň (strhnout zdarma") and SF.describe("", "", 0) == "",
		"popis pro UI")


func _test_damp_model() -> void:
	section("Vlhkost a plíseň (čistá funkce)")
	var d := 0.0
	var days := 0
	while d < SF.MOULD_AT and days < 100:
		d = SF.damp_step(d, "fl_carpet", true, false, 24.0)
		days += 1
	check(days == 10, "koberec v koupelně bez okna → plíseň za 10 dní", str(days))
	var dv := 0.0
	var days_v := 0
	while dv < SF.MOULD_AT and days_v < 100:
		dv = SF.damp_step(dv, "fl_carpet", true, true, 24.0)
		days_v += 1
	check(days_v == 17, "s oknem (větrání) později – 17 dní", str(days_v))
	check(SF.damp_step(0.0, "fl_tiles", true, false, 24.0 * 365.0) == 0.0 and SF.damp_step(0.0, "wa_tiles", true, false, 1000.0) == 0.0,
		"dlažba a obklad nevlhnou nikdy")
	var paint := 0.0
	for i in 30:
		paint = SF.damp_step(paint, "wa_white", true, false, 24.0)
	check(paint < SF.MOULD_AT and paint > SF.DAMP_BAND, "bílá malba v koupelně za měsíc jen vlhne", str(paint))
	check(SF.damp_step(0.6, "fl_carpet", false, false, 24.0) < 0.6 and SF.damp_step(0.02, "fl_carpet", false, false, 24.0) == 0.0,
		"suchý region vysychá")
	check(SF.damp_step(1.05, "fl_carpet", false, true, 24.0 * 30.0) == 1.05, "plíseň sama nezmizí")
	check(SF.damp_step(1.19, "fl_carpet", true, false, 1000.0) == SF.DAMP_MAX, "strop vlhkosti")
	check(SF.damp_step(NAN, "fl_carpet", true, false, 24.0) > 0.0 and SF.damp_step(0.3, "fl_carpet", true, false, NAN) == 0.3
		and SF.damp_step(0.3, "nic", true, false, 24.0) == 0.3, "NaN a neznámé id nic nerozbijí")
	check(SF.damp_band(0.2) == 0 and SF.damp_band(0.5) == 1 and SF.damp_band(1.0) == 2 and SF.damp_band(NAN) == 0, "pásma 0/1/2")
	var m1 := SF.hour_moodlet({"mould": true, "band": 2, "fresh": true}, true)
	var m2 := SF.hour_moodlet({"mould": false, "band": 1, "fresh": false}, true)
	var m3 := SF.hour_moodlet({"mould": false, "band": 0, "fresh": true}, true)
	check(String(m1.get("id", "")) == "plisen" and float(m1["strength"]) < 0.0 and String(m2.get("id", "")) == "vlhko"
		and String(m3.get("id", "")) == "novy_pokoj" and float(m3["strength"]) > 0.0, "moodlety: plíseň > vlhko > nový pokoj")
	check(SF.hour_moodlet({"mould": true}, false).is_empty() and SF.hour_moodlet({}, true).is_empty(), "spící postava / bez povrchu nic")


# ---------------------------------------------------------------- LotGrid

func _test_lot_finishes() -> void:
	section("LotGrid v5: povrchy, peníze, vratky")
	var lot = _lot()
	var built := _two_rooms(lot)
	check(not built.has("error"), "dvě místnosti", str(built.get("error", "")))
	if built.has("error"):
		return
	check(LotGrid.VERSION == 5, "formát parcely v5")
	var f0: int = lot.funds
	var r := _finish(lot, "floor", "fl_oak", PA, 100.0)
	check(bool(r["ok"]) and int(r["price"]) == SF.price("fl_oak", 9.0) and lot.funds == f0 - int(r["price"]),
		"dub do A: 9 m² × 1490 kr", str(r))
	var rev: int = lot.revision
	var c := _cell(lot, PA)
	check(lot.check_finish_anchor(c.x, c.y) == "" and lot.check_finish_anchor(-1, 0) == "out_of_bounds"
		and lot.check_finish_anchor(1.5, 0) == "out_of_bounds" and lot.check_finish_anchor("1", 0) == "out_of_bounds", "kotva: v mřížce, celé číslo")
	# Kotva na statické buňce
	var st_lot = _lot()
	st_lot.add_static_rect(Rect2(Vector2(0, 0), Vector2(1, 1)))
	st_lot.rebuild()
	var sc: Vector2i = st_lot.cell_of_world(Vector2(0.5, 0.5))
	check(st_lot.check_finish_anchor(sc.x, sc.y) == "blocked", "kotva ve zdi / statické buňce nejde")
	# Neplatné vstupy nic nezmění
	var bad := [["floor", "wa_dark"], ["wall", "fl_oak"], ["roof", "fl_oak"], [1, "fl_oak"], ["floor", null]]
	var all_bad := true
	for b in bad:
		var rb: Dictionary = lot.add_finish(b[0], b[1], c.x, c.y, 10, [], 0.0)
		if bool(rb["ok"]) or String(rb["reason"]) != "finish_bad":
			all_bad = false
	check(all_bad and lot.revision == rev and lot.finishes.size() == 1, "druh/id/typ neplatný → finish_bad, beze změny")
	check(not bool(lot.add_finish("floor", "fl_oak", c.x, c.y, SF.max_price("fl_oak") + 1, [], 0.0)["ok"])
		and not bool(lot.add_finish("floor", "fl_oak", c.x, c.y, -1, [], 0.0)["ok"]), "cena mimo 0..max se odmítne")
	check(String(lot.add_finish("floor", "fl_tiles", c.x, c.y, 10, [999], 0.0)["reason"]) == "unknown_fid"
		and String(lot.add_finish("floor", "fl_tiles", c.x, c.y, 10, ["1"], 0.0)["reason"]) == "unknown_fid", "nahrazovaný povrch musí existovat")
	var fa: int = int(r["fid"])
	check(String(lot.add_finish("wall", "wa_dark", c.x, c.y, 10, [fa], 0.0)["reason"]) == "finish_bad", "stěnou nejde nahradit podlahu")
	# Nahrazení do 24 h: plná vratka
	var f1: int = lot.funds
	var r2 := _finish(lot, "floor", "fl_tiles", PA, 500.0)
	check(bool(r2["ok"]) and int(r2["refund"]) == int(r["price"]) and lot.funds == f1 + int(r["price"]) - int(r2["price"])
		and not lot.finishes.has(fa) and lot.finishes.size() == 1, "dlažba nahradí dub, do 24 h celá cena zpět", str(r2))
	# Po 24 h už nic
	var f2: int = lot.funds
	var r3 := _finish(lot, "floor", "fl_linoleum", PA, 500.0 + 2000.0)
	check(bool(r3["ok"]) and int(r3["refund"]) == 0 and lot.funds == f2 - int(r3["price"]), "po 24 h starý povrch nic nevrátí")
	# Atomicita: málo peněz → nic se nezmění (ani starý povrch nezmizí)
	lot.funds = 10
	var snap: Dictionary = lot.to_dict()
	var r4 := _finish(lot, "floor", "fl_oak", PA, 3000.0)
	check(not bool(r4["ok"]) and String(r4["reason"]) == "funds" and lot.to_dict() == snap, "málo peněz: beze změny (atomicky)")
	# Peníze do vratky + rozpočtu stačí
	lot.funds = 1000000
	var r5 := _finish(lot, "wall", "wa_dark", PA, 3000.0)
	check(bool(r5["ok"]) and lot.finishes.size() == 2, "stěny A tmavě modré (podlaha zůstává)")
	# Odstranění
	var fw := int(r5["fid"])
	var f3: int = lot.funds
	var rr: Dictionary = lot.remove_finish(fw, 3100.0)
	check(bool(rr["ok"]) and int(rr["refund"]) == int(r5["price"]) and lot.funds == f3 + int(r5["price"]) and not lot.finishes.has(fw),
		"stržení do 24 h vrátí cenu")
	check(String(lot.remove_finish(fw, 0.0)["reason"]) == "unknown_fid" and String(lot.remove_finish("x", 0.0)["reason"]) == "unknown_fid",
		"neexistující / špatný typ")
	check(lot.finish_refund_value(int(r3["fid"]), 100.0) == 0, "hodiny dozadu = žádná vratka")
	# Limit
	var lim = _lot()
	lim.funds = 100000000
	var placed := 0
	for i in LotGrid.MAX_FINISHES + 3:
		var rl: Dictionary = lim.add_finish("floor", "fl_linoleum", i % 60, i / 60, 0, [], 0.0)
		if bool(rl["ok"]):
			placed += 1
		elif String(rl["reason"]) != "finish_limit":
			placed = -1000
	check(placed == LotGrid.MAX_FINISHES, "limit %d povrchů" % LotGrid.MAX_FINISHES, str(placed))
	# Vlhkost: revize jen při změně pásma
	var fid_l := int(r3["fid"])
	var rv: int = lot.revision
	check(not lot.set_finish_damp(fid_l, 0.3) and lot.revision == rv, "malá změna vlhkosti revizi nezvedne")
	check(lot.set_finish_damp(fid_l, 0.6) and lot.revision == rv + 1, "přechod do „vlhko“ ano")
	check(not lot.set_finish_damp(fid_l, NAN) and float(lot.finishes[fid_l]["damp"]) == 0.6 and not lot.set_finish_damp(99999, 1.0),
		"NaN / neznámý povrch ignorován")
	lot.set_finish_damp(fid_l, 9.0)
	check(float(lot.finishes[fid_l]["damp"]) == SF.DAMP_MAX, "vlhkost oříznutá na strop")


# ---------------------------------------------------------------- regiony

func _test_regions() -> void:
	section("Regiony: povrchy, světlo, atmosféra, plocha")
	var lot = _lot()
	var built := _two_rooms(lot)
	if built.has("error"):
		check(false, "místnosti", str(built["error"]))
		return
	var ra0 := _reg(lot, PA)
	var rb0 := _reg(lot, PB)
	check(String(ra0["floor"]) == "" and absf(float(ra0["refl"]) - SF.DEFAULT_REFL) < 1e-9 and (ra0["fin"] as Dictionary).is_empty(),
		"bez povrchů: výchozí omítka")
	var a_floor: float = RA.surface_m2(lot, ra0, "floor")
	var a_wall: float = RA.surface_m2(lot, ra0, "wall")
	var b_wall: float = RA.surface_m2(lot, rb0, "wall")
	check(absf(a_floor - 9.0) < 1e-6 and absf(a_wall - 12.0 * SF.WALL_H) < 1e-6, "A: 9 m² podlahy, obvod 12 m × 2,6 m stěn", "%.2f / %.2f" % [a_floor, a_wall])
	var glass := float(lot.room_record(lot.room_at(PB))["glass"])
	check(glass > 0.0 and absf(b_wall - (12.0 * SF.WALL_H - glass)) < 1e-6, "B: stěny bez skla okna", "%.2f sklo %.2f" % [b_wall, glass])
	var house := RA.region_at(Vector3(2.5, 0, -0.85), false, null, false)
	check(absf(RA.surface_m2(null, house, "wall") - 92.0) < 1e-6 and absf(RA.surface_m2(null, house, "floor") - 100.25) < 1e-6
		and RA.surface_m2(lot, {"kind": "outside"}, "floor") == 0.0, "pevný dům: plochy z WorldBuilderu, venku 0")
	_finish(lot, "floor", "fl_oak", PA)
	_finish(lot, "wall", "wa_dark", PA)
	var ra := _reg(lot, PA)
	var rb := _reg(lot, PB)
	check(String(ra["floor"]) == "fl_oak" and String(ra["wall"]) == "wa_dark" and String(rb["floor"]) == "" and String(rb["wall"]) == "",
		"povrchy patří jen místnosti A")
	check(absf(float(ra["refl"]) - 0.2) < 1e-9 and float(ra["df"]) <= float(ra0["df"]), "tmavá stěna: odrazivost 0,2, denní světlo nevzroste")
	# Světlo od lamp v tmavé místnosti
	var lamp := [{"key": String(ra["key"]), "lm": 1100.0, "watt": 13.0, "kelvin": 2700.0, "kind": "shade"}]
	var ia: Dictionary = RL.illuminance(ra, lamp, true, true)
	var ia0: Dictionary = RL.illuminance(ra0, lamp, true, true)
	check(absf(float(ia["lux"]) - float(ia0["lux"]) * SF.light_mult(0.2)) < 1e-6 and absf(float(ia["warm"]) - 1.0) < 1e-6,
		"lampa v tmavě modré místnosti dá ~70 % luxů, podíly druhů zůstanou", "%.1f vs %.1f" % [float(ia["lux"]), float(ia0["lux"])])
	# Atmosféra plošně jen v A
	var src: Array = RA.appeal_sources(lot, false)
	var flat := src.filter(func(s): return bool(s.get("flat", false)))
	check(flat.size() == 1 and absf(float(flat[0]["appeal"]) - 4.0) < 1e-9, "jeden plošný zdroj: dub 3 + tmavě modrá 1", str(flat))
	var corner := PA + Vector2(1.3, 1.3)
	check(absf(RA.appeal_in(flat, corner, String(ra["key"])) - 4.0) < 1e-9 and RA.appeal_in(flat, PB, String(rb["key"])) == 0.0
		and absf(RA.appeal_in(src, PB, String(rb["key"])) - RA.appeal_in(RA.appeal_sources(_lot_copy_without_finishes(lot), false), PB, String(rb["key"]))) < 1e-9,
		"atmosféra povrchů v celé A (i v rohu), v B beze změny")
	# Plíseň sráží
	var fid_floor: int = lot.sorted_fids()[0]
	lot.set_finish_damp(fid_floor, 1.0)
	var ram := _reg(lot, PA)
	check(bool(ram["fin"]["mould"]) and int(ram["fin"]["band"]) == 2, "plíseň v regionu")
	check(absf(RA.appeal_in(RA.appeal_sources(lot, false), corner, String(ram["key"])) - (4.0 + SF.MOULD_APPEAL)) < 1e-9, "plíseň −4 k atmosféře")
	check(RA.describe(ram, 0.0).contains("podlaha Dubová prkna") and RA.describe(ram, 0.0).contains("plíseň"), "popis místnosti uvádí povrchy a plíseň",
		RA.describe(ram, 0.0))
	# Mokré regiony
	var wet: Dictionary = RA.wet_keys(lot, false)
	check(wet.has("bathroom") and not wet.has(String(ra["key"])), "koupelna je mokrá, A ne")
	var sh: Vector2i = lot.snap_anchor("shower_cabin", PA + Vector2(-0.5, -0.5), 0)
	var rbuy: Dictionary = lot.buy("shower_cabin", sh.x, sh.y, 0, 0.0)
	check(bool(rbuy["ok"]) and RA.wet_keys(lot, false).has(String(ra["key"])), "sprcha udělá z A mokrý region", str(rbuy))
	# Venku povrch nejde
	var gc := _cell(lot, Vector2(0, 8.0))
	var tg: Dictionary = RA.finish_targets(lot, false, "floor", gc.x, gc.y)
	check(String(tg["kind"]) == "outside", "zahrada = outside (main odmítne finish_outside)")


func _test_split_merge() -> void:
	section("Rozdělení a spojení místností")
	var lot = _lot()
	var built := _two_rooms(lot)
	if built.has("error"):
		check(false, "místnosti", str(built["error"]))
		return
	var ra := _finish(lot, "floor", "fl_carpet", PA)
	var rb := _finish(lot, "floor", "fl_tiles", PB)
	check(bool(ra["ok"]) and bool(rb["ok"]), "A koberec, B dlažba")
	var w_ab: int = built["walls"]["ab"]
	var wrec: Dictionary = lot.walls[w_ab].duplicate()
	var rr: Dictionary = lot.remove_wall(w_ab, 0.0)
	check(bool(rr["ok"]), "zeď mezi A a B zbourána")
	var ma := _reg(lot, PA)
	var mb := _reg(lot, PB)
	check(String(ma["key"]) == String(mb["key"]) and String(ma["floor"]) == "fl_tiles", "spojená místnost: platí novější povrch (dlažba)",
		"%s %s" % [ma["key"], ma["floor"]])
	check(lot.finishes.size() == 2, "starší záznam zůstává uložený (spí)")
	var t: Dictionary = RA.finish_targets(lot, false, "floor", _cell(lot, PA).x, _cell(lot, PA).y)
	check((t["fids"] as Array).size() == 2, "nový povrch ve spojené místnosti nahradí oba záznamy", str(t["fids"]))
	var rw: Dictionary = lot.build_wall(int(wrec["x0"]), int(wrec["z0"]), int(wrec["x1"]), int(wrec["z1"]), 0.0)
	check(bool(rw["ok"]), "zeď zase postavena")
	check(String(_reg(lot, PA)["floor"]) == "fl_carpet" and String(_reg(lot, PB)["floor"]) == "fl_tiles", "po rozdělení má každá část zase svůj povrch")


# ---------------------------------------------------------------- uložení

func _test_save() -> void:
	section("Save v5 a migrace z v4")
	var lot = _lot()
	_two_rooms(lot)
	_finish(lot, "floor", "fl_oak", PA, 50.0)
	_finish(lot, "wall", "wa_paper", PB, 60.0)
	lot.set_finish_damp(lot.sorted_fids()[1], 0.7)
	var d: Dictionary = lot.to_dict()
	check(LotGrid.validate_snapshot(d) == "" and (d["finishes"] as Array).size() == 2 and int(d["next_fid"]) == 3, "snímek v5 platný")
	var l2 = _lot()
	var res: Dictionary = l2.from_dict(JSON.parse_string(JSON.stringify(d)), 100.0)
	check(bool(res["ok"]) and l2.to_dict() == d, "round-trip přes JSON beze změny", str(res.get("reason", "")))
	check(absf(float(l2.finishes[l2.sorted_fids()[1]]["damp"]) - 0.7) < 1e-9 and String(_reg(l2, PA)["floor"]) == "fl_oak", "vlhkost a region po načtení")
	# v4 bez povrchů
	var d4: Dictionary = d.duplicate(true)
	d4["version"] = 4
	d4.erase("finishes")
	d4.erase("next_fid")
	var l4 = _lot()
	var r4: Dictionary = l4.from_dict(d4, 0.0)
	check(LotGrid.validate_snapshot(d4) == "" and bool(r4["ok"]) and l4.finishes.is_empty() and int(l4.to_dict()["version"]) == 5,
		"save v4 → parcela bez povrchů, uloží se jako v5")
	# Poškozené snímky
	var cases := {}
	var e1: Dictionary = d.duplicate(true)
	e1["finishes"][0]["id"] = "fl_gold"
	cases["neznámé id"] = e1
	var e2: Dictionary = d.duplicate(true)
	e2["finishes"][0]["surface"] = "wall"
	cases["id a druh nesedí"] = e2
	var e3: Dictionary = d.duplicate(true)
	e3["finishes"][0]["damp"] = 5.0
	cases["vlhkost mimo"] = e3
	var e4: Dictionary = d.duplicate(true)
	e4["finishes"][0]["fid"] = 7
	cases["fid ≥ next_fid"] = e4
	var e5: Dictionary = d.duplicate(true)
	e5["finishes"][0]["hack"] = 1
	cases["klíč navíc"] = e5
	var e6: Dictionary = d.duplicate(true)
	e6["finishes"][1]["fid"] = e6["finishes"][0]["fid"]
	cases["duplicitní fid"] = e6
	var e7: Dictionary = d.duplicate(true)
	e7["finishes"] = "x"
	cases["není pole"] = e7
	var e8: Dictionary = d.duplicate(true)
	e8.erase("next_fid")
	cases["chybí next_fid"] = e8
	var e9: Dictionary = d.duplicate(true)
	e9["finishes"][0]["paid"] = -5
	cases["záporná cena"] = e9
	var all_rej := true
	var which := ""
	for k in cases:
		if LotGrid.validate_snapshot(cases[k]) == "":
			all_rej = false
			which += k + "; "
	check(all_rej, "poškozené snímky odmítnuty (%d případů)" % cases.size(), which)
	# Kotva mimo mřížku: vyřadit, vratka nejvýš max. cena
	var e10: Dictionary = d.duplicate(true)
	e10["finishes"][0]["cx"] = 5000
	e10["finishes"][0]["paid"] = 90000000
	var l10 = _lot()
	var f_before := int(e10["funds"])
	var r10: Dictionary = l10.from_dict(e10, 0.0)
	check(bool(r10["ok"]) and int(r10["dropped_finishes"]) == 1 and l10.finishes.size() == 1
		and l10.funds == f_before + SF.max_price("fl_oak"), "kotva mimo mřížku: vyřazena, vratka jen do max. ceny (save netiskne peníze)",
		"%d → %d" % [f_before, l10.funds])
	lot.reset()
	check(lot.finishes.is_empty() and lot.next_fid == 1, "reset vymaže povrchy")


# ---------------------------------------------------------------- síť (veřejný snímek)

func _test_public() -> void:
	section("Veřejný snímek a podvržené pakety")
	var lot = _lot()
	_two_rooms(lot)
	_finish(lot, "floor", "fl_oak", PA)
	_finish(lot, "wall", "wa_dark", PB)
	var snap: Dictionary = lot.public_snapshot()
	var cl = _lot()
	check(cl.apply_public(JSON.parse_string(JSON.stringify(snap))) and cl.finishes.size() == 2
		and String(_reg(cl, PA)["floor"]) == "fl_oak" and String(_reg(cl, PB)["wall"]) == "wa_dark", "klient převezme povrchy (i přes JSON)")
	check(RA.finish_map(cl, false).keys() == RA.finish_map(lot, false).keys(), "klient a server mají stejnou mapu povrchů")
	var keep: Dictionary = cl.to_dict()
	var bad_ok := true
	var which := ""
	var mutations := [
		func(s): s["fin"][0][2] = "fl_gold",
		func(s): s["fin"][0][1] = "wall",
		func(s): s["fin"][0][3] = 99999,
		func(s): s["fin"][0][4] = -1,
		func(s): s["fin"][0][7] = 3.0,
		func(s): s["fin"][0][7] = NAN,
		func(s): s["fin"][0].append(1),
		func(s): s["fin"][1][0] = s["fin"][0][0],
		func(s): s["fin"] = {},
		func(s): s["fin"][0][6] = -1,
		func(s): s["fin"][0][2] = 42,
	]
	var i := 0
	for m in mutations:
		var s2: Dictionary = snap.duplicate(true)
		s2["rev"] = int(s2["rev"]) + 10
		m.call(s2)
		if cl.apply_public(s2):
			bad_ok = false
			which += str(i) + " "
		i += 1
	check(bad_ok and cl.to_dict() == keep, "podvržené povrchy odmítnuty, klient beze změny (%d mutací)" % mutations.size(), which)
	var big: Dictionary = snap.duplicate(true)
	var arr: Array = []
	for k in LotGrid.MAX_FINISHES + 1:
		arr.append([k + 1, "floor", "fl_oak", 1, 1, 0.0, 0, 0.0])
	big["fin"] = arr
	check(not cl.apply_public(big), "víc než limit povrchů odmítnuto")
	var v4: Dictionary = snap.duplicate(true)
	v4["v"] = 4
	v4.erase("fin")
	check(cl.apply_public(v4) and cl.finishes.is_empty(), "starší server (v4) bez povrchů")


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


func _test_world() -> void:
	section("Herní svět: nabídka, akce, vlhkost, nálada, vizuál")
	var world := _offline_world("FinishWorld", {"room_light": true})
	await get_tree().process_frame
	check(world.has_method("finish_quote") and world._finish_visual != null and world.sims.size() >= 3, "svět s povrchy a domácností")
	if world.sims.size() < 3:
		world.free()
		return
	var lot = world.lot
	lot.funds = 500000
	var hc: Vector2i = lot.cell_of_world(Vector2(2.5, -2.0))
	var q: Dictionary = world.finish_quote("floor", "fl_oak", hc.x, hc.y)
	check(bool(q["ok"]) and String(q["key"]) == "house" and int(q["price"]) == SF.price("fl_oak", 100.25), "dům: dub na 100 m²", str(q))
	var f0: int = lot.funds
	var r: Dictionary = world.lot_apply_action("finish", ["floor", "fl_oak", hc.x, hc.y], "tester")
	check(bool(r["ok"]) and lot.funds == f0 - int(q["price"]), "akce finish strhne cenu z nabídky")
	check(String(world.finish_quote("floor", "fl_oak", hc.x, hc.y)["reason"]) == "finish_same", "stejný povrch znovu = finish_same")
	var gc: Vector2i = lot.cell_of_world(Vector2(6.0, 8.0))
	check(String(world.finish_quote("floor", "fl_oak", gc.x, gc.y)["reason"]) == "finish_outside", "zahrada: finish_outside")
	check(String(world.finish_quote("floor", "wa_dark", hc.x, hc.y)["reason"]) == "finish_bad" and String(world.finish_quote("floor", "fl_oak", -3, 0)["reason"]) == "out_of_bounds",
		"neplatné id / kotva")
	check(String(world.lot_apply_action("finish", ["floor", "fl_oak", hc.x], "")["reason"]) == "finish_bad"
		and String(world.lot_apply_action("unfinish", [], "")["reason"]) == "unknown_fid", "špatný počet argumentů")
	# Koupelna: koberec → plíseň
	var bc: Vector2i = lot.cell_of_world(Vector2(-5.0, 2.5))
	var rq: Dictionary = world.finish_quote("floor", "fl_carpet", bc.x, bc.y)
	check(bool(rq["ok"]) and String(rq["key"]) == "bathroom", "koupelna: nabídka koberce", str(rq))
	var rbath: Dictionary = world.lot_apply_action("finish", ["floor", "fl_carpet", bc.x, bc.y], "tester")
	check(bool(rbath["ok"]), "koberec do koupelny (no comment)")
	var bath_fid := int(rbath["fid"])
	var changed_bands := 0
	for h in 24 * 11:
		if world.finish_damp_hour(1.0):
			changed_bands += 1
	var bd := float(lot.finishes[bath_fid]["damp"])
	var oak_fid: int = int(r["fid"])
	check(bd >= SF.MOULD_AT and changed_bands == 2 and float(lot.finishes[oak_fid]["damp"]) == 0.0,
		"11 dní: koberec v koupelně zplesnivěl (2 změny pásma), dub v suchém domě ne", "%.3f, změn %d" % [bd, changed_bands])
	var a: Node3D = world.sims[0]
	a.away = false
	if a._is_sleeping():
		a.state = a.State.IDLE
		a.current_action = {}
	_move(a, Vector3(-5.0, 0, 2.5))
	for s in world.sims:
		if s != a:
			_move(s, Vector3(-10.0, 0, -8.0))
	clock.total_minutes = 5.0 * 1440.0 + 11.0 * 60.0
	world.room_atmosphere_hour(true)
	check(_has_moodlet(a, "plisen"), "postava v koupelně: „Plíseň a zatuchlina“")
	var info: Dictionary = world.room_info(Vector3(-5.0, 0, 2.5))
	check(String(info.get("text", "")).contains("plíseň") and String(info.get("text", "")).contains("Zátěžový koberec"), "room_info ukazuje plíseň",
		String(info.get("text", "")))
	# Výměna za dlažbu plíseň odstraní
	var rt: Dictionary = world.lot_apply_action("finish", ["floor", "fl_tiles", bc.x, bc.y], "tester")
	check(bool(rt["ok"]) and not lot.finishes.has(bath_fid) and int((world.room_info(Vector3(-5.0, 0, 2.5)).get("fin", {}) as Dictionary).get("band", 9)) == 0,
		"výměna povrchu: plíseň pryč")
	# Čerstvě předělaný pokoj (dlažba v koupelně je nová, dub v domě je starší než 2 dny)
	world.room_atmosphere_hour(true)
	check(_has_moodlet(a, "novy_pokoj"), "v čerstvě předělané koupelně dobrá nálada")
	var b2: Node3D = world.sims[1]
	b2.away = false
	if b2._is_sleeping():
		b2.state = b2.State.IDLE
		b2.current_action = {}
	_move(b2, Vector3(2.5, 0, -2.0))
	world.room_atmosphere_hour(true)
	check(not _has_moodlet(b2, "novy_pokoj"), "dub položený před 3 dny už „nový“ není")
	# Vizuál
	world.lot_apply_action("finish", ["wall", "wa_paper", hc.x, hc.y], "tester")
	var fv: Node3D = world._finish_visual
	check(int(fv.stats["floors"]) == 2 and int(fv.stats["floor_quads"]) > 0 and int(fv.stats["wall_quads"]) > 0, "vizuál: 2 podlahy, obklad stěn domu", str(fv.stats))
	var wall_nodes := fv.get_children().filter(func(n): return n.has_meta("finish_wall"))
	var reg_ok := true
	if world.wall_cutaway != null:
		for n in wall_nodes:
			if not world.wall_cutaway.has_wall(n):
				reg_ok = false
	check(not wall_nodes.is_empty() and reg_ok, "obklady registrované do ořezu stěn (%d)" % wall_nodes.size())
	var builds: int = int(fv.stats["builds"])
	world.lot_sync_nodes()
	check(int(fv.stats["builds"]) == builds, "beze změny se vizuál nestaví znovu")
	# Pokrytí: buňky podlahy domu ~ plocha
	var house_floor = fv.get_node_or_null("Floor_house")
	check(house_floor != null and (house_floor as MeshInstance3D).mesh != null, "podlaha domu jako mesh")
	# Textury: procedurální vzory deterministické
	var i1: Image = FinishVisual.pattern_image("planks", false)
	var i2: Image = FinishVisual.pattern_image("planks", false)
	var im: Image = FinishVisual.pattern_image("planks", true)
	check(i1.get_data() == i2.get_data() and i1.get_data() != im.get_data() and i1.get_width() == FinishVisual.TEX_SIZE, "procedurální textura deterministická, plíseň ji změní")
	var all_pat := true
	for p in SF.PATTERNS:
		var img: Image = FinishVisual.pattern_image(p, false)
		if img == null or img.get_width() != FinishVisual.TEX_SIZE:
			all_pat = false
	check(all_pat, "všech %d vzorů se vygeneruje" % SF.PATTERNS.size())
	# Save světa
	var gs = load("res://scripts/save/game_save.gd")
	var cap: Dictionary = gs.capture(world)
	check(bool(cap.get("ok", false)) and (cap["data"]["lot"]["finishes"] as Array).size() == lot.finishes.size()
		and gs.validate_data(cap["data"], world).get("ok", false), "uložená hra obsahuje povrchy a projde validací", str(cap.get("reason", "")))
	world.queue_free()
	await get_tree().process_frame


func _has_moodlet(s: Node3D, id: String) -> bool:
	if s.mood == null:
		return false
	if s.mood.has_method("has_moodlet"):
		return s.mood.has_moodlet(id)
	for m in s.mood.moodlets:
		if String(m.get("id", "")) == id:
			return true
	return false


# ---------------------------------------------------------------- NetSession

func _test_net_validation() -> void:
	section("NetSession: validace požadavků na povrch")
	var world := _offline_world("FinishNetWorld")
	var net = world.net
	world.lot.funds = 500000
	var hc: Vector2i = world.lot.cell_of_world(Vector2(2.5, -2.0))
	var bad := [
		["finish", ["floor", "fl_oak", hc.x]],
		["finish", ["floor", "fl_gold", hc.x, hc.y]],
		["finish", ["wall", "fl_oak", hc.x, hc.y]],
		["finish", [5, "fl_oak", hc.x, hc.y]],
		["finish", ["floor", "fl_oak", -1, hc.y]],
		["finish", ["floor", "fl_oak", hc.x, 99999]],
		["finish", ["floor", "fl_oak", 1.5, hc.y]],
		["finish", ["floor" + "x".repeat(20), "fl_oak", hc.x, hc.y]],
		["unfinish", ["1"]],
		["unfinish", [0]],
		["unfinish", [1, 2]],
	]
	var rej := 0
	for b in bad:
		if net.handle_lot_action(1, b[0], b[1]) == "Neplatný požadavek.":
			rej += 1
	check(rej == bad.size() and world.lot.finishes.is_empty(), "%d neplatných požadavků odmítnuto" % bad.size(), "%d/%d" % [rej, bad.size()])
	check(net.handle_lot_action(1, "finish", ["floor", "fl_oak", hc.x, hc.y]) == "" and world.lot.finishes.size() == 1, "platný požadavek projde")
	var gc: Vector2i = world.lot.cell_of_world(Vector2(6.0, 8.0))
	check(net.handle_lot_action(1, "finish", ["floor", "fl_oak", gc.x, gc.y]) == String(LotGrid.REASON_TEXT["finish_outside"]), "zahrada: srozumitelné odmítnutí")
	var fid: int = world.lot.sorted_fids()[0]
	check(net.handle_lot_action(1, "unfinish", [fid]) == "" and world.lot.finishes.is_empty(), "stržení povrchu")
	world.free()


# ---------------------------------------------------------------- ENet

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


func _test_multiplayer() -> void:
	section("Multiplayer: povrch objedná klient, rozhodne server (ENet)")
	var server := _branch("FinishServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false})
	server.lot.funds = 500000
	var a := _client("FinishClientA", "Malir")
	check(await wait_until(func(): return a.net.my_sim != "", 6.0), "klient přivítán")
	var hc: Vector2i = server.lot.cell_of_world(Vector2(2.5, -2.0))
	var f0: int = server.lot.funds
	a.net.request_lot_action("finish", ["wall", "wa_ochre", hc.x, hc.y])
	check(await wait_until(func(): return server.lot.finishes.size() == 1, 3.0), "server provedl povrch od klienta")
	check(await wait_until(func(): return a.lot.finishes.size() == 1 and String(RA.region_at(Vector3(2.5, 0, -2.0), false, a.lot, false)["wall"]) == "wa_ochre", 3.0),
		"klient dostal snímek a vidí okrovou stěnu")
	check(server.lot.funds == f0 - SF.price("wa_ochre", 92.0), "cenu spočítal server z plochy domu")
	check(int(a._finish_visual.stats["wall_quads"]) > 0, "klient postavil obklad stěn")
	# Klient nemůže měnit parcelu sám ani podvrhnout vlhkost
	check(a.finish_damp_hour(500.0) == false and float(a.lot.finishes.values()[0]["damp"]) == 0.0, "klient vlhkost nepočítá")
	var bad_before: int = int(server.net.stats.get("rejected", 0))
	a.net._c2s_lot.rpc_id(1, "finish", ["wall", "wa_dark", 1.5, hc.y])
	await wait_seconds(0.3)
	check(int(server.net.stats.get("rejected", 0)) > bad_before and String(server.lot.finishes.values()[0]["id"]) == "wa_ochre", "podvržené RPC odmítnuto")
	# Pozdě připojený hráč
	var b := _client("FinishClientB", "Pozdni")
	check(await wait_until(func(): return b.net.my_sim != "" and b.lot.finishes.size() == 1, 6.0), "pozdní hráč dostane povrchy")
	for w in [a, b, server]:
		w.net.shutdown()
	await wait_seconds(0.3)
	for w in [a, b, server]:
		w.get_parent().queue_free()
	await wait_seconds(0.2)


# ---------------------------------------------------------------- výkon

func _test_performance() -> void:
	section("Výkon")
	var lot = _lot()
	_two_rooms(lot)
	for i in 40:
		lot.add_finish("floor" if i % 2 == 0 else "wall", "fl_linoleum" if i % 2 == 0 else "wa_white", (i * 7) % 80, (i * 3) % 80, 0, [], 0.0)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		lot.revision += 1
		RA.finish_map(lot, false)
	var per := float(Time.get_ticks_usec() - t0) / 200.0
	check(per < 4000.0, "finish_map bez cache (40 povrchů) < 4 ms", "%.0f µs" % per)
	var t1 := Time.get_ticks_usec()
	for i in 1000:
		_reg(lot, PA)
	var per_reg := float(Time.get_ticks_usec() - t1) / 1000.0
	check(per_reg < 200.0, "region_at s povrchy (cache) < 0,2 ms", "%.1f µs" % per_reg)
	var ra_reg := _reg(lot, PA)
	var w1: float = RA.surface_m2(lot, ra_reg, "wall")
	var t3 := Time.get_ticks_usec()
	for i in 200:
		RA.surface_m2(lot, ra_reg, "wall")
	var per_m2 := float(Time.get_ticks_usec() - t3) / 200.0
	check(per_m2 < 50.0 and absf(w1 - 12.0 * SF.WALL_H) < 1e-6, "plocha stěn z cache (síťový požadavek nepročesává mřížku) < 50 µs", "%.1f µs" % per_m2)
	var fv := Node3D.new()
	fv.set_script(FinishVisual)
	fv.lot = lot
	add_child(fv)
	var t2 := Time.get_ticks_usec()
	fv.sync()
	var vis_ms := float(Time.get_ticks_usec() - t2) / 1000.0
	check(vis_ms < 400.0, "stavba vizuálu povrchů < 400 ms", "%.1f ms" % vis_ms)
	fv.queue_free()
