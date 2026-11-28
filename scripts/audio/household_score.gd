extends Node
## Adaptivní hudba „Tíha“ (běh 27. 11. 2026 večer) – dítě AudioManageru („HouseholdScore“).
##
## Skladba z konektoru Audio Engine: pět synchronních smyček po 32 s (A moll, 60 BPM, 8 taktů) v res://audio/engine/:
##   score_bed      pad Surge „Subtle Pad“ + sub basa „Sub 1“ (Am(add9) – F – Dm – E) – základ, hraje vždy
##   score_money    perkusivní basové ostinato „Sub Perc“ na základních tónech (tikání dluhu)
##   score_conflict tremolové smyčce (GM) v malých sekundách (E–F, C–H, A–B, G#–A) – hádky, studená válka
##   score_low      řídký klavír (GM) s dlouhými mezerami – skleslost, deprese
##   score_secret   tiché offbeat ťukání celesty (GM) s vynechanými dobami – tajemství
## Váhy vrstev jdou ze soukromého snapshotu tlaku domácnosti (scripts/sim/score_snapshot.gd) postavy, kterou tento
## peer poslouchá: offline vybraná postava, v síti VŽDY jen vlastní postava (host: net.my_sim; klient: net_detail
## vlastní loutky, který server posílá jen vlastníkovi). Jiné postavy se do hudby nepromítají – z hudby nejde
## vyčíst cizí soukromý stav.
## Vstup do skladby: celková tíha ≥ ENTER, odchod: < EXIT a aspoň MIN_ACTIVE s (hystereze proti přepínání).
## Samotné tajemství skladbu nespustí (váha 0,3), jen ji zabarví. Vše je kosmetika na tomto peeru.
## Navíc: nový „dopis domů“ (počítadlo letters ve snapshotu stouplo) → zvuk sfx_letter.

const ScoreSnapshot := preload("res://scripts/sim/score_snapshot.gd")
const WavLoader := preload("res://scripts/audio/wav_loader.gd")
const DIR := "res://audio/engine/"
const TRACK := "tiha"
const STEMS := ["score_bed", "score_money", "score_conflict", "score_low", "score_secret"]
const ENTER := 0.35
const EXIT := 0.2
const MIN_ACTIVE := 20.0
## Jak často se čte snapshot (s) – výpočet prochází postavy domácnosti, není potřeba každý snímek.
const POLL := 0.5
## Rychlost změny zesílení vrstvy (lineárně za sekundu): nástup rychlejší než odeznění.
const RISE := 0.25
const FALL := 0.12
const BED_GAIN := 0.75
## Strop součtu barevných vrstev (peníze + konflikt + skleslost + tajemství), aby se nepřekřikovaly.
const LAYER_SUM_CAP := 1.6
const FAST_SPEED_MULT := 0.6
## Pod prahem zesílení 0,0005 (≈ −66 dB) se vrstva umlčí; ticho musí být POD tím, jinak by konec dozvuku
## poskočil nahoru (audit Gemini 27. 11. #4).
const SILENT_DB := -80.0
const LETTER_COOLDOWN := 3.0

var am: Node = null
var active := false
var active_time := 0.0
var snap: Dictionary = ScoreSnapshot.empty()
var listen_key := ""
var gains := {}
var targets := {}
var stats := {"activations": 0, "deactivations": 0, "letter_cues": 0, "polls": 0, "starts": 0, "stops": 0}

var _players := {}
var _poll_left := 0.0
var _letters_seen := -1
var _letter_player: AudioStreamPlayer
var _last_letter := -100.0
var _now := 0.0


func _ready() -> void:
	for id in STEMS:
		var p := AudioStreamPlayer.new()
		p.name = id
		p.bus = "Music"
		p.stream = WavLoader.load_wav(DIR + id + ".wav", true)
		p.volume_db = SILENT_DB
		add_child(p)
		_players[id] = p
		gains[id] = 0.0
		targets[id] = 0.0
	_letter_player = AudioStreamPlayer.new()
	_letter_player.name = "Letter"
	_letter_player.bus = "SFX"
	_letter_player.stream = WavLoader.load_wav(DIR + "sfx_letter.wav", false)
	_letter_player.volume_db = -5.0
	add_child(_letter_player)


func stems_loaded() -> bool:
	for id in STEMS:
		if _players[id].stream == null:
			return false
	return true


## Hráč si skladbu může vypnout (Nastavení → „Hudba podle tlaku doma“). Jen prezentace tohoto peeru.
func enabled() -> bool:
	var gs := get_node_or_null("/root/GameSettings") if is_inside_tree() else null
	return gs == null or bool(gs.get_value("adaptive_music"))


## Kterou postavu tento peer poslouchá a její snapshot. {"key": String, "snap": Dictionary}
func source() -> Dictionary:
	var main = am.main if am != null else null
	if main == null or not is_instance_valid(main):
		return {"key": "", "snap": ScoreSnapshot.empty()}
	var net = main.get("net")
	if net != null and is_instance_valid(net) and net.has_method("is_networked") and net.is_networked():
		var mine := String(net.get("my_sim")) if net.get("my_sim") != null else ""
		if mine == "":
			return {"key": "", "snap": ScoreSnapshot.empty()}
		var me = main.find_sim(mine) if main.has_method("find_sim") else null
		if me == null or not is_instance_valid(me):
			return {"key": "", "snap": ScoreSnapshot.empty()}
		if net.is_authority():
			return {"key": mine, "snap": main.score_snapshot(me)}
		var det = me.get("net_detail")
		var raw = det.get("score") if det is Dictionary else null
		return {"key": mine, "snap": ScoreSnapshot.sanitize(raw)}
	var sel = main.get_selected_sim() if main.has_method("get_selected_sim") else null
	if sel == null or not is_instance_valid(sel):
		return {"key": "", "snap": ScoreSnapshot.empty()}
	var s: Dictionary = main.score_snapshot(sel) if main.has_method("score_snapshot") else ScoreSnapshot.empty()
	return {"key": String(sel.name), "snap": s}


## Cílová zesílení vrstev pro daný snapshot (čistá funkce – testuje se přímo).
static func layer_targets(d: Dictionary, playing: bool, speed_index: int) -> Dictionary:
	var out := {}
	for id in STEMS:
		out[id] = 0.0
	if not playing:
		return out
	var lay := {
		"score_money": 0.9 * float(d.get("money", 0.0)),
		"score_conflict": 0.85 * float(d.get("conflict", 0.0)),
		"score_low": 0.85 * float(d.get("low", 0.0)),
		"score_secret": 0.6 * float(d.get("secret", 0.0)),
	}
	var sum := 0.0
	for k in lay:
		sum += float(lay[k])
	var scale := 1.0 if sum <= LAYER_SUM_CAP else LAYER_SUM_CAP / sum
	var m := FAST_SPEED_MULT if speed_index >= 3 else 1.0
	out["score_bed"] = BED_GAIN * m
	for k in lay:
		out[k] = clampf(float(lay[k]) * scale, 0.0, 1.0) * m
	return out


## Hystereze vstupu/odchodu. Vrací nový stav aktivity.
static func next_active(was_active: bool, w: float, time_active: float) -> bool:
	if not was_active:
		return w >= ENTER
	return not (w < EXIT and time_active >= MIN_ACTIVE)


func _process(delta: float) -> void:
	step(delta)


## Jeden krok (volá _process; testy volají přímo s vlastním delta).
func step(delta: float) -> void:
	_now += delta
	_poll_left -= delta
	if _poll_left <= 0.0:
		_poll_left = POLL
		_poll()
	if active:
		active_time += delta
	var playing: bool = active and am != null and String(am.get("current_track")) == TRACK
	var speed: int = int(am.get("speed_index")) if am != null else 1
	targets = layer_targets(snap, playing, speed)
	var any := false
	for id in STEMS:
		var g: float = gains[id]
		var t: float = targets[id]
		g = move_toward(g, t, delta * (RISE if t > g else FALL))
		gains[id] = g
		if g > 0.0005:
			any = true
	_apply(any)


func _poll() -> void:
	stats["polls"] += 1
	var src := source()
	var key := String(src["key"])
	snap = src["snap"]
	var letters := int(snap.get("letters", 0))
	if key != listen_key:
		# Jiná poslouchaná postava (výběr, připojení): počítadlo převezmeme bez zvuku.
		listen_key = key
		_letters_seen = letters
	elif letters > _letters_seen:
		_letters_seen = letters
		_letter_cue()
	elif letters < _letters_seen:
		_letters_seen = letters  # načtená hra / restart serveru
	# Vypnutá skladba: rovnou pryč (dopisy dál zní – jsou to zvuky světa, ne hudba).
	var w := ScoreSnapshot.weight(snap) if enabled() else 0.0
	var na := next_active(active, w, active_time) if enabled() else false
	if na and not active:
		stats["activations"] += 1
		active_time = 0.0
	elif active and not na:
		stats["deactivations"] += 1
	active = na


func _letter_cue() -> void:
	if _now - _last_letter < LETTER_COOLDOWN:
		return
	_last_letter = _now
	stats["letter_cues"] += 1
	if _letter_player.stream != null and is_inside_tree():
		_letter_player.play()


func _apply(any: bool) -> void:
	var running: bool = _players["score_bed"].playing
	if any and not running:
		# Všechny vrstvy startují ve stejném snímku od nuly a mají stejnou délku → zůstávají v taktu.
		for id in STEMS:
			var p: AudioStreamPlayer = _players[id]
			if p.stream != null and is_inside_tree():
				p.play(0.0)
		stats["starts"] += 1
	elif not any and running:
		for id in STEMS:
			_players[id].stop()
		stats["stops"] += 1
	for id in STEMS:
		var g: float = gains[id]
		_players[id].volume_db = SILENT_DB if g <= 0.0005 else linear_to_db(g)


func player(id: String) -> AudioStreamPlayer:
	return _players.get(id)
