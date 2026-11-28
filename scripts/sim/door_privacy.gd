extends RefCounted
## DoorPrivacy (B4b-2, 25. 11. 2026; v2 B4b-3, 26. 11. 2026) – kdo se zamkl kvůli soukromí, kdo mu klepe na dveře,
## kdo se s kým pohádal (trucování) a které dveře jsou vyražené.
## Čistá data a čistá pravidla (bez scény); dopady na postavy a parcelu dělá PrivacyHooks (scripts/sim/privacy_hooks.gd).
## Žije v HouseholdDynamics.privacy a ukládá se se savem (dynamics.privacy v2, striktní validate_snapshot, migrace v1).
##
## Pravidla:
##   * AI postava se zamyká sama jen u soukromých činností: sprcha, stažení do postele („hide“ – chce být sám/sama),
##     spánek (spánek v posteli / zdřímnutí). Jen dveřmi, které opravdu uzavírají malou místnost (LotGrid.enclosing_door),
##     jen když dveře nejsou zamčené a zámek nikoho jiného nezavře (LotGrid.check_lock – lock_traps / lock_seals).
##   * B4b-3: stáhne-li se postava do postele krátce po hádce, je to trucování („sulk“): zámek nese, s kým se hádala
##     (from). Tomu otevře jen výjimečně (sulk_open_chance), ostatním jako při „chce být o samotě“.
##   * Zámek se sám uvolní po konci činnosti, při odchodu z parcely, když postava zmizí, nebo po pojistce REASONS.max.
##     Když zámek mezitím změnil někdo jiný (hráč), záznam se jen zapomene – cizí rozhodnutí se nepřepisuje.
##   * Zaklepání: odpověď podle činnosti, vztahu a osamělosti (answer). Hráčova postava v síťové hře neodpovídá
##     automaticky – dostane soukromé upozornění a rozhoduje hráč (zámek v režimu zařizování).
##   * B4b-3: vyražené dveře (broken) nejdou zamknout, dokud je někdo nezaplatí (REPAIR_COST) – ručně nebo zámečník
##     po AUTO_REPAIR_AFTER, a to jen když na to domácnost má.
##   * Nic z toho hra neodměňuje ani netrestá navíc: odmítnutí bolí ve vztahu, otevření je drobný kontakt.

const VERSION := 2
## Důvod zámku -> pojistka (herní minuty) a popis pro HUD.
const REASONS := {
	"shower": {"max": 90.0, "label": "sprcha"},
	"hide": {"max": 240.0, "label": "chce být o samotě"},
	"sleep": {"max": 720.0, "label": "spánek"},
	"sulk": {"max": 180.0, "label": "trucuje po hádce"},
}
## Akce, při kterých se AI samo zamkne.
const ACTION_REASON := {"shower": "shower", "hide": "hide", "sleep": "sleep", "nap": "sleep"}
const MAX_LOCKS := 16
## Jednomu člověku se klepe nejvýš jednou za tolik minut (jinak AI buší v cyklu).
const KNOCK_COOLDOWN := 30.0
const MAX_KNOCKS := 64
## Upozornění „na dveře klepe X“ v HUD zamčené postavy.
const NOTICE_MINUTES := 60.0
const NOTICE_MAX := 4
const KEY_MAX_LEN := 64
const TIME_MAX := 1.0e9
## B4b-3: paměť poslední hádky (kdo s kým, kdy) – tak dlouho po hádce je stažení do postele trucováním.
const CONFLICT_TTL := 120.0
const MAX_CONFLICTS := 32
## B4b-3: vyražené dveře.
const MAX_BROKEN := 16
const REPAIR_COST := 1800
## Zámečník přijde sám až po dni – a jen když domácnost na opravu má.
const AUTO_REPAIR_AFTER := 1440.0
## Vyrazit dveře jde jen zblízka (vzdálenost postavy od středu dveří, m).
const FORCE_DIST := 1.8
const OID_MAX := 1000000000
const STAT_KEYS := ["auto_locks", "auto_unlocks", "expired", "dropped", "knocks", "open", "wait", "refuse", "unheard", "player",
	"sulks", "forced", "repaired", "auto_repaired"]
const STAT_KEYS_V1 := ["auto_locks", "auto_unlocks", "expired", "dropped", "knocks", "open", "wait", "refuse", "unheard", "player"]
const TOP_KEYS := ["version", "locks", "conflicts", "broken", "stats"]
const TOP_KEYS_V1 := ["version", "locks", "stats"]
const LOCK_KEYS := ["oid", "since", "until", "reason", "from"]
const LOCK_KEYS_V1 := ["oid", "since", "until", "reason"]
const CONFLICT_KEYS := ["with", "t"]
const BROKEN_KEYS := ["oid", "t", "by"]
const ANSWERS := ["open", "wait", "refuse", "unheard", "player"]

## klíč postavy (jméno uzlu) -> {"oid": int, "since": float, "until": float, "reason": String, "from": String}
var locks := {}
## klíč postavy -> {"with": klíč druhé postavy, "t": čas hádky} (ukládá se – trucování po načtení pokračuje)
var conflicts := {}
## oid dveří -> {"t": čas vyražení, "by": klíč postavy} (ukládá se jako pole záznamů)
var broken := {}
## "klepající>zamčený" -> čas posledního zaklepání (neukládá se – krátkodobé)
var knocks := {}
## klíč zamčené postavy -> [{"who": String, "t": float, "answer": String}] (neukládá se – jen HUD)
var notices := {}
## klíč postavy -> den, kdy naposledy (AI) vyrazila dveře (neukládá se – jen brzda AI)
var force_day := {}
var stats := {}
var load_note := ""


func _init() -> void:
	clear()


func clear() -> void:
	locks.clear()
	conflicts.clear()
	broken.clear()
	knocks.clear()
	notices.clear()
	force_day.clear()
	stats = {}
	for k in STAT_KEYS:
		stats[k] = 0


## Důvod soukromí pro akci ("" = akce se nezamyká).
static func reason_for(action_id: String) -> String:
	return String(ACTION_REASON.get(action_id, ""))


static func valid_key(k: Variant) -> bool:
	if typeof(k) != TYPE_STRING:
		return false
	var s := String(k)
	if s == "" or s == "*" or s.length() > KEY_MAX_LEN:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 32 or c == 127 or (c >= 0x80 and c < 0xA0) or (c >= 0x200B and c <= 0x200F) or (c >= 0x202A and c <= 0x202E) \
				or (c >= 0x2066 and c <= 0x2069) or c == 0xFEFF or c == 0x2028 or c == 0x2029:
			return false
	return true


static func _valid_time(now: float) -> bool:
	return is_finite(now) and now >= 0.0 and now <= TIME_MAX


func has_lock(who: String) -> bool:
	return locks.has(who)


func lock_of(who: String) -> Dictionary:
	return locks.get(who, {})


## Záznam, kterým dveřmi oid se kdo zamkl ("" = nikdo).
func who_locked(oid: int) -> String:
	for k in locks:
		if int(locks[k]["oid"]) == oid:
			return String(k)
	return ""


## Zapíše automatický zámek. Vrací false, když nejde (neplatné vstupy, plno, postava už zamčená, dveře obsazené,
## vyražené dveře). from = s kým se postava pohádala (jen u „sulk“; jinak se ignoruje).
func record(who: String, oid: int, now: float, reason: String, from: String = "") -> bool:
	if not valid_key(who) or oid <= 0 or oid > OID_MAX or not REASONS.has(reason) or not _valid_time(now):
		return false
	if locks.has(who) or locks.size() >= MAX_LOCKS or who_locked(oid) != "" or broken.has(oid):
		return false
	var f := ""
	if reason == "sulk":
		if not valid_key(from) or from == who:
			return false
		f = from
	locks[who] = {"oid": oid, "since": now, "until": minf(now + float(REASONS[reason]["max"]), TIME_MAX), "reason": reason, "from": f}
	stats["auto_locks"] += 1
	if reason == "sulk":
		stats["sulks"] += 1
	return true


## Zapomene zámek postavy; vrací jeho záznam ({} = nebyl).
func release(who: String) -> Dictionary:
	if not locks.has(who):
		return {}
	var rec: Dictionary = locks[who]
	locks.erase(who)
	notices.erase(who)
	return rec


## Postavy, kterým vypršela pojistka (čas v budoucnu po přetočení hodin = zatím nevypršelo).
func expired(now: float) -> Array:
	var out: Array = []
	var keys := locks.keys()
	keys.sort()
	for k in keys:
		if now >= float(locks[k]["until"]):
			out.append(String(k))
	return out


# ---------------------------------------------------------------- hádky (trucování)

## Hádka nebo urážka mezi a a b: oba si zapamatují, s kým a kdy. Novější hádka přepíše starší.
func note_conflict(a: String, b: String, now: float) -> bool:
	if not valid_key(a) or not valid_key(b) or a == b or not _valid_time(now):
		return false
	for pair in [[a, b], [b, a]]:
		var who: String = pair[0]
		# Smazat a vložit znovu → nejstarší záznam je první (vytlačuje se při plné paměti).
		conflicts.erase(who)
		conflicts[who] = {"with": String(pair[1]), "t": now}
	while conflicts.size() > MAX_CONFLICTS:
		conflicts.erase(conflicts.keys()[0])
	return true


## S kým se postava nedávno pohádala ("" = s nikým / dávno / hádka je „v budoucnu“ po přetočení hodin).
func sulk_partner(who: String, now: float) -> String:
	if not conflicts.has(who):
		return ""
	var c: Dictionary = conflicts[who]
	var age := now - float(c["t"])
	if age < 0.0 or age > CONFLICT_TTL:
		return ""
	return String(c["with"])


## Čerstvost hádky 1 (právě teď) → 0 (po CONFLICT_TTL). 0 = žádná.
func conflict_freshness(who: String, now: float) -> float:
	if sulk_partner(who, now) == "":
		return 0.0
	return clampf(1.0 - (now - float(conflicts[who]["t"])) / CONFLICT_TTL, 0.0, 1.0)


## Zapomene hádky, které už nic neznamenají (tick; po přetočení hodin zpět se nemaže nic).
func prune_conflicts(now: float) -> int:
	var gone: Array = []
	for k in conflicts:
		if now - float(conflicts[k]["t"]) > CONFLICT_TTL:
			gone.append(k)
	for k in gone:
		conflicts.erase(k)
	return gone.size()


# ---------------------------------------------------------------- vyražené dveře

func is_broken(oid: int) -> bool:
	return broken.has(oid)


## Zapíše vyražené dveře. false = neplatné vstupy, už rozbité, plno.
func break_door(oid: int, by: String, now: float) -> bool:
	if oid <= 0 or oid > OID_MAX or not valid_key(by) or not _valid_time(now) or broken.has(oid) or broken.size() >= MAX_BROKEN:
		return false
	broken[oid] = {"t": now, "by": by}
	# Případný záznam soukromí na těch dveřích zaniká (zámek už nedrží).
	var w := who_locked(oid)
	if w != "":
		release(w)
	stats["forced"] += 1
	return true


## Opraví dveře. auto = zámečník (statistika zvlášť). false = nebyly rozbité.
func repair(oid: int, auto: bool = false) -> bool:
	if not broken.has(oid):
		return false
	broken.erase(oid)
	stats["auto_repaired" if auto else "repaired"] += 1
	return true


## Dveře, ke kterým by už měl přijít zámečník (nejstarší první; po přetočení hodin zpět nic).
func due_repairs(now: float) -> Array:
	var out: Array = []
	var ks := broken.keys()
	ks.sort()
	for oid in ks:
		var age := now - float(broken[oid]["t"])
		if age >= AUTO_REPAIR_AFTER:
			out.append(int(oid))
	return out


## Smí AI postava dnes ještě vyrazit dveře? (nejvýš jednou denně)
func can_force_today(who: String, day: int) -> bool:
	return int(force_day.get(who, -1)) != day


func note_force_day(who: String, day: int) -> void:
	force_day.erase(who)
	force_day[who] = day
	while force_day.size() > MAX_CONFLICTS:
		force_day.erase(force_day.keys()[0])


# ---------------------------------------------------------------- klepání

## Smí `knocker` teď zaklepat na `locked`? (cooldown; po přetočení hodin zpět se smí)
func can_knock(knocker: String, locked: String, now: float) -> bool:
	var key := knocker + ">" + locked
	if not knocks.has(key):
		return true
	var last := float(knocks[key])
	return now < last or now - last >= KNOCK_COOLDOWN


func note_knock(knocker: String, locked: String, who_display: String, now: float, answer: String) -> void:
	var key := knocker + ">" + locked
	# Smazat a vložit znovu → slovník drží pořadí podle posledního zaklepání (nejstarší se maže první).
	knocks.erase(key)
	knocks[key] = now
	while knocks.size() > MAX_KNOCKS:
		knocks.erase(knocks.keys()[0])
	stats["knocks"] += 1
	if ANSWERS.has(answer):
		stats[answer] += 1
	var arr: Array = notices.get(locked, [])
	arr.append({"who": who_display.left(KEY_MAX_LEN), "t": now, "answer": answer})
	while arr.size() > NOTICE_MAX:
		arr.pop_front()
	notices[locked] = arr


## Čerstvá upozornění pro zamčenou postavu (nejstarší první).
func fresh_notices(who: String, now: float) -> Array:
	var out: Array = []
	for n in notices.get(who, []):
		var age := now - float(n["t"])
		if age >= 0.0 and age <= NOTICE_MINUTES:
			out.append(n)
	return out


## Šance, že člověk zamčený kvůli tomu, že chce být sám, otevře. rel = vztah k tomu, kdo klepe (−100..100),
## social = potřeba společnosti (0 = osamělý, 100 = nasycený), partner = jsou spolu.
static func open_chance(rel: float, social: float, partner: bool) -> float:
	if rel <= -30.0:
		return 0.0
	var p := 0.1 + maxf(rel, 0.0) / 100.0 * 0.55 + (1.0 - clampf(social, 0.0, 100.0) / 100.0) * 0.25
	if partner:
		p += 0.1
	return clampf(p, 0.05, 0.85)


## B4b-3: šance, že trucující otevře právě tomu, s kým se pohádal(a). forgive = Traits.sum_param(…, "forgiveness")
## (typicky −0,2..0,2). Nejvýš 35 % – zrovna se hádali.
static func sulk_open_chance(rel: float, forgive: float) -> float:
	if rel <= -30.0:
		return 0.0
	var f := clampf(forgive if is_finite(forgive) else 0.0, -0.2, 0.2)
	return clampf(0.04 + maxf(rel, 0.0) / 100.0 * 0.25 + f * 0.5, 0.0, 0.35)


## Odpověď na zaklepání. reason = důvod zámku ("" = ruční osobní zámek), asleep = opravdu spí,
## roll = náhoda 0..1 (volající ji bere z RNG zamčené postavy → deterministické).
## opponent = klepe ten, s kým se trucující pohádal(a); forgive = odpouštění trucujícího.
## open = odemkne; wait = „moment“ (bez újmy); refuse = odmítne (bolí); unheard = spí, neslyší.
static func answer(reason: String, asleep: bool, rel: float, social: float, partner: bool, roll: float,
		opponent: bool = false, forgive: float = 0.0) -> String:
	if reason == "sleep":
		if asleep:
			# Probudí se jen zřídka – a pak je nevrlý(á).
			return "unheard" if roll < 0.8 else "refuse"
		return "refuse"
	if reason == "shower":
		return "wait"
	if reason == "sulk":
		if opponent:
			return "open" if roll < sulk_open_chance(rel, forgive) else "refuse"
		return "open" if roll < open_chance(rel, social, partner) else "refuse"
	if reason == "hide":
		return "open" if roll < open_chance(rel, social, partner) else "refuse"
	# Ruční zámek (hráčův příkaz nebo starší stav): AI se nevzdá vlastního rozhodnutí.
	return "refuse"


## B4b-3: šance, že AI postava odmítnutá za zamčenými dveřmi je vyrazí. anger = vztek 0..100, rel = vztah
## k zamčenému, impulsive = síla rysu impulzivity 0..1, opponent = zamčený trucuje kvůli hádce s ní.
## Pod vztekem 60 nebo nad vztahem 20 nikdy; jinak nejvýš 50 %.
static func force_chance(anger: float, rel: float, impulsive: float, opponent: bool) -> float:
	if not is_finite(anger) or not is_finite(rel) or anger < 60.0 or rel > 20.0:
		return 0.0
	var p := 0.06 + (minf(anger, 100.0) - 60.0) / 40.0 * 0.2 + clampf(impulsive if is_finite(impulsive) else 0.0, 0.0, 1.0) * 0.2
	if opponent:
		p += 0.06
	if rel < -40.0:
		p += 0.04
	return clampf(p, 0.0, 0.5)


# ---------------------------------------------------------------- uložení

func to_dict() -> Dictionary:
	var br: Array = []
	var ks := broken.keys()
	ks.sort()
	for oid in ks:
		br.append({"oid": int(oid), "t": float(broken[oid]["t"]), "by": String(broken[oid]["by"])})
	return {"version": VERSION, "locks": locks.duplicate(true), "conflicts": conflicts.duplicate(true), "broken": br,
		"stats": stats.duplicate(true)}


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func _intlike(v) -> bool:
	return typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and is_finite(v) and floorf(v) == v)


static func _exact_keys(d, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != keys.size():
		return false
	for k in d.keys():
		if typeof(k) != TYPE_STRING or not keys.has(k):
			return false
	return true


static func _time_ok(v) -> bool:
	return _num(v) and float(v) >= 0.0 and float(v) <= TIME_MAX


static func _locks_ok(locks_d, lock_keys: Array) -> bool:
	if typeof(locks_d) != TYPE_DICTIONARY or locks_d.size() > MAX_LOCKS:
		return false
	var oids := {}
	for k in locks_d.keys():
		if not valid_key(k):
			return false
		var l = locks_d[k]
		if not _exact_keys(l, lock_keys):
			return false
		if not _intlike(l["oid"]) or int(l["oid"]) < 1 or int(l["oid"]) > OID_MAX or oids.has(int(l["oid"])):
			return false
		oids[int(l["oid"])] = true
		if typeof(l["reason"]) != TYPE_STRING or not REASONS.has(String(l["reason"])):
			return false
		if not _num(l["since"]) or not _num(l["until"]):
			return false
		var s := float(l["since"])
		var u := float(l["until"])
		if s < 0.0 or s > TIME_MAX or u < s or u - s > float(REASONS[String(l["reason"])]["max"]) + 0.001:
			return false
		if l.has("from"):
			if typeof(l["from"]) != TYPE_STRING:
				return false
			var f := String(l["from"])
			if String(l["reason"]) == "sulk":
				if not valid_key(f) or f == String(k):
					return false
			elif f != "":
				return false
	return true


static func _stats_ok(st, keys: Array) -> bool:
	if not _exact_keys(st, keys):
		return false
	for k in keys:
		if not _intlike(st[k]) or int(st[k]) < 0 or int(st[k]) > 1000000000:
			return false
	return true


## Platný snímek v1 (B4b-2) – jen pro migraci.
static func validate_snapshot_v1(d) -> bool:
	if not _exact_keys(d, TOP_KEYS_V1):
		return false
	if not _intlike(d["version"]) or int(d["version"]) != 1:
		return false
	if not _locks_ok(d["locks"], LOCK_KEYS_V1):
		return false
	for k in d["locks"].keys():
		# v1 neznal trucování
		if String(d["locks"][k]["reason"]) == "sulk":
			return false
	return _stats_ok(d["stats"], STAT_KEYS_V1)


static func validate_snapshot(d) -> bool:
	if not _exact_keys(d, TOP_KEYS):
		return false
	if not _intlike(d["version"]) or int(d["version"]) != VERSION:
		return false
	if not _locks_ok(d["locks"], LOCK_KEYS):
		return false
	var c = d["conflicts"]
	if typeof(c) != TYPE_DICTIONARY or c.size() > MAX_CONFLICTS:
		return false
	for k in c.keys():
		if not valid_key(k):
			return false
		var e = c[k]
		if not _exact_keys(e, CONFLICT_KEYS) or not valid_key(e["with"]) or String(e["with"]) == String(k) or not _time_ok(e["t"]):
			return false
	var b = d["broken"]
	if typeof(b) != TYPE_ARRAY or b.size() > MAX_BROKEN:
		return false
	var seen := {}
	for e in b:
		if not _exact_keys(e, BROKEN_KEYS):
			return false
		if not _intlike(e["oid"]) or int(e["oid"]) < 1 or int(e["oid"]) > OID_MAX or seen.has(int(e["oid"])):
			return false
		seen[int(e["oid"])] = true
		if not valid_key(e["by"]) or not _time_ok(e["t"]):
			return false
	# Vyražené dveře nedrží zámek – záznam soukromí na nich by byl nesmysl.
	for k in d["locks"].keys():
		if seen.has(int(d["locks"][k]["oid"])):
			return false
	return _stats_ok(d["stats"], STAT_KEYS)


## Převede platný snímek v1 na v2 (bez trucování, bez hádek, bez rozbitých dveří; nové statistiky 0).
static func migrate_v1(d: Dictionary) -> Dictionary:
	var out_locks := {}
	for k in d["locks"].keys():
		var l: Dictionary = d["locks"][k]
		out_locks[String(k)] = {"oid": int(l["oid"]), "since": float(l["since"]), "until": float(l["until"]),
			"reason": String(l["reason"]), "from": ""}
	var st := {}
	for k in STAT_KEYS:
		st[k] = int(d["stats"][k]) if STAT_KEYS_V1.has(k) else 0
	return {"version": VERSION, "locks": out_locks, "conflicts": {}, "broken": [], "stats": st}


## Načte snímek. Prázdný = čistý start; v1 se převede; budoucí verze nebo neplatný snímek se zahodí celý (load_note).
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
	if _intlike(d.get("version")) and int(d["version"]) == 1:
		if not validate_snapshot_v1(d):
			load_note = "invalid"
			return
		d = migrate_v1(d)
		# Pojistka (audit Gemini): převedený snímek musí projít stejnou kontrolou jako v2.
		if not validate_snapshot(d):
			load_note = "invalid"
			return
		load_note = "migrated_v1"
	elif not validate_snapshot(d):
		load_note = "invalid"
		return
	for k in d["locks"].keys():
		var l: Dictionary = d["locks"][k]
		locks[String(k)] = {"oid": int(l["oid"]), "since": float(l["since"]), "until": float(l["until"]),
			"reason": String(l["reason"]), "from": String(l["from"])}
	for k in d["conflicts"].keys():
		var e: Dictionary = d["conflicts"][k]
		conflicts[String(k)] = {"with": String(e["with"]), "t": float(e["t"])}
	for e in d["broken"]:
		broken[int(e["oid"])] = {"t": float(e["t"]), "by": String(e["by"])}
	for k in STAT_KEYS:
		stats[k] = int(d["stats"][k])
