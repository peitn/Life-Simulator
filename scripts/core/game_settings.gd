extends Node
## GameSettings (autoload „GameSettings“) – nastavení obsahu a prezentace.
##
## Citlivá témata jdou ztlumit nebo vypnout. V multiplayeru rozhoduje o SIMULACI (vznikají
## panické ataky? je dostupný alkohol?) nastavení serveru; o PREZENTACI (zobrazení rušivých
## myšlenek, zkreslení obrazu/zvuku, cenzura sprostých slov) nastavení každého klienta.
## Ukládá se do user://settings.cfg (v testech lze ukládání vypnout přes `persist = false`).

signal changed(key: String)

const PATH := "user://settings.cfg"

## Krizová pomoc – zobrazuje se v úvodním varování a v menu.
const CRISIS_LINES := [
	["Linka první psychické pomoci (ČR)", "116 123", "nonstop, zdarma, anonymně"],
	["Mezinárodní přehled linek pomoci", "findahelpline.com", "vyhledá linku ve tvé zemi"],
	["Bezprostřední ohrožení života", "112 / 155", "tísňové volání a záchranná služba"],
]
const HELPLINE_URL := "https://findahelpline.com"

const CONTENT_WARNING := """Life Simulator je hra pro dospělé. Zobrazuje syrový život včetně temných stránek:
konflikty a hádky, sprostou mluvu, nevěru, chudobu a dluhy, závislosti (alkohol, hazard),
drobnou kriminalitu, nemoc a smrt, předsudky a odmítnutí kvůli tomu, kdo člověk je.

Postavy mohou prožívat duševní potíže – stres, úzkost, panické ataky, depresi a později i další stavy.
Snažíme se je zobrazovat citlivě a realisticky: jako stavy, které se mění, mají spouštěče
a dobré i špatné dny. Hra umožňuje hledat podporu a zotavovat se – ne vždy rychle a ne v přímé
linii, ale ta možnost se nikdy neuzavře. Hra neodměňuje sebeubližování
a sebevražda není hratelná akce.

Volitelná intimita dospělých je zobrazována bez explicitních sexuálních scén a vyžaduje dobrovolný souhlas.
Všechna citlivá témata můžeš kdykoli ztlumit nebo vypnout v Nastavení (Esc)."""

## Režimy témat duševního zdraví.
const MH_FULL := "full"
const MH_MUTED := "muted"
const MH_OFF := "off"
const MH_MODES := [MH_FULL, MH_MUTED, MH_OFF]
const MH_LABELS := {"full": "Plně", "muted": "Ztlumeně", "off": "Vypnuto"}
## (c) Předsudky kvůli identitě (orientace, genderová identita): jak tvrdě na coming out a vyzrazení reaguje okolí.
## full = i odmítnutí a vyzrazení; muted = bez odmítnutí (nejhorší je „potřebuju čas“, které se vždy usadí
## v přijetí), vyzrazení vzácné, menší zátěž skrývání; off = okolí přijímá, nikdo nic nevyzrazuje, skrývání nezatěžuje.
## Rozhoduje o SIMULACI – v multiplayeru platí nastavení serveru.
const PREJ_FULL := "full"
const PREJ_MUTED := "muted"
const PREJ_OFF := "off"
const PREJ_MODES := [PREJ_FULL, PREJ_MUTED, PREJ_OFF]
const PREJ_LABELS := {"full": "Plně (i odmítnutí a vyzrazení)", "muted": "Ztlumeně (bez odmítnutí)", "off": "Vypnuto (okolí přijímá)"}
## Intenzita rušivých myšlenek: 0 vypnuto … 3 silná.
const THOUGHT_LABELS := ["Vypnuto", "Jemně", "Normálně", "Silně"]
const THOUGHT_RATE := [0.0, 0.4, 1.0, 1.6]
## Character voices (presentation only, per player): wordless formant "speech", Czech
## text-to-speech of the visible speech-bubble lines, or no character voices at all.
const VOICE_WORDLESS := "wordless"
const VOICE_TTS := "tts"
## Requires local CPU Piper voices; never silently falls back to robotic TTS.
const VOICE_NEURAL := "tts_neural"
const VOICE_OFF := "off"
const VOICE_MODES := [VOICE_WORDLESS, VOICE_TTS, VOICE_NEURAL, VOICE_OFF]
## C-LOD: popisky volby „Detail postav v dálce“ (index = hodnota crowd_detail).
## C6a: rozsah škálování UI editoru postavy.
const UI_SCALE_MIN := 0.8
const UI_SCALE_MAX := 1.6
## B5: režimy ořezu stěn (shodné s WallCutaway.MODES; test hlídá shodu).
const WALL_MODES := ["cut", "down", "full"]
const WALL_MODE_LABELS := ["Ořez u postavy", "Snížené", "Plné"]
## (d) Úrovně konfliktů mezi hráči – musí odpovídat ServerRules.PVP_MODES.
const PVP_MODES := ["off", "soft", "open"]
## (f) Zvuk podle psychiky (PsycheSound): plně / jemně (½, bez pískání v uších a choru) / vypnuto.
const PSYCHE_SOUND_MODES := ["full", "soft", "off"]
const CROWD_DETAIL_LABELS := ["Nízký (rychlejší)", "Střední", "Vysoký"]
const VOICE_LABELS := {"wordless": "Beze slov", "tts": "Řeč z textu (syntetická)",
	"tts_neural": "Přirozenější řeč (Piper, lokální)", "off": "Vypnuto"}

const DEFAULTS := {
	"audio_enabled": true,
	"mental_health": "full",
	## (c) Předsudky kvůli identitě – viz PREJ_MODES. Simulace (server).
	"prejudice": "full",
	"intrusive_thoughts": 2,
	"distortion_fx": true,
	"distortion_strength": 1.0,
	## (e) Filmový obraz: jemné zrno, aberace k okrajům a vinětace nad 3D scénou (PsycheCinema). Jen prezentace.
	"film_look": true,
	## (e) Přístupnost: omezit pohyb kamery – žádné chvění, houpání ani změna FOV, setrvačnost nejvýš 0,2 s. Jen prezentace.
	"reduce_motion": false,
	## (f) Jak zní svět zevnitř hlavy vlastní postavy – viz PSYCHE_SOUND_MODES. Jen prezentace tohoto hráče.
	"psyche_sound": "full",
	"addiction": true,
	"profanity": true,
	## Sebepoškozování a poruchy příjmu potravy – zatím se ve hře nevyskytují; až přibudou,
	## budou se zobrazovat jen přes emoce, vztahy a důsledky. Výchozí stav: skrýt.
	"sh_ed_topics": false,
	## Adult sexual content: private and non-graphic, opt-in OFF by default.
	"adult_intimacy": false,
	"warning_ack": false,
	## Default stays "wordless" until the owner approves the reworked TTS voice (Oct 2026);
	## "Řeč z textu" remains selectable in the settings.
	"character_voices": "wordless",
	## C-LOD: detail postav v dálce (0 nízký – rychlejší, 1 střední, 2 vysoký). Jen prezentace tohoto klienta.
	"crowd_detail": 1,
	## Adaptivní hudba „Tíha“ podle tlaku domácnosti (dluhy, hádky, skleslost). Jen prezentace tohoto hráče.
	"adaptive_music": true,
	## (a) Tělo se mění podle života (BodyDrift): pohyb, jídlo bez hladu, alkohol, spánek, stres. Simulace –
	## v multiplayeru platí nastavení serveru. Vypnuto = postavy vypadají přesně jako z editoru.
	"body_change": true,
	## C6a: měřítko písma a ovládacích prvků editoru postavy (0,8–1,6 po 0,1). Jen prezentace tohoto hráče.
	"ui_scale": 1.0,
	## C6a: editor postavy v režimu Pokročilé (jemné ladění). Jen zobrazení, data postavy se nemění.
	"editor_advanced": false,
	## B5: ořez stěn kamerou – "cut" (stěny mezi kamerou a postavou se sníží), "down" (všechny snížené),
	## "full" (plné). Jen prezentace tohoto hráče; kolize ani simulaci nemění.
	"wall_mode": "cut",
	## (d) Jaké záměrné konflikty přijímám od postav JINÝCH HRÁČŮ: "off" / "soft" / "open" (ServerRules).
	## Platí i opačně – kdo se chrání, sám neútočí. NPC a emergentní hádky se netýká.
	"pvp_pref": "soft",
	## (d) Jen když hostuji: nejvyšší úroveň konfliktů mezi hráči, kterou server dovolí.
	"server_pvp_max": "open",
}

## Sprostá slova pro cenzuru (kmeny; porovnává se začátek slova bez diakritiky na malých písmenech).
const PROFANITY := ["kurv", "prdel", "kreten", "debil", "vole", "kokot", "sracka", "hovn", "zasran", "pica", "jebat", "jeba", "poser", "posra", "do haje"]

var values := DEFAULTS.duplicate()
var persist := true


func _ready() -> void:
	load_settings()
	_sync_audio_bus()

func _sync_audio_bus() -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		AudioServer.set_bus_mute(bus, not bool(values.get("audio_enabled", true)))


func load_settings() -> void:
	values = DEFAULTS.duplicate()
	if not persist:
		return
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for k in DEFAULTS:
		if cfg.has_section_key("content", k):
			set_value(k, cfg.get_value("content", k), false)


func save_settings() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("content", k, values[k])
	cfg.save(PATH)


## Nastaví hodnotu s validací typu a rozsahu. Neplatné hodnoty ignoruje.
func set_value(key: String, v: Variant, save := true) -> bool:
	if not DEFAULTS.has(key):
		return false
	var def: Variant = DEFAULTS[key]
	var nv: Variant
	match key:
		"mental_health":
			if typeof(v) != TYPE_STRING or not MH_MODES.has(String(v)):
				return false
			nv = String(v)
		"prejudice":
			if typeof(v) != TYPE_STRING or not PREJ_MODES.has(String(v)):
				return false
			nv = String(v)
		"character_voices":
			if typeof(v) != TYPE_STRING or not VOICE_MODES.has(String(v)):
				return false
			nv = String(v)
		"wall_mode":
			if typeof(v) != TYPE_STRING or not WALL_MODES.has(String(v)):
				return false
			nv = String(v)
		"psyche_sound":
			if typeof(v) != TYPE_STRING or not PSYCHE_SOUND_MODES.has(String(v)):
				return false
			nv = String(v)
		"pvp_pref", "server_pvp_max":
			if typeof(v) != TYPE_STRING or not PVP_MODES.has(String(v)):
				return false
			nv = String(v)
		"intrusive_thoughts":
			if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
				return false
			nv = clampi(int(v), 0, 3)
		"crowd_detail":
			if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
				return false
			if not is_finite(float(v)):
				return false
			nv = clampi(int(v), 0, CROWD_DETAIL_LABELS.size() - 1)
		"ui_scale":
			if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
				return false
			if not is_finite(float(v)):
				return false
			nv = clampf(snappedf(float(v), 0.1), UI_SCALE_MIN, UI_SCALE_MAX)
		"distortion_strength":
			if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
				return false
			nv = clampf(float(v), 0.0, 1.0)
		_:
			if typeof(v) != typeof(def):
				return false
			nv = v
	values[key] = nv
	if key == "audio_enabled":
		_sync_audio_bus()
	changed.emit(key)
	if save:
		save_settings()
	return true


func character_voice_mode() -> String:
	return String(get_value("character_voices"))


func get_value(key: String) -> Variant:
	return values.get(key, DEFAULTS.get(key))


func reset() -> void:
	values = DEFAULTS.duplicate()
	_sync_audio_bus()
	for k in values:
		changed.emit(k)


# ---------------------------------------------------------------- dotazy pro simulaci

func mental_health_mode() -> String:
	return String(values["mental_health"])


## Mohou vznikat panické ataky a jiné výrazné epizody?
func allows_episodes() -> bool:
	return mental_health_mode() == MH_FULL


## Projevují se diagnózy (predispozice) vůbec? Při „vypnuto“ zůstává jen běžný životní stres.
func allows_conditions() -> bool:
	return mental_health_mode() != MH_OFF


## Násobič četnosti rušivých myšlenek (0 = žádné).
func thought_rate() -> float:
	if mental_health_mode() == MH_OFF:
		return 0.0
	var r: float = THOUGHT_RATE[clampi(int(values["intrusive_thoughts"]), 0, 3)]
	if mental_health_mode() == MH_MUTED:
		r *= 0.4
	return r


## (c) Režim předsudků kvůli identitě ("full" / "muted" / "off"); neplatná hodnota = "full" nenastane (set_value validuje).
func prejudice_mode() -> String:
	var m := String(values.get("prejudice", PREJ_FULL))
	return m if PREJ_MODES.has(m) else PREJ_FULL


func allows_addiction() -> bool:
	return bool(values["addiction"])


func distortion_strength() -> float:
	if not bool(values["distortion_fx"]) or mental_health_mode() == MH_OFF:
		return 0.0
	var s: float = float(values["distortion_strength"])
	if mental_health_mode() == MH_MUTED:
		s *= 0.4
	return s


## (e) Síla tělesného zkreslení (opilost: houpání, dvojité vidění) – nezávislá na režimu duševního zdraví,
## ale vypne ji vypnuté zkreslení nebo vypnuté závislosti.
func body_fx_strength() -> float:
	if not bool(values["distortion_fx"]) or not allows_addiction():
		return 0.0
	return float(values["distortion_strength"])


## (f) Volby pro PsycheSound.compute: síla psychických stavů, opilosti a režim (jen prezentace tohoto hráče).
func psyche_sound_opts() -> Dictionary:
	return {"mh": distortion_strength(), "body": body_fx_strength(), "mode": String(values.get("psyche_sound", "full"))}


## (e) Volby pro PsycheCinema.compute (jen prezentace tohoto hráče).
func cinema_opts() -> Dictionary:
	return {"mh": distortion_strength(), "body": body_fx_strength(),
		"film": bool(values.get("film_look", true)), "reduce_motion": bool(values.get("reduce_motion", false))}


## Je akce s daným obsahovým štítkem povolená? (štítky v ActionLibrary: "content")
func allows_content(tag: String) -> bool:
	match tag:
		"":
			return true
		"addiction":
			return allows_addiction()
		"mental_health":
			return allows_conditions()
		"sh_ed":
			return bool(values["sh_ed_topics"])
		"prejudice":
			return prejudice_mode() == PREJ_FULL
		"adult_intimacy":
			return bool(values["adult_intimacy"])
	return true


# ---------------------------------------------------------------- dotazy pro prezentaci

## Cenzura sprostých slov (když je hráč vypnul). Zachová délku slova (k***a).
func filter_profanity(text: String) -> String:
	if bool(values["profanity"]) or text == "":
		return text
	return censor(text)


static func censor(text: String) -> String:
	var out := text
	var plain := _fold(text.to_lower())
	for stem in PROFANITY:
		var from := 0
		while true:
			var i := plain.find(stem, from)
			if i < 0:
				break
			# Jen začátek slova (ať se necenzuruje „svoleno“ apod.).
			if i > 0 and _is_letter(plain[i - 1]):
				from = i + 1
				continue
			var end := i
			while end < plain.length() and (_is_letter(plain[end]) or plain[end] == " " and end < i + stem.length()):
				end += 1
			if end - i >= 2:
				var masked := out.substr(i, 1) + "*".repeat(end - i - 1)
				out = out.substr(0, i) + masked + out.substr(end)
			from = end
	return out


static func _is_letter(c: String) -> bool:
	return c.to_upper() != c.to_lower()


## Odstraní diakritiku (stejná délka řetězce – jen české znaky 1:1).
static func _fold(s: String) -> String:
	const FROM := "áčďéěíňóřšťúůýž"
	const TO := "acdeeinorstuuyz"
	var out := s
	for i in FROM.length():
		out = out.replace(FROM[i], TO[i])
	return out