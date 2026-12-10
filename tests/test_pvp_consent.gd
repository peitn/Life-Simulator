extends "res://tests/test_base.gd"
## (d) Souhlas s konflikty mezi hráči + pravidla serveru viditelná klientům (3. 12. 2026).
## ServerRules (scripts/net/server_rules.gd), NetSession (pvp volby, odklad zvýšení ochrany, roster, snímek
## pravidel), main.pvp_check (pomluva podle oběti), UtilityPlanner._pvp_ok (AI postav hráčů), GameSettings.
## Ověřuje: jednotky (tiery, celá matice block(), texty, snímek strict + fuzz, rozdíly, hláška), nastavení,
## filtr plánovače, offline beze změny, skutečné ENet (dedikovaný server + 2 klienti): pravidla po vstupu
## a po změně, roster, odmítnutí přes skutečné RPC s hláškou, mírné vs. tvrdé, strop serveru, vlastní ochrana,
## odklad po útoku, NPC beze změny, pomluva podle oběti, vyražení dveří, držená postava, podvržená data;
## hostitel (listen server): vlastní volba z nastavení, vysílání změn obsahu klientům.
## Spuštění: godot_run scene=res://tests/test_pvp_consent.tscn

const Main := preload("res://main.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const Rules := preload("res://scripts/net/server_rules.gd")
const Planner := preload("res://scripts/sim/utility_planner.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")

var clock: Node
var settings: Node
var port := 0
var notices := {}


class StubSettings:
	extends RefCounted
	var v := {"mental_health": "full", "addiction": true, "sh_ed_topics": false, "adult_intimacy": false}
	func get_value(k: String) -> Variant:
		return v.get(k)


class StubWorld:
	extends Node
	var calls := 0
	var answer := "target"
	func pvp_check(_a, _o, _id: String) -> Dictionary:
		calls += 1
		return {"block": answer, "text": "x", "pvp": true}


class StubSim:
	extends RefCounted
	var world: Node = null


func _ready() -> void:
	watchdog_seconds = 150.0
	randomize()
	port = 28500 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 2000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units()
	_snapshot_units()
	_settings_units()
	_planner_units()
	_offline()
	await _multiplayer()
	await _host_mode()
	settings.reset()
	clock.running = false
	finish("test_pvp_consent")


# ------------------------------------------------------------------ jednotky
func _units() -> void:
	section("ServerRules: úrovně konfliktů akcí")
	for a in Rules.SOFT_ACTIONS:
		check(Rules.action_tier(a) == Rules.TIER_SOFT, "%s = mírný konflikt" % a)
	for a in Rules.HARSH_ACTIONS:
		check(Rules.action_tier(a) == Rules.TIER_HARSH, "%s = tvrdý konflikt" % a)
	for a in Rules.ALWAYS_ALLOWED:
		check(Rules.action_tier(a) == Rules.TIER_NONE, "%s jde vždy (rozchod, smír, odvolání souhlasu)" % a)
	check(Rules.action_tier("chat") == 0 and Rules.action_tier("confide") == 0 and Rules.action_tier("ask_out") == 0,
		"běžné akce nejsou konflikt")
	check(Rules.action_tier(null) == 0 and Rules.action_tier(5) == 0 and Rules.action_tier("") == 0 and Rules.action_tier(&"insult") == 2,
		"neplatné typy → 0, StringName funguje")
	var missing: Array = []
	for a in Rules.SOFT_ACTIONS + Rules.HARSH_ACTIONS + Rules.ALWAYS_ALLOWED:
		if a != "force_door" and ActionLibrary.get_action(a).is_empty():
			missing.append(a)
	check(missing.is_empty(), "všechny akce v seznamech existují v ActionLibrary (kromě vyražení dveří – akce parcely)", str(missing))
	var overlap := false
	for a in Rules.SOFT_ACTIONS:
		if Rules.HARSH_ACTIONS.has(a) or Rules.ALWAYS_ALLOWED.has(a):
			overlap = true
	for a in Rules.HARSH_ACTIONS:
		if Rules.ALWAYS_ALLOWED.has(a):
			overlap = true
	check(not overlap, "seznamy se nepřekrývají")

	section("ServerRules: celá matice block() (3 × 3 × 3 × 3)")
	var wrong := 0
	var order_ok := true
	for am in Rules.PVP_MODES:
		for tm in Rules.PVP_MODES:
			for sm in Rules.PVP_MODES:
				for tier in [0, 1, 2]:
					var b := Rules.block(am, tm, sm, tier)
					var eff := mini(mini(Rules.rank(am), Rules.rank(tm)), Rules.rank(sm))
					if (b == "") != (tier <= eff):
						wrong += 1
					if b != "":
						var want := "server" if Rules.rank(sm) < tier else ("self" if Rules.rank(am) < tier else "target")
						if b != want:
							order_ok = false
						var tx: String = Rules.block_text(b, tier, am, tm, sm, "Jana")
						if tx == "" or (b == "target" and not tx.begins_with("Jana")):
							order_ok = false
	check(wrong == 0, "povoleno právě když tier ≤ min(útočník, cíl, server) (81 kombinací)")
	check(order_ok, "pevné pořadí důvodů server → self → target a neprázdné texty se jménem cíle")
	check(Rules.block("open", "open", "open", 0) == "" and Rules.block("off", "off", "off", 0) == "", "nekonflikt nikdy neblokuje")
	check(Rules.block("open", "open", "bogus", 1) == "server" and Rules.block(null, "open", "open", 1) == "self",
		"neplatná úroveň = nejpřísnější (fail closed)")
	check(Rules.lower("open", "soft") == "soft" and Rules.lower("off", "open") == "off" and Rules.lower("x", "open") == "off", "lower()")
	check(Rules.block_text("self", 2, "off", "open", "open").contains("Kdo se chrání"), "vlastní ochrana vysvětlená (kdo se chrání, sám neútočí)")


func _snapshot_units() -> void:
	section("ServerRules: veřejný snímek pravidel")
	var st := StubSettings.new()
	var s := Rules.snapshot(st, "soft")
	check(s.size() == Rules.RULE_KEYS.size() and s["pvp_max"] == "soft" and s["mental_health"] == "full", "snímek z nastavení")
	check(Rules.validate(s) == s, "platný snímek projde validací beze změny")
	check(Rules.snapshot(null, "nesmysl")["pvp_max"] == "open" and Rules.snapshot(null, "off")["adult_intimacy"] == false,
		"bez nastavení výchozí hodnoty, neplatný strop → open")
	st.v["mental_health"] = "šílenost"
	check(Rules.snapshot(st, "open")["mental_health"] == "full", "neplatný režim v nastavení se nepřenese")
	st.v["mental_health"] = "full"
	var bad: Array = []
	var d1 := s.duplicate(); d1.erase("pvp_max"); bad.append(d1)
	var d2 := s.duplicate(); d2["extra"] = 1; bad.append(d2)
	var d3 := s.duplicate(); d3["v"] = Rules.VERSION + 1; bad.append(d3)
	var d4 := s.duplicate(); d4["v"] = 1.0; bad.append(d4)
	var d5 := s.duplicate(); d5["mental_health"] = "max"; bad.append(d5)
	var d6 := s.duplicate(); d6["addiction"] = 1; bad.append(d6)
	var d7 := s.duplicate(); d7["pvp_max"] = "OPEN"; bad.append(d7)
	var d8 := s.duplicate(); d8["adult_intimacy"] = "true"; bad.append(d8)
	var d9 := {}
	for k in s:
		d9[StringName(k)] = s[k]
	bad.append(d9)
	bad.append_array([null, [], "x", 5])
	var rejected := 0
	for b in bad:
		if Rules.validate(b).is_empty():
			rejected += 1
	check(rejected == bad.size(), "%d vadných snímků odmítnuto (chybějící/navíc klíč, verze, typy, hodnoty, klíče StringName)" % bad.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 8128
	var junk: Array = [null, 0, 1, -1, 1.0, NAN, "", "full", "off", "open", "soft", true, false, [], {}, "x\u202E"]
	var all_ok := true
	var accepted := 0
	for i in 300:
		var c: Dictionary = s.duplicate()
		var k: String = (Rules.RULE_KEYS + ["zz"])[rng.randi() % (Rules.RULE_KEYS.size() + 1)]
		c[k] = junk[rng.randi() % junk.size()]
		var v := Rules.validate(c)
		if not v.is_empty():
			accepted += 1
			if Rules.validate(v) != v or v.size() != Rules.RULE_KEYS.size():
				all_ok = false
	check(all_ok, "fuzz 300: co projde, je samo platné a úplné (%d přijato)" % accepted)

	section("ServerRules: rozdíly a hláška po vstupu")
	var srv := Rules.snapshot(StubSettings.new(), "soft")
	var mine := StubSettings.new()
	mine.v["mental_health"] = "off"
	mine.v["adult_intimacy"] = true
	var diff := Rules.differences(srv, mine)
	check((diff["more"] as Array).has(Rules.TOPIC_TEXT["mental_health"]) and (diff["less"] as Array).has(Rules.TOPIC_TEXT["adult_intimacy"]),
		"server ukazuje duševní zdraví navíc, intimitu má vypnutou", str(diff))
	var same := Rules.differences(srv, StubSettings.new())
	check((same["more"] as Array).is_empty() and (same["less"] as Array).is_empty(), "stejné nastavení = žádné rozdíly")
	var note := Rules.join_notice(srv, mine, "open")
	check(note.contains("tvé obrazovce") and note.contains("vypnuto") and note.contains("mírné konflikty") and note.contains("strop serveru"),
		"hláška: poctivě co řídí moje nastavení, co má server vypnuto, efektivní konflikty", note)
	check(Rules.join_notice({}, mine, "soft") == "", "bez pravidel žádná hláška")
	check(Rules.describe(srv).size() == 6 and Rules.describe({}).is_empty(), "popis pravidel 6 řádků (v2: i předsudky)")
	var digits := false
	for line in Rules.describe(srv):
		for ch in "0123456789":
			if String(line).contains(ch):
				digits = true
	check(not digits, "popis pravidel bez čísel")


func _settings_units() -> void:
	section("GameSettings: volba konfliktů a strop serveru")
	settings.reset()
	check(String(settings.get_value("pvp_pref")) == "soft" and String(settings.get_value("server_pvp_max")) == "open",
		"výchozí: mírné konflikty, strop serveru plné")
	check(settings.set_value("pvp_pref", "open", false) and String(settings.get_value("pvp_pref")) == "open", "pvp_pref open")
	check(not settings.set_value("pvp_pref", "všechno", false) and not settings.set_value("pvp_pref", 2, false)
		and String(settings.get_value("pvp_pref")) == "open", "neplatné hodnoty odmítnuty")
	check(settings.set_value("server_pvp_max", "off", false) and not settings.set_value("server_pvp_max", null, false), "strop serveru")
	check(Array(settings.PVP_MODES) == Array(Rules.PVP_MODES), "GameSettings a ServerRules mají stejné úrovně")
	settings.reset()


func _planner_units() -> void:
	section("UtilityPlanner: AI postavy hráče respektuje souhlas")
	var w := StubWorld.new()
	add_child(w)
	var sim := StubSim.new()
	sim.world = w
	var insult := ActionLibrary.get_action("guilt_trip")
	check(not Planner._pvp_ok(sim, null, insult) and w.calls == 1, "tvrdá akce: svět zablokoval → kandidát vyřazen")
	w.answer = ""
	check(Planner._pvp_ok(sim, null, insult), "svět povolil → kandidát zůstává")
	var before := w.calls
	check(Planner._pvp_ok(sim, null, ActionLibrary.get_action("chat")) and w.calls == before, "nekonfliktní akce se světa vůbec neptá (výkon)")
	sim.world = null
	check(Planner._pvp_ok(sim, null, insult), "bez světa (jednotkové testy plánovače) povoleno")
	w.queue_free()


func _offline() -> void:
	section("Offline: beze změny")
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "PvpOffline"
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock}
	add_child(w)
	var s: Array = w.sims
	if s.size() >= 2:
		var r: Dictionary = w.pvp_check(s[0], s[1], "insult")
		check(String(r["block"]) == "" and not bool(r["pvp"]), "offline žádná omezení mezi postavami")
		check(w.net.pvp_mode_of_sim(String(s[0].name)) == "", "offline žádná postava nepatří hráči v síti")
		check(w.net.handle_command(1, String(s[0].name), "insult", String(s[1].name)) == "", "offline urážka projde jako dřív")
	else:
		check(false, "offline domácnost má aspoň 2 postavy")
	w.queue_free()


# ------------------------------------------------------------------ skutečné ENet
func _branch(bname: String, cfg: Dictionary) -> Node3D:
	var holder := Node.new()
	holder.name = bname
	add_child(holder)
	get_tree().set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	if cfg.get("mode", "") == "client":
		var c := Node.new()
		c.set_script(GameClockScript)
		c.name = "Clock"
		holder.add_child(c)
		cfg["clock"] = c
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "World"
	w.net_config = cfg
	holder.add_child(w)
	notices[bname] = []
	w.net.notice.connect(func(tx: String): notices[bname].append(tx))
	return w


func _client(bname: String, player_name: String) -> Node3D:
	return _branch(bname, {"mode": "client", "address": "127.0.0.1", "port": port, "name": player_name,
		"audio": false, "hud": false, "camera": false, "visuals": false})


func _any_notice(bname: String, needle: String) -> bool:
	for t in notices[bname]:
		if String(t).contains(needle):
			return true
	return false


## Testy posílají víc příkazů rychle za sebou – limiter příkazů serveru (ověřený jinde) se tu obnoví.
func _cmd(net, pid: int, sim: String, action: String, target: String) -> String:
	if net.players.has(pid):
		net.players[pid]["cmd"] = NetSession.Protocol.RateLimiter.new(1000.0, 1000.0, NetSession._now())
	return net.handle_command(pid, sim, action, target)


func _multiplayer() -> void:
	section("ENet: dedikovaný server + 2 klienti – pravidla po vstupu")
	Main.household_override = []
	var server := _branch("PvpServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(server.net.mode == NetSession.Mode.DEDICATED and not server.net.server_rules.is_empty(), "dedikovaný server má snímek pravidel")
	server.net.reconnect_grace_seconds = 60.0
	var ca := _client("PvpClientA", "Útočnice")
	check(await wait_until(func(): return ca.net.my_sim != "", 6.0), "klient A přivítán s postavou")
	var cb := _client("PvpClientB", "Cíl")
	check(await wait_until(func(): return cb.net.my_sim != "", 6.0), "klient B přivítán s postavou")
	check(await wait_until(func(): return ca.net.server_rules == server.net.server_rules and cb.net.server_rules == server.net.server_rules, 3.0),
		"oba klienti dostali pravidla serveru hned po vstupu")
	check(_any_notice("PvpClientA", "Konflikty s jinými hráči"), "klient A dostal hlášku o pravidlech", str(notices["PvpClientA"]))
	check(ca.net.last_rules_notice.contains("mírné konflikty"), "výchozí efektivní úroveň: mírné konflikty", ca.net.last_rules_notice)
	var sa: Node = server._real_sim(ca.net.my_sim)
	var sb: Node = server._real_sim(cb.net.my_sim)
	if sa != null and server._character_records.has(String(sa.name)):
		for i in 2:
			var cd: Dictionary = server._character_records[String(sa.name)].to_dict()
			var uid := String(cd.get("uid", "a11ce0000000000a"))
			cd["uid"] = uid.substr(0, uid.length() - 2) + "%02x" % (0x60 + i)
			cd["identity"]["first_name"] = ["Rudolf", "Xenie"][i]
			cd["identity"]["last_name"] = "Testovací"
			server.spawn_character(cd, Vector3(6 + 2 * i, 0, 6), 6150 + i)
	var ai: Array = []
	for s in server.sims:
		if is_instance_valid(s) and s.has_method("command") and s != sa and s != sb:
			ai.append(s)
	check(sa != null and sb != null and sa != sb and ai.size() >= 1, "postavy hráčů A, B a aspoň 1 AI postava")
	if sa == null or sb == null or ai.is_empty():
		await _teardown([ca, cb, server])
		return
	var x: Node = ai[0]
	var net = server.net
	var pid_a := int(net.owner_peer_of(String(sa.name)))
	var pid_b := int(net.owner_peer_of(String(sb.name)))
	var na := String(sa.name)
	var nb := String(sb.name)
	check(await wait_until(func(): return String(net.players[pid_a].get("pvp", "")) == "soft" and String(net.players[pid_b].get("pvp", "")) == "soft", 3.0),
		"server zná volby obou hráčů (výchozí soft)")
	check(await wait_until(func(): return cb.net.roster.has(pid_a) and String(cb.net.roster[pid_a].get("pvp", "")) == "soft", 3.0),
		"roster na klientu nese volbu hráče")

	section("Mírné vs. tvrdé (oba soft)")
	notices["PvpClientA"].clear()
	var blocked0 := int(net.stats.get("pvp_blocked", 0))
	var q0: int = sa.player_queue.size()
	ca.net.request_command(na, "insult", nb)
	check(await wait_until(func(): return int(net.stats.get("pvp_blocked", 0)) == blocked0 + 1, 3.0), "urážka přes skutečné RPC odmítnuta serverem")
	check(await wait_until(func(): return _any_notice("PvpClientA", "Máš nastavené jen mírné"), 3.0), "útočník dostal vysvětlení (vlastní volba)", str(notices["PvpClientA"]))
	check(sa.player_queue.size() == q0, "do fronty nic nepřibylo")
	check(_cmd(net, pid_a, na, "reproach", nb) == "", "výčitka (mírná) projde")
	check(float(net.players[pid_a]["pvp_hostile_at"]) > 0.0, "server si zapsal záměrný konflikt útočníka")
	check(_cmd(net, pid_a, na, "insult", String(x.name)) == "", "urážka NPC dál projde (NPC se to netýká)")
	var rx: Dictionary = server.pvp_check(x, sb, "insult")
	check(String(rx["block"]) == "" and not bool(rx["pvp"]), "NPC vůči hráči: žádné omezení (život ve městě je drsný)")
	check(String(server.pvp_check(sa, sb, "apologize")["block"]) == "" and String(net.pvp_check_nodes(na, nb, "break_up")["block"]) == "",
		"omluva a rozchod jdou vždy")
	check(String(net.pvp_check_nodes(na, na, "insult")["block"]) == "", "sám se sebou není konflikt mezi hráči")
	_cmd(net, pid_a, na, "cancel", "")

	section("Volby hráčů a strop serveru")
	ca.net.request_pvp_pref("open")
	check(await wait_until(func(): return String(net.players[pid_a]["pvp"]) == "open", 3.0), "A přepnula na plné (snížení ochrany platí hned)")
	check(await wait_until(func(): return String(cb.net.roster.get(pid_a, {}).get("pvp", "")) == "open", 3.0), "B vidí v rosteru A = plné")
	var t1: String = _cmd(net, pid_a, na, "insult", nb)
	check(t1.contains("přijímá jen mírné") and t1.begins_with(sb.first_name()), "urážka B (soft) odmítnuta s jeho jménem", t1)
	cb.net.request_pvp_pref("open")
	check(await wait_until(func(): return String(net.players[pid_b]["pvp"]) == "open", 3.0), "B přepnul na plné")
	check(_cmd(net, pid_a, na, "insult", nb) == "", "oba plné: urážka projde")
	check(_cmd(net, pid_a, na, "cancel", "") == "", "(zrušení fronty)")
	net.server_pvp_max = "soft"
	net.broadcast_server_rules()
	var t2: String = _cmd(net, pid_a, na, "emotional_blackmail", nb)
	check(t2.contains("server") or t2.contains("serveru") or t2.contains("Tenhle server"), "strop serveru soft: vydírání odmítnuto", t2)
	check(await wait_until(func(): return String(ca.net.server_rules.get("pvp_max", "")) == "soft", 3.0), "klienti dostali nová pravidla (strop soft)")
	check(ca.net.last_rules_notice.contains("strop serveru mírné konflikty"), "a novou hlášku", ca.net.last_rules_notice)
	net.server_pvp_max = ""
	net.broadcast_server_rules()
	check(await wait_until(func(): return String(cb.net.server_rules.get("pvp_max", "")) == "open", 3.0), "návrat stropu k nastavení serveru (open)")

	section("Kdo útočil, nemůže se hned schovat")
	check(_cmd(net, pid_a, na, "insult", nb) == "", "útok (oba plné)")
	_cmd(net, pid_a, na, "cancel", "")
	notices["PvpClientA"].clear()
	ca.net.request_pvp_pref("off")
	check(await wait_until(func(): return net._pvp_pending.has(pid_a), 3.0), "zvýšení ochrany po útoku odloženo")
	check(String(net.players[pid_a]["pvp"]) == "open", "do té doby platí plné konflikty")
	check(await wait_until(func(): return _any_notice("PvpClientA", "nejde hned schovat"), 3.0), "hráčka ví proč", str(notices["PvpClientA"]))
	check(_cmd(net, pid_b, nb, "insult", na) == "", "B může mezitím oplatit")
	net.players[pid_a]["pvp_hostile_at"] = NetSession._now() - Rules.RETREAT_LOCK_SECONDS - 1.0
	check(await wait_until(func(): return String(net.players[pid_a]["pvp"]) == "off", 3.0), "po lhůtě se ochrana zapne sama (_process)")
	check(String(cb.net.roster.get(pid_a, {}).get("pvp", "")) == "off" or await wait_until(func(): return String(cb.net.roster.get(pid_a, {}).get("pvp", "")) == "off", 3.0),
		"roster se aktualizoval")
	var t3: String = _cmd(net, pid_a, na, "reproach", nb)
	check(t3.contains("Kdo se chrání"), "chráněná hráčka sama neútočí ani mírně", t3)
	var t4: String = _cmd(net, pid_b, nb, "reproach", na)
	check(t4.contains("nechce konflikty"), "a nikdo nemůže na ni", t4)
	# Grok #636/1: ochrana není vězení – chráněná hráčka dál smí vše, co jde vždy (i vůči hráči s plnými konflikty).
	check(_cmd(net, pid_a, na, "apologize", nb) == "", "chráněná hráčka se smí omluvit hráči s plnými konflikty (skutečný příkaz)")
	check(String(server.pvp_check(sa, sb, "apologize")["block"]) == "" and String(server.pvp_check(sa, sb, "clear_air")["block"]) == ""
		and String(server.pvp_check(sa, sb, "break_up")["block"]) == "", "chráněná: omluva, vyříkání i rozchod vůči hráči s plnými konflikty jdou")
	check(Planner._pvp_ok(sa, sb, ActionLibrary.get_action("apologize")) and Planner._pvp_ok(sa, sb, ActionLibrary.get_action("chat")),
		"AI chráněné postavy smí omluvu a běžný rozhovor")
	_cmd(net, pid_a, na, "cancel", "")
	check(net.set_pvp_pref(pid_b, "off") == "pending" and net._pvp_pending.has(pid_b), "B po své odvetě také čeká")
	net._pvp_pending.erase(pid_b)
	net.players[pid_b]["pvp_hostile_at"] = -1.0e9
	check(net.set_pvp_pref(pid_b, "off") == "" and String(net.players[pid_b]["pvp"]) == "off", "kdo neútočil, má ochranu hned")
	check(net.set_pvp_pref(pid_b, "open") == "" and String(net.players[pid_b]["pvp"]) == "open", "snížení ochrany platí vždy hned")

	section("Pomluva se posuzuje podle oběti")
	net.set_pvp_pref(pid_a, "open")
	net.set_pvp_pref(pid_b, "soft")
	server.dynamics.rivalry.feel(sa.sim_name, sb.sim_name, "status", 0.8, float(clock.total_minutes))
	var victim: Node = server.rivalry_slander_rival(sa, x)
	check(victim == sb, "sokem A je postava hráče B")
	var t5: String = _cmd(net, pid_a, na, "slander_rival", String(x.name))
	check(t5.begins_with(sb.first_name()) and t5.contains("mírné"), "pomluva B před NPC odmítnuta podle volby OBĚTI", t5)
	net.set_pvp_pref(pid_b, "open")
	var t6: String = _cmd(net, pid_a, na, "slander_rival", String(x.name))
	check(not t6.contains("hráči"), "oběť přijímá plné → pomluvu nerozhoduje souhlas (%s)" % (t6 if t6 != "" else "projde"))
	_cmd(net, pid_a, na, "cancel", "")

	section("AI postav hráčů")
	net.set_pvp_pref(pid_b, "soft")
	check(not Planner._pvp_ok(sa, sb, ActionLibrary.get_action("guilt_trip")), "AI postavy A nevybere vyvolávání viny vůči B (soft)")
	check(Planner._pvp_ok(sa, x, ActionLibrary.get_action("guilt_trip")), "vůči NPC ano")
	check(Planner._pvp_ok(sa, sb, ActionLibrary.get_action("reproach")), "mírná výčitka vůči B ano")
	check(Planner._pvp_ok(x, sb, ActionLibrary.get_action("guilt_trip")), "NPC vůči hráči beze změny")
	var t0 := Time.get_ticks_usec()
	for i in 5000:
		server.pvp_check(sa, sb, "insult")
	var per := float(Time.get_ticks_usec() - t0) / 5000.0
	check(per < 60.0, "výkon pvp_check %.1f µs" % per)

	section("Vyražení dveří, za kterými je postava jiného hráče")
	var room := _room(server)
	if room.is_empty():
		check(false, "na parcele se našlo místo pro místnost s dveřmi")
	else:
		var oid := int(room["oid"])
		sb.global_position = Vector3(float(room["cx"]), sb.global_position.y, float(room["cz"]))
		var lr: Dictionary = server.lot_apply_action("lock", [oid, nb], "Test")
		check(bool(lr.get("ok", false)) and server.lot.lock_of(oid) == nb, "B se zamkl/a vlastním zámkem")
		var b0 := int(net.stats.get("pvp_blocked", 0))
		var tf: String = net.handle_lot_action(pid_a, "force", [oid])
		check(tf.begins_with(sb.first_name()) and int(net.stats["pvp_blocked"]) == b0 + 1, "vyražení odmítnuto (B přijímá jen mírné)", tf)
		check(server.lot.lock_of(oid) == nb, "zámek drží")
		net.set_pvp_pref(pid_b, "open")
		var tf2: String = net.handle_lot_action(pid_a, "force", [oid])
		check(not tf2.contains("hráči") and int(net.stats["pvp_blocked"]) == b0 + 1, "s plným souhlasem rozhoduje dál PrivacyHooks (%s)" % (tf2 if tf2 != "" else "vyraženo"))
		net.set_pvp_pref(pid_b, "soft")

	section("Podvržená data")
	var rj0 := int(net.stats["rejected"])
	var bad_ok := 0
	for v in [null, 1, 2.5, "", "OPEN", "všechno", [], {}, "open\u0000", "soft "]:
		if net.set_pvp_pref(pid_a, v) == "":
			bad_ok += 1
	check(bad_ok == 0 and int(net.stats["rejected"]) == rj0 + 10, "10 neplatných voleb odmítnuto")
	check(net.set_pvp_pref(424242, "open") != "", "neznámý hráč odmítnut")
	var good: Dictionary = ca.net.server_rules.duplicate()
	ca.net._s2c_server_rules({"v": 1, "pvp_max": "open"})
	ca.net._s2c_server_rules("ahoj")
	ca.net._s2c_server_rules({"v": 1, "mental_health": "full", "addiction": true, "sh_ed_topics": false, "adult_intimacy": false, "pvp_max": "chaos"})
	check(int(ca.net.stats.get("rules_rejected", 0)) == 3 and ca.net.server_rules == good, "klient zahodí 3 vadné snímky, pravidla beze změny")
	var rl0 := int(net.stats["rejected"])
	for i in 12:
		ca.net._c2s_pvp_pref.rpc_id(1, "soft")
	check(await wait_until(func(): return int(net.stats["rejected"]) >= rl0 + 5, 3.0), "spam voleb narazí na limit serveru (%d odmítnuto)" % (int(net.stats["rejected"]) - rl0))

	section("Držená postava odpojeného hráče")
	net.set_pvp_pref(pid_a, "open")
	net._pvp_pending.erase(pid_b)
	net.players[pid_b]["pvp_hostile_at"] = -1.0e9
	net.set_pvp_pref(pid_b, "off")
	cb.multiplayer.multiplayer_peer.close()
	cb.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	check(await wait_until(func(): return not net.players.has(pid_b), 6.0), "server zaznamenal výpadek B")
	check(net.is_held(nb), "postava B čeká na návrat")
	check(net.pvp_mode_of_sim(nb) == "off", "držená postava má poslední volbu hráče (off)")
	var th: String = _cmd(net, pid_a, na, "reproach", nb)
	check(th.contains("nechce konflikty"), "na drženou postavu se útočit nedá", th)
	await _teardown([ca, cb, server])


## Místnost 12 × 12 buněk s dveřmi (jako test_door_force). {} = nenašlo se.
func _room(world: Node3D) -> Dictionary:
	var lot = world.lot
	var a: Vector2i = lot.snap_lattice(Vector2(-12.0, -12.0))
	var b: Vector2i = lot.snap_lattice(Vector2(13.0, 12.0))
	for z in range(a.y, b.y - 12, 3):
		for x in range(a.x, b.x - 12, 3):
			var ws := [[x, z, x + 12, z], [x, z, x, z + 12], [x + 12, z, x + 12, z + 12]]
			var fine := true
			for wq in ws + [[x, z + 12, x + 12, z + 12]]:
				if lot.check_wall(wq[0], wq[1], wq[2], wq[3], false) != "":
					fine = false
					break
			if not fine:
				continue
			var built: Array = []
			var ok := true
			for wq in ws:
				var r: Dictionary = world.lot_apply_action("wall", wq, "Test")
				if not bool(r["ok"]):
					ok = false
					break
				built.append(int(r["wid"]))
			var oid := 0
			if ok:
				var ro: Dictionary = world.lot_apply_action("open", [built[0], "door", 4], "Test")
				ok = bool(ro["ok"])
				oid = int(ro.get("oid", 0))
			if ok:
				var rb: Dictionary = world.lot_apply_action("wall", [x, z + 12, x + 12, z + 12], "Test")
				ok = bool(rb["ok"])
				if ok:
					built.append(int(rb["wid"]))
			if ok:
				var c: Vector2 = lot.origin + (Vector2(x + 6, z + 8) + Vector2(0.5, 0.5)) * LotGrid.CELL
				return {"oid": oid, "cx": c.x, "cz": c.y, "walls": built}
			for wid in built:
				world.lot_apply_action("unwall", [wid], "Test")
	return {}


## Listen server: hostitel hraje sám; jeho volba jde z GameSettings, změny obsahu se vysílají klientům.
func _host_mode() -> void:
	section("Hostitel (listen server)")
	port += 1
	settings.reset()
	Main.household_override = []
	var host := _branch("PvpHost", {"mode": "host", "port": port, "clock": clock, "name": "Hostitel", "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(host.net.mode == NetSession.Mode.HOST and host.net.players.has(1), "hostitel hraje")
	check(String(host.net.players[1]["pvp"]) == "soft" and not host.net.server_rules.is_empty(), "hostitel: výchozí soft a pravidla lokálně")
	var cc := _client("PvpHostClient", "Host-klient")
	check(await wait_until(func(): return cc.net.my_sim != "" and not cc.net.server_rules.is_empty(), 6.0), "klient přivítán i s pravidly")
	settings.set_value("pvp_pref", "open", false)
	check(String(host.net.players[1]["pvp"]) == "open", "změna v Nastavení hostitele platí hned (bez RPC)")
	var pid_c := int(host.net.owner_peer_of(cc.net.my_sim))
	check(await wait_until(func(): return pid_c > 1 and String(host.net.players[pid_c]["pvp"]) == "open", 3.0), "(sdílené nastavení v testu: klient poslal svou volbu přes RPC)")
	settings.set_value("adult_intimacy", true, false)
	check(await wait_until(func(): return bool(cc.net.server_rules.get("adult_intimacy", false)), 3.0), "změna obsahu na hostiteli → klient dostal nová pravidla")
	var b0 := int(host.net.stats.get("rules_broadcasts", 0))
	settings.set_value("profanity", false, false)
	await wait_seconds(0.3)
	check(int(host.net.stats.get("rules_broadcasts", 0)) == b0, "nesouvisející nastavení nic nevysílá")
	settings.set_value("server_pvp_max", "off", false)
	check(await wait_until(func(): return String(cc.net.server_rules.get("pvp_max", "")) == "off", 3.0), "strop serveru z Nastavení hostitele → klientům")
	var sh: Node = host._real_sim(host.net.my_sim)
	var sc: Node = host._real_sim(cc.net.my_sim)
	if sh != null and sc != null:
		var tx: String = host.net.handle_command(1, String(sh.name), "insult", String(sc.name))
		check(tx.contains("nepovoluje"), "strop off platí i pro hostitele", tx)
	settings.reset()
	await _teardown([cc, host])


func _teardown(ws: Array) -> void:
	for w in ws:
		w.net.shutdown()
	await wait_seconds(0.3)
	for w in ws:
		w.get_parent().queue_free()
	await wait_seconds(0.2)
