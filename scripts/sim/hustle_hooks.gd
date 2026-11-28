extends RefCounted
## HustleHooks – adaptér mezi Hustle (čistá data v HouseholdDynamics) a světem (K2, 27. 11. 2026).
## Jen autorita (offline / server). Peníze jdou do / z rozpočtu parcely (LotGrid.funds) jako u účtů a hazardu.
##
## Dopady:
##   * kšeft (konec akce): výdělek do rozpočtu; u kriminálu podle povahy vina a stres (poctiví), nebo
##     adrenalin (nepoctiví, impulzivní); chycení = pokuta (co nestačí v rozpočtu, přijde jako účet
##     „pokuta“ – nezaplacená časem končí exekutorem), ostuda, záznam v rejstříku, dopis domů → blízcí
##     se dozví; fuška při podpoře = kontrola z úřadu, podpora končí; porušený slib = stud,
##   * denně večer: pozornost policie polevuje, kdo je „známý“, cítí se sledovaný; tajný příjem → šance,
##     že si doma někdo všimne (jen dospělý doma a vzhůru),
##   * přiznání a slib skončit (cesta ven; mastery, naděje).
## Zásady obsahu: žádné postupy ani „tipy“, jak krást; výdělek je malý a nejistý, ne odměna hry; bez násilí.

const Hustle := preload("res://scripts/sim/hustle.gd")
const Bills := preload("res://scripts/sim/household_bills.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Career := preload("res://scripts/sim/career.gd")
const Traits := preload("res://scripts/sim/traits.gd")

const EVENING_HOUR := 18
## Splatnost pokuty (dní), když nestačí rozpočet.
const FINE_DUE_DAYS := 14
## Dopis z policie / provalený tajný příjem: rána vztahu a křivda (partner víc). Poctivý posluchač to nese hůř.
const LEARN_REL := 5.0
const LEARN_REL_PARTNER := 12.0
const LEARN_HURT := 3.0
const LEARN_HURT_PARTNER := 8.0
const CONFESS_REL := 2.0
const CONFESS_REL_PARTNER := 4.0
const CONFESS_HURT := 1.0
const CONFESS_HURT_PARTNER := 2.0
const CAUGHT_REL := 4.0
const CAUGHT_REL_PARTNER := 9.0
const CAUGHT_HURT := 2.0
const CAUGHT_HURT_PARTNER := 5.0


static func hustle_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("hustle") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _adult(s) -> bool:
	return int(s.romance_profile().get("age", 18)) >= 18


static func _weekly(world) -> int:
	var b = BillsHooks.bills_of(world)
	return int(b.weekly_cost()) if b != null else Bills.RENT_WEEKLY


static func _ctx(world, s) -> Dictionary:
	var b = BillsHooks.bills_of(world)
	var day: int = Hustle.day_of(_now(world))
	return {"age": int(s.romance_profile().get("age", 18)),
		"on_benefits": b != null and b.benefit_active(String(s.sim_name), day),
		"away": s.get("away") == true}


static func _honesty(s) -> float:
	return float(s.infidelity_profile("").get("honesty", 0.5))


static func _impulsive(s) -> float:
	return clampf(float(s.infidelity_profile("").get("impulsive", 0.0)), 0.0, 1.0)


static func _bad(s, id: String, label: String, emo: String, strength: float, minutes: float) -> void:
	s.mood.add_moodlet(id, s.gendered(label), emo, strength, minutes)
	s._detail_dirty = true


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


static func command_block(world, s, action_id: String) -> String:
	var h = hustle_of(world)
	if h == null or world.get("lot") == null or s == null:
		return "unknown"
	return h.command_block(String(s.sim_name), action_id, _now(world), _ctx(world, s))


## Začátek kšeftu (SimAgent._begin_acting u akce s „away“ + „hustle“). Vrací {"ok", "reason", "line"}.
static func begin(world, s, action_id: String) -> Dictionary:
	var h = hustle_of(world)
	if h == null or world.get("lot") == null or s == null:
		return {"ok": false, "reason": "unknown"}
	var r: Dictionary = h.begin_gig(String(s.sim_name), action_id, _now(world), _ctx(world, s))
	if not bool(r.get("ok", false)):
		if s.by_player:
			s.say(s.gendered(Hustle.block_text(String(r.get("reason", "")))))
		return r
	var lines := {"cash_job": ["Jdu na jednu fušku. Do večera jsem zpátky.", "Kámoš potřebuje pomoct se stěhováním. Za hotový."],
		"fence": ["Musím si něco vyřídit ve městě.", "Jdu za jedním známým. Neptej se."],
		"shoplift": ["Skočím do krámu.", "Jen pro pár věcí."]}
	var opts: Array = lines.get(String(r["gig"]), ["Jdu ven."])
	r["line"] = String(opts[s.rng.randi() % opts.size()])
	return r


# ------------------------------------------------------------------ konec akce

static func finished(world, s, act: Dictionary, frac: float, interrupted: bool) -> void:
	var h = hustle_of(world)
	var lot = world.get("lot")
	if h == null or lot == null or s == null:
		return
	var id := String(act.get("id", ""))
	var n := String(s.sim_name)
	var now := _now(world)
	if Hustle.GIG_ACTIONS.has(id):
		var ev: Dictionary = h.resolve(n, id, frac, now, _ctx(world, s), [s.rng.randf(), s.rng.randf(), s.rng.randf()])
		if not ev.is_empty():
			_apply_gig(world, s, ev, now)
		return
	if interrupted or not Hustle.EXIT_ACTIONS.has(id):
		return
	var block: String = h.command_block(n, id, now, _ctx(world, s))
	if block != "":
		if s.by_player:
			s.say(s.gendered(Hustle.block_text(block)))
		return
	match id:
		"confess_hustle":
			var partners := BillsHooks._partners_of(world, n)
			var anyone := false
			for x in _awake_home(world, n):
				if partners.is_empty() or partners.has(String(x.sim_name)):
					anyone = true
			if not anyone:
				s.say(s.gendered("Není tu nikdo, komu bych to řekl(a)."))
				s._detail_dirty = true
				return
			var amount: int = h.confess(n)
			if amount > 0:
				_on_learn(world, s, amount, "confess", now)
				s.mental.mastery = clampf(float(s.mental.mastery) + 0.01, 0.0, 1.0)
		"go_straight":
			if h.pledge(n, now):
				s.mental.mastery = clampf(float(s.mental.mastery) + 0.02, 0.0, 1.0)
				s.add_joy_moodlet("kseft_konec", "Rozhodl(a) jsem se s tím skončit", "soustredeny", 5.0, 2880.0)
				s.remember(s.gendered("Slíbil(a) jsem si, že s kšefty končím."))
				if s.has_method("inner_positive"):
					s.inner_positive("hope", null)
				s.say(s.gendered("Dost. Už žádný kšefty. Nechci skončit v base."))
	s._detail_dirty = true


static func _pay_fine(world, s, amount: int, now: float) -> int:
	var lot = world.get("lot")
	var n := String(s.sim_name)
	var paid := -int(lot.adjust_funds(-amount, now, "fine", n.substr(0, 40)))
	var rest := amount - paid
	if rest > 0:
		var b = BillsHooks.bills_of(world)
		if b != null:
			var day: int = Hustle.day_of(now)
			b.add_bill("fine", rest, day, day + FINE_DUE_DAYS)
	return rest


static func _apply_gig(world, s, ev: Dictionary, now: float) -> void:
	var lot = world.get("lot")
	var n := String(s.sim_name)
	var gig := String(ev["gig"])
	var hon := _honesty(s)
	var imp := _impulsive(s)
	if bool(ev.get("aborted", false)):
		s.say(s.gendered("Nakonec z toho nic nebylo."))
		s._detail_dirty = true
		return
	if bool(ev.get("relapse", false)):
		_bad(s, "kseft_relaps", "Slíbil(a) jsem si, že s tím končím. A zase", "smutny", -8.0, 2880.0)
		s.remember(s.gendered("Porušil(a) jsem slib a zase jsem se do kšeftů pustil(a)."))
		if s.has_method("inner_trigger"):
			s.inner_trigger("failure", null, 0.5)
	var pay := int(ev.get("pay", 0))
	if pay > 0:
		lot.adjust_funds(pay, now, "hustle", n.substr(0, 40))
	if bool(ev.get("caught", false)):
		var rest := _pay_fine(world, s, int(ev["fine"]), now)
		_bad(s, "kseft_chycen", "Chytili mě. Ta ostuda", "smutny", -14.0, 4320.0)
		_stress(s, 12.0)
		if s.get("emotions") != null:
			s.emotions.impulse("life_bad")
		s.remember(s.gendered("Chytili mě při %s. Pokuta %s." % [String(Hustle.GIGS[gig]["name"]), Hustle.kr(int(ev["fine"])).trim_prefix("+")]))
		if bool(ev.get("record_added", false)):
			s.remember(s.gendered("Mám záznam v rejstříku." if bool(ev.get("first_record", false)) else "Další záznam v rejstříku."))
			_bad(s, "kseft_rejstrik", "Záznam v rejstříku. To už se nesmaže", "smutny", -6.0, 10080.0)
			if s.has_method("inner_trigger"):
				s.inner_trigger("failure", null, 0.6)
		if rest > 0:
			_bad(s, "kseft_pokuta_dluh", "Na pokutu nemáme. Další účet", "nesvuj", -5.0, 2880.0)
		s.say("Do prdele. Do prdele!")
		# Dopis z policie přijde domů: dospělí doma se to dozví (i o tajném příjmu, který tím padá). Když doma
		# nikdo není, tajemství zůstává – provalit se může později večer jako jindy.
		if not BillsHooks._adults_home(world, n).is_empty():
			if world.has_method("score_letter"):
				world.score_letter(BillsHooks._adults_home(world, n) + [s])
			var amount: int = hustle_of(world).reveal(n)
			_on_learn(world, s, amount, "caught", now)
	elif bool(ev.get("crime", false)):
		if hon >= 0.5:
			var g := (hon - 0.5) * 2.0
			_bad(s, "kseft_vina", "Za tohle se stydím", "smutny", -(3.0 + 6.0 * g), 1440.0)
			_stress(s, 2.0 + 6.0 * g)
		else:
			s.add_joy_moodlet("kseft_adrenalin", "Prošlo to. Adrenalin", "energicky", 3.0 + 5.0 * imp, 240.0)
		if float(ev.get("heat", 0.0)) >= 0.6:
			_bad(s, "kseft_nervy", "Mám pocit, že mě někdo sleduje", "uzkostny", -4.0, 720.0)
	else:
		s.add_joy_moodlet("fuska_hotovo", "Fuška za hotový. Aspoň něco", "spokojeny", 3.0, 720.0)
	if bool(ev.get("fraud", false)):
		var b = BillsHooks.bills_of(world)
		if b != null:
			b.revoke_benefits(n, Hustle.day_of(now))
		var rest2 := _pay_fine(world, s, int(ev["fine"]), now)
		_bad(s, "urad_kontrola", "Úřad mi přišel na práci načerno. Podpora je pryč", "smutny", -12.0, 4320.0)
		_stress(s, 10.0)
		s.remember(s.gendered("Na úřadu práce zjistili, že dělám načerno. Vzali mi podporu a dostal(a) jsem pokutu."))
		if rest2 > 0:
			_bad(s, "kseft_pokuta_dluh", "Na pokutu nemáme. Další účet", "nesvuj", -5.0, 2880.0)
		s.say("To snad není pravda. Kvůli pár stovkám.")
	elif pay > 0 and not bool(ev.get("caught", false)):
		s.say(s.gendered("Tak. Něco jsem přinesl(a).") if gig != "shoplift" else "Nikdo nic neviděl.")
	s._detail_dirty = true
	BillsHooks._broadcast_lot(world)


# ------------------------------------------------------------------ denní krok

static func tick(world) -> void:
	var h = hustle_of(world)
	if h == null or world.get("lot") == null:
		return
	var now := _now(world)
	var day: int = Hustle.day_of(now)
	if int(h.get_meta("day", -1000000)) == day or int(world.clock.get_hour()) < EVENING_HOUR:
		return
	h.set_meta("day", day)
	h.day_tick(day)
	var weekly := _weekly(world)
	for s in BillsHooks._live(world):
		if not _adult(s):
			continue
		var n := String(s.sim_name)
		if h.rec(n).is_empty():
			continue
		if h.heat_of(n) >= 0.6 and s.get("away") != true:
			_bad(s, "kseft_sledovani", "Každý auto před domem mi připadá jako policajti", "uzkostny", -3.0, 1440.0)
			_stress(s, 3.0)
		var p: float = h.reveal_chance(n, weekly)
		if p > 0.0 and s.get("away") != true and not _awake_home(world, n).is_empty() and s.rng.randf() < p:
			var amount: int = h.reveal(n)
			if amount > 0:
				_on_learn(world, s, amount, "revealed", now)


## Dospělí doma (ne venku) a vzhůru – jen ti můžou něco zjistit nebo vyslechnout přiznání.
static func _awake_home(world, except_name: String) -> Array:
	var out: Array = []
	for x in BillsHooks._adults_home(world, except_name):
		if not x._is_sleeping():
			out.append(x)
	return out


## Blízcí se dozví. how: "revealed" (přišli na tajné peníze), "confess" (přiznání), "caught" (dopis z policie).
static func _on_learn(world, s, amount: int, how: String, now: float) -> void:
	var n := String(s.sim_name)
	var partners := BillsHooks._partners_of(world, n)
	var listeners: Array = []
	for x in (_awake_home(world, n) if how != "caught" else BillsHooks._adults_home(world, n)):
		if how != "confess" or partners.is_empty() or partners.has(String(x.sim_name)):
			listeners.append(x)
	var suf := BillsHooks._past_suffix(s)
	var sum := Hustle.kr(amount).trim_prefix("+")
	for x in listeners:
		var partner := partners.has(String(x.sim_name))
		var rel := 0.0
		var hurt := 0.0
		match how:
			"confess":
				rel = CONFESS_REL_PARTNER if partner else CONFESS_REL
				hurt = CONFESS_HURT_PARTNER if partner else CONFESS_HURT
			"caught":
				rel = CAUGHT_REL_PARTNER if partner else CAUGHT_REL
				hurt = CAUGHT_HURT_PARTNER if partner else CAUGHT_HURT
			_:
				rel = LEARN_REL_PARTNER if partner else LEARN_REL
				hurt = LEARN_HURT_PARTNER if partner else LEARN_HURT
		# Poctivý posluchač to nese hůř, nepoctivý pokrčí rameny.
		var k := lerpf(0.5, 1.5, _honesty(x))
		var cur := float(x.relationships.get(n, 0.0))
		var nv := clampf(cur - rel * k, -100.0, 100.0)
		x.relationships[n] = nv
		x.ledger.on_hurt_by(n, hurt * k, now)
		x.note_relationship_change(s, cur, nv)
		match how:
			"confess":
				x.mood.add_moodlet("kseft_priznani_" + String(s.name), "%s se mi přiznal%s, odkud byly ty peníze" % [s.first_name(), suf],
					"smutny", -5.0, 1440.0)
				x.remember("%s se mi přiznal%s, že peníze (%s) nebyly poctivé." % [s.first_name(), suf, sum])
			"caught":
				x.mood.add_moodlet("kseft_policie_" + String(s.name), "Přišel dopis z policie kvůli: %s" % s.first_name(),
					"nastvany", -9.0, 2880.0)
				x.remember("Kvůli %s přišel domů dopis z policie." % s.first_name())
				x.say("Policie? Cos to proboha udělal%s?" % suf)
			_:
				x.mood.add_moodlet("kseft_tajil_" + String(s.name), "%s nosí domů peníze, které nejsou čistý" % s.first_name(),
					"nastvany", -10.0, 2880.0)
				x.remember("%s nosil%s domů peníze z kšeftů (%s) a tajil%s to." % [s.first_name(), suf, sum, suf])
				x.say("Odkud máš ty prachy? A nelži mi.")
		if partner and how != "confess":
			var d = world.get("dynamics")
			if d != null and d.get("cold_war") != null:
				d.cold_war.note(String(x.sim_name), n, "argue", now)
		# Svědek odhalení / dopisu z policie může dál drbat. Přiznání je svěřené – drb nezakládá.
		if how != "confess" and world.has_method("gossip_observe"):
			world.gossip_observe(x, s, "police" if how == "caught" else "dirty_money")
		x._detail_dirty = true
	if listeners.is_empty():
		return
	match how:
		"confess":
			s.add_joy_moodlet("kseft_priznano", "Už to nemusím tajit", "spokojeny", 4.0, 1440.0)
			_bad(s, "kseft_stud", "Stydím se, čím jsem vydělával(a)", "smutny", -4.0, 1440.0)
			s.say(s.gendered("Musím vám něco říct. Ty peníze… nebyly poctivý."))
		"revealed":
			_bad(s, "kseft_odhaleno", "Doma přišli na to, odkud mám peníze", "smutny", -10.0, 2880.0)
			s.remember(s.gendered("Doma se provalilo, odkud nosím peníze."))
			_stress(s, 6.0)


# ------------------------------------------------------------------ drb doma

## Šance, že drb o kšeftech / policii, který se donese dospělému doma, tajný příjem rovnou provalí (× víra).
const TIP_CHANCE := 0.5


## Drb o kšeftech slyšel někdo z domácnosti, zatímco tajný příjem trvá: „Odkud máš ty prachy?“
## Volá jen autorita (main._apply_gossip_event); RNG posluchače → deterministické. true = provalilo se.
static func rumor_tip(world, listener, s, belief: float) -> bool:
	var h = hustle_of(world)
	if h == null or listener == null or s == null or listener == s or not _adult(s) or not _adult(listener) \
			or s.get("away") == true or not is_finite(belief) or belief <= 0.0:
		return false
	var n := String(s.sim_name)
	if h.hidden_of(n) < Hustle.MIN_SECRET or not _awake_home(world, n).has(listener):
		return false
	if listener.rng.randf() >= TIP_CHANCE * clampf(belief, 0.0, 1.0):
		return false
	var amount: int = h.reveal(n)
	if amount <= 0:
		return false
	listener.remember("Slyšel(a) jsem drb, že %s dělá kšefty. Teď už vím, odkud ty peníze byly." % s.first_name())
	_on_learn(world, s, amount, "revealed", _now(world))
	return true


# ------------------------------------------------------------------ AI

static func ai_choice(world, s) -> String:
	var h = hustle_of(world)
	var lot = world.get("lot")
	if h == null or lot == null or s == null or s.get("away") == true or not _adult(s):
		return ""
	var n := String(s.sim_name)
	var now := _now(world)
	var hr := int(world.clock.get_hour())
	if hr < int(Hustle.AI_WINDOW[0]) or hr >= int(Hustle.AI_WINDOW[1]) or not h.ai_pending(n, now):
		return ""
	var b = BillsHooks.bills_of(world)
	var day: int = Hustle.day_of(now)
	var strain := 0.0
	var short := false
	if b != null:
		strain = maxf(float(b.household_strain(day)), float(b.personal_strain(n, day)))
		short = int(b.overdue_total(day)) > 0 or int(lot.funds) < int(b.open_total())
	var d = world.get("dynamics")
	var c = d.get("career") if d != null else null
	var employed: bool = c != null and c.has_job(n)
	var shift_today := false
	if employed:
		var tr := String(c.record(n).get("track", ""))
		shift_today = Career.is_workday(tr, day) and not c.worked_today(n, day) and not c.sick_today(n, day)
	var inp := {"honesty": _honesty(s), "impulsive": _impulsive(s), "strain": strain, "short": short,
		"unemployed": not employed, "employed_today": shift_today, "roll": s.rng.randf(), "roll2": s.rng.randf()}
	return h.ai_choice(n, inp, now, _ctx(world, s))


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var h = hustle_of(world)
	if h == null or s == null or not _adult(s):
		return PackedStringArray()
	var out := PackedStringArray()
	for line in h.private_lines(String(s.sim_name), _now(world)):
		out.append(s.gendered(line))
	return out
