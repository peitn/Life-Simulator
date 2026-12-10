extends RefCounted
## Disclosure – „kdo co ví“: coming out jako volitelný proces ((c), 8. 12. 2026; ROADMAP (c) Worldview B,
## ChatGPT #89–91). Čistá data v HouseholdDynamics.disclosure; dopady na postavy dělá DisclosureHooks.
##
## Fasety (co postava může, ale nemusí říct) se ODVOZUJÍ z identity postavy, nikdy z těla, jména ani hlasu:
##   * "orientation" – asexualita, aromantičnost, nebo (u skupiny muži/ženy) přitažlivost k vlastní skupině
##     či k nebinárním lidem,
##   * "gender" – genderová identita ve skupině „nebinární“ (nebinární, genderfluidní, agender, jiné).
## Binární trans identitu schéma postavy zatím nevyjadřuje (otevřená otázka v ROADMAP) – nic se nedomýšlí.
##
## Graf znalostí: subjekt → faseta → posluchač → {t, via, r, due, n}. "via": self (řekl/a to sám/sama),
## rumor (vyzradil to někdo jiný), seed (věděl/a to už před začátkem hry). "r" = reakce posluchače: accept,
## time („potřebuju to vstřebat“ – později se usadí), reject (odmítnutí – může časem změknout), heard (postava
## jiného hráče v MP: AI za hráče nerozhoduje, jen zaznamená, že to slyšela). Otevřeně žijící subjekt
## ("open") je pro všechny „venku“ – skrývání ani vyzrazení se ho netýká.
##
## Odmítnutí NENÍ nevyhnutelné: vyžaduje kombinaci jistého tradičního postoje, stigmatu a slabého vztahu.
## Blízcí lidé bez takových postojů reagují téměř vždy přijetím – radost a úleva jsou stejně skutečné jako bolest.
## Vlastní generátor náhody (ukládá se) – nespotřebovává náhodu postav, takže starší kalibrované běhy se nemění.
##
## Nastavení obsahu „Předsudky kvůli identitě“ (GameSettings.prejudice, 10. 12. 2026; Grok #676, otázka #675) se
## předává jako inputs["prejudice"] / parametr `mode`:
##   * "full"  – vše výše (odmítnutí, vyzrazení),
##   * "muted" – žádné nové odmítnutí: jeho váha připadne na „potřebuju čas“, které se vždy usadí v přijetí; dřívější
##               odmítnutí měkne snáz; vyzrazení poloviční (hooks: zátěž skrývání poloviční),
##   * "off"   – okolí přijímá; nevyřešené „čas“/„odmítnutí“ se při nejbližším denním kroku usadí v přijetí;
##               nikdo nic nevyzrazuje (hooks: skrývání nezatěžuje).
## Výchozí (bez klíče / neplatná hodnota) = "full" – stejné chování a stejná spotřeba náhody jako dřív.

const VERSION := 1
const FACETS := ["orientation", "gender"]
const FACET_LABEL := {"orientation": "svou orientaci", "gender": "svou genderovou identitu"}
const FACET_SHORT := {"orientation": "orientace", "gender": "genderová identita"}
const REACTIONS := ["accept", "time", "reject", "heard"]
const VIAS := ["self", "rumor", "seed"]
const MAX_PEOPLE := 64
const MAX_KNOWERS := 64
const MAX_NAME := 160
const DAY := 1440.0
## AI zvažuje coming out nejvýš jednou za tolik minut (hráč kdykoli).
const AI_COOLDOWN := 3.0 * DAY
## „Potřebuju čas“ se usadí za 2–10 dní; odmítnutí se znovu zváží za 14–40 dní (nejvýš SOFTEN_MAX krát).
const TIME_MIN := 2.0 * DAY
const TIME_MAX := 10.0 * DAY
const SOFTEN_MIN := 14.0 * DAY
const SOFTEN_MAX_T := 40.0 * DAY
const SOFTEN_MAX := 4
## Výchozí stav (seed): podíl postav, které už žijí otevřeně; blízcí (vztah ≥ SEED_REL) vědí s pravděpodobností.
const OPEN_SHARE := 0.4
const SEED_REL := 50.0
const SEED_P := 0.6
## Vyzrazení: základní denní pravděpodobnost na dvojici (kdo ví → kdo neví).
const OUTING_BASE := 0.02
## Režimy nastavení „Předsudky kvůli identitě“ (shodné s GameSettings.PREJ_MODES; test hlídá shodu).
const PREJUDICE_MODES := ["full", "muted", "off"]
## Ztlumený režim: odmítnutí, které už padlo, se při novém zvážení zmírní aspoň s touto pravděpodobností.
const MUTED_SOFTEN_P := 0.5

var people := {}
var rng := RandomNumberGenerator.new()
var stats := {}


func _init() -> void:
	rng.seed = 0x0D15C105
	reset_stats()


func reset_stats() -> void:
	stats = {"come_out": 0, "accept": 0, "time": 0, "reject": 0, "heard": 0, "outed": 0, "settled": 0, "softened": 0}


# ------------------------------------------------------------------ fasety

## Profil: {"group": Romance skupina ("muzi"/"zeny"/"nebinarni"/""), "attracted": Array, "asexual": bool,
## "aromantic": bool}. Vrací fasety v pořadí FACETS.
static func facets_of(p: Dictionary) -> Array:
	var out: Array = []
	var group := String(p.get("group", "")) if typeof(p.get("group", "")) == TYPE_STRING else ""
	var att := {}
	var raw = p.get("attracted", [])
	if typeof(raw) == TYPE_ARRAY:
		for x in raw:
			if typeof(x) == TYPE_STRING:
				att[String(x)] = true
	var orient: bool = (typeof(p.get("asexual")) == TYPE_BOOL and bool(p["asexual"])) \
		or (typeof(p.get("aromantic")) == TYPE_BOOL and bool(p["aromantic"]))
	if group == "muzi":
		orient = orient or att.has("muzi") or att.has("nebinarni")
	elif group == "zeny":
		orient = orient or att.has("zeny") or att.has("nebinarni")
	if orient:
		out.append("orientation")
	if group == "nebinarni":
		out.append("gender")
	return out


static func facet_text(facets: Array) -> String:
	var parts: PackedStringArray = []
	for f in FACETS:
		if facets.has(f):
			parts.append(String(FACET_SHORT[f]))
	return " a ".join(parts)


func rec(subject: String) -> Dictionary:
	return people.get(subject, {})


func _rec(subject: String, create: bool) -> Dictionary:
	if people.has(subject):
		return people[subject]
	if not create or subject == "" or subject.length() > MAX_NAME or people.size() >= MAX_PEOPLE:
		return {}
	var r := {"open": {}, "known": {}, "ai_t": -1.0e12, "strain": 0.0, "outed": {}}
	people[subject] = r
	return r


## Výchozí stav fasety (jednou, při prvním setkání): otevřeně / kdo z blízkých ví. `household`: pole
## {"name", "rel" (subjekt → ten člověk), "partner": bool}. Nová faseta (úprava postavy) se nasadí zvlášť.
func ensure(subject: String, facets: Array, household: Array, now: float) -> void:
	if facets.is_empty():
		return
	var r := _rec(subject, true)
	if r.is_empty():
		return
	for f in facets:
		if not FACETS.has(f) or r["known"].has(f):
			continue
		r["known"][f] = {}
		r["open"][f] = rng.randf() < OPEN_SHARE
		if bool(r["open"][f]):
			continue
		for h in household:
			var who := String(h.get("name", ""))
			if who == "" or who == subject:
				continue
			var know := bool(h.get("partner", false))
			if not know and float(h.get("rel", 0.0)) >= SEED_REL:
				know = rng.randf() < SEED_P
			if know:
				_set_known(r, f, who, "seed", "accept", now)


func _set_known(r: Dictionary, f: String, who: String, via: String, reaction: String, now: float, due := -1.0) -> void:
	var m: Dictionary = r["known"].get(f, {})
	if not m.has(who) and m.size() >= MAX_KNOWERS:
		return
	m[who] = {"t": now, "via": via, "r": reaction, "due": due, "n": 0}
	r["known"][f] = m


func is_open(subject: String, f: String) -> bool:
	return bool(rec(subject).get("open", {}).get(f, false))


func knows(subject: String, f: String, who: String) -> bool:
	var r := rec(subject)
	if r.is_empty():
		return false
	return bool(r["open"].get(f, false)) or r["known"].get(f, {}).has(who)


func reaction(subject: String, f: String, who: String) -> String:
	var e = rec(subject).get("known", {}).get(f, {}).get(who, null)
	return String(e["r"]) if typeof(e) == TYPE_DICTIONARY else ""


## Fasety, o kterých `who` ještě neví (a subjekt nežije otevřeně).
func unknown_facets(subject: String, facets: Array, who: String) -> Array:
	var out: Array = []
	for f in facets:
		if FACETS.has(f) and not knows(subject, f, who):
			out.append(f)
	return out


## Proč teď `subject` nemůže říct `who`, kdo je ("" = může). ctx: {"age_a", "age_b", "facets"}.
func command_block(subject: String, who: String, ctx: Dictionary) -> String:
	if subject == "" or who == "" or subject == who:
		return "self"
	if int(ctx.get("age_a", 0)) < 18 or int(ctx.get("age_b", 0)) < 18:
		return "minor"
	var facets: Array = ctx.get("facets", [])
	if facets.is_empty():
		return "no_facet"
	if unknown_facets(subject, facets, who).is_empty():
		return "already"
	return ""


static func block_text(code: String) -> String:
	return {"self": "Tohle nejde.", "minor": "Tohle nejde.",
		"no_facet": "Tady není nic, co by bylo potřeba říkat.",
		"already": "Tohle už ví.", "busy": "Teď na to není vhodná chvíle – není tu nebo spí."}.get(code, "Tohle teď nejde.")


# ------------------------------------------------------------------ reakce

## Pravděpodobnosti reakce posluchače. inputs: rel (posluchač → subjekt, −100..100), trad (tradiční postoj ×
## jistota, 0..1), stigma (rys, 0..~0,5), care (hodnota péče 0..1), prejudice (režim nastavení, výchozí "full").
## Pure – testovatelné.
static func reaction_p(inputs: Dictionary) -> Dictionary:
	var mode := prej_mode(inputs.get("prejudice", "full"))
	if mode == "off":
		return {"accept": 1.0, "time": 0.0, "reject": 0.0}
	var rel := _f(inputs.get("rel", 0.0), -100.0, 100.0, 0.0)
	var trad := _f(inputs.get("trad", 0.0), 0.0, 1.0, 0.0)
	var stigma := _f(inputs.get("stigma", 0.0), 0.0, 1.0, 0.0)
	var care := _f(inputs.get("care", 0.5), 0.0, 1.0, 0.5)
	var reject := clampf(0.02 + 0.45 * trad + 0.35 * stigma - maxf(rel, 0.0) / 250.0 + maxf(-rel, 0.0) / 200.0
		- 0.1 * (care - 0.5), 0.01, 0.6)
	var time := clampf(0.12 + 0.25 * trad + 0.1 * (1.0 - care) - maxf(rel, 0.0) / 400.0, 0.03, 0.45)
	if mode == "muted":
		# Bez odmítnutí: kdo by odmítl, potřebuje čas (a ten se usadí v přijetí – viz settle).
		time = minf(time + reject, 0.6)
		reject = 0.0
	var accept := maxf(1.0 - reject - time, 0.1)
	var s := accept + reject + time
	return {"accept": accept / s, "time": time / s, "reject": reject / s}


## Bezpečný režim předsudků: jen přesný řetězec z PREJUDICE_MODES, jinak "full".
static func prej_mode(v: Variant) -> String:
	if typeof(v) != TYPE_STRING or not PREJUDICE_MODES.has(String(v)):
		return "full"
	return String(v)


static func _f(v: Variant, lo: float, hi: float, dflt: float) -> float:
	if typeof(v) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(v)):
		return dflt
	return clampf(float(v), lo, hi)


func _roll_reaction(inputs: Dictionary) -> String:
	var p := reaction_p(inputs)
	var x := rng.randf()
	if x < float(p["accept"]):
		return "accept"
	if x < float(p["accept"]) + float(p["time"]):
		return "time"
	return "reject"


## Coming out: `subject` řekne `who` o fasetách `facets` (jen těch, o kterých neví). `player_owned` = posluchač je
## postava jiného hráče (reakce "heard"). Vrací {"outcome", "facets", "p"} nebo {} (nic k řečení / limit).
func come_out(subject: String, who: String, facets: Array, inputs: Dictionary, now: float, player_owned := false) -> Dictionary:
	var fs := unknown_facets(subject, facets, who)
	if fs.is_empty() or subject == who or who == "" or who.length() > MAX_NAME:
		return {}
	var r := _rec(subject, true)
	if r.is_empty():
		return {}
	var outcome := "heard" if player_owned else _roll_reaction(inputs)
	var due := -1.0
	if outcome == "time":
		due = now + rng.randf_range(TIME_MIN, TIME_MAX)
	elif outcome == "reject":
		due = now + rng.randf_range(SOFTEN_MIN, SOFTEN_MAX_T)
	for f in fs:
		_set_known(r, f, who, "self", outcome, now, due)
	stats["come_out"] += 1
	stats[outcome] += 1
	return {"outcome": outcome, "facets": fs, "p": reaction_p(inputs)}


## Vyzrazení: `knower` řekne `who` o fasetě subjektu bez jeho svolení. Reakce `who` se hodí stejně jako u
## coming outu (posluchač nebyl u toho, ale postoj má svůj). Vrací {"outcome", "facet"} nebo {}.
func out_by(subject: String, f: String, knower: String, who: String, inputs: Dictionary, now: float, player_owned := false) -> Dictionary:
	if is_open(subject, f) or knows(subject, f, who) or not knows(subject, f, knower) or who == subject or knower == subject:
		return {}
	var r := _rec(subject, false)
	if r.is_empty():
		return {}
	var outcome := "heard" if player_owned else _roll_reaction(inputs)
	var due := -1.0
	if outcome == "time":
		due = now + rng.randf_range(TIME_MIN, TIME_MAX)
	elif outcome == "reject":
		due = now + rng.randf_range(SOFTEN_MIN, SOFTEN_MAX_T)
	_set_known(r, f, who, "rumor", outcome, now, due)
	if r["outed"].size() < MAX_KNOWERS or r["outed"].has(knower):
		r["outed"][knower] = now
	stats["outed"] += 1
	return {"outcome": outcome, "facet": f}


## Denní pravděpodobnost, že `knower` řekne dál (bez svolení). inputs: loyalty, honesty (0..1), rel (knower →
## subjekt), rejected (knower sám reagoval odmítnutím), prejudice (režim: off = nikdy, muted = poloviční).
static func outing_p(inputs: Dictionary) -> float:
	var mode := prej_mode(inputs.get("prejudice", "full"))
	if mode == "off":
		return 0.0
	var loyalty := _f(inputs.get("loyalty", 0.5), 0.0, 1.0, 0.5)
	var rel := _f(inputs.get("rel", 0.0), -100.0, 100.0, 0.0)
	var p := OUTING_BASE * (1.6 - loyalty) * (1.0 + maxf(-rel, 0.0) / 40.0) * (1.0 - maxf(rel, 0.0) / 140.0)
	if typeof(inputs.get("rejected")) == TYPE_BOOL and bool(inputs["rejected"]):
		p *= 2.0
	if mode == "muted":
		p *= 0.5
	return clampf(p, 0.0, 0.15)


func roll(p: float) -> bool:
	return rng.randf() < clampf(p, 0.0, 1.0)


## Záznamy „time“/„reject“, kterým uplynula lhůta: [[subjekt, faseta, posluchač, reakce], …] (seřazeno – deterministické).
## all = true: všechny nevyřešené „time“/„reject“ bez ohledu na lhůtu (i trvalá odmítnutí) – režim předsudků "off".
func due_entries(now: float, all := false) -> Array:
	var out: Array = []
	var subs := people.keys()
	subs.sort()
	for s in subs:
		for f in FACETS:
			var m: Dictionary = people[s]["known"].get(f, {})
			var ws := m.keys()
			ws.sort()
			for w in ws:
				var e: Dictionary = m[w]
				if String(e["r"]) in ["time", "reject"] and (all or (float(e["due"]) >= 0.0 and now >= float(e["due"]))):
					out.append([String(s), f, String(w), String(e["r"])])
	return out


## Usazení „potřebuju čas“ (přijetí s pravděpodobností podle vztahu) nebo nové zvážení odmítnutí (změkne / zůstane).
## mode = režim předsudků: "muted" → „čas“ se vždy usadí v přijetí, odmítnutí měkne aspoň s MUTED_SOFTEN_P;
## "off" → obojí rovnou přijetí (bez hodu). Vrací novou reakci ("accept" / "reject" / "" = beze změny, další lhůta).
func settle(subject: String, f: String, who: String, rel: float, now: float, mode := "full") -> String:
	var e = rec(subject).get("known", {}).get(f, {}).get(who, null)
	if typeof(e) != TYPE_DICTIONARY:
		return ""
	var r0 := String(e["r"])
	if not r0 in ["time", "reject"]:
		return ""
	var pm := prej_mode(mode)
	if pm == "off" or (pm == "muted" and r0 == "time"):
		e["r"] = "accept"
		e["due"] = -1.0
		stats["settled" if r0 == "time" else "softened"] += 1
		return "accept"
	var relf := _f(rel, -100.0, 100.0, 0.0)
	if r0 == "time":
		var p := clampf(0.72 + relf / 400.0, 0.4, 0.95)
		e["r"] = "accept" if rng.randf() < p else "reject"
		e["due"] = -1.0 if String(e["r"]) == "accept" else now + rng.randf_range(SOFTEN_MIN, SOFTEN_MAX_T)
		stats["settled"] += 1
		return String(e["r"])
	if r0 == "reject":
		e["n"] = int(e["n"]) + 1
		var p2 := clampf(0.22 + maxf(relf, 0.0) / 200.0 - 0.04 * float(e["n"]), 0.03, 0.6)
		if pm == "muted":
			p2 = maxf(p2, MUTED_SOFTEN_P)
		if rng.randf() < p2:
			e["r"] = "accept"
			e["due"] = -1.0
			stats["softened"] += 1
			return "accept"
		e["due"] = -1.0 if int(e["n"]) >= SOFTEN_MAX else now + rng.randf_range(SOFTEN_MIN, SOFTEN_MAX_T)
	return ""


## Zátěž skrývání: přiblížení k cíli (podíl blízkých doma, kteří o něčem neví) časovou konstantou ~1 den.
func update_strain(subject: String, target: float, dm: float) -> float:
	var r := _rec(subject, false)
	if r.is_empty() or dm <= 0.0 or not is_finite(dm):
		return float(r.get("strain", 0.0))
	var k := 1.0 - exp(-minf(dm, 10.0 * DAY) / DAY)
	r["strain"] = clampf(float(r["strain"]) + (clampf(target, 0.0, 1.0) - float(r["strain"])) * k, 0.0, 1.0)
	return float(r["strain"])


# ------------------------------------------------------------------ HUD (soukromé, jen autorita → vlastník)

## Řádky pro subjekt: kdo ví a jak reagoval; „otevřeně“ u otevřených faset.
func private_lines(subject: String, facets: Array, first_name: Callable) -> PackedStringArray:
	var out: PackedStringArray = []
	var r := rec(subject)
	if r.is_empty():
		return out
	for f in FACETS:
		if not facets.has(f) or not r["known"].has(f):
			continue
		if bool(r["open"].get(f, false)):
			out.append("Coming out (%s): žiju otevřeně" % FACET_SHORT[f])
			continue
		var m: Dictionary = r["known"][f]
		var parts: PackedStringArray = []
		var ws := m.keys()
		ws.sort()
		for w in ws:
			var tag: String = {"accept": "", "time": " – potřebuje čas", "reject": " – odmítl(a)", "heard": " – vyslechl(a)"}.get(String(m[w]["r"]), "")
			parts.append(String(first_name.call(String(w))) + tag)
		out.append("Coming out (%s): %s" % [FACET_SHORT[f], ("ví: " + ", ".join(parts)) if not parts.is_empty() else "nikdo neví"])
	if float(r["strain"]) >= 0.4:
		out.append("Skrývání doma je těžké (%d %%)" % int(round(float(r["strain"]) * 100.0)))
	return out


## Co `who` ví o druhých (soukromé pro vlastníka `who`).
func known_about_lines(who: String, first_name: Callable) -> PackedStringArray:
	var out: PackedStringArray = []
	var subs := people.keys()
	subs.sort()
	for s in subs:
		if s == who:
			continue
		var fs: Array = []
		for f in FACETS:
			var e = people[s]["known"].get(f, {}).get(who, null)
			if typeof(e) == TYPE_DICTIONARY and String(e["via"]) != "seed":
				fs.append(f)
		if not fs.is_empty():
			out.append("Svěřil(a) se mi / vím o: %s (%s)" % [String(first_name.call(String(s))), facet_text(fs)])
	return out


# ------------------------------------------------------------------ snímek (striktní)

func to_dict() -> Dictionary:
	return {"v": VERSION, "people": people.duplicate(true), "rng": rng.state, "stats": stats.duplicate(true)}


static func validate_snapshot(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.is_empty():
		return typeof(d) == TYPE_DICTIONARY
	if typeof(d.get("v")) != TYPE_INT or int(d["v"]) != VERSION:
		return false
	if typeof(d.get("people")) != TYPE_DICTIONARY or d["people"].size() > MAX_PEOPLE:
		return false
	if typeof(d.get("rng")) != TYPE_INT or typeof(d.get("stats")) != TYPE_DICTIONARY:
		return false
	for k in d["stats"]:
		if typeof(k) != TYPE_STRING or typeof(d["stats"][k]) != TYPE_INT or int(d["stats"][k]) < 0:
			return false
	for s in d["people"]:
		if typeof(s) != TYPE_STRING or String(s) == "" or String(s).length() > MAX_NAME:
			return false
		var r = d["people"][s]
		if typeof(r) != TYPE_DICTIONARY or r.size() != 5:
			return false
		for key in ["open", "known", "outed"]:
			if typeof(r.get(key)) != TYPE_DICTIONARY:
				return false
		if not _finite(r.get("ai_t")) or not _finite(r.get("strain")) or float(r["strain"]) < 0.0 or float(r["strain"]) > 1.0:
			return false
		for f in r["open"]:
			if not FACETS.has(f) or typeof(r["open"][f]) != TYPE_BOOL:
				return false
		if r["outed"].size() > MAX_KNOWERS:
			return false
		for w in r["outed"]:
			if typeof(w) != TYPE_STRING or String(w).length() > MAX_NAME or not _finite(r["outed"][w]):
				return false
		for f in r["known"]:
			if not FACETS.has(f) or typeof(r["known"][f]) != TYPE_DICTIONARY or r["known"][f].size() > MAX_KNOWERS:
				return false
			for w in r["known"][f]:
				var e = r["known"][f][w]
				if typeof(w) != TYPE_STRING or String(w) == "" or String(w).length() > MAX_NAME or String(w) == String(s):
					return false
				if typeof(e) != TYPE_DICTIONARY or e.size() != 5:
					return false
				if not _finite(e.get("t")) or not _finite(e.get("due")) or typeof(e.get("n")) != TYPE_INT \
						or int(e["n"]) < 0 or int(e["n"]) > SOFTEN_MAX:
					return false
				if typeof(e.get("via")) != TYPE_STRING or not VIAS.has(String(e["via"])):
					return false
				if typeof(e.get("r")) != TYPE_STRING or not REACTIONS.has(String(e["r"])):
					return false
	return true


static func _finite(v: Variant) -> bool:
	return typeof(v) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v))


## Načtení: prázdné / neplatné / budoucí verze → čistý stav (fasety se znovu nasadí). Vrací true při úspěchu.
func from_dict(d: Variant) -> bool:
	people = {}
	reset_stats()
	rng.seed = 0x0D15C105
	if not validate_snapshot(d) or (d as Dictionary).is_empty():
		return false
	for s in d["people"]:
		var r: Dictionary = d["people"][s]
		var known := {}
		for f in r["known"]:
			var m := {}
			for w in r["known"][f]:
				var e: Dictionary = r["known"][f][w]
				m[String(w)] = {"t": float(e["t"]), "via": String(e["via"]), "r": String(e["r"]), "due": float(e["due"]), "n": int(e["n"])}
			known[String(f)] = m
		var outed := {}
		for w in r["outed"]:
			outed[String(w)] = float(r["outed"][w])
		var open := {}
		for f in r["open"]:
			open[String(f)] = bool(r["open"][f])
		people[String(s)] = {"open": open, "known": known, "ai_t": float(r["ai_t"]), "strain": float(r["strain"]), "outed": outed}
	for k in d["stats"]:
		stats[String(k)] = int(d["stats"][k])
	rng.state = int(d["rng"])
	return true
