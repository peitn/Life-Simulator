extends "res://tests/test_base.gd"
## ClinicSecret v1.1 (15. 12. 2026, review Grok #710): „Říct to oběti“ (tell_victim_defend / _neutral / _cold),
## útlum opakovaného vynášení téhož soka a odsouzení oběti posluchačem, ze kterého vynášeč nic nemá.
## Jednotky: tell_block (pořadí důvodů, self-reveal se dál neříká, už řečeno, zdroj mimo hru), tell (zápis do rep /
## exposed, žádný hod, limity, nesmysly), útlum (listener_p, resolve na 2000 hodech, ai_p), snímek se statistikou „told“
## (zpětně kompatibilní).
## Scéna se skutečným světem: server ověřuje přes NetSession (kdo neslyšel, nezletilí, vypnutá témata, spí/pryč, cizí
## akce, nesmyslné cíle), dopady podle tónu, veřejně nic o klinice, žádný drb, PvP úrovně, odsouzení oběti bez zisku pro
## vynášeče, útlum sebe-přiživení rivality, soukromé řádky jen zúčastněným, uložení hry.
## Spuštění: godot_run scene=res://tests/test_clinic_tell.tscn
const ClinicSecret := preload("res://scripts/sim/clinic_secret.gd")
const ClinicSecretHooks := preload("res://scripts/sim/clinic_secret_hooks.gd")
const ServerRules := preload("res://scripts/net/server_rules.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")

var clock: Node
var settings: Node
const SECRET_WORDS := ["poliklin", "terap", "psychiat", "cvok", "krizov", "klinik"]
const TELLS := ["tell_victim_defend", "tell_victim_neutral", "tell_victim_cold"]


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_tell()
	_units_repeat()
	_units_snapshot()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_clinic_tell")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


static func _tctx(alive := true) -> Dictionary:
	return {"content": true, "ages": {"l": 30, "v": 30}, "source_alive": alive}


static func _leaks(text: String) -> bool:
	var t := text.to_lower()
	for w in SECRET_WORDS:
		if t.find(w) >= 0:
			return true
	return false


# ------------------------------------------------------------------ říct oběti (data)
func _units_tell() -> void:
	section("Kdo smí oběti říct, kdo ji vynesl")
	var c := ClinicSecret.new(11)
	check(c.tell_block("L", "V", _tctx()) == "nothing", "nic neslyšel(a): není co říct")
	c.resolve("A", "L", "V", {"heard_only": true}, T(1))
	check(c.tell_source("L", "V") == "A" and c.tell_block("L", "V", _tctx()) == "", "slyšel(a) od A: smí")
	check(c.tell_block("L", "L", _tctx()) == "self" and c.tell_block("", "V", _tctx()) == "self"
		and c.tell_block("L|x", "V", _tctx()) == "self", "sám sobě / neplatné jméno: ne")
	var m := _tctx()
	m["ages"] = {"l": 30, "v": 17}
	check(c.tell_block("L", "V", m) == "minor", "nezletilá oběť: ne")
	m["ages"] = {"l": 16, "v": 30}
	check(c.tell_block("L", "V", m) == "minor", "nezletilý posluchač: ne")
	var off := _tctx()
	off["content"] = false
	check(c.tell_block("L", "V", off) == "content", "vypnutá témata: ne")
	check(c.tell_block("L", "V", _tctx(false)) == "nothing", "vynášeč už není ve hře: ne")
	check(c.tell_block("A", "V", _tctx()) == "nothing", "vynášeč sám nemá od koho (není posluchač)")
	# Self-reveal: posluchač si domyslel, že vynášeč tam byl taky – to se dál neříká (není od koho, je to domněnka).
	c._learn("K", "A", "", T(1))
	check(c.tell_block("K", "A", _tctx()) == "nothing", "domněnka (self-reveal) se oběti neříká")
	var st0: int = c.rng.state
	var r: Dictionary = c.tell("L", "V", "defend", T(1, 10))
	check(not r.is_empty() and String(r["by"]) == "A" and not bool(r["known_before"]), "řekl(a) – zdroj A", str(r))
	check(c.rng.state == st0, "žádný hod (rozhodl(a) se hráč(ka), ne náhoda)")
	check(c.was_exposed_by("V", "A") and (c.outs["A>V"]["rep"] as Array).has("L") and int(c.stats["told"]) == 1,
		"oběť ví, kdo ji vynesl; zapsáno, kdo jí to řekl")
	check(c.tell_block("L", "V", _tctx()) == "told" and c.tell("L", "V", "neutral", T(1, 11)).is_empty(), "podruhé: už řečeno")
	c.resolve("A", "M", "V", {"heard_only": true}, T(2))
	var r2: Dictionary = c.tell("M", "V", "cold", T(2, 1))
	check(bool(r2.get("known_before", false)), "druhý posluchač: oběť už to věděla")
	check(c.tell("M", "V", "angry", T(2)).is_empty() and c.tell("N", "V", "defend", T(2)).is_empty()
		and c.tell("L", "V", "defend", NAN).is_empty(), "nesmysly (tón, kdo neslyšel, NaN): nic")
	section("Záznam vynesení vypadl z limitu")
	var e := ClinicSecret.new(2)
	e.resolve("A", "L", "V", {"heard_only": true}, T(1))
	e.outs.clear()
	var r3: Dictionary = e.tell("L", "V", "neutral", T(1, 5))
	check(not r3.is_empty() and ClinicSecret.validate_snapshot(e.to_dict()) == "", "obnoví minimální platný záznam")
	section("Limity")
	var big := ClinicSecret.new(3)
	for i in ClinicSecret.MAX_OUTS + 40:
		big.resolve("A%d" % i, "L%d" % i, "V%d" % i, {"heard_only": true}, T(1) + float(i))
		big.tell("L%d" % i, "V%d" % i, "defend", T(1) + float(i) + 0.5)
	check(big.outs.size() <= ClinicSecret.MAX_OUTS and big.exposed.size() <= ClinicSecret.MAX_OUTS
		and ClinicSecret.validate_snapshot(big.to_dict()) == "", "limity drží a snímek je platný (%d/%d)" % [big.outs.size(), big.exposed.size()])
	section("Texty bloků")
	for code in ["again", "nothing", "told"]:
		var t := ClinicSecret.block_text(code)
		check(t != "Tohle teď nejde." and not _leaks(t), "%s: %s" % [code, t])


# ------------------------------------------------------------------ útlum
func _units_repeat() -> void:
	section("Útlum opakovaného vynášení téhož soka")
	var p0 := ClinicSecret.listener_p({"care": 0.3, "stigma": 0.3})
	var p1 := ClinicSecret.listener_p({"care": 0.3, "stigma": 0.3, "repeat": 1.0})
	var p3 := ClinicSecret.listener_p({"care": 0.3, "stigma": 0.3, "repeat": 3.0})
	var p9 := ClinicSecret.listener_p({"care": 0.3, "stigma": 0.3, "repeat": 9.0})
	check(float(p1["condemn"]) > float(p0["condemn"]) and float(p3["condemn"]) > float(p1["condemn"]),
		"posluchač pozná tažení: %.2f → %.2f → %.2f" % [p0["condemn"], p1["condemn"], p3["condemn"]])
	check(is_equal_approx(float(p9["condemn"]), float(p3["condemn"])) and float(p9["condemn"]) <= ClinicSecret.CONDEMN_MAX,
		"strop REPEAT_MAX a CONDEMN_MAX")
	check(float(p3["condemn"]) + float(p3["judge"]) <= 1.0 + 1e-9, "součet pravděpodobností ≤ 1")
	var junk := ClinicSecret.listener_p({"repeat": NAN})
	check(is_equal_approx(float(junk["condemn"]), float(ClinicSecret.listener_p({})["condemn"])), "NaN opakování = 0")
	# Stejné vstupy, 2000 hodů: první vynesení vs. druhé (jiný posluchač).
	var c := ClinicSecret.new(5)
	var first := 0
	var second := 0
	var inp := {"care": 0.3, "stigma": 0.3}
	var reps_ok := true
	for i in 1000:
		var r1: Dictionary = c.resolve("A%d" % i, "L%d" % i, "V%d" % i, inp, T(1))
		var r2: Dictionary = c.resolve("A%d" % i, "K%d" % i, "V%d" % i, inp, T(5))
		reps_ok = reps_ok and int(r1["repeat"]) == 0 and int(r2["repeat"]) == 1
		first += 1 if String(r1["outcome"]) == "condemned" else 0
		second += 1 if String(r2["outcome"]) == "condemned" else 0
	check(reps_ok, "resolve vrací, kolikáté vynesení to je")
	check(second > first + 60, "podruhé vynášeče prokoukne víc posluchačů (%d vs %d z 1000)" % [second, first])
	var a0 := ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9})
	var a1 := ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9, "repeat": 1.0})
	var a2 := ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9, "repeat": 2.0})
	check(a0 > a1 and a1 > a2 and is_equal_approx(a1, a0 * 0.5), "AI láká čím dál míň (%.3f → %.3f → %.3f)" % [a0, a1, a2])
	check(ClinicSecret.ai_p({"honesty": 0.05, "heat": 0.9, "repeat": INF}) >= 0.0, "nesmysly nespadnou")
	var g := ClinicSecret.new(1)
	g.resolve("A", "L", "V", {}, T(1))
	var ctx := {"met": true, "content": true, "ages": {"a": 30, "l": 30, "v": 30}, "now": T(2)}
	check(g.out_block("A", "K", "V", ctx) == "again", "stejný sok do 3 dnů: again")
	ctx["now"] = T(4, 10)
	check(g.out_block("A", "K", "V", ctx) == "", "po 3 dnech znovu")
	ctx["now"] = T(1, 15)
	check(g.out_block("A", "K", "V", ctx) == "not_now", "obecný odstup má přednost (stálá hláška)")


# ------------------------------------------------------------------ snímek
func _units_snapshot() -> void:
	section("Snímek (v2 od 16. 12. – schránka zpráv), statistika „told“ zpětně kompatibilní")
	var c := ClinicSecret.new(21)
	c.resolve("A", "L", "V", {"heard_only": true}, T(1))
	c.tell("L", "V", "defend", T(1, 2))
	var snap := c.to_dict()
	check(int(snap["v"]) == ClinicSecret.VERSION and int(snap["stats"]["told"]) == 1 and ClinicSecret.validate_snapshot(snap) == "", "platný snímek se „told“")
	var f := ClinicSecret.new(9)
	check(f.from_dict(JSON.parse_string(JSON.stringify(snap))) and JSON.stringify(f.to_dict()) == JSON.stringify(snap), "round trip")
	var old: Dictionary = snap.duplicate(true)
	old["stats"].erase("told")
	var h := ClinicSecret.new(9)
	check(ClinicSecret.validate_snapshot(old) == "" and h.from_dict(old) and int(h.stats["told"]) == 0,
		"starší snímek bez „told“ projde, počítadlo začne od nuly")
	var bad: Dictionary = snap.duplicate(true)
	bad["stats"]["told"] = -1
	check(ClinicSecret.validate_snapshot(bad) != "", "záporné počítadlo odmítnuto")


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	var hh: Array = Main.HOUSEHOLD.duplicate(true)
	hh.append({"uid": "c5ec00000000001d", "identity": {"first_name": "Karel", "last_name": "Dvořák", "grammar": "m",
		"gender_identity": "muz"}, "body": {"age": 41}, "personality": {"traits": ["knihomol"]}})
	Main.household_override = hh
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "TellWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "clinic_secret": true,
		"save_directory": "user://test-clinictell-%d" % OS.get_process_id()}
	add_child(w)
	Main.household_override = []
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	return w


func _idle(list: Array) -> void:
	for s in list:
		s.player_queue.clear()
		s.command({"id": "cancel"}, null)
		s.state = 0
		s.current_action = {}
		s.think_cooldown = 1.0e9
		s.needs.values["energy"] = 90.0


## Odehraje příkaz hráče přes NetSession až do konce akce; vrací [chyba serveru, proběhla akce?, únik do veřejného].
func _play(w, actor, target, action_id: String) -> Array:
	var err: String = w.net.handle_command(0, String(actor.name), action_id, String(target.name))
	if err != "":
		return [err, false, false]
	var leak := false
	var saw := false
	for i in 150:
		clock.advance(1.0)
		var pub := "%s %s %s %s" % [actor.net_label, actor.net_speech, target.net_label, target.net_speech]
		leak = leak or _leaks(pub)
		if String(actor.current_action.get("id", "")) == action_id:
			saw = true
		if saw and String(actor.current_action.get("id", "")) != action_id:
			break
	return ["", saw, leak]


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(83)
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 4, "aspoň čtyři dospělí (%d)" % adults.size())
	if adults.size() < 4:
		return
	var a = adults[0]
	var l = adults[1]
	var v = adults[2]
	var k = adults[3]
	var an := String(a.sim_name)
	var ln := String(l.sim_name)
	var vn := String(v.sim_name)
	var kn := String(k.sim_name)
	var sec = w.dynamics.clinic_secret
	w.clinic_secret_ai = false
	_idle([a, l, v, k])
	var now := float(clock.total_minutes)
	w.dynamics.rivalry.feel(an, vn, "status", 0.7, now)
	w.dynamics.clinic.note_meet(an, vn, now)
	for t in TELLS:
		var act: Dictionary = ActionLibrary.get_action(t)
		check(not act.is_empty() and bool(act.get("player_only", false)) and bool(act.get("clinic_tell", false))
			and String(act.get("content", "")) == "mental_health" and not _leaks(String(act.get("public_label", "x poliklin"))),
			"%s: player_only, obsah duševního zdraví, veřejně neutrální" % t)
	check(ServerRules.action_tier("tell_victim_cold") == ServerRules.TIER_SOFT
		and ServerRules.action_tier("tell_victim_defend") == ServerRules.TIER_NONE
		and ServerRules.action_tier("tell_victim_neutral") == ServerRules.TIER_NONE, "PvP: s odstupem = mírné, jinak bez konfliktu")

	section("Server: kdo neslyšel, nemá co říct")
	check(w.clinic_tell_command_block(l, v, "tell_victim_defend") == "nothing", "posluchač zatím nic neví")
	check(w.net.handle_command(0, String(l.name), "tell_victim_defend", String(v.name)) == l.gendered(ClinicSecret.block_text("nothing")),
		"NetSession odmítne s vysvětlením")
	# Hráč-posluchač: vynesení „jen slyší“ (heard_only) – nic se oběti automaticky neřekne.
	sec.resolve(an, ln, vn, {"heard_only": true}, now)
	check(sec.tell_source(ln, vn) == an and w.clinic_tell_command_block(l, v, "tell_victim_defend") == "", "slyšel(a) od vynášeče: smí")
	check(w.clinic_tell_command_block(k, v, "tell_victim_defend") == "nothing", "kdo neslyšel: ne")
	check(w.clinic_tell_command_block(l, a, "tell_victim_defend") == "nothing", "jiná oběť (o vynášeči nic neví): ne")
	check(w.clinic_tell_command_block(l, v, "out_clinic") == "unknown", "cizí akce: ne")
	check(w.net.handle_command(0, String(l.name), "tell_victim_defend", String(l.name)) != "", "sám sobě: odmítnuto")
	var junk_ok := true
	for tg in ["", "x".repeat(300), "neexistuje", "../" + String(v.name)]:
		junk_ok = junk_ok and w.net.handle_command(0, String(l.name), "tell_victim_neutral", tg) != ""
	check(junk_ok, "nesmyslné cíle odmítnuty")
	var vage: int = v.intimacy.age
	v.intimacy.age = 17
	check(w.clinic_tell_command_block(l, v, "tell_victim_defend") == "minor", "nezletilá oběť: ne")
	v.intimacy.age = vage
	settings.set_value("mental_health", "off", false)
	check(w.clinic_tell_command_block(l, v, "tell_victim_defend") == "content", "vypnutá témata: ne")
	check(w.net.handle_command(0, String(l.name), "tell_victim_defend", String(v.name)) != "", "vypnutá témata: server akci vůbec nepřijme")
	settings.set_value("mental_health", "full", false)
	v.away = true
	check(w.clinic_tell_command_block(l, v, "tell_victim_defend") == "busy", "oběť pryč: teď ne")
	v.away = false

	section("Zastat se")
	var rumors0: int = w.gossip.rumors.size()
	var therapy0 := JSON.stringify(w.dynamics.therapy.to_dict())
	var rel_va0 := float(v.relationships.get(an, 0.0))
	var rel_vl0 := float(v.relationships.get(ln, 0.0))
	var rel_la0 := float(l.relationships.get(an, 0.0))
	var stress0 := float(v.mental.stress)
	var res := _play(w, l, v, "tell_victim_defend")
	check(String(res[0]) == "" and bool(res[1]), "příkaz přijat a proběhl", str(res[0]))
	check(not bool(res[2]), "veřejně nic o klinice (%s / %s)" % [l.net_label, v.net_speech])
	check(sec.was_exposed_by(vn, an) and (sec.outs[an + ">" + vn]["rep"] as Array).has(ln), "oběť ví, kdo ji vynesl, a od koho to ví")
	check(float(v.relationships.get(an, 0.0)) < rel_va0 and float(v.mental.stress) > stress0, "vztah k vynášeči dolů, stres nahoru")
	check(float(v.relationships.get(ln, 0.0)) > rel_vl0 and v.mood.has_moodlet("zastal_se"), "opora od toho, kdo se zastal")
	check(float(l.relationships.get(an, 0.0)) <= rel_la0 + ClinicSecretHooks.TELL_DEFEND_REL_A + 0.1, "posluchač si o vynášeči myslí své (vztahy během akce mírně vyhasínají)")
	check(w.gossip.rumors.size() == rumors0, "žádný drb")
	check(JSON.stringify(w.dynamics.therapy.to_dict()) == therapy0, "terapie oběti beze změny")
	var vm := false
	for mm in v.memories:
		vm = vm or String(mm["text"]).find(String(a.first_name())) >= 0 and String(mm["text"]).find("poliklin") >= 0
	check(vm, "oběť si soukromě pamatuje, kdo za tím stojí")
	check(w.clinic_tell_command_block(l, v, "tell_victim_neutral") == "told", "podruhé: už řečeno")
	check(w.net.handle_command(0, String(l.name), "tell_victim_neutral", String(v.name)) == l.gendered(ClinicSecret.block_text("told")),
		"server odmítne s vysvětlením")
	var pl := "\n".join(ClinicSecretHooks.private_lines(w, l))
	check(pl.find("Řekl") >= 0 and pl.find("(a)") < 0, "soukromý řádek posluchače (rod vyřešen)", pl)

	section("S odstupem: oběť pozná, že se posluchač přidal ke stigmatu")
	_idle([a, l, v, k])
	sec.resolve(an, kn, vn, {"heard_only": true}, float(clock.total_minutes))
	var rel_vk0 := float(v.relationships.get(kn, 0.0))
	var rel_kv0 := float(k.relationships.get(vn, 0.0))
	var res2 := _play(w, k, v, "tell_victim_cold")
	check(String(res2[0]) == "" and bool(res2[1]) and not bool(res2[2]), "proběhlo, veřejně nic", str(res2[0]))
	check(float(v.relationships.get(kn, 0.0)) <= rel_vk0 + ClinicSecretHooks.JUDGED_VICTIM_REL + 0.1, "vztah oběti k posluchači dolů")
	check(float(k.relationships.get(vn, 0.0)) <= rel_kv0 + ClinicSecretHooks.TELL_COLD_REL_V + 0.1, "posluchač se sám odtáhne")
	var cold_mem := false
	var twice := false
	for mm in v.memories:
		cold_mem = cold_mem or String(mm["text"]).find("myslí svoje") >= 0
		twice = twice or String(mm["text"]).find("Už podruhé") >= 0
	check(cold_mem and twice, "oběť si pamatuje chladný tón i to, že to slyší podruhé")

	section("Odsouzení oběti posluchačem: vynášeč z toho nic nemá")
	_idle([a, l, v, k])
	k.trait_profile = ["brucoun", "cynik", "acc_grandiosity"]
	var judged := 0
	var uneasy := 0
	var jd := 0.0
	var ud := 0.0
	for i in 80:
		sec.known.erase(kn + "|" + vn)
		sec.outs.erase(an + ">" + vn)
		sec.last_t.erase(an)
		k.relationships[vn] = -20.0
		k.relationships[an] = 0.0
		var ev: Dictionary = ClinicSecretHooks.start(w, a, k, "out_clinic")
		var oc := String(ev.get("outcome", ""))
		var d := float(k.relationships.get(an, 0.0))
		if oc == "judged":
			judged += 1
			jd = minf(jd, d) if judged > 1 else d
		elif oc == "uneasy":
			uneasy += 1
			ud = maxf(ud, d) if uneasy > 1 else d
	check(judged > 0 and uneasy > 0, "obě reakce nastaly (odsouzení oběti %d×, rozpaky %d×)" % [judged, uneasy])
	check(judged == 0 or jd <= ClinicSecretHooks.JUDGED_REL_A + 1e-6, "i když posluchač oběť odsoudí, o vynášeči si myslí své (%.1f)" % jd)
	check(judged == 0 or uneasy == 0 or jd < ud, "víc než při pouhých rozpacích (%.1f < %.1f)" % [jd, ud])
	section("Oběť, které to řekne odsuzující posluchač")
	var rel_vk1 := float(v.relationships.get(kn, 0.0))
	ClinicSecretHooks._victim_learns(w, a, k, v, "judged", 1.0, float(clock.total_minutes))
	check(float(v.relationships.get(kn, 0.0)) <= rel_vk1 + ClinicSecretHooks.JUDGED_VICTIM_REL + 1e-6, "vztah k odsuzujícímu dolů (o JUDGED_VICTIM_REL)")

	section("Útlum: rivalita se opakováním čím dál míň přiživuje")
	_idle([a, l, v, k])
	k.trait_profile = ["knihomol"]
	sec.outs.erase(an + ">" + vn)
	sec.known.erase(kn + "|" + vn)
	sec.known.erase(ln + "|" + vn)
	sec.last_t.erase(an)
	var nowr := float(clock.total_minutes)
	var h0: float = w.dynamics.rivalry.heat(an, vn, nowr)
	var e1: Dictionary = ClinicSecretHooks.start(w, a, k, "out_clinic")
	var h1: float = w.dynamics.rivalry.heat(an, vn, nowr)
	sec.outs[an + ">" + vn]["t"] = nowr - ClinicSecret.VICTIM_GAP - 1.0
	sec.last_t.erase(an)
	check(w.clinic_secret_command_block(a, l, "out_clinic") == "", "po odstupu jde znovu")
	var e2: Dictionary = ClinicSecretHooks.start(w, a, l, "out_clinic")
	var h2: float = w.dynamics.rivalry.heat(an, vn, nowr)
	check(int(e1.get("repeat", -1)) == 0 and int(e2.get("repeat", -1)) == 1, "hooks vrací pořadí vynesení (%s/%s)" % [e1.get("repeat"), e2.get("repeat")])
	check(h1 - h0 > 0.0 and h2 - h1 < h1 - h0, "sebe-přiživení rivality klesá (%.4f → %.4f)" % [h1 - h0, h2 - h1])
	check(w.clinic_secret_command_block(a, v, "out_clinic") != "" , "před obětí samotnou dál nejde")
	sec.last_t.erase(an)
	sec.known.erase(kn + "|" + vn)
	check(w.clinic_secret_command_block(a, k, "out_clinic") == "again", "hned znovu stejného soka: again (i po obecném odstupu)")

	section("Soukromí: kdo s tím nemá nic společného, nic nevidí")
	var outsider: Node = null
	for s in w.sims:
		if s != a and s != l and s != v and s != k:
			outsider = s
	if outsider != null:
		check(ClinicSecretHooks.private_lines(w, outsider).is_empty(), "nezúčastněná postava: žádné soukromé řádky")
	else:
		var tmp := ClinicSecret.new(1)
		check(tmp.private_lines("Nikdo", func(x): return x).is_empty(), "nezúčastněný: žádné soukromé řádky")
	settings.set_value("mental_health", "off", false)
	check(ClinicSecretHooks.private_lines(w, v).is_empty() and ClinicSecretHooks.private_lines(w, l).is_empty(), "vypnutá témata: nic")
	settings.set_value("mental_health", "full", false)

	section("Uložení hry")
	for s in w.sims:
		s.think_cooldown = 1.0
	var cap: Dictionary = GameSave.capture(w, true)
	check(bool(cap.get("ok", false)), "GameSave.capture", str(cap.get("reason", "")))
	var data: Dictionary = (cap.get("data", {}) as Dictionary).duplicate(true)
	var before := JSON.stringify(sec.to_dict())
	w.dynamics.clinic_secret = ClinicSecret.new()
	var ap: Dictionary = GameSave.apply(w, data.duplicate(true), true)
	check(bool(ap.get("ok", false)) and JSON.stringify(w.dynamics.clinic_secret.to_dict()) == before, "přežije uložení (včetně told)",
		str(ap).substr(0, 120))

	section("Výkon")
	var live: Array = w.sims.duplicate()
	var t0 := Time.get_ticks_usec()
	for i in 2000:
		w.clinic_tell_command_block(live[i % live.size()], live[(i + 1) % live.size()], TELLS[i % 3])
	var us := float(Time.get_ticks_usec() - t0) / 2000.0
	check(us < 200.0, "tell_command_block %.1f µs/volání" % us)
	w.queue_free()
	await get_tree().process_frame
