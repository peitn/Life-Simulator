extends RefCounted
## ChoiceStrain – „zúžené volby“ pod úzkostí (osa (a) jádro, 4. 12. 2026).
##
## Proč: úzkost, sociální strach, deprese a zkušenost s konkrétním člověkem (trauma, zrada) dělají některé
## věty těžšími než jiné – zavolat si s někým jde, ale říct mu „rozcházím se“ nebo „potřebuju pomoc“ ne.
## Hra to ukazuje v duchu Disco Elysium / Celeste: volby zůstávají VIDITELNÉ a VOLITELNÉ, jen jsou slovně
## označené jako těžké, a když je hráč přesto zvolí, postava se může na chvíli zaseknout („slova nejdou ven“).
##
## Pravidla (záruky, které hlídá test tests/test_choice_strain):
## - Nic se nezakazuje ani neskrývá. Zaseknutí je krátká chvíle, další pokus je vždy snazší (šance se půlí)
##   a po MAX_FAILS zaseknutích u téže osoby a druhu věty to vždy projde – cesta nikdy není uzavřená.
## - Vždy volné (nikdy se nezaseknou): vyhledat pomoc, ODVOLAT SOUHLAS s intimitou, ROZCHOD, odpovědi na návrhy
##   jiných hráčů (consent_by), cokoli použitelného během panické ataky, uklidnění druhého v atace,
##   samostatné copingy. Manipulativní a zraňující akce (urážka, citové vydírání, pomluva…) modul vůbec
##   neřeší – úzkost je nemá ani chránit, ani zvýhodňovat.
## - Nastavení obsahu: duševní zdraví vypnuto → napětí 0 (nic se neoznačuje); ztlumeno → napětí ×0,5 a
##   jen slovní označení, žádné zaseknutí; plně → označení i zaseknutí.
## - Žádná čísla v UI: hráč vidí jen slova („těžké – může se zaseknout“). Stupně počítá jen autorita
##   (offline / server) a posílá je jen vlastníkovi postavy v soukromém detailu.
## - Modul je čistý: nečte čas ani RNG sám, nic neukládá na disk. Běhový záznam pokusů (StrainLog) drží
##   SimAgent a neukládá se (po načtení hry se okno pokusů začne znovu – záruky platí i tak).

const KIND_CONTACT := "contact"   # navázat kontakt (povídat si)
const KIND_EXPOSE := "expose"     # odhalit se (svěřit se, pozvat na rande, omluvit se, přiznat…)
const KIND_ASSERT := "assert"     # postavit se (vyříkat si to, konfrontovat, popřít; rozchod je vždy volný)
const KINDS := [KIND_CONTACT, KIND_EXPOSE, KIND_ASSERT]

## Které hráčovy příkazy mají „váhu řeči“. Vše ostatní je mimo modul (stupeň 0).
const ACTION_KIND := {
	"chat": KIND_CONTACT,
	"confide": KIND_EXPOSE, "ask_out": KIND_EXPOSE, "flirt": KIND_EXPOSE, "apologize": KIND_EXPOSE,
	"bury_hatchet": KIND_EXPOSE, "intimacy_offer": KIND_EXPOSE,
	"confess_debt": KIND_EXPOSE, "confess_gambling": KIND_EXPOSE, "confess_hustle": KIND_EXPOSE,
	"clear_air": KIND_ASSERT, "confront_cheating": KIND_ASSERT,
	"confront_gossip": KIND_ASSERT, "deny_gossip": KIND_ASSERT, "reproach": KIND_ASSERT,
}

## Výslovně vždy volné (dokumentace + pojistka, kdyby je někdo přidal do ACTION_KIND).
## Rozchod patří sem stejně jako odvolání souhlasu (audit Gemini 4. 12.): odejít ze vztahu – i z toxického –
## musí jít vždy napoprvé; ServerRules ho také vede mezi akcemi, které jdou vždy.
const ALWAYS_FREE := ["seek_help", "therapy_book_public", "therapy_book_private", "therapy_session", "med_book_public", "med_book_private", "med_visit", "med_take", "med_calm", "therapy_cancel", "intimacy_withdraw", "break_up", "comfort_panic", "breathe", "cancel", "hesitate", "panic"]

## Hranice stupňů: 0 volná / 1 nesvůj / 2 těžké / 3 skoro to nejde.
const TIER_EDGES := [0.3, 0.5, 0.72]
## Šance zaseknutí podle stupně (jen v plném režimu). Strop 50 %: nikdy jistota.
const CHOKE_P := [0.0, 0.12, 0.3, 0.5]
## Po tolika zaseknutích u téže osoby a druhu v okně to vždy projde.
const MAX_FAILS := 2
## Okno, ve kterém se pokusy počítají (herní minuty).
const WINDOW := 120.0
## Příprava (dech / procházka / deník dokončené z víc než poloviny) platí tolik herních minut…
const STEADY_MIN := 45.0
## …a sníží napětí o tolik.
const STEADY_RELIEF := 0.15
const STEADY_COPINGS := ["breathe", "walk", "journal"]
const MAX_LOG := 16

const HINTS := ["", "  (nesvůj)", "  (těžké – může se zaseknout)", "  (skoro to nejde ze sebe dostat)"]
const TIER_WORDS := ["volné", "nesvůj", "těžké", "skoro to nejde"]

## Soukromá myšlenka po zaseknutí: bez sebeobviňování, vždy s cestou dál. „(a)“ doplní Grammar.form.
const CHOKE_THOUGHTS := {
	KIND_CONTACT: ["Chtěl(a) jsem něco říct a hlava byla najednou prázdná. To se stává.",
		"Nádech. Zkusím to znovu – napodruhé to bývá lehčí."],
	KIND_EXPOSE: ["Bylo to na jazyku, a pak strach, co si pomyslí. Nemusí to být hned.",
		"Zase jsem couvl(a). Ale potřeba zůstává, a to je v pořádku. Zkusím to znovu."],
	KIND_ASSERT: ["Srdce bušilo, tak jsem to spolkl(a). To, co cítím, má pořád smysl.",
		"Nevyšlo to ze mě. Nádech, a příště to řeknu – klidně jen jednou větou."],
}
## Co postava nahlas řekne, když se zasekne (veřejná replika – pozorovatelné chování, ne diagnóza).
const CHOKE_LINES := {
	KIND_CONTACT: ["Ehm… nic. Nic, to je dobrý.", "Já jen… ne, nic."],
	KIND_EXPOSE: ["Chtěl(a) jsem ti říct… Ale to je jedno.", "Víš co, to počká."],
	KIND_ASSERT: ["Musíme si… Ne, nic. Zapomeň na to.", "Hele, já… Nic, v pohodě."],
}
const OVERCOME_THOUGHTS := ["Bylo to těžké, ale řekl(a) jsem to.", "Třásl(a) jsem se, a stejně to šlo."]


static func _f01(v: Variant) -> float:
	if not (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT):
		return 0.0
	var x := float(v)
	if is_nan(x) or is_inf(x):
		return 0.0
	return clampf(x, 0.0, 1.0)


## Druh věty pro akci, "" = mimo modul (vždy volné).
static func kind_of(act: Dictionary) -> String:
	var id := String(act.get("id", ""))
	if id == "" or ALWAYS_FREE.has(id):
		return ""
	# Odpověď na návrh jiného hráče rozhodl hráč už odpovědí – nesmí se „zaseknout“.
	if String(act.get("consent_by", "")) != "" or bool(act.get("usable_in_panic", false)):
		return ""
	if bool(act.get("involuntary", false)) or bool(act.get("system", false)):
		return ""
	return String(ACTION_KIND.get(id, ""))


static func is_strainable(act: Dictionary) -> bool:
	return kind_of(act) != ""


## Napětí 0..1 pro druh věty.
## ctx: arousal (averzivní aktivace 0..1), social (sociální obtížnost 0..1), low (tíha deprese 0..1),
##      person (zátěž vázaná na tuhle osobu 0..1), k (režim obsahu 0..1), steady (příprava, bool).
static func strain(kind: String, ctx: Dictionary) -> float:
	if not KINDS.has(kind):
		return 0.0
	var k := _f01(ctx.get("k", 1.0))
	if k <= 0.0:
		return 0.0
	var a := _f01(ctx.get("arousal", 0.0))
	var s := _f01(ctx.get("social", 0.0))
	var l := _f01(ctx.get("low", 0.0))
	var p := _f01(ctx.get("person", 0.0))
	var base := 0.0
	var pw := 0.85
	match kind:
		KIND_CONTACT:
			base = 0.75 * s + 0.25 * a
			pw = 0.7
		KIND_EXPOSE:
			# Odhalit se: strach z odmítnutí + „nemám na to“ v depresi.
			base = 0.55 * s + 0.25 * a + 0.35 * l
		KIND_ASSERT:
			# Postavit se: tělesná aktivace (bušící srdce) víc než sociální strach.
			base = 0.5 * a + 0.35 * s + 0.15 * l
	base = clampf(base, 0.0, 1.0)
	# Zátěž vázaná na konkrétního člověka se skládá jako „měkké nebo“ (výsledek zůstává v 0..1).
	base = 1.0 - (1.0 - base) * (1.0 - p * pw)
	# Jen skutečné true (vadná data – řetězec, pole, null – se neberou jako příprava a nepadají).
	var st = ctx.get("steady", false)
	if typeof(st) == TYPE_BOOL and st:
		base -= STEADY_RELIEF
	return clampf(base * k, 0.0, 1.0)


static func tier(s: float) -> int:
	if is_nan(s):
		return 0
	var t := 0
	for e in TIER_EDGES:
		if s >= float(e):
			t += 1
	return t


## Šance zaseknutí. fails = zaseknutí u téže osoby a druhu v okně WINDOW.
static func choke_chance(t: int, fails: int) -> float:
	t = clampi(t, 0, 3)
	if fails >= MAX_FAILS:
		return 0.0
	return float(CHOKE_P[t]) * pow(0.5, maxi(fails, 0))


static func log_key(kind: String, who_uid: String) -> String:
	return kind + "|" + who_uid.substr(0, 64)


static func hint(t: int) -> String:
	return HINTS[clampi(t, 0, 3)]


static func choke_thought(kind: String, fails: int) -> String:
	var arr: Array = CHOKE_THOUGHTS.get(kind, CHOKE_THOUGHTS[KIND_CONTACT])
	return String(arr[clampi(fails, 0, arr.size() - 1)])


static func choke_line(kind: String, fails: int) -> String:
	var arr: Array = CHOKE_LINES.get(kind, CHOKE_LINES[KIND_CONTACT])
	return String(arr[posmod(fails, arr.size())])


static func overcome_thought(fails: int) -> String:
	return String(OVERCOME_THOUGHTS[posmod(fails, OVERCOME_THOUGHTS.size())])


## Stupeň pro HUD ze soukromého detailu (strain_hud ze SimAgent; na klientu data od serveru – ověřuje typy).
## info = {"k": {kind: tier}, "who": {node_name: {kind: tier}}}.
static func hud_tier(info: Variant, action_id: String, who_node: String = "") -> int:
	if typeof(info) != TYPE_DICTIONARY:
		return 0
	var kind := kind_of({"id": action_id})
	if kind == "":
		return 0
	var who = info.get("who", {})
	if who_node != "" and typeof(who) == TYPE_DICTIONARY and who.has(who_node) and typeof(who[who_node]) == TYPE_DICTIONARY:
		var w: Dictionary = who[who_node]
		if w.has(kind) and (typeof(w[kind]) == TYPE_INT or typeof(w[kind]) == TYPE_FLOAT):
			return clampi(int(w[kind]), 0, 3)
	var gen = info.get("k", {})
	if typeof(gen) == TYPE_DICTIONARY and gen.has(kind) and (typeof(gen[kind]) == TYPE_INT or typeof(gen[kind]) == TYPE_FLOAT):
		return clampi(int(gen[kind]), 0, 3)
	return 0


## Je v soukromém detailu aspoň jedna těžká volba (stupeň ≥ 2)? Pro nabídku „nejdřív se nadechnout“.
static func any_hard(info: Variant) -> bool:
	if typeof(info) != TYPE_DICTIONARY:
		return false
	for src in [info.get("k", {})] + (info.get("who", {}).values() if typeof(info.get("who", {})) == TYPE_DICTIONARY else []):
		if typeof(src) != TYPE_DICTIONARY:
			continue
		for v in src.values():
			if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and int(v) >= 2:
				return true
	return false


## Běhový záznam pokusů jedné postavy (jen autorita; neukládá se, nereplikuje se).
class StrainLog:
	extends RefCounted
	var entries := {}          # log_key -> {"n": zaseknutí, "t": poslední zaseknutí}
	var rewarded := {}         # log_key -> čas poslední odměny za překonání (anti-farming)
	var steady_t := -1.0e12

	## Odměna za překonání těžké věty nejvýš jednou za WINDOW pro osobu a druh (spam příkazů nefarmí
	## zvládnutí ani dobrou náladu). Vrací true a zapíše čas, když se odměna smí dát.
	func reward_ok(key: String, now: float) -> bool:
		if not is_finite(now):
			return false
		if rewarded.has(key):
			var last := float(rewarded[key])
			if now >= last and now - last < WINDOW:
				return false
		rewarded[key] = now
		while rewarded.size() > MAX_LOG:
			var oldest := ""
			var ot := INF
			for kk in rewarded:
				if float(rewarded[kk]) < ot:
					ot = float(rewarded[kk])
					oldest = kk
			rewarded.erase(oldest)
		return true

	func fails(key: String, now: float) -> int:
		var e: Dictionary = entries.get(key, {})
		if e.is_empty() or not is_finite(now) or now - float(e["t"]) > WINDOW or now < float(e["t"]) - WINDOW:
			return 0
		return int(e["n"])

	func note_fail(key: String, now: float) -> void:
		if not is_finite(now):
			return
		var n := fails(key, now) + 1
		entries[key] = {"n": n, "t": now}
		while entries.size() > MAX_LOG:
			var oldest := ""
			var ot := INF
			for kk in entries:
				if float(entries[kk]["t"]) < ot:
					ot = float(entries[kk]["t"])
					oldest = kk
			entries.erase(oldest)

	func note_success(key: String) -> void:
		entries.erase(key)

	func steady(now: float) -> void:
		if is_finite(now):
			steady_t = now

	func is_steady(now: float) -> bool:
		return is_finite(now) and now >= steady_t and now - steady_t <= STEADY_MIN
