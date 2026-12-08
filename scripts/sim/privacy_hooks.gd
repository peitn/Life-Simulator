extends RefCounted
## PrivacyHooks (B4b-2, 25. 11. 2026; B4b-3, 26. 11. 2026) – adaptér mezi DoorPrivacy (data v HouseholdDynamics.privacy)
## a světem. Jen autorita (offline / server); main.gd volá:
##   * privacy_action_started – SimAgent začal činnost (sprcha / stažení do postele / spánek) → případně se zamkne;
##     stažení do postele krátce po hádce = trucování („sulk“, zámek nese, s kým se hádal(a)),
##   * PrivacyHooks.tick – uvolnění zámku (konec činnosti, odchod, zmizení postavy, pojistka, cizí změna zámku),
##     zapomínání starých hádek, zámečník k vyraženým dveřím (jen když na to domácnost má),
##   * privacy_knock – postava narazila na cizí osobní zámek → zaklepe a dostane odpověď,
##   * privacy_force_door / privacy_ai_force – vyražení zamčených dveří (hráč nebo vzteklá AI) a jeho následky,
##   * privacy_repair_door – oprava vyražených dveří z rozpočtu domácnosti.
## Zámky jdou VŽDY přes main.privacy_set_lock → lot_apply_action("lock") → LotGrid.check_lock, takže platí stejná
## pravidla jako pro hráče (nikoho nezavřít, limit zámků) a klienti dostanou veřejný snímek parcely.

const Privacy := preload("res://scripts/sim/door_privacy.gd")
const LotGridScript := preload("res://scripts/world/lot_grid.gd")
const Traits := preload("res://scripts/sim/traits.gd")

## Činnosti, které znamenají opravdový spánek (zamčený neslyší klepání).
const ASLEEP_IDS := ["sleep", "nap", "sleep_sofa", "sleep_floor"]
const ANSWER_TEXT := {
	"open": "otevřel(a) jsi",
	"wait": "řekl(a) jsi „moment“",
	"refuse": "neotevřel(a) jsi",
	"unheard": "spal(a) jsi a neslyšel(a) to",
	"player": "čeká – zámek ovládáš v režimu zařizování (B)",
}
## Důvody, proč vyrazit / opravit dveře nejde (UI a síť je ukazují hráči).
const FORCE_TEXT := {
	"off": "Tohle tu teď nejde.",
	"no_sim": "Nemáš postavu, která by to udělala.",
	"away": "Tvoje postava teď není doma.",
	"busy": "Tvoje postava teď dělá něco, co nejde přerušit.",
	"no_door": "Tady žádné dveře nejsou.",
	"not_locked": "Dveře nejsou zamčené – stačí vzít za kliku.",
	"own_lock": "Je to tvůj zámek – prostě odemkni.",
	"too_far": "Na to musíš stát přímo u dveří.",
	"already_broken": "Ty dveře už jsou vyražené.",
	"broken_full": "Víc rozbitých dveří už domácnost neunese – nejdřív něco oprav.",
	"not_broken": "Dveře jsou v pořádku.",
	"no_money": "Na opravu dveří nemáte peníze (%d kr)." % Privacy.REPAIR_COST,
	"unlock_failed": "Zámek nepovolil.",
}
## Kdo uslyší ránu (m).
const WITNESS_DIST := 10.0
## Vztahové dopady vyražení dveří (vztah oběti k aktérovi).
const REL_VICTIM := 18.0
const REL_INSIDE := 10.0
const REL_WITNESS := 3.0


static func privacy_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("privacy") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


static func _day(now: float) -> int:
	return int(floorf(now / 1440.0))


## Pokus o automatický zámek na začátku činnosti. Vrací "" (zamčeno) nebo kód, proč ne (testy, ladění).
static func on_action_started(world, s, action: Dictionary) -> String:
	var pv = privacy_of(world)
	if pv == null or world.get("lot") == null:
		return "off"
	var reason := Privacy.reason_for(String(action.get("id", "")))
	if reason == "":
		return "no_reason"
	if s == null or not is_instance_valid(s) or not s.has_method("command"):
		return "no_sim"
	# Přímý příkaz hráče: hráč rozhoduje sám, jestli zamkne (B4b ruční zámek).
	if bool(s.get("by_player")):
		return "player_cmd"
	if bool(s.get("away")):
		return "away"
	var key := String(s.name)
	if not Privacy.valid_key(key):
		return "bad_key"
	if pv.has_lock(key):
		return "already"
	var now := _now(world)
	# B4b-3: stažení do postele krátce po hádce je trucování – zámek si pamatuje, s kým se hádal(a).
	var from := ""
	if reason == "hide":
		from = pv.sulk_partner(key, now)
		if from != "":
			reason = "sulk"
	# Spánek s partnerem: ložnice je společná – před partnerem se nezamyká.
	if reason == "sleep" and _partner_home(world, s):
		return "partner"
	var lot = world.lot
	var enc: Dictionary = lot.enclosing_door(Vector2(s.global_position.x, s.global_position.z))
	if enc.is_empty():
		return "no_room"
	var oid := int(enc["oid"])
	if pv.is_broken(oid):
		return "door_broken"
	if lot.lock_of(oid) != "":
		return "door_locked"
	if pv.who_locked(oid) != "":
		return "door_taken"
	var r: Dictionary = world.privacy_set_lock(oid, key)
	if not bool(r.get("ok", false)):
		return String(r.get("reason", "lock_failed"))
	if not pv.record(key, oid, now, reason, from):
		# Záznam nejde zapsat (plno) → zámek hned vrátit, ať nezůstane bez pojistky.
		world.privacy_set_lock(oid, "")
		return "record_failed"
	if reason == "sulk" and s.has_method("say") and s.get("rng") != null:
		s.say(["Nechte mě všichni bejt.", "Ne. Teď s nikým mluvit nebudu.", "Fajn. Zamykám se. Dospělý řešení, já vím."][s.rng.randi() % 3])
	return ""


static func _partner_home(world, s) -> bool:
	var d = world.get("dynamics")
	if d == null or d.get("romance") == null:
		return false
	var p := String(d.romance.partner_of(String(s.sim_name)))
	if p == "":
		return false
	for o in world.sims:
		if is_instance_valid(o) and o != s and String(o.get("sim_name")) == p and not bool(o.get("away")):
			return true
	return false


## Důvod zámku, kterému odpovídá probíhající činnost („sulk“ trvá, dokud postava leží zalezlá v posteli).
static func _matches(rec_reason: String, action_reason: String) -> bool:
	if rec_reason == "sulk":
		return action_reason == "hide"
	return rec_reason == action_reason


## Uvolní zámky, které už nemají důvod; zapomene staré hádky; pošle zámečníka. Vrací počet uvolněných zámků (testy).
static func tick(world) -> int:
	var pv = privacy_of(world)
	if pv == null or world.get("lot") == null:
		return 0
	var lot = world.lot
	var now := _now(world)
	pv.prune_conflicts(now)
	_tick_broken(world, pv, now)
	if pv.locks.is_empty():
		return 0
	var n := 0
	var keys: Array = pv.locks.keys()
	keys.sort()
	for key in keys:
		var rec: Dictionary = pv.locks[key]
		var oid := int(rec["oid"])
		# Dveře zmizely nebo zámek změnil někdo jiný (hráč) → jen zapomenout, cizí rozhodnutí nepřepisovat.
		if not lot.openings.has(oid) or lot.lock_of(oid) != String(key):
			pv.release(String(key))
			pv.stats["dropped"] += 1
			n += 1
			continue
		var s = world._real_sim(String(key))
		var why := ""
		if s == null or bool(s.get("away")):
			why = "gone"
		else:
			var cur := Privacy.reason_for(String(s.current_action.get("id", ""))) if typeof(s.get("current_action")) == TYPE_DICTIONARY else ""
			if not _matches(String(rec["reason"]), cur):
				why = "done"
			elif now >= float(rec["until"]) or now < float(rec["since"]):
				why = "expired"
		if why == "":
			continue
		var r: Dictionary = world.privacy_set_lock(oid, "")
		pv.release(String(key))
		if why == "expired":
			pv.stats["expired"] += 1
		else:
			pv.stats["auto_unlocks"] += 1
		if not bool(r.get("ok", false)) and String(r.get("reason", "")) != "lock_same":
			push_warning("PrivacyHooks: odemčení dveří %d selhalo (%s)" % [oid, String(r.get("reason", ""))])
		n += 1
	return n


## Vyražené dveře: zmizelé dveře se zapomenou; po dni přijde zámečník – jen když na to domácnost má (jinak čeká dál).
## Nejvýš jedna oprava za tick (peníze odchází po jedné, v síti se rozešle snímek parcely).
static func _tick_broken(world, pv, now: float) -> void:
	if pv.broken.is_empty():
		return
	var lot = world.lot
	var gone: Array = []
	for oid in pv.broken.keys():
		if not lot.openings.has(int(oid)):
			gone.append(int(oid))
	for oid in gone:
		pv.broken.erase(oid)
	for oid in pv.due_repairs(now):
		if int(lot.funds) < Privacy.REPAIR_COST:
			return
		var r := repair(world, int(oid), "", true)
		if bool(r.get("ok", false)):
			return


## knocker narazil(a) na osobní zámek postavy locker. Vrací {"answer": open|wait|refuse|unheard|player|cooldown}.
## Odpověď „open“ dveře rovnou odemkne (jen automatický zámek – ruční zámek AI nikdy samo nepovolí).
static func knock(world, knocker, locker) -> Dictionary:
	var pv = privacy_of(world)
	if pv == null or knocker == null or locker == null or not is_instance_valid(knocker) or not is_instance_valid(locker):
		return {}
	var kk := String(knocker.name)
	var lk := String(locker.name)
	var now := _now(world)
	if not pv.can_knock(kk, lk, now):
		return {"answer": "cooldown"}
	var rec: Dictionary = pv.lock_of(lk)
	var reason := String(rec.get("reason", ""))
	var opponent := reason == "sulk" and String(rec.get("from", "")) == kk
	var ans := ""
	if world.has_method("_net_owner") and int(world._net_owner(locker)) != 0:
		ans = "player"
	else:
		var asleep := int(locker.get("state")) == 2 and ASLEEP_IDS.has(String(locker.current_action.get("id", "")))
		var rel := float(locker.relationships.get(String(knocker.sim_name), 0.0))
		var social := 50.0
		if locker.get("needs") != null:
			social = float(locker.needs.get_value("social"))
		var partner := false
		var d = world.get("dynamics")
		if d != null and d.get("romance") != null:
			partner = String(d.romance.partner_of(String(locker.sim_name))) == String(knocker.sim_name)
		var forgive := Traits.sum_param(locker.trait_profile, "forgiveness") if locker.get("trait_profile") != null else 0.0
		ans = Privacy.answer(reason, asleep, rel, social, partner, locker.rng.randf(), opponent, forgive)
	pv.note_knock(kk, lk, String(knocker.first_name()), now, ans)
	match ans:
		"open":
			var oid := int(rec.get("oid", 0))
			if oid > 0 and world.lot.lock_of(oid) == lk:
				world.privacy_set_lock(oid, "")
			pv.release(lk)
			pv.stats["auto_unlocks"] += 1
			if opponent:
				locker.say(["…Tak pojď. Ale neřvi.", "Dobře. Promluvíme si. Potichu.", "Otevřu. Jen mě už neurážej."][locker.rng.randi() % 3])
			else:
				locker.say(["…Tak jo. Pojď dál.", "Dobře. Otevřu.", "Jo, můžeš. Stejně mi tu hrabe."][locker.rng.randi() % 3])
			var came: String = String(knocker.gendered("zastavil(a)")) if knocker.has_method("gendered") else "zastavil(a)"
			locker.mood.add_moodlet("nekdo_prisel", "%s se za mnou %s" % [String(knocker.first_name()), came], "spokojeny", 3.0, 120.0)
		"wait":
			locker.say(["Moment! Jsem ve sprše!", "Obsazeno! Pět minut!", "Neotvírej, jsem ve sprše!"][locker.rng.randi() % 3])
		"refuse":
			if opponent:
				var line: String = ["S tebou teď mluvit nebudu.", "Jdi pryč. Myslím to vážně.", "Po tom, cos řekl(a)? Ani náhodou."][locker.rng.randi() % 3]
				locker.say(String(knocker.gendered(line)) if knocker.has_method("gendered") else line)
	return {"answer": ans}


# ---------------------------------------------------------------- trucování → utility AI

## Tah ke stažení do postele po hádce (0..1): čerstvost hádky × vztek. Jen AI postavy (příkaz hráče rozhoduje hráč).
static func sulk_urge(world, s) -> float:
	var pv = privacy_of(world)
	if pv == null or s == null or not is_instance_valid(s):
		return 0.0
	var fresh: float = pv.conflict_freshness(String(s.name), _now(world))
	if fresh <= 0.0:
		return 0.0
	var anger := 0.0
	if s.get("emotions") != null:
		anger = clampf(float(s.emotions.level("anger")), 0.0, 100.0)
	return clampf(fresh * (0.4 + 0.6 * anger / 100.0), 0.0, 1.0)


# ---------------------------------------------------------------- vyražení dveří

## Střed dveří ve světě (x, z).
static func door_center(lot, oid: int) -> Vector2:
	var ab: Array = lot.opening_world(lot.openings[oid])
	return ((ab[0] as Vector2) + (ab[1] as Vector2)) * 0.5


## Nejbližší dveře zamčené zámkem lock_key, u kterých postava stojí (≤ FORCE_DIST). 0 = žádné.
static func door_for(world, s, lock_key: String) -> int:
	if world == null or world.get("lot") == null or s == null or not is_instance_valid(s):
		return 0
	var lot = world.lot
	var p := Vector2(s.global_position.x, s.global_position.z)
	var best := 0
	var best_d := Privacy.FORCE_DIST
	for oid in lot.sorted_oids():
		var o: Dictionary = lot.openings[oid]
		if not LotGridScript.is_door(String(o["kind"])) or String(o.get("lock", "")) != lock_key:
			continue
		var d := p.distance_to(door_center(lot, int(oid)))
		if d <= best_d:
			best_d = d
			best = int(oid)
	return best


## Smí actor vyrazit dveře oid? "" = ano, jinak kód (FORCE_TEXT).
static func force_block(world, actor, oid: int) -> String:
	var pv = privacy_of(world)
	if pv == null or world.get("lot") == null:
		return "off"
	if actor == null or not is_instance_valid(actor) or not actor.has_method("command"):
		return "no_sim"
	if bool(actor.get("away")):
		return "away"
	# Ze spánku se dveře nevyrážejí (nejdřív se probudit / zrušit akci).
	if actor.has_method("_is_sleeping") and bool(actor._is_sleeping()):
		return "busy"
	var lot = world.lot
	if not lot.openings.has(oid) or not LotGridScript.is_door(String(lot.openings[oid]["kind"])):
		return "no_door"
	if pv.is_broken(oid):
		return "already_broken"
	var lk: String = lot.lock_of(oid)
	if lk == "":
		return "not_locked"
	if lk == String(actor.name):
		return "own_lock"
	if pv.broken.size() >= Privacy.MAX_BROKEN:
		return "broken_full"
	var p := Vector2(actor.global_position.x, actor.global_position.z)
	if p.distance_to(door_center(lot, oid)) > Privacy.FORCE_DIST:
		return "too_far"
	return ""


static func _rel_drop(from_sim, to_sim, amount: float) -> void:
	var cur := float(from_sim.relationships.get(String(to_sim.sim_name), 0.0))
	var nv := clampf(cur - amount, -100.0, 100.0)
	from_sim.relationships[String(to_sim.sim_name)] = nv
	if from_sim.has_method("note_relationship_change"):
		from_sim.note_relationship_change(to_sim, cur, nv)


## Vyrazí dveře. Vrací {"ok": bool, "reason": kód, "victim": klíč zamčené postavy nebo "", "inside": počet, "witnesses": počet}.
## Následky: dveře odemčené a rozbité (nejdou zamknout do opravy); oběť (vlastník osobního zámku) a kdokoli uvnitř
## místnosti se lekne (strach, bezpečí, stres, vztah k aktérovi), svědci ránu slyší; aktér si ulevil od vzteku,
## a pokud oběť měl(a) rád(a), přijde vina. Dvojice oběť–aktér dostane do napětí „urážku“ (ColdWar).
static func force_door(world, actor, oid: int, by_ai: bool = false) -> Dictionary:
	var block := force_block(world, actor, oid)
	if block != "":
		return {"ok": false, "reason": block}
	var pv = privacy_of(world)
	var lot = world.lot
	var now := _now(world)
	var lk: String = lot.lock_of(oid)
	var akey := String(actor.name)
	# Kdo je uvnitř místnosti za dveřmi (měřeno před odemčením; pohled bez zámků).
	var inside: Array = []
	for o in world.sims:
		if not is_instance_valid(o) or o == actor or bool(o.get("away")) or not o.has_method("command"):
			continue
		var enc: Dictionary = lot.enclosing_door(Vector2(o.global_position.x, o.global_position.z))
		if int(enc.get("oid", 0)) == oid:
			inside.append(o)
	var victim = null
	if lk != LotGridScript.LOCK_ALL:
		victim = world._real_sim(lk)
		if victim != null and bool(victim.get("away")):
			victim = null
	var r: Dictionary = world.privacy_set_lock(oid, "")
	if not bool(r.get("ok", false)) and lot.lock_of(oid) != "":
		return {"ok": false, "reason": "unlock_failed"}
	pv.break_door(oid, akey, now)
	if lk != LotGridScript.LOCK_ALL and pv.has_lock(lk):
		pv.release(lk)
	if by_ai:
		pv.note_force_day(akey, _day(now))
	var aname := String(actor.sim_name)
	var afn: String = String(actor.first_name()) if actor.has_method("first_name") else aname
	var was_fond := false
	var came: String = String(actor.gendered("vyrazil(a)")) if actor.has_method("gendered") else "vyrazil(a)"
	# Oběť a lidé uvnitř.
	var hit: Array = inside.duplicate()
	if victim != null and not hit.has(victim):
		hit.append(victim)
	var cw = world.dynamics.get("cold_war") if world.get("dynamics") != null else null
	for v in hit:
		var is_owner: bool = v == victim
		# Vlastník zámku, který zrovna není uvnitř (zamkl si a odešel jinam): křivda stejná, strach menší.
		var present: bool = inside.has(v)
		if float(actor.relationships.get(String(v.sim_name), 0.0)) > 20.0:
			was_fond = true
		_rel_drop(v, actor, REL_VICTIM if is_owner else REL_INSIDE)
		if v.get("emotions") != null:
			v.emotions.impulse("insulted", aname, 1.0 if is_owner else 0.6)
			v.emotions.shift("fear", (22.0 if is_owner else 14.0) if present else 8.0, aname)
			v.emotions.shift("safety", (-12.0 if is_owner else -8.0) if present else -4.0)
		if v.get("mental") != null and v.has_method("mental_cfg"):
			var gain := Traits.mult_param(v.trait_profile, "stress_gain") if v.get("trait_profile") != null else 1.0
			v.mental.on_stressor("argue", (10.0 if is_owner else 6.0) * gain, v.mental_cfg())
		# Trauma: rána a vpád do soukromí jsou spouštěč; kdo byl uvnitř, tomu to může zanechat stopu.
		if v.has_method("trauma_cue"):
			v.trauma_cue("door_forced", (1.0 if is_owner else 0.7) if present else 0.35, actor)
			if present:
				v.trauma_acquire("vyrazene_dvere", 0.9 if is_owner else 0.6, actor)
		if v.get("mood") != null:
			v.mood.add_moodlet("vyrazene_dvere", "%s %s dveře" % [afn, came], "napjaty", -6.0 if is_owner else -4.0, 360.0)
		if cw != null:
			cw.note(String(v.sim_name), aname, "insult", now)
		if is_owner and v.has_method("say") and v.get("rng") != null:
			var vl: String = ["Ty ses zbláznil(a)?!", "Co to sakra děláš?! To jsou moje dveře!", "Vypadni! Hned!"][v.rng.randi() % 3]
			v.say(String(actor.gendered(vl)) if actor.has_method("gendered") else vl)
	# Svědci (slyšeli ránu).
	var nwit := 0
	var dc := door_center(lot, oid)
	for o in world.sims:
		if not is_instance_valid(o) or o == actor or hit.has(o) or bool(o.get("away")) or not o.has_method("command"):
			continue
		if Vector2(o.global_position.x, o.global_position.z).distance_to(dc) > WITNESS_DIST:
			continue
		nwit += 1
		_rel_drop(o, actor, REL_WITNESS)
		if o.get("emotions") != null:
			o.emotions.shift("fear", 8.0, aname)
			o.emotions.shift("safety", -6.0)
		if o.get("mood") != null:
			o.mood.add_moodlet("rana_dvere", "%s %s dveře" % [afn, came], "napjaty", -3.0, 120.0)
		if o.has_method("trauma_cue"):
			o.trauma_cue("bang", 0.5, actor)
	# Aktér.
	if actor.get("emotions") != null:
		actor.emotions.shift("anger", -12.0)
		# Úleva od vzteku je krátká; ostuda zůstane vždy (audit Gemini: nesmí to vypadat jako „řešení stresu“).
		actor.emotions.shift("shame", 4.0)
		if was_fond:
			actor.emotions.shift("guilt", 12.0)
			actor.emotions.shift("shame", 6.0)
	if actor.get("mood") != null:
		var mine_txt: String = String(actor.gendered("Vyrazil(a) jsem dveře")) if actor.has_method("gendered") else "Vyrazil(a) jsem dveře"
		actor.mood.add_moodlet("vyrazil_jsem", mine_txt, "napjaty", -2.0 if not was_fond else -4.0, 240.0)
	if actor.has_method("say") and actor.get("rng") != null:
		actor.say(["Tak a dost!", "Myslíš, že se přede mnou zamkneš?!", "Otevři – ne? Tak jinak."][actor.rng.randi() % 3])
	if actor.get("nav_blocked") != null:
		actor.nav_blocked.clear()
	return {"ok": true, "reason": "", "victim": lk if victim != null else "", "inside": inside.size(), "witnesses": nwit}


## Odmítnutá AI postava za zamčenými dveřmi: vyrazí je? Rozhodne náhoda z jejího RNG (deterministické), vztek, vztah,
## impulzivita; nejvýš jednou denně. true = vyrazila.
static func ai_try_force(world, s, locker, lock_key: String) -> bool:
	var pv = privacy_of(world)
	if pv == null or s == null or locker == null or not is_instance_valid(s) or not is_instance_valid(locker):
		return false
	if bool(s.get("by_player")):
		return false
	var now := _now(world)
	if not pv.can_force_today(String(s.name), _day(now)):
		return false
	var oid := door_for(world, s, lock_key)
	if oid == 0 or force_block(world, s, oid) != "":
		return false
	var anger := float(s.emotions.level("anger")) if s.get("emotions") != null else 0.0
	var rel := float(s.relationships.get(String(locker.sim_name), 0.0))
	var imp := Traits.flag_strength(s.trait_profile, "impulsive") if s.get("trait_profile") != null else 0.0
	var rec: Dictionary = pv.lock_of(lock_key)
	var opponent := String(rec.get("reason", "")) == "sulk" and String(rec.get("from", "")) == String(s.name)
	var p := Privacy.force_chance(anger, rel, imp, opponent)
	if p <= 0.0 or s.rng.randf() >= p:
		return false
	return bool(force_door(world, s, oid, true).get("ok", false))


## Oprava vyražených dveří z rozpočtu domácnosti. actor = klíč postavy, která platí ("" = zámečník sám).
static func repair(world, oid: int, actor: String = "", auto: bool = false) -> Dictionary:
	var pv = privacy_of(world)
	if pv == null or world.get("lot") == null:
		return {"ok": false, "reason": "off"}
	var lot = world.lot
	if not pv.is_broken(oid):
		return {"ok": false, "reason": "not_broken"}
	if int(lot.funds) < Privacy.REPAIR_COST:
		return {"ok": false, "reason": "no_money"}
	lot.adjust_funds(-Privacy.REPAIR_COST, _now(world), "door_repair", actor)
	pv.repair(oid, auto)
	if world.has_method("privacy_broadcast"):
		world.privacy_broadcast()
	return {"ok": true, "reason": "", "price": Privacy.REPAIR_COST}


## Soukromé řádky HUD vlastníka postavy.
static func private_lines(world, s) -> PackedStringArray:
	var out := PackedStringArray()
	var pv = privacy_of(world)
	if pv == null or s == null or not is_instance_valid(s):
		return out
	var key := String(s.name)
	var now := _now(world)
	if pv.has_lock(key):
		var rec: Dictionary = pv.lock_of(key)
		var txt0 := "Zamčeno kvůli soukromí (%s) – odemkne se samo." % String(Privacy.REASONS[String(rec["reason"])]["label"])
		if String(rec["reason"]) == "sulk":
			var o = world._real_sim(String(rec.get("from", "")))
			var who := String(o.first_name()) if o != null and o.has_method("first_name") else "s ostatními"
			txt0 = "Trucuješ zamčený(á) v pokoji po hádce (%s) – odemkne se, až vylezeš." % who
		out.append(String(s.gendered(txt0)) if s.has_method("gendered") else txt0)
	for n in pv.fresh_notices(key, now):
		var txt := "Na dveře klepe %s – %s." % [String(n["who"]), String(ANSWER_TEXT.get(String(n["answer"]), ""))]
		out.append(String(s.gendered(txt)) if s.has_method("gendered") else txt)
	if not pv.broken.is_empty():
		var nb: int = pv.broken.size()
		out.append("Vyražené dveře (%d) – nejdou zamknout. Oprava %d kr (B → dveře → Opravit), jinak zámečník po dni, máte-li na něj." % [nb, Privacy.REPAIR_COST])
	return out
