extends CanvasLayer
## PsycheFX – jak se úzkost „cítí“: zúžené vidění (vinětace), vyprané barvy, jemné pulzování
## v rytmu srdce a rozmazané okraje; ve zvuku tlumená hudba a tlukot srdce (AudioManager).
## Deprese: svět bez barev a o něco tmavší (`grey`), bez pulzu a bez vinětace – „šedý den“.
## (e) PsycheCinema: filmový průchod POD HUD (jen 3D obraz: zrno, aberace, kontrast, teplota, záře, dvojité
## vidění) a „těžší“ kamera (setrvačnost, sklon, FOV, chvění, houpání) – viz scripts/world/psyche_cinema.gd.
## Jen pro postavu, jejíž soukromý stav hráč vidí (offline vybraná, v MP vlastní).
## Síla podle GameSettings.distortion_strength() – lze ztlumit nebo vypnout; filmový obraz a omezení pohybu
## kamery mají vlastní volby (film_look, reduce_motion).
## (f) PsycheSound: stejný soukromý mind detail jde každý snímek do AudioManager.step_psyche_sound (zvuk světa
## zevnitř hlavy; volba psyche_sound).

const PsycheCinema := preload("res://scripts/world/psyche_cinema.gd")

const SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float grey : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.18, 0.16, 0.28, 1.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - vec2(0.5);
	float d = length(c * vec2(1.25, 1.0));
	// Mírné „dýchání“ obrazu – zoom v rytmu srdce.
	uv = vec2(0.5) + c * (1.0 - 0.006 * pulse * intensity);
	float edge = smoothstep(0.25, 0.75, d) * intensity;
	vec3 col = textureLod(screen_tex, uv, edge * 2.5).rgb;
	float g = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(g), clamp(intensity * 0.55 + grey * 0.5, 0.0, 0.85));
	col *= 1.0 - grey * 0.12;
	float vig = smoothstep(0.85 - 0.45 * intensity - 0.06 * pulse * intensity, 0.15, d);
	col = mix(tint.rgb * g, col, mix(1.0, vig, intensity));
	COLOR = vec4(col, 1.0);
}
"""

## Časová konstanta plynulého přechodu parametrů PsycheCinema (s) – stavy se mění pozvolna, jako nálada.
const CINEMA_TAU := 1.2
## Zrno se „přetáčí“ 24× za sekundu (filmová kadence), ne každý snímek.
const GRAIN_FPS := 24.0

var main: Node = null
## Aktuální úroveň 0..1 (vyhlazená) – čtou testy a AudioManager.
var level := 0.0
## Úroveň „šedi“ deprese 0..1 (vyhlazená).
var grey_level := 0.0
## (e) Aktuální (vyhlazené) parametry PsycheCinema – čtou testy.
var cinema := PsycheCinema.NEUTRAL.duplicate()
var _rect: ColorRect
var _mat: ShaderMaterial
var _film_layer: CanvasLayer
var _film_rect: ColorRect
var _film_mat: ShaderMaterial
var _beat_phase := 0.0
var _grain_t := 0.0
var _ghost_t := 0.0
var _audio: Node = null
var _settings: Node = null


func _ready() -> void:
	layer = 5
	_settings = get_node_or_null("/root/GameSettings")
	_audio = get_node_or_null("/root/AudioManager")
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	_rect.visible = false
	add_child(_rect)
	# Filmový průchod: vlastní vrstva POD HUD (vrstva −1 = nad 3D, pod veškerým 2D), ať zrno neruší čitelnost textu.
	_film_layer = CanvasLayer.new()
	_film_layer.name = "FilmLayer"
	_film_layer.layer = -1
	add_child(_film_layer)
	_film_rect = ColorRect.new()
	_film_rect.name = "FilmRect"
	_film_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_film_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fsh := Shader.new()
	fsh.code = PsycheCinema.FILM_SHADER
	_film_mat = ShaderMaterial.new()
	_film_mat.shader = fsh
	_film_rect.material = _film_mat
	_film_rect.visible = false
	_film_layer.add_child(_film_rect)


## Cílová úroveň z duševního stavu (0..1) – čistá funkce kvůli testům.
static func target_level(mind: Dictionary, strength: float) -> float:
	if mind.is_empty() or strength <= 0.0:
		return 0.0
	return PsycheCinema.anxiety(mind) * strength


## Cílová šeď deprese (0..1) – čistá funkce kvůli testům.
static func target_grey(mind: Dictionary, strength: float) -> float:
	if mind.is_empty() or strength <= 0.0:
		return 0.0
	return PsycheCinema.depression(mind) * strength


func _visible_mind() -> Dictionary:
	if main == null:
		return {}
	var sim = main.get_selected_sim()
	if sim == null:
		return {}
	if main.net.is_networked() and String(sim.name) != main.net.my_sim:
		return {}
	var info: Dictionary = sim.hud_info()
	if not bool(info.get("private", false)):
		return {}
	return info.get("mind", {})


func _cinema_opts() -> Dictionary:
	if _settings != null and _settings.has_method("cinema_opts"):
		return _settings.cinema_opts()
	return {"mh": 1.0, "body": 1.0, "film": true, "reduce_motion": false}


func _process(delta: float) -> void:
	var strength: float = _settings.distortion_strength() if _settings != null else 1.0
	var mind := _visible_mind()
	var tgt := target_level(mind, strength)
	level = move_toward(level, tgt, delta * (0.6 if tgt > level else 0.25))
	grey_level = move_toward(grey_level, target_grey(mind, strength), delta * 0.1)  # pomalu, jako nálada
	# Tep: 70 → 140 úderů/min podle úrovně.
	var bpm := lerpf(70.0, 140.0, level)
	_beat_phase = fmod(_beat_phase + delta * bpm / 60.0, 1.0)
	var pulse := exp(-_beat_phase * 9.0) + 0.6 * exp(-absf(_beat_phase - 0.28) * 14.0)
	_rect.visible = level > 0.01 or grey_level > 0.01
	_mat.set_shader_parameter("grey", grey_level)
	_mat.set_shader_parameter("intensity", level)
	_mat.set_shader_parameter("pulse", clampf(pulse, 0.0, 1.0))
	if _audio != null and _audio.has_method("set_psyche_level"):
		_audio.set_psyche_level(level, bpm)
	if _audio != null and _audio.has_method("step_psyche_sound"):
		_audio.step_psyche_sound(mind, _sound_opts(), delta)
	step_cinema(mind, _cinema_opts(), delta)


func _sound_opts() -> Dictionary:
	if _settings != null and _settings.has_method("psyche_sound_opts"):
		return _settings.psyche_sound_opts()
	return {"mh": 1.0, "body": 1.0, "mode": "full"}


## (e) Posune parametry PsycheCinema k cíli a předá je shaderu i kameře. Veřejné kvůli testům.
func step_cinema(mind: Dictionary, opts: Dictionary, delta: float) -> void:
	var tgt := PsycheCinema.compute(mind, opts)
	var rate := 1.0 - exp(-maxf(delta, 0.0) / CINEMA_TAU)
	cinema = PsycheCinema.blend(cinema, tgt, rate)
	# Omezení pohybu platí hned (přístupnost nečeká na přechod).
	if bool(opts.get("reduce_motion", false)):
		cinema["shake_deg"] = 0.0
		cinema["sway_deg"] = 0.0
		cinema["lag"] = minf(float(cinema["lag"]), PsycheCinema.LAG_REDUCED_MAX)
		cinema["fov_off"] = 0.0
		cinema["ghost"] = 0.0
	_grain_t += delta
	_ghost_t += delta
	if _film_mat != null:
		var show := not PsycheCinema.image_neutral(cinema)
		_film_rect.visible = show
		if show:
			for k in ["grain", "aberration", "contrast", "lift", "saturation", "warmth", "glow", "ghost", "vignette"]:
				_film_mat.set_shader_parameter(k, float(cinema[k]))
			_film_mat.set_shader_parameter("seed", fposmod(floorf(_grain_t * GRAIN_FPS) * 17.13, 100.0))
			_film_mat.set_shader_parameter("ghost_dir", Vector2(cos(_ghost_t * 0.4), 0.35 * sin(_ghost_t * 0.27)).normalized())
	var rig: Variant = main.get("camera_rig") if main != null else null
	if rig is Node and is_instance_valid(rig) and rig.has_method("set_psyche_motion"):
		rig.set_psyche_motion(cinema)
