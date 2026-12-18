extends RefCounted
## PubHooks – adaptér mezi Pub (čistá data v HouseholdDynamics.pub) a světem ((b) svět, 16. 12. 2026).
## Jen autorita (offline / server). Peníze jdou z rozpočtu parcely (LotGrid.funds) jako u účtů, hazardu a kšeftů.
##
## Dopady (konec návštěvy):
##   * piva: každé jde přes existující coping „drink“ (MentalState: úleva s tolerancí, alkohol v krvi, kocovina)
##     a Substances.on_use (chuť, tolerance, závislost) – nic se nepočítá dvakrát a nic navíc se neodměňuje;
##   * společnost: známí u stolu = společný zážitek (sociální deprivace „shared“, vztah +), anonymní štamgasti
##     jen povrchní kontakt („presence“) – osamělost hospoda nevyléčí;
##   * nealko: kdo má chuť / omezuje, cítí ji (stres) a štamgasti se můžou posmívat; vydržet = mastery a hrdost.
##     Hráčovu volbu hra nepřepíše; neodolat může jen AI, které si nealko vybralo samo;
##   * runda: vztahy s přítomnými, drb „kind“, ale díra v rozpočtu; útrata na sekyru, zákazy, hádka u stolu
##     (jen se zapnutými tématy závislostí) a vyhození.
## Veřejně: „Je v hospodě“ (hospoda je veřejné místo – co se tam stane, smí do drbů). Útrata, chuť a nealko jsou
## soukromé řádky vlastníka. Zásady obsahu: žádné pití jako odměna (úleva klesá s tolerancí, následky běží vždy),
## žádné násilí – hádka je slovní, „vyhození“ je zákaz vstupu.

const Pub := preload("res://scripts/sim/pub.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Career := preload("res://scripts/sim/career.gd")
const Traits := preload("res://scripts/sim/traits.gd")
## Štamgasti z jiných domácností Podviaduktí ((d)/(c) 17. 12. 2026 večer).
const RegHooks := preload("res://scripts/sim/pub_regulars_hooks.gd")

const TICK := 10.0
## Kdy se večer vyhodnocuje splatnost útraty.
const TAB_CHECK_HOUR := 20
const FRIEND_REL := 15.0
const SOCIAL_GAIN := 28.0
const FUN_GAIN := 14.0
const ROUND_REL := 3.0
const FIGHT_REL_HIT := 6.0
const FIGHT_STRESS := 8.0
const JEER_P := 0.35


static func pub_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("pub") if d != null else null


static func is_pub(id: String) -> bool:
	return Pub.ACTION_MODE.has(id)


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _adult(s) -> bool:
	return int(s.romance_profile().get("age", 18)) >= 18


## Síla témat závislostí pro postavu (0 = vypnuto, muted = poloviční přes psy.k()).
static func _k(s) -> float:
	if s == null or not s.has_method("_subs_k"):
		return 0.0
	return clampf(float(s._subs_k()), 0.0, 1.0)


static func _funds(world) -> int:
	var lot = world.get("lot")
	return int(lot.funds) if lot != null else 0


static func _ctx(world, s) -> Dictionary:
	var p = pub_of(world)
	var others := 0
	if p != null:
		others = p.presence.size() - (1 if p.present(String(s.sim_name)) else 0)
	return {"age": int(s.romance_profile().get("age", 18)), "away": s.get("away") == true, "funds": _funds(world),
		"others": others}


static func _live_map(world) -> Dictionary:
	var live := {}
	for x in BillsHooks._live(world):
		live[String(x.sim_name)] = x
	return live


static func _subs(s):
	if s == null or s.get("psy") == null:
		return null
	return s.psy.get("subs")


static func _craving(s) -> float:
	var sb = _subs(s)
	return clampf(float(sb.craving("alcohol")), 0.0, 1.0) if sb != null else 0.0


static func _dependence(s) -> float:
	var sb = _subs(s)
	return clampf(float(sb.dependence("alcohol")), 0.0, 1.0) if sb != null else 0.0


static func _cutting(s, now: float) -> bool:
	var sb = _subs(s)
	return sb != null and bool(sb.cutting_down(now))


static func _habit(s) -> float:
	var sb = _subs(s)
	if sb == null:
		return 0.0
	return clampf(float(sb.habit.get("alcohol", 0.0)), 0.0, 1.0)


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		s.mental.on_stressor("life", amount * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())


static func _rel(a, b) -> float:
	return float(a.relationships.get(String(b.sim_name), 0.0))


static func _bump_rel(a, b, delta: float) -> void:
	var cur := _rel(a, b)
	var nv := clampf(cur + delta, -100.0, 100.0)
	a.relationships[String(b.sim_name)] = nv
	a.note_relationship_change(b, cur, nv)


# ------------------------------------------------------------------ příkaz a příchod

static func command_block(world, s, action_id: String) -> String:
	var p = pub_of(world)
	if p == null or world.get("lot") == null or s == null or not is_pub(action_id):
		return "unknown"
	return p.block(String(s.sim_name), Pub.mode_of(action_id), _now(world), _ctx(world, s))


static func block_text(code: String) -> String:
	return Pub.block_text(code)


## Odchod do hospody (SimAgent._begin_acting u akce s „away“ + „pub“). Vrací {"ok", "reason", "line"}.
static func begin(world, s, action_id: String) -> Dictionary:
	var p = pub_of(world)
	if p == null or world.get("lot") == null or s == null or not is_pub(action_id):
		return {"ok": false, "reason": "unknown"}
	var n := String(s.sim_name)
	var now := _now(world)
	var mode := Pub.mode_of(action_id)
	var ctx := _ctx(world, s)
	var b: String = p.block(n, mode, now, ctx)
	if b != "":
		if s.by_player:
			s.say(s.gendered(Pub.block_text(b)))
		return {"ok": false, "reason": b}
	# Kolik piv: rozhoduje stav při příchodu (chuť, závislost, omezování, štamgast, známí u stolu, peníze).
	var live := _live_map(world)
	var friends := 0
	for m in p.presence.keys():
		var x = live.get(String(m))
		if x != null and x != s and _rel(s, x) >= FRIEND_REL:
			friends += 1
	var planned: int = Pub.drinks_plan({"mode": mode, "craving": _craving(s), "dependence": _dependence(s),
		"cutting": _cutting(s, now), "k": _k(s), "regular": p.regular(n, now), "friends": friends,
		"funds": int(ctx["funds"]), "tab_room": p.tab_room(n), "round_cost": Pub.round_cost(int(ctx["others"])),
		"roll": s.rng.randf()})
	var r: Dictionary = p.begin(n, mode, planned, now, ctx)
	if not bool(r.get("ok", false)):
		return r
	var lines := {"drink": ["Jdu na jedno. Fakt jen na jedno.", "Skočím do hospody.", "Jdu na pivo, potřebuju vypadnout."],
		"sober": ["Jdu do hospody za lidma. Dám si jen kofolu.", "Skočím do hospody, ale pít nebudu."],
		"round": ["Dneska je to na mně, jdu do hospody!", "Jdu do hospody. Dneska platím já."],
		"pay": ["Musím zajít do hospody vyrovnat útratu.", "Jdu hospodskýmu zaplatit, co dlužím."]}
	var opts: Array = lines.get(mode, ["Jdu do hospody."])
	r["line"] = String(opts[s.rng.randi() % opts.size()])
	return r


# ------------------------------------------------------------------ konec návštěvy

static func finished(world, s, act: Dictionary, frac: float, interrupted: bool) -> void:
	var p = pub_of(world)
	var lot = world.get("lot")
	if p == null or lot == null or s == null or not is_pub(String(act.get("id", ""))):
		return
	var n := String(s.sim_name)
	var now := _now(world)
	var mode: String = p.mode_now(n)
	if mode == "":
		return
	var live := _live_map(world)
	# Kdo tam ještě sedí, s tím se návštěva překrývala (párové scény vyhodnotí ten, kdo odchází dřív).
	var mates: Array = []
	var names: Array = p.presence.keys()
	names.sort()
	for m in names:
		var x = live.get(String(m))
		if x != null and x != s and _adult(x) and String(m) != n:
			mates.append(x)
	# Zavíračka (Grok #722/5): hospodský vyhodil všechny – žádná scéna u stolu, jen vypité pivo a cesta domů.
	var closed: bool = p.closing_out.has(n)
	p.closing_out.erase(n)
	# Kdy přišel/přišla (pro štamgasty, kteří tam mezitím seděli); resolve přítomnost maže.
	var since: float = float(p.presence[n]["since"]) if p.presence.has(n) else now
	var ev: Dictionary = p.resolve(n, {"frac": frac if interrupted else 1.0, "now": now})
	if ev.is_empty():
		return
	if mode == "pay":
		_apply_pay(world, s, now)
		s._detail_dirty = true
		BillsHooks._broadcast_lot(world)
		return
	var k := _k(s)
	var drinks := int(ev.get("drinks", 0))
	if not bool(ev.get("counted", false)):
		# Krátká návštěva (odchod nebo zavíračka do 30 % doby): do štamgastství ani společnosti se nepočítá, ale co se
		# vypilo, se zaplatí a projde copingem a Substances (dřív se to tiše zahodilo – pivo zadarmo a bez následků).
		if drinks > 0:
			_pay_and_drink(world, s, p, n, drinks * Pub.BEER_PRICE, drinks, k, now)
		if closed:
			s.say(s.gendered("Sotva jsem si sedl(a), a už zavírali."))
		else:
			s.say(s.gendered("Nakonec jsem tam ani nevydržel(a)."))
		s._detail_dirty = true
		BillsHooks._broadcast_lot(world)
		return
	var regular: bool = p.regular(n, now)
	var by_ai := not bool(s.by_player)
	# Štamgasti z jiných domácností, kteří u stolu během návštěvy seděli (deterministicky podle rozvrhu).
	var regs: Array = RegHooks.present(world, since, now)
	# Nealko: chuť, posměch, hrdost; neodolat může jen AI, které si nealko zvolilo samo.
	if mode == "sober":
		drinks = _sober(world, s, p, mates, by_ai, k, now, regs)
	var cost := drinks * Pub.BEER_PRICE
	if mode == "sober":
		cost += Pub.SOFT_PRICE
	# Runda se na sekyru nedá (audit Gemini 16. 12. #3): platí se jen z rozpočtu a jen do výše, která zbude po
	# vlastní útratě – kdo mezitím přišel navíc a na koho už nezbylo, dostane pivo „od hospodského“ a dluh nevzniká.
	var round_paid := 0
	if mode == "round":
		round_paid = clampi(Pub.round_cost(mates.size()), 0, maxi(int(lot.funds) - cost, 0))
		if round_paid > 0:
			lot.adjust_funds(-round_paid, now, "pub", n.substr(0, 40))
	var paid: Dictionary = p.settle(n, cost, int(lot.funds), now)
	if int(paid["paid"]) > 0:
		lot.adjust_funds(-int(paid["paid"]), now, "pub", n.substr(0, 40))
	_apply_drinks(s, drinks, k, now)
	# Kdo odešel dřív (Grok #722/2), má z večera i méně společnosti a zábavy – podíl strávené doby.
	var share := clampf(frac, 0.0, 1.0) if interrupted and is_finite(frac) else 1.0
	_apply_company(world, s, p, mates, mode, drinks, regular, k, now, share)
	if mode == "round":
		_apply_round(world, s, mates)
	var fought := false
	if drinks > 0 and k > 0.0 and not closed:
		fought = _apply_pair_scenes(world, s, p, mates, drinks, k, now)
	RegHooks.after_visit(world, s, {"mode": mode, "drinks": drinks, "share": share, "closed": closed, "k": k,
		"present": regs, "fight": fought, "now": now})
	if closed:
		s.say("Zavíračka. Hospodskej nás vyhodil na ulici.")
	if int(paid["tabbed"]) > 0:
		s.mood.add_moodlet("hospoda_sekyra", s.gendered("Zase jsem pil(a) na sekyru"), "nesvuj", -3.0, 1440.0)
		s.remember(s.gendered("V hospodě jsem nechal(a) zapsat %s na sekyru." % Pub.kr(int(paid["tabbed"]))))
	s._detail_dirty = true
	BillsHooks._broadcast_lot(world)


## Zaplatit `cost` (rozpočet, zbytek na sekyru) a vypít `drinks` piv (krátká návštěva / zavíračka do 30 % doby).
static func _pay_and_drink(world, s, p, n: String, cost: int, drinks: int, k: float, now: float) -> void:
	var lot = world.get("lot")
	var paid: Dictionary = p.settle(n, cost, int(lot.funds), now)
	if int(paid["paid"]) > 0:
		lot.adjust_funds(-int(paid["paid"]), now, "pub", n.substr(0, 40))
	_apply_drinks(s, drinks, k, now)
	if int(paid["tabbed"]) > 0:
		s.mood.add_moodlet("hospoda_sekyra", s.gendered("Zase jsem pil(a) na sekyru"), "nesvuj", -3.0, 1440.0)
		s.remember(s.gendered("V hospodě jsem nechal(a) zapsat %s na sekyru." % Pub.kr(int(paid["tabbed"]))))


static func _apply_pay(world, s, now: float) -> void:
	var p = pub_of(world)
	var lot = world.get("lot")
	var n := String(s.sim_name)
	var paid: int = p.pay_tab(n, int(lot.funds))
	if paid <= 0:
		s.say(s.gendered("Nakonec jsem neměl(a) z čeho zaplatit."))
		return
	lot.adjust_funds(-paid, now, "pub", n.substr(0, 40))
	if p.tab_of(n) <= 0:
		s.add_joy_moodlet("hospoda_splaceno", "Hospodskýmu už nic nedlužím", "spokojeny", 3.0, 1440.0)
		s.remember(s.gendered("Splatil(a) jsem útratu v hospodě U Viaduktu."))
		s.say("Tak. Jsme si kvit.")
	else:
		s.remember(s.gendered("Splatil(a) jsem v hospodě kus útraty (%s)." % Pub.kr(paid)))
		s.say("Zbytek příště, fakt.")


## Nealko. Vrací počet piv (0, u AI, které neodolalo, 1–2).
static func _sober(world, s, p, mates: Array, by_ai: bool, k: float, now: float, regs: Array = []) -> int:
	var n := String(s.sim_name)
	var crave := _craving(s)
	var dep := _dependence(s)
	var cutting := _cutting(s, now)
	var friends := 0
	for x in mates:
		if _rel(s, x) >= FRIEND_REL:
			friends += 1
	var struggling := k > 0.0 and (maxf(crave, dep) >= 0.2 or cutting)
	if not struggling:
		s.add_joy_moodlet("hospoda_kofola", "Kofola a dobrá společnost", "spokojeny", 2.0, 480.0)
		p.note_sober(n)
		return 0
	# Série nealka (Grok #722/3): čím víc večerů na kofolu za sebou, tím menší stres z chuti a štamgasti si zvykli.
	var ease: float = Pub.sober_ease(p.sober_streak_of(n))
	# Jarka u stolu (štamgastka, šest let nepije): o polovinu menší tah a nikdo se neposmívá.
	var ally: bool = RegHooks.sober_ally(regs)
	if ally:
		ease *= 0.5
		RegHooks.sober_support(world, s, k)
	_stress(s, 6.0 * maxf(crave, dep) * k * ease)
	var jeer: bool = not ally and friends == 0 and s.rng.randf() < JEER_P * ease
	if jeer:
		var by: String = RegHooks.jeer_by(world, s, regs)
		var who := "Tonda" if by == "tonda" else "Štamgast"
		s.mood.add_moodlet("hospoda_posmech", s.gendered("%s: „Co je, abstinente? Pivo tě kousne?“" % who), "nastvany", -3.0 * maxf(k, 0.3), 480.0)
		s.remember(s.gendered("Tonda se mi posmíval, že piju kofolu. Hajzl." if by == "tonda" else "Štamgasti se mi posmívali, že piju kofolu. Hajzlové."))
	if by_ai and s.rng.randf() < Pub.relapse_p({"craving": crave, "dependence": dep, "mastery": float(s.mental.mastery),
			"k": k, "regulars": friends == 0}):
		p.note_relapse(n)
		s.mood.add_moodlet("hospoda_relaps", s.gendered("Chtěl(a) jsem jen kofolu a skončil(a) jsem u piva"), "smutny", -6.0 * k, 2880.0)
		s.remember(s.gendered("Byl(a) jsem v hospodě na nealko. Neudržel(a) jsem to."))
		if s.has_method("inner_trigger"):
			s.inner_trigger("failure", null, 0.4 * k)
		return 1 + (1 if s.rng.randf() < 0.5 else 0)
	var streak: int = p.note_sober(n)
	s.mental.mastery = clampf(float(s.mental.mastery) + 0.02 * k, 0.0, 1.0)
	s.add_joy_moodlet("hospoda_vydrzel", s.gendered("Seděl(a) jsem v hospodě a nepil(a). Zvládl(a) jsem to"), "soustredeny",
		3.0 + 3.0 * k, 1440.0)
	if streak == 1 or streak % 5 == 0:
		s.remember(s.gendered("Byl(a) jsem v hospodě na nealko a vydržel(a) jsem to."))
	if s.has_method("inner_positive"):
		s.inner_positive("hope", null)
	return 0


static func _apply_drinks(s, drinks: int, k: float, now: float) -> void:
	if drinks <= 0:
		return
	var sb = _subs(s)
	for i in drinks:
		s.mental.apply_coping("drink", 1.0, {"now": now, "energy": float(s.needs.values["energy"]),
			"hunger": float(s.needs.values["hunger"]), "day": Pub.day_of(now), "cfg": s.mental_cfg()})
		if sb != null and k > 0.0:
			sb.on_use("alcohol", now, k)
	if drinks >= 4:
		s.mood.add_moodlet("hospoda_prebral", s.gendered("Přebral(a) jsem. Zítra to bude bolet"), "unaveny", -2.0, 600.0)
		if drinks >= 5:
			s.remember(s.gendered("Z hospody jsem se vrátil(a) pěkně namol."))
	s.say("Hej… v pohodě. Jsem v pohodě." if drinks >= 4 else "Bylo to fajn.")


static func _apply_company(world, s, p, mates: Array, mode: String, drinks: int, regular: bool, k: float, now: float,
		share := 1.0) -> void:
	var known := 0
	var witness = null
	for x in mates:
		if _rel(s, x) >= FRIEND_REL or _rel(x, s) >= FRIEND_REL:
			known += 1
			if witness == null:
				witness = x
		# Setkání v hospodě: neutrální až dobrý vztah se trochu zlepší, společný večer.
		if _rel(s, x) > Pub.FIGHT_REL and _rel(x, s) > Pub.FIGHT_REL:
			_bump_rel(s, x, 2.0)
			_bump_rel(x, s, 2.0)
			if s.has_method("socdep_contact"):
				s.socdep_contact("shared", x, 0.8)
			if x.has_method("socdep_contact"):
				x.socdep_contact("shared", s, 0.6)
			x.remember("Potkal(a) jsem %s v hospodě U Viaduktu." % s.first_name())
	# Opilost jde do drbů (Grok #722/4): jeden svědek (přednostně známý), nejvýš jednou za DRINK_GOSSIP_GAP dní,
	# u toho, kdo omezuje, až od THROWOUT_DRINKS piv. Jen se zapnutými tématy – share() i tak filtruje obsah.
	if witness == null and not mates.is_empty():
		witness = mates[0]
	if witness != null and k > 0.0 and world.has_method("gossip_observe") \
			and p.drink_gossip_ok(String(s.sim_name), drinks, _cutting(s, now), now):
		if int(world.gossip_observe(witness, s, "drinking")) > 0:
			p.note_drink_gossip(String(s.sim_name), now)
	s.needs.add("social", SOCIAL_GAIN * (1.0 if known > 0 else 0.6) * share)
	s.needs.add("fun", FUN_GAIN * (0.7 if mode == "sober" else 1.0) * share)
	if known == 0 and s.has_method("socdep_contact"):
		# Anonymní štamgasti: povrchní kontakt. Osamělost hospoda nevyléčí.
		s.socdep_contact("presence", null, 1.0)
	if regular:
		s.add_joy_moodlet("hospoda_stamgast", s.gendered("Hospodský mi nalil, ani jsem nemusel(a) říkat"), "spokojeny", 3.0, 720.0)
	elif known > 0:
		s.add_joy_moodlet("hospoda_spolecnost", "Večer v hospodě se známými", "stastny", 3.0, 720.0)


static func _apply_round(world, s, mates: Array) -> void:
	for x in mates:
		_bump_rel(x, s, ROUND_REL)
		x.add_joy_moodlet("hospoda_runda_" + String(s.name), "%s platil%s rundu" % [s.first_name(), BillsHooks._past_suffix(s)],
			"stastny", 3.0, 480.0)
		if world.has_method("gossip_observe"):
			world.gossip_observe(x, s, "kind")
	s.add_joy_moodlet("hospoda_runda", "Celá hospoda mi připíjela", "stastny", 4.0, 720.0)
	s.remember(s.gendered("Platil(a) jsem v hospodě rundu pro všechny."))


## Hádka u stolu a vyhození. Jen pro páry, kde jsou oba dospělí a oba mají zapnutá témata závislostí.
static func _apply_pair_scenes(world, s, p, mates: Array, drinks: int, k: float, now: float) -> bool:
	for x in mates:
		var kx := _k(x)
		if kx <= 0.0:
			continue
		var dx: int = p.drunk_so_far(String(x.sim_name), now)
		var rel := minf(_rel(s, x), _rel(x, s))
		var pf: float = Pub.fight_p(drinks, dx, rel, minf(k, kx))
		if pf <= 0.0:
			continue
		# (d) Postavy dvou hráčů: hádka je konflikt jako urážka – jen se souhlasem obou (pvp_check, oběma směry).
		if world.has_method("pvp_check") and (String(world.pvp_check(s, x, "insult").get("block", "")) != ""
				or String(world.pvp_check(x, s, "insult").get("block", "")) != ""):
			continue
		if s.rng.randf() >= pf:
			continue
		p.note_fight()
		_bump_rel(s, x, -FIGHT_REL_HIT)
		_bump_rel(x, s, -FIGHT_REL_HIT)
		_stress(s, FIGHT_STRESS * k)
		_stress(x, FIGHT_STRESS * kx)
		s.say("Drž hubu, ty debile! Celej život mi jenom sereš do věcí!")
		x.say("Ty mě budeš poučovat? Ty? Ožrale jeden!")
		s.remember(s.gendered("V hospodě jsem se pohádal(a) s %s. Před celou hospodou." % x.first_name()))
		x.remember(x.gendered("V hospodě jsem se pohádal(a) s %s. Před celou hospodou." % s.first_name()))
		s.mood.add_moodlet("hospoda_hadka", "Hádka u stolu", "nastvany", -6.0, 1440.0)
		x.mood.add_moodlet("hospoda_hadka", "Hádka u stolu", "nastvany", -6.0, 1440.0)
		# Třetí, kdo u toho seděl, to roznese (drb o hádce se týká obou).
		if world.has_method("gossip_observe"):
			for w in mates:
				if w != x:
					world.gossip_observe(w, s, "fight", 1.0, x)
		for pair in [[s, drinks], [x, dx]]:
			if int(pair[1]) >= Pub.THROWOUT_DRINKS:
				var who = pair[0]
				p.ban(String(who.sim_name), "fight", now, Pub.BAN_FIGHT_DAYS)
				who.mood.add_moodlet("hospoda_vyhozen", who.gendered("Vyhodili mě z hospody. Ostuda"), "smutny", -8.0, 2880.0)
				who.remember(who.gendered("Hospodský mě vyhodil a pár dní tam nesmím. Moc si z toho nepamatuju."))
				if who.has_method("inner_trigger"):
					who.inner_trigger("failure", null, 0.4)
		x._detail_dirty = true
		# Jedna scéna za odchod (audit Gemini 16. 12. #4): opilý odcházející nerozpoutá hádku s celou hospodou.
		return true
	return false


# ------------------------------------------------------------------ periodický krok

## Úklid přítomnosti (návštěva bez probíhající akce = nedoběhla) a večerní kontrola splatnosti útraty.
static func tick(world) -> void:
	var p = pub_of(world)
	if p == null or (p.presence.is_empty() and p.recs.is_empty()):
		return
	var now := _now(world)
	var last := float(p.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	p.set_meta("tick_t", now)
	var live := _live_map(world)
	# Zavíračka (Grok #722/5): kdo ještě sedí uvnitř, jde domů. Akce končí jako přerušená (piva podle vypitého
	# podílu), finished pozná důvod přes closing_out a nespustí žádnou scénu u stolu.
	for n in p.closing_names(now):
		var xc = live.get(String(n))
		if xc != null and is_pub(String(xc.current_action.get("id", ""))) and xc.get("away") == true and xc.has_method("_finish"):
			p.closing_out[String(n)] = true
			xc._interrupt_reason = "closing"
			xc._finish(true)
			p.closing_out.erase(String(n))
	for n in p.recs.keys():
		var r: Dictionary = p.recs[n]
		if not bool(r["in_visit"]):
			continue
		var x = live.get(String(n))
		if x == null or not is_pub(String(x.current_action.get("id", ""))) or x.get("away") != true:
			p.resolve(String(n), {"frac": 0.0, "now": now})
	for n in p.presence.keys():
		if not bool(p.rec(String(n)).get("in_visit", false)):
			p.leave(String(n))
	var day := Pub.day_of(now)
	if int(p.get_meta("tab_day", -1000000)) == day or Pub.hour_of(now) < TAB_CHECK_HOUR:
		return
	p.set_meta("tab_day", day)
	# Štamgasti: Mirkovy půjčky (vrácení / odpis), úklid řečí Podviaduktí.
	RegHooks.day_tick(world)
	for n in p.day_tick(now):
		var x2 = live.get(String(n))
		if x2 == null:
			continue
		x2.mood.add_moodlet("hospoda_zakaz", x2.gendered("Hospodský mi kvůli dluhu zakázal chodit"), "smutny", -5.0, 2880.0)
		x2.remember(x2.gendered("V hospodě U Viaduktu mám zákaz, dokud nesplatím útratu (%s)." % Pub.kr(p.tab_of(String(n)))))
		x2._detail_dirty = true


# ------------------------------------------------------------------ AI a HUD

static func ai_choice(world, s) -> String:
	var p = pub_of(world)
	var lot = world.get("lot")
	if p == null or lot == null or s == null or s.get("away") == true or not _adult(s):
		return ""
	var now := _now(world)
	var hr := Pub.hour_of(now)
	# Rychlá cesta: mimo večerní okno se nic nepočítá ani netáhne hod.
	if hr < int(Pub.AI_WINDOW[0]) or hr >= int(Pub.AI_WINDOW[1]):
		return ""
	var n := String(s.sim_name)
	var d = world.get("dynamics")
	var c = d.get("career") if d != null else null
	var shift_today := false
	if c != null and c.has_job(n):
		var day: int = Pub.day_of(now)
		var tr := String(c.record(n).get("track", ""))
		shift_today = Career.is_workday(tr, day) and not c.worked_today(n, day) and not c.sick_today(n, day)
	var social := float(s.needs.values.get("social", 70.0))
	var ctx := _ctx(world, s)
	var inp := {"hour": hr, "lonely": clampf(1.0 - social / 100.0, 0.0, 1.0), "stress": clampf(float(s.mental.stress) / 100.0, 0.0, 1.0),
		"habit": _habit(s) * _k(s), "craving": _craving(s) * _k(s), "cutting": _cutting(s, now), "shift_today": shift_today,
		"rich": int(ctx["funds"]) >= 4 * Pub.round_cost(int(ctx["others"])),
		"generous": clampf(float(s.infidelity_profile("").get("impulsive", 0.0)), 0.0, 1.0),
		"liked_regular": RegHooks.liked_present(world, s),
		"rng": s.rng}
	var mode: String = p.ai_pub(n, inp, now, ctx)
	match mode:
		"drink":
			return "pub_visit"
		"sober":
			return "pub_visit_sober"
		"round":
			return "pub_round"
	return ""


## Veřejně známé zákazy ostatních (Grok #722/1): „X má zákaz v hospodě U Viaduktu“ – bez výše útraty a bez důvodu.
static func public_lines(world, viewer) -> PackedStringArray:
	var p = pub_of(world)
	var out := PackedStringArray()
	if p == null or viewer == null:
		return out
	var now := _now(world)
	var live := _live_map(world)
	var names: Array = live.keys()
	names.sort()
	for nm in names:
		var x = live[nm]
		if x == viewer:
			continue
		var line: String = p.public_ban_line(String(nm), x.first_name(), now)
		if line != "":
			out.append(line)
	out.append_array(RegHooks.public_lines(world, viewer))
	return out


static func private_lines(world, s) -> PackedStringArray:
	var p = pub_of(world)
	var out := PackedStringArray()
	if p == null or s == null:
		return out
	for line in p.private_lines(String(s.sim_name), _now(world)):
		out.append(s.gendered(line))
	out.append_array(RegHooks.private_lines(world, s))
	return out
