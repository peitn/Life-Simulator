extends RefCounted
## GamblingLedger – hazard se skutečnými penězi domácnosti ((g), 26. 11. 2026).
##
## Proč: akce „Sází online“ byla dosud jen behaviorální závislost v Substances a peníze v ní byly abstraktní
## (money_worry). Od zavedení rozpočtu domácnosti (LotGrid.funds, HouseholdBills) mají sázky skutečnou cenu:
##   * VKLAD jde z rozpočtu domácnosti jako neutrální „cash_out“ (v knize bez jména – nikdo doma neví, kam to šlo),
##     výhra se vrací jako „cash_in“. Výše vkladu roste se závislostí a s HONĚNÍM ZTRÁT („musím to vyhrát zpátky“),
##     strop dává podíl rozpočtu, absolutní limit a DENNÍ LIMIT VKLADŮ (jako u licencovaných provozovatelů).
##   * VÝSLEDEK má záporné očekávání (house edge ~ −10 %): výhra 2×, vzácná velká výhra 8× (u postavy zvyšuje
##     závislost – „vzpomínka na velkou výhru“), „skoro výhra“ přiživí chuť. Hra sázení nikdy neodměňuje.
##   * TAJENÉ PROHRY (hidden): čistá prohra, o které domácnost neví. Denně šance na odhalení (roste s výší, s účty
##     po splatnosti) → dopady na vztahy aplikuje GamblingHooks. Přiznání (confess_gambling) bolí míň.
##   * SEBEVYLOUČENÍ (self_exclude, rejstřík vyloučených osob): EXCLUDE_DAYS dní nejde vsadit. Po vypršení zůstává
##     zranitelnost: sázka do RELAPSE_WINDOW dní po konci vyloučení = relaps (hanba, ne trest).
##
## Modul je ČISTÁ DATA (jako HouseholdBills): nezná postavy ani uzly; náhodu dostává zvenku (roll), peníze jdou přes
## peněženku (objekt s `funds` a `adjust_funds(amount, now, kind, actor)`). Jen autorita (offline / server).
## Částky jsou celá čísla v kr. Konstanty jsou herní balanc (game_balance), ne reálná data o hazardu.
##
## Zásady obsahu: žádné rady, jak vyhrát; žádné „systémy“; sázení je zobrazené přes důsledky (peníze, lži,
## vztahy, stud) a cesta ven (přiznání, sebevyloučení, pomoc) je vždy otevřená. Jen dospělí.

const Career := preload("res://scripts/sim/career.gd")

const VERSION := 1

# ------------------------------------------------------------------ vklad
const MIN_STAKE := 100
const BASE_STAKE := 200
## Navýšení vkladu při plné závislosti.
const DEP_STAKE := 800
## Kolik z nevyhrané ztráty postava zkusí „vyhrát zpátky“ jedním vkladem (× závislost).
const CHASE_SHARE := 0.5
const MAX_STAKE := 5000
## Podíl rozpočtu, který postava nejvýš vsadí: 25 % bez závislosti, až 75 % při plné.
const FUNDS_FRAC_BASE := 0.25
const FUNDS_FRAC_DEP := 0.5
## Denní limit počtu vkladů na osobu (limit provozovatele; zároveň pojistka proti spamu příkazů v MP).
const DAY_BETS_MAX := 8

# ------------------------------------------------------------------ výsledek (house edge ~ −10 %)
const WIN_P := 0.40
const WIN_MULT := 2
const BIG_P := 0.012
const BIG_MULT := 8
## Podíl proher, které vypadají jako „skoro výhra“.
const NEAR_MISS_P := 0.3

# ------------------------------------------------------------------ odhalení, vyloučení
## Od jaké tajené ztráty si toho domácnost může všimnout.
const REVEAL_MIN := 1000
const REVEAL_BASE_P := 0.06
const REVEAL_SCALE_P := 0.3
const REVEAL_OVERDUE_P := 0.2
const EXCLUDE_DAYS := 60
## Honění ztrát bez sázení slábne (Grok #586): den bez vkladu (do večerní kontroly) → ×0,85.
const CHASE_DECAY := 0.85
const RELAPSE_WINDOW := 30

# ------------------------------------------------------------------ limity
const MAX_PEOPLE := 256
const MAX_NAME := 64
const DAY_MIN := -1000000
const DAY_MAX := 100000000
const AMOUNT_MAX := 100000000
const COUNT_MAX := 2000000000

const GAMBLING_ACTIONS := ["gamble", "confess_gambling", "self_exclude"]
const REC_KEYS := ["net", "week_net", "week_start", "chase", "hidden", "bets", "wins", "big", "day", "day_bets",
	"exclude_until", "excludes", "excl_end", "reveals", "confessions", "relapses", "ai_day"]
const STAT_KEYS := ["bets", "staked", "paid_out", "wins", "big_wins", "near_misses", "reveals", "confessions",
	"excludes", "relapses", "blocked"]
const TOP_KEYS := ["version", "people", "stats"]

var people := {}     # jméno -> záznam (REC_KEYS)
var stats := {}
var load_note := ""


func _init() -> void:
	reset_stats()


func reset_stats() -> void:
	stats = {}
	for k in STAT_KEYS:
		stats[k] = 0


func _stat(k: String, d: int = 1) -> void:
	stats[k] = mini(int(stats.get(k, 0)) + d, COUNT_MAX)


static func _valid_name(n) -> bool:
	if typeof(n) != TYPE_STRING:
		return false
	var s := String(n)
	return s != "" and s.length() <= MAX_NAME and s.find(">") < 0 and s.find("\n") < 0


static func day_of(now: float) -> int:
	return Career.day_of(now)


static func _new_rec() -> Dictionary:
	return {"net": 0, "week_net": 0, "week_start": DAY_MIN, "chase": 0, "hidden": 0, "bets": 0, "wins": 0, "big": 0,
		"day": DAY_MIN, "day_bets": 0, "exclude_until": DAY_MIN, "excludes": 0, "excl_end": DAY_MIN, "reveals": 0,
		"confessions": 0, "relapses": 0, "ai_day": DAY_MIN}


## Záznam osoby (vytvoří ho jen, když je místo; jinak vrací prázdný slovník).
func rec(who: String, create: bool = false) -> Dictionary:
	if people.has(who):
		return people[who]
	if not create or not _valid_name(who) or people.size() >= MAX_PEOPLE:
		return {}
	people[who] = _new_rec()
	return people[who]


func hidden_of(who: String) -> int:
	return int(rec(who).get("hidden", 0))


func chase_of(who: String) -> int:
	return int(rec(who).get("chase", 0))


func excluded(who: String, day: int) -> bool:
	var r := rec(who)
	return not r.is_empty() and int(r["exclude_until"]) >= day


## Počet vkladů dnes (den se přepíná líně – záznam drží jen poslední den).
func bets_today(who: String, day: int) -> int:
	var r := rec(who)
	if r.is_empty() or int(r["day"]) != day:
		return 0
	return int(r["day_bets"])


# ------------------------------------------------------------------ vklad a výsledek

## Kolik by postava teď vsadila (0 = nemá z čeho). dep = závislost na sázení 0..1 (Substances).
func stake_for(who: String, funds: int, dep: float) -> int:
	if funds < MIN_STAKE:
		return 0
	dep = clampf(dep if is_finite(dep) else 0.0, 0.0, 1.0)
	var want := float(BASE_STAKE) + float(DEP_STAKE) * dep + float(chase_of(who)) * CHASE_SHARE * dep
	var cap := float(funds) * (FUNDS_FRAC_BASE + FUNDS_FRAC_DEP * dep)
	var stake := int(floor(minf(minf(want, cap), float(MAX_STAKE))))
	return clampi(stake, MIN_STAKE, mini(MAX_STAKE, funds))


## Kód důvodu, proč akce teď nejde ("" = jde). ctx: {"age": int, "funds": int, "content": bool}.
func command_block(who: String, action_id: String, now: float, ctx: Dictionary) -> String:
	if not GAMBLING_ACTIONS.has(action_id) or not _valid_name(who):
		return "unknown"
	if int(ctx.get("age", 0)) < 18:
		return "minor"
	if not bool(ctx.get("content", true)):
		return "content"
	var day := day_of(now)
	match action_id:
		"gamble":
			if excluded(who, day):
				return "excluded"
			if bets_today(who, day) >= DAY_BETS_MAX:
				return "day_cap"
			if int(ctx.get("funds", 0)) < MIN_STAKE:
				return "no_money"
		"confess_gambling":
			if hidden_of(who) <= 0:
				return "no_secret"
		"self_exclude":
			if excluded(who, day):
				return "excluded"
			var r := rec(who)
			if r.is_empty() or int(r["bets"]) <= 0:
				return "never_bet"
	return ""


static func block_text(code: String) -> String:
	return {"excluded": "Jsi v rejstříku vyloučených – sázkovka tě nepustí.",
		"day_cap": "Dnešní limit vkladů je vyčerpaný.", "no_money": "V rozpočtu nejsou peníze ani na vklad.",
		"no_secret": "Nemáš co přiznávat.", "never_bet": "Nikdy jsi nesázel(a) – není se z čeho vylučovat.",
		"minor": "Tohle může jen dospělý.", "content": "Téma závislostí je v nastavení vypnuté."}.get(code, "Tohle teď nejde.")


func _roll_week(r: Dictionary, day: int) -> void:
	var ws := day - (Career.weekday_of(day))
	if int(r["week_start"]) != ws:
		r["week_start"] = ws
		r["week_net"] = 0


## Vsadí a vyhodnotí. roll / roll2 v 0..1 (z RNG postavy), dep = závislost 0..1. Vrací
## {ok, reason, stake, payout, outcome ("win"/"big"/"loss"), near_miss, chase, relapse, hidden}.
func bet(who: String, wallet, now: float, dep: float, roll: float, roll2: float) -> Dictionary:
	var day := day_of(now)
	var block := command_block(who, "gamble", now, {"age": 18, "funds": int(wallet.funds), "content": true})
	if block != "":
		_stat("blocked")
		return {"ok": false, "reason": block}
	var r := rec(who, true)
	if r.is_empty():
		return {"ok": false, "reason": "unknown"}
	var stake := stake_for(who, int(wallet.funds), dep)
	if stake <= 0:
		_stat("blocked")
		return {"ok": false, "reason": "no_money"}
	var took := -int(wallet.adjust_funds(-stake, now, "cash_out", ""))
	if took <= 0:
		_stat("blocked")
		return {"ok": false, "reason": "no_money"}
	stake = took
	if int(r["day"]) != day:
		r["day"] = day
		r["day_bets"] = 0
	r["day_bets"] = int(r["day_bets"]) + 1
	_roll_week(r, day)
	# Relaps: první sázka v okně po skončeném vyloučení (stud, ne trest). Okno se jednou sázkou uzavře.
	var relapse := int(r["excl_end"]) != DAY_MIN and day > int(r["excl_end"]) and day - int(r["excl_end"]) <= RELAPSE_WINDOW
	if relapse:
		r["relapses"] = int(r["relapses"]) + 1
		r["excl_end"] = DAY_MIN
		_stat("relapses")
	var chase_before := int(r["chase"])
	roll = clampf(roll if is_finite(roll) else 1.0, 0.0, 1.0)
	roll2 = clampf(roll2 if is_finite(roll2) else 1.0, 0.0, 1.0)
	var outcome := "loss"
	var payout := 0
	if roll < BIG_P:
		outcome = "big"
		payout = stake * BIG_MULT
	elif roll < BIG_P + WIN_P:
		outcome = "win"
		payout = stake * WIN_MULT
	var near := outcome == "loss" and roll2 < NEAR_MISS_P
	if payout > 0:
		payout = int(wallet.adjust_funds(payout, now, "cash_in", ""))
	var delta := payout - stake
	r["net"] = clampi(int(r["net"]) + delta, -AMOUNT_MAX, AMOUNT_MAX)
	r["week_net"] = clampi(int(r["week_net"]) + delta, -AMOUNT_MAX, AMOUNT_MAX)
	# Honění ztrát: prohra navyšuje, co „musí vyhrát zpátky“; výhra to umaže (a chuť zůstane).
	r["chase"] = clampi(int(r["chase"]) - delta, 0, AMOUNT_MAX)
	# Tajená prohra: čistá ztráta od posledního odhalení / přiznání (výhra ji zmenšuje, pod nulu nejde).
	r["hidden"] = clampi(int(r["hidden"]) - delta, 0, AMOUNT_MAX)
	r["bets"] = mini(int(r["bets"]) + 1, COUNT_MAX)
	_stat("bets")
	_stat("staked", stake)
	if payout > 0:
		r["wins"] = mini(int(r["wins"]) + 1, COUNT_MAX)
		_stat("wins")
		_stat("paid_out", payout)
	if outcome == "big":
		r["big"] = mini(int(r["big"]) + 1, COUNT_MAX)
		_stat("big_wins")
	if near:
		_stat("near_misses")
	return {"ok": true, "reason": "", "stake": stake, "payout": payout, "outcome": outcome, "near_miss": near,
		"chase": int(r["chase"]), "chase_before": chase_before, "relapse": relapse, "hidden": int(r["hidden"])}


# ------------------------------------------------------------------ odhalení, přiznání, vyloučení

## Denní šance, že si domácnost všimne tajených proher (0 = pod prahem). overdue = domácnost má účty po splatnosti.
func reveal_chance(who: String, weekly_cost: int, overdue: bool) -> float:
	var h := hidden_of(who)
	if h < REVEAL_MIN:
		return 0.0
	var p := REVEAL_BASE_P + REVEAL_SCALE_P * clampf(float(h) / float(maxi(1, weekly_cost)), 0.0, 1.0)
	if overdue:
		p += REVEAL_OVERDUE_P
	return clampf(p, 0.0, 0.75)


## Odhalení zvenku (vrací tajenou částku, 0 = nic). Honění ztrát zůstává – to je v hlavě, ne v knize.
func reveal(who: String) -> int:
	var r := rec(who)
	if r.is_empty() or int(r["hidden"]) <= 0:
		return 0
	var h := int(r["hidden"])
	r["hidden"] = 0
	r["reveals"] = mini(int(r["reveals"]) + 1, COUNT_MAX)
	_stat("reveals")
	return h


func confess(who: String) -> int:
	var r := rec(who)
	if r.is_empty() or int(r["hidden"]) <= 0:
		return 0
	var h := int(r["hidden"])
	r["hidden"] = 0
	r["confessions"] = mini(int(r["confessions"]) + 1, COUNT_MAX)
	_stat("confessions")
	return h


func self_exclude(who: String, now: float) -> bool:
	var day := day_of(now)
	var r := rec(who)
	if r.is_empty() or int(r["bets"]) <= 0 or excluded(who, day):
		return false
	r["exclude_until"] = day + EXCLUDE_DAYS
	r["excl_end"] = day + EXCLUDE_DAYS
	r["excludes"] = mini(int(r["excludes"]) + 1, COUNT_MAX)
	# Rozhodnutí přestat: honění ztrát se „odepíše“ (ztráta zůstává ztrátou, ale už se nehoní).
	r["chase"] = 0
	_stat("excludes")
	return true


## Denní útlum honění ztrát, když dnes nevsadil(a). Volá GamblingHooks.tick jednou denně.
func chase_decay(who: String, day: int) -> void:
	var r := rec(who)
	if r.is_empty() or int(r["chase"]) <= 0 or int(r["day"]) == day:
		return
	r["chase"] = int(floor(float(r["chase"]) * CHASE_DECAY))


# ------------------------------------------------------------------ AI

func ai_pending(who: String, now: float) -> bool:
	return int(rec(who).get("ai_day", DAY_MIN)) != day_of(now)


## Denní rozhodnutí o cestě ven (sázení samo vybírá planner podle chuti). inp: honesty 0..1, impulsive 0..1,
## dep 0..1, barrier 0..1 (deprese brzdí), roll, roll2. Vrací "confess_gambling" / "self_exclude" / "".
func ai_choice(who: String, inp: Dictionary, now: float) -> String:
	var r := rec(who)
	if r.is_empty() or not ai_pending(who, now):
		return ""
	r["ai_day"] = day_of(now)
	var honesty := clampf(float(inp.get("honesty", 0.5)), 0.0, 1.0)
	var impulsive := clampf(float(inp.get("impulsive", 0.0)), 0.0, 1.0)
	var dep := clampf(float(inp.get("dep", 0.0)), 0.0, 1.0)
	var barrier := clampf(float(inp.get("barrier", 0.0)), 0.0, 1.0)
	var roll := float(inp.get("roll", 1.0))
	var roll2 := float(inp.get("roll2", 1.0))
	var ctx := {"age": 18, "funds": 0, "content": true}
	if command_block(who, "confess_gambling", now, ctx) == "" and honesty >= 0.5 \
			and roll < 0.04 + 0.12 * clampf(float(hidden_of(who)) / 5000.0, 0.0, 1.0):
		return "confess_gambling"
	# Sebevyloučení: až když už to někdo ví (odhalení / přiznání) a závislost je znát; impulzivita a deprese brzdí.
	if command_block(who, "self_exclude", now, ctx) == "" and dep > 0.35 \
			and int(r["reveals"]) + int(r["confessions"]) > 0 \
			and roll2 < 0.12 * (1.0 - 0.6 * impulsive) * (1.0 - barrier):
		return "self_exclude"
	return ""


# ------------------------------------------------------------------ HUD

static func kr(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("−" if v < 0 else "+" if v > 0 else "") + s + out + " kr"


## Soukromé řádky (jen vlastník). Bez kurzů, bez „tipů“ – jen bilance a důsledky.
func private_lines(who: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	var r := rec(who)
	if r.is_empty() or int(r["bets"]) <= 0:
		return out
	var day := day_of(now)
	var ws := day - Career.weekday_of(day)
	var wk := int(r["week_net"]) if int(r["week_start"]) == ws else 0
	out.append("Sázení: tento týden %s, celkem %s" % [kr(wk), kr(int(r["net"]))])
	if int(r["hidden"]) > 0:
		out.append("Doma nikdo neví, že jsem prosázel(a) %s" % kr(int(r["hidden"])).trim_prefix("+"))
	if int(r["chase"]) >= MIN_STAKE and not excluded(who, day):
		out.append("V hlavě: musím vyhrát zpátky %s" % kr(int(r["chase"])).trim_prefix("+"))
	if excluded(who, day):
		out.append("Rejstřík vyloučených: ještě %d dní" % (int(r["exclude_until"]) - day + 1))
	elif int(r["excl_end"]) != DAY_MIN and day > int(r["excl_end"]) and day - int(r["excl_end"]) <= RELAPSE_WINDOW:
		out.append("Vyloučení skončilo – teď je to nejkřehčí období")
	return out


# ------------------------------------------------------------------ ukládání

func to_dict() -> Dictionary:
	return {"version": VERSION, "people": people.duplicate(true), "stats": stats.duplicate(true)}


static func _intlike(v) -> bool:
	return typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and is_finite(v) and floorf(v) == v)


static func _int_in(v, lo: int, hi: int) -> bool:
	return _intlike(v) and int(v) >= lo and int(v) <= hi


static func _exact_keys(d, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != keys.size():
		return false
	for k in d.keys():
		if typeof(k) != TYPE_STRING or not keys.has(k):
			return false
	return true


static func _valid_rec(r) -> bool:
	if not _exact_keys(r, REC_KEYS):
		return false
	for k in ["net", "week_net"]:
		if not _int_in(r[k], -AMOUNT_MAX, AMOUNT_MAX):
			return false
	for k in ["chase", "hidden"]:
		if not _int_in(r[k], 0, AMOUNT_MAX):
			return false
	for k in ["bets", "wins", "big", "excludes", "reveals", "confessions", "relapses"]:
		if not _int_in(r[k], 0, COUNT_MAX):
			return false
	for k in ["week_start", "day", "exclude_until", "excl_end", "ai_day"]:
		if not _int_in(r[k], DAY_MIN, DAY_MAX):
			return false
	if not _int_in(r["day_bets"], 0, DAY_BETS_MAX):
		return false
	# Konzistence: výher nemůže být víc než sázek, velkých víc než výher.
	return int(r["wins"]) <= int(r["bets"]) and int(r["big"]) <= int(r["wins"])


## Striktní kontrola uloženého snímku (hostile save).
static func validate_snapshot(d) -> bool:
	if not _exact_keys(d, TOP_KEYS):
		return false
	if not _int_in(d["version"], VERSION, VERSION):
		return false
	if typeof(d["people"]) != TYPE_DICTIONARY or d["people"].size() > MAX_PEOPLE:
		return false
	for n in d["people"].keys():
		if not _valid_name(n) or not _valid_rec(d["people"][n]):
			return false
	if not _exact_keys(d["stats"], STAT_KEYS):
		return false
	for k in STAT_KEYS:
		if not _int_in(d["stats"][k], 0, COUNT_MAX):
			return false
	return true


func clear() -> void:
	people = {}
	reset_stats()


## Načtení: prázdné / chybějící = čistý start; neplatný nebo budoucí snímek se celý zahodí (load_note).
func from_dict(d) -> void:
	clear()
	load_note = ""
	if typeof(d) != TYPE_DICTIONARY:
		load_note = "type"
		return
	if d.is_empty():
		return
	if _intlike(d.get("version")) and int(d["version"]) > VERSION:
		load_note = "future_version"
		return
	if not validate_snapshot(d):
		load_note = "invalid"
		return
	for n in d["people"].keys():
		var src: Dictionary = d["people"][n]
		var r := {}
		for k in REC_KEYS:
			r[k] = int(src[k])
		people[String(n)] = r
	for k in STAT_KEYS:
		stats[k] = int(d["stats"][k])
