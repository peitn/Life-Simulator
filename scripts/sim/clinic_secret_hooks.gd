extends RefCounted
## ClinicSecretHooks – adaptér mezi ClinicSecret (čistá data v HouseholdDynamics.clinic_secret) a světem
## ((c) vztahy, 14. 12. 2026). Jen autorita (offline / server).
##
##   * akce „out_clinic“ (cíl = POSLUCHAČ): oběť vybírá server – nejsilnější sok jednajícího, kterého jednající
##     potkal(a) na poliklinice (Clinic.met). Klient oběť nemůže podstrčit.
##   * dopady (vše × psy.k oběti, min. 0,3 – ztlumená témata slabší, vypnutá = akce nejde):
##       vynášeč – svědomí podle poctivosti, rivalitu v sobě živí, když ho posluchač prokoukne, vztah k němu klesne;
##       posluchač – odsoudí vynášeče / rozpaky / odsoudí oběť (stigma) – vztahy podle toho; soukromá vzpomínka;
##       oběť – dozví se jen, když jí to posluchač řekne: stud a stres, zrada důvěry, rivalita oplátkou, opora od toho,
##       kdo se jí zastal. Docházka na terapii/kliniku se NEMĚNÍ (hledání pomoci se netrestá).
##   * posluchač jiného hráče (MP): jen „slyší“ (soukromá vzpomínka), AI za něj reakci neurčuje.
## Soukromí: nahlas jen neutrální repliky (nikdy „poliklinika“, „terapie“, „psychiatr“); popisek „Šušká si s: X“.

const ClinicSecret := preload("res://scripts/sim/clinic_secret.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")

const ACTION := "out_clinic"
## „Říct to oběti“ (15. 12. 2026, review Grok #710): posluchač řekne oběti, kdo ji vynesl – tón volí hráč(ka).
## „Napsat to oběti“ (16. 12. 2026, review Grok #716/1): zprávou na dálku – oběť nemusí být doma (práce, hospoda, terapie);
## spí-li, zpráva počká ve schránce do probuzení (ClinicSecret.inbox, doručuje tick). Bez chůze a bez rozhovoru.
const TELL_ACTIONS := {"tell_victim_defend": "defend", "tell_victim_neutral": "neutral", "tell_victim_cold": "cold",
	"tell_victim_text": "text"}
const TEXT_ACTION := "tell_victim_text"
## Tón → jak to oběť prožije (stejné dopady jako u automatického nahlášení po vynesení). Zpráva = věcně.
const TELL_OUTCOME := {"defend": "condemned", "neutral": "uneasy", "cold": "judged", "text": "uneasy"}
## Doručování schránky nejvýš jednou za TICK minut.
const TICK := 10.0
## Posluchač, který se oběti zastane, si o vynášeči myslí své; kdo to řekne s odstupem, sám se od oběti odtáhne.
const TELL_DEFEND_REL_A := -3.0
const TELL_COLD_REL_V := -2.0
## Oběť pozná, že se posluchač „přidal ke stigmatu“ (odsouzení oběti / chladný tón).
const JUDGED_VICTIM_REL := -5.0
## Odsoudí-li posluchač oběť, vynášeč z toho nic nemá: i takový posluchač si o něm myslí své (víc než při rozpacích).
const JUDGED_REL_A := -3.0
## Stres oběti, když se to dozví (× k × citlivost na stres).
const VICTIM_STRESS := 10.0
const VICTIM_GRUDGE := 12.0
const VICTIM_REL := -12.0
const RIVAL_BACKLASH := 0.5
const SELF_FEED := 0.05

## Veřejné repliky – nic o klinice, terapii ani psychice.
const LINES := {
	"open": ["Hele… něco ti řeknu. Ale ode mě to nemáš.", "Víš, co jsem zjistil(a)? Jen to nikde neroznášej.",
		"Tohle by tě mohlo zajímat. Ale pšt."],
	"condemned": ["Tohle jsi mi neměl(a) říkat. Fakt ne.", "To je hnusný. Kdo dělá takový věci?",
		"Víš co? Tohle si nech pro sebe. A příště i tohle."],
	"uneasy": ["Aha. No… nevím, co na to říct.", "Hm. To jsem asi vědět nepotřeboval(a).", "…dobře. Asi."],
	"judged": ["Fakt? Tak to vysvětluje dost věcí.", "Hm. Tak to si dám pozor.", "No nazdar."],
	"heard": ["Hm.", "Slyším.", "Jo… dobře."],
	"blocked": ["Vlastně nic. Zapomeň na to.", "Ale nic, to je jedno."],
	# Říct to oběti – nahlas jen to, že někdo „roznáší věci“; nic o tom, co a kde.
	"tell_defend": ["Musím ti něco říct. Někdo o tobě roznáší věci, který mu nepatří. A já to tak nenechám.",
		"Hele, ať to víš ode mě: někdo o tobě mluví za tvými zády. Jsem na tvý straně."],
	"tell_neutral": ["Musíš něco vědět. Někdo o tobě něco roznáší.", "Nechci se do toho plíst, ale ať to víš."],
	"tell_cold": ["Jen ať víš, co se o tobě říká. Co si o tom myslím, je moje věc.", "Někdo o tobě něco vykládá. No… ať to víš."],
	"told_reply_defend": ["…díky. Fakt.", "Cože? Kdo? …dobře. Díky, že to vím od tebe."],
	"told_reply_neutral": ["Aha. Dobře. Díky.", "…to snad ne."],
	"told_reply_cold": ["Aha. A ty si o mně teď myslíš co?", "Fajn. Tak teď to víš i ty."],
	# Zpráva – nahlas nic (píše se), jen neutrální povzdech u čtení.
	"text_sent": ["…odesláno.", "Tak. Ať to ví."],
	"text_read": ["…cože?", "To snad ne."],
}


static func secret_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("clinic_secret") if d != null else null


static func clinic_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("clinic") if d != null else null


static func rivalry_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("rivalry") if d != null else null


static func is_secret(id: String) -> bool:
	return id == ACTION


static func is_tell(id: String) -> bool:
	return TELL_ACTIONS.has(id)


## Zpráva na dálku (bez chůze k oběti a bez rozhovoru).
static func is_remote(id: String) -> bool:
	return id == TEXT_ACTION


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _age(s) -> int:
	return int(s.romance_profile().get("age", 18))


static func _mh(s) -> bool:
	return s != null and s.content_allowed("mental_health")


static func _k(s) -> float:
	if not _mh(s) or s.get("psy") == null:
		return 0.0
	return clampf(float(s.psy.k()), 0.0, 1.0)


static func line(kind: String, s, rng: RandomNumberGenerator) -> String:
	var arr: Array = LINES.get(kind, [""])
	return String(s.gendered(String(arr[rng.randi() % arr.size()])))


static func _owner(world, s) -> int:
	var n = world.get("net")
	if n == null or not is_instance_valid(n) or not n.has_method("owner_peer_of"):
		return 0
	return int(n.owner_peer_of(String(s.name)))


## `x` je postava JINÉHO hráče než `s` (MP) → AI za ni nerozhoduje.
static func _player_owned(world, s, x) -> bool:
	var ox := _owner(world, x)
	return ox != 0 and ox != _owner(world, s)


static func _hx01(s, key: String) -> float:
	var hx = s.get("hexaco")
	if typeof(hx) != TYPE_DICTIONARY:
		return 0.5
	var v = hx.get(key, 0.0)
	if not (typeof(v) in [TYPE_FLOAT, TYPE_INT]) or not is_finite(float(v)):
		return 0.5
	return clampf((float(v) + 1.0) * 0.5, 0.0, 1.0)


static func _honesty(s) -> float:
	if s.has_method("infidelity_profile"):
		return clampf(float(s.infidelity_profile("").get("honesty", 0.5)), 0.0, 1.0)
	return 0.5


static func _care(s) -> float:
	if s.get("psy") != null and s.psy.get("worldview") != null:
		return clampf(float(s.psy.worldview.value("care")), 0.0, 1.0)
	return 0.5


static func _rel(a, b) -> float:
	return float(a.relationships.get(String(b.sim_name), 0.0))


static func _rel_add(a, b, delta: float) -> void:
	var cur := _rel(a, b)
	var nv := clampf(cur + delta, -100.0, 100.0)
	a.relationships[String(b.sim_name)] = nv
	a.note_relationship_change(b, cur, nv)
	a._detail_dirty = true


static func _stigma_fear(s) -> float:
	var TherapyHooks = load("res://scripts/sim/therapy_hooks.gd")
	return clampf(float(TherapyHooks.stigma_fear(s)), 0.0, 1.0)


## Vlastní zkušenost posluchače s pomocí (terapie, krizové centrum, sám tam byl): rozumí, jak to bolí.
static func own_experience(world, l) -> float:
	var n := String(l.sim_name)
	var e := 0.0
	var d = world.get("dynamics")
	if d != null and d.get("therapy") != null and d.therapy.in_course(n):
		e = 1.0
	var c = clinic_of(world)
	if c != null:
		if int(c.crec(n).get("visits", 0)) > 0:
			e = 1.0
		for pr in c.met_pairs:
			if String(pr["a"]) == n or String(pr["b"]) == n:
				e = maxf(e, 0.8)
				break
	return e


## Oběť, kterou by `a` vynesl(a) před `l`: nejsilnější sok (Rivalry, mimo posluchače), kterého `a` potkal(a)
## na poliklinice. null = žádná. Rozhoduje autorita.
static func victim_for(world, a, l):
	var rv = rivalry_of(world)
	var c = clinic_of(world)
	if rv == null or c == null or a == null or l == null:
		return null
	for e in rv.rivals_of(String(a.sim_name), _now(world)):
		var vn := String(e["name"])
		if vn == String(l.sim_name) or not c.met(String(a.sim_name), vn):
			continue
		var v = BillsHooks._sim_by_name(world, vn)
		# Nezletilý sok ani sok s vypnutými tématy se nevybírá – zkusí se další (audit Gemini 14. 12. #1).
		if v != null and v != a and v != l and _age(v) >= 18 and _mh(v):
			return v
	return null


# ------------------------------------------------------------------ příkaz

## Kód důvodu, proč akce teď nejde ("" = jde). s = vynášeč, x = posluchač.
static func command_block(world, s, x, action_id: String) -> String:
	var sec = secret_of(world)
	if sec == null or clinic_of(world) == null or rivalry_of(world) == null or s == null or x == null or not is_secret(action_id):
		return "unknown"
	var v = victim_for(world, s, x)
	var met := v != null
	var vname := String(v.sim_name) if v != null else ""
	if v == null:
		# Sok existuje, ale na klinice jsem ho nepotkal(a) → „nic takového o něm nevíš“ (lepší hláška než „nemáš soka“).
		# Jen pro hlášku: věk ani obsah takového soka se nezkoumá (audit Gemini 14. 12. #4).
		vname = String(rivalry_of(world).top_rival(String(s.sim_name), _now(world), String(x.sim_name)))
	var ctx := {"met": met, "content": _mh(s) and _mh(x) and (v == null or _mh(v)),
		"ages": {"a": _age(s), "l": _age(x), "v": _age(v) if v != null else 18}, "now": _now(world)}
	var b: String = sec.out_block(String(s.sim_name), String(x.sim_name), vname, ctx)
	if b != "":
		return b
	if x.get("away") == true or x._is_sleeping() or s.get("away") == true:
		return "busy"
	return ""


static func block_text(code: String) -> String:
	return ClinicSecret.block_text(code)


## Vynesení (SimAgent._start_clinic_secret). Vrací {"outcome": condemned|uneasy|judged|heard|blocked, "opener", "reply",
## "victim", "self_reveal", "reported", "block"}. Dopady se aplikují hned (výsledek rozhovoru je známý na začátku).
static func start(world, s, x, action_id: String) -> Dictionary:
	var block := command_block(world, s, x, action_id)
	if block != "":
		return {"outcome": "blocked", "block": block}
	var sec = secret_of(world)
	var rv = rivalry_of(world)
	var v = victim_for(world, s, x)
	if v == null or not is_instance_valid(v):
		return {"outcome": "blocked", "block": "no_secret"}  # pojistka (audit Gemini 14. 12.); command_block ji už vyloučil
	var now := _now(world)
	var heard_only := _player_owned(world, s, x)
	var inp := {"stigma": clampf(float(Traits.sum_param(x.trait_profile, "stigma")), 0.0, 1.0), "care": _care(x),
		"rel_v": _rel(x, v), "rel_a": _rel(x, s), "own": own_experience(world, x), "honesty": _honesty(x),
		"heard_only": heard_only}
	var r: Dictionary = sec.resolve(String(s.sim_name), String(x.sim_name), String(v.sim_name), inp, now)
	if r.is_empty():
		return {"outcome": "blocked", "block": "self"}
	var outcome := String(r["outcome"])
	var vf := String(v.first_name())
	var k := maxf(_k(v), 0.3)
	# --- vynášeč
	var prior := int(r.get("repeat", 0))
	rv.feel(String(s.sim_name), String(v.sim_name), "status", SELF_FEED / (1.0 + float(prior)), now)
	var hon := _honesty(s)
	if hon >= 0.35:
		s.ledger.on_hurt_other(String(v.sim_name), 4.0 + 10.0 * hon)
		s.remember("Řekl(a) jsem %s, kam chodí %s. Bylo to pod pás – a ten člověk mě tam viděl taky." % [String(x.first_name()), vf])
	else:
		s.remember("Řekl(a) jsem %s, kam chodí %s. Ať ví, s kým má tu čest." % [String(x.first_name()), vf])
	# --- posluchač
	var sf := String(s.first_name())
	match outcome:
		"condemned":
			_rel_add(x, s, -(6.0 + 6.0 * float(inp["care"])))
			_rel_add(x, v, 2.0)
			x.remember_social(s, "trust_breach", 0.35, "self", "intended")
			x.remember("%s mi vynášel%s, že %s chodí na polikliniku. Tohle se nedělá." % [sf, String(s.gendered("(a)")), vf])
			if prior > 0:
				x.remember("%s to o %s vykládá už po několikáté. Tohle už je tažení." % [sf, vf])
			s.mood.add_moodlet("vynesl_neproslo", "Nevyšlo to – %s mě %s" % [String(x.first_name()), String(x.gendered("prokoukl(a)"))],
				"nesvuj", -4.0, 240.0)
		"uneasy":
			_rel_add(x, s, -2.0)
			x.remember("%s mi pošeptal%s, že %s chodí na polikliniku. Nevím, co s tím." % [sf, String(s.gendered("(a)")), vf])
		"judged":
			_rel_add(x, v, -(3.0 + 5.0 * float(inp["stigma"])))
			# Vynášeč z toho nic nemá: kdo nosí takové věci, tomu se taky nevěří (review Grok #710).
			_rel_add(x, s, JUDGED_REL_A)
			# Stigma se ukazuje postojem, ne nadávkou (audit Gemini 14. 12. #5).
			x.remember("%s mi řekl%s, že %s chodí na polikliniku. Asi to s tím člověkem není v pořádku – radši si budu držet odstup." % [sf,
				String(s.gendered("(a)")), vf])
		_:
			x.remember("%s mi pošeptal%s, že %s chodí na polikliniku." % [sf, String(s.gendered("(a)")), vf])
	if bool(r["self_reveal"]):
		x.remember("Jak to %s ví? Musel%s tam být taky." % [sf, String(s.gendered("(a)"))])
	x._detail_dirty = true
	s._detail_dirty = true
	# --- oběť (jen když jí to posluchač řekne)
	if bool(r["reported"]):
		_victim_learns(world, s, x, v, outcome, k, now)
	return {"outcome": outcome, "opener": line("open", s, s.rng), "reply": line(outcome, x, x.rng), "victim": v,
		"self_reveal": bool(r["self_reveal"]), "reported": bool(r["reported"]), "retaliation": bool(r["retaliation"]),
		"p": r["p"], "repeat": prior}


static func _victim_learns(world, s, x, v, outcome: String, k: float, now: float, via_text := false) -> void:
	var rv = rivalry_of(world)
	var sn := String(s.sim_name)
	rv.feel(String(v.sim_name), sn, "status", RIVAL_BACKLASH, now)
	v.ledger.on_hurt_by(sn, VICTIM_GRUDGE, now)
	v.remember_social(s, "trust_breach", 0.8, "self", "intended")
	_rel_add(v, s, VICTIM_REL)
	if v.get("mental") != null:
		v.mental.on_stressor("stigma", VICTIM_STRESS * k * Traits.mult_param(v.trait_profile, "stress_gain"), v.mental_cfg())
	v.mood.add_moodlet("vynesene_tajemstvi", "Vynáší, kam chodím: " + String(s.first_name()), "smutny", -8.0 * k, 1440.0)
	v.remember("%s řekl%s %s, že chodím na polikliniku. Přitom jsme se tam viděli oba." % [String(s.first_name()),
		String(s.gendered("(a)")), String(x.first_name())])
	if via_text:
		v.remember("Přišlo mi to zprávou od %s." % String(x.first_name()))
		x.remember("Napsal(a) jsem %s, co %s roznáší." % [String(v.first_name()), String(s.first_name())])
	else:
		x.remember("Řekl(a) jsem %s, co %s roznáší." % [String(v.first_name()), String(s.first_name())])
	if outcome == "condemned":
		_rel_add(v, x, 4.0)
		if v.get("mental") != null:
			v.mental.receive_support(_rel(v, x), 0.6, now)
		v.add_joy_moodlet("zastal_se", String(x.gendered("Zastal(a) se mě")) + ": " + String(x.first_name()), "spokojeny", 3.0 * k, 720.0)
		v.remember("%s se mě zastal%s. Neřekl%s mi to, aby mě ponížil%s." % [String(x.first_name()),
			String(x.gendered("(a)")), String(x.gendered("(a)")), String(x.gendered("(a)"))])
	elif outcome == "judged":
		# Oběť pozná, že posluchač se přidal ke stigmatu – i informace může bolet tím, jak je podaná.
		_rel_add(v, x, JUDGED_VICTIM_REL)
		v.remember("%s mi to řekl%s, ale bylo z toho cítit, že si o mně teď myslí svoje." % [String(x.first_name()),
			String(x.gendered("(a)"))])
	v._detail_dirty = true
	x._detail_dirty = true


# ------------------------------------------------------------------ říct to oběti

static func _source_of(world, x, v):
	var sec = secret_of(world)
	if sec == null or x == null or v == null:
		return null
	var by := String(sec.tell_source(String(x.sim_name), String(v.sim_name)))
	return BillsHooks._sim_by_name(world, by) if by != "" else null


## Kód důvodu, proč posluchač `x` teď nemůže oběti `v` říct, kdo ji vynesl ("" = jde). Jen autorita.
static func tell_command_block(world, x, v, action_id: String) -> String:
	var sec = secret_of(world)
	if sec == null or x == null or v == null or not is_tell(action_id):
		return "unknown"
	var src = _source_of(world, x, v)
	var ctx := {"content": _mh(x) and _mh(v), "ages": {"l": _age(x), "v": _age(v)},
		"source_alive": src != null and src != x and src != v}
	var b: String = sec.tell_block(String(x.sim_name), String(v.sim_name), ctx)
	if b != "":
		return b
	if is_remote(action_id):
		# Zpráva dojde kamkoli (oběť v práci, v hospodě, jinde); píše ale posluchač, takže ten musí být doma a vzhůru.
		if x.get("away") == true or x._is_sleeping():
			return "self_busy"
		# Psát se dá jen někomu, koho znám (audit Gemini 16. 12. #7) – ne cizímu jménu zaslechnutému z čekárny.
		if not _has_contact(world, x, v):
			return "no_contact"
		if v._is_sleeping() and sec.pending_from(String(x.sim_name)) >= ClinicSecret.MAX_PENDING_PER_SENDER:
			return "pending_cap"
		return ""
	if v.get("away") == true or v._is_sleeping() or x.get("away") == true:
		return "busy"
	return ""


## Posluchač `x` řekne oběti `v`, kdo ji vynesl (SimAgent._start_clinic_tell). Dopady jako u nahlášení po vynesení
## (_victim_learns) podle tónu; navíc: zastat se → posluchač si o vynášeči myslí své; s odstupem → posluchač se od oběti
## sám odtáhne. Vrací {"outcome": "told"|"blocked", "tone", "opener", "reply", "source", "block"}.
static func tell_start(world, x, v, action_id: String) -> Dictionary:
	var block := tell_command_block(world, x, v, action_id)
	if block != "":
		return {"outcome": "blocked", "block": block}
	var sec = secret_of(world)
	var s = _source_of(world, x, v)
	var tone := String(TELL_ACTIONS[action_id])
	var now := _now(world)
	if s == null:
		return {"outcome": "blocked", "block": "nothing"}
	if is_remote(action_id):
		return _text_start(world, sec, s, x, v, now)
	var r: Dictionary = sec.tell(String(x.sim_name), String(v.sim_name), tone, now)
	if r.is_empty():
		return {"outcome": "blocked", "block": "nothing"}
	var k := maxf(_k(v), 0.3)
	_victim_learns(world, s, x, v, String(TELL_OUTCOME[tone]), k, now)
	match tone:
		"defend":
			_rel_add(x, s, TELL_DEFEND_REL_A)
		"cold":
			_rel_add(x, v, TELL_COLD_REL_V)
	if bool(r.get("known_before", false)):
		v.remember("Už podruhé slyším, že to o mně roznáší %s." % String(s.first_name()))
	x._detail_dirty = true
	v._detail_dirty = true
	return {"outcome": "told", "tone": tone, "opener": line("tell_" + tone, x, x.rng), "reply": line("told_reply_" + tone, v, v.rng),
		"source": s}


## Kontakt na adresáta: známí (vztah v kterémkoli směru) nebo lidé ze stejné parcely/domácnosti (world.sims).
## Cizí jméno zaslechnuté z čekárny nestačí (audit Gemini 16. 12. #7) – připraveno pro návštěvníky z města.
static func _has_contact(world, x, v) -> bool:
	if x.relationships.has(String(v.sim_name)) or v.relationships.has(String(x.sim_name)):
		return true
	var sims = world.get("sims")
	return typeof(sims) == TYPE_ARRAY and (sims as Array).has(x) and (sims as Array).has(v)


## Zpráva oběti (tell_victim_text): vzhůru → dozví se hned (i v práci / v hospodě); spí → čeká ve schránce.
static func _text_start(world, sec, s, x, v, now: float) -> Dictionary:
	var awake: bool = not v._is_sleeping()
	var r: Dictionary = sec.tell(String(x.sim_name), String(v.sim_name), "text", now, awake)
	if r.is_empty():
		return {"outcome": "blocked", "block": "nothing"}
	if awake:
		_read_text(world, s, x, v, bool(r.get("known_before", false)), now)
	else:
		x.remember("Napsal(a) jsem %s, co %s roznáší. Zatím to nečetl(a) – asi spí." % [String(v.first_name()), String(s.first_name())])
		x._detail_dirty = true
	return {"outcome": "told", "tone": "text", "queued": not awake, "opener": line("text_sent", x, x.rng), "reply": "",
		"source": s}


static func _read_text(world, s, x, v, known_before: bool, now: float) -> void:
	_victim_learns(world, s, x, v, String(TELL_OUTCOME["text"]), maxf(_k(v), 0.3), now, true)
	if known_before:
		v.remember("Už podruhé slyším, že to o mně roznáší %s." % String(s.first_name()))
	# Oběť je možná zrovna mimo domov – replika jen, když je vidět (na parcele).
	if v.get("away") != true and v.has_method("say"):
		v.say(line("text_read", v, v.rng))


## Doručování schránky (main → po krocích simulace): kdo se probudil, přečte si čekající zprávy; staré propadnou.
## Témata vypnutá u oběti nebo u pisatele = zpráva počká (a případně propadne) – nic se nedoručí potají.
static func tick(world) -> void:
	var sec = secret_of(world)
	if sec == null or sec.inbox.is_empty():
		return
	var now := _now(world)
	var last := float(sec.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	sec.set_meta("tick_t", now)
	sec.expire_inbox(now)
	var victims := {}
	for k in sec.inbox.keys():
		victims[String(k).split("|")[0]] = true
	var vs: Array = victims.keys()
	vs.sort()
	for vn in vs:
		var v = BillsHooks._sim_by_name(world, String(vn))
		if v == null:
			for k in sec.inbox.keys():
				if String(k).begins_with(String(vn) + "|"):
					sec.inbox.erase(k)
			continue
		if v._is_sleeping():
			continue
		if not _mh(v):
			# Oběť si témata vypnula: čekající zprávy se zahodí (žádný odložený zásah po opětovném zapnutí – audit
			# Gemini 16. 12. #6); pisatel to pak může zkusit znovu.
			for k in sec.inbox.keys():
				if String(k).begins_with(String(vn) + "|"):
					sec._drop_inbox(String(k))
			continue
		var alive := func(nm: String) -> bool: return BillsHooks._sim_by_name(world, nm) != null
		# Jen zprávy od pisatelů, kteří jsou ve hře a mají témata zapnutá; ostatní zůstanou čekat.
		var held := {}
		for k in sec.inbox.keys():
			var p: PackedStringArray = String(k).split("|")
			if p.size() == 2 and p[0] == String(vn):
				var xw = BillsHooks._sim_by_name(world, p[1])
				if xw == null or not _mh(xw):
					held[k] = sec.inbox[k]
		for k in held:
			sec.inbox.erase(k)
		for e in sec.take_inbox(String(vn), now, alive):
			var x = BillsHooks._sim_by_name(world, String(e["l"]))
			var s = BillsHooks._sim_by_name(world, String(e["by"]))
			if x != null and s != null:
				_read_text(world, s, x, v, bool(e["known_before"]), now)
		for k in held:
			sec.inbox[k] = held[k]


# ------------------------------------------------------------------ AI

## Nejvýš jedna úvaha denně a jen u postavy, která má na klinice potkaného soka (rychlá cesta bez hodu jinak).
## Vrací {"id", "target"} nebo {}.
static func ai_choice(world, s) -> Dictionary:
	var sec = secret_of(world)
	var c = clinic_of(world)
	var rv = rivalry_of(world)
	if sec == null or c == null or rv == null or s == null or c.met_pairs.is_empty() or _age(s) < 18 \
			or s.get("away") == true or not _mh(s):
		return {}
	var n := String(s.sim_name)
	var now := _now(world)
	# Rychlá cesta: žádný sok, kterého jsem na klinice potkal(a) → nic se nezapisuje, nic se netáhne.
	var cand = null
	var heat := 0.0
	for e in rv.rivals_of(n, now):
		if c.met(n, String(e["name"])):
			cand = BillsHooks._sim_by_name(world, String(e["name"]))
			heat = float(e["heat"])
			if cand != null:
				break
	if cand == null or _player_owned(world, s, cand):
		return {}
	var revenge: bool = sec.was_exposed_by(n, String(cand.sim_name))
	var p := ClinicSecret.ai_p({"honesty": _honesty(s), "heat": heat, "fear_self": _stigma_fear(s),
		"vindictive_v": 1.0 - _hx01(cand, "agreeableness"), "revenge": revenge,
		"repeat": float(sec.times_outed(n, String(cand.sim_name)))})
	if p <= 0.0:
		return {}
	if not sec.ai_gate(n, now):
		return {}
	if sec.roll() >= p:
		return {}
	# Posluchač: kdo má oběť nejradši (pomluva má co zničit), autora aspoň snese, je doma a vzhůru, ještě to neví.
	var best = null
	var best_rel := 20.0
	for x in BillsHooks._live(world):
		if x == s or x == cand or _age(x) < 18 or _player_owned(world, s, x):
			continue
		if _rel(x, s) < -10.0:
			continue
		var r := _rel(x, cand)
		if r >= best_rel and command_block(world, s, x, ACTION) == "" and victim_for(world, s, x) == cand:
			best = x
			best_rel = r
	if best == null:
		return {}
	return {"id": ACTION, "target": best}


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var sec = secret_of(world)
	var out := PackedStringArray()
	if sec == null or s == null or not _mh(s):
		return out
	var namef := func(nm: String) -> String:
		var x = BillsHooks._sim_by_name(world, nm)
		return String(x.first_name()) if x != null else nm.split(" ")[0]
	for l in sec.private_lines(String(s.sim_name), namef):
		out.append(String(s.gendered(l)))
	return out
