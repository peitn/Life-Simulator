extends RefCounted
## BodyDrift ((a) 18. 12. 2026) – tělo se pomalu mění podle toho, jak postava dlouhodobě žije.
##
## CharacterData.body (tvorba postavy) zůstává jediným zdrojem pravdy o tom, jaká postava JE: výchozí stavba.
## BodyDrift k ní přidává jen herní stav „co s tělem udělal život“ – dva malé posuny (svaly, tělesný tuk) ve
## stejných jednotkách jako schéma (0..1), ohraničené a s návratem k individuálnímu výchozímu stavu (set point).
## Data postavy se nikdy nepřepisují; editor dál ukazuje postavu, jak byla vytvořena.
##
## Co tělo mění (vše deterministicky, bez RNG, jen na autoritě – offline / server):
##   * pohyb: cvičení (tag exercise) naplno, procházka ~⅓ → svaly nahoru (pomaleji s věkem), tuk dolů; kondice;
##   * dlouhé nicnedělání: svaly se pomalu ztrácejí (víc s věkem), tuk mírně nahoru;
##   * jídlo „na nervy“ (jídlo, když postava hlad nemá), alkohol, krátký spánek a dlouhý stres → tuk nahoru;
##   * čas: posuny se pomalu vracejí k výchozí stavbě postavy (tělo má svůj set point).
##
## Pravidla citlivého obsahu (poruchy příjmu potravy – viz docs/mental-health.md):
##   * hladovění ani vynechávání jídla tělo NEZTENČÍ – úbytek tuku jde jen z pohybu. Nic se nedá „optimalizovat“
##     nejedením a hra to nijak neodměňuje;
##   * když má postava potíže s jídlem / vztahem k tělu (EatingDistress aktivní), tuk se ten den vůbec nesnižuje;
##   * žádná čísla (váha, kalorie, BMI) v UI ani v řádcích; soukromý řádek mluví jen o kondici, nikdy o postavě
##     „tlusté/hubené“; změna těla nemá žádný moodlet ani odměnu a vyšší tuk nemá herní postih (žádné stigma);
##   * nastavení „Tělo se mění podle života“ (body_change) to celé vypne – postava pak vypadá přesně jako z editoru.
##
## Veřejně (všem peerům) jde jen kvantovaný vizuální posun `public_offset()` (Vector2i v promile, krok 10 ‰),
## nic z příčin (jídlo, pití, stres) – ty zůstávají soukromé.

const VERSION := 1
## Meze posunů vůči výchozí stavbě (jednotky schématu 0..1).
const MUSCLE_UP := 0.18
const MUSCLE_DOWN := 0.06
const FAT_UP := 0.20
const FAT_DOWN := 0.08
## Denní rychlosti.
const MUSCLE_GAIN := 0.0032        # při plném tréninku (aktivita 1,0), mladé tělo
const MUSCLE_DETRAIN := 0.0016     # ztráta získaných svalů bez pohybu
const MUSCLE_SARCOPENIA := 0.0001  # pod výchozí stavbu jen pomalu (víc po 50); set point ji zastaví
const FAT_RATE := 0.004
const FAT_SETPOINT := 0.006        # návrat tuku k výchozí stavbě za den (podíl posunu)
const MUSCLE_SETPOINT := 0.002
## Minuty cvičení za den, které odpovídají aktivitě 1,0; procházka má váhu WALK_WEIGHT.
const ACTIVE_MINUTES := 45.0
const WALK_WEIGHT := 0.35
const ACTIVITY_CAP := 1.5
## Jídlo „bez hladu“: jídlo začaté, když je potřeba hlad nad tímto prahem (postava hlad nemá), je přebytek.
const COMFORT_HUNGER := 80.0
const SURPLUS_UNIT := 25.0
## Kondice = klouzavý průměr aktivity (~2 týdny), sníží únavu nejvýš o FITNESS_ENERGY.
const FITNESS_DAYS := 14.0
const FITNESS_ENERGY := 0.08
## Kvantizace veřejného posunu (promile; 10 ‰ = 0,01 schématu).
const PUBLIC_STEP := 10
const SHORT_SLEEP := 360.0
const STRESS_HIGH := 60.0
## Váhy bilance tuku (fat_balance): přebytek jídla, jedno napití, sedavý den, krátký spánek, dlouhý stres, pohyb.
const W_SURPLUS := 0.55
const W_ALCOHOL := 0.12
const W_SEDENTARY := 0.05
const W_SHORT_SLEEP := 0.10
const W_STRESS := 0.12
const W_ACTIVITY := 0.7

const ACC_KEYS := ["ex", "surplus", "sleep", "stress_sum", "awake"]

var muscle_off := 0.0
var fat_off := 0.0
var fitness := 0.0
## Akumulátory aktuálního dne.
var acc := {"ex": 0.0, "surplus": 0.0, "sleep": 0.0, "stress_sum": 0.0, "awake": 0.0}
## Poslední vyhodnocené dny (nejvýš 7): [{a, b}] – pro soukromý řádek a testy.
var recent: Array = []
var days := 0
## Hlad na začátku právě probíhajícího jídla (neukládá se – po načtení uprostřed jídla se nic nepočítá).
var _meal_start := 0.0


func reset_day() -> void:
	for k in ACC_KEYS:
		acc[k] = 0.0


## Pohyb během činnosti (SimAgent._act). Cvičení plně, procházka WALK_WEIGHT.
func note_activity(id: String, tags: Array, dm: float) -> void:
	if dm <= 0.0 or is_nan(dm):
		return
	if tags.has("exercise"):
		acc["ex"] += dm
	elif id == "go_walk":
		acc["ex"] += dm * WALK_WEIGHT


## Přírůstek potřeby hlad z jídla. `first_tick` = první krok činnosti: tehdy se zapamatuje, jaký hlad postava
## měla, když začala jíst. Přebytek je jen jídlo začaté BEZ hladu (hlad nad COMFORT_HUNGER – „na nervy“, z nudy);
## běžné jídlo, když má postava hlad, se nepočítá, ať je porce jakkoli velká.
func note_intake(amount: float, hunger_now: float, first_tick: bool) -> void:
	if amount <= 0.0 or is_nan(amount) or is_nan(hunger_now):
		return
	if first_tick:
		_meal_start = hunger_now
	if _meal_start >= COMFORT_HUNGER:
		acc["surplus"] += amount


## Každý krok simulace: spánek a stres (průměr jen v bdělosti).
func note_minute(dm: float, stress: float, sleeping: bool) -> void:
	if dm <= 0.0 or is_nan(dm):
		return
	if sleeping:
		acc["sleep"] += dm
	else:
		acc["awake"] += dm
		acc["stress_sum"] += clampf(stress if not is_nan(stress) else 0.0, 0.0, 100.0) * dm


func activity() -> float:
	return clampf(float(acc["ex"]) / ACTIVE_MINUTES, 0.0, ACTIVITY_CAP)


## Bilance tuku za den −1..1 (+ = přibírání). ctx: alcohol (počet napití za den).
func fat_balance(ctx: Dictionary) -> float:
	var a := activity()
	var stress_avg := float(acc["stress_sum"]) / maxf(float(acc["awake"]), 1.0)
	var b := W_SURPLUS * minf(float(acc["surplus"]) / SURPLUS_UNIT, 1.5)
	b += W_ALCOHOL * minf(float(ctx.get("alcohol", 0)), 6.0)
	b += W_SEDENTARY if a < 0.1 else 0.0
	b += W_SHORT_SLEEP if float(acc["sleep"]) < SHORT_SLEEP else 0.0
	b += W_STRESS if stress_avg > STRESS_HIGH else 0.0
	b -= W_ACTIVITY * minf(a, 1.2)
	return clampf(b, -1.0, 1.0)


static func age_factor(age: float) -> float:
	return clampf(1.0 - (age - 30.0) / 45.0 * 0.55, 0.45, 1.0)


## Konec dne: vyhodnotí akumulátory a posune tělo. ctx: enabled (bool), age, alcohol (int),
## eating_guard (bool – potíže s jídlem: tuk ten den neklesá). Vrací true, když se změnil veřejný posun.
func end_day(ctx: Dictionary) -> bool:
	var before := public_offset()
	if not bool(ctx.get("enabled", true)):
		reset_day()
		return false
	var age := float(ctx.get("age", 30))
	var a := activity()
	# Svaly: trénink (pomaleji s věkem a blíž stropu), bez pohybu ztráta toho, co přibylo; těžké pití brzdí.
	var dm := 0.0
	if a >= 0.15:
		dm += MUSCLE_GAIN * minf(a, 1.2) * age_factor(age) * maxf(0.0, 1.0 - muscle_off / MUSCLE_UP)
	else:
		if muscle_off > 0.0:
			dm -= MUSCLE_DETRAIN
		else:
			dm -= MUSCLE_SARCOPENIA * (1.0 + maxf(0.0, age - 50.0) / 25.0) * maxf(0.0, 1.0 + muscle_off / MUSCLE_DOWN)
	dm -= MUSCLE_SETPOINT * muscle_off  # návrat k výchozí stavbě z obou stran
	if int(ctx.get("alcohol", 0)) >= 4:
		dm -= 0.0005
	muscle_off = clampf(muscle_off + dm, -MUSCLE_DOWN, MUSCLE_UP)
	# Tuk: bilance se saturací k mezím + návrat k set pointu.
	var b := fat_balance(ctx)
	var df := 0.0
	if b > 0.0:
		df = FAT_RATE * b * maxf(0.0, 1.0 - fat_off / FAT_UP)
	else:
		df = FAT_RATE * b * maxf(0.0, 1.0 + fat_off / FAT_DOWN)
	df -= FAT_SETPOINT * fat_off
	if bool(ctx.get("eating_guard", false)) and df < 0.0:
		df = 0.0
	fat_off = clampf(fat_off + df, -FAT_DOWN, FAT_UP)
	fitness += (minf(a, 1.0) - fitness) / FITNESS_DAYS
	fitness = clampf(fitness, 0.0, 1.0)
	recent.append({"a": snappedf(a, 0.001), "b": snappedf(b, 0.001)})
	while recent.size() > 7:
		recent.pop_front()
	days += 1
	reset_day()
	return public_offset() != before


## Veřejný vizuální posun v promile (x = svaly, y = tuk), kvantovaný na PUBLIC_STEP.
func public_offset() -> Vector2i:
	return Vector2i(_quant(muscle_off), _quant(fat_off))


static func _quant(v: float) -> int:
	return int(roundf(v * 1000.0 / PUBLIC_STEP)) * PUBLIC_STEP


## Meze veřejného posunu (promile) – klient/puppet ořezává data ze sítě.
static func clamp_public(v: Variant) -> Vector2i:
	if typeof(v) != TYPE_VECTOR2I:
		return Vector2i.ZERO
	var p: Vector2i = v
	return Vector2i(clampi(p.x, -int(MUSCLE_DOWN * 1000.0), int(MUSCLE_UP * 1000.0)),
		clampi(p.y, -int(FAT_DOWN * 1000.0), int(FAT_UP * 1000.0)))


## Kopie veřejného snapshotu se stavbou posunutou o `off` (promile). Snapshot se nemutuje; nulový posun = beze změny.
static func with_body(snap: Dictionary, off: Vector2i) -> Dictionary:
	if off == Vector2i.ZERO:
		return snap
	var body: Variant = snap.get("body", null)
	if typeof(body) != TYPE_DICTIONARY:
		return snap
	var o := clamp_public(off)
	var b2: Dictionary = (body as Dictionary).duplicate(false)
	b2["muscle"] = clampf(_num(b2.get("muscle"), 0.35) + float(o.x) / 1000.0, 0.0, 1.0)
	b2["body_fat"] = clampf(_num(b2.get("body_fat"), 0.3) + float(o.y) / 1000.0, 0.0, 1.0)
	var out := snap.duplicate(false)
	out["body"] = b2
	return out


static func _num(v: Variant, def: float) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return def
	var f := float(v)
	return def if is_nan(f) or is_inf(f) else f


## Kondice snižuje únavu (násobič úbytku energie ≤ 1).
func energy_mult() -> float:
	return 1.0 - FITNESS_ENERGY * fitness


## Soukromý řádek pro vlastníka (jen kondice, žádná čísla ani hodnocení postavy). "" = nic.
func private_line() -> String:
	if recent.size() < 3:
		return ""
	var avg := 0.0
	for r in recent:
		avg += float(r["a"])
	avg /= float(recent.size())
	if fitness >= 0.45 and avg >= 0.5:
		return "Pravidelný pohyb je znát – víc vydržím a míň se unavím."
	if muscle_off > 0.02 and avg < 0.1:
		return "Poslední dobou se skoro nehýbu a kondice jde dolů."
	if fitness >= 0.2 and avg >= 0.3:
		return "Hýbu se víc než dřív – tělu to dělá dobře."
	return ""


func to_dict() -> Dictionary:
	return {"v": VERSION, "muscle": muscle_off, "fat": fat_off, "fitness": fitness, "days": days,
		"acc": acc.duplicate(), "recent": recent.duplicate(true)}


static func _okf(v: Variant, lo: float, hi: float) -> bool:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return false
	var f := float(v)
	return not is_nan(f) and not is_inf(f) and f >= lo and f <= hi


## Striktní validace snímku (save). "" = v pořádku, jinak důvod.
static func validate_snapshot(d: Variant) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "type"
	var x: Dictionary = d
	for k in x:
		if not (String(k) in ["v", "muscle", "fat", "fitness", "days", "acc", "recent"]):
			return "key"
	if typeof(x.get("v")) != TYPE_INT or int(x["v"]) != VERSION:
		return "version"
	if not _okf(x.get("muscle"), -MUSCLE_DOWN, MUSCLE_UP) or not _okf(x.get("fat"), -FAT_DOWN, FAT_UP):
		return "range"
	if not _okf(x.get("fitness"), 0.0, 1.0):
		return "fitness"
	if typeof(x.get("days")) != TYPE_INT or int(x["days"]) < 0 or int(x["days"]) > 1000000:
		return "days"
	var a: Variant = x.get("acc")
	if typeof(a) != TYPE_DICTIONARY or (a as Dictionary).size() != ACC_KEYS.size():
		return "acc"
	for k in ACC_KEYS:
		if not _okf((a as Dictionary).get(k), 0.0, 1.0e7):
			return "acc"
	var r: Variant = x.get("recent")
	if typeof(r) != TYPE_ARRAY or (r as Array).size() > 7:
		return "recent"
	for e in r:
		if typeof(e) != TYPE_DICTIONARY or (e as Dictionary).size() != 2 \
				or not _okf((e as Dictionary).get("a"), 0.0, ACTIVITY_CAP) or not _okf((e as Dictionary).get("b"), -1.0, 1.0):
			return "recent"
	return ""


## Obnova ze savu (strict). Neplatná data → výchozí stav a false.
func from_dict(d: Variant) -> bool:
	var why := validate_snapshot(d)
	muscle_off = 0.0
	fat_off = 0.0
	fitness = 0.0
	days = 0
	recent = []
	reset_day()
	if why != "":
		return false
	muscle_off = float(d["muscle"])
	fat_off = float(d["fat"])
	fitness = float(d["fitness"])
	days = int(d["days"])
	for k in ACC_KEYS:
		acc[k] = float(d["acc"][k])
	for e in d["recent"]:
		recent.append({"a": float(e["a"]), "b": float(e["b"])})
	return true
