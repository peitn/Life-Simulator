extends "res://tests/test_base.gd"
## B5 svítidla z Blenderu (18. 12. 2026): GLB modely čtyř lamp katalogu (tools/blender/lamps_b5.py) – soubory
## a manifest (MD5, velikost), import přes AssetLibrary (uzly <model>, <model>_glow, LightSocket), rozměry podle
## katalogu, půdorys, rozpočet trojúhelníků, winding, materiály; LotFurnisher je použije místo primitiv (světlo
## v patici, vlastní emisní materiály každé lampy, glow bez stínu), světlo se chová jako dřív (barva, dosah, síla,
## stíny), DayNight tlumí žárovku i stínidlo, fallback na procedurální lampu bez modelu (vypnutá knihovna,
## nenačtený GLB) a výkon stavby.

const Catalog := preload("res://scripts/world/buy_catalog.gd")
const LotFurnisher := preload("res://scripts/world/lot_furnisher.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const RoomLighting := preload("res://scripts/world/room_lighting.gd")
const AssetLibrary := preload("res://scripts/assets/asset_library.gd")
const DayNight := preload("res://scripts/world/day_night.gd")

const LAMPS := ["lamp_bare_bulb", "lamp_table", "lamp_floor", "lamp_led_cool"]
## Rozpočet svítidla (LOD0): drobná dekorace, ne nábytek (ten má 8 000).
const TRI_BUDGET := 3000
const KNOWN_PREFIXES := ["metal", "plastic", "glass", "fabric", "enamel", "stone", "acrylic", "wood"]


## Minimální parcela pro LotFurnisher.build_item: jedna položka v počátku.
class FakeLot:
	var items := {}

	func center_of(_id: String, _cx: int, _cz: int, _rot: int) -> Vector2:
		return Vector2.ZERO


var manifest := {}


func _ready() -> void:
	watchdog_seconds = 90.0
	_run.call_deferred()


func _run() -> void:
	AssetLibrary.enabled = true
	AssetLibrary.clear_cache()
	_test_files()
	_test_import()
	_test_furnisher()
	_test_fallback()
	await _test_day_night()
	_test_perf()
	AssetLibrary.clear_cache()
	finish("test_light_fixture_assets")


func _lot_with(id: String) -> FakeLot:
	var lot := FakeLot.new()
	lot.items[1] = {"id": id, "cx": 0, "cz": 0, "rot": 0}
	return lot


func _md5(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


# ---------------------------------------------------------------- soubory a manifest

func _test_files() -> void:
	section("Soubory GLB, manifest a katalog")
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://assets/models/manifest.json"))
	check(m is Dictionary, "manifest.json je platný JSON")
	manifest = m if m is Dictionary else {}
	for n in LAMPS:
		var path := AssetLibrary.model_path(n)
		var ok := FileAccess.file_exists(path)
		check(ok, "%s.glb existuje" % n)
		var e: Dictionary = manifest.get(n, {})
		check(not e.is_empty() and String(e.get("source", "")) == "tools/blender/lamps_b5.py", "%s: záznam v manifestu (zdroj lamps_b5.py)" % n)
		if ok and not e.is_empty():
			var bytes := FileAccess.get_file_as_bytes(path)
			check(bytes.size() == int(e.get("glb_bytes", -1)) and _md5(bytes) == String(e.get("md5", "")),
				"%s: velikost a MD5 odpovídají manifestu" % n, "%d B %s" % [bytes.size(), _md5(bytes)])
		var it := Catalog.get_item(n)
		check(String(it.get("model", "")) == n and String(it.get("style", "")) == "lamp" and bool(it.get("light", false)),
			"%s: katalog odkazuje na model a zůstává svítidlem (styl lamp pro náhradu)" % n)


# ---------------------------------------------------------------- import

func _tris(mi: MeshInstance3D) -> int:
	var t := 0
	for s in mi.mesh.get_surface_count():
		var a: Array = mi.mesh.surface_get_arrays(s)
		t += (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return t


func _winding_ok(root: Node3D) -> float:
	var good := 0
	var total := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for i in range(0, ix.size(), 3):
				var fn := (v[ix[i + 1]] - v[ix[i]]).cross(v[ix[i + 2]] - v[ix[i]])
				if fn.length_squared() < 1e-14:
					continue
				total += 1
				if fn.dot(nn[ix[i]] + nn[ix[i + 1]] + nn[ix[i + 2]]) < 0.0:
					good += 1
	return float(good) / maxf(1.0, float(total))


func _test_import() -> void:
	section("Import GLB: uzly, rozměry, trojúhelníky, winding, materiály")
	for n in LAMPS:
		var root := AssetLibrary.instantiate(n)
		check(root != null, "%s se načte přes AssetLibrary" % n)
		if root == null:
			continue
		var solid := root.find_child(n, true, false) as MeshInstance3D
		var glow := root.find_child(n + "_glow", true, false) as MeshInstance3D
		var sock := root.find_child("LightSocket", true, false) as Node3D
		check(solid != null and glow != null and sock != null, "%s: uzly %s, %s_glow a LightSocket" % [n, n, n])
		if solid == null or glow == null or sock == null:
			root.free()
			continue
		var it := Catalog.get_item(n)
		var h := float(it["h"])
		var aabb := solid.get_aabb().merge(glow.get_aabb())
		check(absf(aabb.end.y - h) <= 0.002, "%s: výška %.3f m = katalog %.2f m" % [n, aabb.end.y, h])
		check(absf(aabb.position.y) <= 0.001, "%s stojí na podlaze (min y %.4f)" % [n, aabb.position.y])
		var half_w := float(it["w"]) * 0.5
		var half_d := float(it["d"]) * 0.5
		check(aabb.position.x >= -half_w and aabb.end.x <= half_w and aabb.position.z >= -half_d and aabb.end.z <= half_d,
			"%s: celý model v půdorysu %.1f × %.1f m (i kabel)" % [n, it["w"], it["d"]], str(aabb))
		var tris := _tris(solid) + _tris(glow)
		var e: Dictionary = manifest.get(n, {})
		check(tris <= TRI_BUDGET and tris == int(e.get("tris", -1)), "%s: %d trojúhelníků (rozpočet %d, = manifest)" % [n, tris, TRI_BUDGET])
		check(_winding_ok(root) > 0.97, "%s: winding Godotu (CW = líc) u %.1f %% trojúhelníků" % [n, _winding_ok(root) * 100.0])
		var sp := sock.position
		var meta_sock: Array = (e.get("meta", {}) as Dictionary).get("light_socket", [])
		check(meta_sock.size() == 3 and sp.distance_to(Vector3(meta_sock[0], meta_sock[1], meta_sock[2])) < 1e-3,
			"%s: patice světla %s = manifest" % [n, str(sp)])
		check(absf(sp.x) < 1e-4 and absf(sp.z) < 1e-4 and sp.y > h * 0.6 and sp.y < h + 0.05, "%s: patice nahoře v ose lampy" % n)
		var glow_box := glow.get_aabb().grow(0.06)
		check(glow_box.has_point(sp), "%s: patice je u svítící části (žárovka / stínidlo / difuzor)" % n)
		var names: Array = []
		var bad: Array = []
		for mi in [solid, glow]:
			for s in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(s) as StandardMaterial3D
				var nm := mat.resource_name if mat != null else "<none>"
				names.append(nm)
				if mat == null or not KNOWN_PREFIXES.has(AssetLibrary.material_kind(nm)) or not mat.has_meta("lsx_enhanced"):
					bad.append(nm)
		check(bad.is_empty(), "%s: %d PBR materiálů s prefixem a detailem AssetLibrary" % [n, names.size()], str(bad))
		var glow_kinds: Array = []
		for s in glow.mesh.get_surface_count():
			glow_kinds.append(AssetLibrary.material_kind(glow.mesh.surface_get_material(s).resource_name))
		var kind := String(it.get("lamp", ""))
		var expect_ok := (kind == "bare" and glow_kinds == ["glass"]) or (kind == "cool" and glow_kinds == ["acrylic"]) \
			or (kind == "shade" and glow_kinds.has("fabric") and glow_kinds.has("glass"))
		check(expect_ok, "%s: svítí správná část (%s → %s)" % [n, kind, str(glow_kinds)])
		root.free()


# ---------------------------------------------------------------- LotFurnisher

func _light_of(node: Node3D) -> OmniLight3D:
	return node.get_meta("lot_light") if node.has_meta("lot_light") else null


func _test_furnisher() -> void:
	section("LotFurnisher: model místo primitiv, světlo v patici, chování světla beze změny")
	for n in LAMPS:
		var lot := _lot_with(n)
		var with_m := LotFurnisher.build_item(lot, 1, true)
		var proc := LotFurnisher.build_item(lot, 1, false)
		var model := with_m.get_node_or_null("Model") as Node3D
		check(model != null, "%s: uzel položky nese model z Blenderu" % n)
		var direct_meshes := 0
		for c in with_m.get_children():
			if c is MeshInstance3D:
				direct_meshes += 1
		check(direct_meshes == 0, "%s: s modelem se nestaví procedurální primitiva" % n)
		var l := _light_of(with_m)
		var lp := _light_of(proc)
		check(l != null and lp != null, "%s: OmniLight3D v obou variantách" % n)
		if model == null or l == null or lp == null:
			with_m.free()
			proc.free()
			continue
		var sock := model.find_child("LightSocket", true, false) as Node3D
		check(sock != null and l.position.distance_to(sock.position) < 1e-5, "%s: světlo sedí v LightSocket %s" % [n, str(l.position)])
		check(l.light_color.is_equal_approx(lp.light_color) and is_equal_approx(l.omni_range, lp.omni_range)
			and is_equal_approx(float(l.get_meta("energy_mul")), float(lp.get_meta("energy_mul"))) and l.shadow_enabled == lp.shadow_enabled
			and bool(l.get_meta("lamp_on")) == bool(lp.get_meta("lamp_on")),
			"%s: barva, dosah, síla, stíny a lamp_on stejné jako u procedurální lampy" % n)
		if String(Catalog.get_item(n).get("lamp", "")) == "cool":
			# Uplighter: procedurální světlo bylo 15 cm POD hlavou (hlava by ho se stíny zakryla); model ho dává
			# těsně nad opálový difuzor, odkud LED skutečně svítí – na strop a do místnosti.
			var g := model.find_child(n + "_glow", true, false) as MeshInstance3D
			check(g != null and l.position.y > g.get_aabb().end.y and l.position.y - g.get_aabb().end.y < 0.05,
				"%s: světlo těsně nad difuzorem (%.3f m), ne pod hlavou" % [n, l.position.y])
		else:
			check(absf(l.position.y - lp.position.y) < 0.12, "%s: výška světla se posunula jen o %.3f m" % [n, l.position.y - lp.position.y])
		var shades = l.get_meta("shade") if l.has_meta("shade") else null
		var glow := model.find_child(n + "_glow", true, false) as MeshInstance3D
		check(shades is Array and glow != null and (shades as Array).size() == glow.mesh.get_surface_count(),
			"%s: světlo řídí všechny emisní povrchy (%d)" % [n, (shades as Array).size() if shades is Array else -1])
		if shades is Array and glow != null:
			var ok := true
			for s in glow.mesh.get_surface_count():
				var om := glow.get_surface_override_material(s) as StandardMaterial3D
				ok = ok and om != null and (shades as Array).has(om) and om.emission_enabled and om.has_meta("glow_base") \
					and om != glow.mesh.surface_get_material(s)
			check(ok, "%s: emisní materiály jsou kopie (sdílený materiál GLB zůstane bez emise)" % n)
			check(glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s: svítící část nevrhá stín" % n)
			var base_glass := -1.0
			for sm in shades:
				if AssetLibrary.material_kind((sm as StandardMaterial3D).resource_name) == "glass":
					base_glass = float(sm.get_meta("glow_base"))
			if String(Catalog.get_item(n).get("lamp", "")) == "bare":
				check(absf(base_glass - 1.6) < 1e-6, "holá žárovka: čiré sklo svítí naplno jako dřív (glow 1,6)")
		# Dvě lampy stejného typu nesdílí emisní materiál (DayNight tlumí každou zvlášť).
		var second := LotFurnisher.build_item(lot, 1, true)
		var s1 = l.get_meta("shade")
		var s2 = _light_of(second).get_meta("shade")
		check(s1 is Array and s2 is Array and (s1 as Array)[0] != (s2 as Array)[0], "%s: každá instance má vlastní emisní materiál" % n)
		second.free()
		with_m.free()
		proc.free()


# ---------------------------------------------------------------- fallback

func _test_fallback() -> void:
	section("Fallback: bez modelu procedurální lampa")
	var lot := _lot_with("lamp_table")
	AssetLibrary.enabled = false
	var off := LotFurnisher.build_item(lot, 1, true)
	AssetLibrary.enabled = true
	check(off.get_node_or_null("Model") == null and off.get_child_count() > 2, "vypnutá knihovna (dedikovaný server): primitiva")
	var lo := _light_of(off)
	check(lo != null and absf(lo.position.y - (0.55 - 0.15)) < 1e-6 and lo.get_meta("shade") is StandardMaterial3D,
		"vypnutá knihovna: světlo ve staré výšce, stínidlo = jeden materiál")
	off.free()
	# Nenačtený / chybějící GLB: AssetLibrary si pamatuje null → instantiate vrátí null.
	AssetLibrary.clear_cache()
	AssetLibrary._cache["lamp_table"] = null
	var miss := LotFurnisher.build_item(lot, 1, true)
	check(miss.get_node_or_null("Model") == null and _light_of(miss) != null and not miss.has_meta("lot_light_socket"),
		"chybějící GLB: procedurální lampa se světlem, žádná patice")
	miss.free()
	AssetLibrary.clear_cache()
	check(AssetLibrary.instantiate("lamp_does_not_exist") == null, "neznámý model → null (bez pádu)")
	AssetLibrary.clear_cache()
	# GLB bez konvence (bez _glow a patice) – lampa svítí ze staré výšky, nespadne.
	var bare_model := Node3D.new()
	var host := Node3D.new()
	host.add_child(bare_model)
	LotFurnisher._setup_lamp_model(host, bare_model, Catalog.get_item("lamp_floor"))
	check(not host.has_meta("lot_shade") and not host.has_meta("lot_light_socket"), "model bez glow/patice: žádné meta, žádný pád")
	host.free()


# ---------------------------------------------------------------- DayNight

func _test_day_night() -> void:
	section("DayNight: žárovka i stínidlo modelu svítí se světlem")
	var dn := Node3D.new()
	dn.set_script(DayNight)
	add_child(dn)
	await get_tree().process_frame
	var node := LotFurnisher.build_item(_lot_with("lamp_floor"), 1, true)
	add_child(node)
	var l := _light_of(node)
	dn.add_interior_light(l)
	var mats: Array = l.get_meta("shade")
	dn._lamp_level = 1.0
	dn.apply_lamps()
	var all_on := true
	for m in mats:
		all_on = all_on and absf((m as StandardMaterial3D).emission_energy_multiplier - float(m.get_meta("glow_base"))) < 1e-6
	check(l.visible and mats.size() == 2 and all_on, "rozsvíceno: žárovka i stínidlo na plné emisi")
	l.set_meta("lamp_on", false)
	dn.apply_lamps()
	var all_dim := true
	for m in mats:
		all_dim = all_dim and (m as StandardMaterial3D).emission_energy_multiplier <= float(m.get_meta("glow_base")) * 0.12 + 1e-6
	check(not l.visible and all_dim, "prázdná místnost (lamp_on = false): zhasnuto, emise jen doutná")
	l.set_meta("lamp_on", true)
	dn.power_off = true
	dn.apply_lamps()
	check(not l.visible and l.light_energy == 0.0, "bez proudu tma i s modelem")
	dn.power_off = false
	node.queue_free()
	dn.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- výkon

func _test_perf() -> void:
	section("Výkon")
	AssetLibrary.clear_cache()
	for n in LAMPS:
		AssetLibrary.instantiate(n).free()
	var loads := AssetLibrary.load_count
	var t0 := Time.get_ticks_usec()
	var nodes: Array = []
	for i in 40:
		nodes.append(LotFurnisher.build_item(_lot_with(LAMPS[i % 4]), 1, true))
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	for nd in nodes:
		nd.free()
	check(AssetLibrary.load_count == loads, "další lampy se berou z cache (GLB se nečte znovu)")
	check(ms < 400.0, "40 lamp z modelu postaveno za %.1f ms" % ms)
