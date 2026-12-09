extends RefCounted
## SurfaceFinish – podlahy a povrchy stěn (B5d, 9. 12. 2026). ČISTÁ DATA A FUNKCE, žádné uzly, žádný stav.
##
## Proč: byt byl dosud jen nábytek na holé podlaze. Ale to, po čem člověk chodí a na co se dívá, dělá
## domov stejně jako gauč: dubová prkna vs. odřené linoleum, bílá malba vs. tmavě modrá stěna, která
## „spolkne“ světlo lampy. A levná volba má cenu později – koberec nebo papírová tapeta v koupelně bez
## okna zvlhne a zplesniví a plíseň sama nezmizí.
##
## Povrch se kupuje pro celý REGION (místnost z RoomAtmosphere: postavená místnost, otevřený dům, koupelna,
## pokoj v přístavbě). LotGrid ukládá jen kotvu (buňku), druh a id; region kotvy se určuje při použití.
## Účinky (všechny mírné, nikdy na depresivní zátěž přímo):
##   * atmosféra regionu (plošně, jen v té místnosti) = appeal podlahy + appeal stěn, plíseň MOULD_APPEAL;
##   * odrazivost stěn ρ (výchozí omítka DEFAULT_REFL) mění osvětlenost od lamp (činitel využití)
##     a mírně i denní světlo (vnitřně odražená složka) – tmavá stěna je útulná, ale místnost potřebuje víc světla;
##   * vlhkost: v mokrém regionu (koupelna, místnost se sprchou) povrch vlhne rychlostí `damp` (0 = odolný),
##     okno (větrání) zpomaluje; damp ≥ 1 = plíseň (sama nezmizí, jen výměna povrchu); suchý region vysychá,
##     dokud plíseň nevznikla;
##   * čerstvě předělaná místnost (FRESH_MINUTES) dá krátkou dobrou náladu.
## Ceny jsou herní (fiktivní ceník, docs/world-building.md), řádově odpovídají materiálu + práci.

const SURFACES := ["floor", "wall"]
const SURFACE_NAMES := {"floor": "Podlaha", "wall": "Stěny"}

## Podlahy: per_m2 kr/m² plochy podlahy, appeal −3..3, damp = rychlost vlhnutí (0..1), refl = odrazivost podlahy
## (jen popis), pattern = procedurální textura (finish_visual.gd), color = základní barva, rough = drsnost.
const FLOORS := {
	"fl_linoleum": {"name": "Linoleum po babičce", "desc": "Odřené, ale vydrží všechno. I potopu.",
		"per_m2": 190, "appeal": 0, "damp": 0.1, "refl": 0.35, "pattern": "speckle", "color": "#9a9174", "rough": 0.55},
	"fl_laminate": {"name": "Laminát „dub“", "desc": "Dub jen na fotce. Ve vlhku se zvlní jak vlny.",
		"per_m2": 420, "appeal": 1, "damp": 0.7, "refl": 0.3, "pattern": "planks", "color": "#a37b52", "rough": 0.45},
	"fl_carpet": {"name": "Zátěžový koberec", "desc": "Tlumí kroky i hádky. Vlhko z koupelny nasaje jako houba.",
		"per_m2": 360, "appeal": 1, "damp": 1.0, "refl": 0.2, "pattern": "carpet", "color": "#6e6977", "rough": 0.97},
	"fl_tiles": {"name": "Keramická dlažba", "desc": "Studená ráno, věčná do koupelny.",
		"per_m2": 690, "appeal": 1, "damp": 0.0, "refl": 0.45, "pattern": "tiles", "color": "#c7c2b6", "rough": 0.3},
	"fl_oak": {"name": "Dubová prkna", "desc": "Skutečné dřevo. Vrže přesně tam, kde se chceš proplížit.",
		"per_m2": 1490, "appeal": 3, "damp": 0.6, "refl": 0.3, "pattern": "planks_wide", "color": "#8a5e38", "rough": 0.5},
}

## Stěny: per_m2 kr/m² plochy stěn, refl = odrazivost (0..1) – mění světlo místnosti.
const WALLS := {
	"wa_white": {"name": "Bílá malba", "desc": "Čistý začátek. Aspoň na stěnách.",
		"per_m2": 45, "appeal": 0, "damp": 0.25, "refl": 0.85, "pattern": "plaster", "color": "#ebe8e1", "rough": 0.92},
	"wa_ochre": {"name": "Teplý okr", "desc": "Barva podzimu a levného vína.",
		"per_m2": 65, "appeal": 1, "damp": 0.25, "refl": 0.6, "pattern": "plaster", "color": "#d3ad78", "rough": 0.9},
	"wa_dark": {"name": "Tmavě modrá", "desc": "Hluboká a klidná. Spolkne polovinu světla.",
		"per_m2": 75, "appeal": 1, "damp": 0.25, "refl": 0.2, "pattern": "plaster", "color": "#2c3a50", "rough": 0.88},
	"wa_paper": {"name": "Vinylová tapeta s květy", "desc": "Jak u tety v obýváku. V koupelně se odlepí a zčerná.",
		"per_m2": 160, "appeal": 1, "damp": 0.9, "refl": 0.55, "pattern": "floral", "color": "#c6b89e", "rough": 0.8},
	"wa_tiles": {"name": "Keramický obklad", "desc": "Do koupelny nebo kuchyně. Plíseň se tu nechytí.",
		"per_m2": 720, "appeal": 1, "damp": 0.0, "refl": 0.75, "pattern": "wall_tiles", "color": "#dde2e1", "rough": 0.25},
	"wa_wood": {"name": "Dřevěný obklad", "desc": "Chata v paneláku. Teplé, tmavší.",
		"per_m2": 890, "appeal": 2, "damp": 0.6, "refl": 0.3, "pattern": "boards", "color": "#7a5434", "rough": 0.6},
}

const PATTERNS := ["speckle", "planks", "planks_wide", "carpet", "tiles", "plaster", "floral", "wall_tiles", "boards"]

## Odrazivost stávající omítky (bez povrchu) – odpovídá předpokladu RoomLighting.UF 0,55 „světlé stěny“.
const DEFAULT_REFL := 0.7
## Výška stěny pro plochu (m) – shodná s LotGrid.WALL_HEIGHT (bez soklu ~0,1 m).
const WALL_H := 2.6
## Strop plochy pro cenu (m²) – největší region (otevřený dům ~100 m² podlahy, ~110 m² stěn) s rezervou.
## Používá se i jako strop vratky při obnově podvrženého savu.
const MAX_M2 := 250.0
## Plíseň a vlhkost.
const MOULD_AT := 1.0
const DAMP_BAND := 0.5
const DAMP_MAX := 1.2
## Vlhnutí za den v mokrém regionu při damp = 1 (koberec v koupelně bez okna → plíseň za 10 dní).
const DAMP_PER_DAY := 0.1
## Větraná místnost (okno) vlhne pomaleji.
const VENT_MULT := 0.6
## Suchý region vysychá (jen dokud není plíseň).
const DRY_PER_DAY := 0.05
const MOULD_APPEAL := -4.0
## Čerstvě předělaná místnost (herní minuty).
const FRESH_MINUTES := 2880.0

const MOODLETS := {
	"plisen": {"label": "Plíseň a zatuchlina", "emo": "nesvuj"},
	"vlhko": {"label": "Je tu cítit vlhko", "emo": "nesvuj"},
	"novy_pokoj": {"label": "Nově předělaný pokoj", "emo": "stastny"},
}


static func catalog(surface: String) -> Dictionary:
	if surface == "floor":
		return FLOORS
	if surface == "wall":
		return WALLS
	return {}


## Platný povrch daného druhu (typy se kontrolují – volá se i na data ze sítě a ze savu).
static func has(surface: Variant, id: Variant) -> bool:
	if typeof(surface) != TYPE_STRING or typeof(id) != TYPE_STRING:
		return false
	if String(id).length() > 32:
		return false
	return catalog(String(surface)).has(String(id))


## Druh povrchu podle id ("" = neznámé).
static func surface_of(id: String) -> String:
	if FLOORS.has(id):
		return "floor"
	if WALLS.has(id):
		return "wall"
	return ""


static func get_spec(id: String) -> Dictionary:
	if FLOORS.has(id):
		return FLOORS[id]
	return WALLS.get(id, {})


## Id povrchů druhu seřazená podle ceny (UI).
static func ids(surface: String) -> Array:
	var cat := catalog(surface)
	var out: Array = cat.keys()
	out.sort_custom(func(a, b): return int(cat[a]["per_m2"]) < int(cat[b]["per_m2"]) \
		or (int(cat[a]["per_m2"]) == int(cat[b]["per_m2"]) and String(a) < String(b)))
	return out


## Cena za plochu m2 (celé koruny, zaokrouhleno nahoru; plocha oříznuta 0..MAX_M2). Neplatné = −1.
static func price(id: String, m2: float) -> int:
	var sp := get_spec(id)
	if sp.is_empty() or not is_finite(m2):
		return -1
	return int(ceil(float(sp["per_m2"]) * clampf(m2, 0.0, MAX_M2)))


## Nejvyšší možná cena povrchu (strop vratky u obnovy savu).
static func max_price(id: String) -> int:
	return maxi(price(id, MAX_M2), 0)


## Odrazivost stěn regionu: povrch stěn nebo výchozí omítka.
static func wall_refl(wall_id: String) -> float:
	if WALLS.has(wall_id):
		return clampf(float(WALLS[wall_id]["refl"]), 0.0, 1.0)
	return DEFAULT_REFL


## Násobek osvětlenosti od svítidel podle odrazivosti stěn (činitel využití malé místnosti ~0,30 + 0,36 ρ,
## normováno na výchozí omítku → 1,0). Tmavě modrá ~0,70, bílá ~1,05.
static func light_mult(refl: float) -> float:
	if not is_finite(refl):
		refl = DEFAULT_REFL
	var r := clampf(refl, 0.0, 1.0)
	return (0.30 + 0.36 * r) / (0.30 + 0.36 * DEFAULT_REFL)


## Násobek faktoru denního světla (vnitřně odražená složka; menší vliv než u lamp). Tmavá ~0,84.
static func daylight_mult(refl: float) -> float:
	if not is_finite(refl):
		refl = DEFAULT_REFL
	var r := clampf(refl, 0.0, 1.0)
	return (0.75 + 0.36 * r) / (0.75 + 0.36 * DEFAULT_REFL)


## Plošná atmosféra regionu z jeho povrchů (floor_id/wall_id "" = žádný). mould = některý povrch plesniví.
static func appeal(floor_id: String, wall_id: String, mould: bool) -> float:
	var a := 0.0
	if FLOORS.has(floor_id):
		a += float(FLOORS[floor_id]["appeal"])
	if WALLS.has(wall_id):
		a += float(WALLS[wall_id]["appeal"])
	if mould:
		a += MOULD_APPEAL
	return a


## Jedna dávka vlhkosti: hours herních hodin. wet = mokrý region, vented = má okno. Vrací novou vlhkost.
## Plíseň (≥ MOULD_AT) nevysychá – sama nezmizí.
static func damp_step(damp: float, id: String, wet: bool, vented: bool, hours: float) -> float:
	if not is_finite(damp):
		damp = 0.0
	damp = clampf(damp, 0.0, DAMP_MAX)
	if not is_finite(hours) or hours <= 0.0:
		return damp
	var sp := get_spec(id)
	if sp.is_empty():
		return damp
	if wet:
		var rate := clampf(float(sp["damp"]), 0.0, 1.0) * DAMP_PER_DAY * (VENT_MULT if vented else 1.0)
		return clampf(damp + rate * hours / 24.0, 0.0, DAMP_MAX)
	if damp >= MOULD_AT:
		return damp
	return maxf(damp - DRY_PER_DAY * hours / 24.0, 0.0)


## Pásmo vlhkosti: 0 sucho, 1 vlhko, 2 plíseň (síť posílá snímek jen při změně pásma).
static func damp_band(damp: float) -> int:
	if not is_finite(damp):
		return 0
	if damp >= MOULD_AT:
		return 2
	if damp >= DAMP_BAND:
		return 1
	return 0


## Hodinový účinek povrchů na bdící postavu v regionu: moodlet nebo {}.
## info = {"mould": bool, "band": int, "fresh": bool} (z RoomAtmosphere.region_at → "fin").
static func hour_moodlet(info: Dictionary, awake: bool) -> Dictionary:
	if not awake or info.is_empty():
		return {}
	if bool(info.get("mould", false)):
		return _moodlet("plisen", -2.0, 90.0)
	if int(info.get("band", 0)) >= 1:
		return _moodlet("vlhko", -0.75, 75.0)
	if bool(info.get("fresh", false)):
		return _moodlet("novy_pokoj", 1.5, 75.0)
	return {}


static func _moodlet(id: String, strength: float, duration: float) -> Dictionary:
	var m: Dictionary = MOODLETS[id]
	return {"id": id, "label": String(m["label"]), "emo": String(m["emo"]), "strength": strength, "duration": duration}


## Text pro UI (režim nákupu): „podlaha Dubová prkna · stěny Tmavě modrá (méně světla) · vlhko“.
static func describe(floor_id: String, wall_id: String, band: int) -> String:
	var parts: Array = []
	if FLOORS.has(floor_id):
		parts.append("podlaha %s" % String(FLOORS[floor_id]["name"]))
	if WALLS.has(wall_id):
		var r := wall_refl(wall_id)
		var note := ""
		if r <= 0.35:
			note = " (polyká světlo)"
		elif r >= 0.8:
			note = " (rozjasní)"
		parts.append("stěny %s%s" % [String(WALLS[wall_id]["name"]), note])
	if band >= 2:
		# Cesta ven i bez peněz: stržení povrchu je zdarma (místnost se vrátí k omítce / původní podlaze).
		parts.append("plíseň (strhnout zdarma, nebo vyměnit)")
	elif band == 1:
		parts.append("vlhko")
	return " · ".join(parts)


## Kontrola konzistence katalogu (test + start). Prázdné pole = v pořádku.
static func validate() -> Array:
	var errs: Array = []
	for surface in SURFACES:
		var cat := catalog(surface)
		for id in cat:
			var sp: Dictionary = cat[id]
			if String(id).length() > 32 or not String(id).begins_with("fl_" if surface == "floor" else "wa_"):
				errs.append("%s: špatné id" % id)
			for k in ["name", "desc", "per_m2", "appeal", "damp", "refl", "pattern", "color", "rough"]:
				if not sp.has(k):
					errs.append("%s: chybí %s" % [id, k])
			if not errs.is_empty():
				continue
			if int(sp["per_m2"]) < 1 or int(sp["per_m2"]) > 5000:
				errs.append("%s: cena mimo 1..5000" % id)
			if int(sp["appeal"]) < -3 or int(sp["appeal"]) > 3:
				errs.append("%s: atmosféra mimo -3..3" % id)
			for k2 in ["damp", "refl", "rough"]:
				if float(sp[k2]) < 0.0 or float(sp[k2]) > 1.0:
					errs.append("%s: %s mimo 0..1" % [id, k2])
			if not PATTERNS.has(String(sp["pattern"])):
				errs.append("%s: neznámý vzor" % id)
			if not Color.html_is_valid(String(sp["color"])):
				errs.append("%s: neplatná barva" % id)
	for id in FLOORS:
		if WALLS.has(id):
			errs.append("%s: id ve dvou katalozích" % id)
	return errs
