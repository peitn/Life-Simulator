extends RefCounted
## CareerComebackHooks – adaptér mezi CareerComeback (čistá data v HouseholdDynamics.career_comeback) a světem
## ((g) comeback v kariéře, 15. 12. 2026 večer). Jen autorita (offline / server); volá ho CareerHooks.
##
##   * evidence nezaměstnanosti a zádrhelů (vyhazov, výpověď, konec ve zkušební době, provalená lež, dlouho bez práce);
##   * hledání práce s dírou v životopise, pověstí z drbů, doporučením a volitelnou lží v pohovoru;
##   * „Požádat o doporučení“ (ask_reference): server vybere ručitele; AI rozhodne hned, postava jiného hráče dostane
##     soukromou žádost a rozhodne sama „Přimluvit se“ (vouch_job);
##   * zkušební doba: výtky, prozrazení lži, ručitel nese riziko i zisk; dokončená po zádrhelu = comeback (úleva,
##     pravdivý drb „vyhrabal(a) se z toho“, vrácení dřívějšího zařazení při dobrém výkonu).
## Soukromí: nahlas zazní jen obecné repliky; podrobnosti jsou v soukromých řádcích HUD a vzpomínkách.

const Career := preload("res://scripts/sim/career.gd")
const CareerComeback := preload("res://scripts/sim/career_comeback.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Grammar := preload("res://scripts/core/grammar_cs.gd")

const GOSSIP_P := 0.6
const AI_ASK_P := 0.55
const AI_LIE_HONESTY := 0.35
const AI_LIE_PRESSURE := 0.4

const LINES := {
	"ask": ["Hele… nešlo by se u vás za mě přimluvit? Fakt potřebuju práci.", "Můžu tě o něco poprosit? Doporučení. Nezklamu tě."],
	"granted": ["Jo, řeknu o tobě šéfovi. Ale neudělej mi ostudu.", "Dobře, přimluvím se. Teď je to na tobě."],
	"refused": ["Promiň, tohle fakt nemůžu. U nás to teď skřípe.", "Nezlob se, ale za tohle ručit nebudu."],
	"lie_caught": ["Tak to je v prdeli. Přišli na to.", "Kurva. Provalilo se to."],
	"failed": ["Zkušebka… no jasně. Další dveře zavřený.", "Tak mě vykopli ještě ve zkušebce. Paráda."],
	"passed": ["Tak jsem to fakt dal(a). Zkušebka za mnou.", "Zkušební doba za mnou. Ještě tomu nevěřím."],
	"vouch": ["Jo, přimluvím se za tebe. Neudělej mi ostudu.", "Řeknu o tobě šéfovi. Ručím za tebe."],
}


static func comeback_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("career_comeback") if d != null else null


static func active(world) -> bool:
	return world != null and is_instance_valid(world) and world.has_method("comeback_active") and bool(world.comeback_active())


static func is_comeback(id: String) -> bool:
	return id in CareerComeback.ACTIONS


static func _career(world):
	var d = world.get("dynamics")
	return d.get("career") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _day(world) -> int:
	return Career.day_of(_now(world))


static func _age(s) -> int:
	return int(s.romance_profile().get("age", 18))


static func _rel(a, b) -> float:
	return float(a.relationships.get(String(b.sim_name), 0.0))


static func _rel_add(a, b, delta: float) -> void:
	var cur := _rel(a, b)
	var nv := clampf(cur + delta, -100.0, 100.0)
	a.relationships[String(b.sim_name)] = nv
	a.note_relationship_change(b, cur, nv)
	a._detail_dirty = true


static func _honesty(s) -> float:
	return clampf(float(s.infidelity_profile("").get("honesty", 0.5)), 0.0, 1.0)


static func _owner(world, s) -> int:
	var n = world.get("net")
	if n == null or not is_instance_valid(n) or not n.has_method("owner_peer_of"):
		return 0
	return int(n.owner_peer_of(String(s.name)))


## `x` je postava JINÉHO hráče než `s` (MP) → AI za ni nerozhoduje.
static func _player_owned(world, s, x) -> bool:
	var ox := _owner(world, x)
	return ox != 0 and ox != _owner(world, s)


static func line(kind: String, s, rng: RandomNumberGenerator) -> String:
	var arr: Array = LINES.get(kind, [""])
	return String(s.gendered(String(arr[rng.randi() % arr.size()])))


static func _bad(s, id: String, label: String, emo: String, strength: float, minutes: float) -> void:
	s.mood.add_moodlet(id, s.gendered(label), emo, strength, minutes)


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


static func _record_penalty(world, n: String) -> float:
	var d = world.get("dynamics")
	var hu = d.get("hustle") if d != null else null
	return float(hu.record_penalty(n)) if hu != null else 0.0


static func _rep_positive(world, s) -> float:
	var g = world.get("gossip")
	if g == null or not g.has_method("reputation"):
		return 0.0
	var key := String(s.get_script().memory_key(s)) if s.get_script() != null and s.get_script().has_method("memory_key") else ""
	if key == "":
		return 0.0
	return float(g.reputation(key).get("positive", 0.0))


# ------------------------------------------------------------------ evidence (každý tick CareerHooks)

static func tick(world, new_day: bool) -> void:
	var cb = comeback_of(world)
	var c = _career(world)
	if cb == null or c == null:
		return
	var day := _day(world)
	for s in BillsHooks._live(world):
		var n := String(s.sim_name)
		if not c.jobs.has(n) or _age(s) < 18:
			continue
		cb.ensure(n)
		if not cb.recs.has(n):
			continue
		if c.has_job(n):
			cb.note_employed(n, int(c.record(n)["level"]))
		elif int(cb.recs[n]["since"]) == CareerComeback.DAY_MIN:
			cb.note_unemployed(n, day, "")
	if not new_day:
		return
	var emp := func(nm: String) -> bool: return c.has_job(nm)
	for ev in cb.day_tick(day, emp):
		var s = BillsHooks._sim_by_name(world, String(ev["name"]))
		if s == null:
			continue
		var v = BillsHooks._sim_by_name(world, String(ev["voucher"]))
		var vn := String(v.first_name()) if v != null else String(ev["voucher"]).split(" ")[0]
		match String(ev["kind"]):
			"req_expired":
				var vs := _sfx(v) if v != null else "(a)"
				_bad(s, "doporuceni_ticho", "%s se mi s doporučením neozval%s" % [vn, vs], "smutny", -3.0, 720.0)
				s.remember(s.gendered("Prosil(a) jsem %s o doporučení. Neozval%s se." % [vn, vs]))
			"ref_expired":
				s.remember(s.gendered("Doporučení od %s propadlo. Nestihl(a) jsem to." % vn))
			"long_gap":
				_bad(s, "bez_prace_dlouho", "Už dva týdny bez práce", "smutny", -6.0, 1440.0)
				_stress(s, 4.0)
				s.remember(s.gendered("Jsem bez práce už dva týdny. Začíná to bejt vidět i v životopise."))
		s._detail_dirty = true


# ------------------------------------------------------------------ blokace

## Kandidáti na ručitele pro `s` (živí dospělí se záznamem v Career).
static func _candidates(world, s) -> Array:
	var c = _career(world)
	var out: Array = []
	for x in BillsHooks._live(world):
		if x == s or x.get("away") == true:
			continue
		var xn := String(x.sim_name)
		out.append({"name": xn, "employed": c != null and c.has_job(xn), "adult": _age(x) >= 18,
			"rel_to": _rel(s, x), "rel_from": _rel(x, s)})
	return out


static func pick_voucher(world, s):
	var nm := CareerComeback.pick_voucher(String(s.sim_name), _candidates(world, s))
	return BillsHooks._sim_by_name(world, nm) if nm != "" else null


## Kód důvodu, proč akce teď nejde ("" = jde). Volá CareerHooks.command_block.
static func command_block(world, s, action_id: String) -> String:
	var cb = comeback_of(world)
	var c = _career(world)
	if cb == null or c == null or not is_comeback(action_id) or not active(world):
		return "unknown"
	if _age(s) < 18:
		return "minor"
	if s.get("away") == true:
		return "busy"
	var n := String(s.sim_name)
	if not c.jobs.has(n):
		return "no_record"
	cb.ensure(n)
	var day := _day(world)
	var now := _now(world)
	match action_id:
		"ask_reference":
			var v = pick_voucher(world, s)
			return cb.ask_block(n, day, c.has_job(n), String(v.sim_name) if v != null else "")
		"job_search_lie":
			var b: String = c.command_block(n, "job_search", now)
			if b != "":
				return b
			if not cb.has_something_to_hide(n, day, c.fresh_fired(n, now), _record_penalty(world, n)):
				return "nothing_to_hide"
			return ""
		"vouch_job":
			if not c.has_job(n):
				return "no_job"
			var cand: String = cb.pending_for(n, day)
			if cand == "":
				return "no_request"
			if c.has_job(cand):
				return "cand_employed"
			return ""
	return "unknown"


## Kódy z Career (rozvrh, hledání) přeloží Career, vlastní kódy CareerComeback.
const CAREER_CODES := ["search_cooldown", "not_workday", "already_worked", "sick_today", "too_early", "too_late", "no_race"]


static func block_text(code: String) -> String:
	return Career.block_text(code) if code in CAREER_CODES else CareerComeback.block_text(code)


## Koncovka příčestí podle rodu postavy x ("" / "a" / …) – když věta mluví o x, ale patří jiné postavě.
static func _sfx(x) -> String:
	return String(x.gendered("(a)"))


# ------------------------------------------------------------------ hledání práce

## Hledání práce (poctivé i se lží) s úpravami comebacku. Vrací výsledek Career.job_search + "lie", "voucher".
static func job_search(world, s, lie: bool) -> Dictionary:
	var cb = comeback_of(world)
	var c = _career(world)
	var n := String(s.sim_name)
	var now := _now(world)
	var day := _day(world)
	var dep: float = float(s.mental.dep.burden) if s.content_allowed("mental_health") else 0.0
	var CareerHooks = load("res://scripts/sim/career_hooks.gd")
	var pref := Career.track_from_story(CareerHooks._past_work(world, s))
	var pen := _record_penalty(world, n)
	var adj: Dictionary = cb.search_adjust(n, day, {"lie": lie, "fresh_fired": c.fresh_fired(n, now), "record_penalty": pen,
		"rep_positive": _rep_positive(world, s)})
	if String(adj["pref"]) != "":
		pref = String(adj["pref"])
	var r: Dictionary = c.job_search(n, s.rng.randf(), dep, pref, now, float(adj["record_penalty"]), float(adj["bonus"]),
		bool(adj["ignore_fresh"]))
	if not bool(r.get("ok", false)):
		return r
	var res: Dictionary = cb.on_search(n, day, bool(r.get("hired", false)), String(r.get("track", "")), int(r.get("level", 0)), adj, lie)
	r["lie"] = lie
	r["voucher"] = String(res.get("voucher", ""))
	r["ref_by"] = String(adj.get("ref_by", ""))
	if bool(r.get("hired", false)):
		if lie and _honesty(s) >= 0.5:
			_bad(s, "nastup_lez", "Nastoupil(a) jsem na lež", "nesvuj", -4.0, 2880.0)
		if lie:
			s.remember(s.gendered("V pohovoru jsem zamlčel(a), co se stalo. Vzali mě. Teď se to nesmí provalit."))
		var v = BillsHooks._sim_by_name(world, String(r["voucher"]))
		if v != null:
			v.remember(v.gendered("%s nastoupil%s k nám na moji přímluvu. Ručím za to." % [s.first_name(), String(s.gendered("(a)"))]))
			s.remember(s.gendered("Vzali mě na přímluvu od %s. Nesmím to podělat." % v.first_name()))
			v._detail_dirty = true
	return r


# ------------------------------------------------------------------ konec akce

static func finished(world, s, act: Dictionary, interrupted: bool) -> void:
	var cb = comeback_of(world)
	var c = _career(world)
	if cb == null or c == null or interrupted or not active(world):
		return
	var id := String(act.get("id", ""))
	var block := command_block(world, s, id)
	if block != "":
		# Stav se mezitím změnil (např. ručitel odešel do práce, kandidát už práci má).
		if s.by_player:
			s.say(s.gendered(block_text(block)))
		return
	var n := String(s.sim_name)
	var day := _day(world)
	match id:
		"job_search_lie":
			var r: Dictionary = job_search(world, s, true)
			if bool(r.get("ok", false)):
				var CareerHooks = load("res://scripts/sim/career_hooks.gd")
				CareerHooks._apply_search(s, r)
		"ask_reference":
			var v = pick_voucher(world, s)
			if v == null:
				return
			cb.note_ask(n, day)
			s.say(line("ask", s, s.rng))
			if _player_owned(world, s, v):
				cb.request(n, String(v.sim_name), day)
				v.remember(v.gendered("%s mě prosí o doporučení do práce. (Přimluvit se)" % s.first_name()))
				s.remember(s.gendered("Poprosil(a) jsem %s o doporučení. Čekám, co řekne." % v.first_name()))
				v._detail_dirty = true
				s._detail_dirty = true
				return
			var vr: Dictionary = c.record(String(v.sim_name))
			var p := CareerComeback.give_p({"rel_from": _rel(v, s), "boss": float(vr.get("boss", 0.0)),
				"knows_record": _record_penalty(world, n) > 0.0, "honesty": _honesty(v)})
			if v.rng.randf() < p:
				_grant(world, s, v, day)
				v.say(line("granted", v, v.rng))
			else:
				cb.refuse(n)
				v.say(line("refused", v, v.rng))
				_bad(s, "doporuceni_ne", "Ani %s se za mě nepřimluví" % v.first_name(), "smutny", -4.0, 720.0)
				_rel_add(s, v, -1.0)
				s.remember(s.gendered("Prosil(a) jsem %s o doporučení. Řekl%s, že to nejde." % [v.first_name(), _sfx(v)]))
				v.remember(v.gendered("%s mě prosil%s o doporučení. Řekl(a) jsem ne." % [s.first_name(), String(s.gendered("(a)"))]))
				v._detail_dirty = true
			s._detail_dirty = true
		"vouch_job":
			var cand = BillsHooks._sim_by_name(world, cb.pending_for(n, day))
			if cand == null:
				return
			s.say(line("vouch", s, s.rng))
			_grant(world, cand, s, day)


static func _grant(world, cand, v, day: int) -> void:
	var cb = comeback_of(world)
	var c = _career(world)
	var tr := String(c.record(String(v.sim_name)).get("track", ""))
	if not cb.grant(String(cand.sim_name), String(v.sim_name), tr, day):
		return
	cand.add_joy_moodlet("doporuceni_ano", cand.gendered("%s se za mě přimluví" % v.first_name()), "spokojeny", 6.0, 1440.0)
	_rel_add(cand, v, 2.0)
	cand.remember(cand.gendered("%s se za mě přimluví u sebe v práci (%s). Musím to zkusit hned." % [v.first_name(),
		String(Career.TRACKS[tr]["name"]) if Career.TRACKS.has(tr) else tr]))
	v.remember(v.gendered("Přimluvil(a) jsem se za %s u nás v práci." % cand.first_name()))
	cand._detail_dirty = true
	v._detail_dirty = true


# ------------------------------------------------------------------ směna a ztráta práce

## Po vyhodnocení směny (CareerHooks._apply_shift). ev = událost Career.resolve_shift (už aplikovaná).
static func on_shift(world, s, ev: Dictionary) -> void:
	var cb = comeback_of(world)
	var c = _career(world)
	if cb == null or c == null or not active(world):
		return
	var n := String(s.sim_name)
	var now := _now(world)
	var day := _day(world)
	if bool(ev.get("fired", false)):
		var r0: Dictionary = c.record(n)
		var lj: Dictionary = cb.lost_job(n, day, "fired", String(r0.get("last_track", "")), int(r0.get("level", 0)))
		_voucher_fail(world, s, String(lj.get("voucher", "")), false)
		return
	if not cb.in_probation(n):
		cb.on_shift(n, {"level": int(c.record(n).get("level", 0))})
		return
	var rec: Dictionary = c.record(n)
	var res: Dictionary = cb.on_shift(n, {"warning": bool(ev.get("warning", false)), "fired": false,
		"fraction": float(ev.get("fraction", 1.0)), "perf": float(rec.get("perf", 0.0)), "level": int(rec.get("level", 0)),
		"roll": s.rng.randf()})
	var v = BillsHooks._sim_by_name(world, String(res.get("voucher", "")))
	if bool(res.get("warn", false)) and v != null and String(res.get("kind", "")) == "":
		_boss_add(c, String(v.sim_name), -CareerComeback.VOUCH_BOSS_WARN)
	match String(res.get("kind", "")):
		"lie_caught", "failed":
			var lie := String(res["kind"]) == "lie_caught"
			var tr := String(rec.get("track", ""))
			var lvl := int(rec.get("level", 0))
			c.dismiss(n, now)
			var lj2: Dictionary = cb.lost_job(n, day, "lie_caught" if lie else "probation", tr, lvl)
			if lie:
				_bad(s, "lez_prozrazena", "Provalilo se, že jsem v pohovoru lhal(a)", "smutny", -20.0, 4320.0)
				_stress(s, 15.0)
				s.say(line("lie_caught", s, s.rng))
				s.remember(s.gendered("Vyhodili mě ve zkušební době – provalilo se, co jsem v pohovoru zamlčel(a)."))
			else:
				_bad(s, "zkusebka_konec", "Ve zkušební době mě vyhodili", "smutny", -16.0, 4320.0)
				_stress(s, 12.0)
				s.say(line("failed", s, s.rng))
				s.remember(s.gendered("Vyhodili mě ve zkušební době."))
			s.emotions.impulse("life_bad")
			if s.has_method("trauma_cue"):
				s.trauma_cue("work_threat", 0.8)
			_voucher_fail(world, s, String(lj2.get("voucher", "")), lie)
		"passed":
			_passed(world, s, res, v)
	s._detail_dirty = true


static func _boss_add(c, n: String, delta: float) -> void:
	if c.jobs.has(n) and c.has_job(n):
		c.jobs[n]["boss"] = clampf(float(c.jobs[n]["boss"]) + delta, -100.0, 100.0)


static func _voucher_fail(world, s, vname: String, lie: bool) -> void:
	var v = BillsHooks._sim_by_name(world, vname)
	if v == null:
		return
	var c = _career(world)
	var boss_hit := CareerComeback.VOUCH_BOSS_LIE if lie else CareerComeback.VOUCH_BOSS_FAIL
	# MP: lež kandidáta nesmí být nástroj, jak zničit kariéru postavy JINÉHO hráče, který o ní nevěděl
	# (audit Gemini 15. 12. #6) – u šéfa to odnese jen mírně, vztah a zklamání zůstávají.
	if lie and _player_owned(world, s, v):
		boss_hit = CareerComeback.VOUCH_BOSS_WARN
	_boss_add(c, vname, -boss_hit)
	_rel_add(v, s, -(CareerComeback.VOUCH_REL_LIE if lie else CareerComeback.VOUCH_REL_FAIL))
	if v.get("ledger") != null:
		v.ledger.on_hurt_by(String(s.sim_name), 5.0 if lie else 2.0, _now(world))
	_bad(v, "ostuda_doporuceni_" + String(s.name), "%s mi v práci udělal%s ostudu" % [s.first_name(), _sfx(s)], "nastvany",
		-8.0 if lie else -5.0, 1440.0)
	v.remember(v.gendered("Přimluvil(a) jsem se za %s a %s to podělal%s. %s" % [s.first_name(), s.first_name(),
		_sfx(s), ("Navíc mi lhal%s do očí." % _sfx(s)) if lie else "Šéf mi to dal sežrat."]))
	v._detail_dirty = true


static func _passed(world, s, res: Dictionary, v) -> void:
	var c = _career(world)
	var n := String(s.sim_name)
	if bool(res.get("comeback", false)):
		s.add_joy_moodlet("comeback", s.gendered("Zase stojím na nohou"), "stastny", 12.0, 2880.0)
		s.mental.stress = maxf(0.0, float(s.mental.stress) - 8.0)
		s.say(line("passed", s, s.rng))
		s.remember(s.gendered("Prošel(a) jsem zkušební dobou. Po tom všem zase stojím na nohou."))
		s.emotions.impulse("life_good")
		# Pravdivý kladný drb: lidé doma vidí, že se z toho vyhrabal(a).
		if world.has_method("gossip_observe"):
			for w in BillsHooks._live(world):
				if w == s or _age(w) < 18 or _rel(w, s) < 0.0:
					continue
				if s.rng.randf() < GOSSIP_P:
					world.gossip_observe(w, s, "comeback")
		if bool(res.get("restore", false)) and c.reinstate(n):
			var tr := String(c.record(n)["track"])
			var title := Career.job_title(tr, int(c.record(n)["level"]), Grammar.noun_col(s.grammar))
			s.add_joy_moodlet("navrat_pozice", s.gendered("Vrátili mi dřívější zařazení"), "stastny", 6.0, 2880.0)
			s.remember(s.gendered("Vrátili mi dřívější zařazení: %s." % title))
			comeback_of(world).note_employed(n, int(c.record(n)["level"]))
	else:
		s.add_joy_moodlet("zkusebka_za_mnou", s.gendered("Zkušební doba za mnou"), "spokojeny", 4.0, 1440.0)
		s.remember(s.gendered("Prošel(a) jsem zkušební dobou."))
	if v != null:
		_boss_add(c, String(v.sim_name), CareerComeback.VOUCH_BOSS_PASS)
		_rel_add(v, s, CareerComeback.VOUCH_REL_PASS)
		_rel_add(s, v, CareerComeback.VOUCH_REL_PASS + 1.0)
		v.add_joy_moodlet("doporuceni_vyslo_" + String(s.name), v.gendered("%s mě nezklamal%s" % [s.first_name(), _sfx(s)]), "spokojeny", 4.0, 1440.0)
		s.remember(s.gendered("%s se za mě přimluvil%s a já to nepodělal(a)." % [v.first_name(), _sfx(v)]))
		v._detail_dirty = true


## Ztráta práce mimo směnu (absence → vyhazov, výpověď). cause: "fired" | "quit" | "burnout_quit".
static func on_lost(world, s, cause: String) -> void:
	var cb = comeback_of(world)
	var c = _career(world)
	if cb == null or c == null or not active(world):
		return
	var n := String(s.sim_name)
	var r: Dictionary = c.record(n)
	var lj: Dictionary = cb.lost_job(n, _day(world), cause, String(r.get("last_track", "")), int(r.get("level", 0)))
	if cause == "fired":
		_voucher_fail(world, s, String(lj.get("voucher", "")), false)
	elif String(lj.get("voucher", "")) != "":
		# Odchod ve zkušební době: ručitel nic neodnese u šéfa, ale zklame ho to.
		var v = BillsHooks._sim_by_name(world, String(lj["voucher"]))
		if v != null:
			_rel_add(v, s, -2.0)
			v.remember(v.gendered("%s odešel%s ještě ve zkušební době. A já se za to místo přimlouval(a)." % [s.first_name(), _sfx(s)]))


# ------------------------------------------------------------------ AI

## Nezaměstnaná AI postava dnes hledá práci (Career.ai_choice vrátil "job_search"): zkusí doporučení, nebo – když je
## nepoctivá a pod finančním tlakem a má co skrývat – zalže v pohovoru. Jinak poctivé hledání.
static func ai_search_variant(world, s) -> String:
	var cb = comeback_of(world)
	if cb == null or not active(world):
		return "job_search"
	var roll: float = s.rng.randf()
	if command_block(world, s, "ask_reference") == "" and roll < AI_ASK_P:
		return "ask_reference"
	if _honesty(s) < AI_LIE_HONESTY and command_block(world, s, "job_search_lie") == "":
		var pr := 0.0
		var d = world.get("dynamics")
		var bills = d.get("bills") if d != null else null
		if bills != null and bool(world.get("bills_enabled")):
			pr = float(BillsHooks.pressure_of(world, bills, String(s.sim_name), _day(world)))
		if pr >= AI_LIE_PRESSURE or s.rng.randf() < 0.3:
			return "job_search_lie"
	return "job_search"


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var cb = comeback_of(world)
	var c = _career(world)
	if cb == null or c == null or s == null or not active(world):
		return PackedStringArray()
	var namef := func(nm: String) -> String:
		var x = BillsHooks._sim_by_name(world, nm)
		return String(x.first_name()) if x != null else nm.split(" ")[0]
	var out := PackedStringArray()
	for l in cb.private_lines(String(s.sim_name), _day(world), c.has_job(String(s.sim_name)), namef):
		out.append(String(s.gendered(l)))
	return out
