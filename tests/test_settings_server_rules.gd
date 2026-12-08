extends "res://tests/test_base.gd"
## (d) Pravidla serveru v panelu Nastavení (7. 12. 2026).
## ServerRules v2 (pvp_state + striktní validace, scope/scope_note, panel_lines), NetSession (potvrzený stav
## ochrany jen vlastníkovi: vstup, změna, odklad po útoku, prodloužení dalším útokem, uplynutí; rules_view),
## SettingsMenu (sekce „Server a hráči“, poznámky rozsahu, zamčený strop na klientu, živá aktualizace).
## Skutečné ENet: hostitel (listen server) + klient. Spuštění: godot_run scene=res://tests/test_settings_server_rules.tscn

const Main := preload("res://main.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const GameClockScript := preload("res://scripts/core/game_clock.gd")
const Rules := preload("res://scripts/net/server_rules.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")

var clock: Node
var settings: Node
var port := 0


class StubSettings:
	extends RefCounted
	var v := {"mental_health": "full", "addiction": true, "sh_ed_topics": false, "adult_intimacy": false, "server_pvp_max": "soft"}
	func get_value(k: String) -> Variant:
		return v.get(k)


func _ready() -> void:
	watchdog_seconds = 120.0
	randomize()
	port = 29200 + randi() % 600
	clock = get_node("/root/GameClock")
	clock.running = false
	clock.set_speed(0)
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_state_units()
	_state_fuzz()
	_scope_units()
	_panel_units()
	_menu_offline()
	await _enet()
	settings.reset()
	finish("test_settings_server_rules")


# ------------------------------------------------------------------ pvp_state
func _state_units() -> void:
	section("ServerRules.pvp_state: stavba a normalizace")
	var a := Rules.pvp_state("open")
	check(a == {"v": 1, "mode": "open", "pending": "", "secs": 0}, "bez odkladu: pending prázdné, secs 0", str(a))
	var b := Rules.pvp_state("open", "off", 87.2)
	check(b["pending"] == "off" and b["secs"] == 88, "odklad: sekundy nahoru na celé", str(b))
	check(Rules.pvp_state("soft", "soft", 50)["pending"] == "" and Rules.pvp_state("soft", "soft", 50)["secs"] == 0, "pending = mode → nic nečeká")
	check(Rules.pvp_state("nesmysl")["mode"] == Rules.PVP_DEFAULT, "neplatný mode → výchozí")
	check(Rules.pvp_state("open", "off", NAN)["secs"] >= 1 and Rules.pvp_state("open", "off", 99999)["secs"] == Rules.PVP_STATE_MAX_SECS and Rules.pvp_state("open", "off", -5)["secs"] == 1,
		"sekundy omezené 1..MAX")
	for m in Rules.PVP_MODES:
		for p in Rules.PVP_MODES + [""]:
			var st := Rules.pvp_state(m, p, 30)
			# Server vždy staví jen stavy, které klient přijme – pending vyšší ochrany; jinak normalizace.
			if p != "" and Rules.rank(p) < Rules.rank(m):
				check(Rules.validate_pvp_state(st) == st, "stav %s → %s projde validací" % [m, p])
			elif p != "" and Rules.rank(p) > Rules.rank(m):
				var forged := {"v": 1, "mode": m, "pending": p, "secs": 30}
				check(st["pending"] == "" and Rules.validate_pvp_state(forged).is_empty(),
					"čekání na MENŠÍ ochranu (%s → %s): server ho nepostaví a klient podvrh odmítne (snížení platí hned)" % [m, p])

	section("ServerRules.validate_pvp_state: tvrdé případy")
	var ok := Rules.pvp_state("open", "soft", 40)
	var bad: Array = [
		null, 5, "x", [], {},
		{"v": 1, "mode": "open", "pending": "", "secs": 0, "extra": 1},
		{"v": 1, "mode": "open", "pending": ""},
		{"v": 2, "mode": "open", "pending": "", "secs": 0},
		{"v": 1.0, "mode": "open", "pending": "", "secs": 0},
		{"v": 1, "mode": &"open", "pending": "", "secs": 0},
		{"v": 1, "mode": "OPEN", "pending": "", "secs": 0},
		{"v": 1, "mode": "open", "pending": "", "secs": 5},
		{"v": 1, "mode": "open", "pending": "soft", "secs": 0},
		{"v": 1, "mode": "open", "pending": "soft", "secs": 601},
		{"v": 1, "mode": "open", "pending": "soft", "secs": 40.0},
		{"v": 1, "mode": "open", "pending": "open", "secs": 40},
		{"v": 1, "mode": "off", "pending": "soft", "secs": 40},
		{1: 1, "mode": "open", "pending": "", "secs": 0},
		{"v": 1, "mode": "open", "pending": "soft", "secs": NAN},
		{"v": 1, "mode": "open", "pending": "soft", "secs": INF},
		{"v": 1, "mode": "open", "pending": "soft", "secs": -5},
		{"v": 1, "mode": "open", "pending": "soft", "secs": 0},
	]
	var all_bad := true
	for x in bad:
		if not Rules.validate_pvp_state(x).is_empty():
			all_bad = false
			print("    prošlo: ", x)
	check(all_bad, "%d podvržených / poškozených paketů odmítnuto" % bad.size())
	check(Rules.validate_pvp_state(ok) == ok and Rules.validate_pvp_state(ok) != null, "platný stav beze změny")


func _state_fuzz() -> void:
	section("ServerRules.validate_pvp_state: fuzz 3000 mutací")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7122026
	var vals: Array = [null, 0, 1, -1, 2, 90, 600, 601, 1.5, "", "off", "soft", "open", "x", &"soft", [], {}, true, "\u202eopen"]
	var accepted := 0
	var invariant_ok := true
	for i in 3000:
		var d := {}
		if i % 2 == 0:
			# Platný základ s jednou mutací – pokryje hranice (secs 0/1/600/601, pořadí ochrany).
			d = Rules.pvp_state(Rules.PVP_MODES[rng.randi() % 3], Rules.PVP_MODES[rng.randi() % 3], rng.randi_range(1, 600))
			var k: String = Rules.PVP_STATE_KEYS[rng.randi() % 4]
			if rng.randf() < 0.7:
				d[k] = vals[rng.randi() % vals.size()]
		else:
			for k in Rules.PVP_STATE_KEYS:
				if rng.randf() < 0.9:
					d[k] = vals[rng.randi() % vals.size()]
			if rng.randf() < 0.5:
				d["v"] = 1
		if rng.randf() < 0.1:
			d["junk"] = 1
		var r := Rules.validate_pvp_state(d)
		if r.is_empty():
			continue
		accepted += 1
		var pend := String(r["pending"])
		if r.size() != 4 or not Rules.valid_mode(r["mode"]) \
				or (pend == "" and int(r["secs"]) != 0) \
				or (pend != "" and (Rules.rank(pend) >= Rules.rank(r["mode"]) or int(r["secs"]) < 1 or int(r["secs"]) > 600)):
			invariant_ok = false
		if Rules.validate_pvp_state(r) != r:
			invariant_ok = false
	check(invariant_ok, "každý přijatý paket splňuje invarianty a je pevný bod validace (přijato %d)" % accepted)
	check(accepted > 300 and accepted < 3000, "fuzz pokryl přijetí i odmítnutí", str(accepted))


# ------------------------------------------------------------------ rozsah voleb
func _scope_units() -> void:
	section("ServerRules.scope: kdo o které volbě rozhoduje")
	var exp := {
		"offline": {"mental_health": "local", "addiction": "local", "server_pvp_max": "local", "pvp_pref": "local", "profanity": ""},
		"host": {"mental_health": "server", "addiction": "server", "server_pvp_max": "server", "pvp_pref": "player", "profanity": ""},
		"client": {"mental_health": "display", "addiction": "display", "sh_ed_topics": "display", "adult_intimacy": "display",
			"server_pvp_max": "host_only", "pvp_pref": "player", "profanity": "", "distortion_fx": ""},
		"dedicated": {"adult_intimacy": "server"},
	}
	var wrong: Array = []
	for nm in exp:
		for k in exp[nm]:
			if Rules.scope(k, nm) != exp[nm][k]:
				wrong.append("%s/%s=%s" % [nm, k, Rules.scope(k, nm)])
	check(wrong.is_empty(), "matice rozsahů", str(wrong))
	check(Rules.scope_note("mental_health", "client").contains("jen to, co uvidíš"), "klient: duševní zdraví = jen moje obrazovka")
	check(Rules.scope_note("addiction", "host").contains("celý server"), "hostitel: platí pro celý server")
	check(Rules.scope_note("server_pvp_max", "client").contains("hostitel"), "klient: strop určuje hostitel")
	check(Rules.scope_note("addiction", "offline") == "" and Rules.scope_note("profanity", "client") == "", "offline a nesíťové volby bez poznámky")


# ------------------------------------------------------------------ text panelu
func _panel_units() -> void:
	section("ServerRules.panel_lines")
	var gs := StubSettings.new()
	var off := Rules.panel_lines({"mode": "offline"}, gs)
	check(" ".join(off["lines"]).contains("Hraješ sám") and " ".join(off["lines"]).contains("mírné konflikty"),
		"offline: sám + můj strop pro hostování", str(off["lines"]))
	check(Rules.panel_lines({}, null)["lines"].size() == 1, "prázdný pohled = offline, bez pádu bez nastavení")
	var wait := Rules.panel_lines({"mode": "client", "players": 2, "rules": {}, "pvp": {}}, gs)
	check(" ".join(wait["lines"]).contains("ještě nedorazila"), "klient před pravidly: čeká")
	var rules := Rules.snapshot(null, "open")
	rules["adult_intimacy"] = true
	rules["addiction"] = false
	var cl := Rules.panel_lines({"mode": "client", "players": 3, "rules": rules, "pvp": Rules.pvp_state("open", "off", 42)}, gs)
	var txt := "\n".join(cl["lines"])
	check(txt.contains("3 hráči") and txt.contains("Intimita dospělých: ano"), "klient: počet hráčů a pravidla", txt)
	check(txt.contains("Server má zapnuto, co ty ne: dobrovolná intimita") and txt.contains("Server má vypnuto: závislosti"),
		"klient: rozdíly oběma směry vůči mému nastavení", txt)
	check(txt.contains("Tvoje ochrana na serveru: plné konflikty") and txt.contains("Čeká: bez konfliktů za 42 s"),
		"klient: moje ochrana a odpočet odkladu", txt)
	var pv := "\n".join(Rules.panel_lines({"mode": "client", "players": 2, "rules": rules, "pvp": Rules.pvp_state("open", "off", 42), "pref": "off"}, gs)["lines"])
	check(not pv.contains("neplatí"), "volba čekající v odkladu není „neplatná“")
	var pw := "\n".join(Rules.panel_lines({"mode": "client", "players": 2, "rules": rules, "pvp": Rules.pvp_state("off"), "pref": "open", "pref_age": 10.0}, gs)["lines"])
	check(pw.contains("(plné konflikty) na serveru neplatí"), "nepřijatá volba (po okně potvrzení) = upozornění", pw)
	var pa := "\n".join(Rules.panel_lines({"mode": "client", "players": 2, "rules": rules, "pvp": Rules.pvp_state("off"), "pref": "open", "pref_age": 0.5}, gs)["lines"])
	check(pa.contains("čekám na potvrzení") and not pa.contains("neplatí"), "čerstvě odeslaná volba = čekám na potvrzení (vyšší ping)", pa)
	var p1 := "\n".join(Rules.panel_lines({"mode": "client", "players": 2, "rules": rules, "pvp": Rules.pvp_state("open", "off", 1)}, gs)["lines"])
	check(p1.contains("každým okamžikem"), "poslední sekunda odpočtu: „každým okamžikem“")
	check(Rules.pvp_state("off", "open", 50)["pending"] == "", "pvp_state nikdy nepostaví čekání na MENŠÍ ochranu (pojistka)")
	var capped := Rules.snapshot(null, "soft")
	var cc := "\n".join(Rules.panel_lines({"mode": "client", "players": 1, "rules": capped, "pvp": Rules.pvp_state("open")}, gs)["lines"])
	check(cc.contains("→ platí mírné konflikty (strop serveru)") and not cc.contains("Čeká"), "strop serveru omezí platnou úroveň", cc)
	var ho := "\n".join(Rules.panel_lines({"mode": "host", "players": 5, "rules": capped, "pvp": Rules.pvp_state("soft")}, gs)["lines"])
	check(ho.contains("Hostuješ") and ho.contains("5 hráčů") and not ho.contains("Server má vypnuto"), "hostitel: bez rozdílů (pravidla = moje nastavení)", ho)
	check(Rules._players_word(1) == "hráč" and Rules._players_word(2) == "hráči" and Rules._players_word(4) == "hráči"
		and Rules._players_word(0) == "hráčů" and Rules._players_word(5) == "hráčů", "čeština: hráč / hráči / hráčů")
	# Neplatné typy ve view nespadnou.
	var junk := Rules.panel_lines({"mode": "client", "players": 1, "rules": "x", "pvp": 5}, gs)
	check(junk["lines"].size() >= 1, "poškozený pohled nespadne")
	var half := Rules.panel_lines({"mode": "client", "players": 1, "rules": {"v": 1, "pvp_max": "open"}, "pvp": {"mode": "open"}}, gs)
	check(" ".join(half["lines"]).contains("ještě nedorazila"), "neúplná pravidla = jako by nedorazila (žádný pád na chybějícím klíči)")
	var badst := "\n".join(Rules.panel_lines({"mode": "client", "players": 1, "rules": rules, "pvp": {"mode": "open", "pending": "x"}}, gs)["lines"])
	check(not badst.contains("Tvoje ochrana"), "neplatný stav ochrany se nezobrazí")


# ------------------------------------------------------------------ panel offline
func _new_menu(holder: Node) -> CanvasLayer:
	var m := CanvasLayer.new()
	m.set_script(SettingsMenu)
	holder.add_child(m)
	return m


func _menu_offline() -> void:
	section("Panel Nastavení offline")
	var holder := Node.new()
	add_child(holder)
	var m := _new_menu(holder)
	m.toggle()
	check(m.server_section_text().contains("Hraješ sám"), "offline: sekce Server a hráči", m.server_section_text())
	check(not m._server_pvp.disabled, "offline: strop pro budoucí hostování jde nastavit")
	var vis := 0
	for k in m._scope_notes:
		if m._scope_notes[k].visible:
			vis += 1
	check(vis == 0, "offline: žádné poznámky o rozsahu (vše platí pro mou hru)")
	var t0 := Time.get_ticks_usec()
	for i in 200:
		m.refresh_server_section()
	var per_ms := float(Time.get_ticks_usec() - t0) / 200000.0
	check(per_ms < 2.0, "obnovení sekce %.3f ms (< 2 ms)" % per_ms)
	m.toggle()
	holder.queue_free()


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
	return w


func _enet() -> void:
	section("ENet: hostitel + klient – panel podle skutečného serveru")
	Main.household_override = []
	var host := _branch("RulesHost", {"mode": "host", "port": port, "clock": clock, "name": "Hostitel", "audio": false,
		"hud": false, "camera": false, "visuals": false, "autosave": false, "autoload": false})
	var hm := _new_menu(host)
	hm.toggle()
	check(hm._find_net() == host.net, "panel si najde NetSession hry u rodiče (main.net)")
	var bm := CanvasLayer.new()
	bm.set_script(SettingsMenu)
	add_child(bm)
	bm.bind_net(host.net)
	check(bm._find_net() == host.net and bm.server_view()["mode"] == "host", "explicitní bind_net funguje i mimo rodiče")
	bm.queue_free()
	check(hm.server_section_text().contains("Hostuješ") and hm.server_section_text().contains("1 hráč."), "hostitel sám: Hostuješ, 1 hráč", hm.server_section_text())
	check(host.net.my_pvp_state == Rules.pvp_state("soft"), "hostitel má svůj potvrzený stav lokálně", str(host.net.my_pvp_state))
	check(hm._scope_notes["addiction"].visible and hm._scope_notes["addiction"].text.contains("celý server"), "hostitel: poznámka „platí pro celý server“")

	var cl := _branch("RulesClient", {"mode": "client", "address": "127.0.0.1", "port": port, "name": "Klientka",
		"audio": false, "hud": false, "camera": false, "visuals": false})
	var cm := _new_menu(cl)
	cm.toggle()
	check(await wait_until(func(): return cl.net.my_sim != "" and not cl.net.server_rules.is_empty() and not cl.net.my_pvp_state.is_empty(), 6.0),
		"klient přivítán, má pravidla i potvrzený stav ochrany")
	check(cl.net.my_pvp_state.size() == 4 and cl.net.my_pvp_state.keys() == Rules.PVP_STATE_KEYS, "stav nese jen 4 klíče (nic o jiných hráčích)")
	check(await wait_until(func(): return cm.server_section_text().contains("Jsi připojen(a)") and cm.server_section_text().contains("2 hráči"), 3.0),
		"klient: panel se obnovil sám (signály) – připojen, 2 hráči", cm.server_section_text())
	check(await wait_until(func(): return hm.server_section_text().contains("2 hráči"), 3.0), "hostitel: panel vidí 2 hráče", hm.server_section_text())
	check(cm._server_pvp.disabled and cm._scope_notes["server_pvp_max"].visible, "klient: strop serveru zamčený s vysvětlením")
	check(cm._scope_notes["mental_health"].text.contains("jen to, co uvidíš"), "klient: duševní zdraví = jen moje obrazovka")
	check(cm._intro.text.contains("cizím serveru"), "klient: úvodní věta vysvětluje, kdo rozhoduje")
	var cap0: Variant = settings.get_value("server_pvp_max")
	cm._apply("server_pvp_max", "off")
	check(settings.get_value("server_pvp_max") == cap0, "klient: pokus změnit strop přes panel se ignoruje")

	section("Živá změna pravidel hostitelem")
	settings.set_value("adult_intimacy", true, false)
	check(await wait_until(func(): return cm.server_section_text().contains("Intimita dospělých: ano"), 3.0),
		"klient: změna na hostiteli se v otevřeném panelu ukáže hned", cm.server_section_text())
	settings.set_value("adult_intimacy", false, false)
	check(await wait_until(func(): return cm.server_section_text().contains("Intimita dospělých: ne"), 3.0), "a zpět")

	section("Potvrzený stav ochrany: změna, odklad po útoku, prodloužení, uplynutí")
	var net = host.net
	var pid := int(net.owner_peer_of(cl.net.my_sim))
	check(pid > 1, "server zná peer klienta")
	cl.net.request_pvp_pref("open")
	check(await wait_until(func(): return String(cl.net.my_pvp_state.get("mode", "")) == "open", 3.0), "snížení ochrany: klient dostal potvrzení (open)")
	check(await wait_until(func(): return cm.server_section_text().contains("Tvoje ochrana na serveru: plné konflikty"), 3.0), "panel ukazuje potvrzenou volbu", cm.server_section_text())
	net.note_pvp_hostile(pid)
	cl.net.request_pvp_pref("off")
	check(await wait_until(func(): return String(cl.net.my_pvp_state.get("pending", "")) == "off", 3.0), "po útoku: zvýšení ochrany čeká (pending off)", str(cl.net.my_pvp_state))
	var s1 := int(cl.net.my_pvp_state.get("secs", 0))
	check(s1 >= 85 and s1 <= 90 and String(cl.net.my_pvp_state["mode"]) == "open", "odpočet ~90 s, mezitím platí původní", str(cl.net.my_pvp_state))
	check(await wait_until(func(): return cm.server_section_text().contains("Čeká: bez konfliktů za"), 3.0), "panel ukazuje odklad s odpočtem", cm.server_section_text())
	var pr0 := int(net.stats.get("pvp_state_rejected", 0))
	# Prodloužení: útok o „40 s později“ (posunem času útoku) → server pošle nový, delší odpočet.
	net.players[pid]["pvp_hostile_at"] = NetSession._now() - 50.0
	net.note_pvp_hostile(pid)
	await wait_seconds(0.4)
	var s2 := int(cl.net.my_pvp_state.get("secs", 0))
	check(s2 >= 85, "další útok během odkladu: nový odpočet od posledního útoku", str(cl.net.my_pvp_state))
	var shown: int = int(cl.net.my_pvp_state_now()["secs"])
	check(shown <= s2 and shown >= s2 - 2, "lokální odpočet běží od přijetí", "%d vs %d" % [shown, s2])
	# Uplynutí: posun času útoku do minulosti → server sám aplikuje a pošle stav.
	net.players[pid]["pvp_hostile_at"] = NetSession._now() - 200.0
	check(await wait_until(func(): return String(cl.net.my_pvp_state.get("mode", "")) == "off" and String(cl.net.my_pvp_state.get("pending", "x")) == "", 4.0),
		"po uplynutí server ochranu zapnul a poslal nový stav", str(cl.net.my_pvp_state))
	check(await wait_until(func(): return not cm.server_section_text().contains("Čeká") and cm.server_section_text().contains("bez konfliktů"), 3.0),
		"panel: odklad zmizel, platí bez konfliktů", cm.server_section_text())
	check(String(net.players[pid]["pvp"]) == "off", "server: platí off")

	section("Limiter změn volby na serveru (3 změny, pak 0,2/s)")
	var rj0 := int(net.stats.get("rejected", 0))
	cl.net.request_pvp_pref("open")
	check(await wait_until(func(): return int(net.stats.get("rejected", 0)) > rj0, 3.0), "další rychlá změna odmítnuta limiterem")
	await wait_seconds(0.3)
	check(String(cl.net.my_pvp_state.get("mode", "")) == "off", "klient dál ukazuje skutečný stav serveru (off), ne svou nepotvrzenou volbu")
	cm.refresh_server_section()
	check(cm.server_section_text().contains("čekám na potvrzení"), "hned po odeslání: čekám na potvrzení (ne lživé „nepřijato“)", cm.server_section_text())
	cl.net._pvp_pref_sent_usec -= int((Rules.PREF_CONFIRM_SECONDS + 1.0) * 1000000.0)
	cm.refresh_server_section()
	check(cm.server_section_text().contains("na serveru neplatí"), "po okně potvrzení panel poctivě řekne, že volba neprošla", cm.server_section_text())

	section("Zrušení odkladu návratem k původní volbě")
	net._pvp_rl.erase(pid)
	cl.net.request_pvp_pref("open")
	check(await wait_until(func(): return String(cl.net.my_pvp_state.get("mode", "")) == "open", 3.0), "zpět na plné")
	net.note_pvp_hostile(pid)
	cl.net.request_pvp_pref("soft")
	check(await wait_until(func(): return String(cl.net.my_pvp_state.get("pending", "")) == "soft", 3.0), "odklad na soft")
	cl.net.request_pvp_pref("open")
	check(await wait_until(func(): return String(cl.net.my_pvp_state.get("pending", "x")) == "", 3.0), "návrat k aktuální volbě odklad zruší a klient to ví", str(cl.net.my_pvp_state))
	cm.refresh_server_section()
	check(not cm.server_section_text().contains("neplatí"), "volba = stav serveru → žádné varování", cm.server_section_text())

	section("Podvržené pakety stavu ochrany")
	var before: Dictionary = cl.net.my_pvp_state.duplicate()
	var r0 := int(cl.net.stats.get("pvp_state_rejected", 0))
	for x in [{"v": 1, "mode": "open", "pending": "open", "secs": 5}, {"v": 1, "mode": "off", "pending": "open", "secs": 5}, "open", null,
			{"v": 1, "mode": "open", "pending": "", "secs": 0, "peer": 3}]:
		cl.net._s2c_pvp_state(x)
	check(int(cl.net.stats.get("pvp_state_rejected", 0)) == r0 + 5 and cl.net.my_pvp_state == before, "5 podvržených paketů odmítnuto, stav beze změny")
	check(int(net.stats.get("pvp_state_rejected", 0)) == pr0, "server nic neodmítal (posílá jen platné stavy)")

	section("Odpojení")
	cl.net.shutdown()
	check(cl.net.my_pvp_state.is_empty(), "po odpojení klient zapomene stav ochrany")
	host.net.shutdown()
	await wait_seconds(0.3)
	cl.get_parent().queue_free()
	host.get_parent().queue_free()
	await wait_seconds(0.2)
