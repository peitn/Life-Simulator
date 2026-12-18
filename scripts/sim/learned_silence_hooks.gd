extends RefCounted
## LearnedSilenceHooks – adaptér mezi LearnedSilence (čistá data v HouseholdDynamics.silence) a světem
## ((g)/(a) naučené mlčení po odbytí, 14. 12. 2026 večer). Jen autorita (offline / server).
##
## Kde se mlčení učí:
##   * ChapterEchoHooks._talk – posluchač rozhovor o jizvě odbyl (quality < BRUSH_QUALITY);
##   * SimAgent._start_confide – „Svěřit se“ a druhý to odbyl (dismisses_confide).
## Kde se hojí:
##   * povedený rozhovor o jizvě nebo povedené svěření (korektivní zkušenost; s tím, kdo dřív odbyl, i vůči němu);
##   * přijatá / částečně přijatá omluva od toho, kdo odbyl (SimAgent._start_apology);
##   * terapeutické sezení s účinkem (TherapyHooks._apply_session) – obecné mlčení a témata, vůči lidem jen mírně.
## Kde působí:
##   * ChapterEchoHooks: přijetí nabídky rozhovoru (−0,45 × zdrženlivost), AI otevření se (váha cíle),
##     zúžená volba talk_past (mlčení vůči člověku ≥ BLOCK → kód „silenced“ i pro hráče, ověřuje server);
##   * UtilityPlanner: váha cíle pro AI „Svěřit se“ (≥ 0,15, nikdy zákaz).
## Odborná pomoc (seek_help, terapie) se mlčením záměrně NEtlumí – je to bezpečný prostor a cesta ven.
## Soukromé řádky HUD jen vlastníkovi; téma jen při povolených tématech obsahu.

const LearnedSilence := preload("res://scripts/sim/learned_silence.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")


static func silence_of(world):
	if world == null or not is_instance_valid(world):
		return null
	if world.has_method("silence_active") and not world.silence_active():
		return null
	var d = world.get("dynamics")
	return d.get("silence") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _age(s) -> int:
	return int(s.romance_profile().get("age", 18)) if s.has_method("romance_profile") else 18


static func _emotionality(s) -> float:
	var hx = s.get("hexaco")
	if typeof(hx) != TYPE_DICTIONARY:
		return 0.5
	var v = hx.get("emotionality", 0.0)
	if not (typeof(v) in [TYPE_FLOAT, TYPE_INT]) or not is_finite(float(v)):
		return 0.5
	return clampf((float(v) + 1.0) * 0.5, 0.0, 1.0)


static func _barrier(s) -> float:
	if s.get("mental") == null or s.mental.get("dep") == null:
		return 0.0
	return clampf(float(s.mental.dep.barrier(0.5)), 0.0, 1.0)


static func content_of(s) -> Dictionary:
	return {"mental_health": s.content_allowed("mental_health"), "addiction": s.content_allowed("addiction")}


# ------------------------------------------------------------------ učení

## Postavu `s` odbyl(a) `l` (theme "" = svěření bez tématu). Nezletilí se mlčení touto cestou neučí (dospělé téma
## nevzniká; dětská svěření řeší jiné systémy). Vrací výsledek LearnedSilence.learn nebo {}.
static func on_brushed(world, s, l, theme: String) -> Dictionary:
	var ls = silence_of(world)
	if ls == null or s == null or l == null or s == l or _age(s) < 18:
		return {}
	var now := _now(world)
	# Od blízkého to bolí víc než od někoho, s kým to stejně skřípe (audit Gemini 14. 12. večer #5).
	var rel := float(s.relationships.get(String(l.sim_name), 0.0))
	var close := 1.15 if rel >= 50.0 else (0.85 if rel < 0.0 else 1.0)
	var r: Dictionary = ls.learn(String(s.sim_name), String(l.sim_name), theme,
		LearnedSilence.sensitivity(_emotionality(s), _barrier(s)) * close, now)
	if r.is_empty():
		return r
	if bool(r.get("newly_blocked", false)):
		s.remember("S %s o tom už mluvit nebudu. Pokaždé to odbyde." % String(l.first_name()))
	elif bool(r.get("spread", false)):
		s.remember(String(s.gendered("Zase jsem narazil(a). Asi je lepší si to nechat pro sebe.")))
	s._detail_dirty = true
	return r


## Povedený rozhovor / svěření (kvalita q) – korektivní zkušenost. Vrací pokles obecného mlčení nebo −1.
static func on_heard(world, s, l, theme: String, q: float) -> float:
	var ls = silence_of(world)
	if ls == null or s == null or l == null:
		return -1.0
	var name := String(s.sim_name)
	var now := _now(world)
	var had_by: bool = ls.toward(name, String(l.sim_name), now) >= LearnedSilence.SHOW
	var had_g: bool = ls.general(name, now) >= LearnedSilence.SHOW
	var d: float = ls.heal(name, String(l.sim_name), theme, q, now, LearnedSilence.sensitivity(_emotionality(s), 0.0))
	if d < 0.0:
		return d
	if had_by and ls.toward(name, String(l.sim_name), now) < LearnedSilence.SHOW:
		s.remember("Tentokrát mě %s vyslechl%s. Možná to minule nebylo tak, jak jsem si myslel%s." % [String(l.first_name()),
			String(l.gendered("(a)")), String(s.gendered("(a)"))])
	elif had_g and ls.general(name, now) < LearnedSilence.SHOW:
		s.remember("Někoho to zajímalo. Nemusím to všechno nosit v sobě.")
	s._detail_dirty = true
	return d


## Omluva od `brusher`a postavě `s` (SimAgent._start_apology: accepted / partial).
static func on_apology(world, s, brusher, outcome: String) -> bool:
	var ls = silence_of(world)
	if ls == null or s == null or brusher == null or not outcome in ["accepted", "partial"]:
		return false
	return ls.apology(String(s.sim_name), String(brusher.sim_name), outcome == "accepted", _now(world))


## Terapeutické sezení s účinkem e (TherapyHooks._apply_session).
static func on_therapy(world, s, e: float) -> bool:
	var ls = silence_of(world)
	if ls == null or s == null:
		return false
	return ls.therapy(String(s.sim_name), e, _now(world))


# ------------------------------------------------------------------ působení

## Zdrženlivost `s` otevřít se `x`ovi o tématu (0..1). Bez dat 0.
static func reluctance(world, s, x, theme: String) -> float:
	var ls = silence_of(world)
	if ls == null or s == null or x == null:
		return 0.0
	return float(ls.reluctance(String(s.sim_name), String(x.sim_name), theme, _now(world)))


## Zúžená volba: `s` o tom s `x`em mluvit nebude?
static func blocked(world, s, x) -> bool:
	var ls = silence_of(world)
	if ls == null or s == null or x == null:
		return false
	return bool(ls.blocked(String(s.sim_name), String(x.sim_name), _now(world)))


## Váha cíle pro AI (svěřit se / otevřít se). 1,0 bez dat.
static func target_weight(world, s, x, theme: String) -> float:
	var ls = silence_of(world)
	if ls == null or s == null or x == null:
		return 1.0
	return float(ls.target_weight(String(s.sim_name), String(x.sim_name), theme, _now(world)))


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var ls = silence_of(world)
	var out := PackedStringArray()
	if ls == null or s == null:
		return out
	var namef := func(nm: String) -> String:
		var x = BillsHooks._sim_by_name(world, nm)
		return String(x.first_name()) if x != null else nm.split(" ")[0]
	var genf := func(nm: String, txt: String) -> String:
		var x = BillsHooks._sim_by_name(world, nm)
		return String(x.gendered(txt)) if x != null else txt
	for l in ls.private_lines(String(s.sim_name), _now(world), content_of(s), namef, genf):
		out.append(String(s.gendered(l)))
	return out
