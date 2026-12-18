extends RefCounted
## TerritoryHooks ((a) 12. 12. 2026) – adaptér mezi Territory (data v HouseholdDynamics.territory) a světem.
## Jen autorita (offline / server). Volá:
##   * HouseholdDynamics.tick → TerritoryHooks.tick: kdo co používá, tomu roste zvyk; zvyky pomalu vyhasínají,
##   * main.territory_action_started (ze SimAgent._begin_acting): uléhání do postele → vniknutí / objevení /
##     vytlačení z vlastní postele, noci na gauči,
##   * UtilityPlanner (přes SimAgent.territory_object_weight): AI dává přednost svým věcem,
##   * SimAgent._act (spánek): cizí postel spí hůř,
##   * SimAgent._build_detail: soukromý řádek vlastníkovi.
## Reakce na vniknutí jde přes HouseholdDynamics.apply_friction (téma „territory“) – stejné cooldowny, denní
## útlum a dopady (stres, zášť, moodlet, stížnost při příštím rozhovoru) jako ostatní třenice v domácnosti.

const Territory := preload("res://scripts/sim/territory.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const Places := preload("res://scripts/world/places.gd")

## Šance, že to majitele naštve (před povahou, útlumem, omluvou a vztahem).
const REACT_P := {"witnessed": 0.8, "discovered": 0.6, "displaced": 0.9}
## Neměl/a kam jinam (vyčerpání, vlastní postel obsazená, žádná volná) → spíš pochopení.
const EXCUSE_MULT := 0.35
const CLOSE_REL := 60.0
const CLOSE_MULT := 0.6
const GRUDGE_AT := 20.0
const GRUDGE_MULT := 1.3
const SEE_DIST := 4.0
const ENERGY_CRITICAL := 12.0
const ROOTLESS_MOOD := -4.0
const ROOTLESS_MINUTES := 720.0


static func _terr(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("territory") if d != null else null


## Callable(jméno) -> jméno partnera/ky ("" = nikdo) z Romance domácnosti.
static func partner_fn(world) -> Callable:
	var d = world.get("dynamics") if world != null and is_instance_valid(world) else null
	var ro = d.get("romance") if d != null else null
	if ro == null:
		return func(_n: String) -> String: return ""
	return func(n: String) -> String: return String(ro.partner_of(n))


static func _sim_by_name(world, n: String):
	for s in world.sims:
		if is_instance_valid(s) and String(s.sim_name) == n:
			return s
	return null


static func _lying(u) -> bool:
	return is_instance_valid(u) and u.get("state") != null and u.has_method("command") \
		and int(u.state) == 2 and Territory.LIE_IDS.has(String(u.current_action.get("id", "")))


## Krok domácnosti: vyhasínání, pak zvyk z používání (v tomto pořadí – čerstvý zvyk se neprořízne).
static func tick(terr, sims: Array, minutes: float) -> void:
	terr.decay(minutes)
	for s in sims:
		if s.state != 2 or s.away:  # SimAgent.State.ACTING
			continue
		var obj = s.get("target")
		if obj == null or not is_instance_valid(obj) or obj.get("object_tag") == null:
			continue
		if String(s.current_action.get("posture", "stand")) == "stand":
			continue  # u gauče jen postávat není „moje místo“
		var key := Territory.object_key(obj)
		if key != "":
			terr.use(String(s.sim_name), key, minutes)


## Váha předmětu pro AI (1,0 = beze změny).
static func object_weight(world, s, obj, critical: bool) -> float:
	var terr = _terr(world)
	if terr == null:
		return 1.0
	var key := Territory.object_key(obj)
	if key == "":
		return 1.0
	return terr.object_weight(String(s.sim_name), key, partner_fn(world), critical)


## Násobič kvality spánku na předmětu (1,0 = beze změny).
static func sleep_mult(world, s, obj) -> float:
	var terr = _terr(world)
	if terr == null:
		return 1.0
	var key := Territory.object_key(obj)
	return 1.0 if key == "" else terr.sleep_mult(String(s.sim_name), key, partner_fn(world))


static func _object_for(world, key: String):
	for o in world.get_smart_objects():
		if is_instance_valid(o) and Territory.object_key(o) == key:
			return o
	return null


## Je k dispozici jiná postel stejného druhu, která je moje nebo ničí (a volná)?
static func _free_alternative(world, s, obj, terr, pf: Callable) -> bool:
	var tag := String(obj.object_tag)
	for o in world.get_smart_objects():
		if o == obj or not is_instance_valid(o) or String(o.object_tag) != tag or not o.is_available(s):
			continue
		var k := Territory.object_key(o)
		var ow: Array = terr.owners(k, pf)
		if ow.is_empty() or ow.has(String(s.sim_name)):
			return true
	return false


static func _can_see(owner, intruder) -> bool:
	if owner == null or not is_instance_valid(owner) or bool(owner.away) or owner._is_sleeping():
		return false
	var w = owner.get("world")
	if w != null and is_instance_valid(w) and w.has_method("place_key"):
		var a := String(w.place_key(owner.global_position))
		if a != "" and a == String(w.place_key(intruder.global_position)):
			return true
	return owner.global_position.distance_to(intruder.global_position) <= SEE_DIST


## SimAgent začal činnost. Vrací kód (pro testy): "" / "rough" / "rootless" / "own" / "discovered" /
## "witnessed" / "displaced" / "unseen" / "excused" / "shrug" (kombinace odděleny čárkou).
static func on_action_started(world, s, action: Dictionary, obj) -> String:
	var terr = _terr(world)
	if terr == null:
		return ""
	var id := String(action.get("id", ""))
	var name := String(s.sim_name)
	var t := float(world.clock.total_minutes)
	var day := int(world.clock.get_day())
	var pf := partner_fn(world)
	if Territory.ROUGH_IDS.has(id):
		terr.note_night(name, day, true)
		if terr.rootless(name, day, pf):
			terr.stats["rootless"] = int(terr.stats["rootless"]) + 1
			s.mood.add_moodlet("bez_postele", "Nemám tu ani vlastní postel", "smutny", ROOTLESS_MOOD, ROOTLESS_MINUTES)
			s.remember("Zase spím, kde se dá. Nemám tu ani vlastní postel.")
			return "rootless"
		return "rough"
	if not Territory.LIE_IDS.has(id) or obj == null or not is_instance_valid(obj):
		return ""
	var key := Territory.object_key(obj)
	if key == "" or not bool(Territory.TAGS[Territory.tag_of(key)]["intrude"]):
		return ""
	if id == "sleep":
		terr.note_night(name, day, false)
	var codes: PackedStringArray = []
	# 1) Majitel/ka uléhá do svého: pozná, kdo mu/jí tu ležel, a uvidí, kdo tu leží teď.
	if terr.is_owner(name, key, pf):
		codes.append("own")
		var found: Array = terr.take_discoveries(name, key, t)
		if not found.is_empty():
			var r: Dictionary = found.back()
			var intr = _sim_by_name(world, String(r["intruder"]))
			if intr != null and intr != s:
				codes.append(react(world, s, intr, "discovered", bool(r["excuse"]), t))
		for u in obj.users:
			if u != s and _lying(u) and String(pf.call(name)) != String(u.sim_name) and not terr.is_owner(String(u.sim_name), key, pf):
				codes.append(react(world, s, u, "witnessed", false, t))
		return ",".join(codes)
	# 2) Lehá si jinam. Není to proto, že vlastní postel někdo zabral?
	var displaced_by = null
	var own_key := ""
	for k in terr.owned_by(name, pf, Territory.tag_of(key)):
		var mine = _object_for(world, k)
		if mine == null:
			continue
		for u in mine.users:
			if u != s and _lying(u) and String(pf.call(name)) != String(u.sim_name) and not terr.is_owner(String(u.sim_name), k, pf):
				displaced_by = u
				own_key = k
				break
		if displaced_by != null:
			break
	var energy := float(s.needs.values.get("energy", 100.0))
	var excuse: bool = energy < ENERGY_CRITICAL or displaced_by != null or not _free_alternative(world, s, obj, terr, pf)
	if displaced_by != null:
		terr.resolve_witnessed(name, String(displaced_by.sim_name), own_key)
		terr.stats["displaced"] = int(terr.stats["displaced"]) + 1
		codes.append(react(world, s, displaced_by, "displaced", false, t))
	# 3) Vniknutí do cizí postele.
	var hit: Array = terr.on_intrusion(name, key, t, pf, excuse)
	for owner_name in hit:
		var o = _sim_by_name(world, String(owner_name))
		if o == null:
			continue
		if _can_see(o, s):
			terr.resolve_witnessed(String(owner_name), name, key)
			codes.append(react(world, o, s, "witnessed", excuse, t))
		else:
			codes.append("unseen")
	return ",".join(codes)


## Majitel/ka `owner` reaguje na to, že `intruder` ležel/a v jeho/její posteli. Vrací kód výsledku.
static func react(world, owner, intruder, how: String, excuse: bool, t: float) -> String:
	var dyn = world.dynamics
	var terr = dyn.territory
	if not dyn.can_friction(owner, intruder, "territory", t):
		terr.stats["shrugged"] = int(terr.stats["shrugged"]) + 1
		return "shrug"
	var p := float(REACT_P.get(how, 0.6)) * float(dyn.irritability(owner)) * float(dyn.friction_weight(owner, t))
	if excuse:
		p *= EXCUSE_MULT
	if float(owner.relationships.get(intruder.sim_name, 0.0)) >= CLOSE_REL:
		p *= CLOSE_MULT
	if float(owner.ledger.grudge(intruder.sim_name)) >= GRUDGE_AT:
		p *= GRUDGE_MULT
	p = clampf(p, 0.0, 0.95)
	if owner.rng.randf() >= p:
		var k := "excused" if excuse else "shrugged"
		terr.stats[k] = int(terr.stats[k]) + 1
		return "excused" if excuse else "shrug"
	dyn.apply_friction(owner, intruder, "territory", t)
	terr.stats[how] = int(terr.stats[how]) + 1
	var txt := ""
	if how == "discovered":
		txt = String(intruder.gendered("%s mi ležel(a) v posteli. Poznám to.")) % intruder.first_name()
	else:
		txt = String(intruder.gendered("%s mi vlezl(a) do postele.")) % intruder.first_name()
		owner.say(ActionLibrary.random_line("territory_claim", owner.rng), intruder)
		# „Vyjel(a)“ se týká majitele/ky → tvar podle jeho/jejího rodu.
		intruder.mood.add_moodlet("vyhozen_" + String(owner.name),
			String(owner.gendered("%s na mě vyjel(a) kvůli posteli")) % owner.first_name(), "nesvuj", -3.0, 120.0)
	owner.remember(txt)
	terr.note_complaint(String(owner.sim_name), txt, t)
	owner._detail_dirty = true
	return how


## Soukromý řádek pro vlastníka (HUD / net_detail), "" = nic.
static func private_line(world, s) -> String:
	var terr = _terr(world)
	if terr == null:
		return ""
	var where := func(key: String) -> String:
		var o = _object_for(world, key)
		if o == null or not world.has_method("place_key"):
			return ""
		return String(Places.label(String(world.place_key(o.global_position))))
	return String(terr.private_line(String(s.sim_name), partner_fn(world), where, float(world.clock.total_minutes),
		int(world.clock.get_day())))
