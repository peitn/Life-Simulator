extends RefCounted
## (Bez class_name – používá se přes preload, jako SlanderPolicy.)
## (d) Pravidla serveru a souhlas s konflikty mezi hráči.
##
## 1) Veřejný snímek pravidel obsahu serveru (co server povoluje): klient ho dostane hned po vstupu
##    a při každé změně nastavení hostitele. Snímek je jen informace pro hráče – o tom, co se ve hře
##    smí, rozhoduje dál výhradně server (NetSession.handle_command a validátor postavy).
## 2) PvP úrovně: každý hráč si volí, jaké ZÁMĚRNÉ konflikty od jiných HRÁČŮ přijímá
##    (off = žádné, soft = mírné, open = i tvrdé). Server má vlastní strop. Efektivní úroveň mezi dvěma
##    hráči = min(útočník, cíl, server): kdo se chrání, nemůže sám útočit. NPC se to netýká (život
##    ve městě je drsný dál) a emergentní hádka z rozhovoru také ne – to je simulace, ne útok.
##
## Čisté statické funkce bez stavu – stav (volby hráčů, odklad snížení ochrany) drží NetSession.

## v2 (10. 12. 2026): klíč "prejudice" (předsudky kvůli identitě: full / muted / off). Klient v1 snímek v2 odmítne
## celý (přesná sada klíčů) – klient i server jsou vždy stejné verze hry, ne nekompatibilní mix.
const VERSION := 2

const PVP_OFF := "off"
const PVP_SOFT := "soft"
const PVP_OPEN := "open"
const PVP_MODES := [PVP_OFF, PVP_SOFT, PVP_OPEN]
const PVP_DEFAULT := PVP_SOFT
const PVP_LABELS := {
	"off": "Žádné konflikty s jinými hráči",
	"soft": "Jen mírné (výčitky, mlčení, konfrontace)",
	"open": "Plné (i urážky, manipulace, pomluvy, vyražení dveří)",
}
## Krátké štítky pro seznam hráčů.
const PVP_SHORT := {"off": "bez konfliktů", "soft": "mírné konflikty", "open": "plné konflikty"}

## Po vlastním záměrném konfliktu s jiným hráčem se ochrana nedá snížit hned (urazit a schovat se).
## Zvýšení ochrany platí vždy okamžitě.
const RETREAT_LOCK_SECONDS := 90.0

const TIER_NONE := 0
const TIER_SOFT := 1
const TIER_HARSH := 2

## Mírné: nepříjemné, ale jde o vyjádření (výčitka, mlčení, vyříkat si drby, konfrontace kvůli nevěře).
## „Říct oběti s odstupem“ (tell_victim_cold) je mírná – nese to i chlad posluchače vůči oběti.
const SOFT_ACTIONS := ["reproach", "stonewalling", "confront_gossip", "confront_cheating", "tell_victim_cold"]
## Tvrdé: zraňování a manipulace (urážka, vyvolávání viny, přehazování viny, citové vydírání),
## pomluva (posuzuje se podle OBĚTI – soka, ne posluchače), vynesení tajemství z polikliniky (taky podle oběti)
## a vyražení dveří, za kterými je postava.
const HARSH_ACTIONS := ["insult", "guilt_trip", "blame_shift", "emotional_blackmail", "slander_rival", "force_door", "out_clinic"]
## Vždy povolené: odchod ze vztahu, smír a odvolání souhlasu nikdy neblokuje nastavení druhého.
const ALWAYS_ALLOWED := ["break_up", "clear_air", "apologize", "bury_hatchet", "intimacy_withdraw", "deny_gossip"]

## Klíče veřejného snímku (přesná sada – nic navíc, nic méně).
const RULE_KEYS := ["v", "mental_health", "prejudice", "addiction", "sh_ed_topics", "adult_intimacy", "pvp_max"]
const MH_MODES := ["full", "muted", "off"]
const MH_TEXT := {"full": "plně", "muted": "ztlumeně", "off": "vypnuto"}
## Předsudky kvůli identitě – stejné tři úrovně (index 0 = nejvíc obsahu). Shodné s GameSettings.PREJ_MODES.
const PREJ_MODES := ["full", "muted", "off"]
const PREJ_TEXT := {"full": "plně (i odmítnutí a vyzrazení)", "muted": "ztlumeně (bez odmítnutí)", "off": "vypnuto (okolí přijímá)"}
const TOPIC_TEXT := {
	"mental_health": "duševní zdraví",
	"prejudice": "předsudky kvůli identitě (odmítnutí, vyzrazení)",
	"addiction": "závislosti (alkohol, hazard)",
	"sh_ed_topics": "sebepoškozování a poruchy příjmu potravy (jen přes emoce a vztahy)",
	"adult_intimacy": "dobrovolná intimita dospělých (mimo záběr)",
}


# ---------------------------------------------------------------- PvP

static func valid_mode(m: Variant) -> bool:
	return typeof(m) == TYPE_STRING and PVP_MODES.has(String(m))


static func rank(m: Variant) -> int:
	if not valid_mode(m):
		return 0
	return PVP_MODES.find(String(m))


static func lower(a: Variant, b: Variant) -> String:
	return PVP_MODES[mini(rank(a), rank(b))]


## Úroveň záměrného konfliktu akce (0 = není konflikt).
static func action_tier(action_id: Variant) -> int:
	if typeof(action_id) != TYPE_STRING and typeof(action_id) != TYPE_STRING_NAME:
		return TIER_NONE
	var a := String(action_id)
	if ALWAYS_ALLOWED.has(a):
		return TIER_NONE
	if HARSH_ACTIONS.has(a):
		return TIER_HARSH
	if SOFT_ACTIONS.has(a):
		return TIER_SOFT
	return TIER_NONE


## Proč akce mezi dvěma HRÁČI nejde ("" = jde): "server" / "self" / "target". Pořadí důvodů je
## pevné (nejdřív server, pak vlastní volba, pak cíl), aby hláška byla vždy stejná a poctivá.
static func block(actor_mode: Variant, target_mode: Variant, server_max: Variant, tier: int) -> String:
	if tier <= TIER_NONE:
		return ""
	if rank(server_max) < tier:
		return "server"
	if rank(actor_mode) < tier:
		return "self"
	if rank(target_mode) < tier:
		return "target"
	return ""


## Text odmítnutí pro hráče. target_name = křestní jméno cílové postavy (u pomluvy oběti).
static func block_text(reason: String, tier: int, actor_mode: Variant, target_mode: Variant, server_max: Variant, target_name := "") -> String:
	var tn := target_name if target_name != "" else "Ta postava"
	match reason:
		"server":
			if rank(server_max) == 0:
				return "Tenhle server konflikty mezi hráči nepovoluje."
			return "Tenhle server povoluje mezi hráči jen mírné konflikty – tohle je za hranou."
		"self":
			if rank(actor_mode) == 0:
				return "Máš vypnuté konflikty s jinými hráči (Nastavení → Konflikty s jinými hráči). Kdo se chrání, sám neútočí."
			return "Máš nastavené jen mírné konflikty s jinými hráči – na tohle bys musel(a) přijmout i plné."
		"target":
			if rank(target_mode) == 0:
				return "%s patří hráči, který nechce konflikty s jinými hráči." % tn
			return "%s patří hráči, který od jiných hráčů přijímá jen mírné konflikty." % tn
	return ""


# ---------------------------------------------------------------- veřejný snímek pravidel

## Snímek z GameSettings serveru (nebo z čehokoli s get_value). Bez nastavení = výchozí hodnoty.
static func snapshot(gs: Object, pvp_max: Variant) -> Dictionary:
	var mh := "full"
	var prej := "full"
	var addiction := true
	var sh_ed := false
	var intimacy := false
	if gs != null and gs.has_method("get_value"):
		var v: Variant = gs.get_value("mental_health")
		if typeof(v) == TYPE_STRING and MH_MODES.has(String(v)):
			mh = String(v)
		var pv: Variant = gs.get_value("prejudice")
		if typeof(pv) == TYPE_STRING and PREJ_MODES.has(String(pv)):
			prej = String(pv)
		addiction = bool(gs.get_value("addiction"))
		sh_ed = bool(gs.get_value("sh_ed_topics"))
		intimacy = bool(gs.get_value("adult_intimacy"))
	return {
		"v": VERSION,
		"mental_health": mh,
		"prejudice": prej,
		"addiction": addiction,
		"sh_ed_topics": sh_ed,
		"adult_intimacy": intimacy,
		"pvp_max": String(pvp_max) if valid_mode(pvp_max) else PVP_OPEN,
	}


## Striktní kontrola snímku na klientu: přesná sada klíčů, typy, povolené hodnoty. {} = zahodit.
static func validate(snap: Variant) -> Dictionary:
	if typeof(snap) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = snap
	if d.size() != RULE_KEYS.size():
		return {}
	for k in d.keys():
		if typeof(k) != TYPE_STRING or not RULE_KEYS.has(String(k)):
			return {}
	if typeof(d["v"]) != TYPE_INT or int(d["v"]) != VERSION:
		return {}
	if typeof(d["mental_health"]) != TYPE_STRING or not MH_MODES.has(String(d["mental_health"])):
		return {}
	if typeof(d["prejudice"]) != TYPE_STRING or not PREJ_MODES.has(String(d["prejudice"])):
		return {}
	for b in ["addiction", "sh_ed_topics", "adult_intimacy"]:
		if typeof(d[b]) != TYPE_BOOL:
			return {}
	if not valid_mode(d["pvp_max"]):
		return {}
	return {
		"v": VERSION,
		"mental_health": String(d["mental_health"]),
		"prejudice": String(d["prejudice"]),
		"addiction": bool(d["addiction"]),
		"sh_ed_topics": bool(d["sh_ed_topics"]),
		"adult_intimacy": bool(d["adult_intimacy"]),
		"pvp_max": String(d["pvp_max"]),
	}


## Řádky pro zobrazení pravidel serveru (bez rozdílů).
static func describe(rules: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if rules.is_empty():
		return out
	out.append("Duševní zdraví: %s" % MH_TEXT.get(String(rules["mental_health"]), "?"))
	out.append("Předsudky kvůli identitě: %s" % PREJ_TEXT.get(String(rules.get("prejudice", "")), "?"))
	out.append("Závislosti: %s" % ("ano" if bool(rules["addiction"]) else "ne"))
	out.append("Sebepoškozování a poruchy příjmu potravy: %s" % ("ano (jen přes emoce a vztahy)" if bool(rules["sh_ed_topics"]) else "ne"))
	out.append("Intimita dospělých: %s" % ("ano (mimo záběr)" if bool(rules["adult_intimacy"]) else "ne"))
	out.append("Konflikty mezi hráči nejvýš: %s" % String(PVP_SHORT.get(String(rules["pvp_max"]), "?")))
	return out


## Co server povoluje navíc oproti mému nastavení ("more") a co má vypnuté, i když já ne ("less").
static func differences(rules: Dictionary, local_gs: Object) -> Dictionary:
	var more: Array = []
	var less: Array = []
	if rules.is_empty():
		return {"more": more, "less": less}
	var mine := snapshot(local_gs, PVP_OPEN)
	var srv_mh := MH_MODES.find(String(rules["mental_health"]))
	var my_mh := MH_MODES.find(String(mine["mental_health"]))
	# Index 0 = full (nejvíc), 2 = off (nejmíň).
	if srv_mh < my_mh:
		more.append(TOPIC_TEXT["mental_health"])
	elif srv_mh > my_mh:
		less.append(TOPIC_TEXT["mental_health"])
	var srv_pj := PREJ_MODES.find(String(rules.get("prejudice", "full")))
	var my_pj := PREJ_MODES.find(String(mine["prejudice"]))
	if srv_pj < my_pj:
		more.append(TOPIC_TEXT["prejudice"])
	elif srv_pj > my_pj:
		less.append(TOPIC_TEXT["prejudice"])
	for k in ["addiction", "sh_ed_topics", "adult_intimacy"]:
		if bool(rules[k]) and not bool(mine[k]):
			more.append(TOPIC_TEXT[k])
		elif not bool(rules[k]) and bool(mine[k]):
			less.append(TOPIC_TEXT[k])
	return {"more": more, "less": less}


## Hláška po vstupu na server (a po změně pravidel). Poctivě: server rozhoduje o simulaci,
## moje nastavení jen o tom, co se ukazuje na mé obrazovce.
static func join_notice(rules: Dictionary, local_gs: Object, my_pvp: Variant) -> String:
	if rules.is_empty():
		return ""
	var diff := differences(rules, local_gs)
	var parts: Array = []
	if not Array(diff["more"]).is_empty():
		parts.append("Server má zapnutá témata, která máš ty vypnutá: %s. Efekty na tvé obrazovce (rušivé myšlenky, zkreslení) se řídí tvým nastavením, ale postavy ostatních je tu mohou prožívat." % ", ".join(diff["more"]))
	if not Array(diff["less"]).is_empty():
		parts.append("Server má vypnuto: %s – tyhle věci tu nejdou nikomu." % ", ".join(diff["less"]))
	var eff := lower(my_pvp, rules["pvp_max"])
	parts.append("Konflikty s jinými hráči: %s (tvoje volba %s, strop serveru %s)." % [
		String(PVP_SHORT[eff]), String(PVP_SHORT.get(String(my_pvp), PVP_SHORT[PVP_DEFAULT])), String(PVP_SHORT[String(rules["pvp_max"])])])
	return " ".join(parts)


# ---------------------------------------------------------------- stav ochrany hráče (server → vlastník)

## Verze paketu potvrzeného stavu PvP ochrany (samostatná, snímek pravidel má VERSION).
const PVP_STATE_VERSION := 1
const PVP_STATE_KEYS := ["v", "mode", "pending", "secs"]
## Strop odpočtu v paketu (odklad je 90 s; rezerva pro prodloužení dalším útokem, ale nic absurdního).
const PVP_STATE_MAX_SECS := 600
## Jak dlouho po odeslání volby panel jen „čeká na potvrzení“, než řekne, že volba neplatí.
const PREF_CONFIRM_SECONDS := 3.0


## Potvrzený stav ochrany hráče na serveru: mode = co platí teď, pending = požadovaná vyšší ochrana,
## která čeká po vlastním útoku ("" = nic nečeká), secs = zbývající celé sekundy (0 bez odkladu).
static func pvp_state(current: Variant, pending: Variant = "", secs: Variant = 0) -> Dictionary:
	var m := String(current) if valid_mode(current) else PVP_DEFAULT
	# Čekat smí jen VYŠŠÍ ochrana (nižší rank) – snížení platí vždy hned (Gemini #1, pojistka).
	var p := String(pending) if valid_mode(pending) and rank(pending) < rank(m) else ""
	var s := 0
	if p != "" and (typeof(secs) == TYPE_INT or typeof(secs) == TYPE_FLOAT):
		s = clampi(int(ceil(float(secs))), 1, PVP_STATE_MAX_SECS)
	return {"v": PVP_STATE_VERSION, "mode": m, "pending": p, "secs": s}


## Striktní kontrola na klientu: přesná sada klíčů a typů, pending jen vyšší ochrana (nižší rank)
## než mode, secs 1..MAX právě když něco čeká. {} = zahodit.
static func validate_pvp_state(st: Variant) -> Dictionary:
	if typeof(st) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = st
	if d.size() != PVP_STATE_KEYS.size():
		return {}
	for k in d.keys():
		if typeof(k) != TYPE_STRING or not PVP_STATE_KEYS.has(String(k)):
			return {}
	if typeof(d["v"]) != TYPE_INT or int(d["v"]) != PVP_STATE_VERSION:
		return {}
	if not valid_mode(d["mode"]) or typeof(d["pending"]) != TYPE_STRING or typeof(d["secs"]) != TYPE_INT:
		return {}
	var p := String(d["pending"])
	var s := int(d["secs"])
	if p == "":
		if s != 0:
			return {}
	else:
		if not valid_mode(p) or rank(p) >= rank(d["mode"]) or s < 1 or s > PVP_STATE_MAX_SECS:
			return {}
	return {"v": PVP_STATE_VERSION, "mode": String(d["mode"]), "pending": p, "secs": s}


# ---------------------------------------------------------------- panel Nastavení

## Volby nastavení, o kterých v multiplayeru rozhoduje server (simulace světa).
const SERVER_KEYS := ["mental_health", "prejudice", "addiction", "sh_ed_topics", "adult_intimacy", "server_pvp_max"]

## Rozsah volby podle režimu sítě: "local" (offline – platí pro mou hru), "server" (hostuji – platí
## pro celý server), "display" (klient – jen moje obrazovka, svět řídí server), "host_only" (strop
## konfliktů na klientu – určuje hostitel), "player" (moje PvP volba – posílá se serveru),
## "" = volba se sítí nesouvisí (grafika, zvuk, UI).
static func scope(key: String, net_mode: String) -> String:
	if key == "pvp_pref":
		return "player" if net_mode in ["host", "client"] else "local"
	if not SERVER_KEYS.has(key):
		return ""
	match net_mode:
		"host", "dedicated":
			return "server"
		"client":
			return "host_only" if key == "server_pvp_max" else "display"
	return "local"


## Krátká poznámka k volbě v panelu podle rozsahu ("" = žádná).
static func scope_note(key: String, net_mode: String) -> String:
	match scope(key, net_mode):
		"server":
			return "Hostuješ: platí pro celý server, hráči dostanou změnu hned."
		"display":
			if key == "mental_health":
				return "Na serveru řídí simulaci hostitel; tady si nastavuješ jen to, co uvidíš (myšlenky, zkreslení)."
			if key == "prejudice":
				return "Na serveru rozhoduje hostitel (jak okolí reaguje na coming out); tvoje volba platí, až budeš hrát sám/sama nebo hostovat."
			return "Na serveru rozhoduje hostitel; tvoje volba platí, až budeš hrát sám/sama nebo hostovat."
		"host_only":
			return "Strop určuje hostitel tohoto serveru."
		"player":
			return "Posílá se serveru; platí oběma směry."
	return ""


## Text sekce „Server a hráči“. view = NetSession.rules_view() (nebo {} = offline bez sítě).
## Vrací {"title": String, "lines": PackedStringArray}. Čistá funkce – testovatelná bez UI.
static func panel_lines(view: Dictionary, local_gs: Object) -> Dictionary:
	var out := PackedStringArray()
	var nm := String(view.get("mode", "offline"))
	var n := int(view.get("players", 0))
	# Vstup se znovu validuje – panel nikdy nespadne na neúplném nebo podvrženém slovníku.
	var rules := validate(view.get("rules", {}))
	var st := validate_pvp_state(view.get("pvp", {}))
	match nm:
		"host":
			out.append("Hostuješ – tvoje nastavení obsahu platí pro celý server. Připojení: %d %s." % [n, _players_word(n)])
		"dedicated":
			out.append("Dedikovaný server – pravidla podle jeho nastavení. Připojení: %d %s." % [n, _players_word(n)])
		"client":
			if rules.is_empty():
				return {"title": "Server a hráči", "lines": PackedStringArray(["Připojuji se – pravidla serveru ještě nedorazila."])}
			out.append("Jsi připojen(a) k serveru. Na serveru: %d %s." % [n, _players_word(n)])
		_:
			var cap := PVP_OPEN
			if local_gs != null and local_gs.has_method("get_value") and valid_mode(local_gs.get_value("server_pvp_max")):
				cap = String(local_gs.get_value("server_pvp_max"))
			out.append("Hraješ sám/sama. Volby níže platí pro tvou hru; strop konfliktů mezi hráči (%s) se použije, až budeš hostovat." % String(PVP_SHORT[cap]))
			return {"title": "Server a hráči", "lines": out}
	for l in describe(rules):
		out.append("• " + l)
	if nm == "client":
		var diff := differences(rules, local_gs)
		if not Array(diff["more"]).is_empty():
			out.append("Server má zapnuto, co ty ne: %s. Postavy ostatních to tu mohou prožívat; tvoje obrazovka se řídí tvým nastavením." % ", ".join(diff["more"]))
		if not Array(diff["less"]).is_empty():
			out.append("Server má vypnuto: %s – tady to nejde nikomu." % ", ".join(diff["less"]))
	if not st.is_empty() and not rules.is_empty():
		var cur := String(st["mode"])
		var eff := lower(cur, rules["pvp_max"])
		var line := "Tvoje ochrana na serveru: %s" % String(PVP_SHORT[cur])
		if eff != cur:
			line += " → platí %s (strop serveru)" % String(PVP_SHORT[eff])
		out.append(line + ".")
		if String(st["pending"]) != "":
			var when := "za %d s" % int(st["secs"]) if int(st["secs"]) > 1 else "každým okamžikem"
			out.append("Čeká: %s %s – po vlastním útoku na jiného hráče se nejde hned schovat; další útok lhůtu prodlouží." % [
				String(PVP_SHORT[String(st["pending"])]), when])
		var pref: Variant = view.get("pref", "")
		if valid_mode(pref) and String(pref) != cur and String(pref) != String(st["pending"]):
			# Do PREF_CONFIRM_SECONDS od odeslání jen čekáme (síť) – teprve pak poctivě „neplatí“ (Gemini #2).
			var age := float(view.get("pref_age", 1.0e9)) if typeof(view.get("pref_age", 0)) in [TYPE_INT, TYPE_FLOAT] else 1.0e9
			if age < PREF_CONFIRM_SECONDS:
				out.append("Tvoje volba (%s) se posílá serveru – čekám na potvrzení." % String(PVP_SHORT[String(pref)]))
			else:
				out.append("Tvoje volba (%s) na serveru neplatí – server změnu nepřijal (nejspíš příliš rychlé přepínání). Zkus ji zvolit znovu za chvíli." % String(PVP_SHORT[String(pref)]))
	return {"title": "Server a hráči", "lines": out}


static func _players_word(n: int) -> String:
	if n == 1:
		return "hráč"
	if n >= 2 and n <= 4:
		return "hráči"
	return "hráčů"
