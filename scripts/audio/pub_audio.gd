extends RefCounted
## PubAudio – zvuková pravidla hospody U Viaduktu ((f) zvuk, 20. 12. 2026). ČISTÁ, deterministická logika.
##
## Proč čistá funkce herního času: stav automatu i pozice hrací skříňky se dají spočítat z GameClock.total_minutes,
## který mají všichni peeři synchronizovaný se serverem. Nic se proto neposílá po síti, nic se neukládá do savu
## a klient, který se připojí později (late join), slyší a vidí totéž co ostatní (Grok #742/1, #744/4–5).
##
##   * AUTOMAT má tři stavy (Grok #742/1):
##       - "powered_off" – hospoda je zavřená (Pub.is_open = false): tma, ticho;
##       - "broken"      – „zase nejede“: deterministicky vybraný provozní den (BROKEN_CHANCE), do zavíračky.
##                         Tma a ticho, jen občas „problikne“ (FLICKER_CHANCE za herní minutu) – krátký bzukot
##                         vadného kontaktu a záblesk _glow. Štamgasti to můžou komentovat;
##       - "active"      – svítí, hraje tichá klidová smyčka (attract) a zvuky hry (spin / lose / win_small).
##     Přechody mají vlastní zvuk (Grok #744/3): active → powered_off / broken = power_down, zpět = power_up.
##     Při přeskoku času (rychlé tempo, načtení hry) se nic nepřehrává – stav se jen nastaví (MAX_CUE_GAP).
##   * ODMĚNA NENÍ ZVUK (Grok #744/1): výhra je krátká a nikdy hlasitější než roztočení, neexistuje velká výhra
##     ani „near-miss“, výhra nepřerušuje ani nezesiluje hrací skříňku a nespouští attract. Svůdnost automatu
##     nese systém hazardu a dluhů, ne odměnový zvuk.
##   * OBSAH: když hráč vypne témata závislostí (GameSettings.allows_addiction() = false), je automat pro jeho
##     klienta vždy vypnutý (presented_state) – žádná lákavá světla ani zvuky. Herní stav na serveru se nemění.
##   * HRACÍ SKŘÍŇKA hraje jen v otevřené hospodě; pozice ve smyčce = herní čas od otevření (jukebox_position).
##     Synchronizuje se jen při začátku poslechu (příchod, late join, konec pauzy) – v rychlém tempu by ustavičné
##     dorovnávání skákalo. Do 9 m je slyšet naplno, do 14 m plynule mizí (distance_gain), nikdy se neusekne.
##   * SBĚRNICE „PubJukebox“ posílá do „SFX“: diegetická hudba je zvuk světa, takže ji PsycheSound tlumí stejně
##     jako ostatní (deprese = vzdálená a tupá) a nikdy nezesiluje (Grok #744/2). EQ malého reproduktoru:
##     high-pass ~90 Hz, low-pass ~7 kHz, mírná saturace.
##
## Zvukové soubory (Audio Engine, knihovna lifesim/sounds/pub/…) patří do res://assets/audio/pub/<cue>.wav|.ogg;
## dokud tam nejsou, PubAudioRig mlčí (stream = null) a logika funguje dál.

const Pub := preload("res://scripts/sim/pub.gd")
const PubRegulars := preload("res://scripts/sim/pub_regulars.gd")

const STATES := ["active", "broken", "powered_off"]

## Smyčky: přesné body ze zdrojových WAV @ 44,1 kHz (notes/PUB_AUDIO.md v Audio knihovně).
const SAMPLE_RATE := 44100
const JUKEBOX_LOOP_SAMPLES := 2886545          # 24 taktů × 4 doby @ 88 BPM
const ATTRACT_LOOP_SAMPLES := 235200           # 8 dob @ 90 BPM
const JUKEBOX_LOOP_S := float(JUKEBOX_LOOP_SAMPLES) / float(SAMPLE_RATE)
const ATTRACT_LOOP_S := float(ATTRACT_LOOP_SAMPLES) / float(SAMPLE_RATE)

## Pravděpodobnost, že automat celý provozní den nejede (≈ jednou za 12 dní).
const BROKEN_CHANCE := 0.08
## Rozbitý automat „problikne“ v dané herní minutě s touto pravděpodobností (≈ jednou za 17 min).
const FLICKER_CHANCE := 0.06
const FLICKER_GLOW := 0.6
## Seed pro deterministické hody (stejný na všech peerech; mění se jen s verzí pravidel).
const SEED := 2026122001
## Větší skok herního času (min) mezi dvěma kroky = přeskok; přechodové zvuky se nehrají.
const MAX_CUE_GAP := 5.0
## Provozní den: noc po pátku/sobotě (0–2 h) patří ještě k předchozímu dni.
const BUSINESS_DAY_SHIFT := Pub.LATE_CLOSE_HOUR * 60.0

## Slyšitelnost hrací skříňky (m) a vyhlazení hlasitosti (s) – žádné tvrdé střihy.
const HEAR_FULL_M := 9.0
const HEAR_MAX_M := 14.0
const FADE_TAU := 0.6
## Attract smyčka se po jednorázovém zvuku hry vrací až po této pauze (s).
const ATTRACT_RESUME_S := 4.0
## Synchronizace hrací skříňky: rozdíl větší než tolerance (s) se srovná jen při začátku poslechu.
const RESYNC_TOL_S := 1.5

## Úroveň zvuků (dB na hráči) a nejdelší použitelná délka (s) – zbytek souboru je jen dozvuk renderu.
const CUES := {
	"jukebox": {"db": -9.0, "len": JUKEBOX_LOOP_S, "loop": true},
	"slot_attract": {"db": -20.0, "len": ATTRACT_LOOP_S, "loop": true},
	"slot_spin": {"db": -10.0, "len": 2.8},
	"slot_lose": {"db": -12.0, "len": 1.6},
	"slot_win_small": {"db": -12.0, "len": 2.9},
	"slot_power_down": {"db": -10.0, "len": 2.2},
	"slot_power_up": {"db": -12.0, "len": 1.8},
	"slot_fault_buzz": {"db": -14.0, "len": 1.3},
}
## Zvuky samotné hry – jen v aktivním stavu.
const PLAY_CUES := ["slot_spin", "slot_lose", "slot_win_small"]
const BUS := "PubJukebox"
const BUS_SEND := "SFX"
const BUS_HP_HZ := 90.0
const BUS_LP_HZ := 7000.0
const BUS_DRIVE := 0.12


static func business_day(now: float) -> int:
	return Pub.day_of(now - BUSINESS_DAY_SHIFT)


## Začátek provozní doby (herní minuty) pro daný okamžik; jen dává smysl, když je otevřeno.
static func opened_at(now: float) -> float:
	return float(business_day(now)) * Pub.DAY + float(Pub.OPEN_HOUR) * 60.0


static func broken_on(day: int) -> bool:
	return PubRegulars.det_roll(SEED, "slot_broken", day) < BROKEN_CHANCE


## Stav automatu na serveru (pro všechny stejný).
static func machine_state(now: float) -> String:
	if not is_finite(now) or absf(now) > Pub.T_ABS or not Pub.is_open(now):
		return "powered_off"
	if broken_on(business_day(now)):
		return "broken"
	return "active"


## Co vidí a slyší konkrétní klient: s vypnutými tématy závislostí je automat vždy vypnutý.
static func presented_state(state: String, allows_addiction: bool) -> String:
	if not STATES.has(state):
		return "powered_off"
	return state if allows_addiction else "powered_off"


## Probliknutí rozbitého automatu v herní minutě (deterministické).
static func flicker_at(now: float) -> bool:
	if not is_finite(now) or absf(now) > Pub.T_ABS:
		return false
	var minute := int(floorf(now))
	return PubRegulars.det_roll(SEED, "slot_flicker", minute) < FLICKER_CHANCE


## Svit _glow (0..1) pro daný stav. Vypnutý automat nesvítí NIKDY (Grok #742/3).
static func glow(state: String, now: float) -> float:
	match state:
		"active":
			return 1.0
		"broken":
			return FLICKER_GLOW if flicker_at(now) else 0.0
	return 0.0


## Přechodový zvuk mezi dvěma stavy ("" = nic). gap = herní minuty mezi kroky; přeskok času je tichý.
static func transition_cue(prev: String, next: String, gap: float) -> String:
	if prev == next or not STATES.has(prev) or not STATES.has(next):
		return ""
	if not is_finite(gap) or gap < 0.0 or gap > MAX_CUE_GAP:
		return ""
	if prev == "active":
		return "slot_power_down"
	if next == "active":
		return "slot_power_up"
	return ""   # powered_off ↔ broken: zhasnutý automat zůstává zhasnutý


## Smí zaznít jednorázový zvuk v daném stavu?
static func cue_allowed(state: String, cue: String) -> bool:
	if not CUES.has(cue) or bool(CUES[cue].get("loop", false)):
		return false
	if PLAY_CUES.has(cue):
		return state == "active"
	if cue == "slot_fault_buzz":
		return state == "broken"
	return true   # power_down / power_up vybírá transition_cue


## Hraje klidová smyčka automatu? Jen aktivní, ne během jednorázového zvuku a chvíli po něm.
static func attract_plays(state: String, real_now: float, oneshot_end: float) -> bool:
	return state == "active" and real_now >= oneshot_end + ATTRACT_RESUME_S


## Hraje hrací skříňka (nezávisle na automatu – výhra ji nijak neovlivní)?
static func jukebox_plays(now: float) -> bool:
	return is_finite(now) and absf(now) <= Pub.T_ABS and Pub.is_open(now)


## Cílová pozice ve smyčce hrací skříňky (s): herní čas od otevření × reálné sekundy na herní minutu.
static func jukebox_position(now: float, sec_per_game_min: float = 1.0) -> float:
	if not jukebox_plays(now) or not is_finite(sec_per_game_min) or sec_per_game_min <= 0.0:
		return 0.0
	var elapsed := maxf(now - opened_at(now), 0.0) * sec_per_game_min
	return fposmod(elapsed, JUKEBOX_LOOP_S)


## Rozdíl dvou pozic ve smyčce (nejkratší cestou přes konec smyčky).
static func loop_distance(a: float, b: float, loop_len: float = JUKEBOX_LOOP_S) -> float:
	var d := fposmod(a - b, loop_len)
	return minf(d, loop_len - d)


## Je při začátku poslechu potřeba přeskočit na cílovou pozici?
static func needs_resync(current_pos: float, target_pos: float) -> bool:
	return loop_distance(current_pos, target_pos) > RESYNC_TOL_S


## Lineární zesílení podle vzdálenosti posluchače (1 do HEAR_FULL_M, plynule 0 v HEAR_MAX_M).
static func distance_gain(dist_m: float) -> float:
	if not is_finite(dist_m):
		return 0.0
	var t := clampf((dist_m - HEAR_FULL_M) / (HEAR_MAX_M - HEAR_FULL_M), 0.0, 1.0)
	return 1.0 - t * t * (3.0 - 2.0 * t)


## Jeden krok vyhlazení hlasitosti (exponenciálně, bez skoků).
static func smooth_gain(current: float, target: float, delta: float) -> float:
	if not is_finite(current):
		current = 0.0
	if not is_finite(target):
		target = 0.0
	if not is_finite(delta) or delta <= 0.0:
		return current
	return lerpf(current, target, 1.0 - exp(-delta / FADE_TAU))


## Hlasitost hráče v dB z lineárního zisku (pod -60 dB = ticho).
static func gain_db(cue: String, gain: float) -> float:
	if not CUES.has(cue) or not is_finite(gain) or gain <= 0.001:
		return -80.0
	return float(CUES[cue]["db"]) + linear_to_db(gain)


## Události stavu automatu mezi dvěma kroky herního času: [{"cue": String, "state": String}].
## Probliknutí se hlásí jen při vstupu do minuty s probliknutím (a jen v rozbitém stavu).
static func step_events(prev_now: float, now: float, allows_addiction: bool) -> Array:
	var out: Array = []
	if not is_finite(prev_now) or not is_finite(now):
		return out
	var gap := now - prev_now
	var a := presented_state(machine_state(prev_now), allows_addiction)
	var b := presented_state(machine_state(now), allows_addiction)
	var cue := transition_cue(a, b, gap)
	if cue != "":
		out.append({"cue": cue, "state": b})
	if b == "broken" and gap >= 0.0 and gap <= MAX_CUE_GAP and int(floorf(now)) != int(floorf(prev_now)) \
			and flicker_at(now):
		out.append({"cue": "slot_fault_buzz", "state": b})
	return out


## Vytvoří (nebo najde) sběrnici PubJukebox s EQ malého reproduktoru, posílající do SFX. Vrací index.
static func ensure_bus() -> int:
	var idx := AudioServer.get_bus_index(BUS)
	if idx >= 0:
		return idx
	AudioServer.add_bus()
	idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, BUS)
	var send := BUS_SEND if AudioServer.get_bus_index(BUS_SEND) >= 0 else "Master"
	AudioServer.set_bus_send(idx, send)
	var hp := AudioEffectHighPassFilter.new()
	hp.cutoff_hz = BUS_HP_HZ
	AudioServer.add_bus_effect(idx, hp)
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = BUS_LP_HZ
	AudioServer.add_bus_effect(idx, lp)
	var dist := AudioEffectDistortion.new()
	dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
	dist.drive = BUS_DRIVE
	dist.pre_gain = 0.0
	dist.post_gain = -1.0
	AudioServer.add_bus_effect(idx, dist)
	return idx
