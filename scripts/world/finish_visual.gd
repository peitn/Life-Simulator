extends Node3D
## FinishVisual – vizuál podlah a povrchů stěn (B5d, 9. 12. 2026). ČISTĚ PREZENTACE.
##
## Z LotGrid.finishes (přes RoomAtmosphere.finish_map) staví:
##   * podlahy: plochy z buněk regionu (řádkové pruhy sloučené do obdélníků) těsně nad původní podlahou;
##   * stěny: obklad vnitřních stran postavených zdí (po buňkách podle regionu na té straně; dveře jen nadpraží,
##     okna parapet a nadpraží) a vnitřních stran pevných zdí domu a koupelny (geometrie z WorldBuilderu).
##     Přístavba osmičlenné domácnosti zatím obklad stěn nedostává (nízké příčky) – jen podlahu.
## Obklady stěn se registrují do WallCutaway jako samostatné „stěny“ na své úsečce, takže se sráží spolu se
## zdí. Materiály: barva + drsnost; ve vizuálním běhu (textures = true) i procedurální textura a normálová mapa
## (prkna, dlažba, koberec, tapeta…) generovaná deterministicky v Godotu. Vlhko ztmaví, plíseň přidá skvrny.
## Nic se neposílá ani neukládá; stejná data = stejný vizuál na serveru i klientech.

const RA := preload("res://scripts/world/room_atmosphere.gd")
const SurfaceFinish := preload("res://scripts/world/surface_finish.gd")
const LotGridS := preload("res://scripts/world/lot_grid.gd")

## Výška plochy podlahy podle druhu regionu (nad horní hranou původní podlahy, pod koberci z katalogu).
const FLOOR_Y := {"house": 0.104, "bathroom": 0.106, "annex": 0.084, "built": 0.006}
const WALL_Y0 := 0.1
const WALL_OFFSET := 0.004
const TEX_SIZE := 128

## Vnitřní strany pevných zdí: [klíč regionu, bod a (x, z), bod b, normála dovnitř, výška y0, y1, díry [[s0, s1, y0, y1]]]
## s = vzdálenost od a podél zdi. Odpovídá WorldBuilder._build_house (zdi 0,2 m, příčky koupelny 0,15 m).
const HOUSE_FACES := [
	["house", Vector2(-6.0, -4.5), Vector2(6.0, -4.5), Vector2(0, 1), 0.1, 2.9, [[3.9, 5.7, 1.0, 2.2], [9.1, 10.9, 1.0, 2.2]]],
	["house", Vector2(-6.0, -4.5), Vector2(-6.0, 1.425), Vector2(1, 0), 0.1, 2.9, []],
	["house", Vector2(-3.425, 4.5), Vector2(-1.0, 4.5), Vector2(0, -1), 0.1, 2.9, []],
	["house", Vector2(1.0, 4.5), Vector2(6.0, 4.5), Vector2(0, -1), 0.1, 2.9, []],
	["house", Vector2(-6.0, 1.425), Vector2(-3.575, 1.425), Vector2(0, -1), 0.1, 2.7, []],
	["house", Vector2(-3.425, 3.0), Vector2(-3.425, 4.5), Vector2(1, 0), 0.1, 2.7, []],
	["bathroom", Vector2(-6.0, 1.575), Vector2(-6.0, 4.5), Vector2(1, 0), 0.1, 2.9, []],
	["bathroom", Vector2(-6.0, 4.5), Vector2(-3.575, 4.5), Vector2(0, -1), 0.1, 2.9, []],
	["bathroom", Vector2(-6.0, 1.575), Vector2(-3.575, 1.575), Vector2(0, 1), 0.1, 2.7, []],
	["bathroom", Vector2(-3.575, 3.0), Vector2(-3.575, 4.5), Vector2(-1, 0), 0.1, 2.7, []],
]
## Pravá stěna domu jen bez přístavby (s přístavbou je nízká – průhled do chodby).
const HOUSE_RIGHT := ["house", Vector2(6.0, -4.5), Vector2(6.0, 4.5), Vector2(-1, 0), 0.1, 2.9, []]

var lot = null
var annex := false
var cutaway: Node3D = null
var textures := false
var _sig := ""
var _overlays: Array = []
## Statistiky pro testy: {floors, floor_quads, wall_quads, builds, last_usec}.
var stats := {"floors": 0, "floor_quads": 0, "wall_quads": 0, "builds": 0, "last_usec": 0}
static var _tex_cache := {}
static var _mat_cache := {}


## Přestaví vizuál, když se změnily povrchy, stavba nebo pásma vlhkosti. Vrací true, když se stavělo.
func sync() -> bool:
	if lot == null or not is_instance_valid(lot):
		return false
	var sig := _signature()
	if sig == _sig:
		return false
	_sig = sig
	var t0 := Time.get_ticks_usec()
	_clear()
	if (lot.finishes as Dictionary).is_empty():
		stats = {"floors": 0, "floor_quads": 0, "wall_quads": 0, "builds": int(stats["builds"]) + 1, "last_usec": 0}
		return true
	var fm: Dictionary = RA.finish_map(lot, annex)
	var cells := _region_cells(fm)
	var nf := 0
	var nq := 0
	for key in _sorted(fm.keys()):
		var rec: Dictionary = fm[key]
		if not rec.has("floor") or not cells.has(key):
			continue
		var f: Dictionary = rec["floor"]
		var q := _build_floor(String(key), cells[key], String(f["id"]), SurfaceFinish.damp_band(float(f["damp"])))
		if q > 0:
			nf += 1
			nq += q
	var nw := _build_built_walls(fm)
	nw += _build_house_walls(fm)
	stats = {"floors": nf, "floor_quads": nq, "wall_quads": nw, "builds": int(stats["builds"]) + 1,
		"last_usec": Time.get_ticks_usec() - t0}
	return true


func _signature() -> String:
	var parts := PackedStringArray([str(annex), lot._rooms_signature()])
	for fid in lot.sorted_fids():
		var f: Dictionary = lot.finishes[fid]
		parts.append("%d:%s:%d:%d:%d" % [int(fid), String(f["id"]), int(f["cx"]), int(f["cz"]), SurfaceFinish.damp_band(float(f["damp"]))])
	return "|".join(parts)


static func _sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b


func _clear() -> void:
	for n in _overlays:
		if is_instance_valid(n):
			if cutaway != null and is_instance_valid(cutaway) and cutaway.has_method("unregister_wall"):
				cutaway.unregister_wall(n)
	_overlays.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()


## Buňky regionů s podlahou: {key: Array indexů}. Statické buňky (zdi, linka) se vynechají.
func _region_cells(fm: Dictionary) -> Dictionary:
	var want := {}
	for k in fm:
		if (fm[k] as Dictionary).has("floor"):
			want[k] = true
	var out := {}
	if want.is_empty():
		return out
	var lay: Dictionary = lot.rooms_layout()
	var of: PackedInt32Array = lay["of"]
	var rooms: Dictionary = lay["rooms"]
	var gw := int(lot.gw)
	var gh := int(lot.gh)
	var fixed_wanted := false
	for k in want:
		if not String(k).begins_with("room:"):
			fixed_wanted = true
	for i in gw * gh:
		if lot._static.size() == gw * gh and lot._static[i] == 1 and lot._keepout[i] == 0:
			continue
		var key := ""
		var rid := of[i] if i < of.size() else 0
		if rid > 0:
			key = "room:%d" % int((rooms.get(rid, {}) as Dictionary).get("min", -1))
		elif fixed_wanted:
			var c: Vector2 = lot.cell_center(i % gw, i / gw)
			key = String(RA.region_base(Vector3(c.x, 0.0, c.y), annex, lot, false)["key"])
		if key == "" or not want.has(key):
			continue
		if not out.has(key):
			out[key] = []
		# Pole (ne PackedInt32Array): packed pole ve slovníku se kopíruje hodnotou a append by se ztratil.
		(out[key] as Array).append(i)
	return out


func _floor_y(key: String) -> float:
	if key.begins_with("room:"):
		return float(FLOOR_Y["built"])
	if key == "bathroom":
		return float(FLOOR_Y["bathroom"])
	if key == "house":
		return float(FLOOR_Y["house"])
	return float(FLOOR_Y["annex"])


## Podlaha z buněk: v každém řádku souvislé běhy → obdélník. Vrací počet obdélníků.
func _build_floor(key: String, idx: Array, id: String, band: int) -> int:
	var gw := int(lot.gw)
	var rows := {}
	for i in idx:
		var z: int = int(i) / gw
		if not rows.has(z):
			rows[z] = []
		(rows[z] as Array).append(int(i) % gw)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := _floor_y(key)
	var cell := LotGridS.CELL
	var o: Vector2 = lot.origin
	var quads := 0
	for z in _sorted(rows.keys()):
		var xs: Array = rows[z]
		xs.sort()
		var run_start: int = xs[0]
		var prev: int = xs[0]
		for j in range(1, xs.size() + 1):
			var x: int = xs[j] if j < xs.size() else -10
			if j < xs.size() and x == prev + 1:
				prev = x
				continue
			var x0 := o.x + float(run_start) * cell
			var x1 := o.x + float(prev + 1) * cell
			var z0 := o.y + float(z) * cell
			var z1 := o.y + float(z + 1) * cell
			_quad(st, Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3.UP,
				Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1))
			quads += 1
			if j < xs.size():
				run_start = x
				prev = x
	if quads == 0:
		return 0
	if textures:
		st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "Floor_" + key.replace(":", "_")
	mi.mesh = st.commit()
	mi.material_override = material(id, band, textures)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("finish_floor", key)
	add_child(mi)
	return quads


## Čtyřúhelník (a, b, c, d proti směru hodin při pohledu z normály) do SurfaceTool.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	# Pořadí vrcholů: Godot bere za přední stranu trojúhelníky ve směru hodinových ručiček při pohledu zpředu.
	var cross := (b - a).cross(c - a)
	var flip := cross.dot(n) > 0.0
	var tri := [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]] if flip else [[a, ua], [b, ub], [c, uc], [a, ua], [c, uc], [d, ud]]
	for v in tri:
		st.set_normal(n)
		st.set_uv(v[1])
		st.add_vertex(v[0])


## Obklad postavených zdí: po buňkách podél zdi, strana podle regionu buňky za zdí. Vrací počet obdélníků.
func _build_built_walls(fm: Dictionary) -> int:
	var has_wall := false
	for k in fm:
		if (fm[k] as Dictionary).has("wall") and String(k).begins_with("room:"):
			has_wall = true
	if not has_wall:
		return 0
	var lay: Dictionary = lot.rooms_layout()
	var of: PackedInt32Array = lay["of"]
	var rooms: Dictionary = lay["rooms"]
	var gw := int(lot.gw)
	var gh := int(lot.gh)
	var cell := LotGridS.CELL
	var total := 0
	for wid in lot.sorted_wids():
		var w: Dictionary = lot.walls[wid]
		var horiz := int(w["z0"]) == int(w["z1"])
		var x0 := mini(int(w["x0"]), int(w["x1"]))
		var z0 := mini(int(w["z0"]), int(w["z1"]))
		var n := absi(int(w["x1"]) - int(w["x0"])) + absi(int(w["z1"]) - int(w["z0"]))
		var ops: Array = lot.openings_of(int(wid))
		for side in [0, 1]:
			# Strana 0 = buňky s menší souřadnicí (normála −z / −x), strana 1 = větší.
			var runs: Array = []
			var cur_id := ""
			var cur_band := 0
			var start := 0
			for i in n + 1:
				var fid_id := ""
				var band := 0
				if i < n:
					var c := Vector2i(x0 + i, z0 - 1 + side) if horiz else Vector2i(x0 - 1 + side, z0 + i)
					if c.x >= 0 and c.y >= 0 and c.x < gw and c.y < gh:
						var rid := of[c.y * gw + c.x]
						if rid > 0:
							var key := "room:%d" % int((rooms.get(rid, {}) as Dictionary).get("min", -1))
							var rec: Dictionary = fm.get(key, {})
							if rec.has("wall"):
								fid_id = String(rec["wall"]["id"])
								band = SurfaceFinish.damp_band(float(rec["wall"]["damp"]))
				if fid_id != cur_id or band != cur_band or i == n:
					if cur_id != "":
						runs.append([start, i, cur_id, cur_band])
					cur_id = fid_id
					cur_band = band
					start = i
			if runs.is_empty():
				continue
			var nrm := (Vector2(0, -1) if side == 0 else Vector2(0, 1)) if horiz else (Vector2(-1, 0) if side == 0 else Vector2(1, 0))
			var line: float = float(z0) * cell + lot.origin.y if horiz else float(x0) * cell + lot.origin.x
			var off := LotGridS.WALL_THICK * 0.5 + WALL_OFFSET
			for r in runs:
				var s0 := float(r[0]) * cell
				var s1 := float(r[1]) * cell
				var holes: Array = []
				for o in ops:
					var kind := String(o["kind"])
					var os0 := float(o["at"]) * cell
					var os1 := os0 + float(LotGridS.opening_cells(kind)) * cell
					var info: Dictionary = LotGridS.OPENINGS[kind]
					holes.append([os0, os1, 0.0 if LotGridS.is_door(kind) else float(info["sill"]), float(info["head"])])
				var a: Vector2
				var b: Vector2
				if horiz:
					a = Vector2(lot.origin.x + float(x0) * cell + s0, line + nrm.y * off)
					b = Vector2(lot.origin.x + float(x0) * cell + s1, line + nrm.y * off)
				else:
					a = Vector2(line + nrm.x * off, lot.origin.y + float(z0) * cell + s0)
					b = Vector2(line + nrm.x * off, lot.origin.y + float(z0) * cell + s1)
				var shifted: Array = []
				for h in holes:
					shifted.append([float(h[0]) - s0, float(h[1]) - s0, float(h[2]), float(h[3])])
				total += _build_face("Wall_%d_%d_%d" % [int(wid), side, int(r[0])], a, b, nrm, 0.09, LotGridS.WALL_HEIGHT, shifted, String(r[2]), int(r[3]))
	return total


## Obklad pevných zdí domu a koupelny.
func _build_house_walls(fm: Dictionary) -> int:
	var total := 0
	var faces: Array = HOUSE_FACES.duplicate()
	if not annex:
		faces.append(HOUSE_RIGHT)
	var k := 0
	for f in faces:
		k += 1
		var rec: Dictionary = fm.get(String(f[0]), {})
		if not rec.has("wall"):
			continue
		var nrm: Vector2 = f[3]
		var a: Vector2 = (f[1] as Vector2) + nrm * WALL_OFFSET
		var b: Vector2 = (f[2] as Vector2) + nrm * WALL_OFFSET
		total += _build_face("House_%s_%d" % [String(f[0]), k], a, b, nrm, float(f[4]), float(f[5]), f[6],
			String(rec["wall"]["id"]), SurfaceFinish.damp_band(float(rec["wall"]["damp"])))
	return total


## Jedna svislá plocha a→b (v půdorysu) s dírami [[s0, s1, y0, y1]] (s od bodu a). Díry rozdělí plochu na
## svislé pásy; v pásu s dírou zůstane jen část pod a nad ní. Vrací počet obdélníků.
func _build_face(node_name: String, a: Vector2, b: Vector2, nrm: Vector2, y0: float, y1: float, holes: Array, id: String, band: int) -> int:
	var length := a.distance_to(b)
	if length < 0.01 or y1 <= y0:
		return 0
	var dir := (b - a) / length
	var cuts := [0.0, length]
	for h in holes:
		cuts.append(clampf(float(h[0]), 0.0, length))
		cuts.append(clampf(float(h[1]), 0.0, length))
	cuts.sort()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n3 := Vector3(nrm.x, 0.0, nrm.y)
	var quads := 0
	for i in cuts.size() - 1:
		var s0: float = cuts[i]
		var s1: float = cuts[i + 1]
		if s1 - s0 < 0.005:
			continue
		var mid := (s0 + s1) * 0.5
		var spans: Array = [[y0, y1]]
		for h in holes:
			if mid > float(h[0]) and mid < float(h[1]):
				var next: Array = []
				for sp in spans:
					if float(h[2]) > float(sp[0]):
						next.append([float(sp[0]), minf(float(h[2]), float(sp[1]))])
					if float(h[3]) < float(sp[1]):
						next.append([maxf(float(h[3]), float(sp[0])), float(sp[1])])
				spans = next
		for sp in spans:
			var ya := float(sp[0])
			var yb := float(sp[1])
			if yb - ya < 0.005:
				continue
			var p0 := a + dir * s0
			var p1 := a + dir * s1
			_quad(st, Vector3(p0.x, ya, p0.y), Vector3(p1.x, ya, p1.y), Vector3(p1.x, yb, p1.y), Vector3(p0.x, yb, p0.y), n3,
				Vector2(s0, -ya), Vector2(s1, -ya), Vector2(s1, -yb), Vector2(s0, -yb))
			quads += 1
	if quads == 0:
		return 0
	if textures:
		st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = material(id, band, textures)
	mi.set_meta("finish_wall", id)
	add_child(mi)
	_overlays.append(mi)
	if cutaway != null and is_instance_valid(cutaway) and cutaway.has_method("register_wall"):
		cutaway.register_wall(mi, a, b, y1)
	return quads


# ---------------------------------------------------------------- materiály a procedurální textury

## Materiál povrchu (sdílený podle id, pásma vlhkosti a textur).
static func material(id: String, band: int, with_tex: bool) -> StandardMaterial3D:
	var key := "%s:%d:%s" % [id, band, str(with_tex)]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var sp := SurfaceFinish.get_spec(id)
	var m := StandardMaterial3D.new()
	var col := Color.html(String(sp.get("color", "#808080")))
	if band == 1:
		col = col.darkened(0.12)
	elif band >= 2:
		col = col.lerp(Color(0.32, 0.34, 0.26), 0.28).darkened(0.18)
	m.albedo_color = col
	m.roughness = float(sp.get("rough", 0.8))
	if with_tex:
		var pat := String(sp.get("pattern", "plaster"))
		var tex := texture(pat, band >= 2)
		m.albedo_texture = tex["albedo"]
		m.normal_enabled = true
		m.normal_texture = tex["normal"]
		m.normal_scale = 0.6
		var rep := 1.0
		match pat:
			"planks", "planks_wide", "tiles", "boards":
				rep = 0.5
			"wall_tiles":
				rep = 1.0
			"floral":
				rep = 1.25
			_:
				rep = 1.0
		m.uv1_scale = Vector3(rep, rep, 1.0)
	_mat_cache[key] = m
	return m


## Procedurální textura vzoru: {"albedo": ImageTexture (šedotónová modulace barvy), "normal": ImageTexture}.
## Deterministická (pevný seed podle vzoru). Mould = tmavé skvrny plísně.
static func texture(pattern: String, mould: bool) -> Dictionary:
	var key := pattern + (":m" if mould else "")
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img := pattern_image(pattern, mould)
	var bump := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var v := img.get_pixel(x, y).r
			bump.set_pixel(x, y, Color(v, v, v))
	bump.bump_map_to_normal_map(2.0)
	img.generate_mipmaps()
	bump.generate_mipmaps()
	var out := {"albedo": ImageTexture.create_from_image(img), "normal": ImageTexture.create_from_image(bump)}
	_tex_cache[key] = out
	return out


## Šedotónový obrázek vzoru (bílá = plná barva materiálu). Pokrývá 2 m (prkna, dlažba) nebo 1 m.
static func pattern_image(pattern: String, mould: bool) -> Image:
	var n := TEX_SIZE
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pattern)
	var noise := FastNoiseLite.new()
	noise.seed = int(hash(pattern) % 100000)
	noise.frequency = 0.06
	var tint: Array = []
	for i in 64:
		tint.append(rng.randf_range(0.86, 1.06))
	var offs: Array = []
	for i in 64:
		offs.append(rng.randi_range(0, n - 1))
	for y in n:
		for x in n:
			var v := 1.0
			var nz := noise.get_noise_2d(float(x), float(y))
			match pattern:
				"planks", "planks_wide":
					var bw := n / (16 if pattern == "planks" else 10)
					var row := y / bw
					var along := (x + int(offs[row % 64])) % n
					var seg := along / (n / 2)
					v = float(tint[(row * 3 + seg) % 64])
					v *= 0.92 + 0.08 * sin(float(along) * 0.35 + nz * 6.0)
					if y % bw == 0 or along % (n / 2) == 0:
						v *= 0.55
				"boards":
					var bw2 := n / 10
					var col := x / bw2
					v = float(tint[col % 64]) * (0.93 + 0.07 * sin(float(y) * 0.3 + nz * 5.0))
					if x % bw2 == 0:
						v *= 0.5
				"tiles", "wall_tiles":
					var tw := n / (6 if pattern == "tiles" else 8)
					var tid := (y / tw) * 16 + (x / tw)
					v = 0.97 + 0.03 * float(tint[tid % 64]) + 0.02 * nz
					if x % tw <= 1 or y % tw <= 1:
						v = 0.62
				"carpet":
					v = 0.86 + 0.1 * rng.randf() + 0.06 * nz
				"speckle":
					v = 0.95 + 0.04 * nz
					if rng.randf() < 0.04:
						v *= rng.randf_range(0.75, 1.1)
				"floral":
					var stripe := 0.96 if (x / 16) % 2 == 0 else 1.0
					var cx := float(x % 32) - 16.0
					var cy := float(y % 32) - 16.0
					var r := sqrt(cx * cx + cy * cy)
					v = stripe * (0.78 if r < 4.5 and r > 2.0 else 1.0) * (0.98 + 0.02 * nz)
				_:
					v = 0.95 + 0.05 * nz
			if mould:
				var m := noise.get_noise_2d(float(x) * 2.3 + 500.0, float(y) * 2.3)
				if m > 0.25:
					v *= lerpf(1.0, 0.35, clampf((m - 0.25) * 3.0, 0.0, 1.0))
			v = clampf(v, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v))
	return img
