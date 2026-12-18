extends Node
## PsycheSound – (f) jak zní svět „zevnitř hlavy“ VLASTNÍ postavy. Zvukový protějšek PsycheCinema.
##
## Čistá, deterministická funkce `compute(mind, opts)` mapuje soukromý mind detail (jen vlastník postavy, viz
## SimAgent._mind_detail; PsycheFX ho předává AudioManageru) a nastavení hráče na parametry mixu. Uzel (dítě
## AudioManageru „PsycheSound“) je plynule aplikuje na sběrnice. Nic nesimuluje, nic neukládá, nic neposílá po síti:
##   • deprese (mind.low)        – svět tlumený a vzdálený: low-pass na SFX + Ambience, tišší, víc dozvuku;
##                                 hudba ztrácí výšky i hlasitost, při anhedonii víc („hudba nic nedělá“);
##   • rostoucí úzkost           – hypervigilance: zvuky ostré a dotěrné (high-shelf, lehce hlasitější),
##                                 zrychlený mělký dech na vnitřní sběrnici. Je to přetížení, ne „lepší sluch“:
##                                 zvuk ve hře nenese žádnou herní informaci navíc a zesílení je jen mírné (Gemini #3);
##   • panika (mind.panic)       – svět se naopak zavře (silný low-pass, tišší) a v uších tiše píská
##                                 (jen režim „Plně“); tep dál řídí AudioManager.set_psyche_level;
##   • zvýšená fáze (mind.elev)  – jasnější a hlasitější vnímání. Jen vnímání, žádná výhoda ani odměna;
##   • alkohol (mind.drunk)      – rozmazání (chorus, jen „Plně“) a tlumení.
## Síla: `mh` (GameSettings.distortion_strength – MH vypnuto nebo vypnuté zkreslení = 0, ztlumeno = 0,4×),
## `body` (opilost; vypnuté závislosti = 0) a `mode` (GameSettings.psyche_sound): "full" / "soft" (poloviční
## síla, bez pískání a choru) / "off" (vždy neutrální, platí okamžitě).
## Vnitřní zvuky (tep, dech, pískání) hrají na sběrnici „Inner“, kterou filtry světa neovlivní.

const PsycheCinema := preload("res://scripts/world/psyche_cinema.gd")

const MODES := ["full", "soft", "off"]
const NEUTRAL := {
	"world_cut_hz": 20000.0, "world_db": 0.0, "presence": 1.0, "reverb_extra": 0.0, "chorus_wet": 0.0,
	"music_cut_hz": 20000.0, "music_db": 0.0, "tinnitus": 0.0, "breath": 0.0, "breath_rate": 1.0,
}
const CUT_MAX := 20000.0
const CUT_MIN := 900.0
## Klíče, které se prolínají v logaritmické (oktávové) doméně – sluch vnímá frekvenci logaritmicky.
const LOG_KEYS := ["world_cut_hz", "music_cut_hz"]
## Základní hlasitost sběrnic světa (AudioManager._setup_buses je odtud bere).
const WORLD_BASE_DB := {"SFX": -3.0, "Ambience": -9.0}
const WORLD_BUSES := ["SFX", "Ambience"]
const INNER_BUS := "Inner"
const INNER_BUS_DB := -2.0
## Výchozí mokrost dozvuku interiéru na SFX (AudioManager).
const REVERB_BASE_WET := 0.12
## Strop hlasitosti vnitřních zvuků (dBFS na sběrnici Inner) – pískání je záměrně velmi tiché.
const TINNITUS_MAX_DB := -27.0
const BREATH_MAX_DB := -18.0
const SILENT_DB := -80.0
## Časová konstanta plynulého přechodu (s); pískání a dech nabíhají rychleji.
const BLEND_TAU := 1.2
const INNER_TAU := 0.6
## Doznění pískání při přepnutí na Jemně/Vypnuto (s) – prakticky okamžité, ale bez lupnutí (Gemini #2).
const MUTE_TAU := 0.04
const SHELF_CUTOFF_HZ := 3200.0
const RATE := 22050

var am: Node = null
## Aktuální (vyhlazené) parametry – čtou testy.
var current := NEUTRAL.duplicate()
## Naposledy zapsané hodnoty na sběrnice (zápis jen při znatelné změně).
var _applied := {}
## Indexy efektů PsycheSound na sběrnicích ("SFX:lp" → index); ověřují se levně podle metadat (Gemini #4).
var _fx_idx := {}
var _breath: AudioStreamPlayer
var _tinnitus: AudioStreamPlayer
var stats := {"applies": 0, "bus_writes": 0}


# ------------------------------------------------------------------ čistá funkce

static func _f(v: Variant) -> float:
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return 0.0
	var x := float(v)
	return x if is_finite(x) else 0.0


## Číslo z klíče; chybějící, nečíselná nebo nekonečná hodnota = výchozí n.
static func _num(d: Dictionary, key: String, n: float) -> float:
	var v: Variant = d.get(key, n)
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return n
	var x := float(v)
	return x if is_finite(x) else n


static func sanitize_mode(v: Variant) -> String:
	if typeof(v) == TYPE_STRING and MODES.has(String(v)):
		return String(v)
	return "full"


## mind = soukromý mind detail (může být prázdný), opts = {mh, body, mode}. Vrací kopii NEUTRAL s úpravami.
static func compute(mind: Dictionary, opts: Dictionary) -> Dictionary:
	var out := NEUTRAL.duplicate()
	var mode := sanitize_mode(opts.get("mode", "full"))
	if mode == "off":
		return out
	var k := 1.0 if mode == "full" else 0.5
	var mh := clampf(_f(opts.get("mh", 0.0)), 0.0, 1.0) * k
	var body := clampf(_f(opts.get("body", 0.0)), 0.0, 1.0) * k
	var a := PsycheCinema.anxiety(mind) * mh
	var d := PsycheCinema.depression(mind) * mh
	var e := PsycheCinema.elevation(mind) * mh
	var q := PsycheCinema.intoxication(mind) * body
	var p := mh if (PsycheCinema._b(mind.get("panic", false)) and mh > 0.0) else 0.0
	var anh := PsycheCinema._b(mind.get("anhedonia", false))
	# Rostoucí úzkost zostřuje (bdělost); plná panika svět naopak zavře – ostrost mizí s panikou.
	var vigil := a * (1.0 - p)
	var oct := 3.2 * d + 2.4 * q + 3.6 * p
	out["world_cut_hz"] = clampf(CUT_MAX * pow(2.0, -oct), CUT_MIN, CUT_MAX)
	out["world_db"] = clampf(-4.5 * d - 2.0 * q - 3.0 * p + 1.0 * vigil + 1.5 * e, -9.0, 3.0)
	out["presence"] = clampf(1.0 + 0.6 * vigil + 0.4 * e - 0.3 * d, 0.6, 2.0)
	out["reverb_extra"] = clampf(0.16 * d + 0.12 * q + 0.1 * p, 0.0, 0.3)
	out["chorus_wet"] = clampf(0.45 * q, 0.0, 0.45) if mode == "full" else 0.0
	var moct := (2.2 if anh else 1.2) * d + 1.6 * q
	out["music_cut_hz"] = clampf(CUT_MAX * pow(2.0, -moct), CUT_MIN, CUT_MAX)
	out["music_db"] = clampf(-(4.5 if anh else 3.0) * d + 1.5 * e - 1.0 * q, -7.0, 2.0)
	out["tinnitus"] = clampf(maxf(p, smoothstep(0.75, 1.0, a)), 0.0, 1.0) if mode == "full" else 0.0
	out["breath"] = smoothstep(0.3, 0.9, a)
	out["breath_rate"] = 1.0 + 0.35 * a
	return out


static func is_neutral(p: Dictionary) -> bool:
	for key in NEUTRAL:
		var n: float = NEUTRAL[key]
		var v := _f(p.get(key, n))
		var eps := 5.0 if LOG_KEYS.has(key) else 0.002
		if absf(v - n) > eps:
			return false
	return true


## Plynulý přechod (rate 0..1); frekvence v oktávách. Chybějící / neplatné klíče = neutrál. Čistá funkce.
static func blend(cur: Dictionary, tgt: Dictionary, rate: float, inner_rate: float = -1.0) -> Dictionary:
	var out := {}
	var r := clampf(rate, 0.0, 1.0)
	var ri := r if inner_rate < 0.0 else clampf(inner_rate, 0.0, 1.0)
	for key in NEUTRAL:
		var n: float = NEUTRAL[key]
		var c := _num(cur, key, n)
		var t := _num(tgt, key, n)
		var rr := ri if key in ["tinnitus", "breath", "breath_rate"] else r
		if LOG_KEYS.has(key):
			var lc := log(clampf(c, CUT_MIN, CUT_MAX)) / log(2.0)
			var lt := log(clampf(t, CUT_MIN, CUT_MAX)) / log(2.0)
			out[key] = pow(2.0, lerpf(lc, lt, rr))
		else:
			out[key] = lerpf(c, t, rr)
	return out


# ------------------------------------------------------------------ syntéza vnitřních zvuků (deterministická)

static func _to_wav(buf: PackedFloat32Array, peak: float) -> AudioStreamWAV:
	var m := 0.0
	for x in buf:
		m = maxf(m, absf(x))
	var g := peak / m if m > 0.0 else 0.0
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = buf.size()
	return w


## Pískání v uších: 4 s smyčka, tón 6,8 kHz s pomalým vibratem a slabým druhým tónem 7,425 kHz.
## Všechny frekvence × 4 s jsou celá čísla → smyčka bez švu. Bez šumu (šum by švem cvakal).
static func make_tinnitus() -> AudioStreamWAV:
	var n := RATE * 4
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / RATE
		var ph := TAU * 6800.0 * t + 12.0 * sin(TAU * 0.5 * t)
		var v := sin(ph) + 0.18 * sin(TAU * 7425.0 * t)
		buf[i] = v * (0.85 + 0.15 * sin(TAU * 0.25 * t))
	return _to_wav(buf, 0.5)


## Mělký zrychlený dech: 3,2 s cyklus – nádech (vyšší, užší šum) a výdech (nižší, vzdušnější).
## Obálka začíná i končí nulou → smyčka bez švu. Pevné semínko → stejné bajty na každém peeru.
static func make_breath() -> AudioStreamWAV:
	var n := int(RATE * 3.2)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xB12EA7
	var lp := 0.0
	var hp_in := 0.0
	var hp_out := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := 0.0
		var lp_hz := 2600.0
		var hp_hz := 600.0
		if t < 1.2:
			env = 0.75 * pow(sin(PI * t / 1.2), 1.5)
		elif t >= 1.35 and t < 2.85:
			var x := (t - 1.35) / 1.5
			env = pow(sin(PI * x), 1.2) * (1.0 - 0.3 * x)
			lp_hz = 1500.0
			hp_hz = 300.0
		var noise := rng.randf_range(-1.0, 1.0)
		# jednopólový low-pass a high-pass (pásmový šum vzduchu)
		var al := 1.0 - exp(-TAU * lp_hz / RATE)
		lp += al * (noise - lp)
		var ah := exp(-TAU * hp_hz / RATE)
		var hp := ah * (hp_out + lp - hp_in)
		hp_in = lp
		hp_out = hp
		buf[i] = hp * env
	return _to_wav(buf, 0.45)


# ------------------------------------------------------------------ uzel: sběrnice a přehrávače

func _ready() -> void:
	ensure_buses()
	_breath = _make_player("Breath", make_breath())
	_tinnitus = _make_player("Tinnitus", make_tinnitus())
	apply(current, true)


func _make_player(n: String, stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = n
	p.bus = INNER_BUS
	p.stream = stream
	p.volume_db = SILENT_DB
	add_child(p)
	return p


static func ensure_inner_bus() -> int:
	var idx := AudioServer.get_bus_index(INNER_BUS)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, INNER_BUS)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, INNER_BUS_DB)
	return idx


## Index efektu (z cache, ověřený metadaty; jinak nové hledání).
func _fx(bus_idx: int, bus_name: String, kind: String) -> int:
	var key := bus_name + ":" + kind
	var i := int(_fx_idx.get(key, -1))
	if i >= 0 and i < AudioServer.get_bus_effect_count(bus_idx):
		var e := AudioServer.get_bus_effect(bus_idx, i)
		if e != null and e.has_meta("psyche") and String(e.get_meta("psyche")) == kind:
			return i
	i = find_effect(bus_idx, kind)
	_fx_idx[key] = i
	return i


## Index efektu s metadaty psyche == kind na sběrnici, nebo −1.
static func find_effect(bus_idx: int, kind: String) -> int:
	if bus_idx < 0:
		return -1
	for i in AudioServer.get_bus_effect_count(bus_idx):
		var e := AudioServer.get_bus_effect(bus_idx, i)
		if e != null and e.has_meta("psyche") and String(e.get_meta("psyche")) == kind:
			return i
	return -1


## Přidá (jednou) efekty PsycheSound na sběrnice světa. Idempotentní – druhé volání nic nepřidá.
func ensure_buses() -> void:
	ensure_inner_bus()
	for bus_name in WORLD_BUSES:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			continue
		if find_effect(idx, "lp") < 0:
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = CUT_MAX
			lp.set_meta("psyche", "lp")
			AudioServer.add_bus_effect(idx, lp)
			AudioServer.set_bus_effect_enabled(idx, AudioServer.get_bus_effect_count(idx) - 1, false)
		if find_effect(idx, "shelf") < 0:
			var sh := AudioEffectHighShelfFilter.new()
			sh.cutoff_hz = SHELF_CUTOFF_HZ
			sh.gain = 1.0
			sh.set_meta("psyche", "shelf")
			AudioServer.add_bus_effect(idx, sh)
			AudioServer.set_bus_effect_enabled(idx, AudioServer.get_bus_effect_count(idx) - 1, false)
		if find_effect(idx, "chorus") < 0:
			var ch := AudioEffectChorus.new()
			ch.voice_count = 2
			ch.dry = 1.0
			ch.wet = 0.0
			ch.set_voice_delay_ms(0, 16.0)
			ch.set_voice_rate_hz(0, 0.55)
			ch.set_voice_depth_ms(0, 3.0)
			ch.set_voice_delay_ms(1, 22.0)
			ch.set_voice_rate_hz(1, 0.83)
			ch.set_voice_depth_ms(1, 4.0)
			ch.set_meta("psyche", "chorus")
			AudioServer.add_bus_effect(idx, ch)
			AudioServer.set_bus_effect_enabled(idx, AudioServer.get_bus_effect_count(idx) - 1, false)
	_applied.clear()
	_fx_idx.clear()


## Posune parametry k cíli a aplikuje je. Volá PsycheFX každý snímek (přes AudioManager.step_psyche_sound).
func step(mind: Dictionary, opts: Dictionary, delta: float) -> void:
	var tgt := compute(mind, opts)
	var dt := maxf(_f(delta), 0.0)
	current = blend(current, tgt, 1.0 - exp(-dt / BLEND_TAU), 1.0 - exp(-dt / INNER_TAU))
	# Přístupnost platí hned: vypnutý zvuk podle psychiky = okamžitě neutrál; pískání a chorus mimo „Plně“ pryč.
	# Vnitřní zvuky doznějí za desítky ms (MUTE_TAU), aby zastavení neluplo.
	var mode := sanitize_mode(opts.get("mode", "full"))
	if mode != "full":
		var fade := exp(-dt / MUTE_TAU)
		var tin := float(current["tinnitus"]) * fade
		if mode == "off":
			var br := float(current["breath"]) * fade
			current = NEUTRAL.duplicate()
			current["breath"] = br if br >= 0.01 else 0.0
		else:
			current["chorus_wet"] = 0.0
		current["tinnitus"] = tin if tin >= 0.01 else 0.0
	apply(current)


func _changed(key: String, v: float, eps: float) -> bool:
	if not _applied.has(key) or absf(float(_applied[key]) - v) > eps:
		_applied[key] = v
		return true
	return false


## Zapíše parametry na sběrnice a přehrávače (jen hodnoty, které se znatelně změnily).
func apply(p: Dictionary, force := false) -> void:
	if force:
		_applied.clear()
	stats["applies"] += 1
	var cut := clampf(_f(p.get("world_cut_hz", CUT_MAX)), CUT_MIN, CUT_MAX)
	var pres := clampf(_f(p.get("presence", 1.0)), 0.6, 2.0)
	var wet := clampf(_f(p.get("chorus_wet", 0.0)), 0.0, 0.45)
	var wdb := clampf(_f(p.get("world_db", 0.0)), -9.0, 3.0)
	for bus_name in WORLD_BUSES:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			continue
		var li := _fx(idx, bus_name, "lp")
		if li >= 0 and _changed(bus_name + ":lp", cut, maxf(cut * 0.01, 2.0)):
			var lp := AudioServer.get_bus_effect(idx, li) as AudioEffectLowPassFilter
			lp.cutoff_hz = cut
			AudioServer.set_bus_effect_enabled(idx, li, cut < CUT_MAX - 500.0)
			stats["bus_writes"] += 1
		var si := _fx(idx, bus_name, "shelf")
		if si >= 0 and _changed(bus_name + ":shelf", pres, 0.005):
			var sh := AudioServer.get_bus_effect(idx, si) as AudioEffectHighShelfFilter
			sh.gain = pres
			AudioServer.set_bus_effect_enabled(idx, si, absf(pres - 1.0) > 0.01)
			stats["bus_writes"] += 1
		var ci := _fx(idx, bus_name, "chorus")
		if ci >= 0 and _changed(bus_name + ":chorus", wet, 0.003):
			var ch := AudioServer.get_bus_effect(idx, ci) as AudioEffectChorus
			ch.wet = wet
			AudioServer.set_bus_effect_enabled(idx, ci, wet > 0.005)
			stats["bus_writes"] += 1
		var db: float = float(WORLD_BASE_DB.get(bus_name, 0.0)) + wdb
		if _changed(bus_name + ":db", db, 0.05):
			AudioServer.set_bus_volume_db(idx, db)
			stats["bus_writes"] += 1
	# Dozvuk interiéru (původní efekt AudioManageru na SFX, bez metadat psyche).
	var sfx := AudioServer.get_bus_index("SFX")
	var rv_wet := REVERB_BASE_WET + clampf(_f(p.get("reverb_extra", 0.0)), 0.0, 0.3)
	if sfx >= 0 and _changed("SFX:reverb", rv_wet, 0.003):
		for i in AudioServer.get_bus_effect_count(sfx):
			var e := AudioServer.get_bus_effect(sfx, i)
			if e is AudioEffectReverb and not e.has_meta("psyche"):
				(e as AudioEffectReverb).wet = rv_wet
				break
	# Hudba: AudioManager kombinuje s tlumením úzkosti (set_psyche_level) a napětím.
	var mcut := clampf(_f(p.get("music_cut_hz", CUT_MAX)), CUT_MIN, CUT_MAX)
	var mdb := clampf(_f(p.get("music_db", 0.0)), -7.0, 2.0)
	var mc := _changed("music:cut", mcut, maxf(mcut * 0.01, 2.0))
	var md := _changed("music:db", mdb, 0.05)
	if (mc or md) and am != null and is_instance_valid(am) and am.has_method("set_psyche_music"):
		am.set_psyche_music(mcut, mdb)
	# Vnitřní zvuky; při rychlém běhu času tišší (×0,6).
	var fast := 0.6 if (am != null and is_instance_valid(am) and int(am.get("speed_index")) >= 3) else 1.0
	_set_inner(_tinnitus, clampf(_f(p.get("tinnitus", 0.0)), 0.0, 1.0) * fast, TINNITUS_MAX_DB, 1.0)
	_set_inner(_breath, clampf(_f(p.get("breath", 0.0)), 0.0, 1.0) * fast, BREATH_MAX_DB,
		clampf(_f(p.get("breath_rate", 1.0)), 1.0, 1.35))


func _set_inner(pl: AudioStreamPlayer, level: float, max_db: float, pitch: float) -> void:
	if pl == null or not is_instance_valid(pl):
		return
	if level < 0.01:
		if pl.playing:
			pl.stop()
		pl.volume_db = SILENT_DB
		return
	pl.volume_db = linear_to_db(level) + max_db
	pl.pitch_scale = pitch
	if not pl.playing:
		pl.play()


func inner_state() -> Dictionary:
	return {"tinnitus": _tinnitus != null and _tinnitus.playing, "breath": _breath != null and _breath.playing,
		"tinnitus_db": _tinnitus.volume_db if _tinnitus != null else SILENT_DB,
		"breath_db": _breath.volume_db if _breath != null else SILENT_DB}
