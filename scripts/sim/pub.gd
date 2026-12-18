extends RefCounted
## Pub – hospoda „U Viaduktu“ jako místo ve městě ((b) svět, 16. 12. 2026).
##
## Proč: pití bylo dosud jen „pivo z lednice na nervy“. Skutečná hospoda je místo, kam se chodí za lidmi –
## a kde se pije víc, než člověk plánoval, protože u stolu sedí štamgasti, hospodský nalévá bez ptaní a
## „ještě jedno“ je nejlevnější věta večera. Zároveň je to obyčejná součást života: jít na kofolu za kámoši
## není vada. Hra nic z toho neoslavuje ani netrestá – počítá důsledky.
##
##   * MÍSTO: „Hospoda U Viaduktu“ ve čtvrti Podviaduktí. Otevřeno 10–24, v pátek a sobotu do 2:00.
##     Nalévá se jen dospělým (18+).
##   * NÁVŠTĚVA (mimo parcelu, jako kšeft): „drink“ (pije), „sober“ (nealko), „round“ (platí rundu všem
##     přítomným + pár štamgastům) a „pay“ (jde jen vyrovnat útratu). Nejvýš DAY_VISITS návštěv za den.
##   * KOLIK PIV rozhoduje simulace při příchodu (drinks_plan): chuť a závislost (Substances), „omezuju to“
##     (strop CUT_DOWN_MAX), štamgastský tlak, známí u stolu, peníze. Témata závislostí vypnutá → strop
##     CONTENT_OFF_MAX a žádné opilé scény. Hráčovu volbu „nealko“ hra nikdy nepřepíše.
##   * PENÍZE: pivo z rozpočtu parcely; co nestačí, jde „na sekyru“ (útrata). Na sekyru nalévá hospodský jen
##     tomu, koho zná (TAB_MIN_VISITS návštěv), do stropu TAB_LIMIT. Útrata nesplacená TAB_DUE_DAYS dní =
##     zákaz vstupu (do splacení, nejvýš BAN_TAB_DAYS a pak znovu), runda se na sekyru nedá.
##   * ŠTAMGAST: REGULAR_VISITS návštěv za REGULAR_WINDOW dní – pocit, že někam patří, ale i pivo navíc.
##   * HÁDKA U STOLU: dva opilí (FIGHT_DRINKS piv) se špatným vztahem; kdo měl THROWOUT_DRINKS a víc, letí
##     ven a má zákaz BAN_FIGHT_DAYS dní.
##
## Modul je ČISTÁ DATA (nezná uzly); náhodu dostává zvenku (roll). Jen autorita (offline / server).
## Částky v Kč (celá čísla). Čísla jsou herní balanc, ne reálná data o pití.

## v2 (17. 12. 2026): + drink_gossip_day (strop drbu o pití, Grok #722/4); v1 se při načtení migruje.
const VERSION := 2
const DAY := 1440.0

const VENUE_NAME := "Hospoda U Viaduktu"
const DISTRICT := "Podviaduktí"
const OPEN_HOUR := 10
## Pátek (4) a sobota (5) se zavírá až ve 2:00 následujícího dne.
const LATE_DAYS := [4, 5]
const LATE_CLOSE_HOUR := 2
## Kolik minut před zavíračkou už se nikdo nový nepustí.
const LAST_CALL_MIN := 30.0

const BEER_PRICE := 52
const SOFT_PRICE := 45
## Runda: kromě přítomných postav i pár anonymních štamgastů u stolu.
const ROUND_CROWD := 4

const TAB_MIN_VISITS := 5
const TAB_LIMIT := 600
const TAB_DUE_DAYS := 14
const BAN_TAB_DAYS := 14
const BAN_FIGHT_DAYS := 3

const REGULAR_VISITS := 8
const REGULAR_WINDOW := 30
const DAY_VISITS := 2

const MAX_DRINKS := 6
const CUT_DOWN_MAX := 2
const CONTENT_OFF_MAX := 2
const FIGHT_DRINKS := 3
const THROWOUT_DRINKS := 5
const FIGHT_REL := -10.0
## Typická délka návštěvy s pitím (akce pub_visit / pub_round) – pro odhad, kolik toho kdo zatím vypil.
const VISIT_MINUTES := 150.0

## Drb „drinking“ z hospody (Grok #722/4): nejvýš jeden za DRINK_GOSSIP_GAP dní na osobu, od DRINK_GOSSIP_MIN piv;
## kdo omezuje, toho drbou až od THROWOUT_DRINKS (jedno pivo navíc není zpráva).
const DRINK_GOSSIP_GAP := 3
const DRINK_GOSSIP_MIN := 4
## Série nealko návštěv (Grok #722/3): stres z chuti i posměch štamgastů × (1 − SOBER_EASE_STEP · série), nejméně
## SOBER_EASE_MIN. Úleva jen zlevňuje zdravou volbu – nic nepřidává, takže se nedá „farmit“.
const SOBER_EASE_STEP := 0.1
const SOBER_EASE_MIN := 0.5
## Veřejný řádek o zákazu (Grok #722/1): kdo má zákaz, ví celá hospoda – výši útraty ani důvod ne.
const PUBLIC_BAN_TEXT := "%s má zákaz v hospodě U Viaduktu."

## AI: hospoda jen večer (od–do hodin) a nejvýš jedno rozhodnutí denně.
const AI_WINDOW := [17, 23]

## Akce -> režim návštěvy.
const ACTION_MODE := {"pub_visit": "drink", "pub_visit_sober": "sober", "pub_round": "round", "pub_pay_tab": "pay"}
const MODES := ["drink", "sober", "round", "pay"]

# ------------------------------------------------------------------ limity (snapshot)
const MAX_PEOPLE := 256
const MAX_NAME := 64
const MAX_DAYS_KEPT := 32
const T_ABS := 1.0e10
const COUNT_MAX := 100000
const MONEY_MAX := 10000000

## jméno -> {"mode", "since"} (kdo je zrovna v hospodě)
var presence := {}
## jméno -> záznam (viz _new_rec)
var recs := {}
## Kdo právě odchází kvůli zavíračce (přechodné, neukládá se – platí jen mezi tick a finished téhož snímku).
var closing_out := {}
var stats := {"visits": 0, "drinks": 0, "sober": 0, "rounds": 0, "tabbed": 0, "tab_paid": 0, "bans": 0,
	"fights": 0, "throwouts": 0, "relapses": 0}


static func _valid_name(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


static func is_mode(m) -> bool:
	return typeof(m) == TYPE_STRING and MODES.has(String(m))


static func mode_of(action_id: String) -> String:
	return String(ACTION_MODE.get(action_id, ""))


static func day_of(now: float) -> int:
	return int(floorf(now / DAY))


## 0 = pondělí (GameClock začíná pondělím, den 0 = minuty 0..1439).
static func weekday(now: float) -> int:
	return posmod(day_of(now), 7)


static func hour_of(now: float) -> int:
	return int(fposmod(now, DAY) / 60.0)


## Otevřeno? 10–24 každý den; po pátku a sobotě ještě 0–2.
static func is_open(now: float) -> bool:
	if not is_finite(now):
		return false
	var h := hour_of(now)
	if h >= OPEN_HOUR:
		return true
	return h < LATE_CLOSE_HOUR and LATE_DAYS.has(posmod(day_of(now) - 1, 7))


## Minuty do zavíračky (0 = zavřeno).
static func minutes_to_close(now: float) -> float:
	if not is_open(now):
		return 0.0
	var m := fposmod(now, DAY)
	var close := DAY
	if LATE_DAYS.has(weekday(now)) and hour_of(now) >= OPEN_HOUR:
		close = DAY + LATE_CLOSE_HOUR * 60.0
	elif hour_of(now) < OPEN_HOUR:
		close = LATE_CLOSE_HOUR * 60.0
	return maxf(close - m, 0.0)


static func _new_rec() -> Dictionary:
	return {"visits": 0, "visit_days": [], "tab": 0, "tab_since": -T_ABS, "ban_until": -T_ABS, "ban_reason": "",
		"day": -1000000, "day_visits": 0, "in_visit": false, "mode": "", "planned": 0, "ai_day": -1000000,
		"sober_streak": 0, "throwouts": 0, "drink_gossip_day": -1000000}


func rec(n: String, create := false) -> Dictionary:
	if recs.has(n):
		return recs[n]
	if not create or not _valid_name(n) or recs.size() >= MAX_PEOPLE:
		return {}
	var r := _new_rec()
	recs[n] = r
	return r


func visits_of(n: String) -> int:
	var r := rec(n)
	return 0 if r.is_empty() else int(r["visits"])


func tab_of(n: String) -> int:
	var r := rec(n)
	return 0 if r.is_empty() else int(r["tab"])


## Štamgast: REGULAR_VISITS různých dní s návštěvou za posledních REGULAR_WINDOW dní.
func regular(n: String, now: float) -> bool:
	var r := rec(n)
	if r.is_empty() or not is_finite(now):
		return false
	var today := day_of(now)
	var c := 0
	for d in r["visit_days"]:
		if today - int(d) < REGULAR_WINDOW and int(d) <= today:
			c += 1
	return c >= REGULAR_VISITS


func banned(n: String, now: float) -> bool:
	var r := rec(n)
	return not r.is_empty() and is_finite(now) and float(r["ban_until"]) > now


## Kolik ještě hospodský „zapíše“ (0 = na sekyru nenalévá).
func tab_room(n: String) -> int:
	var r := rec(n)
	if r.is_empty() or int(r["visits"]) < TAB_MIN_VISITS:
		return 0
	return maxi(TAB_LIMIT - int(r["tab"]), 0)


## Cena rundy: přítomní (kromě platícího) + anonymní štamgasti, pivo pro každého.
static func round_cost(others_present: int) -> int:
	return (maxi(others_present, 0) + ROUND_CROWD) * BEER_PRICE


## ctx: {"age", "away", "funds", "others" (počet ostatních v hospodě)}. "" = jde.
func block(n: String, mode: String, now: float, ctx: Dictionary) -> String:
	if int(ctx.get("age", 18)) < 18:
		return "minor"
	if not _valid_name(n) or not is_mode(mode) or not is_finite(now):
		return "unknown"
	if bool(ctx.get("away", false)):
		return "busy"
	var r := rec(n)
	if not r.is_empty() and bool(r["in_visit"]):
		return "already_there"
	if not is_open(now):
		return "closed"
	if minutes_to_close(now) < LAST_CALL_MIN:
		return "last_call"
	var funds := maxi(int(ctx.get("funds", 0)), 0)
	# Splatit útratu se dá i se zákazem (hospodský peníze vezme rád – zákaz kvůli útratě tím končí).
	if mode == "pay":
		if r.is_empty() or int(r["tab"]) <= 0:
			return "no_tab"
		if funds <= 0:
			return "no_money_pay"
		return ""
	if banned(n, now):
		return "banned"
	if not r.is_empty() and int(r["day"]) == day_of(now) and int(r["day_visits"]) >= DAY_VISITS:
		return "enough_today"
	var room := tab_room(n)
	match mode:
		"drink":
			if funds < BEER_PRICE and room < BEER_PRICE:
				return "no_money"
		"sober":
			if funds < SOFT_PRICE and room < SOFT_PRICE:
				return "no_money"
		"round":
			if funds < round_cost(int(ctx.get("others", 0))) + BEER_PRICE:
				return "no_money_round"
	return ""


static func block_text(code: String) -> String:
	match code:
		"minor":
			return "Nezletilým se nenalévá."
		"busy":
			return "Teď nejsem doma."
		"already_there":
			return "V hospodě už jsem."
		"closed":
			return "Hospoda U Viaduktu je zavřená. Otevírá v deset."
		"last_call":
			return "Za chvíli zavírají. Tam už nemá cenu chodit."
		"banned":
			return "Do hospody U Viaduktu mám zákaz. Hospodský mě tam teď nechce vidět."
		"no_money":
			return "Nemám ani na jedno. A na sekyru mi tam nenalejou."
		"no_money_round":
			return "Na rundu pro všechny nemám. Na sekyru se runda neplatí."
		"no_tab":
			return "V hospodě nic nedlužím."
		"no_money_pay":
			return "Nemám z čeho splatit útratu."
		"enough_today":
			return "Dneska už jsem v hospodě byl(a) dost."
	return "Tohle teď nejde."


## Kolik piv za návštěvu (rozhoduje se při příchodu). inp: {"mode", "craving" 0..1, "dependence" 0..1,
## "cutting" bool, "k" 0..1 (síla témat závislostí; 0 = vypnuto), "regular" bool, "friends" int,
## "funds" int, "tab_room" int, "roll" 0..1}.
static func drinks_plan(inp: Dictionary) -> int:
	var mode := String(inp.get("mode", ""))
	if mode != "drink" and mode != "round":
		return 0
	var k := _f(inp, "k")
	var pull := maxf(_f(inp, "craving"), _f(inp, "dependence"))
	var n := 1 + int(floorf(_roll(inp) * 2.0))
	n += int(roundf(3.0 * pull * k))
	if bool(inp.get("regular", false)):
		n += 1
	if int(inp.get("friends", 0)) > 0:
		n += 1
	n = mini(n, MAX_DRINKS)
	if bool(inp.get("cutting", false)):
		n = mini(n, CUT_DOWN_MAX)
	if k <= 0.0:
		n = mini(n, CONTENT_OFF_MAX)
	var money := maxi(int(inp.get("funds", 0)), 0) + maxi(int(inp.get("tab_room", 0)), 0)
	if mode == "round":
		money -= maxi(int(inp.get("round_cost", 0)), 0)
	return clampi(mini(n, int(floorf(float(maxi(money, 0)) / float(BEER_PRICE)))), 0, MAX_DRINKS)


## Příchod. Vrací {"ok", "reason", "first", "others": [{"name", "mode"}]} – ostatní v hospodě (seřazení podle jména).
func begin(n: String, mode: String, planned: int, now: float, ctx: Dictionary) -> Dictionary:
	var b := block(n, mode, now, ctx)
	if b != "":
		return {"ok": false, "reason": b}
	var r := rec(n, true)
	if r.is_empty():
		return {"ok": false, "reason": "unknown"}
	var day := day_of(now)
	if int(r["day"]) != day:
		r["day"] = day
		r["day_visits"] = 0
	if mode != "pay":
		r["day_visits"] = mini(int(r["day_visits"]) + 1, COUNT_MAX)
	r["in_visit"] = true
	r["mode"] = mode
	r["planned"] = clampi(planned, 0, MAX_DRINKS)
	var others: Array = []
	var names: Array = presence.keys()
	names.sort()
	for m in names:
		if String(m) != n:
			others.append({"name": String(m), "mode": String(presence[m]["mode"])})
	if presence.has(n) or presence.size() < MAX_PEOPLE:
		presence[n] = {"mode": mode, "since": now}
	return {"ok": true, "reason": "", "first": int(r["visits"]) == 0, "others": others}


func present(n: String) -> bool:
	return presence.has(n)


## Kolik toho má `n` v hospodě zatím VYPITO (podíl uplynulé doby návštěvy × plán; audit Gemini 16. 12. #2):
## hádku a vyhození smí ovlivnit jen to, co už postava vypila, ne co teprve plánuje.
func drunk_so_far(n: String, now: float) -> int:
	var r := rec(n)
	if r.is_empty() or not bool(r["in_visit"]) or not presence.has(n) or not is_finite(now):
		return 0
	var since := float(presence[n]["since"])
	var frac := clampf((now - since) / VISIT_MINUTES, 0.0, 1.0) if now >= since else 0.0
	return int(floorf(float(r["planned"]) * frac))


func planned_of(n: String) -> int:
	var r := rec(n)
	return 0 if r.is_empty() or not bool(r["in_visit"]) else int(r["planned"])


func mode_now(n: String) -> String:
	var r := rec(n)
	return "" if r.is_empty() or not bool(r["in_visit"]) else String(r["mode"])


func leave(n: String) -> void:
	presence.erase(n)


## Konec návštěvy. inp: {"frac" 0..1, "now"}. Vrací {"mode", "drinks", "counted"} nebo {} (nebyla návštěva).
## Návštěva pod 30 % doby se nepočítá do štamgastství.
func resolve(n: String, inp: Dictionary) -> Dictionary:
	var r := rec(n)
	if r.is_empty() or not bool(r["in_visit"]):
		return {}
	presence.erase(n)
	r["in_visit"] = false
	var now := float(inp.get("now", 0.0))
	if not is_finite(now):
		now = 0.0
	var frac := float(inp.get("frac", 1.0))
	frac = clampf(frac, 0.0, 1.0) if is_finite(frac) else 1.0
	var mode := String(r["mode"])
	var drinks := int(roundf(float(r["planned"]) * frac))
	r["planned"] = 0
	# Pivo v hospodě sérii nealka končí (jinak by HUD dál tvrdil „chodím na nealko a zvládám to“).
	if drinks > 0 and (mode == "drink" or mode == "round"):
		r["sober_streak"] = 0
	var counted := frac >= 0.3 and mode != "pay"
	if counted:
		r["visits"] = mini(int(r["visits"]) + 1, COUNT_MAX)
		var day := day_of(now)
		var days: Array = r["visit_days"]
		if days.is_empty() or int(days[days.size() - 1]) != day:
			days.append(day)
		while days.size() > MAX_DAYS_KEPT:
			days.pop_front()
		stats["visits"] = mini(int(stats["visits"]) + 1, COUNT_MAX)
		if mode == "sober":
			stats["sober"] = mini(int(stats["sober"]) + 1, COUNT_MAX)
		if mode == "round":
			stats["rounds"] = mini(int(stats["rounds"]) + 1, COUNT_MAX)
	stats["drinks"] = mini(int(stats["drinks"]) + drinks, COUNT_MAX)
	return {"mode": mode, "drinks": drinks, "counted": counted}


## Zaplatit účet: kolik z `cost` šlo z rozpočtu (`funds`) a kolik se zapsalo na sekyru.
## Útrata se zapíše i tomu, komu by hospodský „nenalil“ – co se vypilo, se dluží.
func settle(n: String, cost: int, funds: int, now: float) -> Dictionary:
	var r := rec(n, true)
	cost = clampi(cost, 0, MONEY_MAX)
	if r.is_empty() or cost <= 0:
		return {"paid": 0, "tabbed": 0}
	var paid := mini(cost, maxi(funds, 0))
	var rest := cost - paid
	if rest > 0:
		if int(r["tab"]) <= 0:
			r["tab_since"] = now if is_finite(now) else 0.0
		r["tab"] = mini(int(r["tab"]) + rest, MONEY_MAX)
		stats["tabbed"] = mini(int(stats["tabbed"]) + rest, MONEY_MAX)
	return {"paid": paid, "tabbed": rest}


## Splátka útraty. Vrací zaplacenou částku. Splacená útrata ruší zákaz „kvůli útratě“ (hospodský je rád).
func pay_tab(n: String, funds: int) -> int:
	var r := rec(n)
	if r.is_empty() or int(r["tab"]) <= 0 or funds <= 0:
		return 0
	var paid := mini(int(r["tab"]), funds)
	r["tab"] = int(r["tab"]) - paid
	stats["tab_paid"] = mini(int(stats["tab_paid"]) + paid, MONEY_MAX)
	if int(r["tab"]) <= 0:
		r["tab"] = 0
		r["tab_since"] = -T_ABS
		if String(r["ban_reason"]) == "tab":
			r["ban_until"] = -T_ABS
			r["ban_reason"] = ""
	return paid


func ban(n: String, reason: String, now: float, days: int) -> void:
	var r := rec(n, true)
	if r.is_empty() or not is_finite(now):
		return
	var until := now + float(maxi(days, 1)) * DAY
	if until > float(r["ban_until"]):
		r["ban_until"] = until
		r["ban_reason"] = reason
	if reason == "fight":
		r["throwouts"] = mini(int(r["throwouts"]) + 1, COUNT_MAX)
		stats["throwouts"] = mini(int(stats["throwouts"]) + 1, COUNT_MAX)
	stats["bans"] = mini(int(stats["bans"]) + 1, COUNT_MAX)


## Denní krok: nesplacená útrata po splatnosti → zákaz. Vrací jména nově zakázaných (seřazená).
func day_tick(now: float) -> Array:
	var out: Array = []
	if not is_finite(now):
		return out
	var names: Array = recs.keys()
	names.sort()
	for n in names:
		var r: Dictionary = recs[n]
		if int(r["tab"]) > 0 and now - float(r["tab_since"]) >= float(TAB_DUE_DAYS) * DAY and not banned(String(n), now):
			ban(String(n), "tab", now, BAN_TAB_DAYS)
			out.append(String(n))
	return out


## Šance na hádku u stolu mezi dvěma, kteří se potkali. Obě strany musí mít FIGHT_DRINKS piv a vztah pod FIGHT_REL.
static func fight_p(drinks_a: int, drinks_b: int, rel: float, k: float) -> float:
	if drinks_a < FIGHT_DRINKS or drinks_b < FIGHT_DRINKS or not is_finite(rel) or rel > FIGHT_REL or not is_finite(k) or k <= 0.0:
		return 0.0
	var hate := clampf((-rel - absf(FIGHT_REL)) / 60.0, 0.0, 1.0)
	var drunk := clampf(float(mini(drinks_a, drinks_b) - FIGHT_DRINKS + 1) / 3.0, 0.0, 1.0)
	return clampf((0.15 + 0.45 * hate) * (0.6 + 0.4 * drunk) * clampf(k, 0.0, 1.0), 0.0, 0.7)


## Nealko a chuť: šance, že AI (jen AI, které si samo vybralo nealko) neodolá. inp: {"craving", "dependence",
## "mastery", "k", "regulars" bool, "roll"}.
static func relapse_p(inp: Dictionary) -> float:
	var k := _f(inp, "k")
	var pull := maxf(_f(inp, "craving"), _f(inp, "dependence"))
	if k <= 0.0 or pull < 0.2:
		return 0.0
	var p := 0.5 * pull * k * (1.0 - 0.6 * _f(inp, "mastery"))
	if bool(inp.get("regulars", false)):
		p *= 1.25
	return clampf(p, 0.0, 0.6)


func note_relapse(n: String) -> void:
	var r := rec(n)
	if not r.is_empty():
		r["sober_streak"] = 0
	stats["relapses"] = mini(int(stats["relapses"]) + 1, COUNT_MAX)


func note_sober(n: String) -> int:
	var r := rec(n)
	if r.is_empty():
		return 0
	r["sober_streak"] = mini(int(r["sober_streak"]) + 1, COUNT_MAX)
	return int(r["sober_streak"])


func sober_streak_of(n: String) -> int:
	var r := rec(n)
	return 0 if r.is_empty() else int(r["sober_streak"])


## Úleva ze série nealka (1 = žádná, SOBER_EASE_MIN = nejvíc).
static func sober_ease(streak: int) -> float:
	return clampf(1.0 - SOBER_EASE_STEP * float(maxi(streak, 0)), SOBER_EASE_MIN, 1.0)


## Smí z této návštěvy vzniknout drb o pití? (strop frekvence, u omezujících vyšší práh)
func drink_gossip_ok(n: String, drinks: int, cutting: bool, now: float) -> bool:
	var r := rec(n)
	if r.is_empty() or not is_finite(now):
		return false
	if drinks < (THROWOUT_DRINKS if cutting else DRINK_GOSSIP_MIN):
		return false
	return day_of(now) - int(r["drink_gossip_day"]) >= DRINK_GOSSIP_GAP


func note_drink_gossip(n: String, now: float) -> void:
	var r := rec(n)
	if not r.is_empty() and is_finite(now):
		r["drink_gossip_day"] = day_of(now)


## Veřejně známý zákaz (bez částky a důvodu).
func public_ban_line(n: String, display: String, now: float) -> String:
	return PUBLIC_BAN_TEXT % display if banned(n, now) else ""


## Zavíračka: kdo je uvnitř, musí ven. Vrací přítomné (seřazené); hooks je pošlou domů a finished pozná důvod.
func closing_names(now: float) -> Array:
	var out: Array = []
	if presence.is_empty() or not is_finite(now) or minutes_to_close(now) > 0.0:
		return out
	out = presence.keys()
	out.sort()
	return out


func note_fight() -> void:
	stats["fights"] = mini(int(stats["fights"]) + 1, COUNT_MAX)


## AI: jít do hospody? inp: {"hour", "lonely" 0..1, "stress" 0..1, "habit" 0..1, "craving" 0..1, "cutting" bool,
## "shift_today" bool, "rich" bool (rozpočet unese rundu), "generous" 0..1, "liked_regular" bool, "roll", "roll2"}. Vrací režim nebo "".
## Rozhoduje nejvýš jednou denně (hod se táhne jen v okně).
func ai_pub(n: String, inp: Dictionary, now: float, ctx: Dictionary) -> String:
	if not is_finite(now) or not _valid_name(n):
		return ""
	var h := int(inp.get("hour", hour_of(now)))
	if h < int(AI_WINDOW[0]) or h >= int(AI_WINDOW[1]) or bool(inp.get("shift_today", false)):
		return ""
	var r := rec(n)
	if not r.is_empty() and int(r["ai_day"]) == day_of(now):
		return ""
	var mode := "sober" if bool(inp.get("cutting", false)) else "drink"
	if block(n, mode, now, ctx) != "":
		return ""
	r = rec(n, true)
	if r.is_empty():
		return ""
	r["ai_day"] = day_of(now)
	var p := 0.03 + 0.22 * _f(inp, "lonely") + 0.12 * _f(inp, "stress") + 0.25 * maxf(_f(inp, "habit"), _f(inp, "craving"))
	if regular(n, now):
		p += 0.1
	# Štamgast z jiné domácnosti, kterého má postava ráda, tam zrovna sedí („jdu za Jarkou“).
	if bool(inp.get("liked_regular", false)):
		p += 0.08
	# Hod se táhne až teď (jednou denně), ne při každém přemýšlení postavy.
	if _roll(inp) >= clampf(p, 0.0, 0.6):
		return ""
	if mode == "drink" and bool(inp.get("rich", false)) and _roll(inp, "roll2", 1.0) < 0.08 * _f(inp, "generous") \
			and block(n, "round", now, ctx) == "":
		return "round"
	return mode


static func _f(inp: Dictionary, k: String) -> float:
	var v = inp.get(k, 0.0)
	if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
		return clampf(float(v), 0.0, 1.0)
	return 0.0


## Hod: pevná hodnota z `key` (testy) nebo z inp["rng"] (RandomNumberGenerator – táhne se až při použití).
static func _roll(inp: Dictionary, key := "roll", dflt := 0.5) -> float:
	if inp.has(key):
		var v = inp[key]
		if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
			return clampf(float(v), 0.0, 0.999999)
		return dflt
	var g = inp.get("rng")
	if g is RandomNumberGenerator:
		return (g as RandomNumberGenerator).randf()
	return dflt


static func kr(amount: int) -> String:
	return "%d Kč" % amount


static func _days_word(d: int) -> String:
	if d == 1:
		return "den"
	if d >= 2 and d <= 4:
		return "dny"
	return "dní"


# ------------------------------------------------------------------ HUD (soukromé, s rodovými značkami)

func private_lines(n: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	if presence.has(n):
		out.append("Jsem v hospodě U Viaduktu.")
	var r := rec(n)
	if r.is_empty() or not is_finite(now):
		return out
	if int(r["tab"]) > 0:
		var left := int(ceilf((float(r["tab_since"]) + float(TAB_DUE_DAYS) * DAY - now) / DAY))
		if left > 0:
			out.append("V hospodě mám na sekyru %s. Hospodský čeká ještě %d %s." % [kr(int(r["tab"])), left, _days_word(left)])
		else:
			out.append("V hospodě mám na sekyru %s – a hospodskému došla trpělivost." % kr(int(r["tab"])))
	if banned(n, now):
		var d := int(ceilf((float(r["ban_until"]) - now) / DAY))
		var why := "kvůli útratě (dokud nesplatím)" if String(r["ban_reason"]) == "tab" else "po té scéně u stolu"
		out.append("Do hospody U Viaduktu mám zákaz %s – ještě %d %s. Ví to celá hospoda." % [why, d, _days_word(d)])
	elif regular(n, now):
		out.append("V hospodě U Viaduktu jsem štamgast – hospodský mi nalévá, ani nemusím říkat.")
	if int(r["sober_streak"]) >= 2:
		out.append("Do hospody chodím na nealko a zvládám to.")
	return out


## Zapomenout člověka úplně (odchod ze hry / smazání postavy).
func forget(n: String) -> void:
	presence.erase(n)
	recs.erase(n)


# ------------------------------------------------------------------ snapshot

func to_dict() -> Dictionary:
	var pr := {}
	for n in presence:
		pr[n] = (presence[n] as Dictionary).duplicate()
	var rr := {}
	for n in recs:
		rr[n] = (recs[n] as Dictionary).duplicate(true)
	return {"version": VERSION, "presence": pr, "recs": rr, "stats": stats.duplicate()}


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func _intlike(v) -> bool:
	return _num(v) and float(v) == floorf(float(v))


static func _valid_time(v) -> bool:
	return _num(v) and absf(float(v)) <= T_ABS


static func _int_in(v, lo: int, hi: int) -> bool:
	return _intlike(v) and float(v) >= float(lo) and float(v) <= float(hi)


static func _valid_rec(r) -> String:
	if typeof(r) != TYPE_DICTIONARY:
		return "rec_type"
	var ref := _new_rec()
	if (r as Dictionary).size() != ref.size():
		return "rec_keys"
	for k in ref:
		if not (r as Dictionary).has(k):
			return "rec_keys"
	if typeof(r["in_visit"]) != TYPE_BOOL:
		return "rec_bool"
	for k in ["visits", "day_visits", "sober_streak", "throwouts"]:
		if not _int_in(r[k], 0, COUNT_MAX):
			return "rec_count"
	if not _int_in(r["tab"], 0, MONEY_MAX):
		return "rec_tab"
	if not _int_in(r["planned"], 0, MAX_DRINKS):
		return "rec_planned"
	for k in ["day", "ai_day", "drink_gossip_day"]:
		if not _intlike(r[k]) or absf(float(r[k])) > 1.0e8:
			return "rec_day"
	for k in ["tab_since", "ban_until"]:
		if not _valid_time(r[k]):
			return "rec_time"
	if typeof(r["mode"]) != TYPE_STRING or (String(r["mode"]) != "" and not MODES.has(String(r["mode"]))):
		return "rec_mode"
	if bool(r["in_visit"]) and String(r["mode"]) == "":
		return "rec_mode"
	if typeof(r["ban_reason"]) != TYPE_STRING or not ["", "tab", "fight"].has(String(r["ban_reason"])):
		return "rec_ban"
	var days = r["visit_days"]
	if typeof(days) != TYPE_ARRAY or (days as Array).size() > MAX_DAYS_KEPT:
		return "rec_days"
	var prev := -INF
	for d in days:
		if not _intlike(d) or absf(float(d)) > T_ABS / DAY or float(d) <= prev:
			return "rec_days"
		prev = float(d)
	return ""


## "" = platný snímek, jinak kód chyby. Snímek v1 se nejdřív migruje (migrate).
static func validate_snapshot(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "type"
	if _intlike(d.get("version", -1)) and int(d.get("version", -1)) == 1:
		return validate_snapshot(migrate(d))
	if not _intlike(d.get("version", -1)) or int(d.get("version", -1)) != VERSION:
		return "version"
	for k in d:
		if not ["version", "presence", "recs", "stats"].has(k):
			return "keys"
	var pr = d.get("presence")
	var rr = d.get("recs")
	var st = d.get("stats")
	if typeof(pr) != TYPE_DICTIONARY or typeof(rr) != TYPE_DICTIONARY or typeof(st) != TYPE_DICTIONARY:
		return "sections"
	if (pr as Dictionary).size() > MAX_PEOPLE or (rr as Dictionary).size() > MAX_PEOPLE:
		return "size"
	for n in rr:
		if not _valid_name(n):
			return "rec_name"
		var e := _valid_rec(rr[n])
		if e != "":
			return e
	for n in pr:
		var p = pr[n]
		if not _valid_name(n) or typeof(p) != TYPE_DICTIONARY or (p as Dictionary).size() != 2:
			return "presence"
		if not is_mode(p.get("mode")) or not _valid_time(p.get("since")):
			return "presence"
		# Kdo je v hospodě, musí mít rozjetou návštěvu stejného režimu.
		if not (rr as Dictionary).has(n) or typeof(rr[n]) != TYPE_DICTIONARY or not bool(rr[n].get("in_visit", false)) \
				or String(rr[n].get("mode", "")) != String(p["mode"]):
			return "presence_rec"
	for k in st:
		if typeof(k) != TYPE_STRING or not _int_in(st[k], 0, MONEY_MAX):
			return "stats"
	return ""


## Migrace v1 → v2: každému záznamu přibude drink_gossip_day (výchozí = „dávno“). Na nic jiného nesahá – nesmysly
## odhalí až validate_snapshot. Vrací kopii.
static func migrate(d) -> Variant:
	if typeof(d) != TYPE_DICTIONARY or not _intlike(d.get("version", -1)) or int(d.get("version", -1)) != 1:
		return d
	var m: Dictionary = (d as Dictionary).duplicate(true)
	m["version"] = VERSION
	var rr = m.get("recs")
	if typeof(rr) == TYPE_DICTIONARY:
		for n in rr:
			if typeof(rr[n]) == TYPE_DICTIONARY and not (rr[n] as Dictionary).has("drink_gossip_day"):
				rr[n]["drink_gossip_day"] = -1000000
	return m


## Striktní načtení: nevalidní snapshot se odmítne celý (hospoda začne prázdná) a vrátí false. {} = čistý start.
func from_dict(d) -> bool:
	presence = {}
	recs = {}
	for k in stats:
		stats[k] = 0
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		return true
	closing_out = {}
	d = migrate(d)
	var err := validate_snapshot(d)
	if err != "":
		push_warning("Pub: neplatný snapshot (%s) – hospoda začíná načisto." % err)
		return false
	for n in d["presence"]:
		presence[String(n)] = {"mode": String(d["presence"][n]["mode"]), "since": float(d["presence"][n]["since"])}
	for n in d["recs"]:
		var r: Dictionary = d["recs"][n]
		var days: Array = []
		for x in r["visit_days"]:
			days.append(int(x))
		recs[String(n)] = {"visits": int(r["visits"]), "visit_days": days, "tab": int(r["tab"]),
			"tab_since": float(r["tab_since"]), "ban_until": float(r["ban_until"]), "ban_reason": String(r["ban_reason"]),
			"day": int(r["day"]), "day_visits": int(r["day_visits"]), "in_visit": bool(r["in_visit"]),
			"mode": String(r["mode"]), "planned": int(r["planned"]), "ai_day": int(r["ai_day"]),
			"sober_streak": int(r["sober_streak"]), "throwouts": int(r["throwouts"]),
			"drink_gossip_day": int(r["drink_gossip_day"])}
	for k in d["stats"]:
		if stats.has(k):
			stats[k] = int(d["stats"][k])
	return true
