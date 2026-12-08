extends "res://tests/test_base.gd"
## B5 (2. 12. 2026): ořez stěn kamerou (WallCutaway).
## Čisté rozhodnutí occludes() (mezi kamerou a ohniskem, boční pásmo, výška paprsku, vzdálenost),
## syntetické stěny (animace výšky, jen-stín originálů, klon s přesnou horní hranou, tmavý řez, nadpraží
## zmizí, otočené a nekrabicové díly, sklo jako extra uzly, hystereze a doba držení, režimy, zrušení
## a zbourání, neplatná registrace, výkon 200 stěn), skutečný svět (stěny domu v plné výšce a
## registrované, přední stěna se sníží a zadní ne, stěna postavená hráčem i s dveřmi, kolize/LotGrid
## beze změny, přestavba a zbourání, postava v práci není ohniskem, klávesa C a GameSettings,
## nastavení v menu, přístavba s nízkou pravou stěnou).

const Main := preload("res://main.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const WallCutaway := preload("res://scripts/world/wall_cutaway.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")

var clock: Node
var save_dir := ""
var gs: Node
var _gs_persist := true
var _gs_mode := "cut"


func _ready() -> void:
	watchdog_seconds = 150.0
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 1000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	save_dir = "user://test-wall-cutaway-" + str(OS.get_process_id())
	gs = get_node("/root/GameSettings")
	_gs_persist = gs.persist
	_gs_mode = String(gs.get_value("wall_mode"))
	gs.persist = false
	_run.call_deferred()


func _run() -> void:
	_test_geometry()
	await _test_synthetic()
	await _test_hysteresis_and_modes()
	await _test_lifecycle()
	await _test_performance()
	await _test_world()
	await _test_world_annex()
	await _test_settings()
	gs.set_value("wall_mode", _gs_mode, false)
	gs.persist = _gs_persist
	clock.running = false
	finish("test_wall_cutaway")


# ---------------------------------------------------------------- pomůcky

## Stěna jako ve hře (StaticBody3D + kolize + omítka „Body“ + sokl), osa X = délka.
func _wall_body(parent: Node3D, a: Vector2, b: Vector2, h := 2.7, header := false) -> StaticBody3D:
	var body := StaticBody3D.new()
	var mid := (a + b) * 0.5
	body.position = Vector3(mid.x, 0, mid.y)
	body.rotation_degrees = Vector3(0, 0.0 if is_equal_approx(a.y, b.y) else 90.0, 0)
	var length := a.distance_to(b)
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var box := BoxShape3D.new()
	box.size = Vector3(length, h, 0.15)
	cs.shape = box
	cs.position = Vector3(0, h * 0.5, 0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	var bm := BoxMesh.new()
	bm.size = Vector3(length if not header else length * 0.4, h, 0.15)
	mi.mesh = bm
	mi.position = Vector3(0, h * 0.5, 0)
	body.add_child(mi)
	var sk := MeshInstance3D.new()
	sk.name = "Skirting"
	var sm := BoxMesh.new()
	sm.size = Vector3(length, 0.09, 0.17)
	sk.mesh = sm
	sk.position = Vector3(0, 0.045, 0)
	sk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(sk)
	if header:
		var hd := MeshInstance3D.new()
		hd.name = "Header"
		var hm := BoxMesh.new()
		hm.size = Vector3(1.0, 0.6, 0.15)
		hd.mesh = hm
		hd.position = Vector3(length * 0.3, 2.4, 0)
		body.add_child(hd)
	parent.add_child(body)
	return body


func _child_named(n: Node, nm: String) -> Node:
	for c in n.get_children():
		if String(c.name) == nm:
			return c
	return null


func _gtop(mi: MeshInstance3D) -> float:
	return (mi.global_transform * mi.mesh.get_aabb()).end.y


func _gbot(mi: MeshInstance3D) -> float:
	return (mi.global_transform * mi.mesh.get_aabb()).position.y


func _cam_rig(parent: Node3D, pos: Vector3, look: Vector3) -> Camera3D:
	var cam := Camera3D.new()
	parent.add_child(cam)
	cam.look_at_from_position(pos, look)
	return cam


func _steps(wc, n: int, dt := 0.016) -> void:
	for i in n:
		wc.update(dt)


func _new_cutaway(parent: Node3D, cam: Camera3D, foci: Array):
	var wc = Node3D.new()
	wc.set_script(WallCutaway)
	wc.auto_update = false
	parent.add_child(wc)
	wc.camera_provider = func(): return cam
	wc.focus_provider = func(): return foci
	return wc


# ---------------------------------------------------------------- A. rozhodnutí

func _test_geometry() -> void:
	section("A. Rozhodnutí occludes()")
	var a := Vector2(-3, 0)
	var b := Vector2(3, 0)
	var cam := Vector3(0, 8, 10)
	check(WallCutaway.occludes(a, b, 2.8, cam, Vector3(0, 0, -3), 2.2), "stěna mezi kamerou a postavou → ořez")
	check(not WallCutaway.occludes(a, b, 2.8, cam, Vector3(0, 0, 3), 2.2), "postava na straně kamery → stěna zůstane")
	check(not WallCutaway.occludes(Vector2(10, 0), Vector2(14, 0), 2.8, cam, Vector3(0, 0, -3), 2.2), "stěna 10 m stranou zorné přímky → zůstane")
	check(WallCutaway.occludes(Vector2(1.5, 0), Vector2(5, 0), 2.8, cam, Vector3(0, 0, -3), 2.2), "stěna 1,5 m vedle zorné přímky (pásmo 2,2 m) → ořez")
	check(not WallCutaway.occludes(Vector2(2.5, 0), Vector2(5, 0), 2.8, cam, Vector3(0, 0, -3), 2.2), "2,5 m vedle → při vstupu zůstane")
	check(WallCutaway.occludes(Vector2(2.5, 0), Vector2(5, 0), 2.8, cam, Vector3(0, 0, -3), 2.7), "… ale s výstupní hysterezí (2,7 m) zůstane sražená")
	check(not WallCutaway.occludes(a, b, 2.8, Vector3(0, 60, 0.5), Vector3(0, 0, -3), 2.2), "kamera skoro kolmo nad stěnou – paprsek jde nad ní → zůstane")
	check(not WallCutaway.occludes(Vector2(-3, 9.5), Vector2(3, 9.5), 2.8, Vector3(0, 10, 10), Vector3(0, 0, -10), 2.2), "stěna těsně pod vysokou kamerou nic nezakrývá → zůstane")
	check(WallCutaway.occludes(Vector2(-3, -8), Vector2(3, -8), 2.8, Vector3(0, 10, 10), Vector3(0, 0, -10), 2.2), "stěna těsně před postavou → ořez")
	check(not WallCutaway.occludes(a, a, 2.8, cam, Vector3(0, 0, -3), 2.2), "degenerovaná stěna → nic")
	check(not WallCutaway.occludes(a, b, 2.8, Vector3(0, 8, 70), Vector3(0, 0, -3), 2.2), "ohnisko dál než 60 m → nic")
	check(not WallCutaway.occludes(a, b, 0.5, Vector3(0, 3, 5), Vector3(0, 0, -3), 2.2), "stěna nižší než řez (0,5 m) se nesráží")
	check(WallCutaway.occludes(a, b, 2.8, Vector3(0, 11.08, 14.18), Vector3(0.5, 0, -2.5), 2.2), "herní náklon 38°: postava je vidět přes stěnu, ale podlaha za stěnou ne → ořez")
	check(WallCutaway.occludes(a, b, 2.8, Vector3(0, 1.6, 6), Vector3(0, 0, -3), 2.2), "kamera níž než horní hrana stěny → ořez")
	check(is_equal_approx(WallCutaway.segment_distance(Vector2(0, 2), a, b), 2.0), "vzdálenost bodu od úsečky (kolmo)")
	check(is_equal_approx(WallCutaway.segment_distance(Vector2(5, 0), a, b), 2.0), "vzdálenost bodu od úsečky (za koncem)")
	check(WallCutaway.next_mode("cut") == "down" and WallCutaway.next_mode("down") == "full" and WallCutaway.next_mode("full") == "cut" and WallCutaway.next_mode("??") == "cut", "klávesa C: Ořez → Snížené → Plné → Ořez")
	check(WallCutaway.MODES == gs.WALL_MODES, "režimy WallCutaway = GameSettings.WALL_MODES")
	# Symetrie: nezáleží na orientaci úsečky stěny.
	var sym := true
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 400:
		var pa := Vector2(rng.randf_range(-10, 10), rng.randf_range(-10, 10))
		var pb := Vector2(rng.randf_range(-10, 10), rng.randf_range(-10, 10))
		var c := Vector3(rng.randf_range(-15, 15), rng.randf_range(2, 20), rng.randf_range(-15, 15))
		var f := Vector3(rng.randf_range(-8, 8), 0, rng.randf_range(-8, 8))
		if WallCutaway.occludes(pa, pb, 2.8, c, f, 2.2) != WallCutaway.occludes(pb, pa, 2.8, c, f, 2.2):
			sym = false
	check(sym, "rozhodnutí nezávisí na pořadí konců stěny (400 náhodných případů)")


# ---------------------------------------------------------------- B. syntetické stěny

func _test_synthetic() -> void:
	section("B. Syntetická stěna – snížení, stín, klon, řez")
	var root := Node3D.new()
	add_child(root)
	var cam := _cam_rig(root, Vector3(0, 6, 10), Vector3(0, 0, -2))
	var foci: Array = [Vector3(0, 0, -2)]
	var wc = _new_cutaway(root, cam, foci)
	var wall := _wall_body(root, Vector2(-3, 0), Vector2(3, 0))
	var behind := _wall_body(root, Vector2(-3, -5), Vector2(3, -5))
	var door_wall := _wall_body(root, Vector2(5, -3), Vector2(5, 3), 2.7, true)
	# Okenní sklo a rám jako samostatné uzly patřící ke stěně (extra).
	var glass := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(1.2, 1.2, 0.04)
	glass.mesh = gm
	glass.position = Vector3(1.0, 1.5, 0.0)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glass)
	# Otočený nekrabicový díl (válcový sloupek pod pantem otočeným o 90°).
	var hinge := Node3D.new()
	hinge.rotation_degrees = Vector3(0, 90, 0)
	hinge.position = Vector3(-2.0, 0, 0)
	wall.add_child(hinge)
	var post := MeshInstance3D.new()
	post.name = "Post"
	var cm := CylinderMesh.new()
	cm.height = 2.2
	cm.top_radius = 0.03
	cm.bottom_radius = 0.03
	post.mesh = cm
	post.position = Vector3(0.3, 1.1, 0)
	hinge.add_child(post)
	check(wc.register_wall(wall, Vector2(-3, 0), Vector2(3, 0), 2.7, [glass]), "registrace stěny se sklem")
	check(wc.register_wall(behind, Vector2(-3, -5), Vector2(3, -5), 2.7), "registrace stěny za postavou")
	check(wc.register_wall(door_wall, Vector2(5, -3), Vector2(5, 3), 2.7), "registrace stěny s nadpražím")
	var shape_before: Vector3 = ((_child_named(wall, "Shape") as CollisionShape3D).shape as BoxShape3D).size
	await get_tree().process_frame
	wc.update(0.016)
	var h1: float = wc.current_height(wall)
	check(wc.is_cut(wall), "přední stěna je sražená (cíl)")
	check(h1 < 2.7 and h1 > 0.5, "výška se mění plynule, ne skokem (po 1 snímku %.2f m)" % h1)
	var mono := true
	var prev := h1
	for i in 40:
		wc.update(0.016)
		var hh: float = wc.current_height(wall)
		if hh > prev + 1e-6:
			mono = false
		prev = hh
	check(mono, "animace dolů je monotónní")
	check(is_equal_approx(wc.current_height(wall), WallCutaway.CUT_HEIGHT), "sražená výška = %.2f m" % WallCutaway.CUT_HEIGHT)
	check(not wc.is_cut(behind), "stěna za postavou zůstává plná")
	check(wc.current_height(behind) == 2.7, "… a má plnou výšku")
	var body := _child_named(wall, "Body") as MeshInstance3D
	check(body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "originál stěny dál vrhá stín (jen stín) – světlo v domě se nemění")
	var clone := _child_named(body, "CutawayClone") as MeshInstance3D
	check(clone != null and clone.visible, "viditelný sražený klon stěny")
	if clone != null:
		check(absf(_gtop(clone) - 0.5) < 0.005 and absf(_gbot(clone) - 0.0) < 0.005, "klon sahá přesně 0,0 – 0,5 m (%.3f – %.3f)" % [_gbot(clone), _gtop(clone)])
		check(clone.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "klon stín nepřidává")
		check(clone.material_override == body.material_override and clone.mesh == body.mesh, "klon sdílí mesh i materiál (žádná kopie dat)")
	var cap := _child_named(body, "CutawayCap") as MeshInstance3D
	check(cap != null and cap.visible, "silná stěna má tmavý řez nahoře")
	if cap != null:
		check(absf(_gtop(cap) - 0.5) < 0.004, "horní plocha řezu je v rovině sražené stěny (%.3f m)" % _gtop(cap))
		var cap_col: Color = (cap.material_override as StandardMaterial3D).albedo_color
		check(cap_col.v < 0.25, "řez je tmavý (poché)")
	var sk := _child_named(wall, "Skirting") as MeshInstance3D
	check(sk.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and _child_named(sk, "CutawayClone") == null, "sokl pod řezem zůstal netknutý")
	var gclone := _child_named(glass, "CutawayClone") as MeshInstance3D
	check(gclone == null or not gclone.visible, "sklo okna celé nad řezem (0,9–2,1 m) zmizí se stěnou (extra uzel)")
	check(glass.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "… původní sklo skryté (jen stín)")
	var pclone := _child_named(post, "CutawayClone") as MeshInstance3D
	check(pclone != null and absf(_gtop(pclone) - 0.5) < 0.01 and absf(_gbot(pclone) - _gbot(post)) < 0.01, "otočený válcový díl stlačen od spodku na 0,5 m")
	check(_child_named(post, "CutawayCap") == null, "tenký díl řez nemá")
	var shape_after: Vector3 = ((_child_named(wall, "Shape") as CollisionShape3D).shape as BoxShape3D).size
	check(shape_after == shape_before and not (_child_named(wall, "Shape") as CollisionShape3D).disabled, "kolize stěny beze změny")
	# Stěna s nadpražím (kamera v ose x > 5? ne – door_wall je stranou; režim Snížené ji srazí).
	wc.set_mode("down")
	_steps(wc, 40)
	var hd := _child_named(door_wall, "Header") as MeshInstance3D
	var hd_clone := _child_named(hd, "CutawayClone") as MeshInstance3D
	check(hd.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and (hd_clone == null or not hd_clone.visible), "nadpraží nad řezem zmizí (bez klonu), stín zůstane")
	var states: Array = wc.piece_states(door_wall)
	var hidden := 0
	for s in states:
		if String(s["name"]) == "Header" and String(s["state"]) == "hidden":
			hidden += 1
	check(hidden == 1, "diagnostika: nadpraží ve stavu hidden", str(states))
	check(wc.is_cut(behind) and wc.is_cut(door_wall), "režim Snížené srazí všechny stěny")
	wc.set_mode("full")
	_steps(wc, 60)
	check(not wc.is_cut(wall) and wc.current_height(wall) == 2.7, "režim Plné: přední stěna zpět i přes zákryt")
	check(body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON and not clone.visible and not cap.visible, "plná stěna: originál viditelný, klon a řez skryté")
	check(glass.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "sklo vrátilo původní nastavení stínu (OFF)")
	check(not wc.set_mode("bogus") and wc.mode == "full", "neplatný režim odmítnut")
	wc.set_mode("cut")
	root.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- C. hystereze a doba držení

func _test_hysteresis_and_modes() -> void:
	section("C. Hystereze, doba držení, kamera bez ohniska")
	var root := Node3D.new()
	add_child(root)
	var cam := _cam_rig(root, Vector3(0, 6, 10), Vector3(0, 0, -2))
	var foci: Array = [Vector3(0, 0, -2)]
	var wc = _new_cutaway(root, cam, foci)
	# Stěna začíná 1,0 m vpravo od zorné přímky.
	var wall := _wall_body(root, Vector2(1.0, 0), Vector2(6, 0))
	wc.register_wall(wall, Vector2(1.0, 0), Vector2(6, 0), 2.7)
	await get_tree().process_frame
	_steps(wc, 30)
	check(wc.is_cut(wall), "stěna 1 m od přímky je sražená")
	# Posun ohniska: průsečík ~2,45 m od stěny (mezi vstupem 2,2 a výstupem 2,7).
	foci[0] = Vector3(-1.7, 0, -2)
	_steps(wc, 30)
	check(wc.is_cut(wall), "v pásmu hystereze (≈2,45 m) zůstane sražená – žádné blikání")
	# Daleko: držení 0,35 s.
	foci[0] = Vector3(-8, 0, -2)
	_steps(wc, 10, 0.016)
	check(wc.is_cut(wall), "0,16 s po ztrátě zákrytu ještě drží (HOLD 0,35 s)")
	_steps(wc, 40, 0.016)
	check(not wc.is_cut(wall), "po době držení se vrací")
	_steps(wc, 40, 0.016)
	check(wc.current_height(wall) == 2.7, "… až do plné výšky")
	# Bez ohniska (prázdný seznam) a bez kamery se v režimu Ořez nic nesráží.
	foci.clear()
	_steps(wc, 40)
	check(not wc.is_cut(wall), "bez ohniska nic nesražené")
	foci.append(Vector3(0, 0, -2))
	wc.camera_provider = func(): return null
	_steps(wc, 40)
	check(not wc.is_cut(wall), "bez kamery nic nesražené")
	wc.camera_provider = func(): return cam
	foci[0] = Vector3(NAN, 0, -2)
	_steps(wc, 5)
	check(not wc.is_cut(wall), "nekonečné/NaN ohnisko se ignoruje")
	foci[0] = Vector3(0, 0, -2)
	_steps(wc, 5)
	check(wc.is_cut(wall), "platné ohnisko → opět sražená")
	# Velký nebo neplatný delta čas nerozbije animaci.
	wc.update(INF)
	wc.update(-5.0)
	wc.update(10.0)
	var hh: float = wc.current_height(wall)
	check(is_finite(hh) and hh >= 0.5 - 1e-6 and hh <= 2.7 + 1e-6, "delta INF / záporná / 10 s: výška zůstává v mezích (%.2f)" % hh)
	root.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- D. životní cyklus

func _test_lifecycle() -> void:
	section("D. Registrace, zrušení, zbourání, obnova")
	var root := Node3D.new()
	add_child(root)
	var cam := _cam_rig(root, Vector3(0, 6, 10), Vector3(0, 0, -2))
	var wc = _new_cutaway(root, cam, [Vector3(0, 0, -2)])
	var wall := _wall_body(root, Vector2(-3, 0), Vector2(3, 0))
	check(not wc.register_wall(null, Vector2.ZERO, Vector2.ONE, 2.7), "null odmítnut")
	check(not wc.register_wall(wall, Vector2(NAN, 0), Vector2.ONE, 2.7), "NaN konec odmítnut")
	check(not wc.register_wall(wall, Vector2.ONE, Vector2.ONE, 2.7), "nulová délka odmítnuta")
	check(not wc.register_wall(wall, Vector2.ZERO, Vector2.ONE, 0.0), "nulová výška odmítnuta")
	check(not wc.register_wall(wall, Vector2.ZERO, Vector2.ONE, INF), "nekonečná výška odmítnuta")
	check(wc.register_wall(wall, Vector2(-3, 0), Vector2(3, 0), 2.7), "platná registrace")
	check(wc.register_wall(wall, Vector2(-3, 0), Vector2(3, 0), 2.7) and wc.wall_count() == 1, "opakovaná registrace téhož uzlu nezdvojí záznam")
	await get_tree().process_frame
	_steps(wc, 40)
	var body := _child_named(wall, "Body") as MeshInstance3D
	check(_child_named(body, "CutawayClone") != null, "klon vznikl")
	wc.restore_all()
	await get_tree().process_frame
	check(_child_named(body, "CutawayClone") == null and _child_named(body, "CutawayCap") == null, "restore_all odstraní pomocné uzly")
	check(body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "… a vrátí stín")
	_steps(wc, 40)
	check(wc.is_cut(wall) and _child_named(body, "CutawayClone") != null, "po obnově se znovu sráží")
	var clones_before: int = int(wc.stats["clones"])
	_steps(wc, 40)
	check(int(wc.stats["clones"]) == clones_before, "ustálený stav nevytváří nové uzly")
	wc.unregister_wall(wall)
	await get_tree().process_frame
	check(wc.wall_count() == 0 and _child_named(body, "CutawayClone") == null and body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "odregistrace stěnu vrátí do původní podoby")
	wc.register_wall(wall, Vector2(-3, 0), Vector2(3, 0), 2.7)
	_steps(wc, 10)
	wall.queue_free()
	await get_tree().process_frame
	_steps(wc, 2)
	check(wc.wall_count() == 0, "zbouraná (uvolněná) stěna se ze seznamu vyřadí bez chyby")
	var wall2 := _wall_body(root, Vector2(-3, 0), Vector2(3, 0))
	wc.register_wall(wall2, Vector2(-3, 0), Vector2(3, 0), 2.7)
	_steps(wc, 10)
	wc.queue_free()
	await get_tree().process_frame
	var b2 := _child_named(wall2, "Body") as MeshInstance3D
	check(_child_named(b2, "CutawayClone") == null and b2.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "uvolnění WallCutaway vrátí stěny do plné podoby")
	root.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- E. výkon

func _test_performance() -> void:
	section("E. Výkon – 200 stěn")
	var root := Node3D.new()
	add_child(root)
	var cam := _cam_rig(root, Vector3(0, 12, 20), Vector3(0, 0, 0))
	var wc = _new_cutaway(root, cam, [Vector3(0, 0, 0), Vector3(2, 0, -3)])
	for i in 200:
		var x := float(i % 20) * 2.0 - 20.0
		var z := float(i / 20) * 3.0 - 15.0
		var w := _wall_body(root, Vector2(x, z), Vector2(x + 1.8, z))
		wc.register_wall(w, Vector2(x, z), Vector2(x + 1.8, z), 2.7)
	await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	_steps(wc, 30)
	var anim_us := float(Time.get_ticks_usec() - t0) / 30.0
	var cut: int = wc.cut_walls().size()
	check(cut > 0 and cut < 200, "v řadě stěn se srazí jen ty u zorných přímek (%d z 200)" % cut)
	t0 = Time.get_ticks_usec()
	_steps(wc, 60)
	var steady_us := float(Time.get_ticks_usec() - t0) / 60.0
	print("    animace %.0f µs/snímek, ustálený stav %.0f µs/snímek" % [anim_us, steady_us])
	check(steady_us < 2500.0, "ustálený snímek 200 stěn < 2,5 ms (%.0f µs)" % steady_us)
	check(anim_us < 8000.0, "snímek s animací 200 stěn < 8 ms (%.0f µs)" % anim_us)
	root.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- F. skutečný svět

func _offline_world(wname: String, eight := false) -> Node3D:
	var w := Node3D.new()
	w.set_script(Main)
	w.name = wname
	w.net_config = {"mode": "offline", "audio": false, "camera": true, "visuals": false, "hud": false,
		"autoload": false, "autosave": false, "save_directory": save_dir, "clock": clock}
	if eight:
		w.net_config["eight_member_household"] = true
	add_child(w)
	return w


func _reg_for(world, pred: Callable) -> Array:
	var out: Array = []
	for id in world.wall_cutaway._walls:
		var rec: Dictionary = world.wall_cutaway._walls[id]
		if pred.call(rec):
			out.append(rec)
	return out


func _test_world() -> void:
	section("F. Skutečný svět – dům a stěny postavené hráčem")
	gs.set_value("wall_mode", "cut", false)
	var world := _offline_world("CutWorld")
	await get_tree().process_frame
	var wc = world.wall_cutaway
	check(wc != null, "hlavní scéna má WallCutaway")
	if wc == null:
		world.free()
		return
	check(not wc.auto_update, "headless: sám se neaktualizuje (testy řídí update)")
	check(wc.mode == "cut", "režim z GameSettings")
	check(wc.wall_count() >= 9, "registrovány stěny domu i dveřní moduly (%d)" % wc.wall_count())
	var front: Array = _reg_for(world, func(r): return absf((r["a"] as Vector2).y - 4.6) < 0.01 and absf((r["b"] as Vector2).y - 4.6) < 0.01)
	check(front.size() == 3, "přední stěna: 2 díly + vchodové dveře (%d)" % front.size())
	var full_h := true
	for r in front:
		if float(r["h"]) < 2.75:
			full_h = false
	check(full_h, "přední stěna je v plné výšce ≥ 2,8 m (dřív natvrdo 0,6 m)")
	var right: Array = _reg_for(world, func(r): return absf((r["a"] as Vector2).x - 6.1) < 0.01 and absf((r["b"] as Vector2).x - 6.1) < 0.01)
	check(right.size() == 1 and absf(float(right[0]["h"]) - 2.9) < 0.05, "pravá stěna v plné výšce bez přístavby")
	var back: Array = _reg_for(world, func(r): return absf((r["a"] as Vector2).y + 4.6) < 0.01)
	check(back.size() == 1 and (back[0]["extra"] as Array).size() == 6, "zadní stěna nese 2 okna (sklo + 2 rámy) jako extra díly")
	# Kamera ze zahrady (+z), postava uvnitř u zadní stěny.
	var rig = world.camera_rig
	rig.position = Vector3.ZERO
	rig.yaw = 0.0
	rig.pitch = deg_to_rad(-38.0)
	rig.distance = 18.0
	rig._target_distance = 18.0
	rig._apply()
	var s = world.get_selected_sim()
	s.global_position = Vector3(0.5, s.global_position.y, -2.5)
	var foci: Array = world.cutaway_foci()
	check(foci.size() == 2, "ohniska: vybraná postava + střed kamery")
	var lot = world.lot
	var walls_before: String = var_to_str(lot.walls)
	var rev_before: int = int(lot.revision)
	for i in 50:
		wc.update(0.02)
	var front_cut := 0
	for r in front:
		if wc.is_cut(r["node"]):
			front_cut += 1
	check(front_cut == 3, "pohled zepředu: přední stěna i dveře sražené (%d/3)" % front_cut)
	check(not wc.is_cut(back[0]["node"]), "zadní stěna (za postavou) zůstává")
	var left: Array = _reg_for(world, func(r): return absf((r["a"] as Vector2).x + 6.1) < 0.01 and absf((r["b"] as Vector2).x + 6.1) < 0.01)
	check(left.size() == 1 and not wc.is_cut(left[0]["node"]), "levá stěna (rovnoběžná s pohledem) zůstává")
	check(not wc.is_cut(right[0]["node"]), "pravá stěna zůstává")
	# Dveřní modul: dílů je víc, žádný nesmí trčet nad řez.
	var door_rec: Dictionary = {}
	for r in front:
		if r["node"] is Node3D and String((r["node"] as Node).name) == "FrontDoor":
			door_rec = r
	check(not door_rec.is_empty(), "vchodové dveře jsou registrované jako stěna")
	if not door_rec.is_empty():
		var over := 0
		var dn: Node3D = door_rec["node"]
		for mi in dn.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			if m.has_meta("_cutaway_aux"):
				if m.visible and m.is_visible_in_tree() and _gtop(m) > WallCutaway.CUT_HEIGHT + 0.02:
					over += 1
			elif m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and m.is_visible_in_tree() and _gtop(m) > WallCutaway.CUT_HEIGHT + 0.02:
				over += 1
		check(over == 0, "nic z dveřního modulu nečouhá nad 0,5 m (%d)" % over)
	check(var_to_str(lot.walls) == walls_before and int(lot.revision) == rev_before, "LotGrid se ořezem nezměnil")
	# Hráčem postavená stěna na severním dvoře, kamera ze severu.
	var a: Vector2i = lot.snap_lattice(Vector2(-2.0, -8.0))
	var b: Vector2i = lot.snap_lattice(Vector2(2.0, -8.0))
	var wids_before: Array = lot.walls.keys()
	var rw: Dictionary = world.lot_apply_action("wall", [a.x, a.y, b.x, b.y], "Test")
	check(bool(rw["ok"]), "stěna na dvoře postavena přes autoritu světa", str(rw))
	var wid := -1
	for k in lot.walls.keys():
		if not wids_before.has(k):
			wid = int(k)
	var wn: Node3D = world.wall_node(wid)
	check(wn != null and wc.has_wall(wn), "postavená stěna se sama zaregistrovala")
	rig.yaw = PI
	rig._apply()
	s.global_position = Vector3(0.0, s.global_position.y, -6.0)
	for i in 50:
		wc.update(0.02)
	check(wn != null and wc.is_cut(wn), "pohled ze severu: postavená stěna mezi kamerou a postavou je sražená")
	check(wc.is_cut(back[0]["node"]), "… i zadní stěna domu (mezi kamerou a středem kamery)")
	var front_cut2 := 0
	for r in front:
		if wc.is_cut(r["node"]):
			front_cut2 += 1
	check(front_cut2 == 0, "přední stěna se při pohledu zezadu vrátila")
	if wn != null:
		var shape := wn.find_children("*", "CollisionShape3D", true, false)
		var ok_shape := shape.size() > 0
		for sh in shape:
			if (sh as CollisionShape3D).disabled:
				ok_shape = false
		check(ok_shape, "kolize postavené stěny zůstala aktivní")
	# Osazení dveří: uzel se přestaví → nový uzel se zaregistruje, starý vypadne.
	var kinds: Array = LotGrid.OPENINGS.keys()
	var door_kind := ""
	for k in kinds:
		if LotGrid.is_door(String(k)):
			door_kind = String(k)
	var count_before: int = wc.wall_count()
	var ro: Dictionary = world.lot_apply_action("open", [wid, door_kind, 4], "Test")
	check(bool(ro.get("ok", false)), "do postavené stěny osazeny dveře (%s)" % door_kind, str(ro))
	await get_tree().process_frame
	for i in 50:
		wc.update(0.02)
	var wn2: Node3D = world.wall_node(wid)
	check(wn2 != null and wn2 != wn and wc.has_wall(wn2), "přestavěná stěna (s dveřmi) je registrovaná")
	check(wc.wall_count() == count_before, "starý uzel z registru vypadl (%d)" % wc.wall_count())
	check(wn2 != null and wc.is_cut(wn2), "stěna s dveřmi se sráží také")
	if wn2 != null:
		var over2 := 0
		for mi in wn2.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var visible_now: bool = m.is_visible_in_tree() and (m.has_meta("_cutaway_aux") or m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
			if visible_now and _gtop(m) > WallCutaway.CUT_HEIGHT + 0.02:
				over2 += 1
		check(over2 == 0, "zárubně, křídlo i nadpraží sraženy pod 0,5 m (%d nad)" % over2)
	var ru: Dictionary = world.lot_apply_action("unwall", [wid], "Test")
	if not bool(ru.get("ok", false)):
		# Stěnu s dveřmi nejdřív zbavit otvoru.
		for o in lot.openings_of(wid):
			world.lot_apply_action("unopen", [int(o["oid"])], "Test")
		ru = world.lot_apply_action("unwall", [wid], "Test")
	check(bool(ru.get("ok", false)), "stěna zbourána", str(ru))
	await get_tree().process_frame
	wc.update(0.02)
	check(wc.wall_count() == count_before - 1, "zbouraná stěna z registru vypadla")
	# Postava v práci (skrytá pod světem) není ohniskem.
	s.visible = false
	var foci2: Array = world.cutaway_foci()
	check(foci2.size() == 1, "neviditelná postava (v práci) ohniskem není")
	s.visible = true
	s.global_position = Vector3(0.0, -200.0, 0.0)
	check(world.cutaway_foci().size() == 1, "postava pod světem ohniskem není")
	s.global_position = Vector3(0.0, 0.0, -2.0)
	# Klávesa C cyklí režim přes GameSettings (bez zápisu na disk – persist vypnuto).
	var ev := InputEventKey.new()
	ev.keycode = KEY_C
	ev.pressed = true
	world._unhandled_input(ev)
	check(String(gs.get_value("wall_mode")) == "down" and wc.mode == "down", "C: Ořez → Snížené (GameSettings i WallCutaway)")
	for i in 40:
		wc.update(0.02)
	var all_cut := true
	for id in wc._walls:
		var rec: Dictionary = wc._walls[id]
		if float(rec["h"]) > WallCutaway.CUT_HEIGHT + 0.01 and not wc.is_cut(rec["node"]):
			all_cut = false
	check(all_cut, "Snížené: všechny stěny domu nízko")
	world._unhandled_input(ev)
	check(wc.mode == "full", "C: Snížené → Plné")
	for i in 60:
		wc.update(0.02)
	check(wc.cut_walls().is_empty(), "Plné: nic sražené")
	gs.set_value("wall_mode", "cut", false)
	check(wc.mode == "cut", "změna v GameSettings se projeví hned")
	check(var_to_str(lot.walls).length() > 0 and not var_to_str(world.lot.walls).contains("cutaway"), "do dat parcely se nic z ořezu nezapsalo")
	world.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _test_world_annex() -> void:
	section("G. Svět s přístavbou (8 míst)")
	var world := _offline_world("CutAnnex", true)
	await get_tree().process_frame
	var wc = world.wall_cutaway
	var right: Array = _reg_for(world, func(r): return absf((r["a"] as Vector2).x - 6.1) < 0.01 and absf((r["b"] as Vector2).x - 6.1) < 0.01)
	check(right.size() == 1 and absf(float(right[0]["h"]) - 0.7) < 0.05, "s přístavbou zůstává pravá stěna nízká (průhled do chodby)")
	var doors := 0
	for id in wc._walls:
		var n = wc._walls[id]["node"]
		if is_instance_valid(n) and String((n as Node).name).begins_with("BedroomDoor_"):
			doors += 1
	check(doors == 4, "dveře 4 ložnic registrované (%d)" % doors)
	world.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


# ---------------------------------------------------------------- H. nastavení

func _test_settings() -> void:
	section("H. GameSettings a menu Nastavení")
	check(gs.DEFAULTS.get("wall_mode") == "cut", "výchozí režim je Ořez u postavy")
	check(not gs.set_value("wall_mode", "xray", false), "neznámý režim odmítnut")
	check(not gs.set_value("wall_mode", 2, false), "číslo místo textu odmítnuto")
	check(gs.set_value("wall_mode", "full", false) and gs.get_value("wall_mode") == "full", "platný režim přijat")
	var menu := CanvasLayer.new()
	menu.set_script(SettingsMenu)
	add_child(menu)
	await get_tree().process_frame
	var opt := menu.find_child("WallMode", true, false) as OptionButton
	check(opt != null and opt.item_count == 3, "v Nastavení je volba Stěny domu (3 možnosti)")
	if opt != null:
		menu._sync_from_settings()
		check(opt.selected == 2, "menu ukazuje aktuální režim (Plné)")
		opt.select(1)
		opt.item_selected.emit(1)
		check(gs.get_value("wall_mode") == "down", "výběr v menu nastaví Snížené")
		opt.item_selected.emit(0)
		check(gs.get_value("wall_mode") == "cut", "výběr v menu nastaví Ořez")
	menu.queue_free()
	await get_tree().process_frame
