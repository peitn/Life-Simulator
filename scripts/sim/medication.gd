extends RefCounted
## Medication – psychiatr a léky s vedlejšími účinky ((a) duševní zdraví, 6. 12. 2026 večer).
##
## Proč: terapie (therapy.gd) je jedna cesta. Druhá – a často souběžná – je psychiatr a léky. Realisticky to není
## kouzelná pilulka ani zakázané téma: lék zabírá až po týdnech, ne každému sedí ten první, má vedlejší účinky (většinou
## odezní, někdy ne), musí se brát pravidelně, stojí doplatek a když se vysadí naráz, tělo se ozve. Prášek „na
## zklidnění“ uleví rychle, ale s alkoholem je to nebezpečná kombinace a dlouhodobě vede k toleranci a závislosti.
##
##   * OBJEDNÁNÍ: pojišťovna (zdarma, čekání PUBLIC_WAIT dní) nebo soukromě (PRIVATE_WAIT dní, VISIT_FEE za návštěvu).
##     Telefonem ve všední dny 8–18 h (stejně jako terapie).
##   * NÁVŠTĚVA je akce mimo parcelu (veřejně „Vyřizuje něco ve městě“). Psychiatr rozhodne podle skutečného stavu
##     (kind: deprese / úzkost / psychotické prožívání / obecně) a potřeby: bez léků (doporučí terapii), antidepresivum
##     („ad“) nebo antipsychotikum („ap“). Krátký „most“ na zklidnění (bridge) jen při akutní úzkosti a bez rizika
##     závislosti. Kontroly: první po FOLLOW_FIRST dnech, pak po FOLLOW dnech. Na kontrole: pokračovat, změnit lék
##     (nesnesitelné vedlejší účinky / bez účinku po NONRESP_DAYS dnech poctivého užívání) nebo jen promluvit
##     o pravidelnosti. Recept = zásoba SUPPLY dní za doplatek COPAY; bez peněz se nevyzvedne.
##   * ÚČINEK: nástup podle ONSET (ne hned), osobní odpověď (resp – někomu první lék nesedí), pravidelnost (adh,
##     klouzavý průměr po dnech). VEDLEJŠÍ ÚČINKY (se): nejsilnější na začátku, za SE_FADE_DAYS odezní – u části lidí
##     zůstanou (se_persist). Otupělost „jako za sklem“ (blunt) u části lidí na antidepresivu.
##   * VYSAZENÍ: naráz (sám / došly prášky / MISS_STOP_DAYS bez dávky) po ≥ DISC_MIN_DAYS = vysazovací příznaky na
##     DISC_DAYS dní. Po domluvě postupně (taper, TAPER_DAYS) = bez příznaků.
##   * ZKLIDNĚNÍ (bridge): nejvýš BRIDGE_MAX_PER_DAY za den, předpis na BRIDGE_DAYS dní (jedno prodloužení). Tolerance
##     a – jen s povolenými tématy závislostí – závislost; když předpis skončí při závislosti, přijde odraz úzkosti.
##
## Modul je ČISTÁ DATA (jako Therapy): nezná postavy ani uzly; dopady aplikuje MedicationHooks. Peníze jdou přes
## peněženku (`funds`, `adjust_funds(amount, now, kind, actor)`) NEUTRÁLNĚ („cash_out“ bez jména). Jen autorita.
## Žádné skutečné názvy léků ani dávky – herní abstrakce; čísla jsou balanc, ne klinická data.

const Career := preload("res://scripts/sim/career.gd")

const VERSION := 1
const DAY := 1440.0

const TRACKS := ["public", "private"]
const STAGES := ["", "waiting", "care", "ended"]
const MEDS := ["", "ad", "ap"]
const KINDS := ["general", "depression", "anxiety", "psychosis"]
const END_REASONS := ["", "no_med", "tapered", "dropped", "quit"]
const DECISIONS := ["", "no_med", "start", "continue", "switch", "adherence", "taper_hold"]
const MED_LABEL := {"ad": "antidepresivum", "ap": "antipsychotikum"}
const TRACK_LABEL := {"public": "přes pojišťovnu", "private": "soukromě"}
const PSYCHIATRISTS := ["MUDr. Novotná", "MUDr. Král", "MUDr. Procházková", "MUDr. Veselý", "MUDr. Bartošová"]

# ------------------------------------------------------------------ logistika
const PUBLIC_WAIT := [10, 42]
const PRIVATE_WAIT := [2, 7]
const VISIT_FEE := 1500
const COPAY := 120
const SUPPLY := 30
const SUPPLY_MAX := 60
const FOLLOW_FIRST := 21
const FOLLOW := {"public": 42, "private": 28}
const SLOT_HOURS := [8, 10, 13, 15]
const OFFICE_OPEN := 8
const OFFICE_CLOSE := 18
const LEAVE_BEFORE := 45.0
const LATE_LIMIT := 20.0
## Přes pojišťovnu MISS_DROP neomluvených absencí za sebou = vyřazení z péče (lék dojde se zásobou).
const MISS_DROP := 2
const AI_REBOOK_COOLDOWN := 10
## Pod touto potřebou (a bez psychotického prožívání) psychiatr léky nenasadí a doporučí terapii.
const NEED_MED := 0.35

# ------------------------------------------------------------------ účinek (herní balanc)
## Dny od začátku užívání: [začátek nástupu, plný účinek].
const ONSET := {"ad": [7.0, 28.0], "ap": [3.0, 14.0]}
## Energie a spánek se u antidepresiva zlepšují dřív než nálada (o kolik dní dřív).
const VIGOUR_LEAD := 6.0
const RESPONSE_P := 0.65
const RESPONSE_P_SWITCH := 0.72
const NONRESP_MAX := 0.2
const NONRESP_DAYS := 42
const SE_FADE_DAYS := 14.0
const SE_PERSIST_P := 0.3
const SE_PERSIST_LEVEL := 0.45
## Na kontrole: vedlejší účinky nad touto úrovní po odeznívací době = změna léku (přetrvávající u citlivějších lidí).
const SE_SWITCH := 0.35
const BLUNT_P := 0.25
const ADH_ALPHA := 0.25
const ADH_START := 0.8
const ADH_OK := 0.6
const MISS_STOP_DAYS := 4
const DISC_MIN_DAYS := 21
const DISC_DAYS := [5, 10]
const TAPER_DAYS := 14
## Vysazení naráz dřív než po EARLY_STOP_DAYS dnech zvyšuje riziko návratu potíží.
const EARLY_STOP_DAYS := 120

# ------------------------------------------------------------------ zklidnění (most)
const BRIDGE_DAYS := 14
const BRIDGE_MAX_PER_DAY := 2
const BRIDGE_GAP := 240.0
const BRIDGE_DEP_GAIN := 0.035
const BRIDGE_DEP_DECAY := 0.03
const BRIDGE_TOL_GAIN := 0.03
const BRIDGE_TOL_DECAY := 0.04
const REBOUND_DEP := 0.25
const REBOUND_DAYS := [3, 7]
const BRIDGE_REFUSE_DEP := 0.3

# ------------------------------------------------------------------ limity (snapshot)
const MAX_PEOPLE := 256
const MAX_NAME := 64
const T_ABS := 1.0e10
const COUNT_MAX := 100000
const MONEY_MAX := 100000000
const DAY_MIN := -1000000
const DAY_MAX := 100000000
## Kolik dní najednou se dohání po dlouhém výpadku (zbytek se přeskočí jako „bez dávky“).
const CATCHUP_MAX := 60

var people := {}
var stats := {"booked": 0, "visits": 0, "missed": 0, "started": 0, "switched": 0, "no_med": 0, "doses": 0,
	"calm": 0, "combo": 0, "stopped": 0, "disc": 0, "tapered": 0, "rebound": 0, "lapsed": 0, "copay": 0, "fees": 0,
	"no_copay": 0, "dropped": 0}


static func day_of(now: float) -> int:
	return Career.day_of(now)


static func is_office(now: float) -> bool:
	if not is_finite(now):
		return false
	var h := int(Career.minute_of(now) / 60.0)
	return Career.weekday_of(Career.day_of(now)) < 5 and h >= OFFICE_OPEN and h < OFFICE_CLOSE


static func doctor_name(i: int) -> String:
	return PSYCHIATRISTS[posmod(i, PSYCHIATRISTS.size())]


static func _new_rec() -> Dictionary:
	return {"stage": "", "track": "public", "doc": 0, "visits": 0, "missed": 0, "missed_row": 0, "next_appt": -1.0,
		"booked_t": 0.0, "last_t": 0.0, "in_visit": false, "kind": "general", "med": "", "med_t": 0.0,
		"switches": 0, "resp": 0.0, "se": 0.0, "se_persist": false, "blunt": false, "supply": 0,
		"taken_day": DAY_MIN, "prev_taken_day": DAY_MIN, "adh": ADH_START, "doses": 0, "miss_run": 0, "taper_until": -1.0, "disc_until": -1.0,
		"disc_len": 0.0, "disc_level": 0.0, "felt": false, "bridge_left": 0, "bridge_day": DAY_MIN,
		"bridge_today": 0, "bridge_t": -1.0e9, "bridge_dep": 0.0, "bridge_tol": 0.0, "bridge_renewed": false,
		"rebound_until": -1.0, "end_reason": "", "ended_t": 0.0, "courses": 0, "day_done": DAY_MIN,
		"ai_day": DAY_MIN, "ai_appt": -1.0, "ai_go": false, "ai_take_day": DAY_MIN, "ai_take_go": false,
		"ai_calm_t": -1.0e9, "paid": 0}


static func _valid_name(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


func rec(n: String, create := false) -> Dictionary:
	if people.has(n):
		return people[n]
	if not create or not _valid_name(n) or people.size() >= MAX_PEOPLE:
		return {}
	var r := _new_rec()
	people[n] = r
	return r


func in_care(n: String) -> bool:
	var r := rec(n)
	return not r.is_empty() and String(r["stage"]) in ["waiting", "care"]


func on_med(n: String) -> bool:
	var r := rec(n)
	return not r.is_empty() and String(r["med"]) != ""


static func next_slot(after: float, slot: int) -> float:
	var hour: int = SLOT_HOURS[posmod(slot, SLOT_HOURS.size())]
	var d := day_of(after)
	for i in 21:
		var t := float(d + i - 1) * DAY + float(hour) * 60.0
		if Career.weekday_of(d + i) < 5 and t >= after:
			return t
	return float(d + 20) * DAY + float(hour) * 60.0


func _schedule(r: Dictionary, now: float, days: int) -> void:
	var prev := float(r["next_appt"])
	var slot := SLOT_HOURS.find(int(Career.minute_of(prev) / 60.0)) if prev >= 0.0 else 0
	r["next_appt"] = next_slot(float(day_of(now) - 1 + days) * DAY, maxi(slot, 0))


static func _roll(rolls: Array, i: int) -> float:
	if i >= rolls.size():
		return 0.5
	var v = rolls[i]
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return 0.5
	return clampf(float(v), 0.0, 0.999999) if is_finite(float(v)) else 0.5


static func _f01(v, def: float) -> float:
	if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
		return clampf(float(v), 0.0, 1.0)
	return def


# ------------------------------------------------------------------ objednání

## rolls = [čekací lhůta, hodina termínu, lékař]. Vrací {"ok", "reason", "appt", "doctor", "track", "wait_days"}.
func book(n: String, track: String, now: float, rolls: Array) -> Dictionary:
	if not TRACKS.has(track) or not is_finite(now) or not _valid_name(n):
		return {"ok": false, "reason": "unknown"}
	var r := rec(n, true)
	if r.is_empty():
		return {"ok": false, "reason": "unknown"}
	if String(r["stage"]) in ["waiting", "care"]:
		return {"ok": false, "reason": "med_already"}
	var wr: Array = PUBLIC_WAIT if track == "public" else PRIVATE_WAIT
	var wait_days := clampi(int(wr[0]) + int(floorf(_roll(rolls, 0) * float(int(wr[1]) - int(wr[0]) + 1))), int(wr[0]), int(wr[1]))
	var doc := int(floorf(_roll(rolls, 2) * float(PSYCHIATRISTS.size()))) % PSYCHIATRISTS.size()
	# Nový kurz péče: léky, zásoba a stav „mostu“ z dřívějška zůstávají (člověk je může dál mít / vysazovat);
	# mění se jen logistika návštěv.
	r["stage"] = "waiting"
	r["track"] = track
	r["doc"] = doc
	r["visits"] = 0
	r["missed_row"] = 0
	r["end_reason"] = ""
	r["in_visit"] = false
	r["booked_t"] = now
	r["last_t"] = now
	r["ai_appt"] = -1.0
	r["ai_go"] = false
	r["next_appt"] = next_slot(float(day_of(now) - 1 + wait_days) * DAY, int(floorf(_roll(rolls, 1) * float(SLOT_HOURS.size()))))
	stats["booked"] = int(stats["booked"]) + 1
	return {"ok": true, "reason": "", "appt": float(r["next_appt"]), "doctor": doctor_name(doc), "track": track,
		"wait_days": wait_days}


## "none" / "early" / "open" / "missed".
func window(n: String, now: float) -> String:
	var r := rec(n)
	if r.is_empty() or not String(r["stage"]) in ["waiting", "care"] or float(r["next_appt"]) < 0.0 or not is_finite(now):
		return "none"
	var d := now - float(r["next_appt"])
	if d < -LEAVE_BEFORE:
		return "early"
	if d > LATE_LIMIT:
		return "missed"
	return "open"


## ctx: {"age", "content" (duševní zdraví), "funds", "addiction" (témata závislostí povolena)}.
func command_block(n: String, id: String, now: float, ctx: Dictionary) -> String:
	if not bool(ctx.get("content", true)):
		return "content"
	if int(ctx.get("age", 18)) < 18:
		return "minor"
	var r := rec(n)
	var stage := String(r.get("stage", ""))
	var funds := int(ctx.get("funds", 0))
	var med := String(r.get("med", ""))
	match id:
		"med_book_public", "med_book_private":
			if stage in ["waiting", "care"]:
				return "med_already"
			if not is_office(now):
				return "closed"
			if id == "med_book_private" and funds < VISIT_FEE:
				return "med_no_money"
		"med_visit":
			if not stage in ["waiting", "care"]:
				return "med_no_care"
			if bool(r["in_visit"]):
				return "med_already_there"
			match window(n, now):
				"early":
					return "med_not_yet"
				"missed", "none":
					return "med_no_appt"
			if String(r["track"]) == "private" and funds < VISIT_FEE:
				return "med_no_money"
		"med_take":
			if med == "":
				return "med_no_med"
			if int(r["taken_day"]) == day_of(now):
				return "med_taken"
			if int(r["supply"]) <= 0:
				return "med_no_supply"
		"med_calm":
			if int(r.get("bridge_left", 0)) <= 0:
				return "med_no_bridge"
			if int(r["bridge_day"]) == day_of(now) and int(r["bridge_today"]) >= BRIDGE_MAX_PER_DAY:
				return "med_bridge_limit"
			if now - float(r["bridge_t"]) < BRIDGE_GAP and now >= float(r["bridge_t"]):
				return "med_bridge_gap"
		"med_stop":
			if med == "":
				return "med_no_med"
		"med_taper":
			if med == "":
				return "med_no_med"
			if float(r["taper_until"]) >= 0.0:
				return "med_tapering"
			if not stage in ["waiting", "care"]:
				return "med_no_care"
			if not is_office(now):
				return "closed"
		_:
			return "unknown"
	return ""


static func block_text(code: String) -> String:
	match code:
		"content":
			return "Témata duševního zdraví jsou v nastavení vypnutá."
		"minor":
			return "Tohle řeší dospělí."
		"closed":
			return "Ordinace teď telefon nebere. Volat se dá ve všední dny od 8 do 18."
		"med_already":
			return "K psychiatrovi už objednaný(á) jsem."
		"med_no_money":
			return "Na soukromou návštěvu psychiatra teď nemáme. Přes pojišťovnu je to zdarma, jen se čeká."
		"med_no_care":
			return "K psychiatrovi teď nechodím."
		"med_already_there":
			return "U psychiatra už jsem."
		"med_not_yet":
			return "Na návštěvu u psychiatra je ještě brzo."
		"med_no_appt":
			return "Teď u psychiatra termín nemám."
		"med_no_med":
			return "Žádné léky teď neberu."
		"med_taken":
			return "Dnešní lék už mám za sebou."
		"med_no_supply":
			return "Prášky došly. Bez receptu a doplatku nové nebudou."
		"med_no_bridge":
			return "Nic na zklidnění předepsané nemám."
		"med_bridge_limit":
			return "Víc než dvakrát za den to lékař nepředepsal."
		"med_bridge_gap":
			return "Od posledního prášku na zklidnění uběhlo málo času."
		"med_tapering":
			return "Léky už postupně vysazuju."
	return "Tohle teď nejde."


# ------------------------------------------------------------------ návštěva

## Začátek návštěvy (odchod z domu). Soukromě se platí hned (neutrálně). Vrací {"ok", "reason", "fee"}.
func begin_visit(n: String, now: float, wallet) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not String(r["stage"]) in ["waiting", "care"]:
		return {"ok": false, "reason": "med_no_care"}
	if bool(r["in_visit"]):
		return {"ok": false, "reason": "med_already_there"}
	var w := window(n, now)
	if w == "early":
		return {"ok": false, "reason": "med_not_yet"}
	if w != "open":
		return {"ok": false, "reason": "med_no_appt"}
	var fee := 0
	if String(r["track"]) == "private":
		if wallet == null or int(wallet.funds) < VISIT_FEE:
			return {"ok": false, "reason": "med_no_money"}
		fee = -int(wallet.adjust_funds(-VISIT_FEE, now, "cash_out", ""))
		if fee != VISIT_FEE:
			if fee > 0:
				wallet.adjust_funds(fee, now, "cash_in", "")
			return {"ok": false, "reason": "med_no_money"}
		r["paid"] = mini(int(r["paid"]) + fee, MONEY_MAX)
		stats["fees"] = int(stats["fees"]) + fee
	r["in_visit"] = true
	r["last_t"] = now
	return {"ok": true, "reason": "", "fee": fee}


## Dny užívání současného léku (0 bez léku).
static func days_on(r: Dictionary, now: float) -> float:
	if String(r.get("med", "")) == "" or not is_finite(now):
		return 0.0
	return maxf(0.0, (now - float(r["med_t"])) / DAY)


func _start_med(r: Dictionary, med: String, now: float, rolls: Array, base: int) -> void:
	var p := RESPONSE_P if int(r["switches"]) == 0 else RESPONSE_P_SWITCH
	var works := _roll(rolls, base) < p
	r["med"] = med
	r["med_t"] = now
	r["resp"] = (0.6 + 0.4 * _roll(rolls, base + 1)) if works else NONRESP_MAX * _roll(rolls, base + 1)
	r["se"] = 0.15 + 0.85 * _roll(rolls, base + 2)
	r["se_persist"] = _roll(rolls, base + 3) < SE_PERSIST_P
	r["blunt"] = med == "ad" and _roll(rolls, base + 4) < BLUNT_P
	r["adh"] = ADH_START
	r["miss_run"] = 0
	r["taper_until"] = -1.0
	r["felt"] = false
	r["taken_day"] = DAY_MIN
	r["prev_taken_day"] = DAY_MIN
	# Dny před nasazením se do pravidelnosti nepočítají.
	r["day_done"] = maxi(int(r["day_done"]), day_of(now))


## Konec návštěvy. inp: {"frac", "kind" (KINDS), "need" 0..1, "acute" 0..1 (akutní úzkost), "addiction_risk" bool,
## "se_bother" 0..1 (jak moc vedlejší účinky obtěžují – hlásí postava), "now"}.
## rolls = [rozhodnutí lékaře / odpověď na lék, odpověď, vedlejší účinky, přetrvání, otupělost, hodina kontroly].
## Vrací událost pro MedicationHooks ({} = nic).
func resolve_visit(n: String, inp: Dictionary, rolls: Array, wallet) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not bool(r["in_visit"]):
		return {}
	var now := float(inp.get("now", 0.0))
	if not is_finite(now):
		now = float(r["last_t"])
	r["in_visit"] = false
	r["last_t"] = now
	var frac := _f01(inp.get("frac", 1.0), 1.0)
	var kind := String(inp.get("kind", "general"))
	if not KINDS.has(kind):
		kind = "general"
	var need := _f01(inp.get("need", 0.0), 0.0)
	var acute := _f01(inp.get("acute", 0.0), 0.0)
	var bother := _f01(inp.get("se_bother", 0.0), 0.0)
	var risk := bool(inp.get("addiction_risk", false))
	var ev := {"attended": false, "cut_short": false, "decision": "", "med": String(r["med"]), "prev_med": String(r["med"]),
		"bridge": false, "bridge_refused": false, "refill": false, "no_copay": false, "copay": 0, "first": false,
		"doctor": doctor_name(int(r["doc"])), "kind": kind, "next_appt": -1.0, "ended": false}
	if frac < 0.5:
		ev["cut_short"] = true
		_schedule(r, now, 7)
		ev["next_appt"] = float(r["next_appt"])
		return ev
	ev["attended"] = true
	ev["first"] = int(r["visits"]) == 0
	r["visits"] = mini(int(r["visits"]) + 1, COUNT_MAX)
	r["missed_row"] = 0
	r["stage"] = "care"
	r["kind"] = kind
	stats["visits"] = int(stats["visits"]) + 1
	var med := String(r["med"])
	var decision := "continue"
	if med == "":
		if need < NEED_MED and kind != "psychosis":
			decision = "no_med"
		else:
			decision = "start"
			_start_med(r, "ap" if kind == "psychosis" else "ad", now, rolls, 0)
			stats["started"] = int(stats["started"]) + 1
	elif float(r["taper_until"]) >= 0.0:
		decision = "taper_hold"
	else:
		var d := days_on(r, now)
		var se_now := side_level(r, now)
		if (se_now >= SE_SWITCH and d >= SE_FADE_DAYS) or (bother >= 0.7 and d >= 7.0):
			decision = "switch"
		elif d >= float(NONRESP_DAYS) and float(r["resp"]) <= NONRESP_MAX + 0.001:
			decision = "switch" if float(r["adh"]) >= ADH_OK else "adherence"
		elif float(r["adh"]) < ADH_OK and d >= 14.0:
			decision = "adherence"
		if decision == "switch":
			var keep := String(r["med"])
			r["switches"] = mini(int(r["switches"]) + 1, COUNT_MAX)
			# Přechod na jiný lék vede lékař (překryv) – bez vysazovacích příznaků.
			_start_med(r, keep, now, rolls, 0)
			stats["switched"] = int(stats["switched"]) + 1
	ev["decision"] = decision
	# Most na zklidnění: jen při akutní úzkosti, bez rizika závislosti; jedno prodloužení, při známkách závislosti ne.
	if decision in ["start", "continue", "switch", "adherence"] and kind != "psychosis" and acute >= 0.5:
		if risk:
			ev["bridge_refused"] = true
		elif int(r["bridge_left"]) <= 0 and float(r["bridge_dep"]) >= BRIDGE_REFUSE_DEP:
			ev["bridge_refused"] = true
		elif decision == "start" or (int(r["bridge_left"]) <= 0 and not bool(r["bridge_renewed"])):
			if decision != "start":
				r["bridge_renewed"] = true
			r["bridge_left"] = BRIDGE_DAYS
			ev["bridge"] = true
	# Recept a lékárna: zásoba za doplatek (neutrálně); bez peněz se nevyzvedne.
	if String(r["med"]) != "" and float(r["taper_until"]) < 0.0:
		if wallet != null and int(wallet.funds) >= COPAY:
			var got := -int(wallet.adjust_funds(-COPAY, now, "cash_out", ""))
			if got == COPAY:
				r["supply"] = mini(int(r["supply"]) + SUPPLY, SUPPLY_MAX)
				r["paid"] = mini(int(r["paid"]) + got, MONEY_MAX)
				stats["copay"] = int(stats["copay"]) + got
				ev["refill"] = true
				ev["copay"] = got
			elif got > 0:
				wallet.adjust_funds(got, now, "cash_in", "")
				ev["no_copay"] = true
		else:
			ev["no_copay"] = true
		if bool(ev["no_copay"]):
			stats["no_copay"] = int(stats["no_copay"]) + 1
	if decision == "no_med":
		stats["no_med"] = int(stats["no_med"]) + 1
		if String(r["med"]) == "" and int(r["bridge_left"]) <= 0:
			_end(r, "no_med", now)
			ev["ended"] = true
	if not bool(ev["ended"]):
		_schedule(r, now, FOLLOW_FIRST if decision in ["start", "switch"] else int(FOLLOW.get(String(r["track"]), 42)))
	ev["med"] = String(r["med"])
	ev["next_appt"] = float(r["next_appt"])
	return ev


func _end(r: Dictionary, reason: String, now: float) -> void:
	r["stage"] = "ended"
	r["end_reason"] = reason
	r["ended_t"] = now
	r["next_appt"] = -1.0
	r["in_visit"] = false
	r["courses"] = mini(int(r["courses"]) + 1, COUNT_MAX)


## Zmeškaná návštěva. Soukromě bez storna (psychiatrovi se termín jen propadne), přes pojišťovnu po MISS_DROP
## absencích za sebou vyřazení z péče – lék, který už doma je, zůstává (a dojde).
func check_missed(n: String, now: float) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or bool(r["in_visit"]) or window(n, now) != "missed":
		return {}
	r["missed"] = mini(int(r["missed"]) + 1, COUNT_MAX)
	r["missed_row"] = mini(int(r["missed_row"]) + 1, COUNT_MAX)
	stats["missed"] = int(stats["missed"]) + 1
	var ev := {"missed": true, "dropped": false, "first": String(r["stage"]) == "waiting"}
	if String(r["track"]) == "public" and int(r["missed_row"]) >= MISS_DROP:
		_end(r, "dropped", now)
		stats["dropped"] = int(stats["dropped"]) + 1
		ev["dropped"] = true
	else:
		_schedule(r, now, 7)
	r["last_t"] = now
	return ev


# ------------------------------------------------------------------ užívání

func take(n: String, now: float) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or String(r["med"]) == "" or not is_finite(now):
		return {"ok": false, "reason": "med_no_med"}
	var day := day_of(now)
	if int(r["taken_day"]) == day:
		return {"ok": false, "reason": "med_taken"}
	if int(r["supply"]) <= 0:
		return {"ok": false, "reason": "med_no_supply"}
	r["supply"] = int(r["supply"]) - 1
	# Předchozí den si pamatujeme zvlášť: denní účetnictví může doběhnout až po ranní dávce (rychlý čas, načtení).
	r["prev_taken_day"] = int(r["taken_day"])
	r["taken_day"] = day
	r["doses"] = mini(int(r["doses"]) + 1, COUNT_MAX)
	r["miss_run"] = 0
	r["last_t"] = now
	stats["doses"] = int(stats["doses"]) + 1
	return {"ok": true, "reason": "", "first": int(r["doses"]) == 1, "supply": int(r["supply"])}


## Prášek na zklidnění. dep_on = témata závislostí povolena (jinak bez závislosti, jen tolerance).
## Vrací {"ok", "relief" 0..1 (menší s tolerancí), "dep"}.
func calm(n: String, now: float, dep_on: bool) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or int(r["bridge_left"]) <= 0 or not is_finite(now):
		return {"ok": false, "reason": "med_no_bridge"}
	var day := day_of(now)
	if int(r["bridge_day"]) != day:
		r["bridge_day"] = day
		r["bridge_today"] = 0
	if int(r["bridge_today"]) >= BRIDGE_MAX_PER_DAY:
		return {"ok": false, "reason": "med_bridge_limit"}
	if now - float(r["bridge_t"]) < BRIDGE_GAP and now >= float(r["bridge_t"]):
		return {"ok": false, "reason": "med_bridge_gap"}
	r["bridge_today"] = int(r["bridge_today"]) + 1
	r["bridge_t"] = now
	var relief := clampf(1.0 - 0.6 * float(r["bridge_tol"]), 0.3, 1.0)
	r["bridge_tol"] = clampf(float(r["bridge_tol"]) + BRIDGE_TOL_GAIN, 0.0, 1.0)
	if dep_on:
		r["bridge_dep"] = clampf(float(r["bridge_dep"]) + BRIDGE_DEP_GAIN, 0.0, 1.0)
	stats["calm"] = int(stats["calm"]) + 1
	return {"ok": true, "reason": "", "relief": relief, "dep": float(r["bridge_dep"])}


func _stop_now(r: Dictionary, now: float, rolls: Array) -> Dictionary:
	var d := days_on(r, now)
	var ev := {"stopped": true, "disc": false, "early": d < float(EARLY_STOP_DAYS), "med": String(r["med"]), "days": d,
		"felt_better": bool(r["felt"])}
	if d >= float(DISC_MIN_DAYS):
		var len_days := float(DISC_DAYS[0]) + _roll(rolls, 0) * float(int(DISC_DAYS[1]) - int(DISC_DAYS[0]))
		r["disc_until"] = now + len_days * DAY
		r["disc_len"] = len_days * DAY
		r["disc_level"] = 0.5 + 0.5 * _roll(rolls, 1)
		ev["disc"] = true
		stats["disc"] = int(stats["disc"]) + 1
	r["med"] = ""
	r["taper_until"] = -1.0
	r["miss_run"] = 0
	r["last_t"] = now
	return ev


## Vysazení naráz (vlastní rozhodnutí). rolls = [délka příznaků, síla].
func stop(n: String, now: float, rolls: Array) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or String(r["med"]) == "" or not is_finite(now):
		return {"ok": false}
	var ev := _stop_now(r, now, rolls)
	ev["ok"] = true
	stats["stopped"] = int(stats["stopped"]) + 1
	return ev


## Postupné vysazení po domluvě s lékařem.
func taper(n: String, now: float) -> bool:
	var r := rec(n)
	if r.is_empty() or String(r["med"]) == "" or float(r["taper_until"]) >= 0.0 or not is_finite(now):
		return false
	r["taper_until"] = now + float(TAPER_DAYS) * DAY
	r["last_t"] = now
	return true


# ------------------------------------------------------------------ účinek

## Nástup účinku 0..1 podle dnů užívání (lead = o kolik dní dřív – energie a spánek).
static func onset(med: String, d: float, lead := 0.0) -> float:
	var o: Array = ONSET.get(med, [7.0, 28.0])
	return clampf((d + lead - float(o[0])) / maxf(1.0, float(o[1]) - float(o[0])), 0.0, 1.0)


static func adh_factor(adh: float) -> float:
	return clampf((adh - 0.3) / 0.6, 0.0, 1.0)


static func taper_factor(r: Dictionary, now: float) -> float:
	var tu := float(r.get("taper_until", -1.0))
	if tu < 0.0:
		return 1.0
	return clampf((tu - now) / (float(TAPER_DAYS) * DAY), 0.0, 1.0)


## Síla vedlejších účinků teď (0..1): nejsilnější na začátku, odezní – u části lidí zůstanou.
static func side_level(r: Dictionary, now: float) -> float:
	if String(r.get("med", "")) == "":
		return 0.0
	var d := days_on(r, now)
	var fade := clampf(1.0 - d / SE_FADE_DAYS, 0.0, 1.0)
	var lvl := float(r["se"]) * (maxf(SE_PERSIST_LEVEL, fade) if bool(r["se_persist"]) else fade)
	# Kdo lék nebere, tomu vedlejší účinky slábnou spolu s ním.
	var recent := day_of(now) - int(r["taken_day"]) <= 1
	return clampf(lvl * (1.0 if recent else 0.3) * taper_factor(r, now), 0.0, 1.0)


## Souhrn dopadů pro MedicationHooks. eff = léčebný účinek, vigour = energie (u ad dřív), se, blunt, disc, rebound.
func effect(n: String, now: float) -> Dictionary:
	var r := rec(n)
	var out := {"med": "", "eff": 0.0, "vigour": 0.0, "se": 0.0, "blunt": 0.0, "disc": 0.0, "rebound": 0.0}
	if r.is_empty() or not is_finite(now):
		return out
	var med := String(r["med"])
	out["med"] = med
	if med != "":
		var d := days_on(r, now)
		var base := float(r["resp"]) * adh_factor(float(r["adh"])) * taper_factor(r, now)
		out["eff"] = clampf(onset(med, d) * base, 0.0, 1.0)
		out["vigour"] = clampf(onset(med, d, VIGOUR_LEAD if med == "ad" else 0.0) * base, 0.0, 1.0)
		out["se"] = side_level(r, now)
		if bool(r["blunt"]):
			out["blunt"] = clampf(0.6 * onset(med, d) * adh_factor(float(r["adh"])) * taper_factor(r, now), 0.0, 1.0)
	var du := float(r["disc_until"])
	if du > now and float(r["disc_len"]) > 0.0:
		out["disc"] = clampf(float(r["disc_level"]) * (du - now) / float(r["disc_len"]), 0.0, 1.0)
	if float(r["rebound_until"]) > now:
		out["rebound"] = clampf(0.4 + float(r["bridge_dep"]), 0.0, 1.0)
	return out


## Denní účetnictví (volá MedicationHooks.tick při změně dne): pravidelnost, „samovolné“ vysazení po dnech bez
## dávky / když prášky došly, konec postupného vysazení, odpočet mostu a odraz úzkosti. rolls = [délka, síla, odraz].
## Vrací {"days", "lapsed", "ran_out", "disc", "early", "tapered", "bridge_end", "rebound", "felt", "med"}.
func daily(n: String, now: float, rolls: Array) -> Dictionary:
	var r := rec(n)
	var ev := {"days": 0, "lapsed": false, "ran_out": false, "disc": false, "early": false, "tapered": false,
		"bridge_end": false, "rebound": false, "felt": false, "med": String(r.get("med", ""))}
	if r.is_empty() or not is_finite(now):
		return ev
	var today := day_of(now)
	var last := int(r["day_done"])
	if last == DAY_MIN or last > today:
		r["day_done"] = today
		return ev
	if last == today:
		return ev
	var n_days := mini(today - last, CATCHUP_MAX)
	for i in n_days:
		var d := today - n_days + i   # uzavíraný den (včera a dřív)
		if String(r["med"]) != "":
			var took := int(r["taken_day"]) == d or int(r["prev_taken_day"]) == d
			r["adh"] = clampf(float(r["adh"]) * (1.0 - ADH_ALPHA) + (ADH_ALPHA if took else 0.0), 0.0, 1.0)
			if took:
				r["miss_run"] = 0
			else:
				r["miss_run"] = mini(int(r["miss_run"]) + 1, COUNT_MAX)
		if int(r["bridge_left"]) > 0:
			r["bridge_left"] = int(r["bridge_left"]) - 1
			if int(r["bridge_left"]) == 0:
				ev["bridge_end"] = true
				if float(r["bridge_dep"]) >= REBOUND_DEP:
					var rd := float(REBOUND_DAYS[0]) + _roll(rolls, 2) * float(int(REBOUND_DAYS[1]) - int(REBOUND_DAYS[0]))
					r["rebound_until"] = float(d) * DAY + rd * DAY
					ev["rebound"] = true
					stats["rebound"] = int(stats["rebound"]) + 1
		if int(r["bridge_day"]) != d:
			r["bridge_dep"] = clampf(float(r["bridge_dep"]) - BRIDGE_DEP_DECAY, 0.0, 1.0)
			r["bridge_tol"] = clampf(float(r["bridge_tol"]) - BRIDGE_TOL_DECAY, 0.0, 1.0)
	ev["days"] = n_days
	r["day_done"] = today
	if String(r["med"]) != "":
		if float(r["taper_until"]) >= 0.0 and now >= float(r["taper_until"]):
			r["med"] = ""
			r["taper_until"] = -1.0
			ev["tapered"] = true
			stats["tapered"] = int(stats["tapered"]) + 1
			if String(r["stage"]) == "care" and int(r["bridge_left"]) <= 0:
				_end(r, "tapered", now)
		elif int(r["miss_run"]) >= MISS_STOP_DAYS and float(r["taper_until"]) < 0.0:
			ev["ran_out"] = int(r["supply"]) <= 0
			var st := _stop_now(r, now, rolls)
			ev["lapsed"] = true
			ev["disc"] = bool(st["disc"])
			ev["early"] = bool(st["early"])
			stats["lapsed"] = int(stats["lapsed"]) + 1
	if String(r["med"]) != "" and not bool(r["felt"]):
		var e := effect(n, now)
		if float(e["eff"]) >= 0.45:
			r["felt"] = true
			ev["felt"] = true
	ev["med"] = String(r["med"])
	return ev


# ------------------------------------------------------------------ AI

## Rozhodnutí AI (inp: "need", "barrier", "funds", "stigma_fear", "arousal" 0..100, "alcohol" 0..1, "impulsive" 0..1,
## "hour"; hody "roll"/"roll2"/"roll3" (testy) nebo "rng" – táhne se jen při skutečném rozhodování).
func ai_choice(n: String, inp: Dictionary, now: float) -> String:
	if not is_finite(now):
		return ""
	var r := rec(n)
	var stage := String(r.get("stage", ""))
	var barrier := _f01(inp.get("barrier", 0.0), 0.0)
	var fear := _f01(inp.get("stigma_fear", 0.0), 0.0)
	var funds := int(inp.get("funds", 0))
	var day := day_of(now)
	# Návštěva: jednou za termín jít / nejít.
	if stage in ["waiting", "care"] and not bool(r["in_visit"]) and window(n, now) == "open":
		if float(r["ai_appt"]) != float(r["next_appt"]):
			r["ai_appt"] = float(r["next_appt"])
			var p_skip := clampf(0.05 + 0.4 * barrier + 0.15 * fear, 0.03, 0.55)
			r["ai_go"] = _ir(inp, "roll") >= p_skip
		if bool(r["ai_go"]) and (String(r["track"]) != "private" or funds >= VISIT_FEE):
			return "med_visit"
	var med := String(r.get("med", ""))
	var hour := int(inp.get("hour", 12))
	# Denní dávka: jednou denně rozhodnout (ráno), pak vzít, dokud není vzatá.
	if med != "" and int(r["supply"]) > 0 and int(r["taken_day"]) != day and hour >= 7 and hour < 23:
		if int(r["ai_take_day"]) != day:
			r["ai_take_day"] = day
			var se_now := side_level(r, now)
			var p_take := clampf(0.95 - 0.35 * barrier - 0.35 * se_now - 0.15 * fear, 0.35, 0.97)
			r["ai_take_go"] = _ir(inp, "roll") < p_take
		if bool(r["ai_take_go"]):
			return "med_take"
	# Zklidnění při vysoké úzkosti (nejvýš jednou za hodinu rozhodnout). S alkoholem jen impulzivní a vzácně.
	if int(r.get("bridge_left", 0)) > 0 and float(inp.get("arousal", 0.0)) >= 60.0 and now - float(r["ai_calm_t"]) >= 60.0:
		r["ai_calm_t"] = now
		var alc := _f01(inp.get("alcohol", 0.0), 0.0)
		var p_calm := 0.6 if alc < 0.15 else 0.15 * _f01(inp.get("impulsive", 0.0), 0.0)
		if _ir(inp, "roll3") < p_calm:
			return "med_calm"
	if stage in ["", "ended"] and med == "":
		var need := _f01(inp.get("need", 0.0), 0.0)
		if need < 0.55 or not is_office(now):
			return ""
		if stage == "ended" and String(r["end_reason"]) in ["dropped", "quit", "no_med"] \
				and now - float(r["ended_t"]) < float(AI_REBOOK_COOLDOWN) * DAY:
			return ""
		if r.is_empty():
			r = rec(n, true)
			if r.is_empty():
				return ""
	if int(r.get("ai_day", DAY_MIN)) == day:
		return ""
	r["ai_day"] = day
	if med != "":
		var d := days_on(r, now)
		var need2 := _f01(inp.get("need", 0.0), 0.0)
		var se2 := side_level(r, now)
		if float(r["taper_until"]) < 0.0:
			# „Už je mi líp, tak to vysadím“ – nebo vedlejší účinky, které už nejde vydržet.
			var p_stop := 0.0
			if d >= 30.0 and need2 < 0.2:
				p_stop += 0.03
			if se2 >= 0.55 and d >= 7.0:
				p_stop += 0.05
			if p_stop > 0.0 and _ir(inp, "roll2") < p_stop:
				return "med_stop"
			if d >= 180.0 and need2 < 0.15 and stage == "care" and is_office(now) and _ir(inp, "roll3") < 0.05:
				return "med_taper"
		return ""
	if stage in ["waiting", "care"]:
		return ""
	var need3 := _f01(inp.get("need", 0.0), 0.0)
	var p_book := clampf((need3 - 0.5) * 0.6 * (1.0 - 0.5 * barrier) * (1.0 - 0.5 * fear), 0.0, 0.3)
	if _ir(inp, "roll") >= p_book:
		return ""
	if funds >= 4 * VISIT_FEE and _ir(inp, "roll2") < 0.3:
		return "med_book_private"
	return "med_book_public"


static func _ir(inp: Dictionary, key: String) -> float:
	if inp.has(key):
		var v = inp[key]
		if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
			return clampf(float(v), 0.0, 1.0)
		return 0.5
	var g = inp.get("rng")
	if g is RandomNumberGenerator:
		return (g as RandomNumberGenerator).randf()
	return 0.5


# ------------------------------------------------------------------ HUD

const WEEKDAYS := ["po", "út", "st", "čt", "pá", "so", "ne"]


static func appt_text(t: float, now: float) -> String:
	if t < 0.0 or not is_finite(t):
		return "—"
	var d := day_of(t)
	var m := Career.minute_of(t)
	var days := d - day_of(now)
	var when := "dnes" if days == 0 else ("zítra" if days == 1 else "za %d dní" % days)
	return "%s %d:%02d (%s)" % [WEEKDAYS[Career.weekday_of(d)], int(m / 60.0), int(fposmod(m, 60.0)), when]


static func onset_text(e: float, d: float) -> String:
	if d < 7.0:
		return "zatím bez účinku – zabírá až po týdnech"
	if e < 0.2:
		return "zatím to moc necítím"
	if e < 0.5:
		return "možná to začíná zabírat"
	return "zabírá"


## Řádky do soukromého HUD (rodové značky „(a)“ převede SimAgent.gendered).
func private_lines(n: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	var r := rec(n)
	if r.is_empty():
		return out
	var stage := String(r["stage"])
	var doc := doctor_name(int(r["doc"]))
	match stage:
		"waiting":
			out.append("Psychiatr (%s, %s): čekám na první návštěvu – %s" % [TRACK_LABEL[String(r["track"])], doc,
				appt_text(float(r["next_appt"]), now)])
		"care":
			out.append("Psychiatr (%s, %s): další kontrola %s" % [TRACK_LABEL[String(r["track"])], doc,
				appt_text(float(r["next_appt"]), now)])
			if bool(r["in_visit"]):
				out.append("Právě jsem u psychiatra.")
		"ended":
			if now - float(r["ended_t"]) < 14.0 * DAY:
				match String(r["end_reason"]):
					"no_med":
						out.append("Psychiatr vyhodnotil, že léky teď nejsou potřeba, a doporučil terapii. Kdyby se to zhoršilo, můžu přijít znovu.")
					"dropped":
						out.append("Po vynechaných kontrolách mě psychiatr vyřadil. Objednat se znovu jde.")
					"tapered":
						out.append("Léky jsem po domluvě vysadil(a). Kdyby se to vracelo, můžu se objednat.")
	var med := String(r["med"])
	if med != "":
		var e := effect(n, now)
		var d := days_on(r, now)
		out.append("Lék (%s): %s. Zásoba na %d dní%s." % [MED_LABEL.get(med, "lék"), onset_text(float(e["eff"]), d),
			int(r["supply"]), ", dnes už vzatý" if int(r["taken_day"]) == day_of(now) else ", dnes ještě ne"])
		if float(r["taper_until"]) >= 0.0:
			out.append("Léky postupně vysazuju (do %s)." % appt_text(float(r["taper_until"]), now))
		if float(e["se"]) >= 0.15:
			out.append("Vedlejší účinky: %s." % ("pořád otravují" if bool(r["se_persist"]) and d >= SE_FADE_DAYS else "na začátku to bývá horší, většinou to odezní"))
		if float(e["blunt"]) >= 0.2:
			out.append("Jako bych byl(a) za sklem – míň smutku, ale i míň radosti. Stojí za to říct lékaři.")
		if int(r["supply"]) <= 5:
			out.append("Prášky docházejí. Nový recept je na kontrole u psychiatra.")
		if float(r["adh"]) < ADH_OK and d >= 7.0:
			out.append("Léky beru nepravidelně – pak nefungují, jak mají.")
		# Gemini audit 6. 12. večer #4/#9: vysvětlit, ne trestat. Nezabírá = běžná věc, lék se dá změnit; zlepšení
		# neznamená hned vysadit.
		if d >= 28.0 and float(e["eff"]) < 0.2 and float(r["adh"]) >= ADH_OK and float(r["taper_until"]) < 0.0:
			out.append("Lék zatím nezabírá. To se stává – na kontrole se dá změnit.")
		if med == "ad" and bool(r["felt"]) and d < float(EARLY_STOP_DAYS) and float(r["taper_until"]) < 0.0:
			out.append("Je mi líp. Lékař radí léky ještě pár měsíců nechat a pak je vysazovat postupně, ne naráz.")
	if int(r["bridge_left"]) > 0:
		out.append("Na zklidnění: předpis ještě na %d dní, nejvýš dvakrát denně. S alkoholem nikdy." % int(r["bridge_left"]))
	if float(r["bridge_dep"]) >= REBOUND_DEP and int(r["bridge_left"]) > 0:
		out.append("Bez prášku na zklidnění už to skoro nedám. To je varování, ne selhání – říct to lékaři.")
	var ef := effect(n, now)
	if float(ef["disc"]) > 0.0:
		out.append("Vysazování: závratě, podrážděnost, „výboje“ v hlavě. Odezní – rychlé vysazení se příště líp domluví s lékařem.")
	if float(ef["rebound"]) > 0.0:
		out.append("Bez prášků na zklidnění je úzkost na pár dní horší. Odezní.")
	return out


# ------------------------------------------------------------------ snapshot

func to_dict() -> Dictionary:
	var pp := {}
	for n in people:
		pp[n] = (people[n] as Dictionary).duplicate(true)
	return {"version": VERSION, "people": pp, "stats": stats.duplicate()}


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func _intlike(v) -> bool:
	return _num(v) and float(v) == floorf(float(v))


static func _valid_record(r) -> bool:
	if typeof(r) != TYPE_DICTIONARY:
		return false
	var ref := _new_rec()
	if (r as Dictionary).size() != ref.size():
		return false
	for k in ref:
		if not (r as Dictionary).has(k):
			return false
		var v = r[k]
		match typeof(ref[k]):
			TYPE_BOOL:
				if typeof(v) != TYPE_BOOL:
					return false
			TYPE_STRING:
				if typeof(v) != TYPE_STRING or String(v).length() > 16:
					return false
			TYPE_INT:
				if not _intlike(v):
					return false
			TYPE_FLOAT:
				if not _num(v):
					return false
	if not STAGES.has(String(r["stage"])) or not TRACKS.has(String(r["track"])) or not MEDS.has(String(r["med"])) \
			or not KINDS.has(String(r["kind"])) or not END_REASONS.has(String(r["end_reason"])):
		return false
	if int(r["doc"]) < 0 or int(r["doc"]) >= PSYCHIATRISTS.size():
		return false
	for k in ["resp", "se", "adh", "disc_level", "bridge_dep", "bridge_tol"]:
		if float(r[k]) < 0.0 or float(r[k]) > 1.0:
			return false
	for k in ["visits", "missed", "missed_row", "switches", "doses", "miss_run", "courses"]:
		if int(r[k]) < 0 or int(r[k]) > COUNT_MAX:
			return false
	if int(r["supply"]) < 0 or int(r["supply"]) > SUPPLY_MAX:
		return false
	if int(r["bridge_left"]) < 0 or int(r["bridge_left"]) > BRIDGE_DAYS:
		return false
	if int(r["bridge_today"]) < 0 or int(r["bridge_today"]) > BRIDGE_MAX_PER_DAY:
		return false
	if int(r["paid"]) < 0 or int(r["paid"]) > MONEY_MAX:
		return false
	for k in ["taken_day", "prev_taken_day", "bridge_day", "day_done", "ai_day", "ai_take_day"]:
		if int(r[k]) < DAY_MIN or int(r[k]) > DAY_MAX:
			return false
	for k in ["next_appt", "booked_t", "last_t", "med_t", "taper_until", "disc_until", "disc_len", "bridge_t",
			"rebound_until", "ended_t", "ai_appt", "ai_calm_t"]:
		if absf(float(r[k])) > T_ABS:
			return false
	if float(r["disc_len"]) < 0.0 or float(r["disc_len"]) > float(DISC_DAYS[1]) * DAY + 1.0:
		return false
	var stage := String(r["stage"])
	if stage in ["waiting", "care"] and float(r["next_appt"]) < 0.0:
		return false
	if not stage in ["waiting", "care"] and float(r["next_appt"]) >= 0.0:
		return false
	if bool(r["in_visit"]) and not stage in ["waiting", "care"]:
		return false
	if stage == "ended" and String(r["end_reason"]) == "":
		return false
	if stage != "ended" and String(r["end_reason"]) != "":
		return false
	if String(r["med"]) == "" and float(r["taper_until"]) >= 0.0:
		return false
	return true


static func validate_snapshot(d) -> bool:
	if typeof(d) != TYPE_DICTIONARY or not _intlike(d.get("version", -1)) or int(d.get("version", -1)) != VERSION:
		return false
	var pp = d.get("people")
	var st = d.get("stats")
	if typeof(pp) != TYPE_DICTIONARY or typeof(st) != TYPE_DICTIONARY or (pp as Dictionary).size() > MAX_PEOPLE:
		return false
	for n in pp:
		if not _valid_name(n) or not _valid_record(pp[n]):
			return false
	for k in st:
		if typeof(k) != TYPE_STRING or not _intlike(st[k]) or int(st[k]) < 0:
			return false
	return true


## Striktní načtení: nevalidní snapshot se odmítne celý (stav zůstane prázdný) a vrátí false.
func from_dict(d) -> bool:
	people = {}
	for k in stats:
		stats[k] = 0
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		return true
	if not validate_snapshot(d):
		push_warning("Medication: neplatný snapshot – léky začínají načisto.")
		return false
	var ref := _new_rec()
	for n in d["people"]:
		var src: Dictionary = d["people"][n]
		var r := {}
		for k in ref:
			match typeof(ref[k]):
				TYPE_INT:
					r[k] = int(src[k])
				TYPE_FLOAT:
					r[k] = float(src[k])
				TYPE_BOOL:
					r[k] = bool(src[k])
				_:
					r[k] = String(src[k])
		people[String(n)] = r
	for k in d["stats"]:
		if stats.has(k):
			stats[k] = int(d["stats"][k])
	return true
