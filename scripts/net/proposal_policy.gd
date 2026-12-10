extends RefCounted
## ProposalPolicy – potvrzovací dialog návrhů mezi hráči (multiplayer; drží ji jen server/host).
##
## (c) vztahy, 4. 12. 2026. Romantický návrh nebo usmíření s postavou JINÉHO hráče dřív server odmítal,
## protože odpověď by za druhého hráče „vymyslela“ AI. Teď návrh čeká na odpověď vlastníka cílové postavy:
##
##   ask_out      – rande:          "yes" / "not_yet" / "no"
##   flirt        – flirt:          "reciprocate" / "brush_off" / "uncomfortable"
##   secret_date  – tajná schůzka:  "yes" / "no"
##   bury_hatchet – usmíření:       "accept" / "refuse"
##   (od 9. 12. 2026 navrhovat může i AI postava bez hráče – NetSession.npc_propose, data["npc"] = true)
##   všechny druhy navíc "mute" = odmítnout (výchozí záporná odpověď druhu) a do konce relace od tohoto
##   navrhovatele žádné další návrhy nepřijímat (lze zrušit unmute). Ochrana proti obtěžování.
##
## Pravidla:
## - navrhovatel (postava) má nejvýš MAX_OUTGOING otevřený návrh; cílová postava nejvýš MAX_INBOX ve frontě;
## - lhůta TTL sekund reálného času – mlčení NENÍ odmítnutí: po vypršení se nic nestane (žádný postih
##   navrhovatele, nepočítá se do „dotírání“ v Romance), jen dvojice dostane odstup PAIR_COOLDOWN;
## - po odmítnutí (včetně mute) odstup PAIR_COOLDOWN, po přijetí žádný;
## - stav je běhový (jako rate limity a SlanderPolicy): restart serveru čekající návrhy zahodí, nic se neukládá.
##
## Čas: reálné sekundy serveru (NetSession._now()); odpovídají lidé v reálném čase, herní čas může stát.
## Hodnoty „z budoucnosti“ (posun hodin zpět) se neberou jako vypršené – počkají, až čas dožene.
##
## Bezpečnost: odpověď přichází od klienta → resolve() ověřuje typy (pid jen TYPE_INT, choice jen TYPE_STRING
## z voleb DANÉHO druhu), existenci a vlastnictví (pid patří cílové postavě, kterou peer právě ovládá – to
## ověřuje volající). Klientovi jde jen veřejně čitelné shrnutí: jméno navrhovatele, druh a soukromá nápověda
## pro vlastníka cílové postavy (počítá ji autorita). Žádná čísla vztahů ani psychiky.

const KINDS := ["ask_out", "flirt", "secret_date", "bury_hatchet"]
const CHOICES := {
	"ask_out": ["yes", "not_yet", "no", "mute"],
	"flirt": ["reciprocate", "brush_off", "uncomfortable", "mute"],
	"secret_date": ["yes", "no", "mute"],
	"bury_hatchet": ["accept", "refuse", "mute"],
}
## Záporná odpověď druhu, kterou zastupuje "mute".
const DECLINE := {"ask_out": "no", "flirt": "brush_off", "secret_date": "no", "bury_hatchet": "refuse"}
## Kladné odpovědi (bez odstupu dvojice).
const POSITIVE := ["yes", "reciprocate", "accept"]

const TTL := 60.0
const PAIR_COOLDOWN := 90.0
const MAX_OUTGOING := 1
const MAX_INBOX := 3
const MAX_PENDING_TOTAL := 128
const MAX_MUTES_PER_TARGET := 32
const MAX_COOLDOWNS := 512
## Klientská strana: limity přijatého seznamu.
const MAX_NAME_LEN := 40
const MAX_HINT_LEN := 160

## pid -> {"kind", "actor", "target", "t", "data"}; actor/target = uzly postav (ne peer id – po
## znovupřipojení hráč návrh neztratí, server při odpovědi ověří, kdo postavu právě ovládá).
var _pending := {}
var _next_pid := 1
## "actor|target" -> čas konce odstupu dvojice
var _cooldowns := {}
## uzel cílové postavy -> {uzel navrhovatele: jméno} (blokace návrhů)
var _mutes := {}
var stats := {"opened": 0, "answered": 0, "accepted": 0, "declined": 0, "expired": 0, "cancelled": 0,
	"dropped": 0, "rejected": 0, "muted": 0}


static func valid_kind(kind: Variant) -> bool:
	return typeof(kind) == TYPE_STRING and String(kind) in KINDS


static func valid_choice(kind: String, choice: Variant) -> bool:
	return typeof(choice) == TYPE_STRING and CHOICES.has(kind) and String(choice) in CHOICES[kind]


## Odpověď, kterou dostane simulace ("mute" → záporná odpověď druhu).
static func sim_answer(kind: String, choice: String) -> String:
	if choice == "mute":
		return String(DECLINE.get(kind, ""))
	return choice


static func positive(choice: String) -> bool:
	return choice in POSITIVE


static func _pair(actor: String, target: String) -> String:
	return actor + "|" + target


# ------------------------------------------------------------------ otevření

## Smí `actor` teď navrhnout `kind` postavě `target`? "" = ano, jinak důvod:
## "kind" / "self" / "muted" / "busy_actor" / "busy_target" / "cooldown" / "full".
func open_block(actor: String, target: String, kind: String, now: float) -> String:
	if not valid_kind(kind):
		return "kind"
	if actor == "" or target == "" or actor == target or not is_finite(now):
		return "self"
	if muted(target, actor):
		return "muted"
	if _of_actor(actor).size() >= MAX_OUTGOING:
		return "busy_actor"
	if _of_target(target).size() >= MAX_INBOX:
		return "busy_target"
	var until := float(_cooldowns.get(_pair(actor, target), -INF))
	if now < until and until - now <= PAIR_COOLDOWN:
		return "cooldown"
	if _pending.size() >= MAX_PENDING_TOTAL:
		return "full"
	return ""


## Otevře návrh. data = veřejné shrnutí pro cíl ("actor_name", "hint") + cokoli pro autoritu.
## Vrací {"pid": int (0 = neotevřeno), "reason": String}.
func open(actor: String, target: String, kind: String, data: Dictionary, now: float) -> Dictionary:
	var reason := open_block(actor, target, kind, now)
	if reason != "":
		stats["rejected"] += 1
		return {"pid": 0, "reason": reason}
	var pid := _next_pid
	_next_pid += 1
	if _next_pid > 2000000000:
		_next_pid = 1
	_pending[pid] = {"kind": kind, "actor": actor, "target": target, "t": now,
		"data": data.duplicate(true) if typeof(data) == TYPE_DICTIONARY else {}}
	stats["opened"] += 1
	return {"pid": pid, "reason": ""}


# ------------------------------------------------------------------ odpověď

## Vlastník cílové postavy `target` odpověděl `choice` na návrh `pid` (volající ověřil, že peer postavu
## ovládá). Vrací {"ok", "reason", "entry", "answer"}; reason: "type" / "unknown" / "owner" / "choice".
## Úspěch záznam odebere (dvojí odpověď nejde), nastaví odstup dvojice po záporné odpovědi a u "mute" blokaci.
func resolve(target: String, pid: Variant, choice: Variant, now: float) -> Dictionary:
	if typeof(pid) != TYPE_INT or typeof(choice) != TYPE_STRING:
		stats["rejected"] += 1
		return {"ok": false, "reason": "type", "entry": {}, "answer": ""}
	if not _pending.has(int(pid)):
		stats["rejected"] += 1
		return {"ok": false, "reason": "unknown", "entry": {}, "answer": ""}
	var e: Dictionary = _pending[int(pid)]
	if target == "" or String(e["target"]) != target:
		stats["rejected"] += 1
		return {"ok": false, "reason": "owner", "entry": {}, "answer": ""}
	if not valid_choice(String(e["kind"]), choice):
		stats["rejected"] += 1
		return {"ok": false, "reason": "choice", "entry": {}, "answer": ""}
	var entry := _take(int(pid))
	var answer := sim_answer(String(entry["kind"]), String(choice))
	stats["answered"] += 1
	if positive(answer):
		stats["accepted"] += 1
	else:
		stats["declined"] += 1
		_cool(String(entry["actor"]), String(entry["target"]), now)
	if String(choice) == "mute":
		mute(String(entry["target"]), String(entry["actor"]), String(entry["data"].get("actor_name", "")))
	return {"ok": true, "reason": "", "entry": entry, "answer": answer}


# ------------------------------------------------------------------ vypršení, stažení, úklid

## Návrhy po lhůtě (t <= now a now - t >= TTL) podle pid; odebere je a nastaví odstup dvojice.
func expire(now: float) -> Array:
	var out: Array = []
	if not is_finite(now):
		return out
	var ks: Array = _pending.keys()
	ks.sort()
	for pid in ks:
		var t := float(_pending[pid]["t"])
		if t <= now and now - t >= TTL:
			var e := _take(int(pid))
			_cool(String(e["actor"]), String(e["target"]), now)
			out.append(e)
			stats["expired"] += 1
	return out


## Navrhovatel návrh stáhl („Zrušit, co dělá“). Bez odstupu – sám si to rozmyslel.
func cancel_actor(actor: String) -> Array:
	var out: Array = []
	for pid in _of_actor(actor):
		out.append(_take(int(pid)))
		stats["cancelled"] += 1
	return out


## Postava zmizela (odchod, despawn): všechny návrhy, kde je navrhovatelem nebo cílem, se uzavřou.
func drop_sim(sim: String) -> Array:
	var out: Array = []
	var ks: Array = _pending.keys()
	ks.sort()
	for pid in ks:
		var e: Dictionary = _pending[pid]
		if String(e["actor"]) == sim or String(e["target"]) == sim:
			out.append(_take(int(pid)))
			stats["dropped"] += 1
	if _mutes.has(sim):
		_mutes.erase(sim)
	return out


func take(pid: int) -> Dictionary:
	return _take(pid) if _pending.has(pid) else {}


func get_entry(pid: int) -> Dictionary:
	if not _pending.has(pid):
		return {}
	var e: Dictionary = _pending[pid]
	return {"pid": pid, "kind": String(e["kind"]), "actor": String(e["actor"]), "target": String(e["target"]),
		"t": float(e["t"]), "data": (e["data"] as Dictionary).duplicate(true)}


func pending_count(target: String = "") -> int:
	return _pending.size() if target == "" else _of_target(target).size()


## Kolik čekajících návrhů cílové postavy přišlo od AI postav bez hráče (data["npc"], nastavuje jen server).
func npc_pending_for(target: String) -> int:
	var n := 0
	for pid in _of_target(target):
		if bool((_pending[pid]["data"] as Dictionary).get("npc", false)):
			n += 1
	return n


func outgoing_of(actor: String) -> int:
	var mine := _of_actor(actor)
	return int(mine[0]) if not mine.is_empty() else 0


func cooldown_left(actor: String, target: String, now: float) -> float:
	var until := float(_cooldowns.get(_pair(actor, target), -INF))
	if now < until and until - now <= PAIR_COOLDOWN:
		return until - now
	return 0.0


# ------------------------------------------------------------------ blokace navrhovatele

func muted(target: String, actor: String) -> bool:
	return _mutes.has(target) and (_mutes[target] as Dictionary).has(actor)


func mute(target: String, actor: String, actor_name: String = "") -> void:
	if target == "" or actor == "" or target == actor:
		return
	if not _mutes.has(target):
		_mutes[target] = {}
	var m: Dictionary = _mutes[target]
	if not m.has(actor) and m.size() >= MAX_MUTES_PER_TARGET:
		var ks: Array = m.keys()
		ks.sort()
		m.erase(ks[0])
	m[actor] = actor_name.left(MAX_NAME_LEN)
	stats["muted"] += 1
	# Otevřené návrhy od blokovaného se tím také uzavírají (volající je dostane přes drop_muted).


## Zruší blokaci. Vrací true, pokud existovala.
func unmute(target: String, actor: Variant) -> bool:
	if typeof(actor) != TYPE_STRING or not _mutes.has(target):
		return false
	var m: Dictionary = _mutes[target]
	if not m.has(String(actor)):
		return false
	m.erase(String(actor))
	if m.is_empty():
		_mutes.erase(target)
	return true


## [[uzel navrhovatele, jméno], …] seřazené podle uzlu.
func mutes_of(target: String) -> Array:
	var out: Array = []
	if not _mutes.has(target):
		return out
	var m: Dictionary = _mutes[target]
	var ks: Array = m.keys()
	ks.sort()
	for k in ks:
		out.append([String(k), String(m[k])])
	return out


## Otevřené návrhy od zablokovaného navrhovatele cílové postavě – uzavřou se (bez odpovědi).
func drop_muted(target: String) -> Array:
	var out: Array = []
	for pid in _of_target(target):
		if muted(target, String(_pending[pid]["actor"])):
			out.append(_take(int(pid)))
			stats["dropped"] += 1
	return out


# ------------------------------------------------------------------ shrnutí pro klienta

## Veřejné shrnutí pro vlastníka cílové postavy: [[pid, druh, jméno navrhovatele, nápověda], …] podle pid.
func pending_for(target: String) -> Array:
	var out: Array = []
	for pid in _of_target(target):
		var e: Dictionary = _pending[pid]
		var d: Dictionary = e["data"]
		out.append([int(pid), String(e["kind"]), String(d.get("actor_name", "")).left(MAX_NAME_LEN),
			String(d.get("hint", "")).left(MAX_HINT_LEN)])
	return out


## Paket pro klienta: {"items": pending_for, "muted": mutes_of}.
func packet_for(target: String) -> Dictionary:
	return {"items": pending_for(target), "muted": mutes_of(target)}


## Klient: z nedůvěryhodného (byť serverového) paketu udělá bezpečný {"items": [...], "muted": [...]}.
static func sanitize_packet(v: Variant) -> Dictionary:
	var out := {"items": [], "muted": []}
	if typeof(v) != TYPE_DICTIONARY:
		return out
	var items: Variant = v.get("items", [])
	if typeof(items) == TYPE_ARRAY:
		for it in items:
			if (out["items"] as Array).size() >= MAX_INBOX:
				break
			if typeof(it) != TYPE_ARRAY or it.size() != 4 or typeof(it[0]) != TYPE_INT or int(it[0]) <= 0:
				continue
			if not valid_kind(it[1]) or typeof(it[2]) != TYPE_STRING or typeof(it[3]) != TYPE_STRING:
				continue
			var name := clean_text(String(it[2]), MAX_NAME_LEN)
			if name == "":
				continue
			(out["items"] as Array).append([int(it[0]), String(it[1]), name, clean_text(String(it[3]), MAX_HINT_LEN)])
	var muted_v: Variant = v.get("muted", [])
	if typeof(muted_v) == TYPE_ARRAY:
		for m in muted_v:
			if (out["muted"] as Array).size() >= MAX_MUTES_PER_TARGET:
				break
			if typeof(m) != TYPE_ARRAY or m.size() != 2 or typeof(m[0]) != TYPE_STRING or typeof(m[1]) != TYPE_STRING:
				continue
			var node := String(m[0])
			if node == "" or node.length() > 64 or clean_text(node, 64) != node:
				continue
			var nm := clean_text(String(m[1]), MAX_NAME_LEN)
			(out["muted"] as Array).append([node, nm if nm != "" else node])
	return out


## Odstraní řídicí znaky (C0/C1), bidi přepínače, neviditelné formátovací znaky a U+FFFD; ořízne délku.
static func clean_text(s: String, max_len: int) -> String:
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 0x20 or (c >= 0x7F and c <= 0x9F):
			continue
		if (c >= 0x200B and c <= 0x200F) or (c >= 0x202A and c <= 0x202E) or (c >= 0x2066 and c <= 0x2069) \
				or c == 0x061C or c == 0xFEFF or c == 0xFFFD or c == 0xFFFE or c == 0xFFFF:
			continue
		out += String.chr(c)
		if out.length() >= max_len:
			break
	return out.strip_edges()


# ------------------------------------------------------------------ interní

func _cool(actor: String, target: String, now: float) -> void:
	if not is_finite(now):
		return
	if _cooldowns.size() >= MAX_COOLDOWNS:
		_prune_cooldowns(now)
	if _cooldowns.size() >= MAX_COOLDOWNS:
		var ks: Array = _cooldowns.keys()
		ks.sort_custom(func(x, y): return float(_cooldowns[x]) < float(_cooldowns[y]) or (float(_cooldowns[x]) == float(_cooldowns[y]) and str(x) < str(y)))
		_cooldowns.erase(ks[0])
	_cooldowns[_pair(actor, target)] = now + PAIR_COOLDOWN


func _prune_cooldowns(now: float) -> void:
	for k in _cooldowns.keys():
		var until := float(_cooldowns[k])
		if now >= until or until - now > PAIR_COOLDOWN:
			_cooldowns.erase(k)


func _of_actor(actor: String) -> Array:
	var out: Array = []
	for pid in _pending.keys():
		if String(_pending[pid]["actor"]) == actor:
			out.append(int(pid))
	out.sort()
	return out


func _of_target(target: String) -> Array:
	var out: Array = []
	for pid in _pending.keys():
		if String(_pending[pid]["target"]) == target:
			out.append(int(pid))
	out.sort()
	return out


func _take(pid: int) -> Dictionary:
	var e: Dictionary = _pending[pid]
	_pending.erase(pid)
	return {"pid": pid, "kind": String(e["kind"]), "actor": String(e["actor"]), "target": String(e["target"]),
		"t": float(e["t"]), "data": e["data"]}
