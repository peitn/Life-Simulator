extends RefCounted
## SeenStruggleHooks – adaptér mezi SeenStruggle (čistá data v HouseholdDynamics.seen) a světem ((a), 10. 12. 2026).
## Jen autorita (offline / server).
##
## Každých TICK herních minut:
##   * subjekt se skleslostí (Depression.burden nad prahem) ukazuje CHOVÁNÍ: přes den v posteli, zanedbaná hygiena,
##     pláč, stažení se od lidí, sklíčený výraz (emoce Skleslost). Maskování ho z části skryje (pláč ne úplně).
##   * dospělí, kteří jsou vzhůru, doma a do WITNESS_DIST, si to „všímají“ (SeenStruggle.observe).
##   * kdo si všiml (a nereagoval poslední dva dny – SeenStruggle.REACT_COOLDOWN), zareaguje: opora / opora odbytá subjektem / odsouzení / vyhnutí.
##     Nejvýš jedna reakce na subjekt za krok. Postava JINÉHO hráče (MP) ani postava zaměstnaná hráčovým příkazem
##     za sebe AI nereaguje – jen si všímá (soukromý řádek). Přijetí / odbytí opory je mimovolná reakce subjektu
##     (jako přijetí pomoci při panické atace) – rozhodne hod podle vztahu, maskování a hloubky skleslosti.
##   * maskování něco stojí: když je subjekt mezi lidmi a hraje, že je v pohodě, roste stres a ubývá energie.
## Denně: maskování pozvolna odeznívá.
## Nastavení „Duševní zdraví“ (psy.k subjektu): vypnuto (k = 0) → modul pro subjekt neběží vůbec (nic se nevidí,
## nikdo nereaguje, maskování nic nestojí); ztlumeně → bez nového odsouzení, dopady × k.
## Soukromí: subjekt vidí slovně, kdo z domu si čeho všiml; pozorovatel jen „X je poslední dobou na dně“.
## Žádná čísla, žádná diagnóza – okolí vidí chování, ne nemoc.

const SeenStruggle := preload("res://scripts/sim/seen_struggle.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")

const TICK := 10.0
const WITNESS_DIST := 12.0
## „Přes den v posteli“: spánek mezi těmito hodinami.
const DAY_BED_FROM := 10
const DAY_BED_TO := 18
const DAY_BED_ACTIONS := ["nap", "sleep_sofa", "sleep_floor"]

## Repliky. Jen pohlaví MLUVČÍHO (s.gendered) – nic se neskloňuje podle posluchače. Sprostá mluva patří k tónu hry.
const LINES := {
	"support": ["Hele, vidím, že to teď máš těžký. Nemusíš nic vysvětlovat.",
		"Udělal(a) jsem ti čaj. Jsem vedle, kdyby něco.",
		"Nechceš se se mnou jen tak projít? Nemusíme mluvit.",
		"Nemusíš to se mnou řešit. Ale jsem tady."],
	"accept": ["Jo… díky. Tohle jsem potřeboval(a).", "Díky. Fakt.", "…Dobře. Půjdu."],
	"brush": ["Dobrý. Nic mi není.", "To nic, jen toho mám teď moc.", "V pohodě. Fakt."],
	"dismiss": ["Seber se, kurva. Takhle to dál nejde.",
		"Depka? Mně taky není do skoku, a makám.",
		"Tohle není nemoc, to je lenost.",
		"Zase celej den v posteli? To si děláš prdel.",
		"Ostatní taky maj problémy a nefňukaj."],
}


static func seen_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("seen") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _age(s) -> int:
	return int(s.romance_profile().get("age", 18))


## Síla tématu pro subjekt: 0 = vypnuto (modul neběží), 0,5 ztlumeně, 1 plně.
static func _k(s) -> float:
	if s == null or not s.content_allowed("mental_health") or s.get("psy") == null:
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


## Pozorovatel je postava JINÉHO hráče (MP) → AI za něj nereaguje.
static func _player_owned(world, s, x) -> bool:
	var ox := _owner(world, x)
	return ox != 0 and ox != _owner(world, s)


static func _busy_by_player(x) -> bool:
	return bool(x.get("by_player")) and int(x.get("state")) != 0   # State.IDLE = 0


## Vstupy pro viditelné znaky subjektu (jen to, co jde vidět zvenku; burden slouží jen jako brána příčiny).
static func sign_inputs(world, s) -> Dictionary:
	var hour := int(world.clock.get_hour())
	var aid := String(s.current_action.get("id", "")) if s.get("current_action") is Dictionary else ""
	var lying: bool = s._is_sleeping() or aid in DAY_BED_ACTIONS
	var day_bed: bool = lying and hour >= DAY_BED_FROM and hour < DAY_BED_TO
	var social := float(s.needs.values.get("social", 70.0)) if s.get("needs") != null else 70.0
	var dep = s.mental.dep
	return {"burden": float(dep.burden), "day_bed": day_bed,
		"hygiene": float(s.needs.values.get("hygiene", 100.0)) if s.get("needs") != null else 100.0,
		"crying": bool(s.get("_crying_last")), "withdrawn": social < 30.0 and float(dep.isolation) > 360.0,
		"downcast": s.get("mood") != null and String(s.mood.emotion) == "sklesly"}


## Vlastní zkušenost pozorovatele se skleslostí (0..1): prožitá epizoda, stopa po ní, nebo teď sám/sama na dně.
static func own_experience(x) -> float:
	if x.get("mental") == null or x.mental.get("dep") == null:
		return 0.0
	var dep = x.mental.dep
	return clampf(0.6 * minf(float(dep.episode_count), 1.0) + 2.0 * float(dep.scar) + maxf(float(dep.burden) - 0.3, 0.0), 0.0, 1.0)


static func reaction_inputs(x, s, muted: bool) -> Dictionary:
	var care := 0.5
	if x.get("psy") != null and x.psy.get("worldview") != null and x.psy.worldview.active():
		care = float(x.psy.worldview.value("care"))
	return {"rel": float(x.relationships.get(String(s.sim_name), 0.0)),
		"stigma": clampf(float(Traits.sum_param(x.trait_profile, "stigma")), 0.0, 1.0), "care": care,
		"stress": float(x.mental.stress), "own": own_experience(x), "muted": muted}


static func _rel(a, b, delta: float) -> void:
	var cur := float(a.relationships.get(String(b.sim_name), 0.0))
	var nv := clampf(cur + delta, -100.0, 100.0)
	a.relationships[String(b.sim_name)] = nv
	a.note_relationship_change(b, cur, nv)
	a._detail_dirty = true


# ------------------------------------------------------------------ krok

static func tick(world) -> void:
	var sc = seen_of(world)
	if sc == null:
		return
	var now := _now(world)
	var last := float(sc.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	var dm := clampf(now - last, 0.0, 1440.0) if last > -1.0e11 else 0.0
	sc.set_meta("tick_t", now)
	var live: Array = BillsHooks._live(world)
	live.sort_custom(func(a, b): return String(a.sim_name) < String(b.sim_name))
	if dm > 0.0:
		for s in live:
			_subject_step(world, sc, s, live, dm, now)
	var day := int(floor(now / SeenStruggle.DAY))
	if int(sc.get_meta("day", -1)) != day:
		var first := int(sc.get_meta("day", -1)) < 0
		sc.set_meta("day", day)
		if not first:
			sc.daily()
			var names: Array = []
			for s in live:
				names.append(String(s.sim_name))
			if not names.is_empty():
				sc.retain(names)


static func _subject_step(world, sc, s, live: Array, dm: float, now: float) -> void:
	var sn := String(s.sim_name)
	var k := _k(s)
	if k <= 0.0 or _age(s) < 18 or s.get("away") == true:
		sc.fade(sn, dm)
		return
	var vis: float = SeenStruggle.visible(SeenStruggle.raw_signs(sign_inputs(world, s)), sc.mask_of(sn))
	# Co pozorovatelé viděli dřív, pozvolna vyprchává (i u těch, kdo teď nejsou poblíž); přítomní pak přičtou nové.
	sc.fade(sn, dm)
	var company := 0
	var reacted := false
	for x in live:
		if x == s or _age(x) < 18 or x.get("away") == true or x._is_sleeping():
			continue
		if x.global_position.distance_squared_to(s.global_position) > WITNESS_DIST * WITNESS_DIST:
			continue
		company += 1
		sc.observe(String(x.sim_name), sn, vis, dm)
		if reacted or not sc.ready_to_react(String(x.sim_name), sn, now):
			continue
		if _player_owned(world, s, x) or _busy_by_player(x) or bool(x.mental.get("panic_active")):
			continue
		var ev: Dictionary = sc.react(String(x.sim_name), sn, reaction_inputs(x, s, k < 1.0),
			{"rel": float(s.relationships.get(String(x.sim_name), 0.0)), "burden": float(s.mental.dep.burden)}, now)
		if not ev.is_empty():
			apply_reaction(world, s, x, String(ev["kind"]), now)
			reacted = true
	_mask_strain(sc, s, company, k, dm)


## Maskování mezi lidmi stojí sílu: stres, energie, nepříjemný pocit. Bez společnosti nic.
static func _mask_strain(sc, s, company: int, k: float, dm: float) -> void:
	var m: float = sc.mask_of(String(s.sim_name))
	if m < SeenStruggle.MASK_STRAIN_AT or company <= 0 or k <= 0.0 or s._is_sleeping():
		return
	BillsHooks._bad(s, "maskovani", "Doma hraju, že jsem v pohodě", "nesvuj", -(2.0 + 3.0 * m) * k, 60.0)
	BillsHooks._stress(s, 0.12 * m * k * dm / 60.0)
	if s.get("needs") != null:
		s.needs.add("energy", -0.6 * m * k * dm / 60.0)


# ------------------------------------------------------------------ dopady

## Dopady reakce pozorovatele `x` na subjekt `s` (kind: support / brushed / dismiss / avoid).
static func apply_reaction(world, s, x, kind: String, now: float) -> void:
	var k := _k(s)
	var cfg: Dictionary = s.mental_cfg()
	var xn := String(x.first_name())
	match kind:
		"support":
			x.say(line("support", x, x.rng), s)
			s.say(line("accept", s, s.rng), x)
			if k > 0.0:
				s.mental.receive_support(float(x.relationships.get(String(s.sim_name), 0.0)), 0.7 * k, now)
				s.mental.dep.on_connection(0.6, now)
				s.inner_positive("warm", x)
			s.add_joy_moodlet("vsiml_si_" + String(x.name), s.gendered("%s si všiml%s, že mi není dobře, a zůstal%s" %
				[xn, String(x.gendered("(a)")), String(x.gendered("(a)"))]), "spokojeny", 6.0 * maxf(k, 0.5), 720.0)
			s.socdep_contact("support", x)
			s.ledger.record_trust(String(x.sim_name), "support", 5.0)
			s.remember_social(x, "support", 0.6)
			_rel(s, x, 3.0)
			_rel(x, s, 2.0)
			x.emotions.impulse("comforted_other", String(s.sim_name), 0.5)
			s.remember(s.gendered("%s si všiml%s, že je mi zle. Neptal%s se proč, jen tu byl%s." %
				[xn, String(x.gendered("(a)")), String(x.gendered("(a)")), String(x.gendered("(a)"))]))
			x.remember(x.gendered("%s je na tom poslední dobou špatně. Zkusil(a) jsem tam pro to být." % String(s.first_name())))
		"brushed":
			x.say(line("support", x, x.rng), s)
			s.say(line("brush", s, s.rng), x)
			s.add_joy_moodlet("zeptal_se_" + String(x.name), "Aspoň se někdo zeptal", "spokojeny", 2.0, 360.0)
			s.socdep_contact("talk", x, 0.4)
			BillsHooks._bad(x, "odbyl_me_" + String(s.name), "%s tvrdí, že je v pohodě. Nevěřím tomu" % String(s.first_name()),
				"nesvuj", -1.0, 360.0)
			s.remember(s.gendered("%s se ptal%s, jestli jsem v pohodě. Řekl(a) jsem, že jo." % [xn, String(x.gendered("(a)"))]))
		"dismiss":
			x.say(line("dismiss", x, x.rng), s)
			s.mood.add_moodlet("odbyti_" + String(x.name), s.gendered("%s mi řekl%s, ať se seberu" % [xn, String(x.gendered("(a)"))]),
				"smutny", -(5.0 + 7.0 * k), 1440.0)
			if k > 0.0:
				s.mental.on_stressor("stigma", 8.0 * k, cfg)
				s.mental.add_thought("dismissed_low", now, {}, cfg)
				s.mental.dep.on_event(0.015 * k, cfg)
				s.inner_trigger("failure", x, 0.3 * k)
			_rel(s, x, -5.0)
			_rel(x, s, -1.0)
			s.ledger.on_hurt_by(String(x.sim_name), 8.0, now)
			x.ledger.on_hurt_other(String(s.sim_name), 2.0)   # často si ani neuvědomí, jak to ublížilo
			s.remember_social(x, "humiliation", 0.5, "self", s.interpret_intent(0.3))
			s.remember(s.gendered("%s mi řekl%s, ať se seberu. Příště radši budu dělat, že je všechno dobrý." %
				[xn, String(x.gendered("(a)"))]))
			x.remember(x.gendered("Řekl(a) jsem %s, ať se sebere. Někdo to říct musel." % String(s.first_name())))
		"avoid":
			BillsHooks._bad(s, "nikdo_nic", "Všichni dělají, že nic nevidí", "smutny", -2.0 * maxf(k, 0.5), 720.0)
			x.remember(x.gendered("Vidím, že %s je na dně. Nevím, co říct, tak radši nic." % String(s.first_name())))
	s._detail_dirty = true
	x._detail_dirty = true


# ------------------------------------------------------------------ HUD

const PRIVATE_TEXT := {
	"support": "%s si všiml%s a zůstal%s se mnou",
	"brushed": "%s se ptal%s – řekl(a) jsem, že nic",
	"dismiss": "%s mi řekl%s, ať se seberu",
	"avoid": "%s dělá, že nic nevidí",
}


## Soukromé řádky vlastníka postavy `s` (slovy, bez čísel a diagnóz).
static func private_lines(world, s) -> PackedStringArray:
	var out := PackedStringArray()
	var sc = seen_of(world)
	if sc == null or s == null or _k(s) <= 0.0:
		return out
	var now := _now(world)
	var sn := String(s.sim_name)
	var bits: PackedStringArray = []
	for e in sc.recent_about(sn, now):
		var x = BillsHooks._sim_by_name(world, String(e[0]))
		if x == null:
			continue
		var tpl := String(PRIVATE_TEXT.get(String(e[1]), ""))
		var g := String(x.gendered("(a)"))
		var txt := ""
		match String(e[1]):
			"support":
				txt = tpl % [String(x.first_name()), g, g]
			"brushed", "dismiss":
				txt = String(s.gendered(tpl % [String(x.first_name()), g]))
			_:
				txt = tpl % String(x.first_name())
		bits.append(txt)
	if not bits.is_empty():
		out.append("Doma vidí, že mi není dobře: " + "; ".join(bits))
	if sc.mask_of(sn) >= SeenStruggle.MASK_STRAIN_AT:
		out.append("Před ostatními hraju, že jsem v pohodě – stojí to sílu")
	var noticed: Array = sc.noticed_by(sn)
	var names: PackedStringArray = []
	for o in noticed:
		var y = BillsHooks._sim_by_name(world, String(o))
		if y != null and _k(y) > 0.0:
			names.append(String(y.first_name()))
	if not names.is_empty():
		out.append("Poslední dobou je na dně: " + ", ".join(names))
	return out
