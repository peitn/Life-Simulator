extends RefCounted
## LifeChronicle – kronika života jedné postavy ((g) emergentní příběhy, 12. 12. 2026).
##
## Čistá data bez uzlů. Z toho, co postava prožila (vzpomínky remember(), pláč, panika, pití, sázení,
## směna, terapie), skládá:
##   • beats   – události posledních KEEP_DAYS dní {d, m, k, w, x, s, n};
##   • milníky – události s váhou ≥ MILESTONE_W, drží se dlouho (strop MAX_MILESTONES);
##   • oblouky – po tématech (peníze, láska, práce, závislost, psychika, konflikty, zákon, identita):
##               klid → narůstá → krize → řeší se; po QUIET_DAYS klidných dnech se oblouk uzavře do
##   • kapitol – trvalý záznam {t, a, b, peak, end}: vyřešeno / vyšumělo / jizva (krize bez řešení).
##     Když se téma s jizvou vrátí, nové události váží víc („už zase“) – minulost se nevymaže.
##   • deník   – zápisy, které postava napíše akcí „Píše si deník“ (DiaryWriter), strop MAX_ENTRIES.
##
## Kronika je vyprávěcí vrstva: herní dopady (stres, vztahy, dluhy…) řeší jednotlivé subsystémy a kronika
## je NEZDVOJUJE. Je soukromá – vidí ji jen vlastník postavy (net_detail), nikdy se nereplikuje ostatním.
## Citlivé události (s = true; sebepoškozování / potíže s jídlem) se v deníku nikdy necitují doslova.

## v2 (13. 12. 2026 večer): `eased` – jak moc je jizva tématu zpracovaná rozhovorem (ChapterEcho). v1 se načte s prázdným.
const VERSION := 2
const MIN_VERSION := 1
const KEEP_DAYS := 14
const MAX_BEATS_PER_DAY := 24
const MAX_MILESTONES := 80
const MAX_CHAPTERS := 40
const MAX_ENTRIES := 30
const MAX_TEXT := 200
const MAX_ENTRY_TEXT := 1600
const MILESTONE_W := 0.7
const QUIET_DAYS := 5
const HEAT_DECAY := 0.85
const RISE_AT := 0.8
const CRISIS_AT := 2.0
const CRISIS_SINGLE := 0.85
const CLOSE_BELOW := 0.6
const SCAR_BOOST := 1.3
## Zpracovaná jizva (eased 1,0) váží návrat tématu už jen ×EASED_FLOOR – minulost se nevymaže.
const EASED_FLOOR := 1.1

const THEMES := ["money", "love", "work", "addiction", "mind", "conflict", "law", "identity", "good", "misc"]
const ARC_THEMES := ["money", "love", "work", "addiction", "mind", "conflict", "law", "identity"]
const THEME_LABEL := {"money": "Peníze", "love": "Láska", "work": "Práce", "addiction": "Závislost",
	"mind": "Hlava", "conflict": "Hádky", "law": "Zákon", "identity": "Kdo jsem", "good": "Dobré chvíle", "misc": "Život"}
const ARC_STATES := ["quiet", "rising", "crisis", "resolving"]
const ARC_STATE_LABEL := {"quiet": "klid", "rising": "narůstá", "crisis": "krize", "resolving": "řeší se"}
const ENDINGS := ["resolved", "faded", "scar"]
const ENDING_LABEL := {"resolved": "vyřešeno", "faded": "vyšumělo", "scar": "zůstala jizva"}

## Druh události → téma, výchozí váha, příznak r (řešení oblouku) a p (dobrá věc).
const KINDS := {
	"eviction": {"t": "money", "w": 0.9},
	"debt": {"t": "money", "w": 0.7},
	"debt_paid": {"t": "money", "w": 0.6, "r": true},
	"loan": {"t": "money", "w": 0.4},
	"gambling": {"t": "addiction", "w": 0.6},
	"gambling_session": {"t": "addiction", "w": 0.3},
	"gambling_stop": {"t": "addiction", "w": 0.6, "r": true},
	"relapse": {"t": "addiction", "w": 0.8},
	"substance": {"t": "addiction", "w": 0.7},
	"drinking": {"t": "addiction", "w": 0.3},
	"hustle": {"t": "law", "w": 0.5},
	"hustle_stop": {"t": "law", "w": 0.5, "r": true},
	"police": {"t": "law", "w": 0.8},
	"job_loss": {"t": "work", "w": 0.9},
	"quit_job": {"t": "work", "w": 0.6},
	"work_trouble": {"t": "work", "w": 0.4},
	"work_conflict": {"t": "work", "w": 0.5},
	"work_setback": {"t": "work", "w": 0.5},
	"unemployed": {"t": "work", "w": 0.4},
	"new_job": {"t": "work", "w": 0.7, "r": true, "p": true},
	"promotion": {"t": "work", "w": 0.7, "r": true, "p": true},
	"work_comeback": {"t": "work", "w": 0.8, "r": true, "p": true},
	"work_lie": {"t": "work", "w": 0.5},
	"work_reference": {"t": "work", "w": 0.3},
	"work_shift": {"t": "work", "w": 0.1},
	"breakup": {"t": "love", "w": 0.95},
	"romance": {"t": "good", "w": 0.8, "p": true},
	"coming_out": {"t": "identity", "w": 0.7},
	"accepted": {"t": "identity", "w": 0.6, "r": true, "p": true},
	"rejected": {"t": "identity", "w": 0.8},
	"outed": {"t": "identity", "w": 0.75},
	"told_secret": {"t": "conflict", "w": 0.5},
	"care": {"t": "mind", "w": 0.5, "r": true},
	"care_drop": {"t": "mind", "w": 0.55},
	"meds_trouble": {"t": "mind", "w": 0.6},
	"therapy_session": {"t": "mind", "w": 0.35, "r": true},
	"panic": {"t": "mind", "w": 0.7},
	"cried": {"t": "mind", "w": 0.45},
	"stigma": {"t": "mind", "w": 0.55},
	"support": {"t": "good", "w": 0.45, "p": true},
	"conflict": {"t": "conflict", "w": 0.5},
	"reconcile": {"t": "conflict", "w": 0.5, "r": true, "p": true},
	"gossip": {"t": "conflict", "w": 0.35},
	"someone_struggles": {"t": "misc", "w": 0.4},
	"big_win": {"t": "addiction", "w": 0.6},
	"betrayed_money": {"t": "money", "w": 0.7},
	"hustle_relapse": {"t": "law", "w": 0.6},
	"heard_identity": {"t": "misc", "w": 0.45},
	"rel_down": {"t": "conflict", "w": 0.35},
	"rel_up": {"t": "good", "w": 0.3, "p": true},
	"trauma": {"t": "mind", "w": 0.9},
	"cheated_on": {"t": "love", "w": 0.95},
	"brushed_off": {"t": "mind", "w": 0.45},
	"rejected_romance": {"t": "love", "w": 0.6},
	"low_day": {"t": "mind", "w": 0.4},
	"high_energy": {"t": "mind", "w": 0.4},
	"unreal": {"t": "mind", "w": 0.5},
	"cut_down": {"t": "addiction", "w": 0.5, "r": true},
	"good_moment": {"t": "good", "w": 0.3, "p": true},
	"territory": {"t": "conflict", "w": 0.35},
	"rootless": {"t": "money", "w": 0.5},
	"sensitive": {"t": "mind", "w": 0.6},
	# (g) Ozvěna kapitol (ChapterEcho): promluvit si o jizvě je dobrá věc, ne řešení nového oblouku.
	"talked": {"t": "good", "w": 0.5, "p": true},
	"misc": {"t": "misc", "w": 0.2},
}

## Klasifikace textu vzpomínky: první shoda vyhrává. Regulární výrazy nad textem malými písmeny; rodové tvary
## sloves pokrývá „\\S*“ (řekl / řekla / řekli, „(a)“ v nerozepsaných šablonách). Šablony remember() jsou pevné –
## test projde všechny šablony ve zdrojácích. Pořadí: nejdřív drby a cizí tajemství (o kom věta je), pak vlastní život.
const RULES := [
	# Pojistka (Gemini audit 12. 12.): cokoli, co by naznačovalo sebepoškozování nebo potíže s jídlem, je citlivé
	# a deník to nikdy necituje – i kdyby to v budoucnu někdo zapsal obyčejným remember() bez příznaku.
	["sebepoško|ubližuj\\S* si|řezal\\S* jsem se|zvracel\\S* jsem|přejíd|hladověl|nejedl|kalori|kil[oa]? dol", "sensitive"],
	["^drb od:", "gossip"],
	["^vztah se (zhoršil|ochladil)", "rel_down"],
	["^vztah se zlepšil", "rel_up"],
	[" je teď ", "rel_up"],
	# (b) Hospoda U Viaduktu (Pub, 16. 12. 2026): útrata, zákaz, opilost, vyhození, nealko, runda.
	["na sekyru", "debt"],
	["zákaz, dokud nesplatím", "debt"],
	["neudržel\\S* jsem to", "relapse"],
	["na nealko a vydržel", "cut_down"],
	["pěkně namol|mě vyhodil a pár dní", "drinking"],
	["posmívali", "stigma"],
	["rundu pro všechny", "good_moment"],
	["v hospodě u viaduktu\\.$", "good_moment"],
	# Pevné šablony štamgastů a zprávy z čekárny. Cizí příběh neotevírá vlastní životní oblouk.
	["^přišlo mi to zprávou od ", "gossip"],
	["^tonda se mi posmíval, že piju kofolu", "stigma"],
	["^radek se při té hádce zvedl|^v hospodě jsem se chytil\\S* s tondou|^hospodský vyhodil tondu i mě", "conflict"],
	["^radek mi řekl, že po návratu z mise|^helena mi vyprávěla o rozvodu", "someone_struggles"],
	["^jarka se na mě dlouho dívala", "support"],
	["^půjčil\\S* jsem mirkovi|^mirek si chtěl půjčit|^mirek mi vrátil", "loan"],
	["^\\d+ kč, co jsem půjčil\\S* mirkovi", "betrayed_money"],
	# (a) Vlastní místa (Territory, 12. 12. večer): někdo mi lezl do postele / nemám tu ani vlastní postel.
	["mi vlezl\\S* do postele|mi ležel\\S* v posteli", "territory"],
	["ani vlastní postel", "rootless"],
	# (g) Ozvěna kapitol (ChapterEcho, 13. 12. večer): rozhovor o jizvě, nabídka, svědek.
	["promluvil\\S* jsem si s |umím mluvit", "talked"],
	["mi nabídl\\S*, že si o tom|jestli si o tom nechci promluvit", "support"],
	["čím si .{0,40}proš|že si o tom můžeme promluvit", "someone_struggles"],
	# (g) Naučené mlčení (LearnedSilence, 14. 12. večer): odbytí, které naučí mlčet; korektivní zkušenost.
	["už mluvit nebudu|pokaždé to odbyde|zase jsem narazil|nechat pro sebe", "brushed_off"],
	["někoho to zajímalo", "support"],
	# (c) Tajemství z čekárny (ClinicSecret, 14. 12.): vynesení, kdo kam chodí; zastání.
	["řekl\\S* jsem .{0,40}, kam chodí", "told_secret"],
	["musel\\S* tam být taky|co .{0,40} roznáší", "gossip"],
	["se mě zastal", "support"],
	["hluboko dotklo", "trauma"],
	["podvedl", "cheated_on"],
	["pomohl\\S* při panick", "support"],
	["vyslechl", "support"],
	["to odbyl", "brushed_off"],
	["nedělám scény", "stigma"],
	["omluvu", "conflict"],
	["košem", "rejected_romance"],
	["bylo mi hodně těžko", "low_day"],
	["moc energie", "high_energy"],
	["připadal\\S* hodně zvláštní", "unreal"],
	["rozhodl\\S* jsem se to omezit", "cut_down"],
	["trénink|výborné jídlo", "good_moment"],
	["slyšel\\S* jsem drb", "gossip"],
	["neříká každému", "gossip"],
	["řekl\\S* js\\S* dál", "told_secret"],
	["kdo je \\(", "heard_identity"],
	["chodí na terapii", "someone_struggles"],
	["úplně mimo", "someone_struggles"],
	["na tom poslední dobou špatně", "someone_struggles"],
	["je na dně", "someone_struggles"],
	["ať se sebere\\.", "someone_struggles"],
	["mi přiznal", "betrayed_money"],
	["potají prosázel", "betrayed_money"],
	["nosil\\S* domů peníze", "betrayed_money"],
	["přede mnou tajil", "betrayed_money"],
	["^kvůli .* dopis z policie", "betrayed_money"],
	["výzvu k vystěhování", "eviction"],
	["splatil", "debt_paid"],
	["lichvář", "debt"],
	["vymáhání", "debt"],
	["půjčku v bance", "loan"],
	["zapsat do rejstříku vyloučených", "gambling_stop"],
	["po skončení vyloučení", "relapse"],
	["porušil\\S* jsem slib", "hustle_relapse"],
	["jsem vyhrál", "big_win"],
	["prosáz", "gambling"],
	["po pití", "substance"],
	["s kšefty končím", "hustle_stop"],
	["chytili mě", "police"],
	["načerno", "police"],
	["rejstříku", "police"],
	["odkud nosím peníze", "hustle"],
	["kšeft", "hustle"],
	["zase stojím na nohou", "work_comeback"],
	["v pohovoru jsem zamlčel", "work_lie"],
	["vyhodili mě", "job_loss"],
	["to podělal", "work_trouble"],
	["ve zkušební době", "work_trouble"],
	["zkušební dobou", "new_job"],
	["dřívější zařazení", "promotion"],
	["bez práce už", "unemployed"],
	["o doporučení|doporučení od|přímluv|přimluv", "work_reference"],
	["výpověď", "quit_job"],
	["výtku", "work_trouble"],
	["povýšili", "promotion"],
	["do nové práce", "new_job"],
	["souboj o povýšení", "work_setback"],
	["intrik", "work_conflict"],
	["v práci škodí", "work_conflict"],
	["úřadu práce", "unemployed"],
	["rozešl|rozešel", "breakup"],
	["začali jsme spolu chodit", "romance"],
	["bez mého svolení", "outed"],
	["doslechl", "outed"],
	["nepřijal", "rejected"],
	["odmítl", "rejected"],
	["přijal", "accepted"],
	["vzal\\S* to dobře", "accepted"],
	["coming out", "coming_out"],
	["vyřadil", "care_drop"],
	["skončil\\S* jsem s terapií", "care_drop"],
	["u terapeuta", "care_drop"],
	["ukončil\\S* jsem terapii", "care_drop"],
	["neseděl", "meds_trouble"],
	["naráz", "meds_trouble"],
	["je horší", "meds_trouble"],
	["nic nedal", "meds_trouble"],
	# (b) Poliklinika (Clinic, 13. 12. 2026): krizové centrum, plán na zlé chvíle, setkání v čekárně.
	["poliklini|krizov|sepsali jsme spolu, co dělat|kam chodím|na sebe kývli", "care"],
	["terapi", "care"],
	["psychiatr", "care"],
	["lék", "care"],
	["prášek", "care"],
	["na zklidnění", "care"],
	["ať se seberu", "stigma"],
	["pro to být", "support"],
	["jen tu byl", "support"],
	["jestli jsem v pohodě", "support"],
	["usmířil", "reconcile"],
	["vyříkal", "reconcile"],
	["pohádal", "conflict"],
	["urazil", "conflict"],
	["drb", "gossip"],
	["řeči", "gossip"],
	["pomlouv", "gossip"],
	["povídá", "gossip"],
	["o mně mluvil", "gossip"],
	# (c) Tajemství z čekárny: kdo to roznáší, opakované tažení, chladně podaná zpráva (15. 12. 2026).
	["roznáš|vykládá už po|myslí svoje", "gossip"],
	["brečel", "cried"],
	["panick|panik", "panic"],
]
static var _compiled: Array = []
## Výsledky klasifikace (texty vzpomínek se opakují: stejné šablony, stejná jména). Strop, pak se vyprázdní.
static var _cache: Dictionary = {}
const CACHE_MAX := 1024

## Slova, která z běžné události dělají tajemství nebo zradu – zvednou váhu.
const SECRET_HINTS := ["provalilo", "tajil", "potají", "přede mnou", "nikdo neví"]

var beats: Array = []        # [{d, m, k, w, x, s, n}] – posledních KEEP_DAYS dní
var milestones: Array = []   # [{d, k, x, s}]
var arcs: Dictionary = {}    # téma → {st, a, last, heat, peak, res}
var chapters: Array = []     # [{t, a, b, peak, end}]
var scars: Dictionary = {}   # téma → počet kapitol, které skončily jizvou
var entries: Array = []      # [{d, text, n}]
var eased: Dictionary = {}   # téma → 0..1, jak moc jsou jizvy tématu zpracované (ChapterEcho)
var day := 1
var rolled := 0              # poslední den, pro který proběhl new_day (opakované volání nic nezdvojí)


static func _fold(text: String) -> String:
	return text.to_lower()


## Druh události z textu vzpomínky ("misc", když nic nesedí).
static func classify(text: String) -> String:
	if _compiled.is_empty():
		for r in RULES:
			var re := RegEx.new()
			re.compile(String(r[0]))
			_compiled.append([re, String(r[1])])
	if _cache.has(text):
		return String(_cache[text])
	var t := _fold(text)
	var out := "misc"
	for r in _compiled:
		if (r[0] as RegEx).search(t) != null:
			out = String(r[1])
			break
	if _cache.size() >= CACHE_MAX:
		_cache.clear()
	_cache[text] = out
	return out


static func kind_info(kind: String) -> Dictionary:
	return KINDS.get(kind, KINDS["misc"])


static func theme_of(kind: String) -> String:
	return String(kind_info(kind)["t"])


static var _bad_chars: RegEx = null


static func _clean(text: String, limit: int) -> String:
	# Řídicí a bidi znaky pryč, délka omezená. Rychlá cesta: běžný text bez nich se jen ořízne.
	if _bad_chars == null:
		_bad_chars = RegEx.new()
		_bad_chars.compile("[\\x{0}-\\x{1f}\\x{7f}\\x{200b}-\\x{200f}\\x{202a}-\\x{202e}\\x{2066}-\\x{2069}]")
	if _bad_chars.search(text) == null:
		return text.left(limit).strip_edges()
	var out := ""
	for i in text.length():
		var c := text.unicode_at(i)
		if c < 32 or c == 127 or (c >= 0x200B and c <= 0x200F) or (c >= 0x202A and c <= 0x202E) or (c >= 0x2066 and c <= 0x2069):
			continue
		out += String.chr(c)
		if out.length() >= limit:
			break
	return out.strip_edges()


## Zapíše událost. meta: {"kind": vynutit druh, "w": váha, "sensitive": bool}. Vrací beat (nebo {}).
func record(d: int, minute: int, text: String, meta: Dictionary = {}) -> Dictionary:
	var x := _clean(text, MAX_TEXT)
	if x == "":
		return {}
	var kind := String(meta.get("kind", ""))
	if not KINDS.has(kind):
		kind = classify(x)
	var info := kind_info(kind)
	var w := float(meta.get("w", info["w"]))
	if is_nan(w) or is_inf(w):
		w = float(info["w"])
	var tl := _fold(x)
	for h in SECRET_HINTS:
		if tl.find(h) >= 0:
			w += 0.15
			break
	var theme := String(info["t"])
	if int(scars.get(theme, 0)) > 0 and not bool(info.get("r", false)) and not bool(info.get("p", false)):
		w *= scar_boost(theme)
	w = clampf(w, 0.0, 1.0)
	var sens := bool(meta.get("sensitive", false)) or kind == "sensitive"
	if d > day:
		day = d
	# Stejná událost týž den = jen počet.
	for b in beats:
		if int(b["d"]) == d and String(b["x"]) == x:
			b["n"] = mini(int(b["n"]) + 1, 99)
			return b
	var beat := {"d": d, "m": clampi(minute, 0, 1439), "k": kind, "w": snappedf(w, 0.001), "x": x, "s": sens, "n": 1}
	beats.append(beat)
	_cap_day(d)
	if w >= MILESTONE_W:
		milestones.append({"d": d, "k": kind, "x": x, "s": sens})
		while milestones.size() > MAX_MILESTONES:
			milestones.pop_front()
	_arc_on_beat(theme, d, w, bool(info.get("r", false)))
	return beat


## Násobič váhy návratu tématu s jizvou: SCAR_BOOST, se zpracováním klesá k EASED_FLOOR (nikdy na 1,0).
func scar_boost(theme: String) -> float:
	return SCAR_BOOST - (SCAR_BOOST - EASED_FLOOR) * clampf(float(eased.get(theme, 0.0)), 0.0, 1.0)


## ChapterEcho: zpracování jizev tématu (0..1). Neznámé téma nebo NaN se ignoruje.
func set_eased(theme: String, v: float) -> void:
	if not ARC_THEMES.has(theme) or not is_finite(v):
		return
	eased[theme] = snappedf(clampf(v, 0.0, 1.0), 0.0001)


func _cap_day(d: int) -> void:
	var idx: Array = []
	for i in beats.size():
		if int(beats[i]["d"]) == d:
			idx.append(i)
	if idx.size() <= MAX_BEATS_PER_DAY:
		return
	# Vyhodí nejlehčí (při shodě nejstarší).
	var worst := int(idx[0])
	for i in idx:
		if float(beats[i]["w"]) < float(beats[worst]["w"]):
			worst = int(i)
	beats.remove_at(worst)


func _arc(theme: String) -> Dictionary:
	if not arcs.has(theme):
		arcs[theme] = {"st": "quiet", "a": 0, "last": 0, "heat": 0.0, "peak": "quiet", "res": false}
	return arcs[theme]


func _arc_on_beat(theme: String, d: int, w: float, resolves: bool) -> void:
	if not ARC_THEMES.has(theme):
		return
	var a := _arc(theme)
	if resolves:
		if String(a["st"]) in ["rising", "crisis"]:
			a["st"] = "resolving"
			a["res"] = true
			a["heat"] = float(a["heat"]) * 0.5
			a["last"] = d
		return
	a["heat"] = minf(float(a["heat"]) + w, 10.0)
	a["last"] = d
	var st := String(a["st"])
	if st == "quiet" and float(a["heat"]) >= RISE_AT:
		a["st"] = "rising"
		a["a"] = d
		a["res"] = false
		a["peak"] = "rising"
		st = "rising"
	if (float(a["heat"]) >= CRISIS_AT or w >= CRISIS_SINGLE) and st != "crisis":
		if st == "quiet":
			a["a"] = d
			a["res"] = false
		a["st"] = "crisis"
		a["peak"] = "crisis"
	elif st == "resolving" and float(a["heat"]) >= RISE_AT:
		# Řešení se nepovedlo – problém se vrací.
		a["st"] = "rising"


## Nový den: vychladnutí oblouků, uzavření kapitol, prořez starých událostí. Vrací nově uzavřené kapitoly.
func new_day(d: int) -> Array:
	var closed: Array = []
	if d <= rolled:
		return closed
	rolled = d
	day = maxi(day, d)
	for theme in ARC_THEMES:
		if not arcs.has(theme):
			continue
		var a: Dictionary = arcs[theme]
		a["heat"] = snappedf(float(a["heat"]) * HEAT_DECAY, 0.0001)
		if String(a["st"]) != "quiet" and d - int(a["last"]) >= QUIET_DAYS and float(a["heat"]) < CLOSE_BELOW:
			var end := "resolved" if bool(a["res"]) else ("scar" if String(a["peak"]) == "crisis" else "faded")
			var ch := {"t": theme, "a": int(a["a"]), "b": int(a["last"]), "peak": String(a["peak"]), "end": end, "c": d}
			chapters.append(ch)
			while chapters.size() > MAX_CHAPTERS:
				chapters.pop_front()
			if end == "scar":
				scars[theme] = mini(int(scars.get(theme, 0)) + 1, 99)
			closed.append(ch)
			a["st"] = "quiet"
			a["peak"] = "quiet"
			a["res"] = false
	var keep: Array = []
	for b in beats:
		if d - int(b["d"]) < KEEP_DAYS:
			keep.append(b)
	beats = keep
	return closed


func beats_for(d: int) -> Array:
	var out: Array = []
	for b in beats:
		if int(b["d"]) == d:
			out.append(b)
	return out


## Aktivní oblouky [{t, st, days}] seřazené od nejhoršího.
func active_arcs(today: int = -1) -> Array:
	var t := day if today < 0 else today
	var out: Array = []
	for theme in ARC_THEMES:
		if arcs.has(theme) and String(arcs[theme]["st"]) != "quiet":
			out.append({"t": theme, "st": String(arcs[theme]["st"]), "days": maxi(1, t - int(arcs[theme]["a"]) + 1),
				"heat": float(arcs[theme]["heat"])})
	out.sort_custom(func(x, y): return float(x["heat"]) > float(y["heat"]))
	return out


func chapters_closed_on(d: int) -> Array:
	var out: Array = []
	for c in chapters:
		if int(c.get("c", -1)) == d:
			out.append(c)
	return out


## Zápis deníku (text už je hotový a v rodě postavy). Druhý zápis týž den se připojí jako dodatek.
func write_entry(d: int, text: String) -> Dictionary:
	var x := _clean_multiline(text, MAX_ENTRY_TEXT)
	if x == "":
		return {}
	if not entries.is_empty() and int(entries[-1]["d"]) == d:
		var e: Dictionary = entries[-1]
		e["text"] = _clean_multiline(String(e["text"]) + "\n\nDodatek: " + x, MAX_ENTRY_TEXT)
		e["n"] = mini(int(e["n"]) + 1, 9)
		return e
	var ne := {"d": d, "text": x, "n": 1}
	entries.append(ne)
	while entries.size() > MAX_ENTRIES:
		entries.pop_front()
	return ne


static func _clean_multiline(text: String, limit: int) -> String:
	var parts: PackedStringArray = []
	for line in text.split("\n"):
		parts.append(_clean(line, limit))
	var out := "\n".join(parts).strip_edges()
	return out.left(limit)


func times_written(d: int) -> int:
	if not entries.is_empty() and int(entries[-1]["d"]) == d:
		return int(entries[-1]["n"])
	return 0


# ------------------------------------------------------------------ soukromý výstup pro HUD

## Malý soukromý balík do net_detail (jen vlastník): poslední zápis, aktivní oblouky, poslední kapitoly.
func detail_payload() -> Dictionary:
	var out := {}
	if not entries.is_empty():
		out["e"] = [int(entries[-1]["d"]), String(entries[-1]["text"])]
	var ar: Array = []
	for a in active_arcs():
		ar.append([String(THEME_LABEL[a["t"]]), String(ARC_STATE_LABEL[a["st"]]), int(a["days"])])
	if not ar.is_empty():
		out["arc"] = ar
	var ch: Array = []
	for c in chapters.slice(-5):
		ch.append([String(THEME_LABEL[c["t"]]), int(c["a"]), int(c["b"]), String(ENDING_LABEL[c["end"]])])
	if not ch.is_empty():
		out["ch"] = ch
	return out


## Kontrola balíku z cizího zdroje (klient přijímá od serveru): typy, délky, počty. Vrací očištěnou kopii.
static func sanitize_payload(p) -> Dictionary:
	var out := {}
	if typeof(p) != TYPE_DICTIONARY:
		return out
	var e = p.get("e")
	if typeof(e) == TYPE_ARRAY and e.size() == 2 and typeof(e[0]) in [TYPE_INT, TYPE_FLOAT] and typeof(e[1]) == TYPE_STRING:
		out["e"] = [clampi(int(e[0]), 0, 1000000), _clean_multiline(String(e[1]), MAX_ENTRY_TEXT)]
	for key in ["arc", "ch"]:
		var arr = p.get(key)
		if typeof(arr) != TYPE_ARRAY:
			continue
		var clean: Array = []
		for row in arr.slice(0, 8):
			if typeof(row) != TYPE_ARRAY or row.is_empty() or row.size() > 4:
				continue
			var r: Array = []
			var ok := true
			for v in row:
				if typeof(v) == TYPE_STRING:
					r.append(_clean(String(v), 40))
				elif typeof(v) in [TYPE_INT, TYPE_FLOAT] and not is_nan(float(v)):
					r.append(clampi(int(v), 0, 1000000))
				else:
					ok = false
			if ok:
				clean.append(r)
		if not clean.is_empty():
			out[key] = clean
	return out


# ------------------------------------------------------------------ uložení

func to_dict() -> Dictionary:
	return {"v": VERSION, "day": day, "rolled": rolled, "beats": beats.duplicate(true), "milestones": milestones.duplicate(true),
		"arcs": arcs.duplicate(true), "chapters": chapters.duplicate(true), "scars": scars.duplicate(),
		"entries": entries.duplicate(true), "eased": eased.duplicate()}


static func _int_ok(v, lo: int, hi: int) -> bool:
	if typeof(v) == TYPE_FLOAT:
		if is_nan(v) or is_inf(v) or v != floorf(v):
			return false
	elif typeof(v) != TYPE_INT:
		return false
	return int(v) >= lo and int(v) <= hi


static func _num_ok(v, lo: float, hi: float) -> bool:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return false
	var f := float(v)
	return not is_nan(f) and not is_inf(f) and f >= lo and f <= hi


static func _str_ok(v, limit: int) -> bool:
	return typeof(v) == TYPE_STRING and String(v).length() <= limit


static func _keys_exact(d, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


## Striktní kontrola snímku ze savu. "" = v pořádku, jinak popis chyby.
static func validate_snapshot(d) -> String:
	var keys := ["v", "day", "rolled", "beats", "milestones", "arcs", "chapters", "scars", "entries"]
	if typeof(d) == TYPE_DICTIONARY and d.has("v") and _int_ok(d["v"], 2, VERSION):
		keys.append("eased")
	if not _keys_exact(d, keys):
		return "špatné klíče"
	if not _int_ok(d["v"], MIN_VERSION, VERSION):
		return "neznámá verze"
	if d.has("eased"):
		if typeof(d["eased"]) != TYPE_DICTIONARY or d["eased"].size() > ARC_THEMES.size():
			return "špatné zpracování"
		for t in d["eased"]:
			if typeof(t) != TYPE_STRING or not ARC_THEMES.has(t) or not _num_ok(d["eased"][t], 0.0, 1.0):
				return "špatné zpracování"
	if not _int_ok(d["day"], 0, 1000000) or not _int_ok(d["rolled"], 0, 1000000):
		return "špatný den"
	if typeof(d["beats"]) != TYPE_ARRAY or d["beats"].size() > KEEP_DAYS * MAX_BEATS_PER_DAY:
		return "špatné události"
	for b in d["beats"]:
		if not _keys_exact(b, ["d", "m", "k", "w", "x", "s", "n"]):
			return "špatná událost"
		if not _int_ok(b["d"], 0, 1000000) or not _int_ok(b["m"], 0, 1439) or not _int_ok(b["n"], 1, 99):
			return "událost: čísla"
		if typeof(b["k"]) != TYPE_STRING or not KINDS.has(b["k"]) or not _num_ok(b["w"], 0.0, 1.0):
			return "událost: druh/váha"
		if not _str_ok(b["x"], MAX_TEXT) or typeof(b["s"]) != TYPE_BOOL:
			return "událost: text"
	if typeof(d["milestones"]) != TYPE_ARRAY or d["milestones"].size() > MAX_MILESTONES:
		return "špatné milníky"
	for m in d["milestones"]:
		if not _keys_exact(m, ["d", "k", "x", "s"]) or not _int_ok(m["d"], 0, 1000000) \
				or typeof(m["k"]) != TYPE_STRING or not KINDS.has(m["k"]) or not _str_ok(m["x"], MAX_TEXT) or typeof(m["s"]) != TYPE_BOOL:
			return "špatný milník"
	if typeof(d["arcs"]) != TYPE_DICTIONARY or d["arcs"].size() > ARC_THEMES.size():
		return "špatné oblouky"
	for t in d["arcs"]:
		var a = d["arcs"][t]
		if typeof(t) != TYPE_STRING or not ARC_THEMES.has(t) or not _keys_exact(a, ["st", "a", "last", "heat", "peak", "res"]):
			return "špatný oblouk"
		if typeof(a["st"]) != TYPE_STRING or not ARC_STATES.has(a["st"]) or typeof(a["peak"]) != TYPE_STRING or not ARC_STATES.has(a["peak"]):
			return "oblouk: stav"
		if not _int_ok(a["a"], 0, 1000000) or not _int_ok(a["last"], 0, 1000000) or not _num_ok(a["heat"], 0.0, 10.0) or typeof(a["res"]) != TYPE_BOOL:
			return "oblouk: čísla"
	if typeof(d["chapters"]) != TYPE_ARRAY or d["chapters"].size() > MAX_CHAPTERS:
		return "špatné kapitoly"
	for c in d["chapters"]:
		if not _keys_exact(c, ["t", "a", "b", "peak", "end", "c"]) or typeof(c["t"]) != TYPE_STRING or not ARC_THEMES.has(c["t"]):
			return "špatná kapitola"
		if not _int_ok(c["a"], 0, 1000000) or not _int_ok(c["b"], 0, 1000000) or int(c["b"]) < int(c["a"]) \
				or not _int_ok(c["c"], 0, 1000000) or int(c["c"]) < int(c["b"]):
			return "kapitola: dny"
		if typeof(c["peak"]) != TYPE_STRING or not ARC_STATES.has(c["peak"]) or typeof(c["end"]) != TYPE_STRING or not ENDINGS.has(c["end"]):
			return "kapitola: konec"
	if typeof(d["scars"]) != TYPE_DICTIONARY or d["scars"].size() > ARC_THEMES.size():
		return "špatné jizvy"
	for t in d["scars"]:
		if typeof(t) != TYPE_STRING or not ARC_THEMES.has(t) or not _int_ok(d["scars"][t], 0, 99):
			return "špatná jizva"
	if typeof(d["entries"]) != TYPE_ARRAY or d["entries"].size() > MAX_ENTRIES:
		return "špatný deník"
	for e in d["entries"]:
		if not _keys_exact(e, ["d", "text", "n"]) or not _int_ok(e["d"], 0, 1000000) or not _str_ok(e["text"], MAX_ENTRY_TEXT) or not _int_ok(e["n"], 1, 9):
			return "špatný zápis"
	return ""


## Obnova ze savu; při chybě vrátí false a stav nezmění. Čísla z JSON (float) se převedou na int.
func from_dict(d) -> bool:
	if validate_snapshot(d) != "":
		return false
	day = int(d["day"])
	rolled = int(d["rolled"])
	beats = []
	for b in d["beats"]:
		beats.append({"d": int(b["d"]), "m": int(b["m"]), "k": String(b["k"]), "w": float(b["w"]),
			"x": _clean(String(b["x"]), MAX_TEXT), "s": bool(b["s"]), "n": int(b["n"])})
	milestones = []
	for m in d["milestones"]:
		milestones.append({"d": int(m["d"]), "k": String(m["k"]), "x": _clean(String(m["x"]), MAX_TEXT), "s": bool(m["s"])})
	arcs = {}
	for t in d["arcs"]:
		var a: Dictionary = d["arcs"][t]
		arcs[String(t)] = {"st": String(a["st"]), "a": int(a["a"]), "last": int(a["last"]), "heat": float(a["heat"]),
			"peak": String(a["peak"]), "res": bool(a["res"])}
	chapters = []
	for c in d["chapters"]:
		chapters.append({"t": String(c["t"]), "a": int(c["a"]), "b": int(c["b"]), "peak": String(c["peak"]), "end": String(c["end"]), "c": int(c["c"])})
	scars = {}
	for t in d["scars"]:
		scars[String(t)] = int(d["scars"][t])
	entries = []
	for e in d["entries"]:
		entries.append({"d": int(e["d"]), "text": _clean_multiline(String(e["text"]), MAX_ENTRY_TEXT), "n": int(e["n"])})
	# v1 (bez „eased“) = nic zatím nezpracováno.
	eased = {}
	for t in d.get("eased", {}):
		eased[String(t)] = float(d["eased"][t])
	return true


## Text pro HUD z očištěného balíku (sanitize_payload). full = celý zápis + oblouky + kapitoly.
static func render_payload(p: Dictionary, full: bool = false) -> String:
	if p.is_empty():
		return "Deník: zatím prázdný – zápis vznikne, když si postava sedne k deníku („Píše si deník“)."
	var out: PackedStringArray = []
	if p.has("e"):
		var text := String(p["e"][1])
		if not full and text.length() > 280:
			text = text.left(280).strip_edges() + "…"
		out.append("Deník – den %d:\n%s" % [int(p["e"][0]), text])
	else:
		out.append("Deník: dnes ještě nic.")
	if p.has("arc"):
		var parts: PackedStringArray = []
		for r in p["arc"]:
			if r.size() >= 3:
				parts.append("%s (%s, %d. den)" % [String(r[0]), String(r[1]), int(r[2])])
		if not parts.is_empty():
			out.append("Co se táhne: " + ", ".join(parts))
	if full and p.has("ch"):
		out.append("Kapitoly:")
		for r in p["ch"]:
			if r.size() >= 4:
				out.append("  %s, den %d–%d: %s" % [String(r[0]), int(r[1]), int(r[2]), String(r[3])])
	return "\n".join(out)
