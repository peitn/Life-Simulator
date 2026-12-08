extends RefCounted
## CareerEconomy – propojení kariér s penězi domácnosti a s psychikou (28. 11. 2026).
##
## Co už bylo propojené dřív (a tady se NEOPAKUJE):
##   * mzda za směnu jde do rozpočtu parcely (CareerHooks._apply_shift → LotGrid.adjust_funds, kniha `wage`),
##   * účty, nákupy a splátky z téhož rozpočtu čerpají (HouseholdBills.advance),
##   * denní finanční stres + moodlet „penize“ z dluhu po splatnosti a půjček (BillsHooks._daily_psych,
##     HouseholdBills.personal_strain),
##   * vyhazov = jednorázová životní událost (stres 25 + moodlet „vyhazov“ v CareerHooks),
##   * stres a deprese už snižují pracovní kapacitu (Career.capacity) – zpětná vazba psychika → práce existuje.
##
## Co chybělo: tlak reagoval až na DLUH PO SPLATNOSTI. Ztráta práce, nemocenská (neplacená směna) nebo výtky se
## do finančního tlaku nepromítly, dokud rozpočet nespadl na nulu a účty nezačaly být po splatnosti. Tento modul
## počítá VÝHLED (outlook): kolik týdnů rozpočet vydrží při současném příjmu z kariér (+ podpora) a nákladech
## z účtů, kolik mzdy uteklo za posledních 7 dní kvůli nemocenské, a nakolik je příjem ohrožen výtkami
## nebo nezaměstnaností. Výhled se SKLÁDÁ s existujícím dluhovým tlakem do JEDNOHO čísla
## (pressure = dluh + výhled · (1 − dluh)), které BillsHooks použije místo personal_strain pro týž jediný
## stresor („life“) a týž moodlet „penize“. Žádný druhý stresor, žádný nový moodlet.
##
## Modul je ČISTÁ FUNKCE nad existujícím stavem (Career, HouseholdBills, funds): nic neukládá, nemá RNG,
## nevybírá žádnou akci. Šedá ekonomika (Hustle) a hazard dál čtou jen HouseholdBills.personal_strain –
## výhled do jejich bran ani motivací nevstupuje.
##
## Všechny konstanty jsou herní balanc (game_balance), ne reálná data. Jediné místo: BALANCE.

const Career := preload("res://scripts/sim/career.gd")
const Bills := preload("res://scripts/sim/household_bills.gd")

const BALANCE := {
	## Rezerva v týdnech nákladů, od které výš výhled netlačí (pohodlí 1,0).
	"safe_weeks": 4.0,
	## Váha „rezerva dojde“ (čistý týdenní schodek: náklady > příjem).
	"runway_weight": 0.45,
	## Váha ušlé mzdy za posledních 7 dní (nemocenská) vůči týdenním nákladům; tlumí ji pohodlí rezervy.
	"lost_wage_weight": 0.2,
	## Za každou výtku × podíl vlastní mzdy na příjmu domácnosti; tlumí ji pohodlí rezervy.
	"warning_weight": 0.06,
	## Dospělý bez práce i bez podpory (osobní nejistota); tlumí ji pohodlí rezervy.
	"unemployed_weight": 0.1,
	## Strop výhledové složky (dluh po splatnosti zůstává hlavním zdrojem tlaku).
	"outlook_cap": 0.6,
	## Délka okna pro ušlou mzdu (dny).
	"lost_window_days": 7,
}

## Slovní pásma pro HUD (bez čísel – soukromí stejné jako kariérní řádky).
const OUTLOOK_WORDS := [[0.05, "klidný"], [0.2, "trochu napjatý"], [0.4, "napjatý"], [2.0, "kritický"]]


static func _bal(k: String) -> float:
	return float(BALANCE[k])


## Očekávaná týdenní mzda postavy podle oboru, úrovně a rozvrhu (0 bez práce).
static func weekly_wage(career, n: String) -> int:
	if career == null or not career.has_job(n):
		return 0
	var r: Dictionary = career.record(n)
	var tr := String(r.get("track", ""))
	return Career.shift_wage(tr, int(r.get("level", 0))) * (Career.TRACKS[tr]["days"] as Array).size()


## Mzda, která za posledních `lost_window_days` dní utekla kvůli nemocenské (jen pracovní dny oboru).
static func lost_wage(career, n: String, day: int) -> int:
	if career == null or not career.has_job(n):
		return 0
	var r: Dictionary = career.record(n)
	var tr := String(r.get("track", ""))
	var w := Career.shift_wage(tr, int(r.get("level", 0)))
	var win := int(_bal("lost_window_days"))
	var out := 0
	var seen := {}
	for d in r.get("sick", []):
		var di := int(d)
		if di > day - win and di <= day and not seen.has(di) and Career.is_workday(tr, di):
			seen[di] = true
			out += w
	return out


## Rozbor výhledu pro postavu `who`. adults = jména dospělých domácnosti (kdo z rozpočtu žije a vydělává).
## Vrací {"outlook" 0..cap, "debt" 0..1, "pressure" 0..1, "comfort" 0..1, "runway_weeks" (-1 = bez schodku),
## "income", "cost", "lost"} – čísla jen pro testy a laboratoř, HUD ukazuje slova.
static func breakdown(who: String, day: int, funds: int, bills, career, adults: Array) -> Dictionary:
	var cost: int = bills.weekly_cost(adults.size()) if bills != null else 0
	cost = maxi(cost, 1)
	var income := 0
	var lost := 0
	for a in adults:
		var an := String(a)
		income += weekly_wage(career, an)
		lost += lost_wage(career, an, day)
		if bills != null and bills.benefit_active(an, day):
			income += Bills.BENEFIT_WEEKLY
	var f := maxi(funds, 0)
	var comfort := clampf(float(f) / (_bal("safe_weeks") * float(cost)), 0.0, 1.0)
	var net := income - cost
	var runway_p := 0.0
	var runway_weeks := -1.0
	if net < 0:
		runway_weeks = float(f) / float(-net)
		runway_p = clampf(1.0 - runway_weeks / _bal("safe_weeks"), 0.0, 1.0)
	var unease := 1.0 - comfort
	var lost_p := _bal("lost_wage_weight") * clampf(float(lost) / float(cost), 0.0, 1.0) * unease
	var warn_p := 0.0
	var unemp_p := 0.0
	if career != null and career.has_job(who):
		var share := float(weekly_wage(career, who)) / float(maxi(income, 1))
		warn_p = _bal("warning_weight") * float(int(career.record(who).get("warnings", 0))) * clampf(share, 0.0, 1.0) * unease
	elif bills == null or not bills.benefit_active(who, day):
		unemp_p = _bal("unemployed_weight") * unease
	var outlook := clampf(_bal("runway_weight") * runway_p + lost_p + warn_p + unemp_p, 0.0, _bal("outlook_cap"))
	var debt: float = clampf(float(bills.personal_strain(who, day)), 0.0, 1.0) if bills != null else 0.0
	return {"outlook": outlook, "debt": debt, "pressure": clampf(debt + outlook * (1.0 - debt), 0.0, 1.0),
		"comfort": comfort, "runway_weeks": runway_weeks, "income": income, "cost": cost, "lost": lost}


## Jediný finanční tlak postavy 0..1 (nahrazuje personal_strain v denním stresu, když je propojení zapnuté).
static func pressure(who: String, day: int, funds: int, bills, career, adults: Array) -> float:
	return float(breakdown(who, day, funds, bills, career, adults)["pressure"])


## Slovní řádek do soukromého HUD (bez čísel).
static func outlook_line(who: String, day: int, funds: int, bills, career, adults: Array) -> String:
	var o := float(breakdown(who, day, funds, bills, career, adults)["outlook"])
	var word := "klidný"
	for row in OUTLOOK_WORDS:
		if o < float(row[0]):
			word = String(row[1])
			break
	return "Výhled financí (práce a účty): " + word
