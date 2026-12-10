extends "res://tests/test_base.gd"
## (c) Návrhy mezi hráči (4. 12. 2026): ProposalPolicy (scripts/net/proposal_policy.gd) + NetSession
## (_open_proposal, odpověď, mute/unmute, vypršení, stažení, despawn) + main.proposal_info + SimAgent
## (_consent_answer: odpověď hráče nahradí hod AI) + Romance.resolve_ask(force_fit) + HUD.proposal_rows.
## Ověřuje: jednotky politiky (typy, volby podle druhu, vlastnictví, limity, odstupy, TTL a rewind, mute,
## sanitizace paketu), fuzz, pojistky v simulaci (bez odpovědi AI za hráče nerozhoduje, podvržené klíče
## nepomohou), offline beze změny, skutečné ENet (dedikovaný server + 2 klienti): flirt/usmíření/rande se
## všemi odpověďmi, soukromí seznamu, podvržené odpovědi, mute/unmute, vypršení bez postihu, stažení,
## odchod postavy; hostitel jako cíl tajné schůzky (lokální seznam, soukromá nápověda o nevěře);
## (d) 9. 12. 2026: návrhy AI postav bez hráče (NPC) hráčům přes stejný dialog – brána serveru, odpovědi,
## limity a odstupy, mute, převzetí NPC hráčem.
## Spuštění: godot_run scene=res://tests/test_proposals.tscn

const Main := preload("res://main.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const ProposalPolicy := preload("res://scripts/net/proposal_policy.gd")
const SimAgent := preload("res://scripts/sim/sim_agent.gd")
const Romance := preload("res://scripts/sim/romance.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")

var clock: Node
var port := 0
var notices := {}


class _DenyContent extends Node:
	func allows_content(_c: String) -> bool:
		return false


func _ready() -> void:
	watchdog_seconds = 230.0
	randomize()
	port = 28400 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	clock.total_minutes = 2000.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units()
	_fuzz()
	_sim_guards()
	_hud_rows()
	await _multiplayer()
	clock.running = false
	finish("test_proposals")


# ------------------------------------------------------------------ jednotky
func _units() -> void:
	section("ProposalPolicy: otevření, typy, volby podle druhu, vlastnictví")
	var pol = ProposalPolicy.new()
	var d := {"actor_name": "Eva Nová", "target_name": "Jan Malý", "hint": "nápověda"}
	var r1: Dictionary = pol.open("SimA", "SimB", "ask_out", d, 100.0)
	check(int(r1["pid"]) == 1 and String(r1["reason"]) == "", "návrh pid 1")
	check(String(pol.open("SimA", "SimA", "flirt", d, 100.0)["reason"]) == "self", "sám sobě nejde")
	check(String(pol.open("SimA", "SimC", "insult", d, 100.0)["reason"]) == "kind", "neznámý druh (urážka) se neotevře")
	check(String(pol.open("SimC", "SimB", "flirt", d, NAN)["reason"]) == "self", "NaN čas odmítnut")
	check(String(pol.open("SimA", "SimC", "flirt", d, 100.0)["reason"]) == "busy_actor", "navrhovatel má nejvýš 1 otevřený návrh")
	check(String(pol.resolve("SimC", 1, "yes", 101.0)["reason"]) == "owner" and pol.pending_count() == 1, "cizí postava neodpoví (owner), nic nezmizí")
	check(String(pol.resolve("SimB", 1.0, "yes", 101.0)["reason"]) == "type", "pid jako float → type")
	check(String(pol.resolve("SimB", "1", "yes", 101.0)["reason"]) == "type", "pid jako String → type")
	check(String(pol.resolve("SimB", 1, 1, 101.0)["reason"]) == "type", "volba jako int → type")
	check(String(pol.resolve("SimB", 1, "reciprocate", 101.0)["reason"]) == "choice", "volba jiného druhu (flirt u rande) → choice")
	check(String(pol.resolve("SimB", 1, "auto", 101.0)["reason"]) == "choice", "„auto“ klient poslat nesmí")
	check(String(pol.resolve("SimB", 77, "yes", 101.0)["reason"]) == "unknown", "neexistující pid → unknown")
	check(String(pol.resolve("", 1, "yes", 101.0)["reason"]) == "owner", "prázdný vlastník → owner")
	d["actor_name"] = "Změněno"
	check(String(pol.get_entry(1)["data"]["actor_name"]) == "Eva Nová", "data se při otevření hluboce kopírují")
	var ok: Dictionary = pol.resolve("SimB", 1, "not_yet", 101.0)
	check(bool(ok["ok"]) and String(ok["answer"]) == "not_yet" and String(ok["entry"]["actor"]) == "SimA", "vlastník odpoví, dostane záznam")
	check(String(pol.resolve("SimB", 1, "yes", 101.0)["reason"]) == "unknown", "dvojí odpověď nejde")
	check(String(pol.open("SimA", "SimB", "flirt", {}, 120.0)["reason"]) == "cooldown" and pol.cooldown_left("SimA", "SimB", 120.0) > 60.0,
		"po záporné odpovědi odstup dvojice (%.0f s)" % pol.cooldown_left("SimA", "SimB", 120.0))
	check(String(pol.open("SimB", "SimA", "flirt", {}, 120.0)["reason"]) == "", "odstup platí jen ve směru navrhovatel → cíl")
	pol.cancel_actor("SimB")
	check(String(pol.open("SimA", "SimB", "flirt", {}, 101.0 + ProposalPolicy.PAIR_COOLDOWN)["reason"]) == "", "po odstupu znovu smí")

	section("ProposalPolicy: kladná odpověď bez odstupu, mapování mute")
	var pp = ProposalPolicy.new()
	var a1 := int(pp.open("A", "B", "bury_hatchet", {"actor_name": "A"}, 10.0)["pid"])
	var ra: Dictionary = pp.resolve("B", a1, "accept", 11.0)
	check(bool(ra["ok"]) and String(ra["answer"]) == "accept" and pp.cooldown_left("A", "B", 12.0) == 0.0, "přijetí bez odstupu")
	for k in ProposalPolicy.KINDS:
		check(ProposalPolicy.sim_answer(k, "mute") == String(ProposalPolicy.DECLINE[k]) and not ProposalPolicy.positive(ProposalPolicy.sim_answer(k, "mute")),
			"mute u %s = %s (záporná)" % [k, ProposalPolicy.DECLINE[k]])
		check(ProposalPolicy.valid_choice(k, "mute") and not ProposalPolicy.valid_choice(k, "auto") and not ProposalPolicy.valid_choice(k, ""), "volby %s" % k)
	check(not ProposalPolicy.valid_choice("insult", "yes"), "neznámý druh nemá volby")

	section("ProposalPolicy: fronta cíle, celkový limit, mute/unmute, drop")
	var pq = ProposalPolicy.new()
	for i in ProposalPolicy.MAX_INBOX:
		check(int(pq.open("A%d" % i, "T", "flirt", {"actor_name": "A%d" % i}, 5.0)["pid"]) > 0, "návrh %d do fronty" % i)
	check(String(pq.open("Z", "T", "flirt", {}, 5.0)["reason"]) == "busy_target", "cíl má nejvýš %d čekajících" % ProposalPolicy.MAX_INBOX)
	check(pq.pending_for("T").size() == ProposalPolicy.MAX_INBOX and pq.pending_for("A0").is_empty(), "seznam jen pro cíl")
	var first: Array = pq.pending_for("T")[0]
	check(first.size() == 4 and String(first[1]) == "flirt" and String(first[2]) == "A0", "položka [pid, druh, jméno, nápověda]")
	var rm: Dictionary = pq.resolve("T", int(first[0]), "mute", 6.0)
	check(bool(rm["ok"]) and String(rm["answer"]) == "brush_off" and pq.muted("T", "A0"), "mute = odbýt + blokace")
	check(String(pq.open("A0", "T", "ask_out", {}, 500.0)["reason"]) == "muted", "zablokovaný navrhovatel nic nenavrhne ani po odstupu")
	check(pq.mutes_of("T") == [["A0", "A0"]] and pq.packet_for("T")["muted"].size() == 1, "seznam blokací v paketu")
	check(not pq.unmute("T", 5) and not pq.unmute("T", "nikdo") and pq.unmute("T", "A0") and not pq.muted("T", "A0"), "unmute: typy, neexistující, platný")
	pq.mute("T", "A1", "A1")
	var dm: Array = pq.drop_muted("T")
	check(dm.size() == 1 and String(dm[0]["actor"]) == "A1" and pq.pending_count("T") == 1, "otevřený návrh zablokovaného se uzavře")
	var ds: Array = pq.drop_sim("T")
	check(ds.size() == 1 and pq.pending_count() == 0 and pq.mutes_of("T").is_empty(), "odchod cíle uzavře jeho návrhy a blokace")
	for i in 40:
		pq.mute("T", "M%02d" % i, "M")
	check(pq.mutes_of("T").size() == ProposalPolicy.MAX_MUTES_PER_TARGET, "blokací nejvýš %d" % ProposalPolicy.MAX_MUTES_PER_TARGET)
	var pt = ProposalPolicy.new()
	for i in ProposalPolicy.MAX_PENDING_TOTAL:
		pt.open("X%d" % i, "Y%d" % i, "flirt", {}, 1.0)
	check(String(pt.open("Q", "W", "flirt", {}, 1.0)["reason"]) == "full", "celkový limit %d" % ProposalPolicy.MAX_PENDING_TOTAL)

	section("ProposalPolicy: vzájemné návrhy ve stejném okamžiku (Grok #639)")
	var pmut = ProposalPolicy.new()
	var x1 := int(pmut.open("A", "B", "ask_out", {}, 5.0)["pid"])
	var x2 := int(pmut.open("B", "A", "ask_out", {}, 5.0)["pid"])
	check(x1 > 0 and x2 > x1 and pmut.pending_for("A").size() == 1 and pmut.pending_for("B").size() == 1, "oba návrhy otevřené, každý čeká na toho druhého, pořadí podle pid")
	check(bool(pmut.resolve("B", x1, "yes", 6.0)["ok"]) and bool(pmut.resolve("A", x2, "yes", 6.0)["ok"]) and pmut.pending_count() == 0,
		"obě odpovědi projdou nezávisle (druhé „ano“ pak v simulaci narazí na „already“ – žádný dvojí vztah)")

	section("ProposalPolicy: lhůta, rewind, stažení")
	var pe = ProposalPolicy.new()
	var e1 := int(pe.open("A", "B", "flirt", {}, 100.0)["pid"])
	var e2 := int(pe.open("C", "B", "ask_out", {}, 1000.0)["pid"])
	check(pe.expire(100.0 + ProposalPolicy.TTL - 0.01).is_empty(), "těsně před lhůtou nic")
	var ex: Array = pe.expire(100.0 + ProposalPolicy.TTL)
	check(ex.size() == 1 and int(ex[0]["pid"]) == e1 and pe.cooldown_left("A", "B", 161.0) > 0.0, "vypršení po lhůtě + odstup dvojice")
	check(pe.expire(500.0).is_empty() and pe.pending_count() == 1, "návrh „z budoucnosti“ (posun hodin zpět) nevyprší")
	check(String(pe.open("A", "B", "flirt", {}, 50.0)["reason"]) == "", "odstup „z budoucnosti“ (rewind) se ignoruje")
	var cn: Array = pe.cancel_actor("C")
	check(cn.size() == 1 and int(cn[0]["pid"]) == e2 and pe.cooldown_left("C", "B", 1001.0) == 0.0, "stažení bez odstupu")
	check(pe.outgoing_of("A") > 0 and pe.outgoing_of("C") == 0, "outgoing_of")

	section("Klient: sanitizace paketu")
	var bad := {"items": [[1, "flirt", "Eva", "ok"], [0, "flirt", "X", ""], [2, "insult", "X", ""], ["3", "flirt", "X", ""],
		[4, "flirt", "", ""], [5, "flirt", "A" + char(0x202E) + "B" + char(7), "h" + char(0x200B)], [6, "ask_out", 7, ""], [7, "flirt", "C", "d"], [8, "flirt", "D", "e"]],
		"muted": [["SimZ", "Zed"], [5, "x"], ["", "y"], ["Bad" + char(0x202E), "z"], ["SimY"]]}
	var sp: Dictionary = ProposalPolicy.sanitize_packet(bad)
	check((sp["items"] as Array).size() == ProposalPolicy.MAX_INBOX, "nejvýš %d položek" % ProposalPolicy.MAX_INBOX)
	check(sp["items"][0] == [1, "flirt", "Eva", "ok"] and sp["items"][1] == [5, "flirt", "AB", "h"], "vadné položky zahozeny, řídicí/bidi znaky odstraněny")
	check(sp["muted"] == [["SimZ", "Zed"]], "blokace: jen platné uzly")
	check(ProposalPolicy.sanitize_packet(null) == {"items": [], "muted": []} and ProposalPolicy.sanitize_packet([1, 2]) == {"items": [], "muted": []}, "nesmysl → prázdný paket")
	var long_name := "Š".repeat(500)
	var sl: Dictionary = ProposalPolicy.sanitize_packet({"items": [[9, "flirt", long_name, long_name]]})
	check(String(sl["items"][0][2]).length() == ProposalPolicy.MAX_NAME_LEN and String(sl["items"][0][3]).length() == ProposalPolicy.MAX_HINT_LEN, "texty oříznuty")


func _fuzz() -> void:
	section("Fuzz: resolve, open a sanitizace na náhodných datech")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4122026
	var pol = ProposalPolicy.new()
	var vals: Array = [0, 1, 2, -1, 2.5, "1", "yes", "mute", null, [], {}, "reciprocate", "accept", "auto", "", 999999999, NAN, true]
	var sims := ["A", "B", "C", "D", ""]
	var crashes := 0
	var foreign_ok := 0
	for i in 600:
		var a: String = sims[rng.randi() % sims.size()]
		var b: String = sims[rng.randi() % sims.size()]
		var kind = (ProposalPolicy.KINDS + ["insult", "", 3])[rng.randi() % 7]
		if rng.randf() < 0.4:
			pol.open(a, b, String(kind) if typeof(kind) == TYPE_STRING else "", {"actor_name": a}, float(i))
		var who: String = sims[rng.randi() % sims.size()]
		var pid = vals[rng.randi() % vals.size()]
		var ch = vals[rng.randi() % vals.size()]
		if typeof(pid) == TYPE_INT and pol._pending.has(int(pid)):
			var owner := String(pol._pending[int(pid)]["target"])
			var res: Dictionary = pol.resolve(who, pid, ch, float(i))
			if bool(res["ok"]) and who != owner:
				foreign_ok += 1
		else:
			pol.resolve(who, pid, ch, float(i))
		if rng.randf() < 0.1:
			pol.expire(float(i))
	check(crashes == 0 and foreign_ok == 0, "600 náhodných kroků: cizí odpověď nikdy neprošla")
	check(pol.pending_count() <= ProposalPolicy.MAX_PENDING_TOTAL, "počet čekajících v mezích (%d)" % pol.pending_count())
	var junk_ok := true
	for i in 300:
		var v: Variant = [null, 1, "x", [], {}, {"items": vals}, {"items": [vals]}, {"muted": [vals]}, {"items": [[rng.randi(), "flirt", str(rng.randi()), "h"]]}][rng.randi() % 9]
		var s: Dictionary = ProposalPolicy.sanitize_packet(v)
		if typeof(s.get("items")) != TYPE_ARRAY or typeof(s.get("muted")) != TYPE_ARRAY:
			junk_ok = false
		for it in s["items"]:
			if typeof(it[0]) != TYPE_INT or int(it[0]) <= 0 or not String(it[1]) in ProposalPolicy.KINDS:
				junk_ok = false
	check(junk_ok, "300 náhodných paketů → vždy bezpečný tvar")


# ------------------------------------------------------------------ pojistky simulace a Romance
func _sim_guards() -> void:
	section("SimAgent._consent_answer: platí jen pro tento cíl a peer")
	var p := Node.new()
	p.name = "SimB"
	check(SimAgent._consent_answer(p, {}) == "", "bez klíčů nic")
	check(SimAgent._consent_answer(p, {"consent_by": "SimC", "consent_peer": 0, "consent_answer": "yes"}) == "", "jiná cílová postava → nic")
	check(SimAgent._consent_answer(p, {"consent_by": "SimB", "consent_peer": "0", "consent_answer": "yes"}) == "", "peer jako String → nic")
	check(SimAgent._consent_answer(p, {"consent_by": "SimB", "consent_peer": 7, "consent_answer": "yes"}) == "", "peer nesedí s vlastníkem (bez světa 0) → nic")
	check(SimAgent._consent_answer(p, {"consent_by": "SimB", "consent_peer": 0, "consent_answer": "yes"}) == "yes", "shoda → odpověď")
	check(SimAgent._consent_answer(null, {"consent_by": "SimB", "consent_peer": 0, "consent_answer": "yes"}) == "", "null cíl → nic")
	p.free()

	section("Romance.resolve_ask: odpověď hráče přebije přitažlivost profilu, ne dospělost")
	var ro = Romance.new()
	var pa := {"age": 30, "aromantic": false, "attracted_to": [], "group": "muzi"}
	var pb := {"age": 29, "aromantic": false, "attracted_to": ["zeny"], "group": "zeny"}
	check(not Romance.fits(pa, pb), "profil B muže nechce")
	check(ro.resolve_ask("A", "B", pa, pb, 1.0, 0.0, 100.0) == "no", "bez odpovědi hráče: ne (profil)")
	check(ro.resolve_ask("A", "C", pa, pb, 1.0, 0.0, 100.0, true) == "yes" and ro.status("A", "C") == "dating", "hráč řekl ano → chodí spolu")
	var kid := pb.duplicate()
	kid["age"] = 17
	check(ro.resolve_ask("D", "E", pa, kid, 1.0, 0.0, 100.0, true) == "no" and ro.status("D", "E") != "dating", "mladší 18 let: ne ani s odpovědí (pojistka)")
	check(ro.resolve_ask("F", "G", pa, pb, 0.0, 0.0, 100.0, true) == "not_yet", "„ještě ne“ (p 0, hod 0)")
	check(ro.resolve_ask("H", "I", pa, pb, 0.0, 0.999999, 100.0, true) == "no", "„ne“ (p 0, hod 0,999999)")


func _hud_rows() -> void:
	section("HUD: řádky návrhů")
	var pkt := {"items": [[3, "ask_out", "Eva Nová", "Tvoje postava k Eva podle svého nastavení necítí přitažlivost."], [4, "flirt", "Jan", ""],
		[5, "secret_date", "Ota", ""], [6, "bury_hatchet", "Ida", ""]], "muted": [["SimZ", "Zed"]]}
	var rows: Array = Hud.proposal_rows(pkt, null)
	var n_exp := 0
	for k in ["ask_out", "flirt", "secret_date", "bury_hatchet"]:
		n_exp += (ProposalPolicy.CHOICES[k] as Array).size()
	check(rows.size() == n_exp + 1, "všechny volby + 1 unmute (%d)" % rows.size())
	check(String(rows[0][0]).begins_with("Eva Nová tě zve na rande (Tvoje postava") and rows[0][1] == ["__proposal", 3, "yes"], "první řádek: rande + soukromá nápověda + meta")
	check(rows.any(func(r): return String(r[0]).ends_with("je mi to nepříjemné") and r[1] == ["__proposal", 4, "uncomfortable"]), "flirt: je mi to nepříjemné")
	check(rows.back()[1] == ["__unmute", "SimZ", ""] and String(rows.back()[0]).contains("Zed"), "zrušení blokace")
	var deny := _DenyContent.new()
	var rows_off: Array = Hud.proposal_rows(pkt, deny)
	check(rows_off.all(func(r): return r[1][0] == "__unmute" or not String(r[1][2]) in ["yes", "not_yet", "reciprocate", "accept"]),
		"obsah vypnutý u hráče → nabídne se jen odmítnutí (%d řádků)" % rows_off.size())
	check(rows_off.all(func(r): return r[1][0] == "__unmute" or (String(r[0]).contains("téma máš vypnuté") and not String(r[0]).contains("rande") and not String(r[0]).contains("přitažlivost"))),
		"vypnuté téma: neutrální text bez obsahu návrhu a bez nápovědy (Grok #639)")
	deny.free()


# ------------------------------------------------------------------ ENet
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


func _free_both(a: Node, b: Node, minutes: int = 1200) -> bool:
	for i in minutes:
		if a.can_join_social(b) and b.can_join_social(a) and not a._is_sleeping() and not b._is_sleeping() \
				and int(a.state) == SimAgent.State.IDLE:
			return true
		clock.advance(1.0)
	return false


## Postaví obě postavy k sobě a nechá je dodělat, co dělají (aby přijatý návrh hned proběhl).
func _ready_pair(a: Node, b: Node) -> bool:
	a.command({"id": "cancel"}, null)
	b.command({"id": "cancel"}, null)
	a.global_position = Vector3(2, 0, 2)
	b.global_position = Vector3(3, 0, 2)
	a.needs.values["energy"] = 90.0
	b.needs.values["energy"] = 90.0
	return _free_both(a, b)


func _wait_field(sim: Node, field: String, minutes: int = 240) -> bool:
	for i in minutes:
		clock.advance(1.0)
		if not (sim.get(field) as Dictionary).is_empty():
			return true
	return false


func _has(bname: String, needle: String) -> bool:
	return (notices[bname] as Array).any(func(t): return String(t).contains(needle))


func _multiplayer() -> void:
	section("ENet: dedikovaný server + 2 klienti")
	Main.household_override = []
	var server := _branch("PropServer", {"mode": "server", "port": port, "clock": clock, "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(server.net.mode == NetSession.Mode.DEDICATED, "dedikovaný server běží")
	var ca := _client("PropClientA", "Navrhovatel")
	check(await wait_until(func(): return ca.net.my_sim != "", 6.0), "klient A přivítán s postavou")
	var cb := _client("PropClientB", "Cíl")
	check(await wait_until(func(): return cb.net.my_sim != "", 6.0), "klient B přivítán s postavou")
	var sa: Node = server._real_sim(ca.net.my_sim)
	var sb: Node = server._real_sim(cb.net.my_sim)
	check(sa != null and sb != null and sa != sb, "postavy hráčů A a B")
	if sa == null or sb == null:
		await _teardown([ca, cb, server])
		return
	var pid_a := int(server.net.owner_peer_of(String(sa.name)))
	var pid_b := int(server.net.owner_peer_of(String(sb.name)))
	check(pid_a > 1 and pid_b > 1 and pid_a != pid_b, "server zná vlastníky (%d, %d)" % [pid_a, pid_b])
	check(int(sa.romance_profile().get("age", 0)) >= 18 and int(sb.romance_profile().get("age", 0)) >= 18, "obě postavy dospělé")
	var net = server.net
	var pol = net.proposal_policy
	var ro = server.dynamics.romance
	var inf = server.dynamics.infidelity
	var rv = server.dynamics.rivalry
	await wait_seconds(0.6)

	section("Pojistka: bez odpovědi hráče AI za něj nerozhoduje")
	check(_ready_pair(sa, sb), "obě postavy volné")
	sa.last_romance = {}
	sa.command(ActionLibrary.get_action("ask_out").duplicate(true), sb)
	check(_wait_field(sa, "last_romance") and String(sa.last_romance.get("outcome", "")) == "not_now" and ro.status(sa.sim_name, sb.sim_name) == "",
		"přímý příkaz bez odpovědi → „teď ne“ (AI za hráče B nekývla)", str(sa.last_romance))
	check(_ready_pair(sa, sb), "volné znovu")
	sa.last_romance = {}
	var forged := ActionLibrary.get_action("ask_out").duplicate(true)
	forged["consent_by"] = String(sb.name)
	forged["consent_peer"] = pid_a
	forged["consent_answer"] = "yes"
	sa.command(forged, sb)
	check(_wait_field(sa, "last_romance") and String(sa.last_romance.get("outcome", "")) == "not_now", "podvržené klíče s peerem navrhovatele nepomohou", str(sa.last_romance))
	for i in 30:
		clock.advance(1.0)

	section("Flirt: návrh čeká, soukromý seznam jen cíli, podvržené odpovědi")
	notices["PropClientA"].clear()
	notices["PropClientB"].clear()
	var q0: int = sa.player_queue.size()
	var r_fl: String = net.handle_command(pid_a, String(sa.name), "flirt", String(sb.name))
	check(r_fl == "" and pol.pending_count(String(sb.name)) == 1 and sa.player_queue.size() == q0, "flirt → návrh čeká, nic se nezačalo (%s)" % r_fl)
	var pf: int = pol.outgoing_of(String(sa.name))
	check(await wait_until(func(): return (cb.net.proposal_inbox["items"] as Array).size() == 1, 3.0), "klient B dostal soukromý seznam")
	if (cb.net.proposal_inbox["items"] as Array).size() == 1:
		var it: Array = cb.net.proposal_inbox["items"][0]
		check(int(it[0]) == pf and String(it[1]) == "flirt" and String(it[2]) == String(sa.sim_name), "položka: pid, flirt, jméno navrhovatele")
	check(await wait_until(func(): return _has("PropClientA", "Čekáš"), 3.0), "navrhovatel ví, že se čeká", str(notices["PropClientA"]))
	await wait_seconds(0.6)
	check((ca.net.proposal_inbox["items"] as Array).is_empty(), "klient A seznam B nevidí")
	var rej0: int = int(net.stats["rejected"])
	ca.net._c2s_proposal_answer.rpc_id(1, pf, "reciprocate")
	cb.net._c2s_proposal_answer.rpc_id(1, str(pf), "reciprocate")
	cb.net._c2s_proposal_answer.rpc_id(1, float(pf), "reciprocate")
	cb.net._c2s_proposal_answer.rpc_id(1, pf, "yes")
	cb.net._c2s_proposal_answer.rpc_id(1, pf, 1)
	check(await wait_until(func(): return int(net.stats["rejected"]) >= rej0 + 5, 3.0) and pol.pending_count(String(sb.name)) == 1,
		"cizí / špatné typy / volba jiného druhu odmítnuty, návrh trvá")
	await wait_seconds(1.1)
	check(_ready_pair(sa, sb), "volné k flirtu")
	sa.last_infidelity = {}
	cb.net.request_proposal_answer(pf, "reciprocate")
	check(await wait_until(func(): return pol.pending_count() == 0, 3.0), "odpověď B doručena")
	check(_wait_field(sa, "last_infidelity") and String(sa.last_infidelity.get("outcome", "")) == "reciprocated",
		"B opětoval(a) → reciprocated (jiskra)", str(sa.last_infidelity))
	check(inf.spark(sa.sim_name, sb.sim_name, float(clock.total_minutes)) > 0.0, "jiskra mezi A a B")
	check(await wait_until(func(): return _has("PropClientA", "odpověděl"), 3.0), "navrhovatel dostal zprávu o odpovědi")
	for i in 20:
		clock.advance(1.0)

	section("Flirt: „je mi to nepříjemné“")
	pol._cooldowns.clear()
	await wait_seconds(1.1)
	check(net.handle_command(pid_a, String(sa.name), "flirt", String(sb.name)) == "", "druhý flirt → návrh")
	var pf2: int = pol.outgoing_of(String(sa.name))
	check(_ready_pair(sa, sb), "volné")
	sa.last_infidelity = {}
	check(net.handle_proposal_answer(pid_b, pf2, "uncomfortable") == "", "odpověď přes server")
	check(_wait_field(sa, "last_infidelity") and String(sa.last_infidelity.get("outcome", "")) == "uncomfortable", "výsledek uncomfortable", str(sa.last_infidelity))
	check(String(pol.open_block(String(sa.name), String(sb.name), "flirt", net._now())) == "cooldown", "po odmítnutí odstup dvojice")
	await wait_seconds(1.1)
	var r_cd: String = net.handle_command(pid_a, String(sa.name), "ask_out", String(sb.name))
	check(r_cd.contains("chvíli"), "další návrh hned → vysvětlení odstupu (%s)" % r_cd)
	for i in 20:
		clock.advance(1.0)

	section("Usmíření: odmítnout")
	pol._cooldowns.clear()
	rv.feel(sa.sim_name, sb.sim_name, "status", 0.8, float(clock.total_minutes))
	await wait_seconds(1.1)
	check(net.handle_command(pid_a, String(sa.name), "bury_hatchet", String(sb.name)) == "", "usmíření → návrh")
	var ph: int = pol.outgoing_of(String(sa.name))
	check(_ready_pair(sa, sb), "volné")
	sa.last_rivalry = {}
	check(net.handle_proposal_answer(pid_b, ph, "refuse") == "", "B odmítá")
	check(_wait_field(sa, "last_rivalry") and String(sa.last_rivalry.get("outcome", "")) == "refused", "výsledek refused", str(sa.last_rivalry))
	for i in 20:
		clock.advance(1.0)

	section("Rande: „ještě ne“ a pak „ano“")
	pol._cooldowns.clear()
	await wait_seconds(1.1)
	var r_ask: String = net.handle_command(pid_a, String(sa.name), "ask_out", String(sb.name))
	check(r_ask == "", "rande → návrh (%s)" % r_ask)
	var pa1: int = pol.outgoing_of(String(sa.name))
	check(_ready_pair(sa, sb), "volné")
	sa.last_romance = {}
	check(net.handle_proposal_answer(pid_b, pa1, "not_yet") == "", "B: ještě ne")
	check(_wait_field(sa, "last_romance") and String(sa.last_romance.get("outcome", "")) == "not_yet" and ro.status(sa.sim_name, sb.sim_name) == "",
		"výsledek not_yet", str(sa.last_romance))
	check(ro.noes(sa.sim_name, sb.sim_name, float(clock.total_minutes)) == 0, "„ještě ne“ se nepočítá jako „ne“")
	clock.advance(Romance.COOLDOWN_NOT_YET + 5.0)
	pol._cooldowns.clear()
	await wait_seconds(1.1)
	check(net.handle_command(pid_a, String(sa.name), "ask_out", String(sb.name)) == "", "znovu rande → návrh")
	var pa2: int = pol.outgoing_of(String(sa.name))
	check(_ready_pair(sa, sb), "volné")
	sa.last_romance = {}
	cb.net.request_proposal_answer(pa2, "yes")
	check(await wait_until(func(): return pol.pending_count() == 0, 3.0), "ano doručeno")
	check(_wait_field(sa, "last_romance") and String(sa.last_romance.get("outcome", "")) == "yes" and ro.status(sa.sim_name, sb.sim_name) == "dating",
		"B řekl(a) ano → chodí spolu (bez ohledu na hod AI)", str(sa.last_romance))
	await wait_seconds(0.3)
	check(net.handle_command(pid_a, String(sa.name), "flirt", String(sb.name)) == "" and pol.pending_count() == 0,
		"flirt s vlastní partnerkou/partnerem jde rovnou (bez dialogu)")
	sa.command({"id": "cancel"}, null)

	section("Vypršení: mlčení není odmítnutí")
	pol.cancel_actor(String(sa.name))
	pol._cooldowns.clear()
	ro.pairs.erase(Romance.key(sa.sim_name, sb.sim_name))
	await wait_seconds(1.1)
	notices["PropClientA"].clear()
	check(net.handle_command(pid_a, String(sa.name), "ask_out", String(sb.name)) == "", "rande → návrh")
	var pe: int = pol.outgoing_of(String(sa.name))
	var noes0: int = ro.noes(sa.sim_name, sb.sim_name, float(clock.total_minutes))
	if pol._pending.has(pe):
		pol._pending[pe]["t"] = net._now() - ProposalPolicy.TTL - 1.0
	check(await wait_until(func(): return pol.pending_count() == 0, 3.0), "server návrh po lhůtě uzavřel")
	check(await wait_until(func(): return _has("PropClientA", "neodpověděl"), 3.0), "navrhovatel to ví", str(notices["PropClientA"]))
	check(ro.noes(sa.sim_name, sb.sim_name, float(clock.total_minutes)) == noes0 and ro.status(sa.sim_name, sb.sim_name) == "", "žádný postih ani „ne“")
	check(await wait_until(func(): return (cb.net.proposal_inbox["items"] as Array).is_empty(), 3.0), "seznam B se vyprázdnil")

	section("Stažení návrhu („Zrušit, co dělá“) a odchod postavy")
	pol._cooldowns.clear()
	await wait_seconds(1.1)
	check(net.handle_command(pid_a, String(sa.name), "flirt", String(sb.name)) == "", "flirt → návrh")
	check(net.handle_command(pid_a, String(sa.name), "cancel", "") == "" and pol.pending_count() == 0, "zrušit = stáhnout")
	check(await wait_until(func(): return (cb.net.proposal_inbox["items"] as Array).is_empty(), 3.0), "B už nic nevidí")
	check(pol.cooldown_left(String(sa.name), String(sb.name), net._now()) == 0.0, "stažení bez odstupu")
	await wait_seconds(1.1)
	notices["PropClientA"].clear()
	check(net.handle_command(pid_a, String(sa.name), "flirt", String(sb.name)) == "", "flirt → návrh")
	net._proposal_drop_sim(String(sb.name))
	check(pol.pending_count() == 0 and await wait_until(func(): return _has("PropClientA", "návrh padá"), 3.0), "odchod cíle: návrh padá a navrhovatel to ví")

	section("Odmítnout a už nic nenavrhovat (mute) + zrušení blokace")
	await wait_seconds(1.1)
	notices["PropClientA"].clear()
	check(net.handle_command(pid_a, String(sa.name), "flirt", String(sb.name)) == "", "flirt → návrh")
	var pm: int = pol.outgoing_of(String(sa.name))
	cb.net.request_proposal_answer(pm, "mute")
	check(await wait_until(func(): return pol.muted(String(sb.name), String(sa.name)), 3.0), "blokace zapsána")
	check(await wait_until(func(): return _has("PropClientB", "Zrušit to jde"), 3.0), "B dostal potvrzení blokace a ví, kde ji zrušit (Grok #639)", str(notices["PropClientB"]))
	check(await wait_until(func(): return _has("PropClientA", "nepřijímá"), 3.0), "navrhovatel ví, že návrhy nepřijímá")
	check(await wait_until(func(): return (cb.net.proposal_inbox["muted"] as Array).size() == 1, 3.0), "B vidí blokaci (lze zrušit)")
	pol._cooldowns.clear()
	await wait_seconds(1.1)
	var r_mu: String = net.handle_command(pid_a, String(sa.name), "ask_out", String(sb.name))
	check(r_mu.contains("nepřijímá") and pol.pending_count() == 0, "zablokovaný nic nenavrhne (%s)" % r_mu)
	var rj: int = int(net.stats["rejected"])
	ca.net._c2s_proposal_unmute.rpc_id(1, String(sa.name))
	cb.net._c2s_proposal_unmute.rpc_id(1, 12345)
	check(await wait_until(func(): return int(net.stats["rejected"]) >= rj + 2, 3.0) and pol.muted(String(sb.name), String(sa.name)),
		"A si blokaci zrušit nemůže, špatný typ odmítnut")
	await wait_seconds(1.1)
	cb.net.request_proposal_unmute(String(sa.name))
	check(await wait_until(func(): return not pol.muted(String(sb.name), String(sa.name)), 3.0), "B blokaci zrušil(a)")
	check(await wait_until(func(): return (cb.net.proposal_inbox["muted"] as Array).is_empty(), 3.0), "seznam blokací prázdný")

	section("Přijatý návrh, ale cíl teď nemůže → oba to vědí")
	pol._cooldowns.clear()
	ro.pairs.erase(Romance.key(sa.sim_name, sb.sim_name))
	await wait_seconds(1.1)
	check(_ready_pair(sa, sb), "volné")
	check(net.handle_command(pid_a, String(sa.name), "ask_out", String(sb.name)) == "", "rande → návrh")
	var pz: int = pol.outgoing_of(String(sa.name))
	notices["PropClientA"].clear()
	notices["PropClientB"].clear()
	var e0: float = float(sb.needs.values["energy"])
	sb.needs.values["energy"] = 1.0
	var miss0: int = int(net.stats.get("proposals_missed", 0))
	check(net.handle_proposal_answer(pid_b, pz, "yes") == "", "B: ano")
	check(int(net.stats.get("proposals_missed", 0)) == miss0 + 1 and ro.status(sa.sim_name, sb.sim_name) == "", "cíl vyčerpaný → návrh nevyšel (nic se nezměnilo)")
	check(await wait_until(func(): return _has("PropClientA", "nevyšel") and _has("PropClientB", "nevyšel"), 3.0), "oba hráči to vědí", str(notices))
	check(pol.cooldown_left(String(sa.name), String(sb.name), net._now()) == 0.0, "bez odstupu – můžou to zkusit znovu")
	sb.needs.values["energy"] = e0

	section("Server: neznámý peer, výkon")
	check(net.handle_proposal_answer(99999, 1, "yes") == "Neznámý hráč.", "neznámý peer odmítnut")
	var st0: int = int(net.stats.get("proposals_stale", 0))
	var q1: int = sa.player_queue.size()
	net._proposal_deliver({"actor": String(sa.name), "target": String(sb.name), "kind": "ask_out", "data": {}}, "yes", 4242)
	check(int(net.stats.get("proposals_stale", 0)) == st0 + 1 and sa.player_queue.size() == q1 and ro.status(sa.sim_name, sb.sim_name) == "",
		"odpověď od peeru, který cíl neovládá, se nedoručí (audit Gemini #5)")
	var t0 := Time.get_ticks_usec()
	var pb = ProposalPolicy.new()
	for i in 1000:
		var o: Dictionary = pb.open("A%d" % (i % 50), "T%d" % (i % 7), "flirt", {"actor_name": "A"}, float(i))
		if int(o["pid"]) > 0:
			pb.resolve("T%d" % (i % 7), int(o["pid"]), "brush_off", float(i))
		pb.pending_for("T%d" % (i % 7))
	var us := float(Time.get_ticks_usec() - t0) / 1000.0
	check(us < 200.0, "1000 × open/resolve/pending_for: %.1f µs na krok" % us)
	await _npc_proposals(server, ca, cb, sa, sb, pid_a, pid_b)
	await _teardown([ca, cb, server])
	await _host_mode()


## (d) Návrhy NPC hráčům (9. 12. 2026): AI postava bez hráče otevře stejný návrh jako hráč, vlastník cílové
## postavy odpoví v dialogu. Server rozhoduje o všem (kdo smí, odstupy, limity), převzaté NPC návrh ruší.
func _npc_proposals(server: Node, ca: Node, cb: Node, sa: Node, sb: Node, pid_a: int, pid_b: int) -> void:
	section("NPC → hráč: kdo smí navrhnout (rozhoduje server)")
	var net = server.net
	var pol = net.proposal_policy
	var ro = server.dynamics.romance
	var rv = server.dynamics.rivalry
	var inf = server.dynamics.infidelity
	var npcs: Array = []
	for s in server.sims:
		if is_instance_valid(s) and s.has_method("command") and s != sa and s != sb and int(net.owner_peer_of(String(s.name))) == 0 \
				and not net.is_held(String(s.name)) and int(s.romance_profile().get("age", 0)) >= 18:
			npcs.append(s)
	check(npcs.size() >= 1, "na serveru je dospělá AI postava bez hráče (%d)" % npcs.size())
	if npcs.is_empty():
		return
	var x: Node = npcs[0]
	sa.command({"id": "cancel"}, null)
	pol._pending.clear()
	pol._cooldowns.clear()
	pol._mutes.clear()
	net._npc_prop_last.clear()
	net._npc_prop_target.clear()
	for k in [Romance.key(x.sim_name, sb.sim_name), Romance.key(sa.sim_name, sb.sim_name)]:
		ro.pairs.erase(k)
	await wait_seconds(1.1)
	var now := float(clock.total_minutes)
	check(net.npc_proposal_block(sa, sb, "flirt") == "actor_owned", "postava hráče (ani autonomní AI) za svého hráče nenavrhuje")
	if npcs.size() >= 2:
		check(net.npc_proposal_block(x, npcs[1], "flirt") == "target_free", "NPC → NPC dál jen přes AI (bez dialogu)")
	var saved_b: String = String(net.players[pid_b]["sim"])
	net.players[pid_b]["sim"] = ""
	check(net.npc_proposal_block(x, sb, "flirt") == "target_free", "postava bez hráče jako cíl → žádný dialog (AI jako dřív)")
	net.players[pid_b]["sim"] = saved_b
	check(net.npc_proposal_block(x, sb, "insult") == "kind" and net.npc_proposal_block(x, x, "flirt") == "self", "jen druhy návrhů, ne sám sobě")
	check(net.npc_proposal_block(x, sb, "bury_hatchet") == "blocked", "usmíření bez rivality → blokace (proposal_info)")
	check(cb.net.npc_proposal_block(x, sb, "flirt") == "offline", "klient o NPC návrzích nerozhoduje (jen autorita)")
	check(x.npc_can_propose(sb, "flirt") == (net.npc_proposal_block(x, sb, "flirt") == "") and not sa.npc_can_propose(sb, "flirt"),
		"SimAgent.npc_can_propose = verdikt serveru; postava hráče nikdy")
	rv.feel(sa.sim_name, sb.sim_name, "status", 0.8, now)
	check(rv.ai_hatchet_score(sa, sb, 1.0, 1.0, now) == 0.0, "autonomní AI postavy hráče usmíření s jiným hráčem nezkouší (dřív AI odpověděla za hráče)")

	section("NPC → hráč: usmíření – návrh, soukromý seznam, „přijmout“")
	rv.feel(x.sim_name, sb.sim_name, "status", 0.8, now)
	check(net.npc_proposal_block(x, sb, "bury_hatchet") == "", "s rivalitou NPC smí navrhnout")
	check(_ready_pair(x, sb), "volné")
	x.last_rivalry = {}
	x.by_player = false
	x.start_plan(ActionLibrary.get_action("bury_hatchet").duplicate(true), sb)
	check(_wait_field(x, "last_rivalry") and String(x.last_rivalry.get("outcome", "")) == "proposed",
		"AI NPC místo odpovědi za hráče otevřela návrh", str(x.last_rivalry))
	check(pol.npc_pending_for(String(sb.name)) == 1 and int(net.stats.get("npc_proposals", 0)) >= 1, "návrh čeká jako NPC návrh")
	check(rv.hatchet_block(x.sim_name, sb.sim_name, float(clock.total_minutes)) == "" and rv.heat(x.sim_name, sb.sim_name, float(clock.total_minutes)) > 0.0,
		"zatím se nic nerozhodlo (rivalita trvá)")
	check(await wait_until(func(): return (cb.net.proposal_inbox["items"] as Array).size() == 1, 3.0), "hráč B dostal soukromý seznam")
	var pid := 0
	if (cb.net.proposal_inbox["items"] as Array).size() == 1:
		var it: Array = cb.net.proposal_inbox["items"][0]
		pid = int(it[0])
		check(String(it[1]) == "bury_hatchet" and String(it[2]) == String(x.sim_name) and String(it[3]).begins_with(net.NPC_PROPOSAL_HINT),
			"položka: usmíření, jméno NPC, nápověda „Postava bez hráče.“ (%s)" % str(it))
	await wait_seconds(0.5)
	check((ca.net.proposal_inbox["items"] as Array).is_empty(), "hráč A cizí seznam nevidí")
	check(net.npc_proposal_block(x, sb, "flirt") == "target_gap", "další NPC návrh na tutéž postavu hned ne (reálný odstup %d s)" % int(net.NPC_PROPOSAL_TARGET_GAP_S))
	net._npc_prop_target.clear()
	check(net.npc_proposal_block(x, sb, "flirt") == "npc_pending", "nejvýš 1 čekající NPC návrh na postavu (%s)" % net.npc_proposal_block(x, sb, "flirt"))
	check(_ready_pair(x, sb), "volné k usmíření")
	x.last_rivalry = {}
	cb.net.request_proposal_answer(pid, "accept")
	check(await wait_until(func(): return pol.pending_count() == 0, 3.0), "odpověď hráče doručena")
	check(_wait_field(x, "last_rivalry") and String(x.last_rivalry.get("outcome", "")) == "accepted",
		"hráč přijal → NPC a postava hráče zakopaly sekeru", str(x.last_rivalry))
	check(int(net.stats.get("npc_proposals_answered", 0)) >= 1, "statistika odpovědí na NPC návrhy")
	net._npc_prop_target.clear()
	check(net.npc_proposal_block(x, sb, "bury_hatchet") == "pair_gap", "odstup NPC → postava a druh v herním čase (%d min)" % int(net.NPC_PROPOSAL_GAP_MIN))
	for i in 20:
		clock.advance(1.0)

	section("NPC → hráč: rande – „ano“ hráče platí bez ohledu na hod AI")
	net._npc_prop_target.clear()
	pol._cooldowns.clear()
	for nm in [x.sim_name, sb.sim_name]:
		var pp: String = ro.partner_of(nm)
		if pp != "":
			ro.pairs.erase(Romance.key(nm, pp))
	await wait_seconds(1.1)
	check(net.npc_proposal_block(x, sb, "ask_out") == "", "NPC smí pozvat na rande")
	check(_ready_pair(x, sb), "volné")
	x.last_romance = {}
	x.by_player = false
	x.start_plan(ActionLibrary.get_action("ask_out").duplicate(true), sb)
	check(_wait_field(x, "last_romance") and String(x.last_romance.get("outcome", "")) == "proposed", "návrh rande otevřen", str(x.last_romance))
	check(ro.status(x.sim_name, sb.sim_name) == "", "bez odpovědi nic")
	var pa: int = pol.outgoing_of(String(x.name))
	check(_ready_pair(x, sb), "volné")
	x.last_romance = {}
	check(net.handle_proposal_answer(pid_a, pa, "yes") != "" and pol.pending_count() == 1, "cizí hráč (A) za B neodpoví")
	await wait_seconds(1.1)
	check(net.handle_proposal_answer(pid_b, pa, "yes") == "", "B: ano")
	check(_wait_field(x, "last_romance") and String(x.last_romance.get("outcome", "")) == "yes" and ro.status(x.sim_name, sb.sim_name) == "dating",
		"NPC a postava hráče spolu chodí", str(x.last_romance))
	ro.pairs.erase(Romance.key(x.sim_name, sb.sim_name))
	for i in 20:
		clock.advance(1.0)

	section("NPC → hráč: flirt → mute; zablokované NPC nic nenavrhne a AI ho nezkouší")
	net._npc_prop_target.clear()
	net._npc_prop_last.clear()
	pol._cooldowns.clear()
	inf._last_ai.erase(x.sim_name)
	await wait_seconds(1.1)
	var fb: String = net.npc_proposal_block(x, sb, "flirt")
	check(fb == "", "NPC smí flirtovat (%s)" % fb)
	check(_ready_pair(x, sb), "volné")
	x.last_infidelity = {}
	x.by_player = false
	x.start_plan(ActionLibrary.get_action("flirt").duplicate(true), sb)
	check(_wait_field(x, "last_infidelity") and String(x.last_infidelity.get("outcome", "")) == "proposed", "návrh flirtu otevřen", str(x.last_infidelity))
	var pm: int = pol.outgoing_of(String(x.name))
	check(_ready_pair(x, sb), "volné")
	x.last_infidelity = {}
	cb.net.request_proposal_answer(pm, "mute")
	check(await wait_until(func(): return pol.muted(String(sb.name), String(x.name)), 3.0), "blokace NPC zapsána")
	check(_wait_field(x, "last_infidelity") and String(x.last_infidelity.get("outcome", "")) == "brushed_off",
		"mute = odbýt (NPC dostane košem, žádná jiskra)", str(x.last_infidelity))
	net._npc_prop_target.clear()
	net._npc_prop_last.clear()
	pol._cooldowns.clear()
	inf._last_ai.erase(x.sim_name)
	check(net.npc_proposal_block(x, sb, "flirt") == "muted", "zablokované NPC nic nenavrhne")
	check(inf.ai_flirt_score(x, sb, 1.0, ro, float(clock.total_minutes)) == 0.0, "skóre AI flirtu na zablokovanou postavu hráče = 0")
	await wait_seconds(1.1)
	cb.net.request_proposal_unmute(String(x.name))
	check(await wait_until(func(): return not pol.muted(String(sb.name), String(x.name)), 3.0), "hráč blokaci NPC zrušil(a)")

	section("NPC → hráč: převzetí navrhovatele hráčem, starý návrh hráče bez hráče")
	pol._cooldowns.clear()
	var o: Dictionary = pol.open(String(x.name), String(sb.name), "flirt", {"actor_name": String(x.sim_name), "hint": "", "npc": true}, net._now())
	check(int(o["pid"]) > 0, "NPC návrh otevřen")
	var saved: String = String(net.players[pid_a]["sim"])
	net.players[pid_a]["sim"] = String(x.name)
	var q0: int = x.player_queue.size()
	var st0: int = int(net.stats.get("proposals_stale", 0))
	await wait_seconds(1.1)
	check(net.handle_proposal_answer(pid_b, int(o["pid"]), "reciprocate") == "", "B odpověděl(a)")
	net.players[pid_a]["sim"] = saved
	check(int(net.stats.get("proposals_stale", 0)) == st0 + 1 and x.player_queue.size() == q0,
		"NPC mezitím převzal hráč → odpověď neplatí (nezaváže člověka, který nic nenavrhl)")
	var st1: int = int(net.stats.get("proposals_stale", 0))
	net._proposal_deliver({"actor": String(x.name), "target": String(sb.name), "kind": "flirt", "data": {}}, "reciprocate", pid_b)
	check(int(net.stats.get("proposals_stale", 0)) == st1 + 1 and x.player_queue.size() == q0, "hráčský návrh od postavy bez hráče se nedoručí (beze změny)")

	section("NPC → hráč: odchod postavy zahodí její odstupy (recyklace jmen, audit Gemini)")
	net._npc_prop_note(String(x.name), String(sb.name), "flirt")
	net._npc_prop_note("JinyNPC", "JinyCil", "flirt")
	net._proposal_drop_sim(String(sb.name))
	check(not net._npc_prop_target.has(String(sb.name)) and not net._npc_prop_last.has("%s|%s|flirt" % [x.name, sb.name])
		and net._npc_prop_last.has("JinyNPC|JinyCil|flirt"), "odstupy odcházející postavy pryč, ostatní zůstávají")
	net._npc_prop_last.clear()
	net._npc_prop_target.clear()

	section("NPC → hráč: paměť odstupů je omezená")
	for i in 700:
		net._npc_prop_note("N%d" % i, "T%d" % (i % 5), "flirt")
	check(net._npc_prop_last.size() <= net.NPC_PROPOSAL_MAX_KEYS and net._npc_prop_target.size() <= 5, "nejvýš %d záznamů (%d)" % [net.NPC_PROPOSAL_MAX_KEYS, net._npc_prop_last.size()])
	net._npc_prop_last.clear()
	net._npc_prop_target.clear()


## Listen server: hostitel (peer 1) je cíl – seznam návrhů žije lokálně (bez RPC). Tajná schůzka se
## soukromou nápovědou o nevěře jen hostiteli.
func _host_mode() -> void:
	section("Hostitel jako cíl: tajná schůzka")
	port += 1
	Main.household_override = []
	var host := _branch("PropHost", {"mode": "host", "port": port, "clock": clock, "name": "Hostitel", "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	check(host.net.mode == NetSession.Mode.HOST and host.net.my_sim != "", "hostitel hraje za %s" % host.net.my_sim)
	var cc := _client("PropHostClient", "Host-klient")
	check(await wait_until(func(): return cc.net.my_sim != "", 6.0), "klient přivítán")
	var sh: Node = host._real_sim(host.net.my_sim)
	var sc: Node = host._real_sim(cc.net.my_sim)
	var x: Node = null
	for s in host.sims:
		if is_instance_valid(s) and s.has_method("command") and s != sh and s != sc and int(s.romance_profile().get("age", 0)) >= 18:
			x = s
			break
	check(sh != null and sc != null and x != null, "hostitel, klient a dospělá AI postava")
	if sh == null or sc == null or x == null:
		await _teardown([cc, host])
		return
	var ro = host.dynamics.romance
	var inf = host.dynamics.infidelity
	var now := float(clock.total_minutes)
	ro.resolve_ask(x.sim_name, sh.sim_name, x.romance_profile(), sh.romance_profile(), 1.0, 0.0, now, true)
	check(ro.partner_of(sh.sim_name) == x.sim_name, "hostitelova postava chodí s AI postavou")
	inf._add_spark(sc.sim_name, sh.sim_name, 0.6, now)
	check(host.infidelity_date_block(sc, sh) == "", "mezi klientem a hostitelem jiskří, schůzka dává smysl")
	var pid_c := int(host.net.owner_peer_of(String(sc.name)))
	notices["PropHost"].clear()
	var r: String = host.net.handle_command(pid_c, String(sc.name), "secret_date", String(sh.name))
	check(r == "" and host.net.proposal_policy.pending_count(String(sh.name)) == 1, "návrh tajné schůzky čeká na hostitele (%s)" % r)
	var items: Array = host.net.proposal_inbox["items"]
	check(items.size() == 1 and String(items[0][1]) == "secret_date", "hostitel má návrh lokálně")
	if items.size() == 1:
		check(String(items[0][3]).contains("nevěra"), "soukromá nápověda hostiteli: byla by to nevěra (%s)" % String(items[0][3]))
	await wait_seconds(0.7)
	check((cc.net.proposal_inbox["items"] as Array).is_empty(), "klient (navrhovatel) seznam hostitele nevidí")
	# Partner hostitelovy postavy o návrhu nic neví (žádná replika, žádný stav).
	check(inf.suspicion_of(x.sim_name, sh.sim_name, float(clock.total_minutes)) == 0.0, "partner(ka) o návrhu neví")
	sc.global_position = Vector3(2, 0, 2)
	sh.global_position = Vector3(3, 0, 2)
	x.global_position = Vector3(30, 0, 30)
	check(_free_both(sc, sh), "volné")
	sc.last_infidelity = {}
	host.net.request_proposal_answer(int(items[0][0]) if items.size() == 1 else 0, "yes")
	check(host.net.proposal_policy.pending_count() == 0 and (host.net.proposal_inbox["items"] as Array).is_empty(), "hostitel odpověděl, seznam prázdný")
	check(_wait_field(sc, "last_infidelity") and String(sc.last_infidelity.get("outcome", "")) == "yes", "tajná schůzka proběhla (yes)", str(sc.last_infidelity))
	check(inf.affair_dates(sc.sim_name, sh.sim_name) >= 1, "románek zaznamenán")
	host.net.request_proposal_answer(int(items[0][0]) if items.size() == 1 else 0, "yes")
	check(_has("PropHost", "vyřízené"), "druhá odpověď odmítnuta s vysvětlením", str(notices["PropHost"]))

	section("Strukturálně daný výsledek: zadaný cíl → bez dialogu, „mám někoho“")
	for i in 30:
		clock.advance(1.0)
	sc.global_position = Vector3(2, 0, 2)
	sh.global_position = Vector3(3, 0, 2)
	check(_free_both(sc, sh), "volné")
	sc.last_romance = {}
	var r_auto: String = host.net.handle_command(pid_c, String(sc.name), "ask_out", String(sh.name))
	check(r_auto == "" and host.net.proposal_policy.pending_count() == 0, "rande zadané postavě: žádný dialog (%s)" % r_auto)
	check(_wait_field(sc, "last_romance") and String(sc.last_romance.get("outcome", "")) == "taken" and ro.partner_of(sh.sim_name) == x.sim_name,
		"výsledek „mám někoho“, vztah hostitele trvá", str(sc.last_romance))
	await _teardown([cc, host])


func _teardown(ws: Array) -> void:
	for w in ws:
		w.net.shutdown()
	await wait_seconds(0.3)
	for w in ws:
		w.get_parent().queue_free()
	await wait_seconds(0.2)
