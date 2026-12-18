extends RefCounted
## TherapyHooks – adaptér mezi Therapy (čistá data v HouseholdDynamics) a světem ((a), 6. 12. 2026).
## Jen autorita (offline / server). Platba soukromé terapie jde z rozpočtu parcely (LotGrid.funds) neutrálně.
##
## Dopady na postavu (vše × psy.k(): témata ztlumená = slabší, vypnutá = terapie vůbec nejde):
##   * sezení: opora a pocit kontroly (coping „seek_help“ s habituací), citlivost úzkosti dolů (ne pod podíl
##     výchozí), zátěž a pesimismus deprese podle fokusu, zpracování traumatu a zrady (on_support), beznaděj a
##     přemítání, psychotické prožívání, potíže s jídlem jen přes oporu, chutě u závislosti; těžké sezení dočasně
##     bolí; roztržka mrzí, její oprava posílí; dokončení sníží „jizvu“ po depresi (relaps),
##   * domácí úkol: malý krok podle fokusu (zápis, dech / uzemnění, malá aktivita, nevyslaný dopis),
##   * absence: storno (soukromě), vyřazení (pojišťovna), výčitky – a hlavně příští termín platí dál,
##   * říct doma: reakce podle rysu stigma, vztahu a stresu posluchače (opora × „na cvokaře?“).
## Soukromí: nic z toho nejde do veřejného snímku; veřejně je sezení „Vyřizuje něco ve městě“ a repliky nahlas
## o terapii nemluví (kromě vlastního rozhodnutí říct to doma).

const Therapy := preload("res://scripts/sim/therapy.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")
## Psychiatr a léky (6. 12. večer): akce „med_*“ nesou příznak „therapy“ a jdou přes tento adaptér dál.
const MedicationHooks := preload("res://scripts/sim/medication_hooks.gd")
const Medication := preload("res://scripts/sim/medication.gd")
## Poliklinika (13. 12. 2026): krizové centrum (akce „crisis_center“ nese příznak „therapy“) a čekárna.
const ClinicHooks := preload("res://scripts/sim/clinic_hooks.gd")

const TICK := 10.0
## Citlivost úzkosti po sezení klesá nejvýš na tento podíl výchozí (zranitelnost nezmizí).
const SENS_FLOOR := 0.6
const SENS_STEP := 0.012
const MASTERY_STEP := 0.02
const BURDEN_STEP_FOCUS := 0.02
const BURDEN_STEP := 0.008
const BURDEN_FLOOR := 0.05
const PESSIMISM_STEP := 0.03
const SCAR_KEEP := 0.8
const HOPELESS_CUT := 0.35
const CRAVING_CUT := 0.3
## Po kolika dnech čekání přijde (jednou) moodlet „pořád čekám“.
const WAIT_NOTE_DAYS := 7


static func therapy_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("therapy") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _adult(s) -> bool:
	return int(s.romance_profile().get("age", 18)) >= 18


static func _mh(s) -> bool:
	return s.content_allowed("mental_health")


## Síla psychických dopadů (0 = vypnuto, ztlumeno < 1).
static func _k(s) -> float:
	if not _mh(s) or s.get("psy") == null:
		return 0.0
	return clampf(float(s.psy.k()), 0.0, 1.0)


static func _funds(world) -> int:
	var lot = world.get("lot")
	return int(lot.funds) if lot != null else 0


static func _ctx(world, s) -> Dictionary:
	return {"age": int(s.romance_profile().get("age", 18)), "content": _mh(s), "funds": _funds(world)}


static func command_block(world, s, action_id: String) -> String:
	if ClinicHooks.is_clinic(action_id):
		return ClinicHooks.command_block(world, s, action_id)
	if MedicationHooks.is_med(action_id):
		return MedicationHooks.command_block(world, s, action_id)
	var t = therapy_of(world)
	if t == null or s == null:
		return "unknown"
	if s.get("away") == true:
		return "busy"
	return t.command_block(String(s.sim_name), action_id, _now(world), _ctx(world, s))


static func block_text(code: String) -> String:
	if code == "busy":
		return "Teď nejsem doma."
	if code.begins_with("med_"):
		return Medication.block_text(code)
	if code.begins_with("crisis_"):
		return ClinicHooks.block_text(code)
	return Therapy.block_text(code)


static func _bad(s, id: String, label: String, emo: String, strength: float, minutes: float) -> void:
	s.mood.add_moodlet(id, s.gendered(label), emo, strength, minutes)
	s._detail_dirty = true


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


# ------------------------------------------------------------------ stav postavy → fokus a potřeba

## Na co se sezení zaměří: nejsilnější skutečný problém (bez něj „jak se mi žije“). Vypnutá témata = obecně.
static func focus_of(s) -> String:
	if s.get("psy") == null or not _mh(s):
		return "general"
	var now: float = s.now()
	var cand := {
		"trauma": float(s.psy.trauma.help_need()) + (0.2 if s.psy.trauma.has_imprints() else 0.0),
		"betrayal": float(s.psy.betrayal.help_need(now)) + (0.15 if not s.psy.betrayal.is_empty() else 0.0),
		"depression": (float(s.mental.dep.burden) - 0.2) * 1.4,
		"anxiety": float(s.mental.vulnerability(s.mental_cfg())) * (0.4 + float(s.mental.stress) / 100.0),
		"addiction": (float(s.psy.subs.max_dependence()) - 0.3) * 1.2 if s.content_allowed("addiction") else 0.0,
		# Sociální deprivace (stupeň ≥ 2): help_need 0,2..0,7 → fokus „samota a odtržení od lidí“.
		"isolation": float(s.psy.socdep.help_need(1.0)) + (0.1 if int(s.psy.socdep.stage) >= 2 else 0.0) if s.psy.get("socdep") != null else 0.0,
	}
	var best := "general"
	var bv := 0.15
	for k in ["trauma", "betrayal", "depression", "anxiety", "addiction", "isolation"]:
		if float(cand[k]) > bv:
			bv = float(cand[k])
			best = k
	return best


## Jak moc postava pomoc potřebuje (0..1) – podklad pro rozhodnutí AI objednat se.
static func need_of(s) -> float:
	if s.get("psy") == null or not _mh(s):
		return 0.0
	var n := float(s.psyche_gate("help")) if s.has_method("psyche_gate") else 0.0
	n = maxf(n, clampf((float(s.mental.dep.burden) - 0.3) * 1.6, 0.0, 1.0))
	n = maxf(n, clampf(float(s.mental.vulnerability(s.mental_cfg())) * float(s.mental.stress) / 70.0, 0.0, 1.0))
	if bool(s.mental.dep.episode_active):
		n = maxf(n, 0.5)
	return clampf(n, 0.0, 1.0)


## Vlastní obava „co tomu řeknou“ (vnitřní stigma): přísný pohled na psychiku, sociální úzkost, přesvědčení o
## vlastní vadnosti. Nikdy nezamyká – jen ubírá na ochotě.
static func stigma_fear(s) -> float:
	var f := 0.15 + 0.6 * float(Traits.sum_param(s.trait_profile, "stigma"))
	if s.get("psy") != null:
		f += 0.3 * float(s.psy.social_anxiety)
	var sd = s.get("self_defectiveness_belief")
	if typeof(sd) == TYPE_FLOAT or typeof(sd) == TYPE_INT:
		f += 0.2 * float(sd)
	return clampf(f, 0.0, 1.0)


# ------------------------------------------------------------------ odchod na sezení

## Začátek sezení (SimAgent._begin_acting u akce s „away“ + „therapy“). Vrací {"ok", "reason", "line"}.
static func begin(world, s, action_id: String) -> Dictionary:
	if ClinicHooks.is_clinic(action_id):
		return ClinicHooks.begin(world, s, action_id)
	if action_id == "med_visit":
		var mr: Dictionary = MedicationHooks.begin(world, s, action_id)
		if bool(mr.get("ok", false)):
			ClinicHooks.arrive(world, s, "psychiatry")
		return mr
	var t = therapy_of(world)
	if t == null or action_id != "therapy_session":
		return {"ok": false, "reason": "unknown"}
	var block := command_block(world, s, action_id)
	if block != "":
		if s.by_player:
			s.say(s.gendered(block_text(block)))
		return {"ok": false, "reason": block}
	var r: Dictionary = t.begin_session(String(s.sim_name), _now(world), world.get("lot"))
	if not bool(r.get("ok", false)):
		if s.by_player:
			s.say(s.gendered(block_text(String(r.get("reason", "")))))
		return r
	if int(r.get("fee", 0)) > 0:
		BillsHooks._broadcast_lot(world)
	# Na poliklinice: přítomnost a čekárna (koho tam potká).
	ClinicHooks.arrive(world, s, "therapy")
	# Nahlas nic o terapii – jen neutrální odchod (repliky slyší okolí i v multiplayeru).
	r["line"] = "Jdu si něco vyřídit. Za dvě hodiny jsem zpátky."
	return r


# ------------------------------------------------------------------ konec akcí

static func finished(world, s, act: Dictionary, frac: float, interrupted: bool) -> void:
	var aid := String(act.get("id", ""))
	if ClinicHooks.is_clinic(aid):
		ClinicHooks.finished(world, s, act, frac, interrupted)
		return
	if ClinicHooks.VISIT_WING.has(aid):
		ClinicHooks.depart(world, s)
	if MedicationHooks.is_med(aid):
		MedicationHooks.finished(world, s, act, frac, interrupted)
		return
	var t = therapy_of(world)
	if t == null or s == null:
		return
	var id := String(act.get("id", ""))
	var n := String(s.sim_name)
	var now := _now(world)
	if id == "therapy_session":
		var ev: Dictionary = t.resolve_session(n, {"frac": frac if interrupted else 1.0, "focus": focus_of(s),
			"readiness": float(s.mental.mastery), "now": now}, [s.rng.randf(), s.rng.randf(), s.rng.randf()])
		if not ev.is_empty():
			_apply_session(world, s, ev, now)
		return
	if interrupted:
		return
	var block := command_block(world, s, id)
	if block != "":
		if s.by_player:
			s.say(s.gendered(block_text(block)))
		return
	match id:
		"therapy_book_public", "therapy_book_private":
			var track := "public" if id == "therapy_book_public" else "private"
			# Doporučení z krizového centra zkrátí čekání přes pojišťovnu (a spotřebuje se jen tím objednáním).
			var cl = ClinicHooks.clinic_of(world)
			var referral: bool = track == "public" and cl != null and cl.referral_active(n, now)
			var r: Dictionary = t.book(n, track, now, [s.rng.randf(), s.rng.randf(), s.rng.randf()], referral)
			if bool(r.get("ok", false)):
				if referral:
					cl.use_referral(n, now)
				_apply_booked(s, r, now)
		"therapy_homework":
			if t.do_homework(n, now):
				_apply_homework(world, s, String(t.rec(n).get("homework", "general")), now)
		"therapy_quit":
			var q: Dictionary = t.quit(n, now)
			if bool(q.get("ok", false)):
				_apply_quit(s, q)
		"therapy_tell":
			_tell(world, s, t, now)
		"therapy_cancel":
			var c: Dictionary = t.cancel(n, now)
			if bool(c.get("ok", false)):
				# Omluva není selhání – jen trochu výčitek a další termín platí.
				_bad(s, "terapie_omluva", "Omluvil(a) jsem se z terapie. Příště tam musím", "nesvuj", -1.0, 720.0)
				s.remember(s.gendered("Omluvil(a) jsem se z terapie, další termín %s." % Therapy.appt_text(float(c["appt"]), now)))
	s._detail_dirty = true


static func _apply_booked(s, r: Dictionary, now: float) -> void:
	var k := _k(s)
	s.add_joy_moodlet("terapie_objednano", "Objednal(a) jsem se na terapii. Aspoň něco", "soustredeny", 3.0 + 2.0 * k, 1440.0)
	s.mental.mastery = clampf(float(s.mental.mastery) + 0.01 * k, 0.0, 1.0)
	s.remember(s.gendered("Objednal(a) jsem se na terapii (%s)." % Therapy.TRACK_LABEL[String(r["track"])]))
	if bool(r.get("referral", false)):
		s.remember("S doporučením z krizového centra jsem se dostal(a) na terapii dřív.")
	if int(r.get("wait_days", 0)) >= 21:
		_bad(s, "terapie_lhuta", "Na terapii se čeká týdny. Do té doby to musím nějak dát", "nesvuj", -3.0, 1440.0)
	if k > 0.0 and s.has_method("inner_positive"):
		s.inner_positive("hope", null)


static func _apply_homework(world, s, focus: String, now: float) -> void:
	var k := _k(s)
	var ctx := {"now": now, "day": Therapy.day_of(now), "energy": float(s.needs.values["energy"]),
		"hunger": float(s.needs.values["hunger"])}
	match focus:
		"anxiety":
			s.mental.apply_coping("breathe", k, ctx)
		"trauma":
			s.mental.apply_coping("breathe", k, ctx)
			if k > 0.0 and s.has_method("_trauma_grounding"):
				s._trauma_grounding()
		"depression":
			s.mental.dep.on_activity("therapy_homework", 0.5, 0.1 * k, now)
		"betrayal":
			s.mental.apply_coping("journal", k, ctx)
			if k > 0.0 and s.has_method("_betrayal_support"):
				s._betrayal_support(0.25 * k, null)
		"addiction":
			s.mental.apply_coping("journal", k, ctx)
			_cut_cravings(s, 0.5 * CRAVING_CUT * k)
		"isolation":
			# Ozvat se někomu: povrchní, ale skutečný kontakt + menší zrezivění (malý krok, ne náhrada vztahů).
			if s.has_method("socdep_contact"):
				s.socdep_contact("text", null, clampf(k, 0.0, 1.0))
			if s.has_method("socdep_therapy"):
				s.socdep_therapy(0.3 * k, true)
		_:
			s.mental.apply_coping("journal", k, ctx)
	s.mental.mastery = clampf(float(s.mental.mastery) + 0.01 * k, 0.0, 1.0)
	s.add_joy_moodlet("terapie_ukol", "Udělal(a) jsem úkol z terapie", "spokojeny", 2.0 + 2.0 * k, 480.0)


static func _apply_quit(s, q: Dictionary) -> void:
	if bool(q.get("fit_hint", false)):
		s.add_joy_moodlet("terapie_jiny", "Zkusím jiného terapeuta. To je v pořádku", "spokojeny", 2.0, 720.0)
		s.remember(s.gendered("Skončil(a) jsem u terapeuta, který mi neseděl."))
	elif bool(q.get("early", false)):
		_bad(s, "terapie_konec_brzy", "S terapií jsem skončil(a) dřív, než to začalo", "nesvuj", -2.0, 720.0)
		s.remember(s.gendered("Skončil(a) jsem s terapií po pár sezeních."))
	else:
		s.remember(s.gendered("Ukončil(a) jsem terapii."))


static func _cut_cravings(s, amount: float) -> void:
	if s.get("psy") == null or amount <= 0.0 or not s.content_allowed("addiction"):
		return
	for id in s.psy.subs.IDS:
		var st: Dictionary = s.psy.subs._st(id)
		if st.has("craving"):
			st["craving"] = clampf(float(st["craving"]) * (1.0 - amount), 0.0, 1.0)


# ------------------------------------------------------------------ sezení – dopady

const LearnedSilenceHooks := preload("res://scripts/sim/learned_silence_hooks.gd")


static func _apply_session(world, s, ev: Dictionary, now: float) -> void:
	var k := _k(s)
	if bool(ev.get("cut_short", false)):
		_bad(s, "terapie_utek", "Ze sezení jsem utekl(a). Příště to zkusím vydržet", "nesvuj", -3.0, 720.0)
		s._detail_dirty = true
		return
	if not bool(ev.get("attended", false)):
		return
	# Klesající výnos v rámci kurzu (audit Gemini 6. 12. #2): pozdější sezení spíš upevňují, než ubírají další
	# zátěž – terapie není kalkulačka na mazání vlastností postavy. Pokrok kurzu (0..1) ubere až polovinu.
	var e := clampf(float(ev.get("eff", 0.0)), 0.0, 1.2) * k * (1.0 - 0.5 * clampf(float(ev.get("progress", 0.0)), 0.0, 1.0))
	var focus := String(ev.get("focus", "general"))
	var cfg: Dictionary = s.mental_cfg()
	var floor_s: float = float(s.mental.baseline_sensitivity(cfg)) * SENS_FLOOR
	var sens_before := float(s.mental.sensitivity)
	var dep = s.mental.dep
	var burden_before := float(dep.burden)
	# Opora a pocit kontroly: coping „odborná pomoc“ (habituace, denní strop).
	s.mental.apply_coping("seek_help", clampf(e, 0.0, 1.0), {"now": now, "day": Therapy.day_of(now),
		"energy": float(s.needs.values["energy"]), "hunger": float(s.needs.values["hunger"]), "cfg": cfg})
	s.mental.mastery = clampf(float(s.mental.mastery) + MASTERY_STEP * e, 0.0, 1.0)
	s.mental.sensitivity = float(s.mental.sensitivity) - SENS_STEP * e * (1.5 if focus == "anxiety" else 1.0)
	var step := BURDEN_STEP_FOCUS if focus == "depression" else BURDEN_STEP
	dep.burden = float(dep.burden) - step * e
	dep.pessimism = clampf(float(dep.pessimism) - PESSIMISM_STEP * e, 0.0, 1.0)
	dep.on_connection(clampf(0.3 + 0.5 * float(ev.get("alliance", 0.3)), 0.0, 1.0) * clampf(k, 0.0, 1.0), now)
	# Sociální deprivace: sezení je i lidský kontakt (terapeutický vztah); fokus „isolation“ cílí na stažení
	# a zrezivělé dovednosti. Samotu samu léčí hlavně kontakt s lidmi, terapie vztahy nenahrazuje.
	if s.has_method("socdep_contact"):
		s.socdep_contact("therapy", null, clampf(0.3 + 0.5 * float(ev.get("alliance", 0.3)), 0.0, 1.0))
	if e > 0.0 and s.has_method("socdep_therapy"):
		s.socdep_therapy(e, focus == "isolation")
	if e > 0.0:
		if s.has_method("_trauma_support"):
			s._trauma_support(clampf(0.35 + 0.65 * e, 0.0, 1.0) * (1.0 if focus == "trauma" else 0.5), null)
		if s.has_method("_betrayal_support"):
			s._betrayal_support(clampf(0.35 + 0.65 * e, 0.0, 1.0) * (1.0 if focus == "betrayal" else 0.5), null)
		if s.get("psy") != null:
			s.psy.voice.resolve("", 0.3 * e)
			s.psy.voice.hopelessness = float(s.psy.voice.hopelessness) * (1.0 - HOPELESS_CUT * e)
			if not s.psy.psychosis.is_empty():
				s.psy.psychosis.on_help(now)
			if s.psy.eating.active():
				s.psy.eating.on_support(clampf(e, 0.0, 1.0))
		if focus == "addiction":
			_cut_cravings(s, CRAVING_CUT * e)
		# Naučené mlčení: terapie je bezpečný prostor – tlumí obecné „stejně to nikoho nezajímá“ a témata
		# (ne mlčení vůči konkrétním lidem; to se řeší s nimi). Při roztržce ne.
		if not bool(ev.get("rupture", false)) and world != null and world.has_method("silence_active") and world.silence_active():
			LearnedSilenceHooks.on_therapy(world, s, e)
	# Podlahy: terapie zranitelnost nevymaže – citlivost ani zátěž ji nikdy nesrazí pod podlahu (byla-li už pod ní,
	# zůstane, kde byla). Platí pro součet všech kroků výše včetně copingu a kontaktu.
	s.mental.sensitivity = maxf(float(s.mental.sensitivity), minf(sens_before, floor_s))
	dep.burden = maxf(float(dep.burden), minf(burden_before, BURDEN_FLOOR))
	# Prožitek sezení.
	if bool(ev.get("first", false)):
		s.remember(s.gendered("Byl(a) jsem poprvé na terapii (%s)." % String(ev.get("therapist", ""))))
	if bool(ev.get("hard", false)):
		_bad(s, "terapie_tezka", "Terapie dneska otevřela staré věci", "smutny", -6.0 * maxf(k, 0.3), 360.0)
		_stress(s, 5.0 * k)
	elif bool(ev.get("rupture", false)):
		_bad(s, "terapie_neporozumeni", "Na terapii jsem se cítil(a) nepochopen(a)", "nesvuj", -4.0 * maxf(k, 0.3), 480.0)
	else:
		s.add_joy_moodlet("terapie_lehceji", "Po terapii je mi trochu lehčeji", "spokojeny", 2.0 + 4.0 * e, 360.0)
	if bool(ev.get("repaired", false)):
		s.add_joy_moodlet("terapie_oprava", "Řekl(a) jsem na terapii, co mi minule vadilo. Pomohlo to", "spokojeny",
			3.0 + 2.0 * k, 720.0)
		s.mental.mastery = clampf(float(s.mental.mastery) + 0.01 * k, 0.0, 1.0)
	if bool(ev.get("completed", false)):
		# Konec kurzu není „vyléčeno“ (audit Gemini 6. 12. #6): hrazený kurz může skončit i bez dohody, že je hotovo.
		# Menší „jizva“ (relaps) jen úměrně skutečnému pokroku.
		var done := clampf(float(ev.get("progress", 0.0)) / Therapy.COMPLETE_PROGRESS, 0.0, 1.0)
		if done >= 1.0:
			s.add_joy_moodlet("terapie_dokoncena", "Dokončil(a) jsem terapii", "stastny", 6.0 + 4.0 * k, 2880.0)
			s.remember(s.gendered("Dokončil(a) jsem terapii. Kdyby bylo zle, vím, kam jít."))
		else:
			s.add_joy_moodlet("terapie_dokoncena", "Hrazený kurz terapie skončil. Něco mi dal", "spokojeny", 3.0 + 2.0 * k, 2880.0)
			s.remember(s.gendered("Skončil mi hrazený kurz terapie. Kdyby bylo potřeba, můžu se objednat znovu."))
		dep.scar = float(dep.scar) * lerpf(1.0, SCAR_KEEP, k * done)
		if s.has_method("inner_positive") and k > 0.0:
			s.inner_positive("hope", null)
	elif e > 0.3 and not bool(ev.get("rupture", false)) and s.has_method("inner_positive"):
		s.inner_positive("hope", null)
	s._detail_dirty = true


# ------------------------------------------------------------------ říct to doma

static func _tell(world, s, t, now: float) -> void:
	var n := String(s.sim_name)
	var listeners: Array = []
	for x in BillsHooks._adults_home(world, n):
		if not x._is_sleeping():
			listeners.append(x)
	if listeners.is_empty():
		_bad(s, "terapie_nikdo", "Chtěl(a) jsem to doma říct, ale nikdo tu není", "nesvuj", -1.0, 240.0)
		return
	if not t.tell(n):
		return
	var supported := 0
	for x in listeners:
		var rel := float(x.relationships.get(n, 0.0))
		# Kdo tě potkal na poliklinice, ví, jaké to je – nezlehčuje (Clinic, 13. 12. 2026).
		var met_there := ClinicHooks.met(world, n, String(x.sim_name))
		var stigma_p := 0.0 if met_there else clampf(0.12 + float(Traits.sum_param(x.trait_profile, "stigma")) - rel / 120.0
			+ float(x.mental.stress) / 250.0, 0.03, 0.85)
		var suf := BillsHooks._past_suffix(s)
		if not met_there and x.rng.randf() < stigma_p:
			x.say("Na cvokaře? Prosím tě. To se srovná samo.")
			x.remember("%s mi řekl%s, že chodí na terapii." % [s.first_name(), suf])
			# „(a)“ patří posluchači (on/ona to shodil/a) – tvar podle jeho gramatického rodu, ne mluvčího.
			s.mood.add_moodlet("terapie_shozeno_" + String(x.name), x.gendered("%s to shodil(a): „na cvokaře?“" % x.first_name()),
				"smutny", -5.0, 1440.0)
			_stress(s, 3.0)
			var cur := float(s.relationships.get(String(x.sim_name), 0.0))
			var nv := clampf(cur - 3.0, -100.0, 100.0)
			s.relationships[String(x.sim_name)] = nv
			s.note_relationship_change(x, cur, nv)
		else:
			supported += 1
			x.say("To je dobře, že na sebe myslíš.")
			x.remember("%s mi řekl%s, že chodí na terapii. %s" % [s.first_name(), suf, x.gendered("Jsem rád(a), že to řeší.")])
			s.mental.receive_support(rel, 0.6 * maxf(_k(s), 0.3), now)
			var cur2 := float(x.relationships.get(n, 0.0))
			var nv2 := clampf(cur2 + 2.0, -100.0, 100.0)
			x.relationships[n] = nv2
			x.note_relationship_change(s, cur2, nv2)
		x._detail_dirty = true
	if supported > 0:
		s.add_joy_moodlet("terapie_podpora", "Doma to vzali dobře", "spokojeny", 5.0, 1440.0)
	s.remember(s.gendered("Řekl(a) jsem doma, že chodím na terapii."))


# ------------------------------------------------------------------ periodický krok (absence, čekání)

static func tick(world) -> void:
	MedicationHooks.tick(world)
	ClinicHooks.tick(world)
	var t = therapy_of(world)
	if t == null or t.people.is_empty():
		return
	var now := _now(world)
	var last := float(t.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	t.set_meta("tick_t", now)
	var lot = world.get("lot")
	for s in BillsHooks._live(world):
		var n := String(s.sim_name)
		if not t.people.has(n):
			continue
		var r: Dictionary = t.rec(n)
		# Pojistka: „na sezení“ bez probíhající akce sezení (přerušené načtení, abort) = sezení nedoběhlo.
		if bool(r["in_session"]) and String(s.current_action.get("id", "")) != "therapy_session":
			t.resolve_session(n, {"frac": 0.0, "focus": "general", "now": now}, [])
			_bad(s, "terapie_nedobehlo", "Sezení se nějak nepovedlo dokončit", "nesvuj", -1.0, 240.0)
			continue
		var ev: Dictionary = t.check_missed(n, now, lot)
		if not ev.is_empty():
			_apply_missed(world, s, ev)
		if String(r["stage"]) == "waiting" and not bool(r["wait_note"]) \
				and now - float(r["booked_t"]) >= float(WAIT_NOTE_DAYS) * Therapy.DAY and _k(s) > 0.0:
			r["wait_note"] = true
			_bad(s, "terapie_cekani", "Pořád čekám na terapii", "nesvuj", -2.0, 1440.0)


static func _apply_missed(world, s, ev: Dictionary) -> void:
	if int(ev.get("fee", 0)) > 0:
		BillsHooks._broadcast_lot(world)
	if not _mh(s):
		return
	if bool(ev.get("removed", false)):
		_bad(s, "terapie_vyrazeni", "Vyřadili mě z péče. Po dvou vynechaných termínech", "smutny", -6.0, 2880.0)
		s.remember(s.gendered("Vynechal(a) jsem terapii a vyřadili mě z péče."))
		_stress(s, 4.0)
	elif int(ev.get("fee", 0)) > 0:
		_bad(s, "terapie_storno", "Vynechal(a) jsem terapii a ještě zaplatil(a) storno", "nesvuj", -5.0, 1440.0)
		_stress(s, 2.0)
	else:
		_bad(s, "terapie_vynechano", "Vynechal(a) jsem terapii", "nesvuj", -3.0, 1440.0)


# ------------------------------------------------------------------ AI a HUD

static func ai_choice(world, s) -> String:
	var t = therapy_of(world)
	if t == null or s == null or s.get("away") == true or not _adult(s) or not _mh(s):
		return ""
	# Akutní krize: krizové centrum (nonstop, bez objednání) má přednost.
	var cid := ClinicHooks.ai_choice(world, s)
	if cid != "":
		return cid
	# Léky mají přednost (denní dávka, návštěva v termínu); jinak terapie.
	var mid := MedicationHooks.ai_choice(world, s)
	if mid != "":
		return mid
	var n := String(s.sim_name)
	var now := _now(world)
	var r: Dictionary = t.rec(n)
	# Rychlá cesta: bez kurzu a bez potřeby nic nepočítá (většina postav, většinu času).
	var need := need_of(s)
	if r.is_empty() and need < 0.45:
		return ""
	var inp := {"need": need, "barrier": float(s.mental.dep.barrier(0.6)), "funds": _funds(world),
		"stigma_fear": stigma_fear(s), "honesty": float(s.infidelity_profile("").get("honesty", 0.5)), "rng": s.rng}
	var id: String = t.ai_choice(n, inp, now)
	if id != "" and command_block(world, s, id) != "":
		return ""
	return id


static func private_lines(world, s) -> PackedStringArray:
	var t = therapy_of(world)
	var out := PackedStringArray()
	if t == null or s == null or not _mh(s):
		return out
	for line in t.private_lines(String(s.sim_name), _now(world)):
		out.append(s.gendered(line))
	out.append_array(MedicationHooks.private_lines(world, s))
	out.append_array(ClinicHooks.private_lines(world, s))
	return out
