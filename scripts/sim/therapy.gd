extends RefCounted
## Therapy – psychoterapie jako proces ((a) duševní zdraví, 6. 12. 2026).
##
## Proč: „Vyhledat odbornou pomoc“ (seek_help) byla jen 30minutová akce doma. Skutečná terapie je proces s
## vlastní logistikou a nejistotou: objednání, čekací lhůta, cena, docházka, terapeutický vztah, který se buduje
## (a někdy skřípe), úkoly mezi sezeními, vynechaná sezení, ukončení po dohodě i předčasný odchod.
##
##   * DVĚ CESTY: pojišťovna (zdarma, čekací lhůta 14–35 dní, sezení po 14 dnech, hrazený kurz PUBLIC_COURSE
##     sezení, MISS_REMOVE neomluvených absencí za sebou = vyřazení) a soukromě (2–5 dní, PRIVATE_FEE za sezení,
##     neomluvená absence = storno NO_SHOW_FEE). Objednat se jde jen telefonicky v pracovní dny 8–18 h.
##   * SEZENÍ je akce mimo parcelu (jako směna). Odejít jde v okně −LEAVE_BEFORE … +LATE_LIMIT minut kolem
##     termínu; kdo nepřijde do LATE_LIMIT, má absenci.
##   * TERAPEUTICKÝ VZTAH (alliance 0..1) roste s docházkou a s tím, jak terapeut „sedí“ (fit 0..1, deterministický
##     z dvojice člověk × terapeut). Roztržka (rupture) ho srazí; když člověk přijde i příště, roztržka se opraví a
##     vztah posílí (rupture–repair). Nesedící terapeut po POOR_FIT_SESSIONS sezeních = nápověda, že je v pořádku
##     zkusit jiného (ukončit a objednat se znovu – nový terapeut).
##   * FOKUS si sezení bere ze skutečného stavu postavy (trauma, zrada, deprese, úzkost, závislost, obecně) a
##     zadá k němu domácí úkol (akce doma). Splněný úkol zvyšuje přínos dalšího sezení.
##   * PŘÍNOS (eff) je mírný a kumulativní; dopady na psychiku aplikuje TherapyHooks přes existující API. Těžké
##     sezení (práce s traumatem / zradou) může dočasně zhoršit náladu, ale posune zpracování.
##   * UKONČENÍ: pojišťovna po PUBLIC_COURSE sezeních, soukromě po dohodě (progress ≥ COMPLETE_PROGRESS a aspoň
##     COMPLETE_MIN_SESSIONS sezení), nebo odchodem / vyřazením. Cesta zpátky je vždy otevřená (nové objednání).
##
## Modul je ČISTÁ DATA: nezná postavy ani uzly. Peníze jdou přes „peněženku“ (objekt s `funds` a
## `adjust_funds(amount, now, kind, actor)`, ve hře LotGrid) – platba je v knize rozpočtu NEUTRÁLNÍ („cash_out“,
## bez jména), protože terapie je soukromá věc. Jen autorita (offline / server). Všechna čísla jsou herní balanc,
## ne klinická data ani tvrzení o účinnosti léčby.

const Career := preload("res://scripts/sim/career.gd")

## v2 (6. 12. večer): omluva termínu předem (cancels, ai_cancel_appt); v1 se při načtení doplní.
const VERSION := 2
const DAY := 1440.0

const TRACKS := ["public", "private"]
const STAGES := ["", "waiting", "active", "ended"]
## „isolation“ (8. 12. 2026): osamělost a sociální deprivace (SocialDeprivation). Starší uložení ho nemají – nic se nemění.
const FOCI := ["general", "anxiety", "depression", "trauma", "betrayal", "addiction", "isolation"]
const END_REASONS := ["", "completed", "quit", "removed"]

## Domácí úkol podle fokusu (id = fokus; text pro HUD a repliky). Nic z toho není „technika na doma místo terapie“.
const HOMEWORK := {
	"general": "psát si, co se během týdne dělo a jak mi s tím bylo",
	"anxiety": "zapisovat si chvíle úzkosti a zkoušet u nich dýchat",
	"depression": "naplánovat si na každý den jednu malou věc a udělat ji",
	"trauma": "cvičit uzemnění a „bezpečné místo“",
	"betrayal": "napsat dopis, který se nikdy neodešle",
	"addiction": "zapisovat si chutě a co jim předcházelo",
	"isolation": "ozvat se jednomu člověku, se kterým už je to dlouho",
}
const FOCUS_LABEL := {
	"general": "jak se mi žije", "anxiety": "úzkost", "depression": "deprese", "trauma": "to, co se stalo",
	"betrayal": "zrada", "addiction": "závislost", "isolation": "samota a odtržení od lidí",
}
const TRACK_LABEL := {"public": "přes pojišťovnu", "private": "soukromě"}

# ------------------------------------------------------------------ logistika
const PUBLIC_WAIT := [14, 35]
## S doporučením z krizového centra (Clinic, 13. 12. 2026) je čekání přes pojišťovnu kratší.
const REFERRAL_WAIT := [3, 7]
const PRIVATE_WAIT := [2, 5]
const INTERVAL := {"public": 14, "private": 7}
const PUBLIC_COURSE := 12
const PRIVATE_FEE := 900
const NO_SHOW_FEE := 450
const MISS_REMOVE := 2
## Hodiny termínů (začátek sezení) – ordinace ve všední dny.
const SLOT_HOURS := [9, 11, 14, 16]
const OFFICE_OPEN := 8
const OFFICE_CLOSE := 18
## Okno odchodu na sezení vůči termínu (minuty): dřív nemá smysl, později už je pozdě.
const LEAVE_BEFORE := 45.0
const LATE_LIMIT := 20.0
## Omluva termínu: nejpozději CANCEL_NOTICE minut předem; přes pojišťovnu nejvýš PUBLIC_CANCELS× za kurz (soukromě
## kolikrát je potřeba – předem omluvený termín se neplatí). Omluva není absence: neubírá vztah ani nevyřazuje.
const CANCEL_NOTICE := 1440.0
const PUBLIC_CANCELS := 1
## Po odchodu / vyřazení AI hned znovu nevolá (dní); hráč může kdykoli.
const AI_REBOOK_COOLDOWN := 7

const THERAPISTS := ["Mgr. Horáková", "Mgr. Beneš", "PhDr. Kalinová", "Mgr. Dvořák", "Mgr. Šimková", "PhDr. Malý"]
## Zaměření terapeutů (Grok #654): sezení, jehož fokus odpovídá zaměření, je o SPECIALTY_BONUS užitečnější. Žádný
## terapeut není nejlepší pro všechny – rozhoduje, s čím člověk přichází, a osobní „sedí / nesedí“.
const SPECIALTY := ["anxiety", "trauma", "depression", "addiction", "betrayal", "general"]
const SPECIALTY_BONUS := 1.1

# ------------------------------------------------------------------ terapeutický vztah a přínos
const ALLIANCE_START := 0.15
const ALLIANCE_GAIN := 0.12
const RUPTURE_HIT := 0.08
const REPAIR_GAIN := 0.12
const CUT_SHORT_HIT := 0.03
const MISS_HIT := 0.04
const RUPTURE_P := 0.1
const RUPTURE_POOR_FIT := 0.15
const POOR_FIT := 0.5
const POOR_FIT_SESSIONS := 4
const POOR_ALLIANCE := 0.35
const HARD_P := 0.35
const HARD_MIN_ALLIANCE := 0.3
const PROGRESS_GAIN := 0.06
const COMPLETE_PROGRESS := 0.8
const COMPLETE_MIN_SESSIONS := 8

# ------------------------------------------------------------------ limity (snapshot)
const MAX_PEOPLE := 256
const MAX_NAME := 64
const T_ABS := 1.0e10
const COUNT_MAX := 100000
const MONEY_MAX := 100000000
const DAY_MIN := -1000000
const DAY_MAX := 100000000

## jméno postavy -> záznam (viz _new_rec).
var people := {}
var stats := {"booked": 0, "sessions": 0, "missed": 0, "ruptures": 0, "repairs": 0, "hard": 0, "completed": 0,
	"quit": 0, "removed": 0, "homework": 0, "fees": 0, "cancelled": 0}


static func day_of(now: float) -> int:
	return Career.day_of(now)


static func weekday_of_time(now: float) -> int:
	return Career.weekday_of(Career.day_of(now))


static func is_office(now: float) -> bool:
	if not is_finite(now):
		return false
	var h := int(Career.minute_of(now) / 60.0)
	return weekday_of_time(now) < 5 and h >= OFFICE_OPEN and h < OFFICE_CLOSE


static func therapist_name(i: int) -> String:
	return THERAPISTS[posmod(i, THERAPISTS.size())]


## Jak terapeut „sedí“ (0,35..1): deterministicky z dvojice člověk × terapeut × pořadí kurzu. Většinou slušně,
## občas ne – a to není chyba nikoho z nich.
static func fit_for(n: String, therapist: int, course: int) -> float:
	return 0.35 + 0.65 * sqrt(Career.det("%s#%d#%d" % [n, therapist, course]))


static func _new_rec() -> Dictionary:
	return {"stage": "", "track": "public", "therapist": 0, "fit": 1.0, "alliance": ALLIANCE_START, "sessions": 0,
		"missed": 0, "missed_row": 0, "next_appt": -1.0, "booked_t": 0.0, "focus": "general", "homework": "",
		"hw_done": false, "hw_count": 0, "progress": 0.0, "ruptures": 0, "rupture_open": false, "paid": 0,
		"end_reason": "", "ended_t": 0.0, "last_t": 0.0, "told": false, "courses": 0, "ai_day": DAY_MIN,
		"ai_appt": -1.0, "ai_go": false, "fit_hint": false, "in_session": false, "wait_note": false,
		"cancels": 0, "ai_cancel_appt": -1.0}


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


func in_course(n: String) -> bool:
	var r := rec(n)
	return not r.is_empty() and String(r["stage"]) in ["waiting", "active"]


## Nejbližší termín v ordinační den (po–pá) ne dřív než `after`; hodina ze SLOT_HOURS podle `slot`.
static func next_slot(after: float, slot: int) -> float:
	var hour: int = SLOT_HOURS[posmod(slot, SLOT_HOURS.size())]
	var d := day_of(after)
	for i in 21:
		var t := float(d + i - 1) * DAY + float(hour) * 60.0
		if Career.weekday_of(d + i) < 5 and t >= after:
			return t
	return float(d + 20) * DAY + float(hour) * 60.0


## Další termín po proběhlém / zmeškaném: o INTERVAL dní později ve stejnou hodinu, posunutý na všední den,
## a vždy až po `not_before` (po dlouhém výpadku se nevrší termíny v minulosti).
func _schedule_next(r: Dictionary, not_before: float) -> void:
	var interval := int(INTERVAL.get(String(r["track"]), 14))
	var prev := float(r["next_appt"])
	var hour_slot := SLOT_HOURS.find(int(Career.minute_of(prev) / 60.0)) if prev >= 0.0 else 0
	var t := next_slot(prev + float(interval) * DAY - Career.minute_of(prev), maxi(hour_slot, 0)) if prev >= 0.0 \
		else next_slot(not_before, 0)
	var guard := 0
	while t <= not_before and guard < 60:
		t = next_slot(t + float(interval) * DAY - Career.minute_of(t), maxi(hour_slot, 0))
		guard += 1
	r["next_appt"] = t


# ------------------------------------------------------------------ objednání

## rolls = [čekací lhůta, hodina termínu, terapeut] (0..1). Vrací {"ok", "reason", "appt", "therapist", "track"}.
## referral = doporučení z krizového centra (jen přes pojišťovnu): lhůta REFERRAL_WAIT místo PUBLIC_WAIT.
func book(n: String, track: String, now: float, rolls: Array, referral := false) -> Dictionary:
	if not TRACKS.has(track) or not is_finite(now) or not _valid_name(n):
		return {"ok": false, "reason": "unknown"}
	var r := rec(n, true)
	if r.is_empty():
		return {"ok": false, "reason": "unknown"}
	if String(r["stage"]) in ["waiting", "active"]:
		return {"ok": false, "reason": "already"}
	var rw := _roll(rolls, 0)
	var rs := _roll(rolls, 1)
	var rt := _roll(rolls, 2)
	var wr: Array = (REFERRAL_WAIT if referral else PUBLIC_WAIT) if track == "public" else PRIVATE_WAIT
	var wait_days := int(wr[0]) + int(floorf(rw * float(int(wr[1]) - int(wr[0]) + 1)))
	wait_days = clampi(wait_days, int(wr[0]), int(wr[1]))
	var therapist := int(floorf(rt * float(THERAPISTS.size()))) % THERAPISTS.size()
	# Po nesedícím / opuštěném terapeutovi nový kurz začne u jiného (člověk si nevybere toho samého).
	if int(r["courses"]) > 0 and therapist == int(r["therapist"]):
		therapist = (therapist + 1) % THERAPISTS.size()
	var start := float(day_of(now) - 1 + wait_days) * DAY
	var appt := next_slot(start, int(floorf(rs * float(SLOT_HOURS.size()))))
	var keep_told := bool(r["told"])
	var courses := int(r["courses"])
	var keep_day := int(r["ai_day"])
	var fresh := _new_rec()
	for k in fresh:
		r[k] = fresh[k]
	r["courses"] = courses
	r["told"] = keep_told
	r["ai_day"] = keep_day
	r["stage"] = "waiting"
	r["track"] = track
	r["therapist"] = therapist
	r["fit"] = fit_for(n, therapist, courses)
	r["next_appt"] = appt
	r["booked_t"] = now
	r["last_t"] = now
	stats["booked"] = int(stats["booked"]) + 1
	return {"ok": true, "reason": "", "appt": appt, "therapist": therapist_name(therapist), "track": track,
		"wait_days": wait_days, "referral": referral and track == "public"}


static func _roll(rolls: Array, i: int) -> float:
	if i >= rolls.size():
		return 0.5
	var v = rolls[i]
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return 0.5
	return clampf(float(v), 0.0, 0.999999) if is_finite(float(v)) else 0.5


## "none" (bez termínu) / "early" / "open" / "missed" (pozdě – absence).
func window(n: String, now: float) -> String:
	var r := rec(n)
	if r.is_empty() or not String(r["stage"]) in ["waiting", "active"] or float(r["next_appt"]) < 0.0 or not is_finite(now):
		return "none"
	var d := now - float(r["next_appt"])
	if d < -LEAVE_BEFORE:
		return "early"
	if d > LATE_LIMIT:
		return "missed"
	return "open"


## ctx: {"age": int, "content": bool (témata duševního zdraví povolena), "funds": int}.
func command_block(n: String, id: String, now: float, ctx: Dictionary) -> String:
	if not bool(ctx.get("content", true)):
		return "content"
	if int(ctx.get("age", 18)) < 18:
		return "minor"
	var r := rec(n)
	var stage := String(r.get("stage", ""))
	var funds := int(ctx.get("funds", 0))
	match id:
		"therapy_book_public", "therapy_book_private":
			if stage in ["waiting", "active"]:
				return "already"
			if not is_office(now):
				return "closed"
			if id == "therapy_book_private" and funds < PRIVATE_FEE:
				return "no_money"
		"therapy_session":
			if not stage in ["waiting", "active"]:
				return "no_course"
			if bool(r["in_session"]):
				return "already_there"
			match window(n, now):
				"early":
					return "not_yet"
				"missed", "none":
					return "no_appt"
			if String(r["track"]) == "private" and funds < PRIVATE_FEE:
				return "no_money"
		"therapy_homework":
			if stage != "active":
				return "no_course"
			if String(r["homework"]) == "":
				return "no_homework"
			if bool(r["hw_done"]):
				return "homework_done"
		"therapy_quit":
			if not stage in ["waiting", "active"]:
				return "no_course"
		"therapy_tell":
			if stage == "":
				return "no_course"
			if bool(r["told"]):
				return "already_told"
		"therapy_cancel":
			if not stage in ["waiting", "active"]:
				return "no_course"
			if bool(r["in_session"]):
				return "already_there"
			if not is_office(now):
				return "closed"
			if not is_finite(now) or float(r["next_appt"]) - now < CANCEL_NOTICE:
				return "too_late"
			if String(r["track"]) == "public" and int(r["cancels"]) >= PUBLIC_CANCELS:
				return "cancel_used"
		_:
			return "unknown"
	return ""


static func block_text(code: String) -> String:
	match code:
		"content":
			return "Témata duševního zdraví jsou v nastavení vypnutá."
		"minor":
			return "Tohle řeší dospělí."
		"already":
			return "Termín na terapii už mám. Nejdřív tu stávající ukončit."
		"closed":
			return "Ordinace teď telefon nebere. Volat se dá ve všední dny od 8 do 18."
		"no_money":
			return "Na soukromé sezení teď nemáme peníze. Přes pojišťovnu je to zdarma, jen se čeká."
		"no_course":
			return "Na žádnou terapii teď nechodím."
		"already_there":
			return "Na sezení už jsem."
		"not_yet":
			return "Na sezení je ještě brzo."
		"no_appt":
			return "Teď žádné sezení nemám."
		"no_homework":
			return "Z terapie zatím žádný úkol nemám."
		"homework_done":
			return "Úkol z terapie už mám hotový."
		"already_told":
			return "Doma už to vědí."
		"too_late":
			return "Na omluvu je pozdě – termín je za méně než 24 hodin."
		"cancel_used":
			return "Přes pojišťovnu se dá termín omluvit jen jednou za kurz."
	return "Tohle teď nejde."


# ------------------------------------------------------------------ sezení

## Začátek sezení (odchod z domu). Soukromě se platí hned (neutrálně „cash_out“). Vrací {"ok", "reason", "fee", "late"}.
func begin_session(n: String, now: float, wallet) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not String(r["stage"]) in ["waiting", "active"]:
		return {"ok": false, "reason": "no_course"}
	if bool(r["in_session"]):
		return {"ok": false, "reason": "already_there"}
	var w := window(n, now)
	if w == "early":
		return {"ok": false, "reason": "not_yet"}
	if w != "open":
		return {"ok": false, "reason": "no_appt"}
	var fee := 0
	if String(r["track"]) == "private":
		if wallet == null or int(wallet.funds) < PRIVATE_FEE:
			return {"ok": false, "reason": "no_money"}
		fee = -int(wallet.adjust_funds(-PRIVATE_FEE, now, "cash_out", ""))
		if fee != PRIVATE_FEE:
			# Peněženka nevzala celou částku (souběh) – vrátit, co vzala, a sezení nezačít.
			if fee > 0:
				wallet.adjust_funds(fee, now, "cash_in", "")
			return {"ok": false, "reason": "no_money"}
		r["paid"] = mini(int(r["paid"]) + fee, MONEY_MAX)
		stats["fees"] = int(stats["fees"]) + fee
	if String(r["stage"]) == "waiting":
		r["stage"] = "active"
	r["in_session"] = true
	r["last_t"] = now
	return {"ok": true, "reason": "", "fee": fee, "late": now > float(r["next_appt"]) + 5.0}


## Konec sezení. inp: {"frac" 0..1 (kolik ho proběhlo), "focus" (FOCI), "readiness" 0..1, "now"}.
## rolls = [roztržka, těžké sezení, přínos, hodina dalšího termínu]. Vrací událost pro TherapyHooks ({} = nic).
func resolve_session(n: String, inp: Dictionary, rolls: Array) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not bool(r["in_session"]):
		return {}
	var now := float(inp.get("now", 0.0))
	if not is_finite(now):
		now = float(r["last_t"])
	r["in_session"] = false
	r["last_t"] = now
	var frac := clampf(float(inp.get("frac", 1.0)), 0.0, 1.0) if is_finite(float(inp.get("frac", 1.0))) else 1.0
	var focus := String(inp.get("focus", "general"))
	if not FOCI.has(focus):
		focus = "general"
	var readiness := clampf(float(inp.get("readiness", 0.5)), 0.0, 1.0) if is_finite(float(inp.get("readiness", 0.5))) else 0.5
	var ev := {"attended": false, "cut_short": false, "eff": 0.0, "rupture": false, "repaired": false, "hard": false,
		"completed": false, "first": false, "homework": "", "focus": focus, "fit_hint": false, "track": String(r["track"]),
		"therapist": therapist_name(int(r["therapist"])), "sessions": int(r["sessions"]), "next_appt": -1.0}
	if frac < 0.5:
		# Odešel(a) z půlky: sezení se nepočítá, vztah trochu utrpí, příští termín platí.
		ev["cut_short"] = true
		r["alliance"] = clampf(float(r["alliance"]) - CUT_SHORT_HIT, 0.0, 1.0)
		_schedule_next(r, now)
		ev["next_appt"] = float(r["next_appt"])
		ev["alliance"] = float(r["alliance"])
		return ev
	ev["attended"] = true
	ev["first"] = int(r["sessions"]) == 0
	r["sessions"] = mini(int(r["sessions"]) + 1, COUNT_MAX)
	r["missed_row"] = 0
	r["focus"] = focus
	var fit := float(r["fit"])
	var al := float(r["alliance"])
	var repaired := false
	if bool(r["rupture_open"]):
		# Vrátil(a) se i po sezení, které skřípalo, a dá se o tom mluvit: oprava vztah posílí.
		r["rupture_open"] = false
		al += REPAIR_GAIN * fit
		repaired = true
		stats["repairs"] = int(stats["repairs"]) + 1
	var p_rupt := (RUPTURE_P + (RUPTURE_POOR_FIT if fit < POOR_FIT else 0.0)) * (1.0 if int(r["sessions"]) <= 6 else 0.5)
	var rupture := not repaired and _roll(rolls, 0) < p_rupt
	if rupture:
		al -= RUPTURE_HIT
		r["rupture_open"] = true
		r["ruptures"] = mini(int(r["ruptures"]) + 1, COUNT_MAX)
		stats["ruptures"] = int(stats["ruptures"]) + 1
	else:
		al += ALLIANCE_GAIN * fit * (1.0 - clampf(al, 0.0, 1.0))
	al = clampf(al, 0.0, 1.0)
	r["alliance"] = al
	var eff := (0.25 + 0.75 * al) * (0.6 + 0.4 * fit) * (0.85 + 0.3 * readiness)
	if bool(r["hw_done"]):
		eff *= 1.15
	if SPECIALTY[posmod(int(r["therapist"]), SPECIALTY.size())] == focus:
		eff *= SPECIALTY_BONUS
	if rupture:
		eff *= 0.5
	var hard := not rupture and (focus == "trauma" or focus == "betrayal") and al >= HARD_MIN_ALLIANCE and _roll(rolls, 1) < HARD_P
	if hard:
		eff *= 1.25
		stats["hard"] = int(stats["hard"]) + 1
	eff = clampf(eff, 0.0, 1.2)
	var pr := float(r["progress"])
	pr = clampf(pr + PROGRESS_GAIN * eff * (0.8 + 0.4 * _roll(rolls, 2)) * (1.0 - 0.5 * pr), 0.0, 1.0)
	r["progress"] = pr
	if bool(r["hw_done"]):
		r["hw_count"] = mini(int(r["hw_count"]) + 1, COUNT_MAX)
	r["homework"] = focus
	r["hw_done"] = false
	stats["sessions"] = int(stats["sessions"]) + 1
	var completed := false
	if String(r["track"]) == "public":
		completed = int(r["sessions"]) >= PUBLIC_COURSE
	else:
		completed = pr >= COMPLETE_PROGRESS and int(r["sessions"]) >= COMPLETE_MIN_SESSIONS
	if completed:
		_end(r, "completed", now)
		stats["completed"] = int(stats["completed"]) + 1
	else:
		_schedule_next(r, now)
	if not bool(r["fit_hint"]) and fit < POOR_FIT and int(r["sessions"]) >= POOR_FIT_SESSIONS and al < POOR_ALLIANCE:
		r["fit_hint"] = true
		ev["fit_hint"] = true
	ev["eff"] = eff
	ev["rupture"] = rupture
	ev["repaired"] = repaired
	ev["hard"] = hard
	ev["completed"] = completed
	ev["homework"] = String(r["homework"])
	ev["sessions"] = int(r["sessions"])
	ev["alliance"] = al
	ev["progress"] = pr
	ev["next_appt"] = float(r["next_appt"])
	return ev


func _end(r: Dictionary, reason: String, now: float) -> void:
	r["stage"] = "ended"
	r["end_reason"] = reason
	r["ended_t"] = now
	r["next_appt"] = -1.0
	r["homework"] = ""
	r["hw_done"] = false
	r["in_session"] = false
	r["rupture_open"] = false
	r["courses"] = mini(int(r["courses"]) + 1, COUNT_MAX)


## Zmeškaný termín (bez sezení do LATE_LIMIT). Soukromě storno (kolik rozpočet dovolí), přes pojišťovnu po
## MISS_REMOVE absencích za sebou vyřazení. Vrací {} nebo {"missed", "fee", "removed", "track", "first"}.
func check_missed(n: String, now: float, wallet) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or bool(r["in_session"]) or window(n, now) != "missed":
		return {}
	var ev := {"missed": true, "fee": 0, "removed": false, "track": String(r["track"]),
		"first": String(r["stage"]) == "waiting"}
	r["missed"] = mini(int(r["missed"]) + 1, COUNT_MAX)
	r["missed_row"] = mini(int(r["missed_row"]) + 1, COUNT_MAX)
	stats["missed"] = int(stats["missed"]) + 1
	if String(r["stage"]) == "active":
		r["alliance"] = clampf(float(r["alliance"]) - MISS_HIT, 0.0, 1.0)
	if String(r["track"]) == "private" and wallet != null:
		var take := mini(NO_SHOW_FEE, maxi(0, int(wallet.funds)))
		if take > 0:
			var got := -int(wallet.adjust_funds(-take, now, "cash_out", ""))
			ev["fee"] = maxi(got, 0)
			r["paid"] = mini(int(r["paid"]) + maxi(got, 0), MONEY_MAX)
			stats["fees"] = int(stats["fees"]) + maxi(got, 0)
	if String(r["track"]) == "public" and int(r["missed_row"]) >= MISS_REMOVE:
		_end(r, "removed", now)
		ev["removed"] = true
		stats["removed"] = int(stats["removed"]) + 1
	else:
		_schedule_next(r, now)
	r["last_t"] = now
	return ev


## Omluva termínu předem (telefonem v ordinační době): termín se přesune o INTERVAL, bez absence, bez storna a bez
## dopadu na vztah. Vrací {"ok", "appt", "left" (kolik omluv ještě zbývá přes pojišťovnu, -1 = soukromě bez limitu)}.
func cancel(n: String, now: float) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not String(r["stage"]) in ["waiting", "active"] or bool(r["in_session"]) or not is_finite(now):
		return {"ok": false}
	if float(r["next_appt"]) - now < CANCEL_NOTICE:
		return {"ok": false}
	if String(r["track"]) == "public" and int(r["cancels"]) >= PUBLIC_CANCELS:
		return {"ok": false}
	r["cancels"] = mini(int(r["cancels"]) + 1, COUNT_MAX)
	_schedule_next(r, float(r["next_appt"]))
	r["last_t"] = now
	stats["cancelled"] = int(stats.get("cancelled", 0)) + 1
	return {"ok": true, "appt": float(r["next_appt"]),
		"left": PUBLIC_CANCELS - int(r["cancels"]) if String(r["track"]) == "public" else -1}


func do_homework(n: String, now: float) -> bool:
	var r := rec(n)
	if r.is_empty() or String(r["stage"]) != "active" or String(r["homework"]) == "" or bool(r["hw_done"]):
		return false
	r["hw_done"] = true
	r["last_t"] = now
	stats["homework"] = int(stats["homework"]) + 1
	return true


## Odchod z terapie (vlastní rozhodnutí). early = po méně než 3 sezeních.
func quit(n: String, now: float) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not String(r["stage"]) in ["waiting", "active"] or bool(r["in_session"]):
		return {"ok": false}
	var sessions := int(r["sessions"])
	var hint := bool(r["fit_hint"])
	_end(r, "quit", now)
	stats["quit"] = int(stats["quit"]) + 1
	return {"ok": true, "early": sessions < 3, "sessions": sessions, "fit_hint": hint}


func tell(n: String) -> bool:
	var r := rec(n)
	if r.is_empty() or String(r["stage"]) == "" or bool(r["told"]):
		return false
	r["told"] = true
	return true


# ------------------------------------------------------------------ AI

## Rozhodnutí AI. Sezení: jednou za termín (jít / vynechat – deprese a strach ze stigmatu někdy vyhrají).
## Ostatní (úkol, objednání, odchod, říct doma) nejvýš jednou denně.
## inp: {"need" 0..1, "barrier" 0..1, "funds", "stigma_fear" 0..1, "honesty" 0..1} + hody: buď "roll"/"roll2"/"roll3"
## (testy), nebo "rng" (RandomNumberGenerator postavy) – hod se pak táhne JEN když se opravdu rozhoduje, takže
## postavy bez terapie a bez rozhodnutí nemění svůj proud náhody.
func ai_choice(n: String, inp: Dictionary, now: float) -> String:
	var r := rec(n)
	if not is_finite(now):
		return ""
	var stage := String(r.get("stage", ""))
	var barrier := clampf(float(inp.get("barrier", 0.0)), 0.0, 1.0)
	var fear := clampf(float(inp.get("stigma_fear", 0.0)), 0.0, 1.0)
	var funds := int(inp.get("funds", 0))
	# Omluva předem (24–48 h před termínem, v ordinační době, jednou za termín rozhodnout): kdo by jinak nejspíš
	# nepřišel, zavolá – místo neomluvené absence. Deprese a strach ze stigmatu k tomu tlačí, dobrý vztah brzdí.
	if stage in ["waiting", "active"] and not bool(r["in_session"]) and is_office(now):
		var dt := float(r["next_appt"]) - now
		if dt >= CANCEL_NOTICE and dt <= CANCEL_NOTICE + DAY and float(r["ai_cancel_appt"]) != float(r["next_appt"]) \
				and (String(r["track"]) == "private" or int(r["cancels"]) < PUBLIC_CANCELS):
			r["ai_cancel_appt"] = float(r["next_appt"])
			var p_cancel := clampf(0.4 * barrier + 0.1 * fear - 0.15 * float(r["alliance"]), 0.0, 0.35)
			if p_cancel > 0.0 and _ir(inp, "roll3") < p_cancel:
				return "therapy_cancel"
	if stage in ["waiting", "active"] and not bool(r["in_session"]) and window(n, now) == "open":
		if float(r["ai_appt"]) != float(r["next_appt"]):
			r["ai_appt"] = float(r["next_appt"])
			var p_skip := clampf(0.05 + 0.45 * barrier + 0.15 * fear - 0.25 * float(r["alliance"]), 0.02, 0.6)
			r["ai_go"] = _ir(inp, "roll") >= p_skip
		if bool(r["ai_go"]) and (String(r["track"]) != "private" or funds >= PRIVATE_FEE):
			return "therapy_session"
		return ""
	var day := day_of(now)
	var need := clampf(float(inp.get("need", 0.0)), 0.0, 1.0)
	if stage in ["", "ended"]:
		# Bez kurzu se rozhoduje jen v ordinační době a jen při skutečné potřebě; záznam (kvůli dennímu hodu)
		# vznikne teprve tehdy – bez potřeby nic neroste.
		if need < 0.45 or not is_office(now):
			return ""
		if stage == "ended" and String(r["end_reason"]) in ["quit", "removed"] \
				and now - float(r["ended_t"]) < float(AI_REBOOK_COOLDOWN) * DAY:
			return ""
		if r.is_empty():
			r = rec(n, true)
			if r.is_empty():
				return ""
	if int(r.get("ai_day", DAY_MIN)) == day:
		return ""
	r["ai_day"] = day
	if stage == "active":
		if String(r["homework"]) != "" and not bool(r["hw_done"]) and _ir(inp, "roll") < 0.35 * (1.0 - 0.6 * barrier):
			return "therapy_homework"
		if bool(r["fit_hint"]) and _ir(inp, "roll3") < 0.15:
			return "therapy_quit"
		if not bool(r["told"]) and int(r["sessions"]) >= 2 and float(inp.get("honesty", 0.5)) >= 0.5 and fear < 0.5 \
				and _ir(inp, "roll2") < 0.1:
			return "therapy_tell"
		return ""
	if stage == "waiting":
		return ""
	var p_book := clampf((need - 0.35) * 0.8 * (1.0 - 0.5 * barrier) * (1.0 - 0.5 * fear), 0.0, 0.5)
	if _ir(inp, "roll") >= p_book:
		return ""
	if funds >= 6 * PRIVATE_FEE and (need >= 0.7 or _ir(inp, "roll2") < 0.3):
		return "therapy_book_private"
	return "therapy_book_public"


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


static func alliance_text(a: float) -> String:
	if a < 0.3:
		return "zatím se oťukáváme"
	if a < 0.6:
		return "důvěra roste"
	return "můžu tam říct cokoli"


## Řádky do soukromého HUD (s rodovými značkami „(a)“ – SimAgent.gendered je převede).
func private_lines(n: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	var r := rec(n)
	if r.is_empty():
		return out
	var stage := String(r["stage"])
	var who := therapist_name(int(r["therapist"]))
	match stage:
		"waiting":
			out.append("Terapie (%s, %s): čekám na první sezení – %s" % [TRACK_LABEL[String(r["track"])], who,
				appt_text(float(r["next_appt"]), now)])
		"active":
			out.append("Terapie (%s, %s): %d. sezení za mnou, %s. Další: %s" % [TRACK_LABEL[String(r["track"])], who,
				int(r["sessions"]), alliance_text(float(r["alliance"])), appt_text(float(r["next_appt"]), now)])
			if bool(r["in_session"]):
				out.append("Právě jsem na sezení.")
			if String(r["homework"]) != "":
				out.append("Úkol z terapie: %s%s" % [HOMEWORK.get(String(r["homework"]), ""), " (hotovo)" if bool(r["hw_done"]) else ""])
			if bool(r["rupture_open"]):
				out.append("Minule to na terapii skřípalo. Stojí za to tam o tom mluvit.")
			if bool(r["fit_hint"]):
				out.append("Tenhle terapeut mi možná nesedí. Je v pořádku zkusit jiného.")
			if String(r["track"]) == "public":
				out.append("Hrazený kurz: %d z %d sezení." % [mini(int(r["sessions"]), PUBLIC_COURSE), PUBLIC_COURSE])
		"ended":
			if now - float(r["ended_t"]) < 14.0 * DAY:
				match String(r["end_reason"]):
					"completed":
						out.append("Terapii jsem dokončil(a). Když bude zle, můžu se objednat znovu.")
					"removed":
						out.append("Po absencích mě vyřadili z péče. Objednat se znovu jde.")
					"quit":
						out.append("S terapií jsem skončil(a). Kdykoli se můžu objednat znovu.")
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
		var def = ref[k]
		match typeof(def):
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
	if not STAGES.has(String(r["stage"])) or not TRACKS.has(String(r["track"])) or not FOCI.has(String(r["focus"])) \
			or not END_REASONS.has(String(r["end_reason"])):
		return false
	if String(r["homework"]) != "" and not FOCI.has(String(r["homework"])):
		return false
	if int(r["therapist"]) < 0 or int(r["therapist"]) >= THERAPISTS.size():
		return false
	for k in ["fit", "alliance", "progress"]:
		if float(r[k]) < 0.0 or float(r[k]) > 1.0:
			return false
	for k in ["sessions", "missed", "missed_row", "hw_count", "ruptures", "courses", "cancels"]:
		if int(r[k]) < 0 or int(r[k]) > COUNT_MAX:
			return false
	if int(r["paid"]) < 0 or int(r["paid"]) > MONEY_MAX:
		return false
	if int(r["ai_day"]) < DAY_MIN or int(r["ai_day"]) > DAY_MAX:
		return false
	for k in ["next_appt", "booked_t", "ended_t", "last_t", "ai_appt", "ai_cancel_appt"]:
		if absf(float(r[k])) > T_ABS:
			return false
	# Konzistence: termín má jen probíhající kurz; na sezení může být jen aktivní kurz.
	var stage := String(r["stage"])
	if stage in ["waiting", "active"] and float(r["next_appt"]) < 0.0:
		return false
	if not stage in ["waiting", "active"] and float(r["next_appt"]) >= 0.0:
		return false
	if bool(r["in_session"]) and stage != "active":
		return false
	if stage != "ended" and String(r["end_reason"]) != "":
		return false
	return true


## Migrace v1 → v2: záznamy dostanou cancels = 0 a ai_cancel_appt = -1 (jen doplnění, nic se nemění). Vrací kopii
## nebo původní hodnotu (neplatnou pak odmítne validate_snapshot).
static func migrate(d):
	if typeof(d) != TYPE_DICTIONARY or not _intlike(d.get("version", -1)) or int(d.get("version", -1)) != 1:
		return d
	var out: Dictionary = (d as Dictionary).duplicate(true)
	out["version"] = VERSION
	var pp = out.get("people")
	if typeof(pp) == TYPE_DICTIONARY:
		for n in pp:
			if typeof(pp[n]) == TYPE_DICTIONARY and not (pp[n] as Dictionary).has("cancels") \
					and not (pp[n] as Dictionary).has("ai_cancel_appt"):
				pp[n]["cancels"] = 0
				pp[n]["ai_cancel_appt"] = -1.0
	return out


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
	d = migrate(d)
	if not validate_snapshot(d):
		push_warning("Therapy: neplatný snapshot – terapie začíná načisto.")
		return false
	for n in d["people"]:
		var r: Dictionary = (d["people"][n] as Dictionary).duplicate(true)
		for k in ["therapist", "sessions", "missed", "missed_row", "hw_count", "ruptures", "courses", "paid", "ai_day", "cancels"]:
			r[k] = int(r[k])
		for k in ["fit", "alliance", "progress", "next_appt", "booked_t", "ended_t", "last_t", "ai_appt", "ai_cancel_appt"]:
			r[k] = float(r[k])
		people[String(n)] = r
	for k in d["stats"]:
		if stats.has(k):
			stats[k] = int(d["stats"][k])
	return true
