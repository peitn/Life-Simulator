extends "res://tests/test_base.gd"
## Hospoda U Viaduktu – determinismus seedu (review Grok #720/5, 16. 12. 2026).
## Dva samostatně postavené světy se stejným seedem odehrají 14 večerů rozhodování AI (PubHooks.ai_choice → begin →
## finished, bez chůze, stejně jako test_pub): stejné rozhodnutí, stejný počet piv, stejné hádky/setkání, stejný snímek
## hospody, vztahy, rozpočet i stav závislostí. Jiný seed dá jiný průběh. Snímek hospody je v obou světech platný.
## Spuštění: godot_run scene=res://tests/test_pub_determinism.tscn
const Pub := preload("res://scripts/sim/pub.gd")
const PubHooks := preload("res://scripts/sim/pub_hooks.gd")
const Main := preload("res://main.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")

const DAYS := 14
var clock: Node
var settings: Node


func _ready() -> void:
	watchdog_seconds = 110.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	var a: Dictionary = await _play(41)
	var b: Dictionary = await _play(41)
	var c: Dictionary = await _play(977)
	section("Stejný seed → stejný průběh")
	check(int(a["visits"]) > 0 and int(a["beers"]) > 0, "něco se v hospodě dělo (návštěv %d, piv %d)" % [a["visits"], a["beers"]])
	check(a["log"] == b["log"], "stejná rozhodnutí a počty piv večer po večeru (%d záznamů)" % (a["log"] as Array).size())
	check(String(a["pub"]) == String(b["pub"]), "stejný snímek hospody")
	check(String(a["rels"]) == String(b["rels"]), "stejné vztahy")
	check(String(a["subs"]) == String(b["subs"]), "stejný stav návyků (tolerance, chuť)")
	check(int(a["funds"]) == int(b["funds"]), "stejný rozpočet (%d Kč)" % int(a["funds"]))
	check(bool(a["valid"]) and bool(b["valid"]) and bool(c["valid"]), "snímek hospody platný ve všech světech")
	section("Jiný seed → jiný průběh")
	check(a["log"] != c["log"] or String(a["pub"]) != String(c["pub"]), "seed 977 se liší od 41")
	settings.reset()
	clock.running = false
	finish("test_pub_determinism")


static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


func _world(seed: int) -> Node:
	clock.total_minutes = T(2, 17)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "PubDet%d" % seed
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": true, "bills": true,
		"save_directory": "user://test-pubdet-%d" % OS.get_process_id()}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = 1.0e9
		n += 1
	return w


## Odehraje DAYS večerů a vrátí podpis světa.
func _play(seed: int) -> Dictionary:
	var w := _world(seed)
	var p = w.dynamics.pub
	w.lot.adjust_funds(20000, clock.total_minutes, "test", "")
	var log: Array = []
	var visits := 0
	var beers := 0
	for d in DAYS:
		clock.total_minutes = T(3 + d, 19)
		var begun: Array = []
		for s in w.sims:
			if s.away:
				s._come_back()
			s.player_queue.clear()
			s.state = 0
			s.current_action = {}
			s.social_partner = null
			for k in s.needs.values:
				s.needs.values[k] = 80.0
			# Večer po těžkém dni: osamělost a stres, ať se AI vůbec rozhoduje (deterministicky, bez hodu).
			s.needs.values["social"] = 25.0
			s.mental.stress = 55.0
		for s in w.sims:
			var id: String = PubHooks.ai_choice(w, s)
			if id == "":
				log.append([d, String(s.sim_name), "-"])
				continue
			var r: Dictionary = PubHooks.begin(w, s, id)
			var ok := bool(r.get("ok", false))
			log.append([d, String(s.sim_name), id, ok, int(p.planned_of(String(s.sim_name))) if ok else -1])
			if ok:
				begun.append([s, id])
				visits += 1
		for e in begun:
			var s = e[0]
			var drinks0: int = int(p.stats["drinks"])
			PubHooks.finished(w, s, ActionLibrary.get_action(String(e[1])), 1.0, false)
			log.append([d, String(s.sim_name), "done", int(p.stats["drinks"]) - drinks0, int(p.tab_of(String(s.sim_name))),
				p.banned(String(s.sim_name), clock.total_minutes), snappedf(float(s.mental.stress), 0.0001),
				snappedf(float(s.mood.value), 0.0001)])
		clock.total_minutes = T(3 + d, 23, 30)
		PubHooks.tick(w)
	var pd: Dictionary = p.to_dict()
	beers = int(p.stats["drinks"])
	var rels := {}
	var subs := {}
	for s in w.sims:
		var rk: Array = s.relationships.keys()
		rk.sort()
		var rr := []
		for k in rk:
			rr.append([k, snappedf(float(s.relationships[k]), 0.0001)])
		rels[String(s.sim_name)] = rr
		var sb = s.psy.get("substances") if s.get("psy") != null else null
		subs[String(s.sim_name)] = JSON.stringify(sb.to_dict()) if sb != null and sb.has_method("to_dict") else ""
	var out := {"log": log, "pub": JSON.stringify(pd), "rels": JSON.stringify(rels), "subs": JSON.stringify(subs),
		"funds": int(w.lot.funds), "visits": visits, "beers": beers, "valid": Pub.validate_snapshot(pd) == ""}
	w.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	return out
