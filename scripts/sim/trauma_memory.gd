extends RefCounted
## TraumaMemory – traumatické zkušenosti, jejich spouštěče a cesta zotavení (3. 12. 2026).
##
## Proč: tvorba postavy umožňuje vybrat „těžké zkušenosti“ (CharacterData mind.traumas), ale ve hře
## byly jen textem. Skutečná stopa traumatu se projevuje v přítomnosti: určité situace (křik, rána,
## obálka s upomínkou, konkrétní člověk) vyvolají vlnu napětí dřív, než hlava stačí zareagovat; vrací
## se vtíravé vzpomínky a špatné sny; člověk se začne situacím vyhýbat – krátkodobě se uleví, ale strach
## tím zůstává živý. Pomáhá uzemnění (dech), bezpečí a blízcí lidé, psaní, odborná pomoc a bezpečné
## setkávání se spouštěči v malé síle. Model je inspirovaný PTSD, ale NENÍ to diagnóza ani nálepka.
##
## Model:
##   otisk (imprint) – jedna zkušenost: id profilu (spouštěče), zdroj „story“ (z příběhu postavy)
##                     nebo „event“ (vznikl ve hře), případně člověk, se kterým je spojený (uid);
##     sens      0..1  citlivost – jak silně spouštěče zasáhnou; vždy pomalu slábne (cesta nikdy uzavřená),
##                     zpracování slábnutí zrychlí;
##     processed 0..1  zpracování: opora, deník, terapie, uzemnění, bezpečná slabá expozice;
##     avoid     0..1  vyhýbání: roste z napětí bez zpracování; zesiluje reakce a brzdí zpracování;
##   arousal   0..1    sdílené napětí (hyperarousal) po vlně; odezní za pár hodin;
##   pending           kumulovaná zátěž z událostí ve hře, ze které otisk teprve může vzniknout –
##                     jedna událost obvykle nestačí, opakovaná nebo silná při vysokém stresu ano.
##
## Zásady (konvence psychiky, viz psyche_ext.gd):
##   - nic se nevynucuje ani nezakazuje: mění se jen chuť na akce a výběr lidí (násobiče v mezích);
##   - režim obsahu k: 1 = plně, 0,5 = tlumeně, 0 = vypnuto (násobiče přesně 1, žádné reakce, myšlenky
##     ani řádky); čas hojí i ve vypnutém režimu;
##   - žádné podrobnosti zkušenosti, žádné násilí v textu; vzpomínka je pojmenovaná pocitem a tělem;
##   - soukromé: nic nejde do veřejné replikace; vlastník vidí jen slova, nikdy čísla ani diagnózy;
##   - deterministické: žádná náhoda (volba věty a nočních můr podle hashe), testy i MP reprodukovatelné.
##
## Místa (5. 12. 2026): stopa, která vznikla VE HŘE u profilu vázaného na místo (place_bound), si pamatuje
## místo (Places – koupelna, ložnice, pokoj za dveřmi…). Vstup na to místo je slabší spouštěč „place“
## (jen při vstupu, ne setrvání); postava se mu ráda vyhne (planner volí objekt jinde, nikdy zákaz).
## Bezpečný návrat se slabou reakcí habituuje – místo se tím „vrací“. Stopy z příběhu místo NEMAJÍ:
## hra si z příběhu nevyvozuje, že „domov“ nebo „ložnice“ je nebezpečná.

const Places := preload("res://scripts/world/places.gd")

const MAX_IMPRINTS := 6
const MAX_STORY := 3
const MAX_PENDING := 6
const MAX_KEY := 64
const MAX_NAME := 64
const UNSET := -1.0e12
const SENS_TAU := 259200.0        # 180 dní – citlivost slábne vždy (zpracování až 2,5× rychleji)
const AROUSAL_TAU := 240.0        # napětí po vlně odezní za pár hodin
const LOAD_TAU := 43200.0         # kumulovaná zátěž bez otisku vyhasíná za ~30 dní
const AVOID_TAU := 43200.0        # vyhýbání bez napětí slábne za ~30 dní
const AVOID_GROW := 0.6           # za „den“ plného napětí (integrál napětí v čase) bez zpracování
const TRIGGER_GAP := 90.0         # plná reakce téhož otisku nejvýš jednou za 1,5 h
const THOUGHT_GAP := 120.0        # vtíravá vzpomínka nejvýš jednou za 2 h
const FLASH_MIN := 0.45           # od této síly reakce přichází vtíravá vzpomínka
const SAFE_MAX := 0.4             # slabá reakce v bezpečí = habituace
const ACQUIRE_LOAD := 1.0         # kumulovaná zátěž, od které vzniká otisk ze hry
const NIGHTMARE_MIN := 0.35
const NIGHTMARE_SHOW := 720.0     # moodlet „špatný sen“ do 12 h
const END := 0.03

## Druhy spouštěčů, které hra posílá (SimAgent.trauma_cue). „person“ = blízkost člověka spojeného s otiskem.
const CUE_KINDS := ["shouting", "insult", "bang", "door_forced", "debt_letter", "power_cut", "work_threat",
	"betrayal", "night_alone", "person", "place"]

## Profily zkušeností. cues = druh → váha; avoid_ids = akce, kterým se postava začne vyhýbat;
## avoid_social = obecný ústup z běžného kontaktu; summary = co ji v příběhu postavy může vyvolat (UI).
## Klíče odpovídají CharacterSchema.TRAUMAS (+ zkušenosti, které vznikají jen ve hře – event_only).
const PROFILES := {
	"ztrata_blizkeho": {"cues": {"night_alone": 1.0, "betrayal": 0.3}, "avoid_ids": [], "avoid_social": true,
		"summary": "ticho v noci o samotě, ztráty a odchody"},
	"rozchod": {"cues": {"betrayal": 1.0, "shouting": 0.35, "insult": 0.3}, "avoid_ids": ["flirt", "ask_out"], "avoid_social": false,
		"summary": "zrada, ostré hádky, ponížení", "place_bound": true},
	"sikana": {"cues": {"insult": 1.0, "shouting": 0.45}, "avoid_ids": [], "avoid_social": true,
		"summary": "urážky, výsměch, křik", "place_bound": true},
	"nehoda": {"cues": {"bang": 1.0, "door_forced": 0.8}, "avoid_ids": ["go_walk"], "avoid_social": false,
		"summary": "hlasité rány a nárazy", "place_bound": true},
	"vyhozeni": {"cues": {"work_threat": 1.0, "debt_letter": 0.45}, "avoid_ids": [], "avoid_social": false,
		"summary": "výtky v práci, nejistota peněz"},
	"chudoba": {"cues": {"debt_letter": 1.0, "power_cut": 0.85, "work_threat": 0.3}, "avoid_ids": [], "avoid_social": false,
		"summary": "upomínky, dopisy s dluhem, odpojené energie"},
	"domaci_nasili": {"cues": {"shouting": 1.0, "door_forced": 1.0, "bang": 0.7, "insult": 0.5}, "avoid_ids": [], "avoid_social": false,
		"summary": "křik, rány, vyražené dveře", "place_bound": true},
	"vyrazene_dvere": {"cues": {"door_forced": 1.0, "bang": 0.8, "shouting": 0.6}, "avoid_ids": [], "avoid_social": false,
		"summary": "rány do dveří, křik", "event_only": true, "place_bound": true},
}

## Čím zátěž ve hře byla – pro vzpomínku postavy, když se z ní stane stopa (Grok #633/2: důvod vzniku je vidět).
const EVENT_LABEL := {"vyrazene_dvere": "vyražené dveře", "vyhozeni": "vyhazov z práce", "chudoba": "hrozba vystěhování",
	"rozchod": "zrada", "domaci_nasili": "násilí doma", "sikana": "ponižování", "nehoda": "nehoda", "ztrata_blizkeho": "ztráta"}

## Vtíravé vzpomínky – pocitem a tělem, bez podrobností. {g} = rod postavy, {ng} = rod člověka {name}.
const FLASH := {
	"ztrata_blizkeho": ["V tom tichu je to prázdné místo slyšet nejvíc.", "Na chvíli jsem zapomněl{g}, že už tu není. A pak to přišlo znovu."],
	"rozchod": ["Zase to bodne – stejně jako tehdy, když se to rozpadlo.", "Ten tón hlasu… a najednou jsem zase tam, kde to skončilo."],
	"sikana": ["Ten smích za zády zní pořád stejně jako tehdy.", "Na vteřinu jsem zase ten, do koho se všichni strefují."],
	"nehoda": ["Ta rána. Srdce mi buší, jako by se to dělo znovu.", "Tělo ztuhne dřív, než pochopím, že se nic neděje."],
	"vyhozeni": ["Zase ten pocit, že můžu o všechno přijít ze dne na den.", "Stačí jedna věta od šéfa a jsem zase v té kanceláři."],
	"chudoba": ["Obálka ve schránce a žaludek se sevře. Zase to začíná?", "Počítám, co ještě prodat. Jako tehdy."],
	"domaci_nasili": ["Křik za stěnou a najednou je to zase tehdy doma.", "Chce se mi schovat a být úplně potichu. Jako dřív."],
	"vyrazene_dvere": ["Každá rána mi zní jako ty dveře, když je {name} vyrazil{ng}.", "Zase ten moment, kdy povolily dveře. Nejsem v bezpečí?"],
}
## Návrat na místo, kde se to stalo (spouštěč „place“) – bez podrobností, pocitem a tělem. {place} = jméno místa.
const PLACE_FLASH := ["Tady se to stalo. Tělo si to pamatuje líp než hlava.", "Stačí vejít a ramena se zvednou. Je to jen {place}. Teď je to jen {place}.",
	"Ten pokoj má pořád tu váhu. Dýchej – tohle je teď, ne tehdy."]
const PLACE_W := 0.8
const PLACE_INTENSITY := 0.55

const FLASH_GENERIC := ["Na vteřinu jsem zase tam. Dýchej – jsi tady, teď.", "Tělo reaguje dřív než hlava. Je to vzpomínka, ne přítomnost."]
const GROUNDING := ["Pět věcí, co vidím. Jsem tady, teď. Je to vzpomínka.", "Nádech, výdech. Vlna přijde a zase odejde.",
	"Mluvit o tom pomáhá. Pořád je to těžké, ale patří to mně, ne já tomu."]

var imprints: Array = []
var pending: Dictionary = {}
var arousal := 0.0
var arousal_t := UNSET
var tick_t := UNSET
var nightmare_day := -1
## Den, kdy už přišlo „ticho v noci o samotě“ (nejvýš jednou za noc).
var alone_day := -1
var nightmare_t := UNSET
var last_thought := UNSET
var vuln := 0.0


## Ladicí výpis bez citlivého obsahu (audit Gemini 3. 12.): print(stav) nikdy nevypíše druhy zkušeností,
## jména lidí ani texty – do logů, které hráči posílají s hlášením chyb, se nic soukromého nedostane.
func _to_string() -> String:
	return "TraumaMemory[stop: %d, rozpracovaných: %d, napětí: %.2f]" % [imprints.size(), pending.size(), arousal]


func is_empty() -> bool:
	return imprints.is_empty() and pending.is_empty() and arousal <= 0.0


func has_imprints() -> bool:
	return not imprints.is_empty()


static func _fin(v, lo: float, hi: float, dflt: float) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return dflt
	var f := float(v)
	if is_nan(f) or is_inf(f):
		return dflt
	return clampf(f, lo, hi)


static func _valid_key(s) -> bool:
	return typeof(s) == TYPE_STRING and String(s) != "" and String(s).length() <= MAX_KEY


## Krátký popis spouštěčů pro editor příběhu (bez detailů zkušenosti).
static func cue_summary(id: String) -> String:
	return String(PROFILES.get(id, {}).get("summary", ""))


static func story_ids() -> Array:
	var out: Array = []
	for id in PROFILES:
		if not bool(PROFILES[id].get("event_only", false)):
			out.append(id)
	return out


func find(id: String) -> Dictionary:
	for imp in imprints:
		if String(imp["id"]) == id:
			return imp
	return {}


static func _new_imprint(id: String, src: String, sens: float, processed: float, avoid: float, now: float) -> Dictionary:
	return {"id": id, "src": src, "who": "", "who_name": "", "sens": clampf(sens, 0.0, 1.0),
		"processed": clampf(processed, 0.0, 1.0), "avoid": clampf(avoid, 0.0, 1.0), "t": now, "since": now,
		"last_trig": UNSET, "count": 0, "place": "", "place_name": ""}


## Konfigurace z CharacterData (mind.traumas) a zranitelnosti (0..1, z predispozic úzkosti/deprese).
## keep_state = živá úprava v editoru: naučený stav zůstane, přidají se/odeberou jen otisky z příběhu.
func configure(ids, vulnerability: float, keep_state: bool) -> void:
	vuln = _fin(vulnerability, 0.0, 1.0, 0.0)
	if not keep_state:
		imprints = []
		pending = {}
		arousal = 0.0
		arousal_t = UNSET
		tick_t = UNSET
		nightmare_day = -1
		alone_day = -1
		nightmare_t = UNSET
		last_thought = UNSET
	var want: Array = []
	if typeof(ids) == TYPE_ARRAY:
		for x in ids:
			if typeof(x) == TYPE_STRING and PROFILES.has(String(x)) and not bool(PROFILES[String(x)].get("event_only", false)) \
					and not want.has(String(x)) and want.size() < MAX_STORY:
				want.append(String(x))
	var keep: Array = []
	for imp in imprints:
		if String(imp["src"]) == "story" and not want.has(String(imp["id"])):
			continue  # zkušenost odebraná v editoru: její stopa zmizí (rozhodnutí hráče)
		keep.append(imp)
	imprints = keep
	for id in want:
		var cur := find(id)
		if cur.is_empty():
			if imprints.size() >= MAX_IMPRINTS:
				_evict_weakest_event()
			if imprints.size() < MAX_IMPRINTS:
				# Starší zkušenost: částečně zpracovaná, citlivost podle zranitelnosti.
				imprints.append(_new_imprint(id, "story", 0.3 + 0.35 * vuln, 0.25, 0.15 * vuln, UNSET))
		elif String(cur["src"]) == "event":
			cur["src"] = "story"  # zkušenost z příběhu a ze hry se slévají do jedné stopy


# ------------------------------------------------------------------ časový vývoj

func _settle_arousal(now: float) -> void:
	if not is_finite(now):
		return
	if arousal_t <= UNSET + 1.0:
		arousal_t = now
		return
	var dt := now - arousal_t
	if dt <= 0.0:
		return
	# Vyhýbání roste z prožitého napětí bez zpracování: integrál napětí přes interval (exponenciální pokles).
	var lived := arousal * AROUSAL_TAU * (1.0 - exp(-dt / AROUSAL_TAU)) / 1440.0
	if lived > 0.0:
		for imp in imprints:
			var av := float(imp["avoid"])
			imp["avoid"] = clampf(av + lived * AVOID_GROW * (1.0 - float(imp["processed"])) * (1.0 - av), 0.0, 1.0)
	arousal = arousal * exp(-dt / AROUSAL_TAU)
	if arousal < 0.001:
		arousal = 0.0
	arousal_t = now


func _settle(imp: Dictionary, now: float) -> void:
	if not is_finite(now):
		return
	if float(imp["t"]) <= UNSET + 1.0:
		imp["t"] = now
		if float(imp["since"]) <= UNSET + 1.0:
			imp["since"] = now
		return
	var dt := now - float(imp["t"])
	if dt <= 0.0:
		return
	var pr := float(imp["processed"])
	# Dlouhodobé vyhýbání bez zpracování přirozené slábnutí zpomalí (nejvýš o 60 %), nikdy ho nezastaví
	# – „schovat se“ tak není nejlepší strategie, ale cesta zůstává otevřená (Grok #633/5).
	var hold := 0.6 * clampf((float(imp["avoid"]) - 0.4) / 0.6, 0.0, 1.0) * (1.0 - pr)
	imp["sens"] = float(imp["sens"]) * exp(-dt * (1.0 + 1.5 * pr) * (1.0 - hold) / SENS_TAU)
	# Vyhýbání bez napětí pomalu slábne (roste v _settle_arousal z prožitého napětí).
	imp["avoid"] = clampf(float(imp["avoid"]) * exp(-dt * (1.0 - arousal) / AVOID_TAU), 0.0, 1.0)
	imp["t"] = now


func tick(now: float) -> void:
	if not is_finite(now):
		return
	_settle_arousal(now)
	var keep: Array = []
	for imp in imprints:
		_settle(imp, now)
		if String(imp["src"]) == "event" and float(imp["sens"]) < END:
			continue  # stopa ze hry se úplně rozpustila
		keep.append(imp)
	imprints = keep
	for id in pending.keys():
		var p: Dictionary = pending[id]
		var dt := now - float(p["t"])
		if dt > 0.0:
			p["load"] = float(p["load"]) * exp(-dt / LOAD_TAU)
			p["t"] = now
		if float(p["load"]) < 0.02:
			pending.erase(id)
	tick_t = now


func _evict_weakest_event() -> void:
	var worst := -1
	for i in imprints.size():
		if String(imprints[i]["src"]) != "event":
			continue
		if worst < 0 or float(imprints[i]["sens"]) < float(imprints[worst]["sens"]) \
				or (float(imprints[i]["sens"]) == float(imprints[worst]["sens"]) and String(imprints[i]["id"]) < String(imprints[worst]["id"])):
			worst = i
	if worst >= 0:
		imprints.remove_at(worst)


func active_level(imp: Dictionary) -> float:
	return float(imp["sens"]) * (1.0 - float(imp["processed"]))


func max_level() -> float:
	var m := 0.0
	for imp in imprints:
		m = maxf(m, active_level(imp))
	return m


func max_sens() -> float:
	var m := 0.0
	for imp in imprints:
		m = maxf(m, float(imp["sens"]))
	return m


# ------------------------------------------------------------------ události

## Spouštěč: vrátí nejsilnější reakci {"id", "strength", "flash", "who", "who_name", "place"} nebo {}.
## place = klíč místa, kam postava právě vešla (jen u druhu "place"; zasáhne jen stopu s tímto místem).
## intensity 0..1 (jak silný podnět), who_uid = kdo podnět způsobil (shoda s člověkem otisku zesílí),
## safe = postava je v bezpečí a s oporou (slabá reakce pak habituje místo senzitizace).
func on_cue(kind: String, intensity: float, who_uid: String, now: float, k: float, safe: bool, place: String = "") -> Dictionary:
	if k <= 0.0 or not is_finite(now) or imprints.is_empty() or not CUE_KINDS.has(kind):
		return {}
	var inten := _fin(intensity, 0.0, 1.0, 0.0)
	if inten <= 0.0:
		return {}
	_settle_arousal(now)
	var best := {}
	for imp in imprints:
		_settle(imp, now)
		var cues: Dictionary = PROFILES[String(imp["id"])]["cues"]
		var w := float(cues.get(kind, 0.0))
		if kind == "place":
			w = PLACE_W if place != "" and String(imp.get("place", "")) == place else 0.0
		if who_uid != "" and String(imp["who"]) == who_uid:
			w = maxf(w, 0.9 if kind == "person" else 1.0)
		if w <= 0.0:
			continue
		var pr := float(imp["processed"])
		var av := float(imp["avoid"])
		var s := clampf(inten * w * float(imp["sens"]) * (1.0 - 0.5 * pr) * (1.0 + 0.5 * av) * (1.0 + 0.3 * arousal) * k, 0.0, 1.0)
		if s < 0.02:
			continue
		var lt := float(imp["last_trig"])
		var in_gap := now - lt < TRIGGER_GAP and lt <= now
		if in_gap:
			s *= 0.3  # opakovaný podnět krátce po vlně už tolik nepřidá
		else:
			imp["last_trig"] = now
			imp["count"] = mini(int(imp["count"]) + 1, 9999)
		arousal = clampf(arousal + s * (1.0 - arousal) * 0.8, 0.0, 1.0)
		if s <= SAFE_MAX and safe:
			# Bezpečná expozice v malé síle: tělo se učí, že teď se nic neděje.
			imp["processed"] = clampf(pr + 0.08 * (1.0 - pr) * (1.0 - 0.5 * av), 0.0, 1.0)
			imp["avoid"] = av * 0.9
		elif s > SAFE_MAX and not safe:
			imp["sens"] = clampf(float(imp["sens"]) + 0.03 * (1.0 - float(imp["sens"])), 0.0, 1.0)
		if best.is_empty() or s > float(best["strength"]):
			best = {"id": String(imp["id"]), "strength": s, "flash": s >= FLASH_MIN and not in_gap,
				"who": String(imp["who"]), "who_name": String(imp["who_name"]),
				"place": kind == "place", "place_name": String(imp.get("place_name", ""))}
	return best


## Silná zátěž ve hře (vyražené dveře, padák, výzva k vystěhování). Existující otisk se prohloubí;
## jinak se zátěž sčítá a otisk vznikne až od ACQUIRE_LOAD (opakování nebo silná událost ve velkém stresu).
## stress01 = stres postavy v okamžiku (0..1). Vrací "deepened" / "created" / "".
## place = klíč místa, kde se to stalo (Places); zapamatuje se jen u profilu vázaného na místo (place_bound).
func acquire(id: String, sev: float, who_uid: String, who_name: String, stress01: float, now: float, place: String = "") -> String:
	if not PROFILES.has(id) or not is_finite(now):
		return ""
	var pk := place if bool(PROFILES[id].get("place_bound", false)) and Places.memorable(place) else ""
	var pn := Places.label(pk) if pk != "" else ""
	var sv := _fin(sev, 0.0, 1.0, 0.0)
	var st := _fin(stress01, 0.0, 1.0, 0.0)
	if sv <= 0.0:
		return ""
	var wk := who_uid if _valid_key(who_uid) else ""
	var cur := find(id)
	if not cur.is_empty():
		_settle(cur, now)
		cur["sens"] = clampf(float(cur["sens"]) + 0.12 * sv * (0.5 + st) * (1.0 - float(cur["sens"])), 0.0, 1.0)
		cur["processed"] = float(cur["processed"]) * 0.85
		if wk != "" and String(cur["who"]) == "":
			cur["who"] = wk
			cur["who_name"] = who_name.substr(0, MAX_NAME)
		# Místo: stopa drží místo, kde VZNIKLA (audit Gemini 5. 12.: opakování jinde vyhýbání „nestěhuje“);
		# místo se doplní jen stopě, která ho ještě nemá (např. stopa z příběhu, kterou zasáhla událost ve hře).
		if pk != "" and String(cur.get("place", "")) == "":
			cur["place"] = pk
			cur["place_name"] = pn
		return "deepened"
	var p: Dictionary = pending.get(id, {"load": 0.0, "t": now, "who": "", "who_name": "", "place": "", "place_name": ""})
	var dt := now - float(p["t"])
	if dt > 0.0:
		p["load"] = float(p["load"]) * exp(-dt / LOAD_TAU)
	p["t"] = now
	p["load"] = clampf(float(p["load"]) + sv * (0.4 + 0.6 * st) * (0.6 + 0.8 * vuln), 0.0, 3.0)
	if wk != "":
		p["who"] = wk
		p["who_name"] = who_name.substr(0, MAX_NAME)
	if pk != "":
		p["place"] = pk
		p["place_name"] = pn
	if float(p["load"]) < ACQUIRE_LOAD:
		if not pending.has(id) and pending.size() >= MAX_PENDING:
			var weakest := ""
			for key in pending:
				if weakest == "" or float(pending[key]["load"]) < float(pending[weakest]["load"]):
					weakest = key
			pending.erase(weakest)
		pending[id] = p
		return ""
	pending.erase(id)
	if imprints.size() >= MAX_IMPRINTS:
		_evict_weakest_event()
	if imprints.size() >= MAX_IMPRINTS:
		return ""
	var imp := _new_imprint(id, "event", 0.35 + 0.25 * clampf(float(p["load"]) - ACQUIRE_LOAD, 0.0, 1.0), 0.0, 0.0, now)
	imp["who"] = String(p["who"])
	imp["who_name"] = String(p["who_name"])
	imp["place"] = String(p.get("place", ""))
	imp["place_name"] = String(p.get("place_name", ""))
	imprints.append(imp)
	return "created"


## Opora: svěření (0,5), deník (0,25), terapie (1,0). Vyhýbání zpracování brzdí. exclude = komu se
## postava svěřuje – svěřit se člověku spojenému s otiskem jeho zpracování nepočítá.
func on_support(strength: float, now: float, exclude: String = "") -> bool:
	var s := _fin(strength, 0.0, 1.0, 0.0)
	if s <= 0.0 or imprints.is_empty() or not is_finite(now):
		return false
	_settle_arousal(now)
	var any := false
	for imp in imprints:
		if exclude != "" and String(imp["who"]) == exclude:
			continue
		_settle(imp, now)
		var pr := float(imp["processed"])
		imp["processed"] = clampf(pr + 0.15 * s * (1.0 - pr) * (1.0 - 0.5 * float(imp["avoid"])), 0.0, 1.0)
		imp["avoid"] = float(imp["avoid"]) * (1.0 - 0.15 * s)
		any = true
	if any:
		arousal *= 1.0 - 0.3 * s
	return any


## Uzemnění (dechové cvičení): napětí povolí; pokud šlo o čerstvou vlnu, „zůstat v přítomnosti“ je
## malý krok zpracování. Bez napětí nic nedělá.
func on_grounding(now: float) -> bool:
	if not is_finite(now):
		return false
	_settle_arousal(now)
	if arousal < 0.1:
		return false
	arousal *= 0.55
	for imp in imprints:
		var lt := float(imp["last_trig"])
		if now - lt <= 180.0 and lt <= now:
			_settle(imp, now)
			imp["processed"] = clampf(float(imp["processed"]) + 0.03 * (1.0 - float(imp["processed"])), 0.0, 1.0)
	return true


## Spánek: deterministicky (hash dne) může přijít špatný sen – nejvýš jednou za noc. Vrací true, když přišel.
func nightmare(now: float, day: int, k: float) -> bool:
	if k <= 0.0 or imprints.is_empty() or not is_finite(now) or day == nightmare_day:
		return false
	_settle_arousal(now)
	var n := (max_level() + 0.5 * arousal) * k
	if n < NIGHTMARE_MIN:
		return false
	var h := absi(hash(str(day) + ":" + str(imprints.size()) + ":" + String(imprints[0]["id"])))
	if h % 100 >= int(clampf(n, 0.0, 0.85) * 100.0):
		nightmare_day = day  # tahle noc je klidná (rozhodnutí platí celou noc)
		return false
	nightmare_day = day
	nightmare_t = now
	arousal = clampf(arousal + 0.25 * (1.0 - arousal), 0.0, 1.0)
	return true


## Vtíravá vzpomínka pro vnitřní proud (nejvýš 1× za 2 h): při napětí, v nečinnosti nebo v noci.
## Vrací {"text", "id", "who"} nebo {}.
func intrusive_thought(now: float, idle: bool, k: float) -> Dictionary:
	if k <= 0.0 or imprints.is_empty() or not is_finite(now):
		return {}
	if now - last_thought < THOUGHT_GAP and last_thought <= now:
		return {}
	_settle_arousal(now)
	var best := {}
	for imp in imprints:
		if best.is_empty() or active_level(imp) + (0.3 if now - float(imp["last_trig"]) < 360.0 else 0.0) \
				> active_level(best) + (0.3 if now - float(best["last_trig"]) < 360.0 else 0.0):
			best = imp
	var pull := arousal + 0.5 * active_level(best)
	if pull * k < (0.4 if idle else 0.7):
		return {}
	last_thought = now
	return {"text": flash_text(String(best["id"]), String(best["who_name"]), now), "id": String(best["id"]), "who": String(best["who"])}


## Text vtíravé vzpomínky (deterministicky podle druhu a herní hodiny). Bez podrobností zkušenosti.
static func flash_text(id: String, who_name: String, now: float, place_name: String = "") -> String:
	var h := absi(hash(id + str(int(now / 60.0))))
	if place_name != "":
		return String(PLACE_FLASH[h % PLACE_FLASH.size()]).replace("{place}", place_name)
	var pool: Array = FLASH.get(id, FLASH_GENERIC)
	if h % 4 == 0:
		pool = FLASH_GENERIC
	var txt := String(pool[h % pool.size()])
	if txt.find("{name}") >= 0 and who_name == "":
		txt = String(FLASH_GENERIC[h % FLASH_GENERIC.size()])  # bez známého člověka žádné „někdo“ v textu
	return txt.replace("{name}", who_name.split(" ")[0])


## Ticho v noci o samotě: smí přijít nejvýš jednou za noc (den = herní den začátku noci).
func take_alone_night(day: int) -> bool:
	if day == alone_day:
		return false
	alone_day = day
	return true


func grounding_thought(now: float) -> String:
	return String(GROUNDING[absi(hash(str(int(now / 60.0)) + str(imprints.size()))) % GROUNDING.size()])


# ------------------------------------------------------------------ vliv na chování (omezené násobiče)

## Chuť na akci. Napětí táhne k uzemnění a k úlevě (i nezdravé: pití, scrollování, schovat se);
## silná nezpracovaná stopa k odborné pomoci; vyhýbání tlumí akce a kontakt spojené se zkušeností.
func action_weight(act: Dictionary, k: float, now: float) -> float:
	if k <= 0.0 or imprints.is_empty():
		return 1.0
	_settle_arousal(now)
	var a := arousal * k
	var lvl := max_level() * k
	var id := String(act.get("id", ""))
	var tags: Array = act.get("tags", [])
	var m := 1.0
	match id:
		"breathe":
			m *= 1.0 + 1.2 * a
		"confide":
			m *= 1.0 + 0.5 * a
		"journal":
			m *= 1.0 + 0.3 * a
		"seek_help":
			m *= 1.0 + 0.6 * lvl
		"drink", "doomscroll", "hide":
			m *= 1.0 + 0.35 * a
	for imp in imprints:
		var prof: Dictionary = PROFILES[String(imp["id"])]
		var pull := float(imp["sens"]) * (0.4 + 0.6 * float(imp["avoid"])) * k
		if (prof["avoid_ids"] as Array).has(id):
			m *= 1.0 - 0.5 * pull
		elif bool(prof["avoid_social"]) and tags.has("social") and id != "confide":
			m *= 1.0 - 0.25 * pull
	return clampf(m, 0.4, 2.5)


## Výběr člověka: člověka spojeného se zkušeností se postava straní (povídání, svěřování).
func target_weight(who_uid: String, act: Dictionary, k: float) -> float:
	if k <= 0.0 or who_uid == "" or imprints.is_empty():
		return 1.0
	var id := String(act.get("id", ""))
	if not (id in ["chat", "confide", "text_friend"] or (act.get("tags", []) as Array).has("social")):
		return 1.0
	var w := 1.0
	for imp in imprints:
		if String(imp["who"]) != who_uid:
			continue
		w *= 1.0 - (0.85 if id == "confide" else 0.75) * float(imp["sens"]) * k * (0.5 + 0.5 * float(imp["avoid"]))
	return clampf(w, 0.1, 1.0)


## Bariéra autonomní akce „vyhledat pomoc“.
func help_need() -> float:
	return clampf((max_level() - 0.45) * 1.6 + 0.3 * arousal, 0.0, 1.0) if not imprints.is_empty() else 0.0


## Místa, která si nějaká stopa pamatuje (pro rychlou kontrolu v SimAgent: bez nich se místo nepočítá).
func bound_places() -> Array:
	var out: Array = []
	for imp in imprints:
		var pk := String(imp.get("place", ""))
		if pk != "" and not out.has(pk):
			out.append(pk)
	return out


## Chuť jít na místo (výběr objektu): místu, kde se to stalo, se postava spíš vyhne – omezený násobič
## 0,35..1 podle citlivosti, vyhýbání a zpracování. Nikdy zákaz; vypnutá témata = 1.
func place_weight(place: String, k: float) -> float:
	if k <= 0.0 or place == "" or imprints.is_empty():
		return 1.0
	var w := 1.0
	for imp in imprints:
		if String(imp.get("place", "")) != place:
			continue
		w *= 1.0 - 0.65 * float(imp["sens"]) * (1.0 - 0.6 * float(imp["processed"])) * (0.4 + 0.6 * float(imp["avoid"])) * k
	return clampf(w, 0.35, 1.0)


func sleep_quality_mult(k: float, now: float) -> float:
	if k <= 0.0 or imprints.is_empty():
		return 1.0
	var bad := 0.1 * arousal
	if nightmare_t > UNSET + 1.0 and now - nightmare_t <= 600.0 and nightmare_t <= now:
		bad += 0.12
	return 1.0 - clampf(bad * k, 0.0, 0.3)


## Moodlety (bez čísel v UI; síla jen pro výpočet nálady).
func mood_entries(k: float, now: float) -> Array:
	var out: Array = []
	if k <= 0.0 or imprints.is_empty():
		return out
	_settle_arousal(now)
	if arousal > 0.3:
		out.append({"id": "tr_napeti", "label": "Jako by se mělo něco stát", "emotion": "napjaty",
			"strength": -lerpf(2.0, 8.0, clampf((arousal - 0.3) / 0.7, 0.0, 1.0)) * k, "remaining": -1.0})
	if nightmare_t > UNSET + 1.0 and now - nightmare_t <= NIGHTMARE_SHOW and nightmare_t <= now:
		out.append({"id": "tr_sen", "label": "Špatný sen o staré věci", "emotion": "napjaty",
			"strength": -4.0 * k, "remaining": -1.0})
	return out


## Soukromé věty pro vlastníka (slova, žádná čísla ani diagnózy).
func private_lines(k: float, now: float) -> PackedStringArray:
	var out := PackedStringArray()
	if k <= 0.0 or imprints.is_empty():
		return out
	_settle_arousal(now)
	var best := {}
	for imp in imprints:
		if best.is_empty() or active_level(imp) > active_level(best):
			best = imp
	var lvl := active_level(best)
	if lvl > 0.2:
		out.append("Některé situace (%s) vracejí starou věc: tělo zareaguje dřív než hlava. Pomáhá dech, bezpečí, blízký člověk a odborná pomoc." % cue_summary(String(best["id"])))
	if arousal > 0.3:
		out.append("Je ve střehu, jako by se mělo něco stát. Vlna napětí odezní – pomáhá dechové cvičení.")
	if float(best["avoid"]) > 0.35:
		out.append("Vyhýbání se spouštěčům na chvíli uleví, ale strach tím zůstává živý.")
	for imp in imprints:
		if String(imp.get("place_name", "")) != "" and active_level(imp) > 0.2:
			out.append("Na místo, kde se to stalo (%s), se chodí těžko. Vrátit se tam v klidu a s někým blízkým pomáhá." % String(imp["place_name"]))
			break
	if nightmare_t > UNSET + 1.0 and now - nightmare_t <= NIGHTMARE_SHOW and nightmare_t <= now:
		out.append("V noci se vrátil špatný sen; spánek byl horší.")
	if float(best["processed"]) > 0.6:
		out.append("Je to zpracovanější – stopa zůstává, ale už neřídí každý den.")
	return out


# ------------------------------------------------------------------ uložení

const I_KEYS := ["id", "src", "who", "who_name", "sens", "processed", "avoid", "t", "since", "last_trig", "count", "place", "place_name"]
const P_KEYS := ["load", "t", "who", "who_name", "place", "place_name"]
const TOP_KEYS := ["imprints", "pending", "arousal", "arousal_t", "tick_t", "nightmare_day", "alone_day", "nightmare_t", "last_thought", "vuln"]


func to_dict() -> Dictionary:
	return {"imprints": imprints.duplicate(true), "pending": pending.duplicate(true), "arousal": arousal,
		"arousal_t": arousal_t, "tick_t": tick_t, "nightmare_day": nightmare_day, "alone_day": alone_day, "nightmare_t": nightmare_t,
		"last_thought": last_thought, "vuln": vuln}


static func _num_ok(v, lo: float, hi: float) -> bool:
	return typeof(v) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v)) and float(v) >= lo and float(v) <= hi


## Místo v uloženém otisku: platný klíč (Places.valid_key), jméno ≤ MAX_NAME a jen u profilu vázaného na místo.
static func _place_ok(d: Dictionary, id: String) -> bool:
	var pk = d.get("place", "")
	var pn = d.get("place_name", "")
	if not Places.valid_key(pk) or typeof(pn) != TYPE_STRING or String(pn).length() > MAX_NAME:
		return false
	if String(pk) == "away":
		return false
	# Místo u profilu, který (v této verzi hry) na místo vázaný není, snímek NEZNEHODNOTÍ – při načtení se jen
	# zahodí (audit Gemini 5. 12.: změna profilu v updatu nesmí rozbít uložení).
	return String(pk) != "" or String(pn) == ""


## Místo při načtení: jen u profilu vázaného na místo a jen pamatovatelné (jinak "").
static func _load_place(d: Dictionary, id: String) -> String:
	var pk := String(d.get("place", ""))
	if not bool(PROFILES.get(id, {}).get("place_bound", false)) or not Places.memorable(pk):
		return ""
	return pk


static func validate_snapshot(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() > TOP_KEYS.size():
		return false
	for key in d:
		if typeof(key) != TYPE_STRING or not TOP_KEYS.has(key):
			return false
	var ims = d.get("imprints", [])
	if typeof(ims) != TYPE_ARRAY or ims.size() > MAX_IMPRINTS:
		return false
	var nstory := 0
	for imp in ims:
		if typeof(imp) != TYPE_DICTIONARY or imp.size() > I_KEYS.size():
			return false
		for key in imp:
			if typeof(key) != TYPE_STRING or not I_KEYS.has(key):
				return false
		if typeof(imp.get("id")) != TYPE_STRING or not PROFILES.has(String(imp.get("id"))):
			return false
		var src = imp.get("src", "")
		if typeof(src) != TYPE_STRING or not String(src) in ["story", "event"]:
			return false
		if String(src) == "story":
			nstory += 1
			if bool(PROFILES[String(imp["id"])].get("event_only", false)):
				return false
		for sk in ["who", "who_name"]:
			if typeof(imp.get(sk, "")) != TYPE_STRING or String(imp.get(sk, "")).length() > MAX_NAME:
				return false
		for fk in ["sens", "processed", "avoid"]:
			if not _num_ok(imp.get(fk, 0.0), 0.0, 1.0):
				return false
		for tk in ["t", "since", "last_trig"]:
			if not _num_ok(imp.get(tk, 0.0), -1.0e13, 1.0e13):
				return false
		if not _num_ok(imp.get("count", 0), 0.0, 9999.0):
			return false
		if not _place_ok(imp, String(imp["id"])):
			return false
	if nstory > MAX_STORY:
		return false
	var pd = d.get("pending", {})
	if typeof(pd) != TYPE_DICTIONARY or pd.size() > MAX_PENDING:
		return false
	for id in pd:
		if typeof(id) != TYPE_STRING or not PROFILES.has(String(id)):
			return false
		var p = pd[id]
		if typeof(p) != TYPE_DICTIONARY or p.size() > P_KEYS.size():
			return false
		for key in p:
			if typeof(key) != TYPE_STRING or not P_KEYS.has(key):
				return false
		if not _num_ok(p.get("load", 0.0), 0.0, 3.0) or not _num_ok(p.get("t", 0.0), -1.0e13, 1.0e13):
			return false
		if not _place_ok(p, String(id)):
			return false
		for sk in ["who", "who_name"]:
			if typeof(p.get(sk, "")) != TYPE_STRING or String(p.get(sk, "")).length() > MAX_NAME:
				return false
	if not _num_ok(d.get("arousal", 0.0), 0.0, 1.0) or not _num_ok(d.get("vuln", 0.0), 0.0, 1.0):
		return false
	for tk in ["arousal_t", "tick_t", "nightmare_t", "last_thought"]:
		if not _num_ok(d.get(tk, 0.0), -1.0e13, 1.0e13):
			return false
	for dk in ["nightmare_day", "alone_day"]:
		if not _num_ok(d.get(dk, -1), -1.0, 1.0e9):
			return false
	return true


func from_dict(d: Variant) -> bool:
	if not validate_snapshot(d):
		return false
	imprints = []
	var seen := {}
	for imp in d.get("imprints", []):
		var id := String(imp["id"])
		if seen.has(id):
			continue  # duplicitní otisk téhož druhu se zahodí (první vyhrává)
		seen[id] = true
		imprints.append({"id": id, "src": String(imp.get("src", "event")), "who": String(imp.get("who", "")),
			"who_name": String(imp.get("who_name", "")), "sens": float(imp.get("sens", 0.0)),
			"processed": float(imp.get("processed", 0.0)), "avoid": float(imp.get("avoid", 0.0)),
			"t": float(imp.get("t", UNSET)), "since": float(imp.get("since", UNSET)),
			"last_trig": float(imp.get("last_trig", UNSET)), "count": int(imp.get("count", 0)),
			"place": _load_place(imp, id), "place_name": Places.label(_load_place(imp, id))})
	pending = {}
	for id in d.get("pending", {}):
		var p: Dictionary = d["pending"][id]
		pending[String(id)] = {"load": float(p.get("load", 0.0)), "t": float(p.get("t", 0.0)),
			"who": String(p.get("who", "")), "who_name": String(p.get("who_name", "")),
			"place": _load_place(p, String(id)), "place_name": Places.label(_load_place(p, String(id)))}
	arousal = float(d.get("arousal", 0.0))
	arousal_t = float(d.get("arousal_t", UNSET))
	tick_t = float(d.get("tick_t", UNSET))
	nightmare_day = int(d.get("nightmare_day", -1))
	alone_day = int(d.get("alone_day", -1))
	nightmare_t = float(d.get("nightmare_t", UNSET))
	last_thought = float(d.get("last_thought", UNSET))
	vuln = float(d.get("vuln", 0.0))
	return true
