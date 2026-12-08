extends RefCounted
## OutfitSituation (C5-fin, 30. 11. 2026) – které z pěti oblečení postava ve hře právě nosí.
##
## CharacterData.clothing drží pět kompletních sad (běžné / pracovní / společenské / na spaní / sport) a
## výchozí `active` z editoru. Tady se jen rozhoduje, KTERÁ sada je na postavě teď – data postavy se nikdy
## nemění (převlečení není úprava postavy, nepočítá se do revize a nejde přes editor).
##
## Pravidla (autorita: server / offline hra; klient jen zobrazuje replikovanou kategorii):
##  - silné situace: spánek v posteli → „na spaní“, cvičení → „sport“, odchod na pracovní směnu → „pracovní“;
##  - po skončení situace se postava vrací do své výchozí sady (`base` = clothing.active z editoru), ale jen
##    přes den (6–22 h) – v noci se nikdo kvůli svačině z pyžama nepřevléká; sprcha, převlékání a ležení nic nemění;
##  - ruční převlečení (hráčské akce dress_*) drží, dokud nepřijde JINÁ silná situace (jít spát, cvičit, do
##    práce); „Převlékat podle situace“ ruční volbu zruší;
##  - deprese: ráno se postava se ztracenou energií nemusí z pyžama vůbec převléknout (šance z vigour a zátěže,
##    počítá SimAgent, při vypnutých tématech duševního zdraví 0). Jednou za den, žádný trest za identitu –
##    jen symptom, který vidí okolí. Silná situace (práce, cvičení) ho přebije; hráčův příkaz vždy uspěje.
## Žádná vazba na pohlaví, identitu ani tělo: rozhoduje jen činnost, čas a stav postavy.

const Schema := preload("res://scripts/character/character_schema.gd")

const VERSION := 1
const DAY_START := 6
const DAY_END := 22
## Nejvyšší šance zůstat ráno v pyžamu (i v nejhlubší depresi se to někdy podaří).
const STUCK_MAX := 0.75
## Ruční převlečení: id akce → kategorie.
const MANUAL_ACTIONS := {
	"dress_bezne": "bezne", "dress_pracovni": "pracovni", "dress_spolecenske": "spolecenske",
	"dress_spani": "spani", "dress_sport": "sport",
}
const AUTO_ACTION := "dress_auto"
## Akce, při kterých se oblečení nemění (sprcha má vlastní vizuální masku v SimVisual).
const KEEP_IDS := ["shower", "nap", "sleep_sofa", "sleep_floor", "dress_auto"]

## Výchozí sada z editoru (clothing.active).
var base := "bezne"
## Co má postava právě na sobě. "" = ještě neinicializováno (ensure() ji nastaví na base).
var active := ""
## Ruční volba hráče ("" = podle situace) a silná situace, ve které vznikla.
var manual := ""
var manual_need := ""
## Den, kdy se postava ráno nedokázala převléknout z pyžama (-1 = ne).
var stuck_day := -1
## Počet převlečení (diagnostika, testy).
var changes := 0


static func valid(cat: Variant) -> bool:
	return typeof(cat) == TYPE_STRING and Schema.OUTFIT_CATEGORIES.has(String(cat))


static func label(cat: String) -> String:
	return String(Schema.OUTFIT_CATEGORIES.get(cat, cat))


## Výchozí sada ze vzhledového snapshotu (clothing.active), neplatná → „bezne“.
static func base_from_look(look: Dictionary) -> String:
	var cl: Variant = look.get("clothing", {})
	if typeof(cl) == TYPE_DICTIONARY:
		var a: Variant = (cl as Dictionary).get("active", "bezne")
		if valid(a) and typeof((cl as Dictionary).get(a)) == TYPE_DICTIONARY:
			return String(a)
	return "bezne"


## Silná situace, kterou akce vyžaduje ("" = žádná).
static func need_for(action: Dictionary) -> String:
	var id := String(action.get("id", ""))
	if id == "sleep":
		return "spani"
	var tags: Variant = action.get("tags", [])
	if typeof(tags) == TYPE_ARRAY and (tags as Array).has("exercise"):
		return "sport"
	if bool(action.get("career", false)) and bool(action.get("away", false)):
		return "pracovni"
	return ""


## Mění se během této akce oblečení vůbec? (sprcha, převlékání, dřímání a spánek mimo postel ne)
static func keeps(action: Dictionary) -> bool:
	var id := String(action.get("id", ""))
	if id in KEEP_IDS or MANUAL_ACTIONS.has(id):
		return true
	return String(action.get("posture", "stand")) == "lie"


static func is_day(hour: int) -> bool:
	return hour >= DAY_START and hour < DAY_END


## První nastavení (nová postava). Po obnově ze save nic nedělá.
func ensure(p_base: String) -> void:
	base = p_base if valid(p_base) else "bezne"
	if not valid(active):
		active = base


## Editor změnil výchozí sadu. Kdo měl na sobě starou výchozí (a nevolil ručně), přejde na novou.
## Vrací true, když se změnilo, co má postava na sobě.
func set_base(p_base: String) -> bool:
	if not valid(p_base) or p_base == base:
		return false
	var was_base := active == base and manual == ""
	base = p_base
	if was_base:
		active = base
		changes += 1
		return true
	return false


## Začátek akce. `stuck_chance` = šance zůstat ráno v pyžamu (0 bez deprese / při vypnutých tématech),
## `roll` = náhodné číslo 0..1 z RNG autority. Vrací {"changed", "from", "to", "stuck"}.
func on_action_start(action: Dictionary, hour: int, day: int, stuck_chance: float, roll: float) -> Dictionary:
	if not valid(active):
		active = base
	var need := need_for(action)
	var from := active
	var stuck := false
	var target := active
	if manual != "" and (need == "" or need == manual_need):
		return {"changed": false, "from": from, "to": active, "stuck": false}
	if manual != "":
		manual = ""
		manual_need = ""
	if need != "":
		target = need
	elif keeps(action):
		target = active
	elif active != base and is_day(hour):
		target = base
		if active == "spani":
			# Ranní „nedokáže se převléknout“ platí jen dokud trvá jeho příčina: vypnutá témata duševního zdraví
			# nebo odeznělá deprese (šance 0) ho během dne zruší a postava se normálně oblékne.
			if stuck_day == day and stuck_chance <= 0.0:
				stuck_day = -1
			if stuck_day == day:
				target = active
			elif roll < clampf(stuck_chance, 0.0, STUCK_MAX):
				stuck_day = day
				target = active
				stuck = true
	if target != active:
		active = target
		changes += 1
	return {"changed": active != from, "from": from, "to": active, "stuck": stuck}


## Hráč se ručně převlékl. Vrací true při platné kategorii.
func set_manual(cat: String) -> bool:
	if not valid(cat):
		return false
	manual = cat
	manual_need = ""
	stuck_day = -1
	if active != cat:
		active = cat
		changes += 1
	return true


## „Převlékat podle situace“: ruční volba končí, postava se hned srovná podle času (přes den výchozí sada,
## v noci zůstává). Vrací true, když se změnilo oblečení.
func clear_manual(hour: int) -> bool:
	manual = ""
	manual_need = ""
	stuck_day = -1
	if active != base and is_day(hour):
		active = base
		changes += 1
		return true
	return false


## Soukromý řádek HUD pro vlastníka (bez čísel; "" = nic).
func private_line(day: int) -> String:
	if stuck_day == day and active == "spani":
		return "Dnes se nedokáže převléknout z pyžama."
	if manual != "":
		return "Má na sobě: %s (převlečení ručně)." % label(active)
	return ""


func is_stuck(day: int) -> bool:
	return stuck_day == day and active == "spani"


func to_dict() -> Dictionary:
	return {"v": VERSION, "base": base, "active": active, "manual": manual, "manual_need": manual_need,
		"stuck_day": stuck_day, "changes": changes}


## Striktní kontrola uloženého stavu (save z disku nebo ze sítě se nebere naslepo).
static func validate_snapshot(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var keys := ["v", "base", "active", "manual", "manual_need", "stuck_day", "changes"]
	if (d as Dictionary).size() != keys.size():
		return false
	for k in keys:
		if not (d as Dictionary).has(k):
			return false
	if typeof(d["v"]) != TYPE_INT or int(d["v"]) != VERSION:
		return false
	if not valid(d["base"]) or not valid(d["active"]):
		return false
	for k in ["manual", "manual_need"]:
		if typeof(d[k]) != TYPE_STRING or (String(d[k]) != "" and not valid(d[k])):
			return false
	if typeof(d["stuck_day"]) != TYPE_INT or int(d["stuck_day"]) < -1 or int(d["stuck_day"]) > 100000000:
		return false
	if typeof(d["changes"]) != TYPE_INT or int(d["changes"]) < 0 or int(d["changes"]) > 100000000:
		return false
	return true


## Obnova; neplatná data → false a stav se nezmění (postava pak začne ve výchozí sadě).
func from_dict(d: Variant) -> bool:
	# JSON vrací čísla jako float – celá čísla převedeme, než se ověří.
	if typeof(d) == TYPE_DICTIONARY:
		d = (d as Dictionary).duplicate()
		for k in ["v", "stuck_day", "changes"]:
			if typeof(d.get(k)) == TYPE_FLOAT and float(d[k]) == floorf(float(d[k])) and not is_nan(float(d[k])):
				d[k] = int(d[k])
	if not validate_snapshot(d):
		return false
	base = String(d["base"])
	active = String(d["active"])
	manual = String(d["manual"])
	manual_need = String(d["manual_need"])
	stuck_day = int(d["stuck_day"])
	changes = int(d["changes"])
	return true
