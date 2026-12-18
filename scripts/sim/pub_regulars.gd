extends RefCounted
## PubRegulars – štamgasti hospody U Viaduktu: lidé z JINÝCH domácností Podviaduktí ((d)/(c), 17. 12. 2026 večer).
##
## Proč: hospoda měla dosud jen „čtyři anonymní štamgasty“. Jenže do hospody se chodí za konkrétními lidmi – a ti
## mají vlastní život, vlastní dluhy, vlastní jazyk. Šest stálých hostů ze čtvrti (ne z naší parcely):
##   * Jarka – šest let nepije, chodí na kofolu kvůli lidem; při ní se nikdo neposmívá nealku;
##   * Mirek – stěhovák, automaty; rád si půjčí a vrací… někdy;
##   * Vlasta – vdova u okna; co uvidí (opilost, hádka), to ví zítra celé Podviaduktí – kromě těch, koho má ráda;
##   * Radek – bývalý voják, mluví málo, křik nesnáší; s ním se dá mlčet;
##   * Tonda – vtipný, dokud nepřebere; pak hledá, do koho by se navážel;
##   * Helena – učitelka po rozvodu, černý humor; poslouchá, když je člověku zle.
## Nejsou to záporáci ani diagnózy na nohou – mají dobré i špatné stránky a pamatují si, jak se k nim kdo choval.
##
## Modul je ČISTÁ DATA (nezná uzly, nečerpá RNG). Přítomnost štamgasta je deterministická funkce (seed, id, den) –
## stejná na každé autoritě a po každém načtení. Náhodu pro scény dostává zvenku (roll). Jen autorita.
## Vazba postava × štamgast: známost 0..100, vztah −100..100, dluh (Mirek), příznaky jednorázových scén.

const Pub := preload("res://scripts/sim/pub.gd")

const VERSION := 1
const DAY := 1440.0

## Stálí hosté. days = dny v týdnu (0 = pondělí); from/to = hodiny (to > 24 = po půlnoci); p = šance, že ten den přijde.
## fem = ženský rod (čeština). Všichni jsou dospělí.
const CAST := {
	"helena": {"name": "Helena Marková", "nick": "Helena", "acc": "Helenu", "ins": "Helenou", "age": 47, "fem": true,
		"role": "confidant", "days": [4, 5], "from": 18, "to": 23, "p": 0.65,
		"desc": "Učitelka češtiny, rok po rozvodu. Černý humor, vinný střik a žádné řeči o bývalém."},
	"jarka": {"name": "Jarmila Pokorná", "nick": "Jarka", "acc": "Jarku", "ins": "Jarkou", "age": 54, "fem": true,
		"role": "sober_ally", "days": [0, 1, 2, 3, 4, 5], "from": 17, "to": 21, "p": 0.7,
		"desc": "Šest let nepije. Chodí na kofolu kvůli lidem – a aby věděla, že to zvládne."},
	"mirek": {"name": "Miroslav Hájek", "nick": "Mirek", "acc": "Mirka", "ins": "Mirkem", "age": 44, "fem": false,
		"role": "borrower", "days": [0, 1, 2, 3, 4, 5, 6], "from": 16, "to": 24, "p": 0.8,
		"desc": "Stěhovák. Mluví o automatech, jako by to byla druhá práce."},
	"radek": {"name": "Radek Šimon", "nick": "Radek", "acc": "Radka", "ins": "Radkem", "age": 39, "fem": false,
		"role": "quiet", "days": [1, 3, 5], "from": 19, "to": 23, "p": 0.6,
		"desc": "Bývalý voják. Sedí zády ke zdi, mluví málo a křik nesnáší."},
	"tonda": {"name": "Antonín Kříž", "nick": "Tonda", "acc": "Tondu", "ins": "Tondou", "age": 31, "fem": false,
		"role": "provoker", "days": [3, 4, 5], "from": 19, "to": 26, "p": 0.7,
		"desc": "Hlasitý a vtipný, dokud nepřebere. Pak hledá, do koho by se navážel."},
	"vlasta": {"name": "Vlasta Krejčí", "nick": "Vlasta", "acc": "Vlastu", "ins": "Vlastou", "age": 68, "fem": true,
		"role": "gossip", "days": [0, 1, 2, 3, 4, 5], "from": 14, "to": 20, "p": 0.75,
		"desc": "Vdova, sedí u okna s jedním malým pivem na celé odpoledne. Ví všechno o všech."},
}
## Seřazená id (deterministické pořadí všude).
const IDS := ["helena", "jarka", "mirek", "radek", "tonda", "vlasta"]

const FAM_MAX := 100
const REGARD_MAX := 100
## Kdy je štamgast „známý“ (počítá se jako skutečný kontakt) a kdy „kamarád“.
const KNOWN_FAM := 30
const KNOWN_REGARD := 20
const FRIEND_FAM := 40
const FRIEND_REGARD := 30
## Pod tímhle vztahem si štamgast k postavě nepřisedne.
const AVOID_REGARD := -40
const TALK_FAM := 6

## Mirek a půjčky.
const LOAN_MIN := 300
const LOAN_STEP := 100
const LOAN_STEPS := 6          # 300..800 Kč
const LOAN_FAM := 25
const LOAN_ASK_P := 0.35
const LOAN_ASK_GAP := 7        # dní mezi prosbami
const LOAN_GRACE := 2          # první dny nevrací nikdy
const LOAN_REPAY_P := 0.12     # denní šance, že vrátí (od LOAN_GRACE dne)
const LOAN_WRITE_OFF := 21     # po tolika dnech je to odepsané
const LOAN_MAX := 100000

## Vlasta: řeči Podviaduktí (veřejné), platí TALK_TTL dní; strop záznamů. Zákaz už veřejně hlásí Pub sám.
const TALK_TTL := 3
const TALK_MAX := 32
const TALK_KINDS := ["drunk", "fight"]

## Tonda: hádka u stolu s opilou postavou.
const TONDA_DRINKS := 3
const TONDA_BAN_DAYS := 3

## Příznaky jednorázových scén (bitová maska).
const FLAG_HELENA_STORY := 1
const FLAG_JARKA_MIRROR := 2
const FLAG_RADEK_STORY := 4
const FLAGS_MAX := 255

# ------------------------------------------------------------------ limity snímku
const MAX_PEOPLE := 256
const MAX_NAME := 64
const T_ABS := 1.0e10
const DAY_ABS := 100000000
const COUNT_MAX := 100000
const SEED_MAX := 2147483647

## 0 = ještě nenastaveno (hooks ho odvodí ze jmen domácnosti při prvním použití).
var world_seed := 0
## Testy / ladění: false = nikdo ze štamgastů nepřijde (neukládá se; izolace starších testů hospody).
var active := true
## jméno postavy -> {id štamgasta -> vazba (viz _new_bond)}
var bonds := {}
## id štamgasta -> {"ban_until": float}
var npc := {}
## Řeči Podviaduktí (Vlasta): [{"name", "kind", "day"}], nejnovější na konci.
var talk: Array = []
var stats := {"talks": 0, "loans": 0, "loan_sum": 0, "repaid": 0, "written_off": 0, "refused": 0,
	"tonda_fights": 0, "vlasta_talk": 0, "jarka_support": 0, "radek_calm": 0, "helena_listen": 0}


func _init() -> void:
	_reset_npc()


func _reset_npc() -> void:
	npc = {}
	for id in IDS:
		npc[id] = {"ban_until": -T_ABS}


static func is_regular(id) -> bool:
	return typeof(id) == TYPE_STRING and CAST.has(String(id))


static func nick(id: String) -> String:
	return String(CAST.get(id, {}).get("nick", id))


static func role(id: String) -> String:
	return String(CAST.get(id, {}).get("role", ""))


static func fem(id: String) -> bool:
	return bool(CAST.get(id, {}).get("fem", false))


## Minulé příčestí podle rodu štamgasta: „řekl“ / „řekla“.
static func past(id: String, stem: String) -> String:
	return stem + ("a" if fem(id) else "")


static func _valid_name(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME


static func day_of(now: float) -> int:
	return int(floorf(now / DAY))


## FNV-1a 32 bit nad UTF-8 – stabilní napříč platformami i verzemi (na rozdíl od hash()).
static func fnv(text: String) -> int:
	var h := 2166136261
	for b in text.to_utf8_buffer():
		h = h ^ int(b)
		h = (h * 16777619) & 0xFFFFFFFF
	return h


## Deterministický „hod“ 0..1 z (seed, klíč, den).
static func det_roll(seed_v: int, key: String, day: int) -> float:
	return float(mix32(fnv("%d|%s|%d" % [seed_v, key, day]))) / 4294967296.0


## Finalizér MurmurHash3 (fmix32): FNV samotný špatně míchá poslední bajty do horních bitů (den by „netáhl“).
static func mix32(h: int) -> int:
	h &= 0xFFFFFFFF
	h ^= h >> 16
	h = (h * 0x85EBCA6B) & 0xFFFFFFFF
	h ^= h >> 13
	h = (h * 0xC2B2AE35) & 0xFFFFFFFF
	h ^= h >> 16
	return h


# ------------------------------------------------------------------ přítomnost

func npc_banned(id: String, now: float) -> bool:
	return npc.has(id) and is_finite(now) and float(npc[id]["ban_until"]) > now


func ban_npc(id: String, now: float, days: int) -> void:
	if not npc.has(id) or not is_finite(now):
		return
	npc[id]["ban_until"] = maxf(float(npc[id]["ban_until"]), now + float(maxi(days, 1)) * DAY)


## Je štamgast `id` v čase `now` v hospodě? Rozvrh (den v týdnu, hodiny), deterministický hod dne, otevírací doba
## a zákaz. Po půlnoci (0–2 h) patří čas ještě k předchozímu večeru.
func present_at(id: String, now: float) -> bool:
	if not active or not CAST.has(id) or not is_finite(now) or not Pub.is_open(now) or npc_banned(id, now):
		return false
	var c: Dictionary = CAST[id]
	var d := day_of(now)
	var h := int(fposmod(now, DAY) / 60.0)
	if h < Pub.LATE_CLOSE_HOUR:
		d -= 1
		h += 24
	if not (c["days"] as Array).has(posmod(d, 7)):
		return false
	if h < int(c["from"]) or h >= int(c["to"]):
		return false
	return det_roll(world_seed, id, d) < float(c["p"])


## Kdo tam byl někdy během návštěvy [t0, t1] (vzorek každých 30 min + konce). Seřazená id.
func present_during(t0: float, t1: float) -> Array:
	var out: Array = []
	if not is_finite(t0) or not is_finite(t1):
		return out
	if t1 < t0:
		var tmp := t0
		t0 = t1
		t1 = tmp
	t1 = minf(t1, t0 + DAY)
	for id in IDS:
		var t := t0
		while true:
			if present_at(id, t):
				out.append(id)
				break
			if t >= t1:
				break
			t = minf(t + 30.0, t1)
	return out


# ------------------------------------------------------------------ vazby

static func _new_bond() -> Dictionary:
	return {"fam": 0, "regard": 0, "last_day": -1000000, "loan": 0, "loan_day": -1000000, "ask_day": -1000000,
		"flags": 0}


func bond(n: String, id: String, create := false) -> Dictionary:
	if not CAST.has(id):
		return {}
	if bonds.has(n) and (bonds[n] as Dictionary).has(id):
		return bonds[n][id]
	if not create or not _valid_name(n):
		return {}
	if not bonds.has(n):
		if bonds.size() >= MAX_PEOPLE:
			return {}
		bonds[n] = {}
	var b := _new_bond()
	bonds[n][id] = b
	return b


func fam_of(n: String, id: String) -> int:
	var b := bond(n, id)
	return 0 if b.is_empty() else int(b["fam"])


func regard_of(n: String, id: String) -> int:
	var b := bond(n, id)
	return 0 if b.is_empty() else int(b["regard"])


func adjust_regard(n: String, id: String, delta: int) -> int:
	var b := bond(n, id, true)
	if b.is_empty():
		return 0
	b["regard"] = clampi(int(b["regard"]) + delta, -REGARD_MAX, REGARD_MAX)
	return int(b["regard"])


func known(n: String, id: String) -> bool:
	return fam_of(n, id) >= KNOWN_FAM and regard_of(n, id) >= KNOWN_REGARD


func friend(n: String, id: String) -> bool:
	return fam_of(n, id) >= FRIEND_FAM and regard_of(n, id) >= FRIEND_REGARD


func has_flag(n: String, id: String, flag: int) -> bool:
	var b := bond(n, id)
	return not b.is_empty() and (int(b["flags"]) & flag) != 0


func set_flag(n: String, id: String, flag: int) -> void:
	var b := bond(n, id, true)
	if not b.is_empty():
		b["flags"] = (int(b["flags"]) | flag) & FLAGS_MAX


## Rozhovor u stolu: známost roste se strávenou dobou (share), vztah o `delta`. Vrací vazbu.
func talk_with(n: String, id: String, delta: int, share: float, day: int) -> Dictionary:
	var b := bond(n, id, true)
	if b.is_empty():
		return {}
	var s := clampf(share, 0.0, 1.0) if is_finite(share) else 0.0
	b["fam"] = clampi(int(b["fam"]) + maxi(int(roundf(float(TALK_FAM) * s)), 1), 0, FAM_MAX)
	b["regard"] = clampi(int(b["regard"]) + delta, -REGARD_MAX, REGARD_MAX)
	b["last_day"] = day
	stats["talks"] = mini(int(stats["talks"]) + 1, COUNT_MAX)
	return b


## S kým si postava přisedne: vážený výběr (známost + 10) mezi přítomnými, kdo se jí nevyhýbá. "" = nikdo.
func pick_partner(n: String, present: Array, roll: float) -> String:
	var cand: Array = []
	var total := 0.0
	for id in present:
		if not CAST.has(String(id)) or regard_of(n, String(id)) <= AVOID_REGARD:
			continue
		var w := float(fam_of(n, String(id)) + 10)
		cand.append([String(id), w])
		total += w
	if cand.is_empty():
		return ""
	var r := (clampf(roll, 0.0, 0.999999) if is_finite(roll) else 0.0) * total
	for c in cand:
		r -= float(c[1])
		if r < 0.0:
			return String(c[0])
	return String(cand[cand.size() - 1][0])


## Jak si štamgast sedne s povahou postavy. tw = {id rysu: váha 0..1}. Vrací změnu vztahu za jeden rozhovor
## (bez šumu; ten přidá hooks z rollu −2..+2). Rysy jsou jen chuť do řeči, žádný rys není „špatný člověk“.
static func compat(id: String, tw: Dictionary) -> int:
	var w := func(k: String) -> float:
		var v = tw.get(k, 0.0)
		return clampf(float(v), 0.0, 1.0) if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)) else 0.0
	var d := 0.0
	match id:
		"jarka":
			d = 3.0 + 1.5 * w.call("optimista") - 1.5 * w.call("cynik")
		"mirek":
			d = 2.0 + 3.0 * w.call("impulzivni") + 2.0 * w.call("hravy") - 3.0 * w.call("pedant")
		"vlasta":
			d = 2.0 + 3.0 * w.call("spolecensky") - 4.0 * w.call("samotar") - 2.0 * w.call("cynik")
		"radek":
			d = 2.0 + 3.0 * w.call("samotar") + 3.0 * w.call("uzkostlivy") + 1.0 * w.call("knihomol") - 2.0 * w.call("vznetlivy")
		"tonda":
			d = 1.0 + 2.0 * w.call("hravy") + 2.0 * w.call("impulzivni") - 4.0 * w.call("vznetlivy") - 3.0 * w.call("pedant")
		"helena":
			d = 2.0 + 4.0 * w.call("cynik") + 2.0 * w.call("knihomol") - 2.0 * w.call("optimista")
	return int(roundf(d))


# ------------------------------------------------------------------ Mirek a půjčky

func can_ask_loan(n: String, day: int) -> bool:
	var b := bond(n, "mirek")
	return not b.is_empty() and int(b["fam"]) >= LOAN_FAM and int(b["loan"]) <= 0 and day - int(b["ask_day"]) >= LOAN_ASK_GAP


static func loan_amount(roll: float) -> int:
	var r := clampf(roll, 0.0, 0.999999) if is_finite(roll) else 0.0
	return LOAN_MIN + LOAN_STEP * int(floorf(r * float(LOAN_STEPS)))


## Půjčí postava? inp: {"regard" −100..100, "warm" 0..1 (optimista/společenský), "cold" 0..1 (cynik/bručoun),
## "funds", "amount", "roll"}. Kdo by po půjčce měl méně než dvojnásobek částky, nepůjčí (nájem má přednost).
static func lend_decision(inp: Dictionary) -> bool:
	var amount := int(inp.get("amount", 0))
	var funds := int(inp.get("funds", 0))
	if amount <= 0 or funds < 3 * amount:
		return false
	var reg := float(inp.get("regard", 0))
	reg = clampf(reg, -100.0, 100.0) if is_finite(reg) else 0.0
	var p := 0.3 + reg / 200.0 + 0.25 * _f(inp, "warm") - 0.3 * _f(inp, "cold")
	return _f(inp, "roll") < clampf(p, 0.05, 0.85)


func note_ask(n: String, day: int) -> void:
	var b := bond(n, "mirek", true)
	if not b.is_empty():
		b["ask_day"] = day


func lend(n: String, amount: int, day: int) -> bool:
	var b := bond(n, "mirek", true)
	if b.is_empty() or amount <= 0 or int(b["loan"]) > 0:
		return false
	b["loan"] = clampi(amount, 0, LOAN_MAX)
	b["loan_day"] = day
	stats["loans"] = mini(int(stats["loans"]) + 1, COUNT_MAX)
	stats["loan_sum"] = mini(int(stats["loan_sum"]) + amount, LOAN_MAX * 100)
	return true


func refused(n: String, day: int) -> void:
	note_ask(n, day)
	stats["refused"] = mini(int(stats["refused"]) + 1, COUNT_MAX)


func loan_of(n: String) -> int:
	var b := bond(n, "mirek")
	return 0 if b.is_empty() else int(b["loan"])


## Denní krok půjčky. Vrací {"result": "repaid"/"written_off"/"", "amount"}. Hod je deterministický (seed, jméno, den).
func loan_tick(n: String, day: int) -> Dictionary:
	var b := bond(n, "mirek")
	if b.is_empty() or int(b["loan"]) <= 0:
		return {"result": "", "amount": 0}
	var age := day - int(b["loan_day"])
	var amount := int(b["loan"])
	if age >= LOAN_WRITE_OFF:
		b["loan"] = 0
		stats["written_off"] = mini(int(stats["written_off"]) + 1, COUNT_MAX)
		return {"result": "written_off", "amount": amount}
	if age >= LOAN_GRACE and det_roll(world_seed, "loan|" + n, day) < LOAN_REPAY_P:
		b["loan"] = 0
		stats["repaid"] = mini(int(stats["repaid"]) + 1, COUNT_MAX)
		return {"result": "repaid", "amount": amount}
	return {"result": "", "amount": 0}


# ------------------------------------------------------------------ Vlasta: řeči Podviaduktí

## Vlasta o člověku mlčí, když ho má ráda.
func vlasta_silent(n: String) -> bool:
	return friend(n, "vlasta")


func note_talk(n: String, kind: String, day: int) -> bool:
	if not _valid_name(n) or not TALK_KINDS.has(kind):
		return false
	for i in range(talk.size() - 1, -1, -1):
		var e: Dictionary = talk[i]
		if String(e["name"]) == n and String(e["kind"]) == kind:
			talk.remove_at(i)
	talk.append({"name": n, "kind": kind, "day": day})
	while talk.size() > TALK_MAX:
		talk.pop_front()
	stats["vlasta_talk"] = mini(int(stats["vlasta_talk"]) + 1, COUNT_MAX)
	return true


## Platné řeči (posledních TALK_TTL dní), nejnovější první.
func talk_now(now: float) -> Array:
	var out: Array = []
	if not is_finite(now):
		return out
	var today := day_of(now)
	for i in range(talk.size() - 1, -1, -1):
		var e: Dictionary = talk[i]
		if today - int(e["day"]) < TALK_TTL and int(e["day"]) <= today:
			out.append(e.duplicate())
	return out


func prune_talk(now: float) -> void:
	if not is_finite(now):
		return
	var today := day_of(now)
	var keep: Array = []
	for e in talk:
		if today - int(e["day"]) < TALK_TTL:
			keep.append(e)
	talk = keep


# ------------------------------------------------------------------ Tonda

## Šance, že se Tonda chytne s opilou postavou. Jen se zapnutými tématy závislostí (k > 0), od TONDA_DRINKS piv
## postavy; s neutrálním vztahem jen vznětlivý (tw_vzn ≥ 0,5). Hádka je slovní; nikdy se nikdo nepere.
static func tonda_fight_p(drinks: int, regard: int, vzn: float, k: float) -> float:
	if drinks < TONDA_DRINKS or not is_finite(k) or k <= 0.0:
		return 0.0
	var v := clampf(vzn, 0.0, 1.0) if is_finite(vzn) else 0.0
	if regard > -10 and v < 0.5:
		return 0.0
	var hate := clampf(float(-regard) / 80.0, 0.0, 1.0)
	var drunk := clampf(float(drinks - TONDA_DRINKS + 1) / 3.0, 0.0, 1.0)
	return clampf((0.1 + 0.45 * hate + 0.2 * v) * (0.6 + 0.4 * drunk) * clampf(k, 0.0, 1.0), 0.0, 0.6)


func note(kind: String) -> void:
	if stats.has(kind):
		stats[kind] = mini(int(stats[kind]) + 1, COUNT_MAX)


# ------------------------------------------------------------------ HUD

static func _regard_word(id: String, regard: int) -> String:
	if regard >= 40:
		return "kamarádka" if fem(id) else "kamarád"
	if regard >= 15:
		return "dobrá známá" if fem(id) else "dobrý známý"
	if regard > -15:
		return "známá z hospody" if fem(id) else "známý z hospody"
	if regard > -40:
		return "nemusíme se"
	return "nesnášíme se"


static func _days_word(d: int) -> String:
	if d == 1:
		return "den"
	if d >= 2 and d <= 4:
		return "dny"
	return "dní"


## Soukromé řádky vlastníka: koho z hospody zná a jak, kdo mu dluží. Bez rodových značek (hooks je nepotřebuje).
func private_lines(n: String, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	if not bonds.has(n) or not is_finite(now):
		return out
	var parts := PackedStringArray()
	for id in IDS:
		var b := bond(n, id)
		if b.is_empty() or int(b["fam"]) < 15:
			continue
		parts.append("%s (%s)" % [nick(id), _regard_word(id, int(b["regard"]))])
	if not parts.is_empty():
		out.append("Štamgasti U Viaduktu: " + ", ".join(parts) + ".")
	var lb := bond(n, "mirek")
	if not lb.is_empty() and int(lb["loan"]) > 0:
		var d := maxi(day_of(now) - int(lb["loan_day"]), 0)
		out.append("Mirek mi dluží %d Kč (už %d %s)." % [int(lb["loan"]), d, _days_word(d)])
	return out


## Veřejné: kdo ze štamgastů má zákaz (ví to celá čtvrť).
func public_npc_lines(now: float) -> PackedStringArray:
	var out := PackedStringArray()
	for id in IDS:
		if npc_banned(id, now):
			out.append("%s má zákaz v hospodě U Viaduktu." % nick(id))
	return out


## Zapomenout postavu (odchod ze hry). Řeči o ní mizí také.
func forget(n: String) -> void:
	bonds.erase(n)
	var keep: Array = []
	for e in talk:
		if String(e["name"]) != n:
			keep.append(e)
	talk = keep


# ------------------------------------------------------------------ snímek

func to_dict() -> Dictionary:
	var bb := {}
	for n in bonds:
		bb[n] = (bonds[n] as Dictionary).duplicate(true)
	var nn := {}
	for id in npc:
		nn[id] = (npc[id] as Dictionary).duplicate()
	var tt: Array = []
	for e in talk:
		tt.append((e as Dictionary).duplicate())
	return {"version": VERSION, "seed": world_seed, "bonds": bb, "npc": nn, "talk": tt, "stats": stats.duplicate()}


static func _num(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))


static func _intlike(v) -> bool:
	return _num(v) and float(v) == floorf(float(v))


static func _int_in(v, lo: int, hi: int) -> bool:
	return _intlike(v) and float(v) >= float(lo) and float(v) <= float(hi)


static func _valid_bond(b) -> String:
	if typeof(b) != TYPE_DICTIONARY:
		return "bond_type"
	var ref := _new_bond()
	if (b as Dictionary).size() != ref.size():
		return "bond_keys"
	for k in ref:
		if not (b as Dictionary).has(k):
			return "bond_keys"
	if not _int_in(b["fam"], 0, FAM_MAX):
		return "bond_fam"
	if not _int_in(b["regard"], -REGARD_MAX, REGARD_MAX):
		return "bond_regard"
	if not _int_in(b["loan"], 0, LOAN_MAX):
		return "bond_loan"
	if not _int_in(b["flags"], 0, FLAGS_MAX):
		return "bond_flags"
	for k in ["last_day", "loan_day", "ask_day"]:
		if not _int_in(b[k], -DAY_ABS, DAY_ABS):
			return "bond_day"
	return ""


## "" = platný snímek, jinak kód chyby.
static func validate_snapshot(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "type"
	if not _intlike(d.get("version", -1)) or int(d.get("version", -1)) != VERSION:
		return "version"
	for k in d:
		if not ["version", "seed", "bonds", "npc", "talk", "stats"].has(k):
			return "keys"
	if not _int_in(d.get("seed", -1), 0, SEED_MAX):
		return "seed"
	var bb = d.get("bonds")
	var nn = d.get("npc")
	var tt = d.get("talk")
	var st = d.get("stats")
	if typeof(bb) != TYPE_DICTIONARY or typeof(nn) != TYPE_DICTIONARY or typeof(tt) != TYPE_ARRAY or typeof(st) != TYPE_DICTIONARY:
		return "sections"
	if (bb as Dictionary).size() > MAX_PEOPLE or (tt as Array).size() > TALK_MAX:
		return "size"
	for n in bb:
		if not _valid_name(n) or typeof(bb[n]) != TYPE_DICTIONARY:
			return "bond_name"
		for id in bb[n]:
			if not is_regular(id):
				return "bond_id"
			var e := _valid_bond(bb[n][id])
			if e != "":
				return e
	if (nn as Dictionary).size() != IDS.size():
		return "npc"
	for id in nn:
		if not is_regular(id) or typeof(nn[id]) != TYPE_DICTIONARY or (nn[id] as Dictionary).size() != 1:
			return "npc"
		var bu = nn[id].get("ban_until")
		if not _num(bu) or absf(float(bu)) > T_ABS:
			return "npc"
	for e in tt:
		if typeof(e) != TYPE_DICTIONARY or (e as Dictionary).size() != 3:
			return "talk"
		if not _valid_name(e.get("name")) or typeof(e.get("kind")) != TYPE_STRING or not TALK_KINDS.has(String(e["kind"])):
			return "talk"
		if not _int_in(e.get("day"), -DAY_ABS, DAY_ABS):
			return "talk"
	for k in st:
		if typeof(k) != TYPE_STRING or not _int_in(st[k], 0, LOAN_MAX * 100):
			return "stats"
	return ""


## Striktní načtení: nevalidní snímek se odmítne celý (štamgasti nikoho neznají) a vrátí false. {} = čistý start.
func from_dict(d) -> bool:
	world_seed = 0
	bonds = {}
	talk = []
	_reset_npc()
	for k in stats:
		stats[k] = 0
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		return true
	var err := validate_snapshot(d)
	if err != "":
		push_warning("PubRegulars: neplatný snapshot (%s) – štamgasti začínají načisto." % err)
		return false
	world_seed = int(d["seed"])
	for n in d["bonds"]:
		var row := {}
		for id in d["bonds"][n]:
			var b: Dictionary = d["bonds"][n][id]
			row[String(id)] = {"fam": int(b["fam"]), "regard": int(b["regard"]), "last_day": int(b["last_day"]),
				"loan": int(b["loan"]), "loan_day": int(b["loan_day"]), "ask_day": int(b["ask_day"]), "flags": int(b["flags"])}
		bonds[String(n)] = row
	for id in d["npc"]:
		npc[String(id)] = {"ban_until": float(d["npc"][id]["ban_until"])}
	for e in d["talk"]:
		talk.append({"name": String(e["name"]), "kind": String(e["kind"]), "day": int(e["day"])})
	for k in d["stats"]:
		if stats.has(k):
			stats[k] = int(d["stats"][k])
	return true


static func _f(inp: Dictionary, k: String) -> float:
	var v = inp.get(k, 0.0)
	if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
		return clampf(float(v), 0.0, 1.0)
	return 0.0
