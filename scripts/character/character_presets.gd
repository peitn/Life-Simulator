extends RefCounted
## C6c – neutrální předvolby, náhoda se zámky a šablony postavy (čistá logika bez UI).
##
## Zásady (zadání + review citlivosti):
##  - předvolby STAVBY mění jen kostru/svaly/tuk/ramena/pas – nikdy výšku, prsa, boky, rod, identitu ani jméno
##    (žádné „ženské“/„mužské“ tělo); předvolby OBLIČEJE mění jen obrys hlavy (šířka/výška hlavy, čelo,
##    čelist, brada, lícní kosti, tváře) – nikdy nos, oči, víčka, rty ani kůži, protože právě tyto rysy
##    se v jiných hrách svazují s „rasou“; žádná předvolba se nejmenuje po etniku, národu ani pohlaví;
##  - náhoda používá CharacterRandomizer (vzhled nezávislý na identitě a jménu) a NIKDY nelosuje soukromé
##    „mind“ (predispozice, traumata): ty se vždy převezmou z konceptu;
##  - šablona „Jen vzhled“ obsahuje jen veřejné vzhledové skupiny (žádné jméno, identitu, orientaci, příběh
##    ani duševní zdraví); „Celá postava“ je výslovná volba hráče a „mind“ obsahuje jen, když nastavení obsahu
##    témata duševního zdraví nevypíná. Interní uid se nikdy neexportuje (nahradí ho nulový zástupce);
##  - import vždy projde kodekem (limity → CRC → JSON → migrace → validátor v opravném režimu s nastavením
##    obsahu) a do konceptu se sloučí jen skupiny vybraného rozsahu; uid a verze konceptu zůstávají.

const Schema := preload("res://scripts/character/character_schema.gd")
const Randomizer := preload("res://scripts/character/character_randomizer.gd")
const Codec := preload("res://scripts/character/character_codec.gd")
const Validator := preload("res://scripts/character/character_validator.gd")

## Veřejné vzhledové skupiny (rozsah „Jen vzhled“).
const LOOK_GROUPS := ["body", "face", "skin", "hair", "eyes", "makeup", "aids", "clothing", "voice"]
## Skupiny, které hráč může zamknout při náhodě (pořadí = pořadí v UI).
const LOCK_GROUPS := {
	"body": "Tělo", "face": "Obličej", "skin": "Kůže", "hair": "Vlasy", "eyes": "Oči", "makeup": "Líčení",
	"aids": "Brýle a pomůcky", "clothing": "Oblečení", "voice": "Hlas", "identity": "Identita a jméno",
	"personality": "Povaha", "story": "Příběh",
}
## Jednotlivá pole, která jde zamknout samostatně (cesty randomizéru).
const LOCK_FIELDS := {
	"body.age": "Věk", "body.height_cm": "Výška", "skin.tone": "Odstín kůže", "hair.style": "Účes",
	"identity.name": "Jméno a příjmení", "identity.grammar": "Gramatický rod", "identity.gender_identity": "Genderová identita",
}
## „identity.name“ je zástupná cesta pro obě jména.
const NAME_PATHS := ["identity.first_name", "identity.last_name"]
## Nulový zástupce uid v šablonách (skutečné interní ID se nesdílí).
const TEMPLATE_UID := "00000000000000000000000000000000"

const BODY_FIELDS := ["frame", "muscle", "body_fat", "shoulders", "waist"]
const BODY_PRESETS := {
	"prumerna": {"label": "Průměrná stavba", "values": {"frame": 0.5, "muscle": 0.35, "body_fat": 0.3, "shoulders": 0.5, "waist": 0.5}},
	"drobna": {"label": "Drobná stavba", "values": {"frame": 0.25, "muscle": 0.25, "body_fat": 0.2, "shoulders": 0.38, "waist": 0.38}},
	"stihla": {"label": "Velmi štíhlá", "values": {"frame": 0.4, "muscle": 0.2, "body_fat": 0.1, "shoulders": 0.45, "waist": 0.32}},
	"atleticka": {"label": "Atletická", "values": {"frame": 0.55, "muscle": 0.78, "body_fat": 0.16, "shoulders": 0.65, "waist": 0.38}},
	"statna": {"label": "Statná, široká kostra", "values": {"frame": 0.78, "muscle": 0.45, "body_fat": 0.4, "shoulders": 0.66, "waist": 0.6}},
	"plnejsi": {"label": "Plnější postava", "values": {"frame": 0.55, "muscle": 0.3, "body_fat": 0.72, "shoulders": 0.52, "waist": 0.72}},
	"silna": {"label": "Silná a plnější", "values": {"frame": 0.7, "muscle": 0.7, "body_fat": 0.55, "shoulders": 0.68, "waist": 0.62}},
}
const FACE_FIELDS := ["head_width", "head_height", "forehead_slope", "jaw_width", "jaw_angle", "chin_length", "chin_width",
	"cheekbones", "cheeks_fullness"]
const FACE_PRESETS := {
	"neutralni": {"label": "Neutrální obrys", "values": {}},
	"ovalny": {"label": "Oválný", "values": {"head_width": -0.1, "head_height": 0.15, "jaw_width": -0.15, "jaw_angle": -0.1,
		"chin_length": 0.1, "chin_width": -0.1, "cheekbones": 0.1}},
	"kulaty": {"label": "Kulatý, plné tváře", "values": {"head_width": 0.35, "head_height": -0.2, "jaw_width": 0.1, "jaw_angle": -0.35,
		"chin_length": -0.2, "chin_width": 0.15, "cheeks_fullness": 0.45}},
	"hranaty": {"label": "Hranatý, výrazná čelist", "values": {"head_width": 0.25, "jaw_width": 0.45, "jaw_angle": 0.45,
		"chin_width": 0.35, "cheekbones": 0.15, "cheeks_fullness": -0.1}},
	"podlouhly": {"label": "Podlouhlý", "values": {"head_width": -0.3, "head_height": 0.4, "jaw_width": -0.1, "chin_length": 0.35,
		"chin_width": -0.15, "cheeks_fullness": -0.2}},
	"srdcovity": {"label": "Srdcovitý", "values": {"head_width": 0.1, "head_height": 0.05, "jaw_width": -0.35, "jaw_angle": -0.15,
		"chin_length": 0.05, "chin_width": -0.4, "cheekbones": 0.4}},
	"kostnaty": {"label": "Výrazné lícní kosti, propadlé tváře", "values": {"forehead_slope": 0.1, "jaw_angle": 0.25,
		"cheekbones": 0.6, "cheeks_fullness": -0.45}},
}


## Nový koncept s předvolbou stavby (ostatní pole beze změny). {} = neznámá předvolba.
static func apply_body_preset(draft: Dictionary, id: String) -> Dictionary:
	if not BODY_PRESETS.has(id) or not (draft.get("body") is Dictionary):
		return {}
	var d := draft.duplicate(true)
	var vals: Dictionary = BODY_PRESETS[id]["values"]
	for k in BODY_FIELDS:
		d["body"][k] = float(vals[k])
	return d


## Nový koncept s předvolbou obrysu obličeje (nevyjmenovaná pole obrysu → 0, zbytek obličeje beze změny).
static func apply_face_preset(draft: Dictionary, id: String) -> Dictionary:
	if not FACE_PRESETS.has(id) or not (draft.get("face") is Dictionary):
		return {}
	var d := draft.duplicate(true)
	var vals: Dictionary = FACE_PRESETS[id]["values"]
	for k in FACE_FIELDS:
		d["face"][k] = float(vals.get(k, 0.0))
	return d


## Rozbalí zámky z UI na cesty randomizéru; vždy přidá chráněné skupiny a soukromé „mind“.
static func expand_locks(locks: Array, protected_groups: Array = []) -> Array:
	var out: Array = []
	for lk in locks:
		var p := String(lk)
		if p == "identity.name":
			for n in NAME_PATHS:
				if not out.has(n):
					out.append(n)
		elif (LOCK_GROUPS.has(p) or LOCK_FIELDS.has(p)) and not out.has(p):
			out.append(p)
	for g in protected_groups + ["mind"]:
		if not out.has(String(g)):
			out.append(String(g))
	return out


## Náhodná postava se zámky. Vrací nový koncept (uid a verze z `draft`), nikdy nemění „mind“.
## look_only = zamknout vše mimo vzhled (identita, povaha, příběh zůstanou).
static func randomize(draft: Dictionary, locks: Array, seed_value: int, protected_groups: Array = [], look_only := false) -> Dictionary:
	var all_locks := locks.duplicate()
	if look_only:
		for g in ["identity", "personality", "story"]:
			if not all_locks.has(g):
				all_locks.append(g)
	var paths := expand_locks(all_locks, protected_groups)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var d: Dictionary = Randomizer.generate(rng, draft, paths, {"include_mind": false})
	# Kanonická podoba (kvantizace 0,001, chybějící novější pole jako clothing.*.designs): stejná postava na všech
	# peerech a v kódu/souboru. Opravný režim s „full“ nemění mind (ten je stejně převzatý z konceptu).
	var canon: Dictionary = Validator.validate(d, {"mode": "repair", "mental_health": "full"})
	if bool(canon.get("ok", false)):
		d = canon["data"]
	d["uid"] = draft.get("uid", d["uid"])
	d["v"] = draft.get("v", d["v"])
	if draft.get("mind") is Dictionary:
		d["mind"] = (draft["mind"] as Dictionary).duplicate(true)
	# Randomizér zná jen pole, která sám losuje; soukromé údaje mimo jeho rozsah (sexualita v identitě)
	# se při nezamčené identitě vrátí na výchozí – při zamčené identitě zůstanou celé (skupinový zámek).
	return d


## Šablona k uložení/sdílení. scope "look" | "full"; mh = režim témat duševního zdraví.
## include_mind: „mind“ (predispozice, traumata) jen na výslovnou zvláštní volbu hráče – ani „Celá postava“
## ho bez ní neobsahuje (audit Gemini 30. 11.: citlivý profil by se jinak sdílel nechtěně).
static func export_template(draft: Dictionary, scope: String, mh: String, include_mind := false) -> Dictionary:
	var d: Dictionary = Schema.defaults()
	d["v"] = Schema.VERSION
	d["uid"] = TEMPLATE_UID
	var groups: Array = LOOK_GROUPS if scope != "full" else d.keys()
	for g in groups:
		if g == "v" or g == "uid":
			continue
		if g == "mind" and (mh == "off" or not include_mind):
			continue   # vypnutá témata / bez výslovné volby: soukromé „mind“ se do šablony nedává
		if draft.get(g) is Dictionary:
			d[g] = (draft[g] as Dictionary).duplicate(true)
	return d


## Sloučí ověřená data šablony do konceptu. Vrací nový koncept nebo {} (nic k převzetí).
## include_mind: „mind“ ze šablony se převezme jen na výslovnou volbu (jinak zůstane mind konceptu).
static func merge_template(draft: Dictionary, data: Dictionary, scope: String, protected_groups: Array = [], include_mind := false) -> Dictionary:
	if data.is_empty():
		return {}
	var d := draft.duplicate(true)
	var groups: Array = LOOK_GROUPS.duplicate()
	if scope == "full":
		for g in Schema.GROUPS:
			if not groups.has(g):
				groups.append(g)
	for g in groups:
		if protected_groups.has(g) or not (data.get(g) is Dictionary) or (g == "mind" and not include_mind):
			continue
		d[g] = (data[g] as Dictionary).duplicate(true)
	return d


## Validace importu (soubor/kód) s nastavením obsahu – vždy opravný režim (cizí data se ořežou, neodmítají).
static func import_opts(mh: String) -> Dictionary:
	return {"mode": "repair", "mental_health": mh}


static func decode(code: String, mh: String) -> Dictionary:
	return Codec.decode_code(code, import_opts(mh))


static func load_template_file(path: String, mh: String) -> Dictionary:
	if not path.begins_with(Codec.DIR) or path.get_file() != path.substr(Codec.DIR.length()) or not path.ends_with(".json"):
		return {"ok": false, "errors": PackedStringArray(["šablona musí být ve složce šablon"]), "data": {}}
	return Codec.load_file(path, import_opts(mh))


## Název souboru šablony z textu hráče (bez diakritiky a nebezpečných znaků). "" = nepoužitelný.
static func template_file_name(raw: String) -> String:
	var s := ""
	var src := raw.strip_edges().to_lower()
	const MAP := {"á": "a", "č": "c", "ď": "d", "é": "e", "ě": "e", "í": "i", "ň": "n", "ó": "o", "ř": "r", "š": "s",
		"ť": "t", "ú": "u", "ů": "u", "ý": "y", "ž": "z"}
	for ch in src:
		if MAP.has(ch):
			s += MAP[ch]
		elif (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			s += ch
		elif ch in " -_." and not s.ends_with("_"):
			s += "_"
	s = s.strip_edges().trim_prefix("_").trim_suffix("_")
	if s.length() > 40:
		s = s.substr(0, 40)
	return "" if s == "" else s + ".json"


## Seznam uložených šablon (cesty), seřazený.
static func template_files() -> Array:
	var out: Array = []
	var da := DirAccess.open(Codec.DIR)
	if da == null:
		return out
	for f in da.get_files():
		if f.ends_with(".json"):
			out.append(Codec.DIR + f)
	out.sort()
	return out
