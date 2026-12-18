extends RefCounted
## LearnedSilence – naučené mlčení po odbytí ((g)/(a), 14. 12. 2026 večer).
##
## Čistá data bez uzlů, jen na AUTORITĚ (offline / server). Když se postava otevře a druhý ji odbyde (rozhovor
## o jizvě z ChapterEcho, „Svěřit se“ s odbytím), naučí se příště mlčet. Ne jako trest ani „debuff“, ale jako
## realistický obranný vzorec:
##   • vůči TOMU člověku (by) – nejsilnější, nejdéle trvá („tomuhle už to neřeknu“);
##   • k TÉMATU (th) – „o penězích/o hlavě se nemluví“;
##   • OBECNĚ (g) – „stejně to nikoho nezajímá“; skokově víc, když odbylo víc různých lidí v krátké době.
## Hodnoty 0..1 se ukládají jako {v, t} (hodnota v čase poslední změny) a líně exponenciálně slábnou (čas nemaže,
## ale tlumí). Výpočet je deterministický a nezávislý na tom, kdy se na hodnotu kdo podívá.
##
## Cesta ven není nikdy uzavřená: povedený rozhovor s kýmkoli (korektivní zkušenost) tlumí obecné mlčení a téma;
## povedený rozhovor / přijatá omluva od toho, kdo odbyl, tlumí mlčení vůči němu; terapie tlumí obecné mlčení
## a témata. Nic z toho se nedá „farmit“ – hojení je multiplikativní, nikdy pod nulu, a mlčení nic neodměňuje.

const VERSION := 1
const THEMES := ["money", "love", "work", "addiction", "mind", "conflict", "law", "identity"]
const THEME_CONTENT := {"mind": "mental_health", "addiction": "addiction"}

const DAY := 1440.0
const TAU_BY := 90.0 * DAY      # mlčení vůči člověku slábne nejpomaleji
const TAU_TH := 60.0 * DAY
const TAU_G := 45.0 * DAY
const GAIN_BY := 0.5
const GAIN_TH := 0.3
const GAIN_G := 0.12
const GAIN_G_SPREAD := 0.12      # navíc, když odbyl už druhý (další) různý člověk v okně SPREAD_WINDOW
const SPREAD_WINDOW := 30.0 * DAY
const BLOCK := 0.8               # od této hodnoty mlčení vůči člověku hráč ani AI o jizvě s ním nezačne mluvit
const SHOW := 0.3                # od této hodnoty se mlčení ukáže v soukromém HUD
const PRUNE := 0.02
const HEAL_Q := 0.6              # povedený rozhovor (kvalita ≥) hojí
const MAX_SUBJECTS := 64
const MAX_BY := 12
const MAX_RECENT := 8
const MAX_NAME := 64
const SENS_MIN := 0.5
const SENS_MAX := 1.5

## jméno → {"g": {v,t}, "th": {téma: {v,t}}, "by": {jméno: {v,t}}, "recent": [{n, t}], "n": počet odbytí}
var subjects := {}
var stats := {"learned": 0, "healed": 0, "apology": 0, "therapy": 0}


static func _name_ok(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


static func theme_allowed(theme: String, content: Dictionary) -> bool:
	if not THEMES.has(theme):
		return false
	var c := String(THEME_CONTENT.get(theme, ""))
	return c == "" or bool(content.get(c, false))


static func _fin(x: float, def: float = 0.0) -> float:
	return x if is_finite(x) else def


## Hodnota záznamu {v, t} v čase now (nikdy víc než uložená; čas „pozpátku“ = uložená).
static func eff(e, now: float, tau: float) -> float:
	if typeof(e) != TYPE_DICTIONARY:
		return 0.0
	var v := clampf(_fin(float(e.get("v", 0.0))), 0.0, 1.0)
	var dt := maxf(0.0, _fin(now) - _fin(float(e.get("t", 0.0))))
	return v * exp(-dt / tau)


func _subj(name: String) -> Dictionary:
	if not subjects.has(name):
		_cap_subjects(MAX_SUBJECTS - 1)   # místo uvolnit PŘEDEM – nový subjekt se nesmí hned sám vyhodit
		subjects[name] = {"g": {"v": 0.0, "t": 0.0}, "th": {}, "by": {}, "recent": [], "n": 0}
	return subjects.get(name, {})


func _cap_subjects(limit: int = MAX_SUBJECTS) -> void:
	while subjects.size() > limit:
		# Pryč jde subjekt s nejslabším obecným mlčením (při shodě abecedně první) – deterministicky.
		var ks: Array = subjects.keys()
		ks.sort()
		var worst = ks[0]
		var wv := 2.0
		for k in ks:
			var v := float(subjects[k]["g"]["v"])
			if v < wv:
				wv = v
				worst = k
		subjects.erase(worst)


static func _put(e: Dictionary, v: float, now: float) -> void:
	e["v"] = snappedf(clampf(_fin(v), 0.0, 1.0), 0.0001)
	e["t"] = _fin(now)


# ------------------------------------------------------------------ čtení

func general(name: String, now: float) -> float:
	var s = subjects.get(name)
	return eff(s["g"], now, TAU_G) if s != null else 0.0


func toward(name: String, listener: String, now: float) -> float:
	var s = subjects.get(name)
	return eff(s["by"].get(listener), now, TAU_BY) if s != null else 0.0


func theme_of(name: String, theme: String, now: float) -> float:
	var s = subjects.get(name)
	return eff(s["th"].get(theme), now, TAU_TH) if s != null else 0.0


## Souhrnná zdrženlivost otevřít se `listener`ovi o tématu `theme` ("" = obecně, třeba svěření). 0..1.
func reluctance(name: String, listener: String, theme: String, now: float) -> float:
	var by := toward(name, listener, now) if listener != "" else 0.0
	var th := theme_of(name, theme, now) if theme != "" else 0.0
	var g := general(name, now)
	return clampf(1.0 - (1.0 - by) * (1.0 - 0.7 * th) * (1.0 - 0.5 * g), 0.0, 1.0)


## Vůči tomuhle člověku už o tom mluvit nebudu (zúžená volba hráče i AI)?
func blocked(name: String, listener: String, now: float) -> bool:
	return toward(name, listener, now) >= BLOCK


## Váha cíle pro AI (svěřit se / otevřít se): 1 − 0,85 × zdrženlivost, nikdy pod 0,15 (nikdy zákaz).
func target_weight(name: String, listener: String, theme: String, now: float) -> float:
	return clampf(1.0 - 0.85 * reluctance(name, listener, theme, now), 0.15, 1.0)


## Kolik ubrat z pravděpodobnosti přijetí nabídky rozhovoru od `offerer`a (0..0,45).
func accept_penalty(name: String, offerer: String, theme: String, now: float) -> float:
	return 0.45 * reluctance(name, offerer, theme, now)


# ------------------------------------------------------------------ učení a hojení

## Citlivost na odbytí (0,5..1,5): emocionalita (HEXACO 0..1) a bariéra deprese (0..1). Neplatné vstupy = střed.
static func sensitivity(emotionality: float, barrier: float) -> float:
	var e := clampf(_fin(emotionality, 0.5), 0.0, 1.0)
	var b := clampf(_fin(barrier, 0.0), 0.0, 1.0)
	return clampf(0.75 + 0.5 * e + 0.25 * b, SENS_MIN, SENS_MAX)


## `name` se otevřel(a) a `listener` to odbyl(a). theme "" = bez tématu (svěření). Vrací {"by", "th", "g", "spread",
## "newly_blocked"} (hodnoty po učení) nebo {} pro neplatný vstup.
func learn(name: String, listener: String, theme: String, sens: float, now: float) -> Dictionary:
	if not _name_ok(name) or not _name_ok(listener) or name == listener or not is_finite(now):
		return {}
	if theme != "" and not THEMES.has(theme):
		theme = ""
	var k := clampf(_fin(sens, 1.0), SENS_MIN, SENS_MAX)
	var s := _subj(name)
	if s.is_empty():
		return {}
	var was_blocked := blocked(name, listener, now)
	# Vůči člověku.
	var by_d: Dictionary = s["by"]
	var b0 := toward(name, listener, now)
	if not by_d.has(listener):
		by_d[listener] = {"v": 0.0, "t": now}
	_put(by_d[listener], b0 + GAIN_BY * k * (1.0 - b0), now)
	_cap_dict(by_d, now, TAU_BY, MAX_BY)
	# K tématu.
	var th_v := 0.0
	if theme != "":
		var th_d: Dictionary = s["th"]
		var t0 := theme_of(name, theme, now)
		if not th_d.has(theme):
			th_d[theme] = {"v": 0.0, "t": now}
		_put(th_d[theme], t0 + GAIN_TH * k * (1.0 - t0), now)
		th_v = float(th_d[theme]["v"])
	# Obecně: rozšíření, když odbyl další RŮZNÝ člověk v okně.
	var recent: Array = s["recent"]
	var spread := false
	for r in recent:
		if String(r["n"]) != listener and now - float(r["t"]) <= SPREAD_WINDOW and now >= float(r["t"]):
			spread = true
			break
	recent.append({"n": listener, "t": now})
	while recent.size() > MAX_RECENT:
		recent.remove_at(0)
	var g0 := general(name, now)
	var gain := GAIN_G + (GAIN_G_SPREAD if spread else 0.0)
	_put(s["g"], g0 + gain * k * (1.0 - g0), now)
	s["n"] = mini(int(s["n"]) + 1, 1 << 30)
	stats["learned"] = int(stats["learned"]) + 1
	var now_blocked := blocked(name, listener, now)
	return {"by": float(by_d[listener]["v"]), "th": th_v, "g": float(s["g"]["v"]), "spread": spread,
		"newly_blocked": now_blocked and not was_blocked}


## Povedený rozhovor (kvalita q ≥ HEAL_Q) s `listener`em: korektivní zkušenost. Tlumí obecné mlčení a téma; s tím,
## kdo dřív odbyl, i mlčení vůči němu. sens (0,5..1,5) = citlivost: kdo odbytí cítí silněji, cítí silněji i to,
## že ho někdo vyslechl (audit Gemini 14. 12. večer #5 – citlivost není jen zranitelnost). Vrací, o kolik kleslo
## obecné mlčení (pro testy), nebo −1 bez účinku.
func heal(name: String, listener: String, theme: String, q: float, now: float, sens: float = 1.0) -> float:
	var qq := clampf(_fin(q), 0.0, 1.0)
	var s = subjects.get(name)
	if s == null or qq < HEAL_Q or not is_finite(now):
		return -1.0
	var hs := clampf(_fin(sens, 1.0), SENS_MIN, SENS_MAX)
	var g0 := general(name, now)
	_put(s["g"], g0 * (1.0 - 0.35 * qq * hs), now)
	if theme != "" and (s["th"] as Dictionary).has(theme):
		_put(s["th"][theme], theme_of(name, theme, now) * (1.0 - 0.45 * qq * hs), now)
	if (s["by"] as Dictionary).has(listener):
		_put(s["by"][listener], toward(name, listener, now) * (1.0 - 0.6 * qq * hs), now)
	_prune(name, now)
	stats["healed"] = int(stats["healed"]) + 1
	return g0 - general(name, now)


## Omluva od toho, kdo odbyl (accepted = přijatá, jinak „uvidíme“). Vrací true, když bylo co tlumit.
func apology(name: String, brusher: String, accepted: bool, now: float) -> bool:
	var s = subjects.get(name)
	if s == null or not (s["by"] as Dictionary).has(brusher) or not is_finite(now):
		return false
	_put(s["by"][brusher], toward(name, brusher, now) * (0.4 if accepted else 0.75), now)
	_prune(name, now)
	stats["apology"] = int(stats["apology"]) + 1
	return true


## Terapeutické sezení s účinkem e (0..1.2): bezpečný prostor tlumí obecné mlčení a témata; mlčení vůči konkrétním
## lidem jen mírně (×(1 − 0,1e) – terapie pomáhá situaci přehodnotit, ale vztah se řeší s tím člověkem; audit
## Gemini 14. 12. večer #1: hráč tak má i vlastní cestu, nejen čekání na omluvu).
func therapy(name: String, e: float, now: float) -> bool:
	var s = subjects.get(name)
	var ee := clampf(_fin(e), 0.0, 1.2)
	if s == null or ee <= 0.0 or not is_finite(now):
		return false
	_put(s["g"], general(name, now) * (1.0 - 0.3 * minf(ee, 1.0)), now)
	for th in s["th"]:
		_put(s["th"][th], theme_of(name, String(th), now) * (1.0 - 0.2 * minf(ee, 1.0)), now)
	for k in s["by"]:
		_put(s["by"][k], toward(name, String(k), now) * (1.0 - 0.1 * minf(ee, 1.0)), now)
	_prune(name, now)
	stats["therapy"] = int(stats["therapy"]) + 1
	return true


func _cap_dict(d: Dictionary, now: float, tau: float, cap: int) -> void:
	while d.size() > cap:
		var ks: Array = d.keys()
		ks.sort()
		var worst = ks[0]
		var wv := 2.0
		for k in ks:
			var v := eff(d[k], now, tau)
			if v < wv:
				wv = v
				worst = k
		d.erase(worst)


## Vyhodí vybledlé záznamy; subjekt bez čehokoli živého zmizí.
func _prune(name: String, now: float) -> void:
	var s = subjects.get(name)
	if s == null:
		return
	for key in ["by", "th"]:
		var d: Dictionary = s[key]
		for k in d.keys():
			if eff(d[k], now, TAU_BY if key == "by" else TAU_TH) < PRUNE:
				d.erase(k)
	var recent: Array = s["recent"]
	for i in range(recent.size() - 1, -1, -1):
		if now - float(recent[i]["t"]) > SPREAD_WINDOW:
			recent.remove_at(i)
	if general(name, now) < PRUNE and (s["by"] as Dictionary).is_empty() and (s["th"] as Dictionary).is_empty() \
			and recent.is_empty():
		subjects.erase(name)


# ------------------------------------------------------------------ soukromé řádky (jen vlastník, bez čísel)

## namef: jméno → křestní jméno; genf: (jméno, text s „(a)“) → text v rodě TOHO člověka. Vlastní rod doplní adaptér.
func private_lines(name: String, now: float, content: Dictionary, namef: Callable, genf: Callable) -> PackedStringArray:
	var out := PackedStringArray()
	var s = subjects.get(name)
	if s == null:
		return out
	var ks: Array = (s["by"] as Dictionary).keys()
	ks.sort()
	for k in ks:
		var v := toward(name, String(k), now)
		if v < SHOW:
			continue
		var fn := String(namef.call(String(k)))
		if v >= BLOCK:
			out.append("Mlčení: s %s o tom mluvit nebudu. Minule to odbyl%s. Ledaže by se něco změnilo." % [fn,
				String(genf.call(String(k), "(a)"))])
		else:
			out.append("Mlčení: před %s si to radši nechávám pro sebe. Minule to odbyl%s." % [fn,
				String(genf.call(String(k), "(a)"))])
	var tks: Array = (s["th"] as Dictionary).keys()
	tks.sort()
	for th in tks:
		if theme_of(name, String(th), now) < SHOW or not theme_allowed(String(th), content):
			continue
		out.append("Mlčení: o tom (%s) se radši nemluví." % String(THEME_LABEL.get(th, th)))
	if general(name, now) >= SHOW:
		out.append("Myšlenka: „Stejně to nikoho nezajímá.“ Přišla, když jsem narazil(a). Nemusí mít pravdu.")
	return out


const THEME_LABEL := {"money": "peníze", "love": "láska", "work": "práce", "addiction": "závislost", "mind": "hlava",
	"conflict": "hádky", "law": "průšvih se zákonem", "identity": "kdo jsem"}


# ------------------------------------------------------------------ uložení

func to_dict() -> Dictionary:
	return {"v": VERSION, "subjects": subjects.duplicate(true), "stats": stats.duplicate()}


static func _num_ok(v, lo: float, hi: float) -> bool:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return false
	return is_finite(float(v)) and float(v) >= lo and float(v) <= hi


static func _int_ok(v, lo: int, hi: int) -> bool:
	if typeof(v) == TYPE_FLOAT:
		if not is_finite(v) or v != floorf(v):
			return false
	elif typeof(v) != TYPE_INT:
		return false
	return int(v) >= lo and int(v) <= hi


static func _keys_exact(d, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _entry_ok(e) -> bool:
	return _keys_exact(e, ["v", "t"]) and _num_ok(e["v"], 0.0, 1.0) and _num_ok(e["t"], -1.0e13, 1.0e12)


## Striktní kontrola snímku. "" = v pořádku, jinak důvod.
static func validate_snapshot(d) -> String:
	if not _keys_exact(d, ["v", "subjects", "stats"]):
		return "klíče"
	if not _int_ok(d["v"], VERSION, VERSION):
		return "verze"
	if typeof(d["subjects"]) != TYPE_DICTIONARY or d["subjects"].size() > MAX_SUBJECTS:
		return "subjekty"
	for n in d["subjects"]:
		var s = d["subjects"][n]
		if not _name_ok(n) or not _keys_exact(s, ["g", "th", "by", "recent", "n"]):
			return "subjekt"
		if not _entry_ok(s["g"]) or not _int_ok(s["n"], 0, 1 << 30):
			return "subjekt: obecně"
		if typeof(s["th"]) != TYPE_DICTIONARY or s["th"].size() > THEMES.size():
			return "subjekt: témata"
		for th in s["th"]:
			if typeof(th) != TYPE_STRING or not THEMES.has(th) or not _entry_ok(s["th"][th]):
				return "subjekt: téma"
		if typeof(s["by"]) != TYPE_DICTIONARY or s["by"].size() > MAX_BY:
			return "subjekt: lidé"
		for k in s["by"]:
			if not _name_ok(k) or k == n or not _entry_ok(s["by"][k]):
				return "subjekt: člověk"
		if typeof(s["recent"]) != TYPE_ARRAY or s["recent"].size() > MAX_RECENT:
			return "subjekt: nedávno"
		for r in s["recent"]:
			if not _keys_exact(r, ["n", "t"]) or not _name_ok(r["n"]) or not _num_ok(r["t"], -1.0e13, 1.0e12):
				return "subjekt: nedávno záznam"
	if typeof(d["stats"]) != TYPE_DICTIONARY or d["stats"].size() > 16:
		return "statistika"
	for k in d["stats"]:
		if typeof(k) != TYPE_STRING or not _int_ok(d["stats"][k], 0, 1 << 40):
			return "statistika: záznam"
	return ""


## Obnova; neplatný nebo budoucí snímek nic nezmění a vrátí false. Prázdný slovník = starší save → čistý stav.
func from_dict(d) -> bool:
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		subjects = {}
		for k in stats.keys():
			stats[k] = 0
		return true
	if validate_snapshot(d) != "":
		return false
	subjects = {}
	for n in d["subjects"]:
		var s = d["subjects"][n]
		var th := {}
		for k in s["th"]:
			th[String(k)] = {"v": float(s["th"][k]["v"]), "t": float(s["th"][k]["t"])}
		var by := {}
		for k in s["by"]:
			by[String(k)] = {"v": float(s["by"][k]["v"]), "t": float(s["by"][k]["t"])}
		var recent: Array = []
		for r in s["recent"]:
			recent.append({"n": String(r["n"]), "t": float(r["t"])})
		subjects[String(n)] = {"g": {"v": float(s["g"]["v"]), "t": float(s["g"]["t"])}, "th": th, "by": by,
			"recent": recent, "n": int(s["n"])}
	for k in stats.keys():
		stats[k] = int(d["stats"].get(k, 0))
	return true
