extends RefCounted
## SeenStruggle – co z cizí deprese vidí lidé doma a jak na to reagují ((a) jádro, 10. 12. 2026 večer).
##
## Proč: deprese se dosud odehrávala jen „uvnitř“ postavy. Ve skutečnosti ji okolí vidí – ne jako diagnózu,
## ale jako CHOVÁNÍ: člověk přes den leží v posteli, přestane se o sebe starat, pláče, stáhne se. A okolí reaguje
## různě: někdo podrží, někdo řekne „seber se“, většina dělá, že nic nevidí. Odsouzení má reálný a zákeřný následek:
## postava se naučí MASKOVAT – hrát, že je v pohodě. Pak je vidět méně, a tak přichází i méně opory, a hraní stojí
## sílu. Cesta zpátky vede přes přijatou oporu (ne přes „vydržet to“).
##
## Čistá data (HouseholdDynamics.seen, ukládá se). Dopady na postavy dělá SeenStruggleHooks. Jen autorita.
##
## Dvojice „pozorovatel|subjekt“: {"n": jak moc si všiml(a) 0..1 (vyprchává), "t": čas poslední reakce, "last": druh
##   poslední reakce ("" / support / brushed / dismiss / avoid), "c": [opora, odbyto, odsouzení, vyhnutí] počty,
##   "belief": jak moc pozorovatel bere, že „je to opravdu těžké, ne lenost“ 0..1 (začíná 0,5; roste s přijatou
##   oporou, s vlastní zkušeností se nepočítá zde – to je vstup reakce)}.
## Subjekt: {"mask": maskování 0..1}.
##
## Pravidla citlivého obsahu: žádná čísla v UI (soukromé řádky jsou slovní), žádná „optimalizace“ – opora nikoho
## „nevyléčí“ (jen kontakt a úleva přes Depression.on_connection s habituací), odsouzení není hratelná odměna.
## Režim „ztlumeně“: žádné nové odsouzení (→ vyhnutí). „Vypnuto“: modul vůbec neběží (rozhoduje hooks).

const VERSION := 1
const MAX_PAIRS := 256
const MAX_PEOPLE := 64
const MAX_NAME := 64
const DAY := 1440.0
## Viditelné znaky se počítají, jen když je za chováním skutečně skleslost (zátěž deprese nad prahem). Pozorovatel
## příčinu nezná – vidí jen chování; tady jde o to, aby noční směna spaná přes den nebyla „deprese“.
const BURDEN_GATE := 0.3
## Za kolik minut plně viditelných znaků si pozorovatel „všimne“ (n = 1).
const NOTICE_MINUTES := 240.0
## Vyprchání toho, čeho si všiml (τ, minuty) – když znaky zmizí, za pár dní to přestane vnímat.
const NOTICE_TAU := 3.0 * DAY
## Od kolika n pozorovatel reaguje a jak často nejvýš (na dvojici). Dva dny: lidé to nekomentují denně
## (diagnostika 10 dní domácnosti: s jedním dnem ~2 reakce denně – moc).
const REACT_AT := 0.5
const REACT_COOLDOWN := 2.0 * DAY
## Po reakci zůstane část „všimnutí“ (zase si toho všimne dřív, než si toho všiml poprvé).
const AFTER_REACT_N := 0.1
## Maskování: o kolik skryje viditelné znaky (pláč skrýt nejde úplně – proto ne 1,0).
const MASK_HIDE := 0.65
const MASK_DISMISS := 0.25
const MASK_AVOID := 0.04
const MASK_SUPPORT_KEEP := 0.6
const MASK_BRUSHED_KEEP := 0.9
## Denní pozvolné odeznívání maskování bez dalšího odsouzení.
const MASK_DAILY_KEEP := 0.93
const MASK_STRAIN_AT := 0.3
const KINDS := ["support", "brushed", "dismiss", "avoid"]
const LASTS := ["", "support", "brushed", "dismiss", "avoid"]

var pairs := {}
var people := {}
var rng := RandomNumberGenerator.new()
var stats := {}


func _init() -> void:
	rng.seed = 0x5EE57A61
	reset_stats()


func reset_stats() -> void:
	stats = {"noticed": 0, "support": 0, "brushed": 0, "dismiss": 0, "avoid": 0, "masked": 0}


static func _f(v, fallback := 0.0) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return fallback
	var x := float(v)
	return x if is_finite(x) else fallback


static func key(obs: String, subj: String) -> String:
	return obs + "|" + subj


# ------------------------------------------------------------------ znaky

## Viditelné znaky skleslosti 0..1 z CHOVÁNÍ (bez maskování).
## inp: {"burden" 0..1, "day_bed" bool (přes den v posteli / na gauči), "hygiene" 0..100, "crying" bool,
## "withdrawn" bool, "downcast" bool (sklíčený výraz a držení těla – emoce Skleslost, kterou vidí i ostatní)}.
static func raw_signs(inp: Dictionary) -> float:
	var burden := clampf(_f(inp.get("burden", 0.0)), 0.0, 1.0)
	if burden < BURDEN_GATE:
		return 0.0
	var s := 0.0
	if typeof(inp.get("day_bed")) == TYPE_BOOL and bool(inp["day_bed"]):
		s += 0.45
	s += 0.3 * clampf((30.0 - clampf(_f(inp.get("hygiene", 100.0), 100.0), 0.0, 100.0)) / 30.0, 0.0, 1.0)
	if typeof(inp.get("crying")) == TYPE_BOOL and bool(inp["crying"]):
		s += 0.5
	if typeof(inp.get("withdrawn")) == TYPE_BOOL and bool(inp["withdrawn"]):
		s += 0.25
	if typeof(inp.get("downcast")) == TYPE_BOOL and bool(inp["downcast"]):
		s += 0.25
	# Hlubší skleslost je z téhož chování čitelnější (pohled, tempo, hlas) – mírně.
	return clampf(s * (0.8 + 0.4 * clampf((burden - BURDEN_GATE) / 0.5, 0.0, 1.0)), 0.0, 1.0)


## Co je skutečně vidět při daném maskování.
static func visible(raw: float, mask: float) -> float:
	return clampf(_f(raw), 0.0, 1.0) * (1.0 - MASK_HIDE * clampf(_f(mask), 0.0, 1.0))


# ------------------------------------------------------------------ záznamy

func _pair(obs: String, subj: String, create := true):
	var k := key(obs, subj)
	if pairs.has(k):
		return pairs[k]
	if not create or obs == "" or subj == "" or obs == subj or obs.length() > MAX_NAME or subj.length() > MAX_NAME \
			or obs.contains("|") or subj.contains("|"):
		return null
	if pairs.size() >= MAX_PAIRS:
		_prune()
		if pairs.size() >= MAX_PAIRS:
			return null
	pairs[k] = {"n": 0.0, "t": -1.0e9, "last": "", "c": [0, 0, 0, 0], "belief": 0.5}
	return pairs[k]


## Uvolní místo: nejdřív dvojice, které si ničeho nevšimly a nikdy nereagovaly; když to nestačí, i vyprchané
## dvojice s dávnou reakcí (od nejstarší) – jinak by se plná tabulka už nikdy neuvolnila (audit Gemini 10. 12. #2).
func _prune() -> void:
	var ks := pairs.keys()
	ks.sort()
	for k in ks:
		var p: Dictionary = pairs[k]
		if float(p["n"]) < 0.01 and String(p["last"]) == "":
			pairs.erase(k)
	if pairs.size() < MAX_PAIRS:
		return
	var old: Array = []
	for k in pairs:
		if float(pairs[k]["n"]) < 0.01:
			old.append([float(pairs[k]["t"]), String(k)])
	old.sort()
	for e in old:
		if pairs.size() < MAX_PAIRS * 9 / 10:
			break
		pairs.erase(e[1])


## Ponechá jen záznamy postav, které ve světě pořád jsou (odstěhování, smazání, odchod hráče po lhůtě).
func retain(names: Array) -> int:
	var keep := {}
	for n in names:
		keep[String(n)] = true
	var removed := 0
	for k in pairs.keys():
		var parts := String(k).split("|")
		if parts.size() != 2 or not keep.has(parts[0]) or not keep.has(parts[1]):
			pairs.erase(k)
			removed += 1
	for s in people.keys():
		if not keep.has(String(s)):
			people.erase(s)
			removed += 1
	return removed


func pair(obs: String, subj: String) -> Dictionary:
	var p = pairs.get(key(obs, subj), null)
	return p if p != null else {}


func mask_of(subj: String) -> float:
	return float(people.get(subj, {}).get("mask", 0.0))


func _person(subj: String):
	if people.has(subj):
		return people[subj]
	if subj == "" or subj.length() > MAX_NAME or people.size() >= MAX_PEOPLE:
		return null
	people[subj] = {"mask": 0.0}
	return people[subj]


## Pozorovatel `obs` byl `dm` minut poblíž subjektu a viděl znaky `vis` (už po maskování). Vyprchání dřívějšího
## „všimnutí“ dělá fade() – volá se pro subjekt jednou za krok PŘED observe().
## Vrací true, když si tím právě poprvé „všiml“ (n překročilo REACT_AT).
func observe(obs: String, subj: String, vis: float, dm: float) -> bool:
	var m := clampf(_f(dm), 0.0, DAY)
	var v := clampf(_f(vis), 0.0, 1.0)
	var p = _pair(obs, subj, v > 0.0)
	if p == null:
		return false
	var n0 := float(p["n"])
	var n := n0 + v * m / NOTICE_MINUTES
	p["n"] = clampf(n, 0.0, 1.0)
	if n0 < REACT_AT and float(p["n"]) >= REACT_AT:
		stats["noticed"] += 1
		return true
	return false


## Nikdo nic nevidí (subjekt pryč / bez znaků): „všimnutí“ všech pozorovatelů pozvolna vyprchá.
func fade(subj: String, dm: float) -> void:
	var m := clampf(_f(dm), 0.0, 10.0 * DAY)
	if m <= 0.0:
		return
	var suffix := "|" + subj
	for k in pairs:
		if String(k).ends_with(suffix):
			pairs[k]["n"] = float(pairs[k]["n"]) * exp(-m / NOTICE_TAU)


func ready_to_react(obs: String, subj: String, now: float) -> bool:
	var p := pair(obs, subj)
	if p.is_empty() or float(p["n"]) < REACT_AT:
		return false
	var t := float(p["t"])
	return now - t >= REACT_COOLDOWN or now < t


# ------------------------------------------------------------------ reakce

## Pravděpodobnosti reakce pozorovatele. inp: {"rel" −100..100 (pozorovatel → subjekt), "stigma" 0..1 (rys),
## "care" 0..1 (hodnota péče), "stress" 0..100 (pozorovatele), "own" 0..1 (vlastní zkušenost se skleslostí),
## "belief" 0..1, "muted" bool}. Vrací {"support", "dismiss", "avoid"} se součtem 1.
## Zásady: odsouzení není nikdy jisté ani nemožné u „zlého“ člověka; vlastní zkušenost a péče chrání;
## vlastní stres zhoršuje (kdo sám nemá sílu, spíš uhne nebo vyjede).
static func reaction_p(inp: Dictionary) -> Dictionary:
	var rel := clampf(_f(inp.get("rel", 0.0)), -100.0, 100.0)
	var stigma := clampf(_f(inp.get("stigma", 0.0)), 0.0, 1.0)
	var care := clampf(_f(inp.get("care", 0.5), 0.5), 0.0, 1.0)
	var stress := clampf(_f(inp.get("stress", 20.0), 20.0), 0.0, 100.0)
	var own := clampf(_f(inp.get("own", 0.0)), 0.0, 1.0)
	var belief := clampf(_f(inp.get("belief", 0.5), 0.5), 0.0, 1.0)
	var u := 0.3 + rel / 160.0 + 0.3 * own + 0.4 * (belief - 0.5) + 0.5 * (care - 0.5) - 0.9 * stigma \
		- maxf(stress - 50.0, 0.0) / 200.0
	u = clampf(u, 0.05, 0.9)
	var sup := u * 0.85
	var harsh := clampf(0.2 + 0.6 * stigma + maxf(stress - 40.0, 0.0) / 150.0 + maxf(-rel, 0.0) / 200.0 - 0.3 * own, 0.03, 0.8)
	var dis := (1.0 - sup) * harsh
	var avo := 1.0 - sup - dis
	if typeof(inp.get("muted")) == TYPE_BOOL and bool(inp["muted"]):
		avo += dis
		dis = 0.0
	return {"support": sup, "dismiss": dis, "avoid": maxf(avo, 0.0)}


## Přijme subjekt oporu, nebo ji odbude („Dobrý, nic mi není“)? inp: {"rel" subjekt → pozorovatel, "mask", "burden"}.
static func accept_p(inp: Dictionary) -> float:
	var rel := clampf(_f(inp.get("rel", 0.0)), -100.0, 100.0)
	var mask := clampf(_f(inp.get("mask", 0.0)), 0.0, 1.0)
	var burden := clampf(_f(inp.get("burden", 0.0)), 0.0, 1.0)
	return clampf(0.55 + rel / 250.0 - 0.4 * mask - 0.2 * maxf(burden - 0.6, 0.0) / 0.4, 0.15, 0.9)


func roll(p: float) -> bool:
	return rng.randf() < clampf(_f(p), 0.0, 1.0)


## Vybere reakci (hody z vlastního generátoru – deterministické) a zapíše ji. Vrací {"kind", "p"} nebo {} (není co).
## acc_inp: vstup accept_p (subjektova strana) – rozhodne opora × odbytí.
func react(obs: String, subj: String, inp: Dictionary, acc_inp: Dictionary, now: float) -> Dictionary:
	var p = _pair(obs, subj, false)
	if p == null or float(p["n"]) < REACT_AT:
		return {}
	var i2 := inp.duplicate()
	i2["belief"] = float(p["belief"])
	var pr := reaction_p(i2)
	var r := rng.randf()
	var kind := "avoid"
	if r < float(pr["support"]):
		kind = "support"
	elif r < float(pr["support"]) + float(pr["dismiss"]):
		kind = "dismiss"
	if kind == "support":
		var a2 := acc_inp.duplicate()
		a2["mask"] = mask_of(subj)
		if not roll(accept_p(a2)):
			kind = "brushed"
	_record(p, subj, kind, now)
	return {"kind": kind, "p": pr}


## Zapíše reakci (i pro přímé volání z testů / budoucích hráčských akcí).
func record(obs: String, subj: String, kind: String, now: float) -> bool:
	if not kind in KINDS:
		return false
	var p = _pair(obs, subj)
	if p == null:
		return false
	_record(p, subj, kind, now)
	return true


func _record(p: Dictionary, subj: String, kind: String, now: float) -> void:
	p["t"] = now
	p["last"] = kind
	p["n"] = minf(float(p["n"]), AFTER_REACT_N)
	var c: Array = p["c"]
	c[KINDS.find(kind)] = mini(int(c[KINDS.find(kind)]) + 1, 100000)
	stats[kind] += 1
	var who = _person(subj)
	if who == null:
		return
	var m0 := float(who["mask"])
	match kind:
		"support":
			# Přijatá opora: méně důvodu hrát, že je všechno v pohodě; pozorovatel víc věří, že je to opravdu těžké.
			who["mask"] = m0 * MASK_SUPPORT_KEEP
			p["belief"] = clampf(float(p["belief"]) + 0.08, 0.0, 1.0)
		"brushed":
			# I odbytá opora je signál, že se někdo zajímá – maskování trochu povolí (jinak past: maska → odbyde
			# každou oporu → maska zůstává; audit Gemini 10. 12. #5).
			who["mask"] = m0 * MASK_BRUSHED_KEEP
			p["belief"] = clampf(float(p["belief"]) + 0.02, 0.0, 1.0)
		"dismiss":
			who["mask"] = clampf(m0 + MASK_DISMISS, 0.0, 1.0)
		"avoid":
			who["mask"] = clampf(m0 + MASK_AVOID, 0.0, 1.0)
	if m0 < MASK_STRAIN_AT and float(who["mask"]) >= MASK_STRAIN_AT:
		stats["masked"] += 1


## Denní krok: maskování pozvolna odeznívá (bez dalšího odsouzení se člověk časem přestane hlídat).
func daily() -> void:
	for s in people:
		people[s]["mask"] = float(people[s]["mask"]) * MASK_DAILY_KEEP
		if float(people[s]["mask"]) < 0.01:
			people[s]["mask"] = 0.0


## Zapomene osobu (odstěhování, smazání postavy).
func forget(name: String) -> void:
	people.erase(name)
	for k in pairs.keys():
		var parts := String(k).split("|")
		if parts.size() == 2 and (parts[0] == name or parts[1] == name):
			pairs.erase(k)


## Nedávné reakce na subjekt (do `days` dní), seřazené podle pozorovatele: [[pozorovatel, druh], …].
func recent_about(subj: String, now: float, days := 5.0) -> Array:
	var out: Array = []
	var ks := pairs.keys()
	ks.sort()
	for k in ks:
		var parts := String(k).split("|")
		if parts.size() != 2 or parts[1] != subj:
			continue
		var p: Dictionary = pairs[k]
		if String(p["last"]) != "" and now - float(p["t"]) <= days * DAY and now >= float(p["t"]):
			out.append([parts[0], String(p["last"])])
	return out


## Koho pozorovatel vidí, že je na dně (n ≥ REACT_AT): seznam subjektů (seřazený).
func noticed_by(obs: String) -> Array:
	var out: Array = []
	var prefix := obs + "|"
	var ks := pairs.keys()
	ks.sort()
	for k in ks:
		if String(k).begins_with(prefix) and float(pairs[k]["n"]) >= REACT_AT:
			out.append(String(k).substr(prefix.length()))
	return out


# ------------------------------------------------------------------ snímek

func to_dict() -> Dictionary:
	return {"v": VERSION, "pairs": pairs.duplicate(true), "people": people.duplicate(true), "rng": rng.state,
		"stats": stats.duplicate(true)}


static func _name_ok(s) -> bool:
	return typeof(s) == TYPE_STRING and String(s) != "" and String(s).length() <= MAX_NAME and not String(s).contains("|")


static func _num_ok(v, lo: float, hi: float) -> bool:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return false
	var x := float(v)
	return is_finite(x) and x >= lo and x <= hi


## Striktní kontrola uloženého snímku (cizí / poškozený soubor). Prázdný slovník = platný (starší save).
static func validate_snapshot(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	if (d as Dictionary).is_empty():
		return true
	if d.size() != 5 or typeof(d.get("v")) != TYPE_INT or int(d["v"]) != VERSION:
		return false
	if typeof(d.get("pairs")) != TYPE_DICTIONARY or d["pairs"].size() > MAX_PAIRS:
		return false
	if typeof(d.get("people")) != TYPE_DICTIONARY or d["people"].size() > MAX_PEOPLE:
		return false
	if typeof(d.get("rng")) != TYPE_INT or typeof(d.get("stats")) != TYPE_DICTIONARY or d["stats"].size() > 16:
		return false
	for k in d["stats"]:
		if typeof(k) != TYPE_STRING or typeof(d["stats"][k]) != TYPE_INT or int(d["stats"][k]) < 0:
			return false
	for k in d["pairs"]:
		if typeof(k) != TYPE_STRING:
			return false
		var parts := String(k).split("|")
		if parts.size() != 2 or not _name_ok(parts[0]) or not _name_ok(parts[1]) or parts[0] == parts[1]:
			return false
		var p = d["pairs"][k]
		if typeof(p) != TYPE_DICTIONARY or p.size() != 5:
			return false
		if not _num_ok(p.get("n"), 0.0, 1.0) or not _num_ok(p.get("t"), -1.0e12, 1.0e12) \
				or not _num_ok(p.get("belief"), 0.0, 1.0):
			return false
		if typeof(p.get("last")) != TYPE_STRING or not String(p["last"]) in LASTS:
			return false
		var c = p.get("c")
		if typeof(c) != TYPE_ARRAY or c.size() != 4:
			return false
		for x in c:
			if typeof(x) != TYPE_INT or int(x) < 0 or int(x) > 100000:
				return false
	for s in d["people"]:
		if not _name_ok(s):
			return false
		var r = d["people"][s]
		if typeof(r) != TYPE_DICTIONARY or r.size() != 1 or not _num_ok(r.get("mask"), 0.0, 1.0):
			return false
	return true


## Načte snímek; neplatný / budoucí se zahodí (čistý stav). Vrací true, když se něco načetlo.
func from_dict(d: Variant) -> bool:
	pairs = {}
	people = {}
	reset_stats()
	rng.seed = 0x5EE57A61
	if not validate_snapshot(d) or (d as Dictionary).is_empty():
		return false
	for k in d["pairs"]:
		var p: Dictionary = d["pairs"][k]
		var c: Array = []
		for x in p["c"]:
			c.append(int(x))
		pairs[String(k)] = {"n": float(p["n"]), "t": float(p["t"]), "last": String(p["last"]), "c": c,
			"belief": float(p["belief"])}
	for s in d["people"]:
		people[String(s)] = {"mask": float(d["people"][s]["mask"])}
	for k in d["stats"]:
		if stats.has(String(k)):
			stats[String(k)] = int(d["stats"][k])
	rng.state = int(d["rng"])
	return true
