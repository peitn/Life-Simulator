extends Node3D
## WallCutaway – ořez stěn kamerou (B5 / E). ČISTĚ KLIENTSKÁ PREZENTACE.
##
## Stěny, které by zakryly vybranou postavu nebo střed kamery, se plynule sníží na CUT_HEIGHT.
## Nemění se kolize, LotGrid, navigace, síť ani uložená hra – každý hráč si ořez nastavuje sám
## (GameSettings.wall_mode, klávesa C, Nastavení). Proto ho žádná autorita nevaliduje a nic se
## nereplikuje: na dvou peerech se může lišit a nic tím neovlivní simulaci.
##
## Jak se stěna „sníží“ bez zásahu do geometrie hry:
## - každý viditelný díl stěny (MeshInstance3D – omítka, sokl, zárubně, křídla dveří, okna) se
##   přepne na SHADOW_CASTING_SETTING_SHADOWS_ONLY: dál vrhá stín, takže interiér nezalije slunce
##   a osvětlení domu se ořezem nemění;
## - pod díl se přidá klon téhož meshe stlačený od spodní hrany na výšku řezu (krabice = přesný
##   ořez, složitější tvary se úměrně stlačí) – klon je dítě dílu, takže se hýbe s ním (pant dveří);
## - silné díly (≥ CAP_MIN_THICK, typicky omítnutá stěna) dostanou tmavý „řez“ (poché) nahoře,
##   aby bylo hned vidět, že stěna pokračuje výš.
## Pomocné uzly mají meta "_cutaway_aux" a jiný kód je může ignorovat.
##
## Rozhodnutí v režimu Ořez (vše v půdorysu XZ, pro každé ohnisko F a kameru C):
## 1. C a F leží na opačných stranách přímky stěny (stěna je MEZI nimi);
## 2. zorná přímka C→F protne přímku stěny v bodě P, který je od úsečky stěny nejvýš LATERAL_RADIUS
##    (u právě sražené stěny LATERAL_RADIUS + EXIT_MARGIN – hystereze);
## 3. stěna z kamery schová kus podlahy za sebou: hloubka stínu pohledu h·d/(C.y − h) ≥ MIN_HIDDEN_DEPTH
##    (d = vodorovná vzdálenost kamery od stěny). Při pohledu skoro shora nebo u stěny těsně pod vysokou
##    kamerou stěna nic nezakrývá a nesráží se. (Dřívější varianta „paprsek k trupu postavy“ byla při herním
##    náklonu 38° moc přísná – kamera viděla postavu přes přední stěnu, ale ne podlahu pokoje za ní.)
## Stěna nižší než CUT_HEIGHT + 0,05 m se nikdy nesráží (není co snižovat).
## Stěna zůstane sražená ještě HOLD_SECONDS po posledním splnění (žádné blikání při chůzi).

const MODE_CUT := "cut"
const MODE_DOWN := "down"
const MODE_FULL := "full"
const MODES := [MODE_CUT, MODE_DOWN, MODE_FULL]
const MODE_LABELS := {"cut": "Ořez u postavy", "down": "Snížené", "full": "Plné"}

## Výška sražené stěny (m). Dost na to, aby byl vidět půdorys a sokl, a nepřekážela pohledu.
const CUT_HEIGHT := 0.5
const LATERAL_RADIUS := 2.2
const EXIT_MARGIN := 0.5
const HOLD_SECONDS := 0.35
## Rychlost animace výšky (m/s) – plná stěna 2,8 m spadne za ~0,3 s.
const SPEED := 7.5
## Minimální hloubka podlahy (m), kterou stěna z kamery schová, aby se vyplatilo ji srazit.
const MIN_HIDDEN_DEPTH := 0.4
## Ohnisko dál než tohle od kamery se ignoruje (rozjetá kamera nad mapou).
const MAX_FOCUS_DIST := 60.0
const CAP_MIN_THICK := 0.09
const CAP_MIN_HEIGHT := 0.5
const CAP_THICK := 0.025
const CAP_COLOR := Color(0.17, 0.155, 0.145)
const EPS := 0.002

var mode := MODE_CUT
## Vrací Camera3D (nebo null). Callable místo přímé reference – kamera může vzniknout později.
var camera_provider: Callable
## Vrací Array[Vector3] ohnisek (pozice nohou postavy / střed kamery na zemi).
var focus_provider: Callable
## Ve hře v okně true; headless testy volají update() samy (a výchozí headless běh nic nekreslí).
var auto_update := true

## instance_id kořene stěny -> záznam
var _walls := {}
var _cap_mat: StandardMaterial3D = null
var stats := {"updates": 0, "applies": 0, "clones": 0, "last_update_usec": 0, "max_update_usec": 0}


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	if auto_update:
		update(delta)


# ------------------------------------------------------------------ registrace

## Zaregistruje stěnu: kořen (jeho MeshInstance3D potomci + on sám jsou díly), úsečka v půdorysu
## (svět XZ), výška horní hrany a volitelně další uzly patřící ke stěně (sklo, rámy oken).
func register_wall(node: Node3D, a: Vector2, b: Vector2, height: float, extra: Array = []) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not (_finite2(a) and _finite2(b) and is_finite(height)) or height <= 0.0:
		return false
	if a.distance_squared_to(b) < 0.0001:
		return false
	var ex: Array = []
	for e in extra:
		if e is Node3D and is_instance_valid(e) and e != node:
			ex.append(e)
	var id := node.get_instance_id()
	if _walls.has(id):
		_restore(_walls[id])
	_walls[id] = {"node": node, "a": a, "b": b, "h": height, "extra": ex,
		"cur": height, "target": height, "hold": 0.0, "cut": false, "pieces": [], "collected": false}
	return true


func unregister_wall(node: Node3D) -> void:
	if node == null:
		return
	var id := node.get_instance_id()
	if _walls.has(id):
		if is_instance_valid(node):
			_restore(_walls[id])
		_walls.erase(id)


func wall_count() -> int:
	return _walls.size()


func has_wall(node: Node3D) -> bool:
	return node != null and _walls.has(node.get_instance_id())


func set_mode(m: String) -> bool:
	if not MODES.has(m):
		return false
	mode = m
	return true


## Další režim v pořadí Ořez → Snížené → Plné (klávesa C).
static func next_mode(m: String) -> String:
	var i := MODES.find(m)
	return MODES[(i + 1) % MODES.size()] if i >= 0 else MODE_CUT


## Cílová výška je pod plnou – stěna je (nebo se právě stává) sražená.
func is_cut(node: Node3D) -> bool:
	var rec = _rec(node)
	return rec != null and float(rec["target"]) < float(rec["h"]) - EPS


func current_height(node: Node3D) -> float:
	var rec = _rec(node)
	return float(rec["cur"]) if rec != null else -1.0


func cut_walls() -> Array:
	var out: Array = []
	for id in _walls:
		var rec: Dictionary = _walls[id]
		if is_instance_valid(rec["node"]) and float(rec["target"]) < float(rec["h"]) - EPS:
			out.append(rec["node"])
	return out


# ------------------------------------------------------------------ rozhodnutí (čisté funkce)

## Zakrývá stěna A–B (výška h) pohled z kamery cam na ohnisko focus? radius = boční tolerance.
static func occludes(a: Vector2, b: Vector2, h: float, cam: Vector3, focus: Vector3, radius: float) -> bool:
	var ab := b - a
	var n := ab.length()
	if n < 0.01 or h <= CUT_HEIGHT + 0.05:
		return false
	var c2 := Vector2(cam.x, cam.z)
	var f2 := Vector2(focus.x, focus.z)
	if c2.distance_to(f2) > MAX_FOCUS_DIST:
		return false
	var dc := ab.cross(c2 - a) / n
	var df := ab.cross(f2 - a) / n
	# 1. Stěna musí ležet mezi kamerou a ohniskem (opačné strany její přímky).
	if dc * df >= 0.0 or absf(dc) < 0.01:
		return false
	var t := dc / (dc - df)
	var p := c2 + (f2 - c2) * t
	# 2. Průsečík zorné přímky s přímkou stěny je u úsečky stěny.
	if segment_distance(p, a, b) > radius:
		return false
	# 3. Stěna schová kus podlahy za sebou (kamera pod horní hranou stěny schová všechno).
	var above := cam.y - h
	if above <= 0.0:
		return true
	return h * absf(dc) / above >= MIN_HIDDEN_DEPTH


static func segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-9:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# ------------------------------------------------------------------ běh

func update(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	delta = clampf(delta, 0.0, 0.25) if is_finite(delta) else 0.0
	_prune()
	var cam: Camera3D = null
	if camera_provider.is_valid():
		var c = camera_provider.call()
		if c is Camera3D and is_instance_valid(c) and c.is_inside_tree():
			cam = c
	var foci: Array = []
	if mode == MODE_CUT and cam != null and focus_provider.is_valid():
		var fs = focus_provider.call()
		if fs is Array:
			for f in fs:
				if f is Vector3 and _finite3(f):
					foci.append(f)
	var cam_pos := cam.global_position if cam != null else Vector3.ZERO
	for id in _walls:
		var rec: Dictionary = _walls[id]
		var h: float = rec["h"]
		var low := minf(CUT_HEIGHT, h)
		var want_cut := false
		match mode:
			MODE_DOWN:
				want_cut = true
				rec["hold"] = 0.0
			MODE_FULL:
				want_cut = false
				rec["hold"] = 0.0
			_:
				var radius := LATERAL_RADIUS + (EXIT_MARGIN if bool(rec["cut"]) else 0.0)
				var hit := false
				for f in foci:
					if occludes(rec["a"], rec["b"], h, cam_pos, f, radius):
						hit = true
						break
				if hit:
					rec["hold"] = HOLD_SECONDS
					want_cut = true
				else:
					rec["hold"] = maxf(0.0, float(rec["hold"]) - delta)
					want_cut = float(rec["hold"]) > 0.0
		rec["cut"] = want_cut
		rec["target"] = low if want_cut else h
		var cur: float = rec["cur"]
		var target: float = rec["target"]
		if absf(cur - target) > EPS:
			var step := SPEED * delta
			cur = target if absf(target - cur) <= step else cur + signf(target - cur) * step
			rec["cur"] = cur
			_apply(rec)
	var dt := Time.get_ticks_usec() - t0
	stats["updates"] = int(stats["updates"]) + 1
	stats["last_update_usec"] = dt
	stats["max_update_usec"] = maxi(int(stats["max_update_usec"]), dt)


## Okamžitě dorovná výšky na cíl (po teleportu kamery, v testech).
func snap() -> void:
	for id in _walls:
		var rec: Dictionary = _walls[id]
		if is_instance_valid(rec["node"]) and absf(float(rec["cur"]) - float(rec["target"])) > EPS:
			rec["cur"] = rec["target"]
			_apply(rec)


## Vrátí všechny stěny do plné podoby a odstraní pomocné uzly (např. před uvolněním).
func restore_all() -> void:
	for id in _walls:
		var rec: Dictionary = _walls[id]
		if is_instance_valid(rec["node"]):
			_restore(rec)
		rec["cur"] = rec["h"]
		rec["target"] = rec["h"]
		rec["hold"] = 0.0
		rec["cut"] = false


func _exit_tree() -> void:
	# Ruší se celá hlavní scéna (stěny odchází se mnou) → nic nevracet, jen zapomenout.
	var parent := get_parent()
	if parent != null and (parent.is_queued_for_deletion() or not parent.is_inside_tree()):
		_walls.clear()
		return
	restore_all()


func _prune() -> void:
	var dead: Array = []
	for id in _walls:
		if not is_instance_valid(_walls[id]["node"]) or (_walls[id]["node"] as Node3D).is_queued_for_deletion():
			dead.append(id)
	for id in dead:
		_walls.erase(id)


func _rec(node: Node3D):
	if node == null:
		return null
	return _walls.get(node.get_instance_id(), null)


# ------------------------------------------------------------------ vizuál dílů

func _collect(rec: Dictionary) -> void:
	var pieces: Array = []
	var roots: Array = [rec["node"]]
	roots.append_array(rec["extra"])
	for r in roots:
		if not is_instance_valid(r):
			continue
		var stack: Array = [r]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n.has_meta("_cutaway_aux"):
				continue
			for c in n.get_children():
				stack.append(c)
			if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
				var mi := n as MeshInstance3D
				pieces.append({"mi": mi, "shadow": mi.cast_shadow, "aabb": mi.mesh.get_aabb(),
					"clone": null, "cap": null, "state": "full"})
	rec["pieces"] = pieces
	rec["collected"] = true


func _apply(rec: Dictionary) -> void:
	if not is_instance_valid(rec["node"]):
		return
	if not bool(rec["collected"]):
		_collect(rec)
	stats["applies"] = int(stats["applies"]) + 1
	var c: float = rec["cur"]
	var full := c >= float(rec["h"]) - EPS
	for pc in rec["pieces"]:
		var mi: MeshInstance3D = pc["mi"]
		if not is_instance_valid(mi):
			continue
		if full:
			_piece_full(pc)
			continue
		var aabb: AABB = pc["aabb"]
		var bottom := aabb.position.y
		var top := aabb.end.y
		if top - bottom < 1e-5:
			_piece_full(pc)
			continue
		# Výška řezu v souřadnicích dílu (stěny se jen otáčejí kolem svislé osy).
		var gt := mi.global_transform
		var local_cut := (gt.affine_inverse() * Vector3(gt.origin.x, c, gt.origin.z)).y
		if local_cut >= top - EPS:
			_piece_full(pc)
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		var clone: MeshInstance3D = pc["clone"]
		var cap: MeshInstance3D = pc["cap"]
		if local_cut <= bottom + EPS:
			if clone != null:
				clone.visible = false
			if cap != null:
				cap.visible = false
			pc["state"] = "hidden"
			continue
		var frac := (local_cut - bottom) / (top - bottom)
		if clone == null:
			clone = _make_clone(mi)
			pc["clone"] = clone
		clone.visible = true
		clone.transform = Transform3D(Basis.from_scale(Vector3(1.0, frac, 1.0)), Vector3(0.0, bottom * (1.0 - frac), 0.0))
		var thick := minf(aabb.size.x, aabb.size.z)
		if thick >= CAP_MIN_THICK and aabb.size.y >= CAP_MIN_HEIGHT:
			if cap == null:
				cap = _make_cap(mi, aabb)
				pc["cap"] = cap
			cap.visible = true
			var cc := aabb.get_center()
			cap.position = Vector3(cc.x, local_cut - CAP_THICK * 0.5 + 0.001, cc.z)
		elif cap != null:
			cap.visible = false
		pc["state"] = "clipped"


func _piece_full(pc: Dictionary) -> void:
	var mi: MeshInstance3D = pc["mi"]
	mi.cast_shadow = pc["shadow"]
	if pc["clone"] != null and is_instance_valid(pc["clone"]):
		(pc["clone"] as MeshInstance3D).visible = false
	if pc["cap"] != null and is_instance_valid(pc["cap"]):
		(pc["cap"] as MeshInstance3D).visible = false
	pc["state"] = "full"


func _make_clone(mi: MeshInstance3D) -> MeshInstance3D:
	var cl := MeshInstance3D.new()
	cl.name = "CutawayClone"
	cl.set_meta("_cutaway_aux", true)
	cl.mesh = mi.mesh
	cl.material_override = mi.material_override
	for s in mi.get_surface_override_material_count():
		var m := mi.get_surface_override_material(s)
		if m != null:
			cl.set_surface_override_material(s, m)
	# Stín dál vrhá originál v plné výšce – klon nesmí přidat druhý.
	cl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cl.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	cl.layers = mi.layers
	mi.add_child(cl)
	stats["clones"] = int(stats["clones"]) + 1
	return cl


func _make_cap(mi: MeshInstance3D, aabb: AABB) -> MeshInstance3D:
	if _cap_mat == null:
		_cap_mat = StandardMaterial3D.new()
		_cap_mat.albedo_color = CAP_COLOR
		_cap_mat.roughness = 0.85
	var bm := BoxMesh.new()
	bm.size = Vector3(aabb.size.x + 0.006, CAP_THICK, aabb.size.z + 0.006)
	var cap := MeshInstance3D.new()
	cap.name = "CutawayCap"
	cap.set_meta("_cutaway_aux", true)
	cap.mesh = bm
	cap.material_override = _cap_mat
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.add_child(cap)
	return cap


func _restore(rec: Dictionary) -> void:
	for pc in rec.get("pieces", []):
		var mi = pc["mi"]
		if is_instance_valid(mi):
			(mi as MeshInstance3D).cast_shadow = pc["shadow"]
		for k in ["clone", "cap"]:
			var aux = pc[k]
			if aux != null and is_instance_valid(aux):
				# Audit (Gemini #8): když se díl nebo celá scéna právě ruší, pomocný uzel zanikne s rodičem –
				# na strom ve fázi rušení nesaháme (remove_child by na „busy“ rodiči hlásil chybu).
				var par: Node = (aux as Node).get_parent()
				if par != null and not par.is_queued_for_deletion() and par.is_inside_tree() and not par.is_blocking_signals():
					par.remove_child(aux)
					(aux as Node).queue_free()
				elif par == null:
					(aux as Node).queue_free()
			pc[k] = null
		pc["state"] = "full"
	rec["pieces"] = []
	rec["collected"] = false


## Diagnostika pro testy a render: stav každého dílu stěny.
func piece_states(node: Node3D) -> Array:
	var rec = _rec(node)
	if rec == null:
		return []
	var out: Array = []
	for pc in rec["pieces"]:
		if is_instance_valid(pc["mi"]):
			out.append({"name": String((pc["mi"] as Node).name), "state": pc["state"],
				"shadow": (pc["mi"] as MeshInstance3D).cast_shadow})
	return out


static func _finite2(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)


static func _finite3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
