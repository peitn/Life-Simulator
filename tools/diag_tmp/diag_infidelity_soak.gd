extends Node
## Diagnostika (ne test): jak často se v běžné domácnosti s párem objeví flirt, nevěra a konfrontace.
const Main := preload("res://main.gd")


func _ready() -> void:
	var clock = get_node("/root/GameClock")
	clock.running = false
	get_node("/root/GameSettings").persist = false
	var args := OS.get_cmdline_user_args()
	var seed := int(args[0]) if args.size() > 0 else 1
	var days := int(args[1]) if args.size() > 1 else 7
	clock.total_minutes = 600.0
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock}
	add_child(w)
	var n := 0
	for s in w.sims:
		s.rng.seed = seed * 7919 + n * 104729 + 13
		n += 1
	var ro = w.dynamics.romance
	var j = w.sims[0]
	var pe = w.sims[1]
	ro.resolve_ask(pe.sim_name, j.sim_name, pe.romance_profile(), j.romance_profile(), 1.0, 0.0, clock.total_minutes)
	var t0 := Time.get_ticks_msec()
	for m in days * 720:
		clock.advance(2.0)
	print("SOAK seed=", seed, " days=", days, " ms=", Time.get_ticks_msec() - t0, " inf=", JSON.stringify(w.dynamics.infidelity.stats),
		" rom=", JSON.stringify(ro.stats), " status=", ro.status(pe.sim_name, j.sim_name),
		" talks=", w.dynamics.stats["talks"], " argues=", w.dynamics.stats["argues"])
	get_tree().quit()
