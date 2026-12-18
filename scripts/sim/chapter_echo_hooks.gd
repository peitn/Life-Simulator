extends RefCounted
## ChapterEchoHooks – adaptér mezi ChapterEcho (čistá data v HouseholdDynamics.chapter_echo) a světem
## ((g) ozvěna kapitol, 13. 12. 2026 večer). Jen autorita (offline / server).
##
##   * uzavření kapitoly (SimAgent._on_day_changed → LifeChronicle.new_day): jizva se zapíše, svědci z domácnosti
##     ji znají; svědci si příběh nesou jako drb (jizva / „vyhrabal(a) se z toho“), psychika a identita nikdy;
##   * „Nabídnout rozhovor“ (offer_talk, cíl = člověk s jizvou, o které vím) a „Promluvit si o tom, co se stalo“
##     (talk_past, cíl = komu to řeknu): přijetí podle vztahu, otevřenosti, bariéry deprese a strachu ze stigmatu;
##     kvalita naslouchání podle vztahu posluchače, jeho péče a stigmatizace (u psychiky a závislosti);
##   * povedený rozhovor: úleva, opora, vztah, zpracování jizvy (LifeChronicle.eased → návrat tématu váží méně);
##     odbytý rozhovor: zklamání, skoro nic se nezpracuje; odmítnutá nabídka: nic se nevynucuje, blízký to vzdá
##     po MAX_OFFERS a dál nabízí až subjekt sám;
##   * postava jiného hráče (MP) za sebe nerozhoduje přes AI: nabídku jen „slyší“ (soukromá věta), jako posluchač
##     poslouchá s neutrální kvalitou.
## Soukromí: nahlas zazní jen obecné repliky („Chceš si o tom promluvit?“) – téma je jen v soukromých řádcích
## a vzpomínkách obou. Psychické dopady u tématu „hlava“ × psy.k (ztlumená témata slabší, vypnutá nic).

const ChapterEcho := preload("res://scripts/sim/chapter_echo.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const LearnedSilenceHooks := preload("res://scripts/sim/learned_silence_hooks.gd")

const ACTIONS := ["offer_talk", "talk_past"]
const HEARD_QUALITY := 0.6

const LINES := {
	"offer": ["Hele… chceš si o tom někdy promluvit? Myslím o tom, co se stalo.", "Jestli o tom chceš mluvit, jsem tu. Žádnej tlak."],
	"open": ["Můžu ti něco říct? O tom, co se tenkrát dělo.", "Potřebuju to ze sebe dostat. Máš chvíli?"],
	"accept": ["Jo. Asi jo. Sedni si.", "Dobře. Ale nečekej, že to bude hezký."],
	"decline": ["Teď ne. Fakt ne.", "Nech to bejt, jo? Možná jindy."],
	"listen": ["Poslouchám. Dej si čas.", "To muselo bejt fakt na hovno. Jsem rád(a), že to říkáš."],
	"brush": ["To už je přece pryč, ne? Neřeš to.", "Hele, každej má svý. Hlavně to nerozmazávej."],
	"heard": ["Slyším tě.", "Díky, že to říkáš."],
}


static func echo_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("chapter_echo") if d != null else null


static func is_echo(id: String) -> bool:
	return id in ACTIONS


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _age(s) -> int:
	return int(s.romance_profile().get("age", 18))


static func content_of(s) -> Dictionary:
	return {"mental_health": s.content_allowed("mental_health"), "addiction": s.content_allowed("addiction")}


static func _k(s) -> float:
	if not s.content_allowed("mental_health") or s.get("psy") == null:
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


## `x` je postava JINÉHO hráče než `s` (MP) → AI za ni nerozhoduje.
static func _player_owned(world, s, x) -> bool:
	var ox := _owner(world, x)
	return ox != 0 and ox != _owner(world, s)


static func _hx01(s, key: String) -> float:
	var hx = s.get("hexaco")
	if typeof(hx) != TYPE_DICTIONARY:
		return 0.5
	var v = hx.get(key, 0.0)
	if not (typeof(v) in [TYPE_FLOAT, TYPE_INT]) or not is_finite(float(v)):
		return 0.5
	return clampf((float(v) + 1.0) * 0.5, 0.0, 1.0)


static func _care(s) -> float:
	if s.get("psy") != null and s.psy.get("worldview") != null:
		return clampf(float(s.psy.worldview.value("care")), 0.0, 1.0)
	return 0.5


static func _rel(a, b) -> float:
	return float(a.relationships.get(String(b.sim_name), 0.0))


static func _rel_add(a, b, delta: float) -> void:
	var cur := _rel(a, b)
	var nv := clampf(cur + delta, -100.0, 100.0)
	a.relationships[String(b.sim_name)] = nv
	a.note_relationship_change(b, cur, nv)
	a._detail_dirty = true


static func _sync_chronicle(s, echo, theme: String) -> void:
	var ch = s.get("chronicle")
	if ch != null and ch.has_method("set_eased"):
		ch.set_eased(theme, echo.eased_of(String(s.sim_name), theme))


# ------------------------------------------------------------------ uzavření kapitoly

## Kapitoly, které se postavě `s` dnes uzavřely (LifeChronicle.new_day). Vrací souhrn (pro testy).
static func on_closed(world, s, closed: Array) -> Array:
	var echo = echo_of(world)
	var out: Array = []
	if echo == null or s == null or closed.is_empty() or _age(s) < 18:
		return out
	var live: Array = BillsHooks._live(world)
	var household: Array = []
	for x in live:
		if x == s:
			continue
		household.append({"name": String(x.sim_name), "adult": _age(x) >= 18, "rel": _rel(x, s)})
	var content := content_of(s)
	for ch in closed:
		var r: Dictionary = echo.on_closed(String(s.sim_name), ch, household, content)
		out.append(r)
		var theme := String(ch.get("t", ""))
		if not (r["wound"] as Dictionary).is_empty():
			_sync_chronicle(s, echo, theme)
		for wn in r["witnesses"]:
			var w = BillsHooks._sim_by_name(world, String(wn))
			if w == null:
				continue
			if String(r["gossip"]) != "" and world.has_method("gossip_observe"):
				if int(world.gossip_observe(w, s, String(r["gossip"]))) > 0:
					echo.stats["gossip"] = int(echo.stats["gossip"]) + 1
			# Blízký svědek jizvy si to pamatuje jako „vím, čím si prošel(a)“ (soukromá vzpomínka svědka).
			# Jen u povoleného tématu (audit Gemini 13. 12. večer #3: vypnutá psychika/závislosti = ani soukromá zmínka).
			if not (r["wound"] as Dictionary).is_empty() and _rel(w, s) >= 30.0 and ChapterEcho.OFFERABLE.has(theme) \
					and ChapterEcho.theme_allowed(theme, content):
				w.remember("Vím, čím si %s prošel%s (%s). Kdyby chtěl%s, jsem tu." % [String(s.first_name()),
					String(s.gendered("(a)")), String(ChapterEcho.THEME_LABEL[theme]), String(s.gendered("(a)"))])
	return out


# ------------------------------------------------------------------ příkaz

## Kód důvodu, proč akce teď nejde ("" = jde). s = kdo jedná, x = cíl.
static func command_block(world, s, x, action_id: String) -> String:
	var echo = echo_of(world)
	if echo == null or s == null or x == null or not is_echo(action_id):
		return "unknown"
	if x == s:
		return "self"
	var ages := {"a": _age(s), "b": _age(x)}
	var b := ""
	if action_id == "offer_talk":
		b = echo.offer_block(String(s.sim_name), String(x.sim_name), _now(world), content_of(x), ages)
	else:
		b = echo.talk_block(String(s.sim_name), String(x.sim_name), content_of(s), ages)
		# Naučené mlčení: tomuhle člověku to znovu neřeknu (zúžená volba hráče i AI; ověřuje server).
		if b == "" and LearnedSilenceHooks.blocked(world, s, x):
			b = "silenced"
	if b != "":
		return b
	if x.get("away") == true or x._is_sleeping() or s.get("away") == true:
		return "busy"
	return ""


static func block_text(code: String) -> String:
	return ChapterEcho.block_text(code)


## Začátek rozhovoru (SimAgent._start_echo). Vrací {"outcome": talk|brushed|declined|noted|blocked, "opener", "reply",
## "block"}. Všechny dopady se tu rovnou aplikují (rozhovor trvá jako akce, výsledek je známý hned – jako coming out).
static func start(world, s, x, action_id: String) -> Dictionary:
	var echo = echo_of(world)
	var block := command_block(world, s, x, action_id)
	if block != "":
		return {"outcome": "blocked", "block": block}
	var now := _now(world)
	if action_id == "offer_talk":
		var w: Dictionary = echo.pick(String(x.sim_name), String(s.sim_name), content_of(x))
		var opener := line("offer", s, s.rng)
		if _player_owned(world, s, x):
			echo.note_offer(String(s.sim_name), String(x.sim_name), int(w["id"]), false, now)
			# Postava jiného hráče: jen soukromá zpráva (vzpomínka), žádný dopad na náladu bez jeho rozhodnutí
			# (audit Gemini 13. 12. večer #2). Spam brání strop 3 nabídek na jizvu a odstup 2 dny na dvojici.
			x.remember("%s mi nabídl%s, že si o tom můžeme promluvit." % [String(s.first_name()), String(s.gendered("(a)"))])
			x._detail_dirty = true
			return {"outcome": "noted", "opener": opener, "reply": line("heard", x, x.rng)}
		var p := ChapterEcho.accept_p({"rel": _rel(x, s), "open": _hx01(x, "extraversion"),
			"barrier": float(x.mental.dep.barrier(0.5)) if x.get("mental") != null else 0.0,
			"fear": _stigma_fear(x), "theme": String(w["t"]),
			"silence": 0.45 * LearnedSilenceHooks.reluctance(world, x, s, String(w["t"]))})
		var accepted: bool = echo.roll(p)
		echo.note_offer(String(s.sim_name), String(x.sim_name), int(w["id"]), accepted, now)
		if not accepted:
			_declined(s, x)
			return {"outcome": "declined", "opener": opener, "reply": line("decline", x, x.rng), "p": p}
		var ev := _talk(world, x, s, w, now, false)
		ev["opener"] = opener
		ev["reply"] = line("accept", x, x.rng)
		ev["p"] = p
		return ev
	# talk_past: s mluví o své jizvě s x.
	var w2: Dictionary = echo.pick(String(s.sim_name), "", content_of(s))
	var ev2 := _talk(world, s, x, w2, now, _player_owned(world, s, x))
	ev2["opener"] = line("open", s, s.rng)
	ev2["reply"] = line("heard" if String(ev2["outcome"]) == "noted" else ("brush" if String(ev2["outcome"]) == "brushed" else "listen"), x, x.rng)
	return ev2


static func _stigma_fear(s) -> float:
	var TherapyHooks = load("res://scripts/sim/therapy_hooks.gd")
	return clampf(float(TherapyHooks.stigma_fear(s)), 0.0, 1.0)


static func _declined(o, p) -> void:
	o.remember("Nabídl(a) jsem %s, že si o tom můžeme promluvit. Zatím nechce." % String(p.first_name()))
	p.remember("%s se mě ptal%s, jestli si o tom nechci promluvit. Zatím ne." % [String(o.first_name()), String(o.gendered("(a)"))])
	# I odmítnutá nabídka od blízkého člověka je znamení, že si někdo všiml (žádný tlak, žádný trest).
	if _rel(p, o) >= 30.0:
		p.add_joy_moodlet("echo_nabidka", p.gendered("Někdo si všiml, čím jsem si prošel(a)"), "spokojeny", 1.5, 360.0)
	o._detail_dirty = true
	p._detail_dirty = true


## Rozhovor: subjekt `p` mluví o jizvě `w` s posluchačem `l`. heard_only = posluchač je postava jiného hráče.
static func _talk(world, p, l, w: Dictionary, now: float, heard_only: bool) -> Dictionary:
	var echo = echo_of(world)
	var theme := String(w["t"])
	var q := HEARD_QUALITY if heard_only else ChapterEcho.listen_quality({"rel": _rel(l, p), "care": _care(l),
		"stigma": clampf(float(Traits.sum_param(l.trait_profile, "stigma")), 0.0, 1.0), "theme": theme})
	var r: Dictionary = echo.talk(String(p.sim_name), String(l.sim_name), int(w["id"]), q)
	if r.is_empty():
		return {"outcome": "blocked", "block": "no_wound"}
	_sync_chronicle(p, echo, theme)
	var about := String(p.gendered(String(ChapterEcho.THEME_ABOUT[theme])))
	var outcome := "noted" if heard_only else ("brushed" if bool(r["brushed"]) else "talk")
	if bool(r["brushed"]):
		_rel_add(p, l, -2.0)
		# Drobná křivda (jde se za ni omluvit) a naučené mlčení – vůči tomu člověku, k tématu, obecně.
		if p.get("ledger") != null:
			p.ledger.on_hurt_by(String(l.sim_name), 4.0, now)
		LearnedSilenceHooks.on_brushed(world, p, l, theme)
		p.mood.add_moodlet("echo_odbyti", p.gendered("Zkusil(a) jsem o tom mluvit a narazil(a) jsem"), "smutny", -3.0, 720.0)
		p.remember("Zkusil(a) jsem s %s mluvit o tom, co se stalo, a %s to odbyl%s." % [String(l.first_name()),
			String(l.first_name()), String(l.gendered("(a)"))])
		return {"outcome": outcome, "quality": q, "eased": float(r["eased"]), "theme": theme}
	var k := _k(p) if theme == "mind" else 1.0
	if p.get("mental") != null:
		p.mental.stress = maxf(0.0, float(p.mental.stress) - (4.0 + 8.0 * q) * maxf(k, 0.3))
		p.mental.receive_support(_rel(p, l), 0.5 + 0.5 * q, now)
	_rel_add(p, l, 3.0)
	_rel_add(l, p, 2.0)
	# Korektivní zkušenost: někdo vyslechl (u postavy jiného hráče jen neutrální „slyším“ – nehojí).
	if not heard_only:
		LearnedSilenceHooks.on_heard(world, p, l, theme, q)
	p.add_joy_moodlet("echo_lehci", p.gendered("Promluvil(a) jsem si o tom. Je to o kus lehčí"), "spokojeny", 2.0 + 3.0 * q, 720.0)
	p.remember("Promluvil(a) jsem si s %s %s. Nezmizelo to, ale je to lehčí." % [String(l.first_name()), about])
	l.remember("%s se mi svěřil%s, čím si prošel%s. Vážím si toho." % [String(p.first_name()), String(p.gendered("(a)")),
		String(p.gendered("(a)"))])
	if float(r["eased"]) >= 1.0 and float(r["eased"]) - float(r["gain"]) < 1.0:
		p.remember("Už o tom umím mluvit, aniž by se mi stáhl žaludek.")
	if theme == "mind" and k > 0.0 and p.has_method("inner_positive"):
		p.inner_positive("hope", l)
	p._detail_dirty = true
	l._detail_dirty = true
	return {"outcome": outcome, "quality": q, "eased": float(r["eased"]), "theme": theme}


# ------------------------------------------------------------------ AI

## Nejvýš jedna úvaha denně: otevřít se blízkému o vlastní jizvě, nebo nabídnout rozhovor blízkému s jizvou.
## Vrací {"id", "target"} nebo {}.
static func ai_choice(world, s) -> Dictionary:
	var echo = echo_of(world)
	if echo == null or s == null or _age(s) < 18 or s.get("away") == true:
		return {}
	var n := String(s.sim_name)
	# Rychlá cesta: nikdo doma nemá jizvu → bez hodu a bez zápisu času.
	if echo.wounds.is_empty():
		return {}
	var now := _now(world)
	if not echo.ai_gate(n, now):
		return {}
	var live: Array = BillsHooks._live(world)
	# 1) Vlastní jizva: komu nejvíc věřím (≥ TALK_REL_AI), kdo je vzhůru a doma.
	var own: Dictionary = echo.pick(n, "", content_of(s))
	if not own.is_empty():
		var best = null
		var best_rel := ChapterEcho.TALK_REL_AI
		var best_w := 0.0
		for x in live:
			if x == s or _age(x) < 18 or x.get("away") == true or x._is_sleeping():
				continue
			var rel := _rel(s, x)
			if rel < ChapterEcho.TALK_REL_AI or LearnedSilenceHooks.blocked(world, s, x):
				continue
			# Komu věřím, oslabené tím, kdo mě dřív odbyl (naučené mlčení).
			var wgt := rel * LearnedSilenceHooks.target_weight(world, s, x, String(own["t"]))
			if wgt >= best_w and wgt > 0.0:
				best = x
				best_rel = rel
				best_w = wgt
		if best != null:
			var barrier := float(s.mental.dep.barrier(0.6)) if s.get("mental") != null else 0.0
			var fear := _stigma_fear(s) if String(own["t"]) in ["mind", "addiction"] else 0.0
			var p := clampf(0.08 + 0.2 * _hx01(s, "extraversion") + (best_rel - ChapterEcho.TALK_REL_AI) / 250.0 \
				- 0.15 * barrier - 0.1 * fear, 0.02, 0.4) * LearnedSilenceHooks.target_weight(world, s, best, String(own["t"]))
			if echo.roll(p) and command_block(world, s, best, "talk_past") == "":
				return {"id": "talk_past", "target": best}
	# 2) Blízký s jizvou, o které vím.
	for x in live:
		if x == s or _age(x) < 18:
			continue
		if _rel(s, x) < ChapterEcho.OFFER_REL or command_block(world, s, x, "offer_talk") != "":
			continue
		if echo.roll(clampf(0.1 + 0.25 * _care(s), 0.05, 0.4)):
			return {"id": "offer_talk", "target": x}
		break
	return {}


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var echo = echo_of(world)
	var out := PackedStringArray()
	if echo == null or s == null:
		return out
	var namef := func(nm: String) -> String:
		var x = BillsHooks._sim_by_name(world, nm)
		return String(x.first_name()) if x != null else nm.split(" ")[0]
	for l in echo.private_lines(String(s.sim_name), content_of(s), namef):
		out.append(String(s.gendered(l)))
	return out
