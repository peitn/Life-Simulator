extends RefCounted
## Clinic – poliklinika jako místo ve městě ((b) svět, 13. 12. 2026).
##
## Proč: terapie a psychiatr byly jen „akce mimo parcelu“ bez místa. Skutečná poliklinika je budova, kam chodí
## i jiní lidé – a kde se dá potkat někdo známý. A pomoc v nouzi nemá čekací lhůtu: krizové centrum je otevřené
## nonstop, zdarma a bez objednání.
##
##   * MÍSTO: „Poliklinika Na Vinici“ – křídla „therapy“ (psychoterapie, 2. patro), „psychiatry“ (psychiatrická
##     ambulance, 2. patro) a „crisis“ (krizové centrum, přízemí, 24/7). Ordinace mají hodiny Therapy.is_office.
##   * PŘÍTOMNOST: kdo je zrovna na sezení / u psychiatra / na krizovém centru, je na klinice (presence). Uloží
##     se (návrat uprostřed návštěvy), TherapyHooks/ClinicHooks.tick zapomene přítomnost bez probíhající návštěvy.
##   * ČEKÁRNA: kdo přijde, může si všimnout někoho, kdo už tam je (stejné patro pravděpodobněji než chodba).
##     Pár, který se tam viděl, si klinika pamatuje (met) – je to sdílené soukromé vědomí, ne drb.
##   * KRIZOVÉ CENTRUM: návštěva bez objednání (cooldown CRISIS_COOLDOWN), po ní sepsaný plán „co dělat, až bude
##     zle“ a DOPORUČENÍ: příští objednání na terapii přes pojišťovnu má kratší čekací lhůtu (Therapy.book
##     s referral) – platí REFERRAL_DAYS dní a spotřebuje se objednáním.
##   * AI: na krizové centrum jen v akutní krizi; deprese (bariéra) a strach ze stigmatu brzdí, termín terapie
##     v příštích 24 h také. Nikdy to není jediná cesta – terapie, psychiatr i blízcí zůstávají.
##
## Modul je ČISTÁ DATA (nezná uzly). Jen autorita (offline / server). Čísla jsou herní balanc, ne klinická data.

const Therapy := preload("res://scripts/sim/therapy.gd")

const VERSION := 1
const DAY := 1440.0

const VENUE_NAME := "Poliklinika Na Vinici"
const DISTRICT := "Vinice"
const WINGS := ["therapy", "psychiatry", "crisis"]
const WING_LABEL := {
	"therapy": "psychoterapie (2. patro)",
	"psychiatry": "psychiatrická ambulance (2. patro)",
	"crisis": "krizové centrum (přízemí, nonstop)",
}
## Stejné patro = čekárna naproti sobě; jinak jen chodba / vchod.
const NOTICE_SAME_FLOOR := 0.8
const NOTICE_CORRIDOR := 0.3

const CRISIS_COOLDOWN := 720.0
const REFERRAL_DAYS := 14
## AI o krizovém centru uvažuje nejvýš jednou za AI_GAP minut (a jen v akutní krizi).
const AI_GAP := 180.0
const AI_ACUTE := 0.7
const AI_NEED := 0.5

# ------------------------------------------------------------------ limity (snapshot)
const MAX_PEOPLE := 256
const MAX_MET := 512
const MAX_NAME := 64
const T_ABS := 1.0e10
const COUNT_MAX := 100000

## jméno -> {"wing", "since"}
var presence := {}
## [{"a", "b", "t", "n"}] – a < b (lexikálně), kdo se na klinice potkal (nejstarší se při přeplnění zahodí).
var met_pairs: Array = []
## jméno -> {"last_t", "visits", "referral_until", "plan", "ai_t", "in_visit"}
var crisis := {}
var stats := {"visits": 0, "crisis": 0, "encounters": 0, "first_meetings": 0, "referrals": 0, "referrals_used": 0}


static func _valid_name(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


static func is_wing(w) -> bool:
	return typeof(w) == TYPE_STRING and WINGS.has(String(w))


## Otevřeno? Krizové centrum vždy, ordinace jen v ordinační době (Therapy.is_office).
static func is_open(wing: String, now: float) -> bool:
	if not is_finite(now) or not WINGS.has(wing):
		return false
	if wing == "crisis":
		return true
	return Therapy.is_office(now)


static func floor_of(wing: String) -> int:
	return 0 if wing == "crisis" else 2


## Šance všimnout si někoho, kdo už na klinice je.
static func notice_p(wing_a: String, wing_b: String) -> float:
	if not WINGS.has(wing_a) or not WINGS.has(wing_b):
		return 0.0
	return NOTICE_SAME_FLOOR if floor_of(wing_a) == floor_of(wing_b) else NOTICE_CORRIDOR


# ------------------------------------------------------------------ přítomnost

## Příchod na kliniku. Vrací seznam těch, kdo už tam jsou: [{"name", "wing"}] (v pořadí jmen – deterministicky).
func enter(n: String, wing: String, now: float) -> Array:
	var out: Array = []
	if not _valid_name(n) or not WINGS.has(wing) or not is_finite(now):
		return out
	if not presence.has(n) and presence.size() >= MAX_PEOPLE:
		return out
	var names: Array = presence.keys()
	names.sort()
	for m in names:
		if String(m) != n:
			out.append({"name": String(m), "wing": String(presence[m]["wing"])})
	presence[n] = {"wing": wing, "since": now}
	stats["visits"] = mini(int(stats["visits"]) + 1, COUNT_MAX)
	return out


func leave(n: String) -> void:
	presence.erase(n)


func present(n: String) -> bool:
	return presence.has(n)


func wing_of(n: String) -> String:
	return String(presence[n]["wing"]) if presence.has(n) else ""


static func _pair(a: String, b: String) -> Array:
	return [a, b] if a < b else [b, a]


func _find_pair(a: String, b: String) -> int:
	var p := _pair(a, b)
	for i in met_pairs.size():
		var e: Dictionary = met_pairs[i]
		if String(e["a"]) == String(p[0]) and String(e["b"]) == String(p[1]):
			return i
	return -1


## Viděli se na klinice někdy?
func met(a: String, b: String) -> bool:
	if a == b or a == "" or b == "":
		return false
	return _find_pair(a, b) >= 0


## Zaznamená setkání. Vrací {"first": bool, "count": int} ({} = neplatné).
func note_meet(a: String, b: String, now: float) -> Dictionary:
	if a == b or not _valid_name(a) or not _valid_name(b) or not is_finite(now):
		return {}
	stats["encounters"] = mini(int(stats["encounters"]) + 1, COUNT_MAX)
	var i := _find_pair(a, b)
	if i >= 0:
		var e: Dictionary = met_pairs[i]
		e["n"] = mini(int(e["n"]) + 1, COUNT_MAX)
		return {"first": false, "count": int(e["n"])}
	var p := _pair(a, b)
	met_pairs.append({"a": String(p[0]), "b": String(p[1]), "t": now, "n": 1})
	while met_pairs.size() > MAX_MET:
		met_pairs.pop_front()
	stats["first_meetings"] = mini(int(stats["first_meetings"]) + 1, COUNT_MAX)
	return {"first": true, "count": 1}


## Zapomenout člověka úplně (odchod ze hry / smazání postavy).
func forget(n: String) -> void:
	presence.erase(n)
	crisis.erase(n)
	var keep: Array = []
	for e in met_pairs:
		if String(e["a"]) != n and String(e["b"]) != n:
			keep.append(e)
	met_pairs = keep


# ------------------------------------------------------------------ krizové centrum

static func _new_crisis() -> Dictionary:
	return {"last_t": -T_ABS, "visits": 0, "referral_until": -1.0, "plan": false, "ai_t": -T_ABS, "in_visit": false}


func crec(n: String, create := false) -> Dictionary:
	if crisis.has(n):
		return crisis[n]
	if not create or not _valid_name(n) or crisis.size() >= MAX_PEOPLE:
		return {}
	var r := _new_crisis()
	crisis[n] = r
	return r


## ctx: {"content": bool, "age": int}. "" = jde.
func crisis_block(n: String, now: float, ctx: Dictionary) -> String:
	if not bool(ctx.get("content", true)):
		return "content"
	if int(ctx.get("age", 18)) < 18:
		return "minor"
	if not is_finite(now) or not _valid_name(n):
		return "unknown"
	var r := crec(n)
	if not r.is_empty():
		if bool(r["in_visit"]):
			return "already_there"
		if now - float(r["last_t"]) < CRISIS_COOLDOWN and now >= float(r["last_t"]):
			return "cooldown"
	return ""


static func block_text(code: String) -> String:
	match code:
		"content":
			return "Témata duševního zdraví jsou v nastavení vypnutá."
		"minor":
			return "Tohle řeší dospělí."
		"already_there":
			return "Na krizovém centru už jsem."
		"cooldown":
			return "Na krizovém centru jsem byl(a) před chvílí. Teď zkusit plán, který jsme tam sepsali – a ozvat se někomu blízkému."
		"busy":
			return "Teď nejsem doma."
	return "Tohle teď nejde."


func crisis_begin(n: String, now: float) -> Dictionary:
	var block := crisis_block(n, now, {})
	if block != "":
		return {"ok": false, "reason": block}
	var r := crec(n, true)
	if r.is_empty():
		return {"ok": false, "reason": "unknown"}
	r["in_visit"] = true
	return {"ok": true, "reason": "", "first": int(r["visits"]) == 0}


## Konec návštěvy. inp: {"frac" 0..1, "now", "in_course" (má rozjetou / čekající terapii)}.
## Vrací {"attended", "left_early", "first", "plan_new", "referral", "referral_until"} nebo {}.
func crisis_resolve(n: String, inp: Dictionary) -> Dictionary:
	var r := crec(n)
	if r.is_empty() or not bool(r["in_visit"]):
		return {}
	r["in_visit"] = false
	var now := float(inp.get("now", 0.0))
	if not is_finite(now):
		now = 0.0
	var frac := float(inp.get("frac", 1.0))
	frac = clampf(frac, 0.0, 1.0) if is_finite(frac) else 1.0
	r["last_t"] = now
	var ev := {"attended": false, "left_early": false, "first": int(r["visits"]) == 0, "plan_new": false,
		"referral": false, "referral_until": float(r["referral_until"])}
	if frac < 0.4:
		ev["left_early"] = true
		return ev
	ev["attended"] = true
	r["visits"] = mini(int(r["visits"]) + 1, COUNT_MAX)
	stats["crisis"] = mini(int(stats["crisis"]) + 1, COUNT_MAX)
	if not bool(r["plan"]):
		r["plan"] = true
		ev["plan_new"] = true
	if not bool(inp.get("in_course", false)):
		r["referral_until"] = now + float(REFERRAL_DAYS) * DAY
		ev["referral"] = true
		ev["referral_until"] = float(r["referral_until"])
		stats["referrals"] = mini(int(stats["referrals"]) + 1, COUNT_MAX)
	return ev


func referral_active(n: String, now: float) -> bool:
	var r := crec(n)
	return not r.is_empty() and is_finite(now) and float(r["referral_until"]) >= now


## Objednání s doporučením doporučení spotřebuje. Vrací, jestli nějaké platilo.
func use_referral(n: String, now: float) -> bool:
	if not referral_active(n, now):
		return false
	crisis[n]["referral_until"] = -1.0
	stats["referrals_used"] = mini(int(stats["referrals_used"]) + 1, COUNT_MAX)
	return true


func has_plan(n: String) -> bool:
	var r := crec(n)
	return not r.is_empty() and bool(r["plan"])


## Rozhodnutí AI jít na krizové centrum. inp: {"acute" 0..1, "need" 0..1, "barrier" 0..1, "stigma_fear" 0..1,
## "appt_soon" bool, "roll" | "rng"}. Hod se táhne jen při skutečném rozhodování.
func ai_crisis(n: String, inp: Dictionary, now: float) -> bool:
	if not is_finite(now) or not _valid_name(n):
		return false
	var acute := _f(inp, "acute")
	var need := _f(inp, "need")
	if acute < AI_ACUTE or need < AI_NEED:
		return false
	if crisis_block(n, now, {}) != "":
		return false
	var r := crec(n)
	if not r.is_empty() and now - float(r["ai_t"]) < AI_GAP and now >= float(r["ai_t"]):
		return false
	r = crec(n, true)
	if r.is_empty():
		return false
	r["ai_t"] = now
	# Kalibrace: i v akutní krizi pomoc vyhledá jen část lidí (za den trvající krize asi 3 ze 4, s plánem méně).
	var p := 0.08 + 0.32 * clampf((acute - AI_ACUTE) / (1.0 - AI_ACUTE), 0.0, 1.0)
	p *= (1.0 - 0.5 * _f(inp, "barrier")) * (1.0 - 0.6 * _f(inp, "stigma_fear"))
	if bool(inp.get("appt_soon", false)):
		p *= 0.5
	# Kdo už plán má, zkusí ho nejdřív doma (centrum zůstává – jen o něco méně často).
	if bool(r["plan"]):
		p *= 0.7
	return _roll(inp) < clampf(p, 0.0, 0.8)


static func _f(inp: Dictionary, k: String) -> float:
	var v = inp.get(k, 0.0)
	if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
		return clampf(float(v), 0.0, 1.0)
	return 0.0


static func _roll(inp: Dictionary) -> float:
	if inp.has("roll"):
		var v = inp["roll"]
		if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
			return clampf(float(v), 0.0, 1.0)
		return 0.5
	var g = inp.get("rng")
	if g is RandomNumberGenerator:
		return (g as RandomNumberGenerator).randf()
	return 0.5


# ------------------------------------------------------------------ HUD (soukromé, s rodovými značkami)

func private_lines(n: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	if presence.has(n):
		out.append("Jsem na poliklinice: %s." % WING_LABEL.get(String(presence[n]["wing"]), ""))
	var r := crec(n)
	if not r.is_empty():
		if bool(r["plan"]):
			out.append("Z krizového centra mám sepsaný plán, co dělat, až bude zle: komu zavolat, co mi pomáhá, kam jít.")
		if is_finite(now) and float(r["referral_until"]) >= now:
			var days := int(ceilf((float(r["referral_until"]) - now) / DAY))
			out.append("Mám doporučení na terapii – přes pojišťovnu se dostanu dřív (platí ještě %d %s)." % [days, _days_word(days)])
	return out


static func _days_word(d: int) -> String:
	if d == 1:
		return "den"
	if d >= 2 and d <= 4:
		return "dny"
	return "dní"


# ------------------------------------------------------------------ snapshot

func to_dict() -> Dictionary:
	var pr := {}
	for n in presence:
		pr[n] = (presence[n] as Dictionary).duplicate()
	var cr := {}
	for n in crisis:
		cr[n] = (crisis[n] as Dictionary).duplicate()
	var mp: Array = []
	for e in met_pairs:
		mp.append((e as Dictionary).duplicate())
	return {"version": VERSION, "presence": pr, "met": mp, "crisis": cr, "stats": stats.duplicate()}


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func _intlike(v) -> bool:
	return _num(v) and float(v) == floorf(float(v))


static func _valid_time(v) -> bool:
	return _num(v) and absf(float(v)) <= T_ABS


static func _valid_crisis(r) -> bool:
	if typeof(r) != TYPE_DICTIONARY:
		return false
	var ref := _new_crisis()
	if (r as Dictionary).size() != ref.size():
		return false
	for k in ref:
		if not (r as Dictionary).has(k):
			return false
	if typeof(r["plan"]) != TYPE_BOOL or typeof(r["in_visit"]) != TYPE_BOOL:
		return false
	if not _intlike(r["visits"]) or int(r["visits"]) < 0 or int(r["visits"]) > COUNT_MAX:
		return false
	for k in ["last_t", "referral_until", "ai_t"]:
		if not _valid_time(r[k]):
			return false
	return true


static func validate_snapshot(d) -> bool:
	if typeof(d) != TYPE_DICTIONARY or not _intlike(d.get("version", -1)) or int(d.get("version", -1)) != VERSION:
		return false
	var pr = d.get("presence")
	var mp = d.get("met")
	var cr = d.get("crisis")
	var st = d.get("stats")
	if typeof(pr) != TYPE_DICTIONARY or typeof(mp) != TYPE_ARRAY or typeof(cr) != TYPE_DICTIONARY or typeof(st) != TYPE_DICTIONARY:
		return false
	if (pr as Dictionary).size() > MAX_PEOPLE or (cr as Dictionary).size() > MAX_PEOPLE or (mp as Array).size() > MAX_MET:
		return false
	for n in pr:
		var p = pr[n]
		if not _valid_name(n) or typeof(p) != TYPE_DICTIONARY or (p as Dictionary).size() != 2:
			return false
		if not is_wing(p.get("wing")) or not _valid_time(p.get("since")):
			return false
	var seen := {}
	for e in mp:
		if typeof(e) != TYPE_DICTIONARY or (e as Dictionary).size() != 4:
			return false
		if not _valid_name(e.get("a")) or not _valid_name(e.get("b")) or String(e["a"]) >= String(e["b"]):
			return false
		if not _valid_time(e.get("t")) or not _intlike(e.get("n")) or int(e["n"]) < 1 or int(e["n"]) > COUNT_MAX:
			return false
		var key := String(e["a"]) + "\n" + String(e["b"])
		if seen.has(key):
			return false
		seen[key] = true
	for n in cr:
		if not _valid_name(n) or not _valid_crisis(cr[n]):
			return false
	for k in st:
		if typeof(k) != TYPE_STRING or not _intlike(st[k]) or int(st[k]) < 0:
			return false
	return true


## Striktní načtení: nevalidní snapshot se odmítne celý (klinika začne prázdná) a vrátí false. {} = čistý start.
func from_dict(d) -> bool:
	presence = {}
	met_pairs = []
	crisis = {}
	for k in stats:
		stats[k] = 0
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		return true
	if not validate_snapshot(d):
		push_warning("Clinic: neplatný snapshot – poliklinika začíná načisto.")
		return false
	for n in d["presence"]:
		presence[String(n)] = {"wing": String(d["presence"][n]["wing"]), "since": float(d["presence"][n]["since"])}
	for e in d["met"]:
		met_pairs.append({"a": String(e["a"]), "b": String(e["b"]), "t": float(e["t"]), "n": int(e["n"])})
	for n in d["crisis"]:
		var r: Dictionary = d["crisis"][n]
		crisis[String(n)] = {"last_t": float(r["last_t"]), "visits": int(r["visits"]),
			"referral_until": float(r["referral_until"]), "plan": bool(r["plan"]), "ai_t": float(r["ai_t"]),
			"in_visit": bool(r["in_visit"])}
	for k in d["stats"]:
		if stats.has(k):
			stats[k] = int(d["stats"][k])
	return true
