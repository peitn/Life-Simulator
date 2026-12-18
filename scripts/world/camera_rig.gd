extends Node3D
## Life-sim kamera: orbit kolem bodu, zoom kolečkem, posun WASD / šipkami.
## Pravé tlačítko myši = otáčení, prostřední = posun.
## (e) PsycheCinema: `set_psyche_motion(p)` – setrvačnost (lag), rychlost posunu/zoomu, sklon pohledu, FOV,
## chvění z ruky (úzkost) a houpání horizontu (opilost). Bez volání (nebo s neutrálními hodnotami) se kamera
## chová přesně jako dřív: pozice/otočení okamžitě, zoom s vyhlazením 8/s.

const BASE_FOV := 50.0

var yaw := deg_to_rad(35.0)
var pitch := deg_to_rad(-38.0)
var distance := 18.0
var min_distance := 4.0
var max_distance := 45.0
var pan_speed := 12.0
var camera: Camera3D

var _target_distance := 18.0
var _rotating := false
var _panning := false
var _left_world_drag := false
var _left_initial := Vector2.ZERO
var _left_threshold_passed := false

## (e) Parametry pohybu z PsycheCinema (jen prezentace tohoto hráče).
var motion := {"lag": 0.0, "zoom_rate": 8.0, "pan_mult": 1.0, "pitch_off_deg": 0.0, "fov_off": 0.0,
	"shake_deg": 0.0, "sway_deg": 0.0, "sway_hz": 0.17}
## Zobrazený (vyhlazený) stav kamery – při lag = 0 se rovná cíli.
var view_pos := Vector3.ZERO
var view_yaw := 0.0
var view_pitch := 0.0
var _view_init := false
var _t := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = BASE_FOV
	camera.near = 0.1
	camera.far = 400.0
	add_child(camera)
	camera.make_current()
	_apply()


## (e) Nastaví parametry pohybu (chybějící klíče = beze změny, nekonečna/NaN se ignorují).
func set_psyche_motion(p: Dictionary) -> void:
	for k in motion:
		if p.has(k):
			var v: Variant = p[k]
			if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)):
				motion[k] = float(v)
	motion["lag"] = clampf(float(motion["lag"]), 0.0, 2.0)
	motion["zoom_rate"] = clampf(float(motion["zoom_rate"]), 0.5, 30.0)
	motion["pan_mult"] = clampf(float(motion["pan_mult"]), 0.2, 3.0)
	motion["pitch_off_deg"] = clampf(float(motion["pitch_off_deg"]), -20.0, 20.0)
	motion["fov_off"] = clampf(float(motion["fov_off"]), -15.0, 15.0)
	motion["shake_deg"] = clampf(float(motion["shake_deg"]), 0.0, 3.0)
	motion["sway_deg"] = clampf(float(motion["sway_deg"]), 0.0, 6.0)
	motion["sway_hz"] = clampf(float(motion["sway_hz"]), 0.01, 2.0)


func _input(event: InputEvent) -> void:
	# Reset even if the pointer ends over a HUD element after a world drag.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_stop_left_world_drag.call_deferred()


func _stop_left_world_drag() -> void:
	_left_world_drag = false
	_left_threshold_passed = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_left_world_drag = mb.pressed
			if mb.pressed:
				_left_initial = mb.position
				_left_threshold_passed = false
			else:
				_left_threshold_passed = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_rotating = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_distance = maxf(min_distance, _target_distance * 0.88)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_distance = minf(max_distance, _target_distance * 1.12)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _left_world_drag and not _left_threshold_passed:
			_left_threshold_passed = mm.position.distance_to(_left_initial) > 10.0
		if _left_world_drag and _left_threshold_passed:
			_pan(Vector2(-mm.relative.x, -mm.relative.y) * 0.002 * distance * float(motion["pan_mult"]))
		elif _rotating:
			yaw -= mm.relative.x * 0.005
			pitch = clampf(pitch - mm.relative.y * 0.004, deg_to_rad(-85.0), deg_to_rad(-8.0))
		elif _panning:
			_pan(Vector2(-mm.relative.x, -mm.relative.y) * 0.002 * distance * float(motion["pan_mult"]))


func _pan(v: Vector2) -> void:
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	position += right * v.x - fwd * v.y
	position.x = clampf(position.x, -40.0, 40.0)
	position.z = clampf(position.z, -40.0, 40.0)


func _process(delta: float) -> void:
	var v := Vector2.ZERO
	var zr: float = float(motion["zoom_rate"])
	# Když hráč píše do chatu, klávesy kamerou nehýbou.
	if get_viewport().gui_get_focus_owner() is LineEdit:
		distance = lerpf(distance, _target_distance, clampf(delta * zr, 0.0, 1.0))
		step_view(delta)
		return
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_key_pressed(KEY_Q):
		yaw += delta * 1.5
	if Input.is_key_pressed(KEY_E):
		yaw -= delta * 1.5
	if v != Vector2.ZERO:
		_pan(Vector2(v.x, -v.y) * pan_speed * float(motion["pan_mult"]) * delta * (distance / 18.0))
	distance = lerpf(distance, _target_distance, clampf(delta * zr, 0.0, 1.0))
	step_view(delta)


## Posune zobrazený stav k cíli (setrvačnost) a přepočítá kameru. Veřejné kvůli testům.
func step_view(delta: float) -> void:
	_t += maxf(delta, 0.0)
	var lag: float = float(motion["lag"])
	if not _view_init or lag <= 0.0005 or delta <= 0.0:
		if not _view_init or lag <= 0.0005:
			view_pos = position
			view_yaw = yaw
			view_pitch = pitch
			_view_init = true
	else:
		var a := 1.0 - exp(-delta / lag)
		view_pos = view_pos.lerp(position, a)
		view_yaw = lerp_angle(view_yaw, yaw, a)
		view_pitch = lerpf(view_pitch, pitch, a)
	_apply()


func _apply() -> void:
	if camera == null:
		return
	if not _view_init:
		view_pos = position
		view_yaw = yaw
		view_pitch = pitch
		_view_init = true
	var p := clampf(view_pitch + deg_to_rad(float(motion["pitch_off_deg"])), deg_to_rad(-88.0), deg_to_rad(-5.0))
	var y := view_yaw
	var roll := 0.0
	var sh: float = float(motion["shake_deg"])
	if sh > 0.0:
		# Chvění „z ruky“: součet nesoudělných sinusovek (deterministické, bez šumu RNG).
		p += deg_to_rad(sh) * (0.6 * sin(_t * 7.3) + 0.4 * sin(_t * 12.9 + 1.3))
		y += deg_to_rad(sh) * (0.6 * sin(_t * 6.1 + 0.7) + 0.4 * sin(_t * 11.7 + 2.1))
	var sw: float = float(motion["sway_deg"])
	if sw > 0.0:
		var w := TAU * float(motion["sway_hz"]) * _t
		roll = deg_to_rad(sw) * sin(w)
		y += deg_to_rad(sw) * 0.25 * sin(w * 0.61 + 0.9)
	var b := Basis.from_euler(Vector3(p, y, roll))
	camera.transform = Transform3D(b, (view_pos - position) + b * Vector3(0, 0, distance))
	camera.fov = clampf(BASE_FOV + float(motion["fov_off"]), 30.0, 75.0)


func focus_on(p: Vector3) -> void:
	position = Vector3(p.x, 0.0, p.z)
