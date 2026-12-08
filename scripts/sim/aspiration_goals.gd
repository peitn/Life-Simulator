extends RefCounted
## AspirationGoals v1 (C7c) – životní aspirace (CharacterData.personality.aspirations, max 2) jako cíle AI.
##
## 1) Volba akcí: omezený násobič užitku podle tagů / id akce (MULT_MIN..MULT_MAX). Aspirace jen POSOUVÁ
##    volbu mezi tím, co postavu už láká z potřeb a povahy; nic nevynucuje a nic nezakazuje.
## 2) Naplnění: dokončené akce, které k aspiraci přispívají, přidávají denní pokrok; po dosažení 1,0 dostane
##    postava jednou denně moodlet „Žiju podle sebe: …“. Kdo několik dní nežije podle toho, na čem mu záleží,
##    dostane mírný moodlet „Kam to všechno vede?“ (−2, nijak se nenasčítává).
##
## Pojistky (zadání: hra nesmí odměňovat škodlivé chování):
##  - NEVER_BOOST: nezdravé copingy, alkohol a látky, kompulze, hazard, nátlak, urážky, intimita a tajné schůzky
##    nikdy nedostanou násobič > 1 ani pokrok – ani u aspirace „Finanční jistota“ či „Uznání“.
##  - NEVER_DAMPEN: hledání pomoci, svěření se a zdravé copingy nikdy nedostanou násobič < 1 (cesta k pomoci
##    zůstává otevřená u každé aspirace, i „Nezávislost“).
##  - Vstupem jsou VÝHRADNĚ id aspirací – žádná vazba na jméno, rod, genderovou identitu, tělo ani orientaci.

const VERSION := 1
const Schema := preload("res://scripts/character/character_schema.gd")

const MULT_MIN := 0.8
const MULT_MAX := 1.4
## Pokrok potřebný k dennímu naplnění jedné aspirace.
const FULFIL_AT := 1.0
## Po kolika dnech bez naplnění přijde moodlet „Kam to všechno vede?“.
const DRIFT_DAYS := 3
const FULFIL_MOODLET := ["spokojeny", 5.0, 480.0]
const DRIFT_MOODLET := ["nesvuj", -2.0, 480.0]

## Pracovní akce (work_*) jsou player_only – plánovač je neboduje; u AI je ovlivňuje career_drive() v Career.ai_choice.
## Klíč = id akce nebo tag akce. Hodnoty jsou mírné; součin se nakonec ořízne na MULT_MIN..MULT_MAX.
const PREFS := {
	"rodina": {"cooking": 1.2, "repair": 1.3, "chat": 1.15, "ask_out": 1.15},
	"kariera": {"reading": 1.2},
	"penize": {"cooking": 1.1, "gamble": 0.8, "pay_bills": 1.2, "repay_loans": 1.2},
	"pratele": {"chat": 1.25, "text_friend": 1.3, "confide": 1.1},
	"tvorba": {"journal": 1.35, "daydream": 1.2, "reading": 1.1},
	"klid": {"quiet": 1.25, "rest": 1.1, "slander_rival": 0.8, "confront_gossip": 0.85, "bury_hatchet": 1.15},
	"uznani": {"exercise": 1.2, "slander_rival": 1.15, "reading": 1.05},
	"nezavislost": {"cooking": 1.15, "exercise": 1.1, "reading": 1.1, "pay_bills": 1.1},
	"napravit": {"repair": 1.4, "cut_down": 1.2, "resist_urge": 1.2, "seek_help": 1.15, "go_straight": 1.3},
}

## Denní pokrok z dokončené akce (klíč = id nebo tag). Sociální akce se počítají jen když dopadly dobře.
const PROGRESS := {
	"rodina": {"cooking": 0.4, "repair": 0.6, "chat": 0.35, "ask_out": 0.5},
	"kariera": {"work_shift": 0.7, "work_hard": 1.0, "reading": 0.35},
	"penize": {"work_shift": 0.6, "work_hard": 0.6, "pay_bills": 0.5, "repay_loans": 0.6, "cooking": 0.25},
	"pratele": {"chat": 0.4, "text_friend": 0.35, "confide": 0.4},
	"tvorba": {"journal": 0.5, "daydream": 0.3, "reading": 0.25},
	"klid": {"quiet": 0.35, "rest": 0.2, "go_walk": 0.4},
	"uznani": {"work_hard": 0.7, "work_shift": 0.35, "exercise": 0.4},
	"nezavislost": {"cooking": 0.4, "work_shift": 0.5, "pay_bills": 0.4, "exercise": 0.25},
	"napravit": {"repair": 0.7, "cut_down": 0.5, "resist_urge": 0.5, "seek_help": 0.6, "go_straight": 0.7,
		"confess_debt": 0.6, "confess_gambling": 0.6, "confess_hustle": 0.6},
}

const NEVER_BOOST_TAGS := ["coping_unhealthy", "alcohol", "substance", "compulsion", "pressure", "mean",
	"intimacy", "secret", "involuntary", "system"]
const NEVER_BOOST_IDS := ["gamble", "hustle_cash_job", "hustle_fence", "hustle_shoplift", "work_scheme"]
const NEVER_DAMPEN_TAGS := ["support_seeking", "coping"]
## Kroky k nápravě (přiznání, omluva, sebevyloučení, slib skončit, omezení) – žádná aspirace je nesmí utlumit
## (Gemini audit C7c #4; dnes je žádná PREFS netlumí, pojistka chrání budoucí úpravy tabulek).
const NEVER_DAMPEN_IDS := ["confide", "seek_help", "therapy_book_public", "therapy_book_private", "therapy_session",
	"med_book_public", "med_book_private", "med_visit", "med_take", "med_calm", "med_taper", "therapy_cancel",
	"therapy_homework", "apologize", "confess_debt", "confess_gambling", "confess_hustle",
	"self_exclude", "go_straight", "cut_down", "resist_urge"]

# ---------------------------------------------------------------- stav (jeden na SimAgent)
var day := -1
var progress := {}            # aspirace -> dnešní pokrok 0..FULFIL_AT
var fulfilled_today: Array = []
var last_fulfilled_day := -1  # den posledního naplnění (nebo den založení stavu)
var drift_day := -1           # den, kdy naposledy přišel moodlet „Kam to všechno vede?“


## Platné id aspirací (bez duplicit, nejvýš MAX_ASPIRATIONS) – vstup může přijít z poškozeného savu.
static func sanitize(asps) -> Array:
	var out: Array = []
	if typeof(asps) != TYPE_ARRAY:
		return out
	for a in asps:
		if typeof(a) == TYPE_STRING and Schema.ASPIRATIONS.has(a) and not out.has(a) and out.size() < Schema.MAX_ASPIRATIONS:
			out.append(String(a))
	return out


## Ctižádost v práci 0..1 pro Career.ai_choice (častěji „makat naplno“ – a s tím i větší riziko vyhoření).
const CAREER_DRIVE := {"kariera": 1.0, "uznani": 0.6, "penize": 0.4}


static func career_drive(asps: Array) -> float:
	var d := 0.0
	for a in asps:
		d = maxf(d, float(CAREER_DRIVE.get(a, 0.0)))
	return d


static func label(asp: String) -> String:
	return String(Schema.ASPIRATIONS.get(asp, asp))


static func _matches(key: String, id: String, tags: Array) -> bool:
	return key == id or tags.has(key)


static func _guard(mult: float, id: String, tags: Array) -> float:
	for t in NEVER_BOOST_TAGS:
		if tags.has(t):
			mult = minf(mult, 1.0)
			break
	if NEVER_BOOST_IDS.has(id):
		mult = minf(mult, 1.0)
	var keep := NEVER_DAMPEN_IDS.has(id)
	if not keep:
		for t in NEVER_DAMPEN_TAGS:
			# Nezdravý coping má tag „coping“ i „coping_unhealthy“ – ten ochranu nedostane.
			if tags.has(t) and not tags.has("coping_unhealthy"):
				keep = true
				break
	if keep:
		mult = maxf(mult, 1.0)
	return mult


## Násobič užitku akce `a` (slovník z ActionLibrary) pro dané aspirace. Bez aspirací přesně 1,0.
static func action_weight(asps: Array, a: Dictionary) -> float:
	if asps.is_empty():
		return 1.0
	var id := String(a.get("id", ""))
	var tags: Array = a.get("tags", [])
	var mult := 1.0
	for asp in asps:
		var prefs: Dictionary = PREFS.get(asp, {})
		for key in prefs:
			if _matches(String(key), id, tags):
				mult *= float(prefs[key])
	mult = clampf(mult, MULT_MIN, MULT_MAX)
	return _guard(mult, id, tags)


## Pokrok akce pro jednu aspiraci (0 = nepřispívá). Škodlivé akce nikdy nepřispívají.
static func progress_value(asp: String, id: String, tags: Array) -> float:
	if NEVER_BOOST_IDS.has(id):
		return 0.0
	for t in NEVER_BOOST_TAGS:
		if tags.has(t):
			return 0.0
	var best := 0.0
	var table: Dictionary = PROGRESS.get(asp, {})
	for key in table:
		if _matches(String(key), id, tags):
			best = maxf(best, float(table[key]))
	return best


## Nový den (nebo první den stavu). Vrací {"drift": bool} – zda přidat moodlet „Kam to všechno vede?“.
func on_day(asps: Array, d: int) -> Dictionary:
	if d == day:
		return {"drift": false}
	day = d
	progress = {}
	fulfilled_today = []
	if asps.is_empty():
		last_fulfilled_day = d
		return {"drift": false}
	if last_fulfilled_day < 0 or last_fulfilled_day > d:
		last_fulfilled_day = d
		return {"drift": false}
	if d - last_fulfilled_day >= DRIFT_DAYS and drift_day != d:
		drift_day = d
		return {"drift": true}
	return {"drift": false}


## Dokončená akce. `positive` = sociální akce dopadla dobře (u ne-sociálních true). Vrací nově naplněné aspirace.
func on_finish(asps: Array, id: String, tags: Array, positive: bool, d: int) -> Array:
	var done: Array = []
	if asps.is_empty():
		return done
	if d != day:
		on_day(asps, d)
	if tags.has("social") and not positive:
		return done
	for asp in asps:
		if fulfilled_today.has(asp):
			continue
		var v := progress_value(String(asp), id, tags)
		if v <= 0.0:
			continue
		var p: float = minf(float(progress.get(asp, 0.0)) + v, FULFIL_AT)
		progress[asp] = p
		if p >= FULFIL_AT:
			fulfilled_today.append(asp)
			last_fulfilled_day = d
			done.append(asp)
	return done


func to_dict() -> Dictionary:
	var p := {}
	for k in progress:
		p[String(k)] = snappedf(float(progress[k]), 0.0001)
	return {"v": VERSION, "day": day, "progress": p, "fulfilled": fulfilled_today.duplicate(),
		"last": last_fulfilled_day, "drift": drift_day}


## Striktní kontrola snímku ze savu. "" = v pořádku, jinak popis chyby.
static func validate_snapshot(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "není slovník"
	var keys := ["v", "day", "progress", "fulfilled", "last", "drift"]
	if d.size() != keys.size():
		return "špatný počet klíčů"
	for k in keys:
		if not d.has(k):
			return "chybí " + k
	var ver = d["v"]
	if typeof(ver) == TYPE_FLOAT and ver == floorf(ver):
		ver = int(ver)
	if typeof(ver) != TYPE_INT or int(ver) != VERSION:
		return "neznámá verze"
	for k in ["day", "last", "drift"]:
		# JSON vrací čísla jako float – celé hodnoty přijmeme.
		var v = d[k]
		if typeof(v) == TYPE_FLOAT and v == floorf(v):
			v = int(v)
		if typeof(v) != TYPE_INT or int(v) < -1 or int(v) > 1000000:
			return "špatná hodnota " + k
	if typeof(d["progress"]) != TYPE_DICTIONARY or d["progress"].size() > Schema.MAX_ASPIRATIONS:
		return "špatný pokrok"
	for k in d["progress"]:
		var v = d["progress"][k]
		if typeof(k) != TYPE_STRING or not Schema.ASPIRATIONS.has(k):
			return "neznámá aspirace v pokroku"
		if (typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT) or is_nan(float(v)) or float(v) < 0.0 or float(v) > FULFIL_AT:
			return "pokrok mimo rozsah"
	if typeof(d["fulfilled"]) != TYPE_ARRAY or d["fulfilled"].size() > Schema.MAX_ASPIRATIONS:
		return "špatný seznam naplnění"
	for a in d["fulfilled"]:
		if typeof(a) != TYPE_STRING or not Schema.ASPIRATIONS.has(a):
			return "neznámá naplněná aspirace"
	return ""


## Obnova ze savu; při chybě vrátí false a stav nezmění.
func from_dict(d) -> bool:
	if validate_snapshot(d) != "":
		return false
	day = int(d["day"])
	last_fulfilled_day = int(d["last"])
	drift_day = int(d["drift"])
	progress = {}
	for k in d["progress"]:
		progress[String(k)] = float(d["progress"][k])
	fulfilled_today = []
	for a in d["fulfilled"]:
		if not fulfilled_today.has(String(a)):
			fulfilled_today.append(String(a))
	return true
