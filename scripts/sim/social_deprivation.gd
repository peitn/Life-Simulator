extends RefCounted
## SocialDeprivation – chronická sociální deprivace (8. 12. 2026, `psy.socdep`).
##
## Okamžitá potřeba „společnost“ (Needs.social, 0..100) je hlad po lidech během hodin: jeden rozhovor ji
## zasytí. Sociální deprivace je něco jiného – POMALÝ stav, který vzniká z dlouhodobého nedostatku
## KVALITNÍHO kontaktu (dny), a stejně pomalu odchází. Model (stručně, podrobně docs/mental-health.md):
##
##   zásobník kontaktu  deep (rozhovor, svěření, chvíle spolu, opora, rande, usmíření, terapie; τ 36 h)
##                      sup  (povrchní: zpráva, kolegové v práci, jen být s lidmi v místnosti; τ 12 h) –
##                      povrchní kontakt pokryje nejvýš 40 % potřeby (SUP_SHARE)
##   nasycení           s = (deep + min(sup, 0,4·T)) / T,  T = NEED_BASE × osobní potřeba lidí (rysy:
##                      samotář 0,55 … společenský 1,45) – introvert snese víc samoty, ale imunitu nemá
##   zátěž samoty       load 0..1: roste při s < 1 (rychleji při zranitelnosti, ve studené válce, zamčen(a)
##                      v pokoji, celý den sám/sama v šeru), klesá při s > 1 (rychleji s oporou, pomaleji se
##                      „zrezivělými“ dovednostmi)
##   stupně             0 nic · 1 osamělost · 2 sociální izolace · 3 sociální deprivace; nahoru až po setrvání
##                      nad prahem (UP + DWELL), dolů pod nižším prahem (DOWN) – hystereze
##   zrezivění          rust 0..1: roste ve stupni ≥ 2, ubývá každým kvalitním kontaktem (a terapií)
##
## Dopady (všechny × k režimu obsahu: full 1, muted 0,5, off 0 → přesně neutrální; s podlahami a stropy):
## chronická osamělost (moodlet), vyšší citlivost na odmítnutí, nejistota v rozhovorech (náročnost sociálních
## akcí, menší šance na hladký rozhovor), paradoxní stahování (méně chuti na kontakt, víc na samotu – ale
## nízkoprahový kontakt (zpráva) a hledání pomoci zůstávají lákavé), horší spánek, vyšší zranitelnost depresí.
## První kontakty po dlouhé izolaci můžou být nepříjemné (krátký moodlet), ale počítají se a pomáhají.
##
## Zásady: nic se neodmítá ani nezamyká, žádné sebepoškozování ani nebezpečné akce, žádná čísla v UI (jen
## slova vlastníkovi v soukromém detailu), nic se nereplikuje cizím hráčům. Modul nepoužívá RNG (myšlenky se
## vybírají deterministicky), takže postava bez deprivace se chová bitově stejně jako dřív.

const VERSION := 1
const STAGE_NAMES := ["", "Osamělost", "Sociální izolace", "Sociální deprivace"]
## Prahy zátěže pro stupně (nahoru) a návrat (dolů) – hystereze.
const UP := [0.0, 0.35, 0.6, 0.8]
const DOWN := [0.0, 0.25, 0.48, 0.68]
## Jak dlouho (minuty) musí zátěž vydržet nad prahem, než stupeň stoupne.
const DWELL := [0.0, 360.0, 720.0, 1440.0]
const TAU_DEEP := 2160.0
const TAU_SUP := 720.0
const NEED_BASE := 0.8
const SUP_SHARE := 0.4
## Úplná samota od nuly (bdělá): osamělost ~1,4 dne, izolace ~2,7 dne, deprivace ~5 dní (herní komprese jako deprese;
## ve spánku samota přibývá jen na 30 %).
const GAIN := 2.6e-4
## Plný kontakt: z deprivace pod práh izolace ~4 dny (zotavení je pomalejší než vznik).
const RECOVER := 1.1e-4
const RUST_GAIN := 1.2e-4
const RUST_FADE := 2.0e-5
## Práce: kolegové = povrchní kontakt za hodinu směny.
const WORK_PER_HOUR := 0.12
## Strop zásobníků kontaktu (audit Gemini 8. 12. #2: jedna konstanta pro krok i validaci snapshotu).
const MAX_RESERVOIR := 6.0
## Váhy kontaktu podle druhu. DEEP = kvalitní kontakt, ostatní povrchní.
const CONTACT := {"talk": 1.0, "confide": 1.3, "shared": 0.8, "support": 0.8, "romance": 0.8, "repair": 0.6,
	"therapy": 0.5, "intimacy": 0.9, "talk_bad": 0.15, "text": 0.35, "presence": 0.05}
const DEEP := ["talk", "confide", "shared", "support", "romance", "repair", "therapy", "intimacy"]
## Dopady podle stupně (index 0..3).
const AVOID := [0.0, 0.0, 0.25, 0.4]
const PULL := [0.0, 0.35, 0.3, 0.25]
const COST := [0.0, 0.0, 0.03, 0.06]
const REJ := [0.0, 0.1, 0.2, 0.3]
const PERC := [0.0, 0.01, 0.03, 0.05]
const SLEEP := [0.0, 0.02, 0.05, 0.08]
const DEPV := [0.0, 0.03, 0.08, 0.14]
const HELP := [0.0, 0.0, 0.2, 0.5]
const MOOD := [0.0, -3.0, -6.0, -10.0]
const AWKWARD_GAP := 360.0
const RELIEF_GAP := 1440.0
const THOUGHT_GAP := 300.0
const MAX_T := 1.0e13

## Myšlenky (soukromý proud, respektují nastavení rušivých myšlenek). Žádné sebeobviňování „do dna“,
## žádné nebezpečné obsahy; část z nich ukazuje cestu ven.
const THOUGHTS := [
	"Kdy jsem s někým naposledy pořádně mluvil(a)?",
	"Asi bych byl(a) lidem na obtíž.",
	"Stejně by mi nikdo neodepsal… nebo jo?",
	"Měl(a) bych se někomu ozvat. Stačí jedna zpráva.",
	"Je divné, jak hlasité umí být ticho.",
]
const THOUGHTS_DEEP := [
	"Už ani nevím, o čem bych s lidmi mluvil(a).",
	"Odvykl(a) jsem lidem. Ale dá se to zase naučit.",
]

var deep := 1.0
var sup := 0.3
var load := 0.0
var stage := 0
var dwell := 0.0
var rust := 0.0
var last_deep := 0.0
var last_awkward := -1.0e12
var last_relief := -1.0e12
var last_thought := -1.0e12
## Osobní potřeba lidí (z rysů, 0,4..1,8), zranitelnost (0..1) a násobič okolností (1..1,5) – nastavuje
## SimAgent hodinově; ukládají se, aby navázání po načtení bylo bitově stejné.
var need := 1.0
var vuln := 0.0
var mods := 1.0


func is_neutral() -> bool:
	return stage == 0 and rust < 0.02


static func _fin(v: Variant, lo: float, hi: float, dflt: float) -> float:
	if typeof(v) not in [TYPE_FLOAT, TYPE_INT]:
		return dflt
	var f := float(v)
	if not is_finite(f):
		return dflt
	return clampf(f, lo, hi)


## Hodinové okolnosti z SimAgentu. Neplatné hodnoty → bezpečné výchozí.
func set_context(p_need: float, p_vuln: float, p_mods: float) -> void:
	need = _fin(p_need, 0.4, 1.8, 1.0)
	vuln = _fin(p_vuln, 0.0, 1.0, 0.0)
	mods = _fin(p_mods, 1.0, 1.5, 1.0)


func target() -> float:
	return NEED_BASE * need


## Nasycení kontaktem (1 = tak akorát pro tuto povahu).
func satiation() -> float:
	var t := target()
	return (deep + minf(sup, SUP_SHARE * t)) / t


# ---------------------------------------------------------------- krok

## ctx: k (režim obsahu), sleeping, work (právě na směně), support (0..1). Vrací změnu stupně (-1/0/+1).
func tick(dm: float, ctx: Dictionary) -> int:
	if dm <= 0.0 or not is_finite(dm):
		return 0
	var kk := _fin(ctx.get("k", 1.0), 0.0, 1.0, 1.0)
	deep *= exp(-dm / TAU_DEEP)
	sup *= exp(-dm / TAU_SUP)
	if bool(ctx.get("work", false)):
		sup = minf(sup + WORK_PER_HOUR * dm / 60.0, MAX_RESERVOIR)
	var s := satiation()
	if s < 1.0:
		# Vypnutá témata: zátěž nepřibývá (žádný skrytý účinek), zotavovat se ale může dál.
		if kk > 0.0:
			var g := GAIN * (1.0 - s) * (1.0 - load) * (0.5 + 0.5 * need) * (1.0 + 0.3 * vuln) * mods
			if bool(ctx.get("sleeping", false)):
				g *= 0.3
			load += g * dm
	else:
		var sp := _fin(ctx.get("support", 0.0), 0.0, 1.0, 0.0)
		var r := RECOVER * minf(s - 1.0, 0.5) / 0.5 * (0.25 + load) * (1.0 - 0.4 * rust) * (1.0 + sp)
		load -= r * dm
	load = clampf(load, 0.0, 1.0)
	var ch := _update_stage(dm)
	if stage >= 2 and kk > 0.0:
		rust += RUST_GAIN * float(stage - 1) / 2.0 * (1.0 - rust) * dm
	elif stage == 0:
		rust -= RUST_FADE * rust * dm
	rust = clampf(rust, 0.0, 1.0)
	return ch


func _update_stage(dm: float) -> int:
	var before := stage
	if stage < 3 and load >= UP[stage + 1]:
		dwell += dm
		if dwell >= DWELL[stage + 1]:
			stage += 1
			dwell = 0.0
	else:
		dwell = maxf(dwell - dm * 2.0, 0.0)
	if stage > 0 and load < DOWN[stage]:
		stage -= 1
		dwell = 0.0
	return signi(stage - before)


# ---------------------------------------------------------------- události

## Kontakt s lidmi. kind z CONTACT, q 0..1 (podíl / kvalita). Vrací {"awkward", "relief", "deep"}:
## awkward = první kontakt po dlouhé izolaci byl nejistý (krátký moodlet), relief = „bylo to těžké, ale
## dobře mi to udělalo“ (nejvýš 1× za den, jen ze stupně ≥ 2). Kontakt se počítá vždy.
func on_contact(kind: String, q: float, now: float, mastery: float = 0.5) -> Dictionary:
	var res := {"awkward": false, "relief": false, "deep": false}
	if not CONTACT.has(kind):
		return res
	var qq := _fin(q, 0.0, 1.0, 0.0)
	if qq <= 0.0:
		return res
	var w: float = float(CONTACT[kind])
	var t := _fin(now, -MAX_T, MAX_T, 0.0)
	if DEEP.has(kind):
		res["deep"] = true
		# Zrezivělé dovednosti: první rozhovory „nesytí“ tolik, ale počítají se.
		deep = minf(deep + qq * w * (1.0 - 0.3 * rust), MAX_RESERVOIR)
		if rust > 0.3 and t - last_awkward >= AWKWARD_GAP:
			res["awkward"] = true
			last_awkward = t
		if stage >= 2 and t - last_relief >= RELIEF_GAP:
			res["relief"] = true
			last_relief = t
		rust = clampf(rust - 0.06 * qq * (1.0 + 0.5 * _fin(mastery, 0.0, 1.0, 0.5)), 0.0, 1.0)
		last_deep = t
	else:
		sup = minf(sup + qq * w, MAX_RESERVOIR)
	return res


## Odmítnutí (skutečné i domnělé): samota o kousek tíží víc. amount 0..1.
func on_rejection(amount: float, k: float) -> void:
	var a := _fin(amount, 0.0, 1.0, 0.0) * _fin(k, 0.0, 1.0, 0.0)
	load = clampf(load + 0.02 * a * (1.0 - load), 0.0, 1.0)


## Terapie (sezení / domácí úkol): zmenší zrezivění a stažení; zátěž samoty ubírá jen málo – tu léčí hlavně
## skutečný kontakt s lidmi (terapie nenahrazuje vztahy). e 0..1,2; focus = fokus sezení je osamělost.
func on_therapy(e: float, focus: bool) -> void:
	var x := _fin(e, 0.0, 1.2, 0.0)
	rust = clampf(rust - 0.1 * x * (1.5 if focus else 1.0), 0.0, 1.0)
	load = clampf(load - 0.02 * x * (1.5 if focus else 1.0), 0.0, 1.0)


# ---------------------------------------------------------------- dopady (omezené)

func avoid(k: float) -> float:
	return clampf(float(AVOID[stage]) + 0.25 * rust * (1.0 if stage >= 2 else 0.4), 0.0, 0.6) * clampf(k, 0.0, 1.0)


func pull(k: float) -> float:
	return PULL[stage] * clampf(k, 0.0, 1.0)


## Chuť na akci (utility AI). Paradox samoty: touha po lidech (pull) × vyhýbání (avoid). Nízkoprahový
## kontakt (zpráva) a hledání pomoci jsou lákavější, únik do obrazovky a pod peřinu taky. 0,6..1,6.
func action_weight(act: Dictionary, k: float) -> float:
	if k <= 0.0 or is_neutral():
		return 1.0
	var id := String(act.get("id", ""))
	var tags: Array = act.get("tags", [])
	var a := avoid(k)
	var p := pull(k)
	var m := 1.0
	match id:
		"text_friend":
			m = 1.0 + 0.4 * p + 0.3 * a
		"confide":
			m = (1.0 + p) * (1.0 - 0.4 * a)
		"seek_help":
			m = 1.0 + 0.6 * maxf(float(stage) - 1.0, 0.0) / 2.0 * clampf(k, 0.0, 1.0)
		"doomscroll", "hide", "play_games", "daydream":
			m = 1.0 + 0.3 * a
		_:
			if tags.has("social") and not (tags.has("pressure") or tags.has("mean") or tags.has("conflict") or tags.has("work")):
				m = (1.0 + p) * (1.0 - 0.6 * a)
	return clampf(m, 0.6, 1.6)


## Výběr člověka: při stažení radši někdo blízký a bezpečný než méně známý (nikdy zákaz). 0,75..1,2.
func target_weight(rel: float, act: Dictionary, k: float) -> float:
	if k <= 0.0 or is_neutral() or not (act.get("tags", []) as Array).has("social"):
		return 1.0
	var a := avoid(k)
	if a <= 0.0:
		return 1.0
	var r := _fin(rel, -100.0, 100.0, 0.0)
	return clampf(1.0 + 0.3 * a * clampf(r / 60.0, 0.0, 1.0) - 0.4 * a * clampf(1.0 - r / 40.0, 0.0, 1.0), 0.75, 1.2)


## Přídavek k náročnosti sociálních akcí (MentalState.social_difficulty): nejistota, zrezivění. ≤ 0,2.
func social_cost(k: float) -> float:
	return clampf(0.15 * rust + COST[stage], 0.0, 0.2) * clampf(k, 0.0, 1.0)


## O kolik méně pravděpodobný je hladký rozhovor (zrezivělé dovednosti). ≤ 0,08.
func talk_penalty(k: float) -> float:
	return 0.08 * rust * clampf(k, 0.0, 1.0)


## Citlivost na odmítnutí: násobič dopadu odmítnutí. 1..1,45.
func rejection_mult(k: float) -> float:
	return 1.0 + clampf(REJ[stage] + 0.15 * rust, 0.0, 0.45) * clampf(k, 0.0, 1.0)


## Přídavek k šanci, že postava dobrý rozhovor mylně přečte jako odmítnutí. ≤ 0,05.
func perceived_add(k: float) -> float:
	return PERC[stage] * clampf(k, 0.0, 1.0)


## Kvalita spánku (horší usínání, mělčí spánek). 0,92..1.
func sleep_mult(k: float) -> float:
	return 1.0 - SLEEP[stage] * clampf(k, 0.0, 1.0)


## Přídavek ke zranitelnosti depresí (Depression.vuln). ≤ 0,14.
func dep_vuln(k: float) -> float:
	return DEPV[stage] * clampf(k, 0.0, 1.0)


## Potřeba pomoci (brána AI „vyhledat pomoc“ a rozhodnutí objednat se na terapii). ≤ 0,7.
func help_need(k: float) -> float:
	var h: float = HELP[stage] + (0.2 * rust if stage >= 2 else 0.0)
	return clampf(h, 0.0, 0.7) * clampf(k, 0.0, 1.0)


func mood_entries(k: float, grammar: String) -> Array:
	var out: Array = []
	var kk := clampf(k, 0.0, 1.0)
	if kk <= 0.0 or stage <= 0:
		return out
	var lbl: String = ["", "Chybí mi blízkost", "Dlouho jsem s nikým pořádně nemluvil(a)", "Odtržen{y} od lidí"][stage]
	out.append({"id": "sd_samota", "label": _g(lbl, grammar), "emotion": "smutny",
		"strength": MOOD[stage] * kk, "remaining": -1.0})
	return out


## Soukromá věta pro vlastníka (slova, žádná čísla). Ztlumeno = bez názvů stavů, kratší. Vypnuto = nic.
func private_line(k: float, grammar: String) -> String:
	var kk := clampf(k, 0.0, 1.0)
	if kk <= 0.0:
		return ""
	if kk < 1.0:
		if stage >= 1:
			return _g("Chybí mi lidi. Pomůže se někomu ozvat, i jen krátce.", grammar)
		return ""
	match stage:
		1:
			return _g("Osamělost: pár dní jsem s nikým pořádně nemluvil(a). Pomůže i krátký rozhovor nebo zpráva někomu blízkému.", grammar)
		2:
			return _g("Sociální izolace: dlouho bez skutečného kontaktu a začínám se lidem vyhýbat – kontakt, který by pomohl, se zdá těžší. Stačí začít malým krokem: napsat někomu, chvíle spolu.", grammar)
		3:
			return _g("Sociální deprivace: jsem odtržen{y} od lidí, rozhovory jsou nejisté a odmítnutí bolí víc než dřív. Pomáhá postupně se vracet k lidem, opora blízkých nebo terapie – první kontakty můžou být nepříjemné, ale pomáhají.", grammar)
	if rust > 0.3:
		return _g("Ještě jsem trochu odvykl(a) lidem, ale s každým rozhovorem je to snazší.", grammar)
	return ""


## Deterministická myšlenka (bez RNG): ve stupni ≥ 2 nejvýš jednou za THOUGHT_GAP minut. "" = nic.
func thought(now: float, k: float) -> String:
	if k <= 0.0 or stage < 2:
		return ""
	var t := _fin(now, -MAX_T, MAX_T, 0.0)
	if t - last_thought < THOUGHT_GAP:
		return ""
	last_thought = t
	var pool: Array = THOUGHTS + (THOUGHTS_DEEP if stage >= 3 else [])
	return String(pool[absi(int(floorf(t / 60.0)) * 7 + stage) % pool.size()])


static func _g(text: String, grammar: String) -> String:
	var past := {"m": "", "f": "a", "n": "o", "pl": "i"}
	var adj := {"m": "ý", "f": "á", "n": "é", "pl": "í"}
	var g := grammar if past.has(grammar) else "m"
	return text.replace("(a)", past[g]).replace("{y}", adj[g])


# ---------------------------------------------------------------- uložení (strict)

const KEYS := ["v", "deep", "sup", "load", "stage", "dwell", "rust", "last_deep", "last_awkward", "last_relief",
	"last_thought", "need", "vuln", "mods"]


func to_dict() -> Dictionary:
	return {"v": VERSION, "deep": deep, "sup": sup, "load": load, "stage": stage, "dwell": dwell, "rust": rust,
		"last_deep": last_deep, "last_awkward": last_awkward, "last_relief": last_relief, "last_thought": last_thought,
		"need": need, "vuln": vuln, "mods": mods}


static func _num_ok(v: Variant, lo: float, hi: float) -> bool:
	return typeof(v) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v)) and float(v) >= lo and float(v) <= hi


static func validate_snapshot(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() > KEYS.size():
		return false
	for key in d:
		if typeof(key) != TYPE_STRING or not KEYS.has(key):
			return false
	if d.has("v") and (typeof(d["v"]) != TYPE_INT or int(d["v"]) < 1 or int(d["v"]) > VERSION):
		return false
	if d.has("stage") and (typeof(d["stage"]) != TYPE_INT or int(d["stage"]) < 0 or int(d["stage"]) > 3):
		return false
	var ranges := {"deep": [0.0, MAX_RESERVOIR], "sup": [0.0, MAX_RESERVOIR], "load": [0.0, 1.0], "dwell": [0.0, 1.0e6], "rust": [0.0, 1.0],
		"last_deep": [-MAX_T, MAX_T], "last_awkward": [-MAX_T, MAX_T], "last_relief": [-MAX_T, MAX_T],
		"last_thought": [-MAX_T, MAX_T], "need": [0.4, 1.8], "vuln": [0.0, 1.0], "mods": [1.0, 1.5]}
	for key in ranges:
		if d.has(key) and not _num_ok(d[key], float(ranges[key][0]), float(ranges[key][1])):
			return false
	return true


## Načtení: neplatný snapshot se odmítne celý (false, stav beze změny); chybějící klíče = výchozí hodnoty.
func from_dict(d: Variant) -> bool:
	if not validate_snapshot(d):
		return false
	deep = float(d.get("deep", 1.0))
	sup = float(d.get("sup", 0.3))
	load = float(d.get("load", 0.0))
	stage = int(d.get("stage", 0))
	dwell = float(d.get("dwell", 0.0))
	rust = float(d.get("rust", 0.0))
	last_deep = float(d.get("last_deep", 0.0))
	last_awkward = float(d.get("last_awkward", -1.0e12))
	last_relief = float(d.get("last_relief", -1.0e12))
	last_thought = float(d.get("last_thought", -1.0e12))
	need = float(d.get("need", 1.0))
	vuln = float(d.get("vuln", 0.0))
	mods = float(d.get("mods", 1.0))
	return true
