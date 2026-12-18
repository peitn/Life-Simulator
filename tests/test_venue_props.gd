extends "res://tests/test_base.gd"
## (e) Rekvizity podniků z Blenderu (18. 12. 2026, tools/blender/venue_props.py): čekárenská lavice a recepce
## polikliniky Na Vinici, výčep, stůl, židle a půllitr hospody U Viaduktu. Zatím nejsou ve hře umístěné (obě místa
## jsou mimo parcelu); test hlídá, že GLB jsou v pořádku pro pozdější interiér: soubor = manifest (MD5, velikost),
## import přes AssetLibrary, rozměry v metrech, stojí na podlaze, rozpočet trojúhelníků, winding, PBR materiály
## s prefixem, průhledné sklo půllitru zvlášť, orientace (strana zákazníka = +Z) a že je zatím nic v katalogu
## nepoužívá.

const AssetLibrary := preload("res://scripts/assets/asset_library.gd")
const Catalog := preload("res://scripts/world/buy_catalog.gd")

## jméno -> [šířka x, hloubka z, výška y] v metrech (tolerance 1 cm), venue.
const PROPS := {
	"clinic_waiting_bench": [1.70, 0.56, 0.82, "clinic"],
	"clinic_reception_desk": [2.0, 0.8, 1.21, "clinic"],
	"pub_bar_counter": [2.4, 0.677, 1.56, "pub"],
	"pub_table": [0.8, 0.8, 0.76, "pub"],
	"pub_chair": [0.43, 0.49, 0.88, "pub"],
	"pub_beer_mug": [0.127, 0.085, 0.16, "pub"],
}
const TRI_BUDGET := 3000
const KNOWN_PREFIXES := ["metal", "plastic", "glass", "fabric", "enamel", "stone", "acrylic", "wood", "liquid", "foam"]

var manifest := {}


func _ready() -> void:
	watchdog_seconds = 60.0
	_run.call_deferred()


func _run() -> void:
	AssetLibrary.enabled = true
	AssetLibrary.clear_cache()
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://assets/models/manifest.json"))
	manifest = m if m is Dictionary else {}
	_test_files()
	_test_geometry()
	_test_orientation()
	_test_not_in_catalog()
	AssetLibrary.clear_cache()
	finish("test_venue_props")


func _md5(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _test_files() -> void:
	section("Soubory a manifest")
	for n in PROPS:
		var path := AssetLibrary.model_path(n)
		var e: Dictionary = manifest.get(n, {})
		check(FileAccess.file_exists(path) and String(e.get("source", "")) == "tools/blender/venue_props.py",
			"%s.glb existuje a manifest uvádí zdroj venue_props.py" % n)
		if FileAccess.file_exists(path):
			var b := FileAccess.get_file_as_bytes(path)
			check(b.size() == int(e.get("glb_bytes", -1)) and _md5(b) == String(e.get("md5", "")), "%s: velikost a MD5 = manifest" % n)
		var meta: Dictionary = e.get("meta", {})
		check(String(meta.get("venue", "")) == String(PROPS[n][3]) and meta.get("placed_in_game", true) == false,
			"%s: manifest – místo %s, zatím neumístěno" % [n, PROPS[n][3]])


func _meshes(root: Node) -> Array:
	return root.find_children("*", "MeshInstance3D", true, false)


func _aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in _meshes(root):
		var b: AABB = (mi as MeshInstance3D).transform * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _tris(root: Node) -> int:
	var t := 0
	for mi in _meshes(root):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			t += ((mi as MeshInstance3D).mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return t


func _winding_ok(root: Node3D) -> float:
	var good := 0
	var total := 0
	for mi in _meshes(root):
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


func _test_geometry() -> void:
	section("Import, rozměry, trojúhelníky, winding, materiály")
	for n in PROPS:
		var root := AssetLibrary.instantiate(n)
		check(root != null, "%s se načte přes AssetLibrary" % n)
		if root == null:
			continue
		var box := _aabb(root)
		var want: Array = PROPS[n]
		check(absf(box.size.x - float(want[0])) <= 0.01 and absf(box.size.z - float(want[1])) <= 0.01
			and absf(box.size.y - float(want[2])) <= 0.01,
			"%s: %.2f × %.2f × %.2f m (š × h × v)" % [n, box.size.x, box.size.z, box.size.y])
		check(absf(box.position.y) <= 0.002, "%s stojí na podlaze (min y %.4f)" % [n, box.position.y])
		check(absf(box.position.x + box.end.x) <= 0.05 or n == "pub_beer_mug", "%s: počátek uprostřed půdorysu" % n)
		var tris := _tris(root)
		check(tris <= TRI_BUDGET and tris == int((manifest.get(n, {}) as Dictionary).get("tris", -1)),
			"%s: %d trojúhelníků (rozpočet %d, = manifest)" % [n, tris, TRI_BUDGET])
		check(_winding_ok(root) > 0.97, "%s: winding Godotu u %.1f %% trojúhelníků" % [n, _winding_ok(root) * 100.0])
		var bad: Array = []
		for mi in _meshes(root):
			for s in (mi as MeshInstance3D).mesh.get_surface_count():
				var mat := (mi as MeshInstance3D).mesh.surface_get_material(s) as StandardMaterial3D
				if mat == null or not KNOWN_PREFIXES.has(AssetLibrary.material_kind(mat.resource_name)):
					bad.append(mat.resource_name if mat != null else "<none>")
		check(bad.is_empty(), "%s: PBR materiály s prefixem AssetLibrary" % n, str(bad))
		root.free()
	var mug := AssetLibrary.instantiate("pub_beer_mug")
	if mug != null:
		var glass := mug.find_child("pub_beer_mug_glass", true, false) as MeshInstance3D
		var gm: StandardMaterial3D = null
		if glass != null:
			gm = glass.mesh.surface_get_material(0) as StandardMaterial3D
		check(gm != null and gm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and gm.albedo_color.a < 0.5,
			"půllitr: sklo je samostatná průhledná síť (jako okna)")
		mug.free()


## Průměrná poloha vrcholů povrchů s materiálem daného jména (v souřadnicích modelu).
func _centroid(root: Node3D, mat_name: String, min_y := -1.0) -> Vector3:
	var sum := Vector3.ZERO
	var cnt := 0
	for mi in _meshes(root):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var mat := (mi as MeshInstance3D).mesh.surface_get_material(s)
			if mat == null or mat.resource_name != mat_name:
				continue
			for v in ((mi as MeshInstance3D).mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				if v.y >= min_y:
					sum += v
					cnt += 1
	return sum / float(maxi(cnt, 1)) if cnt > 0 else Vector3(INF, INF, INF)


func _test_orientation() -> void:
	section("Orientace: strana zákazníka / sedícího = +Z")
	var bar := AssetLibrary.instantiate("pub_bar_counter")
	var desk := AssetLibrary.instantiate("clinic_reception_desk")
	var chair := AssetLibrary.instantiate("pub_chair")
	var bench := AssetLibrary.instantiate("clinic_waiting_bench")
	if bar == null or desk == null or chair == null or bench == null:
		check(false, "rekvizity pro test orientace se načetly")
		return
	check(_centroid(bar, "metal_brass_aged").z > 0.2, "výčep: mosazná opěrka nohou vepředu (+Z), u hostů")
	check(_centroid(bar, "plastic_matte_black").z < 0.0 and _centroid(bar, "plastic_matte_black").y > 1.4,
		"výčep: pípy (černé rukojeti) na straně výčepního (−Z) nad pultem")
	check(_centroid(desk, "glass_screen_off").z < 0.0, "recepce: monitor míří k personálu (−Z)")
	check(_centroid(desk, "wood_birch_veneer").z > 0.3, "recepce: dýhovaná čelní stěna k pacientům (+Z)")
	check(_centroid(chair, "wood_beech_chair", 0.6).z < -0.15, "židle: opěradlo vzadu (−Z)")
	check(_centroid(bench, "plastic_seat_teal", 0.55).z < -0.15, "lavice: opěradla vzadu (−Z)")
	for n in [bar, desk, chair, bench]:
		n.free()


func _test_not_in_catalog() -> void:
	section("Zatím mimo hru")
	var used: Array = []
	for id in Catalog.ITEMS:
		var model := String((Catalog.ITEMS[id] as Dictionary).get("model", ""))
		if PROPS.has(model):
			used.append(id)
	check(used.is_empty(), "katalog parcely rekvizity podniků nepoužívá (interiér podniků je otevřený krok)", str(used))
