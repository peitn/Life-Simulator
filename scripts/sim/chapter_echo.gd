extends RefCounted
## ChapterEcho – ozvěna uzavřených kapitol života ((g) emergentní příběhy, 13. 12. 2026 večer).
##
## Čistá data bez uzlů, jen na AUTORITĚ (offline / server). Navazuje na LifeChronicle: když se oblouk uzavře do
## kapitoly, minulost se nevypaří – vrací se ve světě třemi cestami:
##   • JIZVA (krize bez řešení) – kdo z domácnosti byl u toho, ví to. Blízcí (vztah ≥ OFFER_REL) můžou nabídnout
##     „chceš si o tom promluvit?“; postava sama může o tom začít mluvit s někým, komu věří. Povedený rozhovor jizvu
##     „zpracovává“ (eased 0..1): v kronice pak návrat téhož problému váží méně – ale nikdy ne jako by se nic
##     nestalo (LifeChronicle.EASED_FLOOR). Odbytý rozhovor bolí a skoro nic nezpracuje.
##   • POVĚST – svědci si příběh nesou dál jako drb (GossipNetwork): jizva jako „pořád to v něm je“, vyřešená krize
##     jako „vyhrabal(a) se z toho“ (kladná pověst). Psychika a identita se jako drb NEŠÍŘÍ nikdy (soukromí;
##     co z psychiky okolí vidí, řeší SeenStruggle, identitu Disclosure).
##   • ZÁZNAM – kdo, kdy, s kým mluvil, kolik nabídek padlo (aby se to nedalo farmit ani otravovat).
## Nic z toho není odměna: rozhovor je jen ulehčení, ne „buff“; nabídky mají strop a odstup.

const VERSION := 1
const THEMES := ["money", "love", "work", "addiction", "mind", "conflict", "law", "identity"]
## Témata, o kterých se mezi lidmi drbe (svědci). Psychika a identita nikdy.
const GOSSIP_KIND := {"money": "past_money", "love": "past_love", "work": "past_work", "addiction": "past_addiction",
	"conflict": "past_conflict", "law": "past_law"}
const COMEBACK_KIND := "comeback"
## Témata, o kterých smí NABÍDKU rozhovoru dát někdo jiný (identitu otevírá jen postava sama).
const OFFERABLE := ["money", "love", "work", "addiction", "mind", "conflict", "law"]
## Témata podmíněná obsahovým nastavením (bez něj se o nich nemluví ani nedrbe).
const THEME_CONTENT := {"mind": "mental_health", "addiction": "addiction"}

const MAX_WOUNDS := 8            # na postavu (nejstarší zpracované jdou první)
const MAX_SUBJECTS := 64
const MAX_LIST := 12             # knowers / talked
const MAX_NAME := 64
const MAX_OFFERS := 3            # nabídek na jednu jizvu
const OFFER_REL := 45.0          # AI nabízí jen blízkým
const OFFER_PAIR_COOLDOWN := 2.0 * 1440.0
const AI_COOLDOWN := 1440.0      # jedna úvaha AI za den (nabídnout / otevřít se)
const TALK_REL_AI := 50.0        # AI se samo otevře jen opravdu blízkému
const TALK_GAIN := 0.34          # zpracování za povedený rozhovor × kvalita
const BRUSH_GAIN := 0.04
const BRUSH_QUALITY := 0.3       # pod tím posluchač „to odbyde“
const NOTICE_SCAR := 0.85        # šance, že člověk z domácnosti o krizi ví
const NOTICE_COMEBACK := 0.6
const DAY := 1440.0

const THEME_LABEL := {"money": "peníze", "love": "láska", "work": "práce", "addiction": "závislost", "mind": "hlava",
	"conflict": "hádky", "law": "průšvih se zákonem", "identity": "kdo jsem"}
## Jak o tom mluví postava sama (soukromé vzpomínky a HUD; nikdy nahlas).
const THEME_ABOUT := {"money": "o tom, co se stalo s penězma", "love": "o tom, co se stalo v lásce",
	"work": "o tom, co se stalo v práci", "addiction": "o tom, jak jsem se do toho zamotal(a)",
	"mind": "o tom, jak mi bylo zle", "conflict": "o těch hádkách", "law": "o tom průšvihu",
	"identity": "o tom, kdo jsem a co mě to stálo"}

var wounds := {}        # jméno → [{id, t, a, b, c, end, eased, offers, talked[], knowers[], last_offer}]
var pair_t := {}        # "nabízející|subjekt" → čas poslední nabídky
var ai_t := {}          # jméno → čas poslední úvahy AI
var stats := {"scars": 0, "comebacks": 0, "offers": 0, "accepted": 0, "declined": 0, "talks": 0, "brushed": 0, "gossip": 0}
var _next := 1
var rng := RandomNumberGenerator.new()


func _init(seed: int = 0xEC40) -> void:
	rng.seed = seed


static func _name_ok(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


static func theme_allowed(theme: String, content: Dictionary) -> bool:
	if not THEMES.has(theme):
		return false
	var c := String(THEME_CONTENT.get(theme, ""))
	return c == "" or bool(content.get(c, false))


func roll(p: float) -> bool:
	return rng.randf() < clampf(p, 0.0, 1.0)


func list_of(name: String) -> Array:
	return wounds.get(name, [])


## Uzavřená kapitola postavy `name` (LifeChronicle.new_day). household = [{name, adult, rel}] – ostatní dospělí doma
## (rel = jejich vztah k subjektu). content = {"mental_health", "addiction"}. Vrací {"wound": {} | jizva,
## "witnesses": [jména], "gossip": druh drbu | ""}. Čte jen data, náhoda z vlastního RNG (uloženého).
func on_closed(name: String, chapter: Dictionary, household: Array, content: Dictionary) -> Dictionary:
	var out := {"wound": {}, "witnesses": [], "gossip": ""}
	if not _name_ok(name) or typeof(chapter) != TYPE_DICTIONARY:
		return out
	var theme := String(chapter.get("t", ""))
	var end := String(chapter.get("end", ""))
	if not THEMES.has(theme) or not end in ["scar", "resolved"]:
		return out
	if end == "resolved" and String(chapter.get("peak", "")) != "crisis":
		return out   # vyřešené „narůstalo to“ nikoho nezajímá; pověst dělá až zvládnutá krize
	var p := NOTICE_SCAR if end == "scar" else NOTICE_COMEBACK
	var knowers: Array = []
	for h in household:
		if typeof(h) != TYPE_DICTIONARY or not _name_ok(h.get("name")) or String(h["name"]) == name or not bool(h.get("adult", false)):
			continue
		if roll(p):
			knowers.append(String(h["name"]))
		if knowers.size() >= MAX_LIST:
			break
	var allowed := theme_allowed(theme, content)
	if end == "scar":
		stats["scars"] = int(stats["scars"]) + 1
		var w := {"id": _next, "t": theme, "a": int(chapter.get("a", 0)), "b": int(chapter.get("b", 0)),
			"c": int(chapter.get("c", 0)), "eased": 0.0, "offers": 0, "talked": [], "knowers": knowers, "last_offer": -1.0e12}
		_next += 1
		var arr: Array = wounds.get(name, [])
		arr.append(w)
		_cap(arr)
		wounds[name] = arr
		_cap_subjects()
		out["wound"] = w
		if allowed and GOSSIP_KIND.has(theme):
			out["gossip"] = String(GOSSIP_KIND[theme])
	else:
		stats["comebacks"] = int(stats["comebacks"]) + 1
		if allowed and GOSSIP_KIND.has(theme):
			out["gossip"] = COMEBACK_KIND
	if String(out["gossip"]) != "":
		out["witnesses"] = knowers
	return out


func _cap(arr: Array) -> void:
	while arr.size() > MAX_WOUNDS:
		# Pryč jde nejdřív nejvíc zpracovaná (při shodě nejstarší) – živé jizvy zůstávají.
		var best := 0
		for i in arr.size():
			if float(arr[i]["eased"]) > float(arr[best]["eased"]):
				best = i
		arr.remove_at(best)


func _cap_subjects() -> void:
	while wounds.size() > MAX_SUBJECTS:
		var ks: Array = wounds.keys()
		ks.sort()
		wounds.erase(ks[0])


## Nejnovější nezpracovaná jizva subjektu, o které ví `knower` ("" = subjekt sám). Jen povolená témata.
func pick(subject: String, knower: String, content: Dictionary) -> Dictionary:
	var arr: Array = wounds.get(subject, [])
	for i in range(arr.size() - 1, -1, -1):
		var w: Dictionary = arr[i]
		if float(w["eased"]) >= 1.0 or not theme_allowed(String(w["t"]), content):
			continue
		if knower != "":
			if not OFFERABLE.has(String(w["t"])) or not (w["knowers"] as Array).has(knower) and not (w["talked"] as Array).has(knower):
				continue
		return w
	return {}


func find(subject: String, wid: int) -> Dictionary:
	for w in wounds.get(subject, []):
		if int(w["id"]) == wid:
			return w
	return {}


## Kolik je zpracované to nejhorší z tématu (pro LifeChronicle.eased): průměr přes jizvy tématu.
func eased_of(subject: String, theme: String) -> float:
	var s := 0.0
	var n := 0
	for w in wounds.get(subject, []):
		if String(w["t"]) == theme:
			s += clampf(float(w["eased"]), 0.0, 1.0)
			n += 1
	return s / n if n > 0 else 0.0


# ------------------------------------------------------------------ příkazy

## Proč `offerer` teď nemůže nabídnout rozhovor `subject`u ("" = může). ages = {"a": věk nabízejícího, "b": subjektu}.
func offer_block(offerer: String, subject: String, now: float, content: Dictionary, ages: Dictionary) -> String:
	if offerer == subject:
		return "self"
	if int(ages.get("a", 18)) < 18 or int(ages.get("b", 18)) < 18:
		return "minor"
	var w := pick(subject, offerer, content)
	if w.is_empty():
		return "no_wound"
	if int(w["offers"]) >= MAX_OFFERS:
		return "too_many"
	var last := float(pair_t.get(offerer + "|" + subject, -1.0e12))
	if now - last < OFFER_PAIR_COOLDOWN and now >= last:
		return "cooldown"
	return ""


## Proč `subject` teď nemůže začít mluvit o své jizvě s `listener`em ("" = může).
func talk_block(subject: String, listener: String, content: Dictionary, ages: Dictionary) -> String:
	if subject == listener:
		return "self"
	if int(ages.get("a", 18)) < 18 or int(ages.get("b", 18)) < 18:
		return "minor"
	if pick(subject, "", content).is_empty():
		return "no_wound"
	return ""


static func block_text(code: String) -> String:
	match code:
		"self":
			return "Tohle nejde se sebou."
		"minor":
			return "Tohle nejde."
		"no_wound":
			return "Není teď o čem mluvit."
		"too_many":
			return "Už to nabízel(a) víckrát. Teď je to na druhém."
		"cooldown":
			return "Nedávno to nabízel(a). Nech tomu čas."
		"busy":
			return "Teď na to není chvíle."
		"silenced":
			return "Tomuhle člověku to znovu neřeknu. Minule to dopadlo špatně."
	return "Tohle teď nejde."


## Šance, že subjekt nabídku přijme. inp: rel (subjekt → nabízející, −100..100), fear (strach ze stigmatu 0..1),
## barrier (bariéra deprese 0..1), open (otevřenost 0..1), theme (téma), silence (srážka za naučené mlčení vůči
## nabízejícímu 0..0,45 – LearnedSilence.accept_penalty; chybí = 0).
static func accept_p(inp: Dictionary) -> float:
	var p := 0.35 + clampf(_f(inp, "rel", 0.0), -100.0, 100.0) / 200.0 + 0.2 * (clampf(_f(inp, "open", 0.5), 0.0, 1.0) - 0.5)
	p -= 0.3 * clampf(_f(inp, "barrier", 0.0), 0.0, 1.0)
	if String(inp.get("theme", "")) in ["mind", "addiction"]:
		p -= 0.3 * clampf(_f(inp, "fear", 0.0), 0.0, 1.0)
	p -= clampf(_f(inp, "silence", 0.0), 0.0, 0.45)
	return clampf(p, 0.05, 0.9)


## Číslo ze vstupu; chybějící, nečíselné nebo NaN/∞ = výchozí hodnota.
static func _f(inp: Dictionary, key: String, def: float) -> float:
	var v = inp.get(key, def)
	if not (typeof(v) in [TYPE_FLOAT, TYPE_INT]) or not is_finite(float(v)):
		return def
	return float(v)


## Kvalita naslouchání (0..1). inp: rel (posluchač → subjekt), care (hodnota péče 0..1), stigma (0..1), theme.
static func listen_quality(inp: Dictionary) -> float:
	var q := 0.35 + clampf(_f(inp, "rel", 0.0), -100.0, 100.0) / 150.0 + 0.3 * (clampf(_f(inp, "care", 0.5), 0.0, 1.0) - 0.5)
	if String(inp.get("theme", "")) in ["mind", "addiction"]:
		q -= 0.35 * clampf(_f(inp, "stigma", 0.0), 0.0, 1.0)
	return clampf(q, 0.0, 1.0)


## Zapíše nabídku (přijatou i odmítnutou). Vrací jizvu (nebo {}).
func note_offer(offerer: String, subject: String, wid: int, accepted: bool, now: float) -> Dictionary:
	var w := find(subject, wid)
	if w.is_empty():
		return {}
	w["offers"] = mini(int(w["offers"]) + 1, 99)
	w["last_offer"] = now
	pair_t[offerer + "|" + subject] = now
	_trim_pairs()
	stats["offers"] = int(stats["offers"]) + 1
	if accepted:
		stats["accepted"] = int(stats["accepted"]) + 1
	else:
		stats["declined"] = int(stats["declined"]) + 1
	return w


func _trim_pairs() -> void:
	if pair_t.size() <= 256:
		return
	var ks: Array = pair_t.keys()
	ks.sort_custom(func(x, y): return float(pair_t[x]) < float(pair_t[y]))
	for i in ks.size() - 256:
		pair_t.erase(ks[i])


## Rozhovor o jizvě. quality 0..1 (listen_quality). Vrací {"gain", "eased", "brushed", "first_talk", "now_known"}.
## Posluchač se tím o jizvě DOZVÍ (svěřené – drb z toho nevzniká; vyzrazení svěřeného tu není).
func talk(subject: String, listener: String, wid: int, quality: float) -> Dictionary:
	var w := find(subject, wid)
	if w.is_empty() or not _name_ok(listener):
		return {}
	var q := clampf(quality if is_finite(quality) else 0.0, 0.0, 1.0)
	var brushed := q < BRUSH_QUALITY
	var talked: Array = w["talked"]
	var first := talked.is_empty()
	# Stejnému člověku podruhé už to tolik nedá (klesající výnos), jinému ano.
	var again := talked.has(listener)
	var gain := BRUSH_GAIN if brushed else TALK_GAIN * q * (0.5 if again else 1.0)
	w["eased"] = snappedf(clampf(float(w["eased"]) + gain, 0.0, 1.0), 0.0001)
	if not brushed and not again and talked.size() < MAX_LIST:
		talked.append(listener)
	var known: Array = w["knowers"]
	var now_known := not known.has(listener)
	if now_known and known.size() < MAX_LIST:
		known.append(listener)
	stats["brushed" if brushed else "talks"] = int(stats["brushed" if brushed else "talks"]) + 1
	return {"gain": gain, "eased": float(w["eased"]), "brushed": brushed, "first_talk": first and not brushed,
		"now_known": now_known, "theme": String(w["t"])}


## AI smí dnes uvažovat? (jedna úvaha za AI_COOLDOWN; zapíše čas).
func ai_gate(name: String, now: float) -> bool:
	var last := float(ai_t.get(name, -1.0e12))
	if now - last < AI_COOLDOWN and now >= last:
		return false
	ai_t[name] = now
	if ai_t.size() > MAX_SUBJECTS * 2:
		var ks: Array = ai_t.keys()
		ks.sort_custom(func(x, y): return float(ai_t[x]) < float(ai_t[y]))
		ai_t.erase(ks[0])
	return true


# ------------------------------------------------------------------ soukromé řádky (jen vlastník)

## Věty pro HUD vlastníka (bez čísel). namef: jméno → křestní jméno. Rodové tvary „(a)“ doplní adaptér.
func private_lines(name: String, content: Dictionary, namef: Callable) -> PackedStringArray:
	var out := PackedStringArray()
	for w in wounds.get(name, []):
		if not theme_allowed(String(w["t"]), content):
			continue
		var head := "Jizva – %s (den %d–%d)" % [String(THEME_LABEL[w["t"]]), int(w["a"]), int(w["b"])]
		var e := float(w["eased"])
		var talked: PackedStringArray = []
		for n in w["talked"]:
			talked.append(String(namef.call(String(n))))
		if e >= 1.0:
			out.append(head + ": bolí to míň. Umím o tom mluvit.")
		elif talked.is_empty():
			out.append(head + ": pořád to ve mně je. Pořádně jsem o tom s nikým nemluvil(a).")
		else:
			out.append(head + ": mluvil(a) jsem o tom s: %s. Je to o kus lehčí." % ", ".join(talked))
	return out


# ------------------------------------------------------------------ uložení

func to_dict() -> Dictionary:
	return {"v": VERSION, "wounds": wounds.duplicate(true), "pair_t": pair_t.duplicate(), "ai_t": ai_t.duplicate(),
		"stats": stats.duplicate(), "next": _next, "rng": str(rng.state)}


static func _int_ok(v, lo: int, hi: int) -> bool:
	if typeof(v) == TYPE_FLOAT:
		if not is_finite(v) or v != floorf(v):
			return false
	elif typeof(v) != TYPE_INT:
		return false
	return int(v) >= lo and int(v) <= hi


static func _num_ok(v, lo: float, hi: float) -> bool:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return false
	return is_finite(float(v)) and float(v) >= lo and float(v) <= hi


static func _keys_exact(d, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _names_ok(a) -> bool:
	if typeof(a) != TYPE_ARRAY or a.size() > MAX_LIST:
		return false
	for n in a:
		if not _name_ok(n):
			return false
	return true


## Striktní kontrola snímku. "" = v pořádku, jinak důvod.
static func validate_snapshot(d) -> String:
	if not _keys_exact(d, ["v", "wounds", "pair_t", "ai_t", "stats", "next", "rng"]):
		return "klíče"
	if not _int_ok(d["v"], VERSION, VERSION):
		return "verze"
	if typeof(d["wounds"]) != TYPE_DICTIONARY or d["wounds"].size() > MAX_SUBJECTS:
		return "jizvy"
	for n in d["wounds"]:
		var arr = d["wounds"][n]
		if not _name_ok(n) or typeof(arr) != TYPE_ARRAY or arr.size() > MAX_WOUNDS:
			return "jizvy: subjekt"
		for w in arr:
			if not _keys_exact(w, ["id", "t", "a", "b", "c", "eased", "offers", "talked", "knowers", "last_offer"]):
				return "jizva: klíče"
			if typeof(w["t"]) != TYPE_STRING or not THEMES.has(w["t"]):
				return "jizva: téma"
			if not _int_ok(w["id"], 1, 1 << 40) or not _int_ok(w["a"], 0, 1000000) or not _int_ok(w["b"], 0, 1000000) \
					or not _int_ok(w["c"], 0, 1000000) or int(w["b"]) < int(w["a"]) or not _int_ok(w["offers"], 0, 99):
				return "jizva: čísla"
			if not _num_ok(w["eased"], 0.0, 1.0) or not _num_ok(w["last_offer"], -1.0e13, 1.0e12):
				return "jizva: stav"
			if not _names_ok(w["talked"]) or not _names_ok(w["knowers"]):
				return "jizva: lidé"
	for key in ["pair_t", "ai_t"]:
		if typeof(d[key]) != TYPE_DICTIONARY or d[key].size() > 512:
			return key
		for k in d[key]:
			if typeof(k) != TYPE_STRING or String(k).length() > MAX_NAME * 2 + 1 or not _num_ok(d[key][k], -1.0e13, 1.0e12):
				return key + ": záznam"
	if typeof(d["stats"]) != TYPE_DICTIONARY or d["stats"].size() > 16:
		return "statistika"
	for k in d["stats"]:
		if typeof(k) != TYPE_STRING or not _int_ok(d["stats"][k], 0, 1 << 40):
			return "statistika: záznam"
	if not _int_ok(d["next"], 1, 1 << 40) or typeof(d["rng"]) != TYPE_STRING or not String(d["rng"]).is_valid_int():
		return "čítač"
	return ""


## Obnova; neplatný nebo budoucí snímek nic nezmění a vrátí false. Prázdný slovník = starší save → čistý stav.
func from_dict(d) -> bool:
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		wounds = {}
		pair_t = {}
		ai_t = {}
		for k in stats.keys():
			stats[k] = 0
		_next = 1
		return true
	if validate_snapshot(d) != "":
		return false
	wounds = {}
	for n in d["wounds"]:
		var arr: Array = []
		for w in d["wounds"][n]:
			var talked: Array = []
			for x in w["talked"]:
				talked.append(String(x))
			var knowers: Array = []
			for x in w["knowers"]:
				knowers.append(String(x))
			arr.append({"id": int(w["id"]), "t": String(w["t"]), "a": int(w["a"]), "b": int(w["b"]), "c": int(w["c"]),
				"eased": float(w["eased"]), "offers": int(w["offers"]), "talked": talked, "knowers": knowers,
				"last_offer": float(w["last_offer"])})
		wounds[String(n)] = arr
	pair_t = {}
	for k in d["pair_t"]:
		pair_t[String(k)] = float(d["pair_t"][k])
	ai_t = {}
	for k in d["ai_t"]:
		ai_t[String(k)] = float(d["ai_t"][k])
	for k in stats.keys():
		stats[k] = int(d["stats"].get(k, 0))
	_next = int(d["next"])
	rng.state = int(String(d["rng"]))
	return true
