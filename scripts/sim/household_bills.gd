extends RefCounted
## HouseholdBills – životní náklady, účty a dluhy domácnosti ((g), 25. 11. 2026).
##
## Proč: kariéry (Career) sypou výplaty do společného rozpočtu parcely (LotGrid.funds), ale nic z něj samo
## neodtékalo – peníze neměly váhu. Tady se platí za život a nezaplacené má reálné a trvalé následky:
##   * TÝDNĚ (pondělí) nájem a energie; energie podle skutečně používaných spotřebičů (note_usage),
##   * DENNĚ nákupy jídla podle počtu dospělých; když není z čeho, „na sekeru“ ve večerce do limitu,
##     nad limitem prázdná spíž (vařit není z čeho – svačina z posledních zbytků jde vždy),
##   * AUTOPLATBA splatných účtů ze společného rozpočtu (priorita nájem > energie > vymáhání > večerka),
##   * ESKALACE: upomínka s penále, odpojení proudu (a poplatek za připojení), výzva k vystěhování,
##     exekutor zabaví nejdražší věc,
##   * PŮJČKY: banka (jen se zaměstnáním, splátky, zmeškané → vymáhání a špatná bonita) a lichvář
##     (komukoli, týdenní úrok, TAJNÁ půjčka; nezaplacení → výhrůžné telefonáty → návštěva doma
##     → bere hotovost a věci). Žádné fyzické násilí, jen zastrašování a ztráta věcí,
##   * PODPORA z úřadu práce pro nezaměstnané (časově omezená, stigma řeší hooks).
##
## Modul je ČISTÁ DATA: nezná postavy ani uzly. Peníze jdou přes „peněženku“ (wallet – objekt s `funds` a
## `adjust_funds(amount, now, kind, actor)`, ve hře LotGrid). Dopady na postavy (stres, moodlety, odhalení
## dluhu, zabavení věci) aplikuje BillsHooks podle vrácených událostí. Jen autorita (offline / server).
##
## Rewind (zpětný chod času): zpracovávají se jen dny POZDĚJŠÍ než poslední zpracovaný; nic se neopakuje ani
## nevrací (stejná zásada jako Career / Rivalry). Skok vpřed se dožene nejvýš o MAX_CATCHUP dní.
##
## Částky jsou celá čísla v korunách (kr), žádný float ve financích (kromě akumulace spotřeby energie).
## Všechny konstanty jsou herní balanc (game_balance), ne reálná data.

const Career := preload("res://scripts/sim/career.gd")

const VERSION := 1
const DAY := 1440.0

# ------------------------------------------------------------------ náklady
const RENT_WEEKLY := 3200
const ENERGY_BASE := 350
## kr za hodinu „vážené“ spotřeby (TV 1×, sporák 1,5×, pás 1×, sprcha 1,2× – viz USAGE).
const ENERGY_PER_HOUR := 30
## Strop jedné energetické faktury (proti absurdním číslům při chybě v měření).
const ENERGY_MAX := 6000
## "light" = koupené lampy (B5c, RoomLighting.usage_minutes už minuty přepočítá podle příkonu).
const USAGE := {"tv": 1.0, "stove": 1.5, "treadmill": 1.0, "shower": 1.2, "light": 1.0}
const GROCERY_PER_ADULT_DAY := 85
## Splatnost týdenních faktur (dní po vystavení).
const DUE_DAYS := 5
## Večerka: dluh „na sekeru“ až do limitu, pak prázdná spíž.
const TAB_LIMIT := 1500
const TAB_DUE_DAYS := 7

# ------------------------------------------------------------------ eskalace (dní po splatnosti)
const LATE_FEE_AFTER := 7
const LATE_FEE_PCT := 10
const POWER_CUT_AFTER := 10
const RECONNECT_FEE := 500
const EVICT_NOTICE_AFTER := 14
const SEIZE_AFTER := 28
const COLLECTION_SEIZE_AFTER := 7
const SEIZE_EVERY := 7

# ------------------------------------------------------------------ půjčky
const BANK_PRINCIPAL := 5000
const BANK_TOTAL_PCT := 112
const BANK_INSTALLMENTS := 8
const BANK_LATE_FEE := 150
const BANK_DEFAULT_AFTER := 3
## Po vymáhání banka dlouho nepůjčí (dní).
const BAD_CREDIT_DAYS := 90
const SHARK_PRINCIPAL := 2000
const SHARK_RATE_PCT := 20
## Strop dluhu u lichváře (násobek jistiny) – aby čísla nerostla do nekonečna.
const SHARK_CAP_MULT := 4
const SHARK_DEMAND_PCT := 25
const SHARK_DEMAND_MIN := 300
const SHARK_STAGE_MAX := 3

# ------------------------------------------------------------------ podpora
const BENEFIT_WEEKLY := 1400
const BENEFIT_WEEKS := 6
const BENEFIT_COOLDOWN_DAYS := 28

# ------------------------------------------------------------------ ostatní
const MAX_CATCHUP := 14
const MAX_BILLS := 16
const MAX_LOANS := 64
const MAX_PEOPLE := 256
const MAX_NAME := 64
const DAY_MIN := -1000000
const DAY_MAX := 100000000
const AMOUNT_MAX := 100000000
const USAGE_MAX := 1.0e7

## "fine" = pokuta (K2 šedá ekonomika, 27. 11.): nezaplacená po SEIZE_AFTER dnech → exekutor jako u nájmu.
const KINDS := ["rent", "energy", "reconnect", "collection", "groceries", "fine"]
const PRIORITY := {"rent": 0, "energy": 1, "reconnect": 2, "collection": 3, "groceries": 4, "fine": 5}
const KIND_LABEL := {"rent": "nájem", "energy": "energie", "reconnect": "připojení proudu", "collection": "vymáhání",
	"groceries": "večerka", "fine": "pokuta"}
const LOAN_KINDS := ["bank", "shark"]
const MONEY_ACTIONS := ["pay_bills", "loan_bank", "loan_shark", "repay_loans", "apply_benefits", "confess_debt"]
## Spotřebiče, které bez proudu nejdou (sprcha jde, jen studená – řeší SimAgent přes hooks).
const POWERED_TAGS := ["tv", "stove", "treadmill"]

const STAT_KEYS := ["rent_billed", "energy_billed", "groceries_paid", "groceries_tab", "paid", "late_fees", "power_cuts",
	"evict_notices", "seizures", "bank_loans", "bank_missed", "bank_defaults", "shark_loans", "shark_visits",
	"shark_paid", "benefits_paid", "confessions", "revealed"]
const BILL_KEYS := ["id", "kind", "amount", "orig", "issued", "due", "fee"]
const LOAN_KEYS := ["id", "who", "kind", "principal", "owed", "installment", "next_due", "missed", "stage", "secret",
	"taken", "week_paid"]
const BEN_KEYS := ["until", "next", "cooldown"]
const TOP_KEYS := ["version", "last_day", "first_day", "bills", "next_bill", "loans", "next_loan", "benefits",
	"bad_credit", "usage", "residents", "power_off", "evict_notice", "last_seize", "ai_day", "stats"]

var last_day := DAY_MIN      # poslední zpracovaný herní den (DAY_MIN = ještě neukotveno)
var first_day := DAY_MIN     # den ukotvení (první týden se neúčtuje zpětně)
var bills := {}              # "id" -> účet (BILL_KEYS); otevřené (amount > 0)
var next_bill := 1
var loans := {}              # "id" -> půjčka (LOAN_KEYS)
var next_loan := 1
var benefits := {}           # jméno -> {until, next, cooldown}
var bad_credit := {}         # jméno -> den, do kdy banka nepůjčí
var usage := 0.0             # vážené minuty spotřeby od poslední faktury za energii
var residents := 0           # počet dospělých při posledním denním kroku (HUD, tlak)
var power_off := false
var evict_notice := false
var last_seize := DAY_MIN
var ai_day := {}             # jméno -> den, kdy AI naposledy rozhodovalo o penězích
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
	if typeof(n) != TYPE_STRING:
		return false
	var s := String(n)
	return s != "" and s.length() <= MAX_NAME and s.find(">") < 0 and s.find("\n") < 0


static func day_of(now: float) -> int:
	return Career.day_of(now)


static func weekday_of(day: int) -> int:
	return Career.weekday_of(day)


func _stat(k: String, d: int = 1) -> void:
	stats[k] = int(stats.get(k, 0)) + d


# ------------------------------------------------------------------ účty

## Otevřené účty seřazené podle priority a splatnosti.
func open_bills() -> Array:
	var arr: Array = bills.values()
	arr.sort_custom(func(a, b):
		var pa := int(PRIORITY[String(a["kind"])])
		var pb := int(PRIORITY[String(b["kind"])])
		if pa != pb:
			return pa < pb
		if int(a["due"]) != int(b["due"]):
			return int(a["due"]) < int(b["due"])
		return int(a["id"]) < int(b["id"]))
	return arr


func bill_of(kind: String) -> Dictionary:
	for b in bills.values():
		if String(b["kind"]) == kind:
			return b
	return {}


## Přidá účet; otevřený účet stejného druhu se navýší (zachová nejstarší splatnost → eskalace běží dál).
func add_bill(kind: String, amount: int, day: int, due: int) -> Dictionary:
	if not KINDS.has(kind) or amount <= 0:
		return {}
	var ex: Dictionary = bill_of(kind)
	if not ex.is_empty():
		ex["amount"] = mini(int(ex["amount"]) + amount, AMOUNT_MAX)
		ex["orig"] = mini(int(ex["orig"]) + amount, AMOUNT_MAX)
		return ex
	if bills.size() >= MAX_BILLS:
		return {}
	var b := {"id": next_bill, "kind": kind, "amount": mini(amount, AMOUNT_MAX), "orig": mini(amount, AMOUNT_MAX),
		"issued": day, "due": due, "fee": false}
	bills[str(next_bill)] = b
	next_bill += 1
	return b


func overdue_days(b: Dictionary, day: int) -> int:
	return day - int(b["due"])


func overdue_total(day: int) -> int:
	var s := 0
	for b in bills.values():
		if day > int(b["due"]):
			s += int(b["amount"])
	return s


func open_total() -> int:
	var s := 0
	for b in bills.values():
		s += int(b["amount"])
	return s


## Zaplatí z peněženky, co jde (i částečně). only_due = jen splatné účty (autoplatba); kinds = jen tyto druhy.
## Vrací zaplacenou částku.
func pay(wallet, now: float, day: int, only_due: bool, kinds: Array = [], actor: String = "") -> int:
	var total := 0
	for b in open_bills():
		if only_due and day < int(b["due"]):
			continue
		if not kinds.is_empty() and not kinds.has(String(b["kind"])):
			continue
		var avail := int(wallet.funds)
		if avail <= 0:
			break
		var amt := mini(avail, int(b["amount"]))
		var got := -int(wallet.adjust_funds(-amt, now, "bill_" + String(b["kind"]), actor))
		if got <= 0:
			break
		b["amount"] = int(b["amount"]) - got
		total += got
		if int(b["amount"]) <= 0:
			bills.erase(str(int(b["id"])))
	if total > 0:
		_stat("paid", total)
	_refresh_flags(day)
	return total


func _refresh_flags(day: int) -> void:
	if power_off and bill_of("energy").is_empty() and bill_of("reconnect").is_empty():
		power_off = false
	var rent: Dictionary = bill_of("rent")
	if evict_notice and (rent.is_empty() or overdue_days(rent, day) < EVICT_NOTICE_AFTER):
		evict_notice = false


func pantry_empty() -> bool:
	var t: Dictionary = bill_of("groceries")
	return not t.is_empty() and int(t["amount"]) >= TAB_LIMIT


## Kód důvodu, proč objekt s tímto tagem teď nejde použít ("" = jde): "power" / "pantry".
func object_block(tag: String) -> String:
	if power_off and POWERED_TAGS.has(tag):
		return "power"
	if tag == "stove" and pantry_empty():
		return "pantry"
	return ""


## Vážené minuty spotřeby (volá hooks každý krok za postavy, které právě používají spotřebič).
func note_usage(tag: String, minutes: float) -> void:
	if power_off or not USAGE.has(tag) or not is_finite(minutes) or minutes <= 0.0:
		return
	usage = minf(usage + minutes * float(USAGE[tag]), USAGE_MAX)


func energy_estimate() -> int:
	return mini(ENERGY_BASE + int(floor(usage / 60.0 * float(ENERGY_PER_HOUR))), ENERGY_MAX)


func weekly_cost(adults: int = -1) -> int:
	var n := residents if adults < 0 else adults
	return RENT_WEEKLY + ENERGY_BASE + maxi(n, 1) * GROCERY_PER_ADULT_DAY * 7


# ------------------------------------------------------------------ denní krok

## Posune účty na herní den `now`. adults = jména dospělých členů domácnosti (kdo jí z rozpočtu),
## employed = {jméno: bool}. Vrací pole událostí pro hooks.
func advance(now: float, wallet, adults: Array, employed: Dictionary) -> Array:
	var day := day_of(now)
	var events: Array = []
	if last_day == DAY_MIN:
		last_day = day
		first_day = day
		residents = adults.size()
		return events
	if day <= last_day:
		return events
	var from := maxi(last_day + 1, day - MAX_CATCHUP + 1)
	last_day = day
	_prune(day)
	residents = adults.size()
	for d in range(from, day + 1):
		_day(d, now, wallet, adults, employed, events)
	return events


## Úklid prošlých záznamů (špatná bonita po lhůtě, podpora po odstupu, AI dny cizích), aby save nebobtnal (audit Gemini #5).
func _prune(day: int) -> void:
	for n in bad_credit.keys():
		if int(bad_credit[n]) <= day:
			bad_credit.erase(n)
	for n in benefits.keys():
		var bb: Dictionary = benefits[n]
		if int(bb["cooldown"]) != DAY_MIN and int(bb["cooldown"]) <= day:
			benefits.erase(n)
	for n in ai_day.keys():
		if int(ai_day[n]) < day - 7:
			ai_day.erase(n)


func _day(d: int, now: float, wallet, adults: Array, employed: Dictionary, events: Array) -> void:
	# 1) jídlo na dnešek
	var food := adults.size() * GROCERY_PER_ADULT_DAY
	if food > 0:
		if int(wallet.funds) >= food:
			wallet.adjust_funds(-food, now, "groceries", "")
			_stat("groceries_paid", food)
		elif not pantry_empty():
			# Není z čeho: na sekeru ve večerce (dokud dají). Nad limitem se nekupuje nic – prázdná spíž.
			add_bill("groceries", food, d, d + TAB_DUE_DAYS)
			_stat("groceries_tab", food)
			if pantry_empty():
				events.append({"kind": "pantry_empty", "who": "", "amount": int(bill_of("groceries")["amount"])})
	# 2) pondělí: nájem a energie za uplynulý týden (první týden po ukotvení se zpětně neúčtuje)
	if weekday_of(d) == 0 and d > first_day:
		add_bill("rent", RENT_WEEKLY, d, d + DUE_DAYS)
		var en := energy_estimate()
		add_bill("energy", en, d, d + DUE_DAYS)
		usage = 0.0
		_stat("rent_billed", RENT_WEEKLY)
		_stat("energy_billed", en)
		events.append({"kind": "bills_issued", "who": "", "amount": RENT_WEEKLY + en})
	# 3) půjčky a podpora
	_loans_day(d, now, wallet, events)
	_benefits_day(d, now, wallet, employed, events)
	# 4) autoplatba splatných účtů
	pay(wallet, now, d, true)
	# 5) eskalace
	_escalate(d, events)


func _escalate(d: int, events: Array) -> void:
	for b in open_bills():
		var od := overdue_days(b, d)
		if od >= LATE_FEE_AFTER and not bool(b["fee"]) and String(b["kind"]) != "reconnect":
			# Penále z toho, co je opravdu dlužné (ne z už zaplacené části sloučeného účtu; audit Gemini 25. 11. #2).
			var fee := maxi(1, int(b["amount"]) * LATE_FEE_PCT / 100)
			b["amount"] = mini(int(b["amount"]) + fee, AMOUNT_MAX)
			b["fee"] = true
			_stat("late_fees", fee)
			events.append({"kind": "late_fee", "who": "", "amount": fee, "bill": String(b["kind"])})
	var en: Dictionary = bill_of("energy")
	if not power_off and not en.is_empty() and overdue_days(en, d) >= POWER_CUT_AFTER:
		power_off = true
		add_bill("reconnect", RECONNECT_FEE, d, d)
		_stat("power_cuts")
		events.append({"kind": "power_cut", "who": "", "amount": int(en["amount"])})
	var rent: Dictionary = bill_of("rent")
	if not evict_notice and not rent.is_empty() and overdue_days(rent, d) >= EVICT_NOTICE_AFTER:
		evict_notice = true
		_stat("evict_notices")
		events.append({"kind": "evict_notice", "who": "", "amount": int(rent["amount"])})
	if d - last_seize >= SEIZE_EVERY:
		var col: Dictionary = bill_of("collection")
		var reason := ""
		if not rent.is_empty() and overdue_days(rent, d) >= SEIZE_AFTER:
			reason = "rent"
		elif not col.is_empty() and overdue_days(col, d) >= COLLECTION_SEIZE_AFTER:
			reason = "collection"
		elif not bill_of("fine").is_empty() and overdue_days(bill_of("fine"), d) >= SEIZE_AFTER:
			reason = "fine"
		if reason != "":
			last_seize = d
			events.append({"kind": "seize", "who": "", "reason": reason, "amount": int(bill_of(reason)["amount"])})


## Výnos ze zabavené věci jde přímo na dluh (volá hooks po prodeji věci exekutorem).
func apply_seizure(reason: String, proceeds: int, wallet, now: float, day: int) -> int:
	_stat("seizures")
	if reason == "shark":
		return 0
	return pay(wallet, now, day, false, [reason], "exekutor") if proceeds > 0 else 0


# ------------------------------------------------------------------ půjčky

func loans_of(who: String, kind: String = "") -> Array:
	var out: Array = []
	var ks: Array = loans.keys()
	ks.sort_custom(func(a, b): return int(a) < int(b))
	for k in ks:
		var l: Dictionary = loans[k]
		if String(l["who"]) == who and (kind == "" or String(l["kind"]) == kind):
			out.append(l)
	return out


func loan(who: String, kind: String) -> Dictionary:
	var arr := loans_of(who, kind)
	return arr[0] if not arr.is_empty() else {}


func debt_of(who: String) -> int:
	var s := 0
	for l in loans_of(who):
		s += int(l["owed"])
	return s


static func shark_demand(owed: int) -> int:
	return mini(owed, maxi(SHARK_DEMAND_MIN, owed * SHARK_DEMAND_PCT / 100))


func take_loan(who: String, kind: String, wallet, now: float) -> Dictionary:
	if not _valid_name(who) or not LOAN_KINDS.has(kind):
		return {"ok": false, "reason": "unknown"}
	if not loan(who, kind).is_empty():
		return {"ok": false, "reason": "has_loan"}
	if loans.size() >= MAX_LOANS:
		return {"ok": false, "reason": "unknown"}
	var day := day_of(now)
	var principal := BANK_PRINCIPAL if kind == "bank" else SHARK_PRINCIPAL
	var owed := principal * BANK_TOTAL_PCT / 100 if kind == "bank" else principal
	var inst := int(ceil(float(owed) / float(BANK_INSTALLMENTS))) if kind == "bank" else 0
	var l := {"id": next_loan, "who": who, "kind": kind, "principal": principal, "owed": owed, "installment": inst,
		"next_due": day + 7, "missed": 0, "stage": 0, "secret": kind == "shark", "taken": day, "week_paid": 0}
	loans[str(next_loan)] = l
	next_loan += 1
	# Lichvářská půjčka je tajná: v knize rozpočtu jen neutrální „hotovost“ bez jména (audit Gemini #1).
	if kind == "shark":
		wallet.adjust_funds(principal, now, "cash_in", "")
	else:
		wallet.adjust_funds(principal, now, "loan_bank", who.substr(0, 40))
	_stat("bank_loans" if kind == "bank" else "shark_loans")
	return {"ok": true, "reason": "", "amount": principal, "loan": l}


func _close_if_paid(l: Dictionary) -> bool:
	if int(l["owed"]) <= 0:
		loans.erase(str(int(l["id"])))
		return true
	return false


## Splátka z peněženky: nejdřív lichvář, pak banka. budget = kolik nejvýš (−1 = všechno, co je).
func repay(who: String, wallet, now: float, budget: int = -1) -> Dictionary:
	var paid := 0
	var closed: Array = []
	for kind in ["shark", "bank"]:
		var l: Dictionary = loan(who, kind)
		if l.is_empty():
			continue
		var cap := int(wallet.funds) if budget < 0 else mini(int(wallet.funds), budget - paid)
		var amt := mini(cap, int(l["owed"]))
		if amt <= 0:
			continue
		var secret_shark: bool = kind == "shark" and bool(l["secret"])
		var got := -int(wallet.adjust_funds(-amt, now, "cash_out" if secret_shark else "repay_" + kind, "" if secret_shark else who.substr(0, 40)))
		if got <= 0:
			continue
		l["owed"] = int(l["owed"]) - got
		paid += got
		if kind == "shark":
			l["week_paid"] = int(l["week_paid"]) + got
			_stat("shark_paid", got)
		if _close_if_paid(l):
			closed.append(kind)
	return {"ok": paid > 0, "paid": paid, "closed": closed}


func _loans_day(d: int, now: float, wallet, events: Array) -> void:
	var ks: Array = loans.keys()
	ks.sort_custom(func(a, b): return int(a) < int(b))
	for k in ks:
		if not loans.has(k):
			continue
		var l: Dictionary = loans[k]
		if d < int(l["next_due"]):
			continue
		l["next_due"] = int(l["next_due"]) + 7
		var who := String(l["who"])
		if String(l["kind"]) == "bank":
			_bank_due(l, d, now, wallet, events, who)
		else:
			_shark_due(l, d, now, wallet, events, who)


func _bank_due(l: Dictionary, d: int, now: float, wallet, events: Array, who: String) -> void:
	var inst := mini(int(l["installment"]), int(l["owed"]))
	if int(wallet.funds) >= inst:
		wallet.adjust_funds(-inst, now, "loan_payment", who.substr(0, 40))
		l["owed"] = int(l["owed"]) - inst
		l["missed"] = 0
		if _close_if_paid(l):
			events.append({"kind": "bank_paid_off", "who": who, "amount": 0})
		return
	l["missed"] = int(l["missed"]) + 1
	l["owed"] = mini(int(l["owed"]) + BANK_LATE_FEE, AMOUNT_MAX)
	_stat("bank_missed")
	if int(l["missed"]) >= BANK_DEFAULT_AFTER:
		# Vymáhání: dluh přechází na domácnost jako účet „vymáhání“ (exekuce), banka dlouho nepůjčí.
		add_bill("collection", int(l["owed"]), d, d)
		if bad_credit.has(who) or bad_credit.size() < MAX_PEOPLE:
			bad_credit[who] = d + BAD_CREDIT_DAYS
		loans.erase(str(int(l["id"])))
		_stat("bank_defaults")
		events.append({"kind": "bank_default", "who": who, "amount": int(l["owed"])})
	else:
		events.append({"kind": "bank_missed", "who": who, "amount": inst})


func _shark_due(l: Dictionary, d: int, now: float, wallet, events: Array, who: String) -> void:
	var owed := int(l["owed"])
	var demand := shark_demand(owed)
	if int(l["week_paid"]) >= demand:
		l["stage"] = maxi(0, int(l["stage"]) - 1)
	else:
		l["stage"] = mini(SHARK_STAGE_MAX, int(l["stage"]) + 1)
		var st := int(l["stage"])
		if st == 1:
			events.append({"kind": "shark_call", "who": who, "amount": demand - int(l["week_paid"])})
		else:
			# Návštěva doma: vezme, co v rozpočtu najde (do výše požadavku); domácnost se o dluhu dozví.
			var want := maxi(0, demand - int(l["week_paid"]))
			var took := -int(wallet.adjust_funds(-mini(want, int(wallet.funds)), now, "shark_take", who.substr(0, 40)))
			l["owed"] = owed - took
			owed = int(l["owed"])
			_stat("shark_visits")
			_stat("shark_paid", took)
			var was_secret := bool(l["secret"])
			l["secret"] = false
			if was_secret:
				_stat("revealed")
			events.append({"kind": "shark_visit", "who": who, "amount": took, "short": maxi(0, want - took),
				"revealed": was_secret, "seize": st >= SHARK_STAGE_MAX and took < want})
			if _close_if_paid(l):
				return
	# Týdenní úrok (strop násobek jistiny).
	l["owed"] = mini(owed + owed * SHARK_RATE_PCT / 100, int(l["principal"]) * SHARK_CAP_MULT)
	l["week_paid"] = 0


## Peníze ze zabavené věci (lichvář si věc „vezme“ – její hodnota jde na dluh mimo rozpočet).
func shark_seized(who: String, value: int) -> void:
	var l: Dictionary = loan(who, "shark")
	if l.is_empty() or value <= 0:
		return
	l["owed"] = maxi(0, int(l["owed"]) - value)
	_stat("seizures")
	_close_if_paid(l)


func has_secret(who: String) -> bool:
	var l: Dictionary = loan(who, "shark")
	return not l.is_empty() and bool(l["secret"])


## Přiznání tajného dluhu (akce confess_debt). Vrací true, když bylo co přiznat.
func confess(who: String) -> bool:
	var l: Dictionary = loan(who, "shark")
	if l.is_empty() or not bool(l["secret"]):
		return false
	l["secret"] = false
	_stat("confessions")
	return true


# ------------------------------------------------------------------ podpora

func benefit_active(who: String, day: int) -> bool:
	return benefits.has(who) and int(benefits[who]["until"]) >= day and int(benefits[who]["next"]) <= int(benefits[who]["until"])


func apply_benefits(who: String, has_job: bool, now: float) -> Dictionary:
	var day := day_of(now)
	if not _valid_name(who):
		return {"ok": false, "reason": "unknown"}
	if has_job:
		return {"ok": false, "reason": "has_job"}
	if benefit_active(who, day):
		return {"ok": false, "reason": "already"}
	if benefits.has(who) and int(benefits[who]["cooldown"]) > day:
		return {"ok": false, "reason": "not_now"}
	if not benefits.has(who) and benefits.size() >= MAX_PEOPLE:
		return {"ok": false, "reason": "unknown"}
	benefits[who] = {"until": day + BENEFIT_WEEKS * 7, "next": day + 7, "cooldown": DAY_MIN}
	return {"ok": true, "reason": "", "weeks": BENEFIT_WEEKS}


## Úřad práce přišel na práci načerno (K2): podpora končí hned a další žádost jde až po dvojnásobném odstupu.
## Vrací true, když byla podpora aktivní a je odebraná.
func revoke_benefits(who: String, day: int) -> bool:
	if not benefit_active(who, day):
		return false
	benefits[who] = {"until": day - 1, "next": day, "cooldown": mini(day + 2 * BENEFIT_COOLDOWN_DAYS, DAY_MAX)}
	return true


func _benefits_day(d: int, now: float, wallet, employed: Dictionary, events: Array) -> void:
	var ks: Array = benefits.keys()
	ks.sort()
	for who in ks:
		var b: Dictionary = benefits[who]
		if int(b["cooldown"]) != DAY_MIN:
			continue   # skončená podpora – jen odstup do další žádosti
		if bool(employed.get(who, false)):
			b["cooldown"] = d + BENEFIT_COOLDOWN_DAYS
			b["next"] = int(b["until"]) + 1
			events.append({"kind": "benefit_end", "who": who, "amount": 0, "reason": "job"})
			continue
		if d >= int(b["next"]) and int(b["next"]) <= int(b["until"]):
			wallet.adjust_funds(BENEFIT_WEEKLY, now, "benefit", String(who).substr(0, 40))
			_stat("benefits_paid", BENEFIT_WEEKLY)
			b["next"] = int(b["next"]) + 7
			events.append({"kind": "benefit_paid", "who": who, "amount": BENEFIT_WEEKLY})
		if int(b["next"]) > int(b["until"]):
			b["cooldown"] = d + BENEFIT_COOLDOWN_DAYS
			events.append({"kind": "benefit_end", "who": who, "amount": 0, "reason": "expired"})


# ------------------------------------------------------------------ tlak (psychika)

## Tlak domácnosti 0..1 (všichni dospělí ho cítí): dluh po splatnosti vůči týdenním nákladům + tvrdé následky.
func household_strain(day: int) -> float:
	var s := clampf(float(overdue_total(day)) / float(maxi(1, weekly_cost())), 0.0, 1.0) * 0.6
	if power_off:
		s += 0.2
	if evict_notice:
		s += 0.3
	if pantry_empty():
		s += 0.15
	if not bill_of("collection").is_empty():
		s += 0.15
	return clampf(s, 0.0, 1.0)


## Osobní tlak: domácnost + vlastní půjčky (lichvář podle stupně, zmeškané splátky v bance).
func personal_strain(who: String, day: int) -> float:
	var s := household_strain(day)
	var sh: Dictionary = loan(who, "shark")
	if not sh.is_empty():
		s += 0.1 + 0.15 * float(int(sh["stage"]))
	var bk: Dictionary = loan(who, "bank")
	if not bk.is_empty():
		s += 0.1 * float(int(bk["missed"]))
	return clampf(s, 0.0, 1.0)


# ------------------------------------------------------------------ příkazy a AI

## Kód důvodu, proč peněžní akce teď nejde ("" = jde). ctx: {"has_job": bool, "age": int, "funds": int}.
func command_block(who: String, action_id: String, now: float, ctx: Dictionary) -> String:
	if not MONEY_ACTIONS.has(action_id):
		return "unknown"
	if not _valid_name(who):
		return "unknown"
	var day := day_of(now)
	var funds := int(ctx.get("funds", 0))
	if action_id in ["loan_bank", "loan_shark", "apply_benefits"] and int(ctx.get("age", 0)) < 18:
		return "minor"
	match action_id:
		"pay_bills":
			if bills.is_empty():
				return "nothing_due"
			if funds <= 0:
				return "no_money"
		"loan_bank":
			if not loan(who, "bank").is_empty():
				return "has_loan"
			if int(bad_credit.get(who, DAY_MIN)) > day:
				return "bad_credit"
			if not bool(ctx.get("has_job", false)):
				return "no_job"
		"loan_shark":
			if not loan(who, "shark").is_empty():
				return "has_loan"
		"repay_loans":
			if loans_of(who).is_empty():
				return "no_debt"
			if funds <= 0:
				return "no_money"
		"apply_benefits":
			if bool(ctx.get("has_job", false)):
				return "has_job"
			if benefit_active(who, day):
				return "already"
			if benefits.has(who) and int(benefits[who]["cooldown"]) > day:
				return "not_now"
		"confess_debt":
			if not has_secret(who):
				return "no_secret"
	return ""


static func block_text(code: String) -> String:
	return {"nothing_due": "Žádné účty nejsou otevřené.", "no_money": "V rozpočtu nejsou peníze.",
		"has_loan": "Tuhle půjčku už máš.", "bad_credit": "Banka ti teď nepůjčí – máš za sebou vymáhání.",
		"no_job": "Bez práce ti banka nepůjčí.", "no_debt": "Nemáš žádné půjčky.",
		"has_job": "Podpora je pro lidi bez práce.", "already": "Podporu už pobíráš.",
		"not_now": "Na novou žádost o podporu je moc brzo.", "no_secret": "Nemáš co přiznávat.",
		"minor": "Tohle může jen dospělý.", "power": "Nejde proud – energetika nás odpojila.",
		"pantry": "Není z čeho vařit – lednice zeje prázdnotou."}.get(code, "Tohle teď nejde.")


func ai_pending(who: String, now: float) -> bool:
	return int(ai_day.get(who, DAY_MIN)) != day_of(now)


## AI rozhodnutí o penězích (nejvýš jednou za den). inp: has_job, funds, honesty 0..1, impulsive 0..1,
## barrier 0..1 (deprese brzdí papírování), roll, roll2 (0..1). Vrací id akce nebo "".
func ai_choice(who: String, inp: Dictionary, now: float) -> String:
	if not _valid_name(who) or not ai_pending(who, now):
		return ""
	if not ai_day.has(who) and ai_day.size() >= MAX_PEOPLE:
		return ""
	var day := day_of(now)
	ai_day[who] = day
	var funds := int(inp.get("funds", 0))
	var honesty := clampf(float(inp.get("honesty", 0.5)), 0.0, 1.0)
	var impulsive := clampf(float(inp.get("impulsive", 0.0)), 0.0, 1.0)
	var barrier := clampf(float(inp.get("barrier", 0.0)), 0.0, 1.0)
	var roll := float(inp.get("roll", 1.0))
	var roll2 := float(inp.get("roll2", 1.0))
	var ctx := {"has_job": bool(inp.get("has_job", false)), "age": 18, "funds": funds}
	if has_secret(who) and honesty >= 0.55 and roll < 0.12:
		return "confess_debt"
	var strain := household_strain(day)
	if command_block(who, "apply_benefits", now, ctx) == "" and (strain > 0.0 or funds < weekly_cost()) \
			and roll < 0.6 * (1.0 - barrier):
		return "apply_benefits"
	var crisis := (power_off or evict_notice or pantry_empty() or not bill_of("collection").is_empty()) \
		and funds < overdue_total(day)
	if crisis:
		if command_block(who, "loan_bank", now, ctx) == "" and roll < 0.5:
			return "loan_bank"
		if command_block(who, "loan_shark", now, ctx) == "" and roll2 < 0.05 + 0.25 * impulsive + 0.15 * (1.0 - honesty):
			return "loan_shark"
	if not loans_of(who).is_empty() and funds > 2 * weekly_cost():
		return "repay_loans"
	return ""


# ------------------------------------------------------------------ HUD

static func kr(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out + " kr"


## Řádky do soukromé části HUD. Domácí účty vidí každý dospělý člen; půjčky a podpora jen vlastník.
func private_lines(who: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	var day := day_of(now)
	if last_day == DAY_MIN:
		return out
	var od := overdue_total(day)
	if od > 0:
		var kinds: Array = []
		for b in open_bills():
			if day > int(b["due"]):
				kinds.append(KIND_LABEL[String(b["kind"])])
		out.append("Účty po splatnosti: %s (%s)" % [kr(od), ", ".join(kinds)])
		# Včasné varování (Grok #580): kolik dní zbývá do tvrdých následků, aby hráč stihl jednat.
		var en: Dictionary = bill_of("energy")
		if not power_off and not en.is_empty() and day > int(en["due"]):
			out.append("Pozor: energetika odpojí proud za %d dní" % maxi(0, int(en["due"]) + POWER_CUT_AFTER - day))
		var rn: Dictionary = bill_of("rent")
		if not evict_notice and not rn.is_empty() and day > int(rn["due"]):
			out.append("Pozor: výzva k vystěhování přijde za %d dní" % maxi(0, int(rn["due"]) + EVICT_NOTICE_AFTER - day))
	elif not bills.is_empty():
		out.append("Účty: %s ke splacení, zatím ve lhůtě" % kr(open_total()))
	else:
		out.append("Účty: vše zaplaceno")
	if power_off:
		out.append("Proud: odpojený – dokud se nezaplatí energie a připojení")
	if evict_notice:
		out.append("Bydlení: výzva k vystěhování (nájem dlouho po splatnosti)")
	if pantry_empty():
		out.append("Jídlo: ve večerce už na sekeru nedají, lednice je prázdná")
	var bk: Dictionary = loan(who, "bank")
	if not bk.is_empty():
		out.append("Půjčka v bance: zbývá %s, splátka %s%s" % [kr(int(bk["owed"])), kr(mini(int(bk["installment"]), int(bk["owed"]))),
			(" – zmeškané splátky: %d" % int(bk["missed"])) if int(bk["missed"]) > 0 else ""])
	var sh: Dictionary = loan(who, "shark")
	if not sh.is_empty():
		var st: Array = ["zatím klid", "volá a vyhrožuje", "byl tu osobně", "bere si, co najde"]
		out.append("Lichvář: dlužíš %s, do %d dní chce aspoň %s (%s)%s" % [kr(int(sh["owed"])),
			maxi(0, int(sh["next_due"]) - day), kr(maxi(0, shark_demand(int(sh["owed"])) - int(sh["week_paid"]))),
			st[clampi(int(sh["stage"]), 0, 3)], " – doma o tom nikdo neví" if bool(sh["secret"]) else ""])
	if int(bad_credit.get(who, DAY_MIN)) > day:
		out.append("Banka: po vymáhání ti dlouho nepůjčí")
	if benefit_active(who, day):
		out.append("Podpora z úřadu práce: ještě %d týdnů" % maxi(1, (int(benefits[who]["until"]) - int(benefits[who]["next"])) / 7 + 1))
	return out


# ------------------------------------------------------------------ ukládání

func to_dict() -> Dictionary:
	return {"version": VERSION, "last_day": last_day, "first_day": first_day, "bills": bills.duplicate(true),
		"next_bill": next_bill, "loans": loans.duplicate(true), "next_loan": next_loan,
		"benefits": benefits.duplicate(true), "bad_credit": bad_credit.duplicate(true), "usage": usage,
		"residents": residents, "power_off": power_off, "evict_notice": evict_notice, "last_seize": last_seize,
		"ai_day": ai_day.duplicate(true), "stats": stats.duplicate(true)}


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


static func _valid_bill(k, b, next_id: int) -> bool:
	if typeof(k) != TYPE_STRING or not String(k).is_valid_int() or not _exact_keys(b, BILL_KEYS):
		return false
	if not _int_in(b["id"], 1, next_id - 1) or str(int(b["id"])) != String(k):
		return false
	if typeof(b["kind"]) != TYPE_STRING or not KINDS.has(b["kind"]) or typeof(b["fee"]) != TYPE_BOOL:
		return false
	return _int_in(b["amount"], 1, AMOUNT_MAX) and _int_in(b["orig"], 1, AMOUNT_MAX) \
		and _int_in(b["issued"], DAY_MIN, DAY_MAX) and _int_in(b["due"], DAY_MIN, DAY_MAX)


static func _valid_loan(k, l, next_id: int) -> bool:
	if typeof(k) != TYPE_STRING or not String(k).is_valid_int() or not _exact_keys(l, LOAN_KEYS):
		return false
	if not _int_in(l["id"], 1, next_id - 1) or str(int(l["id"])) != String(k) or not _valid_name(l["who"]):
		return false
	if typeof(l["kind"]) != TYPE_STRING or not LOAN_KINDS.has(l["kind"]) or typeof(l["secret"]) != TYPE_BOOL:
		return false
	return _int_in(l["principal"], 1, AMOUNT_MAX) and _int_in(l["owed"], 1, AMOUNT_MAX) \
		and _int_in(l["installment"], 0, AMOUNT_MAX) and _int_in(l["next_due"], DAY_MIN, DAY_MAX) \
		and _int_in(l["missed"], 0, 1000) and _int_in(l["stage"], 0, SHARK_STAGE_MAX) \
		and _int_in(l["taken"], DAY_MIN, DAY_MAX) and _int_in(l["week_paid"], 0, AMOUNT_MAX)


## Striktní kontrola uloženého snímku (hostile save): přesné klíče, typy, rozsahy, limity velikosti.
static func validate_snapshot(d) -> bool:
	if not _exact_keys(d, TOP_KEYS):
		return false
	if not _int_in(d["version"], VERSION, VERSION):
		return false
	for k in ["last_day", "first_day", "last_seize"]:
		if not _int_in(d[k], DAY_MIN, DAY_MAX):
			return false
	if not _int_in(d["next_bill"], 1, 1000000000) or not _int_in(d["next_loan"], 1, 1000000000):
		return false
	if not _int_in(d["residents"], 0, MAX_PEOPLE):
		return false
	if typeof(d["power_off"]) != TYPE_BOOL or typeof(d["evict_notice"]) != TYPE_BOOL:
		return false
	if not ((typeof(d["usage"]) == TYPE_FLOAT or typeof(d["usage"]) == TYPE_INT) and is_finite(float(d["usage"])) \
			and float(d["usage"]) >= 0.0 and float(d["usage"]) <= USAGE_MAX):
		return false
	if typeof(d["bills"]) != TYPE_DICTIONARY or d["bills"].size() > MAX_BILLS:
		return false
	var kinds_seen := {}
	for k in d["bills"].keys():
		if not _valid_bill(k, d["bills"][k], int(d["next_bill"])):
			return false
		var kd := String(d["bills"][k]["kind"])
		if kinds_seen.has(kd):
			return false   # nejvýš jeden otevřený účet každého druhu
		kinds_seen[kd] = true
	if typeof(d["loans"]) != TYPE_DICTIONARY or d["loans"].size() > MAX_LOANS:
		return false
	var lk := {}
	for k in d["loans"].keys():
		var l = d["loans"][k]
		if not _valid_loan(k, l, int(d["next_loan"])):
			return false
		var key := "%s>%s" % [String(l["who"]), String(l["kind"])]
		if lk.has(key):
			return false   # nejvýš jedna půjčka každého druhu na osobu
		lk[key] = true
	if typeof(d["benefits"]) != TYPE_DICTIONARY or d["benefits"].size() > MAX_PEOPLE:
		return false
	for n in d["benefits"].keys():
		var b = d["benefits"][n]
		if not _valid_name(n) or not _exact_keys(b, BEN_KEYS):
			return false
		for bk in BEN_KEYS:
			if not _int_in(b[bk], DAY_MIN, DAY_MAX):
				return false
	for mk in ["bad_credit", "ai_day"]:
		if typeof(d[mk]) != TYPE_DICTIONARY or d[mk].size() > MAX_PEOPLE:
			return false
		for n in d[mk].keys():
			if not _valid_name(n) or not _int_in(d[mk][n], DAY_MIN, DAY_MAX):
				return false
	if not _exact_keys(d["stats"], STAT_KEYS):
		return false
	for sk in STAT_KEYS:
		if not _int_in(d["stats"][sk], 0, 2000000000):
			return false
	return true


func clear() -> void:
	last_day = DAY_MIN
	first_day = DAY_MIN
	bills = {}
	next_bill = 1
	loans = {}
	next_loan = 1
	benefits = {}
	bad_credit = {}
	usage = 0.0
	residents = 0
	power_off = false
	evict_notice = false
	last_seize = DAY_MIN
	ai_day = {}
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
	last_day = int(d["last_day"])
	first_day = int(d["first_day"])
	next_bill = int(d["next_bill"])
	next_loan = int(d["next_loan"])
	for k in d["bills"].keys():
		var b: Dictionary = d["bills"][k]
		bills[String(k)] = {"id": int(b["id"]), "kind": String(b["kind"]), "amount": int(b["amount"]), "orig": int(b["orig"]),
			"issued": int(b["issued"]), "due": int(b["due"]), "fee": bool(b["fee"])}
	for k in d["loans"].keys():
		var l: Dictionary = d["loans"][k]
		var nl := {}
		for lk2 in LOAN_KEYS:
			nl[lk2] = l[lk2]
		for ik in ["id", "principal", "owed", "installment", "next_due", "missed", "stage", "taken", "week_paid"]:
			nl[ik] = int(l[ik])
		nl["who"] = String(l["who"])
		nl["kind"] = String(l["kind"])
		nl["secret"] = bool(l["secret"])
		loans[String(k)] = nl
	for n in d["benefits"].keys():
		var bb: Dictionary = d["benefits"][n]
		benefits[String(n)] = {"until": int(bb["until"]), "next": int(bb["next"]), "cooldown": int(bb["cooldown"])}
	for n in d["bad_credit"].keys():
		bad_credit[String(n)] = int(d["bad_credit"][n])
	for n in d["ai_day"].keys():
		ai_day[String(n)] = int(d["ai_day"][n])
	usage = float(d["usage"])
	residents = int(d["residents"])
	power_off = bool(d["power_off"])
	evict_notice = bool(d["evict_notice"])
	last_seize = int(d["last_seize"])
	for sk in STAT_KEYS:
		stats[sk] = int(d["stats"][sk])
