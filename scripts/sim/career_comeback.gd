extends RefCounted
## CareerComeback – cesta zpátky do práce po pádu ((g) 15. 12. 2026 večer).
##
## Proč: vyhazov ani dlouhá nezaměstnanost nejsou v životě konec, ale návrat není zadarmo. Personalista vidí díru
## v životopise, čerstvý vyhazov a záznam v rejstříku. Nejvíc pomůže člověk, který se za tebe přimluví – a ten
## ručí vlastním jménem. Kdo zalže v pohovoru, má větší šanci, ale ve zkušební době se to může provalit. Kdo
## zkušební dobu ustojí, má za sebou skutečný comeback: ulehčí se mu, lidé o tom mluví a dobrý výkon mu vrátí
## dřívější zařazení. Nic z toho není jisté a nic se neodměňuje automaticky.
##
## Model (jen autorita, uvnitř HouseholdDynamics; náhodu dodává volající jako hody 0..1):
## - ZÁDRHEL (cause): vyhazov, výpověď (z vyhoření), konec ve zkušební době, provalená lež, dlouhá nezaměstnanost.
##   Pamatuje si obor a úroveň před pádem a nejlepší dosaženou úroveň (best).
## - DÍRA V ŽIVOTOPISE: od GAP_FREE_DAYS dní bez práce ubírá šanci při hledání (GAP_PER_DAY za den, strop GAP_MAX).
## - POVĚST: kladné pravdivé drby o postavě (GossipNetwork.reputation – „vyhrabal(a) se z toho“) přidají až REP_MAX.
## - DOPORUČENÍ: zaměstnaný dospělý s oboustranně dobrým vztahem se může přimluvit (AI rozhoduje hned podle
##   vztahu, svého postavení u šéfa a toho, co ví; postava jiného hráče dostane žádost a rozhodne sama akcí
##   vouch_job, jinak žádost po REQ_DAYS vyprší). Platné doporučení: +REF_BONUS a místo v oboru ručitele.
## - LEŽ V POHOVORU (job_search_lie): zamlčí vyhazov, rejstřík i díru (+LIE_BONUS). Ve zkušební době má každá
##   směna riziko prozrazení (vyšší s rejstříkem a po čerstvém vyhazovu) → okamžitý konec; ručitel to odnese.
## - ZKUŠEBNÍ DOBA: každé nové místo získané hledáním (PROBATION_SHIFTS směn). Druhá výtka v ní = konec.
##   Dokončená po zádrhelu = COMEBACK (+ vrácení o úroveň k best při dobrém výkonu).
##
## Data jsou soukromá (nereplikují se). Vlastník je vidí v soukromých řádcích HUD bez čísel.

const Career := preload("res://scripts/sim/career.gd")

const VERSION := 1
const ACTIONS := ["ask_reference", "vouch_job", "job_search_lie"]
const CAUSES := ["", "fired", "quit", "burnout_quit", "probation", "lie_caught", "long_gap"]
const CAUSE_LABEL := {"fired": "vyhazov", "quit": "výpověď", "burnout_quit": "odchod z vyhoření",
	"probation": "konec ve zkušební době", "lie_caught": "provalená lež", "long_gap": "dlouho bez práce"}

## Díra v životopise.
const GAP_FREE_DAYS := 7
const GAP_PER_DAY := 0.01
const GAP_MAX := 0.12
const LONG_GAP_DAYS := 14
## Pověst z drbů (součet víra × závažnost kladných drbů; jeden pevný drb comeback ≈ 0,25).
const REP_MAX := 0.06
const REP_FULL := 0.75
## Doporučení.
const REF_BONUS := 0.15
const REF_DAYS := 5
const REQ_DAYS := 1   # AFK hráč nesmí kandidáta blokovat dlouho (audit Gemini 15. 12. #7)
const ASK_GAP_DAYS := 2
const ASK_REL := 15.0        # kandidát → ručitel (koho vůbec poprosím)
const GIVE_REL := 20.0       # ručitel → kandidát (za koho se vůbec přimluvím)
const GIVE_MIN_BOSS := -15.0 # se šéfem na kordy se ručitel nepřimlouvá (nemá čím)
## Lež v pohovoru.
const LIE_BONUS := 0.05
const LIE_BASE_P := 0.05
const LIE_RECORD_P := 0.08
const LIE_FRESH_P := 0.04
## Prověrka probíhá jen v prvních směnách zkušební doby (pak už se nikdo neptá; audit Gemini 15. 12. #6).
const LIE_CHECK_SHIFTS := 5
## Zkušební doba.
const PROBATION_SHIFTS := 10
const PROBATION_MAX_WARN := 2
const RESTORE_PERF := 60.0
## Ručitel: dopady na jeho postavení a vztah.
const VOUCH_BOSS_WARN := 3.0
const VOUCH_BOSS_FAIL := 8.0
const VOUCH_BOSS_LIE := 10.0
const VOUCH_BOSS_PASS := 3.0
const VOUCH_REL_FAIL := 5.0
const VOUCH_REL_LIE := 8.0
const VOUCH_REL_PASS := 3.0
## Limity (hostile save / server).
const MAX_RECS := 256
const MAX_NAME := 64
const DAY_MIN := -1000000
const DAY_MAX := 100000000
const RECORD_KEYS := ["cause", "since", "track", "level", "best", "probation", "p_warn", "lied", "lie_risk", "voucher",
	"ref_by", "ref_track", "ref_until", "req_to", "req_until", "asked_day", "comebacks", "failed"]
const STAT_KEYS := ["setbacks", "asks", "refs_given", "refs_refused", "requests", "requests_expired", "lies",
	"lies_caught", "probations", "probation_failed", "comebacks", "restored", "searches_adjusted"]

var recs := {}   # jméno postavy -> záznam (RECORD_KEYS)
var stats := {}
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


static func _int(v, lo: int, hi: int, dflt: int) -> int:
	if _intlike(v):
		return clampi(int(v), lo, hi)
	return dflt


## Příznak ze vstupu: jen skutečné true (řetězec ani číslo se nepočítá).
static func _flag(d: Dictionary, k: String) -> bool:
	return typeof(d.get(k)) == TYPE_BOOL and bool(d[k])


static func blank() -> Dictionary:
	return {"cause": "", "since": DAY_MIN, "track": "", "level": 0, "best": 0, "probation": 0, "p_warn": 0,
		"lied": false, "lie_risk": 0.0, "voucher": "", "ref_by": "", "ref_track": "", "ref_until": DAY_MIN,
		"req_to": "", "req_until": DAY_MIN, "asked_day": DAY_MIN, "comebacks": 0, "failed": 0}


func ensure(n: String) -> bool:
	if recs.has(n) or not _valid_name(n) or recs.size() >= MAX_RECS:
		return false
	recs[n] = blank()
	return true


func rec(n: String) -> Dictionary:
	return recs.get(n, {})


func forget(n: String) -> void:
	recs.erase(n)
	for k in recs:
		var r: Dictionary = recs[k]
		if String(r["voucher"]) == n:
			r["voucher"] = ""
		if String(r["ref_by"]) == n:
			_clear_ref(r)
		if String(r["req_to"]) == n:
			_clear_req(r)


static func _clear_ref(r: Dictionary) -> void:
	r["ref_by"] = ""
	r["ref_track"] = ""
	r["ref_until"] = DAY_MIN


static func _clear_req(r: Dictionary) -> void:
	r["req_to"] = ""
	r["req_until"] = DAY_MIN


# ------------------------------------------------------------------ nezaměstnanost a zádrhel

## Postava přišla o práci (cause z CAUSES; "" = jen začátek nezaměstnanosti bez zádrhele, např. nikdy nepracovala).
## Vrací true, když vznikl nový zádrhel. Den nezaměstnanosti se nepřepisuje, pokud už běží.
func note_unemployed(n: String, day: int, cause: String, track: String = "", level: int = 0) -> bool:
	ensure(n)
	if not recs.has(n) or not cause in CAUSES:
		return false
	var r: Dictionary = recs[n]
	if int(r["since"]) == DAY_MIN or int(r["since"]) > day:
		r["since"] = day
	r["probation"] = 0
	r["p_warn"] = 0
	r["lied"] = false
	r["lie_risk"] = 0.0
	r["voucher"] = ""
	if track != "":
		r["track"] = track
		r["level"] = clampi(level, 0, 4)
		r["best"] = maxi(int(r["best"]), clampi(level, 0, 4))
	if cause == "":
		return false
	# Poslední zádrhel platí (vyhazov po dlouhé nezaměstnanosti je pro personalistu to podstatné).
	r["cause"] = cause
	stats["setbacks"] += 1
	return true


## Zaměstnaná postava: drží nejlepší dosaženou úroveň (pro vrácení po comebacku) a ukončí nezaměstnanost.
func note_employed(n: String, level: int) -> void:
	if not recs.has(n):
		return
	var r: Dictionary = recs[n]
	r["best"] = maxi(int(r["best"]), clampi(level, 0, 4))
	r["since"] = DAY_MIN


func gap_days(n: String, day: int) -> int:
	var r: Dictionary = recs.get(n, {})
	if r.is_empty() or int(r["since"]) == DAY_MIN or int(r["since"]) > day:
		return 0
	return day - int(r["since"])


func gap_penalty(n: String, day: int) -> float:
	return clampf(float(gap_days(n, day) - GAP_FREE_DAYS) * GAP_PER_DAY, 0.0, GAP_MAX)


static func rep_bonus(positive: float) -> float:
	return REP_MAX * clampf(_fin(positive, 0.0, 1000.0, 0.0) / REP_FULL, 0.0, 1.0)


func has_ref(n: String, day: int) -> bool:
	var r: Dictionary = recs.get(n, {})
	return not r.is_empty() and String(r["ref_by"]) != "" and int(r["ref_until"]) >= day


func pending_req(n: String, day: int) -> bool:
	var r: Dictionary = recs.get(n, {})
	return not r.is_empty() and String(r["req_to"]) != "" and int(r["req_until"]) >= day


## Je co zamlčet? (čerstvý vyhazov, záznam v rejstříku, díra v životopise.) Bez toho lež nedává smysl.
func has_something_to_hide(n: String, day: int, fresh_fired: bool, record_pen: float) -> bool:
	return fresh_fired or record_pen > 0.0 or gap_penalty(n, day) > 0.0 or String(rec(n).get("cause", "")) in ["lie_caught", "probation"]


## Úprava šance při hledání. inp: {"lie", "fresh_fired", "record_penalty", "rep_positive"}.
## Vrací {"bonus" (přičte se k p), "record_penalty" (předá se Career), "ignore_fresh", "pref" (obor doporučení / ""),
## "gap", "ref_by", "lie_risk"}.
func search_adjust(n: String, day: int, inp: Dictionary) -> Dictionary:
	ensure(n)
	var lie := _flag(inp, "lie")
	var fresh := _flag(inp, "fresh_fired")
	var rp := _fin(inp.get("record_penalty"), 0.0, 0.2, 0.0)
	var gap := gap_penalty(n, day)
	var out := {"bonus": 0.0, "record_penalty": rp, "ignore_fresh": false, "pref": "", "gap": gap, "ref_by": "", "lie_risk": 0.0}
	var b := rep_bonus(_fin(inp.get("rep_positive"), 0.0, 1000.0, 0.0))
	if lie:
		out["record_penalty"] = 0.0
		out["ignore_fresh"] = true
		b += LIE_BONUS
		out["lie_risk"] = clampf(LIE_BASE_P + (LIE_RECORD_P if rp > 0.0 else 0.0) + (LIE_FRESH_P if fresh else 0.0), 0.0, 0.3)
	else:
		b -= gap
	if has_ref(n, day):
		b += REF_BONUS
		out["pref"] = String(recs[n]["ref_track"])
		out["ref_by"] = String(recs[n]["ref_by"])
	out["bonus"] = b
	stats["searches_adjusted"] += 1
	return out


## Výsledek hledání. hired: nová práce (obor, úroveň). adj = search_adjust. Spustí zkušební dobu.
## Vrací {"probation", "voucher", "lied"}.
func on_search(n: String, day: int, hired: bool, track: String, level: int, adj: Dictionary, lie: bool) -> Dictionary:
	ensure(n)
	if not recs.has(n):
		return {}
	var r: Dictionary = recs[n]
	if lie:
		stats["lies"] += 1
	if not hired:
		return {"probation": 0, "voucher": "", "lied": false}
	var voucher := ""
	if String(adj.get("ref_by", "")) != "" and String(r["ref_track"]) == track:
		voucher = String(r["ref_by"])
	_clear_ref(r)
	_clear_req(r)
	r["since"] = DAY_MIN
	r["probation"] = PROBATION_SHIFTS
	r["p_warn"] = 0
	r["lied"] = lie
	r["lie_risk"] = clampf(_fin(adj.get("lie_risk"), 0.0, 0.3, 0.0), 0.0, 0.3) if lie else 0.0
	r["voucher"] = voucher
	r["track"] = track
	r["level"] = clampi(level, 0, 4)
	stats["probations"] += 1
	return {"probation": PROBATION_SHIFTS, "voucher": voucher, "lied": lie}


func in_probation(n: String) -> bool:
	return recs.has(n) and int(recs[n]["probation"]) > 0


## Jedna odpracovaná směna (po Career.resolve_shift). inp: {"warning", "fired", "fraction", "perf", "level", "roll"}.
## Vrací {"kind": "" | "lie_caught" | "failed" | "passed" | "fired", "voucher", "warn", "restore", "comeback"}.
## "lie_caught"/"failed" = volající postavu propustí (Career.dismiss) a zapíše zádrhel.
func on_shift(n: String, inp: Dictionary) -> Dictionary:
	if not recs.has(n):
		return {}
	var r: Dictionary = recs[n]
	var lvl := _int(inp.get("level"), 0, 4, 0)
	if int(r["probation"]) <= 0:
		r["best"] = maxi(int(r["best"]), lvl)
		return {}
	var out := {"kind": "", "voucher": String(r["voucher"]), "warn": false, "restore": false, "comeback": false,
		"cause": String(r["cause"])}
	if _flag(inp, "fired"):
		# Career propustil sám (3 výtky / mizerný výkon) – zbytek vyřídí lost_job (volající).
		out["kind"] = "fired"
		return out
	if bool(r["lied"]) and int(r["probation"]) > PROBATION_SHIFTS - LIE_CHECK_SHIFTS \
			and _fin(inp.get("roll"), 0.0, 1.0, 1.0) < float(r["lie_risk"]):
		out["kind"] = "lie_caught"
		stats["lies_caught"] += 1
		return out
	if _flag(inp, "warning"):
		r["p_warn"] = mini(int(r["p_warn"]) + 1, PROBATION_MAX_WARN)
		out["warn"] = true
		if int(r["p_warn"]) >= PROBATION_MAX_WARN:
			out["kind"] = "failed"
			return out
	if _fin(inp.get("fraction"), 0.0, 1.0, 1.0) >= 0.5:
		r["probation"] = int(r["probation"]) - 1
	if int(r["probation"]) <= 0:
		out["kind"] = "passed"
		out["comeback"] = String(r["cause"]) != ""
		out["restore"] = bool(out["comeback"]) and _fin(inp.get("perf"), 0.0, 100.0, 0.0) >= RESTORE_PERF and lvl < int(r["best"])
		if bool(out["comeback"]):
			r["comebacks"] = int(r["comebacks"]) + 1
			stats["comebacks"] += 1
		if bool(out["restore"]):
			stats["restored"] += 1
		r["cause"] = ""
		r["lied"] = false
		r["lie_risk"] = 0.0
		r["voucher"] = ""
		r["p_warn"] = 0
		r["best"] = maxi(int(r["best"]), lvl + (1 if bool(out["restore"]) else 0))
	return out


## Postava přišla o práci (vyhazov, výpověď, konec ve zkušební době, provalená lež). Pokud byla ve zkušební době,
## počítá se neúspěch a vrací ručitele, který to odnese. Vrací {"in_probation", "voucher", "setback"}.
func lost_job(n: String, day: int, cause: String, track: String, level: int) -> Dictionary:
	ensure(n)
	if not recs.has(n):
		return {}
	var r: Dictionary = recs[n]
	var inp := int(r["probation"]) > 0
	var v := String(r["voucher"]) if inp else ""
	if inp:
		r["failed"] = int(r["failed"]) + 1
		stats["probation_failed"] += 1
	var sb := note_unemployed(n, day, cause, track, level)
	return {"in_probation": inp, "voucher": v, "setback": sb}


# ------------------------------------------------------------------ doporučení

## Výběr ručitele. cands: [{"name", "employed", "adult", "rel_to" (kandidát→ručitel), "rel_from" (ručitel→kandidát),
## "track"}]. Vrací jméno nebo "". Nejvyšší součet vztahů, shoda → abecedně.
static func pick_voucher(n: String, cands: Array) -> String:
	var best := ""
	var best_v := -INF
	for c in cands:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cn := String(c.get("name", ""))
		if cn == "" or cn == n or not bool(c.get("employed", false)) or not bool(c.get("adult", false)):
			continue
		var rt := _fin(c.get("rel_to"), -100.0, 100.0, 0.0)
		var rf := _fin(c.get("rel_from"), -100.0, 100.0, 0.0)
		if rt < ASK_REL or rf < GIVE_REL:
			continue
		var v := rt + rf
		if v > best_v or (v == best_v and cn < best):
			best_v = v
			best = cn
	return best


## Kód důvodu, proč „Požádat o doporučení“ teď nejde ("" = jde). voucher = výsledek pick_voucher.
func ask_block(n: String, day: int, employed: bool, voucher: String) -> String:
	if not recs.has(n):
		return "no_record"
	if employed:
		return "employed"
	if has_ref(n, day):
		return "has_reference"
	if pending_req(n, day):
		return "ref_pending"
	var ad := int(recs[n]["asked_day"])
	if ad != DAY_MIN and day - ad < ASK_GAP_DAYS and ad <= day:
		return "ask_cooldown"
	if voucher == "":
		return "no_voucher"
	return ""


## Pravděpodobnost, že se AI ručitel přimluví. inp: {"rel_from", "boss", "knows_record", "honesty"}.
static func give_p(inp: Dictionary) -> float:
	var boss := _fin(inp.get("boss"), -100.0, 100.0, 0.0)
	if boss < GIVE_MIN_BOSS:
		return 0.0
	var p := 0.15 + _fin(inp.get("rel_from"), -100.0, 100.0, 0.0) / 120.0 + boss / 250.0
	if _flag(inp, "knows_record"):
		# Poctivý ručitel, který o rejstříku ví, nechce lhát za někoho; méně poctivý to riskne snáz.
		p -= 0.1 + 0.2 * _fin(inp.get("honesty"), 0.0, 1.0, 0.5)
	return clampf(p, 0.05, 0.9)


## Žádost odeslána (zapíše čas žádosti; u AI ručitele následuje rovnou grant / refuse).
func note_ask(n: String, day: int) -> void:
	ensure(n)
	if recs.has(n):
		recs[n]["asked_day"] = day
		stats["asks"] += 1


func grant(n: String, voucher: String, track: String, day: int) -> bool:
	if not recs.has(n) or not _valid_name(voucher) or voucher == n or track == "":
		return false
	var r: Dictionary = recs[n]
	r["ref_by"] = voucher
	r["ref_track"] = track
	r["ref_until"] = day + REF_DAYS
	_clear_req(r)
	stats["refs_given"] += 1
	return true


func refuse(n: String) -> void:
	if recs.has(n):
		_clear_req(recs[n])
		stats["refs_refused"] += 1


## Postava jiného hráče rozhodne sama: žádost čeká REQ_DAYS dní.
func request(n: String, voucher: String, day: int) -> bool:
	if not recs.has(n) or not _valid_name(voucher) or voucher == n:
		return false
	recs[n]["req_to"] = voucher
	recs[n]["req_until"] = day + REQ_DAYS
	stats["requests"] += 1
	return true


## Kdo čeká na přímluvu od `voucher` (nejstarší podle termínu, shoda → abecedně), nebo "".
func pending_for(voucher: String, day: int) -> String:
	var best := ""
	var best_u := DAY_MAX + 1
	var ks: Array = recs.keys()
	ks.sort()
	for k in ks:
		var r: Dictionary = recs[k]
		if String(r["req_to"]) == voucher and int(r["req_until"]) >= day and int(r["req_until"]) < best_u:
			best_u = int(r["req_until"])
			best = k
	return best


## Za koho ručitel právě ručí ve zkušební době.
func vouched_for(voucher: String) -> Array:
	var out: Array = []
	var ks: Array = recs.keys()
	ks.sort()
	for k in ks:
		if String(recs[k]["voucher"]) == voucher and int(recs[k]["probation"]) > 0:
			out.append(k)
	return out


## Přechod dne: vypršelé žádosti a doporučení, dlouhá nezaměstnanost jako zádrhel. employed(n) -> bool.
## Vrací události [{"kind": "req_expired"|"ref_expired"|"long_gap", "name", "voucher"}].
func day_tick(day: int, employed: Callable) -> Array:
	var out: Array = []
	var ks: Array = recs.keys()
	ks.sort()
	for k in ks:
		var r: Dictionary = recs[k]
		if String(r["req_to"]) != "" and int(r["req_until"]) < day:
			out.append({"kind": "req_expired", "name": k, "voucher": String(r["req_to"])})
			_clear_req(r)
			stats["requests_expired"] += 1
		if String(r["ref_by"]) != "" and int(r["ref_until"]) < day:
			out.append({"kind": "ref_expired", "name": k, "voucher": String(r["ref_by"])})
			_clear_ref(r)
		if String(r["cause"]) == "" and int(r["since"]) != DAY_MIN and day - int(r["since"]) >= LONG_GAP_DAYS \
				and not bool(employed.call(k)):
			r["cause"] = "long_gap"
			stats["setbacks"] += 1
			out.append({"kind": "long_gap", "name": k, "voucher": ""})
	return out


static func block_text(code: String) -> String:
	return {"no_record": "Tahle postava nemá pracovní záznam.", "employed": "Práci už máš.",
		"has_reference": "Doporučení už máš – teď hledej.", "ref_pending": "Pořád čekáš na odpověď.",
		"ask_cooldown": "Prosit znovu tak brzo by bylo trapné.",
		"no_voucher": "Nikoho, kdo by se za tebe v práci přimluvil, teď nemáš.",
		"no_request": "Nikdo tě o doporučení nežádá.", "no_job": "Nemáš práci, kam bys někoho doporučil(a).",
		"cand_employed": "Ten člověk už práci má.", "nothing_to_hide": "Není co zamlčet – stačí normálně hledat.",
		"busy": "Teď to nejde.", "minor": "Tohle se dospělých netýká.", "unknown": "Tohle teď nejde."}.get(code, "Tohle teď nejde.")


# ------------------------------------------------------------------ pohledy

## Soukromé věty pro vlastníka (bez čísel). namef(name) -> zobrazované křestní jméno.
func private_lines(n: String, day: int, employed: bool, namef: Callable) -> PackedStringArray:
	var out := PackedStringArray()
	var r: Dictionary = recs.get(n, {})
	if r.is_empty():
		pass
	elif not employed:
		if CAUSE_LABEL.has(String(r["cause"])):
			out.append("Za sebou: %s" % String(CAUSE_LABEL[String(r["cause"])]))
		var g := gap_days(n, day)
		if g >= LONG_GAP_DAYS:
			out.append("Životopis: dlouhá díra – personalisty to odrazuje")
		elif g > GAP_FREE_DAYS:
			out.append("Životopis: díra začíná být vidět")
		if has_ref(n, day):
			out.append("Doporučení: přimluví se za tebe %s – hledej, dokud platí" % String(namef.call(String(r["ref_by"]))))
		elif pending_req(n, day):
			out.append("Doporučení: čekáš, jestli se za tebe %s přimluví" % String(namef.call(String(r["req_to"]))))
	elif int(r["probation"]) > 0:
		var left := int(r["probation"])
		out.append("Zkušební doba: %s%s" % ["ještě dlouho" if left > 6 else ("v půlce" if left > 3 else "skoro za tebou"),
			", jedna výtka – druhá znamená konec" if int(r["p_warn"]) > 0 else ""])
		if bool(r["lied"]):
			out.append("Nastoupil(a) jsi na lež – může se to provalit")
		if String(r["voucher"]) != "":
			out.append("Ručí za tebe: %s" % String(namef.call(String(r["voucher"]))))
	var p := pending_for(n, day)
	if p != "":
		out.append("%s tě prosí o doporučení do tvé práce (Přimluvit se)" % String(namef.call(p)))
	for v in vouched_for(n):
		out.append("Ručíš za %s ve zkušební době" % String(namef.call(String(v))))
	return out


# ------------------------------------------------------------------ ukládání

func to_dict() -> Dictionary:
	return {"version": VERSION, "recs": recs.duplicate(true), "stats": stats.duplicate(true)}


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func _valid_rec(r) -> String:
	if typeof(r) != TYPE_DICTIONARY or r.size() != RECORD_KEYS.size():
		return "rec_shape"
	for k in r.keys():
		if typeof(k) != TYPE_STRING or not RECORD_KEYS.has(k):
			return "rec_key"
	if typeof(r["cause"]) != TYPE_STRING or not CAUSES.has(String(r["cause"])):
		return "cause"
	for k in ["track", "ref_track"]:
		if typeof(r[k]) != TYPE_STRING or (String(r[k]) != "" and not Career.TRACKS.has(String(r[k]))):
			return k
	for k in ["voucher", "ref_by", "req_to"]:
		if typeof(r[k]) != TYPE_STRING or (String(r[k]) != "" and not _valid_name(r[k])):
			return k
	if typeof(r["lied"]) != TYPE_BOOL:
		return "lied"
	var ints := {"since": [DAY_MIN, DAY_MAX], "level": [0, 4], "best": [0, 4], "probation": [0, PROBATION_SHIFTS],
		"p_warn": [0, PROBATION_MAX_WARN], "ref_until": [DAY_MIN, DAY_MAX], "req_until": [DAY_MIN, DAY_MAX],
		"asked_day": [DAY_MIN, DAY_MAX], "comebacks": [0, 100000], "failed": [0, 100000]}
	for k in ints:
		if not _intlike(r[k]) or int(r[k]) < int(ints[k][0]) or int(r[k]) > int(ints[k][1]):
			return k
	if not _num(r["lie_risk"]) or float(r["lie_risk"]) < 0.0 or float(r["lie_risk"]) > 0.3:
		return "lie_risk"
	# Konzistence: ručitel/doporučení/žádost nikdy na sebe; doporučení má obor; lež jen ve zkušební době.
	if (String(r["ref_by"]) == "") != (String(r["ref_track"]) == ""):
		return "ref_pair"
	if bool(r["lied"]) and int(r["probation"]) == 0:
		return "lie_outside_probation"
	return ""


## Striktní kontrola (save, testy, server). "" = v pořádku, jinak důvod.
static func validate_snapshot(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "type"
	if d.size() != 3 or not d.has("version") or not d.has("recs") or not d.has("stats"):
		return "keys"
	if not _intlike(d["version"]) or int(d["version"]) != VERSION:
		return "version"
	if typeof(d["recs"]) != TYPE_DICTIONARY or d["recs"].size() > MAX_RECS:
		return "recs"
	for n in d["recs"].keys():
		if not _valid_name(n):
			return "name"
		var why := _valid_rec(d["recs"][n])
		if why != "":
			return why
		var r: Dictionary = d["recs"][n]
		for k in ["voucher", "ref_by", "req_to"]:
			if String(r[k]) == String(n):
				return "self_" + k
	if typeof(d["stats"]) != TYPE_DICTIONARY:
		return "stats"
	for k in d["stats"].keys():
		if typeof(k) != TYPE_STRING or not STAT_KEYS.has(k) or not _num(d["stats"][k]) or float(d["stats"][k]) < 0.0:
			return "stats"
	return ""


## Tolerantní obnova: starší save bez sekce = nikdo nemá zádrhel; budoucí verze se zahodí celá; vadné záznamy se
## sanitizují (nebo zahodí, když nejdou vůbec číst).
func from_dict(d) -> void:
	recs = {}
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
	var rs = d.get("recs", {})
	if typeof(rs) == TYPE_DICTIONARY:
		var ks: Array = rs.keys()
		ks.sort_custom(func(x, y): return str(x) < str(y))
		for n in ks:
			if recs.size() >= MAX_RECS or not _valid_name(n) or typeof(rs[n]) != TYPE_DICTIONARY:
				continue
			recs[n] = _sanitize(String(n), rs[n])
	var st = d.get("stats", {})
	if typeof(st) == TYPE_DICTIONARY:
		for k in STAT_KEYS:
			if st.has(k):
				stats[k] = int(_fin(st[k], 0.0, 1.0e12, 0.0))


static func _sanitize(n: String, s: Dictionary) -> Dictionary:
	var r := blank()
	var c = s.get("cause", "")
	r["cause"] = String(c) if typeof(c) == TYPE_STRING and CAUSES.has(String(c)) else ""
	for k in ["track", "ref_track"]:
		var t = s.get(k, "")
		r[k] = String(t) if typeof(t) == TYPE_STRING and Career.TRACKS.has(String(t)) else ""
	for k in ["voucher", "ref_by", "req_to"]:
		var v = s.get(k, "")
		r[k] = String(v) if _valid_name(v) and String(v) != n else ""
	r["since"] = _int(s.get("since"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["level"] = _int(s.get("level"), 0, 4, 0)
	r["best"] = _int(s.get("best"), 0, 4, 0)
	r["probation"] = _int(s.get("probation"), 0, PROBATION_SHIFTS, 0)
	r["p_warn"] = _int(s.get("p_warn"), 0, PROBATION_MAX_WARN, 0)
	r["ref_until"] = _int(s.get("ref_until"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["req_until"] = _int(s.get("req_until"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["asked_day"] = _int(s.get("asked_day"), DAY_MIN, DAY_MAX, DAY_MIN)
	r["comebacks"] = _int(s.get("comebacks"), 0, 100000, 0)
	r["failed"] = _int(s.get("failed"), 0, 100000, 0)
	r["lie_risk"] = _fin(s.get("lie_risk"), 0.0, 0.3, 0.0)
	r["lied"] = typeof(s.get("lied")) == TYPE_BOOL and bool(s["lied"]) and int(r["probation"]) > 0
	if not bool(r["lied"]):
		r["lie_risk"] = 0.0
	if (String(r["ref_by"]) == "") or (String(r["ref_track"]) == ""):
		_clear_ref(r)
	if String(r["req_to"]) == "":
		r["req_until"] = DAY_MIN
	return r
