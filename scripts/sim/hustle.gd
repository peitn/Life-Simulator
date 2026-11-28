extends RefCounted
## Hustle – šedá ekonomika a drobná kriminalita (K2, 27. 11. 2026).
##
## Proč: když nejsou peníze, lidi si je seženou jinak. Fuška načerno, překupování věcí „co spadly z
## náklaďáku“, rohlík a máslo v kapse u pokladny. Hra to nezakazuje ani neoslavuje: výdělek je skutečný,
## ale malý a nejistý, riziko roste s každým kšeftem, chycení má trvalé následky (pokuta, záznam v
## rejstříku, který pak bere šanci na slušnou práci) a tajné peníze se doma můžou provalit.
##
## Model (jen autorita, uvnitř HouseholdDynamics; náhodu dodává volající jako hody 0..1):
## - KŠEFT (gig): fuška načerno / překupování / krádež v obchodě. Mimo parcelu (postava odejde jako do
##   práce), nejvýš jeden za den, jen v otevírací době a jen dospělí. begin_gig zapíše den, resolve
##   po návratu spočítá výdělek a chycení.
## - POZORNOST POLICIE (heat 0..1): každý kriminální kšeft ji zvedne, denně klesá. Šance na chycení =
##   základ + heat (praxe trochu pomáhá, ale nikdy pod polovinu). Strop CATCH_MAX.
## - CHYCENÍ: kšeft bez výdělku, pokuta, u překupování vždy záznam v rejstříku, u krádeže od druhého
##   přestupku za REPEAT_DAYS dní. Fuška načerno při pobírání podpory: kontrola z úřadu → podpora
##   odebrána a pokuta (bez záznamu – je to přestupek, ne trestný čin).
## - TAJNÝ PŘÍJEM: peníze z kriminálních kšeftů jdou do rozpočtu domácnosti, ale „odkud“ zůstává tajemství;
##   večer je šance, že si toho někdo doma všimne. Přiznání bolí méně. Slib „skončit s tím“ (14 dní):
##   kšeft během slibu = relaps a stud – cesta ven ale zůstává otevřená.
##
## Rewind: kšeft se počítá jen pro den POZDĚJŠÍ než poslední zapsaný (stejná zásada jako Career).
## Data jsou soukromá: nereplikují se, vlastník je vidí v soukromých řádcích HUD bez čísel.

const VERSION := 1
const DAY := 1440.0

## Kšefty. open/close = hodina, od které do které se dá vyrazit [open, close). pay = rozpětí výdělku v kr.
## heat = přírůstek pozornosti policie; catch = základní šance na chycení; crime = trestné (záznam / tajemství).
const GIGS := {
	"cash_job": {"name": "fuška načerno", "open": 7, "close": 15, "minutes": 240.0, "pay": [550, 950],
		"heat": 0.02, "catch": 0.0, "crime": false},
	"fence": {"name": "překupování", "open": 10, "close": 21, "minutes": 120.0, "pay": [500, 1700],
		"heat": 0.14, "catch": 0.05, "crime": true},
	"shoplift": {"name": "krádež v obchodě", "open": 8, "close": 20, "minutes": 60.0, "pay": [120, 380],
		"heat": 0.1, "catch": 0.12, "crime": true},
}
const GIG_IDS := ["cash_job", "fence", "shoplift"]
## Akce (ActionLibrary) → kšeft.
const GIG_ACTIONS := {"hustle_cash_job": "cash_job", "hustle_fence": "fence", "hustle_shoplift": "shoplift"}
const EXIT_ACTIONS := ["confess_hustle", "go_straight"]
const ALL_ACTIONS := ["hustle_cash_job", "hustle_fence", "hustle_shoplift", "confess_hustle", "go_straight"]

## Riziko.
const HEAT_CATCH := 0.35
const HEAT_DECAY := 0.035
const PRACTICE_MAX := 0.3
const PRACTICE_GIGS := 12
const CATCH_MAX := 0.6
const FENCE_HEAT_PAY := 0.3
## Kontrola z úřadu práce u fušky při pobírání podpory.
const FRAUD_P := 0.12
const FRAUD_FINE := 2500
## Pokuty a rejstřík.
const FINES := {"fence": 3000, "shoplift": 1200}
const REPEAT_DAYS := 30
const MAX_OFFENSES := 8
const RECORD_PENALTY := 0.07
const RECORD_PENALTY_MAX := 0.2
## Slib skončit.
const STRAIGHT_DAYS := 14
## Okno, kdy se AI rozhoduje [od, do) – všechny kšefty jsou v něm otevřené.
const AI_WINDOW := [10, 15]
## Odhalení doma.
const REVEAL_BASE := 0.04
const REVEAL_SCALE := 0.12
const REVEAL_MAX := 0.3
const MIN_SECRET := 100
## Kšeft se počítá, když postava venku vydržela aspoň takový zlomek.
const MIN_FRACTION := 0.5
## Limity (hostile save / server).
const MAX_PEOPLE := 256
const MAX_NAME := 64
const AMOUNT_MAX := 100000000
const DAY_MIN := -1000000
const DAY_MAX := 100000000
const STAT_KEYS := ["gigs", "cash_jobs", "fences", "shoplifts", "caught", "fraud", "records", "fines", "earned",
	"revealed", "confessions", "pledges", "relapses"]
const REC_KEYS := ["heat", "heat_day", "record", "offenses", "hidden", "earned", "gigs", "last_gig_day",
	"straight_until", "relapses", "ai_day", "ai_pick", "caught"]

var people := {}      # jméno -> záznam (REC_KEYS)
var stats := {}
## Poslední načtení: "" = v pořádku / prázdné, jinak důvod zahození sekce.
var load_note := ""


func _init() -> void:
	reset_stats()


func reset_stats() -> void:
	stats = {}
	for k in STAT_KEYS:
		stats[k] = 0


static func _valid_name(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME \
		and not String(n).contains(">") and not String(n).contains("|")


static func _fin(v, lo: float, hi: float, dflt: float) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return dflt
	var f := float(v)
	if not is_finite(f):
		return dflt
	return clampf(f, lo, hi)


static func _intlike(v) -> bool:
	return typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and is_finite(v) and floorf(v) == v)


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func day_of(now: float) -> int:
	return int(floorf(now / DAY)) + 1


static func hour_of(now: float) -> int:
	return int(floorf(fposmod(now, DAY) / 60.0))


static func kr(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "+") + s + out + " kr"


static func blank() -> Dictionary:
	return {"heat": 0.0, "heat_day": DAY_MIN, "record": 0, "offenses": [], "hidden": 0, "earned": 0, "gigs": 0,
		"last_gig_day": DAY_MIN, "straight_until": DAY_MIN, "relapses": 0, "ai_day": DAY_MIN, "ai_pick": "", "caught": 0}


func rec(n: String) -> Dictionary:
	return people.get(n, {})


func ensure(n: String) -> bool:
	if people.has(n):
		return true
	if not _valid_name(n) or people.size() >= MAX_PEOPLE:
		return false
	people[n] = blank()
	return true


func forget(n: String) -> void:
	people.erase(n)


func heat_of(n: String) -> float:
	return float(people[n]["heat"]) if people.has(n) else 0.0


func record_of(n: String) -> int:
	return int(people[n]["record"]) if people.has(n) else 0


func hidden_of(n: String) -> int:
	return int(people[n]["hidden"]) if people.has(n) else 0


func straight(n: String, day: int) -> bool:
	return people.has(n) and int(people[n]["straight_until"]) >= day


func gigged_today(n: String, day: int) -> bool:
	return people.has(n) and int(people[n]["last_gig_day"]) >= day


## Postih šance najít práci za záznam v rejstříku (Career.job_search).
func record_penalty(n: String) -> float:
	return minf(RECORD_PENALTY_MAX, RECORD_PENALTY * float(record_of(n)))


## Šance na chycení u kriminálního kšeftu (0 pro fušku – tam je jen kontrola z úřadu při podpoře).
func catch_chance(n: String, gig: String) -> float:
	if not GIGS.has(gig) or not bool(GIGS[gig]["crime"]):
		return 0.0
	var r: Dictionary = people.get(n, blank())
	var practice := PRACTICE_MAX * minf(1.0, float(r["gigs"]) / float(PRACTICE_GIGS))
	var p := (float(GIGS[gig]["catch"]) + HEAT_CATCH * float(r["heat"])) * (1.0 - practice)
	return clampf(p, 0.0, CATCH_MAX)


# ------------------------------------------------------------------ blokace

## Proč teď akce nejde ("" = jde). ctx: {"age", "on_benefits", "away"}.
func command_block(n: String, action_id: String, now: float, ctx: Dictionary) -> String:
	if not ALL_ACTIONS.has(action_id):
		return "unknown"
	if not _valid_name(n):
		return "unknown"
	if int(ctx.get("age", 0)) < 18:
		return "minor"
	var day := day_of(now)
	match action_id:
		"confess_hustle":
			return "" if hidden_of(n) >= MIN_SECRET else "no_secret"
		"go_straight":
			if straight(n, day):
				return "already_straight"
			return "" if people.has(n) and int(people[n]["gigs"]) > 0 else "nothing_to_quit"
	if bool(ctx.get("away", false)):
		return "away"
	if not people.has(n) and people.size() >= MAX_PEOPLE:
		return "full"
	if gigged_today(n, day):
		return "daily_limit"
	var gig := String(GIG_ACTIONS[action_id])
	var h := hour_of(now)
	if h < int(GIGS[gig]["open"]) or h >= int(GIGS[gig]["close"]):
		return "closed"
	return ""


static func block_text(code: String) -> String:
	return {"unknown": "Tohle teď nejde.", "minor": "Tohle není pro nezletilé.", "no_secret": "Nemáš co přiznávat.",
		"already_straight": "Už sis slíbil(a), že s tím skončíš.", "nothing_to_quit": "Není s čím končit.",
		"away": "Teď nejsi doma.", "full": "Tohle teď nejde.", "daily_limit": "Dnes už jsi venku kšeftoval(a). Stačí.",
		"closed": "Teď na to není vhodná doba."}.get(code, "Tohle teď nejde.")


# ------------------------------------------------------------------ kšeft

## Začátek kšeftu (postava odchází z parcely). Zapíše den – druhý kšeft téhož dne nejde.
func begin_gig(n: String, action_id: String, now: float, ctx: Dictionary) -> Dictionary:
	if not GIG_ACTIONS.has(action_id):
		return {"ok": false, "reason": "unknown"}
	var b := command_block(n, action_id, now, ctx)
	if b != "":
		return {"ok": false, "reason": b}
	if not ensure(n):
		return {"ok": false, "reason": "full"}
	people[n]["last_gig_day"] = day_of(now)
	return {"ok": true, "reason": "", "gig": String(GIG_ACTIONS[action_id])}


## Konec kšeftu po návratu. frac = jak dlouho byla postava pryč (0..1). ctx: {"on_benefits"}.
## rolls: [výdělek, chycení, kontrola úřadu] 0..1. Vrací událost pro HustleHooks (peníze, pokuta, dopady).
func resolve(n: String, action_id: String, frac: float, now: float, ctx: Dictionary, rolls: Array) -> Dictionary:
	if not GIG_ACTIONS.has(action_id) or not people.has(n):
		return {}
	var gig := String(GIG_ACTIONS[action_id])
	var r: Dictionary = people[n]
	var day := day_of(now)
	if int(r["last_gig_day"]) != day:
		# Kšeft musel začít dnes (begin_gig); po rewindu nebo bez začátku se nic nepočítá.
		return {}
	var rl: Array = []
	for i in 3:
		rl.append(_fin(rolls[i] if i < rolls.size() else 0.5, 0.0, 1.0, 0.5))
	var f := _fin(frac, 0.0, 1.0, 0.0)
	var g: Dictionary = GIGS[gig]
	var ev := {"kind": "gig", "name": n, "gig": gig, "pay": 0, "caught": false, "fine": 0, "record_added": false,
		"fraud": false, "relapse": false, "hidden": false, "crime": bool(g["crime"]), "aborted": f < MIN_FRACTION,
		"first_record": false}
	if f < MIN_FRACTION:
		return ev
	r["gigs"] = int(r["gigs"]) + 1
	stats["gigs"] += 1
	stats[{"cash_job": "cash_jobs", "fence": "fences", "shoplift": "shoplifts"}[gig]] += 1
	if straight(n, day):
		ev["relapse"] = true
		r["relapses"] = int(r["relapses"]) + 1
		r["straight_until"] = DAY_MIN
		stats["relapses"] += 1
	_decay(r, day)
	var pay := int(round(lerpf(float(g["pay"][0]), float(g["pay"][1]), float(rl[0]))))
	if gig == "fence":
		pay = int(round(float(pay) * (1.0 - FENCE_HEAT_PAY * float(r["heat"]))))
	if bool(g["crime"]):
		var p := catch_chance(n, gig)
		r["heat"] = clampf(float(r["heat"]) + float(g["heat"]), 0.0, 1.0)
		if float(rl[1]) < p:
			ev["caught"] = true
			pay = 0
			r["caught"] = int(r["caught"]) + 1
			stats["caught"] += 1
			var offs: Array = r["offenses"]
			var repeat := false
			for d in offs:
				if day - int(d) < REPEAT_DAYS and int(d) <= day:
					repeat = true
			offs.append(day)
			while offs.size() > MAX_OFFENSES:
				offs.pop_front()
			ev["fine"] = int(FINES[gig])
			if gig == "fence" or repeat:
				ev["record_added"] = true
				ev["first_record"] = int(r["record"]) == 0
				r["record"] = mini(int(r["record"]) + 1, 99)
				stats["records"] += 1
			# Po chycení policie zpozorní ještě víc.
			r["heat"] = clampf(float(r["heat"]) + 0.15, 0.0, 1.0)
	else:
		r["heat"] = clampf(float(r["heat"]) + float(g["heat"]), 0.0, 1.0)
		if bool(ctx.get("on_benefits", false)) and float(rl[2]) < FRAUD_P:
			ev["fraud"] = true
			ev["fine"] = FRAUD_FINE
			stats["fraud"] += 1
	if int(ev["fine"]) > 0:
		stats["fines"] += int(ev["fine"])
	ev["pay"] = maxi(0, pay)
	if int(ev["pay"]) > 0:
		r["earned"] = mini(int(r["earned"]) + int(ev["pay"]), AMOUNT_MAX)
		stats["earned"] += int(ev["pay"])
		if bool(g["crime"]):
			ev["hidden"] = true
			r["hidden"] = mini(int(r["hidden"]) + int(ev["pay"]), AMOUNT_MAX)
	ev["heat"] = float(r["heat"])
	return ev


func _decay(r: Dictionary, day: int) -> void:
	var last := int(r["heat_day"])
	if last == DAY_MIN or day <= last:
		r["heat_day"] = maxi(last, day)
		return
	var days := mini(day - last, 365)
	r["heat"] = clampf(float(r["heat"]) - HEAT_DECAY * float(days), 0.0, 1.0)
	r["heat_day"] = day


## Denní krok: pozornost policie polevuje u všech. Záznamy bez jakékoli historie (AI si je zakládá kvůli
## denní kostce) se zahodí, aby se v dlouhé MP hře s odcházejícími hráči nenaplnil strop MAX_PEOPLE
## (audit Gemini 27. 11. #3). Běží večer po rozhodovacím okně AI, takže dnešní kostka se znovu nehází.
func day_tick(day: int) -> void:
	var ks: Array = people.keys()
	ks.sort()
	for n in ks:
		_decay(people[n], day)
		if _clean(people[n], day):
			people.erase(n)


static func _clean(r: Dictionary, day: int) -> bool:
	return float(r["heat"]) <= 0.0 and int(r["record"]) == 0 and int(r["hidden"]) == 0 and int(r["gigs"]) == 0 \
		and int(r["caught"]) == 0 and int(r["relapses"]) == 0 and int(r["earned"]) == 0 and (r["offenses"] as Array).is_empty() \
		and int(r["straight_until"]) < day and int(r["last_gig_day"]) < day


# ------------------------------------------------------------------ tajemství, přiznání, slib

func reveal_chance(n: String, weekly: int) -> float:
	var h := hidden_of(n)
	if h < MIN_SECRET:
		return 0.0
	return clampf(REVEAL_BASE + REVEAL_SCALE * float(h) / float(maxi(1, weekly)), 0.0, REVEAL_MAX)


## Tajemství se provalilo (nebo bylo přiznáno): vrací částku a vynuluje tajný příjem.
func reveal(n: String) -> int:
	var h := hidden_of(n)
	if h <= 0:
		return 0
	people[n]["hidden"] = 0
	stats["revealed"] += 1
	return h


func confess(n: String) -> int:
	var h := hidden_of(n)
	if h < MIN_SECRET:
		return 0
	people[n]["hidden"] = 0
	stats["confessions"] += 1
	return h


## Slib, že s tím skončí. Vrací true, když se zapsal.
func pledge(n: String, now: float) -> bool:
	var day := day_of(now)
	if not people.has(n) or straight(n, day) or int(people[n]["gigs"]) <= 0:
		return false
	people[n]["straight_until"] = day + STRAIGHT_DAYS
	stats["pledges"] += 1
	return true


# ------------------------------------------------------------------ AI

func ai_pending(n: String, now: float) -> bool:
	return _valid_name(n) and int(people.get(n, {}).get("ai_day", DAY_MIN)) != day_of(now)


## Rozhodnutí AI na dnešek (jednou denně; AI_WINDOW = hodiny, kdy se volající ptá). inp: {"honesty" 0..1, "impulsive" 0..1, "strain" 0..1 (finanční
## tlak), "short" (na účty nestačí rozpočet), "unemployed", "on_benefits", "employed_today" (dnes má směnu),
## "roll", "roll2"}. Vrací id akce nebo "". Bez finančního tlaku AI nekšeftuje; přiznání a slib jsou cesta ven.
func ai_choice(n: String, inp: Dictionary, now: float, ctx: Dictionary) -> String:
	if not _valid_name(n) or int(ctx.get("age", 0)) < 18:
		return ""
	var day := day_of(now)
	var hon := _fin(inp.get("honesty"), 0.0, 1.0, 0.5)
	var imp := _fin(inp.get("impulsive"), 0.0, 1.0, 0.0)
	var strain := _fin(inp.get("strain"), 0.0, 1.0, 0.0)
	var roll := _fin(inp.get("roll"), 0.0, 1.0, 0.5)
	var roll2 := _fin(inp.get("roll2"), 0.0, 1.0, 0.5)
	var short := bool(inp.get("short", false))
	var r: Dictionary = people.get(n, blank())
	var pick := ""
	if hidden_of(n) >= MIN_SECRET and hon > 0.55 and roll < 0.2 + 0.3 * hon:
		pick = "confess_hustle"
	elif int(r["gigs"]) > 0 and not straight(n, day) and (int(r["caught"]) > 0 or float(r["heat"]) > 0.5) \
			and hon > 0.4 and roll < 0.25:
		pick = "go_straight"
	elif short or strain > 0.35:
		var need := maxf(strain, 0.5 if short else 0.0)
		var on_pledge := straight(n, day)
		# Fuška: kdo nemá směnu. Kriminál: nízká poctivost (impulzivita přidává); slib drží, dokud tlak není extrémní.
		var crime_w := need * clampf(0.65 - hon + 0.3 * imp, 0.0, 1.0) * (0.15 if on_pledge else 1.0)
		var cash_w := need * (0.9 if bool(inp.get("unemployed", false)) else 0.35) * (0.0 if bool(inp.get("employed_today", false)) else 1.0)
		if roll < crime_w * 0.6:
			pick = "hustle_shoplift" if roll2 < 0.55 - 0.3 * float(r["heat"]) else "hustle_fence"
		elif roll < crime_w * 0.6 + cash_w * 0.5:
			pick = "hustle_cash_job"
	# Kostka padá jednou denně (volající ptá jen v rozhodovacím okně, kdy jsou všechny kšefty otevřené):
	# rozhodnutí se zapíše vždy, i „nic“ – jinak by opakované dotazy během dne šanci znásobily.
	if pick != "" and command_block(n, pick, now, ctx) != "":
		pick = ""
	if not ensure(n):
		return ""
	people[n]["ai_day"] = day
	people[n]["ai_pick"] = pick
	return pick


# ------------------------------------------------------------------ pohledy

## Soukromé věty pro vlastníka (HUD; bez čísel). Gramatický rod doplní volající přes gendered("(a)").
func private_lines(n: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	if not people.has(n):
		return out
	var r: Dictionary = people[n]
	var day := day_of(now)
	var h := float(r["heat"])
	if h >= 0.6:
		out.append("Policie: znají tě – každý další kšeft je hazard")
	elif h >= 0.3:
		out.append("Policie: začínají si tě všímat")
	if int(r["record"]) > 0:
		out.append("Rejstřík: máš záznam – slušnou práci se hledá hůř")
	if int(r["hidden"]) >= MIN_SECRET:
		out.append("Doma netuší, odkud jsou některé peníze")
	if straight(n, day):
		out.append("Slíbil(a) sis, že s kšefty končíš")
	return out


# ------------------------------------------------------------------ ukládání

func to_dict() -> Dictionary:
	return {"version": VERSION, "people": people.duplicate(true), "stats": stats.duplicate(true)}


static func _valid_rec(r) -> bool:
	if typeof(r) != TYPE_DICTIONARY or r.size() != REC_KEYS.size():
		return false
	for k in r.keys():
		if typeof(k) != TYPE_STRING or not REC_KEYS.has(k):
			return false
	if not _num(r["heat"]) or float(r["heat"]) < 0.0 or float(r["heat"]) > 1.0:
		return false
	var ints := {"heat_day": [DAY_MIN, DAY_MAX], "record": [0, 99], "hidden": [0, AMOUNT_MAX], "earned": [0, AMOUNT_MAX],
		"gigs": [0, 10000000], "last_gig_day": [DAY_MIN, DAY_MAX], "straight_until": [DAY_MIN, DAY_MAX],
		"relapses": [0, 1000000], "ai_day": [DAY_MIN, DAY_MAX], "caught": [0, 1000000]}
	for k in ints:
		if not _intlike(r[k]) or int(r[k]) < int(ints[k][0]) or int(r[k]) > int(ints[k][1]):
			return false
	if typeof(r["offenses"]) != TYPE_ARRAY or r["offenses"].size() > MAX_OFFENSES:
		return false
	for d in r["offenses"]:
		if not _intlike(d) or int(d) < DAY_MIN or int(d) > DAY_MAX:
			return false
	if typeof(r["ai_pick"]) != TYPE_STRING or not (String(r["ai_pick"]) == "" or ALL_ACTIONS.has(String(r["ai_pick"]))):
		return false
	return true


## Striktní kontrola tvaru snapshotu (testy, nástroje, server): přesné klíče, typy, rozsahy, limity.
static func validate_snapshot(d) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != 3:
		return false
	for k in d.keys():
		if typeof(k) != TYPE_STRING or not ["version", "people", "stats"].has(k):
			return false
	if not _intlike(d["version"]) or int(d["version"]) != VERSION:
		return false
	if typeof(d["people"]) != TYPE_DICTIONARY or d["people"].size() > MAX_PEOPLE:
		return false
	for n in d["people"].keys():
		if not _valid_name(n) or not _valid_rec(d["people"][n]):
			return false
	if typeof(d["stats"]) != TYPE_DICTIONARY:
		return false
	for k in d["stats"].keys():
		if typeof(k) != TYPE_STRING or not STAT_KEYS.has(k) or not _num(d["stats"][k]) or float(d["stats"][k]) < 0.0:
			return false
	return true


## Obnova z uložené hry. Starý save bez sekce = nikdo nekšeftoval. Budoucí verze se zahodí celá.
## Jinak tolerantně: vadné záznamy se zahodí, hodnoty se ořežou do mezí.
func from_dict(d) -> void:
	people = {}
	load_note = ""
	reset_stats()
	if typeof(d) != TYPE_DICTIONARY:
		load_note = "type"
		return
	if d.is_empty():
		return
	var ver := int(_fin(d.get("version"), -1.0, 1.0e6, -1.0))
	if ver > VERSION:
		load_note = "future_version"
		return
	if ver < 1:
		load_note = "legacy_unversioned"
		return
	var ps = d.get("people", {})
	if typeof(ps) == TYPE_DICTIONARY:
		var ks: Array = ps.keys()
		ks.sort_custom(func(x, y): return str(x) < str(y))
		for n in ks:
			if people.size() >= MAX_PEOPLE or not _valid_name(n) or typeof(ps[n]) != TYPE_DICTIONARY:
				continue
			people[String(n)] = _sanitize(ps[n])
	var st = d.get("stats", {})
	if typeof(st) == TYPE_DICTIONARY:
		for k in STAT_KEYS:
			if st.has(k):
				stats[k] = int(_fin(st[k], 0.0, 1.0e12, 0.0))


static func _int(v, lo: int, hi: int, dflt: int) -> int:
	if _intlike(v):
		return clampi(int(v), lo, hi)
	return dflt


static func _sanitize(s: Dictionary) -> Dictionary:
	var r := blank()
	r["heat"] = _fin(s.get("heat"), 0.0, 1.0, 0.0)
	r["heat_day"] = _int(s.get("heat_day"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["record"] = _int(s.get("record"), 0, 99, 0)
	r["hidden"] = _int(s.get("hidden"), 0, AMOUNT_MAX, 0)
	r["earned"] = _int(s.get("earned"), 0, AMOUNT_MAX, 0)
	r["gigs"] = _int(s.get("gigs"), 0, 10000000, 0)
	r["last_gig_day"] = _int(s.get("last_gig_day"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["straight_until"] = _int(s.get("straight_until"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["relapses"] = _int(s.get("relapses"), 0, 1000000, 0)
	r["ai_day"] = _int(s.get("ai_day"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["caught"] = _int(s.get("caught"), 0, 1000000, 0)
	var off = s.get("offenses", [])
	if typeof(off) == TYPE_ARRAY:
		for x in off:
			if (r["offenses"] as Array).size() < MAX_OFFENSES and _intlike(x):
				(r["offenses"] as Array).append(clampi(int(x), DAY_MIN, DAY_MAX))
	var ap = s.get("ai_pick", "")
	r["ai_pick"] = String(ap) if typeof(ap) == TYPE_STRING and ALL_ACTIONS.has(String(ap)) else ""
	return r
