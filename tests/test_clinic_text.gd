extends "res://tests/test_base.gd"
## ClinicSecret v1.2 (16. 12. 2026, review Grok #716): „Napsat oběti zprávou, kdo za tím stojí“ (tell_victim_text) a
## otevřené body #716/1, 3, 4, 5.
## Jednotky: tón „text“, schránka (inbox) – doručení, propadnutí, limity, zapomenutí; snímek v2 s migrací v1; útlum
## napříč posluchači (#716/3).
## Scéna se skutečným světem: oběť pryč (práce) → zpráva dojde hned a postava nikam nechodí; oběť spí → zpráva počká a
## doručí ji tick po probuzení (s vypnutými tématy počká dál); server odmítá nesmysly; veřejně jen „Píše si na mobilu“;
## smyčka vynesení ↔ oplátka je omezená (#716/4); po „s odstupem“ přežijí vztahy, vzpomínky i schránka uložení hry
## a nezúčastněný nic nevidí (#716/5).
## Spuštění: godot_run scene=res://tests/test_clinic_text.tscn
const ClinicSecret := preload("res://scripts/sim/clinic_secret.gd")
const ClinicSecretHooks := preload("res://scripts/sim/clinic_secret_hooks.gd")
const ServerRules := preload("res://scripts/net/server_rules.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const GameSave := preload("res://scripts/save/game_save.gd")

var clock: Node
var settings: Node
const SECRET_WORDS := ["poliklin", "terap", "psychiat", "cvok", "krizov", "klinik"]
const SLEEP_ACT := {"id": "sleep", "label": "Spí", "tags": ["sleep"], "duration": 480.0, "object": ""}


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_text()
	_units_inbox()
	_units_snapshot()
	_units_cross_listener()
	await _scene()
	settings.reset()
	clock.running = false
	finish("test_clinic_text")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


static func _tctx() -> Dictionary:
	return {"content": true, "ages": {"l": 30, "v": 30}, "source_alive": true}


static func _leaks(text: String) -> bool:
	var t := text.to_lower()
	for w in SECRET_WORDS:
		if t.find(w) >= 0:
			return true
	return false


static func _yes(_n: String) -> bool:
	return true


static func _no(_n: String) -> bool:
	return false


# ------------------------------------------------------------------ tón „text“
func _units_text() -> void:
	section("Zpráva: oběť vzhůru → dozví se hned")
	var c := ClinicSecret.new(3)
	c.resolve("A", "L", "V", {"heard_only": true}, T(1))
	var st0: int = c.rng.state
	var r: Dictionary = c.tell("L", "V", "text", T(1, 10), true)
	check(not r.is_empty() and String(r["by"]) == "A" and not bool(r["queued"]), "doručeno hned", str(r))
	check(c.was_exposed_by("V", "A") and int(c.stats["texted"]) == 1 and int(c.stats["told"]) == 1, "oběť ví; statistiky texted/told")
	check(c.rng.state == st0, "žádný hod")
	check(c.tell_block("L", "V", _tctx()) == "told", "podruhé: už napsáno")
	section("Odložené doručení jen pro zprávu")
	var d := ClinicSecret.new(4)
	d.resolve("A", "L", "V", {"heard_only": true}, T(1))
	check(d.tell("L", "V", "defend", T(1), false).is_empty(), "osobní tón nejde odložit")
	check(d.tell("L", "V", "text", NAN, false).is_empty() and d.tell("L", "V", "šepot", T(1)).is_empty(), "nesmysly: nic")
	check(d.inbox.is_empty() and not d.was_exposed_by("V", "A"), "po nesmyslech beze změny")


# ------------------------------------------------------------------ schránka
func _units_inbox() -> void:
	section("Schránka: oběť spí")
	var c := ClinicSecret.new(5)
	c.resolve("A", "L", "V", {"heard_only": true}, T(1))
	var r: Dictionary = c.tell("L", "V", "text", T(1, 23), false)
	check(not r.is_empty() and bool(r["queued"]) and c.pending("V", "L"), "zpráva čeká", str(r))
	check(not c.was_exposed_by("V", "A") and int(c.stats["told"]) == 0 and int(c.stats["texted"]) == 1, "oběť zatím neví")
	check(c.tell_block("L", "V", _tctx()) == "told" and c.tell("L", "V", "text", T(1, 23, 5), false).is_empty(),
		"druhá zpráva téže oběti nejde (už odesláno)")
	var lines := "\n".join(c.private_lines("L", func(x): return x))
	check(lines.find("nečetl") >= 0, "posluchač vidí, že to zatím nečetl(a)", lines)
	var vl := "\n".join(c.private_lines("V", func(x): return x))
	check(vl.find("A") < 0, "oběť v soukromých řádcích nic nevidí, dokud nečte", vl)
	var got: Array = c.take_inbox("V", T(2, 7), _yes)
	check(got.size() == 1 and String(got[0]["l"]) == "L" and String(got[0]["by"]) == "A" and not bool(got[0]["known_before"]),
		"po probuzení přečteno", str(got))
	check(c.was_exposed_by("V", "A") and not c.pending("V", "L") and int(c.stats["told"]) == 1, "oběť ví, schránka prázdná")
	check(c.take_inbox("V", T(2, 8), _yes).is_empty(), "podruhé nic")
	section("Vynášeč mezitím odešel ze hry")
	var g := ClinicSecret.new(6)
	g.resolve("A", "L", "V", {"heard_only": true}, T(1))
	g.tell("L", "V", "text", T(1, 23), false)
	check(g.take_inbox("V", T(2, 7), _no).is_empty() and not g.was_exposed_by("V", "A") and g.inbox.is_empty(),
		"zpráva o někom, kdo tu není, se zahodí")
	section("Propadnutí")
	var e := ClinicSecret.new(7)
	e.resolve("A", "L", "V", {"heard_only": true}, T(1))
	e.tell("L", "V", "text", T(1, 23), false)
	check(e.expire_inbox(T(3, 23)) == 0 and e.pending("V", "L"), "do 3 dnů vydrží")
	check(e.expire_inbox(T(4, 23, 1)) == 1 and not e.pending("V", "L") and int(e.stats["text_lost"]) == 1, "pak propadne")
	check(e.tell_block("L", "V", _tctx()) == "" and not e.was_exposed_by("V", "A"), "posluchač to může zkusit znovu, oběť nic neví")
	check(e.expire_inbox(NAN) == 0, "NaN nic nerozbije")
	section("Zapomenutí a limity")
	var f := ClinicSecret.new(8)
	f.resolve("A", "L", "V", {"heard_only": true}, T(1))
	f.tell("L", "V", "text", T(1, 23), false)
	f.forget("A")
	check(f.inbox.is_empty(), "odchod vynášeče smaže i čekající zprávu")
	var big := ClinicSecret.new(9)
	for i in ClinicSecret.MAX_INBOX + 30:
		big.resolve("A%d" % i, "L%d" % i, "V%d" % i, {"heard_only": true}, T(1) + float(i))
		big.tell("L%d" % i, "V%d" % i, "text", T(1) + float(i) + 0.5, false)
	check(big.inbox.size() <= ClinicSecret.MAX_INBOX and ClinicSecret.validate_snapshot(big.to_dict()) == "",
		"schránka má strop (%d) a snímek je platný" % big.inbox.size())
	check(int(big.stats["text_lost"]) == 30 and big.tell_block("L0", "V0", _tctx()) == "" and not big.was_exposed_by("V0", "A0"),
		"vytlačená nejstarší zpráva: posluchač to může zkusit znovu (ztraceno %d)" % int(big.stats["text_lost"]))


# ------------------------------------------------------------------ snímek v2 + migrace v1
func _units_snapshot() -> void:
	section("Snímek v2 a migrace v1")
	var c := ClinicSecret.new(21)
	c.resolve("A", "L", "V", {"heard_only": true}, T(1))
	c.tell("L", "V", "text", T(1, 2), false)
	var snap := c.to_dict()
	check(int(snap["v"]) == 2 and snap.has("inbox") and ClinicSecret.validate_snapshot(snap) == "", "v2 se schránkou je platný")
	var f := ClinicSecret.new(1)
	check(f.from_dict(JSON.parse_string(JSON.stringify(snap))) and JSON.stringify(f.to_dict()) == JSON.stringify(snap), "round trip v2 (JSON)")
	check(f.pending("V", "L"), "schránka přežije")
	var v1: Dictionary = snap.duplicate(true)
	v1.erase("inbox")
	v1["v"] = 1
	v1["stats"].erase("texted")
	v1["stats"].erase("text_lost")
	var m := ClinicSecret.new(2)
	check(ClinicSecret.validate_snapshot(v1) == "" and m.from_dict(v1), "starý snímek v1 se načte")
	check(m.inbox.is_empty() and int(m.to_dict()["v"]) == 2 and int(m.stats["texted"]) == 0, "migrace: prázdná schránka, uloží se jako v2")
	check(m.tell_source("L", "V") == "A", "ostatní stav v1 zachován")
	var bads := {}
	var b1: Dictionary = v1.duplicate(true)
	b1["inbox"] = {}
	bads["v1 se schránkou"] = b1
	var b2: Dictionary = snap.duplicate(true)
	b2.erase("inbox")
	bads["v2 bez schránky"] = b2
	var b3: Dictionary = snap.duplicate(true)
	b3["inbox"] = {"V|L": {"by": "V", "t": 1.0}}
	bads["pisatel = oběť"] = b3
	var b4: Dictionary = snap.duplicate(true)
	b4["inbox"] = {"V|L": {"by": "A", "t": INF}}
	bads["nekonečný čas"] = b4
	var b5: Dictionary = snap.duplicate(true)
	b5["inbox"] = {"V>L": {"by": "A", "t": 1.0}}
	bads["špatný klíč"] = b5
	var b6: Dictionary = snap.duplicate(true)
	b6["v"] = 3
	bads["budoucí verze"] = b6
	var b7: Dictionary = snap.duplicate(true)
	var huge := {}
	for i in ClinicSecret.MAX_INBOX + 1:
		huge["V%d|L%d" % [i, i]] = {"by": "A", "t": 1.0}
	b7["inbox"] = huge
	bads["přes strop"] = b7
	var b8: Dictionary = snap.duplicate(true)
	b8["inbox"] = {"V|L": {"by": "A", "t": 1.0, "x": 1}}
	bads["klíč navíc"] = b8
	for k in bads:
		var g := ClinicSecret.new(3)
		var before := JSON.stringify(g.to_dict())
		check(ClinicSecret.validate_snapshot(bads[k]) != "" and not g.from_dict(bads[k]) and JSON.stringify(g.to_dict()) == before,
			"odmítnuto beze změny stavu: %s" % k)


# ------------------------------------------------------------------ #716/3 útlum napříč posluchači
func _units_cross_listener() -> void:
	section("Útlum je vynášeč→oběť napříč posluchači (Grok #716/3)")
	var c := ClinicSecret.new(31)
	var ctx := {"met": true, "content": true, "ages": {"a": 30, "l": 30, "v": 30}, "now": T(1)}
	check(c.out_block("A", "L1", "V", ctx) == "", "první posluchač: jde")
	var r1: Dictionary = c.resolve("A", "L1", "V", {}, T(1))
	ctx["now"] = T(1, 22)
	check(c.out_block("A", "L2", "V", ctx) == "again", "nové ucho týž den: again (ne farmění)")
	ctx["now"] = T(3, 22)
	check(c.out_block("A", "L3", "V", ctx) == "again", "nové ucho do 3 dnů: again")
	ctx["now"] = T(4, 10)
	check(c.out_block("A", "L2", "V", ctx) == "", "po 3 dnech znovu")
	var r2: Dictionary = c.resolve("A", "L2", "V", {}, T(4, 10))
	var r3: Dictionary = c.resolve("A", "L3", "V", {}, T(8, 10))
	check(int(r1["repeat"]) == 0 and int(r2["repeat"]) == 1 and int(r3["repeat"]) == 2 and c.times_outed("A", "V") == 3,
		"počítadlo roste přes různé posluchače (%d/%d/%d)" % [r1["repeat"], r2["repeat"], r3["repeat"]])
	check(float(r3["p"]["condemn"]) > float(r1["p"]["condemn"]), "i úplně nový posluchač pozná tažení (%.2f → %.2f)" % [
		r1["p"]["condemn"], r3["p"]["condemn"]])
	check(c.times_outed("B", "V") == 0, "jiný vynášeč téže oběti má vlastní počítadlo")


# ------------------------------------------------------------------ scéna
func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 9)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	var hh: Array = Main.HOUSEHOLD.duplicate(true)
	hh.append({"uid": "c5ec00000000002a", "identity": {"first_name": "Karel", "last_name": "Dvořák", "grammar": "m",
		"gender_identity": "muz"}, "body": {"age": 41}, "personality": {"traits": ["knihomol"]}})
	hh.append({"uid": "c5ec00000000002b", "identity": {"first_name": "Eva", "last_name": "Horáková", "grammar": "f",
		"gender_identity": "zena"}, "body": {"age": 36}, "personality": {"traits": ["knihomol"]}})
	hh.append({"uid": "c5ec00000000002c", "identity": {"first_name": "Jitka", "last_name": "Malá", "grammar": "f",
		"gender_identity": "zena"}, "body": {"age": 52}, "personality": {"traits": ["knihomol"]}})
	hh.append({"uid": "c5ec00000000002d", "identity": {"first_name": "Ota", "last_name": "Beneš", "grammar": "m",
		"gender_identity": "muz"}, "body": {"age": 29}, "personality": {"traits": ["knihomol"]}})
	Main.household_override = hh
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "TextWorld%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": false, "bills": false, "clinic_secret": true,
		"save_directory": "user://test-clinictext-%d" % OS.get_process_id()}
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
		if s.away:
			s._come_back()
		s.player_queue.clear()
		s.command({"id": "cancel"}, null)
		s.state = 0
		s.current_action = {}
		s.social_partner = null
		s.think_cooldown = 1.0e9
		s.needs.values["energy"] = 90.0


func _by(w, nm: String) -> Node:
	for s in w.sims:
		if is_instance_valid(s) and String(s.sim_name) == nm:
			return s
	return null


func _sleep(s) -> void:
	s.state = s.State.ACTING
	s.current_action = SLEEP_ACT.duplicate(true)


func _mem(s, needle: String) -> bool:
	for mm in s.memories:
		if String(mm["text"]).find(needle) >= 0:
			return true
	return false


func _public_leak(w) -> bool:
	for s in w.sims:
		if _leaks("%s %s" % [s.net_label, s.net_speech]):
			return true
	return false


func _scene() -> void:
	section("Scéna: domácnost")
	var w := _world(97)
	var adults: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			adults.append(s)
	check(adults.size() >= 7, "aspoň sedm dospělých (%d)" % adults.size())
	if adults.size() < 7:
		w.queue_free()
		return
	var a = adults[0]
	var l = adults[1]
	var v = adults[2]
	var k = adults[3]
	var m = adults[4]
	var o = adults[5]
	var an := String(a.sim_name)
	var ln := String(l.sim_name)
	var vn := String(v.sim_name)
	var kn := String(k.sim_name)
	var mn := String(m.sim_name)
	var on_ := String(o.sim_name)
	var zn := String(adults[6].sim_name)
	var sec = w.dynamics.clinic_secret
	w.clinic_secret_ai = false
	_idle(w.sims)
	var now := float(clock.total_minutes)
	w.dynamics.rivalry.feel(an, vn, "status", 0.7, now)
	w.dynamics.clinic.note_meet(an, vn, now)

	section("Katalog")
	var act: Dictionary = ActionLibrary.get_action("tell_victim_text")
	check(not act.is_empty() and bool(act.get("player_only", false)) and bool(act.get("remote", false)) and bool(act.get("clinic_tell", false))
		and String(act.get("content", "")) == "mental_health" and String(act.get("object", "")) == "sim", "player_only, remote, cíl postava, obsah duševního zdraví")
	check(not _leaks(String(act.get("public_label", "poliklin"))) and String(act.get("public_id", "")) == "text_friend", "veřejně jen psaní na mobilu")
	check(ServerRules.action_tier("tell_victim_text") == ServerRules.TIER_NONE, "PvP: věcná informace, ne konflikt")
	check(ClinicSecretHooks.is_remote("tell_victim_text") and not ClinicSecretHooks.is_remote("tell_victim_defend"), "jen zpráva je na dálku")

	section("Server: kdo nic neslyšel, nemá co psát")
	check(w.clinic_tell_command_block(k, v, "tell_victim_text") == "nothing", "nic neslyšel(a)")
	check(w.net.handle_command(0, String(k.name), "tell_victim_text", String(v.name)) == k.gendered(ClinicSecret.block_text("nothing")),
		"NetSession odmítne s vysvětlením")
	var junk_ok := true
	for tg in ["", "x".repeat(300), "neexistuje", String(k.name)]:
		junk_ok = junk_ok and w.net.handle_command(0, String(k.name), "tell_victim_text", tg) != ""
	check(junk_ok, "nesmyslné cíle a sám sobě odmítnuto")

	section("Oběť spí → zpráva počká (#716/1)")
	sec.resolve(an, kn, vn, {"heard_only": true}, now)
	_sleep(v)
	check(w.clinic_tell_command_block(k, v, "tell_victim_neutral") == "busy", "osobně teď ne (spí)")
	check(w.clinic_tell_command_block(k, v, "tell_victim_text") == "", "zprávou ano")
	var rel_va0 := float(v.relationships.get(an, 0.0))
	var ev: Dictionary = w.clinic_tell_start(k, v, "tell_victim_text")
	check(String(ev.get("outcome", "")) == "told" and bool(ev.get("queued", false)), "odesláno, čeká", str(ev).substr(0, 120))
	check(sec.pending(vn, kn) and not sec.was_exposed_by(vn, an) and is_equal_approx(float(v.relationships.get(an, 0.0)), rel_va0),
		"spící oběť zatím nic neví ani necítí")
	check("\n".join(ClinicSecretHooks.private_lines(w, k)).find("nečetl") >= 0, "pisatel vidí „zatím nečetl(a)“")
	check(w.clinic_tell_command_block(k, v, "tell_victim_text") == "told", "druhou zprávu už ne")
	clock.total_minutes = now + 30.0
	ClinicSecretHooks.tick(w)
	check(sec.pending(vn, kn), "tick během spánku nedoručí")
	settings.set_value("mental_health", "off", false)
	_idle([v])
	clock.total_minutes = now + 60.0
	ClinicSecretHooks.tick(w)
	check(not sec.pending(vn, kn) and not sec.was_exposed_by(vn, an), "oběť si vypnula témata: zpráva se zahodí, nic potají ani později")
	settings.set_value("mental_health", "full", false)
	check(w.clinic_tell_command_block(k, v, "tell_victim_text") == "", "po zapnutí to pisatel může zkusit znovu")
	_sleep(v)
	check(bool(w.clinic_tell_start(k, v, "tell_victim_text").get("queued", false)), "znovu odesláno (spí)")
	_idle([v])
	var stress0 := float(v.mental.stress)
	clock.total_minutes = now + 90.0
	ClinicSecretHooks.tick(w)
	check(not sec.pending(vn, kn) and sec.was_exposed_by(vn, an), "po probuzení přečteno")
	check(float(v.relationships.get(an, 0.0)) < rel_va0 and float(v.mental.stress) > stress0, "vztah k vynášeči dolů, stres nahoru")
	check(_mem(v, "zprávou od " + String(k.first_name())) and _mem(k, "Napsal"), "vzpomínky: přišlo to zprávou / napsal(a) jsem")
	check(not _public_leak(w), "veřejně nic o klinice")

	section("Kontakt a strop nepřečtených zpráv (audit Gemini #7, #4)")
	var stranger := Node3D.new()
	stranger.set_script(load("res://scripts/sim/sim_agent.gd"))
	check(not ClinicSecretHooks._has_contact(w, k, stranger) and ClinicSecretHooks._has_contact(w, k, v),
		"cizímu člověku mimo domácnost bez vztahu se psát nedá; spolubydlícímu ano")
	stranger.free()
	var capb := ClinicSecret.new(77)
	for i in ClinicSecret.MAX_PENDING_PER_SENDER + 2:
		capb.resolve("A%d" % i, "L", "V%d" % i, {"heard_only": true}, T(1) + float(i))
	var sent := 0
	for i in ClinicSecret.MAX_PENDING_PER_SENDER + 2:
		sent += 0 if capb.tell("L", "V%d" % i, "text", T(1, 23), false).is_empty() else 1
	check(sent == ClinicSecret.MAX_PENDING_PER_SENDER and capb.pending_from("L") == sent, "jeden pisatel nejvýš %d nepřečtených (%d)" % [
		ClinicSecret.MAX_PENDING_PER_SENDER, sent])
	check(capb.tell_block("L", "V%d" % (ClinicSecret.MAX_PENDING_PER_SENDER + 1), _tctx()) == "" , "odmítnutá zpráva se nepočítá jako odeslaná")
	check(capb.tell("L", "V%d" % (ClinicSecret.MAX_PENDING_PER_SENDER + 1), "text", T(1, 23), true).size() > 0, "vzhůru se doručit dá hned")

	section("Oběť pryč (v práci) → zpráva dojde hned, pisatel nikam nechodí")
	_idle(w.sims)
	sec.resolve(an, ln, vn, {"heard_only": true}, float(clock.total_minutes))
	v._go_away()
	check(w.clinic_tell_command_block(l, v, "tell_victim_defend") == "busy", "osobně ne (je pryč)")
	check(w.clinic_tell_command_block(l, v, "tell_victim_text") == "", "zprávou ano")
	l.away = true
	check(w.clinic_tell_command_block(l, v, "tell_victim_text") == "self_busy", "pisatel sám pryč: teď ne")
	l.away = false
	_sleep(l)
	check(w.clinic_tell_command_block(l, v, "tell_victim_text") == "self_busy", "pisatel spí: teď ne")
	_idle([l])
	var pos0: Vector3 = l.global_position
	var rumors0: int = w.gossip.rumors.size()
	var therapy0 := JSON.stringify(w.dynamics.therapy.to_dict())
	var err: String = w.net.handle_command(0, String(l.name), "tell_victim_text", String(v.name))
	check(err == "", "server příkaz přijal", err)
	var walked := false
	var saw := false
	var leak := false
	for i in 60:
		clock.advance(1.0)
		walked = walked or l.state == l.State.WALKING
		leak = leak or _public_leak(w)
		if String(l.current_action.get("id", "")) == "tell_victim_text":
			saw = true
		elif saw:
			break
	check(saw and not walked and l.global_position.distance_to(pos0) < 0.01, "napsal(a) z místa – žádná chůze k oběti")
	check(not leak, "veřejně nic o klinice (%s)" % l.net_label)
	check(sec.was_exposed_by(vn, an) and (sec.outs[an + ">" + vn]["rep"] as Array).has(ln), "zapsáno, kdo jí to napsal")
	check(_mem(v, "Už podruhé"), "oběť to slyší podruhé")
	check(v.away == true and v.social_partner == null, "oběť zůstala v práci, žádný rozhovor")
	check(w.gossip.rumors.size() == rumors0 and JSON.stringify(w.dynamics.therapy.to_dict()) == therapy0, "žádný drb, terapie beze změny")
	v._come_back()

	section("Smyčka vynesení ↔ oplátka je omezená (#716/4)")
	_idle(w.sims)
	# Oběť ví, kdo ji vynesl (výše) → může oplatit; ke svému vynášeči má rivalitu (zpětný úder).
	var t0 := float(clock.total_minutes)
	check(w.dynamics.clinic.met(vn, an), "potkali se na klinice oba (symetrické)")
	var listeners: Array = [l, k, m, o]
	var outs := {an: [], vn: []}
	var days := 30
	var pair_ok := true
	for d in days:
		var tday := t0 + float(d) * 1440.0
		clock.total_minutes = tday
		for who in [v, a]:
			# Nejhorší případ: úplně nové uši každý den (posluchači „zapomenou“) a hráč zkouší, co jde.
			for x in listeners:
				sec.known.erase(String(x.sim_name) + "|" + vn)
				sec.known.erase(String(x.sim_name) + "|" + an)
			for x in listeners:
				if w.clinic_secret_command_block(who, x, "out_clinic") == "":
					var e2: Dictionary = ClinicSecretHooks.start(w, who, x, "out_clinic")
					if String(e2.get("outcome", "")) not in ["blocked", ""]:
						(outs[String(who.sim_name)] as Array).append(tday)
					break
			# Ve stejném dni podruhé už nic (obecný odstup).
			for x in listeners:
				if w.clinic_secret_command_block(who, x, "out_clinic") == "":
					pair_ok = false
	var gap_ok := true
	for nm in outs:
		var ts: Array = outs[nm]
		for i in range(1, ts.size()):
			gap_ok = gap_ok and float(ts[i]) - float(ts[i - 1]) >= ClinicSecret.VICTIM_GAP - 1e-6
	var cap := int(ceil(float(days) * 1440.0 / ClinicSecret.VICTIM_GAP)) + 1
	check((outs[vn] as Array).size() >= 1, "oplátka možná (%d×)" % (outs[vn] as Array).size())
	check((outs[an] as Array).size() <= cap and (outs[vn] as Array).size() <= cap, "za %d dní nejvýš %d na směr (%d / %d)" % [
		days, cap, (outs[an] as Array).size(), (outs[vn] as Array).size()])
	check(gap_ok and pair_ok, "mezi vynesením téhož soka vždy ≥ 3 dny; týž den podruhé nic")
	check(int(sec.stats["retaliations"]) >= 1, "oplátka se počítá jako oplátka (%d)" % int(sec.stats["retaliations"]))
	# AI: brána nejvýš jednou denně a pravděpodobnost klesá s opakováním.
	w.clinic_secret_ai = true
	var gated := 0
	for d in 10:
		clock.total_minutes = t0 + float(days + d) * 1440.0 + 600.0
		for who in [a, v]:
			var c1: Dictionary = ClinicSecretHooks.ai_choice(w, who)
			var c2: Dictionary = ClinicSecretHooks.ai_choice(w, who)
			gated += 1 if c2.is_empty() else 0
	check(gated == 20, "AI: druhá úvaha týž den vždy prázdná (%d/20)" % gated)
	w.clinic_secret_ai = false

	section("Save/load po „s odstupem“ (#716/5)")
	_idle(w.sims)
	sec.known.erase(mn + "|" + vn)
	sec.resolve(an, mn, vn, {"heard_only": true}, float(clock.total_minutes))
	for ky in (sec.outs[an + ">" + vn]["rep"] as Array).duplicate():
		if String(ky) == mn:
			(sec.outs[an + ">" + vn]["rep"] as Array).erase(ky)
	check(w.clinic_tell_command_block(m, v, "tell_victim_cold") == "", "Eva/posluchač smí říct s odstupem")
	var rv0 := float(v.relationships.get(mn, 0.0))
	var rm0 := float(m.relationships.get(vn, 0.0))
	var evc: Dictionary = w.clinic_tell_start(m, v, "tell_victim_cold")
	check(String(evc.get("outcome", "")) == "told", "řečeno s odstupem")
	var rv1 := float(v.relationships.get(mn, 0.0))
	var rm1 := float(m.relationships.get(vn, 0.0))
	check(rv1 <= rv0 + ClinicSecretHooks.JUDGED_VICTIM_REL + 1e-6 and rm1 <= rm0 + ClinicSecretHooks.TELL_COLD_REL_V + 1e-6,
		"vztahy −5 / −2 (%.1f→%.1f, %.1f→%.1f)" % [rv0, rv1, rm0, rm1])
	# Ještě jedna čekající zpráva, ať se uloží i schránka.
	sec.known.erase(String(o.sim_name) + "|" + vn)
	sec.resolve(an, String(o.sim_name), vn, {"heard_only": true}, float(clock.total_minutes))
	(sec.outs[an + ">" + vn]["rep"] as Array).erase(String(o.sim_name))
	_sleep(v)
	var evq: Dictionary = w.clinic_tell_start(o, v, "tell_victim_text")
	check(bool(evq.get("queued", false)), "čekající zpráva před uložením")
	var outsider_before := "\n".join(w.relationship_lines(adults[6]))
	_idle([v])
	for s in w.sims:
		s.think_cooldown = 1.0
	var cap_s: Dictionary = GameSave.capture(w, true)
	check(bool(cap_s.get("ok", false)), "GameSave.capture", str(cap_s.get("reason", "")))
	var data: Dictionary = (cap_s.get("data", {}) as Dictionary).duplicate(true)
	var snap := JSON.stringify(sec.to_dict())
	var vmem: int = v.memories.size()
	v.relationships[mn] = 0.0
	m.relationships[vn] = 0.0
	w.dynamics.clinic_secret = ClinicSecret.new()
	var ap: Dictionary = GameSave.apply(w, data.duplicate(true), true)
	check(bool(ap.get("ok", false)), "GameSave.apply", str(ap).substr(0, 120))
	var sec2 = w.dynamics.clinic_secret
	# Načtení hry postavy znovu vytvoří – staré uzly jsou pryč, hledá se podle jména.
	a = _by(w, an)
	v = _by(w, vn)
	m = _by(w, mn)
	o = _by(w, on_)
	check(a != null and v != null and m != null and o != null, "postavy po načtení nalezeny")
	if v == null or m == null or a == null or o == null:
		return
	check(JSON.stringify(sec2.to_dict()) == snap and sec2.pending(vn, String(o.sim_name)), "stav i schránka přežily uložení")
	check(is_equal_approx(float(v.relationships.get(mn, 0.0)), rv1) and is_equal_approx(float(m.relationships.get(vn, 0.0)), rm1),
		"ochlazení vztahů přežilo uložení")
	check(v.memories.size() == vmem and _mem(v, "myslí svoje"), "oběť si pamatuje chladný tón i po načtení")
	section("Nezúčastněný nic nevidí (ani po načtení)")
	var outsider: Node = null
	outsider = _by(w, zn)
	check(outsider != null, "nezúčastněná postava po načtení nalezena")
	if outsider != null:
		check(ClinicSecretHooks.private_lines(w, outsider).is_empty(), "postava mimo: žádné soukromé řádky")
		var ol := "\n".join(w.relationship_lines(outsider))
		check(not _leaks(ol) and ol.find("myslí svoje") < 0, "HUD postavy mimo: nic o klinice ani důvod ochlazení")
	check(not _leaks(outsider_before), "ani před uložením")
	var vl := "\n".join(w.relationship_lines(v))
	check(not _public_leak(w), "veřejné popisky všech bez úniku")
	check(vl.find(String(a.first_name())) >= 0, "oběť (vlastník) své soukromé řádky vidí")
	ClinicSecretHooks.tick(w)
	clock.total_minutes += 20.0
	ClinicSecretHooks.tick(w)
	check(not sec2.pending(vn, String(o.sim_name)), "po načtení se čekající zpráva doručí")

	section("Výkon")
	var tt := Time.get_ticks_usec()
	for i in 2000:
		w.clinic_tell_command_block(w.sims[i % w.sims.size()], w.sims[(i + 1) % w.sims.size()], "tell_victim_text")
	var us := float(Time.get_ticks_usec() - tt) / 2000.0
	check(us < 200.0, "tell_command_block %.1f µs/volání" % us)
	sec2.set_meta("tick_t", -1.0e12)
	var tk := Time.get_ticks_usec()
	for i in 500:
		sec2.set_meta("tick_t", -1.0e12)
		ClinicSecretHooks.tick(w)
	check(float(Time.get_ticks_usec() - tk) / 500.0 < 500.0, "tick s prázdnou schránkou je levný")
	w.queue_free()
	await get_tree().process_frame
