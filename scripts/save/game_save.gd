extends RefCounted
## Offline save-game persistence. Never exposes private CharacterData to multiplayer.
## Binary Variant format disallows encoded Objects; checksum and bounded file sizes.
const TerritoryS := preload("res://scripts/sim/territory.gd")
const ChapterEchoS := preload("res://scripts/sim/chapter_echo.gd")
const ClinicSecretS := preload("res://scripts/sim/clinic_secret.gd")
const LearnedSilenceS := preload("res://scripts/sim/learned_silence.gd")
const CareerComebackS := preload("res://scripts/sim/career_comeback.gd")
const PubS := preload("res://scripts/sim/pub.gd")
const PubRegularsS := preload("res://scripts/sim/pub_regulars.gd")
const CharacterValidator := preload("res://scripts/character/character_validator.gd")
const HouseholdDynamics := preload("res://scripts/sim/household_dynamics.gd")
const EconomyBridge := preload("res://scripts/sim/economy_bridge.gd")
const EmotionalState := preload("res://scripts/sim/emotional_state.gd")
const IntimacyState := preload("res://scripts/sim/intimacy_state.gd")
const PsycheExt := preload("res://scripts/sim/psyche_ext.gd")
const CharacterCodec := preload("res://scripts/character/character_codec.gd")
const GossipNetwork := preload("res://scripts/sim/gossip_network.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const VERSION := 1
const MAGIC := "LS-HOUSEHOLD"
const MAX_BYTES := 8 * 1024 * 1024
const MAX_SIMS := 32
const SAVE_SLOTS := ["autosave", "manual"]

var directory := "user://saves"


func _init(path: String = "user://saves") -> void:
	directory = path.trim_suffix("/")


func _path(slot: String, suffix: String = "") -> String:
	if not SAVE_SLOTS.has(slot):
		return ""
	return directory + "/" + slot + ".lss" + suffix


static func _sha(data: PackedByteArray) -> String:
	var h := HashingContext.new()
	if h.start(HashingContext.HASH_SHA256) != OK:
		return ""
	h.update(data)
	return h.finish().hex_encode()


static func _ref(world: Node, target: Variant) -> Dictionary:
	if target == null or not is_instance_valid(target):
		return {}
	if world.sims.has(target):
		return {"sim": String(target.name)}
	var index: int = world.smart_objects.find(target)
	if index >= 0:
		return {"object": index}
	return {}


static func _resolve(world: Node, data: Variant) -> Node:
	if typeof(data) != TYPE_DICTIONARY:
		return null
	if data.has("sim") and typeof(data["sim"]) == TYPE_STRING:
		return world.find_sim(data["sim"])
	if data.has("object") and typeof(data["object"]) == TYPE_INT:
		var i: int = data["object"]
		if i >= 0 and i < world.smart_objects.size():
			return world.smart_objects[i]
	return null


static func _commands(world: Node, queue: Array) -> Array:
	var out: Array = []
	for cmd in queue:
		if typeof(cmd) != TYPE_DICTIONARY:
			continue
		out.append({"action": (cmd.get("action", {}) as Dictionary).duplicate(true),
			"target": _ref(world, cmd.get("target")),
			"hesitated": bool(cmd.get("hesitated", false))})
	return out


## allow_authority = true jen pro ServerWorldStore (H4b): snímek světa na síťové autoritě
## (hostitel / dedikovaný server). Soubor zůstává na serveru, klientům se nic z toho neposílá.
## max_sims: strop počtu postav (výchozí MAX_SIMS = hra beze změny); laboratoř ho zvyšuje pro checkpointy velkých populací.
static func capture(world: Node, allow_authority: bool = false, max_sims: int = MAX_SIMS) -> Dictionary:
	if world == null or world.net == null or not world.net.is_authority():
		return {"ok": false, "reason": "offline_only"}
	if world.net.is_networked() and not allow_authority:
		return {"ok": false, "reason": "offline_only"}
	var out: Array = []
	for sim in world.sims:
		if not is_instance_valid(sim) or not sim.has_method("command"):
			return {"ok": false, "reason": "invalid_agent"}
		var key: String = String(sim.name)
		if not world._character_records.has(key):
			return {"ok": false, "reason": "missing_record"}
		var state := {
			"position": sim.position, "rotation": sim.rotation, "seed": sim._seed,
			"rng_state": sim.rng.state,
			"needs": sim.needs.to_dict(), "mood": sim.mood.to_dict(),
			"mental": sim.mental.to_dict(), "ledger": sim.ledger.to_dict(),
			"emotions": sim.emotions.to_dict(),
			"intimacy": sim.intimacy.to_dict(),
			"sensory": sim.sensory.to_dict(), "vigilance": sim.vigilance.to_dict(),
			"rejection": sim.rejection.to_dict(),
			"psyche_ext": sim.psy.to_dict(),
			"state": sim.state, "action": sim.current_action.duplicate(true),
			"target": _ref(world, sim.target), "social_partner": _ref(world, sim.social_partner),
			"target_point": sim.target_point, "action_elapsed": sim.action_elapsed,
			"walk_elapsed": sim.walk_elapsed, "think_cooldown": sim.think_cooldown,
			"last_action_id": sim.last_action_id,
			"action_counts": sim.action_counts.duplicate(true),
			"relationships": sim.relationships.duplicate(true),
			"last_talk": sim.last_talk.duplicate(true), "memories": sim.memories.duplicate(true),
			"last_tag_time": sim.last_tag_time.duplicate(true),
			"player_queue": _commands(world, sim.player_queue),
			"speech": sim.speech, "speech_until": sim.speech_until,
			"by_player": sim.by_player, "insulted_by": sim.insulted_by.duplicate(true),
			"pending_complaints": sim.pending_complaints.duplicate(true),
			"social_arousal_start": sim._social_arousal_start,
			"social_positive": sim._social_positive,
			"confide_dismissed": sim._confide_dismissed,
			"crowd_timer": sim._crowd_timer,
			"helping_me": sim._helping_me,
			"witnessed_episode": sim._witnessed_episode,
			"last_coping_result": sim.last_coping_result.duplicate(true),
			"last_experience": sim.last_experience.duplicate(true),
			"last_apology": sim.last_apology.duplicate(true),
			# K1: postava v práci – návratový bod (poloha uzlu je zaparkovaná pod světem).
			"away": bool(sim.get("away")),
			"away_return": sim.away_return if typeof(sim.get("away_return")) == TYPE_VECTOR3 else Vector3.ZERO,
			# C5-fin: co má postava na sobě (OutfitSituation v1; strict validate při načtení).
			"outfit": sim.outfit.to_dict() if sim.get("outfit") != null else {},
			# C7c: denní naplňování aspirací (AspirationGoals v1; strict validate při načtení).
			"aspiration": sim.aspiration.to_dict() if sim.get("aspiration") != null else {},
			# (g) Kronika života a deník (LifeChronicle v1; strict validate při načtení, starší save = prázdná kronika).
			"chronicle": sim.chronicle.to_dict() if sim.get("chronicle") != null else {},
			# (a) Tělo podle života (BodyDrift v1; strict validate při načtení, starší save = výchozí stavba).
			"body_drift": sim.body_drift.to_dict() if sim.get("body_drift") != null else {}
		}
		out.append({"node": key, "character": world._character_records[key].to_dict(),
			"revision": int(world._character_revisions.get(key, 0)), "state": state})
	if out.is_empty() or out.size() > max_sims:
		return {"ok": false, "reason": "roster_size"}
	var objs: Array = []
	for obj in world.smart_objects:
		var users: Array = []
		for sim in obj.users:
			if is_instance_valid(sim):
				users.append(String(sim.name))
		objs.append({"tag": String(obj.object_tag), "users": users})
	var d = world.dynamics
	var dynamics := {
		"acc": d._acc, "last_friction": d._last_friction.duplicate(true),
		"last_shared": d._last_shared.duplicate(true),
		"prev_acting": d._prev_acting.duplicate(true),
		"friction_day": d._friction_day.duplicate(true),
		"morning": d._morning.duplicate(true), "cooked": d._cooked.duplicate(true),
		"stats": d.stats.duplicate(true),
		"cold_war": d.cold_war.to_dict() if d.get("cold_war") != null else {},
		"romance": d.romance.to_dict() if d.get("romance") != null else {},
		"infidelity": d.infidelity.to_dict() if d.get("infidelity") != null else {},
		"rivalry": d.rivalry.to_dict() if d.get("rivalry") != null else {},
		"career": d.career.to_dict() if d.get("career") != null else {},
		"bills": d.bills.to_dict() if d.get("bills") != null else {},
		"gambling": d.gambling.to_dict() if d.get("gambling") != null else {},
		"hustle": d.hustle.to_dict() if d.get("hustle") != null else {},
		"therapy": d.therapy.to_dict() if d.get("therapy") != null else {},
		"medication": d.medication.to_dict() if d.get("medication") != null else {},
		"privacy": d.privacy.to_dict() if d.get("privacy") != null else {},
		"disclosure": d.disclosure.to_dict() if d.get("disclosure") != null else {},
		"seen": d.seen.to_dict() if d.get("seen") != null else {},
		"territory": d.territory.to_dict() if d.get("territory") != null else {},
		"clinic": d.clinic.to_dict() if d.get("clinic") != null else {},
		"chapter_echo": d.chapter_echo.to_dict() if d.get("chapter_echo") != null else {},
		"clinic_secret": d.clinic_secret.to_dict() if d.get("clinic_secret") != null else {},
		"learned_silence": d.silence.to_dict() if d.get("silence") != null else {},
		"career_comeback": d.career_comeback.to_dict() if d.get("career_comeback") != null else {},
		"pub": d.pub.to_dict() if d.get("pub") != null else {},
		"pub_regulars": d.pub_regulars.to_dict() if d.get("pub_regulars") != null else {}
	}
	var data := {
		"version": VERSION,
		"clock": {"total_minutes": world.clock.total_minutes,
			"speed_index": world.clock.speed_index, "running": world.clock.running},
		"selected": int(world.selected), "sims": out,
		"objects": objs, "dynamics": dynamics}
	# Drby (volitelná sekce; starší uložené hry ji nemají → začne se bez drbů).
	if world.get("gossip") != null:
		data["gossip"] = world.gossip.to_dict()
	# Most ekonomika -> psychika (volitelný; sekce existuje jen když je zapnutý, jinak formát zůstává beze změny).
	if d.economy_bridge != null:
		data["economy"] = d.economy_bridge.to_dict()
	# Parcela (B1): koupené předměty a rozpočet domácnosti. Starší save sekci nemá → výchozí parcela.
	if world.get("lot") != null:
		data["lot"] = world.lot.to_dict()
	return {"ok": true, "data": data}


static func _finite_range(value: Variant, low: float, high: float) -> bool:
	if typeof(value) not in [TYPE_FLOAT, TYPE_INT]:
		return false
	var n: float = float(value)
	return is_finite(n) and n >= low and n <= high


static func _valid_ref(value: Variant, people: Dictionary, object_count: int) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	if value.is_empty():
		return true
	if value.size() != 1:
		return false
	if value.has("sim"):
		return typeof(value["sim"]) == TYPE_STRING and people.has(value["sim"])
	if value.has("object"):
		return typeof(value["object"]) == TYPE_INT and int(value["object"]) >= 0 and int(value["object"]) < object_count
	return false


static func validate_data(data: Variant, world: Node = null, max_sims: int = MAX_SIMS) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY or data.get("version", -1) != VERSION:
		return {"ok": false, "reason": "unsupported_version"}
	if typeof(data.get("clock")) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "bad_clock"}
	var clock: Dictionary = data["clock"]
	if typeof(clock.get("total_minutes")) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(clock["total_minutes"])) or float(clock["total_minutes"]) < 0.0 or float(clock["total_minutes"]) > 1.0e9:
		return {"ok": false, "reason": "bad_clock"}
	if typeof(clock.get("speed_index")) != TYPE_INT or int(clock["speed_index"]) < 0 or int(clock["speed_index"]) > 4:
		return {"ok": false, "reason": "bad_speed"}
	if typeof(clock.get("running")) != TYPE_BOOL:
		return {"ok": false, "reason": "bad_running"}
	var sims = data.get("sims")
	if typeof(sims) != TYPE_ARRAY or sims.is_empty() or sims.size() > max_sims:
		return {"ok": false, "reason": "bad_roster"}
	var nodes: Dictionary = {}
	for item in sims:
		if typeof(item) != TYPE_DICTIONARY or typeof(item.get("node")) != TYPE_STRING or typeof(item.get("state")) != TYPE_DICTIONARY or typeof(item.get("character")) != TYPE_DICTIONARY:
			return {"ok": false, "reason": "bad_agent"}
		var name: String = item["node"]
		if name == "" or name.length() > 64 or name != name.validate_node_name() or nodes.has(name):
			return {"ok": false, "reason": "invalid_name"}
		nodes[name] = true
		# Uložená postava ze starší verze schématu se nejdřív zmigruje (v8 → v9 …), pak striktně ověří.
		var migrated: Dictionary = CharacterCodec.migrate(item["character"])
		if not bool(migrated.get("ok", false)):
			return {"ok": false, "reason": "invalid_character"}
		var char_result: Dictionary = CharacterValidator.validate(migrated["data"], {"mode": "strict"})
		if not bool(char_result.get("ok", false)):
			return {"ok": false, "reason": "invalid_character"}
		var state: Dictionary = item["state"]
		if typeof(state.get("position")) != TYPE_VECTOR3 or typeof(state.get("rotation")) != TYPE_VECTOR3 or typeof(state.get("rng_state")) != TYPE_INT:
			return {"ok": false, "reason": "bad_agent_state"}
		if typeof(state.get("state")) != TYPE_INT or int(state["state"]) not in [0, 1, 2]:
			return {"ok": false, "reason": "bad_action_state"}
		if not _finite_range(item.get("revision"), 0.0, 1.0e8) or not _finite_range(state.get("seed"), 0.0, 9.22e18):
			return {"ok": false, "reason": "bad_revision_or_seed"}
		var pos: Vector3 = state["position"]
		var rot: Vector3 = state["rotation"]
		for component in [pos.x, pos.y, pos.z, rot.x, rot.y, rot.z]:
			if not _finite_range(component, -1.0e4, 1.0e4):
				return {"ok": false, "reason": "bad_transform"}
		# Missing destination retains the existing v1 fallback to position.
		var destination = state.get("target_point", state["position"])
		if typeof(destination) != TYPE_VECTOR3:
			return {"ok": false, "reason": "bad_target_point"}
		for component in [destination.x, destination.y, destination.z]:
			if not _finite_range(component, -1.0e4, 1.0e4):
				return {"ok": false, "reason": "bad_target_point"}
		for part in ["needs", "mood", "mental", "ledger", "sensory", "vigilance", "rejection", "action"]:
			if typeof(state.get(part)) != TYPE_DICTIONARY:
				return {"ok": false, "reason": "bad_" + part}
		if typeof(state.get("player_queue")) != TYPE_ARRAY or state["player_queue"].size() > 3:
			return {"ok": false, "reason": "bad_queue"}
		var needs: Dictionary = state["needs"]
		if typeof(needs.get("values")) != TYPE_DICTIONARY or typeof(needs.get("decay_mult")) != TYPE_DICTIONARY:
			return {"ok": false, "reason": "bad_needs"}
		for need in ["hunger", "energy", "hygiene", "fun", "social", "comfort"]:
			if not _finite_range(needs["values"].get(need), 0.0, 100.0) or not _finite_range(needs["decay_mult"].get(need), 0.0, 100.0):
				return {"ok": false, "reason": "bad_needs"}
		var mind: Dictionary = state["mental"]
		if not _finite_range(mind.get("stress"), 0.0, 100.0) or not _finite_range(mind.get("arousal"), 0.0, 100.0):
			return {"ok": false, "reason": "bad_mind"}
		if not _finite_range(mind.get("positive_arousal", 0.0), 0.0, 100.0) or not _finite_range(mind.get("threat"), 0.0, 1.0):
			return {"ok": false, "reason": "bad_mind"}
		# v1 saves from before the emotional layer have no emotions key.
		# New data is strictly validated *before* deleting the old household.
		if state.has("emotions") and not EmotionalState.validate_snapshot(state["emotions"]):
			return {"ok": false, "reason": "bad_emotions"}
		# Old H4 saves lack this field; new saves must match authoritative age.
		if state.has("intimacy") and not IntimacyState.validate_snapshot(state["intimacy"]):
			return {"ok": false, "reason": "bad_intimacy"}
		# Starší uložené hry rozšíření psychiky nemají (postava pak začne s čistým stavem).
		if state.has("psyche_ext") and not PsycheExt.validate_snapshot(state["psyche_ext"]):
			return {"ok": false, "reason": "bad_psyche_ext"}
		if state.has("intimacy") and int(state["intimacy"]["age"]) != int(item["character"]["body"]["age"]):
			return {"ok": false, "reason": "intimacy_age_mismatch"}
		if typeof(state["mood"].get("moodlets")) != TYPE_ARRAY or state["mood"]["moodlets"].size() > 512:
			return {"ok": false, "reason": "bad_mood"}
		if int(state["state"]) != 0 and not state["action"].has("id"):
			return {"ok": false, "reason": "missing_action"}
		if not _finite_range(state.get("action_elapsed"), 0.0, 1.0e7) or not _finite_range(state.get("walk_elapsed"), 0.0, 1.0e7):
			return {"ok": false, "reason": "bad_elapsed"}
		if not _finite_range(state.get("think_cooldown"), -1.0e7, 1.0e7):
			return {"ok": false, "reason": "bad_cooldown"}
	if data.has("gossip") and not GossipNetwork.validate_snapshot(data["gossip"]):
		return {"ok": false, "reason": "bad_gossip"}
	if data.has("lot") and LotGrid.validate_snapshot(data["lot"]) != "":
		return {"ok": false, "reason": "bad_lot"}
	var objs = data.get("objects")
	if typeof(objs) != TYPE_ARRAY or typeof(data.get("dynamics")) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "bad_environment"}
	if objs.size() > 256:
		return {"ok": false, "reason": "bad_environment"}
	# (a) Vlastní místa: sekce je volitelná (starší save), ale když je neprázdná, musí projít přísnou kontrolou.
	var terr_d = data["dynamics"].get("territory", {})
	if not (typeof(terr_d) == TYPE_DICTIONARY and (terr_d as Dictionary).is_empty()) and TerritoryS.validate_snapshot(terr_d) != "":
		return {"ok": false, "reason": "bad_territory"}
	# (g) Ozvěna kapitol: volitelná sekce (starší save), neprázdná musí projít přísnou kontrolou.
	var echo_d = data["dynamics"].get("chapter_echo", {})
	if not (typeof(echo_d) == TYPE_DICTIONARY and (echo_d as Dictionary).is_empty()) and ChapterEchoS.validate_snapshot(echo_d) != "":
		return {"ok": false, "reason": "bad_chapter_echo"}
	# (c) Tajemství z čekárny: volitelná sekce (starší save), neprázdná musí projít přísnou kontrolou.
	var cs_d = data["dynamics"].get("clinic_secret", {})
	if not (typeof(cs_d) == TYPE_DICTIONARY and (cs_d as Dictionary).is_empty()) and ClinicSecretS.validate_snapshot(cs_d) != "":
		return {"ok": false, "reason": "bad_clinic_secret"}
	# (g) Naučené mlčení: volitelná sekce (starší save), neprázdná musí projít přísnou kontrolou.
	var ls_d = data["dynamics"].get("learned_silence", {})
	if not (typeof(ls_d) == TYPE_DICTIONARY and (ls_d as Dictionary).is_empty()) and LearnedSilenceS.validate_snapshot(ls_d) != "":
		return {"ok": false, "reason": "bad_learned_silence"}
	# (g) Comeback v kariéře: volitelná sekce (starší save), neprázdná musí projít přísnou kontrolou.
	var cc_d = data["dynamics"].get("career_comeback", {})
	if not (typeof(cc_d) == TYPE_DICTIONARY and (cc_d as Dictionary).is_empty()) and CareerComebackS.validate_snapshot(cc_d) != "":
		return {"ok": false, "reason": "bad_career_comeback"}
	# (b) Hospoda U Viaduktu: volitelná sekce (starší save), neprázdná musí projít přísnou kontrolou.
	var pub_d = data["dynamics"].get("pub", {})
	if not (typeof(pub_d) == TYPE_DICTIONARY and (pub_d as Dictionary).is_empty()) and PubS.validate_snapshot(pub_d) != "":
		return {"ok": false, "reason": "bad_pub"}
	# Štamgasti U Viaduktu (17. 12. večer): volitelná sekce (starší save), neprázdná musí projít přísnou kontrolou.
	var regs_d = data["dynamics"].get("pub_regulars", {})
	if not (typeof(regs_d) == TYPE_DICTIONARY and (regs_d as Dictionary).is_empty()) and PubRegularsS.validate_snapshot(regs_d) != "":
		return {"ok": false, "reason": "bad_pub_regulars"}
	for item in sims:
		var state: Dictionary = item["state"]
		if not _valid_ref(state.get("target", {}), nodes, objs.size()) or not _valid_ref(state.get("social_partner", {}), nodes, objs.size()):
			return {"ok": false, "reason": "bad_target"}
		for command in state["player_queue"]:
			if typeof(command) != TYPE_DICTIONARY or typeof(command.get("action")) != TYPE_DICTIONARY or not _valid_ref(command.get("target", {}), nodes, objs.size()):
				return {"ok": false, "reason": "bad_queue"}
	for obj in objs:
		if typeof(obj) != TYPE_DICTIONARY or typeof(obj.get("tag")) != TYPE_STRING or typeof(obj.get("users")) != TYPE_ARRAY:
			return {"ok": false, "reason": "bad_environment"}
		for name in obj["users"]:
			if typeof(name) != TYPE_STRING or not nodes.has(name):
				return {"ok": false, "reason": "bad_reservation"}
	if world != null:
		# Očekávané objekty = výchozí nábytek + předměty, které obnova parcely skutečně postaví (B1).
		var exp_tags: Array = []
		var exp_caps: Array = []
		if world.has_method("lot_expected_tags"):
			var ex: Dictionary = world.lot_expected_tags(data.get("lot", {}))
			if not bool(ex["ok"]):
				return {"ok": false, "reason": "bad_lot"}
			exp_tags = ex["tags"]
			exp_caps = ex["caps"]
		else:
			for o in world.smart_objects:
				exp_tags.append(String(o.object_tag))
				exp_caps.append(int(o.capacity))
		if objs.size() != exp_tags.size():
			return {"ok": false, "reason": "changed_lot"}
		for i in objs.size():
			if typeof(objs[i]) != TYPE_DICTIONARY or String(objs[i].get("tag", "")) != String(exp_tags[i]):
				return {"ok": false, "reason": "changed_lot"}
			var occupants = objs[i].get("users")
			if typeof(occupants) != TYPE_ARRAY or occupants.size() > int(exp_caps[i]):
				return {"ok": false, "reason": "bad_reservation"}
			for person in occupants:
				if typeof(person) != TYPE_STRING or not nodes.has(person):
					return {"ok": false, "reason": "invalid_reservation"}
	return {"ok": true}


static func _restore_state(world: Node, sim: Node, data: Dictionary) -> void:
	sim.position = data["position"]
	sim.rotation = data["rotation"]
	sim.needs.from_dict(data["needs"])
	sim.mood.from_dict(data["mood"])
	sim.mental.from_dict(data["mental"])
	if data.has("emotions"):
		sim.emotions.from_dict(data["emotions"])
	if data.has("intimacy"):
		sim.intimacy.from_dict(data["intimacy"])
	sim.ledger.from_dict(data["ledger"])
	if data.has("psyche_ext"):
		sim.restore_psyche(data["psyche_ext"])
	for k in data["sensory"]:
		if k in ["hypersensitivity", "noise_sens", "crowd_sens", "joy_sens", "light_sens", "anticip_thr", "noise_habit", "crowd_habit"]:
			sim.sensory.set(k, float(data["sensory"][k]))
	for k in data["vigilance"]:
		if k in ["hypervigilance", "threat_sensitivity", "social_threat", "alertness"]:
			sim.vigilance.set(k, float(data["vigilance"][k]))
	for k in data["rejection"]:
		if k in ["reactivity", "distress", "recent_cues", "concern"]:
			sim.rejection.set(k, data["rejection"][k])
	sim.state = int(data["state"])
	sim.current_action = data["action"].duplicate(true)
	sim.target = _resolve(world, data.get("target", {}))
	sim.social_partner = _resolve(world, data.get("social_partner", {}))
	sim.target_point = data.get("target_point", sim.position)
	sim.action_elapsed = float(data.get("action_elapsed", 0.0))
	sim.walk_elapsed = float(data.get("walk_elapsed", 0.0))
	sim.think_cooldown = float(data.get("think_cooldown", 1.0))
	sim.last_action_id = String(data.get("last_action_id", ""))
	# K1: uložená během směny zůstane v práci (návrat po směně); jinak se nikdy neobnoví „pod světem“.
	if sim.has_method("restore_away"):
		var fb: Vector3 = world.work_exit().global_position if world.has_method("work_exit") else Vector3(0.0, 0.0, 12.0)
		var aw = data.get("away", false)
		sim.restore_away(typeof(aw) == TYPE_BOOL and bool(aw), data.get("away_return"), fb)
	# C5-fin: oblečení; starší save bez klíče nebo vadná data → výchozí sada z editoru.
	if sim.has_method("restore_outfit") and data.has("outfit"):
		sim.restore_outfit(data["outfit"])
	# C7c: aspirace; starší save bez klíče nebo vadná data → čerstvý denní stav (nic se nevymýšlí).
	if sim.has_method("restore_aspiration") and data.has("aspiration"):
		sim.restore_aspiration(data["aspiration"])
	if sim.has_method("restore_chronicle") and data.has("chronicle"):
		sim.restore_chronicle(data["chronicle"])
	if sim.has_method("restore_body"):
		sim.restore_body(data.get("body_drift", {}))
	for field in ["action_counts", "relationships", "last_talk", "last_tag_time", "insulted_by", "pending_complaints",
			"last_coping_result", "last_experience", "last_apology"]:
		if typeof(data.get(field)) == TYPE_DICTIONARY:
			sim.set(field, data[field].duplicate(true))
	if typeof(data.get("memories")) == TYPE_ARRAY:
		sim.memories = data["memories"].duplicate(true)
	sim.player_queue = []
	for command in data["player_queue"]:
		if typeof(command) == TYPE_DICTIONARY and typeof(command.get("action")) == TYPE_DICTIONARY:
			sim.player_queue.append({"action": command["action"].duplicate(true),
				"target": _resolve(world, command.get("target", {})),
				"hesitated": bool(command.get("hesitated", false))})
	sim.speech = String(data.get("speech", ""))
	sim.speech_until = float(data.get("speech_until", -1.0))
	sim.by_player = bool(data.get("by_player", false))
	sim._social_arousal_start = float(data.get("social_arousal_start", 0.0))
	sim._social_positive = bool(data.get("social_positive", true))
	sim._confide_dismissed = bool(data.get("confide_dismissed", false))
	sim._crowd_timer = float(data.get("crowd_timer", 0.0))
	sim._helping_me = int(data.get("helping_me", 0))
	sim._witnessed_episode = int(data.get("witnessed_episode", -1))
	# Restore RNG last: spawning and initial mood setup consume random values.
	sim.rng.state = int(data["rng_state"])
	sim.mood.evaluate(sim.needs, sim.trait_profile, sim._extra_moodlets())
	sim._detail_dirty = true
	sim._update_net(0.0)
	sim._update_visual()


## allow_authority = true jen pro ServerWorldStore (H4b): obnova na síťové autoritě, a to jen do
## PRÁZDNÉHO světa před prvním klientem (spawny jdou přes MultiplayerSpawner, nic se neruší).
static func apply(world: Node, data: Variant, allow_authority: bool = false, max_sims: int = MAX_SIMS) -> Dictionary:
	if world == null or world.net == null:
		return {"ok": false, "reason": "offline_only"}
	if world.net.is_networked():
		if not allow_authority or not world.net.is_authority():
			return {"ok": false, "reason": "offline_only"}
		if not world.sims.is_empty():
			return {"ok": false, "reason": "server_world_not_empty"}
	var check: Dictionary = validate_data(data, world, max_sims)
	if not bool(check["ok"]):
		return check
	var previous_running: bool = world.clock.running
	world.clock.running = false
	# All validation happens before discarding the old household.
	for sim in world.sims.duplicate():
		if is_instance_valid(sim):
			sim.leave_world()
			world.unregister_sim(sim)
			sim.free()
	var prev_bridge = world.dynamics.economy_bridge
	world.dynamics = HouseholdDynamics.new()
	if data.has("economy"):
		world.dynamics.economy_bridge = EconomyBridge.from_dict(data["economy"])
	if world.dynamics.economy_bridge == null and prev_bridge != null:
		world.dynamics.economy_bridge = EconomyBridge.new(prev_bridge.cfg)   # starý save bez sekce: zapnutý přepínač zůstává
	if world.get("gossip") != null:
		world.gossip = GossipNetwork.new()
		if data.has("gossip"):
			world.gossip.from_dict(data["gossip"])
	# Parcela před postavami: rezervace objektů (druhý průchod) indexují smart_objects včetně koupených.
	if world.has_method("lot_restore"):
		var lr: Dictionary = world.lot_restore(data.get("lot", {}))
		if not bool(lr.get("ok", false)):
			push_warning("Parcelu se nepodařilo obnovit: " + String(lr.get("reason", "")))
	for item in data["sims"]:
		var st: Dictionary = item["state"]
		var created = world.spawn_character(CharacterCodec.migrate(item["character"])["data"], st["position"], int(st.get("seed", 1)), String(item["node"]))
		if created == null:
			world.clock.running = previous_running
			return {"ok": false, "reason": "spawn_failed"}
		world._character_revisions[String(created.name)] = int(item.get("revision", 0))
	# Second pass resolves cross-character references and object reservations.
	for item in data["sims"]:
		var sim = world.find_sim(String(item["node"]))
		_restore_state(world, sim, item["state"])
	for i in world.smart_objects.size():
		var obj = world.smart_objects[i]
		obj.users.clear()
		for node_name in data["objects"][i]["users"]:
			obj.users.append(world.find_sim(String(node_name)))
	var dy: Dictionary = data["dynamics"]
	for pair in [["acc", "_acc"], ["last_friction", "_last_friction"],
			["last_shared", "_last_shared"], ["prev_acting", "_prev_acting"],
			["friction_day", "_friction_day"], ["morning", "_morning"],
			["cooked", "_cooked"], ["stats", "stats"]]:
		var key: String = pair[0]
		if dy.has(key):
			world.dynamics.set(pair[1], dy[key].duplicate(true) if typeof(dy[key]) in [TYPE_ARRAY, TYPE_DICTIONARY] else dy[key])
	# Dusno/studená válka (starší uložené hry sekci nemají → začíná se bez napětí; from_dict sanitizuje).
	world.dynamics.cold_war.from_dict(dy.get("cold_war", {}))
	# Romantické vztahy (starší save bez sekce → nikdo s nikým nechodí; from_dict sanitizuje a vynutí monogamii).
	world.dynamics.romance.from_dict(dy.get("romance", {}))
	# Nevěra a podezření (starší save bez sekce → žádné románky ani podezření; from_dict sanitizuje).
	world.dynamics.infidelity.from_dict(dy.get("infidelity", {}))
	# Rivalita a pomluvy (starší save bez sekce → žádní soci; budoucí verze sekce se zahodí; from_dict sanitizuje).
	if world.dynamics.get("rivalry") != null:
		world.dynamics.rivalry.from_dict(dy.get("rivalry", {}))
	# Práce (K1; starší save bez sekce → postavy se zaregistrují znovu podle příběhu; budoucí verze se zahodí).
	if world.dynamics.get("career") != null:
		world.dynamics.career.from_dict(dy.get("career", {}))
	# Účty a dluhy ((g); starší save bez sekce → čistý start a ukotvení dnem načtení; neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("bills") != null:
		world.dynamics.bills.from_dict(dy.get("bills", {}))
	# Hazard ((g) 26. 11.; starší save bez sekce → nikdo nesázel; neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("gambling") != null:
		world.dynamics.gambling.from_dict(dy.get("gambling", {}))
	# Šedá ekonomika (K2 27. 11.; starší save bez sekce → nikdo nekšeftoval; budoucí verze se zahodí; from_dict sanitizuje).
	if world.dynamics.get("hustle") != null:
		world.dynamics.hustle.from_dict(dy.get("hustle", {}))
	if world.dynamics.get("therapy") != null:
		world.dynamics.therapy.from_dict(dy.get("therapy", {}))
	# Psychiatr a léky (6. 12. večer; starší save bez sekce → nikdo léky nebere; neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("medication") != null:
		world.dynamics.medication.from_dict(dy.get("medication", {}))
	# Soukromí za dveřmi (B4b-2; starší save bez sekce → nikdo zamčený kvůli soukromí; neplatný/budoucí snímek se zahodí;
	# záznam, kterému neodpovídá zámek na parcele, PrivacyHooks.tick zapomene).
	if world.dynamics.get("privacy") != null:
		world.dynamics.privacy.from_dict(dy.get("privacy", {}))
	# „Kdo co ví“ ((c) 8. 12.; starší save bez sekce → fasety se nasadí znovu deterministicky; neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("disclosure") != null:
		world.dynamics.disclosure.from_dict(dy.get("disclosure", {}))
	# Co z cizí skleslosti vidí lidé doma ((a) 10. 12. večer; starší save bez sekce → nikdo si zatím ničeho nevšiml,
	# nikdo nemaskuje; neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("seen") != null:
		world.dynamics.seen.from_dict(dy.get("seen", {}))
	# Vlastní místa a zvyky ((a) 12. 12. večer; starší save bez sekce → zvyky se vytvoří znovu používáním;
	# neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("territory") != null:
		world.dynamics.territory.from_dict(dy.get("territory", {}))
	# Poliklinika ((b) 13. 12. 2026; starší save bez sekce → nikdo se na klinice nepotkal, bez doporučení;
	# neplatný/budoucí snímek se zahodí).
	if world.dynamics.get("clinic") != null:
		world.dynamics.clinic.from_dict(dy.get("clinic", {}))
	# Ozvěna kapitol ((g) 13. 12. večer; starší save bez sekce → žádné jizvy k rozhovoru, pověst z drbů zůstává).
	if world.dynamics.get("chapter_echo") != null:
		world.dynamics.chapter_echo.from_dict(dy.get("chapter_echo", {}))
	# Tajemství z čekárny ((c) 14. 12.; starší save bez sekce → nikdo nic nevynesl).
	if world.dynamics.get("clinic_secret") != null:
		world.dynamics.clinic_secret.from_dict(dy.get("clinic_secret", {}))
	# Naučené mlčení ((g) 14. 12. večer; starší save bez sekce → nikdo se mlčet nenaučil).
	if world.dynamics.get("silence") != null:
		world.dynamics.silence.from_dict(dy.get("learned_silence", {}))
	# Comeback v kariéře ((g) 15. 12. večer; starší save bez sekce → nikdo nemá zádrhel ani zkušební dobu).
	if world.dynamics.get("career_comeback") != null:
		world.dynamics.career_comeback.from_dict(dy.get("career_comeback", {}))
	# Hospoda U Viaduktu (16. 12.; starší save bez sekce → nikdo tam nikdy nebyl).
	if world.dynamics.get("pub") != null:
		world.dynamics.pub.from_dict(dy.get("pub", {}))
	# Štamgasti (17. 12. večer; starší save bez sekce → nikoho neznají, seed se odvodí znovu ze jmen).
	if world.dynamics.get("pub_regulars") != null:
		world.dynamics.pub_regulars.from_dict(dy.get("pub_regulars", {}))
	world.clock.total_minutes = float(data["clock"]["total_minutes"])
	world.clock._last_hour = world.clock.get_hour()
	world.clock._last_day = world.clock.get_day()
	world.clock.set_speed(int(data["clock"]["speed_index"]))
	world.selected = clampi(int(data.get("selected", 0)), 0, maxi(world.sims.size() - 1, 0))
	world.clock.running = bool(data["clock"].get("running", previous_running))
	return {"ok": true, "restored": world.sims.size(), "day": world.clock.get_day()}


func save_slot(slot: String, data: Dictionary) -> Dictionary:
	var dst: String = _path(slot)
	if dst == "":
		return {"ok": false, "reason": "bad_slot"}
	var valid: Dictionary = validate_data(data)
	if not valid.get("ok", false):
		return valid
	var payload := var_to_bytes(data)
	if payload.is_empty() or payload.size() > MAX_BYTES - 1024:
		return {"ok": false, "reason": "size"}
	var wire := var_to_bytes({"magic": MAGIC, "version": VERSION, "sha256": _sha(payload),
		"payload": payload, "saved_unix": int(Time.get_unix_time_from_system())})
	if wire.size() > MAX_BYTES:
		return {"ok": false, "reason": "size"}
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) != OK:
		return {"ok": false, "reason": "mkdir"}
	var tmp := dst + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": "open"}
	f.store_buffer(wire)
	f.flush()
	f.close()
	var readback := _read_file(tmp)
	if not readback.get("ok", false):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		return {"ok": false, "reason": "verify"}
	# A valid previous primary is archived, never a corrupt primary.
	var previous: Dictionary = _read_file(dst)
	var backup: String = _path(slot, ".bak")
	if bool(previous.get("ok", false)):
		if FileAccess.file_exists(backup):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
		if DirAccess.rename_absolute(ProjectSettings.globalize_path(dst), ProjectSettings.globalize_path(backup)) != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
			return {"ok": false, "reason": "backup_failed"}
	elif FileAccess.file_exists(dst):
		# Never DELETE a possibly valid primary on a transient read failure.
		# Quarantine it before replacement, keep an existing valid .bak.
		var invalid: String = _path(slot, ".invalid")
		if FileAccess.file_exists(invalid):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid)) != OK:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
				return {"ok": false, "reason": "quarantine_failed"}
		if DirAccess.rename_absolute(ProjectSettings.globalize_path(dst), ProjectSettings.globalize_path(invalid)) != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
			return {"ok": false, "reason": "quarantine_failed"}
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(dst)) != OK:
		if not FileAccess.file_exists(dst):
			if bool(previous.get("ok", false)) and FileAccess.file_exists(backup):
				DirAccess.rename_absolute(ProjectSettings.globalize_path(backup), ProjectSettings.globalize_path(dst))
			elif FileAccess.file_exists(_path(slot, ".invalid")):
				DirAccess.rename_absolute(ProjectSettings.globalize_path(_path(slot, ".invalid")), ProjectSettings.globalize_path(dst))
		return {"ok": false, "reason": "replace_failed"}
	return {"ok": true, "slot": slot, "bytes": wire.size(), "path": dst}


func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "missing"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "open"}
	var length: int = f.get_length()
	if length < 32 or length > MAX_BYTES:
		return {"ok": false, "reason": "size"}
	var wire: PackedByteArray = f.get_buffer(length)
	if wire.size() != length:
		return {"ok": false, "reason": "truncated"}
	# allow_objects=false: hostile saves may NOT create arbitrary Godot Objects.
	var envelope = bytes_to_var(wire)
	if typeof(envelope) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "format"}
	if envelope.get("magic") != MAGIC or envelope.get("version") != VERSION:
		return {"ok": false, "reason": "unsupported_version"}
	if typeof(envelope.get("payload")) != TYPE_PACKED_BYTE_ARRAY:
		return {"ok": false, "reason": "format"}
	var payload: PackedByteArray = envelope["payload"]
	if payload.size() <= 0 or payload.size() > MAX_BYTES or envelope.get("sha256") != _sha(payload):
		return {"ok": false, "reason": "checksum"}
	var decoded = bytes_to_var(payload)
	var valid: Dictionary = validate_data(decoded)
	if not valid.get("ok", false):
		return valid
	return {"ok": true, "data": decoded}


func load_slot(slot: String) -> Dictionary:
	var primary: String = _path(slot)
	if primary == "":
		return {"ok": false, "reason": "bad_slot"}
	var r := _read_file(primary)
	if bool(r.get("ok", false)):
		r["source"] = "primary"
		return r
	var backup := _read_file(_path(slot, ".bak"))
	if bool(backup.get("ok", false)):
		backup["source"] = "backup"
		return backup
	return {"ok": false, "reason": String(r.get("reason", "missing")),
		"backup_reason": String(backup.get("reason", "missing"))}
