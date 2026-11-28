extends RefCounted
## GamblingHooks – adaptér mezi GamblingLedger (čistá data v HouseholdDynamics) a světem ((g), 26. 11. 2026).
## Jen autorita (offline / server). Peníze jdou z rozpočtu parcely (LotGrid.funds) jako u HouseholdBills.
##
## Dopady:
##   * sázka (konec akce „gamble“): vklad/výhra v rozpočtu, prožitek přes Substances.on_use (velká výhra
##     prohlubuje závislost), honění ztrát a „skoro výhra“ zvyšují chuť; prohra bolí podle výše vůči
##     týdenním nákladům domácnosti; relaps po vyloučení = stud,
##   * denně: tajené prohry → šance na odhalení (rána vztahu a důvěře, partner → studená válka), stres z
##     honění ztrát, starost o peníze v Substances navázaná na skutečnou ztrátu,
##   * přiznání a sebevyloučení (cesta ven; mastery, naděje, opora blízkých).
## Zásady obsahu: žádné tipy, kurzy ani „systémy“; výhra je krátká úleva, ne odměna hry; nic násilného.

const Gambling := preload("res://scripts/sim/gambling.gd")
const Bills := preload("res://scripts/sim/household_bills.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")

## Denní kontrola (stres z honění, odhalení) běží večer, kdy jsou lidé doma a vzhůru (audit Gemini 26. 11. #3).
const EVENING_HOUR := 18
## Odhalení / přiznání: rána vztahu (partner víc) a křivda – stejná škála jako dluh u lichváře.
const REVEAL_REL := 6.0
const REVEAL_REL_PARTNER := 14.0
const REVEAL_HURT := 4.0
const REVEAL_HURT_PARTNER := 9.0
const CONFESS_REL := 2.0
const CONFESS_REL_PARTNER := 5.0
const CONFESS_HURT := 1.0
const CONFESS_HURT_PARTNER := 3.0
## Prohra: moodlet úměrný vkladu vůči týdenním nákladům domácnosti.
const LOSS_MOOD_MIN := 3.0
const LOSS_MOOD_MAX := 16.0
## Chuť po prohře (honění) a po „skoro výhře“ (× režim obsahu).
const CHASE_CRAVE := 0.25
const NEAR_CRAVE := 0.15
## Velká výhra: prožitek se započte silněji (k × BIG_K) → rychlejší závislost.
const BIG_K := 2.0
## Denní stres z honění ztrát při chase = týdenní náklady (× citlivost).
const CHASE_STRESS := 5.0


static func ledger_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("gambling") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _adult(s) -> bool:
	return int(s.romance_profile().get("age", 18)) >= 18


static func _weekly(world) -> int:
	var b = BillsHooks.bills_of(world)
	return int(b.weekly_cost()) if b != null else Bills.RENT_WEEKLY


static func _overdue(world, day: int) -> bool:
	var b = BillsHooks.bills_of(world)
	return b != null and int(b.overdue_total(day)) > 0


static func _dep(s) -> float:
	return float(s.psy.subs.dependence("gambling")) if s.get("psy") != null else 0.0


static func _k(s) -> float:
	return float(s._subs_k()) if s.has_method("_subs_k") else 0.0


static func _ctx(world, s) -> Dictionary:
	var lot = world.get("lot")
	return {"age": int(s.romance_profile().get("age", 18)), "funds": int(lot.funds) if lot != null else 0,
		"content": s.content_allowed("addiction")}


static func command_block(world, s, action_id: String) -> String:
	var g = ledger_of(world)
	if g == null or world.get("lot") == null or s == null:
		return "unknown"
	return g.command_block(String(s.sim_name), action_id, _now(world), _ctx(world, s))


static func _bad(s, id: String, label: String, emo: String, strength: float, minutes: float) -> void:
	s.mood.add_moodlet(id, s.gendered(label), emo, strength, minutes)
	s._detail_dirty = true


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


static func _crave(s, add: float) -> void:
	if s.get("psy") == null or add <= 0.0:
		return
	var st: Dictionary = s.psy.subs._st("gambling")
	st["craving"] = clampf(float(st["craving"]) + add, 0.0, 1.0)


# ------------------------------------------------------------------ sázka (konec akce gamble)

## Vrací true, když se opravdu vsadilo (SimAgent pak NEvolá obecné Substances.on_use – prožitek je tady).
static func finished(world, s, interrupted: bool) -> bool:
	var g = ledger_of(world)
	var lot = world.get("lot")
	if g == null or lot == null or interrupted:
		return false
	var n := String(s.sim_name)
	var now := _now(world)
	var block: String = g.command_block(n, "gamble", now, _ctx(world, s))
	if block != "":
		if s.by_player:
			s.say(s.gendered(Gambling.block_text(block)))
		return false
	var k := _k(s)
	var res: Dictionary = g.bet(n, lot, now, _dep(s), s.rng.randf(), s.rng.randf())
	if not bool(res.get("ok", false)):
		if s.by_player:
			s.say(s.gendered(Gambling.block_text(String(res.get("reason", "")))))
		return false
	var stake := int(res["stake"])
	var outcome := String(res["outcome"])
	# Prožitek a návyk (Substances): velká výhra se vryje hlouběji.
	if k > 0.0:
		var use: Dictionary = s.psy.subs.on_use("gambling", now, k * (BIG_K if outcome == "big" else 1.0))
		if outcome != "loss":
			s._psyche_stress("substance_relief", float(use.get("stress", 0.0)))
		# Starost o peníze z sázení je teď navázaná na skutečnou tajenou ztrátu: abstraktní přírůstek z on_use se vrátí
		# (starosti z jiných návyků zůstanou) a podlahu dá skutečná ztráta vůči týdenním nákladům.
		var mw: float = maxf(0.0, float(s.psy.subs.money_worry) - 0.12 * float(s.psy.subs.DEFS["gambling"]["cost"]) * k * (BIG_K if outcome == "big" else 1.0))
		s.psy.subs.money_worry = clampf(maxf(mw, float(res["hidden"]) / float(maxi(1, _weekly(world))) * 0.6), 0.0, 1.0)
	var weekly := _weekly(world)
	match outcome:
		"big":
			s.add_joy_moodlet("sazka_velka", s.gendered("Vyhrál(a) jsem! Tohle se nestává"), "energicky", 14.0, 720.0)
			s.remember(s.gendered("Jednou jsem vyhrál(a) %s. Na to se nezapomíná." % Gambling.kr(int(res["payout"])).trim_prefix("+")))
			s.say("Ne… Ne! To snad není možný!")
		"win":
			s.add_joy_moodlet("sazka_vyhra", s.gendered("Vyhrál(a) jsem"), "stastny", 5.0, 240.0)
			if int(res["chase_before"]) > stake:
				s.say(s.gendered("Vidíš. Říkal(a) jsem, že se to otočí.") if s.rng.randf() < 0.5 else "Ještě jednou a jsem na nule.")
		_:
			var sev := clampf(float(stake) / float(maxi(1, weekly)), 0.0, 1.0)
			_bad(s, "sazka_prohra", "Zase jsem prohrál(a)", "smutny", -lerpf(LOSS_MOOD_MIN, LOSS_MOOD_MAX, sev), 720.0)
			_stress(s, 2.0 + 10.0 * sev)
			if k > 0.0:
				_crave(s, CHASE_CRAVE * k * (0.3 + _dep(s)))
			if bool(res.get("near_miss", false)):
				_bad(s, "sazka_skoro", "Chybělo tak málo", "nastvany", -3.0, 180.0)
				if k > 0.0:
					_crave(s, NEAR_CRAVE * k)
				s.say("Do prdele! Jeden zápas mi to zkazil.")
			elif int(res["chase"]) >= weekly:
				s.say("Musím to vyhrát zpátky. Musím.")
	if bool(res.get("relapse", false)):
		_bad(s, "sazka_relaps", "Zase jsem to rozjel(a). Po všem tom snažení", "smutny", -10.0, 2880.0)
		s.remember(s.gendered("Po skončení vyloučení jsem zase vsadil(a)."))
		if s.has_method("inner_trigger"):
			s.inner_trigger("failure", null, 0.6)
	s._detail_dirty = true
	BillsHooks._broadcast_lot(world)
	return true


# ------------------------------------------------------------------ denní krok

static func tick(world) -> void:
	var g = ledger_of(world)
	if g == null or world.get("lot") == null:
		return
	var now := _now(world)
	var day: int = Gambling.day_of(now)
	if int(g.get_meta("day", -1000000)) == day or int(world.clock.get_hour()) < EVENING_HOUR:
		return
	g.set_meta("day", day)
	var weekly := _weekly(world)
	var overdue := _overdue(world, day)
	for s in BillsHooks._live(world):
		if not _adult(s):
			continue
		var n := String(s.sim_name)
		if g.rec(n).is_empty():
			continue
		var k := _k(s)
		g.chase_decay(n, day)
		var chase: int = g.chase_of(n)
		if chase >= Gambling.MIN_STAKE and k > 0.0 and not g.excluded(n, day):
			_stress(s, CHASE_STRESS * clampf(float(chase) / float(maxi(1, weekly)), 0.0, 1.0) * k)
		if g.hidden_of(n) > 0 and k > 0.0:
			s.psy.subs.money_worry = maxf(float(s.psy.subs.money_worry),
				clampf(float(g.hidden_of(n)) / float(maxi(1, weekly)) * 0.6, 0.0, 1.0))
			if overdue:
				_bad(s, "sazka_najem", "Prosázel(a) jsem peníze, které chyběly na účty", "smutny", -8.0, 1440.0)
		# Odhalení: někdo doma si všimne, že peníze mizí (jen když je doma vzhůru dospělý, který to může zjistit).
		var p: float = g.reveal_chance(n, weekly, overdue)
		if p > 0.0 and not _awake_home(world, n).is_empty() and s.rng.randf() < p:
			var amount: int = g.reveal(n)
			if amount > 0:
				_on_learn(world, s, amount, false, now)


static func _partners_of(world, n: String) -> Array:
	return BillsHooks._partners_of(world, n)


## Dospělí doma (ne v práci) a vzhůru – jen ti můžou něco zjistit nebo vyslechnout přiznání.
static func _awake_home(world, except_name: String) -> Array:
	var out: Array = []
	for x in BillsHooks._adults_home(world, except_name):
		if not x._is_sleeping():
			out.append(x)
	return out


## Blízcí se dozví o prosázených penězích. confess = přiznání (bolí míň).
static func _on_learn(world, s, amount: int, confess: bool, now: float) -> void:
	var n := String(s.sim_name)
	var partners := _partners_of(world, n)
	var listeners: Array = []
	for x in _awake_home(world, n):
		if not confess or partners.is_empty() or partners.has(String(x.sim_name)):
			listeners.append(x)
	var sum := Gambling.kr(amount).trim_prefix("+")
	for x in listeners:
		var partner := partners.has(String(x.sim_name))
		var rel := (CONFESS_REL_PARTNER if partner else CONFESS_REL) if confess else (REVEAL_REL_PARTNER if partner else REVEAL_REL)
		var hurt := (CONFESS_HURT_PARTNER if partner else CONFESS_HURT) if confess else (REVEAL_HURT_PARTNER if partner else REVEAL_HURT)
		var cur := float(x.relationships.get(n, 0.0))
		var nv := clampf(cur - rel, -100.0, 100.0)
		x.relationships[n] = nv
		x.ledger.on_hurt_by(n, hurt, now)
		x.note_relationship_change(s, cur, nv)
		var suf := BillsHooks._past_suffix(s)
		if confess:
			x.mood.add_moodlet("sazky_priznani_" + String(s.name), "%s se mi přiznal%s, že prosázel%s %s" % [s.first_name(), suf, suf, sum],
				"smutny", -6.0, 1440.0)
			x.remember("%s mi přiznal%s, že prosázel%s %s." % [s.first_name(), suf, suf, sum])
		else:
			x.mood.add_moodlet("sazky_tajil_" + String(s.name), "%s potají prosázel%s naše peníze" % [s.first_name(), suf],
				"nastvany", -12.0, 2880.0)
			x.remember("%s potají prosázel%s %s z našich peněz." % [s.first_name(), suf, sum])
			x.say("Kde jsou ty peníze?! Tys to prosázel%s?" % suf)
			var d = world.get("dynamics")
			if partner and d != null and d.get("cold_war") != null:
				d.cold_war.note(String(x.sim_name), n, "argue", now)
			# Kdo na to doma přišel, je svědek a může drbat (jen se zapnutými závislostmi – GossipNetwork content).
			if world.has_method("gossip_observe"):
				world.gossip_observe(x, s, "gambling")
		x._detail_dirty = true
	if confess:
		s.add_joy_moodlet("sazky_priznano", "Už to nemusím tajit", "spokojeny", 4.0, 1440.0)
		_bad(s, "sazky_stud", "Stydím se za to, co jsem prosázel(a)", "smutny", -4.0, 1440.0)
		s.say(s.gendered("Musím vám něco říct. Sázím. A prohrál(a) jsem %s." % sum))
	else:
		_bad(s, "sazky_odhaleno", "Provalilo se, že sázím", "smutny", -12.0, 2880.0)
		s.remember(s.gendered("Doma se provalilo, kolik jsem prosázel(a)."))
		_stress(s, 8.0)


# ------------------------------------------------------------------ drb doma

## Šance, že drb o sázkách, který se donese dospělému doma, tajené prohry rovnou provalí (× víra posluchače).
const TIP_CHANCE := 0.5


## Drb o sázkách slyšel někdo z domácnosti, zatímco prohry jsou pořád tajené: může se podívat do účtů.
## Volá jen autorita (main._apply_gossip_event); RNG posluchače → deterministické. true = provalilo se.
static func rumor_tip(world, listener, s, belief: float) -> bool:
	var g = ledger_of(world)
	if g == null or listener == null or s == null or listener == s or not _adult(s) or not _adult(listener) \
			or s.get("away") == true or not is_finite(belief) or belief <= 0.0:
		return false
	var n := String(s.sim_name)
	if g.hidden_of(n) < Gambling.REVEAL_MIN or not _awake_home(world, n).has(listener):
		return false
	if listener.rng.randf() >= TIP_CHANCE * clampf(belief, 0.0, 1.0):
		return false
	var amount: int = g.reveal(n)
	if amount <= 0:
		return false
	listener.remember("Slyšel(a) jsem drb, že %s prosází peníze. Tak jsem se podíval(a) do účtů." % s.first_name())
	_on_learn(world, s, amount, false, _now(world))
	return true


# ------------------------------------------------------------------ cesta ven

## Konec akcí confess_gambling / self_exclude.
static func finished_exit(world, s, act: Dictionary, interrupted: bool) -> void:
	var g = ledger_of(world)
	if g == null or interrupted:
		return
	var id := String(act.get("id", ""))
	var n := String(s.sim_name)
	var now := _now(world)
	var block: String = g.command_block(n, id, now, _ctx(world, s))
	if block != "":
		if s.by_player:
			s.say(s.gendered(Gambling.block_text(block)))
		return
	match id:
		"confess_gambling":
			# Přiznání potřebuje posluchače (partner, jinak kdokoli dospělý doma a vzhůru) – jinak se nic neděje.
			var partners := _partners_of(world, n)
			var anyone := false
			for x in _awake_home(world, n):
				if partners.is_empty() or partners.has(String(x.sim_name)):
					anyone = true
			if not anyone:
				s.say(s.gendered("Není tu nikdo, komu bych to řekl(a)."))
				s._detail_dirty = true
				return
			var amount: int = g.confess(n)
			if amount > 0:
				_on_learn(world, s, amount, true, now)
				s.mental.mastery = clampf(float(s.mental.mastery) + 0.01, 0.0, 1.0)
		"self_exclude":
			if g.self_exclude(n, now):
				s.mental.mastery = clampf(float(s.mental.mastery) + 0.02, 0.0, 1.0)
				s.add_joy_moodlet("sazky_vylouceni", "Zapsal(a) jsem se do rejstříku. První krok", "soustredeny", 6.0, 2880.0)
				s.remember(s.gendered("Nechal(a) jsem se zapsat do rejstříku vyloučených ze sázení."))
				s.psy.subs.cut_until = maxf(float(s.psy.subs.cut_until), now + 7.0 * 1440.0)
				if s.has_method("inner_positive"):
					s.inner_positive("hope", null)
				s.say(s.gendered("Tak. Zablokováno. Už to nejde, ani kdybych chtěl(a)."))
	s._detail_dirty = true


static func ai_choice(world, s) -> String:
	var g = ledger_of(world)
	if g == null or s.get("away") == true or not _adult(s) or _k(s) <= 0.0:
		return ""
	var n := String(s.sim_name)
	var now := _now(world)
	if g.rec(n).is_empty() or not g.ai_pending(n, now):
		return ""
	var prof: Dictionary = s.infidelity_profile("")
	var mh: bool = s.content_allowed("mental_health")
	var inp := {"honesty": float(prof.get("honesty", 0.5)), "impulsive": clampf(float(prof.get("impulsive", 0.0)), 0.0, 1.0),
		"dep": _dep(s), "barrier": float(s.mental.dep.barrier(0.6)) if mh else 0.0, "roll": s.rng.randf(), "roll2": s.rng.randf()}
	return g.ai_choice(n, inp, now)


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var g = ledger_of(world)
	if g == null or s == null or not _adult(s):
		return PackedStringArray()
	var out := PackedStringArray()
	for line in g.private_lines(String(s.sim_name), _now(world)):
		out.append(s.gendered(line))
	return out
