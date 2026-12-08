extends Node
## Diagnostika C6b: kolik stojí změna vlasů v náhledu (styl vs. barva) a co mění makeup.
const Preview := preload("res://scripts/ui/character_preview.gd")
const Randomizer := preload("res://scripts/character/character_randomizer.gd")

func _char(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return Randomizer.generate(rng)

func _ready() -> void:
	get_node("/root/GameClock").running = false
	var p = Preview.new()
	add_child(p)
	for i in 3:
		await get_tree().process_frame
	var base := _char(11)
	p.show_draft(base)
	print("base hair ", base["hair"])
	for s in [21, 22, 23, 24]:
		var o := _char(s)
		var d := base.duplicate(true)
		d["makeup"] = o["makeup"].duplicate(true)
		p.show_draft(d)
		print("makeup seed ", s, " groups ", p.last_apply_groups)
		p.show_draft(base)
		print("  makeup diff ", base["makeup"], " -> ", o["makeup"])
	var styles := []
	for s in range(21, 27):
		styles.append(String(_char(s)["hair"]["style"]))
	print("styles ", styles)
	for st in styles + styles:
		var d := base.duplicate(true)
		d["hair"]["style"] = st
		p.show_draft(d)
		print("style ", st, " ", p.last_apply_usec / 1000.0, " ms groups ", p.last_apply_groups)
	for k in ["melanin", "grey", "red"]:
		if base["hair"].has(k):
			var d := base.duplicate(true)
			d["hair"][k] = clampf(float(d["hair"][k]) + 0.1, 0.0, 1.0)
			p.show_draft(d)
			print("color ", k, " ", p.last_apply_usec / 1000.0, " ms")
	get_tree().quit()
