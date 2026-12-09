extends RefCounted
## RoomAtmosphere – místnosti, denní světlo a atmosféra prostoru (B5b, 5. 12. 2026).
##
## Proč: atmosféra koupených věcí (LotGrid.appeal_at) dosud prosvítala zdmi – socha na zahradě zlepšovala
## náladu v koupelně. A dům neznal světlo: postava zavřená celý den v koupelně bez oken na tom byla stejně
## jako na zahradě. Tady se bod světa převede na REGION (místnost), spočítá se jeho denní světlo a atmosféra
## jen z toho, co v místnosti opravdu je, a hodinový účinek na postavu.
##
## Regiony (klíč → druh):
##   room:<buňka>  built     – místnost z postavených stěn (LotGrid.rooms_layout, všechny dveře zavřené);
##   house         house     – otevřený půdorys pevného domu (kuchyně, obývák, ložnice, pokoj u vchodu);
##   bathroom      bathroom  – koupelna (příčka, bez okna);
##   annex_corridor / annex_room_1..4  annex – přístavba osmičlenné domácnosti (nízké příčky → vypůjčené světlo);
##   outside       outside   – zahrada a ulice; away = mimo parcelu (tam se nic nepočítá).
##
## Denní světlo: DF = (efektivní plocha skla / plocha podlahy) / FULL_RATIO, oříznuto 0..1. FULL_RATIO 0,12
## ≈ okna o osmině plochy podlahy = dobře prosvětlená místnost (běžné doporučení pro obytné místnosti).
## Okno ven počítá celou plochou, okno do jiné místnosti polovinou. Světlo v hodině = DF × slunce(hodina).
##
## Účinek (hour_effect, čistá funkce): bdící postava za dne na světle (L ≥ BRIGHT) → moodlet „Denní světlo“ a
## mírná úleva depresivní zátěži; 3 a více hodin přes den v šeru (L < DARK) → „Celý den v šeru“ a mírná zátěž.
## Postavy v depresivní epizodě reagují silněji (oběma směry) – sezónní vzorec, ne trest. Spánek, noc a pobyt
## mimo parcelu se nepočítají. Natěsnání (crowding) jen v uzavřených regionech.
##
## Vše deterministické a bez stavu; stav série hodin v šeru drží volající (main._room_state).
##
## B5d (9. 12. 2026) – povrchy: region nese i podlahu a povrch stěn (LotGrid.finishes, SurfaceFinish). Odrazivost
## stěn mírně mění denní světlo (df) a RoomLighting z ní počítá osvětlenost od lamp; atmosféra povrchů je plošná
## (celý region, jen v něm) a plíseň ji sráží. Region kotvy povrchu = region_base (bez povrchů, žádná rekurze).

const Places := preload("res://scripts/world/places.gd")
const Catalog := preload("res://scripts/world/buy_catalog.gd")
const LotGridS := preload("res://scripts/world/lot_grid.gd")
const SurfaceFinish := preload("res://scripts/world/surface_finish.gd")

const FULL_RATIO := 0.12
const CELL_AREA := 0.0625  # LotGrid.CELL²
const CELL_SIZE := 0.25  # LotGrid.CELL
## B5d: plocha vnitřních stěn pevných regionů (m², bez oken a dveří). Dům: obvod otevřeného půdorysu ~38 m bez
## koupelny × 2,6 m − okna 4,3 m² − dveře; koupelna 2,5 × 3,1 m; přístavba: nízké příčky (0,7 m) + vysoká jižní
## stěna. Hrubé odhady pro cenu, nic víc.
const FIXED_WALL_M2 := {"house": 92.0, "bathroom": 27.0, "annex_corridor": 40.0, "annex_room": 14.0}
## Pevné regiony: plocha podlahy (m²) a efektivní plocha skla (m²). Dům: dvě okna 1,8 × 1,2 m v zadní stěně
## (WorldBuilder._build_house) na 12 × 9 m bez koupelny 2,5 × 3,1 m. Přístavba má nízké příčky (0,7 m) a nízkou
## severní stěnu (0,65 m) – světlo prochází shora, odhad DF 0,5 v pokojích a 0,8 na chodbě.
const FIXED := {
	"house": {"area": 100.25, "glass": 4.32},
	"bathroom": {"area": 7.75, "glass": 0.0},
	"annex_corridor": {"area": 37.7, "glass": 3.62},
	"annex_room": {"area": 11.78, "glass": 0.707},
}
const HOUSE_ZONES := ["kitchen", "living", "bedroom", "front_room"]

## Prahy světla (0..1) a slunce.
const BRIGHT := 0.55
const DARK := 0.12
const SUN_DAY := 0.35
const DARK_HOURS_MOODLET := 3
## Účinek na depresivní zátěž za hodinu (Depression.burden 0..1, práh epizody ~0,45).
const BURDEN_RELIEF := 0.0006
const BURDEN_DARK := 0.0004
const EPISODE_BURDEN := 0.45
const EPISODE_MULT := 1.5
const BASE_BURDEN := 0.05
## Natěsnání: od kolika lidí a pod kolik m² na osobu.
const CROWD_MIN := 3
const CROWD_M2 := 3.0
const CROWD_M2_PAIR := 1.5

const MOODLETS := {
	"denni_svetlo": {"label": "Denní světlo", "emo": "stastny"},
	"bez_svetla": {"label": "Celý den v šeru", "emo": "sklesly"},
	"natlaceni": {"label": "Jsme tu namačkaní jak sardinky", "emo": "nesvuj"},
}


## Region bodu. lot = LotGrid nebo null (bez parcely jen pevné zóny), annex = přístavba je postavená,
## away = postava je mimo parcelu. Vrací {key, kind, label, area, df}; neplatný bod = region „outside“.
## B5d: uvnitř navíc {floor, wall, refl, fin} podle povrchů regionu (fin = {mould, band, built_at}); df už
## zahrnuje odrazivost stěn. Bez povrchů je výsledek stejný jako dřív (refl = výchozí omítka).
static func region_at(p: Vector3, annex: bool, lot, away: bool) -> Dictionary:
	var reg := region_base(p, annex, lot, away)
	var kind := String(reg["kind"])
	if kind == "outside" or kind == "away":
		return reg
	reg["floor"] = ""
	reg["wall"] = ""
	reg["refl"] = SurfaceFinish.DEFAULT_REFL
	reg["fin"] = {}
	if lot == null or not is_instance_valid(lot) or lot.get("finishes") == null or (lot.finishes as Dictionary).is_empty():
		return reg
	var fm: Dictionary = finish_map(lot, annex)
	var rec: Dictionary = fm.get(String(reg["key"]), {})
	if rec.is_empty():
		return reg
	var band := 0
	var built := -1.0e12
	for surface in ["floor", "wall"]:
		if rec.has(surface):
			var f: Dictionary = rec[surface]
			reg[surface] = String(f["id"])
			band = maxi(band, SurfaceFinish.damp_band(float(f["damp"])))
			built = maxf(built, float(f["built_at"]))
	reg["refl"] = SurfaceFinish.wall_refl(String(reg["wall"]))
	reg["df"] = clampf(float(reg["df"]) * SurfaceFinish.daylight_mult(float(reg["refl"])), 0.0, 1.0)
	reg["fin"] = {"mould": band >= 2, "band": band, "built_at": built}
	return reg


## B5d: platné povrchy parcely podle regionu: {key: {"floor": záznam, "wall": záznam}}. Region kotvy = region_base;
## kotva venku se nepočítá (povrch „spí“, dokud se místnost zase neuzavře). Víc záznamů téhož druhu v jednom
## regionu (spojení místností) → platí nejnovější (vyšší fid). Cache na objektu parcely podle revize a stavby.
static func finish_map(lot, annex: bool) -> Dictionary:
	if lot == null or not is_instance_valid(lot) or lot.get("finishes") == null:
		return {}
	var ck := "%d:%d:%s:%d" % [int(lot.revision), int(lot._layout_serial), str(annex), (lot.finishes as Dictionary).size()]
	var cached: Variant = lot.get_meta("_finish_map") if lot.has_meta("_finish_map") else null
	if typeof(cached) == TYPE_DICTIONARY and String(cached.get("k", "")) == ck:
		return cached["m"]
	var out := {}
	for fid in lot.sorted_fids():
		var f: Dictionary = lot.finishes[fid]
		var c: Vector2 = lot.cell_center(int(f["cx"]), int(f["cz"]))
		var reg := region_base(Vector3(c.x, 0.0, c.y), annex, lot, false)
		var kind := String(reg["kind"])
		if kind == "outside" or kind == "away":
			continue
		var key := String(reg["key"])
		if not out.has(key):
			out[key] = {}
		out[key][String(f["surface"])] = f
	lot.set_meta("_finish_map", {"k": ck, "m": out})
	return out


## B5d: id povrchů téhož druhu, které platí v regionu kotvy (cx, cz) – nový povrch je nahradí (včetně
## starších „spících“ záznamů z dřívějšího spojení místností). Vrací {"key", "kind", "fids": Array}.
static func finish_targets(lot, annex: bool, surface: String, cx: int, cz: int) -> Dictionary:
	var c: Vector2 = lot.cell_center(cx, cz)
	var reg := region_base(Vector3(c.x, 0.0, c.y), annex, lot, false)
	var key := String(reg["key"])
	var fids: Array = []
	for fid in lot.sorted_fids():
		var f: Dictionary = lot.finishes[fid]
		if String(f["surface"]) != surface:
			continue
		var fc: Vector2 = lot.cell_center(int(f["cx"]), int(f["cz"]))
		if String(region_base(Vector3(fc.x, 0.0, fc.y), annex, lot, false)["key"]) == key:
			fids.append(int(fid))
	return {"key": key, "kind": String(reg["kind"]), "region": reg, "fids": fids}


## B5d: plocha povrchu v m² – podlaha = plocha regionu, stěny = obvod × výška bez skla oken. Pevné regiony mají
## plochu stěn z WorldBuilderu (FIXED_WALL_M2), postavené místnosti obvod z buněk (hrany k jiné buňce × CELL).
static func surface_m2(lot, region: Dictionary, surface: String) -> float:
	var kind := String(region.get("kind", "outside"))
	if kind == "outside" or kind == "away":
		return 0.0
	if surface == "floor":
		return float(region.get("area", 0.0))
	var key := String(region.get("key", ""))
	if kind != "built":
		var fk := "annex_room" if key.begins_with("annex_room") else key
		return float(FIXED_WALL_M2.get(fk, 0.0))
	if lot == null or not is_instance_valid(lot) or not key.begins_with("room:"):
		return 0.0
	var lay: Dictionary = lot.rooms_layout()
	# Cache podle podpisu stavby (audit Gemini 9. 12.: průchod všemi buňkami na každý požadavek ze sítě).
	var mk := String(lot._rooms_key)
	var mc: Variant = lot.get_meta("_m2_cache") if lot.has_meta("_m2_cache") else null
	if typeof(mc) != TYPE_DICTIONARY or String(mc.get("k", "")) != mk:
		mc = {"k": mk, "m": {}}
		lot.set_meta("_m2_cache", mc)
	if (mc["m"] as Dictionary).has(key):
		return float(mc["m"][key])
	var of: PackedInt32Array = lay["of"]
	var start := int(key.substr(5))
	if start < 0 or start >= of.size():
		return 0.0
	var rid := of[start]
	if rid <= 0:
		return 0.0
	var gw := int(lot.gw)
	var gh := int(lot.gh)
	var edges := 0
	for i in of.size():
		if of[i] != rid:
			continue
		var cx := i % gw
		var cz := i / gw
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cx + d.x
			var nz: int = cz + d.y
			if nx < 0 or nz < 0 or nx >= gw or nz >= gh or of[nz * gw + nx] != rid:
				edges += 1
	var glass := float((lay["rooms"] as Dictionary).get(rid, {}).get("glass", 0.0))
	var m2 := maxf(float(edges) * CELL_SIZE * SurfaceFinish.WALL_H - glass, 0.0)
	(mc["m"] as Dictionary)[key] = m2
	return m2


## B5d: mokré regiony (koupelna a místnosti s koupenou sprchou): {key: true}.
static func wet_keys(lot, annex: bool) -> Dictionary:
	var out := {"bathroom": true}
	if lot == null or not is_instance_valid(lot):
		return out
	for uid in lot.sorted_uids():
		var it: Dictionary = lot.items[uid]
		if String(Catalog.get_item(String(it["id"])).get("tag", "")) != "shower":
			continue
		var c: Vector2 = lot.center_of(String(it["id"]), int(it["cx"]), int(it["cz"]), int(it["rot"]))
		out[String(region_base(Vector3(c.x, 0.0, c.y), annex, lot, false)["key"])] = true
	return out


## Region bez povrchů (původní B5b logika). Používá se i pro kotvy povrchů.
static func region_base(p: Vector3, annex: bool, lot, away: bool) -> Dictionary:
	if away:
		return {"key": "away", "kind": "away", "label": "", "area": 0.0, "df": 0.0}
	if not is_finite(p.x) or not is_finite(p.z):
		return {"key": "outside", "kind": "outside", "label": "", "area": 0.0, "df": 1.0}
	if lot != null and is_instance_valid(lot) and lot.has_method("room_at"):
		var rid: int = lot.room_at(Vector2(p.x, p.z))
		if rid > 0:
			var rec: Dictionary = lot.room_record(rid)
			if not rec.is_empty():
				var area := float(rec["cells"]) * CELL_AREA
				return {"key": "room:%d" % int(rec["min"]), "kind": "built", "label": "postavená místnost",
					"area": area, "df": daylight_factor(float(rec["glass_eff"]), area)}
	var z := Places.zone_at(p, annex)
	if z in HOUSE_ZONES:
		return _fixed("house", "house", Places.label(z))
	if z == "bathroom":
		return _fixed("bathroom", "bathroom", Places.label(z))
	if z == "annex_corridor":
		return _fixed("annex_corridor", "annex", Places.label(z))
	if z.begins_with("annex_room_"):
		var r := _fixed("annex_room", "annex", Places.label(z))
		r["key"] = z
		return r
	return {"key": "outside", "kind": "outside", "label": Places.label(z), "area": 0.0, "df": 1.0}


static func _fixed(fk: String, kind: String, lbl: String) -> Dictionary:
	var f: Dictionary = FIXED[fk]
	return {"key": fk, "kind": kind, "label": lbl, "area": float(f["area"]),
		"df": daylight_factor(float(f["glass"]), float(f["area"]))}


## Faktor denního světla 0..1 z efektivní plochy skla a plochy podlahy.
static func daylight_factor(glass_eff: float, area: float) -> float:
	if not is_finite(glass_eff) or not is_finite(area) or area <= 0.0:
		return 0.0
	return clampf(glass_eff / area / FULL_RATIO, 0.0, 1.0)


## Slunce 0..1 podle hodiny dne (desetinná hodina 0..24): východ 6:00, západ 20:00, vrchol ve 13:00.
static func sun(hour_f: float) -> float:
	if not is_finite(hour_f):
		return 0.0
	var h := fposmod(hour_f, 24.0)
	if h <= 6.0 or h >= 20.0:
		return 0.0
	return clampf(sin(PI * (h - 6.0) / 14.0), 0.0, 1.0)


## Denní světlo v regionu (0..1); away = −1 (neznámé, nepočítá se).
static func light(region: Dictionary, hour_f: float) -> float:
	var kind := String(region.get("kind", "outside"))
	if kind == "away":
		return -1.0
	if kind == "outside":
		return sun(hour_f)
	return clampf(float(region.get("df", 0.0)), 0.0, 1.0) * sun(hour_f)


## Slovní popis prosvětlení regionu (UI).
static func df_word(region: Dictionary) -> String:
	var kind := String(region.get("kind", "outside"))
	if kind == "outside":
		return "venku"
	if kind == "away":
		return ""
	var df := float(region.get("df", 0.0))
	if df >= 0.6:
		return "světlá"
	if df >= 0.3:
		return "středně světlá"
	if df > 0.05:
		return "tmavá"
	return "bez oken"


# ---------------------------------------------------------------- atmosféra (appeal) se stíněním zdí

## Zdroje atmosféry parcely: [{pos: Vector2, appeal: float, keys: Array[String]}]. keys = regiony, do kterých
## zdroj „vidí“ (věc: region jejího středu; okno: regiony po obou stranách). Počítá se jednou za tick.
static func appeal_sources(lot, annex: bool) -> Array:
	var out: Array = []
	if lot == null or not is_instance_valid(lot):
		return out
	for uid in lot.sorted_uids():
		var it: Dictionary = lot.items[uid]
		var a := float(Catalog.get_item(String(it["id"])).get("appeal", 0.0))
		if a == 0.0 or not is_finite(a):
			continue
		var c: Vector2 = lot.center_of(String(it["id"]), int(it["cx"]), int(it["cz"]), int(it["rot"]))
		out.append({"pos": c, "appeal": a, "keys": [String(region_at(Vector3(c.x, 0.0, c.y), annex, lot, false)["key"])]})
	for oid in lot.sorted_oids():
		var o: Dictionary = lot.openings[oid]
		var kind := String(o["kind"])
		var oa := float(LotGridS.OPENINGS[kind]["appeal"])
		if oa == 0.0 or not lot.walls.has(int(o["wid"])):
			continue
		var sp: Array = lot.opening_world(o)
		var a2: Vector2 = sp[0]
		var b2: Vector2 = sp[1]
		var mid := (a2 + b2) * 0.5
		var nrm := (b2 - a2).normalized().orthogonal() * 0.15
		var keys: Array = []
		for q in [mid + nrm, mid - nrm]:
			var k := String(region_at(Vector3(q.x, 0.0, q.y), annex, lot, false)["key"])
			if not keys.has(k):
				keys.append(k)
		out.append({"pos": mid, "appeal": oa, "keys": keys})
	# B5d: povrchy – plošně v celém svém regionu (podlaha a stěny jsou všude v místnosti), plíseň sráží.
	if lot.get("finishes") != null and not (lot.finishes as Dictionary).is_empty():
		var fm := finish_map(lot, annex)
		var fkeys: Array = fm.keys()
		fkeys.sort()
		for k2 in fkeys:
			var rec: Dictionary = fm[k2]
			var mould := false
			for surface in rec:
				if SurfaceFinish.damp_band(float(rec[surface]["damp"])) >= 2:
					mould = true
			var fa := SurfaceFinish.appeal(String(rec["floor"]["id"]) if rec.has("floor") else "",
				String(rec["wall"]["id"]) if rec.has("wall") else "", mould)
			if fa != 0.0:
				out.append({"pos": Vector2.ZERO, "appeal": fa, "keys": [String(k2)], "flat": true})
	return out


## Atmosféra v bodě p regionu key: stejné vážení vzdáleností jako LotGrid.appeal_at, ale jen zdroje, které do
## regionu vidí. Výsledek ±cap.
static func appeal_in(sources: Array, p: Vector2, key: String, near: float = LotGridS.APPEAL_NEAR, far: float = LotGridS.APPEAL_FAR, cap: float = LotGridS.APPEAL_CAP) -> float:
	if key == "away" or not is_finite(p.x) or not is_finite(p.y):
		return 0.0
	var s := 0.0
	for src in sources:
		if not (src["keys"] as Array).has(key):
			continue
		var d := p.distance_to(src["pos"] as Vector2)
		var w := 1.0 if d <= near or bool(src.get("flat", false)) else clampf((far - d) / (far - near), 0.0, 1.0)
		s += float(src["appeal"]) * w
	return clampf(s, -cap, cap)


# ---------------------------------------------------------------- hodinový účinek

## Čistá funkce: jedna herní hodina postavy. state = {"dark_h": int} (série hodin v šeru za dne), light = světlo
## v jejím regionu (−1 = mimo parcelu), sun_v = slunce v té hodině, awake = bdí, burden = depresivní zátěž.
## Vrací {"state": nový stav, "moodlet": {} nebo {id, label, emo, strength, duration}, "burden": změna zátěže}.
static func hour_effect(state: Dictionary, light_v: float, sun_v: float, awake: bool, burden: float) -> Dictionary:
	var dark_h := clampi(int(state.get("dark_h", 0)), 0, 24)
	var res := {"state": {"dark_h": dark_h}, "moodlet": {}, "burden": 0.0}
	# Noc: série „celý den v šeru“ patří jednomu dni – přes noc se nuluje (audit Gemini 5. 12.: ráno by postava
	# dostala šero už po první hodině). Zdřímnutí přes den sérii nemění.
	if not is_finite(sun_v) or sun_v < SUN_DAY:
		res["state"] = {"dark_h": 0}
		return res
	if not awake or not is_finite(light_v) or light_v < 0.0:
		return res
	var mult := EPISODE_MULT if is_finite(burden) and burden >= EPISODE_BURDEN else 1.0
	if light_v >= BRIGHT:
		res["state"] = {"dark_h": 0}
		res["moodlet"] = _moodlet("denni_svetlo", 1.5, 75.0)
		if is_finite(burden) and burden > BASE_BURDEN:
			res["burden"] = -minf(BURDEN_RELIEF * mult, burden - BASE_BURDEN)
	elif light_v < DARK:
		dark_h = mini(dark_h + 1, 24)
		res["state"] = {"dark_h": dark_h}
		if dark_h >= DARK_HOURS_MOODLET:
			res["moodlet"] = _moodlet("bez_svetla", -(1.5 + 0.5 * float(mini(dark_h - DARK_HOURS_MOODLET, 3))), 90.0)
			res["burden"] = BURDEN_DARK * mult
	else:
		res["state"] = {"dark_h": maxi(dark_h - 1, 0)}
	return res


## Natěsnání: moodlet, nebo {}. Jen uzavřené regiony (ne venku) s plochou.
static func crowd_effect(region: Dictionary, people: int) -> Dictionary:
	var kind := String(region.get("kind", "outside"))
	var area := float(region.get("area", 0.0))
	if kind == "outside" or kind == "away" or area <= 0.0 or people < 2:
		return {}
	var per := area / float(people)
	# Dva lidé: jen v opravdu stísněném kumbálu (< 1,5 m² na osobu); od tří lidí pod 3 m² na osobu.
	if per >= (CROWD_M2 if people >= CROWD_MIN else CROWD_M2_PAIR):
		return {}
	return _moodlet("natlaceni", -minf(1.5 + (CROWD_M2 - per), 3.5), 75.0)


static func _moodlet(id: String, strength: float, duration: float) -> Dictionary:
	var m: Dictionary = MOODLETS[id]
	return {"id": id, "label": String(m["label"]), "emo": String(m["emo"]), "strength": strength, "duration": duration}


## Text pro UI (režim nákupu): „obývák · dům 100 m² · středně světlá · atmosféra +3“.
static func describe(region: Dictionary, appeal: float) -> String:
	var kind := String(region.get("kind", "outside"))
	if kind == "away":
		return ""
	var parts: Array = []
	var lbl := String(region.get("label", ""))
	if kind == "house":
		parts.append(("%s (otevřený dům)" % lbl) if lbl != "" else "dům")
	elif lbl != "":
		parts.append(lbl)
	var area := float(region.get("area", 0.0))
	if kind != "outside" and area > 0.0:
		parts.append("%s m²" % str(snappedf(area, 0.5 if area < 20.0 else 1.0)).trim_suffix(".0"))
	parts.append(df_word(region))
	var fd := SurfaceFinish.describe(String(region.get("floor", "")), String(region.get("wall", "")),
		int((region.get("fin", {}) as Dictionary).get("band", 0)))
	if fd != "":
		parts.append(fd)
	parts.append("atmosféra %+d" % int(round(appeal)))
	return " · ".join(parts)
