extends RefCounted
## ClinicHooks – adaptér mezi Clinic (čistá data v HouseholdDynamics.clinic) a světem ((b) svět, 13. 12. 2026).
## Jen autorita (offline / server). TherapyHooks sem předává akci „crisis_center“ (příznak „therapy“ v katalogu,
## takže ji server, HUD i SimAgent vedou stejně jako terapii) a hlásí příchod/odchod na sezení a k psychiatrovi.
##
## Dopady (vše × psy.k(): ztlumená témata = slabší; vypnutá = krizové centrum nejde a setkání jsou neutrální):
##   * krizové centrum: akutní úleva (stres a vzrušení dolů, ne pod rozumnou mez), opora od člověka, který
##     poslouchá, méně beznaděje, plán „co dělat, až bude zle“ (soukromý řádek) a doporučení na terapii;
##     odchod z půlky = jen krátká poznámka, cesta zpátky zůstává otevřená;
##   * čekárna: kdo se tam potká, sdílí soukromé vědomí; blízcí si „nejsem v tom jen já“, nepřátelé trapnou chvíli.
## Soukromí: veřejně je návštěva „Vyřizuje něco ve městě“, nahlas se o klinice nemluví. Setkání se do drbů nepouští.

const Clinic := preload("res://scripts/sim/clinic.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const MedicationHooks := preload("res://scripts/sim/medication_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Therapy := preload("res://scripts/sim/therapy.gd")

const TICK := 10.0
## Která akce znamená pobyt na klinice a ve kterém křídle.
const VISIT_WING := {"therapy_session": "therapy", "med_visit": "psychiatry", "crisis_center": "crisis"}
## Krizové centrum: úleva stresu (× k) a mez, pod kterou to samo nesrazí.
const CRISIS_STRESS_CUT := 30.0
const CRISIS_STRESS_FLOOR := 25.0
const CRISIS_AROUSAL_CUT := 30.0
const CRISIS_HOPELESS_CUT := 0.3
const HOSTILE_REL := -25.0


static func clinic_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("clinic") if d != null else null


static func is_clinic(id: String) -> bool:
	return id == "crisis_center"


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _adult(s) -> bool:
	return int(s.romance_profile().get("age", 18)) >= 18


static func _mh(s) -> bool:
	return s.content_allowed("mental_health")


static func _k(s) -> float:
	if not _mh(s) or s.get("psy") == null:
		return 0.0
	return clampf(float(s.psy.k()), 0.0, 1.0)


static func _therapy(world):
	var d = world.get("dynamics")
	return d.get("therapy") if d != null else null


# ------------------------------------------------------------------ akutní stav

## Jak akutní je krize (0..1): panika a vysoké vzrušení, extrémní stres, silná beznaděj, těžká epizoda deprese,
## rozjeté psychotické prožívání. Vypnutá témata = 0.
static func acute_of(s) -> float:
	if s == null or s.get("mental") == null or not _mh(s):
		return 0.0
	var a := float(MedicationHooks.acute_of(s))
	a = maxf(a, clampf((float(s.mental.stress) - 80.0) / 20.0, 0.0, 1.0))
	if s.get("psy") != null:
		a = maxf(a, clampf((float(s.psy.voice.hopelessness) - 0.55) / 0.4, 0.0, 1.0))
		if not s.psy.psychosis.is_empty():
			a = maxf(a, clampf(float(s.psy.psychosis.activity), 0.0, 1.0))
	if bool(s.mental.dep.episode_active) and float(s.mental.dep.burden) >= 0.6:
		a = maxf(a, 0.75)
	return clampf(a, 0.0, 1.0)


# ------------------------------------------------------------------ krizové centrum: příkaz

static func command_block(world, s, action_id: String) -> String:
	var c = clinic_of(world)
	if c == null or s == null or not is_clinic(action_id):
		return "unknown"
	if s.get("away") == true:
		return "busy"
	var b: String = c.crisis_block(String(s.sim_name), _now(world), {"content": _mh(s), "age": int(s.romance_profile().get("age", 18))})
	# Vlastní kódy kliniky s předponou (TherapyHooks.block_text je pak pozná; „already_there“ má i terapie).
	return b if b in ["", "content", "minor", "busy"] else "crisis_" + b


static func block_text(code: String) -> String:
	return Clinic.block_text(code.trim_prefix("crisis_"))


static func begin(world, s, action_id: String) -> Dictionary:
	var c = clinic_of(world)
	if c == null or not is_clinic(action_id):
		return {"ok": false, "reason": "unknown"}
	var block := command_block(world, s, action_id)
	# Odmítnutí se NEŘÍKÁ nahlas (audit Gemini 13. 12. #5): replika say() je slyšet i u ostatních hráčů a text
	# o krizovém centru by návštěvu prozradil. Hráč důvod dostane soukromě už při ověření příkazu (net_session).
	if block != "":
		return {"ok": false, "reason": block}
	var r: Dictionary = c.crisis_begin(String(s.sim_name), _now(world))
	if not bool(r.get("ok", false)):
		return r
	arrive(world, s, "crisis")
	# Nahlas nic o krizovém centru – jen neutrální odchod.
	r["line"] = "Potřebuju na chvíli ven. Za pár hodin jsem zpátky."
	return r


# ------------------------------------------------------------------ příchod / odchod a čekárna

## Postava dorazila na kliniku (sezení, psychiatr, krizové centrum). Zapíše přítomnost a vyhodnotí, koho potká.
static func arrive(world, s, wing: String) -> void:
	var c = clinic_of(world)
	if c == null or s == null or not Clinic.is_wing(wing):
		return
	var now := _now(world)
	var n := String(s.sim_name)
	var others: Array = c.enter(n, wing, now)
	if others.is_empty():
		return
	var live := {}
	for x in BillsHooks._live(world):
		live[String(x.sim_name)] = x
	for o in others:
		var x = live.get(String(o["name"]))
		if x == null or x == s or not _adult(s) or not _adult(x):
			continue
		if s.rng.randf() >= Clinic.notice_p(wing, String(o["wing"])):
			continue
		var m: Dictionary = c.note_meet(n, String(x.sim_name), now)
		if m.is_empty():
			continue
		_apply_meet(s, x, wing, String(o["wing"]), bool(m["first"]))
		_apply_meet(x, s, String(o["wing"]), wing, bool(m["first"]))


static func depart(world, s) -> void:
	var c = clinic_of(world)
	if c != null and s != null:
		c.leave(String(s.sim_name))


## Kde se viděli (z pohledu `p`): stejné patro = čekárna, jinak poliklinika obecně.
static func _where(wing_p: String, wing_q: String) -> String:
	if Clinic.floor_of(wing_p) != Clinic.floor_of(wing_q):
		return "na poliklinice"
	return "na krizovém centru" if wing_p == "crisis" else "v čekárně ve druhém patře polikliniky"


static func _apply_meet(p, q, wing_p: String, wing_q: String, first: bool) -> void:
	var qn := String(q.first_name())
	if not _mh(p):
		# Vypnutá témata: jen neutrální fakt (poliklinika má i praktika a zubaře).
		if first:
			p.remember("Potkal(a) jsem %s na poliklinice." % qn)
		return
	var k := maxf(_k(p), 0.3)
	var rel := float(p.relationships.get(String(q.sim_name), 0.0))
	var where := _where(wing_p, wing_q)
	if rel <= HOSTILE_REL:
		if first:
			p.mood.add_moodlet("klinika_trapne_" + String(q.name), p.gendered("Potkal(a) jsem %s %s. Zrovna tam" % [qn, where]),
				"nesvuj", -3.0 * k, 720.0)
			p.remember("Potkal(a) jsem %s %s. Ani jeden z nás nic neřekl. Kam chodíme, je naše věc." % [qn, where])
			# Malý stres jen z VLASTNÍHO strachu ze stigmatu (vnitřní stigma postavy), ne trest za vyhledání pomoci.
			var TherapyHooks = load("res://scripts/sim/therapy_hooks.gd")
			var fear := float(TherapyHooks.stigma_fear(p))
			if fear > 0.0:
				p.mental.on_stressor("life", 3.0 * fear * k * Traits.mult_param(p.trait_profile, "stress_gain"), p.mental_cfg())
			p._detail_dirty = true
		return
	var delta := 3.0 if first else 1.0
	var cur := float(p.relationships.get(String(q.sim_name), 0.0))
	var nv := clampf(cur + delta, -100.0, 100.0)
	p.relationships[String(q.sim_name)] = nv
	p.note_relationship_change(q, cur, nv)
	if first:
		p.add_joy_moodlet("klinika_nejsem_sam", p.gendered("Potkal(a) jsem %s %s. Nejsem v tom jen já" % [qn, where]),
			"spokojeny", 2.0 + 2.0 * k, 720.0)
		p.remember("Potkal(a) jsem %s %s. Nikdo nic nevysvětloval, jen jsme na sebe kývli." % [qn, where])
	p._detail_dirty = true


## Potkali se někdy na klinice? (TherapyHooks._tell: kdo tě tam viděl, nezlehčuje.)
static func met(world, a: String, b: String) -> bool:
	var c = clinic_of(world)
	return c != null and c.met(a, b)


# ------------------------------------------------------------------ krizové centrum: konec návštěvy

static func finished(world, s, act: Dictionary, frac: float, interrupted: bool) -> void:
	var c = clinic_of(world)
	if c == null or s == null or not is_clinic(String(act.get("id", ""))):
		return
	depart(world, s)
	var n := String(s.sim_name)
	var now := _now(world)
	var t = _therapy(world)
	var in_course: bool = t != null and t.in_course(n)
	var ev: Dictionary = c.crisis_resolve(n, {"frac": frac if interrupted else 1.0, "now": now, "in_course": in_course})
	if ev.is_empty() or not _mh(s):
		return
	if bool(ev.get("left_early", false)):
		s.mood.add_moodlet("krize_odchod", s.gendered("Z krizového centra jsem odešel(a) dřív. Můžu se tam vrátit"),
			"nesvuj", -1.0, 360.0)
		s._detail_dirty = true
		return
	_apply_crisis(s, ev, now)


static func _apply_crisis(s, ev: Dictionary, now: float) -> void:
	var k := _k(s)
	var ms = s.mental
	var stress := float(ms.stress)
	var arousal := float(ms.arousal)
	ms.stress = maxf(stress - CRISIS_STRESS_CUT * k, minf(stress, CRISIS_STRESS_FLOOR))
	ms.arousal = maxf(arousal - CRISIS_AROUSAL_CUT * k, minf(arousal, 20.0))
	ms.receive_support(30.0, 0.8 * k, now)
	ms.apply_coping("seek_help", clampf(0.6 * k, 0.0, 1.0), {"now": now, "day": Therapy.day_of(now),
		"energy": float(s.needs.values["energy"]), "hunger": float(s.needs.values["hunger"]), "cfg": s.mental_cfg()})
	if s.get("psy") != null and k > 0.0:
		s.psy.voice.hopelessness = float(s.psy.voice.hopelessness) * (1.0 - CRISIS_HOPELESS_CUT * k)
		s.psy.voice.resolve("", 0.3 * k)
		if s.psy.get("trauma") != null:
			s.psy.trauma.arousal = float(s.psy.trauma.arousal) * (1.0 - 0.4 * k)
		if not s.psy.psychosis.is_empty():
			s.psy.psychosis.on_help(now)
	# Mez platí pro součet všech kroků (i opora a coping výše): jedna návštěva není vypínač stresu.
	ms.stress = maxf(float(ms.stress), minf(stress, CRISIS_STRESS_FLOOR))
	ms.arousal = maxf(float(ms.arousal), minf(arousal, 20.0))
	s.add_joy_moodlet("krize_vyslechli", "Na krizovém centru mě vyslechli. Je to o kousek snesitelnější", "spokojeny",
		3.0 + 3.0 * k, 720.0)
	if bool(ev.get("first", false)):
		s.remember("Byl(a) jsem na krizovém centru. Nikdo mě nesoudil.")
	if bool(ev.get("plan_new", false)):
		s.remember("Sepsali jsme spolu, co dělat, až bude zle: komu zavolat, co mi pomáhá, kam jít.")
	if bool(ev.get("referral", false)):
		s.remember("Na krizovém centru mi dali doporučení na terapii – přes pojišťovnu se dostanu dřív.")
	if k > 0.0 and s.has_method("inner_positive"):
		s.inner_positive("hope", null)
	s._detail_dirty = true


# ------------------------------------------------------------------ periodický krok

## Úklid přítomnosti: kdo „je na klinice“, ale už tam nedělá žádnou návštěvu (přerušené načtení, odpojení,
## zrušená akce), z kliniky odejde. Rozjetá návštěva krizového centra bez akce = nedoběhla.
static func tick(world) -> void:
	var c = clinic_of(world)
	if c == null or (c.presence.is_empty() and c.crisis.is_empty()):
		return
	var now := _now(world)
	var last := float(c.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	c.set_meta("tick_t", now)
	var live := {}
	for x in BillsHooks._live(world):
		live[String(x.sim_name)] = x
	for n in c.presence.keys():
		var x = live.get(String(n))
		var wing := String(c.presence[n]["wing"])
		if x == null or String(VISIT_WING.get(String(x.current_action.get("id", "")), "")) != wing or x.get("away") != true:
			c.leave(String(n))
	for n in c.crisis.keys():
		var r: Dictionary = c.crisis[n]
		if not bool(r["in_visit"]):
			continue
		var x2 = live.get(String(n))
		if x2 == null or String(x2.current_action.get("id", "")) != "crisis_center":
			c.crisis_resolve(String(n), {"frac": 0.0, "now": now})


# ------------------------------------------------------------------ AI a HUD

static func ai_choice(world, s) -> String:
	var c = clinic_of(world)
	if c == null or s == null or s.get("away") == true or not _adult(s) or not _mh(s):
		return ""
	# Rychlá cesta: bez akutní krize nic nepočítá a netáhne hod (většina postav, většinu času).
	var acute := acute_of(s)
	if acute < Clinic.AI_ACUTE:
		return ""
	var n := String(s.sim_name)
	var now := _now(world)
	var TherapyHooks = load("res://scripts/sim/therapy_hooks.gd")
	var soon := false
	var t = _therapy(world)
	if t != null and t.in_course(n):
		var dt := float(t.rec(n).get("next_appt", -1.0)) - now
		soon = dt >= 0.0 and dt <= Clinic.DAY
	var inp := {"acute": acute, "need": float(MedicationHooks.need_of(s)), "barrier": float(s.mental.dep.barrier(0.5)),
		"stigma_fear": float(TherapyHooks.stigma_fear(s)), "appt_soon": soon, "rng": s.rng}
	if c.ai_crisis(n, inp, now) and command_block(world, s, "crisis_center") == "":
		return "crisis_center"
	return ""


static func private_lines(world, s) -> PackedStringArray:
	var c = clinic_of(world)
	var out := PackedStringArray()
	if c == null or s == null or not _mh(s):
		return out
	for line in c.private_lines(String(s.sim_name), _now(world)):
		out.append(s.gendered(line))
	return out
