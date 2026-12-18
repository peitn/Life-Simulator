extends RefCounted
## DiaryWriter – zápis do deníku v 1. osobě z kroniky dne ((g) emergentní příběhy, 12. 12. 2026).
##
## compose(chronicle, day, mind, opts) → text se značkami rodu „(a)“ (volající ho pošle přes sim.gendered()).
## Styl podle stavu z _mind_detail(): úzkost (přeskakuje, víc obav), skleslost (krátce, ploše, méně událostí),
## zvýšená fáze (hodně událostí, vykřičníky), opilost, dobrý den, obyčejný den.
## Syrový jazyk patří k tónu hry; cenzuru sprostých slov řeší až zobrazení (GameSettings.filter_profanity).
## Citlivé události (sebepoškozování / potíže s jídlem) se NIKDY necitují: když je téma povolené, deník je zmíní
## jen pocitem a směrem k pomoci; když ne, vůbec. Žádná čísla, metody, nic, co by šlo „optimalizovat“.
## Deterministické: stejné vstupy a stejné opts.seed = stejný text (na serveru i v testech).

const LifeChronicle := preload("res://scripts/sim/life_chronicle.gd")

const STYLES := ["anxious", "flat", "elevated", "drunk", "good", "plain"]
const MAX_BEATS := {"anxious": 4, "flat": 2, "elevated": 6, "drunk": 3, "good": 4, "plain": 4}

const OPEN := {
	"anxious": ["Nemůžu se soustředit, tak to aspoň napíšu.", "Srdce mi pořád buší. Zkusím to sepsat, třeba to pomůže.",
		"Hlava jede na plný obrátky. Popořadě, jo?"],
	"flat": ["Den.", "Nevím, co psát.", "Zase den."],
	"elevated": ["Dneska je všechno nějak víc!", "Píšu rychle, protože toho je strašně moc!", "Tolik nápadů, že nevím, kde začít!"],
	"drunk": ["Jsem trochu… no. Píšu to teď, ráno bych se styděl(a).", "Možná jsem měl(a) míň pít. Možná ne.",
		"Ruka mi trochu ujíždí."],
	"good": ["Dneska to šlo.", "Konečně den, kdy se dá dýchat.", "Docela dobrej den, kupodivu."],
	"plain": ["Tak co dneska.", "Krátce, než usnu.", "Co se dneska stalo."],
}

const CLOSE := {
	"anxious": ["Zítra to bude jiný. Musí.", "Zkusím dýchat pomalu a jít spát.", "Furt mám pocit, že na něco zapomínám."],
	"flat": ["Jdu spát.", "Víc toho není.", "Nevím, proč to sem vůbec píšu. Asi aby něco zůstalo."],
	"elevated": ["Zítra začnu všechno najednou!", "Spát se mi vůbec nechce.", "Tohle bude velký, cítím to!"],
	"drunk": ["Dobrou, deníčku.", "Ráno to radši nebudu číst.", "Kurva, ta hlava zítra."],
	"good": ["Kéž by takových dnů bylo víc.", "Tohle si chci pamatovat.", "Uvidíme zítra."],
	"plain": ["Tak zase zítra.", "To je asi všechno.", "Dobrou."],
}

const MUNDANE := {
	"anxious": ["Nic se nestalo, a stejně se celý den něčeho bojím."],
	"flat": ["Nic. Prostě nic."],
	"elevated": ["Nic zvláštního se nestalo, ale mám pocit, že se brzo stane!"],
	"drunk": ["Nic se nestalo. Asi proto to pití."],
	"good": ["Nic velkýho se nestalo a bylo to fajn."],
	"plain": ["Obyčejnej den. Jídlo, spánek, pár slov s ostatníma."],
}

## Reakce na druh události (1. osoba). Bez jmen – fakt už v kronice je.
const REFLECT := {
	"eviction": ["Do prdele. Kam půjdeme?", "Tohle je dno. Nebo aspoň jeho okraj."],
	"debt": ["Dluhy mě dusí. Každý zazvonění u dveří je on.", "Jak jsem se do toho zase dostal(a)?"],
	"debt_paid": ["Konečně. Jako by mi někdo slez ze zad.", "Jsem venku. Už nikdy."],
	"loan": ["Další dluh. Ale aspoň legální.", "Snad to splatím dřív, než to splatí mě."],
	"betrayed_money": ["Lež do očí. Naše prachy.", "Nevím, jestli mě víc sere ta ztráta, nebo ta lež."],
	"gambling": ["Ještě jedna a vyhraju to zpátky. Tak to vždycky začíná.", "Nikomu to neřeknu. Zase."],
	"gambling_session": ["Zase jsem sázel(a). Jen na chvíli, říkal(a) jsem si."],
	"gambling_stop": ["Zapsal(a) jsem se, ať na to nemůžu. Je to ponižující a správný.", "První krok. Asi."],
	"relapse": ["Zase. Věděl(a) jsem, že to přijde, a stejně jsem to udělal(a).", "Nenávidím se za to. Ale zítra je další den."],
	"hustle_relapse": ["Slib vydržel pár dní. Prachy jsou prachy."],
	"big_win": ["Ten pocit… právě proto je to tak nebezpečný."],
	"substance": ["Bylo mi tak zle, že jsem se bál(a).", "Tohle už nebyla legrace."],
	"drinking": ["Jedno. Pak další.", "Pil(a) jsem, abych nemusel(a) myslet."],
	"hustle": ["Prachy načerno. Dokud to nikdo neví, je to v pohodě. Ne?", "Sere pes, odkud jsou. Účty se platit musej."],
	"hustle_stop": ["Končím s tím. Myslím to vážně. Asi."],
	"police": ["Teď to mám černý na bílým.", "Tohle mi už nikdo nesmaže."],
	"job_loss": ["Vyhodili mě. Jako psa.", "Co teď? Nájem nepočká."],
	"quit_job": ["Odešel(a) jsem. Buď nejlepší, nebo nejhorší rozhodnutí.", "Konečně volno. A taky bez prachů."],
	"work_trouble": ["Šéf mě má v zuby.", "Další výtka. Ještě pár a letím."],
	"work_conflict": ["V práci se hraje špinavě. Já taky, nebo prohraju?", "Komu tam ještě můžu věřit?"],
	"work_setback": ["Povýšení dostal někdo jinej. Samozřejmě."],
	"unemployed": ["Fronta na úřadě. Nikdo se na nikoho nedívá."],
	"new_job": ["Nová práce! Snad to tentokrát vydrží.", "Začínám znova. Zase."],
	"promotion": ["Povýšili mě! Někdo si všiml, že se snažím.", "Tak tohle jsem nečekal(a)."],
	"work_shift": ["Práce jako práce."],
	"work_comeback": ["Zkušebka za mnou. Po tom všem zase stojím na nohou.", "Nikdo mi to nedal zadarmo. Ale dal(a) jsem to."],
	"work_lie": ["V pohovoru jsem mlžil(a). Teď se modlím, aby se to neprovalilo.", "Lež má krátký nohy. Snad ne tak krátký."],
	"work_reference": ["Prosit o přímluvu je ponižující. Ale bez lidí to nejde.", "Někdo za mě ručí. Nesmím to podělat."],
	"breakup": ["Je konec. Ještě to nedochází.", "Postel je najednou moc velká."],
	"romance": ["Myslím, že jsem zamilovan{y}. Hloupost. Krásná hloupost.", "Usmívám se jak idiot."],
	"coming_out": ["Řekl(a) jsem to nahlas. Bojím se, co bude.", "Bylo to těžký vyslovit."],
	"accepted": ["Někdo blízký mě přijal takhle, jak jsem. Brečel(a) jsem úlevou."],
	"rejected": ["Odmítnutí od někoho blízkýho bolí jinak.", "Tak teď vím, na čem jsem. Bolí to."],
	"outed": ["Nebylo to jejich, aby to říkali. Bylo to moje.", "Cítím se nah{y}."],
	"told_secret": ["Řekl(a) jsem, co jsem neměl(a). Proč to dělám?"],
	"heard_identity": ["Někdo se mi svěřil. Ještě to v sobě rovnám."],
	"care": ["Něco s tím dělám. Počítá se to.", "Nevím, jestli to pomáhá, ale jdu do toho."],
	"care_drop": ["Vzdal(a) jsem to. Zase.", "Možná jindy. Možná s někým jiným."],
	"meds_trouble": ["S těma práškama je to na hlavu.", "Tělo dělá, co chce."],
	"therapy_session": ["Hodina mluvení. Unaven{y} jako po směně.", "Řekl(a) jsem tam věci, co jsem nikdy nikomu."],
	"panic": ["Přepadlo mě to zase. Pak to přešlo, jako vždycky.", "Ruce, dech, srdce. Pak to přešlo."],
	"cried": ["Brečel(a) jsem. Nevím přesně proč.", "Slzy si nevybírají chvíli."],
	"stigma": ["Seber se. Jako by to šlo vypnout.", "Příště radši nic neřeknu."],
	"support": ["Někdo si všiml. To je víc, než jsem čekal(a).", "Nebyl(a) jsem v tom úplně opuštěn{y}."],
	"conflict": ["Zase hádka. Proč to vždycky skončí řvaním?", "Řekl(a) jsem věci, co nejdou vzít zpátky."],
	"reconcile": ["Udobřili jsme se. Aspoň na chvíli.", "Ulevilo se mi."],
	"gossip": ["Lidi si furt něco povídaj. Komu věřit?", "Drby. Vždycky ty zasraný drby."],
	"someone_struggles": ["Mám o někoho strach.", "Nevím, jak pomoct."],
	"rel_down": ["Mezi námi to skřípe.", "Zase o jednoho člověka míň, komu můžu věřit."],
	"rel_up": ["Mám o kamaráda víc. Nebo aspoň to tak vypadá.", "S někým si fakt rozumím."],
	"trauma": ["Tohle ve mně zůstane.", "Nechci na to myslet a stejně myslím."],
	"cheated_on": ["Podvod. Celou dobu. A já jak debil nic neviděl(a).", "Nevím, jestli víc bolí ta zrada, nebo to, že jsem tomu věřil(a)."],
	"brushed_off": ["Otevřel(a) jsem se a dostal(a) jsem zeď.", "Příště si to nechám pro sebe."],
	"rejected_romance": ["Košem. Ego v prdeli.", "No, aspoň vím, na čem jsem."],
	"low_day": ["Těžko. Prostě těžko.", "Všechno stálo hrozně moc síly."],
	"territory": ["Někdo mi zase lezl do postele. Jsem snad hotel?", "Moje postel. Jediná věc, co tu je fakt moje."],
	"rootless": ["Zase gauč. Nemám tu ani kout, kterej by byl můj.", "Spím, kde se dá. Doma, a stejně jako host."],
	"high_energy": ["Energie mi teče z uší.", "Nemůžu se zastavit."],
	"unreal": ["Všechno bylo jako za sklem.", "Jako bych se díval(a) na vlastní život z dálky."],
	"cut_down": ["Řekl(a) jsem si dost. Uvidíme, jak dlouho to vydrží."],
	"good_moment": ["Malá radost, ale počítá se.", "Tohle mi udělalo dobře."],
	"talked": ["Konečně jsem o tom s někým mluvil(a). Nezmizelo to, ale už to nenesu jen v sobě.",
		"Řekl(a) jsem to nahlas a svět se nezbořil."],
	"misc": ["Asi nic důležitýho. Ale stalo se to."],
}

## Citlivé události: jen pocit a směr k pomoci. Nikdy fakt, metoda, číslo.
const SENSITIVE_LINE := "Byl to těžký den uvnitř. Nechci to rozepisovat – chci o tom s někým mluvit."

const ARC_ACTIVE := {
	"money": "S penězma je to v háji už %d. den.",
	"love": "Se vztahem se to táhne už %d. den.",
	"work": "V práci je to na draka už %d. den.",
	"addiction": "Pořád to se mnou cloumá – %d. den.",
	"mind": "Hlava mi nedá pokoj už %d. den.",
	"conflict": "Doma je dusno už %d. den.",
	"law": "Pořád se ohlížím přes rameno – %d. den.",
	"identity": "Pořád řeším, kdo to ví a jak se ke mně budou chovat – %d. den.",
}
const ARC_RESOLVING := "Možná se to začíná dávat dohromady."
const ARC_SCAR_RETURN := "A je to tu zase. Myslel(a) jsem, že tohle mám za sebou."
const CHAPTER_END := {
	"resolved": "Myslím, že to s %s mám za sebou.",
	"faded": "To s %s nějak vyšumělo. Ani nevím kdy.",
	"scar": "To s %s skončilo, ale nic se nevyřešilo. Nosím si to dál.",
}
const CHAPTER_WORD := {"money": "penězma", "love": "láskou", "work": "prací", "addiction": "závislostí",
	"mind": "hlavou", "conflict": "hádkama", "law": "zákonem", "identity": "tím, kdo jsem"}


## Styl zápisu ze soukromého mind detailu (low 0–100, anhedonia, stress, panic, elev 0–1, drunk 0–1) a nálady.
static func style_for(mind: Dictionary, mood_value: float = 0.0, conditions: bool = true) -> String:
	var stress := _f(mind.get("stress", 0.0))
	if bool(mind.get("panic", false)) or stress >= 75.0:
		return "anxious"
	if conditions and (_f(mind.get("low", 0.0)) >= 55.0 or bool(mind.get("anhedonia", false))):
		return "flat"
	if conditions and _f(mind.get("elev", 0.0)) >= 0.5:
		return "elevated"
	if _f(mind.get("drunk", 0.0)) >= 0.4:
		return "drunk"
	if _f(mood_value) >= 30.0:
		return "good"
	return "plain"


static func _f(v) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return 0.0
	var f := float(v)
	return 0.0 if is_nan(f) or is_inf(f) else f


static func _pick(arr: Array, rng: RandomNumberGenerator) -> String:
	if arr.is_empty():
		return ""
	return String(arr[rng.randi_range(0, arr.size() - 1)])


static func _sentence(x: String) -> String:
	var t := x.strip_edges()
	if t == "":
		return ""
	if not (t.ends_with(".") or t.ends_with("!") or t.ends_with("?") or t.ends_with("…")):
		t += "."
	return t


## Vybere události dne: nejtěžší (citlivé jen když smí), pak chronologicky.
static func pick_beats(beats: Array, style: String, allow_sensitive: bool) -> Array:
	var pool: Array = []
	for b in beats:
		if bool(b.get("s", false)) and not allow_sensitive:
			continue
		pool.append(b)
	pool.sort_custom(func(a, b): return float(a["w"]) > float(b["w"]) or (float(a["w"]) == float(b["w"]) and int(a["m"]) < int(b["m"])))
	var n: int = MAX_BEATS.get(style, 4)
	var chosen := pool.slice(0, n)
	chosen.sort_custom(func(a, b): return int(a["m"]) < int(b["m"]))
	return chosen


## Hlavní skládání. opts: seed:int, allow_sensitive:bool, conditions:bool, mood:float.
static func compose(ch, day: int, mind: Dictionary, opts: Dictionary = {}) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(opts.get("seed", day * 7919 + 17))
	var conditions := bool(opts.get("conditions", true))
	var allow_sensitive := bool(opts.get("allow_sensitive", false))
	var style := style_for(mind, _f(opts.get("mood", 0.0)), conditions)
	var lines: PackedStringArray = []
	lines.append("Den %d." % day)
	lines.append(_pick(OPEN[style], rng))
	var chosen := pick_beats(ch.beats_for(day), style, allow_sensitive)
	var sensitive_done := false
	for b in chosen:
		if bool(b.get("s", false)):
			if not sensitive_done:
				lines.append(SENSITIVE_LINE)
				sensitive_done = true
			continue
		var fact := _sentence(String(b["x"]))
		if int(b.get("n", 1)) >= 3:
			fact += " Víckrát."
		var refl := ""
		var kind := String(b["k"])
		# Skleslost: na reflexi často nezbývá síla. Zvýšená fáze: reflexe vždy, s vykřičníkem.
		if style == "flat":
			if rng.randf() < 0.4:
				refl = _pick(REFLECT.get(kind, REFLECT["misc"]), rng)
		else:
			refl = _pick(REFLECT.get(kind, REFLECT["misc"]), rng)
		if style == "elevated" and refl.ends_with("."):
			refl = refl.trim_suffix(".") + "!"
		lines.append((fact + " " + refl).strip_edges())
		if style == "anxious" and rng.randf() < 0.35:
			lines.append("A co když to bude horší?")
	if chosen.is_empty():
		lines.append(_pick(MUNDANE[style], rng))
	# Oblouky: nejvýš dva, skleslost jen jeden.
	var arcs: Array = ch.active_arcs(day)
	var arc_n := 1 if style == "flat" else 2
	var shown := 0
	for a in arcs:
		if shown >= arc_n:
			break
		var t := String(a["t"])
		if t == "mind" and not conditions:
			continue
		if String(a["st"]) == "resolving":
			lines.append(ARC_RESOLVING)
		elif String(a["st"]) == "crisis" or int(a["days"]) >= 3:
			if int(ch.scars.get(t, 0)) > 0 and int(a["days"]) <= 2:
				lines.append(ARC_SCAR_RETURN)
			else:
				lines.append(ARC_ACTIVE[t] % int(a["days"]))
		else:
			continue
		shown += 1
	for c in ch.chapters_closed_on(day):
		var t2 := String(c["t"])
		if t2 == "mind" and not conditions:
			continue
		lines.append(CHAPTER_END[String(c["end"])] % CHAPTER_WORD.get(t2, "tím"))
	lines.append(_pick(CLOSE[style], rng))
	var out := "\n".join(lines)
	return out.left(LifeChronicle.MAX_ENTRY_TEXT)
