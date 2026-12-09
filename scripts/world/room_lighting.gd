extends RefCounted
## RoomLighting – umělé světlo v místnostech (B5c, 7. 12. 2026).
##
## Proč: B5b dal domu denní světlo, ale večer byly všechny místnosti stejné – postavená místnost bez jediné
## lampy svítila jako obývák a dům měl proud, i když ho exekuce odpojila. Tady se z koupených svítidel spočítá
## osvětlenost (lx) regionu, rozhodne se, které lampy svítí, kolik to stojí a jak večer v daném světle působí.
##
## Model (čisté funkce, deterministické, bez stavu – stav drží main._room_state):
##   * Svítidlo v katalogu (buy_catalog.gd, light = true) má lm (světelný tok), watt (příkon), kelvin (teplota
##     barvy) a lamp: "shade" (stínidlo, měkké), "bare" (holá žárovka, oslňuje), "cool" (studené LED).
##   * Osvětlenost regionu E = Σ lm × UF / plocha. UF 0,55 = činitel využití malé místnosti se světlými stěnami
##     (hrubý odhad – pro hru stačí). Počítají se jen lampy v TÉŽE místnosti; zdi stíní stejně jako u atmosféry.
##   * Pevný dům a přístavba mají stropní světla (WorldBuilder) → pevné hodnoty FIXED_LUX.
##   * Bez proudu (HouseholdBills.power_off – dluh za energii) nesvítí nic, ani stropní světla.
##   * Spínání (lit_regions): lampy v regionu svítí, když je venku šero (slunce < LAMP_SUN) a v regionu je aspoň
##     jedna bdící postava. Spící postava ani prázdná místnost lampu nerozsvítí. („Zapomenutá světla“ zatím ne.)
##   * Umělé světlo NENAHRAZUJE denní (100–300 lx vs. tisíce venku): na „Denní světlo“ z RoomAtmosphere nemá vliv.
##
## Večerní účinek (evening_effect): jen bdící postava na parcele, když je venku šero (slunce < RA.SUN_DAY):
##   * E < DARK_LUX dvě a více hodin po sobě → „Večer potmě“ (při odpojeném proudu silnější „Bez proudu“);
##   * převládá holá žárovka → „Holá žárovka“ (oslňuje, ponuré);
##   * převládá teplé světlo koupených lamp v rozumné hladině → „Útulné večerní světlo“.
## Účinky jsou mírné (−0,5 až −2,5, +1) a nikdy nesahají na depresivní zátěž – tma večer není trest, jen nálada.
##
## B5d (9. 12. 2026): odrazivost stěn regionu (region["refl"], SurfaceFinish) násobí celou osvětlenost – tmavě
## modrá stěna spolkne asi třetinu světla, bílá malba trochu přidá. Bez povrchu = výchozí omítka (beze změny).
##
## Spotřeba (usage_minutes): svítící koupené lampy přidávají vážené minuty do HouseholdBills.note_usage("light").
## Stará žárovka 60 W stojí znatelně, LED lampa 13 W skoro nic. Stropní světla domu jsou v paušálu ENERGY_BASE.

const RA := preload("res://scripts/world/room_atmosphere.gd")
const Catalog := preload("res://scripts/world/buy_catalog.gd")
const SurfaceFinish := preload("res://scripts/world/surface_finish.gd")

const UF := 0.55
## Pevné regiony (stropní světla WorldBuilderu): orientační osvětlenost, když svítí.
const FIXED_LUX := {"house": 120.0, "bathroom": 200.0, "annex_corridor": 80.0, "annex_room": 100.0}
## Lampy se rozsvítí, když slunce klesne pod tuto hodnotu (≈ hodinu a půl před západem).
const LAMP_SUN := 0.25
## Pod tolik luxů je večer „potmě“ (orientace ano, čtení a vaření ne).
const DARK_LUX := 25.0
## Útulné světlo: teplé (≤ WARM_K) z koupených lamp v rozmezí COZY_MIN..COZY_MAX lx.
const COZY_MIN := 30.0
const COZY_MAX := 400.0
const WARM_K := 3000
## Podíl osvětlenosti, od kterého daný druh světla „převládá“.
const DOMINANT := 0.5
## Kolik hodin večer potmě, než vznikne moodlet.
const EVE_DARK_HOURS := 2
## Vážené minuty spotřeby za minutu svícení na každých 100 W (HouseholdBills: 60 vážených minut = ENERGY_PER_HOUR kr).
## (Audit Gemini 7. 12.: 0,25 bylo na chudou domácnost moc – žárovka 5 h denně ~158 kr týdně; teď ~95 kr.)
const USAGE_PER_100W := 0.15
## Nejvýš tolik uid lamp v síťovém paketu (= LotGrid.MAX_ITEMS).
const MAX_LAMP_UIDS := 64
const LAMP_KINDS := ["shade", "bare", "cool"]

const MOODLETS := {
	"vecer_potme": {"label": "Večer potmě", "emo": "nesvuj"},
	"bez_proudu": {"label": "Bez proudu – večer potmě", "emo": "nesvuj"},
	"hola_zarovka": {"label": "Holá žárovka svítí do očí", "emo": "nesvuj"},
	"utulne_svetlo": {"label": "Útulné večerní světlo", "emo": "stastny"},
}


## Barva světla z teploty (K), přibližná křivka černého tělesa normalizovaná na nejjasnější složku.
static func kelvin_color(k: float) -> Color:
	if not is_finite(k):
		k = 2700.0
	var t := clampf(k, 1000.0, 12000.0) / 100.0
	var r := 255.0
	var g := 0.0
	var b := 255.0
	if t <= 66.0:
		g = 99.4708025861 * log(t) - 161.1195681661
		b = 0.0 if t <= 19.0 else 138.5177312231 * log(t - 10.0) - 305.0447927307
	else:
		r = 329.698727446 * pow(t - 60.0, -0.1332047592)
		g = 288.1221695283 * pow(t - 60.0, -0.0755148492)
	var c := Color(clampf(r, 0.0, 255.0) / 255.0, clampf(g, 0.0, 255.0) / 255.0, clampf(b, 0.0, 255.0) / 255.0)
	var m := maxf(c.r, maxf(c.g, c.b))
	return Color(c.r / m, c.g / m, c.b / m) if m > 0.0 else Color(1, 1, 1)


## Parametry svítidla z katalogu, nebo {} (není svítidlo / poškozená data).
static func spec(id: String) -> Dictionary:
	var it := Catalog.get_item(id)
	if it.is_empty() or not bool(it.get("light", false)):
		return {}
	var lm := float(it.get("lm", 0.0))
	var watt := float(it.get("watt", 0.0))
	var kel := float(it.get("kelvin", 2700.0))
	if not is_finite(lm) or not is_finite(watt) or not is_finite(kel) or lm <= 0.0 or watt <= 0.0:
		return {}
	var kind := String(it.get("lamp", "shade"))
	if not LAMP_KINDS.has(kind):
		kind = "shade"
	return {"lm": lm, "watt": watt, "kelvin": kel, "kind": kind}


## Svítidla na parcele: [{uid, id, pos: Vector2, key, lm, watt, kelvin, kind}] seřazená podle uid.
static func lamps(lot, annex: bool) -> Array:
	var out: Array = []
	if lot == null or not is_instance_valid(lot):
		return out
	for uid in lot.sorted_uids():
		var it: Dictionary = lot.items[uid]
		var id := String(it["id"])
		var sp := spec(id)
		if sp.is_empty():
			continue
		var c: Vector2 = lot.center_of(id, int(it["cx"]), int(it["cz"]), int(it["rot"]))
		var reg: Dictionary = RA.region_at(Vector3(c.x, 0.0, c.y), annex, lot, false)
		var rec := sp.duplicate()
		rec["uid"] = int(uid)
		rec["id"] = id
		rec["pos"] = c
		rec["key"] = String(reg["key"])
		out.append(rec)
	return out


## Které regiony mají rozsvíceno: {key: true}. occupied = {key: true} regiony s bdící postavou na parcele.
## Venku a mimo parcelu se nesvítí (lampa na zahradě je dekorace – venkovní osvětlení zatím neřešíme).
static func lit_regions(occupied: Dictionary, sun_v: float, powered: bool) -> Dictionary:
	var out := {}
	if not powered or not is_finite(sun_v) or sun_v >= LAMP_SUN:
		return out
	for k in occupied:
		var key := String(k)
		if key == "outside" or key == "away" or key == "":
			continue
		out[key] = true
	return out


## Osvětlenost regionu: {lux, lamp_lux, warm, bare, cool} (warm/bare/cool = podíl na lux 0..1).
## lit = v regionu se svítí (lit_regions), powered = domácnost má proud.
static func illuminance(region: Dictionary, lamp_list: Array, lit: bool, powered: bool) -> Dictionary:
	var res := {"lux": 0.0, "lamp_lux": 0.0, "warm": 0.0, "bare": 0.0, "cool": 0.0}
	var kind := String(region.get("kind", "outside"))
	if not powered or not lit or kind == "outside" or kind == "away":
		return res
	var key := String(region.get("key", ""))
	var area := float(region.get("area", 0.0))
	var fixed := 0.0
	if kind == "house" or kind == "bathroom":
		fixed = float(FIXED_LUX.get(key, 0.0))
	elif kind == "annex":
		fixed = float(FIXED_LUX["annex_room"] if key.begins_with("annex_room") else FIXED_LUX.get(key, 0.0))
	var lamp_lux := 0.0
	var warm := 0.0
	var bare := 0.0
	var cool := 0.0
	if is_finite(area) and area > 0.0:
		for l in lamp_list:
			if String(l.get("key", "")) != key:
				continue
			var e := float(l["lm"]) * UF / area
			lamp_lux += e
			match String(l["kind"]):
				"bare":
					bare += e
				"cool":
					cool += e
				_:
					if float(l["kelvin"]) <= float(WARM_K):
						warm += e
					else:
						cool += e
	# B5d: odrazivost stěn mění činitel využití (stropní světla i lampy stejně, podíly druhů se nemění).
	var mult := SurfaceFinish.light_mult(float(region.get("refl", SurfaceFinish.DEFAULT_REFL)))
	fixed *= mult
	lamp_lux *= mult
	warm *= mult
	bare *= mult
	cool *= mult
	var lux := fixed + lamp_lux
	res["lux"] = lux
	res["lamp_lux"] = lamp_lux
	if lux > 0.0:
		res["warm"] = warm / lux
		res["bare"] = bare / lux
		res["cool"] = cool / lux
	return res


## Čistá funkce: jedna herní hodina večerního světla postavy. state = {"eve_h": int}.
## Vrací {"state": {"eve_h"}, "moodlet": {} nebo {id, label, emo, strength, duration}}.
static func evening_effect(state: Dictionary, region: Dictionary, illum: Dictionary, sun_v: float, awake: bool, powered: bool) -> Dictionary:
	var eve_h := clampi(int(state.get("eve_h", 0)) if typeof(state.get("eve_h", 0)) in [TYPE_INT, TYPE_FLOAT] else 0, 0, 24)
	var res := {"state": {"eve_h": eve_h}, "moodlet": {}}
	# Den: večerní série končí (denní světlo řeší RoomAtmosphere.hour_effect).
	if not is_finite(sun_v) or sun_v >= RA.SUN_DAY:
		res["state"] = {"eve_h": 0}
		return res
	var kind := String(region.get("kind", "outside"))
	if not awake or kind == "away" or kind == "outside":
		return res
	var lux := float(illum.get("lux", 0.0))
	if not is_finite(lux):
		lux = 0.0
	if lux < DARK_LUX:
		eve_h = mini(eve_h + 1, 24)
		res["state"] = {"eve_h": eve_h}
		if eve_h >= EVE_DARK_HOURS:
			if powered:
				res["moodlet"] = _moodlet("vecer_potme", -(1.0 + 0.25 * float(mini(eve_h - EVE_DARK_HOURS, 2))), 90.0)
			else:
				res["moodlet"] = _moodlet("bez_proudu", -(2.0 + 0.25 * float(mini(eve_h - EVE_DARK_HOURS, 2))), 120.0)
		return res
	res["state"] = {"eve_h": 0}
	if float(illum.get("bare", 0.0)) >= DOMINANT:
		# Mírné (−0,5): levná žárovka je past „levné teď, drahé potom“, ne druhý trest za chudobu (audit Gemini 7. 12.).
		res["moodlet"] = _moodlet("hola_zarovka", -0.5, 75.0)
	elif float(illum.get("warm", 0.0)) >= DOMINANT and lux >= COZY_MIN and lux <= COZY_MAX:
		res["moodlet"] = _moodlet("utulne_svetlo", 1.0, 75.0)
	return res


## Vážené minuty spotřeby koupených lamp, které svítí, za `minutes` herních minut.
static func usage_minutes(lamp_list: Array, lit: Dictionary, minutes: float) -> float:
	if not is_finite(minutes) or minutes <= 0.0:
		return 0.0
	var w := 0.0
	for l in lamp_list:
		if lit.has(String(l.get("key", ""))):
			w += float(l["watt"])
	return w / 100.0 * USAGE_PER_100W * minutes


## Slovo pro UI (režim nákupu): jak je v regionu večer.
static func evening_word(region: Dictionary, illum: Dictionary, powered: bool) -> String:
	var kind := String(region.get("kind", "outside"))
	if kind == "outside" or kind == "away":
		return ""
	if not powered:
		return "večer bez proudu"
	var lux := float(illum.get("lux", 0.0))
	if lux < DARK_LUX:
		return "večer potmě"
	if float(illum.get("bare", 0.0)) >= DOMINANT:
		return "večer holá žárovka (~%d lx)" % int(round(lux))
	if float(illum.get("warm", 0.0)) >= DOMINANT and lux <= COZY_MAX:
		return "večer útulně (~%d lx)" % int(round(lux))
	return "večer ~%d lx" % int(round(lux))


static func _moodlet(id: String, strength: float, duration: float) -> Dictionary:
	var m: Dictionary = MOODLETS[id]
	return {"id": id, "label": String(m["label"]), "emo": String(m["emo"]), "strength": strength, "duration": duration}
