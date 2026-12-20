extends Node3D
## PubAudioRig – ozvučení interiéru hospody U Viaduktu ((f) zvuk, 20. 12. 2026). Pravidla viz PubAudio.
##
## Uzel se vloží do scény interiéru (až bude importovaný Blender kit) a dostane pozice hrací skříňky a automatu.
## Každý snímek čte herní čas (GameClock) a pozici posluchače (aktivní kamera), z PubAudio spočítá stav
## automatu a hlasitosti a jen je aplikuje. Nic neposílá po síti a nic neukládá – všichni peeři počítají totéž
## ze stejného herního času. Herní události automatu (spin / lose / win_small) přicházejí zvenku přes play_cue().
## Testy volají step() přímo s vlastním časem a pozicí posluchače.

const PubAudio := preload("res://scripts/audio/pub_audio.gd")

const ASSET_DIR := "res://assets/audio/pub/"
const EXTS := ["ogg", "wav"]

## Svit automatu se změnil (0..1) – vizuál nastaví emisi _glow materiálu.
signal glow_changed(value: float)
## Zazněl zvuk automatu (pro testy a pro komentáře NPC: „ten automat zase nejede“).
signal cue_played(cue: String)

var jukebox_position := Vector3(-3.0, 1.2, -2.5)
var machine_position := Vector3(3.2, 0.9, -2.0)
## Reálné sekundy na herní minutu při normálním tempu (GameClock.real_seconds_per_game_minute).
var sec_per_game_min := 1.0
## Běží hra normálním tempem? Hrací skříňka hraje v reálném čase, takže ve zrychleném tempu se od herního času
## vzdaluje; při návratu k normálnímu tempu se jednou srovná (jinak by se peeři rozešli – Gemini review #1).
var normal_speed := true
## Přepsatelné v testech; jinak GameSettings.allows_addiction().
var allows_addiction_override: Variant = null

var state := "powered_off"
var glow_value := 0.0
var jukebox_gain := 0.0
var attract_gain := 0.0
var stats := {"cues": {}, "resyncs": 0, "rejected": 0, "steps": 0}

var _streams := {}
var _jukebox: AudioStreamPlayer3D
var _attract: AudioStreamPlayer3D
var _oneshot: AudioStreamPlayer3D
var _real := 0.0
var _oneshot_end := -1000.0
var _oneshot_cue := ""
## Vzdálenost posluchače od automatu v posledním kroku (m).
var _machine_dist := INF
var _prev_now := NAN
var _jukebox_audible := false
var _was_normal := true
## Logická pozice hrací skříňky (s) – vede se i bez zvukového souboru, aby šla ověřit synchronizace.
var jukebox_pos := 0.0


func _notification(what: int) -> void:
	# Znovu vložený uzel nesmí z minulého běhu odvodit „krátký“ přechod a pustit falešný zvuk (Gemini review #5).
	if what == NOTIFICATION_ENTER_TREE:
		_prev_now = NAN


func _ready() -> void:
	PubAudio.ensure_bus()
	for cue in PubAudio.CUES:
		_streams[cue] = _load_stream(String(cue))
	_jukebox = _player("Jukebox", jukebox_position, "jukebox")
	_attract = _player("SlotAttract", machine_position, "slot_attract")
	_oneshot = _player("SlotOneShot", machine_position, "")


static func _load_stream(cue: String) -> AudioStream:
	for ext in EXTS:
		var path := ASSET_DIR + cue + "." + String(ext)
		if ResourceLoader.exists(path):
			var s = load(path)
			if s is AudioStream:
				return s
	return null


func _player(n: String, pos: Vector3, cue: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = n
	p.position = pos
	p.bus = PubAudio.BUS if AudioServer.get_bus_index(PubAudio.BUS) >= 0 else "Master"
	# Vzdálenost řídí PubAudio.distance_gain (plynulé mizení), 3D player dává jen směr.
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.max_distance = PubAudio.HEAR_MAX_M + 2.0
	p.volume_db = -80.0
	if cue != "":
		p.stream = _streams.get(cue)
	add_child(p)
	return p


func _allows_addiction() -> bool:
	if allows_addiction_override != null:
		return bool(allows_addiction_override)
	var gs := get_node_or_null("/root/GameSettings")
	return gs == null or bool(gs.allows_addiction())


func _process(delta: float) -> void:
	var clock := get_node_or_null("/root/GameClock")
	if clock == null:
		return
	var cam := get_viewport().get_camera_3d()
	var listener: Vector3 = cam.global_position if cam else global_position
	sec_per_game_min = float(clock.real_seconds_per_game_minute)
	normal_speed = int(clock.speed_index) == 1
	step(float(clock.total_minutes), delta, listener)


## Jeden krok: herní čas (min), reálný delta (s), pozice posluchače (globální).
func step(now: float, delta: float, listener: Vector3) -> void:
	stats["steps"] = int(stats["steps"]) + 1
	if not is_finite(delta) or delta < 0.0:
		delta = 0.0
	_real += delta
	_machine_dist = listener.distance_to(to_global(machine_position))
	var allow := _allows_addiction()
	if is_finite(_prev_now):
		for ev in PubAudio.step_events(_prev_now, now, allow):
			_play_oneshot(String(ev["cue"]))
	state = PubAudio.presented_state(PubAudio.machine_state(now), allow)
	_prev_now = now
	var g := PubAudio.glow(state, now)
	if not is_equal_approx(g, glow_value):
		glow_value = g
		glow_changed.emit(g)
	# Hrací skříňka: hraje, když je otevřeno; hlasitost podle vzdálenosti, plynule.
	var jb_on := PubAudio.jukebox_plays(now)
	var jb_target := PubAudio.distance_gain(listener.distance_to(to_global(jukebox_position))) if jb_on else 0.0
	var starting := jb_target > 0.0 and not _jukebox_audible
	# Návrat k normálnímu tempu za poslechu: jednou srovnat s herním časem.
	if jb_target > 0.0 and normal_speed and not _was_normal:
		starting = true
	_was_normal = normal_speed
	_jukebox_audible = jb_target > 0.0 or jukebox_gain > 0.002
	jukebox_pos = fposmod(jukebox_pos + delta, PubAudio.JUKEBOX_LOOP_S) if jb_on else 0.0
	if starting:
		var target := PubAudio.jukebox_position(now, sec_per_game_min)
		var jump := PubAudio.needs_resync(jukebox_pos, target)
		if jump:
			jukebox_pos = target
			stats["resyncs"] = int(stats["resyncs"]) + 1
		# Přehrávač (re)startovat jen když neběží nebo se skáče – jinak by drobné srovnání lusklo.
		if jump or not _jukebox.playing:
			_start(_jukebox, jukebox_pos)
	jukebox_gain = PubAudio.smooth_gain(jukebox_gain, jb_target, delta)
	_jukebox.volume_db = PubAudio.gain_db("jukebox", jukebox_gain)
	if jukebox_gain <= 0.002 and jb_target <= 0.0 and _jukebox.playing:
		_jukebox.stop()
	# Klidová smyčka automatu.
	var dist_m := _machine_dist
	var at_target := PubAudio.distance_gain(dist_m) if PubAudio.attract_plays(state, _real, _oneshot_end) else 0.0
	if at_target > 0.0 and not _attract.playing and _attract.stream != null:
		_attract.play()
	attract_gain = PubAudio.smooth_gain(attract_gain, at_target, delta)
	_attract.volume_db = PubAudio.gain_db("slot_attract", attract_gain)
	if attract_gain <= 0.002 and at_target <= 0.0 and _attract.playing:
		_attract.stop()
	if _real < _oneshot_end:
		_oneshot.volume_db = PubAudio.gain_db(_oneshot_cue, PubAudio.distance_gain(dist_m))


func _start(p: AudioStreamPlayer3D, pos: float) -> void:
	if p.stream != null:
		p.play(pos)



## Herní událost automatu (spin / lose / win_small). Vrací, zda zazněla.
func play_cue(cue: String) -> bool:
	if not PubAudio.PLAY_CUES.has(cue) or not PubAudio.cue_allowed(state, cue):
		stats["rejected"] = int(stats["rejected"]) + 1
		return false
	_play_oneshot(cue)
	return true


func _play_oneshot(cue: String) -> void:
	if not PubAudio.cue_allowed(_cue_state(cue), cue):
		stats["rejected"] = int(stats["rejected"]) + 1
		return
	# Jeden hlas automatu: nový zvuk ukončí předchozí (výhra nikdy nevrství další zvuky).
	_oneshot_cue = cue
	_oneshot.stream = _streams.get(cue)
	_oneshot.volume_db = PubAudio.gain_db(cue, PubAudio.distance_gain(_machine_dist))
	if _oneshot.stream != null:
		_oneshot.play()
	_oneshot_end = _real + float(PubAudio.CUES[cue]["len"])
	var counts: Dictionary = stats["cues"]
	counts[cue] = int(counts.get(cue, 0)) + 1
	cue_played.emit(cue)


## Stav, ve kterém se zvuk posuzuje: hra (spin/lose/win) podle aktuálního stavu; bzukot vybírá step_events jen
## v rozbitém stavu; power_* vybírá transition_cue (zní právě při odchodu z/příchodu do „active“).
func _cue_state(cue: String) -> String:
	return "broken" if cue == "slot_fault_buzz" else state


func cue_count(cue: String) -> int:
	return int((stats["cues"] as Dictionary).get(cue, 0))


func oneshot_active() -> bool:
	return _real < _oneshot_end
