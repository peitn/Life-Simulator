extends RefCounted
## DisclosureHooks – adaptér mezi Disclosure (čistá data v HouseholdDynamics) a světem ((c), 8. 12. 2026).
## Jen autorita (offline / server).
##
## Coming out (akce „come_out“, cíl = postava; hráč kdykoli, AI nejvýš jednou za 3 dny, když doma skrývá
## něco před blízkým člověkem a nečeká od něj odmítnutí):
##   * přijetí: radost a úleva, opora (MentalState.receive_support), vztah oběma nahoru, důvěra; skrývání mizí,
##   * „potřebuju čas“: nejistota; za 2–10 dní se většinou usadí v přijetí (pak radost), jinak v odmítnutí,
##   * odmítnutí: skutečné odmítnutí (RejectionResponse, vnitřní hlas), vztah dolů, zranění důvěry – může
##     časem změknout (nové zvážení po 14–40 dnech, nejvýš 4×; někdo se nezmění),
##   * postava jiného hráče v MP: jen „vyslechne“ – AI za druhého hráče nepřijímá ani neodmítá.
## Vyzrazení: kdo ví (a subjekt nežije otevřeně), může to doma říct dál – víc při nízké loajalitě, slabém vztahu
## a vlastním odmítnutí. Pro subjekt je to zrada (vztah, zášť, důvěra, „trust_breach“ v sociální paměti).
## Skrývání: mírná zátěž (moodlet, stres) jen když doma žijí blízcí (vztah ≥ 30), kteří nevědí.
## Psychické dopady × psy.k (ztlumená témata slabší, vypnutá žádné); vztahy a vzpomínky platí vždy.
## Soukromí: veřejně jen „Svěřuje se: X“ a obecné repliky (bez fasety); graf a reakce jen v soukromých HUD řádcích.
## Nastavení „Předsudky kvůli identitě“ (GameSettings.prejudice na autoritě – v MP rozhoduje server): full / muted /
## off – viz Disclosure. Tady navíc: zátěž skrývání × STRAIN_SCALE, v „off“ se nic nevyzrazuje a nevyřešená
## „potřebuju čas“ / odmítnutí se při nejbližším denním kroku usadí v přijetí (postava za subjektem přijde).

const Disclosure := preload("res://scripts/sim/disclosure.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")

const TICK := 10.0
const CLOSE_REL := 30.0
## AI: s kým to zvažuje (vztah subjektu k posluchači) a nejvyšší odhad odmítnutí, kdy to ještě riskne.
const AI_REL := 40.0
const AI_MAX_FEAR := 0.25
## Zátěž skrývání podle režimu předsudků (kolik z cíle „blízcí nevědí“ se počítá).
const STRAIN_SCALE := {"full": 1.0, "muted": 0.5, "off": 0.0}

const LINES := {
	"open": ["Potřebuju ti něco říct. Je to o tom, kdo jsem.", "Chci, abys to o mně věděl(a). Bojím se, ale chci."],
	"accept": ["Díky, že mi to říkáš. Pořád jsi to ty.", "To je v pohodě. Fakt. Jsem rád(a), že mi věříš."],
	"time": ["Já… potřebuju to vstřebat. Dej mi čas.", "Tohle jsem nečekal(a). Musím si to srovnat v hlavě."],
	"reject": ["Tohle nechci slyšet.", "Hele, to si nech pro sebe. Fakt to nechci řešit."],
	"heard": ["Slyším tě.", "Dobře. Díky, že to říkáš."],
}


static func disclosure_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("disclosure") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


## Režim předsudků autority (GameSettings.prejudice). Bez nastavení (holé testy) = "full".
static func prejudice_mode(world) -> String:
	var gs: Node = null
	if world != null and is_instance_valid(world) and world is Node and (world as Node).is_inside_tree():
		gs = (world as Node).get_node_or_null("/root/GameSettings")
	if gs == null or not gs.has_method("prejudice_mode"):
		return "full"
	return Disclosure.prej_mode(gs.prejudice_mode())


static func _age(s) -> int:
	return int(s.romance_profile().get("age", 18))


static func _k(s) -> float:
	if not s.content_allowed("mental_health") or s.get("psy") == null:
		return 0.0
	return clampf(float(s.psy.k()), 0.0, 1.0)


static func line(kind: String, s, rng: RandomNumberGenerator) -> String:
	var arr: Array = LINES.get(kind, [""])
	return String(s.gendered(String(arr[rng.randi() % arr.size()])))


## Profil pro Disclosure.facets_of – jen z identity (romance_group z genderové identity, přitažlivost, aro/ace).
static func profile(s) -> Dictionary:
	var att: Array = []
	var im = s.get("intimacy")
	if im != null:
		att.append_array(im.romantic_attraction)
		att.append_array(im.sexual_attraction)
	return {"group": String(s.get("romance_group")) if s.get("romance_group") != null else "", "attracted": att,
		"asexual": im != null and bool(im.asexual), "aromantic": im != null and bool(im.aromantic)}


static func facets(s) -> Array:
	if s == null or _age(s) < 18:
		return []
	return Disclosure.facets_of(profile(s))


static func _owner(world, s) -> int:
	var n = world.get("net")
	if n == null or not is_instance_valid(n) or not n.has_method("owner_peer_of"):
		return 0
	return int(n.owner_peer_of(String(s.name)))


## Posluchač je postava JINÉHO hráče (MP) → AI za něj nereaguje.
static func _player_owned(world, s, x) -> bool:
	var ox := _owner(world, x)
	return ox != 0 and ox != _owner(world, s)


static func _inputs(x, subject_name: String, mode := "full") -> Dictionary:
	var trad := 0.0
	var care := 0.5
	var loyalty := 0.5
	if x.get("psy") != null and x.psy.get("worldview") != null:
		var wv = x.psy.worldview
		trad = maxf(float(wv.stance.get("tradition", 0.0)), 0.0) * float(wv.certainty.get("tradition", 0.5))
		care = float(wv.value("care"))
		loyalty = float(wv.value("loyalty"))
	return {"rel": float(x.relationships.get(subject_name, 0.0)), "trad": trad,
		"stigma": clampf(float(Traits.sum_param(x.trait_profile, "stigma")), 0.0, 1.0), "care": care, "loyalty": loyalty,
		"prejudice": Disclosure.prej_mode(mode)}


static func _household(world, s) -> Array:
	var out: Array = []
	var d = world.get("dynamics")
	var partner := String(d.romance.partner_of(String(s.sim_name))) if d != null and d.get("romance") != null else ""
	for x in BillsHooks._live(world):
		if x == s or _age(x) < 18:
			continue
		out.append({"name": String(x.sim_name), "rel": float(s.relationships.get(String(x.sim_name), 0.0)),
			"partner": String(x.sim_name) == partner})
	return out


static func _ensure(world, dc, s) -> Array:
	var fs := facets(s)
	if not fs.is_empty():
		dc.ensure(String(s.sim_name), fs, _household(world, s), _now(world))
	return fs


# ------------------------------------------------------------------ příkaz

static func command_block(world, s, x, action_id: String) -> String:
	var dc = disclosure_of(world)
	if dc == null or s == null or x == null or action_id != "come_out":
		return "unknown"
	if x == s:
		return "self"
	var fs := _ensure(world, dc, s)
	var b: String = dc.command_block(String(s.sim_name), String(x.sim_name), {"age_a": _age(s), "age_b": _age(x), "facets": fs})
	if b != "":
		return b
	if x.get("away") == true or x._is_sleeping() or s.get("away") == true:
		return "busy"
	return ""


static func block_text(code: String) -> String:
	return Disclosure.block_text(code)


# ------------------------------------------------------------------ coming out (volá SimAgent._start_come_out)

## Vrací {"outcome", "facets", "p", "reply"} nebo {"outcome": "blocked", "block"}.
static func come_out(world, s, x) -> Dictionary:
	var dc = disclosure_of(world)
	var block := command_block(world, s, x, "come_out")
	if block != "":
		return {"outcome": "blocked", "block": block}
	var n := String(s.sim_name)
	var now := _now(world)
	var ev: Dictionary = dc.come_out(n, String(x.sim_name), facets(s), _inputs(x, n, prejudice_mode(world)), now, _player_owned(world, s, x))
	if ev.is_empty():
		return {"outcome": "blocked", "block": "already"}
	_apply_reaction(world, s, x, String(ev["outcome"]), ev["facets"], false, now)
	ev["opener"] = line("open", s, s.rng)
	ev["reply"] = line(String(ev["outcome"]), x, x.rng)
	return ev


static func _rel(a, b, delta: float) -> void:
	var cur := float(a.relationships.get(String(b.sim_name), 0.0))
	var nv := clampf(cur + delta, -100.0, 100.0)
	a.relationships[String(b.sim_name)] = nv
	a.note_relationship_change(b, cur, nv)
	a._detail_dirty = true


static func _stress(s, amount: float) -> void:
	if amount > 0.0:
		BillsHooks._stress(s, amount)


## Dopady reakce posluchače `x` na subjekt `s`. `rumor` = x se to dozvěděl(a) od někoho jiného (subjekt u toho nebyl).
static func _apply_reaction(world, s, x, outcome: String, fs: Array, rumor: bool, now: float) -> void:
	var k := _k(s)
	var what := Disclosure.facet_text(fs)
	var xn := String(x.first_name())
	var sn := String(s.first_name())
	match outcome:
		"accept":
			if rumor:
				x.remember(x.gendered("Doslechl(a) jsem, co %s neříká každému (%s). Nic se tím nemění." % [sn, what]))
				return
			s.add_joy_moodlet("coming_out_prijeti_" + String(x.name), s.gendered("%s to vzal%s krásně. Nemusím se schovávat" % [xn, String(x.gendered("(a)"))]),
				"stastny", 10.0, 2880.0)
			s.emotions.impulse("life_good", String(x.sim_name), 0.8)
			if k > 0.0:
				s.mental.receive_support(float(x.relationships.get(String(s.sim_name), 0.0)), 0.8 * k, now)
				s.inner_positive("relief", x)
			s.ledger.record_trust(String(x.sim_name), "support", 6.0)
			s.remember_social(x, "support", 0.6)
			_rel(s, x, 5.0)
			_rel(x, s, 4.0)
			x.emotions.impulse("comforted_other", String(s.sim_name), 0.6)
			x.add_joy_moodlet("sveril_se_" + String(s.name), x.gendered("%s mi věří natolik, že mi to řekl%s" % [sn, String(s.gendered("(a)"))]),
				"spokojeny", 3.0, 1440.0)
			s.remember("Coming out – %s (%s): vzal%s to dobře." % [xn, what, String(x.gendered("(a)"))])
			x.remember(x.gendered("%s mi řekl%s, kdo je (%s). Jsem rád(a), že mi věří." % [sn, String(s.gendered("(a)")), what]))
			if x.get("psy") != null and x.psy.get("worldview") != null:
				x.psy.worldview.experience("tradition", -0.02)   # kontakt s blízkým člověkem posouvá jen málo
		"time":
			if rumor:
				x.remember(x.gendered("Doslechl(a) jsem, co %s neříká každému (%s). Musím to vstřebat." % [sn, what]))
				return
			BillsHooks._bad(s, "coming_out_nejistota_" + String(x.name), "%s potřebuje čas. Nevím, co to znamená" % xn, "nesvuj", -3.0 - 2.0 * k, 1440.0)
			BillsHooks._bad(x, "vstrebat_" + String(s.name), "Musím vstřebat, co mi řekl%s %s" % [String(s.gendered("(a)")), sn], "nesvuj", -1.0, 720.0)
			s.remember("Coming out – %s (%s): potřebuje čas." % [xn, what])
			x.remember(x.gendered("%s mi řekl%s, kdo je (%s). Potřebuju to vstřebat." % [sn, String(s.gendered("(a)")), what]))
		"reject":
			if rumor:
				x.remember(x.gendered("Doslechl(a) jsem, co %s neříká každému (%s). Nesrovnám se s tím." % [sn, what]))
				_rel(x, s, -3.0)
				return
			_reject_effects(s, x, k, 1.0, now)
			s.remember("Coming out – %s (%s): odmítl%s mě." % [xn, what, String(x.gendered("(a)"))])
			x.remember(x.gendered("%s mi řekl%s, kdo je (%s). Řekl(a) jsem, že to nechci slyšet." % [sn, String(s.gendered("(a)")), what]))
		"heard":
			if rumor:
				return
			s.add_joy_moodlet("coming_out_rekl_" + String(x.name), s.gendered("Řekl(a) jsem to nahlas: %s" % xn), "spokojeny", 3.0, 720.0)
			s.remember("Coming out – %s (%s)." % [xn, what])
			x.remember(x.gendered("%s mi řekl%s, kdo je (%s)." % [sn, String(s.gendered("(a)")), what]))
	s._detail_dirty = true
	x._detail_dirty = true


static func _reject_effects(s, x, k: float, scale: float, now: float) -> void:
	s.mood.add_moodlet("coming_out_odmitnuti_" + String(x.name),
		s.gendered("%s mě odmítl%s kvůli tomu, kdo jsem" % [String(x.first_name()), String(x.gendered("(a)"))]), "smutny",
		(-6.0 - 8.0 * k) * scale, 4320.0)
	s._on_rejection_cue("real", x)
	s.emotions.impulse("rejection_real", String(x.sim_name), 0.8 * scale)
	s.remember_social(x, "rejection", 0.8 * scale)
	if k > 0.0:
		s.inner_trigger("grievance", x, 0.5 * scale)
		_stress(s, 6.0 * k * scale)
	s.ledger.record_trust(String(x.sim_name), "hurt", -10.0 * scale)
	_rel(s, x, -10.0 * scale)
	_rel(x, s, -4.0 * scale)


# ------------------------------------------------------------------ periodický krok

static func tick(world) -> void:
	var dc = disclosure_of(world)
	if dc == null:
		return
	var now := _now(world)
	var last := float(dc.get_meta("tick_t", -1.0e12))
	if now - last < TICK and now >= last:
		return
	var dm := clampf(now - last, 0.0, 1440.0) if last > -1.0e11 else 0.0
	dc.set_meta("tick_t", now)
	var live: Array = BillsHooks._live(world)
	var mode := prejudice_mode(world)
	for s in live:
		var fs := _ensure(world, dc, s)
		if fs.is_empty():
			continue
		_strain_step(world, dc, s, fs, live, dm, mode)
	var day := int(floor(now / Disclosure.DAY))
	if int(dc.get_meta("day", -1)) != day:
		var first := int(dc.get_meta("day", -1)) < 0
		dc.set_meta("day", day)
		if not first:
			_daily(world, dc, live, now)


static func _strain_step(world, dc, s, fs: Array, live: Array, dm: float, mode := "full") -> void:
	var n := String(s.sim_name)
	var close := 0
	var hidden := 0
	for x in live:
		if x == s or _age(x) < 18 or x.get("away") == true:
			continue
		if float(s.relationships.get(String(x.sim_name), 0.0)) < CLOSE_REL:
			continue
		close += 1
		if not dc.unknown_facets(n, fs, String(x.sim_name)).is_empty():
			hidden += 1
	var target := float(hidden) / float(close) if close > 0 and s.get("away") != true else 0.0
	target *= float(STRAIN_SCALE.get(Disclosure.prej_mode(mode), 1.0))
	var st: float = dc.update_strain(n, target, dm)
	var k := _k(s)
	if st >= 0.4 and k > 0.0:
		BillsHooks._bad(s, "skryvani_doma", "Doma před svými skrývám, kdo jsem", "nesvuj", -2.0 - 3.0 * st * k, 90.0)
		_stress(s, 0.15 * st * k * dm / 60.0)


static func _daily(world, dc, live: Array, now: float) -> void:
	var mode := prejudice_mode(world)
	# 1) Lhůty: „potřebuju čas“ se usadí, odmítnutí se znovu zváží. Při vypnutých předsudcích všechno nevyřešené hned.
	for row in dc.due_entries(now, mode == "off"):
		var s = BillsHooks._sim_by_name(world, String(row[0]))
		var x = BillsHooks._sim_by_name(world, String(row[2]))
		if s == null or x == null:
			continue
		# Postava JINÉHO hráče: AI za ni nerozhoduje ani později (vlastnictví se mohlo změnit) – lhůta počká.
		if _player_owned(world, s, x):
			continue
		var r0 := String(row[3])
		var r1: String = dc.settle(String(row[0]), String(row[1]), String(row[2]), float(x.relationships.get(String(s.sim_name), 0.0)), now, mode)
		if r1 == "accept":
			var xn := String(x.first_name())
			s.add_joy_moodlet("coming_out_usazeni_" + String(x.name),
				s.gendered("%s za mnou přišel%s: bere mě, jak jsem" % [xn, String(x.gendered("(a)"))]) if r0 == "time"
				else s.gendered("%s se omluvil%s za to, jak reagoval%s" % [xn, String(x.gendered("(a)")), String(x.gendered("(a)"))]),
				"stastny", 8.0, 2880.0)
			s.emotions.impulse("life_good", String(x.sim_name), 0.6)
			if _k(s) > 0.0:
				s.inner_positive("relief", x)
			_rel(s, x, 4.0 if r0 == "time" else 6.0)
			_rel(x, s, 3.0)
			s.remember(s.gendered("%s to nakonec přijal%s." % [xn, String(x.gendered("(a)"))]))
		elif r1 == "reject" and r0 == "time":
			_reject_effects(s, x, _k(s), 0.7, now)
			s.remember(s.gendered("%s to nakonec nepřijal%s." % [String(x.first_name()), String(x.gendered("(a)"))]))
	# 2) Vyzrazení: nejvýš jedno na subjekt a den (deterministické pořadí). Při vypnutých předsudcích nikdy.
	if mode == "off":
		return
	var by_name := {}
	for x in live:
		by_name[String(x.sim_name)] = x
	var names := by_name.keys()
	names.sort()
	for sn in names:
		var s = by_name[sn]
		var fs := facets(s)
		var done := false
		for f in fs:
			if done or dc.is_open(sn, f):
				continue
			for kn in names:
				if done or kn == sn or not dc.knows(sn, f, kn):
					continue
				var knower = by_name[kn]
				if knower.get("away") == true or _age(knower) < 18:
					continue
				# Postava JINÉHO hráče nic nevyzradí sama od sebe (AI by jednala za hráče).
				if _player_owned(world, s, knower):
					continue
				var ki := _inputs(knower, sn, mode)
				ki["rejected"] = dc.reaction(sn, f, kn) == "reject"
				if not dc.roll(Disclosure.outing_p(ki)):
					continue
				for wn in names:
					if wn == sn or wn == kn or dc.knows(sn, f, wn):
						continue
					var w = by_name[wn]
					if w.get("away") == true or _age(w) < 18:
						continue
					var ev: Dictionary = dc.out_by(sn, f, kn, wn, _inputs(w, sn, mode), now, _player_owned(world, knower, w))
					if ev.is_empty():
						continue
					_apply_outing(s, knower, w, String(ev["outcome"]), f, now, String(dc.rec(sn)["known"][f][kn]["via"]) == "rumor")
					done = true
					break


## `knower_rumor` = vyzrazující to sám(a) jen doslechl(a): subjekt neví, že to ten člověk věděl, takže to nevnímá
## jako zradu konkrétního člověka – jen ví, že se o něm mluví (Grok #676).
static func _apply_outing(s, knower, w, outcome: String, f: String, now: float, knower_rumor := false) -> void:
	var k := _k(s)
	var kn := String(knower.first_name())
	if knower_rumor:
		s.mood.add_moodlet("mluvi_se_o_mne", s.gendered("Doma se o mně mluví – a já to neřekl(a)"), "nesvuj", -3.0 - 3.0 * k, 2880.0)
		if k > 0.0:
			_stress(s, 2.0 * k)
		s.remember("%s se to doslechl%s (%s) – nevím od koho." % [String(w.first_name()), String(w.gendered("(a)")), Disclosure.FACET_SHORT[f]])
		knower.remember(knower.gendered("Řekl(a) jsem dál, co jsem doslechl(a) – o kom: %s, komu: %s." % [String(s.first_name()), String(w.first_name())]))
		_apply_reaction(null, s, w, outcome, [f], true, now)
		return
	s.mood.add_moodlet("vyzrazeno_" + String(knower.name),
		s.gendered("%s to o mně řekl%s dál bez mého svolení" % [kn, String(knower.gendered("(a)"))]), "nastvany", -6.0 - 6.0 * k, 4320.0)
	s.ledger.grudges[String(knower.sim_name)] = clampf(s.ledger.grudge(String(knower.sim_name)) + 12.0, 0.0, 100.0)
	s.ledger.record_trust(String(knower.sim_name), "hurt", -12.0)
	s.remember_social(knower, "trust_breach", 0.8)
	if k > 0.0:
		s.inner_trigger("grievance", knower, 0.5)
		_stress(s, 5.0 * k)
	_rel(s, knower, -12.0)
	s.remember("%s to o mně řekl%s dál bez mého svolení – %s (%s)." % [kn, String(knower.gendered("(a)")),
		String(w.first_name()), Disclosure.FACET_SHORT[f]])
	knower.remember(knower.gendered("Řekl(a) jsem dál, co mi %s svěřil%s – %s." % [String(s.first_name()), String(s.gendered("(a)")), String(w.first_name())]))
	_apply_reaction(null, s, w, outcome, [f], true, now)


# ------------------------------------------------------------------ AI

## Komu to AI postava řekne (nebo null). Nejvýš jednou za AI_COOLDOWN; jen blízkým doma, u kterých subjekt
## nečeká odmítnutí (odhad z toho, co o postojích posluchače mohl slyšet – jinak jen ze vztahu).
static func ai_choice(world, s) -> Variant:
	var dc = disclosure_of(world)
	if dc == null or s == null or _age(s) < 18 or s.get("away") == true:
		return null
	var fs := _ensure(world, dc, s)
	if fs.is_empty():
		return null
	var n := String(s.sim_name)
	var r: Dictionary = dc.rec(n)
	if r.is_empty():
		return null
	var now := _now(world)
	if now - float(r["ai_t"]) < Disclosure.AI_COOLDOWN and now >= float(r["ai_t"]):
		return null
	r["ai_t"] = now
	var mode := prejudice_mode(world)
	var best = null
	var best_rel := AI_REL
	for x in BillsHooks._live(world):
		if x == s or _age(x) < 18 or x.get("away") == true or x._is_sleeping():
			continue
		if dc.unknown_facets(n, fs, String(x.sim_name)).is_empty():
			continue
		var rel := float(s.relationships.get(String(x.sim_name), 0.0))
		if rel < best_rel:
			continue
		var est := _inputs(x, n, mode)
		est["rel"] = rel   # subjekt vidí jen svou stranu vztahu
		if x.get("psy") == null or x.psy.get("worldview") == null or not bool(x.psy.worldview.voice_opinions):
			est["trad"] = 0.2   # neví, co si druhý myslí – trocha obavy
		if float(Disclosure.reaction_p(est)["reject"]) > AI_MAX_FEAR:
			continue
		best = x
		best_rel = rel
	if best == null:
		return null
	var p := clampf(0.12 + 0.35 * float(r["strain"]) + (best_rel - AI_REL) / 300.0, 0.05, 0.6)
	return best if dc.roll(p) else null


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var dc = disclosure_of(world)
	if dc == null or s == null:
		return PackedStringArray()
	var namef := func(nm: String) -> String:
		var x = BillsHooks._sim_by_name(world, nm)
		return String(x.first_name()) if x != null else nm.split(" ")[0]
	var out: PackedStringArray = dc.private_lines(String(s.sim_name), facets(s), namef)
	out.append_array(dc.known_about_lines(String(s.sim_name), namef))
	return out
