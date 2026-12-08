extends RefCounted
## MedicationHooks – adaptér mezi Medication (čistá data v HouseholdDynamics.medication) a světem ((a) 6. 12. večer).
## Jen autorita (offline / server). Akce léků nesou v katalogu příznak „therapy“, takže je server, HUD i SimAgent vedou
## stejnou cestou jako terapii; TherapyHooks předává id „med_*“ sem.
##
## Dopady (vše × síla témat duševního zdraví; vypnutá témata = nic se nenabízí ani nepočítá):
##   * den na léku: antidepresivum ubírá zátěž a pesimismus deprese, energie (vigour) se zlepší o pár dní dřív než
##     nálada, citlivost úzkosti mírně dolů (podlahy jako u terapie – zranitelnost nezmizí); antipsychotikum tlumí
##     psychotické prožívání a vrací náhled,
##   * vedlejší účinky: nevolnost, horší spánek, neklid na začátku (ad), útlum a neklid (ap); otupělost (ad) strhne
##     strop radosti – míň smutku, ale i míň radosti,
##   * vysazení naráz: vysazovací příznaky (stres, neklid, moodlet); brzké vysazení po zlepšení zvedne riziko návratu,
##   * zklidnění: rychlá úleva od úzkosti, ospalost; s alkoholem nebezpečná kombinace (silný útlum, varování),
##     tolerance a – s povolenými tématy závislostí – závislost a odraz úzkosti po konci předpisu.
## Soukromí: nic z toho nejde do veřejného snímku; návštěva je veřejně „Vyřizuje něco ve městě“, prášek „Bere si
## prášek“ (běžná věc, nic neprozrazuje). Nic z toho není návod: žádné skutečné názvy léků ani dávky.

const Medication := preload("res://scripts/sim/medication.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")

const IDS := ["med_book_public", "med_book_private", "med_visit", "med_take", "med_calm", "med_stop", "med_taper"]
const SENS_FLOOR := 0.7
const BURDEN_FLOOR := 0.05
const AD_BURDEN := 0.016
const AD_PESSIMISM := 0.012
const AD_VIGOUR := 0.03
const AD_SENS := 0.004
const AP_ACTIVITY := 0.09
const AP_CONVICTION := 0.07
const CALM_AROUSAL := 28.0
const CALM_STRESS := 8.0
const CALM_ENERGY := 10.0
const COMBO_ALCOHOL := 0.15
const COMBO_ENERGY := 40.0


static func meds_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("medication") if d != null else null


static func is_med(id: String) -> bool:
	return id.begins_with("med_")


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _mh(s) -> bool:
	return s.content_allowed("mental_health")


static func _k(s) -> float:
	if not _mh(s) or s.get("psy") == null:
		return 0.0
	return clampf(float(s.psy.k()), 0.0, 1.0)


static func _funds(world) -> int:
	var lot = world.get("lot")
	return int(lot.funds) if lot != null else 0


static func _ctx(world, s) -> Dictionary:
	return {"age": int(s.romance_profile().get("age", 18)), "content": _mh(s), "funds": _funds(world),
		"addiction": s.content_allowed("addiction")}


static func command_block(world, s, action_id: String) -> String:
	var m = meds_of(world)
	if m == null or s == null:
		return "unknown"
	if s.get("away") == true:
		return "busy"
	return m.command_block(String(s.sim_name), action_id, _now(world), _ctx(world, s))


static func _bad(s, id: String, label: String, emo: String, strength: float, minutes: float) -> void:
	s.mood.add_moodlet(id, s.gendered(label), emo, strength, minutes)
	s._detail_dirty = true


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


# ------------------------------------------------------------------ stav postavy → co psychiatr řeší

## S čím postava k psychiatrovi přichází (nejsilnější skutečný problém). Vypnutá témata = obecně.
static func kind_of(s) -> String:
	if s.get("psy") == null or not _mh(s):
		return "general"
	if not s.psy.psychosis.is_empty() and float(s.psy.psychosis.activity) >= 0.2:
		return "psychosis"
	var dep := (float(s.mental.dep.burden) - 0.2) * 1.4 + (0.3 if bool(s.mental.dep.episode_active) else 0.0)
	var anx := float(s.mental.vulnerability(s.mental_cfg())) * (0.4 + float(s.mental.stress) / 100.0) \
		+ (0.25 if int(s.mental.panic_count) > 0 else 0.0)
	if maxf(dep, anx) < 0.15:
		return "general"
	return "depression" if dep >= anx else "anxiety"


## Potřeba léčby (0..1) – stejný základ jako u terapie (TherapyHooks.need_of) + psychotické prožívání.
static func need_of(s) -> float:
	if s.get("psy") == null or not _mh(s):
		return 0.0
	var TherapyHooks = load("res://scripts/sim/therapy_hooks.gd")
	var n := float(TherapyHooks.need_of(s))
	if not s.psy.psychosis.is_empty():
		n = maxf(n, clampf(float(s.psy.psychosis.activity) * 1.5, 0.0, 1.0))
	return clampf(n, 0.0, 1.0)


## Akutní úzkost (0..1): vysoké vzrušení, nedávné ataky.
static func acute_of(s) -> float:
	if s.get("mental") == null or not _mh(s):
		return 0.0
	var a := clampf((float(s.mental.arousal) - 30.0) / 50.0, 0.0, 1.0)
	if bool(s.mental.panic_active):
		a = 1.0
	a = maxf(a, clampf(float(s.mental.panic_times.size()) / 3.0, 0.0, 1.0))
	return a


## Riziko závislosti (psychiatr pak nepředepíše zklidnění): rozjetá závislost na látkách nebo hazardu.
static func addiction_risk(world, s) -> bool:
	if s.get("psy") != null and float(s.psy.subs.max_dependence()) >= 0.3:
		return true
	if float(s.mental.tolerance) >= 0.4:
		return true
	var g = world.get("dynamics").get("gambling") if world.get("dynamics") != null else null
	if g != null and g.has_method("addiction_of"):
		return float(g.addiction_of(String(s.sim_name))) >= 0.4
	return false


# ------------------------------------------------------------------ odchod k psychiatrovi

static func begin(world, s, action_id: String) -> Dictionary:
	var m = meds_of(world)
	if m == null or action_id != "med_visit":
		return {"ok": false, "reason": "unknown"}
	var block := command_block(world, s, action_id)
	if block != "":
		if s.by_player:
			s.say(s.gendered(Medication.block_text(block) if block != "busy" else "Teď nejsem doma."))
		return {"ok": false, "reason": block}
	var r: Dictionary = m.begin_visit(String(s.sim_name), _now(world), world.get("lot"))
	if not bool(r.get("ok", false)):
		if s.by_player:
			s.say(s.gendered(Medication.block_text(String(r.get("reason", "")))))
		return r
	if int(r.get("fee", 0)) > 0:
		BillsHooks._broadcast_lot(world)
	r["line"] = "Musím si něco zařídit ve městě. Hodinku."
	return r


# ------------------------------------------------------------------ konec akcí

static func finished(world, s, act: Dictionary, frac: float, interrupted: bool) -> void:
	var m = meds_of(world)
	if m == null or s == null:
		return
	var id := String(act.get("id", ""))
	var n := String(s.sim_name)
	var now := _now(world)
	if id == "med_visit":
		var ev: Dictionary = m.resolve_visit(n, {"frac": frac if interrupted else 1.0, "kind": kind_of(s),
			"need": need_of(s), "acute": acute_of(s), "addiction_risk": addiction_risk(world, s),
			"se_bother": se_bother(world, s), "now": now},
			[s.rng.randf(), s.rng.randf(), s.rng.randf(), s.rng.randf(), s.rng.randf()], world.get("lot"))
		if not ev.is_empty():
			_apply_visit(world, s, ev)
		s._detail_dirty = true
		return
	if interrupted:
		return
	var block := command_block(world, s, id)
	if block != "":
		if s.by_player:
			s.say(s.gendered(Medication.block_text(block) if block != "busy" else "Teď nejsem doma."))
		return
	match id:
		"med_book_public", "med_book_private":
			var r: Dictionary = m.book(n, "public" if id == "med_book_public" else "private", now,
				[s.rng.randf(), s.rng.randf(), s.rng.randf()])
			if bool(r.get("ok", false)):
				s.add_joy_moodlet("lek_objednano", "Objednal(a) jsem se k psychiatrovi. Je to krok", "soustredeny", 2.0 + 2.0 * _k(s), 1440.0)
				s.remember(s.gendered("Objednal(a) jsem se k psychiatrovi (%s)." % Medication.TRACK_LABEL[String(r["track"])]))
				if int(r.get("wait_days", 0)) >= 28:
					_bad(s, "lek_lhuta", "K psychiatrovi se čeká přes měsíc", "nesvuj", -3.0, 1440.0)
		"med_take":
			var t: Dictionary = m.take(n, now)
			if bool(t.get("ok", false)) and bool(t.get("first", false)):
				s.remember(s.gendered("Vzal(a) jsem si první prášek. Prý to zabere až za pár týdnů."))
		"med_calm":
			_calm(world, s, m, now)
		"med_stop":
			var st: Dictionary = m.stop(n, now, [s.rng.randf(), s.rng.randf()])
			if bool(st.get("ok", false)):
				_apply_stop(s, st, "vlastní rozhodnutí")
		"med_taper":
			if m.taper(n, now):
				s.add_joy_moodlet("lek_vysazovani", "S lékařem jsme se domluvili na postupném vysazení", "spokojeny", 3.0, 1440.0)
				s.remember(s.gendered("Domluvil(a) jsem se s psychiatrem, že léky budu postupně vysazovat."))
	s._detail_dirty = true


## Jak moc vedlejší účinky obtěžují (0..1) – postava to na kontrole řekne (vypnutá témata = 0).
static func se_bother(world, s) -> float:
	var m = meds_of(world)
	if m == null or not _mh(s):
		return 0.0
	var r: Dictionary = m.rec(String(s.sim_name))
	if r.is_empty():
		return 0.0
	var e: Dictionary = m.effect(String(s.sim_name), _now(world))
	return clampf(float(e["se"]) + 0.5 * float(e["blunt"]), 0.0, 1.0)


static func _apply_visit(world, s, ev: Dictionary) -> void:
	var k := _k(s)
	if int(ev.get("copay", 0)) > 0:
		BillsHooks._broadcast_lot(world)
	if bool(ev.get("cut_short", false)):
		_bad(s, "lek_utek", "Od psychiatra jsem odešel(a) dřív. Termín je za týden", "nesvuj", -2.0, 720.0)
		return
	if not bool(ev.get("attended", false)):
		return
	if bool(ev.get("first", false)):
		s.remember(s.gendered("Byl(a) jsem poprvé u psychiatra (%s)." % String(ev.get("doctor", ""))))
	match String(ev.get("decision", "")):
		"no_med":
			s.add_joy_moodlet("lek_bez", "Psychiatr vyhodnotil, že léky teď nejsou potřeba. Doporučil terapii", "spokojeny", 2.0, 1440.0)
		"start":
			s.add_joy_moodlet("lek_nasazen", "Mám předepsaný lék. Prý zabere až za pár týdnů", "soustredeny", 2.0 + 2.0 * k, 1440.0)
			s.remember(s.gendered("Psychiatr mi předepsal %s." % Medication.MED_LABEL.get(String(ev.get("med", "")), "lék")))
			if k > 0.0 and s.has_method("inner_positive"):
				s.inner_positive("hope", null)
		"switch":
			s.add_joy_moodlet("lek_zmena", "Psychiatr mi lék změnil. Zkusíme jiný", "soustredeny", 2.0, 1440.0)
			s.remember(s.gendered("Lék mi neseděl, psychiatr ho změnil."))
		"adherence":
			_bad(s, "lek_pravidelnost", "Psychiatr říká, že léky nefungují, když je beru nepravidelně", "nesvuj", -1.0, 720.0)
		_:
			s.add_joy_moodlet("lek_kontrola", "Kontrola u psychiatra. Pokračujeme", "spokojeny", 1.0 + 1.0 * k, 720.0)
	if bool(ev.get("bridge", false)):
		s.remember(s.gendered("Dostal(a) jsem na pár dní něco na zklidnění. S alkoholem nikdy."))
	if bool(ev.get("bridge_refused", false)):
		s.remember(s.gendered("Na zklidnění mi psychiatr nic nedal – kvůli riziku závislosti."))
	if bool(ev.get("no_copay", false)):
		_bad(s, "lek_doplatek", "Na doplatek za léky teď nemám. Recept leží doma", "smutny", -5.0, 2880.0)
		_stress(s, 3.0)


static func _apply_stop(s, st: Dictionary, why: String) -> void:
	var k := _k(s)
	s.remember(s.gendered("Vysadil(a) jsem léky naráz (%s)." % why))
	if bool(st.get("disc", false)):
		_bad(s, "lek_vysazeni", "Vysadil(a) jsem léky naráz. Točí se mi hlava a všechno mě štve", "nesvuj", -5.0 * maxf(k, 0.3), 2880.0)
	if bool(st.get("early", false)) and bool(st.get("felt_better", false)) and k > 0.0 and String(st.get("med", "")) == "ad":
		# Brzké vysazení po zlepšení: zátěž se vrací snáz (riziko návratu, ne jistota).
		s.mental.dep.on_event(0.04 * k, s.mental_cfg())


# ------------------------------------------------------------------ zklidnění

static func _calm(world, s, m, now: float) -> void:
	var n := String(s.sim_name)
	var c: Dictionary = m.calm(n, now, s.content_allowed("addiction"))
	if not bool(c.get("ok", false)):
		return
	var k := _k(s)
	var relief := float(c.get("relief", 1.0)) * maxf(k, 0.3)
	s.mental.arousal = clampf(float(s.mental.arousal) - CALM_AROUSAL * relief, 0.0, 100.0)
	s.mental.stress = clampf(float(s.mental.stress) - CALM_STRESS * relief, 0.0, 100.0)
	if bool(s.mental.panic_active):
		s.mental.end_panic()
	s.needs.values["energy"] = clampf(float(s.needs.values["energy"]) - CALM_ENERGY, 0.0, 100.0)
	if float(s.mental.alcohol) >= COMBO_ALCOHOL:
		# Nebezpečná kombinace: silný útlum, zmatenost. Ve hře žádná čísla ani „jak“ – jen důsledek a varování.
		s.needs.values["energy"] = clampf(float(s.needs.values["energy"]) - COMBO_ENERGY, 0.0, 100.0)
		_bad(s, "lek_kombinace", "Prášek a alkohol – nebezpečná kombinace. Motá se mi hlava, skoro nevím o světě", "nesvuj", -10.0, 720.0)
		s.remember(s.gendered("Vzal(a) jsem si prášek na zklidnění po pití. Bylo mi hodně zle."))
		m.stats["combo"] = int(m.stats["combo"]) + 1
		_stress(s, 6.0)
		for x in BillsHooks._adults_home(world, n):
			if not x._is_sleeping():
				x.remember("%s byl%s úplně mimo – prášky a pití." % [s.first_name(), BillsHooks._past_suffix(s)])
				x.mood.add_moodlet("lek_strach_" + String(s.name), "Bojím se o %s" % s.first_name(), "nesvuj", -4.0, 720.0)
				x._detail_dirty = true
	else:
		s.add_joy_moodlet("lek_zklidneni", "Prášek zabral. Jako v bavlnce", "spokojeny", 2.0 + 2.0 * relief, 240.0)
	if float(c.get("dep", 0.0)) >= Medication.REBOUND_DEP and k > 0.0:
		_bad(s, "lek_zavislost", "Bez toho prášku už to skoro nedám", "nesvuj", -2.0, 720.0)


# ------------------------------------------------------------------ denní dopady

static func _apply_day(world, s, m, ev: Dictionary, now: float) -> void:
	var n := String(s.sim_name)
	var k := _k(s)
	if bool(ev.get("lapsed", false)):
		_apply_stop(s, {"disc": ev.get("disc", false), "early": ev.get("early", false),
			"felt_better": bool(m.rec(n).get("felt", false)), "med": ev.get("med_before", "")}, "došly prášky" if bool(ev.get("ran_out", false)) else "přestal(a) jsem je brát")
	if bool(ev.get("tapered", false)):
		s.add_joy_moodlet("lek_vysazeno", "Léky jsou postupně vysazené. Uvidíme", "spokojeny", 3.0, 2880.0)
		s.remember(s.gendered("Po domluvě s lékařem jsem léky postupně vysadil(a)."))
	if bool(ev.get("felt", false)) and k > 0.0:
		s.add_joy_moodlet("lek_zabira", "Léky asi začínají zabírat", "spokojeny", 3.0 + 3.0 * k, 2880.0)
	if bool(ev.get("rebound", false)) and k > 0.0:
		s.remember(s.gendered("Předpis na zklidnění skončil a úzkost je horší. Odezní to."))
	if k <= 0.0:
		return
	var e: Dictionary = m.effect(n, now)
	var days := clampi(int(ev.get("days", 1)), 1, 3)
	var dep = s.mental.dep
	var cfg: Dictionary = s.mental_cfg()
	var med := String(e["med"])
	var eff := float(e["eff"]) * k * float(days)
	if med == "ad" and (eff > 0.0 or float(e["vigour"]) > 0.0):
		var burden_before := float(dep.burden)
		var sens_before := float(s.mental.sensitivity)
		dep.burden = float(dep.burden) - AD_BURDEN * eff
		dep.pessimism = clampf(float(dep.pessimism) - AD_PESSIMISM * eff, 0.0, 1.0)
		dep.vigour = clampf(float(dep.vigour) + AD_VIGOUR * float(e["vigour"]) * k * float(days), 0.0, 1.0)
		s.mental.sensitivity = float(s.mental.sensitivity) - AD_SENS * eff
		var floor_s := float(s.mental.baseline_sensitivity(cfg)) * SENS_FLOOR
		s.mental.sensitivity = maxf(float(s.mental.sensitivity), minf(sens_before, floor_s))
		dep.burden = maxf(float(dep.burden), minf(burden_before, BURDEN_FLOOR))
	elif med == "ap" and eff > 0.0 and not s.psy.psychosis.is_empty():
		var ps = s.psy.psychosis
		ps.activity = clampf(float(ps.activity) * (1.0 - AP_ACTIVITY * minf(eff, 1.0)), 0.0, 1.0)
		ps.conviction = clampf(float(ps.conviction) * (1.0 - AP_CONVICTION * minf(eff, 1.0)), 0.0, 1.0)
		ps.on_help(now)
	var se := float(e["se"]) * k
	if se >= 0.08:
		var day := Medication.day_of(now)
		if med == "ad":
			match posmod(day, 3):
				0:
					_bad(s, "lek_nevolnost", "Od léků je mi zle od žaludku", "nesvuj", -4.0 * se, 1440.0)
				1:
					s.needs.values["energy"] = clampf(float(s.needs.values["energy"]) - 10.0 * se, 0.0, 100.0)
					_bad(s, "lek_spanek", "Po lécích blbě spím", "nesvuj", -3.0 * se, 1440.0)
				_:
					s.mental.arousal = clampf(float(s.mental.arousal) + 8.0 * se, 0.0, 100.0)
					_bad(s, "lek_neklid", "Léky mě zatím spíš rozhodily – neklid", "nesvuj", -3.0 * se, 1440.0)
		elif med == "ap":
			if posmod(day, 2) == 0:
				s.needs.values["energy"] = clampf(float(s.needs.values["energy"]) - 14.0 * se, 0.0, 100.0)
				_bad(s, "lek_utlum", "Jsem po lécích jak v mlze", "nesvuj", -4.0 * se, 1440.0)
			else:
				s.mental.arousal = clampf(float(s.mental.arousal) + 6.0 * se, 0.0, 100.0)
				_bad(s, "lek_neposeda", "Nemůžu obsedět, nohy pořád v pohybu", "nesvuj", -3.0 * se, 1440.0)
	var blunt := float(e["blunt"]) * k
	if blunt >= 0.1:
		dep.hedonic = minf(float(dep.hedonic), 1.0 - 0.25 * blunt)
		s.mental.positive_arousal = float(s.mental.positive_arousal) * (1.0 - 0.3 * blunt)
		_bad(s, "lek_sklo", "Jako bych byl(a) za sklem", "nesvuj", -1.5 * blunt, 1440.0)
	var disc := float(e["disc"]) * maxf(k, 0.3)
	if disc > 0.0:
		_stress(s, 4.0 * disc)
		s.mental.arousal = clampf(float(s.mental.arousal) + 5.0 * disc, 0.0, 100.0)
		_bad(s, "lek_vysazovani_priznaky", "Vysazování: závratě a podrážděnost", "nesvuj", -5.0 * disc, 1440.0)
	var reb := float(e["rebound"]) * k
	if reb > 0.0:
		s.mental.arousal = clampf(float(s.mental.arousal) + 10.0 * reb, 0.0, 100.0)
		s.mental.sensitivity = clampf(float(s.mental.sensitivity) + 0.008 * reb, 0.02, 1.0)
		_bad(s, "lek_odraz", "Bez prášků na zklidnění je úzkost horší", "nesvuj", -4.0 * reb, 1440.0)
	s._detail_dirty = true


# ------------------------------------------------------------------ periodický krok

static func tick(world) -> void:
	var m = meds_of(world)
	if m == null or m.people.is_empty():
		return
	var now := _now(world)
	var last := float(m.get_meta("tick_t", -1.0e12))
	if now - last < 10.0 and now >= last:
		return
	m.set_meta("tick_t", now)
	for s in BillsHooks._live(world):
		var n := String(s.sim_name)
		if not m.people.has(n):
			continue
		var r: Dictionary = m.rec(n)
		# Vypnutá témata (i uprostřed hry, Gemini #11): účetnictví stojí – žádné vynechané dávky, vysazení ani
		# vzpomínky; po zapnutí se pokračuje od dneška (nic se zpětně nedohání).
		if not _mh(s):
			r["day_done"] = Medication.day_of(now)
			continue
		if bool(r["in_visit"]) and String(s.current_action.get("id", "")) != "med_visit":
			m.resolve_visit(n, {"frac": 0.0, "now": now}, [], null)
			continue
		var miss: Dictionary = m.check_missed(n, now)
		if not miss.is_empty() and _mh(s):
			if bool(miss.get("dropped", false)):
				_bad(s, "lek_vyrazeni", "Psychiatr mě po vynechaných kontrolách vyřadil", "smutny", -5.0, 2880.0)
				s.remember(s.gendered("Vynechal(a) jsem kontroly a psychiatr mě vyřadil."))
			else:
				_bad(s, "lek_vynechano", "Vynechal(a) jsem kontrolu u psychiatra", "nesvuj", -2.0, 1440.0)
		if int(r["day_done"]) != Medication.day_of(now):
			var med_before := String(r["med"])
			var ev: Dictionary = m.daily(n, now, [s.rng.randf(), s.rng.randf(), s.rng.randf()]) \
				if (med_before != "" or int(r["bridge_left"]) > 0 or float(r["disc_until"]) > now or float(r["rebound_until"]) > now) \
				else m.daily(n, now, [])
			ev["med_before"] = med_before
			if int(ev.get("days", 0)) > 0 or bool(ev.get("lapsed", false)):
				_apply_day(world, s, m, ev, now)


# ------------------------------------------------------------------ AI a HUD

static func ai_choice(world, s) -> String:
	var m = meds_of(world)
	if m == null or s == null or s.get("away") == true or not _mh(s):
		return ""
	if int(s.romance_profile().get("age", 18)) < 18:
		return ""
	var n := String(s.sim_name)
	var r: Dictionary = m.rec(n)
	var need := need_of(s)
	if r.is_empty() and need < 0.55:
		return ""
	var TherapyHooks = load("res://scripts/sim/therapy_hooks.gd")
	var now := _now(world)
	var inp := {"need": need, "barrier": float(s.mental.dep.barrier(0.3)), "funds": _funds(world),
		"stigma_fear": float(TherapyHooks.stigma_fear(s)), "arousal": float(s.mental.arousal),
		"alcohol": float(s.mental.alcohol), "impulsive": clampf(float(Traits.flag_strength(s.trait_profile, "impulsive")), 0.0, 1.0),
		"hour": int(fposmod(now, Medication.DAY) / 60.0), "rng": s.rng}
	var id: String = m.ai_choice(n, inp, now)
	if id != "" and command_block(world, s, id) != "":
		return ""
	return id


static func private_lines(world, s) -> PackedStringArray:
	var m = meds_of(world)
	var out := PackedStringArray()
	if m == null or s == null or not _mh(s):
		return out
	for line in m.private_lines(String(s.sim_name), _now(world)):
		out.append(s.gendered(line))
	return out
