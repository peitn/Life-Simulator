extends RefCounted
## (a) Vlastní místa a zvyky („moje postel“, „moje místo na gauči“).
##
## Model: každá postava si na předmětech, které opakovaně používá, buduje ZVYK (familiarity 0..1) – roste
## s minutami používání (nasycuje se) a bez používání pomalu vyhasíná. Kdo má na předmětu jasně nejsilnější
## zvyk (≥ CLAIM_AT a o CLAIM_MARGIN víc než kdokoli jiný, kdo není jeho partner/ka), ten ho bere jako SVŮJ;
## partner/ka (romance: dating/partners) ho sdílí. Nic se nepřiděluje ručně – vlastnictví vzniká z chování.
##
## Dopady (aplikuje TerritoryHooks):
##   • AI dává přednost svým věcem a cizí postel bere jen nerada (nikdy zákaz, kritické potřeby ≥ 0,85);
##   • spánek v cizí posteli (nebo mimo vlastní) je o kus horší („první noc jinde“);
##   • když si někdo lehne do cizí postele (ne partner/ka), majitel to buď uvidí hned, nebo pozná při
##     příštím uléhání (do DISCOVER_WINDOW) → stížnost přes HouseholdDynamics.apply_friction („moje postel“),
##     s pochopením, když to dotyčný/á neměl/a kam jinam (vyčerpání, vlastní postel obsazená);
##   • kdo dlouho nemá vlastní postel a spí na gauči / na zemi, cítí, že „tu nemá ani vlastní postel“.
##
## Čistá data bez uzlů (testovatelné); jména postav = sim_name, klíč předmětu = object_key().
## Autorita (server/offline) – na klienty jde jen soukromý řádek vlastníkovi (net_detail).

const VERSION := 1
## Teritoriální předměty: label = jak o tom postava mluví; intrude = může se do toho někdo „vetřít“;
## other_w = jak nerada AI použije cizí; habit_tau = minuty používání pro zvyk ~63 %.
const TAGS := {
	"bed": {"label": "postel", "intrude": true, "other_w": 0.45, "habit_tau": 1200.0},
	"sofa": {"label": "místo na gauči", "intrude": false, "other_w": 0.85, "habit_tau": 900.0},
}
## Akce, kterými se do postele „vleze“ (spánek, zdřímnutí, schovat se pod peřinu).
const LIE_IDS := ["sleep", "nap", "hide"]
## Noci „bez vlastní postele“.
const ROUGH_IDS := ["sleep_sofa", "sleep_floor"]
const FORGET_TAU := 20160.0  # 14 dní bez použití → zvyk na ~37 %
const CLAIM_AT := 0.45
const CLAIM_MARGIN := 0.12
const PARTNER_SHARE_AT := 0.2  # partner/ka sdílí postel, i když v ní spal/a méně
const PRUNE_BELOW := 0.002  # pod krokem jedné desetiminutovky (0,008) – jinak by se nový zvyk hned smazal
const OWN_WEIGHT := 1.2
const CRITICAL_FLOOR := 0.85
const FOREIGN_SLEEP := 0.9
const DISCOVER_WINDOW := 1440.0
const ROUGH_DAYS := 3
const ROUGH_AT := 2
const RECENT_DAYS := 3.0
const MAX_SIMS := 32
const MAX_KEYS_PER_SIM := 16
const MAX_PENDING := 32
const MAX_NAME := 64
const MAX_KEY := 48
const MAX_TEXT := 160

## sim_name -> {object_key: familiarity}
var fam := {}
## Nepoznané vniknutí: [{"owner", "intruder", "key", "t", "excuse"}]
var pending: Array = []
## sim_name -> [dny, kdy spal/a na gauči / na zemi] (posledních ROUGH_DAYS dní)
var rough := {}
## sim_name -> {"text": už vyskloňovaná věta, "t": čas} – poslední vniknutí, kvůli kterému se majitel naštval
var recent := {}
var stats := {}
## Cache pořadí zvyků na předmětu (key -> [[jméno, zvyk], …] sestupně, při shodě podle jména). Neukládá se;
## zneplatní ho každá změna zvyků (use / decay / forget_sim / from_dict). AI se ptá mnohokrát za krok domácnosti.
var _rank_cache := {}


func _init() -> void:
	reset_stats()


func reset_stats() -> void:
	stats = {"intrusions": 0, "witnessed": 0, "discovered": 0, "excused": 0, "shrugged": 0, "complaints": 0,
		"rootless": 0, "displaced": 0}


# ---------------------------------------------------------------- klíče

## Stabilní klíč předmětu: tag + uid z LotGrid (koupené), jinak pozice v decimetrech (výchozí nábytek).
## Přesunutý výchozí kus = nové místo, nový zvyk (to tak v životě chodí).
static func object_key(obj) -> String:
	if obj == null or not is_instance_valid(obj):
		return ""
	var tag_v = obj.get("object_tag")
	if typeof(tag_v) != TYPE_STRING or not TAGS.has(String(tag_v)):
		return ""
	var uid := int(obj.get("lot_uid")) if obj.get("lot_uid") != null else 0
	if uid > 0:
		return "%s#u%d" % [tag_v, uid]
	# Mimo strom nejde globální pozici spolehlivě určit – lokální by dala jiný klíč pro tentýž kus (audit Gemini 12. 12.).
	if not obj.is_inside_tree():
		return ""
	var p: Vector3 = obj.global_position
	return "%s#d%d,%d" % [tag_v, roundi(p.x * 10.0), roundi(p.z * 10.0)]


static func tag_of(key: String) -> String:
	var i := key.find("#")
	return key.substr(0, i) if i > 0 else ""


static func valid_key(key) -> bool:
	if typeof(key) != TYPE_STRING:
		return false
	var k := String(key)
	if k.length() < 4 or k.length() > MAX_KEY or not TAGS.has(tag_of(k)):
		return false
	var rest := k.substr(k.find("#") + 1)
	if rest.begins_with("u"):
		return rest.substr(1).is_valid_int() and int(rest.substr(1)) > 0
	if rest.begins_with("d"):
		var xy := rest.substr(1).split(",")
		return xy.size() == 2 and xy[0].is_valid_int() and xy[1].is_valid_int()
	return false


static func label_of(key: String) -> String:
	return String(TAGS.get(tag_of(key), {}).get("label", ""))


static func _valid_name(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


# ---------------------------------------------------------------- zvyk

func familiarity(sim: String, key: String) -> float:
	return float((fam.get(sim, {}) as Dictionary).get(key, 0.0))


## Postava `sim` používala předmět `key` `minutes` minut.
func use(sim: String, key: String, minutes: float) -> void:
	if not _valid_name(sim) or not valid_key(key) or minutes <= 0.0 or not is_finite(minutes):
		return
	if not fam.has(sim):
		if fam.size() >= MAX_SIMS:
			return
		fam[sim] = {}
	var m: Dictionary = fam[sim]
	if not m.has(key) and m.size() >= MAX_KEYS_PER_SIM:
		_drop_weakest(m)
	var tau := float(TAGS[tag_of(key)]["habit_tau"])
	var f := float(m.get(key, 0.0))
	m[key] = clampf(f + (1.0 - f) * (1.0 - exp(-minutes / tau)), 0.0, 1.0)
	_rank_cache.erase(key)  # změnil se jen tento předmět


static func _drop_weakest(m: Dictionary) -> void:
	var worst := ""
	var wv := 2.0
	var ks: Array = m.keys()
	ks.sort()
	for k in ks:
		if float(m[k]) < wv:
			wv = float(m[k])
			worst = k
	if worst != "":
		m.erase(worst)


## Vyhasínání zvyků (volá se každý krok domácnosti).
func decay(minutes: float) -> void:
	if minutes <= 0.0 or not is_finite(minutes):
		return
	var k := exp(-minutes / FORGET_TAU)
	_rank_cache.clear()
	for s in fam.keys():
		var m: Dictionary = fam[s]
		for key in m.keys():
			var v := float(m[key]) * k
			if v < PRUNE_BELOW:
				m.erase(key)
			else:
				m[key] = v
		if m.is_empty():
			fam.erase(s)


## Zapomene postavu (odešla z domácnosti / smazaná).
func forget_sim(sim: String) -> void:
	fam.erase(sim)
	_rank_cache.clear()
	rough.erase(sim)
	recent.erase(sim)
	var keep: Array = []
	for r in pending:
		if r["owner"] != sim and r["intruder"] != sim:
			keep.append(r)
	pending = keep


# ---------------------------------------------------------------- vlastnictví

## Kdo předmět používá, sestupně podle zvyku (při shodě podle jména – deterministicky). Z cache.
func _rank(key: String) -> Array:
	if _rank_cache.has(key):
		return _rank_cache[key]
	var r: Array = []
	for n in fam:
		var v := float(fam[n].get(key, 0.0))
		if v > 0.0:
			r.append([String(n), v])
	r.sort_custom(func(x, y): return float(x[1]) > float(y[1]) or (float(x[1]) == float(y[1]) and String(x[0]) < String(y[0])))
	_rank_cache[key] = r
	return r


## Kdo předmět bere jako svůj: [hlavní majitel, případně partner/ka]. partner_of: Callable(String) -> String.
func owners(key: String, partner_of: Callable) -> Array:
	var r := _rank(key)
	if r.is_empty() or float(r[0][1]) < CLAIM_AT:
		return []
	var top := String(r[0][0])
	var tv := float(r[0][1])
	var partner := String(partner_of.call(top)) if partner_of.is_valid() else ""
	# Nárok musí být jasný vůči každému, kdo NENÍ partner/ka – jinak je to sporné místo (nikoho).
	# Pořadí je sestupné → stačí první, kdo není top ani partner/ka.
	for i in range(1, r.size()):
		var n := String(r[i][0])
		if n == partner:
			continue
		if tv - float(r[i][1]) < CLAIM_MARGIN:
			return []
		break
	var out := [top]
	if partner != "" and familiarity(partner, key) >= PARTNER_SHARE_AT:
		out.append(partner)
	return out


func is_owner(sim: String, key: String, partner_of: Callable) -> bool:
	return owners(key, partner_of).has(sim)


## Klíče, které `sim` bere jako své (seřazené, deterministicky). Majitel/ka i partner/ka mají na předmětu
## vlastní zvyk (≥ PARTNER_SHARE_AT), takže stačí projít předměty té postavy.
func owned_by(sim: String, partner_of: Callable, tag := "") -> Array:
	var out: Array = []
	var ks: Array = []
	for key in fam.get(sim, {}):
		if tag == "" or tag_of(key) == tag:
			ks.append(key)
	ks.sort()
	for key in ks:
		if is_owner(sim, key, partner_of):
			out.append(key)
	return out


## Váha předmětu pro AI: svůj ×OWN_WEIGHT, cizí ×other_w (kritická potřeba ≥ CRITICAL_FLOOR), ničí 1,0.
func object_weight(sim: String, key: String, partner_of: Callable, critical: bool) -> float:
	if not valid_key(key):
		return 1.0
	var o := owners(key, partner_of)
	if o.is_empty():
		return 1.0
	if o.has(sim):
		return OWN_WEIGHT
	var w := float(TAGS[tag_of(key)]["other_w"])
	return maxf(w, CRITICAL_FLOOR) if critical else w


## Kvalita spánku na předmětu: cizí postel, nebo postel jiná než vlastní → FOREIGN_SLEEP.
func sleep_mult(sim: String, key: String, partner_of: Callable) -> float:
	if tag_of(key) != "bed":
		return 1.0
	var o := owners(key, partner_of)
	if o.has(sim):
		return 1.0
	if not o.is_empty():
		return FOREIGN_SLEEP
	return FOREIGN_SLEEP if not owned_by(sim, partner_of, "bed").is_empty() else 1.0


# ---------------------------------------------------------------- vniknutí

## `intruder` si lehl/a do `key`. Vrací majitele, do jejichž místa vlezl/a (ne sebe, ne partnera/ku),
## a pro každého založí nepoznané vniknutí (pozná ho při příštím uléhání, nebo ho uvidí hned).
func on_intrusion(intruder: String, key: String, t: float, partner_of: Callable, excuse: bool) -> Array:
	if not _valid_name(intruder) or not valid_key(key) or not bool(TAGS[tag_of(key)]["intrude"]):
		return []
	var o := owners(key, partner_of)
	if o.is_empty() or o.has(intruder):
		return []
	# Partner/ka majitele/ky není vetřelec, i když v té posteli zatím moc nespal/a.
	var mate := String(partner_of.call(intruder)) if partner_of.is_valid() else ""
	if mate != "" and o.has(mate):
		return []
	var hit: Array = []
	for owner in o:
		hit.append(owner)
		_drop_pending(owner, intruder, key)
		if pending.size() >= MAX_PENDING:
			pending.pop_front()
		pending.append({"owner": owner, "intruder": intruder, "key": key, "t": t, "excuse": excuse})
	stats["intrusions"] = int(stats["intrusions"]) + 1
	return hit


func _drop_pending(owner: String, intruder: String, key: String) -> void:
	for i in range(pending.size() - 1, -1, -1):
		var r: Dictionary = pending[i]
		if r["owner"] == owner and r["intruder"] == intruder and r["key"] == key:
			pending.remove_at(i)


## Majitel uviděl vniknutí hned – nepoznaný záznam se tím uzavře.
func resolve_witnessed(owner: String, intruder: String, key: String) -> void:
	_drop_pending(owner, intruder, key)


## Majitel uléhá do `key`: vrátí (a odebere) vniknutí, která teď pozná (nejnovější poslední); prošlá zahodí.
func take_discoveries(owner: String, key: String, t: float) -> Array:
	var out: Array = []
	var keep: Array = []
	for r in pending:
		if t - float(r["t"]) > DISCOVER_WINDOW or t < float(r["t"]):
			continue
		if r["owner"] == owner and r["key"] == key:
			out.append(r)
		else:
			keep.append(r)
	pending = keep
	return out


func note_complaint(owner: String, text: String, t: float) -> void:
	if not _valid_name(owner):
		return
	recent[owner] = {"text": _clean(text), "t": t}
	stats["complaints"] = int(stats["complaints"]) + 1


static func _clean(text: String) -> String:
	var out := ""
	for ch in text:
		var c := ch.unicode_at(0)
		if c >= 32 and c != 127 and not (c >= 0x200B and c <= 0x200F) and not (c >= 0x202A and c <= 0x202E) \
				and not (c >= 0x2066 and c <= 0x2069):
			out += ch
	return out.strip_edges().left(MAX_TEXT)


# ---------------------------------------------------------------- noci bez vlastní postele

## Uložení ke spánku: rough = na gauči / na zemi.
func note_night(sim: String, day: int, is_rough: bool) -> void:
	if not _valid_name(sim):
		return
	var days: Array = rough.get(sim, [])
	var keep: Array = []
	for d in days:
		if day - int(d) < ROUGH_DAYS and int(d) <= day:
			keep.append(int(d))
	if is_rough and not keep.has(day):
		keep.append(day)
	if keep.is_empty():
		rough.erase(sim)
	elif rough.has(sim) or rough.size() < MAX_SIMS:
		rough[sim] = keep


## Nemá vlastní postel a za poslední dny spal/a aspoň ROUGH_AT nocí na gauči / na zemi.
func rootless(sim: String, day: int, partner_of: Callable) -> bool:
	if not owned_by(sim, partner_of, "bed").is_empty():
		return false
	var n := 0
	for d in rough.get(sim, []):
		if day - int(d) < ROUGH_DAYS and int(d) <= day:
			n += 1
	return n >= ROUGH_AT


# ---------------------------------------------------------------- soukromý řádek

## Slova pro vlastníka (HUD, net_detail): kde má své místo a co ho poslední dobou štve. Bez čísel.
## where: Callable(key) -> lidský název místnosti ("" = neznámo).
func private_line(sim: String, partner_of: Callable, where: Callable, t: float, day: int) -> String:
	var parts: PackedStringArray = []
	var mine := owned_by(sim, partner_of)
	var shared := false
	for key in mine:
		var w := String(where.call(key)) if where.is_valid() else ""
		var txt := label_of(key) + ((" (%s)" % w) if w != "" else "")
		if tag_of(key) == "bed" and owners(key, partner_of).size() > 1:
			shared = true
		if not parts.has(txt):
			parts.append(txt)
	var line := ""
	if not parts.is_empty():
		line = ("Moje místa: " if parts.size() > 1 else "Moje místo: ") + ", ".join(parts) + "."
		if shared:
			line += " Postel sdílíme."
	elif rootless(sim, day, partner_of):
		line = "Nemám tu ani vlastní postel."
	var r: Dictionary = recent.get(sim, {})
	if not r.is_empty() and t - float(r["t"]) <= RECENT_DAYS * 1440.0 and t >= float(r["t"]):
		line += (" " if line != "" else "") + String(r["text"])
	return line


# ---------------------------------------------------------------- uložení

func to_dict() -> Dictionary:
	var pend: Array = []
	for r in pending:
		pend.append((r as Dictionary).duplicate())
	return {"v": VERSION, "fam": fam.duplicate(true), "pending": pend, "rough": rough.duplicate(true),
		"recent": recent.duplicate(true), "stats": stats.duplicate()}


static func _num(v, lo: float, hi: float) -> bool:
	return typeof(v) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v)) and float(v) >= lo and float(v) <= hi


## Přísná kontrola snímku (save, server): "" = v pořádku, jinak důvod.
static func validate_snapshot(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "type"
	var keys := ["v", "fam", "pending", "rough", "recent", "stats"]
	if d.size() != keys.size():
		return "keys"
	for k in keys:
		if not d.has(k):
			return "keys"
	if typeof(d["v"]) not in [TYPE_INT, TYPE_FLOAT] or float(d["v"]) != float(VERSION):  # JSON: int jako float
		return "version"
	if typeof(d["fam"]) != TYPE_DICTIONARY or d["fam"].size() > MAX_SIMS:
		return "fam"
	for s in d["fam"]:
		if not _valid_name(s) or typeof(d["fam"][s]) != TYPE_DICTIONARY or d["fam"][s].size() > MAX_KEYS_PER_SIM:
			return "fam"
		for key in d["fam"][s]:
			if not valid_key(key) or not _num(d["fam"][s][key], 0.0, 1.0):
				return "fam_value"
	if typeof(d["pending"]) != TYPE_ARRAY or d["pending"].size() > MAX_PENDING:
		return "pending"
	for r in d["pending"]:
		if typeof(r) != TYPE_DICTIONARY or r.size() != 5:
			return "pending"
		if not _valid_name(r.get("owner")) or not _valid_name(r.get("intruder")) or not valid_key(r.get("key")) \
				or not _num(r.get("t"), 0.0, 1.0e9) or typeof(r.get("excuse")) != TYPE_BOOL:
			return "pending"
	if typeof(d["rough"]) != TYPE_DICTIONARY or d["rough"].size() > MAX_SIMS:
		return "rough"
	for s in d["rough"]:
		if not _valid_name(s) or typeof(d["rough"][s]) != TYPE_ARRAY or d["rough"][s].size() > ROUGH_DAYS:
			return "rough"
		for x in d["rough"][s]:
			if typeof(x) not in [TYPE_INT, TYPE_FLOAT] or float(x) < 0.0 or float(x) > 1.0e6 or float(x) != floorf(float(x)):
				return "rough"
	if typeof(d["recent"]) != TYPE_DICTIONARY or d["recent"].size() > MAX_SIMS:
		return "recent"
	for s in d["recent"]:
		var e = d["recent"][s]
		if not _valid_name(s) or typeof(e) != TYPE_DICTIONARY or e.size() != 2 or typeof(e.get("text")) != TYPE_STRING \
				or String(e["text"]).length() > MAX_TEXT or not _num(e.get("t"), 0.0, 1.0e9):
			return "recent"
	if typeof(d["stats"]) != TYPE_DICTIONARY:
		return "stats"
	for k in d["stats"]:
		if typeof(k) != TYPE_STRING or not _num(d["stats"][k], 0.0, 1.0e9):
			return "stats"
	return ""


## Načte snímek; neplatný (nebo prázdný – starší save) = čistý start. Vrací true, když se načetl.
func from_dict(d) -> bool:
	fam = {}
	_rank_cache.clear()
	pending = []
	rough = {}
	recent = {}
	reset_stats()
	if typeof(d) != TYPE_DICTIONARY or (d as Dictionary).is_empty() or validate_snapshot(d) != "":
		return false
	for s in d["fam"]:
		var m := {}
		for key in d["fam"][s]:
			m[String(key)] = float(d["fam"][s][key])
		if not m.is_empty():
			fam[String(s)] = m
	for r in d["pending"]:
		pending.append({"owner": String(r["owner"]), "intruder": String(r["intruder"]), "key": String(r["key"]),
			"t": float(r["t"]), "excuse": bool(r["excuse"])})
	for s in d["rough"]:
		var days: Array = []
		for x in d["rough"][s]:
			days.append(int(x))
		rough[String(s)] = days
	for s in d["recent"]:
		recent[String(s)] = {"text": _clean(String(d["recent"][s]["text"])), "t": float(d["recent"][s]["t"])}
	for k in d["stats"]:
		if stats.has(k):
			stats[k] = int(d["stats"][k])
	return true
