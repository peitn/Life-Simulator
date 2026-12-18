extends RefCounted
## PsycheCinema – (e) filmový obraz a „těžší“ kamera podle psychického stavu VLASTNÍ postavy.
##
## Čistá, deterministická funkce `compute(mind, opts)`: ze soukromého mind detailu (jen vlastník postavy, viz
## SimAgent._mind_detail) a z nastavení hráče vrátí parametry filmového průchodu (FILM_SHADER) a pohybu kamery
## (CameraRig.set_psyche_motion). Nic nesimuluje a nic neukládá – jde jen o vnímání:
##   • deprese (mind.low)        – plochý, studený obraz se zvednutými černými, hrubší zrno; kamera s setrvačností,
##                                 pomalejší posun i zoom, pohled klesá k zemi a zužuje se („těžká hlava“);
##   • úzkost (aversive_arousal) – jemné chvění „z ruky“, aberace k okrajům (vinětaci a tep dál kreslí PsycheFX);
##   • zvýšená fáze (mind.elev)  – sytější, teplejší obraz s přepálenou září světel, širší pohled, neklidné těkání
##                                 kamery. Jen vnímání – žádná odměna ani výhoda (posun/zoom se nezrychlují);
##   • alkohol (mind.drunk)      – houpání horizontu, dvojité vidění, zpožděná kamera.
## Psychické stavy škáluje `mh` (GameSettings.distortion_strength: vypnuté zkreslení / MH vypnuto = 0,
## ztlumeno = 0,4×), opilost `body` (zkreslení zapnuté a povolené závislosti). „Omezit pohyb kamery“
## (reduce_motion) vypne chvění i houpání a omezí setrvačnost. `film` = základní jemné zrno, aberace a vinětace.

const NEUTRAL := {
	"grain": 0.0, "aberration": 0.0, "contrast": 1.0, "lift": 0.0, "saturation": 1.0, "warmth": 0.0,
	"glow": 0.0, "ghost": 0.0, "vignette": 0.0,
	"lag": 0.0, "zoom_rate": 8.0, "pan_mult": 1.0, "pitch_off_deg": 0.0, "fov_off": 0.0,
	"shake_deg": 0.0, "sway_deg": 0.0, "sway_hz": 0.17,
}
## Základní „filmový“ vzhled (nastavení film_look).
const FILM_GRAIN := 0.022
const FILM_ABERRATION := 0.0012
const FILM_VIGNETTE := 0.12
## Strop setrvačnosti kamery (s) a strop při omezeném pohybu.
const LAG_MAX := 0.9
const LAG_REDUCED_MAX := 0.2

const FILM_SHADER := """
shader_type canvas_item;
// (e) PsycheCinema – filmový průchod nad 3D obrazem (pod HUD). Bez mipmap: jen pár vzorků na pixel.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float grain = 0.0;
uniform float aberration = 0.0;
uniform float contrast = 1.0;
uniform float lift = 0.0;
uniform float saturation = 1.0;
uniform float warmth = 0.0;
uniform float glow = 0.0;
uniform float ghost = 0.0;
uniform vec2 ghost_dir = vec2(1.0, 0.0);
uniform float vignette = 0.0;
uniform float seed = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - vec2(0.5);
	float r2 = dot(c, c);
	vec2 off = c * aberration * (0.4 + 4.0 * r2);
	vec3 col = vec3(texture(screen_tex, uv + off).r, texture(screen_tex, uv).g, texture(screen_tex, uv - off).b);
	if (ghost > 0.0) {
		vec3 g2 = texture(screen_tex, uv + ghost_dir * ghost).rgb;
		col = mix(col, g2, 0.38 * clamp(ghost * 300.0, 0.0, 1.0));
	}
	if (glow > 0.0) {
		vec2 px = SCREEN_PIXEL_SIZE * 7.0;
		vec3 b = texture(screen_tex, uv + vec2(px.x, 0.0)).rgb + texture(screen_tex, uv - vec2(px.x, 0.0)).rgb
			+ texture(screen_tex, uv + vec2(0.0, px.y)).rgb + texture(screen_tex, uv - vec2(0.0, px.y)).rgb;
		col += max(b * 0.25 - vec3(0.62), vec3(0.0)) * glow;
	}
	float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(l), col, saturation);
	col = (col - vec3(0.5)) * contrast + vec3(0.5);
	col = col * (1.0 - lift) + vec3(lift);
	col += vec3(warmth, warmth * 0.25, -warmth);
	col *= 1.0 - vignette * smoothstep(0.08, 0.5, r2);
	float n = hash(floor(FRAGCOORD.xy)) - 0.5;
	col += n * grain * (1.15 - l);
	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
"""


## Bezpečný bool: jen skutečné true (nebo nenulové konečné číslo); pole, slovníky, text a null = false.
static func _b(v: Variant) -> bool:
	if typeof(v) == TYPE_BOOL:
		return v
	return _f(v) != 0.0


static func _f(v: Variant) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return 0.0
	var x := float(v)
	return x if is_finite(x) else 0.0


## Úzkost 0..1 z averzivního vzrušení (stejná křivka jako PsycheFX.target_level).
static func anxiety(mind: Dictionary) -> float:
	if mind.is_empty():
		return 0.0
	var ar := _f(mind.get("aversive_arousal", mind.get("arousal", 0)))
	var t := clampf((ar - 40.0) / 55.0, 0.0, 1.0)
	if _b(mind.get("panic", false)):
		t = maxf(t, 0.9)
	return t


## Depresivní tíha 0..1 (stejná křivka jako PsycheFX.target_grey).
static func depression(mind: Dictionary) -> float:
	if mind.is_empty():
		return 0.0
	return clampf((_f(mind.get("low", 0)) - 25.0) / 55.0, 0.0, 1.0)


static func elevation(mind: Dictionary) -> float:
	return clampf(_f(mind.get("elev", 0.0)), 0.0, 1.0)


static func intoxication(mind: Dictionary) -> float:
	return clampf(_f(mind.get("drunk", 0.0)), 0.0, 1.0)


## opts: mh (0..1), body (0..1), film (bool), reduce_motion (bool). Vrací kopii NEUTRAL s upravenými hodnotami.
static func compute(mind: Dictionary, opts: Dictionary) -> Dictionary:
	var out := NEUTRAL.duplicate()
	var mh := clampf(_f(opts.get("mh", 0.0)), 0.0, 1.0)
	var body := clampf(_f(opts.get("body", 0.0)), 0.0, 1.0)
	var film := _b(opts.get("film", false))
	var calm := _b(opts.get("reduce_motion", false))
	var a := anxiety(mind) * mh
	var d := depression(mind) * mh
	var e := elevation(mind) * mh
	var q := intoxication(mind) * body
	var panic := _b(mind.get("panic", false)) and mh > 0.0
	# --- obraz
	out["grain"] = (FILM_GRAIN if film else 0.0) + 0.02 * d + 0.012 * a
	out["aberration"] = (FILM_ABERRATION if film else 0.0) + 0.004 * a + 0.006 * q
	out["contrast"] = 1.0 - 0.16 * d + 0.08 * e
	out["lift"] = 0.035 * d
	out["saturation"] = 1.0 + 0.3 * e
	out["warmth"] = 0.045 * e - 0.03 * d
	out["glow"] = 0.5 * e + 0.15 * q
	# Dvojité vidění je pro citlivé hráče nepříjemné jako pohyb – s omezeným pohybem se nekreslí (Grok #690).
	out["ghost"] = 0.0 if calm else 0.004 * smoothstep(0.25, 0.8, q)
	out["vignette"] = (FILM_VIGNETTE if film else 0.0) + 0.15 * q
	# --- kamera
	var lag := 0.45 * d + 0.35 * q
	out["lag"] = clampf(lag, 0.0, LAG_REDUCED_MAX if calm else LAG_MAX)
	# Zvýšená fáze NENÍ výhoda (Gemini #3): posun ani zoom nezrychluje – přidává jen neklid (drobné těkání pohledu)
	# a přepálená světla. Ovládání je v mánii spíš horší, ne lepší.
	out["zoom_rate"] = 8.0 * maxf(0.25, 1.0 - 0.55 * d - 0.35 * q)
	out["pan_mult"] = maxf(0.4, 1.0 - 0.35 * d - 0.2 * q)
	out["pitch_off_deg"] = -6.0 * d
	# Změna zorného pole je častý spouštěč kinetózy – při omezeném pohybu se nemění (Gemini #4).
	out["fov_off"] = 0.0 if calm else -5.0 * d + 4.0 * e
	if not calm:
		out["shake_deg"] = 0.35 * a + 0.2 * e + (0.25 if panic else 0.0)
		out["sway_deg"] = 2.2 * q
	return out


## Je obraz neutrální (filmový průchod lze skrýt)?
static func image_neutral(p: Dictionary) -> bool:
	return _f(p.get("grain", 0.0)) < 0.0005 and _f(p.get("aberration", 0.0)) < 0.00005 \
		and absf(_f(p.get("contrast", 1.0)) - 1.0) < 0.002 and _f(p.get("lift", 0.0)) < 0.001 \
		and absf(_f(p.get("saturation", 1.0)) - 1.0) < 0.002 and absf(_f(p.get("warmth", 0.0))) < 0.001 \
		and _f(p.get("glow", 0.0)) < 0.002 and _f(p.get("ghost", 0.0)) < 0.00005 and _f(p.get("vignette", 0.0)) < 0.002


## Plynulý přechod mezi dvěma sadami parametrů (rate = podíl za krok 0..1). Čistá funkce.
static func blend(cur: Dictionary, tgt: Dictionary, rate: float) -> Dictionary:
	var out := {}
	var r := clampf(rate, 0.0, 1.0)
	for k in NEUTRAL:
		var c := _f(cur.get(k, NEUTRAL[k]))
		var t := _f(tgt.get(k, NEUTRAL[k]))
		out[k] = lerpf(c, t, r)
	return out
