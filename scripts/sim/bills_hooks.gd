extends RefCounted
## BillsHooks – adaptér mezi HouseholdBills (čistá data v HouseholdDynamics) a světem (postavy, parcela, síť).
## Jen autorita (offline / server). Klient vidí rozpočet ve veřejném snímku parcely a vlastní soukromé řádky HUD.
## Všechny dopady na postavy (stres, moodlety, vzpomínky, vztahy, odhalení dluhu, zabavené věci) jsou tady,
## aby HouseholdBills zůstal testovatelný bez scény.
##
## Zásady obsahu: žádné fyzické násilí ani jeho popis – lichvář zastrašuje a bere věci; peníze nikdy samy
## nevybírají „škodlivé“ jednání (lichvářskou půjčku AI volí zřídka a jen v krizi, podle povahy).

const Bills := preload("res://scripts/sim/household_bills.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const SimAgent := preload("res://scripts/sim/sim_agent.gd")
const BuyCatalog := preload("res://scripts/world/buy_catalog.gd")
const CareerEconomy := preload("res://scripts/sim/career_economy.gd")

const TICK := 10.0
## Denní finanční stres při osobním tlaku 1.0 (× citlivost na stres podle povahy).
const STRAIN_STRESS := 8.0
const STRAIN_MIN := 0.15
## Hádky o peníze: šance za krok u dvojice blízko sebe při tlaku 1.0 (× dráždivost, × útlum za den).
const MONEY_FRICTION_P := 0.02
const MONEY_FRICTION_MIN := 0.25
## Odhalení tajného dluhu (návštěva lichváře): rána vztahu a důvěře; přiznání bolí míň.
const REVEAL_REL := 6.0
const REVEAL_REL_PARTNER := 12.0
const REVEAL_HURT := 4.0
const REVEAL_HURT_PARTNER := 8.0
const CONFESS_REL := 2.0
const CONFESS_REL_PARTNER := 4.0
const CONFESS_HURT := 1.0
const CONFESS_HURT_PARTNER := 3.0


static func bills_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("bills") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _live(world) -> Array:
	var out: Array = []
	for s in world.get_sims():
		if is_instance_valid(s) and s.has_method("command") and s.is_inside_tree():
			out.append(s)
	return out


static func _adult(s) -> bool:
	return int(s.romance_profile().get("age", 18)) >= 18


static func _sim_by_name(world, n: String):
	for s in _live(world):
		if String(s.sim_name) == n:
			return s
	return null


static func _has_job(world, n: String) -> bool:
	var d = world.get("dynamics")
	var c = d.get("career") if d != null else null
	return c != null and c.has_job(n)


static func _tag_of(s) -> String:
	var t = s.get("target")
	if t == null or not is_instance_valid(t) or t.get("object_tag") == null:
		return ""
	return String(t.object_tag)


static func _broadcast_lot(world) -> void:
	if world.has_signal("lot_changed"):
		world.lot_changed.emit()
	var net = world.get("net")
	if net != null and is_instance_valid(net) and net.has_method("broadcast_lot"):
		net.broadcast_lot()


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


static func _bad(s, id: String, label: String, emo: String, strength: float, minutes: float) -> void:
	s.mood.add_moodlet(id, s.gendered(label), emo, strength, minutes)
	s._detail_dirty = true


# ------------------------------------------------------------------ krok

## Spotřeba energie, hádky o peníze a denní zúčtování. Volá main po kroku domácnosti; sám se omezí na TICK.
static func tick(world) -> void:
	var b = bills_of(world)
	var lot = world.get("lot")
	if b == null or lot == null:
		return
	var now := _now(world)
	var last := float(b.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	var dt: float = clampf(now - last, 0.0, TICK) if now >= last else 0.0
	b.set_meta("tick_t", now)
	var live := _live(world)
	var adults: Array = []
	var employed := {}
	for s in live:
		if s.state == SimAgent.State.ACTING and dt > 0.0:
			b.note_usage(_tag_of(s), dt)
		if _adult(s):
			adults.append(String(s.sim_name))
			employed[String(s.sim_name)] = _has_job(world, String(s.sim_name))
	var day: int = Bills.day_of(now)
	var funds0 := int(lot.funds)
	var events: Array = b.advance(now, lot, adults, employed)
	for ev in events:
		_apply_event(world, b, ev, now, day)
	if int(lot.funds) != funds0 or not events.is_empty():
		_broadcast_lot(world)
	if int(b.get_meta("psych_day", -1000000)) != day:
		b.set_meta("psych_day", day)
		_daily_psych(world, b, live, day)
	_money_friction(world, b, live, now, day)


## Propojení kariér s ekonomikou (CareerEconomy) zapnuté? Jen skutečný svět s příznakem main.career_economy_enabled.
static func linked(world) -> bool:
	return world != null and is_instance_valid(world) and world.get("career_economy_enabled") == true


## Vstupy pro CareerEconomy: dospělí (jména), rozpočet parcely, kariéry.
static func _econ_ctx(world, live: Array) -> Dictionary:
	var adults: Array = []
	for s in live:
		if _adult(s):
			adults.append(String(s.sim_name))
	var lot = world.get("lot")
	var d = world.get("dynamics")
	return {"adults": adults, "funds": int(lot.funds) if lot != null else 0, "career": d.get("career") if d != null else null}


## Jediný finanční tlak postavy: bez propojení personal_strain (dluh), s propojením dluh ⊕ výhled z kariér.
static func pressure_of(world, b, n: String, day: int, ctx: Dictionary = {}) -> float:
	if not linked(world):
		return float(b.personal_strain(n, day))
	if ctx.is_empty():
		ctx = _econ_ctx(world, _live(world))
	return CareerEconomy.pressure(n, day, int(ctx["funds"]), b, ctx["career"], ctx["adults"])


static func _daily_psych(world, b, live: Array, day: int) -> void:
	var on := linked(world)
	var ctx: Dictionary = _econ_ctx(world, live) if on else {}
	for s in live:
		if not _adult(s):
			continue
		var ps: float = pressure_of(world, b, String(s.sim_name), day, ctx) if on else b.personal_strain(String(s.sim_name), day)
		s.mood.remove_moodlet("penize")
		if ps < STRAIN_MIN:
			continue
		# Jeden kanál: stejný stresor „life“ a stejný moodlet „penize“ (CareerEconomy jen mění číslo tlaku).
		_stress(s, ps * STRAIN_STRESS)
		var label := "Peníze nám tečou mezi prsty"
		if on and b.personal_strain(String(s.sim_name), day) < STRAIN_MIN:
			label = "Bojím se, jak s penězi vyjdeme" if ps >= 0.3 else "Peníze: musíme šetřit"
		elif ps >= 0.7:
			label = "Topíme se v dluzích"
		elif ps >= 0.4:
			label = "Dluhy mi nedají spát"
		_bad(s, "penize", label, "smutny" if ps >= 0.4 else "nesvuj", -(4.0 + 10.0 * ps), 1440.0)


static func _money_friction(world, b, live: Array, now: float, day: int) -> void:
	var strain: float = b.household_strain(day)
	if strain < MONEY_FRICTION_MIN:
		return
	var dyn = world.get("dynamics")
	if dyn == null:
		return
	for s in live:
		if not _adult(s) or s.get("away") == true or s._is_sleeping():
			continue
		for o in live:
			if o == s or not _adult(o) or o.get("away") == true or o._is_sleeping():
				continue
			if s.global_position.distance_to(o.global_position) >= dyn.FRICTION_NEAR:
				continue
			if not dyn.can_friction(s, o, "money", now):
				continue
			var p: float = MONEY_FRICTION_P * strain * dyn.irritability(s) * dyn.friction_weight(s, now)
			if s.rng.randf() < p:
				dyn.apply_friction(s, o, "money", now)


# ------------------------------------------------------------------ události

static func _adults_home(world, except_name: String = "") -> Array:
	var out: Array = []
	for s in _live(world):
		if _adult(s) and s.get("away") != true and String(s.sim_name) != except_name:
			out.append(s)
	return out


static func _apply_event(world, b, ev: Dictionary, now: float, day: int) -> void:
	var who := String(ev.get("who", ""))
	var s = _sim_by_name(world, who) if who != "" else null
	match String(ev.get("kind", "")):
		"late_fee":
			if world.has_method("score_letter"):
				world.score_letter(_adults_home(world))
			for x in _adults_home(world):
				_bad(x, "upominka", "Přišla upomínka s penále", "nesvuj", -4.0, 720.0)
				if x.has_method("trauma_cue"):
					x.trauma_cue("debt_letter", 0.5)
		"power_cut":
			for x in _live(world):
				if _adult(x):
					_bad(x, "bez_proudu", "Odpojili nám proud", "nastvany", -10.0, 2880.0)
					_stress(x, 6.0)
					if x.has_method("trauma_cue"):
						x.trauma_cue("power_cut", 0.6)
				if x.state == SimAgent.State.ACTING and Bills.POWERED_TAGS.has(_tag_of(x)):
					x.command({"id": "cancel"}, null)
					x.say("Co to… Vypadl proud? Ne, odpojili nás.")
		"evict_notice":
			if world.has_method("score_letter"):
				world.score_letter(_live(world).filter(func(x): return _adult(x)))
			for x in _live(world):
				if _adult(x):
					_bad(x, "vystehovani", "Přišla výzva k vystěhování", "smutny", -14.0, 4320.0)
					_stress(x, 10.0)
					x.remember("Dostali jsme výzvu k vystěhování.")
					if x.has_method("trauma_cue"):
						x.trauma_cue("debt_letter", 1.0)
						x.trauma_acquire("chudoba", 0.7)
		"pantry_empty":
			for x in _adults_home(world):
				_bad(x, "prazdna_lednice", "Ve večerce už na sekeru nedají", "nesvuj", -5.0, 1440.0)
		"seize":
			_seize(world, b, String(ev.get("reason", "rent")), "", now, day)
		"bank_missed":
			if s != null:
				_bad(s, "banka_splatka", "Nezaplatil(a) jsem splátku. Banka už píše", "nesvuj", -6.0, 1440.0)
				_stress(s, 4.0)
		"bank_default":
			if s != null:
				_bad(s, "banka_vymahani", "Banka předala dluh vymahačům", "smutny", -12.0, 4320.0)
				_stress(s, 10.0)
				s.remember(s.gendered("Nesplácel(a) jsem a banka poslala dluh na vymáhání."))
		"bank_paid_off":
			if s != null:
				s.add_joy_moodlet("banka_splaceno", "Půjčka splacená", "spokojeny", 6.0, 1440.0)
		"shark_call":
			if s != null:
				_bad(s, "lichvar_telefon", "Lichvář volal. Ten tón se mi nelíbil", "nesvuj", -9.0, 1440.0)
				_stress(s, 8.0)
				s.emotions.impulse("life_bad")
		"shark_visit":
			_shark_visit(world, b, s, who, ev, now, day)
		"benefit_paid":
			if s != null:
				s.add_joy_moodlet("podpora_prisla", "Přišla podpora. Aspoň něco", "spokojeny", 3.0, 720.0)
		"benefit_end":
			if s != null and String(ev.get("reason", "")) == "expired":
				_bad(s, "podpora_konec", "Podpora skončila", "nesvuj", -6.0, 1440.0)


## Exekutor / lichvář vezme nejdražší věc, kterou zrovna nikdo nepoužívá. Vrací hodnotu věci (0 = nic).
static func _seize(world, b, reason: String, who: String, now: float, day: int) -> int:
	var lot = world.get("lot")
	if lot == null or not world.has_method("lot_apply_action"):
		return 0
	var best := -1
	var best_v := 0
	var uids: Array = lot.items.keys()
	uids.sort()
	for uid in uids:
		if world.has_method("lot_item_in_use") and world.lot_item_in_use(int(uid)):
			continue
		var v: int = lot.sell_value(int(uid), now)
		if v > best_v:
			best_v = v
			best = int(uid)
	if best < 0:
		return 0
	var name := String(lot.items[best]["id"])
	var r: Dictionary = world.lot_apply_action("sell", [best], "exekutor" if reason != "shark" else "lichvar")
	if not bool(r.get("ok", false)):
		return 0
	var refund := int(r.get("refund", 0))
	if reason == "shark":
		# Věc si odnesl lichvář: její hodnota jde na dluh, do rozpočtu nic.
		lot.adjust_funds(-refund, now, "shark_take", who.substr(0, 40))
		b.shark_seized(who, refund)
	else:
		b.apply_seizure(reason, refund, lot, now, day)
	var it: Dictionary = BuyCatalog.get_item(name)
	var label := String(it.get("name", name))
	for x in _live(world):
		if _adult(x):
			var txt := ("Exekutor nám odnesl: %s" % label) if reason != "shark" else ("Lichvář si odnesl: %s" % label)
			_bad(x, "zabaveno", txt, "smutny", -12.0, 2880.0)
			_stress(x, 6.0)
			x.remember(txt + ".")
	_broadcast_lot(world)
	return refund


static func _partners_of(world, n: String) -> Array:
	var d = world.get("dynamics")
	var ro = d.get("romance") if d != null else null
	var out: Array = []
	if ro == null:
		return out
	for x in _live(world):
		if String(x.sim_name) != n and ro.together(n, String(x.sim_name)):
			out.append(String(x.sim_name))
	return out


## Dotčení se dozví o dluhu: vztah dolů, křivda, vzpomínka. confess = přiznání (bolí míň, ale bolí).
static func _learn_debt(world, borrower, listener, partner: bool, confess: bool, now: float) -> void:
	var a := String(borrower.sim_name)
	var rel := (CONFESS_REL_PARTNER if partner else CONFESS_REL) if confess else (REVEAL_REL_PARTNER if partner else REVEAL_REL)
	var hurt := (CONFESS_HURT_PARTNER if partner else CONFESS_HURT) if confess else (REVEAL_HURT_PARTNER if partner else REVEAL_HURT)
	var cur := float(listener.relationships.get(a, 0.0))
	var nv := clampf(cur - rel, -100.0, 100.0)
	listener.relationships[a] = nv
	listener.ledger.on_hurt_by(a, hurt, now)
	listener.note_relationship_change(borrower, cur, nv)
	if confess:
		listener.mood.add_moodlet("dluh_priznani_" + String(borrower.name), "%s se mi přiznal%s k dluhům u lichváře" % [borrower.first_name(), _past_suffix(borrower)], "smutny", -6.0, 1440.0)
		listener.remember("%s mi přiznal%s, že dluží lichváři." % [borrower.first_name(), _past_suffix(borrower)])
	else:
		listener.mood.add_moodlet("dluh_tajil_" + String(borrower.name), "%s přede mnou tajil%s dluhy" % [borrower.first_name(), _past_suffix(borrower)],
			"nastvany", -10.0, 2880.0)
		listener.remember("%s přede mnou tajil%s dluhy u lichváře – zjistil%s jsem to, až když stál u dveří." % [borrower.first_name(),
			_past_suffix(borrower), _past_suffix(listener)])
		var d = world.get("dynamics")
		if partner and d != null and d.get("cold_war") != null:
			d.cold_war.note(String(listener.sim_name), a, "argue", now)
	listener._detail_dirty = true


## Koncovka příčestí podle gramatického rodu postavy ("" / "a" / neutrální podle SimAgent.gendered).
static func _past_suffix(s) -> String:
	var g := String(s.gendered("(a)"))
	return g


static func _shark_visit(world, b, s, who: String, ev: Dictionary, now: float, day: int) -> void:
	if s != null:
		_bad(s, "lichvar_navsteva", "Lichvář si pro peníze přišel až domů", "nesvuj", -14.0, 2880.0)
		_stress(s, 12.0)
		s.emotions.impulse("life_bad")
	var partners := _partners_of(world, who)
	for x in _adults_home(world, who):
		_bad(x, "lichvar_u_dveri", "U dveří stál chlap a chtěl peníze (%s)" % who.split(" ")[0], "nesvuj", -8.0, 1440.0)
		_stress(x, 5.0)
		if bool(ev.get("revealed", false)) and s != null:
			_learn_debt(world, s, x, partners.has(String(x.sim_name)), false, now)
	if s != null and bool(ev.get("revealed", false)):
		_bad(s, "dluh_odhalen", "Doma se to provalilo. Všichni vědí o lichváři", "smutny", -10.0, 2880.0)
		s.remember(s.gendered("Doma se provalilo, že dlužím lichváři."))
	if bool(ev.get("seize", false)):
		_seize(world, b, "shark", who, now, day)


# ------------------------------------------------------------------ příkazy a AI

static func _ctx(world, s) -> Dictionary:
	var lot = world.get("lot")
	return {"has_job": _has_job(world, String(s.sim_name)), "age": int(s.romance_profile().get("age", 18)),
		"funds": int(lot.funds) if lot != null else 0}


static func command_block(world, s, action_id: String) -> String:
	var b = bills_of(world)
	if b == null or world.get("lot") == null:
		return "unknown"
	return b.command_block(String(s.sim_name), action_id, _now(world), _ctx(world, s))


static func ai_choice(world, s) -> String:
	var b = bills_of(world)
	var lot = world.get("lot")
	if b == null or lot == null or s.get("away") == true or not _adult(s):
		return ""
	var n := String(s.sim_name)
	var now := _now(world)
	if not b.ai_pending(n, now):
		return ""
	var prof: Dictionary = s.infidelity_profile("")
	var mh: bool = s.content_allowed("mental_health")
	var inp := {"has_job": _has_job(world, n), "funds": int(lot.funds), "honesty": float(prof.get("honesty", 0.5)),
		"impulsive": clampf(float(prof.get("impulsive", 0.0)), 0.0, 1.0),
		"barrier": float(s.mental.dep.barrier(0.6)) if mh else 0.0, "roll": s.rng.randf(), "roll2": s.rng.randf()}
	return b.ai_choice(n, inp, now)


## Konec peněžní akce (SimAgent._finish). Server/offline: znovu ověří blokaci (stav se mohl změnit cestou).
static func finished(world, s, act: Dictionary, interrupted: bool) -> void:
	var b = bills_of(world)
	var lot = world.get("lot")
	if b == null or lot == null or interrupted:
		return
	var id := String(act.get("id", ""))
	var n := String(s.sim_name)
	var now := _now(world)
	var day: int = Bills.day_of(now)
	var block: String = b.command_block(n, id, now, _ctx(world, s))
	if block != "":
		if s.by_player:
			s.say(Bills.block_text(block))
		return
	match id:
		"pay_bills":
			var paid: int = b.pay(lot, now, day, false, [], n.substr(0, 40))
			if paid > 0:
				if b.bills.is_empty():
					s.add_joy_moodlet("zaplaceno", "Všechno zaplacené. Uf", "spokojeny", 5.0, 1440.0)
					s.say("Tak. Všechno zaplacený.")
				else:
					s.say("Zaplatil%s jsem, co šlo. Pořád to nestačí." % _past_suffix(s))
		"loan_bank":
			var r: Dictionary = b.take_loan(n, "bank", lot, now)
			if bool(r.get("ok", false)):
				s.add_joy_moodlet("banka_pujcka", "Banka mi půjčila. Úleva – zatím", "spokojeny", 3.0, 720.0)
				s.say("Banka to schválila. Teď to jen splácet.")
				s.remember(s.gendered("Vzal(a) jsem si půjčku v bance."))
		"loan_shark":
			var r2: Dictionary = b.take_loan(n, "shark", lot, now)
			if bool(r2.get("ok", false)):
				_bad(s, "lichvar_pujcka", "Půjčil(a) jsem si od lichváře. Snad to dobře dopadne", "nesvuj", -4.0, 1440.0)
				s.remember(s.gendered("Půjčil(a) jsem si od lichváře. Doma o tom nikdo neví."))
		"repay_loans":
			var budget := -1
			if not s.by_player:
				budget = maxi(0, int(lot.funds) - 2 * int(b.weekly_cost()))
			var r3: Dictionary = b.repay(n, lot, now, budget)
			if bool(r3.get("ok", false)):
				if (r3["closed"] as Array).has("shark"):
					s.add_joy_moodlet("lichvar_konec", "Konečně mám lichváře z krku", "stastny", 10.0, 2880.0)
					s.remember(s.gendered("Splatil(a) jsem lichváře."))
				elif (r3["closed"] as Array).has("bank"):
					s.add_joy_moodlet("banka_splaceno", "Půjčka splacená", "spokojeny", 6.0, 1440.0)
				s.say("Splátka odešla. O kus míň.")
		"apply_benefits":
			var r4: Dictionary = b.apply_benefits(n, _has_job(world, n), now)
			if bool(r4.get("ok", false)):
				_bad(s, "urad_prace", "Úřad práce: fronta, formuláře a ten pohled", "nesvuj", -4.0, 720.0)
				s.say("Tak jsem na pracáku. Paráda.")
				s.remember(s.gendered("Zaregistroval(a) jsem se na úřadu práce."))
		"confess_debt":
			if b.confess(n):
				var partners := _partners_of(world, n)
				var listeners: Array = []
				for x in _adults_home(world, n):
					if partners.is_empty() or partners.has(String(x.sim_name)):
						listeners.append(x)
				for x in listeners:
					_learn_debt(world, s, x, partners.has(String(x.sim_name)), true, now)
				s.add_joy_moodlet("dluh_priznan", "Už to nemusím tajit", "spokojeny", 4.0, 1440.0)
				_bad(s, "dluh_stud", "Stydím se, že jsem dlužil(a) lichváři", "smutny", -3.0, 1440.0)
				s.say("Musím vám něco říct. Dlužím peníze. Lichváři.")
	s._detail_dirty = true
	_broadcast_lot(world)


## "" / "power" / "pantry" – proč objekt s tímto tagem teď nejde použít.
static func object_block(world, tag: String) -> String:
	var b = bills_of(world)
	return "" if b == null else String(b.object_block(tag))


static func power_off(world) -> bool:
	var b = bills_of(world)
	return b != null and bool(b.power_off)


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var b = bills_of(world)
	if b == null or s == null or not _adult(s):
		return PackedStringArray()
	var out: PackedStringArray = b.private_lines(String(s.sim_name), _now(world))
	if linked(world) and b.last_day != Bills.DAY_MIN:
		var ctx := _econ_ctx(world, _live(world))
		out.append(CareerEconomy.outlook_line(String(s.sim_name), Bills.day_of(_now(world)), int(ctx["funds"]), b, ctx["career"], ctx["adults"]))
	return out
